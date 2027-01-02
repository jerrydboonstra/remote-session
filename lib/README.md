# lib/

remote-session is two programs in one plugin: one runs on your machine, and the other is sent to the host each time, so no part of the plugin is installed there.

The parts of `bin/remote-session`, which finds this folder by resolving its own real path (through a linked file, a linked `bin/` folder or the `~/.local/bin` link). The entry stays `bin/remote-session`; `--version`, `--help` and `capabilities` (and `-h`, `help` and `version`) are answered by the entry itself before lib/ is read, so they work without it. Any other command with lib/ missing prints one line naming the folder (a `start` adds its `start-left: none` line) and exits 5.

- **Caller parts,** `caller-<n>-<part>.sh`: the caller's side, run on your machine: `caller-1-helpers.sh` (namecheck, remote(), which sends the script over ssh, text_arg, here_first()) and `caller-2-commands.sh` (the socket-name check and one `case` branch per command).
- **How they load:** the entry sources each one, in name order, after it has read the host files; the last one runs the command and exits. Nothing here needs `ssh` until a command calls it. With none, or one it can't read, any command but `--version`, `--help` and `capabilities` prints one line naming lib/ (a `start` adds its `start-left: none` line) and exits 5.
- **Host parts,** `host-<n>-<part>.sh`: the host's half, the script sent over ssh (`host-0-mod.sh`, `host-1-helpers.sh`, `host-2-cloud.sh`, `host-2-codex.sh`, `host-2-hand.sh`, `host-2-screen.sh`, `host-3-commands.sh`), cut only between top-level functions or case branches.
- **How they are sent:** host parts are never sourced: the entry reads them in name order, joins them with `cat` and reads the result into the one body it sends (the same `read -r -d ''` as the here-document it replaced), so nothing on the remote host needs lib/.
- **When they are missing or checked:** with no host part, or one it can't read, any other command prints one line naming lib/ (a `start` adds its `start-left: none` line, from the entry's exit trap) and exits 5. `tests/fixtures-host/remote-body.txt` is that body as the single-file script built it, and `tests/integration-host-body.sh` fails unless the sent body equals it byte for byte.
- **The status mod,** `host-0-mod.sh`: it sorts first and holds only definitions: the mod's three files (`install_mod`), the version gate (`mod_on`) and the one interactive `claude` command line (`launch_flags`). `status_state` in `host-1-helpers.sh` reads the file the mod writes, and `usage_read` in the same file as the mod reads its five `usage_*` keys, which `usage` prints. It takes `permission` from the `PermissionRequest` hook and confirms it on the screen, and the mod resets on `SessionStart`, which `/clear` also raises.

**Cloud command:** `host-2-cloud.sh` holds `rs_cloud_cmd`, the host half of `cloud`; the `cloud)` branch in `host-3-commands.sh` calls it. The replies half of `cloud --replies` is `rs_cr_footer`, `rs_cr_prompt` and `rs_cr_public` there (the `send` and `reply` branches call `rs_cr_prompt` and read the record). The caller's fetch is `cloud_reply` in `caller-1-helpers.sh`.

**Worktree trust:** `host-2-cloud.sh` also holds the helpers that find the main checkout of a linked git worktree and record its folder trust for a Claude start only when the host's `trusted-repos` file lists it. `start_dir_why` there holds the rules for which folder `start` may use, and `protected_dirs` the one list of protected folders that it, the runs file check and `--add-dir` read.

**Login command:** `host-2-cloud.sh` also holds `rs_login_cmd`, the host half of `login`; the `login)` branch in `host-3-commands.sh` calls it.

**Preflight helpers:** `host-2-cloud.sh` also holds `pf_fix`, `pf_claude_login`, `pf_codex`, `pf_version` and the helpers they call; the `preflight` branch in `host-3-commands.sh` calls them.

**Hand-started sessions:** `host-2-hand.sh` holds the search `list` runs for sessions remote-session didn't start that run `claude` or `codex` (`hand_started_kind` and its callers).

**Codex adapter:** `host-2-codex.sh` holds definitions for opt-in argument checks, launch-only trust, visible-screen matching, initial and follow-up prompt delivery, tmux session marking, checked session termination and survivor reporting. Start and send share the typing loop; send holds one lock through its state check, paste and confirmation. Claude's `launch_flags` stays in `host-0-mod.sh`.

Every file in `bin/` and `lib/` stays under 45,000 bytes, so a tool that reads 50 KB of a file reads it whole: `tests/unit-lib-split.sh` fails when one reaches 45,000. Bash 3.2 compatible, as the entry is.
