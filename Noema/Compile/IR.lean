import Noema.Core.Machine
import Noema.Graph.Canon
/-!
# Typed intermediate representation shared by the native and Wasm backends

The IR is a *first-order* program:

* a table of lifted functions `IRProgram.funs`.  Kernel closures `fn dom eff cod body`
  become closure records `mkClo f`: the function's code lives in the table at
  index `f`, and the closure value `clo f env` carries only a code index and data.
  Every function is unary; on entry its environment is `arg :: self :: captured`.
* a table of globals `IRProgram.globals`, one per kernel definition.  A kernel
  reference `ref d targs` becomes `global g`; the type arguments are erased (the
  kernel machine never inspects types, see `Noema.Compile.LowE.substTy`), so a
  generic definition needs a single IR body for all of its instantiations.
  Recursive and mutually recursive definitions are references by index into this
  table, evaluated on demand exactly like the kernel's `ref` step.
* algebraic values are tagged records `con t tag fields`; `case` switches on the tag
  and binds the fields; primitives, `ite`, `perform` and `fail` are kept as nodes.

**Closure capture.**  `mkClo f` captures the *whole* current environment (a flat
closure).  A static capture list would need the static depth of every program
point, but a kernel `case` alternative binds as many fields as the runtime value
carries (`Expr.case` has no field arity), so depths below a `case` are only known
from types.  Whole-environment capture keeps lowering type-independent and the
simulation lock-step (`Noema.Compile.irStep_sim`); a type-directed capture-narrowing
pass is future work.

The IR machine (`irStep`, `irRun`, `irResume`) has the same external interface as the
kernel machine: an outcome is a value, an effect request with a resumable
continuation, a structured failure, `stuck`, or fuel exhaustion with a resumable
configuration.
-/
namespace Noema.Compile

open Noema

/-- IR expressions.  Variables are de Bruijn indices into the runtime environment. -/
inductive IRExpr where
  | var (i : Nat)
  | lit (l : Lit)
  /-- Build a closure over code `funs[f]`, capturing the current environment. -/
  | mkClo (f : Nat)
  | app (f a : IRExpr)
  | letE (v body : IRExpr)
  /-- Evaluate the body of global (definition) `g` in the empty environment. -/
  | global (g : Nat)
  | con (t : TypeId) (tag : Nat) (args : List IRExpr)
  | case (scrut : IRExpr) (alts : List IRExpr)
  | prim (p : Prim) (args : List IRExpr)
  | ite (c t e : IRExpr)
  | perform (op : EffId) (arg : IRExpr)
  | fail (msg : String)
  deriving Inhabited

/-- A lifted function.  Its body runs in the environment `arg :: self :: captured`. -/
structure IRFun where
  body : IRExpr
  deriving Inhabited

/-- A global: the IR body of kernel definition `name`, run in the empty environment. -/
structure IRGlobal where
  name : DefId
  body : IRExpr
  deriving Inhabited

structure IRProgram where
  funs : List IRFun
  globals : List IRGlobal
  entry : IRExpr
  deriving Inhabited

/-! ## Runtime values and the IR machine -/

/-- IR runtime values: literals, closure records (code index + captured data) and
tagged records.  No value contains code. -/
inductive IRValue where
  | lit (l : Lit)
  | clo (f : Nat) (env : List IRValue)
  | con (t : TypeId) (tag : Nat) (fields : List IRValue)
  /-- An array (`Ty.array`, WG-6253). -/
  | arr (elems : Array IRValue)
  deriving Inhabited

inductive IRFrame where
  | appArg (env : List IRValue) (a : IRExpr)
  | appFun (f : IRValue)
  | letBody (env : List IRValue) (b : IRExpr)
  | conArgs (t : TypeId) (k : Nat) (done : List IRValue) (env : List IRValue) (rest : List IRExpr)
  | caseAlts (env : List IRValue) (alts : List IRExpr)
  | primArgs (p : Prim) (done : List IRValue) (env : List IRValue) (rest : List IRExpr)
  | iteBranch (env : List IRValue) (t e : IRExpr)
  | performArg (op : EffId)
  deriving Inhabited

inductive IRConfig where
  | eval (e : IRExpr) (env : List IRValue) (k : List IRFrame)
  | ret (v : IRValue) (k : List IRFrame)
  deriving Inhabited

inductive IRStep where
  | next (c : IRConfig)
  | done (v : IRValue)
  | request (op : EffId) (arg : IRValue) (k : List IRFrame)
  | failed (msg : String)
  | stuck (why : String)
  deriving Inhabited

inductive IROutcome where
  | value (v : IRValue)
  | request (op : EffId) (arg : IRValue) (k : List IRFrame)
  | failed (msg : String)
  | stuck (why : String)
  | exhausted (c : IRConfig)
  deriving Inhabited

def IRValue.asLit : IRValue → Option Lit
  | .lit l => some l
  | _ => none

def IRValue.asArr : IRValue → Option (Array IRValue)
  | .arr xs => some xs
  | _ => none

/-- IR values, for the generic array primitives (`Noema.arrStep`). -/
def IRValue.ops : ValOps IRValue := ⟨IRValue.lit, IRValue.asLit, IRValue.arr, IRValue.asArr⟩

/-- `Noema.ArrAct.toStep` on the IR machine. -/
def irArrToStep (p : Prim) (k : List IRFrame) : ArrAct IRValue → IRStep
  | .ret v => .next (.ret v k)
  | .fail m => .failed m
  | .stuck w => .stuck w
  | .call1 f x done => .next (.ret x (.appFun f :: .primArgs p.arrK done [] [] :: k))
  | .call2 f a b done => .next (.ret a (.appFun f :: .appArg [b] (.var 0) :: .primArgs p.arrK done [] [] :: k))

def irPrimFinish (p : Prim) (vs : List IRValue) (k : List IRFrame) : IRStep :=
  match p.arrOp? with
  | some op => irArrToStep p k (arrStep IRValue.ops op vs)
  | none =>
    match vs.mapM IRValue.asLit with
    | none => .stuck "primitive applied to a non-literal"
    | some ls =>
      match p.eval ls with
      | .ok l => .next (.ret (.lit l) k)
      | .error m => .failed m

/-- One step of the IR machine. -/
def irStep (prog : IRProgram) : IRConfig → IRStep
  | .eval (.var i) env k =>
      match env[i]? with
      | some v => .next (.ret v k)
      | none => .stuck "unbound variable"
  | .eval (.lit l) _ k => .next (.ret (.lit l) k)
  | .eval (.mkClo f) env k => .next (.ret (.clo f env) k)
  | .eval (.app f a) env k => .next (.eval f env (.appArg env a :: k))
  | .eval (.letE v b) env k => .next (.eval v env (.letBody env b :: k))
  | .eval (.global g) _ k =>
      match prog.globals[g]? with
      | some gl => .next (.eval gl.body [] k)
      | none => .stuck "unknown definition"
  | .eval (.con t c args) env k =>
      match args with
      | [] => .next (.ret (.con t c []) k)
      | a :: rest => .next (.eval a env (.conArgs t c [] env rest :: k))
  | .eval (.case s alts) env k => .next (.eval s env (.caseAlts env alts :: k))
  | .eval (.prim p args) env k =>
      match args with
      | [] => irPrimFinish p [] k
      | a :: rest => .next (.eval a env (.primArgs p [] env rest :: k))
  | .eval (.ite c t e) env k => .next (.eval c env (.iteBranch env t e :: k))
  | .eval (.perform op a) env k => .next (.eval a env (.performArg op :: k))
  | .eval (.fail msg) _ _ => .failed msg
  | .ret v [] => .done v
  | .ret v (.appArg env a :: k) => .next (.eval a env (.appFun v :: k))
  | .ret v (.appFun f :: k) =>
      match f with
      | .clo fi cenv =>
        match prog.funs[fi]? with
        | some fn => .next (.eval fn.body (v :: f :: cenv) k)
        | none => .stuck "unknown function"
      | _ => .stuck "application of a non-function"
  | .ret v (.letBody env b :: k) => .next (.eval b (v :: env) k)
  | .ret v (.conArgs t c done env rest :: k) =>
      match rest with
      | [] => .next (.ret (.con t c (v :: done).reverse) k)
      | a :: rest' => .next (.eval a env (.conArgs t c (v :: done) env rest' :: k))
  | .ret v (.caseAlts env alts :: k) =>
      match v with
      | .con _ c vs =>
        match alts[c]? with
        | some alt => .next (.eval alt (vs.reverse ++ env) k)
        | none => .stuck "missing case alternative"
      | _ => .stuck "case on a non-constructor"
  | .ret v (.primArgs p done env rest :: k) =>
      match rest with
      | [] => irPrimFinish p (v :: done).reverse k
      | a :: rest' => .next (.eval a env (.primArgs p (v :: done) env rest' :: k))
  | .ret v (.iteBranch env t e :: k) =>
      match v with
      | .lit (.bool b) => .next (.eval (if b then t else e) env k)
      | _ => .stuck "condition is not a boolean"
  | .ret v (.performArg op :: k) => .request op v k

/-- Resume a suspended IR machine with the response to its effect request. -/
def irResume (k : List IRFrame) (response : IRValue) : IRConfig := .ret response k

/-- Run at most `fuel` IR steps; returns the outcome and the number of steps taken. -/
def irRun (prog : IRProgram) : Nat → IRConfig → IROutcome × Nat
  | 0, c => (.exhausted c, 0)
  | fuel + 1, c =>
    match irStep prog c with
    | .next c' => let (o, n) := irRun prog fuel c'; (o, n + 1)
    | .done v => (.value v, 1)
    | .request op v k => (.request op v k, 1)
    | .failed m => (.failed m, 1)
    | .stuck w => (.stuck w, 1)

def IRConfig.start (e : IRExpr) : IRConfig := .eval e [] []

/-- Start configuration of a program: its entry expression in the empty environment. -/
def IRProgram.start (prog : IRProgram) : IRConfig := IRConfig.start prog.entry

theorem irRun_add (prog : IRProgram) : (a b : Nat) → (c : IRConfig) →
    irRun prog (a + b) c =
      match irRun prog a c with
      | (.exhausted c', n) => let (o, m) := irRun prog b c'; (o, n + m)
      | r => r
  | 0, b, c => by simp [irRun]
  | a + 1, b, c => by
    rw [Nat.add_right_comm]
    simp only [irRun]
    cases irStep prog c with
    | next c' =>
      simp only
      rw [irRun_add prog a b c']
      rcases irRun prog a c' with ⟨o, n⟩
      cases o <;> simp <;> omega
    | _ => rfl

/-! ## Pretty projection -/

mutual
def IRExpr.fmt : IRExpr → String
  | .var i => s!"#{i}"
  | .lit l => reprStr l
  | .mkClo f => s!"(closure f{f})"
  | .app f a => "(app " ++ IRExpr.fmt f ++ " " ++ IRExpr.fmt a ++ ")"
  | .letE v b => "(let " ++ IRExpr.fmt v ++ " " ++ IRExpr.fmt b ++ ")"
  | .global g => s!"g{g}"
  | .con t k args => s!"(con {t}#{k} [" ++ IRExpr.fmtList args ++ "])"
  | .case s alts => "(case " ++ IRExpr.fmt s ++ " [" ++ IRExpr.fmtList alts ++ "])"
  | .prim p args => s!"(prim {reprStr p} [" ++ IRExpr.fmtList args ++ "])"
  | .ite c t e => "(if " ++ IRExpr.fmt c ++ " " ++ IRExpr.fmt t ++ " " ++ IRExpr.fmt e ++ ")"
  | .perform op a => s!"(perform {op} " ++ IRExpr.fmt a ++ ")"
  | .fail m => s!"(fail {reprStr m})"
def IRExpr.fmtList : List IRExpr → String
  | [] => ""
  | [e] => IRExpr.fmt e
  | e :: es => IRExpr.fmt e ++ ", " ++ IRExpr.fmtList es
end

instance : Repr IRExpr := ⟨fun e _ => Std.Format.text e.fmt⟩

/-- Numbered lines `prefix<i> = <render i x>`. -/
def renderTable {α : Type} (pfx : String) (f : α → String) : Nat → List α → List String
  | _, [] => []
  | i, x :: xs => s!"{pfx}{i} = {f x}" :: renderTable pfx f (i + 1) xs

/-- Human-readable projection of an IR program: globals, functions, entry. -/
def IRProgram.render (prog : IRProgram) : String :=
  let gs := renderTable "g" (fun (g : IRGlobal) => s!"[{g.name}] " ++ g.body.fmt) 0 prog.globals
  let fs := renderTable "f" (fun (f : IRFun) => "fun(arg=#0, self=#1, env=#2..) " ++ f.body.fmt) 0 prog.funs
  String.intercalate "\n" (gs ++ fs ++ ["entry = " ++ prog.entry.fmt]) ++ "\n"

/-! ## Canonical encoding (for artifact hashing)

A deterministic byte encoding built from the kernel's canonical primitives
(`Noema.Graph.Canon`).  Every node starts with a distinct tag and every list is
length-prefixed, as in `Canon.encExpr`. -/

open Canon in
def encIRExpr : IRExpr → Bytes
  | .var i => encNat 0 ++ encNat i
  | .lit l => encNat 1 ++ encLit l
  | .mkClo f => encNat 2 ++ encNat f
  | .app f a => encNat 3 ++ encIRExpr f ++ encIRExpr a
  | .letE v b => encNat 4 ++ encIRExpr v ++ encIRExpr b
  | .global g => encNat 5 ++ encNat g
  | .con t k as => encNat 6 ++ encStr t ++ encNat k ++ encNat as.length ++ as.flatMap encIRExpr
  | .case s as => encNat 7 ++ encIRExpr s ++ encNat as.length ++ as.flatMap encIRExpr
  | .prim p as => encNat 8 ++ encPrim p ++ encNat as.length ++ as.flatMap encIRExpr
  | .ite c t e => encNat 9 ++ encIRExpr c ++ encIRExpr t ++ encIRExpr e
  | .perform o a => encNat 10 ++ encStr o ++ encIRExpr a
  | .fail m => encNat 11 ++ encStr m

open Canon in
/-- Canonical encoding of a whole IR program (format version tag first). -/
def IRProgram.encode (prog : IRProgram) : Canon.Bytes :=
  encStr "noema-ir/1" ++
  encList (fun (g : IRGlobal) => encStr g.name ++ encIRExpr g.body) prog.globals ++
  encList (fun (f : IRFun) => encIRExpr f.body) prog.funs ++
  encIRExpr prog.entry

end Noema.Compile
