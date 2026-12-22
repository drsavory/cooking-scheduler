# 0048. Prep dish details

- Status: Accepted
- Date: 2026-12-22
- Amends: 0004, 0047

## Context

Prep is where the cooking actually starts: chopping, marinating, getting amounts
ready. The screen only let you tick dishes off. The ingredient chips show names
and amounts, but the recipe link, times, steps and notes were reachable only by
leaving Prep for the dish's page. Plan and Cook already solve this with the
shared read-only `DishInfo` modal (ADR 0047); Prep had no way to open it.

## Decision

- Every tick row on Prep (both "Check the ingredients are in" and "Prep ahead")
  gains an info button that opens the same `DishInfo` modal as Plan and Cook:
  ingredients with amounts for all lots, times, prep and cooking steps, notes,
  the recipe link and a "Full details" link.
- The button sits beside the tick button, not on the dish name: the name lives
  inside the tick button (the whole row ticks), and buttons cannot nest. The row
  is now a `div` wrapping the tick button and the info button, so the tick target
  stays as large as it was.
- "Full details" opens the dish page with `from=prep`, and the dish page's back
  link returns to Prep (previously only `from=cook` had its own back link).
- The modal stays in step with ticks and edits made elsewhere while it is open,
  as on Plan and Cook (`DishInfo.refresh` on every load).

## Consequences

- Prep keeps its ticking behaviour and gain the same quick look at a dish as the
  other two screens; no new data or routes.
