"""Tests for the seed's politeness (D49, #674): one request every few
seconds per site, a page budget per site, and no request ever to a
platform or a site that is not a restaurant's own. A fake clock and sleep;
no network."""

import httpx
import pytest

from app.seed.candidates import NOT_OWN_WEBSITE, PLATFORM_WEBSITE
from app.seed.polite import PAGE_BUDGET_SPENT, Pacer, PoliteClient, SeedRefusal


class FakeTime:
    """A clock that moves only when slept on."""

    def __init__(self) -> None:
        self.now = 100.0
        self.slept: list[float] = []

    def clock(self) -> float:
        return self.now

    async def sleep(self, seconds: float) -> None:
        self.slept.append(seconds)
        self.now += seconds


def _request(url: str) -> httpx.Request:
    return httpx.Request("GET", url)


def _pacer(time: FakeTime, **kwargs: float) -> Pacer:
    return Pacer(clock=time.clock, sleep=time.sleep, **kwargs)  # type: ignore[arg-type]


async def test_a_second_request_to_one_site_waits_out_the_delay() -> None:
    time = FakeTime()
    pacer = _pacer(time, delay_seconds=3.0)

    await pacer.admit(_request("https://a.example.com/robots.txt"))
    time.now += 1.0
    await pacer.admit(_request("https://a.example.com/"))
    await pacer.admit(_request("https://A.example.com/menu"))

    assert time.slept == [2.0, 3.0]
    assert pacer.requests == [
        "https://a.example.com/robots.txt",
        "https://a.example.com/",
        "https://a.example.com/menu",
    ]


async def test_different_sites_do_not_wait_for_each_other() -> None:
    time = FakeTime()
    pacer = _pacer(time, delay_seconds=3.0)

    await pacer.admit(_request("https://a.example.com/"))
    await pacer.admit(_request("https://b.example.com/"))
    time.now += 5.0
    await pacer.admit(_request("https://a.example.com/menu"))

    assert time.slept == []


async def test_a_site_serves_at_most_its_page_budget_robots_not_counted() -> None:
    time = FakeTime()
    pacer = _pacer(time, delay_seconds=0.0, max_pages_per_site=2)

    await pacer.admit(_request("https://a.example.com/robots.txt"))
    await pacer.admit(_request("https://a.example.com/"))
    await pacer.admit(_request("https://a.example.com/menu"))
    await pacer.admit(_request("https://a.example.com/robots.txt"))
    with pytest.raises(SeedRefusal) as refused:
        await pacer.admit(_request("https://a.example.com/more"))

    assert refused.value.reason == PAGE_BUDGET_SPENT
    assert pacer.pages_spent("a.example.com") == 2
    assert pacer.take_refusal() == PAGE_BUDGET_SPENT
    assert pacer.take_refusal() is None


@pytest.mark.parametrize(
    ("url", "reason"),
    [
        ("https://wolt.com/robots.txt", PLATFORM_WEBSITE),
        ("https://www.10bis.co.il/next/x", PLATFORM_WEBSITE),
        ("https://order.tabit.cloud/x", PLATFORM_WEBSITE),
        ("https://www.instagram.com/x", NOT_OWN_WEBSITE),
    ],
)
async def test_a_platform_or_not_own_site_is_never_requested(
    url: str, reason: str
) -> None:
    time = FakeTime()
    pacer = _pacer(time)

    with pytest.raises(SeedRefusal):
        await pacer.admit(_request(url))

    assert pacer.requests == []
    assert pacer.take_refusal() == reason


async def test_the_polite_client_paces_before_it_sends() -> None:
    time = FakeTime()
    pacer = _pacer(time, delay_seconds=3.0)
    seen: list[str] = []

    def handler(request: httpx.Request) -> httpx.Response:
        seen.append(str(request.url))
        return httpx.Response(200, text="ok")

    inner = httpx.AsyncClient(transport=httpx.MockTransport(handler))
    client = PoliteClient(inner, pacer)
    await client.send(client.build_request("GET", "https://a.example.com/"))
    await client.send(client.build_request("GET", "https://a.example.com/x"))
    with pytest.raises(httpx.TransportError):
        await client.send(client.build_request("GET", "https://wolt.com/x"))
    assert client.timeout == inner.timeout
    await client.aclose()

    assert seen == ["https://a.example.com/", "https://a.example.com/x"]
    assert time.slept == [3.0]
    assert inner.is_closed
