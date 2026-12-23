"""Backend cache hygiene (#272): the robots cache is bounded, and robots rules
are matched on normalised escapes. No network."""

import pytest

from app.services import website_fetch
from app.services.website import RobotsRules, normalise_escapes, parse_robots

# --- the robots cache -------------------------------------------------------------


def test_the_robots_cache_is_bounded(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(website_fetch, "ROBOTS_CACHE_MAX_HOSTS", 3)
    cache: dict[str, tuple[float, RobotsRules]] = {}
    for index in range(5):
        website_fetch._remember(
            cache, f"https://h{index}", (float(index), RobotsRules()), 10.0, 3600
        )

    assert list(cache) == ["https://h2", "https://h3", "https://h4"]


def test_expired_robots_entries_go_before_fresh_ones(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    monkeypatch.setattr(website_fetch, "ROBOTS_CACHE_MAX_HOSTS", 3)
    cache: dict[str, tuple[float, RobotsRules]] = {
        "https://fresh": (5000.0, RobotsRules()),
        "https://old-1": (0.0, RobotsRules()),
        "https://old-2": (0.0, RobotsRules()),
    }

    website_fetch._remember(cache, "https://new", (5000.0, RobotsRules()), 5000.0, 3600)

    assert list(cache) == ["https://fresh", "https://new"]


# --- robots percent-escapes ---------------------------------------------------------


@pytest.mark.parametrize("path", ["/%6denu", "/%6Denu/today", "/men%75"])
def test_an_escaped_path_does_not_slip_past_a_disallow(path: str) -> None:
    rules = parse_robots("User-agent: *\nDisallow: /menu\n")

    assert rules.allows(path) is False


def test_an_escaped_rule_matches_the_plain_path() -> None:
    rules = parse_robots("User-agent: *\nDisallow: /%6Denu\n")

    assert rules.allows("/menu") is False
    assert rules.allows("/about") is True


def test_reserved_escapes_stay_escaped_and_compare_case_insensitively() -> None:
    rules = parse_robots("User-agent: *\nDisallow: /a%2fb\n")

    assert rules.allows("/a%2Fb") is False
    assert rules.allows("/a/b") is True
    assert normalise_escapes("/a%2fb") == "/a%2Fb"


def test_non_ascii_rules_match_their_utf8_escapes() -> None:
    rules = parse_robots("User-agent: *\nDisallow: /תפריט\n")

    assert rules.allows("/%D7%AA%D7%A4%D7%A8%D7%99%D7%98") is False
    assert normalise_escapes("/\ud800") == "/%ED%A0%80"
