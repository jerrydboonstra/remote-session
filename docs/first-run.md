# A first run

This run uses the machine you are on as the host, so it needs no ssh. Sessions live on a tmux server of their own, apart from any tmux you use by hand. The output below comes from a real run. I trimmed host details from it: a log line, a warning, blank lines, the host's home folder and name, and the throwaway session name (I shortened it to `firstrun`).

```bash
export REMOTE_SESSION_HOST=local
export REMOTE_SESSION_TMUX_SOCKET=firstrun
```

Check the host first. If a line says FAIL, fix that first.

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

Start a session named `firstrun` in the folder `firstrun` (under `~/runs`), with a first message. `--mode` is required:

```
$ remote-session start firstrun firstrun --mode auto --model haiku hello
started firstrun in ~/runs/firstrun (haiku, ⏵⏵ auto mode on)
sent the prompt
```

Ask whether it has finished. `idle` prints one word and sets the exit code to match (0 for idle, 1 for busy, other codes for the other states):

```
$ remote-session idle firstrun
idle
```

Send it a second message, then read the screen:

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

For a host you reach over ssh, write its name in `~/.config/remote-session/host` instead of setting `REMOTE_SESSION_HOST`, and the same commands run there.
