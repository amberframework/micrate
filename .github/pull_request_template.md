<!-- Link the issue with Closes #N or Part of #N. Explain any exception allowed by CONTRIBUTING.md. -->

## Issue
Closes #<!-- number -->

## What
<!-- One to three sentences naming the types, methods or commands this changes. -->

## Scope
<!-- Identify the behavior or documentation affected. -->

## Files in reading order
<!-- List each changed path and what changed there. -->

## Boundaries
<!-- Name the spec and any published standard that defines each boundary. -->
| Input | Smallest valid | Largest valid | Outside or missing | Expected error | Spec |
|---|---|---|---|---|---|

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
- [ ] I reread the issue, comments and linked pull requests or explained the permitted exception under Issue
- [ ] New public methods have doc comments and full type signatures
- [ ] The specs and `crystal-alpha tool format --check` pass in CI on this pull request
- [ ] Dependency changes are pinned to an exact version and the lockfile carries the checksum
- [ ] No debug output, secrets or unrelated files
- [ ] Results that ran only on my machine are labeled unverified
