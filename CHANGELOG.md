# Changelog

All notable changes to this project are in this file. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [0.1.0] - 2026-12-07

### Added

- `create-profile.sh` builds a launcher app for a named profile. The launcher opens Claude Desktop with its own `CLAUDE_CONFIG_DIR` and Electron `--user-data-dir`.
- `create-profile.sh` options: `--dry-run`, `--force`, `--hue`, `--no-icon`, `--claude-app`, `--launcher-dir`.
- `lib/tint-icon.swift` makes a hue-shifted copy of the Claude icon for the launcher.
- `remove-profile.sh` removes a launcher. With `--purge`, it also removes the profile's directories and the CLI Keychain item, after a typed confirmation.
- README, AGENTS.md, and this changelog.
