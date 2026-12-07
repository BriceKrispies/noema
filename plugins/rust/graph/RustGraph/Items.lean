import RustGraph.Edges
/-!
# A crate as graph items, and back (WG-6446)

`crateItems` turns a decoded NMRX crate into one `Item` per body, ADT, impl, trait and type alias (each with its own
tables, its location and its edges); `rebuild` turns the items back into the crate's bytes by interning in the
exporter's order.  The check `noema-rust-graph check` is `rebuild (crateItems c) = blob`.
-/
namespace RustGraph
open Noema RustMir

/-- One graph item, before it is a store object.  `kind`: 0 body, 1 ADT, 2 impl, 3 trait, 4 type alias. -/
structure Item where
  key : String
  kind : Nat
  info : Info
  tabs : DataVal
  record : DataVal
  loc : Option LocSpan
  edges : Edges

def Item.toD (i : Item) : DataVal :=
  .con tItem i.kind [i.info.toD, i.tabs, i.record, i.edges.toD]

def stubD (i : Info) : DataVal := .con tItem 5 [i.toD]

/-- The crate's members, by unique path, in the order of the blob. -/
structure Members where
  bodies : Array String := #[]
  adts : Array String := #[]
  impls : Array String := #[]
  traits : Array String := #[]
  aliases : Array String := #[]
  foreign : Array String := #[]

/-- Per def of the crate: its key and what is known of it.  A def is local (class 0) only in its own crate;
stored, its class is that of every other crate (1). -/
def defInfos (c : RustMir.Crate) (ctx : Ctx) : Array (String × Info) :=
  let foreignSet : Std.HashSet Nat := c.foreign.foldl (fun s i => s.insert i) {}
  (c.defs.toArray.mapIdx fun i d =>
    (ctx.keys.getD i "",
     ({ kind := d.kind.val, cls := if d.cls.val == 0 then 1 else d.cls.val,
        crate := ctx.strs.getD d.crate ByteArray.empty, display := ctx.strs.getD d.display ByteArray.empty,
        foreign := foreignSet.contains i } : Info)))

def mkItem (ctx : Ctx) (infos : Array (String × Info)) (kindOf : String → Nat) (kind : Nat) (defIdx : Nat)
    (sp : Spec) (r0 : DataVal) : Item :=
  let l := localize ctx sp r0
  let (key, info) := infos.getD defIdx ("", ⟨0, 0, ByteArray.empty, ByteArray.empty, false⟩)
  { key, kind, info, tabs := l.st.tabsD, record := l.record, loc := l.st.loc,
    edges := edgesOf kind key kindOf l.record l.st }

/-- Every item of the crate, and the members in blob order. -/
def crateItems (c : RustMir.Crate) : Array Item × Members × Array (String × Info) := Id.run do
  let t := c.tables
  let ctx := Ctx.ofTables t
  let infos := defInfos c ctx
  let kindMap : Std.HashMap String Nat := infos.foldl (fun m (k, i) => m.insert k i.kind) {}
  let kindOf (k : String) : Nat := kindMap.getD k 0
  let mut items : Array Item := #[]
  let mut mem : Members := {}
  for b in c.bodies do
    let it := mkItem ctx infos kindOf 0 b.def_ .node b.toD
    items := items.push it
    mem := { mem with bodies := mem.bodies.push it.key }
  for a in c.adts do
    let it := mkItem ctx infos kindOf 1 a.def_ .node a.toD
    items := items.push it
    mem := { mem with adts := mem.adts.push it.key }
  for i in c.impls do
    let it := mkItem ctx infos kindOf 2 i.def_ .node i.toD
    items := items.push it
    mem := { mem with impls := mem.impls.push it.key }
  for tr in c.traits do
    let it := mkItem ctx infos kindOf 3 tr.def_ .node tr.toD
    items := items.push it
    mem := { mem with traits := mem.traits.push it.key }
  for (d, ty) in c.aliases do
    let it := mkItem ctx infos kindOf 4 d (.pair (.ix .kDef) (.ix .kTy)) (pairD' (nD d) (nD ty))
    items := items.push it
    mem := { mem with aliases := mem.aliases.push it.key }
  for d in c.foreign do
    mem := { mem with foreign := mem.foreign.push (ctx.keys.getD d "") }
  return (items, mem, infos)

/-! ## Back to the blob -/

/-- The crate's header and members: what `rebuild` needs besides the items. -/
structure Header where
  name : ByteArray
  type : ByteArray
  edition : ByteArray
  overflow : Bool

/-- The decoded parts of an item object. -/
structure Stored where
  kind : Nat
  info : Info
  tabs : Array (Array DataVal)
  record : DataVal

def Stored.ofD : DataVal → Option Stored
  | .con t k [i, tb, r, _] => if t == tItem && k ≤ 4 then do some ⟨k, ← Info.ofD i, ← tabsOf tb, r⟩ else none
  | _ => none

def specOf : Nat → Spec
  | 4 => .pair (.ix .kDef) (.ix .kTy)
  | _ => .node

/-- The crate's records in the crate's numbering, as the exporter wrote them. -/
structure Rebuilt where
  err : Option String := none
  bodies : Array RustMir.Body := #[]
  adts : Array RustMir.AdtDef := #[]
  impls : Array RustMir.ImplDef := #[]
  traits : Array RustMir.TraitDef := #[]
  aliases : Array (Nat × Nat) := #[]
  foreign : Array Nat := #[]
  cn : Nat := 0
  ct : Nat := 0
  ed : Nat := 0

def rebuildM (h : Header) (m : Members) (item : String → Option DataVal) (loc : String → Option LocSpan)
    (infoOf : String → Option Info) : StateM GState Rebuilt := do
  let crate := utf8 h.name
  let mut r : Rebuilt := {}
  let step (key : String) (want : Nat) : StateM GState (Option DataVal) := do
    match item key >>= Stored.ofD with
    | none => pure none
    | some s =>
      if s.kind != want then pure none else
      let cx : GCtx := { crate, tabs := s.tabs, info := fun k => if k == key then some s.info else infoOf k }
      let out ← globalize cx (specOf want) (loc key) s.record
      pure (some out)
  for key in m.bodies do
    match ← step key 0 with
    | some d => match Body.ofD d with
      | some b => r := { r with bodies := r.bodies.push b }
      | none => r := { r with err := r.err <|> some s!"{key}: not a body" }
    | none => r := { r with err := r.err <|> some s!"{key}: no body item" }
  for key in m.adts do
    match ← step key 1 with
    | some d => match AdtDef.ofD d with
      | some b => r := { r with adts := r.adts.push b }
      | none => r := { r with err := r.err <|> some s!"{key}: not an ADT" }
    | none => r := { r with err := r.err <|> some s!"{key}: no ADT item" }
  for key in m.impls do
    match ← step key 2 with
    | some d => match ImplDef.ofD d with
      | some b => r := { r with impls := r.impls.push b }
      | none => r := { r with err := r.err <|> some s!"{key}: not an impl" }
    | none => r := { r with err := r.err <|> some s!"{key}: no impl item" }
  for key in m.traits do
    match ← step key 3 with
    | some d => match TraitDef.ofD d with
      | some b => r := { r with traits := r.traits.push b }
      | none => r := { r with err := r.err <|> some s!"{key}: not a trait" }
    | none => r := { r with err := r.err <|> some s!"{key}: no trait item" }
  for key in m.aliases do
    match ← step key 4 with
    | some d => match pairOf nOf nOf d with
      | some p => r := { r with aliases := r.aliases.push p }
      | none => r := { r with err := r.err <|> some s!"{key}: not an alias" }
    | none => r := { r with err := r.err <|> some s!"{key}: no alias item" }
  for key in m.foreign do
    match infoOf key with
    | some i =>
      let d ← gdefOf crate i key
      r := { r with foreign := r.foreign.push d }
    | none => r := { r with err := r.err <|> some s!"{key}: no def record" }
  let cn ← gstr h.name
  let ct ← gstr h.type
  let ed ← gstr h.edition
  return { r with cn, ct, ed }

/-- Write the crate back as an NMRX blob.  `item` and `loc` read the stored objects; `infoOf` is any def's record. -/
def rebuild (h : Header) (m : Members) (item : String → Option DataVal) (loc : String → Option LocSpan)
    (infoOf : String → Option Info) : Except String ByteArray := do
  let (r, g) := (rebuildM h m item loc infoOf).run {}
  if let some e := r.err then throw e
  let spans ← (g.tabs.getD 0 {}).ents.toList.mapM fun d => (Span.ofD d).elim (.error "span") .ok
  let defs ← (g.tabs.getD 1 {}).ents.toList.mapM fun d => (DefRef.ofD d).elim (.error "def") .ok
  let tys ← (g.tabs.getD 2 {}).ents.toList.mapM fun d => (Ty.ofD d).elim (.error "ty") .ok
  let consts ← (g.tabs.getD 3 {}).ents.toList.mapM fun d => (Const.ofD d).elim (.error "const") .ok
  let allocs ← (g.tabs.getD 4 {}).ents.toList.mapM fun d => (Alloc.ofD d).elim (.error "alloc") .ok
  let c : RustMir.Crate :=
    ⟨r.cn, r.ct, r.ed, h.overflow, g.strEnts.toList, spans, defs, tys, consts, allocs, r.adts.toList,
      r.impls.toList, r.traits.toList, r.aliases.toList, r.foreign.toList, r.bodies.toList⟩
  return RustMir.encode c

end RustGraph
