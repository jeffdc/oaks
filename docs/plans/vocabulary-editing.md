# Vocabulary editing

A strict vocabulary: one canonical way to say each thing, consistent names and hierarchy, and growth slow enough for the ID tool to keep up; and the workbench tools to reshape it. A skeleton for now: Jeff first works through about a dozen species to learn what the traits actually need to convey.

## Why

The traits serve two purposes: gathering Jeff's data and structuring it formally for his book, and the [ID tool](id-tool.md). Few people will read the detailed trait lists, so the vocabulary is shaped for those two, not for reading.

The ID tool can't work on a large, open-ended vocabulary: every term, character and way of saying something is something it has to match on and someone has to choose. Today the vocabulary has grown loosely, by hand and from the extraction's proposals, and it shows:

- **More than one way to say the same thing.** "Light brown" can be a color term, brown tagged "light", or brown plus a lightness character; "reddish brown" is a term of its own.
- **Inconsistent names.** "lower surface: color" beside "lower surface hair color"; under leaf, "leaf apex" beside "sinus depth" and "awns per leaf".
- **No way to change it in the workbench.** It can add a term but not change or remove one; the only removal is a merge through the import (`term_merges`), which also makes the removed name a wording of the kept term, so "light brown" would map to plain brown from then on. Parts and characters can be renamed, added and deleted (`OaksWeb.Workbench.VocabularyEditor`); terms, wordings, tags and properties can't.

## Done when

- Each possibility has one canonical way to be recorded, written down and followed by the workbench and the extraction alike.
- Names, labels and the parts hierarchy follow one scheme.
- Jeff can reshape the vocabulary from the workbench (rename, merge, delete, regroup) without the import or an agent, and without leaving rows behind that quietly change later claims.
- Adding to the vocabulary is deliberate, so the ID tool can keep up.

## Decided

- **Jeff explores first:** about a dozen species in the workbench before the rules and tools are settled, to learn what he needs to convey.
- **The vocabulary will keep growing, but slowly:** every addition also lands on the ID tool, so growth can't be constant.
- **Characters and sub-parts are listed alphabetically,** in the workbench and on the public site; only the root parts keep an order, a typical reading order.
- Editing lives in the workbench, and every write goes through `Oaks.Vocabulary` (or `Oaks.Claims` for tags) with the editor's scope.

## Rules to settle

What the canonical way is, case by case, written as the vocabulary's rules (and the extraction runbook made to follow them):

- **Color:** hue terms, compounds ("reddish brown", "gray-green"), and shade (light, pale, dark): a tag, a term or a character.
- **Labels:** one pattern for every character's label, and how it relates to its part's name.
- **The parts hierarchy:** what is a part, a sub-part or a character ("leaf lower surface hair color": a part of the hairs, or a character of the surface).
- **Properties:** when a new property is warranted, and when it is a term of an existing one (lightness, relative size, relative depth).
- **Tags:** which qualifiers are tags, from a fixed list or free, and their one spelling each.
- **Measures and counts:** units, and what is counted ("lobes in all" or per side).
- **Adding to the vocabulary:** who proposes, when, and what the ID tool needs to absorb an addition.

## Candidate tools

What reshaping could need, to keep or drop once Jeff has used the workbench more:

- **Delete an unused term,** leaving no wording behind.
- **Merge a term into another,** with the values moving and a choice of whether its name becomes a wording of the kept term.
- **Rename a term,** and edit its definition.
- **Set or clear a term's broader term** ("reddish brown" under brown), which only the import can set today.
- **See and edit a property's wordings:** which wordings map to a term, and remove or retarget one.
- **See what uses a term or character:** the claims, by species and source, before changing or removing it.
- **Tags:** list them with their counts, rename or merge them, and promote a tag into the vocabulary.
- **Properties and characters:** rename, merge, move a character to another part.

## Open

- Where the tools live: a page of their own, a panel opened from a value or a term picker, or both.
- What a change does to claims already made: whether a rename or merge marks other sources' claims unchecked, and whether Jeff's conclusions show the change in his view over time.
- Whether a term used by claims can be deleted at all, or only merged.
- Whether terms are listed alphabetically too, or keep an order (a color list in hue order, sizes small to large).
