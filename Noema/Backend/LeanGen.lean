import Noema.Backend.Host
import Noema.Backend.Scalar
import Noema.Backend.ConstCode
import Noema.Authority.Manifest
import Noema.Graph.Object
/-!
# Native backend: IR → Lean source

`genLean prog manifest types` prints an `IRProgram` as a Lean module that the shell builder
(`NoemaShell.NativeBuild`) elaborates (the Lean kernel checks the generated
definitions' types) and compiles to C and a native executable.  `types` (`GenTypes`,
`snapshotTypes`) are kernel facts from the type-checked snapshot the program was lowered
from: each global's definition type and each algebraic type's constructors.  The IR itself
is untyped; without `types` the generator still works, with fewer native representations.

## Shape of the generated module

* **Known functions are first-order.**  A global whose body is a chain of `k` nested
  closures (`fn x0 => fn x1 => ... body`, each closure created only there) gets an
  uncurried function `G<g> (x0 ... x<k-1>)`.  Its parameters and result are native
  scalars where the definition's kernel type says so (`peelSig`), else `NV`.  A call of the global with at
  least `k` arguments, and a recursive call through any of its `self` positions, is a
  direct call of `G<g>`: no closure allocation, no `apply` dispatch.  The closure values
  `self0 ...` are still bound (as `nclo`) for the places that use them as values.
* **Other closures** stay data: `partial def f<i> (self) (cenv) (arg)` per lifted function
  (environment `arg :: self :: cenv`, as in the IR machine) and `apply`, a dispatch on the
  code index.  The last function of a known chain forwards to `G<g>`.
* `partial def g<i> (_ : Unit)` per global and `entry`, evaluated on every reference, as
  `irStep` does for `global` (a reference to a known function is just its closure value).

## Monads

`RtM` (authority, host actions, failure) only where effects are reachable: a known function
whose body performs no effect, calls no closure, evaluates no value global and calls only
such functions (`pureFunctions`, a greatest fixpoint over `effE`) runs in `PM = Except
RunOutcome` (failure only) and is lifted (`liftP`) where effectful code calls it.

## Values

A value whose IR type is statically known is a **native Lean scalar** (`Noema.Backend.SRep`:
`Int`, `Bool`, `String`, `UInt8`..`UInt64`, float bit patterns): literals, results of
primitives (`Prim.sig`), `let`-bound variables and `if` expressions over those.  The uniform
value `NV` (the native runtime value, `NoemaShell.Rt.NV`) is used only at polymorphic boundaries: function arguments and
results, constructor fields, closure environments, globals, effect arguments.  Primitives
with a native implementation (`Prim.native?`) run it directly on native values
(`Native.sound`: it computes `Prim.eval`); a boxed argument is unboxed by a pattern match
whose other branch falls back to `primV` on the boxed values (`primApplyN`, the reference
step), so even an argument of an unexpected shape gives the reference outcome.  Arguments
of known functions with native parameters are unboxed at the call (a well-typed program
always passes the declared type; anything else is a structured `stuck`).

## Constructor values

A constructor value is a native `NoemaShell.Rt.NV` record: `NV.c0 .. c4` hold up to four fields inline,
`NV.cn` more in an array.  Its constructor tag is a number, and so is its type id: the index of the
type in the program's **type table** `tyTab`, which this generator fixes (`GenInfo.tys`: the declared
types and every type a constructor site builds) and emits as `def tyTab`.  No string and no field
list is built or inspected at run time.  The reference machine's `IRValue` is unchanged; a value
crosses to it only at the boundary (`NV.toIR` for the outcome and the arguments of a host request,
which restores the type id string from the table; `NV.ofIR` for embedded constants and the run-time
input).

## Environments

Variables bound by function headers, `let` and `case` alternatives are Lean locals at
static de Bruijn positions.  A `case` alternative binds its fields as locals when its arity
is known statically (`altShape`): from the scrutinee's algebraic type when that is known and
its declaration has one constructor per alternative.  The scrutinee's type (`exprAdt`) comes from
the kernel types of known functions (parameters, and results instantiated from the argument types
for a polymorphic function: `instResult`), from constructors (their arguments' types), from the
fields of an alternative (the declared field type with the scrutinee type's arguments substituted:
the elements of a `List Op` are `Op`s), from `let` and `if`, and from array primitives.  Such an
alternative is a pattern on the record, `| .c2 1 _ c0_0 c0_1 => ...`, whose fields are locals.
The arity is never guessed from the constructor sites of the program (WG-6262): run-time input
(WG-6261) is built outside the program, and a closure's argument may be such input, so a value of
unknown type takes the dynamic path.  Both static rules rely on the program being well typed, as
the snapshot is.  The remaining alternatives (a value whose type the kernel types do not reach:
the parameter of a local lambda) and any value of another shape take the `caseOn` fallback, which
builds the IR machine's environment `fields.reverse ++ env` at run time and reads it with `envGet`.

## Constants

A closed constructor expression of at least `constThreshold` nodes (embedded input data)
is emitted as `constV "<encoding>"` (`Noema.Backend.ConstCode`): the string is decoded once
(Lean hoists the closed term), so elaboration and C compilation cost a string literal
instead of a term per node.

## Loops

Every direct call in tail position is emitted as the function's result (no `bind` after it),
so a tail-recursive IR function — a self call through `self` in tail position — is a direct
self tail call, which the Lean compiler turns into a jump (a loop in the emitted C).

Evaluation order is the IR machine's: function before argument (a direct call's skipped
intermediate closures are pure), constructor and primitive arguments left to right, `let`
value before body, condition before branch.  Generated local names (`v<d>`, `c<d>_<j>`,
`e<d>`, `u<d>_<j>`, `k<d>`, ...) carry the nesting depth `d`, so no two visible locals
share a name.  The generated code is *output*: it may use `partial`; the audited library
(`Noema.*`) stays total and pure (generation recurses on a fuel bounded by the expression
size).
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
  | .i8 v => s!"(Noema.Lit.i8 {v.toNat})"
  | .i16 v => s!"(Noema.Lit.i16 {v.toNat})"
  | .u128 lo hi => s!"(Noema.Lit.u128 {lo.toNat} {hi.toNat})"
  | .i128 lo hi => s!"(Noema.Lit.i128 {lo.toNat} {hi.toNat})"
  | .char c => s!"(Noema.Lit.char (Char.ofNat {c.val.toNat}))"
  | .bytes v => "(Noema.Lit.bytes (ByteArray.ofBytes [" ++ ", ".intercalate (v.bytes.map fun b => toString b.toNat) ++ "]))"

/-- An array primitive as a Lean term.  IR primitives are type-erased
(`Prim.erase`), and the array semantics never looks at element types. -/
def arrPrimSrc (op : ArrOp) : String :=
  match op with
  | .make => "(Noema.Prim.arrMake .unit)" | .len => "(Noema.Prim.arrLen .unit)"
  | .get => "(Noema.Prim.arrGet .unit)" | .set => "(Noema.Prim.arrSet .unit)"
  | .push => "(Noema.Prim.arrPush .unit)" | .slice => "(Noema.Prim.arrSlice .unit)"
  | .fold => "(Noema.Prim.arrFold .unit .unit)" | .map => "(Noema.Prim.arrMap .unit .unit)"
  | .foldK => "(Noema.Prim.arrFoldK .unit .unit)" | .mapK => "(Noema.Prim.arrMapK .unit .unit)"
  | .empty => "(Noema.Prim.arrEmpty .unit)"

/-- A primitive as a Lean term (parenthesised when it has parameters). -/
def primSrc (p : Prim) : String :=
  match p.arrOp? with
  | some op => arrPrimSrc op
  | none =>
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

/-! ## Representations -/

/-- A value's representation: a native scalar, or the uniform `NV` (`none`). -/
abbrev Rep := Option SRep

def Rep.ty : Rep → String
  | some r => r.leanTy
  | none => "NV"

/-- The value as an `NV` term. -/
def boxSrc : Rep → String → String
  | none, x => x
  | some r, x => s!"(nlit (Noema.Lit.{r.ctor} {x}))"

/-- Join of the representations of two branches (`none` outer: the branch never returns). -/
def joinRep : Option Rep → Option Rep → Rep
  | none, none => none
  | some r, none | none, some r => r
  | some r, some s => if r == s then r else none

/-! ## Program analysis -/

mutual
def cloSitesE (acc : Array Nat) : IRExpr → Array Nat
  | .mkClo f => if f < acc.size then acc.modify f (· + 1) else acc
  | .app f a | .letE f a => cloSitesE (cloSitesE acc f) a
  | .con _ _ as | .prim _ as => cloSitesEs acc as
  | .case s as => cloSitesEs (cloSitesE acc s) as
  | .ite c t e => cloSitesE (cloSitesE (cloSitesE acc c) t) e
  | .perform _ a => cloSitesE acc a
  | .var _ | .lit _ | .global _ | .fail _ => acc
def cloSitesEs (acc : Array Nat) : List IRExpr → Array Nat
  | [] => acc
  | e :: es => cloSitesEs (cloSitesE acc e) es
end

mutual
/-- `(type, tag, arity)` of every constructor site. -/
def conSitesE : IRExpr → List (TypeId × Nat × Nat)
  | .con t k as => (t, k, as.length) :: conSitesEs as
  | .prim _ as => conSitesEs as
  | .app f a | .letE f a => conSitesE f ++ conSitesE a
  | .case s as => conSitesE s ++ conSitesEs as
  | .ite c t e => conSitesE c ++ conSitesE t ++ conSitesE e
  | .perform _ a => conSitesE a
  | .var _ | .lit _ | .mkClo _ | .global _ | .fail _ => []
def conSitesEs : List IRExpr → List (TypeId × Nat × Nat)
  | [] => []
  | e :: es => conSitesE e ++ conSitesEs es
end

/-- Static facts the generator uses. -/
structure GenInfo where
  /-- number of globals -/
  ng : Nat
  /-- per global: the lifted functions of its closure chain (empty: not a known function) -/
  chains : Array (List Nat)
  /-- per lifted function: `(g, k)` when it is the last function of global `g`'s chain of `k` -/
  lastOf : Array (Option (Nat × Nat))
  /-- per type: its declared constructors' field types, when known -/
  ctors : List (TypeId × List (List Ty)) := []
  /-- per global with a chain: algebraic types of its parameters and of its result (`Ty.adt`, with
  the definition's own type variables) -/
  sigAdts : Array (List (Option Ty) × Option Ty) := #[]
  /-- per global with a chain: the full parameter types and the result type (with the
  definition's own type variables), to instantiate a polymorphic call's result type -/
  sigFull : Array (Option (List Ty × Ty)) := #[]
  /-- per global with a chain: representations of its parameters and of its result -/
  sigs : Array (List Rep × Rep)
  /-- per global with a chain: `G<g>` reaches no effect (runs in `PM`, not `RtM`) -/
  pureG : Array Bool := #[]
  /-- the type table: every constructor type id of the program, in a fixed order; a constructor
  value carries its index (resolved here, at generation time), not the string -/
  tys : Array TypeId := #[]

/-- Follow `funs[f].body = mkClo f'` while each next closure is created only there. -/
def chainFrom (prog : IRProgram) (sites : Array Nat) : Nat → Nat → List Nat
  | 0, f => [f]
  | fuel + 1, f =>
    match prog.funs[f]? with
    | some ⟨.mkClo f'⟩ => if sites.getD f' 0 == 1 && f' != f then f :: chainFrom prog sites fuel f' else [f]
    | _ => [f]

/-- Parameter and result representations of a function of `k` arguments of type `t`. -/
def peelSig : Nat → Ty → Option (List Rep × Rep)
  | 0, t => some ([], SRep.ofTy t)
  | k + 1, .arrow a _ b => (peelSig k b).map fun (ps, r) => (SRep.ofTy a :: ps, r)
  | _ + 1, _ => none

/-- Kernel facts about a lowered program, from the (type-checked) snapshot it was lowered
from: the type of each global's definition and the constructor count of each type. -/
structure GenTypes where
  globals : List (Option Ty) := []
  ctors : List (TypeId × List (List Ty)) := []

/-- A kernel type worth tracking: algebraic (its arguments are kept: they type the fields) or an
array (its element type types `get`). -/
def adtOf : Ty → Option Ty
  | .adt t args => some (.adt t args)
  | .array e => some (.array e)
  | _ => none

/-- Parameter types and result type of a function of `k` arguments. -/
def peelFull : Nat → Ty → Option (List Ty × Ty)
  | 0, t => some ([], t)
  | k + 1, .arrow a _ b => (peelFull k b).map fun (ps, r) => (a :: ps, r)
  | _ + 1, _ => none

mutual
/-- Bind the type variables of a parameter type `p` by matching it against the type `a` of the
argument (first binding wins; shapes that do not match bind nothing). -/
def unifyTy : Ty → Ty → List (Nat × Ty) → List (Nat × Ty)
  | .tvar i, a, acc => if (acc.lookup i).isSome then acc else (i, a) :: acc
  | .adt n ps, .adt m as, acc => if n == m then unifyTys ps as acc else acc
  | .array p, .array a, acc => unifyTy p a acc
  | .arrow p _ q, .arrow a _ b, acc => unifyTy q b (unifyTy p a acc)
  | _, _, acc => acc
def unifyTys : List Ty → List Ty → List (Nat × Ty) → List (Nat × Ty)
  | p :: ps, a :: as, acc => unifyTys ps as (unifyTy p a acc)
  | _, _, acc => acc
end

/-- The type variables fixed by arguments of the (partly) known types `args` for parameters of
types `ps`, as a substitution (a variable no argument fixes becomes `unit`, which is not
algebraic, so an unfixed variable never yields a wrong constructor list). -/
def bindArgs (ps : List Ty) (args : List (Option Ty)) : List Ty :=
  let acc := (ps.zip args).foldl (fun acc (p, a) => match a with
    | some a => unifyTy p a acc
    | none => acc) []
  let n := acc.foldl (fun m (i, _) => max m (i + 1)) 0
  (List.range n).map fun i => (acc.lookup i).getD .unit

/-- The result type of a call of a function with parameter types `ps` and result `r` on
arguments of the (partly) known types `args`. -/
def instResult (ps : List Ty) (r : Ty) (args : List (Option Ty)) : Ty := r.subst (bindArgs ps args)

/-- Algebraic types of the parameters and result of a function of `k` arguments. -/
def peelAdts : Nat → Ty → Option (List (Option Ty) × Option Ty)
  | 0, t => some ([], adtOf t)
  | k + 1, .arrow a _ b => (peelAdts k b).map fun (ps, r) => (adtOf a :: ps, r)
  | _ + 1, _ => none

def GenInfo.of (prog : IRProgram) (tys : GenTypes) : GenInfo :=
  let nf := prog.funs.length
  let sites0 := cloSitesE (Array.replicate nf 0) prog.entry
  let sites1 := prog.globals.foldl (fun acc g => cloSitesE acc g.body) sites0
  let sites := prog.funs.foldl (fun acc f => cloSitesE acc f.body) sites1
  let chains := prog.globals.toArray.map fun g =>
    match g.body with
    | .mkClo f => if f < nf && sites.getD f 0 == 1 then chainFrom prog sites nf f else []
    | _ => []
  let lastOf := (List.range chains.size).foldl (fun (acc : Array (Option (Nat × Nat))) g =>
      match (chains.getD g []).getLast? with
      | some f => acc.setIfInBounds f (some (g, (chains.getD g []).length))
      | none => acc) (Array.replicate nf none)
  let ctors := tys.ctors
  let sigAdts := (Array.range chains.size).map fun g =>
    let k := (chains.getD g []).length
    match (tys.globals[g]?.getD none).bind (peelAdts k) with
    | some sg => sg
    | none => (List.replicate k none, none)
  let sigFull := (Array.range chains.size).map fun g =>
    let k := (chains.getD g []).length
    (tys.globals[g]?.getD none).bind (peelFull k)
  let sigs := (Array.range chains.size).map fun g =>
    let k := (chains.getD g []).length
    match (tys.globals[g]?.getD none).bind (peelSig k) with
    | some sg => sg
    | none => (List.replicate k none, none)
  let built := (prog.funs.flatMap (fun f => conSitesE f.body) ++
    prog.globals.flatMap (fun g => conSitesE g.body) ++ conSitesE prog.entry).map (·.1)
  let tys := (ctors.map (·.1) ++ built).foldl (fun (acc : Array TypeId) t => if acc.contains t then acc else acc.push t) #[]
  { ng := prog.globals.length, chains, lastOf, ctors, sigAdts, sigFull, sigs, tys }

/-- The index of a type id in the type table (`0` for an id the table lacks: it holds every
constructor site's type, so it cannot happen). -/
def GenInfo.tyId (gi : GenInfo) (t : TypeId) : Nat := (gi.tys.findIdx? (· == t)).getD 0

def GenInfo.sig (gi : GenInfo) (g : Nat) : List Rep × Rep := gi.sigs.getD g ([], none)

def GenInfo.arity (gi : GenInfo) (g : Nat) : Nat := (gi.chains.getD g []).length

/-- Where the code being generated lives. -/
inductive SelfCtx where
  | none
  /-- generic lifted function `f<i>`: local `self` is `.clo i cenv` -/
  | clo (i : Nat)
  /-- `G<g>` of a chain of `k`: locals `s<j>` are the chain's closures, `x<j>` its arguments -/
  | glob (g k : Nat)

def GenInfo.isPure (gi : GenInfo) (g : Nat) : Bool := gi.pureG.getD g false

/-- The monad of the code being generated: `PM` (failure only) in a direct function that
reaches no effect, `RtM` (authority, host, failure) elsewhere. -/
def GenInfo.monad (gi : GenInfo) : SelfCtx → String
  | .glob g _ => if gi.isPure g then "PM" else "RtM"
  | _ => "RtM"

/-- A call of `G<g>` from code in context `sc` (lifted when a pure function is called from
effectful code). -/
def GenInfo.callG (gi : GenInfo) (sc : SelfCtx) (g : Nat) (call : String) : String :=
  if gi.isPure g && gi.monad sc == "RtM" then s!"(liftP {call})" else call

/-! ## Expressions -/

/-- Compile-time environment: Lean names and representations of the static positions
(index 0 first) and a Lean term of type `List NV` holding the rest. -/
structure CEnv where
  locals : List (String × Rep)
  tail : String
  /-- algebraic types of the static positions, when known (aligned with `locals`) -/
  adts : List (Option Ty) := []

def CEnv.adt (ce : CEnv) (i : Nat) : Option Ty := (ce.adts[i]?).getD none

/-- The whole current environment as a Lean `List NV` term. -/
def CEnv.capture (ce : CEnv) : String :=
  "(" ++ ce.locals.foldr (fun (x, r) acc => boxSrc r x ++ " :: " ++ acc) ce.tail ++ ")"

/-- What to do with a value: return it from the function (`ret`), or continue with code
`k depth term rep` whose type is `RtM rt`. -/
inductive Cont where
  /-- return from the function, whose result has this representation -/
  | ret (r : Rep)
  | k (f : Nat → String → Rep → String) (rt : String)

def Cont.rt : Cont → String
  | .ret r => r.ty
  | .k _ rt => rt

/-- Return value `x` (representation `rx`) from a function whose result is `r`. -/
def retSrc (r : Rep) (x : String) (rx : Rep) (d : Nat) : String :=
  if rx == r then s!"(pure {x})"
  else match r, rx with
    | none, _ => s!"(pure {boxSrc rx x})"
    | some s, none => s!"(match {x} with | .lit (.{s.ctor} r{d}) => pure r{d} | _ => stuckV \"ill-typed result\")"
    | some _, some _ => "(stuckV \"ill-typed result\")"

def Cont.apply : Cont → Nat → String → Rep → String
  | .ret r, d, x, rx => retSrc r x rx d
  | .k f _, d, x, r => f d x r

/-- Run action `m : RtM <ty r>` and continue (or, in tail position, return its result). -/
def bindOrRet (m : String) (r : Rep) (d : Nat) : Cont → String
  | .ret rr => if r == rr then m else s!"(bindV {m} (fun (v{d} : {r.ty}) => {retSrc rr s!"v{d}" r (d + 1)}))"
  | .k f _ => s!"(bindV {m} (fun (v{d} : {r.ty}) => " ++ f (d + 1) s!"v{d}" r ++ "))"

mutual
/-- Size of an expression (generation fuel is a multiple of it). -/
def irNodes : IRExpr → Nat
  | .app f a | .letE f a => irNodes f + irNodes a + 1
  | .con _ _ as | .prim _ as => irNodesList as + 1
  | .case s as => irNodes s + irNodesList as + 1
  | .ite c t e => irNodes c + irNodes t + irNodes e + 1
  | .perform _ a => irNodes a + 1
  | .var _ | .lit _ | .mkClo _ | .global _ | .fail _ => 1
def irNodesList : List IRExpr → Nat
  | [] => 0
  | e :: es => irNodes e + irNodesList es + 1
end

/-- Generation fuel for an expression: every nested generator call consumes one unit and
a call chain visits each node or list position at most twice. -/
def irFuel (e : IRExpr) : Nat := 4 * irNodes e + 4

/-- Head and arguments of an application spine. -/
def irSpine : IRExpr → IRExpr × List IRExpr
  | .app f a => let (h, as) := irSpine f; (h, as ++ [a])
  | e => (e, [])

/-- A constructor record (`NoemaShell.Rt.NV.c0` .. `cn`): the numeric tag and the numeric type id
(the index into the program's type table, resolved here), fields inline up to four. -/
def conSrc (gi : GenInfo) (t : TypeId) (k : Nat) (fs : List String) : String :=
  let ty := gi.tyId t
  match fs.length with
  | 0 | 1 | 2 | 3 | 4 => s!"(NV.c{fs.length} {k} {ty}" ++ String.join (fs.map (" " ++ ·)) ++ ")"
  | _ => s!"(NV.cn {k} {ty} #[{", ".intercalate fs}])"

/-- A primitive's native plan for the given argument representations: the native
implementation, if every argument is either of its representation or boxed. -/
def nativePlan (p : Prim) (rs : List Rep) : Option Native :=
  match p.native? with
  | some n =>
    if rs.length == n.args.length && (rs.zip n.args).all (fun (r, a) => r.isNone || r == some a)
    then some n else none
  | none => none

/-- Closed constructor expressions of at least this many nodes are embedded as one encoded
string (`Noema.Backend.ConstCode`), decoded once at run time. -/
def constThreshold : Nat := 16

/-- Names `pfx0 .. pfx<n-1>`. -/
def names (pfx : String) (n : Nat) : List String := (List.range n).map fun j => s!"{pfx}{j}"

/-- A direct call for the head of a spine with `n` arguments: the call's prefix (function
and the arguments already known) and the number of spine arguments it consumes. -/
def directCall (gi : GenInfo) (sc : SelfCtx) (ce : CEnv) (h : IRExpr) (n : Nat) :
    Option (String × Nat × List Rep × Rep × Option Nat) :=
  match h with
  | .global g =>
    let k := gi.arity g
    if 0 < k && k ≤ n then some (s!"G{g}", k, (gi.sig g).1, (gi.sig g).2, some g) else none
  | .var i =>
    match ce.locals[i]?, sc with
    | some ("self", _), .clo fi => if 1 ≤ n then some (s!"f{fi} self cenv", 1, [none], none, none) else none
    | some (x, _), .glob g k =>
      match (List.range k).find? (fun j => x == s!"s{j}") with
      | some j =>
        let (ps, r) := gi.sig g
        if k - j ≤ n then some (" ".intercalate (s!"G{g}" :: names "x" j), k - j, ps.drop j, r, some g) else none
      | none => none
    | _, _ => none
  | _ => none

/-- Pass argument values `xs` to parameters of representations `ps`: the argument terms and
the code around the call (`wrap call`), which unboxes boxed arguments of scalar
parameters (a mismatch is impossible in a well-typed program: `stuckV`). -/
def passArgs (xs : List (String × Rep)) (ps : List Rep) (d : Nat) : List String × (String → String) :=
  let idx := (List.range xs.length).zip (xs.zip (ps ++ List.replicate (xs.length - ps.length) none))
  let terms := idx.map fun (i, (x, r), p) =>
    if r == p then x else match p, r with
      | none, _ => boxSrc r x
      | some _, none => s!"a{d}_{i}"
      | some _, some _ => x
  let bad := idx.any fun (_, (_, r), p) => r != p && r.isSome && p.isSome
  let unb := idx.filterMap fun (i, (x, r), p) =>
    match p, r with
    | some sp, none => some (x, s!"(.lit (.{sp.ctor} a{d}_{i}))")
    | _, _ => none
  let wrap (call : String) : String :=
    if bad then "(stuckV \"ill-typed argument\")"
    else if unb.isEmpty then call
    else s!"(match {", ".intercalate (unb.map (·.1))} with | {", ".intercalate (unb.map (·.2))} => {call}" ++
      s!" | {", ".intercalate (unb.map fun _ => "_")} => stuckV \"ill-typed argument\")"
  (terms, wrap)

/-- The algebraic type of an expression's value, when known statically: a variable of
known type, a constructor, a full direct call of a function whose kernel result type is
algebraic. -/
def exprAdt (gi : GenInfo) (sc : SelfCtx) (ce : CEnv) : Nat → IRExpr → Option Ty
  | 0, _ => none
  | fuel + 1, e =>
  match e with
  | .var i => ce.adt i
  | .con t k args =>
    -- the type's arguments from the field types and the arguments' types
    match (gi.ctors.lookup t).bind (·[k]?) with
    | some fts =>
      some (.adt t (bindArgs fts (args.map (exprAdt gi sc ce fuel))))
    | none => some (.adt t [])
  | .prim p args =>
    match p.arrOp?, args.map (exprAdt gi sc ce fuel) with
    | some .get, [some (.array el), _] => adtOf el
    | some .set, some a :: _ | some .push, some a :: _ | some .slice, some a :: _ => some a
    | some .make, [_, some x] => some (.array x)
    | _, _ => none
  | .app _ _ =>
    let (h, args) := irSpine e
    match directCall gi sc ce h args.length with
    | some (_, k, _, _, some g) =>
      if args.length == k then
        match gi.sigFull.getD g none with
        | some (ps, r) => adtOf (instResult ps r (args.map (exprAdt gi sc ce fuel)))
        | none => none
      else none
    | _ => none
  | .letE v b =>
    exprAdt gi sc { ce with locals := ("_", none) :: ce.locals, adts := exprAdt gi sc ce fuel v :: ce.adts } fuel b
  | .ite _ t e' =>
    match exprAdt gi sc ce fuel t, e' with
    | some a, _ => some a
    | none, .fail _ => none
    | none, _ => exprAdt gi sc ce fuel e'
  | _ => none

/-- Arity and field types of alternative `i` of a `case` with `m` alternatives on a
scrutinee of algebraic type `sadt`: from the type's declaration when it is known and has
`m` constructors (exact for a well-typed program), else `none` (dynamic environment).  A
field's type is its declared type with the scrutinee type's arguments substituted, so the
elements of a `List Op` are known to be `Op`s; a field of a bare type variable has no known
type. -/
def altShape (gi : GenInfo) (sadt : Option Ty) (m i : Nat) : Option (Nat × List (Option Ty)) :=
  match sadt with
  | some (.adt t args) =>
    match gi.ctors.lookup t with
    | some cs =>
      if cs.length == m then (cs[i]?).map fun fs => (fs.length, fs.map fun f => adtOf (f.subst args))
      else none
    | none => none
  | _ => none

/-- Representation of an expression's value as seen by a continuation (`none`: the code
never continues — a `fail` is reached first).  Mirrors `genK`. -/
def repOf (gi : GenInfo) (sc : SelfCtx) (ls : List (String × Rep)) : Nat → IRExpr → Option Rep
  | 0, _ => some none
  | fuel + 1, e =>
    match e with
    | .var i => some ((ls[i]?.map (·.2)).getD none)
    | .lit l => some ((SRep.ofLit l).map (·.1))
    | .letE v b => (repOf gi sc ls fuel v).bind fun r => repOf gi sc (("_", r) :: ls) fuel b
    | .prim p args =>
      let rs := args.map (repOf gi sc ls fuel)
      if rs.any Option.isNone then none
      else match nativePlan p (rs.map (·.getD none)) with
        | some n => some (some n.res)
        | none => some none
    | .ite c t e =>
      match repOf gi sc ls fuel c with
      | none => none
      | some _ => some (joinRep (repOf gi sc ls fuel t) (repOf gi sc ls fuel e))
    | .fail _ => none
    | .app _ _ =>
      let (h, args) := irSpine e
      if (args.map (repOf gi sc ls fuel)).any Option.isNone then none
      else match directCall gi sc ⟨ls, "", []⟩ h args.length with
        | some (_, k, _, r, _) => if args.length == k then some r else some none
        | none => (repOf gi sc ls fuel h).map fun _ => none
    | .con _ _ args => if (args.map (repOf gi sc ls fuel)).any Option.isNone then none else some none
    | .case s _ => (repOf gi sc ls fuel s).map fun _ => none
    | .perform _ a => (repOf gi sc ls fuel a).map fun _ => none
    | .mkClo _ | .global _ => some none

/-- A primitive on argument values `xs`. -/
def genPrim (mon : String) (p : Prim) (xs : List (String × Rep)) (d : Nat) (c : Cont) : String :=
  let boxed := ", ".intercalate (xs.map fun (x, r) => boxSrc r x)
  -- array primitives may call a function (`fold`/`map`): the runtime loop gets the dispatcher
  if p.arrOp?.isSome then bindOrRet s!"(primArrV apply {primSrc p} [{boxed}])" none d c else
  let generic := bindOrRet s!"(primV {primSrc p} [{boxed}])" none d c
  match nativePlan p (xs.map (·.2)) with
  | none => generic
  | some n =>
    let T := n.res.leanTy
    let idx := (List.range xs.length).zip (xs.zip n.args)
    let args := idx.map fun (i, (x, r), _) => if r.isNone then s!"u{d}_{i}" else x
    let call := "(" ++ " ".intercalate (n.src :: args) ++ ")"
    let unb := idx.filter fun (_, (_, r), _) => r.isNone
    let cont := c.apply (d + 1) s!"v{d}" (some n.res)
    if unb.isEmpty then
      if n.fallible then
        s!"(match ({call} : Except String {T}) with | .ok v{d} => " ++ cont ++ s!" | .error m{d} => failV m{d})"
      else s!"(let v{d} : {T} := {call}; " ++ cont ++ ")"
    else
      let scruts := ", ".intercalate (unb.map fun (_, (x, _), _) => x)
      let pats := ", ".intercalate (unb.map fun (i, _, a) => s!"(.lit (.{a.ctor} u{d}_{i}))")
      let wild := ", ".intercalate (unb.map fun _ => "_")
      let fast :=
        if n.fallible then s!"(match ({call} : Except String {T}) with | .ok r{d} => k{d} r{d} | .error m{d} => failV m{d})"
        else s!"(k{d} {call})"
      s!"(let k{d} : {T} → {mon} {c.rt} := fun (v{d} : {T}) => " ++ cont ++
        s!"; match {scruts} with | {pats} => {fast} | {wild} => " ++
        s!"(bindV (primV {primSrc p} [{boxed}]) (fun (w{d} : NV) => match w{d} with " ++
        s!"| .lit (.{n.res.ctor} r{d}) => k{d} r{d} | _ => stuckV \"primitive result\")))"

mutual
/-- Code evaluating `e` and passing its value to the continuation. -/
def genK (gi : GenInfo) (sc : SelfCtx) : Nat → Nat → CEnv → IRExpr → Cont → String
  | 0, _, _, _, _ => "(stuckV \"generator fuel\")"
  | fuel + 1, d, ce, e, c =>
    match e with
    | .var i =>
      match ce.locals[i]? with
      | some (x, r) => c.apply d x r
      | none => bindOrRet s!"(envGet {ce.tail} {i - ce.locals.length})" none d c
    | .lit l =>
      match SRep.ofLit l with
      | some (r, src) => c.apply d src (some r)
      | none => c.apply d s!"(nlit {litSrc l})" none
    | .mkClo f => c.apply d s!"(nclo {f} {ce.capture})" none
    | .app _ _ =>
      let (h, args) := irSpine e
      match directCall gi sc ce h args.length with
      | some (pfx, k, ps, res, callee) =>
        genArgs gi sc c.rt fuel d ce (args.take k) [] fun d1 xs =>
          let (terms, wrap) := passArgs xs ps d1
          let call0 := "(" ++ " ".intercalate (pfx :: terms) ++ ")"
          let call := match callee with
            | some g => gi.callG sc g call0
            | none => call0
          wrap (match args.drop k with
            | [] => bindOrRet call res d1 c
            | rest => bindOrRet call res d1
                (.k (fun d2 xf rf => genApply gi sc fuel d2 ce (boxSrc rf xf) rest c) c.rt))
      | none =>
        genK gi sc fuel d ce h (.k (fun d1 xh rh => genApply gi sc fuel d1 ce (boxSrc rh xh) args c) c.rt)
    | .letE v b =>
      genK gi sc fuel d ce v (.k (fun d1 x r =>
        s!"(let v{d1} : {r.ty} := {x}; " ++
          genK gi sc fuel (d1 + 1)
            { ce with locals := (s!"v{d1}", r) :: ce.locals, adts := exprAdt gi sc ce fuel v :: ce.adts } b c ++ ")") c.rt)
    | .global g =>
      match gi.chains.getD g [] with
      | f0 :: _ => c.apply d s!"(nclo {f0} [])" none
      | [] =>
        if g < gi.ng then bindOrRet s!"(g{g} ())" none d c
        else bindOrRet "(stuckV \"unknown definition\")" none d c
    | .con t k args =>
      -- a large closed constant is embedded as its encoding (`encConst` is `none` for arrays);
      -- its subterms are then not generated at all (WG-6262: generating them as well cost
      -- O(size x depth) string work per constant and made the input data of a program unbuildable)
      match (match constValue e with
          | some v => if irNodes e ≥ constThreshold then encConst v else none
          | none => none) with
      | some s => bindOrRet s!"(constV tyIdx {s.quote})" none d c
      | none =>
        genArgs gi sc c.rt fuel d ce args [] fun d1 xs =>
          c.apply d1 (conSrc gi t k (xs.map fun (x, r) => boxSrc r x)) none
    | .case s alts =>
      genK gi sc fuel d ce s (.k (fun d1 x r =>
        let sty := exprAdt gi sc ce fuel s
        -- alternatives of known arity match the value's own constructor and bind its fields as
        -- locals; the rest (and a value of another shape) take the dynamic path of `caseOn`
        let body (ac : Cont) := s!"(match {boxSrc r x} with" ++
          genAlts gi sc fuel alts.length sty d1 ce 0 alts ac true ++
          s!" | q{d1} => (caseOn q{d1} (fun tag fs{d1} => match tag, fs{d1} with" ++
          genAlts gi sc fuel alts.length sty d1 ce 0 alts ac false ++
          s!" | t{d1}, f{d1} => stuckV (\"missing case alternative: tag \" ++ toString t{d1} ++ \" with \" ++ toString f{d1}.length ++ \" fields\"))))"
        match c with
        | .ret _ => body c
        | .k _ _ => bindOrRet (body (.ret none)) none d1 c) c.rt)
    | .prim p args =>
      genArgs gi sc c.rt fuel d ce args [] fun d1 xs => genPrim (gi.monad sc) p xs d1 c
    | .ite cnd t el =>
      genK gi sc fuel d ce cnd (.k (fun d1 x r =>
        let branches (bc : Cont) :=
          if r == some .bool then
            s!"(if {x} then " ++ genK gi sc fuel (d1 + 1) ce t bc ++ " else " ++ genK gi sc fuel (d1 + 1) ce el bc ++ ")"
          else
            s!"(iteV {boxSrc r x} (fun _ => " ++ genK gi sc fuel (d1 + 1) ce t bc ++ ") (fun _ => " ++
              genK gi sc fuel (d1 + 1) ce el bc ++ "))"
        match c with
        | .ret _ => branches c
        | .k _ _ =>
          let rr := joinRep (repOf gi sc ce.locals fuel t) (repOf gi sc ce.locals fuel el)
          let bc := Cont.k (fun _ xb rb => s!"(pure ({if rb == rr then xb else boxSrc rb xb} : {rr.ty}))") rr.ty
          bindOrRet (branches bc) rr d1 c) c.rt)
    | .perform op a =>
      genK gi sc fuel d ce a (.k (fun d1 x r => bindOrRet s!"(performV {op.quote} {boxSrc r x})" none d1 c) c.rt)
    | .fail m => s!"(failV {m.quote})"
/-- Arguments left to right; `acc` holds the values so far, reversed. -/
def genArgs (gi : GenInfo) (sc : SelfCtx) (rt : String) : Nat → Nat → CEnv →
    List IRExpr → List (String × Rep) → (Nat → List (String × Rep) → String) → String
  | _, d, _, [], acc, k => k d acc.reverse
  | 0, _, _, _ :: _, _, _ => "(stuckV \"generator fuel\")"
  | fuel + 1, d, ce, a :: as, acc, k =>
    genK gi sc fuel d ce a (.k (fun d1 x r => genArgs gi sc rt fuel d1 ce as ((x, r) :: acc) k) rt)
/-- Apply the closure value `xf` to the remaining spine arguments, one at a time. -/
def genApply (gi : GenInfo) (sc : SelfCtx) : Nat → Nat → CEnv → String →
    List IRExpr → Cont → String
  | _, d, _, xf, [], c => c.apply d xf none
  | 0, _, _, _, _ :: _, _ => "(stuckV \"generator fuel\")"
  | fuel + 1, d, ce, xf, a :: as, c =>
    genK gi sc fuel d ce a (.k (fun d1 xa ra =>
      let call := s!"(apply {xf} {boxSrc ra xa})"
      match as with
      | [] => bindOrRet call none d1 c
      | _ => bindOrRet call none d1 (.k (fun d2 xf' _ => genApply gi sc fuel d2 ce xf' as c) c.rt)) c.rt)
/-- `case` alternatives `| tag, fields => body`. -/
def genAlts (gi : GenInfo) (sc : SelfCtx) :
    Nat → Nat → Option Ty → Nat → CEnv → Nat → List IRExpr → Cont → Bool → String
  | _, _, _, _, _, _, [], _, _ => ""
  | 0, _, _, _, _, _, _ :: _, _, _ => ""
  | fuel + 1, m, sadt, d, ce, i, a :: as, c, static =>
    let arm :=
      match altShape gi sadt m i with
      | some (n, fadts) =>
        if !static then "" else
        let fields := names s!"c{d}_" n
        let ce' := { ce with locals := fields.reverse.map (·, none) ++ ce.locals,
                             adts := fadts.reverse ++ ce.adts }
        let pat := if n ≤ 4 then s!".c{n} {i} _" ++ String.join (fields.map (" " ++ ·))
          else s!".cn {i} _ #[{", ".intercalate fields}]"
        s!" | {pat} => (" ++ genK gi sc fuel (d + 1) ce' a c ++ ")"
      | none =>
        if static then "" else
        s!" | {i}, _ => (let e{d} : List NV := fs{d}.reverse ++ {ce.capture}; " ++
          genK gi sc fuel (d + 1) ⟨[], s!"e{d}", []⟩ a c ++ ")"
    arm ++ genAlts gi sc fuel m sadt d ce (i + 1) as c static
end

/-! ## Whole programs -/

def header (name : String) (params : String) (res : Rep := none) (mon : String := "RtM") : String :=
  s!"partial def {name} {params} : {mon} {res.ty} :=\n  "

def genFun (gi : GenInfo) (i : Nat) (f : IRFun) : String :=
  header s!"f{i}" "(self : NV) (cenv : List NV) (arg : NV)" ++
  (match gi.lastOf.getD i none with
   | some (g, k) =>
     -- `cenv` is `[x<k-2>, self<k-2>, ..., x0, self0]` (the chain's closures capture it whole)
     let (ps, res) := gi.sig g
     let (terms, wrap) := passArgs ((names "y" (k - 1) ++ ["arg"]).map (·, none)) ps 0
     let call := gi.callG (.clo i) g ("(" ++ " ".intercalate (s!"G{g}" :: terms) ++ ")")
     let fwd := wrap (bindOrRet call res 0 (.ret none))
     if k == 1 then fwd
     else
       let pat := (List.range (k - 1)).reverse.flatMap fun j => [s!"y{j}", s!"z{j}"]
       s!"(match cenv with | [{", ".intercalate pat}] => {fwd} | _ => stuckV \"closure environment\")"
   | none => genK gi (.clo i) (irFuel f.body) 0 ⟨[("arg", none), ("self", none)], "cenv", []⟩ f.body (.ret none)) ++ "\n"

/-- `G<g>`: the uncurried body of a known function. -/
def genDirect (prog : IRProgram) (gi : GenInfo) (g : Nat) : String :=
  match gi.chains.getD g [] with
  | [] => ""
  | chain =>
    let k := chain.length
    let (ps, res) := gi.sig g
    let pr (j : Nat) : Rep := ps[j]?.getD none
    let selfs := (List.range k).zip chain |>.map fun (j, f) =>
      let env := (List.range j).reverse.flatMap fun m => [boxSrc (pr m) s!"x{m}", s!"s{m}"]
      s!"let s{j} : NV := nclo {f} [{", ".intercalate env}]; "
    let locals := (List.range k).reverse.flatMap fun j => [(s!"x{j}", pr j), (s!"s{j}", none)]
    let pa := (gi.sigAdts.getD g ([], none)).1
    let adts := (List.range k).reverse.flatMap fun j => [(pa[j]?).getD none, none]
    let body := match chain.getLast? >>= (prog.funs[·]?) with
      | some fn => fn.body
      | none => .fail "missing function"
    let code := genK gi (.glob g k) (irFuel body) 0 ⟨locals, "[]", adts⟩ body (.ret res)
    -- the chain's closures are built only when the body refers to one (WG-6262: building all of
    -- them on every call was the dominant allocation of a direct call); `s<j>` captures `s<m>`,
    -- m < j, so the closures up to the highest referenced one are built
    let toks : List String := (code.split (fun c => !(c.isAlphanum || c == '_'))).toList.map (·.toString)
    let used := (List.range k).filter fun j => toks.contains s!"s{j}"
    let needed := used.foldl (fun n j => max n (j + 1)) 0
    s!"/-- {(prog.globals[g]?.map (·.name)).getD ""} (direct) -/\n" ++
    header s!"G{g}" (" ".intercalate ((List.range k).map fun j => s!"(x{j} : {(pr j).ty})")) res
      (gi.monad (.glob g k)) ++
      "(" ++ String.join (selfs.take needed) ++ code ++ ")\n"

def genGlobal (gi : GenInfo) (i : Nat) (g : IRGlobal) : String :=
  s!"/-- {g.name} -/\n" ++ header s!"g{i}" "(_ : Unit)" ++
    genK gi .none (irFuel g.body) 0 ⟨[], "[]", []⟩ g.body (.ret none) ++ "\n"

def genIndexed {α : Type} (f : Nat → α → String) : Nat → List α → List String
  | _, [] => []
  | i, x :: xs => f i x :: genIndexed f (i + 1) xs

def genApplyFn (nf : Nat) : String :=
  "partial def apply (fv : NV) (a : NV) : RtM NV :=\n  match fv with\n  | .clo i env =>\n    (match i with\n" ++
    String.join ((List.range nf).map fun i => s!"     | {i} => f{i} fv env a\n") ++
    "     | _ => stuckV \"unknown function\")\n  | _ => stuckV \"application of a non-function\"\n"

/-- Effects reachable from code of `G<g>` (chain of `k`) without a call: a `perform`, a
call through a closure (`apply`), the evaluation of a value global; and the direct
functions it calls.  `names` mirrors `genK`'s local names (only `s<j>` matters).
Mirrors `genK`. -/
def effE (gi : GenInfo) (g k : Nat) : Nat → CEnv → IRExpr → Bool × List Nat
  | 0, _, _ => (true, [])
  | fuel + 1, names, e =>
    let ors (rs : List (Bool × List Nat)) : Bool × List Nat :=
      (rs.any (·.1), rs.flatMap (·.2))
    match e with
    | .var _ | .lit _ | .mkClo _ | .fail _ => (false, [])
    | .app _ _ =>
      let (h, args) := irSpine e
      let ra := ors (args.map (effE gi g k fuel names))
      match directCall gi (.glob g k) names h args.length with
      | some (_, kk, _, _, callee) =>
        (ra.1 || args.length > kk, ra.2 ++ callee.toList)
      | none => (true, ra.2)
    | .letE v b => ors [effE gi g k fuel names v,
        effE gi g k fuel { names with locals := ("_", none) :: names.locals,
                                      adts := exprAdt gi (.glob g k) names fuel v :: names.adts } b]
    | .global g' => (gi.arity g' == 0, [])
    | .con _ _ args => if (constValue e).isSome then (false, []) else ors (args.map (effE gi g k fuel names))
    | .case s alts =>
      let m := alts.length
      let sadt := exprAdt gi (.glob g k) names fuel s
      let ra := (List.range m).zip alts |>.map fun (i, a) =>
        match altShape gi sadt m i with
        | some (n, fadts) =>
          let ce' : CEnv := ⟨List.replicate n ("_", none) ++ names.locals, "", fadts.reverse ++ names.adts⟩
          effE gi g k fuel ce' a
        | none => effE gi g k fuel ⟨[], "", []⟩ a
      ors (effE gi g k fuel names s :: ra)
    -- array primitives may call a function (`fold`/`map`) through the dispatcher: the runtime monad
    | .prim p args => if p.arrOp?.isSome then (true, (ors (args.map (effE gi g k fuel names))).2)
        else ors (args.map (effE gi g k fuel names))
    | .ite c t el => ors [effE gi g k fuel names c, effE gi g k fuel names t, effE gi g k fuel names el]
    | .perform _ _ => (true, [])

/-- Which direct functions reach no effect: the greatest set closed under "no effect of its
own and only calls into the set" (iterated to a fixpoint, at most once per function). -/
def pureFunctions (prog : IRProgram) (gi : GenInfo) : Array Bool :=
  let own := (Array.range gi.chains.size).map fun g =>
    let chain := gi.chains.getD g []
    match chain.getLast? >>= (prog.funs[·]?) with
    | some fn =>
      let k := chain.length
      let locals := (List.range k).reverse.flatMap fun j => [(s!"x{j}", (none : Rep)), (s!"s{j}", none)]
      let pa := (gi.sigAdts.getD g ([], none)).1
      let adts := (List.range k).reverse.flatMap fun j => [(pa[j]?).getD none, none]
      some (effE gi g k (irFuel fn.body) ⟨locals, "", adts⟩ fn.body)
    | none => none
  let init := own.map fun o => match o with
    | some (eff, _) => !eff
    | none => false
  let step (p : Array Bool) : Array Bool :=
    (Array.range p.size).map fun g =>
      p.getD g false && match own.getD g none with
        | some (_, callees) => callees.all (p.getD · false)
        | none => false
  (List.range (gi.chains.size + 1)).foldl (fun p _ => step p) init

/-- **The Lean projection of an IR program.**  Deterministic: a function of the program
and the manifest only.  The module lifts the elaborator's heartbeat limit
(`maxHeartbeats 0`): its size grows with the program, and every definition is checked
by the kernel regardless.

With `input := true` the entry evaluates to a function and the program reads its argument at
start (`NoemaShell.Rt.runMainInput`): the first line of standard input is the hex text of a data
value's compact canonical encoding (`Noema.DataVal.encode`), supplied by the shell.  The input is
therefore not part of the generated module, and the module (and its build) does not depend on it. -/
def genLean (prog : IRProgram) (m : AuthorityManifest) (tys : GenTypes := {}) (input : Bool := false) : String :=
  let gi0 := GenInfo.of prog tys
  let gi := { gi0 with pureG := pureFunctions prog gi0 }
  let eff := m.authority
  "-- Generated by Noema.Backend.genLean.  Do not edit.\n" ++
  "import NoemaShell.Rt\n" ++
  "import Std.Data.HashMap\n" ++
  "import NoemaShell.Telemetry\n" ++
  "set_option linter.unusedVariables false\n" ++
  "set_option maxRecDepth 100000\n" ++
  "set_option maxHeartbeats 0\n" ++
  "open Noema Noema.Compile NoemaShell.Rt\n\n" ++
  "namespace NoemaGen\n\n" ++
  "def authority : Noema.Authority.EffectiveAuthority :=\n" ++
  s!"  ⟨{policySrc eff.requested},\n   {policySrc eff.permitted},\n   {policySrc eff.granted}⟩\n\n" ++
  s!"def manifestJson : String := {m.render.quote}\n\n" ++
  "/-- The type table: a constructor value carries the index of its type here, not the string. -/\n" ++
  s!"def tyTab : Array TypeId := #[{", ".intercalate (gi.tys.toList.map String.quote)}]\n\n" ++
  "def tyIdx : Std.HashMap TypeId Nat := NoemaShell.Rt.tyIndex tyTab\n\n" ++
  "mutual\n" ++
  genApplyFn prog.funs.length ++
  String.join (genIndexed (genFun gi) 0 prog.funs) ++
  String.join ((List.range gi.ng).map (genDirect prog gi)) ++
  String.join (genIndexed (genGlobal gi) 0 prog.globals) ++
  header "entry" "(_ : Unit)" ++ genK gi .none (irFuel prog.entry) 0 ⟨[], "[]", []⟩ prog.entry (.ret none) ++ "\n" ++
  "end\n\nend NoemaGen\n\n" ++
  "def main (args : List String) : IO UInt32 :=\n" ++
  "  NoemaShell.Telemetry.withSwitch args fun args => NoemaShell.Telemetry.span \"program.run\"\n" ++
  (if input then
    "    (NoemaShell.Rt.runMainInput NoemaGen.authority NoemaGen.tyTab NoemaGen.tyIdx NoemaGen.manifestJson args NoemaGen.entry NoemaGen.apply)\n"
  else
    "    (NoemaShell.Rt.runMain NoemaGen.authority NoemaGen.tyTab NoemaGen.manifestJson args NoemaGen.entry)\n")

mutual
/-- Algebraic type ids a kernel type mentions. -/
def adtsOf : Ty → List TypeId
  | .array e => adtsOf e
  | .arrow a _ b => adtsOf a ++ adtsOf b
  | .adt t args => t :: adtsOfs args
  | _ => []
def adtsOfs : List Ty → List TypeId
  | [] => []
  | t :: ts => adtsOf t ++ adtsOfs ts
end

/-- The types reachable from `todo` through constructor fields (`acc`: those already visited). -/
def reachTypes (s : Snapshot) : Nat → List TypeId → List TypeId → List TypeId
  | 0, _, acc => acc
  | _ + 1, [], acc => acc
  | n + 1, t :: todo, acc =>
    if acc.contains t then reachTypes s n todo acc
    else match s.toProgram.type? t with
      | some td => reachTypes s n (todo ++ td.ctors.flatMap (fun c => c.fields.flatMap adtsOf)) (t :: acc)
      | none => reachTypes s n todo (t :: acc)

/-- Kernel facts of a lowered program from the (type-checked) snapshot it was lowered from:
`genLean`'s known functions take and return native scalars where the definitions' types
say so, and `case` alternatives bind fields as locals where constructor counts decide the
arity.  `roots` are kernel types of run-time data that the program does not construct (the
entry's input, WG-6261): their declarations, and those of the types their fields reach, are
included, so no `case` on such a value falls back to the arity of another type's constructor
with the same tag (WG-6262: that fallback made `missing case alternative` on the input). -/
def snapshotTypes (s : Snapshot) (prog : IRProgram) (roots : List Ty := []) : GenTypes :=
  let built := (prog.funs.flatMap (fun f => conSitesE f.body) ++
    prog.globals.flatMap (fun g => conSitesE g.body) ++ conSitesE prog.entry).map (·.1)
  let tids := reachTypes s (4 * (built.length + roots.length) + 1024) (built ++ roots.flatMap adtsOf) []
    |>.eraseDups
  { globals := prog.globals.map fun g => (s.toProgram.def? g.name).map (·.ty)
    ctors := tids.filterMap fun t => (s.toProgram.type? t).map fun td => (t, td.ctors.map (·.fields)) }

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
backend does not support: calls of foreign functions.  Every other primitive runs
either natively (`Prim.native?`, agreeing with `Prim.eval` by `Native.sound`) or through
`Prim.eval` (`primV`), so it computes exactly the reference semantics. -/
def genLeanChecked (prog : IRProgram) (m : AuthorityManifest) (tys : GenTypes := {}) (input : Bool := false) :
    Except String String :=
  match foreignCalls prog with
  | [] => .ok (genLean prog m tys input)
  | id :: _ => .error s!"unsupported in the native backend: foreign call '{id}'"

/-! ## Sample (checked at build time) -/

/-- `(fn x => x + 1) 41` with one global `k = 1`. -/
def genSample : IRProgram where
  funs := [⟨.prim .intAdd [.var 0, .global 0]⟩]
  globals := [⟨"k", .lit (.int 1)⟩]
  entry := .app (.mkClo 0) (.lit (.int 41))

def hasSub (s t : String) : Bool := (s.splitOn t).length > 1

#guard hasSub (genLean genSample defaultManifest)
  "match arg, v0 with | (.lit (.int u1_0)), (.lit (.int u1_1)) => (k1 (Noema.Backend.Sc.intAdd u1_0 u1_1))"
#guard hasSub (genLean genSample defaultManifest)
  "partial def g0 (_ : Unit) : RtM NV :=
  (pure (nlit (Noema.Lit.int (1 : Int))))"
#guard hasSub (genLean genSample defaultManifest)
  "partial def entry (_ : Unit) : RtM NV :=
  (apply (nclo 0 ([])) (nlit (Noema.Lit.int (41 : Int))))"
#guard hasSub (genLean genSample defaultManifest) "set_option maxHeartbeats 0
"
#guard genLean genSample defaultManifest == genLean genSample defaultManifest
#guard hasSub (genLean genSample defaultManifest (input := true))
  "(NoemaShell.Rt.runMainInput NoemaGen.authority NoemaGen.tyTab NoemaGen.tyIdx NoemaGen.manifestJson args NoemaGen.entry NoemaGen.apply)\n"

/-- Known functions: `add2 = fn a => fn b => a + b` (a chain of two closures) and a
tail-recursive `count = fn n => if n <= 0 then 0 else count (n - 1)`; entry
`add2 (count 5) 2`. -/
def genSampleDirect : IRProgram where
  funs := [⟨.mkClo 1⟩, ⟨.prim .intAdd [.var 2, .var 0]⟩,
    ⟨.ite (.prim .intLe [.var 0, .lit (.int 0)]) (.lit (.int 0))
      (.app (.var 1) (.prim .intSub [.var 0, .lit (.int 1)]))⟩]
  globals := [⟨"add2", .mkClo 0⟩, ⟨"count", .mkClo 2⟩]
  entry := .app (.app (.global 0) (.app (.global 1) (.lit (.int 5)))) (.lit (.int 2))

-- direct, uncurried calls; no closure and no `apply` on the known path
#guard hasSub (genLean genSampleDirect defaultManifest)
  "partial def entry (_ : Unit) : RtM NV :=
  (bindV (liftP (G1 (nlit (Noema.Lit.int (5 : Int))))) (fun (v0 : NV) => (liftP (G0 v0 (nlit (Noema.Lit.int (2 : Int)))))))"
#guard hasSub (genLean genSampleDirect defaultManifest) "partial def G0 (x0 : NV) (x1 : NV) : PM NV :="
-- the closure path forwards to the direct function
#guard hasSub (genLean genSampleDirect defaultManifest) "(match cenv with | [y0, z0] => (liftP (G0 y0 arg)) | _ =>"
-- the self call in tail position is a direct tail call (no bind after it)
#guard hasSub (genLean genSampleDirect defaultManifest) "(G1 (nlit (Noema.Lit.int v"
#guard hasSub (genLean genSampleDirect defaultManifest) "(if v"

/-- `genSampleDirect` with its kernel types: the known functions take and return `Int`. -/
def genSampleTys : GenTypes := { globals := [some (Ty.fn2 .int .int .int), some (Ty.fn1 .int .int)] }

#guard hasSub (genLean genSampleDirect defaultManifest genSampleTys) "partial def G1 (x0 : Int) : PM Int :="
#guard hasSub (genLean genSampleDirect defaultManifest genSampleTys) "partial def G0 (x0 : Int) (x1 : Int) : PM Int :="
-- the native result of `count` flows into `add2` unboxed
#guard hasSub (genLean genSampleDirect defaultManifest genSampleTys)
  "(bindV (liftP (G1 (5 : Int))) (fun (v0 : Int) => (bindV (liftP (G0 v0 (2 : Int)))"

/-- A known function that performs an effect runs in `RtM`; one that only calls pure known
functions runs in `PM`. -/
def genSampleEff : IRProgram where
  funs := [⟨.perform "host.console.write" (.var 0)⟩, ⟨.app (.global 0) (.var 0)⟩, ⟨.app (.global 3) (.var 0)⟩,
    ⟨.var 0⟩]
  globals := [⟨"say", .mkClo 0⟩, ⟨"say2", .mkClo 1⟩, ⟨"idc", .mkClo 2⟩, ⟨"id", .mkClo 3⟩]
  entry := .app (.global 1) (.lit (.str "x"))

#guard hasSub (genLean genSampleEff defaultManifest) "partial def G0 (x0 : NV) : RtM NV :="
#guard hasSub (genLean genSampleEff defaultManifest) "partial def G1 (x0 : NV) : RtM NV :="
#guard hasSub (genLean genSampleEff defaultManifest) "partial def G2 (x0 : NV) : PM NV :="
#guard hasSub (genLean genSampleEff defaultManifest) "partial def G3 (x0 : NV) : PM NV :="


/-- A constructor of a declared type, and a `case` on it: numeric tag and type id (an index into
the type table), no type string, the field bound as a local, and a dynamic path only as the
fallback for a value of another shape. -/
def genSampleCon : IRProgram where
  funs := []
  globals := []
  entry := .case (.con "T" 0 [.lit (.int 7)]) [.var 0, .lit (.int 0)]

def genSampleConTys : GenTypes := { ctors := [("T", [[.int], []])] }

#guard hasSub (genLean genSampleCon defaultManifest genSampleConTys) "def tyTab : Array TypeId := #[\"T\"]"
#guard hasSub (genLean genSampleCon defaultManifest genSampleConTys)
  "(match (NV.c1 0 0 (nlit (Noema.Lit.int (7 : Int)))) with | .c1 0 _ c0_0 => ((pure c0_0)) | .c0 1 _ =>"
#guard !hasSub (genLean genSampleCon defaultManifest genSampleConTys) "ncon"
#guard !hasSub (genLean genSampleCon defaultManifest genSampleConTys) "List NV := fs"

-- without the declaration the arity is unknown: the alternatives take the dynamic path
#guard hasSub (genLean genSampleCon defaultManifest) "List NV := fs0.reverse"

-- a polymorphic result type is instantiated from the argument types: a `List S` argument of
-- `List a -> Option a` gives `Option S`, whose `some` field is an `S`
#guard Ty.fmt (instResult [.adt "L" [.tvar 0]] (.adt "O" [.tvar 0]) [some (.adt "L" [.adt "S" []])]) == "O[S[]]"
#guard Ty.fmt (instResult [.adt "L" [.tvar 0]] (.adt "O" [.tvar 0]) [none]) == "O[unit]"

end Noema.Backend
