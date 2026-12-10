# AGENTS.md

This file tells coding agents how to work in this repository and how to set up a profile for a user.

## What this repository does

It runs more than one Claude Desktop instance on one Mac. Each profile gets a launcher app in `~/Applications`, a Claude Code config dir (`~/.claude-<name>`), and an Electron data dir (`~/Library/Application Support/Claude-<Name>`). Read `README.md` for the details and the known limitations.

## Files

| File | Purpose |
|---|---|
| `create-profile.sh` | Builds the launcher for a profile. |
| `remove-profile.sh` | Removes a launcher. `--purge` also removes the profile's data. |
| `lib/tint-icon.swift` | Writes a hue-shifted `.iconset` from the Claude icon. |
| `install-router.sh` | Builds Claude Router and makes it the `claude://` handler. Optional. |
| `uninstall-router.sh` | Restores the previous `claude://` handler and removes the router. |
| `router/main.swift` | Source of Claude Router. |
| `router/Info.plist` | Bundle information of Claude Router. It claims the `claude` URL scheme. |
| `router/url-handler.swift` | Shows or sets the `claude://` handler. |
| `tests/router-test.sh` | Tests Claude Router with fake Claude instances. It does not touch real instances. |
| `tests/fake-claude.swift` | Source of the fake Claude instance for the router test. |
| `README.md` | User documentation. |
| `CHANGELOG.md` | Release notes. |

## Safety rules

Follow these rules for every task. If a user asks you to "just make it work", the rules still apply.

1. Do not change, copy, or re-sign `/Applications/Claude.app`.
2. Do not write to, move, or delete `~/.claude` or `~/Library/Application Support/Claude`. You can read their timestamps with `stat`.
3. Do not quit or kill a Claude instance by app name. All instances share one bundle ID. To stop a profile's instance, find its process ID with `pgrep -f -- "--user-data-dir=<data dir>"`, then send SIGTERM to that ID only. Ask the user first.
4. Do not sign in for the user. Stop and ask the user to sign in in the new window. Tell them to use the sign-in code, not the link.
5. Before you run a script for real, run it with `--dry-run` and show the output to the user.
6. Ask the user before you run `remove-profile.sh --purge`, and before you delete any directory or Keychain item.
7. Ask the user before you run `install-router.sh` without `--no-default`. It changes the `claude://` handler for every Claude instance.

## The default instance does not open

If the user clicks Claude in the Dock, Spotlight, or Finder and a profile instance comes to the front, the cause is the shared bundle ID. macOS starts a new instance only with `open -n`. Do not quit the running instance.

1. Run `pgrep -fl "^/Applications/Claude.app/Contents/MacOS/Claude"`. A line without `--user-data-dir` is the default instance.
2. Ask the user for a launcher name, for example `personal`.
3. Run `./create-profile.sh <name> --default --dry-run` and show the output to the user.
4. Run `./create-profile.sh <name> --default`.
5. Ask the user to open "Claude <Name>" and to make sure that the right account shows.

The launcher uses `~/.claude` and `~/Library/Application Support/Claude`, so the sign-in and the sessions stay the same.

## Connector sign-ins go to the wrong instance

If a connector sign-in or another `claude://` link opens in the wrong instance, offer Claude Router:

1. Run `./install-router.sh --dry-run` and show the output to the user.
2. After the user agrees, run `./install-router.sh`.
3. Run `swift router/url-handler.swift get`. Make sure that it prints the path of `Claude Router.app`.
   Run `"$HOME/Applications/Claude Router.app/Contents/MacOS/ClaudeRouter" --list`. Make sure that it lists every running instance. It sends nothing.
4. Ask the user to start the connector sign-in again and to choose the right instance in the dialog.

To undo, run `./uninstall-router.sh`.

## Set up a profile for a user

A user can start this with the quick-start prompt in `README.md`.

1. If the repository is not on the Mac yet, clone it with `git clone https://github.com/tommcfarlin/claude-profiles.git`, then `cd` into it. If the user names a folder, clone into that folder.
2. Make sure that `/Applications/Claude.app` exists and that `uname -s` prints `Darwin`. If not, stop and tell the user.
3. Ask for the profile name, for example `work`. Tell the user the paths that the name gives: `~/.claude-<name>`, `~/Library/Application Support/Claude-<Name>`, and `~/Applications/Claude <Name>.app`.
4. Run `./create-profile.sh <name> --dry-run`. Show the output to the user.
5. If the output says that the config dir exists, tell the user. The profile will use that dir as it is, together with any CLI sessions in it. Find other programs that use it with `ps eww -ax | grep -c "[C]LAUDE_CONFIG_DIR=$HOME/.claude-<name> "` (the brackets keep grep from counting itself). If the count is more than zero, tell the user. Ask the user to keep the name or choose another name.
6. Run `./create-profile.sh <name>`.
7. Run `open "$HOME/Applications/Claude <Name>.app"`.
8. Make sure that the new instance runs. Find it with `pgrep -fl -- "--user-data-dir=.*Claude-<Name>"`. Make sure that `ps eww -p <pid>` shows `CLAUDE_CONFIG_DIR=$HOME/.claude-<name>`.
9. Ask the user to sign in in the new window with the sign-in code, not the link. Then ask the user to confirm the account in the account menu.
10. Ask the user to start a Code session and send one message. Make sure that a new `.jsonl` file appears under `~/.claude-<name>/projects/` and not under `~/.claude/projects/`.
11. If the user also uses the default instance, offer a `--default` launcher for it. See "The default instance does not open".

## Change the scripts

- Keep the scripts compatible with the macOS system Bash (version 3.2). Do not use associative arrays, `mapfile`, or `${var,,}`.
- Keep `set -euo pipefail` and the `run` helper. Every command that changes the file system goes through `run`, so that `--dry-run` prints it and does not run it.
- Keep the name rule (letters, digits, `-`, `_`). The AppleScript string depends on it.
- Before you commit, run these commands:

  ```bash
  bash -n create-profile.sh remove-profile.sh
  ```

  ```bash
  shellcheck create-profile.sh remove-profile.sh
  ```

  ```bash
  ./create-profile.sh agentcheck --dry-run --launcher-dir /tmp/agentcheck
  ```

- If you change `router/main.swift`, run `tests/router-test.sh`. Do not test the router by sending links to the user's real instances.
- Test a real run with a throwaway name, for example `ci-test`. Remove it afterward with `./remove-profile.sh ci-test --purge`.
- Add each user-visible change to `CHANGELOG.md` under `[Unreleased]`.
