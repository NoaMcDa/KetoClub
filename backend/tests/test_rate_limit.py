"""Tests for ``app.services.rate_limit.WindowLimiter``, with an injected clock."""

from app.services.rate_limit import WindowLimiter


class FakeClock:
    """A monotonic clock the test moves by hand."""

    def __init__(self) -> None:
        self.now = 1000.0

    def __call__(self) -> float:
        return self.now

    def advance(self, seconds: float) -> None:
        self.now += seconds


def test_allows_up_to_the_limit_then_refuses() -> None:
    limiter = WindowLimiter(2, clock=FakeClock())

    assert [limiter.allow("a") for _ in range(3)] == [True, True, False]


def test_the_window_slides_rather_than_resetting() -> None:
    clock = FakeClock()
    limiter = WindowLimiter(2, clock=clock)

    assert limiter.allow("a") is True
    clock.advance(30)
    assert limiter.allow("a") is True
    clock.advance(29.9)
    assert limiter.allow("a") is False
    clock.advance(0.1)
    # The first hit has left the window; the second has not.
    assert limiter.allow("a") is True
    assert limiter.allow("a") is False


def test_refused_hits_are_not_recorded() -> None:
    clock = FakeClock()
    limiter = WindowLimiter(1, clock=clock)

    assert limiter.allow("a") is True
    clock.advance(30)
    assert limiter.allow("a") is False
    clock.advance(30)
    # Had the refused hit counted, the window would still be full.
    assert limiter.allow("a") is True


def test_keys_are_limited_independently() -> None:
    limiter = WindowLimiter(1, clock=FakeClock())

    assert limiter.allow("a") is True
    assert limiter.allow("a") is False
    assert limiter.allow("b") is True


def test_one_key_may_have_a_limit_of_its_own() -> None:
    limiter = WindowLimiter(1, clock=FakeClock())

    assert [limiter.allow("geocoder", limit=2) for _ in range(3)] == [
        True,
        True,
        False,
    ]
    assert [limiter.allow("site") for _ in range(2)] == [True, False]


def test_a_refused_key_with_no_hit_is_never_stored() -> None:
    limiter = WindowLimiter(0, clock=FakeClock())

    assert limiter.allow("a") is False
    assert limiter.allow("a") is False
    limiter.forget_expired()
    assert len(limiter) == 0


def test_idle_keys_are_swept_after_a_window() -> None:
    clock = FakeClock()
    limiter = WindowLimiter(10, clock=clock)
    for name in "abc":
        limiter.allow(name)
    assert len(limiter) == 3

    clock.advance(60)
    limiter.allow("d")

    assert limiter.keys() == ["d"]


def test_the_map_never_holds_more_than_max_keys() -> None:
    limiter = WindowLimiter(10, clock=FakeClock(), max_keys=3)
    for index in range(10):
        assert limiter.allow(str(index)) is True

    assert len(limiter) == 3


def test_a_limited_key_stays_limited_while_others_come_and_go() -> None:
    limiter = WindowLimiter(1, clock=FakeClock(), max_keys=3)
    assert limiter.allow("a") is True
    limiter.allow("b")
    # "a" asked again: it moves to the most recent end and is not evicted.
    assert limiter.allow("a") is False
    limiter.allow("c")

    assert limiter.allow("a") is False


def test_the_default_clock_is_usable() -> None:
    limiter = WindowLimiter(1)

    assert [limiter.allow("a") for _ in range(2)] == [True, False]
