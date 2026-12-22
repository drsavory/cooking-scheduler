defmodule CookingSchedulerWeb.IngredientsLiveTest do
  use CookingSchedulerWeb.ConnCase

  import Phoenix.LiveViewTest

  alias CookingScheduler.Meals

  setup do
    {:ok, meal} = Meals.create_meal(%{name: "Sunday", date: ~D[2026-12-20]})
    {:ok, roast} = Meals.create_meal_dish(meal, %{name: "Roast veg", method: :appliance})
    {:ok, soup} = Meals.create_meal_dish(meal, %{name: "Soup", method: :appliance})
    %{meal: meal, roast: roast, soup: soup}
  end

  defp names, do: Enum.map(Meals.list_ingredients(), & &1.name)

  defp add(dish, name, amount \\ nil, unit \\ nil) do
    {:ok, di} = Meals.add_ingredient(dish, name, amount, unit)
    di.ingredient_id
  end

  test "ingredients can be added, but not twice", %{conn: conn} do
    {:ok, lv, _} = live(conn, ~p"/ingredients")
    assert has_element?(lv, "#no-ingredients")

    lv
    |> form("#new-ingredient", ingredient: %{name: "Carrot", category: "veg"})
    |> render_submit()

    assert [%{id: id, name: "Carrot", category: :veg}] = Meals.list_ingredients()
    assert has_element?(lv, "#ingredient-#{id}", "Not used")

    lv |> form("#new-ingredient", ingredient: %{name: "carrots"}) |> render_submit()
    assert has_element?(lv, "#new-ingredient", "already in the list as Carrot")
    assert names() == ["Carrot"]
  end

  test "renaming and filing shows everywhere", %{conn: conn, roast: roast} do
    id = add(roast, "Swede")
    {:ok, _} = Meals.set_ingredients_in(Meals.get_meal_dish!(roast.id), true)
    {:ok, lv, _} = live(conn, ~p"/ingredients")
    assert has_element?(lv, "#ingredient-#{id}", "Roast veg")

    lv |> element("#edit-ingredient-#{id}") |> render_click()

    lv
    |> form("#edit-ingredient", ingredient: %{name: "Rutabaga", category: "veg"})
    |> render_submit()

    refute has_element?(lv, "#edit-ingredient")
    assert has_element?(lv, "#ingredient-#{id}", "Rutabaga")

    assert [%{ingredient: %{name: "Rutabaga", category: :veg}}] =
             Meals.list_dish_ingredients(roast)

    # a tick made by hand isn't undone by a rename
    assert Meals.get_meal_dish!(roast.id).ingredients_in
  end

  test "a blank or taken name is refused", %{conn: conn, roast: roast} do
    id = add(roast, "Swede")
    add(roast, "Onion")
    {:ok, lv, _} = live(conn, ~p"/ingredients")
    lv |> element("#edit-ingredient-#{id}") |> render_click()

    lv |> form("#edit-ingredient", ingredient: %{name: "onions"}) |> render_submit()
    assert has_element?(lv, "#edit-ingredient", "already in the list as Onion")
    lv |> form("#edit-ingredient", ingredient: %{name: " "}) |> render_submit()
    assert has_element?(lv, "#edit-ingredient")
    assert names() == ["Onion", "Swede"]
  end

  test "deleting takes it out of dishes", %{conn: conn, roast: roast} do
    id = add(roast, "Swede")
    add(roast, "Onion")
    {:ok, lv, _} = live(conn, ~p"/ingredients")
    lv |> element("#edit-ingredient-#{id}") |> render_click()
    confirm_dialog(lv, "delete-ingredient")

    refute has_element?(lv, "#ingredient-#{id}")
    assert names() == ["Onion"]
    assert [%{ingredient: %{name: "Onion"}}] = Meals.list_dish_ingredients(roast)
  end

  test "several can be merged, keeping a chosen name", %{
    conn: conn,
    meal: meal,
    roast: roast,
    soup: soup
  } do
    spring = add(roast, "Spring onion", 2)
    scallion = add(soup, "Scallion", 3)
    green = add(soup, "Green onion", 1)
    {:ok, _} = Meals.update_ingredient(Meals.get_ingredient!(green), %{category: :veg})

    {:ok, lv, _} = live(conn, ~p"/ingredients")
    lv |> element("#select-#{spring}") |> render_click()
    refute has_element?(lv, "#merge-ingredients")
    lv |> element("#select-#{scallion}") |> render_click()
    lv |> element("#select-#{green}") |> render_click()
    lv |> form("#merge-form", keep: spring) |> render_change()
    confirm_dialog(lv, "merge-ingredients")

    refute has_element?(lv, "#merge-bar")
    assert [%{id: ^spring, name: "Spring onion", category: :veg}] = Meals.list_ingredients()
    assert [%{amounts: [{6.0, nil}], dishes: ["Roast veg", "Soup"]}] = Meals.shopping_list(meal)
  end

  test "the name most dishes use is suggested, until another is chosen", %{
    conn: conn,
    roast: roast,
    soup: soup
  } do
    rare = add(roast, "Scallion")
    common = add(roast, "Spring onion")
    add(soup, "Spring onion")
    other = add(soup, "Green onion")

    {:ok, lv, _} = live(conn, ~p"/ingredients")
    lv |> element("#select-#{rare}") |> render_click()
    lv |> element("#select-#{common}") |> render_click()
    assert has_element?(lv, "#keep-#{common}[checked]")

    lv |> form("#merge-form", keep: rare) |> render_change()
    lv |> element("#select-#{other}") |> render_click()
    assert has_element?(lv, "#keep-#{rare}[checked]")
  end

  test "a merge that can't add up leaves all of them alone", %{
    conn: conn,
    roast: roast,
    soup: soup
  } do
    a = add(roast, "Spring onion", 2)
    b = add(roast, "Green onion", 1)
    c = add(soup, "Scallion", 100, :g)
    add(soup, "Spring onion", 2)

    {:ok, lv, _} = live(conn, ~p"/ingredients")
    for id <- [a, b, c], do: lv |> element("#select-#{id}") |> render_click()
    lv |> form("#merge-form", keep: a) |> render_change()
    confirm_dialog(lv, "merge-ingredients")

    assert has_element?(lv, "#flash-error", "Soup")
    assert length(names()) == 3
    assert length(Meals.list_dish_ingredients(roast)) == 2
  end

  test "the list narrows by name, duplicates and unused", %{conn: conn, roast: roast} do
    carrot = add(roast, "Carrot")
    typo = add(roast, "Carot")
    {:ok, %{id: spare}} = Meals.create_ingredient(%{name: "Sumac"})
    {:ok, lv, _} = live(conn, ~p"/ingredients")

    lv |> form("#ingredient-filter", query: "car") |> render_change()
    assert has_element?(lv, "#ingredient-#{carrot}")
    refute has_element?(lv, "#ingredient-#{spare}")

    lv |> form("#ingredient-filter", query: "", show: "unused") |> render_change()
    assert has_element?(lv, "#ingredient-#{spare}")
    refute has_element?(lv, "#ingredient-#{carrot}")

    lv |> form("#ingredient-filter", show: "lookalikes") |> render_change()
    refute has_element?(lv, "#ingredient-#{carrot}")
    lv |> element("#lookalike-#{typo}-older") |> render_click()
    assert names() == ["Carrot", "Sumac"]
  end
end
