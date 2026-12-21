import Codegen.Outline
import Codegen.Rust
/-!
# The shape of the emitted Rust: small functions, scoped locals (`noema-rust-target-test`)

Strata emits its kernel library through the Rust target.  A definition that does something different for each of
many constructors was one function of hundreds of kilobytes with thousands of locals declared at its head: rustc took
more than twenty minutes on it at `opt-level=3` and its frame held every arm's locals at once, so the emitted crates
were built unoptimised.  These fixtures pin the shape that fixes it (`Codegen.Outline`, `Codegen.Rust.placeLocals`):

* **outlining**: a function over the default size (`Codegen.Outline.Cfg.maxNodes`) whose `cases` arms can stand alone
  is cut into one function per arm; no function is over the size; an arm that continues the enclosing tail loop stays
  (`brk` / `cont` of an outer loop cannot leave a function), and an arm holding a loop of its own is outlined whole;
* **arms that are one computation** become the default of the `cases` (`Codegen.Outline.shareArms`), and arms that
  read their fields, or differ, stay;
* **locals in the narrowest block**: a local named only in one branch is declared in that branch, with no value; a
  local read before any assignment is declared at the head with its zero; a local nothing names is not declared;
* **unsigned comparisons with zero** print their fixed answer (no `unused_comparisons` warning).

Under `--run` the driver (`driver`) compiles the outlined fixture next to the same function left whole and checks the
two agree on every constructor and several inputs, in both build steps.
-/
namespace NoemaTests.RustShape

open Codegen

def u64 : Ty := .uint 64
def k (n : Nat) : Ex := .int u64 n
def v (x : String) : Ex := .var x
def add (a b : Ex) : Ex := .bin .add u64 a b
def mul (a b : Ex) : Ex := .bin .mul u64 a b
def xor (a b : Ex) : Ex := .bin .bxor u64 a b

/-- The number of constructors of the fixture's sum. -/
def ctors : Nat := 24

def sumDecl : Decl := .sum "Shape" ((List.range ctors).map fun i => ("C" ++ toString i, [u64]))

/-- Arm `i` (binder `x_i`): a chain of arithmetic, a branch, for some arms a loop of their own; its result in `r`. -/
def armBody (i : Nat) : List St :=
  let t (j : Nat) : String := s!"t_{i}_{j}"
  let chain := (List.range 8).map fun j =>
    St.set (t (j + 1)) (xor (mul (add (v (t j)) (v "a1")) (k (2 * i + 3))) (k (j + 17 * i)))
  let branch := St.ite (.bin .band u64 (v (t 8)) (k 1))
    [.set (t 9) (add (v (t 8)) (k 7)), .set (t 10) (mul (v (t 9)) (v (t 9))), .set (t 11) (xor (v (t 10)) (k i))]
    [.set (t 11) (add (v (t 8)) (k i))]
  -- every third arm counts down a loop of its own (`brk` of a loop inside the arm)
  let own := if i % 3 == 2 then
      [St.set (t 12) (.bin .rem u64 (v "a1") (k 7)),
       .loop s!"own{i}" [.ite (.cmp .eq u64 (v (t 12)) (k 0)) [.brk s!"own{i}"] [],
         .set (t 11) (add (mul (v (t 11)) (k 31)) (v (t 12))), .set (t 12) (.bin .sub u64 (v (t 12)) (k 1))]]
    else []
  [St.set (t 0) (v s!"x_{i}")] ++ chain ++ [branch] ++ own ++ [.set "r" (v (t 11))]

def armLocals (i : Nat) : List Var :=
  (List.range 13).map (fun j => Var.mk s!"t_{i}_{j}" u64) ++ [Var.mk s!"x_{i}" u64]

/-- `shape(a0, a1)`: a tail loop around a `cases` over every constructor.  Arm 0 continues the loop with `a0` rebuilt
as constructor 1 while `a1` is not zero (a `cont` of the outer loop: it cannot be outlined); the others compute. -/
def shapeFunc (name : String) : Func :=
  let arm0 : String × List String × List St :=
    ("C0", ["x_0"], [.ite (.cmp .ne u64 (v "a1") (k 0))
      [.set "a1" (.bin .sub u64 (v "a1") (k 1)), .set "a0" (.mkSum "Shape" "C1" [add (v "x_0") (k 5)]), .cont "tail"]
      (armBody 0)])
  let arms := arm0 :: ((List.range (ctors - 1)).map fun j => ("C" ++ toString (j + 1), [s!"x_{j + 1}"], armBody (j + 1)))
  .mk name name u64 [Var.mk "a0" (.sum "Shape"), Var.mk "a1" u64]
    ([Var.mk "r" u64, Var.mk "unused" u64] ++ (List.range ctors).flatMap armLocals) [] "entry"
    [.mk "entry" [.loop "tail" [.cases "Shape" (v "a0") arms [.unreachable], .ret (v "r")]]]

/-- The fixture outlined under the default configuration. -/
def outlined : List Func := Outline.split {} (shapeFunc "shape")

/-- The module `--run` compiles: the outlined fixture and the same function left whole (`shape_whole`). -/
def module : Module :=
  .mk ([sumDecl] ++ outlined.map Decl.func ++
    [.func (match Outline.split { maxNodes := 1000000 } (shapeFunc "shape_whole") with | f :: _ => f | [] => shapeFunc "x")])

def nodes (f : Func) : Nat := match f with | .mk _ _ _ _ _ _ _ bs => bs.foldl (fun n (b : Block) => match b with | .mk _ xs => n + Live.stsNodes xs) 0
def fname (f : Func) : String := match f with | .mk n _ _ _ _ _ _ _ => n

def has (hay needle : String) : Bool := (hay.splitOn needle).length > 1

/-- The text of the function `name` in a printed module (up to the next function). -/
def fnText (src name : String) : String :=
  match src.splitOn ("pub fn " ++ name ++ "(") with
  | _ :: rest :: _ => ((rest.splitOn "\npub fn ").headD "")
  | _ => ""

/-- Two arms that are the same computation under their own fresh locals, one that differs, one that reads its field. -/
def shareFixture : List (String × List String × List St) :=
  [("C0", [""], [.set "p_1" (add (v "a1") (k 1)), .set "r" (v "p_1")]),
   ("C1", ["y_1"], [.set "y_2" (add (v "y_1") (k 1)), .set "r" (v "y_2")]),
   ("C2", [""], [.set "p_2" (add (v "a1") (k 1)), .set "r" (v "p_2")]),
   ("C3", [""], [.set "p_3" (add (v "a1") (k 2)), .set "r" (v "p_3")]),
   ("C4", [""], [.set "p_4" (add (v "a1") (k 1)), .set "r" (v "p_4")])]

/-- A small function: a local only in the `then` branch, one read before it is assigned, one never named. -/
def scopeFunc : Func :=
  .mk "scope" "scope" u64 [Var.mk "a" u64] [Var.mk "inner" u64, Var.mk "early" u64, Var.mk "never" u64, Var.mk "r" u64] []
    "entry" [.mk "entry" [
      .set "r" (v "early"),
      .ite (.cmp .lt u64 (v "a") (k 0)) [.set "inner" (add (v "a") (k 1)), .set "r" (v "inner")] [.set "early" (k 3)],
      .ite (.cmp .ge u64 (v "a") (k 0)) [.set "r" (add (v "r") (k 1))] [],
      .ret (v "r")]]

/-- The checks of the printed text and of the outlined functions (no compiler). -/
def structural : List (Bool × String) :=
  let src := Text.render (Rust.unit module)
  let main := fnText src "shape"
  let parts := outlined.drop 1
  let (shared, dflt) := Outline.shareArms shareFixture [.unreachable]
  let scope := fnText (Text.render (Rust.unit (.mk [.func scopeFunc]))) "scope"
  -- the arms but the first, and the first's branch that does not continue the loop
  [ (parts.length == ctors && parts.all (fun f => (fname f).startsWith "shape_o"),
      s!"each arm but the one continuing the tail loop is a function of its own, and that arm's other branch ({parts.length} of {ctors})"),
    (outlined.all (fun f => nodes f ≤ ({} : Outline.Cfg).maxNodes),
      s!"no function is over the size ({(outlined.map nodes).foldl max 0} statements at most)"),
    (has main "continue 'l_tail;" && has main "shape_o",
      "the arm that continues the tail loop stays in the function, the others are calls"),
    (!has main "let mut t_1_", "the function does not declare the locals of an outlined arm"),
    (parts.any (fun f => has (fnText src (fname f)) "'l_own"), "an arm holding a loop of its own is outlined whole"),
    (has (fnText src "shape_o0") "!= 0 {\nlet mut t_0_9: u64;\nlet mut t_0_10: u64;\n",
      "a local named only in a branch is declared in that branch, with no value"),
    (shared.map (·.1) == ["C1", "C3"] && dflt.length == 2,
      "arms that are one computation become the default; one that differs or reads its field stays"),
    (has scope "let mut early: u64 = 0u64;" && !has (scope.replace "let mut early: u64 = 0u64;" "") "let mut early",
      "a local read before any assignment is declared at the head with its zero"),
    (has scope "{\nlet mut inner: u64;\n" && !has scope "never", "a local of one branch is declared there; one never named is not"),
    (!has scope "< (0u64)" && !has scope ">= (0u64)" && has scope "{ let _ = a; 0u8 }" && has scope "{ let _ = a; 1u8 }",
      "an unsigned comparison with zero prints its answer") ]

/-- The `--run` driver: the outlined function and the whole one agree on every constructor and input. -/
def driver : String :=
  let calls := String.join ((List.range ctors).map fun i =>
    s!"        let s = Shape \{ v: Arc::new(__nm_Shape::C{i}(x)) };\n" ++
    "        assert_eq!(shape(s.clone(), a), shape_whole(s, a));\n        n += 1;\n")
  "fn main() {\n    let mut n = 0u32;\n    for x in [0u64, 1, 2, 77, u64::MAX] {\n      for a in [0u64, 1, 3, 9, 1000] {\n" ++
  calls ++ "      }\n    }\n    println!(\"shape checks passed {}\", n);\n}\n"

def driverOutput : String := s!"shape checks passed {ctors * 25}\n"

end NoemaTests.RustShape
