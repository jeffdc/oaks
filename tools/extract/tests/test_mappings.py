import json
import unittest

from helpers import Run, char_item, mapping, passage, term
from oakextract import files
from oakextract.jsonschema import validate
from oakextract.mappings import check, promote


class Schema(unittest.TestCase):
    """The small JSON Schema validator itself."""

    SCHEMA = {
        "type": "object", "additionalProperties": False, "required": ["a"],
        "properties": {"a": {"oneOf": [{"type": "string", "maxLength": 3}, {"type": "integer"}]},
                       "b": {"type": "array", "minItems": 1, "items": {"enum": ["x", "y"]}}},
    }

    def test_valid(self):
        self.assertEqual(validate({"a": "abc", "b": ["x"]}, self.SCHEMA), [])

    def test_problems(self):
        self.assertIn("$: missing 'a'", validate({}, self.SCHEMA))
        self.assertIn("$: unknown field 'c'", validate({"a": 1, "c": 2}, self.SCHEMA))
        self.assertTrue(validate({"a": "abcd"}, self.SCHEMA))
        self.assertTrue(validate({"a": 1, "b": []}, self.SCHEMA))
        self.assertTrue(validate({"a": 1, "b": ["z"]}, self.SCHEMA))

    def test_unknown_keywords_are_refused(self):
        with self.assertRaises(ValueError):
            validate(1, {"type": "integer", "maximum": 3})


class Validator(unittest.TestCase):
    def setUp(self):
        self.run = Run([passage("twigs fuzzy and dark; leaf margin wavy; base cuneate", field="twigs")])
        self.open = [c for c in self.run.clauses.values() if c["status"] == "open"]
        self.twig = self.open[0]

    def tearDown(self):
        self.run.close()

    def errors(self):
        return check(self.run.path).errors

    def test_a_valid_mapping(self):
        self.run.map(mapping(self.twig, char_item("twig.vestiture", term("pubescent", "fuzzy")),
                             {"kind": "no_character", "theme": "twig darkness", "wording": "dark"}))
        report = check(self.run.path)
        self.assertEqual(report.errors, [])
        self.assertIn(self.twig["clause_id"], report.valid)

    def test_a_new_term_is_a_proposal_not_an_error(self):
        self.run.map(mapping(self.twig, char_item("twig.color", term("dark brown", "dark"))))
        report = check(self.run.path)
        self.assertEqual(report.errors, [])
        self.assertEqual(report.new_terms, [("color", "dark brown")])

    def test_schema_errors(self):
        bad = mapping(self.twig, {"kind": "character", "character": "twig.color", "values": []})
        bad["extra"] = 1
        self.run.map(bad)
        errors = self.errors()
        self.assertTrue(any("unknown field 'extra'" in e for e in errors), errors)
        self.assertTrue(any("needs at least 1" in e for e in errors), errors)

    def test_unknown_character(self):
        self.run.map(mapping(self.twig, char_item("twig.smell", term("sweet"))))
        self.assertTrue(any("no character twig.smell" in e for e in self.errors()))

    def test_value_must_fit_the_character(self):
        self.run.map(mapping(self.twig, char_item("twig.diameter", term("thick"))))
        self.assertTrue(any("takes a measure" in e for e in self.errors()))

    def test_a_count_takes_no_unit(self):
        self.run.map(mapping(self.twig, char_item("leaf.teeth-per-side",
                                                  {"measure": {"min": 3, "max": 5, "unit": "cm"}, "wording": "3-5"})))
        self.assertTrue(any("a count has no unit" in e for e in self.errors()))

    def test_two_measures_on_one_character(self):
        m = {"measure": {"min": 3}, "wording": "3"}
        self.run.map(mapping(self.twig, char_item("twig.diameter", m, m)))
        self.assertTrue(any("one measure" in e for e in self.errors()))

    def test_tags_are_lowercase_and_short(self):
        self.run.map(mapping(self.twig, char_item("twig.vestiture", term("pubescent", "fuzzy", ["When Young"]))))
        self.assertTrue(self.errors())
        self.run.close()
        self.setUp()
        self.run.map(mapping(self.twig, char_item("twig.vestiture", term("pubescent", "fuzzy", ["x" * 41]))))
        self.assertTrue(any("longer than 40" in e for e in self.errors()))

    def test_stale_text(self):
        rec = mapping(self.twig, char_item("twig.vestiture", term("pubescent")))
        rec["text"] = "something else"
        self.run.map(rec)
        self.assertTrue(any("map it again" in e for e in self.errors()))

    def test_a_clause_mapped_twice(self):
        rec = mapping(self.twig, char_item("twig.vestiture", term("pubescent")))
        self.run.map(rec)
        self.run.map(rec, name="mappings-2.jsonl")
        self.assertTrue(any("already mapped" in e for e in self.errors()))

    def test_unknown_clause(self):
        self.run.map({"clause_id": "nope#1", "text": "x", "made_by": "agent",
                      "items": [{"kind": "not_a_trait", "reason": "other", "wording": "x"}]})
        self.assertTrue(any("no clause nope#1" in e for e in self.errors()))

    def test_a_proposal_for_an_existing_character(self):
        self.run.map(mapping(self.twig, {
            "kind": "no_character", "theme": "twig color", "wording": "dark",
            "proposal": {"character": {"key": "twig.color", "label": "c", "part": "twig", "property": "color"},
                         "values": [term("dark")]}}))
        self.assertTrue(any("make this a `character` item" in e for e in self.errors()))

    def test_a_proposal_with_a_new_property(self):
        self.run.map(mapping(self.twig, {
            "kind": "no_character", "theme": "twig darkness", "wording": "dark",
            "proposal": {"character": {"key": "twig.darkness", "label": "darkness", "part": "twig",
                                       "property": "darkness"},
                         "property": {"name": "darkness", "kind": "categorical"},
                         "values": [term("dark")]}}))
        report = check(self.run.path)
        self.assertEqual(report.errors, [])
        self.assertEqual(report.new_terms, [])

    def test_promote_rewrites_proposals_the_vocabulary_has(self):
        existing = {"kind": "no_character", "theme": "twig color", "wording": "dark",
                    "proposal": {"character": {"key": "twig.color", "label": "c", "part": "twig",
                                               "property": "color"},
                                 "values": [term("dark")]}}
        empty = {"kind": "no_character", "theme": "twig color", "wording": "dark",
                 "proposal": {"character": {"key": "twig.color", "label": "c", "part": "twig",
                                            "property": "color"},
                              "values": []}}
        new_char = {"kind": "no_character", "theme": "twig darkness", "wording": "dark",
                    "proposal": {"character": {"key": "twig.darkness", "label": "darkness", "part": "twig",
                                               "property": "color"},
                                 "property": {"name": "color", "kind": "categorical"},
                                 "values": [term("dark")]}}
        self.run.map(mapping(self.twig, existing), mapping(self.open[1], empty, new_char))
        self.assertTrue(check(self.run.path).errors)

        counts = promote(self.run.path)

        self.assertEqual(counts, {"characters": 1, "no_values": 1, "properties": 1, "parts": 0})
        records = [json.loads(line) for line in (self.run.path / files.MAPPINGS).read_text().splitlines()]
        self.assertEqual(records[0]["items"], [char_item("twig.color", term("dark"))])
        self.assertNotIn("proposal", records[1]["items"][0])
        self.assertNotIn("property", records[1]["items"][1]["proposal"])
        self.assertTrue((self.run.path / (files.MAPPINGS + ".pre-promote")).exists())
        self.assertEqual(promote(self.run.path), {"characters": 0, "no_values": 0, "properties": 0,
                                                  "parts": 0})

    def test_unmapped_clauses_fail_only_when_complete(self):
        self.assertEqual(check(self.run.path).errors, [])
        self.assertEqual(len(check(self.run.path).unmapped), len(self.open))
        self.assertTrue(check(self.run.path, complete=True).errors)


if __name__ == "__main__":
    unittest.main()
