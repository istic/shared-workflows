# shared-workflows

Reusable GitHub Actions workflows (`workflow_call`) shared across the `istic` repositories. Each one lives in `.github/workflows/` and is called from a consumer repo with `uses:`.

| Workflow | Purpose |
| --- | --- |
| [`laravel-tests.yml`](#laravel-tests) | PHPUnit (and optionally Dusk) for Laravel apps |
| [`python-tests.yml`](#python-tests) | pytest via Poetry on Linux and Windows |
| [`ios-tests.yml`](#ios-tests) | SwiftLint and `xcodebuild test` on an iOS simulator (macOS runner) |
| [`claude-code-review.yml`](#claude-code-review) | Claude Code review of PRs marked ready for review |
| [`auto-rebase-dependabot.yml`](#auto-rebase-dependabot) | Keep a single `dependabot-updates` branch/PR in sync with `main` |
| [`auto-merge-dependabot.yml`](#auto-merge-dependabot) | Merge Dependabot PRs once their checks pass |
| [`auto-manage-artifacts.yml`](#auto-manage-artifacts) | Delete workflow artifacts older than 7 days |

`lint-actions.yml`, `release.yml` and `list-callers.yml` are not reusable: they run actionlint on this repo's own workflows, [cut a release](#cutting-a-release), and [list the callers](#callers).

## Using a workflow

The caller chooses the trigger; the shared workflow does the work.

```yaml
# .github/workflows/tests.yml in a consumer repo
name: Tests
on:
  pull_request:
  push:
    branches: [main]

permissions:
  contents: read

jobs:
  tests:
    uses: istic/shared-workflows/.github/workflows/laravel-tests.yml@v1
    with:
      php_versions: '["8.4","8.5"]'
```

Pass secrets explicitly, or use `secrets: inherit`.

## Versioning

Pin a major version tag, `@v1`, not `@main`. The tag moves to each new `v1.x.y` release, so callers get fixes and new optional inputs without changing anything, and `main` can change without breaking them. Pin a full version (`@v1.2.0`) or a commit SHA to stop even that. What changed in each release is in [`CHANGELOG.md`](CHANGELOG.md) and on the Releases page.

A release is **major** when a caller that worked before might have to change, or might start failing. That includes:

- removing or renaming a workflow, input, secret or output;
- adding a required input or secret, or a permission the caller must grant (reusable workflows can't request permissions themselves, so the run fails at startup);
- changing an input's default, or the trigger, branch or file layout a workflow assumes, in a way that changes what an existing caller does;
- renaming a job or a matrix entry, which changes the check names that rulesets and `auto-merge-dependabot` see.

A new workflow or a new optional input is **minor**. Fixes, documentation and Dependabot bumps of the actions used inside are **patch**.

### Cutting a release

1. In the PRs that make changes, add them under `## [Unreleased]` in `CHANGELOG.md`.
2. In a release PR, rename `## [Unreleased]` to `## [X.Y.Z] - YYYY-MM-DD` and merge it.
3. Run **[Release] Tag a version** (`release.yml`) from the Actions tab with the bump type, or `gh workflow run release.yml -f version_bump=minor`. It works out the next version from the latest `vX.Y.Z` tag, fails if `CHANGELOG.md` on `main` has no section for it, then tags `main`, force-moves `vX` to the same commit, and publishes a GitHub release with that section as its notes.

Before a major release, check the [Callers](#callers) page for who it affects. Afterwards, update the callers to `@v<new>` afterwards. Dependabot (`github-actions`) in a caller should also open these PRs. Don't add a tag ruleset that blocks updating `v*` tags, or the major tag can't move.

## laravel-tests

Runs on `ubuntu-latest` with SQLite. Installs Composer and npm dependencies (Composer's download cache is keyed on `composer.lock`; npm uses `setup-node`'s `cache: npm`), builds assets (`npm run build`), copies `.env.example`, generates an app key, creates the database, then runs the tests.

| Input | Default | Notes |
| --- | --- | --- |
| `php_version` | `""` | Empty reads `.php-version` from the calling repo, else `8.4`. |
| `php_versions` | `""` | JSON array for a matrix, e.g. `'["8.4","8.5"]'`. Overrides `php_version`. The test check is named `laravel-tests` for a single version and `laravel-tests (<version>)` for a matrix. |
| `node_version` | `24` | |
| `has_dusk` | `false` | Adds a second job (`needs` the first) that runs Dusk against a Selenium Chrome service. It uses the GitHub environment `Testing`. |
| `test_command` | `vendor/bin/phpunit` | |
| `setup_command` | `""` | Extra shell run before tests, e.g. `php artisan passport:keys --force`. |
| `environment` | `""` | GitHub environment for scoped variables/secrets. Leave empty to avoid registering a deployment. |

## python-tests

Runs pytest on `ubuntu-latest` and `windows-latest`. Installs Poetry (`poetry install --with dev`) with an in-project virtualenv, cached per OS, Python version and `poetry.lock`.

| Input | Default |
| --- | --- |
| `python_version` | `3.12` |
| `working_directory` | `.` |

## ios-tests

Runs on `macos-latest`. Optionally selects an Xcode version, lints with SwiftLint (only if the repo has a `.swiftlint.yml`), then runs `xcodebuild test`. If `scheme` is empty it uses the first scheme from `xcodebuild -list`; if `destination` is empty it picks the newest available iPhone simulator. Swift packages are cached in `.spm` keyed on `Package.resolved`. The `.xcresult` bundle and log are uploaded as an artifact on failure only (7 day retention).

| Input | Default | Notes |
| --- | --- | --- |
| `working_directory` | `.` | |
| `workspace` / `project` | `""` | Relative to `working_directory`. Workspace wins. Leave both empty for auto-detection. |
| `scheme` | `""` | |
| `destination` | `""` | Full `-destination` string. |
| `xcode_version` | `""` | e.g. `26.0`, resolved to `/Applications/Xcode_26.0.app`. Empty uses the runner default. |
| `runs_on` | `macos-latest` | Must be macOS. |
| `swiftlint` | `true` | `--strict`; skipped without `.swiftlint.yml`. |
| `extra_build_settings` | `""` | Appended to the xcodebuild command, e.g. `CODE_SIGNING_ALLOWED=NO`. |
| `setup_command` | `""` | Run before lint/tests, e.g. `xcodegen generate`. |

macOS runner minutes cost more than Linux, so trigger this on pull requests and `main` rather than every push.

## claude-code-review

Reviews a PR with [`anthropics/claude-code-action`](https://github.com/anthropics/claude-code-action), posting inline comments and a short summary. Draft PRs, fork PRs (forks can't read secrets) and PRs opened by `dependabot[bot]` are skipped. `claude-code-action` refuses bot actors, so a Dependabot review would fail, and a failed check blocks [`auto-merge-dependabot`](#auto-merge-dependabot). The aggregate `dependabot-updates` → `main` PR is opened by `auto-rebase-dependabot`, not Dependabot, so it is still reviewed.

The caller must trigger it on `ready_for_review` (add `opened` to also review PRs opened non-draft) and grant the permissions below, **including `id-token: write` even when `use_claude_app` is off**: reusable workflows can't request permissions conditionally, so a caller that omits it fails at startup.

```yaml
on:
  pull_request:
    types: [ready_for_review]

jobs:
  review:
    uses: istic/shared-workflows/.github/workflows/claude-code-review.yml@v1
    secrets: inherit
    permissions:
      contents: read
      pull-requests: write
      issues: read
      id-token: write
    # with:
    #   use_claude_app: true
    #   use_static_credentials: true  # instead of federation
```

| Input | Default | Notes |
| --- | --- | --- |
| `model` | `""` | Empty uses the action's default model. |
| `use_claude_app` | `false` | Post as the Claude GitHub App (must be installed on the repo/org) instead of `github-actions[bot]`. |
| `use_static_credentials` | `false` | Authenticate with the `ANTHROPIC_API_KEY` / `CLAUDE_CODE_OAUTH_TOKEN` secret instead of federation. |
| `anthropic_federation_rule_id` | `""` | Federation rule (`fdrl_...`). Empty uses the `ANTHROPIC_FEDERATION_RULE_ID` variable, then the shared default. |
| `anthropic_organization_id` | `""` | Anthropic organization UUID. Empty uses `ANTHROPIC_ORGANIZATION_ID`, then the shared default. |
| `anthropic_service_account_id` | `""` | Service account (`svac_...`) the token acts as. Empty uses `ANTHROPIC_SERVICE_ACCOUNT_ID`, then the shared default **only if** the rule and org are also the shared ones. |
| `anthropic_workspace_id` | `""` | Workspace (`wrkspc_...`). Same fallback as the service account, via `ANTHROPIC_WORKSPACE_ID`. |

### Authentication

Workload identity federation is the default: the job's GitHub OIDC token (a JWT) is exchanged for short-lived Anthropic credentials, so no stored secret is needed and callers need no extra config. This is why `id-token: write` is always required.

Each federation ID resolves as **input → Actions variable → shared default**. The variables are read from the caller, so an org-level variable (`ANTHROPIC_FEDERATION_RULE_ID`, `ANTHROPIC_ORGANIZATION_ID`, and optionally `ANTHROPIC_SERVICE_ACCOUNT_ID` / `ANTHROPIC_WORKSPACE_ID`) points every repo in the org at its own rule with no per-repo config. Personal accounts have no account-level variables and use the shared default. If you use your own rule, set the service account and workspace too if it needs them; the shared ones are never sent with a custom rule or org.

To use a static secret instead, pass `use_static_credentials: true` and provide `ANTHROPIC_API_KEY` or `CLAUDE_CODE_OAUTH_TOKEN`. Without it, static secrets are ignored (the job warns), because the action would otherwise prefer them over federation. The job logs which auth mode it used.

Federation is configured in the Claude Console (workload identity settings): register `https://token.actions.githubusercontent.com` as an issuer, create a service account, and create a rule. The rule must match on the OIDC subject, e.g. `repo:<owner>/<repo>:*` or `repo:<owner>/*`, not only on the called workflow, or any repo that can call this workflow could mint credentials. The rule's audience must match the action's default, `https://api.anthropic.com` (this workflow has no audience input). Under federation the action skips its inline-comment classification, so inline comments are posted unfiltered.

| Secret | Notes |
| --- | --- |
| `ANTHROPIC_API_KEY` | Only used with `use_static_credentials`. Provide this or `CLAUDE_CODE_OAUTH_TOKEN`; the job fails early if neither is set in that mode. |
| `CLAUDE_CODE_OAUTH_TOKEN` | Claude subscription token. Only used with `use_static_credentials`. |

## auto-rebase-dependabot

Maintains one aggregate branch, `dependabot-updates`, by merging `main` into it (creating it from `main` if missing), then opens a draft PR titled "🛡️ dependabot updates" if one doesn't exist and the branch differs from `main`. If the merge conflicts only in lockfiles (`poetry.lock`, `composer.lock`, `package-lock.json`, `yarn.lock`, `pnpm-lock.yaml`), they are regenerated. `composer.lock` is regenerated with `--ignore-platform-req='ext-*'`, because the runner doesn't have every PHP extension the project needs at runtime.

| Input | Default | Notes |
| --- | --- | --- |
| `php_version` | `""` | Used to regenerate `composer.lock`. Empty uses `.php-version`, else `8.4`. |
| `node_version` | `""` | Empty uses `.nvmrc`, else `24`. |

| Secret | Notes |
| --- | --- |
| `REBASE_TOKEN` | PAT that pushes `dependabot-updates` and opens its PR. The job fails with "REBASE_TOKEN is missing" if it's empty: pushes made with `github.token` don't trigger CI on the aggregate PR, so the Monday release would have no results to go on. The token is validated up front: "Token rejected by GitHub API (HTTP 401)" means it is expired or lacks access to this repo, so rotate or re-provision it. The same PAT is usually passed to `auto-merge-dependabot` as `MERGE_TOKEN`, so store it as a **Dependabot** secret as well as an Actions secret (see the [caller checklist](#caller-checklist)). |

Needs `contents: write` and `pull-requests: write`.

## auto-merge-dependabot

Runs only on PRs opened by Dependabot. Waits up to 15 minutes for every other check on the PR to finish (the all-passed state must hold on two polls 30 seconds apart, so a workflow that starts late isn't missed), then squash-merges it directly, but only if all of them passed or were skipped. [`fastify/github-action-merge-dependabot`](https://github.com/fastify/github-action-merge-dependabot) (in `approve-only` mode) first verifies that every commit is a signed Dependabot commit and approves the PR; if it fails for any reason, nothing is merged. If any check failed, was cancelled or is still pending after 15 minutes, the job fails and the PR is left open. "Every other check" includes checks from other workflows, such as a Claude review, not only tests.

It doesn't use GitHub's native auto-merge, which needs required status checks, and rulesets aren't available on private repos in a free organisation.

Merges into the same base branch run one at a time (a `concurrency` group with `queue: max`, so up to 100 runs wait rather than being cancelled). If the base branch still moves between the check and the merge, for example because someone pushed to it, the merge is retried up to 5 times with a growing delay. Every merge attempt is pinned to the commit the run was started for, so a commit pushed while the job waited is never merged by this run; it gets its own. A run whose PR has a newer commit stops waiting, so that the newer commit's run, queued behind it, can start.

| Secret | Notes |
| --- | --- |
| `MERGE_TOKEN` | PAT that does the merge. The job fails if it's empty: a merge made with `github.token` triggers no other workflows, so CI on the target branch and releases (e.g. after a security fix to `main`) would silently not run. The token is validated up front. |

Needs `contents: write`, `pull-requests: write`, `checks: read`, `statuses: read` and `actions: read`. Without the last three, `gh pr checks` cannot read the PR's checks and nothing is merged.

### Caller checklist

Most past failures of this workflow were a caller setting that didn't match what it assumes. A caller needs all of these:

- **Trigger:** `pull_request` (types `opened`, `synchronize`, `reopened`) on the branches Dependabot targets, usually `main` and `dependabot-updates`. Not `pull_request_target`, which fails to start on public repos.
- **Permissions:** the five above, on the calling job. With fewer, every run ends in `startup_failure`.
- **Secret:** pass `MERGE_TOKEN: ${{ secrets.REBASE_TOKEN }}` (or another PAT). Runs triggered by Dependabot only receive **Dependabot** secrets, so store the token under Settings → Secrets and variables → **Dependabot** as well as under Actions. With only the Actions copy, the job fails with "MERGE_TOKEN is missing". Whatever provisions secrets across repos needs permission to write Dependabot secrets, not just Actions secrets.
- **Other workflows:** every workflow that runs on Dependabot PRs must pass or skip. One that fails, or never finishes, blocks the merge.
- **Rulesets:** no "Protect dependabot" ruleset on `dependabot-updates`. `auto-rebase-dependabot` is the only thing that pushes there, and that ruleset rejects its pushes. `create-standard-rulesets.sh` deletes it.

```yaml
# .github/workflows/auto-merge-dependabot.yml in a consumer repo
name: Auto-merge Dependabot
on:
  pull_request:
    types: [opened, synchronize, reopened]
    branches: [main, dependabot-updates]

permissions:
  contents: read

jobs:
  automerge:
    uses: istic/shared-workflows/.github/workflows/auto-merge-dependabot.yml@v1
    permissions:
      contents: write
      pull-requests: write
      checks: read
      statuses: read
      actions: read
    secrets:
      MERGE_TOKEN: ${{ secrets.REBASE_TOKEN }}
```

### Troubleshooting

- **Caller changes don't apply.** A Dependabot PR runs the caller as it is on its base branch, because Dependabot's branch doesn't carry your change. A change to the caller only takes effect on Dependabot PRs once it has reached `dependabot-updates`. If `auto-rebase-dependabot` is failing (e.g. a 401), the old caller keeps running.
- **"Base branch was modified".** Two Dependabot PRs merged into `dependabot-updates` at the same moment. Re-run the failed job. `@dependabot rebase` does nothing when the PR is already up to date.
- **A fix here doesn't reach a stuck PR.** Re-running a job reuses the version of the shared workflow from the original run. To pick up a newer version, the PR needs a new commit: comment `@dependabot recreate`.
- **Broken dependency sets.** Before [#42](https://github.com/istic/shared-workflows/pull/42), PRs were merged even when their tests failed, so some `dependabot-updates` branches carry conflicting versions (e.g. an OpenTelemetry peer-dependency conflict). If the aggregate PR fails to install, check the dependency set on `dependabot-updates` itself (e.g. a clean install) before blaming the latest Dependabot PR.

## dependabot-release

The weekly release, replacing each repo's own `dependabot-make-release.yml`. It runs `auto-rebase-dependabot` to bring `dependabot-updates` up to date with `main`, marks the aggregate PR ready, waits for its checks, merges it into `main`, then starts the caller's release workflow as a new run on `main` (`gh workflow run --ref main`). A scheduled run with nothing to merge releases nothing; a manual run releases anyway.

Starting the release as a new run, rather than calling it as a job, means it uses the workflow files on `main` after the merge. A called release uses the files from before the merge, so a merge that changed the release workflow was released with the old one.

Checks are waited on with the same loop as `auto-merge-dependabot` (all passed on two polls 30 seconds apart), not `gh pr checks --watch`, which sees no checks straight after a push and exits as if they passed. Only the commit whose checks passed is merged, and a "Base branch was modified" failure is retried.

| Input | Default | Notes |
| --- | --- | --- |
| `version_bump` | `patch` | `patch`, `minor` or `major`. |
| `merge_dependabot` | `true` | `false` skips the merge and releases `main` as it is (manual runs only). |
| `release_workflow` | `release.yml` | The caller's release workflow. It must accept `workflow_dispatch` with a `version_bump` input. |
| `ignore_checks` | `""` | Check names to ignore on the aggregate PR, one per line. |
| `check_timeout_minutes` | `30` | |
| `merge_method` | `merge` | `merge` keeps each bump as its own commit on `main`. |
| `wait_for_release` | `true` | Follow the release run, so this run fails when the release does, or when its run can't be found. |
| `php_version`, `node_version` | `""` | Passed to `auto-rebase-dependabot`. |

| Secret | Notes |
| --- | --- |
| `MERGE_TOKEN` | Required PAT, usually `REBASE_TOKEN`. It pushes to `dependabot-updates` and merges into `main`, so CI runs on both. |

The calling job needs `contents: write`, `pull-requests: write` and `actions: write`.

```yaml
# .github/workflows/dependabot-make-release.yml in a consumer repo
name: "[Dependabot] Make Release"
on:
  schedule:
    - cron: "0 3 * * 1" # Monday 03:00 UTC
  workflow_dispatch:
    inputs:
      merge_dependabot:
        description: "Merge dependabot-updates into main first"
        type: boolean
        default: true
      version_bump:
        description: "Version bump type"
        type: choice
        default: patch
        options: [patch, minor, major]

# One run at a time: a manual run during the scheduled one waits for it.
concurrency:
  group: dependabot-make-release
  cancel-in-progress: false

permissions:
  contents: read

jobs:
  release:
    uses: istic/shared-workflows/.github/workflows/dependabot-release.yml@v1
    permissions:
      contents: write
      pull-requests: write
      actions: write
    with:
      version_bump: ${{ inputs.version_bump || 'patch' }}
      merge_dependabot: ${{ github.event_name == 'schedule' || inputs.merge_dependabot }}
      # release_workflow: deploy-create-release-tag.yml
      # ignore_checks: |
      #   Claude Code Review / claude-review
    secrets:
      MERGE_TOKEN: ${{ secrets.REBASE_TOKEN }}
```

## auto-manage-artifacts

Deletes workflow artifacts in the calling repo that are more than 7 days old. No inputs or secrets; typically called on a `schedule`. It declares no permissions of its own, so the caller must grant `actions: write`.

## Callers

The wiki's [Callers](https://github.com/istic/shared-workflows/wiki/Callers) page lists every workflow that calls one of these, with the ref it pins, so a repo still on `@main` or one a major release would break is easy to find. `list-callers.yml` rebuilds it every Monday (or run **[Callers] Update the Callers wiki page** by hand), from `scripts/list-callers.sh`. It reads `.github/workflows/` on the default branch of every non-archived, non-fork repo owned by `istic` and `aquarion` (the `OWNERS` variable in the workflow), and also writes the list to the run's job summary. The wiki is public, so the page names private repos too.

It uses this repo's `REBASE_TOKEN` secret, the same PAT the Dependabot callers use, because `github.token` can only read this one. That token must be able to read every repo of both owners, private ones included (a classic token with the `repo` scope does this), and it also pushes the page, so it needs Contents write on this repo. GitHub only creates a wiki's git repository once it has a page, so create any page in the Wiki tab before the first run. The run fails without publishing anything if any repo can't be read, so the page is never a partial list. To list callers locally, `GH_TOKEN=... scripts/list-callers.sh istic aquarion`.

## create-standard-rulesets

Not a workflow: `scripts/create-standard-rulesets.sh [--dry-run] OWNER/REPO` creates the standard branch rulesets on a repo with `gh` (authenticated as a repo admin) and `jq`.

| Ruleset | Applies to | Rules |
| --- | --- | --- |
| `Protect the head` | default branch | no deletion, no force-push, changes via pull request (0 approvals) |

It also deletes the `Protect dependabot` ruleset that earlier versions created with `--dependabot` (now ignored). That ruleset blocked `auto-rebase-dependabot`: once a required check was added its merge commits were rejected, and its reset after a squash-merged aggregate PR is a force-push, which the ruleset blocks. Re-run the script on any repo that has it. It skips any ruleset that already exists by name, so it is safe to re-run. There are no bypass actors, so direct pushes to the default branch are blocked. It adds no required status checks, because job names differ per repo; add them afterwards. Rulesets on private repos need a paid GitHub plan.

## Conventions

- Callers should set an explicit `permissions:` block (`contents: read` at minimum). The Dependabot and review workflows declare their own; `laravel-tests`, `python-tests` and `auto-manage-artifacts` don't, so they get whatever the caller grants.
- Don't add an `environment:` key that would register a deployment unless the input is explicitly set.
- Third-party actions that receive credentials are pinned to a commit SHA; Dependabot (`github-actions`, weekly) keeps pins current.
- Workflows are linted with actionlint (in CI and via pre-commit).
