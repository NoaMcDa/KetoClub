"""The D25 analysis cache's keys: one complete analysis per menu (#333).

A menu's dish text, under one model and one analysis schema version (and
one set of options, for a key that holds them; Keton's holds none, #552), is
classified once and the result serves every caller who asks again, on any
platform: ``backend_plan.md`` section 3.3's "Analysis cache". Only an analysis
that counts (``counts_as_analysis``: Keton's, under its own
``keton-<version>+<copy fingerprint>`` key, D31, #551) is ever written; a
rules fallback never is, so an outage cannot pin the rules' verdicts for a
week. Scans (images) never come here.

The analyses themselves are in the store
(``app.store.base.AnalysisCacheRepository``).
"""

import hashlib
import json

from app.keto.models import AnalysisOptionsSnapshot, Menu


def menu_digest(menu: Menu) -> str:
    """The sha256 hex digest of everything the classifier reads in ``menu``.

    Each category's name, and each dish's id, name, description and option
    groups, in menu order, as compact JSON, in a form no field's own
    punctuation can make two menus read alike. Prices, images and the venue
    are not read by the classifier and are left out, so the same dishes on
    two platforms still share an analysis.

    Not the menu's 32-bit ``fingerprint`` (#464): FNV-1a can be run
    backwards, so a crafted menu with another venue's dish ids and names
    and its own descriptions could be given that venue's fingerprint in
    seconds, and its analysis would then be served for the real menu. The
    fingerprint still addresses a scan (D23); it no longer keys a reuse.
    """
    material = [
        [
            category.name,
            [
                [
                    dish.id,
                    dish.name,
                    dish.description,
                    [[option.name, list(option.values)] for option in dish.options],
                ]
                for dish in category.dishes
            ],
        ]
        for category in menu.categories
    ]
    canonical = json.dumps(material, ensure_ascii=False, separators=(",", ":"))
    return hashlib.sha256(canonical.encode("utf-8")).hexdigest()


def cache_key(
    menu: Menu,
    *,
    model: str,
    schema_version: int,
    options: AnalysisOptionsSnapshot | None,
) -> str:
    """The sha256 hex digest of ``menuDigest|model|schemaVersion|
    netCarbLimitGrams|constraints``, or of ``menuDigest|model|schemaVersion``
    when ``options`` is ``None``.

    ``menuDigest`` is :func:`menu_digest`, so the same dishes are one key
    whichever platform or venue they came from, and different dish text is
    a different key. ``constraints`` is the list as compact JSON, in the
    order given, so no fragment's own punctuation can make two lists read
    alike. ``None`` is Keton's key (#552): the options change no Keton
    verdict (#526), so one row serves every set of them.
    """
    parts = [menu_digest(menu), model, str(schema_version)]
    if options is not None:
        constraints = json.dumps(
            list(options.dietary_constraints),
            ensure_ascii=False,
            separators=(",", ":"),
        )
        parts += [str(options.net_carb_limit_grams), constraints]
    material = "|".join(parts)
    return hashlib.sha256(material.encode("utf-8")).hexdigest()
