# Section kinds

Oak Compendium's prose sections get a fixed list of kinds, each tied to the traits it describes, so writing a section puts the right traits at hand. Planned with Jeff on 2026-12-10 from his preview of `workbench-2`. **Status:** draft; the list of kinds and their traits is for Jeff to review.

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
| 2 | `growth_habit` | Growth habit | plant: growth form, height, plant size (relative), crown shape, crown density, growth rate; trunk; branch |
| 3 | `leaves` | Leaves | leaf; plant: leaf-out time, fall color |
| 4 | `flowers` | Flowers | flower; plant: flowering time |
| 5 | `fruits` | Fruits (acorns) | acorn |
| 6 | `bark` | Bark | bark |
| 7 | `twigs` | Twigs | twig |
| 8 | `buds` | Buds | bud |
| 9 | `hardiness_habitat` | Hardiness and habitat | plant: habitat, hardiness, hardiness zones |
| 10 | `miscellaneous` | Additional information | every trait |
| | `overview` | Overview | taxa only; no traits |

Placements to confirm: trunk and branch under growth habit (or bark and twigs); leaf-out time and fall color under leaves; flowering time under flowers. Whether `miscellaneous` should be renamed (Notes?) now that its label is no longer the old field's.

**Every character belongs somewhere.** A test fails when a character is in no kind but `miscellaneous`: one under a mapped part never is, so only a new plant character needs a decision.

## The data

- **`sections.kind`**, text, not null, one of the keys above. Checked by the changeset, not by a CHECK constraint: SQLite can't change a CHECK without rebuilding the table, and a new kind is a deploy anyway.
- **One per kind:** unique indexes on `(species_id, kind)` and `(taxon_id, kind)`.
- **The migration sets `kind` from the section's one tag.** On the production copy of 2026-12-10, all 319 sections have exactly one tag, each an old field name or `overview`, and no species has two of a kind. Sections Jeff has added since, untagged or tagged otherwise, would stop the migration; check a fresh production copy before deploy and settle any by hand in the workbench first.
- **`section_tags` is dropped,** with `Oaks.Sections.SectionTag` (a retirement), `Sections.list_tags/0`, `add_tag/3` and `remove_tag/2`. **`position` is dropped** with `Sections.move/3`: the kind's place in the list orders sections.
- **`kind` never changes** once a section is made, like its subject and provenance.
- **The import** takes `kind` on `sections` and loses `section_tags` ([docs/import.md](../import.md)).

## The code

- **`Oaks.Sections.Kinds`**, the one list: each kind's key, label, order, whether it's for species or taxa, and its traits (root part keys and single character keys). `Kinds.characters?(kind, character_key)` answers whether a trait belongs to a kind.
- **One set of labels.** The public labels now in `Oaks.Entries` (`@field_labels`), `SpeciesCompareLive` and the API schemas come from `Kinds`. `Oaks.Workbench.Fields` stays: it places material and source text in the navigator, which is a different job.
- **The public pages** show sections in kind order under the kind's label; the compare page matches sections by kind instead of by first tag.

## The workbench

**Sections list.** Sections in kind order. "+ add" lists the kinds the species doesn't have yet; picking one makes it. The tag chips and the arrows go. The section's heading is its kind's label.

**From material.** "New section from this" becomes "add to section ▸ <kind>": the material's text is appended to that kind's section (made if missing) and the section cites the material. The kind is preselected from the material's field where it has one (`Fields`).

**The trait list, filtered by kind.** With a section open, the trait list on the right shows only that kind's traits, with "all traits" one click away (and back). Filtered:

- every trait of the kind is listed, including those with nothing yet, so the gaps show;
- each row shows sources' values open, not folded;
- the filter box and "mine / all sources" still work within it.

**Insert at the cursor.** Each value in the trait list (Oak Compendium's conclusion, or a source's claim) can be inserted into the text where the cursor is, as written in the list ("10–20 cm", "obovate; elliptic"), and the section cites that claim. The text editor keeps its cursor through the insert, and the insert saves like typing.

**Draft from traits.** A button on a section assembles its kind's conclusions, in navigator order, into starter text (one line per trait: "Leaf length 10–20 cm."), inserted at the cursor, each line's claim cited. Only conclusions, not sources' claims. Generated words are not Jeff's, so a draft sets the section's "agent text" flag until he marks it reworked.

## Steps

1. **Kinds and the data:** `Kinds`, the migration, tags and positions gone, the import, the public pages and the workbench's sections list.
2. **The filtered trait list.**
3. **Insert at the cursor.**
4. **Draft from traits.**

Each is a piece branch merged into `workbench-2`, or into its successor if `workbench-2` has shipped.

## Open

- The list of kinds, their labels and their traits (above).
- Whether the agent text flag is the right mark for a draft, or whether a draft wants its own ("assembled, not yet written").
- What the inserted text says: the value alone, or the trait's name with it ("leaf length 10–20 cm").
