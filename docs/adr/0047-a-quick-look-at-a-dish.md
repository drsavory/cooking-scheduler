# 0047. A quick look at a dish

- Status: Accepted
- Date: 2026-12-19
- Amends: 0019, 0026, 0045

## Context

Ingredients and times are needed again and again: while planning, and mid-cook to make a batter.
They were on the dish's own page, which meant leaving the plan or the cook screen.

## Decision

- Tapping a dish on the Plan or Cook screen opens one shared, read-only modal (`DishInfo`):
  ingredients, times, heat, prep and cooking steps, notes, and a link to the full page.
- Ingredients are shown for all the lots being made, unlike the dish's page (ADR 0044).
- On Cook the times are the real ones once the dish has started. It opens from a task, an In
  progress or Resting card, the Done list, and the graph.
- On the plan, the name opens this and **only the chevron opens the settings**. The eye button
  is gone, as the modal links to the page.
- On an In progress card the name opens this; the progress bar and out time below it still open
  the start time (ADR 0045).
