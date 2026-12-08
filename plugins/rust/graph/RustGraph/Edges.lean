import RustGraph.Local
import Std.Data.HashSet
/-!
# The edges of an item (WG-6446)

Edges are derived from an item's record: they name other items by unique path, and are stored in the item next to
the record (`rust.g.Edges`), so a query of one item needs nothing else.  `rust.g.in:<key>` is the same edges read the
other way round (`RustGraph.Index`).

* `calls`: one per (callee, resolution, slot): the callee a call terminator names, how rustc resolved it
  (1 item, 2 virtual, 3 generic, 4 intrinsic, 5 shim), the vtable slot of a virtual call (the shim code for a shim),
  and the number of call sites.  A virtual call is the vtable-entry edge: callee is the trait method, slot its place.
* `types`: every type-like def (struct, enum, union, trait, alias, foreign or associated or opaque type) the
  item's types, generics and constants mention.
* `refs`: every other def the item mentions without calling it (functions taken as values, constants, statics,
  closures, constructors).
* `fields`: (ADT or closure, variant, field index, accesses): a field projection of a place whose type is that ADT.
* `ctors`: (ADT, variant, constructions): an aggregate of that ADT.
* `traits`: the trait an impl implements; `selfTys`: the type-like defs of an impl's self type;
  `implItems`: an impl's associated items with the trait item each implements; `traitItems`: a trait's items.
-/
namespace RustGraph
open Noema RustMir

structure Edges where
  calls : Array (String × Nat × Nat × Nat) := #[]
  types : Array String := #[]
  refs : Array String := #[]
  fields : Array (String × Nat × Nat × Nat) := #[]
  ctors : Array (String × Nat × Nat) := #[]
  traits : Array String := #[]
  selfTys : Array String := #[]
  implItems : Array (String × Option String) := #[]
  traitItems : Array String := #[]

def Edges.toD (e : Edges) : DataVal :=
  gcon "Edges" 0
    [lstD (e.calls.toList.map fun (t, r, s, n) => gcon "CallEdge" 0 [strD t, nD r, nD s, nD n]),
     lstS e.types.toList, lstS e.refs.toList,
     lstD (e.fields.toList.map fun (a, v, f, n) => gcon "FieldEdge" 0 [strD a, nD v, nD f, nD n]),
     lstD (e.ctors.toList.map fun (a, v, n) => gcon "CtorEdge" 0 [strD a, nD v, nD n]),
     lstS e.traits.toList, lstS e.selfTys.toList,
     lstD (e.implItems.toList.map fun (i, t) => gcon "ImplItemEdge" 0 [strD i, optD' (t.map strD)]),
     lstS e.traitItems.toList]

def Edges.ofD : DataVal → Option Edges
  | .con _ 0 [c, ty, rf, f, ct, tr, st, ii, ti] => do
    let call : DataVal → Option (String × Nat × Nat × Nat) := fun
      | .con _ 0 [t, r, s, n] => do some (← strOf t, ← nOf r, ← nOf s, ← nOf n)
      | _ => none
    let field : DataVal → Option (String × Nat × Nat × Nat) := fun
      | .con _ 0 [a, v, f, n] => do some (← strOf a, ← nOf v, ← nOf f, ← nOf n)
      | _ => none
    let ctor : DataVal → Option (String × Nat × Nat) := fun
      | .con _ 0 [a, v, n] => do some (← strOf a, ← nOf v, ← nOf n)
      | _ => none
    let impl : DataVal → Option (String × Option String) := fun
      | .con _ 0 [i, t] => do some (← strOf i, ← optOf strOf t)
      | _ => none
    some ⟨(← lstOf call c).toArray, (← lstOf strOf ty).toArray, (← lstOf strOf rf).toArray,
      (← lstOf field f).toArray, (← lstOf ctor ct).toArray, (← lstOf strOf tr).toArray,
      (← lstOf strOf st).toArray, (← lstOf impl ii).toArray, (← lstOf strOf ti).toArray⟩
  | _ => none

/-! ## Scanning a record -/

structure EAcc where
  calls : Std.HashMap (String × Nat × Nat) Nat := {}
  fields : Std.HashMap (String × Nat × Nat) Nat := {}
  ctors : Std.HashMap (String × Nat) Nat := {}

structure ScanCtx where
  keys : Array String
  tys : Array DataVal
  locals : Array Nat

/-- The type a `Deref` of `t` reaches. -/
def derefTy (cx : ScanCtx) (t : Nat) : Option Nat :=
  match cx.tys[t]? with
  | some (.con _ 12 [_, x]) => nOf x
  | some (.con _ 11 [_, x]) => nOf x
  | some (.con _ 5 [d, args]) =>
    -- `Box<T, A>`: the first type argument
    if (cx.keys[(nOf d).getD 0]?.getD "") == "alloc::boxed::Box" then
      match args with
      | .con _ 1 [.con _ 1 [x], _] => nOf x
      | _ => none
    else none
  | _ => none

def elemTy (cx : ScanCtx) (t : Nat) : Option Nat :=
  match cx.tys[t]? with
  | some (.con _ 8 [x, _]) => nOf x
  | some (.con _ 10 [x]) => nOf x
  | _ => none

def bump {α : Type} [BEq α] [Hashable α] (m : Std.HashMap α Nat) (k : α) : Std.HashMap α Nat :=
  m.insert k (m.getD k 0 + 1)

/-- The field accesses of one place. -/
def placeFields (cx : ScanCtx) (loc : Nat) (projs : List DataVal) (acc : EAcc) : EAcc := Id.run do
  let mut cur : Option Nat := cx.locals[loc]?
  let mut variant := 0
  let mut acc := acc
  for p in projs do
    match p with
    | .con _ 0 [] => cur := cur.bind (derefTy cx); variant := 0
    | .con _ 1 [i, t] =>
      let idx := (nOf i).getD 0
      match cur.bind (fun c => cx.tys[c]?) with
      | some (.con _ 5 [d, _]) =>
        acc := { acc with fields := bump acc.fields (cx.keys[(nOf d).getD 0]?.getD "", variant, idx) }
      | some (.con _ 17 [d, _]) =>
        acc := { acc with fields := bump acc.fields (cx.keys[(nOf d).getD 0]?.getD "", 0, idx) }
      | _ => pure ()
      cur := nOf t
      variant := 0
    | .con _ 2 _ => cur := cur.bind (elemTy cx); variant := 0
    | .con _ 3 _ => cur := cur.bind (elemTy cx); variant := 0
    | .con _ 4 _ => pure ()
    | .con _ 5 [v] => variant := (nOf v).getD 0
    | .con _ 6 [t] => cur := nOf t
    | .con _ 7 [t] => cur := nOf t
    | _ => pure ()
  return acc

/-- Every call resolution, field access and construction inside `d`. -/
def scanF (cx : ScanCtx) : Nat → DataVal → EAcc → EAcc
  | 0, _, acc => acc
  | _, .lit _, acc => acc
  | fuel + 1, .con t k args, acc =>
    if t == "rust.mir.Resolution" then
      let key (i : DataVal) : String := cx.keys[(nOf i).getD 0]?.getD ""
      match k, args with
      | 1, [d, _] => { acc with calls := bump acc.calls (key d, 1, 0) }
      | 2, [d, slot, _] => { acc with calls := bump acc.calls (key d, 2, (nOf slot).getD 0) }
      | 3, [d, _] => { acc with calls := bump acc.calls (key d, 3, 0) }
      | 4, [d, _] => { acc with calls := bump acc.calls (key d, 4, 0) }
      | 5, [sh, d, _] => { acc with calls := bump acc.calls (key d, 5, (nOf sh).getD 0) }
      | _, _ => acc
    else if t == "rust.mir.Place" then
      match args with
      | [l, projs] =>
        match lstOf some projs with
        | some ps => placeFields cx ((nOf l).getD 0) ps acc
        | none => acc
      | _ => acc
    else if t == "rust.mir.AggKind" && k == 2 then
      match args with
      | d :: v :: _ => { acc with ctors := bump acc.ctors (cx.keys[(nOf d).getD 0]?.getD "", (nOf v).getD 0) }
      | _ => acc
    else args.foldl (fun a x => scanF cx fuel x a) acc

/-! ## Defs mentioned by a type -/

structure MAcc where
  defs : Array Nat := #[]
  seenTy : Std.HashSet Nat := {}
  seenConst : Std.HashSet Nat := {}

def mentionF (st : LState) : Nat → IxK → Nat → StateM MAcc Nat
  | 0, _, n => pure n
  | fuel + 1, k, n => do
    match k with
    | .kDef => modify fun a => { a with defs := a.defs.push n }
    | .kTy =>
      unless (← StateT.get).seenTy.contains n do
        modify fun a => { a with seenTy := a.seenTy.insert n }
        discard <| walk (mentionF st fuel) bigFuel .node ((st.ents 3).getD n default)
    | .kConst =>
      unless (← StateT.get).seenConst.contains n do
        modify fun a => { a with seenConst := a.seenConst.insert n }
        discard <| walk (mentionF st fuel) bigFuel .node ((st.ents 4).getD n default)
    | _ => pure ()
    pure n

def mentioned (st : LState) (tyIdx : Nat) : Array Nat :=
  let (_, a) := (mentionF st 100000 .kTy tyIdx).run {}
  a.defs

/-- The def an item's uses are not about: a promoted body is of its owner, an instance of its generic item, an ADT
projection record of its ADT. -/
def ownKey (kind : Nat) (key : String) : String :=
  if kind == 6 then (key.splitOn "::{promoted#").headD key
  else if kind == 8 then (key.splitOn "::{instance#").headD key
  else if kind == 9 then (key.splitOn "::{adtproj#").headD key else key

def sortStrs (a : Array String) : Array String := a.qsort (· < ·)

def dedup (a : Array String) : Array String :=
  (sortStrs a).foldl (fun acc s => if acc.back? == some s then acc else acc.push s) #[]

def tuple4lt (a b : String × Nat × Nat × Nat) : Bool :=
  a.1 < b.1 || (a.1 == b.1 && (a.2.1 < b.2.1 || (a.2.1 == b.2.1 && (a.2.2.1 < b.2.2.1 ||
    (a.2.2.1 == b.2.2.1 && a.2.2.2 < b.2.2.2)))))

/-- The edges of an item.  `kindOf` is the def kind of a key; `rec` is the record (local numbering) and `st` its
tables. -/
def edgesOf (kind : Nat) (own : String) (kindOf : String → Nat) (rec : DataVal) (st : LState) : Edges := Id.run do
  let keys : Array String := (st.ents 2).map fun d => (strOf d).getD ""
  let tys := st.ents 3
  let mut e : Edges := {}
  -- the locals' types, for field accesses
  let locals : Array Nat :=
    match kind, rec with
    | 0, .con _ 0 [_, _, _, _, _, _, ls, _, _] =>
      ((lstOf (fun l => match l with | .con _ 0 [t, _, _] => nOf t | _ => none) ls).getD []).toArray
    | 6, .con _ 0 [_, _, _, ls, _, _] =>
      ((lstOf (fun l => match l with | .con _ 0 [t, _, _] => nOf t | _ => none) ls).getD []).toArray
    | 8, .con _ 0 [_, _, _, _, _, ls, _, _] =>
      ((lstOf (fun l => match l with | .con _ 0 [t, _, _] => nOf t | _ => none) ls).getD []).toArray
    | _, _ => #[]
  if kind == 7 then return e
  if kind == 0 || kind == 6 || kind == 8 then
    let acc := scanF ⟨keys, tys, locals⟩ bigFuel rec {}
    let callsA : Array (String × Nat × Nat × Nat) := acc.calls.toList.toArray.map (fun p => (p.1.1, p.1.2.1, p.1.2.2, p.2))
    let fieldsA : Array (String × Nat × Nat × Nat) := acc.fields.toList.toArray.map (fun p => (p.1.1, p.1.2.1, p.1.2.2, p.2))
    let ctorsA : Array (String × Nat × Nat) := acc.ctors.toList.toArray.map (fun p => (p.1.1, p.1.2, p.2))
    let ctorLt (x y : String × Nat × Nat) : Bool := x.1 < y.1 || (x.1 == y.1 && x.2.1 < y.2.1)
    e := { e with calls := callsA.qsort tuple4lt, fields := fieldsA.qsort tuple4lt, ctors := ctorsA.qsort ctorLt }
  let called : Std.HashSet String := e.calls.foldl (fun s c => s.insert c.1) {}
  let mut tyKeys : Array String := #[]
  let mut refKeys : Array String := #[]
  for k in keys do
    if k != own && !called.contains k then
      if isTypeKind (kindOf k) then tyKeys := tyKeys.push k else refKeys := refKeys.push k
  e := { e with types := dedup tyKeys, refs := dedup refKeys }
  match kind, rec with
  | 2, .con _ 0 [_, _, selfTy, tr, items] =>
    let trKeys : Array String :=
      match optOf some tr with
      | some (some (.con _ 0 (d :: _))) => #[keys.getD ((nOf d).getD 0) ""]
      | _ => #[]
    let selfKeys := ((mentioned st ((nOf selfTy).getD 0)).map fun i => keys.getD i "").filter (isTypeKind ∘ kindOf)
    let its : List (String × Option String) :=
      ((lstOf (fun it => match it with
        | .con _ 0 [d, td, _] => do
          let di ← nOf d
          let tdi ← optOf nOf td
          some (keys.getD di "", tdi.map fun i => keys.getD i "")
        | _ => none) items).getD [])
    e := { e with traits := trKeys, selfTys := dedup selfKeys, implItems := its.toArray }
  | 3, .con _ 0 [_, _, _, _, _, items] =>
    let its := (lstOf (fun it => match it with
      | .con _ 0 [d, _] => do some (keys.getD (← nOf d) "")
      | _ => none) items).getD []
    e := { e with traitItems := its.toArray }
  | _, _ => pure ()
  return e

end RustGraph
