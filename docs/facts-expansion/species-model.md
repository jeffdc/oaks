# The species model (draft)

What a species entry is, as data: the entities, their fields and how they relate. Worked out with Jeff in the [workbench session](workbench.md), 2026-12-01 and 2026-12-02; items marked **Open** are not decided. It describes the target, not today's schema, and names no tables yet.

## The shape in one paragraph

Everything is a **claim** with a **source**: entering a source means extracting its facts into claims (Jeff, 2026-12-08), and only Jeff writes prose. Sources disagree, and nothing resolves them. Jeff has two sources of his own: **Oak Compendium**, whose claims are his conclusions (his traits, comparisons and prose), and **his research data** (his counts, his observations, what his iNat comments state), an ordinary research source like any flora. His conclusions cite the claims and material they rest on. Each species shows one **preferred source**, never a mix: Oak Compendium once Jeff switches the species to it, another source until then. Jeff's raw **material** (his comments, remarks, manuscript and notes) is private evidence, not claims. Traits are described with a shared **vocabulary** so claims can be filtered and compared. **Taxa and names** come from iNaturalist, with Jeff's departures. There is no publishing or versioning system: what is in a field that shows on the site is published, and all of it is, in some way, always a draft (Jeff, 2026-12-02).

## Taxa and names

| Entity | Fields | Notes |
|---|---|---|
| Taxon | rank, parent, accepted name, author, iNat id (optional), title common name (a pointer to one of its names), preferred source | iNat is the source of truth for names, synonymy and common names. Jeff picks the title common name, and creates taxa iNat lacks (*Q. hemisphaerica* × *Q. laevis*), which gain an iNat id if iNat adds them. Varieties and subspecies are child taxa. |
| Name | taxon, kind (accepted, synonym, common, misapplied), text, authority, source | Extends today's `names` table. |
| Parentage | hybrid, parent A, parent B, source | A relationship, sourced like a claim. A species lists its hybrids; it holds nothing else about them. |

A hybrid is a taxon like any other, with the same claims and comparisons, and its workspace shows its parents' conclusions beside its own, character by character. A hybrid's trait value may be stated relative to its parents (below).

## Higher taxa

Sections, subsections and complexes (all real taxa, complexes included) are mostly text (Jeff, 2026-12-02): prose (one section, its overview, since [Section kinds](section-kinds-plan.md)), open questions, and the material aimed at them, which is targeted at the group whenever it can be (1,142 of Jeff's snippets are tied only to sect. *Lobatae*). Their traits are not inherited by the species in them, since there are too many exceptions, and the tool has no comparisons between groups: telling sections apart is worth learning where it works, but it is not a rule that generalizes across every section and species. They open in the same workspace as a species.

## Sources and research

| Entity | Fields | Notes |
|---|---|---|
| Source | kind (book, flora, paper, website, database, iNaturalist, dataset, Jeff's research, Oak Compendium, legacy), title, authors, partial date, citation, URL | Today's 5 sources, the spreadsheet's 13 works, Jeff's research data, and later candidates such as OakNames (the International Oak Society's checklist: authorities, publications, synonymy, hybrid parentage, distribution by state; parked, 2026-12-02: Jeff, an IOS member, will ask them once he knows what he needs). |
| Claim | source, taxon, kind, character (for a trait), value as written (verbatim), values (terms, a measure or a relative value; optional, often agent-proposed), quote, page or URL, date stated | One source's statement about one taxon. Kinds: trait, range place, status, comparison (below), and a rare text-only remark for a fact that fits no character (naming history and the like). Sources' prose is not kept as claims: today's `species_sources` text is input to extract facts from (Jeff, 2026-12-08), shown on the public site until a species' facts replace it. Never edited into agreement with anything. Oak Compendium's claims carry more (Conclusions, below). |
| Material | kind (iNat comment, ID remark, manuscript paragraph, review note, workbench note), text (verbatim), date, URL, iNat observation, authorship (Jeff, cited, not Jeff), set aside, duplicate group, triage state (new, triaged) | Jeff's raw words; private. Arrives daily (capture) and is triaged daily. A claim of Jeff's research source cites the passage it comes from. |
| Material link | material, taxon, role (about, mentions, compares), and optionally a character, comparison or open question | Many to many, and editable: a comment on a *montana* observation that compares it with *michauxii* links to both. Jeff's 2026-11 keep/drop sorting carries forward as links and set-aside flags on the originals. |
| Observation | iNat observation id, photos, licence, roles (exemplar, evidence, illustrates a character) | Builds on today's `images`. |

## The vocabulary

| Entity | Fields | Notes |
|---|---|---|
| Part | name, parent part | A tree: leaf › lower surface; acorn › cup › scales; twig; bud; bark; branch; plant (for growth form, habitat, phenology). |
| Property | name, kind (categorical, measure, count, presence), unit, definition | Defined once and reused across parts: vestiture, color, shape, texture, size, lobes, teeth, secondary veins, lenticels, exfoliation. |
| Character | part × property, with its own label and order | The slot a claim fills: "leaf lower surface vestiture", "acorn cup scales color", "plant habitat". Only the pairs that make sense exist. Habitat, growth form and phenology are characters too, so one mechanism covers them. |
| Term | property, name, definition, broader term | The values a categorical property allows (glabrous, puberulent, tomentose, stellate…). |
| Term mapping | source wording → term | How a source's words map onto terms ("hairless" → glabrous), as gallformers' `trait_term_mappings`. |

**A value** is one of: terms, a measure written (abs min) min–max (abs max) with its unit, or, for a hybrid, a value relative to its parents (intermediate, as in one parent, beyond both). Any value can carry **qualifier tags** (when, how often, on which leaves). Qualifying values is the central unsolved problem, and the approach is to start loose and tighten (Jeff, 2026-12-02): Jeff makes tags up as he goes, the note carries everything else, and tags that recur are promoted into the vocabulary.

## Conclusions (Oak Compendium's claims)

Oak Compendium's claims are Jeff's conclusions. Citations only ever go from Oak Compendium (a conclusion or a section) to another source's claim, a material passage or an observation; no other source's claim cites anything (Jeff, 2026-12-08). They have the claim's shape, plus a note (optional, Jeff's words; the book prints it), how sure he is, and citations (other sources' claims, material passages with the span quoted, observations). They hold his current view: how it changed is in his dated research claims and material (the *montana* buds), not in a version history.

| Entity | Fields | Notes |
|---|---|---|
| Trait | taxon, character, values with qualifier tags, note, certainty, citations | The values feed the ID tool and the filters. |
| Range | taxon, place, native or introduced, citations | Broad places first (state, province, country); observation points later, from iNat. |
| Status | taxon, IUCN category, assessment and year | Always IUCN's claim; Jeff makes none. |
| Comparison | an unordered pair of taxa, source | One per pair and source, the same from either side: made on *phellos*, it shows and edits identically on *imbricaria*. Any source may compare (Sibley's "base U-shaped vs V on *laurifolia*"); Oak Compendium's are Jeff's. |
| Distinction | comparison, character (optional) or a free aspect ("gestalt", "habitat"), the state for each taxon, reliability (diagnostic, strong, suggestive, weak), conditions, note, citations, order | Written as each side's state ("*phellos*: …; *imbricaria*: …"), never from one side's view, so it reads correctly from both. A species' look-alikes, ranked, come from its comparisons. |
| Section | taxon, kind, text, citations, provenance (typed by Jeff, inserted from material, imported, assembled by an agent) | Prose. One per kind for each taxon, from a fixed list of kinds, each tied to the traits it describes; a higher taxon has one, its overview (Jeff, 2026-12-10, [Section kinds](section-kinds-plan.md), in place of the tags first planned here). The book and the site choose sections by kind. It may come in through the import. |
| Open question | taxa, the characters or comparisons it concerns, text, status (open, settled, dropped), evidence for and against (claims, material, observations), dates | A research lead, followed daily ("unconfirmed: pentagonal buds?"). Settling one usually changes a conclusion. |

Certainty is a short scale (sure, probable, tentative, unconfirmed: wording **Open**).

## What is shown

- **Each species shows its preferred source's data and only that** (Jeff, 2026-12-02: no mixing). Switching a species to Oak Compendium is how Jeff's entry goes live; every field Oak Compendium has then shows, and is published by being there.
- **The book** is the facts (the trait part can be generated in vocabulary order, as DELTA does), the notes on the facts that have one, and the prose sections chosen by kind.
- **The research** is public as far as possible: claims with their sources. Material stays private; a shown conclusion may quote the passage it cites. **Open:** which material, if any, is ever public.

## Checks the workbench keeps (its problems list)

- A distinction whose state for a taxon disagrees with that taxon's own Oak Compendium trait for the same character.
- A conclusion with no citation, or marked tentative or unconfirmed.
- A section assembled by an agent that Jeff hasn't reworked.
- An open question with new evidence since it was last looked at.
- New material not yet triaged.
- A character a taxon's look-alikes have and it doesn't.

## Today's data in this shape

- `species_sources` text: description claims per source and field, verbatim. Agents propose trait claims from it (Oaks of the World's semicolon clauses extract well), which Jeff checks after a dry run.
- The spreadsheet's 4 literature sheets: trait and measure claims from its 13 works, with the Excel date cells decoded. Jeff's lobe and secondary vein counts: claims of his research source.
- `compendium-notes` snippets: material, with links and set-aside flags from Jeff's 2026-11 sorting; his contradiction calls and review notes as material (review notes) linked to the taxa.
- The Oak Compendium text on the site today, partly agent-assembled: Oak Compendium's sections and claims, as drafts (Jeff, 2026-12-02). They show as they do today, and the agent-assembled ones stay on the problems list until Jeff reworks them.
- The prose on higher taxa (12 sections, subsections and complexes), where most agent-written text is: Oak Compendium sections, as drafts, the same way.

## Open questions

1. **Which material,** if any, is ever public.
2. **Certainty** wording.
