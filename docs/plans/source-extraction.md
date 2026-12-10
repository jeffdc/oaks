# Source extraction

Every source's prose becomes claims, through a general, repeatable tool Jeff runs with an agent outside the app. The tool is built (`tools/extract/`); how to run it is in [its runbook](../../tools/extract/README.md). What is left is running it, source by source.

## Decided

- **General and repeatable.** The same tool takes every source Jeff has and every new one he gets: a book, a flora, a paper, a website. A new kind of source adds an adapter.
- **Outside the app, provider agnostic.** Any agent can follow the runbook; the scripts beside it make no network or model calls. It reads a fresh production copy and writes only through the import, dry run first. The app makes no LLM calls.
- **Code first, then an agent.** Code splits a source's text into clauses and parses what it can; an agent maps the rest to characters and terms. Every wording Jeff accepts becomes a term mapping, so each source leaves less to the agent for the next.
- **Extracted claims arrive unchecked** until Jeff checks them, edits them, or they are in a batch's sample when it applies.
- **Batches** are about 50 species; Jeff reads every claim of 5 whole species, beside the source's text and the clauses left unextracted, before a batch applies.
- **A clause that fits no character** is grouped by theme into proposed characters and terms, which Jeff approves before any claim is made on them. What he turns down stays unextracted and is listed, never silently dropped.
- **An existing claim wins.** Where a source already has a claim on a species and character, the extraction leaves it and lists any value that differs.
- **Not extracted for now:** range text (it waits for [Ranges and maps](ranges-and-maps.md)'s places); Oaks of the World's miscellaneous field, apart from an occasional trait-like clause (placement and synonymy come from iNat, and hybrid parentage waits for [Taxonomy](taxonomy.md)).
- **Jeff's own prose** (his Oak Compendium sections that aren't flagged as agent text) is extracted as claims of his research source, which his conclusions then use or cite in the workbench. No conclusion is ever made by extraction.
- **A run's files stay outside git** (`compendium-notes/extractions/`): a source's text may be under copyright, and Jeff's notes are private.
- **The public site keeps showing a source's text** until a species' facts replace it.

## The runs

1. **The pilot:** *nigra*, *montana*, *phellos*, *laurifolia*, *hemisphaerica*, *imbricaria*, *alba*, *rubra*, *velutina*, *falcata*, *macrocarpa* and *michauxii*, with Oaks of the World, Sibley, the spreadsheet's claims that have words but no values, and Jeff's own sections. Its vocabulary round, then its claims, checked as any batch.
2. **North America,** in batches of about 50, Oaks of the World and Sibley together.
3. **The rest of the world,** and Sargent's one entry.
4. **New sources** as Jeff gets them, each with an adapter if it needs a new one.

## Open

- Whether a source's original text is kept once its facts are extracted: decided per source when its extraction is done.
