"""Adapter (c): plain text with a simple per-species header format, for a
book or a PDF Jeff pastes or exports. The format (README, "Plain text"):

    ---
    source: 4
    config: sibley
    url: https://example.org/book
    ---
    # alba
    ## leaves | p. 101
    - 5 1/4"
    - base narrowly wedge-shaped
    ## bark | p. 102
    Light gray, flaking in thin plates.
    # Quercus rubra
    ## leaves
    ...

The front matter's `source` (an id or a name) is required; `config` and
`url` are optional. `# <name>` starts a species, as in the species table
(a leading "Quercus " or "Q. " is dropped). `## <field>` starts a passage,
optionally followed by ` | <locator>`: a page ("p. 101") or a URL. Text under
a species before its first `##` is the field "general". Lines starting with
`%` are comments. Blank lines inside a passage are kept.
"""
import re

from .. import config, db
from ..files import UsageError

NAME = "text"
HELP = "plain text in the per-species header format (a book or PDF)"


def add_arguments(p):
    p.add_argument("--db", required=True, help="the production copy (for the source and species names)")
    p.add_argument("--file", required=True, help="the text file")
    p.add_argument("--config", help="the source config's slug (overrides the file's)")


def parse(text):
    """(front matter dict, [(species, field, locator, text)])."""
    lines = text.splitlines()
    meta = {}
    i = 0
    if lines and lines[0].strip() == "---":
        i = 1
        while i < len(lines) and lines[i].strip() != "---":
            if ":" in lines[i]:
                k, v = lines[i].split(":", 1)
                meta[k.strip().lower()] = v.strip()
            i += 1
        if i == len(lines):
            raise UsageError("the front matter has no closing ---")
        i += 1
    out, species, field, locator, buf = [], None, None, None, []

    def flush():
        body = "\n".join(buf).strip("\n")
        if species and body.strip():
            out.append((species, field or "general", locator, body))

    for n, line in enumerate(lines[i:], i + 1):
        if line.startswith("%"):
            continue
        if re.match(r"^#\s+\S", line) and not line.startswith("##"):
            flush()
            name = re.sub(r"^(?:Quercus|Q\.)\s+", "", line[1:].strip())
            species, field, locator, buf = name, None, None, []
        elif line.startswith("## "):
            if not species:
                raise UsageError(f"line {n}: a ## field comes before any # species")
            flush()
            head, _, loc = line[3:].partition("|")
            field, locator, buf = head.strip().lower().replace(" ", "_"), loc.strip() or None, []
        else:
            if species is None and line.strip():
                raise UsageError(f"line {n}: text before any # species")
            buf.append(line)
    flush()
    return meta, out


def ingest(args, run):
    with open(args.file, encoding="utf-8") as f:
        meta, sections = parse(f.read())
    con = db.connect(args.db)
    sources = db.read_sources(con)
    raw = meta.get("source")
    if not raw:
        raise UsageError("the front matter needs `source:` (an id or a name)")
    if raw.isdigit():
        source_id = int(raw)
    else:
        ids = [i for i, n in sources.items() if n == raw]
        source_id = ids[0] if ids else None
    if source_id not in sources:
        raise UsageError(f"no source {raw!r} in the database")
    slug = args.config or meta.get("config") or config.for_source(sources[source_id])
    config.load(slug)
    known = db.read_species(con)
    unknown = sorted({s for s, *_ in sections if s not in known})
    if unknown:
        raise UsageError(f"species not in the species table: {', '.join(unknown)}")
    wanted = set(run["species"])
    passages, skipped, seen = [], set(), {}
    for species, field, locator, text in sections:
        if species not in wanted:
            skipped.add(species)
            continue
        n = seen[(species, field)] = seen.get((species, field), 0) + 1
        loc = {"field": field, "file": args.file}
        if locator:
            loc["url" if locator.startswith("http") else "page"] = locator
        elif meta.get("url"):
            loc["url"] = meta["url"]
        passages.append(
            {"passage_id": f"text:{source_id}:{species}:{field}:{n}", "adapter": NAME, "source_id": source_id,
             "source": sources[source_id], "config": slug, "species": species, "field": field,
             "text": text, "locator": loc}
        )
    return passages, {"source_id": source_id, "file": args.file, "passages": len(passages),
                      "species_not_in_run": sorted(skipped)}
