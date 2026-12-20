import RustTranslate.Account

/-! Mutate a compiler export without changing its byte framing. This exercises
semantic validation beyond the NMRX decoder (WG-7275). -/
open RustMir RustTranslate

private def rejected (c : Crate) (reason : String) : IO Unit := do
  let .ok raw := RustMir.decode (RustMir.encode c) | throw (IO.userError "mutant codec failure")
  match Account.report #[raw] with
  | .error e => unless e.contains reason do throw (IO.userError s!"{reason}: got {e}")
  | .ok _ => throw (IO.userError s!"accepted invalid inventory: {reason}")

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
