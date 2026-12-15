#!/usr/bin/env bash
# Decides whether this run needs the macOS jobs, and prints `run` or `skip`.
#
# macOS runs only at release time (tags, release/** branches, manual runs)
# until our own macOS test VMs take over. The rules:
#   workflow_dispatch                        -> run
#   push of a tag, or to a release/* branch  -> run
#   every other event                        -> skip (pull requests from this
#                                               repository or a fork, pushes to
#                                               the default branch, schedules)
#
# Inputs (environment): EVENT_NAME and REF (github.event_name, github.ref).
set -uo pipefail

case "${EVENT_NAME:-}" in
  workflow_dispatch) echo run ;;
  push)
    case "${REF:-}" in
      refs/tags/*|refs/heads/release/*) echo run ;;
      *) echo skip ;;
    esac ;;
  *) echo skip ;;
esac
