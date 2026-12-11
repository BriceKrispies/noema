module eid.impl.

def cmd:sprite.create :: arrow(int, [], int).
cmd:sprite.create(W) := W.

contract AC-ASE-499.1 :: holds(lit(bool(false))).
evidence(TEST-ASE-499, AC-ASE-499.1, decide(1000)).
note TEST-ASE-499 :: verifies([AC-ASE-499.1]).
note cmd:sprite.create :: gate([TEST-ASE-499]).
