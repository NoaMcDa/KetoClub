"""Dish facts and diet profiles: the reference rules (D64).

The owner decided the rules on 2026-12-22; ``POST /v1/facts`` fills the
record with a paid model when ``FACTS_ENGINE`` is on (off by default).
``docs/DIET_PROFILES.md`` is the specification; this package is its
executable form, and the two are held together by the unit table in
``tests/test_diet_profiles_table.py``.

A *fact record* says what is true of one menu dish whatever the diner eats:
the role each of fourteen ingredient groups plays in it, the kind of dairy
and of added sugar, a protein level, how much carbohydrate stays once
everything removable is taken away, and Keton's carbohydrate facts and
flags. A *diet profile* is a
short rule over that record, so a new dietary preference needs no new model.

This is version 3 of the record. Version 2 followed the research in
``docs/DIET_RESEARCH.md``; version 3 follows the owner's answers: the
``shellfish`` group, ``sugar_kind``, the ``low_lactose`` dairy kind and the
``lactose_free`` and ``no_shellfish`` profiles are new, and the rennet flag
and its note are gone.

* :mod:`app.facts.names` holds the names: groups, roles, profiles,
  verdicts, notes, and each avoidance profile's avoid-set.
* :mod:`app.facts.record` holds :class:`~app.facts.record.DishFacts` and the
  validator of a record against ``dish_facts.schema.json`` and the rules
  the schema cannot say.
* :mod:`app.facts.repair` holds what the server mends in a model's record
  before it trusts it, and what it then still refuses.
* :mod:`app.facts.reading` holds the order of the steps below: a repaired
  record goes through what the menu says, the bread rule and the table.
* :mod:`app.facts.menu_words` holds how the words of a menu are searched: the
  marks ("vegan", "gluten-free"), the offers, and what is only beside a dish.
* :mod:`app.facts.menu_says` corrects a record from the menu's own words (D80).
* :mod:`app.facts.bread` holds the owner's bread rule (D80).
* :mod:`app.facts.by_kind` holds what the kind of a dish settles: cheese and egg as
  protein, starters, usual milk, and a pizza named for its meat (D96).
* :mod:`app.facts.sauces` says which sauces are asked about sugar (D98).
* :mod:`app.facts.dish_table` holds what such a dish usually hides and its
  menu does not write (D77).
* :mod:`app.facts.doubts` turns what the reader was not sure of into a question
  (D90).
  Between them these steps add the five keys of a record that no model is
  asked for (D78, D80).
* :mod:`app.facts.profiles` holds :func:`~app.facts.profiles.verdict`,
  :func:`~app.facts.profiles.combined_verdict` and
  :func:`~app.facts.profiles.waiter_actions`.

The server reads a menu into records and answers no verdict of its own: the
app turns the records into verdicts with its port of these rules.

This package is **pure**, like ``app.keto`` and ``app.model``: it imports no
web framework, HTTP client or database code, opens no socket and reads no
clock. Keto is not re-implemented here: it is
:func:`app.model.decision.derive`, the owner's tree, called as it is.
"""
