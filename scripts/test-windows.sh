#!/bin/sh
# The suites measured green on Windows (Git Bash + native Neovim), run by the windows CI job.
# Still red on Windows (left out so the blocking check says something true):
#   - test-gui.lua: "the agent menu opens without asking the backends" times a cold require (162 ms > 150 ms)
#   - the Linux hermetic list (session prefs release panes terminal escape chat-pure flat bigfile history):
#     the informational windows-mirror job shows them
#   - the rest of scripts/test-agent.sh's list: measured separately, not all green yet
ROOT="$(cygpath -m "$(cd "$(dirname "$0")/.." && pwd)")"
LEADER_TEST_STATE="$(cygpath -m "$(mktemp -d)")"
export LEADER_TEST_STATE
. "$ROOT/scripts/hermetic.sh"

command -v nvim >/dev/null 2>&1 || { echo "test-windows: nvim is not in PATH" >&2; exit 2; }

status=0
for suite in test-agent.lua test-agent-tiers.lua test-agent-backends.lua test-agent-docs.lua test-commit.lua; do
  out="$(AGENT_TEST_ROOT="$ROOT" NVIM_NO_LOCAL=1 NVIM_LIGHT=0 nvim --headless \
    -c "lua vim.defer_fn(function() local ok, e = pcall(dofile, '$ROOT/scripts/$suite'); if not ok then print('ERROR: ' .. tostring(e)); vim.cmd('cquit 1') end end, 1200)" 2>&1 | tr '\r' '\n')"
  printf '%s\n' "$out"
  printf '%s\n' "$out" | grep -q '^FAIL\|^ERROR\|FAILURES' && status=1
  printf '%s\n' "$out" | grep -q 'ALL OK' || status=1
done
sh "$(dirname "$0")/test-check-release.sh" || status=1
exit "$status"
