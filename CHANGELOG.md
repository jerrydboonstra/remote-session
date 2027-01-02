# remote-session changelog

## 0.9.0 (2027-01-02)

### Changes

- **`start` now refuses to run a session in `~/.ssh`, `~/.codex` or remote-session's own config folder,** or in a folder above or below one of them. Folders inside `~/.codex/worktrees` still work.
- `start` no longer trusts a worktree's main checkout in those folders, except inside `~/.codex/worktrees`, even if the `trusted-repos` file lists it.
- The host's `runs` file can't name `~/.codex` or any folder inside it, `worktrees` included. `--add-dir` already refused them.

### Fixes

- On tmux 3.8a, a dead pane no longer makes `list` warn about a session you started by hand, or leave it out while Claude or Codex runs in another pane.
- On tmux 3.8a, when a pane can't be read, `idle` no longer says Codex has ended, and the `--no-tools` check no longer passes. `stop` now says when it couldn't check every pane for processes left behind.
- `login --paste` now types only into the sign-in session it belongs to, and `login --check` closes only that one. Finish any open sign-in before you update: this version can't tell whether an older one's session is a sign-in.
- On a Mac, `idle` no longer calls a working Codex session idle while messages are queued in it, and `send` no longer says "not confirmed" for a message Codex has queued.
- `send` to an idle Codex session no longer says "not confirmed" when the message's first line holds a tab.

### Docs

- The docs now say that Claude may read a message you send while it's busy before its turn ends.

### For contributors

- `run-tests.sh --bash <path or name>` picks the bash that runs each test. A test that exits 0 now passes only if it also prints its results line, and one that bash can't parse fails instead of being skipped.

## 0.8.2 (2026-12-31)

### Fixes

- **`start --advisor` now warns you that Claude Code is turning the advisor off.** The date is January 5, 2027 UTC, or January 20 for some organizations. The warning says how to keep the advisor. `start` also reports it as `requested`, because it can't tell whether Claude Code turned it on.
- **While Claude waits for a usage limit to reset, `idle` now prints `limit`.** Before, remote-session took the wait for an open dialog: `send` refused, and `approve` could press Enter on a draft that began "1. Yes". Now `send` works if the box is empty, and `approve` and `deny` press nothing.
- `idle` also prints `limit` for Claude's Opus, Sonnet, spend limit and shared budget notices, but not while Claude is wrapping up after a limit, because it's still working.

## 0.8.1 (2026-12-31)

### Fixes

- `approve` and `deny` no longer press a key when Claude is asking you a question. Before, `approve` could answer one whose first option read "1. Yes". Both now refuse and leave the question for you.
- When you ask about a session that doesn't exist, but a tmux session you started by hand has that name, `idle`, `screen`, `send` and `stop` now say why they leave yours alone. `idle` still prints `missing`.

## 0.8.0 (2026-12-29)

### New

- **`send` now works while a Codex session is busy:** Codex queues the message for its next turn, and `send` prints `queued (it was busy)`. Before, it refused. A tool that starts sessions can look for `codex-send-busy` in `capabilities`.
- `idle` no longer calls a Codex session idle while messages are queued in it.

### Fixes

- A reliability fix in how remote-session sends input to a session.

### Docs

- The README's logos, diagram and credit now load from versioned addresses on jerryboonstra.com.

## 0.7.0 (2026-12-28)

### New

- `usage` shows your Claude plan's 5-hour and weekly use, when each resets and how old the reading is. The status mod records it after each reply.
- `idle` now prints `question` and exits 9 while a Claude session waits for you to answer a question it asked with AskUserQuestion. Before, it printed `busy` and exited 1, so a script that waits on exit 1 should now expect 9 too.
- **A `trusted-repos` file on the host lists the repositories whose main checkout `start` may trust.** Claude Code keeps folder trust by repository, so a session in a git worktree can stop at its trust question (seen with an allow rule in its settings) until the main checkout is trusted.
  - List the checkout's absolute path in `~/.config/remote-session/trusted-repos`, one per line, and `start` records that trust for you. The repository's allow rules then apply in every worktree of it, without a question.
  - Listing isn't what lets a repository's hooks run: `start` trusts the folder it starts in, and its hooks can run there, listed or not.
  - With no file, `start` records nothing new, and says which folder needs trust.

### Fixes

- On a Mac, `start` now refuses remote-session's own state folder however its letters are cased.

### Contributing

- `CONTRIBUTING.md` now says how a contributor's change gets into a release.
- A pull request into a release branch now runs the tests.

## 0.5.45 (2026-12-22)

### New

- `list` also shows a tmux session started by hand that runs Claude Code or Codex, as `<name> hand-started claude` or `hand-started codex`. It only reads: `stop` and `send` still ignore such a session.

### Fixes

- `rc on --title` now names the session with `/rename` and no longer sends the title to it as a prompt. With no `--title`, the session keeps its name.
- `preflight --model` now refuses a value that is neither an alias nor a model id, with exit 64 before any ssh, as `start` does.

## 0.5.44 (2026-12-18)

### New

- `reply <name>` prints a session's reply to the last message `send` or `start` typed to it, once that turn has ended. Exit 8 means there is no reply yet.
- Cloud sessions can reply through git: start one with `cloud --replies`, and `reply <name>` reads its answer from the repo's `remote-session-replies` branch. Anyone who can read the repo can read the replies.
- `start --cli codex` now warns when a session in a linked git worktree can't write the repository's git folder, and names the folder to pass with `--add-dir`.

## 0.5.43 (2026-12-18)

### New

- `login <name> claude|codex` starts a provider's own sign-in on the host and prints its address (and Codex's code). `--paste` types Claude's code in from stdin without keeping it, and `--check` says whether the sign-in worked.

## 0.5.42 (2026-12-18)

### Fixes

- `idle`, `send` and `stop` now read the processes of a Codex session in a tmux window with several panes on macOS, so such a session shows as running. From pull request #24.
- `send` and `start` now check a long text in seconds on macOS's bash 3.2, where the check was slow, and still stop before typing when the text fails a check. From pull request #26.
- `start --cli codex` now stops with exit 5 at Codex's model retirement notice, says how to choose another model, and leaves the notice unanswered.

## 0.5.41 (2026-12-14)

### Fixes

- `start --cli codex --no-tools` no longer fails when a short-lived Codex startup process exits during its process check. A live process it can't read, or a running tool process, still stops the start.
- `start` with `HOME` unset now exits 1 and prints its `start-left` line on macOS's bash 3.2, where it exited 0. From pull request #14.
- `cloud` now refuses a listed repository when the `never-github` list starts with a byte order mark, uses CR-only line endings, or has a no-break space around an entry. Each of these let a listed repo through.
- `start` and `send` now refuse text whose first visible character is `!` after invisible characters, such as a byte order mark or a zero-width space, the same way as a plain leading `!`. Such text was left as a draft in the prompt box.

## 0.5.40 (2026-12-14)

### Fixes

- A dropped ssh link now ends a command in about 75 seconds with exit 5, where it could hang for hours. From pull request #15.
- `send` of a slash command whose Enter was lost now fails with exit 5, instead of saying it was sent. From pull request #19.
- `clean` keeps a worktree whose HEAD reflog holds commits no remote branch has, as after an amend or a rebase, or whose reflog it can't read. From pull request #17.
- `start --cli codex --no-tools` works again when Codex lists a built-in or plugin MCP server, and refuses by name an enabled server it can't turn off.

### Docs

- `capabilities` now lists `codex-preflight`, and the docs' exit codes match what the commands do. From pull request #16.

## 0.5.39 (2026-12-14)

### Security

- `start` and `send` refuse Claude text that begins with `!`, which Claude Code would run as a shell command with no permission prompt, and text holding control characters. A slash command still goes through.
- `<name>.pending` and a cloud session's `<name>.prompt`, which hold message text, are now written mode 600, including over an older 644 file.

### Fixes

- `send` sends no Enter, and exits 5, when a permission prompt or dialog has opened since its check.
- `cloud` now ignores case when matching `never-github` lines. A list that is there but can't be read now stops `cloud` with exit 5, and a NUL or a non-UTF-8 byte no longer makes the list, or the line after it, read as empty, which let a listed repo through.

## 0.5.38 (2026-12-13)

### Fixes

- `approve --expect` now takes the whole command (for a file dialog, its path), so a prompt that only contains your text is refused. A second prompt opening at once no longer reports "still up".
- `preflight` and a cloud send whose folder is gone now run claude in a private folder, not `/tmp`. `preflight` also loads no project settings or MCP config.
- Embedded Python now runs isolated (`python3 -I`), so a file such as `json.py` in the folder you run remote-session from is no longer imported.
- `start --settings <file>` no longer puts the JSON, which may hold `env` values, in a process's arguments. Inline JSON you type stays in remote-session's own arguments, so use a file for secrets.

## 0.5.37 (2026-12-13)

### Codex

- `start --cli codex` takes `--no-tools`, which turns off MCP servers, plugins, apps, browser and computer connections for that launch. It refuses to send the prompt while an enabled server or tool process remains.
- `idle` and `send` tell you to restart a hand-started Codex session with `--cli codex` instead of calling it `exited`, and type nothing into it. `list` labels such a session `codex?`.

### Preflight

- `preflight` shows when a Claude login ends, and checks Codex.

### Fixes

- `send` from a sandbox that can't write its typing-lock folder reports the folder and the system's reason at once. `reload --all` reports that reason for each affected session and goes on.

## 0.5.36 (2026-12-12)

### Codex

- `idle` works with Codex sessions: it reads the screen and never types. `capabilities` lists `codex-idle`.
- `send` types plain text into an idle Codex session and confirms it on the screen, pressing Enter at most once more. It refuses a busy session or one with a draft in its box, and rejects blank text, a leading `/` or `!`, and control characters with exit 64.
- When `send` can't confirm (confirmation is checked on Codex 0.174.0 only), it clears nothing, exits 5 and says what the box shows. `capabilities` lists `codex-send`.

### Fixes

- `idle`, `send`, `approve`, `deny` and `stop` see permission prompts and dialogs again under Claude Code 2.1.346, which writes their "esc to" hint in lowercase.
- On a host whose locale counts bytes, such as `C`, the draft size reported by `clear` and by a Codex `send` refusal counts characters.

## 0.5.35 (2026-12-11)

### Codex

- `start --cli codex` starts an interactive Codex session in tmux, on a host with Codex installed and signed in. `--mode` is `auto`, `default` or `plan`; `--model`, `--effort`, `--add-dir` (up to eight) and `--network` are optional.
- `screen`, `list` and `stop` work with Codex sessions. `idle`, `send`, `clear`, `rc`, `approve`, `deny` and a named `reload` refuse them without typing anything, and `preflight` still checks Claude only.
- `capabilities` lists `cli-codex`. Claude sessions start exactly as before.

### Docs

- The README leads with one agent running other sessions, with review as the first use, groups the commands by phase, and lists the features in place of the command table. It also links tackroom, which is public now.

## 0.5.34 (2026-12-05)

No change in behaviour: a test guard now checks every way `start` can exit.

## 0.5.33 (2026-12-04)

### Commands

- `start` now waits `REMOTE_SESSION_START_WAIT` seconds (10 to 900, default 180, up from a fixed 60) for claude's prompt. It fails at once when a claude it saw running exits, and when the wait runs out it names the missing sign, the last event and the load average.
- A failed `start` now stops the session it made and ends stderr with one last line: `remote-session: start-left: none`, `running` (it couldn't stop the session) or `unknown` (the ssh connection failed). Exit codes are unchanged, and `capabilities` lists `start-left`.
- `start` with a prompt exits 0 only once the prompt was seen to go in. A prompt that starts with `/` is exempt, since it fires no event.

## 0.5.32 (2026-11-30)

### Commands

- Two `reload`s of one session at once no longer leave `/reload-plugins` typed twice, unsent, in its prompt box. remote-session now takes a typing lock for each session.
- A reload that finds another reload typing skips at once. Other commands wait up to 30 seconds, and a lock left behind goes stale after 120 seconds.
- A reload also clears a box that holds only a leftover `/reload-plugins`, and leaves a person's own text alone.
- A `tmux-socket-also` file in the config folder lists more tmux sockets to look on, one name a line, checked like `tmux-socket`. Without the file nothing changes.
- With the file, `screen`, `idle`, `send`, `reload` and `stop` find a session on any listed socket, and `list` prints each session's socket.
- With the file, `start` and `cloud` refuse a name that already runs on another listed socket. A name found on two servers is now refused, with both named (`clean` is the exception).

## 0.5.31 (2026-11-30)

### Commands

- `start --secret <scope>` gives a session a credential from tackroom (a secrets tool, not public yet) on the host it runs on; only the scope's name leaves your machine. The session can print or save the value and nothing is masked, so give it only what its work needs.

## 0.5.30 (2026-11-28)

### Commands

- `start --plugin-dir <path>` passes Claude Code's own flag through, so a session can load a plugin from a folder for that one run.
- `clear --save <file>` writes its copy however the clear ends, once it has read the draft. It leaves the box alone (exit 5, with a `left:` line) when the draft holds a pasted block or runs off the top of the screen, since the copy could not hold it.

### Setup

- `preflight` fails on Claude Code older than 2.1.296, naming the version it found and `claude update` as the fix; a version it can't read shows as unknown instead of failing. The README and setup steps name the check and say it was tested on 2.1.328.
- The README and setup steps say what a first install needs, and preflight's two FAIL lines (including `--home`) each say how to fix them.

### Docs

- The social card is set in Zilla Slab, shipped with its licence, with a light card beside the dark one.

## 0.5.29 (2026-11-28)

### Session state

- On Claude Code 2.1.287 or later, sessions that remote-session starts load a small status mod, so `idle` answers at once after an interrupt instead of reading the screen.
- `idle --why` names where the answer came from; `REMOTE_SESSION_STATE_SOURCE=screen` turns the mod off. The README's "How it works" drawing shows it.

### Commands

- `clear --save <file>` writes the draft it clears to a new file on your machine (mode 600) before the box is emptied. The file holds the draft as it shows on the screen, so a large paste is saved as its placeholder. `capabilities` lists `clear-save`.

## 0.5.28 (2026-11-28)

### Docs

- The README's "How it works" is now a drawing that reads on a phone, and its Next steps link a new public roadmap, docs/roadmap.md.
- The README's badge row adds CodeQL, and an imagegen credit tile sits below it.

## 0.5.27 (2026-11-28)

### Docs

- The plugin and marketplace manifests name the author Jerry D. Boonstra.
- The README logo is cropped to the glasses and shown a little smaller, without the reflection; on a dark page its black background is now see-through, and its alt text no longer mentions a reflection.

## 0.5.26 (2026-11-27)

### Commands

- `approve` now reads the highlighted answer from the open dialog only, so a "1. Yes" quoted earlier on the screen no longer makes it press Enter. When a later question has its own highlight, that one counts.
- A host can name its runs folder in `~/.config/remote-session/runs` (one absolute path); without it, sessions still start in `~/runs`.

### Docs

- The README is shorter and in a new order: what it is, the setup prompt, how to use it, then how it works. The rest of setup moves to docs/setup.md, the by-hand steps to docs/by-hand.md.
- What remote-session leaves on your machines, and how to remove each piece, is now in docs/cleanup.md. The README's Safety section is a few lines that link to it.
- The neckbeard report now counts only the files a release ships, and links docs/cleanup.md for what they write.

## 0.5.25 (2026-11-27)

### Commands

- `approve --expect` now reads a permission prompt's text even when Claude Code draws a border under it, instead of refusing.
- `preflight` now checks on Haiku when no model is named, instead of the host's default model. Every preflight makes one small paid call; `--model` or `REMOTE_SESSION_MODEL` still chooses it.
- Its model line now reads `model haiku answers`, not `model default answers`. An account with no Haiku access now fails that line; name a model it has with `--model`.

### Tests and docs

- The README's light-mode logo is now described as on a white surface, not a black one.
- The published repo's CI now runs on pull requests only, not again when a release reaches main.

## 0.5.24 (2026-11-26)

### Commands

- `send` and `idle` now also see a dialog whose border line under its hint carries the session's title (a session started with `--title`), so `send` reports the open dialog instead of a draft you never typed.

## 0.5.23 (2026-11-26)

### Commands

- `send` and `idle` now see a dialog that has a border line under its hint, so `send` reports the open dialog instead of a draft you never typed.

## 0.5.22 (2026-11-25)

### Commands

- The recommended first start mode moved from `default` to `auto`, so a new session works without stopping at each permission prompt. Choose `default` to be asked.
- The live-check warning now says that `tests/live.sh` makes paid calls.

### Tests and docs

- The first-run steps now explain the "started anyway" warning: the session did start, and the optional live check makes paid calls.
- The preflight samples in the README and the first-run guide now show the `python3` line.
- The README cleanup no longer fails when the tmux server has already exited.

## 0.5.21 (2026-11-25)

### Commands

- When `start` meets a Claude Code version the live check hasn't covered, its warning now says the session did start, and gives the command, with its host and plugin folder, to run the live check.

### Tests and docs

- Tests and docs no longer name tools or paths the plugin doesn't ship, and `run-tests.sh` no longer warns about a missing guard.

## 0.5.20 (2026-11-23)

### Inside

- The `remote-session` script is now a short entry script that loads its parts from `lib/`. Every command, flag, output and exit code is the same as in 0.5.19.

## 0.5.19 (2026-11-22)

### README

- The logo follows GitHub's own light or dark theme, not the device's: one image for each mode.
- The CI badge reads "CI".

## 0.5.18 (2026-11-22)

### Look

- The README logo fades into the page: a dark version in dark mode and a light one, on a white surface, in light mode.
- The README credits imagegen for the logo.

## 0.5.17 (2026-11-20)

### Commands

- `rc off` now works when the menu is already open, and when the banner has scrolled away it asks `/remote-control` and always ends off; `rc state` and `rc on` fall back to the state remote-session last set.
- `rc state` says where its answer came from ("on (menu open)", "on (last set by remote-session)") and keeps its exit codes.

### Tests

- A new offline test drives the real client against a fake Claude in tmux, so the rc paths are checked end to end without a paid session.

## 0.5.16 (2026-11-20)

### Commands

- `remote-session rc off` works with Claude Code's newer Remote Control menu (it ends "Esc to close", and its "disconnected" line carries a no-break space), and presses Escape if it ever gives up with the menu open, so a session is never left with the menu showing.

### Tests

- The tests no longer read the machine's own XDG config folder, so they pass on GitHub's runners too; a failing test now prints the line after each FAIL.

### Look

- New logo: white 3D glasses with see-through red and blue gel lenses on a glossy black surface; the social card follows it.

## 0.5.15 (2026-11-19)

### Docs

- The README has a "Use it from your agent" section, and a new `docs/integrating.md` says how an agent starts, messages, waits on and stops a session, with the exit codes it reads.
- The social preview card and the recipe that draws it are in the repo.

### Commands

- The header in `bin/remote-session` gives `reload`'s exit codes as the code returns them: 1 when it skips a session; 5 when it cannot confirm, a paste fails, the session is missing or the named server is dead.

### Tests

- When a test fails, `run-tests.sh` prints that test's own `FAIL` lines before the last 20 lines of its output, so a CI log names the failing check.
- The layout checks name no repo in their output.

## 0.5.14 (2026-11-19)

- **Docs:** the README opens with CI and license badges and says what the tool saves you, and the changelog no longer points a reader at pages they cannot open.
- **Docs:** the README installs by pasting one prompt into Claude Code, adds a Check your host step, brings the first run back inline, and shows a larger logo.
- **Docs:** a new logo, six cats in 3D glasses, and a 1280 by 640 social preview picture made from it.

## 0.5.13 (2026-11-19)

- **Tests:** `./run-tests.sh` passes when the plugin sits on its own, outside a larger repo.
- **Docs:** the first-run walkthrough says where to type the commands and no longer relies on shell exports: it sets the host and socket in two files. The README count line and CONTRIBUTING's python3 line now match.

## 0.5.12 (2026-11-19)

- **Tests:** `unit-no-real-binary-links.sh` and `unit-no-fake-claude-copies.sh` pick their layout by where they sit (inside the development repo, or the plugin as its own repo), print `scanned N files`, and fail when N is 0.
- **Docs:** the README is shorter and reads on a phone: a short opening, shorter lists, and the first-run walkthrough moved to `docs/first-run.md`.

## 0.5.11 (2026-11-18)

- **`start --with-plugin` works again, as a deprecated alias** (0.5.10 made it exit 64), naming the plugin from `~/.config/remote-session/with-plugin` on the host, until a later release removes it.
  - The file holds one line, `<name>@<marketplace>`. `start` merges it into the folder's `.claude/settings.local.json` as `enabledPlugins`, keeping every other key, and prints one deprecation line to stderr. It will be removed in a later release.
  - With no file, a file that is not that one line, or a `settings.local.json` that is not a JSON object, it warns on stderr, changes nothing and starts as normal (exit 0). A refused start writes nothing.
- **`reload` waits for a slow paste by what the box shows, not by the clock alone.** It used to give up `unconfirmed (someone typed during the reload ...)` after 50 polls (about 6 seconds unloaded) if `/reload-plugins` had not shown in the prompt box.
  - It now waits up to 30 seconds by the clock while the box is empty or holds part of the text, and rides out one frame of other text.
  - It gives up after 1 second on text that is not the paste (a person typing). Enter still goes only on exactly `/reload-plugins`.
  - The give-up line now ends `box=[...]` with what the box held, so a late draw and extra text can be told apart.
  - Fake-claude runs at load 14 to 30 did not reproduce the failure (the slowest ordinary draw was 0.9 seconds), so the cause of the reported slow first draw is not proven; the new line settles it at the next one.

## 0.5.10 (2026-11-18)

- **License:** remote-session is now released under the Apache License 2.0 (it was MIT).
- **Help:** `remote-session --help` (also `-h` and `help`) prints a short usage to stdout and exits 0; a bad argument still prints the full synopsis to stderr and exits 64.
- **`start`:** `--with-plugin` is gone (it had warned since 0.4.16); a `start` given it exits 64. Name the plugin in the folder's `.claude/settings.local.json` instead.
- **`preflight`:** works on a Mac host (the model check and the cloud send no longer need `timeout`), and fails with one line naming a missing `python3` or standard tool.
- **Docs:** a contributing guide, a security note, issue forms, the logo, and a rewritten `SKILL.md` Setup in numbered steps; `tests/README.md` explains how to run the tests.
- **neckbeard:** the README links neckbeard's report for remote-session (read in part: the script is over neckbeard's file cap).
- **Tests:** `run-tests.sh` runs every offline test and prints one line each; a test workflow runs it. `tests/unit-docs-shape.sh` keeps the docs in shape.
- **Wording:** the script, its docs, comments and tests no longer name the maker's own hosts, tools or session names; its header comment is shorter and opens with a section map.
- **Fix:** `stop`, `send`, `idle` and `rc` now see Claude Code 2.1.327's "Esc to close" dialog (`/help`), so `stop` closes it and exits claude instead of killing it.

## 0.5.9 (2026-11-15)

- **New `remote-session rc <name> state` prints a session's Remote Control state.** It prints `on`, `off` or `unknown` (exit 0, 1 or 2) from the screen's banner, sends nothing to the session, and `capabilities` lists `rc-state`.

## History before the public repo

Releases 0.3.6 to 0.5.8 grew remote-session from an ssh launcher into its present form: host `local`, a configurable tmux server, folder trust, the `preflight`, `reload`, `clear`, `rc`, `workspace` and `clean` commands, more `start` options, and `idle` states for drafts, limits and dialogs.
