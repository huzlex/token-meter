# TokenMeter

Wanted a hovering Context window for Claude? Here it is -- resize it, move it around
the desktop and watch it update in real time as you vibe code away.

A small always-on-top Windows widget that shows how much of the context window
your current Claude Code chat is using, laid out like the app's own Context popup.

Author: huzlex

Unofficial. Not affiliated with or endorsed by Anthropic.

## Requirements

- Windows 10 or 11 (uses the built-in Windows PowerShell 5.1 and WPF; nothing to install)
- Claude Code or the Claude desktop app, which writes the session logs TokenMeter reads

## Install

Download and unzip the release, then in PowerShell from the unzipped folder:

```powershell
powershell -ExecutionPolicy Bypass -File .\install.ps1
```

Add `-StartWithWindows` to launch it at sign-in. It installs per-user to
`%LOCALAPPDATA%\Programs\TokenMeter` and adds a Start Menu shortcut. No admin rights needed.

To try it without installing, double-click `TokenMeter.cmd`.

To remove it:

```powershell
powershell -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\Programs\TokenMeter\uninstall.ps1"
```

## Using it

| Action | Result |
|---|---|
| Drag anywhere | Move |
| Drag an edge or corner | Resize; sections drop out or return a row at a time |
| Double-click | Toggle compact (header and bar only) / full |
| Click a colour in the bar | Highlight that category; click again to clear |
| Click the sun / moon | Switch light and dark mode |
| Click "Auto (400K)" | Settings: auto-compact threshold, context window size, which chat to follow, sub-agents |
| Right-click | Fit to content, or exit |

Size, position, theme and settings are remembered in `TokenMeter.state.json` next to the script.

## What the numbers mean

- **Live:** the total context in use, the percentage, Messages, Free space and the bar.
  They come from the `usage` block of the latest assistant message in the newest session
  log under `%USERPROFILE%\.claude\projects`, re-read every 3 seconds.
- **Static:** MCP tools, System tools, System prompt, Skills, MCP server instructions,
  the deferred rows and the item counts. Session logs record only the total, so these
  are fixed values from `TokenMeter.config.json`. Edit that file to match the figures
  your own Context popup shows. Messages is the live total minus these.
- **Display only:** the auto-compact threshold and context window size in the settings
  menu change what TokenMeter draws. They do not change Claude's own settings.

## Privacy

TokenMeter reads token counts from local session logs. It makes no network requests
and stores nothing except its own window state.

## Build the release zip

```powershell
powershell -ExecutionPolicy Bypass -File .\build.ps1 -Version 1.0.0
```

## License

MIT. See [LICENSE](LICENSE).

