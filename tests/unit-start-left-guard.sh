#!/usr/bin/env bash
# unit-start-left-guard.sh: every way out of `start` after a failure ends with the start-left line, by one path. The host's fail()
# and busy_typing() call start_left before they exit; the start branch of lib/host-3-commands.sh (its nested functions included)
# holds no exit of its own and calls namecheck only in a subshell; any other host function that exits non-zero by itself is on a
# known list of functions start never reaches, so a new exit on start's path is red here until it goes through fail. The caller
# prints start's last line from its EXIT trap, and remote() strips the host's own line. `capabilities` lists start-left, and SKILL.md's launcher section
# states the contract. Reads files only (no tmux, ssh or claude). Usage: tests/unit-start-left-guard.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
ROOT=$(cd "$(dirname "$0")/.." && pwd)
rs_tmpdir
# the functions that exit non-zero by themselves and start never reaches: clear --save's two refusals (save_top, save_whole),
# clean's keep, rc's rc_switch and send's send_into
OFFPATH='save_top save_whole keep rc_switch send_into'

# exits <file>...: "<file>:<line>:f:<function>" or "<file>:<line>:c:<case label>" for each shell exit that isn't `exit 0`: a
# non-zero or variable code, or a bare `exit` where a command starts (it keeps the last status). Quotes are taken out (an awk program's own exit,
# inside single quotes across lines, is not one), and a here-document's body is skipped (it is another program's text).
# f: the innermost function still open; c: else the last case label at column 0. A file it can't read (a quote, brace or
# here-document still open at its end) prints "<file>:unreadable"
exits() {
  awk '
    function done_file() { if (fname != "" && (inS || inD || hd != "" || depth || bal)) printf "%s:unreadable\n", fname }
    FNR == 1 { done_file(); fname = FILENAME; inS = 0; inD = 0; depth = 0; bal = 0; label = ""; hd = "" }
    hd != "" { t = $0; sub(/^\t*/, "", t); if (t == hd) hd = ""; next }
    { code = ""; n = length($0)
      for (i = 1; i <= n; i++) { c = substr($0, i, 1)
        if (inS) { if (c == "\047") inS = 0; continue }
        if (inD) { if (c == "\\") { i++; continue }; if (c == "\"") inD = 0; continue }
        if (c == "\\") { i++; continue }
        if (c == "\047") { inS = 1; code = code "Q"; continue }
        if (c == "\"") { inD = 1; code = code "Q"; continue }
        if (c == "#" && (i == 1 || substr($0, i - 1, 1) ~ /[ \t;]/)) break
        code = code c }
      # a here-document (<<WORD, <<-WORD, <<"WORD" or <<'\''WORD'\'', not <<<): skip its body. Its quoted word was taken out with
      # the quotes, so the raw line is read for it
      if (match($0, /<<-?[ \t]*["\047]?[A-Za-z_][A-Za-z_0-9]*["\047]?/) && substr($0, RSTART, 3) != "<<<") {
        hd = substr($0, RSTART, RLENGTH); gsub(/^<<-?[ \t]*|["\047]/, "", hd) }
      if (code ~ /^[a-z][a-z-]*\)/) { label = code; sub(/\).*/, "", label) }
      hdr = ""; if (match(code, /^[ \t]*[a-z_][a-z_0-9]*\(\) *\{/)) { hdr = code; sub(/^[ \t]*/, "", hdr); sub(/\(.*/, "", hdr) }
      opens = gsub(/\{/, "{", code); closes = gsub(/\}/, "}", code)
      if (hdr != "" && opens > closes) { depth++; fstack[depth] = hdr; fbal[depth] = bal }
      if (code ~ /(^|[;&|{(][ \t]*|[ \t])exit[ \t]+([1-9]|Q|\$)/ || code ~ /(^[ \t]*|[;&|{(][ \t]*|(then|do|else)[ \t]+)exit[ \t]*($|[;&|)}])/)
        printf "%s:%d:%s\n", FILENAME, FNR, (hdr != "" ? "f:" hdr : (depth ? "f:" fstack[depth] : "c:" label))
      bal += opens - closes
      while (depth && bal <= fbal[depth]) depth--
    }
    END { done_file() }' "$@"
}
# stray <host files...>: the exits outside the known places: fail, busy_typing, the OFFPATH functions start never reaches, and the
# branches of commands other than start (a case label, never a function that shares its name). An unreadable file is one too
stray() {
  local f l k fn out=""
  while IFS=: read -r f l k fn; do
    [ "$l" = unreadable ] && { out+="${f##*/}:unreadable "; continue; }
    case $k:$fn in c:start) ;; c:*) continue ;; f:*) case " fail busy_typing $OFFPATH " in *" $fn "*) continue ;; esac ;; esac
    out+="${f##*/}:$l:$fn "
  done < <(exits "$@")
  printf '%s' "$out"
}

echo "== the scan finds an exit and names its function or case label"
cat > "$t/a.sh" <<'EOF'
one() { echo x; exit 1; }
two() {
  awk '{ exit 1 }
    END { exit 2 }'
  exit 5
}
start)
  inner() {
    exit 3
  }
  [ -n "$x" ] || exit "$rc" ;;
idle)
  exit 4 ;;
EOF
got=$(exits "$t/a.sh" | sed "s|$t/||")
want=$'a.sh:1:f:one\na.sh:5:f:two\na.sh:9:f:inner\na.sh:11:c:start\na.sh:13:c:idle'
[ "$got" = "$want" ] && ok "it names one, two (not the awk exits), inner, start and idle" || bad "scan: $(tr '\n' ' ' <<<"$got")"

echo "== counterexamples the guard must name: a bare exit, a function named like a case label, unreadable syntax"
cat > "$t/b.sh" <<'EOF'
quiet() { false; exit; }
list() { exit 5; }
hook() {
  cat > x <<'HOOK'
exit 7
HOOK
}
list)
  exit 4 ;;
EOF
got=$(stray "$t/b.sh")
[[ $got == *b.sh:1:quiet* ]] && ok "a bare exit (false; exit) is named" || bad "bare exit not named: $got"
[[ $got == *b.sh:2:list* ]] && ok "a function named list is named, though a case label list) exists" || bad "list() not named: $got"
[[ $got == *b.sh:5:* ]] && bad "an exit inside a here-document is named: $got" || ok "an exit inside a here-document's body is not"
[[ $got == *b.sh:9:* ]] && bad "the list) branch's own exit is named: $got" || ok "the list) branch's own exit is not"
printf 'broken() {\n  echo "x\n}\n' > "$t/c.sh"
[[ $(stray "$t/c.sh") == *c.sh:unreadable* ]] && ok "a file with a quote left open is unreadable, and that fails" || bad "unreadable not named: $(stray "$t/c.sh")"

echo "== fail and busy_typing print the start-left line before they exit"
for f in fail busy_typing; do
  body=$(grep -hE "^$f\(\) \{" "$ROOT"/lib/host-*.sh)
  [[ $body == *start_left*exit* ]] && ok "$f calls start_left, then exits" || bad "$f: $body"
done
grep -qE '^start_left\(\) \{' "$ROOT"/lib/host-1-helpers.sh && ok "start_left is defined in lib/host-1-helpers.sh" || bad "no start_left"
sl=$(sed -n '/^start_left() {/,/^}/p' "$ROOT/lib/host-1-helpers.sh")
[[ $sl == *type_unlock*start-left:* ]] && ok "start_left releases a held typing lock before its line" || bad "start_left: no type_unlock before the line"

echo "== no exit on start's path but through fail"
startbr=$(awk '/^start\)/ {on = 1} on && /^[a-z][a-z-]*\)/ && !/^start\)/ {on = 0} on' "$ROOT/lib/host-3-commands.sh")
[ -n "$startbr" ] && ok "found the start branch ($(grep -c . <<<"$startbr") lines)" || bad "no start branch in lib/host-3-commands.sh"
printf '%s\n' "$startbr" > "$t/start.sh"
hits=$(exits "$t/start.sh")
[ -z "$hits" ] && ok "the start branch and its nested functions hold no exit of their own" || bad "exits in start: $(sed "s|$t/||" <<<"$hits" | tr '\n' ' ')"
# namecheck (sent from the caller) exits by itself: every host call runs it in a subshell, so its refusal goes through fail
bare=$(grep -nE '(^|[;&|{][ \t]*|[ \t])namecheck ' "$ROOT"/lib/host-*.sh | grep -vE '^[^:]*:[0-9]+:[ \t]*#' | grep -vE '\([ \t]*namecheck ' || true)
[ -z "$bare" ] && ok "every host call of namecheck is in a subshell, so its exit becomes fail's" || bad "bare namecheck: $bare"
other=$(stray "$ROOT"/lib/host-*.sh)
[ -z "$other" ] && ok "every other exit is in fail, busy_typing, another command's branch, or $OFFPATH" || bad "exits outside the known places: $other"

echo "== what start reaches: no off-path function, and no fail inside a \$( ) or a pipe"
# reach <host files...>: python lexes the host files (quotes, $( ), backticks, ( ) groups, { } blocks, if/while/for/case, [[ ]],
# ${ }, $(( )), here-documents and pipes, each across lines), follows calls from start's branch of the command case (a function's
# name as a word in code), and prints "offpath <fn>" for a listed function start reaches, "subshell <fn>: <line>" for a call to a
# function that can reach fail made in a subshell (a $( ), backticks, a ( ) group, any part of a pipeline, or in the background),
# "exit <fn>: <line>" for an exit other than exit 0 on start's path outside fail and busy_typing (a quoted $( ) included), and
# "unreadable: <file>:<line>: <why>" for syntax it can't follow, which fails too. tm is left out of the fail set: its only fail is
# its own guard against ending a server or an unnamed session, which no read inside $( ) asks for
reach() {
  OFFPATH=$OFFPATH python3 -I - "$@" <<'PY'
import os, re, sys
# A small shell lexer: it follows quotes, $( ), backticks, ( ) groups, { } blocks, if/while/for/case, [[ ]], ${ }, $(( )),
# here-documents and pipes across lines, so it knows for each word whether it runs in a subshell. Syntax it can't follow
# (a ( where no group, array or function can start, a ) or } that closes nothing, anything left open at a file's end) makes the
# file unreadable, which fails the guard.
WORD = re.compile(r'[a-z_][a-z_0-9]*')
CMDK = ('top', 'func', 'brace', 'paren', 'sub', 'bt', 'kw', 'case')
class Bad(Exception): pass
def newpipe(): return {'piped': False}
class F:
    def __init__(s, kind, parent=None, func=None, arm=False):
        s.kind, s.pipe, s.cmd, s.wb, s.wq, s.wl = kind, newpipe(), True, '', False, 0
        s.redir, s.mode, s.close, s.words = False, None, None, set()
        if parent is None or kind == 'func':
            s.outer, s.subshell = [], False
            s.func = func if kind == 'func' else None
            s.arm = False
        else:
            s.outer = parent.outer + [parent.pipe]
            s.subshell = parent.subshell or kind in ('paren', 'sub', 'bt')
            s.func, s.arm = parent.func, parent.arm
events, funcs, bad = [], {}, []
def lex(path, text):
    host3 = os.path.basename(path).startswith('host-3')
    lines = text.split('\n')
    st = [F('top')]
    pend = []   # here-documents waiting for the end of their line: (word, strip tabs, quoted)
    i, n, ln = 0, len(text), 1
    def top(): return st[-1]
    def owner(f): return f.func or ('start' if f.arm else '-')
    def rec(f, w, line, cmd):
        if f.kind not in CMDK and f.kind not in ('test', 'param', 'dq', 'array', 'arith'): return
        for m in WORD.findall(w):
            events.append(('word', m, path, line, owner(f), f.subshell, f.outer + [f.pipe]))
            if f.func: funcs.setdefault(f.func, set()).add(m)
        if cmd: events.append(('cmd', w, path, line, owner(f), f.subshell, f.outer + [f.pipe]))
    def sep(f):
        f.pipe, f.cmd = newpipe(), True
    def push(kind, **k):
        f = F(kind, top(), **k); st.append(f); return f
    def pop(*kinds):
        f = top()
        if f.kind not in kinds or len(st) == 1: raise Bad('%s closes nothing (in %s)' % ('/'.join(kinds), f.kind))
        st.pop(); top().cmd = False
        return f
    def flush(f):
        w, q, line = f.wb, f.wq, f.wl or ln
        f.wb, f.wq, f.wl = '', False, 0
        if not w and not q: return
        if f.redir: f.redir = False; rec(f, w, line, False); return
        if f.kind == 'case' and f.mode == 'head':
            if w == 'in' and not q: f.mode = 'pat'
            return
        if f.kind not in CMDK: rec(f, w, line, False); return
        if f.cmd and not q:
            if w == '{':
                if getattr(f, 'fname', None):
                    name = f.fname; f.fname = None
                    funcs.setdefault(name, set()); push('func', func=name); return
                push('brace'); return
            if w == '}': pop('brace', 'func'); return
            if w in ('if', 'while', 'until', 'for', 'select'):
                g = push('kw'); g.close = 'fi' if w == 'if' else 'done'
                if w in ('for', 'select'): g.cmd = False
                return
            if w in ('then', 'do', 'else', 'elif'): sep(f); return
            if w in ('fi', 'done'):
                if f.kind != 'kw' or f.close != w: raise Bad('%s closes nothing' % w)
                pop('kw'); return
            if w == 'case':
                g = push('case'); g.mode = 'head'; g.top3 = host3 and len(st) == 2; return
            if w == 'esac' and f.kind == 'case': pop('case'); return
            if w == '[[': push('test'); return
            if w == '!': return
            if re.match(r'[A-Za-z_][A-Za-z0-9_]*\+?=', w): rec(f, w, line, False); return
            rec(f, w, line, True); f.cmd = False; return
        rec(f, w, line, False)
    def heredocs():
        nonlocal i, ln
        while pend:
            word, strip, quoted = pend.pop(0)
            body = []
            while True:
                if i >= n: raise Bad('here-document %s never ends' % word)
                e = text.find('\n', i); e = n if e < 0 else e
                l = text[i:e]; i = e + 1; ln += 1
                if (l.lstrip('\t') if strip else l) == word: break
                body.append((ln - 1, l))
            if quoted: continue
            f = top()
            for bl, l in body:   # an unquoted here-document's $( ) and backticks run: their words are a subshell's
                for m in re.finditer(r'\$\(([^()]*)\)|`([^`]*)`', l):
                    for w in WORD.findall(m.group(1) or m.group(2) or ''):
                        events.append(('word', w, path, bl, owner(f), True, []))
                rest = re.sub(r'\$\(([^()]*)\)|`([^`]*)`', '', l)
                if '$(' in rest or '`' in rest: raise Bad('a here-document line the scanner can\'t follow')
    try:
        while i < n:
            c = text[i]; f = top(); k = f.kind
            nx = text[i + 1] if i + 1 < n else ''
            # inside double quotes: only \, $ and ` mean anything
            if k == 'dq':
                if c == '\\': i += 2; continue
                if c == '"': st.pop(); i += 1; continue
                if c == '$' and nx == '(':
                    if text.startswith('$((', i): push('arith').depth = 0; i += 3; continue
                    push('sub'); i += 2; continue
                if c == '$' and nx == '{': push('param'); i += 2; continue
                if c == '`': push('bt'); i += 1; continue
                if c == '\n': ln += 1
                i += 1; continue
            if k == 'case' and f.mode == 'pat':
                if c in ' \t': i += 1; continue
                if c == '\n': ln += 1; i += 1; continue
                if c == '#':
                    while i < n and text[i] != '\n': i += 1
                    continue
                if re.match(r'esac\b', text[i:i + 5]): st.pop(); top().cmd = False; i += 4; continue
                j, d, pat = i, 0, ''
                if text[j] == '(': j += 1
                while j < n:
                    ch = text[j]
                    if ch == "'": e = text.index("'", j + 1); pat += text[j:e + 1]; j = e + 1; continue
                    if ch == '"': e = text.index('"', j + 1); pat += text[j:e + 1]; j = e + 1; continue
                    if ch == '(': d += 1
                    elif ch == ')':
                        if d == 0: break
                        d -= 1
                    elif ch == '\n': raise Bad('a case pattern runs past its line')
                    pat += ch; j += 1
                if j >= n: raise Bad('a case pattern never ends')
                f.mode, f.pipe, f.cmd = 'body', newpipe(), True
                if getattr(f, 'top3', False): f.arm = pat.strip() == 'start'
                i = j + 1; continue
            if k == 'arith':
                if c == '(': f.depth += 1
                elif c == ')':
                    if f.depth: f.depth -= 1
                    elif nx == ')': st.pop(); i += 2; continue
                    else: raise Bad('an arithmetic ) closes nothing')
                elif c == '\n': ln += 1
                i += 1; continue
            if c == '\\':
                if nx == '\n': ln += 1; i += 2; continue
                f.wq = True; f.wb += nx; i += 2; continue
            if c == "'":
                e = text.find("'", i + 1)
                if e < 0: raise Bad('a single quote never closes')
                ln += text.count('\n', i, e); f.wq = True; f.wl = f.wl or ln; i = e + 1; continue
            if c == '"': f.wq = True; f.wl = f.wl or ln; push('dq'); i += 1; continue
            if c == '`':
                if k == 'bt': flush(f); st.pop(); i += 1; continue
                f.wq = True; f.wl = f.wl or ln; push('bt'); i += 1; continue
            if c == '$':
                f.wl = f.wl or ln
                if nx == '(':
                    f.wq = True
                    if text.startswith('$((', i): push('arith').depth = 0; i += 3; continue
                    push('sub'); i += 2; continue
                if nx == '{': f.wq = True; push('param'); i += 2; continue
                if nx == "'":
                    j = i + 2
                    while j < n and text[j] != "'": j += 2 if text[j] == '\\' else 1
                    if j >= n: raise Bad("a $' quote never closes")
                    f.wq = True; i = j + 1; continue
                m = re.match(r'\$([A-Za-z_][A-Za-z0-9_]*|[0-9@#?*!$-])', text[i:])
                f.wq = True; i += len(m.group(0)) if m else 1; continue
            if k == 'param':
                if c == '}': st.pop(); i += 1; continue
                if c == '\n': ln += 1
                i += 1; continue
            if k == 'test':
                if c in ' \t\n':
                    if f.wb == ']]' and not f.wq: f.wb = ''; st.pop(); top().cmd = False
                    else: flush(f)
                    if c == '\n': ln += 1
                    i += 1; continue
                if c in ';&|' and f.wb == ']]': f.wb = ''; st.pop(); top().cmd = False; continue
                f.wb += c; f.wl = f.wl or ln; i += 1; continue
            # a word's characters
            if c not in ' \t\n;&|()<>#':
                f.wb += c; f.wl = f.wl or ln; i += 1; continue
            if c == '#' and (f.wb or f.wq):
                f.wb += c; i += 1; continue
            if c == '#':
                while i < n and text[i] != '\n': i += 1
                continue
            # a word ends here
            if c == '(' and f.wb and f.cmd and re.fullmatch(r'[a-z_][a-z_0-9]*', f.wb) and re.match(r'\(\s*\)', text[i:]):
                f.fname = f.wb; f.wb = ''; i += re.match(r'\(\s*\)', text[i:]).end(); continue
            if c == '(' and f.wb.endswith('='):
                f.wq = True; push('array'); i += 1; continue
            if c == '(' and k == 'array': raise Bad('( inside an array')
            if k == 'array' and c == ')': flush(f); st.pop(); i += 1; continue
            if k == 'array':
                flush(f)
                if c == '\n': ln += 1
                i += 1; continue
            flush(f); f = top(); k = f.kind
            if c in ' \t': i += 1; continue
            if c == '\n':
                ln += 1; i += 1
                if pend: heredocs()
                if k in CMDK and not (k == 'case' and f.mode == 'head'): sep(f)
                continue
            if c == ';':
                if k == 'case' and text.startswith(';;&', i): f.mode = 'pat'; i += 3; continue
                if k == 'case' and (text.startswith(';;', i) or text.startswith(';&', i)): f.mode = 'pat'; i += 2; continue
                sep(f); i += 1; continue
            if c == '&':
                if nx == '&': sep(f); i += 2; continue
                if nx == '>': f.redir = True; i += 3 if text.startswith('&>>', i) else 2; continue
                f.pipe['piped'] = True; sep(f); i += 1; continue   # in the background: a subshell
            if c == '|':
                if nx == '|': sep(f); i += 2; continue
                f.pipe['piped'] = True; f.cmd = True; i += 2 if nx == '&' else 1; continue
            if c in '<>':
                if c == '<' and nx == '(' or c == '>' and nx == '(': f.wq = True; push('sub'); i += 2; continue
                if text.startswith('<<<', i): f.redir = True; i += 3; continue
                if text.startswith('<<', i):
                    m = re.match(r'<<(-?)[ \t]*(\\?)(["\']?)([A-Za-z_][A-Za-z0-9_]*)\3', text[i:])
                    if not m: raise Bad('a here-document word the scanner can\'t read')
                    pend.append((m.group(4), m.group(1) == '-', bool(m.group(2) or m.group(3))))
                    i += m.end(); continue
                m = re.match(r'[<>]{1,2}[&|]?', text[i:])
                f.redir = True; i += m.end(); continue
            if c == '(':
                if f.cmd and text.startswith('((', i): push('arith').depth = 0; i += 2; continue
                if f.cmd: push('paren'); i += 1; continue
                raise Bad('a ( the scanner can\'t place')
            if c == ')':
                if k in ('paren', 'sub'): pop(k); i += 1; continue
                raise Bad(') closes nothing (in %s)' % k)
            raise Bad('unexpected %r' % c)
        flush(top())
        if pend: raise Bad('a here-document never ends')
        if len(st) > 1: raise Bad('%s still open at the end' % top().kind)
    except (Bad, ValueError) as e:
        bad.append('%s:%d: %s' % (os.path.basename(path), ln, e))
    return lines
src = {}
for p in sys.argv[1:]: src[p] = lex(p, open(p).read())
for b in bad: print('unreadable:', b)
calls = {n: ws - {n} for n, ws in funcs.items()}
start = {e[1] for e in events if e[0] == 'word' and e[4] == 'start' and e[1] in funcs}
seen, todo = set(), list(start)
while todo:
    x = todo.pop()
    if x not in seen: seen.add(x); todo += [w for w in calls.get(x, ()) if w in funcs]
for o in os.environ.get('OFFPATH', '').split():
    if o in seen: print('offpath', o)
Fs, grew = {'fail'}, True
while grew:
    grew = False
    for x, cs in calls.items():
        if x not in Fs and x != 'tm' and cs & Fs: Fs.add(x); grew = True
path_owners = seen | {'start'}
out = []
for kind, w, p, line, own, sub, pipes in events:
    if own not in path_owners: continue
    text = src[p][line - 1].strip()[:120]
    if kind == 'word' and w in Fs and (sub or any(x['piped'] for x in pipes)):
        out.append('subshell %s: %s' % (w, text))
    if kind == 'cmd' and w == 'exit' and own not in ('fail', 'busy_typing') and not re.search(r'(^|[^\w])exit[ \t]+0([^\w]|$)', text):
        out.append('exit %s: %s' % (own, text))
seen_out = set()
for o in out:
    if o not in seen_out: seen_out.add(o); print(o)
PY
}
command -v python3 >/dev/null 2>&1 || { echo "needs python3 to follow start's calls"; exit 2; }
mkdir -p "$t/plant"
cat > "$t/plant/host-3-plant.sh" <<'PLANT'
helper() { save_top; }
reads() { fail "x"; }
case $cmd in
start)
  helper
  x=$(reads)
  reads | tr a b
  y=$(tm list-sessions)
  [ -z "$(reads "a b")" ] || true
  z=$(true; fail "nested")
  printf x | { fail "piped"; }
  ( true; fail "pa" )
  { fail "pb"; } 2>&1 | cat
  w=`fail pc`
  printf x | { true; fail "pd"; }
  v=$(
    fail "pe"
  )
  u="$(exit 3)"
  fail "plain"
  ;;
idle)
  rc_switch ;;
esac
PLANT
printf 'save_top() { exit 5; }\nrc_switch() { exit 9; }\nfail() { exit 5; }\ntm() { fail no; }\n' > "$t/plant/host-1-plant.sh"
got=$(reach "$t/plant/host-1-plant.sh" "$t/plant/host-3-plant.sh")
grep -qx 'offpath save_top' <<<"$got" && ok "a planted call from start to save_top, through a helper, is named" || bad "planted offpath: $got"
grep -q 'offpath rc_switch' <<<"$got" && bad "rc_switch, called only from idle, is named: $got" || ok "a listed function called only from another command is not"
[ "$(grep -c '^subshell reads' <<<"$got")" = 3 ] && ok "a fail-reaching call in \$( ), in a quoted \$( ) and in a pipe are named" || bad "planted subshells: $got"
grep -q '^subshell fail: .*"nested"' <<<"$got" && grep -q '^subshell fail: .*"piped"' <<<"$got" && ok "fail after another command in \$( ), and fail in a block a pipe feeds, are named" || bad "planted nested: $got"
grep -q '"plain"' <<<"$got" && bad "a plain fail on start's path is named: $got" || ok "a plain fail on start's path is not"
for p in 'pa:a ( ) group' 'pb:a block on the left of a pipe' 'pc:backticks' 'pd:a block on the right of a pipe, fail after another command' 'pe:a $( ) across lines'; do
  grep -q "^subshell fail: .*${p%%:*}" <<<"$got" && ok "fail in ${p#*:} is named" || bad "not named: fail in ${p#*:}: $got"
done
grep -q '^exit start: u="$(exit 3)"' <<<"$got" && ok "an exit inside a quoted \$( ) on start's path is named" || bad "not named: an exit in a quoted \$( ): $got"
printf 'case $cmd in\nstart)\n  helper() {\n  ;;\nesac\n' > "$t/plant/host-3-open.sh"
grep -q '^unreadable' <<<"$(reach "$t/plant/host-1-plant.sh" "$t/plant/host-3-open.sh")" && ok "a brace left open is unreadable, and that fails" || bad "an open brace was read without complaint"
printf 'case $cmd in\nstart)\n  x=$(true\n  ;;\nesac\n' > "$t/plant/host-3-opensub.sh"
grep -q '^unreadable' <<<"$(reach "$t/plant/host-1-plant.sh" "$t/plant/host-3-opensub.sh")" && ok "a \$( ) left open is unreadable, and that fails" || bad "an open \$( ) was read without complaint"
grep -q '^subshell tm' <<<"$got" && bad "tm in \$( ) is named: $got" || ok "a tmux read in \$( ) is not"
got=$(reach "$ROOT"/lib/host-*.sh)
[ -z "$got" ] && ok "start reaches no off-path function, and calls nothing that can reach fail inside \$( ) or a pipe" || bad "$(tr '\n' ';' <<<"$got")"

echo "== the caller's ssh failure, capabilities and SKILL.md"
sed -n '/^remote() {/,/^}/p' "$ROOT/lib/caller-1-helpers.sh" | grep -q 'SLEFT=unknown' && ok "remote() sets start-left to unknown while the host runs" || bad "remote() never sets SLEFT=unknown"
# the trap comes first: before it, only comments and set -euo pipefail, so nothing that can fail (the config's paths read HOME) runs ahead of it
pre=$(awk '/^\[ "\$\{1:-\}" != start \] \|\| trap start_left_exit EXIT$/ { found = 1; exit } !/^#/ && !/^$/ && $0 != "set -euo pipefail" && !/^SLEFT=none$/ && !/^start_left_exit\(\) / { print } END { if (!found) print "no trap line" }' "$ROOT/bin/remote-session")
[ -z "$pre" ] && ok "the entry sets start's exit trap before anything that can fail" || bad "the trap comes late, or is missing: $(head -3 <<<"$pre" | tr '\n' ' ')"
out=$("$ROOT/bin/remote-session" capabilities 2>&1)
grep -qx start-left <<<"$out" && ok "capabilities lists start-left" || bad "capabilities: $(tr '\n' ' ' <<<"$out")"
sk=$(awk '/^## For a launcher/ {on = 1; next} /^## / {on = 0} on' "$ROOT/skills/remote-session/SKILL.md")
grep -q 'remote-session: start-left: none' <<<"$sk" && grep -q 'running' <<<"$sk" && grep -q 'unknown' <<<"$sk" && grep -q 'With a prompt, exit 0 means it went in' <<<"$sk" \
  && ok "SKILL.md's launcher section states the start-left line, its three values and that exit 0 means the prompt went in" || bad "SKILL.md's launcher section lacks the contract"

rs_summary
