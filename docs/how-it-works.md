# How it works

## What Windows does by itself

The taskbar is an always-on-top window. Windows takes it out of the way for one kind of window only: one that covers
the whole monitor. While such a window has focus, the shell drops the taskbar to the bottom of the window order,
below every other window, and puts it back on top when a window that is not full-screen gets focus.

A borderless window that is as tall as the monitor but narrower does not cover the monitor, so the shell leaves the
taskbar on top, over the window's bottom edge.

## What taskbar-yield adds

An application can tell the shell that its window is full-screen, whatever its size, with
[`ITaskbarList2::MarkFullscreenWindow`][mark]. The shell then treats the window as it treats one that covers the
monitor. taskbar-yield makes that call for windows that do not make it themselves.

1. It hooks the system's foreground-change event (`SetWinEventHook` with `EVENT_SYSTEM_FOREGROUND`, out of context:
   nothing is loaded into another process).
2. When a window gets focus, and once a second while it has it, the tool decides whether the window qualifies. The
   rule is in `Rules.ShouldYield`, and the checks around it in `Engine.Qualifies`.
3. A window that qualifies is marked with `MarkFullscreenWindow(hwnd, TRUE)`.
4. While a marked window has focus, the taskbar it covers should no longer be always-on-top. The tool checks that
   once a second, and makes the mark again if the taskbar still is, up to five times in a row.
5. A marked window that stops qualifying is unmarked with `MarkFullscreenWindow(hwnd, FALSE)`. So is every marked
   window when the tool stops.

Everything after the mark is the shell's own behaviour: the taskbar going behind the window, coming back for another
window, and coming back for the Start menu.

[mark]: https://learn.microsoft.com/windows/win32/api/shobjidl_core/nf-shobjidl_core-itaskbarlist2-markfullscreenwindow

## The rule

A window qualifies when:

- it is visible, not minimised, not cloaked, not a child, not owned, and not a tool window;
- its class is not one of the shell's own (the taskbar, the desktop, the Start menu, the task switcher);
- it has no title bar (`WS_CAPTION`), unless `-IncludeCaptioned` is set;
- it does not cover its whole monitor;
- it covers the full thickness of a taskbar on its monitor, over at least 100 pixels of the taskbar's length;
- its process is not in the `-Exclude` list.

The window's rectangle is its visible frame (`DWMWA_EXTENDED_FRAME_BOUNDS`), without the invisible resize border. A
maximised or snapped window therefore ends exactly at the work area and never qualifies. A taskbar less than 8 pixels
thick on screen is taken as auto-hidden and ignored.

## Why not move the taskbar or the window

Two other designs came first and were dropped:

- **Make the focused window always-on-top.** It would cover the taskbar, and with it every overlay that is an
  always-on-top window of its own. It changes the game's window, and has to be undone on every focus change. This
  one was not built.
- **Put the taskbar below the focused window** with `SetWindowPos`. The shell manages the taskbar's place in the
  window order itself. In a trial, while a full-screen window had focus, the shell ignored three different requests
  to put the taskbar back on top.

Marking the window leaves both windows alone and lets the shell do what it already does for full-screen windows.

## Why the mark is repeated

The shell can drop a mark. League of Legends was marked as its window appeared, at 3840x2160 in the middle of the
monitor, while the game was still starting. Half a minute later the game had focus, and the taskbar was over it
again; the same call made once more put the taskbar behind it within 200 ms. What the shell does to lose the mark
was not found out. The tool therefore does not trust a mark it has made: it reads the taskbar's always-on-top style
while the marked window has focus, and repeats the call when the style is still set.

On the next start of the game the first mark was again without effect. The repeat came a second later, and the
taskbar was behind the game two seconds after the game got focus. A mark removed from outside while the game had
focus was back in under a second.

## What the tool touches

| | |
|---|---|
| Reads | The focused window's rectangle, style, extended style, class, owner and cloaked state; the taskbars' rectangles and extended style; the monitor's rectangle. With `-Exclude`, the process name behind the focused window. |
| Calls on another window | `ITaskbarList2::MarkFullscreenWindow`, with the window's handle. |
| Writes | Its log, `%LOCALAPPDATA%\taskbar-yield\taskbar-yield.log`: one line for each window it marks or unmarks, with the window's title. The log starts again when it passes 512 KB. |
| Never | Moves, resizes or restyles a window; opens, reads or writes another process; injects code; sends input; uses the network. |

On Windows 11 build 26300, a test window's property list was the same before the call, while marked and after
unmarking, so the shell keeps the mark on its own side.

## One instance, stopped cleanly

A running instance holds a named mutex, `Local\taskbar-yield.instance`, so a second one refuses to start. `stop`
signals a named event, `Local\taskbar-yield.stop`; the running instance then unmarks its windows and exits. Both
names are per sign-in session.

The hidden instance is started as `conhost.exe --headless powershell.exe ... run`, which gives PowerShell a console
that is never shown.
