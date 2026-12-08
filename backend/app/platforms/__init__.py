"""Platform mappers (architecture.md D25, #323).

Pure functions from a platform's raw JSON to the wire models of
``app.keto.models``: no I/O, no clock, no logging, and none of them raises
on a malformed payload (the shapes a mapper does not know answer ``None``,
the Python twin of Dart's ``platformChanged``). Each module mirrors one Dart
mapper line by line, quirks included:

* ``wolt_menu`` mirrors ``WoltMenuMapper`` (``lib/services/menu/wolt/``);
* ``tenbis_menu`` mirrors ``TenBisMenuMapper`` (``lib/services/menu/tenbis/``).

No route uses them since D38: the server fetches no Wolt or 10bis menu. They
stay because Keton's tooling (``tools/model_eval.py``, ``tools/model_bench.py``)
maps Wolt payloads with them, and the dish-input parity tests prove that a
menu a phone mapped and sent to ``/v1/classify`` is read as training read it.

``_dart`` holds the few Dart runtime behaviours they share (``num`` checks,
``toString`` of a number, ``String.hashCode``).
"""
