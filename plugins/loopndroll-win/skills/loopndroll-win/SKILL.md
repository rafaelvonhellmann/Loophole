---
name: loopndroll-win
description: Install, enable, disable, inspect, and explain the Windows Loopndroll stop-hook workflow that keeps Codex going past a normal stop. Use this when the user wants help setting up or operating Loopndroll Win on a Windows machine.
---

# Loopndroll Win

## Purpose

Use the repo tool at `tools/loopndroll-win/loopndroll-win.ps1` to install and manage Windows stop-hook looping for Codex.

## Workflow

1. If the user wants the feature installed, run:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools\loopndroll-win\loopndroll-win.ps1 -Install
```

2. If the user wants it enabled, run:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools\loopndroll-win\loopndroll-win.ps1 -Enable
```

3. If the user wants a fixed turn budget, run:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools\loopndroll-win\loopndroll-win.ps1 -Mode maxTurns -MaxTurns 3
```

4. If the user wants status, run:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools\loopndroll-win\loopndroll-win.ps1 -Status
```

5. If the user wants it off, run:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools\loopndroll-win\loopndroll-win.ps1 -Disable
```

## Explain simply

- The plugin is just a friendly wrapper.
- The real behavior comes from Codex hooks in `%USERPROFILE%\.codex`.
- Every computer needs its own install.
- A GitHub repo helps you carry the files between machines, not the installed state.
