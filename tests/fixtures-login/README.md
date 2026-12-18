# fixtures-login

Screens captured on a Linux test host (2026-12-17) from `claude auth login`, `codex login --device-auth` and `codex login`, each in a tmux pane (200x50) with an empty throwaway HOME and no credential of anyone's. Addresses and the one-time code are placeholders, trailing blank lines are cut, and `capture-pane -J` joined any wrapped address. Codex 0.178.0 prints a CODEX_HOME warning when its home is under /tmp; that line is left out as an artifact of the throwaway folder.
`codex login` (no flag) starts a local server and needs a port forward, so `remote-session login` takes `--device-auth` only; its screen is kept as the contrast.
