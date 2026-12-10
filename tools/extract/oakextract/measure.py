"""Measures, read as the app reads them (Oaks.Claims.parse_measure/2) and
checked as the import checks them (Oaks.Claims.validate_value/1).

The app's notation is `(abs min) min-max (abs max) unit`, `min` alone
(min = max) or `to max unit`, with a hyphen, en dash or em dash and decimals
with a point. This reader takes that and a little more that sources write,
turning it into the same numbers: vulgar and mixed fractions ("1/4", "3 1/2"),
inch and foot marks (6", 60'), unit words (inches, feet, millimetres), Flora
of North America's "(2-)" and "(-6)" bounds, "up to", "N or less", and two
dimensions, "12-18 x 6-9 cm", as a length and a width.
"""
import re

UNITS = ("mm", "cm", "m", "in", "ft", "fraction")

_NUM = r"\d+(?:\.\d+)?|\.\d+"
_RANGE = re.compile(
    rf"^(?:\(\s*(?P<abs_min>{_NUM})\s*-?\s*\)\s*)?(?P<min>{_NUM})(?:\s*-\s*(?P<max>{_NUM}))?"
    rf"\s*(?:\(\s*-?\s*(?P<abs_max>{_NUM})\s*\))?\s*(?P<unit>[a-z]+)?$"
)
_TO = re.compile(rf"^(?:up\s+)?to\s+(?P<max>{_NUM})\s*(?:\(\s*-?\s*(?P<abs_max>{_NUM})\s*\))?\s*(?P<unit>[a-z]+)?$")
_OR_LESS = re.compile(rf"^(?P<max>{_NUM})\s*(?P<unit>[a-z]+)?\s+or\s+less$")
_DIMENSIONS = re.compile(r"^(?P<a>.+?)\s*x\s*(?P<b>.+)$")

_UNIT_WORDS = [
    (r"(?<=[\d\s])(?:inches|inch|in\.)(?![a-z])", " in"),
    (r"(?<=[\d\s])(?:feet|foot|ft\.)(?![a-z])", " ft"),
    (r"(?<=[\d\s])(?:millimetres|millimeters|millimetre|millimeter|mm\.)(?![a-z])", " mm"),
    (r"(?<=[\d\s])(?:centimetres|centimeters|centimetre|centimeter|cm\.)(?![a-z])", " cm"),
    (r"(?<=[\d\s])(?:metres|meters|metre|meter|m\.)(?![a-z])", " m"),
]
_MIXED = re.compile(r"(?<![\d./])(\d+)\s+(\d+)/(\d+)(?![\d/])")
_VULGAR = re.compile(r"(?<![\d./])(\d+)/(\d+)(?![\d/])")


def number(x):
    """A JSON number for a float: 3.0 as 3, others to 4 places."""
    if x is None:
        return None
    x = round(float(x), 4)
    return int(x) if x == int(x) else x


def _decimal(value):
    s = f"{round(value, 4):.4f}".rstrip("0").rstrip(".")
    return s or "0"


def normalize(text, unit_aliases=None):
    """The text with dashes, marks, unit words and fractions written the
    app's way. Returns (text, whether a fraction was written)."""
    t = text.strip().lower()
    t = t.replace("–", "-").replace("—", "-").replace("−", "-").replace("×", "x")
    for alias, unit in (unit_aliases or {}).items():
        t = t.replace(alias.lower(), f" {unit}")
    t = t.replace("″", " in").replace("”", " in").replace('"', " in")
    t = t.replace("′", " ft").replace("’", " ft").replace("'", " ft")
    for pattern, unit in _UNIT_WORDS:
        t = re.sub(pattern, unit, t)
    fraction = bool(_VULGAR.search(t))
    t = _MIXED.sub(lambda m: _decimal(int(m[1]) + int(m[2]) / int(m[3])), t)
    t = _VULGAR.sub(lambda m: _decimal(int(m[1]) / int(m[2])), t)
    t = re.sub(r"\s+", " ", t).strip()
    return t, fraction


def _numbers(groups):
    values = {k: (float(groups[k]) if groups.get(k) else None) for k in ("abs_min", "min", "max", "abs_max")}
    # "9" alone is min = max = 9; "to 5" has a max alone (the app's measure_numbers).
    if values["min"] is not None and values["max"] is None:
        values["max"] = values["min"]
    ordered = [values[k] for k in ("abs_min", "min", "max", "abs_max") if values[k] is not None]
    if ordered != sorted(ordered):
        return None, "must be in order: abs min, min, max, abs max"
    return values, None


def parse_one(text, unit_aliases=None):
    """Reads one measure. Returns (measure, error): a measure is a dict of
    abs_min, min, max, abs_max (floats or None), `unit` as written (None if
    not written) and `fraction` (True when written as a fraction with no
    unit, as cup coverage is)."""
    t, fraction = normalize(text, unit_aliases)
    m = _RANGE.match(t) or _TO.match(t) or _OR_LESS.match(t)
    if not m:
        return None, "isn't a measure: write it as (2)3-4(5) cm, 9 or to 5 cm"
    groups = m.groupdict()
    values, error = _numbers(groups)
    if error:
        return None, error
    unit = groups.get("unit")
    values["unit"] = unit
    values["fraction"] = fraction and unit is None
    return values, None


def parse(text, unit_aliases=None):
    """Reads a measure or two dimensions. Returns (measures, error), where
    measures is a list of one measure, or two (a length and a width) for
    "12-18 x 6-9 cm"; a unit written only after the second applies to both."""
    one, error = parse_one(text, unit_aliases)
    if one:
        return [one], None
    t, _ = normalize(text, unit_aliases)
    m = _DIMENSIONS.match(t)
    if m:
        a, a_error = parse_one(m["a"])
        b, b_error = parse_one(m["b"])
        if a and b:
            if a["unit"] is None:
                a["unit"] = b["unit"]
                a["fraction"] = a["fraction"] and b["unit"] is None
            return [a, b], None
        error = a_error or b_error
    return None, error


def fit(measure, character, default_unit=None):
    """A measure value for `character` (a dict with property_kind and unit),
    as the import would accept it: a measure character's unit is the one
    written, else the source's default, else the character's own (a cup
    coverage written as a fraction is a fraction); a count has whole numbers
    and no unit. Returns (value, error); the value is the measure dict
    {abs_min, min, max, abs_max, unit} with None fields left out."""
    kind = character["property_kind"]
    numbers = {k: measure.get(k) for k in ("abs_min", "min", "max", "abs_max")}
    if numbers["min"] is None and numbers["max"] is None:
        return None, "a measure needs a min or a max"
    ordered = [numbers[k] for k in ("abs_min", "min", "max", "abs_max") if numbers[k] is not None]
    if ordered != sorted(ordered):
        return None, "must be in order: abs min, min, max, abs max"
    if kind == "count":
        if measure.get("unit"):
            return None, "a count has no unit"
        if any(n != int(n) for n in ordered):
            return None, "a count is in whole numbers"
        unit = None
    elif kind == "measure":
        unit = measure.get("unit")
        if not unit:
            own = character.get("unit")
            if own == "fraction" or measure.get("fraction"):
                unit = "fraction" if own == "fraction" else None
            else:
                unit = default_unit or own
        if not unit:
            return None, f"needs a unit: one of {', '.join(UNITS)}"
        if unit not in UNITS:
            return None, f"the unit must be one of {', '.join(UNITS)}"
    else:
        return None, f"a {kind} character takes no measure"
    value = {k: number(v) for k, v in numbers.items() if v is not None}
    if unit:
        value["unit"] = unit
    return value, None


def describe(value):
    """A measure value in the app's notation: (2)3-4(5) cm, 9 cm, to 5 cm."""
    lo, hi = value.get("min"), value.get("max")
    if lo is None:
        core = f"to {hi}"
    elif lo == hi:
        core = f"{lo}"
    else:
        core = f"{lo}-{hi}"
    if value.get("abs_min") is not None:
        core = f"({value['abs_min']}){core}"
    if value.get("abs_max") is not None:
        core = f"{core}({value['abs_max']})"
    return f"{core} {value['unit']}" if value.get("unit") else core
