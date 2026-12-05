import NoemaShell.Telemetry
import NynPlugin.NMIRCanon
/-!
# `noema-nmir-test`: an NMIR file through Noema

`noema-nmir-test <file.nmir> [--canon <nyn-canon.tsv>] [--out <table.tsv>]`

Reads an NMIR file written by `nyn build --emit-nmir`, decodes it, encodes it
again and requires the same bytes, and prints what it holds.  With `--canon`,
computes nyn's canon digest table from the decoded module
(`NynPlugin.NMIR.Canon.table`) and compares it row by row with the table
`nyn check --canon` wrote.  `--out` writes the computed table.
Exit status 0 only if every check asked for passed.
-/
open NynPlugin.NMIR

def compareTables (ours theirs : String) : IO Bool := do
  let a := ours.splitOn "\n"
  let b := theirs.splitOn "\n"
  let pairs := a.zip b
  let diffs := pairs.zipIdx.filter (fun ((x, y), _) => x != y)
  let same := pairs.length - diffs.length
  IO.println s!"noema-nmir-test: canon rows: {same} of {b.length} lines identical, {diffs.length} differ, line counts {a.length} vs {b.length}"
  for ((x, y), i) in diffs.take 5 do
    IO.println s!"  line {i + 1}:\n    noema: {x}\n    nyn:   {y}"
  let lastOf (xs : List String) := (xs.filter (·.startsWith "program")).headD "-"
  IO.println s!"noema-nmir-test: program row (noema): {lastOf a}"
  IO.println s!"noema-nmir-test: program row (nyn):   {lastOf b}"
  pure (diffs.isEmpty && a.length == b.length)

def main (args : List String) : IO UInt32 := NoemaShell.Telemetry.withSwitch args fun args => do
  let usage := "usage: noema-nmir-test <file.nmir> [--canon <nyn-canon.tsv>] [--out <table.tsv>]"
  match args with
  | [] => IO.eprintln usage; pure 2
  | file :: rest =>
    let bytes ← IO.FS.readBinFile file
    let t0 ← IO.monoMsNow
    match roundTrip bytes with
    | .error e => IO.eprintln s!"noema-nmir-test: {file}: {e}"; pure 1
    | .ok m =>
      let t1 ← IO.monoMsNow
      let c := m.counts
      IO.println s!"noema-nmir-test: {bytes.size} byte(s) round-trip exactly ({t1 - t0} ms); {c.functions} function(s), {c.blocks} block(s), {c.instructions} instruction(s), {c.kernels} device module(s), {c.externals} external(s); producer {m.producer}"
      let rec opts : List String → Option String → Option String → Option (Option String × Option String)
        | [], a, b => some (a, b)
        | "--canon" :: v :: r, _, b => opts r (some v) b
        | "--out" :: v :: r, a, _ => opts r a (some v)
        | _, _, _ => none
      match opts rest none none with
      | none => IO.eprintln usage; pure 2
      | some (none, none) => pure 0
      | some (canon, out) =>
        let t2 ← IO.monoMsNow
        let ours := Canon.table m
        let t3 ← IO.monoMsNow
        IO.println s!"noema-nmir-test: canon table computed in {t3 - t2} ms"
        if let some o := out then IO.FS.writeFile o ours
        match canon with
        | none => pure 0
        | some tsv =>
          let theirs ← IO.FS.readFile tsv
          let ok ← compareTables ours theirs
          pure (if ok then 0 else 1)
