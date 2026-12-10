# Architecture decisions

Jeff's decisions that shape the system's architecture and design, newest first. Each entry says what was decided, why, and what it changes: the parts of [README.md](README.md) it shapes and the [rules](rules.md) it adds or changes. A decision is never edited after the fact; a later decision supersedes it and says so, and the old entry gains a "Superseded by" line.

Entries before 2026-11-26 were recorded when this log began, from the code, its history and the plan docs; their dates are when the decision landed.

Template:

```
## YYYY-MM-DD: <the decision, as a sentence>

- **Why:** …
- **Changes:** … (README sections, rules added or changed)
- **Source:** commit, PR or plan doc
```

## 2026-12-10: Sections have fixed kinds, each mapped to trait categories; tags go

- **Why:** a section was open-ended (its label its first tag, free text), so nothing tied it to the traits it describes, and writing one showed every trait the species has. A fixed list of kinds, each naming the traits it covers, puts the right traits at hand and gives the site and the book one stable way to choose sections.
- **Changes:** a fixed list of section kinds in code (`Oaks.Sections.Kinds`): for a species, Geographic range, Growth habit, Leaves, Flowers, Fruits (acorns), Bark, Twigs and branches, Buds, Hardiness and habitat, Phenology and Notes; for a higher taxon, only Overview. Each kind names its traits as root parts of the vocabulary and single plant characters (Notes has every trait); a new kind, or a change to a kind's traits, is a code change and a deploy. A species or taxon has at most one section of each kind, shown in the list's order. `sections.kind` replaces the section's tags (`section_tags` and `Oaks.Sections.SectionTag` are dropped) and its `position` (the up and down arrows go); a migration sets each kind from the section's one tag, `miscellaneous` becoming `notes`. The kind never changes once a section is made. The import takes `kind` on `sections` and has no `section_tags`. The public pages label sections by their kinds; the source comparison and the API keep the old fields' labels, which describe the sources' text fields.
- **Supersedes in part:** 2026-12-01's and 2026-12-02's "prose is any number of tagged sections; the tags start loose and tighten" ([species model](../facts-expansion/species-model.md)).
- **Source:** Jeff, 2026-12-10, from his preview of `workbench-2`; [Section kinds](../facts-expansion/section-kinds-plan.md), step 1.

## 2026-12-02: Workbench v1 comes first, built on today's tables, outside the public design system

- **Why:** synthesizing Jeff's research into his own entries is the hardest part of the work, and only daily use of a tool will show what he needs. Waiting for the Taxonomy phase would delay that learning, and the workbench's new data is mostly about species.
- **Changes:** [Workbench v1](../facts-expansion/workbench-v1-plan.md) replaces the Facts expansion's phases Sources and facts core, Material and observations, Traits and fact review, and Authoring editor; Taxonomy, Taxon pages, the ID tool and Ranges and maps follow it. The workbench lives in the app, editor-only, under its own routes, with a simple UI exempt from the component library and the public design system (written into AGENTS.md, docs/COMPONENTS.md, rules.md and `OaksWeb.Conformance` in its step 0). Its claims and comparisons key to `species`; its sections, material links and open questions key to a species or a taxon, exactly one; Taxonomy repoints them. The species model's details are in [species-model.md](../facts-expansion/species-model.md): each species shows one preferred source, higher taxa are mostly text, prose is tagged sections, and there is no publishing or versioning system.
- **Source:** Jeff, 2026-12-02, in conversation; the build-on-today's-tables call was delegated to Claude.

## 2026-12-02: Drop the old name-link and JSON-list columns, and require a species' taxon

- **Why:** the keys (2026-11-28, Links by key) and the `names` and `article_tags` tables (2026-11-28, Names, tags and links as rows) replaced these columns, and nothing has read them since; production has run on the new shape long enough to trust it. Every species has had a taxon since the 70 hybrid placements were imported on 2026-11-28, so code that coped with a species having none had stopped running.
- **Changes:** a migration drops `idx_species_subgenus`, `idx_species_section` and `idx_taxa_parent`, then `species.subgenus`, `section`, `subsection`, `complex`, `parent1`, `parent2`, `hybrids`, `closely_related_to`, `subspecies_varieties` and `synonyms`, `species_sources.local_names`, `articles.tags` and `taxa.parent`; it refuses to run while any species lacks a `taxon_id`, and checks that row counts are unchanged and no foreign key is broken. `margaretiae`'s `closely_related_to` value goes with its column (Jeff, 2026-11-25). After this, a Litestream restore is the only way back to the old shape. `Species.changeset` requires `taxon_id`; the column stays nullable, since SQLite can't add NOT NULL without rebuilding `species`. Code for a species with no taxon goes: placing a hybrid where its parents sit, the taxonomy index listing unplaced species, and the nil cases in search, the species list and `Taxonomy.ancestry/1`; the API schemas mark `taxon_id` required. Rule D4's baseline reaches 0. [README.md](README.md)'s data section describes the result.
- **Source:** Jeff, 2026-11-26, 2026-11-27 and 2026-12-02; [Architecture groundwork](../facts-expansion/architecture-groundwork.md#pr-6-the-old-columns-dropped), PR 6, and step 0 of [Workbench v1](../facts-expansion/workbench-v1-plan.md).

## 2026-12-01: Research and Jeff's conclusions are two layers; nothing resolves contradictions

- **Why:** contradictions are the nature of oaks and of the literature's transcription, so a model that decides which source's value is current (gallformers' standing, even gated by Jeff) solves the wrong problem. The goal is Jeff's own data and prose, front and centre, with his research behind it and public as far as possible. Most oak identification is elimination by comparison, which a fact about one taxon can't hold.
- **Changes:**
  - **Two layers.** Research: every source's claims with their evidence, allowed to disagree indefinitely. Conclusions: Oak Compendium's statements, Jeff's own, each able to cite the research it rests on. The site and the book show his conclusion, falling back to a preferred source where he has none yet, for the transition. No standings, no newer-wins rule and no conflict queue.
  - **Comparisons are their own kind:** how two taxa differ, by which traits, and how reliably.
  - **Jeff's statements carry how sure he is** (hedged, unconfirmed and the like).
  - **Jeff's tooling need not follow the public site's design system;** function over form.
- **Supersedes in part:** 2026-11-29's standing rule (newer work wins once Jeff accepts it) and its open question on conflict records.
- **Source:** Jeff, 2026-12-01, in conversation; [Species workbench](../facts-expansion/workbench.md).

## 2026-11-29: Facts follow gallformers' model, prose included, and a workbench design session comes before more code

- **Superseded in part by** 2026-12-01: the standing rule and conflict records.

- **Why:** the Facts expansion's plan had drifted from gallformers' facts model without saying why: a lead rule for Jeff's facts in place of newer work wins, conflict records, and prose in a separate Entries model that only Jeff's editor session could write. Jeff's way of working is one model for all of it: material (the site's text, iNat comments, the book draft, the research spreadsheet) synthesized into each species' entry, which is structured traits and open-ended prose, with what other sources say at hand. Synthesis is the hardest part of the work, so the tool for it decides whether the model is right.
- **Changes:**
  - **Facts as in gallformers:** a fact is the claim (a taxon has this trait value), and each source that states it is an attribution on that one fact, confirming or denying, with its own words. Most traits can hold several values and have no slot; only single-answer facts compete in a slot. Oak Compendium is a source, and Jeff's statements are its dated attributions, so copying another source's value is confirming the same fact. Oaks adds measure facts (min, usual range, max, unit), which gallformers lacks. Traits sit under a part path (leaf, lower surface, vestiture; acorn, cap, scales) so they can be filtered.
  - **Standing is newer work wins with a curator gate:** another source's statement counts only once Jeff accepts it, as gallformers does for taxonomy. This replaces the plan's rule that Jeff's fact leads its slot. Whether conflict records are still needed, beyond showing the sources side by side, is for the workbench to show.
  - **Prose is a description fact,** as in gallformers: each source's description is its attribution on the taxon's description fact, and Oak Compendium's description holds Jeff's prose. The separate Entries model (entry structure, entries, section versions, provenance spans) is dropped. Text may come in through the import like any other data (Jeff: the "Jeff writes the prose" rule was over-applied).
  - **A printed field guide**, assembled from Jeff's prose and facts, is the long-term goal, so the model must serve print as well as the site.
  - **A workbench design session comes before any more code,** the rest of Architecture groundwork included: a console per species for populating the traits and writing the prose, with other sources, material and external references (BONAP maps, floras) at hand. It tests the data model. Whether the workbench lives in the site or apart from it is open.
- **Source:** Jeff, 2026-11-29, in conversation; [Facts expansion](../facts-expansion/README.md).

## 2026-11-28: Names, tags and links as rows

- **Why:** synonyms, common names and article tags were JSON in TEXT columns, which search and the article filter read with LIKE and nothing validated; the link columns held the same shape twice, one with a dead `logo`, and their URLs were never checked.
- **Changes:** `names` holds a species' synonyms (`kind = 'synonym'`, no source) and common names (`kind = 'common_name'`, with the source that gives it), `position` ordering each list; a common name points at its source data through the composite key `(species_id, source_id)`, so deleting a source's data removes its common names and leaves synonyms alone, and `species_id` cascades with the species. Uniqueness is two partial indexes, `(species_id, name)` for synonyms and `(species_id, source_id, name)` for common names: one index over all four columns would not hold, since SQLite treats every null `source_id` as distinct. `article_tags` holds a tag per article. A migration moves today's data verbatim (authority inside the name), refusing object entries, blanks and repeats; the old columns stay, unread, until the next PR. `species.external_links` and `taxa.links` become one shape, `{name, url, source}` through the `Oaks.Links` embedded schema (`logo` gone, `label` renamed `name`, http(s) URLs only), rewritten in place by migration. The editing forms keep their text (comma list or JSON array for synonyms and common names; the tag and URL inputs unchanged) and the context turns it into rows and back. Readers move to the rows: search, `find_synonym/1`, the title's common name, the source tabs, the comparison page, the article tag list and filter, the API serializers. `Oaks.JsonList` and `Oaks.Species.References` are retired (`key/1` lives in `Oaks.Species.Name`); the JSON-array helpers that served only these fields go. The import gains a `names` table and loses `synonyms` and `local_names` as list fields. Rule D4's baseline is recounted.
- **Source:** Jeff, 2026-11-26 and 2026-11-27; [Architecture groundwork](../facts-expansion/architecture-groundwork.md#2-json-in-text-columns) and its PR 5.

## 2026-11-28: Links by key

- **Why:** species pointed at their taxa and at their parents, and taxa at their parents, by name, so keeping links intact needed code that rewrote names across rows on every rename, delete and merge, and nothing in the database stopped a dangling name. Names also repeat across ranks ("Quercus" is a subgenus and a section), so a name alone doesn't identify a taxon.
- **Changes:** `taxa` is rebuilt with a `parent_id` (a foreign key, restricted), a `genus` rank and one *Quercus* genus row as the root; a taxon's parent must rank above it, which also rules out cycles. `species.taxon_id` points at the lowest taxon a species sits in, and a hybrid's `parent1_id` and `parent2_id` at its parents (both restricted); the ranks above come from walking `taxa.parent_id`. A species' hybrids, siblings and placement are derived by query and by walking those keys, and a species that a hybrid names as a parent can't be deleted. Renaming a species or taxon changes only its own row; merge is already gone. `Oaks.Species.References` keeps its name key and synonym-list helpers only. The old name-link columns stay in the tables, unread, until a later PR drops them; the public API's JSON changes with no compatibility promise, since it is off the air. Rule S1 loses Taxonomy's species rewrite and D2 loses its species-count subquery; D4 stays, with the three name-link JSON columns now unread. [README.md](README.md)'s links-by-key and context sections describe the result.
- **Source:** Jeff, 2026-11-26 and 2026-11-27; [Architecture groundwork](../facts-expansion/architecture-groundwork.md#1-links-by-key-not-by-name) and its PR 3.

## 2026-11-27: Merge leaves the app until Taxonomy

- **Why:** merge rewrites name links everywhere, and Taxonomy brings synonymy back properly.
- **Changes:** merge leaves end to end: `Oaks.Species.Merge`, `SpeciesMergeLive` and its route, the species page's "Make synonym of…" item and picker, `Oaks.Images.merge_preview/2` and `merge_species_images/3`, the merge page's CSS, its dev-gallery examples, and its docs and baselines. Rename still records the old name as a synonym, and delete keeps its references dialog until PR 3 makes a hybrid's parent undeletable by key; `Oaks.Species.References` stays for both. Rules W1, U1, U2 and U6 lower their baselines.
- **Source:** Jeff, 2026-11-27; [Architecture groundwork](../facts-expansion/architecture-groundwork.md#pr-2-merge-removed).

## 2026-11-27: The public API is off the air while the Facts expansion lands

- **Why:** so nothing has to keep `/api/v1`'s JSON still while the model changes underneath it. It comes back, as v2 or a reshaped v1, when the model is done.
- **Changes:** while `config :oaks, :public_api` is false (dev and production), the `:api` pipeline answers 410 on `/api/v1` and its docs, and `api.oakcompendium.org` answers 410 on everything but `/health` and the private API. The code, spec, schemas and serializers stay in the tree and their tests run with the flag on; there is no compatibility promise until it returns. The private API (`/api/private/v1`) is unaffected. Rule W9 is retired with its `API_VERSION` check; W2 stays true of the code.
- **Source:** Jeff, 2026-11-27; [Architecture groundwork](../facts-expansion/architecture-groundwork.md#0-the-public-api-off-the-air).

## 2026-11-26: CI parity across oaks, gallformers and heartwood

- **Why:** CI enforced less than the local hard checks (no check-ui, no Dialyzer), the rules of the three repos had drifted apart, and CodeQL flagged a cache-poisoning risk in the deploy workflow (rated high).
- **Changes:** the three repos share one CI shape: `mix precommit`, a Dialyzer job, the security audit (hex.audit, deps.audit, Sobelow) on every PR, main and weekly, Dependabot, CodeQL, read-only workflow tokens, and a ruleset on main requiring every check. Oaks adds check-ui to CI and an API Version Check (rule W9: a public API change bumps `API_VERSION`); `make done-checks` runs the audits too (rule O2). In gallformers the security audit runs but isn't yet required, until Earmark and its other vulnerable dependencies are fixed. Deploys: a deploy run restores the dependency cache without saving it, and a manual deploy runs only from main.
- **Source:** Jeff, 2026-11-26; oaks PRs #19 and #26.

## 2026-11-26: Share UI components and guardrails with gallformers through heartwood; copy domain modules

- **Why:** oaks and gallformers each kept their own copy of the photo viewer and the guardrails, and the copies drifted.
- **Changes:**
  - Oaks depends on heartwood (`jeffdc/heartwood`), pinned by tag: `heartwood_guardrails` in dev and test, and `heartwood_ui` at runtime, whose hooks and CSS oaks imports from `phoenix-colocated/heartwood_ui`.
  - Oaks keeps its own rules, baselines and settings, and themes a shared component through one adapter block (`.oc-photos`).
  - Oaks never edits `deps/heartwood_*`; fixes go into heartwood.
  - Gallformers' pure domain modules are copied into oaks with an origin line, not shared.
  - Rule U8: shared code lives in heartwood, which cannot depend on either app.
- **Source:** Jeff, 2026-11-26 and 2026-11-27; [Architecture groundwork](../facts-expansion/architecture-groundwork.md#3-sharing-with-gallformers).

## 2026-11-26: Enforce rules with conformance tests, as gallformers does

- **Why:** oaks re-invented checks gallformers already had. Gallformers' conformance test runs in `mix test` (so in CI), tests its own scanner and explains each failure; oaks' `scripts/check-ui` does none of these.
- **Changes:** both projects use one ratchet pattern: a scanner with rules and hints, a JSON baseline per file and rule, a mix task to update it, and a test that fails both ways. Oaks' check-ui rules move into it and the script is retired; automated rules from [rules.md](rules.md) join it. One `scripts/check-toolchain` serves both. How the shared pieces are shared is decided with the sharing of code between the two apps.
- **Source:** Jeff, 2026-11-26; [Architecture groundwork](../facts-expansion/architecture-groundwork.md#5-the-manual-rules).

## 2026-11-26: A model-agnostic architecture reviewer, run periodically with several models

- **Why:** most of the value of a review is finding what no rule covers yet and which rules should be automated. Different models notice different things.
- **Changes:** a prompt any model can follow and a packet script that gives every run the same evidence, with freedom to explore beyond it. Reports stay local; Jeff combines them into one [reviews.md](reviews.md) entry per review.
- **Source:** Jeff, 2026-11-26; [Architecture groundwork](../facts-expansion/architecture-groundwork.md#5-the-manual-rules).

## 2026-11-26: JSON in TEXT columns only for opaque values of their own row

- **Why:** names, common names and tags were stored as JSON text and then searched with LIKE, links to other rows were stored as JSON name lists, and nothing validated their contents (one synonyms value isn't valid JSON).
- **Changes:** rule D4. Synonyms and common names move to one `names` table, shaped like the Taxonomy phase's names model; tags move to a table; `hybrids`, `closely_related_to` and `subspecies_varieties` are dropped. Links stay JSON, through one validated embedded schema for species and taxa. Token scopes and cleanup paths stay. To be built in [Architecture groundwork](../facts-expansion/architecture-groundwork.md#2-json-in-text-columns).
- **Source:** Jeff, 2026-11-26.

## 2026-11-26: Link species and taxa by foreign key on today's tables

- **Why:** species point at their taxa and at their parents, and taxa at their parents, by name. Keeping those links intact needs code that rewrites names across rows on every rename, delete and merge, and nothing in the database stops a dangling name.
- **Changes:** to be built in [Architecture groundwork](../facts-expansion/architecture-groundwork.md#1-links-by-key-not-by-name), before Taxonomy, on the existing `species` and `taxa` tables. The redundant `hybrids` list goes; API v1 keeps its names.
- **Source:** Jeff, 2026-11-26.

## 2026-11-26: Keep the production toolchain: Docker on Fly's builder, Nix for dev and CI

- **Why:** building the production image with Nix would give one toolchain definition, but means leaving Fly's remote builder for CI; not worth it. `scripts/check-toolchain` already catches drift between the flake and the Dockerfile.
- **Changes:** none; rule O1 stands.
- **Source:** Jeff, 2026-11-26.

## 2026-11-26: Keep an architecture baseline, and turn violations into checks

- **Why:** the system's shape lived in agents' heads and scattered docs, and rules drifted without anyone noticing. A baseline to review against, and checks that hold each rule at its baseline, keep it from drifting further.
- **Changes:** this folder. Rules start at their 2026-11-26 baselines; periodic reviews go in [reviews.md](reviews.md).
- **Source:** this doc.

## 2026-11-25: Share UI components with gallformers as self-contained pieces

- **Why:** both apps need the same photo viewer (and later the fragment-and-reader), and maintaining two copies drifts.
- **Changes:** the photo viewer is a function component plus one self-contained hook and its own CSS, themed by custom properties, with no app-specific dependencies (rule U8). Pages reach it through an app wrapper (`<.species_photos>`).
- **Source:** docs/species-photos-plan.md, Phase 6; d81986d.

## 2026-11-24: Run durable background work on Oban, in the app's SQLite database

- **Why:** photo imports and storage cleanups must survive restarts and retry without duplicating work; a running Task is not a record of outstanding work.
- **Changes:** Oban with the Lite engine on `Oaks.Repo`; work is persisted as rows (import attempts, cleanups) and a recovery worker re-enqueues it at boot and every 15 minutes.
- **Source:** docs/species-photos-plan.md, Phase 3; 5b8ca89.

## 2026-11-24: Store photos in a private S3 bucket served by CloudFront, behind a storage adapter

- **Why:** photos need durable storage and fast delivery on the site's own domain, and dev and tests must work without AWS.
- **Changes:** bucket `oaks-images` (private, versioned, deleted versions kept 30 days) read only by CloudFront through Origin Access Control, on `images.oakcompendium.org`. Every import attempt writes to unique paths; removal deletes the files and invalidates their paths. `Oaks.Storage` hides the backend: S3 in prod, local disk in dev, a mock in tests. Only photos from iNat observations; no uploads.
- **Source:** docs/species-photos-plan.md, Decisions and Phases 1–2; faf72f6.

## 2026-11-24: Describe AWS in OpenTofu; keep Fly in fly.toml and fly secrets

- **Why:** AWS resources were made by hand and undocumented; the Fly provider added little over `fly.toml`.
- **Changes:** `infra/` describes every AWS resource, state in S3 `oaks-terraform-state`. Access key secrets stay out of tofu state.
- **Source:** docs/species-photos-plan.md, Phase 0; 3f7b9b6.

## 2026-11-23: The design system and component library are the only UI layer

- **Why:** parallel page agents each solved shared problems their own way, and the site looked janky.
- **Changes:** daisyUI and the old CSS layer removed (f874344). Every page is built from the component library; a missing component is added to the library first, reviewed in `/dev/components`. `scripts/check-ui` enforces part of it (rules U1–U4).
- **Source:** AGENTS.md, Working rules; CODING_STANDARDS.md, Components; 71b102f, 513d1ec.

## 2026-11-21: All bulk data changes go through one import endpoint, dry run first; no audit log

- **Why:** changes had been pushed to SQLite by hand-run SQL. An audit log and undo were considered and dropped: the need was only that changes not bypass the app.
- **Changes:** `POST /api/private/v1/import`: JSON shaped like the data model, applied in one transaction or not at all, refused without the dry run's token for the same body (rule D3). Each new model adds its tables to it.
- **Source:** docs/import.md; b4e35e3.

## 2026-11-21: Editors log in with a password and TOTP; agents use scoped tokens; reads stay public

- **Why:** the shared API key in the browser's localStorage was weak and couldn't distinguish people from agents.
- **Changes:** login built from `phx.gen.auth` with TOTP or recovery codes, no sign-up, every user an editor; `@current_scope` on every request (rule W1). Agent tokens with scopes for the private API (W3). The public API stays read-only and unauthenticated (W2).
- **Source:** AGENTS.md, Authentication; b4e3ace, ee001c9.

## 2026-11-21: Tests build their own data

- **Why:** tests that depended on seed counts broke whenever the seeds changed.
- **Changes:** fixture modules in `test/support/fixtures/`; tests assert only on rows they made (rule T1). Each test run uses its own copy of the template test database.
- **Source:** AGENTS.md, Testing; d9afb01, 4fc6571.

## 2026-11-02: Pin the toolchain with a Nix flake shared by dev, CI and the Dockerfile

- **Why:** a system Elixir formatted differently from CI and production.
- **Changes:** `flake.nix` and `flake.lock`; `scripts/check-toolchain` holds the Dockerfile and config to it (rule O1).
- **Source:** e2cc220.

## 2026-11-02: Migrations are the only schema definition; production migrates at boot

- **Why:** `structure.sql` and the migrations disagreed. Fly's release command runs against a volume snapshot whose changes don't persist.
- **Changes:** `structure.sql` dropped (rule S3). The entrypoint backs up and migrates only when migrations are pending, keeping three backups.
- **Source:** f6f0bbc, 40447f2.

## 2026-11-02: Sanitize rendered Markdown and send a strict Content Security Policy

- **Why:** stored content could run script.
- **Changes:** MDEx output sanitized in `Oaks.Markdown`; CSP with `script-src 'self'`, no inline scripts or handlers (rules W4, W7). Extended to error pages on 2026-11-23 (f58fffe).
- **Source:** 6d60022.

## 2026-02-08: One Phoenix LiveView monolith on SQLite, on one Fly machine, replicated by Litestream

- **Why:** the Go and Svelte app was ported to the stack gallformers uses, and the data is small enough for SQLite.
- **Changes:** Elixir and Phoenix LiveView with Bandit; SQLite through `ecto_sqlite3`; one Fly.io machine in `iad` with a volume; Litestream streaming the database to S3. Business logic in contexts that own their tables (rules S1, S2).
- **Source:** 8d26019, e86fa88, 758887e; CODING_STANDARDS.md.
