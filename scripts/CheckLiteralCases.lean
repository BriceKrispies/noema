import NoemaShell.Ingest

/-! WG-7202. Check the ordered tests and captured values of compiler literal matches. -/
namespace LiteralCasesChecks

open Lean Meta Noema.Ingest NoemaShell.Ingest

@[reducible] def retain (_ : String) (value : String) : String := value

def select (outer key : String) : String :=
  match key with
  | "λ" => retain key outer
  | "" => "empty"
  | other => other

def mark (c : Char) : Bool :=
  match c with
  | 'π' => true
  | _ => false

private def selected : Noema.DefDecl :=
  let eq (s : String) : Noema.Expr := .prim .strEq [.var 0, .lit (.str s)]
  ⟨0, .arrow .str [] (.arrow .str [] .str),
    .fn .str [] (.arrow .str [] .str) (.fn .str [] .str
      (.ite (eq "λ") (.app (.app (.ref "check.LiteralCasesChecks.retain" []) (.var 0)) (.var 2))
        (.ite (eq "") (.lit (.str "empty")) (.var 0))))⟩

private def marked : Noema.DefDecl :=
  ⟨0, .arrow .char [] .bool, .fn .char [] .bool
    (.ite (.prim (.charCmp .eq) [.var 0, .lit (.char 'π')])
      (.lit (.bool true)) (.lit (.bool false)))⟩

private def checkLowering : MetaM Unit := do
  let extracted ← ingest [``select, ``mark]
  unless extracted.unsupported.isEmpty do
    throwError "literal match extraction failed: {extracted.unsupported.map (·.reason)}"
  let .ok entries := translate "check" extracted.decls
    | throwError "could not lower literal matches"
  let helper : Noema.DefDecl :=
    ⟨0, .arrow .str [] (.arrow .str [] .str),
      .fn .str [] (.arrow .str [] .str) (.fn .str [] .str (.var 0))⟩
  for (n, expected) in [(``select, selected), (``mark, marked), (``retain, helper)] do
    let some (.defn actual) := entries.lookup ("check." ++ irName n)
      | throwError "missing lowered definition {n}"
    unless actual = expected do
      throwError "changed literal branches or captures in {n}: {repr actual}"

def keepProof {p : Prop} (_ : p) (s : String) : String := s

def usedNegative (x : String) : String :=
  dite (x = "a") (@Eq.ndrec_symm String "a" (fun _ => String) "yes" x)
    (fun h => keepProof h x)

def usedPositive (x : String) : String :=
  dite (x = "a") (fun h => keepProof h "yes") (fun _ => x)

def dependent (x : String) : Fin (x.length + 1) :=
  dite (x = "a") (@Eq.ndrec_symm String "a" (fun t => Fin (t.length + 1)) 0 x)
    (fun _ => ⟨0, Nat.zero_lt_succ _⟩)

opaque otherDecision (x : String) : Decidable (x = "a") := inferInstance

def noncanonical (x : String) : String :=
  @dite String (x = "a") (otherDecision x)
    (@Eq.ndrec_symm String "a" (fun _ => String) "yes" x) (fun _ => x)

def nonliteral (x y : String) : String :=
  dite (x = y) (@Eq.ndrec_symm String y (fun _ => String) "yes" x) (fun _ => x)

-- The endpoint is definitionally equal, but differs from the literal in the test.
def mismatched (x : String) : String :=
  dite (x = "a") (@Eq.ndrec_symm String (id "a") (fun _ => String) "yes" x) (fun _ => x)

private def refuse (e : Expr) (head reason : String) : MetaM Unit := do
  let (result, _) ← ((tr [] e).run).run {}
  let .error u := result | throwError "accepted unsupported literal match {e}"
  unless u.head == head && u.reason == reason do
    throwError "unexpected literal match refusal: {u.head} {u.reason}"

private def checkRefusal (n : Name) (reason : String) (head := "dite") : MetaM Unit := do
  let dv ← getConstInfoDefn n
  lambdaTelescope dv.value fun _ e => do
    check e
    refuse e head reason

-- Check arity and type guards directly. Lean would reject the malformed branch
-- applications before they could occur in a checked definition.
private def checkShape : MetaM Unit := do
  let dv ← getConstInfoDefn ``usedNegative
  lambdaTelescope dv.value fun _ e => do
    let e := e.consumeMData
    let [result, test, inst, yes, _] := e.getAppArgs.toList
      | throwError "expected a saturated dependent conditional"
    let start := mkApp3 e.getAppFn result test inst
    let incomplete := mkApp start yes
    check incomplete
    refuse incomplete "dite" "expected a saturated literal match"
    let fallback := mkLambda `h .default (mkNot test) (mkStrLit "no")
    let .app short _ := yes | throwError "expected a transport application"
    refuse (mkApp2 start short fallback) "dite"
      "expected transport awaiting only the equality proof"
    let wrong := mkLambda `h .default (mkNot test) (mkConst ``Bool.true)
    refuse (mkApp incomplete wrong) "dite" "literal match type mismatch"

run_meta do
  checkLowering
  checkShape
  checkRefusal ``usedNegative "proof-dependent literal fallback"
  checkRefusal ``usedPositive "expected literal equality transport"
  checkRefusal ``dependent "dependent literal transport motive"
  checkRefusal ``noncanonical "non-canonical literal equality decision" "Decidable"
  checkRefusal ``nonliteral "expected a literal pattern"
  checkRefusal ``mismatched "literal transport endpoints differ"

end LiteralCasesChecks
