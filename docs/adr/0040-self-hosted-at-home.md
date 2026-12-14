# 0040. Self-hosted at home

- Status: Accepted
- Date: 2026-12-14
- Amends: 0013

## Context

The app is only used by one household, which already has a Proxmox server running Postgres.
The cook screen's wake lock and notifications, and copying the shopping list, need HTTPS.

## Decision

- Pushing a version tag (`v1.0.0`) publishes a Docker image to GitHub Container Registry, if the
  commit is on `main`. Tests run locally with `mix precommit`, not on GitHub. The server only pulls the image; it never holds the source.
- **Tailscale** provides HTTPS and access: `tailscale serve` on the server passes traffic to the
  app, which listens only on the server itself. Nothing is open to the internet. The site
  password (ADR 0015) stays.
- The app migrates its database each time it starts, as only one copy runs.
- **Photos are kept on disk** with `Storage.Local` when `PHOTO_DIR` is set, which the image does
  (`/data/photos`, a Docker volume). `BUCKET_NAME` still selects Tigris, and wins over it.
- Updates are run by hand, so the app can't restart in the middle of cooking.

## Consequences

- Every device that uses the app needs Tailscale.
- Backups must cover both the Postgres database and the photo volume.
- Going back to an earlier image doesn't undo its database migrations.
