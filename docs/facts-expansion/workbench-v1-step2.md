# Workbench v1, step 2: build spec

The build spec for step 2 ("write it") of the [Workbench v1 plan](workbench-v1-plan.md): what a coding session must build and what it must not get wrong. Written 2026-12-08 against the `workbench` branch as step 1 left it (all four PRs merged), and against Jeff's step 2 decisions of 2026-12-08 in the plan. Frames A (the trait editor) and F (writing) of the wireframes (`compendium-notes/workbench-session/wireframes.html`, local) are the design; the model is [species-model.md](species-model.md), the import protocol [docs/import.md](../import.md). Counts were computed read-only from the 2026-12-08 production copy in the worktree (`oaks.db`) and `compendium-notes/`.

Step 2 is the first step that writes from the workbench. Everything Jeff changes is stored as he makes it (no save button, change set or publish step), the rule on what is editable is section 0's, and the usability round after it will change the UI: section 9 says which pieces are expected to move and keeps each in one place.

## 0. Revised with Jeff (2026-12-08): facts from every source, citations from Oak Compendium only

This overrides anything below that disagrees, and the sections below are brought into line as they are built.

- **Every source is facts.** Jeff enters other sources' facts as well as his own: a book or paper is entered by extracting its facts into claims (its words, quote, page, date and values). Sources' claims are created, edited and deleted in the workbench like Oak Compendium's; they still belong to their source. "Only Oak Compendium is editable" and `{:error, :not_oak_compendium}` on every write are gone, and section 7's "Only Oak Compendium" tests become the citation rule's tests and sources' claim writes.
- **Citations go from Oak Compendium only.** The citing side, a claim or a section, is always Oak Compendium's; the cited side is any source's claim, a material passage or an iNat observation. A source's claim never cites anything.
- **Sections are Oak Compendium's only:** prose is Jeff's. Other sources' prose is not part of the model: it is input to extract facts from, with a rare text-only remark for a fact that fits no character (naming history and the like).
- **"Cite a source's description" (settled point 3) becomes "extract"** (PR 2): select words in a source's existing text (`species_sources`), choose the character and values, and a claim of that source is created, or the source's existing claim for that character gains the values and the words. Jeff then cites the claim from his own work.
- **Structure:** `Citations` reads `Claims` and `Sections` to check that the citing side is Oak Compendium's; `Claims` and `Sections` never call `Citations`. Every claim delete goes through `Editing.delete_claim/2`, which removes the citations to the claim and then the claim, in one transaction, after an inline warning naming them; a cited claim's delete is warned, not blocked (Jeff).
- **One claim per source, species and character** stays (the unique index): a source's several statements on one character are several values with tags in one claim.
- **PR 1 includes sources' claim writes** (through `Claim.changeset/2`; their UI is PR 2).
- **Two fixes:** the CHECK `citations_not_self` is `claim_id IS NULL OR claim_id IS NOT cited_claim_id` (a section citing a passage has both NULL); the delete-check test also covers `NO ACTION` keys (`species_sources.source_id`, `names.source_id`), which block a delete as RESTRICT does.

Left out, for their steps: comparisons and "used by comparisons" (step 3), the problems list, preview as site or book, and the preferred-source switch (step 5), and mention recognition in prose (later). Nothing public reads sections, citations or Oak Compendium's new claims in step 2; the site keeps showing `species_sources`.

## 1. Schema

Rules for every migration, as in step 1: self-contained SQL, no app modules; raises unless its own structural checks hold; `PRAGMA foreign_key_check` empty at the end; rehearsed on a fresh production copy before merge. Every CHECK is named and null-safe (`IS`, `IS NOT`, and `(x IS NOT NULL) + (y IS NOT NULL) = 1` for "exactly one of"); unique keys over nullable columns are named expression indexes with `COALESCE`, declared with `unique_constraint(name: ...)`. One migration creates all three tables, `sections` first, since `citations` points at it.

### `sections` and `section_tags` (owned by `Oaks.Sections`)

| Table | Columns | Keys and checks |
|---|---|---|
| `sections` | `id`, `source_id` → sources RESTRICT NOT NULL, `species_id` → species RESTRICT, `taxon_id` → taxa RESTRICT, `text` TEXT NOT NULL DEFAULT '' (Markdown), `position` INTEGER NOT NULL, `provenance` TEXT NOT NULL, `agent_text` BOOLEAN NOT NULL DEFAULT false, `external_key` TEXT, `lock_version` INTEGER NOT NULL DEFAULT 1, `inserted_at`, `updated_at` | `sections_subject`: exactly one of `species_id`, `taxon_id`. `sections_provenance`: `IN ('typed','from_material','imported','site_text_2026_11','agent_assembled')`. Unique `external_key` (NULLs allowed). Indexes `(species_id, position)`, `(taxon_id, position)`, `source_id` |
| `section_tags` | `id`, `section_id` → sections CASCADE NOT NULL, `tag` TEXT NOT NULL | unique `(section_id, tag)`; index `tag`; `section_tags_tag`: `length(trim(tag)) > 0` |

- **Provenance is how the section came in and never changes;** `agent_text` is the flag the problems list (step 5) will read: the text still holds agent-written words Jeff hasn't reworked. The load sets it per field (section 6); an `agent_assembled` section starts with it set. Jeff clears it himself ("reworked"); editing the text never clears it, since fixing a typo isn't reworking.
- **`text` is stored as typed:** no `trim_strings` (it would fight the debounced saves), only `\r\n` → `\n`, and at most 20,000 characters (the longest field today is 8,000). An empty text is allowed: a new section is empty until written.
- **No title column:** a section is labelled by its tags, as in the wireframes. A heading is the first thing the usability round may add.
- **`lock_version`** is Ecto's `optimistic_lock/3`, on the text only: a save from a second tab on the same section returns `{:error, :stale}` (`Repo.update(changeset, stale_error_field: :lock_version)`, not the raise) instead of silently overwriting. The editor says so and keeps the typed text in the field.
- **Order:** by `position`, then `id`; not unique, so moving a section is two plain updates.
- `external_key` is the import's natural key (section 6); the workbench never sets it.

### `citations` (owned by `Oaks.Citations`)

| Column | Type | Rule |
|---|---|---|
| `claim_id` | → claims CASCADE | the citing claim (an Oak Compendium conclusion) |
| `section_id` | → sections CASCADE | the citing section |
| `cited_claim_id` | → claims RESTRICT | a claim of any source |
| `material_id` | → materials RESTRICT | a material item, whole or a passage of it |
| `span_start`, `span_length` | INTEGER | the passage, in codepoints of the material's text, from 0 |
| `quote` | TEXT | the passage's text, exactly as sliced |
| `inat_observation_id` | INTEGER | an iNat observation (there is no observations table yet) |
| `inserted_at`, `updated_at` | | |

Named CHECKs: `citations_citing` (exactly one of `claim_id`, `section_id`); `citations_cited` (exactly one of `cited_claim_id`, `material_id`, `inat_observation_id`); `citations_span` (`span_start`, `span_length` and `quote` all set or all NULL; set only with `material_id`; `span_start >= 0`, `span_length > 0`, `length(quote) = span_length`); `citations_observation` (`inat_observation_id > 0`); `citations_not_self` (`claim_id IS NULL OR claim_id IS NOT cited_claim_id`, section 0). Unique `idx_citations_unique` over all seven key columns with `COALESCE` (spans with -1), so the same passage isn't cited twice by one citer while two passages of one material can be. Indexes on each foreign key column and on `inat_observation_id`.

- **Spans are codepoints,** which is what SQLite's `length()` and `substr()` count on TEXT, so the CHECK and a test can compare `substr(materials.text, span_start + 1, span_length)` with `quote`. Material text is immutable (step 1), so a span never goes stale; `quote` is kept anyway, for display and as the check. Elixir's `String.slice/3` and `String.length/1` count graphemes, not codepoints: never use them for spans. The browser's selection offsets are UTF-16 code units, a third measure (section 3).
- **A whole material** is cited with no span: the citation from a material card with nothing selected.
- **Deleting:** a citing claim or section deletes its citations (CASCADE). A cited claim or material can't be deleted while cited (RESTRICT): material has no delete at all, and deleting a claim of any source that something cites removes those citations first, in the same transaction, after the inline warning has named them (`Editing.delete_claim/2`, section 0): warned, not blocked. SQLite reports a failed foreign key without a name (`ecto_sqlite3` maps it to `foreign_key: nil`), so every delete checks first, as step 1's delete checks do, rather than relying on the constraint.
- **The distinction column waits for step 3's migration** (Claude's call): a `distinction_id` now would point at a table that doesn't exist, and step 3's distinctions may change shape in the usability round. Nothing references `citations`, so step 3 rebuilds it in its migration (create `citations_new` with `distinction_id` and the wider `citations_citing`, copy, drop, rename, recreate the indexes) with foreign keys left on.
- **Citations are private,** like material: a quote is material text. Only `Oaks.Workbench` and `OaksWeb.Workbench.*` call `Oaks.Citations` (and `Citations` calls `Materials` for the text, and reads `Claims` and `Sections` to check that the citing side is Oak Compendium's), and the router walk covers them (section 7). Whether a public page ever shows a quote stays the model's open question 1.

### What claims need for editing

One small addition to the step 2 migration (from the step 1 reviews), otherwise step 1's tables already allow it.

- **Oak Compendium's conclusions have values and no wording.** `value_as_written` is nullable in the table; `Claim.changeset/2` keeps requiring it (the import, and sources' claims, which the workbench creates, edits and deletes through it: section 0), and a new `Claim.conclusion_changeset/2` doesn't: it casts only `source_id`, `species_id`, `kind`, `character_id` on create and `note`, `certainty` after. `Workbench.claim_item/5` must give `as_written: nil` when `value_as_written` is nil: today it compares `""` and would print an empty "as written:".
- **One claim per source, species and character,** enforced by a unique index `(source_id, species_id, character_id)` on `claims` (the import's natural key already assumes it, and the loaded data has no duplicates), so a double event or two tabs can't make two conclusions; `Claims` returns the existing one on a second create. A source stating several values for a character puts them in one claim.
- **Certainty stays an integer:** sure 4, probable 3, tentative 2, unconfirmed 1, exactly `Claim`'s `@certainties` today. The words are now Jeff's (remove the "still open" comment; species-model.md's open question 2 is settled). The integer keeps the problems list's "tentative or unconfirmed" a comparison (`certainty <= 2`) and the labels in one map.
- **Value order:** a new value takes `max(position) + 1`; gaps are fine. Step 2 has no reordering. If it is added, renumber in one transaction through negative temporaries: the unique `(claim_id, position)` index is checked per statement.
- **`updated_at`** is the conclusion's "saved at": changing its values, tags or citations touches the claim (`Claims.touch/1`) in the same transaction.
- **Value tags and section tags are normalized alike:** trimmed, inner whitespace collapsed, lowercased, at most 40 characters, in one changeset helper (`ChangesetHelpers.normalize_tag/2`). No value tags exist yet, so nothing needs rewriting.

### Delete checks

Sections are RESTRICT on species, taxa and sources: `Species.delete_changeset/1`, `Taxonomy.taxon_usage/1` and `Sources.delete_source/1` call `Sections.about?/1` and `Sections.from_source?/1` and refuse with a message, as they do for claims and material; the taxonomy page's delete dialog names sections among what still uses a taxon.

### From the step 1 reviews (2026-12-08)

The reviews of step 1 (`compendium-notes/workbench-session/reviews/`) named these for step 2; each is part of the PR that touches it.

- **Values are validated as a set.** "Several terms, or one measure, or one relative value" is checked over the claim's whole set of values inside the write's transaction, not per row against the database (`validate_value/1` reads siblings from the database, which a nested save hasn't written yet). Every values write goes through `replace_values/3` or a single-value function that runs the set check.
- **Reload after every write,** and keep two tabs fresh: each write broadcasts on a per-species (or per-taxon) PubSub topic, and the workspace reloads what changed (`reload/2`) on its own writes and on the broadcast. Deriving `context` happens in one function that both `handle_params` and the reload call, so a save keeps the open palette peek and the "show more" limit.
- **Material text immutable in the database too:** a `BEFORE UPDATE OF text ON materials` trigger that raises, beside the changeset rule, since citation spans depend on it.
- **Material with no `external_key`** (workbench notes later): the palette links it and the keyword filter matches it by `#id`, the form `material_head` already shows.
- **Delete checks proven complete:** a test (`Oaks.DeleteChecksTest`) lists the RESTRICT and NO ACTION foreign keys to `species`, `taxa` and `sources` with `PRAGMA foreign_key_list` (NO ACTION blocks a delete as RESTRICT does: `species_sources.source_id`, `names.source_id`; section 0) and asserts each is checked by `Species.delete_changeset/1`, `Taxonomy.taxon_usage/1` or `Sources.delete_source/1`, so sections and citations, and step 3's comparisons, can't be forgotten.
- **A forged-event test helper** for workbench pages, used by every writing handler's tests (section 7's W1 test).

## 2. Contexts and writes

| Module | Owns | Adds |
|---|---|---|
| `Oaks.Claims` (extended) | `claims`, `claim_values`, `value_tags` | `get_claim/1`, `get_conclusion/2`, `oak_compendium?/1`, `ensure_conclusion/3`, `create_claim/2` (a source's claim), `update_claim/3` (a conclusion through `conclusion_changeset/2`, a source's claim through `changeset/2`), `delete_claim/2` (the last step of `Editing.delete_claim/2`), `add_value/4`, `update_value/4`, `remove_value/2`, `replace_values/4`, `add_tag/3`, `remove_tag/2`, `touch/1`, `parse_measure/2`, `list_value_tags/0` |
| `Oaks.Vocabulary` (extended) | as before | `list_terms/1` (a property's, in order), `add_term/3` |
| `Oaks.Citations` (+ `Citation`), new | `citations` | `list_for/1` (`%{claims: ids, sections: ids}`), `create_citation/2`, `delete_citation/2`, `cited?/1` (`{:claim, id}` or `{:material, id}`), `citing/1` (what a claim's delete warning names), `delete_citations_of/2`, `locate/3`, `count/0` |
| `Oaks.Sections` (+ `Section`, `SectionTag`), new | `sections`, `section_tags` | `list_for/1` (`{:species, id}` or `{:taxon, id}`), `get_section/1`, `create_section/3`, `update_text/4`, `set_agent_text/3`, `move/3`, `add_tag/3`, `remove_tag/2`, `delete_section/2`, `about?/1`, `from_source?/1`, `count_by_species/0`, `count_by_taxon/0`, `search/2`, `list_tags/0`, `touch/1`, `oak_compendium?/1`, `validate_source/1` (the import's hook), `count/0`, `count_tags/0` |
| `Oaks.Workbench.Editing`, new | none | the writes that span contexts, each in one transaction: `cite/3`, `use_claim/4`, `extract/5` (PR 2), `delete_claim/2`, `section_from_material/3`, `on_claim/3` (a write on a claim, or on a character whose conclusion it makes, in one transaction; PR 2), and `value_opts/1` (a species' parents for the values writes) |
| `Oaks.Workbench` (+ `Traits`, `Writing`), extended | none | `species_workspace/1` adds the citations of its conclusions (PR 2) and its sections (PR 3); `reload/2` refreshes only claims, citations or sections after a write (never the material); `Traits.editor/2`, `Traits.claim_editor/2` (a source's claim's form), `Traits.delete_warning/2`, `Traits.view_over_time/2`, `Writing.fact_sheet/1`, `Writing.resolve_pins/2`, `cite_lookup/2` |
| `OaksWeb.Workbench.Writes`, new | none | the one gate every writing event passes (below) |
| `OaksWeb.Workbench.TraitEditor`, `OaksWeb.Workbench.Writing`, new | none | the two panes' components and their event handlers, called by the gate |

`workbench.ex` is already 967 lines; the new read models go in `Workbench.Traits` and `Workbench.Writing`, not into it. There is no dependency cycle among the new modules: `Editing` calls `Claims`, `Sections`, `Citations`, `Materials` and `Species`; `Citations` calls `Materials`, `Claims` and `Sections`; `Claims` and `Sections` call `Sources` (to know Oak Compendium) and never `Citations` (section 0). A relative value must name one of the hybrid's parents, which `Claims` can't read (Species already calls Claims): its values writes take them as `parents:`, which `Editing.value_opts/1` gives from the species' `parent1_id` and `parent2_id`, and refuse a relative value without them. The import runner writes `Section` and `SectionTag` directly, like the other schemas; S1's baseline entry for `import/runner.ex` grows to name Sections.

**Every write function takes the scope first** and returns `{:error, :unauthorized}` without one: one public check, `Oaks.Accounts.Scope.editor?/1` (a scope with a user; `Scope.require_editor/1` is its `with` step), called first by every new write function, as `Images`' private `editor/1` does today. Fixtures pass a new `AccountsFixtures.editor_scope_fixture/0`.

**Every source is facts; citations and sections are Oak Compendium's** (section 0). Oak Compendium is `Sources.get_source_by_kind("oak_compendium")`, never the literal id 3 (it is 3 in production; tests get theirs from `oak_compendium_fixture/0`). Claims of every source, their values and tags are written in the workbench; Oak Compendium's claims are conclusions, made by `ensure_conclusion/3` (`create_claim/2` refuses Oak Compendium). A citation's citer must be Oak Compendium's (a citation write refuses another with `{:error, :not_oak_compendium}`); what it cites may be any source's claim, Jeff's research included. Every section write refuses a section of another source with `{:error, :not_oak_compendium}`, and the import refuses to make one. Descriptions (`species_sources`) and material stay read-only.

Behaviour a coder must not get wrong:

- `add_term/3` adds to the **property**, so the term is offered on every character of that property; the editor says so ("add 'sparse' to vestiture's terms"). Position `max + 1`. A name equal to an existing term's, ignoring case, returns that term rather than a near-duplicate. Only terms grow here; parts, properties and characters still come by import.
- `parse_measure/2` reads step 1's notation, `(abs min) min–max (abs max) unit` or `to max unit` (hyphen, en dash and em dash alike; decimals with a point), the unit defaulting to the character's (`Vocabulary.unit/1`). A count takes whole numbers and no unit. Anything else is an error shown under the field and nothing is saved.
- `replace_values/4` (switching between relative and stated values, and "use") deletes and reinserts in one transaction, since `validate_value/1` refuses a measure beside terms.
- `Citations.locate/3` takes the material text, the selected quote and a hinted start and stores the occurrence of the quote nearest the hint, converting byte offsets to codepoints (`:binary.matches/2`, then the codepoint count of the prefix, never `String.length/1`). A quote not in the text is refused. This absorbs any drift between the browser's offsets and the stored text (UTF-16 offsets, astral characters: 84 materials today hold non-ASCII text).
- `Editing.delete_claim/2` removes the citations that cite the claim (Jeff's own, in a section or a conclusion), then the claim, of any source; its values, tags and own citations cascade.
- `Editing.use_claim/4` copies a source claim's parsed values and their tags into the conclusion (creating it if needed): terms are added where not already there; a measure or a relative value (or terms where the conclusion holds a measure or relative value) replaces the conclusion's. Using it again adds nothing and cites it once. It also cites the claim it used. A source claim with no parsed values offers "cite" only.

**Extract, as built in PR 2.** A description card (a source other than Oak Compendium, with a character selected) has "extract selection": the selected words go to `Editing.extract/5`, which makes that source's claim on the selected character with those words, or adds them to its existing claim after a semicolon, and opens the claim's edit form, where its values are chosen as in the trait editor. Sources' claims are edited there too (words, quote, page, URL, stated date as `1897`, `1897-05` or `1897-05-14`, values, Delete with the same warning), and "+ a source's claim" adds one for the selected character.

### The gate: `OaksWeb.Workbench.Writes`

Every writing event is named `w:<name>` and passes one `attach_hook(:handle_event)` gate, on_mount for the species and taxon pages beside `Shell`: it re-checks `socket.assigns[:current_scope]` (W1), halts with a flash when it is missing, and dispatches the known names (`Writes.events/0`, the one list) to `TraitEditor` or `Writing`. Each handler then calls the context with that scope, so the check happens twice, as W1 and the contexts each require. Nothing else writes: the cite picker's results are buttons with `phx-click="w:cite"`, so a choice never writes from a component's `handle_info`. The pinboard writes nothing to the database and stays a `wb:` event.

Every `w:` event names its target in its params (a character key, or a claim, value, tag, section, section-tag or citation id); the handler loads it and checks it belongs to this page's species or taxon. It never writes to "whatever is selected now": a debounced save flushed on blur can arrive after a click has changed the selection.

## 3. The trait editor (frame A)

When a character is selected, the editor sits between the navigator and the context panel, as frame A (on narrow screens, above the panel); a part or an entry shows the panel only, as in step 1. The panel's "the trait editor comes in step 2" heading goes. The editor's root carries `data-cite-target` (`claim:<id>`, or `character:<key>` before a conclusion exists), which `c` and `@` use. A conclusion is created by its first write (a value, note, certainty or citation), so an empty character costs nothing.

- **Header:** the character's path and label, its property's kind, unit and definition, and the saved state (below).
- **Values,** by the character's property: categorical, a term picker (an input with a `datalist` of the property's terms; Enter on a term adds it, Enter on new words offers "add '…' to <property>'s terms", added and used in one step); presence, the property's terms as buttons; measure and count, one text input in the measure notation, its parse shown beside it ("abs min 2 · 3–4 · abs max 5 cm"). On a hybrid with both parents: intermediate, like one parent (each named), beyond both, or "state it", which switches to the stated inputs; switching with values present asks inline first. Each value lists its tags with a tag input (the existing `TagInput` hook; suggestions from `list_value_tags/0`) and a remove button.
- **The parents' conclusions** on a hybrid, read-only, above and below the editor as frame D shows (`Claims.get_conclusion/2` for each parent).
- **Note** (a textarea) and **how sure** (sure, probable, tentative, unconfirmed, or none).
- **Citations** as chips (a claim's source and value; a material's key, date and quote; an observation's number, linked to iNat), each with a remove button; empty, the chip row says "no citation" (the problems list's check, in step 5).
- **Jeff's view over time:** his research source's claims for the character (by stated date, undated last; the sheet's 46 have none yet) and his material linked to the character (by `written_on`), oldest first, each with its date, key and text, and "cite". It reads the workspace already loaded; nothing new is fetched.
- **Delete:** a Delete button at the foot asks inline ("Delete this conclusion, its n values and n citations? It is cited by …"), with Delete and Keep; Esc keeps. Deletion is for mistakes. Values, tags and citations are removed without a confirm, since they are quick to redo.
- **The context panel** adds, on each source's claim, "use" (when it has parsed values) and "cite", and on each material card "cite" (the whole item, or the selected passage) and "cite observation" when it has one. A group's summary cites its first claim (Jeff's own sources first); the claims inside each cite themselves. Every claim and material card is focusable (`tabindex="0"`) and carries `data-cite`, `data-use` and `data-pin` (`claim:<id>`, `material:<id>`), which the keys read.

**Saving.** Text inputs save on change with `phx-debounce` (one module attribute, 600 ms; LiveView flushes a pending debounce on blur); pickers, buttons and tags save at once. The saved state shows per pane: "saving…" while the change is in flight (the `phx-change-loading` variant), then "saved hh:mm:ss" from the record's `updated_at`, or "not saved: <reason>" with the reason under its field. An invalid or incomplete input (a half-typed measure) is never saved. LiveView doesn't overwrite a focused field, so the typed text stays while the server answers.

**Passages.** A material card's text renders as it does now, one element whose text content is exactly the material's text (`phx-no-format`, no whitespace between the tags), with `data-material-text`. The hook computes the selection's start as the codepoint length (`Array.from(...).length`) of a Range from the element's start to the selection, and sends it with the selected text; the server locates it (section 2). A cited passage may be shown marked inside the text, as long as the element's text content stays the material's text; a test checks it.

## 4. The writing view (frame F)

A mode of the species workspace (`?v=write`, the open section `&s=<id>`, the trait selection kept in the URL so `w` returns to it) and the main column of a taxon's workspace. Higher taxa get sections only: their writing view has no fact sheet, and its context is the taxon's material and member taxa, as in step 1. The taxon's `content` (still what the site shows) moves into a folded "on the site" block.

- **Sections list:** each section's tags (the first as its label), its first line, a flag when `agent_text` is set, its citation count; "+ add" makes an empty typed section; move up and down. The navigator of a species page gains a Sections entry with its count, which opens the writing view.
- **The editor:** the open section's tags (the `TagInput` hook, suggestions from `list_tags/0`), its provenance ("site text, 2026-11", "typed" …), the agent flag with "reworked" (clears it) and "mark as agent text", a plain textarea (`data-at-cites`), the saved state, and Delete with the same inline confirm. The textarea's content is rendered through `Phoenix.HTML.Form.normalize_value("textarea", text)`, so a leading newline survives a re-render. A label says that nothing here is on the site until step 5, and that site-text sections still show their 2026-11 text there.
- **Preview:** the saved text rendered with `Oaks.Markdown.render_html/1` and `raw/1` (W7: only on its sanitized output), beside the editor on wide screens, below it on narrow ones, updated with each save.
- **References:** the section's citations as chips, as in the trait editor. `@` in the text, or outside it, opens the cite picker; `c` cites the focused item into the open section. Citations belong to the section, never to a place in the text: nothing is inserted.
- **The cite picker** is the palette in a cite mode (`Workbench.cite_lookup/2`): Oak Compendium's traits of this species, sources' claims, Jeff's material (each cites the whole item) and an observation (the query parsed as a number or an iNat observation URL). Enter clicks the selected `w:cite` button. `@` typed into the picker's empty query closes it and types a literal `@` at the textarea's caret.
- **The fact sheet** (`Writing.fact_sheet/1`): one row per character with any claim, in the navigator's order. Oak Compendium's conclusion when there is one (its values and tags, certainty, "no cite" when uncited), else "sources only" with the sources' values grouped as in the context panel. A filter box and "mine / all sources". Each row expands in place: certainty, note, citations, sources' words, the material linked to the character (its cards, citable by passage), and the actions cite (the conclusion, or a source claim), open in the trait editor (leaves the writing view at `?c=<key>`) and pin. Characters with nothing are counted, not listed.
- **The pinboard:** under the fact sheet. `p` or a pin button pins the focused item (a conclusion or claim, a material, a source's description field, a section). Pins live in the browser's `localStorage`, per species or taxon (`workbench:pins:species:<id>`, up to 50 refs such as `claim:12`, `material:345`), as step 1 keeps "recently opened". The hook sends the refs on mount (`wb:pins`); the server resolves them only against the workspace it has loaded, drops any it can't, and renders them. Pins are per browser: Jeff works on one machine, and a table can come later if he wants them everywhere.
- **From material:** a manuscript paragraph or other item's "new section from this" (`Editing.section_from_material/3`) makes a section with its text, provenance `from_material`, citing it whole.
- **The palette** gains Oak Compendium's sections (`Sections.search/2`); choosing one opens it in the writing view. The index gains a sections count per species and taxon.

## 5. Keys

`OaksWeb.Workbench.Keys` stays the one table the hook acts on and `?` shows; each new row says where it acts. New letter keys match lowercase only, so their shifted forms stay free for later commands (the wireframes keep ⇧P for preview); `S` keeps both cases.

| Key | Where | Does |
|---|---|---|
| `c` | page | Cite the focused item, or the selected passage, into the open editor (the conclusion or the open section) |
| `u` | page, trait editor | Use the focused source claim's values (and cite it) |
| `w` | species page | Toggle the writing view |
| `e` | page | Focus the open editor's first field (the value input, or the section's text) |
| `#` | page | Focus the tag input of the focused value, else of the open section |
| `@` | page, and the section's textarea | Open the cite picker |
| `p` | writing view | Pin or unpin the focused item |
| `Esc` | any field | Leave it (as now); in the cite picker, close it; on an inline confirm, keep |

The hook gains a text-field case: in an element with `data-at-cites`, `@` opens the picker instead of typing (`preventDefault`); everything else typed there stays text. `c`, `u` and `p` read `document.activeElement.closest("[data-cite]")` (or `[data-use]`, `[data-pin]`), and for `c` the current selection inside a `[data-material-text]` first; the target is the editor root's `data-cite-target`. The server decides whether a key applies (no editor open, nothing focused: nothing happens), as `f` does today.

## 6. The load: Oak Compendium's text as sections

Today's Oak Compendium text becomes Oak Compendium sections, `import_id` `workbench-sections-1`: one section per non-empty field of each `species_sources` row of source 3, and one per higher taxon with `content`. The site keeps showing `species_sources` and `taxa.content` as today; nothing reads the sections publicly until step 5.

**Import tables,** after `material_links` in `Tables.all/0`:

| Table | refs | immutable on update | natural key |
|---|---|---|---|
| `sections` | `source_id: sources`, `species_id: species`, `taxon_id: taxa` | `external_key`, `source_id`, `species_id`, `taxon_id`, `provenance` | `external_key` |
| `section_tags` | `section_id: sections` | `section_id` | `section_id`, `tag` |

`Tables.fields/1` also drops `lock_version`. Citations are not importable in step 2.

**Each record:** `source_id` `{"$find": {"kind": "oak_compendium"}}`; the species by `scientific_name` or the taxon by `level` and `name`; `text` exactly as stored today (the source rows are already trimmed); `position` the field's place in `Workbench.Fields.fields/0` (the source forms' order), 0 for a taxon; `provenance` `site_text_2026_11`; `agent_text` per the rule below; `external_key` `site-2026-11:species:<scientific_name>:<field>` or `site-2026-11:taxon:<level>:<name>`. One tag per section: the field's column name (`leaves`, `growth_habit`, `miscellaneous`), and for a taxon `overview` (Jeff, 2026-12-08). Sections and tags go in one body, so they apply together.

**Agent text, by field.** The 2026-11 pass loaded agent-condensed text on 2026-11-20 (`compendium-notes/sql/oak_compendium_update.sql`, built from `data/dbfields/<id>.json`, after backing up the source-3 rows to `data/backup_species_sources_src3_20261119.json`), then rolled most long prose back the same day (`sql/rollback_long_prose.sql`, 228 updates, leaving short text, count lines and the 12 taxon pages). So, per field, comparing today's text (trimmed) with:

1. the pre-load backup's text: equal, it is Jeff's (unflagged);
2. what the load left: the `dbfields` value, replaced by the rollback's `SET` value where the rollback applied (parse its `UPDATE ... SET <field> = '<new>' ... AND <field> = '<old>'` statements, `''` unescaped): equal, it is agent text (flagged);
3. neither: edited on the site after the load, so Jeff's (unflagged).

**Count lines are Jeff's** (Jeff, 2026-12-08: facts transcribed from his data, his claims, not the agent's). A field that is only a "Lobes per side" or "Teeth per side" line, or such a line ahead of Jeff's earlier text, is unflagged whatever rule 2 says; a field whose count line is followed by agent text stays flagged.

Jeff's × *fontana* edit (Laughlin's description) is identified safely by this rule: its six edited fields (growth habit, leaves, fruits, bark, twigs, buds) fall under 3; its miscellaneous field is still the load's text and is flagged. The fields of the rows the pass didn't touch (no `dbfields` file: × *asheana*, × *ashei*, × *brittonii*, × *harbisonii*, × *joorii*, × *raineri*) fall under 1 or 3. The 12 taxon pages equal their `dbfields` content and were empty before: all flagged.

**Expected counts** (2026-12-08 copy; the script prints each and the dry run must match):

| | Count |
|---|---|
| species with Oak Compendium text | 116 (126 source-3 rows, 10 empty) |
| species sections by field | 305: range 45, growth habit 23, leaves 71, flowers 5, fruits 28, bark 22, twigs 25, buds 31, habitat 13, miscellaneous 42 |
| taxon sections | 12 (Albae, Cerris, Coccineae, Cyclobalanopsis, Ilex, Lobatae, Palustres, Ponticae, Prinoideae, Protobalanus, Quercus, Virentes) |
| sections and tags | 317 and 317 |
| flagged `agent_text` | 180: 209 by rules 1–3 (12 taxon pages, 171 species fields as loaded, 26 as the rollback left them), less the 25 count-line-only fields and the 4 count lines ahead of Jeff's earlier text, which are his; the script confirms the split |
| Jeff's, unflagged | 137: 18 unchanged since before the load, 90 edited on the site since on 22 species (× *fontana*'s six among them; all Jeff's writing, Jeff 2026-12-08), and 29 count-line fields |

**The script** is throwaway, outside git: `compendium-notes/workbench-session/loads/sections.py`, beside step 1's. It reads a fresh production copy read-only (`make download-db`, the text the sections must equal), the backup JSON, `data/dbfields/` and `sql/rollback_long_prose.sql`, and writes `sections.json` (the body, sent byte for byte) and `sections.summary.md` for Jeff: the counts above, every unflagged field listed by species and field with its rule (1 or 3), the 25 count-line fields, ten sampled records per category, and every assumption. It is rehearsed against the local preview on a fresh production copy (dry run, apply, then *nigra*, × *fontana* and sect. *Lobatae* looked at in the writing view), so the usability round has real sections. In production it runs after the deploy, after step 1's loads that haven't run there yet (material, then the spreadsheet), dry-run first for Jeff to read. The body is rebuilt from a new copy if source-3 text changed on the site since it was built; the import can't see such a change, since it only creates.

**As built in PR 3 (2026-12-09).** On the copy the counts above were taken from, every count matches but one: three count lines lead Jeff's earlier text (*hemisphaerica*, *lyrata* and *margaretiae* leaves), not four, so 28 count-line fields are his and 181 are flagged; the other four leaves fields that start with a count line (*buckleyi*, *garryana*, *lobata*, *similis*) had no text of his before the load and stay flagged by the rule above. The body is built from the later 2026-12-08 copy (18:37), after Jeff's site edits that afternoon (*cerris* buds new, × *heterophylla*'s bark, fruits and range rewritten and its miscellaneous new, all rule 3): 319 sections and tags, buds 32, miscellaneous 43, rule 3 95 on 24 species, 178 flagged and 141 his. Two stored fields aren't trimmed (*margaretiae* twigs, × *fontana* fruits) and are sent as stored. Rehearsed on a fresh migrated copy (dry run 319 and 319, applied, `already_applied` on re-send, every section's text equal to its source) and loaded into the 4460 preview the same way; `sections.summary.md` has the rest. Section tags keep the order they were added in, so a section's label (its first tag) doesn't change when a tag is added.

## 7. Tests

Fixtures, through the context functions with an editor scope: `Oaks.SectionsFixtures` (`section_fixture/1`, Oak Compendium and a new species by default; `section_tag_fixture/1`), `Oaks.CitationsFixtures` (`citation_fixture/1`, a new conclusion citing a new material whole by default), `ClaimsFixtures.conclusion_fixture/1`, and `AccountsFixtures.editor_scope_fixture/0`. No test reads seed rows (T1).

- **W1:** for every name in `Writes.events/0`, the gate called with a socket whose `current_scope` is nil halts and changes nothing (the counts of claims, values, tags, terms, citations, sections and section tags before and after); every new context write returns `{:error, :unauthorized}` for a nil scope. A test fails if a `w:` event is handled outside the list.
- **Citations and sections are Oak Compendium's** (section 0): a citation whose citer is a source's claim returns `{:error, :not_oak_compendium}` and makes nothing; every section write on a section of another source returns it too, and the import refuses such a section; sources' claims are created, edited and deleted through `Claim.changeset/2`, and `create_claim/2` refuses Oak Compendium, whose claims are conclusions. The forged LiveView events come with the gate (PR 2).
- **Citation CHECKs,** each a changeset error, not a raise: no citer, two citers; nothing cited, two cited; a span without a material, a span without its quote, a quote whose length isn't the span's; an observation id of 0; a claim citing itself; a duplicate (NULL columns included) through `idx_citations_unique`.
- **Spans:** a material with an astral character and a combining accent before the passage: the stored `span_start` counts codepoints; `substr(text, span_start + 1, span_length)` in SQLite equals `quote`, and so does the Elixir slice; a hint off by the UTF-16 difference still stores the right start; a quote not in the text is refused; the rendered card's text content equals the material's text, marked passage or not.
- **Conclusions:** one per species and character; values follow `validate_value/1` (a term of another property, a measure on a categorical character, a fraction on a count are refused); `parse_measure/2` on "(2)3–4(5)", "9", "to 5 cm", "3–" (an error); a relative value only on a hybrid and naming one of its parents; `add_term/3` returns the existing term for a case-variant name; `use_claim/4` copies values and tags and cites; deleting a cited claim, a conclusion or a source's, removes the citing citations and nothing else; tags are normalized.
- **Sections:** subject CHECK; text kept untrimmed with `\r\n` normalized; a stale `lock_version` returns `{:error, :stale}`; move; tags; delete cascades its tags and citations; a species, taxon or source with sections can't be deleted.
- **Save on edit round trips** (LiveView): a note, a certainty, a term (picked and newly added), a measure, a tag, a citation (by `c` through `render_hook`, and from the picker), a section's text and tags, each sent as the page sends it, then a fresh `live/2` shows it saved; an invalid measure shows its error and saves nothing.
- **Markdown is sanitized:** a section with `<script>`, an `onerror` attribute and a `javascript:` link previews without any of them.
- **Import:** `sections` and `section_tags` accept creates and `$find` updates by their natural keys, a subject CHECK violation is a record error in the dry run, and a small body dry-runs, applies and is `already_applied` when re-sent.
- **Read models:** the fact sheet's order and fallback to sources; the view over time's order; `resolve_pins/2` drops unknown and foreign refs; `cite_lookup/2` parses an observation URL.
- **Privacy:** the router walk's world gains a citation whose quote carries the marker, cited by a conclusion and a section; no public route returns it.
- **Keys:** the `?` list shows every new row; `w`, `c`, `u` and `@` driven with `render_hook`.

## 8. Pull requests

Three PRs, each on its own branch from `workbench` and merged back after its reuse review and `make done-checks`, each sized Medium (the wireframes are the design and the workbench is exempt from the design system, as in step 1). Each updates docs/import.md, the architecture README's context table, rules.md (S1's baseline for the runner, W1's check column for the gate test, W3 for citations) and AGENTS.md's fixtures list for what it adds.

1. **Schema and writes.** The migration, `Oaks.Citations`, `Oaks.Sections`, the conclusion writes in `Claims`, `Vocabulary.add_term/3` and `list_terms/1`, `Workbench.Editing`, `Scope.editor?/1`, the delete checks, the import tables, fixtures and their tests. No UI. Done when the tests in section 7 for these layers pass and the migration is rehearsed on a fresh production copy.
2. **The trait editor.** The `Writes` gate, `TraitEditor`, `Workbench.Traits`, "use" and "cite" in the context panel, passages, the view over time, the parents on hybrids, the saved state, the inline confirm, and the keys `c`, `u`, `e`, `#`, `@` (the picker in its trait form). Done when Jeff, in the preview, has written *nigra*'s domatia, lobes per side and a categorical trait with tags, a note, how sure, and a claim, a passage and an observation cited, and they survive a reload.
3. **The writing view and the load.** `Writing` and `Workbench.Writing`, the taxon page's sections, the cite picker, the fact sheet, the pinboard, `w` and `p`, the palette's sections and the index counts; the load script, rehearsed in the preview. Done when the rehearsed dry run matches section 6's counts and the plan's done-when holds: Jeff has written *nigra*'s traits and a section with citations, and they survive a reload.

**Then the usability round,** as the plan says. Jeff works in the 4460 preview (`make dev BRANCH=workbench PORT=4460`) on a fresh production copy with step 1's loads and `workbench-sections-1` rehearsed; what he enters there is practice. He notes issues as he goes; they are batched into small PRs on `workbench` (Small or Medium under AGENTS.md, each with its reuse review and `make done-checks`), and `workbench` takes main in by merge whenever main moves. **Ready to deploy** means: Jeff says he is ready to work in it daily; every round PR is merged; `make done-checks` passes on `workbench`'s head with main merged in; the router walk passes; every migration is rehearsed on a fresh production copy. Then one PR, `workbench` to main, and after the deploy the production loads, each dry-run first for Jeff: material, the spreadsheet, the sections.

## 9. Built to change

The usability round will move these; each lives in one place, with no logic in the templates:

| Likely to move | Where |
|---|---|
| Keys | `Keys`' table (the hook only reads it) |
| How values are entered (pickers, measure input, relative choices) | `TraitEditor`'s value components; `Claims.parse_measure/2` |
| What "use" does (replace or add, whether it cites) | `Editing.use_claim/4` |
| What a citation chip shows | one component in `Components` |
| The fact sheet's rows, order and expansion | `Workbench.Writing.fact_sheet/1` and one component |
| The view over time's contents | `Workbench.Traits.view_over_time/2` |
| Section labels (a heading column), order, the agent flag's behaviour | `Sections`; one list component |
| Pins (per browser now) | the hook's two functions and `resolve_pins/2` |
| The debounce and the saved state's wording | one module attribute; one component |
| The three-pane widths | the species page's layout only |
| Certainty's words | `Claim`'s `@certainties` |

## 10. Settled with Jeff (2026-12-08)

1. **Count lines** written from his counts are his claims, not agent text: unflagged (section 6).
2. **The 90 later site edits** are all his writing.
3. **Citing a source's description:** superseded by section 0: selecting words in a source's text extracts a claim of that source (PR 2), which Jeff then cites.
4. **"Use" also cites** the claim it copied.
5. **Editing moves to the workbench.** Oak Compendium's prose is edited only in the workbench from the load on, and PR 3 hides the public source form's edit link for Oak Compendium rows. In general, all editing moves to the workbench over time.
6. **Taxon sections' tag:** `overview`.
