defmodule CookingScheduler.Meals.IngredientDraftTest do
  use ExUnit.Case, async: true

  alias CookingScheduler.Meals.IngredientDraft

  test "reads lines, keeping the text of any it can't" do
    assert [
             %{name: "butter", amount: "227", unit: :g, line: "8 oz butter"},
             %{name: "flour", amount: "1 1/2", unit: :cup},
             %{name: "salt", amount: "", unit: nil},
             %{name: "200 g", amount: ""}
           ] =
             IngredientDraft.from_lines(["8 oz butter", "1 1/2 cups flour", " ", "salt", "200 g"])
  end

  test "repeats are fine if they add up, and otherwise until one is unticked" do
    assert IngredientDraft.valid?(IngredientDraft.from_lines(["1 onion", "2 onions"]))

    drafts = IngredientDraft.from_lines(["1 tbsp oil", "2 tsp oil"])
    assert [%{error: nil}, %{error: "Also listed" <> _}] = drafts

    drafts = IngredientDraft.update(drafts, %{"1" => %{"include" => "false"}})
    assert IngredientDraft.valid?(drafts)
    assert [%{amount: "1", unit: :tbsp}] = IngredientDraft.included(drafts)
  end
end
