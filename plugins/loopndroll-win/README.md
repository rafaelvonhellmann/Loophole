# Loopndroll Win Plugin

Repo-local Codex plugin wrapper for the Windows Loopndroll tool in 	ools/loopndroll-win.

## What this plugin does

- gives Codex a discoverable local plugin entry
- provides a skill with the exact install/use workflow
- keeps the working PowerShell implementation in the repo so GitHub can store it

## What this plugin does not do

- it does not magically sync hook state between computers
- it does not replace the need for %USERPROFILE%\.codex\hooks.json
- it still installs per machine

## Files

- .codex-plugin/plugin.json: plugin manifest
- skills/loopndroll-win/SKILL.md: plugin skill instructions
- scripts/*.cmd: simple launchers that call the real PowerShell tool

## Install on a Windows machine

1. Clone or download this repo.
2. Run plugins\loopndroll-win\scripts\install.cmd.
3. Double-click plugins\loopndroll-win\scripts\turn-on.cmd.
4. Open a new Codex thread.

## Multi-computer reality

This plugin makes distribution cleaner, but each computer still needs:

1. the repo or plugin files present locally
2. one install run on that machine
3. its own local .codex hook setup
