"""``/confirmations``: "I ordered this and it worked", as a count (#656).

* ``POST /confirmations``: ``{"source", "platform_id", "category",
  "dish"}``, one dish of a restaurant on the map that worked for the
  sender. 201 ``{"counted": true, "diners", "restaurant_diners"}`` when it
  counted; 200 with ``"counted": false`` for a repeat from the same install,
  which changes no count. 404 ``restaurantNotFound`` when the store holds no
  such menu on the map (``Store.menus.restaurant``), 404 ``dishNotFound``
  when its menu lists no dish of that category and name, 409
  ``confirmationsFull`` past ``MAX_DISH_COUNTS`` dishes.
* ``GET /confirmations/{source}/{platform_id}``: the restaurant's counts,
  ``{"diners", "dishes": [{"category", "name", "diners"}]}``, most diners
  first; zeros and no dishes when none was confirmed. ``category`` and
  ``name`` are normalised (``app.keto.normaliser.normalise``), the form the
  app's ``dishMemoryKey`` gives its own rows, so the app matches a count to
  its dish whatever ids the menu has now.

A dish is matched by its category and name, normalised, against the stored
menu; counts are kept per restaurant (``app.store.base.restaurant_id``), so
a place's menus under two sources share them.

**Keto alone** (D110). The app sends and reads counts only for a person who
eats keto and nothing else. The body names no preference, so nothing here can
check it.

**No account, and no identifier kept.** The POST is the one route that needs
``X-KetoClub-Install-Id`` (D74). It turns the id into two one-way marks
(``app.confirmations.repository.marks_for``) that make one install count
once, and drops it: never logged, never stored, never answered (D24, D52).
No log line names the restaurant or the dish either. The GET reads no id.

The POST is a write: it refuses an ``Authorization`` header, reads its body
under ``QUERY_MAX_BODY_BYTES`` (413 ``payloadTooLarge``, #689), and under
``APP_CHECK_MODE=enforce-writes`` needs an App Check token (D52, 401
``appCheckRequired``). It spends the server-wide write cap, as a write with
no account (429 ``storeRateLimited``, D74).
"""

import logging
from collections.abc import Mapping
from typing import Annotated, Any

from fastapi import APIRouter, Depends, Path, Request, Response, status
from pydantic import BaseModel, ConfigDict, StringConstraints

from app.confirmations.repository import (
    MAX_TEXT_LENGTH,
    ConfirmationRepository,
    ConfirmationsFullError,
    RestaurantMissingError,
    marks_for,
)
from app.errors import BackendError
from app.keto.normaliser import normalise
from app.schemas import (
    MENU_STORE_MAX_PLATFORM_ID,
    ErrorResponse,
    MenuStoreSource,
    PlatformId,
)
from app.services import menu_store
from app.services.app_check import check_app_check
from app.services.auth import reject_authorization
from app.services.install_id import require_install_id
from app.services.request_body import json_body_openapi, parse_body, read_query_body
from app.services.write_cap import StoreWriteCap
from app.store.base import Store, restaurant_id

router = APIRouter(dependencies=[Depends(reject_authorization)])

logger = logging.getLogger("ketoclub.confirmations")

DishText = Annotated[str, StringConstraints(min_length=1, max_length=MAX_TEXT_LENGTH)]


class ConfirmationRequest(BaseModel):
    """The body of ``POST /confirmations``: the menu's key in the shared
    store, and the dish as the menu prints it. Nothing names the sender."""

    model_config = ConfigDict(extra="forbid")

    source: MenuStoreSource
    platform_id: PlatformId
    category: DishText
    dish: DishText


class ConfirmationResponse(BaseModel):
    """What one confirmation did, and the counts after it."""

    counted: bool
    diners: int
    restaurant_diners: int


class DishCountResponse(BaseModel):
    """One confirmed dish: its normalised category and name, and how many
    diners it worked for."""

    category: str
    name: str
    diners: int


class ConfirmationsResponse(BaseModel):
    """A restaurant's counts."""

    diners: int
    dishes: list[DishCountResponse]


_ERRORS: dict[int | str, dict[str, Any]] = {
    status_code: {"model": ErrorResponse}
    for status_code in (400, 401, 404, 409, 413, 422, 429, 503)
}


def dish_keys(menu: Mapping[str, Any]) -> set[tuple[str, str]]:
    """Every ``(category, name)`` of a stored menu's dishes, normalised.

    Read leniently: the stored menu passed the Dart wire model when it was
    uploaded, but a category or dish that does not read here is skipped
    rather than failing the confirmation."""
    keys: set[tuple[str, str]] = set()
    categories = menu.get("categories")
    if not isinstance(categories, list):
        return keys
    for category in categories:
        if not isinstance(category, dict):
            continue
        heading = category.get("name")
        dishes = category.get("dishes")
        if not isinstance(heading, str) or not isinstance(dishes, list):
            continue
        for dish in dishes:
            name = dish.get("name") if isinstance(dish, dict) else None
            if isinstance(name, str):
                keys.add((normalise(heading), normalise(name)))
    return keys


def _confirmations(request: Request) -> ConfirmationRepository:
    repository: ConfirmationRepository = request.app.state.confirmations
    return repository


@router.post(
    "/confirmations",
    response_model=ConfirmationResponse,
    status_code=status.HTTP_201_CREATED,
    dependencies=[Depends(check_app_check)],
    responses={
        status.HTTP_200_OK: {
            "model": ConfirmationResponse,
            "description": "A repeat from the same install: nothing counted",
        },
        **_ERRORS,
    },
    openapi_extra=json_body_openapi(ConfirmationRequest),
)
async def confirm_dish(
    request: Request,
    response: Response,
    install_id: Annotated[str, Depends(require_install_id)],
) -> ConfirmationResponse:
    """Count the sender as a diner the dish worked for, once per install."""
    raw = await read_query_body(request)
    body = parse_body(ConfirmationRequest, raw)
    rid = restaurant_id(body.source, body.platform_id)
    category, name = normalise(body.category), normalise(body.dish)
    marks = marks_for(install_id, rid, category, name)
    # From here on the install id is out of scope: nothing below can store,
    # log or answer it.
    del install_id

    store: Store = request.app.state.store
    record = await store.menus.restaurant(body.source, body.platform_id)
    if record is None:
        logger.info("confirmations confirm refused=restaurantNotFound")
        raise BackendError(404, "restaurantNotFound")
    if (category, name) not in dish_keys(menu_store.from_json(record.menu_json)):
        logger.info("confirmations confirm refused=dishNotFound")
        raise BackendError(404, "dishNotFound")
    cap: StoreWriteCap = request.app.state.store_write_cap
    cap.spend_or_refuse(anonymous=True)
    try:
        result = await _confirmations(request).confirm(
            rid=rid, category=category, name=name, marks=marks
        )
    except RestaurantMissingError:
        logger.info("confirmations confirm refused=restaurantNotFound")
        raise BackendError(404, "restaurantNotFound") from None
    except ConfirmationsFullError:
        logger.info("confirmations confirm refused=confirmationsFull")
        raise BackendError(409, "confirmationsFull") from None

    logger.info("confirmations confirm counted=%s", result.counted)
    if not result.counted:
        response.status_code = status.HTTP_200_OK
    return ConfirmationResponse(
        counted=result.counted,
        diners=result.dish_diners,
        restaurant_diners=result.restaurant_diners,
    )


@router.get(
    "/confirmations/{source}/{platform_id:path}",
    responses={code: {"model": ErrorResponse} for code in (400, 422, 429)},
)
async def read_confirmations(
    request: Request,
    source: MenuStoreSource,
    platform_id: Annotated[
        str, Path(min_length=1, max_length=MENU_STORE_MAX_PLATFORM_ID)
    ],
) -> ConfirmationsResponse:
    """The restaurant's counts; zeros when none was confirmed. Whether the
    store holds the restaurant at all is not checked, so an unknown one
    reads as none confirmed."""
    counts = await _confirmations(request).counts(restaurant_id(source, platform_id))
    return ConfirmationsResponse(
        diners=counts.diners,
        dishes=[
            DishCountResponse(
                category=entry.category, name=entry.name, diners=entry.diners
            )
            for entry in counts.dishes
        ],
    )
