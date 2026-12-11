import Codegen.C
/-!
# Fixture modules of the target contract (WG-6497)

`everything` uses every construct of `Codegen.Code` at least once (it is only printed, never compiled): the
checks of `noema-target-test` print it through the C target and compare the text with a digest recorded
before the contract existed, so the printer's output is shown unchanged; they also check that its construct
ids cover `Codegen.Target.allModelIds`.  The `bad*` modules each use one construct a target must refuse by
name.  `runStack` and `runLoop` are small programs whose exit code is the observation of the agreement hook
(`noema-target-test --run`).

This file imports only `Codegen.C`, so it also builds against a tree without the contract.
-/
open Codegen

namespace NoemaTests.TargetFixture

def u8 : Ty := .uint 8
def u64 : Ty := .uint 64
def s32 : Ty := .sint 32
def s64 : Ty := .sint 64
def f32 : Ty := .float 32
def f64 : Ty := .float 64
def pairTy : Ty := .agg "pair"
def fnTy : Ty := .fn [u64] u64

def v (x : String) : Ex := .var x
def k (n : Nat) : Ex := .int u64 n

def binOps : List BinOp := [.add, .sub, .mul, .div, .rem, .band, .bor, .bxor, .shl, .shr]
def cmpOps : List CmpOp := [.eq, .ne, .lt, .le, .gt, .ge, .ord, .uno]

def binSets : List St := binOps.map fun op => .set "t" (.bin op u64 (v "a") (v "b"))
def cmpSets : List St := cmpOps.map fun op => .set "c" (.cmp op f64 (v "f") (v "f"))

def everything : Module :=
  .mk
    [ .note "fixture: every construct of the code model",
      .aggregate "pair" [("x", u64), ("y", u64)],
      .externData "extra" "extra.link",
      .externFunc "ext" "ext.link" u64 [u64],
      .data "tbl" "tbl.link" [1, 2, 3, 4] 8 false,
      .func (.mk "twice" "twice.link" u64 [.mk "n" u64] [] [] "entry"
        [.mk "entry" [.ret (.bin .mul u64 (v "n") (k 2))]]),
      .func (.mk "work" "work.link" u64 [.mk "a" u64, .mk "b" u64, .mk "p" .ptr]
        [.mk "t" u64, .mk "c" u8, .mk "f" f64, .mk "g" f32, .mk "w" s32, .mk "q" pairTy, .mk "fp" fnTy, .mk "z" s64]
        [.mk "slot" 16 8] "entry"
        [ .mk "entry"
            (binSets ++ cmpSets ++
              [ .set "t" (.bnot u64 (v "a")),
                .set "w" (.conv s32 u64 (v "a")),
                .set "g" (.floatBits 32 1065353216),
                .set "f" (.bitcast f64 u64 (v "a")),
                .set "t" (.sat u64 f64 (v "f")),
                .set "f" (.sqrt f64 (v "f")),
                .set "t" (.load u64 (v "p")),
                .set "p" (.offset (v "p") (k 8)),
                .set "p" (.addr "slot"),
                .set "t" (.call "twice" [v "a"]),
                .set "t" (.select (v "c") (v "a") (v "b")),
                .set "fp" (.funcRef "twice"),
                .set "t" (.callInd fnTy (v "fp") [v "a"]),
                .set "q" (.mkAgg "pair" [v "a", v "b"]),
                .set "t" (.field (v "q") "x"),
                .store u64 (v "p") (v "t"),
                .store pairTy (v "p") (v "q"),
                .eval (.call "ext" [v "a"]),
                .copyBytes (v "p") (.addr "tbl") 4,
                .zeroBytes (v "p") 8,
                .trap (v "c") (.call "ext" [k 0]),
                .branch (v "c") "l_sw" "l_loop" ]),
          .mk "l_sw" [.switch u64 (v "a") [.mk 0 "l_ite", .mk 1 "l_loop"] "l_ite"],
          .mk "l_ite"
            [ .ite (v "c") [.set "t" (k 1)] [.set "t" (k 2)],
              .sw u64 (v "a") [(0, [.set "t" (k 3)]), (1, [.set "t" (k 4)])] [.set "t" (k 5)],
              .goto "l_loop" ],
          .mk "l_loop"
            [ .loop "L" [.ite (v "c") [.brk "L"] [.cont "L"]],
              .ret (v "t") ],
          .mk "l_dead" [.unreachable] ]),
      .func (.mk "nothing" "nothing.link" .void [] [] [] "entry" [.mk "entry" [.retVoid]]) ]

/-- A 128-bit integer: no C type has it. -/
def badWidth : Module :=
  .mk [.func (.mk "wide" "wide" (.sint 128) [.mk "a" (.sint 128)] [] [] "entry" [.mk "entry" [.ret (v "a")]])]

/-- A call of a function value at a type that is not a function type. -/
def badCallInd : Module :=
  .mk [.func (.mk "bad" "bad" u64 [.mk "f" .ptr] [] [] "entry"
    [.mk "entry" [.ret (.callInd u64 (v "f") [k 1])]])]

/-- The producer's refusal marker, as the nyn lowering writes it for an opcode it does not lower. -/
def badMarker : Module :=
  .mk [.func (.mk "m" "m" u64 [] [] [] "entry" [.mk "entry" [.eval (.var "ECG_REFUSED_OPCODE_7"), .ret (k 0)]])]

/-- A function named like a C keyword. -/
def badName : Module :=
  .mk [.func (.mk "int" "int" u64 [] [] [] "entry" [.mk "entry" [.ret (k 0)]])]

/-- A 16-bit float: C has binary32 and binary64 only. -/
def badFloat : Module :=
  .mk [.func (.mk "h" "h" (.float 16) [] [] [] "entry" [.mk "entry" [.ret (.floatBits 16 0)]])]

/-! ### Programs whose exit code is observed -/

def minus1 (x : String) : Ex := .bin .sub u64 (v x) (k 1)
def isZero (x : String) : Ex := .cmp .eq u64 (v x) (k 0)

/-- Deep mutual tail recursion (`Codegen.Tail.lift` makes it constant stack): `ev` and `od` call each other,
`swp` swaps its arguments `n` times.  `main` returns `wrap(10^7) + 10 * swp(1, 2, 10^7 + 1)`: 21. -/
def runStack : Module :=
  .mk
    [ .externFunc "od" "od" u8 [u64],
      .func (.mk "ev" "ev" u8 [.mk "n" u64] [] [] "entry"
        [ .mk "entry" [.branch (isZero "n") "r1" "step"], .mk "r1" [.ret (.int u8 1)],
          .mk "step" [.ret (.call "od" [minus1 "n"])] ]),
      .func (.mk "od" "od" u8 [.mk "n" u64] [] [] "entry"
        [ .mk "entry" [.branch (isZero "n") "r0" "step"], .mk "r0" [.ret (.int u8 0)],
          .mk "step" [.ret (.call "ev" [minus1 "n"])] ]),
      .func (.mk "swp" "swp" u64 [.mk "x" u64, .mk "y" u64, .mk "n" u64] [] [] "entry"
        [ .mk "entry" [.branch (isZero "n") "r" "step"], .mk "r" [.ret (v "x")],
          .mk "step" [.ret (.call "swp" [v "y", v "x", minus1 "n"])] ]),
      .func (.mk "main" "main" s32 [] [] [] "entry"
        [.mk "entry"
          [.ret (.conv s32 u64
            (.bin .add u64 (.conv u64 u8 (.call "ev" [k 10000000]))
              (.bin .mul u64 (k 10) (.call "swp" [k 1, k 2, k 10000001]))))]]) ]

/-- Structured control flow and an aggregate: the sum of the squares below ten, packed with 7 in a `pair`
and read back: 285 + 7 = 292. -/
def runLoop : Module :=
  .mk
    [ .aggregate "pair" [("x", u64), ("y", u64)],
      .func (.mk "main" "main" s32 [] [.mk "i" u64, .mk "acc" u64, .mk "q" pairTy] [] "entry"
        [.mk "entry"
          [ .set "i" (k 0), .set "acc" (k 0),
            .loop "L"
              [ .ite (.cmp .ge u64 (v "i") (k 10)) [.brk "L"] [],
                .set "acc" (.bin .add u64 (v "acc") (.bin .mul u64 (v "i") (v "i"))),
                .set "i" (.bin .add u64 (v "i") (k 1)) ],
            .set "q" (.mkAgg "pair" [v "acc", k 7]),
            .ret (.conv s32 u64 (.bin .add u64 (.field (v "q") "x") (.field (v "q") "y"))) ]]) ]

end NoemaTests.TargetFixture
