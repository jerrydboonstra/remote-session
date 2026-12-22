# Remote Control: `rc`, the open menu and the record of the last switch

Read this before using `rc <name> on|off|state`, or when it answers `dialog`, `unknown` or "was off".

`rc` takes the short name `start` was given (`review-1`), not the tmux name (`rs-review-1`; that answers `missing`).

**Where the state comes from.** In this order: an open Remote Control menu (it proves Remote Control is on), then the newest state line on the screen (the banner's ` · /rc` ending, `/remote-control is active`, `Remote Control disconnected.`), then the record. A banner scrolls away in a long session, so the screen often says nothing.

**The record** is `~/.local/state/remote-session/<name>.rc`: `start --remote-control` writes `on`, every `rc on` or `rc off` that succeeds writes its result, and `stop` and a plain `start` remove it. `rc state` prints it, with the note `(last set by remote-session)`, only when no menu is open and no screen line tells; a menu prints `(menu open)`. The exit codes stay 0 on, 1 off, 2 unknown.

**An open menu is acted on, not refused.** `rc off` moves the pointer to `Disconnect this session` and presses Enter, and succeeds only on the disconnected line; `rc on` presses Escape and says it is already on. Any other open dialog still answers `dialog` (exit 9).

**What `rc on` types.** With `--title T` it types `/rename T`, looks at the session again, then types `/remote-control` with nothing after it: since Claude Code 2.1.347, text after `/remote-control` is sent to the session as a prompt. Without `--title` it types only `/remote-control`, and the session keeps its name. If after `/rename` the session isn't idle with an empty prompt and no dialog within 3 seconds, nothing more is typed: the line says the name is set and Remote Control was not switched on (exit 5). A failure after `/remote-control` was typed says what the screen reads: on, off, unknown or still connecting. A title given while Remote Control is already on is not applied.

**`rc off` with no screen line asks the session, and never trusts the record.** A record can be wrong, and `/remote-control` on a session that is off switches it on, so `rc off` sends `/remote-control` and reads what comes back: the menu opens (it was on: Disconnect, the line says "was on"), or `/remote-control is active` shows (it was off and is on now: it sends `/remote-control` again and disconnects, the line says "was off: switched on for a moment and back off"). It always ends off. `rc on` still trusts a record of on and says "already on" without sending anything.

**A switch made by hand is not in the record.** After one, once its screen line has scrolled away, the record can be wrong. `rc off` is not fooled, since it never trusts the record. `rc on`, or any state line on the screen, puts the record right.

## When to turn it on

Turn it on for a session the owner will talk to from claude.ai or the phone. A session another session drives, a measured run and every probe or test session leave it off.

It needs a full `claude auth login` on the host. Under token auth (`CLAUDE_CODE_OAUTH_TOKEN`) the banner says `/rc failed` and `/usage` shows no limit bars. `/usage` needs more than 5 seconds to render before a `screen` catches it.
