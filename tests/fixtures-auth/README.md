# Authentication status sample

**The sample comes from `claude auth status` on Claude Code 2.1.346, captured on 2026-12-12.**

- **Fields:** every top-level field name is retained. Private string values were replaced with `private-<field>-value`; booleans keep their types.
- **Contract:** the test checks the three fields preflight reads (`loggedIn`, `authMethod` and `loginExpiresAt`) before deriving synthetic expiry cases. The privacy check rejects every replacement string.
- **Capture:** neither the capture nor the tests read a credential file.
- **Codex version:** `codex-version.txt` holds the version line observed from `codex --version` on the same date. The test feeds that real sample through the version filter alongside synthetic private noise. The CLI's unrelated PATH-alias warning is excluded.
