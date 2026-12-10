"""Step 5: the vocabulary proposal (vocabulary-proposal.md) and its draft
import body (vocabulary.json).

Gathers, from the valid mappings: the themes with no character (with the
characters, parts, properties and terms the agent proposed for them), the
terms the vocabulary lacks, and every wording that names a term without
being its name or an existing mapping, which becomes a term mapping. Each
proposal line has a key (`term:color:grayish brown`, `mapping:vestiture:
hairless`, `character:plant.crown-shape`, ...). Jeff turns a line down by
listing its key under "reject" in vocabulary-decisions.json; a rerun leaves
it out of the body and lists it, and its clauses stay unextracted.
"""
import hashlib
import json
import re
from collections import Counter, defaultdict
from pathlib import Path

from . import measure
from .files import CLAUSES, PROPOSAL, VOCABULARY, VOCABULARY_BODY, need, read_json, read_jsonl, write_json
from .mappings import check
from .vocab import Vocabulary, norm

DECISIONS = "vocabulary-decisions.json"
EXAMPLES = 4


def decisions(run):
    path = Path(run) / DECISIONS
    if not path.exists():
        return {"reject": []}
    d = read_json(path)
    return {"reject": list(d.get("reject", []))}


MAX_WORDING = 40


def mappable(prop, wording, vocab):
    """Whether a wording can be a term mapping: not on a presence property
    (its wording names the feature, so "axillary tufts" would read as present
    on every presence character of a part), not split ("covered with ...
    hairs"), and short enough to be a wording rather than a reading of a
    clause."""
    kind = (vocab.properties.get(prop) or {}).get("kind")
    return kind != "presence" and "..." not in wording and len(wording.strip()) <= MAX_WORDING


def ref(key):
    return re.sub(r"[^a-z0-9.]+", "-", key.lower()).strip("-")


def _value_text(v):
    return v["term"] if "term" in v else measure.describe(v["measure"])


class Gathered:
    """What the mappings ask of the vocabulary."""

    def __init__(self):
        self.new_terms = defaultdict(lambda: {"wordings": Counter(), "clauses": [], "species": set()})
        self.wordings = defaultdict(lambda: defaultdict(lambda: {"count": 0, "clauses": [], "written": None}))
        self.themes = defaultdict(lambda: {"items": [], "species": set(), "proposals": Counter(),
                                           "characters": {}, "properties": {}, "parts": {}})
        self.not_traits = defaultdict(list)


def gather(vocab, clauses, valid):
    g = Gathered()

    def take_value(prop, value, clause, new_property=False):
        if "term" not in value:
            return
        term, wording = value["term"], value["wording"]
        if not new_property and not vocab.has_term(prop, term):
            t = g.new_terms[(prop, term)]
            t["wordings"][wording.lower()] += 1
            t["clauses"].append(clause)
            t["species"].add(clause["species"])
        n = norm(wording)
        if n == norm(term) or (prop, n) in vocab.mapped or not mappable(prop, wording, vocab):
            return
        w = g.wordings[(prop, n)][term]
        w["count"] += 1
        w["clauses"].append(clause)
        w["written"] = w["written"] or wording.strip().lower()

    for cid, rec in valid.items():
        clause = clauses[cid]
        for item in rec["items"]:
            if item["kind"] == "character":
                prop = vocab.character(item["character"])["property"]
                for v in item["values"]:
                    take_value(prop, v, clause)
            elif item["kind"] == "no_character":
                th = g.themes[item["theme"]]
                th["items"].append((clause, item))
                th["species"].add(clause["species"])
                p = item.get("proposal")
                if p:
                    key = p["character"]["key"]
                    th["proposals"][key] += 1
                    th["characters"].setdefault(key, p["character"])
                    if p.get("property"):
                        th["properties"].setdefault(p["property"]["name"], p["property"])
                    if p.get("part"):
                        th["parts"].setdefault(p["part"]["key"], p["part"])
                    new_property = p["character"]["property"] not in vocab.properties
                    for v in p["values"]:
                        take_value(p["character"]["property"], v, clause, new_property)
            else:
                g.not_traits[item["reason"]].append((clause, item))
    return g


def _theme_terms(theme, vocab):
    """Terms of the theme's new properties, by property: {prop: Counter}."""
    out = defaultdict(Counter)
    for _clause, item in theme["items"]:
        p = item.get("proposal")
        if p and p["character"]["property"] not in vocab.properties:
            for v in p["values"]:
                if "term" in v:
                    out[p["character"]["property"]][v["term"]] += 1
    return out


def build(run, name):
    """Writes vocabulary-proposal.md and vocabulary.json. Returns the counts."""
    run = Path(run)
    vocab = Vocabulary(read_json(need(run, VOCABULARY, "read")))
    clauses = {c["clause_id"]: c for c in read_jsonl(need(run, CLAUSES, "split"))}
    report = check(run)
    rejected = set(decisions(run)["reject"])
    g = gather(vocab, clauses, report.valid)

    body = {"parts": [], "properties": [], "characters": [], "terms": [], "term_mappings": []}
    lines = {"themes": [], "terms": [], "mappings": [], "conflicts": [], "rejected": []}
    positions = defaultdict(int)
    for p in vocab.snapshot["parts"]:
        positions[("part", p.get("parent"))] = max(positions[("part", p.get("parent"))], p["position"] + 1)
    for c in vocab.snapshot["characters"]:
        positions[("character", c["part"])] = max(positions[("character", c["part"])], c["position"] + 1)
    for t in vocab.snapshot["terms"]:
        positions[("term", t["property"])] = max(positions[("term", t["property"])], t["position"] + 1)

    def next_position(kind, owner):
        n = positions[(kind, owner)]
        positions[(kind, owner)] = n + 1
        return n

    def prop_id(prop):
        if prop in vocab.properties:
            return {"$find": {"name": prop}}
        return {"$ref": ref(f"property:{prop}")}

    def part_id(part):
        if part in vocab.parts:
            return {"$find": {"key": part}}
        return {"$ref": ref(f"part:{part}")}

    term_refs = {}

    def term_id(prop, term):
        if vocab.has_term(prop, term):
            return {"$find": {"property_id": prop_id(prop), "name": term}}
        return term_refs.get((prop, term))

    def add_term(prop, term, key):
        r = ref(key)
        body["terms"].append({"$ref": r, "property_id": prop_id(prop), "name": term,
                              "position": next_position("term", prop)})
        term_refs[(prop, term)] = {"$ref": r}

    # Themes, with their proposed parts, properties, characters and terms.
    new_props, new_chars = set(), {}
    for theme_name, th in sorted(g.themes.items(), key=lambda kv: (-len(kv[1]["items"]), kv[0])):
        entry = {"theme": theme_name, "count": len(th["items"]), "species": sorted(th["species"]),
                 "examples": th["items"][:EXAMPLES], "keys": []}
        if th["proposals"]:
            key = th["proposals"].most_common(1)[0][0]
            ch = th["characters"][key]
            others = [k for k in th["proposals"] if k != key]
            entry["character"], entry["others"] = ch, others
            ckey = f"character:{key}"
            entry["keys"].append(ckey)
            if ckey in rejected:
                lines["rejected"].append((ckey, f"theme {theme_name}"))
            elif key in new_chars:
                entry["same_as"] = new_chars[key]
            else:
                new_chars[key] = theme_name
                part = th["parts"].get(ch["part"])
                if part and part["key"] not in vocab.parts and not any(
                    p["key"] == part["key"] for p in body["parts"]
                ):
                    rec = {"$ref": ref(f"part:{part['key']}"), "key": part["key"], "name": part["name"],
                           "position": next_position("part", part.get("parent"))}
                    if part.get("parent"):
                        rec["parent_id"] = part_id(part["parent"])
                    body["parts"].append(rec)
                    entry["keys"].append(f"part:{part['key']}")
                prop = th["properties"].get(ch["property"])
                if prop and prop["name"] not in vocab.properties:
                    entry["property"] = prop
                    if prop["name"] not in new_props:
                        new_props.add(prop["name"])
                        rec = {"$ref": ref(f"property:{prop['name']}"), "name": prop["name"],
                               "kind": prop["kind"]}
                        for k in ("unit", "definition"):
                            if prop.get(k):
                                rec[k] = prop[k]
                        body["properties"].append(rec)
                rec = {"$ref": ref(ckey), "key": key, "part_id": part_id(ch["part"]),
                       "property_id": prop_id(ch["property"]), "label": ch["label"],
                       "position": next_position("character", ch["part"])}
                if ch.get("unit"):
                    rec["unit"] = ch["unit"]
                body["characters"].append(rec)
            if ckey not in rejected:
                entry["terms"] = {}
                for prop_name, counter in _theme_terms(th, vocab).items():
                    names = []
                    for term, _n in counter.most_common():
                        tkey = f"term:{prop_name}:{term}"
                        if tkey in rejected:
                            lines["rejected"].append((tkey, f"theme {theme_name}"))
                            continue
                        if (prop_name, term) not in term_refs:
                            add_term(prop_name, term, tkey)
                        names.append(term)
                    entry["terms"][prop_name] = names
        lines["themes"].append(entry)

    # New terms on existing properties.
    for (prop, term), t in sorted(g.new_terms.items()):
        tkey = f"term:{prop}:{term}"
        row = (tkey, prop, term, t)
        if tkey in rejected:
            lines["rejected"].append((tkey, "new term"))
            continue
        add_term(prop, term, tkey)
        lines["terms"].append(row)

    # Term mappings, and wordings read as more than one term.
    for (prop, n), by_term in sorted(g.wordings.items()):
        if len(by_term) > 1:
            lines["conflicts"].append((prop, n, by_term))
            continue
        term, w = next(iter(by_term.items()))
        mkey = f"mapping:{prop}:{w['written']}"
        if n in vocab.index.get(prop, {}):
            lines["conflicts"].append((prop, n, by_term))
            continue
        if mkey in rejected:
            lines["rejected"].append((mkey, f"-> {term}"))
            continue
        tid = term_id(prop, term)
        if tid is None:
            lines["rejected"].append((mkey, f"-> {term}, whose term was turned down"))
            continue
        body["term_mappings"].append({"property_id": prop_id(prop), "wording": w["written"], "term_id": tid})
        lines["mappings"].append((mkey, prop, w["written"], term, w))

    body = {k: v for k, v in body.items() if v}
    digest = hashlib.sha256(json.dumps(body, sort_keys=True).encode()).hexdigest()[:8]
    body = {"import_id": f"extract-{name}-vocabulary-{digest}"} | body
    write_json(run / VOCABULARY_BODY, body)
    md = _markdown(name, run, report, clauses, g, lines, vocab)
    (run / PROPOSAL).write_text(md, encoding="utf-8")
    return {
        "themes": len(lines["themes"]),
        "new terms": len(lines["terms"]),
        "term mappings": len(lines["mappings"]),
        "conflicts": len(lines["conflicts"]),
        "turned down": len(lines["rejected"]),
        "unmapped clauses": len(report.unmapped),
        "mapping errors": len(report.errors),
        "body": {k: len(v) for k, v in body.items() if isinstance(v, list)},
    }


def _example(clause):
    return f"*{clause['species']}*: \"{clause['text']}\""


def _markdown(name, run, report, clauses, g, lines, vocab):
    placed = sum(1 for c in clauses.values() if c["status"] == "placed")
    open_ = len(clauses) - placed
    out = [f"# Vocabulary proposal: {name}", ""]
    out.append(
        f"From {len(clauses)} clauses: {placed} placed by code, {len(report.valid)} mapped by the agent, "
        f"{len(report.unmapped)} not yet mapped, {len(report.errors)} mapping error(s)."
        + (" **The proposal is partial until every open clause is mapped.**" if report.unmapped else "")
    )
    out.append("")
    out.append(
        "To turn a line down, list its key under `reject` in `vocabulary-decisions.json` "
        '(`{"reject": ["term:color:grayish brown"]}`) and rerun `extract.py vocabulary`; its clauses stay '
        "unextracted and are listed in the review sheets. To change a line (a term's name, a character's "
        "key or label), have the agent change the mappings and rerun. What is left loads with "
        "`vocabulary.json`, dry run first."
    )
    out.append("")
    out.append(f"## Themes with no character ({len(lines['themes'])})")
    out.append("")
    out.append("Most frequent first. Each proposes a character, unless the agent proposed none; the details follow "
               "the table.")
    out.append("")
    out.append("| theme | clauses | species | proposed character | property |")
    out.append("|---|---:|---:|---|---|")
    for e in lines["themes"]:
        ch = e.get("character")
        if ch:
            new = " (new)" if e.get("property") else ""
            row = f"`{ch['key']}` | {ch['property']}{new}"
        else:
            row = "none | "
        out.append(f"| {e['theme']} | {e['count']} | {len(e['species'])} | {row} |")
    out.append("")
    for e in lines["themes"]:
        out.append(f"### {e['theme']} ({e['count']} clause(s), {len(e['species'])} species)")
        out.append("")
        ch = e.get("character")
        if ch:
            prop = e.get("property")
            kind = (prop or vocab.properties.get(ch["property"]) or {}).get("kind", "?")
            new = " (new property)" if prop else ""
            out.append(
                f"- `character:{ch['key']}`: \"{ch['label']}\" on part `{ch['part']}`, property "
                f"*{ch['property']}*{new}, {kind}" + (f", in {ch['unit']}" if ch.get("unit") else "")
            )
            for pkey in [k for k in e["keys"] if k.startswith("part:")]:
                out.append(f"- `{pkey}`: a new part")
            if e.get("same_as"):
                out.append(f"- the same character as the theme *{e['same_as']}*")
            if e.get("others"):
                out.append(f"- the agent also proposed: {', '.join('`' + k + '`' for k in e['others'])}")
            for prop_name, names in (e.get("terms") or {}).items():
                out.append(f"- terms of *{prop_name}*: {', '.join(names)}")
        else:
            out.append("- no character proposed: these stay unextracted unless Jeff names one")
        for clause, item in e["examples"]:
            out.append(f"- {_example(clause)} ({item['wording']})")
        out.append("")
    out.append(f"## New terms on existing properties ({len(lines['terms'])})")
    out.append("")
    out.append("| key | property | term | wordings | clauses | species |")
    out.append("|---|---|---|---|---:|---:|")
    for tkey, prop, term, t in lines["terms"]:
        wordings = ", ".join(f"{w} ({n})" for w, n in t["wordings"].most_common())
        out.append(f"| `{tkey}` | {prop} | {term} | {wordings} | {len(t['clauses'])} | {len(t['species'])} |")
    out.append("")
    out.append(f"## Term mappings ({len(lines['mappings'])})")
    out.append("")
    out.append("Each a source's wording for a term; accepted, code places it in later sources. None is proposed "
               f"for a presence property, a split wording (\"...\") or one over {MAX_WORDING} characters: those "
               "stay readings of their clauses.")
    out.append("")
    out.append("| key | property | wording | term | uses |")
    out.append("|---|---|---|---|---:|")
    for mkey, prop, wording, term, w in lines["mappings"]:
        new = "" if vocab.has_term(prop, term) else " (new)"
        out.append(f"| `{mkey}` | {prop} | {wording} | {term}{new} | {w['count']} |")
    out.append("")
    if lines["conflicts"]:
        out.append(f"## Wordings read more than one way ({len(lines['conflicts'])})")
        out.append("")
        out.append("No mapping is proposed for these: the agent read the wording as different terms, or it is "
                   "already another term's name. Each stays as the agent read it, clause by clause.")
        out.append("")
        for prop, n, by_term in lines["conflicts"]:
            readings = "; ".join(
                f"{term} ({w['count']}: {_example(w['clauses'][0])})" for term, w in by_term.items()
            )
            existing = vocab.index.get(prop, {}).get(n)
            also = f" (already names {existing})" if existing else ""
            out.append(f"- *{prop}*, \"{n}\"{also}: {readings}")
        out.append("")
    if lines["rejected"]:
        out.append(f"## Turned down ({len(lines['rejected'])})")
        out.append("")
        for key, why in lines["rejected"]:
            out.append(f"- `{key}` ({why})")
        out.append("")
    out.append("## Not traits")
    out.append("")
    out.append("Listed, never extracted: they stay in the review sheets' unextracted clauses.")
    out.append("")
    for reason, items in sorted(g.not_traits.items(), key=lambda kv: -len(kv[1])):
        examples = "; ".join(f"\"{item['wording']}\"" for _c, item in items[:EXAMPLES])
        out.append(f"- {reason}: {len(items)} ({examples})")
    out.append("")
    return "\n".join(out)
