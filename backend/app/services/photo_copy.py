"""A scan's photographs copied by a paid model (#850, D107). Off by default.

While ``FACTS_ENGINE`` is ``photos`` or ``model+photos``, ``POST /v1/scan``
sends some photographs to the one model the price table marks for it
(``reads_photos``: #923), whatever ``FACTS_MODEL`` reads
the dishes with. The instructions are the measured ones
(``app/facts_model/photo_prompt.md``). The model only copies
the dishes; the rules judge them, as they judge a pasted menu.

**Tesseract reads every page first.** Only a page it struggled with
(:mod:`app.reading.struggled`) is sent; one it read well never leaves the
server. Its answer also stands when the model gives none: the month's money is
used up, the key is missing, the model refuses, is busy, is too slow or answers
something else than the JSON it was asked for. Nothing is asked twice. Its words
check the model's copy too (:mod:`app.reading.copied`). Every dish it copied is
marked ``copied``, because this model does not say when it is unsure: the app
tells the person to check it on the menu.

**What is sent.** One photograph a request, without its metadata and turned
upright, and the instructions: no install id, address, place or restaurant. A
PDF is never sent, nor a photograph under 600 pixels, on which a model invents
most and which the app asks to take again. Nothing is sent for an app that does
not name the model's company in its request (``provider``): the person was not
asked, or chose that their photographs stay on this server.

**What is kept.** Nothing. A photograph lives in memory while it is read. The
log holds counts (and see :mod:`app.services.paid_model`).

The money is the dish facts' own (``FACTS_MONTHLY_BUDGET_USD``), held before
each request at the most a photograph can cost. **Photographs stop first**: while
the same money pays for dish facts too, they leave :data:`LEFT_FOR_DISHES` of
what the dishes of a person without a pass may use. What is kept for a pass
(D105) is not used either.
"""

import asyncio
import logging
import time
from collections.abc import Callable, Mapping
from typing import Final

import httpx

from app.config import Settings
from app.facts_model.photos import (
    MAX_IMAGE_SIDE,
    MAX_IMAGE_TOKENS,
    CopiedDish,
    PhotoCopy,
    image_tokens,
    images_body,
    photo_prompt,
    photos_ceiling_usd,
    read_photo_copy,
)
from app.facts_model.prices import ModelEntry, load_prices, photo_reader
from app.facts_model.providers import Outcome
from app.reading import images, pdf_process, sendable
from app.reading.budget import ReadBudget
from app.reading.copied import CopiedPage
from app.reading.readable import SMALL_PAGE_SIDE
from app.reading.structure import ReadDish, clean_description, clean_name, is_junk
from app.reading.words import script_of
from app.services.facts_budget import SpendCap
from app.services.metrics import Metrics
from app.services.paid_model import MIN_REQUEST_SECONDS, PaidModel

logger = logging.getLogger("ketoclub.scan")

PHOTO_SECONDS: Final = 45.0
"""The longest a scan waits for the model, of the 75 seconds a scan has."""

PHOTO_MAX_OUTPUT_TOKENS: Final = 8_000
"""The output cap of one photograph, thinking included: the measured one."""


LEFT_FOR_DISHES: Final = 0.5
"""The share of the month that photographs leave to the dish facts, so that
photographs stop first."""


class PhotoCopier:
    """Copies photographed pages through one entry of the price table (module
    docstring)."""

    def __init__(
        self,
        entry: ModelEntry,
        cap: SpendCap,
        client: Callable[[], httpx.AsyncClient],
        *,
        metrics: Metrics | None = None,
        env: Mapping[str, str] | None = None,
        leave_share: float = 0.0,
    ) -> None:
        self._entry = entry
        self._leave_share = leave_share
        self._model = PaidModel(entry, cap, client, metrics=metrics, env=env)
        self._system = photo_prompt()
        self._preparing = asyncio.Semaphore(1)

    @property
    def name(self) -> str:
        """The model's name in the price table."""
        return self._entry.name

    @property
    def company(self) -> str:
        """Who receives the photographs."""
        return self._entry.company

    @property
    def ready(self) -> bool:
        """Whether it has what it needs to be asked (a key, or none)."""
        return self._model.ready

    @property
    def most_usd(self) -> float:
        """The most one photograph can cost, held before it is sent."""
        return photos_ceiling_usd(self._entry, self._system, 1, PHOTO_MAX_OUTPUT_TOKENS)

    def named_by(self, company: str | None) -> bool:
        """Whether ``company``, which the app tells its user, is the one that
        would receive the photographs."""
        return (company or "").casefold() == self.company.casefold()

    async def copy(
        self,
        pages: Mapping[int, bytes],
        budget: ReadBudget,
        turns: Mapping[int, int] | None = None,
    ) -> dict[int, CopiedPage]:
        """The usable copies of ``pages``, by page number. ``turns`` says which
        of them lie on their side or upside down (D111). A page with none is
        Tesseract's alone. Never raises for a page or an answer it cannot
        use."""
        if not self.ready:
            logger.warning("photos not sent: the model has no key")
            return {}
        deadline = time.monotonic() + budget.at_most(PHOTO_SECONDS)
        found = await asyncio.gather(
            *(
                self._copy(n, page, (turns or {}).get(n, 0), budget, deadline)
                for n, page in pages.items()
            )
        )
        copies = {
            n: copy for n, copy in zip(pages, found, strict=True) if copy is not None
        }
        logger.info("photos pages=%d copied=%d", len(pages), len(copies))
        return copies

    async def _copy(
        self, number: int, page: bytes, turn: int, budget: ReadBudget, deadline: float
    ) -> CopiedPage | None:
        # One at a time for the whole server: turning or shrinking a large
        # photograph is a process of its own with over 200 MB.
        async with self._preparing:
            picture = await asyncio.to_thread(ready_to_send, page, budget, turn)
        if picture is None or deadline - time.monotonic() < MIN_REQUEST_SECONDS:
            return None
        body = images_body(
            self._entry, self._system, [picture], PHOTO_MAX_OUTPUT_TOKENS
        )
        outcome = await self._model.ask(
            body, self.most_usd, deadline=deadline, leave_share=self._leave_share
        )
        reply = outcome.reply if isinstance(outcome, Outcome) else None
        if reply is None or reply.stop != "complete":
            return None
        copy = read_photo_copy(reply.text)
        return None if copy is None else _page(number, copy)


def ready_to_send(
    page: bytes, budget: ReadBudget, turn: int = 0
) -> tuple[str, bytes] | None:
    """The media type and bytes of the photograph ``page`` as they are sent:
    without metadata, upright (``turn`` quarters against the clock from how its file
    shows it), and no larger than the model looks at, so that
    nobody makes it smaller a second time. ``None`` for a PDF, a photograph
    under 600 pixels and a picture that cannot be prepared."""
    size = images.picture_size(page)
    if size is None or min(size) < SMALL_PAGE_SIDE:
        return None
    plain = sendable.without_metadata(page)
    if plain is None:  # Cut short, or not only a picture.
        return None
    scale = _fitting_scale(*size)
    if scale == 1.0 and not turn and sendable.is_upright(page):
        return plain
    png = pdf_process.upright(page, budget, scale, turn)
    return None if png is None else ("image/png", png)


def _fitting_scale(width: int, height: int) -> float:
    """How much to make a picture smaller for it to fit what the model looks
    at, 1.0 when it does."""
    scale = min(1.0, MAX_IMAGE_SIDE / max(width, height))
    while image_tokens(round(width * scale), round(height * scale)) > MAX_IMAGE_TOKENS:
        scale *= 0.99
    return scale


def _page(number: int, copy: PhotoCopy) -> CopiedPage | None:
    """``copy`` as the dishes of scan page ``number``; ``None`` when none is
    left. What is no dish by the reader's own rules is left out and makes the
    copy incomplete."""
    dishes = [dish for each in copy.dishes if (dish := _dish(number, each)) is not None]
    if not dishes:
        return None
    return CopiedPage(
        tuple(dishes), complete=copy.complete and len(dishes) == len(copy.dishes)
    )


def _dish(number: int, copied: CopiedDish) -> ReadDish | None:
    name = clean_name(copied.name)
    if is_junk(name) or script_of(name) == "none":
        return None
    # The choices stand after the description, as they do in a pasted menu.
    text = ", ".join(part for part in (copied.description, *copied.options) if part)
    return ReadDish(
        category=clean_name(copied.category) or None,
        name=name,
        description=clean_description(text),
        page=number,
        unsure=copied.unclear,
        copied=True,
    )


def photo_copier_for(
    settings: Settings,
    cap: SpendCap,
    client: Callable[[], httpx.AsyncClient],
    metrics: Metrics,
) -> PhotoCopier | None:
    """The copier while ``FACTS_ENGINE`` says so; None when no photograph may
    leave the server. Sends nothing. A price table that marks no model, or
    two, stops the server at startup."""
    if not settings.photos_go_to_a_model:
        return None
    return PhotoCopier(
        photo_reader(load_prices()),
        cap,
        client,
        metrics=metrics,
        leave_share=LEFT_FOR_DISHES if settings.dishes_go_to_a_model else 0.0,
    )
