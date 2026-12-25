# Accounts from heartwood

Oak Compendium's login moves into heartwood as the `heartwood_accounts` package, so Gallformers can use it in place of Auth0, and Oak Compendium moves onto it first. For editors and agents nothing changes. Heartwood's plan (`docs/plans/accounts.md` there) holds what the package is; Gallformers' adoption is its `docs/plans/replace-auth0.md`, on `taxogall`.

## Scope

- **Into heartwood:** the logic of `Oaks.Accounts` (passwords, the second factor, `SecretBox`, session, setup and recovery tokens, API tokens), `OaksWeb.UserAuth` and `OaksWeb.LoginLimiter`, with their tests of that logic.
- **Stays here:** `Oaks.Accounts` as the context the app calls, with its `User` schema, `Scope` and `editor?`; the login, setup and settings pages and controllers; the dev login (W5); `Oaks.Release.setup_link/1`; and, as settings, the `oak_` token prefix, the API scopes (`materials:read`, `packages:submit`) and the 15-minute setup link.
- **Retirements:** each module the package replaces is retired as AGENTS.md says: its entry in `test/support/retirements.exs` first, as the failing test, and the old module deleted in the same change.
- **Docs, when it ships:** `docs/architecture/README.md` (`Oaks.Accounts`, Authentication, U8), `docs/architecture/decisions.md` (login is shared through heartwood, narrowing the 2026-11-25 decision that domain modules are copied) and `docs/operations.md` if a command changes.

## Decisions

- **No change for people or data:** the same tables, columns and token formats, the same `LOGIN_ENCRYPTION_KEY`, the same URLs and pages. Every editor's password, authenticator and recovery codes, and every agent token, keep working, and nobody needs a setup link. Heartwood's first migration reproduces these tables, so Oak Compendium doesn't run it.
- **Oak Compendium goes first.** Its login, setup, settings and API token tests stay here and pass unchanged on the package: that is what shows the move changed nothing. Gallformers adopts the package after.
- **The app's callers don't change:** LiveViews and controllers keep calling `Oaks.Accounts` and `OaksWeb.UserAuth`, which call the package.
- **The flaky limiter test** ("too many code attempts are refused", whose in-memory counts survive between runs) is fixed in heartwood as the limiter moves.
- **Passkeys** stay in the backlog; when they come, they come through heartwood.
