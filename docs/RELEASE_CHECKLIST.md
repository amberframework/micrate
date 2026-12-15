# Micrate Release Checklist

Pull requests and default-branch pushes skip macOS until our own macOS test
VMs take over, so macOS runs on the exact commit that gets tagged.

1. Set `version:` in `shard.yml`. Commit it on `release/X.Y.Z`, or merge the
   release pull request to `master` once CI is green.
2. Run the macOS workflow manually on that exact commit
   (`gh workflow run ci.yml -R amberframework/micrate --ref <release branch or commit's branch>`,
   or Actions > CI > Run workflow) and wait for every macOS job ("Specs on
   Apple Silicon") to pass. A manual run tests the branch head, so list the
   manual run on the full SHA you will tag
   (`gh run list -R amberframework/micrate --workflow ci.yml -e workflow_dispatch -c <full sha>`)
   and confirm it passed. If the commit changes, run it again.
3. Tag only the commit whose macOS run passed, as `v<version>`, push the tag,
   and publish the GitHub release with the commit hash, the tarball and its
   sha256.
