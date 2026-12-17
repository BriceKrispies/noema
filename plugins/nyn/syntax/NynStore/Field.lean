import NynStore.Layer3
import NynStore.Layout
import NynStore.Model
/-! # Shared result projection for queries and inverse translation (WG-7146) -/
namespace NynStore.Field
open Noema NynPlugin

abbrev Values := Std.HashMap String DataVal

structure Projection where
  id : DefId
  offset : Nat
  member : Layout.L
  size : Nat
  indirect : Bool
  img : Array Nat
  mem : Array Nmir3.Region

def valuesOf (objs : List (ObjId × SemObject)) : Values :=
  objs.foldl (fun acc (id,o) => match o with
    | .value vd => acc.insert id vd.val
    | _ => acc) {}

def layoutOf (values : Values) (repo key query : String) : Except String (Layout.L × Nat × Layout.L) := do
  let itemPre := itemId repo ""
  let mut items : Std.HashMap String (String × ByteArray) := {}
  for (id,v) in values do
    if id.startsWith itemPre then
      match v, itemBytes? v with
      | .con _ 0 (_ :: .lit (.str kind) :: _), some b => items := items.insert (id.drop itemPre.length).toString (kind, b)
      | _, _ => pure ()
  let importsOf (mod : String) : List ByteArray :=
    items.fold (fun acc k (_, b) => if k.startsWith (mod ++ "#import ") then b :: acc else acc) []
  let src : NynStore.Layout.Src := ⟨items.get?, importsOf⟩
  let some (kind, b) := items.get? key | throw s!"no item {key}"
  if kind != "fn" then throw s!"{key} is a {kind}, not a function"
  let mod := NynStore.Layout.moduleOfKey key
  let toks := (NynStore.Layout.sig b).toList
  let retToks := toks.dropWhile (· != "->") |>.drop 1 |>.takeWhile (· != "{")
  let layout ← match NynStore.Layout.typeOf src mod 64 retToks with
    | .ok l => pure l
    | .error e => throw s!"the result type of {key}: {e}"
  let path := query.splitOn "."
  let typeName := (" ".intercalate retToks)
  if path.headD "" != (retToks.getLastD "") then throw s!"{key} builds a {typeName}, the path starts with {path.headD ""}"
  let (off, fl) ← match NynStore.Layout.at? layout path.tail with
    | .ok x => pure x
    | .error e => throw e
  return (layout, off, fl)

def resolve (values : Values) (repo name key query : String) : Except String Projection := do
  let [mod, fnName] := key.splitOn "#" | throw "expected module#function"
  let (layout,off,fl) ← layoutOf values repo key query
  let sym := s!"nyn.{mod}.{fnName}"
  let some fnv := values.get? (NynPlugin.NmirObj.fnId name sym) | throw s!"no NMIR function object for {sym}"
  let some f := NynPlugin.NMIR.Function.ofD fnv | throw "the NMIR function object does not decode"
  -- a result returned through memory (return kind `Indirect`) is written where parameter 0 points
  let some hd := (values.get? (NynPlugin.NmirObj.moduleId name)).bind NynPlugin.NmirObj.Header.ofD
    | throw "no NMIR module header"
  let kinds := ((hd.vocabulary.find? (·.1 == "return_kind")).map (·.2)).getD #[]
  let indirect := kinds[f.returns.kind]? == some "Indirect"
  unless indirect || (kinds[f.returns.kind]? == some "Direct" && layout.size ≤ 8) do
    throw s!"unsupported return ABI of {sym}"
  unless f.parameters.size == (if indirect then 1 else 0) do throw s!"{sym} takes arguments besides its result"
  if layout.size > 16777216 then throw "result exceeds 16 MiB"
  let some imgD := values.get? (NynStore.L3.imageId name) | throw "no image object"
  let some image := NynStore.L3.imageOf imgD | throw "the image object does not decode"
  let mut addr := 0x10000000
  let mut img : Array Nat := #[]
  let mut mem : Array NynPlugin.Nmir3.Region := #[]
  for (_, bytes, m, df) in image do
    img := img.push addr
    if bytes.size > 0 || df then
      if bytes.size > 0 then mem := mem.push ⟨addr, bytes, m⟩
    else mem := mem.push ⟨addr, ⟨Array.replicate 65536 0⟩, true⟩
    addr := addr + NynStore.Layout.roundUp (max bytes.size 1) 16 + 16
  return ⟨Nmir3.fnDefId name sym, off, fl, layout.size, indirect, img, mem⟩

def evaluate (p : Program) (q : Projection) : Except String (ByteArray × Nat) := do
  if (p.def? q.id).isNone then throw s!"no layer-3 definition {q.id}"
  let addr := 0x70000000
  let mem := if q.indirect then q.mem.push ⟨addr, ⟨Array.replicate q.size 0⟩, true⟩ else q.mem
  let args := if q.indirect then #[addr] else #[]
  let (answer, steps) := Nmir3.evalFn p q.id args mem 0x60000000 q.img [] 200000000
  match answer with
  | .ret word regions =>
    if !q.indirect then
      return (⟨(Array.range q.size).map fun i => (word >>> (8*i)).toUInt8⟩, steps)
    let some r := regions.find? (·.base == addr) | throw "missing result region"
    return (r.data, steps)
  | .failed msg => throw s!"layer 3 failed: {msg}"
  | .request s _ => throw s!"layer 3 made a host request {s}"
  | .outOfFuel => throw "out of fuel"
  | .stuck w => throw s!"stuck: {w}"

end NynStore.Field
