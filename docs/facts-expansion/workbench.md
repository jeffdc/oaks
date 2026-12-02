# Species workbench

The design session that comes before any more code in the [Facts expansion](README.md) (Jeff, 2026-11-29; [decision](../architecture/decisions.md)). The workbench is Jeff's console for one species: he populates its structured traits and writes its prose, with what every other source says, his material and external references (BONAP maps, floras) at hand. It should be information dense, quick to navigate and well tooled, like a skilled woodworker's workspace. Designing it tests the data model: if the workbench can't be built on the model, the model is wrong.

The data model being worked out in this session is in [species-model.md](species-model.md).

## Decided (Jeff, 2026-11-29)

- **A species entry is structured traits and open-ended prose.** Traits sit under a part path (leaves: shape, vestiture of the upper and lower surface and petiole, lobes, vein axil domatia; bark: color, texture; acorn: cap shape, vestiture, scales; nut shape, vestiture) and must support filtering in the ID tool. The exact vocabulary can wait.
- **Facts follow gallformers' model:** a fact is the claim, each source's statement is an attribution on it, newer work wins once Jeff accepts it, prose is each source's description fact. Seeing what other sources say about a species, and bringing that data in, is a large part of the workbench, even though few sources are newer than Jeff's.
- **A printed field guide** from Jeff's prose and facts is the long-term goal.
- **Material** is everything the entries are synthesized from: the site's existing text, Jeff's iNat comments and ID remarks, the book draft, the research spreadsheet, and more later.
- **2026-12-01, superseding the standing rule above:** research and Jeff's conclusions are two layers. Sources' claims stay side by side with their evidence and are never resolved; Oak Compendium's statements are Jeff's conclusions, citing the research, and are what the site and the book show, with a preferred source as the fallback during the transition. Comparisons (how two taxa differ, by which traits, how reliably) are their own kind, since most identification is elimination. Jeff's statements carry how sure he is. The trait editor is one tool in the workbench, not its main screen. Jeff's tooling need not follow the public design system: function over form.
- **2026-12-01, the entry:** the book is facts, notes on some facts (not every one) and prose sections. Hybrids are a relationship: a hybrid has parents, and a species only lists its hybrids; authoring is interesting from the hybrid's side, since a hybrid carries some mix of its parents' traits. iNaturalist is the source of truth for names, synonymy and common names, except that Jeff picks the common name in the page title, and Jeff creates taxa iNat lacks (e.g. the unnamed *Q. hemisphaerica* × *Q. laevis*, awaiting an iNat curation request). Qualifying trait values (when, how often) is the central unsolved problem; a fixed list of conditions is too rigid, and it stays open.
- **2026-12-01, comparisons:** most identification narrows to a handful by an ad hoc dichotomous approach, which presumes knowledge most people lack. Jeff compares the species in hand with others, but each comparison is between two taxa, and it must hold from both sides: a *Q. phellos* vs *Q. imbricaria* comparison made on *phellos* applies equally to *imbricaria*.
- **2026-12-01, use cases by frequency:** daily: capture new material, quick lookup, triage material, follow a lead or open question, settle a trait, write a comparison, write prose, publish and preview. Weekly: bring in a new source, revise after new evidence, review gaps. Rarely: build an entry from nothing (seeded from Oaks of the World), taxonomy upkeep. Never: one trait across many species; Jeff works one species at a time. Using the data while identifying on iNat is the ID tool's job, on the roadmap, not the workbench's.
- **2026-12-02, writing:** writing a species' prose is a core use: the writing view keeps the species' current traits at hand, each opening to its details (sources, material, citations, comparisons), as part of the workbench.
- **2026-12-02, shortcuts:** the browser owns ⌘K, so the palette needs another key; gallformers uses S outside a text field. The keyboard scheme is still to be worked out.
- **Test species:** *Quercus nigra* first, *Q. montana* as the contrast.
- **Jeff's earlier review is kept:** his keep/drop sorting, rescues, contradiction calls and review notes from the 2026-11 pass (in `compendium-notes/`) carry forward, re-pointed at the original texts rather than the agent paraphrases they were made on.
- **The 2026-11 sorting table and tree were for a one-time pass** and are not a model for the everyday tool.
- **The research spreadsheet's "Lobatae Lobes" and "Quercus 2nd" sheets are Jeff's own data:** lobes per side, and secondary veins per side, which sometimes but not always line up with lobes.

## What the material holds (2026-11-29)

- **The site** (production copy): 125 species with Oak Compendium text (median 176 characters, mostly comparative ID notes, with a "Lobes per side" line); Oaks of the World on 514 species (semicolon-delimited, close to structured, no bark, twigs or buds); Sibley on 47 (short bullets, inches); one Sargent row.
- **Jeff's iNat material** (`compendium-notes/data/snippets.jsonl`): 4,111 usable texts (874K characters) from 2020 to 2026 across 111 species, 100 to 350 for the best-covered. Mostly diagnostic comparisons tied to one observation, often hedged; few general descriptions. Each is tied to a taxon by Jeff's ID on the observation, the community ID or a mention, which is weaker for comparisons; 1,142 are tied only to sect. *Lobatae*.
- **The book draft** (Scrivener, `Oaks.scriv`): a 91-species skeleton by region and section with about 10 real eastern accounts, no headings such as Leaves or Bark; the "Learning the Oaks" chapters (taxonomy, terminology, documenting what you see).
- **The research spreadsheet** (`Oak Research.xlsx`): literature values from 13 named works for *laurifolia*, *hemisphaerica*, *nigra* and *phellos*, in 17 columns that are a first draft of a trait vocabulary (leaf width and length, petiole and its vestiture, domatia, margins, vestiture, shape, bud size and description, twigs, acorn, acorn length, cup, scales, bark); ranges written as "(2)3-4(5)" and the like, some turned into dates by Excel. Jeff's lobe counts for 25 *Lobatae* and secondary vein counts for 21 sect. *Quercus* species. Its 13 works are not yet sources in the database.

## Questions for the session

- **Comparisons and hedges.** Most of Jeff's material says how one species differs from another, often tentatively. A fact says a taxon has a trait value; how the model holds "these distinguish A from B", look-alikes and ID tips, and how sure a claim is.
- **The unit of work:** one species at a time, one trait across many species, or both.
- **What is on screen together:** the trait grid (traits by source, Jeff's column editable), material, prose, external references, photos and observations; and how a hundred or more texts per species are filtered, searched and marked used or set aside.
- **The actions and their keyboard flow:** copy another source's value, modify and copy, deny, insert a quote from material, mark reviewed, the next species.
- **How a session ends:** saved on each edit, or held as a change set applied when done, as gallformers does.
- **Where it lives:** in the site, editor-only, or apart from it.
