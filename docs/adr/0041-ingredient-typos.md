# 0041. Catching ingredient typos and duplicates

- Status: Accepted
- Date: 2026-12-14
- Amends: 0003

## Context

Ingredients are one shared list, but names only matched if they were identical apart from case.
"Carot", "carrot" and "carrots" became three ingredients, with three rows on the shopping list.
Autocomplete helps when typing, but not with a pasted list or an imported recipe.

## Decision

- **Plurals, hyphens and spacing match by themselves** (`IngredientName.key/1`): adding "carrots"
  uses an existing "Carrot". The name already in the list is kept.
- **Likely typos are asked about, never assumed**, since some real ingredients are a letter apart.
  The ingredient is added as typed, and its row asks "Is this the same as carrot?" with three
  answers: use the older name, use the newer name, or they're different.
- The question shows on the **dish page and the shopping list**, so it covers typing, pasting,
  importing, and duplicates from before this change. Only the newer of a pair asks.
- "They're different" is remembered on the ingredient (`kept_apart`).
- Using one name **merges the two everywhere**, finished meals included. A dish that had both gets
  the total. A meal's merged row is bought only if both were.
- If a dish has both in amounts that don't add up (2 items and 200 g), nothing changes and the
  message names the dish.
- An ingredient on two lines of one pasted or imported list is totalled, where the second line
  used to replace the first.

## Consequences

- Words of four letters or fewer must match exactly, and a typo in the first letter is missed.
- Merging can't be undone.
- Matching runs in Elixir over the whole list, which is fine at a household's scale.
