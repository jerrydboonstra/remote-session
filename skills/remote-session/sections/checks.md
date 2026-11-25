## Checks

**Anyone writing tests or reviewing code: never point the script or a test at a host's real tmux server.** Run the offline tests (each integration and functional test makes a throwaway server under its own `TMUX_TMPDIR`; a unit test makes none), or set `REMOTE_SESSION_TMUX_SOCKET` to a fresh name for a live run. remote-session itself never ends a server, and ends only a session it names and started (`stop` refuses one with no events file).

`tests/live.sh` in the plugin runs every command live on Haiku unless `REMOTE_SESSION_MODEL` names another (about a minute, cents): start,
send, busy, idle, permission, multi-line, stop from each state, the refusals, and preflight
catching a wrong model, a missing token and missing folder trust, plus approve, deny, a hand
interrupt, the mode check and an unreachable host. Run it after changing the script, and whenever a host's Claude Code updates: a passing run records the host's `claude --version` in `~/.local/state/remote-session/live-passed-version`, and `start` prints one warning, never a refusal, when the host's version isn't the recorded one. `tests/cloud-live.sh` starts one real cloud session with `--clone` and `--github` and waits for its push to reach GitHub (set `REMOTE_SESSION_CLOUD_GITHUB` to a repo the Claude GitHub App is on). Run it after changing `cloud`.

To run it against another host, from the remote-session plugin folder on the calling machine: `REMOTE_SESSION_HOST=<host> bash tests/live.sh`. `start`'s warning names that command with its host.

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
- `tests/integration-rc-real-path.sh` (`rc state`, `rc on` and `rc off` end to end against a fake claude; the paid live run then checks only the real menu's bytes)
- `tests/unit-workspace-capabilities.sh` (the workspace setting and what `capabilities` prints)
- `tests/functional-workspace.sh` (`workspace`, `clean` and `start --workspace provider-worktree` against a throwaway base clone)

The scripts not named here (the rest of `tests/` but `live.sh` and `cloud-live.sh`) are offline too, and `bash run-tests.sh` runs them all. `tests/unit-stop-deny.sh` drives `stop`'s way out and `deny` against a scripted claude (tmux and the screen faked, no server), and `tests/unit-input-text.sh` reads the prompt box on crafted screens. `tests/unit-turn-ended.sh` and `tests/unit-input-text.sh` run here only, with no ssh; to check a host's screens, run them on that host.

`tests/live.sh` runs on host `local`, and runs its sessions on a tmux server of its own unless `REMOTE_SESSION_TMUX_SOCKET` names one (`RS_LIVE_DEFAULT_SERVER=1` for the default server). A reviewer's own test does the same: never the default server or a caller's. Every offline test is named for its tier, `unit-`, `integration-` or `functional-`, and `tests/README.md` says what belongs in each: a unit test starts no tmux, ssh or claude, real or fake, and the unit-tier check fails one that does. `bash run-tests.sh` runs the unit tier first.

A new offline test sources `tests/lib/common.sh` for the setup the tests share (the ok and bad counters, the temp dir and its trap, the claude.json stub, the fake ssh and the closing summary) rather than copying it; its header lists each helper.
