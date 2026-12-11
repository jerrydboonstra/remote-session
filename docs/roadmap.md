# Roadmap

Planned, not promised. These are the next things we expect to build, in rough order. Each one is scoped and sized to land within about two releases, but plans change: an item can move, change shape or drop off. Nothing here is a date.

## Session state

- **Two more idle states: `question` and `stuck`.** They build on the status file that `idle` already reads. `question` means the session asked you something and is waiting; `stuck` means it has been busy with no progress for a long time. The exit codes stay as they are today, so scripts that check them keep working.

## Hosts and accounts

- **Logins on the host.** `preflight` shows, for each agent (Claude Code and Codex first), whether it is installed and logged in on the host, and when the login expires. A `login <host> <provider>` step gives you one command to run from your own machine to sign in, and warns before an expired login makes a start fail. remote-session never reads or copies your credentials.
- **`remote-session usage <host>`.** Show how much of the 5-hour and weekly Claude limits a host's account has used, read from the status file.

## Codex sessions

`start --cli codex`, `screen`, `list` and `stop` are available. Reading Codex state through `idle`, sending follow-up prompts, resume and Remote Control remain planned. See [Codex start options](../skills/remote-session/sections/start-options.md#codex-starts) for the current limits.
