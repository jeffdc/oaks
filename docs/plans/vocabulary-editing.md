# Vocabulary editing

A strict vocabulary: one canonical way to say each thing, consistent names and hierarchy, and growth slow enough for the ID tool to keep up; and the workbench tools Jeff evolves it with. The tools come first: Jeff learns what the vocabulary needs by working through species, and reshapes it as he goes.

## Why

The traits serve two purposes: gathering Jeff's data and structuring it formally for his book, and the [ID tool](id-tool.md). Few people will read the detailed trait lists, so the vocabulary is shaped for those two, not for reading.

The ID tool can't work on a large, open-ended vocabulary: every term, character and way of saying something is something it has to match on and someone has to choose. Today the vocabulary has grown loosely, by hand and from the extraction's proposals, and it shows:

- **More than one way to say the same thing.** "Light brown" can be a color term, brown tagged "light", or brown plus a lightness character; "reddish brown" is a term of its own.
- **Inconsistent names.** "lower surface: color" beside "lower surface hair color"; under leaf, "leaf apex" beside "sinus depth" and "awns per leaf".
- **No way to change it in the workbench.** It can add a term but not change or remove one; the only removals are through the import, a delete of an unused term (`term_deletes`) or a merge (`term_merges`), which also makes the removed name a wording of the kept term, so "light brown" would map to plain brown from then on. Parts and characters can be renamed, added and deleted (`OaksWeb.Workbench.VocabularyEditor`); terms, wordings, tags and properties can't.

## How the vocabulary's life goes

1. **Now: heavy editing.** Jeff works through about a dozen species and reshapes the vocabulary as he learns what he needs to convey: renaming, merging, deleting and regrouping often, with claims already made following along.
2. **Then: tapering.** The rules below are settled and written down; changes become occasional, each one also landing on the ID tool.
3. **Later: pinned.** Before other experts, in other regions, enter data, the vocabulary is pinned: they record with it, and don't change it.

## Done when

- Jeff can reshape any of the vocabulary from the workbench (rename, merge, delete, regroup) without the import or an agent, and without leaving rows behind that quietly change later claims.
- Each possibility has one canonical way to be recorded, written down and followed by the workbench and the extraction alike.
- Names, labels and the parts hierarchy follow one scheme.

## Decided

- **The vocabulary must be editable in the workbench,** all of it, and the editing tools come before the rules: Jeff settles the rules by using them.
- **Editing is frequent now and rare later,** so the tools favor doing a change quickly and safely, with what it touches shown first, over polish.
- **The vocabulary will keep growing, but slowly:** every addition also lands on the ID tool, so growth can't be constant.
- **It is pinned before other contributors arrive;** changing it stays Jeff's.
- **Characters and sub-parts are listed alphabetically,** in the workbench and on the public site; only the root parts keep an order, a typical reading order.
- Every write goes through `Oaks.Vocabulary` (or `Oaks.Claims` for tags) with the editor's scope.

## The tools

What evolving the vocabulary needs, with what each change does to the claims on it:

- **Terms:** rename, edit the definition, delete an unused one leaving no wording behind, merge one into another (its values moving, and a choice of whether its name becomes a wording of the kept term), set or clear its broader term ("reddish brown" under brown), and reorder or not, per the open question below.
- **Wordings:** see which wordings map to a term, and remove or retarget one.
- **Tags:** list them with their counts, rename or merge them ("light" and "pale"), and promote a tag into the vocabulary.
- **Characters:** rename (done), add and delete (done), move to another part, change its property, merge two.
- **Properties:** rename, edit the definition, merge two, and turn one into terms of another (lightness into color tags, say).
- **Parts:** rename, add and delete (done), move under another part.
- **What uses it:** before any change, the claims it touches, by species and source.

## Rules to settle

What the canonical way is, case by case, written as the vocabulary's rules (and the extraction runbook made to follow them):

- **Color:** hue terms, compounds ("reddish brown", "gray-green"), and shade (light, pale, dark): a tag, a term or a character.
- **Labels:** one pattern for every character's label, and how it relates to its part's name.
- **The parts hierarchy:** what is a part, a sub-part or a character ("leaf lower surface hair color": a part of the hairs, or a character of the surface).
- **Properties:** when a new property is warranted, and when it is a term of an existing one (lightness, relative size, relative depth).
- **Tags:** which qualifiers are tags, from a fixed list or free, and their one spelling each.
- **Measures and counts:** units, and what is counted ("lobes in all" or per side).
- **Adding to the vocabulary:** who proposes, when, and what the ID tool needs to absorb an addition.

## Open

- Which tools come first: the ones Jeff needs for his first dozen species.
- Where they live: a page per property or part, a panel opened from a value or a term picker, or both.
- What a change does to claims already made: whether a rename or merge marks other sources' claims unchecked, and whether Jeff's conclusions show the change in his view over time.
- Whether a term used by claims can be deleted at all, or only merged.
- Whether terms are listed alphabetically too, or keep an order (a color list in hue order, sizes small to large).
- What pinned means in the app: a switch that turns editing off for everyone but Jeff, or only a practice.
