# 0037. Time scale on the cook graph

- Status: Accepted
- Date: 2026-12-13
- Amends: 0008, 0036

## Context

The cook graph always fitted the whole meal. Late in the day most of it was the past, and what was
left to do was squeezed into a corner.

## Decision

- A switch on the graph picks the time shown: **All** (the default), **From now** (to serving),
  **2h** or **1h**. The last three follow the clock, keeping a few minutes of the past.
- Fixed choices rather than free zoom and scrolling: one tap with messy hands, and never lost.
- Gridlines get closer as you zoom in: every hour, 30, 15 or 10 minutes.
- Dishes with nothing in the time shown are left out, with a count under the graph. An
  appliance's status line still covers all its dishes.
- The choice is kept per device in localStorage, like kitchen mode.
