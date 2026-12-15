# Observations

iNaturalist observations as Jeff's research evidence in the workbench: each one placed at the taxon it is of, tied to the traits it shows and the taxa it looks like, tagged, and set aside when it isn't useful. Observations are added one at a time by URL, and loaded in bulk by code a periodic job can reuse. The workbench's own rules hold: editor-only, plain UI, keyboard first, save on edit.

## Done when

- Jeff pastes an observation's URL on a species or taxon page and, in a few keys, has it stored with its iNat data and his comments, placed at iNat's taxon (or his own pick), tied to traits, look-alikes and tags. Pasting one he already has opens it instead.
- Setting an observation aside is one key, at any time, and hides its comments with it.
- The observations behind his imported comments are backfilled in production, from a dry-run report he has read.
- The fetch, the build and the job that load observations are the ones a daily sync will call.

## Decided

### What an observation is

- One iNat observation, one individual, stored once under its iNat number: adding one already stored opens it instead of making another.
- It keeps what iNat gives, every field optional: observed date, coordinates with their accuracy and whether iNat obscured them, place, observer, quality grade, community taxon, Jeff's current ID (often none), photos with their licenses, description and iNat's annotations, and when it was last fetched. Photos are shown from iNat, never copied.
- Jeff's own comments and identification remarks on it are material, as today, keyed by their iNat ids (`c…`, `i…`), so a comment already stored is never stored twice. Other people's comments and identifications aren't kept.
- Observations are workbench-only for now, without the tests that keep material private: some of this data will likely become public later.

### Classifying it

- **Of** exactly one taxon, at any rank: a species, a hybrid, or a higher taxon when it can't be placed lower. iNat's taxon, matched to one of ours, is chosen by default and accepted with one key; Jeff's own iNat ID, when it differs, is the second choice; picking another taxon is the exception, not the main flow. Matching is by name and synonym until taxa carry iNat ids ([Taxonomy](taxonomy.md)), behind one function so the switch changes nothing else.
- **Shows** any number of traits or parts.
- **Looks like** any number of other taxa.
- **Tags:** free words, suggested from the ones already used, each on the whole observation or on any trait or part, whether or not the observation is marked as showing it ("exemplar" on leaf underside domatia). Tags are normalised as claim value tags are. A tag that needs more structure is promoted later.
- **Looks like** never names the observation's own taxon.
- Evidence for a range or a conclusion is a citation of the observation, as today.

### Set aside

- Jeff sets an observation aside, or back, at any time. While it is set aside its comments are hidden with it; their own set-aside marks are untouched, so setting it back shows exactly what was there.
- A load never refreshes a set-aside observation's data. It still stores Jeff's new comments on it, as new, and the workbench flags a set-aside observation that has new comments.

### Loading

- Three layers, each reusable:
  - **Fetch** (`Oaks.INaturalist`): one parser and one rate limit, two entry points: observations by number, in batches, and a paged search (taxon, user, quality grade, updated since) that walks by observation number past iNat's 10,000-result cap.
  - **Build:** what was fetched, against what is stored, as an import body: observations created or updated, only the comments not yet stored, set-aside observations skipped but for their new comments.
  - **Apply:** the import, run in the app, dry run first.
- An Oban job runs fetch, build and apply over a list of observation numbers: adding by URL runs it for one, and a daily sync will run it on a schedule, with a search for what changed since the last run.
- iNat is fetched once per load, never again to apply it: the bodies built from one fetch are what is dry-run and applied.

### The backfill

- A mix task runs the fetch and the build once, locally, against a fresh copy of production, and writes the import bodies to files (several, under the import's 8 MB limit). Jeff reads their dry-run report there; after the release ships, the same files go to production's import endpoint, dry run then apply. Production never fetches, and nothing else changes the data in between.
- Over every observation number Jeff's material holds, keeping only oaks: an observation whose iNat taxon is *Quercus*, within it, or above it (a coarse ID that may be an oak). The rest (galls, insects, other plants) get no observation, and Jeff's material on them is deleted, by a body of its own that Jeff skims first.
- Only Jeff's words written after the latest day of his stored iNat material are added: the older ones not stored were left out on purpose.
- Every observation starts not set aside; comments already set aside stay so.
- An observation's taxon is the one its comments' "about" links name, when they name exactly one; else iNat's, matched; else none, flagged for Jeff to place.

### Later

- Research-grade observation points for range maps are their own store under [Ranges and maps](ranges-and-maps.md), sharing only the fetch; at full scale they are likely to come from GBIF rather than the iNat API.
- The daily sync and its inbox are [Comparisons and the inbox](comparisons-and-inbox.md)'s.

## The work

One release, built on the `observations` integration branch in this order:

1. **j/k in the Sections list,** which lacks the navigator rows' mark, so the keys move nowhere in the writing view or on a taxon page.
2. **Setting comments aside and back** in the workbench, with the set-aside filter.
3. **The fetch:** by number and by paged search, parsing everything above.
4. **The tables and their context:** observations, their taxon, traits, look-alikes and tags; the import learns them.
5. **The build and the job.**
6. **The workbench:** observations on species and taxon pages, adding by URL with the taxon chosen, setting aside, traits, look-alikes and tags.
7. **The backfill task.**

Then the domain doc and the architecture's context table describe observations.

## Open

- Which tags turn out to need structure of their own.
- What of observations becomes public, and where.
