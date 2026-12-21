# AI Agent Instructions

The instructions for every agent working in this project. The component library is in [docs/COMPONENTS.md](docs/COMPONENTS.md), and the rules the code must follow are in [docs/architecture/README.md, Rules](docs/architecture/README.md#rules); every agent follows them.

## Work Quality Standards

**CRITICAL**: These standards override any instinct to "move fast" or "show quick progress."

### Investigation Before Action

When fixing bugs, issues, or implementing changes:

1. **STOP** - Do not edit any files yet
2. **Investigate fully** - Find ALL related files, not just the obvious one
3. **Present findings** - Show me what you found and your proposed approach
4. **Wait for approval** - Only proceed after I confirm the approach

### Questions Over Assumptions

If you're unsure about scope, ASK. Examples:
- "I found 3 places this bug could originate - should I investigate all of them?"
- "This fix touches the database - should I also check the related API endpoints?"

## Working rules

**UI work uses the shared component library, always.** Before touching any page, read [docs/COMPONENTS.md](docs/COMPONENTS.md): it says which component to use for each need. Never build a page-local version of a name, width, title row, button, dialog, stamp or anything else the library covers. If the component you need is missing or doesn't fit, stop: add it to the library as its own change for Jeff's review in `/dev/components`, or ask Jeff. An agent that briefs other agents on UI work names the components they must use.

**The workbench is the exception** (Jeff, 2026-12-02: his own tooling is function over form). The workbench, `lib/oaks_web/live/workbench/` with its own few components there, is exempt from the component library and the public design system: its look is its own, set in `OaksWeb.Workbench.Style` (fields, buttons, slips, grounds; square corners, colour for the frame and where you are), which its pages use instead of page-local classes, and `OaksWeb.Conformance` skips its files. Everything else applies to it as to any code: contexts own their tables, the architecture rules, tests, the reuse review and `make done-checks`.

**Dev servers: start them as background tasks and stop them with your stop tool, never with `kill` or any other way.** Run `PORT=<port> mix phx.server` (inside the Nix shell), on a port no one else is using, through your shell tool's background option, and stop it with the tool that stops background tasks (TaskStop in Claude Code), so stopping needs no approval. For a server left running, `deps/heartwood_guardrails/guardrails/bin/stop-dev-server <port>`, run from the repository's root, is the one pre-approved fallback: it stops only a BEAM (the Erlang VM a Phoenix server runs in) started from this repository. `make dev BRANCH=<name> PORT=<port>` runs one for a branch in another worktree. Never touch Jeff's servers on 4444 (his `make dev`) and 4460 (the integration preview); the script refuses them (`HEARTWOOD_PROTECTED_PORTS` in `dev/guardrails/config.sh`).

**Size the work before starting it** (Jeff, 2026-11-22). Small changes must not take half an hour.
- **Small** (one width, one wording, one component tweak, a few files): make it directly in the integration worktree, where Jeff's preview already runs. Check with `mix precommit` (its tests include the UI rules) and a look at 2 widths on 2 or 3 pages. No worktree setup, no separate reviewer.
- **Medium** (a component rolled out across a few pages): one agent in its own worktree. Impeccable's detector and one look across the affected pages at 2 widths; no separate finish-reviewer agent.
- **Large** (a new page, a redesign, a new visual direction): the full process, including Impeccable's decision page and finish review.
- Don't re-run the hard checks on a fast-forward merge: it is the exact commit that already passed them.
- Keep reports and tours short: what changed, what to look at, what Jeff must decide.

## Before handing work over

- **Hard checks:** `make done-checks`. It rebuilds the checkout's test database, then runs heartwood's `check-toolchain`, `mix precommit` (whose tests include the guardrails), a prod compile with warnings as errors (only it sees a warning from code that differs in prod, such as a `~p` to a `/dev` route), `mix dialyzer` and the security audits (`mix hex.audit`, `mix deps.audit`, `mix sobelow`): everything CI requires. Run it inside the Nix dev shell (direnv, or `nix develop -c make done-checks`). Don't call work finished until it passes.
- **Guardrails** (`Oaks.GuardrailsTest`, in `mix test`): the UI rules (`OaksWeb.Conformance`; docs/COMPONENTS.md), copied code (Credo's `DuplicatedCode`; `mix credo --config-name duplicates` shows each block) and retirements (`test/support/retirements.exs`: a change that replaces a module adds its entry first, as its failing test, and deletes the old module in the same change). Their baselines in `test/support/` only shrink: after a fix, `mix heartwood.baseline <ratchet>` lowers one; never write one to let something new pass. Their code is heartwood's (`heartwood_guardrails`, from `~/dev/heartwood`): a bug in it is fixed there, with oaks pointed at the checkout (`HEARTWOOD_PATH=~/dev/heartwood`), never in `deps/`.
- **Run mix inside the Nix dev shell** (direnv, or `nix develop -c <cmd>`): a Homebrew or other system Elixir is a different version than CI and production, and its formatter can disagree with CI. **Always compile with `--warnings-as-errors`**: never plain `mix compile`; use `mix compile --warnings-as-errors` or `mix precommit`.

## Docs

The docs are a few stable references, a backlog and short-lived plans.

- **Stable references:** `README.md`, `PRODUCT.md`, `DESIGN.md` with `docs/COMPONENTS.md`, `docs/architecture/` (the structure, its rules and the decisions), `docs/domain.md`, `docs/testing.md`, `docs/operations.md` and `docs/import.md`. A stable doc changes only when what it describes changes.
- **The backlog:** `docs/backlog.md`, the bugs and ideas no plan holds, kept current.
- **Plans:** one doc per piece of planned work, in `docs/plans/`, written with Jeff. A plan holds the scope and the decisions, not build specs, status, history or quotes, and it is deleted when the work ships.
- **History** (what was built, how, and why it changed) goes in commit messages and PR bodies.
- **Code comments** explain the why themselves and never cite a doc.

## Credentials

Credentials live in 1Password and are read at the point of use with its CLI, `op` (`op read "op://Private/<item>/<field>"`), so they stay out of output, files and shell history. `infra/README.md` names the items this project uses; machine-local ones, such as the private API's agent token, are in `AGENTS.local.md` (gitignored) at the root of the main checkout, also from a worktree: `"$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")/AGENTS.local.md"`. When `op` isn't signed in, ask Jeff to run `! op signin`.

## Project Overview

The Quercus Database is a comprehensive database and query tool for oak (Quercus) species and their hybrids. Built with Elixir/Phoenix LiveView, modeled on the `~/dev/gallformers` project. It runs on SQLite (queries follow rule D1), Tailwind v4 and Bandit, on Fly.io with Litestream; the toolchain is the Nix flake.

## Code map

**Contexts** in `lib/oaks/` (`<context>.ex`, with its schemas and helpers in `<context>/`) and the tables each owns; what each is for is in [docs/architecture/README.md, Contexts](docs/architecture/README.md#contexts):

- `Accounts`: `users`, `users_tokens`, `users_recovery_codes`, `api_tokens`; `Accounts.Scope` is what writes take
- `Species`: `species`, `names` · `Sources`: `sources`, `species_sources` · `Taxonomy`: `taxa`
- `Vocabulary`: `parts`, `properties`, `characters`, `terms`, `term_mappings`
- `Claims`: `claims`, `claim_values`, `value_tags` · `Sections`: `sections` · `Citations`: `citations`
- `Materials`: `materials`, `material_links` · `Observations`: `observations`, `observation_traits`, `observation_lookalikes`, `observation_tags`
- `Articles`: `articles`, `article_tags` · `Images`: `images`, `image_import_attempts`, `image_cleanups` (files through `Storage.Images`, `lib/oaks/storage/`)
- `Import`: `applied_imports`, `import_metadata` (`import/runner.ex`, `import/tables.ex`) · `Analytics`: `page_views`, `daily_*`
- No tables: `Entries` (a public species or taxon entry), `Search`, `Stats`, `Workbench` (`lib/oaks/workbench/`: read models and cross-context writes), `INaturalist` (API client), `Release`

**Web** in `lib/oaks_web/`, routes in `router.ex`:

- Public LiveViews, `live/<name>_live.ex`: `/` Home, `/species` SpeciesList, `/species/:name` SpeciesDetail (photos in `live/species_photos/`), `/species/:name/compare` SpeciesCompare, `/taxonomy/*path` Taxonomy, `/articles` Articles, `/articles/new` and `/articles/:slug/edit` ArticleForm, `/articles/:slug` Article, `/sources` Sources, `/sources/:id` SourceDetail, `/search`, `/settings`, `/about`, `/help/markdown` HelpMarkdown, `/analytics`, `/privacy`; `/dev/components` DevComponents (the library's gallery)
- Workbench, `/workbench`, in `live/workbench/`: `/` IndexLive, `/taxa/*path` TaxonLive, `/sources` SourcesLive, `/:species` SpeciesLive; editors `*_editor.ex`, the write gate `writes.ex`, the look `style.ex`, its components `components.ex`, the palette `palette.ex` and `site_palette.ex`
- Controllers: login, setup and settings `controllers/user_*`; public API `controllers/api/` (`/api/v1`); private API `controllers/private_api/` (`/api/private/v1`: token, import); plugs in `plugs/`; auth in `user_auth.ex`
- Components in `components/`: `core_components.ex`, `design_components.ex`, `form_components.ex`, `auth_components.ex`, `layouts.ex` with `layouts/`. CSS: `assets/css/system/` is the design system, `assets/css/app.css` the page CSS under a line budget

**Data**: migrations in `priv/repo/migrations/`, test seeds in `priv/repo/test_seeds.sql`, the dev database `oaks.db`.

**Tests**: fixtures `test/support/fixtures/<context>_fixtures.ex`; `DataCase` and `ConnCase` in `test/support/`; the guardrails `test/oaks/guardrails_test.exs`, with `OaksWeb.Conformance` (`test/support/conformance.ex`), the baselines `test/support/*_baseline.json` and `test/support/retirements.exs`.

For definitions, references and callers, use your language-server tool (Expert) rather than grep.

## Before you commit

Run `mix precommit` (format, compile with warnings as errors, Credo, tests) and don't commit until it passes.

The pre-commit hook (`dev/githooks/`, installed by `make hooks`) then blocks a commit without a passing reuse review. A commit touching only prose (`HEARTWOOD_PROSE` in `dev/guardrails/config.sh`: `docs/`, every Markdown file, LICENSE and DATA_LICENSE) needs none, and a pull request that changes only prose skips CI's code jobs.

1. Stage files by name, then run `deps/heartwood_guardrails/guardrails/bin/review-packet`.
2. A reviewer with fresh context, not yours (a different model is better), follows the packet it prints and records its verdict with the packet's `record-review` command.
3. On block: fix, restage, review again. Never re-run the review for a different answer; disputes go to Jeff.
4. Commit once it passes.

The hook also blocks a staged `mix.lock` without heartwood's entries, as `HEARTWOOD_PATH` leaves it: unset it, run `mix deps.get`, and restage `mix.lock`.

## Testing

Writing or running tests: read [docs/testing.md](docs/testing.md) first.

## Sources

Code never names a source by its id. The site's own sources, Oak Compendium and Field Research, are one of their kind and found by it (`Sources.get_source_by_kind/1`); any other source is data. What sources are is in [docs/domain.md](docs/domain.md).

## Authentication

- Editors log in at `/users/log-in` with a password and a TOTP code; there is no sign-up (`Oaks.Release.setup_link/1` makes a user and prints a one-time setup link). Locally, "Log in as dev user" logs in with neither.
- Reads are public. Every request and LiveView has `@current_scope` (`nil` when logged out): gate editing UI on it, and re-check `socket.assigns[:current_scope]` in every `handle_event` that writes.
- Agents use the private API (`/api/private/v1`) with a scoped agent token (AGENTS.local.md says where it is). Bulk data changes go through its import endpoint, dry run first ([docs/import.md](docs/import.md)).

## Git Workflow

**Branches and pull requests:** main changes only through pull requests. Push work branches and open pull requests without asking, and tell Jeff each time (the branch, or the PR's link); Jeff merges on GitHub. Don't merge into local main.

**Push guard:** `make hooks` (also run by `make setup`) installs `dev/githooks/pre-push`, heartwood's push guard, which blocks force pushes and pushes to main or master from anyone. Jeff can push main for a one-off with `OAKS_PUSH_MAIN=1 git push ...`; agents never set it.

**Commit messages:** Present tense, imperative mood.

**CRITICAL: Never amend commits.** Always create new commits.

## Operations

Production runs on Fly.io (app `oaks`, region `iad`); a push to main deploys it after CI. How to deploy, reach the machine and work on its database file is in [docs/operations.md](docs/operations.md): read it before any operation on production.
