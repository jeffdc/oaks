import unittest

from helpers import Run, char_item, mapping, passage, term
from oakextract import files, proposal


class Proposal(unittest.TestCase):
    def setUp(self):
        self.run = Run([passage("twigs fuzzy, dark; crown domed; twigs downy", field="twigs")])
        fuzzy, crown, downy = sorted(
            (c for c in self.run.clauses.values() if c["status"] == "open"), key=lambda c: c["clause_id"]
        )
        self.run.map(
            mapping(fuzzy, char_item("twig.vestiture", term("pubescent", "fuzzy")),
                    char_item("twig.color", term("dark brown", "dark"))),
            mapping(crown, {"kind": "no_character", "theme": "crown shape", "wording": "crown domed",
                            "proposal": {"character": {"key": "plant.crown-shape", "label": "crown shape",
                                                       "part": "plant", "property": "crown shape"},
                                         "property": {"name": "crown shape", "kind": "categorical"},
                                         "values": [term("domed")]}}),
            mapping(downy, char_item("twig.vestiture", term("tomentose", "downy"))),
        )

    def tearDown(self):
        self.run.close()

    def body(self):
        proposal.build(self.run.path, "t")
        return files.read_json(self.run.path / files.VOCABULARY_BODY)

    def test_the_draft_import_body(self):
        body = self.body()
        self.assertTrue(body["import_id"].startswith("extract-t-vocabulary-"))
        self.assertEqual([p["name"] for p in body["properties"]], ["crown shape"])
        self.assertEqual(body["characters"], [{
            "$ref": "character-plant.crown-shape", "key": "plant.crown-shape", "part_id": {"$find": {"key": "plant"}},
            "property_id": {"$ref": "property-crown-shape"}, "label": "crown shape", "position": 1}])
        terms = {(t["name"], str(t["property_id"])) for t in body["terms"]}
        self.assertIn(("domed", str({"$ref": "property-crown-shape"})), terms)
        self.assertIn(("dark brown", str({"$find": {"name": "color"}})), terms)
        dark_brown = next(t for t in body["terms"] if t["name"] == "dark brown")
        self.assertEqual(dark_brown["position"], 4)
        wordings = {m["wording"]: m["term_id"] for m in body["term_mappings"]}
        self.assertEqual(wordings["fuzzy"], {"$find": {"property_id": {"$find": {"name": "vestiture"}},
                                                       "name": "pubescent"}})
        self.assertEqual(wordings["dark"], {"$ref": "term-color-dark-brown"})
        self.assertIn("downy", wordings)

    def test_the_proposal_lists_each_line_by_key(self):
        proposal.build(self.run.path, "t")
        md = (self.run.path / files.PROPOSAL).read_text()
        for key in ("character:plant.crown-shape", "term:color:dark brown", "mapping:vestiture:fuzzy"):
            self.assertIn(f"`{key}`", md)

    def test_a_turned_down_line_leaves_the_body(self):
        files.write_json(self.run.path / proposal.DECISIONS,
                         {"reject": ["term:color:dark brown", "mapping:vestiture:downy"]})
        body = self.body()
        self.assertNotIn("dark brown", [t["name"] for t in body["terms"]])
        wordings = [m["wording"] for m in body["term_mappings"]]
        self.assertNotIn("downy", wordings)
        # Its mapping goes with the term.
        self.assertNotIn("dark", wordings)
        md = (self.run.path / files.PROPOSAL).read_text()
        self.assertIn("## Turned down", md)

    def test_no_mapping_for_presence_split_or_long_wordings(self):
        from helpers import vocab
        v = vocab()
        self.assertTrue(proposal.mappable("vestiture", "fuzzy", v))
        self.assertFalse(proposal.mappable("presence", "axillary tufts", v))
        self.assertFalse(proposal.mappable("vestiture", "covered with ... hairs", v))
        self.assertFalse(proposal.mappable("vestiture", "x" * 41, v))

    def test_two_themes_on_one_character_make_it_once(self):
        run = Run([passage("twigs shiny; twigs dull", field="twigs")])
        try:
            shiny, dull = sorted(run.clauses.values(), key=lambda c: c["clause_id"])

            def item(theme, word):
                return {"kind": "no_character", "theme": theme, "wording": word, "proposal": {
                    "character": {"key": "twig.finish", "label": "twig finish", "part": "twig", "property": "finish"},
                    "property": {"name": "finish", "kind": "categorical"}, "values": [term(word)]}}

            run.map(mapping(shiny, item("twig shine", "shiny")), mapping(dull, item("twig finish", "dull")))
            proposal.build(run.path, "t")
            body = files.read_json(run.path / files.VOCABULARY_BODY)
            self.assertEqual([c["key"] for c in body["characters"]], ["twig.finish"])
            self.assertEqual([p["name"] for p in body["properties"]], ["finish"])
            self.assertEqual(sorted(t["name"] for t in body["terms"]), ["dull", "shiny"])
        finally:
            run.close()

    def test_a_wording_read_two_ways_gets_no_mapping(self):
        run = Run([passage("twigs fuzzy", field="twigs"), passage("twigs fuzzy", field="twigs", species="rubra")])
        try:
            alba, rubra = sorted(run.clauses.values(), key=lambda c: c["clause_id"])
            run.map(mapping(alba, char_item("twig.vestiture", term("tomentose", "fuzzy"))),
                    mapping(rubra, char_item("twig.vestiture", term("pubescent", "fuzzy"))))
            proposal.build(run.path, "t")
            body = files.read_json(run.path / files.VOCABULARY_BODY)
            self.assertNotIn("term_mappings", body)
            md = (run.path / files.PROPOSAL).read_text()
            self.assertIn("## Wordings read more than one way (1)", md)
        finally:
            run.close()

if __name__ == "__main__":
    unittest.main()
