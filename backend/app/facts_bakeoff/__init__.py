"""The fact-extractor bake-off (D64): which paid model reads dish
facts best and cheapest.

A person-run measuring tool, not part of the server: no route, service or
setting imports it, and it runs only from ``tools/fact_bakeoff.py`` on the
owner's own computer, with her dishes and her keys. What it sends and how it
reads an answer is :mod:`app.facts_model`, shared with the server's own
extractor, so it measures the request the server would send.

* :mod:`~app.facts_bakeoff.dishes` reads the dishes and the approved truth,
  and plans one request per menu.
* :mod:`~app.facts_bakeoff.score`, :mod:`~app.facts_bakeoff.cost` and
  :mod:`~app.facts_bakeoff.report` score the answers and write the report.
* :mod:`~app.facts_bakeoff.run` and :mod:`~app.facts_bakeoff.cli` drive it.

No key is ever written or printed: keys are read from the environment when
a request is sent and nowhere else.
"""
