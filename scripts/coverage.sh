#!/usr/bin/env bash
# Measures the line coverage of src/ with kcov: builds the specs with debug
# information, runs them under kcov, and checks the result against the floor
# in .coverage-floor (scripts/coverage_report.cr). The coverage job in CI runs
# it; it needs crystal and kcov on PATH and the shards installed.
#
#   scripts/coverage.sh                 every spec file
#   scripts/coverage.sh SPEC_FILE...    only these (a partial measurement)
#
# COVERAGE_DIR (default: coverage) holds the spec binary and kcov's output.
set -euo pipefail

out="${COVERAGE_DIR:-coverage}"
rm -rf "$out"
mkdir -p "$out"

if [ "$#" -gt 0 ]; then
  list_of_spec_files=("$@")
else
  mapfile -t list_of_spec_files < <(find spec -name '*_spec.cr' | LC_ALL=C sort)
fi

crystal run scripts/coverage_report.cr -- --self-test
crystal build --debug -o "$out/specs" "${list_of_spec_files[@]}"

# kcov ends with the spec run's status; the report runs either way, so a
# failing spec still shows the coverage it reached.
spec_status=0
kcov --include-path="$PWD/src" "$out/kcov" "$out/specs" --no-color || spec_status=$?

floor_arguments=()
if [ -f .coverage-floor ]; then floor_arguments=(.coverage-floor); fi
report_status=0
crystal run scripts/coverage_report.cr -- "$out/kcov/specs/coverage.json" "${floor_arguments[@]}" || report_status=$?

if [ "$spec_status" -ne 0 ]; then
  echo "coverage: the specs failed under kcov (status $spec_status)" >&2
  exit "$spec_status"
fi
exit "$report_status"
