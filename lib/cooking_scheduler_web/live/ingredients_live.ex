defmodule CookingSchedulerWeb.IngredientsLive do
  @moduledoc """
  The shared list of ingredients (ADR 0043): add, rename, file by aisle, delete, and merge any
  that are really the same thing.
  """
  use CookingSchedulerWeb, :live_view

  alias CookingScheduler.Meals
  alias CookingScheduler.Meals.Ingredient

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "Ingredients")
     |> assign(:query, "")
     |> assign(:show, "all")
     |> assign(:selected, [])
     |> assign(:chosen_id, nil)
     |> assign(:editing_id, nil)
     |> assign(:edit_form, nil)
     |> assign_new_form()
     |> load()}
  end

  defp load(socket) do
    ingredients = Meals.list_ingredients()
    ids = Enum.map(ingredients, & &1.id)

    socket
    |> assign(:ingredients, ingredients)
    |> assign(:uses, Meals.dish_names_by_ingredient())
    |> assign(:lookalikes, Meals.lookalikes(ingredients))
    |> update(:selected, fn selected -> Enum.filter(selected, &(&1 in ids)) end)
    |> choose_kept()
  end

  defp assign_new_form(socket),
    do: assign(socket, :new_form, to_form(Meals.change_ingredient(%Ingredient{}), id: "new"))

  # The name a merge keeps: what was picked, otherwise the one most dishes use.
  defp choose_kept(%{assigns: %{selected: selected, chosen_id: chosen, uses: uses}} = socket) do
    most_used = Enum.max_by(selected, &length(Map.get(uses, &1, [])), fn -> nil end)
    assign(socket, :keep_id, if(chosen in selected, do: chosen, else: most_used))
  end

  @impl true
  def handle_event("filter", params, socket) do
    {:noreply,
     socket
     |> assign(:query, params["query"] || "")
     |> assign(:show, params["show"] || "all")}
  end

  def handle_event("create", %{"ingredient" => params}, socket) do
    case Meals.create_ingredient(params) do
      {:ok, ingredient} ->
        {:noreply,
         socket
         |> assign_new_form()
         |> load()
         |> put_flash(:info, "#{ingredient.name} added")
         |> push_event("focus", %{id: "new_name"})}

      {:error, changeset} ->
        {:noreply, assign(socket, :new_form, to_form(changeset, id: "new"))}
    end
  end

  def handle_event("edit", %{"id" => id}, socket) do
    case find(socket, id) do
      nil ->
        {:noreply, socket}

      ingredient ->
        {:noreply,
         socket
         |> assign(:editing_id, ingredient.id)
         |> assign(:edit_form, to_form(Meals.change_ingredient(ingredient), id: "edit"))
         |> push_event("focus", %{id: "edit_name"})}
    end
  end

  def handle_event("cancel_edit", _params, socket), do: {:noreply, stop_editing(socket)}

  def handle_event("save", %{"ingredient" => params}, socket) do
    with %Ingredient{} = ingredient <- find(socket, socket.assigns.editing_id),
         {:ok, _} <- Meals.update_ingredient(ingredient, params) do
      {:noreply, socket |> stop_editing() |> load()}
    else
      nil ->
        {:noreply, stop_editing(socket)}

      {:error, changeset} ->
        {:noreply, assign(socket, :edit_form, to_form(changeset, id: "edit"))}
    end
  end

  def handle_event("delete", %{"id" => id}, socket) do
    case find(socket, id) do
      nil ->
        {:noreply, socket}

      ingredient ->
        :ok = Meals.delete_ingredient(ingredient)

        {:noreply,
         socket |> stop_editing() |> load() |> put_flash(:info, "#{ingredient.name} deleted")}
    end
  end

  def handle_event("select", %{"id" => id}, socket) do
    case find(socket, id) do
      nil ->
        {:noreply, socket}

      %{id: id} ->
        {:noreply,
         socket
         |> update(:selected, &if(id in &1, do: List.delete(&1, id), else: &1 ++ [id]))
         |> choose_kept()}
    end
  end

  def handle_event("clear_selected", _params, socket),
    do: {:noreply, assign(socket, selected: [], chosen_id: nil, keep_id: nil)}

  def handle_event("keep", %{"keep" => id}, socket) do
    case find(socket, id) do
      nil -> {:noreply, socket}
      %{id: id} -> {:noreply, socket |> assign(:chosen_id, id) |> choose_kept()}
    end
  end

  def handle_event("merge", _params, socket) do
    %{selected: selected, keep_id: keep_id} = socket.assigns

    if length(selected) < 2 do
      {:noreply, socket}
    else
      case Meals.merge_ingredients(picked(socket.assigns), find(socket, keep_id)) do
        {:ok, kept} ->
          {:noreply,
           socket
           |> assign(selected: [], chosen_id: nil, keep_id: nil)
           |> stop_editing()
           |> load()
           |> put_flash(:info, "Merged into #{kept.name}")}

        {:error, reason} ->
          {:noreply, put_flash(socket, :error, merge_error(reason))}
      end
    end
  end

  # A likely typo, e.g. carot and carrot (ADR 0041).
  def handle_event("resolve_lookalike", params, socket) do
    %{ingredients: ingredients, lookalikes: lookalikes} = socket.assigns

    socket =
      case resolve_lookalike(params, ingredients, lookalikes) do
        :ok -> socket
        {:error, message} -> put_flash(socket, :error, message)
      end

    {:noreply, socket |> stop_editing() |> load()}
  end

  defp stop_editing(socket), do: assign(socket, editing_id: nil, edit_form: nil)

  defp find(socket, id),
    do: Enum.find(socket.assigns.ingredients, &(to_string(&1.id) == to_string(id)))

  defp picked(%{ingredients: ingredients, selected: selected}),
    do: Enum.filter(ingredients, &(&1.id in selected))

  defp shown(assigns) do
    query = assigns.query |> String.trim() |> String.downcase()

    Enum.filter(assigns.ingredients, fn i ->
      String.contains?(String.downcase(i.name), query) and
        case assigns.show do
          "lookalikes" -> is_map_key(assigns.lookalikes, i.id)
          "unused" -> not is_map_key(assigns.uses, i.id)
          _ -> true
        end
    end)
  end

  defp filters(assigns) do
    unused = Enum.count(assigns.ingredients, &(not is_map_key(assigns.uses, &1.id)))

    [
      {"all", "All", length(assigns.ingredients)},
      {"lookalikes", "Possible duplicates", map_size(assigns.lookalikes)},
      {"unused", "Not used", unused}
    ]
  end

  defp used_in([]), do: "Not used"

  defp used_in(names) do
    {first, rest} = Enum.split(names, 3)
    more = if rest == [], do: "", else: " and #{length(rest)} more"
    Enum.join(first, ", ") <> more
  end

  defp delete_message([]), do: "No dish uses it."

  defp delete_message(names),
    do:
      "It will be taken out of #{used_in(names)}, including in past meals. This can't be undone."

  defp merge_message(picked, keep_id) do
    others = for i <- picked, i.id != keep_id, do: i.name
    "Every dish with #{Enum.join(others, ", ")} will use it instead. This can't be undone."
  end

  @impl true
  def render(assigns) do
    assigns =
      assign(assigns, shown: shown(assigns), filters: filters(assigns), picked: picked(assigns))

    ~H"""
    <Layouts.app flash={@flash}>
      <div class="mx-auto max-w-3xl">
        <.link
          navigate={~p"/"}
          class="mb-3 inline-flex items-center gap-1 text-sm text-base-content/60 hover:text-primary"
        >
          <.icon name="hero-arrow-left-micro" class="size-4" /> Home
        </.link>
        <h1 class="text-3xl font-extrabold tracking-tight sm:text-4xl">Ingredients</h1>
        <p class="mt-1 text-base-content/60">
          Shared by every dish, so a change here shows everywhere. Tick two or more to merge them.
        </p>

        <.form
          for={@new_form}
          id="new-ingredient"
          phx-submit="create"
          class="mt-6 flex flex-wrap items-start gap-x-2"
        >
          <div class="min-w-48 flex-1">
            <.input
              field={@new_form[:name]}
              type="text"
              placeholder="New ingredient"
              aria-label="New ingredient"
              autocomplete="off"
            />
          </div>
          <div class="w-40">
            <.input
              field={@new_form[:category]}
              type="select"
              prompt="Not filed"
              options={Ingredient.category_options()}
              aria-label="Aisle"
            />
          </div>
          <button id="create-ingredient" class="btn btn-glow mt-1 rounded-full">
            <.icon name="hero-plus" class="size-4" /> Add
          </button>
        </.form>

        <form
          id="ingredient-filter"
          phx-change="filter"
          phx-submit="filter"
          class="mt-4 flex flex-wrap items-start gap-2"
        >
          <div class="min-w-48 flex-1">
            <.input
              type="text"
              id="ingredient-query"
              name="query"
              value={@query}
              placeholder="Find an ingredient"
              aria-label="Find an ingredient"
              autocomplete="off"
              phx-debounce="150"
            />
          </div>
          <label
            :for={{value, label, count} <- @filters}
            class={[
              "btn btn-sm mt-2 rounded-full",
              if(@show == value, do: "btn-primary", else: "btn-glass")
            ]}
          >
            <input
              type="radio"
              name="show"
              value={value}
              checked={@show == value}
              class="sr-only"
            />
            {label} <span class="tabular-nums opacity-70">{count}</span>
          </label>
        </form>

        <p :if={@shown == []} id="no-ingredients" class="mt-6 text-base-content/60">
          {if @ingredients == [],
            do: "No ingredients yet. Add one here, or from a dish.",
            else: "Nothing matches."}
        </p>

        <ul id="ingredients" class="mt-4 grid grid-cols-1 gap-1.5">
          <li
            :for={i <- @shown}
            id={"ingredient-#{i.id}"}
            class={[
              "glass rounded-xl px-3 py-2 transition",
              i.id in @selected && "outline-2 outline-primary/60"
            ]}
          >
            <%= if @editing_id == i.id do %>
              <.edit_form form={@edit_form} ingredient={i} uses={Map.get(@uses, i.id, [])} />
            <% else %>
              <div class="flex items-center gap-3">
                <input
                  type="checkbox"
                  id={"select-#{i.id}"}
                  checked={i.id in @selected}
                  phx-click="select"
                  phx-value-id={i.id}
                  aria-label={"Select #{i.name} to merge"}
                  class="checkbox checkbox-sm"
                />
                <div class="min-w-0 flex-1">
                  <span class="font-medium">{i.name}</span>
                  <span class="block truncate text-xs text-base-content/50">
                    {used_in(Map.get(@uses, i.id, []))}
                  </span>
                </div>
                <span class="shrink-0 text-right text-xs text-base-content/60">
                  {if i.category, do: Ingredient.category_label(i.category)}
                  <span :if={i.staple} class="block">Always in</span>
                </span>
                <button
                  type="button"
                  id={"edit-ingredient-#{i.id}"}
                  phx-click="edit"
                  phx-value-id={i.id}
                  aria-label={"Edit #{i.name}"}
                  class="btn btn-sm btn-circle btn-ghost"
                >
                  <.icon name="hero-pencil-square" class="size-4" />
                </button>
              </div>
              <.ingredient_lookalike ingredient={i} lookalike={@lookalikes[i.id]} />
            <% end %>
          </li>
        </ul>

        <%!-- The wrapper sticks, as .glass sets its own position. --%>
        <div
          :if={@picked != []}
          id="merge-bar"
          class="sticky bottom-4 z-20 mt-6 rounded-2xl bg-base-100"
        >
          <div class="glass pop-in flex flex-wrap items-center gap-3 rounded-2xl p-4">
            <form id="merge-form" phx-change="keep" phx-submit="keep" class="min-w-56 flex-1">
              <p class="mb-2 text-sm font-semibold">
                {if length(@picked) == 1,
                  do: "Tick another to merge it with #{hd(@picked).name}",
                  else: "Merge #{length(@picked)} ingredients. Which name should they keep?"}
              </p>
              <div :if={length(@picked) > 1} class="flex flex-wrap gap-x-4 gap-y-2">
                <label
                  :for={i <- @picked}
                  class="flex cursor-pointer items-center gap-1.5 text-sm"
                >
                  <input
                    type="radio"
                    id={"keep-#{i.id}"}
                    name="keep"
                    value={i.id}
                    checked={i.id == @keep_id}
                    class="radio radio-sm radio-primary"
                  />
                  {i.name}
                </label>
              </div>
            </form>
            <button
              type="button"
              id="clear-selected"
              phx-click="clear_selected"
              class="btn btn-sm btn-ghost rounded-full"
            >
              Cancel
            </button>
            <.confirm_button
              :if={length(@picked) > 1}
              id="merge-ingredients"
              title={"Merge into #{Enum.find(@picked, &(&1.id == @keep_id)).name}?"}
              message={merge_message(@picked, @keep_id)}
              confirm_label="Merge"
              on_confirm={JS.push("merge")}
              class="btn btn-sm btn-primary rounded-full"
            >
              Merge
            </.confirm_button>
          </div>
        </div>
      </div>
    </Layouts.app>
    """
  end

  attr :form, :any, required: true
  attr :ingredient, Ingredient, required: true
  attr :uses, :list, required: true

  defp edit_form(assigns) do
    ~H"""
    <.form
      for={@form}
      id="edit-ingredient"
      phx-submit="save"
      phx-window-keydown="cancel_edit"
      phx-key="escape"
      class="py-1"
    >
      <div class="flex flex-wrap items-start gap-x-2">
        <div class="min-w-48 flex-1">
          <.input field={@form[:name]} type="text" aria-label="Name" autocomplete="off" />
        </div>
        <div class="w-40">
          <.input
            field={@form[:category]}
            type="select"
            prompt="Not filed"
            options={Ingredient.category_options()}
            aria-label="Aisle"
          />
        </div>
      </div>
      <.input field={@form[:staple]} type="checkbox" label="Always in the cupboard" />
      <div class="flex items-center gap-2">
        <.confirm_button
          id="delete-ingredient"
          title={"Delete #{@ingredient.name}?"}
          message={delete_message(@uses)}
          confirm_label="Delete"
          tone={:danger}
          on_confirm={JS.push("delete", value: %{id: @ingredient.id})}
          class="btn btn-sm btn-ghost mr-auto rounded-full text-error"
        >
          <.icon name="hero-trash" class="size-4" /> Delete
        </.confirm_button>
        <button
          type="button"
          id="cancel-edit"
          phx-click="cancel_edit"
          class="btn btn-sm btn-ghost rounded-full"
        >
          Cancel
        </button>
        <button id="save-ingredient" class="btn btn-sm btn-primary rounded-full">Save</button>
      </div>
    </.form>
    """
  end
end
