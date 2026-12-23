defmodule CookingScheduler.PlannerTest do
  use ExUnit.Case, async: true

  alias CookingScheduler.Kitchen.Appliance
  alias CookingScheduler.Meals.MealDish
  alias CookingScheduler.Planner

  @serve 13 * 60 + 30

  test "an oven dish pointing at something that isn't an oven is placed like an unpinned one" do
    grill = %Appliance{id: 9, kind: :other, name: "Grill"}
    [entry] = Planner.plan([dish(1, appliance_id: 9)], @serve, [oven(1, "Oven"), grill])

    assert entry.resource.id == 1
    assert entry.source == :suggested
    assert entry.issues == []
  end

  defp oven(id, name, unit \\ :gas_mark, min \\ 0.25, max \\ 9.0),
    do: %Appliance{id: id, kind: :oven, name: name, temp_unit: unit, min_temp: min, max_temp: max}

  defp ring(id, size), do: %Appliance{id: id, kind: :ring, name: "#{size} #{id}", size: size}

  defp dish(id, attrs) do
    struct(
      %MealDish{
        id: id,
        name: "MealDish #{id}",
        method: :oven,
        temp: 4.0,
        temp_unit: :gas_mark,
        prep_minutes: 0,
        cook_minutes: 60,
        rest_minutes: 0
      },
      attrs
    )
  end

  defp entry(entries, id), do: Enum.find(entries, &(&1.dish.id == id))

  test "times count back from serving, including rest" do
    d = dish(1, prep_minutes: 60, cook_minutes: 270, rest_minutes: 120)
    [e] = Planner.plan([d], @serve, [oven(1, "Oven")])

    assert e.out_at == @serve - 120
    assert e.cook_at == e.out_at - 270
    assert e.prep_at == e.cook_at - 60
    assert e.serve_at == @serve
  end

  test "dishes at similar temperatures share an oven; a different one goes elsewhere" do
    ovens = [oven(1, "Left"), oven(2, "Right")]
    dishes = [dish(1, temp: 4.0), dish(2, temp: 4.0), dish(3, temp: 8.0, cook_minutes: 60)]
    entries = Planner.plan(dishes, @serve, ovens)

    assert entry(entries, 1).resource.id == entry(entries, 2).resource.id
    assert entry(entries, 3).resource.id != entry(entries, 1).resource.id
    assert Enum.all?(entries, &(&1.issues == []))
  end

  test "dishes only share an oven while their space adds up to one oven" do
    ovens = [oven(1, "Left"), oven(2, "Right")]

    fits =
      Planner.plan([dish(1, oven_share: :half), dish(2, oven_share: :third)], @serve, ovens)

    assert entry(fits, 1).resource.id == entry(fits, 2).resource.id

    full =
      Planner.plan([dish(1, oven_share: :full), dish(2, oven_share: :quarter)], @serve, ovens)

    assert entry(full, 1).resource.id != entry(full, 2).resource.id
    assert Enum.all?(full, &(&1.issues == []))

    [_, no_room] =
      Planner.plan([dish(1, oven_share: :full), dish(2, oven_share: :quarter)], @serve, [
        oven(1, "Only")
      ])

    assert no_room.issues == ["No oven with room at this temperature around this time"]
  end

  test "clashing temperatures with only one oven are flagged, not double-booked" do
    entries = Planner.plan([dish(1, temp: 4.0), dish(2, temp: 8.0)], @serve, [oven(1, "Only")])
    flagged = Enum.filter(entries, &(&1.issues != []))

    assert [%{resource: nil, issues: ["No oven with room at this temperature around this time"]}] =
             flagged
  end

  test "dishes that don't overlap in time can use the same oven at different temperatures" do
    a = dish(1, temp: 4.0, cook_minutes: 60, rest_minutes: 60)
    b = dish(2, temp: 8.0, cook_minutes: 15, rest_minutes: 0)
    entries = Planner.plan([a, b], @serve, [oven(1, "Only")])
    assert Enum.all?(entries, &(&1.issues == []))
  end

  test "an oven that can't reach the temperature is skipped" do
    low = oven(1, "Small", :celsius, 50.0, 180.0)
    hot = oven(2, "Big", :celsius, 50.0, 250.0)
    [e] = Planner.plan([dish(1, temp: 8.0)], @serve, [low, hot])
    assert e.resource.id == 2
  end

  test "pinning forces the oven" do
    entries = Planner.plan([dish(1, appliance_id: 2)], @serve, [oven(1, "A"), oven(2, "B")])
    assert [%{resource: %{id: 2}, source: :pinned}] = entries
  end

  test "rings are used up: each dish gets its own, and we run out" do
    rings = [ring(1, :small), ring(2, :medium)]
    dishes = for id <- 1..3, do: dish(id, method: :ring, ring_size: :small, cook_minutes: 30)
    entries = Planner.plan(dishes, @serve, rings)

    assigned = entries |> Enum.map(& &1.resource) |> Enum.reject(&is_nil/1) |> Enum.map(& &1.id)
    assert Enum.sort(assigned) == [1, 2]
    assert [%{issues: [msg]}] = Enum.filter(entries, &(&1.resource == nil))
    assert msg =~ "No free small"
  end

  test "a ring is free again once the dish before it is done" do
    rings = [ring(1, :medium)]
    early = dish(1, method: :ring, ring_size: :medium, cook_minutes: 30, rest_minutes: 60)
    late = dish(2, method: :ring, ring_size: :medium, cook_minutes: 30)
    entries = Planner.plan([early, late], @serve, rings)
    assert Enum.all?(entries, &(&1.issues == []))
  end

  test "a small request can use a bigger ring but not vice versa" do
    entries = Planner.plan([dish(1, method: :ring, ring_size: :large)], @serve, [ring(1, :small)])
    assert [%{resource: nil}] = entries
    entries = Planner.plan([dish(1, method: :ring, ring_size: :small)], @serve, [ring(1, :large)])
    assert [%{resource: %{id: 1}}] = entries
  end

  test "appliance clash is flagged" do
    cooker = %Appliance{id: 9, kind: :other, name: "Slow cooker"}
    a = dish(1, method: :appliance, appliance_id: 9, cook_minutes: 360)
    b = dish(2, method: :appliance, appliance_id: 9, cook_minutes: 60)
    entries = Planner.plan([a, b], @serve, [cooker])

    assert Enum.any?(
             entries,
             &Enum.any?(&1.issues, fn i -> i =~ "Slow cooker is also needed" end)
           )
  end

  test "dishes with no cooking time are called out" do
    [e] = Planner.plan([dish(1, cook_minutes: 0)], @serve, [oven(1, "Oven")])
    assert e.issues == ["Add a cooking time so we can schedule this"]
  end

  test "sorted by when you need to start" do
    entries =
      Planner.plan([dish(1, cook_minutes: 30), dish(2, cook_minutes: 120, temp: 8.0)], @serve, [
        oven(1, "A"),
        oven(2, "B")
      ])

    assert Enum.map(entries, & &1.dish.id) == [2, 1]
  end

  test "gas mark / celsius conversion" do
    # Ovens and dishes compare through UnitConversion, in the kitchen's own unit names.
    assert Appliance.range_celsius(oven(1, "Gas", :gas_mark, 0.25, 7.0)) == {110.0, 220.0}
    assert {lo, hi} = Appliance.range_celsius(oven(1, "F", :fahrenheit, nil, 350.0))
    assert lo == 0.0
    assert_in_delta hi, 176.67, 0.01
  end

  describe "load/2" do
    test "adds up oven space where dishes overlap" do
      kitchen = [oven(1, "Oven")]
      a = dish(1, cook_minutes: 120, oven_share: :half)
      b = dish(2, cook_minutes: 60, oven_share: :third)

      [row] = kitchen |> then(&Planner.plan([a, b], @serve, &1)) |> Planner.load(kitchen)

      assert row.capacity == 12
      assert row.peak == 10
      assert Enum.map(row.segments, & &1.used) == [6, 10]
    end

    test "gives each dish its own bar, as tall as its oven space" do
      kitchen = [oven(1, "Oven")]
      a = dish(1, cook_minutes: 120, oven_share: :half)
      b = dish(2, cook_minutes: 60, oven_share: :third)
      c = dish(3, cook_minutes: 30, oven_share: :third, rest_minutes: 90)

      [row] = Planner.load(Planner.plan([a, b, c], @serve, kitchen), kitchen)

      bars = Map.new(row.slots, &{&1.entry.dish.id, {&1.offset, &1.units}})
      # a takes the bottom half; c is out before b goes in, so they share the space above.
      assert bars == %{1 => {0, 6}, 3 => {6, 4}, 2 => {6, 4}}
      refute Enum.any?(row.slots, & &1.over?)
    end

    test "free space is the gaps left in the oven, merged over time" do
      kitchen = [oven(1, "Oven")]
      a = dish(1, cook_minutes: 120, oven_share: :half)
      b = dish(2, cook_minutes: 60, oven_share: :third)
      c = dish(3, cook_minutes: 30, oven_share: :third, rest_minutes: 90)

      [row] = Planner.load(Planner.plan([a, b, c], @serve, kitchen), kitchen)
      free = Planner.free_space(row, @serve - 180, @serve)

      assert %{from: @serve - 180, to: @serve - 120, offset: 0, units: 12} in free
      # Above c, then above b, the top sixth is free.
      assert %{from: @serve - 120, to: @serve - 90, offset: 10, units: 2} in free
      assert %{from: @serve - 60, to: @serve, offset: 10, units: 2} in free
      # Between c coming out and b going in, the whole top half is free.
      assert %{from: @serve - 90, to: @serve - 60, offset: 6, units: 6} in free
      assert length(free) == 4
    end

    test "flags the dishes in an overfull oven" do
      kitchen = [oven(1, "Oven")]
      a = dish(1, cook_minutes: 60, oven_share: :full, appliance_id: 1)
      b = dish(2, cook_minutes: 60, oven_share: :half, appliance_id: 1)

      [row] = Planner.load(Planner.plan([a, b], @serve, kitchen), kitchen)

      bars = Map.new(row.slots, &{&1.entry.dish.id, {&1.offset, &1.units}})
      # The whole-oven dish fills the oven; the other sits above the full line.
      assert bars == %{1 => {0, 12}, 2 => {12, 6}}
      assert Enum.all?(row.slots, & &1.over?)
    end

    test "a longer rest frees the oven sooner" do
      kitchen = [oven(1, "Oven")]
      long = dish(1, cook_minutes: 60, oven_share: :full)

      [tight] = Planner.load(Planner.plan([long], @serve, kitchen), kitchen)

      [rested] =
        Planner.load(Planner.plan([%{long | rest_minutes: 30}], @serve, kitchen), kitchen)

      assert List.last(tight.segments).to == @serve
      assert List.last(rested.segments).to == @serve - 30
    end

    test "ovens come first, then the rest in kitchen order" do
      kitchen = [ring(1, :small), oven(2, "Main"), ring(3, :large), oven(4, "Top")]
      rows = Planner.load([], kitchen)
      assert Enum.map(rows, & &1.id) == ["2", "4", "rings-small", "rings-large"]
    end

    test "unused appliances go to the bottom, ovens still first among them" do
      kitchen = [ring(1, :small), oven(2, "Main"), ring(3, :large), oven(4, "Top")]
      hob = dish(1, method: :ring, ring_size: :large)
      rows = Planner.load(Planner.plan([hob], @serve, kitchen), kitchen)
      assert Enum.map(rows, & &1.id) == ["rings-large", "2", "4", "rings-small"]
    end

    test "rings of the same size share a row, a slot per ring" do
      kitchen = [ring(1, :medium), ring(2, :large), ring(3, :medium)]
      a = dish(1, method: :ring, ring_size: :medium, cook_minutes: 30)
      b = dish(2, method: :ring, ring_size: :medium, cook_minutes: 20)

      assert [row, _large] = Planner.load(Planner.plan([a, b], @serve, kitchen), kitchen)
      assert row.id == "rings-medium"
      assert row.name == "2 Medium rings"
      assert row.capacity == 2
      assert row.peak == 2
      # Each dish sits in the slot of the ring it is on.
      assert row.slots |> Enum.map(&{&1.offset, &1.entry.resource.id}) |> Enum.sort() ==
               [{0, 1}, {1, 3}]

      # One box per free ring, not one across both.
      assert [%{offset: 0, units: 1}, %{offset: 1, units: 1}] =
               row |> Planner.free_space(@serve - 60, @serve) |> Enum.take(2)
    end

    test "rings and appliances hold one thing at a time; idle appliances have no slots" do
      kitchen = [oven(1, "Oven"), ring(2, :large)]
      hob = dish(1, method: :ring, ring_size: :large)

      assert [row, idle] = Planner.load(Planner.plan([hob], @serve, kitchen), kitchen)
      assert idle.id == "1"
      assert idle.slots == []
      assert idle.peak == 0
      assert [%{from: 600, to: 720, offset: 0, units: 12}] = Planner.free_space(idle, 600, 720)
      assert row.id == "rings-large"
      assert row.kind == :rings
      assert row.capacity == 1
      assert row.peak == 1
    end

    test "idle rings of a size are free one by one" do
      kitchen = [ring(1, :large), ring(2, :large)]
      [row] = Planner.load([], kitchen)

      assert [%{offset: 0, units: 1}, %{offset: 1, units: 1}] =
               Planner.free_space(row, 600, 720)
    end
  end

  describe "courses" do
    test "a dish's serving offset moves its whole timeline" do
      starter = dish(1, serve_offset_minutes: -45, cook_minutes: 20)
      pudding = dish(2, serve_offset_minutes: 60, cook_minutes: 30)
      entries = Planner.plan([starter, pudding], @serve, [oven(1, "Oven")])

      assert entry(entries, 1).serve_at == @serve - 45
      assert entry(entries, 1).cook_at == @serve - 45 - 20
      assert entry(entries, 2).serve_at == @serve + 60
      assert Planner.last_serve(entries, @serve) == @serve + 60
    end
  end

  describe "cook offsets" do
    test "dragging moves prep, cooking and out without moving serving or recommended rest" do
      d =
        dish(1,
          prep_minutes: 60,
          cook_minutes: 270,
          rest_minutes: 120,
          serve_offset_minutes: -45,
          cook_offset_minutes: 30
        )

      [e] = Planner.plan([d], @serve, [oven(1, "Oven")])

      assert e.serve_at == @serve - 45
      assert e.out_at == @serve - 45 - 120 + 30
      assert e.cook_at == e.out_at - 270
      assert e.prep_at == e.cook_at - 60
      assert e.dish.rest_minutes == 120
      assert e.dish.serve_offset_minutes == -45
      assert Planner.actual_rest_minutes(e, @serve) == 135
    end

    test "the graph endpoint includes a cook end after the last serving time" do
      d = dish(1, rest_minutes: 0, cook_offset_minutes: 45)
      [e] = Planner.plan([d], @serve, [oven(1, "Oven")])

      assert e.serve_at == @serve
      assert e.out_at == @serve + 45
      assert Planner.last_serve([e], @serve) == @serve
      assert Planner.last_timeline([e], @serve) == @serve + 45
      assert Planner.actual_rest_minutes(e, @serve) == -45
    end
  end

  describe "oven events" do
    test "preheat before the first dish, then a change when a hotter dish goes in later" do
      o = %{oven(1, "Main") | preheat_minutes: 20}
      long = dish(1, temp: 4.0, cook_minutes: 180)
      hot = dish(2, temp: 8.0, cook_minutes: 30, rest_minutes: 0)
      # only one oven, so the hot dish is placed after the long one is out
      long = %{long | rest_minutes: 40}
      entries = Planner.plan([long, hot], @serve, [o])
      assert Enum.all?(entries, &(&1.issues == []))

      [preheat, adjust] = Planner.oven_events(entries, [o])
      assert %{kind: :preheat, at: at, temp: {4.0, :gas_mark}, id: "preheat:1:1"} = preheat
      assert at == entry(entries, 1).cook_at - 20
      assert %{kind: :adjust, temp: {8.0, :gas_mark}, id: "adjust:1:2"} = adjust
      assert adjust.at == entry(entries, 2).cook_at
    end

    test "dishes at the same temperature don't produce a change" do
      o = oven(1, "Main")
      entries = Planner.plan([dish(1, []), dish(2, cook_minutes: 30)], @serve, [o])
      assert [%{kind: :preheat}] = Planner.oven_events(entries, [o])
    end

    test "the temperature is shown in the oven's own scale" do
      o = oven(1, "Fan", :celsius, 50.0, 250.0)
      entries = Planner.plan([dish(1, temp: 6.0)], @serve, [o])
      assert [%{temp: {200.0, :celsius}}] = Planner.oven_events(entries, [o])
    end
  end

  describe "suggestions" do
    test "a dish that can't be placed gets small fixes that work" do
      only = oven(1, "Only")
      a = dish(1, temp: 4.0, cook_minutes: 60)
      b = dish(2, temp: 8.0, cook_minutes: 30)
      [%{label: label, attrs: attrs} | _] = Planner.suggest([a, b], @serve, [only], 2)
      assert label =~ "Rest"
      fixed = Planner.plan([a, struct(b, attrs)], @serve, [only])
      assert Enum.all?(fixed, &(&1.issues == []))
    end

    test "another oven is offered when there is one" do
      ovens = [oven(1, "Left"), oven(2, "Right")]
      a = dish(1, temp: 4.0, appliance_id: 1)
      b = dish(2, temp: 8.0, appliance_id: 1)
      labels = Enum.map(Planner.suggest([a, b], @serve, ovens, 2), & &1.label)
      assert "Use Right" in labels
    end

    test "nothing to suggest for a dish without problems" do
      assert Planner.suggest([dish(1, [])], @serve, [oven(1, "Oven")], 1) == []
    end
  end

  test "two lots of a dish take twice the oven space" do
    puddings = dish(1, oven_share: :third, batches: 2, appliance_id: 1)
    half = dish(2, oven_share: :half, appliance_id: 1)
    quarter = dish(2, oven_share: :quarter, appliance_id: 1)

    entries = Planner.plan([puddings, quarter], @serve, [oven(1, "Oven")])
    assert Enum.all?(entries, &(&1.issues == []))
    assert [%{peak: 11}] = Planner.load(entries, [oven(1, "Oven")])

    entries = Planner.plan([puddings, half], @serve, [oven(1, "Oven")])
    assert Enum.any?(entries, &(&1.issues != []))
  end

  test "lots that need more than a whole oven say so, pinned or not" do
    for id <- [nil, 1] do
      d = dish(1, oven_share: :half, batches: 3, appliance_id: id)
      [e] = Planner.plan([d], @serve, [oven(1, "Oven")])
      assert e.issues == ["3 lots won't fit in one oven together"]
    end
  end
end
