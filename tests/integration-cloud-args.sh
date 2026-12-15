#!/usr/bin/env bash
# integration-cloud-args.sh: what `remote-session cloud` passes to `claude --cloud` (a --label of 80 bytes among it), with a fake claude and no
# network, and that the prompt record it keeps is mode 600. It runs the host-side script locally under a throwaway HOME and its own tmux server
# (TMUX_TMPDIR), so no real tmux server, session or cloud session is touched.
set -uo pipefail
# exit 2 is a skip: without tmux nothing below can run
command -v tmux >/dev/null 2>&1 || { echo "needs tmux, the throwaway server this test runs in"; exit 2; }
. "$(dirname "$0")/lib/common.sh"
here=$(cd "$(dirname "$0")/.." && pwd)
rs_tmpdir tmux
# and no git config from the environment: a host's GIT_CONFIG_* insteadOf rules would rewrite the origins tested
unset TMUX GIT_CONFIG_COUNT GIT_CONFIG_PARAMETERS; export HOME=$t/home PATH=$t/bin:$PATH
mkdir -p "$HOME/runs" "$t/bin"; echo {} > "$HOME/.claude.json"
umask 022   # the prompt record is made mode 600 whatever the caller's umask

# a fake claude: records each argument on its own line, then prints what a real cloud start prints
rs_fake_claude "$t/bin/claude" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$@" > "$t/args"; pwd -P > "$t/pwd"
# with \$t/refuse present, refuse the way claude does when --ref can't be honored
[ -e "$t/refuse" ] && { echo "Error: --ref \$(sed -n 6p "$t/args") cannot be honored: the GitHub App is not set up for this repository, so the session would be seeded from your local working tree instead."; exit 1; }
echo "Created cloud session: https://claude.ai/code/session_01FAKEFAKEFAKE"
EOF
chmod +x "$t/bin/claude"
# the host is GNU (realpath -m); on a Mac, stand coreutils' grealpath in for it
if ! realpath -m / >/dev/null 2>&1; then
  g=$(command -v grealpath || echo /opt/homebrew/bin/grealpath)
  [ -x "$g" ] || { echo "needs GNU realpath (brew install coreutils)"; exit 2; }
  ln -s "$g" "$t/bin/realpath"
fi
# a checkout with a GitHub origin and one commit, as cloud requires
git init -q -b probe-branch "$HOME/runs/probe" && git -C "$HOME/runs/probe" -c user.name=t -c user.email=t@t commit -q --allow-empty -m seed
git -C "$HOME/runs/probe" remote add origin https://github.com/example/example.git

# the host-side script, exactly as bin/remote-session sends it over ssh
. "$here/tests/lib/host-body.sh"
remote=$(rs_host_body "$here")
# remote() sends NAME_RE and namecheck ahead of the script, and the host's slug runs namecheck: the same lines go here
pre=$(. "$here/lib/caller-1-helpers.sh"; printf "NAME_RE='%s'\n%s\n" "$NAME_RE" "$(declare -f namecheck)")
# the first argument is the tmux socket name, empty for the default server (this test runs its own via TMUX_TMPDIR)
run() { bash -s -- "" "$@" <<<"$pre"$'\n'"$remote"; }

echo "== no --label: the name is the title"
# a record an older version left, mode 644: the start replaces it
mkdir -p "$HOME/.local/state/remote-session"; echo old > "$HOME/.local/state/remote-session/probe.prompt"; chmod 644 "$HOME/.local/state/remote-session/probe.prompt"
out=$(run cloud probe probe "do the thing" "" "" "" "" sonnet 2>&1)
grep -q 'started cloud probe: https://claude.ai/code/session_01FAKEFAKEFAKE' <<<"$out" && ok "it starts" || bad "start: $out"
[ "$(cat "$t/pwd")" = "$HOME/runs/probe" ] && ok "claude --cloud runs in the checkout's folder" || bad "cloud ran in $(cat "$t/pwd")"
[ "$(sed -n 1,2p "$t/args" | tr '\n' ' ')" = "-n probe " ] && ok "-n probe comes first" || bad "args: $(tr '\n' '|' < "$t/args")"
[ "$(sed -n 3,4p "$t/args" | tr '\n' '|')" = "--model|sonnet|" ] && ok "then --model as given" || bad "args: $(tr '\n' '|' < "$t/args")"
[ "$(sed -n 5,6p "$t/args" | tr '\n' '|')" = "--ref|probe-branch|" ] && ok "then --ref and the checked-out branch" || bad "args: $(tr '\n' '|' < "$t/args")"
[ "$(sed -n 7,8p "$t/args" | tr '\n' '|')" = "--cloud|do the thing|" ] && ok "then --cloud and the prompt, as one argument" || bad "args: $(tr '\n' '|' < "$t/args")"
[ ! -e "$HOME/.local/state/remote-session/probe.label" ] && [ ! -e "$HOME/.local/state/remote-session/probe.model" ] && [ ! -e "$HOME/.local/state/remote-session/probe.ref" ] && ok "the label, model and ref files are cleaned up" || bad "probe.label, probe.model or probe.ref left behind"
pm=$(stat -c %a "$HOME/.local/state/remote-session/probe.prompt" 2>/dev/null || stat -f %Lp "$HOME/.local/state/remote-session/probe.prompt" 2>/dev/null)
[ "$pm" = 600 ] && ok "the kept prompt record is mode 600, over an older 644 one" || bad "probe.prompt is mode ${pm:-missing}"

echo "== --label with spaces, a middle dot and shell characters stays one argument"
run stop probe >/dev/null 2>&1
# the prompt's payload would make a file under the test's own folder if anything ran it
payload="x \$(touch $t/rs-pwned) \"q\""
out=$(run cloud probe probe "$payload" "" "" 'Session A · designer · my-project $HOME' "" claude-opus-5-5 2>&1)
[ "$(sed -n 2p "$t/args")" = 'Session A · designer · my-project $HOME' ] && ok "label passed verbatim" || bad "label arg: $(sed -n 2p "$t/args")"
[ "$(sed -n 4p "$t/args")" = claude-opus-5-5 ] && ok "a model id passed verbatim" || bad "model arg: $(sed -n 4p "$t/args")"
[ "$(sed -n 8p "$t/args")" = "$payload" ] && ok "prompt passed verbatim" || bad "prompt arg: $(sed -n 8p "$t/args")"
[ ! -e "$t/rs-pwned" ] && ok "nothing in either was run" || { bad "the prompt was executed"; rm -f "$t/rs-pwned"; }

echo "== --ref: a detached HEAD passes its commit; a start claude refuses records nothing"
run stop probe >/dev/null 2>&1
git -C "$HOME/runs/probe" checkout -q --detach
out=$(run cloud probe probe "x" "" "" "" "" opus 2>&1)
[ "$(sed -n 6p "$t/args")" = "$(git -C "$HOME/runs/probe" rev-parse HEAD)" ] && ok "a detached HEAD gives --ref its commit" || bad "detached ref: $(sed -n 6p "$t/args")"
git -C "$HOME/runs/probe" checkout -q probe-branch
run stop probe >/dev/null 2>&1
touch "$t/refuse"; out=$(run cloud probe probe "x" "" "" "" "" opus 2>&1); rc=$?; rm -f "$t/refuse"
[ "$rc" = 5 ] && grep -q "cannot be honored: the GitHub App is not set up" <<<"$out" && ok "claude's refusal is the failure's reason" || bad "refusal: exit $rc: $out"
[ ! -e "$HOME/.local/state/remote-session/probe.cloud" ] && ok "and no session is recorded" || bad "probe.cloud recorded after a refusal"

echo "== never-github refuses a matching origin, and only that"
run stop probe >/dev/null 2>&1
out=$(run cloud probe probe "x" "" "" "" $'secret-repo\nexample/example' opus 2>&1); rc=$?
[ "$rc" = 5 ] && grep -q "never goes to GitHub" <<<"$out" && ok "a listed origin is refused" || bad "never-github: exit $rc: $out"
run stop probe >/dev/null 2>&1
out=$(run cloud probe probe "x" "" "" "" "secret-repo" opus 2>&1) && ok "an unlisted origin starts" || bad "unlisted origin refused: $out"
run stop probe >/dev/null 2>&1
# a text line with spaces, an inline comment and a CR still names its repo
out=$(run cloud probe probe "x" "" "" "" "  example/example  # the private one"$'\r' opus 2>&1); rc=$?
[ "$rc" = 5 ] && grep -q "matches 'example/example' in never-github" <<<"$out" && ok "a text line with an inline comment still refuses" || bad "commented text line: exit $rc: $out"
run stop probe >/dev/null 2>&1
out=$(run cloud probe probe "x" "" "" "" "   # only a comment" opus 2>&1) && ok "a line that is only a comment refuses nothing" || bad "comment-only line refused: $out"
run stop probe >/dev/null 2>&1
# GitHub names have no case, so a line matches an origin, a --clone or a --github in any case
out=$(run cloud probe probe "x" "" "" "" "Example/EXAMPLE" opus 2>&1); rc=$?
[ "$rc" = 5 ] && grep -q "matches 'Example/EXAMPLE' in never-github" <<<"$out" && ok "a line in another case than the origin still refuses" || bad "case: exit $rc: $out"
out=$(run cloud cs cs "x" "" https://github.com/ACME/Payroll "" "acme/payroll" opus 2>&1); rc=$?
[ "$rc" = 5 ] && grep -q "matches 'acme/payroll' in never-github" <<<"$out" && ok "a --github in another case than the line still refuses" || bad "--github case: exit $rc: $out"
out=$(run cloud cs cs "x" /no/such/Secret-Repo https://github.com/a/b "" "secret-repo" opus 2>&1); rc=$?
[ "$rc" = 5 ] && grep -q "matches 'secret-repo' in never-github" <<<"$out" && ok "a --clone in another case than the line still refuses" || bad "--clone case: exit $rc: $out"
[ ! -e "$HOME/runs/cs" ] && ok "and nothing is cloned" || bad "runs/cs left behind"

echo "== a list grep would call binary (a NUL, a Latin-1 byte) is still read, not taken as empty"
# the whole command, in local mode, so the caller's read of the file is what is tested
mkdir -p "$t/xdg/remote-session"
for body in 'acme/payroll\n\0\n' 'acme/payroll  # caf\xe9\n'; do
  printf "$body" > "$t/xdg/remote-session/never-github"
  out=$(XDG_CONFIG_HOME=$t/xdg REMOTE_SESSION_HOST=local LC_ALL=C.UTF-8 "$here/bin/remote-session" cloud cs cs --model opus --clone /no/such/repo --github https://github.com/ACME/Payroll x 2>&1); rc=$?
  [ "$rc" = 5 ] && grep -q "matches 'acme/payroll' in never-github" <<<"$out" && ok "$body still refuses" || bad "$body: exit $rc: $out"
done
# bash 5.2 in a UTF-8 locale reads a newline into a stray byte before it: the line is lost, and the line after it too
# the locale can be set by LC_ALL, or by LC_CTYPE or LANG alone. Put each stray byte on an entry line,
# so the host's loop must read it even when comment-only lines are discarded
for loc in unset LC_ALL=C LC_ALL=POSIX LC_ALL=C.UTF-8 LC_ALL=en_US.UTF-8 LC_CTYPE=C.UTF-8 LANG=en_US.UTF-8; do
  if [ "$loc" = unset ]; then lc=(); else lc=("$loc"); fi
  for body in 'acme/payroll  # caf\xe9\n' 'other/repo  # caf\xe9\nacme/payroll\n' 'other/repo # \xc3\nacme/payroll\n' 'other/x\xf0\nacme/payroll\n'; do
    printf "$body" > "$t/xdg/remote-session/never-github"
    out=$(env -u LANG -u LC_CTYPE -u LC_ALL ${lc[@]+"${lc[@]}"} XDG_CONFIG_HOME="$t/xdg" REMOTE_SESSION_HOST=local "$BASH" "$here/bin/remote-session" cloud cs cs --model opus --clone /no/such/repo --github https://github.com/ACME/Payroll x 2>&1); rc=$?
    [ "$rc" = 5 ] && grep -q "matches 'acme/payroll' in never-github" <<<"$out" && ok "$loc: $body refuses" || bad "$loc: $body: exit $rc: $out"
  done
done
# over ssh the caller quotes the list in its own locale and the host's bash parses it in another: a fake ssh that runs the
# body under the host's locale
mkdir -p "$t/sshbin"
printf '#!/usr/bin/env bash\nexec env -u LANG -u LC_CTYPE LC_ALL="$RS_HOST_LC" "%s" -s\n' "$BASH" > "$t/sshbin/ssh"; chmod +x "$t/sshbin/ssh"
for locs in C:C.UTF-8 C.UTF-8:C C.UTF-8:C.UTF-8 C:C; do
  for body in 'other/repo  # caf\xe9\nacme/payroll\n' 'other/x\xf0\nacme/payroll\n' 'other/x\xc3\nacme/payroll\n'; do
    printf "$body" > "$t/xdg/remote-session/never-github"
    out=$(env -u LANG -u LC_CTYPE LC_ALL="${locs%:*}" RS_HOST_LC="${locs#*:}" PATH="$t/sshbin:$PATH" XDG_CONFIG_HOME="$t/xdg" REMOTE_SESSION_HOST=fakehost "$BASH" "$here/bin/remote-session" cloud cs cs --model opus --clone /no/such/repo --github https://github.com/ACME/Payroll x 2>&1); rc=$?
    [ "$rc" = 5 ] && grep -q "matches 'acme/payroll' in never-github" <<<"$out" && ok "caller ${locs%:*}, host ${locs#*:}: $body refuses" || bad "caller ${locs%:*}, host ${locs#*:}: $body: exit $rc: $out"
  done
done
printf '%s  # caf\xe9\n' "$(git -C "$HOME/runs/probe" rev-list --max-parents=0 HEAD)" > "$t/xdg/remote-session/never-github"
out=$(XDG_CONFIG_HOME=$t/xdg REMOTE_SESSION_HOST=local LC_ALL=C.UTF-8 "$here/bin/remote-session" cloud cs probe --model opus x 2>&1); rc=$?
[ "$rc" = 5 ] && grep -q "has root commit .*never-github lists" <<<"$out" && ok "a root line with a Latin-1 comment still refuses" || bad "Latin-1 root line: exit $rc: $out"

echo "== BOM, CR-only lines and no-break spaces cannot hide a never-github entry"
# Exercise the file reader and both host parsers through the real caller, locally and with different ssh locales.
# A UTF-8 letter ending in byte a0 must survive trimming a standalone Latin-1 no-break space.
root=$(git -C "$HOME/runs/probe" rev-list --max-parents=0 HEAD)
for locs in local:C local:C.UTF-8 C:C.UTF-8 C.UTF-8:C; do
  if [ "${locs%:*}" = local ]; then caller_lc=${locs#*:}; ng_host=local; else caller_lc=${locs%:*}; ng_host=fakehost; fi
  for fixture in bom-name bom-root cr-only crlf latin1-name utf8-name latin1-root utf8-root leading-nbsp ascii-space clean utf8-letter; do
    run stop ng >/dev/null 2>&1
    case $fixture in
      bom-name) body='\xef\xbb\xbfexample/example\n' ;;
      bom-root) body="\xef\xbb\xbf$root\n" ;;
      cr-only) body='# comment\rother/repo\rexample/example\r' ;;
      crlf) body='# comment\r\nexample/example\r\n' ;;
      latin1-name) body='example/example\xa0\n' ;;
      utf8-name) body='example/example\xc2\xa0\n' ;;
      latin1-root) body="# comment\n$root\xa0\n" ;;
      utf8-root) body="# comment\n$root\xc2\xa0\n" ;;
      leading-nbsp) body='\xa0\xc2\xa0example/example\xa0\xc2\xa0 # comment\n' ;;
      ascii-space) body=' \texample/example\t\v\f \n' ;;
      clean) body='other/repo\n# comment\n' ;;
      utf8-letter) body='example/example\xc3\xa0\n' ;;
    esac
    printf '%b' "$body" > "$t/xdg/remote-session/never-github"
    out=$(env -u LANG -u LC_CTYPE LC_ALL="$caller_lc" RS_HOST_LC="${locs#*:}" PATH="$t/sshbin:$PATH" XDG_CONFIG_HOME="$t/xdg" REMOTE_SESSION_HOST="$ng_host" "$BASH" "$here/bin/remote-session" cloud ng probe --model opus x 2>&1); rc=$?
    case $fixture in
      clean|utf8-letter)
        [ "$rc" = 0 ] && grep -q 'started cloud ng:' <<<"$out" && ok "$locs: $fixture starts" || bad "$locs: $fixture: exit $rc: $out"
        run stop ng >/dev/null 2>&1 ;;
      *root)
        [ "$rc" = 5 ] && grep -q "has root commit $root" <<<"$out" && ok "$locs: $fixture refuses by root" || bad "$locs: $fixture: exit $rc: $out" ;;
      *)
        [ "$rc" = 5 ] && grep -q "matches 'example/example' in never-github" <<<"$out" && ok "$locs: $fixture refuses by name" || bad "$locs: $fixture: exit $rc: $out" ;;
    esac
  done
  # All three text inputs route through the same normalized list, and refuse before any clone.
  for input in clone github; do
    printf '\xef\xbb\xbfacme/payroll\xc2\xa0\r' > "$t/xdg/remote-session/never-github"
    if [ "$input" = clone ]; then ng_args=(--clone /no/such/acme/payroll); else ng_args=(--clone /no/such/repo --github https://github.com/acme/payroll); fi
    out=$(env -u LANG -u LC_CTYPE LC_ALL="$caller_lc" RS_HOST_LC="${locs#*:}" PATH="$t/sshbin:$PATH" XDG_CONFIG_HOME="$t/xdg" REMOTE_SESSION_HOST="$ng_host" "$BASH" "$here/bin/remote-session" cloud ng ng --model opus "${ng_args[@]}" x 2>&1); rc=$?
    [ "$rc" = 5 ] && grep -q "matches 'acme/payroll' in never-github" <<<"$out" && ok "$locs: normalized --$input refuses" || bad "$locs: --$input: exit $rc: $out"
    [ ! -e "$HOME/runs/ng" ] && ok "$locs: --$input clones nothing" || bad "$locs: --$input left runs/ng"
  done
  printf 'caf\xc3\xa0\xc2\xa0\n' > "$t/xdg/remote-session/never-github"
  ng_clone=$(printf '/no/such/caf\xc3\xa0')
  out=$(env -u LANG -u LC_CTYPE LC_ALL="$caller_lc" RS_HOST_LC="${locs#*:}" PATH="$t/sshbin:$PATH" XDG_CONFIG_HOME="$t/xdg" REMOTE_SESSION_HOST="$ng_host" "$BASH" "$here/bin/remote-session" cloud ng ng --model opus --clone "$ng_clone" x 2>&1); rc=$?
  [ "$rc" = 5 ] && grep -q "matches '${ng_clone##*/}' in never-github" <<<"$out" && ok "$locs: UTF-8 letter survives NBSP trimming" || bad "$locs: UTF-8 letter: exit $rc: $out"
done

echo "== a failed never-github normalizer refuses before starting a session"
mkdir -p "$t/failbin"
printf '#!/usr/bin/env bash\nexit 1\n' > "$t/failbin/python3"; chmod +x "$t/failbin/python3"
rm -f "$t/args"
out=$(PATH="$t/failbin:$PATH" run cloud nf probe "x" "" "" "" "example/example" opus 2>&1); rc=$?
[ "$rc" = 5 ] && grep -q 'could not normalize never-github on this host' <<<"$out" && ok "normalizer failure refuses" || bad "normalizer failure: exit $rc: $out"
[ ! -e "$t/args" ] && [ ! -e "$HOME/.local/state/remote-session/nf.cloud" ] && ok "normalizer failure starts nothing" || bad "normalizer failure started a session"

echo "== the origin check reads the URL as configured, not as this host rewrites it"
# a host's global config can rewrite some GitHub https origins to git@ with url.insteadOf
run stop probe >/dev/null 2>&1
git config --global url."git@github.com:example/".insteadOf https://github.com/example/
out=$(run cloud probe probe "x" "" https://github.com/a/b "" "" opus 2>&1)
grep -q "already a checkout (origin https://github.com/example/example.git)" <<<"$out" && ok "--github on it names the origin as configured" || bad "--github message: $out"
out=$(run cloud probe probe "x" "" "" "" "" opus 2>&1) && grep -q 'started cloud probe' <<<"$out" && ok "an https origin rewritten by insteadOf starts" || bad "insteadOf origin refused: $out"
git config --global --remove-section url."git@github.com:example/"
run stop probe >/dev/null 2>&1
git -C "$HOME/runs/probe" remote set-url origin git@github.com:example/example.git
out=$(run cloud probe probe "x" "" "" "" "" opus 2>&1); rc=$?
[ "$rc" = 5 ] && grep -q "origin is git@github.com:example/example.git; a cloud session needs an https://github.com/ origin" <<<"$out" && ok "a configured git@ origin is still refused" || bad "git@ origin: exit $rc: $out"
git -C "$HOME/runs/probe" remote remove origin
out=$(run cloud probe probe "x" "" "" "" "" opus 2>&1); rc=$?
[ "$rc" = 5 ] && grep -q "probe has no origin" <<<"$out" && ok "a checkout with no origin is still refused" || bad "no origin: exit $rc: $out"
git -C "$HOME/runs/probe" remote add origin https://github.com/example/example.git

echo "== the host refuses a start with no model"
run stop probe >/dev/null 2>&1; rm -f "$t/args"
out=$(run cloud probe probe "x" "" "" "" "" 2>&1); rc=$?
[ "$rc" = 5 ] && grep -q "needs a model" <<<"$out" && [ ! -e "$t/args" ] && ok "no model: refused, and claude never runs" || bad "no model: exit $rc: $out"

echo "== never-github refuses by content: a listed root commit, whatever the origin"
# a "secret" repo reached by local path, so no listed text is in its URL
git init -q "$t/secret" && git -C "$t/secret" -c user.name=t -c user.email=t@t commit -q --allow-empty -m root
root=$(git -C "$t/secret" rev-list --max-parents=0 HEAD)
out=$(run cloud lc lc "x" "$t/secret" https://github.com/a/b "" $'secret-repo\n'"$root" opus 2>&1); rc=$?
[ "$rc" = 5 ] && grep -q "root commit $root" <<<"$out" && ok "a clone of a listed root is refused" || bad "root clone: exit $rc: $out"
[ ! -e "$HOME/runs/lc" ] && ok "and the folder it cloned is removed" || bad "runs/lc left behind"
[ ! -e "$HOME/.local/state/remote-session/lc.cloud" ] && ok "and no session is recorded" || bad "lc.cloud recorded"
git clone -q "$t/secret" "$HOME/runs/lc2" && git -C "$HOME/runs/lc2" remote set-url origin https://github.com/a/b.git
out=$(run cloud lc2 lc2 "x" "" "" "" "$root" opus 2>&1); rc=$?
[ "$rc" = 5 ] && grep -q "root commit" <<<"$out" && ok "an existing checkout of it with a GitHub origin is refused" || bad "root checkout: exit $rc: $out"
[ -d "$HOME/runs/lc2/.git" ] && ok "and a checkout it didn't clone is left alone" || bad "runs/lc2 was removed"
out=$(run cloud lc3 lc3 "x" "$t/secret" https://github.com/a/b "" "secret-repo" opus 2>&1) && ok "an unlisted root starts" || bad "unlisted root refused: $out"
[ -d "$HOME/runs/lc3/.git" ] && ok "and keeps the folder it cloned" || bad "runs/lc3 removed after a start"
run stop lc3 >/dev/null 2>&1
# a listed root line with spaces, an inline comment and a CR, upper case, still counts
out=$(run cloud lc4 lc4 "x" "$t/secret" https://github.com/a/b "" "  $(tr a-f A-F <<<"$root")  # life"$'\r' opus 2>&1); rc=$?
[ "$rc" = 5 ] && grep -q "root commit $root" <<<"$out" && ok "a root line with spaces, a comment and a CR still refuses" || bad "messy line: exit $rc: $out"
# a listed root reachable only from another local branch is caught too
git init -q "$HOME/runs/lc5" && git -C "$HOME/runs/lc5" -c user.name=t -c user.email=t@t commit -q --allow-empty -m other
git -C "$HOME/runs/lc5" remote add origin https://github.com/a/b.git && git -C "$HOME/runs/lc5" fetch -q "$t/secret" "HEAD:secret"
out=$(run cloud lc5 lc5 "x" "" "" "" "$root" opus 2>&1); rc=$?
[ "$rc" = 5 ] && grep -q "root commit $root" <<<"$out" && ok "a listed root on another local branch is refused" || bad "other branch: exit $rc: $out"

echo "== with a root listed, a shallow checkout is refused: its roots aren't the repo's"
git -C "$t/secret" -c user.name=t -c user.email=t@t commit -q --allow-empty -m c2
git -C "$t/secret" -c user.name=t -c user.email=t@t commit -q --allow-empty -m c3
git clone -q --depth 1 "file://$t/secret" "$t/shallow"
out=$(run cloud sh sh "x" "$t/shallow" https://github.com/a/b "" "$root" opus 2>&1); rc=$?
[ "$rc" = 5 ] && grep -q "shallow checkout" <<<"$out" && ok "a clone of a shallow copy of a listed root is refused" || bad "shallow clone: exit $rc: $out"
[ ! -e "$HOME/runs/sh" ] && ok "and the folder it cloned is removed" || bad "runs/sh left behind"
git clone -q --depth 1 "file://$t/secret" "$HOME/runs/sh2" && git -C "$HOME/runs/sh2" remote set-url origin https://github.com/a/b.git
out=$(run cloud sh2 sh2 "x" "" "" "" "$root" opus 2>&1); rc=$?
[ "$rc" = 5 ] && grep -q "shallow checkout" <<<"$out" && ok "an existing shallow checkout is refused" || bad "shallow checkout: exit $rc: $out"
out=$(run cloud sh2 sh2 "x" "" "" "" "secret-repo" opus 2>&1) && ok "with no root listed, a shallow checkout starts" || bad "shallow, no root listed: $out"
run stop sh2 >/dev/null 2>&1

echo "== never-github checks --github too, before cloning"
out=$(run cloud gh gh "x" "$t/secret" https://github.com/me/secret-repo.git "" "secret-repo" opus 2>&1); rc=$?
[ "$rc" = 5 ] && grep -q "never goes to GitHub" <<<"$out" && ok "a listed --github is refused" || bad "--github: exit $rc: $out"
[ ! -e "$HOME/runs/gh" ] && ok "and nothing is cloned" || bad "runs/gh left behind"

echo "== a fresh clone that fails a later check isn't stranded"
git init -q "$t/noorigin-src"   # no commit: the clone has nothing to seed from
out=$(run cloud fr fr "x" "$t/noorigin-src" https://github.com/a/b "" "" opus 2>&1); rc=$?
[ "$rc" = 5 ] && grep -q "no commit to seed from" <<<"$out" && ok "it fails" || bad "fresh fail: exit $rc: $out"
[ ! -e "$HOME/runs/fr" ] && ok "and the folder it cloned is removed" || bad "runs/fr left behind"
git -C "$t/noorigin-src" -c user.name=t -c user.email=t@t commit -q --allow-empty -m seed
out=$(run cloud fr fr "x" "$t/noorigin-src" https://github.com/a/b "" "" opus 2>&1) && ok "so the same command, retried, starts" || bad "retry refused: $out"
run stop fr >/dev/null 2>&1

echo "== a failed clone says why, and a GitHub one says what to use instead"
# a git that fails any clone from github.com the way a host with no GitHub login does; others go through
realgit=$(command -v git)
cat > "$t/bin/git" <<EOF
#!/usr/bin/env bash
if [ "\$1" = clone ] && [[ "\$*" == *github.com* ]]; then
  echo "fatal: could not read Username for 'https://github.com': terminal prompts disabled" >&2; exit 128
fi
exec "$realgit" "\$@"
EOF
chmod +x "$t/bin/git"
for u in https://github.com/me/private-repo.git git@github.com:me/private-repo.git ssh://git@github.com/me/private-repo; do
  out=$(run cloud gc gc "x" "$u" "" "" "" opus 2>&1); rc=$?
  [ "$rc" = 5 ] && grep -q "could not read Username" <<<"$out" && grep -q "no GitHub credentials" <<<"$out" \
    && grep -q -- "--github https://github.com/me/private-repo\$" <<<"$out" \
    && ok "$u: git's reason, and --clone <a copy the host reaches> --github <https url>" || bad "$u: exit $rc: $out"
done
[ ! -e "$HOME/runs/gc" ] && ok "and nothing is left in the folder" || bad "runs/gc left behind"
out=$(run cloud gc gc "x" "$t/no-such-repo" "" "" "" opus 2>&1); rc=$?
[ "$rc" = 5 ] && grep -q "does not exist\|not appear to be a git repository" <<<"$out" && ! grep -q "GitHub credentials" <<<"$out" \
  && ok "another failed clone gives git's reason and no GitHub advice" || bad "local clone failure: exit $rc: $out"
rm -f "$t/bin/git"

echo "== the caller checks --label before any ssh"
REMOTE_SESSION_HOST=no-such-host.invalid "$here/bin/remote-session" cloud p probe --model opus --label "" x >/dev/null 2>&1; rc=$?
[ "$rc" = 64 ] && ok "an empty --label is a usage error" || bad "empty label exit $rc (want 64)"
REMOTE_SESSION_HOST=no-such-host.invalid "$here/bin/remote-session" cloud p probe --model opus --label "$(printf 'a%.0s' $(seq 81))" x >/dev/null 2>&1; rc=$?
[ "$rc" = 64 ] && ok "an 81-character --label is a usage error" || bad "long label exit $rc (want 64)"
REMOTE_SESSION_HOST=no-such-host.invalid "$here/bin/remote-session" cloud p probe --model opus --label $'a\nb' x >/dev/null 2>&1; rc=$?
[ "$rc" = 64 ] && ok "a two-line --label is a usage error" || bad "two-line label exit $rc (want 64)"

echo "== a cloud session has no screen: idle, approve, deny and screen refuse it"
mkdir -p "$HOME/.local/state/remote-session"
echo "01FAKE https://claude.ai/code/session_01FAKE $HOME/runs/probe" > "$HOME/.local/state/remote-session/cl.cloud"
for c in "idle cl" "approve cl x" "deny cl" "screen cl 50"; do
  # shellcheck disable=SC2086
  out=$(run $c 2>&1); rc=$?
  [ "$rc" = 5 ] && grep -q "cl is a cloud session (https://claude.ai/code/session_01FAKE); there is no API to" <<<"$out" \
    && ok "${c%% *} refuses it (5), saying where to read its results" || bad "${c%% *} on a cloud session: exit $rc: $out"
done
rm -f "$HOME/.local/state/remote-session/cl.cloud"

echo "== --label of 80 bytes passes the caller's check"
# it goes on past the check to ssh, to a host that never resolves, so it fails there, after the check it tests
out=$(REMOTE_SESSION_HOST=no-such-host.invalid LC_ALL=C "$here/bin/remote-session" cloud p probe --model opus --label "$(printf '·%.0s' $(seq 40))" x 2>&1)
! grep -q -- '--label' <<<"$out" && ok "40 middle dots (80 bytes) pass the --label check" || bad "40 dots: $out"

echo "== $pass passed, $fail failed"
[ "$fail" = 0 ]
