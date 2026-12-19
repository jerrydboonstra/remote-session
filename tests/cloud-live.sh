#!/usr/bin/env bash
# cloud-live.sh: start a real cloud session the way `remote-session cloud --clone --github` does and
# wait for its push to land on GitHub, which proves the session's checkout has an origin it can push to.
# Costs one short cloud session (Sonnet, or $REMOTE_SESSION_CLOUD_MODEL), which keeps running until archived.
#
#   REMOTE_SESSION_CLOUD_GITHUB=https://github.com/<owner>/<repo>   the repo the session clones and pushes to;
#                                  the Claude GitHub App must be on it, and this machine must read it (git ls-remote)
#   REMOTE_SESSION_CLOUD_CLONE=URL  what the host clones (default: the GitHub URL); its checked-out branch
#                                  must be on GitHub too
#   REMOTE_SESSION_CLOUD_REPLIES=1  run the replies check instead: cloud --replies, reply, send, reply, once, against the repo above (a private
#                                  test repo with a first commit; this machine must read it, and its caller needs git). Each reply is waited for
#                                  up to 10 minutes. Costs one short cloud session and its two prompts
# Usage: tests/cloud-live.sh
set -uo pipefail
RS=$(cd "$(dirname "$0")/.." && pwd)/bin/remote-session
gh=${REMOTE_SESSION_CLOUD_GITHUB:-}; [ -n "$gh" ] || { echo "set REMOTE_SESSION_CLOUD_GITHUB to an https://github.com/<owner>/<repo>"; exit 2; }
clone=${REMOTE_SESSION_CLOUD_CLONE:-$gh}
N=rs-cloud-live-$$ branch=work/rs-cloud-live-$$
if [ "${REMOTE_SESSION_CLOUD_REPLIES:-}" = 1 ]; then
  # cloud --replies: start with a prompt that asks one word back, read it with reply, send a second prompt, read the second reply
  # wait_reply <word>: reply until it prints a text holding <word> (exit 0), up to 10 minutes; exit 8 is "not yet", exit 5 stops at once
  wait_reply() {
    local i r e
    for i in $(seq 1 60); do
      r=$("$RS" reply "$N" 2>"$TMPDIR_RS/err"); e=$?
      echo "  reply try $i: exit $e${r:+, stdout: $(printf %s "$r" | head -c 200)} $(head -c 300 "$TMPDIR_RS/err" | tr '\n' ' ')"
      if [ "$e" = 0 ]; then grep -q "$1" <<<"$r" && return 0; echo "  FAIL  the reply doesn't hold $1"; return 1; fi
      [ "$e" = 8 ] || { echo "  FAIL  reply exited $e"; return 1; }
      sleep 10
    done
    echo "  FAIL  no reply holding $1 after 10 minutes"; return 1
  }
  TMPDIR_RS=$(mktemp -d); trap 'rm -rf "$TMPDIR_RS"; "$RS" stop "$N" >/dev/null 2>&1' EXIT
  echo "== 1. start $N with --replies from --clone $clone --github $gh"
  out=$("$RS" cloud "$N" "$N" --clone "$clone" --github "$gh" --replies --model "${REMOTE_SESSION_CLOUD_MODEL:-sonnet}" --label "rs cloud-live · replies" "A test of remote-session. Answer with the single word PONGONE, and nothing else, as your final answer." 2>&1); rc=$?
  echo "$out"
  [ "$rc" = 0 ] || { echo "  FAIL  the start failed (exit $rc)"; exit 1; }
  echo "== 2. reply to the first prompt"
  wait_reply PONGONE || { echo "  FAIL  step 2; read the session page: $(grep -oE 'https://claude\.ai/code/session_[A-Za-z0-9]+' <<<"$out")"; git ls-remote "$gh" 2>&1 | head -5; exit 1; }
  echo "  ok    the first reply came back through git"
  echo "== 3. send a second prompt"
  out=$("$RS" send "$N" "A second test. Answer with the single word PONGTWO, and nothing else, as your final answer." 2>&1); rc=$?
  echo "$out"
  [ "$rc" = 0 ] || { echo "  FAIL  the send failed (exit $rc)"; exit 1; }
  echo "== 4. reply to the second prompt"
  wait_reply PONGTWO || { echo "  FAIL  step 4"; git ls-remote "$gh" 2>&1 | head -5; exit 1; }
  echo "  ok    the second reply came back, and it is not the first"
  echo "  (the branch remote-session-replies stays in $gh; archive the session on claude.ai)"
  exit 0
fi
prompt="A test of remote-session. Run exactly: git remote -v; git checkout -b $branch && git commit --allow-empty -m 'remote-session cloud-live probe' && git push -u origin $branch. Report each output, then stop. Change nothing else."
echo "== start $N from --clone $clone --github $gh"
out=$("$RS" cloud "$N" "$N" --clone "$clone" --github "$gh" --model "${REMOTE_SESSION_CLOUD_MODEL:-sonnet}" --label "rs cloud-live · probe" "$prompt" 2>&1); rc=$?
echo "$out"
[ "$rc" = 0 ] || { echo "  FAIL  the start failed (exit $rc)"; exit 1; }
echo "== wait up to 10 minutes for $branch on $gh"
for i in $(seq 1 60); do
  if git ls-remote --exit-code "$gh" "refs/heads/$branch" >/dev/null 2>&1; then
    echo "  ok    the session pushed $branch: its checkout has an origin"
    "$RS" stop "$N" >/dev/null 2>&1
    echo "  (delete the branch with: git push $gh :$branch; archive the session on claude.ai)"; exit 0
  fi; sleep 10
done
echo "  FAIL  no $branch on $gh after 10 minutes; read the session page: $(grep -oE 'https://claude\.ai/code/session_[A-Za-z0-9]+' <<<"$out")"
"$RS" stop "$N" >/dev/null 2>&1; exit 1
