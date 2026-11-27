# Contributing

Thanks for helping. The tool is one file, [`taskbar-yield.ps1`](taskbar-yield.ps1), and it should stay small.

## Before you start

- **Open an issue** for anything beyond a typo, with the bug or feature form, and say there that you want to work
  on it.
- **Keep what the tool touches as it is** unless the maintainer agrees in the issue first: it reads window
  geometry and calls `ITaskbarList2::MarkFullscreenWindow`. It does not move, resize or restyle windows, open other
  processes, inject code or send input. [docs/how-it-works.md](docs/how-it-works.md) has the full list.
- **Report security issues privately**, never in an issue: see [SECURITY.md](SECURITY.md).
- **Your contribution is MIT licensed.** Opening a pull request means you agree to license it under the repository's
  [MIT licence](LICENSE).

## Lint and test

You need Windows, [PSScriptAnalyzer](https://github.com/PowerShell/PSScriptAnalyzer) and
[Pester](https://pester.dev/) 5:

```powershell
Install-Module PSScriptAnalyzer, Pester -Scope CurrentUser
Invoke-ScriptAnalyzer -Path . -Recurse -Settings ./PSScriptAnalyzerSettings.psd1
Invoke-Pester -Path tests
```

- The linter must find nothing.
- The tests cover the rule, `Rules.ShouldYield`, as a pure function, and start and stop the engine once. Stop an
  installed instance first, or that last test is skipped.
- The C# part compiles under Windows PowerShell 5.1, so it is C# 5: no string interpolation, no expression-bodied
  members, no `out var`.
- A change to the rule comes with a test. A bug fix comes with a test that failed before it, where the bug is in the
  rule.

## Try it by hand

No test reaches what the shell does with a marked window. Before you open a pull request that changes the engine,
run the script in a console and check, with a borderless window that is as tall as the monitor and narrower:

1. Focus the window: a `marked` line is printed, and the taskbar goes behind the window.
2. Focus another window: the taskbar is back.
3. Open the Start menu from the marked window: the taskbar is back.
4. Press Ctrl+C: an `unmarked` line and `stopped` are printed. Focus another window, then the first one again:
   the taskbar stays over it.

Say in the pull request which of these you tried, and on which Windows build.

## Pull requests

- One change in one pull request, with a title that is a plain imperative sentence.
- A change users notice adds its line under **Unreleased** in [CHANGELOG.md](CHANGELOG.md).
- Update the README and the docs when what they say changes.
