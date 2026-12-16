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

/-- Built-in tests and functions: not relations, never heads. Each with its arity and the positions that must be bound
before it runs; the others it binds. -/
def builtinSigs : List (String × Nat × List Nat) :=
  [("starts_with", 2, [0, 1]), ("ends_with", 2, [0, 1]), ("contains", 2, [0, 1]), ("route_match", 2, [0, 1]),
   ("segments", 3, [0, 1]), ("route_tail", 3, [0, 1]), ("inside", 2, [0, 1]),
   ("eval_string", 2, [0]), ("route_join", 3, [0, 1]), ("route_fill", 4, [0, 1, 2]), ("display", 2, [0]),
   ("concat", 3, [0, 1]), ("strip_prefix", 3, [0, 1]), ("data_key", 3, [0, 1]),
   ("strip_suffix", 3, [0, 1]), ("split_at", 4, [0, 1]), ("route_norm", 2, [0]), ("lower", 2, [0])]

def builtins : List String := builtinSigs.map (·.1)

/-- The built-ins that build strings. They may not appear in a recursive component (decision 4 of
`docs/design/csharp-parity.md`), which keeps the set of strings a program can make finite. -/
def constructors : List String := ["eval_string", "route_join", "route_fill", "display", "concat", "data_key", "route_norm"]

/-- A key path as one string: each segment its length in characters, `:`, and its text, so any segment text is kept. -/
def encodeSegs (segs : List String) : String :=
  String.join (segs.map fun x => toString x.length ++ ":" ++ x)

/-- The segments `encodeSegs` wrote; `none` for a string it did not write. -/
def decodeSegs (s : String) : Option (List String) :=
  go s.length s.toList []
where
  go : Nat → List Char → List String → Option (List String)
    | _, [], acc => some acc.reverse
    | 0, _, _ => none
    | f + 1, cs, acc =>
      let digits := cs.takeWhile Char.isDigit
      match (String.ofList digits).toNat?, cs.drop digits.length with
      | some n, ':' :: rest => if rest.length < n then none else go f (rest.drop n) (String.ofList (rest.take n) :: acc)
      | _, _ => none

#guard decodeSegs (encodeSegs ["Depot", "a:b", "", "0"]) == some ["Depot", "a:b", "", "0"] && decodeSegs "" == some [] &&
  decodeSegs "3:ab" == none

/-- `eval_string`'s depth bound. -/
def evalDepth : Nat := 12

/-- The relation a rule file fills to make `eval_string` fold calls of a member: `fold_member(Member, Kind)`, Kind
`concat`, `join` (the first argument is the separator) or `format` (the first argument is the format text). The
evaluator names no member; which members fold is rule data. -/
def foldRel : String := "fold_member"

private structure FmtState where
  out : String := ""
  /-- 0 text, 1 after `{`, 2 inside a placeholder, 3 after `}` -/
  mode : Nat := 0
  buf : String := ""

/-- A format text with `{k}`, `{k,align}` and `{k:spec}` replaced by the k-th value (`{}` when there is none) and
`{{`, `}}` unescaped. A brace that opens no placeholder is kept. -/
def formatText (fmt : String) (vals : List String) : String :=
  let place (buf : String) : String :=
    let digits := buf.toList.takeWhile Char.isDigit
    let rest := buf.toList.dropWhile Char.isDigit
    match (String.ofList digits).toNat?, rest.head? with
    | some k, none => vals.getD k "{}"
    | some k, some c => if c == ':' || c == ',' then vals.getD k "{}" else "{" ++ buf ++ "}"
    | none, _ => "{" ++ buf ++ "}"
  let text (s : FmtState) (c : Char) : FmtState :=
    if c == '{' then { s with mode := 1 } else if c == '}' then { s with mode := 3 } else { s with out := s.out.push c }
  let st := fmt.toList.foldl (fun (s : FmtState) c =>
    match s.mode with
    | 1 => if c == '{' then { s with out := s.out.push '{', mode := 0 }
           else if c == '}' then { s with out := s.out ++ "{}", mode := 0 }
           else { s with mode := 2, buf := String.singleton c }
    | 2 => if c == '}' then { s with out := s.out ++ place s.buf, mode := 0, buf := "" } else { s with buf := s.buf.push c }
    | 3 => if c == '}' then { s with out := s.out.push '}', mode := 0 } else text { s with out := s.out.push '}', mode := 0 } c
    | _ => text s c) {}
  match st.mode with
  | 1 => st.out.push '{'
  | 2 => st.out ++ "{" ++ st.buf
  | 3 => st.out.push '}'
  | _ => st.out

#guard formatText "/api/{0}/items/{1:D4}" ["shop", "7"] == "/api/shop/items/7"
#guard formatText "{{x}} {0,5} {2} {a}" ["v"] == "{x} v {} {a}"
#guard formatText "tail {" [] == "tail {"

/-- A folded call's value from its argument values, by the kind its member is declared with. -/
def foldValues (kind : String) (vals : List String) : String :=
  match kind, vals with
  | "concat", vs => String.join vs
  | "join", sep :: vs => sep.intercalate vs
  | "format", fmt :: vs => formatText fmt vs
  | _, _ => "{}"

/-- A route template joined to a prefix: `~/` at the start of the template drops the prefix. -/
def routeJoin (a b : String) : String :=
  let segs (x : String) := (x.splitOn "/").filter (· != "")
  let parts := if b.startsWith "~/" then segs (b.drop 2).toString else segs a ++ segs b
  "/" ++ "/".intercalate parts

/-- Whether a route parameter's text (between its braces) names `name`: `name`, then nothing or a constraint (`:`),
a default (`=`) or the optional mark (`?`). -/
def paramNames (body name : String) : Bool :=
  body == name || [":", "=", "?"].any fun c => body.startsWith (name ++ c)

/-- A template with every `[name]` token, and every parameter `{name}` (with or without a constraint, default or
optional mark), replaced by `v`. -/
def routeFill (t name v : String) : String :=
  let t := t.replace ("[" ++ name ++ "]") v
  let parts := t.splitOn "{"
  match parts with
  | [] => t
  | first :: rest => rest.foldl (fun acc p =>
      match p.splitOn "}" with
      | body :: tail => if paramNames body name then acc ++ v ++ "}".intercalate tail else acc ++ "{" ++ p
      | [] => acc ++ "{" ++ p) first

/-- A route template as a path: `/` first, empty segments and a leading `~` dropped, every parameter `{...}` written
`{}`, the form endpoints are compared in (`http:GET /a/{}`). -/
def routeNorm (t : String) : String := Id.run do
  let segs := ((t.splitOn "/").filter (fun s => s != "" && s != "~"))
  let mut out := ""
  let mut depth := 0
  for c in ("/" ++ "/".intercalate segs).toList do
    if c == '{' then
      if depth == 0 then out := out ++ "{}"
      depth := depth + 1
    else if c == '}' then depth := depth - 1
    else if depth == 0 then out := out.push c
  return out

/-- `s` split at the first `sep`: the text before it and after it. -/
def splitAt (s sep : String) : Option (String × String) :=
  match s.splitOn sep with
  | h :: t@(_ :: _) => some (h, sep.intercalate t)
  | _ => none

/-- A `tref:` as written in source: without the prefix and without `global::`. -/
def displayRef (r : String) : String :=
  let x := if r.startsWith "tref:" then (r.drop 5).toString else r
  x.replace "global::" ""

#guard routeJoin "api/shop" "items/{id}" == "/api/shop/items/{id}" && routeJoin "api/" "~/health" == "/health" &&
  routeJoin "" "" == "/"
#guard routeFill "[controller]/{id}" "controller" "orders" == "orders/{id}"
#guard routeFill "{controller=Home}/{action:alpha?}/{id?}" "action" "Index" == "{controller=Home}/Index/{id?}" &&
  routeFill "{controllers}/{controller}" "controller" "x" == "{controllers}/x"
#guard routeNorm "~/api/{id:int}/x/{days:int=14}" == "/api/{}/x/{}" && routeNorm "" == "/" &&
  routeNorm "a//{p:regex({0,3})}" == "/a/{}"
#guard splitAt "T, Asm, V=1" ", " == some ("T", "Asm, V=1") && splitAt "ab" ":" == none
#guard displayRef "tref:global::Shop.Bus.IConsumer<global::Shop.Orders.Placed>" == "Shop.Bus.IConsumer<Shop.Orders.Placed>"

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
    match builtinSigs.find? (·.1 == a.pred) with
    | some (_, arity, ins) =>
      if a.args.length != arity then .error s!"{a.pred} takes {arity} arguments"
      else
        let need := ins.foldr (fun i acc => ((a.args[i]?).map Term.vars |>.getD []) ++ acc) []
        match need.find? (!bound.contains ·) with
        | some v => .error s!"variable {v} of {a.pred} is not bound"
        | none => .ok (bound ++ a.vars)
    | none => .ok (bound ++ a.vars)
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

/-- The built-ins a literal names. -/
def Lit.builtinsUsed : Lit → List String
  | .simple (.pos a) => if builtins.contains a.pred then [a.pred] else []
  | .simple _ => []
  | .agg _ _ _ body => body.filterMap fun
      | .pos a => if builtins.contains a.pred then some a.pred else none
      | _ => none

def Rule.builtinsUsed (r : Rule) : List String := r.body.flatMap Lit.builtinsUsed

/-- Whether a rule builds strings: it names a constructor built-in. -/
def Rule.constructs (r : Rule) : Bool := r.builtinsUsed.any (constructors.contains ·)

def Rule.check (base : List String) (r : Rule) : Except String Unit := do
  if base.contains r.head.pred || builtins.contains r.head.pred then
    throw s!"datalog.reserved: line {r.line}: {r.head.pred} is a base or built-in relation"
  let bound ← (r.body.foldlM (fun (b : List String) (l : Lit) => l.check b) ([] : List String)).mapError (s!"datalog.unsafe: line {r.line}: " ++ ·)
  match r.head.vars.find? (!bound.contains ·) with
  | some v => throw s!"datalog.unsafe: line {r.line}: head variable {v} is not bound"
  | none => pure ()

/-- Relations a literal reads, each with whether it must be complete first (negation, aggregate; `eval_string` reads
the whole of `fold_member`). -/
def Lit.deps : Lit → List (String × Bool)
  | .simple (.pos a) => if a.pred == "eval_string" then [(a.pred, false), (foldRel, true)] else [(a.pred, false)]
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

/-- The derived relations each head reads, directly. -/
def depGraph (rules : List Rule) : Std.HashMap String (List String) :=
  let heads := rules.map (·.head.pred)
  rules.foldl (fun g r =>
    let ds := (r.body.flatMap fun l => l.deps.map (·.1)).filter heads.contains
    g.insert r.head.pred ((g.getD r.head.pred []) ++ ds).eraseDups) {}

/-- The relations reachable from `p` in one step or more. -/
def reachable (g : Std.HashMap String (List String)) (p : String) : List String := Id.run do
  let mut seen : List String := []
  let mut todo := g.getD p []
  for _ in [0:g.size + 1] do
    let fresh := todo.filter (!seen.contains ·)
    if fresh.isEmpty then break
    seen := seen ++ fresh
    todo := (fresh.flatMap fun q => g.getD q []).eraseDups
  return seen

/-- Whether `p` is in a recursive component of the rules: it reaches itself. -/
def recursive (rules : List Rule) (p : String) : Bool := (reachable (depGraph rules) p).contains p

/-- Refuse a rule that builds strings in a recursive component (`datalog.constructs_in_recursion`). -/
def checkConstructs (rules : List Rule) : Except String Unit :=
  match rules.find? (fun r => r.constructs && recursive rules r.head.pred) with
  | some r => .error s!"datalog.constructs_in_recursion: line {r.line}: {r.head.pred} is recursive and builds strings ({", ".intercalate (r.builtinsUsed.filter constructors.contains)})"
  | none => .ok ()

/-- A program that passes the check has no string-building rule in a recursive component. -/
theorem checkConstructs_sound (rules : List Rule) (h : checkConstructs rules = .ok ()) :
    ∀ r ∈ rules, r.constructs = true → recursive rules r.head.pred = false := by
  intro r hr hc
  unfold checkConstructs at h
  cases hf : rules.find? (fun r => r.constructs && recursive rules r.head.pred) with
  | some r' => rw [hf] at h; cases h
  | none =>
    have := List.find?_eq_none.mp hf r hr
    simp only [hc, Bool.true_and] at this
    simpa using this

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

/-- The base relations as they come. A base relation is never a head, so it needs no set of its rows: a repeated row only
repeats a binding, and every head row and aggregate is taken as a set. -/
def Db.ofBase (base : List (String × Rel)) : Db :=
  { rels := base.foldl (fun m (p, rows) => if rows.isEmpty then m else m.insert p ((m.getD p #[]) ++ rows)) {} }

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

/-- The rows of `p` whose positions `pos` hold `key`. -/
def Db.lookup (d : Db) (p : String) (pos : List Nat) (key : Tuple) : Db × Rel :=
  let (d, m) := d.index p pos
  (d, m.getD key #[])

def strAt (t : Tuple) (i : Nat) : Option String := match t[i]? with | some (.str s) => some s | _ => none

/-- `Node` lies within `Ancestor`'s byte range in the same file (`node` rows). -/
def Db.inside (d : Db) (n a : String) : Db × Bool :=
  let (d, rn) := d.lookup "node" [0] [.str n]
  let (d, ra) := d.lookup "node" [0] [.str a]
  match rn[0]?, ra[0]? with
  | some [_, _, Val.str fn, Val.nat s, Val.nat e], some [_, _, Val.str fa, Val.nat s', Val.nat e'] =>
    (d, fn == fa && s' ≤ s && e ≤ e')
  | _, _ => (d, false)

/-- The one value of a node in a two-column relation, when it has exactly one. -/
def Db.single (d : Db) (p : String) (n : String) : Db × Option String :=
  let (d, rs) := d.lookup p [0] [.str n]
  (d, if rs.size == 1 then (rs[0]?).bind (strAt · 1) else none)

/-- The fold kind of a call node: the one kind `fold_member` gives the members the node resolves to (`resolves` holds
every `call` site and target), `none` when there is none or more than one. -/
def Db.foldKind (d : Db) (n : String) : Db × Option String :=
  let (d, decls) := d.lookup "resolves" [0] [.str n]
  let targets := (decls.toList.filterMap (strAt · 1)).eraseDups
  let (d, kinds) := targets.foldl (fun (d, acc) t =>
    let (d, rs) := d.lookup foldRel [0] [.str t]
    (d, acc ++ rs.toList.filterMap (strAt · 1))) (d, [])
  (d, match kinds.eraseDups with | [k] => some k | _ => none)

/-- The argument nodes of a call site in order (`arg` rows by position, then node). -/
def Db.argNodes (d : Db) (n : String) : Db × List String :=
  let (d, rows) := d.lookup "arg" [0] [.str n]
  let key (t : Tuple) : Nat × String := (match t[1]? with | some (Val.nat i) => i | _ => 0, (strAt t 3).getD "")
  let sorted := rows.toList.mergeSort fun a b => let x := key a; let y := key b; x.1 < y.1 || (x.1 == y.1 && x.2 ≤ y.2)
  (d, sorted.filterMap (strAt · 3))

/-- The string an expression node evaluates to, to depth `fuel`: its constant (`const_value`), its literal, a template's
text with `{}` for its holes (`@template`), the parts of a `+` or of parentheses, a call of a member a rule file
declares in `fold_member` folded over its arguments, or the single value assigned to what it resolves to. A part it
cannot know is `{}`. -/
def Db.evalString (d : Db) : Nat → String → Db × String
  | 0, _ => (d, "{}")
  | f + 1, n =>
    let (d, cv) := d.single "const_value" n
    match cv with
    | some v => (d, v)
    | none =>
    let (d, lv) := d.single "literal" n
    match lv with
    | some v => (d, v)
    | none =>
    let (d, tv) := d.single "@template" n
    match tv with
    | some v => (d, v)
    | none =>
    let (d, fk) := d.foldKind n
    match fk with
    | some kind =>
      let (d, args) := d.argNodes n
      let (d, vals) := args.foldl (fun (d, acc) a => let (d, v) := d.evalString f a; (d, acc ++ [v])) (d, [])
      (d, foldValues kind vals)
    | none =>
    let (d, kids) := d.lookup "child" [0] [.str n]
    let ks := (kids.qsort fun a b => (a[1]?.getD (Val.nat 0)).cmp (b[1]?.getD (Val.nat 0)) == .lt).toList.filterMap (strAt · 2)
    let textOf (d : Db) (x : String) : Db × Option String := d.single "text" x
    match ks with
    | [a, o, b] =>
      let (d, ot) := textOf d o
      let (d, at_) := textOf d a
      let (d, bt) := textOf d b
      if ot == some "+" then
        let (d, x) := d.evalString f a
        let (d, y) := d.evalString f b
        (d, x ++ y)
      else if at_ == some "(" && bt == some ")" then d.evalString f o
      else (d, "{}")
    | _ =>
      let (d, decl) := d.single "resolves" n
      match decl with
      | none => (d, "{}")
      | some s =>
        let (d, asg) := d.lookup "assign" [1] [.str s]
        match asg.toList with
        | [row] => match strAt row 2 with
          | some v => d.evalString f v
          | none => (d, "{}")
        | _ => (d, "{}")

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
  | "inside", [some (.str n), some (.str x)] => let (d, c) := d.inside n x; (d, if c then out.push b else out)
  | "eval_string", [some (.str n), _] =>
    let (d, v) := d.evalString evalDepth n
    (d, match unify b a.args [.str n, .str v] with | some b' => out.push b' | none => out)
  | "route_join", [some (.str x), some (.str y), _] =>
    (d, match unify b a.args [.str x, .str y, .str (routeJoin x y)] with | some b' => out.push b' | none => out)
  | "route_fill", [some (.str t), some (.str nm), some (.str v), _] =>
    (d, match unify b a.args [.str t, .str nm, .str v, .str (routeFill t nm v)] with | some b' => out.push b' | none => out)
  | "display", [some (.str r), _] =>
    (d, match unify b a.args [.str r, .str (displayRef r)] with | some b' => out.push b' | none => out)
  | "concat", [some (.str x), some (.str y), _] =>
    (d, match unify b a.args [.str x, .str y, .str (x ++ y)] with | some b' => out.push b' | none => out)
  | "strip_suffix", [some (.str x), some (.str p), _] =>
    if !x.endsWith p then (d, out) else
    (d, match unify b a.args [.str x, .str p, .str (x.take (x.length - p.length)).toString] with | some b' => out.push b' | none => out)
  | "split_at", [some (.str x), some (.str p), _, _] =>
    (d, match splitAt x p with
      | some (h, t) => match unify b a.args [.str x, .str p, .str h, .str t] with | some b' => out.push b' | none => out
      | none => out)
  | "route_norm", [some (.str t), _] =>
    (d, match unify b a.args [.str t, .str (routeNorm t)] with | some b' => out.push b' | none => out)
  | "lower", [some (.str t), _] =>
    (d, match unify b a.args [.str t, .str t.toLower] with | some b' => out.push b' | none => out)
  | "strip_prefix", [some (.str x), some (.str p), _] =>
    if !x.startsWith p then (d, out) else
    (d, match unify b a.args [.str x, .str p, .str (x.drop p.length).toString] with | some b' => out.push b' | none => out)
  | "data_key", [some (.str n), some (.str sep), _] =>
    let (d, v) := d.single "@datapath" n
    (d, match v.bind decodeSegs with
      | some segs => match unify b a.args [.str n, .str sep, .str (sep.intercalate segs)] with
        | some b' => out.push b' | none => out
      | none => out)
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
  checkConstructs prog.rules
  let s ← strata prog.rules
  let top := s.fold (fun m _ v => max m v) 0
  let mut d := Db.ofBase base
  for k in List.range (top + 1) do
    d ← stratum d (prog.rules.filter fun r => s.getD r.head.pred 0 == k) fuel
  return d

/-- A program the evaluator accepts builds no string in a recursive component (decision 4 of
`docs/design/csharp-parity.md`): the check is part of every evaluation. -/
theorem evaluate_no_constructs_in_recursion (base : List (String × Rel)) (prog : Program) (fuel : Nat) (d : Db)
    (h : evaluate base prog fuel = .ok d) :
    ∀ r ∈ prog.rules, r.constructs = true → recursive prog.rules r.head.pred = false := by
  apply checkConstructs_sound
  unfold evaluate at h
  simp only [bind, Except.bind] at h
  split at h
  · cases h
  · split at h
    · cases h
    · rename_i hc; exact hc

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
-- string built-ins: allowed outside recursion, refused inside it
#guard (runText edges "j(X, R) :- e(X, Y), route_join(X, Y, R). ? j(\"a\", R).").toOption == some [["a\t/a/b"]]
#guard (match runText edges "p(X) :- e(X, _). p(R) :- p(X), route_join(X, \"z\", R)." with
  | .error e => e.startsWith "datalog.constructs_in_recursion: line 1: p" | .ok _ => false)
#guard (match runText edges "q(R) :- route_join(X, \"a\", R), e(X, _)." with
  | .error e => e.startsWith "datalog.unsafe" | .ok _ => false)
-- eval_string: constants, `+`, parentheses, a single assignment followed through a resolved name
private def exprs : List (String × Rel) :=
  [("const_value", #[[.str "c1", .str "/api"]]),
   ("literal", #[[.str "l1", .str "/items"]]),
   ("child", #[[.str "p", .nat 0, .str "c1"], [.str "p", .nat 1, .str "op"], [.str "p", .nat 2, .str "id"],
               [.str "g", .nat 0, .str "lp"], [.str "g", .nat 1, .str "p"], [.str "g", .nat 2, .str "rp"]]),
   ("text", #[[.str "op", .str "+"], [.str "lp", .str "("], [.str "rp", .str ")"]]),
   ("resolves", #[[.str "id", .str "local:x"]]),
   ("assign", #[[.str "s1", .str "local:x", .str "l1"]]),
   ("n", #[[.str "g"], [.str "q"]])]
#guard (runText exprs "v(N, S) :- n(N), eval_string(N, S). ? v(N, S).").toOption == some [["g\t/api/items", "q\t{}"]]
-- concat, strip_prefix and data_key (NM-26): a key path joined with the rule's separator
private def keyed : List (String × Rel) :=
  [("@datapath", #[[.str "v", .str (encodeSegs ["Depot", "Plugins", "Formatter"])], [.str "r", .str ""]]),
   ("n", #[[.str "v"], [.str "r"], [.str "x"]])]
#guard (runText keyed "k(N, K) :- n(N), data_key(N, \":\", K). ? k(N, K).").toOption == some [["r\t", "v\tDepot:Plugins:Formatter"]]
#guard (runText edges "c(R) :- e(X, Y), concat(X, Y, R), strip_prefix(R, \"a\", T), T = \"b\". ? c(R).").toOption == some [["ab"]]
#guard (runText edges "c(H, T, N) :- e(X, _), X = \"a\", concat(X, \"/{id:int}\", R), split_at(R, \"/\", H, T), strip_suffix(R, \"/{id:int}\", X), route_norm(R, N). ? c(H, T, N).").toOption == some [["a\t{id:int}\t/a/{}"]]
-- lower (NM-39): the lower-case form, idempotent, so allowed in recursion
#guard (runText edges "c(L) :- e(X, Y), concat(X, \"/Home\", R), lower(R, L). p(X) :- e(X, _). p(L) :- p(X), lower(X, L). ? c(L).").toOption == some [["a/home", "b/home", "c/home", "x/home"]]
-- strip_suffix (NM-29): the text before a suffix, nothing when it does not end so
#guard (runText edges "c(T) :- e(X, Y), concat(X, Y, R), strip_suffix(R, \"b\", T). ? c(T).").toOption == some [["a", "x"]]
#guard (match runText edges "p(X) :- e(X, _). p(R) :- p(X), concat(X, \"z\", R)." with
  | .error e => e.startsWith "datalog.constructs_in_recursion" | .ok _ => false)
-- folding: calls `k` (concat of `c1`, `l1`) and `m` (format of `fm` with `c1`); nothing folds unless a rule file
-- declares the member in `fold_member`
private def calls : List (String × Rel) :=
  [("const_value", #[[.str "c1", .str "shop"], [.str "fm", .str "/api/{0}/items/{1:D}"]]),
   ("literal", #[[.str "l1", .str "/items"]]),
   ("resolves", #[[.str "k", .str "lib:core:M:Text.Cat(Text,Text)"], [.str "m", .str "lib:core:M:Text.Fmt(Text,Any)"]]),
   ("arg", #[[.str "k", .nat 1, .str "b", .str "l1"], [.str "k", .nat 0, .str "a", .str "c1"],
             [.str "m", .nat 0, .str "format", .str "fm"], [.str "m", .nat 1, .str "arg0", .str "c1"]]),
   ("n", #[[.str "k"], [.str "m"]])]
#guard (runText calls "v(N, S) :- n(N), eval_string(N, S). ? v(N, S).").toOption == some [["k\t{}", "m\t{}"]]
#guard (runText calls "fold_member(\"lib:core:M:Text.Cat(Text,Text)\", \"concat\").
fold_member(M, \"format\") :- resolves(_, M), contains(M, \":M:Text.Fmt(\").
v(N, S) :- n(N), eval_string(N, S). ? v(N, S).").toOption == some [["k\tshop/items", "m\t/api/shop/items/{}"]]

end Noema.Query.Datalog
