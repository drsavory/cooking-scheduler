defmodule CookingSchedulerWeb.DishBatchesTest do
  @moduledoc "Making more than one lot of a dish (ADR 0044)."
  use CookingSchedulerWeb.ConnCase

  import Phoenix.LiveViewTest

  alias CookingScheduler.{Kitchen, Meals}

  setup do
    {:ok, _} = Kitchen.add_oven(:celsius)
    {:ok, meal} = Meals.create_meal(%{name: "Sunday roast"})

    {:ok, dish} =
      Meals.create_meal_dish(meal, %{
        name: "Yorkshire puddings",
        method: :oven,
        temp: 220,
        temp_unit: :celsius,
        cook_minutes: 25,
        prep_minutes: 10
      })

    {:ok, _} = Meals.add_ingredient(dish, "Flour", "600", "g")
    {:ok, _} = Meals.add_ingredient(dish, "Eggs", "4")
    {:ok, _} = Meals.add_ingredient(dish, "Salt")
    %{meal: meal, dish: Meals.get_meal_dish!(dish.id)}
  end

  defp double(dish) do
    {:ok, dish} = Meals.update_meal_dish(dish, %{batches: 2})
    dish
  end

  test "is set on the plan row", %{conn: conn, meal: meal, dish: dish} do
    {:ok, lv, _} = live(conn, ~p"/meals/#{meal.id}/plan")
    refute has_element?(lv, "#show-dish-#{dish.id}", "×")

    lv |> form("#dish-#{dish.id}-form", meal_dish: %{batches: "2"}) |> render_change()

    assert has_element?(lv, "#show-dish-#{dish.id}", "Yorkshire puddings ×2")
    assert has_element?(lv, "#show-dish-#{dish.id}", "2/3 oven")
    assert %{batches: 2, cook_minutes: 25} = Meals.get_meal_dish!(dish.id)
  end

  test "multiplies the shopping list but not the recipe", %{meal: meal, dish: dish} do
    double(dish)

    assert [eggs, flour, salt] = Meals.shopping_list(meal)
    assert eggs.amounts == [{8.0, nil}]
    assert flour.amounts == [{1.2, :kg}]
    assert flour.dishes == ["Yorkshire puddings ×2"]
    assert salt.amounts == []

    recipe = Meals.get_dish!(dish.dish_id)
    assert [4.0, 600.0, nil] = recipe |> Meals.list_dish_ingredients() |> Enum.map(& &1.amount)
  end

  test "shows on the prep, cook and run sheet screens", %{conn: conn, meal: meal, dish: dish} do
    double(dish)

    {:ok, prep, _} = live(conn, ~p"/meals/#{meal.id}/prep")
    assert has_element?(prep, "#ingredient-status-#{dish.id}", "Flour (1.2 kg)")
    assert has_element?(prep, "#prep-#{dish.id}", "Yorkshire puddings ×2")

    for screen <- ["cook", "sheet"] do
      {:ok, lv, _} = live(conn, "/meals/#{meal.id}/#{screen}")
      assert has_element?(lv, "main", "Yorkshire puddings ×2")
    end
  end

  test "the dish's page says its amounts are for one lot", %{conn: conn, meal: meal, dish: dish} do
    {:ok, lv, _} = live(conn, ~p"/meals/#{meal.id}/dishes/#{dish.id}")
    refute has_element?(lv, "#ingredients-per-lot")

    lv |> element("#edit-dish") |> render_click()
    lv |> form("#dish-form", dish: %{batches: "2"}) |> render_submit()

    assert has_element?(lv, "#ingredients-per-lot", "one lot")
    assert Meals.get_meal_dish!(dish.id).batches == 2
  end

  test "is kept when the meal is copied", %{meal: meal, dish: dish} do
    double(dish)
    {:ok, copy} = Meals.create_meal_from(meal)
    assert [%{batches: 2}] = Meals.list_meal_dishes(copy)
  end

  test "has to be a sensible number", %{dish: dish} do
    for n <- [0, 7, nil], do: assert({:error, _} = Meals.update_meal_dish(dish, %{batches: n}))
  end
end
