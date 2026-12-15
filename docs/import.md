# Bulk imports: a producer's guide

Every bulk change to the Oak Compendium's data goes through one endpoint, `POST /api/private/v1/import`, never through SQL. This note is for the agent or script that builds the body. The code is `Oaks.Import` (domain) and `OaksWeb.PrivateAPI.ImportController` (endpoint).

## The rule: dry run, Jeff reads it, then apply

1. Dry-run the body: `POST /api/private/v1/import?dry_run=true`. It validates every record, reports what would be created and changed, writes nothing, and returns a `dry_run_token`.
2. Show Jeff the report (the summary and the records, with their changes) and wait for his OK. Don't apply without it.
3. Apply the same bytes: `POST /api/private/v1/import` with the header `dry-run-token: <token>`.

The server enforces this: an apply without a token from a dry run of the exact same bytes, made with the same agent token in the last 24 hours, is refused (428). If the database has changed since the dry run so that the apply would do something other than what the report showed, the apply is refused too (409); dry-run again and show Jeff the new report.

## Access

You need an agent token with the `packages:submit` scope, which Jeff issues at `/users/settings/api-tokens`. A body that names `materials`, `material_links` or `material_deletes` (Jeff's material, which is private) also needs `materials:read`: a token that may load material is one trusted to see it. Send it as `Authorization: Bearer oak_...`. The private API's usual limits apply: 120 requests a minute per token, and bodies up to 8 MB.

## Send the file byte for byte

The dry-run token is tied to the SHA-256 of the raw request body, not to its meaning: re-encoding the JSON, reordering keys or changing whitespace makes a different body. Write the body to a file once and send that file both times. With curl, use `--data-binary @file`, not `-d @file` (which strips newlines):

```bash
curl -sS -X POST 'https://oakcompendium.org/api/private/v1/import?dry_run=true' \
  -H "Authorization: Bearer $OAK_TOKEN" -H 'content-type: application/json' \
  --data-binary @import.json

curl -sS -X POST 'https://oakcompendium.org/api/private/v1/import' \
  -H "Authorization: Bearer $OAK_TOKEN" -H 'content-type: application/json' \
  -H "dry-run-token: $DRY_RUN_TOKEN" \
  --data-binary @import.json
```

The body must be sent as `content-type: application/json`. `dry_run` goes in the query string and the token in a header, never in the body.

## The body

A JSON object with one key per table, each a list of records, and an optional `import_id`:

```json
{
  "import_id": "sibley-2026-11-batch-1",
  "sources": [
    {"$ref": "sibley", "source_type": "book", "kind": "book", "name": "The Sibley Guide to Trees", "author": "David Allen Sibley", "year": 2009, "authored_date": "2009-01-01", "authored_precision": "year"}
  ],
  "taxa": [
    {"$ref": "lobatae", "name": "Lobatae", "level": "section", "parent_id": {"$find": {"level": "subgenus", "name": "Quercus"}}}
  ],
  "species": [
    {"$ref": "alba", "scientific_name": "alba", "author": "L. 1753", "is_hybrid": false, "taxon_id": {"$ref": "lobatae"}},
    {"$find": {"scientific_name": "rubra"}, "author": "L. 1753"}
  ],
  "species_sources": [
    {"species_id": {"$ref": "alba"}, "source_id": {"$ref": "sibley"}, "bark": "Pale gray, scaly."},
    {"$find": {"species_id": {"$find": {"scientific_name": "rubra"}}, "source_id": 2}, "leaves": "Lobed, bristle-tipped."}
  ]
}
```

Tables are processed in this order, whatever order the keys are in, and the records of each table in array order: `sources`, `taxa`, `species`, `species_sources`, `names`, `parts`, `properties`, `characters`, `terms`, `term_mappings`, `claims`, `claim_values`, `value_tags`, `materials`, `material_links`, `observations`, `observation_traits`, `observation_lookalikes`, `observation_tags`, `sections`, and last the non-tables: `term_merges`, `term_deletes`, `character_deletes`, `property_deletes` and `material_deletes`. A taxon's parent, a species' taxon, parents and names, a part's parent, a term's broader term, a claim's values and their tags, a duplicate material's original, and an observation must therefore appear before the record that points at them, in the same table or an earlier one. Field names and types are exactly those of the Ecto schemas named below; unknown tables, unknown fields and unknown `$` keys are errors.

### Tables and fields

- `sources` (`Oaks.Sources.Source`): `source_type`, `name` and `kind` (required; kind is book, flora, paper, website, database, inaturalist, dataset, jeff_research or oak_compendium, and there is at most one jeff_research and one oak_compendium source), `description`, `author`, `publisher`, `year` (integer), `url`, `isbn`, `doi`, `notes`, `license`, `license_url`, `authored_date` and `authored_precision` (a partial date, set together: the precision is year, month or day, and the date the first day of that period, `"1897-05-01"` with `"month"`). The app's form takes the date as one field (`"1897-05"`); an import can't send that field, only the two columns.
- `species` (`Oaks.Species.Species`): `scientific_name` (required, unique), `author`, `is_hybrid` (boolean, default false; must be true when the name contains ×), `conservation_status` (one of EX EW CR EN VU NT LC DD NE), `taxon_id` (required: the lowest taxon it sits in; the genus for a species placed in no lower rank), `parent1_id` and `parent2_id` (a hybrid's parents), `external_links` (a list of `{name, url, source}` links; `source` optional, URLs `http` or `https`).
- `taxa` (`Oaks.Taxonomy.Taxon`): `name` and `level` (required; level is genus, subgenus, section, subsection or complex; the pair is unique), `parent_id` (the parent taxon; only the genus has none, and every other taxon's parent must rank above it), `author`, `content`, `content_updated_at`, `links`. Changing `content` on an update stamps `content_updated_at` with today's date, as the app does.
- `species_sources` (`Oaks.Sources.SpeciesSource`): `species_id` and `source_id` (required; one row per pair), `range`, `growth_habit`, `leaves`, `flowers`, `fruits`, `bark`, `twigs`, `buds`, `hardiness_habitat`, `miscellaneous`, `url`, `is_preferred` (boolean).
- `names` (`Oaks.Species.Name`): `species_id` and `kind` (required; `synonym` or `common_name`), `name` (required), `source_id` (required for a common name, must be empty for a synonym), `position` (required; the name's place in its list, from 0). A common name must also have a `species_sources` row for its species and source, or it is a record error.
- `parts` (`Oaks.Vocabulary.Part`): `key` (required, unique: a dotted lowercase slug such as `leaf.lower-surface`), `name` (required; unique under its parent, root parts included), `parent_id` (the parent part; none for a root), `position` (required, from 0; it orders only the root parts, in a reading order, and sub-parts are listed by name).
- `properties` (`Oaks.Vocabulary.Property`): `name` (required, unique), `kind` (required; categorical, measure, count or presence), `unit` (only on a measure), `definition`, `advanced` (boolean, default false).
- `characters` (`Oaks.Vocabulary.Character`): `key` (required, unique, a slug as for parts: `leaf.lower-surface.domatia`), `part_id` and `property_id` (required), `label` (required; unique on its part; a part's characters are listed alphabetically by it), `unit` (overrides the property's; only when the property is a measure).
- `terms` (`Oaks.Vocabulary.Term`): `property_id` (required), `name` (required; unique within its property), `definition`, `broader_id` (a broader term), `position` (required; its place in the property's list, from 0).
- `term_mappings` (`Oaks.Vocabulary.TermMapping`): `property_id`, `wording` and `term_id` (required). A wording maps once per property, whatever its case, and the term must belong to the property, or it is a record error.
- `claims` (`Oaks.Claims.Claim`; what one source says about one species): `source_id`, `species_id`, `kind` and `value_as_written` (required; kind is trait, range or status, and the value as written is the source's words), `character_id` (required for a trait, and only a trait has one), `quote`, `page`, `url`, `stated_date` and `stated_precision` (a partial date, set together, as for sources' authored date), `note`, `certainty` (1 to 4), `made_by` (required: `jeff` for what Jeff typed or transcribed, `code` for what the extraction tool's scripts parsed, `agent` for what an agent mapped) and `checked_at` (a UTC datetime, `"2026-12-09T12:00:00Z"`: when Jeff checked the claim; leave it out or `null` for an unchecked claim). One claim per source, species and character: a source's several statements on a character are several values of one claim. Oak Compendium's own claims, Jeff's conclusions, are made in the workbench, not by import. The import doesn't check a claim it adds values to: a package that gives an existing, checked claim new values sets its `checked_at` to `null`, so Jeff checks it again, and a package marks its sample's claims checked by giving them a `checked_at`. The workbench checks a claim when Jeff edits it or checks it by hand.
- `claim_values` (`Oaks.Claims.ClaimValue`; a claim's parsed values, only when its words parse): `claim_id`, `position` (from 0; unique on its claim) and `kind` (required: term, measure or relative). A term value has `term_id` and nothing else. A measure has `min` or `max`, optionally `abs_min` and `abs_max` (in order: abs min ≤ min ≤ max ≤ abs max), and `unit`: "(2)3–4(5)" is abs min 2, min 3, max 4, abs max 5; "9" is min and max 9; "to 5" is max 5 alone. A relative value (a hybrid's against its parents) has `relation` (intermediate, like_parent or beyond_parents) and `relative_to_id`, the parent, exactly when it is like_parent. The value must fit the claim's character, or it is a record error: a term of the character's property, on a categorical or presence character; a measure on a measure character, with a unit (mm, cm, m, in, ft or fraction; the character's own unit, else its property's, unless the source wrote another), or on a count character, in whole numbers with no unit. A claim holds several terms (each once), or one measure, or one relative value, checked over the claim's values written so far.
- `value_tags` (`Oaks.Claims.ValueTag`): `claim_value_id` and `tag` (required; trimmed, inner spaces collapsed and lowercased, at most 40 characters; unique per value).
- `materials` (`Oaks.Materials.Material`; Jeff's material, private to the workbench): `kind` (required: inat_comment, id_remark, manuscript, review_note or workbench_note), `text` (required; stored exactly as sent, untrimmed, and never changed), `written_on` (a date), `url`, `inat_observation_id` (integer), `location` (an iNat place or a manuscript's binder path), `jeff_id_as_written`, `community_id_as_written`, `authorship` (required: jeff, cited or not_jeff), `set_aside` (boolean, default false) and `set_aside_by` (jeff or rule, given exactly when set aside), `duplicate_of_id` (the group's original, which must not itself be a duplicate; a material can't be its own duplicate, nor become one while others point at it), `triage_state` (new, unreviewed or triaged; default new, which is what the inbox shows), `external_key` (its id where it came from; unique).
- `material_links` (`Oaks.Materials.Link`): `material_id` and `role` (required; role is about, mentions or compares), exactly one of `species_id` and `taxon_id`, and at most one of `character_id` and `part_id`. A link is unique over all six columns, empty ones included.
- `observations` (`Oaks.Observations.Observation`; Jeff's iNaturalist observations, one individual each; not private): `inat_id` (required: the iNat observation number, a positive integer; unique, so an observation is stored once), at most one of `species_id` and `taxon_id` (the taxon it is of; neither until it is placed; never one of its look-alikes), and what iNat gives, every field optional: `observed_on` (a date), `latitude` and `longitude` (given together; -90 to 90 and -180 to 180), `positional_accuracy` (whole metres, from 0), `obscured` (boolean: iNat obscured the coordinates), `place_guess`, `observer_login`, `observer_name`, `quality_grade` (research, needs_id or casual), `inat_taxon_id`, `inat_taxon_name` and `inat_taxon_rank` (iNat's taxon for it, its rank as iNat names it: species, section, genus, ...), `jeff_taxon_id`, `jeff_taxon_name` and `jeff_taxon_rank` (Jeff's current iNat ID), `description`, `photos` (a list of `{inat_id, url, license_code, attribution}`, `inat_id` and an `http` or `https` `url` required; `license_code` empty when all rights are reserved), `annotations` (a list of `{attribute, value}`, iNat's labels, both required), `fetched_at` (a UTC datetime, `"2026-12-01T10:00:00Z"`: when it was last fetched), and `set_aside` (boolean, default false). Jeff's comments on it are `materials`, whose `inat_observation_id` is its `inat_id`.
- `observation_traits` (`Oaks.Observations.Trait`; what an observation shows): `observation_id` (required) and exactly one of `character_id` and `part_id`, each once per observation.
- `observation_lookalikes` (`Oaks.Observations.Lookalike`; another taxon an observation looks like): `observation_id` (required) and exactly one of `species_id` and `taxon_id`, each once per observation, and never the taxon the observation is placed at.
- `observation_tags` (`Oaks.Observations.Tag`): `observation_id` and `tag` (required; normalized as value tags are), and at most one of `character_id` and `part_id`: a tag on the whole observation has neither, and a tag on a character or part names any one, whether or not the observation shows it. Unique per observation, tag, character and part, empty ones included.
- `sections` (`Oaks.Sections.Section`; Oak Compendium's prose, Markdown): `source_id` (required; must be Oak Compendium, which a body finds with `{"$find": {"kind": "oak_compendium"}}`), exactly one of `species_id` and `taxon_id`, `kind` (required: a species' range, growth_habit, leaves, flowers, fruits, bark, twigs, buds, hardiness_habitat, phenology or notes, a taxon's only overview; one section per kind for each species and taxon; `Oaks.Sections.Kinds`), `text` (stored as sent, untrimmed, with `\r\n` made `\n`; at most 20,000 characters; empty allowed), `provenance` (required: typed, from_material, imported, site_text_2026_11 or agent_assembled), `agent_text` (boolean, default false: the text still holds agent-written words), `external_key` (the import's natural key; unique). Its edit lock (`lock_version`) is the workbench's and isn't a field an import can send; an update of `text` moves it on (the report shows it), so a workbench tab that loaded the old text can't save over the new.

Names are rows, not list fields: send one record per synonym or common name, in the order they should show (`position`).

- `term_merges` (`Oaks.Vocabulary.TermMerge`; not a table): `from_id` and `into_id` (required), two terms of the same property. Each record merges the near-duplicate `from_id` into `into_id` and deletes it (`Oaks.Vocabulary.merge_terms/3`): its claim values move to the kept term, a claim that already holds the kept term keeps that value with the other's tags added, its term mappings and narrower terms point at the kept term, its name becomes a term mapping wording of the kept term (unless the property already maps that wording), and the kept term takes its definition if it has none. A kept term narrower than the merged one takes the merged one's place under its broader term. The claims aren't marked checked or unchecked, since what they say hasn't changed. A merge record has no `id` or `$find`; find the terms by property and name, `{"$find": {"property_id": 27, "name": "acidic"}}`. Merges run after every other table, in array order, so one can follow another (`a` into `b`, then `b` into `c`).
- `term_deletes` (`Oaks.Vocabulary.TermDelete`; not a table): `term_id` (required), the term to delete (`Oaks.Vocabulary.delete_term/2`). It is refused while claim values hold the term or terms are narrower than it: merge a term that is still used into another instead, and delete or re-point its narrower terms first (a narrower term deleted earlier in the body no longer counts). The term mappings still pointing at the term are deleted with it, since a mapping is only a source's wording of the term; re-point one to another term in the body's `term_mappings`, which runs first, to keep it.
- `character_deletes` (`Oaks.Vocabulary.CharacterDelete`; not a table): `character_id` (required), the character to delete (`Oaks.Vocabulary.delete_character/2`). It is refused while claims fill the character, material links place material at it, observations show it or are tagged on it, or a source text field shows at it (`Oaks.Workbench.Fields`, which follows the section kinds' traits).
- `property_deletes` (`Oaks.Vocabulary.PropertyDelete`; not a table): `property_id` (required), the property to delete (`Oaks.Vocabulary.delete_property/2`). It is refused while characters or terms are on it.
- `material_deletes` (`Oaks.Materials.MaterialDelete`; not a table): `material_id` (required), the material to delete (`Oaks.Materials.delete_material/2`), with its links. A material that was a duplicate group's original leaves its duplicates as originals of their own. It is refused while a claim or section cites it. Material is private, so a body with it needs `materials:read`, as one naming `materials` does.

A delete record has no `id` or `$find` of its own: its one field names the row, as a foreign key does, by integer id, `{"$find": {...}}` on the table's natural key (a term by `property_id` and `name`, a character by `key`, a property by `name`, a material by `external_key`) or `{"$ref": "name"}`; `{"term_id": {"$find": {"property_id": {"$find": {"name": "habitat"}}, "name": "acidic"}}}`. Deletes run after the merges, terms first, then characters, then properties, then materials, each in array order, and each sees what the ones before it deleted: a narrower term deleted earlier in the body no longer holds up its broader term, and one body can delete a property's terms, then its characters, then the property. A refused delete is a record error that names what still uses the row (`"acidic is still used by 2 claim values and 1 narrower term"`), and, like every error, nothing in the body is written. A refused material delete names the material by its `external_key` and what cites it (`"c13996092 is still cited by 1 claim"`).

### Create or update

- A record with neither `id` nor `$find` creates a row.
- `"id": 12` updates the existing row with that id.
- `"$find": {"field": value, ...}` updates the one existing row whose fields equal those values. Matching no row or more than one is an error.

An update changes only the fields you give. If they already have those values, the record is reported as `unchanged` and nothing is written. There is no upsert, and the only deletes are term merges (`term_merges`) and the deletes of unused terms (with their term mappings), characters and properties (`term_deletes`, `character_deletes`, `property_deletes`) and of uncited material (`material_deletes`, with its links).

Renames are refused: an update can't change a species' `scientific_name`, a taxon's `name` or `level`, a part's or character's `key`, a property's `kind`, a character's or term's `property_id`, a material's `text` or `external_key`, a claim's `character_id` (its values were checked against it; make the claim again on the right character), a claim value's `claim_id`, a link's `material_id`, an observation's `inat_id`, an observation trait's, look-alike's or tag's `observation_id`, or a section's `external_key`, `source_id`, `species_id`, `taxon_id`, `kind` or `provenance`. Rename species and taxa in the app; a part's or character's key never changes once set, and nor does a material's text.

Each table's natural key for `$find`: sources by `name`, taxa by `level` and `name`, species by `scientific_name`, parts and characters by `key`, properties by `name`, terms by `property_id` and `name`, term mappings by `property_id` and `wording`, claims by `source_id`, `species_id` and `character_id` (a spreadsheet makes one claim per cell, so they are unique in practice), claim values by `claim_id` and `position`, value tags by `claim_value_id` and `tag`, materials by `external_key`, material links by all six of their columns (`null` for the empty ones), observations by `inat_id`, observation traits by `observation_id`, `character_id` and `part_id`, observation look-alikes by `observation_id`, `species_id` and `taxon_id`, observation tags by `observation_id`, `tag`, `character_id` and `part_id` (`null` for the empty ones, and the tag as stored, normalized), and sections by `external_key`.

### Refs between records

- `"$ref": "name"` names a record so later records can point at it. Names are unique across the body. Updates (`id` or `$find`) can have a `$ref` too.
- A foreign key (`taxa.parent_id`, `species.taxon_id`, `species.parent1_id`, `species.parent2_id`, `species_sources.species_id`, `species_sources.source_id`, `names.species_id`, `names.source_id`, `parts.parent_id`, `characters.part_id`, `characters.property_id`, `terms.property_id`, `terms.broader_id`, `term_mappings.property_id`, `term_mappings.term_id`, `claims`' `source_id`, `species_id` and `character_id`, `claim_values`' `claim_id`, `term_id` and `relative_to_id`, `value_tags.claim_value_id`, `materials.duplicate_of_id`, `material_links`' `material_id`, `species_id`, `taxon_id`, `character_id` and `part_id`, `observations`' `species_id` and `taxon_id`, `observation_traits`' `observation_id`, `character_id` and `part_id`, `observation_lookalikes`' `observation_id`, `species_id` and `taxon_id`, `observation_tags`' `observation_id`, `character_id` and `part_id`, `sections`' `source_id`, `species_id` and `taxon_id`, `term_merges`' `from_id` and `into_id`, and the deletes' `term_id`, `character_id`, `property_id` and `material_id`) takes an integer id, `{"$ref": "name"}` or `{"$find": {...}}` on the key's table. A `$find` can itself use refs or `$find`s for its own foreign keys, as in the example.
- A `$ref` must name a record of the key's table that comes earlier in processing order. Refs never point forward.
- If a record has errors, records that refer to it get the error "refers to <name>, which has errors".

## Responses

A dry run (200):

```json
{
  "status": "dry_run",
  "body_sha256": "9f2c...",
  "dry_run_token": "SFMyNTY...",
  "token_expires_at": "2026-11-22T18:00:00Z",
  "summary": {"species": {"create": 1, "update": 1, "unchanged": 0}},
  "records": [
    {"table": "species", "index": 0, "ref": "alba", "action": "create", "changes": {"scientific_name": "alba", "author": "L. 1753"}},
    {"table": "species", "index": 1, "ref": null, "action": "update", "id": 57, "changes": {"author": {"from": "L.", "to": "L. 1753"}}}
  ]
}
```

Creates list the fields they set; a foreign key to a record in the body shows as `{"$ref": "name"}`. A term merge is counted under `merge` (`"term_merges": {"merge": 2}`), with `"action": "merge"`, the merged term's `id`, and as its changes the term merged (`from`) and the term kept (`into`), each with its `id` as the body gave it (an integer, or `{"$ref": "name"}` for a term made in the body) and its `name`; how many claim values moved, were merged into one their claim had, and how many term mappings and narrower terms moved; whether the merged name was added as a wording (`wording_added`); and whether the kept term took the merged one's definition (`definition_taken`). A delete is counted under `delete` (`"term_deletes": {"delete": 3}`), with `"action": "delete"`, the deleted row's `id`, and as its changes what names the row: a term's `property` (its name) and `name`, with how many term mappings were deleted with it (`term_mappings_deleted`) and their `wordings`, in alphabetical order (`{"property": "vestiture", "name": "pubescent", "term_mappings_deleted": 2, "wordings": ["downy", "hairy"]}`); a character's `key` and `label`; a property's `name`; a material's `external_key` and `kind`, never its text. Updates list each changed field's `from` and `to`, except in `materials` and `material_links`, whose updates list only `to`: the report never shows material's stored values. An apply (200) returns the same report with `"status": "applied"` and the `id` of every created row.

Errors (422) list every problem found, one entry per message, and nothing is written:

```json
{"errors": [
  {"table": "species", "index": 1, "ref": null, "field": "conservation_status", "message": "is invalid"},
  {"table": null, "index": null, "ref": null, "field": null, "message": "\"articles\" is not a table the import accepts (sources, taxa, species, species_sources, names, parts, properties, characters, terms, term_mappings, claims, claim_values, value_tags, materials, material_links, observations, observation_traits, observation_lookalikes, observation_tags, sections, term_merges, term_deletes, character_deletes, property_deletes, material_deletes)"}
]}
```

`table`, `index` and `field` are null for errors about the body as a whole. Problems with the body's shape (unknown tables or fields, bad refs) are reported before any record is checked against the database.

### Status codes

- 200: a dry run, an apply, or an import that was already applied (`"status": "already_applied"`, with `applied_at`).
- 400: the body isn't valid JSON, or `dry_run` has a value other than `true`.
- 401: no valid agent token. 403: the token lacks `packages:submit`, or `materials:read` for a body naming `materials`, `material_links` or `material_deletes`. 429: too many requests.
- 413: the body is over 8 MB.
- 415: the body isn't `application/json`.
- 422: records with errors (see above).
- 428: the apply's dry-run token is missing, invalid, expired, for a different body, or from another agent token. The message says which.
- 409: the database changed since the dry run (dry-run again), or the `import_id` was already applied with a different body.

## Re-sending and import_id

Every applied body is recorded. Sending the same bytes again, as a dry run or an apply, does nothing and returns `already_applied`. Give an `import_id` (a string of up to 200 bytes) to name an import: a body with an `import_id` that was already applied with different bytes is refused with 409, so a corrected batch needs a new `import_id`.

## The observations backfill

The iNat observations behind Jeff's material are loaded by bodies built locally, from one fetch, and sent to production as files. Production never fetches them itself.

The bodies hold the observations (`observations`) and Jeff's comments and identification remarks not yet stored (`materials`, keyed `c<comment id>` and `i<identification id>`, each linked `about` its observation's taxon in `material_links`). A new material's `written_on` is the day iNat's timestamp falls on in Jeff's time zone (`time_zone` in `config :oaks, Oaks.Observations`), and its `jeff_id_as_written` is his current identification on the observation, whenever he wrote it; none when he has none.

1. Restore a fresh copy of production (`make download-db`) and migrate it (`mix ecto.migrate`), inside the Nix shell.
2. `mix oaks.observations.backfill --out DIR` fetches every observation number Jeff's material holds from iNat, once, writes each body to `DIR/<import_id>.json` (several when they would pass 8 MB; `--import-id` names them, `observations-backfill-<date>` by default) and dry-runs them against the copy, writing nothing. It keeps only oaks: an observation whose iNat taxon (by the ancestry iNat sends with it) is neither *Quercus*, within it, nor above it is left out, and Jeff's material on it goes in a body of its own, `DIR/<import_id>-deletes.json` (`material_deletes`, by `external_key`), listed one material a line in `DIR/deletes.txt`. It adds only Jeff's words written after the latest `written_on` of his stored iNat material. Its report, printed and in `DIR/report.txt`, gives the observations to create and how each was placed (by its material's about links, by iNat's taxon, or unplaced, listed with iNat's taxon), those left out by kind of taxon, the new materials, the materials to delete (how many triaged, set aside, placed at a trait or part), the numbers iNat no longer has, and each body's size, SHA-256 and dry-run summary.
3. Once Jeff has read the report and the release with the observations tables has shipped, send each file to production byte for byte, dry run then apply, as above; the deletes body needs `materials:read`. A body applied already returns `already_applied`.
