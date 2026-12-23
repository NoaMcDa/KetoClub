"""Where the backend keeps what it keeps (D47, D84).

``base`` holds the repository interfaces and the map's pure shapes,
``geohash`` the cells, and ``firestore_store`` implements the interfaces over
``documents``: Firestore, or a stand-in in memory.
``factory.build_store`` picks which by ``STORE_IN_MEMORY``.
This package's ``__init__`` imports nothing, so ``app.services`` modules can
import ``app.store.base`` without pulling an implementation in.
"""
