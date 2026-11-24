# host-body.sh: the host's half of remote-session (REMOTE) is in <plugin root>/lib/host-*.sh, joined in name order by the entry, and the caller's helpers and command branches are in lib/caller-*.sh.
# A test that read REMOTE out of bin/remote-session, or lifted a host function from it, reads it through these:  . "$(dirname "$0")/lib/host-body.sh"
#   rs_host_text <root>   the host files' text, joined by cat in name order: what the old here-document held, so a sed or awk over it works as it did
#   rs_host_body <root>   REMOTE as the entry builds it (the same `read -r -d ''` form, so the same trimming), printed without a newline at the end
#   rs_caller_text <root> the caller's files (lib/caller-*.sh), joined by cat in name order: the helpers and command branches that moved out of the entry
#   rs_all_text <root>    the entry, the caller's files and the host files together, for a check that scans every line the plugin runs
rs_host_text() { cat "$1"/lib/host-*.sh; }
rs_host_body() { local b; read -r -d '' b < <(rs_host_text "$1") || true; printf '%s' "$b"; }
rs_caller_text() { cat "$1"/lib/caller-*.sh; }
rs_all_text() { cat "$1/bin/remote-session"; rs_caller_text "$1"; rs_host_text "$1"; }
