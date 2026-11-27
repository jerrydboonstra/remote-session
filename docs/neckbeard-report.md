# 🔍 remote-session-dev

`2026-11-27` · [jerrydboonstra/remote-session-dev](https://github.com/jerrydboonstra/remote-session-dev) 0.5.25 @ `remote-session-v0.5.25` · made by neckbeard 2.0.4

**Contents**

1. [How it affects you](#how-it-affects-you): cost, reach, state and live surface at a glance. Carries a judgement: the colours.
2. [What it adds](#what-it-adds): what the plugin loads, injects and may leave on disk, written by code. No judgement.
3. [Where it takes a position](#where-it-takes-a-position): every place it tells the model what to do, by topic, in its own words. No judgement.

---

**1 · Summary · carries a judgement**

## How it affects you

| | Row | In short |
|---|---|---|
| 🟩 | Cost | adds 579 characters to every session, ~145 tokens (579 characters of skill descriptions, 0 agent descriptions, 0 rule files, 0 hook text) |
| 🟩 | Reach | on demand only |
| 🟧 | Leaves state | 18 files that may write state |
| 🟩 | Live surface | no hook commands, MCP servers or mods found |
| 🟩 | Read completeness | read in full |

- **Leaves state**: the files are listed in the "State it may leave" card under [What it adds](#what-it-adds).

<details><summary><b>How the colours are set</b></summary>

The colours follow written rules. Each is checked top to bottom, and the first match wins. A row whose input was not read in full is never 🟩.

- Cost: 🟩 under 2,000; 🟨 2,000 to 7,999; 🟧 8,000 to 31,999; 🟥 32,000 and over. Size counts skill and agent descriptions in characters (a skill that sets disable-model-invocation loads only when called by name, so its description is left out), and rule files and hook-injected text in bytes (the dossier's own units), so a total that holds both says "characters and bytes"; text a hook builds at run time counts as at least its known size. Hook text counts twice when hooks reach subagents. An entry that was refused or has no usable size counts as 0.
- Reach: 🟥 a hook and hooks reach subagents; 🟨 a hook, a Claude Code mod or a rule file (every main session); 🟩 neither (on demand only).
- Leaves state: 🟧 one or more files that may write state; 🟨 nothing found but the scan was partial or failed; 🟩 nothing found by a full scan.
- Live surface: 🟥 a hook or MCP command runs ssh, mosh, telnet, rsh, rlogin (each a remote shell); 🟧 any MCP server, any Claude Code mod, a hook running curl, wget, nc or holding an http:// or https:// URL, or a hook command too long to read; 🟨 any hook command; 🟩 none. A command word is the first word of each piece, cut at newlines and at | && || ; & outside quotes, after NAME=value words, by basename; an MCP server's command is compared by its first word and each of its args whole, by basename. The scan does not search inline code (bash -c, node -e), hook script bodies, or commands behind a wrapper (sudo, timeout, command, nohup, exec, xargs, ( ), { }, !, $( ) or backticks).
- Read completeness: 🟩 read in full; 🟨 partly read; 🟥 something unread.

</details>

---

**2 · Facts · written by code · no judgement**

## What it adds

🟢 read in full · 🟡 partly read · 🔴 something unread

<details><summary>🟢 <b>Injects</b> · 1 skill · ~4920 tokens on demand · ~579 chars of skill descriptions every session · hook text read in full</summary>

- Skills:
  - remote-session: description every session (579 chars); the file on demand (19683 bytes, ~4920 tokens)
- Rule files: none
- Hook-injected text: none

</details>

<details><summary>🟢 <b>Hooks</b> · 0 hooks · read in full</summary>

- Hooks: none

</details>

<details><summary>🟢 <b>Subagents and commands</b> · no agents · 0 commands</summary>

- Agents: none
- Commands: none

</details>

<details><summary>🟢 <b>State it may leave</b> · 18 files that may write state · 10 named</summary>

- Persistence candidates:
  - Makefile
  - bin/remote-session
  - lib/caller-1-helpers.sh
  - lib/caller-2-commands.sh
  - lib/host-1-helpers.sh
  - lib/host-2-screen.sh
  - lib/host-3-commands.sh
  - tools/bump-check.sh
  - tools/deploy-host.sh
  - tools/export-tree.sh
  - and 8 more, in: tools/ 8

</details>

<details><summary>🟢 <b>Reaches outside the session</b> · no MCP servers</summary>

- MCP servers: none

</details>

<details><summary>🟢 <b>Source</b> · plugin · remote-session 0.5.25 from plugin.json · commit remote- · no marketplace</summary>

- Kind: plugin
- Name: remote-session (from plugin.json)
- Version: 0.5.25 (from plugin.json)
- plugin.json:
  - name and version, shown above
- Marketplace: none
- Commit: remote-session-v0.5.25

</details>

Load timing is how Claude Code loads skills, not measured here. Tokens are estimated as bytes / 4; where the inventory fell back to a character count, "bytes" counts characters.

---

**3 · Positions · the plugin's own words · no judgement**

## Where it takes a position

> Read from the plugin's instruction files (skills, commands, agents, rule files) and from the template text of hooks that build their output at run time. Text a hook injects from elsewhere, or builds in code, is not quoted. Topics come from a fixed list, grouped by code, with no judgement.

<details><summary><b>Persona and activation</b> · 3 · "Start with `--mode auto`; pick `--mode default` when you wa…"</summary>

- "Start with \`--mode auto\`; pick \`--mode default\` when you want each permission prompt to wait for you. \`bypassPermissions\` skips every permission prompt, so use it only when the owner asked for it." [`skills/remote-session/SKILL.md:37`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/SKILL.md#L37)
- "**The pane gets the tmux server's environment, not yours,** so an environment variable set by the caller doesn't reach \`claude --cloud\`. Every pane, cloud or not, first drops \`CLAUDECODE\`, \`CLAUDE_*\`…" [`skills/remote-session/sections/cloud.md:16`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/cloud.md#L16)
- "**Start with \`--mode auto\`** (the session works without stopping at each permission prompt). Pick \`--mode default\` (Claude Code's normal mode: it asks before it uses a tool) when you want each prompt…" [`skills/remote-session/sections/setup.md:12`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/setup.md#L12)

</details>

<details><summary><b>Asking vs proceeding</b> · 1 · "**`rc off` with no screen line asks the session, and never …"</summary>

- "**\`rc off\` with no screen line asks the session, and never trusts the record.** A record can be wrong, and \`/remote-control\` on a session that is off switches it on, so \`rc off\` sends \`/remote-contro…" [`skills/remote-session/sections/remote-control.md:13`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/remote-control.md#L13)

</details>

<details><summary><b>Scope and size of changes</b> · 2 · "This plugin is remote-session's one home; a caller carries …"</summary>

- "This plugin is remote-session's one home; a caller carries no copy of its own." [`skills/remote-session/SKILL.md:110`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/SKILL.md#L110)
- "It always ends off. \`rc on\` still trusts a record of on and says "already on" without sending anything." [`skills/remote-session/sections/remote-control.md:13`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/remote-control.md#L13)

</details>

<details><summary><b>Tests</b> · 14 · "**`typed` (exit 6) is an idle session whose prompt box hold…"</summary>

- "**\`typed\` (exit 6) is an idle session whose prompt box holds a draft.** \`idle\` says \`typed\` in place of \`idle\` when the box holds text this launcher did not send (the owner's half-written message; di…" [`skills/remote-session/SKILL.md:63`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/SKILL.md#L63)
- "**\`send\` refuses (exit 5) when the prompt box already holds text,** since a paste would join the owner's draft and the Enter would send both. The message says a draft is there and how long it is, not…" [`skills/remote-session/SKILL.md:84`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/SKILL.md#L84)
- "**Interrupts fire no hook** (Esc, Ctrl-C, a prompt denied by hand or by \`deny\`, which logs a \`Denied\` event). When the last event is a busy or \`Denied\` one at least 5 seconds old, or a permission one…" [`skills/remote-session/SKILL.md:96`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/SKILL.md#L96)
- "**\`start\` passes \`--remote-control\` only when you pass \`--remote-control\`** (since 0.4.6; before it was the other way round, and every probe and test session sent the owner a "ready" notice). \`--no-r…" [`skills/remote-session/SKILL.md:122`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/SKILL.md#L122)
- "A session another session drives, a measured run and every probe or test session leave it off." [`skills/remote-session/SKILL.md:124`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/SKILL.md#L124)
- "**Anyone writing tests or reviewing code: never point the script or a test at a host's real tmux server.** Before writing or running tests, or reviewing a change to the script, read \`sections/checks.…" [`skills/remote-session/SKILL.md:134`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/SKILL.md#L134)
- "**Anyone writing tests or reviewing code: never point the script or a test at a host's real tmux server.** Run the offline tests (each integration and functional test makes a throwaway server under i…" [`skills/remote-session/sections/checks.md:3`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/checks.md#L3)
- "To run it against another host, from the remote-session plugin folder on the calling machine: \`REMOTE_SESSION_HOST=&lt;host> bash tests/live.sh\`. \`start\`'s warning names that command with its host." [`skills/remote-session/sections/checks.md:10`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/checks.md#L10)
- "\`tests/integration-idle-limit.sh\` (\`limit\`, exit 7)" [`skills/remote-session/sections/checks.md:25`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/checks.md#L25)
- "\`tests/integration-rc-real-path.sh\` (\`rc state\`, \`rc on\` and \`rc off\` end to end against a fake claude; the paid live run then checks only the real menu's bytes)" [`skills/remote-session/sections/checks.md:31`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/checks.md#L31)
- "\`tests/functional-workspace.sh\` (\`workspace\`, \`clean\` and \`start --workspace provider-worktree\` against a throwaway base clone)" [`skills/remote-session/sections/checks.md:33`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/checks.md#L33)
- "**\`reload\` sends \`/reload-plugins\`, and only to a session that can take it.** \`reload &lt;name>\` is for a session remote-session started; \`reload --all \[--socket S\]...\` is for every Claude Code pane on …" [`skills/remote-session/sections/session-details.md:3`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/session-details.md#L3)
- "**\`screen\` leaves out dim text in the prompt box.** Claude draws a suggested next prompt (and its placeholder, \`Try "fix typecheck errors"\`) dim in an empty box, and a plain-text read can't tell it f…" [`skills/remote-session/sections/session-details.md:6`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/session-details.md#L6)
- "**Know where it runs.** It works in Claude Code only: the plugin's top-level \`bin/\` keeps it out of claude.ai Chat and Cowork, which refuse a plugin that has one. Tested on Claude Code 2.1.325 (the n…" [`skills/remote-session/sections/setup.md:5`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/setup.md#L5)

</details>

<details><summary><b>Code style and comments</b> · 3 · "**`--title T` names the session in Remote Control** (it app…"</summary>

- "**\`--title T\` names the session in Remote Control** (it applies with \`--remote-control\`; one nonempty line; an empty or multi-line one is exit 64). Without it the name is \`&lt;host>-&lt;name>\`. A launcher …" [`skills/remote-session/SKILL.md:50`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/SKILL.md#L50)
- "**An open menu is acted on, not refused.** \`rc off\` moves the pointer to \`Disconnect this session\` and presses Enter, and succeeds only on the disconnected line; \`rc on\` presses Escape and says it is…" [`skills/remote-session/sections/remote-control.md:11`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/remote-control.md#L11)
- "One line per session: \`reloaded\`, \`skipped (...; retry later)\`, \`not Claude Code\`, or \`unconfirmed\` (typed once, never again: read it with \`screen\`). \`reload &lt;name>\` exits 0 reloaded, 1 skipped, 5 un…" [`skills/remote-session/sections/session-details.md:4`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/session-details.md#L4)

</details>

<details><summary><b>Commits and git</b> · 3 · "Name the launcher only in `.git/config` or an environment v…"</summary>

- "Name the launcher only in \`.git/config\` or an environment variable, never in a committed file." [`skills/remote-session/SKILL.md:117`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/SKILL.md#L117)
- "**\`send\` works by name** (\`claude -p … --cloud &lt;id>\`, no tmux) and returns once the message is sent. **No reply comes back.** A session reports by pushing to git (a branch or a shared file), so tell …" [`skills/remote-session/sections/cloud.md:11`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/cloud.md#L11)
- "\`clean &lt;dir>\` removes it with \`git worktree remove\` (never \`--force\`), and prints \`kept &lt;dir>: &lt;why>\` and exits 5 while its session runs, a process is in it, it has uncommitted or untracked files, or…" [`skills/remote-session/sections/start-options.md:10`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/start-options.md#L10)

</details>

<details><summary><b>Pushes and releases</b> · 1 · "**The session's checkout has an `origin` it can push to,** …"</summary>

- "**The session's checkout has an \`origin\` it can push to,** because \`cloud\` passes \`--ref\`. Without \`--ref\`, a start that can't use the GitHub repo (the Claude GitHub App not installed on it, GitHub n…" [`skills/remote-session/sections/cloud.md:8`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/cloud.md#L8)

</details>

<details><summary><b>Reviews and audits</b> · 4 · "**`--allow RULE` grants one permission rule to that session…"</summary>

- "**\`--allow RULE\` grants one permission rule to that session only**, such as \`--allow 'Bash(make test)'\`, and repeats. It goes in the session's own settings file as \`permissions.allow\`, so nothing in …" [`skills/remote-session/SKILL.md:49`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/SKILL.md#L49)
- "**Slash commands** (\`/clear\`, \`/help\`) run locally and fire no prompt event, so \`send\` returns after a second with \`sent (a slash command …)\`; read the result with \`screen\`. \`send\` refuses while a di…" [`skills/remote-session/SKILL.md:79`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/SKILL.md#L79)
- "A reviewer's own test does the same: never the default server or a caller's." [`skills/remote-session/sections/checks.md:37`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/checks.md#L37)
- "\`rc\` takes the short name \`start\` was given (\`review-1\`), not the tmux name (\`rs-review-1\`; that answers \`missing\`)." [`skills/remote-session/sections/remote-control.md:5`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/remote-control.md#L5)

</details>

<details><summary><b>Models and subagents</b> · 13 · "**Preflight before any run that costs something**, with the…"</summary>

- "**Preflight before any run that costs something**, with the model you'll use. It checks tmux, python3, the standard tools it calls with no fallback, the claude binary, that claude reports itself logg…" [`skills/remote-session/SKILL.md:41`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/SKILL.md#L41)
- "**\`--mode\` is required,** so nothing picks one silently (a host's shell may wrap \`claude\` with a mode of its own): \`auto\`, \`default\`, \`manual\`, \`acceptEdits\`, \`dontAsk\`, \`plan\` or \`bypassPermissions\`…" [`skills/remote-session/SKILL.md:43`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/SKILL.md#L43)
- "**Default model.** \`start\` and \`preflight\` take \`--model\`, else \`$REMOTE_SESSION_MODEL\`. With neither, \`start\` passes no \`--model\` to claude, so the session runs on the default a session started by h…" [`skills/remote-session/SKILL.md:53`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/SKILL.md#L53)
- "**Less common start options are in \`sections/start-options.md\`; read it before using \`--settings\`, \`--agent\`, \`--advisor\`, \`--tmux-name\`, \`--session-name\` or \`--workspace provider-worktree\` (and \`cle…" [`skills/remote-session/SKILL.md:54`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/SKILL.md#L54)
- "**\`limit\` (exit 7) is a session stopped at its usage limit.** A turn cut off by a limit fires no hook and draws no done line, so this one is read from the screen: the last line above the prompt box i…" [`skills/remote-session/SKILL.md:64`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/SKILL.md#L64)
- "Before starting or messaging a cloud session (\`remote-session cloud\`), read \`sections/cloud.md\`: what the folder needs, why a private repo cannot be cloned by the host, \`--clone\`, \`--github\`, \`--mode…" [`skills/remote-session/SKILL.md:130`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/SKILL.md#L130)
- "\`tests/live.sh\` in the plugin runs every command live on Haiku unless \`REMOTE_SESSION_MODEL\` names another (about a minute, cents): start, send, busy, idle, permission, multi-line, stop from each sta…" [`skills/remote-session/sections/checks.md:5`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/checks.md#L5)
- "\`tests/integration-start-model.sh\` (no default model)" [`skills/remote-session/sections/checks.md:19`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/checks.md#L19)
- "**\`--model\` is required** (\`claude -n &lt;label> --model M --ref &lt;branch> --cloud\`): an alias such as \`opus\` or \`sonnet\`, or a model id such as \`claude-opus-5-5\`. There's no default, so a session never …" [`skills/remote-session/sections/cloud.md:13`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/cloud.md#L13)
- "**Its title in the claude.ai/code list is \`--label\`, or \`&lt;name>\` without one,** never its first prompt (\`claude -n &lt;label> --model M --ref &lt;branch> --cloud\`). A label is one line of 1 to 80 bytes, in…" [`skills/remote-session/sections/cloud.md:14`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/cloud.md#L14)
- "**Run \`remote-session preflight --model M\`.** It checks tmux, python3, the standard tools it calls with no fallback (\`awk sed grep tr cut head tail wc date seq sleep paste cat mkdir chmod mv rm env p…" [`skills/remote-session/sections/setup.md:11`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/setup.md#L11)
- "\`--agent NAME\` is passed to claude as \`--agent NAME\` (letters, digits and \`._:-\`; anything else is exit 64). \`capabilities\` prints \`settings\` and \`agent\`, so a caller knows a host has them." [`skills/remote-session/sections/start-options.md:5`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/start-options.md#L5)
- "**\`--advisor M\`** gives a \`start\` session claude's advisor tool on model M (an alias or a model id), passed as \`--model\` is; none named, none passed. A pairing claude refuses fails the start in claud…" [`skills/remote-session/sections/start-options.md:6`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/start-options.md#L6)

</details>

<details><summary><b>Replies and reporting</b> · 8 · "**Messages go in as one bracketed paste,** so a multi-line …"</summary>

- "**Messages go in as one bracketed paste,** so a multi-line message is one message. \`send\` returns once the prompt event fires, so an \`idle\` straight after is truthful. Sent while the session is busy,…" [`skills/remote-session/SKILL.md:72`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/SKILL.md#L72)
- "**A text that is itself a prefix of a slash command is completed by Claude Code's menu.** \`send\` pastes the text and presses Enter, and for a bare \`/hel\` the menu picks \`/help\` on that Enter, so the …" [`skills/remote-session/SKILL.md:83`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/SKILL.md#L83)
- "**\`send\` refuses when the session is at a permission prompt,** because a paste and Enter there would answer the dialog. Read it with \`screen\`, then \`approve\` or \`deny\`. **Approve only what the owner …" [`skills/remote-session/SKILL.md:85`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/SKILL.md#L85)
- "**\`stop\`** cancels a dialog or interrupts a turn, and interrupts again, up to three times in all, when a message queued during the turn starts a new one. It clears the prompt box, sends \`/exit\`, answ…" [`skills/remote-session/SKILL.md:102`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/SKILL.md#L102)
- "Read this before using \`rc &lt;name> on|off|state\`, or when it answers \`dialog\`, \`unknown\` or "was off"." [`skills/remote-session/sections/remote-control.md:3`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/remote-control.md#L3)
- "**\`clear &lt;name> --older-than &lt;seconds>\` empties a stale draft, and never waits.** remote-session notes, when \`idle\` or \`clear\` reads the box, when it first saw this exact draft (a hash and a time in …" [`skills/remote-session/sections/session-details.md:5`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/session-details.md#L5)
- "**Onboard Claude Code on the host, once.** As the host's account, run \`mkdir -p runs && cd runs && claude\`, finish the first-run screens, answer Yes to trusting the folder, and type \`/exit\`. Without …" [`skills/remote-session/sections/setup.md:10`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/setup.md#L10)
- "The merge keeps remote-session's hooks (for an event both define, remote-session's entries come first and the caller's after), merges \`permissions\` key by key with \`--allow\`'s rules added to the allo…" [`skills/remote-session/sections/start-options.md:4`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/start-options.md#L4)

</details>

<details><summary><b>State and files</b> · 10 · "Before the first use on a host, or when `preflight` fails, …"</summary>

- "Before the first use on a host, or when \`preflight\` fails, read \`sections/setup.md\`: the numbered one-time steps (what the calling machine and the host need, naming the host, onboarding Claude Code o…" [`skills/remote-session/SKILL.md:37`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/SKILL.md#L37)
- "**\`&lt;dir>\` is relative to \`runs\` on the host, or absolute: inside \`runs\` or anywhere below the host account's home folder** (a caller's own worktree, such as \`proj/&lt;repo>-worktrees/&lt;name>\`). \`start\` a…" [`skills/remote-session/SKILL.md:42`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/SKILL.md#L42)
- "**State comes from hooks, not the screen.** \`start\` passes the session a settings file (its own, by \`--settings\`; nothing global changes) whose hooks append each event to \`remote-session/&lt;name>.event…" [`skills/remote-session/SKILL.md:57`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/SKILL.md#L57)
- "A caller finds it as a launcher on PATH (\`remote-session\`: the plugin's \`bin/\` is on PATH while it is enabled) and passes \`--title\` to \`start\`." [`skills/remote-session/SKILL.md:110`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/SKILL.md#L110)
- "It can also name the script by absolute path." [`skills/remote-session/SKILL.md:112`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/SKILL.md#L112)
- "**The record** is \`remote-session/&lt;name>.rc\`: \`start --remote-control\` writes \`on\`, every \`rc on\` or \`rc off\` that succeeds writes its result, and \`stop\` and a plain \`start\` remove it. \`rc state\` pri…" [`skills/remote-session/sections/remote-control.md:9`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/remote-control.md#L9)
- "**A switch made by hand is not in the record.** After one, once its screen line has scrolled away, the record can be wrong. \`rc off\` is not fooled, since it never trusts the record. \`rc on\`, or any s…" [`skills/remote-session/sections/remote-control.md:15`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/remote-control.md#L15)
- "**\`start\` writes the host's \`.claude.json\`** to accept folder trust for the start folder; a concurrent write to that file by another process can be lost." [`skills/remote-session/sections/setup.md:16`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/setup.md#L16)
- "**With a host configured, a command about an existing session tries a same-named local session first.** When only the file names the host and it isn't \`local\`, \`send\`, \`approve\`, \`deny\`, \`idle\`, \`scr…" [`skills/remote-session/sections/setup.md:17`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/setup.md#L17)
- "**\`--tmux-name N\` and \`--session-name T\` name the session your way.** The tmux session is \`N\` itself, in place of \`rs-&lt;name>\`, and \`N\` is the name \`send\`, \`idle\`, \`screen\`, \`stop\` and \`list\` take aft…" [`skills/remote-session/sections/start-options.md:7`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/start-options.md#L7)

</details>

<details><summary><b>Network</b> · 24 · "**`start` restarts claude once when it shows `✔ Update inst…"</summary>

- "**\`start\` restarts claude once when it shows \`✔ Update installed · Restart to apply\`** on its first screen, before the prompt is sent, so the session runs the installed version: \`/exit\`, up to 10 s f…" [`skills/remote-session/SKILL.md:51`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/SKILL.md#L51)
- "**\`--resume ID\` starts the session on an earlier conversation** (\`claude --resume ID\`), with everything a fresh start sets up: the plain editor, prompt suggestions off, the send-confirm hooks, \`DISAB…" [`skills/remote-session/SKILL.md:52`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/SKILL.md#L52)
- "The interface is the command lines above, and the exit codes are the contract: \`idle\` exits 0 idle, 1 busy, 2 permission, 3 exited, 4 missing, 6 typed, 7 limit, 9 dialog (\`send\` and \`rc\` exit 9 too, …" [`skills/remote-session/SKILL.md:113`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/SKILL.md#L113)
- "With it on, the session is named \`--title\`, else \`&lt;host>-&lt;session>\`, so it is findable on claude.ai, and \`start\` prints the banner's remote-control line: watch for \`/rc connecting…\` becoming \`/remote…" [`skills/remote-session/SKILL.md:122`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/SKILL.md#L122)
- "Run it after changing the script, and whenever a host's Claude Code updates: a passing run records the host's \`claude --version\` in \`live-passed-version\`, and \`start\` prints one warning, never a refu…" [`skills/remote-session/sections/checks.md:8`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/checks.md#L8)
- "Offline, with no host and no network:" [`skills/remote-session/sections/checks.md:12`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/checks.md#L12)
- "\`tests/unit-local-args.sh\` (what the local side refuses before ssh, with \`--model\`, \`--advisor\`, \`--title\` and \`--resume\` among it, the synopsis against the parser, the approve wording, the capabilit…" [`skills/remote-session/sections/checks.md:13`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/checks.md#L13)
- "The scripts not named here (the rest of \`tests/\` but \`live.sh\` and \`cloud-live.sh\`) are offline too, and \`bash run-tests.sh\` runs them all. \`tests/unit-stop-deny.sh\` drives \`stop\`'s way out and \`deny…" [`skills/remote-session/sections/checks.md:35`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/checks.md#L35)
- "Every offline test is named for its tier, \`unit-\`, \`integration-\` or \`functional-\`, and \`tests/README.md\` says what belongs in each: a unit test starts no tmux, ssh or claude, real or fake, and the u…" [`skills/remote-session/sections/checks.md:37`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/checks.md#L37)
- "**The folder needs commits and an \`https://github.com/\` origin.** That's the origin as configured (\`git config remote.origin.url\`), so a host \`url.insteadOf\` rule that sends it over ssh doesn't trip …" [`skills/remote-session/sections/cloud.md:5`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/cloud.md#L5)
- "\`--clone URL\` clones into \`&lt;dir>\`, which must not exist yet (any URL the host can clone), and \`--github URL\` then points that fresh clone's \`origin\` at the GitHub repo the session should clone. \`--gi…" [`skills/remote-session/sections/cloud.md:6`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/cloud.md#L6)
- "The host itself needs no GitHub credentials, and usually has none, so **it can't \`--clone\` a private GitHub repo** by either URL form (\`https://\` stops at "could not read Username", \`git@\` needs an s…" [`skills/remote-session/sections/cloud.md:7`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/cloud.md#L7)
- "**Use a private repo.** \`cloud\` refuses a clone URL, origin or \`--github\` URL that matches the never-github list, and a checkout whose root commit it lists (see Setup). Whatever the session is to rea…" [`skills/remote-session/sections/cloud.md:9`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/cloud.md#L9)
- "**\`list\`** shows cloud names as \`&lt;name> cloud &lt;url>\`." [`skills/remote-session/sections/cloud.md:15`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/cloud.md#L15)
- "**The calling machine** (the one that runs \`remote-session\`): bash 3.2 or newer (a Mac's stock bash works) and ssh, and python3 for \`--settings\`. With the host \`local\` it also needs tmux." [`skills/remote-session/sections/setup.md:6`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/setup.md#L6)
- "**The host** (the machine the sessions run on): Linux with GNU coreutils, over ssh or as \`local\`; a Mac only as \`local\` (the machine you are on), not as an ssh host. It needs tmux, python3 and \`claud…" [`skills/remote-session/sections/setup.md:7`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/setup.md#L7)
- "**An ssh destination** this machine reaches without a password prompt (\`ssh -o BatchMode=yes &lt;host> true\` works). Put it in \`host\` (\`$XDG_CONFIG_HOME/remote-session/host\` when that is set), or set \`R…" [`skills/remote-session/sections/setup.md:8`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/setup.md#L8)
- "**Or \`local\`:** sessions run on this machine, with no ssh: the same commands, exit codes and state files. It works on Linux and on a Mac with tmux and python3. The folder whose trust is pre-accepted …" [`skills/remote-session/sections/setup.md:9`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/setup.md#L9)
- "**A tmux socket:** \`REMOTE_SESSION_TMUX_SOCKET\`, else \`tmux-socket\` in that same folder, names the tmux server (\`tmux -L &lt;name>\`) the host's sessions run on, over ssh as well as locally. Unset, they …" [`skills/remote-session/sections/setup.md:22`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/setup.md#L22)
- "**\`never-github\`:** one text per line; a \`#\` starts a comment, on a line of its own or after the text, and spaces around the text are ignored. \`cloud\` refuses a clone URL, origin or \`--github\` URL th…" [`skills/remote-session/sections/setup.md:23`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/setup.md#L23)
- "**\`--settings FILE|JSON\` passes the caller's settings to the session, and \`--agent NAME\` runs it as that agent.** claude takes \`--settings\` once and remote-session's own hooks must always load, so th…" [`skills/remote-session/sections/start-options.md:3`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/start-options.md#L3)
- "**\`--workspace provider-worktree\` gives the session a worktree of a base clone, in place of a run folder.** \`&lt;dir>\` is then \`&lt;main>\`: a repo URL (any form, \`git@github.com:o/r.git\`, \`https://github.c…" [`skills/remote-session/sections/start-options.md:8`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/start-options.md#L8)
- "\`start\` fetches that remote, then runs \`git worktree add --detach &lt;base>worktrees/&lt;name>\` at the remote's default branch (the base's own \`HEAD\` when the base has no remote, that remote has no default…" [`skills/remote-session/sections/start-options.md:9`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/start-options.md#L9)
- "**\`--with-plugin\` is a deprecated alias that goes in a later release.** It merges the plugin named in the host's \`with-plugin\` (one \`&lt;name>@&lt;marketplace>\` line) into the folder's \`.claude/settings.lo…" [`skills/remote-session/sections/start-options.md:11`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/start-options.md#L11)

</details>

<details><summary><b>Safety and permissions</b> · 2 · "Sessions are tmux sessions named `rs-&lt;name&gt;`, each running …"</summary>

- "Sessions are tmux sessions named \`rs-&lt;name>\`, each running \`claude\` in a login shell, launched with \`DISABLE_AUTOUPDATER=1\`. (A login shell is no longer what supplies auth: every shell gets that from…" [`skills/remote-session/SKILL.md:9`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/SKILL.md#L9)
- "**To wait for a session,** poll \`idle\` no faster than every 30 to 60 seconds; \`permission\` means it's waiting on someone, and \`limit\` that it's waiting on its usage limit to reset." [`skills/remote-session/SKILL.md:94`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/SKILL.md#L94)

</details>

<details><summary><b>other</b> · 11 · "It is never `host:name`; a value like `box:session-a` is re…"</summary>

- "It is never \`host:name\`; a value like \`box:session-a\` is refused (exit 5) with \`give 'session-a'\`." [`skills/remote-session/SKILL.md:33`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/SKILL.md#L33)
- "\`&lt;name>\` is the session name alone: the one \`start\` was given, or its \`--tmux-name N\`, which later commands use instead." [`skills/remote-session/SKILL.md:33`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/SKILL.md#L33)
- "**\`rc\`'s menu, record and "was off" cases are in \`sections/remote-control.md\`; read it before using \`rc off\` on a session whose banner may have scrolled away.**" [`skills/remote-session/SKILL.md:55`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/SKILL.md#L55)
- "**\`reload\`, \`clear\` and \`screen\`'s dim-text handling are in \`sections/session-details.md\`; read it before using \`reload\`, \`reload --all\` or \`clear\`, or when \`screen\` or \`idle\` shows a draft or ghost …" [`skills/remote-session/SKILL.md:56`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/SKILL.md#L56)
- "It needs a full \`claude auth login\` on the host." [`skills/remote-session/SKILL.md:126`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/SKILL.md#L126)
- "Under token auth (\`CLAUDE_CODE_OAUTH_TOKEN\`) the banner says \`/rc failed\` and \`/usage\` shows no limit bars. \`/usage\` needs more than 5 seconds to render before a \`screen\` catches it." [`skills/remote-session/SKILL.md:126`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/SKILL.md#L126)
- "The never-github list and a cloud name's refusals are there too." [`skills/remote-session/SKILL.md:130`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/SKILL.md#L130)
- "Run it after changing \`cloud\`." [`skills/remote-session/sections/checks.md:8`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/checks.md#L8)
- "The host only launches it." [`skills/remote-session/sections/cloud.md:3`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/cloud.md#L3)
- "**\`idle\`, \`approve\`, \`deny\` and \`screen\` refuse a cloud name** (exit 5): there's no API for them. \`stop\` only forgets the record. The session keeps running until it's archived on claude.ai. Cloud mac…" [`skills/remote-session/sections/cloud.md:12`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/cloud.md#L12)
- "**\`reload --all\` types \`/reload-plugins\` into every Claude Code pane on the host** that is idle with an empty prompt, not only the ones remote-session started." [`skills/remote-session/sections/setup.md:18`](https://github.com/jerrydboonstra/remote-session-dev/blob/remote-session-v0.5.25/skills/remote-session/sections/setup.md#L18)

</details>

No reader's rules were read: this report lists facts only and carries no verdict.
