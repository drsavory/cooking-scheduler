# 0038. Prep and cooking steps

- Status: Accepted
- Date: 2026-12-13
- Amends: 0003, 0004, 0009, 0019

## Context

A dish had times and one notes box, so what to actually do for prep and what to do while cooking
were mixed together or missing. A full step-by-step recipe is more than is wanted: the recipe link
has that.

## Decision

- A dish has two optional text boxes: **Prep steps** and **Cooking steps** (`prep_steps`,
  `cook_steps`), a short line for each thing to do. Plain text, not a list of records: no timings,
  ticks or ordering controls. Notes stay for everything else.
- They are written on the dish page and the new-dish form, not on the plan row (ADR 0017).
- Each shows where it is needed: prep steps on the Prep screen and on Cook's prep task; cooking
  steps on Cook's put-in task and In progress card; both on the run sheet. On Cook, tasks that
  aren't due yet show only the first two lines.
- A dish with prep steps but no prep time still gets a tick on the Prep screen. It gets no task on
  Cook, which needs a time.
- Meals keep their own copy (ADR 0009), and like ingredients, changing the steps on a library dish
  also changes them in meals that haven't been started.
- A meal's blank steps never erase the library dish's, and copying an older meal or starting from
  a past version fills blank steps from the library. Dishes cooked before this have none.

## Consequences

- To remove steps from a recipe for good, clear them on the library dish.
- Importing a recipe link doesn't bring in its method, which is usually long.
