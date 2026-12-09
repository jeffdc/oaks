# All editing in the workbench, step 3: sources

The build spec for step 3 of [All editing in the workbench](workbench-editing-plan.md): the sources themselves move into a workbench sources page (list, new, edit, delete), and `SourceFormLive` and the sources pages' edit menus are retired. Drafted 2026-12-09 against `workbench-2` at c8814b3 (step 1 merged), beside [step 2](workbench-editing-step2.md) (approved, being built), and against Jeff's decisions of 2026-12-09 in the plan. **Status:** draft for Jeff; nothing built. One PR, sized Medium, built as step 1 was ([workbench-editing-step1.md](workbench-editing-step1.md)): its scope checks, retirements, `:record` reload, inline confirms and public menus are the patterns here. **Built after step 2 is merged into `workbench-2`**, since both change the same few files (below).

**Port, don't redesign** (the plan). Every field keeps `Source.changeset/2` and `Oaks.Sources`' rules (the kinds, the one-of-a-kind index, the authored partial date, the URL checks, `delete_source`'s guards); what changes is where a source is edited, how it saves, and that the context checks the editor.

## 0. What the code says today

From the code on `workbench-2` and the production copy of 2026-12-09:

- **`SourceFormLive`** (`/sources/new`, `/sources/:id/edit`) edits `name`, `source_type` (a select of six types: Book, Website, Journal Article, Personal Observation, Database, Other, keeping a stored value that isn't one), `kind` (a select of the ten kinds, labelled in the form), `author`, `year`, `authored` (the virtual partial date: `1897`, `1897-05` or `1897-05-14`, loaded with `Source.with_authored/1`), `isbn`, `doi`, `license`, `url`, `license_url`, `description` and `notes`. One form, saved with a button; the library's form components. Name, type and kind are required.
- **The public list** (`SourcesLive`, `/sources`) has a header Edit menu (Create source) and a quiet menu on each card (Edit source, Delete source), with a delete modal. **The public source page** (`SourceDetailLive`, `/sources/:id`) has Edit source and Delete source in its header, with the same modal. Neither page has "Open in workbench".
- **Both delete modals count only species data.** They read `get_species_for_source/1` and say "N species have data from it"; a source refused for its claims or sections opens the "Delete source" dialog and then flashes "Can't delete: species have data from this source", which is wrong.
- **`Oaks.Sources`' source writes take no scope:** `create_source/1`, `update_source/2`, `delete_source/1`. `delete_source/1` refuses, in a transaction, while the source has species data, claims or sections (`Claims.from_source?/1`, `Sections.from_source?/1`), returning a changeset with the first reason on `:id` ("has species data", "has claims", "has sections"). Common names need their species row, so they are covered by the first.
- **Oak Compendium and Jeff's research are one of their kind** (`idx_sources_one_of_kind`, partial on the two kinds), and the code finds them by kind: `get_source_by_kind/1` in `Sources`, `Claims` and `Sections`, and `kind == "oak_compendium"` / `"jeff_research"` in `Oaks.Workbench`, `Workbench.Traits`, `Workbench.Writing`, the trait editor, the source text editor and `Components`. Changing either's kind today, which the form allows, would make Oak Compendium's conclusions, sections and site text someone else's and Jeff's research claims an ordinary source's.
- **Still by literal id:** `HomeLive` (`@primary_source_id 3` lists Oak Compendium first; `@inaturalist_id 1` leaves iNaturalist out). Docs only: the `colophon` and `source_tabs` examples in `design_components.ex`, `dev_components_live.ex`'s samples, AGENTS.md's Data Sources table and the v1 plan ("the existing source 3").
- **Two dates and two types.** `year` and `source_type` stay "while the public pages read them" (`Source`'s moduledoc; v1 step 1 open point 6 drops them later). Nothing keeps `year` and `authored` in step: the form edits both.
- **Notes are public.** The form's placeholder calls them "internal notes", but `/sources/:id` shows them (Sibley's 156 characters).
- **The public pages show** name, type, author, year, ISBN, URL, description and notes, and the species with data; not kind, authored date, DOI, licence or licence URL.
- **The workbench has no sources page.** A species' Source text row links "the source" to the public `/sources/<id>`.

| Production copy, 2026-12-09 | |
|---|---|
| sources | 17: book 6, flora 6, and one each of website (Oaks of the World), paper (Botanical Gazette), inaturalist, oak_compendium, jeff_research |
| with species data | 4: Oaks of the World 514 rows, Oak Compendium 126, Sibley 47, Botanical Gazette 1 |
| with claims | 14, 403 claims: the 11 literature works loaded in v1 step 1 (3 to 61 each), Oaks of the World 54, Jeff's research 46, Sibley 25 |
| with sections | 1: Oak Compendium, 319 |
| used by nothing (deletable) | 1: iNaturalist |
| with an author, a year or an authored date | 3 (Oak Compendium, Sibley, Botanical Gazette); a description 4; a URL 3 |

## 1. The sources page

**`/workbench/sources`**, a new LiveView, `OaksWeb.Workbench.SourcesLive`, in the workbench's live session before `/:species` (as `/taxa` is; a species named "sources" would be shadowed, and none is). It mounts `Shell` and `Writes`, so the palette, `?` and Esc work as on every workbench page. `?src=<id>` selects a source, `?new=1` opens the new source form; Esc goes back to `/workbench/sources`.

**The list,** on the left: every source by name (`Sources.list_sources/0`), each row its name, its kind's label, and what uses it ("514 species · 54 claims", "319 sections"; nothing when nothing does), Oak Compendium and Jeff's research marked "the site's own". Each row is a `patch` link with `data-nav-row` and `aria-current` on the selected one, so ↓/↑ and j/k move through it with no new JavaScript (`move/2` reads only `data-nav-row`). Its element isn't `id="navigator"`: the hook sends `wb:filter` and `wb:write` on a page with one, and this page has neither. "+ New source" stands above the list.

**The selected source,** in the main column: its name as the heading, its kind, what uses it, and "on the site" to `/sources/<id>`; then its fields, each saved on its own (none must change with another):

| Field | Input | Saves |
|---|---|---|
| Name | text | on edit; required |
| Kind | select of the kinds, labelled as the form labels them, leaving out a one-of kind another source holds; text on the site's own two (section 3) | on change; required |
| Type (`source_type`) | select of the six types, a stored other value kept | on change; required |
| Author | text | on edit |
| Year | number, labelled "Year (the public pages show it)" | on edit |
| Authored | text, `1897`, `1897-05` or `1897-05-14`; blank clears it | on edit |
| ISBN, DOI | text | on edit |
| Licence, Licence URL | text | on edit; a URL is checked |
| Website URL | text | on edit; checked |
| Description | textarea | on edit |
| Notes | textarea, labelled "Notes (shown on the public page)" | on edit |

Saving is the trait editor's: text debounced (600 ms) and flushed on blur, selects at once. Each save sends one field (`update_source/3` with `%{field => value}`), so two tabs on different fields don't overwrite each other, and the same field is last write wins, as step 1's source rows are (its decision 4). An invalid value shows "not saved: <reason>" under its field and saves nothing; LiveView keeps a focused field's text. The page loads each source with `Source.with_authored/1`: without it a blank `authored` casts to the nil it already is, is no change, and the date would stay.

With nothing selected, the main column says "Pick a source, or + New source."

## 2. New source and delete

- **New source:** "+ New source" (or `?new=1`) opens a form in the main column with the three required fields, name, kind (no default; the select as above) and type, and Create. On success the page patches to `?src=<new id>`, where the rest is filled in; errors show under their fields. The species page's Source text panel gains "Not listed? New source" beside its Add select, to `/workbench/sources?new=1`.
- **Delete,** at the foot of the selected source: an inline confirm (`wb:confirm`, what `source_delete`), as step 1's and step 2's are. When something uses it, the confirm says what and offers no Delete: "Oaks of the World can't be deleted: 514 species have its data, and it makes 54 claims. Delete those first." Else "Delete iNaturalist? Nothing uses it." with Delete and Keep. The counts are the list's (section 5), reloaded on every write and broadcast; `delete_source/2` keeps its guard, so a race still refuses, its reason shown under Delete. A delete patches to `/workbench/sources` with a flash. The site's own two show no Delete (section 3).

The counts come from three new count maps, one per context, as `Sections.count_by_species/0` is: `Sources.count_rows_by_source/0` (species rows), `Claims.count_by_source/0` and `Sections.count_by_source/0`. `Oaks.Workbench.sources/0` puts them together; no context reads another's tables.

## 3. Oak Compendium and Jeff's research

The code finds both by kind, and each kind holds one source, so:

- **Their kind can't change.** The editor shows it as text ("Oak Compendium: the site's own source, found by its kind"), and `Sources.update_source/3` refuses a kind change on a source of either kind: a changeset error on `:kind`, "can't change: the site finds Oak Compendium by its kind" (or Jeff's research). Another source can't take either kind while one exists: the select leaves it out, and the unique index ("there is already a source of this kind") is the backstop.
- **They can't be deleted.** `Sources.delete_source/2` refuses either kind before its usage checks, "is the site's own source", and the editor shows that in place of Delete. Today both are refused anyway (Oak Compendium has 126 rows and 319 sections, Jeff's research 46 claims); this keeps it so on an empty database and after a reload.
- **Everything else on them edits** like any source's: name, type, author, dates, licence, URLs, description, notes.
- **`HomeLive` finds them by kind:** Oak Compendium first by `kind == "oak_compendium"`, iNaturalist left out by `kind == "inaturalist"`, so no page code knows an id. The doc examples keep their ids (they render nothing real).

The import writes sources through the schema and is unaffected; fixtures still create either kind when none exists (`oak_compendium_fixture/0`).

## 4. Contexts: the scope check

| Function | Becomes |
|---|---|
| `Sources.create_source/1` | `create_source(scope, attrs)` |
| `Sources.update_source/2` | `update_source(scope, source, attrs)`, refusing a one-of kind's change (section 3) |
| `Sources.delete_source/1` | `delete_source(scope, source)`, refusing the site's own two, then its guards as today |

`Scope.require_editor/1` first, as in steps 1 and 2. `change_source/2` and the reads stay scope-free. Callers: `SourceFormLive` goes; the two public pages' delete handlers go (section 7); `source_fixture/1` passes `AccountsFixtures.editor_scope_fixture/0`, and AGENTS.md's fixture sentence names the source fixture with the others; about 25 calls in `source_test.exs` (16), `sources_test.exs`, `delete_checks_test.exs`, `claims_test.exs`, `sections_test.exs` and `import_test.exs` gain the scope.

## 5. The workbench's writes

A new module, `OaksWeb.Workbench.SourceEditor` (components and handlers, as `SpeciesEditor` and step 2's `TaxonEditor` are), with these events in `Writes.events/0`:

| Event | Does |
|---|---|
| `w:source_field` | one field of a source, named by `field` (the thirteen above) and its `source` id |
| `w:source_create` | a new source, from the form |
| `w:source_delete` | delete, after `wb:confirm` (what `source_delete`) |

The kind and type labels and the six types move from `SourceFormLive` into `SourceEditor`. Every event names its source, which the handler finds in the page's list before writing.

**Routing.** The page's workspace is `Oaks.Workbench.sources/0`: `%{subject: {:sources, :all}, sources: rows}`, each row a source (with `authored`) and its counts. Step 2's `route/3` reads the page from `subject`, so it gains `page == :sources -> {SourceEditor, :record}` for the three events; `topic/1` gains `{:sources, :all}` ("workbench:sources"). `w:source_create` is the page's event, not one of `@create_events` (which navigate and change nothing on the page): it patches to the new source and the list reloads.

**After a write,** `Oaks.Workbench.reload/2` gains a `:record` clause for the sources workspace, rebuilding the list and counts, and `SourcesLive.refresh(socket, :record)` reassigns it; when the selected source is gone (deleted here or in another tab) it patches to `/workbench/sources` with a flash. Another tab on the page follows on the broadcast. A species page already open keeps a renamed source's old name until it reloads (say so in the moduledoc).

## 6. Ways in

- **The workbench's top bar** gains "Sources" after "Workbench" (`Workbench.Layouts`), so it is one click from the index and every page. The index itself doesn't change (step 2 is changing it).
- **The palette** (`S`): `Oaks.Workbench.lookup/2`'s Go to gains each source whose name contains the words (`%{type: :source, source: s}`), labelled "source · <name>", going to `/workbench/sources?src=<id>` (a new `OaksWeb.Workbench.sources_path/1`); and the sources page itself when the words match "sources". An empty query lists none, as today.
- **A species' Source text:** each row's "the source" links to `sources_path(id)` in place of the public page.
- **The public pages:** "Open in workbench" (section 7).

## 7. The public sources pages

- **`/sources`:** the header's Edit menu keeps only **Open in workbench** (`/workbench/sources`). Each card's quiet menu goes, and its arrow shows for everyone (`source_card/1` loses `editor`). The delete modal goes with its handlers (`request_delete`, `cancel_delete`, `confirm_delete`), assigns (`show_delete_confirm`, `delete_source`, `delete_species_count`) and `species_have/1`. The `.source-card-*` CSS stays: none of it was the menu's.
- **`/sources/:id`:** the header's Edit menu keeps only **Open in workbench** (`/workbench/sources?src=<id>`). Its delete modal, handlers, assigns and `species_have/1` go. Both moduledocs say editing is the workbench's.
- Both keep showing what they show; the fields they don't (kind, authored, DOI, licence) aren't added here.

## 8. Retirements, routes and links

`test/support/retirements.exs` gains, first, as the PR's failing test, `%{retire: OaksWeb.SourceFormLive, replaced_by: OaksWeb.Workbench.SourceEditor, why: "docs/facts-expansion/workbench-editing-step3.md"}`; the module and `source_form_live_test.exs` are deleted in the same change, and the entry goes once it passes.

- **Routes removed:** `/sources/new` and `/sources/:id/edit`. No redirect: they were editor-only. `/sources/new` then reaches `SourceDetailLive` with the id "new", which isn't a number: a 404 (`NotFoundError`). `/sources/<id>/edit` matches no route: a 404.
- **Links into them, each changed:** `SourcesLive` and `SourceDetailLive` (section 7); the `page/1` doc example in `core_components.ex` (a form page "Edit source", back to sources, docs only) to the article form. Nothing else links to them: the Editor menu has no source item and gains none (as step 2 left it, Add species only); `input_hardening_test.exs` and the analytics tests name no source edit route; `docs/COMPONENTS.md`'s "Create source" is a wording example and stays.
- **`docs/architecture/rules.md`, W1:** the sources pages leave the forged-event list (they no longer write), and `Sources`' source writes join the context writes that take the scope.

## 9. Tests

Fixtures pass an editor scope. No test reads seed rows.

- **Scope:** `EditorScopeTest` adds the three source writes; each refuses a nil scope and one without a user, and changes nothing (`Sources.count/0` and the source's fields before and after).
- **W1:** `writes_test.exs` forges each new event with no editor's scope; nothing changes. The scan covers `SourceEditor`.
- **The site's own two:** changing Oak Compendium's or Jeff's research's kind is refused by the context and shown as text in the editor; deleting either is refused, even with nothing using it; the kind select on another source leaves out the one-of kinds that are taken.
- **Fields, round trips** (sent as the page sends them, then a fresh `live/2`): each of the thirteen fields; an authored date set and then cleared (both columns nil); a blank name, an authored date that isn't one, a bad URL and a non-number year, each an error under its field with nothing saved; one field's save leaves the others as they were.
- **New source:** from the form and `?new=1`, opening on its `?src=`; its errors; it is then offered by a species' "Add a source's data".
- **Delete:** an unused source asks and goes, and the page returns to the list; one with species data, claims or sections names each count and offers no Delete; a source that gains a claim after the confirm opened is still refused, the reason under Delete.
- **Ways in:** the top bar's link; the palette finds a source by name and opens it; a species' Source text links to it; `/workbench/sources` sends a logged-out visitor to the login page (`workbench_live_test.exs`; the material privacy walk covers the new route through its palette).
- **Two tabs:** a write in one refreshes the other's list; a delete in one moves the other off the gone source.
- **`HomeLive`:** a test-made Oak Compendium is listed first and an `inaturalist` source left out, by kind, whatever their ids.
- **The public pages:** an editor sees only Open in workbench on both, with the right hrefs, and no card menus; `/sources/new` and `/sources/<id>/edit` are 404s.
- **Retirements:** the guardrail passes with `SourceFormLive` gone.

## 10. Done when

`make done-checks` passes and the reuse review records a pass; in the preview, on a fresh production copy, Jeff has opened Sources from the top bar and from the palette, filled in an author and an authored date for one of the literature works and cleared a date, seen a bad URL refused, made a source and deleted it, seen Oaks of the World refuse deletion with its counts and the site's own two show their kind as text with no Delete, followed a species' Source text to its source; and the public `/sources` and `/sources/:id` show only Open in workbench.

## Where step 2 and step 3 meet

Both change these, which is why step 3 is built on `workbench-2` after step 2 merges:

- **`writes.ex`:** step 2 rewrites `route/3` around the page's kind and makes `@create_events` a map; step 3 adds a `:sources` page and its events to that shape.
- **`lib/oaks/workbench.ex`:** step 2 adds a taxon `:record` reload; step 3 adds `sources/0`, a sources `:record` reload and sources in `lookup/2`.
- **`router.ex`:** both remove public form routes (taxonomy's, sources'), and step 3 adds `/sources` to the workbench scope.
- **`core_components.ex`:** step 2 changes the `edit_menu` examples, step 3 the `page/1` example.
- **`editor_scope_test.exs`, `writes_test.exs`, AGENTS.md's fixture sentence and `rules.md`'s W1 row:** both add to the same lines.
- **Not shared:** the workbench index and `Components` (step 2's; step 3 adds its way in to the top bar instead), and `retirements.exs` (each entry comes and goes within its PR).

## What the plan says that the code doesn't

1. **The plan's field list** (name, kind, type, author, authored date, ISBN, DOI, licence, URLs, description, notes) leaves out `year`, which the form edits and both public pages show. It is ported, labelled as the public pages' (open question 2).
2. **"The sources pages' deletes"** are in practice one: 16 of the 17 sources are used, and only iNaturalist can go. The public modal also gives the wrong reason for a source refused for its claims or sections; the workbench confirm names all three counts.
3. **"A public page keeps one Open in workbench link":** the sources pages have none today; they gain it.
4. **Oak Compendium "found by kind, never by the id 3"** (step 1) still has one exception in page code, `HomeLive` (with iNaturalist's id 1), and the form lets either one-of kind be changed away. Section 3 closes both.
5. **"Saved as the workbench saves"** needs a workspace for the gate to broadcast on; a sources page has no species or taxon, so it gets `{:sources, :all}`.

## Open questions for Jeff

1. **iNaturalist can be deleted:** it is the one source nothing uses (no species rows, claims or sections), and nothing finds it but the home page, which leaves it out. Should it be protected like the site's own two? Recommendation: no. The guards are about data; deleting it only takes it off `/sources`, and it can be made again.
2. **`year` and `authored` can disagree:** the public pages show the year, the workbench works with the authored date, and nothing keeps them in step (they agree on all 3 sources that have either). Recommendation: port both unchanged, the year labelled as the public pages', and drop it with `source_type` in the housekeeping v1 step 1 already plans, rather than tying them together now.

## Not in this step

The public source pages showing kind, authored date, DOI or licence; dropping `year` and `source_type`; a source's species list in the workbench (the public page has it); photos; the public pages showing the workbench's data (v1 step 5).
