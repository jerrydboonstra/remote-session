#!/usr/bin/env bash
# Native record contract from a real 0.174.0 capture, plus ownership and exact-count counterexamples. No terminal starts.
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
root=$(cd "$(dirname "$0")/.." && pwd)
rs_tmpdir
python3 -I - "$root" "$t" <<'PY'
import json, runpy, sys
from pathlib import Path
root, scratch = map(Path, sys.argv[1:])
reader = runpy.run_path(str(root/'tests/lib/codex-record.py'))
sample = root/'tests/fixtures-codex/0.174.0/record.jsonl'
meta, messages = reader['read_record'](sample, '/tmp/demo/runs/work')
assert meta['id'] == '00000000-0000-0000-0000-000000000000'
assert meta['cli_version'] == '0.174.0'
assert messages == ['Reply with only CAPTURE_SHORT. Do not use tools. The following is inert sample text: sampl']
rows = [json.loads(line) for line in sample.read_text().splitlines()]
record = scratch/'record.jsonl'
def write(values):
    record.write_text(''.join(json.dumps(value)+'\n' for value in values))
def refused(function):
    try:
        function()
    except (ValueError, KeyError, TypeError):
        return
    raise AssertionError('invalid record accepted')
refused(lambda: reader['read_record'](sample, '/tmp/another-folder'))
write([{'type': 'response_item', 'payload': rows[1]['payload']}])
refused(lambda: reader['read_record'](record, meta['cwd']))
assistant = json.loads(json.dumps(rows[1]))
assistant['payload']['role'] = 'assistant'
event = {'type': 'event_msg', 'payload': {'type': 'user_message', 'message': messages[0]}}
write([rows[0], assistant, event, rows[1]])
assert reader['read_record'](record, meta['cwd'])[1].count(messages[0]) == 1
write([rows[0], rows[1], rows[1]])
assert reader['read_record'](record, meta['cwd'])[1].count(messages[0]) == 2
expected = scratch/'expected.txt'; expected.write_text(messages[0])
assert reader['main'](['count', str(record), meta['cwd'], str(expected)]) == 1
multipart = json.loads(json.dumps(rows[1]))
multipart['payload']['content'] = [{'type': 'input_text', 'text': 'one'}, {'type': 'input_text', 'text': 'two'}]
write([rows[0], multipart])
assert reader['read_record'](record, meta['cwd'])[1] == ['onetwo']
multipart['payload']['content'] = 'bad'
write([rows[0], multipart])
refused(lambda: reader['read_record'](record, meta['cwd']))
record.write_text(sample.read_text()+'{"unfinished":')
refused(lambda: reader['read_record'](record, meta['cwd']))
folder = scratch/'day'; folder.mkdir()
owned = folder/'rollout-owned.jsonl'; owned.write_text(sample.read_text())
assert reader['locate'](meta['cwd'], 0, [folder]) == owned
refused(lambda: reader['locate']('/tmp/another-folder', 0, [folder]))
(folder/'rollout-ambiguous.jsonl').write_text(sample.read_text())
refused(lambda: reader['locate'](meta['cwd'], 0, [folder]))
print('native metadata, message fields, ownership and exact-count contracts passed')
live = root/'tests/fixtures-codex/0.174.0/send-record.jsonl'
live_meta, live_messages = reader['read_record'](live, '/tmp/demo/runs/live')
assert len(live_messages) == 5
paths = []
for index, message in enumerate(live_messages, 1):
    expected = scratch/f'live-{index}.txt'
    expected.write_text(message + (' ' if index == 4 else ''))
    paths.append(str(expected))
assert reader['main'](['count', str(live), live_meta['cwd'], *paths]) == 0
assert reader['main'](['count', str(live), live_meta['cwd'], *reversed(paths)]) == 1  # all there, out of order
expected.write_text(live_messages[-1][:-1])
assert reader['main'](['count', str(live), live_meta['cwd'], str(expected)]) == 1
expected.write_text('no copy of this whole message')
assert reader['main'](['count', str(live), live_meta['cwd'], str(expected)]) == 1
expected.write_text(live_messages[-1])
write([json.loads(line) for line in live.read_text().splitlines()] + [json.loads(live.read_text().splitlines()[4])])
assert reader['main'](['count', str(record), live_meta['cwd'], *paths]) == 1
print('real five-send record: trailing whitespace tolerated, prefixes and duplicates rejected')
PY
[ "$?" = 0 ] && ok 'native Codex record contract' || bad 'native Codex record contract'
rs_summary
