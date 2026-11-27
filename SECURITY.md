# Security

taskbar-yield runs hidden in your Windows session from sign-in to sign-out, with your rights. It watches which
window has focus and writes window titles to a log on your machine. A flaw here runs with your rights, in every
session.

## Report a vulnerability

Report it privately: the repository's **Security** tab > **Report a vulnerability**, or
[this link](https://github.com/serionist/taskbar-yield/security/advisories/new). Only the maintainer sees it. Never
put a vulnerability in an issue, a pull request or a discussion: anyone can read those.

Include what you can: the tool's version, your Windows build, what an attacker can do and what they need first, and
the smallest reproduction. You'll get an answer within a week; the fix is developed in the advisory and the advisory
published with the fixed version, crediting you unless you ask otherwise.

## What counts

- Code of another user's or a lower-privileged process's choosing run by the tool, or by the sign-in entry it adds.
- The tool changing another program's window beyond the full-screen mark, or reading or writing another process.
- What the tool sees or logs reaching anywhere but the log in `%LOCALAPPDATA%\taskbar-yield`.

## Supported versions

The latest release only. Fixes ship as a new version; download it and run `install` again.
