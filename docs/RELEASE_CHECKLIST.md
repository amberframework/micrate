# Micrate Release Checklist

1. Run the macOS workflow manually on the release commit
   (`gh workflow run ci.yml -R amberframework/micrate --ref <release branch or commit's branch>`,
   or Actions > CI > Run workflow) and wait for every macOS job ("Specs on
   Apple Silicon") to pass before tagging. Pull requests and default-branch
   pushes skip macOS until our own macOS test VMs take over.
2. Set `version:` in `shard.yml` and merge the release pull request once CI is
   green.
3. Tag the release commit `v<version>`, push the tag, and publish the GitHub
   release with the commit hash, the tarball and its sha256.
