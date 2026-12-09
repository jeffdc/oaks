# All editing in the workbench

The plan for moving the site's editing into the [workbench](workbench-v1-plan.md), planned with Jeff on 2026-12-09. **Status:** draft, nothing built. Built on the integration branch `workbench-2`, with the [source extraction](source-extraction-plan.md), and deployed with it.

## Decided (Jeff, 2026-12-09)

- **One editing surface.** Keeping two makes no sense: every edit of taxon-related data moves into the workbench, and anything the workbench shows that is editable is edited there. This makes the v1 plan's "all editing moves there over time" (2026-12-08) a piece of work with a scope.
- **Moving:** the species record, each source's site text and common names, the taxa (including `taxa.content`), and the sources themselves, with their deletes.
- **Staying on the public site for now:** photo imports from iNaturalist and photo management (they don't need to come into the workbench yet), articles (site content, not taxon data), and the account pages (login, password, recovery codes, API tokens).
- **`taxa.content` is the old taxon prose.** It comes into the workbench editable, so Jeff can build the taxon's sections from it. The public taxon page keeps showing it until it shows sections (below).

## What moves

From an inventory of the code on main, 2026-12-09:

| Today (public site) | Edits | Moves to |
|---|---|---|
| `SpeciesFormLive` (`/species/new`, `/species/:name/edit`) and the species page's delete | `species`: name, author, conservation status, hybrid and parents, taxon; synonyms (`names`); a rename keeps the old name as a synonym | the workbench species page; a new species from the workbench index |
| `SpeciesSourceFormLive` (`/species/:name/sources/…`) and the source tab's delete | `species_sources`: each field's text, URL, preferred; that source's common names | the workbench species page, where the text is already shown read-only |
| `TaxonFormLive` (`/taxonomy/new`, `/taxonomy/:id/edit`) and the taxonomy pages' deletes | `taxa`: name, rank (on create), parent, author, links, `content` | the workbench taxon page, where `content` is already shown read-only |
| `SourceFormLive` (`/sources/new`, `/sources/:id/edit`) and the sources pages' deletes | `sources`: name, kind, type, author, authored date, ISBN, DOI, licence, URLs, description, notes | a workbench sources page |
| none | `species.external_links` (only the import sets it) | the workbench species page |

## How

- **Port, don't redesign.** Each form moves into the workbench with its plain UI (the workbench is exempt from the component library and the public design system) and the same context functions. The Taxonomy phase reworks species, names and parentage later, so the species editing is not redesigned now.
- **The contexts check the editor.** The writes that move gain a scope and `Scope.require_editor`, as the workbench's contexts and `Oaks.Images` already do; today only the web layer checks.
- **The old forms are deleted in the same change** that replaces them, with their entries in `test/support/retirements.exs` first, and their edit menus on the public pages go. A public page keeps one "Open in workbench" link for an editor.
- **Saved as the workbench saves:** on edit where a field stands alone; a form with a save where fields must change together (a rename, a hybrid's parents).
- **Fixes the gaps the inventory found:** Oak Compendium's site text can't be edited or created outside its sections (today the source form takes it by URL, and "Add source data" can create an Oak Compendium row); `external_links` gets a form.

## Steps

One build spec per PR, drafted against the code before it is built, as for the v1 steps.

1. **The species page:** the species record (with synonyms, parents and external links), new species, delete; each source's site text and common names, add a source's data, delete it. Retires `SpeciesFormLive`, `SpeciesSourceFormLive` and the species page's edit menu items for them.
2. **Taxa:** the taxon record, links and `content`, new taxon, delete. Retires `TaxonFormLive` and the taxonomy pages' edit menus.
3. **Sources:** a workbench sources page (list, new, edit, delete). Retires `SourceFormLive` and the sources pages' edit menus.

The order against the rest of `workbench-2`: these steps run beside the extraction's pilot, then comparisons ([step 3](workbench-v1-plan.md#step-3-comparisons)).

## Showing the workbench's data

Once editing is in the workbench, the next pressure is the public pages showing what is made there: Oak Compendium's claims and sections for a species, and a taxon's sections in place of `content`. That is the v1 plan's [step 5](workbench-v1-plan.md#step-5-show-it) (preview and the switch to Oak Compendium) and, in full, the [Taxon pages](taxon-pages.md) phase. Whether step 5 should come before comparisons is for Jeff to decide when these steps are done.

## Open

- **Photos** come into the workbench later (observations are part of the model: exemplars and evidence); when is open.
