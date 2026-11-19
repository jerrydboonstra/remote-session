#!/usr/bin/env bash
# cloud-live.sh: start a real cloud session the way `remote-session cloud --clone --github` does and
# wait for its push to land on GitHub, which proves the session's checkout has an origin it can push to.
# Costs one short cloud session (Sonnet, or $REMOTE_SESSION_CLOUD_MODEL), which keeps running until archived.
#
#   REMOTE_SESSION_CLOUD_GITHUB=https://github.com/<owner>/<repo>   the repo the session clones and pushes to;
#                                  the Claude GitHub App must be on it, and this machine must read it (git ls-remote)
#   REMOTE_SESSION_CLOUD_CLONE=URL  what the host clones (default: the GitHub URL); its checked-out branch
#                                  must be on GitHub too
# Usage: tests/cloud-live.sh
set -uo pipefail
RS=$(cd "$(dirname "$0")/.." && pwd)/bin/remote-session
gh=${REMOTE_SESSION_CLOUD_GITHUB:-}; [ -n "$gh" ] || { echo "set REMOTE_SESSION_CLOUD_GITHUB to an https://github.com/<owner>/<repo>"; exit 2; }
clone=${REMOTE_SESSION_CLOUD_CLONE:-$gh}
N=rs-cloud-live-$$ branch=work/rs-cloud-live-$$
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
