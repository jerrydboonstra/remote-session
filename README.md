<img src="assets/logo.png" alt="remote-session" width="120">

# remote-session

[![neckbeard: 0.5.13 · read in full](https://img.shields.io/badge/neckbeard-0.5.13%20%C2%B7%20read%20in%20full-brightgreen?logo=data%3Aimage%2Fsvg%2Bxml%3Bbase64%2CPHN2ZyB4bWxucz0iaHR0cDovL3d3dy53My5vcmcvMjAwMC9zdmciIHZpZXdCb3g9IjAgMCAyNCAyNCI%2BPG1hc2sgaWQ9Im0iPjxyZWN0IHdpZHRoPSIyNCIgaGVpZ2h0PSIyNCIgZmlsbD0iI2ZmZiIvPjxwYXRoIGQ9Ik02LjYgOC4yIDEwLjkgOS42IDEwLjYgMTAuNiA2LjMgOS4yWiBNMTcuNCA4LjIgMTMuMSA5LjYgMTMuNCAxMC42IDE3LjcgOS4yWiIgZmlsbD0iIzAwMCIvPjxyZWN0IHg9IjgiIHk9IjExLjEiIHdpZHRoPSIyLjIiIGhlaWdodD0iMS4xIiBmaWxsPSIjMDAwIi8%2BPHJlY3QgeD0iMTMuOCIgeT0iMTEuMSIgd2lkdGg9IjIuMiIgaGVpZ2h0PSIxLjEiIGZpbGw9IiMwMDAiLz48cGF0aCBkPSJNOS44IDE2LjIgQzExIDE1LjQgMTMgMTUuNCAxNC4yIDE2LjIgTDEzLjkgMTYuOSBDMTIuOCAxNi4zIDExLjIgMTYuMyAxMC4xIDE2LjlaIiBmaWxsPSIjMDAwIi8%2BPC9tYXNrPjxnIG1hc2s9InVybCgjbSkiIGZpbGw9IiNmZmYiPjxjaXJjbGUgY3g9IjciIGN5PSI3LjIiIHI9IjMuNCIvPjxjaXJjbGUgY3g9IjEwLjMiIGN5PSI0LjYiIHI9IjMuNCIvPjxjaXJjbGUgY3g9IjEzLjciIGN5PSI0LjYiIHI9IjMuNCIvPjxjaXJjbGUgY3g9IjE3IiBjeT0iNy4yIiByPSIzLjQiLz48ZWxsaXBzZSBjeD0iMTIiIGN5PSIxMC41IiByeD0iNi44IiByeT0iNi44Ii8%2BPHBhdGggZD0iTTQuNiAxMS41IEM0LjIgMTYgNS44IDE5LjYgOC4yIDIxLjQgTDkuNiAyMyAxMSAyMiAxMiAyMy42IDEzIDIyIDE0LjQgMjMgMTUuOCAyMS40IEMxOC4yIDE5LjYgMTkuOCAxNiAxOS40IDExLjUgWiIvPjwvZz48L3N2Zz4%3D)](docs/neckbeard-report.md)

**remote-session lets one Claude Code session start, message, watch and stop another on a second machine.** The other session runs in tmux, so it keeps working when you close your laptop.

Use it for a long job, a review or a test run that should happen on a second computer.

## Install

Run these two lines in a shell:

```bash
claude plugin marketplace add jerrydboonstra/remote-session
claude plugin install remote-session@remote-session
```

Then type `/reload-plugins` in Claude Code. While the plugin is enabled, the `remote-session` command is on the PATH of the commands Claude Code runs. A plain terminal does not have it: ask Claude to run it, or type it after a `!`. It works in Claude Code only: claude.ai chat and Cowork refuse a plugin with a `bin/` folder.

## What you need

On the machine that runs the sessions (the host):

- Linux with GNU coreutils (or, when the host is the machine you are on, a Mac).
- `tmux`, `python3` and `claude` on the PATH of a login shell.
- `claude` logged in with `claude auth login` (a claude.ai login). Token login works but has no Remote Control.
- Onboarding finished, and the `~/runs` folder trusted: as that account, run `mkdir -p ~/runs && cd ~/runs && claude` once, finish the first-run screens, answer Yes to trusting the folder, and type `/exit`.

On the machine you type on:

- An ssh login to the host that needs no password: `ssh -o BatchMode=yes <host> true` must work.
- remote-session does not support a second Mac as an ssh host. A Mac can still run sessions on itself (host `local`).

## Point it at a host

Put the host's ssh name in `~/.config/remote-session/host`:

```bash
mkdir -p ~/.config/remote-session
echo my-host > ~/.config/remote-session/host
```

To run sessions on the machine you are on, with no ssh, write `local` in that file instead. `REMOTE_SESSION_HOST` in the environment wins over the file.

## A first run

Six commands: check the host, start a session, ask if it is idle, send it a message, read its screen, stop it. [docs/first-run.md](docs/first-run.md) shows each one with its real output.

## What it can do

`remote-session help` lists every command. The ones you will use most:

- `preflight` checks the host before a run that costs something.
- `start` begins a session. `--mode` is required, so nothing picks a permission mode for you.
- `send` gives a running session a message, and `idle` says whether it has finished.
- `screen` shows what the session shows, `approve` and `deny` answer a permission prompt, and `stop` ends it.
- `cloud` starts a Claude Code session on claude.ai/code from a folder on the host.
- `reload` sends `/reload-plugins` to idle sessions, and `list` shows what is running.

`start --with-plugin` is a deprecated alias. It only turns on a plugin the host has already installed, by merging the one named in `~/.config/remote-session/with-plugin` into the folder's `.claude/settings.local.json`. Install the plugin first with `claude plugin install <id>`.

[skills/remote-session/SKILL.md](skills/remote-session/SKILL.md) is the full contract: every option, every exit code and every refusal.

## Safety

- `start` and `preflight` use Claude Code's own default model unless you pass `--model` or set `REMOTE_SESSION_MODEL`. `cloud` refuses to start without `--model`.
- Remote Control stays off unless you pass `--remote-control`.
- `approve` answers "Yes" to a permission prompt, so use it only for a prompt you have read and agreed to.
- To report a security problem, read [SECURITY.md](SECURITY.md).

## Contributing and license

Issues and pull requests are welcome: [CONTRIBUTING.md](CONTRIBUTING.md) says how to run the tests.

remote-session is released under the Apache License 2.0 ([LICENSE](LICENSE)). What changed in each release: [CHANGELOG.md](./CHANGELOG.md), newest first.

neckbeard, by the same author, reads a plugin the way a stranger would. It read all of remote-session; [its report](docs/neckbeard-report.md) lists what the plugin adds to a session.
