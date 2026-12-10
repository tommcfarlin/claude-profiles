#!/bin/bash
#
# router-test.sh
# Tests Claude Router end to end with fake Claude instances. The fakes have
# their own bundle ID, so the router under test never sees, sends to, or
# stops a real Claude instance. The test does not change the claude://
# handler and does not install anything. Everything goes in a temp folder.
#
# Usage: tests/router-test.sh

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
FAKE_ID="io.github.claude-profiles.test-fake-claude"

for tool in swiftc open pgrep; do
  command -v "$tool" >/dev/null 2>&1 || { echo "error: $tool not found" >&2; exit 1; }
done

# Use the physical path. macOS reports /var/... processes as /private/var/...,
# and cleanup finds the fakes by path.
T="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/router-test.XXXXXX")" && pwd -P)"
FAKE="$T/Fake Claude.app"
OUT="$T/out"
ROUTER="$T/ClaudeRouter"
FAILS=0

# Stop only the fake instances, by process ID.
cleanup() {
  pids="$(pgrep -f -- "$FAKE/Contents/MacOS/FakeClaude" || true)"
  [ -z "$pids" ] || kill $pids 2>/dev/null || true
  rm -rf "$T"
}
trap cleanup EXIT

pass() { printf 'ok    %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; FAILS=$((FAILS + 1)); }

# Run the router under test against the fakes only.
router() {
  CLAUDE_ROUTER_BUNDLE_ID="$FAKE_ID" CLAUDE_ROUTER_APP="$FAKE" \
    CLAUDE_ROUTER_LAUNCHER_DIR="$T/launchers" "$ROUTER" "$@"
}

# Wait until the router lists <count> fake instances.
wait_for_count() {
  i=0
  while [ "$(router --list | grep -c . || true)" != "$1" ]; do
    i=$((i + 1))
    [ "$i" -lt 50 ] || return 1
    /bin/sleep 0.2
  done
}

# Wait until <log> holds <url>.
wait_for_line() {
  i=0
  while ! grep -qxF -- "$2" "$OUT/$1.log" 2>/dev/null; do
    i=$((i + 1))
    [ "$i" -lt 50 ] || return 1
    /bin/sleep 0.2
  done
}

expect_log() {  # <test name> <log> <url>
  if wait_for_line "$2" "$3"; then pass "$1"; else fail "$1 ($2.log does not have $3)"; fi
}

expect_not_in() {  # <test name> <url> <log>...
  name="$1"; url="$2"; shift 2
  for log in "$@"; do
    if grep -qxF -- "$url" "$OUT/$log.log" 2>/dev/null; then
      fail "$name ($log.log also got $url)"; return
    fi
  done
  pass "$name"
}

echo "Building the router and the fake instance in $T"
mkdir -p "$OUT" "$FAKE/Contents/MacOS" "$FAKE/Contents/Resources" "$T/launchers/Claude Home.app/Contents"
swiftc -O -o "$ROUTER" "$ROOT/router/main.swift"
swiftc -O -o "$FAKE/Contents/MacOS/FakeClaude" "$SCRIPT_DIR/fake-claude.swift"
printf '%s\n' "$OUT" > "$FAKE/Contents/Resources/out-dir.txt"
cat > "$FAKE/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>FakeClaude</string>
  <key>CFBundleIdentifier</key><string>$FAKE_ID</string>
  <key>CFBundleName</key><string>Fake Claude</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>LSUIElement</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$FAKE" >/dev/null 2>&1
# A launcher like the one "create-profile.sh --default" makes.
cat > "$T/launchers/Claude Home.app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Claude Home</string>
  <key>ClaudeProfilesDefault</key><true/>
</dict></plist>
PLIST
echo ""

# 1. No instance runs: the router starts the app with the link.
if [ -n "$(CLAUDE_ROUTER_BUNDLE_ID="$FAKE_ID" "$ROUTER" --list)" ]; then
  echo "error: a fake instance from an earlier test run is running. Stop it, then run this again:" >&2
  pgrep -fl -- "Fake Claude.app/Contents/MacOS/FakeClaude" >&2 || true
  exit 1
fi
pass "no fake instance runs at the start"
router --route "claude://test/start?code=1" >/dev/null
expect_log "no instance: the app starts and gets the link" default "claude://test/start?code=1"

# 2. Start several profile instances next to the default one, like the
# launchers do. The router has no limit. Set ROUTER_TEST_PROFILES to test more.
PROFILES="${ROUTER_TEST_PROFILES:-Alpha Beta Gamma Delta Epsilon}"
ALL_LOGS="default"
EXPECTED="Claude Home,"
COUNT=1
for name in $PROFILES; do
  open -n -a "$FAKE" --args "--user-data-dir=$T/data/Claude-$name"
  ALL_LOGS="$ALL_LOGS Claude-$name"
  COUNT=$((COUNT + 1))
done
for name in $(printf '%s\n' $PROFILES | LC_ALL=C sort); do
  EXPECTED="${EXPECTED}Claude $name,"
done
if wait_for_count "$COUNT"; then pass "$COUNT instances run"; else fail "$COUNT instances do not run"; fi

LIST="$(router --list | cut -f2 | tr '\n' ',')"
if [ "$LIST" = "$EXPECTED" ]; then
  pass "the router finds all $COUNT instances by name ($LIST)"
else
  fail "names are wrong: $LIST (expected $EXPECTED)"
fi

# 3. Two or more instances: a choice is necessary.
set +e; router --route "claude://test/none" >/dev/null 2>&1; code=$?; set -e
if [ "$code" -eq 3 ]; then pass "no choice: the router sends nothing"; else fail "no choice: exit code $code"; fi

# 4. Each link goes to the chosen instance only.
n=10
for log in $ALL_LOGS; do
  if [ "$log" = default ]; then label="Claude Home"; else label="Claude ${log#Claude-}"; fi
  url="claude://test/route?code=$n"
  router --route "$url" --choose "$label" >/dev/null
  expect_log "link goes to $label" "$log" "$url"
  others=""
  for other in $ALL_LOGS; do [ "$other" = "$log" ] || others="$others $other"; done
  # shellcheck disable=SC2086
  expect_not_in "$label link does not go to the others" "$url" $others
  n=$((n + 1))
done

# 5. A dry run sends nothing.
router --route "claude://test/dry" --choose "Claude Home" --dry-run >/dev/null
/bin/sleep 1
# shellcheck disable=SC2086
expect_not_in "dry run sends nothing" "claude://test/dry" $ALL_LOGS

# 6. Profile instances quit: the router sees only the one that is left.
for name in $PROFILES; do
  pid="$(pgrep -f -- "--user-data-dir=$T/data/Claude-$name" || true)"
  [ -z "$pid" ] || kill "$pid"
done
if wait_for_count 1; then pass "one instance runs"; else fail "one instance does not run"; fi
router --route "claude://test/single?code=5" >/dev/null
expect_log "one instance: it gets the link without a choice" default "claude://test/single?code=5"

echo ""
if [ "$FAILS" -eq 0 ]; then
  echo "All router tests passed."
else
  echo "$FAILS router test(s) failed."
  exit 1
fi
