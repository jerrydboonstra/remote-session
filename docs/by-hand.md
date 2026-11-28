# Use it by hand over ssh

To run sessions on another machine, point remote-session at it and walk the same steps as [A first run](first-run.md). No part of the plugin is installed on the host: the script travels over ssh, and the host needs only what [What the host needs](setup.md#what-the-host-needs) lists.

```bash
echo my-host > ~/.config/remote-session/host
remote-session preflight
remote-session start review-1 review-1 --mode auto "Say hello."
remote-session idle review-1
remote-session send review-1 "Reply with the single word done."
remote-session stop review-1
```

The folder `review-1` is made in the host's runs folder: `~/runs`, or the folder the host's `runs` file names ([The runs folder](setup.md#the-runs-folder)).

To look in by hand while a session runs, attach read-only on the host: `ssh -t my-host tmux attach -r -t rs-review-1`. If you set a tmux socket, add `-L <socket>` after `tmux`.
