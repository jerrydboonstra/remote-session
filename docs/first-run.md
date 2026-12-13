# A first run

This walkthrough uses the default Claude CLI. For opt-in Codex starts and their current command limits, see [Codex start options](../skills/remote-session/sections/start-options.md#codex-starts).

Run these commands in a Claude Code session that has the plugin enabled. Ask Claude to run them, or type each one after Claude Code's `!` prefix (`! remote-session idle firstrun`). A plain terminal does not have the command. Each command runs in a fresh shell, so an `export` would not reach the next one. This run keeps its settings in two files instead.

This run uses the machine you are on as the host, so it needs no ssh. Sessions live on a tmux server of their own, apart from any tmux you use by hand. The sample output below is from a real run, with host details trimmed: a log line, a warning (the one described under the start step), blank lines, and the host's home folder and name. The throwaway session name is shortened to `firstrun`.

Name the host and the tmux socket. The two files below replace any host and socket you set there before, so if either file exists, copy it aside first. A `REMOTE_SESSION_HOST` or `REMOTE_SESSION_TMUX_SOCKET` in your environment wins over the files.

```bash
mkdir -p ~/.config/remote-session
echo local > ~/.config/remote-session/host
echo firstrun > ~/.config/remote-session/tmux-socket
```

Check the host first. If a line says FAIL, fix that first: [Point it at a host and check it](setup.md#point-it-at-a-host-and-check-it) says how. Every Claude `preflight` makes one small paid call, on Haiku unless `--model` or `REMOTE_SESSION_MODEL` names another.

```
$ remote-session preflight --model haiku
preflight on local
  ok    tmux 3.6
  ok    python3
  ok    claude 2.1.327 (Claude Code)
  ok    logged in, claude.ai
  ok    onboarding done
  ok    folder trust accepted for ~/runs
  ok    model haiku answers
```

Start a session named `firstrun` in the folder `firstrun` (under `~/runs`, the runs folder, or under the folder the host's `runs` file names instead: see [The runs folder](setup.md#the-runs-folder)), with a first message. `--mode` is required. It takes `auto`, `default`, `manual`, `acceptEdits`, `dontAsk`, `plan` or `bypassPermissions`. This run uses `auto`, a mode that lets the session work without stopping at each permission prompt. Pick `default` when you want each permission prompt to wait for you. `start` fails when the model or account does not offer the mode you ask for; Haiku offers `auto`:

```
$ remote-session start firstrun firstrun --mode auto --model haiku hello
started firstrun in ~/runs/firstrun (haiku, ⏵⏵ auto mode on)
sent the prompt
```

On a host where `tests/live.sh` hasn't passed on that host's Claude Code version, `start` also prints a `started anyway` warning before `sent the prompt`. The session did start. Running the check it names is optional, and `tests/live.sh` makes paid calls.

Ask whether it has finished. `idle` prints one word and sets the exit code to match (0 for idle, 1 for busy, other codes for the other states). While Claude works it prints `busy`, so a script polls it; [integrating.md](integrating.md) has the loop:

```
$ remote-session idle firstrun
idle
```

Send it a second message, then read the screen. `screen` prints what is on the session's screen, and `--lines 8` adds up to 8 lines that have scrolled off the top. This sample is from Claude Code 2.1.327, so your screen may differ a little:

```
$ remote-session send firstrun "Reply with the single word done."
sent
$ remote-session idle firstrun
idle
$ remote-session screen firstrun --lines 8
 ▐▛███▛█   Claude Code v2.1.327
▝▜██████▀  Haiku 5.5
 ▝▝   ▝▝   ~/runs/firstrun

❯ hello

● Hello. What can I help you with?

✻ Crunched for 1s · done 9:09 PM

❯ Reply with the single word done.

● done

✻ Sautéed for 1s · done 9:10 PM
```

Stop it:

```
$ remote-session stop firstrun
stopped firstrun (claude exited)
```

Clean up. `stop` ended the session. What is left is the `~/runs/firstrun` folder (in the folder the host's `runs` file names, if it names one) and the settings files. The tmux server on the `firstrun` socket exits with its last session; if it is still up, `tmux -L firstrun kill-server` ends it.

```bash
rm -r ~/runs/firstrun
tmux -L firstrun kill-server 2>/dev/null || true
rm ~/.config/remote-session/host ~/.config/remote-session/tmux-socket
```

If you copied your own host and tmux-socket files aside, put them back in `~/.config/remote-session` instead of removing them.

For a host you reach over ssh, write its name in `~/.config/remote-session/host` instead of `local`, and the same commands run there.
