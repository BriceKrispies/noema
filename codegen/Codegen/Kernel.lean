import Noema.Core.Syntax
import Noema.Core.Check
import Noema.Api.Json
import Noema.Graph.Hash
import Std.Data.HashMap
import Codegen.Partition
import Codegen.Code
import Codegen.Target
import Codegen.Totality
import Codegen.Outline
/-!
# `Codegen.Kernel`: Noema definitions to the code model (WG-6697)

The lowering from the definitions a store holds (the kernel terms `Noema.Expr` of a `Noema.Program`, the terms the
reference machine evaluates) to `Codegen.Module`, for every target whose table lists the constructs it uses
(Rust now).  Types are read from the program: every binder carries its type, so the lowering is syntax directed.

**Shape.**

* a kernel type is a code-model type: `int` is `sint 128` (a result beyond 128 bits is a trap, never a wrong
  value: the code model has no unbounded integer), `bool` and `unit` are `uint 8`, `char` is `uint 32`, `str` is
  `Ty.str`, fixed widths and floats are themselves, `array t` is `Ty.array`, a function type is `Ty.clo`, an
  algebraic type with one constructor is a record (`agg`) and one with several is a sum (`sum`), both
  instantiated at its type arguments (a generic definition is lowered once per instance);
* a definition instance is a function (a definition whose body is a function takes that function's argument; any
  other definition is a function of no argument, evaluated at every reference, as the reference machine does);
* a `fn` is lambda-lifted: a function over its captured values and its argument, and `mkClo` at its site; its
  own recursion (variable 1) is a closure rebuilt from the captured values; only the variables the body reads
  are captured;
* evaluation order is the reference machine's: every operand is bound to a local before the next is evaluated,
  `ite` and `case` are statements assigning a result local, a failure ends the run at the point it is reached;
* a `case` on a one-constructor type that rebuilds that constructor with some fields unchanged is a record
  update (`recUpd`);
* a `case` on a one-constructor type reads a field where its arm uses it (`Slot.fld`), so an arm that uses one field
  of a wide record reads one field, not all of them (WG-6774);
* failures: the machine's structured failures (`fail`, division by zero, checked overflow, out-of-range access,
  ...) are `st.fail` with the machine's message; a result that does not fit the code model's integers is a trap.

**Refusals, before lowering (`scan`).**  A reference to a definition the program does not have
(`lowering.missing-callee`), a definition reachable from a root whose body is a hole (`lowering.hole`: its body,
under its binders, is a `fail` whose message begins `hole`), a host effect (`host.<operation>`), a primitive the
target's table does not list (`prim.<name>`) and a byte buffer (`kernel.ty.bytes`) are refused by name, at the
definition that uses them, under the target's own table.

**Outcome protocol.**  The module has a function `nm_entry() -> str` that evaluates the root and returns the
JSON outcome line the native runtime prints (`{"outcome":"value","value":..}`, `Noema.Backend.encIRValue`), and
`st.fail` ends the program with the `failed` outcome line and exit code 10 (`Noema.Backend.RunOutcome`).  The
`main` that calls `nm_entry` is the target's driver.

Written as ordinary total Lean (fuel for the recursion over terms), not in the ingestible subset.
-/
namespace Codegen.Kernel

open Codegen
open Codegen.Live (stsNodes)

abbrev KTy := Noema.Ty
abbrev KE := Noema.Expr
abbrev DefId := Noema.DefId

/-! ## 1. Names and ids -/

def san (s : String) : String :=
  String.ofList ((s.toList.take 12).map fun c => if c.isAlphanum then c else '_')

/-- An identifier's readable part: up to 40 characters, each one that is not alphanumeric as `_`. -/
def sanLong (s : String) : String :=
  String.ofList ((s.toList.take 40).map fun c => if c.isAlphanum then c else '_')

/-- The first 8 hex digits of the SHA-256 of `key`: the part of a name that tells instances apart (WG-6776). -/
def h8 (key : String) : String := String.ofList ((Noema.Hash.sha256HexBA key.toUTF8).toList.take 8)

/-- The namespace of a store id: the id without its last segment (`""` when it has none). -/
def nsOf (id : String) : String := ".".intercalate (id.splitOn ".").dropLast

/-- Where a declaration of the lowered module belongs (WG-6776, `docs/design/rust-crate-graph.md` §3.1): with the
root (the exports and the entry), fixed in the namespace of its definition or type (no type arguments), or free (an
instance at type arguments, a `show`), placed by the partition with what it depends on. -/
abbrev Place := Codegen.Partition.Place


def intOpName : Noema.IntOp → String
  | .add => "add" | .sub => "sub" | .mul => "mul" | .addChecked => "addChecked" | .subChecked => "subChecked"
  | .mulChecked => "mulChecked" | .div => "div" | .rem => "rem" | .and => "and" | .or => "or" | .xor => "xor"
  | .shl => "shl" | .shr => "shr"

def cmpName : Noema.NumCmp → String
  | .eq => "eq" | .ne => "ne" | .lt => "lt" | .le => "le" | .gt => "gt" | .ge => "ge"

def fOpName : Noema.FloatOp → String
  | .add => "add" | .sub => "sub" | .mul => "mul" | .div => "div" | .min => "min" | .max => "max"

def memName : Noema.MemScalar → String
  | .int w => w.name
  | .float w => w.name

/-- The id of a primitive in a target's table (`prim.<constructor>[.<operator>[.<width>]]`; an array primitive
has no element type in its id). -/
def primId : Noema.Prim → String
  | .intAdd => "prim.intAdd" | .intSub => "prim.intSub" | .intMul => "prim.intMul" | .intDiv => "prim.intDiv"
  | .intMod => "prim.intMod" | .intNeg => "prim.intNeg" | .intLt => "prim.intLt" | .intLe => "prim.intLe"
  | .intEq => "prim.intEq" | .boolNot => "prim.boolNot" | .boolAnd => "prim.boolAnd" | .boolOr => "prim.boolOr"
  | .boolEq => "prim.boolEq" | .strAppend => "prim.strAppend" | .strEq => "prim.strEq" | .strLen => "prim.strLen"
  | .strOfInt => "prim.strOfInt" | .strLt => "prim.strLt" | .strByteLen => "prim.strByteLen"
  | .strByteAt => "prim.strByteAt" | .strOfBytes => "prim.strOfBytes" | .strSlice => "prim.strSlice"
  | .u64Add => "prim.u64Add" | .u64Sub => "prim.u64Sub" | .u64Mul => "prim.u64Mul"
  | .u64AddChecked => "prim.u64AddChecked" | .u64SubChecked => "prim.u64SubChecked"
  | .u64MulChecked => "prim.u64MulChecked" | .u64Lt => "prim.u64Lt" | .u64Eq => "prim.u64Eq"
  | .u64OfInt => "prim.u64OfInt" | .u64ToInt => "prim.u64ToInt"
  | .iBin op w => "prim.iBin." ++ intOpName op ++ "." ++ w.name
  | .iUn op w => "prim.iUn." ++ (match op with | .not => "not" | .neg => "neg") ++ "." ++ w.name
  | .iCmp op w => "prim.iCmp." ++ cmpName op ++ "." ++ w.name
  | .iConv s d => "prim.iConv." ++ s.name ++ "." ++ d.name
  | .iOfInt w => "prim.iOfInt." ++ w.name
  | .iToInt w => "prim.iToInt." ++ w.name
  | .charOfU32 => "prim.charOfU32" | .charToU32 => "prim.charToU32"
  | .charCmp op => "prim.charCmp." ++ cmpName op
  | .fBin op w => "prim.fBin." ++ fOpName op ++ "." ++ w.name
  | .fUn op w => "prim.fUn." ++ (match op with | .neg => "neg" | .abs => "abs" | .sqrt => "sqrt") ++ "." ++ w.name
  | .fFma w => "prim.fFma." ++ w.name
  | .fCmp op w => "prim.fCmp." ++ cmpName op ++ "." ++ w.name
  | .fUno w => "prim.fUno." ++ w.name
  | .fExt => "prim.fExt" | .fTrunc => "prim.fTrunc"
  | .fOfInt w => "prim.fOfInt." ++ w.name
  | .fToInt w => "prim.fToInt." ++ w.name
  | .fToIntSat w d => "prim.fToIntSat." ++ w.name ++ "." ++ d.name
  | .fToBits w => "prim.fToBits." ++ w.name
  | .fOfBits w => "prim.fOfBits." ++ w.name
  | .bytesMake => "prim.bytesMake" | .bytesLen => "prim.bytesLen"
  | .bytesGet k => "prim.bytesGet." ++ memName k | .bytesSet k => "prim.bytesSet." ++ memName k
  | .bytesSlice => "prim.bytesSlice" | .bytesConcat => "prim.bytesConcat"
  | .arrMake _ => "prim.arrMake" | .arrLen _ => "prim.arrLen" | .arrGet _ => "prim.arrGet"
  | .arrSet _ => "prim.arrSet" | .arrPush _ => "prim.arrPush" | .arrSlice _ => "prim.arrSlice"
  | .arrFold _ _ => "prim.arrFold" | .arrMap _ _ => "prim.arrMap" | .arrFoldK _ _ => "prim.arrFoldK"
  | .arrMapK _ _ => "prim.arrMapK" | .arrEmpty _ => "prim.arrEmpty"
  | .callForeign _ _ _ => "prim.callForeign"

/-! ## 2. The scan: what a root reaches, and what the target must list -/


structure Walk where
  prog : Noema.Program
  /-- the definition being walked -/
  site : String
  ids : List String := []
  refs : List DefId := []
  seen : List String := []

def Walk.add (w : Walk) (id : String) : Walk := { w with ids := Target.add w.ids id }

mutual
def walkTy : Nat → Walk → KTy → Walk
  | 0, w, _ => w
  | f + 1, w, t =>
    match t with
    | .int => w.add "kernel.int"
    | .bytes => w.add "kernel.ty.bytes"
    | .array e => walkTy f w e
    | .arrow a _ b => walkTy f (walkTy f w a) b
    | .adt n args =>
      let w := walkTys f w args
      if w.seen.contains n then w
      else
        let w := { w with seen := n :: w.seen }
        match w.prog.type? n with
        | none => w
        | some td => td.ctors.foldl (fun w c => walkTys f w c.fields) w
    | _ => w
def walkTys : Nat → Walk → List KTy → Walk
  | 0, w, _ => w
  | _, w, [] => w
  | f + 1, w, t :: ts => walkTys f (walkTy f w t) ts
end

def walkPrim (w : Walk) (p : Noema.Prim) : Walk :=
  let w := w.add (primId p)
  let w :=
    match p with
    | .arrMake t | .arrLen t | .arrGet t | .arrSet t | .arrPush t | .arrSlice t | .arrEmpty t => walkTy 64 w t
    | .arrFold t s | .arrMap t s | .arrFoldK t s | .arrMapK t s => walkTy 64 (walkTy 64 w t) s
    | _ => w
  -- the signature's own types (an integer operand, a byte buffer result)
  let sg := p.sig
  walkTy 64 (walkTys 64 w sg.1) sg.2

mutual
def walkE : Nat → Walk → KE → Walk
  | 0, w, _ => w
  | f + 1, w, e =>
    match e with
    | .var _ => w
    | .lit l => walkTy 64 w l.ty
    | .fn a _ c b => walkE f (walkTy 64 (walkTy 64 w a) c) b
    | .app g a => walkE f (walkE f w g) a
    | .letE v b => walkE f (walkE f w v) b
    | .ref d targs =>
      let w := walkTys 64 w targs
      match w.prog.def? d with
      | none => (w.add "lowering.missing-callee").add ("lowering.missing-callee:" ++ d)
      | some _ => { w with refs := if w.refs.contains d then w.refs else d :: w.refs }
    | .con _ targs _ args => walkEs f (walkTys 64 w targs) args
    | .case s alts => walkEs f (walkE f w s) alts
    | .prim p args => walkEs f (walkPrim w p) args
    | .ite c t e => walkE f (walkE f (walkE f w c) t) e
    | .perform op a => walkE f (w.add (if String.isPrefixOf "host." op then op else "host." ++ op)) a
    | .fail t m =>
      let w := walkTy 64 w t
      if String.isPrefixOf "hole:" m then w.add "lowering.hole"
      else if String.isPrefixOf "refused:" m then w.add "lowering.refused-body" else w
def walkEs : Nat → Walk → List KE → Walk
  | 0, w, _ => w
  | _, w, [] => w
  | f + 1, w, e :: es => walkEs f (walkE f w e) es
end

/-- Visit the definitions reachable from the roots (at most `fuel` of them). -/
def scanLoop : Nat → Noema.Program → List DefId → List DefId → List (String × List String) →
    List (String × List String)
  | 0, _, _, _, acc => acc
  | _, _, [], _, acc => acc
  | f + 1, P, d :: rest, done, acc =>
    if done.contains d then scanLoop f P rest done acc
    else
      match P.def? d with
      | none => scanLoop f P rest (d :: done) acc
      | some dd =>
        let w : Walk := { prog := P, site := d }
        let w := walkTy 64 w dd.ty
        let w := walkE 100000 w dd.body
        scanLoop f P (rest ++ w.refs) (d :: done) (acc ++ [(d, w.ids)])

/-- The parameter types of a function type (one per arrow) and its final result. -/
def peelParams : Nat → KTy → List KTy × KTy
  | 0, t => ([], t)
  | f + 1, .arrow a _ b => let (ps, r) := peelParams f b; (a :: ps, r)
  | _, t => ([], t)

/-- The result type of a root: the type of `main ()` for `main : unit -> τ`, else the root's own type. -/
def rootResult (ty : KTy) : KTy :=
  match ty with
  | .arrow .unit _ τ => τ
  | _ => ty

mutual
/-- Whether a type holds a function type anywhere (the outcome protocol has no encoding of a closure that a
target can agree on: the reference's closure carries its environment). -/
def arrowIn : Nat → Noema.Program → List String → KTy → Bool × List String
  | 0, _, seen, _ => (false, seen)
  | f + 1, P, seen, t =>
    match t with
    | .arrow _ _ _ => (true, seen)
    | .array e => arrowIn f P seen e
    | .adt n args =>
      let r := arrowInList f P seen args
      if r.1 then r
      else if r.2.contains n then r
      else
        match P.type? n with
        | none => r
        | some td => td.ctors.foldl (fun acc c => if acc.1 then acc else arrowInList f P acc.2 c.fields) (false, n :: r.2)
    | _ => (false, seen)
def arrowInList : Nat → Noema.Program → List String → List KTy → Bool × List String
  | 0, _, seen, _ => (false, seen)
  | _, _, seen, [] => (false, seen)
  | f + 1, P, seen, t :: ts =>
    let r := arrowIn f P seen t
    if r.1 then r else arrowInList f P r.2 ts
end

/-- The places of a kernel program reachable from `roots`, with the construct ids each uses: the scan of the
kernel as a program model, in the shape the contract checks (`Target.checkUses`).  A reference to a definition
that does not exist is a place of the referring definition.  A root is an entry (`main`, whose outcome is printed)
or, with `exports`, a function a host calls: its parameters may be functions, its final result may not hold one. -/
def scanUses (P : Noema.Program) (roots : List DefId) (exports : Bool := false) : List Target.Use :=
  (scanLoop 100000 P roots [] []).map fun (d, ids) =>
    let ids := ids.filter (fun i => !String.isPrefixOf "lowering.missing-callee:" i)
    let closureResult :=
      roots.contains d &&
        (match P.def? d with
         | some dd => (arrowIn 64 P [] (if exports then (peelParams 64 dd.ty).2 else rootResult dd.ty)).1
         | none => false)
    { site := "def " ++ d, ids := if closureResult then Target.add ids "lowering.result.closure" else ids, names := [] }

/-- The names of the definitions a root reaches that the program does not have. -/
def missingCallees (P : Noema.Program) (roots : List DefId) : List DefId :=
  let r := scanLoop 100000 P roots [] []
  let all := r.flatMap (·.2)
  (all.filter (String.isPrefixOf "lowering.missing-callee:")).map (fun i => (i.drop 24).toString)

/-- The refusals of a kernel program under a target's table. -/
def scan (spec : Target.TargetSpec) (P : Noema.Program) (roots : List DefId) (exports : Bool := false) :
    List Target.Refusal :=
  Target.checkUses spec (scanUses P roots exports)

/-! ## 3. The lowering state -/

inductive Slot where
  | loc : String → Slot
  | cap : Nat → Slot
  /-- field `f` of the record held by the atom `e`, read where it is used (WG-6774) -/
  | fld : Ex → String → Slot
  /-- a known function value: the closed term `t` (a reference to a definition whose body is a function, or a closed
  `fn`), the argument a specialised instance was made for (`knownArg?`, `getSpecial`); applying it is a direct call
  of the definition or the function's body, and reading it as a value lowers `t` -/
  | known : KE → Slot
  /-- the function `t` in the environment number `k` (`LS.lamEnvs`), as a value only: the own name of a function whose
  application was lowered as its body (`lowerBeta`), lowered as the closure of `t` where it is read -/
  | lam : Nat → KE → Slot

abbrev Env := List (KTy × Slot)

structure FnSt where
  stmts : List St := []
  locals : List Var := []
  /-- captured entries of the enclosing environment: index, parameter name, type (newest first) -/
  caps : List (Nat × String × KTy) := []
  selfUsed : Bool := false
  /-- set when the body of an inlined fold function names one of its own (absent) self slots -/
  inlSelf : Bool := false

structure LS where
  prog : Noema.Program
  next : Nat := 0
  decls : List Decl := []
  /-- definition instance key -> (function name, takes the function's argument, its kernel type) -/
  insts : List (String × (String × Bool × KTy)) := []
  queue : List (DefId × List KTy × String) := []
  /-- the n-ary worker of a definition instance whose body takes n ≥ 2 arguments at once (WG-6867): instance key ->
  worker name, and the workers still to lower (definition, type arguments, worker name, curried name, n) -/
  workers : List (String × String) := []
  wqueue : List (DefId × List KTy × String × String × Nat) := []
  /-- the workers lowered as the curried applications (their body names an inner function itself) -/
  curriedWorkers : List String := []
  /-- algebraic type instance key -> (code name, is a record) -/
  adts : List (String × (String × Bool)) := []
  shows : List (String × String) := []
  showQueue : List (KTy × String) := []
  fn : FnSt := {}
  /-- the name of the function being lowered: a lambda it lifts is named after it -/
  cur : String := ""
  /-- the definition being lowered: every function lowered for it has the link name `DEF#NAME` (unique, as link names
  are), so the printer can name the definition that holds a failure (WG-6874) -/
  def_ : String := ""
  /-- where the declarations of the function being lowered go -/
  place : Place := {}
  /-- the definitions whose self tail calls must all be lowered to a loop (the tail-only components of one definition
  of `Codegen.Totality`); one that is not stops the lowering -/
  loops : List DefId := []
  /-- the definitions deeper than `Codegen.Totality.stackDepth` calls from a root: their functions check the stack at
  entry (`call.stack`, WG-6874) -/
  deep : List DefId := []
  /-- the tail-only cycles of several definitions, each lowered to one loop per member's instance (WG-6874) -/
  mloops : List (List DefId) := []
  /-- the definitions of bounded recursions (`Codegen.Totality`): the definition, its component's number and bound -/
  bounded : List (DefId × Nat × Nat) := []
  /-- the bound (component, depth) of the instance being lowered when it is a one-argument member of a bounded
  recursion: its function checks the depth at entry (a worker of several arguments checks it itself) -/
  entryBound : Option (Nat × Nat) := none
  /-- declaration name -> where it belongs, newest first -/
  owners : List (String × Place) := []
  /-- every module-level name given so far -> the key it was given for (a collision is an error, never a rename) -/
  given : Std.HashMap String String := {}
  /-- the constants hoisted out of the functions lowered so far (`lowerConst`): key -> function name and kernel type -/
  consts : Std.HashMap String (String × KTy) := {}
  /-- a constant's own body is being lowered: nothing in it is hoisted again -/
  inConst : Bool := false
  /-- how large a function may be before its branches are made functions of their own (`Codegen.Outline`) -/
  outline : Codegen.Outline.Cfg := {}
  /-- the instances specialised to known function arguments (`getSpecial`): key -> name, the ones still to lower
  (definition, type arguments, name, n, the known arguments by position), and how many each definition has -/
  specials : List (String × String) := []
  squeue : List (DefId × List KTy × String × Nat × List (Nat × KE)) := []
  specCount : Std.HashMap DefId Nat := {}
  /-- the definition and key of the specialised instance being lowered -/
  curSpec : Option (DefId × String) := none
  /-- the environments of the functions applied as their bodies (`Slot.lam`) -/
  lamEnvs : Array Env := #[]

abbrev M := StateT LS (Except String)

def fresh (p : String) : M String := do
  let s ← get
  set { s with next := s.next + 1 }
  pure (p ++ "_" ++ toString s.next)

def emit (st : St) : M Unit :=
  modify fun s => { s with fn := { s.fn with stmts := st :: s.fn.stmts } }

def declareLocal (x : String) (t : Ty) : M Unit :=
  modify fun s => { s with fn := { s.fn with locals := Var.mk x t :: s.fn.locals } }

def declName : Decl → String := Codegen.Partition.declName

def pushDeclAt (p : Place) (d : Decl) : M Unit :=
  modify fun s => { s with decls := d :: s.decls, owners := (declName d, p) :: s.owners }

def pushDecl (d : Decl) : M Unit := do pushDeclAt (← get).place d

/-- Give the module-level name `nm` for `key`; two keys with one name stop the lowering, both named. -/
def giveName (nm key : String) : M String := do
  match (← get).given.get? nm with
  | some k => if k == key then pure nm else throw ("name collision: " ++ nm ++ " for " ++ k ++ " and " ++ key)
  | none =>
    modify fun s => { s with given := s.given.insert nm key }
    pure nm

/-- Declare the function `f` where the function being lowered belongs, split along its large branches
(`Codegen.Outline.split`): the functions cut from it go to the same place and are given their names here, so a
collision stops the lowering. -/
def pushFuncAt (p : Place) (f : Func) : M Unit := do
  match Codegen.Outline.split (← get).outline f with
  | [] => pure ()
  | f' :: gs =>
    pushDeclAt p (.func f')
    for g in gs do
      match g with
      | .mk n _ _ _ _ _ _ _ => let _ ← giveName n ("outlined " ++ n)
      pushDeclAt p (.func g)

def pushFunc (f : Func) : M Unit := do pushFuncAt (← get).place f

/-- Start lowering the function `name`, whose declarations go to `p`: its locals, labels and lambdas are numbered from
0, so a function's text does not depend on what was lowered before it (WG-6776). -/
def startFn (name : String) (p : Place) : M Unit :=
  modify fun s => { s with next := 0, cur := name, place := p, def_ := "", curSpec := none }

/-- Run `m` collecting the statements it emits instead of emitting them. -/
def withBlock {α : Type} (m : M α) : M (α × List St) := do
  let saved := (← get).fn.stmts
  modify fun s => { s with fn := { s.fn with stmts := [] } }
  let a ← m
  let body := (← get).fn.stmts.reverse
  modify fun s => { s with fn := { s.fn with stmts := saved } }
  pure (a, body)

/-- Run `m` as a new function body: the enclosing function's state is kept aside and restored. -/
def withFn {α : Type} (m : M α) : M (α × FnSt) := do
  let saved := (← get).fn
  modify fun s => { s with fn := {} }
  let a ← m
  let mine := (← get).fn
  modify fun s => { s with fn := saved }
  pure (a, mine)

/-! ## 4. Types -/

def wty (w : Noema.IntWidth) : Ty := if w.signed then .sint w.bits else .uint w.bits

def fty (w : Noema.FloatWidth) : Ty := match w with | .f32 => .float 32 | .f64 => .float 64

def I128 : Ty := .sint 128
def U8 : Ty := .uint 8
def U64 : Ty := .uint 64
def U128 : Ty := .uint 128

def ctorName (k : Nat) : String := "C" ++ toString k
/-- The code name of the positional field `k` of an aggregate: `f_` and the decimal index (`f_0`, `f_32`).  The
shape `f_<digits>` is one no target reserves: a reserved word or primitive type name (Rust `f32`/`f64`, C `int8_t`,
...) has no `_` directly after a lone `f`, so no field count can collide (`NoemaTests.TargetTest` checks every
target's reserved list against the shape).  The old `f<digits>` met Rust's `f32` and `f64` at fields 32 and 64
(WG-6864). -/
def fieldName (k : Nat) : String := "f_" ++ toString k

/-- The shape of every `fieldName`: `f_` and one or more decimal digits. -/
def isFieldNameShape (n : String) : Bool :=
  match n.toList with
  | 'f' :: '_' :: ds => !ds.isEmpty && ds.all Char.isDigit
  | _ => false

def isSumTy (td : Noema.TypeDecl) : Bool := td.ctors.length != 1

/-- The code name of an algebraic type: `T` and its whole identifier with every character that is not
alphanumeric replaced by `_`, so a type keeps one readable name across builds (`eid.impl.View` is
`Teid_impl_View`).  An instance at type arguments, or a name already taken, adds 8 hex digits of the hash of its
key, so the name depends on what the type is, never on the order types were met (WG-6776). -/
def typeName (n : String) (plain : Bool) (key : String) : M String := do
  let base := "T" ++ String.ofList (n.toList.map fun c => if c.isAlphanum then c else '_')
  let taken := (← get).given.contains base
  giveName (if plain && !taken then base else base ++ "_" ++ h8 key) key

def cty : Nat → KTy → M Ty
  | 0, _ => throw "type nesting too deep"
  | f + 1, t =>
    match t with
    | .int => pure .big
    | .bool => pure U8
    | .unit => pure U8
    | .str => pure .str
    | .u64 => pure (.uint 64) | .u8 => pure (.uint 8) | .u16 => pure (.uint 16) | .u32 => pure (.uint 32)
    | .i32 => pure (.sint 32) | .i64 => pure (.sint 64) | .i8 => pure (.sint 8) | .i16 => pure (.sint 16)
    | .u128 => pure (.uint 128) | .i128 => pure (.sint 128) | .char => pure (.uint 32)
    | .f32 => pure (.float 32) | .f64 => pure (.float 64)
    | .bytes => pure (.array U8)
    | .array e => do pure (.array (← cty f e))
    | .tvar _ => throw "a type variable survived instantiation"
    | .arrow a _ b => do pure (.clo [← cty f a] (← cty f b))
    | .adt n args => do
      let key := t.fmt
      match (← get).adts.lookup key with
      | some (nm, isRec) => pure (if isRec then .agg nm else .sum nm)
      | none =>
        let td ← match (← get).prog.type? n with
          | some td => pure td
          | none => throw ("unknown type " ++ n)
        let nm ← typeName n args.isEmpty ("type|" ++ key)
        let tp : Place := { fixed := args.isEmpty, home := nsOf n }
        let isRec := !isSumTy td
        modify fun s => { s with adts := (key, (nm, isRec)) :: s.adts }
        if isRec then
          let fs ← match td.ctors with
            | [c] => c.fields.mapM (fun ft => cty f (Noema.Ty.subst args ft))
            | _ => throw "record shape"
          pushDeclAt tp (.aggregate nm ((List.range fs.length).zip fs |>.map fun (i, ft) => (fieldName i, ft)))
          pure (.agg nm)
        else
          let cs ← td.ctors.mapM fun c => c.fields.mapM (fun ft => cty f (Noema.Ty.subst args ft))
          pushDeclAt tp (.sum nm ((List.range cs.length).zip cs |>.map fun (k, fs) => (ctorName k, fs)))
          pure (.sum nm)

def ctyM (t : KTy) : M Ty := cty 256 t

/-- The field types of constructor `k` of the algebraic type `n` at `args`. -/
def ctorFields (n : String) (args : List KTy) (k : Nat) : M (List KTy) := do
  let td ← match (← get).prog.type? n with
    | some td => pure td
    | none => throw ("unknown type " ++ n)
  match td.ctors[k]? with
  | some c => pure (Noema.CtorDecl.inst c args)
  | none => throw ("constructor out of range in " ++ n)

/-! ## 5. Small expression builders -/

def kI (n : Int) : Ex := .bigOp .lit [.strLit (toString n)]
def bLt (a b : Ex) : Ex := .bigOp .lt [a, b]
def bLe (a b : Ex) : Ex := .bigOp .le [a, b]
def bSub (a b : Ex) : Ex := .bigOp .sub [a, b]
def bofU (e : Ex) : Ex := .bigOp .ofU [.conv U128 U64 e]
def toU64 (e : Ex) : Ex := .conv U64 I128 (.bigOp .toS [e])
def k8 (n : Nat) : Ex := .int U8 n
def k64 (n : Nat) : Ex := .int U64 n
def vx (x : String) : Ex := .var x
def lit (s : String) : Ex := .strLit s
def bor8 (a b : Ex) : Ex := .bin .bor U8 a b
def band8 (a b : Ex) : Ex := .bin .band U8 a b
def catE (a b : Ex) : Ex := .strOp .cat [a, b]

def catAll : List Ex → Ex
  | [] => lit ""
  | [e] => e
  | e :: es => catE e (catAll es)

def cmpOf : Noema.NumCmp → CmpOp
  | .eq => .eq | .ne => .ne | .lt => .lt | .le => .le | .gt => .gt | .ge => .ge

/-- A condition (0/1) that is true when any of `cs` is. -/
def anyE : List Ex → Ex
  | [] => k8 0
  | [c] => c
  | c :: cs => bor8 c (anyE cs)

/-- An expression that is bound to no local: a variable, a literal, or a field of a variable (`Slot.fld`: the record is
an atom nothing assigns while the field can be read, and a read cannot fail, so reading it where it is used is the same
run, and no local keeps a second reference to the field's value, WG-7259). -/
def isAtom : Ex → Bool
  | .var _ => true
  | .field (.var _) _ => true
  | .int _ _ => true
  | .floatBits _ _ => true
  | .strLit _ => true
  | _ => false

/-- An `int` operand that is a machine integer of at most 64 bits converted (`iToInt w x`): its width and `x`.  An index
of this form (`str.byteAt`, `arrGet`, `arrSet`) is checked against the length in the machine word: `x as u64` is at least the
length exactly when `x` is negative (it wraps to at least `2^63`) or at or past the length, which is the check and the
failure of the `int` index, without an unbounded integer (`Build.lean`, "Machine indices"). -/
def machineIndex? : KE → Option (Noema.IntWidth × KE)
  | .prim (.iToInt w) [x] => if w.bits ≤ 64 then some (w, x) else none
  | _ => none

/-- Bind a value to a local unless it is already an atom, so that the next operand is evaluated after it. -/
def atom (t : KTy) (e : Ex) : M Ex :=
  if isAtom e then pure e
  else do
    let x ← fresh "t"
    declareLocal x (← ctyM t)
    emit (.set x e)
    pure (.var x)

/-- A fresh local of type `t`. -/
def newLocal (p : String) (t : Ty) : M String := do
  let x ← fresh p
  declareLocal x t
  pure x


/-- The head and the arguments (in order) of an application. -/
def kspine : Nat → KE → KE × List KE
  | 0, e => (e, [])
  | f + 1, .app g a => let (h, as) := kspine f g; (h, as ++ [a])
  | _, e => (e, [])

/-- The number of `fn`s a body starts with. -/
def chainArity : Nat → KE → Nat
  | 0, _ => 0
  | f + 1, .fn _ _ _ b => chainArity f b + 1
  | _, _ => 0

/-- End the run with the structured failure `msg` when `c` holds. -/
def failIf (c : Ex) (msg : String) : M Unit := emit (.ite c [.fail (lit msg)] [])

/-! ## 6. Literals -/

def two64 : Nat := 18446744073709551616

def litEx : Noema.Lit → M (Ex × KTy)
  | .int v => pure (kI v, .int)
  | .bool b => pure (k8 (if b then 1 else 0), .bool)
  | .str s => pure (lit s, .str)
  | .unit => pure (k8 0, .unit)
  | .u64 v => pure (.int (.uint 64) v.toNat, .u64)
  | .u8 v => pure (.int (.uint 8) v.toNat, .u8)
  | .u16 v => pure (.int (.uint 16) v.toNat, .u16)
  | .u32 v => pure (.int (.uint 32) v.toNat, .u32)
  | .i32 v => pure (.int (.sint 32) v.toNat, .i32)
  | .i64 v => pure (.int (.sint 64) v.toNat, .i64)
  | .i8 v => pure (.int (.sint 8) v.toNat, .i8)
  | .i16 v => pure (.int (.sint 16) v.toNat, .i16)
  | .u128 lo hi => pure (.int (.uint 128) (lo.toNat + two64 * hi.toNat), .u128)
  | .i128 lo hi => pure (.int (.sint 128) (lo.toNat + two64 * hi.toNat), .i128)
  | .char c => pure (.int (.uint 32) c.val.toNat, .char)
  | .f32 v => pure (.floatBits 32 v.toNat, .f32)
  | .f64 v => pure (.floatBits 64 v.toNat, .f64)
  | .bytes b => pure (.mkArr U8 (b.bytes.map fun v => k8 v.toNat), .bytes)

/-! ## 7. Environments and closures -/

def lookupVar (Γ : Env) (i : Nat) : M (Ex × KTy) :=
  match Γ[i]? with
  | none => throw "unbound variable"
  | some (t, .loc n) => do
    if n == "slf" then modify fun s => { s with fn := { s.fn with selfUsed := true } }
    if n == "inl_slf" then modify fun s => { s with fn := { s.fn with inlSelf := true } }
    pure (.var n, t)
  | some (t, .fld e fl) => pure (.field e fl, t)
  | some (_, .known _) => throw "a known function read outside lowerE"
  | some (_, .lam _ _) => throw "a function value read outside lowerE"
  | some (t, .cap j) => do
    match (← get).fn.caps.find? (fun c => c.1 == j) with
    | some (_, n, _) => pure (.var n, t)
    | none =>
      let n ← fresh "cp"
      modify fun s => { s with fn := { s.fn with caps := (j, n, t) :: s.fn.caps } }
      pure (.var n, t)

/-- The environment of a lifted function: every entry is a captured value, except a known function (`Slot.known`),
which is closed and needs no capture. -/
def capEnv (Γ : Env) : Env := ((Γ.zip (List.range Γ.length)).map fun ((t, sl), j) =>
  match sl with
  | .known e => (t, Slot.known e)
  | _ => (t, Slot.cap j))

/-- The instance (name, takes the function's argument, kernel type) of definition `d` at `targs`; a new instance
is queued for lowering. -/
def getInstance (d : DefId) (targs : List KTy) : M (String × Bool × KTy) := do
  let key := d ++ "|" ++ Noema.Ty.fmtList targs
  match (← get).insts.lookup key with
  | some r => pure r
  | none =>
    let dd ← match (← get).prog.def? d with
      | some dd => pure dd
      | none => throw ("missing callee " ++ d)
    let ty := Noema.Ty.subst targs dd.ty
    let isFn := match dd.body with | .fn _ _ _ _ => true | _ => false
    let name ← giveName ("k_" ++ sanLong d ++ "_" ++ h8 key) key
    modify fun s => { s with insts := (key, (name, isFn, ty)) :: s.insts, queue := s.queue ++ [(d, targs, name)] }
    pure (name, isFn, ty)

/-- The number of arguments a definition's body takes at once: its leading `fn`s. -/
def fnArity : KE → Nat
  | .fn _ _ _ b => fnArity b + 1
  | _ => 0

/-- The head of an application and its arguments in order: `f a b c` is `(f, [a, b, c])`. -/
def appSpine : KE → KE × List KE
  | .app g a => let (h, xs) := appSpine g; (h, xs ++ [a])
  | e => (e, [])

/-- The worker of the instance of `d` at `targs` that takes its first `n` arguments together (`lowerWorker`); queued
for lowering the first time it is asked for. -/
def getWorker (d : DefId) (targs : List KTy) (n : Nat) : M String := do
  let ikey := d ++ "|" ++ Noema.Ty.fmtList targs
  let key := "u|" ++ ikey
  match (← get).workers.lookup key with
  | some w => pure w
  | none =>
    -- named after the curried instance, which is lowered only if something uses it as a value
    let w ← giveName ("k_" ++ sanLong d ++ "_" ++ h8 ikey ++ "_u") key
    modify fun s => { s with workers := (key, w) :: s.workers, wqueue := s.wqueue ++ [(d, targs, w, "", n)] }
    pure w

/-! ### Known function arguments

A definition that takes a function (a comparator, a key, a predicate) is called with a definition or a function
written at the call site far more often than with a function computed at run time. Such an argument is *known*: a
reference to a definition whose body is a function, or a `fn` whose free variables are all known (closed once they
are replaced by their values, `closeE`). A call that passes known arguments calls an instance of the callee
specialised to them (`getSpecial`): the known parameters are not passed, the callee's environment holds their closed
terms (`Slot.known`), and applying one is a direct call of the definition (its worker) or the function's body
(`lowerBeta`), where the general call applied a curried closure one argument at a time, allocating a closure per
argument (`std.array.sort`'s comparator twice per comparison, `std.map.get`'s at every probe). Passing it on (the
recursion of `sort`, `get` calling `search` calling `bsearch`) specialises the next callee the same way. Evaluating a
known argument cannot fail or loop (it is a function value), so not evaluating it at the call is the same run. A
definition has at most `maxSpecials` instances so; a specialised instance calls itself specialised only with its own
arguments (a recursion that builds a new function at each level calls the general instance). -/

def maxSpecials : Nat := 64

/-- `e`, under binders of its own whose types are `inner` (newest first), with every variable bound outside it (in
`Γ`) replaced by the closed term of its known slot; `none` when such a variable is not known. The binders of a `case`
arm are the fields of its constructor, read from the scrutinee's type (`Noema.Check.infer`). -/
def closeE (P : Noema.Program) (Γ : Env) : Nat → List KTy → List String → KE → Option KE
  | 0, _, _, _ => none
  | f + 1, inner, E, e =>
    let tys := inner ++ Γ.map (·.1)
    match e with
    | .var i =>
      if i < inner.length then some (.var i) else
      match Γ[i - inner.length]? with
      | some (_, .known t) => some t
      | _ => none
    | .lit _ => some e
    | .ref _ _ => some e
    | .fail _ _ => some e
    | .fn dom L cod b => (closeE P Γ f (dom :: .arrow dom L cod :: inner) L b).map (.fn dom L cod ·)
    | .app g a => do pure (.app (← closeE P Γ f inner E g) (← closeE P Γ f inner E a))
    | .letE v b => do
      let v' ← closeE P Γ f inner E v
      let tv ← (Noema.Check.infer P tys E v).toOption
      pure (.letE v' (← closeE P Γ f (tv :: inner) E b))
    | .con t ts k args => do pure (.con t ts k (← args.mapM (closeE P Γ f inner E)))
    | .prim p args => do pure (.prim p (← args.mapM (closeE P Γ f inner E)))
    | .ite c t e' => do
      pure (.ite (← closeE P Γ f inner E c) (← closeE P Γ f inner E t) (← closeE P Γ f inner E e'))
    | .perform op a => do pure (.perform op (← closeE P Γ f inner E a))
    | .case sc alts => do
      let sc' ← closeE P Γ f inner E sc
      let st ← (Noema.Check.infer P tys E sc).toOption
      let (n, targs) ← match st with
        | .adt n targs => some (n, targs)
        | _ => none
      let td ← P.type? n
      let ctors := td.ctors.map (·.inst targs)
      if ctors.length != alts.length then none else
      let alts' ← (alts.zip ctors).mapM fun (a, fs) => closeE P Γ f (fs.reverse ++ inner) E a
      pure (.case sc' alts')

/-- The closed term of an argument `x` (in `Γ`) that is a known function value, else `none`. -/
def knownArg? (Γ : Env) (x : KE) : M (Option KE) := do
  match x with
  | .ref d _ =>
    match (← get).prog.def? d with
    | some dd => pure (if fnArity dd.body ≥ 1 then some x else none)
    | none => pure none
  | .var i =>
    match Γ[i]? with
    | some (_, .known t) => pure (some t)
    | _ => pure none
  | .fn _ _ _ _ => pure (closeE (← get).prog Γ 4096 [] [] x)
  | _ => pure none

/-- The instance of the worker of `d` at `targs` (taking `n` arguments) specialised to the known arguments `known`
(position, closed term), queued the first time it is asked for; `none` when `d` has too many such instances, or a
specialised instance of `d` would call `d` with other known arguments. -/
def getSpecial (d : DefId) (targs : List KTy) (n : Nat) (known : List (Nat × KE)) : M (Option String) := do
  let ikey := d ++ "|" ++ Noema.Ty.fmtList targs
  let key := "s|" ++ ikey ++ "|" ++ ";".intercalate (known.map fun (i, t) => toString i ++ "=" ++ t.fmt)
  let s ← get
  match s.specials.lookup key with
  | some w => pure (some w)
  | none =>
    if let some (d', _) := s.curSpec then
      if d' == d then return none
    let c := s.specCount.getD d 0
    if c ≥ maxSpecials then return none
    let w ← giveName ("k_" ++ sanLong d ++ "_" ++ h8 key ++ "_s") key
    modify fun s => { s with specials := (key, w) :: s.specials, specCount := s.specCount.insert d (c + 1),
                             squeue := s.squeue ++ [(d, targs, w, n, known)] }
    pure (some w)

def showName (t : KTy) : M String := do
  let key := t.fmt
  match (← get).shows.lookup key with
  | some n => pure n
  | none =>
    let n ← giveName ("show_" ++ h8 ("show|" ++ key)) ("show|" ++ key)
    modify fun s => { s with shows := (key, n) :: s.shows, showQueue := s.showQueue ++ [(t, n)] }
    pure n

/-! ## 8. Primitives -/


/-- Minimum of an integer width as an `int` literal. -/
def wMin (w : Noema.IntWidth) : Int := Noema.IntWidth.minInt w
def wMax (w : Noema.IntWidth) : Int := Noema.IntWidth.maxInt w

/-- The bit pattern of the minimum of a width at its own type (`MIN`), for the checks of signed division. -/
def minPat (w : Noema.IntWidth) : Nat := if w.signed then pow2 (w.bits - 1) else 0

/-- Check the entire byte span in unbounded integers before narrowing the offset.
An empty span at the end of the buffer is valid. -/
def bytesOffset (buf off count : Ex) : M Ex := do
  failIf (anyE [bLt off (kI 0), bLt count (kI 0),
                bLt (bofU (.arrLen buf)) (.bigOp .add [off, count])]) Noema.bytesOob
  atom .u64 (toU64 off)

/-- Guard the element count before narrowing the unbounded length. The target also checks
the byte size using its element layout, counting at least one byte per element. -/
def makeArray (t : Ty) (n fill : Ex) (negative : String) : M Ex := do
  failIf (bLt n (kI 0)) negative
  failIf (bLt (kI (2 ^ 30)) n) "alloc.size"
  pure (.arrMake t (toU64 n) fill)

def allOnes (w : Noema.IntWidth) : Nat := pow2 w.bits - 1

/-- `a op b` at width `w` overflows (the checked operators): the result `r` is the wrapped one. -/
def ovfCond (w : Noema.IntWidth) (op : Noema.IntOp) (a b r : Ex) : Ex :=
  let t := wty w
  let z := Ex.int t 0
  match op with
  | .addChecked =>
    if w.signed then .cmp .lt t (.bin .band t (.bin .bxor t a r) (.bin .bxor t b r)) z
    else .cmp .lt t r a
  | .subChecked =>
    if w.signed then .cmp .lt t (.bin .band t (.bin .bxor t a b) (.bin .bxor t a r)) z
    else .cmp .gt t b a
  | _ => k8 0

/-- The reference's NaN policy for a float result `r` of `a op b` (Noema/Core/Num.lean): the first NaN operand,
quieted; else the default NaN (negative, quiet, no payload) for an invalid operation; else the result. -/
def nanFix (w : Noema.FloatWidth) (a b r : Ex) : Ex :=
  let t := fty w
  let bits := if w == .f32 then 32 else 64
  let u := Ty.uint bits
  let quiet : Nat := if w == .f32 then 0x400000 else 0x8000000000000
  let dn : Nat := if w == .f32 then 0xFFC00000 else 0xFFF8000000000000
  let q (x : Ex) : Ex := .bitcast t u (.bin .bor u (.bitcast u t x) (.int u quiet))
  .select (.cmp .uno t a a) (q a)
    (.select (.cmp .uno t b b) (q b) (.select (.cmp .uno t r r) (.floatBits bits dn) r))

/-- Lower a primitive applied to atoms `xs` (types `ts`); the value, and its kernel type. -/
def lowerPrim (p : Noema.Prim) (xs : List Ex) : M (Ex × KTy) := do
  let a := xs.getD 0 (k8 0)
  let b := xs.getD 1 (k8 0)
  let c := xs.getD 2 (k8 0)
  match p with
  -- unbounded integers (`Ty.big`)
  | .intAdd => pure (.bigOp .add [a, b], .int)
  | .intSub => pure (.bigOp .sub [a, b], .int)
  | .intMul => pure (.bigOp .mul [a, b], .int)
  | .intNeg => pure (.bigOp .neg [a], .int)
  | .intDiv => do
    failIf (.bigOp .eq [b, kI 0]) "division by zero"
    pure (.bigOp .ediv [a, b], .int)
  | .intMod => do
    failIf (.bigOp .eq [b, kI 0]) "division by zero"
    pure (.bigOp .emod [a, b], .int)
  | .intLt => pure (.bigOp .lt [a, b], .bool)
  | .intLe => pure (.bigOp .le [a, b], .bool)
  | .intEq => pure (.bigOp .eq [a, b], .bool)
  | .boolNot => pure (.bin .bxor U8 a (k8 1), .bool)
  | .boolAnd => pure (band8 a b, .bool)
  | .boolOr => pure (bor8 a b, .bool)
  | .boolEq => pure (.cmp .eq U8 a b, .bool)
  -- text
  | .strAppend => pure (catE a b, .str)
  | .strEq => pure (.strOp .eq [a, b], .bool)
  | .strLt => pure (.strOp .lt [a, b], .bool)
  | .strLen => pure (bofU (.strOp .len [a]), .int)
  | .strByteLen => pure (bofU (.strOp .byteLen [a]), .int)
  | .strOfInt => pure (.bigOp .dec [a], .str)
  | .strByteAt => do
    let n ← newLocal "t" .big
    emit (.set n (bofU (.strOp .byteLen [a])))
    failIf (bor8 (bLt b (kI 0)) (bLe (vx n) b)) "str.byteAt: index out of range"
    pure (.strOp .byteAt [a, toU64 b], .u8)
  | .strSlice => do
    let n ← newLocal "t" .big
    emit (.set n (bofU (.strOp .byteLen [a])))
    failIf (anyE [bLt b (kI 0), bLt c (kI 0), bLt (vx n) b,
                  bLt (bSub (vx n) b) c]) "str.slice: range out of bounds"
    let e ← newLocal "t" U64
    emit (.set e (.bin .add U64 (toU64 b) (toU64 c)))
    failIf (bor8 (.cmp .eq U8 (.strOp .boundary [a, toU64 b]) (k8 0))
                 (.cmp .eq U8 (.strOp .boundary [a, vx e]) (k8 0))) "str.slice: not on character boundaries"
    pure (.strOp .slice [a, toU64 b, toU64 c], .str)
  -- u64
  | .u64Add => pure (.bin .add U64 a b, .u64)
  | .u64Sub => pure (.bin .sub U64 a b, .u64)
  | .u64Mul => pure (.bin .mul U64 a b, .u64)
  | .u64AddChecked => do
    let r ← newLocal "t" U64
    emit (.set r (.bin .add U64 a b))
    failIf (.cmp .lt U64 (vx r) a) "u64 overflow"
    pure (vx r, .u64)
  | .u64SubChecked => do
    failIf (.cmp .gt U64 b a) "u64 underflow"
    pure (.bin .sub U64 a b, .u64)
  | .u64MulChecked => do
    let r ← newLocal "t" U64
    emit (.set r (.bin .mul U64 a b))
    emit (.ite (.cmp .ne U64 a (k64 0)) [.ite (.cmp .ne U64 (.bin .div U64 (vx r) a) b) [.fail (lit "u64 overflow")] []] [])
    pure (vx r, .u64)
  | .u64Lt => pure (.cmp .lt U64 a b, .bool)
  | .u64Eq => pure (.cmp .eq U64 a b, .bool)
  | .u64OfInt => do
    failIf (bor8 (bLt a (kI 0)) (bLt (kI (allOnes .u64)) a)) "u64 out of range"
    pure (toU64 a, .u64)
  | .u64ToInt => pure (bofU a, .int)
  -- fixed-width integers
  | .iBin op w => do
    let t := wty w
    let kt := w.ty
    match op with
    | .add => pure (.bin .add t a b, kt)
    | .sub => pure (.bin .sub t a b, kt)
    | .mul => pure (.bin .mul t a b, kt)
    | .and => pure (.bin .band t a b, kt)
    | .or => pure (.bin .bor t a b, kt)
    | .xor => pure (.bin .bxor t a b, kt)
    | .addChecked | .subChecked => do
      let r ← newLocal "t" t
      emit (.set r (.bin (if op == .addChecked then .add else .sub) t a b))
      failIf (ovfCond w op a b (vx r)) (w.name ++ " overflow")
      pure (vx r, kt)
    | .mulChecked => do
      let r ← newLocal "t" t
      emit (.set r (.bin .mul t a b))
      let z := Ex.int t 0
      if w.signed then
        let m1 := Ex.int t (allOnes w)
        let mn := Ex.int t (minPat w)
        emit (.ite (band8 (.cmp .eq t a m1) (.cmp .eq t b mn)) [.fail (lit (w.name ++ " overflow"))]
          [.ite (.cmp .ne t a z)
            [.ite (.cmp .ne t (.bin .div t (vx r) a) b) [.fail (lit (w.name ++ " overflow"))] []] []])
      else
        emit (.ite (.cmp .ne t a z)
          [.ite (.cmp .ne t (.bin .div t (vx r) a) b) [.fail (lit (w.name ++ " overflow"))] []] [])
      pure (vx r, kt)
    | .div | .rem => do
      let z := Ex.int t 0
      failIf (.cmp .eq t b z) "division by zero"
      if w.signed then
        failIf (band8 (.cmp .eq t a (.int t (minPat w))) (.cmp .eq t b (.int t (allOnes w)))) "signed division overflow"
      pure (.bin (if op == .div then .div else .rem) t a b, kt)
    | .shl | .shr => do
      let bad :=
        if w.signed then bor8 (.cmp .lt t b (.int t 0)) (.cmp .ge t b (.int t w.bits))
        else .cmp .ge t b (.int t w.bits)
      failIf bad "shift amount out of range"
      pure (.bin (if op == .shl then .shl else .shr) t a b, kt)
  | .iUn op w =>
    let t := wty w
    match op with
    | .not => pure (.bnot t a, w.ty)
    | .neg => pure (.bin .sub t (.int t 0) a, w.ty)
  | .iCmp op w => pure (.cmp (cmpOf op) (wty w) a b, .bool)
  | .iConv s d => pure (.conv (wty d) (wty s) a, d.ty)
  | .iOfInt w => do
    let t := wty w
    -- every width is checked against its own bounds, 128-bit ones included: `__nm_btos` keeps the low
    -- 128 bits, so an unchecked out-of-range value would wrap where the evaluator refuses (WG-6744)
    failIf (bor8 (bLt a (kI (wMin w))) (bLt (kI (wMax w)) a)) (w.name ++ " out of range")
    pure (.conv t I128 (.bigOp .toS [a]), w.ty)
  | .iToInt w => do
    pure (if w.signed then .bigOp .ofS [.conv I128 (wty w) a] else .bigOp .ofU [.conv U128 (wty w) a], .int)
  -- characters (Unicode scalar values, held as u32)
  | .charOfU32 => do
    let u32 := Ty.uint 32
    failIf (band8 (.cmp .ge u32 a (.int u32 0xD800)) (bor8 (.cmp .le u32 a (.int u32 0xDFFF)) (.cmp .gt u32 a (.int u32 0x10FFFF))))
      "char: not a Unicode scalar value"
    pure (a, .char)
  | .charToU32 => pure (a, .u32)
  | .charCmp op => pure (.cmp (cmpOf op) (.uint 32) a b, .bool)
  -- floats
  | .fBin op w => do
    let t := fty w
    match op with
    | .add => pure (nanFix w a b (.bin .add t a b), w.ty)
    | .sub => pure (nanFix w a b (.bin .sub t a b), w.ty)
    | .mul => pure (nanFix w a b (.bin .mul t a b), w.ty)
    | .div => pure (nanFix w a b (.bin .div t a b), w.ty)
    | .min => pure (.select (.cmp .lt t a b) a b, w.ty)
    | .max => pure (.select (.cmp .gt t a b) a b, w.ty)
  | .fUn op w => do
    let t := fty w
    let bits := if w == .f32 then 32 else 64
    let u := Ty.uint bits
    let sign : Ex := .int u (pow2 (bits - 1))
    match op with
    | .neg => pure (.bitcast t u (.bin .bxor u (.bitcast u t a) sign), w.ty)
    | .abs => pure (.bitcast t u (.bin .band u (.bitcast u t a) (.int u (pow2 (bits - 1) - 1))), w.ty)
    | .sqrt => pure (nanFix w a a (.sqrt t a), w.ty)
  | .fCmp op w => pure (.cmp (cmpOf op) (fty w) a b, .bool)
  | .fUno w => pure (.cmp .uno (fty w) a b, .bool)
  | .fExt => do
    let u32 := Ty.uint 32
    let x : Ex := .conv U64 u32 (.bitcast u32 (.float 32) a)
    let sign : Ex := .bin .shl U64 (.bin .band U64 x (.int U64 0x80000000)) (.int U64 32)
    let frac : Ex := .bin .shl U64 (.bin .band U64 x (.int U64 0x7FFFFF)) (.int U64 29)
    let nan : Ex := .bin .bor U64 (.bin .bor U64 sign frac) (.int U64 0x7FF8000000000000)
    pure (.select (.cmp .uno (.float 32) a a) (.bitcast (.float 64) U64 nan) (.conv (.float 64) (.float 32) a), .f64)
  | .fTrunc => do
    let u32 := Ty.uint 32
    let x : Ex := .bitcast U64 (.float 64) a
    let sign : Ex := .bin .band u32 (.conv u32 U64 (.bin .shr U64 x (.int U64 32))) (.int u32 0x80000000)
    let frac : Ex := .conv u32 U64 (.bin .shr U64 (.bin .band U64 x (.int U64 0xFFFFFFFFFFFFF)) (.int U64 29))
    let nan : Ex := .bin .bor u32 (.bin .bor u32 sign frac) (.int u32 0x7FC00000)
    pure (.select (.cmp .uno (.float 64) a a) (.bitcast (.float 32) u32 nan) (.conv (.float 32) (.float 64) a), .f32)
  | .fOfInt w => pure (.bigOp (if w == .f32 then .toF32 else .toF64) [a], w.ty)
  | .fToInt w => do
    let t := fty w
    let bits := if w == .f32 then 32 else 64
    let infB : Nat := if w == .f32 then 0x7F800000 else 0x7FF0000000000000
    failIf (.cmp .uno t a a) "float to int: NaN"
    failIf (bor8 (.cmp .eq t a (.floatBits bits infB)) (.cmp .eq t a (.floatBits bits (infB + pow2 (bits - 1)))))
      "float to int: infinity"
    pure (.bigOp .ofFloat [if w == .f32 then .conv (.float 64) (.float 32) a else a], .int)
  | .fToIntSat w d => pure (.sat (wty d) (fty w) a, d.ty)
  | .fToBits w => pure (.bitcast (wty (if w == .f32 then .u32 else .u64)) (fty w) a, if w == .f32 then .u32 else .u64)
  | .fOfBits w => pure (.bitcast (fty w) (wty (if w == .f32 then .u32 else .u64)) a, w.ty)
  | .fFma _ => throw "fused multiply-add"
  -- arrays
  | .arrEmpty t => do pure (.mkArr (← ctyM t) [], .array t)
  | .arrLen _ => pure (bofU (.arrLen a), .int)
  | .arrPush t => pure (.arrPush (← ctyM t) a b, .array t)
  | .arrGet t => do
    let n ← newLocal "t" .big
    emit (.set n (bofU (.arrLen a)))
    failIf (bor8 (bLt b (kI 0)) (bLe (vx n) b)) "array: out of bounds"
    pure (.arrGet (← ctyM t) a (toU64 b), t)
  | .arrSet t => do
    let n ← newLocal "t" .big
    emit (.set n (bofU (.arrLen a)))
    failIf (bor8 (bLt b (kI 0)) (bLe (vx n) b)) "array: out of bounds"
    pure (.arrSet (← ctyM t) a (toU64 b) c, .array t)
  | .arrMake t => do
    let a ← makeArray (← ctyM t) a b "array: negative length"
    pure (a, .array t)
  | .arrSlice t => do
    let ct ← ctyM t
    let n ← newLocal "t" .big
    emit (.set n (bofU (.arrLen a)))
    failIf (anyE [bLt b (kI 0), bLt c (kI 0), bLt (vx n) b,
                  bLt (bSub (vx n) b) c]) "array: out of bounds"
    pure (.arrSlice ct a (toU64 b) (toU64 c), .array t)
  | .arrFold t s => do
    -- a : array t, b : init, c : s -> t -> s
    let ct ← ctyM t
    let cs ← ctyM s
    let cf1 ← ctyM (.arrow s [] (.arrow t [] s))
    let cf2 ← ctyM (.arrow t [] s)
    let acc ← newLocal "t" cs
    let g ← newLocal "t" cf2
    let i ← newLocal "t" U64
    let n ← newLocal "t" U64
    emit (.set acc b)
    emit (.set i (k64 0))
    emit (.set n (.arrLen a))
    let l ← fresh "L"
    emit (.loop l [.ite (.cmp .ge U64 (vx i) (vx n)) [.brk l] [],
                   .set g (.callClo cf1 c [vx acc]),
                   .set acc (.callClo cf2 (vx g) [.arrGet ct a (vx i)]),
                   .set i (.bin .add U64 (vx i) (k64 1))])
    pure (vx acc, s)
  | .arrMap t s => do
    let ct ← ctyM t
    let cs ← ctyM s
    let cf ← ctyM (.arrow t [] s)
    let r ← newLocal "t" (.array cs)
    let i ← newLocal "t" U64
    let n ← newLocal "t" U64
    emit (.set r (.mkArr cs []))
    emit (.set i (k64 0))
    emit (.set n (.arrLen a))
    let l ← fresh "L"
    emit (.loop l [.ite (.cmp .ge U64 (vx i) (vx n)) [.brk l] [],
                   .set r (.arrPush cs (vx r) (.callClo cf b [.arrGet ct a (vx i)])),
                   .set i (.bin .add U64 (vx i) (k64 1))])
    pure (vx r, .array s)
  -- Byte buffers use array value semantics. Only the text boundary interprets UTF-8.
  | .strOfBytes => do
    failIf (.cmp .eq U8 (.strOp .validUtf8 [a]) (k8 0)) "str.ofBytes: not valid UTF-8"
    pure (.strOp .ofBytes [a], .str)
  | .bytesMake => do
    pure (← makeArray U8 a b "bytes: negative length", .bytes)
  | .bytesLen => pure (bofU (.arrLen a), .int)
  | .bytesGet k => do
    let off ← bytesOffset a b (kI k.size)
    let u := Ty.uint (8 * k.size)
    let mut bits := Ex.int u 0
    for j in List.range k.size do
      let byte := Ex.arrGet U8 a (.bin .add U64 off (k64 j))
      bits := .bin .bor u bits (.bin .shl u (.conv u U8 byte) (.int u (8 * j)))
    pure (.bitcast (← ctyM k.ty) u bits, k.ty)
  | .bytesSet k => do
    let off ← bytesOffset a b (kI k.size)
    let u := Ty.uint (8 * k.size)
    let bits ← newLocal "t" u
    emit (.set bits (.bitcast u (← ctyM k.ty) c))
    let r ← newLocal "t" (.array U8)
    emit (.set r a)
    for j in List.range k.size do
      let byte := Ex.conv U8 u (.bin .shr u (vx bits) (.int u (8 * j)))
      emit (.set r (.arrSet U8 (vx r) (.bin .add U64 off (k64 j)) byte))
    pure (vx r, .bytes)
  | .bytesSlice => do
    let off ← bytesOffset a b c
    pure (.arrSlice U8 a off (toU64 c), .bytes)
  | .bytesConcat => pure (.arrConcat U8 a b, .bytes)
  | .arrFoldK _ _ | .arrMapK _ _ | .callForeign _ _ _ => throw ("primitive without lowering: " ++ primId p)

/-! ### Self tail calls (WG-6867)

A definition that calls itself in tail position (`f(X, I) := ( I >= N -> X ; f(g(X), I + 1) )`) ran one Rust frame per
step, so a recursion over the elements of an array overflowed the stack for a long array.  After a definition's body
is lowered, `tailLoop` finds the calls of the function itself whose result is the function's result: the last
statement of a path that ends in `ret r`, through `ite`, `sw` and `cases` arms, and through the copies
`set r (var r2)` that carry a branch's result out.  Such a call becomes the assignment of its arguments to the
parameters (through fresh locals, so an argument that reads another parameter reads the old value) and `cont` of a
loop around the body.  Every other path still ends in `ret`, so the run is the same and the depth is one frame.  A local
function that calls itself only in tail position (a loop translated from Rust) gets the same loop: the lowering first
lifts it to a definition (`Codegen.Totality.liftLoops`, in `lower` and `lowerExportsTyped`). -/

/-- A function a tail call may jump to: its name, its parameters, the temporaries of the parallel move, and the
statements that select its arm (the member tag of a merged loop; none for a function's own loop). -/
abbrev Jump := String × List String × List String × List St

/-- The jump for a call of `g` with `args`: the arguments into the temporaries (so an argument that reads a parameter
reads the old value), the temporaries into the parameters, the arm, and `cont` of the loop `l`. -/
def jumpFor (ts : List Jump) (l : String) (g : String) (args : List Ex) : Option (List St) :=
  match ts.find? (fun (n, ps, _, _) => n == g && ps.length == args.length) with
  | some (_, ps, tmps, sel) =>
    some ((tmps.zip args).map (fun (t, a) => St.set t a) ++ (ps.zip tmps).map (fun (p, t) => St.set p (.var t)) ++ sel
      ++ [.cont l])
  | none => none

/-- The tail calls of the functions `ts` in `xs`: a call whose result is the function's result, the last statement of
a path that ends in `ret`, through `ite`, `sw` and `cases` arms and through the copies `set r (var r2)` that carry a
branch's result out (WG-6867; several functions, WG-6874).  Each becomes its jump (`jumpFor`).  `tailEndF` takes a fuel of
the statement count of `xs`: every recursive call is on a prefix of the list or on a body nested in its last
statement, which has at least one statement fewer, so the fuel never runs out before the list does. -/
def tailEndF (ts : List Jump) (l : String) : Nat → List String → List St → List St × Bool
  | 0, _, xs => (xs, false)
  | fuel + 1, rs, xs =>
  match xs.reverse with
  | [] => (xs, false)
  | last :: before =>
    let ys := before.reverse
    match last with
    | .ret (.call g args) =>
      match jumpFor ts l g args with
      | some js => (ys ++ js, true)
      | none => (xs, false)
    | .ret (.var r) =>
      let (ys', ch) := tailEndF ts l fuel [r] ys
      (ys' ++ [last], ch)
    | .set r (.call g args) =>
      if rs.contains r then
        match jumpFor ts l g args with
        | some js => (ys ++ js, true)
        | none => (xs, false)
      else (xs, false)
    | .set r (.var r2) =>
      if rs.contains r then
        let (ys', ch) := tailEndF ts l fuel [r2] ys
        (ys' ++ [last], ch)
      else (xs, false)
    | .ite c t e =>
      let (t', a) := tailEndF ts l fuel rs t
      let (e', b) := tailEndF ts l fuel rs e
      (ys ++ [.ite c t' e'], a || b)
    | .sw ty e arms d =>
      let arms' := arms.map fun (k, b) => (k, tailEndF ts l fuel rs b)
      let (d', b) := tailEndF ts l fuel rs d
      (ys ++ [.sw ty e (arms'.map fun (k, (b', _)) => (k, b')) d'], b || arms'.any (fun (_, (_, c)) => c))
    | .cases n e arms d =>
      let arms' := arms.map fun (k, bs, b) => (k, bs, tailEndF ts l fuel rs b)
      let (d', b) := tailEndF ts l fuel rs d
      (ys ++ [.cases n e (arms'.map fun (k, bs, (b', _)) => (k, bs, b')) d'], b || arms'.any (fun (_, _, (_, c)) => c))
    | _ => (xs, false)

/-- `tailEndF` with the fuel it needs: the statement count of `xs`. -/
def tailEnd (ts : List Jump) (l : String) (rs : List String) (xs : List St) : List St × Bool :=
  tailEndF ts l (stsNodes xs) rs xs

/-- The body `stmts` of the function `self` with parameters `params` (name, type), its self tail calls made a loop;
the extra locals it needs. -/
def tailLoop (self : String) (params : List Var) (stmts : List St) : List St × List Var :=
  let names := params.map fun (Var.mk x _) => x
  let tmps := names.map ("tcp_" ++ ·)
  let (body, changed) := tailEnd [(self, names, tmps, [])] "tail" [] stmts
  if changed then ([.loop "tail" body], params.map fun (Var.mk x t) => Var.mk ("tcp_" ++ x) t)
  else (stmts, [])

/-- A definition that `Codegen.Totality` admitted as a tail-only recursion (`loops`, `mloops`) must have no call of
the functions `names` left in `body` once its tail calls are jumps: one left would grow the stack with no guard, so it
stops the lowering, named. -/
def checkLooped (fname : String) (names : List String) (body : List St) : M Unit := do
  let s ← get
  let d := s.def_
  if s.loops.contains d || s.mloops.any (·.contains d) then
    let refs := Codegen.Partition.stsRefs body
    match names.find? refs.contains with
    | some g => throw s!"the tail-only recursion of {d} is not a loop in {fname}: {g} is called or used other than in tail position"
    | none => pure ()

/-- The link name of a function `fname` of the definition being lowered: `DEF#NAME`, with `#b#COMPONENT#N` for the
entry of a member of a bounded recursion (it checks the depth) and `#s` for a definition deep in the call graph (it
checks the stack) (WG-6874). -/
def linkName (fname : String) (bnd : Option (Nat × Nat)) : M String := do
  let s ← get
  pure <| match s.def_, bnd with
    | "", _ => fname
    | d, some (k, n) => d ++ "#" ++ fname ++ "#b#" ++ toString k ++ "#" ++ toString n
    | d, none => if s.deep.contains d then d ++ "#" ++ fname ++ "#s" else d ++ "#" ++ fname

/-! ## 9. Constants (WG-7259)

A closed subterm of a definition built from data only (literals, constructors, primitives, `if`, `let`, a failure and
references to definitions that are themselves constants) has the same value at every evaluation, like a definition of
no argument (WG-6865, `docs/design/emitted-constants-and-small-ints.md`).  It is lowered once as a function of no
argument (`lowerConst`), which the Rust printer evaluates at first use and keeps, and each evaluation of the subterm is a
call of it, so a table written as a literal or a chain of pushes of literals is built once, not at every call.

Not hoisted: a term with a free variable, an application (a call may do unbounded work, whose result would then be
kept for the life of the thread), a function, a `case`, an effect, and the primitives that build a value of a size the
program computes (`arrMake`, `bytesMake`) or run a function (`arrFold`, `arrMap`); and a term that allocates nothing
(a number, a record of numbers), for which the call would cost more than the evaluation.  So what is kept is bounded by
the size of the program's text.  The key is the function being lowered and the term, so a constant is placed with the
function that uses it (no edge between crates is added) and a failure in it names that function's definition. -/

/-- Whether a closed `e` (under `d` binders of its own) is data only (see above); `false` for a free variable. -/
def constBody (P : Noema.Program) : Nat → Nat → KE → Bool
  | 0, _, _ => false
  | f + 1, d, e =>
    match e with
    | .var i => i < d
    | .lit _ => true
    | .fail _ _ => true
    | .ref r _ => match P.def? r with
      | some dd => (match dd.body with | .fn _ _ _ _ => false | _ => true)
      | none => false
    | .con _ _ _ args => args.all (constBody P f d)
    | .prim p args =>
      (match p with
       | .arrMake _ => false | .bytesMake => false | .arrFold _ _ => false | .arrMap _ _ => false
       | .arrFoldK _ _ => false | .arrMapK _ _ => false | .callForeign _ _ _ => false
       | _ => true) && args.all (constBody P f d)
    | .ite c t e' => constBody P f d c && constBody P f d t && constBody P f d e'
    | .letE v b => constBody P f d v && constBody P f (d + 1) b
    | .fn _ _ _ _ => false
    | .app _ _ => false
    | .case _ _ => false
    | .perform _ _ => false

/-- Whether evaluating a data-only term allocates: a text, a byte buffer, an integer beyond 64 bits, a sum (a node
behind an `Arc`), an array, or anything containing one. -/
def constAllocs (P : Noema.Program) : Nat → KE → Bool
  | 0, _ => false
  | f + 1, e =>
    match e with
    | .lit (.str _) => true
    | .lit (.bytes _) => true
    | .lit (.int v) => v < -9223372036854775808 || v > 9223372036854775807
    | .lit _ => false
    | .con t _ _ args =>
      -- a constructor without fields allocates nothing: the printer shares one value of it per thread
      (!args.isEmpty && (match P.type? t with
       | some td => isSumTy td
       | none => true)) || args.any (constAllocs P f)
    | .prim p args =>
      let pid := primId p
      "prim.arr".isPrefixOf pid || "prim.str".isPrefixOf pid || "prim.bytes".isPrefixOf pid || args.any (constAllocs P f)
    | .ite c t e' => constAllocs P f c || constAllocs P f t || constAllocs P f e'
    | .letE v b => constAllocs P f v || constAllocs P f b
    | _ => false

/-- Whether `e` is hoisted as a constant: a literal, constructor or primitive (the forms a table is written with) that
is closed, data only and allocates.  A text literal alone is not: the printer shares it itself (a Rust string literal
where it is only read, else the thread's one copy), as it does a constructor without fields. -/
def hoistable (P : Noema.Program) (e : KE) : Bool :=
  (match e with | .lit (.str _) => false | .lit _ => true | .con _ _ _ _ => true | .prim _ _ => true | _ => false)
    && constBody P 100000 0 e && constAllocs P 100000 e

/-! ## 10. Expressions -/


mutual
/-- Lower `e` in `Γ`: statements are emitted for everything that must happen first; the result is an expression
to be used once, and the kernel type of the value. -/
def lowerE : Nat → Env → KE → M (Ex × KTy)
  | 0, _, _ => throw "lowering depth exhausted"
  | f + 1, Γ, e => do
    if !(← get).inConst && hoistable (← get).prog e then return ← lowerConst f e
    match e with
    | .var i =>
      match Γ[i]? with
      | some (_, .known t) => lowerE f [] t
      | some (_, .lam k t) => lowerE f ((← get).lamEnvs.getD k []) t
      | _ => lookupVar Γ i
    | .lit l => litEx l
    | .fn dom eff cod body => do
      let (fname, caps, cloTy) ← liftFn f Γ dom eff cod body none
      pure (.mkClo cloTy fname caps, .arrow dom eff cod)
    | .app g a => do
      -- a definition applied to at least as many arguments as its body takes at once is a call of its n-ary worker
      -- (WG-6867): no closure is built per argument, and no closure keeps a second reference to an argument.  The
      -- curried form evaluates `d a1` before `a2`, but that application only builds a closure, which cannot fail, so
      -- evaluating every argument first is the same run.
      let (hd0, args) := appSpine (.app g a)
      -- a head that is a known function (`Slot.known`) is its closed term: a definition is called directly, a `fn` is
      -- applied as its body
      let (hd, Γf) := match hd0 with
        | .var i => match Γ[i]? with
          | some (_, .known t) => (t, some ([] : Env))
          | _ => (hd0, none)
        | .fn _ _ _ _ => (hd0, some Γ)
        | _ => (hd0, none)
      if let (.fn _ _ _ _, some Γfn) := (hd, Γf) then
        return ← lowerBeta f Γ Γfn hd args
      let g := match hd0, hd with
        | .var _, .ref _ _ => (args.dropLast).foldl Noema.Expr.app hd
        | _, _ => g
      -- `std.ui.lazy(f(P...), A)` (WG-6874, docs/design/app-runtime.md section 5): a call of `f`'s worker through the
      -- run-time cache, keyed by the arguments `P...` and `A`; any other form is the plain call it means
      let lazyR ← match hd, args with
        | .ref "std.ui.lazy" [_, rt], [fE, aE] => lowerLazy f Γ rt fE aE
        | _, _ => pure none
      if let some r := lazyR then return r
      let spine ← match hd with
        | .ref d targs => do
          match (← get).prog.def? d with
          | some dd =>
            let n := fnArity dd.body
            pure (if n ≥ 2 && args.length ≥ n then some (d, targs, n) else none)
          | none => pure none
        | _ => pure none
      match spine with
      | some (d, targs, n) => do
        let ty ← match (← get).prog.def? d with
          | some dd => pure (Noema.Ty.subst targs dd.ty)
          | none => throw ("missing callee " ++ d)
        -- known function arguments: a call of the instance specialised to them, which does not take them
        let merged := targs.isEmpty && (← get).mloops.any (·.contains d)
        let mut known : List (Nat × KE) := []
        if !merged then
          for (x, i) in (args.take n).zip (List.range n) do
            if let some t ← knownArg? Γ x then known := known ++ [(i, t)]
        let sp ← if known.isEmpty then pure none else getSpecial d targs n known
        let w ← match sp with
          | some w => pure w
          | none => getWorker d targs n
        let mut xs : List Ex := []
        for (x, i) in (args.take n).zip (List.range n) do
          if sp.isSome && known.any (·.1 == i) then continue
          let (xe, xt) ← lowerE f Γ x
          xs := xs ++ [← atom xt xe]
        let mut cur : Ex := .call w xs
        let mut ct : KTy := (peelParams n ty).2
        for x in args.drop n do
          let ce ← atom ct cur
          let (xe, xt) ← lowerE f Γ x
          let xe ← atom xt xe
          let cod ← match ct with
            | .arrow _ _ cod => pure cod
            | _ => throw "application of a non-function"
          cur := .callClo (← ctyM ct) ce [xe]
          ct := cod
        pure (cur, ct)
      | none => do
        let direct ← match g with
          | .ref d targs => do
            let (name, isFn, ty) ← getInstance d targs
            pure (if isFn then some (name, ty) else none)
          | _ => pure none
        match direct with
        | some (name, .arrow _ _ cod) => do
          let (ae, aty) ← lowerE f Γ a
          let ae ← atom aty ae
          pure (.call name [ae], cod)
        | _ => do
          let (ge, gt) ← lowerE f Γ g
          let ge ← atom gt ge
          let (ae, aty) ← lowerE f Γ a
          let ae ← atom aty ae
          match gt with
          | .arrow _ _ cod => pure (.callClo (← ctyM gt) ge [ae], cod)
          | _ => throw "application of a non-function"
    | .letE v b => do
      let (ve, vt) ← lowerE f Γ v
      let x ← newLocal "x" (← ctyM vt)
      emit (.set x ve)
      lowerE f ((vt, Slot.loc x) :: Γ) b
    | .ref d targs => do
      let (name, isFn, ty) ← getInstance d targs
      if isFn then
        pure (.mkClo (← ctyM ty) name [], ty)
      else pure (.call name [], ty)
    | .con t targs k args => do
      let ty : KTy := .adt t targs
      let cT ← ctyM ty
      let mut xs : List Ex := []
      for a in args do
        let (ae, aty) ← lowerE f Γ a
        xs := xs ++ [← atom aty ae]
      match cT with
      | .agg nm => pure (.mkAgg nm xs, ty)
      | .sum nm => pure (.mkSum nm (ctorName k) xs, ty)
      | _ => throw "constructor of a non-algebraic type"
    | .prim p args => do
      let inl ← match p, args with
        | .arrFold t s, [a, ini, lamE@(.fn _ _ _ (.fn _ _ _ _))] => lowerFold f Γ t s a ini lamE
        | .arrFold t s, [a, ini, fE] => lowerFoldCall f Γ t s a ini fE
        | .strByteAt, [sE, iE] | .arrGet _, [sE, iE] =>
          match machineIndex? iE with
          | some (w, xE) => do
            -- a machine index (`iToInt w x`): the same check and failure as through `int`, in the machine word
            let (se, sty) ← lowerE f Γ sE
            let se ← atom sty se
            let (xe, xty) ← lowerE f Γ xE
            let xe ← atom xty xe
            let ix : Ex := .conv U64 (wty w) xe
            match p with
            | .arrGet t => do
              failIf (.cmp .le U64 (.arrLen se) ix) "array: out of bounds"
              pure (some (.arrGet (← ctyM t) se ix, t))
            | _ => do
              failIf (.cmp .le U64 (.strOp .byteLen [se]) ix) "str.byteAt: index out of range"
              pure (some (.strOp .byteAt [se, ix], .u8))
          | none => pure none
        | .arrSet t, [aE, iE, vE] =>
          match machineIndex? iE with
          | some (w, xE) => do
            -- the same with the value evaluated after the index, then the check
            let (ae, aty) ← lowerE f Γ aE
            let ae ← atom aty ae
            let (xe, xty) ← lowerE f Γ xE
            let xe ← atom xty xe
            let (ve, vty) ← lowerE f Γ vE
            let ve ← atom vty ve
            let ix : Ex := .conv U64 (wty w) xe
            failIf (.cmp .le U64 (.arrLen ae) ix) "array: out of bounds"
            pure (some (.arrSet (← ctyM t) ae ix ve, .array t))
          | none => pure none
        | _, _ => pure none
      match inl with
      | some r => pure r
      | none => do
        let mut xs : List Ex := []
        for a in args do
          let (ae, aty) ← lowerE f Γ a
          xs := xs ++ [← atom aty ae]
        lowerPrim p xs
    | .ite c t e => do
      let (ce, ct) ← lowerE f Γ c
      let ce ← atom ct ce
      let ((te, tt), tb) ← withBlock (lowerE f Γ t)
      let ((ee, _), eb) ← withBlock (lowerE f Γ e)
      let r ← newLocal "r" (← ctyM tt)
      emit (.ite ce (tb ++ [.set r te]) (eb ++ [.set r ee]))
      pure (vx r, tt)
    | .perform op _ => throw ("host effect " ++ op)
    | .fail ty msg => do
      emit (.fail (lit msg))
      let r ← newLocal "r" (← ctyM ty)
      pure (vx r, ty)
    | .case s alts => do
      let (se, sty) ← lowerE f Γ s
      let se ← atom sty se
      match sty with
      | .adt n targs => lowerCase f Γ se n targs alts
      | _ => throw "case on a non-algebraic type"

/-- The constant of the closed data-only term `e` (section 9): a call of the function of no argument that computes it,
lowered the first time the function being lowered uses it.  Its declaration goes where that function's go. -/
def lowerConst : Nat → KE → M (Ex × KTy)
  | 0, _ => throw "lowering depth exhausted"
  | f + 1, e => do
    let s0 ← get
    let key := "const|" ++ s0.cur ++ "|" ++ e.fmt
    if let some (nm, ty) := s0.consts.get? key then return (.call nm [], ty)
    let nm ← giveName (s0.cur ++ "_k" ++ h8 key) key
    modify fun s => { s with next := 0, cur := nm, inConst := true, entryBound := none }
    let ((re, rt), fs) ← withFn (lowerE f [] e)
    let cty ← ctyM rt
    let owner := if s0.def_ == "" then nm else s0.def_
    pushFuncAt s0.place ((.mk nm (owner ++ "#" ++ nm) cty [] fs.locals.reverse [] "entry"
      [Block.mk "entry" (fs.stmts.reverse ++ [.ret re])]))
    modify fun s => { s with next := s0.next, cur := s0.cur, inConst := s0.inConst, place := s0.place,
                             def_ := s0.def_, entryBound := s0.entryBound, consts := s.consts.insert key (nm, rt) }
    pure (.call nm [], rt)

/-- A fold whose function is a literal two-argument function is lowered as a loop with the function body inline: the
accumulator is one local, assigned the body's result at the end of each step, so a body such as `push acc x` updates
the array in place instead of building a closure per step that holds a second reference to it (which made every step
copy the array). A body that names one of the two functions itself is lowered the general way (`none`). -/
def lowerFold : Nat → Env → KTy → KTy → KE → KE → KE → M (Option (Ex × KTy))
  | 0, _, _, _, _, _, _ => throw "lowering depth exhausted"
  | f + 1, Γ, t, s, a, ini, lamE =>
    match lamE with
    | .fn d1 e1 c1 (.fn d2 e2 c2 body) => do
      let saved ← get
      modify fun st => { st with fn := { st.fn with inlSelf := false } }
      let (ae, aty) ← lowerE f Γ a
      let ae ← atom aty ae
      let (ie, ity) ← lowerE f Γ ini
      let ie ← atom ity ie
      let ct ← ctyM t
      let cs ← ctyM s
      let acc ← newLocal "t" cs
      let xv ← newLocal "t" ct
      let i ← newLocal "t" U64
      let n ← newLocal "t" U64
      emit (.set acc ie)
      emit (.set i (k64 0))
      emit (.set n (.arrLen ae))
      let l ← fresh "L"
      let Γ' : Env := (d2, Slot.loc xv) :: (.arrow d2 e2 c2, Slot.loc "inl_slf") :: (d1, Slot.loc acc) ::
        (.arrow d1 e1 c1, Slot.loc "inl_slf") :: Γ
      let ((re, _), blk) ← withBlock (do
        emit (.set xv (.arrGet ct ae (vx i)))
        lowerE f Γ' body)
      if (← get).fn.inlSelf then
        set saved
        pure none
      else
        modify fun st => { st with fn := { st.fn with inlSelf := saved.fn.inlSelf } }
        emit (.loop l ([.ite (.cmp .ge U64 (vx i) (vx n)) [.brk l] []] ++ blk ++
          [.set acc re, .set i (.bin .add U64 (vx i) (k64 1))]))
        pure (some (vx acc, s))
    | _ => pure none

/-- A fold whose function is a definition applied to all but its last two arguments (`array.fold(f(A), Init, Xs)`) is a
loop that calls the definition's worker (`getWorker`) with those arguments, the accumulator and the element (WG-6867):
no closure is built per element, and the accumulator has one owner, so an update of it (`push`, `concat`) is in place
instead of copying it at every element as the general fold does through the closure that holds it. -/
def lowerFoldCall : Nat → Env → KTy → KTy → KE → KE → KE → M (Option (Ex × KTy))
  | 0, _, _, _, _, _, _ => throw "lowering depth exhausted"
  | f + 1, Γ, t, s, a, ini, fE => do
    let (hd, pre) := appSpine fE
    let target ← match hd with
      | .ref d targs => do
        match (← get).prog.def? d with
        | some dd =>
          let n := fnArity dd.body
          pure (if n ≥ 2 && n == pre.length + 2 then some (d, targs, n) else none)
        | none => pure none
      | _ => pure none
    match target with
    | none => pure none
    | some (d, targs, n) => do
      -- the operands in the order the general fold evaluates them: the array, the start, then the function's arguments
      let (ae, aty) ← lowerE f Γ a
      let ae ← atom aty ae
      let (ie, ity) ← lowerE f Γ ini
      let ie ← atom ity ie
      let mut xs : List Ex := []
      for x in pre do
        let (xe, xt) ← lowerE f Γ x
        xs := xs ++ [← atom xt xe]
      let w ← getWorker d targs n
      let ct ← ctyM t
      let cs ← ctyM s
      let acc ← newLocal "t" cs
      let i ← newLocal "t" U64
      let m ← newLocal "t" U64
      emit (.set acc ie)
      emit (.set i (k64 0))
      emit (.set m (.arrLen ae))
      let l ← fresh "L"
      emit (.loop l [.ite (.cmp .ge U64 (vx i) (vx m)) [.brk l] [],
                     .set acc (.call w (xs ++ [vx acc, .arrGet ct ae (vx i)])),
                     .set i (.bin .add U64 (vx i) (k64 1))])
      pure (some (vx acc, s))

/-- `std.ui.lazy(f(P...), A)` where `f` is a definition whose body takes exactly `P...` and `A` at once (WG-6874,
docs/design/app-runtime.md section 5.1): the call `__nm_lazyN(site, P..., A, worker)` of the run-time cache, which
returns the result of an earlier call at the same site whose arguments are *same* (section 5.3), else calls the
worker.  The site is a number of this lowering, so two call sites never share entries.  Any other function (a
lambda, a variable) is `none`, and the caller lowers the plain application. -/
def lowerLazy : Nat → Env → KTy → KE → KE → M (Option (Ex × KTy))
  | 0, _, _, _, _ => throw "lowering depth exhausted"
  | f + 1, Γ, rt, fE, aE => do
    let (hd, pre) := appSpine fE
    let target ← match hd with
      | .ref d targs => do
        match (← get).prog.def? d with
        | some dd =>
          let n := fnArity dd.body
          pure (if n ≥ 1 && n == pre.length + 1 && n ≤ 6 then some (d, targs, n, Noema.Ty.subst targs dd.ty) else none)
        | none => pure none
      | _ => pure none
    match target with
    | none => pure none
    | some (d, targs, n, ty) => do
      let mut xs : List Ex := []
      let mut ts : List Ty := []
      for x in pre ++ [aE] do
        let (xe, xt) ← lowerE f Γ x
        xs := xs ++ [← atom xt xe]
        ts := ts ++ [← ctyM xt]
      let w ← if n == 1 then do let (nm, _, _) ← getInstance d targs; pure nm else getWorker d targs n
      let rTy := (peelParams n ty).2
      let cr ← ctyM rTy
      let site ← fresh "lazy"
      let siteN := Noema.Hash.sha256HexBA ((← get).cur ++ "#" ++ site).toUTF8
      let siteK := (String.ofList (siteN.toList.take 15)).foldl (fun acc c => acc * 16 + (if c.isDigit then c.toNat - 48 else c.toNat - 87)) 0
      let _ := rt
      pure (some (.call ("__nm_lazy" ++ toString n) ([.int U64 siteK] ++ xs ++ [.mkClo (.clo ts cr) w []]), rTy))

/-- `case` on the atom `se` of the algebraic type `n targs`. -/
def lowerCase : Nat → Env → Ex → String → List KTy → List KE → M (Ex × KTy)
  | 0, _, _, _, _, _ => throw "lowering depth exhausted"
  | f + 1, Γ, se, n, targs, alts => do
    let cT ← ctyM (.adt n targs)
    match cT, alts with
    | .agg nm, [alt] => do
      -- a record: a field is read where the arm uses it, not all of them up front (WG-6774).  `se` is an atom that
      -- nothing assigns while the arm is lowered, and a read cannot fail, so the arm sees the same values; a field the
      -- arm does not use is never read
      let fs ← ctorFields n targs 0
      let Γ' : Env := ((fs.zip (List.range fs.length)).map fun (ft, i) => (ft, Slot.fld se (fieldName i))).reverse ++ Γ
      -- a one-constructor type rebuilt with some fields unchanged is a record update
      match alt with
      | .con t cargs 0 args =>
        let nf := fs.length
        let same : List Bool := (List.range nf).map fun k =>
          match args[k]? with
          | some (Noema.Expr.var j) => j == nf - 1 - k
          | _ => false
        -- only at the same type arguments: `Pair(f(A), B)` at `Pair(str, X)` from `Pair(int, X)` is another type,
        -- which Rust's `S { f_0: x, ..base }` cannot build
        if t == n && cargs == targs && args.length == nf && same.any id && !same.all id then
          let mut ups : List (String × Ex) := []
          let mut k := 0
          for a in args do
            if !(same.getD k false) then
              let (ae, aty) ← lowerE f Γ' a
              ups := ups ++ [(fieldName k, ← atom aty ae)]
            k := k + 1
          pure (.recUpd nm se ups, .adt n targs)
        else lowerE f Γ' alt
      | _ => lowerE f Γ' alt
    | .sum nm, _ => do
      let mut arms : List (String × List String × List St) := []
      let mut results : List (Ex × KTy) := []
      let mut armBodies : List (List St) := []
      let mut k := 0
      for alt in alts do
        let fs ← ctorFields n targs k
        let mut names : List String := []
        for ft in fs do
          let x ← newLocal "v" (← ctyM ft)
          names := names ++ [x]
        let Γ' : Env := ((fs.zip names).map fun (ft, x) => (ft, Slot.loc x)).reverse ++ Γ
        let ((re, rt), body) ← withBlock (lowerE f Γ' alt)
        results := results ++ [(re, rt)]
        armBodies := armBodies ++ [body]
        arms := arms ++ [(ctorName k, names, [])]
        k := k + 1
      match results.head? with
      | none => throw "case with no alternatives"
      | some (_, rt) =>
        let r ← newLocal "r" (← ctyM rt)
        let arms' := (arms.zip (armBodies.zip results)).map fun ((c, bs, _), (body, (re, _))) =>
          (c, bs, body ++ [St.set r re])
        -- arms that are one computation (a `_ -> ..` of the source, one arm per constructor in the kernel) are
        -- lowered once, as the default (`Codegen.Outline.shareArms`)
        let (arms'', d) := Codegen.Outline.shareArms arms' [.unreachable]
        emit (.cases nm se arms'' d)
        pure (vx r, rt)
    | _, _ => throw "case on a type of the wrong shape"

/-- Lambda-lift `fn dom eff cod body` in `Γ`: the module function (named, or `name` when given), the values it
captures (read in `Γ`) and its closure type. -/
def liftFn : Nat → Env → KTy → List String → KTy → KE → Option String → M (String × List Ex × Ty)
  | 0, _, _, _, _, _, _ => throw "lowering depth exhausted"
  | f + 1, Γ, dom, eff, cod, body, name => do
    let cdom ← ctyM dom
    let ccod ← ctyM cod
    let cloTy : Ty := .clo [cdom] ccod
    let fname ← match name with
      | some n => pure n
      | none => do
        let k ← fresh "l"
        pure ((← get).cur ++ "_" ++ k)
    let selfTy : KTy := .arrow dom eff cod
    let Γ' : Env := (dom, Slot.loc "a0") :: (selfTy, Slot.loc "slf") :: capEnv Γ
    -- a definition's own instance (named) checks the depth when it is a bounded member of one argument
    let eb := (← get).entryBound
    let bnd : Option (Nat × Nat) := if name.isSome then eb else none
    if name.isSome then modify fun s => { s with entryBound := none }
    let ((), fs) ← withFn (do
      let (re, _) ← lowerE f Γ' body
      emit (.ret re))
    let caps := fs.caps.reverse
    let capParams ← caps.mapM fun (_, n, t) => do pure (Var.mk n (← ctyM t))
    let selfInit : List St :=
      if fs.selfUsed then [St.set "slf" (.mkClo cloTy fname (caps.map fun (_, n, _) => vx n))] else []
    let locals := fs.locals.reverse ++ (if fs.selfUsed then [Var.mk "slf" cloTy] else [])
    let link ← linkName fname bnd
    -- a definition's own instance (named) with no captured values: its self tail calls are a loop
    let (body, extra) := if name.isSome && caps.isEmpty then tailLoop fname [Var.mk "a0" cdom] fs.stmts.reverse
      else (fs.stmts.reverse, [])
    if name.isSome && caps.isEmpty then checkLooped fname [fname] body
    pushFunc ((.mk fname link ccod (capParams ++ [Var.mk "a0" cdom]) (locals ++ extra) []
      "entry" [Block.mk "entry" (selfInit ++ body)]))
    let mut capExs : List Ex := []
    for (j, _, _) in caps do
      capExs := capExs ++ [(← lowerE f Γ (.var j)).1]
    pure (fname, capExs, cloTy)

/-- The application of the function `fnT` (in `Γfn`; `[]` when it is closed) to `args` (in `Γ`), lowered as its body
(a beta reduction): each argument is bound to a local, in order (one that is a variable is read in place), and the body is lowered with the function's own
name a value (`Slot.lam`, never applied as a body again, so a recursion is not unrolled). The machine evaluates the
function (a value), then the argument, then the body; a body that is again a function is a value, so the next
argument follows directly, as here. Arguments left once the body is not a function apply its value. -/
def lowerBeta : Nat → Env → Env → KE → List KE → M (Ex × KTy)
  | 0, _, _, _, _ => throw "lowering depth exhausted"
  | f + 1, Γ, Γfn, fnT, args =>
    match fnT, args with
    | .fn dom eff cod body, a :: rest => do
      let (ae, _) ← lowerE f Γ a
      -- an argument that is a variable or a field of one (assigned once, before the body runs) is read where it is;
      -- any other value is bound to a local
      let sl ← match ae with
        | .var y => pure (Slot.loc y)
        | .field e fl => pure (Slot.fld e fl)
        | _ => do
          let x ← newLocal "x" (← ctyM dom)
          emit (.set x ae)
          pure (Slot.loc x)
      let k := (← get).lamEnvs.size
      modify fun st => { st with lamEnvs := st.lamEnvs.push Γfn }
      let Γb : Env := (dom, sl) :: (.arrow dom eff cod, Slot.lam k fnT) :: Γfn
      match body, rest with
      | .fn _ _ _ _, _ :: _ => lowerBeta f Γ Γb body rest
      | _, _ => do
        let (be, bt) ← lowerE f Γb body
        let mut cur := be
        let mut ct := bt
        for y in rest do
          let ce ← atom ct cur
          let (ye, yt) ← lowerE f Γ y
          let ye ← atom yt ye
          let cod' ← match ct with
            | .arrow _ _ c => pure c
            | _ => throw "application of a non-function"
          cur := .callClo (← ctyM ct) ce [ye]
          ct := cod'
        pure (cur, ct)
    | _, _ => lowerE f Γfn fnT
end

/-! ## 11. Definitions -/

/-- The leading `n` functions of a body (argument type, effects, result type of each) and what is under them. -/
def peelFns : Nat → KE → List (KTy × List String × KTy) × KE
  | 0, e => ([], e)
  | n + 1, .fn dom eff cod b => let (ps, r) := peelFns n b; ((dom, eff, cod) :: ps, r)
  | _, e => ([], e)

/-- The function `name` of the member `d` of a tail-only cycle of several definitions `comp`, taking its `n` arguments
(`docs/design/app-runtime.md` 6, WG-6874): one loop over a member tag with an arm per member, holding that member's
body over its parameters (`d`'s are the function's own, the others' are locals).  A tail call of a member assigns its
parameters and the tag and continues the loop (`tailEnd`), so the cycle runs in one frame.  The members are
monomorphic (`Codegen.Totality` admits only such cycles). -/
def lowerMerged (fuel : Nat) (d : DefId) (name : String) (n : Nat) (comp : List DefId) : M Unit := do
  let some i := comp.findIdx? (· == d) | throw ("a merged loop without its definition: " ++ d)
  let some dd := (← get).prog.def? d | throw ("missing callee " ++ d)
  -- each member: the function a saturated call of it goes to, its parameters (name, type), its environment and body
  let mut ms : List (String × List (String × KTy) × Env × KE) := []
  let mut k := 0
  for g in comp do
    let some gd := (← get).prog.def? g | throw ("missing callee " ++ g)
    let a := fnArity gd.body
    let callee ← if g == d then pure name else if a ≥ 2 then getWorker g [] a else do pure (← getInstance g []).1
    let (ps, b) := peelFns a gd.body
    let pre := if g == d then "a" else "m" ++ toString k ++ "_a"
    let Γ : Env := ((ps.zip (List.range a)).map fun ((dom, eff, cod), j) =>
      [(dom, Slot.loc (pre ++ toString j)), (Noema.Ty.arrow dom eff cod, Slot.loc "nm_no_self")]).reverse.flatten
    ms := ms ++ [(callee, (ps.zip (List.range a)).map (fun ((dom, _, _), j) => (pre ++ toString j, dom)), Γ, b)]
    k := k + 1
  let (doms, res) := peelParams n dd.ty
  let params ← (doms.zip (List.range n)).mapM fun (t, j) => do pure (Var.mk ("a" ++ toString j) (← ctyM t))
  let cres ← ctyM res
  let ((), fs) ← withFn (do
    let mut k := 0
    for (_, ps, _, _) in ms do
      for (x, t) in ps do
        let ct ← ctyM t
        if k != i then declareLocal x ct
        declareLocal ("tcp_" ++ x) ct
      k := k + 1
    let tag ← newLocal "tg" (.uint 32)
    emit (.set tag (.int (.uint 32) i))
    let jumps : List Jump := (ms.zip (List.range ms.length)).map fun ((callee, ps, _, _), m) =>
      (callee, ps.map (·.1), ps.map (fun (x, _) => "tcp_" ++ x), [St.set tag (.int (.uint 32) m)])
    let mut arms : List (Nat × List St) := []
    let mut m := 0
    for (_, _, Γ, b) in ms do
      let ((), st) ← withBlock (do
        let (re, _) ← lowerE fuel Γ b
        emit (.ret re))
      arms := arms ++ [(m, (tailEnd jumps "tail" [] st).1)]
      m := m + 1
    emit (.loop "tail" [.sw (.uint 32) (vx tag) arms [.unreachable]]))
  if fs.selfUsed || fs.inlSelf then throw ("a merged loop member uses itself as a value: " ++ d)
  let body := fs.stmts.reverse
  checkLooped name (ms.map (·.1)) body
  let link ← linkName name none
  pushFunc ((.mk name link cres params fs.locals.reverse [] "entry" [Block.mk "entry" body]))

/-- Lower the worker `name` of an instance of `d` whose body takes `n` arguments at once (`getWorker`, WG-6867): a
function of the `n` arguments whose body is what lies under the `n` functions, so a call applies all of them without
building the intermediate closures.  The first function's own name (its recursion) is the curried instance `cname`
as a value; when the body names one of the inner functions itself, which only the curried form has, the worker is the
curried applications instead. -/
def lowerWorker (fuel : Nat) (d : DefId) (targs : List KTy) (name _cname : String) (n : Nat)
    (known : List (Nat × KE) := []) : M Unit := do
  -- an instance specialised to known arguments is placed with what it uses, as an instance at type arguments is
  startFn name { fixed := targs.isEmpty && known.isEmpty, home := nsOf d }
  modify fun s => { s with def_ := d }
  if !known.isEmpty then
    let key := (← get).specials.find? (·.2 == name) |>.map (·.1)
    modify fun s => { s with curSpec := some (d, key.getD name) }
  let dd ← match (← get).prog.def? d with
    | some dd => pure dd
    | none => throw ("missing callee " ++ d)
  let mls := (← get).mloops
  if targs.isEmpty && known.isEmpty then
    if let some c := mls.find? (·.contains d) then
      lowerMerged fuel d name n c
      return
  let bs := (← get).bounded
  let bnd := (bs.find? (·.1 == d)).map fun (_, k, m) => (k, m)
  let ty := Noema.Ty.subst targs dd.ty
  let (ps, b) := peelFns n (Noema.Expr.substTy targs dd.body)
  let (doms, res) := peelParams n ty
  let known? (i : Nat) : Option KE := (known.find? (·.1 == i)).map (·.2)
  let params ← ((doms.zip (List.range n)).filter (fun (_, i) => (known? i).isNone)).mapM fun (t, i) => do
    pure (Var.mk ("a" ++ toString i) (← ctyM t))
  let cres ← ctyM res
  let cloTy ← ctyM ty
  -- innermost first: each function binds its argument, then itself; the first function is the definition
  let Γ : Env := ((ps.zip (List.range n)).map fun ((dom, eff, cod), i) =>
      [(dom, match known? i with | some t => Slot.known t | none => Slot.loc ("a" ++ toString i)),
       (Noema.Ty.arrow dom eff cod, Slot.loc (if i == 0 then "slf" else "inl_slf"))]).reverse.flatten
  let ((), fs) ← withFn (do
    let (re, _) ← lowerE fuel Γ b
    emit (.ret re))
  if fs.inlSelf && !known.isEmpty then
    -- the body names an inner function itself: the specialised instance calls the general worker
    let w ← getWorker d targs n
    let ((), fb) ← withFn (do
      let mut xs : List Ex := []
      for i in List.range n do
        match known? i with
        | some t => do
          let (te, tt) ← lowerE fuel [] t
          xs := xs ++ [← atom tt te]
        | none => xs := xs ++ [vx ("a" ++ toString i)]
      emit (.ret (.call w xs)))
    let link ← linkName name bnd
    pushFunc ((.mk name link cres params fb.locals.reverse [] "entry" [Block.mk "entry" fb.stmts.reverse]))
  else if fs.inlSelf then
    let (cname, _, _) ← getInstance d targs
    let ((), fb) ← withFn (do
      let mut cur : Ex := .call cname [vx "a0"]
      let mut ct : KTy := (peelParams 1 ty).2
      for i in (List.range n).drop 1 do
        let ce ← atom ct cur
        let cod ← match ct with
          | .arrow _ _ cod => pure cod
          | _ => throw "application of a non-function"
        cur := .callClo (← ctyM ct) ce [vx ("a" ++ toString i)]
        ct := cod
      emit (.ret cur))
    let st ← get
    if st.loops.contains d then throw s!"the tail-only recursion of {d} is not a loop in {name}: it names one of its own inner functions"
    modify fun s => { s with curriedWorkers := name :: s.curriedWorkers }
    let link ← linkName name bnd
    pushFunc ((.mk name link cres params fb.locals.reverse [] "entry" [Block.mk "entry" fb.stmts.reverse]))
  else
    let selfInit : List St ← if fs.selfUsed then do
        let (cname, _, _) ← getInstance d targs
        pure [St.set "slf" (.mkClo cloTy cname [])]
      else pure []
    let locals := fs.locals.reverse ++ (if fs.selfUsed then [Var.mk "slf" cloTy] else [])
    let (body, extra) := tailLoop name params fs.stmts.reverse
    checkLooped name [name] body
    let link ← linkName name bnd
    pushFunc ((.mk name link cres params (locals ++ extra) [] "entry" [Block.mk "entry" (selfInit ++ body)]))

/-- The curried form of a body of `n ≥ 2` leading functions `ps` as a call of its worker: `fn x0. .. fn x(n-1).
d x0 .. x(n-1)` (each `fn` binds its argument, then itself, so `x i` is variable `2 (n - 1 - i)` under all of them),
which `lowerE` lowers as the call of the worker (WG-6867). -/
def etaWorkerCall (d : DefId) (targs : List KTy) (ps : List (KTy × List String × KTy)) : KE :=
  let n := ps.length
  let call := (List.range n).foldl (fun acc i => Noema.Expr.app acc (.var (2 * (n - 1 - i)))) (Noema.Expr.ref d targs)
  ps.foldr (fun (dom, eff, cod) b => Noema.Expr.fn dom eff cod b) call

/-- Lower one queued definition instance.  A body of `n ≥ 2` leading functions (not a merged loop) is lowered once,
as its worker (`lowerWorker`, lowered here if it is not yet); the curried instance's innermost function calls the
worker instead of holding a second copy of the body, unless the worker is itself the curried applications (its body
names an inner function), where the curried form keeps the body. -/
def lowerInstance (fuel : Nat) (d : DefId) (targs : List KTy) (name : String) : M Unit := do
  let ddw ← match (← get).prog.def? d with
    | some dd => pure dd
    | none => throw ("missing callee " ++ d)
  let nw := fnArity ddw.body
  let viaWorker ← if nw ≥ 2 && !(targs.isEmpty && ((← get).mloops.any (·.contains d))) then do
      let w ← getWorker d targs nw
      let s ← get
      if let some (_, _, _, cn, _) := s.wqueue.find? (·.2.2.1 == w) then
        set { s with wqueue := s.wqueue.filter (·.2.2.1 != w) }
        lowerWorker fuel d targs w cn nw
      pure !((← get).curriedWorkers.contains w)
    else pure false
  startFn name { fixed := targs.isEmpty, home := nsOf d }
  modify fun s => { s with def_ := d }
  let dd ← match (← get).prog.def? d with
    | some dd => pure dd
    | none => throw ("missing callee " ++ d)
  let body := Noema.Expr.substTy targs dd.body
  let body := if viaWorker then etaWorkerCall d targs (peelFns nw body).1 else body
  let ar := chainArity 64 body
  let mls := (← get).mloops
  let comp := if targs.isEmpty && ar == 1 then mls.find? (·.contains d) else none
  let bs := (← get).bounded
  modify fun s => { s with entryBound := if ar == 1 then (bs.find? (·.1 == d)).map (fun (_, k, n) => (k, n)) else none }
  if let some c := comp then
    lowerMerged fuel d name 1 c
    return
  match body with
  | .fn dom eff cod b => do
    let _ ← liftFn fuel [] dom eff cod b (some name)
    pure ()
  | _ => do
    let ty := Noema.Ty.subst targs dd.ty
    let cty' ← ctyM ty
    let ((), fs) ← withFn (do
      let (re, _) ← lowerE fuel [] body
      emit (.ret re))
    pushFunc ((.mk name (d ++ "#" ++ name) cty' [] fs.locals.reverse [] "entry" [Block.mk "entry" fs.stmts.reverse]))

/-! ## 12. The outcome line: `show` functions -/

def q (s : String) : String := Noema.Json.quote s

def sepList : List Ex → List Ex
  | [] => []
  | [e] => [e]
  | e :: es => e :: lit "," :: sepList es

def widthTag (w : Noema.IntWidth) : String := w.name

/-- The body of `show <t>`: a function of one argument `a0` returning the JSON of the value, as
`Noema.Backend.encIRValue` renders it. -/
def lowerShow (t : KTy) (name : String) : M Unit := do
  startFn name { fixed := false, home := (match t with | .adt n _ => nsOf n | _ => "") }
  let ct ← ctyM t
  let a : Ex := vx "a0"
  let wrap (tag : String) (v : Ex) : Ex := catAll [lit ("{" ++ q tag ++ ":"), v, lit "}"]
  let ((), fs) ← withFn (do
    match t with
    | .int => emit (.ret (wrap "int" (.bigOp .dec [a])))
    | .bool => emit (.ret (.select a (lit "{\"bool\":true}") (lit "{\"bool\":false}")))
    | .unit => emit (.ret (lit "{\"unit\":null}"))
    | .str => emit (.ret (wrap "str" (.strOp .quote [a])))
    | .bytes => emit (.ret (wrap "bytes" (.strOp .quote [.strOp .hexBytes [a]])))
    | .char => emit (.ret (wrap "char" (.strOp .ofUint [.conv U128 (.uint 32) a])))
    | .u8 => emit (.ret (wrap "u8" (.strOp .ofUint [.conv U128 (.uint 8) a])))
    | .u16 => emit (.ret (wrap "u16" (.strOp .ofUint [.conv U128 (.uint 16) a])))
    | .u32 => emit (.ret (wrap "u32" (.strOp .ofUint [.conv U128 (.uint 32) a])))
    | .u64 => emit (.ret (wrap "u64" (.strOp .ofUint [.conv U128 U64 a])))
    | .u128 => emit (.ret (wrap "u128" (.strOp .ofUint [a])))
    | .i8 => emit (.ret (wrap "i8" (.strOp .ofSint [.conv I128 (.sint 8) a])))
    | .i16 => emit (.ret (wrap "i16" (.strOp .ofSint [.conv I128 (.sint 16) a])))
    | .i32 => emit (.ret (wrap "i32" (.strOp .ofSint [.conv I128 (.sint 32) a])))
    | .i64 => emit (.ret (wrap "i64" (.strOp .ofSint [.conv I128 (.sint 64) a])))
    | .i128 => emit (.ret (wrap "i128" (.strOp .ofSint [a])))
    | .f32 => emit (.ret (wrap "f32bits" (.strOp .ofUint [.conv U128 (.uint 32) (.bitcast (.uint 32) (.float 32) a)])))
    | .f64 => emit (.ret (wrap "f64bits" (.strOp .ofUint [.conv U128 U64 (.bitcast U64 (.float 64) a)])))
    | .array e => do
      let ce ← ctyM e
      let sn ← showName e
      let acc ← newLocal "s" .str
      let i ← newLocal "i" U64
      let n ← newLocal "n" U64
      emit (.set acc (lit "{\"array\":["))
      emit (.set i (k64 0))
      emit (.set n (.arrLen a))
      let l ← fresh "L"
      emit (.loop l [.ite (.cmp .ge U64 (vx i) (vx n)) [.brk l] [],
                     .ite (.cmp .ne U64 (vx i) (k64 0)) [.set acc (catE (vx acc) (lit ","))] [],
                     .set acc (catE (vx acc) (.call sn [.arrGet ce a (vx i)])),
                     .set i (.bin .add U64 (vx i) (k64 1))])
      emit (.ret (catE (vx acc) (lit "]}")))
    | .adt n targs => do
      let head (k : Nat) : Ex := lit ("{\"con\":" ++ q n ++ ",\"tag\":" ++ toString k ++ ",\"fields\":[")
      match ct with
      | .agg _ => do
        let fs ← ctorFields n targs 0
        let mut parts : List Ex := []
        let mut i := 0
        for ft in fs do
          let sn ← showName ft
          parts := parts ++ [.call sn [.field a (fieldName i)]]
          i := i + 1
        emit (.ret (catAll ([head 0] ++ sepList parts ++ [lit "]}"])))
      | .sum nm => do
        let td ← match (← get).prog.type? n with
          | some td => pure td
          | none => throw ("unknown type " ++ n)
        let mut arms : List (String × List String × List St) := []
        let mut k := 0
        for _ in td.ctors do
          let fs ← ctorFields n targs k
          let mut names : List String := []
          let mut parts : List Ex := []
          for ft in fs do
            let x ← newLocal "v" (← ctyM ft)
            let sn ← showName ft
            names := names ++ [x]
            parts := parts ++ [.call sn [vx x]]
          arms := arms ++ [(ctorName k, names, [St.ret (catAll ([head k] ++ sepList parts ++ [lit "]}"]))])]
          k := k + 1
        emit (.cases nm a arms [.unreachable])
        emit .unreachable
      | _ => throw "show of an algebraic type of the wrong shape"
    | _ => throw "the outcome of a function value is not part of the outcome protocol"
    )
  pushFunc ((.mk name name .str [Var.mk "a0" ct] fs.locals.reverse [] "entry" [Block.mk "entry" fs.stmts.reverse]))

/-! ## 13. The driver of the lowering -/

/-- Process queued definition instances and show functions until none is left (at most `fuel` of them). -/
def drain : Nat → M Unit
  | 0 => throw "too many definition instances"
  | f + 1 => do
    let s ← get
    match s.queue with
    | (d, targs, name) :: rest =>
      set { s with queue := rest }
      lowerInstance 100000 d targs name
      drain f
    | [] =>
    match s.wqueue with
    | (d, targs, name, cname, n) :: rest =>
      set { s with wqueue := rest }
      lowerWorker 100000 d targs name cname n
      drain f
    | [] =>
    match s.squeue with
    | (d, targs, name, n, known) :: rest =>
      set { s with squeue := rest }
      lowerWorker 100000 d targs name "" n known
      drain f
    | [] =>
    match s.showQueue with
    | (t, name) :: rest =>
      set { s with showQueue := rest }
      lowerShow t name
      drain f
    | [] => pure ()

/-- Names the module has to be run through: the entry function, which returns the outcome line of the root. -/
def entryName : String := "nm_entry"

def lowerRoot (root : DefId) : M Unit := do
  startFn entryName { root := true }
  let (name, isFn, ty) ← getInstance root []
  let rt := rootResult ty
  match rt with
  | .arrow _ _ _ => throw "the result of a root is a function value"
  | _ => pure ()
  let sn ← showName rt
  let ((), fs) ← withFn (do
    let r ← newLocal "r" (← ctyM rt)
    match isFn, ty with
    | true, .arrow .unit _ _ => emit (.set r (.call name [k8 0]))
    | true, _ => throw "the root takes an argument other than unit"
    | false, .arrow .unit _ _ =>
      -- A value definition can compute a closure, including an alias of another case.
      emit (.set r (.callClo (← ctyM ty) (.call name []) [k8 0]))
    | false, _ => emit (.set r (.call name []))
    emit (.ret (catAll [lit "{\"outcome\":\"value\",\"value\":", .call sn [vx r], lit "}"])))
  pushFunc ((.mk entryName entryName .str [] fs.locals.reverse [] "entry" [Block.mk "entry" fs.stmts.reverse]))
  drain 100000

/-- One exported definition: `nm_export_<name>`, a function of the definition's arguments (one per arrow of its
type; none for a value) that evaluates the definition applied to them.  The signature is the program's interface
to a host: an application is `init`, `step` and `view` exported this way. -/
def lowerExport (d : DefId) (name : String) : M Unit := do
  startFn ("nm_export_" ++ name) { root := true }
  modify fun s => { s with def_ := d }
  let (_, _, ty) ← getInstance d []
  let (ps, res) := peelParams 64 ty
  let n := ps.length
  let params ← (ps.zip (List.range n)).mapM fun (t, i) => do pure (Var.mk ("a" ++ toString i) (← ctyM t))
  let Γ : Env := ((ps.zip (List.range n)).map fun (t, i) => (t, Slot.loc ("a" ++ toString i))).reverse
  let call : KE := (List.range n).foldl (fun acc i => .app acc (.var (n - 1 - i))) (.ref d [])
  let ((), fs) ← withFn (do
    let (re, _) ← lowerE 100000 Γ call
    emit (.ret re))
  let rt ← ctyM res
  pushFunc ((.mk ("nm_export_" ++ name) ("nm_export_" ++ name) rt params fs.locals.reverse []
    "entry" [Block.mk "entry" fs.stmts.reverse]))

/-- The algebraic type instances a lowering declared: each one's code name and its type as the program writes it
(`KTy.fmt`), sorted by code name.  A host that calls a library's exports (`noema-emit-app --library`) converts its
own values to and from these types; the table tells it which code type is which program type. -/
def typeTable (s : LS) : List (String × String) :=
  (s.adts.map fun (key, (nm, _)) => (nm, key)).toArray.qsort (fun a b => a.1 < b.1) |>.toList

/-- Lower a set of exports (and everything they reach), with where each declaration belongs (WG-6776) and the
type table (`typeTable`); the module has no `nm_entry`. -/
def lowerExportsTyped (P : Noema.Program) (exports : List (DefId × String)) (loops : List DefId := [])
    (bounded : List (DefId × Nat × Nat) := []) (mloops : List (List DefId) := []) (deep : List DefId := []) :
    Except String (Module × List (String × Place) × List (String × String)) := do
  -- Share the totality check's loop names across typed, placed and plain exports.
  let P := Codegen.Totality.liftLoops P (exports.map (·.1))
  let ((), s) ← (do
    for (d, nm) in exports do lowerExport d nm
    drain 100000).run { prog := P, loops, bounded, mloops, deep }
  pure (.mk s.decls.reverse, s.owners.reverse, typeTable s)

/-- Lower a set of exports (and everything they reach), with where each declaration belongs (WG-6776); the module
has no `nm_entry`. -/
def lowerExportsPlaced (P : Noema.Program) (exports : List (DefId × String)) (loops : List DefId := [])
    (bounded : List (DefId × Nat × Nat) := []) (mloops : List (List DefId) := []) (deep : List DefId := []) :
    Except String (Module × List (String × Place)) :=
  (lowerExportsTyped P exports loops bounded mloops deep).map fun (m, p, _) => (m, p)

/-- Lower a set of exports (and everything they reach); the module has no `nm_entry`. -/
def lowerExports (P : Noema.Program) (exports : List (DefId × String)) : Except String Module :=
  (lowerExportsPlaced P exports).map (·.1)

/-- Lower the definitions reachable from `root` (which is `main : unit -> τ` or a value) to a module whose
`nm_entry` returns the outcome line.  Errors are lowering failures the scan does not find (ill-typed terms). -/
def lower (P : Noema.Program) (root : DefId) (outline : Codegen.Outline.Cfg := {}) : Except String Module := do
  let ((), s) ← (lowerRoot root).run { prog := Codegen.Totality.liftLoops P [root], outline }
  pure (.mk s.decls.reverse)

/-- The module for `root` under a target: the scan's refusals first (by name, at the definition that uses the
construct), then the lowering, then the target's own check of the module. -/
def build (spec : Target.TargetSpec) (P : Noema.Program) (root : DefId) (outline : Codegen.Outline.Cfg := {}) :
    Except (List Target.Refusal) Module :=
  match scan spec P [root] with
  | r :: rs => .error (r :: rs)
  | [] =>
    match lower P root outline with
    | .error e => .error [{ target := spec.id, construct := "lowering.error", site := "def " ++ root, reason := e }]
    | .ok m => .ok m

/-- The module of exported definitions under a target: the scan's refusals over every exported root first, then
the lowering. -/
def buildExports (spec : Target.TargetSpec) (P : Noema.Program) (exports : List (DefId × String)) :
    Except (List Target.Refusal) Module :=
  match scan spec P (exports.map (·.1)) true with
  | r :: rs => .error (r :: rs)
  | [] =>
    match lowerExports P exports with
    | .error e => .error [{ target := spec.id, construct := "lowering.error", site := "exports", reason := e }]
    | .ok m => .ok m

/-- `buildExports` with where each declaration belongs (WG-6776) and the type table (`typeTable`). -/
def buildExportsTyped (spec : Target.TargetSpec) (P : Noema.Program) (exports : List (DefId × String))
    (loops : List DefId := []) (bounded : List (DefId × Nat × Nat) := []) (mloops : List (List DefId) := [])
    (deep : List DefId := []) :
    Except (List Target.Refusal) (Module × List (String × Place) × List (String × String)) :=
  match scan spec P (exports.map (·.1)) true with
  | r :: rs => .error (r :: rs)
  | [] =>
    match lowerExportsTyped P exports loops bounded mloops deep with
    | .error e => .error [{ target := spec.id, construct := "lowering.error", site := "exports", reason := e }]
    | .ok r => .ok r

/-- `buildExports` with where each declaration belongs, for a printer that splits the module (WG-6776). -/
def buildExportsPlaced (spec : Target.TargetSpec) (P : Noema.Program) (exports : List (DefId × String))
    (loops : List DefId := []) (bounded : List (DefId × Nat × Nat) := []) (mloops : List (List DefId) := [])
    (deep : List DefId := []) :
    Except (List Target.Refusal) (Module × List (String × Place)) :=
  match scan spec P (exports.map (·.1)) true with
  | r :: rs => .error (r :: rs)
  | [] =>
    match lowerExportsPlaced P exports loops bounded mloops deep with
    | .error e => .error [{ target := spec.id, construct := "lowering.error", site := "exports", reason := e }]
    | .ok r => .ok r

end Codegen.Kernel
