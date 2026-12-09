# All editing in the workbench, step 1: the species page

The build spec for step 1 of [All editing in the workbench](workbench-editing-plan.md): the species record and each source's site text move into the workbench species page, and `SpeciesFormLive` and `SpeciesSourceFormLive` are retired. Drafted 2026-12-09 against `workbench-2` at 69187e3, and against Jeff's decisions of 2026-12-09 in the plan. **Status:** draft for Jeff; nothing built. One PR, sized Medium (AGENTS.md): it ports two forms into a page that exists, and the workbench is exempt from the component library and the public design system.

**Port, don't redesign** (the plan). Each field keeps the context function and the changeset it has today; what changes is where it is edited, how it saves, and that the context checks the editor. The Taxonomy phase reworks species, names and parentage later.

## 0. What the code says today

From the code on `workbench-2` and a production copy of 2026-12-09:

- **`SpeciesFormLive`** (`/species/new`, `/species/:name/edit`) edits `scientific_name`, `author`, `conservation_status`, `is_hybrid`, `taxon_id` (a select of every taxon, `OaksWeb.TaxonomyOptions.all/0`, defaulting to the genus on new), the parents as typed names (`parent1_name`, `parent2_name`, resolved to keys by `Species.change_species/2`), and the synonyms as one text field (a comma list or a JSON array, `Name.parse_text/1`). One form, saved with a button. `external_links` has no form: only the import sets it (105 species have links).
- **`SpeciesSourceFormLive`** (`/species/:name/sources/new`, `…/:source_id/edit`) edits one `species_sources` row: the ten text fields, `url`, `is_preferred`, and that source's common names as one text field (`local_names`). On new, a select of `Sources.available_sources_for_species/1`.
- **The public species page** (`SpeciesDetailLive`) has two edit menus: the header's (Open in workbench, Edit species, Add source data, Add photos, Manage photos, Delete species) and the source tab's (Edit <source> data, or for Oak Compendium "Edit its text in the workbench"; Delete <source> data), with two delete modals and their handlers.
- **No context write checks the editor.** `Species.create_species/1`, `update_species/2`, `delete_species/1`, `replace_synonyms/2`, `replace_source_common_names/3` and `Sources.create_species_source/1`, `update_species_source/2`, `delete_species_source/1` take no scope; only the LiveViews check `@current_scope`.
- **Deleting a source's data deletes its common names** through the composite key on `names(species_id, source_id)`, on purpose (decisions.md, 2026-11-28). Deleting a species deletes its photos (`Images.delete_species_images/2`) and is refused while a hybrid names it as a parent, or material, claims or sections are about it (`Species.delete_changeset/1`).
- **The Oak Compendium gap** (the plan): the source form takes Oak Compendium's row by URL (`/species/<name>/sources/3/edit` works; only the menu hides it), "Add source data" offers Oak Compendium (`available_sources_for_species/1` excludes nothing but the linked sources), and the source tab can delete Oak Compendium's row, its common names with it.
- **The workbench species page** shows the text read-only, split by field across the outline (`Oaks.Workbench.Fields`), and the record read-only under the "Names & status" entry. Its writes pass one gate, `OaksWeb.Workbench.Writes`, as `w:` events.

| Production copy, 2026-12-09 | |
|---|---|
| species | 733 (239 hybrids, all with both parents; none without a taxon) |
| synonyms | 1,161 |
| species with `external_links` | 105 |
| species with no source row | 205 |
| source rows | Oaks of the World 514 (407 preferred), Oak Compendium 126 (120 preferred, 112 with text), Sibley 47, Botanical Gazette 1 |
| common names | Oaks of the World 451, Sibley 138, Oak Compendium 62 |
| species with two preferred rows | 2 (× *joorii* and × *walteriana*: Oaks of the World and Oak Compendium) |

## 1. Where each edit lives

Two navigator entries hold it all. Both are on the species page as built; nothing else moves.

### Names & status (`?e=names`): the species record

The panel that shows the record read-only today becomes its editor, top to bottom:

- **Name and parentage,** a form with a Save button, since these change together: scientific name, hybrid, parent 1, parent 2 (typed names, each input with a `datalist` of species names; blank clears a parent). The note "Renaming keeps the old name as a synonym" stays. A name with × must be a hybrid (`validate_hybrid_flag`), and a parent can't be the species itself or the other parent (`validate_parents/2`); errors show under their fields and nothing is saved. A saved rename patches the page to the new name's path, keeping the selection.
- **Author:** a text input, saved on edit (the trait editor's debounce, 600 ms).
- **Conservation status:** a select (the nine statuses and none), saved on change.
- **Placement:** a select of every taxon (`TaxonomyOptions.all/0`), saved on change. The header's taxon path follows.
- **Synonyms:** the one text field, as the form had it (comma list or JSON array, in order), with a Save button: it replaces the whole list, so it isn't saved mid-typing.
- **External links:** one row per link (name, URL, source), an empty row to add one, a remove checkbox per row, and one Save button for the list (`cast_embed` replaces it whole; a bad URL shows under its row). The header's references follow (USDA and FEIS come from these links).
- **Common names by source:** shown read-only as today, each with "edit" to that source's text (below), where they are written.
- **Delete species,** at the foot: an inline confirm, as a claim's delete is. It names what goes with the species ("its 3 photos and 2 source rows, with their common names and synonyms"), or why it can't go: `Species.delete_changeset/1`'s messages (a parent of hybrids, which it names; material, claims or sections about it). Keep (or Esc) keeps it. A delete navigates to the workbench index with a flash.

### Source text (`?e=text`), a new entry: each source's site text

A new navigator entry under Names & status, "Source text", with the number of source rows. Its panel lists the species' source rows in the source order (`Species.ordered_sources/1`); `?e=text&src=<source id>` opens on one row, scrolled to it. Each row:

- **Its source's label** (`Components.source_label/1`), linked to the source's page.
- **The ten text fields,** each a textarea labelled as the workbench labels it (`Fields.label/1`), saved on edit with the same debounce. Each save sends only its own field, so two tabs on different fields don't overwrite each other.
- **URL,** saved on edit; **preferred,** a checkbox saved on change: setting it clears the species' other preferred rows (decision 6).
- **Common names:** the one text field, as the form had it, with a Save button (it replaces the source's list, and the first is the public page's title).
- **Delete <source> data:** an inline confirm naming its fields with text and its common names, which go with it. Its claims stay: they belong to the source and the species, not the row.

Below the rows, **Add a source's data:** a select of the sources this species has no row from (`Sources.available_sources_for_species/1`), and Add, which makes an empty row and opens it.

**Oak Compendium's row is read-only:** its fields show as they do in the descriptions, with "Oak Compendium's text is written as sections (w)". It has no field inputs, no delete and isn't offered by Add (section 3). Its common names, URL and preferred flag stay editable (decision 1).

**Links in.** Each description card (`Components.descriptions/1`) of a source other than Oak Compendium gains "edit" to `?e=text&src=<id>`, focused on that field (an anchor `#text-<source id>-<field>`). The overview's Sources list links each source's name there too.

### Saving, and the saved state

As the trait editor saves: lone fields on edit (text debounced and flushed on blur; selects and checkboxes at once), and a form with a Save button where fields change together or a whole list is replaced (name and parentage, synonyms, external links, common names). An invalid value shows "not saved: <reason>" under its field and saves nothing; LiveView doesn't overwrite a focused field, so typed text stays. `SpeciesSource.changeset/2` trims, so a saved field loses trailing spaces on its next render after blur; that is today's behaviour and stays.

A source row has no edit lock (sections have one): two tabs editing the same field of the same row write last one wins. Acceptable for one editor (decision 4).

## 2. Contexts: the scope check

Every write that moves takes the scope first and returns `{:error, :unauthorized}` without an editor's, with `Scope.require_editor/1` as its first `with` step, as the workbench's contexts and `Oaks.Images` do:

| Function | Becomes |
|---|---|
| `Species.create_species/1` | `create_species(scope, attrs)` |
| `Species.update_species/2` | `update_species(scope, species, attrs)` |
| `Species.delete_species/1` | `delete_species(scope, species)` |
| `Species.replace_synonyms/2` | `replace_synonyms(scope, species, names)` |
| `Species.replace_source_common_names/3` | `replace_source_common_names(scope, species_id, source_id, names)` |
| `Sources.create_species_source/1` | `create_species_source(scope, attrs)` |
| `Sources.update_species_source/2` | `update_species_source(scope, species_source, attrs)` |
| `Sources.delete_species_source/1` | `delete_species_source(scope, species_source)` |

`Sources` passes its scope on to `Species.replace_source_common_names/4`, and `Species` to `replace_synonyms/3`, so the check happens at each public entry. `change_species/2` and `change_species_source/2` build changesets and take no scope. `Sources.create_source/1`, `update_source/2` and `delete_source/1` are step 3's. The import writes the schemas directly and is unaffected.

Callers: the two retired LiveViews go; `SpeciesDetailLive`'s delete handlers go (section 5); the fixtures (`species_fixture/1`, `hybrid_fixture/1`, `species_source_fixture/3`) pass `AccountsFixtures.editor_scope_fixture/0`, and AGENTS.md's fixture example changes with them; about 40 calls in `species_test.exs`, `name_test.exs`, `import_test.exs`, `claims_test.exs`, `images_test.exs`, `materials_test.exs`, `sections_test.exs` and `import_controller_test.exs` gain the scope.

## 3. Oak Compendium's site text

Oak Compendium's prose is written as sections (step 2 of the v1 plan); its `species_sources` text stays only until the public page switches to sections (v1 step 5). So it can't be created or edited outside them, in the context as well as the page:

- `Sources.create_species_source/2` refuses an Oak Compendium row: a changeset error on `source_id`, "is Oak Compendium, whose text is written as sections".
- `Sources.update_species_source/3` refuses a change to an Oak Compendium row's text fields with the same error on the field (its common names, URL and preferred flag stay editable: decision 1).
- `Sources.delete_species_source/2` refuses an Oak Compendium row: its text is the public page's until the switch, and its common names go with it.
- `available_sources_for_species/1` leaves out Oak Compendium.
- Oak Compendium is found by kind (`Sources.get_source_by_kind("oak_compendium")`), never by the id 3.

The import keeps writing Oak Compendium rows (the plan's loads need it).

## 4. New species

- **The workbench index** gains "+ New species" above its list, opening a form (`?new=1` opens it too): scientific name, hybrid, placement (the genus by default, as today), and the parents when hybrid. Create calls `Species.create_species/2`; on success the page goes to the new species' Names & status (`/workbench/<name>?e=names`), where the rest is filled in. Errors show under their fields.
- `IndexLive` mounts the `Writes` gate; `w:species_create` is its one writing event. It has no workspace, so `Writes` skips the broadcast and the refresh for it (the handler navigates).
- **The Editor menu's "Add species"** links to `/workbench?new=1` (`href`: another live session). So do the species list's "New species" and the search page's "Add species", which stay in their edit menus. `@editor_paths` loses `/species/new`, and `nav_current/2`'s doc its mention of Add species.

## 5. The public species page

The header's Edit menu keeps **Open in workbench** and the two photo items (Add photos from iNaturalist…, Manage photos…), since photos stay on the public site. Edit species, Add source data and Delete species go. The source tab's Edit menu goes whole: its items move into the workbench, and Open in workbench is in the header. The two delete modals go, with their handlers (`request_delete`, `cancel_delete`, `confirm_delete`, `request_delete_source`, `cancel_delete_source`, `confirm_delete_source`), their assigns and `can_add_source`; the moduledoc says editing is the workbench's. Whether Open in workbench should open the selected source's text (`?e=text&src=<id>`) is decision 3.

## 6. The workbench's writes

New `w:` events, added to `Writes.events/0` and dispatched to two new modules (components and handlers, as `TraitEditor` and `Writing` are):

| Module | Events |
|---|---|
| `OaksWeb.Workbench.SpeciesEditor` | `w:species_name` (name, hybrid, parents), `w:species_field` (author, conservation status or placement, named by `field`), `w:synonyms`, `w:links`, `w:species_delete`, `w:species_create` (the index) |
| `OaksWeb.Workbench.SourceTextEditor` | `w:text` (one field of a row: a text field, `url` or `is_preferred`, named by `field`), `w:common_names`, `w:text_add`, `w:text_delete` |

The inline confirms are `wb:confirm` (what `species_delete` or `text_delete`), as for claims. Every event names its target (the row's source id; the species is the page's), and each handler checks the row is this species' before writing.

**After a write**, the page refreshes what changed with a new kind, `:record`: `Oaks.Workbench.reload/2` rebuilds the species-level parts of the workspace (the species with its parents and names, placement, common names, synonyms, source rows, shown source, descriptions, markers, hybrids) and keeps material, claims, sections and citations as loaded; `SpeciesLive.refresh/2` recomputes the header's references. The broadcast on the species' topic does the same in another tab, which follows a rename (patching to the new name's path) and, after a delete, goes to the workbench index with a flash. A rename is the one write whose path changes, so `refresh(:record)` compares the name.

**Two rules the parentage form must keep** (both today's, now in one place): a rename adds the old name as a synonym (`update_species/3`), and a hybrid's relative claim values name its parents (`Oaks.Claims`). Changing or clearing a parent that a relative value names, or unchecking hybrid while it has relative values, is refused with a message naming the characters ("2 of its claims' values are relative to alba: change them first"). Today's form allows it and leaves the values naming a species that is no longer a parent; it is refused (decision 5).

## 7. Retirements, routes and links

`test/support/retirements.exs` gains, first, as the PR's failing test:

```elixir
%{retire: OaksWeb.SpeciesFormLive, replaced_by: OaksWeb.Workbench.SpeciesEditor,
  why: "docs/facts-expansion/workbench-editing-step1.md"},
%{retire: OaksWeb.SpeciesSourceFormLive, replaced_by: OaksWeb.Workbench.SourceTextEditor,
  why: "docs/facts-expansion/workbench-editing-step1.md"}
```

The old modules are deleted in the same change, with `species_form_live_test.exs` and `species_source_form_live_test.exs`, and the entries go once they pass.

- **Routes removed:** `/species/new`, `/species/:name/edit`, `/species/:name/sources/new`, `/species/:name/sources/:source_id/edit`. No redirect: they were editor-only. `/species/new` then reaches the species page as the name "new", a 404.
- **Links into them, each changed:** `SpeciesDetailLive` (section 5); the Editor menu, the species list and search (section 4); the `edit_menu` and `header` doc examples in `core_components.ex` (`/species/shumardii/edit`, docs only) to another route; `input_hardening_test.exs`'s source-edit case (removed with the route). `species_detail_live_test.exs`'s "editor actions" and "delete confirmation" tests change with section 5.

## 8. Tests

Fixtures pass an editor scope (section 2). No test reads seed rows.

- **Scope:** `EditorScopeTest` lists the eight writes of section 2; each returns `{:error, :unauthorized}` for a nil scope and one without a user, and changes nothing (species, names and source rows counted before and after).
- **W1:** `writes_test.exs` forges each new event with no editor's scope through `OaksWeb.WorkbenchWrites.forge/3`; nothing changes. The scan that no `w:` event is sent or handled outside `Writes.events/0` covers the two new modules.
- **Oak Compendium:** creating its row, changing its text and deleting it are refused by the context; `available_sources_for_species/1` leaves it out; the Source text panel shows its row read-only and Add doesn't offer it; the import still creates one.
- **The record, round trips** (LiveView, sent as the page sends them, then a fresh `live/2` shows them): author, status and placement; a rename (the page patches to the new path, the old name is a synonym); a hybrid's parents; a parent that matches no species, × without hybrid, and a parent equal to the species, each an error under its field with nothing saved; synonyms; external links added, changed and removed, and a bad URL refused; a parent change refused while a relative value names it (section 6).
- **Delete species:** the confirm names its photos and source rows; Delete removes it and goes to the index; a parent of hybrids, and a species with material, claims or sections, shows why and stays.
- **Preferred is one per species** (decision 6): setting a row preferred, by update or on create, clears the species' other preferred rows and no other species'; setting it on Oak Compendium's row is allowed and clears the rest; in the Source text panel the checkbox does the same.
- **Source text:** a field saved on edit (only that field changes); URL and preferred; common names replaced in order; Add makes an empty row from an offered source; Delete removes the row and its common names and keeps its claims; a description card's "edit" opens the row.
- **New species:** from the index's form (and `?new=1`), with its errors; the Editor menu, species list and search link to it.
- **Two tabs:** a write in one refreshes the other; a rename moves it to the new path; a delete sends it to the index.
- **The public page:** an editor sees Open in workbench and the photo items and none of the removed items; the delete events are gone (a forged `confirm_delete` does nothing); the removed routes are 404s.
- **Retirements:** the guardrail passes with the old modules gone.

## 9. Done when

`make done-checks` passes and the reuse review records a pass; on a fresh production copy in the preview, Jeff has renamed a species and changed a hybrid's parents, added external links, edited a source's field and common names, added and deleted a source's data, made and deleted a species, and seen Oak Compendium's row refuse editing; and the public species page shows only Open in workbench and the photo items.

## Decided (Jeff, 2026-12-09)

1. **Oak Compendium's site text is read-only** outside its sections: the ten text fields are frozen, since sections replace them (v1 step 2), and the public page shows them until v1 step 5, which stays where the plan has it. Its common names, URL and preferred flag stay editable in the Source text panel.
2. **"Add a source's data"** offers every unlinked source but Oak Compendium.
3. **Open in workbench** on the public page opens the species.
4. **Two tabs on one field** of a source row: last write wins; no edit lock.
5. **Parents and relative values:** a parent change is refused while a relative value names that parent, naming the values (section 6).
6. **Preferred is one per species:** setting a source preferred clears the species' others, in the context. The two species with two preferred rows today (× *joorii* and × *walteriana*) keep Oak Compendium preferred; their Oaks of the World rows are cleared by an import, dry run first, before anything enforces the rule in the database.

## Not in this step

Taxa and `taxa.content` (step 2) and the sources themselves (step 3); photos; any redesign of names or parentage (the Taxonomy phase); the public pages showing the workbench's data (v1 step 5).
