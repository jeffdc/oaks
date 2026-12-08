# Workbench v1, step 1: build spec

The build spec for step 1 ("read it") of the [Workbench v1 plan](workbench-v1-plan.md): what a coding session must build and what it must not get wrong. Written 2026-12-02 against the schema as PR 6 (step 0) leaves it: the old name-link and JSON-list columns are gone, and a species' `taxon_id` is required by its changeset. The model is in [species-model.md](species-model.md), the vocabulary in [vocabulary-seed.md](vocabulary-seed.md) (settled), the import protocol in [docs/import.md](../import.md). Counts below were computed read-only from the 2026-12-02 production copy and `compendium-notes/`; the dry runs are checked against them.

Step 1 is read-only in the UI: nothing is created or edited from the workbench. Every row it shows arrives by migration or by import.

## 1. Contexts and modules

Each new context owns its tables and nothing else reads them (S1). Foreign keys across contexts are fine; queries across them are not: the workbench composes in memory from each context's public functions.

| Module | Owns | Notes |
|---|---|---|
| `Oaks.Sources` (extended) | `sources`, `species_sources` | `Source` gains `kind` and the authored partial date. Adds `list_species_sources/1` (a species' rows with their sources) and `search_descriptions/2` if no public function already does it. |
| `Oaks.PartialDate` | none | gallformers' `Gallformers.Sources.PartialDate`, ported as a shared utility: sources' authored date and claims' stated date. |
| `Oaks.Vocabulary` (+ `Part`, `Property`, `Character`, `Term`, `TermMapping`) | `parts`, `properties`, `characters`, `terms`, `term_mappings` | `tree/0`: parts in order with their characters and properties, the navigator's skeleton. `get_character_by_key/1`, `search_characters/1`. |
| `Oaks.Claims` (+ `Claim`, `ClaimValue`, `ValueTag`) | `claims`, `claim_values`, `value_tags` | `list_for_species/1` (claims with values, tags and source preloaded), `count_by_species/0`, `search/2`, `validate_value/1` (shared by the context and the import hook). |
| `Oaks.Materials` (+ `Material`, `Link`) | `materials`, `material_links` | `list_for_species/1`, `list_for_taxon/1`, `count_by_species/0`, `count_by_taxon/0`, `search/2`, `linked?/1` (for delete checks). |
| `Oaks.Workbench` (+ `Fields`) | none | The read models, like `Search` and `Stats`: `index/0` (the species and taxa list with counts), `species_workspace/1`, `taxon_workspace/1`, `context/2` (a selection to the panel's contents), `lookup/2` (the palette). `Workbench.Fields` is the one map from the old site fields to the vocabulary (section 4). |
| `OaksWeb.Workbench.*` in `lib/oaks_web/live/workbench/` | none | `IndexLive`, `SpeciesLive`, `TaxonLive`, their components and layout. Exempt from the component library and design system (step 0); everything else applies. |

The import runner writes the new schemas directly, like the old ones; S1's baseline entry for `import/runner.ex` grows to name them. The architecture README's context table, rules.md's S1 baseline and docs/import.md change in the PR that adds each context.

## 2. Migrations

Rules for every migration here, as in the groundwork: self-contained SQL and Elixir that calls no app module; raises unless its own checks hold (structural checks, so they pass on the empty test database too); `PRAGMA foreign_key_check` empty at the end; rehearsed on a fresh `make download-db` copy before merge. No JSON in any column (D4): lists are rows.

SQLite details a coder must not get wrong:

- **Name every CHECK** (`CONSTRAINT claims_trait_character CHECK (...)`): SQLite reports a failed CHECK by name only, and the changesets declare them with `check_constraint/3` so an import reports a record error rather than raising.
- **Write CHECKs null-safe:** a CHECK whose expression is NULL passes. Use `IS` and `IS NOT` for "exactly one of" and "set together" rules (`(relation IS 'like_parent') = (relative_to_id IS NOT NULL)`), never `=` on a nullable column.
- **Unique keys over nullable columns** use an expression index with `COALESCE(col, 0)`, since SQLite treats NULLs as distinct. Name the index and declare it with `unique_constraint(name: ...)`; a test proves a duplicate comes back as a changeset error.
- **Adding to `sources`:** `ALTER TABLE ... ADD COLUMN` can carry a CHECK but not NOT NULL without a default, and `sources` can't be rebuilt in a migration (`species_sources` and `names` point at it, and foreign keys can't be switched off inside the migration's transaction). So `kind` is nullable in the table and required by the changeset, as PR 6 did for `species.taxon_id`.

### PR 1: sources and vocabulary

**`sources`** gains:

| Column | Type | Rule |
|---|---|---|
| `kind` | TEXT | `CHECK (kind IN ('book','flora','paper','website','database','inaturalist','dataset','jeff_research','oak_compendium','legacy'))`; required by the changeset |
| `authored_date` | DATE | the first day of the period, as `PartialDate` stores it |
| `authored_precision` | TEXT | `IN ('year','month','day')`; set together with `authored_date` (named CHECK on the second column added) |

Unique index `idx_sources_one_of_kind ON sources(kind) WHERE kind IN ('oak_compendium','jeff_research')`: at most one of each. The migration sets the five existing sources' kinds by name (iNaturalist → `inaturalist`, Oaks of the World → `website`, Oak Compendium → `oak_compendium`, The Sibley Guide to Trees → `book`, Sargent's Botanical Gazette notes → `paper`), fills `authored_*` from `year` at year precision, and raises if any source is left without a kind. `source_type` and `year` stay: the public pages read them (open point 6). The source form gains a kind select and an authored field (a virtual `authored` string parsed by `PartialDate`, as gallformers does) with the library's form components, since the form is public-design-system code; `test_seeds.sql` and `source_fixture/1` get a kind.

**Vocabulary tables:**

| Table | Columns | Keys and checks |
|---|---|---|
| `parts` | `id`, `key` TEXT NOT NULL, `name` TEXT NOT NULL, `parent_id` → parts RESTRICT, `position` INTEGER NOT NULL | unique `key`; unique `(COALESCE(parent_id,0), name)` (`scales` is under both bud and cup) |
| `properties` | `id`, `name` TEXT NOT NULL, `kind` TEXT NOT NULL `IN ('categorical','measure','count','presence')`, `unit` TEXT, `definition` TEXT, `advanced` BOOLEAN NOT NULL DEFAULT false | unique `name`; `unit` only on measures (named CHECK) |
| `characters` | `id`, `key` TEXT NOT NULL, `part_id` → parts RESTRICT NOT NULL, `property_id` → properties RESTRICT NOT NULL, `label` TEXT NOT NULL, `position` INTEGER NOT NULL, `unit` TEXT (overrides the property's; only on a measure, a `Vocabulary` validation, also the import hook) | unique `key`; unique `(part_id, label)`. Not unique on part × property: cup outer and inner vestiture, bark texture and bark pattern share both. |
| `terms` | `id`, `property_id` → properties RESTRICT NOT NULL, `name` TEXT NOT NULL, `definition` TEXT, `broader_id` → terms RESTRICT, `position` INTEGER NOT NULL | unique `(property_id, name)` |
| `term_mappings` | `id`, `property_id` → properties RESTRICT NOT NULL, `wording` TEXT NOT NULL, `term_id` → terms CASCADE NOT NULL | unique `(property_id, lower(wording))`; the term must belong to the property (`Vocabulary` validation, also the import hook) |

`key` is a stable dotted slug, `^[a-z0-9-]+(\.[a-z0-9-]+)*$` (`leaf.lower-surface`, `leaf.lower-surface.domatia`), immutable once set. It is what imports `$find` and what the workbench's URLs carry, so labels can change freely. Indexes on every foreign key column.

### PR 3: material

| Table | Columns | Keys and checks |
|---|---|---|
| `materials` | `id`, `kind` TEXT NOT NULL `IN ('inat_comment','id_remark','manuscript','review_note','workbench_note')`, `text` TEXT NOT NULL, `written_on` DATE, `url` TEXT, `inat_observation_id` INTEGER, `location` TEXT (an iNat place, or a manuscript's binder path), `jeff_id_as_written` TEXT, `community_id_as_written` TEXT, `authorship` TEXT NOT NULL `IN ('jeff','cited','not_jeff')`, `set_aside` BOOLEAN NOT NULL DEFAULT false, `set_aside_by` TEXT `IN ('jeff','rule')` (set exactly when `set_aside`), `duplicate_of_id` → materials SET NULL, `triage_state` TEXT NOT NULL DEFAULT 'new' `IN ('new','unreviewed','triaged')`, `external_key` TEXT, `inserted_at`, `updated_at` | unique `external_key` (NULLs allowed); indexes on `inat_observation_id`, `duplicate_of_id`, and `triage_state WHERE triage_state = 'new'` |
| `material_links` | `id`, `material_id` → materials CASCADE NOT NULL, `species_id` → species RESTRICT, `taxon_id` → taxa RESTRICT, `role` TEXT NOT NULL `IN ('about','mentions','compares')`, `character_id` → characters RESTRICT, `part_id` → parts RESTRICT | named CHECKs: exactly one of `species_id`, `taxon_id`; not both `character_id` and `part_id`. Unique `(material_id, COALESCE(species_id,0), COALESCE(taxon_id,0), role, COALESCE(character_id,0), COALESCE(part_id,0))`; indexes on `(species_id, role)`, `(taxon_id, role)`, `character_id`, `part_id` |

Choices the plan left open:

- **`text` is stored exactly as sent:** no `trim_strings` on it, and it is immutable on update, since step 2's citations quote spans of it by offset.
- **A link may name a part instead of a character.** The model's link has an optional character; Jeff's 2026-11 sorting put texts under the old site fields, which mostly name a part ("leaves"), not a character. A `part_id` keeps that sorting as data without inventing "general" characters (the seed forbids them). Material shown for a character is what is linked to it, then what is linked to its part.
- **Three triage states:** `new` is what the inbox shows (step 4: material that arrives after the load); `unreviewed` is material Jeff has never looked at, shown in the species' material panel with a "never reviewed" filter and never in the inbox (Jeff, 2026-12-02); `triaged` is the rest.
- **Duplicates are one level:** `duplicate_of_id` points at the group's original, never at another duplicate or the material itself, and a material with duplicates can't become one (`Materials.validate_duplicate_of/1`), so there are no chains or cycles. The workbench folds duplicates under their original, which then shows wherever any of them is placed.
- **Material is kept when a species or taxon is deleted:** links RESTRICT, so `Species.delete_changeset/1` and `Taxonomy.taxon_usage/1` call `Materials.linked?/1` and refuse with a message, as they do for hybrids' parents and child taxa (open point 7).

### PR 4: claims

| Table | Columns | Keys and checks |
|---|---|---|
| `claims` | `id`, `source_id` → sources RESTRICT NOT NULL, `species_id` → species RESTRICT NOT NULL, `kind` TEXT NOT NULL `IN ('trait','range','status')`, `character_id` → characters RESTRICT, `value_as_written` TEXT, `quote` TEXT, `page` TEXT, `url` TEXT, `stated_date` DATE, `stated_precision` TEXT, `note` TEXT, `certainty` INTEGER, `inserted_at`, `updated_at` | named CHECKs: `(kind IS 'trait') = (character_id IS NOT NULL)`; stated date and precision set together; `certainty BETWEEN 1 AND 4` or NULL. Indexes `(species_id, character_id)`, `source_id`, `character_id` |
| `claim_values` | `id`, `claim_id` → claims CASCADE NOT NULL, `position` INTEGER NOT NULL, `kind` TEXT NOT NULL `IN ('term','measure','relative')`, `term_id` → terms RESTRICT, `abs_min`, `min`, `max`, `abs_max` REAL, `unit` TEXT, `relation` TEXT `IN ('intermediate','like_parent','beyond_parents')`, `relative_to_id` → species RESTRICT | unique `(claim_id, position)`; named CHECKs: each kind sets only its own columns (a term has `term_id` and nothing else; a measure has `min` or `max` and no term or relation; a relative value has `relation`, and `relative_to_id` exactly when it is `like_parent`); `abs_min <= min <= max <= abs_max` wherever both sides are set |
| `value_tags` | `id`, `claim_value_id` → claim_values CASCADE NOT NULL, `tag` TEXT NOT NULL | unique `(claim_value_id, tag)`; index `tag` |

Choices the plan left open:

- **Claims point at species only,** as the plan says; `kind` admits trait, range and status (step 1 loads only traits). Descriptions are not claim rows in v1 (section 4) and comparisons get their own tables in step 3. Widening the CHECK later means rebuilding `claims`, so the kinds the model names are in from the start.
- **A claim holds any number of values,** ordered by `position`: several terms ("glabrous or puberulent"), or one measure, or one relative value. Which kinds a claim may hold follows its character's property (terms of that property for categorical and presence, a measure for measure and count, integers for count, a unit from `mm cm m in ft fraction` for a measure, which may differ from the character's own, since a cell's unit overrides its column's). The table can't check that across rows; `Claims.validate_value/1` does, in the context and as the import's prepare hook. A stored claim's character never changes (the claim's changeset), since its values were checked against it.
- **`value_as_written` is always the source's words; values only when parseable.** "(2)3–4(5)" gives abs min 2, min 3, max 4, abs max 5; "9" gives min = max = 9; "to 5" gives max 5 alone; "very short" gives no value row at all. The column is nullable in the table (Jeff's own claims in step 2 may have values and no wording) and required by the changeset in step 1.
- **Certainty is an integer 1–4** with its labels in code, since the wording is still open (model, open question 2). Note and certainty are allowed on any claim; only Oak Compendium sets certainty.
- **Value tags are text rows,** as `article_tags` are. No `tags` table until tags are promoted into the vocabulary.
- **Claims are kept when a species is deleted:** RESTRICT, checked by `Species.delete_changeset/1` through `Claims`, as for material.

## 3. Import

New tables in `Tables.all/0`, after the existing five, in this order:

| Table | refs | immutable on update | prepare |
|---|---|---|---|
| `parts` | `parent_id: parts` | `key` | |
| `properties` | | `kind` | |
| `characters` | `part_id: parts`, `property_id: properties` | `key`, `property_id` | a unit only on a measure |
| `terms` | `property_id: properties`, `broader_id: terms` | `property_id` | |
| `term_mappings` | `property_id: properties`, `term_id: terms` | | the term belongs to the property |
| `claims` | `source_id: sources`, `species_id: species`, `character_id: characters` | | |
| `claim_values` | `claim_id: claims`, `term_id: terms`, `relative_to_id: species` | `claim_id` | `Claims.validate_value/1` |
| `value_tags` | `claim_value_id: claim_values` | | |
| `materials` | `duplicate_of_id: materials` | `external_key`, `text` | |
| `material_links` | `material_id: materials`, `species_id: species`, `taxon_id: taxa`, `character_id: characters`, `part_id: parts` | `material_id` | |

Sources' new fields (`kind`, `authored_date`, `authored_precision`) are importable as schema fields; the virtual `authored` is not (`Tables.fields/1` reads query fields), so a body sends the date and precision.

**Natural keys** for `$find` (re-sending the same bytes is already a no-op; a correction is a new body with a new `import_id` whose records `$find` these): parts and characters by `key`; properties by `name`; terms by `property_id` and `name`; species by `scientific_name`; taxa by `level` and `name` (the genus by `level`); sources by `name`; materials by `external_key`; links by all their key columns; sheet claims by `source_id`, `species_id` and `character_id` (one per cell, so unique in practice).

**What can't be imported:** deletes, so a wrong row stays until the workbench can edit it (steps 2–4) or a migration removes it, which is why every load is read in its dry run; renames of keys; and anything that needs the virtual `authored` field.

**Every load** is built by a throwaway Python script outside git, in `compendium-notes/workbench-session/loads/` (`vocabulary.py`, `sheet.py`, `material.py`), reusing `build_dossier.py`'s readers (`load_ctx`, its effective-decision logic and `xlsx_date_cells`). Each writes the body (`<name>.json`, sent byte for byte) and a summary for Jeff (`<name>.summary.md`: the counts below by category, ten sampled records per category, and every assumption the script made). The load is rehearsed against a local server on a fresh production copy and looked at in the workbench, then dry-run against production; Jeff reads the summary beside the dry run's summary counts, and it applies only on his OK. The material body has about 11,800 records: nobody reads them all, so the counts must match exactly.

### (a) The vocabulary seed (`import_id` `workbench-vocabulary-1`)

From [vocabulary-seed.md](vocabulary-seed.md): all 24 parts (the tree as written, with acorn › peduncle), all 34 properties with kind, unit and the advanced flag (trichome type), their seed terms in the listed order (the habitat list included; color's named compounds included, the "…" not), and all 75 characters, the 36 ★ and the 39 candidates (Jeff, 2026-12-02); the navigator can hide characters with nothing. Peduncle length sits on the part acorn › peduncle, added to the seed tree. Each character's part is the section it is listed under, narrowed to the sub-part its label names (upper or lower surface, margin, lobes, veins, petiole, cup, cup scales, nut). Term mappings: `yes` → present and `no` → absent on presence. The script prints every character with its key, part and property, which is the table Jeff checks.

### (b) and (c) The spreadsheet (`import_id` `workbench-sheet-1`)

Read from `compendium-notes/research/Oak Research.xlsx` (the copy, never the original), with `oak_research.json` as a cross-check.

**Sources:** the 13 works of the four literature sheets. Two exist and are `$find`-ed by name (The Sibley Guide to Trees, Oaks of the World); 11 are created with their title as `name`, `source_type` "Book", and `kind` `flora` for the six floras (North America, Southeastern US, Virginia, Florida, the Carolinas, New York Metropolitan) and `book` for the rest. They load with their titles only (Jeff, 2026-12-02); authors, editions and dates can be filled in later. Jeff's research source is created too: `kind` `jeff_research`, `source_type` "Personal Observation", named "Jeff Clark (field research)" (Jeff, 2026-12-02). The Sources sheet's two titles with no data are not loaded.

**Literature claims:** one trait claim per non-empty cell of the four species sheets: 357 claims from 36 work × species rows. `value_as_written` is the cell as typed. The column decides the character; a free-text column that spans several characters puts its claim on the one most of its cells describe, whole, and its values wait for later normalization. The workbench shows a part's other claims beside the selected character's (section 5), so a bud description is still in view on bud vestiture.

| Column | Character | Values |
|---|---|---|
| Leaf W (cm) | leaf width | measure, cm |
| Leaf L (cm) | leaf length | measure, cm |
| Petiole (mm) | petiole length | measure, mm |
| Petiole V | petiole vestiture | none |
| Domatia | lower surface: domatia | term present for the exact cell `yes` (12 cells); others none |
| Margins | margin | none (spans lobes and teeth) |
| Vestiture | lower surface: vestiture | none (spans both surfaces and color) |
| Shape | leaf shape | none (spans apex and base) |
| Bud Size (mm) | bud length | measure, mm |
| Bud Descrip | bud color | none (spans shape and vestiture) |
| Twigs | twig color | none (spans vestiture) |
| Acorn | nut shape | none (spans color) |
| Acorn L (cm) | nut length | measure, cm |
| Acorn Cup | cup shape | none (spans coverage) |
| Acorn Scales | cup scales | none |
| Bark | bark texture | none (spans color) |

A measure is parsed only when the whole cell matches `(abs min)? min(-max)? (abs max)? unit?` or `to max unit?`; a unit written in the cell overrides the column's. Anything else (sizes with "×", "diam", words) keeps only its `value_as_written`. Expected: 118 measure cells, 109 parsed, 9 not.

**Excel dates:** 13 cells (laurifolia 6, nigra 4, phellos 3, all in the size columns) are stored as date serials because Excel read a typed range as a date. Decode serial → date from 1899-12-30 → `month-day` → the range `month–day` (a serial that decodes to 4 February is the range 2–4). The script asserts each decoded value equals the JSON rendering's, and lists all 13 in the summary.

**Jeff's counts:** one count claim per row of "Lobatae Lobes" (25, character lobes per side) and "Quercus 2nd" (21, character secondary veins per side, as Jeff described the sheet in [workbench.md](workbench.md); `research/lobe-counts.md`'s heading is wrong), of Jeff's research source, with one measure value from abs min, min, max and abs max (no unit) and `value_as_written` the four cells as typed in that order. The sheet's note column (one row) becomes the claim's `note`. The sheet's `margarettae` is the database's `margaretiae`; the script maps it and says so.

### (d) Jeff's material (`import_id` `workbench-material-1`)

**Snippets → materials.** All 5,224 rows of `data/snippets.jsonl`. The 4,111 signal rows (`noise` null) as below. The 1,108 rows the 2026-11 keyword filter (`scripts/extract_inat_comments.py`, `is_signal`) labelled noise are loaded set aside, `set_aside_by` `rule`, `triage_state` `triaged`, with an about link to their target: the filter was mechanical and dropped some real statements ("Bristle tips make this an oak in the Red Oak Section." lacked a keyword), so nothing of Jeff's is lost (Jeff, 2026-12-02). The 5 `duplicate_of` rows (manuscript paragraphs copying an iNat text) get `duplicate_of_id` to that text.

| Snippet | Material |
|---|---|
| `id` | `external_key` (the iNat comment `c…` or identification `i…` id, or the manuscript `s…` key) |
| `kind` comment, id_remark, scrivener | `inat_comment`, `id_remark`, `manuscript` |
| `text` | `text`, byte for byte |
| `date`, `url`, `observation_id` | `written_on`, `url`, `inat_observation_id` (none on manuscript paragraphs) |
| `place`, or `scrivener_path` | `location` |
| `my_taxon` (comment) or `id_taxon` (ID remark) | `jeff_id_as_written` |
| `community_taxon` | `community_id_as_written` |
| `authorship` | `jeff` for comments and remarks; manuscript `yours` → `jeff`, `cited` → `cited`, `not_yours` → `not_jeff` |
| `observer`, `bucket`, `my_category`, `verified_by` | not loaded |

**Jeff's decisions,** per card (cards are agent paraphrases of a snippet for one destination; their text is never loaded), in this order, as `build_dossier.py`'s `eff/1` does:

1. The card's `status` in `data/cards_v2.json` (keep, drop, maybe, unset).
2. Jeff's decision for the card, `decisions_v1/decisions/<dest>.json` `items[card].s`, when non-empty. Today it agrees with every status; it is applied anyway.
3. His drop-conflict calls, `feedback_v2/feedback/calls.json` `conflicts` (keyed by the dropped card's id): `keep_all` makes the dropped card and every `kept_elsewhere` card keep, `drop_all` makes them all drop, `as_is` changes nothing. A card in several conflicts takes the first call. This is why `status` alone is wrong: 40 drops become keeps and 22 keeps or maybes become drops.
4. Rescues: `decisions_v1` `rescue` (the same 23 as `cards_v2.rescued`), each a snippet kept for that destination though it has no card.
5. Field overrides: `items[card].field` replaces the card's field (5, all equal today). The 2 text overrides edit agent text and are not loaded.

Then per snippet: it is **set aside** if it has cards and every one is dropped and it was not rescued (253). Its **links**:

- Kept (any card not dropped): an about link to each kept card's destination; an about link to its `target` (and a manuscript paragraph's `also` targets) unless it has a card for that target, all dropped (Jeff dropped it there).
- Set aside: about links to every card's destination and its target, so it shows in that taxon's set-aside list.
- Never carded: an about link to its target.
- A rescue: an about link to the rescue's destination.
- Every snippet: a mentions link to each species in `mentioned` that it isn't already about. No `compares` links are made; the data can't tell them apart.

A destination maps to a key: `species:<name>` → species by `scientific_name`; `taxon:<level>:<name>` → taxa by level and name; `genus` → the genus row; `article:…` and `unresolved` → no link. A kept card's field sets the about link's part or character through `Workbench.Fields` (section 4): leaves → part leaf, fruits → acorn, buds → bud, twigs → twig, bark → bark, flowers → flower, growth_habit → character growth form, hardiness_habitat → character habitat; range, miscellaneous, content and local_names → neither, since the 2026-11 tree was a one-time pass (workbench.md). A plain about link is dropped when the same material has a part or character link to the same taxon.

**Triage state:** `unreviewed` for snippets Jeff never sorted (no card and no rescue: 2,047) and for those whose only live cards are maybe or unset (10), so they show in each species' material with a "never reviewed" filter and never in the inbox (Jeff, 2026-12-02); `triaged` for the rest. Set-aside material from his sorting has `set_aside_by` `jeff`. The load creates no `new` material.

**Duplicates:** each id in a card's `dups` gets `duplicate_of_id` = the card's snippet; the first card wins, and a chain is followed to its root (4 chains). 327 duplicates of 72 originals (`i202322000`, first counted as an original, is itself a duplicate). Originals come first in the body, since refs never point forward. (Merging the dups transitively would join unrelated stock texts into one group of 160.)

**Review notes:** each non-empty `note` in `feedback_v2/feedback/<dest>.json` (18) and `feedback_v3/pass3/<dest>.json` (1) is a `review_note`, authorship `jeff`, `written_on` the file's `updated` date, `external_key` `review:<dest>` or `review:<dest>:pass3`, about its destination. `decisions_v1` notes are all empty.

**Contradiction calls:** each call is a `review_note` about its destination: 123 from `feedback_v2` (`contra` keyed by the index into `data/summaries/<dest>.json`'s `contradictions`), the muehlenbergii #2 call (`a`) that Jeff gave in chat and that exists only in `data/prep_pass3.py`, and 4 from `feedback_v3/pass3` (keyed by `cid`; the contradictions are in `data/tree.html`'s embedded data under `nodes/<dest>/contradictions`). The contradictions' a/b statements and topic labels are agent-written and are never loaded, so the text is a record, not prose: the call (A is right, B is right, both true, neither) and each side's snippet ids, where `note` means that destination's review note. The workbench renders the ids as links to those materials. `external_key` `call:<dest>:<index or cid>`. The 14 calls on articles have no link.

**Counts as applied** (`workbench-material-1`, rehearsed 2026-12-08; `compendium-notes/workbench-session/loads/material.summary.md`):

| | Count |
|---|---|
| materials | 5,371: 2,599 iNat comments, 2,488 ID remarks, 137 manuscript paragraphs, 147 review notes (19 notes and 128 calls); 4,258 signal rows and notes, plus 1,113 noise rows (the 1,108 the keyword filter dropped and the 5 `duplicate_of` paragraphs) |
| authorship | 5,352 jeff, 11 cited, 8 not_jeff |
| set aside by Jeff / by rule / unreviewed / with a duplicate_of | 253 / 1,108 / 2,062 / 332 |
| about links from snippets | 6,655: 5,240 to species, 1,285 to sections and subsections, 130 to the genus; 1,768 with a part (leaf 1,070, bud 262, acorn 178, twig 130, bark 122, flower 6), 212 with a character (habitat 157, growth form 55), 4,675 plain; 1,443 of them on set-aside material |
| mentions links | 2,045 |
| review note and call links | 19 and 114 |
| links in all | 8,833 |
| duplicates | 327 card duplicates of 72 originals (4 chains followed), and the 5 `duplicate_of` paragraphs |
| snippets with no about link | 167 (135 unresolved, 30 articles, 2 whose live cards are all for articles) |

This spec first gave the counts of the signal rows and notes alone (5,575 about links, 1,819 mentions, 7,527 links, 4,239 jeff, 132 with no about link), which the load matches exactly; the noise rows add 1,080 about links, 226 mentions and 1,113 jeff authorships. The 5 `duplicate_of` paragraphs, which Jeff never sorted, load unreviewed, so unreviewed is 2,062, not 2,057. One of the 73 originals first counted (`i202322000`) is itself a duplicate, so there are 72.

The body is about 3.6 MB, under the 8 MB limit, as one body so materials and links apply together.

## 4. Reading `species_sources` in place

Sources' descriptions are not copied. The workbench reads today's `species_sources` rows through `Sources.list_species_sources/1` and shows each field as that source's description, verbatim, labelled with the source and the field. Oak Compendium's row shows as "Oak Compendium (site text, draft)". When the site moves off `species_sources`, this reader goes with it.

`Workbench.Fields` is the one map from an old field to where it shows; the material load uses the same map for cards' fields:

| Field | Shows at |
|---|---|
| leaves, fruits, buds, twigs, bark, flowers | the part leaf, acorn, bud, twig, bark, flower, and every character under it |
| growth_habit, hardiness_habitat | the characters growth form and habitat (part plant) |
| range | the navigator's Range entry |
| miscellaneous | the navigator's Notes entry (ID notes, look-alikes) |
| url | a link on the source's name |

In the context panel, a character's descriptions are the whole field of its part, from every source that has one, below the claims. No clause splitting or keyword matching: verbatim and whole.

## 5. LiveViews and routes

```elixir
scope "/workbench", OaksWeb.Workbench do
  pipe_through [:browser, :require_authenticated_user]

  live_session :workbench,
    layout: {OaksWeb.Workbench.Layouts, :app},
    on_mount: [{OaksWeb.UserAuth, :mount_current_scope}, {OaksWeb.UserAuth, :require_authenticated}] do
    live "/", IndexLive
    live "/taxa", TaxonLive          # the genus
    live "/taxa/*path", TaxonLive    # Taxonomy.resolve_path/1, as /taxonomy/*path
    live "/:species", SpeciesLive    # scientific_name, encoded as /species/:name is
  end
end
```

- `UserAuth` has no `:require_authenticated` on_mount today: add it (phx.gen.auth's: halt and redirect to the login page when the scope has no user). The plug covers the HTTP request, the on_mount the socket.
- Its own live session, with its own plain layout and no analytics hook, so Jeff's daily use doesn't count as page views. The taxa routes come before `/:species`.
- Nothing writes in step 1, so there are no writing `handle_event`s (W1 holds trivially).
- Selection lives in the URL (`?c=<character key>`, `?p=<part key>`, `?e=names|range|notes|material|hybrids`), set by `push_patch`, so reload and back work and the palette can link anywhere.
- The species page loads its workspace once on mount (vocabulary tree, the species' claims, descriptions and material) and filters in memory on each selection. Long lists (a section's material runs to hundreds) render 100 at a time.

**`/workbench`**: the species Jeff has opened lately (kept per browser), then the species he has worked on, by default: Oak Compendium describes it, his own sources (Oak Compendium, his research) make claims about it, or his material is about it. A toggle shows every species. Each row has what it has (description sources, claims, material about it, new, set aside), and the list is filterable by name and sortable by each count; below, the higher taxa with their material counts. Each row opens its workspace.

**`/workbench/:species`** (frame A, read-only, and the context panel):

- Header: the taxon path and name; the preferred source shown, with no switch (step 5); the external references row (below).
- Navigator: Entry (Names & status, Range, Notes); Traits, the parts tree from `Vocabulary.tree/0` with each character's marker: ● Oak Compendium has a claim (none yet), ◐ only other sources' claims, ○ nothing, and a part marked ◐ when a description field shows there; filter all or empty. Also: Hybrids n, Material n · n new, Photos n (a link to the public page). Look-alikes, sections and open questions are left out until their steps; the problems list says none yet.
- Context panel, following the selection. A character: its claims, grouped by value so many sources don't swamp the panel (the spreadsheet's works are fact extractions, there for comparison more than attribution; Jeff, 2026-12-02): one row per distinct value as written with how many sources give it, the sources named on expand, and "n say the same" collapsed; Jeff's own sources' claims first. Each claim on expand: source, value as written, parsed values, page, quote and URL when set. Then the part's claims on its other characters, collapsed; then descriptions (section 4); then material linked to this character, then to its part, then "n more on <species>" one click away, with filters for set aside, role (about or mentions) and a keyword. Each item shows its key, kind, date, observation link, location, Jeff's ID and the text, with its duplicates folded under it. A part shows all of that for the part. The entry items show names and status (from `Species`), each source's range field, each source's miscellaneous field, all material, and hybrids.

**`/workbench/taxa/*path`**: the taxon's path, its `content` (the site's prose, read-only), the species in it (each opens its workspace), and its material (about the taxon), with the same filters.

**The palette (frame E):** `S` outside a text field opens it from any workbench page. One query across: go to (taxa, species, and the scoped species' characters and parts), sources say (claims' `value_as_written` and description fields), Jeff's material, and commands (the external references). A query word that is a species or taxon name scopes the rest; without one, the current species, or everything on the index. The other words must all match, case-insensitive, LIKE with ESCAPE (D1, so `%` and `_` in a query match themselves). Each group shows its first 8 and its total. Enter goes there; Shift+Enter shows it in the context panel without leaving.

**Keys:** one JS hook, `WorkbenchKeys`, on the workbench root (no inline script, W4). Outside a text field and with no modifier held (the browser keeps ⌘K): `S` palette, `?` the key list, `↑`/`↓` and `j`/`k` move in the navigator, `Enter` selects. `Esc` leaves a field, closes the palette or the key list, or clears the selection. The `?` list is rendered from the same table the hook uses. The rest of the scheme stays open, as the plan says.

**External references** (Jeff, 2026-12-02; patterns checked on *nigra* and *montana*): one function in `OaksWeb.Workbench` builds the header row and the palette's commands from the species' name, in this order. `{name}` is the binomial with a space between the words, URL-encoded as each pattern shows.

| Reference | URL |
|---|---|
| iNaturalist | `https://www.inaturalist.org/taxa/Quercus-{epithet}` |
| POWO | `https://powo.science.kew.org/results?q=Quercus%20{epithet}` |
| GBIF | `https://www.gbif.org/taxon/search?q=quercus+{epithet}` |
| BHL | `https://www.biodiversitylibrary.org/name/Quercus_{epithet}` |
| Google Scholar | `https://scholar.google.com/scholar?q=%22Quercus+{epithet}%22` |
| BONAP county map | `http://bonap.net/MapGallery/County/Quercus%20{epithet}.png` |
| Flora of North America | `https://floranorthamerica.org/Quercus_{epithet}` |
| Weakley FSUS | `https://fsus.ncbg.unc.edu/main.php?pg=show-taxon.php&plantname=Quercus+{epithet}` |
| USDA PLANTS | the species' stored link (`external_links`, by its symbol; 102 species) |
| FEIS | the species' stored link (32 species) |
| SEINet | `https://swbiodiversity.org/seinet/taxa/index.php?taxon=Quercus%20{epithet}` |
| SERNEC | `https://sernecportal.org/portal/taxa/index.php?taxon=Quercus%20{epithet}` |
| iDigBio | `https://idigbio.gbif.us/occurrence/search?q=quercus+{epithet}` |
| Go Botany | `https://gobotany.nativeplanttrust.org/species/quercus/{epithet}/` (New England species only; it 404s elsewhere) |
| Jepson eFlora | `https://ucjeps.berkeley.edu/eflora/search_eflora.php?name=Quercus+{epithet}` (California) |
| Oaks of the World | the species' Oaks of the World `species_sources.url`, already on the current domain (`https://oaksoftheworld.fr/quercus_{epithet}.htm`) |

Dropped by Jeff: IUCN Red List and NatureServe. Parked: OakNames. Hybrids use the epithet as stored (`x-` forms to be checked per site when hybrids come up). Go Botany and Jepson are regional: v1 shows them in a "Regional" group for every species, and they can be limited by range once range claims exist.

## 6. Privacy

Material never reaches a public route, the public API or the private API in step 1. Only the workbench (`Oaks.Workbench` and `OaksWeb.Workbench.*`) reads material; `Species.delete_changeset/1` and `Taxonomy.taxon_usage/1` ask `Materials.linked?/1` whether anything points at a species or taxon, and the import writes material through its tables and `Materials.validate_duplicate_of/1`. `Search`, `Stats`, the API serializers and every public LiveView don't call `Oaks.Materials`. No route serves material through the private API. The import is the one private-API route that takes it: a body that names `materials` or `material_links` needs the `materials:read` scope as well as `packages:submit`, and its report shows those tables' new values only, never their stored ones (`from`), so a dry run can't read material back. A material's private fields are redacted from `inspect`, so a crash report or log line never shows them.

**The router walk** (`test/oaks_web/material_privacy_test.exs`) proves it. It builds a world from fixtures: a species, a taxon, a source, an article, and a material whose text, location and Jeff's ID carry a unique marker, linked about the species, the taxon and a character. It then takes every GET route from `Phoenix.Router.routes(OaksWeb.Router)`, fills its parameters from that world (`:name`, `*path`, `:id`, `:slug`, `:level`, …) and requests it, logged out and logged in, with the marker also as `q` on the search routes and with the public API flag on. Live routes are rendered connected (`live/2`), not only statically. No response outside `/workbench` may contain the marker; every `/workbench` route redirects to the login page when logged out, and contains the marker when logged in (proof the marker would be seen). A route with a parameter the walk can't fill fails the test, so a new route is never skipped silently. Dev-only routes are walked too.

## 7. Tests

Fixtures per new context, building through the context's create functions with unique names and keys: `Oaks.VocabularyFixtures` (`part_fixture`, `property_fixture`, `character_fixture`, `term_fixture`), `Oaks.ClaimsFixtures` (`claim_fixture`, `claim_value_fixture`) and `Oaks.MaterialsFixtures` (`material_fixture`, `material_link_fixture`); `source_fixture/1` defaults a kind. No test reads seed rows (T1). Context create functions exist for the fixtures even though no UI calls them yet.

- **Migrations:** rehearsed on a fresh production copy; the sources migration's checks (every source has a kind; authored filled where a year is) hold there and on the empty test database.
- **Sources:** kind required and in the list; at most one `oak_compendium` and one `jeff_research`; `PartialDate` round-trips (port gallformers' tests); the source form saves kind and authored.
- **Vocabulary:** key format and immutability; parts unique by parent and name, root parts included; characters unique by part and label but not by part × property; a mapping's term must belong to its property; `tree/0` orders parts and characters by position.
- **Claims:** each named CHECK as a changeset error, not a raise: trait needs a character, one kind of value per row, measure order, relative value and parent together, certainty range; `validate_value/1`: a term of another property, a measure on a categorical character, a non-integer count, a missing unit are refused; a species with claims can't be deleted.
- **Materials:** exactly one subject; not both part and character; a duplicate link (with NULL columns) is a changeset error; text is stored untrimmed; a species or taxon with links can't be deleted.
- **Import:** each new table accepts creates and `$find` updates; refs across the new tables in processing order; the prepare hooks run; a CHECK violation is a record error in the dry-run report; a small body with vocabulary, sources, claims, values, materials and links dry-runs, applies, and is `already_applied` when re-sent.
- **Workbench read models:** `Fields` puts each old field where section 4 says; a character's context lists its claims, its part's other claims, its part's descriptions and its material in that order, with set-aside material apart; a taxon's workspace lists only its own material; `lookup/2` scopes by a name word, ANDs the rest, escapes `%` and `_`, and never returns material outside its scope.
- **LiveViews:** every workbench route redirects when logged out; a species page renders the navigator with markers, `?c=` selects a character and shows its claims, descriptions and material; `S` opens the palette and `?` the key list (driven with `render_hook`).
- **Privacy:** the router walk (section 6).

## 8. Pull requests

Four PRs to main, each deployable and useful on its own; a load runs after its PR is deployed. Each runs `make done-checks`, updates docs/import.md, the architecture README and rules.md's S1 baseline for what it adds, and is sized Medium under AGENTS.md: the wireframes are the approved design and the workbench is exempt from the design system (open point 9).

1. **Sources and vocabulary.** `Oaks.PartialDate`, sources' kind and authored date (migration, changeset, form, seeds, fixture), the vocabulary tables, `Oaks.Vocabulary`, their import tables. Done when the migration is rehearsed and deployed and Jeff has read and applied `workbench-vocabulary-1` (24 parts, 34 properties, 75 characters, its terms and 2 mappings).
2. **The workbench, reading.** `UserAuth`'s `:require_authenticated`, the routes, layout and live session, `Oaks.Workbench` and `Workbench.Fields`, the index, species and taxon pages with descriptions in place, the palette over taxa, characters and descriptions, the keys, the external references slot. Done when Jeff can open *nigra* and *montana*, walk their parts and see every source's description where it belongs, and find a description with the palette.
3. **Material.** The material tables, `Oaks.Materials`, their import tables, the delete checks in `Species` and `Taxonomy`, material in the context panel, taxon pages, index counts and palette, and the router walk. Done when the router walk passes, Jeff has read and applied `workbench-material-1` with the counts in section 3, and *nigra*'s material shows by part and character.
4. **Claims and the spreadsheet.** The claims tables, `Oaks.Claims`, their import tables, claims in the context panel, navigator markers and palette. Done when Jeff has read and applied `workbench-sheet-1` (12 sources created, 2 found, 403 claims, 167 values), and the plan's step 1 is done: Jeff can open *nigra* and *montana*, walk their characters, and see every source's words and his material for each; the palette finds a character, a source's words or a material item; and the router walk shows no public route returns material.

## 9. Settled with Jeff (2026-12-02)

1. Material Jeff never sorted loads as `unreviewed`: in each species' material, never in the inbox.
2. The noise rows load set aside by rule, since the keyword filter was crude; nothing of his is lost.
3. Material aimed only at articles gets no link in step 1 and is found by the palette; links to articles come later.
4. The 11 new works load with titles only. Sources must not swamp the screens: the context panel groups claims by value and names sources on expand.
5. His research source is "Jeff Clark (field research)".
6. `source_type` and `year` are dropped once nothing reads them (housekeeping, not Jeff's call).
7. Deleting a species or taxon with claims or material is refused; deletion is for mistakes.
8. All 75 characters load now.
9. The UI PR is Medium.
10. The spreadsheet's free-text columns: Margins uses standard margin terms (vocabulary seed); cup shapes such as turbinate will fall out of the data, so values wait for normalization as the table says.
11. A character carries its own unit, overriding its property's: bud length, petiole length, cup depth, cup diameter and twig diameter in mm; leaf length and width, nut length and width and peduncle length in cm (Jeff, 2026-12-04).
12. Timing has no seed terms: relative timing ("2 weeks later than *laurifolia*") is a distinction or a note, not a term (Jeff, 2026-12-04).
