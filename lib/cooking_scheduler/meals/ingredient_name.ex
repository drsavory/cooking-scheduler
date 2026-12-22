defmodule CookingScheduler.Meals.IngredientName do
  @moduledoc """
  Decides when two ingredient names are the same thing (ADR 0041). `key/1` ignores case,
  hyphens, spacing and plurals, and equal keys are treated as one ingredient. `alike?/2` spots
  likely typos ("carot" and "carrot"), which are only ever suggested, never assumed.
  """

  @doc ~s|What a name is matched on: "Self-raising  Flour" -> "self raising flour", "Tomatoes" -> "tomato".|
  def key(name) do
    name
    |> String.downcase()
    |> String.split(~r/[\s-]+/u, trim: true)
    |> Enum.map_join(" ", &singular/1)
  end

  # Rough, but both sides of a comparison go through it, so it only has to be consistent.
  defp singular(word) do
    cond do
      String.length(word) <= 3 -> word
      word =~ ~r/(ss|us|is)$/ -> word
      word =~ ~r/..ies$/ and String.length(word) > 4 -> String.replace(word, ~r/ies$/, "y")
      word =~ ~r/(o|ch|sh|ss|x)es$/ -> String.replace(word, ~r/es$/, "")
      word =~ ~r/s$/ -> String.replace(word, ~r/s$/, "")
      true -> word
    end
  end

  @doc """
  Whether one name could be a misspelling of the other. Compared word by word, each pair
  starting with the same letter and no more than a slip or two apart, or the same letters
  spaced differently ("goosefat").
  """
  def alike?(a, b) do
    {a, b} = {key(a), key(b)}
    {a_words, b_words} = {String.split(a), String.split(b)}

    String.replace(a, " ", "") == String.replace(b, " ", "") or
      (length(a_words) == length(b_words) and
         a_words |> Enum.zip(b_words) |> Enum.all?(fn {x, y} -> word_alike?(x, y) end))
  end

  defp word_alike?(word, word), do: true

  defp word_alike?(a, b) do
    {short, long} = Enum.min_max([String.length(a), String.length(b)])

    # Short words are too often real words one letter apart (beef, beet).
    slips =
      cond do
        short >= 8 -> 2
        long >= 5 -> 1
        true -> 0
      end

    String.first(a) == String.first(b) and
      within?(String.graphemes(a), String.graphemes(b), slips)
  end

  # Can one word become the other in `slips` edits? An edit is a letter missed, added, changed
  # or swapped with the next one.
  defp within?([h | a], [h | b], slips), do: within?(a, b, slips)
  defp within?([], rest, slips), do: length(rest) <= slips
  defp within?(rest, [], slips), do: length(rest) <= slips
  defp within?(_, _, 0), do: false

  defp within?([x | a] = all_a, [y | b] = all_b, slips) do
    within?(a, all_b, slips - 1) or within?(all_a, b, slips - 1) or within?(a, b, slips - 1) or
      (match?([^y | _], a) and match?([^x | _], b) and within?(tl(a), tl(b), slips - 1))
  end
end
