
<img src="https://wcm.io/images/favicon-16@2x.png"/> github-action-update-version-tags
======

Composite GitHub Action that moves the floating major (`vX`) and minor (`vX.Y`) version tags when a stable release tag (`vX.Y.Z`) is pushed. This is the usual versioning scheme for GitHub Actions: users reference `@v1` or `@v1.2` and automatically get the latest compatible release.

Behavior:

* `vX` and `vX.Y` are created or moved to the commit of the release tag, and pushed together (atomically).
* A floating tag is only moved if the release is the latest stable version in its line. E.g. releasing `v1.2.9` after `v1.3.0` moves `v1.2`, but leaves `v1` on `v1.3.0`.
* Prerelease or other non-`vX.Y.Z` tags (e.g. `v2.0.0-rc.1`) are ignored.
* Fails if the release tag was moved to another commit after it triggered the workflow.

The action checks out the repository with full history itself.

Usage example:

```yaml
name: Update Version Tags

on:
  push:
    tags:
      - 'v[0-9]+.[0-9]+.[0-9]+'

concurrency:
  group: update-version-tags
  queue: max

jobs:
  update-version-tags:
    runs-on: ubuntu-latest
    permissions:
      contents: write
    steps:
      - uses: wcm-io-devops/github-action-update-version-tags@v1
```

The `concurrency` setting makes sure that runs for release tags pushed in quick succession are processed one after another.

The release tag must be pushed by a user or with a token other than `GITHUB_TOKEN`: tags pushed with `GITHUB_TOKEN` do not trigger workflows. For the same reason, the floating tags moved by this action do not trigger any workflows. If tag rulesets are active for the repository, they must allow GitHub Actions to create and update the floating tags.

For all parameters, see [action.yml](action.yml).

To move a floating tag manually, e.g. for a rollback:

```
git tag -f v1 v1.2.3
git push -f origin v1
```

## Releasing

Push a stable `vX.Y.Z` tag to release. The floating `vX` and `vX.Y` tags are updated automatically by this action itself.
