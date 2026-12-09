"""Adapter (a): the site's species_sources text for one source.

Reads each field of the source's species_sources rows on the run's species.
`range` is never read (it waits for the place scheme); `miscellaneous` only
with --include-miscellaneous. --overlay takes a pending import body's
species_sources records (keyed by $find on species scientific_name and
source_id, as compendium-notes/workbench-session/loads/oow_fields.json is)
and reads their fields as if applied; the ledger records the overlay and its
SHA-256.
"""
from .. import config, db
from ..files import UsageError, read_json, sha256_file

NAME = "site"
HELP = "the site's species_sources text for a source id"
FIELDS = ["growth_habit", "leaves", "flowers", "fruits", "bark", "twigs", "buds", "hardiness_habitat"]


def add_arguments(p):
    p.add_argument("--db", required=True, help="the production copy")
    p.add_argument("--source", type=int, required=True, help="the source id")
    p.add_argument("--overlay", help="a pending import body whose species_sources fields to read as applied")
    p.add_argument("--include-miscellaneous", action="store_true", help="read the miscellaneous field too")
    p.add_argument("--config", help="the source config's slug (default: the one naming this source)")


def overlay_fields(body, source_id):
    """species scientific_name -> {field: text} from an import body's
    species_sources updates for this source."""
    out = {}
    for rec in body.get("species_sources", []):
        find = rec.get("$find") or {}
        if find.get("source_id") != source_id:
            continue
        species = ((find.get("species_id") or {}).get("$find") or {}).get("scientific_name")
        if not species:
            raise UsageError("an overlay record isn't keyed by $find on species scientific_name and source_id")
        out[species] = {k: v for k, v in rec.items() if not k.startswith("$") and isinstance(v, str)}
    return out


def ingest(args, run):
    con = db.connect(args.db)
    sources = db.read_sources(con)
    if args.source not in sources:
        raise UsageError(f"no source {args.source} in the database")
    name = sources[args.source]
    slug = args.config or config.for_source(name)
    config.load(slug)
    fields = FIELDS + (["miscellaneous"] if args.include_miscellaneous else [])
    overlay = overlay_fields(read_json(args.overlay), args.source) if args.overlay else {}
    rows = con.execute(
        f"""select s.scientific_name, ss.url, {', '.join('ss.' + f for f in fields)}
            from species_sources ss join species s on s.id = ss.species_id
            where ss.source_id = ? order by s.scientific_name""",
        (args.source,),
    ).fetchall()
    wanted = set(run["species"])
    passages, overlaid = [], 0
    for r in rows:
        species = r["scientific_name"]
        if species not in wanted:
            continue
        over = overlay.get(species, {})
        for field in fields:
            text, from_overlay = r[field], False
            if field in over:
                text, from_overlay = over[field], True
            if not text or not text.strip():
                continue
            locator = {"field": field}
            if r["url"]:
                locator["url"] = r["url"]
            if from_overlay:
                locator["overlay"] = True
                overlaid += 1
            passages.append(
                {"passage_id": f"site:{args.source}:{species}:{field}", "adapter": NAME,
                 "source_id": args.source, "source": name, "config": slug, "species": species,
                 "field": field, "text": text, "locator": locator}
            )
    event = {"source_id": args.source, "fields": fields, "passages": len(passages)}
    if args.overlay:
        event["overlay"] = {"path": args.overlay, "sha256": sha256_file(args.overlay),
                            "passages_from_overlay": overlaid}
    return passages, event
