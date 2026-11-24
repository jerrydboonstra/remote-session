# size-guard.sh: the convergence guard's checker, sourced by unit-lib-split.sh:  . "$(dirname "$0")/lib/size-guard.sh"
#   rs_oversize <root> [limit]   prints each file in <root>/bin and <root>/lib that is <limit> bytes or more (default 45000), one per line as "<bytes> <path>"
# The neckbeard vet reads a file only up to 50,000 bytes, so the plugin keeps every file under 45,000: the split into lib/ stays a split.
rs_oversize() {
  local f n lim=${2:-45000}
  for f in "$1"/bin/* "$1"/lib/*; do
    [ -f "$f" ] || continue
    n=$(wc -c < "$f" | tr -d ' ')
    [ "$n" -lt "$lim" ] || echo "$n $f"
  done
}
