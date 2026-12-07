import Codegen.C
import Codegen.Backend.Ir
/-!
# `Codegen.Backend.Lower`: Noema IR to `Codegen.Code`, and the C text of a program (WG-6274, WG-6448)

Target-neutral in what it produces (`Codegen.Module`) and written in the ingest subset, so the
backend itself runs on the reference machine and its output is the input of the bootstrap fixpoint.
Only the runtime names it calls are C-specific (`nrt_*`, `runtime/noema_rt.c`); a TypeScript or
Rust printer would need a runtime of the same names.

## The lowering (WG-6448)

* Every value is a pointer `uint8_t *` to a runtime object (`runtime/noema_rt.c` defines the
  object kinds).  There is no run-time environment: the environment of the IR machine is known
  statically at every point (the field count of every `case` alternative comes with the program,
  from the scrutinee's type), so every IR variable is a C local, a field read of one, or a value a
  closure captured.
* A closure holds exactly the values its body reads (`clo f` copies them into the closure; the body
  loads them from `self` on entry).
* A global that is a chain of `n` lambdas (`g = fun a0 ... a(n-1) => body`) has a direct entry
  `fd<f>(a0, ..., a(n-1), self)`: a call of the global with at least `n` arguments is a direct C call
  that allocates no closure.  A self call in tail position is a jump to the start of the function.
* Applications of an unknown function go through `nrt_apply1 .. nrt_apply4`, which call a closure
  whose arity matches directly.  Arguments after the first are evaluated before the call only when
  evaluating them cannot fail or perform an effect (`aSimple`), so the order of effects is the IR
  machine's.
* `cas` is a structured `sw` on the object's tag; each arm reads the fields its body uses.  `ifx` is a
  structured `ite`.
* Primitives, effects and failures are runtime calls.  A runtime call never returns when it
  fails or gets stuck: the process prints the outcome and exits.

## Output

`emitC` renders the whole translation unit (the printer's prelude, then the program).  The
driver writes the runtime before it.
-/
namespace Codegen.Backend

open Codegen

/-! ## Small helpers -/

def vx (x : String) : Ex := Ex.var x

def u64 (n : Nat) : Ex := Ex.int (Ty.uint 64) n

def callE (f : String) (args : List Ex) : Ex := Ex.call f args

def listLen {α : Type} : List α → Nat
  | [] => 0
  | _ :: xs => listLen xs + 1

def natsEx : List Nat → List Ex
  | [] => []
  | n :: ns => u64 n :: natsEx ns

def namesEx : List String → List Ex
  | [] => []
  | x :: xs => vx x :: namesEx xs

def revSts : List St → List St → List St
  | [], acc => acc
  | s :: ss, acc => revSts ss (s :: acc)

def revDecls : List Decl → List Decl → List Decl
  | [], acc => acc
  | d :: ds, acc => revDecls ds (d :: acc)

def byteCount {α : Type} : List α → Nat := listLen

def appendL {α : Type} : List α → List α → List α
  | [], ys => ys
  | x :: xs, ys => x :: appendL xs ys

def nthS : List String → Nat → String
  | [], _ => ""
  | x :: _, 0 => x
  | _ :: xs, k + 1 => nthS xs k

def memNat : Nat → List Nat → Bool
  | _, [] => false
  | x, y :: ys => if x = y then true else memNat x ys

/-! ## Sets of environment slots (sorted lists of distinct numbers) -/

/-- Insert into a sorted set. -/
def insertSet (x : Nat) : List Nat → List Nat
  | [] => [x]
  | y :: ys => if x = y then y :: ys else if x < y then x :: y :: ys else y :: insertSet x ys

/-- Sorted union by merging (`fuel` is the sum of the lengths). -/
def mergeSetF : Nat → List Nat → List Nat → List Nat
  | 0, xs, ys => appendL xs ys
  | _ + 1, [], ys => ys
  | _ + 1, xs, [] => xs
  | fuel + 1, x :: xs, y :: ys =>
    if x = y then x :: mergeSetF fuel xs ys
    else if x < y then x :: mergeSetF fuel xs (y :: ys)
    else y :: mergeSetF fuel (x :: xs) ys

def unionSet (xs ys : List Nat) : List Nat := mergeSetF (listLen xs + listLen ys) xs ys

/-- Slot `j + k` of an environment extended by `k` entries is slot `j` of the one it extends. -/
def shiftDown (k : Nat) : List Nat → List Nat
  | [] => []
  | x :: xs => if x < k then shiftDown k xs else (x - k) :: shiftDown k xs

/-- The slots of the extended environment: slot `j` of the base is slot `j + k` of it. -/
def shiftUp (k : Nat) : List Nat → List Nat
  | [] => []
  | x :: xs => (x + k) :: shiftUp k xs

/-! ## Annotated expressions

Every node carries the set of environment slots it reads (`nd`, relative to its own environment).  A
closure reads the slots its function body reads from its captured values (everything above its own
argument and itself). -/

inductive AE where
  | vr : List Nat → Nat → AE
  | lt : XLit → AE
  | clo : List Nat → Nat → AE
  | app : List Nat → AE → AE → AE
  | letb : List Nat → AE → AE → AE
  | glob : Nat → AE
  | con : List Nat → List Nat → Nat → List AE → AE
  | cas : List Nat → AE → List Nat → List AE → AE
  | prm : List Nat → String → List Nat → List AE → AE
  | ifx : List Nat → AE → AE → AE → AE
  | perf : List Nat → List Nat → AE → AE
  | fl : List Nat → AE
  | inp : AE

def aNd : AE → List Nat
  | AE.vr n _ => n
  | AE.lt _ => []
  | AE.clo n _ => n
  | AE.app n _ _ => n
  | AE.letb n _ _ => n
  | AE.glob _ => []
  | AE.con n _ _ _ => n
  | AE.cas n _ _ _ => n
  | AE.prm n _ _ _ => n
  | AE.ifx n _ _ _ => n
  | AE.perf n _ _ => n
  | AE.fl _ => []
  | AE.inp => []

def ndList : List AE → List Nat
  | [] => []
  | e :: es => unionSet (aNd e) (ndList es)

/-- The slots the alternatives read of the environment outside them (`ar[k]` fields bound by `k`). -/
def ndAlts : List Nat → List AE → List Nat
  | [], _ => []
  | _ :: _, [] => []
  | a :: as, e :: es => unionSet (shiftDown a (aNd e)) (ndAlts as es)

mutual
def annE (fm : Array (List Nat)) : XExpr → AE
  | XExpr.vr i => AE.vr [i] i
  | XExpr.lt l => AE.lt l
  | XExpr.clo f => AE.clo (shiftDown 2 (fm.getD f [])) f
  | XExpr.app f a =>
    let f1 := annE fm f
    let a1 := annE fm a
    AE.app (unionSet (aNd f1) (aNd a1)) f1 a1
  | XExpr.letb v b =>
    let v1 := annE fm v
    let b1 := annE fm b
    AE.letb (unionSet (aNd v1) (shiftDown 1 (aNd b1))) v1 b1
  | XExpr.glob k => AE.glob k
  | XExpr.con tn t args =>
    let as := annList fm args
    AE.con (ndList as) tn t as
  | XExpr.cas s ar alts =>
    let s1 := annE fm s
    let as := annList fm alts
    AE.cas (unionSet (aNd s1) (ndAlts ar as)) s1 ar as
  | XExpr.prm n ns args =>
    let as := annList fm args
    AE.prm (ndList as) n ns as
  | XExpr.ifx c t e =>
    let c1 := annE fm c
    let t1 := annE fm t
    let e1 := annE fm e
    AE.ifx (unionSet (aNd c1) (unionSet (aNd t1) (aNd e1))) c1 t1 e1
  | XExpr.perf op a =>
    let a1 := annE fm a
    AE.perf (aNd a1) op a1
  | XExpr.fl m => AE.fl m
  | XExpr.inp => AE.inp

def annList (fm : Array (List Nat)) : List XExpr → List AE
  | [] => []
  | e :: es => annE fm e :: annList fm es
end

/-- The annotated bodies of the function table, in order (a closure refers to earlier functions only),
and what each reads of its environment. -/
def annFuns (fm0 : Array (List Nat)) : List XExpr → Array AE → Array (List Nat) → Prod (Array AE) (Array (List Nat))
  | [], bs, fm => Prod.mk bs fm
  | f :: fs, bs, fm =>
    let b := annE fm f
    annFuns fm0 fs (bs.push b) (fm.push (aNd b))

def annGlobals (fm : Array (List Nat)) : List XExpr → List AE
  | [] => []
  | e :: es => annE fm e :: annGlobals fm es

/-! ## Program information

For every function: the length of the chain of lambdas that starts at it (`chn`) and the last function
of that chain (`lst`); for every global: its arity as a direct-call target (0 for a constant) and the
function it starts at; for every function: 1 + the global it is the direct entry of, if any. -/

def aloArr (a : Array AE) (i : Nat) : AE := a.getD i AE.inp

/-- The function a closure expression makes, or a number no function has (`2^62`) for anything else. -/
def cloTarget : AE → Nat
  | AE.vr _ _ => 4611686018427387904
  | AE.lt _ => 4611686018427387904
  | AE.clo _ f => f
  | AE.app _ _ _ => 4611686018427387904
  | AE.letb _ _ _ => 4611686018427387904
  | AE.glob _ => 4611686018427387904
  | AE.con _ _ _ _ => 4611686018427387904
  | AE.cas _ _ _ _ => 4611686018427387904
  | AE.prm _ _ _ _ => 4611686018427387904
  | AE.ifx _ _ _ _ => 4611686018427387904
  | AE.perf _ _ _ => 4611686018427387904
  | AE.fl _ => 4611686018427387904
  | AE.inp => 4611686018427387904

/-- 1 + the global an expression is, or 0. -/
def globOf : AE → Nat
  | AE.vr _ _ => 0
  | AE.lt _ => 0
  | AE.clo _ _ => 0
  | AE.app _ _ _ => 0
  | AE.letb _ _ _ => 0
  | AE.glob k => k + 1
  | AE.con _ _ _ _ => 0
  | AE.cas _ _ _ _ => 0
  | AE.prm _ _ _ _ => 0
  | AE.ifx _ _ _ _ => 0
  | AE.perf _ _ _ => 0
  | AE.fl _ => 0
  | AE.inp => 0

def chainOf (fns : Array AE) (f : Nat) (chn lst : Array Nat) : Prod (Array Nat) (Array Nat) :=
    if f < fns.size then
      let g := cloTarget (aloArr fns f)
      if g < f then chainOf fns (f + 1) (chn.push (chn.getD g 1 + 1)) (lst.push (lst.getD g g))
      else chainOf fns (f + 1) (chn.push 1) (lst.push f)
    else Prod.mk chn lst
termination_by fns.size - f

/-- Whether no slot of `fm` is odd and below `2 * (m - 1)` (the closures of the chain's other levels),
nor `2 * m` or above (a capture): the chain can be entered directly. -/
def fusableSlots (m : Nat) : List Nat → Bool
  | [] => true
  | x :: xs =>
    if x < 2 * m then (if x % 2 = 1 && x + 1 < 2 * m then false else fusableSlots m xs) else false

/-- The direct-call arity of the global whose body is `e`: the chain length when it can be entered
directly, else 1; 0 when the body is not a closure. -/
def globalArity (chn lst : Array Nat) (fm : Array (List Nat)) (e : AE) : Nat :=
  let f := cloTarget e
  if f < 4611686018427387904 then
    let m := chn.getD f 1
    let l := lst.getD f f
    if m ≥ 2 && fusableSlots m (fm.getD l []) then m else 1
  else 0

def globalFun (e : AE) : Nat :=
  let f := cloTarget e
  if f < 4611686018427387904 then f else 0

structure PIx where
  fns : Array AE
  fm : Array (List Nat)
  gar : Array Nat
  gfn : Array Nat
  /-- 1 + `k` when the function is the generic entry of global `k` whose arity is 1 -/
  fhd : Array Nat
  lst : Array Nat
  /-- 1 + `k` when the function is the last of the fused chain of global `k` (arity at least 2) -/
  wrp : Array Nat
  /-- 1 + the least global of the tail-call cycle the global belongs to (0: none, or only itself) -/
  sid : Array Nat
  /-- the position of the global among the members of its cycle -/
  sidx : Array Nat
  pre : String

def pxGar (p : PIx) (k : Nat) : Nat := p.gar.getD k 0
def pxGfn (p : PIx) (k : Nat) : Nat := p.gfn.getD k 0
def pxSid (p : PIx) (k : Nat) : Nat := p.sid.getD k 0
def pxSidx (p : PIx) (k : Nat) : Nat := p.sidx.getD k 0

def mkGlobals (chn lst : Array Nat) (fm : Array (List Nat)) : List AE → Array Nat → Array Nat →
    Prod (Array Nat) (Array Nat)
  | [], gar, gfn => Prod.mk gar gfn
  | g :: rest, gar, gfn => mkGlobals chn lst fm rest (gar.push (globalArity chn lst fm g)) (gfn.push (globalFun g))

/-- The markers `fhd` and `wrp` of the global functions from `k` on. -/
def markFuns (gar gfn lst : Array Nat) (k : Nat) (fhd wrp : Array Nat) : Prod (Array Nat) (Array Nat) :=
  if k < gar.size then
    let a := gar.getD k 0
    if a = 1 then markFuns gar gfn lst (k + 1) (fhd.setIfInBounds (gfn.getD k 0) (k + 1)) wrp
    else if a ≥ 2 then
      let f0 := gfn.getD k 0
      markFuns gar gfn lst (k + 1) fhd (wrp.setIfInBounds (lst.getD f0 f0) (k + 1))
    else markFuns gar gfn lst (k + 1) fhd wrp
  else Prod.mk fhd wrp
termination_by gar.size - k

/-! ## The generator state -/

/-- Fresh-name counter, temporaries and slots of the current function, data declarations of the
whole program, the statements of the current block (last first) and whether the function loops. -/
inductive GS where
  | mk : Nat → List Var → List Slot → List Decl → List St → Bool → GS

def gsOut : GS → List St
  | GS.mk _ _ _ _ o _ => o

def gsWithOut (g : GS) (o : List St) : GS :=
  match g with
  | GS.mk n l sl d _ lp => GS.mk n l sl d o lp

def emitSt (s : St) (g : GS) : GS :=
  match g with
  | GS.mk n l sl d o lp => GS.mk n l sl d (s :: o) lp

def addSlot (s : Slot) (g : GS) : GS :=
  match g with
  | GS.mk n l sl d o lp => GS.mk n l (s :: sl) d o lp

def addData (d : Decl) (g : GS) : GS :=
  match g with
  | GS.mk n l sl ds o lp => GS.mk n l sl (d :: ds) o lp

def setLoop (g : GS) : GS :=
  match g with
  | GS.mk n l sl d o _ => GS.mk n l sl d o true

def gsLoop : GS → Bool
  | GS.mk _ _ _ _ _ lp => lp

/-- A fresh name with `pfx`, not yet a variable. -/
def freshN (pfx : String) (pre : String) (g : GS) : Prod String GS :=
  match g with
  | GS.mk n l sl d o lp => Prod.mk (String.append pre (String.append pfx (Nat.repr n))) (GS.mk (n + 1) l sl d o lp)

/-- A fresh pointer-typed temporary. -/
def fresh (pfx : String) (pre : String) (g : GS) : Prod String GS :=
  match g with
  | GS.mk n l sl d o lp =>
    let name := String.append pre (String.append pfx (Nat.repr n))
    Prod.mk name (GS.mk (n + 1) (Var.mk name Ty.ptr :: l) sl d o lp)

/-- A read-only data object holding `bs` and a terminating zero byte. -/
def dataFor (bs : List Nat) (pre : String) (g : GS) : Prod String GS :=
  let p := freshN "d" pre g
  Prod.mk p.1 (addData (Decl.data p.1 p.1 (appendL bs [0]) 1 false) p.2)

/-- A zeroed, writable word (a cache cell of the generated code). -/
def cellFor (pre : String) (g : GS) : Prod String GS :=
  let p := freshN "k" pre g
  Prod.mk p.1 (addData (Decl.data p.1 p.1 [0, 0, 0, 0, 0, 0, 0, 0] 8 true) p.2)

/-- The stores of `names` into the slot `sl`, at byte offsets 0, 8, 16, ... (typed memory). -/
def storesOf (sl : String) (names : List String) (i : Nat) : List St :=
  match names with
  | [] => []
  | x :: xs =>
    St.store Ty.ptr (Ex.offset (Ex.addr sl) (Ex.int (Ty.sint 64) (8 * i))) (vx x) :: storesOf sl xs (i + 1)

def emitAll : List St → GS → GS
  | [], g => g
  | s :: ss, g => emitAll ss (emitSt s g)

/-! ## Expressions -/

def fnName (pre : String) (f : Nat) : String := String.append pre (String.append "f" (Nat.repr f))
def fdName (pre : String) (f : Nat) : String := String.append pre (String.append "fd" (Nat.repr f))
def gName (pre : String) (k : Nat) : String := String.append pre (String.append "g" (Nat.repr k))
def ccName (pre : String) (f : Nat) : String := String.append pre (String.append "cc" (Nat.repr f))
def gcName (pre : String) (k : Nat) : String := String.append pre (String.append "gc" (Nat.repr k))
def scName (pre : String) (c : Nat) : String := String.append pre (String.append "sc" (Nat.repr c))

/-- The check at the entry of every function that can recurse: the stack depth is a failure, not a crash. -/
def stackCheck : List St := [St.eval (callE "nrt_stack_check" [])]

/-- Primitives that cannot fail, diverge or perform an effect. -/
def totalPrim (n : String) : Bool :=
  n = "intAdd" || n = "intSub" || n = "intMul" || n = "intNeg" || n = "intLt" || n = "intLe" || n = "intEq" ||
  n = "boolNot" || n = "boolAnd" || n = "boolOr" || n = "boolEq" || n = "arrLen" || n = "bytesLen"

mutual
/-- Whether evaluating `e` cannot fail, diverge, or perform an effect (so it may be evaluated
earlier than the IR machine does): variables, literals, closures, constructors of such. -/
def aSimple : AE → Bool
  | AE.vr _ _ => true
  | AE.lt _ => true
  | AE.clo _ _ => true
  | AE.app _ _ _ => false
  | AE.letb _ _ _ => false
  | AE.glob _ => false
  | AE.con _ _ _ args => aSimpleL args
  | AE.cas _ _ _ _ => false
  | AE.prm _ n _ args => totalPrim n && aSimpleL args
  | AE.ifx _ _ _ _ => false
  | AE.perf _ _ _ => false
  | AE.fl _ => false
  | AE.inp => false
def aSimpleL : List AE → Bool
  | [] => true
  | e :: es => aSimple e && aSimpleL es
end

/-- The spine of an application: its head and its arguments, in order. -/
def spineAcc : AE → List AE → Prod AE (List AE)
  | AE.app _ f a, acc => spineAcc f (a :: acc)
  | AE.vr n i, acc => Prod.mk (AE.vr n i) acc
  | AE.lt l, acc => Prod.mk (AE.lt l) acc
  | AE.clo n f, acc => Prod.mk (AE.clo n f) acc
  | AE.letb n v b, acc => Prod.mk (AE.letb n v b) acc
  | AE.glob k, acc => Prod.mk (AE.glob k) acc
  | AE.con n tn t args, acc => Prod.mk (AE.con n tn t args) acc
  | AE.cas n s ar alts, acc => Prod.mk (AE.cas n s ar alts) acc
  | AE.prm n nm ns args, acc => Prod.mk (AE.prm n nm ns args) acc
  | AE.ifx n c t e, acc => Prod.mk (AE.ifx n c t e) acc
  | AE.perf n op a, acc => Prod.mk (AE.perf n op a) acc
  | AE.fl m, acc => Prod.mk (AE.fl m) acc
  | AE.inp, acc => Prod.mk AE.inp acc

def takeL {α : Type} : Nat → List α → List α
  | 0, _ => []
  | _ + 1, [] => []
  | k + 1, x :: xs => x :: takeL k xs

def dropL {α : Type} : Nat → List α → List α
  | 0, xs => xs
  | _ + 1, [] => []
  | k + 1, _ :: xs => dropL k xs

/-- The number of leading arguments (at most `m`) that may be evaluated before the first call. -/
def simpleRun : Nat → List AE → Nat
  | 0, _ => 0
  | _ + 1, [] => 0
  | m + 1, e :: es => if aSimple e then simpleRun m es + 1 else 0

def applyName (k : Nat) : String :=
  String.append "nrt_apply" (Nat.repr k)

def tailName (k : Nat) : String :=
  String.append "nrt_tail" (Nat.repr k)

/-! ## Tail-call cycles

The globals a global tail-calls with exactly its arity form a graph; the globals on a cycle of it (two or
more of them) are compiled into one function that dispatches on which of them it is running, so that a
tail call among them is an assignment and a jump. -/

/-- The body of global `k` (the last function of its fused chain, or its only function). -/
def bodyOfG (fns : Array AE) (lst gar gfn : Array Nat) (k : Nat) : AE :=
  let f0 := gfn.getD k 0
  if gar.getD k 0 ≥ 2 then aloArr fns (lst.getD f0 f0) else aloArr fns f0

/-- The global a tail call enters directly, as a list of zero or one. -/
def tailApp (gar : Array Nat) (sp : Prod AE (List AE)) : List Nat :=
  let hg := globOf sp.1
  let ga := gar.getD (hg - 1) 0
  if hg > 0 && ga ≥ 1 && listLen sp.2 = ga then [hg - 1] else []

mutual
/-- The globals entered directly from the tail positions of `e`. -/
def tailCs (gar : Array Nat) : AE → List Nat
  | AE.vr _ _ => []
  | AE.lt _ => []
  | AE.clo _ _ => []
  | AE.app n f a => tailApp gar (spineAcc (AE.app n f a) [])
  | AE.letb _ _ b => tailCs gar b
  | AE.glob _ => []
  | AE.con _ _ _ _ => []
  | AE.cas _ _ _ alts => tailCsL gar alts
  | AE.prm _ _ _ _ => []
  | AE.ifx _ _ t e => appendL (tailCs gar t) (tailCs gar e)
  | AE.perf _ _ _ => []
  | AE.fl _ => []
  | AE.inp => []

def tailCsL (gar : Array Nat) : List AE → List Nat
  | [] => []
  | e :: es => appendL (tailCs gar e) (tailCsL gar es)
end

/-- The tail-call edges of every global. -/
def tailEdges (fns : Array AE) (lst gar gfn : Array Nat) (n k : Nat) (acc : Array (List Nat)) : Array (List Nat) :=
  if k < n then
    let es := if gar.getD k 0 ≥ 1 then tailCs gar (bodyOfG fns lst gar gfn k) else []
    tailEdges fns lst gar gfn n (k + 1) (acc.push es)
  else acc
termination_by n - k

def edgeTotal (edges : Array (List Nat)) (k : Nat) (acc : Nat) : Nat :=
  if k < edges.size then edgeTotal edges (k + 1) (acc + listLen (edges.getD k [])) else acc
termination_by edges.size - k

/-- The nodes reached by one or more edges (a depth-first walk with a visited set). -/
def reachDfs (edges : Array (List Nat)) : Nat → List Nat → List Nat → List Nat
  | 0, _, seen => seen
  | _ + 1, [], seen => seen
  | f + 1, x :: xs, seen =>
    if memNat x seen then reachDfs edges f xs seen
    else reachDfs edges f (appendL (edges.getD x []) xs) (insertSet x seen)

def buildReach (edges : Array (List Nat)) (fuel k : Nat) (acc : Array (List Nat)) : Array (List Nat) :=
  if k < edges.size then
    let r :=
      match edges.getD k [] with
      | [] => []
      | e :: es => reachDfs edges fuel (e :: es) []
    buildReach edges fuel (k + 1) (acc.push r)
  else acc
termination_by edges.size - k

/-- The members of `reach k` that reach `k` back, other than `k`. -/
def matesOf (reachs : Array (List Nat)) (k : Nat) : List Nat → List Nat
  | [] => []
  | j :: js =>
    if !(j = k) && memNat k (reachs.getD j []) then j :: matesOf reachs k js else matesOf reachs k js

def minOf : Nat → List Nat → Nat
  | m, [] => m
  | m, x :: xs => minOf (if x < m then x else m) xs

def buildSids (reachs : Array (List Nat)) (k : Nat) (acc : Array Nat) : Array Nat :=
  if k < reachs.size then
    let ms := matesOf reachs k (reachs.getD k [])
    let c :=
      match ms with
      | [] => 0
      | _ :: _ => minOf k ms + 1
    buildSids reachs (k + 1) (acc.push c)
  else acc
termination_by reachs.size - k

def buildSidx (sid : Array Nat) (k : Nat) (cnt : Array Nat) (acc : Array Nat) : Array Nat :=
  if k < sid.size then
    let c := sid.getD k 0
    if c > 0 then buildSidx sid (k + 1) (cnt.setIfInBounds c (cnt.getD c 0 + 1)) (acc.push (cnt.getD c 0))
    else buildSidx sid (k + 1) cnt (acc.push 0)
  else acc
termination_by sid.size - k

/-- A literal, as a call of its runtime constructor. -/
def lowerLit (pre : String) : XLit → GS → Prod String GS
  | XLit.int v, g =>
      let t := fresh "t" pre g
      Prod.mk t.1 (emitSt (St.set t.1 (callE "nrt_mk_int" [Ex.int (Ty.sint 64) (wrapInt 64 v)])) t.2)
  | XLit.bool b, g =>
      let t := fresh "t" pre g
      let bit := if b then 1 else 0
      Prod.mk t.1 (emitSt (St.set t.1 (callE "nrt_mk_bool" [Ex.int (Ty.uint 8) bit])) t.2)
  | XLit.unit, g =>
      let t := fresh "t" pre g
      Prod.mk t.1 (emitSt (St.set t.1 (callE "nrt_mk_unit" [])) t.2)
  | XLit.str bs, g =>
      let d := dataFor bs pre g
      let c := cellFor pre d.2
      let t := fresh "t" pre c.2
      Prod.mk t.1 (emitSt (St.set t.1 (callE "nrt_lit_str" [Ex.addr c.1, Ex.addr d.1, u64 (byteCount bs)])) t.2)
  | XLit.bytes bs, g =>
      let d := dataFor bs pre g
      let c := cellFor pre d.2
      let t := fresh "t" pre c.2
      Prod.mk t.1 (emitSt (St.set t.1 (callE "nrt_lit_bytes" [Ex.addr c.1, Ex.addr d.1, u64 (byteCount bs)])) t.2)
  | XLit.bits k v, g =>
      let c := cellFor pre g
      let t := fresh "t" pre c.2
      Prod.mk t.1 (emitSt (St.set t.1 (callE "nrt_lit_bits" [Ex.addr c.1, u64 k, u64 v])) t.2)
  | XLit.wide k lo hi, g =>
      let c := cellFor pre g
      let t := fresh "t" pre c.2
      Prod.mk t.1 (emitSt (St.set t.1 (callE "nrt_lit_wide" [Ex.addr c.1, u64 k, u64 lo, u64 hi])) t.2)

/-- Whether the direct entry of global `k` reads its own closure. -/
def readSelfOf (p : PIx) (k : Nat) : Bool :=
  let f0 := pxGfn p k
  let a := pxGar p k
  let l := p.lst.getD f0 f0
  if a ≥ 2 then memNat (2 * a - 1) (p.fm.getD l []) else memNat 1 (p.fm.getD f0 [])

/-- The call of a global's direct entry: its arguments, then the closure it is entered with. -/
def directEx (p : PIx) (k : Nat) (args : List String) : Ex :=
  let f0 := pxGfn p k
  let a := pxGar p k
  let selfArg : Ex := if readSelfOf p k then callE (gName p.pre k) [] else Ex.int Ty.ptr 0
  let nm := if a ≥ 2 then fdName p.pre f0 else fnName p.pre f0
  callE nm (appendL (namesEx args) [selfArg])

/-- A call of a global's direct entry whose value is wanted here: a pending tail call is run. -/
def directCall (p : PIx) (k : Nat) (args : List String) (g : GS) : Prod String GS :=
  let t := fresh "t" p.pre g
  Prod.mk t.1 (emitSt (St.set t.1 (callE "nrt_res" [directEx p k args])) t.2)

/-- Field loads of an alternative: names for slots `i` .. ar-1 (slot `i` is field `ar - 1 - i`),
loading only the slots `nd` reads. -/
def fieldVars (p : PIx) (sv : String) (ar : Nat) (nd : List Nat) (i : Nat) (g : GS) : Prod (List String) GS :=
    if i < ar then
      if memNat i nd then
        let v := fresh "f" p.pre g
        let g1 := emitSt (St.set v.1 (callE "nrt_fld" [vx sv, u64 (ar - 1 - i)])) v.2
        let rest := fieldVars p sv ar nd (i + 1) g1
        Prod.mk (v.1 :: rest.1) rest.2
      else
        let rest := fieldVars p sv ar nd (i + 1) g
        Prod.mk ("" :: rest.1) rest.2
    else Prod.mk [] g
termination_by ar - i

/-- The context of a function body: 1 + the global whose direct entry it is (0 for none), the names
of its parameters (what a self call in tail position assigns), and the cycle it dispatches (`sid`, 0 for none). -/
inductive CX where
  | mk : Nat → List String → Nat → CX

def names0 : List String := []

def lowerNames (keep : List Nat) (env : List String) : List String :=
  match keep with
  | [] => []
  | k :: ks => nthS env k :: lowerNames ks env

def assignParams : List String → List String → List St
  | [], _ => []
  | _ :: _, [] => []
  | x :: xs, v :: vs => St.set x (vx v) :: assignParams xs vs

/-- `n` fresh temporaries. -/
def freshList (pre : String) : Nat → GS → Prod (List String) GS
  | 0, g => Prod.mk [] g
  | k + 1, g =>
    let t := fresh "u" pre g
    let r := freshList pre k t.2
    Prod.mk (t.1 :: r.1) r.2

/-- Fuel for the lowering of one function: the depth of the expressions it can lower. -/
def lowerFuel : Nat := 100000000

mutual
/-- Lower `e` with the environment `env` (slot 0 first; `""` is a slot nobody reads): its value is
left in the returned variable. -/
def lowerE (p : PIx) : Nat → AE → List String → GS → Prod String GS
  | 0, _, _, g => Prod.mk "" g
  | _ + 1, AE.vr _ i, env, g =>
      let v := nthS env i
      if v = "" then
        let t := fresh "t" p.pre g
        Prod.mk t.1 (emitSt (St.set t.1 (callE "nrt_unbound" [])) t.2)
      else Prod.mk v g
  | _ + 1, AE.lt l, _, g => lowerLit p.pre l g
  | _ + 1, AE.clo keep f, env, g =>
      let names := lowerNames keep env
      let n := listLen names
      let t := fresh "t" p.pre g
      if n = 0 then
        Prod.mk t.1 (emitSt (St.set t.1 (callE "nrt_clo0" [Ex.addr (ccName p.pre f), u64 f, Ex.funcRef (fnName p.pre f)])) t.2)
      else
        let sl := freshN "sl" p.pre t.2
        let g1 := addSlot (Slot.mk sl.1 (8 * n) 8) sl.2
        let g2 := emitAll (storesOf sl.1 names 0) g1
        Prod.mk t.1 (emitSt (St.set t.1 (callE "nrt_cloN"
          [u64 f, Ex.funcRef (fnName p.pre f), u64 n, Ex.addr sl.1])) g2)
  | fl + 1, AE.app n f a, env, g => lowerApp p fl (spineAcc (AE.app n f a) []) env g
  | fl + 1, AE.letb _ v b, env, g =>
      let pv := lowerE p fl v env g
      lowerE p fl b (pv.1 :: env) pv.2
  | _ + 1, AE.glob k, _, g =>
      let t := fresh "t" p.pre g
      Prod.mk t.1 (emitSt (St.set t.1 (callE (gName p.pre k) [])) t.2)
  | fl + 1, AE.con _ tn tag args, env, g =>
      let pa := lowerList p fl args env g
      let n := listLen pa.1
      let d := dataFor tn p.pre pa.2
      if n = 0 then
        let c := cellFor p.pre d.2
        let t := fresh "t" p.pre c.2
        Prod.mk t.1 (emitSt (St.set t.1 (callE "nrt_con0" [Ex.addr c.1, u64 tag, Ex.addr d.1])) t.2)
      else
        let t := fresh "t" p.pre d.2
        if n ≤ 4 then
          Prod.mk t.1 (emitSt (St.set t.1 (callE (String.append "nrt_con" (Nat.repr n))
            (appendL [u64 tag, Ex.addr d.1] (namesEx pa.1)))) t.2)
        else
          let sl := freshN "sl" p.pre t.2
          let g1 := addSlot (Slot.mk sl.1 (8 * n) 8) sl.2
          let g2 := emitAll (storesOf sl.1 pa.1 0) g1
          Prod.mk t.1 (emitSt (St.set t.1 (callE "nrt_con"
            [u64 tag, Ex.addr d.1, u64 n, Ex.addr sl.1])) g2)
  | fl + 1, AE.cas _ s ar alts, env, g =>
      let ps := lowerE p fl s env g
      let res := fresh "r" p.pre ps.2
      let arms := lowerArms p fl (CX.mk 0 [] 0) false alts ar 0 ps.1 env res.1 res.2
      let dflt := [St.eval (callE "nrt_stuck_code" [u64 1])]
      Prod.mk res.1 (emitSt (St.sw (Ty.uint 64) (callE "nrt_tag" [vx ps.1]) arms.1 dflt) arms.2)
  | fl + 1, AE.prm _ name ns args, env, g =>
      let pa := lowerList p fl args env g
      let t := fresh "t" p.pre pa.2
      Prod.mk t.1 (emitSt (St.set t.1 (callE (String.append "nrt_p_" name)
        (appendL (natsEx ns) (namesEx pa.1)))) t.2)
  | fl + 1, AE.ifx _ c th el, env, g =>
      let pc := lowerE p fl c env g
      let res := fresh "r" p.pre pc.2
      let a := armE p fl th env res.1 res.2
      let b := armE p fl el env res.1 a.2
      Prod.mk res.1 (emitSt (St.ite (callE "nrt_truth" [vx pc.1]) a.1 b.1) b.2)
  | fl + 1, AE.perf _ op a, env, g =>
      let pa := lowerE p fl a env g
      let d := dataFor op p.pre pa.2
      let t := fresh "t" p.pre d.2
      Prod.mk t.1 (emitSt (St.set t.1 (callE "nrt_perform"
        [Ex.addr d.1, u64 (byteCount op), vx pa.1])) t.2)
  | _ + 1, AE.fl msg, _, g =>
      let d := dataFor msg p.pre g
      let t := fresh "t" p.pre d.2
      Prod.mk t.1 (emitSt (St.set t.1 (callE "nrt_fail" [Ex.addr d.1, u64 (byteCount msg)])) t.2)
  | _ + 1, AE.inp, _, g =>
      let t := fresh "t" p.pre g
      Prod.mk t.1 (emitSt (St.set t.1 (callE "nrt_input" [])) t.2)

/-- Lower a list left to right: the variables holding the values, in order. -/
def lowerList (p : PIx) : Nat → List AE → List String → GS → Prod (List String) GS
  | 0, _, _, g => Prod.mk [] g
  | _ + 1, [], _, g => Prod.mk [] g
  | fl + 1, e :: es, env, g =>
    let q := lowerE p fl e env g
    let r := lowerList p fl es env q.2
    Prod.mk (q.1 :: r.1) r.2

/-- An application (its head and its arguments in order). -/
def lowerApp (p : PIx) : Nat → Prod AE (List AE) → List String → GS → Prod String GS
  | 0, _, _, g => Prod.mk "" g
  | fl + 1, Prod.mk hd args, env, g =>
    let hg := globOf hd
    let k := hg - 1
    let a := pxGar p k
    if hg > 0 && a ≥ 1 && listLen args ≥ a then
      let pa := lowerList p fl (takeL a args) env g
      let c := directCall p k pa.1 pa.2
      applyRest p fl c.1 (dropL a args) env c.2
    else
      let h := lowerE p fl hd env g
      applyRest p fl h.1 args env h.2

/-- Apply the function value in `h` to the arguments in order: as many as may be evaluated early are
passed to one `nrt_apply<k>`. -/
def applyRest (p : PIx) : Nat → String → List AE → List String → GS → Prod String GS
  | 0, h, _, _, g => Prod.mk h g
  | _ + 1, h, [], _, g => Prod.mk h g
  | fl + 1, h, a :: rest, env, g =>
    let m := simpleRun 3 rest
    let pa := lowerList p fl (a :: takeL m rest) env g
    let t := fresh "t" p.pre pa.2
    let g1 := emitSt (St.set t.1 (callE "nrt_res" [callE (applyName (m + 1)) (vx h :: namesEx pa.1)])) t.2
    applyRest p fl t.1 (dropL m rest) env g1

/-- The same in tail position: the last application is a pending tail call (`nrt_tail<k>`), run by the
caller that wants the value. -/
def applyRestT (p : PIx) : Nat → String → List AE → List String → GS → GS
  | 0, h, _, _, g => emitSt (St.ret (vx h)) g
  | _ + 1, h, [], _, g => emitSt (St.ret (vx h)) g
  | fl + 1, h, a :: rest, env, g =>
    let m := simpleRun 3 rest
    let pa := lowerList p fl (a :: takeL m rest) env g
    let more := dropL m rest
    match more with
    | [] => emitSt (St.ret (callE (tailName (m + 1)) (vx h :: namesEx pa.1))) pa.2
    | _ :: _ =>
      let t := fresh "t" p.pre pa.2
      let g1 := emitSt (St.set t.1 (callE "nrt_res" [callE (applyName (m + 1)) (vx h :: namesEx pa.1)])) t.2
      applyRestT p fl t.1 more env g1

/-- The statements of a value-mode branch: `e` evaluated with `env`, its value assigned to `res`. -/
def armE (p : PIx) (fl : Nat) (e : AE) (env : List String) (res : String) (g : GS) : Prod (List St) GS :=
  let saved := gsOut g
  let g0 := gsWithOut g []
  let r := lowerE p fl e env g0
  let g1 := emitSt (St.set res (vx r.1)) r.2
  Prod.mk (revSts (gsOut g1) []) (gsWithOut g1 saved)

/-- The arms of a `case` on the object `sv`, arm `k` for constructor `k`; each reads the fields it uses.
In return mode (`ret`) each arm ends in a return, else it assigns `res`. -/
def lowerArms (p : PIx) : Nat → CX → Bool → List AE → List Nat → Nat → String → List String → String → GS →
    Prod (List (Nat × List St)) GS
  | 0, _, _, _, _, _, _, _, _, g => Prod.mk [] g
  | fl + 1, cx, ret, alts, ars, k, sv, env, res, g =>
    match alts, ars with
    | [], _ => Prod.mk [] g
    | _ :: _, [] => Prod.mk [] g
    | alt :: alts1, a :: ars1 =>
      let saved := gsOut g
      let g0 := gsWithOut g []
      let chk := emitSt (St.eval (callE "nrt_arity" [vx sv, u64 a])) g0
      let fv := fieldVars p sv a (aNd alt) 0 chk
      let env1 := appendL fv.1 env
      let body :=
        if ret then
          let q := lowerR p fl cx alt env1 fv.2
          Prod.mk (revSts (gsOut q) []) (gsWithOut q saved)
        else
          let q := lowerE p fl alt env1 fv.2
          let q1 := emitSt (St.set res (vx q.1)) q.2
          Prod.mk (revSts (gsOut q1) []) (gsWithOut q1 saved)
      let rest := lowerArms p fl cx ret alts1 ars1 (k + 1) sv env res body.2
      Prod.mk (Prod.mk k body.1 :: rest.1) rest.2

/-- Lower `e` in tail position of its function: the statements end in a return (or a jump to the
start of the function, for a call of the function itself). -/
def lowerR (p : PIx) : Nat → CX → AE → List String → GS → GS
  | 0, _, _, _, g => g
  | fl + 1, cx, AE.letb _ v b, env, g =>
      let pv := lowerE p fl v env g
      lowerR p fl cx b (pv.1 :: env) pv.2
  | fl + 1, cx, AE.cas _ s ar alts, env, g =>
      let ps := lowerE p fl s env g
      let arms := lowerArms p fl cx true alts ar 0 ps.1 env "" ps.2
      let dflt := [St.eval (callE "nrt_stuck_code" [u64 1])]
      emitSt (St.sw (Ty.uint 64) (callE "nrt_tag" [vx ps.1]) arms.1 dflt) arms.2
  | fl + 1, cx, AE.ifx _ c th el, env, g =>
      let pc := lowerE p fl c env g
      let a := armR p fl cx th env pc.2
      let b := armR p fl cx el env a.2
      emitSt (St.ite (callE "nrt_truth" [vx pc.1]) a.1 b.1) b.2
  | fl + 1, cx, AE.app n f a, env, g =>
      let sp := spineAcc (AE.app n f a) []
      let hg := globOf sp.1
      let k := hg - 1
      let ga := pxGar p k
      let na := listLen sp.2
      if hg > 0 && ga ≥ 1 && na = ga then
        match cx with
        | CX.mk sg ps sc =>
          if sg = hg then
            let pa := lowerList p fl sp.2 env g
            let tmps := freshList p.pre (listLen pa.1) pa.2
            let g1 := emitAll (assignParams tmps.1 pa.1) tmps.2
            let g2 := emitAll (assignParams ps tmps.1) g1
            emitSt (St.cont "L") (setLoop g2)
          else if sc > 0 && pxSid p k = sc then
            let pa := lowerList p fl sp.2 env g
            let tmps := freshList p.pre (listLen pa.1) pa.2
            let g1 := emitAll (assignParams tmps.1 pa.1) tmps.2
            let g2 := emitAll (assignParams (takeL ga ps) tmps.1) g1
            let g3 := emitSt (St.set "w" (u64 (pxSidx p k))) g2
            let g4 := if readSelfOf p k then emitSt (St.set "self" (callE (gName p.pre k) [])) g3 else g3
            emitSt (St.cont "L") (setLoop g4)
          else
            let pa := lowerList p fl sp.2 env g
            emitSt (St.ret (directEx p k pa.1)) pa.2
      else if hg > 0 && ga ≥ 1 && na > ga then
        let pa := lowerList p fl (takeL ga sp.2) env g
        let c := directCall p k pa.1 pa.2
        applyRestT p fl c.1 (dropL ga sp.2) env c.2
      else
        let h := lowerE p fl sp.1 env g
        applyRestT p fl h.1 sp.2 env h.2
  | fl + 1, _, AE.vr n i, env, g => retOf p fl (AE.vr n i) env g
  | fl + 1, _, AE.lt l, env, g => retOf p fl (AE.lt l) env g
  | fl + 1, _, AE.clo n f, env, g => retOf p fl (AE.clo n f) env g
  | fl + 1, _, AE.glob k, env, g => retOf p fl (AE.glob k) env g
  | fl + 1, _, AE.con n tn t args, env, g => retOf p fl (AE.con n tn t args) env g
  | fl + 1, _, AE.prm n nm ns args, env, g => retOf p fl (AE.prm n nm ns args) env g
  | fl + 1, _, AE.perf n op a, env, g => retOf p fl (AE.perf n op a) env g
  | fl + 1, _, AE.fl m, env, g => retOf p fl (AE.fl m) env g
  | fl + 1, _, AE.inp, env, g => retOf p fl AE.inp env g

/-- The value of `e`, returned. -/
def retOf (p : PIx) (fl : Nat) (e : AE) (env : List String) (g : GS) : GS :=
  let r := lowerE p fl e env g
  emitSt (St.ret (vx r.1)) r.2

/-- The statements of a return-mode branch. -/
def armR (p : PIx) (fl : Nat) (cx : CX) (e : AE) (env : List String) (g : GS) : Prod (List St) GS :=
  let saved := gsOut g
  let g0 := gsWithOut g []
  let q := lowerR p fl cx e env g0
  Prod.mk (revSts (gsOut q) []) (gsWithOut q saved)
end

/-! ## The authority plan -/

/-- The paths of one path scope, each as a data object: `nrt_auth_comp` per component. -/
def pathCompsStmts (pre : String) : List (List Nat) → GS → Prod (List St) GS
  | [], g => Prod.mk [] g
  | bs :: bss, g =>
    let d := dataFor bs pre g
    let rest := pathCompsStmts pre bss d.2
    Prod.mk (St.eval (callE "nrt_auth_comp" [Ex.addr d.1, u64 (byteCount bs)]) :: rest.1) rest.2

/-- One capability: `nrt_auth_cap(kind, scope)` (0 any, 1 unscoped, 2 path), then its components.  A kind
code or-ed with 0x100 is a capability of the embedded authority manifest (WG-6427), not a grant; the
prologue ends with `nrt_auth_done()`, which admits the run's `--allow-*` switches against it. -/
def scopeStmts (pre : String) (k : Nat) : XScope → GS → Prod (List St) GS
  | XScope.any, g => Prod.mk [St.eval (callE "nrt_auth_cap" [u64 k, u64 0])] g
  | XScope.unscoped, g => Prod.mk [St.eval (callE "nrt_auth_cap" [u64 k, u64 1])] g
  | XScope.path cs, g =>
    let rest := pathCompsStmts pre cs g
    Prod.mk (St.eval (callE "nrt_auth_cap" [u64 k, u64 2]) :: rest.1) rest.2

def capsStmts (pre : String) : List XCap → GS → Prod (List St) GS
  | [], g => Prod.mk [] g
  | XCap.mk k s :: cs, g =>
    let a := scopeStmts pre k s g
    let rest := capsStmts pre cs a.2
    Prod.mk (appendL a.1 rest.1) rest.2

def gsData : GS → List Decl
  | GS.mk _ _ _ d _ _ => d

/-- A function from the generator state its body was lowered in: the state is reset for the next
function (the counter and the data go on). -/
def finishFun (name : String) (params : List Var) (inits : List St) (g : GS) : Prod Decl GS :=
  match g with
  | GS.mk n locals slots d out lp =>
    let body := revSts out []
    let sts := appendL inits (if lp then [St.loop "L" body] else body)
    Prod.mk (Decl.func (Func.mk name name Ty.ptr params locals slots "e" [Block.mk "e" sts]))
      (GS.mk n [] [] d [] false)

/-- The slots `nd` holds from 2 on. -/
def geTwo : List Nat → List Nat
  | [] => []
  | s :: rest => if s < 2 then geTwo rest else s :: geTwo rest

/-- Load the captured values of `nd` (slots from 2 on) from `self`, in order. -/
def capLoads (p : PIx) : List Nat → Nat → GS → Prod (List String) GS
  | [], _, g => Prod.mk [] g
  | _ :: rest, rank, g =>
    let v := fresh "c" p.pre g
    let g1 := emitSt (St.set v.1 (callE "nrt_cap" [vx "self", u64 rank])) v.2
    let r := capLoads p rest (rank + 1) g1
    Prod.mk (v.1 :: r.1) r.2

def blanks : Nat → List String
  | 0 => []
  | k + 1 => "" :: blanks k

/-- The environment of a closure body from slot `j` on: the loaded captures at their slots. -/
def envFrom : List Nat → List String → Nat → List String
  | [], _, _ => []
  | _ :: _, [], _ => []
  | s :: rest, v :: vs, j => appendL (blanks (s - j)) (v :: envFrom rest vs (s + 1))

/-- The name loaded for slot `q`, among `slots` (ascending) and their `names`; `""` when absent. -/
def lookupCap : List Nat → List String → Nat → String
  | [], _, _ => ""
  | _ :: _, [], _ => ""
  | s :: ss, v :: vs, q => if s = q then v else lookupCap ss vs q

/-- `n` pointer types. -/
def ptrTys : Nat → List Ty
  | 0 => []
  | k + 1 => Ty.ptr :: ptrTys k

def aNames (i a : Nat) : List String :=
  if i < a then String.append "a" (Nat.repr i) :: aNames (i + 1) a else []
termination_by a - i

def paramVars : List String → List Var
  | [] => []
  | x :: xs => Var.mk x Ty.ptr :: paramVars xs

/-- The environment of the last function of a chain of `a` lambdas entered directly: arguments
`a(a-1)` .. `a0` at the even slots, the closures of the inner levels unavailable, and `selfN` last. -/
def fusedEnv (selfN : String) : Nat → List String
  | 0 => ["a0", selfN]
  | j + 1 => String.append "a" (Nat.repr (j + 1)) :: "" :: fusedEnv selfN j

/-- `n` null pointers. -/
def nullsEx : Nat → List Ex
  | 0 => []
  | n + 1 => Ex.int Ty.ptr 0 :: nullsEx n

/-- The most arguments a member of cycle `c` takes. -/
def sccMax (p : PIx) (c : Nat) (k : Nat) (m : Nat) : Nat :=
  if k < p.sid.size then
    sccMax p c (k + 1) (if pxSid p k = c && pxGar p k > m then pxGar p k else m)
  else m
termination_by p.sid.size - k

/-- The members of cycle `c` from `k` on, least first. -/
def sccMembers (p : PIx) (c : Nat) (k : Nat) : List Nat :=
  if k < p.sid.size then
    if pxSid p k = c then k :: sccMembers p c (k + 1) else sccMembers p c (k + 1)
  else []
termination_by p.sid.size - k

/-- The entry of a member of a tail-call cycle: it enters the cycle's function at the member's position. -/
def sccWrap (p : PIx) (k : Nat) (nm : String) (params : List String) (g : GS) : Prod Decl GS :=
  let c := pxSid p k
  let mx := sccMax p c 0 0
  let args := u64 (pxSidx p k) :: appendL (namesEx params) (appendL (nullsEx (mx - listLen params)) [vx "self"])
  let t := fresh "t" p.pre g
  let g1 := emitSt (St.set t.1 (callE (scName p.pre c) args)) t.2
  let g2 := emitSt (St.ret (vx t.1)) g1
  finishFun nm (appendL (paramVars params) [Var.mk "self" Ty.ptr]) [] g2

/-- The arms of the function of a cycle: one per member, each its body with the members' tail calls
as jumps. -/
def sccArms (p : PIx) (ps : List String) (c : Nat) : List Nat → GS → Prod (List (Nat × List St)) GS
  | [], g => Prod.mk [] g
  | j :: js, g =>
    let body := bodyOfG p.fns p.lst p.gar p.gfn j
    let nd := aNd body
    let a := pxGar p j
    let env :=
      if a ≥ 2 then fusedEnv (if memNat (2 * a - 1) nd then "self" else "") (a - 1)
      else ["a0", if memNat 1 nd then "self" else ""]
    let saved := gsOut g
    let g0 := gsWithOut g []
    let q := lowerR p lowerFuel (CX.mk 0 ps c) body env g0
    let sts := revSts (gsOut q) []
    let rest := sccArms p ps c js (gsWithOut q saved)
    Prod.mk (Prod.mk (pxSidx p j) sts :: rest.1) rest.2

/-- The function of cycle `c`: `sc<c>(w, a0 .. a(m-1), self)` runs member `w`. -/
def sccDecl (p : PIx) (c : Nat) (g : GS) : Prod Decl GS :=
  let mx := sccMax p c 0 0
  let ps := aNames 0 mx
  let mem := sccMembers p c 0
  let arms := sccArms p ps c mem g
  let dflt := [St.eval (callE "nrt_stuck_code" [u64 1])]
  let g1 := emitSt (St.sw (Ty.uint 64) (vx "w") arms.1 dflt) arms.2
  let g2 := setLoop g1
  finishFun (scName p.pre c) (Var.mk "w" (Ty.uint 64) :: appendL (paramVars ps) [Var.mk "self" Ty.ptr]) stackCheck g2

/-- The functions of the cycles from global `k` on (each is made at its least member). -/
def sccsOf (p : PIx) (k : Nat) (g : GS) : Prod (List Decl) GS :=
  if k < p.sid.size then
    if pxSid p k = k + 1 then
      let d := sccDecl p (k + 1) g
      let rest := sccsOf p (k + 1) d.2
      Prod.mk (d.1 :: rest.1) rest.2
    else sccsOf p (k + 1) g
  else Prod.mk [] g
termination_by p.sid.size - k

/-- Prototypes of the functions of the cycles. -/
def protosS (p : PIx) (k : Nat) : List Decl :=
  if k < p.sid.size then
    if pxSid p k = k + 1 then
      Decl.externFunc (scName p.pre (k + 1)) (scName p.pre (k + 1)) Ty.ptr
        (Ty.uint 64 :: ptrTys (sccMax p (k + 1) 0 0 + 1)) :: protosS p (k + 1)
    else protosS p (k + 1)
  else []
termination_by p.sid.size - k

/-- The generic entry `f<i>(arg, self)` of function `i`. -/
def funDeclG (p : PIx) (i : Nat) (g : GS) : Prod Decl GS :=
  if p.fhd.getD i 0 > 0 && pxSid p (p.fhd.getD i 0 - 1) > 0 then sccWrap p (p.fhd.getD i 0 - 1) (fnName p.pre i) ["arg"] g
  else
  let body := aloArr p.fns i
  let nd := aNd body
  let sl := geTwo nd
  let ld := capLoads p sl 0 g
  let env := "arg" :: (if memNat 1 nd then "self" else "") :: envFrom sl ld.1 2
  let hd := p.fhd.getD i 0
  let cx := if hd > 0 then CX.mk hd ["arg"] 0 else CX.mk 0 [] 0
  let r := lowerR p lowerFuel cx body env ld.2
  finishFun (fnName p.pre i) [Var.mk "arg" Ty.ptr, Var.mk "self" Ty.ptr] stackCheck r

/-- The direct entry `fd<f0>(a0, ..., a(n-1), self)` of global `k`, whose arity is at least 2. -/
def funDeclD (p : PIx) (k : Nat) (g : GS) : Prod Decl GS :=
  if pxSid p k > 0 then sccWrap p k (fdName p.pre (pxGfn p k)) (aNames 0 (pxGar p k)) g
  else
  let f0 := pxGfn p k
  let a := pxGar p k
  let l := p.lst.getD f0 f0
  let body := aloArr p.fns l
  let nd := aNd body
  let env := fusedEnv (if memNat (2 * a - 1) nd then "self" else "") (a - 1)
  let names := aNames 0 a
  let r := lowerR p lowerFuel (CX.mk (k + 1) names 0) body env g
  finishFun (fdName p.pre f0) (appendL (paramVars names) [Var.mk "self" Ty.ptr]) stackCheck r

/-- The arguments `a0 .. a(a-1)` of a direct call from a captured environment: `a(a-1)` is the argument. -/
def wrapArgs (names : List String) (sl : List Nat) (a j : Nat) : List Ex :=
  if j < a then
    let e : Ex :=
      if j + 1 = a then vx "arg"
      else
        let v := lookupCap sl names (2 * (a - 1 - j))
        if v = "" then Ex.int Ty.ptr 0 else vx v
    e :: wrapArgs names sl a (j + 1)
  else []
termination_by a - j

/-- The generic entry of the last function of a fused chain: it calls the direct entry with the
arguments the closure captured. -/
def funDeclW (p : PIx) (i : Nat) (k : Nat) (g : GS) : Prod Decl GS :=
  let f0 := pxGfn p k
  let a := pxGar p k
  let nd := aNd (aloArr p.fns i)
  let sl := geTwo nd
  let ld := capLoads p sl 0 g
  let argEx := wrapArgs ld.1 sl a 0
  let selfEx : Ex := let v := lookupCap sl ld.1 (2 * a - 1); if v = "" then Ex.int Ty.ptr 0 else vx v
  let t := fresh "t" p.pre ld.2
  let g1 := emitSt (St.set t.1 (callE (fdName p.pre f0) (appendL argEx [selfEx]))) t.2
  let g2 := emitSt (St.ret (vx t.1)) g1
  finishFun (fnName p.pre i) [Var.mk "arg" Ty.ptr, Var.mk "self" Ty.ptr] [] g2

/-- The global `k`'s function value: a closure with no captured values, made once. -/
def globalFunDecl (p : PIx) (k : Nat) (g : GS) : Prod Decl GS :=
  let f0 := pxGfn p k
  let a := pxGar p k
  let coden : Ex := if a ≥ 2 then Ex.funcRef (fdName p.pre f0) else Ex.funcRef (fnName p.pre f0)
  let t := fresh "t" p.pre g
  let g1 := emitSt (St.set t.1 (callE "nrt_cloc" [Ex.addr (gcName p.pre k), u64 f0,
    Ex.funcRef (fnName p.pre f0), u64 a, coden])) t.2
  let g2 := emitSt (St.ret (vx t.1)) g1
  finishFun (gName p.pre k) [] [] g2

/-- The function declarations of the functions from `i` on. -/
def funsOf (p : PIx) (i : Nat) (g : GS) : Prod (List Decl) GS :=
  if i < p.fns.size then
    let w := p.wrp.getD i 0
    let d := if w > 0 then funDeclW p i (w - 1) g else funDeclG p i g
    let rest := funsOf p (i + 1) d.2
    Prod.mk (d.1 :: rest.1) rest.2
  else Prod.mk [] g
termination_by p.fns.size - i

/-- The direct entries of the global functions of arity at least 2, from `k` on. -/
def directsOf (p : PIx) (k : Nat) (g : GS) : Prod (List Decl) GS :=
  if k < p.gar.size then
    if pxGar p k ≥ 2 then
      let d := funDeclD p k g
      let rest := directsOf p (k + 1) d.2
      Prod.mk (d.1 :: rest.1) rest.2
    else directsOf p (k + 1) g
  else Prod.mk [] g
termination_by p.gar.size - k

/-- The globals: a function global answers its closure, a constant its value. -/
def globsOf (p : PIx) (gs : List AE) (k : Nat) (g : GS) : Prod (List Decl) GS :=
  match gs with
  | [] => Prod.mk [] g
  | e :: es =>
    let d :=
      if pxGar p k > 0 then globalFunDecl p k g
      else
        let r := retOf p lowerFuel e [] g
        finishFun (gName p.pre k) [] stackCheck r
    let rest := globsOf p es (k + 1) d.2
    Prod.mk (d.1 :: rest.1) rest.2

/-- Prototypes of the lifted function bodies `f<k>(arg, self)`. -/
def protosF (pre : String) (k : Nat) : List XExpr → List Decl
  | [] => []
  | _e :: es => Decl.externFunc (fnName pre k) (fnName pre k)
      Ty.ptr [Ty.ptr, Ty.ptr] :: protosF pre (k + 1) es

/-- Prototypes of the global constants `g<k>()`. -/
def protosG (pre : String) (k : Nat) : List XExpr → List Decl
  | [] => []
  | _e :: es => Decl.externFunc (gName pre k) (gName pre k)
      Ty.ptr [] :: protosG pre (k + 1) es

/-- Prototypes of the direct entries. -/
def protosD (p : PIx) (k : Nat) : List Decl :=
  if k < p.gar.size then
    if pxGar p k ≥ 2 then
      Decl.externFunc (fdName p.pre (pxGfn p k)) (fdName p.pre (pxGfn p k)) Ty.ptr (ptrTys (pxGar p k + 1)) :: protosD p (k + 1)
    else protosD p (k + 1)
  else []
termination_by p.gar.size - k

/-- The writable cells of the closures that capture nothing, one per function. -/
def cellsF (pre : String) (k : Nat) : List XExpr → List Decl
  | [] => []
  | _e :: es => Decl.data (ccName pre k) (ccName pre k) [0, 0, 0, 0, 0, 0, 0, 0] 8 true :: cellsF pre (k + 1) es

/-- The writable cells of the global function values, one per global. -/
def cellsG (pre : String) (k : Nat) : List XExpr → List Decl
  | [] => []
  | _e :: es => Decl.data (gcName pre k) (gcName pre k) [0, 0, 0, 0, 0, 0, 0, 0] 8 true :: cellsG pre (k + 1) es

/-- The whole program as a module with the global names prefixed by `pre` (`pre` = "" is the program
on its own): data, prototypes, lifted functions, globals, and `pre`-prefixed `main_entry`. -/
def lowerProgramP (pre : String) : XProgram → Module
  | XProgram.mk fs gs entry caps =>
    let af := annFuns #[] fs #[] #[]
    let ags := annGlobals af.2 gs
    let aen := annE af.2 entry
    let cl := chainOf af.1 0 #[] #[]
    let gi := mkGlobals cl.1 cl.2 af.2 ags #[] #[]
    let mk := markFuns gi.1 gi.2 cl.2 0 (Array.replicate af.1.size 0) (Array.replicate af.1.size 0)
    let ng := gi.1.size
    let edges := tailEdges af.1 cl.2 gi.1 gi.2 ng 0 #[]
    let reachs := buildReach edges (edgeTotal edges 0 0 + ng + 2) 0 #[]
    let sids := buildSids reachs 0 #[]
    let sidx := buildSidx sids 0 (Array.replicate (ng + 2) 0) #[]
    let p := PIx.mk af.1 af.2 gi.1 gi.2 mk.1 cl.2 mk.2 sids sidx pre
    let g0 := GS.mk 0 [] [] [] [] false
    let f := funsOf p 0 g0
    let dd := directsOf p 0 f.2
    let sc := sccsOf p 0 dd.2
    let gl := globsOf p ags 0 sc.2
    let au := capsStmts pre caps gl.2
    let en := retOf p lowerFuel aen [] au.2
    let inits := appendL au.1 [St.eval (callE "nrt_auth_done" [])]
    let ef := finishFun (String.append pre "main_entry") [] inits en
    Module.mk (appendL (revDecls (gsData ef.2) [])
      (appendL (cellsF pre 0 fs) (appendL (cellsG pre 0 gs)
      (appendL (protosF pre 0 fs) (appendL (protosG pre 0 gs) (appendL (protosD p 0) (appendL (protosS p 0)
        (appendL f.1 (appendL dd.1 (appendL sc.1 (appendL gl.1 [ef.1])))))))))))

/-- The whole program as a module, with no prefix. -/
def lowerProgram : XProgram → Module := lowerProgramP ""

/-- The C text of a program: the printer's prelude and the declarations, as one string. -/
def emitC (p : XProgram) : String := Text.renderPairwise (C.unit (lowerProgram p))

/-- The declarations of a module. -/
def modDecls : Module → List Decl
  | Module.mk ds => ds

/-- The declarations of several programs, the program at position `i` prefixed `p<i>` (its entry is
`p<i>main_entry`). -/
def batchDecls : Nat → List XProgram → List Decl
  | _i, [] => []
  | i, p :: ps => appendL (modDecls (lowerProgramP (String.append "p" (Nat.repr i)) p)) (batchDecls (i + 1) ps)

/-- Several programs as one C text: one prelude and every program's declarations, with distinct names
(WG-6324: the C backend agreement test compiles its whole corpus into one program per build). -/
def emitBatch (ps : List XProgram) : String := Text.renderPairwise (C.unit (Module.mk (batchDecls 0 ps)))

end Codegen.Backend
