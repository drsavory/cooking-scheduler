# 0039. When to prep belongs to the meal

- Status: Accepted
- Date: 2026-12-13
- Amends: 0009, 0022

## Context

ADR 0022 put `prep_day` (just before cooking, morning of, day before) on both the library dish and
the meal dish. When you prep depends on how that day looks, not on the recipe, and editing it in
one meal changed the default for every later one.

## Decision

- Only a meal's dish has `prep_day`. It is gone from the library dish, its page and the new-dish
  form, and the column is dropped.
- It is set on the plan row or on the dish's page within a meal. A dish added from the library
  starts at *just before cooking*.
- Copying a meal or a meal's dish, or starting from a past version, keeps the choice made then.
