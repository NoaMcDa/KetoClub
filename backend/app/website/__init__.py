"""The website menu source's pure core: the only reader there is (D19, D73).

It began as a port of the app's own reader (D25, #326), which D73 deleted, so
"Dart" in a comment here names the behaviour it was written to match and not
code to keep in step. Its cases are ``tests/fixtures/website/``; its words
are the ``website`` section of ``app/keto/vocabulary.json``. It holds the
HTML readings
(:mod:`app.website.html`), the schema.org reader (:mod:`app.website.json_ld`),
the menu locator (:mod:`app.website.locator`) and the pure decision steps
(:mod:`app.website.adapter`).

This package is **pure**, like :mod:`app.keto`: it reads values and returns
values. Nothing in it may import ``fastapi``, ``starlette``, ``httpx`` or
``sqlalchemy``, open a socket, read the clock or touch the database; the
route that fetches pages hands each fetched page in and acts on the answer.
"""
