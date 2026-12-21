import Noema.Lib.Stdlib.Derive
/-!
# The standard library: ordering, options, results, tuples, arrays, maps and sets (WG-6706)

Types (ordinary algebraic types; a tuple and a map are values like any other):

| id | declaration |
|---|---|
| `std.Ordering` | `Lt \| Eq \| Gt` |
| `std.Option(A)` | `None \| Some(A)` |
| `std.Result(A, E)` | `Ok(A) \| Err(E)` |
| `std.Tuple2(A, B)` .. `std.Tuple8(..)` | `Mk(A, B, ..)` |
| `std.Map(K, V)` | `Mk(array(std.Tuple2(K, V)))`: the entries, strictly increasing by key |
| `std.Set(K)` | `Mk(array(K))`: the elements, strictly increasing |

A map or a set is an array kept sorted by a comparator (`K -> K -> std.Ordering`) that every operation takes as its
first argument, so iteration (`entries`, `keys`, `values`, `elements`) is in increasing key order on every target and
two maps with the same entries are the same value. Lookup is a binary search (`std.array.bsearch`); an insertion
moves the entries after the new one up by one place and a removal copies the entries (both in place when the array
is not shared, on the targets that do so); `of_entries` and `std.set.of_array` sort once (`O(n log n)`), and so give
the map or set inserting one by one gives for a comparator that is a total order.
The operations keep the order when every map they are given was built by them (`std.map.empty`, `insert`,
`of_entries`, ...); a `Mk` built by hand from unsorted entries is outside the contract.

Definitions (generic definitions take their type arguments in `ref(D, [..])`):

* equality and order of the base types `std.eq.<t>`, `std.cmp.<t>`, of arrays `std.eq.array`, `std.cmp.array`, and the
  derived `T#eq`, `T#cmp` of every type above (`Noema.Stdlib.Derive`);
* `std.fst`, `std.snd`;
* arrays: `std.array.range lo hi` (`lo, lo+1, .., hi-1`), `std.array.tabulate n f` (`f 0, .., f (n-1)`),
  `concat`, `insert_at` (with `shift_in`), `remove_at`, `filter`, `any`, `all`, `bsearch`, `merge` and `sort` (a stable
  merge sort by a comparator: elements that compare `Eq` keep their order; `merge_go` and `sort_go` count in `i64`);
* maps: `std.map.empty`, `singleton`, `size`, `get`, `get_or`, `has`, `insert`, `remove`, `entries`, `keys`,
  `values`, `of_entries` (a later entry wins), `union` (the right map wins), `search`;
* sets: `std.set.empty`, `singleton`, `size`, `has`, `insert`, `remove`, `elements`, `of_array`, `union`, `inter`,
  `diff`.
-/
namespace Noema.Stdlib

open Noema Noema.Regex.Dsl

/-! ## Types -/

def orderingDecl : TypeDecl := ⟨0, [⟨"Lt", []⟩, ⟨"Eq", []⟩, ⟨"Gt", []⟩]⟩
def optionDecl : TypeDecl := ⟨1, [⟨"None", []⟩, ⟨"Some", [tv 0]⟩]⟩
def resultDecl : TypeDecl := ⟨2, [⟨"Ok", [tv 0]⟩, ⟨"Err", [tv 1]⟩]⟩
def tupleDecl (n : Nat) : TypeDecl := ⟨n, [⟨"Mk", (List.range n).map tv⟩]⟩
def mapDecl : TypeDecl := ⟨2, [⟨"Mk", [.array (tup2T (tv 0) (tv 1))]⟩]⟩
def setDecl : TypeDecl := ⟨1, [⟨"Mk", [.array (tv 0)]⟩]⟩

/-- The largest tuple. -/
def maxTuple : Nat := 8

def stdTypes : List (TypeId × TypeDecl) :=
  [("std.Ordering", orderingDecl), ("std.Option", optionDecl)] ++
  ((List.range (maxTuple - 1)).map fun i => (tupId (i + 2), tupleDecl (i + 2))) ++
  [("std.Map", mapDecl), ("std.Set", setDecl), ("std.Result", resultDecl)]

def stdLook (n : TypeId) : Option TypeDecl := stdTypes.lookup n

/-! ## Equality and order of the base types -/

def fixedWidths : List IntWidth := [.u8, .u16, .u32, .u64, .u128, .i8, .i16, .i32, .i64, .i128]

/-- `x < y` on a base type (the order of `std.cmp.<t>`; floats use `floatKey` instead). -/
def baseLt (t : Ty) (x y : B) : B :=
  match t with
  | .int => ltB x y
  | .str => primB .strLt [x, y]
  | .char => primB (.charCmp .lt) [x, y]
  | .bool => andB (notB x) y
  | t => match fixedWidths.find? (·.ty == t) with
    | some w => icmp .lt w x y
    | none => falseB

def baseEq (t : Ty) (x y : B) : B :=
  match t with
  | .int => eqB x y
  | .str => primB .strEq [x, y]
  | .char => primB (.charCmp .eq) [x, y]
  | .bool => primB .boolEq [x, y]
  | .unit => trueB
  | .f32 => primB (.fCmp .eq .f32) [x, y]
  | .f64 => primB (.fCmp .eq .f64) [x, y]
  | t => match fixedWidths.find? (·.ty == t) with
    | some w => icmp .eq w x y
    | none => falseB

/-- The IEEE 754 total-order key of a float: its bits with the sign bit flipped (positive) or all bits flipped
(negative), compared as unsigned integers. -/
def floatKey (w : FloatWidth) (x : B) : B :=
  let bw : IntWidth := if w == .f32 then .u32 else .u64
  let top : Nat := if w == .f32 then 2 ^ 31 else 2 ^ 63
  letB (primB (.fToBits w) [x]) fun b =>
    iteB (icmp .ge bw b (wlit bw top)) (primB (.iUn .not bw) [b]) (ibin .xor bw b (wlit bw top))

def cmpBy (lt : B → B → B) (x y : B) : B := iteB (lt x y) ltO (iteB (lt y x) gtO eqO)

def baseCmp (t : Ty) (x y : B) : B :=
  match t with
  | .unit => eqO
  | .f32 => letB (floatKey .f32 x) fun a => letB (floatKey .f32 y) fun b => cmpBy (icmp .lt .u32) a b
  | .f64 => letB (floatKey .f64 x) fun a => letB (floatKey .f64 y) fun b => cmpBy (icmp .lt .u64) a b
  | t => cmpBy (baseLt t) x y

def baseDefs : List (DefId × DefDecl) :=
  baseTys.flatMap fun t =>
    let n := (baseName t).getD "?"
    [ (s!"std.eq.{n}", gdef 0 [t, t] .bool (a2 (baseEq t))),
      (s!"std.cmp.{n}", gdef 0 [t, t] ordT (a2 (baseCmp t))) ]

/-! ## Pairs and arrays -/

def fstDef : DefDecl := gdef 2 [tup2T (tv 0) (tv 1)] (tv 0) (a1 fun p => unpair p fun x _ => x)
def sndDef : DefDecl := gdef 2 [tup2T (tv 0) (tv 1)] (tv 1) (a1 fun p => unpair p fun _ y => y)

/-- The state of an indexed fold: a value and the index of the next element. -/
def ixT (s : Ty) : Ty := tup2T s .int

/-- `std.eq.array[T] eqT a b`: same length and equal elements, left to right (stops at the first difference). -/
def eqArrayDef : DefDecl :=
  let T := tv 0
  gdef 1 [eqT T, .array T, .array T] .bool (a3 fun e a b =>
    iteB (eqB (arrLenB T a) (arrLenB T b))
      (unpair (arrFoldB T (ixT .bool) a (pairB .bool .int trueB (intB 0))
          (lam2 (ixT .bool) T (ixT .bool) fun acc x => unpair acc fun ok i =>
            pairB .bool .int (iteB ok (appsB e [x, arrGetB T b i]) falseB) (addB i (intB 1))))
        fun ok _ => ok)
      falseB)

/-- `std.cmp.array[T] cmpT a b`: lexicographic; a proper prefix is smaller. -/
def cmpArrayDef : DefDecl :=
  let T := tv 0
  gdef 1 [cmpT T, .array T, .array T] ordT (a3 fun c a b =>
    letB (arrLenB T a) fun na => letB (arrLenB T b) fun nb =>
    letB (iteB (ltB na nb) na nb) fun m =>
    letB (unpair (arrFoldB T (ixT ordT) (arrSliceB T a (intB 0) m) (pairB ordT .int eqO (intB 0))
        (lam2 (ixT ordT) T (ixT ordT) fun acc x => unpair acc fun o i =>
          pairB ordT .int (caseB o [(0, fun _ => ltO), (0, fun _ => appsB c [x, arrGetB T b i]), (0, fun _ => gtO)])
            (addB i (intB 1))))
        fun o _ => o) fun r =>
    caseB r [(0, fun _ => ltO), (0, fun _ => cmpBy ltB na nb), (0, fun _ => gtO)])

/-- `std.array.range lo hi`: the integers `lo, .., hi - 1` (empty when `hi <= lo`). -/
def rangeDef : DefDecl :=
  gdef 0 [.int, .int] (.array .int) (a2 fun lo hi =>
    letB (subB hi lo) fun n =>
    iteB (leB n (intB 0)) (arrEmptyB .int)
      (arrFoldB .unit (.array .int) (arrMakeB .unit n unitB) (arrEmptyB .int)
        (lam2 (.array .int) .unit (.array .int) fun acc _ => arrPushB .int acc (addB lo (arrLenB .int acc)))))

/-- `std.array.tabulate[T] n f`: `[f 0, .., f (n - 1)]`; a negative `n` gives the empty array. -/
def tabulateDef : DefDecl :=
  let T := tv 0
  gdef 1 [.int, .arrow .int [] T] (.array T) (a2 fun n f =>
    iteB (ltB n (intB 0)) (arrEmptyB T)
      (arrMapB .int T (callT "std.array.range" [] [intB 0, n]) f))

/-- `std.array.concat[T] a b`. -/
def concatDef : DefDecl :=
  let T := tv 0
  gdef 1 [.array T, .array T] (.array T) (a2 fun a b =>
    arrFoldB T (.array T) b a (lam2 (.array T) T (.array T) fun acc x => arrPushB T acc x))

/-- `std.array.shift_in[T] b i k x`: `b` with the elements at `i .. k - 1` moved one place up (over the one at `k`) and
`x` at `i` (`i64` positions); in place when `b` has one owner. -/
def shiftInDef : DefDecl :=
  let T := tv 0
  gdef 1 [.array T, .i64, .i64, T] (.array T) (a4 fun b i k x =>
    iteB (leW k i) (arrSetB T b (idxW i) x)
      (callT "std.array.shift_in" [T] [arrSetB T b (idxW k) (arrGetB T b (idxW (subW k (i64B 1)))), i, subW k (i64B 1), x]))

/-- `std.array.insert_at[T] a i x`: `x` before the element at `i` (`0 <= i <= len a`; another `i` fails as the slice
`a[0..i]` does). `x` is pushed, then the elements from `i` on move one place up (`shift_in`): no copy of the array
when it has one owner (a map built by `std.map.insert`, a set by `std.set.insert`). -/
def insertAtDef : DefDecl :=
  let T := tv 0
  gdef 1 [.array T, .int, T] (.array T) (a3 fun a i x =>
    letB (arrLenB T a) fun n =>
    iteB (orB (ltB i (intB 0)) (ltB n i)) (arrSliceB T a (intB 0) i)
      (callT "std.array.shift_in" [T] [arrPushB T a x, ofIntB .i64 i, ofIntB .i64 n, x]))

/-- `std.array.remove_at[T] a i` (`0 <= i < len a`). -/
def removeAtDef : DefDecl :=
  let T := tv 0
  gdef 1 [.array T, .int] (.array T) (a2 fun a i =>
    callT "std.array.concat" [T] [arrSliceB T a (intB 0) i,
      arrSliceB T a (addB i (intB 1)) (subB (subB (arrLenB T a) i) (intB 1))])

/-- `std.array.filter[T] p a`: the elements for which `p` holds, in order. -/
def filterDef : DefDecl :=
  let T := tv 0
  gdef 1 [.arrow T [] .bool, .array T] (.array T) (a2 fun p a =>
    arrFoldB T (.array T) a (arrEmptyB T)
      (lam2 (.array T) T (.array T) fun acc x => iteB (appB p x) (arrPushB T acc x) acc))

/-- `std.array.any[T] p a` (stops evaluating `p` at the first element that satisfies it). -/
def anyDef : DefDecl :=
  let T := tv 0
  gdef 1 [.arrow T [] .bool, .array T] .bool (a2 fun p a =>
    arrFoldB T .bool a falseB (lam2 .bool T .bool fun acc x => iteB acc trueB (appB p x)))

/-- `std.array.all[T] p a` (stops evaluating `p` at the first element that fails it). -/
def allDef : DefDecl :=
  let T := tv 0
  gdef 1 [.arrow T [] .bool, .array T] .bool (a2 fun p a =>
    arrFoldB T .bool a trueB (lam2 .bool T .bool fun acc x => iteB acc (appB p x) falseB))

/-- `std.array.bsearch[T, K] cmp key a k` over `a` sorted by `key`: the index of the element whose key is `k`, else
`-(i + 1)` where `i` is the index at which `k` would be inserted. `bsearch_go` counts in `i64` (machine integers on
every target: `Build.lean`, "Machine indices"; an array has fewer than `2^62` elements). -/
def bsearchGoDef : DefDecl :=
  let T := tv 0
  let K := tv 1
  gdef 2 [cmpT K, .arrow T [] K, .array T, K, .i64, .i64] .i64 (fun xs => match xs with
    | [c, key, a, k, lo, hi] =>
      iteB (leW hi lo) (subW (subW (i64B 0) lo) (i64B 1))
        (letB (divW (addW lo hi) (i64B 2)) fun mid =>
          caseB (appsB c [appB key (arrGetB T a (idxW mid)), k])
            [(0, fun _ => callT "std.array.bsearch_go" [T, K] [c, key, a, k, addW mid (i64B 1), hi]),
             (0, fun _ => mid),
             (0, fun _ => callT "std.array.bsearch_go" [T, K] [c, key, a, k, lo, mid])])
    | _ => failB .i64 "std.arity")

def bsearchDef : DefDecl :=
  let T := tv 0
  let K := tv 1
  gdef 2 [cmpT K, .arrow T [] K, .array T, K] .int (a4 fun c key a k =>
    toIntB .i64 (callT "std.array.bsearch_go" [T, K] [c, key, a, k, i64B 0, ofIntB .i64 (arrLenB T a)]))

/-- `std.array.merge_go[T] cmp a b la lb i j out`: `out` followed by the merge of `a[i..la]` and `b[j..lb]` (`la`, `lb`
the lengths): on a tie the element of `a` comes first, so a merge sort built on it is stable. A self tail call per
element (a loop), counting in `i64` (`Build.lean`, "Machine indices"): no array of positions, no unbounded integer. -/
def mergeGoDef : DefDecl :=
  let T := tv 0
  gdef 1 [cmpT T, .array T, .array T, .i64, .i64, .i64, .i64, .array T] (.array T) (fun xs => match xs with
    | [c, a, b, la, lb, i, j, out] =>
      let takeA := callT "std.array.merge_go" [T] [c, a, b, la, lb, addW i (i64B 1), j, arrPushB T out (arrGetB T a (idxW i))]
      let takeB := callT "std.array.merge_go" [T] [c, a, b, la, lb, i, addW j (i64B 1), arrPushB T out (arrGetB T b (idxW j))]
      iteB (leW la i) (iteB (leW lb j) out takeB)
        (iteB (leW lb j) takeA
          -- the two heads are read once, compared, and the one taken is pushed (no second read)
          (letB (arrGetB T b (idxW j)) fun y => letB (arrGetB T a (idxW i)) fun x =>
            letB (appsB c [y, x]) fun o =>
            let goA := callT "std.array.merge_go" [T] [c, a, b, la, lb, addW i (i64B 1), j, arrPushB T out x]
            let goB := callT "std.array.merge_go" [T] [c, a, b, la, lb, i, addW j (i64B 1), arrPushB T out y]
            caseB o [(0, fun _ => goB), (0, fun _ => goA), (0, fun _ => goA)]))
    | _ => failB (.array T) "std.arity")

/-- `std.array.merge[T] cmp a b` of two arrays sorted by `cmp`: one sorted array; on a tie the element of `a` comes
first (`merge_go`). -/
def mergeDef : DefDecl :=
  let T := tv 0
  gdef 1 [cmpT T, .array T, .array T] (.array T) (a3 fun c a b =>
    callT "std.array.merge_go" [T] [c, a, b, ofIntB .i64 (arrLenB T a), ofIntB .i64 (arrLenB T b), i64B 0, i64B 0,
      arrEmptyB T])

/-- `std.array.sort_go[T] cmp a lo hi`: `a[lo..hi]` sorted by `cmp`, stably: the two halves (the first of
`(hi - lo) / 2` elements) sorted, then merged. The halves are index ranges of `a`, not copies of them. -/
def sortGoDef : DefDecl :=
  let T := tv 0
  gdef 1 [cmpT T, .array T, .i64, .i64] (.array T) (a4 fun c a lo hi =>
    letB (subW hi lo) fun n =>
    iteB (leW n (i64B 1))
      (iteB (leW n (i64B 0)) (arrEmptyB T) (arrOfB T [arrGetB T a (idxW lo)]))
      -- two elements: the one comparison their merge makes, `cmp a[lo+1] a[lo]`, without two arrays of one
      (iteB (eqW n (i64B 2))
        (letB (arrGetB T a (idxW (addW lo (i64B 1)))) fun y => letB (arrGetB T a (idxW lo)) fun x =>
          caseB (appsB c [y, x]) [(0, fun _ => arrOfB T [y, x]), (0, fun _ => arrOfB T [x, y]), (0, fun _ => arrOfB T [x, y])])
      (letB (addW lo (divW n (i64B 2))) fun mid =>
        callT "std.array.merge" [T] [c,
          callT "std.array.sort_go" [T] [c, a, lo, mid],
          callT "std.array.sort_go" [T] [c, a, mid, hi]])))

/-- `std.array.sort[T] cmp a`: `a` sorted by `cmp`, stably (Rust `sort`, `sort_by`; `sort_by_key` is `sort` with a
comparator of the keys). Top-down merge sort over index ranges (`sort_go`): recursion depth `log2 (len a)`,
`O(n log n)` comparisons, the same comparisons in the same order as halving the array by slices. -/
def sortDef : DefDecl :=
  let T := tv 0
  gdef 1 [cmpT T, .array T] (.array T) (a2 fun c a =>
    letB (arrLenB T a) fun n =>
    iteB (leB n (intB 1)) a (callT "std.array.sort_go" [T] [c, a, i64B 0, ofIntB .i64 n]))

/-! ## Maps -/

section
def mK : Ty := tv 0
def mV : Ty := tv 1
def mE : Ty := tup2T mK mV
def mM : Ty := mapT mK mV
def mapC : List Ty := [mK, mV]
def mkMap (es : B) : B := conT "std.Map" mapC 0 [es]
def entriesB (m : B) : B := callT "std.map.entries" mapC [m]
def searchB (c m k : B) : B := callT "std.map.search" mapC [c, m, k]
def insertB (c m k v : B) : B := callT "std.map.insert" mapC [c, m, k, v]

def mapEmptyDef : DefDecl := cdef 2 mM (mkMap (arrEmptyB mE))
def mapSingletonDef : DefDecl := gdef 2 [mK, mV] mM (a2 fun k v => mkMap (arrOfB mE [pairB mK mV k v]))
def mapEntriesDef : DefDecl := gdef 2 [mM] (.array mE) (a1 fun m => caseB m [(1, fun fs => fs.headD unitB)])
def mapSizeDef : DefDecl := gdef 2 [mM] .int (a1 fun m => arrLenB mE (entriesB m))
def mapSearchDef : DefDecl :=
  gdef 2 [cmpT mK, mM, mK] .int (a3 fun c m k =>
    callT "std.array.bsearch" [mE, mK] [c, refT "std.fst" mapC, entriesB m, k])
def mapGetDef : DefDecl :=
  gdef 2 [cmpT mK, mM, mK] (optT mV) (a3 fun c m k =>
    letB (searchB c m k) fun i =>
      iteB (geB i (intB 0)) (someB mV (unpair (arrGetB mE (entriesB m) i) fun _ v => v)) (noneB mV))
def mapGetOrDef : DefDecl :=
  gdef 2 [cmpT mK, mM, mK, mV] mV (a4 fun c m k dflt =>
    letB (searchB c m k) fun i =>
      iteB (geB i (intB 0)) (unpair (arrGetB mE (entriesB m) i) fun _ v => v) dflt)
def mapHasDef : DefDecl := gdef 2 [cmpT mK, mM, mK] .bool (a3 fun c m k => geB (searchB c m k) (intB 0))
/-- `std.map.insert c m k v`: the search first, then the entries (the last use of `m`), so that they have one owner
when `m` has, and the update or the insertion (`std.array.insert_at`) is in place. -/
def mapInsertDef : DefDecl :=
  gdef 2 [cmpT mK, mM, mK, mV] mM (a4 fun c m k v =>
    letB (searchB c m k) fun i => letB (entriesB m) fun es =>
      mkMap (iteB (geB i (intB 0)) (arrSetB mE es i (pairB mK mV k v))
        (callT "std.array.insert_at" [mE] [es, subB (negB i) (intB 1), pairB mK mV k v])))
def mapRemoveDef : DefDecl :=
  gdef 2 [cmpT mK, mM, mK] mM (a3 fun c m k =>
    letB (searchB c m k) fun i =>
      iteB (geB i (intB 0)) (mkMap (callT "std.array.remove_at" [mE] [entriesB m, i])) m)
def mapKeysDef : DefDecl := gdef 2 [mM] (.array mK) (a1 fun m => arrMapB mE mK (entriesB m) (refT "std.fst" mapC))
def mapValuesDef : DefDecl := gdef 2 [mM] (.array mV) (a1 fun m => arrMapB mE mV (entriesB m) (refT "std.snd" mapC))
/-- `std.map.of_entries c es`: the entries sorted by key, stably (`std.array.sort`), then of each run of equal keys the
last, which is the latest entry: the map inserting them in order makes, in `O(n log n)` comparisons. -/
def mapOfEntriesDef : DefDecl :=
  gdef 2 [cmpT mK, .array mE] mM (a2 fun c es =>
    mkMap (arrFoldB mE (.array mE)
      (callT "std.array.sort" [mE] [lam2 mE mE ordT (fun a b => unpair a fun ka _ => unpair b fun kb _ => appsB c [ka, kb]), es])
      (arrEmptyB mE)
      (lam2 (.array mE) mE (.array mE) fun out e =>
        letB (arrLenB mE out) fun n =>
        iteB (leB n (intB 0)) (arrPushB mE out e)
          (caseB (appsB c [unpair (arrGetB mE out (subB n (intB 1))) fun k _ => k, unpair e fun k _ => k])
            [(0, fun _ => arrPushB mE out e), (0, fun _ => arrSetB mE out (subB n (intB 1)) e),
             (0, fun _ => arrPushB mE out e)]))))
def mapUnionDef : DefDecl :=
  gdef 2 [cmpT mK, mM, mM] mM (a3 fun c a b =>
    arrFoldB mE mM (entriesB b) a (lam2 mM mE mM fun m e => unpair e fun k v => insertB c m k v))
end

/-! ## Sets -/

section
def sK : Ty := tv 0
def sS : Ty := setT sK
def mkSet (xs : B) : B := conT "std.Set" [sK] 0 [xs]
def elementsB (s : B) : B := callT "std.set.elements" [sK] [s]
def sSearchB (c s k : B) : B :=
  callT "std.array.bsearch" [sK, sK] [c, fnB sK sK (fun x => x), elementsB s, k]
def hasB (c s k : B) : B := callT "std.set.has" [sK] [c, s, k]
def sInsertB (c s k : B) : B := callT "std.set.insert" [sK] [c, s, k]

def setEmptyDef : DefDecl := cdef 1 sS (mkSet (arrEmptyB sK))
def setSingletonDef : DefDecl := gdef 1 [sK] sS (a1 fun k => mkSet (arrOfB sK [k]))
def setElementsDef : DefDecl := gdef 1 [sS] (.array sK) (a1 fun s => caseB s [(1, fun fs => fs.headD unitB)])
def setSizeDef : DefDecl := gdef 1 [sS] .int (a1 fun s => arrLenB sK (elementsB s))
def setHasDef : DefDecl := gdef 1 [cmpT sK, sS, sK] .bool (a3 fun c s k => geB (sSearchB c s k) (intB 0))
def setInsertDef : DefDecl :=
  gdef 1 [cmpT sK, sS, sK] sS (a3 fun c s k =>
    letB (sSearchB c s k) fun i =>
      iteB (geB i (intB 0)) s (mkSet (callT "std.array.insert_at" [sK] [elementsB s, subB (negB i) (intB 1), k])))
def setRemoveDef : DefDecl :=
  gdef 1 [cmpT sK, sS, sK] sS (a3 fun c s k =>
    letB (sSearchB c s k) fun i =>
      iteB (geB i (intB 0)) (mkSet (callT "std.array.remove_at" [sK] [elementsB s, i])) s)
/-- `std.set.of_array c xs`: the elements sorted, stably (`std.array.sort`), then of each run of equal elements the
first: the set inserting them in order makes, in `O(n log n)` comparisons. -/
def setOfArrayDef : DefDecl :=
  gdef 1 [cmpT sK, .array sK] sS (a2 fun c xs =>
    mkSet (arrFoldB sK (.array sK) (callT "std.array.sort" [sK] [c, xs]) (arrEmptyB sK)
      (lam2 (.array sK) sK (.array sK) fun out x =>
        letB (arrLenB sK out) fun n =>
        iteB (leB n (intB 0)) (arrPushB sK out x)
          (caseB (appsB c [arrGetB sK out (subB n (intB 1)), x])
            [(0, fun _ => arrPushB sK out x), (0, fun _ => out), (0, fun _ => arrPushB sK out x)]))))
def setUnionDef : DefDecl :=
  gdef 1 [cmpT sK, sS, sS] sS (a3 fun c a b =>
    arrFoldB sK sS (elementsB b) a (lam2 sS sK sS fun s x => sInsertB c s x))
def setInterDef : DefDecl :=
  gdef 1 [cmpT sK, sS, sS] sS (a3 fun c a b =>
    mkSet (callT "std.array.filter" [sK] [fnB sK .bool (fun x => hasB c b x), elementsB a]))
def setDiffDef : DefDecl :=
  gdef 1 [cmpT sK, sS, sS] sS (a3 fun c a b =>
    mkSet (callT "std.array.filter" [sK] [fnB sK .bool (fun x => notB (hasB c b x)), elementsB a]))
end

def coreDefs : List (DefId × DefDecl) :=
  baseDefs ++
  [ ("std.eq.array", eqArrayDef), ("std.cmp.array", cmpArrayDef),
    ("std.fst", fstDef), ("std.snd", sndDef),
    ("std.array.range", rangeDef), ("std.array.tabulate", tabulateDef), ("std.array.concat", concatDef),
    ("std.array.shift_in", shiftInDef), ("std.array.insert_at", insertAtDef), ("std.array.remove_at", removeAtDef), ("std.array.filter", filterDef),
    ("std.array.any", anyDef), ("std.array.all", allDef), ("std.array.bsearch_go", bsearchGoDef), ("std.array.bsearch", bsearchDef),
    ("std.array.merge_go", mergeGoDef), ("std.array.merge", mergeDef), ("std.array.sort_go", sortGoDef),
    ("std.array.sort", sortDef),
    ("std.map.empty", mapEmptyDef), ("std.map.singleton", mapSingletonDef), ("std.map.entries", mapEntriesDef),
    ("std.map.size", mapSizeDef), ("std.map.search", mapSearchDef), ("std.map.get", mapGetDef),
    ("std.map.get_or", mapGetOrDef), ("std.map.has", mapHasDef), ("std.map.insert", mapInsertDef),
    ("std.map.remove", mapRemoveDef), ("std.map.keys", mapKeysDef), ("std.map.values", mapValuesDef),
    ("std.map.of_entries", mapOfEntriesDef), ("std.map.union", mapUnionDef),
    ("std.set.empty", setEmptyDef), ("std.set.singleton", setSingletonDef), ("std.set.elements", setElementsDef),
    ("std.set.size", setSizeDef), ("std.set.has", setHasDef), ("std.set.insert", setInsertDef),
    ("std.set.remove", setRemoveDef), ("std.set.of_array", setOfArrayDef), ("std.set.union", setUnionDef),
    ("std.set.inter", setInterDef), ("std.set.diff", setDiffDef) ]

/-- The derived equality and order of the library's own types. -/
def derivedDefs : List (DefId × DefDecl) :=
  stdTypes.flatMap fun (n, d) =>
    [DictKind.eq, DictKind.cmp].filterMap fun k =>
      match deriveDict k stdLook n d with
      | .ok dd => some (derivedId k n, dd)
      | .error _ => none

def coreObjects : Objs :=
  stdTypes.map (fun (n, d) => (n, SemObject.type d)) ++ defs (coreDefs ++ derivedDefs)

end Noema.Stdlib
