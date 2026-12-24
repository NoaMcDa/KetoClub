"""A signed-in person's own history, kept so that it follows them to another
device (architecture.md D104, #658).

* :mod:`app.history.items` is the shape of one thing a person kept, and the
  rule that merges two devices' changes.
* :mod:`app.history.repository` keeps one record per account, on either store.
* :mod:`app.history.access` decides who may sync, and how long a copy stays.

``app.routers.history`` serves them, off unless ``HISTORY_SYNC`` is true.
"""
