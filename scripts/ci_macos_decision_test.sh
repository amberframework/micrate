#!/usr/bin/env bash
# Tests scripts/ci_macos_decision.sh against fixture histories.
set -euo pipefail
script="$(cd "$(dirname "$0")" && pwd)/ci_macos_decision.sh"
root="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cd "$work"
git init -q
git config user.name AgentC
git config user.email agent_c@agentc.consulting
mkdir -p src/app spec docs .github/workflows ext
printf 'module App\n  def self.run; end\nend\n' > src/app/plain.cr
printf 'module App\n  {%% if flag?(:darwin) %%}\n  X = 1\n  {%% end %%}\nend\n' > src/app/darwin_only.cr
printf 'describe App do\nend\n' > spec/app_spec.cr
printf '# Docs\n' > docs/guide.md
printf 'name: CI\n' > .github/workflows/ci.yml
git add -A && git commit -qm base
base="$(git rev-parse HEAD)"

# The cases run against the list CI uses, read from the workflow.
export MACOS_PATHS="$(ruby "$root/scripts/ci_macos_workflow_check.rb" paths "$root/.github/workflows/ci.yml")" || exit 1
failures=0
check() { # name expected [env assignments...] -- with HEAD_SHA set by caller
  local name="$1" expected="$2"; shift 2
  local actual
  actual="$(env "$@" bash "$script")"
  if [ "$actual" = "$expected" ]; then echo "ok   $name -> $actual"
  else echo "FAIL $name: expected $expected, got $actual"; failures=$((failures + 1)); fi
}
pr() { # name expected head_sha [extra env]
  local name="$1" expected="$2" head="$3"; shift 3
  check "$name" "$expected" EVENT_NAME=pull_request BASE_REPO=o/r HEAD_REPO=o/r BASE_SHA="$base" HEAD_SHA="$head" "$@"
}
branch() { git checkout -q -B "$1" "$base"; }
commit() { git add -A && git commit -qm "$1" && git rev-parse HEAD; }

branch spec-only;  printf 'it "x" { }\n' >> spec/app_spec.cr; h="$(commit spec)";      pr "spec-only change" skip "$h"
branch docs-only;  printf 'more\n' >> docs/guide.md;           h="$(commit docs)";      pr "docs-only change" skip "$h"
branch plain-src;  printf '# note\n' >> src/app/plain.cr;      h="$(commit plain)";     pr "source without platform code" skip "$h"
branch flag-file;  printf '# note\n' >> src/app/darwin_only.cr; h="$(commit flag)";     pr "file with flag?(:darwin)" run "$h"
branch flag-added; printf '{%% if flag?(:unix) %%}{%% end %%}\n' >> src/app/plain.cr; h="$(commit add)"; pr "flag?(:unix) added" run "$h"
branch arm64-added; printf '{%% if flag?(:arm64) %%}{%% end %%}\n' >> src/app/plain.cr; h="$(commit arm64)"; pr "flag?(:arm64) added" run "$h"
branch flag-gone;  git rm -q src/app/darwin_only.cr;           h="$(commit gone)";      pr "platform file deleted" run "$h"
branch lib-added;  printf 'lib LibFoo\n  fun foo : Int32\nend\n' > src/app/binding.cr; h="$(commit lib)"; pr "lib binding added" run "$h"
branch link-added; printf '@[Link("z")]\n' > src/app/linked.cr; h="$(commit link)";    pr "@[Link] added" run "$h"
branch c-source;   printf 'int x;\n' > ext/shim.c;               h="$(commit c)";         pr "C source" run "$h"
branch workflow;   printf '# x\n' >> .github/workflows/ci.yml;  h="$(commit wf)";        pr "workflow change" run "$h"
branch manifest;   printf 'name: app\n' > shard.yml;            h="$(commit shard)";     pr "shard.yml change" run "$h"
branch release-flag; printf '{%% if flag?(:release) %%}{%% end %%}\n' >> src/app/plain.cr; h="$(commit rel)"; pr "non-platform flag" skip "$h"
# Micrate's own platform paths: the SQLite run lock, the CLI wrapper and the
# scripts the macOS job runs. A neighbor of each still skips.
branch sqlite-lock; mkdir -p src/micrate/db; printf '# note\n' > src/micrate/db/sqlite3.cr; h="$(commit sqlite)"; pr "SQLite run lock (flock)" run "$h"
branch pg-driver;  mkdir -p src/micrate/db; printf '# note\n' > src/micrate/db/postgres.cr; h="$(commit pg)"; pr "Postgres driver without platform code" skip "$h"
branch wrapper;    printf '# note\n' > src/micrate-wrapper.cr; h="$(commit wrapper)"; pr "CLI wrapper" run "$h"
branch mac-script; mkdir -p scripts; printf '# x\n' > scripts/exercise_cli.sh; h="$(commit script)"; pr "script the macOS job runs" run "$h"
branch linux-script; mkdir -p scripts; printf '# x\n' > scripts/exercise_as_dependency.sh; h="$(commit lscript)"; pr "script only Linux runs" skip "$h"
branch spec-only2; printf 'it "y" { }\n' >> spec/app_spec.cr; h="$(commit spec2)"

pr "fork pull request" run "$h" HEAD_REPO=someone/r
pr "missing base repo" run "$h" BASE_REPO=
pr "malformed head sha" run "${h:0:39}"
pr "unknown head sha" run "$(printf 'f%.0s' {1..40})"
pr "empty path list" run "$h" MACOS_PATHS=
pr "no changes" run "$base"
check "workflow_dispatch" run EVENT_NAME=workflow_dispatch
check "push to tag" run EVENT_NAME=push REF=refs/tags/v2.0.0
check "push to release branch" run EVENT_NAME=push REF=refs/heads/release/2.0
check "push to default branch" skip EVENT_NAME=push REF=refs/heads/main
check "unknown event" run EVENT_NAME=merge_group
check "no event" run EVENT_NAME=
check "push with no REF" run EVENT_NAME=push REF=
check "push with a ref outside refs/" run EVENT_NAME=push REF=main
# A file larger than a pipe buffer with its platform code near the top, so
# a reader that stops at the first match leaves most of the file unread.
branch large-file; { printf '{%% if flag?(:darwin) %%}{%% end %%}\n'; for i in $(seq 1 4000); do printf '# filler line %05d of a large source file\n' "$i"; done; } > src/app/large.cr; git add -A; git commit -qm large-base; large_base="$(git rev-parse HEAD)"; printf '# note\n' >> src/app/large.cr; h="$(commit large)"
check "large file (over 64 KB) with flag?(:darwin) near the top" run EVENT_NAME=pull_request BASE_REPO=o/r HEAD_REPO=o/r BASE_SHA="$large_base" HEAD_SHA="$h"
branch libc-call; printf 'module App\n  PID = LibC.getpid\nend\n' > src/app/plain.cr; h="$(commit libc)"; pr "LibC call added" run "$h"
branch fun-added; printf 'fun app_callback(value : Int32) : Int32\n  value\nend\n' > src/app/callback.cr; h="$(commit fun)"; pr "top-level fun added" run "$h"

# A changed file whose blob cannot be read runs macOS: a partial clone
# (as CI checks out with filter: blob:none) whose remote is gone.
branch unreadable; printf '# note\n' >> src/app/plain.cr; h="$(commit unreadable)"
pr "plain change, blob readable" skip "$h"
remote="$(mktemp -d)"
git clone -q --bare "$work" "$remote/origin.git"
git -C "$remote/origin.git" config uploadpack.allowFilter true
git clone -q --filter=blob:none --no-checkout "file://$remote/origin.git" "$remote/partial"
rm -rf "$remote/origin.git"
cd "$remote/partial"
pr "plain change, blob unreadable" run "$h"
cd "$work"
rm -rf "$remote"

ruby "$root/scripts/ci_macos_workflow_check.rb" check "$root/.github/workflows/ci.yml" || failures=$((failures + 1))

[ "$failures" -eq 0 ] || { echo "$failures failing case(s)"; exit 1; }
echo "all cases pass"
