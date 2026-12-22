defmodule CookingSchedulerWeb.DishInfo do
  @moduledoc """
  A read-only look at a meal's dish: ingredients, times, heat and steps (ADR 0047). Shared by
  the Plan and Cook screens, which keep `:info` in their assigns, and `:entries` from `Planner`.
  """
  use CookingSchedulerWeb, :html

  alias CookingScheduler.{Duration, Meals, Planner, RecipeLink}
  alias CookingScheduler.Cooking.Live
  alias CookingScheduler.Kitchen.Appliance
  alias CookingScheduler.Meals.{DishIngredient, MealDish}

  @doc "Opens the modal; the view passes the `show_info` event's id to `open/2`."
  def show(dish), do: JS.push_focus() |> JS.push("show_info", value: %{id: dish.id})

  @doc "Puts a dish of `@entries` in `@info`, or nil if it isn't in the meal any more."
  def open(socket, id) do
    info =
      if entry = Enum.find(socket.assigns.entries, &(&1.dish.id == id)),
        do: %{id: id, ingredients: Meals.list_dish_ingredients(entry.dish)}

    Phoenix.Component.assign(socket, :info, info)
  end

  @doc "Reads the open dish again after the meal has changed."
  def refresh(%{assigns: %{info: %{id: id}}} = socket), do: open(socket, id)
  def refresh(socket), do: socket

  attr :info, :map, required: true
  attr :entries, :list, required: true
  attr :live, :any, default: nil, doc: "the dish's `Cooking.Live`, for real times on the day"
  attr :from, :string, default: nil, doc: ~s("cook" brings the dish page's back link here)

  def modal(assigns) do
    entry = Enum.find(assigns.entries, &(&1.dish.id == assigns.info.id))

    assigns =
      assign(assigns,
        dish: entry.dish,
        facts: facts(entry),
        times: times(entry, assigns.live),
        path: page_path(entry.dish, assigns.from)
      )

    ~H"""
    <div
      id="dish-info"
      role="dialog"
      aria-modal="true"
      aria-labelledby="dish-info-title"
      class="fixed inset-0 z-[100] flex items-end justify-center sm:items-center sm:p-4"
      phx-window-keydown="close_info"
      phx-key="escape"
      phx-remove={JS.pop_focus()}
    >
      <div class="absolute inset-0 bg-base-content/30 backdrop-blur-sm" phx-click="close_info"></div>
      <.focus_wrap
        id="dish-info-panel"
        class="glass pop-in relative max-h-[90vh] w-full max-w-md overflow-y-auto rounded-t-[1.75rem] p-6 shadow-2xl sm:rounded-[1.75rem]"
      >
        <div class="flex items-start justify-between gap-3">
          <h2 id="dish-info-title" class="text-xl font-bold tracking-tight">
            {MealDish.title(@dish)}
          </h2>
          <button
            id="dish-info-close"
            type="button"
            class="btn btn-sm btn-circle btn-ghost -mr-2 -mt-1"
            phx-click="close_info"
            aria-label="Close"
          >
            <.icon name="hero-x-mark" class="size-5" />
          </button>
        </div>
        <p :if={@facts != []} id="dish-info-facts" class="mt-0.5 text-sm text-base-content/70">
          {Enum.join(@facts, " · ")}
        </p>

        <section class="mt-5">
          <h3 class="text-xs font-semibold uppercase tracking-wider text-base-content/60">
            Ingredients
            <span :if={@dish.batches > 1} class="normal-case tracking-normal">
              for all {@dish.batches} lots
            </span>
          </h3>
          <p :if={@info.ingredients == []} class="mt-1.5 text-sm text-base-content/60">
            None listed.
          </p>
          <ul :if={@info.ingredients != []} id="dish-info-ingredients" class="mt-1">
            <li
              :for={di <- @info.ingredients}
              class="flex items-baseline justify-between gap-4 border-b border-base-content/10 py-1.5 last:border-0"
            >
              <span>{di.ingredient.name}</span>
              <span class="shrink-0 font-semibold tabular-nums">
                {DishIngredient.format(di, @dish.batches)}
              </span>
            </li>
          </ul>
        </section>

        <section :if={@times != []} class="mt-5">
          <h3 class="text-xs font-semibold uppercase tracking-wider text-base-content/60">Times</h3>
          <dl id="dish-info-times" class="mt-1">
            <div
              :for={{label, length, at} <- @times}
              class="flex items-baseline gap-4 border-b border-base-content/10 py-1.5 tabular-nums last:border-0"
            >
              <dt class="w-12">{label}</dt>
              <dd class="font-semibold">{Duration.format(length)}</dd>
              <dd class="ml-auto text-sm text-base-content/70">{at}</dd>
            </div>
          </dl>
        </section>

        <.text id="dish-info-prep-steps" title="Prep" text={@dish.prep_steps} />
        <.text id="dish-info-cook-steps" title="Cooking" text={@dish.cook_steps} />
        <.text id="dish-info-notes" title="Notes" text={@dish.notes} />

        <div class="mt-6 flex flex-wrap justify-end gap-2">
          <a
            :if={RecipeLink.host(@dish.link)}
            href={@dish.link}
            target="_blank"
            rel="noopener"
            class="btn btn-glass btn-sm rounded-full"
          >
            <.icon name="hero-arrow-top-right-on-square-micro" class="size-4" /> Recipe
          </a>
          <.link id="dish-info-page" navigate={@path} class="btn btn-glass btn-sm rounded-full">
            <.icon name="hero-pencil-micro" class="size-4" /> Full details
          </.link>
        </div>
      </.focus_wrap>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :title, :string, required: true
  attr :text, :string, required: true

  defp text(assigns) do
    ~H"""
    <section :if={@text not in [nil, ""]} class="mt-5">
      <h3 class="text-xs font-semibold uppercase tracking-wider text-base-content/60">{@title}</h3>
      <p id={@id} class="mt-1.5 whitespace-pre-line text-sm" phx-no-format>{@text}</p>
    </section>
    """
  end

  defp page_path(dish, nil), do: ~p"/meals/#{dish.meal_id}/dishes/#{dish.id}"
  defp page_path(dish, from), do: ~p"/meals/#{dish.meal_id}/dishes/#{dish.id}?#{[from: from]}"

  defp facts(%{dish: d, resource: resource}) do
    Enum.filter(
      [
        MealDish.sized?(d) && MealDish.size_text(d.size, d.size_unit),
        d.method == :oven && temp(d),
        resource && resource.name,
        MealDish.done_temp_text(d)
      ],
      &is_binary/1
    )
  end

  defp temp(%{temp: nil}), do: nil
  defp temp(%{temp: t, temp_unit: :gas_mark}), do: "Gas mark #{Appliance.fmt_temp(t, :gas_mark)}"

  defp temp(%{temp: t, temp_unit: u}),
    do: Appliance.fmt_temp(t, u) <> Appliance.temp_unit_label(u)

  # `{label, minutes, when}` rows. On the day they follow what has really happened.
  defp times(%{dish: d} = entry, live) do
    {cook_at, off_at, ready_at} =
      case live do
        %Live{phase: phase} = l when phase != :unscheduled -> {l.cook_at, l.off_at, l.ready_at}
        _ -> {entry.cook_at, entry.out_at, entry.serve_at}
      end

    cook = if live, do: off_at - cook_at, else: Planner.total_minutes(d)
    cooks? = Planner.total_minutes(d) > 0

    Enum.filter(
      [
        d.prep_minutes > 0 && {"Prep", d.prep_minutes, prep_when(entry, cooks?)},
        cooks? && {"Cook", cook, span(cook_at, off_at)},
        cooks? && d.rest_minutes > 0 && {"Rest", ready_at - off_at, span(off_at, ready_at)}
      ],
      &is_tuple/1
    )
  end

  defp prep_when(%{dish: %{prep_day: :day_before}}, _cooks?), do: "The day before"
  defp prep_when(%{dish: %{prep_day: :morning_of}}, _cooks?), do: "In the morning"
  defp prep_when(_entry, false), do: nil
  defp prep_when(%{dish: d, prep_at: at}, true), do: span(at, at + d.prep_minutes)

  defp span(from, to), do: "#{Duration.clock(from)} – #{Duration.clock(to)}"
end
