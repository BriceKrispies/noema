import Noema.Compile.IR
/-!
# The liveness-trimmed IR machine (WG-6279)

The reference machines (`Noema.step`, `Noema.Compile.irStep`) keep the *whole* environment alive
in every continuation frame and every closure.  A buffer bound in the environment therefore has
reference count at least 2 while a primitive updates it, and Lean copies the whole buffer on every
update: wall time per step grows with the size of the data (WG-6260).

This machine runs the same IR with the same steps, but every frame and every closure holds only the
environment slots its continuation reads.  Each expression node is annotated once (`annotProgram`)
with *clear masks*: bit sets of environment slots that die at that point.  When a frame is pushed,
the slots only the frame needs are cleared from the running environment and the slots only the
running expression needs are cleared from the frame's environment (cleared slots hold `dummyV`; the
environment keeps its length, so every index still means what it meant).  A value read from its last
use is then referenced once, and `bytesSet` / array updates run in place.

The reference machine stays the specification.  `Noema.Compile.lrun_sim` (module `IRLiveSim`) shows
that this machine and `irRun` take related steps in lock step, with equal step counts.

## Arity bound of `case`

An IR `case` does not say how many fields a constructor binds, so the slots an alternative needs
from the outer environment are not known statically.  Each alternative carries the set `ar` of the
arities it may be dispatched with (`arityMask`, from the constructor declarations of the program's
types); dispatching on a constructor value with another arity gives `LStep.bail` and the caller
falls back to the reference machine.
-/
namespace Noema.Compile

open Noema

mutual
/-- Annotated IR expressions.  The `Nat` fields are bit sets of environment slots (bit `i` is slot
`i`): see `annotE`.  They affect only which values stay referenced, never the result. -/
inductive LExpr where
  | var (i : Nat)
  | lit (l : Lit)
  /-- `keep`: the slots the closure body reads (slots of this environment); proof-only. -/
  | mkClo (f : Nat) (keep : Nat)
  /-- `cf` is cleared from the environment of `f`, `ca` from the frame holding it for `a`. -/
  | app (f a : LExpr) (cf ca : Nat)
  | letE (v b : LExpr) (cv cb : Nat)
  | global (g : Nat)
  | con (t : TypeId) (tag : Nat) (args : LArgs)
  /-- `cs`: cleared while the scrutinee runs; `cf`: cleared from the frame holding the alternatives. -/
  | case (s : LExpr) (cs cf : Nat) (alts : LAlts)
  | prim (p : Prim) (args : LArgs)
  /-- `cc`, `cf`: as for `app`; `ct`, `ce`: cleared when the then / else branch is taken. -/
  | ite (c t e : LExpr) (cc cf ct ce : Nat)
  | perform (op : EffId) (arg : LExpr)
  | fail (msg : String)
/-- Argument lists: `cur` is cleared from the environment the argument runs in, `frame` from the
environment kept in the frame for the arguments after it. -/
inductive LArgs where
  | nil : LArgs
  | cons (e : LExpr) (cur frame : Nat) (rest : LArgs) : LArgs
/-- Case alternatives: `ar` is the set of arities the alternative may be entered with, `clr` the
outer slots cleared when it is entered (slots only other alternatives read). -/
inductive LAlts where
  | nil : LAlts
  | cons (e : LExpr) (ar clr : Nat) (rest : LAlts) : LAlts
end

instance : Inhabited LExpr := ⟨.fail ""⟩

def LArgs.isNil : LArgs → Bool
  | .nil => true
  | .cons .. => false

def LAlts.get? : LAlts → Nat → Option (LExpr × Nat × Nat)
  | .nil, _ => none
  | .cons e ar clr _, 0 => some (e, ar, clr)
  | .cons _ _ _ rest, i + 1 => rest.get? i

/-- A lifted function: the annotated body, and whether its body reads `self` (slot 1). -/
structure LFun where
  body : LExpr
  selfLive : Bool
  deriving Inhabited

/-- An annotated program.  Tables are arrays: lookup is constant time. -/
structure LProgram where
  funs : Array LFun
  globals : Array LExpr
  entry : LExpr
  deriving Inhabited

inductive LFrame where
  | appArg (env : List IRValue) (a : LExpr)
  | appFun (f : IRValue)
  | letBody (env : List IRValue) (b : LExpr)
  | conArgs (t : TypeId) (k : Nat) (done : List IRValue) (env : List IRValue) (rest : LArgs)
  | caseAlts (env : List IRValue) (alts : LAlts)
  | primArgs (p : Prim) (done : List IRValue) (env : List IRValue) (rest : LArgs)
  | iteBranch (env : List IRValue) (t e : LExpr) (ct ce : Nat)
  | performArg (op : EffId)
  deriving Inhabited

inductive LConfig where
  | eval (e : LExpr) (env : List IRValue) (k : List LFrame)
  | ret (v : IRValue) (k : List LFrame)
  deriving Inhabited

inductive LStep where
  | next (c : LConfig)
  | done (v : IRValue)
  | request (op : EffId) (arg : IRValue) (k : List LFrame)
  | failed (msg : String)
  | stuck (why : String)
  /-- A `case` met a constructor value whose arity the annotation did not allow for. -/
  | bail
  deriving Inhabited

inductive LOutcome where
  | value (v : IRValue)
  | request (op : EffId) (arg : IRValue) (k : List LFrame)
  | failed (msg : String)
  | stuck (why : String)
  | exhausted (c : LConfig)
  | bail
  deriving Inhabited

/-- The value left in a cleared slot. -/
def dummyV : IRValue := .lit (.bool false)

/-- Clear the slots of `env` whose bit is set in the mask.  The result has the same length; the
suffix after the highest cleared slot is shared with `env`. -/
def clearMask : List IRValue → Nat → List IRValue
  | [], _ => []
  | env@(v :: vs), m =>
    if m = 0 then env else (if m % 2 = 1 then dummyV else v) :: clearMask vs (m / 2)

/-- The environment kept in the frame of a list of arguments: none is needed after the last. -/
def frameEnv (rest : LArgs) (env : List IRValue) (m : Nat) : List IRValue :=
  match rest with
  | .nil => []
  | .cons .. => clearMask env m

/-- `Noema.Compile.irArrToStep` on the trimmed machine. -/
def lArrToStep (p : Prim) (k : List LFrame) : ArrAct IRValue → LStep
  | .ret v => .next (.ret v k)
  | .fail m => .failed m
  | .stuck w => .stuck w
  | .call1 f x done => .next (.ret x (.appFun f :: .primArgs p.arrK done [] .nil :: k))
  | .call2 f a b done =>
    .next (.ret a (.appFun f :: .appArg [b] (.var 0) :: .primArgs p.arrK done [] .nil :: k))

def lPrimFinish (p : Prim) (vs : List IRValue) (k : List LFrame) : LStep :=
  match p.arrOp? with
  | some op => lArrToStep p k (arrStep IRValue.ops op vs)
  | none =>
    match vs.mapM IRValue.asLit with
    | none => .stuck "primitive applied to a non-literal"
    | some ls =>
      match p.eval ls with
      | .ok l => .next (.ret (.lit l) k)
      | .error m => .failed m

/-- One step of the trimmed machine. -/
def lstep (lp : LProgram) : LConfig → LStep
  | .eval (.var i) env k =>
      match env[i]? with
      | some v => .next (.ret v k)
      | none => .stuck "unbound variable"
  | .eval (.lit l) _ k => .next (.ret (.lit l) k)
  | .eval (.mkClo f _) env k => .next (.ret (.clo f env) k)
  | .eval (.app f a cf ca) env k => .next (.eval f (clearMask env cf) (.appArg (clearMask env ca) a :: k))
  | .eval (.letE v b cv cb) env k =>
      .next (.eval v (clearMask env cv) (.letBody (clearMask env cb) b :: k))
  | .eval (.global g) _ k =>
      match lp.globals[g]? with
      | some gl => .next (.eval gl [] k)
      | none => .stuck "unknown definition"
  | .eval (.con t c args) env k =>
      match args with
      | .nil => .next (.ret (.con t c []) k)
      | .cons a cur fr rest =>
        .next (.eval a (clearMask env cur) (.conArgs t c [] (frameEnv rest env fr) rest :: k))
  | .eval (.case s cs cf alts) env k =>
      .next (.eval s (clearMask env cs) (.caseAlts (clearMask env cf) alts :: k))
  | .eval (.prim p args) env k =>
      match args with
      | .nil => lPrimFinish p [] k
      | .cons a cur fr rest =>
        .next (.eval a (clearMask env cur) (.primArgs p [] (frameEnv rest env fr) rest :: k))
  | .eval (.ite c t e cc cf ct ce) env k =>
      .next (.eval c (clearMask env cc) (.iteBranch (clearMask env cf) t e ct ce :: k))
  | .eval (.perform op a) env k => .next (.eval a env (.performArg op :: k))
  | .eval (.fail msg) _ _ => .failed msg
  | .ret v [] => .done v
  | .ret v (.appArg env a :: k) => .next (.eval a env (.appFun v :: k))
  | .ret v (.appFun f :: k) =>
      match f with
      | .clo fi cenv =>
        match lp.funs[fi]? with
        | some fn => .next (.eval fn.body (v :: (if fn.selfLive then f else dummyV) :: cenv) k)
        | none => .stuck "unknown function"
      | _ => .stuck "application of a non-function"
  | .ret v (.letBody env b :: k) => .next (.eval b (v :: env) k)
  | .ret v (.conArgs t c done env rest :: k) =>
      match rest with
      | .nil => .next (.ret (.con t c (v :: done).reverse) k)
      | .cons a cur fr rest' =>
        .next (.eval a (clearMask env cur) (.conArgs t c (v :: done) (frameEnv rest' env fr) rest' :: k))
  | .ret v (.caseAlts env alts :: k) =>
      match v with
      | .con _ c vs =>
        match alts.get? c with
        | some (alt, ar, clr) =>
          if ar.testBit vs.length then .next (.eval alt (vs.reverse ++ clearMask env clr) k) else .bail
        | none => .stuck "missing case alternative"
      | _ => .stuck "case on a non-constructor"
  | .ret v (.primArgs p done env rest :: k) =>
      match rest with
      | .nil => lPrimFinish p (v :: done).reverse k
      | .cons a cur fr rest' =>
        .next (.eval a (clearMask env cur) (.primArgs p (v :: done) (frameEnv rest' env fr) rest' :: k))
  | .ret v (.iteBranch env t e ct ce :: k) =>
      match v with
      | .lit (.bool b) =>
        if b then .next (.eval t (clearMask env ct) k) else .next (.eval e (clearMask env ce) k)
      | _ => .stuck "condition is not a boolean"
  | .ret v (.performArg op :: k) => .request op v k

def lresume (k : List LFrame) (response : IRValue) : LConfig := .ret response k

/-- Run at most `fuel` steps; returns the outcome and the number of steps taken. -/
def lrun (lp : LProgram) : Nat → LConfig → LOutcome × Nat
  | 0, c => (.exhausted c, 0)
  | fuel + 1, c =>
    match lstep lp c with
    | .next c' => let (o, n) := lrun lp fuel c'; (o, n + 1)
    | .done v => (.value v, 1)
    | .request op v k => (.request op v k, 1)
    | .failed m => (.failed m, 1)
    | .stuck w => (.stuck w, 1)
    | .bail => (.bail, 1)

/-- Tail-recursive loop (constant stack); `lrun_eq_lrunFast` proves it equal to `lrun` and
`@[csimp]` makes compiled code use it. -/
def lrunTR (lp : LProgram) : Nat → LConfig → Nat → LOutcome × Nat
  | 0, c, acc => (.exhausted c, acc)
  | fuel + 1, c, acc =>
    match lstep lp c with
    | .next c' => lrunTR lp fuel c' (acc + 1)
    | .done v => (.value v, acc + 1)
    | .request op v k => (.request op v k, acc + 1)
    | .failed m => (.failed m, acc + 1)
    | .stuck w => (.stuck w, acc + 1)
    | .bail => (.bail, acc + 1)

def lrunFast (lp : LProgram) (fuel : Nat) (c : LConfig) : LOutcome × Nat := lrunTR lp fuel c 0

theorem lrunTR_eq (lp : LProgram) : ∀ (fuel : Nat) (c : LConfig) (acc : Nat),
    lrunTR lp fuel c acc = ((lrun lp fuel c).1, (lrun lp fuel c).2 + acc)
  | 0, c, acc => by simp [lrunTR, lrun]
  | fuel + 1, c, acc => by
    simp only [lrunTR, lrun]
    cases lstep lp c with
    | next c' => simp only; rw [lrunTR_eq lp fuel c' (acc + 1)]; simp; omega
    | done v => simp; omega
    | request op v k => simp; omega
    | failed m => simp; omega
    | stuck w => simp; omega
    | bail => simp; omega

@[csimp] theorem lrun_eq_lrunFast : @lrun = @lrunFast := by
  funext lp fuel c
  simp only [lrunFast, lrunTR_eq, Nat.add_zero]

def LConfig.start (e : LExpr) : LConfig := .eval e [] []

def LProgram.start (lp : LProgram) : LConfig := LConfig.start lp.entry

/-! ## Annotation

Bit sets of slots are `Nat`s.  `annotE tbl fm e` returns the annotated expression and the set of
slots it reads (`fm[g]` is the set the body of function `g` reads).  It fails (`none`) when a closure
refers to a function not yet annotated: functions are annotated in table order, and lowering puts a
function after the functions nested in it. -/

/-- `x` without the bits of `y`. -/
def mdiff (x y : Nat) : Nat := x ^^^ (x &&& y)

/-- The slots of the outer environment an alternative reads: with `n` fields bound, slot `j` of the
outer environment is slot `j + n` of the alternative. -/
def shiftWin (m ar : Nat) : Nat :=
  if ar = 0 then 0 else (if ar % 2 = 1 then m else 0) ||| shiftWin (m >>> 1) (ar / 2)
termination_by ar
decreasing_by omega

/-- The arities `c`-th constructors of types with `m` constructors have, as a bit set (the default
covers fewer than 8 fields when the types are not known). -/
def arityMask (tbl : List (List Nat)) (m c : Nat) : Nat :=
  let r := tbl.foldl (fun acc cs => if cs.length = m then (match cs[c]? with
    | some n => acc ||| (1 <<< n)
    | none => acc) else acc) 0
  if r = 0 then 255 else r

/-- Build the alternatives; `all` is the union of the outer slots all of them read, so `all \ w` is
what only the other alternatives read. -/
def mkAlts (all : Nat) : List (LExpr × Nat × Nat) → LAlts
  | [] => .nil
  | (e, ar, w) :: rest => .cons e ar (mdiff all w) (mkAlts all rest)

/-- The union of the outer slots the alternatives may read. -/
def altsMask : List (LExpr × Nat × Nat) → Nat
  | [] => 0
  | (_, _, w) :: rest => w ||| altsMask rest

mutual
def annotE (tbl : List (List Nat)) (fm : Array Nat) : IRExpr → Option (LExpr × Nat)
  | .var i => some (.var i, 1 <<< i)
  | .lit l => some (.lit l, 0)
  | .mkClo f =>
    match fm[f]? with
    | some m => some (.mkClo f (m >>> 2), m >>> 2)
    | none => none
  | .app f a =>
    match annotE tbl fm f, annotE tbl fm a with
    | some (f', mf), some (a', ma) => some (.app f' a' (mdiff ma mf) (mdiff mf ma), mf ||| ma)
    | _, _ => none
  | .letE v b =>
    match annotE tbl fm v, annotE tbl fm b with
    | some (v', mv), some (b', mb) =>
      let mb1 := mb >>> 1
      some (.letE v' b' (mdiff mb1 mv) (mdiff mv mb1), mv ||| mb1)
    | _, _ => none
  | .global g => some (.global g, 0)
  | .con t k args =>
    match annotArgs tbl fm args with
    | some (args', m) => some (.con t k args', m)
    | none => none
  | .case s alts =>
    match annotE tbl fm s, annotAlts tbl fm alts.length 0 alts with
    | some (s', ms), some alts' =>
      let all := altsMask alts'
      some (.case s' (mdiff all ms) (mdiff ms all) (mkAlts all alts'), ms ||| all)
    | _, _ => none
  | .prim p args =>
    match annotArgs tbl fm args with
    | some (args', m) => some (.prim p args', m)
    | none => none
  | .ite c t e =>
    match annotE tbl fm c, annotE tbl fm t, annotE tbl fm e with
    | some (c', mc), some (t', mt), some (e', me) =>
      let rest := mt ||| me
      some (.ite c' t' e' (mdiff rest mc) (mdiff mc rest) (mdiff me mt) (mdiff mt me), mc ||| rest)
    | _, _, _ => none
  | .perform op a =>
    match annotE tbl fm a with
    | some (a', m) => some (.perform op a', m)
    | none => none
  | .fail msg => some (.fail msg, 0)
/-- Annotate an argument list; the mask is the slots the whole list reads. -/
def annotArgs (tbl : List (List Nat)) (fm : Array Nat) : List IRExpr → Option (LArgs × Nat)
  | [] => some (.nil, 0)
  | e :: es =>
    match annotE tbl fm e, annotArgs tbl fm es with
    | some (e', m), some (es', mr) => some (.cons e' (mdiff mr m) (mdiff m mr) es', m ||| mr)
    | _, _ => none
/-- Annotate alternatives (`n`: number of alternatives, `i`: index of the first one).  Each result
is the annotated body, its arity set and the outer slots it may read. -/
def annotAlts (tbl : List (List Nat)) (fm : Array Nat) (n i : Nat) :
    List IRExpr → Option (List (LExpr × Nat × Nat))
  | [] => some []
  | e :: es =>
    match annotE tbl fm e, annotAlts tbl fm n (i + 1) es with
    | some (e', m), some es' =>
      let ar := arityMask tbl n i
      some ((e', ar, shiftWin m ar) :: es')
    | _, _ => none
end

/-- Annotate the function table in order; `fm` collects the slot sets of the bodies done so far. -/
def annotFuns (tbl : List (List Nat)) : List IRFun → List LFun → Array Nat → Option (List LFun × Array Nat)
  | [], acc, fm => some (acc.reverse, fm)
  | f :: fs, acc, fm =>
    match annotE tbl fm f.body with
    | some (b, m) => annotFuns tbl fs (⟨b, m.testBit 1⟩ :: acc) (fm.push m)
    | none => none

def annotGlobals (tbl : List (List Nat)) (fm : Array Nat) : List IRGlobal → Option (List LExpr)
  | [] => some []
  | g :: gs =>
    match annotE tbl fm g.body, annotGlobals tbl fm gs with
    | some (b, _), some bs => some (b :: bs)
    | _, _ => none

/-- Annotate a whole IR program (`none` if a closure refers to a later function).  `tbl` lists, for
every declared data type, the field counts of its constructors. -/
def annotProgram (tbl : List (List Nat)) (prog : IRProgram) : Option LProgram :=
  match annotFuns tbl prog.funs [] #[] with
  | some (fs, fm) =>
    match annotGlobals tbl fm prog.globals, annotE tbl fm prog.entry with
    | some gs, some (e, _) => some { funs := fs.toArray, globals := gs.toArray, entry := e }
    | _, _ => none
  | none => none

end Noema.Compile
