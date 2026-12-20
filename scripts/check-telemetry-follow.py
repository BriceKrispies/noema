"""Coordinator check for streaming profiles. Compare with a clean read after the writers stop."""
import os
from pathlib import Path
import subprocess
import tempfile
import time

BIN = Path(os.getenv("NOEMA_BIN_DIR", Path(__file__).resolve().parents[1] / ".lake/build/bin"))
CLI = BIN / "noema.exe"


def check(folder: Path):
    header = b'{"schema":"noema-telemetry","version":1,"pid":7,"epoch_ns":100}\r\n'
    # Cross the speculation threshold. Only complete lines may be reused.
    records = header + b'{"k":"c","n":"calls","v":10}\r\n' * 12000
    growing = folder / "growing.jsonl"
    changed = folder / "changed.jsonl"
    shorter = folder / "shorter.jsonl"
    gone = folder / "gone.jsonl"
    growing.write_bytes(records + b'{"k":"b","id":6,"t":12,"n":"\xf0')
    for path in (changed, shorter, gone):
        path.write_bytes(records)
    signal = folder / "end"
    command = [CLI, "telemetry", "profile"]
    with subprocess.Popen([*command, "--follow-until", signal, folder],
                          stdout=subprocess.PIPE, stderr=subprocess.PIPE) as reader:
        try:
            # Allow multiple refreshes. Correctness is independent of scheduling.
            time.sleep(2)
            if reader.poll() is not None:
                raise RuntimeError("reader finished before the writer")
            with growing.open("ab") as handle:
                handle.write(b'\x9f\x8e\x82"}\r\n{"k":"e","id":6,"t":25}\n'
                             b'{"k":"a","id":6,"n":"path","s":"after"}\n'
                             b'{"k":"b","id":7,"t":10,"n":"open"}\n{')
            changed.write_bytes(records.replace(b'"v":10', b'"v":11'))
            shorter.write_bytes(header)
            gone.unlink()
            # This file sorts before the others and changes the process indices.
            (folder / "0.jsonl").write_bytes(header + b'{"k":"b","id":6,"t":0,"n":"early"}\n')
            signal.touch()
            observed, errors = reader.communicate(timeout=30)
            if reader.returncode:
                raise RuntimeError(errors)
        finally:
            if reader.poll() is None:
                reader.kill()
    expected = subprocess.check_output([*command, folder], timeout=30)
    if observed != expected or b"252000" not in expected or b"1 bad lines" not in expected:
        raise ValueError("followed and cold profiles differ or lost input evidence")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as temp:
        check(Path(temp))
    print("Live journal replacements, late writes, partial records and fresh replay agree")
