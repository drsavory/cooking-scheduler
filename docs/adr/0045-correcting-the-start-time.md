# 0045. Correcting when a dish started

- Status: Accepted
- Date: 2026-12-19
- Amends: 0011

## Context

Tapping "Started" records the time of the tap. In a busy kitchen the dish often went in some
minutes before, which makes its out time, and dinner, look later than they really are.

## Decision

- Tapping the timing part of an In progress card opens a small modal with the start time.
  Saving replaces the recorded start, and the out time, progress, graph and dinner projection
  all follow. It isn't a field on the card, because it is rarely needed, and then only once.
- "Started" stays a single tap that records now. The time is corrected afterwards, not asked for.
- A time later than now, or an empty one, is refused with a message in the modal.

## Consequences

- Only a dish still cooking can be corrected. Once it's out, undo "Take out" first.
- Times are within the day, so a start before midnight can't be entered after midnight.
