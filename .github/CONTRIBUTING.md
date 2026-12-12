# Contributing to Micrate

Thank you for helping. Micrate is part of the [Amber](https://github.com/amberframework/amber) family and follows Amber's contributor process, the same steps for people and for coding agents. Work targets the `master` branch. Follow the [Code of Conduct](CODE_OF_CONDUCT.md).

## The steps

1. **Start from an issue.** Search open and closed issues and pull requests first. If none fits, [open one](https://github.com/amberframework/micrate/issues/new/choose) in the shape its form asks for, and wait for a maintainer to confirm it before you write code. A typo or a broken link needs no issue.
2. **Read it all.** Read the issue, every comment on it, and its linked pull requests. If someone has claimed it, or an open pull request already fixes it, pick another issue or ask whether they want help.
3. **Claim it.** Comment `/claim` on a line of its own. A workflow assigns you and adds the `claimed` label. Comment `/release` on a line of its own when you stop, so someone else can take it.
4. **Build it small.** One issue, one branch, one pull request. Write the spec that fails first, then the change that makes it pass. Run `minecart install --frozen`, then `crystal spec`.
5. **Open the pull request.** Fill in the template and write `Closes #N` (or `Part of #N` when the issue has more items) in the description. The check named *Pull request links an issue its author claimed* runs on every pull request and fails without that link. For a typo or a broken link, write `No issue: <why>` instead.
6. **Review.** A fresh reviewer, a person or an agent that did not write the change, reviews every pull request, using [Amber's review criteria](https://github.com/amberframework/amber/blob/v2-dev/.claude/skills/code-review/SKILL.md). A pull request merges when its review has no MAJOR finding on the head it names.

## Checks that run on every pull request

| Check | What it does |
|---|---|
| CI | Runs the formatter, the build and the specs. |
| Pull request links an issue its author claimed | Reads the description. The linked issue must be open, carry the `claimed` label and be assigned to the author. |

## How claims work

- `/claim` assigns you and adds the `claimed` label, when nobody holds the issue.
- `/release` gives the claim up (the holder or a maintainer).
- A claimed issue stays with its holder. To help, ask on the issue.

## Pins and checksums

Every dependency, tool and action is pinned to an exact version and checked against a hash. A workflow action is pinned by its full commit SHA, with the version in a comment.

## Questions

Ask in [Discord](https://discord.gg/vwvP5zakSn) or [Discussions](https://github.com/amberframework/amber/discussions). Security problems go to [private vulnerability reporting](https://github.com/amberframework/micrate/security/advisories/new), never to a public issue.
