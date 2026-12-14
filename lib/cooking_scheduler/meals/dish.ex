defmodule CookingScheduler.Meals.Dish do
  @moduledoc """
  A dish you can choose from, e.g. "Roast turkey". Adding one to a meal makes a `MealDish`:
  an editable copy (so this year's turkey can differ from last year's) that keeps a link
  back here, which is how we know every meal a dish has been used in.
  """
  use Ecto.Schema
  import Ecto.Changeset

  alias CookingScheduler.{Duration, RecipeLink}
  alias CookingScheduler.Kitchen.Appliance
  alias CookingScheduler.Meals.MealDish

  # The planning values that get copied between a dish and a meal dish.
  @template ~w(name method ring_size oven_share temp temp_unit prep_minutes cook_minutes
               rest_minutes notes prep_steps cook_steps link serve_offset_minutes size_unit minutes_per_size
               base_minutes done_temp done_temp_unit)a

  schema "dishes" do
    field :name, :string
    field :method, Ecto.Enum, values: [:oven, :ring, :appliance]
    field :ring_size, Ecto.Enum, values: Appliance.ring_sizes()
    field :oven_share, Ecto.Enum, values: [:full, :half, :third, :quarter], default: :third
    field :temp, :float
    field :temp_unit, Ecto.Enum, values: Appliance.temp_units()
    field :prep_minutes, Duration, default: 0
    field :cook_minutes, Duration, default: 0
    field :rest_minutes, Duration, default: 0
    field :serve_offset_minutes, :integer, default: 0
    field :notes, :string
    # What to do, briefly, one thing per line (ADR 0038).
    field :prep_steps, :string
    field :cook_steps, :string
    field :link, :string
    # Sized dishes (ADR 0029): cook time = base + per × weight, the weight asked for each meal.
    field :size_unit, Ecto.Enum, values: MealDish.size_units()
    field :minutes_per_size, Duration
    field :base_minutes, Duration, default: 0
    # Done when the inside reaches this, in °C or °F (a probe reading).
    field :done_temp, :float
    field :done_temp_unit, Ecto.Enum, values: [:celsius, :fahrenheit]
    # Free-form labels ("protein", "veg", ...). Library-only: not copied into meals.
    field :tags, {:array, :string}, default: []
    # Form input: extra comma-separated tags, merged into `tags` on save.
    field :custom_tags, :string, virtual: true

    has_many :meal_dishes, CookingScheduler.Meals.MealDish
    has_many :dish_ingredients, CookingScheduler.Meals.DishIngredient

    timestamps(type: :utc_datetime)
  end

  def template_fields, do: @template

  @suggested_tags ~w(main protein veg carbs side starter dessert sauce)

  @doc "Tags offered as one-tap choices; anyone can add their own too."
  def suggested_tags, do: @suggested_tags

  def changeset(saved, attrs) do
    saved
    |> cast(attrs, @template ++ [:tags, :custom_tags])
    |> merge_tags()
    |> validate_required([:name, :method])
    |> validate_length(:name, max: 80)
    |> unique_constraint(:name, name: :dishes_lower_name_index, message: "is already a dish")
    |> RecipeLink.validate(:link)
    |> MealDish.validate_serve_offset()
    |> MealDish.validate_sizing()
    |> MealDish.validate_done_temp()
    |> validate_by_method()
  end

  # Tidies the picked tags and folds in any typed ones: lowercase, trimmed, no blanks or repeats.
  defp merge_tags(changeset) do
    typed = changeset |> get_change(:custom_tags, "") |> String.split(",")

    tags =
      (get_field(changeset, :tags) ++ typed)
      |> Enum.map(&(&1 |> String.trim() |> String.downcase()))
      |> Enum.reject(&(&1 == ""))
      |> Enum.uniq()

    changeset
    |> put_change(:tags, tags)
    |> delete_change(:custom_tags)
    |> validate_change(:tags, fn :tags, tags ->
      if Enum.any?(tags, &(String.length(&1) > 24)),
        do: [tags: "must be 24 characters or fewer each"],
        else: []
    end)
  end

  # Mirrors `MealDish`, so a dish can always be copied into a meal.
  defp validate_by_method(changeset) do
    case get_field(changeset, :method) do
      :oven ->
        changeset
        |> validate_required([:temp, :temp_unit])
        |> validate_number(:temp, greater_than: 0)
        |> validate_gas_mark()
        |> put_change(:ring_size, nil)

      :ring ->
        changeset
        |> validate_required([:ring_size])
        |> put_change(:temp, nil)
        |> put_change(:temp_unit, nil)

      _ ->
        changeset
        |> put_change(:ring_size, nil)
        |> put_change(:temp, nil)
        |> put_change(:temp_unit, nil)
    end
  end

  defp validate_gas_mark(changeset) do
    if get_field(changeset, :temp_unit) == :gas_mark do
      validate_number(changeset, :temp,
        greater_than_or_equal_to: 0.25,
        less_than_or_equal_to: 10,
        message: "gas marks go from ¼ to 10"
      )
    else
      changeset
    end
  end
end
