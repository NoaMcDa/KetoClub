#!/usr/bin/env bash
# The checks CI runs on this folder (#666): shellcheck over every script and
# the kill switch's unit tests, and every script run against a stand-in
# gcloud (tests/smoke_test.sh). Needs no Google credentials and no network.
set -euo pipefail
cd "$(dirname "$0")"

echo "== bash -n"
for script in ./*.sh ../cloud_setup.sh tests/*.sh tests/fakes/*; do
  bash -n "${script}"
done

echo "== shellcheck"
if command -v shellcheck >/dev/null; then
  shellcheck --external-sources --source-path=SCRIPTDIR ./*.sh ../cloud_setup.sh tests/*.sh tests/fakes/*
else
  echo "shellcheck is not installed; skipped (CI has it)"
fi

echo "== kill switch unit tests"
python3 -m unittest discover --start-directory kill_switch --top-level-directory kill_switch

echo "== smoke test (stand-in gcloud)"
tests/smoke_test.sh

echo "All deploy checks passed."
