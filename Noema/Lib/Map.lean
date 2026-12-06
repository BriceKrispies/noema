import Noema.Lib.Str
/-!
# Finite maps keyed by a total order (WG-6259)

`Map κ τ` is a 2-3 tree: every node has two or three children, every leaf (`nil`) sits at the
same depth, so a map of `n` keys has depth at most `log₂ (n + 1)` (`depth_log`).  Keys are
ordered by a comparison `cmp : κ → κ → Cmp` (`OrdCmp`: `cmp a b = .eq ↔ a = b`, the swap law
and transitivity of `.lt`); `Noema.Lib.strCmp` is the order of strings, and the integer order is
`intCmp`.

The operations are the ones of the ingest subset (structural recursion, `match`, `Nat`, `List`,
`Option`), so the same source is translated to kernel objects (`noema-ingest`) and every
`find?` and `insert` is a bounded number of reference-machine steps, one per level plus the
comparisons on the way down.

* `empty : Map κ τ`, `insert cmp t k v`, `find? cmp t k`, `toList t` (entries in key order).
* The reference semantics is the sorted association list: `toList (insert cmp t k v)` is
  `insL cmp (toList t) k v`, where `insL` replaces the value of an equal key or inserts the entry
  in place, and `find?` is a lookup in `toList`.  The theorems are about these Lean definitions;
  the kernel objects are the ingest translation of them.

Theorems (all need `OrdCmp cmp` and a sorted map, which every map built from `empty` by `insert`
is, `insert_sorted`; see `Noema.Lib.MapBalance` and `Noema.Lib.MapSpec`):
`find_insert_self`, `find_insert_other`, `insert_sorted`, `toList_insert`, `find_eq_lookup`,
`insert_depth`, `depth_log`.
-/
namespace Noema.Lib

/-- An entry of a map: a key and its value. -/
inductive Entry (κ τ : Type) where
  | mk : κ → τ → Entry κ τ

def Entry.key {κ τ : Type} : Entry κ τ → κ
  | .mk k _ => k

def Entry.val {κ τ : Type} : Entry κ τ → τ
  | .mk _ v => v

/-- A finite map: a 2-3 tree.  `two a x y b`: key `x` with value `y`, children `a < x < b`;
`three a x y b z w c`: keys `x < z` with values `y`, `w`, children `a < x < b < z < c`. -/
inductive Map (κ τ : Type) where
  | nil : Map κ τ
  | two : Map κ τ → κ → τ → Map κ τ → Map κ τ
  | three : Map κ τ → κ → τ → Map κ τ → κ → τ → Map κ τ → Map κ τ

/-- Result of inserting into a subtree: the subtree grew no taller (`ok`), or it split into two
subtrees of the same depth with a key between them (`up`). -/
inductive Ins (κ τ : Type) where
  | ok : Map κ τ → Ins κ τ
  | up : Map κ τ → κ → τ → Map κ τ → Ins κ τ

/-- Three-way comparison of integer keys. -/
def intCmp (a b : Int) : Cmp :=
  if a < b then .lt else if a = b then .eq else .gt

namespace Map
variable {κ τ : Type}

/-- The empty map. -/
def empty : Map κ τ := .nil

/-- Insertion into a subtree. -/
def ins (cmp : κ → κ → Cmp) : Map κ τ → κ → τ → Ins κ τ
  | .nil, k, v => .up .nil k v .nil
  | .two a x y b, k, v =>
    match cmp k x with
    | .lt =>
      match ins cmp a k v with
      | .ok a' => .ok (.two a' x y b)
      | .up l p q r => .ok (.three l p q r x y b)
    | .eq => .ok (.two a k v b)
    | .gt =>
      match ins cmp b k v with
      | .ok b' => .ok (.two a x y b')
      | .up l p q r => .ok (.three a x y l p q r)
  | .three a x y b z w c, k, v =>
    match cmp k x with
    | .lt =>
      match ins cmp a k v with
      | .ok a' => .ok (.three a' x y b z w c)
      | .up l p q r => .up (.two l p q r) x y (.two b z w c)
    | .eq => .ok (.three a k v b z w c)
    | .gt =>
      match cmp k z with
      | .lt =>
        match ins cmp b k v with
        | .ok b' => .ok (.three a x y b' z w c)
        | .up l p q r => .up (.two a x y l) p q (.two r z w c)
      | .eq => .ok (.three a x y b k v c)
      | .gt =>
        match ins cmp c k v with
        | .ok c' => .ok (.three a x y b z w c')
        | .up l p q r => .up (.two a x y b) z w (.two l p q r)

/-- `insert cmp t k v`: the value of `k` becomes `v`. -/
def insert (cmp : κ → κ → Cmp) (t : Map κ τ) (k : κ) (v : τ) : Map κ τ :=
  match ins cmp t k v with
  | .ok t' => t'
  | .up l p q r => .two l p q r

/-- The value stored under `k`, if any. -/
def find? (cmp : κ → κ → Cmp) : Map κ τ → κ → Option τ
  | .nil, _ => none
  | .two a x y b, k =>
    match cmp k x with
    | .lt => find? cmp a k
    | .eq => some y
    | .gt => find? cmp b k
  | .three a x y b z w c, k =>
    match cmp k x with
    | .lt => find? cmp a k
    | .eq => some y
    | .gt =>
      match cmp k z with
      | .lt => find? cmp b k
      | .eq => some w
      | .gt => find? cmp c k

/-- The entries in key order. -/
def toList : Map κ τ → List (Entry κ τ)
  | .nil => []
  | .two a x y b => toList a ++ (Entry.mk x y :: toList b)
  | .three a x y b z w c => toList a ++ (Entry.mk x y :: (toList b ++ (Entry.mk z w :: toList c)))

/-- Number of keys. -/
def size : Map κ τ → Nat
  | .nil => 0
  | .two a _ _ b => size a + 1 + size b
  | .three a _ _ b _ _ c => size a + 1 + size b + 1 + size c

/-- `Ht t d`: every leaf of `t` is at depth `d`. -/
def Ht : Map κ τ → Nat → Prop
  | .nil, d => d = 0
  | .two a _ _ b, d => ∃ e, d = e + 1 ∧ Ht a e ∧ Ht b e
  | .three a _ _ b _ _ c, d => ∃ e, d = e + 1 ∧ Ht a e ∧ Ht b e ∧ Ht c e

end Map

/-! ## The reference semantics: sorted association lists -/

/-- Insertion into a sorted list of entries. -/
def insL {κ τ : Type} (cmp : κ → κ → Cmp) : List (Entry κ τ) → κ → τ → List (Entry κ τ)
  | [], k, v => [Entry.mk k v]
  | e :: es, k, v =>
    match cmp k e.key with
    | .lt => Entry.mk k v :: e :: es
    | .eq => Entry.mk k v :: es
    | .gt => e :: insL cmp es k v

/-- Lookup in a list of entries. -/
def lookupL {κ τ : Type} (cmp : κ → κ → Cmp) : List (Entry κ τ) → κ → Option τ
  | [], _ => none
  | e :: es, k =>
    match cmp k e.key with
    | .eq => some e.val
    | _ => lookupL cmp es k

/-- The order laws the maps need. -/
structure OrdCmp {κ : Type} (cmp : κ → κ → Cmp) : Prop where
  eq_iff : ∀ a b, cmp a b = .eq ↔ a = b
  swap : ∀ a b, cmp a b = .gt ↔ cmp b a = .lt
  trans : ∀ a b c, cmp a b = .lt → cmp b c = .lt → cmp a c = .lt

end Noema.Lib
