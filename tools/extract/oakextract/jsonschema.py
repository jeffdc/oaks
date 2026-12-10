"""A small JSON Schema validator, standard library only.

Covers the keywords tools/extract/schemas/*.json use: type, const, enum,
properties, required, additionalProperties (true or false), items,
minItems, minLength, maxLength, pattern, minimum, oneOf, and $ref to
"#/$defs/<name>". Any other keyword in a schema is an error, so the schema
can't silently say more than is checked.
"""
import re

KNOWN = {
    "$schema", "$id", "$defs", "$ref", "title", "description", "type", "const", "enum", "properties",
    "required", "additionalProperties", "items", "minItems", "minLength", "maxLength", "pattern",
    "minimum", "oneOf",
}
TYPES = {
    "object": lambda v: isinstance(v, dict),
    "array": lambda v: isinstance(v, list),
    "string": lambda v: isinstance(v, str),
    "integer": lambda v: isinstance(v, int) and not isinstance(v, bool),
    "number": lambda v: isinstance(v, (int, float)) and not isinstance(v, bool),
    "boolean": lambda v: isinstance(v, bool),
    "null": lambda v: v is None,
}


def validate(value, schema, root=None, path="$"):
    """The list of problems, each "path: message"; empty when valid."""
    root = root if root is not None else schema
    unknown = set(schema) - KNOWN
    if unknown:
        raise ValueError(f"schema at {path} uses keywords this validator doesn't check: {sorted(unknown)}")
    if "$ref" in schema:
        ref = schema["$ref"]
        if not ref.startswith("#/$defs/"):
            raise ValueError(f"unsupported $ref {ref}")
        return validate(value, root["$defs"][ref[len("#/$defs/") :]], root, path)
    errors = []
    if "type" in schema:
        types = schema["type"] if isinstance(schema["type"], list) else [schema["type"]]
        if not any(TYPES[t](value) for t in types):
            return [f"{path}: should be {' or '.join(types)}"]
    if "const" in schema and value != schema["const"]:
        errors.append(f"{path}: should be {schema['const']!r}")
    if "enum" in schema and value not in schema["enum"]:
        errors.append(f"{path}: should be one of {', '.join(map(repr, schema['enum']))}")
    if "oneOf" in schema:
        results = [validate(value, s, root, path) for s in schema["oneOf"]]
        passing = [r for r in results if not r]
        if len(passing) != 1:
            if not passing:
                best = min(results, key=len)
                errors.append(f"{path}: matches none of the allowed forms; closest: {'; '.join(best)}")
            else:
                errors.append(f"{path}: matches more than one allowed form")
    if isinstance(value, dict):
        for key in schema.get("required", []):
            if key not in value:
                errors.append(f"{path}: missing {key!r}")
        props = schema.get("properties", {})
        for key, v in value.items():
            if key in props:
                errors.extend(validate(v, props[key], root, f"{path}.{key}"))
            elif schema.get("additionalProperties") is False:
                errors.append(f"{path}: unknown field {key!r}")
    if isinstance(value, list):
        if "minItems" in schema and len(value) < schema["minItems"]:
            errors.append(f"{path}: needs at least {schema['minItems']} item(s)")
        if "items" in schema:
            for i, v in enumerate(value):
                errors.extend(validate(v, schema["items"], root, f"{path}[{i}]"))
    if isinstance(value, str):
        if "minLength" in schema and len(value) < schema["minLength"]:
            errors.append(f"{path}: too short")
        if "maxLength" in schema and len(value) > schema["maxLength"]:
            errors.append(f"{path}: longer than {schema['maxLength']} characters")
        if "pattern" in schema and not re.search(schema["pattern"], value):
            errors.append(f"{path}: doesn't match {schema['pattern']}")
    if TYPES["number"](value) and "minimum" in schema and value < schema["minimum"]:
        errors.append(f"{path}: below {schema['minimum']}")
    return errors
