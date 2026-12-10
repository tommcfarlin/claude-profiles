# claude-profiles

> **Quick start with Claude.** Paste this prompt into Claude Code, or into the Code tab of Claude Desktop, on your Mac:
>
> ```text
> Set up a new Claude Desktop profile on this Mac with
> https://github.com/tommcfarlin/claude-profiles.
> Clone the repository, read AGENTS.md, and follow its setup steps.
> ```
>
> Claude asks you for a profile name, shows a dry run, builds the launcher, and stops for you to sign in.

Run more than one Claude Desktop instance on one Mac. Each instance has its own sign-in, its own Claude Code sessions, and its own configuration. For example, you can keep a personal instance and a work instance open next to each other.

The scripts do not change `/Applications/Claude.app`. They build a small launcher app for each profile. The launcher opens a new Claude Desktop instance with two separate directories:

- `CLAUDE_CONFIG_DIR`: the Claude Code configuration directory. Sessions, configuration files, and plugins go here.
- `--user-data-dir`: the Electron data directory (the folder where the desktop app keeps its sign-in, cookies, and window state).

| Profile | Launcher | Configuration directory | Electron data directory |
|---|---|---|---|
| default | `/Applications/Claude.app` | `~/.claude` | `~/Library/Application Support/Claude` |
| `work` | `~/Applications/Claude Work.app` | `~/.claude-work` | `~/Library/Application Support/Claude-Work` |
| `personal --default` (optional) | `~/Applications/Claude Personal.app` | `~/.claude` | `~/Library/Application Support/Claude` |

## Requirements

- macOS on Apple Silicon or Intel. Tested on macOS 27.2.1 (Apple Silicon) with Claude Desktop 18.35363.2.
- Claude Desktop in `/Applications/Claude.app`.
- The Xcode Command Line Tools, for the tinted launcher icon, Claude Router, and `tests/router-test.sh` (`xcode-select --install`). Without them, the launcher keeps the default AppleScript icon.

## Create a profile

1. Preview the commands:

   ```bash
   ./create-profile.sh work --dry-run
   ```

2. Create the launcher:

   ```bash
   ./create-profile.sh work
   ```

3. Open "Claude Work" from Spotlight or `~/Applications`.
4. Sign in inside the new window. Use the sign-in code, not the sign-in link. The link can return to the wrong instance, because all instances handle the same `claude://` links. To send these links to the right instance, install [Claude Router](#send-claude-links-to-the-right-instance-optional).

The script prints each command before it runs it. If the configuration directory or the Electron data directory exists, the profile uses it as it is. The script does not overwrite an existing launcher unless you add `--force`.

Options:

| Option | Effect |
|---|---|
| `--dry-run` | Print the commands, but do not run them. |
| `--default` | Make a launcher for the default instance. It keeps `~/.claude` and `~/Library/Application Support/Claude`. |
| `--force` | Replace an existing launcher for this profile. |
| `--hue <degrees>` | Hue shift for the launcher icon. The default is 150 (green). |
| `--no-icon` | Keep the default AppleScript applet icon. |
| `--claude-app <path>` | Use a Claude.app at another path. |
| `--launcher-dir <dir>` | Put the launcher in another folder. |

## Open the default instance while a profile runs

If a profile instance runs, the Claude icon in the Dock, Spotlight, or Finder brings that instance to the front. It does not start the default instance, because all instances have the same bundle ID. Make a launcher for the default instance:

```bash
./create-profile.sh personal --default
```

The launcher runs `open -n -a /Applications/Claude.app`. It uses the default directories, so you keep your sign-in and sessions. `remove-profile.sh` removes this launcher, but it refuses `--purge`.

If you use more than one instance, open each one with its launcher. Do not use the standard Claude icon, because it starts the default instance only when no other instance runs.

## Use the same profile from the CLI

Claude Code in Terminal can use the same configuration directory:

```bash
CLAUDE_CONFIG_DIR="$HOME/.claude-work" claude
```

The CLI needs its own sign-in for that configuration directory, separate from the desktop sign-in. After you sign in, `/resume` in the desktop Code tab lists the CLI sessions for that profile.

## Send claude:// links to the right instance (optional)

Connector sign-ins and some other flows end with a `claude://` link, for example `claude://claude.ai/mcp-auth-callback/sdk?...`. macOS gives each `claude://` link to one Claude instance only, and that is usually the default instance. If you started the flow in another profile, the link goes to the wrong window.

Without the router, you have to quit the other instances every time you connect or reconnect a connector in a profile. With the router, you keep all instances open, and each sign-in goes to the instance that started it. This was tested with a connector reconnect in a second profile while the default instance ran.

Claude Router fixes this. It is a small background app that becomes the handler for `claude://` links. When a link arrives, it does one of three things:

- If one Claude instance runs, it sends the link to that instance.
- If two or more instances run, it asks "Open this link in which Claude?" and sends the link to the instance that you choose from a menu. The menu lists every running instance, with no limit on the number. The default instance shows the name of its `--default` launcher, for example "Claude Personal", or "Claude" if it has no launcher.
- If no instance runs, it opens Claude.app with the link.

The dialog shows the path of the link, but not its query, because the query can hold sign-in codes. The router does not change Claude.app.

Install the router. It needs the Xcode Command Line Tools:

```bash
./install-router.sh --dry-run
```

```bash
./install-router.sh
```

The script builds `~/Applications/Claude Router.app`, saves the current `claude://` handler to `~/Library/Application Support/claude-profiles/previous-claude-handler`, and makes the router the handler.

Show the current handler:

```bash
swift router/url-handler.swift get
```

If a Claude Desktop update takes the handler back, run `./install-router.sh` again.

Show the instances that the router finds. This sends nothing:

```bash
"$HOME/Applications/Claude Router.app/Contents/MacOS/ClaudeRouter" --list
```

Test the router without your real instances:

```bash
tests/router-test.sh
```

The test starts fake Claude apps that have their own bundle ID, so the router under test cannot see or send links to a real instance. It does not change the `claude://` handler. It starts six instances, sends a different link to each, and makes sure that only the chosen instance gets each link. To test more instances, set `ROUTER_TEST_PROFILES`, for example `ROUTER_TEST_PROFILES="A B C D E F G H" tests/router-test.sh`.

Remove the router and restore the previous handler:

```bash
./uninstall-router.sh
```

## Known limitations

- The Dock shows the standard Claude icon and the name "Claude" for every instance. The Dock reads the icon and name from the running app, which is always `/Applications/Claude.app`. The launcher closes after it opens Claude, so its tinted icon shows only in Spotlight and Finder. A different Dock icon needs a modified copy of Claude.app. That breaks Anthropic's code signature, which can break Keychain access, auto-update, and notifications. These scripts do not do that.
- All instances have the same bundle ID (`com.anthropic.claudefordesktop`). Quit an instance with Cmd+Q in its own window, or by its process ID. Do not quit by app name, for example `osascript -e 'quit app "Claude"'`, because that can close a different instance.
- The desktop app and the CLI each need a sign-in for each profile.
- The launcher depends on the Electron `--user-data-dir` option and on the `CLAUDE_CONFIG_DIR` environment variable. A Claude Desktop update can change how the app reads them. After an update, make sure that a new session file appears in the profile's `projects` folder and not in `~/.claude/projects`.
- The launcher has an ad hoc signature (a local signature with no developer identity). macOS runs it because you built it on this Mac. If you copy the launcher to another Mac, Gatekeeper can block it. Build it again on that Mac.

## Remove a profile

Remove only the launcher:

```bash
./remove-profile.sh work
```

Remove the launcher, the configuration directory, the Electron data directory, and the CLI Keychain item:

```bash
./remove-profile.sh work --purge
```

If the profile's instance is running, the script stops. Quit the instance with Cmd+Q first. `--purge` asks you to type the profile name before it deletes anything. If you also use the configuration directory with the CLI, `--purge` deletes those sessions and configuration files too.

## How it works

The launcher is an AppleScript applet that `osacompile` builds. It runs one command:

```bash
open -n -a /Applications/Claude.app \
  --env CLAUDE_CONFIG_DIR="$HOME/.claude-work" \
  --args --user-data-dir="$HOME/Library/Application Support/Claude-Work"
```

If another Claude instance is running, `open -n` still starts a new instance. `--env` sets `CLAUDE_CONFIG_DIR` for the new instance and for the Claude Code processes it starts. `--user-data-dir` gives the instance its own Electron data directory, so its sign-in and window state are separate.

For the icon, `lib/tint-icon.swift` reads the Claude icon, shifts its hue, and writes an `.iconset`. The script puts the icon in the launcher, removes the applet's default icon catalog, and signs the launcher again ad hoc.
