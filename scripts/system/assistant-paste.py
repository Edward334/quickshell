#!/usr/bin/env python3
import base64
import hashlib
import json
import os
import re
import stat
import subprocess
from pathlib import Path
from tempfile import NamedTemporaryFile
from urllib.parse import unquote_to_bytes, urlsplit

MAX_FILES = 4
MAX_BYTES = 32 * 1024 * 1024
INLINE_BYTES = 5 * 1024 * 1024
INLINE_TYPES = {"image/png", "image/jpeg", "image/gif", "image/webp"}
FILE_TYPES = ("text/uri-list", "x-special/gnome-copied-files")


def clipboard(*args, limit):
    with subprocess.Popen(["timeout", "5s", "wl-paste", *args],
                          stdout=subprocess.PIPE, stderr=subprocess.DEVNULL) as process:
        content = process.stdout.read(limit + 1)
        if len(content) > limit:
            process.terminate()
            raise ValueError("too-large")
        return content if process.wait() == 0 else b""


def local_file(uri):
    url = urlsplit(uri)
    if url.scheme != "file" or url.netloc not in ("", "localhost") or not url.path.startswith("/"):
        raise ValueError("local-files-only")
    path = Path(os.fsdecode(unquote_to_bytes(url.path)))
    # Avoid blocking on a named pipe if the clipboard contains resources other than files.
    fd = os.open(path, os.O_RDONLY | os.O_NONBLOCK)
    with os.fdopen(fd, "rb") as stream:
        info = os.fstat(stream.fileno())
        if not stat.S_ISREG(info.st_mode):
            raise ValueError("local-files-only")
        if info.st_size > MAX_BYTES:
            raise ValueError("too-large")
        data = stream.read(MAX_BYTES + 1)
    return path.name, data


def attachment(workspace, name, data):
    if len(data) > MAX_BYTES:
        raise ValueError("too-large")
    media_type = subprocess.run(["file", "-b", "--mime-type", "-"], input=data,
                                capture_output=True, check=True, timeout=5).stdout.decode().strip()
    if not media_type.startswith(("image/", "audio/", "video/")) and media_type != "application/ogg":
        raise ValueError("unsupported-file")
    if media_type == "application/ogg":
        media_type = "audio/ogg"
    if not name:
        ext = {"jpeg": "jpg", "mpeg": "mp3", "x-wav": "wav", "svg+xml": "svg"}
        subtype = media_type.split("/", 1)[1]
        name = "clipboard." + ext.get(subtype, subtype)
    name = "".join(char for char in name if char.isprintable()).strip()[:128] or "media"
    filename = re.sub(r"[^A-Za-z0-9._-]", "_", name).lstrip(".") or "media"
    digest = hashlib.sha256(data).hexdigest()
    relative = Path("attachments") / digest / filename
    target = workspace / relative
    target.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    # Publish a complete snapshot for Pi to read.
    if not target.is_file():
        with NamedTemporaryFile(dir=target.parent, delete=False) as snapshot:
            temporary = Path(snapshot.name)
            try:
                snapshot.write(data)
                snapshot.close()
                temporary.replace(target)
            finally:
                temporary.unlink(missing_ok=True)
    result = {"name": name, "path": relative.as_posix(), "mimeType": media_type,
              "size": len(data)}
    if media_type in INLINE_TYPES:
        result["preview"] = target.as_uri()
        if len(data) <= INLINE_BYTES:
            result["image"] = {"type": "image", "mimeType": media_type,
                               "data": base64.b64encode(data).decode("ascii")}
    return result


def paste(workspace):
    if not os.environ.get("WAYLAND_DISPLAY"):
        return {"items": []}
    types = clipboard("--list-types", limit=65536).decode().splitlines()
    file_type = next((kind for kind in FILE_TYPES if kind in types), "")
    raw_type = next((kind for kind in (*sorted(INLINE_TYPES), *types)
                     if kind in types and kind.startswith(("image/", "audio/", "video/"))), "")
    items = []
    issue = ""
    if file_type:
        uris = clipboard("--no-newline", "--type", file_type, limit=65536).decode().splitlines()
        uris = [uri.strip() for uri in uris if uri.strip() and not uri.startswith("#")]
        if file_type == FILE_TYPES[1] and uris and uris[0] in ("copy", "cut"):
            uris.pop(0)
        if len(uris) > MAX_FILES:
            issue = "too-many"
        for uri in uris[:MAX_FILES]:
            try:
                items.append(attachment(workspace, *local_file(uri)))
            except ValueError as error:
                issue = issue or str(error)
            except OSError:
                issue = issue or "unreadable"
    elif raw_type:
        data = clipboard("--no-newline", "--type", raw_type, limit=MAX_BYTES)
        if data:
            items.append(attachment(workspace, "", data))
        else:
            issue = "unreadable"
    return {"items": items, "error": issue}


if __name__ == "__main__":
    os.umask(0o077)
    workspace = (Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local/share")
                 / "clavis/assistant-workspace").resolve()
    try:
        result = paste(workspace)
    except FileNotFoundError:
        result = {"items": [], "error": "missing-dependency"}
    except (UnicodeError, OSError, subprocess.SubprocessError):
        result = {"items": [], "error": "unreadable"}
    except ValueError as error:
        result = {"items": [], "error": str(error) if str(error) == "too-large" else "unsupported-file"}
    print(json.dumps(result))
