"""Adapter (b): existing claims with words but no values.

The spreadsheet load gave each cell a claim on one character with the cell
as its words; 236 of them didn't parse. Each such claim on the run's species
becomes a passage whose text is its words. The claims step then gives that
claim values on its own character (unchecking it) and makes new claims of the
same source for the other characters the cell describes, each quoting it.

Oak Compendium's claims are Jeff's conclusions and are never read.
"""
from .. import config, db
from ..files import UsageError

NAME = "claims"
HELP = "existing claims with words but no values (the spreadsheet's cells)"


def add_arguments(p):
    p.add_argument("--db", required=True, help="the production copy")
    p.add_argument("--source", type=int, help="only this source's claims (default: every source but Oak Compendium)")
    p.add_argument("--config", default="spreadsheet-cells", help="the source config's slug")


def ingest(args, run):
    con = db.connect(args.db)
    config.load(args.config)
    oc = [r[0] for r in con.execute("select id from sources where kind = 'oak_compendium'")]
    if args.source is not None and args.source in oc:
        raise UsageError("Oak Compendium's claims are Jeff's conclusions; they aren't extracted")
    rows = con.execute(
        """
        select c.id, c.source_id, so.name as source, s.scientific_name, ch.key as character,
               c.value_as_written, c.page, c.url
        from claims c
        join sources so on so.id = c.source_id
        join species s on s.id = c.species_id
        join characters ch on ch.id = c.character_id
        where c.kind = 'trait'
          and not exists (select 1 from claim_values v where v.claim_id = c.id)
          and coalesce(trim(c.value_as_written), '') != ''
        order by c.id
        """
    ).fetchall()
    wanted = set(run["species"])
    passages = []
    for r in rows:
        if r["source_id"] in oc or r["scientific_name"] not in wanted:
            continue
        if args.source is not None and r["source_id"] != args.source:
            continue
        locator = {"claim_id": r["id"]}
        if r["page"]:
            locator["page"] = r["page"]
        if r["url"]:
            locator["url"] = r["url"]
        passages.append(
            {"passage_id": f"claim:{r['id']}", "adapter": NAME, "source_id": r["source_id"],
             "source": r["source"], "config": args.config, "species": r["scientific_name"],
             "field": r["character"], "text": r["value_as_written"], "locator": locator,
             "claim": {"id": r["id"], "character": r["character"]}}
        )
    return passages, {"source_id": args.source, "passages": len(passages)}
