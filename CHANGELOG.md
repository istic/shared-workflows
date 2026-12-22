# Changelog

All notable changes to the shared workflows. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org/spec/v2.0.0.html) as described under "Versioning" in the README.

Add each change under `## [Unreleased]` in the PR that makes it. Dependency bumps from Dependabot are only counted, as `Dependency updates (N)`.

## [1.1.1] - 2026-12-22

### Fixed

- `auto-merge-dependabot` stops once its PR has a newer commit (seen on two polls, 30 seconds apart). Before, it waited 15 minutes for the newer commit's own run, which was queued behind it, and held up every other Dependabot PR on that branch.

## [1.1.0] - 2026-12-21

### Added

- `dependabot-release`, the weekly release of `dependabot-updates`, to replace the per-repo `dependabot-make-release.yml` copies. It waits for checks with the auto-merge settle loop, can ignore listed checks, merges only the tested commit, and starts the caller's release as a new run on `main` so it uses the merged workflow files.
- `list-callers.yml` and `scripts/list-callers.sh`, which list every workflow that calls one of these, with its ref, on the wiki's Callers page and in the job summary.

### Changed

- `auto-rebase-dependabot` now fails with "REBASE_TOKEN is missing" when no `REBASE_TOKEN` is passed, instead of silently falling back to `github.token`, whose pushes trigger no CI.

### Fixed

- `auto-merge-dependabot` no longer loses merge races. Merges into the same base branch are queued one at a time, and a merge that still fails with "Base branch was modified" is retried up to 5 times. The merge is now done by the workflow itself, pinned to the commit the run was started for; `fastify/github-action-merge-dependabot` only verifies and approves (`approve-only`), and any error from it stops the merge.
- `auto-rebase-dependabot` regenerates `composer.lock` with `--ignore-platform-req='ext-*'`, so PHP extensions missing from the runner no longer block a lockfile-only conflict.

## [1.0.0] - 2026-12-18

The first versioned release. Callers can pin `@v1` instead of `@main`; nothing else changes.

### Added

- Version tags. Each release is tagged `vX.Y.Z`, and the major tag `vX` is moved to the latest release in that major version.
- `release.yml`, which tags a release from `main` and publishes its notes from this changelog.
- The reusable workflows as they stand on `main`: `laravel-tests`, `python-tests`, `ios-tests`, `claude-code-review`, `auto-rebase-dependabot`, `auto-merge-dependabot` and `auto-manage-artifacts`, plus `scripts/create-standard-rulesets.sh`.
