"""A stand-in for the server's own engine in the menu-store tests (D55).

``POST /v1/menus`` stores the server's own analysis of a menu, never the
one an upload carries (#704, ``app.services.store_analysis``). The tests
whose subject is the store or the map, not the engine, put a
:class:`StandInEngine` in ``app.state.store_analysis``: it answers each
menu with the analysis a test said the server's engine gives that menu,
looked up by the menu's ``venueRef``, or with none. A test that uploads
"honestly" tells it the analysis it sends (:func:`judge_honestly`), so the
store keeps what it would keep if the app's analysis had come from this
server, as it does. ``tests/test_store_analysis.py`` tests the real engine.
"""

from typing import Any

from fastapi.testclient import TestClient

from app.keto.models import Menu, MenuAnalysed
from app.services.classify import ClassifyContext


class StandInEngine:
    """The server's engine, as a test says it judges each menu."""

    def __init__(self) -> None:
        self._analyses: dict[tuple[str, str], Any] = {}
        self.asked = 0
        """How many menus the route asked it about."""

    def judges(self, menu: Any, analysis: Any) -> None:
        """From now on, ``menu`` (by its ``venueRef``) is judged as
        ``analysis``, read as a ``MenuAnalysed`` when asked; ``None`` means
        the engine has no analysis that counts. A menu with no readable
        ``venueRef`` is left alone: such a body is a 422 before any engine
        is asked."""
        if not isinstance(menu, dict):
            return
        ref = menu.get("venueRef")
        if not isinstance(ref, dict):
            return
        key = (str(ref.get("source")), str(ref.get("platformId")))
        if analysis is None:
            self._analyses.pop(key, None)
        else:
            self._analyses[key] = analysis

    async def __call__(
        self, menu: Menu, context: ClassifyContext
    ) -> MenuAnalysed | None:
        self.asked += 1
        raw = self._analyses.get((menu.venue_ref.source, menu.venue_ref.platform_id))
        return None if raw is None else MenuAnalysed.model_validate(raw)


def stand_in_engine(client: TestClient) -> StandInEngine:
    """A fresh :class:`StandInEngine` in ``client``'s app, returned."""
    engine = StandInEngine()
    client.app.state.store_analysis = engine  # type: ignore[attr-defined]
    return engine


def judge_honestly(client: TestClient, body: Any) -> None:
    """When ``client``'s app has a :class:`StandInEngine`, have it judge
    ``body``'s menu as ``body``'s analysis: the upload is an honest one."""
    engine = client.app.state.store_analysis  # type: ignore[attr-defined]
    if isinstance(engine, StandInEngine) and isinstance(body, dict):
        engine.judges(body.get("menu"), body.get("analysis"))
