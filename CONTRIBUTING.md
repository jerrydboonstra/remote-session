# Contributing

Issues and pull requests are welcome.

- Keep a change small: one fix or one idea per pull request.
- Add no new dependencies. remote-session is a bash script that needs bash, tmux, ssh, git and python3 (the host needs python3 too).
- Run the offline tests before you open a pull request, from the root of this repo. Each test exits 0 when it passes and 2 when it is skipped. To see why one failed, run it alone with `REMOTE_SESSION_HOST=local bash tests/<name>.sh`:
  - `bash run-tests.sh`
- `tests/live.sh` and `tests/cloud-live.sh` start real Claude Code sessions. They are optional and spend your plan.
- To report a bug or suggest something, open an issue and fill in the form.
- To report a security problem, see [SECURITY.md](SECURITY.md).

remote-session is released under the Apache License 2.0 (`LICENSE` at the root of this repo). By sending a change you agree that it is released under the same licence.
