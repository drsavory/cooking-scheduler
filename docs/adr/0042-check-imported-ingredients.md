# 0042. Check imported and pasted ingredients before they're added

- Status: Accepted
- Date: 2026-12-14
- Amends: 0023

## Context

Importing a recipe added its ingredients straight away (or on save, unseen, for a new dish).
Recipe sites word things their own way, so names often needed fixing, and there was no way to
rename one afterwards. A pasted list had the same problem.

## Decision

- An import lists what it read as **drafts** (`IngredientDraft`): a tick, name, amount and unit
  each, with the recipe's own words underneath. Names suggest ingredients already in the list.
- **Pasting a list** on the dish page gives the same drafts to check. Cancelling puts the text
  back in its box.
- On the **dish page** the drafts sit above the ingredients, with *Add* and *Cancel*. Times still
  fill in straight away, and only where the dish has none.
- On the **new-dish form** they are part of the form and are added on save.
- A ticked draft with no name, an unreadable amount, or a repeat of an earlier one in a unit that
  doesn't add up, shows why and holds back the add or save. Nothing is dropped silently.
- A line that can't be read becomes a draft with its text as the name.

## Consequences

- Drafts live in the page only. Leaving before adding loses them; importing again brings them back.
- One list is checked at a time: the paste box is hidden while there are drafts.
