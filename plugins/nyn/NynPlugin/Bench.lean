import NoemaShell.Bench
import NynPlugin.NMIR
/-!
# Benchmarks of the nyn plugin: the `nmir.decode` backend

Measures `NynPlugin.NMIR.decode` of an NMIR file (the valley renderer's, by default), with the
decoded module's counts recorded.  The plugin adds the backend, one suite entry (`nmir-decode.valley`,
its file given by the `nmir` parameter of `bench.init`, or `--nmir PATH` on the command line) and
that flag to the core benchmark harness (`NoemaShell.Bench.Extension`).
-/
namespace NynPlugin.Bench
open Noema Noema.Json NoemaShell

/-- The NMIR file of the valley renderer, the default for the decode benchmark. -/
def defaultNmir : String :=
  "C:/dev/rho/.claude/worktrees/wg-6233/out/wg6233-valley-2/b/nemora_render.nmir"

/-- Decode the file of a `nmir.decode` declaration `sp.reps + sp.warmup` times. -/
def runNmir (sp : NoemaShell.Bench.Spec) : IO (Except String NoemaShell.Bench.Measure) := do
  let bytes ← IO.FS.readBinFile sp.path
  let mut samples := #[]
  let mut outcome := ""
  let mut instrs := 0
  for i in [0:sp.warmup + sp.reps] do
    let (r, ns) ← NoemaShell.Bench.timed fun _ =>
      match NynPlugin.NMIR.decode bytes with
      | .ok m => some m.counts
      | .error _ => none
    match r with
    | none => return .error s!"{sp.path}: does not decode"
    | some c =>
      instrs := c.instructions
      outcome := s!"{c.functions} functions, {c.blocks} blocks, {c.instructions} instructions"
    if i ≥ sp.warmup then samples := samples.push ns
  pure (.ok { samples := samples.toList, steps := some instrs, outcome,
              extra := [("bytes", .num bytes.size), ("sha256", .str (← NoemaShell.Harness.sha256File sp.path))] })

/-- The benchmark extension of the nyn plugin. -/
def extension : NoemaShell.Bench.Extension :=
  { backends := [("nmir.decode", runNmir)]
    suite := fun p => [{ name := "nmir-decode.valley", backend := "nmir.decode",
                         path := NoemaShell.Bench.strOr p "nmir" defaultNmir, reps := 7 }]
    flags := [("--nmir", "nmir")] }

end NynPlugin.Bench
