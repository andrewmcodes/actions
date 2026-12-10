# andrewmcodes/actions

Shared GitHub Actions for Ruby gems and Rails apps. Replace a gem's copy-pasted release workflow with one pinned `uses:` line, and get release PRs, changelogs, tags, GitHub Releases and an optional RubyGems.org publish that needs no API key. Composite actions cover the routine CI steps: setting up Ruby and Node, then running Brakeman, bundler-audit, Standard, `zeitwerk:check`, ESLint and Prettier on the whole project or only the files a pull request changed.

- **No RubyGems secret.** Gems publish through RubyGems.org Trusted Publishing (GitHub OIDC), so there is no long-lived API key to store or rotate.
- **Publishes what was tagged.** The publish job checks out the release tag and stops if the tag isn't the commit Release Please released, or if the gemspec version doesn't match.
- **Safe by default.** Publishing is off until a caller sets `publish-rubygems: true`, and it only runs in the workflow run that created the release.
- **Zero inputs for a typical gem.** Release Please config paths, gem directory and Ruby version all have defaults. The Ruby version comes from the gem's `.ruby-version`, `.tool-versions` or `mise.toml`, or falls back to the latest stable Ruby.
- **Fast repeat runs.** Standard, ESLint and Prettier keep their result caches between runs, so files that haven't changed are not linted again; `bootsnap-cache` carries Rails' Bootsnap cache from one run to the next.
- **Reads `mise.toml`.** `setup-ruby` and `setup-node` take their versions from `mise.toml` when there is no other version file.
- **Pinned and kept current.** Every third-party action is pinned to a commit SHA, and Dependabot updates the pins weekly.

```yml
jobs:
  release:
    permissions: { contents: write, pull-requests: write, id-token: write }
    uses: andrewmcodes/actions/.github/workflows/ruby-gem-release.yml@<full-commit-sha>
    with:
      publish-rubygems: true
# push to main  → Release Please opens or updates the release PR
# merge that PR → tag v1.2.3, GitHub Release, my_gem 1.2.3 on RubyGems.org
```

> **Work in progress, built for my own projects.** Always pin `andrewmcodes/actions` to a full commit SHA, never `@main`, so changes here can't reach your builds unannounced. Forking is fine too. MIT licensed.

---

- [Getting started: release a gem](#getting-started-release-a-gem)
- [Getting started: Rails CI](#getting-started-rails-ci)
- [Composite actions](#composite-actions): inputs, caching, Node version lookup
- [Ruby gem release workflow](#ruby-gem-release-workflow): inputs, permissions, examples, Trusted Publishing, recovery, limits

---

## Getting started: release a gem

These steps assume a gem at the repository root, released from `main`.

**1. Add the Release Please config** as `release-please-config.json`. Use your gem's name and version file:

```json
{
  "packages": {
    ".": {
      "release-type": "ruby",
      "package-name": "my_gem",
      "version-file": "lib/my_gem/version.rb",
      "include-v-in-tag": true
    }
  }
}
```

**2. Add the manifest** as `.release-please-manifest.json`, with the version the gem is on now:

```json
{
  ".": "0.1.0"
}
```

**3. Let Actions open pull requests.** In the gem's repository, go to Settings → Actions → General → Workflow permissions and enable "Allow GitHub Actions to create and approve pull requests".

**4. Find the commit to pin:**

```sh
git ls-remote https://github.com/andrewmcodes/actions refs/heads/main
```

**5. Add `.github/workflows/release.yml`**, with `<full-commit-sha>` replaced by the SHA from step 4:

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

**6. Push a conventional commit** to `main`, such as `feat: add widget`. Release Please opens a release PR. Merging it creates the tag and the GitHub Release.

**7. Turn on publishing** when you're ready:

1. On RubyGems.org, add a Trusted Publisher with Workflow filename `ruby-gem-release.yml` and Workflow Repository `andrewmcodes` / `actions`. See [Trusted Publishing](#trusted-publishing) for every field. A gem that has never been pushed needs a pending publisher.
2. Add `with: { publish-rubygems: true }` to the `release` job.

The next merged release PR publishes the gem. The [Packaging contract](#packaging-contract) lists what `bundle exec rake release` expects from the gem.

---

## Getting started: Rails CI

**1. Add the binstubs** the lint actions call, for whichever linters you use:

```sh
bundle add brakeman bundler-audit standard --group development
bundle binstubs brakeman bundler-audit standard
```

**2. Commit a Ruby version file** (`.ruby-version`, `.tool-versions` or `mise.toml`). `setup-ruby` reads it.

**3. Add `.github/workflows/ci.yml`**, replacing `<full-commit-sha>` with a commit of this repository (see step 4 above):

```yml
name: CI

on:
  push:
    branches: [main]
  pull_request:
    branches: [main]

concurrency:
  group: ${{ github.workflow }}-${{ github.event.pull_request.number || github.ref }}
  cancel-in-progress: true

permissions:
  contents: read

jobs:
  test:
    runs-on: ubuntu-latest
    timeout-minutes: 15
    services:
      postgres:
        image: postgres:16-alpine@sha256:a0aa83bb6b608d6d3471e79745b6be0fd25f09d1ae6a2ad87bb4b0074816ffbf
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
      - uses: andrewmcodes/actions/setup-ruby@<full-commit-sha> # main
        with:
          checkout: "true"
      - uses: andrewmcodes/actions/bootsnap-cache@<full-commit-sha> # main
      - run: bin/rails db:schema:load
      - run: bin/rake

  lint:
    runs-on: ubuntu-latest
    timeout-minutes: 10
    steps:
      - uses: andrewmcodes/actions/setup-ruby@<full-commit-sha> # main
        with:
          checkout: "true"
      - uses: andrewmcodes/actions/bundler-audit@<full-commit-sha> # main
      - uses: andrewmcodes/actions/brakeman@<full-commit-sha> # main
      - uses: andrewmcodes/actions/standard@<full-commit-sha> # main
```

Add `andrewmcodes/actions/setup-node@<full-commit-sha>` after `setup-ruby` if the app builds JavaScript with Yarn, then `eslint` and `prettier` to lint it. Add `zeitwerk-check` to catch autoloading mistakes before deploy, and `bootsnap-cache` before any step that boots Rails.

To lint only the Ruby files a pull request changes, feed `changed-files` into `standard`:

```yml
  lint-changed:
    if: github.event_name == 'pull_request'
    runs-on: ubuntu-latest
    timeout-minutes: 10
    permissions:
      contents: read
      pull-requests: read
    steps:
      - id: ruby
        uses: andrewmcodes/actions/changed-files@<full-commit-sha> # main
        with:
          include: '\.(rb|rake|gemspec)$|(^|/)(Gemfile|Rakefile)$'
          exclude: '^db/schema\.rb$'
      - if: steps.ruby.outputs.files != ''
        uses: andrewmcodes/actions/setup-ruby@<full-commit-sha> # main
        with:
          checkout: "true"
      - if: steps.ruby.outputs.files != ''
        uses: andrewmcodes/actions/standard@<full-commit-sha> # main
        with:
          files: ${{ steps.ruby.outputs.files }}
```

---

## Composite actions

Every action except `changed-files` and `release-please-simple` takes a `working-directory` input (default `.`), so it can run against an app or package in a subdirectory.

| Action | What it does | Needs |
| --- | --- | --- |
| `setup-ruby` | Runs `ruby/setup-ruby` with `bundler-cache: true`. A `mise.toml` value of `ruby = "latest"` installs the latest stable Ruby. Inputs: `checkout`, `ruby-version`. Output: `ruby-version`. | A `.ruby-version`, `.tool-versions` or `mise.toml` file |
| `setup-node` | Sets up Node, restores `node_modules` from a cache keyed on OS, architecture, Node version and `yarn.lock`, and runs `yarn --frozen-lockfile` on a cache miss. Inputs: `checkout`, `node-version`, `node-version-file`, `registry-url`. See [Node version lookup](#node-version-lookup). | `yarn.lock` |
| `brakeman` | `bin/brakeman -q -w2 --format github` | `bin/brakeman` |
| `bundler-audit` | `bin/bundler-audit --update` | `bin/bundler-audit` |
| `standard` | `bin/standardrb --format github --parallel`, keeping the RuboCop result cache between runs. Inputs: `files` to lint only those paths, `cache: "false"` to skip the cache. | `bin/standardrb` |
| `eslint` | Runs `eslint .` through pnpm, Yarn or npm, picked from `pnpm-lock.yaml` or `yarn.lock` (npm otherwise), keeping the ESLint cache between runs. Inputs: `files`, `package-manager`, `cache`. Run it after installing dependencies. | ESLint 7.21 or later in `package.json` |
| `prettier` | Runs `prettier --check --ignore-unknown .` the same way, keeping the Prettier cache between runs. Inputs: `files`, `package-manager`, `cache`. Run it after installing dependencies. | Prettier 3 or later in `package.json` |
| `zeitwerk-check` | `bin/rails zeitwerk:check`. Put `bootsnap-cache` before it to boot faster. | A Rails app |
| `bootsnap-cache` | Restores the newest `tmp/cache/bootsnap` saved for the same OS, architecture, `Gemfile.lock` and Ruby version file (or any newer one if those changed), and saves an updated cache for each commit when the job ends. Bootsnap entries are keyed by file content, so a cache from an older commit still serves the files that haven't changed. Add it after `setup-ruby` in any job that boots Rails, such as tests or `zeitwerk-check`. Input: `path`. Output: `cache-hit`. | `bootsnap` in the Gemfile |
| `changed-files` | Lists the files a pull request adds or modifies as the `files` (space-separated) and `count` outputs. Inputs: `include` and `exclude` (extended regular expressions), `token`. Returns nothing outside a `pull_request` event. Paths containing spaces are not supported. | `pull-requests: read` |
| `release-please-simple` | Runs Release Please with a manifest config. Inputs: `config-file`, `manifest-file`, `token`, `target-branch`, and `dry-run` to run without opening a release PR or creating a release. Output: `releases-created`. It does not publish; use the [Ruby gem release workflow](#ruby-gem-release-workflow) for gems. | A Release Please config and manifest |

### Node version lookup

`setup-node` uses the first of these it finds:

1. The `node-version` input
2. The `node-version-file` input
3. `node` or `nodejs` under `[tools]` (or a `[tools.node]` table) in `mise.toml` or `.mise.toml`
4. `.node-version`, `.nvmrc`, or `.tool-versions` when it has a `nodejs` line
5. The latest LTS release

A mise value of `lts` becomes `lts/*`.

---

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
| `ruby-version` | `""` | Ruby for the publish job. Empty uses the gem's `.ruby-version`, `.tool-versions` or `mise.toml` when `working-directory` has one (a mise value of `latest` means the latest stable Ruby), and the latest stable Ruby otherwise. Any `ruby/setup-ruby` version works, such as `"3.3"` or `ruby`. |
| `config-file` | `release-please-config.json` | Release Please config path, from the repository root. |
| `manifest-file` | `.release-please-manifest.json` | Release Please manifest path, from the repository root. |
| `working-directory` | `.` | The gem's directory. Must equal the gem's package key in the Release Please config, written the same way (`gems/my_gem`, not `./gems/my_gem` or `gems/my_gem/`). If Release Please releases a different package, the run fails when publishing is on and warns when it is off. |
| `publish-rubygems` | `false` | Publish the released gem to RubyGems.org. Nothing is published unless this is `true`. |
| `rubygems-owner` | `""` | RubyGems.org owner ID, passed to `release-gem`'s `owner` input. Only needed for the first push of a new gem through a pending Trusted Publisher. |
| `target-branch` | `""` | Branch Release Please reads its config from and releases. Empty uses the repository's default branch. |
| `dry-run` | `false` | Run Release Please without opening a release PR or creating a release, so nothing is published. Used by this repository's tests. |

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

---

## Contributing

Contributions will be welcome once this becomes a little more stable.

### Tests

`.github/workflows/test.yml` runs on every pull request and push to `main`. It runs each action and the release workflow against fixtures in `test/fixtures/`, using mise for tool versions:

- **Ruby actions.** A minimal Rails app on the latest Ruby runs `setup-ruby`, `bootsnap-cache`, `brakeman`, `bundler-audit`, `standard` and `zeitwerk-check`. Each check must pass on clean code, then fail once code it should reject is added.
- **Node version lookup.** `setup-node` runs once per lookup case (inputs, `mise.toml` forms, `.nvmrc`, `.tool-versions`, no file) and checks the installed major version.
- **JavaScript actions.** `eslint` and `prettier` run against Yarn, pnpm and npm projects, and must fail on a bad file.
- **`changed-files`.** Checks the filter on pull requests and the empty output on pushes.
- **Release workflows.** `release-please-simple` and the Ruby gem release workflow run in `dry-run` mode against a fixture gem, so nothing is released or published. The publish job only runs after a real release, so it isn't covered.
- **`jactionlint`** checks every workflow and action.

To run the linter locally:

```sh
mise install
jactionlint
```

## License

[MIT](LICENSE)
