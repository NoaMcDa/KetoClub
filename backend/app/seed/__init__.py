"""Seeding the map from restaurants' own websites (D49, #674).

A person-run tool, never imported by the server: ``tools/seed_from_websites.py``
is its command line and ``docs/SEED_FROM_WEBSITES.md`` its guide. Four steps,
each writing into one work folder that git ignores:

1. **list** (:mod:`app.seed.sources`, :mod:`app.seed.candidates`): Tel Aviv
   restaurants, cafés and fast-food places that name a website, from
   OpenStreetMap (Overpass) and Overture Maps' places, deduplicated by name
   and distance. A website on Wolt, 10bis, Tabit or Ontopo, or one that is
   not the restaurant's own (a social profile, a listing site), is skipped
   before anything is fetched.
2. **read** (:mod:`app.seed.reader`, :mod:`app.seed.polite`): each distinct
   website read once by the backend's own ``POST /v1/website-menu`` route,
   run in this process (the D19 reader, its PDF path and Keton), with one
   request every few seconds per site, robots.txt honoured and an honest
   User-Agent.
3. **report** (:mod:`app.seed.report`): a CSV the owner marks and a short
   HTML page.
4. **approve** (:mod:`app.seed.approve`): the rows the owner marked
   ``approve=yes`` uploaded through ``POST /v1/menus`` with their place,
   marked as added by KetoClub.
"""
