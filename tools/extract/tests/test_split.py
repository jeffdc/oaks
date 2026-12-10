import unittest

from helpers import cfg, passage, vocab
from oakextract.split import clauses_for, place, split


class Splitter(unittest.TestCase):
    def test_semicolons(self):
        self.assertEqual([c for c, _ in split("leaf thick; base cuneate;", [";"])], ["leaf thick", "base cuneate"])

    def test_nothing_inside_parentheses_is_split(self):
        text = "shape varied (rarely entire; often lobed); apex acute"
        self.assertEqual([c for c, _ in split(text, [";"])],
                         ["shape varied (rarely entire; often lobed)", "apex acute"])

    def test_lines_drop_bullets_and_headings_head_the_lines_under_them(self):
        text = "- 4\"\n- base pointed\n\nOld trees:\n- deeply furrowed\n- dark"
        self.assertEqual(split(text, ["line"]), [("4\"", None), ("base pointed", None),
                                                 ("deeply furrowed", "Old trees"), ("dark", "Old trees")])

    def test_without_line_newlines_are_spaces(self):
        self.assertEqual([c for c, _ in split("leaf\nthick; dull", [";"])], ["leaf thick", "dull"])

    def test_sentences(self):
        text = "Deciduous. Small tree, often 20'. Rare in Q. invented country."
        self.assertEqual([c for c, _ in split(text, ["sentence"])],
                         ["Deciduous", "Small tree, often 20'", "Rare in Q. invented country"])

    def test_empty_and_punctuation_only_pieces_are_dropped(self):
        self.assertEqual([c for c, _ in split("thick;; ; .", [";"])], ["thick"])


class Placing(unittest.TestCase):
    def setUp(self):
        self.vocab, self.cfg = vocab(), cfg()

    def place(self, text, part="leaf"):
        claims, _hints = place(text, part, self.vocab, self.cfg)
        return claims

    def test_subject_then_term(self):
        self.assertEqual(self.place("base cuneate"),
                         [{"character": "leaf.base", "values": [{"term": "cuneate", "wording": "cuneate"}]}])

    def test_a_term_on_the_field_part(self):
        self.assertEqual(self.place("oblong")[0]["character"], "leaf.shape")

    def test_a_term_naming_two_characters_is_left(self):
        self.assertIsNone(self.place("rounded"))

    def test_one_unknown_piece_leaves_the_whole_clause(self):
        claims, hints = place("oblong, wavy", "leaf", self.vocab, self.cfg)
        self.assertIsNone(claims)
        self.assertEqual(hints["matched"][0]["character"], "leaf.shape")

    def test_dimensions_are_length_and_width(self):
        claims = self.place("4-9 x 2-3 cm")
        self.assertEqual([c["character"] for c in claims], ["leaf.length", "leaf.width"])
        self.assertEqual(claims[1]["values"][0]["measure"], {"min": 2, "max": 3, "unit": "cm"})

    def test_a_measure_word_picks_the_property(self):
        claims = self.place("twigs 2-3 mm thick", part="twig")
        self.assertEqual(claims[0]["character"], "twig.diameter")

    def test_a_measure_and_terms_in_one_clause(self):
        claims = self.place("acorn 1-2 cm long, globose or ovoid", part="acorn.nut")
        self.assertEqual(claims[0]["character"], "acorn.nut.length")
        self.assertEqual([v["term"] for v in claims[1]["values"]], ["globose", "ovoid"])

    def test_a_bare_fraction_on_the_cup_is_coverage(self):
        claims = self.place("cup 1/4-1/3", part="acorn.nut")
        self.assertEqual(claims[0]["character"], "acorn.cup.coverage")

    def test_term_mappings_match(self):
        claims = self.place("twigs hairless", part="twig")
        self.assertEqual(claims[0]["values"], [{"term": "glabrous", "wording": "hairless"}])

    def test_case_and_hyphens_match(self):
        claims = self.place("Reddish-Brown", part="twig")
        self.assertEqual(claims[0]["values"][0]["term"], "reddish brown")

    def test_a_range_of_terms(self):
        claims = self.place("gray to brown", part="twig")
        self.assertEqual([v["term"] for v in claims[0]["values"]], ["gray", "brown"])

    def test_qualifiers_become_tags(self):
        claims = self.place("sometimes pubescent beneath")
        self.assertEqual(claims, [{"character": "leaf.lower-surface.vestiture",
                                   "values": [{"term": "pubescent", "wording": "pubescent", "tags": ["sometimes"]}]}])
        claims = self.place("twigs tomentose when young", part="twig")
        self.assertEqual(claims[0]["values"][0]["tags"], ["when young"])

    def test_the_field_part_reaches_its_ancestors(self):
        self.assertEqual(self.place("2 years", part="acorn.nut")[0]["character"], "acorn.maturation")

    def test_a_named_part_does_not(self):
        # "thin" is a leaf texture, but this clause is about the petiole.
        self.assertIsNone(self.place("petiole thin"))

    def test_a_term_repeated_is_one_value(self):
        claims = self.place("glabrous, hairless", part="twig")
        self.assertEqual(len(claims[0]["values"]), 1)


class Clauses(unittest.TestCase):
    def test_records(self):
        out = clauses_for(passage("4-9 x 2-3 cm; leaf margin wavy"), vocab(), cfg())
        self.assertEqual([c["clause_id"] for c in out], ["site:9:alba:leaves#1", "site:9:alba:leaves#2"])
        self.assertEqual([c["status"] for c in out], ["placed", "open"])
        self.assertEqual(out[0]["made_by"], "code")

    def test_a_claims_words_are_read_on_its_characters_part(self):
        p = passage("hairless", field="leaf.petiole.vestiture", claim={"id": 7, "character": "leaf.petiole.vestiture"},
                    pid="claim:7")
        out = clauses_for(p, vocab(), cfg("spreadsheet-cells"))
        self.assertEqual(out[0]["part"], "leaf.petiole")
        self.assertEqual(out[0]["claims"][0]["character"], "leaf.petiole.vestiture")
        self.assertEqual(out[0]["claim"], {"id": 7, "character": "leaf.petiole.vestiture"})

    def test_inches_in_a_source_that_writes_them(self):
        out = clauses_for(passage('- 5 1/2"\n- base cuneate', slug="sibley"), vocab(), cfg("sibley"))
        self.assertEqual(out[0]["claims"][0]["values"][0]["measure"], {"min": 5.5, "max": 5.5, "unit": "in"})


if __name__ == "__main__":
    unittest.main()
