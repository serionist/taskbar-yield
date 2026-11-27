# Changelog

What each release changes for the people who install the tool, in the
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) format.

## Unreleased

## 0.1.1 (2026-11-27)

### Fixed

- A mark that Windows dropped is made again. A game that was started while the tool ran could keep the taskbar over
  it: League of Legends was marked as its window appeared, and Windows no longer acted on that mark once the game
  had loaded. While a marked window has focus, the tool now checks once a second that the taskbar is no longer
  always-on-top, and marks the window again if it is.

## 0.1.0 (2026-11-27)

### Added

- The focused window is marked as full-screen, with the shell's `ITaskbarList2::MarkFullscreenWindow`, when it has
  no title bar, covers the taskbar's full thickness and does not cover the whole monitor. Windows then puts the
  taskbar behind it while it has focus.
- `install`, `uninstall`, `start`, `stop` and `status` commands. `install` copies the script to
  `%LOCALAPPDATA%\taskbar-yield` and starts it hidden at every sign-in, for the current user.
- `-Exclude` keeps the tool away from the windows of named processes; `-IncludeCaptioned` adds windows with a title
  bar.
