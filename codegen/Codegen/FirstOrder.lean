import Codegen.Kernel
import Noema.Core.Check

/-!
# Pure first-order exports from a kernel program (WG-7276)

Use the kernel checker's declared types, the kernel lowerer's environment, statements,
primitive operations and evaluation order, and a scalar calling convention. A direct
call takes all the leading binders at once. A sole unit parameter needs no run-time
argument. An internal function which immediately opens a single-constructor product
can receive its fields directly when every caller constructs that product at the call.
Neither optimization depends on the producer's names or on a particular target.
-/
namespace Codegen.FirstOrder

open Kernel

private def integer : KTy → Bool
  | .u8 | .u16 | .u32 | .u64 | .u128 | .i8 | .i16 | .i32 | .i64 | .i128 => true
  | _ => false

private def scalar (t : KTy) : Bool := integer t || t == .bool || t == .unit

/-- Only operations that return a scalar and have no failure path. Target tables
decide which widths and code-model operations can actually be printed. -/
private def supported : Noema.Prim → Bool
  | .iBin op _ => match op with
    | .add | .sub | .mul | .and | .or | .xor => true
    | _ => false
  | .iCmp .. | .iUn .. | .iConv .. | .boolEq | .boolNot | .boolAnd | .boolOr
  | .u64Add | .u64Sub | .u64Mul | .u64Lt | .u64Eq => true
  | _ => false

private abbrev Names := List (DefId × String)

/-- Check the entire reachable closure before emitting anything. The check of each
body includes unresolved references, argument and result types, and free variables.
In a program obtained from a snapshot the object identities share one namespace. -/
private def visit (P : Noema.Program) (exports : Names) :
    Nat → List DefId → Names → DefId → Except String Names
  | 0, _, _, d => throw s!"lowering.call-depth: {d}"
  | fuel + 1, path, seen, d => do
    if (seen.lookup d).isSome then return seen
    if path.contains d then throw s!"lowering.recursion: {d}"
    let some dd := P.def? d | throw s!"lowering.missing-definition: {d}"
    if dd.params != 0 then throw s!"lowering.polymorphic: {d}"
    if let diag :: _ := Noema.Check.wfObject P (.defn dd) then
      throw s!"lowering.malformed: {d}: {reprStr diag}"
    if let .error diag := Noema.Check.checkObject P d (.defn dd) then
      throw s!"lowering.type: {d}: {reprStr diag}"
    let mut done := seen
    for dep in dd.body.refs do
      if (P.def? dep).isSome then
        done ← visit P exports fuel (d :: path) done dep
    let name := (exports.lookup d).getD ("nm_dep_" ++ toString done.length)
    if (exports.lookup d).isNone && exports.any (·.2 == name) then
      throw s!"lowering.name-collision: {d}: {name}"
    return (d, name) :: done

/-- The caller passes an immediate product's fields in declaration order.
The ordinary checker has already compared the constructor and each field against
the sole formal parameter. Other product values cannot cross this boundary. -/
private def arguments (d : DefId) (params : List KTy) (args : List KE) : M (List KE) := do
  if params.length != args.length then
    throw s!"lowering.call-arity: {d} expects {params.length}, got {args.length}"
  match params, args with
  | [.adt ..], [.con _ _ 0 xs] => pure xs
  | [.adt ..], _ => throw s!"lowering.product-argument: {d}"
  | _, _ => pure args

/-- The ordinary kernel lowerer also implements closure construction and indirect
calls. Here only a saturated reference may be called. Reuse the same atomization
and branch blocks so even discarded unit arguments are evaluated in order. -/
private def term (names : Names) : Nat → Env → KE → M (Ex × KTy)
  | 0, _, _ => throw "lowering.expression-depth"
  | fuel + 1, env, e => do
    let lower := term names fuel env
    match e with
    | .var i =>
      match env[i]? with
      | some (.arrow .., _) => throw "lowering.recursion: function self reference"
      | some (.adt .., _) => throw "lowering.product-escape"
      | some (.unit, _) => litEx .unit
      | _ => lookupVar env i
    | .lit l =>
      unless scalar l.ty do throw s!"lowering.literal: {l.ty.fmt}"
      litEx l
    | .letE v body =>
      let (x, t) ← lower v
      let n ← newLocal "x" (← ctyM t)
      emit (.set n x)
      term names fuel ((t, .loc n) :: env) body
    | .ref .. | .app .. =>
      let (.ref d [], args) := appSpine e | throw "lowering.indirect-call"
      let some name := names.lookup d | throw s!"lowering.missing-callee: {d}"
      let some dd := (← get).prog.def? d | throw s!"lowering.missing-definition: {d}"
      let (params, res) := peelParams (fnArity dd.body) dd.ty
      let xs ← (← arguments d params args).mapM fun arg => do
        let (x, t) ← lower arg
        atom t x
      return (.call name (if params == [.unit] then [] else xs), res)
    | .prim p args =>
      unless supported p do throw s!"lowering.unsupported: {primId p}"
      let xs ← args.mapM fun arg => do
        let (x, t) ← lower arg
        atom t x
      lowerPrim p xs
    | .ite c yes no =>
      let (cond, ct) ← lower c
      let cond ← atom ct cond
      let ((x, t), thenBlock) ← withBlock (lower yes)
      let ((y, _), elseBlock) ← withBlock (lower no)
      let r ← newLocal "r" (← ctyM t)
      emit (.ite cond (thenBlock ++ [.set r x]) (elseBlock ++ [.set r y]))
      return (.var r, t)
    | .fn .. => throw "lowering.closure"
    | .con .. | .case .. => throw "lowering.unsupported-product"
    | .perform op _ => throw s!"lowering.effect: {op}"
    | .fail _ msg => throw s!"lowering.failure: {msg}"

private def param (i : Nat) := "a" ++ toString i

/-- Each leading function binds its argument at index 0 and itself at 1. A case
arm sees its fields in reverse order, followed by the original binders. The erased
slots remain in the environment so indices never shift. -/
private def function (names : Names) (isExport : Bool) (dd : Noema.DefDecl) (name : String) : M Decl := do
  let n := fnArity dd.body
  let (bs, body) := peelFns n dd.body
  let (doms, res) := peelParams n dd.ty
  if bs.any (fun (_, eff, _) => !eff.isEmpty) then throw "lowering.effect"
  if isExport && (!integer res || (doms != [.unit] && !doms.all integer)) then
    throw "lowering.export-signature: expected integer parameters and result or a nullary integer function"
  unless scalar res do throw s!"lowering.result: {res.fmt}"
  let env : Env := (bs.zipIdx.reverse.flatMap fun ((t, eff, cod), i) =>
    [(t, .loc (param i)), (.arrow t eff cod, .loc "")])
  let (types, env, body) ← match doms, body with
    | [.unit], _ => pure ([], env, body)
    | [.adt id ts], .case (.var 0) [arm] => do
      let P := (← get).prog
      let some td := P.type? id | throw s!"lowering.missing-type: {id}"
      if let diag :: _ := Noema.Check.wfObject P (.type td) then
        throw s!"lowering.malformed: {id}: {reprStr diag}"
      let [ctor] := td.ctors | throw s!"lowering.product-shape: {id}"
      let fields := ctor.inst ts
      let slots : Env := fields.zipIdx.map fun (t, i) => (t, .loc (param i))
      pure (fields, slots.reverse ++ env, arm)
    | _, _ => pure (doms, env, body)
  unless types.all scalar do throw "lowering.non-scalar-parameter"
  let params ← types.zipIdx.mapM fun (t, i) => do pure (Var.mk (param i) (← ctyM t))
  let (x, _) ← term names 4096 env body
  emit (.ret x)
  let fs := (← get).fn
  return .func (.mk name name (← ctyM res) params fs.locals.reverse []
    "entry" [.mk "entry" fs.stmts.reverse])

/-- Lower exactly the reachable definitions, with the emitted name and original
definition id of every function in declaration order. Export names are verbatim.
The target must still check the module before printing it. -/
def lowerWithOrigins (P : Noema.Program) (exports : List (Noema.DefId × String)) :
    Except String (Module × List (String × Noema.DefId)) := do
  if (exports.map (·.1)).eraseDups.length != exports.length ||
      (exports.map (·.2)).eraseDups.length != exports.length then
    throw "lowering.duplicate-export"
  let mut names := []
  for (d, _) in exports do
    names ← visit P exports 1024 [] names d
  let order := names.reverse
  let decls ← order.mapM fun (d, name) => do
    let some dd := P.def? d | throw s!"lowering.missing-definition: {d}"
    match (function names (exports.lookup d).isSome dd name).run { prog := P } with
    | .ok (decl, _) => pure decl
    | .error msg => throw s!"def {d}: {msg}"
  return (.mk decls, order.map Prod.swap)

def lower (P : Noema.Program) (exports : List (Noema.DefId × String)) : Except String Module :=
  (lowerWithOrigins P exports).map (·.1)

end Codegen.FirstOrder
