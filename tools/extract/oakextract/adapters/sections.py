"""Adapter (d): Jeff's own Oak Compendium sections, as his research source's claims.

Oak Compendium's prose is Jeff's, written as sections (the site's old text,
loaded 2026-12, and what he writes since). What it states is evidence, not a
conclusion: its facts become claims of his research source (`--as-source`,
kind `jeff_research`), which his conclusions then use or cite in the
workbench. Only his own words are read: a section flagged as agent text is
left out. Its first tag is the passage's field; range and miscellaneous
sections are skipped unless asked for, as for the site's text.
"""
from .. import config, db
from ..files import UsageError

NAME = "sections"
HELP = "Jeff's own Oak Compendium sections, as claims of his research source"

SKIPPED = ("range", "miscellaneous")


def add_arguments(p):
    p.add_argument("--db", required=True, help="the production copy")
    p.add_argument("--as-source", type=int, required=True,
                   help="the source the claims belong to: Jeff's research source (kind jeff_research)")
    p.add_argument("--config", default="jeff-sections", help="the source config's slug")
    p.add_argument("--include-miscellaneous", action="store_true", help="also read miscellaneous sections")


def ingest(args, run):
    con = db.connect(args.db)
    config.load(args.config)
    source = con.execute("select id, name, kind from sources where id = ?", (args.as_source,)).fetchone()
    if source is None or source["kind"] != "jeff_research":
        raise UsageError(f"source {args.as_source} isn't Jeff's research source (kind jeff_research)")
    rows = con.execute(
        """
        select se.id, s.scientific_name, se.text,
               (select t.tag from section_tags t where t.section_id = se.id order by t.id limit 1) as tag
        from sections se
        join sources so on so.id = se.source_id
        join species s on s.id = se.species_id
        where so.kind = 'oak_compendium' and not se.agent_text and trim(se.text) != ''
        order by s.scientific_name, se.position
        """
    ).fetchall()
    skipped = ("range",) if args.include_miscellaneous else SKIPPED
    wanted = set(run["species"])
    passages, left = [], 0
    for r in rows:
        if r["scientific_name"] not in wanted:
            continue
        if r["tag"] in skipped:
            left += 1
            continue
        passages.append(
            {"passage_id": f"section:{r['id']}", "adapter": NAME, "source_id": source["id"],
             "source": source["name"], "config": args.config, "species": r["scientific_name"],
             "field": r["tag"] or "section", "text": r["text"], "locator": {"section_id": r["id"]}}
        )
    return passages, {"as_source": source["id"], "passages": len(passages), "skipped_sections": left}
