import Codegen.Tail
import Codegen.C
/-!
# Stack-depth example for the tail-call cycle pass (WG-6270)

A small `Codegen.Code` module with deep tail recursion:

* `ev(n)` / `od(n)`: mutual tail recursion (a two-function cycle), `ev(n) = od(n - 1)`,
  `od(n) = ev(n - 1)`, `ev(0) = 1`;
* `sw(x, y, n)`: a self tail call that swaps its arguments (a cycle of one function, which needs
  the parameters to be assigned through temporaries);
* `wrap(n) = ev(n)`: a tail call from outside the cycle (an ordinary call).

`lake env lean --run codegen/examples/TailStack.lean lift` prints the C of the module after
`Codegen.Tail.lift`; `... plain` prints it as it is.  `tail_stack_main.c` calls `wrap(10^7)` and
`sw(1, 2, 10^7 + 1)`; expected output `wrap(10^7) = 1` and `sw(1,2,10^7+1) = 2`.
-/
open Codegen

def u64 : Ty := .uint 64
def u8 : Ty := .uint 8

def minus1 (x : String) : Ex := .bin .sub u64 (.var x) (.int u64 1)
def isZero (x : String) : Ex := .cmp .eq u64 (.var x) (.int u64 0)

def ev : Func :=
  .mk "ev" "ev" u8 [.mk "n" u64] [] [] "entry"
    [ .mk "entry" [.branch (isZero "n") "r1" "step"],
      .mk "r1" [.ret (.int u8 1)],
      .mk "step" [.ret (.call "od" [minus1 "n"])] ]

def od : Func :=
  .mk "od" "od" u8 [.mk "n" u64] [] [] "entry"
    [ .mk "entry" [.branch (isZero "n") "r0" "step"],
      .mk "r0" [.ret (.int u8 0)],
      .mk "step" [.ret (.call "ev" [minus1 "n"])] ]

def sw : Func :=
  .mk "sw" "sw" u64 [.mk "x" u64, .mk "y" u64, .mk "n" u64] [] [] "entry"
    [ .mk "entry" [.branch (isZero "n") "r" "step"],
      .mk "r" [.ret (.var "x")],
      .mk "step" [.ret (.call "sw" [.var "y", .var "x", minus1 "n"])] ]

def wrap : Func :=
  .mk "wrap" "wrap" u8 [.mk "n" u64] [] [] "entry"
    [ .mk "entry" [.ret (.call "ev" [.var "n"])] ]

def prog : Module :=
  .mk [.externFunc "od" "od" u8 [u64], .func ev, .func od, .func sw, .func wrap]

def main (args : List String) : IO Unit :=
  match args with
  | ["plain"] => IO.println (Text.render (C.unit prog))
  | _ => IO.println (Text.render (C.unit (Tail.lift "cyc" [] prog)))
