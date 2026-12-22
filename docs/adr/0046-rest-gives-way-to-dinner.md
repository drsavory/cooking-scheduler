# 0046. A rest gives way before dinner does

- Status: Accepted
- Date: 2026-12-19
- Amends: 0018, 0024

## Context

Rest counted as fixed time, so a turkey due out 36 minutes late made dinner "36m behind" though
it would still rest for 1h 24m. Long rests are often planned to free the oven, not because the
meat needs them.

## Decision

- On the day, a rest shrinks to keep a dish on its serving time, down to **half the planned
  rest** (`Cooking.ready_at/3`). Only what is needed beyond that counts as running behind.
- A dish losing rest says so on its In progress card and in Resting: "Rests 1h 24m of 2h".
- The graph's resting bar ends when the dish will be served.
- A dish still on the heat after its out time keeps losing rest, then makes dinner late.
- Lateness in the summary and in a dish's history follows the same rule.
- The plan still schedules the full rest. There is no minimum rest setting on a dish.

## Consequences

- Past meals are judged by the new rule too, so some that were late now read as on time.
- This is about serving time only. It doesn't warn when a late dish is still in an oven that
  another dish needs.
