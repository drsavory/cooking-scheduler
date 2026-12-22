defmodule CookingScheduler.Meals.IngredientDraft do
  @moduledoc """
  An ingredient read from an imported recipe or a pasted list, to be checked and edited before it's added to a
  dish (ADR 0042). Amounts are kept as the text in the box. `error` is why it can't be added as
  it stands; drafts that aren't `include`d never have one.
  """
  alias CookingScheduler.Meals.{DishIngredient, IngredientName}

  defstruct line: "", name: "", amount: "", unit: nil, include: true, error: nil

  @doc "Reads the lines of an ingredient list. One that can't be read keeps its text as the name."
  def from_lines(lines) do
    lines
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.map(fn line ->
      case DishIngredient.parse_line(line) do
        {:ok, name, amount, unit} ->
          %__MODULE__{
            line: line,
            name: name,
            amount: DishIngredient.amount_text(amount),
            unit: DishIngredient.parse_unit(unit)
          }

        :error ->
          %__MODULE__{line: line, name: line}
      end
    end)
    |> check()
  end

  @doc ~s|Applies form params, `%{"0" => %{"name", "amount", "unit", "include"}}`, by position.|
  def update(drafts, params) do
    drafts
    |> Enum.with_index()
    |> Enum.map(fn {draft, i} ->
      p = params[Integer.to_string(i)] || %{}

      %{
        draft
        | name: p["name"] || draft.name,
          amount: p["amount"] || draft.amount,
          unit: if(p["unit"], do: DishIngredient.parse_unit(p["unit"]), else: draft.unit),
          include: if(p["include"], do: p["include"] == "true", else: draft.include)
      }
    end)
    |> check()
  end

  def included(drafts), do: Enum.filter(drafts, & &1.include)

  def valid?(drafts), do: Enum.all?(drafts, &is_nil(&1.error))

  # Sets each draft's error. `totals` is what the drafts above come to, as the same ingredient
  # on two lines is added up.
  defp check(drafts) do
    {drafts, _totals} =
      Enum.map_reduce(drafts, %{}, fn draft, totals ->
        key = IngredientName.key(draft.name)

        with true <- draft.include,
             :ok <- check_name(draft.name),
             {:ok, amount} <- DishIngredient.parse_amount(draft.amount),
             {:ok, total} <-
               DishIngredient.add_amounts(totals[key] || {nil, nil}, {amount, draft.unit}) do
          {%{draft | error: nil}, Map.put(totals, key, total)}
        else
          false ->
            {%{draft | error: nil}, totals}

          {:error, message} ->
            {%{draft | error: message}, totals}

          :error ->
            {%{draft | error: amount_error(draft.amount)}, totals}
        end
      end)

    drafts
  end

  defp check_name(name) do
    cond do
      String.trim(name) == "" -> {:error, "Give it a name, or untick it"}
      String.length(String.trim(name)) > 80 -> {:error, "Shorten the name to 80 letters or fewer"}
      true -> :ok
    end
  end

  defp amount_error(amount) do
    if DishIngredient.parse_amount(amount) == :error,
      do: "Amount should be a number, like 50, 1.5 or 1/2",
      else: "Also listed above, in a unit that doesn't add up with this. Change one or untick it"
  end
end
