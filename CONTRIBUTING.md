# Contributing

Issues and pull requests are welcome.

- Keep a change small: one fix or one idea per pull request.
- Add no new dependencies. remote-session is a bash script that needs bash, tmux, ssh, git and python3 (the host needs python3 too).
- Run the offline tests before you open a pull request, from the root of this repo. Each test exits 0 when it passes, after printing its `N passed, M failed` line (`rs_summary` in `tests/lib/common.sh` prints it), and 2 when it is skipped, with its reason as its last line. To see why one failed, run it alone with `REMOTE_SESSION_HOST=local bash tests/<name>.sh`:
  - `bash run-tests.sh`
  - On a Mac, run it on Apple's bash too, since that is the bash 3.2 many users have: `bash run-tests.sh --bash /bin/bash`
- `tests/live.sh` and `tests/cloud-live.sh` start real Claude Code sessions. They are optional and spend your plan.
- To report a bug or suggest something, open an issue and fill in the form.
- To report a security problem, see [SECURITY.md](SECURITY.md).

## How a change gets in

1. **Issue:** Start with an issue for a bug or an idea. To take one on, say so in a comment there, and the maintainer can assign it to you.
2. **Pull request:** Build on a branch in your fork and open a pull request into `main`.
3. **Release:** The maintainer doesn't merge your pull request itself. If your change is accepted, your commits go into the next release under your name and are tested there. The maintainer then thanks you and closes your pull request with a comment that names the release.
4. **Review:** Each release is a pull request too, from a branch named `release/X.Y.Z` into `main`. If the maintainer wants your review, a comment there names you.
5. **Change to a release:** To change a release pull request, branch from its release branch in your fork and open a small pull request into that branch, not into `main`. The maintainer takes the commits, runs the checks again and updates the release pull request.
6. **Merge:** Only the maintainer merges and releases.

remote-session is released under the Apache License 2.0 (`LICENSE` at the root of this repo). By sending a change you agree that it is released under the same licence.
