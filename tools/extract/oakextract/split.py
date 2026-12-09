"""Step 3: passages into clauses, and the clauses code can place.

Splitting follows the source's config: `separators` lists ";" (and any
other literal separator), "line" (each line is its own clause, bullets
dropped, and a line ending in a colon heads the lines under it) and
"sentence" (". " before a capital). Nothing inside parentheses is split.

Code places a clause only when every part of it resolves: an optional
leading subject (a part or character, from the config's subjects), then
comma-separated pieces, each a measure (with a word saying what it measures,
or the part's default measure) or one or more terms ("red to reddish brown",
"glabrous or puberulent") that name exactly one character on the part. A
leading qualifier ("sometimes") or trailing one ("when young") becomes a tag.
Anything else is left for the agent, with what code found as hints.
"""
import re

from . import measure
from .vocab import tag

_SENTENCE = re.compile(r"(?<=[a-z0-9)\"'”’])\.\s+(?=[A-Z])")


def _split_outside_parens(text, separators):
    """Splits text on any of the literal separators, never inside (...)."""
    out, depth, buf, i = [], 0, [], 0
    while i < len(text):
        ch = text[i]
        if ch == "(":
            depth += 1
        elif ch == ")":
            depth = max(0, depth - 1)
        if depth == 0:
            hit = next((s for s in separators if text.startswith(s, i)), None)
            if hit:
                out.append("".join(buf))
                buf = []
                i += len(hit)
                continue
        buf.append(ch)
        i += 1
    out.append("".join(buf))
    return out


def _sentences(text):
    """Splits on sentence ends outside parentheses."""
    out, start = [], 0
    for m in _SENTENCE.finditer(text):
        before = text[: m.start()]
        if before.count("(") > before.count(")"):
            continue
        out.append(text[start : m.start() + 1])
        start = m.end()
    out.append(text[start:])
    return out


def split(text, separators):
    """A passage's clauses, as [(clause text, heading or None)]."""
    literal = [s for s in separators if s not in ("line", "sentence")]
    lines = text.splitlines() if "line" in separators else [" ".join(text.split())]
    out, heading = [], None
    for line in lines:
        line = line.strip()
        line = re.sub(r"^(?:[-•*·]\s*)+", "", line).strip()
        if not line:
            continue
        if "line" in separators and line.endswith(":") and not any(s in line for s in literal):
            heading = line[:-1].strip()
            continue
        pieces = _sentences(line) if "sentence" in separators else [line]
        for piece in pieces:
            for clause in _split_outside_parens(piece, literal) if literal else [piece]:
                clause = clause.strip().rstrip(".,;:").strip()
                if clause and re.search(r"\w", clause):
                    out.append((clause, heading))
    return out


# -- Placing a clause --


def _phrase_at(text, phrases, where):
    """The longest phrase at the start (or end) of text, as whole words."""
    for p in sorted(phrases, key=len, reverse=True):
        if where == "start" and re.match(rf"^{re.escape(p)}(?=$|[\s,:])", text):
            return p
        if where == "end" and re.search(rf"(?:^|\s){re.escape(p)}$", text):
            return p
    return None


def _qualifiers(text, cfg):
    """Strips leading and trailing qualifier words. Returns (text, tags)."""
    lead = cfg.get("qualifiers", {}).get("leading", {})
    trail = cfg.get("qualifiers", {}).get("trailing", {})
    tags = []
    while True:
        p = _phrase_at(text, lead, "start")
        if not p:
            break
        tags.append(tag(lead[p]))
        text = text[len(p) :].strip()
    while True:
        p = _phrase_at(text, trail, "end")
        if not p:
            break
        tags.append(tag(trail[p]))
        text = text[: -len(p)].strip().rstrip(",")
    return text, tags


def _pieces(text):
    """Comma pieces outside parentheses, then " and " between them."""
    out = []
    for piece in _split_outside_parens(text, [","]):
        out.extend(_split_outside_parens(piece, [" and "]))
    return [p.strip() for p in out if p.strip()]


def _measure_piece(piece, target, vocab, cfg, ancestors):
    """[(character, value)] for a piece that is a measure, else None."""
    text = piece
    for lead, repl in sorted(cfg.get("measure_leads", {}).items(), key=lambda kv: -len(kv[0])):
        if re.match(rf"^{re.escape(lead)}\s", text):
            text = repl + text[len(lead) :].strip()
            break
    words = cfg.get("measure_words", {})
    prop = None
    p = _phrase_at(text, words, "end")
    if p:
        prop = words[p]
        text = text[: -len(p)].strip()
    measures, _ = measure.parse(text, cfg.get("unit_aliases"))
    if not measures:
        return None
    kind, key = target
    part = key if kind == "part" else vocab.character(key)["part"]
    if len(measures) == 2:
        if prop:
            return None
        chars = [vocab.measure_character(part, p, ancestors) for p in ("length", "width")]
    elif kind == "character":
        chars = [key]
    elif prop:
        chars = [vocab.measure_character(part, prop, ancestors)]
    elif measures[0].get("fraction"):
        chars = [vocab.measure_character(part, "fraction", ancestors)]
    else:
        chars = [cfg.get("measure_default", {}).get(part)]
    if not all(chars):
        return None
    out = []
    for char, m in zip(chars, measures):
        character = vocab.character(char)
        if not character or character["property_kind"] not in ("measure", "count"):
            return None
        value, error = measure.fit(m, character, cfg.get("default_unit"))
        if error:
            return None
        out.append((char, {"measure": value, "wording": piece}))
    return out


def _term_piece(piece, target, vocab, cfg, ancestors):
    """[(character, value)] for a piece naming terms of one character, else None."""
    words = re.split(r"\s+(?:or|to)\s+|\s*/\s*", piece)
    kind, key = target
    found = []
    for w in words:
        w, tags = _qualifiers(w.strip(), cfg)
        if not w:
            return None
        if kind == "character":
            character = vocab.character(key)
            term = vocab.lookup(character["property"], w) if character else None
            if not term:
                return None
            found.append((key, term, w, tags))
        else:
            candidates = vocab.term_candidates(w, key, ancestors)
            if len(candidates) != 1:
                return None
            char, term = candidates[0]
            found.append((char, term, w, tags))
    if len({c for c, *_ in found}) != 1:
        return None
    return [(c, {"term": t, "wording": w, **({"tags": tg} if tg else {})}) for c, t, w, tg in found]


def place(text, part, vocab, cfg):
    """Places a clause by code. Returns (claims, hints): claims is a list of
    {"character", "values"} when every piece resolved, else None."""
    work = text.lower().strip().rstrip(".,;:").strip()
    target = ("part", part)
    hints = {"part": part}
    subjects = dict(cfg.get("subjects", {}).get("*", {})) | cfg.get("subjects", {}).get(part, {})
    s = _phrase_at(work, subjects, "start")
    if s:
        kind, key = subjects[s].split(":", 1)
        target = (kind, key)
        work = work[len(s) :].strip().lstrip(",:").strip()
        hints["subject"] = subjects[s]
    if target[0] == "part":
        trailing = cfg.get("trailing_subjects", {}).get(target[1], {})
        t = _phrase_at(work, trailing, "end")
        if t:
            target = tuple(trailing[t].split(":", 1))
            work = work[: -len(t)].strip().rstrip(",")
            hints["subject"] = trailing[t]
    if target[0] == "part" and target[1] not in vocab.parts:
        return None, hints | {"problem": f"no part {target[1]}"}
    if target[0] == "character" and not vocab.character(target[1]):
        return None, hints | {"problem": f"no character {target[1]}"}
    if not work:
        return None, hints
    placed, matched, whole = [], [], True
    for piece in _pieces(work):
        bare, tags = _qualifiers(piece, cfg)
        # A part named by the clause is that part alone; the field's own
        # part also reaches its ancestors (a fruits clause, read on the nut,
        # can say how the acorn matures).
        ancestors = "subject" not in hints
        got = (_measure_piece(bare, target, vocab, cfg, ancestors) if bare else None) or (
            _term_piece(bare, target, vocab, cfg, ancestors) if bare else None
        )
        if not got:
            whole = False
            continue
        for char, value in got:
            if tags:
                value["tags"] = sorted(set(value.get("tags", []) + tags))
            placed.append((char, value))
            matched.append({"wording": value["wording"], "character": char,
                            **({"term": value["term"]} if "term" in value else {"measure": value["measure"]})})
    if matched:
        hints["matched"] = matched
    if not whole:
        return None, hints
    claims = {}
    for char, value in placed:
        values = claims.setdefault(char, [])
        if "term" in value and any(v.get("term") == value["term"] for v in values):
            continue
        values.append(value)
    return [{"character": c, "values": v} for c, v in claims.items()], hints


def clauses_for(passage, vocab, cfg):
    """The clause records of one passage."""
    if passage.get("claim"):
        own = vocab.character(passage["claim"]["character"])
        part = own["part"] if own else None
    else:
        part = cfg.get("fields", {}).get(passage["field"])
    out = []
    for n, (text, heading) in enumerate(split(passage["text"], cfg.get("separators", [";"])), 1):
        rec = {
            "clause_id": f"{passage['passage_id']}#{n}",
            "passage_id": passage["passage_id"],
            "source_id": passage["source_id"],
            "species": passage["species"],
            "field": passage["field"],
            "part": part,
            "text": text,
        }
        if heading:
            rec["heading"] = heading
        if passage.get("claim"):
            rec["claim"] = passage["claim"]
        claims, hints = place(text, part, vocab, cfg) if part else (None, {"part": None})
        if claims:
            rec |= {"status": "placed", "made_by": "code", "claims": claims}
        else:
            rec |= {"status": "open", "hints": hints}
        out.append(rec)
    return out

