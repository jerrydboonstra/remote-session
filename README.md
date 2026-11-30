<img src="assets/logo-light.png#gh-light-mode-only" alt="A pair of white 3D glasses with see-through red and blue gel lenses." width="240"><img src="assets/logo-dark.png#gh-dark-mode-only" alt="A pair of white 3D glasses with see-through red and blue gel lenses." width="240">

# remote-session

[![CI](https://github.com/jerrydboonstra/remote-session/actions/workflows/tests.yml/badge.svg)](https://github.com/jerrydboonstra/remote-session/actions/workflows/tests.yml) [![license: Apache-2.0](https://img.shields.io/badge/license-Apache--2.0-blue)](LICENSE) [![release](https://img.shields.io/github/v/release/jerrydboonstra/remote-session)](https://github.com/jerrydboonstra/remote-session/releases) [![CodeQL](https://github.com/jerrydboonstra/remote-session/actions/workflows/github-code-scanning/codeql/badge.svg)](https://github.com/jerrydboonstra/remote-session/actions/workflows/github-code-scanning/codeql) [![neckbeard: 0.5.26 · read in full](https://img.shields.io/badge/neckbeard-0.5.26%20%C2%B7%20read%20in%20full-brightgreen?logo=data%3Aimage%2Fsvg%2Bxml%3Bbase64%2CPHN2ZyB4bWxucz0iaHR0cDovL3d3dy53My5vcmcvMjAwMC9zdmciIHZpZXdCb3g9IjAgMCAyNCAyNCI%2BPG1hc2sgaWQ9Im0iPjxyZWN0IHdpZHRoPSIyNCIgaGVpZ2h0PSIyNCIgZmlsbD0iI2ZmZiIvPjxwYXRoIGQ9Ik02LjYgOC4yIDEwLjkgOS42IDEwLjYgMTAuNiA2LjMgOS4yWiBNMTcuNCA4LjIgMTMuMSA5LjYgMTMuNCAxMC42IDE3LjcgOS4yWiIgZmlsbD0iIzAwMCIvPjxyZWN0IHg9IjgiIHk9IjExLjEiIHdpZHRoPSIyLjIiIGhlaWdodD0iMS4xIiBmaWxsPSIjMDAwIi8%2BPHJlY3QgeD0iMTMuOCIgeT0iMTEuMSIgd2lkdGg9IjIuMiIgaGVpZ2h0PSIxLjEiIGZpbGw9IiMwMDAiLz48cGF0aCBkPSJNOS44IDE2LjIgQzExIDE1LjQgMTMgMTUuNCAxNC4yIDE2LjIgTDEzLjkgMTYuOSBDMTIuOCAxNi4zIDExLjIgMTYuMyAxMC4xIDE2LjlaIiBmaWxsPSIjMDAwIi8%2BPC9tYXNrPjxnIG1hc2s9InVybCgjbSkiIGZpbGw9IiNmZmYiPjxjaXJjbGUgY3g9IjciIGN5PSI3LjIiIHI9IjMuNCIvPjxjaXJjbGUgY3g9IjEwLjMiIGN5PSI0LjYiIHI9IjMuNCIvPjxjaXJjbGUgY3g9IjEzLjciIGN5PSI0LjYiIHI9IjMuNCIvPjxjaXJjbGUgY3g9IjE3IiBjeT0iNy4yIiByPSIzLjQiLz48ZWxsaXBzZSBjeD0iMTIiIGN5PSIxMC41IiByeD0iNi44IiByeT0iNi44Ii8%2BPHBhdGggZD0iTTQuNiAxMS41IEM0LjIgMTYgNS44IDE5LjYgOC4yIDIxLjQgTDkuNiAyMyAxMSAyMiAxMiAyMy42IDEzIDIyIDE0LjQgMjMgMTUuOCAyMS40IEMxOC4yIDE5LjYgMTkuOCAxNiAxOS40IDExLjUgWiIvPjwvZz48L3N2Zz4%3D)](docs/neckbeard-report.md)

**remote-session lets one Claude Code session start, message, watch and stop another on a second machine, over ssh.** The other session runs in tmux, so a long job keeps going while your laptop sleeps.

Use it for a long job, a review or a test run that should happen on a second computer.

What changed in each release: [CHANGELOG.md](CHANGELOG.md)

## Set up

Paste this into Claude Code (in the terminal, or in the Code tab of the Claude desktop app):

> Install the plugin remote-session from the marketplace jerrydboonstra/remote-session: run `claude plugin marketplace add jerrydboonstra/remote-session`, then `claude plugin install remote-session@remote-session`. Then ask me to type /reload-plugins and wait. After I have, run `REMOTE_SESSION_HOST=local remote-session preflight` (or the same with the host I mean to use) (it makes one small paid model call, on Haiku) and tell me in plain words what is missing and how to fix each item.

The host needs `tmux`, `python3` and a logged-in `claude`, version 2.1.296 or later (tested on 2.1.328). A remote host also needs an ssh login that asks for no password; `local`, the machine you are on, needs no ssh. [More setup](#more-setup) has the rest.

## Use it from your agent

**An agent can call every command in this plugin.** Five ways people use it:

- **A second opinion:** start a reviewer on another machine, send it a diff, and read its verdict.
- **Long jobs off the laptop:** start the job on a host, close the lid, and come back to the result.
- **A launcher for a program that runs many sessions:** it calls `start`, `send` and `idle` instead of driving tmux itself.
- **Clean, repeatable runs and evals:** each run starts a fresh session in a fresh folder, so no run inherits another's state.
- **Steering from anywhere:** `send`, `screen` and `approve` work from any shell, and `rc` turns on Remote Control for an idle session (Claude Code's way to steer a session from claude.ai or the phone app). `rc <name> on|off|state` takes the session's short name (`review-1`), not its tmux name. [The skill's Remote Control page](skills/remote-session/sections/remote-control.md) has the edge cases.

| Command | What it does |
|---|---|
| `preflight` | Checks the host before a run that costs something. It makes one small paid call itself, on Haiku unless you name a model. |
| `start` | Begins a session. `--mode` is required, so nothing picks a permission mode for you. |
| `send` | Gives a running session a message. |
| `idle` | Says whether the session has finished. |
| `screen` | Shows what the session shows. |
| `approve`, `deny` | Answer a permission prompt. |
| `stop` | Ends the session. |
| `cloud`, `reload`, `list` | `cloud` starts a Claude Code session on claude.ai/code from a folder on the host, `reload` sends `/reload-plugins` to idle sessions, and `list` shows what is running. |

**To test a plugin without installing it, start a session with `--plugin-dir PATH`.** PATH is an absolute folder or `.zip` on the host the session runs on. For that session it silently replaces an installed plugin of the same name.

`remote-session help` lists every command. [skills/remote-session/SKILL.md](skills/remote-session/SKILL.md) is the full contract: every option, exit code and refusal. [docs/integrating.md](docs/integrating.md) has the exit codes an agent reads, how to wait on a session, and a launcher example.

## How it works

**remote-session is two programs in one plugin.** One runs on your machine and the other is sent to the host each time, so no part of the plugin is installed there: the host needs only what [the setup page](docs/setup.md#what-the-host-needs) lists. [lib/README.md](lib/README.md) says what each file does.

<img src="assets/how-it-works-light.svg#gh-light-mode-only" alt="How it works. On your machine, bin/remote-session loads lib/caller-1-helpers.sh and then lib/caller-2-commands.sh, and joins lib/host-0-mod.sh, lib/host-1-helpers.sh, lib/host-2-screen.sh and lib/host-3-commands.sh into one script. The script is sent over ssh to the host, where bash runs it and drives tmux." width="400"><img src="assets/how-it-works-dark.svg#gh-dark-mode-only" alt="How it works. On your machine, bin/remote-session loads lib/caller-1-helpers.sh and then lib/caller-2-commands.sh, and joins lib/host-0-mod.sh, lib/host-1-helpers.sh, lib/host-2-screen.sh and lib/host-3-commands.sh into one script. The script is sent over ssh to the host, where bash runs it and drives tmux." width="400">

On Claude Code 2.1.287 or later, sessions that `start` makes also load a small mod that records what they are doing, and `idle` reads that before the events file and the screen. `REMOTE_SESSION_STATE_SOURCE=screen` on the host leaves it out. `idle <name> --why` says which source answered.

## Why not just ssh and tmux?

You could script it by hand. remote-session adds the parts that are tedious to get right:

- **A permission mode you choose, and a check before you spend:** `start` needs `--mode`, so nothing picks one for you, and `preflight` checks the host before a run that costs money (with one small paid call of its own, on Haiku unless you name a model).
- **Knowing when a session is done:** `idle` reads the session and prints one word (`idle`, `busy`, `permission` and more), with an exit code for each, so a script can wait on it.
- **One contract:** `start`, `send` and `stop` take the same arguments and give the same exit codes on any host.
- **Tests that run offline:** the test suite drives a fake `claude`, so it needs no network and makes no paid call.

## More setup

- [Install from a shell](docs/setup.md#install-from-a-shell) (the two commands, then /reload-plugins)
- [What the host needs](docs/setup.md#what-the-host-needs) (ssh with no password, Linux, tmux, python3, claude logged in, no Mac over ssh)
- [The runs folder](docs/setup.md#the-runs-folder) (first run and folder trust, or your own folder)
- [Point it at a host and check it](docs/setup.md#point-it-at-a-host-and-check-it) (the host file, then preflight)
- [Sessions on more than one tmux server](skills/remote-session/sections/setup.md): name each extra socket in the `tmux-socket-also` file

## Next steps

- [A first run](docs/first-run.md)
- [Use it by hand over ssh](docs/by-hand.md)
- [Remote Control in this plugin](skills/remote-session/sections/remote-control.md) and [Claude Code's Remote Control](https://code.claude.com/docs/en/remote-control)
- [Roadmap](docs/roadmap.md) (planned, not promised)

## Safety

- Every `preflight` makes one small paid call, on Haiku unless `--model` or `REMOTE_SESSION_MODEL` names another. `start` uses Claude Code's own default model unless you pass `--model` or set `REMOTE_SESSION_MODEL`. `cloud` refuses to start without `--model`.
- Remote Control stays off unless you pass `--remote-control`, and remote-session hands a session no secret value unless you pass `--secret SCOPE`: `claude` then runs under tackroom (a secrets tool, not public yet) on its host, and only the scope's name leaves your machine. The session can print or save the value and nothing is masked, so give it only what its work needs.
- On the host, remote-session keeps its state in `~/.local/state/remote-session`. `start` makes the start folder if missing, and `start` and `cloud` record trust for the session's folder in `~/.claude.json`. `stop` never deletes your work. [What it leaves and how to remove it](docs/cleanup.md).
- `approve` answers "Yes" to a permission prompt, so use it only for a prompt you have read and agreed to.
- To report a security problem, read [SECURITY.md](SECURITY.md).

## Contributing and license

Issues and pull requests are welcome: [CONTRIBUTING.md](CONTRIBUTING.md) says how to run the tests.

remote-session is released under the Apache License 2.0 ([LICENSE](LICENSE)).

neckbeard, by the same author, reads a plugin the way a stranger would. It read all of remote-session; [its report](docs/neckbeard-report.md) lists what the plugin adds to a session.

<p>
  <a href="https://github.com/jerrydboonstra/imagegen">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/jerrydboonstra/imagegen/imagegen-v0.3.0/docs/assets/built-with-imagegen-dark.svg">
      <img src="https://raw.githubusercontent.com/jerrydboonstra/imagegen/imagegen-v0.3.0/docs/assets/built-with-imagegen-light.svg" alt="Logo made with imagegen" width="148" height="48">
    </picture>
  </a>
</p>
