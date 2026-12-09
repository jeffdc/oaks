"""The vocabulary snapshot (vocabulary-snapshot.json), and matching a
source's wording against its terms and term mappings."""
import re
import unicodedata

from . import measure


def norm(text):
    """A wording for matching: lowercase, no accents, hyphens and dashes as
    spaces, "grey" as written (a term mapping says what it means), spaces
    collapsed, surrounding punctuation dropped."""
    t = unicodedata.normalize("NFKD", text).encode("ascii", "ignore").decode("ascii")
    t = t.lower().replace("-", " ")
    t = re.sub(r"\s+", " ", t)
    return t.strip(" .,;:()[]\"'")


def tag(text):
    """A value tag as the import stores it: trimmed, inner spaces collapsed,
    lowercased (docs/import.md, value_tags)."""
    return re.sub(r"\s+", " ", text.strip()).lower()


class Vocabulary:
    def __init__(self, snapshot):
        self.snapshot = snapshot
        self.parts = {p["key"]: p for p in snapshot["parts"]}
        self.properties = {p["name"]: p for p in snapshot["properties"]}
        self.characters = {}
        for c in snapshot["characters"]:
            prop = self.properties[c["property"]]
            self.characters[c["key"]] = c | {
                "property_kind": prop["kind"],
                "unit": c.get("unit") or prop.get("unit"),
            }
        self.terms = {}
        for t in snapshot["terms"]:
            self.terms.setdefault(t["property"], {})[t["name"]] = t
        # property -> normalized wording -> term name
        self.index = {}
        for prop, terms in self.terms.items():
            for name in terms:
                self.index.setdefault(prop, {})[norm(name)] = name
        for m in snapshot["term_mappings"]:
            self.index.setdefault(m["property"], {})[norm(m["wording"])] = m["term"]
        self.mapped = {(m["property"], norm(m["wording"])) for m in snapshot["term_mappings"]}

    def character(self, key):
        return self.characters.get(key)

    def has_term(self, prop, name):
        return name in self.terms.get(prop, {})

    def lookup(self, prop, wording):
        """The term a wording names in a property, or None."""
        return self.index.get(prop, {}).get(norm(wording))

    def on_part(self, part):
        return [c for c in self.characters.values() if c["part"] == part]

    def ancestors(self, part):
        out = []
        p = self.parts.get(part)
        while p and p.get("parent"):
            out.append(p["parent"])
            p = self.parts.get(p["parent"])
        return out

    def term_candidates(self, wording, part, ancestors=True):
        """Characters on `part` whose property names this wording, with the
        term; if none on the part itself, those on its nearest ancestor that
        has any (unless `ancestors` is false). Returns [(character key, term)]."""
        for p in [part] + (self.ancestors(part) if ancestors else []):
            found = []
            for c in self.on_part(p):
                if c["property_kind"] not in ("categorical", "presence"):
                    continue
                term = self.lookup(c["property"], wording)
                if term:
                    found.append((c["key"], term))
            if found:
                return found
        return []

    def measure_character(self, part, prop, ancestors=True):
        """The one character on `part` (or, unless `ancestors` is false, its
        nearest ancestor with one) with this measure property, or None."""
        for p in [part] + (self.ancestors(part) if ancestors else []):
            found = [c["key"] for c in self.on_part(p) if c["property"] == prop]
            if len(found) == 1:
                return found[0]
            if found:
                return None
        return None

    def check_value(self, value, character, default_unit=None):
        """Checks a value (term or measure, as in a mapping) against a
        character as the import will. Returns (value, problem, is_new_term):
        a term the vocabulary lacks is not a problem but a proposal."""
        kind = character["property_kind"]
        if "term" in value:
            if kind not in ("categorical", "presence"):
                return value, f"{character['key']} is a {kind} character: it takes a measure, not a term", False
            new = not self.has_term(character["property"], value["term"])
            return value, None, new
        if "measure" in value:
            if kind not in ("measure", "count"):
                return value, f"{character['key']} is a {kind} character: it takes terms, not a measure", False
            fitted, error = measure.fit(value["measure"], character, default_unit)
            if error:
                return value, error, False
            return value | {"measure": fitted}, None, False
        return value, "a value is a term or a measure", False
