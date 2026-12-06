/-! Negative fixture for `noema-audit`: every declaration here is deliberately illegal. -/
namespace Noema.AuditFixture

theorem usesSorry : 1 = 2 := sorry

axiom customAxiom : False

theorem usesCustomAxiom : 1 = 2 := customAxiom.elim

unsafe def unsafeDef (n : Nat) : Nat := unsafeCast n

partial def partialDef (n : Nat) : Nat := if n = 0 then 0 else partialDef (n + 1)

def ioDef : IO Unit := IO.println "effect"

def panicky (xs : Array Nat) : Nat := xs[0]!

def spawnDef : Task Nat := Task.spawn fun _ => 1

end Noema.AuditFixture
