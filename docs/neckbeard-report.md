# 🔍 remote-session

`2027-01-01` · [jerrydboonstra/remote-session](https://github.com/jerrydboonstra/remote-session) 0.9.0 @ `remote-session-v0.9.0` · made by neckbeard 2.1.1

**Contents**

1. [How it affects everyone](#how-it-affects-everyone) and [How it affects you](#how-it-affects-you): cost, reach, state and live surface at a glance; then how to check the plugin against your own rules. Carries a judgement: the colours.
2. [What it adds](#what-it-adds): what the plugin loads, injects and may leave on disk, written by code. No judgement.
3. [Where it takes a position](#where-it-takes-a-position): every place it tells the model what to do, by topic, in its own words. No judgement.

---

**1 · Summary · carries a judgement**

## How it affects everyone

| | Row | In short |
|---|---|---|
| 🟩 | Cost | adds 579 characters to every session, ~145 tokens (579 characters of skill descriptions, 0 agent descriptions, 0 rule files, 0 hook text) |
| 🟩 | Reach | on demand only |
| 🟧 | Leaves state | 9 files write state (to: unknown); 1 more mentions a home or config path, no write seen |
| 🟩 | Live surface | no hook commands, MCP servers or mods found |
| 🟩 | Read completeness | read in full |

- **Leaves state**: the files are listed in the "State it may leave" card under [What it adds](#what-it-adds).
- **What they write** (a line added by remote-session, not by neckbeard): [What it leaves and how to remove it](cleanup.md).

<details><summary><b>How the colours are set</b></summary>

The colours follow written rules. Each is checked top to bottom, and the first match wins. A row whose input was not read in full is never 🟩.

- Cost: 🟩 under 2,000; 🟨 2,000 to 7,999; 🟧 8,000 to 31,999; 🟥 32,000 and over. Size counts skill and agent descriptions in characters (a skill that sets disable-model-invocation loads only when called by name, so its description is left out), and rule files and hook-injected text in bytes (the dossier's own units), so a total that holds both says "characters and bytes"; text a hook builds at run time counts as at least its known size. Hook text counts twice when hooks reach subagents. An entry that was refused or has no usable size counts as 0.
- Reach: 🟥 a hook and hooks reach subagents; 🟨 a hook, a Claude Code mod or a rule file (every main session); 🟩 neither (on demand only).
- Leaves state: 🟧 one or more files in which the scan sees a write, with where each goes; 🟨 no write seen but a file mentions a home or config path, or nothing found and the scan was partial or failed; 🟩 nothing found by a full scan. device: a write to a device, such as the null device, not to a file. unknown: a write whose target this scan can't work out from the code's text.
- Live surface: 🟥 a hook or MCP command runs ssh, mosh, telnet, rsh, rlogin (each a remote shell); 🟧 any MCP server, any Claude Code mod, a hook running curl, wget, nc or holding an http:// or https:// URL, or a hook command too long to read; 🟨 any hook command; 🟩 none. A command word is the first word of each piece, cut at newlines and at | && || ; & outside quotes, after NAME=value words, by basename; an MCP server's command is compared by its first word and each of its args whole, by basename. The scan does not search inline code (bash -c, node -e), hook script bodies, or commands behind a wrapper (sudo, timeout, command, nohup, exec, xargs, ( ), { }, !, $( ) or backticks).
- Read completeness: 🟩 read in full; 🟨 partly read; 🟥 something unread.

</details>

## How it affects you

This report doesn't know your rules. To see what this plugin duplicates, what it conflicts with and what it adds for you, paste this into Claude Code:

```
Use neckbeard to vet this plugin against my rules: https://github.com/jerrydboonstra/remote-session (version 0.9.0). If neckbeard isn't installed, install it first from the marketplace jerrydboonstra/neckbeard.
```

Or from a shell:

```
claude plugin marketplace add jerrydboonstra/neckbeard
claude plugin install neckbeard@neckbeard
claude "Use neckbeard to vet this plugin against my rules: https://github.com/jerrydboonstra/remote-session (version 0.9.0)."
```

It runs in your own Claude session and uses your plan.

---

**2 · Facts · written by code · no judgement**

## What it adds

🟢 read in full · 🟡 partly read · 🔴 something unread · the State card shows its summary row's colour

<details><summary>🟢 <b>Injects</b> · 1 skill · ~4988 tokens on demand · ~579 chars of skill descriptions every session · hook text read in full</summary>

- Skills:
  - remote-session: description every session (579 chars); the file on demand (19954 bytes, ~4988 tokens)
  - Skill folders named only in a marketplace's listing were not checked.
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

<details><summary>🟧 <b>State it may leave</b> · 9 files write state; 1 file mentions a home or config path</summary>

- Writes (9):
  - assets/how-it-works.draw.py (to: unknown)
  - lib/caller-1-helpers.sh (to: unknown); also names: state or cache dir, temp
  - lib/host-0-mod.sh (to: unknown)
  - lib/host-1-helpers.sh (to: unknown); also names: settings, state or cache dir, home folder
  - lib/host-2-cloud.sh (to: unknown); also names: settings, home folder, temp
  - lib/host-2-codex.sh (to: unknown)
  - lib/host-2-screen.sh (to: unknown)
  - lib/host-3-commands.sh (to: unknown); also names: state or cache dir, home folder, temp
  - run-tests.sh (to: unknown); also names: temp
- Mentions a home or config path, no write seen (1):
  - bin/remote-session

</details>

<details><summary>🟢 <b>Reaches outside the session</b> · no MCP servers</summary>

- MCP servers: none

</details>

<details><summary>🟢 <b>Source</b> · plugin · remote-session 0.9.0 from plugin.json · commit remote- · no marketplace</summary>

- Kind: plugin
- Name: remote-session (from plugin.json)
- Version: 0.9.0 (from plugin.json)
- plugin.json:
  - name and version, shown above
- Marketplace: none
- Commit: remote-session-v0.9.0

</details>

Load timing is how Claude Code loads skills, not measured here. Tokens are estimated as bytes / 4; where the inventory fell back to a character count, "bytes" counts characters.

---

**3 · Positions · the plugin's own words · no judgement**

## Where it takes a position

> Read from the plugin's instruction files (skills, commands, agents, rule files) and from the template text of hooks that build their output at run time. Text a hook injects from elsewhere, or builds in code, is not quoted. Topics come from a fixed list, grouped by code, with no judgement.

<details><summary><b>Persona and activation</b> · 3 · "Start with `--mode auto`; `--mode default` makes each permi…"</summary>

- "Start with \`--mode auto\`; \`--mode default\` makes each permission prompt wait for you. \`bypassPermissions\` skips every prompt: use it only when the owner asked." [`skills/remote-session/SKILL.md:42`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/SKILL.md#L42)
- "**The pane gets the tmux server's environment, not yours,** so an environment variable set by the caller doesn't reach \`claude --cloud\`. Every pane, cloud or not, first drops \`CLAUDECODE\`, \`CLAUDE_*\`…" [`skills/remote-session/sections/cloud.md:21`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/cloud.md#L21)
- "**Start with \`--mode auto\`** (the session works without stopping at each permission prompt). Pick \`--mode default\` (Claude Code's normal mode: it asks before it uses a tool) when you want each prompt…" [`skills/remote-session/sections/setup.md:17`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/setup.md#L17)

</details>

<details><summary><b>Asking vs proceeding</b> · 2 · "**`rc off` with no screen line asks the session, and never …"</summary>

- "**\`rc off\` with no screen line asks the session, and never trusts the record.** A record can be wrong, and \`/remote-control\` on a session that is off switches it on, so \`rc off\` sends \`/remote-contro…" [`skills/remote-session/sections/remote-control.md:15`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/remote-control.md#L15)
- "**Two of a name:** a name running on more than one of these servers is refused (5), and the error names them. \`clean\` only asks whether it runs." [`skills/remote-session/sections/setup.md:30`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/setup.md#L30)

</details>

<details><summary><b>Scope and size of changes</b> · 3 · "This plugin is remote-session's one home; a caller carries …"</summary>

- "This plugin is remote-session's one home; a caller carries no copy of its own." [`skills/remote-session/SKILL.md:121`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/SKILL.md#L121)
- "It always ends off. \`rc on\` still trusts a record of on and says "already on" without sending anything." [`skills/remote-session/sections/remote-control.md:15`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/remote-control.md#L15)
- "**Tools off:** \`--no-tools\` disables every listed MCP server and all plugins, plus \`apps\`, \`browser_use\`, \`browser_use_external\`, \`computer_use\` and \`in_app_browser\`. MCP server names are read on the…" [`skills/remote-session/sections/start-options.md:12`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/start-options.md#L12)

</details>

<details><summary><b>Tests</b> · 15 · "**`typed` (exit 6) is an idle session whose prompt box hold…"</summary>

- "**\`typed\` (exit 6) is an idle session whose prompt box holds a draft.** \`idle\` says \`typed\` in place of \`idle\` when the box holds text this launcher did not send (the owner's half-written message; di…" [`skills/remote-session/SKILL.md:70`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/SKILL.md#L70)
- "**\`send\` refuses (exit 5) when the prompt box already holds text,** since a paste would join the owner's draft and the Enter would send both. The message says a draft is there and how long it is, not…" [`skills/remote-session/SKILL.md:92`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/SKILL.md#L92)
- "**Interrupts fire no hook** (Esc, Ctrl-C, a prompt denied by hand or by \`deny\`, which logs a \`Denied\` event). When the last event is a busy or \`Denied\` one at least 5 seconds old, or a permission one…" [`skills/remote-session/SKILL.md:107`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/SKILL.md#L107)
- "**\`start\` passes \`--remote-control\` only when you pass \`--remote-control\`** (since 0.4.6; before it was the other way round, and every probe and test session sent the owner a "ready" notice). \`--no-r…" [`skills/remote-session/SKILL.md:135`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/SKILL.md#L135)
- "**Anyone writing tests or reviewing code: never point the script or a test at a host's real tmux server.** Before writing or running tests, or reviewing a change to the script, read \`sections/checks.…" [`skills/remote-session/SKILL.md:145`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/SKILL.md#L145)
- "**Anyone writing tests or reviewing code: never point the script or a test at a host's real tmux server.** Run the offline tests (each integration and functional test makes a throwaway server under i…" [`skills/remote-session/sections/checks.md:3`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/checks.md#L3)
- "To run it against another host, from the remote-session plugin folder on the calling machine: \`REMOTE_SESSION_HOST=&lt;host> bash tests/live.sh\`. \`start\`'s warning names that command with its host." [`skills/remote-session/sections/checks.md:10`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/checks.md#L10)
- "\`tests/integration-idle-limit.sh\` (\`limit\`, exit 7)" [`skills/remote-session/sections/checks.md:25`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/checks.md#L25)
- "\`tests/integration-rc-real-path.sh\` (\`rc state\`, \`rc on\` and \`rc off\` end to end against a fake claude; the paid live run then checks only the real menu's bytes)" [`skills/remote-session/sections/checks.md:31`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/checks.md#L31)
- "\`tests/functional-workspace.sh\` (\`workspace\`, \`clean\` and \`start --workspace provider-worktree\` against a throwaway base clone)" [`skills/remote-session/sections/checks.md:33`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/checks.md#L33)
- "A session another session drives, a measured run and every probe or test session leave it off." [`skills/remote-session/sections/remote-control.md:21`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/remote-control.md#L21)
- "**\`reload\` sends \`/reload-plugins\`, and only to a session that can take it.** \`reload &lt;name>\` is for a session remote-session started; \`reload --all \[--socket S\]...\` is for every Claude Code pane on …" [`skills/remote-session/sections/session-details.md:3`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/session-details.md#L3)
- "**\`screen\` leaves out dim text in the prompt box.** Claude draws a suggested next prompt (and its placeholder, \`Try "fix typecheck errors"\`) dim in an empty box, and a plain-text read can't tell it f…" [`skills/remote-session/sections/session-details.md:13`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/session-details.md#L13)
- "**Know where it runs.** It works in Claude Code only: the plugin's top-level \`bin/\` keeps it out of claude.ai Chat and Cowork, which refuse a plugin that has one. Tested on Claude Code 2.1.346 (the n…" [`skills/remote-session/sections/setup.md:5`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/setup.md#L5)
- "**\`--plugin-dir PATH\` loads a plugin for one session, to test it.** It is claude's own flag, passed through: PATH is an absolute folder or \`.zip\` on the host the session runs on (never on this machin…" [`skills/remote-session/sections/start-options.md:46`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/start-options.md#L46)

</details>

<details><summary><b>Code style and comments</b> · 8 · "**`--title T` names the session in Remote Control** (it app…"</summary>

- "**\`--title T\` names the session in Remote Control** (it applies with \`--remote-control\`; one nonempty line; an empty or multi-line one is exit 64). Without it the name is \`&lt;host>-&lt;name>\`. A launcher …" [`skills/remote-session/SKILL.md:56`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/SKILL.md#L56)
- "**An open menu is acted on, not refused.** \`rc off\` moves the pointer to \`Disconnect this session\` and presses Enter, and succeeds only on the disconnected line; \`rc on\` presses Escape and says it is…" [`skills/remote-session/sections/remote-control.md:11`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/remote-control.md#L11)
- "If after \`/rename\` the session isn't idle with an empty prompt and no dialog within 3 seconds, nothing more is typed: the line says the name is set and Remote Control was not switched on (exit 5)." [`skills/remote-session/sections/remote-control.md:13`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/remote-control.md#L13)
- "One line per session: \`reloaded\`, \`skipped (...; retry later)\`, \`not Claude Code\`, or \`unconfirmed\` (typed once, never again: read it with \`screen\`). \`reload &lt;name>\` exits 0 reloaded, 1 skipped, 5 un…" [`skills/remote-session/sections/session-details.md:6`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/session-details.md#L6)
- "No-break spaces around a text are ignored too; a byte order mark and CR-only line endings are read as usual." [`skills/remote-session/sections/setup.md:37`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/setup.md#L37)
- "**Hand-started sessions:** use \`start --cli codex\`. When the launcher finds Codex and no Claude process in an unmarked window, \`idle\` and \`send\` exit 5 with a restart instruction, \`list\` shows \`codex…" [`skills/remote-session/sections/start-options.md:29`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/start-options.md#L29)
- "A host with no tackroom, or a scope \`tackroom status\` doesn't list as usable, is exit 5 with nothing made. A scope whose value can't be read at launch fails the start with tackroom's line." [`skills/remote-session/sections/start-options.md:48`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/start-options.md#L48)
- "\`start\` runs \`claude\` through the \`env\` command there, so a shell alias or function wrapping \`claude\` is not used. \`cloud\` takes none. \`capabilities\` prints \`secret\`." [`skills/remote-session/sections/start-options.md:50`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/start-options.md#L50)

</details>

<details><summary><b>Commits and git</b> · 5 · "Name the launcher only in `.git/config` or an environment v…"</summary>

- "Name the launcher only in \`.git/config\` or an environment variable, never in a committed file." [`skills/remote-session/SKILL.md:128`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/SKILL.md#L128)
- "**\`send\` works by name** (\`claude -p … --cloud &lt;id>\`, no tmux) and returns once the message is sent. **No reply comes back.** A session reports by pushing to git (a branch or a shared file), so tell …" [`skills/remote-session/sections/cloud.md:11`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/cloud.md#L11)
- "**\`reply &lt;name>\`:** it fetches that branch on your machine (it needs \`git\` and read access to the repo, and never asks for a password) and prints the file for your latest prompt. Exit 0 prints the te…" [`skills/remote-session/sections/cloud.md:15`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/cloud.md#L15)
- "\`clean &lt;dir>\` removes it with \`git worktree remove\` (never \`--force\`), and prints \`kept &lt;dir>: &lt;why>\` and exits 5 while its session runs, a process is in it, it has uncommitted or untracked files, or…" [`skills/remote-session/sections/start-options.md:57`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/start-options.md#L57)
- "A commit in HEAD's reflog that no remote branch has (a detached HEAD moved off it, a reset, an amend or a rebase) counts as unpushed too: \`git worktree remove\` deletes that reflog, so \`clean\` keeps t…" [`skills/remote-session/sections/start-options.md:58`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/start-options.md#L58)

</details>

<details><summary><b>Pushes and releases</b> · 3 · "**The session's checkout has an `origin` it can push to,** …"</summary>

- "**The session's checkout has an \`origin\` it can push to,** because \`cloud\` passes \`--ref\`. Without \`--ref\`, a start that can't use the GitHub repo (the Claude GitHub App not installed on it, GitHub n…" [`skills/remote-session/sections/cloud.md:8`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/cloud.md#L8)
- "**With \`cloud --replies\`, the reply comes back through git, and \`reply &lt;name>\` prints it.** A session can forget to push, or its push can be refused (no write access, branch protection), and then \`re…" [`skills/remote-session/sections/cloud.md:12`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/cloud.md#L12)
- "**The footer:** \`cloud\` and \`send\` add a fixed footer asking the session to write its final answer to a file outside its checkout (\`rs-reply-&lt;token>-&lt;n>.md\` on the cloud machine) and run one shell bl…" [`skills/remote-session/sections/cloud.md:13`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/cloud.md#L13)

</details>

<details><summary><b>Reviews and audits</b> · 6 · "**`--allow RULE` grants one permission rule to that session…"</summary>

- "**\`--allow RULE\` grants one permission rule to that session only**, such as \`--allow 'Bash(make test)'\`, and repeats. It goes in the session's own settings file as \`permissions.allow\`, so nothing in …" [`skills/remote-session/SKILL.md:55`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/SKILL.md#L55)
- "**Slash commands** (\`/clear\`, \`/help\`) run locally and fire no prompt event, so \`send\` returns after a second with \`sent (a slash command …)\`; read the result with \`screen\`. \`send\` refuses while a di…" [`skills/remote-session/SKILL.md:87`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/SKILL.md#L87)
- "A reviewer's own test does the same: never the default server or a caller's." [`skills/remote-session/sections/checks.md:37`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/checks.md#L37)
- "\`rc\` takes the short name \`start\` was given (\`review-1\`), not the tmux name (\`rs-review-1\`; that answers \`missing\`)." [`skills/remote-session/sections/remote-control.md:5`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/remote-control.md#L5)
- "\`cloud\` matches these lines in any case, since GitHub ignores case in owner and repo names. A \`never-github\` that is there but can't be read as a file (mode 000, a folder) stops \`cloud\` with exit 5." [`skills/remote-session/sections/setup.md:38`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/setup.md#L38)
- "**Mode:** \`auto\` uses \`--approve-for-me\` (workspace-write, with automatic approval review); \`default\` uses workspace-write and on-request approval, and a person answers the approvals; \`plan\` uses rea…" [`skills/remote-session/sections/start-options.md:8`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/start-options.md#L8)

</details>

<details><summary><b>Models and subagents</b> · 19 · "**Preflight before any run that costs something:** checks t…"</summary>

- "**Preflight before any run that costs something:** checks tmux, python3, standard tools and the chosen provider. A failure is the answer; don't work around it. Every Claude \`preflight\` makes one smal…" [`skills/remote-session/SKILL.md:46`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/SKILL.md#L46)
- "**\`--mode\` is required,** so nothing picks one silently (a host's shell may wrap \`claude\` with a mode of its own): \`auto\`, \`default\`, \`manual\`, \`acceptEdits\`, \`dontAsk\`, \`plan\` or \`bypassPermissions\`…" [`skills/remote-session/SKILL.md:49`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/SKILL.md#L49)
- "**Claude default model.** \`start\` and \`preflight\` take \`--model\`, else \`$REMOTE_SESSION_MODEL\`. With neither, \`start\` passes no \`--model\` to claude, so the session runs on the default a session start…" [`skills/remote-session/SKILL.md:58`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/SKILL.md#L58)
- "**Less common start options are in \`sections/start-options.md\`; read it before using \`--settings\`, \`--agent\`, \`--advisor\`, \`--tmux-name\`, \`--session-name\` or \`--workspace provider-worktree\` (and \`cle…" [`skills/remote-session/SKILL.md:59`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/SKILL.md#L59)
- "**\`limit\` (exit 7) is a session stopped at its usage limit.** A turn cut off by a limit fires no hook and draws no done line, so this one is read from the screen: the wait under the box, or a stop no…" [`skills/remote-session/SKILL.md:71`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/SKILL.md#L71)
- "Before starting or messaging a cloud session (\`remote-session cloud\`), read \`sections/cloud.md\`: what the folder needs, why a private repo cannot be cloned by the host, \`--clone\`, \`--github\`, \`--mode…" [`skills/remote-session/SKILL.md:141`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/SKILL.md#L141)
- "\`tests/live.sh\` in the plugin runs every command live on Haiku unless \`REMOTE_SESSION_MODEL\` names another (about a minute, cents): start, send, busy, idle, permission, multi-line, stop from each sta…" [`skills/remote-session/sections/checks.md:5`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/checks.md#L5)
- "\`tests/integration-start-model.sh\` (no default model)" [`skills/remote-session/sections/checks.md:19`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/checks.md#L19)
- "**\`--model\` is required** (\`claude -n &lt;label> --model M --ref &lt;branch> --cloud\`): an alias such as \`opus\` or \`sonnet\`, or a model id such as \`claude-opus-5-5\`. There's no default, so a session never …" [`skills/remote-session/sections/cloud.md:18`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/cloud.md#L18)
- "**Its title in the claude.ai/code list is \`--label\`, or \`&lt;name>\` without one,** never its first prompt (\`claude -n &lt;label> --model M --ref &lt;branch> --cloud\`). A label is one line of 1 to 80 bytes, in…" [`skills/remote-session/sections/cloud.md:19`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/cloud.md#L19)
- "**Run \`remote-session preflight --model M\` for Claude, or \`remote-session preflight --cli codex\`.** Both check tmux, python3 and the standard tools they call with no fallback (\`awk sed grep tr cut he…" [`skills/remote-session/sections/setup.md:12`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/setup.md#L12)
- "**Claude:** checks \`claude\` on the login PATH and its version (fails below 2.1.296), login, onboarding, folder trust and that the model answers. Every Claude \`preflight\` makes one small paid call, on…" [`skills/remote-session/sections/setup.md:13`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/setup.md#L13)
- "**Codex:** checks its version and login with no model call. It prints no account details or end date. It refuses \`--model\`, ignores a configured model, and skips Claude onboarding and folder trust. \`…" [`skills/remote-session/sections/setup.md:16`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/setup.md#L16)
- "**Host:** it needs Codex installed and signed in. Run \`remote-session preflight --cli codex\` to check its version and login without a model call; \`capabilities\` lists \`codex-preflight\`. It also check…" [`skills/remote-session/sections/start-options.md:7`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/start-options.md#L7)
- "**Model:** \`--model M\` passes \`-m M\`. Without it, Codex uses its own configuration. \`REMOTE_SESSION_MODEL\` and remote-session's \`model\` file apply only to Claude. If Codex shows a model retirement no…" [`skills/remote-session/sections/start-options.md:9`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/start-options.md#L9)
- "**Startup failures:** trust and login screens fail. A model retirement notice stops startup with exit 5 and leaves the notice unanswered. An unknown screen times out after \`REMOTE_SESSION_START_WAIT\`…" [`skills/remote-session/sections/start-options.md:19`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/start-options.md#L19)
- "\`--agent NAME\` is passed to claude as \`--agent NAME\` (letters, digits and \`._:-\`; anything else is exit 64). \`capabilities\` prints \`settings\` and \`agent\`, so a caller knows a host has them." [`skills/remote-session/sections/start-options.md:45`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/start-options.md#L45)
- "**\`--advisor M\`** gives a \`start\` session claude's advisor tool on model M (an alias or a model id), passed as \`--model\` is; none named, none passed. A pairing claude refuses fails the start in claud…" [`skills/remote-session/sections/start-options.md:51`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/start-options.md#L51)
- "**The advisor ends.** Claude Code turns the advisor off on January 5, 2027 UTC (January 20 for some organizations), so \`start\` says \`advisor M requested\` and warns on stderr. Setting \`CLAUDE_CODE_ENA…" [`skills/remote-session/sections/start-options.md:52`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/start-options.md#L52)

</details>

<details><summary><b>Replies and reporting</b> · 21 · "If `&lt;name&gt;` was started by hand, `idle`, `screen`, `send` a…"</summary>

- "If \`&lt;name>\` was started by hand, \`idle\`, \`screen\`, \`send\` and \`stop\` say so on stderr and leave it alone." [`skills/remote-session/SKILL.md:38`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/SKILL.md#L38)
- "**Messages go in as one bracketed paste,** so a multi-line message is one message. \`send\` returns once the prompt event fires, so an \`idle\` straight after is truthful. Sent while the session is busy,…" [`skills/remote-session/SKILL.md:79`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/SKILL.md#L79)
- "**A text that is itself a prefix of a slash command is completed by Claude Code's menu.** \`send\` pastes the text and presses Enter, and for a bare \`/hel\` the menu picks \`/help\` on that Enter, so the …" [`skills/remote-session/SKILL.md:91`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/SKILL.md#L91)
- "**\`send\` refuses when the session is at a permission prompt,** because a paste and Enter there would answer the dialog. Read it with \`screen\`, then \`approve\` or \`deny\`. **Approve only what the owner …" [`skills/remote-session/SKILL.md:93`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/SKILL.md#L93)
- "**\`stop\`** cancels a dialog or interrupts a turn, and interrupts again, up to three times in all, when a message queued during the turn starts a new one. It clears the prompt box, sends \`/exit\`, answ…" [`skills/remote-session/SKILL.md:113`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/SKILL.md#L113)
- "**The branch:** \`remote-session-replies\` in the session's repo holds one file per prompt, \`&lt;name>-&lt;token>/&lt;n>.md\`. It shares no history with the code and nothing merges it. remote-session never delet…" [`skills/remote-session/sections/cloud.md:14`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/cloud.md#L14)
- "**Who can read it:** anyone who can read the repo can read the replies, and the branch history keeps them. \`cloud --replies\` warns on stderr when the repo is public, and says so when it can't tell. A…" [`skills/remote-session/sections/cloud.md:16`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/cloud.md#L16)
- "Read this before using \`rc &lt;name> on|off|state\`, or when it answers \`dialog\`, \`unknown\` or "was off"." [`skills/remote-session/sections/remote-control.md:3`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/remote-control.md#L3)
- "One remote-session pastes text into a session at a time (\`send\`, \`rc\`, \`start\`'s prompt, \`reload\` and the \`/exit\` of \`stop\` and of a restart); \`clear\`, \`approve\` and \`deny\` send keys outside it. A re…" [`skills/remote-session/sections/session-details.md:5`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/session-details.md#L5)
- "**\`clear &lt;name> --older-than &lt;seconds>\` empties a stale draft, and never waits.** remote-session notes, when \`idle\` or \`clear\` reads the box, when it first saw this exact draft (a hash and a time in …" [`skills/remote-session/sections/session-details.md:7`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/session-details.md#L7)
- "A session that is up but has no events file (one remote-session didn't start) prints \`no submit record; left\`, also exit 6, and is never cleared, however old its draft: nothing can show it was not su…" [`skills/remote-session/sections/session-details.md:9`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/session-details.md#L9)
- "**A suspended session takes no keys.** Ctrl-Z in a session's window stops Claude and leaves its shell in front, where typed text would run as a command. While Claude is suspended, \`send\`, \`approve\`, …" [`skills/remote-session/sections/session-details.md:12`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/session-details.md#L12)
- "\`usage \[--json\]\` prints the Claude plan's 5-hour and weekly use, each with its reset time, and how old the reading is and which session took it. It reads what the status mod wrote on the host, the ne…" [`skills/remote-session/sections/session-details.md:21`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/session-details.md#L21)
- "**Send results:** 0 means \`sent the message\` or \`queued (it was busy)\` (a queued message is not known to be read, and can be lost if the session ends first); 5 means refusal or no confirmation within…" [`skills/remote-session/sections/start-options.md:24`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/start-options.md#L24)
- "**Send limits:** a very fast answer can hide the sent line and busy interval, and many short lines can hide the draft's beginning above the screen. Either can return \`not confirmed\` even when text we…" [`skills/remote-session/sections/start-options.md:25`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/start-options.md#L25)
- "**State:** \`capabilities\` lists \`codex-idle\`. \`idle\` reads the screen, checks a ready screen again after 0.5 seconds, and reports \`idle\` (0), \`busy\` (1), \`permission\` (2), \`exited\` (3), \`missing\` (4)…" [`skills/remote-session/sections/start-options.md:27`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/start-options.md#L27)
- "**Ending a session:** tmux checks that identity and ends only the matching session. remote-session never signals a process. It waits up to five seconds and reports any snapshot process still running,…" [`skills/remote-session/sections/start-options.md:30`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/start-options.md#L30)
- "**Failed starts:** cleanup uses the creation identity even if the mark or an early file write failed. Stderr ends with \`start-left: none\` once that session is gone, or \`running\` when tmux cannot conf…" [`skills/remote-session/sections/start-options.md:31`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/start-options.md#L31)
- "**Limits:** a process that left every pane's tree before the snapshot is not listed. The report can race with process exits, but it never authorizes a signal. Commands on the same name at the same mo…" [`skills/remote-session/sections/start-options.md:32`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/start-options.md#L32)
- "The merge keeps remote-session's hooks (for an event both define, remote-session's entries come first and the caller's after), merges \`permissions\` key by key with \`--allow\`'s rules added to the allo…" [`skills/remote-session/sections/start-options.md:44`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/start-options.md#L44)
- "Caution: the session can read its own environment and print or save the value, and nothing is masked (\`tackroom run\`'s masking would take claude's terminal away, so remote-session gives the terminal …" [`skills/remote-session/sections/start-options.md:49`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/start-options.md#L49)

</details>

<details><summary><b>State and files</b> · 22 · "Before the first use on a host, or when `preflight` fails, …"</summary>

- "Before the first use on a host, or when \`preflight\` fails, read \`sections/setup.md\`: the numbered one-time steps (what the calling machine and the host need, naming the host, onboarding Claude Code o…" [`skills/remote-session/SKILL.md:42`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/SKILL.md#L42)
- "**Codex state:** with \`codex-idle\`, \`idle\` reads the screen without keys or file writes. \`dialog\` means read it: a menu or unknown screen, possibly busy. See \`sections/start-options.md\` for details." [`skills/remote-session/SKILL.md:62`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/SKILL.md#L62)
- "**State comes from hooks, not the screen.** \`start\` passes the session a settings file (its own, by \`--settings\`; nothing global changes) whose hooks append each event to \`remote-session/&lt;name>.event…" [`skills/remote-session/SKILL.md:64`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/SKILL.md#L64)
- "A caller finds it as a launcher on PATH (\`remote-session\`: the plugin's \`bin/\` is on PATH while it is enabled) and passes \`--title\` to \`start\`." [`skills/remote-session/SKILL.md:121`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/SKILL.md#L121)
- "It can also name the script by absolute path." [`skills/remote-session/SKILL.md:123`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/SKILL.md#L123)
- "**The record** is \`remote-session/&lt;name>.rc\`: \`start --remote-control\` writes \`on\`, every \`rc on\` or \`rc off\` that succeeds writes its result, and \`stop\` and a plain \`start\` remove it. \`rc state\` pri…" [`skills/remote-session/sections/remote-control.md:9`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/remote-control.md#L9)
- "**A switch made by hand is not in the record.** After one, once its screen line has scrolled away, the record can be wrong. \`rc off\` is not fooled, since it never trusts the record. \`rc on\`, or any s…" [`skills/remote-session/sections/remote-control.md:17`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/remote-control.md#L17)
- "**The status mod.** On Claude Code 2.1.287 or later, \`start\` loads a small mod into the session with \`--plugin-dir\` (\`mod\`). The mod writes what the session is doing to \`&lt;name>.status\` beside the eve…" [`skills/remote-session/sections/session-details.md:14`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/session-details.md#L14)
- "The file is used only when it is whole, was written by the \`claude\` in the pane, and is no older than the events file. Otherwise \`idle\` reads the events and the screen, as it does without the mod. \`m…" [`skills/remote-session/sections/session-details.md:15`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/session-details.md#L15)
- "A permission prompt is confirmed on the screen, since approving by hand raises no mod event. \`/clear\` resets the mod's counts on the same \`SessionStart\` event the events file logs." [`skills/remote-session/sections/session-details.md:16`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/session-details.md#L16)
- "\`idle &lt;name> --why\` adds a second line: \`source: status|events|screen, &lt;status file age or why there is none>\`." [`skills/remote-session/sections/session-details.md:17`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/session-details.md#L17)
- "A host whose managed settings refuse \`--plugin-dir\` (\`disableSideloadFlags\`) gets one restart without the mod, and \`start\` prints \`plugin-dir: &lt;path> dropped: ...\`." [`skills/remote-session/sections/session-details.md:19`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/session-details.md#L19)
- "**Signing a provider in:** when \`preflight\` says not logged in, \`remote-session login &lt;name> claude\` (or \`codex\`) starts the provider's own sign-in in tmux session \`rs-login-&lt;name>\` and prints \`addre…" [`skills/remote-session/sections/setup.md:14`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/setup.md#L14)
- "**\`start\` writes the host's \`.claude.json\`** to accept folder trust for the start folder; a concurrent write to that file by another process can be lost." [`skills/remote-session/sections/setup.md:21`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/setup.md#L21)
- "**With a host configured, a command about an existing session tries a same-named local session first.** When only the file names the host and it isn't \`local\`, \`send\`, \`approve\`, \`deny\`, \`idle\`, \`scr…" [`skills/remote-session/sections/setup.md:23`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/setup.md#L23)
- "**More tmux servers: the file \`tmux-socket-also\`**, in the config folder of the machine you run remote-session from." [`skills/remote-session/sections/setup.md:26`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/setup.md#L26)
- "**Other commands:** \`list\` shows each session's socket. It also prints a \`&lt;tmux name> hand-started claude\` or \`hand-started codex\` line for a session on the chosen server or one of these that runs Cl…" [`skills/remote-session/sections/setup.md:31`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/setup.md#L31)
- "**Tools scope:** Codex's built-in shell and file tools still follow \`--mode\`; \`--no-tools\` does not remove them. MCP servers omitted from \`codex mcp list\` are outside server discovery and cannot be g…" [`skills/remote-session/sections/start-options.md:14`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/start-options.md#L14)
- "**Tools check:** before success or prompt delivery, \`codex mcp list\` with the same flags must show no enabled servers, and the pane process tree must show no tool servers. A failed check ends the cre…" [`skills/remote-session/sections/start-options.md:15`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/start-options.md#L15)
- "**Feature support:** before a tools-off launch, \`codex features list\` on the host must advertise both \`apps\` and \`plugins\`. A missing feature exits 5 and names it. Plugin names and config files are n…" [`skills/remote-session/sections/start-options.md:16`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/start-options.md#L16)
- "Inline JSON stays in remote-session's own arguments, where other users of the machine can read it, so pass a file when it holds secrets." [`skills/remote-session/sections/start-options.md:43`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/start-options.md#L43)
- "**\`--tmux-name N\` and \`--session-name T\` name the session your way.** The tmux session is \`N\` itself, in place of \`rs-&lt;name>\`, and \`N\` is the name \`send\`, \`idle\`, \`screen\`, \`stop\` and \`list\` take aft…" [`skills/remote-session/sections/start-options.md:53`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/start-options.md#L53)

</details>

<details><summary><b>Network</b> · 38 · "**`&lt;dir&gt;` is relative to the runs folder on the host (`runs…"</summary>

- "**\`&lt;dir>\` is relative to the runs folder on the host (\`runs\`, or the folder the host's \`runs\` file names: Setup step 4), or absolute: inside the runs folder or anywhere below the host account's home …" [`skills/remote-session/SKILL.md:47`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/SKILL.md#L47)
- "**\`--resume ID\` starts the session on an earlier conversation** (\`claude --resume ID\`), with everything a fresh start sets up: the plain editor, prompt suggestions off, the send-confirm hooks, \`DISAB…" [`skills/remote-session/SKILL.md:57`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/SKILL.md#L57)
- "The interface is the command lines above, and the exit codes are the contract: \`idle\` exits 0 idle, 1 busy, 2 permission, 3 exited, 4 missing, 6 typed, 7 limit, 9 dialog or question (\`send\` and \`rc\` …" [`skills/remote-session/SKILL.md:124`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/SKILL.md#L124)
- "**A failed \`start\` ends stderr with one last line, \`remote-session: start-left: none\`, \`running\` or \`unknown\`** (every exit but 0 and 64): none if no session it made is running, running if it couldn'…" [`skills/remote-session/SKILL.md:131`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/SKILL.md#L131)
- "With it on, the session is named \`--title\`, else \`&lt;host>-&lt;session>\`, so it is findable on claude.ai, and \`start\` prints the banner's remote-control line: watch for \`/rc connecting…\` becoming \`/remote…" [`skills/remote-session/SKILL.md:135`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/SKILL.md#L135)
- "Run it after changing the script, and whenever a host's Claude Code updates: a passing run records the host's \`claude --version\` in \`live-passed-version\`, and \`start\` prints one warning, never a refu…" [`skills/remote-session/sections/checks.md:8`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/checks.md#L8)
- "Offline, with no host and no network:" [`skills/remote-session/sections/checks.md:12`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/checks.md#L12)
- "\`tests/unit-local-args.sh\` (what the local side refuses before ssh, with \`--model\`, \`--advisor\`, \`--title\` and \`--resume\` among it, the synopsis against the parser, the approve wording, the capabilit…" [`skills/remote-session/sections/checks.md:13`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/checks.md#L13)
- "The scripts not named here (the rest of \`tests/\` but \`live.sh\` and \`cloud-live.sh\`) are offline too, and \`bash run-tests.sh\` runs them all. \`tests/unit-stop-deny.sh\` drives \`stop\`'s way out and \`deny…" [`skills/remote-session/sections/checks.md:35`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/checks.md#L35)
- "Every offline test is named for its tier, \`unit-\`, \`integration-\` or \`functional-\`, and \`tests/README.md\` says what belongs in each: a unit test starts no tmux, ssh or claude, real or fake, and the u…" [`skills/remote-session/sections/checks.md:37`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/checks.md#L37)
- "**The folder needs commits and an \`https://github.com/\` origin.** That's the origin as configured (\`git config remote.origin.url\`), so a host \`url.insteadOf\` rule that sends it over ssh doesn't trip …" [`skills/remote-session/sections/cloud.md:5`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/cloud.md#L5)
- "\`--clone URL\` clones into \`&lt;dir>\`, which must not exist yet (any URL the host can clone), and \`--github URL\` then points that fresh clone's \`origin\` at the GitHub repo the session should clone. \`--gi…" [`skills/remote-session/sections/cloud.md:6`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/cloud.md#L6)
- "The host itself needs no GitHub credentials, and usually has none, so **it can't \`--clone\` a private GitHub repo** by either URL form (\`https://\` stops at "could not read Username", \`git@\` needs an s…" [`skills/remote-session/sections/cloud.md:7`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/cloud.md#L7)
- "**Use a private repo.** \`cloud\` refuses a clone URL, origin or \`--github\` URL that matches the never-github list, and a checkout whose root commit it lists (see Setup). Whatever the session is to rea…" [`skills/remote-session/sections/cloud.md:9`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/cloud.md#L9)
- "**\`list\`** shows cloud names as \`&lt;name> cloud &lt;url>\`." [`skills/remote-session/sections/cloud.md:20`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/cloud.md#L20)
- "**\`clear ... --save &lt;file>\` keeps the draft it clears.** The draft is never printed. \`--save &lt;file>\` writes it to a file on the caller (this machine, also when the session is on an ssh host), mode 60…" [`skills/remote-session/sections/session-details.md:10`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/session-details.md#L10)
- "\`REMOTE_SESSION_STATE_SOURCE=screen\` leaves the mod out of new starts and the file out of every read. The host reads it: with the host \`local\`, set it in your shell; over ssh, set it where the host's…" [`skills/remote-session/sections/session-details.md:18`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/session-details.md#L18)
- "**The calling machine** (the one that runs \`remote-session\`): bash 3.2 or newer (a Mac's stock bash works) and ssh, and python3 for \`--settings\`. With the host \`local\` it also needs tmux." [`skills/remote-session/sections/setup.md:7`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/setup.md#L7)
- "**The host** (the machine the sessions run on): Linux with GNU coreutils, over ssh or as \`local\`; a Mac only as \`local\` (the machine you are on), not as an ssh host. It needs tmux, python3 and \`claud…" [`skills/remote-session/sections/setup.md:8`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/setup.md#L8)
- "**An ssh destination** this machine reaches without a password prompt (\`ssh -o BatchMode=yes &lt;host> true\` works). Put it in \`host\` (\`$XDG_CONFIG_HOME/remote-session/host\` when that is set), or set \`R…" [`skills/remote-session/sections/setup.md:9`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/setup.md#L9)
- "**Or \`local\`:** sessions run on this machine, with no ssh: the same commands, exit codes and state files. It works on Linux and on a Mac with tmux and python3. The runs folder, whose trust is pre-acc…" [`skills/remote-session/sections/setup.md:10`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/setup.md#L10)
- "**Onboard Claude Code on the host, once, in the runs folder.** It is \`runs\`, unless the host's \`runs\` file (\`runs\`, or under \`$XDG_CONFIG_HOME\` where that is set: one path, absolute or starting \`~/\`)…" [`skills/remote-session/sections/setup.md:11`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/setup.md#L11)
- "**In a git worktree, trust for the repository's main checkout is off by default.** \`start\` records it only when the host's \`trusted-repos\` file (beside \`bases\`; one absolute path per line, a line sta…" [`skills/remote-session/sections/setup.md:22`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/setup.md#L22)
- "**A tmux socket:** \`REMOTE_SESSION_TMUX_SOCKET\`, else \`tmux-socket\` in that same folder, names the tmux server (\`tmux -L &lt;name>\`) the host's sessions run on, over ssh as well as locally. Unset, they …" [`skills/remote-session/sections/setup.md:35`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/setup.md#L35)
- "**\`never-github\`:** one text per line; a \`#\` starts a comment, on a line of its own or after the text, and spaces around the text are ignored. \`cloud\` refuses a clone URL, origin or \`--github\` URL th…" [`skills/remote-session/sections/setup.md:36`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/setup.md#L36)
- "\`start &lt;name> &lt;dir> --cli codex --mode auto|default|plan \[--model M\] \[--effort E\] \[--add-dir PATH\]... \[--network\] \[--no-tools\] \[&lt;prompt> | -\]\` starts interactive Codex in tmux. \`--cli claude\` is the …" [`skills/remote-session/sections/start-options.md:5`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/start-options.md#L5)
- "**Extra access:** \`--add-dir PATH\` repeats up to eight times. Each path must be an absolute folder on the host; Codex receives its canonical path. Start-folder boundaries apply, and a path cannot con…" [`skills/remote-session/sections/start-options.md:10`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/start-options.md#L10)
- "**Startup menus:** a hooks-review screen gets \`3\` once, without Enter, only for “Continue without trusting”; a warning asks you to run \`/hooks\` on that host. An update menu gets Escape once." [`skills/remote-session/sections/start-options.md:18`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/start-options.md#L18)
- "**Prompt text:** an argument or stdin with \`-\` arrives as one bracketed paste, after ready. Empty means no prompt. A prompt starting with \`/\` or \`!\`, or containing a control character other than newl…" [`skills/remote-session/sections/start-options.md:20`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/start-options.md#L20)
- "**start's outcome contract, for a launcher.** Every exit of \`start\` but 0 and 64 ends stderr with this last line: \`remote-session: start-left: none\` (no session this start made is running: it made no…" [`skills/remote-session/sections/start-options.md:40`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/start-options.md#L40)
- "**Start wait.** \`start\` waits up to \`$REMOTE_SESSION_START_WAIT\` seconds (10 to 900, default 180; read on the calling machine) for claude's SessionStart and its prompt, per launch of claude: a restar…" [`skills/remote-session/sections/start-options.md:41`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/start-options.md#L41)
- "**\`--settings FILE|JSON\` passes the caller's settings to the session, and \`--agent NAME\` runs it as that agent.** claude takes \`--settings\` once and remote-session's own hooks must always load, so th…" [`skills/remote-session/sections/start-options.md:42`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/start-options.md#L42)
- "**\`--secret SCOPE\` gives a \`start\` session a credential from tackroom on its own host; nothing is masked.** SCOPE is a tackroom scope name (lower-case letters, digits and \`-\`, starting with a letter …" [`skills/remote-session/sections/start-options.md:47`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/start-options.md#L47)
- "**\`--workspace provider-worktree\` gives the session a worktree of a base clone, in place of a run folder.** \`&lt;dir>\` is then \`&lt;main>\`: a repo URL (any form, \`git@github.com:o/r.git\`, \`https://github.c…" [`skills/remote-session/sections/start-options.md:54`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/start-options.md#L54)
- "\`start\` fetches that remote, then runs \`git worktree add --detach &lt;base>worktrees/&lt;name>\` at the remote's default branch (the base's own \`HEAD\` when the base has no remote, that remote has no default…" [`skills/remote-session/sections/start-options.md:55`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/start-options.md#L55)
- "A Claude start records folder trust for the base's main checkout only when the host's \`trusted-repos\` file lists it (off by default; exact path only). Listing it makes the repository's allow rules ap…" [`skills/remote-session/sections/start-options.md:56`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/start-options.md#L56)
- "**\`--with-plugin\` is a deprecated alias that goes in a later release.** It merges the plugin named in the host's \`with-plugin\` (one \`&lt;name>@&lt;marketplace>\` line) into the folder's \`.claude/settings.lo…" [`skills/remote-session/sections/start-options.md:59`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/start-options.md#L59)
- "**\`start\` restarts claude once when it shows \`✔ Update installed · Restart to apply\`** on its first screen, before the prompt is sent, so the session runs the installed version: \`/exit\`, up to 10 s f…" [`skills/remote-session/sections/start-options.md:60`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/start-options.md#L60)

</details>

<details><summary><b>Safety and permissions</b> · 3 · "**To wait for a session,** poll `idle` no faster than every…"</summary>

- "**To wait for a session,** poll \`idle\` no faster than every 30 to 60 seconds; \`permission\` means it's waiting on someone, and \`limit\` that it's waiting on its usage limit to reset." [`skills/remote-session/SKILL.md:105`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/SKILL.md#L105)
- "**\`send\` looks again before its Enter.** If a permission prompt or dialog opened after the paste (a busy turn reaching a tool), it sends no Enter and exits 5: \`the text was pasted, but a permission p…" [`skills/remote-session/sections/session-details.md:11`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/session-details.md#L11)
- "Sessions are tmux sessions named \`rs-&lt;name>\`, each running \`claude\` in a login shell, launched with \`DISABLE_AUTOUPDATER=1\`. (A login shell is no longer what supplies auth: every shell gets that from…" [`skills/remote-session/sections/start-options.md:37`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/start-options.md#L37)

</details>

<details><summary><b>other</b> · 24 · "It is never `host:name`; a value like `box:session-a` is re…"</summary>

- "It is never \`host:name\`; a value like \`box:session-a\` is refused (exit 5) with \`give 'session-a'\`." [`skills/remote-session/SKILL.md:36`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/SKILL.md#L36)
- "\`&lt;name>\` is the session name alone: the one \`start\` was given, or its \`--tmux-name N\`, which later commands use instead." [`skills/remote-session/SKILL.md:36`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/SKILL.md#L36)
- "**\`rc\`'s menu, record and "was off" cases are in \`sections/remote-control.md\`; read it before using \`rc off\` on a session whose banner may have scrolled away.**" [`skills/remote-session/SKILL.md:60`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/SKILL.md#L60)
- "**\`reload\`, \`clear\` and \`screen\`'s dim-text handling are in \`sections/session-details.md\`; read it before using \`reload\`, \`reload --all\` or \`clear\`, or when \`screen\` or \`idle\` shows a draft or ghost …" [`skills/remote-session/SKILL.md:61`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/SKILL.md#L61)
- "**A status mod is read first** (Claude Code 2.1.287+; \`sections/session-details.md\`); \`idle --why\` names the source; below is its fallback." [`skills/remote-session/SKILL.md:63`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/SKILL.md#L63)
- "When to turn it on and the login it needs: \`sections/remote-control.md\`." [`skills/remote-session/SKILL.md:137`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/SKILL.md#L137)
- "The never-github list and a cloud name's refusals are there too." [`skills/remote-session/SKILL.md:141`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/SKILL.md#L141)
- "Run it after changing \`cloud\`." [`skills/remote-session/sections/checks.md:8`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/checks.md#L8)
- "The host only launches it." [`skills/remote-session/sections/cloud.md:3`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/cloud.md#L3)
- "**\`idle\`, \`approve\`, \`deny\` and \`screen\` refuse a cloud name** (exit 5): there's no API for them. \`stop\` only forgets the record. The session keeps running until it's archived on claude.ai. Cloud mac…" [`skills/remote-session/sections/cloud.md:17`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/cloud.md#L17)
- "Without \`--title\` it types only \`/remote-control\`, and the session keeps its name." [`skills/remote-session/sections/remote-control.md:13`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/remote-control.md#L13)
- "It needs a full \`claude auth login\` on the host." [`skills/remote-session/sections/remote-control.md:23`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/remote-control.md#L23)
- "Under token auth (\`CLAUDE_CODE_OAUTH_TOKEN\`) the banner says \`/rc failed\` and \`/usage\` shows no limit bars. \`/usage\` needs more than 5 seconds to render before a \`screen\` catches it." [`skills/remote-session/sections/remote-control.md:23`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/remote-control.md#L23)
- "A box holding only \`/reload-plugins\`, once or more, is a reload's leftover, or the same command typed by hand: Ctrl-C clears it and the reload goes on." [`skills/remote-session/sections/session-details.md:4`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/session-details.md#L4)
- "A session stopped at its usage limit gets \`limit\` (exit 7) and no keys, as those states do." [`skills/remote-session/sections/session-details.md:8`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/session-details.md#L8)
- "\`reload\` sends \`/reload-plugins\` only to an idle session with an empty prompt; \`clear &lt;name> --older-than &lt;seconds>\` empties a stale draft and never waits; \`screen\` leaves out dim text in the prompt …" [`skills/remote-session/sections/session-details.md:20`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/session-details.md#L20)
- "**\`reload --all\` types \`/reload-plugins\` into every Claude Code pane on the host** that is idle with an empty prompt, not only the ones remote-session started." [`skills/remote-session/sections/setup.md:24`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/setup.md#L24)
- "**Looking:** a command about a session looks on the chosen server, tmux's default and these, and acts where the session runs. Only sessions remote-session started count." [`skills/remote-session/sections/setup.md:29`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/setup.md#L29)
- "**Server names:** \`--no-tools\` accepts MCP server names containing only ASCII letters, digits, \`_\` and \`-\`, so each off key can be passed bare to Codex. Other names fail with exit 5 and name the serv…" [`skills/remote-session/sections/start-options.md:13`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/start-options.md#L13)
- "**Prompt delivery:** start waits for text to replace the composer placeholder, waits at least 0.3 seconds after pasting, then presses Enter. It succeeds when the placeholder returns or an approval ap…" [`skills/remote-session/sections/start-options.md:21`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/start-options.md#L21)
- "**Confirmation:** start retries Enter once after two seconds only while text remains in the composer. Confirmation must arrive within 20 seconds; a busy turn can outlast start." [`skills/remote-session/sections/start-options.md:22`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/start-options.md#L22)
- "**Sending:** check for \`codex-send\` in \`capabilities\`. \`send\` accepts plain text. A busy Codex session queues it for its next turn (\`codex-send-busy\` in \`capabilities\`). Blank text, a first nonblank …" [`skills/remote-session/sections/start-options.md:23`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/start-options.md#L23)
- "**Other commands:** \`idle\` and \`screen\` work; \`list\` says \`codex\` while a marked session's process runs and \`exited\` afterward. \`clear\`, \`rc\`, \`approve\`, \`deny\` and named \`reload\` exit 5 without typi…" [`skills/remote-session/sections/start-options.md:26`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/start-options.md#L26)
- "**Session mark:** tmux stores \`@rs_cli=codex\` on the session itself. The mark lasts exactly as long as that session. Startup keeps the server pid, session id and creation time printed by creation; a …" [`skills/remote-session/sections/start-options.md:28`](https://github.com/jerrydboonstra/remote-session/blob/remote-session-v0.9.0/skills/remote-session/sections/start-options.md#L28)

</details>

No reader's rules were read: this report lists facts only and carries no verdict.
