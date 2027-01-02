# Codex screen contract fixtures

These are unfiltered `tmux capture-pane -p` captures from 2026-12-06, at 200 and 52 columns. Folder paths and command names have neutral replacements. The 0.174.0 captures came from a Linux host, with gpt-6-luna at low effort; the 0.169.0 captures came from macOS without sending a prompt. Every capture used the alternate screen except 0.169.0/approval-52.screen, whose original screen mode was not recorded. Normal-screen integration cases draw these bytes by hand. The update-menu fixture is an older capture, documented separately.

`update-0.160.0.screen` is an older real Linux capture from 2026-11-26, trimmed to the update menu.

`ps-macos.snapshot` is a real macOS `LC_ALL=C TZ=UTC ps -p <self> -o pid= -o ppid= -o lstart= -o comm=` row. Only pid and parent were replaced with neutral numbers. Its spacing and command name are unchanged; the reporting contract checks every field consumed by the parser.
`hand-made-footer.screen` is hand-made, based on the early-turn footer observed in rs-codex-probe-2, step 5. It is not a real capture.

`0.174.0/busy-minute-200.screen` is a real Linux capture from 2026-12-10 at 200 columns and 50 lines, with gpt-6-luna at low effort running an 85-second shell task. The working banner reads `1m 02s`. Scratch and home paths have neutral replacements, quota-warning lines are blanked, and trailing padding is trimmed. A bounded live retry saw no footer-only frame on this version; the hand-made case above remains separate.

**The send captures came from `tests/live/codex-send-captures.sh` on Linux, 2026-12-11.**

- **Setup:** Codex 0.174.0, gpt-6-luna at low effort, an alternate screen, 50 rows and widths of 200 and 52 columns.
- **Thirty lines:** `unsent-30-lines-*` hides the model/folder status and draws only the queue hint below its rule; `done-30-lines-*` shows the finished reply.
- **Shortened paste:** `unsent-shortened-*` shows 14485 characters; `done-shortened-*` expands the text into the conversation.
- **Interrupt:** `busy-before-esc-*` shows the running turn; `done-after-esc-*` has an empty composer.
- **Redaction:** scratch and home paths have neutral replacements, quota-warning lines are blanked, and trailing padding is trimmed.

The `unsent-footer-idle-*`, `busy-footer-before-*` and `busy-footer-draft-*` screens came from the same script's footer-only phase on 2026-12-11, with the same version, model, terminal dimensions and redaction. Each idle control remained ready for at least 30 seconds before the paste. The queue hint appears only with a running turn, for both short and thirty-line drafts. The original `unsent-30-lines-200.screen` also shows this busy hint; its filename describes the draft, rather than the state.

`0.177.4/four-queued-200.screen` is from a Mac, 2027-01-01, with Codex 0.177.4 at 200 columns: a working turn with four queued messages. It is a live screen with its text replaced by neutral words, row for row, at the same widths. The queued-message hint differs by system: Codex draws shift as `⇧` on macOS (`⇧← edit last queued message`) and as `shift+` elsewhere, and the key can be rebound.

The `0.179.0/` screens come from a probe on a Linux host, 2026-12-26, with Codex 0.179.0 and gpt-6.2-sol at low effort, at 200 and 52 columns: queued messages, a draft with the queue hint, and the `@` menu. Folder paths became `~/demo/project` or `~/demo/other`, the titles of other tasks in the menu became `Sample task one` to `three`, and nothing else changed.

`0.174.0/record.jsonl` is a real native record from a capture session on 2026-12-11. Two of five records remain: session metadata and a `response_item` user message with `input_text` content. The id and cwd have neutral replacements, and the message is cut to 90 characters. The contract checks only the fields used by the live test's counter. Initial instruction and environment messages are excluded by matching whole sent messages, not by their position.

`0.174.0/unsent-after-esc-30-lines-52.screen` is the real failure frame from the first five-send live check on 2026-12-11, with the same version/model/terminal setup. The matching input is `after-esc-30-lines.txt`. The first Enter was lost, then the first wrapped row moved out of the visible composer. The numeric token has same-length neutral replacements; the quota line is blanked and trailing padding trimmed. The remaining body is still an unbroken piece of that input.

`0.174.0/send-record.jsonl` keeps session metadata and the five user messages from the second live check's native record, with neutral id/cwd and a same-length numeric token. Initial instructions and all other record entries are omitted. The long input ended in a space; its native user message omits that final space. The counter compares complete messages after trimming trailing whitespace only, and still rejects absent, duplicate and cut-short copies.
