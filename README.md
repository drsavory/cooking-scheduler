# Cooking Scheduler

Plans a big meal (Christmas dinner, say) backwards from the serving time: which dish goes in
which oven or on which ring, when prep has to start, a shopping list, and a live cook screen
that keeps every device in the kitchen in step. Product decisions are recorded in `docs/adr/`.

## Running it locally

You need Elixir, Erlang and a local PostgreSQL (user and password `postgres`).

```sh
mix setup          # deps, database, seeds (a kitchen and "Christmas 2025")
mix phx.server     # http://localhost:4000
```

Photos are kept on disk under `tmp/storage` in development. To try the site password
locally, start with `SITE_PASSWORD=something mix phx.server`.

Before committing, run `mix precommit` (compile with warnings as errors, format, test).

## Deploying

The app runs at home from a Docker image, reached over Tailscale (ADR 0040). Pushing a
version tag publishes `ghcr.io/drsavory/cooking-scheduler` for x86 servers, as that version and as
`latest`. GitHub doesn't run the tests, so run `mix precommit` first. The tagged commit must be on
`main`.

### Releasing

```sh
mix precommit
git tag v1.0.0
git push origin main v1.0.0
```

### First time

You need a server with Docker and Tailscale, and a Postgres it can reach.

1. On Postgres, create a user and database, and allow the server's address in `pg_hba.conf`
   (and `listen_addresses` in `postgresql.conf`):

   ```sql
   CREATE USER cooking WITH PASSWORD 'CHANGE_ME';
   CREATE DATABASE cooking_scheduler OWNER cooking;
   ```

2. Copy `deploy/compose.yml` and `deploy/.env.example` to a folder on the server. Rename the
   second to `.env`, fill it in, and run `chmod 600 .env`.
3. If the image is private, run `docker login ghcr.io` with a GitHub token (classic) that has only
   `read:packages`.
4. To bring existing meals and photos, do *Moving data* below now, before the first start.
5. Start it: `docker compose up -d`. Check it with `docker compose logs -f`.
6. Turn on HTTPS certificates in the Tailscale admin page (DNS), then on the server run
   `sudo tailscale serve --bg 4000`. Open `https://` followed by your `PHX_HOST`.

### Updating

Once the new version's build has finished on GitHub, run this on the server:

```sh
docker compose pull && docker compose up -d
```

Database migrations run as the app starts. To go back to an earlier build, set
`IMAGE_TAG=v1.0.0` (say) in `.env` and run `docker compose up -d`; this doesn't undo migrations.

### Moving data

From the development machine, into the new, empty database:

```sh
pg_dump --no-owner --no-acl --exclude-extension='*' \
  -h localhost -U postgres cooking_scheduler_dev > cooking.sql
psql -v ON_ERROR_STOP=1 -h POSTGRES_HOST -U cooking cooking_scheduler < cooking.sql
```

Extensions are left out because the app uses none and only a superuser can create them. If the
server runs an older Postgres than 17 and rejects `transaction_timeout`, delete that line from
`cooking.sql`.

Then copy the contents of `tmp/storage` to a `photos` folder next to `compose.yml`, and on the
server:

```sh
docker compose run --rm --user root -v ./photos:/from:ro app \
  sh -c 'cp -R /from/. /data/photos/ && chown -R nobody:nogroup /data/photos'
```

### Backups

Back up both the Postgres database and the `cooking-scheduler_data` Docker volume (the photos).

### Settings

| Variable | Purpose |
|----------|---------|
| `DATABASE_URL` | Postgres, e.g. `ecto://USER:PASS@HOST/DATABASE` |
| `SECRET_KEY_BASE` | from `mix phx.gen.secret` or `openssl rand -hex 64` |
| `PHX_HOST` | the host name people open, without `https://` |
| `SITE_PASSWORD` | the one password that opens the site (ADR 0015) |
| `TZ` | the kitchen's time zone, e.g. `Europe/London`; the cook screen runs in local time |
| `PHOTO_DIR` | folder for photos; the image sets it to `/data/photos` |
| `BUCKET_NAME`, `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` | optional: a Tigris bucket for photos, used instead of `PHOTO_DIR` |

With neither a folder nor a bucket, the photo galleries are hidden.
