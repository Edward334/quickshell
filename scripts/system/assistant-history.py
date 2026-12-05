#!/usr/bin/env python3
import json
import os
import sys
from datetime import datetime, timezone
from pathlib import Path
from uuid import uuid4


home = Path.home()
state = Path(os.environ.get("XDG_STATE_HOME") or home / ".local/state") / "clavis/assistant"
workspace = (Path(os.environ.get("XDG_DATA_HOME") or home / ".local/share")
             / "clavis/assistant-workspace").resolve()
sessions = state / "sessions"
trash = state / "trash"


def first_line(path):
    with path.open(encoding="utf-8") as source:
        return json.loads(source.readline())


def migrate():
    # Old QS sessions used HOME as their cwd. Leave the originals untouched.
    for path in state.glob("*.jsonl"):
        target = sessions / path.name
        if path.is_symlink() or not path.is_file() or target.exists() or (trash / path.name).exists():
            continue
        try:
            with path.open(encoding="utf-8") as source:
                header = json.loads(source.readline())
                if header.get("type") != "session" or header.get("cwd") not in (str(home), str(workspace)):
                    continue
                header["cwd"] = str(workspace)
                with target.open("x", encoding="utf-8") as out:
                    out.write(json.dumps(header, ensure_ascii=False) + "\n")
                    for line in source:
                        out.write(line)
            stamp = path.stat()
            os.utime(target, ns=(stamp.st_atime_ns, stamp.st_mtime_ns))
        except (ValueError, AttributeError, OSError):
            continue


def summarize(path):
    with path.open(encoding="utf-8") as source:
        header = json.loads(source.readline())
        if header.get("type") != "session" or header.get("cwd") != str(workspace):
            return None
        title = ""
        name = ""
        count = 0
        for line in source:
            try:
                entry = json.loads(line)
                if entry.get("type") == "session_info":
                    name = entry.get("name") or ""
                if entry.get("type") != "message":
                    continue
                message = entry["message"]
                if message.get("role") != "user":
                    continue
                count += 1
                if not title:
                    content = message.get("content", "")
                    if isinstance(content, list):
                        content = " ".join(block.get("text", "") for block in content
                                           if block.get("type") == "text")
                    title = " ".join(content.split())[:180]
            except (ValueError, AttributeError, TypeError, KeyError):
                continue
        if not count:
            return None
        return {"file": str(path), "title": name if name and name != "Clavis Assistant" else title,
                "modified": int(path.stat().st_mtime * 1000), "turns": count}


def resolve_session(value):
    path = sessions / Path(value).name
    if str(path) != value or path.suffix != ".jsonl" or path.is_symlink() or not path.is_file():
        raise ValueError("Session is not in the assistant history")
    header = first_line(path)
    if header.get("type") != "session" or header.get("cwd") != str(workspace):
        raise ValueError("Session belongs to a different workspace")
    return path


def rename_session(path, name):
    name = " ".join(name.splitlines()).strip()
    if not name or len(name) > 120:
        raise ValueError("Invalid session title")
    with path.open("r+b") as stream:
        stream.readline()
        last = None
        ids = set()
        for line in stream:
            if not line.strip():
                continue
            last = json.loads(line)
            ids.add(last["id"])
        entry_id = uuid4().hex[:8]
        while entry_id in ids:
            entry_id = uuid4().hex[:8]
        entry = {
            "type": "session_info", "id": entry_id,
            "parentId": last["id"] if last else None,
            "timestamp": datetime.now(timezone.utc).isoformat(timespec="milliseconds"),
            "name": name,
        }
        stream.seek(-1, os.SEEK_END)
        prefix = b"" if stream.read(1) == b"\n" else b"\n"
        stream.write(prefix + (json.dumps(entry, ensure_ascii=False) + "\n").encode())


def trash_session(path):
    trash.mkdir(parents=True, exist_ok=True)
    target = trash / path.name
    if target.exists() or target.is_symlink():
        raise FileExistsError("A copy with this name is already in the trash")
    path.rename(target)


def main():
    os.umask(0o077)
    workspace.mkdir(parents=True, exist_ok=True)
    sessions.mkdir(parents=True, exist_ok=True)
    migrate()
    if len(sys.argv) == 2 and sys.argv[1] == "--prepare":
        return
    if len(sys.argv) == 3 and sys.argv[1] == "--resolve":
        print(resolve_session(sys.argv[2]))
        return
    if len(sys.argv) == 4 and sys.argv[1] == "--rename":
        rename_session(resolve_session(sys.argv[2]), sys.argv[3])
        return
    if len(sys.argv) == 3 and sys.argv[1] == "--trash":
        trash_session(resolve_session(sys.argv[2]))
        return
    if len(sys.argv) != 1:
        raise ValueError("Invalid assistant history operation")
    rows = []
    files = sorted((p for p in sessions.glob("*.jsonl") if not p.is_symlink() and p.is_file()),
                   key=lambda p: p.stat().st_mtime, reverse=True)
    for path in files[:250]:
        try:
            record = summarize(path)
            if record:
                rows.append(record)
        except (ValueError, AttributeError, OSError):
            continue
    print(json.dumps(rows, ensure_ascii=False))


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, AttributeError):
        raise SystemExit("Assistant history operation failed") from None
