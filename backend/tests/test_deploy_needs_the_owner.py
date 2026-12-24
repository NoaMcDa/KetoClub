"""Nothing deploys without the owner (D65): the workflow starts by hand
only, and Google trusts only a run she approved."""

import re
import subprocess
import textwrap
from pathlib import Path

import pytest

_REPO = Path(__file__).resolve().parents[2]
_WORKFLOW = (_REPO / ".github/workflows/deploy.yml").read_text("utf-8")


def test_the_deploy_workflow_has_no_trigger_but_the_button() -> None:
    triggers = re.search(r"^on:\n((?:  .*\n)+)", _WORKFLOW, re.M)

    assert triggers is not None
    assert re.findall(r"^  (\w+):", triggers.group(1), re.M) == ["workflow_dispatch"]


def test_each_deploy_job_waits_for_the_checks_and_the_approval() -> None:
    jobs = re.split(
        r"^  (\w+):\n", _WORKFLOW[_WORKFLOW.index("\njobs:\n") :], flags=re.M
    )

    assert jobs[1::2] == ["check", "web", "server"]
    for deploy in jobs[4::2]:
        assert "needs: check" in deploy
        assert "environment: production" in deploy
    assert "github.actor == github.repository_owner" in _WORKFLOW
    assert "required_reviewers" in _WORKFLOW


def test_google_trusts_the_approved_environment_not_a_branch() -> None:
    guide = (_REPO / "docs/DEPLOY_CLOUD_RUN.md").read_text("utf-8")

    assert "assertion.environment=='production'" in guide
    assert "assertion.ref==" not in guide


def test_with_no_bundle_address_the_server_goes_up_without_keton() -> None:
    build = _WORKFLOW[_WORKFLOW.index("name: Build and push the image") :]

    assert 'if [[ -z "${MODEL_BUNDLE_URL}" ]]; then\n            NO_BUNDLE=1' in build
    assert build.index("NO_BUNDLE=1") < build.index("MODEL_BUNDLE_TOKEN=")


def test_no_other_workflow_can_reach_google() -> None:
    folder = _REPO / ".github/workflows"
    others = [f for f in folder.glob("*.yml") if f.name != "deploy.yml"]

    assert others
    for workflow in others:
        text = workflow.read_text("utf-8")
        assert "id-token: write" not in text
        assert "google-github-actions/auth" not in text


def test_the_web_app_goes_to_a_project_that_cannot_be_billed() -> None:
    assert '"${WEB_PROJECT_ID}" == "${{ vars.GCP_PROJECT_ID }}"' in _WORKFLOW
    assert "deploy --only hosting" in _WORKFLOW


def test_the_app_and_the_server_must_agree() -> None:
    check, rest = _WORKFLOW.split("\n  web:\n")
    web, server = rest.split("\n  server:\n")

    assert "run: deploy/check_preferences.sh" in check
    app_half = (
        "KETOCLUB_DIET_PREFERENCES",
        "KETOCLUB_FACTS_PROVIDER",
        "KETOCLUB_PHOTOS_PROVIDER",
        "KETOCLUB_HISTORY_SYNC",
    )
    server_half = ("FACTS_ENGINE", "FACTS_MODEL", "HISTORY_SYNC")
    # The check reads the very variables that each half is deployed with.
    for names, deploy in ((app_half, web), (server_half, server)):
        for name in names:
            line = f" {name}: ${{{{ vars.{name} }}}}\n"
            assert line in check, name
            assert line in deploy, name


_GOOGLE = ("GCP_PROJECT_ID", "GCP_WIF_PROVIDER", "GCP_DEPLOY_SA")


@pytest.mark.parametrize("missing", [(), *((name,) for name in _GOOGLE), _GOOGLE])
def test_a_deploy_with_no_link_to_google_stops_and_says_what_is_missing(
    missing: tuple[str, ...],
) -> None:
    check = _WORKFLOW[_WORKFLOW.index("\n  check:\n") : _WORKFLOW.index("\n  web:\n")]
    first = check.split("      - ")[1]
    assert first.startswith("name: Stop unless Google is connected\n")
    for name in _GOOGLE:
        assert f"{name}: ${{{{ vars.{name} }}}}\n" in first
    script = textwrap.dedent(first.split("run: |\n")[1])

    # GitHub passes a variable that is not set as an empty one.
    done = subprocess.run(
        ["bash", "-e", "-o", "pipefail", "-c", script],
        env={name: "" if name in missing else "set" for name in _GOOGLE},
        capture_output=True,
        text=True,
        check=False,
    )

    assert done.returncode == (1 if missing else 0)
    named = re.findall(r"^::error::the repository variable (\w+) ", done.stdout, re.M)
    assert tuple(named) == missing


def test_the_owner_check_stands_by_itself() -> None:
    assert "    if: github.actor == github.repository_owner\n" in _WORKFLOW
