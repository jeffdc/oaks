# Section kinds

Oak Compendium's prose sections get a fixed list of kinds, each tied to the traits it describes, so writing a section puts the right traits at hand. Planned with Jeff on 2026-12-10 from his preview of `workbench-2`. **Status:** steps 1 to 4 built (branches `section-kinds`, `section-sheet`); the list of kinds and their traits is for Jeff to review.

**Why.** Writing a leaves section today shows every trait the species has, 40 rows and more, with the leaf traits somewhere in the middle; the hard-won trait information is there but not at hand. A section is open-ended (its label is its first tag, free text), so nothing ties it to the traits it describes.

**What it reopens.** "Prose is any number of tagged sections" and "tags start loose and tighten" were settled in the [species model](species-model.md) (Jeff, 2026-12-01 and 2026-12-02). Jeff reopens it here: sections get fixed kinds and lose their tags. Recorded in [decisions.md](../architecture/decisions.md) when this is built.

## Decided (Jeff, 2026-12-10)

- **A fixed list of kinds, in code.** A new kind, or a change to what a kind's traits are, is a code change and a deploy; there is no UI for it.
- **A kind maps to trait categories.** A category is a root part of the vocabulary (plant, bark, branch, twig, bud, leaf, flower, acorn, trunk), which is well known and won't change; a new character under a part joins its kind's traits with no further work. Plant is a grab bag (growth form beside habitat beside flowering time), so a kind can also name single plant characters.
- **One section per kind** for a species, in the list's order. The up and down arrows go.
- **Tags go.** The kind labels the section and is what the site, and the book later, choose sections by.
- **Taxa keep one kind, Overview.** Taxa have no traits in the workbench.
- **Trait information gets into the text three ways:** the trait list filters to the section's kind and shows more there; a click inserts a trait's value at the cursor and cites it; and a draft assembles the section's traits into starter text (below).

## The kinds

The starting list is the old site fields (`species_sources`' text columns), which every existing section already carries as its one tag. Jeff to review the names, the order and where each trait goes.

| # | Kind (key) | Label | Traits |
|---|---|---|---|
| 1 | `range` | Geographic range | none (ranges wait for the place scheme, [Ranges and maps](ranges-and-maps.md)) |
| 2 | `growth_habit` | Growth habit | plant: growth form, height, plant size (relative), crown shape, crown density, growth rate; trunk |
| 3 | `leaves` | Leaves | leaf; plant: fall color |
| 4 | `flowers` | Flowers | flower |
| 5 | `fruits` | Fruits (acorns) | acorn |
| 6 | `bark` | Bark | bark |
| 7 | `twigs` | Twigs and branches | twig; branch |
| 8 | `buds` | Buds | bud |
| 9 | `hardiness_habitat` | Hardiness and habitat | plant: habitat, hardiness, hardiness zones |
| 10 | `phenology` | Phenology | plant: leaf-out time, flowering time |
| 11 | `notes` | Notes | every trait |
| | `overview` | Overview | taxa only; no traits |

Jeff, 2026-12-10: phenology is a new kind, with leaf-out time and flowering time; trunk goes with growth habit; branch goes with twigs, so that kind is "Twigs and branches"; fall color goes with leaves; miscellaneous becomes Notes. Phenology's place in the order, and the "Twigs and branches" label, are for Jeff to confirm.

**Every character belongs somewhere.** A test fails when a character is in no kind but `notes`: one under a mapped part never is, so only a new plant character needs a decision. As built in step 1, the test (`kinds_test.exs`) checks that each root part but plant, and each plant character the list names, is in exactly one kind besides `notes`; tests have no vocabulary of their own to read, so a new plant character in the data is not caught by it. As built in step 2, the workbench catches it instead: a character in no kind but `notes` (`Kinds.for_trait/1` is nil) is marked "in no section kind; only Notes" on the character block's fold, in the trait view.

## The data

- **`sections.kind`**, text, one of the keys above. Checked by the changeset, not by a CHECK constraint: SQLite can't change a CHECK without rebuilding the table, and a new kind is a deploy anyway. As built, the column is nullable in the table: SQLite adds a NOT NULL column only with a default, and `sections` can't be rebuilt while `citations` points at it; the changeset requires it, and the migration refuses to finish with a section left without one.
- **One per kind:** unique indexes on `(species_id, kind)` and `(taxon_id, kind)`.
- **The migration sets `kind` from the section's one tag,** with `miscellaneous` becoming `notes`; no section starts as `phenology`. On the production copy of 2026-12-10, all 319 sections have exactly one tag, each an old field name or `overview`, and no species has two of a kind. Sections Jeff has added since, untagged or tagged otherwise, would stop the migration; check a fresh production copy before deploy and settle any by hand in the workbench first.
- **`section_tags` is dropped,** with `Oaks.Sections.SectionTag` (a retirement), `Sections.list_tags/0`, `add_tag/3` and `remove_tag/2`. **`position` is dropped** with `Sections.move/3`: the kind's place in the list orders sections.
- **`kind` never changes** once a section is made, like its subject and provenance.
- **The import** takes `kind` on `sections` and loses `section_tags` ([docs/import.md](../import.md)).
- **The migration** (`20261210…_give_sections_kinds`) raises, changing nothing, when a section has no tag or several, a tag that isn't a kind for its subject, or a second section of one kind. Its `down` puts `section_tags` and `position` back from the kinds (`notes` becoming `miscellaneous`, positions in the list's order). Run on a copy of the 2026-12-10 production copy, it gave every one of the 319 sections its tag's kind, and rolled back and forward again cleanly.

## The code

- **`Oaks.Sections.Kinds`**, the one list: each kind's key, label, order, whether it's for species or taxa, and its traits (root part keys and single character keys). `Kinds.traits?(kind, key)` answers whether a trait belongs to a kind, and `Kinds.for_field/1` maps an old site field to its kind.
- **Labels.** A section's label is its kind's, from `Kinds`, on the public pages and in the workbench. As built, the old fields' labels stay where they label the old fields: `Oaks.Entries`' `@field_labels` for other sources' text tabs, and the source comparison's and the API schemas' field labels; the comparison finds Oak Compendium's text for a field from the section of its kind (`notes` for miscellaneous). `Oaks.Workbench.Fields` stays: it places material and source text in the navigator, which is a different job.
- **The public pages** show sections in kind order under the kind's label; the compare page matches sections by kind instead of by first tag.

## The workbench

**Sections list.** Sections in kind order. "+ add" lists the kinds the species doesn't have yet; picking one makes it. The tag chips and the arrows go. The section's heading is its kind's label.

**From material.** "New section from this" becomes "add to section ▸ <kind>": the material's text is appended to that kind's section (made if missing) and the section cites the material. The kind is preselected from the material's field where it has one (`Fields`). As built, a material item has no field of its own, only the parts and characters its links place it at: the kind preselected is that of the first of them with one besides `notes` (`Kinds.for_trait/1`), else `notes`. On a taxon page the choice is only Overview, and "new section from the selection" in the site text becomes "add the selection to the overview", which appends the passage to the overview (made if missing) and flags it agent text, as the 2026-11 load's sections are.

**The trait list, filtered by kind.** With a section open, the trait list on the right shows only that kind's traits, with "all traits" one click away (and back). Filtered:

- every trait of the kind is listed, including those with nothing yet, so the gaps show;
- each row shows sources' values open, not folded;
- the filter box and "mine / all sources" still work within it.

As built in step 2: the heading reads "<kind label> traits", or "All traits" with the switch on all; the switch ("<kind label> traits / all traits") goes back to the kind's view whenever another section opens. `notes` doesn't narrow (it has every trait), so with it open the list is the unfiltered one, with no switch; `range` says it has no traits, with the switch. A trait with nothing yet reads "nothing yet", linked to the trait editor, and has nothing to unfold unless material is placed at it. Rows show open in the kind's view and folded in all traits', as before; each view keeps its own folds and opens through writes, and opening another section opens its rows again. With "mine", the traits with nothing yet hide like those with only sources' claims; the "n characters have nothing yet" line counts the kind's.

**Insert at the cursor.** Each value in the trait list (Oak Compendium's conclusion, or a source's claim) can be inserted into the text where the cursor is, as the trait's name and value ("leaf length 10–20 cm", "leaf shape obovate; elliptic"; Jeff, 2026-12-10), and the section cites that claim. The text editor keeps its cursor through the insert, and the insert saves like typing.

As built in step 3: "insert" sits beside cite and pin on the conclusion and on each source's claim in a row's details, only with a section open and only for a claim that says something (not a conclusion with no value yet). The trait's name is the character's own label (`characters.label`: "leaf length", "cup color", "lower surface: color"), not the navigator's path title; labels already name their part and none repeats across the vocabulary as of 2026-12-10. The value is the text the list shows for the claim, on one line. The server cites the claim (once: citing it again makes no second citation) and sends the text to the textarea's `SectionText` hook, which puts it in at the cursor or over the selection, leaves the cursor after it and saves it through the same debounced change as typing, under the same lock. No space is added around it.

**Draft from traits.** A button on a section assembles its kind's conclusions, in navigator order, into starter text (one line per trait: "Leaf length 10–20 cm."), inserted at the cursor, each line's claim cited. Only conclusions, not sources' claims. Generated words are not Jeff's, so a draft sets the section's "agent text" flag until he marks it reworked.

As built in step 4: "draft from traits" sits under the section's text, with how many conclusions it would draft, for the kinds with traits of their own (not notes, range or overview); with none to draft from it says "no conclusions to draft from yet" instead. A line is the step 3 insert text with its first letter capitalized and a period unless it ends with one; a conclusion with no value yet is left out. The lines go in at the cursor through the same insert as step 3, and in one transaction the section cites each line's conclusion (once) and is flagged agent text (`Editing.draft_section/3`). A second draft inserts the lines again and cites nothing new.

## Steps

1. **Kinds and the data:** `Kinds`, the migration, tags and positions gone, the import, the public pages and the workbench's sections list.
2. **The filtered trait list.**
3. **Insert at the cursor.**
4. **Draft from traits.**

Each is a piece branch merged into `workbench-2`, or into its successor if `workbench-2` has shipped.

## Open

- Phenology's place in the order, and the label "Twigs and branches".
- Whether the agent text flag is the right mark for a draft, or whether a draft wants its own ("assembled, not yet written").
