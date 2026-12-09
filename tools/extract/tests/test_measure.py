import unittest

import helpers  # noqa: F401  (puts oakextract on the path)
from oakextract import measure

LENGTH = {"key": "leaf.length", "property_kind": "measure", "unit": "cm"}
COUNT = {"key": "leaf.teeth-per-side", "property_kind": "count", "unit": None}
COVERAGE = {"key": "acorn.cup.coverage", "property_kind": "measure", "unit": "fraction"}
NO_UNIT = {"key": "x.length", "property_kind": "measure", "unit": None}


def one(text, character=LENGTH, default_unit=None):
    ms, error = measure.parse(text)
    if error:
        return None, error
    return measure.fit(ms[0], character, default_unit)


class AppNotation(unittest.TestCase):
    """The cases Oaks.Claims.parse_measure/2 reads, read the same way."""

    def test_full_range(self):
        self.assertEqual(one("(2)3–4(5)")[0], {"abs_min": 2, "min": 3, "max": 4, "abs_max": 5, "unit": "cm"})

    def test_hyphen_en_and_em_dash(self):
        for text in ("3-4 cm", "3–4 cm", "3—4 cm", "3 - 4 cm"):
            self.assertEqual(one(text)[0], {"min": 3, "max": 4, "unit": "cm"}, text)

    def test_single_number_is_min_and_max(self):
        self.assertEqual(one("9")[0], {"min": 9, "max": 9, "unit": "cm"})

    def test_to_is_a_max_alone(self):
        self.assertEqual(one("to 5 cm")[0], {"max": 5, "unit": "cm"})
        self.assertEqual(one("to 5 (7) mm")[0], {"max": 5, "abs_max": 7, "unit": "mm"})

    def test_decimals(self):
        self.assertEqual(one("2.5-3.75 cm")[0], {"min": 2.5, "max": 3.75, "unit": "cm"})

    def test_abs_max_after_a_single_number(self):
        self.assertEqual(one("9(12)")[0], {"min": 9, "max": 9, "abs_max": 12, "unit": "cm"})

    def test_out_of_order_is_refused(self):
        self.assertEqual(one("4-3 cm"), (None, "must be in order: abs min, min, max, abs max"))
        self.assertEqual(one("(5)3-4")[1], "must be in order: abs min, min, max, abs max")
        self.assertEqual(one("3-4(2)")[1], "must be in order: abs min, min, max, abs max")

    def test_not_a_measure(self):
        self.assertIn("isn't a measure", one("rather long")[1])
        self.assertIn("isn't a measure", one("3-4 cm long and wide")[1])

    def test_unit_defaults_to_the_characters(self):
        self.assertEqual(one("3-4")[0]["unit"], "cm")

    def test_a_written_unit_wins(self):
        self.assertEqual(one("3-4 mm")[0]["unit"], "mm")

    def test_unit_must_be_known(self):
        self.assertEqual(one("3-4 dm")[1], "the unit must be one of mm, cm, m, in, ft, fraction")

    def test_measure_without_any_unit(self):
        self.assertEqual(one("3-4", NO_UNIT)[1], "needs a unit: one of mm, cm, m, in, ft, fraction")

    def test_count_takes_whole_numbers_and_no_unit(self):
        self.assertEqual(one("(5)7-9(11)", COUNT)[0], {"abs_min": 5, "min": 7, "max": 9, "abs_max": 11})
        self.assertEqual(one("7.5-9", COUNT)[1], "a count is in whole numbers")
        self.assertEqual(one("7-9 cm", COUNT)[1], "a count has no unit")


class SourceNotation(unittest.TestCase):
    """What sources write beyond the app's notation."""

    def test_two_dimensions_are_length_and_width(self):
        ms, error = measure.parse("12-18 x 6-9 cm")
        self.assertIsNone(error)
        self.assertEqual([(m["min"], m["max"], m["unit"]) for m in ms], [(12, 18, "cm"), (6, 9, "cm")])

    def test_two_dimensions_with_a_times_sign_and_abs_max(self):
        ms, _ = measure.parse("10-15 (30) × 5-13 mm")
        self.assertEqual(ms[0]["abs_max"], 30)
        self.assertEqual(ms[0]["unit"], "mm")

    def test_inch_and_foot_marks_and_fractions(self):
        self.assertEqual(one('6 1/2"')[0], {"min": 6.5, "max": 6.5, "unit": "in"})
        self.assertEqual(one('3/4"')[0], {"min": 0.75, "max": 0.75, "unit": "in"})
        self.assertEqual(one("60'")[0], {"min": 60, "max": 60, "unit": "ft"})
        self.assertEqual(one("2-3 inches")[0], {"min": 2, "max": 3, "unit": "in"})

    def test_a_bare_fraction_is_a_fraction_on_a_fraction_character(self):
        self.assertEqual(one("1/4-1/3", COVERAGE)[0], {"min": 0.25, "max": 0.3333, "unit": "fraction"})
        self.assertEqual(one("1/4 or less", COVERAGE)[0], {"max": 0.25, "unit": "fraction"})

    def test_a_bare_fraction_on_a_length_needs_a_unit(self):
        self.assertIn("needs a unit", one("1/2", LENGTH)[1])

    def test_the_source_default_unit(self):
        self.assertEqual(one("3", LENGTH, default_unit="in")[0]["unit"], "in")

    def test_flora_of_north_america_bounds(self):
        self.assertEqual(one("(2-)3-5(-6) cm")[0], {"abs_min": 2, "min": 3, "max": 5, "abs_max": 6, "unit": "cm"})

    def test_up_to(self):
        self.assertEqual(one("up to 30 m")[0], {"max": 30, "unit": "m"})

    def test_describe(self):
        self.assertEqual(measure.describe({"abs_min": 2, "min": 3, "max": 4, "abs_max": 5, "unit": "cm"}),
                         "(2)3-4(5) cm")
        self.assertEqual(measure.describe({"max": 5, "unit": "cm"}), "to 5 cm")
        self.assertEqual(measure.describe({"min": 9, "max": 9}), "9")


if __name__ == "__main__":
    unittest.main()
