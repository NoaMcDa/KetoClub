"""``POST /facts``: a menu's dishes as diet-neutral facts (D64).

The body is ``FactsRequest {menu}`` (camelCase, the Dart ``Menu`` JSON
verbatim, as ``POST /v1/classify`` takes it) and the answer
``FactsResponse {facts: {schemaVersion, model, dishes, unread}}``: per dish
id a record of ``app/facts/dish_facts.schema.json`` that passed
``app.facts.repair.answer_errors``, and the ids of the dishes that have none.
There is no verdict in it: the app turns facts into one for the diet its
user chose. ``X-KetoClub-Cache`` is ``hit`` when the facts cache answered
alone, ``miss`` when the model read something for this answer.

A paid model reads the facts, so the route is **off by default**
(``FACTS_ENGINE``) and bounded by ``FACTS_MONTHLY_BUDGET_USD``. The steps
and their order are ``app.services.facts``'s. Failures:

* 503 ``notConfigured``: the engine is off (answered before the body is
  read), or the server has no key and the menu is not cached.
* 503 ``notConfigured`` too when the body's ``provider`` is not the company
  that would receive the dishes: the app that asks has not told its user
  who that is (#812). Nothing is sent, and no cached answer given.
* 503 ``budgetSpent``: the month's money is used up.
* 502 ``badResponse``: the model answered nothing usable.
* 502 ``nothingRead``: no dish of the menu can be read, and none is tried again
  for a day.
* 504 ``timeout``: it did not answer within ``FACTS_DEADLINE_SECONDS``.
* 401 ``signInRequired`` or ``unauthorized``, and 403 ``tasteSpent`` or
  ``passSpent``: only with ``MENU_PASS``, for a menu the server does not know
  (:mod:`app.services.menu_allowance`, D105). The app then asks again with the
  account's token; a menu that is known needs none, and the token of one is
  not looked at. Without ``MENU_PASS`` the header is refused, as before.
* 422 ``noDishesFound``, ``unsupportedLanguage`` and ``otherLanguage``, and
  413 ``payloadTooLarge`` past ``CLASSIFY_MAX_BODY_BYTES``: as
  ``POST /v1/classify``.
"""

import logging
from typing import Annotated

from fastapi import APIRouter, Depends, Request, Response

from app.accounts.dependencies import optional_authorization
from app.errors import BackendError
from app.facts_model.schema import FACTS_SCHEMA_VERSION
from app.schemas import ErrorResponse, FactsRequest, FactsResponse, MenuFactsBody
from app.services.auth import reject_authorization
from app.services.diet_fit import keep_fit
from app.services.facts import FactsContext, read_facts
from app.services.menu_allowance import Diner
from app.services.request_body import json_body_openapi, parse_body, read_menu_body

logger = logging.getLogger("ketoclub.facts")

router = APIRouter()


@router.post(
    "/facts",
    response_model=FactsResponse,
    responses={
        status: {"model": ErrorResponse}
        for status in (400, 401, 403, 413, 422, 429, 500, 502, 503, 504)
    },
    openapi_extra=json_body_openapi(FactsRequest),
)
async def menu_facts(
    request: Request,
    response: Response,
    authorization: Annotated[str | None, Depends(optional_authorization)],
) -> FactsResponse:
    """The facts of the body's menu."""
    diner: Diner | None = None
    if request.app.state.settings.MENU_PASS:
        diner = Diner(request, authorization)
    else:
        reject_authorization(authorization)
    context = FactsContext.of(request, diner)
    raw = await read_menu_body(request)
    body = parse_body(FactsRequest, raw)
    if (body.provider or "").casefold() != context.extractor.company.casefold():
        context.metrics.count_facts_refusal("notConfigured")
        logger.warning("facts refused: the app does not name the model's company")
        raise BackendError(503, "notConfigured")
    menu = body.menu
    result = await read_facts(menu, context)
    # The map's pin of this very menu, if it has one (D64).
    await keep_fit(request, menu, result.dishes)
    response.headers["X-KetoClub-Cache"] = result.cache
    return FactsResponse(
        facts=MenuFactsBody(
            schema_version=FACTS_SCHEMA_VERSION,
            model=result.model,
            dishes=result.dishes,
            unread=result.unread,
        )
    )
