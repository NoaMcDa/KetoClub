"""Measure which paid model extracts dish facts best and cheapest (D64).

A person-run tool for the owner's own computer, where her approved dishes
and her API keys are. It sends each menu's dishes to the models she names,
checks every answer against ``app/facts/dish_facts.schema.json``, scores
the answers against her approved records and writes what each model cost::

    cd backend
    uv run python tools/fact_bakeoff.py --list-models
    uv run python tools/fact_bakeoff.py --dishes dishes.jsonl \\
        --truth truth.jsonl --models claude-haiku-5-5,gpt-6-luna --dry-run
    uv run python tools/fact_bakeoff.py --dishes dishes.jsonl \\
        --truth truth.jsonl --models claude-haiku-5-5,gpt-6-luna

It spends real money: ``--dry-run`` first, and ``--max-usd`` (default 2.00)
stops the run before the request that could pass it. ``--max-requests``
(default 30) is the most requests a provider ever gets, over every run.
Keys are read from the environment only and are never printed or written.
The server never runs this, and CI never calls a model: the tests mock every
request.

The logic is ``app/facts_bakeoff/``; the guide is ``docs/FACT_BAKEOFF.md``.
"""

import sys

from app.facts_bakeoff.cli import main

if __name__ == "__main__":
    sys.exit(main())
