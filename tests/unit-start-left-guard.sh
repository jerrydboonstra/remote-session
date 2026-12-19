#!/usr/bin/env bash
# unit-start-left-guard.sh: every way out of `start` after a failure ends with the start-left line, by one path. The host's fail()
# and busy_typing() call start_left before they exit; the start branch of lib/host-3-commands.sh (its nested functions included)
# holds no exit of its own and calls namecheck only in a subshell; any other host function that exits non-zero by itself is on a
# known list of functions start never reaches, so a new exit on start's path is red here until it goes through fail. Every command
# on start's path is judged against a short allowlist (see reach), and any other form fails here by file and line: the guard
# refuses what it can't read rather than parse it, and fail's stop-then-line is the guarantee behind it. The caller
# prints start's last line from its EXIT trap, and remote() strips the host's own line. `capabilities` lists start-left, and SKILL.md's launcher section
# states the contract. Reads files only (no tmux, ssh or claude). Usage: tests/unit-start-left-guard.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
ROOT=$(cd "$(dirname "$0")/.." && pwd)
rs_tmpdir
# the functions that exit non-zero by themselves and start never reaches: clear --save's two refusals (save_top, save_whole),
# clean's keep, rc's rc_switch, send's send_into, reply's rs_reply_cmd and the Codex idle command's codex_idle
OFFPATH='save_top save_whole keep rc_switch send_into codex_idle codex_send rs_reply_cmd'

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

echo "== what start reaches: only the allowed forms, no off-path function, and no fail inside a \$( ) or a pipe"
# reach <host files...>: python lexes the host files (quotes, $( ), backticks, ( ) groups, { } blocks, if/while/for/case, [[ ]],
# ${ }, $(( )), here-documents and pipes, each across lines), follows calls from start's branch of the command case (a function's
# name as a word in code) and judges every command on that path, in command position, against an allowlist. Allowed: a plain
# unquoted command name (a builtin, a program, or a host function called in start's own shell), fail, busy_typing, return, exit 0,
# and the routed forms, listed by exact pattern: a tm read (tm list-sessions, ls, has-session, display, display-message,
# capture-pane or list-panes), or tm load-buffer, which the paste pipes into (its || fail runs in start's shell), in a
# $( ) or a pipe. Each command is judged by its own words: a tm by its own subcommand, an exit by its own first argument (a
# bare exit is refused: it keeps the last status), never by the rest of its line or a comment. Argument words are never calls
# (printf '%s' fail | cat passes), and after command -v or -V the next word is a name to look up. A $( ) in an unquoted
# here-document is judged the same way: each command's first word, and an exit by its own first argument. Everything else prints a line naming file and line, and fails:
#   "refused <fn>: <file>:<line>: <why>: <text>" for a quoted or variable command name ("fail", $tmo, "$@"), eval, exec,
#     coproc, source, ., builtin, a $( ) or backticks inside $(( )) or (( )), a $( ) or backticks in a case pattern, or a call
#     to a function that exits by itself other than fail and busy_typing, or any other tm call in a $( ) or a pipe;
#   "subshell <fn>: <file>:<line>: <text>" for a call to a function that can reach fail (or exits by itself), made in a $( ),
#     backticks, a ( ) group, any part of a pipeline (a pipe continued onto the next line included), or in the background;
#   "exit <fn>: <file>:<line>: <text>" for an exit other than exit 0 outside fail and busy_typing (a quoted $( ) included);
#   "offpath <fn>" for a listed function start reaches, and "unreadable: <file>:<line>: <why>" for syntax it can't follow.
# It refuses what it can't read rather than parse it: the allowlist is a tripwire for a maintainer's ordinary mistakes, and
# fail's stop-then-line is the guarantee. Deliberately hidden forms are out of its scope and pass it: a $( ) or <( ) in an
# assignment prefix or a redirection before eval (X=$(...) eval ...), a function whose body isn't { } (f() if ...; fi, f() ( ... )),
# a tmux separator in quotes or a variable (tm ls ";" kill-server), compound commands inside a here-document's $( ), a trap's
# string (trap '...' DEBUG), and aliases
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
        s.redir, s.mode, s.close, s.words, s.cont, s.prefix, s.cur = False, None, None, set(), False, False, None
        if parent is None or kind == 'func':
            s.outer, s.subshell = [], False
            s.func = func if kind == 'func' else None
            s.arm = False
        else:
            s.outer = parent.outer + [parent.pipe]
            s.subshell = parent.subshell or kind in ('paren', 'sub', 'bt')
            s.func, s.arm = parent.func, parent.arm
events, funcs, bad, forms = [], {}, [], []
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
            events.append(('word', m, path, line, owner(f), f.subshell, f.outer + [f.pipe], None))
        # what a function calls: its commands only, never argument words (printf '%s' save_top calls nothing)
        if cmd and f.func and WORD.fullmatch(w): funcs.setdefault(f.func, set()).add(w)
        # a command's own words follow it in f.cur (word, quoted), so each is judged by its own arguments, not its line
        if cmd: f.cur = []; events.append(('cmd', w, path, line, owner(f), f.subshell, f.outer + [f.pipe], f.cur))
    def sep(f):
        f.pipe, f.cmd, f.cont, f.prefix, f.cur = newpipe(), True, False, False, None
    def refuse(why, f, line=None): forms.append((why, path, line or ln, owner(f)))
    def push(kind, **k):
        top().cont = False   # a group or block opened on a continued line takes the continuation
        f = F(kind, top(), **k); st.append(f); return f
    def pop(*kinds):
        f = top()
        if f.kind not in kinds or len(st) == 1: raise Bad('%s closes nothing (in %s)' % ('/'.join(kinds), f.kind))
        st.pop(); top().cmd = False; top().cont = False
        return f
    def flush(f):
        w, q, line = f.wb, f.wq, f.wl or ln
        f.wb, f.wq, f.wl = '', False, 0
        if not w and not q: return
        f.cont = False
        if f.redir: f.redir = False; rec(f, w, line, False); return
        if f.kind == 'case' and f.mode == 'head':
            if w == 'in' and not q: f.mode = 'pat'
            return
        if f.kind not in CMDK: rec(f, w, line, False); return
        if f.cmd and q and f.kind in CMDK and not re.match(r'[A-Za-z_][A-Za-z0-9_]*\+?=', w):
            refuse('a quoted or variable command name', f, line); rec(f, w, line, False); f.cmd = False; return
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
            # command and time run the next word as the command (a builtin included), after any options
            # (command -v and -V look the next word up: it is a name, not a command)
            if f.prefix and w.startswith('-'):
                if f.cur is not None: f.cur.append((w, q))
                if re.fullmatch(r'-[pvV]+', w) and re.search(r'[vV]', w): f.prefix = False; f.cmd = False   # -v, -pv, -pV
                rec(f, w, line, False); return
            rec(f, w, line, True); f.prefix = w in ('command', 'time'); f.cmd = f.prefix; return
        if f.cur is not None: f.cur.append((w, q))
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
                    body_sub = m.group(1) or m.group(2) or ''
                    # each command in it is judged as on a command line: its first word (after any assignments) must be a
                    # plain name, not one the guard doesn't follow, and an exit must be exit 0
                    for seg in re.split(r'\|\||&&|[;&|]', body_sub):
                        toks = seg.split()
                        while toks and re.match(r'[A-Za-z_][A-Za-z0-9_]*=', toks[0]): toks.pop(0)
                        if not toks: continue
                        c0 = toks[0]
                        if WORD.fullmatch(c0):   # the command a here-document's $( ) runs: a call, as on a command line
                            events.append(('hword', c0, path, bl, owner(f), True, [], None))
                            if f.func: funcs.setdefault(f.func, set()).add(c0)
                        if not re.fullmatch(r'[A-Za-z_][A-Za-z0-9_.-]*', c0):
                            forms.append(("a quoted or variable command name in a here-document's $( )", path, bl, owner(f)))
                        elif c0 in ('eval', 'exec', 'coproc', 'source', 'builtin', 'command', 'time'):
                            forms.append(("%s in a here-document's $( ), which the guard does not follow" % c0, path, bl, owner(f)))
                        elif c0 == 'exit' and toks[1:2] != ['0']:
                            forms.append(('EXIT', path, bl, owner(f)))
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
                if '$(' in pat or '`' in pat: refuse('a command substitution in a case pattern', f)
                f.mode, f.pipe, f.cmd = 'body', newpipe(), True
                if getattr(f, 'top3', False): f.arm = pat.strip() == 'start'
                i = j + 1; continue
            if k == 'arith':
                if (c == '$' and nx == '(' and not text.startswith('$((', i)) or c == '`':
                    refuse('a command substitution inside $(( )) or (( ))', f)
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
            if c in '<>' and not f.wq and re.fullmatch(r'[0-9]+|\{[A-Za-z_][A-Za-z0-9_]*\}', f.wb): f.wb = ''   # 2>file, {fd}>file: the redirect's
            flush(f); f = top(); k = f.kind
            if c in ' \t': i += 1; continue
            if c == '\n':
                ln += 1; i += 1
                if pend: heredocs()
                # a line ending in |, || or && goes on: the next line is the same pipeline or list
                if k in CMDK and not (k == 'case' and f.mode == 'head') and not f.cont: sep(f)
                continue
            if c == ';':
                if k == 'case' and text.startswith(';;&', i): f.mode = 'pat'; i += 3; continue
                if k == 'case' and (text.startswith(';;', i) or text.startswith(';&', i)): f.mode = 'pat'; i += 2; continue
                sep(f); i += 1; continue
            if c == '&':
                if nx == '&': sep(f); f.cont = True; i += 2; continue
                if nx == '>': f.redir = True; i += 3 if text.startswith('&>>', i) else 2; continue
                f.pipe['piped'] = True; sep(f); i += 1; continue   # in the background: a subshell
            if c == '|':
                if nx == '|': sep(f); f.cont = True; i += 2; continue
                f.pipe['piped'] = True; f.cmd = True; f.cont = True; i += 2 if nx == '&' else 1; continue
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
start = {e[1] for e in events if e[0] in ('cmd', 'hword') and e[4] == 'start' and e[1] in funcs}
seen, todo = set(), list(start)
while todo:
    x = todo.pop()
    if x not in seen: seen.add(x); todo += [w for w in calls.get(x, ()) if w in funcs]
for o in os.environ.get('OFFPATH', '').split():
    if o in seen: print('offpath', o)
# EX: the functions that exit by themselves (an exit whose own first argument isn't 0). Fs: those, fail, and every function that
# can reach one. tm is left out: its only fail is its guard against ending a server or an unnamed session, so a function that
# runs tm kill-server or kill-session counts as reaching fail. Each tm and exit is judged by its own first argument
def src_line(p, line): return src[p][line - 1].strip()
def arg1(args): return args[0][0] if args and not args[0][1] else None
def exit_ok(args): return arg1(args) == '0'
# the routed forms: the tm reads start may make in a $( ) or a pipe, by exact subcommand. Any other tm call there is refused
ROUTED = {'list-sessions', 'ls', 'has-session', 'display', 'display-message', 'capture-pane', 'list-panes', 'load-buffer'}
TMKILL = {'kill-server', 'kill-session'}
# a tm call is plain when its first word is an unquoted subcommand (no option, no quote) that is not a kill, and no argument
# is or ends in ; (tmux's own command separator, \; on a shell line). Any other tm call counts as reaching fail
def tm_plain(args): return arg1(args) is not None and not arg1(args).startswith('-') and arg1(args) not in TMKILL and not any(a.endswith(';') for a, q in args)
def creation(args, own):
    return (own == 'codex_create' and arg1(args) == ('new-' 'session')
            # This lexer discards quoted contents; the target is one quoted argument.
            and [a for a, q in args][-5:] == ['set-option', '-t', '', '@rs_cli', 'codex']
            and args[-3][1]
            and sum(a.endswith(';') for a, q in args) == 1)
EX = {e[4] for e in events if e[0] == 'cmd' and e[1] == 'exit' and e[4] in funcs and not exit_ok(e[7])}
Fs = {'fail', 'busy_typing'} | EX
Fs |= {e[4] for e in events if e[0] == 'cmd' and e[1] == 'tm' and e[4] in funcs and e[4] != 'tm' and not tm_plain(e[7])}
grew = True
while grew:
    grew = False
    for x, cs in calls.items():
        if x not in Fs and x != 'tm' and cs & Fs: Fs.add(x); grew = True
REFUSED = {'eval', 'exec', 'coproc', 'source', '.', 'builtin'}
path_owners = seen | {'start'}
out = []
def at(p, line): return '%s:%d' % (os.path.basename(p), line)
for why, p, line, own in forms:
    if own not in path_owners: continue
    if why == 'EXIT': out.append('exit %s: %s: %s' % (own, at(p, line), src_line(p, line)[:120])); continue
    out.append('refused %s: %s: %s: %s' % (own, at(p, line), why, src_line(p, line)[:120]))
for kind, w, p, line, own, sub, pipes, args in events:
    if own not in path_owners: continue
    text = src_line(p, line)[:120]
    called = kind == 'hword' or kind == 'cmd'   # a command, or a command in a here-document's $( ); never argument text
    if called and (w in Fs or w == 'tm' and not creation(args, own) and (kind == 'hword' or not tm_plain(args) or arg1(args) not in ROUTED)) and (sub or any(x['piped'] for x in pipes)):
        out.append('subshell %s: %s: %s' % (w, at(p, line), text))
    if kind == 'cmd' and w in REFUSED:
        out.append('refused %s: %s: %s, which the guard does not follow: %s' % (own, at(p, line), w, text))
    if called and w in EX - {'fail', 'busy_typing'} and own != w:
        out.append('refused %s: %s: a call to %s, which exits by itself: %s' % (own, at(p, line), w, text))
    if kind == 'cmd' and w == 'exit' and own not in ('fail', 'busy_typing') and not exit_ok(args):
        out.append('exit %s: %s: %s' % (own, at(p, line), text))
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
grep -q '^exit start: host-3-plant.sh:19: u="$(exit 3)"' <<<"$got" && ok "an exit inside a quoted \$( ) on start's path is named, by file and line" || bad "not named: an exit in a quoted \$( ): $got"

echo "== forms outside the allowlist fail the guard, each named by file and line"
# each line below is one form the guard can't read, or reads as able to end start's path; none may pass quietly.
# The line numbers are the fixture's own: keep them in step with the list after it
cat > "$t/plant/host-3-bypass.sh" <<'BYPASS'
case $cmd in
start)
  n=$(( $(reads) + 1 ))
  (( $(reads) > 0 )) && true
  "fail" "quoted"
  'busy_typing'
  $tmo bash -lc true
  "$@"
  case $x in $(reads)) true ;; esac
  printf x |
    reads
  coproc reads
  eval "fail evaled"
  exec true
  . ./other.sh
  builtin exit 3
  quits
  m=`reads`
  printf '%s' "$(helper2)"
  y=$(tm kill-session -t x)
  y=$(tm list-sessions)
  ok_fn
  fail "plain"
  exit 0
  k=$(( $(fail) ))
  s=$(tm send-keys -t x y)
  true |
    (true)
  "fail" "after-group"
  command exit 3
  time eval "x"
  y=$(tm \
    kill-session -t x)
  command -v true >/dev/null
  y=$(tm ls; tm kill-session -t x)
  y=$(tm send-keys -t x; tm ls)
  x=$(tm kill-server) # tm list-sessions
  2>/dev/null eval "exit 5"
  exit 0 || exit 2
  true; exit 3 # exit 0
  echo "exit 0"; exit 5
  quits0
  cat <<EOF
$(exit 3)
EOF
  printf '%s' fail | cat
  command -v eval >/dev/null
  false; exit
  cat <<EOF
$(eval "exit 5")
$("$runner")
EOF
  printf '%s' quits
  {fd}>/dev/null exit 3
  x=$({fd}>/dev/null tm kill-server)
  y=$(tm ls \; kill-server)
  z=$(tmopt)
  z=$(tmq)
  printf "%s" save_top
  command -pv eval >/dev/null
  command -pV eval >/dev/null
  cat <<EOF
$(printf "%s" fail)
EOF
  argfn
  ;;
esac
BYPASS
printf 'reads() { fail "x"; }\nhelper2() { reads; }\nquits() { exit 4; }\nquits0() { exit 0; exit 4; }\nok_fn() { tm list-sessions; return; }\ntmopt() { tm -L s kill-server; }\ntmq() { tm "kill-server"; }\nargfn() { printf "%%s" save_top; }\n' > "$t/plant/host-2-plant.sh"
bgot=$(reach "$t/plant/host-1-plant.sh" "$t/plant/host-2-plant.sh" "$t/plant/host-3-bypass.sh")
grep -q '^offpath' <<<"$bgot" && bad "an argument word is read as a call: $(grep '^offpath' <<<"$bgot" | tr '\n' ' ')" || ok "no function is reached through an argument word (printf \"%s\" save_top, here and inside argfn)"
while IFS='|' read -r pat what; do
  grep -qE "$pat" <<<"$bgot" && ok "$what fails the guard, named by line" || bad "not named: $what: $(tr '\n' ';' <<<"$bgot")"
done <<'FORMS'
^refused start: host-3-bypass.sh:3: a command substitution inside|$(( $(reads) )): a call in $( ) inside arithmetic
^refused start: host-3-bypass.sh:4: a command substitution inside|(( $(reads) )): a call in $( ) inside an arithmetic command
^refused start: host-3-bypass.sh:5: a quoted or variable command name|"fail": a double-quoted command name
^refused start: host-3-bypass.sh:6: a quoted or variable command name|'busy_typing': a single-quoted command name
^refused start: host-3-bypass.sh:7: a quoted or variable command name|$tmo bash: a variable command name
^refused start: host-3-bypass.sh:8: a quoted or variable command name|"$@": a command name from the arguments
^refused start: host-3-bypass.sh:9: a command substitution in a case pattern|$( ) in a case pattern
^subshell reads: host-3-bypass.sh:11:|a pipe continued onto the next line, into a call that reaches fail
^refused start: host-3-bypass.sh:12: coproc|coproc
^refused start: host-3-bypass.sh:13: eval|eval
^refused start: host-3-bypass.sh:14: exec|exec
^refused start: host-3-bypass.sh:15: \.|. (source)
^refused start: host-3-bypass.sh:16: builtin|builtin
^refused start: host-3-bypass.sh:17: a call to quits, which exits by itself|a call to a function with its own exit
^subshell reads: host-3-bypass.sh:18:|backticks holding a call that reaches fail
^subshell helper2: host-3-bypass.sh:19:|a quoted $( ) holding a helper that reaches fail
^subshell tm: host-3-bypass.sh:20:|$(tm kill-session ...): tm's own fail, in a $( )
^refused start: host-3-bypass.sh:25: a command substitution inside|$(( $(fail) )): fail itself in $( ) inside arithmetic
^subshell tm: host-3-bypass.sh:26:|$(tm send-keys ...): a tm call that is not a listed read, in a $( )
^refused start: host-3-bypass.sh:29: a quoted or variable command name|"fail" after a ( ) group on a continued line
^exit start: host-3-bypass.sh:30:|command exit 3: an exit behind a prefix command
^refused start: host-3-bypass.sh:31: eval|time eval: eval behind a prefix command
^subshell tm: host-3-bypass.sh:32:|$(tm \\ kill-session ...) split over two lines
^subshell tm: host-3-bypass.sh:35:|$(tm ls; tm kill-session ...): a routed read beside a kill on one line
^subshell tm: host-3-bypass.sh:36:|$(tm send-keys ...; tm ls): a write beside a routed read on one line
^subshell tm: host-3-bypass.sh:37:|$(tm kill-server) with a routed read only in a comment
^refused start: host-3-bypass.sh:38: eval|2>/dev/null eval: a leading redirection before eval
^exit start: host-3-bypass.sh:39:|exit 0 || exit 2: a second exit on an exit 0 line
^exit start: host-3-bypass.sh:40:|true; exit 3 # exit 0: exit 0 only in a comment
^exit start: host-3-bypass.sh:41:|echo "exit 0"; exit 5: exit 0 only in argument text
^refused start: host-3-bypass.sh:42: a call to quits0, which exits by itself|quits0 (exit 0 then exit 4): a function with a later exit
^exit start: host-3-bypass.sh:44:|$(exit 3) in an unquoted here-document, as in a quoted $( )
^exit start: host-3-bypass.sh:48:|a bare exit, which keeps the last status
^refused start: host-3-bypass.sh:50: eval in a here-document|$(eval ...) in an unquoted here-document
^refused start: host-3-bypass.sh:51: a quoted or variable command name in a here-document|$("$runner") in an unquoted here-document
^exit start: host-3-bypass.sh:54:|{fd}>/dev/null exit 3: a named fd redirection before exit
^subshell tm: host-3-bypass.sh:55:|$({fd}>/dev/null tm kill-server): a named fd redirection before tm
^subshell tm: host-3-bypass.sh:56:|$(tm ls \\; kill-server): tmux's own separator after a routed read
^subshell tmopt: host-3-bypass.sh:57:|$(tmopt), whose tm -L s kill-server hides the kill behind an option
^subshell tmq: host-3-bypass.sh:58:|$(tmq), whose tm "kill-server" quotes the kill
FORMS
for l in 21 22 23 24 34 46 47 53 59 60 61 63 65; do
  grep -q "host-3-bypass.sh:$l:" <<<"$bgot" && bad "an allowed form on line $l is named: $(grep "bypass.sh:$l:" <<<"$bgot")" || ok "the allowed form on line $l passes: $(sed -n "${l}p" "$t/plant/host-3-bypass.sh" | sed 's/^ *//')"
done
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
