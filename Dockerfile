# Builds the production release, then copies it into a small image without Elixir or the source.
# Keep the Elixir and Erlang versions in step with .tool-versions.
ARG ELIXIR_VERSION=1.18.4
ARG OTP_VERSION=27.1.1
ARG DEBIAN_VERSION=bookworm-20260610-slim

FROM hexpm/elixir:${ELIXIR_VERSION}-erlang-${OTP_VERSION}-debian-${DEBIAN_VERSION} AS builder

RUN apt-get update \
  && apt-get install -y --no-install-recommends build-essential git ca-certificates \
  && rm -rf /var/lib/apt/lists/*

WORKDIR /app
ENV MIX_ENV=prod
RUN mix local.hex --force && mix local.rebar --force

# Dependencies first, so they are only rebuilt when they or the compile-time config change.
COPY mix.exs mix.lock ./
RUN mix deps.get --only prod
COPY config/config.exs config/prod.exs config/
RUN mix deps.compile
RUN mix assets.setup

# Compile before building assets: the JS bundle includes hooks extracted from the templates.
COPY priv priv
COPY lib lib
RUN mix compile
COPY assets assets
RUN mix assets.deploy

COPY config/runtime.exs config/
COPY rel rel
RUN mix release

FROM debian:${DEBIAN_VERSION}

# tzdata is what makes TZ=Europe/London work.
RUN apt-get update \
  && apt-get install -y --no-install-recommends libstdc++6 openssl libncurses6 ca-certificates tzdata \
  && rm -rf /var/lib/apt/lists/*

ENV LANG=C.UTF-8 PHOTO_DIR=/data/photos
WORKDIR /app

# A new named volume on /data copies this ownership, so the app can write to it.
RUN mkdir -p /data/photos && chown -R nobody:nogroup /data /app
COPY --from=builder --chown=nobody:nogroup /app/_build/prod/rel/cooking_scheduler ./

USER nobody
VOLUME /data
EXPOSE 4000
CMD ["/app/bin/server"]
