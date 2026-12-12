<!-- The pull request check needs a link to an issue you claimed with /claim: write `Closes #N` (or `Part of #N`). For a typo or a broken link, write `No issue: <why, in a few words>` instead. A person decides the merge. -->

## Issue
Closes #<!-- number -->

<!-- The pull request check needs a link to an issue you claimed with /claim: write `Closes #N` (or `Part of #N`). For a typo or a broken link, write `No issue: <why, in a few words>` instead. A person decides the merge. -->

## Issue
Closes #<!-- number -->

<!-- Keep every heading. Write "None" under a heading that has nothing. The pull request check needs a link to an issue you claimed with /claim: write `Closes #N` (or `Part of #N` when the issue has more items). For a typo or a broken link, write `No issue: <why, in a few words>` instead. A person decides the merge. -->

## Issue
Closes #<!-- number -->

## What
<!-- One to three sentences naming the types, methods or commands this changes. -->

## Why
<!-- The problem and its evidence (failing spec, measurement, report), readable without opening the issue. -->

## How to verify
**Before:** <!-- what happened on the parent commit -->
**After:** <!-- what happens now, and the command or spec that shows it -->

## Testing
<!-- Each new or changed spec and what it covers. A deleted or loosened spec: the reason. -->

## Upgrade notes
<!-- Each public method, setting or default that changed, and what an app must do on upgrade. "None" when nothing changed. -->

## Checklist
- [ ] I read the issue, its comments and linked pull requests again just before opening this
- [ ] New public methods have doc comments and full type signatures
- [ ] The specs and `crystal tool format --check` pass in CI on this pull request
- [ ] Dependency changes are pinned to an exact version and the lockfile carries the checksum
- [ ] No debug output, secrets or unrelated files
- [ ] Results that ran only on my machine are labeled unverified
