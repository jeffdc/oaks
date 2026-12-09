# Workbench v1, step 5: show it (the public side)

The build spec for the public side of [step 5](workbench-v1-plan.md#step-5-show-it) of Workbench v1. The public species page shows Oak Compendium's sections and conclusions for a species whose preferred source is Oak Compendium. Jeff previews a species from the workbench and then switches it, and a taxon page shows its sections. Drafted 2026-12-09 against `workbench-2` at 71913b0, and against Jeff's decision of 2026-12-09 in [All editing in the workbench](workbench-editing-plan.md#showing-the-workbenchs-data-before-the-ship): `workbench-2` ships only once the public pages show its data. **Status:** draft for Jeff; nothing built. Step 5's open questions and problems list are not in this piece; they come after the ship.

**Sized Large** (AGENTS.md): it changes what the public species page and taxon page show and adds a component, so it runs the full Impeccable process (section 9).

**A plain rendering** (the v1 plan). This step puts Jeff's entry into the intermediate species page (`design/prototype/species-today.html`, the [species photos plan](../species-photos-plan.md)'s Phase 4 decisions) without redesigning it. The full taxon page (write-up fragment and reader, distinguishing traits, field marks, look-alikes, standing marks) stays with [Taxon pages](taxon-pages.md).

## 0. What the code says today

From the code on `workbench-2` and a production copy (the integration worktree's `oaks.db`, read with `immutable=1`, so as of its file of 2026-12-09 16:43; anything only in its WAL is missing):

- **The species page** (`SpeciesDetailLive`) shows every source row of the species in tabs, in the source order (`Species.ordered_sources/1`: the preferred row, then Oak Compendium, then Oaks of the World, then by name). It opens on the first tab with text (`Species.default_source/1`). Each tab shows that row's common names and its ten `species_sources` fields, rendered with `Oaks.Markdown` and labelled as today (Geographic range … Additional information). `is_preferred` only picks the first tab: "Preferred is never shown" (Phase 4 decisions). The not-covered notice shows when Oak Compendium's row has no text (`Species.covered?/1`). The title's common name is the first in the source order (`Species.common_name/1`). `Species` finds Oak Compendium by the id 3 (`@oak_compendium`), not by kind.
- **Nothing public reads sections, claims or citations.** `Oaks.Sections`' moduledoc says the site keeps showing `species_sources` and `taxa.content`. `Oaks.Citations` says only the workbench calls it, because a quote is material text, and rules.md W3 records that.
- **The workbench's read models load material.** `Oaks.Workbench.species_workspace/1` loads Jeff's material, and `Traits` and `Writing` read from it. A public page can't use them. The value formatting the public page needs (`Workbench.value_label/3`, a measure as "(2) 3–4 (5) cm") lives in `Oaks.Workbench`.
- **Preferred is one per species** (editing step 1, decision 6). It is set by the Source text panel's checkbox (`Sources.update_species_source/3` clears the species' other rows). Oak Compendium's row can't be created outside the import: `Sources.create_species_source/2` refuses it, and Add leaves it out. Its ten text fields are frozen. The workbench header says "On the site: <source>" from `Species.default_source/1`, and links to the public page.
- **The taxon page** (`TaxonomyLive`) shows `taxa.content` under "About this <level>", with "Updated <content_updated_at>", in `oc-prose`. `taxa.content` is editable in the workbench's taxon page (editing step 2).
- **The source comparison** (`SpeciesCompareLive`) sets the `species_sources` fields of up to three rows side by side, Oak Compendium's included.
- **Vocabulary order:** `Vocabulary.tree/0` gives parts by position, each with its characters by position, then its child parts. `Workbench.outline/1` flattens it, and `row_title/1` names a character by the parts above it ("leaf › upper surface: color"). Character labels name their own part ("cup scale color", "upper surface: vestiture").
- **Conclusions** are Oak Compendium's trait claims: values in order (a term, a measure, or a hybrid's relative value), each with loose tags; a note (plain text from a textarea); certainty 1–4 (`Claim.certainty_label/1`: unconfirmed, tentative, probable, sure). **Sections** are Markdown with tags (the first tag is the label, `Workbench.section_label/1`), in position order, with `provenance` and `agent_text`.

| Production copy, 2026-12-09 | |
|---|---|
| species with Oak Compendium preferred | 120 (116 with site text; 109 with other sources too, 11 with Oak Compendium only). Among them: *alba*, *montana*, *nigra*, *shumardii* |
| species with sections | 116, exactly the 116 above: 307 sections, 1 to 7 each. Every species with sections has Oak Compendium preferred |
| species whose sections are all agent text | 55 (29 have none flagged; 178 of the 319 sections are flagged, all 12 taxa's included) |
| species with Oak Compendium conclusions | 0 (no claims of Oak Compendium yet) |
| citations | 0 |
| sections vs. the site text | identical: each species section is its field's Oak Compendium text, in field order (one *twigs* field differs by trailing whitespace); each taxon's one section, tagged `overview`, is its `content`. None edited since the load (`updated_at = inserted_at`) |
| section tags | the ten field names and `overview`; no section has two tags |
| Oak Compendium preferred, no text | 4: × *deamii*, *dumosa*, *parvula*, *wislizeni* |
| Oak Compendium rows not preferred | 6, all empty, all on hybrids with an Oaks of the World row (× *cravenensis*, × *humidicola*, × *jackiana*, × *leana*, × *riparia*, × *sterilis*) |
| species with two preferred rows | 2 (× *joorii*, × *walteriana*: Oak Compendium and Oaks of the World; editing step 1's clean-up import not yet applied in this copy) |
| species with no Oak Compendium row | 607 of 733 |

## 1. What shows: the rule

**A species shows Oak Compendium's entry when its preferred source is Oak Compendium** (its Oak Compendium row has `is_preferred`). That is "switched". The entry is its sections, its conclusions and the references they cite, and it replaces Oak Compendium's `species_sources` text on the public page. A species not switched shows no Oak Compendium tab and none of its entry, whatever its sections and conclusions hold: until the switch, Jeff's entry is private, seen only in the preview (section 4). This is the species model's "switching a species to Oak Compendium is how Jeff's entry goes live", made literal.

**The other sources' tabs stay**, as the intermediate page has them. A species shows its preferred source's tab first and opens on it. A switched species keeps its Oaks of the World and Sibley tabs and the Compare button. "Never a mix" holds tab by tab: no tab combines two sources (question 1).

**A tab for a source other than Oak Compendium shows its text as today**: its common names and `species_sources` fields. That source's claims don't show (question 2).

Everything public on a switched species is published the moment it is saved in the workbench, as the model says (no publishing system). A section half-rewritten on a switched species is on the site as it stands.

## 2. Oak Compendium's tab, on a switched species

The tab's `:field`s in order:

1. **Common names:** Oak Compendium's (the `names` rows of source 3), as today.
2. **Its sections**, in Jeff's order (position), one `:field` each. The label is the first tag (table below), and the text is Markdown through `Oaks.Markdown` in `oc-prose`, as today's fields are. A section with blank text doesn't show. The provenance and agent-text flag never show: an agent-assembled section shows as today's text does, and stays on the workbench's problems list (the model).
3. **Traits:** its conclusions, in vocabulary order, in one `:field` "Traits", grouped by root part (leaf, acorn, bud, twig, bark, flower, plant…, in part order). Each row is a character: its name as the workbench titles it below the root part ("upper surface: vestiture", "cup scale color"), then its values in order, each with its tags; then the certainty word unless it is sure or unset ("probable", "tentative", "unconfirmed"); then the note in serif, as plain text with its line breaks. Values read as the workbench writes them: a term's name; a measure as "(2) 3–4 (5) cm"; a hybrid's relative value as "intermediate between the parents", "beyond the parents" or "like *Q. alba*" (the parent through `<.sci_name>`). A conclusion with no values and no note doesn't show, and a group with no rows doesn't show. Traits come after the sections (question 3).
4. **References:** what the entry's conclusions and sections cite that can be public. These are the source of each cited claim, once each, by name (`<.work_title>`, linked to its page on the site), and each cited iNat observation ("iNaturalist observation 123456", linked to iNat). A citation of material shows nothing at all: no quote, no count, no mention. A quote is material text and stays private. The model leaves "which material is ever public" open, and this step makes none public.

The tab's icon link and its empty state are as today. A switched species with no common names, sections or traits (the four with no text) reads "No text from Oak Compendium yet.", and the page opens on the next tab with content.

**Section labels.** A field-name tag takes today's field label, so the cut-over reads the same. Any other tag is shown as written, with its first letter capitalized and `-` or `_` as spaces. An untagged section is labelled "Notes".

| Tag | Label |
|---|---|
| `range` | Geographic range |
| `growth_habit` | Growth habit |
| `leaves`, `flowers`, `fruits`, `bark`, `twigs`, `buds` | Leaves, Flowers, Fruits, Bark, Twigs, Buds |
| `hardiness_habitat` | Hardiness and habitat |
| `miscellaneous` | Additional information |
| `overview` | Overview |
| any other | as written, capitalized |

**The page around the tabs** follows the same rule. Each item below is about the tabs shown:

- **Title common name:** the first common name in the shown tabs, in their order (a species not switched skips Oak Compendium's).
- **Not-covered notice:** it shows unless the species is switched and its entry has a section or a trait. The four empty switched species keep the notice, as today.
- **Opening tab:** the address's `?source=`, else the first tab with content.
- **Sources section:** it lists the shown tabs' sources.

## 3. The read model: `Oaks.Entries`

A new module, `Oaks.Entries`: the public entry of a species, meaning what its page shows from its sources. It owns no tables, like `Oaks.Search`. It reads `Species`, `Sources`, `Sections`, `Claims`, `Vocabulary` and `Citations` through their public functions, and **never `Oaks.Materials` or `Oaks.Workbench`**.

- `Entries.for_species(species, opts)` returns `%{tabs: [tab], opens: source_id | nil, covered: boolean, common_name: {name, source} | nil, switched: boolean}`. A tab is `%{source:, url:, content:}`. Its content is `{:text, species_source}` for another source, or `{:entry, entry}` for Oak Compendium's. An entry is `%{common_names:, sections: [%{label:, text:}], traits: [%{part:, rows: [row]}], references: %{sources: [Source.t()], observations: [integer()]}}`. `preview: true` treats the species as switched (section 4). It needs no Oak Compendium row: without one, the tab is built from the source alone.
- `Entries.switched?(rows)`: whether the species' Oak Compendium row is preferred. Oak Compendium is found by kind (`Sources.get_source_by_kind("oak_compendium")`).
- `Entries.for_taxon(taxon)`: its sections as `%{label:, text:}` and the newest `updated_at` (section 6).
- `Entries.oak_compendium_fields(species)`: the switched species' sections by field tag, for the source comparison (section 7).

What it needs from the contexts:

- **`Citations.references(%{claims: ids, sections: ids})`**, new: the cited claims' ids and the cited observation ids of those citers, with no material id, span or quote in its result. This is the one public read of `citations`. `Citations`' moduledoc and rules.md W3 change to say so: quotes and material citations reach no public route, and `references/1` is the public read.
- **`Claims.source_ids(claim_ids)`**, new: each cited claim's source, which `Entries` resolves through `Sources`.
- **Value text moves into `Oaks.Claims`.** `value_label/3`'s term, measure and relative cases, `measure_parts/1` and `number/1` move from `Oaks.Workbench` to `Oaks.Claims` (or `Oaks.Claims.ValueText`), returning a relative value as data (`{:like_parent, species_id}`, `:intermediate`, `:beyond_parents`) for the page to set the name. The workbench calls them there and its output doesn't change (its tests and doctests stand). This keeps one formatter and keeps the public side out of `Oaks.Workbench`.
- `Species.ordered_sources/1`, `default_source/1`, `covered?/1` and `common_name/1` stay for the workbench. `Entries` builds on `ordered_sources/1`. `covered?/1`'s only caller (the species page) moves to `Entries`, so it goes. The workbench header's "On the site:" reads `Entries` (section 5), so the workbench and the site agree.

## 4. The preview

**`/species/:name?preview=1`, for an editor:** the public page as it will read once switched. It is the same LiveView and the same components, with `Entries.for_species(species, preview: true)`: Oak Compendium's tab first and open, its entry whatever the row says. The title row's `:meta` gains a dashed Preview stamp (`<.status_tag class="border-dashed uppercase">`, as the library's Draft example), titled "Oak Compendium's entry as it will show once switched; not public". The tab clicks and the common name's source mark keep `?preview=1` (`source_path/2` carries it).

- **Logged out, the parameter is ignored:** the page is the public page, with no stamp and no hint. `handle_params` reads `socket.assigns.current_scope` and drops it otherwise.
- **On a switched species** the preview is the public page plus the stamp.
- **From the workbench:** the species header's "public page" link gains "preview with Oak Compendium" beside it (a new tab) when the species isn't switched.

A preview on the public route, not a workbench copy of the page, means what Jeff previews is exactly what will show: one template, one read model.

## 5. The switch, and back

**To Oak Compendium:** the workbench species header shows "On the site: Oaks of the World · public page · preview with Oak Compendium · Switch to Oak Compendium". Switch asks inline first, as the workbench's deletes do: "Oak Compendium's entry goes public now: its 5 sections and 12 traits, in place of Oaks of the World's text as the first tab." Keep (or Esc) keeps it. Confirm calls **`Sources.prefer_oak_compendium(scope, species)`**, new. It takes the scope first and refuses without an editor's. It makes the species' Oak Compendium row when there is none (an empty row: no text, no URL; editing step 1's refusal stands for every other way of making one), and sets it preferred, which clears the others. It is the one path that creates an Oak Compendium row outside the import. Most species (607) have none, so without it no new species could ever switch.

**Back:** a switched species' header reads "On the site: Oak Compendium · public page · switch back to…", a select of its other source rows in the source order, with the same inline confirm ("Oak Compendium's entry leaves the site; Oaks of the World's text shows first."). It calls `Sources.update_species_source/3` with `is_preferred: true` on that row. The Source text panel's preferred checkbox does the same as today. Unticking Oak Compendium's preferred there leaves the species with no preferred row: not switched, Oak Compendium's tab hidden. Nothing is deleted either way; the entry stays in the workbench.

The event is `w:switch` (`to`: `"oak_compendium"` or a source id), added to `Writes.events/0` and handled by `OaksWeb.Workbench.SourceTextEditor`, which owns the preferred flag. The confirm is `wb:confirm` (what `switch`). After a write the page refreshes `:record` and broadcasts, as the source text's writes do.

## 6. The taxon page: sections in place of `content`, now

**`TaxonomyLive` shows the taxon's sections in place of `taxa.content`**, in this pass (question 5). A taxon has no preferred source and its only text is Oak Compendium's, so there is no switch: its sections show as saved. "About this <level>" stays the `<.section_heading>`. Under it come the sections in order, in `oc-prose`; when there is more than one, each after the first is headed by its label (`<.section_heading level="h3">`). The note reads "Updated <date>", the newest section's `updated_at`. At the cut-over that reads 2026-12-09 (the load) where today's reads 2026-11-19, the one visible change: the text is identical. A taxon with no sections shows no About section, even with `content`. No such taxon exists today: all 12 with `content` have a section.

`taxa.content` then shows nowhere public. It stays editable in the workbench as the text Jeff builds sections from (editing step 2). Its panel's note changes from "as the public page shows it" to "not shown on the site: the taxon's sections are". The public API's taxon JSON (off the air) keeps `content` until the API changes with the model.

## 7. The source comparison

`SpeciesCompareLive` follows the rule. On a switched species, Oak Compendium's column fills each field from its sections tagged with that field's name (joined in position order when several), from `Entries.oak_compendium_fields/1`. Sections with other tags and traits don't show there. On a species not switched, Oak Compendium isn't offered. At the cut-over this reads exactly as today.

## 8. The cut-over: all at once

**Recommended: all at once, by the rule** (question 4). The 120 species with Oak Compendium preferred are switched by definition, so at the ship their Oak Compendium tab reads from sections, conclusions and citations instead of the frozen `species_sources` text. Exactly what changes for them, from this copy:

- **116 with sections:** the same text, labels, order and Markdown as today. The sections were loaded from that text, unedited, in field order, and a field-name tag takes the field's label. No visible change.
- **4 with no text:** unchanged (the empty tab, the notice).
- **Anything Jeff writes in production before the ship goes public at the ship:** every section he has edited since the load, every conclusion and every reference on these 120. That includes *nigra*, *montana*, *alba* and *shumardii*, which are already switched. The v1 plan's "preview, then switch" never applies to them.
- **Not switched:** the 6 empty, non-preferred Oak Compendium tabs on hybrids disappear. × *joorii* and × *walteriana* keep Oak Compendium.
- **The taxon pages:** the same text; the Updated date (section 6).

**Per species** would mean first switching the 120 back to another source by import and having Jeff switch each again. That takes 116 species' text off the site meanwhile, and the 11 with no other source would show no text at all. It only makes sense if Jeff wants a gate per species before any of his new work shows. The preview below gives him that look for all 120 at once.

**The cut-over report.** Before the ship, on the fresh production copy Jeff previews, the build lists for each switched species what differs from today's public page: sections whose text differs from the Oak Compendium field of the same tag (or with a non-field tag), and its conclusions and citations. It is read-only, from the local copy, so no change to the data. Jeff reads it beside the preview (`make dev BRANCH=workbench-2 PORT=4460` on that copy), which *is* the site after the ship.

## 9. Components and the Impeccable process

**Used as they are** (docs/COMPONENTS.md):

| Need | Component |
|---|---|
| tabs, their fields and empty state | `<.source_tabs>` |
| section text | `<div class="oc-prose">` in a `:field`, as today |
| references | `<.ruled_rows columns={1}>` with `<.work_title>` (as the Sources section) and a `:row href=` per observation |
| names in values | `<.sci_name abbreviate weight="regular">` |
| the Preview stamp | `<.status_tag>` dashed, in the header's `:meta` |
| taxon sections | `<.section_heading>` (h2, and `level="h3"` for later sections), `oc-prose` |
| notice, title row, photos, band | as today |

**New, first, as its own change: `<.trait_rows>`** (DesignComponents). DESIGN.md's distinguishing-trait row (Ruled Lists), in its plain first form, without standing marks or quotes: a 132px Archivo trait name beside its values on hairlines; values in the frame face (Archivo 700, lining figures) with each value's tags in small Archivo ink-3; the certainty word in Archivo ink-3; the note under the values in the serif. One `:group` per root part with its label, each with `:row`s; one column on phones. `<.list>` almost fits, but sets its values in the serif, and restyling it on the page is forbidden (U2), so the library gains the component. It is shown in `/dev/components` (a leaf group with a term, a measure with tags, a relative value, a probable conclusion with a note), with its COMPONENTS.md row, and reviewed by Jeff before the page uses it. Taxon pages later grows it into the full row (the derived-value tag, the quote, the standing mark).

**The process (Large):**

1. **Decision page.** Impeccable (`impeccable:impeccable`) extends `design/prototype/species-today.html` with these states, on real taxa: a switched species with sections only (today's 116, read from the copy); one with traits (term, measure with tags, a hybrid's relative value, a tentative one, a note) and references (illustrative values, marked so); an empty switched species; the editor's preview with its stamp; and a taxon page with two sections. It offers options where this spec leaves room: the trait row's look, where Traits stand in the tab (question 3), and the References field. Jeff picks, and his choices are recorded here under Decided.
2. **The component** (`<.trait_rows>`), as above: its own branch from `workbench-2`, merged after Jeff's look in `/dev/components`.
3. **The build** (sections 1–8, 10): one branch from `workbench-2`.
4. **Checks:** Impeccable's detector clean on the changed public files; a look at 1400px and 400px on a switched species, one not switched, its preview, an empty switched species, a hybrid with relative values and a taxon page; then Impeccable's finish review (`impeccable-finish-reviewer`) against the approved prototype and DESIGN.md, and its fixes. Then `make done-checks` and the reuse review, as for any code.

## 10. What stays private, and the router walk

Private, and never on a public route:

- **Material:** its text, its links and every citation of it, quotes included. `Entries` never calls `Materials`, and `Citations.references/1` returns no material.
- **A species not switched:** its sections and conclusions, except to an editor in the preview.
- **The workbench's own fields:** a section's provenance and agent-text flag, a claim's `made_by`, `checked_at`, quote, page and value as written, and the research source's claims except as a named reference.

`test/oaks_web/material_privacy_test.exs` grows:

- **The world's species is switched** (its Oak Compendium row preferred). Its section and conclusion already cite the marker passage. They also cite a claim of another source and an observation, so the walk's species page renders the entry.
- **A positive control:** logged out, the species page shows the section's text, the conclusion's value and the cited source's name, so the walk proves it reached the entry while refusing the marker.
- **A second species, not switched,** whose section holds a second marker (`zqdraft…`). Logged out, `/species/<it>` and `/species/<it>?preview=1` never show it. Logged in, `?preview=1` shows it, proving it would be seen, and never shows the material marker. The walk's `:name` stays the switched species, and these requests are explicit, beside the walk.
- **The taxon page:** the world's taxon gets a section citing the marker passage. `/taxonomy/*path` shows the section and never the marker.

## 11. Tests

Fixtures build every row. No test reads seed rows.

- **`Entries` (DataCase):**
  - Switched or not, by the Oak Compendium row's preferred flag and by kind.
  - A species with sections but not switched shows no Oak Compendium tab. With `preview: true` it does, with no Oak Compendium row at all.
  - Tab order, the opening tab, the common name and `covered`, each against today's behaviour on a species not switched.
  - Sections in position order, blank ones skipped, every label rule.
  - Traits in vocabulary order: parts by position, nested parts, characters by position. Each value kind with tags; certainty words (none for sure or unset); notes; an empty conclusion skipped.
  - References: cited claims' sources once each, by name, observations, and a material citation contributing nothing.
- **`Citations.references/1`:** claims and observations only; a material citation and its quote never in the result.
- **The value text move:** the workbench's existing tests and doctests pass unchanged; `Oaks.Claims` tests cover the relative value as data.
- **Species page (LiveView):**
  - A switched species whose Oak Compendium `species_sources` text differs from its sections shows the sections and never the old text.
  - Traits and references render.
  - Another source's tab is as today.
  - A species not switched hides Oak Compendium's tab and entry.
  - The four-empty case keeps the notice.
  - `?preview=1`: logged out it is the plain page with no stamp; for an editor it has the stamp and the entry first, and tab patches keep it.
- **Source comparison:** Oak Compendium's column from sections by field tag when switched; not offered when not switched.
- **Taxon page:** sections in place of `content` (a fixture whose `content` differs, which never shows), labels after the first section, the Updated date, no About section without sections.
- **The switch (workbench):**
  - Switch makes the Oak Compendium row when missing and sets it preferred, clearing the others; the confirm counts sections and traits.
  - Switch back makes the chosen row preferred.
  - The header and "On the site:" follow.
  - A second tab refreshes.
- **Scope and W1:**
  - `editor_scope_test.exs` covers `Sources.prefer_oak_compendium/2`: refused for a nil scope and one without a user, nothing changed.
  - `writes_test.exs` forges `w:switch` with no editor's scope.
- **Privacy:** section 10.
- **The library:** `<.trait_rows>` renders its slots, with its `/dev/components` entry covered by `dev_components_live_test.exs`. Conformance passes, and the `app.css` budget doesn't grow (its CSS goes in `components.css`).

## 12. Done when

`make done-checks` passes, the reuse review records a pass, and Impeccable's finish review passes. On a fresh production copy in the preview (port 4460), Jeff has:

1. Read the cut-over report and opened *alba* and *nigra* logged out: Oak Compendium's text reads as on the site today, plus whatever he has written since.
2. Written a section and a few traits with citations on a species not switched, seen nothing of them logged out, and seen them in its preview (from the workbench's link) with the Preview stamp.
3. Switched it, seen its entry logged out (sections, Traits, References, with no quote or material), then switched it back and seen Oak Compendium's tab gone.
4. Switched a species with no Oak Compendium row.
5. Opened *Lobatae*'s taxon page and seen its section.
6. Compared sources on a switched species.

Then `workbench-2` ships.

## Open questions for Jeff

1. **Other sources' tabs on a switched species.** The model says a species shows its preferred source "and only that"; the intermediate page (Phase 4, your choice) shows every source in tabs, and "preferred" only picks the first. **Recommend: keep the tabs**, the preferred one first and open; no tab mixes sources. Dropping them would take Oaks of the World's text off 109 switched species at the ship. Taxon pages decides afresh ("other sources behind a disclosure").
2. **Another source's claims on its tab.** **Recommend: no**, not in this pass. Its claims are extracted from the very text the tab shows, and most are an agent's, unchecked. Showing research claims is Taxon pages' field marks ("claims with their sources").
3. **Where Traits stand in Oak Compendium's tab.** **Recommend: after the sections**, grouped by part, then References; the decision page shows the alternative of each part's traits after the section of its field (leaves' traits after Leaves, through `Oaks.Workbench.Fields`' map).
4. **The cut-over.** **Recommend: all at once** (section 8): the 120 switched species read exactly as today at the ship, and anything you write on them before then goes public with it. You read the cut-over report with the preview first. The alternative is per species, by an import that switches the 120 back first; it costs their text on the site until you switch each.
5. **Taxon pages' sections now.** **Recommend: now** (section 6). The text is identical, it is small, and otherwise your taxon sections stay invisible until the Taxon pages phase while `content` and the sections drift apart.
6. **The research source by name in References.** Your research source is "Jeff Clark (field research)". Phase 4 says the site never labels its own data with your name, but this is a research source like any flora, and it is already listed by that name on the public sources pages. **Recommend: show it by its name** like every source; rename it in the workbench's sources page if you'd rather it read otherwise.
7. **A tag that keeps a section off the site** on a switched species. **Recommend: none for now.** The preview is the gate before the switch, and after it everything is published as saved, as the model has it; add one if you find you need it.

## Not in this step

Step 5's open questions and problems list; comparisons (step 3) and the inbox (step 4); the full taxon page (Taxon pages: fragment and reader, distinguishing traits, field marks, standing marks, look-alikes); a hybrid's parents' conclusions beside its own; any material public; dropping Oak Compendium's frozen `species_sources` text or `taxa.content`; the public API (off the air), whose species and taxon JSON keep today's fields until it changes with the model; moving `is_preferred` onto the taxon (Taxonomy).
