defmodule CookingSchedulerWeb.IngredientComponents do
  @moduledoc "Bits of UI for ingredients shared by the shopping list and the dish page."
  use Phoenix.Component

  import CookingSchedulerWeb.CoreComponents, only: [icon: 1, input: 1]

  alias CookingScheduler.Meals
  alias CookingScheduler.Meals.{DishIngredient, Ingredient}
  alias Phoenix.LiveView.JS

  attr :ingredient, Ingredient, required: true
  attr :id, :string, required: true

  @doc """
  A tiny button that reveals the aisle and staple settings for an ingredient (ADR 0021). The
  form sends `file_ingredient` with `%{"ingredient_id" => id, "ingredient" => %{"category", "staple"}}`.
  """
  def ingredient_filing(assigns) do
    ~H"""
    <button
      type="button"
      id={"#{@id}-toggle"}
      class="btn btn-xs btn-circle btn-ghost text-base-content/50 hover:text-primary"
      phx-click={JS.toggle(to: "##{@id}", display: "flex")}
      aria-label={"Where to find #{@ingredient.name}"}
      title="Aisle & cupboard"
    >
      <.icon name="hero-tag-micro" class="size-3.5" />
    </button>
    """
  end

  attr :ingredient, Ingredient, required: true
  attr :id, :string, required: true
  attr :open, :boolean, default: false

  @doc "The form the toggle above reveals."
  def ingredient_filing_form(assigns) do
    ~H"""
    <form
      id={@id}
      phx-change="file_ingredient"
      style={if(@open, do: nil, else: "display: none")}
      class="mt-1.5 flex flex-wrap items-center gap-x-3 gap-y-1 text-xs"
    >
      <input type="hidden" name="ingredient_id" value={@ingredient.id} />
      <label class="flex items-center gap-1.5">
        <span class="text-base-content/60">Aisle</span>
        <select name="ingredient[category]" class="select select-xs" aria-label="Aisle">
          <option value="" selected={is_nil(@ingredient.category)}>Not filed</option>
          <option
            :for={{label, value} <- Ingredient.category_options()}
            value={value}
            selected={@ingredient.category == value}
          >
            {label}
          </option>
        </select>
      </label>
      <label class="flex cursor-pointer items-center gap-1.5">
        <input type="hidden" name="ingredient[staple]" value="false" />
        <input
          type="checkbox"
          name="ingredient[staple]"
          value="true"
          checked={@ingredient.staple}
          class="checkbox checkbox-xs"
        />
        <span>Always in the cupboard</span>
      </label>
    </form>
    """
  end

  attr :drafts, :list, required: true, doc: "`IngredientDraft`s"
  attr :known, :list, required: true, doc: "ingredients to suggest as names are typed"

  @doc """
  The ingredients read from a recipe or a pasted list, to tick and edit before they're added (ADR 0042). Goes
  inside a form, which gets them as `"imported"` params for `IngredientDraft.update/2`.
  """
  def ingredient_drafts(assigns) do
    ~H"""
    <datalist id="imported-known">
      <option :for={i <- @known} value={i.name}></option>
    </datalist>
    <ul id="imported-ingredients" class="grid gap-2">
      <li
        :for={{draft, i} <- Enum.with_index(@drafts)}
        id={"imported-#{i}"}
        class={[
          "rounded-xl border border-base-300 bg-base-100/60 px-3 py-2 transition",
          !draft.include && "opacity-50"
        ]}
      >
        <div class="flex items-start gap-3">
          <div class="pt-1.5">
            <.input
              type="checkbox"
              id={"imported-#{i}-include"}
              name={"imported[#{i}][include]"}
              value={draft.include}
              aria-label={"Add #{draft.name}"}
            />
          </div>
          <div class="min-w-0 flex-1">
            <div class="flex flex-wrap gap-x-2">
              <div class="min-w-40 flex-1">
                <.input
                  type="text"
                  id={"imported-#{i}-name"}
                  name={"imported[#{i}][name]"}
                  value={draft.name}
                  list="imported-known"
                  autocomplete="off"
                  aria-label="Ingredient"
                  phx-debounce="400"
                />
              </div>
              <div class="w-20">
                <.input
                  type="text"
                  id={"imported-#{i}-amount"}
                  name={"imported[#{i}][amount]"}
                  value={draft.amount}
                  inputmode="decimal"
                  placeholder="Amount"
                  aria-label="Amount"
                  phx-debounce="400"
                />
              </div>
              <div class="w-24">
                <.input
                  type="select"
                  id={"imported-#{i}-unit"}
                  name={"imported[#{i}][unit]"}
                  value={draft.unit}
                  aria-label="Unit"
                  options={[
                    {"items", ""} | Enum.map(DishIngredient.units(), &{Atom.to_string(&1), &1})
                  ]}
                />
              </div>
            </div>
            <p class="text-xs text-base-content/50">Read from: {draft.line}</p>
            <p :if={draft.error} id={"imported-#{i}-error"} class="mt-1 text-sm text-error">
              {draft.error}
            </p>
          </div>
        </div>
      </li>
    </ul>
    """
  end

  attr :ingredient, Ingredient, required: true
  attr :lookalike, Ingredient, default: nil, doc: "from `Meals.lookalikes/1`; nil shows nothing"

  @doc """
  Asks whether an ingredient is a misspelling of an older one (ADR 0041). Sends
  `resolve_lookalike` with `%{"id" => ingredient id, "answer" => "older" | "newer" | "different"}`.
  """
  def ingredient_lookalike(assigns) do
    ~H"""
    <div
      :if={@lookalike}
      id={"lookalike-#{@ingredient.id}"}
      class="pop-in my-1.5 flex flex-wrap items-center gap-x-2 gap-y-1.5 rounded-xl bg-warning/15 px-3 py-2 text-sm"
    >
      <span class="mr-auto">
        <.icon name="hero-question-mark-circle-micro" class="inline size-4" />
        Is this the same as <strong>{@lookalike.name}</strong>?
      </span>
      <button
        :for={
          {answer, label} <- [
            {"older", "Use “#{@lookalike.name}”"},
            {"newer", "Use “#{@ingredient.name}”"},
            {"different", "They're different"}
          ]
        }
        type="button"
        id={"lookalike-#{@ingredient.id}-#{answer}"}
        phx-click="resolve_lookalike"
        phx-value-id={@ingredient.id}
        phx-value-answer={answer}
        class={[
          "btn btn-xs rounded-full",
          if(answer == "older", do: "btn-primary", else: "btn-ghost")
        ]}
      >
        {label}
      </button>
    </div>
    """
  end

  @doc """
  Carries out an answer from `ingredient_lookalike/1`. `ingredients` and `lookalikes` are what
  the page is showing. Returns `:ok` or `{:error, message}`.
  """
  def resolve_lookalike(%{"id" => id, "answer" => answer}, ingredients, lookalikes) do
    ingredient = Enum.find(ingredients, &(Integer.to_string(&1.id) == id))
    older = ingredient && lookalikes[ingredient.id]

    result =
      case older && answer do
        "older" -> Meals.merge_ingredients(ingredient, older)
        "newer" -> Meals.merge_ingredients(older, ingredient)
        "different" -> Meals.keep_ingredient_apart(ingredient)
        _ -> :ok
      end

    case result do
      {:error, reason} -> {:error, merge_error(reason)}
      _ -> :ok
    end
  end

  @doc "Why `Meals.merge_ingredients/2` refused."
  def merge_error({:amounts, dish}),
    do:
      "Not merged: #{dish} has more than one of these, in amounts that can't be added together. Remove one there first."
end
