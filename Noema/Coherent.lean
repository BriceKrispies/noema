import Noema.Graph.Hash
import Noema.Incr.Index
import Std.Data.HashSet

/-!
# Coherent inventories

A producer records a set of logical identities and their canonical content
ids in the same revision as its products. Clients can check the set without
the producer. Include every relevant input, dependency and compiler product.
The seal is an ordinary typed value, so a canonical export and fresh restore
carry the same check. No seal depends on itself or another seal.

Content ids identify stored objects. Across revisions an unchanged seal
also requires structural equality of each member. Only a producer that has
checked a replacement may change an existing seal. A fresh import establishes
consistency, not the authenticity of a compiler or an external source.
-/
namespace Noema.Coherent

private def sealPrefix := "coherent.seal:"
def sealId (unit : String) : ObjId := sealPrefix ++ unit
private def treeId := "coherent.Inventory"
private def treeTy : Ty := .adt treeId []

def typeObjects : List (ObjId × SemObject) :=
  [(treeId, .type ⟨0, [⟨"Empty", []⟩, ⟨"Member", [.str, .str]⟩,
    ⟨"Join", [treeTy, treeTy]⟩, ⟨"Seal", [.str, treeTy]⟩]⟩)]

-- Balanced even for projects with thousands of members. Keep the dependency
-- direction below the language plugins and the source model.
private def pack (xs : Array DataVal) : DataVal :=
  let rec build (lo n : Nat) (bounded : lo + n ≤ xs.size) : DataVal :=
    match n with
    | 0 => .con treeId 0 []
    | 1 => xs[lo]'(by omega)
    | k + 2 =>
      let m := (k + 2) / 2
      .con treeId 2 [build lo m (by dsimp [m]; omega),
        build (lo + m) (k + 2 - m) (by dsimp [m]; omega)]
    termination_by n
    decreasing_by all_goals omega
  build 0 xs.size (by omega)

/-- Members are sorted by logical identity. Duplicate identities fail validation. -/
def «seal» (unit : String) (members : List (ObjId × SemObject)) : ObjId × SemObject :=
  let ordered := members.toArray.qsort (fun a b => a.1 < b.1)
  let leaves := ordered.map fun (id, o) =>
    DataVal.con treeId 1 [.lit (.str id), .lit (.str (Hash.contentIdOfBA o).hex)]
  (sealId unit, .value ⟨treeTy, .con treeId 3 [.lit (.str unit), pack leaves]⟩)

private def unpack : DataVal → Option (List (ObjId × String))
  | .con t 1 [.lit (.str id), .lit (.str digest)] =>
    if t == treeId then some [(id, digest)] else none
  | .con t 2 [l, r] => do
    guard (t == treeId)
    return (← unpack l) ++ (← unpack r)
  | _ => none

private def members? (id : ObjId) (o : SemObject) : Option (List (ObjId × String)) := do
  let .value v := o | none
  let .con t 3 [.lit (.str unit), tree] := v.val | none
  guard (v.ty == treeTy && t == treeId && !unit.isEmpty && id == sealId unit)
  unpack tree

/-- Read the named inventory. Call `check` first to verify its members. -/
def memberIds (s : Snapshot) (unit : String) : Except String (List ObjId) := do
  let key := sealId unit
  let some obj := s.get? key | throw s!"missing {key}"
  let some members := members? key obj | throw s!"{key}: malformed or empty inventory"
  return members.map Prod.fst

/-- All entries in the inventory namespace, including malformed seals. -/
def isSeal (e : ObjId × SemObject) : Bool := e.1.startsWith sealPrefix

def seals (s : Snapshot) := s.entries.filter isSeal

/-- Validate each seal and all its members against the selected revision. -/
def checkWith (s : Snapshot) (view : { xs // xs = seals s }) : Except String Unit := do
  let inventories := view.val
  if inventories.isEmpty then return ()
  let index := Incr.SnapIndex.of s
  for (key, obj) in inventories do
    for (id, schema) in typeObjects do
      unless index[id]? == some schema do throw s!"{key}: missing or changed {id}"
    let some members := members? key obj | throw s!"{key}: malformed or empty inventory"
    let mut previous := ""
    for (id, digest) in members do
      unless previous < id && !id.startsWith sealPrefix do
        throw s!"{key}: invalid, duplicate or unsorted member {id}"
      previous := id
      let some member := index[id]? | throw s!"{key}: missing {id}"
      unless (Hash.contentIdOfBA member).hex == digest do throw s!"{key}: stale {id}"

def check (s : Snapshot) : Except String Unit := checkWith s ⟨seals s, rfl⟩

/-- After checking the new snapshot, enforce continuity with each existing
seal. Generic transactions may install a complete new inventory, including a
fresh restore, but cannot remove, replace or silently weaken an existing one.
Only a checked producer may replace its own inventory. -/
def deniedWith? (producer : Option String) (base next : Snapshot)
    (view : { xs // xs = seals base }) : Option ObjId := Id.run do
  let inventories := view.val
  if inventories.isEmpty then return none
  let oldIndex := Incr.SnapIndex.of base
  let newIndex := Incr.SnapIndex.of next
  for (key, old) in inventories do
    let some current := newIndex[key]? | return some key
    let same := withPtrEq old current (fun _ => decide (old = current)) (fun h => by simp [h])
    unless same || producer.map sealId == some key do return some key
    let some before := members? key old | return some key
    if same then
      for (id, _) in before do
        let some a := oldIndex[id]? | return some id
        let some b := newIndex[id]? | return some id
        unless withPtrEq a b (fun _ => decide (a = b)) (fun h => by simp [h]) do return some id
    else
      let some after := members? key current | return some key
      let retained := Std.HashSet.ofList (after.map Prod.fst)
      for (id, _) in before do
        if !retained.contains id && newIndex.contains id then return some id
  return none

def denied? (producer : Option String) (base next : Snapshot) : Option ObjId :=
  deniedWith? producer base next ⟨seals base, rfl⟩

end Noema.Coherent
