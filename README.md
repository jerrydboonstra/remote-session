<picture><source media="(prefers-color-scheme: dark)" srcset="assets/logo-dark.png"><source media="(prefers-color-scheme: light)" srcset="assets/logo-light.png"><img src="assets/logo.png" alt="A pair of white 3D glasses with see-through red and blue gel lenses, on a glossy black surface with a soft reflection." width="280"></picture>

# remote-session

[![CI](https://github.com/jerrydboonstra/remote-session/actions/workflows/tests.yml/badge.svg)](https://github.com/jerrydboonstra/remote-session/actions/workflows/tests.yml) [![license: Apache-2.0](https://img.shields.io/badge/license-Apache--2.0-blue)](LICENSE) [![release](https://img.shields.io/github/v/release/jerrydboonstra/remote-session)](https://github.com/jerrydboonstra/remote-session/releases) [![neckbeard: 0.5.18 · read in full](https://img.shields.io/badge/neckbeard-0.5.18%20%C2%B7%20read%20in%20full-brightgreen?logo=data%3Aimage%2Fsvg%2Bxml%3Bbase64%2CPHN2ZyB4bWxucz0iaHR0cDovL3d3dy53My5vcmcvMjAwMC9zdmciIHZpZXdCb3g9IjAgMCAyNCAyNCI%2BPG1hc2sgaWQ9Im0iPjxyZWN0IHdpZHRoPSIyNCIgaGVpZ2h0PSIyNCIgZmlsbD0iI2ZmZiIvPjxwYXRoIGQ9Ik02LjYgOC4yIDEwLjkgOS42IDEwLjYgMTAuNiA2LjMgOS4yWiBNMTcuNCA4LjIgMTMuMSA5LjYgMTMuNCAxMC42IDE3LjcgOS4yWiIgZmlsbD0iIzAwMCIvPjxyZWN0IHg9IjgiIHk9IjExLjEiIHdpZHRoPSIyLjIiIGhlaWdodD0iMS4xIiBmaWxsPSIjMDAwIi8%2BPHJlY3QgeD0iMTMuOCIgeT0iMTEuMSIgd2lkdGg9IjIuMiIgaGVpZ2h0PSIxLjEiIGZpbGw9IiMwMDAiLz48cGF0aCBkPSJNOS44IDE2LjIgQzExIDE1LjQgMTMgMTUuNCAxNC4yIDE2LjIgTDEzLjkgMTYuOSBDMTIuOCAxNi4zIDExLjIgMTYuMyAxMC4xIDE2LjlaIiBmaWxsPSIjMDAwIi8%2BPC9tYXNrPjxnIG1hc2s9InVybCgjbSkiIGZpbGw9IiNmZmYiPjxjaXJjbGUgY3g9IjciIGN5PSI3LjIiIHI9IjMuNCIvPjxjaXJjbGUgY3g9IjEwLjMiIGN5PSI0LjYiIHI9IjMuNCIvPjxjaXJjbGUgY3g9IjEzLjciIGN5PSI0LjYiIHI9IjMuNCIvPjxjaXJjbGUgY3g9IjE3IiBjeT0iNy4yIiByPSIzLjQiLz48ZWxsaXBzZSBjeD0iMTIiIGN5PSIxMC41IiByeD0iNi44IiByeT0iNi44Ii8%2BPHBhdGggZD0iTTQuNiAxMS41IEM0LjIgMTYgNS44IDE5LjYgOC4yIDIxLjQgTDkuNiAyMyAxMSAyMiAxMiAyMy42IDEzIDIyIDE0LjQgMjMgMTUuOCAyMS40IEMxOC4yIDE5LjYgMTkuOCAxNiAxOS40IDExLjUgWiIvPjwvZz48L3N2Zz4%3D)](docs/neckbeard-report.md)

**remote-session lets one Claude Code session start, message, watch and stop another on a second machine.** The other session runs in tmux, so a long job keeps going while your laptop sleeps.

Use it for a long job, a review or a test run that should happen on a second computer.

What changed in each release: [CHANGELOG.md](CHANGELOG.md)

## Install

Paste this into Claude Code (in the terminal, or in the Code tab of the Claude desktop app):

> Install the plugin remote-session from the marketplace jerrydboonstra/remote-session: run `claude plugin marketplace add jerrydboonstra/remote-session`, then `claude plugin install remote-session@remote-session`. Then tell me to type /reload-plugins. After that, run `REMOTE_SESSION_HOST=local remote-session preflight` (or the same with the host I mean to use) and tell me in plain words what is missing and how to fix each item.

Or run these two lines in a shell:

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

## Check your host

`preflight` checks tmux, `claude`, the login, onboarding and folder trust. With `--model` it also checks that the model answers, which makes one small paid call. Run it before a first run, and before any run that costs something:

```
$ remote-session preflight --model haiku
preflight on local
  ok    tmux 3.6
  ok    claude 2.1.327 (Claude Code)
  ok    logged in, claude.ai
  ok    onboarding done
  ok    folder trust accepted for ~/runs
  ok    model haiku answers
```

If a line says FAIL, fix that first: "What you need" above says how.

## A first run

Run these commands in a Claude Code session with the plugin enabled: ask Claude to run them, or type each one after the `!` prefix. Each command runs in a fresh shell, so an `export` would be lost. This run uses this machine as the host and keeps its settings in two files. They replace any host and socket you set there, so copy them aside first if they exist:

```bash
mkdir -p ~/.config/remote-session
echo local > ~/.config/remote-session/host
echo firstrun > ~/.config/remote-session/tmux-socket
```

Start a session with a first message. `--mode` is required, and `auto` lets the session work without stopping at each permission prompt:

```
$ remote-session start firstrun firstrun --mode auto --model haiku hello
started firstrun in ~/runs/firstrun (haiku, ⏵⏵ auto mode on)
sent the prompt
```

Send it a message, ask whether it has finished, and read its screen (only the end of it is shown here):

```
$ remote-session send firstrun "Reply with the single word done."
sent
$ remote-session idle firstrun
idle
$ remote-session screen firstrun --lines 8
● done

✻ Sautéed for 1s · done 9:10 PM
```

Stop it:

```
$ remote-session stop firstrun
stopped firstrun (claude exited)
```

[docs/first-run.md](docs/first-run.md) has the full output and the cleanup that removes the two files.

## Use it from your agent

An agent can call every command in this plugin. Five ways people use it:

- **A second opinion:** start a reviewer on another machine, send it a diff, and read its verdict.
- **Long jobs off the laptop:** start the job on a host, close the lid, and come back to the result.
- **A launcher for a program that runs many sessions:** it calls `start`, `send` and `idle` instead of driving tmux itself.
- **Clean, repeatable runs and evals:** each run starts a fresh session in a fresh folder, so no run inherits another's state.
- **Steering from anywhere:** `send`, `screen` and `approve` work from any shell, and `rc` turns on Remote Control for an idle session (Claude Code's way to steer a session from claude.ai or the phone app). `rc <name> on|off|state` takes the session's short name (`t-vernon`), not its tmux name (`rs-t-vernon`). It also works when the Remote Control menu is already open (an open menu means on). When the banner has scrolled away, `rc state` reads the state `remote-session` last set, and says so; with no screen line `rc off` never trusts that record: it always asks `/remote-control`, works out from the reply whether it was on or off, and ends off. A switch made by hand in the session is not recorded.

[docs/integrating.md](docs/integrating.md) lists the commands an agent calls, their exit codes, how to wait on a session, and a launcher example.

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

Logo made with [imagegen](https://github.com/jerrydboonstra/imagegen).
