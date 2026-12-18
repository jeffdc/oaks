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

**Dev servers: start them as background tasks and stop them with your stop tool, never with `kill` or any other way.** Run `PORT=<port> mix phx.server` (inside the Nix shell), on a port no one else is using, through your shell tool's background option, and stop it with the tool that stops background tasks (TaskStop in Claude Code), so stopping needs no approval. For a server left running, `deps/heartwood_guardrails/guardrails/bin/stop-dev-server <port>`, run from the repository's root, is the one pre-approved fallback: it stops only a BEAM (the Erlang VM a Phoenix server runs in) started from this repository. Never touch Jeff's servers on 4444 (his `make dev`) and 4460 (the integration preview); the script refuses them (`HEARTWOOD_PROTECTED_PORTS` in `dev/guardrails/config.sh`).

**Size the work before starting it** (Jeff, 2026-11-22). Small changes must not take half an hour.
- **Small** (one width, one wording, one component tweak, a few files): make it directly in the integration worktree, where Jeff's preview already runs. Check with `mix precommit` (its tests include the UI rules) and a look at 2 widths on 2 or 3 pages. No worktree setup, no separate reviewer.
- **Medium** (a component rolled out across a few pages): one agent in its own worktree. Impeccable's detector and one look across the affected pages at 2 widths; no separate finish-reviewer agent.
- **Large** (a new page, a redesign, a new visual direction): the full process, including Impeccable's decision page and finish review.
- Don't re-run the hard checks on a fast-forward merge: it is the exact commit that already passed them.
- Keep reports and tours short: what changed, what to look at, what Jeff must decide.

## Before handing work over

- **Hard checks:** `make done-checks`. It rebuilds the checkout's test database, then runs heartwood's `check-toolchain`, `mix precommit` (whose tests include the guardrails), a prod compile with warnings as errors (only it sees a warning from code that differs in prod, such as a `~p` to a `/dev` route), `mix dialyzer` and the security audits (`mix hex.audit`, `mix deps.audit`, `mix sobelow`): everything CI requires. Run it inside the Nix dev shell (direnv, or `nix develop -c make done-checks`). Don't call work finished until it passes.
- **Guardrails** (`Oaks.GuardrailsTest`, in `mix test`): the UI rules (`OaksWeb.Conformance`; docs/COMPONENTS.md), copied code (Credo's `DuplicatedCode`; `mix credo --config-name duplicates` shows each block) and retirements (`test/support/retirements.exs`: a change that replaces a module adds its entry first, as its failing test, and deletes the old module in the same change). Their baselines in `test/support/` only shrink: after a fix, `mix heartwood.baseline <ratchet>` lowers one; never write one to let something new pass. Their code is heartwood's (`heartwood_guardrails`, from `~/dev/heartwood`): a bug in it is fixed there, with oaks pointed at the checkout (`HEARTWOOD_PATH=~/dev/heartwood`), never in `deps/`.

## Docs

The docs are a few stable references, a backlog and short-lived plans.

- **Stable references:** `README.md`, `PRODUCT.md`, `DESIGN.md` with `docs/COMPONENTS.md`, `docs/architecture/` (the structure, its rules and the decisions), `docs/domain.md`, `docs/operations.md` and `docs/import.md`. A stable doc changes only when what it describes changes.
- **The backlog:** `docs/backlog.md`, the bugs and ideas no plan holds, kept current.
- **Plans:** one doc per piece of planned work, in `docs/plans/`, written with Jeff. A plan holds the scope and the decisions, not build specs, status, history or quotes, and it is deleted when the work ships.
- **History** (what was built, how, and why it changed) goes in commit messages and PR bodies.
- **Code comments** explain the why themselves and never cite a doc.

## Credentials

Credentials live in 1Password and are read at the point of use with its CLI, `op` (`op read "op://Private/<item>/<field>"`), so they stay out of output, files and shell history. `infra/README.md` names the items this project uses; machine-local ones, such as the private API's agent token, are in `AGENTS.local.md` (gitignored) at the root of the main checkout, also from a worktree: `"$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")/AGENTS.local.md"`. When `op` isn't signed in, ask Jeff to run `! op signin`.

## Project Overview

The Quercus Database is a comprehensive database and query tool for oak (Quercus) species and their hybrids. Built with Elixir/Phoenix LiveView, modeled on the `~/dev/gallformers` project.

## Project Structure

| Directory | What |
|-----------|------|
| `lib/oaks/` | Business logic contexts (species, taxonomy, sources, etc.) |
| `lib/oaks_web/` | Web layer (LiveViews, controllers, components) |
| `config/` | Phoenix configuration |
| `assets/` | JS, CSS, Tailwind |
| `priv/repo/` | Migrations, seeds |
| `test/` | Elixir tests |

## Tech Stack

- **Framework**: Phoenix 1.8+ with LiveView
- **Database**: SQLite via Ecto + ecto_sqlite3
- **HTTP Server**: Bandit
- **Styling**: Tailwind v4
- **Quality**: Credo, Dialyxir, mix format
- **Deployment**: Fly.io with Litestream (S3 replication)
- **Toolchain**: Nix flake (`flake.nix`, pinned by `flake.lock`, loaded by direnv via `.envrc`) — Elixir/OTP, SQLite, and a pinned Tailwind. CI runs in the same shell and the Dockerfile builder image must match it (heartwood's `check-toolchain`). Mirrors gallformers.

## Development Commands

```bash
mix setup                  # Install deps, setup DB, build assets
mix phx.server             # Start dev server at http://localhost:4444
make dev BRANCH=<name> PORT=<port>  # Dev server for a branch in another worktree (e.g. the integration branch)
mix format                 # Format code
mix credo --strict         # Run code quality checks
mix precommit              # Run all checks before committing
mix smoke_test <url>       # Run smoke tests against a deployment
```

**CRITICAL: Run mix inside the Nix dev shell** (direnv, or `nix develop -c <cmd>`). A Homebrew or other system Elixir is a different version than CI and production, and its formatter can disagree with CI.

**CRITICAL: Always compile with `--warnings-as-errors`**. When verifying code changes, NEVER use plain `mix compile` - always use `mix compile --warnings-as-errors` or run `mix precommit`.

## Before you commit

Run `mix precommit` (format, compile with warnings as errors, Credo, tests) and don't commit until it passes.

The pre-commit hook (`dev/githooks/`, installed by `make hooks`) then blocks a commit without a passing reuse review. A commit touching only prose (`HEARTWOOD_PROSE` in `dev/guardrails/config.sh`: `docs/`, every Markdown file, LICENSE and DATA_LICENSE) needs none, and a pull request that changes only prose skips CI's code jobs.

1. Stage files by name, then run `deps/heartwood_guardrails/guardrails/bin/review-packet`.
2. A reviewer with fresh context, not yours (a different model is better), follows the packet it prints and records its verdict with the packet's `record-review` command.
3. On block: fix, restage, review again. Never re-run the review for a different answer; disputes go to Jeff.
4. Commit once it passes.

The hook also blocks a staged `mix.lock` without heartwood's entries, as `HEARTWOOD_PATH` leaves it: unset it, run `mix deps.get`, and restage `mix.lock`.

## Testing

### Test Database

Tests use a **separate test database** (`priv/oaks_test.sqlite`) that is:
- **Schema**: Built by running the migrations in `priv/repo/migrations`
- **Minimal seed data**: Loaded from `priv/repo/test_seeds.sql`
- **Rebuilt with**: `make test-db` (drops the file, runs `ecto.create` + `ecto.migrate`, then loads the seeds with `sqlite3`)
- **Copied per run**: `priv/oaks_test.sqlite` is a template no test run opens. Each `mix test` runs on its own copy at `_build/test/test_dbs/oaks_test-<pid>.sqlite`, taken at start and deleted at exit (`isolate_test_db/1` in `mix.exs`), so concurrent runs in one checkout, `mix test --partitions`, and `make test-db` during a run don't collide. A run started before `make test-db` keeps its old copy. Don't run two `make test-db` at once in one checkout.

**Important**: The `mix test` alias runs `ecto.migrate` (so new migrations apply automatically) but never reloads seeds. After modifying `test_seeds.sql`, run `make test-db`. Tests never read the seeded rows: each test builds its own data with the fixture modules in `test/support/fixtures/` and asserts only on rows it created (Fixtures, below), so changing the seeds needs no test change.

### Fixtures

Test fixtures live in `test/support/fixtures/`, one module per context: `Oaks.AccountsFixtures`, `Oaks.AnalyticsFixtures`, `Oaks.ArticlesFixtures`, `Oaks.CitationsFixtures`, `Oaks.ClaimsFixtures`, `Oaks.MaterialsFixtures`, `Oaks.ObservationsFixtures`, `Oaks.SectionsFixtures`, `Oaks.SourcesFixtures`, `Oaks.SpeciesFixtures`, `Oaks.TaxonomyFixtures` and `Oaks.VocabularyFixtures`. `DataCase` and `ConnCase` don't import them; each test file imports the ones it uses:

```elixir
import Oaks.SourcesFixtures
import Oaks.SpeciesFixtures
```

A context write that takes a scope gets an editor's from `AccountsFixtures.editor_scope_fixture/0`, as the species, source, source-row, taxon, claims, sections, citations and observations fixtures do.

A fixture merges the attrs it's given over defaults with a unique name (`System.unique_integer([:positive])`) and inserts through the context's create function, so it runs the same changeset production does:

```elixir
defmodule Oaks.SpeciesFixtures do
  def species_fixture(attrs \\ %{}) do
    defaults = %{scientific_name: "species#{System.unique_integer([:positive])}", is_hybrid: false}
    attrs = Map.merge(defaults, Map.new(attrs))
    {:ok, species} = Oaks.Species.create_species(AccountsFixtures.editor_scope_fixture(), attrs)
    species
  end
end
```

Call fixtures in `setup` or in the test body, never in `setup_all` or a module attribute, so the rows stay inside the test's sandbox transaction. Each test file builds the small world it needs; there is no shared scenario fixture (`taxon_tree_fixture/1` builds a subgenus, section and subsection).

Tests never read the rows in `priv/repo/test_seeds.sql`. Assert only on rows the test created: check membership, compare whole-table numbers with the context's count function (`Species.count()`, `Sources.count()`) or a before/after difference, and use exact counts only within a filter value the test made unique.

### Running Tests

```bash
mix test                       # Run all tests
mix test test/path/to/test.exs # Run specific test file
mix test test/path:42          # Run specific test at line
```

## Database

- **Schema**: Defined only by Ecto migrations in `priv/repo/migrations` (single source of truth). Every schema change is a new migration; there is no `structure.sql` to keep in sync. Production applies pending migrations at startup (`Oaks.Release.migrate/0` from `docker-entrypoint.sh`).
- **Local dev**: `oaks.db` at project root, gitignored. Pull a fresh copy from Fly.io with `make download-db`.
- **Production**: Fly.io volume at `/data/oaks.db` (authoritative)

### Data Sources

| Source | Kind | Purpose |
|--------|------|---------|
| iNaturalist | `inaturalist` | Authoritative taxonomy and species list |
| Oaks of the World | `website` | Rich descriptive data (morphology, distribution, local names) |
| Oak Compendium | `oak_compendium` | Jeff's own entries (sections and conclusions) |
| Field Research | `jeff_research` | Jeff's field research |

Code never names a source by its id. The site's own sources, Oak Compendium and Field Research, are one of their kind and found by it (`Sources.get_source_by_kind/1`); any other source is data.


## SQLite Compatibility

This project uses **SQLite** (via ecto_sqlite3), not PostgreSQL. Always ensure queries are SQLite-compatible:

```elixir
# WRONG - PostgreSQL only
where: ilike(s.name, ^search_term)

# CORRECT - SQLite compatible
search_term = "%#{String.downcase(query)}%"
where: fragment("lower(?) LIKE ?", s.name, ^search_term)
```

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
