#!/usr/bin/env bash
# The checks CI runs on this folder (#707, D60): shellcheck, the unit tests
# of web_headers.py, and build.sh against a stand-in flutter. No Flutter,
# no Cloudflare account, no network.
set -euo pipefail
cd "$(dirname "$0")"

echo "== bash -n"
for script in ./*.sh tests/*.sh tests/fakes/*; do
  bash -n "${script}"
done

echo "== shellcheck"
if command -v shellcheck >/dev/null; then
  shellcheck ./*.sh tests/*.sh tests/fakes/*
else
  echo "shellcheck is not installed; skipped (CI has it)"
fi

echo "== web_headers.py unit tests"
python3 -m unittest discover --start-directory . --top-level-directory .

echo "== smoke test (stand-in flutter)"
tests/smoke_test.sh

echo "All Cloudflare Pages checks passed."
