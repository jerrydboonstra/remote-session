"""Read only the native record fields used by the Codex send live check."""
import json
from pathlib import Path
import sys


def metadata(line):
    value = json.loads(line)
    if not isinstance(value, dict) or value.get("type") != "session_meta":
        raise ValueError("record does not start with session metadata")
    payload = value["payload"]
    if not isinstance(payload, dict) or not all(isinstance(payload.get(key), str) and payload[key] for key in ("id", "cwd", "cli_version")):
        raise ValueError("record metadata is missing id, cwd or cli_version")
    return payload


def locate(cwd, since, folders):
    found = []
    for folder in set(map(Path, folders)):
        for path in folder.glob("rollout-*.jsonl"):
            if path.stat().st_mtime < since:
                continue
            with path.open() as stream:
                meta = metadata(stream.readline())
            if Path(meta["cwd"]).resolve() == Path(cwd).resolve():
                found.append(path)
    if len(found) != 1:
        raise ValueError(f"expected one record for this live folder, found {len(found)}")
    return found[0]


def read_record(path, cwd):
    with Path(path).open() as stream:
        meta = metadata(stream.readline())
        if Path(meta["cwd"]).resolve() != Path(cwd).resolve():
            raise ValueError("record belongs to a different folder")
        messages = []
        for line in stream:
            item = json.loads(line)
            if not isinstance(item, dict):
                raise ValueError("record entry is not an object")
            payload = item.get("payload", {})
            if not isinstance(payload, dict):
                raise ValueError("record payload is not an object")
            if item.get("type") != "response_item" or payload.get("type") != "message" or payload.get("role") != "user":
                continue
            content = payload["content"]
            if not isinstance(content, list):
                raise ValueError("user content is not a list")
            if not all(isinstance(part, dict) for part in content):
                raise ValueError("user content part is not an object")
            pieces = [part["text"] for part in content if part.get("type") == "input_text"]
            if not all(isinstance(piece, str) for piece in pieces):
                raise ValueError("input_text is not text")
            messages.append("".join(pieces))
    return meta, messages


def main(args):
    if args[0] == "locate":
        print(locate(args[1], float(args[2]), args[3:]))
        return 0
    if args[0] != "count":
        raise ValueError("expected locate or count")
    meta, messages = read_record(args[1], args[2])
    normalized = [message.rstrip() for message in messages]
    counts = [normalized.count(Path(path).read_text().rstrip()) for path in args[3:]]
    print(f"record: session={meta['id']} version={meta['cli_version']}")
    for index, count in enumerate(counts, 1):
        print(f"message {index}: {count} user record(s)")
    if not counts or not all(count == 1 for count in counts):
        return 1
    order = [normalized.index(Path(path).read_text().rstrip()) for path in args[3:]]
    if order != sorted(order):
        print("messages are out of order")
        return 1
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv[1:]))
    except (OSError, ValueError, KeyError, TypeError) as error:
        print(f"record check failed: {error}", file=sys.stderr)
        sys.exit(1)
