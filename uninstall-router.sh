#!/bin/bash
#
# uninstall-router.sh
# Gives claude:// links back to the previous handler (or to
# /Applications/Claude.app), then removes "Claude Router.app".

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LAUNCHER_DIR="$HOME/Applications"
STATE_DIR="$HOME/Library/Application Support/claude-profiles"
DRY_RUN=0
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

usage() {
  cat <<'EOF'
Usage: ./uninstall-router.sh [options]

Restores the previous claude:// handler and removes Claude Router.app.

Options:
  --dry-run            Print the commands, but do not run them.
  --launcher-dir <dir> Folder of the router app (default: ~/Applications).
  -h, --help           Show this help.
EOF
}

die() { printf 'error: %s\n' "$*" >&2; exit 1; }
note() { printf '%s\n' "$*"; }

run() {
  printf '+'
  printf ' %q' "$@"
  printf '\n'
  if [ "$DRY_RUN" -eq 0 ]; then
    "$@"
  fi
}

while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) DRY_RUN=1 ;;
    --launcher-dir) shift; LAUNCHER_DIR="${1:-}" ;;
    -h|--help) usage; exit 0 ;;
    *) die "unknown option: $1 (see --help)" ;;
  esac
  shift
done

APP="$LAUNCHER_DIR/Claude Router.app"
HANDLER_TOOL="$SCRIPT_DIR/router/url-handler.swift"
PREVIOUS_FILE="$STATE_DIR/previous-claude-handler"

TARGET="/Applications/Claude.app"
if [ -f "$PREVIOUS_FILE" ]; then
  SAVED="$(cat "$PREVIOUS_FILE")"
  if [ -d "$SAVED" ]; then
    TARGET="$SAVED"
  else
    note "note: the saved handler $SAVED no longer exists. Using $TARGET."
  fi
fi
[ -d "$TARGET" ] || die "$TARGET not found. Nothing changed."

note "claude:// links will open: $TARGET"
[ "$DRY_RUN" -eq 1 ] && note "Mode: dry run (nothing changes)"

run swift "$HANDLER_TOOL" set "$TARGET"

if [ -e "$APP" ]; then
  run "$LSREGISTER" -u "$APP"
  run rm -rf "$APP"
fi
if [ -f "$PREVIOUS_FILE" ]; then
  run rm -f "$PREVIOUS_FILE"
fi

note "Done."
