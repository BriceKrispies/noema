import NoemaShell.Telemetry
import NynPlugin.NMIRCanon
import NynPlugin.NmirObjects
import NynStore.Layer2
/-!
# `noema-nmir-test`: an NMIR file through Noema

`noema-nmir-test <file.nmir> [--canon <nyn-canon.tsv>] [--out <table.tsv>] [--objects <program>]`

Reads an NMIR file written by `nyn build --emit-nmir`, decodes it, encodes it
again and requires the same bytes, and prints what it holds.  With `--canon`,
computes nyn's canon digest table from the decoded module
(`NynPlugin.NMIR.Canon.table`) and compares it row by row with the table
`nyn check --canon` wrote.  `--out` writes the computed table.
`--objects <program>` (WG-6476) holds the module as per-function objects (`NynPlugin.NmirObj`): one `nmir.Function` value
per function and a header, each function's `l2.link` object (`NynStore.L2`, here with no syntax files, so every link is
`Unlinked no-file`), then checks that the header and the function objects rebuild a module whose encoding is the file's
bytes and that every construct conforms to the layer-2 contract (`Noema.Layer2.conformsOne`).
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

open Noema in
def objectsCheck (program : String) (bytes : ByteArray) (m : Module) : IO Bool := do
  let t0 ← IO.monoMsNow
  match NynPlugin.NmirObj.split program m with
  | .error e => IO.eprintln s!"noema-nmir-test: --objects: {e}"; pure false
  | .ok (h, fns) =>
    let mut store : Std.HashMap String DataVal := {}
    let mut links : Std.HashMap String DataVal := {}
    for f in m.functions do
      let l := NynStore.L2.linkOf "nyn" program f id (fun _ => none)
      links := links.insert (Layer2.linkId l.dialect l.key) l.toD
    for (k, d) in fns do store := store.insert k d
    let t1 ← IO.monoMsNow
    -- the header goes through its value too
    match NynPlugin.NmirObj.Header.ofD h.toD with
    | none => IO.eprintln "noema-nmir-test: --objects: the header value does not read back"; pure false
    | some h2 =>
      match NynPlugin.NmirObj.rebuild h2 (store[·]?) with
      | .error e => IO.eprintln s!"noema-nmir-test: --objects: {e}"; pure false
      | .ok m2 =>
        let out := encode m2
        let t2 ← IO.monoMsNow
        let same := out.data == bytes.data
        IO.println s!"noema-nmir-test: objects: header + {fns.size} function objects; rebuilt module encodes to {out.size} bytes, {if same then "identical to the file" else "DIFFERENT from the file"} (split {t1 - t0} ms, rebuild and encode {t2 - t1} ms)"
        let mut problems : Array String := #[]
        let mut cov : Layer2.Coverage := {}
        let fetch (id : String) : Option DataVal :=
          if id.startsWith NynPlugin.NmirObj.fnPrefix then store[(id.drop NynPlugin.NmirObj.fnPrefix.length).toString]?
          else links[id]?
        for (k, d) in fns do
          let id := NynPlugin.NmirObj.fnPrefix ++ k
          problems := problems ++ (Layer2.conformsOne NynPlugin.NmirObj.dialect fetch id d).toArray
          cov := cov.add NynPlugin.NmirObj.dialect fetch id d
        IO.println s!"noema-nmir-test: contract: dialect {NynPlugin.NmirObj.dialect.name}: {cov.constructs} constructs, linked to a layer-1 node {cov.linked}, unlinked with a reason {cov.unlinked}, problems {problems.size}; declaration problems {Layer2.checkAll [NynPlugin.NmirObj.dialect]}"
        for p in problems.toList.take 10 do IO.println s!"  {p}"
        -- the down link on a real function with synthetic syntax items: exact, by name, contained, none
        let linkKinds : Bool := match m.functions.find? (fun f => (NynStore.L2.splitSpan f.span).isSome) with
          | none => false
          | some f =>
            match NynStore.L2.splitSpan f.span with
            | none => false
            | some (_, l, c) =>
              let mk (key : String) (fl fc : Nat) : NynStore.Pos :=
                { key, kind := "fn", name := f.written, sl := l, sc := 1, el := l + 1, ec := 1, fnLine := fl, fnCol := fc,
                  generic := false }
              let how (its : Array NynStore.Pos) : Option Nat :=
                match (NynStore.L2.linkOf "r" program f id (fun _ => some its)).down with
                | [.node _ h _ _ _ _] => some h
                | _ => none
              let own := f.module ++ "#" ++ f.written
              how #[mk own l c] == some 1 && how #[mk own (l + 1) c] == some 2 && how #[mk "other#x" 0 0] == some 3
                && (match (NynStore.L2.linkOf "r" program f id (fun _ => some #[])).down with
                    | [.unlinked "no-item"] => true | _ => false)
                && (match (NynStore.L2.linkOf "r" program f id (fun _ => none)).down with
                    | [.unlinked "no-file"] => true | _ => false)
        IO.println s!"noema-nmir-test: down link on a real function with synthetic syntax items (exact, by name, contained, no-item, no-file): {cond linkKinds "ok" "FAILED"}"
        pure (same && problems.isEmpty && cov.constructs == m.functions.size && linkKinds)

def main (args : List String) : IO UInt32 := NoemaShell.Telemetry.withSwitch args fun args => do
  let usage := "usage: noema-nmir-test <file.nmir> [--objects <program>] [--canon <nyn-canon.tsv>] [--out <table.tsv>]"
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
      let (objs, rest) := match rest with
        | "--objects" :: p :: r => (some p, r)
        | r => (none, r)
      let objOk ← match objs with
        | some p => objectsCheck p bytes m
        | none => pure true
      match opts rest none none with
      | none => IO.eprintln usage; pure 2
      | some (none, none) => pure (if objOk then 0 else 1)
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
