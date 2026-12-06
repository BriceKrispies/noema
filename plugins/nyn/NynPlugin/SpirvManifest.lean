import Std.Data.HashMap
import Codegen.Spirv
import NynPlugin.SpirvPorts
/-!
# `NynPlugin.SpirvManifest`: `manifest.json` from the generated modules (WG-6399)

`tools/nemora_kernels/spv_dir.py` as Noema definitions: the manifest of a shader directory, each field derived
from the module itself (the decoded instructions rather than `spirv-dis`'s text): stage, workgroup size, the push
constant block's extent, and each resource binding with its kind, access (from the accesses the module makes),
format, dimension, depth flag and array count; the pipeline layout's binding numbers come from the `layouts`
table of the ports.  The text is `json.dump(indent=2)`'s, byte for byte.
-/
namespace NynPlugin
namespace Spv
open Codegen.Spirv

structure MInst where
  rid : Option Nat
  op : Nat
  args : List Nat

def hasResult (op : Nat) : Bool :=
  (op ≥ 19 && op ≤ 39) || (op ≥ 41 && op ≤ 52) || op == 54 || op == 55 || op == 57 || op == 59 || op == 60
    || op == 61 || op == 65 || op == 66 || op == 67 || op == 83 || op == 98 || op == 227
    || (op ≥ 229 && op ≤ 242)

def minst (i : Inst) : MInst :=
  if i.op ≥ 19 && i.op ≤ 39 then
    match i.ops with
    | r :: rest => { rid := some r, op := i.op, args := rest }
    | [] => { rid := none, op := i.op, args := [] }
  else if hasResult i.op then
    match i.ops with
    | t :: r :: rest => { rid := some r, op := i.op, args := t :: rest }
    | [r] => { rid := some r, op := i.op, args := [] }
    | [] => { rid := none, op := i.op, args := [] }
  else { rid := none, op := i.op, args := i.ops }

structure MModule where
  version : Nat
  entryModel : Nat
  localSize : Option (List Nat)
  decor : List (Nat × Nat × List Nat)
  memberDecor : List (Nat × Nat × Nat × List Nat)
  types : Std.HashMap Nat MInst
  constants : Std.HashMap Nat Nat
  vars : List (Nat × Nat × Nat)
  body : List MInst
  params : Std.HashMap Nat (List Nat)

def loadModule (d : Decoded) : MModule := Id.run do
  let mut m : MModule := { version := d.version, entryModel := 0, localSize := none, decor := [], memberDecor := [],
                           types := {}, constants := {}, vars := [], body := [], params := {} }
  let mut current : Option Nat := none
  let mut seenEntry := false
  let mut intTypes : List Nat := []
  for i in d.insts do
    let mi := minst i
    m := { m with body := mi :: m.body }
    match i.op with
    | 15 => if !seenEntry then
        m := { m with entryModel := i.ops.headD 0 }
        seenEntry := true
    | 16 =>
      m := (match i.ops with
        | _ :: 17 :: x :: y :: z :: _ => { m with localSize := some [x, y, z] }
        | _ => m)
    | 71 =>
      m := (match i.ops with
        | id :: dec :: args => { m with decor := (id, dec, args) :: m.decor }
        | _ => m)
    | 72 =>
      m := (match i.ops with
        | id :: idx :: dec :: args => { m with memberDecor := (id, idx, dec, args) :: m.memberDecor }
        | _ => m)
    | 21 =>
      m := (match i.ops with
        | r :: _ => { m with types := m.types.insert r mi }
        | _ => m)
      intTypes := intTypes ++ i.ops.take 1
    | 43 =>
      m := (match mi.rid, mi.args with
        | some r, t :: v :: _ => if intTypes.contains t then { m with constants := m.constants.insert r v } else m
        | _, _ => m)
    | 59 =>
      m := (match mi.rid, mi.args with
        | some r, pt :: sc :: _ => { m with vars := (r, sc, pt) :: m.vars }
        | _, _ => m)
    | 54 => current := mi.rid
    | 55 =>
      m := (match current, mi.rid with
        | some f, some p => { m with params := m.params.insert f ((m.params.getD f []) ++ [p]) }
        | _, _ => m)
    | op =>
      if op ≥ 19 && op ≤ 39 then
        m := (match mi.rid with
          | some r => { m with types := m.types.insert r mi }
          | none => m)
  return { m with body := m.body.reverse, vars := m.vars.reverse, decor := m.decor.reverse,
                  memberDecor := m.memberDecor.reverse }

def MModule.decoration (m : MModule) (id dec : Nat) : Option (List Nat) :=
  (m.decor.find? fun (i, d, _) => i == id && d == dec).map (·.2.2)

def MModule.memberDecoration (m : MModule) (id idx dec : Nat) : Option (List Nat) :=
  (m.memberDecor.find? fun (i, x, d, _) => i == id && x == idx && d == dec).map (·.2.2.2)

def MModule.pointee (m : MModule) (ptrTy : Nat) : Nat :=
  match m.types[ptrTy]? with
  | some t => (t.args.drop 1).headD 0
  | none => 0

/-- Byte extent of a type, from its decorations (`Offset`, `ArrayStride`, `MatrixStride`). -/
def MModule.size (m : MModule) : Nat → Nat → Option (List Nat) → Nat
  | 0, _, _ => 0
  | fuel + 1, ty, matrixDec =>
    match m.types[ty]? with
    | none => 0
    | some t =>
      match t.op, t.args with
      | 22, w :: _ => w / 8
      | 21, w :: _ => w / 8
      | 23, comp :: n :: _ => n * m.size fuel comp none
      | 24, _ :: cols :: _ =>
        cols * ((matrixDec.getD []).headD 0)
      | 28, _ :: len :: _ =>
        let stride := ((m.decoration ty 6).getD []).headD 0
        (m.constants.getD len 0) * stride
      | 30, members =>
        (members.zipIdx.foldl (fun acc (mem, idx) =>
          let off := ((m.memberDecoration ty idx 35).getD []).headD 0
          max acc (off + m.size fuel mem (m.memberDecoration ty idx 5))) 0)
      | _, _ => 0

def pushSize (m : MModule) : Nat :=
  match m.vars.find? fun (_, sc, _) => sc == 9 with
  | some (_, _, pt) => m.size 16 (m.pointee pt) none
  | none => 0

structure MBinding where
  group : Nat
  spirvBinding : Nat
  binding : Nat
  count : Nat
  comparison : Bool
  dimension : Option String
  format : Option String
  kind : String
  access : String

/-- The operands after the result type of a body instruction, or all of them when it has no result. -/
def operandsOf (i : MInst) : List Nat := if i.rid.isSome then i.args.drop 1 else i.args

def aliasStep (m : MModule) (alias : List Nat) : List Nat := Id.run do
  let mut a := alias
  for i in m.body do
    let ops := operandsOf i
    if i.op == 57 then
      let callee := m.params.getD (ops.headD 0) []
      for (arg, idx) in (ops.drop 1).zipIdx do
        if a.contains arg then
          match callee[idx]? with
          | some p => if !a.contains p then a := a ++ [p]
          | none => pure ()
    else
      match i.rid with
      | some r =>
        if !a.contains r && (i.op == 65 || i.op == 66 || i.op == 67 || i.op == 83 || i.op == 61) then
          if a.contains (ops.headD 0) then a := a ++ [r]
      | none => pure ()
  return a

def aliasesOf (m : MModule) (v : Nat) : List Nat := Id.run do
  let mut a := [v]
  for _ in [0:64] do
    let b := aliasStep m a
    if b.length == a.length then break
    a := b
  return a

def storageAccess (m : MModule) (v : Nat) (isImage : Bool) : String := Id.run do
  if (m.decoration v 24).isSome then return "read"
  if isImage && (m.decoration v 25).isSome then return "write"
  let a := aliasesOf m v
  let mut writes := false
  let mut reads := false
  for i in m.body do
    let ops := operandsOf i
    let first := ops.headD 0
    if (i.op ≥ 227 && i.op ≤ 242) || i.op == 60 then
      writes := writes || a.contains first
      reads := reads || (isImage && i.op == 60 && a.contains first)
    else if i.op == 62 || i.op == 63 then writes := writes || a.contains first
    else if i.op == 99 then writes := writes || a.contains first
    else if i.op == 98 then reads := reads || a.contains first
  if isImage then
    return if writes && reads then "read_write" else if writes then "write" else "read"
  return if writes then "read_write" else "read"

def dimName (dim arrayed : Nat) : String :=
  if dim == 1 && arrayed == 1 then "D2Array" else if dim == 3 && arrayed == 1 then "CubeArray"
  else if dim == 0 then "D1" else if dim == 1 then "D2" else if dim == 2 then "D3" else "Cube"

def formatName (f : Nat) : String :=
  if f == 3 then "R32Float" else if f == 2 then "Rgba16Float" else if f == 4 then "Rgba8Unorm"
  else if f == 12 then "Rg16Unorm" else if f == 33 then "R32Uint" else "unmapped"

def bindingsOf (m : MModule) : List MBinding := Id.run do
  let mut out : List MBinding := []
  for (v, sc, pt) in m.vars do
    if sc == 2 || sc == 12 || sc == 0 then
      match m.decoration v 34, m.decoration v 33 with
      | some (g :: _), some (b :: _) =>
        let pointee := m.pointee pt
        let (count, element) := match m.types[pointee]? with
          | some t => if t.op == 28 then (m.constants.getD (t.args.getD 1 0) 1, t.args.headD 0) else (1, pointee)
          | none => (1, pointee)
        let base : MBinding := { group := g, spirvBinding := b, binding := b, count := count, comparison := false,
                                 dimension := none, format := none, kind := "", access := "read" }
        let et := m.types[element]?
        if sc == 2 then out := out ++ [{ base with kind := "uniform" }]
        else if sc == 12 then out := out ++ [{ base with kind := "storage buffer", access := storageAccess m v false }]
        else
          match et with
          | some t =>
            if t.op == 26 then out := out ++ [{ base with kind := "sampler" }]
            else if t.op == 25 then
              -- args after the result id: sampled type, dim, depth, arrayed, multisampled, sampled, format
              let dim := t.args.getD 1 0
              let depth := t.args.getD 2 0
              let arrayed := t.args.getD 3 0
              let sampled := t.args.getD 5 0
              let fmt := t.args.getD 6 0
              let d := { base with dimension := some (dimName dim arrayed), comparison := depth == 1 }
              if sampled == 1 then out := out ++ [{ d with kind := "sampled texture" }]
              else
                let acc := storageAccess m v true
                out := out ++ [{ d with kind := "storage texture", access := acc, format := some (formatName fmt) }]
          | none => pure ()
      | _, _ => pure ()
  return out.mergeSort fun x y => x.group < y.group || (x.group == y.group && x.spirvBinding ≤ y.spirvBinding)

/-! ## JSON text -/

def jstr (s : String) : String := "\"" ++ s ++ "\""
def jopt (s : Option String) : String := match s with | some x => jstr x | none => "null"
def jbool (b : Bool) : String := if b then "true" else "false"

def pad (n : Nat) : String := String.ofList (List.replicate n ' ')

def bindingJson (b : MBinding) : String :=
  let p := pad 8
  let q := pad 10
  "{\n" ++ q ++ "\"group\": " ++ toString b.group ++ ",\n" ++ q ++ "\"binding\": " ++ toString b.binding ++ ",\n"
    ++ q ++ "\"spirv_set\": " ++ toString b.group ++ ",\n" ++ q ++ "\"spirv_binding\": " ++ toString b.spirvBinding ++ ",\n"
    ++ q ++ "\"array_count\": " ++ toString b.count ++ ",\n" ++ q ++ "\"comparison\": " ++ jbool b.comparison ++ ",\n"
    ++ q ++ "\"dimension\": " ++ jopt b.dimension ++ ",\n" ++ q ++ "\"format\": " ++ jopt b.format ++ ",\n"
    ++ q ++ "\"kind\": " ++ jstr b.kind ++ ",\n" ++ q ++ "\"access\": " ++ jstr b.access ++ "\n" ++ p ++ "}"

def versionText (v : Nat) : String := s!"{(v / 65536) % 256}.{(v / 256) % 256}"

def stageName (model : Nat) : String := if model == 5 then "compute" else if model == 0 then "vertex" else "fragment"

def splitOn2 (s : String) : List String := (s.splitOn "__")

def applyLayout (file : String) (bs : List MBinding) : List MBinding :=
  match layouts.find? (·.1 == file) with
  | none => bs
  | some (_, entries) =>
    bs.map fun b =>
      match entries.find? fun (g, sb, _, _) => g == b.group && sb == b.spirvBinding with
      | some (_, _, bind, widen) =>
        { b with binding := bind.getD b.binding, access := if widen then "read_write" else b.access }
      | none => b

def entryJson (file : String) (m : MModule) : String :=
  let stem := (file.dropEnd 4).toString
  let parts := splitOn2 stem
  let name := parts.headD ""
  let entry := (parts.drop 1).headD ""
  let variant := (parts.drop 2).head?
  let stage := stageName m.entryModel
  let wg := match stage, m.localSize with
    | "compute", some [x, y, z] =>
      "[\n" ++ pad 8 ++ toString x ++ ",\n" ++ pad 8 ++ toString y ++ ",\n" ++ pad 8 ++ toString z ++ "\n" ++ pad 6 ++ "]"
    | _, _ => "null"
  let bs := applyLayout file (bindingsOf m)
  let bj := if bs.isEmpty then "[]" else
    "[\n" ++ (",\n".intercalate (bs.map fun b => pad 8 ++ bindingJson b)) ++ "\n" ++ pad 6 ++ "]"
  let k := pad 6
  "    {\n" ++ k ++ "\"file\": " ++ jstr file ++ ",\n" ++ k ++ "\"module\": " ++ jstr name ++ ",\n"
    ++ k ++ "\"entry\": " ++ jstr entry ++ ",\n" ++ k ++ "\"variant\": " ++ jopt variant ++ ",\n"
    ++ k ++ "\"stage\": " ++ jstr stage ++ ",\n" ++ k ++ "\"workgroup_size\": " ++ wg ++ ",\n"
    ++ k ++ "\"push_constant_size\": " ++ toString (pushSize m) ++ ",\n" ++ k ++ "\"pipelines\": [],\n"
    ++ k ++ "\"layout_sites\": [],\n" ++ k ++ "\"bindings\": " ++ bj ++ "\n    }"

/-- The manifest text of a directory's modules, given (file, decoded module) in sorted file order. -/
def manifestText (mods : List (String × Decoded)) : Option String :=
  match mods with
  | [] => none
  | (_, d) :: _ =>
    let entries := mods.map fun (f, d) => entryJson f (loadModule d)
    some ("{\n  \"compiler\": \"nyn\",\n  \"spirv_version\": " ++ jstr (versionText d.version) ++ ",\n  \"files\": [\n"
      ++ ",\n".intercalate entries ++ "\n  ]\n}\n")

end Spv
end NynPlugin
