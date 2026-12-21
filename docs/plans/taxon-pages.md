# Taxon pages

The public taxon pages from the prototypes, on real data: species, hybrid, variety and higher taxa. Needs [Taxonomy](taxonomy.md). It replaces the intermediate species page and the plain rendering of a switched species' Oak Compendium entry.

## Done when

- Species, hybrid, variety and higher-taxon pages all use one template on real data, following the prototype.
- Comparisons work at `?vs=`, the reader at `?read=`.
- Impeccable's finish review passes.

## Decided

- One template for every taxon page; its sections show by the data there is, not by whether Jeff has covered the taxon.
- Comparisons are a mode of the taxon page at `?vs=`, deep-linkable; the write-up reader is at `?read=`.
- Varieties and subspecies have their own pages under their species.
- A species shows one source at a time, its preferred one, never a mix. There are no standings, so DESIGN.md's standing marks (agree, differs, unreviewed) and the field marks table's "other sources behind a disclosure" are decided afresh here with Jeff.
- The fragment-and-reader component is built in heartwood's `heartwood_ui`, which both apps use, and themed in oaks by an adapter block. Gallformers' ID Notes (`gall_live.ex`: an excerpt with Read, a modal reader with A-/A+, Copy link, and a `?read=` deep link) is its design source.
- Large UI work: the full Impeccable process, including its finish review.

## Design input

`design/prototype/shumardii.html`, `compare.html`, `x-riparia.html`, `hypoleucoides.html`, `acutissima.html` and `shumardii-sources.html`; the taxon page brief in `.impeccable/surfaces/design-prototype-shumardii-html.md`; DESIGN.md and `.impeccable/design-full.md`.

## Where it starts from

The intermediate species page (`design/prototype/species-today.html`) left these waiting: the write-up fragment and reader, the field marks table, what sets a taxon apart (ranked traits), look-alikes, the comparison at `?vs=`, accepted and misapplied name status, and the range map's place. Where it departs from the prototype by Jeff's choice (source tabs, all text shown, two columns), this plan decides afresh with him. The library pieces it added (`photo_columns`, `source_tabs`, `ruled_rows`, `hybrid_rows`, `comma_list`, `not_covered_notice`, `cite_line`, the photo viewer) are available.

## The work

1. **Components first,** added to the library and reviewed in `/dev/components`:
   - The DESIGN.md devices not yet built: the derived-value line with its Archivo tag ("Lobes per side 3–4 · counts"), the 3px ochre differs underline on a comparison row, the key-difference star, kbd hints on action buttons, and the reversed ochre-on-ink label plate (ID tip).
   - The page parts `app.css` still repeats across pages: ruled rows (sources, articles, search, species list), italic empty states (taxon, search, comparison, species list) and option buttons (the comparison source picker, the articles tag filter). As components they shrink `app.css` toward nothing.
   - The fragment-and-reader component.
2. **Taxon page.** Prototype `shumardii`: breadcrumb and siblings menu, title, write-up fragment and reader, distinguishing traits, look-alikes, hybrids, field marks, range list and map place, names, sources, cite.
3. **Comparison mode.** Prototype `compare`: `?vs=` on the taxon page, key-difference stars, the ID tip row.
4. **Hybrid and infraspecific pages.** Prototype `x-riparia`: a hybrid between its parents, with its parents' conclusions beside its own; variety pages under their species.
5. **Taxonomy browse, the species list and the sources pages,** on the new model.
6. **API ETag and Cache-Control plug.** `OaksWeb.Plugs.ApiCache`, from gallformers' `lib/gallformers_web/plugs/api_cache.ex`: the body's MD5 as the ETag, 304 on a matching If-None-Match, skipped for status 400 and above. Done when a repeat GET with the returned ETag gets a 304.

## Bugs and ideas

- The IUCN status stamp has no source mark (IUCN 2024-2 with its assessment), though DESIGN.md's Status Tag and the prototype show one. Taxonomy's editorial fields (conservation status with its assessment) supply it.
- Backlinks ("Referenced in") on taxon pages: the articles and taxa that reference this one, each with a type icon and title, hidden when there are none.

## Open

- Which of the intermediate page's choices carry over to the full template.
