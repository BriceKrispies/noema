import Noema.Lib.Regex.Form
/-!
# The shared backtracking matcher (WG-6621)

The matcher runs a `Node` (`Noema.Regex.Form`) over a UTF-16 code-unit string, by continuation-passing backtracking as
ECMA-262 states it (`RepeatMatcher`, `Atom` with `Continuation`): `m node i caps k` tries `node` at `i` and calls the
continuation `k j caps'` for every way the node can end, in priority order; the first `k` that succeeds gives the
result `some caps`, and failure is `none`.

`defs p pre` gives the matcher as kernel definitions named under the prefix `pre`:

* `pre.scan s node st sticky : Res`: the first match at or after `st` (only at `st` when `sticky`). A successful result
  is `some caps` whose head is group 0 (the whole match, start and end).
* `pre.match`, `pre.seq`, `pre.alt`, `pre.rep`, `pre.items`, `pre.lookup`, `pre.reset`, `pre.eqFrom`, `pre.scan`:
  the engine. `pre.groupText s g caps`: the text of group `g` (the empty string when unset).

The engine is one function for every dialect. The dialect is the node (flags are resolved into it) and `Params`
(`dollarFinalNewline`). Nothing here refers to a language.
-/
namespace Noema.Regex.Matcher

open Noema Noema.Regex Noema.Regex.Dsl

def intTy : Ty := .int
def boolTy : Ty := .bool
def bytesTy : Ty := .bytes
def kTy : Ty := .arrow .int [] (.arrow capsTy [] resTy)

/-- The type of a curried function of the given arguments. -/
def arrowT : List Ty → Ty → Ty
  | [], c => c
  | t :: ts, c => .arrow t [] (arrowT ts c)

def dname (pre s : String) : DefId := pre ++ "." ++ s

/-- A definition of curried arguments `tys` and result `cod`, built by `body` over the arguments. -/
def mkDef (tys : List Ty) (cod : Ty) (body : List B → B) : DefDecl :=
  { params := 0, ty := arrowT tys cod, body := fnsB tys cod body }

def noneB : B := conB resId 0 []

/-- The `i`-th field of an alternative (a field the alternative does not have is an internal refusal). -/
def fld (fs : List B) (i : Nat) : B := fs.getD i (failB .bool "regex.refused.internal-field")

def inRangeB (u : B) (lo hi : Nat) : B := andB (leB (intB lo) u) (leB u (intB hi))

/-- `u` is in one of the inclusive ranges `rs`: a set of the dialect's parameters, not a constant of the core. -/
def inRangesB (rs : List (Nat × Nat)) (u : B) : B :=
  rs.foldr (fun (r : Nat × Nat) (acc : B) => orB (inRangeB u r.1 r.2) acc) (boolB false)

/-- The class `kind` (`Kind.code`: 0 digit, 1 word, 2 space) of a code unit, under the sets of `p`. -/
def clsB (p : Params) (kind u : B) : B :=
  iteB (eqB kind (intB 0)) (inRangesB p.digit u)
    (iteB (eqB kind (intB 1)) (inRangesB p.word u) (inRangesB p.space u))

/-- `orElse a b`: the success `a` if it succeeds, else `b` (both are results). -/
def orElse (a b : B) : B :=
  letB a fun r => caseB r [(0, fun _ => b), (1, fun _ => r)]

/-- The definitions of the matcher under the prefix `pre`, for the parameters `p`. -/
def defs (p : Params) (pre : String) (swapLazy : Bool := false) : List (DefId × DefDecl) :=
  let nM := dname pre "match"
  let nSeq := dname pre "seq"
  let nAlt := dname pre "alt"
  let nRep := dname pre "rep"
  let nItems := dname pre "items"
  let nLookup := dname pre "lookup"
  let nReset := dname pre "reset"
  let nEqFrom := dname pre "eqFrom"
  let nScan := dname pre "scan"
  let nGroup := dname pre "groupText"
  let isLT : B → B := fun u => inRangesB p.lineEnd u
  let isWord : B → B := fun u => inRangesB p.word u
  -- items of a set at index `idx`, for a code unit `u`
  let itemsD : DefDecl := mkDef [.array itemTy, .int, .int] boolTy fun xs =>
    match xs with
    | [items, idx, u] =>
      iteB (leB (arrLenB itemTy items) idx) (boolB false)
        (letB (arrGetB itemTy items idx) fun it =>
          iteB (caseB it [
              (2, fun fs => andB (leB (fld fs 0) u) (leB u (fld fs 1))),
              (2, fun fs => xorB (clsB p (fld fs 0) u) (fld fs 1))])
            (boolB true)
            (callB nItems [items, addB idx (intB 1), u]))
    | _ => failB boolTy "regex.refused.internal-arity"
  -- the capture entry of group `g`, the newest one first (`nil` when the group was never reset or set)
  let lookupD : DefDecl := mkDef [.int, capsTy] capsTy fun xs =>
    match xs with
    | [g, caps] =>
      caseB caps [
        (0, fun _ => caps),
        (4, fun fs => iteB (eqB (fld fs 0) g) caps (callB nLookup [g, fld fs 3]))]
    | _ => failB capsTy "regex.refused.internal-arity"
  -- the code units of `s` from `a` and from `b` for `len` units, from unit `idx`
  let eqFromD : DefDecl := mkDef [bytesTy, .int, .int, .int, .int] boolTy fun xs =>
    match xs with
    | [s, a, b, len, idx] =>
      iteB (eqB idx len) (boolB true)
        (iteB (eqB (unitAt s (addB a idx)) (unitAt s (addB b idx)))
          (callB nEqFrom [s, a, b, len, addB idx (intB 1)]) (boolB false))
    | _ => failB boolTy "regex.refused.internal-arity"
  -- the captures with the groups `groups` (from index `idx`) unset: each iteration of a repetition starts so
  let resetD : DefDecl := mkDef [.array .int, .int, capsTy] capsTy fun xs =>
    match xs with
    | [gs, idx, caps] =>
      iteB (eqB idx (arrLenB .int gs)) caps
        (callB nReset [gs, addB idx (intB 1), conB capsId 1 [arrGetB .int gs idx, intB (-1), intB (-1), caps]])
    | _ => failB capsTy "regex.refused.internal-arity"
  -- the text of group g (empty when unset)
  let groupD : DefDecl := mkDef [bytesTy, .int, capsTy] bytesTy fun xs =>
    match xs with
    | [s, g, caps] =>
      letB (callB nLookup [g, caps]) fun e =>
        caseB e [
          (0, fun _ => emptyBytesB),
          (4, fun fs => iteB (eqB (fld fs 1) (intB (-1))) emptyBytesB
            (unitSub s (fld fs 1) (subB (fld fs 2) (fld fs 1))))]
    | _ => failB bytesTy "regex.refused.internal-arity"
  -- a sequence from element `idx`
  let seqD : DefDecl := mkDef [bytesTy, .array nodeTy, .int, .int, capsTy, kTy] resTy fun xs =>
    match xs with
    | [s, nodes, idx, i, caps, k] =>
      iteB (eqB idx (arrLenB nodeTy nodes)) (appsB k [i, caps])
        (callB nM [s, arrGetB nodeTy nodes idx, i, caps,
          lam2 intTy capsTy resTy fun j c => callB nSeq [s, nodes, addB idx (intB 1), j, c, k]])
    | _ => failB resTy "regex.refused.internal-arity"
  -- an alternation from alternative `idx`: the first that succeeds
  let altD : DefDecl := mkDef [bytesTy, .array nodeTy, .int, .int, capsTy, kTy] resTy fun xs =>
    match xs with
    | [s, nodes, idx, i, caps, k] =>
      iteB (eqB idx (arrLenB nodeTy nodes)) noneB
        (letB (callB nM [s, arrGetB nodeTy nodes idx, i, caps, k]) fun r =>
          caseB r [(0, fun _ => callB nAlt [s, nodes, addB idx (intB 1), i, caps, k]), (1, fun _ => r)])
    | _ => failB resTy "regex.refused.internal-arity"
  -- a repetition: `cnt` iterations so far, at `i`
  let repD : DefDecl := mkDef [bytesTy, nodeTy, boolTy, .int, .int, .array .int, .int, .int, capsTy, kTy] resTy fun xs =>
    match xs with
    | [s, node, lazy, mn, mx, groups, cnt, i, caps, k] =>
      let tryIter :=
        letB (callB nReset [groups, intB 0, caps]) fun c2 =>
          callB nM [s, node, i, c2, lam2 intTy capsTy resTy fun j c3 =>
            iteB (andB (eqB j i) (leB mn cnt)) noneB
              (callB nRep [s, node, lazy, mn, mx, groups, addB cnt (intB 1), j, c3, k])]
      iteB (andB (notB (eqB mx (intB (-1)))) (leB mx cnt)) (appsB k [i, caps])
        (iteB (ltB cnt mn) tryIter
          (iteB (if swapLazy then notB lazy else lazy) (orElse (appsB k [i, caps]) tryIter)
            (orElse tryIter (appsB k [i, caps]))))
    | _ => failB resTy "regex.refused.internal-arity"
  -- one node at `i`
  let matchD : DefDecl := mkDef [bytesTy, nodeTy, .int, capsTy, kTy] resTy fun xs =>
    match xs with
    | [s, node, i, caps, k] =>
      letB (unitLen s) fun n =>
        let K := fun (j c : B) => appsB k [j, c]
        let finalNl : B :=
          if p.dollarFinalNewline then
            iteB (andB (eqB i (subB n (intB 1))) (eqB (unitAt s i) (intB 10))) (K i caps) noneB
          else noneB
        caseB node [
          (0, fun _ => K i caps),
          (1, fun fs => iteB (ltB i n) (iteB (eqB (unitAt s i) (fld fs 0)) (K (addB i (intB 1)) caps) noneB) noneB),
          (1, fun fs => iteB (ltB i n)
            (iteB (orB (fld fs 0) (notB (isLT (unitAt s i)))) (K (addB i (intB 1)) caps) noneB) noneB),
          (2, fun fs => iteB (ltB i n)
            (letB (unitAt s i) fun u =>
              iteB (xorB (callB nItems [fld fs 1, intB 0, u]) (fld fs 0)) (K (addB i (intB 1)) caps) noneB)
            noneB),
          (1, fun fs => callB nSeq [s, fld fs 0, intB 0, i, caps, k]),
          (1, fun fs => callB nAlt [s, fld fs 0, intB 0, i, caps, k]),
          (2, fun fs => callB nM [s, fld fs 1, i, caps,
            lam2 intTy capsTy resTy fun j c => K j (conB capsId 1 [fld fs 0, i, j, c])]),
          (5, fun fs => callB nRep [s, fld fs 4, fld fs 0, fld fs 1, fld fs 2, fld fs 3, intB 0, i, caps, k]),
          (1, fun fs => iteB (eqB i (intB 0))
            (K i caps)
            (iteB (fld fs 0) (iteB (isLT (unitAt s (subB i (intB 1)))) (K i caps) noneB) noneB)),
          (1, fun fs => iteB (eqB i n) (K i caps)
            (iteB (fld fs 0)
              (iteB (isLT (unitAt s i)) (K i caps) noneB)
              finalNl)),
          (1, fun fs => letB (iteB (ltB (intB 0) i) (isWord (unitAt s (subB i (intB 1)))) (boolB false)) fun a =>
            letB (iteB (ltB i n) (isWord (unitAt s i)) (boolB false)) fun b =>
              iteB (xorB (xorB a b) (fld fs 0)) (K i caps) noneB),
          (2, fun fs => letB (callB nM [s, fld fs 1, i, caps,
              lam2 intTy capsTy resTy fun _ c => conB resId 1 [c]]) fun r =>
            caseB r [
              (0, fun _ => iteB (fld fs 0) (K i caps) noneB),
              (1, fun gs => iteB (fld fs 0) noneB (K i (fld gs 0)))]),
          (1, fun fs => letB (callB nLookup [fld fs 0, caps]) fun e =>
            caseB e [
              (0, fun _ => if p.unsetBackrefFails then noneB else K i caps),
              (4, fun gs => iteB (eqB (fld gs 1) (intB (-1))) (if p.unsetBackrefFails then noneB else K i caps)
                (letB (subB (fld gs 2) (fld gs 1)) fun len =>
                  iteB (leB (addB i len) n)
                    (iteB (callB nEqFrom [s, fld gs 1, i, len, intB 0]) (K (addB i len) caps) noneB)
                    noneB))])]
    | _ => failB resTy "regex.refused.internal-arity"
  -- the first match at or after `st` (only at `st` when sticky)
  let scanD : DefDecl := mkDef [bytesTy, nodeTy, .int, boolTy] resTy fun xs =>
    match xs with
    | [s, node, st, sticky] =>
      iteB (ltB (unitLen s) st) noneB
        (letB (callB nM [s, node, st, conB capsId 0 [],
            lam2 intTy capsTy resTy fun j c => conB resId 1 [conB capsId 1 [intB 0, st, j, c]]]) fun r =>
          caseB r [
            (0, fun _ => iteB sticky noneB (callB nScan [s, node, addB st (intB 1), sticky])),
            (1, fun _ => r)])
    | _ => failB resTy "regex.refused.internal-arity"
  [ (nM, matchD), (nSeq, seqD), (nAlt, altD), (nRep, repD), (nItems, itemsD), (nLookup, lookupD),
    (nReset, resetD), (nEqFrom, eqFromD), (nScan, scanD), (nGroup, groupD) ]

end Noema.Regex.Matcher
