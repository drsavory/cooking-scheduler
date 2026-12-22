# 0044. Making more than one lot of a dish

- Status: Accepted
- Date: 2026-12-14
- Amends: 0005, 0009

## Context

Sometimes one lot of a recipe isn't enough: two lots of Yorkshire puddings for a big table. A
dish can only be picked once per meal, and editing its ingredients to double them would also
double the saved recipe.

## Decision

- A meal's dish has **Make**: 1 to 6 lots (`batches`, default 1). It is set on the plan row or
  on the dish's page within a meal. The library dish doesn't have it, and it never changes the
  recipe. Copying a meal or a meal's dish keeps it.
- **Ingredients stay stored for one lot.** The shopping list and the Prep screen multiply them.
  The dish's page shows them for one lot, and says so, because editing them there edits the recipe.
- **Oven space is per lot**, so two lots of a third take two thirds. If the lots need more than a
  whole oven, the plan says they won't fit in one oven together.
- **Times don't change.** The lots cook together, and how much longer the prep takes is the
  cook's call. A sized dish's weight is the weight of each one.
- A hob or appliance dish still uses one ring or appliance: a bigger pan, not a second one.
- The dish's name is followed by "×2" on the plan, prep, shopping, cook, run sheet and summary
  screens (`MealDish.title/1`).

## Consequences

- Prep and cooking steps are free text, so amounts written in them aren't multiplied.
- Changing the number of lots leaves shopping ticks alone, as changing an amount does.
- Lots cooked one after another, or split between two ovens, aren't covered.
