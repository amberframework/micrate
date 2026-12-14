#!/usr/bin/env bash
# Decides whether this run needs the macOS jobs, and prints `run` or `skip`.
#
# macOS jobs run on a pull request only when it changes platform-specific
# code; the full macOS suite runs at release time. The rules:
#   workflow_dispatch                        -> run
#   push of a tag, or to a release/* branch  -> run
#   any other push (the default branch)      -> skip
#   pull request from another repository     -> run (fork PRs are not filtered)
#   same-repository pull request             -> run when a changed path matches
#                                               MACOS_PATHS, or a changed .cr file
#                                               holds platform code (at the base
#                                               or at the head); otherwise skip
#   any input it cannot read                 -> run
#
# Inputs (environment): EVENT_NAME, REF, BASE_REPO, HEAD_REPO, BASE_SHA,
# HEAD_SHA, and MACOS_PATHS (extended regular expressions, one per line,
# matched against repository-relative paths). The workflow keeps MACOS_PATHS
# next to the job that calls this script.
set -uo pipefail

decide() { echo "$1"; exit 0; }

# Platform code inside a Crystal file: an OS or architecture flag, a C
# binding (`lib`, `fun`, `@[Link]`, LibC), in macro or runtime form.
PLATFORM_CODE='flag\?\(\s*:?"?(darwin|macos|apple|ios|iphone|tvos|watchos|visionos|linux|unix|win32|windows|bsd|freebsd|openbsd|netbsd|dragonfly|android|gnu|musl|aarch64|arm|arm64|armhf|x86_64|i386|bits32|bits64|wasm32|wasi|solaris)\b|^\s*lib\s+[A-Z]|@\[Link\b|\bLibC\b|^\s*fun\s+[a-z_]'

case "${EVENT_NAME:-}" in
  workflow_dispatch) decide run ;;
  push)
    case "${REF:-}" in
      refs/tags/*|refs/heads/release/*) decide run ;;
      refs/heads/*) decide skip ;;
      *) decide run ;;
    esac ;;
  pull_request) ;;
  *) decide run ;;
esac

[ -n "${BASE_REPO:-}" ] && [ "${HEAD_REPO:-}" = "${BASE_REPO}" ] || decide run
sha='^[0-9a-f]{40}$'
[[ "${BASE_SHA:-}" =~ $sha && "${HEAD_SHA:-}" =~ $sha ]] || decide run
[ -n "${MACOS_PATHS:-}" ] || decide run

paths_file="$(mktemp)"
trap 'rm -f "$paths_file"' EXIT
git diff --no-renames --name-only "${BASE_SHA}...${HEAD_SHA}" -- > "$paths_file" 2>/dev/null || decide run
[ -s "$paths_file" ] || decide run

patterns="$(printf '%s\n' "$MACOS_PATHS" | sed '/^[[:space:]]*$/d')"
[ -n "$patterns" ] || decide run
if grep -qE -f <(printf '%s\n' "$patterns") "$paths_file"; then
  decide run
fi

merge_base="$(git merge-base "$BASE_SHA" "$HEAD_SHA" 2>/dev/null)" || decide run
# A changed .cr file is read at the merge base and at the head. A file that
# cannot be read at either commit (absent from both, or its blob cannot be
# fetched into this partial clone) runs macOS.
while IFS= read -r path; do
  case "$path" in *.cr) ;; *) continue ;; esac
  found=0
  for commit in "$merge_base" "$HEAD_SHA"; do
    git cat-file -e "${commit}:${path}" 2>/dev/null || continue
    found=1
    source="$(git show "${commit}:${path}" 2>/dev/null)" || decide run
    # A here-string, not a pipe: with pipefail, grep -q closing a pipe early
    # on a large file would turn a match into a failure.
    if grep -qE "$PLATFORM_CODE" <<< "$source"; then
      decide run
    fi
  done
  [ "$found" -eq 1 ] || decide run
done < "$paths_file"

decide skip
