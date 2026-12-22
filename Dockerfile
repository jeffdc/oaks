# Oaks - Phoenix Dockerfile
# Multi-stage build for Phoenix release with Litestream

# Stage 1: Build Elixir release
# Keep Elixir/OTP identical to CI and the dev toolchain (flake.nix; checked by
# heartwood's check-toolchain), and the Alpine version identical to the runtime
# stage below: the release links against that Alpine's OpenSSL and musl.
# Both base images are pinned by digest as well as tag, since a registry can
# put a different image behind a tag; changing a version means looking up the
# new tag's digest too.
FROM hexpm/elixir:1.19.6-erlang-28.5.0.8-alpine-3.24.3@sha256:3be21bc9786d36463b830789273e6255f01ffc098ca528a8251f618326c3c4c2 AS builder

# Install build dependencies
# vix (the image library's libvips binding) is compiled against Alpine's
# libvips instead of downloading precompiled binaries from GitHub: OTP >=
# 28.5.0.6 httpc rejects GitHub's release redirects (headers > 10240 bytes).
# Needs vips-dev + pkgconf here and vips at runtime (flake.nix does the same).
RUN apk add --no-cache build-base git pkgconf vips-dev
ENV VIX_COMPILATION_MODE=PLATFORM_PROVIDED_LIBVIPS

WORKDIR /app

# Install hex + rebar
RUN mix local.hex --force && \
    mix local.rebar --force

# Set build ENV
ENV MIX_ENV=prod

# Install mix dependencies
COPY mix.exs mix.lock ./
RUN mix deps.get --only $MIX_ENV
RUN mkdir config

# Copy compile-time config files
COPY config/config.exs config/${MIX_ENV}.exs config/
RUN mix deps.compile

# A pinned, checksummed Tailwind binary, handed to the tailwind package with
# MIX_TAILWIND_PATH (read by `config :tailwind, path:` in config/config.exs),
# as flake.nix does for dev and CI. `mix tailwind` then always runs this file
# and never makes its own unverified download, whatever the package's default
# path naming. It is the linux-x64-musl build (Fly), so a build on another
# platform (arm64) fails at `mix tailwind` rather than fetching a different,
# unchecked binary. Keep the
# version, in the URL and in the path, in sync with `config :tailwind` in
# config/config.exs (heartwood's check-toolchain checks both). It comes before
# the application code so a code change doesn't download it again.
ENV MIX_TAILWIND_PATH=/usr/local/bin/tailwindcss-4.3.5
ADD https://github.com/tailwindlabs/tailwindcss/releases/download/v4.3.5/tailwindcss-linux-x64-musl ${MIX_TAILWIND_PATH}
RUN echo "bb050edd13f15006d872a9bb1772b908618a8df6806d30bf095cba26a09e640b  ${MIX_TAILWIND_PATH}" | sha256sum -c - && \
    chmod +x "${MIX_TAILWIND_PATH}"

# Copy application code
COPY lib lib
COPY priv priv
COPY assets assets

# Copy release overlays (server, migrate scripts)
COPY rel rel

# Copy runtime config
COPY config/runtime.exs config/

# Compile first (needed for colocated hooks)
RUN mix compile

# Build assets (esbuild is installed via mix from npm; tailwind is placed above)
RUN mix assets.deploy

# Build the release
RUN mix release

# Stage 2: Runtime
FROM alpine:3.24.3@sha256:be2656061b536c1883c4034790e21d0a09c5aaaf51968b89368a3c0371ea2c9a AS runtime

# Runtime dependencies (vips: resizing species photos into their variants)
RUN apk add --no-cache libstdc++ openssl ncurses-libs sqlite su-exec vips

# Install Litestream for continuous SQLite replication, verifying the
# download against the release's published SHA-256 digests.
# TARGETARCH is set by BuildKit from the build platform; it must not have a
# default here or it would override that. Fall back to amd64 (Fly) if unset.
ARG LITESTREAM_VERSION=v0.3.14
ARG TARGETARCH
RUN arch="${TARGETARCH:-amd64}" && \
    case "$arch" in \
      amd64) sha=880ccafc9514650c4a2a0cc78eb1e61aaad95dd3e86e877c8694f955c9095436 ;; \
      arm64) sha=4d375a66653e4a9b27a5b38ce9cb73681c39893ba0485f81ab860d4cd427e642 ;; \
      *) echo "Unsupported architecture: $arch" && exit 1 ;; \
    esac && \
    wget -qO /tmp/litestream.tar.gz \
      "https://github.com/benbjohnson/litestream/releases/download/${LITESTREAM_VERSION}/litestream-${LITESTREAM_VERSION}-linux-${arch}.tar.gz" && \
    echo "$sha  /tmp/litestream.tar.gz" | sha256sum -c - && \
    tar -C /usr/local/bin -xzf /tmp/litestream.tar.gz && \
    rm /tmp/litestream.tar.gz

WORKDIR /app

# Create non-root user
RUN addgroup -g 1000 oaks && \
    adduser -u 1000 -G oaks -s /bin/sh -D oaks

# Copy release from builder
COPY --from=builder --chown=oaks:oaks /app/_build/prod/rel/oaks ./
COPY --chown=oaks:oaks litestream.yml /etc/litestream.yml

# Create data directory
RUN mkdir -p /data && chown oaks:oaks /data

# Copy entrypoint script (runs as root to fix permissions, then drops to oaks)
COPY --chmod=755 docker-entrypoint.sh /app/docker-entrypoint.sh

ENV HOME=/app
ENV DATABASE_PATH=/data/oaks.db

EXPOSE 4000

# Run entrypoint as root - it fixes permissions then drops to oaks user
CMD ["/app/docker-entrypoint.sh"]
