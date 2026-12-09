"""Ingest adapters: each turns one form of source into passages.

A passage is one stretch of a source's text about one species:

    {"passage_id": "site:2:nigra:leaves", "adapter": "site", "source_id": 2,
     "source": "Oaks of the World", "config": "oaks-of-the-world",
     "species": "nigra", "field": "leaves", "text": "...verbatim...",
     "locator": {"url": "...", "field": "leaves"}}

Adapter (b), the claims' words, adds "claim": {"id": 232, "character":
"acorn.nut.length"}: the existing claim the passage is the words of.

To add an adapter: write a module here with NAME, HELP, add_arguments(parser)
and ingest(args, run) returning (passages, ledger event), and list it in
ADAPTERS. Everything after ingest is the same for every adapter.
"""
from . import claim_words, plain_text, sections, site_text

ADAPTERS = {m.NAME: m for m in (site_text, claim_words, plain_text, sections)}
