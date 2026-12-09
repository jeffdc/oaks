"""Reading a production copy of the site's database, read-only.

The tool never writes to a database: everything it changes goes through the
import (docs/import.md). Each real run restores a fresh copy first and passes
its path.
"""
import os
import sqlite3

from .files import UsageError


def connect(path):
    if not os.path.exists(path):
        raise UsageError(f"no database at {path}")
    con = sqlite3.connect(f"file:{path}?mode=ro&immutable=1", uri=True)
    con.row_factory = sqlite3.Row
    return con


def columns(con, table):
    return {r["name"] for r in con.execute(f"pragma table_info({table})")}


def read_vocabulary(con):
    """Parts, properties, characters, terms and term mappings, keyed by
    their natural keys (docs/import.md) so the snapshot reads without ids."""
    parts = {r["id"]: dict(r) for r in con.execute("select id, key, name, parent_id, position from parts")}
    properties = {
        r["id"]: dict(r)
        for r in con.execute("select id, name, kind, unit, definition, advanced from properties")
    }
    out = {"parts": [], "properties": [], "characters": [], "terms": [], "term_mappings": []}
    for p in sorted(parts.values(), key=lambda p: p["key"]):
        parent = parts.get(p["parent_id"])
        out["parts"].append(
            {"key": p["key"], "name": p["name"], "parent": parent and parent["key"], "position": p["position"]}
        )
    for p in sorted(properties.values(), key=lambda p: p["name"]):
        out["properties"].append(
            {"name": p["name"], "kind": p["kind"], "unit": p["unit"], "definition": p["definition"],
             "advanced": bool(p["advanced"])}
        )
    for r in con.execute("select key, label, part_id, property_id, position, unit from characters order by key"):
        out["characters"].append(
            {"key": r["key"], "label": r["label"], "part": parts[r["part_id"]]["key"],
             "property": properties[r["property_id"]]["name"], "position": r["position"], "unit": r["unit"]}
        )
    terms = {}
    for r in con.execute("select id, property_id, name, definition, broader_id, position from terms"):
        terms[r["id"]] = dict(r)
    for t in sorted(terms.values(), key=lambda t: (properties[t["property_id"]]["name"], t["position"], t["name"])):
        broader = terms.get(t["broader_id"])
        out["terms"].append(
            {"property": properties[t["property_id"]]["name"], "name": t["name"], "definition": t["definition"],
             "broader": broader and broader["name"], "position": t["position"]}
        )
    for r in con.execute("select property_id, wording, term_id from term_mappings order by id"):
        out["term_mappings"].append(
            {"property": properties[r["property_id"]]["name"], "wording": r["wording"],
             "term": terms[r["term_id"]]["name"]}
        )
    return out


def read_species(con):
    return {r["scientific_name"]: r["id"] for r in con.execute("select id, scientific_name from species")}


def read_sources(con):
    return {r["id"]: r["name"] for r in con.execute("select id, name from sources")}


def read_claims(con, species_names=None):
    """Every trait claim, with its values and tags, on the given species
    (all when None). made_by and checked_at come along when the database has
    them (the checked mark, docs/facts-expansion/source-extraction-plan.md)."""
    have = columns(con, "claims")
    extra = [c for c in ("made_by", "checked_at") if c in have]
    select = ", ".join(f"c.{c}" for c in extra)
    rows = con.execute(
        f"""
        select c.id, c.source_id, s.scientific_name as species, ch.key as character, c.value_as_written,
               c.quote, c.page, c.url, c.stated_date, c.stated_precision {', ' + select if select else ''}
        from claims c
        join species s on s.id = c.species_id
        join characters ch on ch.id = c.character_id
        where c.kind = 'trait'
        order by c.id
        """
    ).fetchall()
    wanted = set(species_names) if species_names is not None else None
    claims = {}
    for r in rows:
        if wanted is not None and r["species"] not in wanted:
            continue
        claims[r["id"]] = dict(r) | {"values": []}
    values = con.execute(
        """
        select v.id, v.claim_id, v.position, v.kind, t.name as term, v.abs_min, v.min, v.max, v.abs_max, v.unit,
               v.relation
        from claim_values v left join terms t on t.id = v.term_id
        order by v.claim_id, v.position
        """
    ).fetchall()
    by_id = {}
    for v in values:
        claim = claims.get(v["claim_id"])
        if claim is None:
            continue
        value = {"position": v["position"], "kind": v["kind"], "tags": []}
        if v["kind"] == "term":
            value["term"] = v["term"]
        elif v["kind"] == "measure":
            value["measure"] = {
                k: v[k] for k in ("abs_min", "min", "max", "abs_max", "unit") if v[k] is not None
            }
        else:
            value["relation"] = v["relation"]
        claim["values"].append(value)
        by_id[v["id"]] = value
    for t in con.execute("select claim_value_id, tag from value_tags order by tag"):
        if t["claim_value_id"] in by_id:
            by_id[t["claim_value_id"]]["tags"].append(t["tag"])
    return list(claims.values())
