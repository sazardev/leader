#!/bin/sh
# Versioning guards (scripts/check-release.sh): every check fails when it must, on a throwaway repo.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCRIPT="$ROOT/scripts/check-release.sh"
fails=0
pass() { printf '  ✔ %s\n' "$1"; }
check() { # check <name> <wanted exit> <command...>
  name=$1
  want=$2
  shift 2
  "$@" >/dev/null 2>&1
  got=$?
  if [ "$got" = "$want" ]; then
    pass "$name"
  else
    printf '  ✘ %s (exit %s, wanted %s)\n' "$name" "$got" "$want"
    fails=$((fails + 1))
  fi
}

fixture=$(mktemp -d)
trap 'rm -rf "$fixture"' EXIT
mkdir -p "$fixture/app/crates/leader-gui" "$fixture/app/crates/leader-nvim"
git -C "$fixture" init -q
git -C "$fixture" config user.email t@t
git -C "$fixture" config user.name t
git -C "$fixture" config commit.gpgsign false
commit() { git -C "$fixture" add -A && git -C "$fixture" commit -qm "$1"; }

# A whole consistent version across every file that carries it
version() {
  printf '%s\n' "$1" >"$fixture/VERSION"
  for crate in leader-gui leader-nvim; do
    printf '[package]\nname = "%s"\nversion = "%s"\n' "$crate" "$1" >"$fixture/app/crates/$crate/Cargo.toml"
  done
  printf '[[package]]\nname = "leader-gui"\nversion = "%s"\n\n[[package]]\nname = "leader-nvim"\nversion = "%s"\n' "$1" "$1" >"$fixture/app/Cargo.lock"
  printf '# Changelog\n\n## [%s] - 2026-01-01\n\n### Fixes\n\n- something\n' "$1" >"$fixture/CHANGELOG.md"
}

version 1.2.3
commit "chore(release): v1.2.3"

check "a consistent, released repo passes" 0 env CHECK_ROOT="$fixture" sh "$SCRIPT"

printf '[package]\nname = "leader-gui"\nversion = "1.2.2"\n' >"$fixture/app/crates/leader-gui/Cargo.toml"
check "a crate that disagrees fails" 1 env CHECK_ROOT="$fixture" sh "$SCRIPT"
git -C "$fixture" checkout -q -- .

printf '[[package]]\nname = "leader-gui"\nversion = "1.2.3"\n\n[[package]]\nname = "leader-nvim"\nversion = "1.2.0"\n' >"$fixture/app/Cargo.lock"
check "the Cargo lock that disagrees fails" 1 env CHECK_ROOT="$fixture" sh "$SCRIPT"
git -C "$fixture" checkout -q -- .

printf '# Changelog\n\n## [1.0.0] - 2026-01-01\n' >"$fixture/CHANGELOG.md"
check "a missing CHANGELOG section fails" 1 env CHECK_ROOT="$fixture" sh "$SCRIPT"
git -C "$fixture" checkout -q -- .

printf 'not-a-version\n' >"$fixture/VERSION"
check "a VERSION that is not semver fails" 1 env CHECK_ROOT="$fixture" sh "$SCRIPT"
git -C "$fixture" checkout -q -- .

printf 'local x = 1\n' >"$fixture/feature.lua"
commit "feat(x): something new"
check "a feat after the last release fails" 1 env CHECK_ROOT="$fixture" sh "$SCRIPT"
check "the hook mode only warns" 0 env CHECK_ROOT="$fixture" sh "$SCRIPT" --hook

printf '\n'
if [ "$fails" -gt 0 ]; then
  printf 'FAILURES: %s\n' "$fails"
  exit 1
fi
printf 'ALL OK\n'
