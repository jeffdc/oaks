# Comparisons and the inbox

The workbench's next pieces: comparisons between two species, the inbox that brings Jeff's new iNat material in daily, and the open questions and problems list that tie them to his conclusions. The workbench's own rules hold: editor-only, plain UI, keyboard first, save on edit, and every load an import, dry run first.

## Design input

The workbench wireframes (`compendium-notes/workbench-session/wireframes.html`, local): frame B for comparisons, frame C for the inbox.

## Comparisons

Most identification is elimination: Jeff compares the species in hand with others, one pair at a time.

Decided:

- A comparison is between two taxa and belongs to one source, one per pair and source. It is the same from either side: made on *phellos*, it shows and edits identically on *imbricaria*.
- Any source may compare (Sibley's "base U-shaped vs V" on *laurifolia*); Oak Compendium's comparisons are Jeff's.
- A comparison holds distinctions, in order. A distinction is about a character, or a free aspect ("gestalt", "habitat"), and gives each taxon's state, a reliability (diagnostic, strong, suggestive, weak), conditions, a note and citations, cited as sections and conclusions are.
- A distinction is written as each side's state ("*phellos*: …; *imbricaria*: …"), never from one side's view, so it reads correctly from both.
- A species' look-alikes, ranked, come from its comparisons.
- No comparisons between higher taxa.
- Comparisons point at species until [Taxonomy](taxonomy.md) repoints them with everything else.

The work: `comparisons` (source, species A, species B, unordered and unique per source) and `distinctions`; the look-alikes list; the comparison editor, reachable from both species; and the check of each distinction against both species' own conclusions.

Done when a comparison made on *phellos* shows and edits the same on *imbricaria*, and a distinction that disagrees with a species' own trait is flagged.

## The inbox

Decided:

- No more bulk exports from iNat: the daily sync, capture and, later, ID mode tie individual observations to the database.
- New material arrives as new and is triaged daily; the 2026-11 sorting was a one-time pass, not a model for the inbox.

The work: a daily Oban job fetches Jeff's new iNat comments and ID remarks (`Oaks.INaturalist`, from his last sync) into material, as new; capture by iNat URL, and typed notes; the triage screen, with suggested links (named taxa, his ID, similar earlier links), a notice when a text contradicts one of his conclusions, and one key per decision, undoable. "Make a claim" turns a selected passage into a claim of his research source.

Done when a comment Jeff writes on iNat in the morning is in his inbox the next day, and triaging 20 items takes a few minutes.

## Open questions and the problems list

- **Open questions:** a research lead Jeff follows ("unconfirmed: pentagonal buds?"), about taxa and the characters or comparisons it concerns, with a status (open, settled, dropped) and evidence for and against (claims, material, observations). Settling one usually changes a conclusion.
- **The problems list,** per taxon and across all: a distinction whose state for a taxon disagrees with that taxon's own conclusion for the character; a conclusion with no citation, or marked tentative or unconfirmed; a section with agent text Jeff hasn't reworked; an open question with new evidence since it was last looked at; new material not yet triaged; a character a taxon's look-alikes have and it doesn't; and claims not yet checked.

## Open

- Whether the daily sync also brings in Jeff's observations' photos as candidate exemplars. Observation roles beyond exemplar photos (evidence, illustrating a character) wait until use shows they're needed.
- The workbench index page's larger design pass; today's is a stopgap.

A reader's suggestion for the public side: compare similar species side by side like the source compare page's table, as bplant.org does (https://bplant.org/compare/187-188), without a hand-made page per pair.
