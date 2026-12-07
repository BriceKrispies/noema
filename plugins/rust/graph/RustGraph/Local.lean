import RustGraph.Model
import Noema.Graph.FastBytes
import Std.Data.HashMap
/-!
# An item with its own numbering, and back (WG-6446)

An NMRX crate numbers its types, defs, spans and strings once, for the whole crate, in order of first use.  A graph
item must not depend on that numbering: another function's edit would renumber everything after it.  So an item
is stored with tables of its own (`Tabs`): the strings, spans, defs, types, consts and allocs *it* uses, numbered
in the order it first uses them.  A def is named by its unique path (never by index); a span is stored relative to
the first line of the item's own span (the item's absolute location is its `Loc` object), so moving a function
up or down a file does not change it.

`localize` takes a record of the crate (a body, an ADT, ...) and the crate's global tables and produces the record
and `Tabs`; `globalize` is the inverse, interning in the order the exporter did, so that the crate's tables come
back identical.  Both are the same `walk` (`RustGraph.Walk`) over the same index positions.
-/
namespace RustGraph
open Noema RustMir

/-- A crate's global tables, as the model's values. -/
structure Ctx where
  strs : Array ByteArray
  spans : Array RustMir.Span
  defs : Array RustMir.DefRef
  tys : Array DataVal
  consts : Array DataVal
  allocs : Array DataVal
  /-- the unique path of every def of the table -/
  keys : Array String
  crate : String

def Ctx.ofTables (t : RustMir.Tables) : Ctx :=
  let strs := t.strings.toArray
  let keyOf (d : RustMir.DefRef) : String := utf8 (strs.getD d.path ByteArray.empty)
  { strs, spans := t.spans.toArray, defs := t.defs.toArray, tys := (t.types.map Ty.toD).toArray,
    consts := (t.consts.map Const.toD).toArray, allocs := (t.allocs.map Alloc.toD).toArray,
    keys := (t.defs.map keyOf).toArray, crate := t.name }

/-- An item's location in the source: the file and the span of its definition (lines from 1, columns from 0). -/
structure LocSpan where
  file : ByteArray
  lineLo : Nat
  colLo : Nat
  lineHi : Nat
  colHi : Nat

/-! ## Global to local -/

structure LTab where
  map : Std.HashMap Nat Nat := {}
  ents : Array DataVal := #[]

/-- The tables of the item: strings, spans, defs, types, consts, allocs (in that order). -/
structure LState where
  tabs : Array LTab := Array.replicate 6 {}
  base : Int := 0
  loc : Option LocSpan := none

def tabIx : IxK → Nat
  | .kStr => 0 | .kSpan => 1 | .kItemSpan => 1 | .kDef => 2 | .kTy => 3 | .kConst => 4 | .kAlloc => 5

def lintern (t : Nat) (n : Nat) (mk : StateM LState DataVal) : StateM LState Nat := do
  match ((← StateT.get).tabs.getD t {}).map[n]? with
  | some i => pure i
  | none =>
    let e ← mk
    modifyGet fun s =>
      let i := (s.tabs.getD t {}).ents.size
      (i, { s with tabs := s.tabs.modify t fun tb => { map := tb.map.insert n i, ents := tb.ents.push e } })

def bigFuel : Nat := 100000000

/-- Global index to the item's own, interning what the index names (children first). -/
def lmapF (ctx : Ctx) : Nat → IxK → Nat → StateM LState Nat
  | 0, _, n => pure n
  | fuel + 1, k, n =>
    match k with
    | .kStr => lintern 0 n (pure (bytesD (ctx.strs.getD n ByteArray.empty)))
    | .kDef => lintern 2 n (pure (strD (ctx.keys.getD n "")))
    | .kSpan => lintern 1 n (do
        match ctx.spans[n]? with
        | none => pure (gcon "Span" 0 [nD 0, nD 0, nD 0, nD 0, nD 0])
        | some sp =>
          let fi ← lmapF ctx fuel .kStr sp.file
          let base := (← StateT.get).base
          pure (gcon "Span" 0 [nD fi, intD (Int.ofNat sp.lineLo - base), nD sp.colLo,
            intD (Int.ofNat sp.lineHi - base), nD sp.colHi]))
    | .kItemSpan => do
        match ctx.spans[n]? with
        | none => pure 0
        | some sp =>
          let l : LocSpan := ⟨ctx.strs.getD sp.file ByteArray.empty, sp.lineLo, sp.colLo, sp.lineHi, sp.colHi⟩
          modify fun s => { s with base := Int.ofNat sp.lineLo, loc := some l }
          pure 0
    | .kTy => lintern 3 n (walk (lmapF ctx fuel) bigFuel .node (ctx.tys.getD n default))
    | .kConst => lintern 4 n (walk (lmapF ctx fuel) bigFuel .node (ctx.consts.getD n default))
    | .kAlloc => lintern 5 n (walk (lmapF ctx fuel) bigFuel .node (ctx.allocs.getD n default))

def LState.ents (s : LState) (t : Nat) : Array DataVal := (s.tabs.getD t {}).ents

/-- `Tabs` as a value. -/
def LState.tabsD (s : LState) : DataVal :=
  gcon "Tabs" 0 [lstD (s.ents 0).toList, lstD (s.ents 1).toList, lstD (s.ents 2).toList, lstD (s.ents 3).toList,
    lstD (s.ents 4).toList, lstD (s.ents 5).toList]

/-- An item's record with its own numbering, its tables and its location. -/
structure Local where
  record : DataVal
  st : LState

def localize (ctx : Ctx) (sp : Spec) (r0 : DataVal) : Local :=
  let (r, s) := (walk (lmapF ctx 100000) bigFuel sp r0).run {}
  ⟨r, s⟩

/-! ## Local to global -/

structure GTab where
  map : Std.HashMap ByteArray Nat := {}
  ents : Array DataVal := #[]

/-- The crate's tables (strings; then spans, defs, types, consts, allocs) and the item's memos of local to global. -/
structure GState where
  strs : Std.HashMap ByteArray Nat := {}
  strEnts : Array ByteArray := #[]
  tabs : Array GTab := Array.replicate 5 {}
  memo : Array (Std.HashMap Nat Nat) := Array.replicate 6 {}
  base : Int := 0
  loc : Option LocSpan := none

def GState.resetItem (s : GState) : GState :=
  { s with memo := Array.replicate 6 {}, base := 0, loc := none }

def gstr (b : ByteArray) : StateM GState Nat :=
  modifyGet fun s =>
    match s.strs[b]? with
    | some i => (i, s)
    | none =>
      let i := s.strEnts.size
      (i, { s with strs := s.strs.insert b i, strEnts := s.strEnts.push b })

/-- Intern an entry of crate table `t` (0 spans, 1 defs, 2 types, 3 consts, 4 allocs) by its encoding. -/
def gintern (t : Nat) (e : DataVal) : StateM GState Nat :=
  let key := Noema.Fast.encodeBA e ByteArray.empty
  modifyGet fun s =>
    match (s.tabs.getD t {}).map[key]? with
    | some i => (i, s)
    | none =>
      let i := (s.tabs.getD t {}).ents.size
      (i, { s with tabs := s.tabs.modify t fun tb => { map := tb.map.insert key i, ents := tb.ents.push e } })

/-- What the item's tables hold, and how to find a def's record. -/
structure GCtx where
  crate : String
  tabs : Array (Array DataVal)  -- strs, spans, defs, tys, consts, allocs (local entries)
  info : String → Option Info

def gmemo (m : Nat) (n : Nat) (mk : StateM GState Nat) : StateM GState Nat := do
  match ((← StateT.get).memo.getD m {})[n]? with
  | some i => pure i
  | none =>
    let g ← mk
    modify fun s => { s with memo := s.memo.modify m fun h => h.insert n g }
    pure g

def natI (d : DataVal) : Nat := (nOf d).getD 0

/-- A def of the crate: its strings, then its entry. -/
def gdefOf (crate : String) (i : Info) (key : String) : StateM GState Nat := do
  let c ← gstr i.crate
  let p ← gstr key.toUTF8
  let d ← gstr i.display
  let cls := if utf8 i.crate == crate then 0 else i.cls
  gintern 1 (con "DefRef" 0 [nD i.kind, nD cls, nD c, nD p, nD d])

/-- Local index to the crate's, interning in the exporter's order (children first; a def's strings before it). -/
def gmapF (cx : GCtx) : Nat → IxK → Nat → StateM GState Nat
  | 0, _, n => pure n
  | fuel + 1, k, n =>
    let ent (i : Nat) : DataVal := ((cx.tabs.getD i #[]).getD n default)
    match k with
    | .kStr => gmemo 0 n (gstr ((bytesOf (ent 0)).getD ByteArray.empty))
    | .kDef => gmemo 2 n (do
        let key := (match ent 2 with | .lit (.str k) => k | _ => "")
        match cx.info key with
        | none => pure 0
        | some i => gdefOf cx.crate i key)
    | .kSpan => gmemo 1 n (do
        match ent 1 with
        | .con _ _ [fi, lo, cl, hi, ch] =>
          let f ← gmapF cx fuel .kStr (natI fi)
          let base := (← StateT.get).base
          let l1 := ((intOf lo).getD 0) + base
          let l2 := ((intOf hi).getD 0) + base
          gintern 0 (con "Span" 0 [nD f, nD l1.toNat, cl, nD l2.toNat, ch])
        | _ => pure 0)
    | .kItemSpan => do
        match (← StateT.get).loc with
        | none => pure 0
        | some l =>
          let f ← gstr l.file
          modify fun s => { s with base := Int.ofNat l.lineLo }
          gintern 0 (con "Span" 0 [nD f, nD l.lineLo, nD l.colLo, nD l.lineHi, nD l.colHi])
    | .kTy => gmemo 3 n (do
        let e' ← walk (gmapF cx fuel) bigFuel .node (ent 3)
        gintern 2 e')
    | .kConst => gmemo 4 n (do
        let e' ← walk (gmapF cx fuel) bigFuel .node (ent 4)
        gintern 3 e')
    | .kAlloc => gmemo 5 n (do
        let e' ← walk (gmapF cx fuel) bigFuel .node (ent 5)
        gintern 4 e')

/-- The local entries of a `Tabs` value, in the order `GCtx.tabs` expects. -/
def tabsOf : DataVal → Option (Array (Array DataVal))
  | .con _ 0 [a, b, c, d, e, f] => do
    let l (x : DataVal) : Option (Array DataVal) := (lstOf some x).map List.toArray
    some #[← l a, ← l b, ← l c, ← l d, ← l e, ← l f]
  | _ => none

/-- Write an item's record back in the crate's numbering. -/
def globalize (cx : GCtx) (sp : Spec) (loc : Option LocSpan) (r0 : DataVal) : StateM GState DataVal := do
  modify fun s => { s.resetItem with loc := loc }
  walk (gmapF cx 100000) bigFuel sp r0

end RustGraph
