import LeanElab.CallOccurrences
import Noema.Ingest.CallArguments

/-!
Direct Nat operands before frontend normalization (WG-7203).

The compiler walk reads definition bodies, using the frontend only to select
the declaration domain. The separately quoted IR must reproduce the ordered
calls, binder boundaries and operands. A variable denotes its lexical slot.
Binding values, primitive semantics and execution are separate obligations.
The macro and the choice of definitions remain trusted inputs.
-/
namespace LeanElab.CallOperands
open Lean Meta Elab Noema.Ingest
open NoemaShell.Ingest (ingest irName primArity0)

inductive Operand where
  | literal (value : Nat)
  | bound (index : Nat)
  deriving DecidableEq, ToExpr

inductive Event where
  | letValue
  | letBody
  | letEnd
  | call (target : String) (args : List Operand)
  deriving DecidableEq, ToExpr

abbrev Trace := List (List Nat × Event)
abbrev Observations := List (String × Nat × Trace)

private def references (events : Trace) : Noema.Ingest.CallOccurrences.Sites :=
  events.filterMap fun (route, event) => match event with
    | .call target _ => some (route, target)
    | _ => none

private def arity : Expr → Option Nat
  | .forallE _ ty rest _ => do
    guard (ty.consumeMData.isConstOf ``Nat)
    return (← arity rest) + 1
  | .mdata _ e => arity e
  | .const ``Nat [] => some 0
  | _ => none

private def atom (depth : Nat) (arg : Expr) : Option Operand := do
  let e := arg.consumeMData
  match e with
  | .bvar i =>
    guard (i < depth)
    return .bound i
  | .lit (.natVal n) => return .literal n
  | .const ``Nat.zero [] => return .literal 0
  | _ =>
    -- Reading the numeral index alone would accept a different OfNat instance.
    let some n := e.getAppArgs[1]?.bind Expr.rawNatLit? | none
    guard (e == mkNatLit n)
    return .literal n

/-- Accumulate arguments only down the function side of the same application.
An argument subtree starts a fresh spine. Keep the exact route to each head,
including metadata and implicit arguments, as in compiler_uses%. -/
private def walk (env : Environment) (names : List Name) (remaining depth : Nat)
    (rev : List Nat) (args : List Expr) : Expr → Option Trace
  | .mdata _ b => walk env names remaining depth (9 :: rev) args b
  | .lam _ t b _ => do
    guard (remaining > 0 && args.isEmpty && t.consumeMData.isConstOf ``Nat)
    walk env names (remaining-1) (depth+1) (3 :: rev) [] b
  | .app f a => do
    guard (remaining == 0)
    return (← walk env names 0 depth (0 :: rev) (a :: args) f) ++
      (← walk env names 0 depth (1 :: rev) [] a)
  | .letE _ t v b _ => do
    guard (remaining == 0 && args.isEmpty && t.consumeMData.isConstOf ``Nat)
    let value ← walk env names 0 depth (7 :: rev) [] v
    let body ← walk env names 0 (depth+1) (8 :: rev) [] b
    let path := rev.reverse
    return [(path, .letValue)] ++ value ++ [(path, .letBody)] ++ body ++ [(path, .letEnd)]
  | .const n us => do
    guard (remaining == 0)
    if !names.contains n then return []
    let some (.defnInfo d) := env.find? n | none
    guard (us.isEmpty && arity d.type == some args.length)
    return [(rev.reverse, .call (irName n) (← args.mapM (atom depth)))]
  | .bvar i => do
    guard (remaining == 0 && args.isEmpty && i < depth)
    return []
  | .lit (.natVal _) | .sort _ => do
    guard (remaining == 0 && args.isEmpty)
    return []
  | _ => none

/-- Reconcile this traversal with the existing observer, which independently
checks constant ownership, type annotations and the whole reference domain. -/
def observe (env : Environment) (names : List Name) (n : Name) : Option (Nat × Trace) := do
  let some (.defnInfo d) := env.find? n | none
  guard (names.contains n && irName n == n.toString && (irName n).toName == n &&
    d.levelParams.isEmpty && d.safety == .safe && !env.contains (n ++ `_unsafe_rec))
  let count ← arity d.type
  let sites ← (LeanElab.CallOccurrences.observeBody env names d.value).toOption
  let events ← walk env names count 0 [] [] d.value
  guard (references events == sites)
  return (count, events)

elab "compiler_operands% " ident:ident : term => do
  let root ← realizeGlobalConstNoOverloadWithInfo ident
  let ir ← ingest [root]
  let names := ir.decls.map (fun d => d.name.toName)
  unless ir.unsupported.isEmpty && names.contains root && decide names.Nodup do
    throwError "compiler_operands%: unsupported or incomplete closure for {root}"
  let env ← getEnv
  let rows ← names.mapM fun n => do
    let some row := observe env names n
      | throwError "compiler_operands%: unsupported signature, binder or operand in {n}"
    return (irName n, row)
  return toExpr rows

private def operand (ctx : List String) : IngestTerm → Option Operand
  | .natLit n => some (.literal n)
  | .var x => (ctx.findIdx? (· == x)).map Operand.bound
  | _ => none

mutual
private def events (ds : List IngestDecl) (ctx : List String) : IngestTerm → Option (List Event)
  | .var x => do
    guard (ctx.contains x)
    return []
  | .natLit _ => some []
  | .call n [] args => do
    let some (.func _ [] ps .nat _) := ds.find? (·.name == n) | none
    guard (args.length == ps.length)
    return [.call n (← args.mapM (operand ctx))]
  | .prim op args => do
    guard (["Nat.add", "Nat.sub", "Nat.mul", "Nat.div", "Nat.mod", "Nat.succ", "Nat.pred"].contains op &&
      args.length == primArity0 op)
    eventArgs ds ctx args
  | .ite (.prim "Nat.le" [a, b]) yes no => do
    -- Preserve structural occurrence order. The execution proof separately
    -- justifies the comparison and the branch that runs.
    return (← events ds ctx a) ++ (← events ds ctx b) ++ (← events ds ctx yes) ++ (← events ds ctx no)
  | .letE x v b => do
    return [.letValue] ++ (← events ds ctx v) ++ [.letBody] ++ (← events ds (x :: ctx) b) ++ [.letEnd]
  | _ => none
private def eventArgs (ds : List IngestDecl) (ctx : List String) :
    List IngestTerm → Option (List Event)
  | [] => some []
  | a :: rest => do return (← events ds ctx a) ++ (← eventArgs ds ctx rest)
end

def project (ds : List IngestDecl) : Option (List (String × Nat × List Event)) := do
  guard (!ds.isEmpty && decide (ds.map IngestDecl.name).Nodup)
  ds.mapM fun d => do
    let .func n [] ps .nat b := d | none
    let ctx := (ps.map Prod.fst).reverse
    guard (!n.isEmpty && ps.all (fun p => p.2 matches .nat) && CallArguments.hygienic d)
    return (n, ps.length, ← events ds ctx b)

abbrev Compiler := Noema.Ingest.CallOccurrences.Compiler

/-- Both equalities preserve declaration order and multiplicity. The projection
to the reference-only inventory retains every compiler route and target. -/
def Agrees (ds : List IngestDecl) (uses : Compiler) (obs : Observations) : Prop :=
  uses = obs.map (fun (n, _, trace) => (n, references trace)) ∧
  project ds = some (obs.map fun (n, k, trace) => (n, k, trace.map Prod.snd))

instance (ds uses obs) : Decidable (Agrees ds uses obs) := by
  unfold Agrees
  infer_instance

def check (ds : List IngestDecl) (uses : Compiler) (obs : Observations) : Bool :=
  decide (Agrees ds uses obs)

theorem check_sound {ds uses obs} (ok : check ds uses obs = true) : Agrees ds uses obs :=
  of_decide_eq_true ok

/-- Use the same IR and compiler rows on both sides of the frontend boundary. -/
theorem linked {pre : String} {ds : List IngestDecl} {uses : Compiler} {obs : Observations}
    {s live : Noema.Snapshot} {rows : List Noema.Ingest.CallOccurrences.Row}
    {reports : List (List CallArguments.Application)}
    (bound : ∀ k o, s.get? k = some o → live.get? k = some o)
    (front : check ds uses obs = true)
    (back : CallArguments.replay pre ds uses s rows reports = true) :
    Agrees ds uses obs ∧ ds ≠ [] ∧ ds.length = rows.length ∧
      CallArguments.Paired (CallArguments.Verified pre ds uses live) (ds.zip rows) reports :=
  ⟨check_sound front, CallArguments.replay_sound bound back⟩

end LeanElab.CallOperands
