# Windows Support Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fix the 7 Windows-only failures of the agent suite at their root cause, then keep Windows honest with a blocking CI job and an informational full mirror.

**Architecture:** Path identity on Windows (mixed `\` and `/` between nvim, `vim.fs.root` and ripgrep) is normalized at the comparisons in `agent/discovery.lua`, `agent/ddd/rules.lua` and `agent/context/providers/ddd.lua`; `agent/runs/store.lua` compacts with `vim.uv.fs_rename` (it replaces the file on Windows, `os.rename` does not). `scripts/test-windows.sh` runs the suites measured green on Windows, and `.github/workflows/ci.yml` calls it plus a non-blocking mirror of the Linux list.

**Tech Stack:** Neovim Lua config; Git Bash on Windows; GitHub Actions `windows-latest`.

**Spec:** `docs/superpowers/specs/2026-12-23-windows-support-design.md`

## Global Constraints

- English for code comments, docs and commits; Conventional Commits on the first line (the `.githooks/commit-msg` hook enforces it, max 72 chars).
- The `.githooks/pre-commit` hook regenerates `CHEATSHEET.md`, `docs/docs/index.html` and `docs/offline.html` and adds them to the commit: never hand-edit those files.
- Repo Lua style: 2 spaces, 120 columns, `require "x"` without parentheses.
- Never skip or guard a failing test on Windows to make it pass: fix the code it exercises, or ledger why the test itself is wrong.
- `scripts/test-agent.lua` has 7 failures on Windows at the start (compact, wiring, ddd provider, contracts ×2, ports, referenced_elsewhere). Each task lowers that number and the final one must reach `0` failures on Windows.
- Run one suite on Windows with, `<suite>` replaced:
  `$state = Join-Path $env:TEMP ("s-" + [guid]::NewGuid().ToString("N")); New-Item -ItemType Directory $state | Out-Null; $env:XDG_STATE_HOME = $state; $env:AGENT_TEST_ROOT = "C:\Users\salazaro\leader"; $env:NVIM_NO_LOCAL = "1"; $env:NVIM_LIGHT = "0"; nvim --headless -c "lua vim.defer_fn(function() local ok, e = pcall(dofile, 'C:/Users/salazaro/leader/scripts/<suite>.lua'); if not ok then print('ERROR: ' .. tostring(e)); vim.cmd('cquit 1') end end, 1200)" 2>&1 | Select-String -Pattern "^FAIL|^ERROR|FAILURES|ALL OK|^ok"; Remove-Item -Recurse -Force $state`
- The path rule for every fix here: **compare normalized paths** (`vim.fs.normalize`, which on Windows turns `\` into `/`), never a raw substring or `==` between a path from nvim and one from ripgrep.

## Review Focus

- A path from ripgrep with a different separator or drive-letter case than the one from nvim: the comparison must still identify the same file (both sides normalized, never one).
- A project whose root is the current directory vs an absolute path: `discovery.rel` must return the relative path in both.
- A model id whose effort list is empty vs unknown (unchanged here, but the effort pickers must not regress).
- A compaction that runs when the history file is the one being rewritten (open handle on Windows): the rename must replace it, not fail silently.
- The CI job on a pull request: it must run the same commands a person runs locally, not a private variant that passes only in CI.

---

### Task 1: The history compacts on Windows

**Files:**
- Modify: `nvim/lua/agent/runs/store.lua` (`M.compact`, around line 120)
- Test: `scripts/test-agent.lua` (`compact: 5 > 2×1.5 → the 2 most recent remain with their events`)

**Interfaces:**
- Consumes: nothing.
- Produces: nothing new; `M.compact(max_entries)` keeps its signature.

- [ ] **Step 1: Watch the test fail**

Run: the Global Constraints one-liner with `<suite>` = `test-agent`.
Expected: `FAIL compact: 5 > 2×1.5 → the 2 most recent remain with their events` (`got: { 5, "r5" }`).

- [ ] **Step 2: Fix it**

In `M.compact`, replace `os.rename(tmp, M.path())` with:

```lua
-- os.rename does not replace an existing file on Windows: the history would never compact
local moved, err = (vim.uv or vim.loop).fs_rename(tmp, M.path())
if not moved then
  os.rename(tmp, M.path())
end
```

(`err` is only there for a debugger; do not add logging for it.)

- [ ] **Step 3: Watch it pass**

Run: the same one-liner.
Expected: `ok   compact: 5 > 2×1.5 → the 2 most recent remain with their events` and `FAILURES: 6`.

- [ ] **Step 4: Commit**

```
git add nvim/lua/agent/runs/store.lua
git commit -m "fix(runs): compact the history on Windows too"
```

---

### Task 2: Ripgrep paths are normalized at the discovery boundary

**Files:**
- Modify: `nvim/lua/agent/discovery.lua` (`M.search`, `M.rel`, `M.referenced_elsewhere`)
- Test: `scripts/test-agent.lua` (`referenced_elsewhere: nobody uses it outside its own file`)

**Interfaces:**
- Consumes: nothing.
- Produces: `M.search` hits now carry `path` as `vim.fs.normalize(...)` (forward slashes), `M.rel(path, root) -> string` normalized on both sides, `M.referenced_elsewhere(root, name, own_path, cb)` comparing normalized paths. Signatures unchanged.

- [ ] **Step 1: Watch the test fail**

Run: the one-liner with `<suite>` = `test-agent`.
Expected: `FAIL referenced_elsewhere: nobody uses it outside its own file` (`got: true, want: false`).

- [ ] **Step 2: Fix it**

- In `M.search`'s parser: `hits[#hits + 1] = { path = vim.fs.normalize(path), line = tonumber(n), text = text }`.
- In `M.referenced_elsewhere`: compare `vim.fs.normalize(file) ~= vim.fs.normalize(own_path)`.
- In `M.rel`: `path, root = vim.fs.normalize(path), vim.fs.normalize(root)` before the prefix check.

- [ ] **Step 3: Watch it pass**

Run: the same one-liner.
Expected: `ok   referenced_elsewhere: nobody uses it outside its own file` and `FAILURES: 5` (the contracts/ports lines may go green here too: note which ones are still red for Task 4).

- [ ] **Step 4: Commit**

```
git add nvim/lua/agent/discovery.lua
git commit -m "fix(discovery): compare normalized paths from ripgrep"
```

---

### Task 3: The DDD provider and the aggregate wiring

**Files:**
- Modify: `nvim/lua/agent/context/providers/ddd.lua` (`collect`, the `abs`/`root` prefix check)
- Modify: `nvim/lua/agent/ddd/rules.lua` (`M.wire`, the `file:sub(#index.root + 2)` comparison)
- Test: `scripts/test-agent.lua` (`ddd provider: section with the file's layer`, `wiring: the implementation only lives in its own file → not wired`)

**Interfaces:**
- Consumes: Task 2's normalized rg paths.
- Produces: nothing new; both functions keep their signatures.

- [ ] **Step 1: Watch the tests fail**

Run: the one-liner with `<suite>` = `test-agent`.
Expected: `FAIL ddd provider: section with the file's layer` (`got: nil`) and `FAIL wiring: ...` (`got: true`).

- [ ] **Step 2: Fix them**

- `ddd.lua`: `local abs = vim.fs.normalize(vim.api.nvim_buf_get_name(target.buf))` and normalize `root` too before `abs:sub(1, #root) ~= root`.
- `rules.lua` `M.wire`: `if vim.fs.normalize(file) ~= vim.fs.normalize(index.root .. "/" .. agg.impl.file) then wired = true ...`.

- [ ] **Step 3: Watch them pass**

Run: the same one-liner.
Expected: both lines `ok`, and only the contracts/ports lines (if any) left in `FAILURES`.

- [ ] **Step 4: Commit**

```
git add nvim/lua/agent/context/providers/ddd.lua nvim/lua/agent/ddd/rules.lua
git commit -m "fix(ddd): match project paths on Windows"
```

---

### Task 4: The contracts and ports providers

**Files:**
- Modify: whatever the remaining failures point at (`agent/repository/contracts/init.lua`, `agent/context/providers/contracts.lua`, `agent/context/providers/ports.lua`, `agent/service/*` are the candidates)
- Test: `scripts/test-agent.lua` (`contracts provider: port, missing ones and example (with paths)`, `contracts brings the entity the port names...`, `ports provider: each port with its path and 'call only these methods'`)

**Interfaces:**
- Consumes: Tasks 2 and 3.
- Produces: no API change; the remaining raw-path comparisons normalized.

- [ ] **Step 1: List what is still red**

Run: the one-liner with `<suite>` = `test-agent`.
Expected: the three `contracts`/`ports` lines (or fewer if Task 2 fixed them). If none, the task is a verification: skip to Step 4.

- [ ] **Step 2: Find each comparison**

For each red line, read the assertion in `scripts/test-agent.lua`, then the provider it exercises, and find where a path from ripgrep / `vim.fs.root` / a buffer name is compared with another one. Rule: normalize both sides at the comparison (never only one, never the assertion).
Record in the commit body what each line was actually comparing.

- [ ] **Step 3: Watch them pass**

Run: the same one-liner.
Expected: `FAILURES: 0` and no `FAIL` line on Windows.

- [ ] **Step 4: Commit**

```
git add -A nvim/lua/agent
git commit -m "fix(contracts): match port and implementation paths on Windows"
```

---

### Task 5: `scripts/test-windows.sh`, the suites measured green on Windows

**Files:**
- Create: `scripts/test-windows.sh`
- Test: itself (run it on Windows)

**Interfaces:**
- Consumes: the suites of `scripts/test-agent.sh` that pass on Windows after Tasks 1-4.
- Produces: `scripts/test-windows.sh` (exit 0 when every suite in it passes), the one list the CI job will call.

- [ ] **Step 1: Measure which suites are green**

Run each of these on Windows with the Global Constraints one-liner and write down the result: `test-agent`, `test-agent-tiers`, `test-agent-backends`, `test-agent-docs`, `test-commit`, `test-gui`.
Expected after Tasks 1-4: `test-agent` `FAILURES: 0`; check the others; only the ones that pass go in the list.

- [ ] **Step 2: Write the script**

Same shape as `scripts/test-agent.sh`, with `ROOT` converted (`ROOT="$(cygpath -m "$(cd "$(dirname "$0")/.." && pwd)")"`, the state dir a Windows path through `cygpath -m`), a `for suite in ...` list of the measured ones plus `sh scripts/test-check-release.sh`, and a comment listing the suites still red on Windows:

```sh
#!/bin/sh
# The suites that pass on Windows (Git Bash + native Neovim), run by the Windows CI job.
# Still red on Windows: <the measured list, with one word each on why>
ROOT="$(cygpath -m "$(cd "$(dirname "$0")/.." && pwd)")"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export XDG_STATE_HOME="$(cygpath -m "$tmp")"
export AGENT_TEST_ROOT="$ROOT"
export NVIM_NO_LOCAL=1 NVIM_LIGHT=0
status=0
for suite in test-agent.lua test-agent-tiers.lua test-gui.lua; do
  out="$(nvim --headless -c "lua vim.defer_fn(function() local ok, e = pcall(dofile, '$ROOT/scripts/$suite'); if not ok then print('ERROR: ' .. tostring(e)); vim.cmd('cquit 1') end end, 1200)" 2>&1 | tr '\r' '\n')"
  printf '%s\n' "$out" | grep -E '^(FAIL|ERROR)|FAILURES|ALL OK' || true
  printf '%s\n' "$out" | grep -q 'ALL OK' || status=1
done
sh "$(dirname "$0")/test-check-release.sh" || status=1
exit "$status"
```

(The list in the `for` is exactly what Step 1 measured.)

- [ ] **Step 3: Run it**

Run: `sh scripts/test-windows.sh` in Git Bash.
Expected: exit 0, `ALL OK` from the suites in the list.

- [ ] **Step 4: Commit**

```
git add scripts/test-windows.sh
git commit -m "test(windows): the suites that pass on Windows"
```

---

### Task 6: The Windows CI jobs

**Files:**
- Modify: `.github/workflows/ci.yml`

**Interfaces:**
- Consumes: `scripts/test-windows.sh` (Task 5).
- Produces: a `windows` job (blocking) and a `windows-mirror` job (informational).

- [ ] **Step 1: Write the jobs**

After the `docs` job, add:

```yaml
  windows:
    name: Windows (the suites that pass there)
    runs-on: windows-latest
    steps:
      - uses: actions/checkout@v7
      - name: Neovim
        run: choco install neovim --no-progress -y
      - name: Link the config
        shell: pwsh
        run: |
          New-Item -ItemType Junction -Path "$env:LOCALAPPDATA\nvim" -Target "$PWD\nvim"
      - uses: actions/cache@v4
        with:
          path: ${{ env.LOCALAPPDATA }}\nvim-data
          key: nvim-data-${{ runner.os }}-${{ hashFiles('nvim/lazy-lock.json') }}
      - name: Plugins
        shell: bash
        run: nvim --headless "+Lazy! restore" +qa
      - name: Suites
        shell: bash
        run: sh scripts/test-windows.sh
      - name: Generated docs and cheatsheet
        shell: bash
        run: sh scripts/gen-cheatsheet.sh --check

  windows-mirror:
    name: Windows mirror (informational)
    runs-on: windows-latest
    continue-on-error: true
    steps:
      - uses: actions/checkout@v7
      - name: Neovim
        run: choco install neovim --no-progress -y
      - name: Link the config
        shell: pwsh
        run: |
          New-Item -ItemType Junction -Path "$env:LOCALAPPDATA\nvim" -Target "$PWD\nvim"
      - uses: actions/cache@v4
        with:
          path: ${{ env:LOCALAPPDATA }}\nvim-data
          key: nvim-data-${{ runner.os }}-${{ hashFiles('nvim/lazy-lock.json') }}
      - name: Plugins
        shell: bash
        run: nvim --headless "+Lazy! restore" +qa
      - name: The Linux hermetic list
        shell: bash
        run: |
          for suite in session prefs release panes terminal escape chat-pure flat bigfile history; do
            echo "::group::$suite"
            "./scripts/test-$suite.sh" || echo "::warning::$suite fails on Windows"
            echo "::endgroup::"
          done
```

- [ ] **Step 2: Check the YAML**

Run: `nvim --headless -c "lua print(vim.inspect(vim.yaml?))"` does not exist; use any YAML parser you have (`python3 -c "import yaml,sys; yaml.safe_load(open('.github/workflows/ci.yml'))"` when python3 is installed, else read it by hand).
Expected: it parses, and `docs`, `tests`, `rust`, `windows` and `windows-mirror` are the jobs.

- [ ] **Step 3: Commit**

```
git add .github/workflows/ci.yml
git commit -m "ci(windows): a blocking Windows job and an informational mirror"
```

---

### Task 7: Documentation and the final check

**Files:**
- Modify: `AGENTS.md` (the Community and CI bullet)
- Modify: `CONTRIBUTING.md` (how to run the Windows suites, if it has a "Tests" section)

- [ ] **Step 1: Update the texts**

- `AGENTS.md` CI bullet: add the two Windows jobs (`windows` blocking with `scripts/test-windows.sh`, `windows-mirror` informational).
- `CONTRIBUTING.md`: one line: on Windows, run the suites with `sh scripts/test-windows.sh` (Git Bash + Neovim).

- [ ] **Step 2: Run what the change touches**

Run: `sh scripts/test-windows.sh` (Windows) and the `release guards` row of `scripts/test.sh`.
Expected: both exit 0.

- [ ] **Step 3: Check the working tree**

Run: `git status --short`
Expected: only the edited files.

- [ ] **Step 4: Commit**

```
git add AGENTS.md CONTRIBUTING.md
git commit -m "docs: the Windows suites and CI"
```
