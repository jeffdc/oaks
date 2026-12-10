"""Step 6: a batch's claims package (claims-<batch>.json), its review sheet
(review-<batch>.md) and its ledger lines.

The rules (docs/facts-expansion/source-extraction-plan.md):

- One claim per source, species and character: several statements on one
  character become several values of one claim (terms; a claim holds one
  measure, so a second is left, with why).
- An existing claim wins: where the source already has a claim on that
  species and character, nothing is written to it, and every extracted value
  it lacks is listed as a clash.
- The exception is adapter (b), the claims' words: values read from a
  claim's own words on its own character are added to that claim, which is
  unchecked (`checked_at` null). Its other characters become new claims of
  the same source, quoting the words.
- A statement whose term or character the vocabulary doesn't have yet is
  held, and the whole claim with it, until Jeff's vocabulary loads; one he
  turned down stays unextracted.
- A new claim is made by code when every value came from code, else by the
  agent, and unchecked.
"""
import hashlib
import json
import random
from collections import defaultdict
from pathlib import Path

from . import config, measure
from .files import (
    CLAUSES, EXISTING, LEDGER, PASSAGES, VOCABULARY, UsageError, append_jsonl, load_run, need, now,
    read_json, read_jsonl, write_json,
)
from .mappings import check
from .proposal import decisions
from .vocab import Vocabulary

SAMPLE = 5


def _key(source_id, species, character):
    return f"{source_id}:{species}:{character}"


def describe(value):
    text = value["term"] if "term" in value else measure.describe(value["measure"])
    if value.get("tags"):
        text += f" [{', '.join(value['tags'])}]"
    return text


MM = {"mm": 1, "cm": 10, "m": 1000, "in": 25.4, "ft": 304.8}
ROUNDING = 0.06


def _numbers(measure):
    """A measure's numbers in mm (or as they are, for a count or fraction).
    An absolute bound left out is the range's own end: "(1)1-2(3)" and
    "1-2(3)" are the same measure."""
    factor = MM.get(measure.get("unit"), 1)
    bounds = {k: measure.get(k) for k in ("abs_min", "min", "max", "abs_max")}
    if bounds["abs_min"] is None:
        bounds["abs_min"] = bounds["min"]
    if bounds["abs_max"] is None:
        bounds["abs_max"] = bounds["max"]
    return [None if v is None else v * factor for v in bounds.values()]


def _same(a, b):
    """Whether two values agree: "same", "rounding" (measures within 6%
    once in one unit, as a source's inches converted to cm and rounded are),
    or None."""
    if "term" in a or "term" in b:
        return "same" if a.get("term") == b.get("term") else None
    ua, ub = a["measure"].get("unit"), b["measure"].get("unit")
    if (ua in MM) != (ub in MM) or (ua not in MM and ua != ub):
        return None
    na, nb = _numbers(a["measure"]), _numbers(b["measure"])
    if any((x is None) != (y is None) for x, y in zip(na, nb)):
        return None
    pairs = [(x, y) for x, y in zip(na, nb) if x is not None]
    if all(abs(x - y) < 1e-9 for x, y in pairs):
        return "same"
    if all(abs(x - y) <= ROUNDING * max(abs(x), abs(y)) for x, y in pairs):
        return "rounding"
    return None


class Statement:
    """One clause's values on one character."""

    def __init__(self, clause, passage, character, values, made_by):
        self.clause, self.passage = clause, passage
        self.character, self.values, self.made_by = character, values, made_by

    @property
    def key(self):
        return _key(self.clause["source_id"], self.clause["species"], self.character)

    @property
    def own_claim(self):
        claim = self.passage.get("claim")
        return claim["id"] if claim and claim["character"] == self.character else None


def statements(clauses, passages, valid, vocab, rejected, configs):
    """(statements, held, left): what each clause yields, what waits for the
    vocabulary, and what stays unextracted, with why."""
    out, held, left = [], [], []

    def take(clause, character_key, values, made_by, why_missing):
        passage = passages[clause["passage_id"]]
        cfg = configs.setdefault(passage["config"], config.load(passage["config"]))
        character = vocab.character(character_key)
        if character is None:
            reason = "turned down" if f"character:{character_key}" in rejected else "waiting for the vocabulary"
            (left if reason == "turned down" else held).append((clause, f"{why_missing} ({reason})"))
            return
        fitted = []
        for v in values:
            v2, problem, new = vocab.check_value(v, character, cfg.get("default_unit"))
            if problem:
                left.append((clause, f"{character_key}: {describe(v)}: {problem}"))
                return
            if new:
                tkey = f"term:{character['property']}:{v['term']}"
                if tkey in rejected:
                    left.append((clause, f"{character_key}: term {v['term']!r} turned down"))
                else:
                    held.append((clause, f"{character_key}: term {v['term']!r} waiting for the vocabulary"))
                return
            fitted.append(v2)
        out.append(Statement(clause, passage, character_key, fitted, made_by))

    for cid, clause in clauses.items():
        if clause["status"] == "placed":
            for c in clause["claims"]:
                take(clause, c["character"], c["values"], "code", c["character"])
            continue
        rec = valid.get(cid)
        if rec is None:
            left.append((clause, "not mapped"))
            continue
        for item in rec["items"]:
            if item["kind"] == "character":
                take(clause, item["character"], item["values"], "agent", item["character"])
            elif item["kind"] == "no_character":
                p = item.get("proposal")
                if p and p["values"]:
                    take(clause, p["character"]["key"], p["values"], "agent",
                         f"no character: {item['theme']}, \"{item['wording']}\"")
                else:
                    left.append((clause, f"no character: {item['theme']}, \"{item['wording']}\""))
            else:
                left.append((clause, f"not a trait ({item['reason']}): \"{item['wording']}\""))
    return out, held, left


def _merge(group):
    """The claim's values from its statements, and what doesn't fit (one
    measure per claim, terms or a measure)."""
    values, dropped = [], []
    for s in group:
        for v in s.values:
            same = next((x for x in values if "term" in v and x.get("term") == v["term"]), None)
            if same:
                # A claim holds a term once. A repeat with other qualifiers
                # is a different statement ("densely", and "less" on
                # saplings): merging the tags would say neither, so the
                # first stands and the repeat is listed.
                if set(same.get("tags", [])) != set(v.get("tags", [])):
                    dropped.append((s.clause, f"{s.character}: {describe(v)}: the claim already has "
                                              f"{describe(same)}; a term is held once"))
                continue
            kinds = {"term" if "term" in x else "measure" for x in values}
            if values and ("measure" in kinds or "measure" in v):
                dropped.append((s.clause, f"{s.character}: {describe(v)}: a claim holds several terms, "
                                          "or one measure"))
                continue
            values.append(dict(v))
    return values, dropped


def _value_records(claim_ref, values, character, start, body):
    prop = character["property"]
    for i, v in enumerate(values, start):
        vref = f"{claim_ref}.v{i}"
        rec = {"$ref": vref, "claim_id": {"$ref": claim_ref}, "position": i}
        if "term" in v:
            rec |= {"kind": "term",
                    "term_id": {"$find": {"property_id": {"$find": {"name": prop}}, "name": v["term"]}}}
        else:
            rec |= {"kind": "measure"} | v["measure"]
        body["claim_values"].append(rec)
        for t in v.get("tags", []):
            body["value_tags"].append({"claim_value_id": {"$ref": vref}, "tag": t})


def _locator(rec, passage):
    loc = passage.get("locator", {})
    if loc.get("url"):
        rec["url"] = loc["url"]
    if loc.get("page"):
        rec["page"] = loc["page"]


def build(run, batch, write=True, check_sample=None):
    """Builds the batch's package, review sheet and ledger lines. With
    `check_sample` (a UTC timestamp), the sample species' claims carry it as
    `checked_at`: the body to apply once Jeff has read the sample."""
    run = Path(run)
    meta = load_run(run)
    batches = meta.get("batches", {})
    if batch not in batches:
        raise UsageError(f"no batch {batch!r} in run.json; its batches are {', '.join(batches) or 'none'}")
    species = set(batches[batch])
    vocab = Vocabulary(read_json(need(run, VOCABULARY, "read")))
    existing_claims = read_json(need(run, EXISTING, "read"))
    passages = {p["passage_id"]: p for p in read_jsonl(need(run, PASSAGES, "ingest"))}
    clauses = {
        c["clause_id"]: c for c in read_jsonl(need(run, CLAUSES, "split")) if c["species"] in species
    }
    report = check(run)
    if report.errors:
        raise UsageError(f"the mappings have {len(report.errors)} error(s): run `extract.py validate` and fix them")
    rejected = set(decisions(run)["reject"])
    stmts, held, left = statements(clauses, passages, report.valid, vocab, rejected, {})

    existing = {_key(c["source_id"], c["species"], c["character"]): c for c in existing_claims}
    made_elsewhere = {}
    for e in read_jsonl(run / LEDGER):
        if e.get("event") == "claims" and e.get("batch") != batch:
            for k in e.get("claims", []):
                made_elsewhere[k] = e["batch"]

    groups = defaultdict(list)
    for s in stmts:
        groups[s.key].append(s)
    held_keys = {
        f"{clause['source_id']}:{clause['species']}:{why.split(':', 1)[0]}" for clause, why in held
    }

    body = {"claims": [], "claim_values": [], "value_tags": []}
    made, clashes, agree = [], [], 0
    by_passage = defaultdict(lambda: {"claims": set(), "left": []})
    n = 0
    for key in sorted(groups):
        group = groups[key]
        source_id, sp, char = key.split(":", 2)
        source_id = int(source_id)
        character = vocab.character(char)
        if key in held_keys:
            for s in group:
                held.append((s.clause, f"{char}: held with the claim's other values"))
            continue
        e = existing.get(key)
        own = [s for s in group if e and s.own_claim == e["id"]]
        others = [s for s in group if s not in own]
        new_values = []
        claim_ref = None
        if e and own and not e["values"]:
            n += 1
            claim_ref = f"c{n}"
            new_values, dropped = _merge(own)
            left.extend(dropped)
            body["claims"].append({
                "$ref": claim_ref,
                "$find": {"source_id": source_id, "species_id": {"$find": {"scientific_name": sp}},
                          "character_id": {"$find": {"key": char}}},
                "checked_at": None,
            })
            _value_records(claim_ref, new_values, character, 0, body)
            made.append({"key": key, "kind": "values added", "statements": own, "values": new_values,
                         "existing": e})
        elif e and own:
            for s in own:
                left.append((s.clause, f"{char}: the claim has values now; it isn't changed"))
        if e:
            have = e["values"] or new_values
            for s in others:
                for v in s.values:
                    verdicts = {_same(v, x) for x in have}
                    if "same" in verdicts:
                        agree += 1
                    else:
                        clashes.append((s, v, e, have, "rounding" in verdicts))
            for s in own + others:
                by_passage[s.clause["passage_id"]]["claims"].add(key)
            continue
        if key in made_elsewhere:
            for s in group:
                left.append((s.clause, f"{char}: made in batch {made_elsewhere[key]}"))
            continue
        n += 1
        claim_ref = f"c{n}"
        values, dropped = _merge(group)
        left.extend(dropped)
        written = list(dict.fromkeys(s.clause["text"] for s in group))
        quotes = list(dict.fromkeys(s.passage["text"] for s in group))
        rec = {
            "$ref": claim_ref, "source_id": source_id, "species_id": {"$find": {"scientific_name": sp}},
            "kind": "trait", "character_id": {"$find": {"key": char}},
            "value_as_written": "; ".join(written), "quote": "\n\n".join(quotes),
            "made_by": "code" if all(s.made_by == "code" for s in group) else "agent", "checked_at": None,
        }
        _locator(rec, group[0].passage)
        body["claims"].append(rec)
        _value_records(claim_ref, values, character, 0, body)
        made.append({"key": key, "kind": "new", "statements": group, "values": values, "made_by": rec["made_by"]})
        for s in group:
            by_passage[s.clause["passage_id"]]["claims"].add(key)

    for clause, why in left + held:
        by_passage[clause["passage_id"]]["left"].append({"clause_id": clause["clause_id"], "reason": why})

    with_claims = sorted({m["key"].split(":", 2)[1] for m in made})
    samples = meta.get("samples", {}).get(batch) or sorted(
        random.Random(f"{meta['name']}:{batch}").sample(with_claims, min(SAMPLE, len(with_claims)))
    )
    if check_sample:
        for rec in body["claims"]:
            species_id = (rec.get("$find") or rec)["species_id"]
            if species_id["$find"]["scientific_name"] in samples:
                rec["checked_at"] = check_sample

    body = {k: v for k, v in body.items() if v}
    digest = hashlib.sha256(json.dumps(body, sort_keys=True).encode()).hexdigest()[:8]
    import_id = f"extract-{meta['name']}-{batch}-{digest}"
    body = {"import_id": import_id} | body
    sheet = _review(meta["name"], batch, clauses, passages, made, held, left, clashes, agree, samples, body)
    result = {
        "import_id": import_id,
        "claims": sum(1 for m in made if m["kind"] == "new"),
        "claims given values": sum(1 for m in made if m["kind"] == "values added"),
        "values": len(body.get("claim_values", [])),
        "tags": len(body.get("value_tags", [])),
        "clashes": len(clashes),
        "held": len(held),
        "left": len(left),
        "samples": samples,
    }
    if write:
        write_json(run / f"claims-{batch}.json", body)
        (run / f"review-{batch}.md").write_text(sheet, encoding="utf-8")
        at = now()
        passage_ids = sorted({c["passage_id"] for c in clauses.values()})
        append_jsonl(run / LEDGER, [
            {"event": "claims", "at": at, "batch": batch, "import_id": import_id, "passage_id": pid,
             "clauses": sum(1 for c in clauses.values() if c["passage_id"] == pid),
             "claims": sorted(by_passage[pid]["claims"]), "left": by_passage[pid]["left"]}
            for pid in passage_ids
        ])
    return result, body, sheet


def _values_text(values):
    return ", ".join(describe(v) for v in values) or "(none)"


def _review(name, batch, clauses, passages, made, held, left, clashes, agree, samples, body):
    placed = sum(1 for c in clauses.values() if c["status"] == "placed")
    out = [f"# Review: {name}, batch {batch}", ""]
    out.append(f"Package `claims-{batch}.json`, import id `{body['import_id']}`. Dry-run it, read this, then "
               "apply it with the sample's claims checked.")
    out.append("")
    out.append("| | count |")
    out.append("|---|---:|")
    rows = [
        ("passages", len({c["passage_id"] for c in clauses.values()})),
        ("clauses", len(clauses)),
        ("clauses placed by code", placed),
        ("clauses for the agent", len(clauses) - placed),
        ("new claims", sum(1 for m in made if m["kind"] == "new")),
        ("new claims made by code", sum(1 for m in made if m.get("made_by") == "code")),
        ("new claims made by the agent", sum(1 for m in made if m.get("made_by") == "agent")),
        ("existing claims given values (unchecked)", sum(1 for m in made if m["kind"] == "values added")),
        ("values", len(body.get("claim_values", []))),
        ("value tags", len(body.get("value_tags", []))),
        ("values agreeing with an existing claim", agree),
        ("clashes with existing claims", len(clashes)),
        ("held for the vocabulary", len(held)),
        ("left unextracted", len(left)),
    ]
    out.extend(f"| {k} | {v} |" for k, v in rows)
    out.append("")
    out.append(f"## The sample: {', '.join(samples)}")
    out.append("")
    out.append("Every claim of these species, beside the passage it comes from.")
    for sp in samples:
        out.append("")
        out.append(f"### {sp}")
        sp_passages = sorted({c["passage_id"] for c in clauses.values() if c["species"] == sp})
        for pid in sp_passages:
            p = passages[pid]
            out.append("")
            out.append(f"**{p['source']}, {p['field']}** (`{pid}`)")
            out.append("")
            out.extend("> " + line for line in p["text"].splitlines())
            out.append("")
            rows = []
            for m in made:
                for s in m["statements"]:
                    if s.clause["passage_id"] == pid:
                        how = "values added to its claim" if m["kind"] == "values added" else s.made_by
                        rows.append(f"| {s.character} | {_values_text(s.values)} | {how} | {s.clause['text']} |")
            if rows:
                out.append("| character | values | made by | clause |")
                out.append("|---|---|---|---|")
                out.extend(rows)
            for clause, why in left + held:
                if clause["passage_id"] == pid:
                    out.append(f"- not extracted: \"{clause['text']}\": {why}")
    out.append("")
    out.append(f"## Left unextracted ({len(left)}), and held for the vocabulary ({len(held)})")
    out.append("")
    out.append("| species | source | clause | why |")
    out.append("|---|---|---|---|")
    for clause, why in sorted(left + held, key=lambda cw: (cw[0]["species"], cw[0]["clause_id"])):
        source = passages[clause["passage_id"]]["source"]
        out.append(f"| {clause['species']} | {source} | {clause['text']} | {why} |")
    out.append("")
    out.append(f"## Clashes with existing claims ({len(clashes)})")
    out.append("")
    out.append("The existing claim wins and isn't changed; these extracted values differ from it. Equal measures "
               "in other units count as agreeing; \"rounding?\" marks a measure within 6% of the claim's, as a "
               "conversion rounded would be.")
    out.append("")
    out.append("| species | source | character | existing claim | extracted | clause |")
    out.append("|---|---|---|---|---|---|")
    for s, v, e, have, rounding in clashes:
        existing = _values_text(have) if have else f"no values: \"{e['value_as_written']}\""
        mark = " (rounding?)" if rounding else ""
        out.append(f"| {s.clause['species']} | {s.passage['source']} | {s.character} | {existing} | "
                   f"{describe(v)}{mark} | {s.clause['text']} |")
    out.append("")
    return "\n".join(out)
