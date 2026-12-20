import Codegen.Code
/-!
# `Codegen.Tail`: tail-call cycles as one function with a dispatch loop

Target-neutral (layer a of `docs/design/c-emitter.md`).  A C compiler is not obliged to turn a
tail call into a jump (GCC 13 has no `musttail`), so a cycle of functions that tail-call each
other grows the stack once per step.  This pass removes that growth for every cycle in a module.

* A **tail-call site** is a call whose value the caller returns at once.  The statements of a
  block end in one of `ret (call g args)`, `set x (call g args); ret (var x)` or
  `eval (call g args); retVoid`.  Dropping the caller's `set` is safe: nothing runs after the
  `ret`.  A site counts only when the callee's result type is the caller's.
* The sites form a graph over the module's functions (edges by link name).  Every strongly
  connected component with a cycle (one function reaching itself, or several reaching each
  other) becomes **one merged function** `<stem><g>`:
  - its parameters are a dispatch state `cyc_st : uint32`, then every member's parameters,
    renamed with the member's stem `m<k>_`;
  - its locals and labels are every member's, renamed the same way;
  - a stack object named in `shared` (the lowering's incoming-argument area) is declared once,
    sized as the largest of the members' copies, and is not renamed, so every member refers to
    the same bytes;
  - its entry block is a `switch` on `cyc_st` that jumps to the entry of member `k`;
  - a tail-call site of member `k` that calls member `k'` assigns the callee's parameters through
    temporaries (so swaps are correct), sets `cyc_st := k'` and jumps to the dispatch block.  The
    C stack does not grow for these steps.
* Each member keeps its name, link name, result type and parameters as an ordinary function (a
  **wrapper**) that calls the merged function with its own state and zeros for the other members'
  parameters.  Calls from outside the cycle go through the wrappers, so their signatures are the
  originals.  The merged function is declared before the first wrapper of its group.

Functions outside every cycle, and statements that are not tail-call sites, are unchanged.
-/
namespace Codegen
namespace Tail

/-! ## Helpers -/

def memStr (x : String) : List String → Bool
  | [] => false
  | y :: ys => if x = y then true else memStr x ys

def natEqB (a b : Nat) : Bool := if a = b then true else false

def maxNat (a b : Nat) : Nat := if a < b then b else a

def tyKey : Ty → Nat
  | .sint b => 1000 + b
  | .uint b => 2000 + b
  | .float b => 3000 + b
  | .ptr => 4000
  | .void => 5000
  | .agg _ => 6000
  | .fn _ _ => 7000
  | .sum _ => 8000
  | .array t => 10000 + tyKey t
  | .str => 9000
  | .big => 9100
  | .clo _ _ => 9500

/-- An aggregate's name; empty for every other type (no wildcard, for the ingest subset). -/
def aggNameOf : Ty → String
  | .sint _ => ""
  | .uint _ => ""
  | .float _ => ""
  | .ptr => ""
  | .void => ""
  | .agg n => n
  | .fn _ _ => ""
  | .sum n => n
  | .array t => aggNameOf t
  | .str => ""
  | .big => ""
  | .clo _ _ => ""

/-- Same type: equal keys, and for an aggregate the same name. -/
def tyEq (a b : Ty) : Bool :=
  if natEqB (tyKey a) (tyKey b) then (if memStr (aggNameOf a) [aggNameOf b] then true else false)
  else false

def isVoidTy (t : Ty) : Bool := natEqB (tyKey t) 5000

/-- The value under `key` in an association list, if any. -/
def assocStr {α : Type} (key : String) : List (String × α) → Option α
  | [] => none
  | (k, v) :: rest => if key = k then some v else assocStr key rest

def lenEq {α β : Type} (xs : List α) (ys : List β) : Bool := natEqB xs.length ys.length

/-- The member stem of member `k`: `m<k>_`. -/
def pfx (k : Nat) : String := String.append "m" (String.append (Nat.repr k) "_")

def ren (p : String) (sh : List String) (x : String) : String :=
  if memStr x sh then x else String.append p x

def lab (p : String) (l : String) : String := String.append p l

def mName (stem : String) (g : Nat) : String := String.append stem (Nat.repr g)

def zeroEx (t : Ty) : Ex :=
  match t with
  | .float b => .floatBits b 0
  | .ptr => .conv .ptr (.uint 64) (.int (.uint 64) 0)
  | .void => .int (.uint 8) 0
  | .sint _ => .int t 0
  | .uint _ => .int t 0
  | .agg n => .mkAgg n []
  | .fn _ _ => .conv .ptr (.uint 64) (.int (.uint 64) 0)
  | .sum n => .mkSum n "" []
  | .array t => .mkArr t []
  | .str => .strLit ""
  | .big => .bigOp .lit [.strLit "0"]
  | .clo _ _ => .mkClo t "" []

/-! ## Renaming a member's statements into the merged function -/

mutual
def renEx (p : String) (sh : List String) : Ex → Ex
  | .var x => .var (ren p sh x)
  | .int t v => .int t v
  | .floatBits b v => .floatBits b v
  | .bin op t a b => .bin op t (renEx p sh a) (renEx p sh b)
  | .cmp op t a b => .cmp op t (renEx p sh a) (renEx p sh b)
  | .bnot t a => .bnot t (renEx p sh a)
  | .conv t f a => .conv t f (renEx p sh a)
  | .bitcast t f a => .bitcast t f (renEx p sh a)
  | .sat t f a => .sat t f (renEx p sh a)
  | .sqrt t a => .sqrt t (renEx p sh a)
  | .load t a => .load t (renEx p sh a)
  | .offset a b => .offset (renEx p sh a) (renEx p sh b)
  | .addr x => .addr x
  | .call f args => .call f (renExs p sh args)
  | .select c a b => .select (renEx p sh c) (renEx p sh a) (renEx p sh b)
  | .funcRef f => .funcRef f
  | .callInd t f args => .callInd t (renEx p sh f) (renExs p sh args)
  | .mkAgg n fs => .mkAgg n (renExs p sh fs)
  | .field e f => .field (renEx p sh e) f
  | .mkSum n c fs => .mkSum n c (renExs p sh fs)
  | .mkArr t es => .mkArr t (renExs p sh es)
  | .arrLen a => .arrLen (renEx p sh a)
  | .arrGet t a i => .arrGet t (renEx p sh a) (renEx p sh i)
  | .arrSet t a i v => .arrSet t (renEx p sh a) (renEx p sh i) (renEx p sh v)
  | .arrPush t a v => .arrPush t (renEx p sh a) (renEx p sh v)
  | .arrMake t n v => .arrMake t (renEx p sh n) (renEx p sh v)
  | .arrSlice t a o n => .arrSlice t (renEx p sh a) (renEx p sh o) (renEx p sh n)
  | .arrConcat t a b => .arrConcat t (renEx p sh a) (renEx p sh b)
  | .strLit x => .strLit x
  | .strOp op args => .strOp op (renExs p sh args)
  | .bigOp op args => .bigOp op (renExs p sh args)
  | .recUpd n b fs => .recUpd n (renEx p sh b) (renFields p sh fs)
  | .mkClo t f caps => .mkClo t f (renExs p sh caps)
  | .callClo t f args => .callClo t (renEx p sh f) (renExs p sh args)

def renFields (p : String) (sh : List String) : List (String × Ex) → List (String × Ex)
  | [] => []
  | f :: fs => (f.1, renEx p sh f.2) :: renFields p sh fs

def renExs (p : String) (sh : List String) : List Ex → List Ex
  | [] => []
  | e :: es => renEx p sh e :: renExs p sh es
end

def renArms (p : String) : List Arm → List Arm
  | [] => []
  | (.mk v l) :: as => (.mk v (lab p l)) :: renArms p as

mutual
def renSt (p : String) (sh : List String) : St → St
  | .set x e => .set (ren p sh x) (renEx p sh e)
  | .store t a v => .store t (renEx p sh a) (renEx p sh v)
  | .eval e => .eval (renEx p sh e)
  | .copyBytes d a n => .copyBytes (renEx p sh d) (renEx p sh a) n
  | .zeroBytes d n => .zeroBytes (renEx p sh d) n
  | .trap c e => .trap (renEx p sh c) (renEx p sh e)
  | .goto l => .goto (lab p l)
  | .branch c t f => .branch (renEx p sh c) (lab p t) (lab p f)
  | .switch t e as d => .switch t (renEx p sh e) (renArms p as) (lab p d)
  | .ret e => .ret (renEx p sh e)
  | .retVoid => .retVoid
  | .unreachable => .unreachable
  | .ite c t e => .ite (renEx p sh c) (renSts p sh t) (renSts p sh e)
  | .sw t e as d => .sw t (renEx p sh e) (renSwArms p sh as) (renSts p sh d)
  | .loop l body => .loop (lab p l) (renSts p sh body)
  | .brk l => .brk (lab p l)
  | .cont l => .cont (lab p l)
  | .cases t e arms d => .cases t (renEx p sh e) (renCaseArms p sh arms) (renSts p sh d)
  | .fail e => .fail (renEx p sh e)

def renCaseArms (p : String) (sh : List String) :
    List (String × List String × List St) → List (String × List String × List St)
  | [] => []
  | arm :: rest => (arm.1, renBinders p sh arm.2.1, renSts p sh arm.2.2) :: renCaseArms p sh rest

def renBinders (p : String) (sh : List String) : List String → List String
  | [] => []
  | x :: xs => (if x = "" then x else ren p sh x) :: renBinders p sh xs

def renSts (p : String) (sh : List String) : List St → List St
  | [] => []
  | s :: ss => renSt p sh s :: renSts p sh ss

def renSwArms (p : String) (sh : List String) : List (Nat × List St) → List (Nat × List St)
  | [] => []
  | arm :: rest => (arm.1, renSts p sh arm.2) :: renSwArms p sh rest
end

/-! ## Tail-call sites -/

/-- The callee and arguments of a call expression. -/
def callOf : Ex → Option (String × List Ex)
  | .call g a => some (g, a)
  | .var _ => none
  | .int _ _ => none
  | .floatBits _ _ => none
  | .bin _ _ _ _ => none
  | .cmp _ _ _ _ => none
  | .bnot _ _ => none
  | .conv _ _ _ => none
  | .bitcast _ _ _ => none
  | .sat _ _ _ => none
  | .sqrt _ _ => none
  | .load _ _ => none
  | .offset _ _ => none
  | .addr _ => none
  | .select _ _ _ => none
  | .funcRef _ => none
  | .callInd _ _ _ => none
  | .mkAgg _ _ => none
  | .field _ _ => none
  | .mkSum _ _ _ => none
  | .mkArr _ _ => none
  | .arrLen _ => none
  | .arrGet _ _ _ => none
  | .arrSet _ _ _ _ => none
  | .arrPush _ _ _ => none
  | .arrMake _ _ _ => none
  | .arrSlice _ _ _ _ => none
  | .arrConcat _ _ _ => none
  | .strLit _ => none
  | .strOp _ _ => none
  | .bigOp _ _ => none
  | .recUpd _ _ _ => none
  | .mkClo _ _ _ => none
  | .callClo _ _ _ => none

def varName : Ex → Option String
  | .var x => some x
  | .int _ _ => none
  | .floatBits _ _ => none
  | .bin _ _ _ _ => none
  | .cmp _ _ _ _ => none
  | .bnot _ _ => none
  | .conv _ _ _ => none
  | .bitcast _ _ _ => none
  | .sat _ _ _ => none
  | .sqrt _ _ => none
  | .load _ _ => none
  | .offset _ _ => none
  | .addr _ => none
  | .call _ _ => none
  | .select _ _ _ => none
  | .funcRef _ => none
  | .callInd _ _ _ => none
  | .mkAgg _ _ => none
  | .field _ _ => none
  | .mkSum _ _ _ => none
  | .mkArr _ _ => none
  | .arrLen _ => none
  | .arrGet _ _ _ => none
  | .arrSet _ _ _ _ => none
  | .arrPush _ _ _ => none
  | .arrMake _ _ _ => none
  | .arrSlice _ _ _ _ => none
  | .arrConcat _ _ _ => none
  | .strLit _ => none
  | .strOp _ _ => none
  | .bigOp _ _ => none
  | .recUpd _ _ _ => none
  | .mkClo _ _ _ => none
  | .callClo _ _ _ => none

def asRet : St → Option Ex
  | .set _ _ => none
  | .store _ _ _ => none
  | .eval _ => none
  | .copyBytes _ _ _ => none
  | .zeroBytes _ _ => none
  | .trap _ _ => none
  | .goto _ => none
  | .branch _ _ _ => none
  | .switch _ _ _ _ => none
  | .ite _ _ _ => none
  | .sw _ _ _ _ => none
  | .loop _ _ => none
  | .brk _ => none
  | .cont _ => none
  | .ret e => some e
  | .retVoid => none
  | .unreachable => none
  | .cases _ _ _ _ => none
  | .fail _ => none

def asEval : St → Option Ex
  | .set _ _ => none
  | .store _ _ _ => none
  | .eval e => some e
  | .copyBytes _ _ _ => none
  | .zeroBytes _ _ => none
  | .trap _ _ => none
  | .goto _ => none
  | .branch _ _ _ => none
  | .switch _ _ _ _ => none
  | .ite _ _ _ => none
  | .sw _ _ _ _ => none
  | .loop _ _ => none
  | .brk _ => none
  | .cont _ => none
  | .ret _ => none
  | .retVoid => none
  | .unreachable => none
  | .cases _ _ _ _ => none
  | .fail _ => none

def asSet : St → Option (String × Ex)
  | .set x e => some (x, e)
  | .store _ _ _ => none
  | .eval _ => none
  | .copyBytes _ _ _ => none
  | .zeroBytes _ _ => none
  | .trap _ _ => none
  | .goto _ => none
  | .branch _ _ _ => none
  | .switch _ _ _ _ => none
  | .ite _ _ _ => none
  | .sw _ _ _ _ => none
  | .loop _ _ => none
  | .brk _ => none
  | .cont _ => none
  | .ret _ => none
  | .retVoid => none
  | .unreachable => none
  | .cases _ _ _ _ => none
  | .fail _ => none

def isRetVoid : St → Bool
  | .set _ _ => false
  | .store _ _ _ => false
  | .eval _ => false
  | .copyBytes _ _ _ => false
  | .zeroBytes _ _ => false
  | .trap _ _ => false
  | .goto _ => false
  | .branch _ _ _ => false
  | .switch _ _ _ _ => false
  | .ite _ _ _ => false
  | .sw _ _ _ _ => false
  | .loop _ _ => false
  | .brk _ => false
  | .cont _ => false
  | .ret _ => false
  | .retVoid => true
  | .unreachable => false
  | .cases _ _ _ _ => false
  | .fail _ => false

/-- The call a statement returns at once: `ret (call ..)`. -/
def retCallOf (s : St) : Option (String × List Ex) :=
  match asRet s with
  | none => none
  | some e => callOf e

/-- The two-statement forms ending a block: `eval (call ..); retVoid` and
`set x (call ..); ret (var x)`. -/
def tailPair (s r : St) : Option (List St × String × List Ex) :=
  match asEval s with
  | some e =>
    if isRetVoid r then
      (match callOf e with
       | none => none
       | some (g, a) => some ([], g, a))
    else none
  | none =>
    (match asSet s with
     | none => none
     | some (x, e) =>
       (match asRet r with
        | none => none
        | some rv =>
          (match callOf e with
           | none => none
           | some (g, a) =>
             (match varName rv with
              | none => none
              | some y => if x = y then some ([], g, a) else none))))

/-- A tail-call site that starts at statement `s` and runs to the end of the list. -/
def tailHere (s : St) : List St → Option (List St × String × List Ex)
  | [] =>
    (match retCallOf s with
     | none => none
     | some (g, a) => some ([], g, a))
  | r :: rest =>
    (match rest with
     | [] => tailPair s r
     | _ :: _ => none)

/-- The tail-call site that ends a statement list: the statements before it, the callee's C
name and the arguments.  The `set` of the caller's `set x (call ..); ret (var x)` is dropped. -/
def tailSplit : List St → Option (List St × String × List Ex)
  | [] => none
  | s :: rest =>
    (match tailSplit rest with
     | some (pre, g, a) => some (s :: pre, g, a)
     | none => tailHere s rest)

/-! ## Decls, functions and members -/

def _root_.Codegen.Var.name : Var → String
  | .mk x _ => x

def _root_.Codegen.Var.ty : Var → Ty
  | .mk _ t => t

def _root_.Codegen.Slot.name : Slot → String
  | .mk x _ _ => x

def _root_.Codegen.Func.nameOf : Func → String
  | .mk n _ _ _ _ _ _ _ => n

def _root_.Codegen.Func.linkOf : Func → String
  | .mk _ l _ _ _ _ _ _ => l

def _root_.Codegen.Func.retOf : Func → Ty
  | .mk _ _ r _ _ _ _ _ => r

def _root_.Codegen.Func.paramsOf : Func → List Var
  | .mk _ _ _ ps _ _ _ _ => ps

def _root_.Codegen.Func.localsOf : Func → List Var
  | .mk _ _ _ _ ls _ _ _ => ls

def _root_.Codegen.Func.slotsOf : Func → List Slot
  | .mk _ _ _ _ _ ss _ _ => ss

def _root_.Codegen.Func.entryOf : Func → String
  | .mk _ _ _ _ _ _ e _ => e

def _root_.Codegen.Func.blocksOf : Func → List Block
  | .mk _ _ _ _ _ _ _ bs => bs

/-- A defined function of the module, by its link name. -/
def funcByLink (l : String) : List Func → Option Func
  | [] => none
  | f :: fs => if l = f.linkOf then some f else funcByLink l fs

def declFunc : Decl → List Func
  | .func f => [f]
  | .externFunc _ _ _ _ => []
  | .externData _ _ => []
  | .data _ _ _ _ _ => []
  | .note _ => []
  | .aggregate _ _ => []
  | .sum _ _ => []

def funcsOfDecls : List Decl → List Func
  | [] => []
  | d :: ds => List.append (declFunc d) (funcsOfDecls ds)

/-- A declaration's C name and link name, for the functions and external functions it declares. -/
def declNames : Decl → List (String × String)
  | .func f => [(f.nameOf, f.linkOf)]
  | .externFunc n l _ _ => [(n, l)]
  | .externData _ _ => []
  | .data _ _ _ _ _ => []
  | .note _ => []
  | .aggregate _ _ => []
  | .sum _ _ => []

/-- C name to link name, for every function the module declares or defines. -/
def namesOf : List Decl → List (String × String)
  | [] => []
  | d :: ds => List.append (declNames d) (namesOf ds)

/-- One function of a merged group: link name, group, index in the group, the function. -/
inductive Member where
  | mk : String → Nat → Nat → Func → Member

def Member.link : Member → String
  | .mk l _ _ _ => l

def Member.group : Member → Nat
  | .mk _ g _ _ => g

def Member.index : Member → Nat
  | .mk _ _ k _ => k

def Member.func : Member → Func
  | .mk _ _ _ f => f

def memberOf (l : String) : List Member → Option Member
  | [] => none
  | m :: ms => if l = m.link then some m else memberOf l ms

/-! ## The call graph of tail-call sites -/

/-- The link names of the defined functions a block tail-calls with its result type. -/
def siteTargets (names : List (String × String)) (funcs : List Func) (ret : Ty) : List Block → List String
  | [] => []
  | (.mk _ body) :: bs =>
    List.append
      (match tailSplit body with
       | none => []
       | some (_, g, _) =>
         match assocStr g names with
         | none => []
         | some l =>
           match funcByLink l funcs with
           | none => []
           | some c => if tyEq c.retOf ret then [l] else [])
      (siteTargets names funcs ret bs)

def graphOf (names : List (String × String)) (funcs : List Func) : List Func → List (String × List String)
  | [] => []
  | f :: fs => (f.linkOf, siteTargets names funcs f.retOf f.blocksOf) :: graphOf names funcs fs

def succOf (g : List (String × List String)) (l : String) : List String :=
  match assocStr l g with
  | none => []
  | some s => s

def edgeCount : List (String × List String) → Nat
  | [] => 0
  | (_, s) :: rest => List.length s + edgeCount rest

/-- Nodes reachable from the frontier (the search has at most `2E + 2` pops: each pop either
finds a visited node or visits a new one, and the edges are `E`). -/
def bfs (g : List (String × List String)) : Nat → List String → List String → List String
  | 0, _, vis => vis
  | _ + 1, [], vis => vis
  | n + 1, x :: fr, vis =>
    if memStr x vis then bfs g n fr vis
    else bfs g n (List.append (succOf g x) fr) (x :: vis)

def reach (g : List (String × List String)) (l : String) : List String :=
  bfs g (2 * edgeCount g + 2) (succOf g l) []

/-- The members of the component of `l` among `links`, in their order. `rl` is `reach g l`. -/
def sccMembers (g : List (String × List String)) (l : String) (rl : List String) : List String → List String
  | [] => []
  | x :: xs =>
    if memStr x rl then
      (if memStr l (reach g x) then x :: sccMembers g l rl xs else sccMembers g l rl xs)
    else if l = x then x :: sccMembers g l rl xs
    else sccMembers g l rl xs

def keepOut (grp : List String) : List String → List String
  | [] => []
  | x :: xs => if memStr x grp then keepOut grp xs else x :: keepOut grp xs

/-- The cyclic components of the graph, each in module order. -/
def groupsGo (g : List (String × List String)) (all : List String) : Nat → List String → List (List String)
  | 0, _ => []
  | _ + 1, [] => []
  | n + 1, l :: ls =>
    if memStr l (reach g l) then
      (sccMembers g l (reach g l) all) :: groupsGo g all n (keepOut (sccMembers g l (reach g l) all) ls)
    else groupsGo g all n ls

/-- The members of group `gi` from the links of the group, with their functions. -/
def membersOf (funcs : List Func) (gi : Nat) : List String → Nat → List Member
  | [], _ => []
  | l :: ls, k =>
    match funcByLink l funcs with
    | none => membersOf funcs gi ls (k + 1)
    | some f => (Member.mk l gi k f) :: membersOf funcs gi ls (k + 1)

def allMembers (funcs : List Func) : List (List String) → Nat → List Member
  | [], _ => []
  | grp :: gs, gi => List.append (membersOf funcs gi grp 0) (allMembers funcs gs (gi + 1))

def membersIn (gi : Nat) : List Member → List Member
  | [] => []
  | m :: ms => if natEqB m.group gi then m :: membersIn gi ms else membersIn gi ms

/-! ## Rewriting a tail-call site into a jump -/

def calleeOf (names : List (String × String)) (ms : List Member) (g : String) : Option Member :=
  match assocStr g names with
  | none => none
  | some l => memberOf l ms

/-- The tail-call site of a block that is merged with `self`'s group: the statements before it,
the callee and the arguments.  The callee must be in the same group, return the same type and
take as many arguments as it has parameters. -/
def mergedSite (names : List (String × String)) (ms : List Member) (self : Member) (body : List St) :
    Option (List St × Member × List Ex) :=
  match tailSplit body with
  | none => none
  | some (pre, g, args) =>
    match calleeOf names ms g with
    | none => none
    | some c =>
      if natEqB c.group self.group && tyEq c.func.retOf self.func.retOf && lenEq args c.func.paramsOf
      then some (pre, c, args) else none

def tmpName (lbl : String) (j : Nat) : String :=
  String.append (String.append "cyc_t" lbl) (String.append "_" (Nat.repr j))

def assignTemps (lbl : String) (j : Nat) : List Ex → List St
  | [] => []
  | a :: as => (St.set (tmpName lbl j) a) :: assignTemps lbl (j + 1) as

/-- The callee's parameters, renamed into its member stem, from the temporaries. -/
def paramSets (lbl : String) (cp : String) (j : Nat) : List Var → List St
  | [] => []
  | v :: vs => (St.set (ren cp [] v.name) (Ex.var (tmpName lbl j))) :: paramSets lbl cp (j + 1) vs

def tempVars (lbl : String) (j : Nat) : List Var → List Var
  | [] => []
  | v :: vs => (Var.mk (tmpName lbl j) v.ty) :: tempVars lbl (j + 1) vs

/-- The statements of one renamed block with its tail-call site (if any) turned into jumps.
`lbl` is the block's renamed label. -/
def rewriteBlock (names : List (String × String)) (ms : List Member) (self : Member) (lbl : String)
    (body : List St) : List St :=
  match mergedSite names ms self body with
  | none => body
  | some (pre, c, args) =>
    List.append pre
      (List.append (assignTemps lbl 0 args)
        (List.append (paramSets lbl (pfx c.index) 0 c.func.paramsOf)
          [St.set "cyc_st" (Ex.int (Ty.uint 32) c.index), St.goto "cyc_dispatch"]))

/-- The temporaries a renamed block needs. -/
def siteTemps (names : List (String × String)) (ms : List Member) (self : Member) (lbl : String)
    (body : List St) : List Var :=
  match mergedSite names ms self body with
  | none => []
  | some (_, c, _) => tempVars lbl 0 c.func.paramsOf

/-! ## Merged functions and wrappers -/

def renVars (p : String) (sh : List String) : List Var → List Var
  | [] => []
  | (.mk x t) :: vs => (Var.mk (ren p sh x) t) :: renVars p sh vs

def renSlots (p : String) (sh : List String) : List Slot → List Slot
  | [] => []
  | (.mk x s a) :: ss => (Slot.mk (ren p sh x) s a) :: renSlots p sh ss

def allSlots : List Member → List Slot
  | [] => []
  | m :: ms => List.append m.func.slotsOf (allSlots ms)

def sizeOfNamed (x : String) : List Slot → Nat → Nat
  | [], acc => acc
  | (.mk y s _) :: rest, acc => sizeOfNamed x rest (if x = y then maxNat acc s else acc)

def alignOfNamed (x : String) : List Slot → Nat → Nat
  | [], acc => acc
  | (.mk y _ a) :: rest, acc => alignOfNamed x rest (if x = y then maxNat acc a else acc)

def hasNamed (x : String) : List Slot → Bool
  | [] => false
  | (.mk y _ _) :: rest => if x = y then true else hasNamed x rest

/-- The shared stack objects: one per name in `shared` that some member declares, sized and
aligned as the largest of those declarations. -/
def sharedSlots (shared : List String) (all : List Slot) : List Slot :=
  match shared with
  | [] => []
  | x :: xs =>
    if hasNamed x all then
      (Slot.mk x (sizeOfNamed x all 1) (alignOfNamed x all 1)) :: sharedSlots xs all
    else sharedSlots xs all

/-- The stack objects of a member other than the shared ones (those are declared once). -/
def dropShared (shared : List String) : List Slot → List Slot
  | [] => []
  | (.mk x s a) :: ss => if memStr x shared then dropShared shared ss else (Slot.mk x s a) :: dropShared shared ss

def memberSlots (shared : List String) : List Member → List Slot
  | [] => []
  | m :: ms =>
    List.append (renSlots (pfx m.index) shared (dropShared shared m.func.slotsOf)) (memberSlots shared ms)

/-- The merged function's parameters: the state, then every member's, renamed. -/
def memberParams : List Member → List Var
  | [] => []
  | m :: ms => List.append (renVars (pfx m.index) [] m.func.paramsOf) (memberParams ms)

def mergedParams (grp : List Member) : List Var :=
  Var.mk "cyc_st" (Ty.uint 32) :: memberParams grp

def memberLocals (shared : List String) : List Member → List Var
  | [] => []
  | m :: ms => List.append (renVars (pfx m.index) shared m.func.localsOf) (memberLocals shared ms)

def blockTemps (names : List (String × String)) (ms : List Member) (self : Member) (p : String)
    (sh : List String) : List Block → List Var
  | [] => []
  | (.mk l body) :: bs =>
    List.append (siteTemps names ms self (lab p l) (renSts p sh body))
      (blockTemps names ms self p sh bs)

/-- The temporaries of every member's tail-call sites. -/
def memberTemps (names : List (String × String)) (ms : List Member) (shared : List String) : List Member → List Var
  | [] => []
  | m :: rest =>
    List.append (blockTemps names ms m (pfx m.index) shared m.func.blocksOf)
      (memberTemps names ms shared rest)

def blockList (names : List (String × String)) (ms : List Member) (self : Member) (p : String)
    (sh : List String) : List Block → List Block
  | [] => []
  | (.mk l body) :: bs =>
    let lbl := lab p l
    (Block.mk lbl (rewriteBlock names ms self lbl (renSts p sh body))) :: blockList names ms self p sh bs

/-- Every member's blocks: renamed, with their tail-call sites turned into jumps. -/
def memberBlocks (names : List (String × String)) (ms : List Member) (shared : List String) :
    List Member → List Block
  | [] => []
  | m :: rest =>
    List.append (blockList names ms m (pfx m.index) shared m.func.blocksOf)
      (memberBlocks names ms shared rest)

def dispatchArms : List Member → List Arm
  | [] => []
  | m :: ms => (Arm.mk m.index (lab (pfx m.index) m.func.entryOf)) :: dispatchArms ms

/-- The merged function of group `gi` (its members `grp`; `ms` is every member of every group). -/
def mergedFunc (stem : String) (shared : List String) (names : List (String × String)) (ms : List Member)
    (gi : Nat) (grp : List Member) : Func :=
  let name := mName stem gi
  match grp with
  | [] => Func.mk name name Ty.void [] [] [] "cyc_dispatch" []
  | m0 :: _ =>
    let dispatch := Block.mk "cyc_dispatch"
      [St.switch (Ty.uint 32) (Ex.var "cyc_st") (dispatchArms grp) "cyc_bad"]
    let bad := Block.mk "cyc_bad" [St.unreachable]
    Func.mk name name m0.func.retOf (mergedParams grp)
      (List.append (memberLocals shared grp) (memberTemps names ms shared grp))
      (List.append (sharedSlots shared (allSlots grp)) (memberSlots shared grp))
      "cyc_dispatch"
      (dispatch :: bad :: memberBlocks names ms shared grp)

def argsOf (own : Bool) : List Var → List Ex
  | [] => []
  | v :: vs => (if own then Ex.var v.name else zeroEx v.ty) :: argsOf own vs

/-- The merged call's arguments for member `k`'s wrapper: its own parameters, zeros for the rest. -/
def wrapperArgs (k : Nat) : List Member → List Ex
  | [] => []
  | m :: ms => List.append (argsOf (natEqB m.index k) m.func.paramsOf) (wrapperArgs k ms)

/-- The wrapper of member `self`: the member's own signature, calling the merged function. -/
def wrapperOf (stem : String) (grp : List Member) (self : Member) : Func :=
  let call := Ex.call (mName stem self.group) (Ex.int (Ty.uint 32) self.index :: wrapperArgs self.index grp)
  let body := if isVoidTy self.func.retOf then [St.eval call, St.retVoid] else [St.ret call]
  Func.mk self.func.nameOf self.func.linkOf self.func.retOf self.func.paramsOf [] [] "w_entry"
    [Block.mk "w_entry" body]

/-- One declaration of the output: a function of a group becomes its wrapper, preceded (for the
group's first member) by the `extern` declaration of the merged function. -/
def outDecl (stem : String) (shared : List String) (names : List (String × String)) (ms : List Member) :
    Decl → List Decl
  | .func f =>
    (match memberOf f.linkOf ms with
     | none => [Decl.func f]
     | some m =>
       let grp := membersIn m.group ms
       let mf := mergedFunc stem shared names ms m.group grp
       let decl :=
         if natEqB m.index 0 then [Decl.externFunc mf.nameOf mf.nameOf mf.retOf (List.map Var.ty mf.paramsOf)]
         else []
       List.append decl [Decl.func (wrapperOf stem grp m)])
  | .externFunc n l r p => [Decl.externFunc n l r p]
  | .externData n l => [Decl.externData n l]
  | .data n l b a m => [Decl.data n l b a m]
  | .note t => [Decl.note t]
  | .aggregate n fs => [Decl.aggregate n fs]
  | .sum n cs => [Decl.sum n cs]

def outDecls (stem : String) (shared : List String) (names : List (String × String)) (ms : List Member) :
    List Decl → List Decl
  | [] => []
  | d :: ds => List.append (outDecl stem shared names ms d) (outDecls stem shared names ms ds)

/-- The merged functions of the groups `gi`, `gi + 1`, ... (`n` of them). -/
def mergedDecls (stem : String) (shared : List String) (names : List (String × String)) (ms : List Member) :
    Nat → Nat → List Decl
  | _, 0 => []
  | gi, n + 1 =>
    (Decl.func (mergedFunc stem shared names ms gi (membersIn gi ms))) ::
      mergedDecls stem shared names ms (gi + 1) n

def linksOf : List Func → List String
  | [] => []
  | f :: fs => f.linkOf :: linksOf fs

/-- The module with its tail-call cycles merged.  `stem` names the merged functions
(`stem` followed by the group number); `shared` names the stack objects every member
declares under the same name and that must be the same storage in the merged function. -/
def lift (stem : String) (shared : List String) (m : Module) : Module :=
  match m with
  | .mk ds =>
    let names := namesOf ds
    let funcs := funcsOfDecls ds
    let g := graphOf names funcs funcs
    let links := linksOf funcs
    let groups := groupsGo g links (List.length links) links
    let ms := allMembers funcs groups 0
    Module.mk (List.append (outDecls stem shared names ms ds)
      (mergedDecls stem shared names ms 0 (List.length groups)))

end Tail
end Codegen
