# Changelog

All notable changes to the shared workflows. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org/spec/v2.0.0.html) as described under "Versioning" in the README.

Add each change under `## [Unreleased]` in the PR that makes it. Dependency bumps from Dependabot are only counted, as `Dependency updates (N)`.

## [Unreleased]

### Added

- `list-callers.yml` and `scripts/list-callers.sh`, which list every workflow that calls one of these, with its ref, on the wiki's Callers page and in the job summary.

## [1.0.0] - 2026-12-18

The first versioned release. Callers can pin `@v1` instead of `@main`; nothing else changes.

### Added

- Version tags. Each release is tagged `vX.Y.Z`, and the major tag `vX` is moved to the latest release in that major version.
- `release.yml`, which tags a release from `main` and publishes its notes from this changelog.
- The reusable workflows as they stand on `main`: `laravel-tests`, `python-tests`, `ios-tests`, `claude-code-review`, `auto-rebase-dependabot`, `auto-merge-dependabot` and `auto-manage-artifacts`, plus `scripts/create-standard-rulesets.sh`.
