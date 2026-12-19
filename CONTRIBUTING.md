# Contributing to Oak Compendium

Thank you for your interest in contributing! This document covers how to get
the project running locally and the conventions for submitting changes.

## How to Contribute

### Reporting Bugs

Open an issue with:
- A clear, descriptive title
- Steps to reproduce
- Expected vs. actual behavior
- Your environment (OS, Elixir/OTP version)
- Relevant logs or error messages

### Suggesting Enhancements

Open an issue with:
- A clear description of the enhancement
- Why it would be useful
- Any implementation ideas you have

### Pull Requests

1. **Fork the repository** and create a branch from `main`
2. **Make your changes** following the rules in `docs/architecture/README.md` (Rules), building pages from the component library (`docs/COMPONENTS.md`)
3. **Run the quality gate** before pushing:
   ```bash
   mix precommit
   ```
4. **Submit a pull request** referencing any related issues

## Development Setup

Requirements:
- Elixir 1.17+ / OTP 27+
- SQLite 3
- Node.js (for asset tooling)

```bash
# Clone your fork
git clone https://github.com/yourusername/oaks.git
cd oaks

# Install deps, set up DB, build assets
mix setup

# Start the dev server at http://localhost:4444
mix phx.server
```

## Code Style

- Run `mix format` before committing
- Run `mix credo --strict` and `mix dialyzer` and address findings
- Build pages from the component library (`docs/COMPONENTS.md`) and follow the rules in `docs/architecture/README.md` (Rules)
- Keep functions small and focused
- Use the database via Ecto; remember the project uses **SQLite**, not
  PostgreSQL — see rule D1 in `docs/architecture/README.md` for what queries may use

## Testing

```bash
mix test                           # Run all tests
mix test test/path/to/test.exs     # Run a specific file
mix test test/path/to/test.exs:42  # Run a specific test
```

The test suite uses a separate `priv/oaks_test.sqlite` database built by running the migrations in `priv/repo/migrations` and then loading `priv/repo/test_seeds.sql`. Run `make test-db` to rebuild it after changing the seeds. Each `mix test` runs on its own copy of it, so concurrent runs in one checkout don't collide.

Tests don't read the seeded rows. Each test builds the species, sources, taxa and articles it needs with the fixture modules in `test/support/fixtures/` (imported per file, e.g. `import Oaks.SpeciesFixtures`) and asserts only on what it created, so the seeds can change without breaking tests. See [docs/testing.md](docs/testing.md).

## Commit Message Guidelines

- Use present tense, imperative mood ("Add feature", not "Added feature")
- Limit the first line to 72 characters
- Reference related issues in the body when relevant

## Questions?

Open an issue for any questions about contributing.
