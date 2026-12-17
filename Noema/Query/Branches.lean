import Noema.Core.Machine
import Noema.Core.Check
import Noema.Incr.Index
import Lean.Data.Json
import Std.Data.HashSet

/-! Path evidence over immutable kernel expressions. Only necessary conditions
are propagated. A proof of exclusion may discard unknown conjuncts, never
assume them false. Observations use the reference machine. -/
namespace Noema.Query.Branches

abbrev Json := Lean.Json

inductive Bound where
  | lower (n : Int)
  | upper (n : Int)
  | equal (n : Int)
  | except (n : Int)

def Bound.holds (x : Int) : Bound → Prop
  | .lower n => n ≤ x
  | .upper n => x ≤ n
  | .equal n => x = n
  | .except n => x ≠ n

def Bound.clash : Bound → Bound → Bool
  | .lower l, .upper h | .upper h, .lower l
  | .lower l, .equal h | .equal h, .lower l
  | .equal l, .upper h | .upper h, .equal l => decide (h < l)
  | .equal a, .equal b => a != b
  | .equal a, .except b | .except b, .equal a => a == b
  | _, _ => false

/-- The contradiction checker rejects only pairs with no common integer. -/
theorem clash_sound (a b : Bound) (h : a.clash b = true) (x : Int) :
    ¬ (a.holds x ∧ b.holds x) := by
  cases a <;> cases b <;> simp [Bound.clash, Bound.holds] at * <;> omega

def describe : Bound → String
  | .lower n => s!"≥ {n}"
  | .upper n => s!"≤ {n}"
  | .equal n => s!"= {n}"
  | .except n => s!"≠ {n}"

structure Fact where
  binding : String
  bound : Bound
  edge : String

def Fact.json (f : Fact) : Json := Lean.Json.mkObj [
  ("binding",.str f.binding),("constraint",.str (describe f.bound)),("edge",.str f.edge)]

private def conflict (fs : List Fact) : Option (Fact × Fact) := Id.run do
  for a in fs do
    for b in fs do
      if a.binding == b.binding && a.bound.clash b.bound then return some (a,b)
  return none

structure Guard where
  id : String
  arm : String
  test : String
  facts : List Fact

abbrev Path := List Guard
abbrev Env := List String

def contradiction (path : Path) : Option (Fact × Fact) :=
  conflict (path.flatMap Guard.facts)

private def known (id : String) (actual expected : Int) : List Fact :=
  [⟨id ++ "/constant",.equal actual,id⟩,⟨id ++ "/constant",.equal expected,id⟩]

private def bit (b : Bool) : Int := if b then 1 else 0

private def atom (env : Env) (edge : String) (i : Nat) (b : Bound) : List Fact :=
  match env[i]? with
  | none => []
  | some x => [⟨x,b,edge⟩]

-- Only the exact, unbounded integer primitives have these semantics.
-- Never use machine-word or floating point operations as integer predicates.
private def need (env : Env) (edge : String) (want : Bool) : Expr → List Fact
  | .lit (.bool b) => if b == want then [] else known edge (bit b) (bit want)
  | .var i => atom env edge i (.equal (bit want))
  | .prim .boolNot [a] => need env edge (!want) a
  | .prim .boolAnd [a,b] => if want then need env edge true a ++ need env edge true b else []
  | .prim .boolOr [a,b] => if want then [] else need env edge false a ++ need env edge false b
  | .prim .intLt [.var i, .lit (.int n)] =>
    atom env edge i (if want then .upper (n-1) else .lower n)
  | .prim .intLe [.var i, .lit (.int n)] =>
    atom env edge i (if want then .upper n else .lower (n+1))
  | .prim .intLt [.lit (.int n), .var i] =>
    atom env edge i (if want then .lower (n+1) else .upper n)
  | .prim .intLe [.lit (.int n), .var i] =>
    atom env edge i (if want then .lower n else .upper (n-1))
  | .prim .intEq [.var i, .lit (.int n)] | .prim .intEq [.lit (.int n), .var i] =>
    atom env edge i (if want then .equal n else .except n)
  | .prim .boolEq [.var i, .lit (.bool b)] | .prim .boolEq [.lit (.bool b), .var i] =>
    atom env edge i (.equal (bit (want == b)))
  | .prim p [.lit a,.lit b] =>
    match p.eval [a,b] with
    | .ok (.bool b') => if b' == want then [] else known edge (bit b') (bit want)
    | _ => []
  | _ => []

private def tagFacts (env : Env) (id : String) (k : Nat) : Expr → List Fact
  | .con _ _ j _ => if j == k then [] else known id j k
  | .var i => atom env id i (.equal k)
  | _ => []

-- A marker is an identity conditional. Its untaken arm applies unit as
-- a function, a shape impossible in a checked input even after type substitution.
-- It exists only in the ephemeral observer and is stripped before stepping.
private def marker := "noema.branch.probe/"
private def mark (id : String) (e : Expr) : Expr :=
  .ite (.lit (.bool true)) e (.app (.lit .unit) (.lit (.str (marker ++ id))))

-- A repeated expression need not repeat its answer. Only reuse a successful
-- boolean test in the *same environment*, with a kernel derivation under
-- the empty effect row. Clear comparisons on every lexical frame change.
private structure Scope where
  program : Program
  types : List Ty := []
  tests : List (Expr × String × Bool) := []

private def repeated (s : Scope) (c : Expr) (edge : String) (want : Bool) : List Fact := Id.run do
  for (prior,site,taken) in s.tests do
    if want != taken && Expr.beq c prior then
      if let .ok .bool := Check.infer s.program s.types [] c then
        let name := site ++ "/pure-test"
        return [⟨name,.equal (bit taken),site⟩,⟨name,.equal (bit want),edge⟩]
  return []

private abbrev Walk := Expr × Array Path

mutual
private def walk (sco : Scope) (env : Env) (path : Path) (loc : String) : Expr → Walk
  | .fn a eff b body =>
    let (x,ps) := walk { program := sco.program, types := a :: .arrow a eff b :: sco.types }
      ((loc ++ "/arg") :: (loc ++ "/self") :: env) path (loc ++ "/body") body
    (.fn a eff b x, ps)
  | .letE v body =>
    let (x,ps) := walk sco env path (loc ++ "/value") v
    let (y,qs) := walk { program := sco.program } ((loc ++ "/binding") :: env) path (loc ++ "/body") body
    (.letE x y,ps ++ qs)
  | .ite c t e =>
    let (x,ps) := walk sco env path (loc ++ "/test") c
    let yes := loc ++ "/T"
    let no := loc ++ "/F"
    let pt := (⟨yes,"T",c.fmt,need env yes true c ++ repeated sco c yes true⟩ : Guard) :: path
    let pf := (⟨no,"F",c.fmt,need env no false c ++ repeated sco c no false⟩ : Guard) :: path
    let (y,qs) := walk { sco with tests := (c,yes,true) :: sco.tests } env pt yes t
    let (z,rs) := walk { sco with tests := (c,no,false) :: sco.tests } env pf no e
    (.ite x (mark yes y) (mark no z),ps ++ #[pt,pf] ++ qs ++ rs)
  | .case s alts =>
    let (x,ps) := walk sco env path (loc ++ "/test") s
    let (ys,qs) := walkList sco env path loc (some s) 0 alts
    (.case x ys,ps ++ qs)
  | .app f a =>
    let (x,ps) := walk sco env path (loc ++ "/fn") f
    let (y,qs) := walk sco env path (loc ++ "/arg") a
    (.app x y,ps ++ qs)
  | .con t ts k xs =>
    let (ys,ps) := walkList sco env path loc none 0 xs
    (.con t ts k ys,ps)
  | .prim p xs =>
    let (ys,ps) := walkList sco env path loc none 0 xs
    (.prim p ys,ps)
  | .perform op a =>
    let (x,ps) := walk sco env path (loc ++ "/payload") a
    (.perform op x,ps)
  | x => (x,#[])
private def walkList (sco : Scope) (env : Env) (path : Path) (loc : String) (scrut : Option Expr) (i : Nat) :
    List Expr → List Expr × Array Path
  | [] => ([], #[])
  | x :: xs =>
    let (y,ps) := match scrut with
      | none => walk sco env path (loc ++ "/" ++ toString i) x
      | some s =>
        let arm := "case:" ++ toString i
        let id := loc ++ "/" ++ arm
        let branch := (⟨id,arm,s.fmt,tagFacts env id i s⟩ : Guard) :: path
        -- Each constructor pushes a different number of fields. Forget
        -- preexisting variable numbers until fresh lexical bindings appear.
        let (z,qs) := walk { program := sco.program } [] branch id x
        (mark id z,#[branch] ++ qs)
    let (ys,rs) := walkList sco env path loc scrut (i+1) xs
    (y :: ys,ps ++ rs)
end

structure Plan where
  name : String
  paths : Array Path
  program : Program

def plan (p : Program) (name : String) : Except String Plan := do
  let some d := p.def? name | throw s!"unknown definition {name}"
  let (body,paths) := walk { program := p } [] [] "root" d.body
  let probe := { d with body := body }
  let instrumented := { p with def? := fun key => if key == name then some probe else p.def? key }
  return ⟨name,paths,instrumented⟩

structure Trace where
  hits : Array String := #[]
  truncated : Bool := false
  deriving Inhabited

-- Restrict the side channel to the unique marker shape. Counting a hit on entry
-- also records branches that subsequently request an effect or fail.
private def entering (c : Config) (t : Trace) : Config × Trace :=
  match c with
  | .eval (.ite (.lit (.bool true)) e (.app (.lit .unit) (.lit (.str key)))) env k =>
    if key.startsWith marker then
      let trace := if t.hits.size < 4096 then { t with hits := t.hits.push (key.drop marker.length).toString }
        else { t with truncated := true }
      (.eval e env k,trace)
    else (c,t)
  | _ => (c,t)

def traceRun (p : Program) : Nat → Config → Trace → Outcome × Trace
  | 0, c, t => (.exhausted c,t)
  | n+1, c, t =>
    let (c',t') := entering c t
    match step p c' with
    | .next next => traceRun p n next t'
    | .done v => (.value v,t')
    | .request op v k => (.request op v k,t')
    | .failed m => (.failed m,t')
    | .stuck m => (.stuck m,t')

structure Observation where
  id : String
  trace : Trace
  outcome : String
  input : Json
  complete : Bool

private def guardJson (g : Guard) : Json :=
  Lean.Json.mkObj [("edge",.str g.id),("arm",.str g.arm),("expression",.str g.test),
    ("constraints",Lean.toJson (g.facts.map Fact.json))]

def report (pl : Plan) (runs : Array Observation) (deadOnly := false) : Except String Json := do
  let mut rows := #[]
  let mut byEdge : Std.HashMap String (Array String) := {}
  let mut traces := #[]
  for r in runs do
    for edge in (Std.HashSet.ofArray r.trace.hits) do
      byEdge := byEdge.insert edge ((byEdge.getD edge #[]).push r.id)
    traces := traces.push (Lean.Json.mkObj [("id",.str r.id),("input",r.input),
      ("outcome",.str r.outcome),("trace",Lean.toJson r.trace.hits),
      ("complete",.bool (r.complete && !r.trace.truncated)),("truncated",.bool r.trace.truncated)])
  let sampled := runs.any fun r => r.complete && !r.trace.truncated
  for path in pl.paths do
    let some g := path.head? | throw "empty branch path"
    let evidence := contradiction path
    let witnesses := byEdge.getD g.id #[]
    if evidence.isSome && !witnesses.isEmpty then
      throw s!"branch proof contradicted by execution: {g.id} {witnesses}"
    if deadOnly && evidence.isNone then continue
    let status := if evidence.isSome then "proven-unreachable"
      else if !witnesses.isEmpty then "witnessed-reachable"
      else if sampled then "unobserved" else "unknown"
    let certificate := match evidence with
      | some (a,b) => Lean.Json.arr #[a.json,b.json]
      | none => Lean.Json.null
    rows := rows.push (Lean.Json.mkObj [("id",.str g.id),("arm",.str g.arm),("status",.str status),
      ("conditions",Lean.toJson (path.reverse.map guardJson)),("conflict",certificate),
      ("witnesses",Lean.toJson witnesses)])
  return Lean.Json.mkObj [("definition",.str pl.name),("branches",.arr rows),("cases",.arr traces),
    ("totalArms",Lean.toJson pl.paths.size)]


private def scalar (j : Json) : Except String Lit := do
  match j with
  | .bool b => return .bool b
  | .str s => return .str s
  | .null => return .unit
  | .num _ => return .int (← j.getInt?)
  | _ => throw "expected an integer, boolean, string or null (unit)"

private def replay (p : Program) (c : Config) (trace : Trace) :
    List Json → Except String (Outcome × Trace)
  | [] => pure (traceRun p 200000 c trace)
  | a :: rest => do
    let (.request op _ k,t) := traceRun p 200000 c trace | throw "unused effect responses"
    let some decl := p.eff? op | throw s!"unknown effect {op}"
    let v ← scalar a
    unless v.ty == decl.res do throw s!"wrong response type for {op}"
    replay p (resume k (.lit v)) t rest

private def sample (pl : Plan) (input : Json) : Except String Observation := do
  let some d := pl.program.def? pl.name | throw "missing target"
  if d.params != 0 then throw "generic samples require a monomorphic wrapper"
  let id ← input.getObjValAs? String "id"
  let args ← input.getObjValAs? (List Json) "args"
  let answers ← match input.getObjVal? "answers" with
    | .ok a => Lean.fromJson? (α := List Json) a
    | .error _ => pure []
  if answers.length > 128 then throw "at most 128 effect responses per case"
  let mut e := Expr.ref pl.name []
  let mut ty := d.ty
  for arg in args do
    let .arrow dom _ cod := ty | throw s!"too many arguments for {pl.name}"
    let v ← scalar arg
    unless v.ty == dom do throw s!"wrong argument type for {pl.name}, expected {dom}"
    e := .app e (.lit v)
    ty := cod
  if let .arrow .. := ty then throw s!"missing arguments for {pl.name}"
  let (result,t) ← replay pl.program (.eval e [] []) {} answers
  let (text,complete) := match result with
    | .value (.lit l) => ("value: " ++ reprStr l,true)
    | .value _ => ("value",true)
    | .failed msg => ("failure: " ++ msg,true)
    | .request op .. => ("request: " ++ op,false)
    | .exhausted _ => ("fuel exhausted",false)
    | .stuck msg => ("stuck: " ++ msg,false)
  return ⟨id,t,text,input,complete⟩

def analyze (p : Program) (name : String) (input : Option String) (deadOnly : Bool) : Except String Json := do
  let pl ← plan p name
  let mut runs := #[]
  if let some text := input then
    let cases ← (← Lean.Json.parse text).getArr?
    if cases.isEmpty then throw "empty case list"
    let mut seen : Std.HashSet String := {}
    for row in cases do
      let r ← sample pl row
      if r.id.isEmpty || seen.contains r.id then throw "empty or duplicate case id"
      seen := seen.insert r.id
      runs := runs.push r
  report pl runs deadOnly

end Noema.Query.Branches
