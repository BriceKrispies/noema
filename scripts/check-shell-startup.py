"""`noema.exe` starts and answers rpc `noema.describe` with no Lean toolchain on PATH (WG-7048).

The shell people run links no toolchain runtime. Started from an empty temp directory with every PATH entry that
names Lean or elan removed, it must answer; an exit with no output (Windows 127, a missing runtime library) fails.
"""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile


def main():
    root = Path(__file__).resolve().parent.parent
    exe = root / ".lake/build/bin" / ("noema.exe" if os.name == "nt" else "noema")
    entries = os.environ.get("PATH", "").split(os.pathsep)
    kept = [e for e in entries if e and "lean" not in e.lower() and "elan" not in e.lower()]
    env = {k: v for k, v in os.environ.items() if not k.upper().startswith(("LEAN", "ELAN"))}
    env["PATH"] = os.pathsep.join(kept)
    request = json.dumps({"jsonrpc": "2.0", "id": 1, "method": "noema.describe", "params": {}}) + "\n"
    with tempfile.TemporaryDirectory() as tmp:
        result = subprocess.run([str(exe), "--db", str(Path(tmp) / "startup.db"), "rpc"], input=request.encode(),
                                cwd=tmp, env=env, capture_output=True, timeout=30)
    out = result.stdout.decode("utf-8", errors="replace").strip()
    try:
        reply = json.loads(out.splitlines()[0])
    except (IndexError, ValueError):
        sys.exit(f"noema.exe gave no JSON answer without the Lean toolchain on PATH: exit {result.returncode}, "
                 f"stdout {out[:300]!r}, stderr {result.stderr.decode(errors='replace')[:300]!r}")
    if reply.get("id") != 1 or "result" not in reply:
        sys.exit(f"noema.describe was not answered: {out[:300]}")
    print(f"noema.exe answered noema.describe without the Lean toolchain on PATH ({len(kept)} of {len(entries)} PATH entries kept)")


main()
