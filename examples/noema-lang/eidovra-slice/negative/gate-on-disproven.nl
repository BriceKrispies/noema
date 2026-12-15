module eid.impl.

def cmd:sprite.create :: arrow(int, [], int).
cmd:sprite.create(W) := W.

contract AC-PXL-499.1 :: holds(lit(bool(false))).
evidence(TEST-PXL-499, AC-PXL-499.1, decide(1000)).
note TEST-PXL-499 :: verifies([AC-PXL-499.1]).
note cmd:sprite.create :: gate([TEST-PXL-499]).
