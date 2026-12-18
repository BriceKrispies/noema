import NoemaDist.CargoProof
import DataFormats.CargoRequirements
import DataFormats.CargoTargets
import Noema.Persist.HexFast
import Lean

/-! Checked build inputs. This tool returns structural and dependency evidence
only. No build script runs, and selection does not imply behavior. -/
open Noema NoemaDist
open Lean (Json toJson fromJson?)

run_cmd do
  for n in [``StructuredProof.decode_sound, ``StructuredProof.check_sound, ``CargoProof.check_sound,
      ``DataFormats.CargoRequirements.check_sound, ``DataFormats.CargoRequirements.activation_sound,
      ``DataFormats.CargoTargets.check_sound,
      ``CargoProof.checkLock_sound,
      ``CargoProof.syntaxCheck_sound, ``DataFormats.Cargo.dependency_sound] do
    let .thmInfo _ ← Lean.getConstInfo n | throwError "expected theorem {n}"
    for a in ← Lean.collectAxioms n do
      unless [``propext, ``Quot.sound, ``Classical.choice].contains a do
        throwError "unapproved axiom {a} in {n}"

private structure Document where
  path : String
  source : String
  outputs : List String
  parsed : Option (String × List String)
  deriving Lean.FromJson

private structure Selection where
  manifest : String
  facts : List (String × Option String)
  defaults : Bool
  requested : List String
  deriving Lean.FromJson

private structure Batch where
  files : List String
  objects : List (String × String)
  manifests : List Document
  lock : Document
  other : List Document
  selections : List Selection
  targetManifests : List String
  deriving Lean.FromJson

private def readObject (p : String × String) : Option (ObjId × SemObject) := do
  let bytes ← Persist.unhex p.2
  let obj ← Canon.decodeObject bytes
  guard (Canon.encObject obj == bytes)
  return (p.1, obj)

private def input (d : Document) : Option CargoProof.Input := do
  let tree ← match d.parsed with
    | none => some none
    | some (raw, ids) => do pure (some (← Persist.unhexBA raw, ids))
  return ⟨d.path, ← Persist.unhexBA d.source, d.outputs, tree⟩

private def packageInfo (p : DataFormats.Cargo.Package) : Json :=
  Json.mkObj [("manifest", .str p.manifest), ("name", .str p.name), ("version", .str p.version),
    ("edition", .str p.edition), ("library", .str p.library),
    ("dependencies", toJson (p.dependencies.map fun d => (d.name,d.manifest)))]

private def nodeInfo (n : DataFormats.CargoLock.Node) : Json :=
  Json.mkObj [("name", .str n.name), ("version", .str n.version), ("source", toJson n.source),
    ("checksum", toJson n.checksum), ("dependencies", toJson n.dependencies)]

private def requirementInfo (r : DataFormats.CargoRequirements.Requirement) : Json :=
  Json.mkObj [("name", .str r.name), ("version", toJson r.version), ("manifest", toJson r.manifest),
    ("defaultFeatures", toJson r.defaultFeatures), ("features", toJson r.features)]

private def targets (snap : Snapshot) (files : List String) (inputs : List CargoProof.Input)
    (manifest : String) : Option (String × List Json) := do
  let [i] := inputs.filter (fun i => i.path == manifest) | none
  let v ← StructuredProof.decode? snap i.path "elaborator:data" i.bytes i.ids
  let ts ← DataFormats.CargoTargets.check files i.path v
  return (i.path, ts.map fun t => Json.mkObj
    [("name", .str t.name), ("path", .str t.path), ("kind", .str t.kind)])

private def select (snap : Snapshot) (inputs : List CargoProof.Input) (s : Selection) : Option Json := do
  let [i] := inputs.filter (fun i => i.path == s.manifest) | none
  let v ← StructuredProof.decode? snap i.path "elaborator:data" i.bytes i.ids
  let rs ← DataFormats.CargoRequirements.check i.path v s.facts s.defaults s.requested
  let plan ← DataFormats.CargoRequirements.read i.path v
  let seen ← DataFormats.CargoRequirements.activation plan s.defaults s.requested
  return Json.mkObj [("manifest", .str i.path), ("active", toJson seen),
    ("requirements", toJson (rs.map requirementInfo))]

private def replay (batch : Batch) : Option Json := do
  let os ← batch.objects.mapM readObject
  let snap := Snapshot.ofList os
  guard (os.length == snap.size)
  let manifests ← batch.manifests.mapM input
  let lock ← input batch.lock
  let ps ← CargoProof.check snap batch.files manifests lock
  let other ← batch.other.mapM input
  let isLock := fun (i : CargoProof.Input) => (i.path.splitOn "/").getLast? == some "Cargo.lock"
  let graphs ← (lock :: other.filter isLock).mapM fun i => do
    let nodes ← CargoProof.checkLock snap i
    return (i.path, nodes.map nodeInfo)
  for i in other.filter (fun i => !isLock i) do
    guard (CargoProof.syntaxCheck snap i)
    guard (StructuredProof.check snap i.path "elaborator:data" i.bytes i.ids)
  let selected ← batch.selections.mapM (select snap (manifests ++ other))
  let products ← batch.targetManifests.mapM (targets snap batch.files (manifests ++ other))
  return Json.mkObj [("packages", toJson (ps.map packageInfo)), ("lock", .str lock.path),
    ("selections", toJson selected), ("targets", toJson products),
    ("graphs", toJson graphs), ("documents", toJson (other.map (·.path)))]

/- Probe the exact graph function independently of the live replay above.
These synthetic documents cannot produce a snapshot witness. -/
private def probe (text : String) : Option Json := do
  let v ← (DataFormats.Toml.decodeDocument text).toOption
  let nodes ← DataFormats.CargoLock.check v
  return toJson (nodes.map nodeInfo)

def main (args : List String) : IO Unit := do
  unless args.isEmpty || args == ["--lock-probes"] do
    throw (IO.userError "unsupported replay mode")
  let stdin ← IO.getStdin
  repeat
    let line ← stdin.getLine
    if line.isEmpty then break
    let json ← IO.ofExcept (Lean.Json.parse line)
    let result ← if args.isEmpty then do
        let batch : Batch ← IO.ofExcept (fromJson? json)
        pure (replay batch)
      else do
        let text : String ← IO.ofExcept (fromJson? json)
        pure (probe text)
    IO.println (result.getD .null).compress
