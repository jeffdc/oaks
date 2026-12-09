import argparse
import json
import sqlite3
import tempfile
import unittest
from pathlib import Path

import helpers  # noqa: F401
from oakextract.adapters import claim_words, plain_text, sections, site_text
from oakextract.files import UsageError


def make_db(path):
    con = sqlite3.connect(path)
    con.executescript(
        """
        create table sources (id integer primary key, name text, kind text);
        create table species (id integer primary key, scientific_name text);
        create table characters (id integer primary key, key text);
        create table species_sources (id integer primary key, species_id int, source_id int, range text,
          growth_habit text, leaves text, flowers text, fruits text, bark text, twigs text, buds text,
          hardiness_habitat text, miscellaneous text, url text);
        create table claims (id integer primary key, source_id int, species_id int, kind text, character_id int,
          value_as_written text, page text, url text);
        create table claim_values (id integer primary key, claim_id int);
        create table sections (id integer primary key, source_id int, species_id int, text text,
          position int, agent_text boolean);
        create table section_tags (id integer primary key, section_id int, tag text);
        insert into sources values (2, 'Invented World', 'website'), (3, 'Oak Compendium', 'oak_compendium'),
          (6, 'Invented Guide', 'book'), (7, 'Field notes', 'jeff_research');
        insert into sections values (20, 3, 1, 'Twigs thin. Buds fuzzy.', 1, 0), (21, 3, 1, 'East and south.', 0, 0),
          (22, 3, 1, 'Agent words.', 2, 1), (23, 3, 3, 'Leaf thin.', 0, 0), (24, 3, 1, 'Named for x.', 3, 0);
        insert into section_tags (section_id, tag) values (20, 'twigs'), (21, 'range'), (22, 'leaves'),
          (23, 'leaves'), (24, 'miscellaneous');
        insert into species values (1, 'alba'), (2, 'rubra'), (3, 'nigra');
        insert into characters values (1, 'twig.color');
        insert into species_sources (species_id, source_id, range, leaves, bark, miscellaneous, url) values
          (1, 2, 'east', 'leaf thick; base cuneate', null, 'named after x', 'https://example.org/alba'),
          (3, 2, null, 'leaf thin', null, null, null);
        insert into claims values (10, 6, 1, 'trait', 1, 'gray, hairless', null, null),
          (11, 6, 1, 'trait', 1, 'gray', null, null), (12, 3, 1, 'trait', 1, 'brown', null, null),
          (13, 6, 3, 'trait', 1, 'red', null, null);
        insert into claim_values values (1, 11);
        """
    )
    con.commit()
    con.close()


class Adapters(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.dir = Path(self.tmp.name)
        self.db = str(self.dir / "copy.db")
        make_db(self.db)
        self.run = {"species": ["alba", "rubra"]}

    def tearDown(self):
        self.tmp.cleanup()

    def args(self, **kw):
        return argparse.Namespace(**({"db": self.db, "config": None} | kw))

    def test_site_text_skips_range_and_miscellaneous(self):
        passages, event = site_text.ingest(self.args(source=2, overlay=None, include_miscellaneous=False), self.run)
        self.assertEqual([p["field"] for p in passages], ["leaves"])
        p = passages[0]
        self.assertEqual(p["passage_id"], "site:2:alba:leaves")
        self.assertEqual(p["locator"], {"field": "leaves", "url": "https://example.org/alba"})
        self.assertEqual(event["passages"], 1)

    def test_site_text_can_include_miscellaneous(self):
        passages, _ = site_text.ingest(self.args(source=2, overlay=None, include_miscellaneous=True), self.run)
        self.assertEqual(sorted(p["field"] for p in passages), ["leaves", "miscellaneous"])

    def test_site_text_overlay_is_read_as_applied_and_recorded(self):
        body = {"species_sources": [{"$find": {"species_id": {"$find": {"scientific_name": "alba"}},
                                               "source_id": 2}, "bark": "bark gray;"}]}
        overlay = self.dir / "overlay.json"
        overlay.write_text(json.dumps(body))
        passages, event = site_text.ingest(
            self.args(source=2, overlay=str(overlay), include_miscellaneous=False), self.run
        )
        bark = next(p for p in passages if p["field"] == "bark")
        self.assertEqual(bark["text"], "bark gray;")
        self.assertTrue(bark["locator"]["overlay"])
        self.assertEqual(event["overlay"]["passages_from_overlay"], 1)
        self.assertEqual(len(event["overlay"]["sha256"]), 64)

    def test_claims_words_only_claims_without_values_and_never_oak_compendium(self):
        passages, _ = claim_words.ingest(self.args(source=None, config="spreadsheet-cells"), self.run)
        self.assertEqual([p["passage_id"] for p in passages], ["claim:10"])
        self.assertEqual(passages[0]["claim"], {"id": 10, "character": "twig.color"})
        self.assertEqual(passages[0]["field"], "twig.color")
        with self.assertRaises(UsageError):
            claim_words.ingest(self.args(source=3, config="spreadsheet-cells"), self.run)

    def test_sections_reads_only_jeffs_words_as_his_research_source(self):
        passages, event = sections.ingest(
            self.args(as_source=7, config="jeff-sections", include_miscellaneous=False), self.run)
        self.assertEqual([(p["passage_id"], p["field"], p["source_id"]) for p in passages],
                         [("section:20", "twigs", 7)])
        self.assertEqual(passages[0]["text"], "Twigs thin. Buds fuzzy.")
        self.assertEqual(event["skipped_sections"], 2)
        passages, _ = sections.ingest(
            self.args(as_source=7, config="jeff-sections", include_miscellaneous=True), self.run)
        self.assertEqual([p["field"] for p in passages], ["twigs", "miscellaneous"])

    def test_sections_refuses_a_source_that_isnt_jeffs_research(self):
        with self.assertRaises(UsageError):
            sections.ingest(self.args(as_source=6, config="jeff-sections", include_miscellaneous=False), self.run)

    def test_plain_text_format(self):
        meta, sections = plain_text.parse(
            "---\nsource: Invented Guide\nconfig: sibley\n---\n% a comment\n# Quercus alba\nsome general words\n"
            "## Leaves | p. 12\n- 4\"\n- base pointed\n## bark\nGray.\n# rubra\n## twigs | https://example.org\nred\n"
        )
        self.assertEqual(meta, {"source": "Invented Guide", "config": "sibley"})
        self.assertEqual(sections, [
            ("alba", "general", None, "some general words"),
            ("alba", "leaves", "p. 12", "- 4\"\n- base pointed"),
            ("alba", "bark", None, "Gray."),
            ("rubra", "twigs", "https://example.org", "red"),
        ])

    def test_plain_text_ingest(self):
        f = self.dir / "book.txt"
        f.write_text("---\nsource: 6\n---\n# alba\n## leaves | p. 12\nthick\n# nigra\n## leaves\nthin\n")
        passages, event = plain_text.ingest(argparse.Namespace(db=self.db, file=str(f), config=None), self.run)
        self.assertEqual([p["passage_id"] for p in passages], ["text:6:alba:leaves:1"])
        self.assertEqual(passages[0]["locator"]["page"], "p. 12")
        self.assertEqual(event["species_not_in_run"], ["nigra"])

    def test_plain_text_errors(self):
        with self.assertRaises(UsageError):
            plain_text.parse("## leaves\nthick\n")
        f = self.dir / "bad.txt"
        f.write_text("---\nsource: 6\n---\n# alboides\n## leaves\nthick\n")
        with self.assertRaises(UsageError):
            plain_text.ingest(argparse.Namespace(db=self.db, file=str(f), config=None), self.run)


if __name__ == "__main__":
    unittest.main()
