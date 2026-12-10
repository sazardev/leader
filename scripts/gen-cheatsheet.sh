#!/bin/sh
# Regenerates CHEATSHEET.md from the config's real keymaps.
#   scripts/gen-cheatsheet.sh           writes CHEATSHEET.md
#   scripts/gen-cheatsheet.sh --check   exit 1 if CHEATSHEET.md is out of date
# Requires nvim and the plugins installed (this config linked as the nvim config).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/scripts/hermetic.sh"

command -v nvim >/dev/null 2>&1 || { echo "gen-cheatsheet: nvim is not in PATH" >&2; exit 2; }

# nvim.exe on Windows cannot open an MSYS path (/c/...): the luafile fails,
# nvim stays open and the pre-commit hook hangs forever. Hand it a native
# path when the shell can produce one, and bound the whole run with timeout.
LUA="$ROOT/scripts/gen-cheatsheet.lua"
case "$(uname -s 2>/dev/null)" in
  *MINGW*|*MSYS*|*CYGWIN*)
    command -v cygpath >/dev/null 2>&1 && LUA="$(cygpath -m "$LUA")"
    ;;
esac

run_nvim() {
  CHEATSHEET_OUT="$ROOT/CHEATSHEET.md" \
  CHEATSHEET_CHECK="$([ "$1" = "--check" ] && echo 1 || echo 0)" \
  NVIM_NO_LOCAL=1 NVIM_LIGHT=0 HERDR_ENV=1 NVIM_EXPERIMENTAL=1 \
    nvim --headless -c "luafile $LUA"
}
if command -v timeout >/dev/null 2>&1; then
  run_nvim "$1" 2>/dev/null || { echo "gen-cheatsheet: nvim did not finish cleanly (timeout or error)" >&2; exit 1; }
else
  run_nvim "$1"
fi
