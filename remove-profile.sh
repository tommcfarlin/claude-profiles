#!/bin/bash
#
# remove-profile.sh
# Removes the launcher for a profile. With --purge, it also removes the
# profile's config directory, Electron data directory and CLI Keychain item,
# after you type the profile name to confirm.
#
# The script never changes /Applications/Claude.app and never touches the
# default directories (~/.claude and ~/Library/Application Support/Claude).

set -euo pipefail

LAUNCHER_DIR="$HOME/Applications"
DRY_RUN=0
PURGE=0
NAME=""

usage() {
  cat <<'EOF'
Usage: ./remove-profile.sh <name> [options]

Removes "~/Applications/Claude <Name>.app".

Options:
  --purge              Also remove ~/.claude-<name>,
                       ~/Library/Application Support/Claude-<Name>, and the
                       CLI sign-in for that config dir from the Keychain.
                       You must type the profile name to confirm.
  --dry-run            Print the commands, but do not run them.
  --launcher-dir <dir> Folder of the launcher (default: ~/Applications).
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
    --purge) PURGE=1 ;;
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
case "$NAME" in
  [A-Za-z0-9]*) ;;
  *) die "the name must start with a letter or digit" ;;
esac
if printf '%s' "$NAME" | LC_ALL=C grep -q '[^A-Za-z0-9_-]'; then
  die "the name can contain only letters, digits, '-' and '_'"
fi

SLUG="$(printf '%s' "$NAME" | tr '[:upper:]' '[:lower:]')"
TITLE="$(printf '%s' "${SLUG:0:1}" | tr '[:lower:]' '[:upper:]')${SLUG:1}"

CONFIG_DIR="$HOME/.claude-$SLUG"
DATA_DIR="$HOME/Library/Application Support/Claude-$TITLE"
LAUNCHER="$LAUNCHER_DIR/Claude $TITLE.app"

for p in "$CONFIG_DIR" "$DATA_DIR"; do
  case "$p" in
    "$HOME/.claude"|"$HOME/.claude/"|"$HOME/Library/Application Support/Claude"|"$HOME/Library/Application Support/Claude/")
      die "refusing to touch a default Claude directory: $p" ;;
  esac
done

# Stop if this profile's instance is running. Do not quit it by app name:
# every instance has the same bundle ID, so that can close the wrong one.
if pgrep -f -- "--user-data-dir=$DATA_DIR" >/dev/null 2>&1; then
  die "the \"$TITLE\" instance is running. Quit it with Cmd+Q in its own window, then run this again."
fi

# A launcher made with "create-profile.sh --default" opens the default
# instance. Its profile has no directories of its own, so --purge stops here.
if [ "$PURGE" -eq 1 ] && [ -e "$LAUNCHER/Contents/Info.plist" ] &&
  /usr/libexec/PlistBuddy -c "Print :ClaudeProfilesDefault" "$LAUNCHER/Contents/Info.plist" >/dev/null 2>&1; then
  die "$LAUNCHER opens the default instance. Run this again without --purge to remove only the launcher."
fi

if [ -e "$LAUNCHER" ]; then
  run rm -rf "$LAUNCHER"
else
  note "note: no launcher at $LAUNCHER"
fi

[ "$PURGE" -eq 1 ] || { note "Done. Data directories are kept. Use --purge to remove them."; exit 0; }

note ""
note "--purge removes these items. This cannot be undone:"
note "  $CONFIG_DIR"
note "  $DATA_DIR"
note "  Keychain item for the CLI sign-in of $CONFIG_DIR"
note "If you also use $CONFIG_DIR with the CLI, its sessions and settings go too."

if [ "$DRY_RUN" -eq 0 ]; then
  printf 'Type the profile name (%s) to confirm: ' "$SLUG"
  read -r answer
  [ "$answer" = "$SLUG" ] || die "confirmation did not match. Nothing else was removed."
fi

[ -e "$CONFIG_DIR" ] && run rm -rf "$CONFIG_DIR"
[ -e "$DATA_DIR" ] && run rm -rf "$DATA_DIR"

# Claude Code stores the CLI sign-in for a custom config dir in a Keychain item
# named "Claude Code-credentials-<first 8 hex chars of sha256(config dir)>".
# This is observed behavior, not a documented interface.
SUFFIX="$(printf '%s' "$CONFIG_DIR" | shasum -a 256 | cut -c1-8)"
SERVICE="Claude Code-credentials-$SUFFIX"
if security find-generic-password -s "$SERVICE" >/dev/null 2>&1; then
  run security delete-generic-password -s "$SERVICE"
else
  note "note: no Keychain item named \"$SERVICE\""
fi

note "Done."
