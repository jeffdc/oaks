# Source extraction

How a source's prose becomes claims: a general, repeatable tool Jeff runs with an agent, outside the app, for every source he has and every new one he gets. Planned with Jeff on 2026-12-09. **Status:** draft; built on the integration branch `workbench-2` with the [editing move](workbench-editing-plan.md), deployed together.

Entering a source means extracting its facts into claims ([species model](species-model.md), Jeff, 2026-12-08). The first sources through it are those whose prose the site already holds (Oaks of the World, Sibley, Sargent) and the spreadsheet cells whose words the step 1 load couldn't parse. The public site keeps showing a source's text until a species' facts replace it.

## Decided (Jeff, 2026-12-09)

- **General and repeatable, not a one-off.** The same tool takes any new source Jeff gets: a book, a flora, a paper, a website.
- **Outside the app, provider agnostic.** The tool is a runbook any agent can follow (Claude Code, Codex, OpenCode or another), with plain scripts beside it; nothing in it is specific to one provider. It reads a fresh production copy and writes through the import (`POST /api/private/v1/import`), dry run first, as every load does. The app makes no LLM calls.
- **Code first, then an agent.** Code splits a source's text into clauses and parses what it can (measures, wordings already mapped to terms); an agent maps the rest to characters and terms. Every wording Jeff accepts becomes a term mapping, so each source leaves less to the agent for the next.
- **An extracted claim is marked unchecked** until Jeff checks it: a column on the claim says how it was made and when Jeff checked it. A claim is checked by the workbench's check key (one claim, or all of a species' claims from one source), by Jeff editing it, or by being in a batch's sample when it applies.
- **Each batch** is about 50 species; Jeff reads every claim of 5 whole species, beside the source's text and the clauses left unextracted, before it applies.
- **Order:** a pilot, then North America first, then the rest of the world.
- **A clause that fits no character** is grouped by theme into proposed characters and terms, which Jeff approves before any claim is proposed on them. What he turns down stays unextracted and is listed, never silently dropped.
- **An existing claim wins.** Where a source already has a claim on a species and character (the spreadsheet load gave Oaks of the World 54 on 4 species), the extraction leaves it and lists any value that differs.
- **Not extracted for now:** range text (it waits for the place scheme, [Ranges and maps](ranges-and-maps.md)); Oaks of the World's miscellaneous field, apart from an occasional trait-like clause (placement and synonymy come from iNat, and hybrid parentage waits for [Taxonomy](taxonomy.md)'s parentage); Jeff's own prose as Oak Compendium conclusions (those are made in the workbench).
- **Jeff's own prose is extracted as his research source's claims** (Jeff, 2026-12-09, revisiting "not now"): his Oak Compendium sections that are his words (not flagged as agent text) are read like any source, and their facts become claims of his research source, which his conclusions then use or cite in the workbench. No conclusion is made by extraction. It starts with the pilot's species.
- **The spreadsheet's 236 claims with words but no values** go through the pilot: values for each claim's own character, and new claims of the same work for the other characters a cell describes, each quoting the cell. The existing claims' words don't change.
- **Oaks of the World's bark, twigs and buds** are restored to the site's text, then extracted like the rest (below).
- **Existing claims count as checked:** the spreadsheet's (Jeff transcribed them) and every claim made in the workbench. A claim the extraction gives new values (the 236) is unchecked until he checks it again.
- **The tool lives in the repo** at `tools/extract/`.
- **The vocabulary and existing claims** are read from a fresh production copy restored with litestream into a scratch path, as the step 1 and 2 loads did.

## The sources today

From a production copy, 2026-12-09:

| Source | Species | Fields with text |
|---|---|---|
| Oaks of the World | 514 | range 504, leaves 451 (about 400 characters each), growth habit 430, fruits 423, flowers 312, habitat 280, miscellaneous 478; bark, twigs and buds 490, lost (below) |
| The Sibley Guide to Trees | 47 | short bullets in every field, in inches |
| Sargent (Botanical Gazette) | 1 | one entry |
| The spreadsheet's 13 works | 4 | 236 claims with words but no values, most on leaf lower-surface vestiture, margin and shape, and acorn cup and nut shape |

Oaks of the World's fields are semicolon clauses, close to structured. Sibley's are short phrases. The spreadsheet's cells often describe several characters at once (a twig color cell that also gives vestiture and diameter).

**The lost field.** Oaks of the World's pages have a "Bark, twigs and buds" row. Its label holds a line break, which the scraper's `extract_table_data` reads as "bark, twigs andbuds", so the lookup for "bark, twigs and" never matched and the 2025-12 import carried none of it. The cached pages (`tmp/scraper/html_cache/`, 2025-12) hold it for 490 species, about 81,000 characters. The fix: the scraper's label bug, then an import that writes each species' text into the site's `bark`, `twigs` and `buds` fields for Oaks of the World, split by clause on its leading word (a clause with none, such as one on branches, goes with the one before it). The import is dry-run first like any other.

## The tool

`tools/extract/` in the repo: a runbook (`README.md`) an agent follows step by step, and Python scripts for the steps that are code, as the step 1 and 2 load scripts were. A run's working files live outside git in `compendium-notes/extractions/<source>/`, since a source's text may be under copyright and Jeff's notes are private.

A run, for one source:

1. **Ingest.** An adapter for the source's form turns its text into passages (`passages.jsonl`): species, field or section, the text verbatim, and where it came from (page, URL). Adapters to start: the site's `species_sources` text, a cached web scrape, claims' words (the spreadsheet cells), and plain text Jeff pastes or exports from a PDF. A new kind of source adds an adapter; everything after this step is the same for every source.
2. **Read.** From a fresh production copy: the vocabulary (parts, properties, characters, terms, term mappings) and the source's existing claims.
3. **Split and parse (code).** Passages into clauses, with the source's settings (separator, units such as Sibley's inches); measures parsed as the import expects ("(2)3–4(5)", "10-20 x 5-10 cm" as length and width); wordings matched against term mappings.
4. **Map (agent).** For each clause code couldn't place: its character, values and qualifier tags; or no character, with a theme; or not a trait. The agent's input and output are files with a fixed JSON format (`clauses.jsonl` in, `mappings.jsonl` out), so any agent can do it, and a run can be resumed or redone by part.
5. **Vocabulary.** The themes with no character, and wordings with no term, go to Jeff as a proposal. What he approves loads through the import (parts, properties, characters, terms, term mappings); then step 3 runs again for the clauses they cover.
6. **Claims.** One import package per batch: claims with the clause as `value_as_written` and the passage as the quote, their values and tags, made by code or agent, unchecked. Its dry run, and a review sheet: counts, the 5 sample species in full beside their source text, the clauses left unextracted with why, and the clashes with existing claims. Jeff reads it; the package applies with the sample's claims marked checked.
7. **The ledger.** Per source, what each passage yielded and what it left, so a run can be repeated, extended or picked up later without making a claim twice (the import's `$find` on source, species and character keeps it idempotent).

## In the app: the checked mark (one PR)

Build spec, drafted 2026-12-09 against the code on main.

**Schema.** A migration adds two columns to `claims`:

- `made_by`, text, not null, one of `jeff` (typed in the workbench, or transcribed by him, as the spreadsheet was), `code` (parsed by the tool's scripts) or `agent` (mapped by an agent), enforced by a CHECK named `claims_made_by`.
- `checked_at`, a UTC datetime, null while unchecked.

Every existing claim is Jeff's (typed in the workbench, or the spreadsheet he transcribed): the migration sets `made_by` to `jeff` and `checked_at` to its `inserted_at` (Jeff, 2026-12-09). This moves no data into a new meaning, so it belongs in the migration.

**`Oaks.Claims`.**

- `Claim.changeset/2` casts both and requires `made_by`; `conclusion_changeset/2` doesn't take them from attrs.
- Claims made in the app are Jeff's and checked when made: `create_claim/2` and `ensure_conclusion/3` put `made_by: "jeff"` and `checked_at` now, whatever the attrs say. `update_claim/3` never takes either from attrs.
- An edit checks a claim: `update_claim/3`, and every value or tag write (`add_value`, `update_value`, `remove_value`, `replace_values`, `add_tag`, `remove_tag`, all through `touch/1`), set `checked_at` to now. `touch/1` does it with `updated_at`, so no write path is missed.
- `check_claim(scope, claim_id)` and `uncheck_claim(scope, claim_id)`: set or clear `checked_at` (an editor's mistake is undone by unchecking). `check_source_claims(scope, species_id, source_id)`: checks every unchecked claim of that source on that species, in one update, returning how many.
- `count_unchecked/1` for a species, by source, for the workbench's headings.

**The import.** The `claims` table accepts `made_by` (required) and `checked_at`. A package that adds values to an existing claim sets its `checked_at` to null to uncheck it (the spreadsheet's 236, Jeff 2026-12-09). docs/import.md says so under `claims`.

**The workbench** (`lib/oaks_web/live/workbench/`, its own plain UI):

- A source's claim that is unchecked shows "unchecked" and who made it (code or agent) in its header line (`Components.claim/1`); a value group (`claim_groups/1`) whose claims include an unchecked one says so in its summary, so a folded group doesn't hide it.
- Under a source's claim, beside use, cite and edit: "check" or "uncheck".
- Keys (`OaksWeb.Workbench.Keys`): `v` checks or unchecks the focused claim; `V` checks all of the focused claim's source's unchecked claims on this species. The `?` list shows both.
- The "Sources' claims" heading's note gives the unchecked count when there are any.

**Tests.** The migration's backfill; `made_by` and the CHECK; app-made claims checked and Jeff's; each edit path checking a claim; check, uncheck and check all; the import taking both fields and unchecking a claim; the workbench showing the mark and the keys acting.

Not in this PR: the problems list's count of unchecked claims ([step 5](workbench-v1-plan.md#step-5-show-it)), and any listing of unchecked claims across species.

## Steps

1. **The checked mark** in the app (above).
2. **The lost field:** the scraper fix, and the import restoring Oaks of the World's bark, twigs and buds to the site's text.
3. **The tool, built on the pilot:** *nigra*, *montana*, *phellos*, *laurifolia*, *hemisphaerica*, *imbricaria*, *alba*, *rubra*, *velutina*, *falcata*, *macrocarpa* and *michauxii*, with Oaks of the World, Sibley and the spreadsheet's 236 cells. Its vocabulary round, then its claims, checked as any batch.
4. **North America,** in batches of about 50, Oaks of the World and Sibley together.
5. **The rest of the world,** and Sargent's one entry.
6. **New sources** as Jeff gets them, each with its adapter if it needs a new one.

## Open

- **Whether a source's original text is kept** once its facts are extracted: decided per source when its extraction is done (Jeff wants more discussion).
