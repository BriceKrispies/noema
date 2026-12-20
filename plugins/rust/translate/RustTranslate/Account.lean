import Lean.Data.Json
import RustTranslate.Reach
/-!
# Local translation accounting for NMRX bodies (WG-7275)

Use the same body rules and context as `coverage`. A translated body produced definitions locally.
Neither their type checking nor the availability of their dependencies follows from this report.
The denominator is the raw export, including instance records not selected by `CV.ofCrate`.
-/
namespace RustTranslate.Account
open RustMir
open Lean (Json toJson)

private def missing (s : String) : Bool :=
  s.trimAscii.isEmpty || s == "?" || s == "<bad string index>" || s == "<invalid utf8>"

/-- Canonicalise before building the world's cross-crate indices, not just before printing. -/
def orderCrates (cs : Array Crate) : Except String (Array Crate) := do
  let mut seen : Std.HashMap String Unit := {}
  let mut entries := #[]
  for c in cs do
    let some name := (c.strings[c.crateName]?).bind String.fromUTF8?
      | throw "account: missing crate identity"
    if missing name then throw "account: missing crate identity"
    if seen.contains name then throw s!"account: duplicate crate identity {name}"
    seen := seen.insert name ()
    entries := entries.push (name, c)
  return (entries.qsort (·.1 < ·.1)).map Prod.snd

private def source (cv : CV) (spans : Array Span) (ix : Nat) : Json := Id.run do
  let some sp := spans[ix]? | return .null
  let some file := cv.strs[sp.file]? | return .null
  if missing file then return .null
  return Json.mkObj [("file", .str file), ("line_lo", toJson sp.lineLo), ("col_lo", toJson sp.colLo),
    ("line_hi", toJson sp.lineHi), ("col_hi", toJson sp.colHi)]

private def names (xs : List String) : Json :=
  let set := xs.foldl (fun (m : Std.HashMap String Unit) n => m.insert n ()) {}
  toJson (set.keys.toArray.qsort (· < ·))

/-- The reach analysis records dispatch candidates. Also retain direct calls without a body,
including associated functions, for which there may be no dispatch candidate. -/
private def externalCalls (t : TCtx) (blocks : List Block) : Except String (List String) := do
  let mut items := []
  for blk in blocks do
    match blk.term.kind with
    | .call _ _ _ _ _ _ res | .tailCall _ _ res =>
      match res with
      | .item d _ | .shim _ d _ | .generic d _ | .virtual_ d _ _ =>
        let some di := t.cv.def? d | throw s!"account: missing callee identity {t.cv.name} def {d}"
        if !t.w.body.contains di.path then items := di.path :: items
      | _ => pure ()
    | _ => pure ()
  return items

private structure Inventory where
  rows : Array (String × Json) := #[]
  paths : Std.HashMap String Unit := {}
  defs : Std.HashMap String Unit := {}
  translated : Nat := 0
  refused : Nat := 0
  unselected : Nat := 0

private def Inventory.add (acc : Inventory) (t : TCtx) (path kind : String) (src : Json)
    (g : Generics) (ls : List Local) (bs : List Block) (o : Out) : Except String Inventory := do
  if acc.paths.contains path then throw s!"account: duplicate body identity {path}"
  let ok := o.refusals.isEmpty
  if ok == o.defs.isEmpty then throw s!"account: inconsistent translation outcome for {path}"
  let mut defs := acc.defs
  for (id, _) in o.defs do
    if defs.contains id then throw s!"account: duplicate emitted definition {id} at {path}"
    defs := defs.insert id ()
  let wants := wantsOf t.w t.cv path g ls bs
  let items ← externalCalls t bs
  let reasons := o.refusals.map fun r => Json.mkObj [("name", .str r.name), ("detail", .str r.detail)]
  let row := Json.mkObj [
    ("crate", .str t.cv.name), ("path", .str path), ("kind", .str kind), ("source", src),
    ("status", .str (if ok then "translated" else "refused")), ("refusals", toJson reasons),
    ("dependencies", names wants.bodies), ("items", names (items ++ wants.items)),
    ("traits", names (wants.traits.map Prod.fst)), ("definitions", names (o.defs.map Prod.fst)),
    ("references", names (o.defs.flatMap fun (_, d) => refsOf d.body))]
  return { acc with
    rows := acc.rows.push (path, row)
    paths := acc.paths.insert path ()
    defs
    translated := acc.translated + (if ok then 1 else 0)
    refused := acc.refused + (if ok then 0 else 1) }

private def accountCrate (acc : Inventory) (w : World) (cv : CV) (c : Crate) : Except String Inventory := do
  let t : TCtx := { w, cv }
  let spans := c.spans.toArray
  let rawDefs := cv.defs.extract 0 c.defs.length
  let tys := c.types.toArray
  for di in rawDefs do
    if missing di.path || missing di.crate then throw s!"account: missing definition identity in {cv.name}"
  let mut inv := acc
  let mut owners : Std.HashMap Nat Body := {}
  for (raw, i) in c.bodies.zipIdx do
    let some di := rawDefs[raw.def_]? | throw s!"account: missing body identity {cv.name} def {raw.def_}"
    if di.crate != cv.name || di.cls != 0 then throw s!"account: nonlocal body identity {di.path} in {cv.name}"
    let some b := cv.bodies[i]? | throw s!"account: missing prepared body {di.path}"
    owners := owners.insert raw.def_ b
    inv ← inv.add t di.path "body" (source cv spans b.span) b.generics b.locals b.blocks (translateBody t b)
  for pb in cv.promoted do
    let some owner := owners.get? pb.owner | throw s!"account: missing promoted owner {cv.name} def {pb.owner}"
    let some path := promotedPath t pb.owner pb.index | throw s!"account: missing promoted identity in {cv.name}"
    -- A promoted record has no item span. Do not attribute its owner's span to the constant.
    inv ← inv.add t path "promoted" .null owner.generics pb.locals pb.blocks (translatePromoted t pb)
  -- CV appends only the selected instances after the ordinary bodies, preserving export order.
  -- Reconstruct each raw key against the original type table, before CV retargets function types.
  let mut i := c.bodies.length
  for ib in c.instances do
    let some _ := rawDefs[ib.def_]? | throw s!"account: missing instance identity {cv.name} def {ib.def_}"
    let key := instKey rawDefs tys cv.consts ib.def_ ib.args
    if key.contains '?' || key.contains "..." then throw s!"account: incomplete instance identity {key}"
    let src := source cv spans ib.span
    if cv.bodyPaths[i]? == some key then
      let some b := cv.bodies[i]? | throw s!"account: missing prepared instance {key}"
      inv ← inv.add t key "instance" src b.generics b.locals b.blocks (translateBody t b)
      i := i + 1
    else
      let out : Out := { refusals := [⟨"account:instance-not-selected", key⟩] }
      inv ← inv.add t key "instance" src ⟨0, [], []⟩ ib.locals ib.blocks out
      inv := { inv with unselected := inv.unselected + 1 }
  if i != cv.bodies.size then throw s!"account: unmatched prepared instances in {cv.name}"
  return inv

/-- Count raw records independently of the prepared world's path maps, which collapse duplicates. -/
def report (cs : Array Crate) (w : World) : Except String Json := do
  if cs.size != w.crates.size then throw "account: crate count mismatch"
  let mut inv : Inventory := {}
  let mut expected := 0
  for (c, cv) in cs.zip w.crates do
    expected := expected + c.bodies.length + c.promoted.length + c.instances.length
    inv ← accountCrate inv w cv c
  if inv.rows.size != expected || inv.paths.size != expected || inv.translated + inv.refused != expected then
    throw s!"account: expected {expected} body records, accounted for {inv.rows.size}"
  let totals := Json.mkObj [("bodies", toJson expected), ("translated", toJson inv.translated),
    ("refused", toJson inv.refused), ("unselected_instances", toJson inv.unselected)]
  return Json.mkObj [("schema", .str "noema.rust.account.v1"), ("scope", .str "local-translation"),
    ("totals", totals), ("rows", .arr ((inv.rows.qsort (·.1 < ·.1)).map Prod.snd))]

end RustTranslate.Account
