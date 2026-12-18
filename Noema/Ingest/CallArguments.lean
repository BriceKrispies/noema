import Noema.Ingest.CallOccurrences

/-!
# Argument provenance for direct scalar calls (WG-7203)

The input is the extracted IR, before currying and de Bruijn conversion.
Use the ordinal reference rows to locate the head of each application in the
live body. Check each operand at its own route, with the binder context of
that application, including temporary lets introduced by primitive lowering.
This does not reconstruct argument provenance through frontend normalization.
-/
namespace Noema.Ingest.CallArguments
open CallOccurrences

structure Site where
  route : Route
  callee : String
  args : List IngestTerm

mutual
/-- Routes start at the IR body. Call operands use [1,i], primitive operands
use [8,i], and lets and conditionals use the same tags as kernelSites. -/
def sites (rev : Route) : IngestTerm → List Site
  | .call n [] args => ⟨rev.reverse, n, args⟩ :: operands (1 :: rev) 0 args
  | .prim _ args => operands (8 :: rev) 0 args
  | .letE _ v b => sites (3 :: rev) v ++ sites (4 :: rev) b
  | .ite c t e => sites (5 :: rev) c ++ sites (6 :: rev) t ++ sites (7 :: rev) e
  | _ => []
def operands (rev : Route) (i : Nat) : List IngestTerm → List Site
  | [] => []
  | e :: es => sites (i :: rev) e ++ operands rev (i+1) es
end

/-- Read the actual kernel term independently of the claimed operand. -/
def kernelAt (e : Expr) : Route → Option Expr
  | [] => some e
  | tag :: rest => match tag, e with
    | 0, .app f _ => kernelAt f rest
    | 1, .app _ a => kernelAt a rest
    | 2, .fn _ [] _ b => kernelAt b rest
    | 3, .letE v _ => kernelAt v rest
    | 4, .letE _ b => kernelAt b rest
    | 5, .ite c _ _ => kernelAt c rest
    | 6, .ite _ t _ => kernelAt t rest
    | 7, .ite _ _ f => kernelAt f rest
    | 8, .prim _ args => match rest with
      | i :: tail => do kernelAt (← args[i]?) tail
      | [] => none
    | _, _ => none

/-- Resolve binder names on the named term produced by the actual translator.
The curried parameters and their self binders are supplied by scope below. -/
def binders (e : NExpr) (ctx : List String) : Route → Option (List String)
  | [] => some ctx
  | tag :: rest => match tag, e with
    | 0, .app f _ => binders f ctx rest
    | 1, .app _ a => binders a ctx rest
    | 3, .letE _ v _ => binders v ctx rest
    | 4, .letE x _ b => binders b (x :: ctx) rest
    | 5, .ite c _ _ => binders c ctx rest
    | 6, .ite _ t _ => binders t ctx rest
    | 7, .ite _ _ f => binders f ctx rest
    | 8, .prim _ args => match rest with
      | i :: tail => do binders (← args[i]?) ctx tail
      | [] => none
    | _, _ => none

def scope (pre : String) (sg : Sig) (d : IngestDecl) (path : Route) : Option (List String) := do
  let .func _ [] ps _ b := d | none
  guard (path.take ps.length == List.replicate ps.length 2)
  let named ← (b.tr pre sg []).toOption
  binders named (ps.foldl (fun ctx p => p.1 :: "$self" :: ctx) []) (path.drop ps.length)

structure Argument where
  source : Route
  stored : Route
  term : Expr

structure Application where
  source : Route
  stored : Route
  args : List Argument

/-- Equal lengths and a relation at each ordinal. Neither side may be
silently shortened when the same target occurs more than once. -/
def Paired {α β : Type} (R : α → β → Prop) (xs : List α) (ys : List β) : Prop :=
  xs.length = ys.length ∧ ∀ p ∈ xs.zip ys, R p.1 p.2

instance {α β : Type} (R : α → β → Prop) [∀ a b, Decidable (R a b)] (xs : List α) (ys : List β) :
    Decidable (Paired R xs ys) := by unfold Paired; infer_instance

/-- A curried call on three operands has reference suffix [0,0,0] and
operand suffixes [0,0,1], [0,1], [1], in source order. -/
def Preserves (pre : String) (sg : Sig) (d : IngestDecl) (body : Expr) (s : Site)
    (app : Application) (arg : IngestTerm × Nat) (w : Argument) : Prop :=
  w.source = s.route ++ [1, arg.2] ∧
  w.stored = app.stored ++ List.replicate (s.args.length - arg.2 - 1) 0 ++ [1] ∧
  kernelAt body w.stored = some w.term ∧
  (do
    let ctx ← scope pre sg d app.stored
    let named ← (arg.1.tr pre sg []).toOption
    (named.toDB ctx).toOption) = some w.term

instance (pre sg d body s app arg w) : Decidable (Preserves pre sg d body s app arg w) := by
  unfold Preserves
  infer_instance

def Matches (pre : String) (sg : Sig) (d : IngestDecl) (body : Expr)
    (s : Site) (app : Application) : Prop :=
  app.source = s.route ∧
  kernelAt body (app.stored ++ List.replicate s.args.length 0) =
    some (.ref (objId pre s.callee) []) ∧
  Paired (Preserves pre sg d body s app) s.args.zipIdx app.args

instance (pre sg d body s app) : Decidable (Matches pre sg d body s app) := by
  unfold Matches
  infer_instance

def calls : IngestDecl → List Site
  | .func _ [] _ _ b => sites [] b
  | _ => []

private def allowed (x : String) : Bool := !x.isEmpty && !x.toList.contains '$'

mutual
private def closedTerm (ctx : List String) : IngestTerm → Bool
  | .var x => ctx.contains x
  | .natLit _ | .intLit _ | .boolLit _ => true
  | .call _ [] args | .prim _ args => closedArgs ctx args
  | .letE x v b =>
    allowed x && !ctx.contains x && closedTerm ctx v && closedTerm (x :: ctx) b
  | .ite c t e => closedTerm ctx c && closedTerm ctx t && closedTerm ctx e
  | _ => false
private def closedArgs (ctx : List String) : List IngestTerm → Bool
  | [] => true
  | a :: rest => closedTerm ctx a && closedArgs ctx rest
end

/-- Establish closure before lowering so a generated binder such as $a or
$self can neither shadow an IR binder nor capture a free IR variable. -/
def hygienic : IngestDecl → Bool
  | .func _ [] ps _ b =>
    let ctx := ps.map Prod.fst
    ctx.all allowed && decide ctx.Nodup && closedTerm ctx b
  | _ => false

/-- Every IR call must account for exactly its reference in the existing
inventory. The spine length is fixed by the IR arity, not by the report. -/
def AccountsFor (pre : String) (ds : List IngestDecl) (d : IngestDecl) (r : Row)
    (body : Expr) (apps : List Application) : Prop :=
  hygienic d = true ∧
  Paired (Matches pre (Sig.ofDecls ds) d body) (calls d) apps ∧
  r.stored = ((calls d).zip apps).map fun (s, a) =>
    (a.stored ++ List.replicate s.args.length 0, objId pre s.callee)

instance (pre ds d r body apps) : Decidable (AccountsFor pre ds d r body apps) := by
  unfold AccountsFor
  infer_instance

def check (pre : String) (ds : List IngestDecl) (d : IngestDecl) (r : Row)
    (apps : List Application) : Bool :=
  match (d.toObject pre (Sig.ofDecls ds)).toOption with
  | some (_, .defn decl) => decide (AccountsFor pre ds d r decl.body apps)
  | _ => false

/-- Obtain the exact live definition from the existing occurrence theorem.
The report cannot choose the expression against which it is judged. -/
private theorem check_sound {pre : String} {ds : List IngestDecl} {compiler : Compiler}
    {live : Snapshot} {d : IngestDecl} {r : Row} {apps : List Application}
    (linked : Corresponds pre ds compiler live d r)
    (ok : check pre ds d r apps = true) :
    ∃ decl, live.get? (objId pre d.name) = some (.defn decl) ∧
      (d.toObject pre (Sig.ofDecls ds)).toOption = some (objId pre d.name, .defn decl) ∧
      AccountsFor pre ds d r decl.body apps := by
  obtain ⟨caller, _, _, _, _, _, decl, lookup, lower, _⟩ := linked
  rw [check, lower] at ok
  rw [caller] at lookup lower
  exact ⟨decl, lookup, lower, of_decide_eq_true ok⟩

def replay (pre : String) (ds : List IngestDecl) (compiler : Compiler)
    (s : Snapshot) (rows : List Row) (reports : List (List Application)) : Bool :=
  reconcile pre ds compiler s rows &&
  decide (Paired (fun p apps => check pre ds p.1 p.2 apps = true) (ds.zip rows) reports)

private theorem fromZip {α β : Type} {R : α → β → Prop} {xs : List α} {ys : List β}
    (h : Forall2 R xs ys) {p : α × β} (hp : p ∈ xs.zip ys) : R p.1 p.2 := by
  induction h with
  | nil => simp at hp
  | cons head _ ih =>
    rw [List.zip_cons_cons, List.mem_cons] at hp
    rcases hp with rfl | hp
    · exact head
    · exact ih hp

def Verified (pre : String) (ds : List IngestDecl) (compiler : Compiler) (live : Snapshot)
    (p : IngestDecl × Row) (apps : List Application) : Prop :=
  Corresponds pre ds compiler live p.1 p.2 ∧
  ∃ decl, live.get? (objId pre p.1.name) = some (.defn decl) ∧
    (p.1.toObject pre (Sig.ofDecls ds)).toOption = some (objId pre p.1.name, .defn decl) ∧
    AccountsFor pre ds p.1 p.2 decl.body apps

/-- A complete replay covers every declaration, call and operand in order.
The compiler route is an external observation. Operand provenance starts
at each extracted call, including repeated uses of the same target. -/
theorem replay_sound {pre : String} {ds : List IngestDecl} {compiler : Compiler}
    {s live : Snapshot} {rows : List Row} {reports : List (List Application)}
    (bound : ∀ k o, s.get? k = some o → live.get? k = some o)
    (ok : replay pre ds compiler s rows reports = true) :
    ds ≠ [] ∧ ds.length = rows.length ∧
      Paired (Verified pre ds compiler live) (ds.zip rows) reports := by
  simp only [replay, Bool.and_eq_true, decide_eq_true_eq] at ok
  obtain ⟨nonempty, _, _, linked⟩ := reconcile_sound bound ok.1
  refine ⟨nonempty, forall2_length linked, ok.2.1, ?_⟩
  intro p hp
  have h := fromZip linked (List.of_mem_zip hp).1
  exact ⟨h, check_sound h (ok.2.2 p hp)⟩

end Noema.Ingest.CallArguments
