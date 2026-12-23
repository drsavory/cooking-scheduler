# 0049. Dragging dishes on the Kitchen load graph

- Status: Accepted
- Date: 2026-12-22
- Amends: 0027, 0028, 0046

## Context

The Kitchen load panel (ADR 0027) shows each dish as a bar on its appliance's
timeline, but changing a dish's timing or oven meant finding its row in the
list below and editing fields. Rest times are suggestions, not fixed
constraints (ADR 0046), so the graph should let the cook try different
arrangements directly without making the resting suggestion look like occupied
appliance time.

## Decision

Dish bars on the Kitchen load graph are **draggable**:

- **Horizontal drag** shifts prep, cook and out earlier or later while the
  dish's course serving time stays fixed. This maps to the meal-specific
  `cook_offset_minutes`: dragging right by 30 minutes adds 30 to that offset.
  Movement snaps to 5-minute steps and is measured from the actual timeline
  track width. The cook-offset validation still applies (ADR 0050).
- **Vertical drag** onto another compatible appliance row sets `appliance_id`.
  Oven dishes can move between oven rows and appliance dishes between `other`
  appliance rows. Ring dishes are horizontal-only: the planner assigns rings
  and the meal-dish changeset clears their `appliance_id`, so offering a ring
  drop would suggest a move that cannot be persisted.
- A horizontal-only drop does not pin an automatically assigned oven or
  appliance. A vertical drop explicitly pins the dish to the target appliance.
  The normal planner still reports capacity, temperature and timing issues
  after the move.
- **Rest is label-only on this graph.** The cook bar shows the actual gap from
  the end of cooking to the main **Dinner at** time, not the dish's recommended
  rest or course-specific serving time. The tooltip shows both endpoints and
  the recommended rest separately (ADR 0050). There is no rest tail or extra
  timeline geometry, so resting never looks like appliance occupancy and
  cannot intercept another dish's pointer events. This supersedes the
  resting-bar presentation in ADR 0046 for the Plan screen's Kitchen load;
  cooking-screen behavior is unchanged.
- A **click without drag** still jumps to the dish's row (ADR 0028). Only the
  cook bar is a drag target; its geometry remains `cook_at` through `out_at`.
- During drag, a simple non-interactive ghost follows the pointer and only
  compatible rows highlight. Dropping outside a compatible row cancels. The
  hook handles pointer capture, Escape, pointer cancellation, window blur,
  disconnection, destruction and LiveView patches without leaving ghosts or
  stale listeners behind. A completed or cancelled drag suppresses its
  resulting click; an ordinary click is not suppressed.

The drag interaction lives in the colocated `.KitchenLoadDrag` hook. On drop
it pushes `move_dish` with string-valued dish id, minute delta and optional
target appliance id. `PlanLive` scopes the dish lookup to the current meal,
validates the target kind, and applies changes through
`Meals.update_meal_dish/2`, so the plan re-derives and broadcasts like any
other edit. Malformed, stale and incompatible events are harmless no-ops;
validation failures leave the saved dish unchanged and show an error.

## Consequences

- `cook_offset_minutes` absorbs horizontal drags. `serve_offset_minutes`, the
  course serving time and `rest_minutes` (the recommendation) stay unchanged,
  while the actual rest gap changes when cook end moves (ADR 0050). The offset
  is meal-specific: copying a meal preserves it, but library dishes do not
  inherit it.
- Vertical drops between incompatible rows (for example, an oven dish onto a
  hob row) are refused client-side and server-side; the bar snaps back.
- Rest remains visible without extending the cook bar or participating in
  dragging. Course offsets still control course serving times; the actual-rest
  label deliberately uses the main Dinner at endpoint instead (ADR 0050).
- The graph continues to receive LiveView patches, so capacity and positions
  stay current. Its endpoint includes planned cook ends as well as course
  serves, so a cook-only drag cannot clip a bar that moves beyond Dinner at.
  Drag state is temporary client state and is never allowed to replace
  server-rendered bar geometry.
