# Backlog

Known bugs and ideas that belong to no plan. When one is picked up it moves into a plan in [docs/plans/](plans/), or is fixed directly if it's Small (AGENTS.md, Size the work). Bugs and ideas that belong to a plan are in that plan.

## Priority

- **A JS test framework.** The workbench's hooks (the term and tag picker, inserting at the section text's cursor, the keys) have no tests, and LiveView tests don't run the browser's code, so bugs that live there reach Jeff first (a click param named `value` that LiveView's client overwrote with the element's own value). Add a JS test setup that runs in `mix precommit` and CI, and test the hooks.

## Next

The plans, in order:

1. [Taxonomy](plans/taxonomy.md): species and higher taxa as one tree linked to iNaturalist.
2. [Taxon pages](plans/taxon-pages.md): the public taxon pages from the prototypes, on real data.
3. [The ID tool](plans/id-tool.md): the trait filter, the hybrid helper and ID mode.
4. [Ranges and maps](plans/ranges-and-maps.md): range claims per place, then the map.
5. [Comparisons and the inbox](plans/comparisons-and-inbox.md): the workbench's comparisons, inbox, open questions and problems list.
6. [Search](plans/search.md): after Taxon pages.
7. [Source extraction](plans/source-extraction.md): ongoing, source by source, beside the rest.

## Bugs

- **A large import body runs production out of memory.** The import accepts bodies up to 8 MB, but on the 512 MB machine a 4 MB body (3,510 observations) was killed for memory during its dry run, at over 200 MB used, and the machine restarted. 300-observation bodies of about 300 KB used about 25 MB. Lower the limit to what the machine can hold, or make the import's dry run and report use less memory (the request logger formatting the parameters is one suspect), and say the real limit in `docs/import.md`.

- **Analytics writes have no limit.** The analytics plug (`lib/oaks_web/plugs/analytics.ex`, `lib/oaks_web/analytics/track_page_view.ex`) inserts a `page_views` row for every page view and every 404, unrouted paths included, with a path of up to 2,000 characters. Inserts aren't rate-limited, sampled or capped, so a flood writes a row per request, and raw rows stay 30 days after their day is rolled up, on the same volume as the database (which once filled: 1GB, now 3GB). The daily rollup keeps the top 50 404s in `daily_error_stats`, so a flood's junk paths can also show, escaped, on the public `/analytics` page. Rate-limit or cap the inserts, and store shorter paths.
- **Old sessions outlive renewal and logout.** `OaksWeb.UserAuth` renews a session token once it is a week old, but leaves the previous token valid until its 14 days end, and logging out deletes only the current token, so a copied cookie keeps working. Delete the old token on renewal, and add a way to log out every session.
- **Rendered Markdown keeps `class`.** `Oaks.Markdown` removes `style` from MDEx's default sanitizer allowlist but keeps `class` on `span`, `div`, `pre` and `code`, so stored content can pull in any site or Tailwind class, colours included.
- **A login rate-limit test fails on repeated runs.** In `test/oaks_web/controllers/user_session_controller_test.exs`, "too many code attempts are refused" uses the fixed IP 192.0.2.77, whose in-memory `LoginLimiter` counts survive across passes of `mix test --repeat-until-failure` in one VM, so a later pass's password step is refused (302 instead of 200).
- **Sandbox noise in the test log.** Test runs log `Exqlite.Connection disconnected: client exited` in about 6 of 9 runs and `cannot find ownership process` in about 1 of 30, because LiveViews and Tasks outlive the sandbox owner (`test/support/data_case.ex`). Done when repeated `mix test` runs show neither message.
- **Tests copy the login helper.** Seven test files each define `defp authenticated_conn`, duplicating ConnCase's `register_and_log_in_user`.

## Ideas

- **Upgrade heartwood to v0.2.5:** move `@heartwood_tag` in `mix.exs` and the `actions/changes` pins in `.github/workflows/ci.yml` and `security.yml` to `v0.2.5`; nothing else changes. It makes the reuse review's packet shorter to read: deleted files by their header only, no lockfile diffs, and a long diff in parts read in one batch ([changelog](https://github.com/jeffdc/heartwood/blob/main/guardrails/CHANGELOG.md)).
- **Observations: tags that need structure, and what goes public.** Observations' tags are free words for now; one that turns out to need structure of its own (exemplar, look-alike evidence) is promoted later. Observations show only in the workbench; which of their data becomes public, and where, is undecided.
- **Passkeys for editor login.** WebAuthn passkeys (for example the `wax_` library) alongside password and TOTP: phishing-resistant and quicker on a phone. Discussed and deferred when the login was built.
- **Oak disease tolerance by species.** From someone who consults on oaks: which species struggle with which diseases. Red oaks in their area struggle with bacterial leaf scorch, but willow oak is much more tolerant, like the white oaks; *Q. lyrata* is reportedly highly tolerant of oak wilt. There is a good deal of misinformation about oak diseases, which often leads people to avoid planting oaks.
- **The USDA Oak Field Guide as a data source.** Find it (likely plants.usda.gov or fs.usda.gov), assess its species coverage, morphology and range data, decide whether it complements or duplicates Oaks of the World, and judge whether it can be scraped. `scrapers/usda_symbols.py` (USDA PLANTS symbols) already exists but points at a database that was deleted.
- **Finish the Oak Notes iOS app.** A SwiftUI app (iOS 17+) for dictating a species' notes field by field while reading a book, using the Speech framework; dictation and editing work. Left: Markdown export to iCloud in Bear's format, polish and TestFlight, fewer taps to start dictation, removing list timestamps, organizing by taxonomy. Out of scope: lookup, photos, OCR, syncing back.
- **The rule triage.** Go through each rule in [the architecture doc](architecture/README.md#rules) whose check is "review" and decide: an automated check (a conformance rule, Boundary for context dependencies, a test that walks the router, a CI change such as `deps.unlock --check-unused`), the architecture reviewer, or retire it. About eight need judgement: S1's and D2's exceptions, new JSON columns, writes that skip the scope check, logs that may carry personal data, page-local versions of library components, shared components staying app-free, tests reading the seeds.
