---
name: remote-session
description: "Start, message, watch, read and stop an interactive Claude Code session that runs inside tmux on another machine over ssh, and start Claude Code cloud sessions from that machine. Use to run a review session, a measured run or any long job on a second machine while this session keeps working, or when another tool needs a launcher. Triggers: \"start a session on <host>\", \"spawn a remote Claude\", \"run this on the other box in tmux\", \"nudge the remote session\", \"is the remote session done\", \"what's on its screen\", \"stop the remote session\", \"preflight the host\"."
---

# remote-session

One entry script does the work, with its parts in `lib/` beside `bin/`: `${CLAUDE_PLUGIN_ROOT}/bin/remote-session` (on PATH while this plugin
is enabled). Each command is at most one ssh call to the configured host (see Setup). Sessions
are tmux sessions named `rs-<name>`, each running `claude` in a login shell, launched with `DISABLE_AUTOUPDATER=1`. (A login shell is no longer what supplies auth: every shell gets that from `~/.claude/.credentials.json`.)

```
remote-session preflight [--cli claude|codex] [--model M] [--home DIR]
remote-session start <name> <dir> --mode P|--permission-mode P [--model M] [--advisor M] [--allow RULE]... [--settings FILE|JSON] [--agent NAME] [--title T] [--tmux-name N] [--session-name T] [--resume ID] [--remote-control] [--workspace provider-worktree] [<prompt> | -]
remote-session send <name> <text> | -
remote-session idle <name> [--why]  idle|busy|permission|exited|missing|typed|limit|dialog|question, exit 0|1|2|3|4|6|7|9
remote-session clear <name> --older-than <seconds>   empty a draft left in the prompt box for that long; never waits (exit 6 while it is newer)
remote-session rc <name> on|off [--title T]   switch Remote Control on a live session (idle, empty prompt only); <name> is the short name (review-1), not the tmux name (rs-review-1); exit 0 when already so, idle's words and codes otherwise (9 for a dialog), 5 with the reason when the screen doesn't confirm; an open menu is acted on; the rest is in sections/remote-control.md; --title (on only) types /rename first; with none the name stays
remote-session rc <name> state   print on, off or unknown for a live session's Remote Control (exit 0, 1 or 2), read-only; a note after the word says when it came from the open menu or the record; missing (exit 4) when it isn't running
remote-session approve <name> [--expect TEXT]   answer "1. Yes" to a prompt the owner said yes to; prints the dialog it approved
remote-session deny <name>        answer it with Escape (no need to ask the owner); wait for idle before the next send
remote-session screen <name> [--lines N] [--ghost]   --ghost adds a last line `ghost: <text>` when the prompt box holds dim text (a suggested prompt, or the dim placeholder, which looks the same)
remote-session stop <name>
remote-session list
remote-session reload <name> | --all [--socket S]... [--no-default]   /reload-plugins to an idle session with an empty prompt; --all: every Claude Code pane on the host
remote-session cloud <name> <dir> --model M [--clone URL] [--github URL] [--label TEXT] <prompt> | -
remote-session workspace <name> <main>   where start --workspace provider-worktree would put <name>'s worktree; makes nothing
remote-session clean <dir>        remove a worktree start --workspace made; refuses while its session runs, a process is in it, it has uncommitted or untracked files, or HEAD or its reflog holds commits no remote branch has
remote-session capabilities
remote-session --version | version   the plugin's version, read from its manifest; needs no host
```

`<name>` is the session name alone: the one `start` was given, or its `--tmux-name N`, which later commands use instead. It is never `host:name`; a value like `box:session-a` is refused (exit 5) with `give 'session-a'`.

## Setup

Do these once, in order. Steps 1 to 4 are needed; steps 5 and 6 are optional.

1. **Know where it runs.** It works in Claude Code only: the plugin's top-level `bin/` keeps it out of claude.ai Chat and Cowork, which refuse a plugin that has one. Tested on Claude Code 2.1.346 (the newest screens the tests hold); the samples in `docs/first-run.md` come from 2.1.327.
2. **The calling machine** (the one that runs `remote-session`): bash 3.2 or newer (a Mac's stock bash works) and ssh, and python3 for `--settings`. With the host `local` it also needs tmux.
3. **The host** (the machine the sessions run on): Linux with GNU coreutils, over ssh or as `local`; a Mac only as `local` (the machine you are on), not as an ssh host. It needs tmux, python3 and `claude` on a login shell's PATH, logged in with `claude auth login` (a claude.ai login; token auth works but has no Remote Control). `remote-session preflight` names whatever is missing. Name the host in one of two ways:
   - **An ssh destination** this machine reaches without a password prompt (`ssh -o BatchMode=yes <host> true` works). Put it in `~/.config/remote-session/host` (`$XDG_CONFIG_HOME/remote-session/host` when that is set), or set `REMOTE_SESSION_HOST`, which wins. With neither, every command that needs a host exits 64 and says so; `capabilities` and `--version` need none.
   - **Or `local`:** sessions run on this machine, with no ssh: the same commands, exit codes and state files. It works on Linux and on a Mac with tmux and python3. The runs folder, whose trust is pre-accepted, is `$REMOTE_SESSION_RUNS`, else the folder the host's `runs` file names, else `~/runs` (step 4); the variable is read in local mode only, since over ssh it never reaches the host.
4. **Onboard Claude Code on the host, once, in the runs folder.** It is `~/runs`, unless the host's `runs` file (`~/.config/remote-session/runs`, or under `$XDG_CONFIG_HOME` where that is set: one path, absolute or starting `~/`) names another; in local mode `$REMOTE_SESSION_RUNS` wins over the file. A folder the file names must exist, belong to the account and not be writable by group or others (`chmod go-w`), and may not be `/`, the home folder, or a folder that is, holds or sits in `~/.claude`, `~/.ssh`, remote-session's config folder or its state folder. `preflight --home` for another account keeps `<home>/runs`. As the host's account, run `mkdir -p ~/runs && cd ~/runs && claude` (with your folder in place of `~/runs` if the file names one), finish the first-run screens, answer Yes to trusting the folder, and type `/exit`. Without this, a session stops at the onboarding or trust screen.
5. **Run `remote-session preflight --model M` for Claude, or `remote-session preflight --cli codex`.** Both check tmux, python3 and the standard tools they call with no fallback (`awk sed grep tr cut head tail wc date seq sleep paste cat mkdir chmod mv rm env ps dirname basename`).
   - **Claude:** checks `claude` on the login PATH and its version (fails below 2.1.296), login, onboarding, folder trust and that the model answers. Every Claude `preflight` makes one small paid call, on Haiku unless `--model` or `$REMOTE_SESSION_MODEL` names another. It also works as `local` on a Mac, including one with no `timeout` command.
   - **Login expiry:** a known Claude end date is shown in UTC. Seven days or less, or a past date, warns with `claude auth login` and keeps the exit code.
   - **Codex:** checks its version and login with no model call. It prints no account details or end date. It refuses `--model`, ignores a configured model, and skips Claude onboarding and folder trust. `--home DIR` sets HOME and clears inherited CODEX_HOME for the probes.
6. **Start with `--mode auto`** (the session works without stopping at each permission prompt). Pick `--mode default` (Claude Code's normal mode: it asks before it uses a tool) when you want each prompt to wait for you. `bypassPermissions` skips every permission prompt, so use it only when the owner asked for it.

Three things that surprise people:

- **`start` writes the host's `~/.claude.json`** to accept folder trust for the start folder; a concurrent write to that file by another process can be lost.
- **With a host configured, a command about an existing session tries a same-named local session first.** When only the file names the host and it isn't `local`, `send`, `approve`, `deny`, `idle`, `screen`, `stop` and `reload <name>` first look for that name on this machine (when it has tmux): a session remote-session started there that is up, whose pane's start command carries remote-session's scrub (the `unset $(env | awk` step, in `bin/remote-session`), so an owner's own same-named session never counts. Found, it acts on it here and says so on stderr; `REMOTE_SESSION_HOST` skips the look, and a start always goes to the host. A session in a pane of its own tmux server relies on this, since the pane drops `REMOTE_SESSION_HOST`.
- **`reload --all` types `/reload-plugins` into every Claude Code pane on the host** that is idle with an empty prompt, not only the ones remote-session started.

Optional settings, both in `~/.config/remote-session/` (or `$XDG_CONFIG_HOME/remote-session/`):

- **A tmux socket:** `REMOTE_SESSION_TMUX_SOCKET`, else `tmux-socket` in that same folder, names the tmux server (`tmux -L <name>`) the host's sessions run on, over ssh as well as locally. Unset, they run on tmux's default server. Use it to keep sessions apart from the server people log in to by hand; look in with `tmux -L <name> attach -r -t rs-<name>`. The value is a name, not a path (64 otherwise). A session started before the socket was set stays on the default server: `idle`, `screen`, `send`, `approve`, `deny` and `stop` still find it there, and `list` marks it `(default socket)`, but only when remote-session started it (its events file exists and its pane was started the way remote-session starts panes, which every version since 0.4.0 does); a same-named session someone made by hand is left alone, even when an old events file has its name. `start` refuses a name that's still running there.
- **`never-github`:** one text per line; a `#` starts a comment, on a line of its own or after the text, and spaces around the text are ignored. `cloud` refuses a clone URL, origin or `--github` URL that contains any of them, for repos that must never reach GitHub. A line that is a repo's full root commit sha (`git rev-list --max-parents=0 HEAD`) refuses that repo by content, however it's reached (a local path, a mirror, a rename), on any local branch. While any root is listed, a shallow checkout (`--depth`, or a clone of one) is refused too, since its true root can't be seen.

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
- **`--settings FILE|JSON` passes the caller's settings to the session, and `--agent NAME` runs it as that agent.** claude takes `--settings` once and remote-session's own hooks must always load, so the caller's settings (a file, read on this machine, or inline JSON; either must be one JSON object, else exit 64 before any ssh) are merged into the session's own settings file, never passed as a second `--settings`.
  - The merge keeps remote-session's hooks (for an event both define, remote-session's entries come first and the caller's after), merges `permissions` key by key with `--allow`'s rules added to the allow list, and takes the caller's value for every other key (an `env` block, say). It needs python3 on the host; the caller's `hooks` and `permissions` must each be an object, and a caller's `disableAllHooks` is ignored; the session's settings file is owner-only and `stop` removes it; a merge that fails stops the start and leaves no session or records.
  - `--agent NAME` is passed to claude as `--agent NAME` (letters, digits and `._:-`; anything else is exit 64). `capabilities` prints `settings` and `agent`, so a caller knows a host has them.
- **`--advisor M`** gives a `start` session claude's advisor tool on model M (an alias or a model id), passed as `--model` is; none named, none passed. A pairing claude refuses fails the start in claude's words. It needs Claude Code 2.1.174 or later (the first release with `--advisor`); an older claude fails the start at once, saying so. `cloud` takes no advisor. `capabilities` prints `advisor`, which is how a caller knows to pass one.
- **`--tmux-name N` and `--session-name T` name the session your way.** The tmux session is `N` itself, in place of `rs-<name>`, and `N` is the name `send`, `idle`, `screen`, `stop` and `list` take afterwards (`<name>` is then only checked as a slug, and a `--tmux-name` may not start with `rs-`). A running session of that name, remote-session's or yours, refuses the start. `--session-name T` passes claude `-n T`, the conversation name its own `-r` resumes by (`--title` is the Remote Control name, a different thing). With neither flag nothing changes. `capabilities` lists `start-names` for a caller that must know the flags exist.
- **`--workspace provider-worktree` gives the session a worktree of a base clone, in place of a run folder.** `<dir>` is then `<main>`: a repo URL (any form, `git@github.com:o/r.git`, `https://github.com/o/r` or an ssh alias) or a checkout's absolute path. A URL is matched against the checkouts listed in the host's `~/.config/remote-session/bases` (one absolute path per line, `#` comments): the one whose remote URL ends in the same `owner/repo` is the base, and none or two is exit 5.
  - `start` fetches that remote, then runs `git worktree add --detach <base>/.claude/worktrees/<name>` at the remote's default branch (the base's own `HEAD` when the base has no remote, that remote has no default branch recorded, or the fetch fails, which warns) and starts the session there; a worktree already there is reused as it stands, any other folder is refused. The repo should ignore `.claude/worktrees/` (`start` warns when it makes a worktree and the repo doesn't). Files git ignores are not unsaved work to `clean`: it removes them with the worktree. `workspace <name> <main>` prints that folder and makes nothing.
  - `clean <dir>` removes it with `git worktree remove` (never `--force`), and prints `kept <dir>: <why>` and exits 5 while its session runs, a process is in it, it has uncommitted or untracked files, or HEAD or its reflog holds commits no remote branch has; a second `clean` prints `removed <dir>: already gone`. `capabilities` lists `workspace` and `provider-worktree` only when `$REMOTE_SESSION_WORKSPACE`, else the file `workspace` in the config folder, says `provider-worktree`; the commands themselves work either way.
- **`reload` sends `/reload-plugins`, and only to a session that can take it.** `reload <name>` is for a session remote-session started; `reload --all [--socket S]...` is for every Claude Code pane on the host's tmux servers (the configured one, the default one, each `--socket`; `--no-default` leaves the default one out, which a test that must not touch other sessions uses), including sessions it didn't start (another launcher's, a hand-run claude). It types the command only while the session is idle with an empty prompt, never over a draft, into a dialog, at a permission prompt or mid-turn, then waits for a new `Reloaded` on the screen.
  - One line per session: `reloaded`, `skipped (...; retry later)`, `not Claude Code`, or `unconfirmed` (typed once, never again: read it with `screen`). `reload <name>` exits 0 reloaded, 1 skipped, 5 unconfirmed; `reload --all` exits 5 on an unconfirmed session, a refused paste or a named `--socket` with no server, and 0 otherwise. A session it didn't start has no hook log, so a fresh one that hasn't finished a turn reads busy and is skipped. `capabilities` prints `reload`.
- **State comes from hooks, not the screen.** `start` passes the session a settings file (its own,
  by `--settings`; nothing global changes) whose hooks append each event to
  `~/.local/state/remote-session/<name>.events`. The same file sets `editorMode: normal`, so the
  session has the plain editor even when the account uses vim keys. `idle` reads the last one: a prompt or tool event is
  `busy`, a permission notification is `permission`, `Stop` is `idle`; `exited` means no claude process is left
  under the pane's shell (checked in the process table, not read from the screen), and tmux says `missing`. The spinner is never parsed.
- **`typed` (exit 6) is an idle session whose prompt box holds a draft.** `idle` says `typed` in place of `idle` when the box holds text this launcher did not send (the owner's half-written message; dim suggestions don't count, and neither does Claude's "Press up to edit queued messages" hint, nor an earlier send's own text left by a lost Enter, which the next send clears). A caller treats it as not idle and tries again later, since `send` refuses it. A busy session with a draft still says `busy`. `tests/integration-send-draft.sh` and `tests/live.sh` check it.
- **`clear <name> --older-than <seconds>` empties a stale draft, and never waits.** remote-session notes, when `idle` or `clear` reads the box, when it first saw this exact draft (a hash and a time in `<name>.draft`, never the text; a changed draft restarts the clock; an empty box deletes the note). `clear` empties a draft first seen at least that many seconds ago and unchanged since, and prints `cleared <n> characters`; a newer one stays: `draft too new (<age>s)`, exit 6, at once, so the caller asks again on its next ring. An empty box prints `nothing to clear`; a session that is busy, in a dialog, at a permission prompt, exited or missing prints `idle`'s word and exits with its code, and gets no keys. A box that still holds text after Ctrl-C fails (exit 5) without saying `cleared`. Only this verb treats a draft as clearable: `send` and `reload` still refuse over one. `capabilities` lists `clear`, so a caller can tell a launcher that lacks it.
- **`limit` (exit 7) is a session stopped at its usage limit.** A turn cut off by a limit fires no
  hook and draws no done line, so this one is read from the screen: the wait under the box, or
  a stop notice just above it (`Usage limit reached · limit resets 5pm`, `5-hour limit
  reached · resets 3pm`, `You've hit your limit`), with no permission dialog up, and no `esc to
  interrupt` under a notice. The notices claude shows while it keeps working (`You've used 90% of your weekly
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
- **`screen` leaves out dim text in the prompt box.** Claude draws a suggested next prompt (and its placeholder, `Try "fix typecheck errors"`) dim in an empty box, and a plain-text read can't tell it from words someone typed. `screen` reads the box with the dim text cut, so an empty-looking box is empty; dim text elsewhere (a hint line, say) stays. `tests/integration-dim-suggestion.sh` checks it. Sessions `start` makes have suggestions off; one it didn't start (a hand-run `claude`) may have them on. `screen --ghost` prints that cut text as a last `ghost: <text>` line.
- **Slash commands** (`/clear`, `/help`) run locally and fire no prompt event, so `send` returns
  after a second with `sent (a slash command …)`; read the result with `screen`. `send` refuses
  while a dialog such as `/help` is open (exit 9, not 5), and `stop` closes it before exiting. `idle` says `dialog` (exit 9) after a turn ends when the pane footer says `Esc to cancel` or `Esc to close`, or the `/remote-control` menu says `Esc to continue` with `Disconnect this session` visible. Claude Code 2.1.346 uses lowercase `esc`; both cases count. Quoted transcript text does not count. While an AskUserQuestion waits, `idle` says `question` (exit 9; no file: `busy` or `permission`) and `send` into it exits 9.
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
- **To wait for a session,** poll `idle` no faster than every 30 to 60 seconds; `permission` means
  it's waiting on someone, and `limit` that it's waiting on its usage limit to reset.
- **Interrupts fire no hook** (Esc, Ctrl-C, a prompt denied by hand or by `deny`, which logs a
  `Denied` event). When the last event is a busy or `Denied` one at least 5 seconds old, or a permission one whose dialog has gone, `idle` checks the line above the prompt box on
  two reads a second apart: a finished-turn line (`… · done 10:15 PM`) whose clock time isn't
  before that event, or `⎿ Interrupted`, means the turn ended, and it logs an `Interrupted`
  event. `esc to interrupt` in the status line vetoes it. The spinner's word is never read.
  `tests/unit-turn-ended.sh` checks this on crafted screens, no session.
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
are the contract: `idle` exits 0 idle, 1 busy, 2 permission, 3 exited, 4 missing, 6 typed, 7 limit, 9 dialog or question (`send` and `rc` exit 9 too, for a dialog or the Remote Control menu they will not type into); **every
other failure, refusal or failed preflight check exits 5** (ssh failing included, and any `idle`
output that isn't exactly one state word), so a failure never reads as idle (an `until remote-session idle x` loop still repeats on a
failure, so bound it); usage errors 64. Name the launcher only in `.git/config` or an environment
variable, never in a committed file.

## Remote Control is off by default

**`start` passes `--remote-control` only when you pass `--remote-control`** (since 0.4.6; before it was the other way round, and every probe and test session sent the owner a "ready" notice). `--no-remote-control` is still accepted and does nothing. With it on, the session is named `--title`, else `<host>-<session>`, so it is findable on claude.ai, and `start` prints the banner's remote-control line: watch for `/rc connecting…` becoming `/remote-control is active · … https://claude.ai/code/session_…`, which is the link to hand the user. `screen` still works, and is the fallback when Remote Control has not connected.

Turn it on for a session the owner will talk to from claude.ai or the phone. A session another session drives, a measured run and every probe or test session leave it off.

It needs a full `claude auth login` on the host. Under token auth (`CLAUDE_CODE_OAUTH_TOKEN`) the banner says `/rc failed` and `/usage` shows no limit bars. `/usage` needs more than 5 seconds to render before a `screen` catches it.

## Cloud sessions (claude.ai/code)

`cloud` starts a Claude Code cloud session from a folder on the host and prints its `https://claude.ai/code/session_…` URL. The work runs on Anthropic's machines under the host account's claude.ai login, not on the host. The host only launches it.

- **The folder needs commits and an `https://github.com/` origin.** That's the origin as configured (`git config remote.origin.url`), so a host `url.insteadOf` rule that sends it over ssh doesn't trip the check. The cloud side clones that origin at the branch checked out in the folder (`--ref`, or HEAD's commit when detached), **as GitHub has it**: commits that exist only in the folder are not in the session, so push them to that branch on GitHub first. A folder with no commit is refused.
  - `--clone URL` clones into `<dir>`, which must not exist yet (any URL the host can clone), and `--github URL` then points that fresh clone's `origin` at the GitHub repo the session should clone. `--github` is refused on a folder that's already a checkout, so an existing checkout's origin is never rewritten. Reuse a folder by passing neither. If `cloud` fails after cloning, it removes the folder it cloned, so the same command can be retried.
  - The host itself needs no GitHub credentials, and usually has none, so **it can't `--clone` a private GitHub repo** by either URL form (`https://` stops at "could not read Username", `git@` needs an ssh key GitHub knows). Clone a copy the host can reach, such as a git server of your own over ssh, and point the session at GitHub: `--clone ssh://you@git-host/…/repo.git --github https://github.com/<owner>/<repo>`. A failed clone prints git's reason, and for a GitHub URL it suggests exactly that.
- **The session's checkout has an `origin` it can push to,** because `cloud` passes `--ref`. Without `--ref`, a start that can't use the GitHub repo (the Claude GitHub App not installed on it, GitHub not connected for the host's claude.ai account, or a failed check) quietly uploads the folder's commits instead. That session has no remote: `git remote -v` prints nothing and every push fails (seen 2026-10-03). With `--ref`, `claude` refuses that start, and `cloud` exits 5 with claude's reason ("--ref … cannot be honored: …"). Fix what it names, usually by installing the Claude GitHub App on the repo, and start again. `tests/cloud-live.sh` checks this live: a `--clone`/`--github` session pushes a branch (passed 2026-10-04). A detached HEAD passes its commit sha as `--ref`, which hasn't been tried live.
- **Use a private repo.** `cloud` refuses a clone URL, origin or `--github` URL that matches the never-github list, and a checkout whose root commit it lists (see Setup). Whatever the session is to read has to be on that GitHub repo, and it can push results there.
- **`cloud` accepts folder trust for that one folder** in the host's `~/.claude.json`. A new git repo under the runs folder (`~/runs`, or the one the host's `runs` file names) stops at the trust prompt even though the runs folder is trusted.
- **`send` works by name** (`claude -p … --cloud <id>`, no tmux) and returns once the message is sent. **No reply comes back.** A session reports by pushing to git (a branch or a shared file), so tell it where in the prompt, and watch there (`git ls-remote`).
- **`idle`, `approve`, `deny` and `screen` refuse a cloud name** (exit 5): there's no API for them. `stop` only forgets the record. The session keeps running until it's archived on claude.ai. Cloud machines sleep after about 15 idle minutes, and the conversation survives.
- **`--model` is required** (`claude -n <label> --model M --ref <branch> --cloud`): an alias such as `opus` or `sonnet`, or a model id such as `claude-opus-5-5`. There's no default, so a session never runs on whatever the account defaults to. Opus for work that needs judgment, Sonnet for routine or cheap runs. It differs from `start`, which without one runs on the host's own default.
- **Its title in the claude.ai/code list is `--label`, or `<name>` without one,** never its first prompt (`claude -n <label> --model M --ref <branch> --cloud`). A label is one line of 1 to 80 bytes, in any locale (a `·` is two bytes). The phone-friendly form is `Given Name · role · project`, e.g. `Ada · designer · my-project`.
- **`list`** shows cloud names as `<name> cloud <url>`.
- **The pane gets the tmux server's environment, not yours,** so an environment variable set by the caller doesn't reach `claude --cloud`. Every pane, cloud or not, first drops `CLAUDECODE`, `CLAUDE_*` and `ANTHROPIC_*`, so a server started from a Claude session never passes that session's identity on, and `REMOTE_SESSION_HOST` and `_RUNS`, so a server started by a local-mode launcher never tells its sessions that their host is `local` (`REMOTE_SESSION_TMUX_SOCKET` stays, since the session does run on that server); a login shell sets back what its profile sets.

## Checks

**Anyone writing tests or reviewing code: never point the script or a test at a host's real tmux server.** Run the offline tests (each integration and functional test makes a throwaway server under its own `TMUX_TMPDIR`; a unit test makes none), or set `REMOTE_SESSION_TMUX_SOCKET` to a fresh name for a live run. remote-session itself never ends a server, and ends only a session it names and started (`stop` refuses one with no events file).

`tests/live.sh` in the plugin runs every command live on Haiku unless `REMOTE_SESSION_MODEL` names another (about a minute, cents): start,
send, busy, idle, permission, multi-line, stop from each state, the refusals, and preflight
catching a wrong model, a missing token and missing folder trust, plus approve, deny, a hand
interrupt, the mode check and an unreachable host. Run it after changing the script, and whenever a host's Claude Code updates: a passing run records the host's `claude --version` in `~/.local/state/remote-session/live-passed-version`, and `start` prints one warning, never a refusal, when the host's version isn't the recorded one. `tests/cloud-live.sh` starts one real cloud session with `--clone` and `--github` and waits for its push to reach GitHub (set `REMOTE_SESSION_CLOUD_GITHUB` to a repo the Claude GitHub App is on). Run it after changing `cloud`.

Offline, with no host and no network:
- `tests/unit-local-args.sh` (what the local side refuses before ssh, with `--model`, `--advisor`, `--title` and `--resume` among it, the synopsis against the parser, the approve wording, the capabilities list)
- `tests/unit-tm-guard.sh` (the tmux door's refusals, lifted out of the script)
- `tests/integration-local-args.sh` (good values get past those checks to the host)

Offline too, with a fake claude and ssh in a throwaway tmux server:
- `tests/integration-cloud-args.sh`
- `tests/integration-start-model.sh` (no default model)
- `tests/integration-send-draft.sh` (a draft in the box)
- `tests/integration-send-late-event.sh` (a late SessionStart is not "queued")
- `tests/integration-start-flags.sh` (`--title` and `--resume` as they reach claude)
- `tests/integration-start-restart-on-update.sh` (the restart on an update notice)
- `tests/integration-dim-suggestion.sh` (dim suggested prompt)
- `tests/integration-idle-limit.sh` (`limit`, exit 7)
- `tests/functional-local-mode.sh` (host `local`)
- `tests/integration-local-trust.sh` (the trust root)
- `tests/integration-live-version.sh` (the version warning)
- `tests/functional-tmux-socket.sh` (the named server)
- `tests/integration-reload.sh` (`reload`, `reload --all`)
- `tests/unit-workspace-capabilities.sh` (the workspace setting and what `capabilities` prints)
- `tests/functional-workspace.sh` (`workspace`, `clean` and `start --workspace provider-worktree` against a throwaway base clone)

The scripts not named here (the rest of `tests/` but `live.sh` and `cloud-live.sh`) are offline too, and `bash run-tests.sh` runs them all. `tests/unit-stop-deny.sh` drives `stop`'s way out and `deny` against a scripted claude (tmux and the screen faked, no server), and `tests/unit-input-text.sh` reads the prompt box on crafted screens. `tests/unit-turn-ended.sh` and `tests/unit-input-text.sh` run here only, with no ssh; to check a host's screens, run them on that host.

`tests/live.sh` runs on host `local`, and runs its sessions on a tmux server of its own unless `REMOTE_SESSION_TMUX_SOCKET` names one (`RS_LIVE_DEFAULT_SERVER=1` for the default server). A reviewer's own test does the same: never the default server or a caller's. Every offline test is named for its tier, `unit-`, `integration-` or `functional-`, and `tests/README.md` says what belongs in each: a unit test starts no tmux, ssh or claude, real or fake, and the unit-tier check fails one that does. `bash run-tests.sh` runs the unit tier first.

A new offline test sources `tests/lib/common.sh` for the setup the tests share (the ok and bad counters, the temp dir and its trap, the claude.json stub, the fake ssh and the closing summary) rather than copying it; its header lists each helper.
