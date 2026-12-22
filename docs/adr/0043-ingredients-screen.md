# 0043. A screen for ingredients

- Status: Accepted
- Date: 2026-12-14
- Amends: 0001, 0041

## Context

Ingredients could only be reached through a dish or a shopping list. There was no way to rename
or delete one, or to merge two that the typo check (ADR 0041) doesn't spot, such as "spring
onion" and "scallion".

## Decision

- `/ingredients` lists every ingredient, A to Z, with its aisle and the dishes that use it. It's
  linked from the header, the foot of the home page (the header link is hidden on phones) and
  spotlight search. Home stays the hub.
- It can be narrowed by name, to **possible duplicates** (with ADR 0041's question on each row),
  or to ingredients **not used** by any dish.
- **Edit** opens in the row: name, aisle, always in the cupboard, and delete. A new name that
  counts as another ingredient's (same but for case or plural) is refused.
- **Merge** is by ticking two or more rows, of any names, then choosing the name to keep. The one
  used by most dishes is suggested. It follows ADR 0041's rules, all or nothing.
- **Delete** takes the ingredient out of every dish and meal, past ones included, and the
  confirmation names those dishes.

## Consequences

- Merging and deleting can't be undone, so both ask first.
- Changing an ingredient's name or aisle no longer recalculates "all ingredients in" on meals;
  only the staple flag does, since nothing else affects it.
