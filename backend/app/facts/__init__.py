"""Dish facts and diet profiles: the reference rules (D64, proposed).

**Proposed, not approved by the owner.** ``docs/DIET_PROFILES.md`` is the
specification; this package is its executable form, and the two are held
together by the unit table in ``tests/test_diet_profiles_table.py``.

A *fact record* says what is true of one menu dish whatever the diner eats:
the role each of thirteen ingredient groups plays in it, the kind of dairy,
a protein level, how much carbohydrate stays once everything removable is
taken away, and Keton's carbohydrate facts and flags. A *diet profile* is a
short rule over that record, so a new dietary preference needs no new model.

This is version 2 of the record, revised after the research in
``docs/DIET_RESEARCH.md``: ``carb_load``, ``dairy_kind``, the ``gelatin``
group, ``ingredient_flags`` and the notes that go with a verdict are new.

* :mod:`app.facts.names` holds the names: groups, roles, profiles,
  verdicts, notes, and each avoidance profile's avoid-set.
* :mod:`app.facts.record` holds :class:`~app.facts.record.DishFacts` and the
  validator of a record against ``dish_facts.schema.json`` and the rules
  the schema cannot say.
* :mod:`app.facts.profiles` holds :func:`~app.facts.profiles.verdict`,
  :func:`~app.facts.profiles.combined_verdict` and
  :func:`~app.facts.profiles.waiter_actions`.

Nothing serves this package yet: no route, service or tool imports it.

This package is **pure**, like ``app.keto`` and ``app.model``: it imports no
web framework, HTTP client or database code, opens no socket and reads no
clock. Keto is not re-implemented here: it is
:func:`app.model.decision.derive`, the owner's tree, called as it is.
"""
