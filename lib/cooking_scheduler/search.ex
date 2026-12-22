defmodule CookingScheduler.Search do
  @moduledoc "Quick search across pages, meals and dishes, used by the spotlight dialog."

  alias CookingScheduler.Meals

  @limit 8

  @pages [
    %{
      kind: "page",
      id: "home",
      label: "Home",
      sub: "Meals and dishes",
      icon: "hero-home",
      href: "/"
    },
    %{
      kind: "page",
      id: "ingredients",
      label: "Ingredients",
      sub: "Rename, file, merge and delete",
      icon: "hero-list-bullet",
      href: "/ingredients"
    }
  ]

  @doc """
  Returns `%{pages: [...], meals: [...], dishes: [...]}` of display maps (`id`, `label`, `sub`,
  `icon`, `kind`) matching every whitespace-separated term in `query`. Dishes also match on
  tags and on their ingredients ("where do I use sumac?"); pages carry their own `href`.
  """
  def search(query) do
    terms = query |> to_string() |> String.downcase() |> String.split(~r/\s+/, trim: true)
    ingredients = if terms == [], do: %{}, else: Meals.ingredient_names_by_dish()

    pages = Enum.filter(@pages, &matches?([&1.label], terms))

    meals =
      Meals.list_meals()
      |> Enum.filter(&matches?([&1.name], terms))
      |> Enum.take(@limit)
      |> Enum.map(fn m ->
        %{
          kind: "meal",
          id: m.id,
          label: m.name,
          sub: Calendar.strftime(m.date, "%d %b %Y"),
          icon: "hero-calendar-days"
        }
      end)

    dishes =
      Meals.list_dishes()
      |> Enum.filter(&matches?([&1.name | &1.tags] ++ Map.get(ingredients, &1.id, []), terms))
      |> Enum.take(@limit)
      |> Enum.map(fn d ->
        uses =
          ingredients
          |> Map.get(d.id, [])
          |> Enum.filter(fn name ->
            Enum.any?(terms, &String.contains?(String.downcase(name), &1))
          end)

        %{
          kind: "dish",
          id: d.id,
          label: d.name,
          sub: Enum.join(d.tags ++ Enum.map(uses, &"uses #{&1}"), ", "),
          icon: method_icon(d.method)
        }
      end)

    %{pages: pages, meals: meals, dishes: dishes}
  end

  defp matches?(fields, terms) do
    haystack = fields |> Enum.join(" ") |> String.downcase()
    Enum.all?(terms, &String.contains?(haystack, &1))
  end

  defp method_icon(:oven), do: "hero-fire"
  defp method_icon(:ring), do: "hero-stop-circle"
  defp method_icon(:appliance), do: "hero-bolt"
end
