# Codex screen contract fixtures

These are unfiltered `tmux capture-pane -p` captures from 2026-12-06, at 200 and 52 columns. Folder paths and command names have neutral replacements. The 0.174.0 captures came from a Linux host, with gpt-6-luna at low effort; the 0.169.0 captures came from macOS without sending a prompt. Every capture used the alternate screen except 0.169.0/approval-52.screen, whose original screen mode was not recorded. Normal-screen integration cases draw these bytes by hand. The update-menu fixture is an older capture, documented separately.

`update-0.160.0.screen` is an older real Linux capture from 2026-11-26, trimmed to the update menu.

`ps-macos.snapshot` is a real macOS `LC_ALL=C TZ=UTC ps -p <self> -o pid= -o ppid= -o lstart= -o comm=` row. Only pid and parent were replaced with neutral numbers. Its spacing and command name are unchanged; the reporting contract checks every field consumed by the parser.