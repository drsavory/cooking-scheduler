defmodule CookingScheduler.Meals.IngredientNameTest do
  use ExUnit.Case, async: true

  alias CookingScheduler.Meals.IngredientName

  test "case, spacing, hyphens and plurals don't change the key" do
    for {a, b} <- [
          {"Carrots", "carrot"},
          {"Tomatoes", "tomato"},
          {"cherries", "Cherry"},
          {"Self-raising  flour", "self raising flour"},
          {"radishes", "radish"},
          {"bay leaves", "Bay Leaves"},
          {"olives", "olive"}
        ] do
      assert IngredientName.key(a) == IngredientName.key(b), "#{a} / #{b}"
    end

    assert IngredientName.key("asparagus") == "asparagus"
  end

  test "likely typos are alike" do
    for {a, b} <- [
          {"carot", "carrot"},
          {"carots", "Carrot"},
          {"parnsip", "parsnips"},
          {"garlik", "garlic"},
          {"mozarela", "mozzarella"},
          {"goosefat", "goose fat"},
          {"oilve oil", "olive oil"}
        ] do
      assert IngredientName.alike?(a, b), "#{a} / #{b}"
      assert IngredientName.alike?(b, a), "#{b} / #{a}"
    end
  end

  test "different ingredients aren't" do
    for {a, b} <- [
          {"beef", "beet"},
          {"lemon", "melon"},
          {"chicken", "chickpeas"},
          {"chicken stock", "chicken steak"},
          {"salted butter", "unsalted butter"},
          {"red onion", "onion"}
        ] do
      refute IngredientName.alike?(a, b), "#{a} / #{b}"
    end
  end
end
