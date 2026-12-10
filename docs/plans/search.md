# Search

Search covers names, Oak Compendium's sections and the traits, and stays fast as content grows. Still being shaped: it comes after [Taxon pages](taxon-pages.md), since what it searches is that plan's model, and its steps are written when Jeff agrees the shape.

## Today

Unified search (`lib/oaks/search.ex`) searches species (scientific name, author, synonyms, local names), taxa (name) and sources (name, author). It doesn't search range text, the morphological descriptions, notes or sections. LIKE on text fields is slow at scale, and there is no text-search index. Its LIKE fragments use `ESCAPE '\\'` with `sanitize_like` escaping `%`, `_` and backslash; keep that, since SQLite has no default escape character.

## Bugs and ideas

- Search no longer works: an earlier change broke its index with SQLite changes (it used to work). It waits until shaping; first confirm it still reproduces.
- Say why a result matched when it was found by a common name.

## Open

- Coverage: names, sections and traits, through SQLite FTS5 (https://sqlite.org/fts5.html).
- Whether relevance ranking is needed, or grouping results by kind is enough. Leaning: results stay grouped by kind, with ranking inside a group only if FTS5's bm25 is enough.
- Debounce and throttle tuning in the LiveView.
