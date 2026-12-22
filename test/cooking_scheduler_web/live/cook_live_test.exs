defmodule CookingSchedulerWeb.CookLiveTest do
  use CookingSchedulerWeb.ConnCase

  import Phoenix.LiveViewTest

  alias CookingScheduler.{Kitchen, Meals}

  defp meal, do: hd(Meals.list_meals())
  defp dishes, do: Meals.list_meal_dishes(meal())
  defp cook_path, do: "/meals/#{meal().id}/cook"

  defp set_clock(hour, minute),
    do: Application.put_env(:cooking_scheduler, :clock_value, hour * 60 + minute)

  setup do
    Application.put_env(:cooking_scheduler, :clock, fn ->
      Application.get_env(:cooking_scheduler, :clock_value)
    end)

    set_clock(5, 0)

    on_exit(fn ->
      Application.delete_env(:cooking_scheduler, :clock)
      Application.delete_env(:cooking_scheduler, :clock_value)
    end)

    {:ok, _} = Kitchen.add_oven(:gas_mark)
    {:ok, _} = Kitchen.add_oven(:gas_mark)
    for size <- [:medium, :medium, :medium, :large], do: {:ok, _} = Kitchen.adjust_rings(size, 1)
    {:ok, _} = Kitchen.add_other("Grill")

    {:ok, _} = Meals.load_starter_dishes(elem(Meals.create_meal(), 1), Kitchen.list_appliances())

    turkey = Enum.find(dishes(), &(&1.name =~ "Turkey"))
    # the starter menu has the turkey already prepped; un-prep it so there's a prep task to do
    {:ok, turkey} = Meals.set_prepped(turkey, false)
    %{turkey: turkey}
  end

  test "dishes already prepped have no prep task waiting", %{conn: conn} do
    potatoes = Enum.find(dishes(), &(&1.name == "Roast potatoes"))
    {:ok, lv, _} = live(conn, cook_path())
    refute has_element?(lv, "#task-#{potatoes.id}-prep")
  end

  test "shows the clock, dinner time and what's coming up", %{conn: conn, turkey: turkey} do
    {:ok, lv, html} = live(conn, cook_path())

    assert has_element?(lv, "#clock", "05:00")
    assert has_element?(lv, "#dinner-time", "13:30")
    assert has_element?(lv, "#status", "On track")
    # first job of the day: prep the turkey at 06:00, in the oven at 07:00
    assert has_element?(lv, "#task-#{turkey.id}-prep", "Prep Turkey")
    assert html =~ ~r/Put Turkey \(6\.1 kg\) in Oven/

    assert html =~ "Gas mark 7"
  end

  test "the clock moves on", %{conn: conn, turkey: turkey} do
    {:ok, lv, _} = live(conn, cook_path())
    set_clock(6, 20)
    send(lv.pid, :tick)
    assert has_element?(lv, "#clock", "06:20")
    # prep was due at 06:00 and isn't done
    assert has_element?(lv, "#task-#{turkey.id}-prep", "late")
  end

  test "marking things done moves them along and records the real time", %{
    conn: conn,
    turkey: turkey
  } do
    set_clock(7, 5)
    {:ok, lv, _} = live(conn, cook_path())

    lv |> element("#task-#{turkey.id}-prep button[phx-click=complete]") |> render_click()
    assert Meals.get_meal_dish!(turkey.id).prepped

    lv |> element("#task-#{turkey.id}-start button[phx-click=complete]") |> render_click()
    assert Meals.get_meal_dish!(turkey.id).cook_started_at == 7 * 60 + 5

    # now in progress, with an out time of actual start + 4h30
    assert has_element?(lv, "#cooking-#{turkey.id}", "Out at")
    assert has_element?(lv, "#cooking-#{turkey.id}", "11:35")
    refute has_element?(lv, "#task-#{turkey.id}-start")
  end

  test "starting late pushes dinner back and one tap moves it", %{conn: conn, turkey: turkey} do
    set_clock(8, 30)
    {:ok, lv, _} = live(conn, cook_path())
    # the turkey should've gone in at 07:00 and hasn't: even with half its 2h rest, dinner is
    # projected 30 min late
    assert has_element?(lv, "#status", "Running 30m behind")
    assert has_element?(lv, "#push-dinner", "14:00")

    lv |> element("#push-dinner") |> render_click()
    assert has_element?(lv, "#dinner-time", "14:00")
    assert meal().serve_at == ~T[14:00:00]
    assert has_element?(lv, "#status", "On track")
    # ...and the turkey's start slid with it
    assert has_element?(lv, "#task-#{turkey.id}-start", "08:30")
  end

  test "taking longer: extra time extends the out time and the projected dinner", %{
    conn: conn,
    turkey: turkey
  } do
    set_clock(8, 0)
    {:ok, lv, _} = live(conn, cook_path())
    lv |> element("#task-#{turkey.id}-start button[phx-click=complete]") |> render_click()
    # an hour late, which comes out of its rest
    assert has_element?(lv, "#status", "On track")
    assert has_element?(lv, "#short-rest-#{turkey.id}", "Rests 1h of 2h")

    lv |> element("#cooking-#{turkey.id} button", "+15m") |> render_click()
    assert Meals.get_meal_dish!(turkey.id).extra_minutes == 15
    assert has_element?(lv, "#cooking-#{turkey.id}", "12:45")
    assert has_element?(lv, "#status", "Running 15m behind")
    assert has_element?(lv, "#push-dinner", "13:45")
  end

  describe "correcting when a dish started" do
    setup %{conn: conn, turkey: turkey} do
      set_clock(8, 20)
      {:ok, _} = Meals.start_cooking(turkey, 8 * 60 + 20)
      {:ok, lv, _} = live(conn, cook_path())
      refute has_element?(lv, "#start-modal")
      lv |> element("#timing-#{turkey.id}") |> render_click()
      %{lv: lv}
    end

    defp save_start(lv, time),
      do: lv |> form("#start-form", start: %{time: time}) |> render_submit()

    test "an earlier time moves the out time and dinner", %{lv: lv, turkey: turkey} do
      assert has_element?(lv, "#start-form input[type=time][value='08:20']")
      assert has_element?(lv, "#status", "Running 20m behind")

      save_start(lv, "08:00")

      refute has_element?(lv, "#start-modal")
      assert Meals.get_meal_dish!(turkey.id).cook_started_at == 8 * 60
      assert has_element?(lv, "#cooking-#{turkey.id}", "12:30")
      assert has_element?(lv, "#status", "On track")
    end

    test "a time still to come or left empty is refused", %{lv: lv, turkey: turkey} do
      for time <- ["08:21", ""] do
        save_start(lv, time)
        assert has_element?(lv, "#start-form .text-error")
        assert Meals.get_meal_dish!(turkey.id).cook_started_at == 8 * 60 + 20
      end

      save_start(lv, "08:20")
      refute has_element?(lv, "#start-modal")
    end

    test "cancelling changes nothing", %{lv: lv, turkey: turkey} do
      lv |> element("#start-cancel") |> render_click()
      refute has_element?(lv, "#start-modal")
      assert Meals.get_meal_dish!(turkey.id).cook_started_at == 8 * 60 + 20
    end

    test "a dish taken out meanwhile is left alone", %{lv: lv, turkey: turkey} do
      {:ok, _} = Meals.finish_cooking(Meals.get_meal_dish!(turkey.id), 8 * 60 + 20)
      save_start(lv, "08:00")
      refute has_element?(lv, "#start-modal")
      assert Meals.get_meal_dish!(turkey.id).cook_started_at == 8 * 60 + 20
    end
  end

  test "out of the oven goes to resting", %{conn: conn, turkey: turkey} do
    set_clock(7, 0)
    {:ok, lv, _} = live(conn, cook_path())
    lv |> element("#task-#{turkey.id}-start button[phx-click=complete]") |> render_click()

    set_clock(11, 30)
    send(lv.pid, :tick)
    refute has_element?(lv, "#task-#{turkey.id}-out")
    lv |> element("#out-#{turkey.id}") |> render_click()

    assert has_element?(lv, "#resting", "Turkey (6.1 kg)")
    assert has_element?(lv, "#resting", "13:30")
    refute has_element?(lv, "#cooking-#{turkey.id}")
  end

  test "undo puts a step back", %{conn: conn, turkey: turkey} do
    set_clock(7, 0)
    {:ok, lv, _} = live(conn, cook_path())
    lv |> element("#task-#{turkey.id}-start button[phx-click=complete]") |> render_click()
    assert has_element?(lv, "#done-#{turkey.id}-start")

    lv |> element("#done-#{turkey.id}-start button", "undo") |> render_click()
    assert Meals.get_meal_dish!(turkey.id).cook_started_at == nil
    assert has_element?(lv, "#task-#{turkey.id}-start")
  end

  test "dinner time can be nudged either way", %{conn: conn} do
    {:ok, lv, _} = live(conn, cook_path())
    lv |> element(~s|button[aria-label="Dinner 5 minutes later"]|) |> render_click()
    assert has_element?(lv, "#dinner-time", "13:35")
    lv |> element(~s|button[aria-label="Dinner 5 minutes earlier"]|) |> render_click()
    lv |> element(~s|button[aria-label="Dinner 5 minutes earlier"]|) |> render_click()
    assert has_element?(lv, "#dinner-time", "13:25")
  end

  test "reset clears progress but keeps the plan", %{conn: conn, turkey: turkey} do
    set_clock(7, 0)
    {:ok, lv, _} = live(conn, cook_path())
    lv |> element("#task-#{turkey.id}-start button[phx-click=complete]") |> render_click()
    lv |> element("#cooking-#{turkey.id} button", "+10m") |> render_click()
    lv |> element("button", "Reset progress") |> render_click()

    assert %{cook_started_at: nil, extra_minutes: 0, name: "Turkey (6.1 kg)"} =
             Meals.get_meal_dish!(turkey.id)
  end

  test "progress made on one device shows on every open cook screen", %{
    conn: conn,
    turkey: turkey
  } do
    set_clock(7, 0)
    {:ok, phone, _} = live(conn, cook_path())
    {:ok, tablet, _} = live(Phoenix.ConnTest.build_conn(), cook_path())

    phone |> element("#task-#{turkey.id}-prep button[phx-click=complete]") |> render_click()
    assert has_element?(tablet, "#done-#{turkey.id}-prep")

    for d <- dishes() do
      Meals.set_prepped(d, true)
      Meals.start_cooking(d, 8 * 60)
      Meals.finish_cooking(Meals.get_meal_dish!(d.id), 9 * 60)
    end

    assert has_element?(phone, "#all-done")
    assert has_element?(tablet, "#all-done")
  end

  test "an empty meal points you to the dishes screen", %{conn: conn} do
    for d <- dishes(), do: Meals.delete_meal_dish(d)
    {:ok, _lv, html} = live(conn, cook_path())
    assert html =~ "Nothing to cook yet"
  end

  test "finishing cooking ends the meal and opens its summary", %{conn: conn, turkey: turkey} do
    {:ok, _} = Meals.start_cooking(turkey, 420)
    {:ok, lv, _} = live(conn, cook_path())

    confirm_dialog(lv, "finish-cooking")
    assert_redirect(lv, ~p"/meals/#{turkey.meal_id}/summary")
    assert [%{status: :complete}] = Meals.list_meal_summaries()
  end

  test "shows the whole meal on one timeline", %{conn: conn, turkey: turkey} do
    {:ok, lv, _} = live(conn, cook_path())

    assert has_element?(lv, "#overview")
    assert has_element?(lv, "#overview-row-#{turkey.id}")
    assert has_element?(lv, "[id^=overview-group-label-]")
    assert has_element?(lv, "#overview-tip-#{turkey.id}[role=tooltip]")
    assert has_element?(lv, "#overview-now")
    assert has_element?(lv, "#overview-serve-#{13 * 60 + 30}")
  end

  test "the timeline has the same appliance blocks as the plan's kitchen load", %{
    conn: conn,
    turkey: turkey
  } do
    {:ok, plan, _} = live(conn, ~p"/meals/#{turkey.meal_id}/plan")
    {:ok, cook, _} = live(conn, cook_path())

    blocks = fn lv, selector, prefix ->
      lv
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.query(selector)
      |> LazyHTML.attribute("id")
      |> Enum.map(&String.replace_prefix(&1, prefix, ""))
    end

    busy =
      plan
      |> blocks.("#kitchen-load [id^=load-][id$=-slots]:has([id^=load-bar-])", "load-")
      |> Enum.map(&String.replace_suffix(&1, "-slots", ""))

    assert busy != []

    # Dishes with no appliance aren't on the plan's graph; here they come last.
    assert blocks.(cook, "[id^=overview-group-label-]", "overview-group-label-") ==
             busy ++ ["none"]

    assert has_element?(cook, "#overview-group-rings-medium")
  end

  test "an appliance's status and the dish's bar follow the cooking", %{
    conn: conn,
    turkey: turkey
  } do
    {:ok, lv, _} = live(conn, cook_path())
    refute has_element?(lv, "[id^=overview-group-label-]", "1 in now")
    refute has_element?(lv, "#overview-row-#{turkey.id} .bg-primary")

    {:ok, _} = Meals.start_cooking(turkey, 300)
    {:ok, lv, _} = live(conn, cook_path())
    assert has_element?(lv, "[id^=overview-group-label-]", "1 in now")
    assert has_element?(lv, "#overview-row-#{turkey.id} .bg-primary")
  end

  test "dishes in progress are apart from up next, soonest out first", %{
    conn: conn,
    turkey: turkey
  } do
    other = Enum.find(dishes(), &(&1.name =~ "Roast potatoes"))
    {:ok, _} = Meals.start_cooking(turkey, 300)
    {:ok, _} = Meals.start_cooking(other, 300)
    {:ok, lv, _} = live(conn, cook_path())

    ids =
      lv
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.query("#in-progress > li")
      |> LazyHTML.attribute("id")

    assert ids == ["cooking-#{other.id}", "cooking-#{turkey.id}"]
    refute has_element?(lv, "div:has(> section > #tasks) #in-progress")
  end

  describe "time scale" do
    test "starts with the whole meal and zooms to the next hour", %{conn: conn, turkey: turkey} do
      {:ok, lv, _} = live(conn, cook_path())
      assert has_element?(lv, "#overview-scale-all[aria-pressed=true]")
      refute has_element?(lv, "#overview-hidden")

      lv |> element("#overview-scale-1h") |> render_click()

      assert has_element?(lv, "#overview-scale-1h[aria-pressed=true]")
      assert has_element?(lv, "#overview-now")
      assert has_element?(lv, "#overview-hidden")
      # Dinner at 13:30 is well past 06:00.
      refute has_element?(lv, "#overview-serve-#{13 * 60 + 30}")

      lv |> element("#overview-scale-all") |> render_click()
      assert has_element?(lv, "#overview-row-#{turkey.id}")
      refute has_element?(lv, "#overview-hidden")
    end

    test "from now drops dishes that are finished with", %{conn: conn, turkey: turkey} do
      {:ok, turkey} = Meals.start_cooking(turkey, 300)
      {:ok, _} = Meals.finish_cooking(turkey, 400)
      set_clock(12, 0)
      {:ok, lv, _} = live(conn, cook_path())
      assert has_element?(lv, "#overview-row-#{turkey.id}")

      lv |> element("#overview-scale-rest") |> render_click()
      refute has_element?(lv, "#overview-row-#{turkey.id}")
      assert has_element?(lv, "#overview-serve-#{13 * 60 + 30}")
    end

    test "every scale draws at any point in the day", %{conn: conn} do
      for hour <- [5, 9, 12, 13, 15], scale <- ~w(all rest 2h 1h) do
        set_clock(hour, 20)
        {:ok, lv, _} = live(conn, cook_path())
        lv |> element("#overview-scale-#{scale}") |> render_click()
        assert has_element?(lv, "#overview-now")
      end
    end

    test "ignores a scale it doesn't know", %{conn: conn} do
      {:ok, lv, _} = live(conn, cook_path())
      render_hook(lv, "set_scale", %{"scale" => "nope"})
      assert has_element?(lv, "#overview-scale-all[aria-pressed=true]")
    end
  end

  describe "oven tasks and alerts" do
    test "preheating the oven is a task, ticked off and undone like any other", %{
      conn: conn,
      turkey: turkey
    } do
      set_clock(6, 40)
      {:ok, lv, _} = live(conn, cook_path())
      # turkey in at 07:00, the oven's default preheat is 15 minutes
      assert has_element?(lv, "#task-#{turkey.id}-preheat", "06:45")
      assert has_element?(lv, "#task-#{turkey.id}-preheat", "Switch on")
      assert has_element?(lv, "#task-#{turkey.id}-preheat", "Gas mark 7")

      lv |> element("#task-#{turkey.id}-preheat button[phx-click=complete]") |> render_click()
      refute has_element?(lv, "#task-#{turkey.id}-preheat")
      assert has_element?(lv, "#done-#{turkey.id}-preheat")
      assert has_element?(lv, "#oven-strip", "heating up")

      lv |> element("#done-#{turkey.id}-preheat button", "undo") |> render_click()
      assert has_element?(lv, "#task-#{turkey.id}-preheat")
      assert meal().oven_marks == []
    end

    test "the oven strip shows what's in each oven", %{conn: conn, turkey: turkey} do
      set_clock(7, 0)
      {:ok, lv, _} = live(conn, cook_path())
      lv |> element("#task-#{turkey.id}-start button[phx-click=complete]") |> render_click()
      assert has_element?(lv, "#oven-strip", "Turkey (6.1 kg)")
      assert has_element?(lv, "#oven-strip", "Gas mark 7")
    end

    test "only the next few tasks are shown in full; the rest fold away", %{conn: conn} do
      {:ok, lv, _} = live(conn, cook_path())
      assert has_element?(lv, "#later-toggle", "Later (")
      assert has_element?(lv, "#later")
    end

    test "the browser is told when something becomes due", %{conn: conn, turkey: turkey} do
      set_clock(5, 50)
      {:ok, lv, _} = live(conn, cook_path())
      # prep the turkey is due at 06:00: not yet
      refute_push_event(lv, "tasks_due", %{})

      set_clock(5, 56)
      send(lv.pid, :tick)
      assert_push_event(lv, "tasks_due", %{tasks: tasks})
      assert "Prep Turkey (6.1 kg)" in tasks
      _ = turkey
    end

    test "has the alert and kitchen-mode controls and a run sheet link", %{conn: conn} do
      {:ok, lv, _} = live(conn, cook_path())
      assert has_element?(lv, "#cook-tools [data-sound]")
      assert has_element?(lv, "#cook-tools [data-big]")

      assert has_element?(
               lv,
               "#run-sheet[href='#{cook_path() |> String.replace("cook", "sheet")}']"
             )
    end
  end

  test "the run sheet lists the whole day in order", %{conn: conn} do
    {:ok, lv, html} = live(conn, "/meals/#{meal().id}/sheet")
    assert has_element?(lv, "#sheet-morning")
    assert has_element?(lv, "#print-sheet")
    assert html =~ "Switch on"
    assert html =~ "In: Turkey (6.1 kg)"
    assert html =~ ~r/06:45.*07:00/s
  end

  test "a dish with an inside temperature says so while it cooks", %{conn: conn, turkey: turkey} do
    {:ok, turkey} = Meals.update_meal_dish(turkey, %{done_temp: "74"})
    {:ok, _} = Meals.start_cooking(turkey, 300)

    {:ok, lv, _} = live(conn, cook_path())
    assert has_element?(lv, "#cooking-done-temp-#{turkey.id}", "Done at 74°C inside")
  end

  test "steps show with the task they're for, then while cooking", %{conn: conn, turkey: turkey} do
    {:ok, _} =
      Meals.update_meal_dish(turkey, %{prep_steps: "Butter the skin", cook_steps: "Baste hourly"})

    set_clock(7, 0)
    {:ok, lv, _} = live(conn, cook_path())
    assert has_element?(lv, "#steps-#{turkey.id}-prep", "Butter the skin")
    assert has_element?(lv, "#steps-#{turkey.id}-start", "Baste hourly")

    {:ok, sheet, _} = live(conn, "/meals/#{meal().id}/sheet")
    assert has_element?(sheet, ".sheet-steps", "Butter the skin")
    assert has_element?(sheet, ".sheet-steps", "Baste hourly")

    lv |> element("#task-#{turkey.id}-start button[phx-click=complete]") |> render_click()
    assert has_element?(lv, "#cooking-steps-#{turkey.id}", "Baste hourly")
  end
end
