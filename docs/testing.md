# Testing

How the test database, fixtures and test runs work. The rules tests follow are T1 and T2 in [docs/architecture/README.md, Rules](architecture/README.md#rules).

## Test Database

Tests use a **separate test database** (`priv/oaks_test.sqlite`) that is:
- **Schema**: Built by running the migrations in `priv/repo/migrations`
- **Minimal seed data**: Loaded from `priv/repo/test_seeds.sql`
- **Rebuilt with**: `make test-db` (drops the file, runs `ecto.create` + `ecto.migrate`, then loads the seeds with `sqlite3`)
- **Copied per run**: `priv/oaks_test.sqlite` is a template no test run opens. Each `mix test` runs on its own copy at `_build/test/test_dbs/oaks_test-<pid>.sqlite`, taken at start and deleted at exit (`isolate_test_db/1` in `mix.exs`), so concurrent runs in one checkout, `mix test --partitions`, and `make test-db` during a run don't collide. A run started before `make test-db` keeps its old copy. Don't run two `make test-db` at once in one checkout.

**Important**: The `mix test` alias runs `ecto.migrate` (so new migrations apply automatically) but never reloads seeds. After modifying `test_seeds.sql`, run `make test-db`. Tests never read the seeded rows: each test builds its own data with the fixture modules in `test/support/fixtures/` and asserts only on rows it created (Fixtures, below), so changing the seeds needs no test change.

## Fixtures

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

## Running Tests

```bash
mix test                       # Run all tests
mix test test/path/to/test.exs # Run specific test file
mix test test/path:42          # Run specific test at line
```
