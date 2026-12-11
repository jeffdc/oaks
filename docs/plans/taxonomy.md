# Taxonomy

Taxa, names, hybrids and varieties as one real tree linked to iNaturalist. Species and higher taxa become taxa, and everything keyed to a species today moves to its taxon.

## Done when

- Every current species row is a taxon with names, loaded through the import after Jeff reads its dry-run report.
- Hybrids have sourced parentage.
- Varieties and subspecies are child taxa with a stored rank.
- Taxa carry iNat ids.
- Today's pages, and the public API's tests, pass through an adapter.
- Everything keyed to a species (claims, sections, material links, images, names, `species_sources`, and comparisons and open questions once they exist) points at taxa, repointed by one migration with one species-to-taxon map.

## Decided

- iNaturalist is the taxonomic backbone. Jeff picks the title common name and creates the taxa iNat lacks (*Q. hemisphaerica* × *Q. laevis*), which gain an iNat id if iNat adds them.
- Varieties and subspecies are taxa with their own pages under their species.
- Complexes are real taxa.
- Hybrid parentage is a sourced relationship: a hybrid has parents, and a species only lists its hybrids.
- A hybrid, intersectional ones included, sits at the lowest rank both parents share.
- Conservation status is IUCN's claim, with its assessment; Jeff makes none.
- The move is an import Jeff checks from its dry run; a migration may only put the same data in a new shape.

## The work

1. **Taxa, names and ancestry.** Ranks including subspecies, variety, nothospecies and formula hybrid; names with status (accepted, synonym, misapplied, common) and authorship, extending the `names` table; a closure table; the iNat id. Port gallformers' `Taxa.Ancestry`, tree validator and `NameNormalizer`.
2. **Hybrids and parentage.** Named and formula hybrids are taxa; `parent1_id` and `parent2_id` become parentage claims sourced as legacy data.
3. **Species into taxa.** Parse names (×, formula, misspellings), infraspecific names to child taxa, autonyms, synonyms to names, and fix the stored-data problems below in the same move.
4. **iNat backbone sync.** Fetch the *Quercus* taxonomy from the iNat API, diff it, and propose the changes as an import, dry run first; departures are recorded with Jeff's basis note.
5. **Taxon editorial fields.** External links, editable; conservation status with its assessment; the title common name.
6. **Compatibility adapter.** Today's pages and the public API read the new model; synonym redirects keep working.

## Stored data the move fixes

- Malformed synonyms: a citation stored as a name (`J. Arnold Arbor. 29(1): 40. 1948 palustris x phellos`), two names in one entry (`tauzin, tauza`), `lunglinge(x) nsis Hu`, and `acutissima subsp chenii (Nakai) A.Camus 1934` (subsp without its dot).
- Nine hybrids store several synonyms in one string joined by `=` (× *audleyensis*, *kinseliae*, *mellichampii*, *morehus*, *rolfsii*, *runcinata*, *sternbergii*, *subintegra*, *succulenta*), so the species page and search show them as one garbled name.
- About 300 infraspecific names (*acutissima kingii* and the like) are stored without their rank, so the species list can't print var. or subsp.

## Open

- Which source the legacy parentage is attributed to, now that sources have no legacy kind.
- Requiring a parent for every non-root taxon, so no save or import can orphan a section, subsection or complex (it drops out of the tree and its page 404s). Today's `Taxon.changeset` doesn't, because the import and some test fixtures create parentless sections.
- How the intermediate species page reads the new model: through the adapter, or moved onto it directly.
- How images, which belong to a species row today, move to taxa.
- Moving the preferred source (today's `is_preferred` on a species' source row) onto the taxon.
- OakNames (the International Oak Society's checklist: authorities, publications, synonymy, hybrid parentage, distribution) as a source: parked until Jeff knows what he needs from it.
