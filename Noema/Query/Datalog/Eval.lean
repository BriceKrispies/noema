import Noema.Query.Datalog.Syntax
import Std.Data.HashSet
/-!
# Datalog over the query index: evaluation

Stratified, semi-naive, bottom-up (`docs/design/query-datalog.md`). A program is checked first (reserved heads, safety,
stratification); then each stratum is computed to its fixpoint within a fuel bound. A literal with bound arguments is
answered from an index of its relation on those positions, built when first asked for.
-/
namespace Noema.Query.Datalog

abbrev Tuple := List Val
abbrev Rel := Array Tuple
abbrev Binding := Std.HashMap String Val

/-- Built-in tests and functions on strings: not relations, never heads. -/
def builtins : List String := ["starts_with", "ends_with", "contains", "segments", "route_match", "route_tail"]

/-- A route `[prefix:]VERB /path` without its first `n` path segments: what a gateway that strips them forwards. -/
def routeTail (r : String) (n : Nat) : Option String :=
  match r.splitOn " " with
  | [v, p] =>
    let segs := (p.splitOn "/").drop 1
    if segs.length ≤ n then none else some (v ++ " /" ++ "/".intercalate (segs.drop n))
  | _ => none

/-- Two routes `[prefix:]VERB /path` agree: the same prefix, the same verb (or `*` on either side), the same number of
path segments, and each segment equal or `{}` on either side. -/
def routeMatch (a b : String) : Bool :=
  match a.splitOn " ", b.splitOn " " with
  | [va, pa], [vb, pb] =>
    let verb (v : String) : String × String := match v.splitOn ":" with | [p, x] => (p, x) | _ => ("", v)
    let (xa, ua) := verb va
    let (xb, ub) := verb vb
    let sa := pa.splitOn "/"
    let sb := pb.splitOn "/"
    xa == xb && (ua == ub || ua == "*" || ub == "*") && sa.length == sb.length &&
      (sa.zip sb).all fun (x, y) => x == y || x == "{}" || y == "{}"
  | _, _ => false

/-! ## Variables -/

def Term.vars : Term → List String
  | .var v => if v == "_" then [] else [v]
  | .val _ => []

def Expr.vars : Expr → List String
  | .term t => t.vars
  | .add a b => a.vars ++ b.vars
  | .sub a b => a.vars ++ b.vars

def Atom.vars (a : Atom) : List String := a.args.foldr (fun t acc => t.vars ++ acc) []

/-! ## Checks: reserved heads, safety, strata -/

/-- The variables a simple literal binds, or the unbound variable it needs (safety). -/
def Simple.check (bound : List String) : Simple → Except String (List String)
  | .pos a =>
    if a.pred == "segments" || a.pred == "route_tail" then
      match a.args with
      | [p, n, _] => match (p.vars ++ n.vars).find? (!bound.contains ·) with
        | some v => .error s!"variable {v} of {a.pred} is not bound"
        | none => .ok (bound ++ a.vars)
      | _ => .error s!"{a.pred} takes three arguments"
    else if builtins.contains a.pred then
      match a.vars.find? (!bound.contains ·) with
      | some v => .error s!"variable {v} of {a.pred} is not bound"
      | none => .ok bound
    else .ok (bound ++ a.vars)
  | .neg a =>
    match a.vars.find? (!bound.contains ·) with
    | some v => .error s!"variable {v} under negation is not bound"
    | none => .ok bound
  | .cmp op l r =>
    let free := (l.vars ++ r.vars).filter (!bound.contains ·)
    match op, l, free with
    | .eq, .term (.var v), [w] => if v == w && !r.vars.contains v then .ok (bound ++ [v]) else .error s!"variable {w} is not bound"
    | _, _, [] => .ok bound
    | _, _, w :: _ => .error s!"variable {w} is not bound"

def checkSimples (bound : List String) (ls : List Simple) : Except String (List String) :=
  ls.foldlM (fun b l => l.check b) bound

def Lit.check (bound : List String) : Lit → Except String (List String)
  | .simple s => s.check bound
  | .agg res _ vs body => do
    let inner ← checkSimples bound body
    match vs.find? (!inner.contains ·) with
    | some v => .error s!"aggregated variable {v} is not bound by the aggregate's body"
    | none => if bound.contains res then .ok bound else .ok (bound ++ [res])

def Rule.check (base : List String) (r : Rule) : Except String Unit := do
  if base.contains r.head.pred || builtins.contains r.head.pred then
    throw s!"datalog.reserved: line {r.line}: {r.head.pred} is a base or built-in relation"
  let bound ← (r.body.foldlM (fun (b : List String) (l : Lit) => l.check b) ([] : List String)).mapError (s!"datalog.unsafe: line {r.line}: " ++ ·)
  match r.head.vars.find? (!bound.contains ·) with
  | some v => throw s!"datalog.unsafe: line {r.line}: head variable {v} is not bound"
  | none => pure ()

/-- Relations a literal reads, each with whether it must be complete first (negation, aggregate). -/
def Lit.deps : Lit → List (String × Bool)
  | .simple (.pos a) => [(a.pred, false)]
  | .simple (.neg a) => [(a.pred, true)]
  | .simple (.cmp ..) => []
  | .agg _ _ _ body => body.filterMap fun
      | .pos a => some (a.pred, true)
      | .neg a => some (a.pred, true)
      | .cmp .. => none

/-- The stratum of every derived relation: at least that of each positive dependency, above each strict one. -/
def strata (rules : List Rule) : Except String (Std.HashMap String Nat) := Id.run do
  let heads := rules.map (·.head.pred)
  let mut s : Std.HashMap String Nat := heads.foldl (fun m h => m.insert h 0) {}
  let n := heads.length + 1
  for _ in [0:n + 1] do
    let mut changed := false
    for r in rules do
      for l in r.body do
        for (p, strict) in l.deps do
          let need := (s.getD p 0) + (if strict && heads.contains p then 1 else 0)
          if need > s.getD r.head.pred 0 then
            s := s.insert r.head.pred need; changed := true
    if !changed then return .ok s
    if s.fold (fun m _ v => max m v) 0 > n then break
  let cyc := rules.filter (fun r => s.getD r.head.pred 0 > n) |>.map (·.head.pred)
  return .error s!"datalog.unstratifiable: a relation depends on itself through negation or an aggregate ({", ".intercalate cyc.eraseDups})"

/-! ## Evaluation -/

/-- The relations and the indexes asked of them. -/
structure Db where
  rels : Std.HashMap String Rel := {}
  sets : Std.HashMap String (Std.HashSet Tuple) := {}
  /-- (relation, positions) to (values at the positions) to rows -/
  idx : Std.HashMap (String × List Nat) (Std.HashMap Tuple Rel) := {}

def Db.rel (d : Db) (p : String) : Rel := d.rels.getD p #[]

def project (t : Tuple) (pos : List Nat) : Tuple := pos.map fun i => t.getD i (.nat 0)

def pushAt {κ} [BEq κ] [Hashable κ] (m : Std.HashMap κ Rel) (k : κ) (t : Tuple) : Std.HashMap κ Rel :=
  if m.contains k then m.modify k (·.push t) else m.insert k #[t]

/-- Add a row; the indexes already built on the relation take it too. -/
def Db.add (d : Db) (p : String) (t : Tuple) : Db × Bool :=
  if (d.sets.get? p).any (·.contains t) then (d, false)
  else
    let sets := if d.sets.contains p then d.sets.modify p (·.insert t) else d.sets.insert p (({} : Std.HashSet Tuple).insert t)
    let idx := d.idx.fold (fun acc k m => if k.1 == p then acc.insert k (pushAt m (project t k.2) t) else acc) d.idx
    ({ rels := pushAt d.rels p t, sets, idx }, true)

def Db.ofBase (base : List (String × Rel)) : Db :=
  base.foldl (fun d (p, rows) => rows.foldl (fun d t => (d.add p t).1) d) {}

/-- The index of `p` on positions `pos`, built and kept if it was not there. -/
def Db.index (d : Db) (p : String) (pos : List Nat) : Db × Std.HashMap Tuple Rel :=
  match d.idx.get? (p, pos) with
  | some m => (d, m)
  | none =>
    let m := (d.rel p).foldl (fun (m : Std.HashMap Tuple Rel) t => pushAt m (project t pos) t) {}
    ({ d with idx := d.idx.insert (p, pos) m }, m)

def Term.value? (b : Binding) : Term → Option Val
  | .val v => some v
  | .var v => if v == "_" then none else b.get? v

def Expr.eval (b : Binding) : Expr → Option Val
  | .term t => t.value? b
  | .add x y => match x.eval b, y.eval b with
    | some (.nat m), some (.nat n) => some (.nat (m + n))
    | _, _ => none
  | .sub x y => match x.eval b, y.eval b with
    | some (.nat m), some (.nat n) => some (.nat (m - n))
    | _, _ => none

/-- Extend a binding by matching the atom's arguments against a row. -/
def unify (b : Binding) (args : List Term) (t : Tuple) : Option Binding :=
  (args.zip t).foldlM (fun b (a, v) =>
    match a with
    | .val w => if w == v then some b else none
    | .var x => if x == "_" then some b else match b.get? x with
      | some w => if w == v then some b else none
      | none => some (b.insert x v)) b

def segmentsOf (path : String) (n : Nat) : String := "/".intercalate ((path.splitOn "/").take n)

/-- The bindings an atom gives for one binding, appended to `out`: from the index of its bound positions, from `delta`
when given, or from the built-in. -/
def matchAtom (d : Db) (a : Atom) (b : Binding) (out : Array Binding) (delta : Option Rel := none) : Db × Array Binding :=
  let vals : List (Option Val) := a.args.map fun t => t.value? b
  let keep (c : Bool) : Db × Array Binding := (d, if c then out.push b else out)
  match a.pred, vals with
  | "starts_with", [some (.str s), some (.str p)] => keep (s.startsWith p)
  | "ends_with", [some (.str s), some (.str p)] => keep (s.endsWith p)
  | "contains", [some (.str s), some (.str p)] => keep ((s.splitOn p).length > 1)
  | "route_match", [some (.str x), some (.str y)] => keep (routeMatch x y)
  | "route_tail", [some (.str r), some (.nat n), _] =>
    (d, match routeTail r n with
      | some t => match unify b a.args [.str r, .nat n, .str t] with | some b' => out.push b' | none => out
      | none => out)
  | "segments", [some (.str s), some (.nat n), _] =>
    (d, match unify b a.args [.str s, .nat n, .str (segmentsOf s n)] with | some b' => out.push b' | none => out)
  | p, _ =>
    if builtins.contains p then (d, out) else
    let pos := (List.range vals.length).filter fun i => (vals.getD i none).isSome
    let key := pos.map fun i => (vals.getD i none).getD (.nat 0)
    let (d, rows) := match delta with
      | some rs => (d, rs.filter fun t => project t pos == key)
      | none => if pos.isEmpty then (d, d.rel p) else
          let (d, m) := d.index p pos
          (d, m.getD key #[])
    (d, rows.foldl (fun out t => match unify b a.args t with | some b' => out.push b' | none => out) out)

def cmpHolds (op : Cmp) (x y : Val) : Bool :=
  match op, x.cmp y with
  | .eq, o => o == .eq
  | .ne, o => o != .eq
  | .lt, o => o == .lt
  | .le, o => o != .gt
  | .gt, o => o == .gt
  | .ge, o => o != .lt

def Simple.run (d : Db) (bs : Array Binding) : Simple → Db × Array Binding
  | .pos a => bs.foldl (fun (d, out) b => matchAtom d a b out) (d, #[])
  | .neg a => bs.foldl (fun (d, out) b =>
      let (d, r) := matchAtom d a b #[]
      (d, if r.isEmpty then out.push b else out)) (d, #[])
  | .cmp op l r => (d, bs.filterMap fun b =>
      match op, l, l.eval b, r.eval b with
      | .eq, .term (.var v), none, some y => some (b.insert v y)
      | _, _, some x, some y => if cmpHolds op x y then some b else none
      | _, _, _, _ => none)

def runSimples (d : Db) (bs : Array Binding) (ls : List Simple) : Db × Array Binding :=
  ls.foldl (fun (d, bs) l => l.run d bs) (d, bs)

def aggregate (op : AggOp) (vals : List Val) (rows : Nat) : Option Val :=
  let ns := vals.filterMap fun | .nat n => some n | _ => none
  match op with
  | .count => some (.nat rows)
  | .sum => some (.nat (ns.foldl (· + ·) 0))
  | .min => vals.foldl (fun m v => match m with | some w => some (if v.cmp w == .lt then v else w) | none => some v) none
  | .max => vals.foldl (fun m v => match m with | some w => some (if v.cmp w == .gt then v else w) | none => some v) none

def Lit.run (d : Db) (bs : Array Binding) : Lit → Db × Array Binding
  | .simple s => s.run d bs
  | .agg res op vs body => bs.foldl (fun (d, out) b =>
      let (d, inner) := runSimples d #[b] body
      let distinct : Std.HashSet Tuple := inner.foldl (fun s ib => s.insert (vs.map fun v => ib.getD v (.nat 0))) {}
      match aggregate op (distinct.toList.filterMap (·.head?)) distinct.size with
      | none => (d, out)
      | some v => match b.get? res with
        | some w => (d, if w == v then out.push b else out)
        | none => (d, out.push (b.insert res v))) (d, #[])

/-- The head rows a rule gives; `delta` replaces the rows of its `k`-th literal (semi-naive). -/
def Rule.fire (d : Db) (r : Rule) (delta : Option (Nat × Rel) := none) : Db × Array Tuple :=
  let (d, bs) := (r.body.zip (List.range r.body.length)).foldl (fun (d, bs) (l, i) =>
    match delta, l with
    | some (k, rows), .simple (.pos a) =>
      if k == i then bs.foldl (fun (d, out) b => matchAtom d a b out (some rows)) (d, #[])
      else l.run d bs
    | _, _ => l.run d bs) (d, #[{}])
  (d, bs.filterMap fun b => r.head.args.mapM (·.value? b))

/-- One stratum to its fixpoint. -/
def stratum (d : Db) (rules : List Rule) (fuel : Nat) : Except String Db := Id.run do
  let preds := (rules.map (·.head.pred)).eraseDups
  let mut d := d
  let mut delta : Std.HashMap String Rel := {}
  for r in rules do
    let (d', rows) := r.fire d
    d := d'
    for t in rows do
      let (d', new) := d.add r.head.pred t
      d := d'
      if new then delta := pushAt delta r.head.pred t
  for _ in [0:fuel] do
    if delta.isEmpty then return .ok d
    let mut next : Std.HashMap String Rel := {}
    for r in rules do
      for (l, i) in r.body.zip (List.range r.body.length) do
        match l with
        | .simple (.pos a) =>
          if preds.contains a.pred then
            match delta.get? a.pred with
            | some rows =>
              let (d', out) := r.fire d (some (i, rows))
              d := d'
              for t in out do
                let (d', new) := d.add r.head.pred t
                d := d'
                if new then next := pushAt next r.head.pred t
            | none => pure ()
        | _ => pure ()
    delta := next
  return .error s!"datalog.fuel: no fixpoint within {fuel} rounds"

/-- Every derived relation of a checked program over the base relations. -/
def evaluate (base : List (String × Rel)) (prog : Program) (fuel : Nat := 100000) : Except String Db := do
  let baseNames := base.map (·.1)
  for r in prog.rules do r.check baseNames
  let s ← strata prog.rules
  let top := s.fold (fun m _ v => max m v) 0
  let mut d := Db.ofBase base
  for k in List.range (top + 1) do
    d ← stratum d (prog.rules.filter fun r => s.getD r.head.pred 0 == k) fuel
  return d

/-- The rows of a query, ordered and cut. -/
def answer (d : Db) (q : Query) : List Tuple :=
  let rows := (matchAtom d q.atom {} #[]).2.filterMap fun b => q.atom.args.mapM (·.value? b)
  let rows := (rows.foldl (fun (s : Std.HashSet Tuple) t => s.insert t) {}).toArray
  let colOf (v : String) : Option Nat := q.atom.args.findIdx? (· == .var v)
  let keys := q.order.filterMap fun (v, desc) => (colOf v).map (·, desc)
  let lexi (a b : Tuple) : Ordering := (a.zip b).foldl (fun o (x, y) => if o != .eq then o else x.cmp y) .eq
  let lt (a b : Tuple) : Bool :=
    let o := keys.foldl (fun o (i, desc) => if o != .eq then o else
      let c := (a.getD i (.nat 0)).cmp (b.getD i (.nat 0)); if desc then c.swap else c) Ordering.eq
    (if o != .eq then o else lexi a b) == .lt
  let sorted := (rows.qsort lt).toList
  match q.limit with | some n => sorted.take n | none => sorted


def Tuple.line (t : Tuple) : String := "\t".intercalate (t.map Val.show)

/-! ## Checks -/

private def runText (base : List (String × Rel)) (text : String) : Except String (List (List String)) := do
  let p ← parse text
  let d ← evaluate base p
  return p.queries.map fun q => (answer d q).map Tuple.line

private def edges : List (String × Rel) :=
  [("e", #[[.str "a", .str "b"], [.str "b", .str "c"], [.str "c", .str "d"], [.str "x", .str "b"]])]

-- recursion
#guard (runText edges "r(X, Y) :- e(X, Y). r(X, Z) :- e(X, Y), r(Y, Z). ? r(\"a\", Y).").toOption ==
  some [["a\tb", "a\tc", "a\td"]]
-- count, order, limit
#guard (runText edges "n(Y, N) :- e(_, Y), N = count X : e(X, Y). ? n(Y, N) order by N desc limit 1.").toOption == some [["b\t2"]]
-- negation, comparison, arithmetic
#guard (runText edges "s(X) :- e(X, _), !e(_, X). ? s(X).").toOption == some [["a", "x"]]
#guard (runText [("v", #[[.nat 3], [.nat 7]])] "w(Y) :- v(X), Y = X + 1, Y > 4. ? w(Y).").toOption == some [["8"]]
-- min and max take strings too
#guard (runText edges "m(Y, X) :- e(_, Y), X = min Z : (e(Z, Y)). ? m(\"b\", X).").toOption == some [["b\ta"]]
-- built-ins
#guard (runText [("f", #[[.str "a/b/c.ts"], [.str "a/x.ts"]])] "g(P) :- f(F), segments(F, 2, P), ends_with(F, \".ts\"). ? g(P).").toOption ==
  some [["a/b", "a/x.ts"]]
#guard routeTail "http:GET /api/shop/items/x" 2 == some "http:GET /items/x" && routeTail "http:GET /api" 1 == none
#guard routeMatch "http:DELETE /a/{}/b" "http:DELETE /a/x.y/b" && routeMatch "http:* /a" "http:GET /a" &&
  !routeMatch "http:GET /a/{}" "http:GET /a/x/y" && !routeMatch "http:GET /a" "http:POST /a"
-- refusals
#guard (match runText edges "p(X) :- !e(X, _)." with | .error e => e.startsWith "datalog.unsafe: line 1: variable X" | .ok _ => false)
#guard (match runText edges "p(X) :- e(X, _), !p(X)." with | .error e => e.startsWith "datalog.unstratifiable" | .ok _ => false)
#guard (match runText edges "e(X, X) :- e(X, _)." with | .error e => e.startsWith "datalog.reserved" | .ok _ => false)

end Noema.Query.Datalog
