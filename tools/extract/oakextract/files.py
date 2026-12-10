"""Reading and writing a run's files.

A run is a folder outside git (compendium-notes/extractions/<run>/) holding
run.json and the files each step writes. See the README's "Files" section.
"""
import datetime
import glob
import hashlib
import json
import os
from pathlib import Path

TOOL = Path(__file__).resolve().parent.parent

PASSAGES = "passages.jsonl"
VOCABULARY = "vocabulary-snapshot.json"
EXISTING = "existing-claims.json"
CLAUSES = "clauses.jsonl"
MAPPINGS = "mappings.jsonl"
LEDGER = "ledger.jsonl"
PROPOSAL = "vocabulary-proposal.md"
VOCABULARY_BODY = "vocabulary.json"


class UsageError(Exception):
    """A problem the person running the tool must fix; printed without a traceback."""


def read_json(path):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def write_json(path, data):
    """Writes JSON once, as the bytes the import is sent (docs/import.md)."""
    tmp = f"{path}.tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=1)
        f.write("\n")
    os.replace(tmp, path)


def read_jsonl(path):
    """The records of a JSON Lines file; a missing file has none."""
    if not os.path.exists(path):
        return []
    records = []
    with open(path, encoding="utf-8") as f:
        for n, line in enumerate(f, 1):
            line = line.strip()
            if not line:
                continue
            try:
                records.append(json.loads(line))
            except json.JSONDecodeError as e:
                raise UsageError(f"{path}, line {n}: not JSON ({e.msg})") from e
    return records


def write_jsonl(path, records):
    tmp = f"{path}.tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        for r in records:
            f.write(json.dumps(r, ensure_ascii=False) + "\n")
    os.replace(tmp, path)


def append_jsonl(path, records):
    with open(path, "a", encoding="utf-8") as f:
        for r in records:
            f.write(json.dumps(r, ensure_ascii=False) + "\n")


def mapping_files(run):
    """mappings.jsonl and its parts (mappings-<part>.jsonl), in name order."""
    run = Path(run)
    files = [run / MAPPINGS] if (run / MAPPINGS).exists() else []
    return files + [Path(p) for p in sorted(glob.glob(str(run / "mappings-*.jsonl")))]


def read_mappings(run):
    """Every mapping record, each with the file and line it came from."""
    out = []
    for path in mapping_files(run):
        for n, rec in enumerate(read_jsonl(path), 1):
            out.append((f"{path.name}:{n}", rec))
    return out


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def now():
    return datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def load_run(run):
    path = Path(run) / "run.json"
    if not path.exists():
        raise UsageError(f"{path} doesn't exist: start the run with `extract.py init`")
    return read_json(path)


def need(run, name, step):
    path = Path(run) / name
    if not path.exists():
        raise UsageError(f"{path} doesn't exist: run `extract.py {step}` first")
    return path
