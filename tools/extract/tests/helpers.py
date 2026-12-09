"""Small invented inputs for the tests: never real source text."""
import json
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from oakextract import config, files  # noqa: E402
from oakextract.split import clauses_for  # noqa: E402
from oakextract.vocab import Vocabulary  # noqa: E402


def snapshot():
    parts = [
        ("plant", None), ("leaf", None), ("leaf.lower-surface", "leaf"), ("leaf.petiole", "leaf"),
        ("twig", None), ("acorn", None), ("acorn.cup", "acorn"), ("acorn.nut", "acorn"),
    ]
    props = [
        ("vestiture", "categorical", None), ("color", "categorical", None), ("shape", "categorical", None),
        ("nut shape", "categorical", None), ("base", "categorical", None), ("apex", "categorical", None),
        ("texture", "categorical", None), ("maturation", "categorical", None),
        ("length", "measure", "cm"), ("width", "measure", "cm"), ("diameter", "measure", "mm"),
        ("height", "measure", "m"), ("fraction", "measure", "fraction"), ("count per side", "count", None),
        ("presence", "presence", None),
    ]
    chars = [
        ("plant.height", "plant", "height", None),
        ("leaf.length", "leaf", "length", None), ("leaf.width", "leaf", "width", None),
        ("leaf.shape", "leaf", "shape", None), ("leaf.base", "leaf", "base", None),
        ("leaf.apex", "leaf", "apex", None), ("leaf.texture", "leaf", "texture", None),
        ("leaf.teeth-per-side", "leaf", "count per side", None),
        ("leaf.lower-surface.vestiture", "leaf.lower-surface", "vestiture", None),
        ("leaf.lower-surface.color", "leaf.lower-surface", "color", None),
        ("leaf.petiole.length", "leaf.petiole", "length", "mm"),
        ("leaf.petiole.vestiture", "leaf.petiole", "vestiture", None),
        ("twig.color", "twig", "color", None), ("twig.vestiture", "twig", "vestiture", None),
        ("twig.diameter", "twig", "diameter", None), ("twig.lenticels", "twig", "presence", None),
        ("acorn.maturation", "acorn", "maturation", None),
        ("acorn.cup.coverage", "acorn.cup", "fraction", None),
        ("acorn.nut.length", "acorn.nut", "length", None), ("acorn.nut.width", "acorn.nut", "width", None),
        ("acorn.nut.shape", "acorn.nut", "nut shape", None),
    ]
    terms = {
        "vestiture": ["glabrous", "pubescent", "tomentose"],
        "color": ["brown", "gray", "red", "reddish brown"],
        "shape": ["elliptic", "oblong", "obovate"],
        "nut shape": ["ovoid", "globose"],
        "base": ["cuneate", "rounded"],
        "apex": ["acute", "rounded"],
        "texture": ["thick", "thin", "leathery"],
        "maturation": ["1 year", "2 years"],
        "presence": ["present", "absent"],
    }
    return {
        "parts": [{"key": k, "name": k.split(".")[-1], "parent": p, "position": 0} for k, p in parts],
        "properties": [{"name": n, "kind": k, "unit": u, "definition": None, "advanced": False} for n, k, u in props],
        "characters": [
            {"key": k, "label": k, "part": p, "property": pr, "position": i, "unit": u}
            for i, (k, p, pr, u) in enumerate(chars)
        ],
        "terms": [
            {"property": p, "name": t, "definition": None, "broader": None, "position": i}
            for p, ts in terms.items() for i, t in enumerate(ts)
        ],
        "term_mappings": [{"property": "vestiture", "wording": "hairless", "term": "glabrous"}],
    }


def vocab():
    return Vocabulary(snapshot())


def cfg(slug="default"):
    return config.load(slug)


def passage(text, field="leaves", species="alba", source_id=9, slug="default", claim=None, pid=None):
    p = {
        "passage_id": pid or f"site:{source_id}:{species}:{field}", "adapter": "claims" if claim else "site",
        "source_id": source_id, "source": "Invented Flora", "config": slug, "species": species,
        "field": field, "text": text, "locator": {"field": field},
    }
    if claim:
        p["claim"] = claim
        p["adapter"] = "claims"
    return p


class Run:
    """A run folder in a temporary directory."""

    def __init__(self, passages, existing=(), species=("alba", "rubra"), vocabulary=None):
        self._tmp = tempfile.TemporaryDirectory()
        self.path = Path(self._tmp.name)
        self.vocab = Vocabulary(vocabulary or snapshot())
        files.write_json(self.path / "run.json", {"name": "t", "species": list(species),
                                                  "batches": {"b1": list(species)}})
        files.write_json(self.path / files.VOCABULARY, vocabulary or snapshot())
        files.write_json(self.path / files.EXISTING, list(existing))
        files.write_jsonl(self.path / files.PASSAGES, passages)
        clauses = []
        for p in passages:
            clauses.extend(clauses_for(p, self.vocab, config.load(p["config"])))
        files.write_jsonl(self.path / files.CLAUSES, clauses)
        self.clauses = {c["clause_id"]: c for c in clauses}

    def map(self, *records, name=files.MAPPINGS):
        with open(self.path / name, "a", encoding="utf-8") as f:
            for r in records:
                f.write(json.dumps(r) + "\n")

    def close(self):
        self._tmp.cleanup()


def mapping(clause, *items):
    return {"clause_id": clause["clause_id"], "text": clause["text"], "made_by": "agent", "items": list(items)}


def char_item(character, *values):
    return {"kind": "character", "character": character, "values": list(values)}


def term(name, wording=None, tags=None):
    v = {"term": name, "wording": wording or name}
    if tags:
        v["tags"] = tags
    return v
