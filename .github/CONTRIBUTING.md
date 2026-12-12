# Contributing to Micrate

Thank you for helping. Micrate is part of the [Amber](https://github.com/amberframework/amber) family and follows Amber's contributor process, the same steps for people and for coding agents. Work targets the `master` branch. Follow the [Code of Conduct](CODE_OF_CONDUCT.md).

## The steps

1. **Start from an issue.** Search open and closed issues and pull requests first. If none fits, [open one](https://github.com/amberframework/micrate/issues/new/choose) in the shape its form asks for, and wait for a maintainer to confirm it before you write code. Maintainers with write access may request an exception for a typo or a broken link.
2. **Read it all.** Read the issue, every comment on it, and its linked pull requests. If someone has claimed it, or an open pull request already fixes it, pick another issue or ask whether they want help.
3. **Claim it.** Comment `/claim` on a line of its own. A workflow assigns you and adds the `claimed` label. Comment `/release` on a line of its own when you stop, so someone else can take it.
4. **Build it small.** One issue, one branch, one pull request. Write the spec that fails first, then the change that makes it pass. Run `minecart install --frozen`, then `crystal-alpha spec`.
5. **Open the pull request.** Fill in the template and write `Closes #N` (or `Part of #N` when the issue has more items) in the description. The check named *Pull request links an issue its author claimed* runs on every pull request and fails without that link. Maintainers with write access may write `No issue: fix a typo` with at least three words after the colon instead. The check verifies the author has write access. A maintainer must review each exemption, including the one-time rollout of this workflow.
6. **Review.** A fresh reviewer, a person or an agent that did not write the change, reviews every pull request, using [Amber's review criteria](https://github.com/amberframework/amber/blob/v2-dev/.claude/skills/code-review/SKILL.md). A pull request merges when its review has no MAJOR finding on the head it names.

## Checks that run on every pull request

| Check | What it does |
|---|---|
| CI | Runs the formatter, the build and the specs. |
| Pull request links an issue its author claimed | Reads the description. The linked issue must be open, carry the `claimed` label and be assigned to the author. |

## How claims work

- `/claim` assigns you and adds the `claimed` label, when nobody holds the issue.
- `/release` removes your own assignment. Maintainers with write access use `/release-all` to release everyone.
- A claimed issue stays with its holder. To help, ask on the issue.

## Pins and checksums

Every dependency, tool and action is pinned to an exact version and checked against a hash. A workflow action is pinned by its full commit SHA, with the version in a comment.

## Questions

Ask in [Discord](https://discord.gg/vwvP5zakSn) or [Discussions](https://github.com/amberframework/amber/discussions). Security problems go to [private vulnerability reporting](https://github.com/amberframework/micrate/security/advisories/new), never to a public issue.

## Pull request inputs

Under `## Issue`, write `Closes #N` or `Part of #N` for each of up to ten distinct issues in this repository. Only a maintainer with write access may use `No issue:` followed by at least three words on the same line. A reason never overrides a linked issue anywhere in the description. Dependabot is exempt.

Use one command per comment. Commands queue by issue. A linked issue must have exactly one assignee. Resolve multiple assignments before submitting a pull request. Retry `/claim` if assignment succeeds but the label is missing. A holder's `/release` removes only their assignment. Only a maintainer with write access can use `/release-all` to release everyone. Check current ownership before retrying an interrupted command.

Run `node --test .github/contributor.test.cjs` from the repository root with Node.js and Ruby to exercise both workflow scripts against simulated GitHub responses.
