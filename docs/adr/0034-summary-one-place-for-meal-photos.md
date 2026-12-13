# 0034. Summary: the mosaic is the meal's gallery

- Status: Accepted
- Date: 2026-11-21
- Amends: 0033

## Context

ADR 0033 put every photo in a mosaic at the top and kept a separate *The table* gallery for
the meal's own photos below it. The same pictures showed twice, and it wasn't clear what the
difference was.

## Decision

- *The table* gallery is gone. The **Photos** section is the mosaic of every photo, with an
  **Add photos** button in its heading; photos added there are of the meal as a whole. Dish
  photos are still added on each dish's card.
- With no photos, a dashed box says where to add them. With photo storage off, the section is
  hidden, as the galleries were.
- **Deleting moves into the viewer**: a bin button with the in-app confirm, for any photo, the
  meal's or a dish's. The viewer stays open on the next photo, and closes when none are left;
  the dish's card updates too.
- **Next time** gets its own full-width card under the photos.

## Consequences

- `PhotoGallery` takes `button` to show only its add button and upload progress.
- `PhotoViewer.viewer/1` takes `deletable`, sending `viewer_delete` with the photo's id.
