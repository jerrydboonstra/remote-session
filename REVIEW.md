# Review rules

## What counts as Important

- Text or an Enter reaches the wrong session, goes in twice, or answers a prompt nobody read.
- A message is reported as sent, or a session as idle, when it is not.
- A permission mode is picked for the user, or an approval skips the `--expect` match.
- A caller's text runs as a command on the host.
- A secret or a message's text is left in a log, a state file or a process list.
- `stop` or `clean` loses uncommitted work, or ends a session it was not asked to end.
- A change bypasses the list of repos that must never go to a cloud session, or does anything else hard to undo.

Everything else is a nit.

## At most five nits

Report the five most useful nits at most, then count the rest. Report none on style or naming.

## Skip

Skip what `bash run-tests.sh` already checks, saved screens and samples under `tests/`, and the tool-written `docs/neckbeard-report.md`.

## Always check

- A new or changed ssh call or wait has a time limit and handles a bad answer.
- A new or changed exit code matches `docs/integrating.md`.
- New or changed code on the calling machine works on bash 3.2, on a Mac and on Linux.
- A new command or option has an offline test and appears in the help and `capabilities`.
- Changes keep `.claude-plugin/plugin.json` and `skills/remote-session/SKILL.md` valid.

## Evidence

Every claim about behaviour cites a file and line.
