# All editing in the workbench, step 2: taxa

The build spec for step 2 of [All editing in the workbench](workbench-editing-plan.md): the taxon record and its old prose (`taxa.content`) move into the workbench taxon page, and `TaxonFormLive` is retired. Drafted 2026-12-09 against `workbench-2` at 907f8ad (step 1 merged), and against Jeff's decisions of 2026-12-09 in the plan. **Status:** draft for Jeff; nothing built. One PR, sized Medium, built as step 1 was ([workbench-editing-step1.md](workbench-editing-step1.md)): its scope checks, retirements, `:record` reload, inline confirms and public menus are the patterns here.

**Port, don't redesign** (the plan). The taxon's fields keep `Taxon.changeset/2` and `Oaks.Taxonomy`'s rules (the rank rule, the level fixed after creation, `content_updated_at` stamped on a content change, `taxon_usage/1`'s guards).

## 0. What the code says today

From the code on `workbench-2` and the production copy of 2026-12-09 15:35:

- **`TaxonFormLive`** (`/taxonomy/new?level=&parent_id=`, `/taxonomy/:id/edit`) edits `name`, `level` (on new only: subgenus, section, subsection or complex), `parent_id` (a select of the taxa ranked above the level, `TaxonomyOptions.above/1`), `author`, `content` (the library's `markdown_editor/1`, write and preview tabs) and `links` (URLs as tags; a typed URL becomes a link named for its host). One form, saved with a button.
- **The public taxonomy page** (`TaxonomyLive`) has an Edit menu in the header (Open in workbench, Create taxon, Edit <rank>, Delete <rank>; Edit and Delete hidden at the genus) and a quiet menu on each child taxon's card (Edit, Delete), with a delete modal that names what still uses the taxon (`taxon_usage/1`).
- **`Oaks.Taxonomy`'s writes take no scope:** `create_taxon/1`, `update_taxon/2` (drops `level`, checks the rank rule, stamps `content_updated_at` when `content` changes), `delete_taxon/1` (refused with `{:in_use, usage}` while species in its subtree, child taxa, material or sections refer to it).
- **The rank rule holds the tree together:** only the genus has no parent, and a parent ranks above its child, so moving a taxon can't make a cycle, and its subtree moves with it. Links to a taxon are keys; its paths are names (`/taxonomy/Lobatae`, `/workbench/taxa/Lobatae`), so a rename or a move changes its path and its descendants'.
- **The workbench taxon page** (`OaksWeb.Workbench.TaxonLive`) is a writing view: the sections list, pinboard, member taxa and species on the left; the open section's editor, `content` read-only under a folded "On the site", and the taxon's material in the main column. It has no navigator and no record editor. Its writes pass `OaksWeb.Workbench.Writes`, which today routes only sections' events on a taxon page.
- **`content` already went into sections once.** The v1 step 2 load (`workbench-sections-1`) made one section per higher taxon with content, its whole text verbatim, tagged `overview`, provenance `site_text_2026_11`, flagged as agent text. The public page keeps showing `content` until v1 step 5.

| Production copy, 2026-12-09 | |
|---|---|
| taxa | 47: 1 genus, 2 subgenera, 8 sections, 19 subsections, 17 complexes |
| with `content` | 12 (8 sections, 4 subsections; Lobatae the longest, 3,294 characters), all stamped 2026-11-19 |
| their sections | 12, one each, text equal to `content`, `site_text_2026_11`, all agent text |
| with `links` | 43 (an iNaturalist link each); with an author: none |

## 1. Where each edit lives

The taxon page gains two blocks in its main column, above and below the section editor, both folded by default so the writing view stays first:

### The taxon (`#taxon-record`, folded at the top)

- **Name and parent,** a form with a Save button, since both change the taxon's path: name, and parent (a select of the taxa ranked above its level, `TaxonomyOptions.above/1`). The rank shows read-only ("the rank can't change"). The rank rule's errors show under the parent; a name already used at that rank shows under the name. A saved rename or move patches the page to its new path. The genus has neither (its name is the genus', and it has no parent).
- **Author:** a text input, saved on edit (the debounce step 1 uses).
- **Links:** the rows step 1 built for a species' external links (name, URL, source, remove, an empty row to add), saved with a button. The links form moves from `SpeciesEditor` into `Components` so both use one (`cast_embed` replaces the list, the error names the row).
- **Delete <rank>,** at the foot: an inline confirm, as step 1's. It names what still uses the taxon, in `taxon_usage/1`'s words ("3 species and 1 child taxon still use it"; material or sections in the workbench), with no Delete button while anything does; else "Delete subsect. Albae?" with Delete and Keep. A delete goes to the parent's workspace with a flash. The genus has no delete.

### On the site (`#on-the-site`, folded below the sections, as today)

`content` becomes editable here: the rendered text as now, and "edit" opening a textarea of its Markdown with Save and Cancel (a long text the public page shows: it saves with a button, not on each pause). Saving stamps `content_updated_at` (`update_taxon/3`), shown in the summary as today. Empty text clears it; the public page then shows nothing for it.

**From `content` to sections** (Jeff's decision; see open question 1). In the textarea, "new section from the selection" makes an Oak Compendium section on this taxon whose text is the selected Markdown, verbatim, as "new section from this" does for material: provenance `site_text_2026_11` (it is the site's text; `sections_provenance` can't take a new value without rebuilding `sections`, which `citations` cascade from), agent text as the taxon's overview section is (its prose is the 2026-11 pass's), after the taxon's other sections, and opened in the editor. The selection must be inside the saved `content` (the handler checks it is a substring, as `Citations.locate/3` checks a quote), so unsaved edits are saved first. `content` itself doesn't change.

### New taxon

- **The workbench index's "Higher taxa"** heading gains "+ New taxon", and each taxon page "+ New member taxon" in its member taxa list. Both open one form (rank; parent, filled with this taxon on a taxon page; name; author), like step 1's new species form; the rank offers subgenus to complex (the genus is the one row with no parent, and there is one). Create goes to the new taxon's workspace.
- The public taxonomy page's "Create taxon" goes (section 4). The Editor menu stays as it is: it has no taxon item today.

## 2. Contexts: the scope check

| Function | Becomes |
|---|---|
| `Taxonomy.create_taxon/1` | `create_taxon(scope, attrs)` |
| `Taxonomy.update_taxon/2` | `update_taxon(scope, taxon, attrs)` |
| `Taxonomy.delete_taxon/1` | `delete_taxon(scope, taxon)`, still `{:error, {:in_use, usage}}` while used |

`Scope.require_editor/1` first, as in step 1. `change_taxon/2`, `taxon_usage/1` and `validate_parent_rank/1` stay scope-free (a changeset, a read, and the import's hook). The import writes taxa through the schema and is unaffected. Callers: `TaxonFormLive` goes; `TaxonomyLive`'s delete handler goes; `taxon_fixture/1` passes `editor_scope_fixture/0`; about 30 calls in `taxonomy_test.exs`, `import_test.exs`, `materials_test.exs`, `sections_test.exs` and `taxonomy_live_test.exs` gain the scope. The section from a passage is a new `Editing.section_from_content/4` (scope, taxon id, passage, opts), beside `section_from_material/3`, since it reads `Taxonomy` and writes `Sections`.

## 3. The workbench's writes

A new module, `OaksWeb.Workbench.TaxonEditor` (components and handlers, as `SpeciesEditor` is), with these events in `Writes.events/0`:

| Event | Does |
|---|---|
| `w:taxon_place` | name and parent (the form) |
| `w:taxon_field` | author, named by `field` |
| `w:taxon_links` | the links list |
| `w:taxon_content` | `content` |
| `w:section_from_content` | a section from the selected passage |
| `w:taxon_delete` | delete, after `wb:confirm` (what `taxon_delete`) |
| `w:taxon_create` | a new taxon, from the index or a taxon page |

`Writes`' routing gains a taxon page's events (`{TaxonEditor, :record}`, and `w:section_from_content` as `:sections`) and `w:taxon_create` beside `w:species_create` (`nil`: the handler navigates). Every event's target is the page's taxon; `w:taxon_create`'s parent is checked by the rank rule.

**After a write,** `Oaks.Workbench.reload/2` gains `:record` for a taxon workspace: the taxon by id, its path from its ancestors, the ancestors and member taxa, keeping its sections and material. `TaxonLive.refresh/2` takes `:record` and `:sections` (today only `:sections`): when the path changed it patches to the new one; when the taxon is gone it goes to the parent's workspace (or the index) with a flash. Another tab on the taxon follows on the broadcast. A tab open on a descendant keeps its old path until it reloads (rare: say so in the moduledoc).

## 4. The public taxonomy pages

- **The header's Edit menu** keeps only **Open in workbench**. Create taxon, Edit <rank> and Delete <rank> go.
- **Each child card's quiet menu** goes whole: the card links to the taxon's page, whose header has Open in workbench.
- The delete modal goes, with its handlers (`request_delete_taxon`, `cancel_delete_taxon`, `confirm_delete_taxon`), assigns, and the helpers only it uses (`usage_text/1`, `usage_items/1`, `workbench_usage/1`, `still_use/1`, `in_use?/1`, `create_taxon_path/2`, `@child_levels`); their wording moves to `TaxonEditor`'s confirm. The `.taxon-card-wrapper` CSS is checked for rules only the menu used, which go with it.

## 5. Retirements, routes and links

`test/support/retirements.exs` gains, first, as the PR's failing test, `%{retire: OaksWeb.TaxonFormLive, replaced_by: OaksWeb.Workbench.TaxonEditor, why: "docs/facts-expansion/workbench-editing-step2.md"}`; the module and `taxon_form_live_test.exs` are deleted in the same change, and the entry goes once it passes.

- **Routes removed:** `/taxonomy/new` and `/taxonomy/:id/edit`. Both then fall to `/taxonomy/*path`, which raises `NotFoundError` for a path that names no taxon: a 404.
- **Links into them, each changed:** `TaxonomyLive` (section 4); the `edit_menu` doc examples in `core_components.ex` (`/taxonomy/12/edit`, docs only); `input_hardening_test.exs`'s taxon-edit case (removed with the route); `analytics_route_audit_test.exs`'s moduledoc, which names `/taxonomy/:id/edit` as a dynamic route.
- `FormComponents.markdown_editor/1` and `tag_input/1` stay: `ArticleFormLive` uses both.

## 6. Tests

Fixtures pass an editor scope. No test reads seed rows.

- **Scope:** `EditorScopeTest` adds the three taxon writes and `Editing.section_from_content/4`; each refuses a nil scope and one without a user, and changes nothing (taxa and sections counted).
- **W1:** `writes_test.exs` forges each new event with no editor's scope; nothing changes. The scan covers `TaxonEditor`.
- **The record, round trips** (sent as the page sends them, then a fresh `live/2`): author; links added, changed, removed, and a bad URL refused under its row; a rename and a move (the page patches to the new path; another tab follows); a parent of the wrong rank and a duplicate name at the rank, each an error under its field with nothing saved; the genus offers no name, parent or delete.
- **Content:** saved with its button, `content_updated_at` stamped; cleared; the public page shows the new text.
- **A section from content:** made from a passage of the saved content, verbatim, with provenance `site_text_2026_11`, agent text as the overview section's, after the others, and opened; a passage not in the content is refused; `content` is unchanged.
- **Delete:** the confirm names the species, child taxa, material and sections that use it and offers no Delete; an unused taxon is deleted and the page goes to its parent's workspace.
- **New taxon:** from the index and from a taxon page (the parent filled); the rank rule refuses a parent that doesn't rank above; it opens on its workspace.
- **The public pages:** an editor sees only Open in workbench in the header and no card menus; the delete events are gone; `/taxonomy/new` and `/taxonomy/<id>/edit` are 404s.
- **Retirements:** the guardrail passes with `TaxonFormLive` gone.

## 7. Done when

`make done-checks` passes and the reuse review records a pass; in the preview, on a fresh production copy, Jeff has renamed and moved a subsection, edited links and an author, edited a section's `content` and seen the public page show it, made a section from a passage of *Lobatae*'s content, made and deleted a taxon, and seen a used taxon refuse deletion; and the public taxonomy pages show only Open in workbench.

## What the plan says that the code doesn't

1. **"Name, rank (on create), parent, author, links, `content`"** is right, but the rank is the taxon's place in the tree: a subsection can only be moved under a section or subgenus. Nothing more is needed; it follows the rank rule.
2. **The workbench taxon page "where `content` is already shown read-only"** has nowhere for a record editor (no navigator, a writing view): section 1 adds two folded blocks rather than a new layout.
3. **The genus** has no Edit or Delete on the public page today, but `/taxonomy/<genus id>/edit` opens the form, which would let its name change. The spec gives the genus author, links and content only.
4. **`content` already became sections** for all 12 taxa that have it (v1 step 2's load), one whole-text section each. So "build the taxon's sections from it" means reworking those sections at least as much as making new ones (open question 1).

## Open questions for Jeff

1. **From `content` to sections.** All 12 taxa with content already have it as one whole-text `overview` section, flagged as agent text. Recommended: "new section from the selection" in the content editor (section 1), as material has, so a passage of the old prose starts a new section; he then trims the overview section. The alternative is "split this section here" in the section editor, cutting the overview section in two at the caret, which keeps one copy of the text. Which, or both?
2. **A section made from content:** provenance `site_text_2026_11` and agent text as the overview section's (recommended: the CHECK can't take a new provenance without a table rebuild), or `typed` and not agent text (his own prose)?
3. **Content saves with a button** (recommended, as it did on the site), or on each pause like a section's text?
4. **New taxon from the index and taxon pages only** (recommended), or also in the Editor menu beside Add species?
5. **The genus:** author, links and content only (recommended), or its name too?

## Not in this step

The sources themselves (step 3); taxon pages showing sections (v1 step 5); taxon names and parentage reworked (the Taxonomy phase).
