# Operations

Running the production app on Fly.io.

## Fly.io

- **App**: `oaks` (Phoenix app)
- **Region**: Always use `iad` (Ashburn, Virginia)
- **Configuration**: `fly.toml` in project root
- **Domains**: `oakcompendium.org`, `oakcompendium.com`, and `www.`/`api.` subdomains
- **CI/CD**: Push to `main` triggers CI, successful CI triggers deploy + smoke tests
- See gallformers CLAUDE.md for Fly.io operational rules (same patterns apply)

## The "sleep infinity" pattern for database operations

This is the correct way to perform file operations on a Fly.io machine's volume:

1. Stop machine (if running)
2. Update machine command: `fly machine update <id> --command "sleep infinity" --app oaks`
3. Start machine (now runs `sleep infinity` instead of app — releases DB lock)
4. Perform file operations (backup, upload, verify)
5. Clear command override: `fly machine update <id> --command "" --app oaks`
6. Restart machine (reverts to Dockerfile CMD with fly.toml config)

**Why this works:**
- Machine starts successfully (`sleep infinity` never fails)
- App is not running, so DB lock is released
- Machine keeps all its configuration (memory, health checks, etc.)
- Clearing command override reverts to original Dockerfile CMD
- No machine destruction/recreation needed

**Important:** When updating to `sleep infinity`, the flyctl CLI will appear to hang waiting for a health check that will never pass (the app isn't running, so nothing serves HTTP). This is expected — the machine IS running, flyctl is just waiting. Check `fly machine status <id>` to confirm state is `started`, then kill the stuck flyctl process and proceed with file operations.

## Users and secrets

- A new editor, or one who lost their authenticator: `Oaks.Release.setup_link/1` (its doc has the `fly ssh` command) prints a one-time setup link. Completing it revokes that user's agent tokens.
- `LOGIN_ENCRYPTION_KEY` (32 bytes, base64; `config/runtime.exs`) encrypts the TOTP secrets. Changing it makes every enrolled authenticator unusable until a setup link is used.

## A copy of the production database

`make download-db` restores production from the Litestream replica in S3 into the checkout's `oaks.db`, replacing it. It needs an AWS session (`aws login`) and never touches the Fly machine.
