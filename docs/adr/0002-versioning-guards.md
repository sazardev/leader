# 0002. Versioning guards

## Status

Accepted · 2026-12-23

## Context

The version of the config lives in five places that must agree - `VERSION`, the two crates'
`Cargo.toml`, their entries in `app/Cargo.lock` and a `## [x.y.z]` section of `CHANGELOG.md` - and
nothing checked them. They had already drifted: `VERSION` was bumped to 1.29.4 and 1.29.5 while
`origin/master` still said 1.29.3, no tag existed for either, and the 1.29.6 section listed features
that were already written under 1.29.5. The generated documentation had its checks (`gen-docs.sh
--check`, `gen-offline.sh --check`, `gen-cheatsheet.sh --check` in CI and in `scripts/test.sh`), the
version did not. ADR 0001 covers the model tiers; this is the release side.

## Decision

- `scripts/check-release.sh` fails when `VERSION` is not semver, when a crate's version or its
  `app/Cargo.lock` entry disagrees with it, when `CHANGELOG.md` has no section for that version, or
  when a `feat`/`fix` commit is newer than the last `chore(release)` commit (work left unreleased).
- The unreleased rule is hard in `scripts/test.sh` and CI: a feature is pushed together with its
  release commit. In the pre-commit hook it is only a notice, because the hook runs on the feature
  commit itself, which the release commit after it is meant to include.
- The guard skips the unreleased rule on a shallow clone (it cannot see the history) and says so.
- The documentation checks stay where they were (CI, `test.sh`, the hook regenerates the pages): this
  guard only closes the versioning hole.
- It is tested on a throwaway git fixture (`scripts/test-check-release.sh`), not only on this repo.

## Consequences

- Files created: `scripts/check-release.sh`, `scripts/test-check-release.sh`
- Files changed: `scripts/test.sh`, `.github/workflows/ci.yml`, `.githooks/pre-commit`, `AGENTS.md`
- A feature push now carries its `chore(release)` commit (the patch bump and the changelog section are
  written before the push) or CI fails.
- Later changes follow these decisions; one that reverses a decision gets a new ADR that supersedes this one.
