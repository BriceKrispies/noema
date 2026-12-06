import Noema.Core.Check
/-!
# Agreement statements generated from the primitive object (pure, WG-6272)

A primitive's agreement claim is not free text.  `renderStatement` produces the statement from the object
itself, by one quoting function:

* the reference definition (`PrimitiveDecl.ref`) is quoted as a `Noema.Expr` term, for the fragment
  `fn` (with effect-free arrows), `var`, `lit` and `prim` over base argument types;
* the fast implementation (`FastImpl.prim q`) is quoted as a `Noema.Prim` term;
* the binders are the parameter types of the reference, each mapped to its Lean carrier type.

The statement is `∀ x₀ … xₙ, (fast) x₀ … xₙ = (reference) x₀ … xₙ` (`Obligation.primAgree`), where
`reference` is `Noema.Primitive.runFn`, a Lean denotation of the quoted expression over the Noema
`Prim.eval` (`denote`, `runFn`).  `Admission` (`Admit.lean`) refuses any stored agreement text that
differs from this rendering, so a proof about another function cannot be attached to this object.

Two kinds of evidence are then accepted for the generated statement:

* `Evidence.leanTerm`: a Lean proof of the statement, checked by the sandboxed checker
  (`NoemaShell.ProofCheck`); its statement is `render`'s output for this very object;
* `Evidence.decide`: exhaustive enumeration over a finite domain (bool, u8, u16 arguments, at most
  65536 argument tuples), run on the reference machine (`Noema.run`) and the kernel primitive, no
  Lean checker involved.

The Lean denotation `denote` is not the machine: the machine agreement is what `decide` checks
and what the probe in `Admit.lean` samples.  See `docs/SECURITY.md`, "Primitive agreement".
-/
namespace Noema.Primitive

open Noema

/-- Lean carrier type and literal constructor of a base argument type. -/
def leanBase : Ty → Option (String × String)
  | .int => some ("Int", "int") | .bool => some ("Bool", "bool") | .str => some ("String", "str")
  | .u8 => some ("UInt8", "u8") | .u16 => some ("UInt16", "u16") | .u32 => some ("UInt32", "u32")
  | .u64 => some ("UInt64", "u64") | .i32 => some ("UInt32", "i32") | .i64 => some ("UInt64", "i64")
  | .f32 => some ("UInt32", "f32") | .f64 => some ("UInt64", "f64")
  | .i8 => some ("UInt8", "i8") | .i16 => some ("UInt16", "i16") | .char => some ("Char", "char")
  -- `u128` and `i128` are two words: no single Lean carrier, so no generated statement
  | _ => none

/-- A Lean string literal with the escapes the Lean lexer needs. -/
def quoteString (s : String) : String :=
  "\"" ++ String.join (s.toList.map fun c =>
    if c == '"' then "\\\"" else if c == '\\' then "\\\\" else if c == '\n' then "\\n" else c.toString) ++ "\""

def quoteTy : Ty → Option String
  | .int => some "Noema.Ty.int" | .bool => some "Noema.Ty.bool" | .str => some "Noema.Ty.str"
  | .unit => some "Noema.Ty.unit" | .u64 => some "Noema.Ty.u64" | .u8 => some "Noema.Ty.u8"
  | .u16 => some "Noema.Ty.u16" | .u32 => some "Noema.Ty.u32" | .i32 => some "Noema.Ty.i32"
  | .i64 => some "Noema.Ty.i64" | .f32 => some "Noema.Ty.f32" | .f64 => some "Noema.Ty.f64"
  | .i8 => some "Noema.Ty.i8" | .i16 => some "Noema.Ty.i16" | .u128 => some "Noema.Ty.u128"
  | .i128 => some "Noema.Ty.i128" | .char => some "Noema.Ty.char"
  | .arrow a [] b =>
    match quoteTy a, quoteTy b with
    | some qa, some qb => some s!"(Noema.Ty.arrow {qa} [] {qb})"
    | _, _ => none
  | _ => none

def quoteLit : Lit → Option String
  | .int v => some s!"(Noema.Lit.int ({v}))"
  | .bool v => some s!"(Noema.Lit.bool {v})"
  | .str v => some s!"(Noema.Lit.str {quoteString v})"
  | .unit => some "Noema.Lit.unit"
  | .u64 v => some s!"(Noema.Lit.u64 {v})" | .u8 v => some s!"(Noema.Lit.u8 {v})"
  | .u16 v => some s!"(Noema.Lit.u16 {v})" | .u32 v => some s!"(Noema.Lit.u32 {v})"
  | .i32 v => some s!"(Noema.Lit.i32 {v})" | .i64 v => some s!"(Noema.Lit.i64 {v})"
  | .f32 v => some s!"(Noema.Lit.f32 {v})" | .f64 v => some s!"(Noema.Lit.f64 {v})"
  | .i8 v => some s!"(Noema.Lit.i8 {v})" | .i16 v => some s!"(Noema.Lit.i16 {v})"
  | .u128 lo hi => some s!"(Noema.Lit.u128 {lo} {hi})" | .i128 lo hi => some s!"(Noema.Lit.i128 {lo} {hi})"
  | .char c => some s!"(Noema.Lit.char (Char.ofNat {c.val.toNat}))"
  | .bytes _ => none

/-- A kernel primitive as a Lean term: its derived `Repr` is constructor notation. -/
def quotePrim (p : Prim) : String := "(" ++ reprStr p ++ ")"

mutual
/-- The reference body, for the fragment `fn`/`var`/`lit`/`prim`. -/
def quoteExpr : Expr → Option String
  | .var i => some s!"(Noema.Expr.var {i})"
  | .lit l => (quoteLit l).map fun s => s!"(Noema.Expr.lit {s})"
  | .fn a [] c b =>
    match quoteTy a, quoteTy c, quoteExpr b with
    | some qa, some qc, some qb => some s!"(Noema.Expr.fn {qa} [] {qc} {qb})"
    | _, _, _ => none
  | .prim p args => (quoteExprs args).map fun s => s!"(Noema.Expr.prim {quotePrim p} [{s}])"
  | _ => none

def quoteExprs : List Expr → Option String
  | [] => some ""
  | [e] => quoteExpr e
  | e :: es =>
    match quoteExpr e, quoteExprs es with
    | some a, some b => some (a ++ ", " ++ b)
    | _, _ => none
end

/-! ## Denotation of the quoted fragment -/

mutual
/-- Evaluate a quoted body over its environment (index 0 is the innermost binder). -/
def denote : Expr → List Lit → Except String Lit
  | .var i, env => match env[i]? with
    | some v => .ok v
    | none => .error "unbound variable"
  | .lit l, _ => .ok l
  | .prim p args, env =>
    match denoteList args env with
    | .ok vs => Prim.eval p vs
    | .error e => .error e
  | _, _ => .error "outside the quoted fragment"

def denoteList : List Expr → List Lit → Except String (List Lit)
  | [], _ => .ok []
  | a :: as, env =>
    match denote a env, denoteList as env with
    | .ok v, .ok vs => .ok (v :: vs)
    | .error e, _ => .error e
    | _, .error e => .error e
end

/-- Apply a quoted `fn` chain to the arguments: each `fn` binds its argument at 0 and itself at 1
(the machine's layout, `Plan.paramVars`). -/
def runFn : Expr → List Lit → List Lit → Except String Lit
  | .fn _ _ _ b, env, a :: as => runFn b (a :: Lit.unit :: env) as
  | e, env, [] => denote e env
  | _, _, _ => .error "arity"

/-! ### Equations of the denotation

Proof scripts for a generated statement rewrite with these names.  Unfolding `denote` or `runFn`
in a checked file would declare equation lemmas there, which the checker refuses. -/

theorem denote_lit (l : Lit) (env : List Lit) : denote (.lit l) env = .ok l := rfl

theorem denote_var (i : Nat) (env : List Lit) :
    denote (.var i) env = (match env[i]? with | some v => .ok v | none => .error "unbound variable") := rfl

theorem denote_prim (p : Prim) (args : List Expr) (env : List Lit) :
    denote (.prim p args) env =
      (match denoteList args env with | .ok vs => Prim.eval p vs | .error e => .error e) := rfl

theorem denoteList_nil (env : List Lit) : denoteList [] env = .ok [] := rfl

theorem denoteList_cons (a : Expr) (as : List Expr) (env : List Lit) :
    denoteList (a :: as) env =
      (match denote a env, denoteList as env with
        | .ok v, .ok vs => .ok (v :: vs) | .error e, _ => .error e | _, .error e => .error e) := rfl

theorem runFn_fn (dom : Ty) (eff : List EffId) (cod : Ty) (b : Expr) (env : List Lit) (a : Lit)
    (as : List Lit) : runFn (.fn dom eff cod b) env (a :: as) = runFn b (a :: Lit.unit :: env) as := rfl

theorem runFn_nil (e : Expr) (env : List Lit) : runFn e env [] = denote e env := by
  cases e <;> rfl

/-! ## Rendering -/

/-- The statement of a primitive, rendered from the object. -/
structure Rendered where
  binders : List (String × String)
  fast : String
  reference : String
  deriving Repr, DecidableEq

def paramSpecs : List Ty → Option (List (String × String))
  | [] => some []
  | t :: ts =>
    match leanBase t, paramSpecs ts with
    | some s, some rest => some (s :: rest)
    | _, _ => none

/-- The statement that a claimed fast path of `d` must prove.  `Except.error` names what has no
generated statement. -/
def renderStatement (d : PrimitiveDecl) : Except String Rendered :=
  if d.ref.params != 0 then .error "a reference with type parameters has no generated statement"
  else
    let ps := (Check.Ty.curried d.ref.ty).1
    match paramSpecs ps with
    | none => .error "a parameter type has no generated statement (int, bool, str, char, fixed-width integer up to 64 bits and float have one; u128, i128 and the other types do not)"
    | some specs =>
      match d.fast with
      | none => .error "no fast implementation"
      | some (.prim p) =>
        match quoteExpr d.ref.body with
        | none => .error "the reference body is outside the quoted fragment (fn, var, lit, prim)"
        | some e =>
          let names := (List.range specs.length).map fun i => s!"x{i}"
          let binders := (names.zip specs).map fun (n, (lt, _)) => (n, lt)
          let lits := ", ".intercalate ((names.zip specs).map fun (n, (_, ct)) => s!"Noema.Lit.{ct} {n}")
          let binds := if names.isEmpty then "" else "fun " ++ " ".intercalate names ++ " => "
          .ok { binders,
                fast := binds ++ s!"Noema.Prim.eval {quotePrim p} [{lits}]",
                reference := binds ++ s!"Noema.Primitive.runFn {e} [] [{lits}]" }
      | some _ => .error "only a kernel primitive fast path has a generated statement (foreign and intrinsic paths do not)"

/-! ## Finite domains (exhaustive decide) -/

/-- Number of values of a finite argument type. -/
def finiteSize : Ty → Option Nat
  | .bool => some 2 | .u8 => some 256 | .u16 => some 65536 | _ => none

def finiteLits : Ty → List Lit
  | .bool => [.bool false, .bool true]
  | .u8 => (List.range 256).map fun n => .u8 (UInt8.ofNat n)
  | .u16 => (List.range 65536).map fun n => .u16 (UInt16.ofNat n)
  | _ => []

/-- Every argument tuple of the parameter types, when the domain is finite and has at most 65536
tuples; `none` otherwise. -/
def finiteRows (ps : List Ty) : Option (List (List Lit)) :=
  match ps.mapM finiteSize with
  | none => none
  | some sizes => if sizes.prod > 65536 then none else some (rows ps)
where
  rows : List Ty → List (List Lit)
    | [] => [[]]
    | t :: ts => (finiteLits t).flatMap fun l => (rows ts).map (l :: ·)

end Noema.Primitive
