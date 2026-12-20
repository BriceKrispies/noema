import RustTranslate.Account
import Noema.Core.Machine

/-! Mutate a compiler export without changing its byte framing. This exercises
semantic validation beyond the NMRX decoder (WG-7275). -/
open RustMir RustTranslate

private def rejected (c : Crate) (reason : String) : IO Unit := do
  let .ok raw := RustMir.decode (RustMir.encode c) | throw (IO.userError "mutant codec failure")
  match Account.report #[raw] with
  | .error e => unless e.contains reason do throw (IO.userError s!"{reason}: got {e}")
  | .ok _ => throw (IO.userError s!"accepted invalid inventory: {reason}")

/-- WG-7290. Replace a real function by a nullary boolean probe. Use reads the
operand directly, while Not asks for its MIR type before reading it. Decode
each mutant again so both the header bit and operand tag pass through NMRX. -/
private def checkRuntimeFlags (c : Crate) : IO Unit := do
  let some b := c.bodies.find? (fun b => b.kind.val == 11 && b.sig.isSome)
    | throw (IO.userError "runtime check fixture needs a function")
  let some sg := b.sig | throw (IO.userError "missing function signature")
  let boolIx := c.types.length
  let probe := { b with
    sig := some { sg with tys := [boolIx], regions := [[]] }
    generics := ⟨0, [], []⟩, argCount := 0, locals := [⟨boolIx, true, b.span⟩], debug := [] }
  let cases : List (Fin 3 × String) :=
    [(0, "rvalue:ub-checks-unrecorded"), (1, "rvalue:contract-checks-unrecorded"), (2, "")]
  for flag in [false, true] do
    for negate in [false, true] do
      for (tag, refusal) in cases do
        let op := Operand.runtimeCheck tag
        let rhs := if negate then Rvalue.unary 0 op else Rvalue.use op
        let stmt : Stmt := ⟨b.span, .assign ⟨0, []⟩ rhs⟩
        let block : Block := ⟨false, [stmt], ⟨b.span, .return_⟩⟩
        let mutant := { c with
          overflowChecks := flag, types := c.types ++ [.bool]
          bodies := [{ probe with blocks := [block] }], promoted := [], instances := [] }
        let .ok raw := RustMir.decode (RustMir.encode mutant) | throw (IO.userError "runtime check codec failure")
        let some di := (CV.ofCrate raw).def? b.def_ | throw (IO.userError "missing probe identity")
        let db ← IO.ofExcept (Account.definitions #[raw])
        let label := s!"runtime check {tag.val}, overflow={flag}, negate={negate}"
        if refusal.isEmpty then
          let P : Noema.Program := {
            type? := fun _ => none, eff? := fun _ => none
            def? := fun d => (db.bodies.get? d).map (·.2.2) }
          let call := Noema.Expr.app (.ref (defName di) []) (.lit .unit)
          let (.value (.lit (.bool value)), _) := Noema.run P 100 (.start call)
            | throw (IO.userError s!"{label}: no boolean result")
          unless value == (flag != negate) do throw (IO.userError s!"{label}: got {value}")
        else
          let some [r] := db.rejected.get? di.path | throw (IO.userError s!"{label}: expected {refusal}")
          unless db.bodies.isEmpty && r.known && r.name == refusal do
            throw (IO.userError s!"{label}: expected only {refusal}, got {r.name}")

def main (args : List String) : IO Unit := do
  let [input] := args | throw (IO.userError "expected one compiler export")
  let .ok c := RustMir.decode (← IO.FS.readBinFile input) | throw (IO.userError "invalid compiler export")
  let b :: rest := c.bodies | throw (IO.userError "missing test body")
  let mutate := fun blocks => { c with bodies := { b with blocks } :: rest }
  let op := Operand.copy ⟨0, []⟩
  let one := fun (t : TermKind) => mutate [⟨false, [], ⟨0, t⟩⟩]
  rejected (mutate []) "missing entry block"
  for t in [TermKind.goto 1, .switchInt op [] 1, .switchInt op [(0, 1)] 0,
            .falseEdge 0 1, .falseUnwind 0 (.cleanup 1), .inlineAsm 0 [1] .unreachable] do
    rejected (one t) "invalid block target"
  let invalid := Resolution.intrinsic c.defs.length []
  rejected (one (.tailCall op [] invalid)) "missing callee identity"
  rejected (one (.call op [] ⟨0, []⟩ (some 0) .unreachable 0 invalid)) "missing callee identity"
  rejected { c with bodies := b :: c.bodies } "duplicate body identity"
  IO.println "Rust inventory rejected malformed control flow, call identities and duplicate bodies"
  checkRuntimeFlags c
  IO.println "Rust runtime checks preserved both overflow states and refused unrecorded UB and contract checks"
