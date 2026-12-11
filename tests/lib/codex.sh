# Shared offline fake Codex setup. Product cleanup never signals a process.
codex_setup() {
  command -v tmux >/dev/null 2>&1 || { echo 'needs tmux'; exit 2; }
  root=$(cd "$(dirname "$0")/.." && pwd)
  rs_tmpdir tmux
  unset TMUX XDG_CONFIG_HOME REMOTE_SESSION_MODEL
  export HOME=$t/home PATH=$t/bin:$PATH REMOTE_SESSION_HOST=local REMOTE_SESSION_START_WAIT=10
  mkdir -p "$HOME/runs" "$t/bin" "$t/runtime" "$t/log"
  printf 'export PATH=%q:$PATH\n' "$t/bin" > "$HOME/.bash_profile"
  rs_claude_copy bash "$t/runtime/codex"
  printf 'trap "" HUP\npython3 %q %q "$@"\n' "$root/tests/lib/fake-codex.py" "$t" > "$t/runtime/fake.sh"
  printf '#!/usr/bin/env bash\nexec %q %q "$@"\n' "$t/runtime/codex" "$t/runtime/fake.sh" > "$t/bin/codex"
  chmod +x "$t/bin/codex"
  echo ready > "$t/how"
  # A HUP-resistant fake exits when release appears. The cleanup never kills anything by name.
  trap 'touch "$t/release"; rs_tmux_end; rm -rf "$t"' EXIT
  state=$HOME/.local/state/remote-session
}
rs() { out=$("$root/bin/remote-session" "$@" 2>&1); rc=$?; }
started() { rs start "$1" demo --cli codex --mode auto "${@:2}"; [ "$rc" = 0 ] && ok "$1 started" || bad "$1: exit $rc: $out"; }
stopped() { rs stop "$1"; [ "$rc" = 0 ] && ok "$1 stopped" || bad "$1 stop: $rc: $out"; }
