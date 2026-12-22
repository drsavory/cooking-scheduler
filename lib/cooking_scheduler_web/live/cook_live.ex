defmodule CookingSchedulerWeb.CookLive do
  use CookingSchedulerWeb, :live_view

  alias CookingScheduler.{Clock, Cooking, Duration, Kitchen, Meals, Planner, RecipeLink}
  alias CookingScheduler.Kitchen.Appliance
  alias CookingScheduler.Meals.{Meal, MealDish}
  alias CookingSchedulerWeb.DishInfo

  @tick_ms 15_000

  # How much of the meal the graph shows (ADR 0037).
  @scales [{"all", "All"}, {"rest", "From now"}, {"2h", "2h"}, {"1h", "1h"}]
  @scale_keys Enum.map(@scales, &elem(&1, 0))

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    meal = Meals.get_meal!(id)

    if connected?(socket) do
      Process.send_after(self(), :tick, @tick_ms)
      Meals.subscribe(meal)
    end

    {:ok, socket |> assign(scale: "all", timing: nil, info: nil) |> load(meal)}
  end

  # Reads the meal and its progress from the database and derives everything shown.
  defp load(socket), do: load(socket, Meals.get_meal!(socket.assigns.meal.id))

  # How many "Up next" tasks are shown in full before the rest fold away (ADR 0019).
  @soon 4

  defp load(socket, %Meal{} = meal) do
    kitchen = Kitchen.list_appliances()
    entries = Planner.plan(Meals.list_meal_dishes(meal), Meal.serve_minutes(meal), kitchen)

    socket
    |> assign(
      page_title: "Cooking · #{meal.name}",
      meal: meal,
      entries: entries,
      kitchen: kitchen,
      oven_events: Planner.oven_events(entries, kitchen)
    )
    |> derive(Clock.now_minutes())
    |> DishInfo.refresh()
  end

  defp derive(socket, now) do
    %{meal: meal, entries: entries, oven_events: oven_events, kitchen: kitchen} = socket.assigns
    serve = Meal.serve_minutes(meal)
    lives = Cooking.lives(entries, now)
    behind = Cooking.behind(lives)
    projected = serve + behind
    tasks = Cooking.tasks(lives, now, oven_events, meal.oven_marks)
    open = Enum.reject(tasks, &(&1.state == :done))
    pending = Enum.reject(open, &(&1.kind == :out))
    {soon, later} = Enum.split(pending, @soon)

    socket
    |> assign(
      now: now,
      serve: serve,
      lives: lives,
      projected: projected,
      behind: behind,
      pending: pending,
      soon: soon,
      later: later,
      next_task: Enum.find(open, &(&1.kind != :out or &1.entry.dish.cook_started_at != nil)),
      done: tasks |> Enum.filter(&(&1.state == :done)) |> Enum.reverse(),
      overview:
        overview(
          lives,
          Planner.load(entries, kitchen),
          now,
          serve,
          projected,
          socket.assigns.scale
        ),
      cooking: lives |> Enum.filter(&(&1.phase == :cooking)) |> Enum.sort_by(& &1.out_at),
      resting: Enum.filter(lives, &(&1.phase == :resting)),
      ovens: oven_strip(kitchen, lives, oven_events, meal.oven_marks)
    )
    |> alert(open)
  end

  # Tell the browser when something has just become due, so it can chime (ADR 0019). The
  # first derive after mount only remembers what's due, so reloading doesn't ring.
  defp alert(socket, open) do
    due =
      for t <- open, t.state in [:now, :overdue], into: MapSet.new(), do: task_id(t)

    case socket.assigns[:due] do
      nil ->
        assign(socket, :due, due)

      before ->
        fresh =
          for t <- open,
              t.state in [:now, :overdue],
              not MapSet.member?(before, task_id(t)),
              do: verb(t)

        socket
        |> assign(:due, due)
        |> then(&if(fresh == [], do: &1, else: push_event(&1, "tasks_due", %{tasks: fresh})))
    end
  end

  defp task_id(%{entry: e, kind: kind}), do: "#{e.dish.id}-#{kind}"

  # One chip per oven (and other appliance in use): what's in it and at what temperature.
  defp oven_strip(kitchen, lives, oven_events, marks) do
    for app <- kitchen, app.kind in [:oven, :other] do
      inside =
        for l <- lives,
            l.phase == :cooking,
            l.entry.resource && l.entry.resource.id == app.id,
            do: l

      preheating =
        inside == [] and
          Enum.any?(
            oven_events,
            &(&1.kind == :preheat and &1.appliance.id == app.id and &1.id in marks)
          )

      setting =
        case inside do
          [l | _] ->
            temp_label(l.entry.dish)

          [] ->
            Enum.find_value(
              oven_events,
              &(&1.kind == :preheat and &1.appliance.id == app.id and &1.id in marks and
                  temp_text(&1.temp))
            )
        end

      %{
        appliance: app,
        dishes: Enum.map(inside, &MealDish.title(&1.entry.dish)),
        preheating: preheating,
        setting: setting
      }
    end
    |> Enum.filter(&(&1.appliance.kind == :oven or &1.dishes != []))
  end

  defp temp_text({t, :gas_mark}), do: "Gas mark #{Appliance.fmt_temp(t, :gas_mark)}"

  defp temp_text({t, unit}),
    do: "#{Appliance.fmt_temp(t, unit)} #{Appliance.temp_unit_label(unit)}"

  @impl true
  def handle_info(:tick, socket) do
    Process.send_after(self(), :tick, @tick_ms)
    {:noreply, derive(socket, Clock.now_minutes())}
  end

  # A tap on another device (or the plan changing elsewhere).
  def handle_info({:meal_updated, _id}, socket), do: {:noreply, load(socket)}

  @impl true
  def handle_event("complete", %{"event" => event_id}, socket) do
    {:ok, _} = Meals.mark_oven_event(socket.assigns.meal, event_id, true)
    {:noreply, load(socket)}
  end

  def handle_event("complete", %{"dish" => id, "kind" => kind}, socket) do
    dish = Meals.get_meal_dish!(id)
    now = Clock.now_minutes()

    {:ok, _} =
      case kind do
        "prep" -> Meals.set_prepped(dish, true)
        "start" -> Meals.start_cooking(dish, now)
        "out" -> Meals.finish_cooking(dish, now)
      end

    {:noreply, load(socket)}
  end

  def handle_event("show_info", %{"id" => id}, socket), do: {:noreply, DishInfo.open(socket, id)}
  def handle_event("close_info", _params, socket), do: {:noreply, assign(socket, :info, nil)}

  def handle_event("undo", %{"event" => event_id}, socket) do
    {:ok, _} = Meals.mark_oven_event(socket.assigns.meal, event_id, false)
    {:noreply, load(socket)}
  end

  def handle_event("undo", %{"dish" => id, "kind" => kind}, socket) do
    dish = Meals.get_meal_dish!(id)

    {:ok, _} =
      case kind do
        "prep" -> Meals.set_prepped(dish, false)
        "start" -> Meals.undo_start(dish)
        "out" -> Meals.undo_finish(dish)
      end

    {:noreply, load(socket)}
  end

  # Correcting when a dish really went in, for a tap that came late (ADR 0045).
  def handle_event("edit_start", %{"dish" => id}, socket) do
    dish = Meals.get_meal_dish!(id)

    if cooking?(dish) do
      timing = %{dish: dish, form: start_form(Duration.clock(dish.cook_started_at))}
      {:noreply, assign(socket, :timing, timing)}
    else
      {:noreply, load(socket)}
    end
  end

  def handle_event("close_start", _params, socket), do: {:noreply, assign(socket, :timing, nil)}

  def handle_event(
        "set_start",
        %{"start" => %{"time" => time}},
        %{assigns: %{timing: %{dish: %{id: id}}}} = socket
      ) do
    dish = Meals.get_meal_dish!(id)

    # Another device may have taken it out or undone the start in the meantime.
    if cooking?(dish) do
      {:noreply, set_start(socket, dish, time)}
    else
      {:noreply, socket |> assign(:timing, nil) |> load()}
    end
  end

  # A second press of Save, after the first has closed the modal.
  def handle_event("set_start", _params, socket), do: {:noreply, socket}

  def handle_event("extend", %{"dish" => id, "minutes" => minutes}, socket) do
    {:ok, _} = id |> Meals.get_meal_dish!() |> Meals.add_extra(String.to_integer(minutes))
    {:noreply, load(socket)}
  end

  def handle_event("shift_dinner", %{"minutes" => minutes}, socket) do
    {:ok, _} =
      Meals.set_serve_minutes(
        socket.assigns.meal,
        socket.assigns.serve + String.to_integer(minutes)
      )

    {:noreply, load(socket)}
  end

  def handle_event("push_dinner", _params, socket) do
    {:ok, _} = Meals.set_serve_minutes(socket.assigns.meal, socket.assigns.projected)
    {:noreply, load(socket)}
  end

  def handle_event("finish", _params, socket) do
    {:ok, _} = Meals.finish_meal(socket.assigns.meal)
    {:noreply, push_navigate(socket, to: ~p"/meals/#{socket.assigns.meal.id}/summary")}
  end

  def handle_event("set_scale", %{"scale" => scale}, socket) when scale in @scale_keys do
    {:noreply, socket |> assign(:scale, scale) |> derive(socket.assigns.now)}
  end

  def handle_event("set_scale", _params, socket), do: {:noreply, socket}

  def handle_event("reset", _params, socket) do
    :ok = Meals.reset_cooking(socket.assigns.meal)
    {:noreply, load(socket)}
  end

  defp cooking?(dish), do: dish.cook_started_at != nil and dish.cook_done_at == nil

  defp set_start(socket, dish, time) do
    case parse_start(time, Clock.now_minutes()) do
      {:ok, at} ->
        {:ok, _} = Meals.start_cooking(dish, at)
        socket |> assign(:timing, nil) |> load()

      {:error, message} ->
        form = start_form(time, time: {message, []})
        assign(socket, :timing, %{dish: dish, form: form})
    end
  end

  defp parse_start(time, now) do
    case Time.from_iso8601(time <> ":00") do
      {:ok, %Time{hour: h, minute: m}} when h * 60 + m <= now -> {:ok, h * 60 + m}
      {:ok, _} -> {:error, "That time hasn't come yet"}
      {:error, _} -> {:error, "Enter a time"}
    end
  end

  defp start_form(time, errors \\ []),
    do: to_form(%{"time" => time}, as: :start, id: "start-form", errors: errors)

  # ---- overview timeline ----------------------------------------------------

  # A block per appliance, named and ordered as in the plan's Kitchen load (ADR 0036), with a
  # lane per dish on a shared time axis: prep, time on the heat, then rest.
  defp overview(lives, load, now, serve, projected, scale) do
    lives = Enum.reject(lives, &(&1.phase == :unscheduled))

    starts =
      Enum.map(lives, fn l ->
        if prep_today?(l.entry.dish), do: min(l.entry.prep_at, l.cook_at), else: l.cook_at
      end)

    # One serve line per course (ADR 0018).
    serves = lives |> Enum.map(& &1.entry.serve_at) |> Enum.uniq() |> Enum.sort()

    first = Enum.min([now | starts])
    last = Enum.max([serve, projected, now + 30 | serves])
    {t0, t1} = window(scale, now, first, last)
    span = max(t1 - t0, 1)
    pct = fn m -> Float.round((m - t0) / span * 100, 2) end

    # Cut to the window; nil when none of it shows.
    seg = fn from, to ->
      if to > t0 and from < t1 do
        left = pct.(max(from, t0))
        %{left: left, width: max(pct.(min(to, t1)) - left, 0.6)}
      end
    end

    rows =
      for l <- lives do
        d = l.entry.dish
        prep_to = l.entry.prep_at + d.prep_minutes

        %{
          id: d.id,
          name: MealDish.title(d),
          phase: l.phase,
          prepped: d.prepped,
          resource: l.entry.resource,
          dish: d,
          prep: prep_today?(d) && seg.(l.entry.prep_at, prep_to),
          cook: seg.(l.cook_at, l.off_at),
          rest: d.rest_minutes > 0 && seg.(l.off_at, l.ready_at),
          times: %{
            prep: prep_today?(d) && {l.entry.prep_at, prep_to},
            cook: {l.cook_at, l.off_at},
            rest: d.rest_minutes > 0 && {l.off_at, l.ready_at}
          }
        }
      end

    placed =
      for block <- load,
          ids = Enum.map(block.appliances, & &1.id),
          mine = Enum.filter(rows, &(&1.resource && &1.resource.id in ids)),
          mine != [],
          do: %{
            id: block.id,
            name: block.name,
            kind: block.kind,
            status: group_status(block.kind, mine),
            rows: Enum.filter(mine, &shown?/1)
          }

    unplaced =
      case Enum.filter(rows, &is_nil(&1.resource)) do
        [] ->
          []

        mine ->
          [
            %{
              id: "none",
              name: "No appliance",
              kind: :none,
              status: group_status(:none, mine),
              rows: Enum.filter(mine, &shown?/1)
            }
          ]
      end

    groups = Enum.reject(placed ++ unplaced, &(&1.rows == []))
    step = tick_step(span)

    ticks =
      for m <- (div(t0 + step - 1, step) * step)..t1//step, do: %{at: m, left: pct.(m)}

    %{
      groups: groups,
      rows: rows,
      ticks: ticks,
      hidden: Enum.count(rows, &(not shown?(&1))),
      now: pct.(now),
      serves:
        for(
          at <- serves,
          at >= t0 and at <= t1,
          do: %{at: at, left: pct.(at), label: course_label(at, serve)}
        )
    }
  end

  # The stretch of time on the graph. The zoomed ones follow the clock, with a little of the
  # past kept so what has just happened doesn't vanish.
  defp window("all", _now, first, last), do: {first, last}
  defp window("rest", now, first, last), do: {max(first, now - 10), last}
  defp window("2h", now, first, last), do: {max(first, now - 10), min(last, now + 120)}
  defp window("1h", now, first, last), do: {max(first, now - 5), min(last, now + 60)}

  # Minutes between gridlines.
  defp tick_step(span) when span <= 90, do: 10
  defp tick_step(span) when span <= 180, do: 15
  defp tick_step(span) when span <= 300, do: 30
  defp tick_step(_span), do: 60

  defp shown?(row), do: segments(row) != []
  defp segments(row), do: Enum.filter([row.prep, row.cook, row.rest], & &1)

  # Prep that happens on the day: just before cooking, or ahead-of-time prep never ticked off.
  defp prep_today?(d), do: d.prep_minutes > 0 and (d.prep_day == :before_cooking or not d.prepped)

  defp course_label(at, serve) when at == serve, do: "serve"
  defp course_label(at, serve), do: MealDish.course(at - serve) |> String.downcase()

  defp group_icon(%{kind: :oven}), do: "hero-fire"
  defp group_icon(%{kind: :ring}), do: "hero-stop-circle"
  defp group_icon(_), do: "hero-bolt"

  # What the appliance is doing, under its name.
  defp group_status(kind, rows) do
    on = Enum.count(rows, &(&1.phase == :cooking))

    next =
      for(%{phase: :waiting, times: t} <- rows, do: elem(t.cook, 0)) |> Enum.min(fn -> nil end)

    cond do
      on > 0 -> "#{on} #{if kind == :oven, do: "in", else: "on"} now"
      next -> "Next at #{Duration.clock(Integer.mod(next, 1440))}"
      true -> "All done"
    end
  end

  defp clock_range({from, to}),
    do: "#{Duration.clock(Integer.mod(from, 1440))} – #{Duration.clock(Integer.mod(to, 1440))}"

  defp phase_label(:waiting), do: "Not started"
  defp phase_label(:cooking), do: "Cooking now"
  defp phase_label(:resting), do: "Resting"
  defp phase_label(:ready), do: "Done"
  defp phase_label(_), do: ""

  # Anchors the tooltip to the cook bar, flipping to its edge near the ends of the strip so it
  # stays on screen. Positions are percentages of the row.
  defp tip_style(row) do
    %{left: l, width: w} = row.cook || hd(segments(row))
    mid = l + w / 2

    cond do
      mid < 25 -> "left: #{max(l, 0)}%"
      mid > 75 -> "right: #{max(100 - l - w, 0)}%"
      true -> "left: #{mid}%; transform: translateX(-50%)"
    end
  end

  defp bar_state(:waiting), do: :planned
  defp bar_state(:cooking), do: :active
  defp bar_state(_), do: :done

  # The dish's name goes in its bar when there's room, or else beside it on the emptier side.
  defp name_place(row) do
    segments = segments(row)
    before = hd(segments).left
    tail = List.last(segments)
    room = max(100 - tail.left - tail.width, 0)
    cook = if row.cook, do: row.cook.width, else: 0

    cond do
      cook >= 30 or (cook > 0 and cook >= max(before, room)) -> :inside
      # No space either side, so it goes over the prep or rest.
      max(before, room) < 15 -> {:beside, "left: #{before}%; max-width: #{100 - before}%"}
      before >= room -> {:beside, "right: #{100 - before}%; max-width: #{before}%"}
      true -> {:beside, "left: #{100 - room}%; max-width: #{room}%"}
    end
  end

  # Starts a name after the now line when the line would cut through it near the bar's start.
  defp past_now(%{left: l, width: w}, now) when now >= l and now - l < w * 0.5,
    do: "padding-left: calc(#{Float.round((now - l) / w * 100, 2)}% + 0.375rem)"

  defp past_now(_cook, _now), do: nil

  defp seg_style(%{left: l, width: w}), do: "left: #{l}%; width: #{w}%"

  # ---- display helpers ------------------------------------------------------

  defp rel(at, now) when at == now, do: "now"
  defp rel(at, now) when at > now, do: "in #{Duration.format(at - now)}"
  defp rel(at, now), do: "#{Duration.format(now - at)} ago"

  defp resource_name(%{resource: nil}), do: nil
  defp resource_name(%{resource: r}), do: r.name

  defp verb(%{kind: :preheat, event: ev}),
    do: "Switch on #{ev.appliance.name} to #{temp_text(ev.temp)}"

  defp verb(%{kind: :adjust, event: ev}), do: "Turn #{ev.appliance.name} to #{temp_text(ev.temp)}"
  defp verb(%{kind: :prep, entry: e}), do: "Prep #{MealDish.title(e.dish)}"

  defp verb(%{kind: :start, entry: %{dish: %{method: :oven} = d} = e}),
    do: "Put #{MealDish.title(d)} in #{resource_name(e) || "the oven"}"

  defp verb(%{kind: :start, entry: %{dish: %{method: :ring} = d} = e}),
    do: "Start #{MealDish.title(d)} on #{resource_name(e) || "the hob"}"

  defp verb(%{kind: :start, entry: %{dish: d} = e}),
    do:
      "Start #{MealDish.title(d)}" <>
        if(resource_name(e), do: " in #{resource_name(e)}", else: "")

  defp verb(%{kind: :out, entry: %{dish: %{method: :oven} = d} = e}),
    do:
      "Take #{MealDish.title(d)} out" <>
        if(resource_name(e), do: " of #{resource_name(e)}", else: "")

  defp verb(%{kind: :out, entry: %{dish: %{method: :ring} = d}}),
    do: "Take #{MealDish.title(d)} off the heat"

  defp verb(%{kind: :out, entry: %{dish: d}}), do: "#{MealDish.title(d)} is done"

  # Said when a dish gets less rest than planned, as that no longer counts as late (ADR 0046).
  defp short_rest_text(live) do
    if rest = Cooking.short_rest(live),
      do: "Rests #{Duration.format(rest)} of #{Duration.format(live.entry.dish.rest_minutes)}"
  end

  # What to do for this task (ADR 0038).
  defp steps(%{kind: :prep, entry: e}), do: e.dish.prep_steps
  defp steps(%{kind: :start, entry: e}), do: e.dish.cook_steps
  defp steps(_task), do: nil

  defp button_label(:preheat), do: "It's on"
  defp button_label(:adjust), do: "Done"
  defp button_label(:prep), do: "Prepped"
  defp button_label(:start), do: "Started"
  defp button_label(:out), do: "Done"

  defp out_label(%{method: :oven}), do: "Take out"
  defp out_label(%{method: :ring}), do: "Off the heat"
  defp out_label(_dish), do: "Done"

  defp temp_label(%{temp: nil}), do: nil

  defp temp_label(%{temp: t, temp_unit: :gas_mark}),
    do: "Gas mark #{Appliance.fmt_temp(t, :gas_mark)}"

  defp temp_label(%{temp: t, temp_unit: u}),
    do: "#{Appliance.fmt_temp(t, u)} #{Appliance.temp_unit_label(u)}"

  defp state_class(:overdue), do: "border-error/60 bg-error/5"
  defp state_class(:now), do: "border-primary bg-primary/10 shadow-lg shadow-primary/10"
  defp state_class(_), do: "border-base-300 bg-base-100/90"

  defp rel_class(:overdue), do: "text-error font-semibold"
  defp rel_class(:now), do: "text-primary font-semibold"
  defp rel_class(_), do: "text-base-content/50"

  # ---- components -----------------------------------------------------------

  attr :task, :any, required: true
  attr :now, :integer, required: true

  defp task_card(assigns) do
    assigns = assign(assigns, dish: assigns.task.entry.dish)

    ~H"""
    <li
      id={"task-#{@dish.id}-#{@task.kind}"}
      class={[
        "pop-in flex items-center gap-3 rounded-xl border px-3 py-2.5 transition md:max-xl:flex-wrap md:max-xl:gap-y-2",
        state_class(@task.state)
      ]}
    >
      <div class="w-16 shrink-0 text-center">
        <div class="text-xl font-extrabold leading-tight tabular-nums">
          {Duration.clock(@task.at)}
        </div>
        <div class={["text-[11px] leading-tight", rel_class(@task.state)]}>
          {if @task.state == :overdue,
            do: "#{Duration.format(@now - @task.at)} late",
            else: rel(@task.at, @now)}
        </div>
      </div>

      <div class="min-w-0 flex-1">
        <button
          id={"task-name-#{@dish.id}-#{@task.kind}"}
          type="button"
          phx-click={DishInfo.show(@dish)}
          aria-haspopup="dialog"
          title="Ingredients & times"
          class="cursor-pointer text-left font-semibold leading-snug transition hover:text-primary"
        >
          {verb(@task)}
        </button>
        <div class="mt-1 flex flex-wrap items-center gap-1">
          <span :if={@task.event} class="badge badge-ghost badge-sm max-w-full">
            <.icon name="hero-fire-micro" class="size-3 shrink-0" />
            <span class="truncate">for {@dish.name}</span>
          </span>
          <span
            :if={@task.kind == :start and temp_label(@dish)}
            class="badge badge-primary badge-soft badge-sm"
          >
            <.icon name="hero-fire-micro" class="size-3" /> {temp_label(@dish)}
          </span>
          <span
            :if={@task.kind == :out and MealDish.done_temp_text(@dish)}
            id={"done-temp-#{@dish.id}"}
            class="badge badge-info badge-soft badge-sm"
            title="Check with a probe in the thickest part"
          >
            <.icon name="hero-beaker-micro" class="size-3" /> {MealDish.done_temp_text(@dish)}
          </span>
          <span :if={@task.kind == :out and @dish.rest_minutes > 0} class="badge badge-ghost badge-sm">
            then rest {Duration.format(@dish.rest_minutes)}
          </span>
          <span :if={@dish.extra_minutes > 0} class="badge badge-warning badge-soft badge-sm">
            +{@dish.extra_minutes}m added
          </span>
          <button
            :if={is_nil(@task.event)}
            id={"details-#{@dish.id}-#{@task.kind}"}
            type="button"
            phx-click={DishInfo.show(@dish)}
            aria-haspopup="dialog"
            class="badge badge-ghost badge-sm cursor-pointer hover:badge-primary"
          >
            <.icon name="hero-list-bullet-micro" class="size-3" /> Ingredients
          </button>
          <a
            :if={is_nil(@task.event) and @dish.link not in [nil, ""]}
            href={@dish.link}
            target="_blank"
            rel="noopener"
            title={RecipeLink.host(@dish.link)}
            class="badge badge-ghost badge-sm hover:badge-primary"
          >
            <.icon name="hero-arrow-top-right-on-square-micro" class="size-3" /> Recipe
          </a>
        </div>
        <p
          :if={steps(@task) not in [nil, ""]}
          id={"steps-#{@dish.id}-#{@task.kind}"}
          class={[
            "mt-1 whitespace-pre-line text-sm",
            @task.state not in [:overdue, :now] && "line-clamp-2"
          ]}
          phx-no-format
        >{steps(@task)}</p>
        <p
          :if={@task.kind not in [:prep, :preheat, :adjust] and @dish.notes not in [nil, ""]}
          class="mt-1 line-clamp-1 text-xs text-base-content/60"
        >
          {@dish.notes}
        </p>
      </div>

      <button
        class={[
          "btn btn-sm shrink-0 rounded-full px-4 md:max-xl:w-full",
          (@task.state in [:overdue, :now] && "btn-primary") || "btn-soft"
        ]}
        phx-click="complete"
        phx-value-dish={@dish.id}
        phx-value-kind={@task.kind}
        phx-value-event={@task.event && @task.event.id}
      >
        <.icon name="hero-check" class="size-4" /> {button_label(@task.kind)}
      </button>
    </li>
    """
  end

  attr :live, :any, required: true
  attr :now, :integer, required: true

  defp progress_card(assigns) do
    assigns = assign(assigns, dish: assigns.live.entry.dish)

    ~H"""
    <li
      id={"cooking-#{@dish.id}"}
      class={[
        "flex flex-col gap-2 rounded-2xl border p-3",
        (@live.out_at <= @now && "border-primary bg-primary/10") ||
          "border-base-300 bg-base-100/90"
      ]}
    >
      <button
        id={"cooking-name-#{@dish.id}"}
        type="button"
        phx-click={DishInfo.show(@dish)}
        aria-haspopup="dialog"
        title="Ingredients & times"
        class="flex w-full cursor-pointer items-baseline justify-between gap-2 text-left transition hover:text-primary"
      >
        <span class="truncate font-semibold">{MealDish.title(@dish)}</span>
        <span class={[
          "shrink-0 text-sm font-semibold tabular-nums",
          @live.out_at < @now && "text-error"
        ]}>
          {if @live.out_at < @now,
            do: "#{Duration.format(@now - @live.out_at)} over",
            else: rel(@live.out_at, @now)}
        </span>
      </button>
      <button
        id={"timing-#{@dish.id}"}
        type="button"
        phx-click={JS.push_focus() |> JS.push("edit_start", value: %{dish: @dish.id})}
        aria-haspopup="dialog"
        title="Change when it started"
        class="group -m-1.5 flex cursor-pointer flex-col gap-2 rounded-xl p-1.5 text-left transition hover:bg-base-content/5"
      >
        <progress class="progress progress-primary w-full" value={@live.progress} max="100"></progress>
        <span class="flex w-full flex-wrap items-center gap-x-1.5 text-xs text-base-content/70">
          <span>Out at <b class="tabular-nums">{Duration.clock(@live.out_at)}</b></span>
          <span :if={resource_name(@live.entry)}>· {resource_name(@live.entry)}</span>
          <span
            :if={MealDish.done_temp_text(@dish)}
            id={"cooking-done-temp-#{@dish.id}"}
            class="inline-flex items-center gap-1"
          >
            · <.icon name="hero-beaker-micro" class="size-3.5 text-info" />
            Done at {MealDish.done_temp_text(@dish)}
          </span>
          <span :if={short_rest_text(@live)} id={"short-rest-#{@dish.id}"}>
            · {short_rest_text(@live)}
          </span>
          <.icon
            name="hero-pencil-micro"
            class="ml-auto size-3.5 opacity-40 transition group-hover:opacity-100"
          />
        </span>
      </button>
      <p
        :if={@dish.cook_steps not in [nil, ""]}
        id={"cooking-steps-#{@dish.id}"}
        class="max-h-24 overflow-y-auto whitespace-pre-line text-sm"
        phx-no-format
      >{@dish.cook_steps}</p>
      <div class="mt-auto flex flex-wrap items-center gap-1.5">
        <div
          role="group"
          aria-label={"#{@dish.name} is taking longer"}
          title="Taking longer? Add time"
          class="flex gap-1"
        >
          <button
            :for={m <- [5, 10, 15, 30]}
            class="btn btn-xs rounded-full px-2"
            phx-click="extend"
            phx-value-dish={@dish.id}
            phx-value-minutes={m}
          >
            +{m}m
          </button>
        </div>
        <button
          id={"out-#{@dish.id}"}
          class={[
            "btn btn-sm grow rounded-full",
            (@live.out_at <= @now && "btn-primary") || "btn-soft"
          ]}
          phx-click="complete"
          phx-value-dish={@dish.id}
          phx-value-kind="out"
        >
          <.icon name="hero-check" class="size-4" /> {out_label(@dish)}
        </button>
      </div>
    </li>
    """
  end

  attr :timing, :map, required: true

  defp start_modal(assigns) do
    ~H"""
    <div
      id="start-modal"
      role="dialog"
      aria-modal="true"
      aria-labelledby="start-modal-title"
      class="fixed inset-0 z-[100] flex items-center justify-center p-4"
      phx-window-keydown="close_start"
      phx-key="escape"
      phx-remove={JS.pop_focus()}
    >
      <div class="absolute inset-0 bg-base-content/30 backdrop-blur-sm" phx-click="close_start"></div>
      <.focus_wrap
        id="start-modal-panel"
        class="glass pop-in relative w-full max-w-sm rounded-[1.75rem] p-6 shadow-2xl"
      >
        <h2 id="start-modal-title" class="text-lg font-bold tracking-tight">
          When did {MealDish.title(@timing.dish)} start?
        </h2>
        <p class="mt-1 text-sm text-base-content/70">The out time moves to match.</p>
        <.form for={@timing.form} id="start-form" phx-submit="set_start" class="mt-4">
          <.input
            field={@timing.form[:time]}
            type="time"
            aria-label="Start time"
            phx-mounted={JS.focus()}
            class="input input-lg w-full font-bold tabular-nums"
          />
          <div class="mt-6 flex justify-end gap-2">
            <button
              id="start-cancel"
              type="button"
              class="btn btn-glass rounded-full"
              phx-click="close_start"
            >
              Cancel
            </button>
            <button id="start-save" type="submit" class="btn btn-glow rounded-full">Save</button>
          </div>
        </.form>
      </.focus_wrap>
    </div>
    """
  end

  attr :overview, :map, required: true
  attr :scale, :string, required: true

  defp overview_panel(assigns) do
    assigns = assign(assigns, :scales, @scales)

    ~H"""
    <section
      id="overview"
      class="rounded-2xl border border-base-300 bg-base-100/90 p-4"
      aria-label="Whole meal timeline"
    >
      <div class="mb-2 flex flex-wrap items-center justify-between gap-2">
        <div class="flex flex-wrap items-center gap-x-3 gap-y-2">
          <h2 class="text-sm font-semibold">The whole meal</h2>
          <div
            id="overview-scale"
            phx-hook=".OverviewScale"
            role="group"
            aria-label="Time shown"
            class="inline-flex rounded-full bg-base-200 p-0.5"
          >
            <button
              :for={{key, label} <- @scales}
              id={"overview-scale-#{key}"}
              type="button"
              phx-click="set_scale"
              phx-value-scale={key}
              data-scale={key}
              aria-pressed={to_string(@scale == key)}
              class={[
                "cursor-pointer rounded-full px-3 py-1.5 text-xs font-medium transition",
                (@scale == key && "bg-primary text-primary-content shadow-sm") ||
                  "text-base-content/70 hover:bg-base-content/10 hover:text-base-content"
              ]}
            >
              {label}
            </button>
          </div>
          <%!-- Remembers the choice on this device. --%>
          <script :type={Phoenix.LiveView.ColocatedHook} name=".OverviewScale">
            const KEY = "cook:scale"
            export default {
              mounted() {
                this.el.addEventListener("click", e => {
                  const button = e.target.closest("[data-scale]")
                  if(button) try { localStorage.setItem(KEY, button.dataset.scale) } catch(_e) {}
                })
                this.restore()
              },
              reconnected() { this.restore() },
              restore() {
                let scale = null
                try { scale = localStorage.getItem(KEY) } catch(_e) {}
                if(scale && scale !== "all") this.pushEvent("set_scale", {scale})
              }
            }
          </script>
        </div>
        <div class="flex flex-wrap items-center gap-3 text-xs text-base-content/60">
          <span class="inline-flex items-center gap-1">
            <span class="size-2.5 rounded-sm bg-base-content/25"></span> Prep
          </span>
          <span class="inline-flex items-center gap-1">
            <span class="size-2.5 rounded-sm border border-primary/40 bg-primary/15"></span> To cook
          </span>
          <span class="inline-flex items-center gap-1">
            <span class="size-2.5 rounded-sm bg-primary"></span> Cooking
          </span>
          <span class="inline-flex items-center gap-1">
            <span class="size-2.5 rounded-sm bg-secondary/50"></span> Resting
          </span>
        </div>
      </div>

      <div class="grid grid-cols-[minmax(6rem,9rem)_1fr] items-center gap-x-3 gap-y-2">
        <div></div>
        <div class="relative h-9 text-[10px] tabular-nums text-base-content/50">
          <span
            :for={{t, i} <- Enum.with_index(@overview.ticks)}
            class={[
              "absolute bottom-0 -translate-x-1/2",
              length(@overview.ticks) > 4 && rem(i, 3) != 0 && "hidden lg:inline"
            ]}
            style={"left: #{t.left}%"}
          >
            {Duration.clock(Integer.mod(t.at, 1440))}
          </span>
          <span
            :for={c <- @overview.serves}
            id={"overview-serve-#{c.at}"}
            class="absolute top-0 -translate-x-1/2 whitespace-nowrap rounded bg-secondary px-1 text-[10px] font-bold leading-4 text-secondary-content"
            style={"left: #{c.left}%"}
          >
            {c.label}
          </span>
          <span
            id="overview-now"
            class="absolute top-0 -translate-x-1/2 rounded bg-error px-1 text-[10px] font-bold leading-4 text-error-content"
            style={"left: #{@overview.now}%"}
          >
            now
          </span>
        </div>

        <%= for g <- @overview.groups do %>
          <div id={"overview-group-label-#{g.id}"} class="min-w-0">
            <div class="truncate text-sm font-medium" title={g.name}>{g.name}</div>
            <div class="text-xs text-base-content/60">{g.status}</div>
          </div>
          <div id={"overview-group-#{g.id}"} class="relative rounded-lg bg-base-200 py-1">
            <span
              :for={t <- @overview.ticks}
              class="pointer-events-none absolute inset-y-0 w-px bg-base-300"
              style={"left: #{t.left}%"}
            ></span>
            <%!-- These reach over the gaps so each reads as one line down the graph. --%>
            <span
              :for={c <- @overview.serves}
              class="pointer-events-none absolute -inset-y-1 z-[5] w-0.5 -translate-x-1/2 bg-secondary"
              style={"left: #{c.left}%"}
            ></span>
            <span
              class="pointer-events-none absolute -inset-y-1 z-[5] w-0.5 -translate-x-1/2 bg-error"
              style={"left: #{@overview.now}%"}
            ></span>
            <div
              :for={r <- g.rows}
              id={"overview-row-#{r.id}"}
              tabindex="0"
              role="button"
              aria-haspopup="dialog"
              aria-label={r.name}
              phx-click={DishInfo.show(r.dish)}
              phx-keydown={DishInfo.show(r.dish)}
              phx-key="Enter"
              class="group relative h-8 cursor-pointer outline-none hover:z-20 focus:z-20"
            >
              <span
                :if={r.prep}
                class={[
                  "absolute inset-y-2.5 rounded-sm",
                  (r.prepped && "bg-success/60") || "bg-base-content/25"
                ]}
                style={seg_style(r.prep)}
              ></span>
              <div :if={r.cook} class="absolute inset-y-0 p-px" style={seg_style(r.cook)}>
                <div class={[
                  "flex h-full items-center overflow-hidden rounded-md border text-xs font-medium shadow-sm transition duration-150 group-hover:-translate-y-px group-hover:shadow-md group-focus:ring-2 group-focus:ring-primary/40",
                  GraphComponents.bar_tone(g.kind, bar_state(r.phase))
                ]}>
                  <span
                    :if={name_place(r) == :inside}
                    class="truncate px-1.5"
                    style={past_now(r.cook, @overview.now)}
                  >
                    {r.name}
                  </span>
                </div>
              </div>
              <span
                :if={r.rest}
                class="absolute inset-y-2.5 rounded-sm bg-secondary/50"
                style={seg_style(r.rest)}
              ></span>
              <div
                :if={name_place(r) != :inside}
                class="absolute inset-y-0 z-10 flex items-center px-1"
                style={elem(name_place(r), 1)}
              >
                <span class={[
                  "truncate rounded bg-base-200 px-1 text-xs font-medium",
                  r.phase == :ready && "text-base-content/60"
                ]}>
                  {r.name}
                </span>
              </div>
              <div
                id={"overview-tip-#{r.id}"}
                role="tooltip"
                class={[
                  "pointer-events-none invisible absolute bottom-full z-30 mb-1 w-max max-w-64 rounded-xl border border-base-300 bg-base-100 p-3 text-left opacity-0 shadow-xl shadow-base-content/10 transition-opacity duration-150 group-hover:visible group-hover:opacity-100 group-focus:visible group-focus:opacity-100"
                ]}
                style={tip_style(r)}
              >
                <div class="text-sm font-semibold">{r.name}</div>
                <div class="text-xs text-base-content/50">
                  {g.name} · {phase_label(r.phase)}
                </div>
                <dl class="mt-2 space-y-1 text-xs tabular-nums">
                  <div :if={r.times.prep} class="flex justify-between gap-4">
                    <dt class="text-base-content/60">Prep</dt>
                    <dd class="font-medium">{clock_range(r.times.prep)}</dd>
                  </div>
                  <div class="flex justify-between gap-4">
                    <dt class="text-base-content/60">Cooking</dt>
                    <dd class="font-medium">{clock_range(r.times.cook)}</dd>
                  </div>
                  <div :if={r.times.rest} class="flex justify-between gap-4">
                    <dt class="text-base-content/60">Resting</dt>
                    <dd class="font-medium">{clock_range(r.times.rest)}</dd>
                  </div>
                </dl>
                <div :if={temp_label(r.dish)} class="mt-2 border-t border-base-300 pt-1.5 text-xs">
                  {temp_label(r.dish)}
                </div>
              </div>
            </div>
          </div>
        <% end %>
      </div>

      <p :if={@overview.hidden > 0} id="overview-hidden" class="mt-3 text-xs text-base-content/60">
        {if @overview.hidden == 1, do: "1 dish is", else: "#{@overview.hidden} dishes are"} outside this time.
      </p>
    </section>
    """
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <div class="pop-in flex flex-wrap items-center justify-between gap-x-6 gap-y-2 rounded-2xl hero-panel px-4 py-3">
        <div class="flex items-baseline gap-2">
          <span class="text-xs font-medium uppercase tracking-wider text-primary-content/90">Now</span>
          <span id="clock" class="text-3xl font-extrabold tabular-nums leading-none">
            {Duration.clock(@now)}<span
              id="clock-seconds"
              phx-hook=".ClockSeconds"
              phx-update="ignore"
              class="text-xl font-bold text-primary-content/90"
            >:00</span>
          </span>
          <script :type={Phoenix.LiveView.ColocatedHook} name=".ClockSeconds">
            export default {
              mounted() {
                const tick = () => {
                  this.el.textContent = ":" + String(new Date().getSeconds()).padStart(2, "0")
                }
                tick()
                this.timer = setInterval(tick, 1000)
              },
              destroyed() {
                clearInterval(this.timer)
              }
            }
          </script>
        </div>

        <div :if={@next_task} id="next-action" class="flex items-baseline gap-2">
          <span class="text-xs font-medium uppercase tracking-wider text-primary-content/90">
            Next
          </span>
          <span id="next-action-time" class="text-2xl font-extrabold tabular-nums leading-none">
            {if @next_task.at <= @now, do: "now", else: Duration.format(@next_task.at - @now)}
          </span>
          <span class="max-w-48 truncate text-sm text-primary-content/90">{verb(@next_task)}</span>
        </div>

        <div class="flex items-center gap-2">
          <span class="text-xs font-medium uppercase tracking-wider text-primary-content/90">
            Dinner
          </span>
          <button
            class="btn btn-circle btn-xs border-0 bg-white/20 text-primary-content hover:bg-white/30"
            phx-click="shift_dinner"
            phx-value-minutes="-5"
            aria-label="Dinner 5 minutes earlier"
          >
            <.icon name="hero-minus-micro" class="size-3.5" />
          </button>
          <span id="dinner-time" class="text-2xl font-extrabold tabular-nums">{Duration.clock(@serve)}</span>
          <button
            class="btn btn-circle btn-xs border-0 bg-white/20 text-primary-content hover:bg-white/30"
            phx-click="shift_dinner"
            phx-value-minutes="5"
            aria-label="Dinner 5 minutes later"
          >
            <.icon name="hero-plus-micro" class="size-3.5" />
          </button>
          <span class="text-sm text-primary-content/90">
            {if @serve > @now, do: "in #{Duration.format(@serve - @now)}", else: "now!"}
          </span>
        </div>

        <div
          id="cook-tools"
          phx-hook=".CookTools"
          phx-update="ignore"
          class="flex items-center gap-1"
        >
          <button
            type="button"
            data-sound
            aria-pressed="false"
            class="btn btn-circle btn-xs border-0 bg-white/20 text-primary-content hover:bg-white/30 aria-pressed:bg-white aria-pressed:text-primary"
            title="Chime and notify when something is due"
            aria-label="Sound alerts"
          >
            <.icon name="hero-bell-micro" class="size-3.5" />
          </button>
          <button
            type="button"
            data-big
            aria-pressed="false"
            class="btn btn-circle btn-xs border-0 bg-white/20 text-primary-content hover:bg-white/30 aria-pressed:bg-white aria-pressed:text-primary"
            title="Bigger type and buttons for the kitchen"
            aria-label="Kitchen mode"
          >
            <.icon name="hero-magnifying-glass-plus-micro" class="size-3.5" />
          </button>
        </div>
        <script :type={Phoenix.LiveView.ColocatedHook} name=".CookTools">
          // Alerts, keep-awake and kitchen mode for the cook screen (ADR 0019). All state is
          // per device, kept in localStorage; the server only says when something is due.
          export default {
            mounted() {
              this.sound = this.el.querySelector("[data-sound]")
              this.big = this.el.querySelector("[data-big]")
              this.setSound(this.read("cook:sound") === "on", false)
              this.setBig(this.read("cook:big") === "on")

              this.sound.addEventListener("click", () => this.setSound(!this.on, true))
              this.big.addEventListener("click", () => this.setBig(!this.isBig))

              this.handleEvent("tasks_due", ({tasks}) => this.alert(tasks))

              this.wake()
              this.onVisible = () => document.visibilityState === "visible" && this.wake()
              document.addEventListener("visibilitychange", this.onVisible)
            },

            destroyed() {
              document.removeEventListener("visibilitychange", this.onVisible)
              if(this.lock) this.lock.release().catch(() => {})
              document.documentElement.classList.remove("kitchen-big")
            },

            read(key) { try { return localStorage.getItem(key) } catch(_e) { return null } },
            write(key, value) { try { localStorage.setItem(key, value) } catch(_e) {} },

            setSound(on, byUser) {
              this.on = on
              this.sound.setAttribute("aria-pressed", String(on))
              this.write("cook:sound", on ? "on" : "off")
              if(on && byUser){
                this.chime()
                if("Notification" in window && Notification.permission === "default") Notification.requestPermission()
              }
            },

            setBig(on) {
              this.isBig = on
              this.big.setAttribute("aria-pressed", String(on))
              this.write("cook:big", on ? "on" : "off")
              document.documentElement.classList.toggle("kitchen-big", on)
            },

            async wake() {
              if(!("wakeLock" in navigator)) return
              try { this.lock = await navigator.wakeLock.request("screen") } catch(_e) {}
            },

            alert(tasks) {
              if(!this.on) return
              this.chime()
              if("Notification" in window && Notification.permission === "granted" && document.visibilityState !== "visible"){
                new Notification(tasks[0], {body: tasks.slice(1).join("\n") || "Time to do it", tag: "cook"})
              }
            },

            // Two short notes, no audio file needed.
            chime() {
              try {
                const ctx = this.ctx || (this.ctx = new (window.AudioContext || window.webkitAudioContext)())
                const play = (freq, at) => {
                  const osc = ctx.createOscillator()
                  const gain = ctx.createGain()
                  osc.type = "sine"
                  osc.frequency.value = freq
                  gain.gain.setValueAtTime(0.0001, at)
                  gain.gain.exponentialRampToValueAtTime(0.3, at + 0.02)
                  gain.gain.exponentialRampToValueAtTime(0.0001, at + 0.35)
                  osc.connect(gain).connect(ctx.destination)
                  osc.start(at)
                  osc.stop(at + 0.4)
                }
                play(880, ctx.currentTime)
                play(1175, ctx.currentTime + 0.25)
              } catch(_e) {}
            }
          }
        </script>

        <div id="status" class="flex flex-wrap items-center gap-2">
          <div
            :if={@behind <= 0}
            class="inline-flex items-center gap-1.5 rounded-full bg-white/20 px-3 py-1 text-sm font-semibold"
          >
            <.icon name="hero-check-circle-micro" class="size-4" /> On track
          </div>
          <div
            :if={@behind > 0}
            class="inline-flex items-center gap-1.5 rounded-full bg-warning px-3 py-1 text-sm font-semibold text-warning-content"
          >
            <.icon name="hero-clock-micro" class="size-4" /> Running {Duration.format(@behind)} behind
          </div>
          <button
            :if={@behind > 0}
            id="push-dinner"
            class="btn btn-sm rounded-full border-0 bg-white text-primary shadow hover:bg-white/90"
            phx-click="push_dinner"
          >
            Move dinner to {Duration.clock(@projected)}
          </button>
        </div>
      </div>

      <div :if={@ovens != []} id="oven-strip" class="mt-3 flex flex-wrap gap-2">
        <div
          :for={o <- @ovens}
          id={"oven-now-#{o.appliance.id}"}
          class={[
            "flex items-center gap-2 rounded-full border px-3 py-1 text-sm",
            (o.dishes != [] && "border-primary/40 bg-primary/10") || "border-base-300 bg-base-100/80"
          ]}
        >
          <.icon
            name={group_icon(o.appliance)}
            class={["size-4", (o.dishes != [] or o.preheating) && "text-primary"]}
          />
          <span class="font-semibold">{o.appliance.name}</span>
          <span :if={o.setting} class="text-xs text-base-content/70">{o.setting}</span>
          <span class="text-xs text-base-content/60">
            <%= cond do %>
              <% o.dishes != [] -> %>
                {Enum.join(o.dishes, ", ")}
              <% o.preheating -> %>
                heating up
              <% true -> %>
                free
            <% end %>
          </span>
        </div>
      </div>

      <div
        :if={@lives == [] or Enum.all?(@lives, &(&1.phase == :unscheduled))}
        class="mt-8 rounded-3xl border border-dashed border-base-300 p-8 text-center text-base-content/60"
      >
        Nothing to cook yet.
        <.link navigate={~p"/meals/#{@meal.id}/plan"} class="link link-primary">Add your dishes</.link>
        first.
      </div>

      <div
        :if={Enum.any?(@lives, &(&1.phase != :unscheduled))}
        class="mt-6 grid items-start gap-6 md:grid-cols-[19rem_minmax(0,1fr)] lg:grid-cols-[22rem_minmax(0,1fr)] xl:grid-cols-[26rem_minmax(0,1fr)]"
      >
        <div class="space-y-6 md:sticky md:top-20 md:max-h-[calc(100vh-6rem)] md:overflow-y-auto md:pr-1">
          <section>
            <h2 class="mb-3 text-sm font-semibold uppercase tracking-wider text-base-content/50">
              Up next
            </h2>
            <div
              :if={@pending == []}
              id="all-done"
              class="pop-in rounded-3xl bg-gradient-to-br from-secondary/15 to-accent/20 p-10 text-center"
            >
              <.icon name="hero-check-circle" class="size-12 text-secondary" />
              <div class="mt-3 text-2xl font-bold">Everything's done</div>
              <p class="mt-1 text-base-content/60">Time to serve. Enjoy!</p>
            </div>
            <ul :if={@pending != []} id="tasks" class="space-y-3">
              <.task_card :for={t <- @soon} task={t} now={@now} />
            </ul>
            <div :if={@later != []} class="mt-3">
              <button
                id="later-toggle"
                type="button"
                class="flex w-full items-center justify-between rounded-xl px-1 py-1 text-sm font-semibold text-base-content/60 hover:text-primary"
                phx-click={JS.toggle(to: "#later")}
              >
                <span>Later ({length(@later)}) · next at {Duration.clock(hd(@later).at)}</span>
                <.icon name="hero-chevron-down-micro" class="size-4" />
              </button>
              <ul id="later" style="display: none" class="mt-2 space-y-3">
                <.task_card :for={t <- @later} task={t} now={@now} />
              </ul>
            </div>
          </section>

          <section :if={@resting != []}>
            <h2 class="mb-3 text-sm font-semibold uppercase tracking-wider text-base-content/50">
              Resting
            </h2>
            <ul id="resting" class="space-y-2">
              <li
                :for={l <- @resting}
                class="flex items-center justify-between rounded-2xl border border-base-300 bg-base-100/90 px-4 py-3"
              >
                <button
                  id={"resting-name-#{l.entry.dish.id}"}
                  type="button"
                  phx-click={DishInfo.show(l.entry.dish)}
                  aria-haspopup="dialog"
                  title="Ingredients & times"
                  class="cursor-pointer text-left font-medium transition hover:text-primary"
                >
                  {MealDish.title(l.entry.dish)}
                  <span
                    :if={short_rest_text(l)}
                    id={"short-rest-#{l.entry.dish.id}"}
                    class="block text-xs font-normal text-base-content/60"
                  >
                    {short_rest_text(l)}
                  </span>
                </button>
                <span class="text-sm text-base-content/60">ready {Duration.clock(l.ready_at)} · {rel(
                  l.ready_at,
                  @now
                )}</span>
              </li>
            </ul>
          </section>

          <section :if={@done != []}>
            <button
              class="flex w-full items-center justify-between text-sm font-semibold uppercase tracking-wider text-base-content/50"
              phx-click={JS.toggle(to: "#done-list")}
            >
              <span>Done ({length(@done)})</span>
              <.icon name="hero-chevron-down-micro" class="size-4" />
            </button>
            <ul id="done-list" style="display: none" class="mt-3 space-y-1.5">
              <li
                :for={t <- @done}
                id={"done-#{t.entry.dish.id}-#{t.kind}"}
                class="flex items-center gap-2 text-sm text-base-content/60"
              >
                <.icon name="hero-check-circle-micro" class="size-4 text-success" />
                <button
                  id={"done-name-#{t.entry.dish.id}-#{t.kind}"}
                  type="button"
                  phx-click={DishInfo.show(t.entry.dish)}
                  aria-haspopup="dialog"
                  class="min-w-0 flex-1 cursor-pointer truncate text-left transition hover:text-primary"
                >
                  {verb(t)}
                </button>
                <button
                  class="link link-hover"
                  phx-click="undo"
                  phx-value-dish={t.entry.dish.id}
                  phx-value-kind={t.kind}
                  phx-value-event={t.event && t.event.id}
                >undo</button>
              </li>
            </ul>
          </section>

          <div class="flex flex-wrap gap-2">
            <.link
              id="run-sheet"
              navigate={~p"/meals/#{@meal.id}/sheet"}
              class="btn btn-xs rounded-full"
            >
              <.icon name="hero-printer-micro" class="size-3.5" /> Run sheet
            </.link>
            <.confirm_button
              id="finish-cooking"
              title="Finish cooking now?"
              message="Dishes that aren't done yet are left out of the result."
              confirm_label="Finish"
              on_confirm={JS.push("finish")}
              class="btn btn-xs rounded-full"
            >
              <.icon name="hero-flag-micro" class="size-3.5" /> Finish cooking
            </.confirm_button>
            <button class="btn btn-ghost btn-xs" phx-click="reset">Reset progress</button>
          </div>
        </div>

        <%!-- On phones this wrapper disappears, so In progress can come before Up next. --%>
        <div class="contents md:block md:min-w-0 md:space-y-6">
          <section :if={@cooking != []} class="order-first md:order-none">
            <h2 class="mb-3 text-sm font-semibold uppercase tracking-wider text-base-content/50">
              In progress
            </h2>
            <ul
              id="in-progress"
              class="grid grid-cols-[repeat(auto-fill,minmax(min(15rem,100%),1fr))] gap-3"
            >
              <.progress_card :for={l <- @cooking} live={l} now={@now} />
            </ul>
          </section>

          <.overview_panel :if={@overview.rows != []} overview={@overview} scale={@scale} />
        </div>
      </div>

      <.start_modal :if={@timing} timing={@timing} />
      <DishInfo.modal
        :if={@info}
        info={@info}
        entries={@entries}
        live={Enum.find(@lives, &(&1.entry.dish.id == @info.id))}
        from="cook"
      />
    </Layouts.app>
    """
  end
end
