# The cloud command's host half: start a Claude Code cloud session from a checkout on the host. Called by the cloud) branch of
# host-3-commands.sh with the host body's arguments; its variables are globals, which the EXIT trap it sets reads
rs_cloud_cmd() {
  sess "$1"; dir=$2 prompt=$3 clone=$4 github=$5 label=${6:-$1} never=${7:-} model=${8:-}
  # always named by the caller: a cloud session must never run on the account's default model
  [ -n "$model" ] || fail "cloud needs a model (--model); there is no default"
  runs_folder
  case $dir in /*) d=$dir ;; *) d=$RUNS/$dir ;; esac
  d=$(canon "$d")
  [[ $d == "$RUNS"/* ]] || fail "$d is outside $RUNS"
  [ -f "$CF" ] && fail "$1 already names a cloud session ($(cloud_url)); stop it first"
  tm has-session -t "=$S" 2>/dev/null && fail "$1 is already running; stop it first"
  no_other "$1"
  # repos named in the caller's never-github list must not reach GitHub; refuse them wherever they could
  # come in: by text in the clone URL, the origin or --github, and by content (a listed root commit)
  # Normalize once for both parsers. surrogateescape keeps stray Latin-1 bytes distinct from valid UTF-8,
  # so trimming a standalone a0 never cuts a UTF-8 letter such as c3 a0 (a with a grave accent).
  never=$(printf '%s' "$never" | python3 -I -c '
import sys
text = sys.stdin.buffer.read().decode("utf-8-sig", "surrogateescape").replace("\r\n", "\n").replace("\r", "\n")
entries = [line.split("#", 1)[0].strip(" \t\v\f\u00a0\udca0") for line in text.split("\n")]
sys.stdout.buffer.write("\n".join(entries).encode("utf-8", "surrogateescape"))
') || fail "could not normalize never-github on this host"
  # a text line, like a root line below, is read past an inline # comment and the spaces (a CR included) around it, so
  # "project-a # the private repo" refuses project-a rather than standing as a pattern nothing matches
  # C on the read: bash 5.2 in UTF-8 reads a newline into a stray byte before it, and a name is lost
  nogh() { local w; shopt -s nocasematch; while LC_ALL=C IFS= read -r w; do w=${w%%#*}; w=${w#"${w%%[![:space:]]*}"}; w=${w%"${w##*[![:space:]]}"}
    [ -n "$w" ] && [[ $1 == *"$w"* ]] && fail "$1 matches '$w' in never-github, which never goes to GitHub"; done <<<"$never"; shopt -u nocasematch; }
  # a root line is a full sha, read past spaces, a CR and an inline # comment so a stray one can't void it.
  # A shallow checkout's roots are its shallow boundary, not the repo's, so with any root listed it is
  # refused; every local ref counts, not only HEAD
  roots=$(export LC_ALL=C; sed 's/#.*//; s/[[:space:]]//g' <<<"$never" | tr A-F a-f | grep -xE '[0-9a-f]{40}' || true)
  noroot() {
    local r; [ -n "$roots" ] || return 0
    [ "$(git -C "$d" rev-parse --is-shallow-repository)" = false ] || fail "$d is a shallow checkout, so its root commit can't be checked against never-github; use a full clone"
    for r in $(git -C "$d" rev-list --max-parents=0 --all); do grep -qxF "$r" <<<"$roots" && fail "$d has root commit $r, which never-github lists: that repo never goes to GitHub"; done; return 0; }
  nogh "$clone"; nogh "$github"
  # a folder this call clones is removed again if anything fails before the session starts, so a retry
  # with the same --clone and --github isn't refused as an existing checkout
  cloned=""; trap '[ -z "$cloned" ] || rm -rf -- "$cloned"' EXIT
  if [ -d "$d/.git" ]; then
    # --github rewrites origin, so only on a folder this call clones: an existing checkout (a reviewer's,
    # say) would have its origin pointed at GitHub for good, and its next push would go there
    [ -z "$github" ] || fail "$d is already a checkout (origin $(git -C "$d" config --get remote.origin.url)); --github applies only to a folder this call clones with --clone"
    [ -z "$clone" ] || fail "$d is already a checkout; drop --clone to use it as it is"
  else
    [ -n "$clone" ] || fail "$d is not a git checkout; pass --clone URL"
    [ -e "$d" ] && fail "$d exists but isn't a git checkout"
    # say git's own reason; never wait on a credential prompt
    cloned=$d; err=$(GIT_TERMINAL_PROMPT=0 git clone -q "$clone" "$d" </dev/null 2>&1) || {
      why=$(grep -v '^[[:space:]]*$' <<<"$err" | tail -2 | tr '\n' ' ')
      # the host has no GitHub login (the cloud side does), so a private GitHub repo can't be cloned here
      if [[ $clone =~ ^(https://|ssh://)?([^@/]*@)?github\.com[:/]([^/]+)/([^/]+)$ ]]; then
        gh="https://github.com/${BASH_REMATCH[3]}/${BASH_REMATCH[4]%.git}"
        fail "git clone $clone failed: ${why}This host has no GitHub credentials (none are needed for cloud), so it can't clone a private GitHub repo. Clone from a copy it can reach instead, such as a git server of your own over ssh, and point the session at GitHub: --clone <that url> --github $gh"
      fi
      fail "git clone $clone failed: $why"; }
  fi
  # the URL as configured, not as this host rewrites it: a url.insteadOf that sends GitHub https origins
  # over ssh here (a host's own deploy keys) doesn't change what the cloud side clones
  o=$(git -C "$d" config --get remote.origin.url) || fail "$d has no origin"
  nogh "$o"
  git -C "$d" rev-parse -q --verify HEAD >/dev/null || fail "$d has no commit to seed from"
  noroot
  # every check on the clone has passed before origin changes
  [ -n "$github" ] && { git -C "$d" remote set-url origin "$github" || fail "couldn't set origin"; o=$github; }
  # --cloud clones the origin on GitHub's side
  [[ $o == https://github.com/* ]] || fail "origin is $o; a cloud session needs an https://github.com/ origin (pass --github with --clone)"
  # --ref pins the start to that GitHub clone, at the branch checked out here (HEAD's commit when
  # detached) as GitHub has it. Without it, a start that can't use the GitHub repo (the GitHub App not
  # set up for it, a failed preflight) silently uploads this folder's commits instead, and that session
  # has no origin, so it can't push its results (seen 2026-10-03). With it, claude refuses and says why.
  ref=$(git -C "$d" symbolic-ref -q --short HEAD || git -C "$d" rev-parse HEAD)
  trust "$d"
  mkdir -p "$STATE"; keep600 "$STATE/$1.prompt" "$prompt"; printf '%s' "$label" > "$STATE/$1.label"; printf '%s' "$model" > "$STATE/$1.model"; printf '%s' "$ref" > "$STATE/$1.ref"
  # claude --cloud refuses to run without a terminal, so it runs in a pane that outlives it
  tm new-session -d -s "$S" -x 200 -y 50 -c "$d" \
    "$(cd_or_gone "$d" 'echo RS-EXIT=5; ')${scrub}DISABLE_AUTOUPDATER=1 claude -n \"\$(cat $STATE/$1.label)\" --model \"\$(cat $STATE/$1.model)\" --ref \"\$(cat $STATE/$1.ref)\" --cloud \"\$(cat $STATE/$1.prompt)\"; echo RS-EXIT=\$?; sleep 300" </dev/null >/dev/null 2>&1
  for i in $(seq 1 240); do
    sleep 0.5; p=$(tm capture-pane -p -J -t "=$S:" -S -200 2>/dev/null)
    grep -q 'RS-EXIT=' <<<"$p" && break
    grep -qiE 'trust the files|Yes, I trust' <<<"$p" && break
  done
  tm kill-session -t "=$S" 2>/dev/null
  url=$(grep -oE 'https://claude\.ai/code/session_[A-Za-z0-9]+' <<<"$p" | head -1)
  rm -f "$STATE/$1.label" "$STATE/$1.model" "$STATE/$1.ref"
  [ -n "$url" ] && grep -q 'RS-EXIT=0' <<<"$p" || rm -f "$STATE/$1.prompt"
  [ -n "$url" ] && grep -q 'RS-EXIT=0' <<<"$p" || fail "no cloud session: $(grep -v '^[[:space:]]*$' <<<"$p" | tail -5 | tr '\n' ' ')"
  echo "${url##*/} $url $d" > "$CF"; cloned=""
  say "started cloud $1: $url"
}
