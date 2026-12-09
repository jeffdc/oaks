"""Per-source settings (tools/extract/sources/*.json).

default.json holds what every source shares: which part each field is
about, the leading words that name a part or character (subjects), the
qualifier words that become tags, and the words after a measure that say
what it measures. A source's file names its slug and the sources it is for,
and overrides or extends those: its separators, its default unit, its unit
marks. `fields`, `measure_words`, `measure_default`, `measure_leads`,
`subjects` and `trailing_subjects` merge over the default's (the subjects by
field part); every other key replaces it.
"""
import json

from .files import TOOL, UsageError

SOURCES = TOOL / "sources"
MERGED = ("fields", "measure_words", "measure_default", "measure_leads")


def _read(path):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def slugs():
    return sorted(p.stem for p in SOURCES.glob("*.json"))


def load(slug):
    path = SOURCES / f"{slug}.json"
    if not path.exists():
        raise UsageError(f"no source config {path}; the configs are {', '.join(slugs())}")
    base = _read(SOURCES / "default.json")
    if slug == "default":
        return base
    own = _read(path)
    merged = dict(base)
    for key, value in own.items():
        if key in MERGED:
            merged[key] = base.get(key, {}) | value
        elif key in ("subjects", "trailing_subjects"):
            subjects = {part: dict(words) for part, words in base.get(key, {}).items()}
            for part, words in value.items():
                subjects.setdefault(part, {}).update(words)
            merged[key] = subjects
        else:
            merged[key] = value
    return merged


def for_source(source_name):
    """The slug of the config naming this source, else "default"."""
    for slug in slugs():
        if slug == "default":
            continue
        if source_name in _read(SOURCES / f"{slug}.json").get("source_names", []):
            return slug
    return "default"
