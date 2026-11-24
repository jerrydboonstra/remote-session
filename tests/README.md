# remote-session's tests

Every offline test is one script here, named for its tier: `unit-<name>.sh`, `integration-<name>.sh` or `functional-<name>.sh`. `live.sh` and `cloud-live.sh` drive real Claude Code and stay outside the three tiers, as the live gate; so do the one-case live scripts in `live/` (`clear.sh`, `rc-menu.sh`).

## Run them

From the plugin folder, with bash, tmux, git and python3 installed:

    bash run-tests.sh

It prints one `ok`, `SKIP` or `FAIL` line per offline test (unit tier first; a `FAIL` shows the test's own `FAIL` lines, each with the line after it, up to 20 lines, and the last 20 lines of its output) and exits 1 when any failed. It runs each test with `XDG_CONFIG_HOME` cleared, so a test that fakes `HOME` never reads the runner's config folder. It skips `live.sh` and `cloud-live.sh`. To run one test alone: `REMOTE_SESSION_HOST=local bash tests/<name>.sh`.

## What goes in each tier

- **unit**: the script's own code and nothing it depends on. It runs a function lifted out of the host files in `lib/` (through `tests/lib/host-body.sh`; as `unit-stop-deny.sh` and `unit-tm-guard.sh` do), with whatever it calls faked as shell functions, or it runs the whole script on a command the script refuses before it reaches tmux or ssh (as `unit-local-args.sh` does). A case whose command passes those checks reaches ssh, so it is integration, and the dev repo's unit-tier check fails it there. A unit test starts no tmux, ssh or claude, real or fake: it writes no `bin/tmux`, `bin/ssh` or `bin/claude` and runs no `new-session`. Scratch files in its own temp folder are fine.
- **integration**: one command against the things it drives: a throwaway tmux server, a fake claude, a fake ssh, the filesystem. Most tests are this tier.
- **functional**: a whole use case, several commands across a session's life (start, send, idle, screen, stop) on a throwaway server.

A check that a function alone can answer belongs in a unit test, which runs far faster than an integration test.

## The workspace tests

`unit-dialog-state.sh` lifts `state` and the functions it calls and runs them on four real Claude Code 2.1.317 screens and a fifth, `help-2.1.327.screen` (that /help with the footer 2.1.327 printed, "Esc to close") (`fixtures-dialog/`: /help, the /model menu, AskUserQuestion, a permission prompt), the two `/remote-control` menu captures (`rc-menu-*.screen`) and built ones: a dialog reads `dialog` (code 9) in every arm that would say `idle`, the Remote Control menu does too (`rc_menu_open` is also run on its own), `Esc to cancel` or the menu's words quoted in the transcript read `idle`, AskUserQuestion with a PreToolUse event reads `busy`, and every state word has its own entry in `code()` and in `idle`'s exit list. `unit-workspace-capabilities.sh` runs `capabilities` under each setting of the opt-in (`$REMOTE_SESSION_WORKSPACE`, else the file `workspace` in the config folder): only `provider-worktree` adds `workspace` and `provider-worktree` after `version`. `functional-workspace.sh` drives `workspace <name> <main>`, `clean <dir>` and `start --workspace provider-worktree` in local mode. Its base clone sits under the test's own HOME (start_dir_ok accepts folders below HOME), cloned from a throwaway bare repo so `refs/remotes/origin/HEAD` is set, and is listed in the host's `bases` file (`$HOME/.config/remote-session/bases`) or named by its absolute path. It checks the three URL forms, a second base matching (exit 5), the detached worktree at the remote's default commit, reuse after `stop`, a refused start that makes no folder, and each reason `clean` keeps a folder.

`unit-dialog-footers.sh` reads the footer words ("Esc to cancel", "Esc to close") that `dialog_open` accepts and every footer list in `live.sh`, which can't call `dialog_open` and keeps its own copy, and fails when they differ or when either has none; it also runs the comparison on drifted copies to show it fails.

`integration-preflight-tools.sh` runs `preflight` and the cloud send under a PATH with no `timeout` (a stock Mac's), then with no python3 and with one standard tool missing (seq, tr, date, paste), and checks that a real claude on the PATH is left unchanged, using a bash that ignores login profiles and a fake claude: the model check passes without `timeout`, and a missing tool is named in one `FAIL` line. `unit-rc-switch.sh` lifts the host side of `rc <name> on|off` (`rc_state`, `rc_menu_open`, `rc_selected`, `rc_switch`) and runs it on six real Claude Code 2.1.325 screens (`fixtures-dialog/rc-*.screen`: the /remote-control menu with each of two lines selected, the screens after Disconnect and after switching on, and the idle prompt on and off) with the screen, the paste and the keys faked: a session that is not idle gets idle's code and no keys, Disconnect this session is picked by its text from three pointer positions, and an already-asked state sends nothing. `integration-rc-caller.sh` runs the caller's side with an ssh stand-in that records the body it would send: the default title, `--title`, and the usage errors. `integration-rc-real-path.sh` runs `rc state`, `rc on` and `rc off` end to end: the real client in local mode and the real host and `state()`, against a fake claude in a throwaway tmux server that draws the real captured screens and changes screen on the keys `rc` sends (Up, Enter, Escape, `/remote-control`). It checks the text and exit code for the menu open (both footers), the banner scrolled away with the record on (written by a real `rc on`), a record that says on while it is really off, the toggle path, no record, and another dialog open, and that `stop` removes the record. Run it on a Linux host through a slot, not on a Mac's own tmux; `RS_BIN=<path>` (or `RS_OLD_SHA=<sha>` for this test) runs the rc tests on an older script. The paid live run then checks only the real menu's bytes.

`functional-workspace.sh` reaches `clean`'s lsof branch on any host through a test seam: `RS_CLEAN_NO_PROC=1` makes the process check skip /proc, and a fake `lsof` first on PATH prints canned `-Fn` lines. Only the process check reads it, and it is not a user setting. The test also checks that its holder shows up, by resolved path (`pwd -P`; a Mac's temp folder is under a symlink), before it trusts a "kept" answer.

## Setup they share

A test sources `lib/common.sh` for the ok and bad counters, the temp folder and its trap, the claude.json stub, the fake ssh and the closing summary, rather than copying them. Its header lists each helper. `rs_tmpdir tmux` also unsets `TMUX`, because tmux follows `$TMUX` before `$TMUX_TMPDIR` and a run inside a tmux session (a release run's) would otherwise have its EXIT trap's `kill-server` end that outer server; a test that starts tmux also unsets `TMUX` in its first 20 lines, which `unit-tmux-isolation.sh` checks, and `integration-outer-tmux-safe.sh` shows an outer server survive.

A test that starts tmux sets its socket folder with `rs_tmpdir tmux` (which calls `rs_tmux_dir`, making `$t/tmux` and exporting it as `TMUX_TMPDIR`) or, for a second folder, `rs_tmux_dir <dir> --no-export`; never with its own `export TMUX_TMPDIR=` and `mkdir -p`. When the folder can't be made or written (a full disk), `rs_tmux_dir` stops the test with exit 2 before any tmux command, because tmux then uses `/tmp/tmux-<uid>`, the host's default socket, and a bare `tmux kill-server` would end every session the caller runs: a 0.5.7 release run died that way. An EXIT trap ends the test's own servers with `rs_tmux_end [socket name]...`, which names each socket by path (`-S`) under `$t`; no test runs a `kill-server` without `-S`. `unit-tmux-isolation.sh` checks both rules and `integration-tmux-tmpdir-unusable.sh` shows them hold with a read-only temp folder and an outer server alive.

## In the dev repo only

The exported repo carries none of this; it is the development repo's own tooling around the same tests.

### The runner

The runner, `tools/test-parallel`, refuses a script with no tier, runs the unit tier first, and skips the slower tiers when a unit test fails; `--tier <tier>` runs one tier alone. Its live scripts run on a Linux host that has a logged-in claude. The two sections below belong to it.

### The check

`tools/unit-guard` runs every unit test, from `tools/test-parallel` and from `make test`. It refuses (exit 98, a `unit tier rule:` line) a unit test that makes a fake tmux, ssh or claude or starts a tmux server. It also puts its own stand-ins for all three first on `PATH`, and each one fails the test if it is called. `tests/tiers.sh` at the repo root, run by CI, checks the runner and the guard.

### Shards

The unit tier takes seconds; the integration and functional tiers take most of a whole run's time. `tools/test-parallel --shard K/N` gives every shard the whole unit tier, first, and splits the slower tiers so the shards take about the same time: it places each module longest first, by the seconds in `tests/times` at the repo root. `--list` prints the modules a run would take, and runs nothing.

To split a run by hand, from the repo root: run the unit tier, and when it passes, start each shard as its own run, so each can start between other runs on the test host. Each shard runs the whole unit tier again first, about 25 seconds, so it still stops before its slow modules if a unit test fails.

    tools/test-parallel --tier unit
    for k in 1 2 3 4; do tools/test-parallel --shard $k/4; done

A hand split like this is evidence for one change, not the release's suite pass. Each run is a hand list of modules, recorded on its own, and no one record says that every module passed on one tip; a list typed today also misses a test added tomorrow. The release's one whole-suite run, on its final tip, is the record that does.
