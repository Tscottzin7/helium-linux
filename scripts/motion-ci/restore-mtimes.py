#!/usr/bin/env python3
"""Recover the subsecond output timestamps discarded by the upstream tar."""

import argparse
import json
import os
from pathlib import Path
import stat
import sys

parser = argparse.ArgumentParser()
parser.add_argument("root", type=Path)
parser.add_argument("--check", action="store_true")
args = parser.parse_args()
prefix = "/repo/build/src/"
changed = exact = ignored = 0

for entry in json.load(sys.stdin)["entries"]:
    name = entry["name"]
    mtime = entry.get("id", {}).get("mod_time", 0)
    if not name.startswith(prefix) or not mtime or mtime % 10**9 == 0:
        continue
    relative = Path(name.removeprefix(prefix))
    if relative.is_absolute() or ".." in relative.parts:
        raise ValueError(f"Invalid Siso entry: {name}")
    path = args.root / relative
    try:
        info = path.lstat()
    except (FileNotFoundError, NotADirectoryError):
        ignored += 1
        continue
    if not (stat.S_ISREG(info.st_mode) or stat.S_ISLNK(info.st_mode)):
        continue
    if info.st_mtime_ns == mtime:
        exact += 1
    elif info.st_mtime_ns == mtime // 10**9 * 10**9:
        if not args.check:
            os.utime(path, ns=(info.st_atime_ns, mtime), follow_symlinks=False)
        changed += 1
    else:
        ignored += 1
print(f"Siso output timestamps: {changed} rounded; {exact} exact; {ignored} unavailable or different")
