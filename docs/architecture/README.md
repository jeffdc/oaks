# Architecture

The Oak Compendium's structure: what the system is made of and how its parts connect. It changes when the structure does, not with each feature. The rules the code must follow are below, under [Rules](#rules); the decisions behind the structure are in [decisions.md](decisions.md). Visual design is [DESIGN.md](../../DESIGN.md)'s, and how to work in the repo is [AGENTS.md](../../AGENTS.md)'s.

## System context

```mermaid
flowchart LR
  reader["Readers"] -->|HTTPS| site
  editor["Editors"] -->|HTTPS, password + TOTP| site
  agents["Agents"] -->|private API, scoped token| site
  apiusers["Public API users"] -.->|"off the air (410)"| site
  site["Oak Compendium<br/>Phoenix app on Fly.io"]
  site -->|observations, photos| inat["iNaturalist API"]
  site -->|store, delete, invalidate| aws["AWS: S3 and CloudFront<br/>(photos)"]
  site -->|WAL replication| backups["AWS S3<br/>(Litestream)"]
  reader -->|photos| aws
```

- **Readers** use the public site; every read page is public.
- **Editors** log in to edit, on the site and in the workbench (`/workbench`, Jeff's editor-only research tool). Every user is an editor, and there is no sign-up.
- **Agents** run outside the app and use the private API to read and to submit bulk changes. The app makes no LLM calls.
- **The public JSON API** (`/api/v1`, also on `api.oakcompendium.org`) answers 410 while it is off the air; its code stays in the tree.

## Runtime

- **One machine, one database.** One release on one Fly machine; SQLite on its volume is the system of record. The in-memory rate limiters and Oban's SQLite engine assume the single machine.
- **Boot** (`docker-entrypoint.sh`): restore the database from Litestream if the volume has none; if migrations are pending, copy the database aside on the volume and run `Oaks.Release.migrate/0`; then start the server under `litestream replicate -exec`.
- **Supervision** (`Oaks.Application`, one-for-one): telemetry, the Repo, PubSub, Oban, a Task supervisor, the rate limiter, the analytics rollup scheduler, then the endpoint.
- **Background work.** Oban, in the app's own database, runs the durable photo work: imports from iNaturalist, cleanup of removed photos' files and CDN paths, and a recovery job for unfinished work; and loading observations from iNaturalist, for the daily sync to come. Outside Oban, a GenServer rolls page views up into daily tables, and page views are inserted fire-and-forget on the Task supervisor.
- **PubSub** carries live updates: a species' photo changes to its open pages, a workbench write to the other tabs on the same page, and logout to the session's sockets.

## Code structure

A Phoenix monolith: business logic in `lib/oaks/` as contexts, the web layer in `lib/oaks_web/`. A context owns its tables, and everything else calls its public functions (S1, S2).

### Contexts

| Context | Responsibility | Owns |
|---|---|---|
| `Oaks.Accounts` | Users and their login, sessions and setup links, agent API tokens; the `Scope` that writes take | `users`, `users_tokens`, `users_recovery_codes`, `api_tokens` |
| `Oaks.Species` | Species and hybrids, their placement and parents, synonyms and common names | `species`, `names` |
| `Oaks.Sources` | Sources and each species' per-source text | `sources`, `species_sources` |
| `Oaks.Taxonomy` | Higher taxa, genus to complex: the tree and its ranks | `taxa` |
| `Oaks.Vocabulary` | What trait claims are written in: parts, properties, characters, terms and source wordings mapped to terms | `parts`, `properties`, `characters`, `terms`, `term_mappings` |
| `Oaks.Claims` | What a source says about a species, claim by claim, with parsed values and tags; Oak Compendium's claims are Jeff's conclusions | `claims`, `claim_values`, `value_tags` |
| `Oaks.Sections` | Oak Compendium's prose about a species or taxon, one section per kind, the kinds fixed in code | `sections` |
| `Oaks.Citations` | What Oak Compendium's conclusions and sections cite: a claim, material or a passage of it, or an iNat observation | `citations` |
| `Oaks.Materials` | Jeff's private material, immutable, and what each item is about or mentions | `materials`, `material_links` |
| `Oaks.Observations` | iNat observations of oaks as Jeff's evidence: the taxon each is of, the traits it shows, its look-alikes and tags, set aside or not; and loading them from iNat by import | `observations`, `observation_traits`, `observation_lookalikes`, `observation_tags` |
| `Oaks.Articles` | Articles and guides, and their tags | `articles`, `article_tags` |
| `Oaks.Images` | Species photos from iNaturalist: import, captions, order, removal and cleanup | `images`, `image_import_attempts`, `image_cleanups` |
| `Oaks.Import` | The bulk import behind the private API: dry run, then apply in one transaction | `applied_imports`, and the unused `import_metadata` |
| `Oaks.Analytics` | Anonymized page views and their daily rollups | `page_views` and the `daily_*` tables |
| `Oaks.Entries` | A species' or taxon's public entry, composed from the contexts it reads | none |
| `Oaks.Search` | Search across species, taxa and sources | none |
| `Oaks.Stats` | Counts for the About page and the API | none |
| `Oaks.Workbench` | The workbench's read models, and its writes that span contexts, each in one transaction | none |
| `Oaks.Storage.Images` | Photo storage and variants, behind an adapter: S3 and CloudFront in production, local disk in dev | none |
| `Oaks.INaturalist` | The iNaturalist API client | none |
| `Oaks.Release` | Migrations at boot, and setup links for users | none |

The other modules in `lib/oaks/` (`Repo`, `Like`, `Links`, `Markdown`, `PartialDate` and the like) are shared utilities any context may use.

### Dependencies

In outline (`mix xref graph` has the detail), the web layer depends on every context, and among the contexts:

- **Accounts** is below the contexts whose writes take a scope and refuse without an editor's.
- **Species, Sources and Taxonomy** are the core, and each depends on the others.
- **Claims** read Vocabulary and Sources; **Sections** read Sources. Neither reads species, so a hybrid's parents, which a relative value names, are passed in.
- **Citations** read Claims, Sections and Materials, never the reverse, so the workbench deletes a claim's citations before the claim.
- **Claims, Sections, Citations and Materials** hold other contexts' rows as plain ids, with no associations. Before deleting a row, the core contexts and Vocabulary ask them whether anything points at it (`Oaks.DeleteChecksTest` covers every blocking foreign key).
- **Images** use Storage and INaturalist; Species asks Images to remove a species' photos.
- **Entries, Search, Stats and Workbench** compose other contexts and own no tables. Entries, the public side, never reads Materials, the Workbench or a citation's material, so nothing private reaches a public page.
- **Import** writes other contexts' schemas through the Repo, an accepted exception to S1.

## Data

- **SQLite** through `ecto_sqlite3`, with immediate transactions, WAL and foreign keys on. Queries must be SQLite-compatible (D1).
- **Migrations are the only schema definition** (S3), and production applies them at boot. Data changes go through the app or the import endpoint, never hand-run SQL (D3).
- **Rows link by key.** A species points at its lowest taxon and a hybrid at its two parents; a taxon points at the rank above; only the genus has no parent. A foreign key restricts deleting a row others depend on, and the context checks first so it can say why; rows that belong to another, such as a species' names, cascade with it.
- **Synonyms, common names and tags are rows**, not lists in a column.
- **JSON in a TEXT column only for an opaque value of its own row** (D4): a species' and a taxon's external links (cast through `Oaks.Links`), an API token's scopes, and an image cleanup's paths and attempt ids.
- **The facts model.** One claim per source, species and character. One section per kind for each species or taxon, with an optimistic lock on its text. A citation cites from Oak Compendium's claim or section to a claim, material, a passage of material (a codepoint span with its quote) or an observation. Material's text never changes, since spans depend on it.
- **Analytics** stores no IP address: a visitor is a daily-rotating hash, and raw page views are pruned after they are rolled up.

## Web layer

- **Endpoint**: static files, request IDs and telemetry, a redirect of the site's other hostnames to oakcompendium.org, body parsers that also hash the import body, the session cookie, the analytics plug, and `ApiHost`, which keeps `api.*` hosts to the API.
- **Pipelines**: `:browser` (session, CSRF, a CSP that allows scripts only from the site (W4), the current scope), `:api` (the public API's on/off gate, JSON, open CORS, the OpenAPI spec) and `:private_api` (JSON, agent token). `/health` sits outside them all.
- **Authentication** (`OaksWeb.UserAuth`; AGENTS.md, Authentication): a password, then a TOTP or recovery code, rate limited in memory. Every request and LiveView has `@current_scope`, `nil` when logged out.
- **Authorization**: public pages and the site's few editor LiveViews share one live session, where an editor LiveView gates itself on the scope and every writing `handle_event` re-checks it (W1); the account settings pages need a recent login (sudo mode). The workbench is its own live session, with a plain layout and no analytics, open only to a logged-in user; its palette also opens over the public pages for a logged-in user (`OaksWeb.Workbench.SitePalette`, in the public session), and every choice in it goes to the workbench. Its writing events (`w:`) all pass one gate, `OaksWeb.Workbench.Writes`, which re-checks the scope, dispatches to the page's editor and broadcasts the change to the page's other tabs; the context writes check the scope again.
- **Public API** (`/api/v1`): GET only, unauthenticated, described by OpenApiSpex (W2); off the air for now.
- **Private API** (`/api/private/v1`): agent tokens with scopes, checked by `OaksWeb.Plugs.ApiToken` and kept out of the OpenAPI spec (W3). An import is two calls: a dry run returns a report and a token bound to the body's hash and plan, and the apply must send the same bytes with that token ([docs/import.md](../import.md)).

## Front end and design system

- **Rendering**: server-rendered LiveView, with one esbuild bundle (`assets/js/app.js`) for LiveView and the hooks. No npm and no external scripts, stylesheets or fonts.
- **CSS**: Tailwind v4. `assets/css/system/` is the design system, its tokens matching DESIGN.md; `assets/css/app.css` holds the remaining page CSS under a shrinking line budget (U2).
- **Component library**: the function components in `lib/oaks_web/components/`, shown at `/dev/components`. Public pages are built only from them ([docs/COMPONENTS.md](../COMPONENTS.md)); the workbench has its own plain ones.
- **Shared with gallformers**: the photo viewer comes from heartwood_ui and is themed by one adapter block (U8).

## Delivery

- **Toolchain**: one Nix flake for dev and CI (Elixir, OTP, SQLite, libvips, Tailwind, OpenTofu), loaded by direnv; the Dockerfile's images must match it (O1).
- **Checks**: `make done-checks` runs what CI requires (AGENTS.md, Before handing work over), and GitHub requires CI before a PR merges (O2, O3). The guardrails, git hooks and toolchain check come from `heartwood_guardrails`, shared with gallformers and pinned by tag; the ratchets' baselines are in `test/support/`.
- **Release**: main changes only through pull requests. A green CI run on main deploys to Fly and smoke-tests the site.
- **Infrastructure**: AWS (the Litestream and photo buckets, CloudFront, IAM) is in OpenTofu under `infra/` ([infra/README.md](../../infra/README.md)); Fly is `fly.toml` and Fly secrets; DNS is at Porkbun. Operating production is in [docs/operations.md](../operations.md).

## Observability and backups

- **Logs**: JSON lines to stdout in production, with Fly's log stream the only sink. No log line carries personal data or secrets (W6): params are filtered, setup links aren't logged, and the formatter drops the request from crash reports.
- **Metrics and alerts**: telemetry metrics are defined but not reported; `GET /health` runs `SELECT 1` for Fly's health check; nothing alerts.
- **Backups**: Litestream streams the database to S3 continuously; the volume keeps a copy from before each migration; S3 versioning keeps deleted photos, and the backup files Litestream deletes, for 30 days, beyond the reach of the server's own keys. `make download-db` restores a local copy from the replica.

## Rules

The rules the code must follow. A check fails when its rule is broken, or, for a ratchet, when the count of known violations grows past its baseline in `test/support/`. "Review" means no check holds the rule yet: reviewers and the periodic architecture review (`MIX_ENV=test mix heartwood.architecture`, with oaks' questions in `dev/guardrails/architecture.md`) hold it. IDs are stable and never reused. Coding style is the formatter's and Credo's.

The workbench (`lib/oaks_web/live/workbench/` and its own components) is exempt from U1–U6, the component library and the public design system, and `OaksWeb.Conformance` skips its files; U7, U8 and every other rule apply to it.

| ID | Rule | Check |
|---|---|---|
| S1 | A context owns its tables. No other module reads or writes them; others call its public functions. The import runner writing other contexts' schemas is the accepted exception. | review |
| S2 | The web layer reaches data only through contexts: no `Oaks.Repo` or `Ecto.Query` in `lib/oaks_web`. | review |
| S3 | The schema is defined only by migrations; there is no `structure.sql`. | review |
| D1 | SQLite only: no `ilike`, and every LIKE has an ESCAPE clause, its pattern escaped with `Oaks.Like` (Ecto's `like/2` with a constant pattern is accepted). | review |
| D2 | Queries use Ecto's query syntax, not raw SQL (the health check's `SELECT 1` is accepted). | review |
| D3 | Data changes go through the app or the import endpoint. An import is dry-run first, and the apply is refused without the dry run's token for the same body. No hand-run SQL against production. | Import protocol tests (`import_controller_test.exs`, `body_digest_test.exs`); no SQL against production: review |
| D4 | JSON in a TEXT column only for a value that belongs to its row, that the database never queries, filters or joins on, and that never points at another row; the app casts it through an embedded schema or a typed array. `image_cleanups.attempt_ids` is accepted: a cleanup outlives its attempts, so it can't hold a foreign key. | review |
| W1 | Read pages are public. Editing UI is gated by `@current_scope`, and every `handle_event` that writes re-checks it. | `editor_scope_test.exs` (the context writes that take the scope refuse without an editor's; the import's, gated by its agent token, are exempt); `workbench/writes_test.exs` (every workbench writing event, forged without an editor's scope); forged-event tests on the species page, photos and auth; other pages: review |
| W2 | The public API (`/api/v1`) is read-only and unauthenticated. | review |
| W3 | The private API needs a scoped agent token and is not in the OpenAPI spec. Material, and citations of it, reach no route outside the workbench and the private API; the one exception is the workbench's palette, which opens over the public pages for a logged-in editor only and is never in a page as served. | Token and scope tests in `private_api/`; the spec test; `material_privacy_test.exs` (every GET route, and a forged palette event on every public page, logged out) |
| W4 | No inline scripts or event handlers; scripts load only from the site. | `content_security_policy_test.exs` |
| W5 | Dev-only routes exist only with `dev_routes`. | `dev_login_controller_test.exs`, `dev_components_live_test.exs` |
| W6 | Never log secrets or personal data. | `log_filter_test.exs`, `log_formatter_test.exs`, `user_setup_controller_test.exs`, `analytics_test.exs`; `Logger` calls: review |
| W7 | Input never becomes an atom; `raw/1` only on sanitized Markdown or component markup. | Sobelow (high confidence) |
| W8 | The app makes no LLM calls; agents work through the API. | review |
| U1 | Pages use the component library and never build their own version of something it covers; a missing component is added to the library first. | `OaksWeb.Conformance` (page widths, inline styles, daisyUI classes, hand-set scientific names); the rest: review |
| U2 | Page CSS never restyles a library component, and `app.css` only shrinks. | `OaksWeb.Conformance` line budget for `app.css`; restyling: review |
| U3 | Every page sets its width with `<.page>` and its title row with `<.header>`. | `OaksWeb.Conformance` width rule; `<.page>` and `<.header>` use: review |
| U4 | Scientific names are set only through `<.sci_name>`. | `OaksWeb.Conformance` |
| U5 | Colours come from the tokens; ochre is the only saturated fill; IUCN colours appear only on Red List stamps. | review |
| U6 | Square corners; no shadows. | review |
| U7 | No `@apply`; no external scripts, stylesheets or fonts. | review |
| U8 | Code shared with gallformers lives in heartwood with no app-specific dependencies in its markup, script or styles; each app themes it through one adapter block of its own. | By construction: heartwood can't depend on either app |
| O1 | One toolchain: the Nix flake, which the Dockerfile and CI match. | heartwood's `check-toolchain` |
| O2 | Work is finished only when `make done-checks` passes, and CI requires the same checks before a PR can merge. | `make done-checks`; CI's jobs, required by the `main-no-push` ruleset |
| O3 | Main changes only through pull requests; no force pushes. | The `main-no-push` ruleset; heartwood's pre-push guard (`make hooks`) |
| O4 | Environment variables are read only in `config/runtime.exs` (`HEARTWOOD_PATH` in `mix.exs` is accepted: it picks heartwood's checkout before config loads). | review |
| T1 | Tests build their own data with fixtures and assert only on rows they made; they never read the seeds. | review |
| T2 | No `Process.sleep` in tests. | review |
