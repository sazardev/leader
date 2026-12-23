# Windows support: green agent suites and a Windows CI

## Intent

Leader runs daily on Windows, yet CI is Ubuntu-only and 7 agent tests fail there. The failures are
real Windows bugs (path identity and rename semantics), not test noise: fix them, then keep them
fixed with a Windows CI.

## Goals

- The 7 failures of `scripts/test-agent.lua` on Windows are green because their cause is fixed (no
  test skipped or guarded away on Windows).
- A **blocking** Windows CI job that runs the suites known to be green on Windows, and an
  **informational** one that runs the Linux hermetic list so what is still red is visible while it
  shrinks.

## Non-goals

- Making every suite pass on Windows (the informational job shows the rest).
- Building the desktop app on Windows (its own roadmap item).

## Constraints

- Windows paths mix `\` and `/`: nvim buffer names, `vim.fs.root`, ripgrep output and LSP URIs do not
  agree. Compare normalized paths only.
- `os.rename` does not replace an existing file on Windows: use `vim.uv.fs_rename`.
- CI must stay fast: cache the plugin data dir and reuse `lazy-lock.json`.

## Approaches (CI scope)

1. **Focused, blocking** (agent, gui, guards, pure suites).
2. **Full mirror** of the Linux hermetic list.
3. **Smoke** (generated docs, versioning guard, `cargo check -p leader-nvim`).

Picked: **1 blocking + 2 informational** ("ambas"): the focused job is the gate, the mirror shows the
gap without blocking on suites nobody has fixed yet.

## Design

### The fixes

- `agent/discovery.lua`: `M.search` hands back normalized paths (`vim.fs.normalize`);
  `referenced_elsewhere` compares the normalized `file` with the normalized `own_path`; `M.rel`
  normalizes both sides.
- `agent/context/providers/ddd.lua`: normalize the buffer name before comparing it with the index
  root (today `C:\…` never matches `C:/…`, so the provider gives up).
- `agent/runs/store.lua`: `vim.uv.fs_rename` for the compaction (keeps `os.rename` as a fallback).
- Any other site a failing test points at: the same rule, normalize at the comparison.
- Evidence that it worked: the 7 lines of `scripts/test-agent.lua` green on Windows with `FAILURES` gone.

### The CI

One `windows` job in `.github/workflows/ci.yml` on `windows-latest`, in Git Bash:

1. checkout, Neovim by Chocolatey, `%LOCALAPPDATA%\nvim` a junction to the checkout's `nvim/`.
2. Plugins restored with `lazy` (cache `%LOCALAPPDATA%\nvim-data` keyed by `lazy-lock.json`).
3. Blocking step: the suites measured green on Windows (agent, tiers, gui, backends, docs, commit,
   the release guards, the generated docs and cheatsheet checks).
4. Informational step (`continue-on-error: true`): the hermetic list the Linux job runs.

The exact suite list of step 3 is measured, not guessed: a suite is added when it passes on the
Windows runner and taken out when it goes red (its failure list lives in a comment of the workflow).

## What is left to the builder

Which suites end up in the blocking list, the cache key, and whether the config junction must be
made with `cmd /c mklink /J` or `New-Item -ItemType Junction`.
