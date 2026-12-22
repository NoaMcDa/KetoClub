"""The fact-extractor bake-off (D64, proposed): which paid model reads dish
facts best and cheapest.

A person-run measuring tool, not part of the server: no route, service or
setting imports it, and it runs only from ``tools/fact_bakeoff.py`` on the
owner's own computer, with her dishes and her keys. It is the one place in
the backend that may name a model provider; ``tests/test_no_gemini.py``
allows exactly this package and that tool.

* :mod:`~app.facts_bakeoff.prices` reads the dated price table
  (``prices.json``), the only place a price is written.
* :mod:`~app.facts_bakeoff.schema` reads the fact record's JSON Schema from
  ``app/facts/`` at run time, validates an answer against it and builds the
  simpler schema a provider's structured-output mode accepts.
* :mod:`~app.facts_bakeoff.dishes` reads the dishes and the approved truth,
  and plans one request per menu.
* :mod:`~app.facts_bakeoff.prompt` holds the system prompt (``prompt.md``)
  and writes a menu's dishes as the user message.
* :mod:`~app.facts_bakeoff.providers` builds and sends one request to one of
  three kinds of API over ``httpx`` and reads the billed tokens.
* :mod:`~app.facts_bakeoff.parse` turns a reply into one answer per dish,
  counting every invalid and missing one.
* :mod:`~app.facts_bakeoff.score`, :mod:`~app.facts_bakeoff.cost` and
  :mod:`~app.facts_bakeoff.report` score the answers and write the report.
* :mod:`~app.facts_bakeoff.run` and :mod:`~app.facts_bakeoff.cli` drive it.

No key is ever written or printed: keys are read from the environment when
a request is sent and nowhere else.
"""
