# Setting up remote-session

This page has the steps by hand, and what the host needs.

## Install from a shell

The quickest way is to paste the prompt under [Set up in the README](../README.md#set-up).

Or run these two lines in a shell, then type `/reload-plugins` in Claude Code:

```bash
claude plugin marketplace add jerrydboonstra/remote-session
claude plugin install remote-session@remote-session
```

**Where the command works:** while the plugin is enabled, `remote-session` is on the PATH of the commands Claude Code runs. A plain terminal does not have it: ask Claude to run it, or type it after a `!`. It works in Claude Code only: claude.ai chat and Cowork refuse a plugin with a `bin/` folder.

## What the host needs

**remote-session runs over ssh: you need an ssh login to the host that asks for no password.** `ssh -o BatchMode=yes <host> true` must work. (To run sessions on the machine you are on, use the host `local` and skip ssh.)

- **Host system:** Linux with GNU coreutils (or, when the host is the machine you are on, a Mac).
- **Host tools:** `tmux`, `python3` and the chosen CLI (`claude` or `codex`) on the PATH of a login shell. `start --secret` also needs [tackroom](https://github.com/jerrydboonstra/tackroom) (a secrets tool) there. `cloud`, `workspace`, `start --workspace` and `clean` also need `git`.
- **Claude Code version:** the host's `claude` must be 2.1.296 or later: `stop`'s interrupt handling was written against that version, and older ones aren't supported. The tested version is 2.1.346. `claude --version` prints yours, and `preflight` fails below 2.1.296.
- **Host login:** `claude` logged in with `claude auth login` (a claude.ai login). Token login works but has no Remote Control. On a host you can't type into, `remote-session login <name> claude` (or `codex`) starts the sign-in there and prints the address to open ([how](../skills/remote-session/sections/setup.md)).
- **Your machine:** `bash` 3.2 or newer (a Mac's stock bash works) and `ssh`. `reply` for a `--replies` cloud session needs `git` here and read access to the repo. With the host `local` it also needs `tmux` and `python3`, and `start --settings` needs `python3` on both machines.
- **No Mac over ssh:** remote-session does not support a Mac as an ssh host. It does not check for one, so `preflight` can pass and a command can still fail on a Mac's missing GNU tools. A Mac can run sessions on itself (host `local`).

For `start --cli codex`, install and sign in to Codex on the host, with `codex` on the login shell's PATH (screen contracts tested on 0.169.0 and 0.174.0). `preflight --cli codex` checks its version and login without a model call; Codex starts use Codex's own model defaults and [launch-only folder trust](../skills/remote-session/sections/start-options.md#codex-starts).

## The runs folder

- **Host runs folder:** onboarding finished, and the folder's [trust check](https://code.claude.com/docs/en/security) accepted ahead of time. The folder is `~/runs`, or the folder named in the host's `~/.config/remote-session/runs` file (one absolute path); in local mode `$REMOTE_SESSION_RUNS` wins. As that account, run `mkdir -p ~/runs && cd ~/runs && claude` once (if you named a folder, put it in place of `~/runs` in both places), finish the first-run screens, answer Yes to trusting the folder, and type `/exit`.
- **A start folder that is a git worktree:** Claude Code keeps folder trust by repository, so a session there (also with `start --workspace`) may stop at its trust question (seen when the repository's settings hold an allow rule) until the repository's main checkout is trusted. `start` leaves that checkout alone by default and says which folder needs trust.
  - **To let `start` record the trust:** add the checkout's absolute path to the host's `~/.config/remote-session/trusted-repos` (under `$XDG_CONFIG_HOME` where that is set), one per line; a line starting `#` is a comment.
  - **Only the exact path counts:** a parent folder or a worktree in the list covers nothing.
  - **What listing adds:** the repository's allow rules apply in every worktree of it, and Claude Code doesn't stop to ask.
  - **Hooks don't wait for the listing:** `start` trusts the folder it starts in, and that is enough for the repository's own hooks to run there. Start only in a repository you trust.
  - **Which checkout:** the first line of `git worktree list`; a bare repository, a submodule and a separate git dir have none.
  - **Never trusted, listed or not:** your home folder, a folder outside your home folder and the runs folder, and one that is, holds or sits in remote-session's state folder or config folder, `~/.ssh` or `~/.codex` (folders inside `~/.codex/worktrees` are allowed).

## Point it at a host and check it

**Point it at a host, then check it.** The host is `user@host`, or a name from your `~/.ssh/config`, kept in `~/.config/remote-session/host`. To run sessions on the machine you are on, with no ssh, write `local` there instead. `REMOTE_SESSION_HOST` in the environment wins over the file.

**Choose the provider before checking the host.**

```bash
mkdir -p ~/.config/remote-session
echo my-host > ~/.config/remote-session/host
remote-session preflight --model haiku
```

- **Claude (default):** `preflight` or `preflight --cli claude` checks tmux, `python3`, standard tools, `claude` (2.1.296 or later), the login, onboarding, folder trust and that a model answers. Every Claude `preflight` makes one small paid call for that last check, on Haiku unless `--model` or `REMOTE_SESSION_MODEL` names another. If the account has no Haiku, name a model it has.
- **Login end date:** a known Claude `loginExpiresAt` adds `ends YYYY-MM-DD` in UTC. At seven days or less, `warn` names `claude auth login`; a past date says `login ended`. These warnings keep the exit code. An unknown or unreadable date keeps the old login line.
- **Codex:** `remote-session preflight --cli codex` checks tmux, `python3`, standard tools, Codex on the login shell's PATH, its version and `codex login status`. It makes no model call, prints no account details and claims no end date. A missing binary or signed-out account exits 5; sign in with `codex login`.
- **Options:** `--model` with `--cli codex` exits 64; the configured default model is ignored. `--home DIR` checks that HOME and clears inherited `CODEX_HOME` for Codex. It does not switch OS accounts. Another `--cli` value exits 64.

Run the check before a first run, and before any run that costs something. Fix any `FAIL` line before starting a session.
