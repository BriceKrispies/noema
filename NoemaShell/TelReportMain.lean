import NoemaShell.TelReport
/-!
# `noema-telreport`: reads the trace a Noema-built program wrote with `--telemetry FILE` (WG-6472)

`noema-telreport TRACE [--map prog.link.map] [--exe prog.exe] [--chrome OUT.json] [--since S] [--until S] [--top N]
  [--depth D] [--min-pct P] [--bucket S] [--chrome-min-us U] [--image-base HEX]`

Prints the top-down and bottom-up breakdowns of the program thread, the outside-span time named by the sampler, the
counters, and a timeline; `--chrome` writes Chrome / Perfetto trace-event JSON (open it in `ui.perfetto.dev`).
Exit 0; 1 when the trace cannot be read; 2 on a usage error.  Details: `docs/telemetry.md`.
-/
open NoemaShell.TelReport

def main (args : List String) : IO UInt32 := do
  let cfg := parseArgs args {}
  if cfg.file.isEmpty then
    IO.eprintln "usage: noema-telreport TRACE [--map FILE] [--exe FILE] [--chrome OUT.json] [--since S] [--until S] [--top N] [--depth D] [--min-pct P] [--bucket S]"
    return 2
  match ← run cfg with
  | .ok text => IO.println text; return 0
  | .error e => IO.eprintln e; return 1
