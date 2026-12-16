/-! Cross-module call targets for the Lean translation verifier. -/
namespace CallHelpers

def shift (x : Nat) := x + 3
def difference (x y : Nat) := x - y
def adjust (x y : Nat) := difference (shift x) (y * 2)

end CallHelpers
