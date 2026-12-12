<!-- Keep each heading. In Issue, link up to ten claimed issues. Maintainers with write access fixing a typo or broken link may replace the example with No issue: followed by at least three words on that line. -->

## Issue
Closes #<!-- number -->

## What
<!-- One to three sentences naming the types, methods or commands this changes. -->

## Scope
<!-- Identify the behavior or documentation affected. -->

## Files in reading order
<!-- List each changed path and what changed there. -->

## Boundaries
| Input | Smallest valid | Largest valid | Outside or missing | Expected error |
|---|---|---|---|---|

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
- [ ] The specs and `crystal-alpha tool format --check` pass in CI on this pull request
- [ ] Dependency changes are pinned to an exact version and the lockfile carries the checksum
- [ ] No debug output, secrets or unrelated files
- [ ] Results that ran only on my machine are labeled unverified
