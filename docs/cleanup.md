# What remote-session leaves on your machines, and how to remove it

**The host decides where these files are.**

- **Host `local`:** the files listed here are on your own machine.
- **Another host:** remote-session writes no file on yours. It only reads there: its settings, in `~/.config/remote-session/` (or `$XDG_CONFIG_HOME/remote-session/`), and the state files of a session it can see on your machine.
- **One exception:** `reply` on a `--replies` cloud session fetches the reply into a temporary folder in `$TMPDIR` (`/tmp` if unset) on your machine and removes it.

The [neckbeard report](neckbeard-report.md#what-it-adds) names the files that ship in the plugin that may write; this page says what they write.

## Files in `~/.local/state/remote-session`

`<name>` is the session's name. `stop` here means `remote-session stop <name>`.

| File | What it holds | After `stop` |
|---|---|---|
| `reply-hook.sh`, `reply-hooks.json` | the hook script `reply` uses, and the settings that run it; the older hook.sh and hooks.json of earlier versions are neither made nor removed by this one | stay |
| `<name>.asked` | a fingerprint of the last message `send` or `start` typed, this session's tmux id and start time, and the time; no text | removed |
| `<name>.turn` | a fingerprint of the message the session's turn began with, written by the hook; no text | removed |
| `<name>.reply` | that turn's fingerprint, then the session's last reply (it can hold anything the session wrote) | removed |
| `<name>.startfail` | visible Codex screen after an unknown-startup timeout | removed when the session still exists; after a failed start it stays until the next start of that name |
| `<name>.codex-exit` | the Codex command's exit code, written by its shell | removed when the session still exists; after a failed start it stays until the next start of that name |
| `<name>.events` | one line per session event: the time and the kind | stays |
| `<name>.status`, `<name>.status.tmp` | what the status mod says the session is doing: state, times, counts, last tool, session id, process id, version and model | removed |
| `mod` | the status mod (a folder of three files), which only sessions started by `start` load | stays |
| `<name>.settings.json` | the session's own settings, from `--allow` or `--settings` (may hold your values) | removed |
| `.caller-settings.XXXXXX` | the `--settings` JSON on its way into the session's settings (may hold your values) | gone before `start` ends; a `start` killed outright (`kill -9`, power loss) can leave one |
| `<name>.pending` | text just sent, until the session takes it | removed |
| `<name>.draft` | a fingerprint of unsent text in the prompt box | removed |
| `<name>.provider` | which provider (claude or codex) a `login` pane signs in (the file is named for the pane, rs-login-NAME, so the `<name>` here is `rs-login-` and the name), for its `--check`, with the tmux server's pid and the id and start time of that pane's tmux session; the code a person pastes is never kept | removed by `login <name> --check`, unless a newer sign-in has rewritten it since that check read it |
| `<name>.rc` | the last Remote Control switch | removed |
| `typing` | a folder of locks, one per tmux server and session, each held while text is pasted into it | each lock goes once its text is sent; the folder stays |
| `<name>.plain` | a mark for a `--tmux-name` session | removed |
| `<name>.workspace` | the worktree `start --workspace` made | stays until `clean` |
| `<name>.last-screen` | the screen, if `claude` had to be killed (it can hold anything shown there) | written by `stop`, then stays |
| `<name>.cloud`, `<name>.prompt` | a cloud session's address, folder and first prompt | removed |
| `<name>.cloud-replies` | a `cloud --replies` session's token, how many prompts it was sent and its repo's address | removed |
| `<name>.label`, `<name>.model`, `<name>.ref` | a cloud start's title, model and branch | gone when the start ends |
| `<name>.drop-enter` | a test switch that the live and integration tests make | removed |
| `live-passed-version` | the Claude Code version `tests/live.sh` last passed on | stays |

If the session was already gone when you ran `stop`, `<name>.settings.json` stays. For a cloud session, `stop` only forgets it: the session keeps running on claude.ai until you archive it there.

## Elsewhere on the host

| What | Where | After `stop` |
|---|---|---|
| tmux session | `rs-<name>`, or your `--tmux-name` | ended |
| start folder | the `<dir>` you gave, made if missing (a bare name goes under the runs folder) | stays, with the session's work |
| worktree | `<repo>/.claude/worktrees/<name>`, with `--workspace` (when it makes the worktree, `start` may also run `git fetch` and `git worktree prune` in that clone) | stays until `clean` |
| clone | `<dir>`, with `cloud --clone` | stays |
| folder trust | an entry for the folder in `~/.claude.json`, from `start` and `cloud`; a repository's own hooks can then run there without a question; for a git worktree whose main checkout the host's `trusted-repos` file lists, `start` also writes one for that checkout, and the repository's allow rules then apply in every worktree of it (off by default; only the exact path counts, and never your home folder, a folder outside it and the runs folder, or one that holds or sits in the state folder) | stays, a worktree's too after `clean` |
| plugin setting | `<folder>/.claude/settings.local.json`, only with the deprecated `--with-plugin` | stays |

Codex trust is passed for one launch only; remote-session does not write `~/.codex/config.toml`. Codex may keep its own bookkeeping there and session records under `~/.codex`, which remote-session leaves alone.

Claude Code keeps its own records of each session, such as transcripts and prompt history under `~/.claude`, and the host's shell may keep the `claude` command line in its history. remote-session removes neither.

## Remove the rest

Stop the session first. Run the `remote-session clean` line where you run remote-session, giving it the worktree's path on the host. Run the other lines on the host, with your own names and paths.

```bash
# a worktree that start --workspace made (do this before you delete its record)
remote-session clean /full/path/to/worktree
# one session's files
rm -f ~/.local/state/remote-session/review-1.*
# every file, once all sessions are stopped and every worktree is cleaned (this also forgets cloud sessions)
rm -rf ~/.local/state/remote-session
# a start folder or clone that is not a worktree: first see what you would lose, and copy out what you want to keep
# (changed, untracked and ignored files, stashes, unpushed commits; ~/runs here and below stands for your runs folder)
git -C ~/runs/review-1 status --porcelain --ignored; git -C ~/runs/review-1 stash list
git -C ~/runs/review-1 log --oneline HEAD --branches --not --remotes
rm -rf ~/runs/review-1
# one folder's trust entry, a cleaned worktree's included (close Claude Code on that machine first). For a worktree, run it
# for the worktree's folder and again for the main checkout, the first line of `git worktree list` in that repository
cp -p ~/.claude.json ~/.claude.json.bak
python3 - /full/path/to/folder <<'PY'
import json, os, sys
path = os.path.expanduser("~/.claude.json")
data = json.load(open(path))
data.get("projects", {}).get(os.path.realpath(sys.argv[1]), {}).pop("hasTrustDialogAccepted", None)
with open(path + ".tmp", "w") as out:
    json.dump(data, out, indent=2)
os.chmod(path + ".tmp", os.stat(path).st_mode)
os.replace(path + ".tmp", path)
PY
```

Taking a line out of `trusted-repos` does not remove a trust entry `start` already wrote: take the line out, then remove the main checkout's entry as above. Removing the entry may not make Claude Code ask again: a folder that is not in a git repository is also covered by a trusted folder above it, such as the runs folder. The backup `~/.claude.json.bak` can hold private values, so delete it when you are done.
