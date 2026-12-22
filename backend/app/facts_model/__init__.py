"""Asking a paid model for dish facts (D64): what the server's extractor and
the bake-off share.

``POST /v1/facts`` (``app.services.facts_extract``) sends a menu's dishes to
the one model ``FACTS_MODEL`` names; the bake-off (``app.facts_bakeoff``), a
tool a person runs, sends the same request to several and measures them. Both
use this package, so the model is chosen on exactly what the server sends:

* :mod:`~app.facts_model.prices` reads the dated price table
  (``prices.json``), the only place a price, a model id or the name of a
  key's environment variable is written.
* :mod:`~app.facts_model.schema` reads the fact record's JSON Schema from
  ``app/facts/`` and builds the simpler schema a provider's
  structured-output mode accepts.
* :mod:`~app.facts_model.prompt` holds the instructions (``prompt.md``) and
  writes dishes as the user message.
* :mod:`~app.facts_model.providers` builds and sends one request to one of
  three kinds of API over ``httpx`` and reads the billed tokens.
* :mod:`~app.facts_model.parse` turns a reply into one answer per dish asked
  about, and drops every id that was not asked.
* :mod:`~app.facts_model.cost` prices a request, before and after.

**This is the one package of the server that may name a model provider.** The
owner removed every language model on 2026-12-02 (#557, D32) and decided on
2026-12-22 that a paid model, picked by measurement, reads the facts Keton
does not know. ``tests/test_no_gemini.py`` and the app's
``no_language_model_test.dart`` allow exactly this folder and guard the rest.

No key is ever written, returned or logged: a key is read from the
environment when a request is sent and nowhere else.
"""
