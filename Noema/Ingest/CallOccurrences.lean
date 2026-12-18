import Noema.Core.Arr
import Noema.Ingest.IR

/-!
# Ordered direct uses in a scalar translation (WG-7225)

The compiler observer walks the elaborated bodies independently of the IR.
Lowering can insert applications, lets and guards, so the two routes need not
look alike. Check the full lowering and compare target lists by ordinal.
This preserves both route lists but does not establish the provenance of
individual arguments through normalization.

This is a structural obligation. It awards no execution or coverage credit.
-/
namespace Noema.Ingest.CallOccurrences

abbrev Route := List Nat
abbrev Sites := List (Route × String)
abbrev Compiler := List (String × Sites)

/-- Compiler sites are leaves of a left-to-right traversal. Two leaf
routes must diverge, with the earlier child visited first. -/
private def precedes : Route → Route → Bool
  | a :: as, b :: bs => if a == b then precedes as bs else decide (a < b)
  | _, _ => false

private def ordered (sites : Sites) : Bool :=
  (sites.zip sites.tail).all fun (a, b) => precedes a.1 b.1

structure Row where
  caller : ObjId
  source : Sites
  stored : Sites
  deriving DecidableEq

mutual
/-- Routes are root first. Tags distinguish function, argument, binder,
let value, let body, branches, and primitive arguments (tag 8 plus index). -/
def kernelSites (rev : Route) : Expr → Option Sites
  | .var _ | .lit _ => some []
  | .ref k [] => some [(rev.reverse, k)]
  | .fn _ [] _ b => kernelSites (2 :: rev) b
  | .app f a => do return (← kernelSites (0 :: rev) f) ++ (← kernelSites (1 :: rev) a)
  | .letE v b => do return (← kernelSites (3 :: rev) v) ++ (← kernelSites (4 :: rev) b)
  | .ite c t e => do
    return (← kernelSites (5 :: rev) c) ++ (← kernelSites (6 :: rev) t) ++
      (← kernelSites (7 :: rev) e)
  | .prim _ args => kernelArgs (8 :: rev) 0 args
  | _ => none
def kernelArgs (rev : Route) (i : Nat) : List Expr → Option Sites
  | [] => some []
  | e :: es => do return (← kernelSites (i :: rev) e) ++ (← kernelArgs rev (i+1) es)
end

private def scalar : IngestTy → Bool
  | .int | .nat => true
  | _ => false

mutual
private def direct (ds : List IngestDecl) : IngestTerm → Bool
  | .var _ | .natLit _ | .intLit _ | .boolLit _ => true
  | .letE _ v b => direct ds v && direct ds b
  -- Count static references in the guard and both branches, including
  -- every repeated operand. IngestTerm.refs and kernelSites use this order.
  | .ite c t e => direct ds c && direct ds t && direct ds e
  | .prim op args =>
    ["Nat.add", "Nat.sub", "Nat.mul", "Nat.div", "Nat.mod", "Nat.succ", "Nat.pred",
     "Nat.lt", "Nat.le", "Nat.eq", "Int.lt", "Int.le", "Int.eq",
     "Bool.not", "Bool.and", "Bool.or", "Bool.eq",
     "Int.add", "Int.sub", "Int.mul", "Int.div", "Int.mod", "Int.neg", "Int.negSucc",
     "Int.ofNat", "Int.toNat", "Int.natAbs"].contains op && directArgs ds args
  | .call n [] args =>
    (ds.any fun
      | .func m [] ps _ _ => m == n && ps.length == args.length
      | _ => false) && directArgs ds args
  | _ => false
private def directArgs (ds : List IngestDecl) : List IngestTerm → Bool
  | [] => true
  | a :: rest => direct ds a && directArgs ds rest
end

private def supported (ds : List IngestDecl) : IngestDecl → Bool
  | .func n [] ps r b => !n.isEmpty && scalar r && ps.all (scalar ·.2) && direct ds b
  | _ => false

def inspect (pre : String) (ds : List IngestDecl) (compiler : Compiler)
    (s : Snapshot) (d : IngestDecl) : Option Row := do
  guard (supported ds d)
  let key := objId pre d.name
  let source ← compiler.lookup d.name
  let .defn body ← s.get? key | none
  let stored ← kernelSites [] body.body
  guard (decide ((d.toObject pre (Sig.ofDecls ds)).toOption = some (key, .defn body)) &&
    decide (source.map Prod.fst).Nodup && decide (stored.map Prod.fst).Nodup &&
    decide (source.map Prod.snd = d.refs) &&
    decide (stored.map Prod.snd = d.refs.map (objId pre)) &&
    decide (stored.map Prod.snd = (SemObject.defn body).deps))
  return ⟨key, source, stored⟩

/-- Keep one row even for a leaf. Missing or unsupported rows refuse the
whole observation, never silently shorten the list. -/
def inventory (pre : String) (ds : List IngestDecl) (compiler : Compiler)
    (s : Snapshot) : Option (List Row) := do
  guard (!ds.isEmpty && decide (ds.map IngestDecl.name).Nodup &&
    decide (compiler.map Prod.fst = ds.map IngestDecl.name) &&
    compiler.all (fun row => ordered row.2))
  ds.mapM (inspect pre ds compiler s)

/-- A supplied census must reproduce both routes, in order, at every use. -/
def reconcile (pre : String) (ds : List IngestDecl) (compiler : Compiler)
    (s : Snapshot) (rows : List Row) : Bool :=
  decide (inventory pre ds compiler s = some rows)

def Corresponds (pre : String) (ds : List IngestDecl) (compiler : Compiler)
    (live : Snapshot) (d : IngestDecl) (r : Row) : Prop :=
  r.caller = objId pre d.name ∧ compiler.lookup d.name = some r.source ∧
  (r.source.map Prod.fst).Nodup ∧ (r.stored.map Prod.fst).Nodup ∧
  r.source.map Prod.snd = d.refs ∧ r.stored.map Prod.snd = d.refs.map (objId pre) ∧
  ∃ body, live.get? r.caller = some (.defn body) ∧
    (d.toObject pre (Sig.ofDecls ds)).toOption = some (r.caller, .defn body) ∧
    kernelSites [] body.body = some r.stored ∧ r.stored.map Prod.snd = (SemObject.defn body).deps

variable {pre : String} {ds : List IngestDecl} {compiler : Compiler}
  {s live : Snapshot} {rows : List Row}

private theorem one {d : IngestDecl} {r : Row}
    (bound : ∀ k o, s.get? k = some o → live.get? k = some o)
    (ok : inspect pre ds compiler s d = some r) : Corresponds pre ds compiler live d r := by
  simp only [inspect, Option.bind_eq_bind, Option.bind_eq_some_iff, guard, pure] at ok
  obtain ⟨_, _, src, lookup, obj, found, ok⟩ := ok
  cases obj <;> try contradiction
  simp only [Option.bind_eq_some_iff] at ok
  obtain ⟨stored, sites, _, checks, eq⟩ := ok
  split at checks <;> try contradiction
  next h =>
    simp only [Bool.and_eq_true, decide_eq_true_eq] at h
    obtain ⟨⟨⟨⟨⟨lowered, first⟩, second⟩, source⟩, targets⟩, all⟩ := h
    cases eq
    exact ⟨rfl, lookup, first, second, source, targets, _, bound _ _ found, lowered, sites, all⟩

private theorem each {xs : List IngestDecl}
    (bound : ∀ k o, s.get? k = some o → live.get? k = some o)
    (ok : xs.mapM (inspect pre ds compiler s) = some rows) :
    Forall2 (Corresponds pre ds compiler live) xs rows := by
  induction xs generalizing rows with
  | nil =>
    simp at ok
    subst rows
    exact .nil
  | cons d rest ih =>
    rw [List.mapM_cons] at ok
    cases hd : inspect pre ds compiler s d <;>
      cases more : rest.mapM (inspect pre ds compiler s) <;> simp [hd, more] at ok
    subst rows
    exact .cons (one bound hd) (ih more)

/-- Full canonical lookup equality transports every ordered pair of uses to
the live snapshot. The original compiler observation is an external input. -/
theorem reconcile_sound (bound : ∀ k o, s.get? k = some o → live.get? k = some o)
    (ok : reconcile pre ds compiler s rows = true) :
    ds ≠ [] ∧ (ds.map IngestDecl.name).Nodup ∧ compiler.map Prod.fst = ds.map IngestDecl.name ∧
      Forall2 (Corresponds pre ds compiler live) ds rows := by
  have pass := of_decide_eq_true ok
  simp only [inventory, guard] at pass
  split at pass <;> try contradiction
  next h =>
    simp at h
    exact ⟨h.1.1.1, h.1.1.2, h.1.2, each bound pass⟩

end Noema.Ingest.CallOccurrences
