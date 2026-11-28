# Roadmap

Planned, not promised. These are the next things we expect to build, in rough order. Each one is scoped and sized to land within about two releases, but plans change: an item can move, change shape or drop off. Nothing here is a date.

## Session state

- **A status file from inside the session.** remote-session will load a small Claude Code mod into each session it starts. The mod writes the session's state (idle, busy, waiting for permission, ended) to a file on the host, so `idle` reads that instead of guessing from the tmux screen. Needs Claude Code 2.1.287 or later; older versions keep today's screen reading, and `REMOTE_SESSION_STATE_SOURCE=screen` switches the file off.
- **Two more idle states: `question` and `stuck`.** Built on the status file. `question` means the session asked you something and is waiting; `stuck` means it has been busy with no progress for a long time. The exit codes stay as they are today, so scripts that check them keep working.

## Plugin development

- **`start --plugin-dir PATH`.** Start a session with a plugin loaded from a folder on the host, for that one session only, without installing it. Repeat the flag for more than one plugin.

## Hosts and accounts

- **Logins on the host.** `preflight` shows, for each agent (Claude Code and Codex first), whether it is installed and logged in on the host, and when the login expires. A `login <host> <provider>` step gives you one command to run from your own machine to sign in, and warns before an expired login makes a start fail. remote-session never reads or copies your credentials.
- **`remote-session usage <host>`.** Show how much of the 5-hour and weekly Claude limits a host's account has used, read from the status file.
