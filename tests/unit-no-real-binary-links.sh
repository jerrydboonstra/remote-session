#!/usr/bin/env bash
# unit-no-real-binary-links.sh: an offline test never links a real claude into a fake bin folder. On 2026-11-17 a helper linked
# every tool on the real PATH into a fake bin folder, then wrote its fake claude into that folder by name: the write went through
# the link and overwrote the Mac's real claude. Fakes are copies or scripts (tests/lib/common.sh), never links to a real binary.
# This fails when an offline script under plugins/*/tests/ has an `ln` line that can link claude, and prints the line:
#   1. an `ln` whose source is `command -v claude` or `which claude`;
#   2. a script that splits the PATH into folders and links their files (a PATH loop and an `ln`) unless it also skips claude by
#      name in the loop (`... claude) continue`) and removes claude before it writes one (`rm -f ... claude`);
#   3. an `ln` of a `command -v "$x"` or `which "$x"` result in a script whose `for x in <list>` names claude.
# Links to other tools (imagegen/tests/doctor.sh's fixed list, integration-cloud-args.sh's realpath) and links between temp
# files are allowed. It reads text, so a PATH loop written another way (find, ls, a PATH read into an array by another idiom), a
# link made by another language, and a name held in a variable go unseen; a case it cannot tell (rules 2 and 3 with a skip or a
# removal elsewhere than the one line it looks for) fails and names the line for a reviewer. It scans plugins/*/tests/*.sh only;
# live.sh and cloud-live.sh drive a real claude and are out of scope. Runs offline, starts no tmux, ssh or claude.
# Usage: tests/unit-no-real-binary-links.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
self=$(basename "$0")
here=$(cd "$(dirname "$0")" && pwd)
# test_dirs: the folders of offline scripts to scan. The plugin root is the folder above this one. In the development repo's layout
# that root's parent's parent holds plugins/<this plugin>: scan every plugin's tests/. Otherwise the plugin is its own repo (an
# export): scan its own tests/ only. tests_of <dir>: the scripts of a folder the scan reads (not this guard, live.sh, cloud-live.sh).
test_dirs() {
  local h=$1 plugin top
  plugin=$(basename "$(cd "$h/.." && pwd)"); top=$(cd "$h/../../.." 2>/dev/null && pwd)
  if [ -n "$top" ] && [ "$top/plugins/$plugin" -ef "$h/.." ]; then printf '%s\n' "$top"/plugins/*/tests; else printf '%s\n' "$h"; fi
}
tests_of() {
  local f
  for f in "$1"/*.sh; do
    [ -e "$f" ] || continue
    case $(basename "$f") in live.sh|cloud-live.sh|"$self") continue ;; esac
    printf '%s\n' "$f"
  done
}
rs_tmpdir
# an `ln` command, at the start of a command or after ; & | ( { then do else $(
lncmd='(^|[;&|({`]|\$\(|then|do|else)[[:space:]]*(command[[:space:]]+)?ln[[:space:]]'
# scan <tests dir> <root>: "<script>:<line>:<text>" for each `ln` line of an offline script that can link claude
scan() {
  local f hits lns pathloop skips removes listed
  for f in $(tests_of "$1"); do
    lns=$(grep -nE "$lncmd" "$f" | grep -vE '^[0-9]+:[[:space:]]*#' || true)
    [ -n "$lns" ] || continue
    hits=$(grep -E "(command[[:space:]]+-v|which|type[[:space:]]+-P)[[:space:]]+[\"']?claude" <<<"$lns" || true)
    # a PATH loop: a line that splits $PATH (tr, IFS or a for over it)
    pathloop=$(grep -nE '\$PATH|\$\{PATH' "$f" | grep -E "tr |IFS|for " | grep -vE '^[0-9]+:[[:space:]]*#' || true)
    if [ -n "$pathloop" ]; then
      skips=$(grep -E 'claude[^;]*\)[[:space:]]*continue' "$f" | grep -vE '^[[:space:]]*#' || true)
      removes=$(grep -E 'rm[[:space:]]+-f[^;]*claude' "$f" | grep -vE '^[[:space:]]*#' || true)
      if [ -z "$skips" ] || [ -z "$removes" ]; then hits=$hits$'\n'$lns; fi
    fi
    # a list of names that includes claude, linked from command -v "$x"
    listed=$(grep -E '^[[:space:]]*for[[:space:]]+[a-z_]+[[:space:]]+in[[:space:]].*\bclaude\b' "$f" | grep -vE '^[[:space:]]*#' || true)
    if [ -n "$listed" ]; then hits=$hits$'\n'$(grep -E '(command[[:space:]]+-v|which|type[[:space:]]+-P)[[:space:]]+"?\$' <<<"$lns" || true); fi
    hits=$(printf '%s\n' "$hits" | grep -v '^$' | sort -t: -k1,1n -u || true)
    [ -z "$hits" ] || printf '%s\n' "$hits" | sed "s|^|${f#"$2"/}:|"
  done
}

echo "== the scan finds each way to link claude, and leaves the rest"
tree=$t/tree/plugins/p/tests
mkdir -p "$tree"
# NAME stands for claude and LN for ln here, so this script holds no line of its own that the scan would read
mk() { local body=${2//NAME/claude}; body=${body//LN/ln}; printf '#!/usr/bin/env bash\n%s\n' "$body" > "$tree/$1.sh"; }
mk link-which       'LN -s "$(command -v NAME)" "$t/bin/NAME"'
mk link-which2      'LN -s "$(which NAME)" "$t/bin/x"'
# shellcheck disable=SC2016  # the sample is script text, not for this shell to expand
mk link-typep       'LN -s "$(type -P NAME)" "$t/bin/NAME"'
# shellcheck disable=SC2016  # the sample is script text, not for this shell to expand
mk list-typep-name  'for c in sed NAME grep; do
  p=$(type -P "$c") && LN -s "$p" "$t/sys/$c"
done'
# shellcheck disable=SC2016  # the sample is script text, not for this shell to expand
mk ok-typep-list    'for c in sed grep cat; do
  p=$(type -P "$c") && LN -s "$p" "$t/sys/$c"
done'
mk path-loop        'for d in $(tr ":" " " <<<"$PATH"); do
  for f in "$d"/*; do n=${f##*/}; case $n in bash) continue ;; esac; LN -s "$f" "$t/bin/$n"; done
done'
mk path-loop-noskip 'for d in $(tr ":" " " <<<"$PATH"); do
  for f in "$d"/*; do n=${f##*/}; case $n in bash|NAME) continue ;; esac; LN -s "$f" "$t/bin/$n"; done
done'
mk path-loop-norm   'for d in $(tr ":" " " <<<"$PATH"); do
  for f in "$d"/*; do n=${f##*/}; case $n in bash|NAME) continue ;; esac; LN -s "$f" "$t/bin/$n"; done
done
rs_fake_claude "$t/bin/NAME" <<EOS
x
EOS'
mk list-has-name    'for c in sed NAME grep; do
  p=$(command -v "$c") && LN -s "$p" "$t/sys/$c"
done'
mk ok-path-loop     'for d in $(tr ":" " " <<<"$PATH"); do
  for f in "$d"/*; do n=${f##*/}; case $n in bash|NAME) continue ;; esac; LN -s "$f" "$t/bin/$n"; done
done
rm -f "$t/bin/bash" "$t/bin/NAME"'
mk ok-fixed-list    'for c in sed grep cat; do
  p=$(command -v "$c") && LN -s "$p" "$t/sys/$c"
done'
mk ok-temp-links    'LN -s "$t/real/x" "$t/link"
LN -s "$g" "$t/bin/realpath"'
mk ok-comment       '# LN -s "$(command -v NAME)" "$t/bin/x"'
printf '#!/usr/bin/env bash\nln -s "$(command -v %s)" "$t/bin/x"\n' claude > "$tree/live.sh"
printf '#!/usr/bin/env bash\nln -s "$(command -v %s)" "$t/bin/x"\n' claude > "$tree/cloud-live.sh"
out=$(scan "$tree" "$t/tree")
for s in link-which link-which2 link-typep list-typep-name path-loop path-loop-noskip path-loop-norm list-has-name; do
  grep -q "tests/$s.sh:" <<<"$out" && ok "it names $s.sh" || bad "it does not name $s.sh: $out"
done
for s in ok-path-loop ok-fixed-list ok-typep-list ok-temp-links ok-comment live cloud-live; do
  grep -q "tests/$s.sh:" <<<"$out" && bad "it names $s.sh, which cannot link claude (or is out of scope)" || ok "it leaves $s.sh alone"
done
grep -q 'tests/path-loop.sh:.*ln -s' <<<"$out" && ok "it prints the ln line" || bad "it does not print the ln line: $out"

echo "== the layout is chosen by where the guard sits: the development repo or an exported repo"
sk=$t/sk/plugins/p; mkdir -p "$sk/tests" "$t/sk/plugins/q/tests"
[ "$(test_dirs "$sk/tests" | sort | tr '\n' ' ')" = "$t/sk/plugins/p/tests $t/sk/plugins/q/tests " ] \
  && ok "inside the development repo it scans every plugin's tests/" || bad "skills layout scans: $(test_dirs "$sk/tests" | tr '\n' ' ')"
exp=$t/exp; mkdir -p "$exp/tests"
[ "$(test_dirs "$exp/tests")" = "$exp/tests" ] \
  && ok "in an exported repo it scans its own tests/ only" || bad "exported layout scans: $(test_dirs "$exp/tests" | tr '\n' ' ')"
: > "$exp/tests/$self"
[ "$(tests_of "$exp/tests" | wc -l | tr -d ' ')" = 0 ] \
  && ok "an empty tests/ (the guard alone) scans 0 files, which fails below" || bad "the guard counted itself"
printf '#!/usr/bin/env bash\nln -s "$(command -v %s)" "$t/bin/x"\n' claude > "$exp/tests/bad.sh"
printf '#!/usr/bin/env bash\ntrue\n' > "$exp/tests/fine.sh"
[ "$(tests_of "$exp/tests" | wc -l | tr -d ' ')" = 2 ] && [ -n "$(scan "$exp/tests" "$exp")" ] \
  && ok "an exported tests/ is scanned and a link of claude in it is named" || bad "exported scan: $(scan "$exp/tests" "$exp")"

echo "== no offline script links a real claude"
hits=; n=0
while read -r d; do
  n=$((n + $(tests_of "$d" | wc -l)))
  hits+=$(scan "$d" "$(dirname "$d")")$'\n'
done < <(test_dirs "$here")
hits=$(printf '%s' "$hits" | grep -v '^$' || true)
echo "scanned $n files"
[ "$n" -gt 0 ] && ok "it scanned $n files" || bad "it scanned 0 files: there is nothing to check"
[ -z "$hits" ] && ok "no ln under the scanned tests/ can link claude" \
  || bad "$(printf '%s\n' "$hits" | wc -l | tr -d ' ') ln lines can link claude, in: $(printf '%s\n' "$hits" | cut -d: -f1 | sort -u | tr '\n' ' '); first: $(head -1 <<<"$hits" | cut -c1-150)"

rs_summary
