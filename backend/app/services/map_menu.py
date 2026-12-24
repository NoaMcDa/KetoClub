"""The stored menu that a request's menu is, if it is one (D64, D105)."""

from typing import get_args

from app.keto.models import Menu, to_json
from app.schemas import MenuStoreSource
from app.store.base import (
    PLACE_KEY_PREFIX,
    Store,
    StoredMenuRecord,
    same_dishes,
)


async def stored_menu(
    store: Store, source: str, platform_id: str
) -> StoredMenuRecord | None:
    """The stored menu a request's venue names. A menu keyed by its place
    may be stored under the other source than the map opened it by."""
    others = (
        [other for other in get_args(MenuStoreSource) if other != source]
        if platform_id.startswith(PLACE_KEY_PREFIX)
        else []
    )
    for candidate in (source, *others):
        found = await store.menus.get(candidate, platform_id)
        if found is not None:
            return found
    return None


async def is_on_the_map(store: Store, menu: Menu) -> bool:
    """Whether ``menu`` is the one the map shows for its venue, with the very
    same dishes: a request that only names a restaurant proves nothing."""
    ref = menu.venue_ref
    stored = await stored_menu(store, ref.source, ref.platform_id)
    return (
        stored is not None
        and stored.located
        and same_dishes(stored.menu_json, to_json(menu))
    )
