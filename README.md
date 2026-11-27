<img src="assets/logo-light.png#gh-light-mode-only" alt="A pair of white 3D glasses with see-through red and blue gel lenses, on a glossy white surface with a soft reflection." width="280"><img src="assets/logo-dark.png#gh-dark-mode-only" alt="A pair of white 3D glasses with see-through red and blue gel lenses, on a glossy black surface with a soft reflection." width="280">

# remote-session

[![CI](https://github.com/jerrydboonstra/remote-session/actions/workflows/tests.yml/badge.svg)](https://github.com/jerrydboonstra/remote-session/actions/workflows/tests.yml) [![license: Apache-2.0](https://img.shields.io/badge/license-Apache--2.0-blue)](LICENSE) [![release](https://img.shields.io/github/v/release/jerrydboonstra/remote-session)](https://github.com/jerrydboonstra/remote-session/releases) [![neckbeard: 0.5.25 · read in full](https://img.shields.io/badge/neckbeard-0.5.25%20%C2%B7%20read%20in%20full-brightgreen?logo=data%3Aimage%2Fsvg%2Bxml%3Bbase64%2CPHN2ZyB4bWxucz0iaHR0cDovL3d3dy53My5vcmcvMjAwMC9zdmciIHZpZXdCb3g9IjAgMCAyNCAyNCI%2BPG1hc2sgaWQ9Im0iPjxyZWN0IHdpZHRoPSIyNCIgaGVpZ2h0PSIyNCIgZmlsbD0iI2ZmZiIvPjxwYXRoIGQ9Ik02LjYgOC4yIDEwLjkgOS42IDEwLjYgMTAuNiA2LjMgOS4yWiBNMTcuNCA4LjIgMTMuMSA5LjYgMTMuNCAxMC42IDE3LjcgOS4yWiIgZmlsbD0iIzAwMCIvPjxyZWN0IHg9IjgiIHk9IjExLjEiIHdpZHRoPSIyLjIiIGhlaWdodD0iMS4xIiBmaWxsPSIjMDAwIi8%2BPHJlY3QgeD0iMTMuOCIgeT0iMTEuMSIgd2lkdGg9IjIuMiIgaGVpZ2h0PSIxLjEiIGZpbGw9IiMwMDAiLz48cGF0aCBkPSJNOS44IDE2LjIgQzExIDE1LjQgMTMgMTUuNCAxNC4yIDE2LjIgTDEzLjkgMTYuOSBDMTIuOCAxNi4zIDExLjIgMTYuMyAxMC4xIDE2LjlaIiBmaWxsPSIjMDAwIi8%2BPC9tYXNrPjxnIG1hc2s9InVybCgjbSkiIGZpbGw9IiNmZmYiPjxjaXJjbGUgY3g9IjciIGN5PSI3LjIiIHI9IjMuNCIvPjxjaXJjbGUgY3g9IjEwLjMiIGN5PSI0LjYiIHI9IjMuNCIvPjxjaXJjbGUgY3g9IjEzLjciIGN5PSI0LjYiIHI9IjMuNCIvPjxjaXJjbGUgY3g9IjE3IiBjeT0iNy4yIiByPSIzLjQiLz48ZWxsaXBzZSBjeD0iMTIiIGN5PSIxMC41IiByeD0iNi44IiByeT0iNi44Ii8%2BPHBhdGggZD0iTTQuNiAxMS41IEM0LjIgMTYgNS44IDE5LjYgOC4yIDIxLjQgTDkuNiAyMyAxMSAyMiAxMiAyMy42IDEzIDIyIDE0LjQgMjMgMTUuOCAyMS40IEMxOC4yIDE5LjYgMTkuOCAxNiAxOS40IDExLjUgWiIvPjwvZz48L3N2Zz4%3D)](docs/neckbeard-report.md)

**remote-session lets one Claude Code session start, message, watch and stop another on a second machine, over ssh.** The other session runs in tmux, so a long job keeps going while your laptop sleeps.

Use it for a long job, a review or a test run that should happen on a second computer.

What changed in each release: [CHANGELOG.md](CHANGELOG.md)

## Why not just ssh and tmux?

You could script it by hand. remote-session adds the parts that are tedious to get right:

- **A permission mode you choose, and a check before you spend:** `start` needs `--mode`, so nothing picks one for you, and `preflight` checks the host before a run that costs money (with one small paid call of its own, on Haiku unless you name a model).
- **Knowing when a session is done:** `idle` reads the session and prints one word (`idle`, `busy`, `permission` and more), with an exit code for each, so a script can wait on it.
- **One contract:** `start`, `send` and `stop` take the same arguments and give the same exit codes on any host.
- **Tests that run offline:** the test suite drives a fake `claude`, so it needs no network and makes no paid call.

## Install

Paste this into Claude Code (in the terminal, or in the Code tab of the Claude desktop app):

> Install the plugin remote-session from the marketplace jerrydboonstra/remote-session: run `claude plugin marketplace add jerrydboonstra/remote-session`, then `claude plugin install remote-session@remote-session`. Then tell me to type /reload-plugins. After that, run `REMOTE_SESSION_HOST=local remote-session preflight` (or the same with the host I mean to use) (it makes one small paid model call, on Haiku) and tell me in plain words what is missing and how to fix each item.

Or run these two lines in a shell:

```bash
claude plugin marketplace add jerrydboonstra/remote-session
claude plugin install remote-session@remote-session
```

Then type `/reload-plugins` in Claude Code. While the plugin is enabled, the `remote-session` command is on the PATH of the commands Claude Code runs. A plain terminal does not have it: ask Claude to run it, or type it after a `!`. It works in Claude Code only: claude.ai chat and Cowork refuse a plugin with a `bin/` folder.

## What you need

**remote-session runs over ssh: you need an ssh login to the host that asks for no password.** `ssh -o BatchMode=yes <host> true` must work. (To run sessions on the machine you are on, use the host `local` and skip ssh.)

On the machine that runs the sessions (the host):

- Linux with GNU coreutils (or, when the host is the machine you are on, a Mac).
- `tmux`, `python3` and `claude` on the PATH of a login shell.
- `claude` logged in with `claude auth login` (a claude.ai login). Token login works but has no Remote Control.
- Onboarding finished, and the `~/runs` folder trusted: as that account, run `mkdir -p ~/runs && cd ~/runs && claude` once, finish the first-run screens, answer Yes to trusting the folder, and type `/exit`.

On the machine you type on:

- `bash` 3.2 or newer (a Mac's stock bash works) and `ssh`. With the host `local` it also needs `tmux` and `python3`, and `start --settings` needs `python3` on both machines.
- remote-session does not support a Mac as an ssh host. It does not check for one, so `preflight` can pass and a command can still fail on a Mac's missing GNU tools. A Mac can run sessions on itself (host `local`).

## Point it at a host

The host is `user@host`, or a name from your `~/.ssh/config`. Put it in `~/.config/remote-session/host`:

```bash
mkdir -p ~/.config/remote-session
echo my-host > ~/.config/remote-session/host
```

To run sessions on the machine you are on, with no ssh, write `local` in that file instead. `REMOTE_SESSION_HOST` in the environment wins over the file.

## Check your host

`preflight` checks tmux, `python3`, the standard tools, `claude`, the login, onboarding, folder trust and that a model answers. Every `preflight` makes one small paid call for that last check, on Haiku unless `--model` or `REMOTE_SESSION_MODEL` names another. If the account has no Haiku, that line fails: name a model it has. Run it before a first run, and before any run that costs something:

```
$ remote-session preflight --model haiku
preflight on my-host
  ok    tmux 3.6
  ok    python3
  ok    claude 2.1.327 (Claude Code)
  ok    logged in, claude.ai
  ok    onboarding done
  ok    folder trust accepted for ~/runs
  ok    model haiku answers
```

If a line says FAIL, fix that first: "What you need" above says how.

## A first run

**Run these commands in a Claude Code session with the plugin enabled.**

- **How to run them:** ask Claude to run them, or type each one after the `!` prefix. Each command runs in a fresh shell, so an `export` would be lost.
- **What they change:** this run switches the host to `local` (this machine, no ssh) and uses a tmux socket named `firstrun`, both set in two files. They replace the host you set above and any socket you set.
- **Before you start:** copy those two files aside if they exist, and put them back when you finish.

Set the two files:

```bash
mkdir -p ~/.config/remote-session
echo local > ~/.config/remote-session/host
echo firstrun > ~/.config/remote-session/tmux-socket
```

Start a session with a first message. `--mode` is required, and `auto` lets the session work without stopping at each permission prompt. Pick `default` instead when you want each permission prompt to wait for you:

```
$ remote-session start firstrun firstrun --mode auto --model haiku hello
started firstrun in ~/runs/firstrun (haiku, ⏵⏵ auto mode on)
sent the prompt
```

On a host where `tests/live.sh` hasn't passed on that host's Claude Code version, `start` also prints a `started anyway` warning before `sent the prompt`. The session did start. Running the check it names is optional, and `tests/live.sh` makes paid calls.

The first `firstrun` is the session's name. The second is its folder, under `~/runs`.

Send it a message, ask whether it has finished, and read its screen (only the end of it is shown here). While Claude works, `idle` prints `busy` and exits 1, so a script polls it; [docs/integrating.md](docs/integrating.md) has the loop:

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

Clean up. `stop` ended the session. Remove the folder, end the tmux server on the `firstrun` socket if it is still up, and remove the two files (or put your own back):

```bash
rm -r ~/runs/firstrun
tmux -L firstrun kill-server 2>/dev/null || true
rm ~/.config/remote-session/host ~/.config/remote-session/tmux-socket
```

[docs/first-run.md](docs/first-run.md) has the full output.

## Use it over ssh

To run sessions on another machine, point remote-session at it (see "Point it at a host") and walk the same steps. No part of the plugin is installed on the host: the script travels over ssh, and the host needs only what "What you need" lists.

```bash
echo my-host > ~/.config/remote-session/host
remote-session preflight
remote-session start review-1 review-1 --mode auto "Say hello."
remote-session idle review-1
remote-session send review-1 "Reply with the single word done."
remote-session stop review-1
```

To look in by hand while a session runs, attach read-only on the host: `ssh -t my-host tmux attach -r -t rs-review-1`. If you set a tmux socket, add `-L <socket>` after `tmux`.

## Use it from your agent

An agent can call every command in this plugin. Five ways people use it:

- **A second opinion:** start a reviewer on another machine, send it a diff, and read its verdict.
- **Long jobs off the laptop:** start the job on a host, close the lid, and come back to the result.
- **A launcher for a program that runs many sessions:** it calls `start`, `send` and `idle` instead of driving tmux itself.
- **Clean, repeatable runs and evals:** each run starts a fresh session in a fresh folder, so no run inherits another's state.
- **Steering from anywhere:** `send`, `screen` and `approve` work from any shell, and `rc` turns on Remote Control for an idle session (Claude Code's way to steer a session from claude.ai or the phone app). `rc <name> on|off|state` takes the session's short name (`review-1`), not its tmux name. [The skill's Remote Control page](skills/remote-session/sections/remote-control.md) has the edge cases.

[docs/integrating.md](docs/integrating.md) lists the commands an agent calls, their exit codes, how to wait on a session, and a launcher example.

## What it can do

`remote-session help` lists every command. The ones you will use most:

- `preflight` checks the host before a run that costs something, and makes one small paid call itself, on Haiku unless you name a model.
- `start` begins a session. `--mode` is required, so nothing picks a permission mode for you.
- `send` gives a running session a message, and `idle` says whether it has finished.
- `screen` shows what the session shows, `approve` and `deny` answer a permission prompt, and `stop` ends it.
- `cloud` starts a Claude Code session on claude.ai/code from a folder on the host.
- `reload` sends `/reload-plugins` to idle sessions, and `list` shows what is running.

[skills/remote-session/SKILL.md](skills/remote-session/SKILL.md) is the full contract: every option, every exit code and every refusal.

## How it works

**remote-session is two programs in one plugin.** One runs on your machine and the other is sent to the host each time, so no part of the plugin is installed there: the host needs only what [What you need](#what-you-need) lists.

```mermaid
flowchart LR
  subgraph local["Your machine"]
    entry["bin/remote-session"]
    c1["lib/caller-1-helpers.sh"]
    c2["lib/caller-2-commands.sh"]
    h1["lib/host-1-helpers.sh"]
    h2["lib/host-2-screen.sh"]
    h3["lib/host-3-commands.sh"]
    script["one script"]
    entry --> c1 --> c2
    entry --> h1 & h2 & h3
    h1 & h2 & h3 --> script
  end
  subgraph host["Host"]
    run["bash runs the script and drives tmux"]
  end
  script -->|"sent over ssh"| run
```

- **The entry:** `bin/remote-session` answers `--help`, `--version` and `capabilities` (and `-h`, `help` and `version`) on its own, before it reads `lib/`.
- **Caller parts:** `caller-*.sh` run on your machine. `caller-1-helpers.sh` checks names and sends the script over ssh. `caller-2-commands.sh` holds one branch per command.
- **Host parts:** `host-*.sh` run on the host. The entry joins them into one script, which `remote()` sends, so the host never needs `lib/`.
- **The numbers:** the entry sources the caller parts in name order and joins the host parts in name order.

[lib/README.md](lib/README.md) has the detail.

## Safety

- Every `preflight` makes one small paid call, on Haiku unless `--model` or `REMOTE_SESSION_MODEL` names another. `start` uses Claude Code's own default model unless you pass `--model` or set `REMOTE_SESSION_MODEL`. `cloud` refuses to start without `--model`.
- Remote Control stays off unless you pass `--remote-control`.
- `start` writes the host's `~/.claude.json` to accept folder trust for the start folder, and each session's records (events, state) live under `~/.local/state/remote-session` on the host.
- `approve` answers "Yes" to a permission prompt, so use it only for a prompt you have read and agreed to.
- To report a security problem, read [SECURITY.md](SECURITY.md).

## Contributing and license

Issues and pull requests are welcome: [CONTRIBUTING.md](CONTRIBUTING.md) says how to run the tests.

remote-session is released under the Apache License 2.0 ([LICENSE](LICENSE)).

neckbeard, by the same author, reads a plugin the way a stranger would. It read all of remote-session; [its report](docs/neckbeard-report.md) lists what the plugin adds to a session.

Logo made with [imagegen](https://github.com/jerrydboonstra/imagegen).
