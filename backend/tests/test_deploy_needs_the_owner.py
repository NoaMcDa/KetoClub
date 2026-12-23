"""Nothing deploys without the owner (D65): the workflow starts by hand
only, and Google trusts only a run she approved."""

import re
from pathlib import Path

_REPO = Path(__file__).resolve().parents[2]
_WORKFLOW = (_REPO / ".github/workflows/deploy-backend.yml").read_text("utf-8")


def test_the_deploy_workflow_has_no_trigger_but_the_button() -> None:
    triggers = re.search(r"^on:\n((?:  .*\n)+)", _WORKFLOW, re.M)

    assert triggers is not None
    assert triggers.group(1).split() == ["workflow_dispatch:"]


def test_the_deploy_job_waits_for_the_checks_and_the_approval() -> None:
    deploy = _WORKFLOW[_WORKFLOW.index("\n  deploy:\n") :]

    assert "needs: check" in deploy
    assert "environment: production" in deploy
    assert "github.actor == github.repository_owner" in _WORKFLOW
    assert "required_reviewers" in _WORKFLOW


def test_google_trusts_the_approved_environment_not_a_branch() -> None:
    guide = (_REPO / "docs/DEPLOY_CLOUD_RUN.md").read_text("utf-8")

    assert "assertion.environment=='production'" in guide
    assert "assertion.ref==" not in guide


def test_no_other_workflow_can_reach_google() -> None:
    folder = _REPO / ".github/workflows"
    others = [f for f in folder.glob("*.yml") if f.name != "deploy-backend.yml"]

    assert others
    for workflow in others:
        text = workflow.read_text("utf-8")
        assert "id-token: write" not in text
        assert "google-github-actions/auth" not in text
