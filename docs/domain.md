# The domain

What the things in the Oak Compendium are and how they relate, in the domain's own terms. Why they are this way is in [the decisions](architecture/decisions.md).

## The shape

The Oak Compendium describes the oaks (genus *Quercus*) and their hybrids. What is known about a species is a set of **claims**, each what one **source** says about it. Sources disagree, and nothing resolves them. Jeff's conclusions are the claims of his own source, **Oak Compendium**, and cite what they rest on. Traits are stated in a shared **vocabulary**, so claims can be compared. Jeff's raw notes are **material**: private evidence, not claims.

```mermaid
flowchart LR
  Taxon -->|contains| Species
  Species -->|hybrid of| Species
  Source -->|makes| Claim
  Claim -->|about| Species
  Claim -->|fills| Character
  Character -->|of| Part
  Character -->|of| Property
  Property -->|allows| Term
  Claim -->|values| Term
  Section -->|about| Species
  Section -->|about| Taxon
  OC["Oak Compendium's conclusions and sections"] -.->|cite| Claim
  OC -.->|cite| Material
  OC -.->|cite| Obs[iNat observation]
  Material -->|linked to| Species
  Material -->|linked to| Taxon
  Observation -->|of| Species
  Observation -->|of| Taxon
  Material -.->|written on| Observation
```

## Taxa and species

**A taxon** is a group above the species: the genus, then subgenera, sections, subsections and complexes, each inside the rank above it.

**A species** sits in the lowest taxon it belongs to. Varieties and subspecies are species too, placed under the species their name starts with. A species has synonyms, common names (each given by a source) and, optionally, its IUCN Red List category.

**A hybrid** is a species marked as one, named (× *kerneri*) or written as a formula. When both parents are known it points at them, and each parent lists its hybrids. Otherwise it is a species like any other.

**iNaturalist is the taxonomic backbone:** names, placement and synonymy follow it, except where Jeff departs from it, as in the taxa iNat lacks that he creates.

**Higher taxa are mostly text:** an overview and the material aimed at the group. Claims are about species only; a species doesn't inherit its group's traits, and groups aren't compared with each other.

## Sources

**A source** is a work that says things about oaks. Its kind is book, flora, paper, website, database, iNaturalist or dataset, or one of Jeff's two, each a single source: **Oak Compendium**, his conclusions and prose, the only source with sections and the only one that cites; and Jeff's research, the source named **Field Research**, his evidence (counts, observations), whose claims are like any source's.

**A source's text about a species** is its description as written, under the site's fixed headings, with its common names and a link. The public site shows it and claims are extracted from it; it is not itself a claim.

**The preferred source** of a species is the one its page opens on; there is at most one. **Switching a species to Oak Compendium** makes Oak Compendium its preferred source, so its page opens on Jeff's entry, which replaces Oak Compendium's older text for it. Until then the species shows no Oak Compendium entry, though an editor can preview it.

## Claims

**A claim** is what one source says about one species on one character. There is one per source, species and character, so a source's several statements on a character are several values of one claim. A source's claim keeps its wording as written, with an optional quote, page or link, and when it was stated.

**Values** are the wording parsed, when it parses: one or more terms ("glabrous or puberulent"); one measure, (absolute min) min–max (absolute max) in a unit, a count being a unitless measure in whole numbers; or, for a hybrid, one value relative to its parents: intermediate, like one parent (named), or beyond both. Wording that doesn't parse ("very short") has no values.

**Qualifier tags** ("young leaves", "shade") may qualify any value: loose words, made up as needed.

**Checked or unchecked:** a claim records who made it (Jeff, the extraction code or an agent) and whether Jeff has checked it. Claims Jeff makes or edits are checked; extracted ones arrive unchecked.

Claims state traits; range and status claims are provided for but not yet used.

## Conclusions

**A conclusion** is an Oak Compendium claim: Jeff's current view of one character of one species. It has values and no wording, an optional note in his words, a certainty (sure, probable, tentative or unconfirmed), and citations.

## The vocabulary

**A part** is a place on the plant, in a tree: leaf › lower surface; acorn › cup › scales. The plant itself is a part, for growth form, habitat and phenology.

**A property** is a kind of observation, reused across parts (vestiture, color, length). Its kind is categorical, measure, count or presence; a measure has a unit.

**A character** is a part × property pair that makes sense, with its own label ("leaf lower surface vestiture"): the slot a claim fills. A part's characters are listed alphabetically, by label without the part's name in front; its sub-parts alphabetically by name; and the root parts in a fixed reading order, the plant first. Only meaningful pairs exist, and a part may have a property twice under different labels (cup outer and inner vestiture).

**A term** is one of the values a property allows (glabrous, puberulent, tomentose), with an optional definition and broader term.

**A term mapping** maps a wording onto a term of a property ("hairless" → glabrous), for every source alike.

**Merging terms:** a near-duplicate term is merged into another of the same property, which takes its values, mappings and narrower terms, and its name as a wording.

## Sections

**A section** is Oak Compendium's prose about a species or a higher taxon, of one fixed kind; a subject has at most one section of each kind. A species' kinds, in order: geographic range; growth habit (the trunk, growth form, size and crown); leaves (with fall color); flowers; fruits (acorns); bark; twigs and branches; buds; hardiness and habitat; phenology (leaf-out and flowering); and notes. A kind covers the traits named with it, range none, and notes every trait.

A higher taxon has one kind, its **overview**. A section records how it came in, and is flagged while it holds agent-written words Jeff hasn't reworked.

## Citations

**A citation** goes from an Oak Compendium conclusion or section to a claim of any source, an item of material (whole, or a passage quoted exactly), or an iNaturalist observation. A source's claim never cites anything. Citations are private like material: the public site lists only the cited claims' sources and the cited observations.

## Material

**Material** is Jeff's texts, kept exactly as written: iNat comments, identification remarks, manuscript paragraphs, review notes and workbench notes. It is private: only the workbench shows it.

**Triage:** new material waits to be triaged; material Jeff never looked at is unreviewed; the rest is triaged. An item can be set aside, and duplicates are grouped under an original.

**A link** says what an item is about, mentions or compares: one species or higher taxon, optionally narrowed to a character or a part. An item can have many links.

## Observations

**An observation** is one oak on iNaturalist, one individual, kept once in the workbench with what iNat says of it (when and where, its photos, iNat's taxon and Jeff's ID, its annotations) and Jeff's comments on it, which are material. It is of one taxon, at any rank, which Jeff chooses, iNat's by default; it can show traits or parts, look like other taxa, and carry tags, on the whole observation or on a trait or part. Jeff sets one aside when it isn't useful, and its comments go with it. Observations of anything but an oak aren't kept. Like material, observations show only in the workbench for now.

## What the public site shows

**A species' page** shows each source's text in a tab of its own, never mixed, opening on the preferred source or else the first with text. A switched species opens on Oak Compendium's entry: its sections, its conclusions as traits grouped by part with their notes and any certainty short of sure, and its references. Other sources' claims and all material never show.

**A taxon's page** shows its place in the tree, its species, and its Oak Compendium sections. A taxon has no preferred source.

## How data comes in

Bulk data (extracted claims, material, vocabulary, sections and the rest) comes in through [the import](import.md): a dry run Jeff reads, then the same change applied whole or not at all. Day-to-day editing is in the workbench, Jeff's own tool.

## What isn't there

- No publishing or versioning: what is in a shown field is published, and all of it is, in some way, a draft.
- No resolution between sources: no current value, and no standing of one source over another.
- Comparisons between species (look-alikes and what tells them apart) are planned and not built.
