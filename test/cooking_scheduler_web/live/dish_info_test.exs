defmodule CookingSchedulerWeb.DishInfoTest do
  use CookingSchedulerWeb.ConnCase

  import Phoenix.LiveViewTest

  alias CookingScheduler.{Kitchen, Meals}

  setup do
    Application.put_env(:cooking_scheduler, :clock, fn -> 9 * 60 end)
    on_exit(fn -> Application.delete_env(:cooking_scheduler, :clock) end)

    {:ok, _} = Kitchen.add_oven(:gas_mark)
    {:ok, meal} = Meals.create_meal()
    {:ok, meal} = Meals.update_meal(meal, %{serve_at: ~T[13:00:00]})

    {:ok, dish} =
      Meals.create_meal_dish(meal, %{
        name: "Yorkshire puddings",
        method: :oven,
        temp: 7,
        temp_unit: :gas_mark,
        prep_minutes: 10,
        cook_minutes: 60,
        rest_minutes: 20,
        batches: 2,
        prep_steps: "Whisk the batter"
      })

    {:ok, _} = Meals.add_ingredient(dish, "Flour", "140", "g")
    %{meal: meal, dish: Meals.get_meal_dish!(dish.id)}
  end

  test "tapping a dish on the plan shows its ingredients and times", ctx do
    {:ok, lv, _} = live(ctx.conn, ~p"/meals/#{ctx.meal.id}/plan")
    refute has_element?(lv, "#dish-info")

    lv |> element("#show-dish-#{ctx.dish.id}") |> render_click()

    assert has_element?(lv, "#dish-info-title", "Yorkshire puddings ×2")
    # for both lots
    assert has_element?(lv, "#dish-info-ingredients li", "280 g")
    assert has_element?(lv, "#dish-info-times", "11:40 – 12:40")
    assert has_element?(lv, "#dish-info-facts", "Gas mark 7")
    assert has_element?(lv, "#dish-info-prep-steps", "Whisk the batter")

    lv |> element("#dish-info-close") |> render_click()
    refute has_element?(lv, "#dish-info")
  end

  test "every mention of a dish while cooking opens it, with the real times", ctx do
    %{dish: dish} = ctx
    {:ok, lv, _} = live(ctx.conn, ~p"/meals/#{ctx.meal.id}/cook")

    opens = fn selector ->
      lv |> element(selector) |> render_click()
      assert has_element?(lv, "#dish-info-ingredients li", "Flour")
    end

    for id <- [
          "task-name-#{dish.id}-start",
          "details-#{dish.id}-start",
          "overview-row-#{dish.id}"
        ],
        do: opens.("##{id}")

    {:ok, dish} = Meals.start_cooking(dish, 8 * 60 + 30)
    opens.("#cooking-name-#{dish.id}")
    assert has_element?(lv, "#dish-info-times", "08:30 – 09:30")

    {:ok, _} = Meals.finish_cooking(dish, 8 * 60 + 50)
    opens.("#resting-name-#{dish.id}")
    opens.("#done-name-#{dish.id}-start")
  end

  test "the prep screen opens the same look at a dish from either section", ctx do
    {:ok, lv, _} = live(ctx.conn, ~p"/meals/#{ctx.meal.id}/prep")
    refute has_element?(lv, "#dish-info")

    lv |> element("#show-dish-ingredients-#{ctx.dish.id}") |> render_click()
    assert has_element?(lv, "#dish-info-title", "Yorkshire puddings ×2")
    assert has_element?(lv, "#dish-info-ingredients li", "280 g")
    assert has_element?(lv, "#dish-info-prep-steps", "Whisk the batter")

    assert has_element?(
             lv,
             ~s|#dish-info-page[href="/meals/#{ctx.meal.id}/dishes/#{ctx.dish.id}?from=prep"]|
           )

    # Ticking behind the modal keeps it open and in step.
    lv |> element("#tick-prepped-#{ctx.dish.id}") |> render_click()
    assert Meals.get_meal_dish!(ctx.dish.id).prepped
    assert has_element?(lv, "#dish-info")

    lv |> element("#dish-info-close") |> render_click()
    refute has_element?(lv, "#dish-info")

    lv |> element("#show-dish-prep-#{ctx.dish.id}") |> render_click()
    assert has_element?(lv, "#dish-info-title", "Yorkshire puddings ×2")
    lv |> element("#dish-info-close") |> render_click()

    # The tick itself still ticks, and opens nothing.
    lv |> element("#tick-ingredients-#{ctx.dish.id}") |> render_click()
    assert Meals.get_meal_dish!(ctx.dish.id).ingredients_in
    refute has_element?(lv, "#dish-info")
  end

  test "stays up to date, and closes if the dish leaves the meal", ctx do
    {:ok, lv, _} = live(ctx.conn, ~p"/meals/#{ctx.meal.id}/cook")
    lv |> element("#task-name-#{ctx.dish.id}-start") |> render_click()

    {:ok, dish} = Meals.update_meal_dish(ctx.dish, %{batches: 1})
    assert has_element?(lv, "#dish-info-ingredients li", "140 g")

    {:ok, _} = Meals.delete_meal_dish(dish)
    refute has_element?(lv, "#dish-info")
  end
end
