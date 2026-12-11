#!/usr/bin/env python3
"""The source extraction tool's commands (tools/extract/README.md).

    python3 tools/extract/extract.py init RUN --species nigra,alba --batch pilot
    python3 tools/extract/extract.py ingest RUN site --db DB --source 2 [--overlay BODY]
    python3 tools/extract/extract.py ingest RUN claims --db DB
    python3 tools/extract/extract.py ingest RUN text --db DB --file book.txt
    python3 tools/extract/extract.py read RUN --db DB
    python3 tools/extract/extract.py split RUN
    python3 tools/extract/extract.py characters RUN
    python3 tools/extract/extract.py todo RUN [--source 2] [--adapter site] [--species nigra]
    python3 tools/extract/extract.py validate RUN [--complete]
    python3 tools/extract/extract.py vocabulary RUN
    python3 tools/extract/extract.py claims RUN --batch pilot
    python3 tools/extract/extract.py status RUN

RUN is the run's folder, outside git (compendium-notes/extractions/<run>).
Python 3.12, standard library only; no network.
"""
import argparse
import json
import re
import sys
from collections import Counter
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from oakextract import config, db, files, package, proposal, split  # noqa: E402
from oakextract.adapters import ADAPTERS  # noqa: E402
from oakextract.files import UsageError  # noqa: E402
from oakextract.mappings import check, promote  # noqa: E402
from oakextract.vocab import Vocabulary  # noqa: E402


def cmd_init(args):
    run = Path(args.run)
    run.mkdir(parents=True, exist_ok=True)
    path = run / "run.json"
    if path.exists() and not args.force:
        raise UsageError(f"{path} exists; pass --force to replace it")
    species = [s.strip() for s in args.species.split(",") if s.strip()]
    meta = {"name": args.name or run.name, "species": species, "batches": {}, "created": files.now()}
    for b in args.batch or []:
        name, _, members = b.partition(":")
        meta["batches"][name] = [s.strip() for s in members.split(",") if s.strip()] if members else species
    files.write_json(path, meta)
    print(f"wrote {path}: {len(species)} species, batches {', '.join(meta['batches']) or 'none'}")


def cmd_ingest(args):
    run = Path(args.run)
    meta = files.load_run(run)
    adapter = ADAPTERS[args.adapter]
    passages, event = adapter.ingest(args, meta)
    path = run / files.PASSAGES
    kept = [p for p in files.read_jsonl(path) if p["passage_id"] not in {q["passage_id"] for q in passages}]
    files.write_jsonl(path, kept + passages)
    files.append_jsonl(run / files.LEDGER, [{"event": "ingest", "at": files.now(), "adapter": args.adapter} | event])
    by_species = Counter(p["species"] for p in passages)
    missing = sorted(set(meta["species"]) - set(by_species))
    print(f"{len(passages)} passages from {args.adapter}; {len(kept) + len(passages)} in {path}")
    if missing:
        print(f"no passages for: {', '.join(missing)}")


def cmd_read(args):
    run = Path(args.run)
    meta = files.load_run(run)
    con = db.connect(args.db)
    vocabulary = db.read_vocabulary(con)
    known = db.read_species(con)
    unknown = [s for s in meta["species"] if s not in known]
    if unknown:
        raise UsageError(f"species not in the database: {', '.join(unknown)}")
    claims = db.read_claims(con, meta["species"])
    files.write_json(run / files.VOCABULARY, vocabulary)
    files.write_json(run / files.EXISTING, claims)
    files.append_jsonl(run / files.LEDGER, [{"event": "read", "at": files.now(), "db": args.db,
                                             "claims": len(claims)} | {k: len(v) for k, v in vocabulary.items()}])
    print(f"vocabulary: {', '.join(f'{len(v)} {k}' for k, v in vocabulary.items())}")
    print(f"existing trait claims on the run's species: {len(claims)}, "
          f"{sum(1 for c in claims if not c['values'])} with no values")


def cmd_split(args):
    run = Path(args.run)
    vocab = Vocabulary(files.read_json(files.need(run, files.VOCABULARY, "read")))
    passages = files.read_jsonl(files.need(run, files.PASSAGES, "ingest"))
    configs, out = {}, []
    for p in passages:
        cfg = configs.setdefault(p["config"], config.load(p["config"]))
        out.extend(split.clauses_for(p, vocab, cfg))
    files.write_jsonl(run / files.CLAUSES, out)
    placed = sum(1 for c in out if c["status"] == "placed")
    print(f"{len(passages)} passages, {len(out)} clauses: {placed} placed by code, {len(out) - placed} open")
    report = check(run)
    if report.superseded:
        print(f"{len(report.superseded)} mapped clause(s) are now placed by code; their mappings are ignored")
    if report.errors:
        print(f"{len(report.errors)} mapping error(s) after the split: run `extract.py validate`")


def cmd_characters(args):
    """The vocabulary, for the agent: characters by part with their terms."""
    run = Path(args.run)
    vocab = Vocabulary(files.read_json(files.need(run, files.VOCABULARY, "read")))
    by_part = {}
    for c in vocab.characters.values():
        by_part.setdefault(c["part"], []).append(c)
    for part in sorted(by_part, key=lambda k: _part_order(vocab, k)):
        print(f"\n{part}")
        name = vocab.parts[part]["name"]
        for c in sorted(by_part[part], key=lambda c: (_character_order(c["label"], name), c["key"])):
            kind = c["property_kind"]
            if kind in ("categorical", "presence"):
                terms = ", ".join(sorted(vocab.terms.get(c["property"], {})))
                print(f"  {c['key']}  ({c['property']}: {terms})")
            else:
                unit = f", {c['unit']}" if c.get("unit") else ""
                print(f"  {c['key']}  ({c['property']}: {kind}{unit})")
    if vocab.snapshot["term_mappings"]:
        print("\nterm mappings (wording -> term):")
        for m in vocab.snapshot["term_mappings"]:
            print(f"  {m['property']}: {m['wording']} -> {m['term']}")


def _lineage(vocab, key):
    chain = [key] + vocab.ancestors(key)
    return list(reversed(chain))


# The app's order (Oaks.Vocabulary.tree/0): root parts by position, the
# parts under them by name, depth first.
def _part_order(vocab, key):
    root, *rest = _lineage(vocab, key)
    return (vocab.parts[root]["position"], [vocab.parts[k]["name"].lower() for k in rest])


# A part's characters by label, the part's name and the colons and spaces
# after it dropped from the front, as the app sorts them
# (Oaks.Vocabulary.character_sort_key/2).
def _character_order(label, part_name):
    return re.sub("^" + re.escape(part_name.lower()) + r"(?:[:\s]+|$)", "", label.lower())


def cmd_todo(args):
    """The open clauses with no mapping yet, by passage, for the agent."""
    run = Path(args.run)
    clauses = files.read_jsonl(files.need(run, files.CLAUSES, "split"))
    passages = {p["passage_id"]: p for p in files.read_jsonl(files.need(run, files.PASSAGES, "ingest"))}
    report = check(run)
    seen_ids = {rec.get("clause_id") for _w, rec in files.read_mappings(run) if isinstance(rec, dict)}
    todo = [c for c in clauses if c["status"] == "open" and c["clause_id"] not in seen_ids]
    if args.source is not None:
        todo = [c for c in todo if c["source_id"] == args.source]
    if args.adapter:
        todo = [c for c in todo if passages[c["passage_id"]]["adapter"] == args.adapter]
    if args.species:
        todo = [c for c in todo if c["species"] in args.species.split(",")]
    if args.limit:
        todo = todo[: args.limit]
    current = None
    for c in todo:
        if c["passage_id"] != current:
            current = c["passage_id"]
            p = passages[current]
            print(f"\n=== {current}  ({p['source']}, {p['species']}, {p['field']}; part {c['part']})")
            if p.get("claim"):
                print(f"    the words of claim {p['claim']['id']} on {p['claim']['character']}")
            print("    " + p["text"].replace("\n", "\n    "))
        hint = c.get("hints", {})
        extra = []
        if hint.get("subject"):
            extra.append(f"subject {hint['subject']}")
        for m in hint.get("matched", []):
            extra.append(f"{m['wording']!r} -> {m['character']} {m.get('term') or json.dumps(m.get('measure'))}")
        if c.get("heading"):
            extra.append(f"under {c['heading']!r}")
        print(f"  {c['clause_id']}  {json.dumps(c['text'], ensure_ascii=False)}")
        if extra:
            print(f"      hints: {'; '.join(extra)}")
    print(f"\n{len(todo)} open clause(s) to map here; in the whole run, {len(report.valid)} mapped and valid "
          f"and {len(report.errors)} mapping error(s)")


def cmd_validate(args):
    report = check(args.run, complete=args.complete)
    for e in report.errors:
        print(f"error: {e}")
    for w in report.warnings:
        print(f"warning: {w}")
    print(f"{len(report.valid)} valid mapping(s), {len(report.errors)} error(s), {len(report.unmapped)} open "
          f"clause(s) not mapped, {len(set(report.new_terms))} new term(s) proposed, "
          f"{len(report.superseded)} superseded by code")
    return 0 if report.ok else 1


def cmd_promote(args):
    counts = promote(args.run)
    print(f"{counts['characters']} proposal(s) now character items, {counts['no_values']} left with no "
          f"values, {counts['properties']} property and {counts['parts']} part description(s) dropped")


def cmd_vocabulary(args):
    meta = files.load_run(args.run)
    counts = proposal.build(args.run, meta["name"])
    print(json.dumps(counts, indent=1))
    print(f"wrote {Path(args.run) / files.PROPOSAL} and {Path(args.run) / files.VOCABULARY_BODY}")


def cmd_claims(args):
    checked = files.now() if args.check_sample else None
    result, _body, _sheet = package.build(args.run, args.batch, check_sample=checked)
    print(json.dumps(result, indent=1))
    print(f"wrote claims-{args.batch}.json and review-{args.batch}.md; ledger updated")


def cmd_status(args):
    run = Path(args.run)
    meta = files.load_run(run)
    print(f"run {meta['name']}: {len(meta['species'])} species, batches {', '.join(meta.get('batches', {}))}")
    for name in sorted(p.name for p in run.iterdir() if p.is_file()):
        print(f"  {name}")
    if (run / files.CLAUSES).exists():
        clauses = files.read_jsonl(run / files.CLAUSES)
        report = check(run)
        placed = sum(1 for c in clauses if c["status"] == "placed")
        print(f"clauses {len(clauses)}: placed by code {placed}, mapped {len(report.valid)}, "
              f"not mapped {len(report.unmapped)}, mapping errors {len(report.errors)}")


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="command", required=True)

    p = sub.add_parser("init", help="start a run: its species and batches")
    p.add_argument("run")
    p.add_argument("--species", required=True, help="scientific names, comma-separated, as in the species table")
    p.add_argument("--batch", action="append", help="NAME (all the run's species) or NAME:sp1,sp2; repeatable")
    p.add_argument("--name", help="the run's name (default: the folder's)")
    p.add_argument("--force", action="store_true")
    p.set_defaults(func=cmd_init)

    p = sub.add_parser("ingest", help="step 1: an adapter writes passages")
    p.add_argument("run")
    adapters = p.add_subparsers(dest="adapter", required=True)
    for name, module in ADAPTERS.items():
        a = adapters.add_parser(name, help=module.HELP)
        module.add_arguments(a)
    p.set_defaults(func=cmd_ingest)

    p = sub.add_parser("read", help="step 2: the vocabulary and existing claims from the production copy")
    p.add_argument("run")
    p.add_argument("--db", required=True)
    p.set_defaults(func=cmd_read)

    p = sub.add_parser("split", help="step 3: clauses, and what code places")
    p.add_argument("run")
    p.set_defaults(func=cmd_split)

    p = sub.add_parser("characters", help="print the vocabulary for the agent")
    p.add_argument("run")
    p.set_defaults(func=cmd_characters)

    p = sub.add_parser("todo", help="step 4: print the open clauses with no mapping yet")
    p.add_argument("run")
    p.add_argument("--source", type=int)
    p.add_argument("--adapter", choices=sorted(ADAPTERS))
    p.add_argument("--species", help="comma-separated")
    p.add_argument("--limit", type=int)
    p.set_defaults(func=cmd_todo)

    p = sub.add_parser("validate", help="step 4: check the agent's mappings")
    p.add_argument("run")
    p.add_argument("--complete", action="store_true", help="also fail when an open clause has no mapping")
    p.set_defaults(func=cmd_validate)

    p = sub.add_parser("promote", help="step 5: after a vocabulary load, rewrite the proposals it now has")
    p.add_argument("run")
    p.set_defaults(func=cmd_promote)

    p = sub.add_parser("vocabulary", help="step 5: the vocabulary proposal and its draft import body")
    p.add_argument("run")
    p.set_defaults(func=cmd_vocabulary)

    p = sub.add_parser("claims", help="step 6: a batch's claims package, review sheet and ledger lines")
    p.add_argument("run")
    p.add_argument("--batch", required=True)
    p.add_argument("--check-sample", action="store_true",
                   help="mark the sample species' claims checked (once Jeff has read the review sheet)")
    p.set_defaults(func=cmd_claims)

    p = sub.add_parser("status", help="what the run has so far")
    p.add_argument("run")
    p.set_defaults(func=cmd_status)

    args = ap.parse_args(argv)
    try:
        return args.func(args) or 0
    except UsageError as e:
        print(f"extract.py: {e}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
