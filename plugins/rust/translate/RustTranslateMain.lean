import NoemaShell.Shell
import RustTranslate.Census
open RustTranslate

def loadAll (files : List String) : IO World := do
  let mut cs : Array RustMir.Crate := #[]
  for f in files do
    let raw ← IO.FS.readBinFile f
    match RustMir.decode raw with
    | .ok c => cs := cs.push c
    | .error e => throw (IO.userError s!"{f}: refused at {e.pos}: {e.what}")
  return World.ofCrates cs

def pad (s : String) (n : Nat) : String := s ++ String.ofList (List.replicate (n - s.length) ' ')

def coverage (details : Nat) (files : List String) : IO UInt32 := do
  let w ← loadAll files
  let mut total : CrateReport := { crate := "total" }
  for ci in [0:w.crates.size] do
    let (r, _, _) := reportCrate w ci
    IO.println s!"{pad r.crate 16} bodies {r.bodies} translated {r.translated} refused {r.bodies - r.translated} defs {r.defs} adts {r.adts} (refused {r.adtsRefused})"
    for (n, c) in sortedCounts r.occ do
      IO.println s!"    {pad n 36} {c} occurrences, {r.inBodies.getD n 0} bodies"
    total := { total with
      bodies := total.bodies + r.bodies, translated := total.translated + r.translated, defs := total.defs + r.defs,
      adts := total.adts + r.adts, adtsRefused := total.adtsRefused + r.adtsRefused,
      occ := r.occ.fold (fun m k v => m.insert k (m.getD k 0 + v)) total.occ,
      inBodies := r.inBodies.fold (fun m k v => m.insert k (m.getD k 0 + v)) total.inBodies,
      details := r.details.fold (fun m k v => m.insert k (m.getD k 0 + v)) total.details }
  IO.println s!"TOTAL bodies {total.bodies} translated {total.translated} refused {total.bodies - total.translated} defs {total.defs} adts {total.adts} (refused {total.adtsRefused})"
  for (n, c) in sortedCounts total.occ do
    IO.println s!"    {pad n 36} {c} occurrences, {total.inBodies.getD n 0} bodies"
  if details > 0 then
    IO.println s!"DETAILS (top {details})"
    for (k, c) in (sortedCounts total.details).take details do
      IO.println s!"    {c} {k}"
  return 0

def main (args : List String) : IO UInt32 :=
  match args with
  | "coverage" :: "--details" :: n :: files => coverage n.toNat! files
  | "coverage" :: files => coverage 0 files
  | _ => do IO.eprintln "usage: noema-rust-translate coverage [--details N] FILE.nmrx..."; return 2
