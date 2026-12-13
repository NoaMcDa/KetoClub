"""Where the backend keeps what it keeps (D47).

``base`` holds the repository interfaces and the map's pure shapes,
``geohash`` the cells; ``sql`` and ``firestore_store`` implement the
interfaces, and ``factory.build_store`` picks one by ``STORE_BACKEND``.
This package's ``__init__`` imports nothing, so ``app.services`` modules can
import ``app.store.base`` without pulling an implementation in.
"""
