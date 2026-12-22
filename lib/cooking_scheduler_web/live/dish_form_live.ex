defmodule CookingSchedulerWeb.DishFormLive do
  @moduledoc """
  Create a dish (a library dish) to reuse in future meals. Existing dishes are edited in place
  on `DishLive`.

  Rendered two ways: as its own page at `/dishes/new`, or nested inside the Plan screen's
  "Add a dish" modal (`live_render` with a `"meal_id"` in the session). Nested, it has no
  layout, saving also adds the dish to that meal, and it reports back to the parent with
  `{:new_dish, dish, result}` or `:close_add_dish`.
  """
  use CookingSchedulerWeb, :live_view

  alias CookingScheduler.{Duration, Meals, RecipeImport, RecipeLink}
  alias CookingScheduler.Kitchen.Appliance
  alias CookingScheduler.Meals.{Dish, IngredientDraft, MealDish}

  @impl true
  def mount(_params, session, socket) do
    dish = %Dish{method: :oven, temp_unit: :gas_mark}

    meal =
      case session do
        %{"meal_id" => id} -> Meals.get_meal!(id)
        _ -> nil
      end

    {:ok,
     socket
     |> assign(:page_title, "New dish")
     |> assign(:meal, meal)
     |> assign(:dish, dish)
     |> assign(:params, %{})
     |> assign(:importing, false)
     |> assign(:by_weight, false)
     |> assign(:imported, [])
     |> assign(:known, [])
     |> assign(:form, to_form(Meals.change_dish(dish)))}
  end

  @impl true
  def handle_event("validate", %{"dish" => params} = all, socket),
    do: {:noreply, validate(socket, params, all)}

  def handle_event("save", %{"dish" => params} = all, socket) do
    socket = validate(socket, params, all)
    imported = socket.assigns.imported

    with true <- IngredientDraft.valid?(imported),
         {:ok, dish} <- Meals.create_dish(params) do
      # Ingredients that came with an imported recipe, as checked here (ADR 0042).
      Meals.add_ingredient_drafts(dish, imported)
      {:noreply, after_save(socket, dish)}
    else
      # The ingredient at fault says what's wrong.
      false ->
        bad = Enum.find_index(imported, & &1.error)
        {:noreply, push_event(socket, "focus", %{id: "imported-#{bad}-name"})}

      {:error, changeset} ->
        {:noreply, assign(socket, :form, to_form(changeset))}
    end
  end

  def handle_event("toggle_sizing", _params, socket),
    do: {:noreply, update(socket, :by_weight, &(!&1))}

  def handle_event("cancel", _params, socket) do
    if socket.parent_pid, do: send(socket.parent_pid, :close_add_dish)
    {:noreply, socket}
  end

  # Fill the form from the recipe at the link typed so far.
  def handle_event("import_recipe", _params, socket) do
    link = socket.assigns.params["link"] || ""

    if RecipeLink.host(link) do
      {:noreply,
       socket
       |> assign(:importing, true)
       |> start_async(:import, fn -> RecipeImport.fetch(link) end)}
    else
      {:noreply, put_flash(socket, :error, "Paste a recipe's web address first.")}
    end
  end

  @impl true
  def handle_async(:import, {:ok, {:ok, recipe}}, socket) do
    filled =
      [
        {"name", recipe.name},
        {"prep_minutes", recipe.prep_minutes && Integer.to_string(recipe.prep_minutes)},
        {"cook_minutes", recipe.cook_minutes && Integer.to_string(recipe.cook_minutes)},
        {"link", recipe.link}
      ]
      |> Enum.reject(fn {_, v} -> is_nil(v) end)
      |> Map.new()

    # Imported values fill blanks; anything already typed stays.
    params =
      Map.merge(filled, socket.assigns.params, fn _k, imported, typed ->
        if typed in [nil, "", "0", "0m"], do: imported, else: typed
      end)

    form = socket.assigns.dish |> Meals.change_dish(params) |> to_form(action: :validate)

    {:noreply,
     socket
     |> assign(:importing, false)
     |> assign(:imported, IngredientDraft.from_lines(recipe.ingredients))
     |> assign(:known, Meals.list_ingredients())
     |> assign(:params, params)
     |> assign(:form, form)}
  end

  def handle_async(:import, {:ok, {:error, reason}}, socket) do
    message =
      case reason do
        :no_recipe -> "That page doesn't have a recipe we can read."
        :bad_link -> "That doesn't look like a web address."
        _ -> "Couldn't reach that page."
      end

    {:noreply, socket |> assign(:importing, false) |> put_flash(:error, message)}
  end

  def handle_async(:import, {:exit, _}, socket),
    do:
      {:noreply,
       socket |> assign(:importing, false) |> put_flash(:error, "Couldn't read that page.")}

  defp validate(socket, params, all) do
    form = socket.assigns.dish |> Meals.change_dish(params) |> to_form(action: :validate)

    socket
    |> assign(:params, params)
    |> assign(:form, form)
    |> update(:imported, &IngredientDraft.update(&1, all["imported"] || %{}))
  end

  defp after_save(%{assigns: %{meal: nil}} = socket, dish),
    do: push_navigate(socket, to: ~p"/dishes/#{dish.id}")

  # A sized dish needs its weight first, which the parent's picker asks for (ADR 0029).
  defp after_save(%{assigns: %{meal: meal}} = socket, dish) do
    if MealDish.sized?(dish),
      do: send(socket.parent_pid, {:new_sized_dish, dish}),
      else: send(socket.parent_pid, {:new_dish, dish, Meals.add_dish_to_meal(meal, dish)})

    socket
  end

  defp method(form), do: Ecto.Changeset.get_field(form.source, :method)

  defp duration_value(v) when is_integer(v), do: Duration.format(v)
  defp duration_value(v), do: v

  attr :field, Phoenix.HTML.FormField, required: true
  attr :label, :string, required: true
  attr :placeholder, :string, default: nil

  defp duration(assigns) do
    ~H"""
    <.input
      type="text"
      id={@field.id}
      name={@field.name}
      value={duration_value(@field.value)}
      errors={Enum.map(@field.errors, &translate_error/1)}
      label={@label}
      placeholder={@placeholder || "1:30"}
      phx-debounce="400"
    />
    """
  end

  attr :form, :any, required: true
  attr :embedded, :boolean, required: true
  attr :importing, :boolean, default: false
  attr :imported, :list, default: []
  attr :known, :list, default: []
  attr :by_weight, :boolean, default: false

  defp dish_form(assigns) do
    ~H"""
    <.form
      for={@form}
      id="dish-form"
      phx-change="validate"
      phx-submit="save"
      class={[
        !@embedded && "mt-6 rounded-3xl border border-base-300 bg-base-100/90 p-6 shadow-sm"
      ]}
    >
      <.input
        field={@form[:name]}
        type="text"
        label="Name"
        phx-debounce="400"
        phx-mounted={@embedded && JS.focus()}
      />

      <div class="mb-4">
        <span class="mb-1 block text-sm font-semibold">Tags</span>
        <.tag_picker
          field={@form[:tags]}
          custom={@form[:custom_tags]}
          suggested={Dish.suggested_tags()}
        />
      </div>

      <.input
        field={@form[:method]}
        type="select"
        label="Cooked in"
        options={[{"Oven", :oven}, {"Hob", :ring}, {"Slow cooker / grill / other", :appliance}]}
      />

      <div :if={method(@form) == :oven} class="grid gap-x-4 sm:grid-cols-2">
        <.input field={@form[:temp]} type="number" step="any" label="Temperature" />
        <.input
          field={@form[:temp_unit]}
          type="select"
          label="Scale"
          options={for u <- Appliance.temp_units(), do: {Appliance.temp_unit_label(u), u}}
        />
      </div>

      <.input
        :if={method(@form) == :oven}
        field={@form[:oven_share]}
        type="select"
        label="Oven space"
        options={CookingScheduler.Meals.MealDish.oven_share_options()}
      />

      <.input
        :if={method(@form) == :ring}
        field={@form[:ring_size]}
        type="select"
        label="Ring size"
        prompt="Choose…"
        options={[{"Small", :small}, {"Medium", :medium}, {"Large", :large}]}
      />

      <div class="grid grid-cols-3 gap-x-4">
        <.duration field={@form[:prep_minutes]} label="Prep" />
        <.duration field={@form[:cook_minutes]} label="Cook" />
        <.duration field={@form[:rest_minutes]} label="Rest" />
      </div>

      <div class="grid grid-cols-[1fr_auto] gap-x-4 sm:grid-cols-[12rem_7rem]">
        <.input
          field={@form[:done_temp]}
          type="number"
          step="any"
          label="Done when the inside is"
          placeholder="Optional, e.g. 74"
          phx-debounce="400"
        />
        <.input
          field={@form[:done_temp_unit]}
          type="select"
          label="Scale"
          options={MealDish.done_temp_unit_options()}
        />
      </div>

      <%!-- Sized dishes (ADR 0029): the cook time comes from the weight, asked for each meal --%>
      <div
        id="dish-sizing"
        class="mb-4 rounded-2xl border border-base-300 bg-base-200/40 px-4 py-2"
      >
        <button
          type="button"
          id="toggle-sizing"
          phx-click="toggle_sizing"
          aria-expanded={to_string(@by_weight)}
          class="flex w-full items-center gap-2 py-0.5 text-left text-sm font-semibold"
        >
          <.icon name="hero-scale-micro" class="size-4 text-base-content/60" />
          Cook time depends on the weight?
          <span class="font-normal text-base-content/50">e.g. a turkey or a joint</span>
          <.icon
            name="hero-chevron-down-micro"
            class={["ml-auto size-4 transition", @by_weight && "rotate-180"]}
          />
        </button>
        <div :if={@by_weight} class="pop-in pt-2">
          <p class="mb-3 text-xs text-base-content/60">
            You'll be asked for the weight each time it goes into a meal, and the cook time is
            worked out from it.
          </p>
          <div class="grid grid-cols-3 gap-x-4">
            <.duration field={@form[:minutes_per_size]} label="Per kg or lb" placeholder="40m" />
            <.duration field={@form[:base_minutes]} label="Plus" placeholder="20m" />
            <.input
              field={@form[:size_unit]}
              type="select"
              label="Weighed in"
              options={MealDish.size_unit_options()}
            />
          </div>
        </div>
      </div>

      <.input
        field={@form[:serve_offset_minutes]}
        type="select"
        label="Course"
        options={MealDish.serve_offset_options()}
      />

      <div class="grid gap-x-4 sm:grid-cols-2">
        <.input
          field={@form[:prep_steps]}
          type="textarea"
          rows="3"
          label="Prep steps"
          placeholder="Peel and quarter\nParboil for 10 minutes"
          phx-debounce="400"
        />
        <.input
          field={@form[:cook_steps]}
          type="textarea"
          rows="3"
          label="Cooking steps"
          placeholder="Into hot fat\nTurn halfway through"
          phx-debounce="400"
        />
      </div>

      <.input field={@form[:notes]} type="textarea" rows="2" label="Notes" phx-debounce="400" />
      <div class="flex items-end gap-2">
        <div class="min-w-0 flex-1">
          <.input
            field={@form[:link]}
            type="text"
            label="Recipe link"
            placeholder="https://…"
            phx-debounce="400"
          />
        </div>
        <button
          type="button"
          id="import-recipe"
          phx-click="import_recipe"
          disabled={@importing}
          title="Fill in the name, times and ingredients from the recipe page"
          class="btn btn-soft btn-primary mb-4 rounded-full"
        >
          <.icon
            name={if @importing, do: "hero-arrow-path-micro", else: "hero-arrow-down-tray-micro"}
            class={["size-4", @importing && "motion-safe:animate-spin"]}
          />
          {if @importing, do: "Reading…", else: "Import"}
        </button>
      </div>
      <section :if={@imported != []} id="import-review" class="pop-in mb-4">
        <h2 class="text-sm font-semibold">Ingredients from the recipe</h2>
        <p class="mb-2 text-sm text-base-content/60">
          {length(IngredientDraft.included(@imported))} of {length(@imported)} will be added when you
          save. Change anything that isn't right, and untick what you don't want.
        </p>
        <.ingredient_drafts drafts={@imported} known={@known} />
      </section>

      <div class="mt-2 flex justify-end gap-2">
        <button
          :if={@embedded}
          id="cancel-dish"
          type="button"
          class="btn btn-ghost rounded-full"
          phx-click="cancel"
        >
          Cancel
        </button>
        <.link :if={!@embedded} navigate={~p"/"} class="btn btn-ghost rounded-full">Cancel</.link>
        <button id="save-dish" type="submit" class="btn btn-primary rounded-full">
          <.icon name="hero-check" class="size-4" />
          {if @embedded, do: "Save & add to meal", else: "Save dish"}
        </button>
      </div>
    </.form>
    """
  end

  @impl true
  def render(%{meal: %Meals.Meal{}} = assigns) do
    ~H"""
    <.dish_form
      form={@form}
      embedded={true}
      importing={@importing}
      imported={@imported}
      known={@known}
      by_weight={@by_weight}
    />
    """
  end

  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <.link
        navigate={~p"/"}
        class="mb-3 inline-flex items-center gap-1 text-sm text-base-content/60 hover:text-primary"
      >
        <.icon name="hero-arrow-left-micro" class="size-4" /> Home
      </.link>
      <h1 class="text-3xl font-extrabold tracking-tight sm:text-4xl">New dish</h1>
      <p class="mt-1 text-base-content/60">
        A dish idea you can drop into any future meal. Each meal gets its own copy.
      </p>

      <.dish_form
        form={@form}
        embedded={false}
        importing={@importing}
        imported={@imported}
        known={@known}
        by_weight={@by_weight}
      />
    </Layouts.app>
    """
  end
end
