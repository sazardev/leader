#!/bin/sh
# Guards the config's versioning: VERSION, the two crates, the Cargo lock and the CHANGELOG
# move together, and nothing is left unreleased (a feat/fix after the last release commit).
# Run by scripts/test.sh and CI. `CHECK_ROOT` points it at a fixture (tests); `--hook` only
# downgrades the unreleased check to a notice (the pre-commit hook must not block the very
# feature commit that the release commit after it will include).
ROOT="${CHECK_ROOT:-$(cd "$(dirname "$0")/.." && pwd)}"
cd "$ROOT" || exit 1
status=0

ok() { printf '  ✔ %s\n' "$1"; }
fail() {
  printf '  ✘ %s\n' "$1" >&2
  status=1
}

version=$(tr -d '[:space:]' <VERSION 2>/dev/null)
if printf '%s' "$version" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$'; then
  ok "VERSION is semver ($version)"
else
  fail "VERSION is not semver: '$version'"
fi

for file in app/crates/leader-gui/Cargo.toml app/crates/leader-nvim/Cargo.toml; do
  got=$(sed -n 's/^version = "\(.*\)"$/\1/p' "$file" | head -1)
  if [ "$got" = "$version" ]; then
    ok "$(basename "$(dirname "$file")") is $version"
  else
    fail "$file says '${got:-nothing}', VERSION says '$version' (bump them together)"
  fi
done

for name in leader-gui leader-nvim; do
  got=$(awk -v n="$name" '$0 == "name = \"" n "\"" { found = 1; next } found && /^version = / {
    gsub(/[^0-9.]/, ""); print; exit
  }' app/Cargo.lock 2>/dev/null)
  if [ "$got" = "$version" ]; then
    ok "app/Cargo.lock has $name $version"
  else
    fail "app/Cargo.lock has $name '${got:-nothing}', VERSION says '$version'"
  fi
done

if grep -q "^## \[$version\]" CHANGELOG.md 2>/dev/null; then
  ok "CHANGELOG.md has a section for $version"
else
  fail "CHANGELOG.md has no '## [$version]' section (run <leader>GRc or write it)"
fi

# Is the newest feat/fix (or the newest release commit) closer to HEAD? A release commit
# releases everything before it, so anything after it is unreleased.
if git rev-parse --git-dir >/dev/null 2>&1; then
  if [ "$(git rev-parse --is-shallow-repository 2>/dev/null)" = "true" ]; then
    printf '  ! shallow clone: the unreleased check is skipped\n'
  else
    pending=$(git log --format=%s | awk '/^(feat|fix)(\(|!|:)/ { print "pending"; exit } /^chore\(release\)/ { print "released"; exit }')
    if [ "$pending" = "pending" ]; then
      if [ "$1" = "--hook" ]; then
        printf '  ! unreleased changes: bump VERSION and the CHANGELOG (<leader>GRc)\n'
      else
        fail "unreleased changes: feat/fix commits after the last release (bump VERSION and the CHANGELOG, <leader>GRc)"
      fi
    else
      ok "everything is released"
    fi
  fi
fi

exit "$status"
