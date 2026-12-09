# Workbench v1

The plan for the first version of Jeff's [species workbench](workbench.md), on the [species model](species-model.md). Approved by Jeff on 2026-12-02. **Status (2026-12-09):** steps 0, 1 and 2 are built and deployed (#62, #63), and their loads applied in production: the vocabulary (24 parts, 34 properties, 75 characters, 174 terms), Jeff's material (5,371 materials, 8,833 links), the spreadsheet (403 claims, 167 values, 12 new sources) and Oak Compendium's text (319 sections, 178 flagged as agent text). Jeff works in it in production from here; the integration branch is retired, and usability fixes go to main as small PRs. Next: step 3 (comparisons), with the [source extraction](source-extraction-plan.md) beside it. v1 is expected to be wrong in ways only daily use will show, so it is built as usable steps, each something Jeff uses on real data, and changed as he learns what he needs (Jeff: "until I use it I will not really know for sure").

## Decisions

- **In the app, editor-only,** under its own routes (`/workbench/…`), behind the login like every editing page. Its UI is simple and plain, as in the wireframes (`compendium-notes/workbench-session/wireframes.html`, local); it does not follow the public site's design system or component library (Jeff, 2026-12-02: function over form). Its own few components live with it.
- **Built against today's tables** (Claude's call, delegated by Jeff 2026-12-02; reasoning below).
- **Architecture groundwork's PR 6** (dropping the old columns) goes first (done: #60, 2026-12-02); the rule triage can run beside v1.
- **Built on an integration branch, deployed at the end of step 2** (Jeff, 2026-12-07): every piece is built on its own branch from `workbench` and merged back after its reuse review and `make done-checks`; `workbench` takes main in by merge, never rebase, and Jeff previews it locally (`make dev BRANCH=workbench PORT=4460` on a fresh production copy). One PR to main once Jeff can read and write, at the end of step 2: until then anything entered in the local preview is not real work. Each load is rehearsed locally as its piece lands and runs against production after the deploy, dry-run first as always.
- **Keyboard first:** outside a text field single keys are commands (S searches, as in gallformers), `Esc` leaves a field, `?` lists the keys. The full scheme is worked out in step 1 and grows with each step.
- **Every load is an import,** dry run first, and Jeff reads the report before it applies. Schema changes are migrations.
- **Material is private:** no public route or API returns it, and a test walks the router to prove it.

### Why build against today's tables

The Taxonomy phase will make species and higher taxa one tree of taxa. v1 doesn't wait for it:

- Most of v1's new data is about species only: claims (traits, measures, range places) and comparisons point at `species`. Only sections, material links and open questions can be about a higher taxon too; they carry a species key or a taxon key, exactly one, enforced by a CHECK.
- When Taxonomy lands, each of those keys is repointed by one migration that maps a species to its new taxon row, the same mapping Taxonomy needs anyway for `images`, `names` and `species_sources`. It is mechanical: a few more tables in a move that has to happen regardless.
- Doing Taxonomy first would put the name parsing, the infraspecific ranks and the iNat sync ahead of any workbench use, which delays the learning v1 is for. A taxon iNat lacks (*Q. hemisphaerica* × *Q. laevis*) is a species row today, as any hybrid is.

## Step 0: groundwork

- **PR 6, the old columns dropped:** done, #60, deployed 2026-12-02.
- **The workbench's exemption, written down:** AGENTS.md, docs/COMPONENTS.md and rules.md say the workbench (`lib/oaks_web/live/workbench/` and its components) is exempt from the component-library rule and the public design system, and `OaksWeb.Conformance` skips its files. Everything else (contexts, Boundary-style layering, tests, the reuse review) applies as usual.
- **The rule triage** runs beside the steps, its small PRs batched.

## Step 1: read it

Build spec: [workbench-v1-step1.md](workbench-v1-step1.md) (draft, 2026-12-02).

The workspace, read-only, on real data: frames A (navigator, context panel) and E (lookup) of the wireframes. Jeff uses it for his daily lookups from the first deploy.

**Schema:**

- `sources` gains a `kind` and an authored partial date (port gallformers' `PartialDate`), and the spreadsheet's 13 works and Jeff's research data become sources. Oak Compendium is the existing source 3.
- **Vocabulary:** `parts` (a tree), `properties` (kind: categorical, measure, count, presence; unit), `characters` (part × property, label, order), `terms` (per property) and `term_mappings`. Seeded small by import from Jeff's note (2026-12-01) and the spreadsheet's 17 columns (draft: [vocabulary-seed.md](vocabulary-seed.md)); Jeff adds to it from the workbench as he goes. It makes no eastern North American or red/white oak assumptions.
- **Claims:** `claims` (source, species, kind, character, value as written, quote, page, URL, date stated) and `claim_values` (a term, or a measure (abs min) min–max (abs max) with its unit, or a value relative to a hybrid's parents), with `value_tags` as rows (loose qualifier tags, D4: never JSON). Oak Compendium's claims carry a note and how sure Jeff is; their citations come in step 2.
- **Material:** `materials` (kind, verbatim text, date, URL, iNat observation id, authorship, set aside, duplicate group, triage state) and `material_links` (material; species or taxon; role: about, mentions, compares; optional character).

**Loads (imports):**

1. Jeff's snippets (`compendium-notes/data/snippets.jsonl`, the 4,111 signal texts) as material, with his 2026-11 decisions carried onto the originals: links from his kept cards' destinations and fields, set-aside from cards he dropped (after his conflict calls), rescues, and his review notes and contradiction calls as material of kind review note.
2. The spreadsheet's 4 literature sheets as claims of its 13 works (Excel date cells decoded), and Jeff's lobe and secondary-vein counts as claims of his research source.
3. Sources' descriptions are not copied: the workbench reads today's `species_sources` text as each source's description claims, by field, until the site moves off it.

**UI:** `/workbench` (a species list with what each has), `/workbench/:species` (navigator, a character's sources and material in the context panel, the problems list empty for now), `/workbench/taxa/:path` for higher taxa (their material), the palette (`S`), and the external references (the list and URL patterns are in the [step 1 spec](workbench-v1-step1.md#5-liveviews-and-routes)).

**Done when** Jeff can open *nigra* and *montana*, walk their characters, and see every source's words and his material for each; the palette finds a character, a source's words or a material item; and a test shows no public route returns material.

## Step 2: write it

Frames A (the trait editor) and F (writing).

Decided (Jeff, 2026-12-08):

- **Save on edit:** every change is stored as it is made; there is no save button, change set or publish step.
- **Prose is Markdown,** rendered with the site's existing sanitized Markdown.
- **Citations belong to the section** (or the claim), not to a spot in a sentence: a field guide lists its references at the back rather than citing every statement as an academic book does.
- **Vocabulary grows in the trait editor:** a value that isn't a term yet can be added there and then.
- **Certainty** is sure, probable, tentative or unconfirmed.
- **Every source is facts, cited from Oak Compendium only** (Jeff, 2026-12-08): entering a source means extracting its facts into claims, which are editable in the workbench; Jeff's prose is the only prose, and it and his conclusions cite other sources' claims, his material or observations, never the reverse. Sources' existing prose (`species_sources`) is input to extract from. Its extraction is planned in [source-extraction-plan.md](source-extraction-plan.md) (2026-12-09): a general tool, outside the app, for these sources and every new one; whether the original text is kept once extracted is open. The public site keeps showing it until a species' facts replace it.
- **Editing moves to the workbench:** Oak Compendium's prose is edited only there once its sections load, and in general all editing moves there over time; the public site's edit forms retire as the workbench covers them. Scheduled in [workbench-editing-plan.md](workbench-editing-plan.md) (2026-12-09): the species record, sources' site text, taxa and sources move; photos and articles stay on the site for now.

- Oak Compendium claims are created and edited in the trait editor: values, tags, note, how sure, citations. "Use" copies a source's value in; "cite" adds a citation.
- `citations`: one table, each row citing from exactly one claim, distinction or section to exactly one claim, material passage (with its span) or observation, enforced by CHECKs.
- `sections` (source, species or taxon, Markdown text, provenance) and `section_tags`; the writing view with the fact sheet, `@` to add a citation to the section, and pinning.
- **Load:** today's Oak Compendium text (`species_sources`, source 3, and the 12 higher taxa's `content`) as Oak Compendium sections, one per field, tagged with the field's name, provenance "site text, 2026-11", shown as drafts. Jeff's × *fontana* edit (Laughlin's description) is marked as his, not agent text. The site keeps showing them as today.
- Jeff's view over time: his research source's dated claims and material for the character, beside the conclusion.

Build spec: [workbench-v1-step2.md](workbench-v1-step2.md) (draft, 2026-12-08).

**Done when** Jeff has written *nigra*'s traits and a section with citations, and they survive a reload.

**Then a usability round, before the deploy.** Step 1 is of little use to Jeff without editing, so step 2 is where he first works in the workbench, in the local preview on a fresh production copy. He expects changes once he does: a round of usability fixes on `workbench`, as many small PRs as it takes, until he is ready to work in it daily. Only then does `workbench` go to main as one PR. Anything entered in the preview during the round is practice, not real work. After the deploy the production loads run, each dry-run first for Jeff to read: material, the spreadsheet and the Oak Compendium drafts.

**Order after the deploy of steps 0–2** (Jeff, 2026-12-09): the [editing move](workbench-editing-plan.md) and the [source extraction](source-extraction-plan.md) are built on `workbench-2`, then step 5's public side (preview, the switch, the species page showing Oak Compendium), and `workbench-2` ships only once Jeff has judged that on real data. Steps 3 and 4, and step 5's open questions and problems list, follow the ship.

## Step 3: comparisons

Frame B. `comparisons` (source, species A, species B, unordered and unique per source) and `distinctions` (character or free aspect, each side's state, reliability, conditions, note, order; cited as in step 2). The look-alikes list, the comparison editor reachable from both species, and the check of each distinction against both species' own claims.

**Done when** a comparison made on *phellos* shows and edits the same on *imbricaria*, and a distinction that disagrees with a species' own trait is flagged.

## Step 4: the inbox

Frame C. A daily Oban job fetches Jeff's new iNat comments and ID remarks (`Oaks.INaturalist`, from his last sync) into material, new; capture by iNat URL and typed notes; the triage screen with suggested links (named taxa, his ID, similar earlier links), the notice when a text contradicts one of his conclusions, and one key per decision, undoable. "Make a claim" turns a selected passage into a claim of his research source.

**Done when** a comment Jeff writes on iNat in the morning is in his inbox the next day, and triaging 20 items takes a few minutes.

## Step 5: show it

- **Open questions** (`open_questions`, their taxa, characters or comparisons, evidence for and against).
- **The problems list:** the checks in the [species model](species-model.md#checks-the-workbench-keeps-its-problems-list), per taxon and across all.
- **Preview and the switch:** the public species page shows Oak Compendium's claims and sections for a species whose preferred source is Oak Compendium (today's `is_preferred`), in a plain rendering of the intermediate page; Jeff previews it from the workbench, then switches. The full taxon page design stays with Taxon pages.

**Done when** Jeff has switched one species to Oak Compendium and its public page shows his entry.

## What this does to the Facts plan

Approved with the plan (Jeff, 2026-12-02), and reflected in the [README](README.md) and the phase docs.

- **Replaced by v1:** Sources and facts core (former phase 5): claims, citations and sources here, without standings or conflict records. Material and observations (former 7): material in steps 1 and 4; observation roles beyond exemplar photos wait for use. Traits and fact review (former 8): the vocabulary grows in use; there is no review queue, since using or citing a claim is how Jeff takes it up. Authoring editor (former 9): steps 2 and 5.
- **Still ahead, after v1:** Taxonomy (6), which repoints v1's species keys; Taxon pages (7); ID tool (8); Ranges and maps (9).
- **Agents' part:** extracting claims from sources' text through the import, dry run first: the [source extraction](source-extraction-plan.md) tool. Not needed for v1 to be useful.

## Open

- The keyboard scheme in full (step 1).
- Whether the daily sync also brings in Jeff's observations' photos as candidate exemplars (step 4).
- A larger design pass on the workbench index page (Jeff, 2026-12-07); step 1 ships a stopgap: recently opened, then the species he has worked on (Oak Compendium text, claims of his own sources, or material about it), with a toggle for all.
