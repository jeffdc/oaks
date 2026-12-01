# The species model (draft)

What a species entry is, as data: the entities, their fields and how they relate. A draft for Jeff to mark up, written 2026-12-01 from the [workbench session](workbench.md); items marked **Open** are not decided. It describes the target, not today's schema, and names no tables yet.

## The shape in one paragraph

There are two layers. The **research** layer holds what every source says (claims, with their evidence) and Jeff's raw **material**; nothing in it is ever resolved, and sources may disagree forever. The **conclusions** layer is Jeff's own: his trait statements, comparisons and prose, each able to cite the research it rests on. The site and the book show his published conclusions, and fall back to a preferred source where he has none yet. Traits are described with a shared **vocabulary**, so conclusions and claims can be filtered and compared. **Taxa and names** come from iNaturalist, with Jeff's departures.

## Taxa and names

| Entity | Fields | Notes |
|---|---|---|
| Taxon | rank, parent, accepted name, author, iNat id (optional), title common name (a pointer to one of its names) | iNat is the source of truth for names, synonymy and common names. Jeff picks the title common name, and creates taxa iNat lacks (*Q. hemisphaerica* × *Q. laevis*), which gain an iNat id if iNat adds them. Varieties and subspecies are child taxa. |
| Name | taxon, kind (accepted, synonym, common, misapplied), text, authority, source | Extends today's `names` table. |
| Parentage | hybrid, parent A, parent B, source | A relationship, sourced like a claim. A species lists its hybrids; it holds nothing else about them. |

A hybrid is a taxon like any other, with the same conclusions and comparisons. Its workspace shows its parents' conclusions beside its own, slot by slot. **Open:** whether a hybrid's trait value can be stated relative to its parents ("intermediate", "as in *laevis*").

## Sources and research

| Entity | Fields | Notes |
|---|---|---|
| Source | kind (book, flora, paper, website, database, iNaturalist, dataset, legacy), title, authors, partial date, citation, URL | Today's 5 sources plus the spreadsheet's 13 works. Oak Compendium is the source of Jeff's conclusions. |
| Claim | source, taxon, character (for a trait), value as written (verbatim), normalized terms or measure (optional, often agent-proposed), quote, page or URL, date stated | One source's statement about one taxon. Kinds: trait, range place, status, description (a source's own prose, verbatim: today's `species_sources` text). Never edited into agreement with anything. |
| Material | kind (iNat comment, ID remark, manuscript paragraph, review note, workbench note), text (verbatim), date, URL, iNat observation, authorship (Jeff, cited, not Jeff), set aside, duplicate group, triage state (new, triaged) | Jeff's raw words; private. Arrives daily (capture) and is triaged daily. |
| Material link | material, taxon, role (about, mentions, compares), and optionally a character, comparison or open question | Many to many, and editable: a comment on a *montana* observation that compares it with *michauxii* links to both. Jeff's 2026-11 keep/drop sorting carries forward as links and set-aside flags on the originals. |
| Observation | iNat observation id, photos, licence, roles (exemplar, evidence, illustrates a character) | Builds on today's `images`. |

## The vocabulary

| Entity | Fields | Notes |
|---|---|---|
| Part | name, parent part | A tree: leaf › lower surface; acorn › cup › scales; twig; bud; bark; branch; plant (for growth form, habitat, phenology). |
| Property | name, kind (categorical, measure, count, presence), unit, definition | Defined once and reused across parts: vestiture, color, shape, texture, size, lobes, teeth, secondary veins, lenticels, exfoliation. |
| Character | part × property, with its own label and order | The slot a claim or conclusion fills: "leaf lower surface vestiture", "acorn cup scales color", "plant habitat". Only the pairs that make sense exist. Habitat, growth form and phenology are characters too, so one mechanism covers them. |
| Term | property, name, definition, broader term | The values a categorical property allows (glabrous, puberulent, tomentose, stellate…). |
| Term mapping | source wording → term | How a source's words map onto terms ("hairless" → glabrous), as gallformers' `trait_term_mappings`. |

**Open, the central problem: qualifying a value** (when, how often, on which leaves). A fixed list is too rigid. The v1 stance is not an answer: a value can carry loose qualifier tags Jeff makes up as he goes, the note carries everything else, and a periodic review promotes tags that recur into the vocabulary. The workbench is the instrument for finding the structure.

## Conclusions (Oak Compendium)

| Entity | Fields | Notes |
|---|---|---|
| Trait conclusion | taxon, character, values (terms, or a measure written (abs min) min–max (abs max) with unit, each with qualifier tags), note (optional, Jeff's words), certainty, citations, publish state | Jeff's statement for one slot. The values feed the ID tool and the filters; the note, where there is one, feeds the book. |
| Range conclusion | taxon, place, native or introduced, citations, publish state | Broad places first (state, province, country); observation points later, from iNat. |
| Status | taxon, IUCN category, assessment and year | Always sourced to IUCN; no conclusion of Jeff's. |
| Comparison | an unordered pair of taxa, publish state | One per pair, the same from either side: made on *phellos*, it shows and edits identically on *imbricaria*. |
| Distinction | comparison, character (optional) or a free aspect ("gestalt", "habitat"), the state for each taxon, reliability (diagnostic, strong, suggestive, weak), conditions, note, citations, order | Written as each side's state ("*phellos*: …; *imbricaria*: …"), never from one side's view, so it reads correctly from both. A species' look-alikes, ranked, come from its comparisons. |
| Section | taxon, section (overview, history, ID summary…; **Open:** the list), text, citations, provenance (typed by Jeff, inserted from material, imported from a source), publish state | Jeff's prose. It may come in through the import. |
| Open question | taxa, characters or comparisons it concerns, text, status (open, settled, dropped), evidence for and against (claims, material, observations), dates | A research lead, followed daily ("unconfirmed: pentagonal buds?"). Settling one usually changes a conclusion. |

Every conclusion, distinction and section keeps its earlier versions with their dates, so a changed view (the *montana* buds) is history, not loss. Certainty is a short scale (sure, probable, tentative, unconfirmed: **Open** wording). Citations point at claims, material passages (with the span quoted) or observations.

## What is shown

- **The site and the book** show Jeff's published conclusions, comparisons and sections. Where he has none for a character, they show the preferred source's claim, marked as that source's. **Open:** whether the preferred source is chosen per species (as today's `is_preferred`) or per character.
- **The book** is the facts (the trait part can be generated in vocabulary order, as DELTA does), the notes on the facts that have one, and the prose sections.
- **The research** is public as far as possible: claims with their sources. Material stays private; a published conclusion may quote the passage it cites. **Open:** which material, if any, is ever public.

## Checks the workbench keeps (its problems list)

- A distinction whose state for a taxon disagrees with that taxon's own conclusion for the same character.
- A conclusion with no citation, or marked tentative or unconfirmed.
- An open question with new evidence since it was last looked at.
- New material not yet triaged.
- A character a taxon's look-alikes have and it doesn't.

## Today's data in this shape

- `species_sources` text: description claims per source and field, verbatim. Agents propose trait claims from it (Oaks of the World's semicolon clauses extract well), which Jeff checks after a dry run.
- The spreadsheet's 4 literature sheets: trait and measure claims from its 13 works, with the Excel date cells decoded. Jeff's lobe and secondary vein counts: **Open**, see below.
- `compendium-notes` snippets: material, with links and set-aside flags from Jeff's 2026-11 sorting; his contradiction calls and review notes as material (review notes) linked to the taxa.
- The Oak Compendium text on the site today: **Open**, see below.

## Open questions

1. **Qualifiers:** above; the v1 stance, loose tags that harden, is a way to learn, not an answer.
2. **Jeff's own data:** are his counts, and his observations generally, a research source ("Jeff's counts", a dataset) that his conclusions cite, or conclusions directly?
3. **Today's Oak Compendium site text** (125 species, partly agent-assembled in 2026-11): research claims under a dated legacy source, or draft conclusions for Jeff to accept?
4. **Preferred source:** per species or per character.
5. **Sources that compare** (Sibley's "base U-shaped vs V on *laurifolia*"): claims on a comparison, or description claims only?
6. **Prose sections:** the list.
7. **Versions:** every save kept, or only what was published?
8. **Hybrid values** relative to the parents.
