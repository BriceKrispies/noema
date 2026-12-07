import Codegen.C
import Codegen.Backend.Ir
/-!
# `Codegen.Backend.Lower`: Noema IR to `Codegen.Code`, and the C text of a program (WG-6274)

Target-neutral in what it produces (`Codegen.Module`) and written in the ingest subset, so the
backend itself runs on the reference machine and its output is the input of the bootstrap fixpoint.
Only the runtime names it calls are C-specific (`nrt_*`, `runtime/noema_rt.c`); a TypeScript or
Rust printer would need a runtime of the same names.

## The lowering

* Every value is a pointer `uint8_t *` to a runtime object (`runtime/noema_rt.c` defines the
  object kinds).  The environment of the IR machine is a runtime list, threaded as a variable.
* Each IR function `i` is `f<i>(arg, self)`: its environment on entry is `arg :: self ::
  captured`, built by `nrt_env_fun`.  A global `g<i>()` runs its body in the empty environment.
  The entry is `main_entry()`.
* Expressions lower to statements that leave their value in a fresh temporary.  Sequencing
  follows the IR machine's evaluation order (function before argument, arguments left to
  right).
* `app f a` is an indirect call: the closure's code address is read with `nrt_clo_fn` and called
  through `Ex.callInd` at signature `fn(ptr, ptr) -> ptr`, with the argument and the closure
  itself as `self`.
* `cas` is a structured `sw` on the object's tag; each arm binds the fields with `nrt_bind`
  (the IR's `vs.reverse ++ env`) and assigns the shared result.  `ifx` is a structured `ite`.
* Constructor fields are stored, as pointers, into a stack slot whose address goes to
  `nrt_con` (typed memory: `store` at byte offsets of the slot).
* Primitives, effects and failures are runtime calls.  A runtime call never returns when it
  fails or gets stuck: the process prints the outcome and exits.

## Output

`emitC` renders the whole translation unit (the printer's prelude, then the program).  The
driver writes the runtime before it.
-/
namespace Codegen.Backend

open Codegen

/-- The generator state: fresh-name counter, temporaries and slots of the current function, data
declarations of the whole program, and the statements of the current block, last first. -/
structure GS where
  n : Nat
  locals : List Var
  slots : List Slot
  data : List Decl
  out : List St
  /-- the slots of its environment each lifted function reads (`needE`), by function index -/
  fm : Array (List Nat)
  /-- the field counts of the constructors of the program's types -/
  tbl : List (List Nat)
  /-- the prefix of every global name of the program (its functions, globals, data and
  `main_entry`): programs with distinct prefixes can share one translation unit (WG-6324) -/
  pre : String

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

def gsOut : GS → List St
  | GS.mk _ _ _ _ o _ _ _ => o

def gsWithOut (g : GS) (o : List St) : GS :=
  match g with
  | GS.mk n l sl d _ fm tb pr => GS.mk n l sl d o fm tb pr

def emitSt (s : St) (g : GS) : GS :=
  match g with
  | GS.mk n l sl d o fm tb pr => GS.mk n l sl d (s :: o) fm tb pr

def addSlot (s : Slot) (g : GS) : GS :=
  match g with
  | GS.mk n l sl d o fm tb pr => GS.mk n l (s :: sl) d o fm tb pr

def addData (d : Decl) (g : GS) : GS :=
  match g with
  | GS.mk n l sl ds o fm tb pr => GS.mk n l sl (d :: ds) o fm tb pr

/-- A fresh name with `pfx`, not yet a variable. -/
def freshN (pfx : String) (g : GS) : Prod String GS :=
  match g with
  | GS.mk n l sl d o fm tb pr => Prod.mk (String.append pr (String.append pfx (Nat.repr n))) (GS.mk (n + 1) l sl d o fm tb pr)

/-- A fresh pointer-typed temporary. -/
def fresh (pfx : String) (g : GS) : Prod String GS :=
  match g with
  | GS.mk n l sl d o fm tb pr =>
    let name := String.append pr (String.append pfx (Nat.repr n))
    Prod.mk name (GS.mk (n + 1) (Var.mk name Ty.ptr :: l) sl d o fm tb pr)

def byteCount {α : Type} : List α → Nat := listLen

/-- A read-only data object holding `bs` and a terminating zero byte. -/
def dataFor (bs : List Nat) (g : GS) : Prod String GS :=
  let p := freshN "d" g
  Prod.mk p.1 (addData (Decl.data p.1 p.1 (List.append bs [0]) 1 false) p.2)

/-- The stores of `names` into the slot `sl`, at byte offsets 0, 8, 16, ... (typed memory). -/
def storesOf (sl : String) (names : List String) (i : Nat) : List St :=
  match names with
  | [] => []
  | x :: xs =>
    St.store Ty.ptr (Ex.offset (Ex.addr sl) (Ex.int (Ty.sint 64) (8 * i))) (vx x) :: storesOf sl xs (i + 1)

/-! ## The environment slots an expression reads

A closure created by `clo f` captures the slots its body reads and no others, and the slots the
body of an alternative reads from the outer environment depend on how many fields the matched
constructor carries (an IR `case` binds as many fields as the value has).  Both are computed
here on sets of slots, as sorted lists of distinct numbers.  The arities an alternative may be
entered with are those of the constructors of that index in the program's types (`tbl`, as
`Noema.Compile.arityMask`); the runtime checks the arity when it binds the fields. -/

/-- Insert into a sorted set. -/
def insertSet (x : Nat) : List Nat → List Nat
  | [] => [x]
  | y :: ys => if x = y then y :: ys else if x < y then x :: y :: ys else y :: insertSet x ys

def unionSet : List Nat → List Nat → List Nat
  | [], ys => ys
  | x :: xs, ys => unionSet xs (insertSet x ys)

/-- Slot `j + k` of an environment extended by `k` entries is slot `j` of the one it extends. -/
def shiftDown (k : Nat) : List Nat → List Nat
  | [] => []
  | x :: xs => if x < k then shiftDown k xs else (x - k) :: shiftDown k xs

def nthOpt : List Nat → Nat → Option Nat
  | [], _ => none
  | x :: _, 0 => some x
  | _ :: xs, k + 1 => nthOpt xs k

/-- The field counts of the `c`-th constructors of the types with `m` constructors. -/
def arityScan (m c : Nat) : List (List Nat) → List Nat → List Nat
  | [], acc => acc
  | cs :: rest, acc =>
    if listLen cs = m then
      match nthOpt cs c with
      | some n => arityScan m c rest (insertSet n acc)
      | none => arityScan m c rest acc
    else arityScan m c rest acc

/-- The arities the `c`-th of `m` alternatives may be entered with (0 to 7 when no type says). -/
def orElseList : List Nat → List Nat → List Nat
  | [], d => d
  | x :: xs, _ => x :: xs

def arityOf (m c : Nat) (tbl : List (List Nat)) : List Nat :=
  orElseList (arityScan m c tbl []) [0, 1, 2, 3, 4, 5, 6, 7]

/-- The outer slots an alternative reads, whatever arity it is entered with. -/
def windowSet (u : List Nat) : List Nat → List Nat
  | [] => []
  | a :: as => unionSet (shiftDown a u) (windowSet u as)

def pow2 : Nat → Nat
  | 0 => 1
  | k + 1 => pow2 k * 2

/-- The arities as a bit set, for the runtime's check (arities from 64 on are never allowed). -/
def arityMask : List Nat → Nat
  | [] => 0
  | a :: as => if a < 64 then pow2 a + arityMask as else arityMask as

mutual
/-- The slots of the environment `e` runs in that it reads (an over-approximation). -/
def needE (tbl : List (List Nat)) (fm : Array (List Nat)) : XExpr → List Nat
  | XExpr.vr i => [i]
  | XExpr.lt _ => []
  | XExpr.clo f => shiftDown 2 (fm.getD f [])
  | XExpr.app f a => unionSet (needE tbl fm f) (needE tbl fm a)
  | XExpr.letb v b => unionSet (needE tbl fm v) (shiftDown 1 (needE tbl fm b))
  | XExpr.glob _ => []
  | XExpr.con _ _ args => needList tbl fm args
  | XExpr.cas s alts => unionSet (needE tbl fm s) (needAlts tbl fm (listLen alts) 0 alts)
  | XExpr.prm _ _ args => needList tbl fm args
  | XExpr.ifx c t e => unionSet (needE tbl fm c) (unionSet (needE tbl fm t) (needE tbl fm e))
  | XExpr.perf _ a => needE tbl fm a
  | XExpr.fl _ => []
  | XExpr.inp => []

def needList (tbl : List (List Nat)) (fm : Array (List Nat)) : List XExpr → List Nat
  | [] => []
  | e :: es => unionSet (needE tbl fm e) (needList tbl fm es)

/-- The outer slots the alternatives read (`m` alternatives, the first has index `k`). -/
def needAlts (tbl : List (List Nat)) (fm : Array (List Nat)) (m k : Nat) : List XExpr → List Nat
  | [] => []
  | e :: es =>
    unionSet (windowSet (needE tbl fm e) (arityOf m k tbl)) (needAlts tbl fm m (k + 1) es)
end

/-- The slots each function reads of its own environment (slot 0 its argument, 1 itself, 2 on what
it captured), function by function: a closure refers to functions before it, as `lower` builds the
table. -/
def needFuns (tbl : List (List Nat)) : List XExpr → Array (List Nat) → Array (List Nat)
  | [], fm => fm
  | f :: fs, fm => needFuns tbl fs (fm.push (needE tbl fm f))

/-- Little-endian bytes of a 64-bit word. -/
def wordBytes (n : Nat) : Nat → List Nat
  | 0 => []
  | k + 1 => (n % 256) :: wordBytes (n / 256) k

def wordsBytes : List Nat → List Nat
  | [] => []
  | n :: ns => List.append (wordBytes n 8) (wordsBytes ns)

/-- A read-only data object of 64-bit words. -/
def dataWords (ws : List Nat) (g : GS) : Prod String GS :=
  let p := freshN "d" g
  Prod.mk p.1 (addData (Decl.data p.1 p.1 (wordsBytes ws) 8 false) p.2)

def fmOf (g : GS) (f : Nat) : List Nat :=
  match g with
  | GS.mk _ _ _ _ _ fm _ _ => fm.getD f []

def tblOf (g : GS) : List (List Nat) :=
  match g with
  | GS.mk _ _ _ _ _ _ tb _ => tb

/-- The name prefix of a generator state. -/
def preOf (g : GS) : String :=
  match g with
  | GS.mk _ _ _ _ _ _ _ pr => pr

/-- The closure of function `f` over the slots `keep` of the environment `env` (ascending): with no
slot it has the empty environment, else it copies the cells up to the last slot kept. -/
def lowerClo (f : Nat) (env : String) : List Nat → GS → Prod String GS
  | [], g =>
      let t := fresh "t" g
      Prod.mk t.1 (emitSt (St.set t.1 (callE "nrt_clo"
        [u64 f, Ex.funcRef (String.append (preOf g) (String.append "f" (Nat.repr f))), Ex.int Ty.ptr 0])) t.2)
  | k :: ks, g =>
      let d := dataWords (k :: ks) g
      let t := fresh "t" d.2
      Prod.mk t.1 (emitSt (St.set t.1 (callE "nrt_clo_keep"
        [u64 f, Ex.funcRef (String.append (preOf g) (String.append "f" (Nat.repr f))), vx env,
         u64 (listLen (k :: ks)), Ex.addr d.1])) t.2)

/-! ## Expressions -/

mutual
/-- Lower `e` with environment variable `env`: its value is left in the returned variable. -/
def lowerE : XExpr → String → GS → Prod String GS
  | XExpr.vr i, env, g =>
      let t := fresh "t" g
      Prod.mk t.1 (emitSt (St.set t.1 (callE "nrt_nth" [vx env, u64 i])) t.2)
  | XExpr.lt l, _, g => lowerLit l g
  | XExpr.clo f, env, g => lowerClo f env (shiftDown 2 (fmOf g f)) g
  | XExpr.app f a, env, g =>
      let pf := lowerE f env g
      let pa := lowerE a env pf.2
      let fp := fresh "fp" pa.2
      let t := fresh "t" fp.2
      let s1 := St.set fp.1 (callE "nrt_clo_fn" [vx pf.1])
      let s2 := St.set t.1 (Ex.callInd (Ty.fn [Ty.ptr, Ty.ptr] Ty.ptr) (vx fp.1) [vx pa.1, vx pf.1])
      Prod.mk t.1 (emitSt s2 (emitSt s1 t.2))
  | XExpr.letb v b, env, g =>
      let pv := lowerE v env g
      let e2 := fresh "e" pv.2
      lowerE b e2.1 (emitSt (St.set e2.1 (callE "nrt_cons" [vx pv.1, vx env])) e2.2)
  | XExpr.glob k, _, g =>
      let t := fresh "t" g
      Prod.mk t.1 (emitSt (St.set t.1 (callE (String.append (preOf g) (String.append "g" (Nat.repr k))) [])) t.2)
  | XExpr.con tn tag args, env, g =>
      let pa := lowerList args env g
      let d := dataFor tn pa.2
      let n := listLen pa.1
      let t := fresh "t" d.2
      if n = 0 then
        Prod.mk t.1 (emitSt (St.set t.1 (callE "nrt_con"
          [u64 tag, Ex.addr d.1, u64 0, Ex.int Ty.ptr 0])) t.2)
      else
        let sl := freshN "sl" t.2
        let g1 := addSlot (Slot.mk sl.1 (8 * n) 8) sl.2
        let g2 := emitAll (storesOf sl.1 pa.1 0) g1
        Prod.mk t.1 (emitSt (St.set t.1 (callE "nrt_con"
          [u64 tag, Ex.addr d.1, u64 n, Ex.addr sl.1])) g2)
  | XExpr.cas s alts, env, g =>
      let ps := lowerE s env g
      let res := fresh "r" ps.2
      let arms := lowerArms alts (listLen alts) 0 ps.1 env res.1 res.2
      let dflt := [St.eval (callE "nrt_stuck_code" [u64 1])]
      Prod.mk res.1 (emitSt (St.sw (Ty.uint 64) (callE "nrt_tag" [vx ps.1]) arms.1 dflt) arms.2)
  | XExpr.prm name ns args, env, g =>
      let pa := lowerList args env g
      let t := fresh "t" pa.2
      Prod.mk t.1 (emitSt (St.set t.1 (callE (String.append "nrt_p_" name)
        (List.append (natsEx ns) (namesEx pa.1)))) t.2)
  | XExpr.ifx c th el, env, g =>
      let pc := lowerE c env g
      let res := fresh "r" pc.2
      let a := armOf [] th env res.1 res.2
      let b := armOf [] el env res.1 a.2
      Prod.mk res.1 (emitSt (St.ite (callE "nrt_truth" [vx pc.1]) a.1 b.1) b.2)
  | XExpr.perf op a, env, g =>
      let pa := lowerE a env g
      let d := dataFor op pa.2
      let t := fresh "t" d.2
      Prod.mk t.1 (emitSt (St.set t.1 (callE "nrt_perform"
        [Ex.addr d.1, u64 (byteCount op), vx pa.1])) t.2)
  | XExpr.fl msg, _, g =>
      let d := dataFor msg g
      let t := fresh "t" d.2
      Prod.mk t.1 (emitSt (St.set t.1 (callE "nrt_fail" [Ex.addr d.1, u64 (byteCount msg)])) t.2)
  | XExpr.inp, _, g =>
      let t := fresh "t" g
      Prod.mk t.1 (emitSt (St.set t.1 (callE "nrt_input" [])) t.2)

/-- Lower a list left to right: the variables holding the values, in order. -/
def lowerList : List XExpr → String → GS → Prod (List String) GS
  | [], _, g => Prod.mk [] g
  | e :: es, env, g =>
    let p := lowerE e env g
    let q := lowerList es env p.2
    Prod.mk (p.1 :: q.1) q.2

/-- A literal, as a call of its runtime constructor. -/
def lowerLit : XLit → GS → Prod String GS
  | XLit.int v, g =>
      let t := fresh "t" g
      Prod.mk t.1 (emitSt (St.set t.1 (callE "nrt_mk_int" [Ex.int (Ty.sint 64) (wrapInt 64 v)])) t.2)
  | XLit.bool b, g =>
      let t := fresh "t" g
      let bit := if b then 1 else 0
      Prod.mk t.1 (emitSt (St.set t.1 (callE "nrt_mk_bool" [Ex.int (Ty.uint 8) bit])) t.2)
  | XLit.unit, g =>
      let t := fresh "t" g
      Prod.mk t.1 (emitSt (St.set t.1 (callE "nrt_mk_unit" [])) t.2)
  | XLit.str bs, g =>
      let d := dataFor bs g
      let t := fresh "t" d.2
      Prod.mk t.1 (emitSt (St.set t.1 (callE "nrt_mk_str" [Ex.addr d.1, u64 (byteCount bs)])) t.2)
  | XLit.bytes bs, g =>
      let d := dataFor bs g
      let t := fresh "t" d.2
      Prod.mk t.1 (emitSt (St.set t.1 (callE "nrt_mk_bytes" [Ex.addr d.1, u64 (byteCount bs)])) t.2)
  | XLit.bits k v, g =>
      let t := fresh "t" g
      Prod.mk t.1 (emitSt (St.set t.1 (callE "nrt_mk_bits" [u64 k, u64 v])) t.2)
  | XLit.wide k lo hi, g =>
      let t := fresh "t" g
      Prod.mk t.1 (emitSt (St.set t.1 (callE "nrt_mk_wide" [u64 k, u64 lo, u64 hi])) t.2)

/-- Emit statements (given in order) into `g`. -/
def emitAll : List St → GS → GS
  | [], g => g
  | s :: ss, g => emitAll ss (emitSt s g)

/-- The statements of one branch: `pre`, then `e` evaluated with `env`, its value assigned to `res`.
The branch's statements are returned in order; `g` keeps its own block. -/
def armOf (pre : List St) (e : XExpr) (env : String) (res : String) (g : GS) : Prod (List St) GS :=
  let saved := gsOut g
  let g0 := gsWithOut g (revSts pre [])
  let r := lowerE e env g0
  let g1 := emitSt (St.set res (vx r.1)) r.2
  Prod.mk (revSts (gsOut g1) []) (gsWithOut g1 saved)

/-- The arms of a `case` on the tag `vs`, arm `k` for constructor `k`; each binds its fields. -/
def lowerArms : List XExpr → Nat → Nat → String → String → String → GS → Prod (List (Nat × List St)) GS
  | [], _, _, _, _, _, g => Prod.mk [] g
  | alt :: alts, m, k, vs, env, res, g =>
    let e := fresh "e" g
    let bind := St.set e.1 (callE "nrt_bind" [vx vs, vx env, u64 (arityMask (arityOf m k (tblOf g)))])
    let arm := armOf [bind] alt e.1 res e.2
    let rest := lowerArms alts m (k + 1) vs env res arm.2
    Prod.mk (Prod.mk k arm.1 :: rest.1) rest.2
end

/-! ## Functions and the program -/

/-! ## The authority plan -/

/-- The paths of one path scope, each as a data object: `nrt_auth_comp` per component. -/
def pathCompsStmts : List (List Nat) → GS → Prod (List St) GS
  | [], g => Prod.mk [] g
  | bs :: bss, g =>
    let d := dataFor bs g
    let rest := pathCompsStmts bss d.2
    Prod.mk (St.eval (callE "nrt_auth_comp" [Ex.addr d.1, u64 (byteCount bs)]) :: rest.1) rest.2

/-- One capability: `nrt_auth_cap(kind, scope)` (0 any, 1 unscoped, 2 path), then its components.  A kind
code or-ed with 0x100 is a capability of the embedded authority manifest (WG-6427), not a grant; the
prologue ends with `nrt_auth_done()`, which admits the run's `--allow-*` switches against it. -/
def scopeStmts (k : Nat) : XScope → GS → Prod (List St) GS
  | XScope.any, g => Prod.mk [St.eval (callE "nrt_auth_cap" [u64 k, u64 0])] g
  | XScope.unscoped, g => Prod.mk [St.eval (callE "nrt_auth_cap" [u64 k, u64 1])] g
  | XScope.path cs, g =>
    let rest := pathCompsStmts cs g
    Prod.mk (St.eval (callE "nrt_auth_cap" [u64 k, u64 2]) :: rest.1) rest.2

def capsStmts : List XCap → GS → Prod (List St) GS
  | [], g => Prod.mk [] g
  | XCap.mk k s :: cs, g =>
    let a := scopeStmts k s g
    let rest := capsStmts cs a.2
    Prod.mk (List.append a.1 rest.1) rest.2

/-- One function: its environment initialised by the statements `inits`, its body lowered, its
return value. -/
def funDecl (name : String) (params : List Var) (inits : List St) (body : XExpr) (g : GS) : Prod Decl GS :=
  match g with
  | GS.mk n _ _ d _ fm tb pr =>
    let g0 := emitAll inits (GS.mk n [Var.mk "env0" Ty.ptr] [] d [] fm tb pr)
    let r := lowerE body "env0" g0
    let sts := List.append (revSts (gsOut r.2) []) [St.ret (vx r.1)]
    match r.2 with
    | GS.mk n2 locals slots d2 _ fm2 tb2 pr2 =>
      Prod.mk (Decl.func (Func.mk name name Ty.ptr params locals slots "e" [Block.mk "e" sts]))
        (GS.mk n2 [] [] d2 [] fm2 tb2 pr2)

def funsOf (k : Nat) : List XExpr → GS → Prod (List Decl) GS
  | [], g => Prod.mk [] g
  | f :: fs, g =>
    let d := funDecl (String.append (preOf g) (String.append "f" (Nat.repr k)))
      [Var.mk "arg" Ty.ptr, Var.mk "self" Ty.ptr]
      [St.set "env0" (callE "nrt_env_fun" [vx "arg", vx "self"])] f g
    let rest := funsOf (k + 1) fs d.2
    Prod.mk (d.1 :: rest.1) rest.2

def globsOf (k : Nat) : List XExpr → GS → Prod (List Decl) GS
  | [], g => Prod.mk [] g
  | e :: es, g =>
    let d := funDecl (String.append (preOf g) (String.append "g" (Nat.repr k))) []
      [St.set "env0" (callE "nrt_env_nil" [])] e g
    let rest := globsOf (k + 1) es d.2
    Prod.mk (d.1 :: rest.1) rest.2

def gsData (g : GS) : List Decl :=
  match g with
  | GS.mk _ _ _ d _ _ _ _ => d

/-- Prototypes of the generated closure bodies `f<k>(arg, self)`, so that any body may call any other. -/
def protosF (pre : String) (k : Nat) : List XExpr → List Decl
  | [] => []
  | _e :: es => Decl.externFunc (String.append pre (String.append "f" (Nat.repr k))) (String.append pre (String.append "f" (Nat.repr k)))
      Ty.ptr [Ty.ptr, Ty.ptr] :: protosF pre (k + 1) es

/-- Prototypes of the global constants `g<k>()`. -/
def protosG (pre : String) (k : Nat) : List XExpr → List Decl
  | [] => []
  | _e :: es => Decl.externFunc (String.append pre (String.append "g" (Nat.repr k))) (String.append pre (String.append "g" (Nat.repr k)))
      Ty.ptr [] :: protosG pre (k + 1) es

/-- The whole program as a module with the global names prefixed by `pre` (`pre` = "" is the program
on its own): data, prototypes, lifted functions, globals, and `pre`-prefixed `main_entry`. -/
def lowerProgramP (pre : String) : XProgram → Module
  | XProgram.mk fs gs entry caps tbl =>
    let f := funsOf 0 fs (GS.mk 0 [] [] [] [] (needFuns tbl fs #[]) tbl pre)
    let gl := globsOf 0 gs f.2
    let au := capsStmts caps gl.2
    let en := funDecl (String.append pre "main_entry") [] (List.append au.1 [St.eval (callE "nrt_auth_done" []), St.set "env0" (callE "nrt_env_nil" [])]) entry au.2
    Module.mk (List.append (revDecls (gsData en.2) [])
      (List.append (protosF pre 0 fs) (List.append (protosG pre 0 gs)
        (List.append f.1 (List.append gl.1 [en.1])))))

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
  | i, p :: ps => List.append (modDecls (lowerProgramP (String.append "p" (Nat.repr i)) p)) (batchDecls (i + 1) ps)

/-- Several programs as one C text: one prelude and every program's declarations, with distinct names
(WG-6324: the C backend agreement test compiles its whole corpus into one program per build). -/
def emitBatch (ps : List XProgram) : String := Text.renderPairwise (C.unit (Module.mk (batchDecls 0 ps)))

end Codegen.Backend
