import NynPlugin.Mir
import Codegen.C
import Codegen.Tail
/-!
# `NynPlugin.Lower`: nyn MIR → `Codegen.Code` (plugin, source side)

Lowers one `NynPlugin.Fn` to target-neutral declarations.  Everything nyn-specific lives here:
the opcode and terminator codes of NMIR v1, the meaning of each instruction's `aux` byte and of
its operand slots, the defined-trap protocol and the runtime's ABI.  None of it is taken from
NMIR v1 itself (the format leaves it out of band): it follows nyn's own definitions at the NMIR v1
pin (`C:\dev\rho\.claude\worktrees\wg-6233`):

* opcode shapes and operand roles: `crates/nyn-mir/src/opcodes.rs`;
* `aux` vocabularies (`IntArith`, `FloatArith`, `Compare`, `BitOp`, `ShiftOp`, `CheckKind` with
  its operand counts `[1, 2, 2, 1, 1, 1, 0]`): `crates/nyn-mir/src/operators.rs`;
* the meaning of each opcode and terminator as nyn's own LLVM emitter gives it (the semantics
  the golden executables were built with): `modules/nyn-llvm/src/{ops,checks,calls,lower}.rs`.
  In particular: integer arithmetic wraps; shift amounts are masked to `width - 1` (a guard
  precedes every unproven shift); float-to-integer saturates; a `mask` is a byte holding 0/1;
  block parameters are assigned on each edge, in parallel; a `runtime-check` fails when its
  one operand is zero, or when its subject is at or above its bound (unsigned, at the subject's
  width), and then calls `nyn_trap(i32 check, ptr site, i64 subject, i64 bound)`; a `trap`
  terminator is the same call with no site.

Tail calls (49) and the incoming-argument area (50) (design note §4.2, §5):

* `tail-call` is an ordinary call. Nyn's tail-call cycles are the strongly connected components
  of the tail-call graph; their members are merged into one C function with a dispatch loop by
  the target-neutral pass `Codegen.Tail.lift` (applied to the whole module in `emitC`). A tail
  call is a call whose result the block returns at once, which the pass recognises.
* `incoming-address` is `area + immediate`, where `area` is the cycle's incoming-argument area:
  the nyn-llvm backend passes the area of a `tailcc` member as its last argument and a
  `musttail` call hands it on (`modules/nyn-llvm/src/calls.rs`). Here every function that uses
  it declares a stack object `area` of the tail reserve's aggregate bytes (at least 16, aligned
  16); the pass declares the members' `area` once, as the largest of them, so all members of a
  cycle address the same bytes. The valley's 54 users are all cycle members. A function outside a
  cycle that uses it gets its own `area` of the same size; nyn's stand-in for it also holds the
  copies of its incoming aggregates, which this lowering does not size (no such function exists in
  the valley).

Not lowered (they produce a C identifier `ECG_REFUSED_OPCODE_<n>` that does not compile, so a
function using them fails loudly): vector opcodes (34..48, unused by the valley).
-/
namespace NynPlugin

open Codegen

/-! ## Helpers

The tables a lowering looks up by index (registers, symbols, signatures, blocks, statics) are
`Array`s inside `Ctx`, so each lookup is one `arrGet` (WG-6258).  The input carries them as
`List`s, because the value encoding of the committed input has no array form; `lowerFn` converts
each table once, which is linear in its size.  Iteration over the tables stays on the lists. -/

def memNat (x : Nat) : List Nat → Bool
  | [] => false
  | y :: ys => if x = y then true else memNat x ys

def name (p : String) (n : Nat) : String := String.append p (Nat.repr n)

def name2 (p : String) (a : Nat) (q : String) (b : Nat) : String :=
  String.append (name p a) (name q b)

/-! ## Types -/

/-- A register's type: a `mask` (1 bit) is held in a byte, as nyn's emitters hold it. -/
def clsTy (b : Nat) : Cls → Ty
  | .int => if b = 1 then .uint 8 else .uint b
  | .float => .float b
  | .ptr => .ptr

def repTy : Rep → Ty
  | .mk c b => clsTy b c

def retTy : Ret → Ty
  | .none => .void
  | .direct r => repTy r
  | .indirect => .ptr

/-- A number per type, equal exactly for equal types (avoids a wildcard match). -/
def tyCode : Ty → Nat
  | .sint b => 1000 + b
  | .uint b => 2000 + b
  | .float b => 3000 + b
  | .ptr => 4000
  | .void => 5000
  | .agg _ => 6000
  | .fn _ _ => 7000
  | .sum _ => 8000
  | .array t => 10000 + tyCode t
  | .str => 9000
  | .big => 9100
  | .clo _ _ => 9500

def tyEq (a b : Ty) : Bool := tyCode a = tyCode b

def isPtr (t : Ty) : Bool := tyCode t = 4000

def isFloat (t : Ty) : Bool := tyCode t > 3000 && tyCode t < 4000

def u8 : Ty := .uint 8
def u64 : Ty := .uint 64
def s64 : Ty := .sint 64

/-- nyn-llvm's `coerce`: the same value at another register type (pointer ↔ integer, integer
truncation / zero extension); a float and an integer of one width are reinterpreted. -/
def coerce (fr to : Ty) (e : Ex) : Ex :=
  if tyEq fr to then e
  else if isFloat fr && !isFloat to && fr.bits = to.bits then .bitcast to fr e
  else if isFloat to && !isFloat fr && fr.bits = to.bits then .bitcast to fr e
  else .conv to fr e

/-! ## Context -/

inductive Ctx where
  /-- function index, register reprs, symbols, signatures, blocks (arrays, indexed), result. -/
  | mk : Nat → Array Rep → Array Sym → Array Sig → Array Block → Ret → Ctx

def Ctx.k : Ctx → Nat | .mk k _ _ _ _ _ => k
def Ctx.regs : Ctx → Array Rep | .mk _ r _ _ _ _ => r
def Ctx.syms : Ctx → Array Sym | .mk _ _ s _ _ _ => s
def Ctx.sigs : Ctx → Array Sig | .mk _ _ _ g _ _ => g
def Ctx.blocks : Ctx → Array Block | .mk _ _ _ _ b _ => b
def Ctx.ret : Ctx → Ret | .mk _ _ _ _ _ r => r

def regTy (c : Ctx) (r : Nat) : Ty :=
  match c.regs[r]? with
  | some rp => repTy rp
  | none => u64

def reg (r : Nat) : String := name "r" r

def rd (r : Nat) : Ex := .var (reg r)

def readAs (c : Ctx) (r : Nat) (ty : Ty) : Ex := coerce (regTy c r) ty (rd r)

def setAs (c : Ctx) (d : Nat) (ty : Ty) (e : Ex) : St := .set (reg d) (coerce ty (regTy c d) e)

def zeroOf (ty : Ty) : Ex := .int ty 0

/-- `r != 0` (null for a pointer), as a `mask`. -/
def nonZero (c : Ctx) (r : Nat) : Ex :=
  let ty := regTy c r
  if isPtr ty then .cmp .ne u64 (.conv u64 .ptr (rd r)) (zeroOf u64)
  else .cmp .ne ty (rd r) (zeroOf ty)

def isZero (c : Ctx) (r : Nat) : Ex :=
  let ty := regTy c r
  if isPtr ty then .cmp .eq u64 (.conv u64 .ptr (rd r)) (zeroOf u64)
  else .cmp .eq ty (rd r) (zeroOf ty)

/-- A value as the 64-bit word the trap reporter receives (zero-extended; a pointer's address). -/
def word (c : Ctx) (r : Nat) : Ex :=
  let ty := regTy c r
  if tyEq ty u64 then rd r else .conv u64 ty (rd r)

def trapName (c : Ctx) : String := name2 "f" c.k "_trap" 0

def symExtern (c : Ctx) (slot : Nat) : String := name2 "f" c.k "_X" slot
def symFunc (c : Ctx) (slot : Nat) : String := name2 "f" c.k "_F" slot
def staticName (c : Ctx) (i : Nat) : String := name2 "f" c.k "_D" i

/-- The address a symbol slot names: a static this function defines, or an external symbol. -/
def symData : Option Sym → Option Nat
  | none => none
  | some (.mk _ _ d) => d

def symAddr (c : Ctx) (slot : Nat) : Ex :=
  match symData (c.syms[slot]?) with
  | some d => .addr (staticName c d)
  | none => .addr (symExtern c slot)

/-- `base + displacement` as an address (no addition for a zero displacement). -/
def addrOf (c : Ctx) (base : Nat) (imm : Int) : Ex :=
  let p := readAs c base .ptr
  if imm = 0 then p else .offset p (.int s64 (wrapInt 64 imm))

/-! ## Instructions -/

def opt (o : Option Nat) : Nat := match o with | some n => n | none => 0

def intArith (c : Ctx) (aux d a b : Nat) : St :=
  let ty := regTy c d
  let w := ty.bits
  let x := readAs c a ty
  let y := readAs c b ty
  let sty := Ty.sint w
  let signed (op : BinOp) : Ex := .conv ty sty (.bin op sty (.conv sty ty x) (.conv sty ty y))
  let e : Ex :=
    if aux = 0 then .bin .add ty x y
    else if aux = 1 then .bin .sub ty x y
    else if aux = 2 then .bin .mul ty x y
    else if aux = 3 then signed .div
    else if aux = 4 then .bin .div ty x y
    else if aux = 5 then signed .rem
    else .bin .rem ty x y
  .set (reg d) e

def floatArith (c : Ctx) (aux d a b : Nat) : St :=
  let ty := regTy c d
  let op : BinOp := if aux = 0 then .add else if aux = 1 then .sub else if aux = 2 then .mul else .div
  .set (reg d) (.bin op ty (readAs c a ty) (readAs c b ty))

/-- `Compare` codes 0..11: eq ne slt sle sgt sge ult ule ugt uge ord uno (ord/uno read as eq/ne
on integers, as nyn-llvm's `INT_PREDICATES`). -/
def intCompare (c : Ctx) (aux d a b : Nat) : St :=
  let lt0 := regTy c a
  let lt := if isPtr lt0 then u64 else lt0
  let x := coerce lt0 lt (rd a)
  let y := readAs c b lt
  let sty := Ty.sint lt.bits
  let sx := Ex.conv sty lt x
  let sy := Ex.conv sty lt y
  let e : Ex :=
    if aux = 0 then .cmp .eq lt x y
    else if aux = 1 then .cmp .ne lt x y
    else if aux = 2 then .cmp .lt sty sx sy
    else if aux = 3 then .cmp .le sty sx sy
    else if aux = 4 then .cmp .gt sty sx sy
    else if aux = 5 then .cmp .ge sty sx sy
    else if aux = 6 then .cmp .lt lt x y
    else if aux = 7 then .cmp .le lt x y
    else if aux = 8 then .cmp .gt lt x y
    else if aux = 9 then .cmp .ge lt x y
    else if aux = 10 then .cmp .eq lt x y
    else .cmp .ne lt x y
  setAs c d u8 e

/-- nyn-llvm's `FLOAT_PREDICATES`: orderings ordered whatever their signedness, `==` ordered,
`!=` unordered-or-unequal, `ord`, `uno`. -/
def floatCompare (c : Ctx) (aux d a b : Nat) : St :=
  let ty := regTy c a
  let x := rd a
  let y := readAs c b ty
  let op : CmpOp :=
    if aux = 0 then .eq else if aux = 1 then .ne
    else if aux = 2 then .lt else if aux = 3 then .le else if aux = 4 then .gt else if aux = 5 then .ge
    else if aux = 6 then .lt else if aux = 7 then .le else if aux = 8 then .gt else if aux = 9 then .ge
    else if aux = 10 then .ord else .uno
  setAs c d u8 (.cmp op ty x y)

def shift (c : Ctx) (aux d a b : Nat) : St :=
  let ty := regTy c d
  let w := ty.bits
  let v := readAs c a ty
  let amt := Ex.bin .band ty (readAs c b ty) (.int ty (w - 1))
  let sty := Ty.sint w
  let e : Ex :=
    if aux = 0 then .bin .shl ty v amt
    else if aux = 1 then .bin .shr ty v amt
    else .conv ty sty (.bin .shr sty (.conv sty ty v) (.conv sty ty amt))
  .set (reg d) e

/-- `base + index * immediate`, the index sign-extended to 64 bits, the product wrapping. -/
def elementAddress (c : Ctx) (d a b : Nat) (imm : Int) : St :=
  let ity := regTy c b
  let w := ity.bits
  let wd : Ex := if w < 64 then .conv u64 (.sint w) (rd b) else .conv u64 ity (rd b)
  let scaled := Ex.bin .mul u64 wd (.int u64 (wrapInt 64 imm))
  setAs c d .ptr (.offset (readAs c a .ptr) (.conv s64 u64 scaled))

def zipArgs (c : Ctx) : List Nat → List Rep → List Ex
  | [], _ => []
  | r :: rs, ps =>
    match ps with
    | [] => []
    | p :: ps' => readAs c r (repTy p) :: zipArgs c rs ps'

def call (c : Ctx) (dest : Option Nat) (sym sig : Nat) (args : List Nat) : List St :=
  match c.sigs[sig]? with
  | some (.mk ps ret) =>
    let e := Ex.call (symFunc c sym) (zipArgs c args ps)
    match dest with
    | none => [.eval e]
    | some d =>
      match ret with
      | .none => [.eval e]
      | .direct rp => [setAs c d (repTy rp) e]
      | .indirect => [setAs c d .ptr e]
  | none => [.eval (.var "ECG_REFUSED_CALL_WITHOUT_SIGNATURE")]

/-- `CheckKind::OPERANDS`. -/
def checkOperands (kind : Nat) : Nat :=
  if kind = 0 then 1 else if kind = 1 then 2 else if kind = 2 then 2
  else if kind = 3 then 1 else if kind = 4 then 1 else if kind = 5 then 1 else 0

def runtimeCheck (c : Ctx) (kind : Nat) (sym : Option Nat) (a b : Option Nat) : St :=
  let site : Ex := match sym with
    | some slot => symAddr c slot
    | none => .conv .ptr u64 (zeroOf u64)
  let n := checkOperands kind
  let report (subj bound : Ex) : Ex := .call (trapName c) [.int (.sint 32) kind, site, subj, bound]
  let always := St.trap (.int u8 1) (report (zeroOf u64) (zeroOf u64))
  match a with
  | none => always
  | some x =>
    if n = 1 then .trap (isZero c x) (report (word c x) (zeroOf u64))
    else if n = 2 then
      match b with
      | none => always
      | some y =>
        let t0 := regTy c x
        let t := if isPtr t0 then u64 else t0
        .trap (.cmp .ge t (coerce t0 t (rd x)) (readAs c y t)) (report (word c x) (word c y))
    else always

def refused (op : Nat) : St := .eval (.var (name "ECG_REFUSED_OPCODE_" op))

/-- One instruction (NMIR v1 opcode codes). -/
def inst (c : Ctx) : Inst → List St
  | .mk op dest o0 o1 o2 imm sym stk sig args aux =>
    let d := opt dest
    let a := opt o0
    let b := opt o1
    if op = 0 then
      let ty := regTy c d
      if isPtr ty then [.set (reg d) (.conv .ptr u64 (.int u64 (wrapInt 64 imm)))]
      else [.set (reg d) (.int ty (wrapInt ty.bits imm))]
    else if op = 1 then
      let ty := regTy c d
      [.set (reg d) (.floatBits ty.bits (wrapInt ty.bits imm))]
    else if op = 2 then [setAs c d .ptr (symAddr c (opt sym))]
    else if op = 3 then [setAs c d .ptr (.var (name "s" (opt stk)))]
    else if op = 4 then [.set (reg d) (readAs c a (regTy c d))]
    else if op = 5 then [.set (reg d) (.load (regTy c d) (addrOf c a imm))]
    else if op = 6 then [.store (regTy c a) (addrOf c b imm) (rd a)]
    else if op = 7 then [.set (reg d) (.conv (regTy c d) (.sint (regTy c a).bits) (rd a))]
    else if op = 8 then [.set (reg d) (.conv (regTy c d) (regTy c a) (rd a))]
    else if op = 9 then [.set (reg d) (.conv (regTy c d) (regTy c a) (rd a))]
    else if op = 10 then [.set (reg d) (.conv (regTy c d) (.sint (regTy c a).bits) (rd a))]
    else if op = 11 then [.set (reg d) (.conv (regTy c d) (.uint (regTy c a).bits) (rd a))]
    else if op = 12 then
      let w := (regTy c d).bits
      [.set (reg d) (.conv (regTy c d) (.sint w) (.sat (.sint w) (regTy c a) (rd a)))]
    else if op = 13 then [.set (reg d) (.sat (regTy c d) (regTy c a) (rd a))]
    else if op = 14 then [.set (reg d) (.conv (regTy c d) (regTy c a) (rd a))]
    else if op = 15 then
      let fr := regTy c a
      let to := regTy c d
      if tyEq fr to then [.set (reg d) (rd a)] else [.set (reg d) (.bitcast to fr (rd a))]
    else if op = 16 then [intArith c aux d a b]
    else if op = 17 then [floatArith c aux d a b]
    else if op = 18 then [intCompare c aux d a b]
    else if op = 19 then [floatCompare c aux d a b]
    else if op = 20 then [setAs c d u8 (nonZero c a)]
    else if op = 21 then
      let ty := regTy c d
      let bop : BinOp := if aux = 0 then .band else if aux = 1 then .bor else .bxor
      [.set (reg d) (.bin bop ty (readAs c a ty) (readAs c b ty))]
    else if op = 22 then
      let ty := regTy c d
      [.set (reg d) (.bnot ty (readAs c a ty))]
    else if op = 23 then [shift c aux d a b]
    else if op = 24 then [setAs c d .ptr (addrOf c a imm)]
    else if op = 25 then [elementAddress c d a b imm]
    else if op = 26 then [elementAddress c d a b imm]
    else if op = 27 then [.copyBytes (readAs c a .ptr) (readAs c b .ptr) (Int.toNat imm)]
    else if op = 28 then [.zeroBytes (readAs c a .ptr) (Int.toNat imm)]
    else if op = 29 then call c dest (opt sym) (opt sig) args
    else if op = 30 then [runtimeCheck c aux sym o0 o1]
    else if op = 31 then []
    else if op = 32 then []
    else if op = 33 then
      let ty := regTy c d
      [.set (reg d) (.sqrt ty (readAs c a ty))]
    else if op = 51 then
      let ty := regTy c d
      [.set (reg d) (.select (nonZero c (opt o0)) (readAs c (opt o1) ty) (readAs c (opt o2) ty))]
    else if op = 49 then call c dest (opt sym) (opt sig) args
    else if op = 50 then [setAs c d .ptr (.offset (.var "area") (.int s64 (wrapInt 64 imm)))]
    else [refused op]

def insts (c : Ctx) : List Inst → List St
  | [] => []
  | i :: is => List.append (inst c i) (insts c is)

/-! ## Terminators and edges -/

def blockParams (c : Ctx) (i : Nat) : List Nat :=
  match c.blocks[i]? with
  | some (.mk ps _ _) => ps
  | none => []

def edgeLabel (c : Ctx) (pred slot target : Nat) : String :=
  match blockParams c target with
  | [] => name "b" target
  | _ :: _ => name2 "e" pred "_" slot

def temp (pred slot j : Nat) : String := String.append (name2 "t" pred "_" slot) (name "_" j)

/-- Parallel assignment of an edge's arguments to the target's parameters, through temporaries. -/
def edgeTemps (pred slot j : Nat) : List Nat → List St
  | [] => []
  | a :: as => .set (temp pred slot j) (rd a) :: edgeTemps pred slot (j + 1) as

def edgeSets (pred slot j : Nat) : List Nat → List St
  | [] => []
  | p :: ps => .set (reg p) (.var (temp pred slot j)) :: edgeSets pred slot (j + 1) ps

def edgeVars (c : Ctx) (pred slot j : Nat) : List Nat → List Var
  | [] => []
  | p :: ps => .mk (temp pred slot j) (regTy c p) :: edgeVars c pred slot (j + 1) ps

/-- The edge block for one edge into a block with parameters (none otherwise). -/
def edgeBlock (c : Ctx) (pred slot : Nat) (target : Option Nat) (args : List Nat) : List Codegen.Block :=
  match target with
  | none => []
  | some t =>
    match blockParams c t with
    | [] => []
    | p :: ps =>
      [Codegen.Block.mk (name2 "e" pred "_" slot)
        (List.append (edgeTemps pred slot 0 args) (List.append (edgeSets pred slot 0 (p :: ps)) [.goto (name "b" t)]))]

def edgeLocals (c : Ctx) (pred slot : Nat) (target : Option Nat) : List Var :=
  match target with
  | none => []
  | some t =>
    match blockParams c t with
    | [] => []
    | p :: ps => edgeVars c pred slot 0 (p :: ps)

def caseEdges (c : Ctx) (pred arm : Nat) : List Case → List Codegen.Block
  | [] => []
  | .mk _ t as :: cs => List.append (edgeBlock c pred (3 + arm) (some t) as) (caseEdges c pred (arm + 1) cs)

def caseLocals (c : Ctx) (pred arm : Nat) : List Case → List Var
  | [] => []
  | .mk _ t _ :: cs => List.append (edgeLocals c pred (3 + arm) (some t)) (caseLocals c pred (arm + 1) cs)

def edges (c : Ctx) (pred : Nat) : Option Term → List Codegen.Block
  | none => []
  | some (.mk _ _ _ t0 t1 a0 a1 dflt dargs cases _) =>
    List.append (edgeBlock c pred 0 t0 a0) (List.append (edgeBlock c pred 1 t1 a1)
      (List.append (edgeBlock c pred 2 dflt dargs) (caseEdges c pred 0 cases)))

def termLocals (c : Ctx) (pred : Nat) : Option Term → List Var
  | none => []
  | some (.mk _ _ _ t0 t1 _ _ dflt _ cases _) =>
    List.append (edgeLocals c pred 0 t0) (List.append (edgeLocals c pred 1 t1)
      (List.append (edgeLocals c pred 2 dflt) (caseLocals c pred 0 cases)))

def jump (c : Ctx) (pred slot : Nat) : Option Nat → St
  | some t => .goto (edgeLabel c pred slot t)
  | none => .unreachable

/-- Switch arms, the first arm of a value winning (nyn-llvm drops later duplicates). -/
def arms (c : Ctx) (pred bits arm : Nat) (seen : List Nat) : List Case → List Arm
  | [] => []
  | .mk v t _ :: cs =>
    let w := wrapInt bits v
    if memNat w seen then arms c pred bits (arm + 1) seen cs
    else .mk w (edgeLabel c pred (3 + arm) t) :: arms c pred bits (arm + 1) (w :: seen) cs

def term (c : Ctx) (pred : Nat) : Option Term → List St
  | none => [.unreachable]
  | some (.mk kind cond value t0 t1 _ _ dflt _ cases aux) =>
    if kind = 0 then [jump c pred 0 t0]
    else if kind = 1 then
      match cond, t0, t1 with
      | some r, some x, some y => [.branch (nonZero c r) (edgeLabel c pred 0 x) (edgeLabel c pred 1 y)]
      | none, _, _ => [.unreachable]
      | some _, none, _ => [.unreachable]
      | some _, some _, none => [.unreachable]
    else if kind = 2 then
      match cond, dflt with
      | some r, some df =>
        let ty := regTy c r
        [.switch ty (rd r) (arms c pred ty.bits 0 [] cases) (edgeLabel c pred 2 df)]
      | none, _ => [.unreachable]
      | some _, none => [.unreachable]
    else if kind = 3 then
      match c.ret with
      | .none => [.retVoid]
      | .direct rp =>
        match value with
        | some v => [.ret (readAs c v (repTy rp))]
        | none => [.unreachable]
      | .indirect =>
        match value with
        | some v => [.ret (readAs c v .ptr)]
        | none => [.unreachable]
    else if kind = 5 then
      [.eval (.call (trapName c) [.int (.sint 32) aux, .conv .ptr u64 (zeroOf u64), zeroOf u64, zeroOf u64]),
       .unreachable]
    else [.unreachable]

/-! ## Functions -/

def blocksOf (c : Ctx) (i : Nat) : List Block → List Codegen.Block
  | [] => []
  | .mk _ is t :: bs =>
    Codegen.Block.mk (name "b" i) (List.append (insts c is) (term c i t)) ::
      List.append (edges c i t) (blocksOf c (i + 1) bs)

def localsOf (c : Ctx) (i : Nat) : List Block → List Var
  | [] => []
  | .mk _ _ t :: bs => List.append (termLocals c i t) (localsOf c (i + 1) bs)

def regVars (i : Nat) : List Rep → List Var
  | [] => []
  | r :: rs => .mk (reg i) (repTy r) :: regVars (i + 1) rs

def stackSlots (i : Nat) : List StackObj → List Slot
  | [] => []
  | .mk size align :: ss => .mk (name "s" i) (if size = 0 then 1 else size) (if align = 0 then 1 else align) :: stackSlots (i + 1) ss

def paramVars (j : Nat) : List Param → List Var
  | [] => []
  | .mk _ r :: ps => .mk (name "a" j) (repTy r) :: paramVars (j + 1) ps

def paramSets (j : Nat) : List Param → List St
  | [] => []
  | .mk r _ :: ps => .set (reg r) (.var (name "a" j)) :: paramSets (j + 1) ps

/-- External declarations: one per called symbol and per external symbol whose address is taken. -/
def externs (c : Ctx) (seenF seenX : List Nat) : List Inst → List Decl
  | [] => []
  | .mk op _ _ _ _ _ sym _ sig _ _ :: is =>
    let slot := opt sym
    if (op = 29 || op = 49) && !memNat slot seenF then
      match c.syms[slot]? with
      | none => externs c seenF seenX is
      | some (.mk n _ _) =>
        match c.sigs[opt sig]? with
        | none => externs c seenF seenX is
        | some (.mk ps ret) =>
          .externFunc (symFunc c slot) n (retTy ret) (List.map repTy ps) :: externs c (slot :: seenF) seenX is
    else if (op = 2 || op = 30) && !memNat slot seenX then
      match sym with
      | none => externs c seenF seenX is
      | some _ =>
        match c.syms[slot]? with
        | none => externs c seenF seenX is
        | some (.mk n _ d) =>
          match d with
          | some _ => externs c seenF seenX is
          | none => .externData (symExtern c slot) n :: externs c seenF (slot :: seenX) is
    else externs c seenF seenX is

def allInsts : List Block → List Inst
  | [] => []
  | .mk _ is _ :: bs => List.append is (allInsts bs)

/-- The statics this function defines, under the names of the symbols that name them. -/
def statics (c : Ctx) (sts : Array Static) (seen : List Nat) : List Sym → List Decl
  | [] => []
  | .mk n _ od :: ss =>
    match od with
    | none => statics c sts seen ss
    | some d =>
      if memNat d seen then statics c sts seen ss
      else match sts[d]? with
        | some (.mk bytes align isMut) =>
          .data (staticName c d) n bytes (if align = 0 then 1 else align) isMut :: statics c sts (d :: seen) ss
        | none => statics c sts seen ss

/-- Whether some instruction of the blocks has opcode `op`. -/
def anyOp (op : Nat) : List Inst → Bool
  | [] => false
  | .mk o _ _ _ _ _ _ _ _ _ _ :: is => if o = op then true else anyOp op is

def usesOp (op : Nat) : List Block → Bool
  | [] => false
  | .mk _ is _ :: bs => if anyOp op is then true else usesOp op bs

/-- The incoming-argument area of a function that uses `incoming-address` (see the module
documentation): `area`, at least 16 bytes, aligned 16. -/
def areaSlots (bs : List Block) (bytes : Nat) : List Slot :=
  if usesOp 50 bs then [Slot.mk "area" (if bytes < 16 then 16 else bytes) 16] else []

/-- One function: its external declarations, its statics and its definition. -/
def lowerFn : Fn → List Decl
  | .mk k sym ps ret regs stk syms sts sigs entry bs area =>
    let c := Ctx.mk k regs.toArray syms.toArray sigs.toArray bs.toArray ret
    let trap := Decl.externFunc (trapName c) "nyn_trap" .void [.sint 32, .ptr, u64, u64]
    let body := Codegen.Block.mk "entry" (List.append (paramSets 0 ps) [.goto (name "b" entry)]) :: blocksOf c 0 bs
    let f := Func.mk (name "N" k) sym (retTy ret) (paramVars 0 ps)
      (List.append (regVars 0 regs) (localsOf c 0 bs)) (List.append (stackSlots 0 stk) (areaSlots bs area)) "entry" body
    trap :: List.append (externs c [] [] (allInsts bs)) (List.append (statics c sts.toArray [] syms) [.func f])

def lowerFns : List Fn → List Decl
  | [] => []
  | f :: fs => List.append (lowerFn f) (lowerFns fs)

/-- The module of the whole valley-or-any input: every function lowered, then its tail-call
cycles merged (`Codegen.Tail.lift`; the merged functions are `cyc<g>`, the shared stack object is
`area`). -/
def loweredModule (fs : List Fn) : Codegen.Module :=
  Codegen.Tail.lift "cyc" ["area"] (Codegen.Module.mk (lowerFns fs))

/-- The whole emitter: nyn functions to one C translation unit. -/
def emitC (fs : List Fn) : String := Text.render (C.unit (loweredModule fs))

/-- Profiling variants (design note §6): stop after lowering, after printing to a rope. -/
def countFns : List Fn → Nat
  | [] => 0
  | _ :: fs => countFns fs + 1

/-- Builds the input and nothing else (the baseline the other variants are measured against). -/
def inputOnly (fs : List Fn) : Nat := countFns fs
def lowerOnly (fs : List Fn) : Nat := List.length (lowerFns fs)
def printOnly (fs : List Fn) : Nat := Text.leafCount (C.unit (loweredModule fs))
def emitCLinear (fs : List Fn) : String := Text.renderLinear (C.unit (loweredModule fs))

end NynPlugin
