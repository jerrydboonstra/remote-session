#!/usr/bin/env bash
# unit-social-card.sh: the GitHub social card is set in a font the repository ships. assets/social-preview.recipe.md names font
# files under assets/fonts/, each there with its family's <Family>-LICENSE.txt beside it, and no /System/ path; its script
# is run (with a stand-in for Pillow) and prints the text-to-background contrast ratios, stopping under 4.5; both cards (dark and light) are 1280x640. Reads files only
# (no Pillow, no host, tmux or ssh).
# Usage: tests/unit-social-card.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
here=$(cd "$(dirname "$0")/.." && pwd)
recipe=$here/assets/social-preview.recipe.md
fonts=$here/assets/fonts

echo "== the recipe's fonts"
grep -q '/System/' "$recipe" && bad "the recipe names a /System/ path" || ok "no /System/ path"
named=$(grep -oE '(assets/)?fonts/[A-Za-z0-9._-]+\.(ttf|otf)' "$recipe" | sed 's/^assets\///' | sort -u)
[ -n "$named" ] && ok "the recipe names a font file under assets/fonts/" || bad "no font file under assets/fonts/ in the recipe"
for f in $named; do
  file=${f#fonts/}; family=${file%%-*}
  [ -s "$fonts/$file" ] && ok "$file is there" || bad "$file is named and missing"
  grep -q 'SIL OPEN FONT LICENSE' "$fonts/$family-LICENSE.txt" 2>/dev/null && ok "$family-LICENSE.txt beside it" || bad "no $family-LICENSE.txt with the licence beside $file"
done
for f in "$fonts"/*.ttf "$fonts"/*.otf; do
  [ -e "$f" ] || continue
  grep -qF "fonts/${f##*/}" "$recipe" && ok "${f##*/} is used by the recipe" || bad "${f##*/} is shipped and the recipe does not name it"
done

echo "== the recipe's contrast check, run"
rs_tmpdir
# the recipe's own script, run with a stand-in for Pillow that draws and saves nothing
mkdir -p "$t/PIL"
cat > "$t/PIL/__init__.py" <<'PY'
class _Pic:
    width, height = 1000, 500
    def __getattr__(self, name):
        if name in ("convert", "resize", "crop", "getchannel", "point"):
            return lambda *a, **k: self
        return lambda *a, **k: None
    def getpixel(self, xy): return (0, 0, 0)
    def getbbox(self): return (0, 0, 1, 1)
class Image:
    LANCZOS = 0
    open = new = staticmethod(lambda *a, **k: _Pic())
class ImageDraw:
    class Draw:
        def __init__(self, canvas): pass
        def textbbox(self, xy, text, font=None): return (0, 0, 100, 20)
        def text(self, *a, **k): pass
class ImageFont:
    truetype = staticmethod(lambda *a, **k: None)
PY
sed -n '/^```python$/,/^```$/p' "$recipe" | sed '1d;$d' > "$t/card.py"
out=$(cd "$t" && PYTHONDONTWRITEBYTECODE=1 python3 card.py 2>&1); rc=$?
n=$(grep -c ' contrast {' <<<"$out")
[ "$rc" = 0 ] && [ "$n" = 2 ] && ok "the script runs and prints both cards' contrast ratios" || bad "script: exit $rc, $n contrast lines: $(tail -1 <<<"$out")"
# each card's pitch colour in turn made a grey that is under 4.5 on its background: the script must stop
for pair in 'dark (0xC8, 0xC6, 0xC0) (0x55, 0x55, 0x55)' 'light (0x55, 0x55, 0x5C) (0x99, 0x99, 0x99)'; do
  mode=${pair%% *}; rest=${pair#* }; from=${rest%%) *}\); to=${rest#*) }
  python3 -c 'import sys; p, a, b = sys.argv[1:]; s = open(p).read(); assert s.count(a) == 1, a; open(p + ".low", "w").write(s.replace(a, b))' "$t/card.py" "$from" "$to" 2>"$t/err" \
    || { bad "$mode: the pitch colour $from is not in the script once"; continue; }
  out=$(cd "$t" && PYTHONDONTWRITEBYTECODE=1 python3 card.py.low 2>&1); rc=$?
  [ "$rc" != 0 ] && grep -q 'under 4\.5' <<<"$out" && ok "a $mode card under 4.5 stops the script" || bad "$mode card under 4.5: exit $rc: $(tail -1 <<<"$out")"
done

echo "== the cards"
for f in social-preview.png social-preview-light.png; do
  size=$(python3 -c 'import struct, sys; h = open(sys.argv[1], "rb").read(24); assert h[:8] == b"\x89PNG\r\n\x1a\n"; print("%d %d" % struct.unpack(">II", h[16:]))' "$here/assets/$f" 2>/dev/null)
  [ "$size" = "1280 640" ] && ok "$f is 1280x640" || bad "$f: ${size:-missing}"
done
rs_summary
