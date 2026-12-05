import Noema.Backend.Host
import Noema.Authority.Manifest
/-!
# Native backend: IR → Lean source

`genLean prog manifest` prints an `IRProgram` as a Lean module that the shell builder
(`NoemaShell.NativeBuild`) elaborates (the Lean kernel checks the generated
definitions' types) and compiles to C and a native executable.

Shape of the generated module (direct style, closures as data):

* one `partial def f<i> (self : NV) (cenv : List NV) (arg : NV) : RtM NV` per lifted
  function, whose environment is `arg :: self :: cenv` as in the IR machine;
* one `partial def g<i> (_ : Unit) : RtM NV` per global and `entry` for the entry
  expression, evaluated in the empty environment on every reference (as `irStep`
  does for `global`);
* a dispatch function `apply : NV → NV → RtM NV` matching the closure's code index;
* `NV` is `Noema.Compile.IRValue` and `RtM` the shell runtime's monad
  (`NoemaShell.Rt`); primitives call `primV`, i.e. `Noema.Backend.primApply`, i.e.
  `Noema.Prim.eval`; `perform` calls `performV`, which decides with the pure
  `Noema.Backend.hostPlan` on the effective authority embedded as `authority`.

Evaluation order is the IR machine's: function before argument, constructor and
primitive arguments left to right, `let` value before body, condition before branch.

**Environments.**  Variables bound by `fn`, `let` and the function header are Lean
locals (static de Bruijn positions).  A `case` alternative binds as many fields as the
runtime value carries (see `Noema.Compile.IR`), so from there on the environment is a
runtime list (`caseV` passes `fields.reverse ++ env`, exactly the IR machine's
environment) and variables are looked up with `envGet`.  `mkClo` captures the whole
current environment, as in the IR.

Generated local names are `v<d>` / `e<d>` with `d` the lexical nesting depth, so no two
visible locals share a name.  The generated code is *output*: it may use `partial`;
the audited library (`Noema.*`) stays total and pure.
-/
namespace Noema.Backend

open Noema Noema.Compile Noema.Authority

/-! ## Literals and authority as Lean source -/

def litSrc : Lit → String
  | .int v => if 0 ≤ v then s!"(Noema.Lit.int {v})" else s!"(Noema.Lit.int ({v}))"
  | .bool b => s!"(Noema.Lit.bool {b})"
  | .str s => s!"(Noema.Lit.str {s.quote})"
  | .unit => "Noema.Lit.unit"
  | .u64 v => s!"(Noema.Lit.u64 {v.toNat})"
  | .u8 v => s!"(Noema.Lit.u8 {v.toNat})"
  | .u16 v => s!"(Noema.Lit.u16 {v.toNat})"
  | .u32 v => s!"(Noema.Lit.u32 {v.toNat})"
  | .i32 v => s!"(Noema.Lit.i32 {v.toNat})"
  | .i64 v => s!"(Noema.Lit.i64 {v.toNat})"
  | .f32 v => s!"(Noema.Lit.f32 {v.toNat})"
  | .f64 v => s!"(Noema.Lit.f64 {v.toNat})"
  | .bytes v => "(Noema.Lit.bytes [" ++ ", ".intercalate (v.map fun b => toString b.toNat) ++ "])"

/-- A primitive as a Lean term (parenthesised when it has parameters). -/
def primSrc (p : Prim) : String :=
  let s := reprStr p
  if s.contains ' ' then "(" ++ s ++ ")" else s

def strListSrc (xs : List String) : String := "[" ++ ", ".intercalate (xs.map String.quote) ++ "]"

def hostSrc : Host → String
  | .name rl => s!"(Noema.Authority.Host.name {strListSrc rl})"
  | .ipv4 a b c d => s!"(Noema.Authority.Host.ipv4 {a.toNat} {b.toNat} {c.toNat} {d.toNat})"
  | .ipv6 t => s!"(Noema.Authority.Host.ipv6 {t.quote})"

def hostPatSrc : HostPat → String
  | .exact h => s!"(Noema.Authority.HostPat.exact {hostSrc h})"
  | .suffix rl => s!"(Noema.Authority.HostPat.suffix {strListSrc rl})"
  | .anyPublic => "Noema.Authority.HostPat.anyPublic"

def scopeSrc : Scope → String
  | .any => "Noema.Authority.Scope.any"
  | .unscoped => "Noema.Authority.Scope.unscoped"
  | .path root => s!"(Noema.Authority.Scope.path {strListSrc root})"
  | .net p lo hi => s!"(Noema.Authority.Scope.net {hostPatSrc p} {lo} {hi})"

def kindSrc (k : Kind) : String := reprStr k

def capSrc (c : Capability) : String :=
  s!"(Noema.Authority.Capability.mk {kindSrc c.kind} {scopeSrc c.scope})"

def policySrc (p : Policy) : String := "[" ++ ", ".intercalate (p.map capSrc) ++ "]"

/-! ## Expressions -/

/-- Compile-time environment: Lean names of the static positions (index 0 first) and a
Lean term of type `List NV` holding the rest. -/
structure CEnv where
  locals : List String
  tail : String

/-- The whole current environment as a Lean `List NV` term. -/
def CEnv.capture (ce : CEnv) : String :=
  "(" ++ ce.locals.foldr (fun x acc => x ++ " :: " ++ acc) ce.tail ++ ")"

/-- Run action `m`, bind its value to `v<d>` and continue. -/
def bindSrc (m : String) (d : Nat) (k : Nat → String → String) : String :=
  s!"(bindV {m} (fun v{d} => " ++ k (d + 1) s!"v{d}" ++ "))"

def pureK : Nat → String → String := fun _ x => s!"(pureV {x})"

mutual
/-- Generate code evaluating `e` and passing its value (a Lean term of type `NV`) and the
next free depth to the continuation `k`.  `ng` is the number of globals. -/
def genK (ng : Nat) (d : Nat) (ce : CEnv) : IRExpr → (Nat → String → String) → String
  | .var i, k =>
    match ce.locals[i]? with
    | some x => k d x
    | none => bindSrc s!"(envGet {ce.tail} {i - ce.locals.length})" d k
  | .lit l, k => k d s!"(nlit {litSrc l})"
  | .mkClo f, k => k d s!"(nclo {f} {ce.capture})"
  | .app f a, k =>
    genK ng d ce f fun d1 xf => genK ng d1 ce a fun d2 xa => bindSrc s!"(apply {xf} {xa})" d2 k
  | .letE v b, k =>
    genK ng d ce v fun d1 x =>
      s!"(let v{d1} := {x}; " ++ genK ng (d1 + 1) { ce with locals := s!"v{d1}" :: ce.locals } b k ++ ")"
  | .global g, k =>
    if g < ng then bindSrc s!"(g{g} ())" d k
    else bindSrc "(stuckV \"unknown definition\")" d k
  | .con t c args, k =>
    genArgs ng d ce args [] fun d1 xs => k d1 s!"(ncon {t.quote} {c} [{", ".intercalate xs}])"
  | .case s alts, k =>
    genK ng d ce s fun d1 x =>
      bindSrc (s!"(caseV {x} {ce.capture} (fun tag e{d1} => match tag with" ++
        genAlts ng (d1 + 1) s!"e{d1}" 0 alts ++ " | _ => stuckV \"missing case alternative\"))") d1 k
  | .prim p args, k =>
    genArgs ng d ce args [] fun d1 xs => bindSrc s!"(primV {primSrc p} [{", ".intercalate xs}])" d1 k
  | .ite c t e, k =>
    genK ng d ce c fun d1 x =>
      bindSrc (s!"(iteV {x} (fun _ => " ++ genK ng (d1 + 1) ce t pureK ++ ") (fun _ => " ++
        genK ng (d1 + 1) ce e pureK ++ "))") d1 k
  | .perform op a, k =>
    genK ng d ce a fun d1 x => bindSrc s!"(performV {op.quote} {x})" d1 k
  | .fail m, _ => s!"(failV {m.quote})"
/-- Arguments left to right; `acc` holds the values so far, reversed. -/
def genArgs (ng : Nat) (d : Nat) (ce : CEnv) : List IRExpr → List String → (Nat → List String → String) → String
  | [], acc, k => k d acc.reverse
  | a :: as, acc, k => genK ng d ce a fun d1 x => genArgs ng d1 ce as (x :: acc) k
/-- `case` alternatives `| i => body`; each body runs in the runtime environment `env`. -/
def genAlts (ng : Nat) (d : Nat) (env : String) : Nat → List IRExpr → String
  | _, [] => ""
  | i, a :: as => s!" | {i} => (" ++ genK ng d ⟨[], env⟩ a pureK ++ ")" ++ genAlts ng d env (i + 1) as
end

/-- Code of an expression in tail position. -/
def genExpr (ng : Nat) (ce : CEnv) (e : IRExpr) : String := genK ng 0 ce e pureK

/-! ## Whole programs -/

def genFun (ng : Nat) (i : Nat) (f : IRFun) : String :=
  s!"partial def f{i} (self : NV) (cenv : List NV) (arg : NV) : RtM NV :=\n  " ++
    genExpr ng ⟨["arg", "self"], "cenv"⟩ f.body ++ "\n"

def genGlobal (ng : Nat) (i : Nat) (g : IRGlobal) : String :=
  s!"/-- {g.name} -/\npartial def g{i} (_ : Unit) : RtM NV :=\n  " ++ genExpr ng ⟨[], "[]"⟩ g.body ++ "\n"

def genIndexed {α : Type} (f : Nat → α → String) : Nat → List α → List String
  | _, [] => []
  | i, x :: xs => f i x :: genIndexed f (i + 1) xs

def genApply (nf : Nat) : String :=
  "partial def apply (fv : NV) (a : NV) : RtM NV :=\n  match fv with\n  | .clo i env =>\n    (match i with\n" ++
    String.join ((List.range nf).map fun i => s!"     | {i} => f{i} fv env a\n") ++
    "     | _ => stuckV \"unknown function\")\n  | _ => stuckV \"application of a non-function\"\n"

/-- **The Lean projection of an IR program.**  Deterministic: a function of the program
and the manifest only.

With `input := true` the entry evaluates to a function and the program reads its argument at
start (`NoemaShell.Rt.runMainInput`): the first line of standard input is the hex text of a data
value's compact canonical encoding (`Noema.DataVal.encode`), supplied by the shell.  The input is
therefore not part of the generated module, and the module (and its build) does not depend on it. -/
def genLean (prog : IRProgram) (m : AuthorityManifest) (input : Bool := false) : String :=
  let ng := prog.globals.length
  let eff := m.authority
  "-- Generated by Noema.Backend.genLean.  Do not edit.\n" ++
  "import NoemaShell.Rt\n" ++
  "import NoemaShell.Telemetry\n" ++
  "set_option linter.unusedVariables false\n" ++
  "set_option maxRecDepth 100000\n" ++
  "open Noema Noema.Compile NoemaShell.Rt\n\n" ++
  "namespace NoemaGen\n\n" ++
  "def authority : Noema.Authority.EffectiveAuthority :=\n" ++
  s!"  ⟨{policySrc eff.requested},\n   {policySrc eff.permitted},\n   {policySrc eff.granted}⟩\n\n" ++
  s!"def manifestJson : String := {m.render.quote}\n\n" ++
  "mutual\n" ++
  genApply prog.funs.length ++
  String.join (genIndexed (genFun ng) 0 prog.funs) ++
  String.join (genIndexed (genGlobal ng) 0 prog.globals) ++
  "partial def entry (_ : Unit) : RtM NV :=\n  " ++ genExpr ng ⟨[], "[]"⟩ prog.entry ++ "\n" ++
  "end\n\nend NoemaGen\n\n" ++
  "def main (args : List String) : IO UInt32 :=\n" ++
  "  NoemaShell.Telemetry.withSwitch args fun args => NoemaShell.Telemetry.span \"program.run\"\n" ++
  (if input then
    "    (NoemaShell.Rt.runMainInput NoemaGen.authority NoemaGen.manifestJson args NoemaGen.entry NoemaGen.apply)\n"
  else
    "    (NoemaShell.Rt.runMain NoemaGen.authority NoemaGen.manifestJson args NoemaGen.entry)\n")

mutual
/-- Foreign calls in an IR expression: the native backend does not link foreign
symbols yet, so it refuses them at generation time (`genLeanChecked`). -/
def foreignCallsE : IRExpr → List String
  | .prim (.callForeign id _ _) args => id :: foreignCallsEs args
  | .prim _ args | .con _ _ args => foreignCallsEs args
  | .app f x | .letE f x => foreignCallsE f ++ foreignCallsE x
  | .case s alts => foreignCallsE s ++ foreignCallsEs alts
  | .ite c t e => foreignCallsE c ++ foreignCallsE t ++ foreignCallsE e
  | .perform _ x => foreignCallsE x
  | .var _ | .lit _ | .mkClo _ | .global _ | .fail _ => []
def foreignCallsEs : List IRExpr → List String
  | [] => []
  | e :: es => foreignCallsE e ++ foreignCallsEs es
end

def foreignCalls (prog : IRProgram) : List String :=
  prog.funs.flatMap (fun f => foreignCallsE f.body) ++
  prog.globals.flatMap (fun g => foreignCallsE g.body) ++ foreignCallsE prog.entry

/-- `genLean`, refusing (structured error, at generation time) what the native
backend does not support: calls of foreign functions.  Every other primitive,
including the fixed-width, floating-point and byte-buffer ones, runs through
`Prim.eval` (`primV`), so it computes exactly the reference semantics. -/
def genLeanChecked (prog : IRProgram) (m : AuthorityManifest) (input : Bool := false) : Except String String :=
  match foreignCalls prog with
  | [] => .ok (genLean prog m input)
  | id :: _ => .error s!"unsupported in the native backend: foreign call '{id}'"

/-! ## Sample (checked at build time) -/

/-- `(fn x => x + 1) 41` with one global `k = 1`. -/
def genSample : IRProgram where
  funs := [⟨.prim .intAdd [.var 0, .global 0]⟩]
  globals := [⟨"k", .lit (.int 1)⟩]
  entry := .app (.mkClo 0) (.lit (.int 41))

def hasSub (s t : String) : Bool := (s.splitOn t).length > 1

#guard hasSub (genLean genSample defaultManifest)
  "partial def f0 (self : NV) (cenv : List NV) (arg : NV) : RtM NV :=\n  (bindV (g0 ()) (fun v0 => (bindV (primV Noema.Prim.intAdd [arg, v0]) (fun v1 => (pureV v1)))))"
#guard hasSub (genLean genSample defaultManifest)
  "partial def g0 (_ : Unit) : RtM NV :=\n  (pureV (nlit (Noema.Lit.int 1)))"
#guard hasSub (genLean genSample defaultManifest)
  "partial def entry (_ : Unit) : RtM NV :=\n  (bindV (apply (nclo 0 ([])) (nlit (Noema.Lit.int 41))) (fun v0 => (pureV v0)))"
#guard hasSub (genLean genSample defaultManifest) "     | 0 => f0 fv env a\n"
#guard genLean genSample defaultManifest == genLean genSample defaultManifest
#guard hasSub (genLean genSample defaultManifest (input := true))
  "(NoemaShell.Rt.runMainInput NoemaGen.authority NoemaGen.manifestJson args NoemaGen.entry NoemaGen.apply)\n"

end Noema.Backend
