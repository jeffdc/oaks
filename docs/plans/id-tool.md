# ID tool

The trait filter, the hybrid helper and ID mode from the prototypes. It works on Oak Compendium's trait conclusions for switched species, and on comparisons for the elimination steps, since most identification is elimination by comparison. Using the data while identifying on iNat is this tool's job, not the workbench's.

## Done when

- The trait filter and hybrid helper work on real North American traits, with range overlap and hedging.
- Jeff can run an observation through ID mode and copy a comment.

## Decided

- North America first, for traits and for the ID tool; the rest of the world stays a reference catalog until later.
- ID mode starts as a feature list plus a link to the taxon: load an iNat observation, tick the features that match, and copy a comment, with no saved sessions to begin with.
- The matching rules: range overlap, hedging over several values, no data is neutral, nothing is removed, no eastern bias.
- The first filters keep to what anyone can see; characters that need magnification or specialist vocabulary (trichome type) come later.
- Large UI work: the full Impeccable process, including its finish review.

## Design input

`design/prototype/id-filter.html`, `id-hybrid.html` and `id-mode.html`; the ID tool brief in `.impeccable/surfaces/design-prototype-id-filter-html.md`; `.impeccable/design-full.md`, ID Tool Workbench.

## The work

1. **Matching engine.** Range overlap, multi-value hedging, no data is neutral, three result groups, "check next".
2. **Trait filter.** Prototype `id-filter`.
3. **Hybrid helper.** Prototype `id-hybrid`.
4. **ID mode.** Prototype `id-mode`. Loading an observation starts from the Add photos dialog's observation loading.

## Held for this plan

- The This, or That direction (`design/prototype/id-intro-this-or-that.html`: the site's question as a centred title over a real look-alike pair compared trait by trait, with an ID tip) as the ID tool's intro page.
- A second, phone-specific view; the prototype only stacks its panes on phones.

## Open

- Whether the intro page and the phone view come in this plan or later.
- The wording of ID mode's comment beyond a feature list and a link.
