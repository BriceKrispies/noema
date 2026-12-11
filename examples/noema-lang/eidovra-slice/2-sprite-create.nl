module eid.impl.

type $SpriteSize :: Mk(w: int, h: int).

def $sprite.size_ok :: arrow(int, [], arrow(int, [], bool)).
$sprite.size_ok(W, H) :=
    prim(boolAnd, [prim(intLe, [lit(int(1)), W]),
    prim(boolAnd, [prim(intLe, [W, lit(int(65535))]),
    prim(boolAnd, [prim(intLe, [lit(int(1)), H]),
    prim(boolAnd, [prim(intLe, [H, lit(int(65535))]),
                   prim(intLe, [prim(intMul, [W, H]), lit(int(16777216))])])])])]).

def cmd:sprite.create :: arrow(int, [], arrow(int, [], adt(eid.Result, [adt($SpriteSize, []), str]))).
cmd:sprite.create(W, H) :=
    ( app(app(ref($sprite.size_ok), W), H)
      -> con(eid.Result, [adt($SpriteSize, []), str], 'Ok', [con($SpriteSize, [], 'Mk', [W, H])])
      ;  con(eid.Result, [adt($SpriteSize, []), str], 'Err', [lit(str("sprite.invalid_size"))]) ).

contract AC-ASE-498.1 ::
    and(holds(app(app(ref($sprite.size_ok), lit(int(65535))), lit(int(256)))),
    and(holds(app(app(ref($sprite.size_ok), lit(int(4096))), lit(int(4096)))),
    and(holds(prim(boolNot, [app(app(ref($sprite.size_ok), lit(int(65536))), lit(int(1)))])),
    and(holds(prim(boolNot, [app(app(ref($sprite.size_ok), lit(int(4097))), lit(int(4096)))])),
    and(holds(prim(boolNot, [app(app(ref($sprite.size_ok), lit(int(0))), lit(int(1)))])),
        holds(prim(boolNot, [app(app(ref($sprite.size_ok), lit(int(1))), lit(int(0)))]))))))).

evidence(TEST-ASE-498, AC-ASE-498.1, decide(100000)).

note TEST-ASE-498 :: verifies([AC-ASE-498.1]).

property AC-ASE-498.2 :: holds(hole(bool, "needs-cel.create-and-sprite.validate")).

note cmd:sprite.create :: gate([TEST-ASE-498, TEST-RAS-028]).
note cmd:sprite.create :: satisfies([REQ-ASE-400, REQ-ASE-401, REQ-ASE-404, REQ-ASE-497, REQ-ASE-498, REQ-ASE-499]).
note cmd:sprite.create :: surface([ui:menu.file.new_sprite]).
note cmd:sprite.create :: assumes(["the width and height arrive as integers; name, pixel ratio and the document are not yet checked"]).
