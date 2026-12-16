import NoemaTests.CallHelpers

/-! A shared helper, shadowing, and noncommuting arguments expose binding mistakes. -/
namespace CallTargets

def combine (x y : Nat) :=
  let x := CallHelpers.adjust x y
  CallHelpers.difference (CallHelpers.shift y) x + CallHelpers.adjust y x

def quotient (x y : Nat) :=
  CallHelpers.shift (combine x y / CallHelpers.difference y x)

def diagonal (x : Nat) :=
  quotient (CallHelpers.shift x) x % CallHelpers.difference x 2

end CallTargets
