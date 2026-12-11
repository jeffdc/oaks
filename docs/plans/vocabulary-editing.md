# Vocabulary editing

A way in the workbench to reassess the vocabulary as the data and the approach evolve: terms first, then the wordings mapped to them and the tags on values. A skeleton for now: Jeff uses the workbench more before the scope is settled.

## Done when

Jeff can change any term he made, or that an extraction proposed, from the workbench, without the import or an agent, and without leaving rows behind that quietly change later claims.

## Why

Today the workbench can add a term (the term picker's offer) but not change or remove one. A term added by mistake ("light brown", when the convention is brown tagged "light") stays in the picker; the only removal is a merge through the import (`term_merges`), which also makes the removed name a wording of the kept term, so "light brown" would map to plain brown from then on. Parts and characters can already be renamed, added and deleted in the workbench (`OaksWeb.Workbench.VocabularyEditor`); terms, wordings, tags and properties can't.

## Decided

- It lives in the workbench, and every write goes through `Oaks.Vocabulary` (or `Oaks.Claims` for tags) with the editor's scope.

## Candidates

What reassessing could need, to keep or drop once Jeff has used the workbench more:

- **Delete an unused term,** leaving no wording behind.
- **Merge a term into another,** with the values moving and a choice of whether its name becomes a wording of the kept term.
- **Rename a term,** and edit its definition.
- **Set or clear a term's broader term** ("reddish brown" under brown), which only the import can set today.
- **Reorder a property's terms.**
- **See and edit a property's wordings:** which wordings map to a term, and remove or retarget one.
- **See what uses a term:** the claims, by species and source, before changing or removing it.
- **Tags:** list them with their counts, rename or merge them ("light" and "pale"), and promote a tag into the vocabulary.
- **Properties:** rename one, edit its definition, merge two.

## Open

- Where it lives: a page of its own per property, a panel opened from a value or a term picker, or both.
- What a change does to claims already made: whether a rename or merge marks other sources' claims unchecked, and whether Jeff's conclusions show the change in his view over time.
- Whether a term used by claims can be deleted at all, or only merged.
- Whether extracted wordings that map to a term should be shown or editable where the term is.
- Light or pale: the one word the "lighter" tag is written as, and whether that is a rule here or in the extraction runbook.
