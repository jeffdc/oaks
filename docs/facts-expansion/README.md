# Facts expansion

Jeff's own data and prose for every oak, built from his research and shown with it, edited in his workbench and shown through the new design. This doc is the overview: goals, settled decisions, the order of the phases and where each stands. Each phase has its own doc in this folder, holding what is known and decided so far and what is still to be worked out; it gains detail, in the style of [species-photos-plan.md](../species-photos-plan.md), when the phase starts.

**The turn of 2026-11-29 to 2026-12-02.** A design session for Jeff's [species workbench](workbench.md) reworked the model ([species-model.md](species-model.md); decisions in [decisions.md](../architecture/decisions.md)). Everything is a claim with a source; research (what every source says, never resolved) and Jeff's conclusions (Oak Compendium's claims) are two layers; comparisons are their own kind; there is no standing, conflict queue, publishing or versioning system. The workbench is built first, as [Workbench v1](workbench-v1-plan.md), which replaces the former phases Sources and facts core, Material and observations, Traits and fact review, and Authoring editor (Jeff, 2026-12-02).

## Goals

- **Who it's for.** Oak identifiers first (mostly iNaturalist identifiers, at a desk beside an iNat tab or on a phone under a tree), botanists and researchers second. Jeff is the only editor.
- **What it is.** The reference for telling oaks and their hybrids apart: one field identifier's tested knowledge, every claim traceable to his observations or to cited literature. North America first; the rest of the world stays a reference catalog until later. iNaturalist is the taxonomic backbone.
- **Jeff's data, front and centre.** Each species shows Jeff's entry (Oak Compendium's traits, comparisons and prose) once he switches it over, and a preferred source until then; his research stands behind it, public as far as possible. A printed field guide built from his data and prose is the long-term goal.
- **Jeff's words.** Oak Compendium prose is Jeff's. Agents find his material, assemble it verbatim with sources, and propose claims with the quote behind each; they don't write his prose. Text may come in through the import like any other data.
- **No hand SQL.** Every change goes through the app or the one import endpoint (every import is dry-run first, and Jeff reads the dry-run report before it applies). Hand-run SQL over Fly is designed out. There is no audit log or undo.
- **The look.** DESIGN.md and the prototypes in `design/prototype/` are the reference for every public page. Jeff's own tooling (the workbench) is function over form and exempt.

Done when:

- Jeff works daily in the workbench: his material comes in and is triaged, and he writes each species' traits, comparisons and prose with his research at hand.
- Taxa, names, hybrids, varieties and synonyms live in the new taxonomy model, linked to iNat, with Jeff's departures.
- The public site runs on the new design: taxon pages with Jeff's entries, comparisons, hybrids, the ID tool, ranges.
- Every data change goes through the app or the import endpoint after a dry run; no SQL over fly ssh.

## Phases

| # | Phase | Needs | Status | Doc |
|---|---|---|---|---|
| 1 | Foundations | | Done | below |
| 2 | Site shell and design system | 1 | Done | below |
| 3 | Polish | 2 | Done | [polish.md](polish.md) |
| 4 | Architecture groundwork | 1 | In progress: PRs 1–6 done (PR 6, #60, was Workbench v1's step 0); the rule triage runs beside v1 | [architecture-groundwork.md](architecture-groundwork.md) |
| 5 | Workbench v1 | 4 (PR 6) | Steps 0–2 built and deployed (#62, #63), their loads applied, 2026-12-09; step 3 next | [workbench-v1-plan.md](workbench-v1-plan.md), from the [design session](workbench.md) and the [species model](species-model.md) |
| 6 | Taxonomy | 5 | Not started | [taxonomy.md](taxonomy.md) |
| 7 | Taxon pages | 2, 5, 6 | Not started; an intermediate species page is built | [taxon-pages.md](taxon-pages.md) |
| 8 | ID tool | 2, 5 | Not started | [id-tool.md](id-tool.md) |
| 9 | Ranges and maps | 2, 6 | Not started | [ranges-and-maps.md](ranges-and-maps.md) |

Replaced by Workbench v1 (2026-12-02), their docs kept as pointers: [Sources and facts core](sources-and-facts.md), [Material and observations](material-and-observations.md), [Traits and fact review](traits-and-fact-review.md), [Authoring editor](authoring-editor.md).

**Foundations (done).** Safe ground for everything after: editor login with password and TOTP, scoped agent tokens and the private API, the import endpoint with its dry-run token ([docs/import.md](../import.md)), and tests that build their own data instead of depending on seed counts. Nothing user-visible changed.

**Site shell and design system (done).** DESIGN.md in Phoenix: tokens, type, core components and layout, with Impeccable's detector clean on them. The component library and `/dev/components` came from here.

**Work done outside the phases.** The [species photos plan](../species-photos-plan.md) (PR #15, #17) built exemplar photos imported from iNat observations and an intermediate species page on today's data (a step towards Taxon pages, to be revisited on the new model).

## Why this order

Foundations first: nothing else should write data until Jeff logs in properly and bulk changes come through the import endpoint. Architecture groundwork next, before any other new work (Jeff, 2026-11-26). Then the workbench: synthesizing Jeff's research into his entries is the hardest part of the whole endeavour, and only daily use of a tool will show what he needs, so it comes before anything shown to the public (Jeff, 2026-12-02). It is built on today's tables; Taxonomy then makes species and higher taxa one tree and repoints the workbench's keys. Taxon pages need Jeff's entries, the taxonomy and the shell; the ID tool needs trait claims and the shell; ranges and maps need taxa and the shell.

## Settled with Jeff (do not reopen)

- Stay on SQLite. Copy gallformers' pure modules where they fit (not its Carbonite audit log).
- **The model** ([species-model.md](species-model.md), Jeff, 2026-12-01 and 2026-12-02): everything is a claim with a source; Jeff's data is two sources, Oak Compendium (his conclusions) and his research data; sources' claims are never resolved against each other; comparisons are their own kind, between two taxa and the same from both sides; prose is any number of tagged sections; qualifiers and tags start loose and tighten; no publishing or versioning system.
- **Each species shows one source,** its preferred source, never a mix; switching a species to Oak Compendium is how Jeff's entry goes live.
- **Higher taxa are mostly text:** no inherited traits, no comparisons between groups; complexes are real taxa; material targets higher taxa where it can.
- **The workbench** lives in the app, editor-only, with a simple UI outside the public design system (Jeff, 2026-12-02).
- The public REST API (`/api/v1`) is off the air while the Facts expansion lands (Jeff, 2026-11-27). Its code stays in the tree, runs in the tests and changes with the model, with no compatibility promise; it comes back on when the model is done. The private API stays served.
- No audit log and no undo for now (Jeff, 2026-11-21). Add them later only if a need appears. Ignore any leftover mention of auditing or "audited" writes; don't implement it or raise it.
- iNaturalist is the taxonomic backbone; Jeff picks the title common name and creates taxa iNat lacks.
- North America first for traits and the ID tool.
- Varieties and subspecies are taxa with their own pages under their species.
- Agents run outside the app, with any provider (Jeff, 2026-12-09: nothing provider-specific), and submit bulk changes through one import endpoint, always as a dry run first; the app makes no LLM calls.
- No more bulk exports from iNat. The workbench's daily sync, capture and ID mode tie individual observations to the database.
- One template for every taxon page; sections show by data, not by whether Jeff has covered the taxon.
- Comparisons are a mode of the taxon page at `?vs=`, deep-linkable; the write-up reader is at `?read=`.
- Copyright: facts can't be copyrighted; anyone may use them. Jeff's prose and the entry structure are copyrighted.
- Other authors' text stays as it is today: the Sibley entries are extracted facts, and the Oaks of the World text is fine to show.
- Any source can be a source of range data.
- ID mode starts as a feature list plus a link; no saved sessions to begin with.
- A printed field guide from Jeff's data and prose is the long-term goal, and the model serves it (Jeff, 2026-11-29).

## Design references

- PRODUCT.md: product truth (users, positioning, brand commitments, principles).
- DESIGN.md (and `.impeccable/design.json`): the visual world and every settled component.
- `design/prototype/`: the taxon page set (`shumardii.html`, `compare.html`, `x-riparia.html`, `hypoleucoides.html`, `acutissima.html`, `shumardii-sources.html`) and the ID tool (`id-filter.html`, `id-hybrid.html`, `id-mode.html`, `id-intro-this-or-that.html`). Their data is illustrative. `species-today.html` is the intermediate species page. The editor prototypes (`ed-entry.html`, `ed-facts.html`, `ed-conflicts.html`) predate the workbench and are superseded by its wireframes (`compendium-notes/workbench-session/wireframes.html`, local).
- `.impeccable/surfaces/`: the surface briefs with Jeff's rules for each page (one-template rule, range overlap, no eastern bias, structured entries, key sentence as fragment).
- Public UI work uses the impeccable skill, sized as AGENTS.md says, and the component library (docs/COMPONENTS.md). The workbench doesn't.

## Moving today's data

- Jeff's notes material (`compendium-notes/`, outside git) loads as material, with his 2026-11 keep/drop sorting, rescues, contradiction calls and review notes carried onto the original texts (Workbench v1, step 1).
- The research spreadsheet (`~/Downloads/Oak Research.xlsx`) loads as claims of its 13 literature works, and Jeff's lobe and secondary-vein counts as claims of his research source (step 1). The book draft is the Scrivener project `Oaks.scriv` in Jeff's iCloud Drive; its paragraphs are already among the snippets.
- `species_sources` text stays verbatim as each source's description, read in place by the workbench; nothing is promoted to a field. Its facts are extracted into claims by the [source extraction](source-extraction-plan.md) tool, through the import.
- Today's Oak Compendium text (125 species, and 12 higher taxa's prose) loads as Oak Compendium sections, drafts, flagged where agent-assembled (step 2).
- Species rows become taxa and names in Taxonomy: hybrid names parsed (×, formula, misspellings), two-word infraspecific names become child taxa with ranks, autonyms handled, synonyms become names, the parent keys become parentage claims sourced as legacy data, and the workbench's species keys are repointed.
- Every load goes through the import endpoint: dry run first, and Jeff reads the dry-run report before it applies. Schema changes are migrations; data changes are imports. A migration may move existing data into a new shape unchanged (names resolved to keys, JSON lists into rows) with the schema change it serves; anything that changes what the data says is an import (Jeff, 2026-11-27).

## Open questions

The index of questions that cut across phases; each doc lists its own.

- **Qualifying trait values** (when, how often, on which leaves): the central unsolved problem, worked out in use, starting loose ([species model](species-model.md)).
- **Which material,** if any, is ever public.
- **OakNames** (the International Oak Society's checklist) as a source: parked until Jeff knows what he needs from it (2026-12-02).

## Other plans

Separate from this one, each in its own doc: [gallformers parity](../gallformers-parity-plan.md) (done), [search](../search-plan.md) (shaping; after Taxon pages) and the [November 2026 audit](../audit-2026-11-plan.md) (done). Work that belongs to no plan is in the [backlog](../backlog.md).
