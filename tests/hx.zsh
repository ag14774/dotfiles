#!/usr/bin/env zsh
# The hx wrapper (config/.local/bin/hx) starts Helix with the .venv/bin of the
# nearest folder with a .venv or a pyproject.toml first on PATH, and finds the
# real Helix without finding itself again.

set -eu

ROOT=${0:A:h:h}
TMP=$(mktemp -d)
TMP=${TMP:A}
trap 'rm -rf "$TMP"' EXIT

fail() {
  print -u2 "FAIL: $*"
  exit 1
}

# A wrapper that keeps finding itself would exec forever: stop it after 5 s.
within5s() {
  "$@" &
  local pid=$! i
  for i in {1..50}; do
    kill -0 $pid 2>/dev/null || { wait $pid; return }
    sleep 0.1
  done
  kill $pid
  print -u2 "still running after 5 s: $*"
  return 124
}

# Stand-ins for Helix, after the wrapper on PATH: each prints its name, the
# first folder on its PATH, then its arguments.
mkdir -p "$TMP/wrapper" "$TMP/copy" "$TMP/real" "$TMP/arch" "$TMP/plain" \
  "$TMP/proj/src/pkg" "$TMP/proj/nested" "$TMP/venvonly/.venv/bin"
ln -s "$ROOT/config/.local/bin/hx" "$TMP/wrapper/hx"
cp "$ROOT/config/.local/bin/hx" "$TMP/copy/hx"
for name in real/hx arch/helix; do
  cat >"$TMP/$name" <<EOF
#!/bin/sh
printf '%s\n' ${name%%/*} "\${PATH%%:*}" "\$@"
EOF
  chmod +x "$TMP/$name"
done
touch "$TMP/proj/pyproject.toml" "$TMP/proj/nested/pyproject.toml"
outer=$PATH
export PATH="$TMP/wrapper:$TMP/real:$outer"

cd "$TMP/plain"
[[ $(hx) == "real"$'\n'"$TMP/wrapper" ]] || fail "outside a project, PATH should stay as it is"
[[ $(hx "a b" -c) == "real"$'\n'"$TMP/wrapper"$'\n'"a b"$'\n'"-c" ]] || fail "the arguments should reach hx as they are"

cd "$TMP/proj/src/pkg"
[[ $(hx) == "real"$'\n'"$TMP/proj/.venv/bin" ]] || fail "the project's .venv/bin should come first, before .venv exists"
cd "$TMP/proj/nested"
[[ $(hx) == "real"$'\n'"$TMP/proj/nested/.venv/bin" ]] || fail "the nearest pyproject.toml should win"
cd "$TMP/venvonly"
[[ $(hx) == "real"$'\n'"$TMP/venvonly/.venv/bin" ]] || fail "a .venv without pyproject.toml should count"

cd "$TMP/plain"
out=$(PATH="$TMP/copy:$TMP/wrapper:$TMP/real:$outer" within5s hx) || fail "two copies of the wrapper on PATH: $out"
[[ $out == "real"$'\n'"$TMP/copy" ]] || fail "two copies of the wrapper should reach the real hx: $out"
out=$(PATH="$TMP/real:$outer" "$ROOT/config/.local/bin/hx") || fail "by its path, off PATH: $out"
[[ $out == "real"$'\n'"$TMP/real" ]] || fail "run by its path, the wrapper should find the hx on PATH: $out"
[[ $(PATH="$TMP/wrapper:$TMP/arch" hx) == "arch"$'\n'"$TMP/wrapper" ]] || fail "without another hx, helix should start"
out=$(PATH="$TMP/wrapper" hx 2>&1) && fail "hx ran without a Helix: $out"
[[ $out == "hx: no Helix (hx or helix) on PATH besides $TMP/wrapper/hx" ]] || fail "unexpected message: $out"

print "hx tests: ok"
