"""Checking the agent's output (mappings.jsonl and mappings-*.jsonl).

Each line is checked against schemas/mapping.schema.json, then against the
run: its clause exists and is open, its text is the clause's, and each item
fits the vocabulary as the import will check it (a term of the character's
property, a measure with a unit on a measure character, whole numbers and no
unit on a count). A term the vocabulary lacks isn't an error: it is proposed
in step 5.
"""
import shutil
from pathlib import Path

from . import config
from .files import (CLAUSES, PASSAGES, TOOL, VOCABULARY, mapping_files, need, read_json, read_jsonl,
                    read_mappings, write_jsonl)
from .jsonschema import validate as validate_schema
from .vocab import Vocabulary, norm, tag

SCHEMA = TOOL / "schemas" / "mapping.schema.json"


class Report:
    def __init__(self):
        self.errors, self.warnings, self.new_terms = [], [], []
        self.valid = {}  # clause_id -> mapping record
        self.unmapped, self.superseded = [], []

    @property
    def ok(self):
        return not self.errors


def _check_values(where, values, character, vocab, default_unit, report):
    kinds = []
    for i, value in enumerate(values):
        tags = value.get("tags", [])
        for t in tags:
            if tag(t) != t:
                report.errors.append(f"{where}.values[{i}]: tag {t!r} should be written {tag(t)!r}")
        if len(set(tags)) != len(tags):
            report.errors.append(f"{where}.values[{i}]: a tag is repeated")
        _, problem, new = vocab.check_value(value, character, default_unit)
        if problem:
            report.errors.append(f"{where}.values[{i}]: {problem}")
        if new:
            report.new_terms.append((character["property"], value["term"]))
        kinds.append("term" if "term" in value else "measure")
    if kinds.count("measure") > 1 or ("measure" in kinds and "term" in kinds):
        report.errors.append(f"{where}: a claim holds several terms, or one measure: split it")
    names = [v["term"] for v in values if "term" in v]
    if len(set(names)) != len(names):
        report.errors.append(f"{where}: a term is repeated")


def _proposal_character(proposal, vocab):
    """The proposed character as the vocabulary will have it, or (None, why)."""
    ch = proposal["character"]
    prop = proposal.get("property")
    if prop:
        if prop["name"] != ch["property"]:
            return None, "the proposal's property and its character's property differ"
        kind, unit = prop["kind"], prop.get("unit")
    elif ch["property"] in vocab.properties:
        p = vocab.properties[ch["property"]]
        kind, unit = p["kind"], p.get("unit")
    else:
        return None, f"no property {ch['property']!r}: describe it in the proposal's `property`"
    return {"key": ch["key"], "property": ch["property"], "property_kind": kind,
            "unit": ch.get("unit") or unit}, None


def _check_no_character(where, item, vocab, default_unit, report):
    proposal = item.get("proposal")
    if not proposal:
        return
    ch = proposal["character"]
    if vocab.character(ch["key"]):
        report.errors.append(f"{where}: {ch['key']} exists: make this a `character` item")
        return
    prop = proposal.get("property")
    if prop and prop["name"] in vocab.properties:
        report.errors.append(f"{where}: property {prop['name']!r} exists: leave `property` out")
    part = proposal.get("part")
    if part:
        if part["key"] in vocab.parts:
            report.errors.append(f"{where}: part {part['key']} exists: leave `part` out")
        if part["key"] != ch["part"]:
            report.errors.append(f"{where}: the proposal's part and its character's part differ")
        parent = part.get("parent")
        if parent and parent not in vocab.parts:
            report.errors.append(f"{where}: no parent part {parent}")
    elif ch["part"] not in vocab.parts:
        report.errors.append(f"{where}: no part {ch['part']}: describe it in the proposal's `part`")
    if not ch["key"].startswith(ch["part"] + "."):
        report.errors.append(f"{where}: a character's key starts with its part's key ({ch['part']}.)")
    character, why = _proposal_character(proposal, vocab)
    if why:
        report.errors.append(f"{where}: {why}")
        return
    if proposal["values"]:
        before = len(report.new_terms)
        _check_values(f"{where}.proposal", proposal["values"], character, vocab, default_unit, report)
        # A new property's terms are all new; they're proposed with the theme.
        if prop:
            del report.new_terms[before:]


def check(run, complete=False):
    """Checks every mapping in the run. Returns a Report."""
    run = Path(run)
    report = Report()
    schema = read_json(SCHEMA)
    vocab = Vocabulary(read_json(need(run, VOCABULARY, "read")))
    clauses = {c["clause_id"]: c for c in read_jsonl(need(run, CLAUSES, "split"))}
    passages = {p["passage_id"]: p for p in read_jsonl(need(run, PASSAGES, "ingest"))}
    configs = {}
    seen = {}
    for where, rec in read_mappings(run):
        problems = validate_schema(rec, schema)
        if problems:
            report.errors.extend(f"{where}: {p}" for p in problems)
            continue
        cid = rec["clause_id"]
        clause = clauses.get(cid)
        if clause is None:
            report.errors.append(f"{where}: no clause {cid} in {CLAUSES}")
            continue
        if cid in seen:
            report.errors.append(f"{where}: {cid} is already mapped at {seen[cid]}")
            continue
        seen[cid] = where
        if rec["text"] != clause["text"]:
            report.errors.append(f"{where}: the text isn't clause {cid}'s ({clause['text']!r}); map it again")
            continue
        if clause["status"] == "placed":
            report.superseded.append(cid)
            continue
        slug = passages[clause["passage_id"]]["config"]
        cfg = configs.setdefault(slug, config.load(slug))
        errors_before = len(report.errors)
        characters = []
        for i, item in enumerate(rec["items"]):
            at = f"{where} items[{i}]"
            if item["kind"] == "character":
                character = vocab.character(item["character"])
                if not character:
                    report.errors.append(
                        f"{at}: no character {item['character']}: use a no_character item with a proposal"
                    )
                    continue
                characters.append(item["character"])
                _check_values(at, item["values"], character, vocab, cfg.get("default_unit"), report)
            elif item["kind"] == "no_character":
                if norm(item["theme"]) != item["theme"].replace("-", " "):
                    report.warnings.append(f"{at}: theme {item['theme']!r} isn't plain lowercase words")
                _check_no_character(at, item, vocab, cfg.get("default_unit"), report)
        if len(set(characters)) != len(characters):
            report.errors.append(f"{where}: a character appears in two items: put its values in one")
        if len(report.errors) == errors_before:
            report.valid[cid] = rec
    for cid, clause in clauses.items():
        if clause["status"] == "open" and cid not in seen:
            report.unmapped.append(cid)
    if complete and report.unmapped:
        report.errors.append(f"{len(report.unmapped)} open clause(s) have no mapping, first {report.unmapped[0]}")
    return report


def promote(run):
    """After a vocabulary load: rewrites each proposal the vocabulary now has.

    A `no_character` item whose proposed character exists becomes a
    `character` item with the proposal's values (or stays a `no_character`
    item without its proposal, when the proposal had no values); a proposal
    whose property or part exists loses its `property` or `part`. Each mapping
    file it changes is first copied to `<name>.pre-promote`. Returns
    {"characters": n, "no_values": n, "properties": n, "parts": n}.
    """
    run = Path(run)
    vocab = Vocabulary(read_json(need(run, VOCABULARY, "read")))
    counts = {"characters": 0, "no_values": 0, "properties": 0, "parts": 0}
    for path in mapping_files(run):
        records = read_jsonl(path)
        changed = False
        for rec in records:
            items = []
            for item in rec.get("items", []):
                new = _promote_item(item, vocab, counts)
                changed = changed or new is not item
                items.append(new)
            rec["items"] = items
        if changed:
            shutil.copyfile(path, path.with_name(path.name + ".pre-promote"))
            write_jsonl(path, records)
    return counts


def _promote_item(item, vocab, counts):
    proposal = item.get("proposal")
    if item.get("kind") != "no_character" or not proposal:
        return item
    if vocab.character(proposal["character"]["key"]):
        if proposal["values"]:
            counts["characters"] += 1
            return {"kind": "character", "character": proposal["character"]["key"],
                    "values": proposal["values"]}
        counts["no_values"] += 1
        return {k: v for k, v in item.items() if k != "proposal"}
    proposal = dict(proposal)
    if proposal.get("property") and proposal["property"]["name"] in vocab.properties:
        counts["properties"] += 1
        del proposal["property"]
    if proposal.get("part") and proposal["part"]["key"] in vocab.parts:
        counts["parts"] += 1
        del proposal["part"]
    return item if proposal == item["proposal"] else {**item, "proposal": proposal}
