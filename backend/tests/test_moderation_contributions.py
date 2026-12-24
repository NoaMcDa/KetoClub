"""Contributions and the review queue (#660): one contract over both stores
(D47), and the pure steps they share."""

from collections.abc import AsyncIterator
from datetime import UTC, datetime, timedelta

import pytest

from app.moderation.contributions import (
    DISH_REPORT,
    RESTAURANT_REPORT,
    Contribution,
    ContributionRepository,
    DocumentContributionRepository,
    InvalidTransition,
    ReportContent,
    SqlContributionRepository,
    Target,
    changed_fields,
    contribution_repository_for,
    restaurant_report_id,
    reviewed,
    submitted,
)
from app.moderation.dish_reports import dish_report_content, dish_report_id
from app.store.base import StoreFullError
from app.store.documents import CountingDocuments, InMemoryDocuments
from tests.store_support import STORE_KINDS, open_store

NOW = datetime(2026, 12, 16, 9, 0, tzinfo=UTC)
PLACE = Target(source="scan", platform_id="place/osm:node/7")
SAME_PLACE_ON_ITS_SITE = Target(source="website", platform_id="place/osm:node/7")
OTHER = Target(source="scan", platform_id="scan/abc")


@pytest.fixture(params=STORE_KINDS)
async def contributions(
    request: pytest.FixtureRequest,
) -> AsyncIterator[ContributionRepository]:
    """The repository each store gives (``contribution_repository_for``)."""
    async with open_store(request.param) as store:
        yield contribution_repository_for(store)


async def _add(
    repository: ContributionRepository,
    *,
    target: Target | None = PLACE,
    author: str | None = "u1",
    at: datetime = NOW,
    text: str = "Ask for the salad instead of fries",
) -> Contribution:
    return await repository.add(
        kind="waiterLine",
        author_uid=author,
        target=target,
        content={"text": text},
        now=at,
    )


# --- submitting -------------------------------------------------------------------


async def test_a_new_contribution_waits_unseen(
    contributions: ContributionRepository,
) -> None:
    made = await _add(contributions)

    assert made.status == "pending"
    assert made.reports == 0
    assert made.created_at == made.queued_at == NOW
    assert made.due_at() == NOW + timedelta(hours=48)
    assert await contributions.get(made.id) == made
    assert await contributions.approved_for(PLACE.restaurant_id, limit=10) == []
    assert [item.id for item in await contributions.pending(limit=10)] == [made.id]


async def test_the_queue_is_oldest_first(contributions: ContributionRepository) -> None:
    late = await _add(contributions, at=NOW + timedelta(hours=2))
    early = await _add(contributions, at=NOW)
    middle = await _add(contributions, at=NOW + timedelta(hours=1))

    queue = await contributions.pending(limit=10)

    assert [item.id for item in queue] == [early.id, middle.id, late.id]
    assert [item.id for item in await contributions.pending(limit=2)] == [
        early.id,
        middle.id,
    ]


async def test_the_longest_waiting_come_first_however_many_wait(
    contributions: ContributionRepository,
) -> None:
    """#771: a flagged one takes its place among the pending ones, and what
    left the queue takes none."""
    made = [await _add(contributions, at=NOW + timedelta(hours=n)) for n in range(5)]
    await contributions.review(made[0].id, "reject", NOW)
    await contributions.review(made[1].id, "approve", NOW)
    await contributions.report(made[1].id, "spam", NOW + timedelta(hours=9), hide=False)

    queue = await contributions.pending(limit=2)

    assert [item.id for item in queue] == [made[2].id, made[3].id]
    assert [item.id for item in await contributions.pending(limit=10)] == [
        made[2].id,
        made[3].id,
        made[4].id,
        made[1].id,
    ]


async def test_a_payload_is_read_only_when_asked_for(
    contributions: ContributionRepository,
) -> None:
    payload = {"upload": {"menu": {"categories": ["עיקריות"]}}, "analysis": None}
    made = await contributions.add(
        kind="menuReplacement",
        author_uid="u1",
        target=PLACE,
        content={"dish_count": 1},
        now=NOW,
        payload=payload,
    )
    plain = await _add(contributions, at=NOW + timedelta(hours=1))

    [listed, _] = await contributions.pending(limit=10)
    assert listed.content == {"dish_count": 1}
    assert await contributions.payload(made.id) == payload
    assert await contributions.payload(plain.id) is None
    await contributions.review(made.id, "approve", NOW)
    assert await contributions.payload(made.id) == payload


async def test_a_persons_waiting_ones_of_a_kind_are_counted(
    contributions: ContributionRepository,
) -> None:
    first = await _add(contributions)
    await _add(contributions)
    await _add(contributions, author="u2")

    assert await contributions.pending_by("u1", "waiterLine", limit=10) == 2
    assert await contributions.pending_by("u1", "waiterLine", limit=1) == 1
    assert await contributions.pending_by("u1", "menuReplacement", limit=10) == 0
    await contributions.review(first.id, "reject", NOW)
    assert await contributions.pending_by("u1", "waiterLine", limit=10) == 1


async def test_a_payload_over_a_document_is_refused_and_nothing_is_written() -> None:
    """#768: Firestore holds 1 MiB a document."""
    documents = InMemoryDocuments()

    with pytest.raises(StoreFullError):
        await DocumentContributionRepository(documents).add(
            kind="menuReplacement",
            author_uid="u1",
            target=PLACE,
            content={},
            now=NOW,
            payload={"upload": "א" * 600_000},
        )

    assert documents.documents == {}


async def test_the_queue_costs_a_read_an_item_and_no_payload() -> None:
    documents = CountingDocuments(InMemoryDocuments())
    repository = DocumentContributionRepository(documents)
    for _ in range(6):
        await _add(repository)
    documents.count.reads = 0

    assert len(await repository.pending(limit=3)) == 3
    assert documents.count.reads == 3


async def test_a_missing_contribution_reads_as_none(
    contributions: ContributionRepository,
) -> None:
    assert await contributions.get("nothing") is None
    assert await contributions.review("nothing", "approve", NOW) is None
    assert await contributions.report("nothing", "spam", NOW) is None


# --- the operator's actions -------------------------------------------------------


async def test_an_approved_contribution_is_seen_by_everyone(
    contributions: ContributionRepository,
) -> None:
    made = await _add(contributions)

    approved = await contributions.review(made.id, "approve", NOW + timedelta(1))

    assert approved is not None
    assert approved.status == "approved"
    assert approved.reviewed_at == NOW + timedelta(1)
    assert await contributions.pending(limit=10) == []
    shown = await contributions.approved_for(PLACE.restaurant_id, limit=10)
    assert [item.id for item in shown] == [made.id]
    # One restaurant under every source.
    assert (
        await contributions.approved_for(SAME_PLACE_ON_ITS_SITE.restaurant_id, limit=10)
        == shown
    )
    assert await contributions.approved_for(OTHER.restaurant_id, limit=10) == []


async def test_a_rejected_contribution_changes_nothing(
    contributions: ContributionRepository,
) -> None:
    made = await _add(contributions)

    rejected = await contributions.review(made.id, "reject", NOW, note="off topic")

    assert rejected is not None and rejected.status == "rejected"
    assert await contributions.approved_for(PLACE.restaurant_id, limit=10) == []
    assert await contributions.pending(limit=10) == []


async def test_a_removed_contribution_is_hidden_again(
    contributions: ContributionRepository,
) -> None:
    made = await _add(contributions)
    await contributions.review(made.id, "approve", NOW)

    removed = await contributions.review(made.id, "remove", NOW)

    assert removed is not None and removed.status == "removed"
    assert await contributions.approved_for(PLACE.restaurant_id, limit=10) == []


async def test_an_edit_changes_the_content_and_keeps_the_status(
    contributions: ContributionRepository,
) -> None:
    made = await _add(contributions)
    await contributions.review(made.id, "approve", NOW)

    edited = await contributions.review(
        made.id, "edit", NOW + timedelta(1), content={"text": "Salad, not fries"}
    )

    assert edited is not None
    assert edited.status == "approved"
    assert edited.content == {"text": "Salad, not fries"}
    assert edited.reviewed_at == NOW
    [shown] = await contributions.approved_for(PLACE.restaurant_id, limit=10)
    assert shown.content == {"text": "Salad, not fries"}


@pytest.mark.parametrize(
    ("first", "then"),
    [
        ("approve", "approve"),
        ("approve", "reject"),
        ("reject", "approve"),
        ("reject", "edit"),
        ("remove", "remove"),
        ("remove", "approve"),
    ],
)
async def test_an_action_that_does_not_apply_is_refused_and_writes_nothing(
    contributions: ContributionRepository, first: str, then: str
) -> None:
    made = await _add(contributions)
    after_first = await contributions.review(made.id, first, NOW)
    entries = await contributions.log(limit=50, contribution_id=made.id)

    with pytest.raises(InvalidTransition):
        await contributions.review(made.id, then, NOW + timedelta(1))

    assert await contributions.get(made.id) == after_first
    assert await contributions.log(limit=50, contribution_id=made.id) == entries


# --- the log ----------------------------------------------------------------------


async def test_every_action_is_logged_newest_first(
    contributions: ContributionRepository,
) -> None:
    made = await _add(contributions)
    await contributions.review(made.id, "edit", NOW + timedelta(minutes=1), content={})
    await contributions.review(
        made.id, "approve", NOW + timedelta(minutes=2), note="good tip"
    )
    await contributions.report(made.id, "spam", NOW + timedelta(minutes=3))
    await contributions.review(made.id, "remove", NOW + timedelta(minutes=4))

    entries = await contributions.log(limit=50, contribution_id=made.id)

    assert [entry.action for entry in entries] == [
        "removed",
        "reported",
        "approved",
        "edited",
        "submitted",
    ]
    assert [(entry.from_status, entry.to_status) for entry in entries] == [
        ("pending", "removed"),
        ("approved", "pending"),
        ("pending", "approved"),
        ("pending", "pending"),
        (None, "pending"),
    ]
    assert entries[2].note == "good tip"
    assert entries[3].changed == ("text",)
    assert all(entry.kind == "waiterLine" for entry in entries)
    assert all(entry.contribution_id == made.id for entry in entries)


async def test_the_whole_log_spans_contributions_and_is_capped(
    contributions: ContributionRepository,
) -> None:
    first = await _add(contributions, at=NOW)
    second = await _add(contributions, at=NOW + timedelta(minutes=1))
    await contributions.review(first.id, "reject", NOW + timedelta(minutes=2))

    entries = await contributions.log(limit=2)

    assert [(entry.contribution_id, entry.action) for entry in entries] == [
        (first.id, "rejected"),
        (second.id, "submitted"),
    ]


# --- reports ----------------------------------------------------------------------


async def test_a_reported_contribution_returns_to_the_queue(
    contributions: ContributionRepository,
) -> None:
    made = await _add(contributions)
    await contributions.review(made.id, "approve", NOW)

    back = await contributions.report(made.id, "offensive", NOW + timedelta(hours=5))

    assert back is not None
    assert back.status == "pending"
    assert back.reports == 1
    assert back.report_reasons == {"offensive": 1}
    assert back.queued_at == NOW + timedelta(hours=5)
    assert await contributions.approved_for(PLACE.restaurant_id, limit=10) == []
    assert [item.id for item in await contributions.pending(limit=10)] == [made.id]


async def test_an_untrusted_report_flags_it_and_keeps_it_shown(
    contributions: ContributionRepository,
) -> None:
    made = await _add(contributions)
    await contributions.review(made.id, "approve", NOW)

    flagged = await contributions.report(
        made.id, "offensive", NOW + timedelta(hours=5), hide=False
    )

    assert flagged is not None
    assert flagged.status == "approved"
    assert flagged.flagged is True
    assert flagged.waiting is True
    assert flagged.reports == 1
    assert flagged.queued_at == NOW + timedelta(hours=5)
    shown = await contributions.approved_for(PLACE.restaurant_id, limit=10)
    assert [item.id for item in shown] == [made.id]
    [queued] = await contributions.pending(limit=10)
    assert queued.id == made.id and queued.flagged
    [entry, *_] = await contributions.log(limit=5, contribution_id=made.id)
    assert (entry.action, entry.from_status, entry.to_status) == (
        "reported",
        "approved",
        "approved",
    )


async def test_a_second_report_on_a_flagged_one_keeps_its_place(
    contributions: ContributionRepository,
) -> None:
    made = await _add(contributions)
    await contributions.review(made.id, "approve", NOW)
    await contributions.report(made.id, "spam", NOW + timedelta(hours=1), hide=False)

    again = await contributions.report(
        made.id, "spam", NOW + timedelta(hours=3), hide=False
    )
    hidden = await contributions.report(
        made.id, "spam", NOW + timedelta(hours=4), hide=True
    )

    assert again is not None and again.queued_at == NOW + timedelta(hours=1)
    assert hidden is not None
    assert (hidden.status, hidden.flagged) == ("pending", False)
    assert hidden.queued_at == NOW + timedelta(hours=1)
    assert hidden.reports == 3


@pytest.mark.parametrize(
    ("action", "status", "shown"),
    [
        ("approve", "approved", True),
        ("reject", "rejected", False),
        ("remove", "removed", False),
    ],
)
async def test_deciding_a_flagged_one_clears_the_flag(
    contributions: ContributionRepository, action: str, status: str, shown: bool
) -> None:
    made = await _add(contributions)
    await contributions.review(made.id, "approve", NOW)
    await contributions.report(made.id, "spam", NOW, hide=False)

    decided = await contributions.review(made.id, action, NOW + timedelta(hours=1))

    assert decided is not None
    assert (decided.status, decided.flagged) == (status, False)
    assert await contributions.pending(limit=10) == []
    listed = await contributions.approved_for(PLACE.restaurant_id, limit=10)
    assert bool(listed) is shown


async def test_an_edit_keeps_the_flag(contributions: ContributionRepository) -> None:
    made = await _add(contributions)
    await contributions.review(made.id, "approve", NOW)
    await contributions.report(made.id, "spam", NOW, hide=False)

    edited = await contributions.review(
        made.id, "edit", NOW, content={"text": "Ask for a green salad"}
    )

    assert edited is not None and edited.flagged and edited.status == "approved"
    assert [item.id for item in await contributions.pending(limit=10)] == [made.id]


async def test_an_unflagged_approved_one_cannot_be_approved_again(
    contributions: ContributionRepository,
) -> None:
    made = await _add(contributions)
    await contributions.review(made.id, "approve", NOW)

    with pytest.raises(InvalidTransition):
        await contributions.review(made.id, "approve", NOW)
    with pytest.raises(InvalidTransition):
        await contributions.review(made.id, "reject", NOW)


async def test_a_report_on_a_waiting_contribution_keeps_its_place(
    contributions: ContributionRepository,
) -> None:
    made = await _add(contributions)

    back = await contributions.report(made.id, "spam", NOW + timedelta(hours=5))
    again = await contributions.report(made.id, "spam", NOW + timedelta(hours=6))

    assert back is not None and again is not None
    assert again.queued_at == NOW
    assert again.reports == 2
    assert again.report_reasons == {"spam": 2}


@pytest.mark.parametrize("decision", ["reject", "remove"])
async def test_a_contribution_nobody_sees_cannot_be_reported(
    contributions: ContributionRepository, decision: str
) -> None:
    made = await _add(contributions)
    await contributions.review(made.id, decision, NOW)

    assert await contributions.report(made.id, "spam", NOW) is None
    assert (await contributions.get(made.id)) is not None


async def test_reports_on_a_restaurant_gather_in_one_queue_item(
    contributions: ContributionRepository,
) -> None:
    first = await contributions.report_restaurant(
        PLACE, "incorrect", {"name": "Hamosad"}, NOW
    )
    second = await contributions.report_restaurant(
        SAME_PLACE_ON_ITS_SITE,
        "closed",
        {"name": "Hamosad TLV"},
        NOW + timedelta(hours=1),
    )

    assert first.id == second.id == restaurant_report_id(PLACE)
    assert first.kind == RESTAURANT_REPORT
    assert first.author_uid is None
    assert second.status == "pending"
    assert second.reports == 2
    assert second.report_reasons == {"incorrect": 1, "closed": 1}
    assert second.queued_at == NOW
    assert second.content == {"name": "Hamosad TLV"}
    assert second.target == SAME_PLACE_ON_ITS_SITE
    assert [item.id for item in await contributions.pending(limit=10)] == [first.id]
    # A restaurant's report is never shown to anyone, even upheld.
    await contributions.review(first.id, "approve", NOW + timedelta(hours=2))
    assert await contributions.approved_for(PLACE.restaurant_id, limit=10) == []
    entries = await contributions.log(limit=10, contribution_id=first.id)
    assert [entry.action for entry in entries] == ["approved", "reported", "reported"]
    assert entries[-1].from_status is None


async def test_a_decided_restaurant_report_reopens_on_a_new_report(
    contributions: ContributionRepository,
) -> None:
    opened = await contributions.report_restaurant(PLACE, "spam", {}, NOW)
    await contributions.review(opened.id, "reject", NOW + timedelta(hours=1))

    reopened = await contributions.report_restaurant(
        PLACE, "spam", {}, NOW + timedelta(days=3)
    )

    assert reopened.status == "pending"
    assert reopened.reports == 2
    assert reopened.queued_at == NOW + timedelta(days=3)


async def test_reports_on_a_dish_gather_in_one_item_with_its_counts(
    contributions: ContributionRepository,
) -> None:
    def said(shown: str, *contains: str) -> ReportContent:
        return lambda before: dish_report_content(
            before, {"dish_name": "Salad"}, shown=shown, contains=contains
        )

    first = await contributions.report_dish(
        "report_d", PLACE, "unsuitable", said("orderAsIs", "dairy"), NOW
    )
    second = await contributions.report_dish(
        "report_d",
        PLACE,
        "unsuitable",
        said("orderAsIs", "dairy", "egg"),
        NOW + timedelta(hours=1),
    )

    assert first.kind == DISH_REPORT
    assert second.reports == 2
    assert second.report_reasons == {"unsuitable": 2}
    assert second.content == {
        "dish_name": "Salad",
        "shown": {"orderAsIs": 2},
        "contains": {"dairy": 2, "egg": 1},
    }
    assert [item.id for item in await contributions.pending(limit=10)] == ["report_d"]
    # Upheld, it is still shown to no one, and a new report reopens it.
    await contributions.review("report_d", "approve", NOW + timedelta(hours=2))
    assert await contributions.approved_for(PLACE.restaurant_id, limit=10) == []
    third = await contributions.report_dish(
        "report_d", PLACE, "misread", said("unread"), NOW + timedelta(days=2)
    )
    assert (third.status, third.reports) == ("pending", 3)


async def test_a_dish_off_the_map_is_reported_with_no_target(
    contributions: ContributionRepository,
) -> None:
    await contributions.report_dish(
        "report_e", None, "other", lambda _: {"dish_name": "Soup"}, NOW
    )

    [item] = await contributions.pending(limit=10)
    assert item.target is None
    assert item.content == {"dish_name": "Soup"}


def test_a_dish_has_one_report_id() -> None:
    def on(target: Target | None, name: str, description: str = "") -> str:
        return dish_report_id(
            target, category="Mains", name=name, description=description
        )

    assert on(PLACE, "Salad", "a") == on(SAME_PLACE_ON_ITS_SITE, " Salad ", "b")
    assert on(None, "Salad", "a") != on(None, "Salad", "b")
    assert len({on(PLACE, "Salad"), on(OTHER, "Salad"), on(None, "Salad")}) == 3


# --- authors ----------------------------------------------------------------------


async def test_a_person_reads_their_own_in_every_status(
    contributions: ContributionRepository,
) -> None:
    first = await _add(contributions, at=NOW)
    second = await _add(contributions, at=NOW + timedelta(minutes=1))
    await _add(contributions, author="u2")
    await contributions.review(first.id, "reject", NOW)

    mine = await contributions.by_author("u1", limit=10)

    assert [(item.id, item.status) for item in mine] == [
        (second.id, "pending"),
        (first.id, "rejected"),
    ]
    assert await contributions.by_author("nobody", limit=10) == []


async def test_unnaming_an_author_keeps_their_contributions_anonymous(
    contributions: ContributionRepository,
) -> None:
    mine = [await _add(contributions) for _ in range(3)]
    theirs = await _add(contributions, author="u2")
    report = await contributions.report_restaurant(OTHER, "spam", {}, NOW)

    assert await contributions.unname_author("u1") == 3
    assert await contributions.unname_author("u1") == 0

    for item in mine:
        kept = await contributions.get(item.id)
        assert kept is not None
        assert kept.author_uid is None
        assert kept.status == item.status
        assert kept.content == item.content
    assert await contributions.by_author("u1", limit=10) == []
    kept_theirs = await contributions.get(theirs.id)
    assert kept_theirs is not None
    assert kept_theirs.author_uid == "u2"
    assert await contributions.get(report.id) is not None


async def test_a_contribution_with_no_target_has_none(
    contributions: ContributionRepository,
) -> None:
    made = await _add(contributions, target=None)

    assert (await contributions.get(made.id)) == made
    assert made.target is None


# --- the pure steps and the factory -----------------------------------------------


def test_changed_fields_names_what_differs() -> None:
    assert changed_fields({"a": 1, "b": 2}, {"a": 1, "b": 3, "c": 4}) == ("b", "c")
    assert changed_fields({}, {}) == ()


def test_reviewed_refuses_an_unknown_action() -> None:
    made, _ = submitted(
        contribution_id="c1",
        kind="waiterLine",
        author_uid=None,
        target=None,
        content={},
        now=NOW,
    )
    with pytest.raises(InvalidTransition) as raised:
        reviewed(made, "publish", NOW)
    assert raised.value.action == "publish"
    assert raised.value.status == "pending"


def test_a_naive_time_is_taken_as_utc() -> None:
    made, entry = submitted(
        contribution_id="c1",
        kind="waiterLine",
        author_uid=None,
        target=None,
        content={},
        now=datetime(2026, 12, 16, 9, 0),
    )
    assert made.created_at == NOW
    assert entry.at == NOW


async def test_a_document_holds_no_install_id_and_no_name() -> None:
    documents = InMemoryDocuments()
    repository = DocumentContributionRepository(documents)

    made = await _add(repository)

    stored = documents.documents[f"contributions/{made.id}"]
    assert set(stored) == {
        "kind",
        "status",
        "author_uid",
        "source",
        "platform_id",
        "restaurant_id",
        "content",
        "reports",
        "report_reasons",
        "created_at",
        "queued_at",
        "updated_at",
        "reviewed_at",
        "flagged",
        "waiting_since",
    }
    [log] = [
        doc for path, doc in documents.documents.items() if "moderation_log" in path
    ]
    assert "author_uid" not in log
    assert "content" not in log


async def test_the_repository_follows_the_store() -> None:
    async with open_store("sql") as sql:
        assert isinstance(contribution_repository_for(sql), SqlContributionRepository)
    async with open_store("firestore-memory") as firestore:
        assert isinstance(
            contribution_repository_for(firestore), DocumentContributionRepository
        )


def test_a_store_of_another_kind_has_no_contributions() -> None:
    with pytest.raises(TypeError):
        contribution_repository_for(object())  # type: ignore[arg-type]


async def test_a_document_written_before_d63_reads_as_not_flagged() -> None:
    documents = InMemoryDocuments()
    repository = DocumentContributionRepository(documents)
    made = await _add(repository)
    await repository.review(made.id, "approve", NOW)
    path = f"contributions/{made.id}"
    older = dict(documents.documents[path])
    del older["flagged"]
    documents.documents[path] = older

    read = await repository.get(made.id)

    assert read is not None and read.flagged is False
    assert await repository.pending(limit=10) == []
