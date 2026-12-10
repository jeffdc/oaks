import unittest

from helpers import Run, char_item, mapping, passage, term
from oakextract import files, package


def existing(claim_id, character, values=(), species="alba", source_id=9, words="words"):
    return {"id": claim_id, "source_id": source_id, "species": species, "character": character,
            "value_as_written": words, "quote": None, "page": None, "url": None, "stated_date": None,
            "stated_precision": None, "values": list(values)}


def claims_on(body, character):
    return [c for c in body.get("claims", []) if c.get("character_id") == {"$find": {"key": character}}
            or (c.get("$find") or {}).get("character_id") == {"$find": {"key": character}}]


def values_of(body, ref):
    return [v for v in body.get("claim_values", []) if v["claim_id"] == {"$ref": ref}]


class OneClaimPerCharacter(unittest.TestCase):
    def test_two_statements_on_one_character_are_two_values_of_one_claim(self):
        run = Run([passage("twigs glabrous; twigs brown to gray; twigs hairless", field="twigs")])
        try:
            _result, body, _sheet = package.build(run.path, "b1", write=False)
            color = claims_on(body, "twig.color")
            vest = claims_on(body, "twig.vestiture")
            self.assertEqual(len(color), 1)
            self.assertEqual(len(vest), 1)
            self.assertEqual(len(values_of(body, color[0]["$ref"])), 2)
            # glabrous and hairless are one term: one value.
            self.assertEqual(len(values_of(body, vest[0]["$ref"])), 1)
            self.assertEqual(vest[0]["value_as_written"], "twigs glabrous; twigs hairless")
            self.assertEqual(vest[0]["made_by"], "code")
            self.assertIsNone(vest[0]["checked_at"])
            self.assertEqual(vest[0]["kind"], "trait")
            self.assertEqual(vest[0]["species_id"], {"$find": {"scientific_name": "alba"}})
        finally:
            run.close()

    def test_a_claim_holds_one_measure(self):
        run = Run([passage("leaves 4-9 cm long; 5-7 cm long")])
        try:
            result, body, _sheet = package.build(run.path, "b1", write=False)
            self.assertEqual(len(claims_on(body, "leaf.length")), 1)
            self.assertEqual(len(body["claim_values"]), 1)
            self.assertEqual(result["left"], 1)
        finally:
            run.close()

    def test_agent_values_make_the_claim_the_agents(self):
        run = Run([passage("twigs glabrous; twigs fuzzy", field="twigs")])
        try:
            fuzzy = next(c for c in run.clauses.values() if c["status"] == "open")
            run.map(mapping(fuzzy, char_item("twig.vestiture", term("pubescent", "fuzzy", ["when young"]))))
            _result, body, _sheet = package.build(run.path, "b1", write=False)
            vest = claims_on(body, "twig.vestiture")[0]
            self.assertEqual(vest["made_by"], "agent")
            self.assertEqual(len(values_of(body, vest["$ref"])), 2)
            self.assertEqual(body["value_tags"], [{"claim_value_id": {"$ref": f"{vest['$ref']}.v1"},
                                                   "tag": "when young"}])
        finally:
            run.close()

    def test_a_new_term_holds_the_claim(self):
        run = Run([passage("twigs glabrous; twigs fuzzy", field="twigs")])
        try:
            fuzzy = next(c for c in run.clauses.values() if c["status"] == "open")
            run.map(mapping(fuzzy, char_item("twig.vestiture", term("fuzzy"))))
            result, body, _sheet = package.build(run.path, "b1", write=False)
            self.assertEqual(claims_on(body, "twig.vestiture"), [])
            self.assertEqual(result["held"], 2)
        finally:
            run.close()


    def test_a_turned_down_term_is_left_not_held(self):
        run = Run([passage("twigs fuzzy", field="twigs")])
        try:
            fuzzy = next(iter(run.clauses.values()))
            run.map(mapping(fuzzy, char_item("twig.vestiture", term("fuzzy"))))
            files.write_json(run.path / "vocabulary-decisions.json", {"reject": ["term:vestiture:fuzzy"]})
            result, _body, sheet = package.build(run.path, "b1", write=False)
            self.assertEqual((result["held"], result["left"]), (0, 1))
            self.assertIn("turned down", sheet)
        finally:
            run.close()


class RepeatedTerms(unittest.TestCase):
    def test_a_repeated_term_with_other_tags_is_listed_not_merged(self):
        run = Run([passage("twigs hairy; twigs hairy on saplings", field="twigs")])
        try:
            clauses = [c for c in run.clauses.values() if c["status"] == "open"]
            run.map(mapping(clauses[0], char_item("twig.vestiture", term("pubescent", "hairy"))),
                    mapping(clauses[1], char_item("twig.vestiture",
                                                  term("pubescent", "hairy", ["on saplings"]))))
            result, body, sheet = package.build(run.path, "b1", write=False)
            self.assertEqual(body.get("value_tags", []), [])
            self.assertEqual(result["left"], 1)
            self.assertIn("a term is held once", sheet)
        finally:
            run.close()


class ExistingClaimsWin(unittest.TestCase):
    def test_an_existing_claim_is_left_and_a_differing_value_listed(self):
        e = existing(1, "twig.vestiture", [{"kind": "term", "term": "tomentose", "tags": []}])
        run = Run([passage("twigs glabrous; twigs gray", field="twigs")], existing=[e])
        try:
            result, body, sheet = package.build(run.path, "b1", write=False)
            self.assertEqual(claims_on(body, "twig.vestiture"), [])
            self.assertEqual(len(claims_on(body, "twig.color")), 1)
            self.assertEqual(result["clashes"], 1)
            self.assertIn("| alba | Invented Flora | twig.vestiture | tomentose | glabrous |", sheet)
        finally:
            run.close()

    def test_an_agreeing_value_is_no_clash(self):
        e = existing(1, "twig.vestiture", [{"kind": "term", "term": "glabrous", "tags": []}])
        run = Run([passage("twigs hairless", field="twigs")], existing=[e])
        try:
            result, body, _sheet = package.build(run.path, "b1", write=False)
            self.assertEqual(result["clashes"], 0)
            self.assertNotIn("claims", body)
        finally:
            run.close()

    def test_measures_are_compared_in_one_unit(self):
        e = existing(1, "leaf.length", [{"kind": "measure", "measure": {"min": 0.9, "max": 1.6, "unit": "cm"},
                                         "tags": []}])
        run = Run([passage("leaves 9-16 mm long")], existing=[e])
        try:
            result, _body, _sheet = package.build(run.path, "b1", write=False)
            self.assertEqual(result["clashes"], 0)
        finally:
            run.close()

    def test_a_left_out_absolute_bound_is_the_range_end(self):
        e = existing(1, "leaf.length", [{"kind": "measure",
                                         "measure": {"abs_min": 1, "min": 1, "max": 2, "abs_max": 3, "unit": "cm"},
                                         "tags": []}])
        run = Run([passage("leaves 1-2(3) cm long")], existing=[e])
        try:
            result, _body, _sheet = package.build(run.path, "b1", write=False)
            self.assertEqual(result["clashes"], 0)
        finally:
            run.close()

    def test_a_rounded_conversion_is_marked(self):
        e = existing(1, "leaf.length", [{"kind": "measure", "measure": {"min": 9, "max": 9, "unit": "cm"},
                                         "tags": []}])
        run = Run([passage('leaves 3 1/2" long')], existing=[e])
        try:
            result, _body, sheet = package.build(run.path, "b1", write=False)
            self.assertEqual(result["clashes"], 1)
            self.assertIn("3.5 in (rounding?)", sheet)
        finally:
            run.close()

    def test_another_sources_claim_is_no_obstacle(self):
        e = existing(1, "twig.vestiture", [{"kind": "term", "term": "tomentose", "tags": []}], source_id=8)
        run = Run([passage("twigs glabrous", field="twigs")], existing=[e])
        try:
            _result, body, _sheet = package.build(run.path, "b1", write=False)
            self.assertEqual(len(claims_on(body, "twig.vestiture")), 1)
        finally:
            run.close()


class ClaimsWords(unittest.TestCase):
    """The 236: a claim with words but no values, read through adapter (b)."""

    def setUp(self):
        self.claim = existing(5, "twig.color", words="gray, hairless")
        self.passage = passage("gray, hairless", field="twig.color", pid="claim:5",
                               claim={"id": 5, "character": "twig.color"})

    def test_values_go_to_its_own_claim_which_is_unchecked(self):
        run = Run([self.passage], existing=[self.claim])
        try:
            words = next(iter(run.clauses.values()))
            run.map(mapping(words, char_item("twig.color", term("gray")),
                            char_item("twig.vestiture", term("glabrous", "hairless"))))
            # Code places this clause already ("gray" and "hairless" are known), so the mapping is
            # superseded; the result is the same.
            result, body, _sheet = package.build(run.path, "b1", write=False)
            own = claims_on(body, "twig.color")
            self.assertEqual(own, [{"$ref": own[0]["$ref"],
                                    "$find": {"source_id": 9, "species_id": {"$find": {"scientific_name": "alba"}},
                                              "character_id": {"$find": {"key": "twig.color"}}},
                                    "checked_at": None}])
            self.assertEqual([v["position"] for v in values_of(body, own[0]["$ref"])], [0])
            self.assertEqual(result["claims given values"], 1)
        finally:
            run.close()

    def test_its_other_characters_are_new_claims_quoting_the_words(self):
        run = Run([self.passage], existing=[self.claim])
        try:
            _result, body, _sheet = package.build(run.path, "b1", write=False)
            vest = claims_on(body, "twig.vestiture")
            self.assertEqual(len(vest), 1)
            self.assertEqual(vest[0]["source_id"], 9)
            self.assertEqual(vest[0]["quote"], "gray, hairless")
            self.assertNotIn("$find", vest[0])
        finally:
            run.close()

    def test_another_passage_on_its_character_is_a_clash_not_a_value(self):
        site = passage("twigs brown", field="twigs")
        run = Run([self.passage, site], existing=[self.claim])
        try:
            result, body, _sheet = package.build(run.path, "b1", write=False)
            own = claims_on(body, "twig.color")[0]
            self.assertEqual(len(values_of(body, own["$ref"])), 1)
            self.assertEqual(result["clashes"], 1)
        finally:
            run.close()

    def test_a_claim_with_values_now_is_not_changed(self):
        claim = self.claim | {"values": [{"kind": "term", "term": "gray", "tags": []}]}
        run = Run([self.passage], existing=[claim])
        try:
            _result, body, _sheet = package.build(run.path, "b1", write=False)
            self.assertEqual(claims_on(body, "twig.color"), [])
        finally:
            run.close()


class Ledger(unittest.TestCase):
    def test_a_claim_made_in_another_batch_is_not_made_twice(self):
        run = Run([passage("twigs glabrous", field="twigs")])
        try:
            package.build(run.path, "b1")
            ledger = files.read_jsonl(run.path / files.LEDGER)
            self.assertEqual(ledger[0]["claims"], ["9:alba:twig.vestiture"])
            meta = files.read_json(run.path / "run.json")
            meta["batches"]["b2"] = ["alba"]
            files.write_json(run.path / "run.json", meta)
            _result, body, _sheet = package.build(run.path, "b2", write=False)
            self.assertNotIn("claims", body)
        finally:
            run.close()

    def test_check_sample_checks_the_sample_claims_only(self):
        run = Run([passage("twigs glabrous", field="twigs"), passage("twigs gray", field="twigs", species="rubra")])
        try:
            meta = files.read_json(run.path / "run.json")
            meta["samples"] = {"b1": ["rubra"]}
            files.write_json(run.path / "run.json", meta)
            _result, body, _sheet = package.build(run.path, "b1", write=False, check_sample="2026-12-10T00:00:00Z")
            checked = {c["species_id"]["$find"]["scientific_name"]: c["checked_at"] for c in body["claims"]}
            self.assertEqual(checked, {"alba": None, "rubra": "2026-12-10T00:00:00Z"})
        finally:
            run.close()

    def test_the_review_sheet_has_its_sections(self):
        run = Run([passage("twigs glabrous; twigs fuzzy", field="twigs")])
        try:
            result, _body, sheet = package.build(run.path, "b1", write=False)
            self.assertEqual(result["samples"], ["alba"])
            for heading in ("## The sample: alba", "## Left unextracted", "## Clashes with existing claims"):
                self.assertIn(heading, sheet)
            self.assertIn("| alba | Invented Flora | twigs fuzzy | not mapped |", sheet)
        finally:
            run.close()


if __name__ == "__main__":
    unittest.main()
