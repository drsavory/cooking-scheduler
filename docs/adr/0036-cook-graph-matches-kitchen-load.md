# 0036. The cook graph matches the plan's Kitchen load

- Status: Accepted
- Date: 2026-12-13
- Amends: 0008, 0011

## Context

The plan's Kitchen load (ADR 0027) and the cook screen's whole-meal graph show the same dishes on
the same appliances, but looked unrelated: different appliance names and order, dish names in a
column rather than on the bars, and orange bars for everything rather than blue for the hob.

## Decision

- The cook graph uses `Planner.load/2` for its blocks, so appliances have the same names, grouping
  and order as on the plan. Unused appliances are left out, and dishes with no appliance come last.
- Same layout: appliance and a status line on the left, a block on the right, names on the bars.
  The status says what's happening: "2 in now", "Next at 11:35" or "All done".
- Same bar colours, from `GraphComponents.bar_tone/2`: orange for ovens, blue for the rest. A bar
  is tinted until the dish starts, solid while it cooks, and grey once it's out.
- **It keeps a lane per dish**, rather than stacking by oven space. Prep and rest are drawn either
  side of the bar, and would collide with other dishes in a shared slot.
- Names that don't fit in a bar sit beside it, so they can be read without hovering.

## Consequences

- The time axes still differ: the cook graph also covers prep, now, and running late.
- Free space and over-capacity stay on the plan, where you can act on them.
