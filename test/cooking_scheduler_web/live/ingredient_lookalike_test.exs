defmodule CookingSchedulerWeb.IngredientLookalikeTest do
  use CookingSchedulerWeb.ConnCase

  import Phoenix.LiveViewTest

  alias CookingScheduler.Meals
  alias CookingScheduler.Meals.IngredientDraft

  setup do
    {:ok, meal} = Meals.create_meal(%{name: "Sunday", date: ~D[2026-12-20]})
    {:ok, roast} = Meals.create_meal_dish(meal, %{name: "Roast veg", method: :appliance})
    {:ok, soup} = Meals.create_meal_dish(meal, %{name: "Soup", method: :appliance})
    %{meal: meal, roast: roast, soup: soup}
  end

  defp names, do: Enum.map(Meals.list_ingredients(), & &1.name)
  defp amounts(dish), do: Enum.map(Meals.list_dish_ingredients(dish), &{&1.amount, &1.unit})

  test "a plural uses the ingredient already there", %{roast: roast, soup: soup} do
    {:ok, _} = Meals.add_ingredient(roast, "Carrot", 2)
    {:ok, _} = Meals.add_ingredient(soup, "carrots", 3)
    assert names() == ["Carrot"]
  end

  test "an ingredient on two lines of a list is totalled", %{soup: soup} do
    drafts = IngredientDraft.from_lines(["1 onion", "2 onions, sliced"])
    assert %{added: [_], skipped: []} = Meals.add_ingredient_drafts(soup, drafts)
    assert amounts(soup) == [{3.0, nil}]
  end

  test "a typo is asked about and can be put right", %{
    conn: conn,
    meal: meal,
    roast: roast,
    soup: soup
  } do
    {:ok, carrot} = Meals.add_ingredient(roast, "carrot", 500, :g)
    {:ok, lv, _} = live(conn, ~p"/meals/#{meal.id}/dishes/#{soup.id}")

    lv
    |> form("#ingredient-form", ingredient: %{name: "carot", amount: "1", unit: "kg"})
    |> render_submit()

    [typo] = Meals.list_dish_ingredients(soup)
    assert has_element?(lv, "#lookalike-#{typo.ingredient_id}", "carrot")

    lv |> element("#lookalike-#{typo.ingredient_id}-older") |> render_click()

    refute has_element?(lv, "#lookalike-#{typo.ingredient_id}")
    assert names() == ["carrot"]
    assert [%{ingredient: ingredient, amounts: [{1.5, :kg}]}] = Meals.shopping_list(meal)
    assert ingredient.id == carrot.ingredient_id

    # the library dish made from this one follows
    library = Meals.get_dish!(Meals.get_meal_dish!(soup.id).dish_id)
    assert [%{ingredient: %{name: "carrot"}}] = Meals.list_dish_ingredients(library)
  end

  test "when the typo came first, the newer name can be kept from the shopping list", %{
    conn: conn,
    meal: meal,
    roast: roast,
    soup: soup
  } do
    {:ok, typo} = Meals.add_ingredient(roast, "carot", 1)
    {:ok, carrot} = Meals.add_ingredient(soup, "carrot", 2)
    {:ok, lv, _} = live(conn, ~p"/meals/#{meal.id}/shopping")

    refute has_element?(lv, "#lookalike-#{typo.ingredient_id}")
    lv |> element("#lookalike-#{carrot.ingredient_id}-newer") |> render_click()

    assert names() == ["carrot"]
    assert has_element?(lv, "#shopping-#{carrot.ingredient_id}", "3 items")
  end

  test "different ingredients stay apart and aren't asked about again", %{
    conn: conn,
    meal: meal,
    roast: roast,
    soup: soup
  } do
    {:ok, _} = Meals.add_ingredient(roast, "flour")
    {:ok, other} = Meals.add_ingredient(soup, "floor")
    {:ok, lv, _} = live(conn, ~p"/meals/#{meal.id}/dishes/#{soup.id}")
    lv |> element("#lookalike-#{other.ingredient_id}-different") |> render_click()
    refute has_element?(lv, "#lookalike-#{other.ingredient_id}")

    {:ok, lv, _} = live(conn, ~p"/meals/#{meal.id}/shopping")
    refute has_element?(lv, "#lookalike-#{other.ingredient_id}")
    assert length(names()) == 2
  end

  test "a dish with both gets the total", %{soup: soup} do
    {:ok, a} = Meals.add_ingredient(soup, "carrot", 500, :g)
    {:ok, b} = Meals.add_ingredient(soup, "carot", 1, :kg)

    {:ok, _} = merge(b, a)
    assert amounts(soup) == [{1.5, :kg}]
  end

  test "nothing changes when the amounts don't add up", %{conn: conn, meal: meal, soup: soup} do
    {:ok, _} = Meals.add_ingredient(soup, "carrot", 500, :g)
    {:ok, b} = Meals.add_ingredient(soup, "carot", 2)
    {:ok, lv, _} = live(conn, ~p"/meals/#{meal.id}/dishes/#{soup.id}")

    lv |> element("#lookalike-#{b.ingredient_id}-older") |> render_click()

    assert has_element?(lv, "#ingredient-error", "Soup")
    assert length(names()) == 2
    assert length(amounts(soup)) == 2
  end

  test "merged shopping rows are bought only if both were", %{
    meal: meal,
    roast: roast,
    soup: soup
  } do
    {:ok, a} = Meals.add_ingredient(roast, "carrot", 1)
    {:ok, b} = Meals.add_ingredient(soup, "carot", 2)
    :ok = Meals.set_bought(meal, b.ingredient_id, true)
    assert Meals.get_meal_dish!(soup.id).ingredients_in

    {:ok, _} = merge(b, a)
    assert [%{bought?: false}] = Meals.shopping_list(meal)
    refute Meals.get_meal_dish!(soup.id).ingredients_in
  end

  test "a bought typo stays bought, and a tick made by hand is left alone", %{
    meal: meal,
    roast: roast,
    soup: soup
  } do
    {:ok, b} = Meals.add_ingredient(soup, "carot", 2)
    {:ok, _} = Meals.add_ingredient(soup, "stock")
    :ok = Meals.set_bought(meal, b.ingredient_id, true)
    {:ok, _} = Meals.set_ingredients_in(Meals.get_meal_dish!(soup.id), true)

    {:ok, a} = Meals.add_ingredient(roast, "carrot", 1)
    {:ok, _} = Meals.remove_ingredient(roast, a)

    {:ok, _} = merge(b, a)
    assert [%{bought?: true}, %{bought?: false}] = Meals.shopping_list(meal)
    assert Meals.get_meal_dish!(soup.id).ingredients_in
  end

  defp merge(from, to) do
    Meals.merge_ingredients(
      Meals.get_ingredient!(from.ingredient_id),
      Meals.get_ingredient!(to.ingredient_id)
    )
  end
end
