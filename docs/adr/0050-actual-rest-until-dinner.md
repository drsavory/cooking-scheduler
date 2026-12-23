# 0050. Cook-only dragging and actual rest to Dinner at

- Status: Accepted
- Date: 2026-12-23
- Amends: 0018, 0046, 0049

## Context

A dish's `rest_minutes` is a recommendation, but it is not necessarily the rest
that the resulting plan gives the cook. The Kitchen load graph also has two
different serving endpoints: each entry's course-specific `serve_at`, and the
main meal's **Dinner at** time. Its timeline can extend to the last course, so
that endpoint is not a safe substitute for Dinner at either.

The graph previously labelled the recommendation as though it were the actual
rest. Horizontal dragging also changed `serve_offset_minutes`, moving cooking
and the dish's serving time together. That conflicted with treating Dinner at
as the fixed endpoint: the cook needs to move the cooking arrangement while
leaving serving and the recommended rest setting alone.

## Decision

- Keep `rest_minutes` as the dish's **recommended rest**. Add a meal-specific,
  signed `cook_offset_minutes` (default 0), validated to six hours either side
  of the recommended cooking plan. An additive migration adds the column only
  to `meal_dishes`; library dishes do not inherit the adjustment.
- Horizontal dragging updates `cook_offset_minutes`, not
  `serve_offset_minutes`. The planner calculates:

      course serve = main Dinner at + serve offset
      cook end     = course serve - recommended rest + cook offset
      cook start   = cook end - cook time
      prep start   = cook start - prep time

  Thus dragging moves prep/cook/out while Dinner at, the course serving time
  and the recommended rest stay fixed. Copying a meal preserves its cook
  offsets; normal library sync does not copy them.
- Calculate **actual rest** in `Planner` as:

      actual rest = main meal Dinner at - planned cook end (`entry.out_at`)

  Do not use the dish's course-specific `serve_at` or the graph's last-course
  endpoint for this calculation. A negative result means cooking finishes after
  Dinner at.
- On the Plan screen's Kitchen load graph, show a positive actual gap on the
  cook bar, for example `1h 15m rest`. The tooltip states the cook-end and
  Dinner at endpoints and shows the recommended rest separately. When rest
  details are shown, a zero or negative gap is described rather than formatted
  as a negative duration; no rest tail or other rest geometry is added.
- Extend the graph's endpoint to the later of any course serve or planned cook
  end. A cook-only drag can therefore move a bar beyond Dinner at without
  clipping it or distorting the timeline.
- Plan-row Out/Serve chips compare cook end with the course serve directly,
  rather than inferring a gap from recommended rest. A zero recommendation with
  a cook offset can therefore still show separate Out and Serve chips.

## Consequences

- Actual rest can be shorter or longer than the recommendation, including for a
  dish with a course offset. A later course can finish after the main Dinner at;
  the tooltip states that neutrally and does not call it a course-lateness
  warning.
- Capacity, oven events, the run sheet and live-cooking tasks follow the shifted
  prep/cook/out entries. Course serving times and the existing live-cooking
  rest/lateness rules keep their meanings; the Plan graph's rest label is the
  actual gap to the main Dinner at, not a replacement for those rules.
- Validation failures leave both timing offsets and the recommended rest
  unchanged. Malformed, stale and cross-meal drag events remain harmless no-ops.
