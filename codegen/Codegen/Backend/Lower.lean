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
  | GS.mk _ _ _ _ o => o

def gsWithOut (g : GS) (o : List St) : GS :=
  match g with
  | GS.mk n l sl d _ => GS.mk n l sl d o

def emitSt (s : St) (g : GS) : GS :=
  match g with
  | GS.mk n l sl d o => GS.mk n l sl d (s :: o)

def addSlot (s : Slot) (g : GS) : GS :=
  match g with
  | GS.mk n l sl d o => GS.mk n l (s :: sl) d o

def addData (d : Decl) (g : GS) : GS :=
  match g with
  | GS.mk n l sl ds o => GS.mk n l sl (d :: ds) o

/-- A fresh name with `pfx`, not yet a variable. -/
def freshN (pfx : String) (g : GS) : Prod String GS :=
  match g with
  | GS.mk n l sl d o => Prod.mk (String.append pfx (Nat.repr n)) (GS.mk (n + 1) l sl d o)

/-- A fresh pointer-typed temporary. -/
def fresh (pfx : String) (g : GS) : Prod String GS :=
  match g with
  | GS.mk n l sl d o =>
    let name := String.append pfx (Nat.repr n)
    Prod.mk name (GS.mk (n + 1) (Var.mk name Ty.ptr :: l) sl d o)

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

/-! ## Expressions -/

mutual
/-- Lower `e` with environment variable `env`: its value is left in the returned variable. -/
def lowerE : XExpr → String → GS → Prod String GS
  | XExpr.vr i, env, g =>
      let t := fresh "t" g
      Prod.mk t.1 (emitSt (St.set t.1 (callE "nrt_nth" [vx env, u64 i])) t.2)
  | XExpr.lt l, _, g => lowerLit l g
  | XExpr.clo f, env, g =>
      let t := fresh "t" g
      Prod.mk t.1 (emitSt (St.set t.1 (callE "nrt_clo"
        [u64 f, Ex.funcRef (String.append "f" (Nat.repr f)), vx env])) t.2)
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
      Prod.mk t.1 (emitSt (St.set t.1 (callE (String.append "g" (Nat.repr k)) [])) t.2)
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
      let arms := lowerArms alts 0 ps.1 env res.1 res.2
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
def lowerArms : List XExpr → Nat → String → String → String → GS → Prod (List (Nat × List St)) GS
  | [], _, _, _, _, g => Prod.mk [] g
  | alt :: alts, k, vs, env, res, g =>
    let e := fresh "e" g
    let bind := St.set e.1 (callE "nrt_bind" [vx vs, vx env])
    let arm := armOf [bind] alt e.1 res e.2
    let rest := lowerArms alts (k + 1) vs env res arm.2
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

/-- One capability: `nrt_auth_cap(kind, scope)` (0 any, 1 unscoped, 2 path), then its components. -/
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
  | GS.mk n _ _ d _ =>
    let g0 := emitAll inits (GS.mk n [Var.mk "env0" Ty.ptr] [] d [])
    let r := lowerE body "env0" g0
    let sts := List.append (revSts (gsOut r.2) []) [St.ret (vx r.1)]
    match r.2 with
    | GS.mk n2 locals slots d2 _ =>
      Prod.mk (Decl.func (Func.mk name name Ty.ptr params locals slots "e" [Block.mk "e" sts]))
        (GS.mk n2 [] [] d2 [])

def funsOf (k : Nat) : List XExpr → GS → Prod (List Decl) GS
  | [], g => Prod.mk [] g
  | f :: fs, g =>
    let d := funDecl (String.append "f" (Nat.repr k))
      [Var.mk "arg" Ty.ptr, Var.mk "self" Ty.ptr]
      [St.set "env0" (callE "nrt_env_fun" [vx "arg", vx "self"])] f g
    let rest := funsOf (k + 1) fs d.2
    Prod.mk (d.1 :: rest.1) rest.2

def globsOf (k : Nat) : List XExpr → GS → Prod (List Decl) GS
  | [], g => Prod.mk [] g
  | e :: es, g =>
    let d := funDecl (String.append "g" (Nat.repr k)) []
      [St.set "env0" (callE "nrt_env_nil" [])] e g
    let rest := globsOf (k + 1) es d.2
    Prod.mk (d.1 :: rest.1) rest.2

def gsData (g : GS) : List Decl :=
  match g with
  | GS.mk _ _ _ d _ => d

/-- Prototypes of the generated closure bodies `f<k>(arg, self)`, so that any body may call any other. -/
def protosF (k : Nat) : List XExpr → List Decl
  | [] => []
  | _e :: es => Decl.externFunc (String.append "f" (Nat.repr k)) (String.append "f" (Nat.repr k))
      Ty.ptr [Ty.ptr, Ty.ptr] :: protosF (k + 1) es

/-- Prototypes of the global constants `g<k>()`. -/
def protosG (k : Nat) : List XExpr → List Decl
  | [] => []
  | _e :: es => Decl.externFunc (String.append "g" (Nat.repr k)) (String.append "g" (Nat.repr k))
      Ty.ptr [] :: protosG (k + 1) es

/-- The whole program as a module: data, prototypes, lifted functions, globals, and `main_entry`. -/
def lowerProgram : XProgram → Module
  | XProgram.mk fs gs entry caps =>
    let f := funsOf 0 fs (GS.mk 0 [] [] [] [])
    let gl := globsOf 0 gs f.2
    let au := capsStmts caps gl.2
    let en := funDecl "main_entry" [] (List.append au.1 [St.set "env0" (callE "nrt_env_nil" [])]) entry au.2
    Module.mk (List.append (revDecls (gsData en.2) [])
      (List.append (protosF 0 fs) (List.append (protosG 0 gs)
        (List.append f.1 (List.append gl.1 [en.1])))))

/-- The C text of a program: the printer's prelude and the declarations, as one string. -/
def emitC (p : XProgram) : String := Text.renderPairwise (C.unit (lowerProgram p))

end Codegen.Backend
