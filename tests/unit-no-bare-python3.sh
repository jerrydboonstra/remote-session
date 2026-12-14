#!/usr/bin/env bash
# unit-no-bare-python3.sh: every embedded python3 call in lib/ and bin/ runs isolated, as `python3 -I`, so a json.py (or any
# other module name) in the folder the tool is run from, PYTHONPATH and the user site are never imported. Two things are flagged:
# `python3` with an option that is not -I, wherever it stands, and a `python3` in command position (a heredoc, a script path,
# after $( && || |) that is not followed by -I. Comments, `command -v python3` and a message that merely names python3 are not
# calls. It reads text, so a call built from a variable (py=python3; $py -c) goes unseen. Runs offline, starts no tmux, ssh or
# claude. Usage: tests/unit-no-bare-python3.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
d=$(cd "$(dirname "$0")/.." && pwd); if [ -f "$d/.claude-plugin/plugin.json" ]; then root=$d; else root=$(cd "$d/../.." && pwd); fi   # a root-layout repo, else sfa's plugins/<plugin>/
rs_tmpdir
# the command position python3 may stand in: a statement's start, after a keyword or prefix command, then VAR=x words and a path
position='(^|[;&|({`!]|(^|[ \t])(then|do|else|exec|nohup|command|time|nice|timeout[ \t]+[0-9.]+|([^ \t]*/)?env))[ \t]*([A-Za-z_][A-Za-z0-9_]*=[^ \t]*[ \t]+)*(/[^ \t]*/)?$'
# per line: cut the comment (a # outside quotes at a word's start), then judge each python3 in what is left, quoted text too,
# since a program handed to bash -c or a remote shell is a call as well
awkprog='{ code = $0; n = length($0); inS = 0; inD = 0
  for (i = 1; i <= n; i++) { c = substr($0, i, 1)
    if (inS) { if (c == "\047") inS = 0; continue }
    if (c == "\\") { i++; continue }
    if (inD) { if (c == "\"") inD = 0; continue }
    if (c == "\047") { inS = 1; continue }
    if (c == "\"") { inD = 1; continue }
    if (c == "#" && (i == 1 || substr($0, i - 1, 1) ~ /[ \t]/)) { code = substr($0, 1, i - 1); break } }
  seen = ""; rest = code; bare = 0
  while ((at = index(rest, "python3")) > 0) {
    before = seen substr(rest, 1, at - 1); seen = before "python3"; rest = substr(rest, at + 7)
    if (rest ~ /^[ \t]+-I([ \t]|$)/) continue
    if (rest ~ /^[ \t]+-/ || (before ~ ENVIRON["pos"] && rest ~ /^([ \t;&|)<>]|$)/)) bare = 1 }
  if (bare) printf "%s:%d:%s\n", ENVIRON["name"], NR, $0 }'
# scan <root>: "<file>:<line>:<text>" for each bare call under lib/ and bin/
scan() {
  local f
  while IFS= read -r f; do
    pos=$position name=${f#"$1"/} awk "$awkprog" "$f"
  done < <(find "$1"/lib "$1"/bin "$1"/plugins/*/lib "$1"/plugins/*/bin -type f ! -name '*.md' 2>/dev/null)
}

echo "== the scan finds each form of a bare call, and leaves the rest"
tree=$t/tree
mkdir -p "$tree/lib" "$tree/bin"
# P stands for python3, so a fixture reads short
mk() { printf '%s\n' "${2//P/python3}" > "$tree/lib/$1.sh"; }
mk dash-c        "P -c 'import json'"
mk heredoc       "P - \"\$1\" <<'PY'"
mk heredoc-only  "P <<'PY'"
mk script        'P "$f"'
mk substitution  "x=\$(P -c 'print(1)')"
mk quoted-subst  "x=\"\$(P -c 'print(1)')\""
mk after-and     'command -v P >/dev/null 2>&1 && P - a'
mk after-or      "false || P -c 1"
mk after-pipe    "printf x | P -c 'import sys'"
mk in-then       'if true; then P "$f"; fi'
mk assignment    'LC_ALL=C P "$f"'
mk abs-path      '/usr/bin/P "$f"'
mk with-timeout  'timeout 5 P "$f"'
mk with-nice     "nice P <<'PY'"
mk with-env      '/usr/bin/env P "$f"'
mk other-option  "P -E -c 1"
mk in-a-string   "bash -c 'P -c 1'"
mk hash-in-str   "echo \"a # b\"; P -c 1"
mk ok-isolated   "P -I -c 'import json'; x=\$(P -I - a <<'PY'"
mk ok-command-v  'command -v P >/dev/null 2>&1 || die "needs P"'
mk ok-message    'no "P missing (the trust check needs it)"; fail "couldn'"'"'t check (is P there?)"; echo "tmux, P, standard tools"'
mk ok-comment    '# P -c is why
x=1   # P "$f"'
printf '%s\n' "python3 -c 1" > "$tree/bin/tool"
out=$(scan "$tree")
flagged='dash-c heredoc heredoc-only script substitution quoted-subst after-and after-or after-pipe in-then assignment abs-path with-timeout with-nice with-env other-option in-a-string hash-in-str'
for s in $flagged; do
  grep -q "^lib/$s.sh:" <<<"$out" && ok "it names $s.sh" || bad "it does not name $s.sh: $out"
done
grep -q '^bin/tool:' <<<"$out" && ok "it reads bin/ too" || bad "it does not name bin/tool: $out"
for s in ok-isolated ok-command-v ok-message ok-comment; do
  grep -q "^lib/$s.sh:" <<<"$out" && bad "it names $s.sh, which holds no bare call: $out" || ok "it leaves $s.sh alone"
done

echo "== no file under lib/ or bin/ runs a bare python3"
files=$(find "$root"/lib "$root"/bin "$root"/plugins/*/lib "$root"/plugins/*/bin -type f ! -name '*.md' 2>/dev/null | wc -l | tr -d ' ')
[ "$files" -ge 5 ] && ok "it reads $files files" || bad "it found $files files under lib/ and bin/: the scan below would pass on nothing"
hits=$(scan "$root")
[ -z "$hits" ] && ok "every python3 call under lib/ and bin/ is python3 -I" \
  || bad "$(printf '%s\n' "$hits" | wc -l | tr -d ' ') bare python3 lines: $(printf '%s\n' "$hits" | cut -d: -f1,2 | tr '\n' ' ')"

rs_summary
