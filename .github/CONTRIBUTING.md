# Contributing to Micrate

Thank you for helping. Micrate is part of the [Amber](https://github.com/amberframework/amber) family. Work targets the `master` branch. Follow the [Code of Conduct](CODE_OF_CONDUCT.md).

We follow [Amber’s contributor process](https://github.com/amberframework/amber/blob/v2-dev/.github/CONTRIBUTING.md). The shared workflow is coming. Until it arrives, contributors and maintainers coordinate on the issue and reviewers check the issue link by hand.

## The steps

1. **Start from an issue.** Search open and closed issues and pull requests first. If none fits, [open one](https://github.com/amberframework/micrate/issues/new/choose) in the shape its form asks for, and wait for a maintainer to confirm it before you write code. Maintainers with write access may request an exception for a typo or a broken link.
2. **Read it all.** Read the issue, every comment on it, and its linked pull requests. If someone has claimed it, or an open pull request already fixes it, pick another issue or ask whether they want help.
3. **Coordinate on the issue.** Share your plan and wait for a maintainer to confirm who will take it. Leave a progress note if you stop.
4. **Build it small.** One issue, one branch, one pull request. Write the spec that fails first, then the change that makes it pass. Run `minecart install --frozen`, then `crystal-alpha spec`.
5. **Open the pull request.** Under **Issue**, write `Closes #N` for a complete fix or `Part of #N` for a partial one. Replace `N` with the issue number. Explain any permitted exception with `No issue:` and a short reason.
6. **Review.** A fresh reviewer, a person or an agent that did not write the change, reviews every pull request, using [Amber's review criteria](https://github.com/amberframework/amber/blob/v2-dev/.claude/skills/code-review/SKILL.md). Resolve the findings and wait for passing CI and a fresh review of the latest commit before merging.

## Pins and checksums

Every dependency, tool and action is pinned to an exact version and checked against a hash. A workflow action is pinned by its full commit SHA, with the version in a comment.

## Questions

Ask in [Discord](https://discord.gg/vwvP5zakSn) or [Discussions](https://github.com/amberframework/amber/discussions). One kind of question is an issue: a gap in a Micrate guide (a missing step or example) goes to the [Documentation question](https://github.com/amberframework/micrate/issues/new?template=question.yml) form. Security problems go to [private vulnerability reporting](https://github.com/amberframework/micrate/security/advisories/new), never to a public issue.
