# Loopndroll Win

Windows version of [`lnikell/loopndroll`](https://github.com/lnikell/loopndroll) built around PowerShell instead of a macOS menu bar app.

It does the same core job:

- enables `codex_hooks` in `%USERPROFILE%\.codex\config.toml`
- merges a managed `Stop` hook into `%USERPROFILE%\.codex\hooks.json`
- stores runtime state in `%APPDATA%\loopndroll-win\state.json`
- keeps the hook installed even when the tray app is not running

## Files

- `loopndroll-win.ps1`: installer, hook handler, status CLI, and tray app
- `install-loopndroll-win.cmd`: one-click installer
- `run-loopndroll-win-tray.cmd`: starts the tray controller and repairs the install first
- `turn-on-loopndroll-win.cmd`: double-click to enable looping
- `turn-off-loopndroll-win.cmd`: double-click to disable looping

## Quick start

1. Run `tools\loopndroll-win\install-loopndroll-win.cmd`.
2. Either run `tools\loopndroll-win\run-loopndroll-win-tray.cmd` or double-click `tools\loopndroll-win\turn-on-loopndroll-win.cmd`.
3. Open a new Codex thread after the first install.

## CLI examples

```powershell
.\tools\loopndroll-win\loopndroll-win.ps1 -Install
.\tools\loopndroll-win\loopndroll-win.ps1 -Enable
.\tools\loopndroll-win\loopndroll-win.ps1 -Mode maxTurns -MaxTurns 5
.\tools\loopndroll-win\loopndroll-win.ps1 -PromptTemplate "Keep going. {{remaining_turns}} turns left."
.\tools\loopndroll-win\loopndroll-win.ps1 -Disable
.\tools\loopndroll-win\loopndroll-win.ps1 -Status
```

## Notes

- Existing Codex threads may need to be reopened after the first hook install.
- The tray app is only a controller. The hook itself works from the shared state file.
- Prompt placeholders supported: `{{session_id}}`, `{{cwd}}`, `{{remaining_turns}}`.
