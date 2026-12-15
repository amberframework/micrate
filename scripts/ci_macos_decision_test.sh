#!/usr/bin/env bash
# Tests scripts/ci_macos_decision.sh against each event it can see, then
# checks the wiring of every workflow that calls it.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
script="$root/scripts/ci_macos_decision.sh"

failures=0
check() { # name expected [env assignments...]
  local name="$1" expected="$2"; shift 2
  local actual
  actual="$(env -i PATH="$PATH" "$@" bash "$script")"
  if [ "$actual" = "$expected" ]; then echo "ok   $name -> $actual"
  else echo "FAIL $name: expected $expected, got $actual"; failures=$((failures + 1)); fi
}

# Release time runs macOS.
check "workflow_dispatch" run EVENT_NAME=workflow_dispatch REF=refs/heads/main
check "workflow_dispatch on a release branch" run EVENT_NAME=workflow_dispatch REF=refs/heads/release/2.0
check "push of a tag" run EVENT_NAME=push REF=refs/tags/v2.0.0
check "push of a nested tag" run EVENT_NAME=push REF=refs/tags/release/v2.0.0
check "push to a release branch" run EVENT_NAME=push REF=refs/heads/release/2.0
check "push to a nested release branch" run EVENT_NAME=push REF=refs/heads/release/2.0/hotfix

# Everything else skips it.
check "same-repository pull request" skip EVENT_NAME=pull_request REF=refs/pull/12/merge
check "fork pull request" skip EVENT_NAME=pull_request REF=refs/pull/13/merge
check "pull_request_target" skip EVENT_NAME=pull_request_target REF=refs/heads/main
check "push to main" skip EVENT_NAME=push REF=refs/heads/main
check "push to master" skip EVENT_NAME=push REF=refs/heads/master
check "push to develop" skip EVENT_NAME=push REF=refs/heads/develop
check "push to a branch named like a release" skip EVENT_NAME=push REF=refs/heads/releases/2.0
check "push to a branch named release" skip EVENT_NAME=push REF=refs/heads/release
check "push with no REF" skip EVENT_NAME=push
check "push with a ref outside refs/" skip EVENT_NAME=push REF=main
check "schedule" skip EVENT_NAME=schedule REF=refs/heads/main
check "merge_group" skip EVENT_NAME=merge_group REF=refs/heads/gh-readonly-queue/main/pr-1
check "release event" skip EVENT_NAME=release REF=refs/tags/v2.0.0
check "no event" skip

# Every workflow that runs the decision keeps its macOS jobs behind it.
workflows=()
for file in "$root"/.github/workflows/*.yml; do
  grep -q 'scripts/ci_macos_decision\.sh' "$file" && workflows+=("$file")
done
if [ "${#workflows[@]}" -eq 0 ]; then
  echo "FAIL no workflow runs scripts/ci_macos_decision.sh"; failures=$((failures + 1))
else
  ruby "$root/scripts/ci_macos_workflow_check.rb" "${workflows[@]}" || failures=$((failures + 1))
fi

[ "$failures" -eq 0 ] || { echo "$failures failing case(s)"; exit 1; }
echo "all cases pass"
