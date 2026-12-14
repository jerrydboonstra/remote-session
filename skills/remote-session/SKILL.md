---
name: remote-session
description: "Start, message, watch, read and stop an interactive Claude Code session that runs inside tmux on another machine over ssh, and start Claude Code cloud sessions from that machine. Use to run a review session, a measured run or any long job on a second machine while this session keeps working, or when another tool needs a launcher. Triggers: \"start a session on <host>\", \"spawn a remote Claude\", \"run this on the other box in tmux\", \"nudge the remote session\", \"is the remote session done\", \"what's on its screen\", \"stop the remote session\", \"preflight the host\"."
---

# remote-session

Entry: `${CLAUDE_PLUGIN_ROOT}/bin/remote-session`, on PATH while enabled. For Codex starts, screen-based `idle` and command limits, read `sections/start-options.md`.

```
remote-session preflight [--cli claude|codex] [--model M] [--home DIR]
remote-session start <name> <dir> --mode P|--permission-mode P [--model M] [--advisor M] [--allow RULE]... [--settings FILE|JSON] [--agent NAME] [--title T] [--tmux-name N] [--session-name T] [--resume ID] [--remote-control] [--workspace provider-worktree] [<prompt> | -]
  [--plugin-dir PATH]... [--secret SCOPE]... [--cli claude|codex] [--effort E] [--add-dir PATH]... [--network] [--no-tools]
remote-session send <name> <text> | -
remote-session idle <name> [--why]  idle|busy|permission|exited|missing|typed|limit|dialog, exit 0|1|2|3|4|6|7|9
remote-session clear <name> --older-than <seconds>   empty a draft left in the prompt box for that long; never waits (exit 6 while it is newer)
  (clear takes --save <file>)
remote-session rc <name> on|off [--title T]   switch Remote Control on a live session (idle, empty prompt only); <name> is the short name (review-1), not the tmux name (rs-review-1); exit 0 when already so, idle's words and codes otherwise (9 for a dialog), 5 with the reason when the screen doesn't confirm; an open menu is acted on; the rest is in sections/remote-control.md; --title (on only) names the session on claude.ai, default <host>-<name>
remote-session rc <name> state   print on, off or unknown for a live session's Remote Control (exit 0, 1 or 2), read-only; a note after the word says when it came from the open menu or the record; missing (exit 4) when it isn't running
remote-session approve <name> [--expect TEXT]   answer "1. Yes" to a prompt the owner said yes to; prints the dialog it approved
remote-session deny <name>        answer it with Escape (no need to ask the owner); wait for idle before the next send
remote-session screen <name> [--lines N] [--ghost]   --ghost adds a last line `ghost: <text>` when the prompt box holds dim text (a suggested prompt, or the dim placeholder, which looks the same)
remote-session stop <name>
remote-session list
remote-session reload <name> | --all [--socket S]... [--no-default]   /reload-plugins to an idle session with an empty prompt; --all: every Claude Code pane on the host
remote-session cloud <name> <dir> --model M [--clone URL] [--github URL] [--label TEXT] <prompt> | -
remote-session workspace <name> <main>   where start --workspace provider-worktree would put <name>'s worktree; makes nothing
remote-session clean <dir>        remove a worktree start --workspace made; refuses while its session runs, a process is in it, it has uncommitted or untracked files, or HEAD holds commits no remote branch has
remote-session capabilities
remote-session --version | version   the plugin's version, read from its manifest; needs no host
```

`<name>` is the session name alone: the one `start` was given, or its `--tmux-name N`, which later commands use instead. It is never `host:name`; a value like `box:session-a` is refused (exit 5) with `give 'session-a'`.

## Setup

Before the first use on a host, or when `preflight` fails, read `sections/setup.md`: the numbered one-time steps (what the calling machine and the host need, naming the host, onboarding Claude Code on it, the first `--mode auto` start), the three things that surprise people, and the optional settings (`tmux-socket`, `tmux-socket-also`, `never-github`). Start with `--mode auto`; `--mode default` makes each permission prompt wait for you. `bypassPermissions` skips every prompt: use it only when the owner asked.

## How to use it

- **Preflight before any run that costs something:** checks tmux, python3, standard tools and the chosen provider. A failure is the answer; don't work around it. Every Claude `preflight` makes one small paid call, on Haiku unless a model is named. See `sections/setup.md` for the Claude login-expiry warnings and free `preflight --cli codex` check.
- **`<dir>` is relative to the runs folder on the host (`~/runs`, or the folder the host's `runs` file names: Setup step 4), or absolute: inside the runs folder or anywhere below the host account's home folder** (a caller's own worktree, such as `~/proj/<repo>-worktrees/<name>`). `start` accepts folder trust for that one folder before claude starts. The home folder itself is refused, since trust there would cover every folder under it, and so is anything outside home and the runs folder. So is remote-session's own state folder, `~/.local/state/remote-session`, with every folder below or above it, since a session there could rewrite every session's records. Never send Down/Enter to get past a trust prompt: `start` fails on one instead.
- **`--mode` is required,** so nothing picks one silently (a host's shell may wrap `claude` with a
  mode of its own): `auto`, `default`, `manual`, `acceptEdits`, `dontAsk`, `plan` or `bypassPermissions` (the last only
  when the owner asked for it). A session that reviews code uses `auto`. `start` prints the mode line the
  session shows, and **fails if it doesn't match `--mode`** (then stops the session, but only when it found the status line, the first line below the prompt that has a status line's shape and names the mode, and the session has started no turn: a status line it cannot find is a warning and the started line reads `mode not read`; a mismatch on a session that is already working is a warning too, and the started line shows the mode it found, such as `⏸ manual mode on`; either way the session stays up, so a caller that relies on the mode compares the started line with the mode it asked for, or confirms it with `screen`), which is what
  happens when a model or account doesn't offer the mode. Haiku had no auto mode until Claude Code
  2.1.284 (seen 2026-09-29); it has one now, so rehearsals can use `--mode auto` on Haiku.
- **`--allow RULE` grants one permission rule to that session only**, such as `--allow 'Bash(make test)'`, and repeats. It goes in the session's own settings file as `permissions.allow`, so nothing in the checkout or the account changes. A rule is a tool name with an optional `(pattern)` of letters, digits, spaces and `*:._/-`; anything else is a usage error (exit 64). A launcher uses it so a reviewer isn't asked about every command it runs.
- **`--title T` names the session in Remote Control** (it applies with `--remote-control`; one nonempty line; an empty or multi-line one is exit 64). Without it the name is `<host>-<name>`. A launcher passes the phone title, such as `Session A · lead · my-project`.
- **`start` restarts claude once when it shows `✔ Update installed · Restart to apply`** on its first screen, before the prompt is sent, so the session runs the installed version: `/exit`, up to 10 s for claude to end (the tmux session is killed and made again only if it hasn't), then the same command line. It prints `restarted <name>: Claude Code had installed an update` before `started`, and a second notice is a warning (`still shows the update notice after one restart`), not a third launch. `tests/integration-start-restart-on-update.sh` checks it.
- **`--resume ID` starts the session on an earlier conversation** (`claude --resume ID`), with everything a fresh start sets up: the plain editor, prompt suggestions off, the send-confirm hooks, `DISABLE_AUTOUPDATER`, `--allow` rules and the mode check. It needs no prompt; a prompt after it is sent once the session is idle, as on any start. An id that is not a uuid is exit 64, before any ssh. Claude looks for the conversation under `<dir>`, so give the directory it ran in. `capabilities` lists `resume` for a caller that must know the flag exists.
- **Claude default model.** `start` and `preflight` take `--model`, else `$REMOTE_SESSION_MODEL`. With neither, `start` passes no `--model` to claude, so the session runs on the default a session started by hand on that host would get; the script never picks a model for `start`, Haiku included. `preflight` differs: with neither, it picks Haiku (`model haiku answers`), so name the model you'll start with to check that one.
- **Less common start options are in `sections/start-options.md`; read it before using `--settings`, `--agent`, `--advisor`, `--tmux-name`, `--session-name` or `--workspace provider-worktree` (and `clean`), or `$REMOTE_SESSION_START_WAIT` (default 180 s).** `--settings FILE|JSON` passes the caller's settings to the session, `--agent NAME` runs it as an agent, `--advisor M` gives it an advisor model, and `--workspace` gives it a worktree of a base clone.
- **`rc`'s menu, record and "was off" cases are in `sections/remote-control.md`; read it before using `rc off` on a session whose banner may have scrolled away.**
- **`reload`, `clear` and `screen`'s dim-text handling are in `sections/session-details.md`; read it before using `reload`, `reload --all` or `clear`, or when `screen` or `idle` shows a draft or ghost text.** `reload` sends `/reload-plugins` only to an idle session with an empty prompt; `clear <name> --older-than <seconds>` empties a stale draft and never waits; `screen` leaves out dim text in the prompt box (`--ghost` shows it).
- **Codex state:** with `codex-idle`, `idle` reads the screen without keys or file writes. `dialog` means read it: a menu or unknown screen, possibly busy. See `sections/start-options.md` for details.
- **A status mod is read first** (Claude Code 2.1.287+; `sections/session-details.md`); `idle --why` names the source; below is its fallback.
- **State comes from hooks, not the screen.** `start` passes the session a settings file (its own,
  by `--settings`; nothing global changes) whose hooks append each event to
  `~/.local/state/remote-session/<name>.events`. The same file sets `editorMode: normal`, so the
  session has the plain editor even when the account uses vim keys. `idle` reads the last one: a prompt or tool event is
  `busy`, a permission notification is `permission`, `Stop` is `idle`; `exited` means no claude process is left
  under the pane's shell (checked in the process table, not read from the screen), and tmux says `missing`. The spinner is never parsed.
- **`typed` (exit 6) is an idle session whose prompt box holds a draft.** `idle` says `typed` in place of `idle` when the box holds text this launcher did not send (the owner's half-written message; dim suggestions don't count, and neither does Claude's "Press up to edit queued messages" hint, nor an earlier send's own text left by a lost Enter, which the next send clears). A caller treats it as not idle and tries again later, since `send` refuses it. A busy session with a draft still says `busy`. `tests/integration-send-draft.sh` and `tests/live.sh` check it.
- **`limit` (exit 7) is a session stopped at its usage limit.** A turn cut off by a limit fires no
  hook and draws no done line, so this one is read from the screen: the last line above the prompt
  box is one of claude's stop notices (`Usage limit reached · limit resets 5pm`, `5-hour limit
  reached · resets 3pm`, `You've hit your limit`), with no permission dialog up and no `esc to
  interrupt`. The notices claude shows while it keeps working (`You've used 90% of your weekly
  limit`, `Now using usage credits`, `… continuing on Opus`) don't count. It
  wins over the last event, a `Stop` included. Don't wait on it: it stays `limit` until the reset,
  so tell the owner. `tests/integration-idle-limit.sh` checks it on crafted screens.
- **Messages go in as one bracketed paste,** so a multi-line message is one message. `send`
  returns once the prompt event fires, so an `idle` straight after is truthful. Sent while the
  session is busy, it prints `queued (it was busy)`: Claude takes it when the turn ends.
  If the Enter is lost, `send` exits 5 with `the Enter was lost` and the text stays in the box. The next `send` clears that text
  (`cleared the text an earlier send left in the box`) and goes on. It clears only text it pasted itself; an owner's draft stays.
  This holds for a busy session too: `send` checks after a second whether the Enter landed. While the stranded text sits in a busy session's box,
  a further `send` is refused while the box still begins with that text, even if the owner has typed more after it (exit 5, `an earlier send's text is still in its prompt box`); wait for idle, then send again.
- **A leading `!` is refused** (64): Claude Code runs it as a shell command. So is a control character but newline, tab or CR.
- **Slash commands** (`/clear`, `/help`) run locally and fire no prompt event, so `send` returns
  after a second with `sent (a slash command …)`; read the result with `screen`. `send` refuses
  while a dialog such as `/help` is open (exit 9, not 5), and `stop` closes it before exiting. `idle` says `dialog` (exit 9) after a turn ends when the pane footer says `Esc to cancel` or `Esc to close`, or the `/remote-control` menu says `Esc to continue` with `Disconnect this session` visible. Claude Code 2.1.346 uses lowercase `esc`; both cases count. Quoted transcript text does not count. An AskUserQuestion prompt during a turn still reads `busy` (no done line is drawn), and `send` into it exits 9.
  A border line under either footer, one that carries the session's title included, is skipped when finding that last pane line, so the footer above it still counts.
- **A text that is itself a prefix of a slash command is completed by Claude Code's menu.** `send` pastes the text and presses Enter, and for a bare `/hel` the menu picks `/help` on that Enter, so the command opens and the text does not arrive as typed. Text such as `/notes.txt is a file` and `@atfi` arrives as typed; only a whole message that is a prefix of a command is completed. `send` cannot tell `/hel` as text from `/hel` as a command, so it is unchanged. To send the text, put a word before it (`the string /hel`); to run a command, send its full name (`/help`).
- **`send` refuses (exit 5) when the prompt box already holds text,** since a paste would join the owner's draft and the Enter would send both. The message says a draft is there and how long it is, not what it says: read it with `screen`, or ask the owner to clear it. Claude's own "Press up to edit queued messages" hint, which fills the box while a message is queued, is not a draft, so a busy session takes more queued messages. `tests/integration-send-draft.sh` checks both.
- **`send` refuses when the session is at a permission prompt,** because a paste and Enter there
  would answer the dialog. Read it with `screen`, then `approve` or `deny`. **Approve only what
  the owner said yes to in this conversation: that prompt, or that exact action.** For any other
  prompt, show the owner what the session wants to run and wait for the answer. You may deny
  without asking the owner. `deny` presses Escape and returns once the dialog closes; the session
  may keep working after that, so wait for idle before you send. `approve` presses Enter only when the highlight is on "1. Yes",
  prints the dialog it answered, and returns once the dialog closes (a slow tool keeps the session
  busy after that). Pass `--expect <text>` (the command you read) so a dialog that changed after you
  looked is refused, not approved.
  `--expect` takes the whole command (for a file dialog, its path): a dialog that only contains
  your text is refused too.
- **To wait for a session,** poll `idle` no faster than every 30 to 60 seconds; `permission` means
  it's waiting on someone, and `limit` that it's waiting on its usage limit to reset.
- **Interrupts fire no hook** (Esc, Ctrl-C, a prompt denied by hand or by `deny`, which logs a
  `Denied` event). When the last event is a busy or `Denied` one at least 5 seconds old, or a permission one whose dialog has gone, `idle` checks the line above the prompt box on
  two reads a second apart: a finished-turn line (`… · done 10:15 PM`) whose clock time isn't
  before that event, or `⎿ Interrupted`, means the turn ended, and it logs an `Interrupted`
  event. `esc to interrupt` in the status line vetoes it. The spinner's word is never read.
  `tests/unit-turn-ended.sh` checks this on crafted screens, with no session.
- **`stop`** cancels a dialog or interrupts a turn, and interrupts again, up to three times in all, when a
  message queued during the turn starts a new one. It clears the prompt box, sends `/exit`, answers
  Claude's "Background work is running" question with "Exit and stop tasks", waits up to 30 seconds,
  and kills the tmux session. It says whether claude exited or had to be killed; after a kill,
  `<name>.last-screen`, beside the session's events file, holds the last screen. The work dir stays.

## For a launcher (a tool or script that starts sessions)

This plugin is remote-session's one home; a caller carries no copy of its own. A caller finds
it as a launcher on PATH (`remote-session`: the plugin's `bin/` is on PATH while it is enabled) and
passes `--title` to `start`. It can also name the script by absolute
path. The interface is the command lines above, and the exit codes
are the contract: `idle` exits 0 idle, 1 busy, 2 permission, 3 exited, 4 missing, 6 typed, 7 limit, 9 dialog (`send` and `rc` exit 9 too, for a dialog or the Remote Control menu they will not type into); **every
other failure, refusal or failed preflight check exits 5** (ssh failing included, and any `idle`
output that isn't exactly one state word), so a failure never reads as idle (an `until remote-session idle x` loop still repeats on a
failure, so bound it); usage errors 64. Name the launcher only in `.git/config` or an environment
variable, never in a committed file.

**A failed `start` ends stderr with one last line, `remote-session: start-left: none`, `running` or `unknown`** (every exit but 0 and 64): none if no session it made is running, running if it couldn't stop the one it made, unknown if ssh failed first. With a prompt, exit 0 means it went in; `sections/start-options.md` has the rest.

## Remote Control is off by default

**`start` passes `--remote-control` only when you pass `--remote-control`** (since 0.4.6; before it was the other way round, and every probe and test session sent the owner a "ready" notice). `--no-remote-control` is still accepted and does nothing. With it on, the session is named `--title`, else `<host>-<session>`, so it is findable on claude.ai, and `start` prints the banner's remote-control line: watch for `/rc connecting…` becoming `/remote-control is active · … https://claude.ai/code/session_…`, which is the link to hand the user. `screen` still works, and is the fallback when Remote Control has not connected.

When to turn it on and the login it needs: `sections/remote-control.md`.

## Cloud sessions (claude.ai/code)

Before starting or messaging a cloud session (`remote-session cloud`), read `sections/cloud.md`: what the folder needs, why a private repo cannot be cloned by the host, `--clone`, `--github`, `--model`, `--label`, and how a cloud session reports back. The never-github list and a cloud name's refusals are there too.

## Checks

**Anyone writing tests or reviewing code: never point the script or a test at a host's real tmux server.** Before writing or running tests, or reviewing a change to the script, read `sections/checks.md`: which tests run live and which offline, the tiers, and the shared test setup.
