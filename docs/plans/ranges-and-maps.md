# Ranges and maps

Range claims per place, then the map on the taxon page. Needs [Taxonomy](taxonomy.md).

## Done when

Taxa have sourced range claims per place, and the taxon page draws a map from them.

## Decided

- Any source can supply range data.
- A range claim is a taxon, a place and native or introduced, with its source. Broad places come first (state, province, country); observation points come later, from iNat.
- The taxon page reserves the map's place beside the range list (`design/prototype/shumardii.html`).
- Range text is not extracted from sources' prose until the place scheme exists.
- Research-grade observation points are their own store, apart from Jeff's observations, sharing only the iNat fetch (`Oaks.INaturalist`'s paged search); at full scale they are likely to come from GBIF rather than the iNat API.

## The work

1. **Boundary data.** GeoJSON or TopoJSON for countries, states and provinces, and counties. Candidates: Natural Earth, GADM, geoBoundaries. Compare file size, licensing (it must allow use on a public site) and granularity. Done when a dataset, or a combination, is chosen with the reasons, and the place identifiers the range claims key on are written down here.
2. **Range claims per place,** at whatever granularity is known.
3. **Map component.** A reusable Leaflet or MapLibre component in the component library that highlights any set of regions, with efficient boundary loading, zoom and pan. The CSP (`lib/oaks_web/plugs/security_headers.ex`) must allow what the library needs.
4. **Map on the taxon page.** The map fills the reserved place beside the range list, and is hidden when the taxon has no range claims.

## Open

- How today's range text (each source's `range` in `species_sources`) becomes range claims: through the source extraction once places exist, or left as text.
