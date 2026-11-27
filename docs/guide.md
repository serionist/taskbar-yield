# Guide: a game in the middle of a wide monitor

This walks through one whole set-up: a 16:9 game in the middle of a 32:9 monitor, with other windows in view on both
sides. The numbers are for a 7680×2160 monitor, where the middle is 3840×2160. On a 5120×1440 monitor the middle is
2560×1440.

## 1. Make room beside the game

Any window manager will do, and none is needed. With [PowerToys FancyZones][fz]:

1. Open the layout editor with Win+Shift+`.
2. Create a custom **Grid** layout with three columns, 25%, 50% and 25% wide.
3. Turn **Show space around zones** off, so that the middle zone is exactly half the monitor.
4. Hold Shift while you drag a window to drop it into a zone.

The two side zones end at the top of the taskbar. The game in the middle will go over it.

[fz]: https://learn.microsoft.com/windows/powertoys/fancyzones

## 2. Set the game to borderless, at the middle's size

In the game's video settings:

- **Window mode:** borderless, which some games call windowed full-screen.
- **Resolution:** the size of the middle, such as 3840×2160.

Many games then open a borderless window of that size in the centre of the monitor. League of Legends does: with
*Window Mode: Borderless* and *Resolution: 3840x2160* its window sits at 1920,0 on a 7680×2160 monitor.

Two other outcomes are common:

- **The game fills the whole monitor,** whatever resolution you pick. taskbar-yield has nothing to do then, because
  Windows already puts the taskbar behind a window that covers the monitor. To keep such a game in the middle you
  need its windowed mode and a tool that removes the frame and places the window.
- **The game opens a window with a title bar.** taskbar-yield leaves it alone unless you install with
  `-IncludeCaptioned`.

Without taskbar-yield, the taskbar is now drawn over the bottom of the game.

## 3. Install taskbar-yield

```powershell
Invoke-WebRequest https://github.com/serionist/taskbar-yield/releases/latest/download/taskbar-yield.ps1 -OutFile taskbar-yield.ps1
powershell -ExecutionPolicy Bypass -File .\taskbar-yield.ps1 install
```

## 4. Check it

Click the game. The taskbar disappears, and the game reaches the bottom edge. Click a window beside it, or press the
Windows key, and the taskbar is back.

`status` shows what the tool did:

```powershell
& "$env:LOCALAPPDATA\taskbar-yield\taskbar-yield.ps1" status
```

```text
taskbar-yield 0.1.1
Running:            yes
Starts at sign-in:  yes
Last log lines (C:\Users\you\AppData\Local\taskbar-yield\taskbar-yield.log):
  2026-11-27 21:32:59  started
  2026-11-27 21:32:59  marked "League of Legends (TM) Client" [RiotWindowClass] at 1920,0 3840x2160
```

Each `marked` line names the window's title, its class and its rectangle in pixels. A `marked again` line means
that Windows had dropped the mark and the tool made it once more.

## When a window is not picked up

Run the tool in a console, where it prints as it works, and click the window:

```powershell
& "$env:LOCALAPPDATA\taskbar-yield\taskbar-yield.ps1" stop
& "$env:LOCALAPPDATA\taskbar-yield\taskbar-yield.ps1"
```

If no `marked` line appears for the window within a second or two, one of the rules in the README's
[Which windows it marks](../README.md#which-windows-it-marks) does not hold. The usual reasons:

| What you see | Why | What to do |
|---|---|---|
| The window has a title bar | Windows with a title bar are skipped | Use the game's borderless mode, or install with `-IncludeCaptioned` |
| The window stops above the taskbar | It does not cover the taskbar, so there is nothing to yield to | Pick a resolution as tall as the monitor |
| The window covers part of the taskbar's thickness | Only a window that covers the full thickness counts | Pick a resolution as tall as the monitor |
| The taskbar is set to hide automatically | A hidden taskbar is not in the way | Nothing |
| The window is marked, and the taskbar stays | Windows did not act on the mark. The tool makes it again, up to five times in a row | Open an issue with the `marked` and `marked again` lines and your Windows build |

Press Ctrl+C to end the console run, then `start` the installed copy again.

## Leave one program alone

Install again with the process names to skip, without `.exe`:

```powershell
powershell -ExecutionPolicy Bypass -File .\taskbar-yield.ps1 install -Exclude Discord,Spotify
```

Task Manager's **Details** tab lists process names.
