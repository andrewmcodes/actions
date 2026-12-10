# [@andrewmcodes](https://twitter.com/andrewmcodes)/actions

Composite Actions and Shared Workflows for GitHub Actions

[![Project Status: WIP – Initial development is in progress, but there has not yet been a stable, usable release suitable for the public.](https://www.repostatus.org/badges/latest/wip.svg)](https://www.repostatus.org/#wip)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](https://opensource.org/licenses/MIT)
![GitHub commit activity](https://img.shields.io/github/commit-activity/m/andrewmcodes/actions)

## Installation

As of now, this is only meant for my personal use, and is WIP, but usage instructions are below that will ensure if you do use this, it won't change out from under you.

> **Warning**
> If you decide to use one of these actions, make sure to pin the action to a specific SHA or tag.

To be totally safe, you can fork this repo and use your own fork as the source of the action while I continue to iterate on this.

## Composite Actions

- Setup
  - `setup-node`
  - `setup-ruby`
- Linters
  - `brakeman`
  - `bundler-audit`
  - `standard`
- Release
  - `release-please-simple`

## Reusable Workflows

- Release
  - [`ruby-gem-release`](#ruby-gem-release-workflow): Release Please plus optional RubyGems.org Trusted Publishing for one gem

## Usage/Examples

```yml
name: "Ruby on Rails CI"
on:
  push:
    branches: [ main ]
  pull_request:
    branches: [ main ]
jobs:
  test:
    runs-on: ubuntu-latest
    services:
      postgres:
        image: postgres:11-alpine
        ports:
          - "5432:5432"
        env:
          POSTGRES_DB: rails_test
          POSTGRES_USER: rails
          POSTGRES_PASSWORD: password
    env:
      RAILS_ENV: test
      DATABASE_URL: "postgres://rails:password@localhost:5432/rails_test"
    steps:
      - name: Checkout code
        uses: actions/checkout@v3
      # Add or replace dependency steps here
      - name: Setup Ruby
        uses: andrewmcodes/actions/setup-ruby@main
      # Add or replace database setup steps here
      - name: Set up database schema
        run: bin/rails db:schema:load
      # Add or replace test runners here
      - name: Run tests
        run: bin/rake

  lint:
    runs-on: ubuntu-latest
    steps:
      - name: Checkout code
        uses: actions/checkout@v3

      - name: Setup Ruby
        uses: andrewmcodes/actions/setup-ruby@main

      - name: Setup Node
        uses: andrewmcodes/actions/setup-node@main

      - name: Bundler Audit
        uses: andrewmcodes/actions/bundler-audit@main

      - name: Brakeman
        uses: andrewmcodes/actions/brakeman@main

      - name: Standard
        uses: andrewmcodes/actions/standard@main
```

## Ruby gem release workflow

`.github/workflows/ruby-gem-release.yml` is a reusable (`workflow_call`) workflow for one Ruby gem per repository. It runs Release Please on every call. When that run creates a GitHub Release for the gem and the caller set `publish-rubygems: true`, a second job checks out the new tag and runs [`rubygems/release-gem`](https://github.com/rubygems/release-gem) with RubyGems.org Trusted Publishing, in the same workflow run.

Release Please creates releases and tags with the built-in `GITHUB_TOKEN`, and GitHub does not start other workflows from events that token creates. Publishing has to happen in the same run, which is why it is a job here instead of an `on: release` workflow.

### What each run does

| Run | Release Please job | Publish job |
| --- | --- | --- |
| Ordinary push to the release branch | Opens or updates the release PR | Skipped |
| Push that merges the release PR | Bumps the manifest and version file, writes the changelog, creates the tag and GitHub Release | Runs only if `publish-rubygems` is `true` |
| Push with nothing to release | Nothing to do | Skipped |

The publish job checks out `refs/tags/<tag>` (not the branch head), fails if that tag does not point at the commit Release Please released, fails if the gemspec version differs from the released version, installs gems without a cache (in deployment mode when `Gemfile.lock` is committed, as `ruby/setup-ruby`'s `bundler-cache` does), and runs `bundle exec rake release`. If the tag is not the commit that triggered the run, it adds a notice. Its token has `contents: read` and `id-token: write` only, so it cannot push a branch or a second tag.

### Inputs

| Input | Default | Description |
| --- | --- | --- |
| `ruby-version` | `""` | Ruby for the publish job. Empty uses the gem's `.ruby-version`, `.tool-versions` or `mise.toml` when `working-directory` has one, and the latest stable Ruby otherwise. Any `ruby/setup-ruby` version works, such as `"3.3"` or `ruby`. |
| `config-file` | `release-please-config.json` | Release Please config path, from the repository root. |
| `manifest-file` | `.release-please-manifest.json` | Release Please manifest path, from the repository root. |
| `working-directory` | `.` | The gem's directory. Must equal the gem's package key in the Release Please config, written the same way (`gems/my_gem`, not `./gems/my_gem` or `gems/my_gem/`). If Release Please releases a different package, the run fails when publishing is on and warns when it is off. |
| `publish-rubygems` | `false` | Publish the released gem to RubyGems.org. Nothing is published unless this is `true`. |
| `rubygems-owner` | `""` | RubyGems.org owner ID, passed to `release-gem`'s `owner` input. Only needed for the first push of a new gem through a pending Trusted Publisher. |

Outputs: `release-created`, `tag-name`, `version` and `sha` of the release created in the run.

Gem-specific rules stay in the caller's Release Please config and manifest: package name, release type, version file, changelog path, tag format and the version history. The caller workflow owns the trigger and branch.

### Caller permissions

A reusable workflow can only narrow the calling job's permissions. Grant these on the calling job:

```yml
permissions:
  contents: write
  pull-requests: write
  id-token: write
```

GitHub checks a reusable workflow's permissions before it evaluates any `if:`, so `id-token: write` is required even when `publish-rubygems` is `false`. Inside the shared workflow, only the publish job asks for `id-token: write`. When publishing is off or nothing was released, that job does not run, so no OIDC token is minted. No RubyGems API key or secret is used.

### Repository settings

- Settings → Actions → General → Workflow permissions: enable "Allow GitHub Actions to create and approve pull requests", so Release Please can open its PR with `GITHUB_TOKEN`.
- Commit the Release Please config and manifest. Keep the manifest's current version when moving to this workflow; Release Please reads it to decide what to release next.
- Release PRs opened with `GITHUB_TOKEN` do not trigger other workflows, so CI does not run on them automatically. That matches an inline Release Please workflow that uses `GITHUB_TOKEN`.

### Minimal caller

Every input has a default, so a gem at the repository root with the standard Release Please files (`release-please-config.json` and `.release-please-manifest.json`) needs no `with:` at all. This caller opens release PRs and creates releases on pushes to `main`. Add `publish-rubygems: true` once the gem has a Trusted Publisher; publishing is the only behavior that must be turned on.

```yml
name: Release

on:
  push:
    branches:
      - main

concurrency:
  group: ${{ github.workflow }}-caller-${{ github.ref }}
  cancel-in-progress: false

permissions: {}

jobs:
  release:
    permissions:
      contents: write
      pull-requests: write
      id-token: write
    uses: andrewmcodes/actions/.github/workflows/ruby-gem-release.yml@<full-commit-sha> # main
```

### Example: release-please-demo

This replaces the inline job in [release-please-demo's `release.yml`](https://github.com/andrewmcodes/release-please-demo/blob/main/.github/workflows/release.yml). The name, `push` to `main` trigger, `GITHUB_TOKEN`, Release Please config and manifest, and `ruby-version: ruby` stay the same; `ruby-version` is kept explicit so the demo keeps using the latest stable Ruby even if it adds a version file later. The `concurrency` block is new. Replace `<full-commit-sha>` with a 40-character commit SHA of this repository.

```yml
name: release

on:
  push:
    branches:
      - main

concurrency:
  group: ${{ github.workflow }}-caller-${{ github.ref }}
  cancel-in-progress: false

permissions: {}

jobs:
  release:
    permissions:
      contents: write
      pull-requests: write
      id-token: write
    uses: andrewmcodes/actions/.github/workflows/ruby-gem-release.yml@<full-commit-sha> # main
    with:
      ruby-version: ruby
      publish-rubygems: true
```

`concurrency` with `cancel-in-progress: false` keeps two pushes from running Release Please at the same time and does not cancel a run in progress. GitHub still replaces a queued run with a newer one; that is harmless, because the newer run releases whatever the older one would have. The check names change from `release-please` to `release / Release Please` and `release / Publish to RubyGems.org`; update branch protection if it requires the old name.

### Example: a gem in a subdirectory with its own config

A different gem, Ruby version, branch and config paths, without changing the shared workflow:

```yml
name: Release

on:
  push:
    branches:
      - trunk

concurrency:
  group: ${{ github.workflow }}-caller-${{ github.ref }}
  cancel-in-progress: false

permissions: {}

jobs:
  release:
    permissions:
      contents: write
      pull-requests: write
      id-token: write
    uses: andrewmcodes/actions/.github/workflows/ruby-gem-release.yml@<full-commit-sha> # main
    with:
      ruby-version: "3.3"
      config-file: .github/release-please/config.json
      manifest-file: .github/release-please/manifest.json
      working-directory: gems/other_gem
```

`.github/release-please/config.json`:

```json
{
  "packages": {
    "gems/other_gem": {
      "release-type": "ruby",
      "package-name": "other_gem",
      "version-file": "lib/other_gem/version.rb",
      "include-component-in-tag": false,
      "include-v-in-tag": true
    }
  }
}
```

`.github/release-please/manifest.json`:

```json
{
  "gems/other_gem": "1.4.0"
}
```

Publishing is off because `publish-rubygems` is not set. Add `publish-rubygems: true` once the gem has a Trusted Publisher.

### Packaging contract

`rubygems/release-gem` runs `bundle exec rake release` in `working-directory`. The gem must:

- Have exactly one `*.gemspec` in `working-directory`, whose version equals the version Release Please releases.
- Load Bundler's gem tasks (`require "bundler/gem_tasks"`) and have `rake` in its bundle.
- Use a tag that equals Bundler's release tag, `v<version>` by default: set `"include-v-in-tag": true` and `"include-component-in-tag": false`. For component tags such as `other_gem-v1.4.0`, set `Bundler::GemHelper.tag_prefix = "other_gem-"` in the Rakefile.
- If `Gemfile.lock` is committed, list the Linux platform in it (`bundle lock --add-platform x86_64-linux`). Like `ruby/setup-ruby`'s `bundler-cache`, the publish job installs in deployment mode, and a lockfile with only macOS platforms fails there.
- Keep a committed `Gemfile.lock` current, including the gem's own version in its `PATH` section. Release Please does not update it, and deployment mode stops on a stale lockfile before anything is built. Gems that do not commit `Gemfile.lock` are unaffected.

When Bundler's tag already exists, `rake release` does not create or push a tag; it builds the gem and pushes it to RubyGems.org. If the tag does not match, Bundler tries to create and push its own tag. The publish job's read-only token makes that push fail, and the task stops before the gem is pushed.

### Trusted Publishing

The gem's repository stays the publisher repository, but the OIDC token's `job_workflow_ref` now names this repository's workflow. On RubyGems.org, under the gem's Trusted Publishers (or your profile's pending Trusted Publishers, for a gem that has never been pushed), add a GitHub Actions publisher with:

| Field | Value |
| --- | --- |
| Repository owner / name | The gem's repository, for example `andrewmcodes` / `release-please-demo` |
| Workflow filename | `ruby-gem-release.yml` |
| Workflow Repository Owner / Name | `andrewmcodes` / `actions` |
| Environment | Leave blank. The publish job does not use a GitHub environment. |

For a new gem, a pending Trusted Publisher also needs the gem name. Pass `rubygems-owner` only if `release-gem` needs it for that first push. After the first push, RubyGems.org turns the pending publisher into a normal one.

Moving an existing gem from a gem-local workflow (for example `release.yml` in the gem's repository) to this workflow changes the workflow identity. Update or add the Trusted Publisher with the values above before merging the caller swap, or the next publish fails to authenticate. Remove the old gem-local publisher once the first publish through the shared workflow has worked.

### Recovering from a failed publish

If the GitHub Release was created but the publish job failed:

1. Check RubyGems.org for the version. If it is there, the gem was pushed and only a later step failed; do nothing else.
2. Find the cause. A re-run uses the same workflow files and the same tagged commit, so it only helps when the cause is outside the gem's repository, such as the Trusted Publisher binding or a RubyGems.org outage. If the cause is in the repository (gemspec, Rakefile, `Gemfile.lock`, Release Please config), merge a fix and release a new patch version instead.
3. In the failed run, choose "Re-run failed jobs". The publish job runs again with the same tag and commit from the first run's Release Please job. No new GitHub Release or tag is created. GitHub allows re-runs for 30 days.

Do not use "Re-run all jobs" for this: Release Please finds the release already exists, reports no release, and skips publishing. The same applies when the Release Please job itself failed after it created the release (for example, on a `working-directory` mismatch): re-running it will not publish, so fix the cause and release a new patch version. Do not delete or move the tag, and do not create a second release for the same version. RubyGems.org refuses a second push of an existing version, so a retry cannot publish twice.

### Not supported in v1

- More than one package in a Release Please config, or more than one gem per repository. Only the package at `working-directory` is published; other packages released in the same run are not. Do not call the workflow twice from one repository.
- Release Please tokens other than `GITHUB_TOKEN`, such as a PAT or GitHub App token.
- GitHub environments, or approval gates, on the publish job.
- Gem hosts other than RubyGems.org.
- Draft releases (`"draft": true`). Release Please may not create the tag for a draft, so the publish checkout fails.
- Publishing a release that an earlier run created. There is no manual "publish this tag" path; use "Re-run failed jobs" or a new patch release.

## Contributing

Contributions will be welcome once this becomes a little more stable.
