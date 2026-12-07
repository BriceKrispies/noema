import Noema.Core.Check
import Noema.Core.Machine
import PythonPlugin.Module
/-!
# Per-function agreement with the pinned interpreter (WG-6551)

A translated function is a kernel definition (`Module.translateModule`).  The agreement run applies it, on the reference
machine, to every input the pinned CPython 3.10.6 was recorded on (`plugins/python/agree/record.py`) and compares the
machine's result with CPython's.  A disagreement is a result that differs, or a machine outcome that is not a value.

Record lines: `function TAB args TAB result type TAB result`, the arguments comma separated.  Only integer arguments and
results are recorded; the stated signature of every function is `int` throughout (`Module.signatures`), and the recorder
exits non-zero when CPython returns another type.
-/
namespace PythonPlugin
open Noema

/-- One recorded input. -/
structure Sample where
  fn : String
  args : List Int
  resultTy : String
  result : Int

/-- A record line, or `none` when it is not one. -/
def Sample.parse? (line : String) : Option Sample :=
  match line.splitOn "\t" with
  | [fn, args, ty, res] =>
    match args.splitOn ",", res.toInt? with
    | as, some r =>
      let ints := as.filterMap String.toInt?
      if ints.length == as.length then some ⟨fn, ints, ty, r⟩ else none
    | _, none => none
  | _ => none

/-- The kernel program over the translated definitions. -/
def programOf (defs : List (DefId × DefDecl)) : Program :=
  { type? := fun _ => none, eff? := fun _ => none, def? := fun d => (defs.find? (·.1 == d)).map (·.2) }

/-- What the machine gives for `name args`, as the text CPython's result is compared with: the decimal value, or
`raise:` and the failure message (a kernel `fail` is the Python exception it models), or a marker for any other outcome. -/
def runOn (P : Program) (name : DefId) (args : List Int) (fuel : Nat) : String :=
  let call : Noema.Expr := args.foldl (fun f a => .app f (.lit (.int a))) (.ref name [])
  match (run P fuel (Config.start call)).1 with
  | .value (.lit (.int n)) => toString n
  | .value _ => "NOT-AN-INT"
  | .failed m => "raise:" ++ m
  | .stuck w => "STUCK " ++ w
  | .exhausted _ => "FUEL"
  | .request op _ _ => "EFFECT " ++ op

/-- Whether the definition's body has its declared type in the kernel's checker. -/
def welltyped (P : Program) (d : DefDecl) : Bool :=
  match Check.infer P [] [] d.body with
  | .ok t => t == d.ty
  | .error _ => false

/-- The outcome of the run of one function. -/
structure AgreeResult where
  fn : String
  inputs : Nat
  disagreements : List (Sample × String)
  typed : Bool

/-- Run every recorded sample of `fn`; `defName` maps the function to its definition. -/
def agreeFn (P : Program) (d : DefDecl) (defName : DefId) (fn : String) (samples : List Sample) : AgreeResult :=
  let mine := samples.filter (·.fn == fn)
  let bad := mine.filterMap fun s =>
    let got := runOn P defName s.args 1000000
    if s.resultTy == "int" && got == toString s.result then none else some (s, got)
  { fn, inputs := mine.length, disagreements := bad, typed := welltyped P d }

end PythonPlugin
