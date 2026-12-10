import unittest

from helpers import vocab
from oakextract.vocab import norm, tag


class TermMatching(unittest.TestCase):
    def setUp(self):
        self.vocab = vocab()

    def test_a_term_name(self):
        self.assertEqual(self.vocab.lookup("vestiture", "glabrous"), "glabrous")

    def test_case_hyphens_spaces_and_punctuation_are_ignored(self):
        for w in ("Glabrous", " glabrous. ", "GLABROUS;"):
            self.assertEqual(self.vocab.lookup("vestiture", w), "glabrous", w)
        self.assertEqual(self.vocab.lookup("color", "reddish-brown"), "reddish brown")

    def test_a_term_mapping(self):
        self.assertEqual(self.vocab.lookup("vestiture", "Hairless"), "glabrous")

    def test_a_wording_maps_only_in_its_property(self):
        self.assertIsNone(self.vocab.lookup("color", "hairless"))

    def test_unknown_wording(self):
        self.assertIsNone(self.vocab.lookup("vestiture", "fuzzy"))

    def test_candidates_on_a_part(self):
        self.assertEqual(self.vocab.term_candidates("hairless", "twig"), [("twig.vestiture", "glabrous")])
        self.assertEqual(len(self.vocab.term_candidates("rounded", "leaf")), 2)

    def test_candidates_reach_the_nearest_ancestor_only_when_asked(self):
        self.assertEqual(self.vocab.term_candidates("thick", "leaf.petiole"), [("leaf.texture", "thick")])
        self.assertEqual(self.vocab.term_candidates("thick", "leaf.petiole", ancestors=False), [])

    def test_norm_and_tag(self):
        self.assertEqual(norm("Grey-Brown,"), "grey brown")
        self.assertEqual(tag("  When   Young "), "when young")

    def test_check_value(self):
        v = self.vocab
        length, vest = v.character("leaf.length"), v.character("twig.vestiture")
        self.assertEqual(v.check_value({"term": "fuzzy", "wording": "fuzzy"}, vest)[1:], (None, True))
        self.assertIn("takes a measure", v.check_value({"term": "glabrous", "wording": "x"}, length)[1])
        self.assertIn("takes terms", v.check_value({"measure": {"min": 1}, "wording": "x"}, vest)[1])
        fitted = v.check_value({"measure": {"min": 1, "max": 2}, "wording": "1-2"}, length)[0]
        self.assertEqual(fitted["measure"], {"min": 1, "max": 2, "unit": "cm"})


if __name__ == "__main__":
    unittest.main()
