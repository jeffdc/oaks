# Source extraction: the runbook

How a source's prose becomes claims ([the plan](../../docs/plans/source-extraction.md)). Code splits a source's text into clauses and places what it can; an agent, whichever one runs this runbook, maps the rest; Jeff approves the vocabulary the agent asks for, then reads a sample of each batch before it loads. Everything loads through the import ([docs/import.md](../../docs/import.md)), dry run first, after Jeff's OK.

Follow the steps in order. Every command is `python3 tools/extract/extract.py <command> RUN ...`, run from the repo's root. The scripts are Python 3.12, standard library only; they make no network calls and call no model. You, the agent, do step 4 by reading and writing files.

## Before you start

- **The run folder.** A run's files live outside git, in `compendium-notes/extractions/<run>/` (`RUN` below). A source's text may be under copyright and Jeff's notes are private: never copy a run's files, or any source text, into the repo, its tests or a commit.
- **A fresh production copy.** Restore the latest production database into a scratch path, as `make download-db` does (`bin/litestream-0.3 restore -o <scratch>/prod.db s3://oaks-db-backups/litestream`, with an AWS session), and pass its path as `--db`. The tool opens it read-only. Use a fresh copy for every run, and again after anything loads.
- **The vocabulary.** Read [the domain](../../docs/domain.md) (claims, the vocabulary) once. The vocabulary's shape: a property means the same on every part (vestiture on a twig, a bud and a leaf surface, with one term list); vestiture is how hairy, judged by eye, while trichome type (stellate, glandular) needs magnification and is its own property, and where hairs reach is another (extent); shine and waxy bloom are one property (finish); lobes, teeth and secondary veins per side are separate characters, never one; there are no generic "other" or derived characters; and qualifiers (sun or shade leaves, when young, usually) are loose tags, not vocabulary.

## The steps

### 0. Start the run

```bash
python3 tools/extract/extract.py init RUN --species nigra,alba,rubra --batch na-1
```

`--species` lists the run's species by `scientific_name` as in the `species` table. `--batch NAME` makes a batch of all of them; `--batch NAME:sp1,sp2` names its own. A batch is about 50 species. `run.json` may also get `"samples": {"<batch>": [5 species]}` if Jeff wants to choose a batch's sample himself.

### 1. Ingest

Each adapter turns one form of source into passages, appended to `RUN/passages.jsonl` (a passage with the same id is replaced). Run one per source:

```bash
# (a) the site's species_sources text for a source id; never `range`
python3 tools/extract/extract.py ingest RUN site --db DB --source 2 [--overlay BODY.json] [--include-miscellaneous]
# (b) existing claims with words but no values (the spreadsheet's cells)
python3 tools/extract/extract.py ingest RUN claims --db DB [--source 6]
# (c) plain text Jeff pastes or exports from a PDF (format below)
python3 tools/extract/extract.py ingest RUN text --db DB --file RUN/sibley-p210.txt
# (d) Jeff's own Oak Compendium sections, as claims of his research source
python3 tools/extract/extract.py ingest RUN sections --db DB --as-source 17 [--include-notes]
```

- (a) reads `growth_habit`, `leaves`, `flowers`, `fruits`, `bark`, `twigs`, `buds` and `hardiness_habitat`; `miscellaneous` only with `--include-miscellaneous`. `--overlay` takes a pending import body's `species_sources` records (keyed by `$find` on species `scientific_name` and `source_id`) and reads their fields as if applied; the ledger records the overlay and its SHA-256.
- (b) reads every trait claim with words and no values on the run's species, from every source but Oak Compendium (or one source with `--source`). Its passages carry the claim (`"claim": {"id", "character"}`).
- (d) reads Oak Compendium's sections on the run's species that are Jeff's own words (never one flagged as agent text), each as a passage whose field is its kind; `range` sections are skipped, and `notes` ones (the site's old `miscellaneous`) unless `--include-notes`. Its claims belong to `--as-source`, which must be Jeff's research source (kind `jeff_research`): what his prose states is evidence his conclusions use or cite in the workbench, never a conclusion itself. Its config is `jeff-sections` (prose, split by line and sentence).
- The source's config (`tools/extract/sources/<slug>.json`) is the one naming the source, else `default`; `--config SLUG` picks another.

**Plain text.** One file per source, UTF-8:

```text
---
source: The Sibley Guide to Trees
config: sibley
url: https://example.org/the-book
---
% a line starting with % is a comment
# alba
## leaves | p. 101
- 5 1/4"
- base narrowly wedge-shaped
## bark | p. 102
Light gray, flaking in thin plates.
# Quercus rubra
## leaves
...
```

The front matter's `source` (an id or the source's name) is required; `config` and `url` are optional. `# <name>` starts a species, as in the `species` table (a leading "Quercus " or "Q. " is dropped; an unknown name is an error). `## <field>` starts a passage, optionally followed by ` | ` and a page ("p. 101") or a URL. Use the site's field names where they fit (`leaves`, `bark`, `twigs`, `buds`, `fruits`, `flowers`, `growth_habit`, `hardiness_habitat`), since a field names the part its clauses are about (`fields` in the config); another field name works, with no part. Text under a species before its first `##` is the field `general`. Keep the source's words exactly, including its line breaks and bullets.

### 2. Read

```bash
python3 tools/extract/extract.py read RUN --db DB
```

Writes `vocabulary-snapshot.json` (parts, properties, characters, terms and term mappings, by their natural keys) and `existing-claims.json` (every trait claim on the run's species, with its values and tags). Everything after this reads these, not the database.

### 3. Split and parse

```bash
python3 tools/extract/extract.py split RUN
```

Writes `clauses.jsonl`: each passage split into clauses by its config's `separators` (`;`, `line`, `sentence`; nothing inside parentheses is split). Code places a clause when every piece of it resolves: an optional subject ("base", "petiole", "cup"), then comma pieces that are measures ("4-13 x 2-5 cm" is a length and a width; `6 1/2"` is 6.5 in) or terms naming one character on the part, by name or term mapping, with qualifier words as tags. A placed clause has `"status": "placed"`, `"made_by": "code"` and its `claims`; any other is `"status": "open"`, with `hints` (its part, its subject, what code matched). Rerunning `split` is safe: clause ids are `<passage id>#<n>` and a mapping carries its clause's text, so a mapping whose clause changed is caught.

### 4. Map (the agent)

You map every open clause. First print the vocabulary, and keep it beside you:

```bash
python3 tools/extract/extract.py characters RUN
```

Then work through the open clauses with no mapping yet, a few passages at a time:

```bash
python3 tools/extract/extract.py todo RUN [--source 2] [--adapter site|claims|text] [--species nigra,alba] [--limit 40]
```

It prints each passage in full, then its open clauses with their ids and hints. For each clause, append one line to `RUN/mappings.jsonl`: one JSON object, the format below. Then check what you wrote:

```bash
python3 tools/extract/extract.py validate RUN
```

Fix every error before going on. Repeat `todo`, write, `validate` until `todo` shows nothing; then `validate RUN --complete` must pass.

If the work is split between several agents or sessions, each writes its own file, `RUN/mappings-<name>.jsonl`, and takes a disjoint part (by `--source`, `--adapter` or `--species`); the scripts read `mappings.jsonl` and every `mappings-*.jsonl`. A clause mapped twice is an error.

#### The format

The schema is [`schemas/mapping.schema.json`](schemas/mapping.schema.json); `validate` checks it, and checks the values against the vocabulary as the import will. One line:

```json
{"clause_id": "site:2:nigra:buds#1", "text": "buds dark chestnut, shiny, hairless, 2-4 mm long", "made_by": "agent", "items": [
  {"kind": "character", "character": "bud.color", "values": [{"term": "chestnut brown", "wording": "chestnut", "tags": ["dark"]}]},
  {"kind": "no_character", "theme": "bud finish", "wording": "shiny", "proposal": {"character": {"key": "bud.finish", "label": "bud finish", "part": "bud", "property": "finish"}, "values": [{"term": "glossy", "wording": "shiny"}]}},
  {"kind": "character", "character": "bud.vestiture", "values": [{"term": "glabrous", "wording": "hairless"}]},
  {"kind": "character", "character": "bud.length", "values": [{"measure": {"min": 2, "max": 4, "unit": "mm"}, "wording": "2-4 mm long"}]}
]}
```

(Shown wrapped; in the file it is one line.)

- `clause_id` and `text`: copied exactly from the clause.
- `made_by`: always `"agent"`.
- `items`: what the clause says, one item per character it describes. Every statement in the clause belongs to some item: a character, a theme with no character, or not a trait. Subject words ("bud") and connectives belong to none.
- `note` (optional): anything Jeff should know about this reading, such as a typo you read through.

An item is one of:

- **`character`**: an existing character's `key` (from `characters`) and its `values`, each either a term or a measure:
  - `{"term": "<name>", "wording": "<the source's words>", "tags": [...]}`. `term` is a term name of the character's property, written exactly as `characters` lists it. If no term means what the source says, write the term the vocabulary should have (lowercase, plain botanical English, American spelling: "gray"); it is proposed to Jeff in step 5, and the claim waits for his answer. `wording` is the source's words for this value alone, as written (typos included), without the subject or qualifiers ("hairless", not "twigs sometimes hairless"). If those words aren't together in the clause, write the phrase they make ("wet flats" from "wet to boggy flats"), never "...".
  - A term appears once per character in a clause. If the clause gives it twice with different qualifiers ("pale brown when young, deep brown in age"), give it once, with every tag that applies, and say so in `note`.
  - `{"measure": {"abs_min", "min", "max", "abs_max", "unit"}, "wording": "...", "tags": [...]}`, in the app's notation: "(2)3-4(5) cm" is abs_min 2, min 3, max 4, abs_max 5; "9 cm" is min 9 and max 9; "to 5 cm" is max 5 alone. Numbers as decimals (`6 1/2"` is 6.5 `in`; a cup's "1/4 to 1/3" is 0.25 to 0.3333 `fraction`). `unit` is mm, cm, m, in, ft or fraction, as written; leave it out only when the source wrote none, and the character's unit applies. A count (lobes, teeth, veins per side) has whole numbers and no unit.
  - A claim holds several terms, or one measure: never two measures, or a measure and terms, on one character in one clause. "6-11 cm long, 3-5 cm wide" is two items, leaf length and leaf width.
- **`no_character`**: a statement no existing character holds, with a `theme`: a short lowercase name for what it is about ("crown shape", "hardiness zone", "growth rate", "bud finish"). `wording` is the clause's words it covers. Add a `proposal` whenever a character could hold it: `proposal.character` names the character (`key`: its part's key, a dot, a slug, as `plant.crown-shape`; `label`; `part`, a part's key; `property`, a property's name; and `unit`, only for a measure character whose unit differs from its property's), and `proposal.values` holds this clause's values on it. Use an existing property when one fits (a bud's shine is `finish`, as on twigs). A new property is described in `proposal.property` (`{"name", "kind"}`, kind categorical, measure, count or presence, and `unit` for a measure), and a new part in `proposal.part` (`{"key", "name", "parent"}`, only when no part fits; a part's key is its parent's key, a dot and a slug, and a root part has `"parent": null`), in every proposal that uses them, not only the first. Use the same theme, key, label and property for the same idea in every clause, so the proposal groups them; when several agents share a run, agree them first (the conventions below). No proposal when no character could hold the statement as the app stands: a lifespan in years (the app's units are mm, cm, m, in, ft and fraction), a leaf's proportions (derived characters are left out on purpose), a gestalt.
- **`not_a_trait`**: a statement that is not a trait of the species, with a `reason`: `comparison` (against another taxon: "rounder than *falcata*'s"), `range` (where it grows), `cultivation` (planting, gardens), `taxonomy` (placement, synonymy, hybrids), `naming` (etymology), `abundance` (common, rare, widespread), `unclear` (you can't read it with confidence) or `other` (the species it grows with, and anything else). These are listed for Jeff, never extracted.

#### How to read a clause

- **The part.** A clause is about its field's part (`part` in `todo`'s header: leaves are the leaf, fruits the nut) unless it names another ("petiole", "cup", "scales") or only makes sense of another ("Deciduous" in a growth habit is `leaf.persistence`). An acorn's size and shape are the nut's (`acorn.nut.*`), as Jeff's spreadsheet files them; a cup's are the cup's. A whole leaf's hairs or color, with no surface named ("oblong, glabrous"), are both surfaces' (two items). Hairs on scales are their part's vestiture (bud scales' on `bud.vestiture`, cup scales' on `acorn.cup.outer-vestiture`).
- **One character per idea.** "twigs slender, glabrous, olive to gray" is twig vestiture (glabrous), twig color (olive, gray) and, since "slender" is a size with no number, a `no_character` theme ("twig size"). A clause can yield as many items as it says things.
- **Prefer an existing term** when it means the same: "hairless" is glabrous, "shiny" is glossy, "grey" is gray, "red brown" is reddish brown. Don't stretch one: "woolly" isn't tomentose unless the vocabulary says so; propose a term.
- **Compounds.** A compound the vocabulary has is written its way ("reddish brown", "gray-green"); a new one is two words joined by a hyphen, for colors and shapes alike ("gray-brown", "purple-gray", "oblong-obovate").
- **Colors** are open, compounds included. "-ish" alone is the hue ("reddish" is red; whitish is a term of its own). A lightness word (dark, pale, light, deep) is a tag on the hue: "dark green" is green with the tag "dark". With no hue ("paler underside", "dark foliage"), it is a `no_character` theme "<part> lightness" on a new categorical property `lightness` (pale, dark). Hairs' color ("rusty hairs", "gray tomentose") is a theme "<part> hair color" on `color` (`<part>.hair-color`), and their vestiture goes on the part's vestiture as usual.
- **Qualifier tags** say when, how often, on which leaves, where, or how much: "sometimes", "usually", "rarely", "when young", "in age" ("smooth, becoming furrowed": furrowed, tagged "in age"), "in autumn", "on sprouts", "on shade leaves", "in the south", "sparsely", "densely", "slightly". Write them lowercase, at most 40 characters, and the same idea always the same way (a degree word as its adverb: "shallowly", "sparsely"). A qualifier applies to every value it can govern ("tan to gray on old trees": both colors); say so in `note` if that is a guess. A clause's heading (`heading`, such as "Old trees") is a tag on each of its values ("old trees").
- **Relative wording** within the plant ("paler beneath") is the nearest term with a tag saying what it is relative to (lower surface color: green, tagged "paler than upper surface"); if there is no hue to name, the lightness theme above. Against another taxon, it is `not_a_trait` (`comparison`), unless the clause also states the species' own trait plainly, which is then a character item too. Against oaks in general ("unusually stout for an oak") it is the species' own trait, tagged "for an oak". Timing is the exception: "flowers two weeks later than *laurifolia*" is `plant.flowering-time`, term later, tagged "than laurifolia"; months and seasons are lowercase terms ("april", "spring").
- **Negations.** A negated value is the opposite term only when one means exactly that ("untoothed" is entire, "not glossy" is dull). Otherwise it is a `no_character` theme "negation", with no proposal, so Jeff sees them together.
- **Vague sizes** with no number ("small", "very short", "slender", "stout") are a `no_character` theme "<part> size" (bud size, twig size, petiole size), with a proposal `<part>.relative-size` on a new categorical property `relative size` (terms such as small, medium, large, short, long, narrow, broad, slender, stout). Depth words ("shallow cup", "deep sinuses") are a theme "<part> depth" (cup depth, lobe depth, sinus depth) on a new categorical property `relative depth` (shallow, deep). A vague value on a character that takes a measure (a cup "barely cupping the nut's base") is a theme "<label>, no number" ("cup coverage, no number"), with no proposal.
- **Counts in all.** "4-8 lobes" or "3-lobed" counts all the lobes, not per side: a theme "lobes in all", proposal `leaf.lobes.total` on a new count property `total count`. "7-12 pairs" is per side (`leaf.lobes.per-side`).
- **Soil and habitat** ("likes damp, acid soils", "river bottoms") go on `plant.habitat`, proposing terms as needed ("moist soil", "acidic soil"); what the source says it merely tolerates is tagged "tolerated". Hardiness ("hardy") is a theme "hardiness"; zones ("Zones 2-7") a theme "hardiness zone", proposal `plant.hardiness-zone` on a new count property `hardiness zone`. Growth rate is a theme with a proposal; lifespan has none (no unit for years).
- **Diameters.** A nut's diameter is its width (`acorn.nut.width`), keeping "in diameter" in the wording. A cup's is `acorn.cup.diameter`; a twig's thickness is `twig.diameter`.
- **Typos.** Keep the wording as written and read the intended meaning only when it is plain (a cup "enclosing 1.3 of the nut" is 1/3); say so in `note`. If it isn't plain, `not_a_trait` (`unclear`). A unit that looks wrong ("buds 5-8 cm long") is recorded as written, with a `note`: the claim is the source's statement, and Jeff checks it.
- **A claim's words (adapter b).** The clause carries `claim`: the existing claim whose words it is, and the character it was filed under. Read the cell for every character it describes, as any clause. The filed character gets values only if the cell says something about it: the spreadsheet filed loosely (a bud description under bud color, a twig description under twig color), so never force a value onto it.
- **Be consistent.** The same wording should get the same term everywhere; a wording read as two terms gets no term mapping and is listed for Jeff.

### 5. Vocabulary (Jeff decides)

```bash
python3 tools/extract/extract.py vocabulary RUN
```

Writes `vocabulary-proposal.md` for Jeff (the themes with no character, most frequent first, with the characters proposed for them; new terms; term mappings, every wording that names a term without being its name; wordings read two ways; the not-traits) and `vocabulary.json`, a draft import body of the new parts, properties, characters, terms and term mappings, with `$find` on existing rows' natural keys. Every line has a key, such as `term:color:gray-brown` or `mapping:vestiture:hairless`.

1. Give Jeff the proposal. Don't load anything before he answers.
2. What he turns down goes in `RUN/vocabulary-decisions.json` as `{"reject": ["<key>", ...]}`; what he wants changed (a term's name, a character's key or label), change in the mappings. Rerun `vocabulary`. Turned-down lines leave the body and are listed; their clauses stay unextracted, listed in the review sheets.
3. Dry-run `vocabulary.json` through the import, show Jeff the report, and apply it only with his OK (docs/import.md).
4. Restore a fresh production copy, then `read`, `promote` and `split` again. `promote` rewrites each proposal the vocabulary now has: a proposed character that exists becomes a `character` item with the proposal's values, and a proposal's `property` or `part` that exists is dropped (each mapping file it changes is first copied to `<name>.pre-promote`). Every wording Jeff accepted is now a term mapping, so code places more clauses; `split` says how many mappings that supersedes. Map any clause `split` left open with no mapping, then run `validate RUN --complete`.

### 6. Claims, one batch at a time

```bash
python3 tools/extract/extract.py claims RUN --batch na-1
```

Writes `claims-<batch>.json`, the batch's import body, and `review-<batch>.md`, and appends to `ledger.jsonl`. The body's claims are trait claims with the source, the species (`$find` by `scientific_name`) and the character (`$find` by `key`); the clause (or clauses) as `value_as_written` and the passage as `quote`; the source's page or URL; their values and tags; `made_by` (`code`, or `agent` if any value came from a mapping) and `checked_at` null. The rules:

- **One claim per source, species and character.** Several statements on one character are several values of one claim; a second measure is left, with why.
- **An existing claim wins.** Where the source already has a claim on that species and character, it isn't touched; an extracted value it lacks is listed as a clash.
- **Except a claim's own words (adapter b).** Values read from a claim's words on its own character are added to that claim, which is unchecked (`checked_at` null; its words don't change). The cell's other characters become new claims of the same source, quoting the cell.
- **Held:** a claim with a value on a term or character the vocabulary doesn't have yet waits for step 5, whole.

The review sheet has the counts, the batch's 5 sample species (chosen by the script, or `run.json`'s `samples`) with every claim beside its passage, every clause left unextracted with why, and the clashes.

1. Dry-run `claims-<batch>.json` through the import and fix any error it reports.
2. Give Jeff the review sheet and the dry run's report. He reads every claim of the sample.
3. With his OK, rebuild with the sample checked, dry-run that body, and apply it:

```bash
python3 tools/extract/extract.py claims RUN --batch na-1 --check-sample
```

Each body has its own `import_id` (`extract-<run>-<batch>-<hash>`), so a corrected batch never collides with an applied one.

### 7. The ledger

`ledger.jsonl` is the run's log, appended by `ingest` (the adapter, its passages, any overlay and its SHA-256), `read` (the database and the vocabulary's counts) and `claims` (per passage: its clauses, the claims it yielded, and each clause it left with why). A claim one batch made is never made again by another; a rerun reads a fresh copy, where an applied claim is an existing claim, and the import's `$find` keeps updates idempotent. `status RUN` shows where a run is.

## The files

| File | Written by | What |
|---|---|---|
| `run.json` | `init` | the species, batches and samples |
| `passages.jsonl` | `ingest` | `passage_id`, `adapter`, `source_id`, `source`, `config`, `species`, `field`, `text` (verbatim), `locator` (`url`, `page`, `field`, `claim_id`, `overlay`), and `claim` for adapter (b) |
| `vocabulary-snapshot.json`, `existing-claims.json` | `read` | the vocabulary and the existing trait claims |
| `clauses.jsonl` | `split` | `clause_id`, `passage_id`, `source_id`, `species`, `field`, `part`, `text`, `heading`, `claim`, `status`; `made_by` and `claims` when placed, `hints` when open |
| `mappings.jsonl`, `mappings-*.jsonl` | the agent | one line per open clause (step 4) |
| `vocabulary-decisions.json` | Jeff, through the agent | `{"reject": [keys]}` |
| `vocabulary-proposal.md`, `vocabulary.json` | `vocabulary` | the proposal and its draft import body |
| `claims-<batch>.json`, `review-<batch>.md` | `claims` | the batch's import body and review sheet |
| `ledger.jsonl` | `ingest`, `read`, `claims` | the run's log |

## A new source

- **A config.** Add `tools/extract/sources/<slug>.json` with `slug`, `description`, `source_names` (the `sources.name` it is for), `separators` and `default_unit` (the unit for a number with none written, such as `in`; null for the character's own). It may also extend `fields`, `subjects`, `trailing_subjects`, `measure_words`, `measure_default`, `measure_leads` and `unit_aliases`, which merge over [`sources/default.json`](sources/default.json), or replace `qualifiers`.
- **An adapter**, when the source's form is new (a cached web scrape, a spreadsheet): a module in `oakextract/adapters/` with `NAME`, `HELP`, `add_arguments(parser)` and `ingest(args, run)` returning `(passages, ledger event)`, listed in `ADAPTERS` in `oakextract/adapters/__init__.py`. Everything after `ingest` is the same for every source.

## Tests

```bash
python3 -m unittest discover tools/extract/tests
```

On small invented inputs only, never a source's text.
