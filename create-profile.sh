#!/bin/bash
#
# create-profile.sh
# Builds a launcher app that opens a separate Claude Desktop instance with its
# own Claude Code configuration directory and its own Electron data directory.
#
# The script never changes /Applications/Claude.app and never touches the
# default directories (~/.claude and ~/Library/Application Support/Claude).

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

CLAUDE_APP="/Applications/Claude.app"
LAUNCHER_DIR="$HOME/Applications"
HUE=150
TINT=1
DRY_RUN=0
FORCE=0
DEFAULT=0
NAME=""

usage() {
  cat <<'EOF'
Usage: ./create-profile.sh <name> [options]

Creates "~/Applications/Claude <Name>.app". The launcher opens Claude Desktop
with these directories:
  CLAUDE_CONFIG_DIR  ~/.claude-<name>
  --user-data-dir    ~/Library/Application Support/Claude-<Name>

Options:
  --dry-run            Print the commands, but do not run them.
  --default            Open the default instance (~/.claude and
                       ~/Library/Application Support/Claude) in a new window
                       process. Use it to start the default instance while
                       another profile runs. The name sets the launcher name only.
  --force              Replace an existing launcher for this profile.
  --hue <degrees>      Hue shift for the launcher icon (default: 150).
  --no-icon            Keep the default AppleScript applet icon.
  --claude-app <path>  Path to Claude.app (default: /Applications/Claude.app).
  --launcher-dir <dir> Folder for the launcher (default: ~/Applications).
  -h, --help           Show this help.

Example:
  ./create-profile.sh work --dry-run
  ./create-profile.sh work
  ./create-profile.sh personal --default
EOF
}

die() { printf 'error: %s\n' "$*" >&2; exit 1; }
note() { printf '%s\n' "$*"; }

# Print a command, then run it (unless --dry-run).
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
    --force) FORCE=1 ;;
    --default) DEFAULT=1 ;;
    --no-icon) TINT=0 ;;
    --hue) shift; HUE="${1:-}" ;;
    --claude-app) shift; CLAUDE_APP="${1:-}" ;;
    --launcher-dir) shift; LAUNCHER_DIR="${1:-}" ;;
    -h|--help) usage; exit 0 ;;
    -*) die "unknown option: $1 (see --help)" ;;
    *)
      [ -z "$NAME" ] || die "only one profile name is allowed"
      NAME="$1"
      ;;
  esac
  shift
done

[ -n "$NAME" ] || { usage; exit 1; }

# Names are letters, digits, "-" and "_". This keeps every path safe to quote
# inside AppleScript and the shell.
case "$NAME" in
  [A-Za-z0-9]*) ;;
  *) die "the name must start with a letter or digit" ;;
esac
if printf '%s' "$NAME" | LC_ALL=C grep -q '[^A-Za-z0-9_-]'; then
  die "the name can contain only letters, digits, '-' and '_'"
fi
case "$HUE" in
  ''|*[!0-9-]*) die "--hue needs a whole number of degrees" ;;
esac

SLUG="$(printf '%s' "$NAME" | tr '[:upper:]' '[:lower:]')"
TITLE="$(printf '%s' "${SLUG:0:1}" | tr '[:lower:]' '[:upper:]')${SLUG:1}"

CONFIG_DIR="$HOME/.claude-$SLUG"
DATA_DIR="$HOME/Library/Application Support/Claude-$TITLE"
LAUNCHER="$LAUNCHER_DIR/Claude $TITLE.app"

# Guard the default directories, even though the names above cannot match them.
for p in "$CONFIG_DIR" "$DATA_DIR"; do
  case "$p" in
    "$HOME/.claude"|"$HOME/.claude/"|"$HOME/Library/Application Support/Claude"|"$HOME/Library/Application Support/Claude/")
      die "refusing to use a default Claude directory: $p" ;;
  esac
done

[ "$(uname -s)" = "Darwin" ] || die "this script runs only on macOS"
[ -d "$CLAUDE_APP" ] || die "Claude.app not found at $CLAUDE_APP"
for tool in osacompile codesign /usr/libexec/PlistBuddy; do
  command -v "$tool" >/dev/null 2>&1 || die "required tool not found: $tool"
done

note "Profile:        $SLUG"
note "Launcher:       $LAUNCHER"
if [ "$DEFAULT" -eq 1 ]; then
  note "Config dir:     ~/.claude (default, not changed)"
  note "Electron data:  ~/Library/Application Support/Claude (default, not changed)"
else
  note "Config dir:     $CONFIG_DIR"
  note "Electron data:  $DATA_DIR"
fi
[ "$DRY_RUN" -eq 1 ] && note "Mode:           dry run (nothing changes)"
note ""

if [ "$DEFAULT" -eq 0 ]; then
  if [ -d "$CONFIG_DIR" ]; then
    note "note: $CONFIG_DIR exists. The profile will use it as it is."
  fi
  if [ -d "$DATA_DIR" ]; then
    note "note: $DATA_DIR exists. The profile will use it as it is."
  fi
fi

if [ -e "$LAUNCHER" ]; then
  if [ "$FORCE" -eq 1 ]; then
    run rm -rf "$LAUNCHER"
  else
    die "$LAUNCHER exists. Use --force to replace the launcher."
  fi
fi

run mkdir -p "$LAUNCHER_DIR"

# AppleScript source. The \" pairs become literal quotes, so the shell that
# "do shell script" starts receives quoted paths.
# With --default, the launcher sets no directories, so Claude uses the default
# ones. "open -n" still starts a new instance when another profile runs.
if [ "$DEFAULT" -eq 1 ]; then
  APPLESCRIPT="do shell script \"open -n -a \\\"$CLAUDE_APP\\\"\""
else
  APPLESCRIPT="do shell script \"open -n -a \\\"$CLAUDE_APP\\\" --env CLAUDE_CONFIG_DIR=\\\"$CONFIG_DIR\\\" --args --user-data-dir=\\\"$DATA_DIR\\\"\""
fi
note "AppleScript: $APPLESCRIPT"
run osacompile -o "$LAUNCHER" -e "$APPLESCRIPT"
if [ "$DEFAULT" -eq 1 ]; then
  # remove-profile.sh reads this key and refuses --purge for this launcher.
  run /usr/libexec/PlistBuddy -c "Add :ClaudeProfilesDefault bool true" "$LAUNCHER/Contents/Info.plist"
fi

if [ "$TINT" -eq 1 ]; then
  if command -v swift >/dev/null 2>&1 && command -v iconutil >/dev/null 2>&1; then
    WORK="$(mktemp -d "${TMPDIR:-/tmp}/claude-profile.XXXXXX")"
    trap 'rm -rf "$WORK"' EXIT
    note "Building the tinted icon (the first swift run can take a minute)."
    run swift "$SCRIPT_DIR/lib/tint-icon.swift" "$CLAUDE_APP" "$WORK/icon.iconset" "$HUE"
    run iconutil -c icns "$WORK/icon.iconset" -o "$WORK/applet.icns"
    run cp "$WORK/applet.icns" "$LAUNCHER/Contents/Resources/applet.icns"
    # osacompile stores the default applet icon in Assets.car. That file and
    # CFBundleIconName override applet.icns, so remove both from the launcher.
    run rm -f "$LAUNCHER/Contents/Resources/Assets.car"
    run /usr/libexec/PlistBuddy -c "Delete :CFBundleIconName" "$LAUNCHER/Contents/Info.plist" 2>/dev/null || true
    run touch "$LAUNCHER"
  else
    note "warning: swift or iconutil not found. The launcher keeps the default icon."
    note "         Install the Xcode Command Line Tools for a tinted icon: xcode-select --install"
  fi
fi

# An edited bundle has a broken signature. Sign it again ad hoc (no identity).
run codesign --force --deep --sign - "$LAUNCHER"
if [ "$DRY_RUN" -eq 0 ]; then
  run codesign --verify "$LAUNCHER"
  run mdimport "$LAUNCHER" || true
fi

note ""
note "Done. Open \"Claude $TITLE\" from Spotlight or $LAUNCHER_DIR."
if [ "$DEFAULT" -eq 1 ]; then
  note "The launcher opens the default instance with its current sign-in and sessions."
else
  note "Sign in inside the new window. The sign-in code is more reliable than the link."
  note "To use the same profile from the CLI:"
  note "  CLAUDE_CONFIG_DIR=\"$CONFIG_DIR\" claude"
fi
