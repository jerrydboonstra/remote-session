<a href="https://jerryboonstra.com/readme/remote-session/logo-light-v1.png#gh-light-mode-only"><img src="https://jerryboonstra.com/readme/remote-session/logo-light-v1.png" alt="A pair of white 3D glasses with see-through red and blue gel lenses." width="240"></a><a href="https://jerryboonstra.com/readme/remote-session/logo-dark-v1.png#gh-dark-mode-only"><img src="https://jerryboonstra.com/readme/remote-session/logo-dark-v1.png" alt="A pair of white 3D glasses with see-through red and blue gel lenses." width="240"></a>

# remote-session

[![release](https://img.shields.io/github/v/release/jerrydboonstra/remote-session)](https://github.com/jerrydboonstra/remote-session/releases) [![license: Apache-2.0](https://img.shields.io/badge/license-Apache--2.0-blue)](LICENSE) [![CI](https://github.com/jerrydboonstra/remote-session/actions/workflows/tests.yml/badge.svg)](https://github.com/jerrydboonstra/remote-session/actions/workflows/tests.yml) [![CodeQL](https://github.com/jerrydboonstra/remote-session/actions/workflows/github-code-scanning/codeql/badge.svg)](https://github.com/jerrydboonstra/remote-session/actions/workflows/github-code-scanning/codeql) [![neckbeard report](https://img.shields.io/badge/neckbeard-report-blue?logo=data%3Aimage%2Fsvg%2Bxml%3Bbase64%2CPHN2ZyB4bWxucz0iaHR0cDovL3d3dy53My5vcmcvMjAwMC9zdmciIHZpZXdCb3g9IjAgMCAyNCAyNCI%2BPG1hc2sgaWQ9Im0iPjxyZWN0IHdpZHRoPSIyNCIgaGVpZ2h0PSIyNCIgZmlsbD0iI2ZmZiIvPjxwYXRoIGQ9Ik02LjYgOC4yIDEwLjkgOS42IDEwLjYgMTAuNiA2LjMgOS4yWiBNMTcuNCA4LjIgMTMuMSA5LjYgMTMuNCAxMC42IDE3LjcgOS4yWiIgZmlsbD0iIzAwMCIvPjxyZWN0IHg9IjgiIHk9IjExLjEiIHdpZHRoPSIyLjIiIGhlaWdodD0iMS4xIiBmaWxsPSIjMDAwIi8%2BPHJlY3QgeD0iMTMuOCIgeT0iMTEuMSIgd2lkdGg9IjIuMiIgaGVpZ2h0PSIxLjEiIGZpbGw9IiMwMDAiLz48cGF0aCBkPSJNOS44IDE2LjIgQzExIDE1LjQgMTMgMTUuNCAxNC4yIDE2LjIgTDEzLjkgMTYuOSBDMTIuOCAxNi4zIDExLjIgMTYuMyAxMC4xIDE2LjlaIiBmaWxsPSIjMDAwIi8%2BPC9tYXNrPjxnIG1hc2s9InVybCgjbSkiIGZpbGw9IiNmZmYiPjxjaXJjbGUgY3g9IjciIGN5PSI3LjIiIHI9IjMuNCIvPjxjaXJjbGUgY3g9IjEwLjMiIGN5PSI0LjYiIHI9IjMuNCIvPjxjaXJjbGUgY3g9IjEzLjciIGN5PSI0LjYiIHI9IjMuNCIvPjxjaXJjbGUgY3g9IjE3IiBjeT0iNy4yIiByPSIzLjQiLz48ZWxsaXBzZSBjeD0iMTIiIGN5PSIxMC41IiByeD0iNi44IiByeT0iNi44Ii8%2BPHBhdGggZD0iTTQuNiAxMS41IEM0LjIgMTYgNS44IDE5LjYgOC4yIDIxLjQgTDkuNiAyMyAxMSAyMiAxMiAyMy42IDEzIDIyIDE0LjQgMjMgMTUuOCAyMS40IEMxOC4yIDE5LjYgMTkuOCAxNiAxOS40IDExLjUgWiIvPjwvZz48L3N2Zz4%3D)](docs/neckbeard-report.md)

**remote-session is a Claude Code plugin that starts Claude Code or Codex sessions on your own machines, and Claude Code sessions in the cloud.**

**Let one agent run the others.** It starts sessions, sends them work, sees which are idle or stuck, and stops them. Use it to have a second session review your work, or for long jobs, tests and repeatable evals. We run our own work on it, about a dozen sessions at a time.

We think a session that didn't write the work checks it better than the one that did. One on another platform is better still, because it doesn't share the first one's habits. That is why Codex is here. In one real run, Codex reviewed a six-file change in under three minutes and found a real bug. It missed three smaller faults that our own review found.

- **Your own machines:** Claude Code runs in tmux, locally or over ssh. Your laptop can sleep while a job runs on another host.
- **Codex, on the same machines:** `idle` reads its screen to tell you when it is done.
- **The cloud:** `cloud` starts a claude.ai/code session on Anthropic's machines, so none of yours has to stay awake. It takes messages by name and reports by pushing to git; `cloud --replies` lets `reply` read it.

## Set up

Paste this into Claude Code (terminal, or the Code tab of the Claude desktop app):

> Install the plugin remote-session from the marketplace jerrydboonstra/remote-session: run `claude plugin marketplace add jerrydboonstra/remote-session`, then `claude plugin install remote-session@remote-session`. Then ask me to type /reload-plugins and wait. After I have, run `REMOTE_SESSION_HOST=local remote-session preflight` (or use the host I mean to use; it makes one small paid call on Haiku) and tell me in plain words what is missing and how to fix each item.

The host needs `tmux`, `python3` and a logged-in `claude`, 2.1.296 or later (tested on 2.1.346). A remote host must run Linux with passwordless ssh; `local` runs on Linux or a Mac with no ssh. [More setup](#more-setup) has the rest.

## Use it from your agent

**An agent can call every command in this plugin.** For example, have Codex review a branch:

```bash
remote-session start review-1 my-project --cli codex --mode auto \
  "Review git diff main...my-branch. Change no file except review.md. Write each finding there with its file and line, then a last line: VERDICT: ACCEPT or VERDICT: SEND BACK."
```

`my-project` is the project's folder under `~/runs` on the host; a full path under the home folder works too. `start` returns once the task is sent. Codex writes `review.md` in the project folder on the host. When it ends in a verdict, read it and run `remote-session stop review-1`.

The commands, in the order you use them:

- **Check first:** `preflight` checks the host for Claude Code and shows a known login end date. It makes one small paid call, on Haiku unless you name a model. `preflight --cli codex` checks Codex without a model call. `login <name> claude|codex` starts that provider's sign-in on the host and prints the address to open, and for Codex a code.
  - **Plan use:** `usage` prints the Claude plan's 5-hour and weekly use and when each resets, as last recorded by a session started here (`--json` for a script). It needs a Claude subscription and one finished turn on the host.
- **Start:** `start` begins a host session. It requires `--mode`, so nothing picks a permission mode for you. `cloud` begins a cloud session from a host folder.
- **Talk to it:** `send` messages a session. `approve` and `deny` answer a permission prompt. `rc` switches [Remote Control](skills/remote-session/sections/remote-control.md), for claude.ai or the phone app.
- **Watch it:** `idle` says if a session is idle, busy, waiting for permission or stuck. `screen` shows its screen, and `list` shows what is running. `reply` prints a Claude session's answer to your last message once its turn has ended; a cloud session needs `cloud --replies`.
- **Finish:** `stop` ends a host session. For a cloud session it only forgets the record; the session runs until you archive it on claude.ai.

`remote-session help` lists every command. [SKILL.md](skills/remote-session/SKILL.md) is the full contract, and [integrating.md](docs/integrating.md) covers exit codes, waiting and a launcher example.

## Features

- **Git worktrees** ([start-options.md](skills/remote-session/sections/start-options.md), [cleanup.md](docs/cleanup.md)):
  - `start --workspace provider-worktree` runs a session in its own worktree of a base clone in the host's `bases` file. `workspace <name> <main>` prints that path.
  - `clean <dir>` removes it, and refuses while its session runs or work is uncommitted, untracked or unpushed.
- **One-session settings and plugins** ([start-options.md](skills/remote-session/sections/start-options.md)):
  - `--settings FILE|JSON` adds your hooks and permissions to one session and leaves global settings alone.
  - `--allow RULE` (like `Bash(make test)`) pre-approves a tool, and `--agent NAME` runs a named agent.
  - `--plugin-dir PATH` (absolute folder or `.zip` on the host) tests a plugin without installing it. It silently replaces one of the same name, unless a managed `enabledPlugins` lock wins.
- **Opening prompts, stdin and queuing:** `start ... <prompt>` sends an opening prompt. Pass `-` to `start` or `send` to read stdin without shell quoting. `send` queues text for a busy session, Claude or Codex ([integrating.md](docs/integrating.md)).
- **Stuck states and `clear`** ([integrating.md](docs/integrating.md), [session-details.md](skills/remote-session/sections/session-details.md)):
  - `idle` gives each state its own exit code: a draft left in the box, a usage limit, an open menu, a question Claude waits on, an exited or missing session.
  - `clear <name> --older-than S` empties a draft unchanged for `S` whole seconds. `--save F` keeps a private copy on your machine.
- **Codex sessions:** `start`, `send`, `idle`, `screen`, `list` and `stop` work. `send` accepts plain text and checks the screen: an idle session gets it, a busy one queues it for its next turn. Very fast answers or drafts taller than the screen can leave delivery unconfirmed: read `screen` before sending again. The host needs Codex installed and signed in ([options](skills/remote-session/sections/start-options.md#codex-starts)).
  - **Hand-started Codex:** use `start --cli codex`. When the launcher finds Codex and no Claude process in an unmarked window, `idle` and `send` exit 5 with a restart instruction, `list` shows `codex?`, and `screen` reads the pane. `list` also shows sessions this tool didn't start, as `<tmux name> hand-started claude` or `hand-started codex` ([integrating.md](docs/integrating.md)); `stop` and `send` ignore them.
- **Cloud sessions** ([cloud.md](skills/remote-session/sections/cloud.md)):
  - No reply by default: watch git for pushes, then follow up with `send`. With `cloud --replies`, `reply <name>` prints the answer from the branch `remote-session-replies` (a session can forget to push; anyone with access to the repo can see its replies).
  - `idle`, `approve`, `deny` and `screen` refuse cloud names (exit 5).
  - A host with no GitHub login clones a private repo from a reachable copy with `--clone <URL> --github <GitHub URL>`.
  - `never-github` blocks listed repos, origins or root commits.

## How it works

**remote-session is two programs in one plugin.** One runs on your machine and sends the host script to the host on every command, so you install nothing there ahead of time (`start` loads each Claude session's hooks and status mod). The host needs only what [the setup page](docs/setup.md#what-the-host-needs) lists. [lib/README.md](lib/README.md) describes each file.

<a href="https://jerryboonstra.com/readme/remote-session/how-it-works-light-v2.svg#gh-light-mode-only"><img src="https://jerryboonstra.com/readme/remote-session/how-it-works-light-v2.svg" alt="How it works. On your machine, bin/remote-session loads lib/caller-1-helpers.sh and then lib/caller-2-commands.sh, and joins lib/host-0-mod.sh, lib/host-1-helpers.sh, lib/host-2-cloud.sh, lib/host-2-codex.sh, lib/host-2-hand.sh, lib/host-2-screen.sh and lib/host-3-commands.sh into one script. It sends the script over ssh (or runs it on local), and bash drives tmux." width="400"></a><a href="https://jerryboonstra.com/readme/remote-session/how-it-works-dark-v2.svg#gh-dark-mode-only"><img src="https://jerryboonstra.com/readme/remote-session/how-it-works-dark-v2.svg" alt="How it works. On your machine, bin/remote-session loads lib/caller-1-helpers.sh and then lib/caller-2-commands.sh, and joins lib/host-0-mod.sh, lib/host-1-helpers.sh, lib/host-2-cloud.sh, lib/host-2-codex.sh, lib/host-2-hand.sh, lib/host-2-screen.sh and lib/host-3-commands.sh into one script. It sends the script over ssh (or runs it on local), and bash drives tmux." width="400"></a>

`start` loads a small mod into each Claude session to record its state, and `idle` reads it before the events file and screen. Set `REMOTE_SESSION_STATE_SOURCE=screen` on the host to skip it; `idle <name> --why` names which source answered.

## Why not just ssh and tmux?

You could script it by hand. remote-session handles these parts:

- **A chosen permission mode and a preflight check:** `start` requires `--mode`, and `preflight` checks the host before a paid run.
- **Knowing why a session stopped:** `idle` separates `idle`, `busy`, `permission` and stuck states (`typed`, `dialog`, `question`, `limit`, `exited`, `missing`) by exit code, and `clear` removes stale drafts.
- **One contract:** host sessions use the same arguments and exit codes for `start`, `send` and `stop` on any supported host (Linux over ssh or `local`).
- **Clean failed starts:** a failed `start` stops any session it made and ends stderr with `start-left: none|running|unknown`, except a usage error (exit 64). Set `REMOTE_SESSION_START_WAIT` (10 to 900 seconds, default 180) to change how long `start` waits for a prompt.
- **Tests that run offline:** the test suite drives a fake `claude`, so it needs no network and makes no paid call.

## More setup

- [Install from a shell](docs/setup.md#install-from-a-shell) (the two commands, then /reload-plugins)
- [What the host needs](docs/setup.md#what-the-host-needs) (ssh with no password, Linux, tmux, python3, claude logged in, no Mac over ssh)
- [The runs folder](docs/setup.md#the-runs-folder) (first run and folder trust, or the `runs` file)
- [Point it at a host and check it](docs/setup.md#point-it-at-a-host-and-check-it) (the host file, then preflight)
- [Sessions on more than one tmux server](skills/remote-session/sections/setup.md): name each extra socket in the `tmux-socket-also` file

## Next steps

- [A first run](docs/first-run.md)
- [Use it by hand over ssh](docs/by-hand.md)
- [Remote Control in this plugin](skills/remote-session/sections/remote-control.md) and [Claude Code's Remote Control](https://code.claude.com/docs/en/remote-control)
- [Roadmap](docs/roadmap.md) (planned, not promised)

## Safety

- Every Claude `preflight` makes one small paid call, on Haiku unless `--model` or `REMOTE_SESSION_MODEL` names another. `preflight --cli codex` makes no model call. `start` without `--cli codex` uses Claude Code's default model unless you set one. `cloud` requires `--model`.
- Remote Control stays off unless you pass `--remote-control`. With `--secret SCOPE`, `claude` runs under [tackroom](https://github.com/jerrydboonstra/tackroom) (a secrets tool) on the host; only the scope name leaves your machine. The session can print or save values and nothing is masked, so pass only what it needs.
- On the host, remote-session stores state in `~/.local/state/remote-session`. Claude `start` and `cloud` record trust for the session's folder in `~/.claude.json`, so a repository's own hooks can run there without a question, in a git worktree too: start only in a repository you trust. For a worktree, a main checkout in the host's `trusted-repos` file is trusted as well, and its allow rules then apply in every worktree of it. `stop` never deletes your work, but killing `claude` writes `<name>.last-screen`, which can hold printed secrets. [What it leaves and how to remove it](docs/cleanup.md).
- `approve` answers "Yes" to a permission prompt; use it only for prompts you read and agreed to, or pass `--expect TEXT`, the whole command, to check it against the open prompt. `approve` and `deny` press no key on a question Claude asked, even when its first option reads "1. Yes". The check runs just before the key, and the screen can still change in between.
- To report a security problem, read [SECURITY.md](SECURITY.md).

## Contributing and license

Issues and pull requests are welcome: [CONTRIBUTING.md](CONTRIBUTING.md) says how to run the tests.

remote-session uses the Apache License 2.0 ([LICENSE](LICENSE)). What changed in each release: [CHANGELOG.md](CHANGELOG.md).

neckbeard, by the same author, reports what a plugin adds to a session. [Its report](docs/neckbeard-report.md) covers remote-session version 0.9.0 in full.

<p>
  <a href="https://github.com/jerrydboonstra/imagegen">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://jerryboonstra.com/readme/imagegen/built-with-imagegen-dark-v1.svg">
      <img src="https://jerryboonstra.com/readme/imagegen/built-with-imagegen-light-v1.svg" alt="Logo made with imagegen" width="148" height="48">
    </picture>
  </a>
</p>
