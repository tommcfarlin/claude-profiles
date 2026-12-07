#!/bin/bash
#
# install-router.sh
# Builds "Claude Router.app" and makes it the default handler for claude://
# links. When a link arrives, the router asks which running Claude instance
# gets it. The script saves the previous handler, so uninstall-router.sh can
# restore it.
#
# The script never changes /Applications/Claude.app.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LAUNCHER_DIR="$HOME/Applications"
STATE_DIR="$HOME/Library/Application Support/claude-profiles"
DRY_RUN=0
SET_DEFAULT=1
ICON_HUE=260
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

usage() {
  cat <<'EOF'
Usage: ./install-router.sh [options]

Builds ~/Applications/Claude Router.app and makes it the claude:// handler.

Options:
  --dry-run            Print the commands, but do not run them.
  --no-default         Build the router, but do not change the claude:// handler.
  --launcher-dir <dir> Folder for the router app (default: ~/Applications).
  -h, --help           Show this help.

Show the current claude:// handler:
  swift router/url-handler.swift get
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
    --no-default) SET_DEFAULT=0 ;;
    --launcher-dir) shift; LAUNCHER_DIR="${1:-}" ;;
    -h|--help) usage; exit 0 ;;
    *) die "unknown option: $1 (see --help)" ;;
  esac
  shift
done

[ "$(uname -s)" = "Darwin" ] || die "this script runs only on macOS"
for tool in swiftc swift codesign iconutil; do
  command -v "$tool" >/dev/null 2>&1 || die "$tool not found. Install the Xcode Command Line Tools: xcode-select --install"
done

APP="$LAUNCHER_DIR/Claude Router.app"
HANDLER_TOOL="$SCRIPT_DIR/router/url-handler.swift"
PREVIOUS_FILE="$STATE_DIR/previous-claude-handler"

note "Router app:  $APP"
[ "$DRY_RUN" -eq 1 ] && note "Mode:        dry run (nothing changes)"

CURRENT="$(swift "$HANDLER_TOOL" get)"
note "The current claude:// handler is: ${CURRENT:-<none>}"
note ""

if [ -e "$APP" ]; then
  run rm -rf "$APP"
fi
run mkdir -p "$APP/Contents/MacOS"
run cp "$SCRIPT_DIR/router/Info.plist" "$APP/Contents/Info.plist"
note "Compiling the router (this can take a minute)."
run swiftc -O -o "$APP/Contents/MacOS/ClaudeRouter" "$SCRIPT_DIR/router/main.swift"
# Icon: the Claude icon with a hue shift, so the router dialog is easy to tell apart.
WORK="$(mktemp -d "${TMPDIR:-/tmp}/claude-router.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
run mkdir -p "$APP/Contents/Resources"
run swift "$SCRIPT_DIR/lib/tint-icon.swift" /Applications/Claude.app "$WORK/AppIcon.iconset" "$ICON_HUE"
run iconutil -c icns "$WORK/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"
run codesign --force --sign - "$APP"
run "$LSREGISTER" -f "$APP"

if [ "$SET_DEFAULT" -eq 0 ]; then
  note "Done. The claude:// handler did not change."
  exit 0
fi

# Save the previous handler once. Do not overwrite it with the router itself.
case "$CURRENT" in
  *"/Claude Router.app") note "note: the router is already the handler. The saved previous handler is kept." ;;
  "") ;;
  *)
    run mkdir -p "$STATE_DIR"
    if [ "$DRY_RUN" -eq 0 ]; then
      printf '%s\n' "$CURRENT" > "$PREVIOUS_FILE"
    fi
    note "Previous handler saved to (or, in a dry run, would be saved to): $PREVIOUS_FILE"
    ;;
esac

run swift "$HANDLER_TOOL" set "$APP"

note ""
note "Done. claude:// links now open Claude Router."
note "If Claude takes the handler back after an update, run this script again."
note "To undo: ./uninstall-router.sh"
