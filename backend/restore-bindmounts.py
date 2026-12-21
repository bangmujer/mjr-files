#!/usr/bin/env python3
"""Pasang ulang bind mount MJR Files sesudah VM ter-replace."""
import json
import os
import subprocess
from pathlib import Path

HOME = Path(os.environ.get("HOME", "/home/hatch"))
STATE = HOME / "workspace" / "bindmount" / "active.json"
RED = ("/proc", "/sys", "/dev", "/run", "/usr/lib", "/lib", "/bin",
       "/sbin", "/boot", "/etc", "/opt/hatch-private", "/opt/hatch/bin",
       "/var/log", "/var/lib")

def main():
    if not STATE.exists():
        return
    try:
        items = json.loads(STATE.read_text())
    except Exception:
        return
    for item in items:
        path, copy = item.get("path", ""), item.get("copy", "")
        if not path or not copy:
            continue
        if any(path == d or path.startswith(d + "/") for d in RED):
            continue
        if not Path(path).exists() or not Path(copy).exists():
            continue
        mounted = Path("/proc/mounts").read_text()
        if f" {path} " in mounted:
            continue
        subprocess.run(["mount", "--bind", copy, path], check=False)

if __name__ == "__main__":
    main()
