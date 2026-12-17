import Std.Data.HashMap
import Std.Data.HashSet
import NynPlugin.Lower
import NynPlugin.Adapt
import Noema.Lib.Regex.Dsl
/-!
# `NynPlugin.Nmir3`: NMIR raised to layer 3 (WG-6646)

The translation of nyn's NMIR (layer 2, dialect `nmir`) into Noema's shared semantics (layer 3, `docs/VISION.md`, "Three
layers of representation"): one kernel definition per NMIR function, `nmir3.fn:<program>:<symbol>`.

## Route

NMIR function -> `NynPlugin.Adapt` -> `NynPlugin.lowerFn` -> `Codegen.Func` -> kernel definition.  The NMIR-specific
reading of every opcode, operand slot and `aux` code is `NynPlugin.Lower`, the same definition the Noema build of the
valley compiles to C; this module adds one rule per form of `Codegen.Code` (whose operators have their meaning fixed in
`Codegen.Code`), so the layer-3 meaning and the built executable read NMIR the same way, and agreement between the two
checks this module's rules.  Each function is translated on its own, before `Codegen.Tail.lift` merges tail cycles.

## The meaning in kernel terms

* **Values.** Every variable of the lowered function (parameters, registers, edge temporaries) holds its bit pattern as
  a `u64`, zero-extended (a mask is 0 or 1, a float its IEEE bits, a pointer its address).  An operation reads its
  operands at its own type (`unpack`), computes with the kernel's fixed-width and IEEE primitives, and writes the
  pattern back (`pack`).  The variables are an `array u64`.
* **Memory** is explicit and threaded: `nmir3.Mem` is `array nmir3.Region`; a region is a base address, its bytes and a
  writable flag.  A load or store addresses the region that holds all its bytes (`nmir3.ld*`, `nmir3.st*`); an access
  outside every region, or a store to a read-only region, is a failure (`nmir3: ...`), never an invented value.
* **Statics and the image.** `addr name` is the address of a static or external data symbol, read from the image map
  `img` (an `array u64`, one entry per image symbol of the program, `Prog.image`): the addresses are an input of the
  call, as a loader's are.  The bytes of the statics are regions of the memory the caller supplies.
* **The frame.** A function with stack objects pushes one fresh region at its frame address (`sp` rounded up to 16) on
  entry and drops it on return: its locals.  Callees get `sp` past the frame.
* **Control.** The body is a recursive kernel function over `nmir3.S` (variables, memory, block index); every block
  transition is a call of that function with the next block's index, dispatched by a balanced `ite` tree.
* **Calls.** A call of a function the program defines is an application of its definition to `nmir3.Call` (argument
  words, memory, `sp`, `img`), answering `nmir3.Ret` (result word, memory).  A call of a symbol the program does not
  define is the effect `nmir3.host` with request `nmir3.Req` (symbol, argument words, memory) answering `nmir3.Ret`:
  the host boundary, not modelled here.  A definition's latent effects are `[nmir3.host]` exactly when it can reach
  such a call (`Prog.effectful`, a fixpoint over the call graph).
* **Traps.** A runtime check or trap terminator (`nyn_trap`) is the kernel's `fail`, naming the check kind: a trap is
  bottom, not an effect (nyn's spec).

## Refusals (rule ids of the dialect)

`nmir.adapt` (the adapter refuses the function: an aggregate or vector register, a variadic signature, a static with
pointer relocations), `nmir.opcode` (an opcode the lowering does not cover: the vector family), `nmir.incoming-area`
(the incoming-argument area of a tail-call cycle, shared between members only after `Codegen.Tail.lift`),
`nmir.width` (a type wider than 64 bits), `nmir.form` (a `Codegen.Code` form the lowering never produces for NMIR).
-/
namespace NynPlugin.Nmir3

open Noema Noema.Regex.Dsl

/-! ## Ids and types -/

def tRegion : TypeId := "nmir3.Region"
def tCall : TypeId := "nmir3.Call"
def tRet : TypeId := "nmir3.Ret"
def tS : TypeId := "nmir3.S"
def tReq : TypeId := "nmir3.Req"
def effHost : EffId := "nmir3.host"

def regionTy : Noema.Ty := .adt tRegion []
def memTy : Noema.Ty := .array regionTy
def wordsTy : Noema.Ty := .array .u64
def callTy : Noema.Ty := .adt tCall []
def retTy : Noema.Ty := .adt tRet []
def sTy : Noema.Ty := .adt tS []
def reqTy : Noema.Ty := .adt tReq []

/-- The kernel type declarations, by id. -/
def typeDecls : List (TypeId × TypeDecl) :=
  [(tRegion, ⟨0, [⟨"Region", [.u64, .bytes, .bool]⟩]⟩),
   (tCall, ⟨0, [⟨"Call", [wordsTy, memTy, .u64, wordsTy]⟩]⟩),
   (tRet, ⟨0, [⟨"Ret", [.u64, memTy]⟩]⟩),
   (tS, ⟨0, [⟨"S", [wordsTy, memTy, .u64]⟩]⟩),
   (tReq, ⟨0, [⟨"Req", [.str, wordsTy, memTy]⟩]⟩)]

/-- The host effect: a request answered by a result word and the memory after it. -/
def hostDecl : EffDecl := ⟨reqTy, retTy⟩

/-- The definition id of a translated function. -/
def fnDefId (program symbol : String) : DefId := s!"nmir3.fn:{program}:{symbol}"

/-! ## Builder additions -/

/-- A function of one argument with latent effects `eff`; `body` gets the function itself and the argument. -/
def fnEB (dom : Noema.Ty) (eff : List EffId) (cod : Noema.Ty) (body : B → B → B) : B := fun d =>
  .fn dom eff cod (body (vB d) (vB (d + 1)) (d + 2))

def u64B (n : Nat) : B := litB (.u64 (UInt64.ofNat n))
def addU (a b : B) : B := primB (.iBin .add .u64) [a, b]
def andU (a b : B) : B := primB (.iBin .and .u64) [a, b]
def toIntU (a : B) : B := primB (.iToInt .u64) [a]
def eqU (a b : B) : B := primB (.iCmp .eq .u64) [a, b]
def ltU (a b : B) : B := primB (.iCmp .lt .u64) [a, b]
def neU (a b : B) : B := primB (.iCmp .ne .u64) [a, b]
def getV (a : B) (i : Nat) : B := arrGetB .u64 a (intB i)
def setV (a : B) (i : Nat) (v : B) : B := primB (.arrSet .u64) [a, intB i, v]
def sB (vars mem pc : B) : B := conB tS 0 [vars, mem, pc]
def retB (w mem : B) : B := conB tRet 0 [w, mem]
def unitWordsB : B := arrEmptyB .u64

/-- `case` on a one-constructor value with three fields. -/
def case3 (x : B) (k : B → B → B → B) : B :=
  caseB x [(3, fun fs => match fs with | [a, b, c] => k a b c | _ => intB 0)]
def case2 (x : B) (k : B → B → B) : B :=
  caseB x [(2, fun fs => match fs with | [a, b] => k a b | _ => intB 0)]
def case4 (x : B) (k : B → B → B → B → B) : B :=
  caseB x [(4, fun fs => match fs with | [a, b, c, e] => k a b c e | _ => intB 0)]

/-! ## The runtime definitions: memory -/

def findId : DefId := "nmir3.find"
def copyId : DefId := "nmir3.copy"
def zeroId : DefId := "nmir3.zero"
def pushId : DefId := "nmir3.push"
def dropId : DefId := "nmir3.drop"
def ldId (n : Nat) : DefId := s!"nmir3.ld{n}"
def stId (n : Nat) : DefId := s!"nmir3.st{n}"

/-- The kernel memory scalar and width of `n` bytes. -/
def widthOf (n : Nat) : IntWidth :=
  if n = 1 then .u8 else if n = 2 then .u16 else if n = 4 then .u32 else .u64

def fn2 (a b cod : Noema.Ty) (body : B → B → B) : B :=
  fnEB a [] (.arrow b [] cod) fun _ x => fnEB b [] cod fun _ y => body x y
def fn3 (a b c cod : Noema.Ty) (body : B → B → B → B) : B :=
  fnEB a [] (.arrow b [] (.arrow c [] cod)) fun _ x => fnEB b [] (.arrow c [] cod) fun _ y =>
    fnEB c [] cod fun _ z => body x y z
def fn4 (a b c e cod : Noema.Ty) (body : B → B → B → B → B) : B :=
  fnEB a [] (.arrow b [] (.arrow c [] (.arrow e [] cod))) fun _ x =>
    fnEB b [] (.arrow c [] (.arrow e [] cod)) fun _ y =>
      fnEB c [] (.arrow e [] cod) fun _ z => fnEB e [] cod fun _ w => body x y z w

def arrow : List Noema.Ty → Noema.Ty → Noema.Ty
  | [], c => c
  | t :: ts, c => .arrow t [] (arrow ts c)

/-- `nmir3.find mem a n`: the index of the region holding the `n` bytes at `a`, or `-1` (the regions are disjoint;
the search runs from the last pushed, the innermost frame). -/
def findDef : DefDecl :=
  { params := 0, ty := arrow [memTy, .u64, .int] .int
    body := (fn3 memTy .u64 .int .int fun mem a n =>
      appB (fnEB .int [] .int fun self i =>
        iteB (ltB i (intB 0)) (intB (-1))
          (case3 (arrGetB regionTy mem i) fun base data _ =>
            letB (subB (toIntU a) (toIntU base)) fun off =>
              iteB (andB (leB (intB 0) off) (leB (addB off n) (primB .bytesLen [data]))) i
                (appB self (subB i (intB 1))))) (subB (arrLenB regionTy mem) (intB 1))).run }

/-- `nmir3.ld<n> mem a`: the `n` bytes at `a`, little endian, zero-extended to a word. -/
def ldDef (n : Nat) : DefDecl :=
  { params := 0, ty := arrow [memTy, .u64] .u64
    body := (fn2 memTy .u64 .u64 fun mem a =>
      letB (callB findId [mem, a, intB n]) fun i =>
        iteB (ltB i (intB 0)) (failB .u64 s!"nmir3: load of {n} bytes outside memory")
          (case3 (arrGetB regionTy mem i) fun base data _ =>
            let v := primB (.bytesGet (.int (widthOf n))) [data, subB (toIntU a) (toIntU base)]
            if n = 8 then v else primB (.iConv (widthOf n) .u64) [v])).run }

/-- `nmir3.st<n> mem a v`: the low `n` bytes of `v` written at `a`. -/
def stDef (n : Nat) : DefDecl :=
  { params := 0, ty := arrow [memTy, .u64, .u64] memTy
    body := (fn3 memTy .u64 .u64 memTy fun mem a v =>
      letB (callB findId [mem, a, intB n]) fun i =>
        iteB (ltB i (intB 0)) (failB memTy s!"nmir3: store of {n} bytes outside memory")
          (case3 (arrGetB regionTy mem i) fun base data w =>
            let v' := if n = 8 then v else primB (.iConv .u64 (widthOf n)) [v]
            iteB w
              (primB (.arrSet regionTy) [mem, i, conB tRegion 0 [base,
                primB (.bytesSet (.int (widthOf n))) [data, subB (toIntU a) (toIntU base), v'], w]])
              (failB memTy s!"nmir3: store of {n} bytes to read-only memory"))).run }

def getId : DefId := "nmir3.get"
def putId : DefId := "nmir3.put"

/-- `nmir3.get mem a n`: the `n` bytes at `a`. -/
def getDef : DefDecl :=
  { params := 0, ty := arrow [memTy, .u64, .int] .bytes
    body := (fn3 memTy .u64 .int .bytes fun mem a n =>
      letB (callB findId [mem, a, n]) fun i =>
        iteB (ltB i (intB 0)) (failB .bytes "nmir3: read of a block outside memory")
          (case3 (arrGetB regionTy mem i) fun base data _ =>
            primB .bytesSlice [data, subB (toIntU a) (toIntU base), n])).run }

/-- `nmir3.put mem a b`: the bytes `b` written at `a`. -/
def putDef : DefDecl :=
  { params := 0, ty := arrow [memTy, .u64, .bytes] memTy
    body := (fn3 memTy .u64 .bytes memTy fun mem a b =>
      letB (primB .bytesLen [b]) fun n =>
      letB (callB findId [mem, a, n]) fun i =>
        iteB (ltB i (intB 0)) (failB memTy "nmir3: write of a block outside memory")
          (case3 (arrGetB regionTy mem i) fun base data w =>
            letB (subB (toIntU a) (toIntU base)) fun off =>
            iteB w
              (primB (.arrSet regionTy) [mem, i, conB tRegion 0 [base,
                primB .bytesConcat [primB .bytesConcat [primB .bytesSlice [data, intB 0, off], b],
                  primB .bytesSlice [data, addB off n, subB (primB .bytesLen [data]) (addB off n)]], w]])
              (failB memTy "nmir3: write of a block to read-only memory"))).run }

/-- `nmir3.copy mem dst src n`: the `n` bytes at `src` written at `dst` (all read before any is written). -/
def copyDef : DefDecl :=
  { params := 0, ty := arrow [memTy, .u64, .u64, .int] memTy
    body := (fn4 memTy .u64 .u64 .int memTy fun mem dst src n =>
      iteB (leB n (intB 0)) mem (callB putId [mem, dst, callB getId [mem, src, n]])).run }

/-- `nmir3.zero mem dst n`: `n` zero bytes at `dst`. -/
def zeroDef : DefDecl :=
  { params := 0, ty := arrow [memTy, .u64, .int] memTy
    body := (fn3 memTy .u64 .int memTy fun mem dst n =>
      iteB (leB n (intB 0)) mem (callB putId [mem, dst, primB .bytesMake [n, litB (.u8 0)]])).run }

/-- `nmir3.push mem base n`: a fresh writable region of `n` bytes at `base`. -/
def pushDefFill (fill : UInt8) : DefDecl :=
  { params := 0, ty := arrow [memTy, .u64, .int] memTy
    body := (fn3 memTy .u64 .int memTy fun mem base n =>
      arrPushB regionTy mem (conB tRegion 0 [base, primB .bytesMake [n, litB (.u8 fill)], boolB true])).run }

/-- A fresh frame's bytes are not determined by nyn (a stack object holds what the stack held); the definition takes
zeros.  `pushDefFill` with another byte is the same meaning under another choice: the agreement check runs both and
treats the bytes that change with the choice as undetermined (the `uninit` source of `NynPlugin.Nmir3Fx`). -/
def pushDef : DefDecl := pushDefFill 0

/-- `nmir3.drop mem base`: the memory without the region at `base` (a frame leaving). -/
def dropDef : DefDecl :=
  { params := 0, ty := arrow [memTy, .u64] memTy
    body := (fn2 memTy .u64 memTy fun mem base =>
      primB (.arrFold regionTy memTy) [mem, arrEmptyB regionTy,
        fnEB memTy [] (.arrow regionTy [] memTy) fun _ acc => fnEB regionTy [] memTy fun _ r =>
          case3 r fun b _ _ => iteB (eqU b base) acc (arrPushB regionTy acc r)]).run }

/-- Every runtime definition, by id. -/
def runtimeDefs : List (DefId × DefDecl) :=
  [(findId, findDef), (getId, getDef), (putId, putDef), (copyId, copyDef), (zeroId, zeroDef), (pushId, pushDef), (dropId, dropDef)] ++
  ([1, 2, 4, 8].map fun n => (ldId n, ldDef n)) ++ ([1, 2, 4, 8].map fun n => (stId n, stDef n))


/-! ## A builder that may refuse

The translation of a function is a kernel expression over named binders that may fail with a refusal anywhere, also
under a binder: `M` is `B` with `Except` in it. -/

abbrev M := Nat → Except String Expr

def M.of (b : B) : M := fun d => .ok (b d)
def vM (lvl : Nat) : M := M.of (vB lvl)
def errM (rule reason : String) : M := fun _ => .error s!"{rule}|{reason}"
def appM (f a : M) : M := fun d => return .app (← f d) (← a d)
def appsM (f : M) (args : List M) : M := args.foldl appM f
def letM (v : M) (body : M → M) : M := fun d => return .letE (← v d) (← body (vM d) (d + 1))
def iteM (c t e : M) : M := fun d => return .ite (← c d) (← t d) (← e d)
def primM (p : Prim) (args : List M) : M := fun d => return .prim p (← args.mapM (· d))
def conM (t : TypeId) (args : List M) : M := fun d => return .con t [] 0 (← args.mapM (· d))
def performM (op : EffId) (a : M) : M := fun d => return .perform op (← a d)
def fnM (dom : Noema.Ty) (eff : List EffId) (cod : Noema.Ty) (body : M → M → M) : M := fun d =>
  return .fn dom eff cod (← body (vM d) (vM (d + 1)) (d + 2))
/-- `case` on a value of a one-constructor type with `n` fields. -/
def caseM (x : M) (n : Nat) (k : List M → M) : M := fun d =>
  return .case (← x d) [← k ((List.range n).map fun i => vM (d + i)) (d + n)]
def caseM2 (x : M) (k : M → M → M) : M :=
  caseM x 2 fun fs => match fs with | [a, b] => k a b | _ => errM "nmir.form" "arity"
def caseM3 (x : M) (k : M → M → M → M) : M :=
  caseM x 3 fun fs => match fs with | [a, b, c] => k a b c | _ => errM "nmir.form" "arity"
def caseM4 (x : M) (k : M → M → M → M → M) : M :=
  caseM x 4 fun fs => match fs with | [a, b, c, e] => k a b c e | _ => errM "nmir.form" "arity"
def u64M (n : Nat) : M := M.of (u64B n)
def intM (i : Int) : M := M.of (intB i)
def addUM (a b : M) : M := primM (.iBin .add .u64) [a, b]
def getVM (a : M) (i : Nat) : M := primM (.arrGet .u64) [a, intM i]
def setVM (a : M) (i : Nat) (v : M) : M := primM (.arrSet .u64) [a, intM i, v]
def wordsM (xs : List M) : M := xs.foldl (fun acc x => primM (.arrPush .u64) [acc, x]) (primM (.arrEmpty .u64) [])

/-! ## Values at a type -/

/-- How the kernel holds a value of a `Codegen` type. -/
inductive K where
  | u (w : IntWidth)
  | i (w : IntWidth)
  | f (w : FloatWidth)

def unsignedOf : IntWidth → IntWidth
  | .i8 => .u8 | .i16 => .u16 | .i32 => .u32 | .i64 => .u64 | .i128 => .u128 | w => w

def kOf : Codegen.Ty → Except String K
  | .uint 8 => pure (.u .u8) | .uint 16 => pure (.u .u16) | .uint 32 => pure (.u .u32) | .uint 64 => pure (.u .u64)
  | .sint 8 => pure (.i .i8) | .sint 16 => pure (.i .i16) | .sint 32 => pure (.i .i32) | .sint 64 => pure (.i .i64)
  | .float 32 => pure (.f .f32) | .float 64 => pure (.f .f64)
  | .ptr => pure (.u .u64)
  | .uint b => .error s!"nmir.width|u{b}"
  | .sint b => .error s!"nmir.width|s{b}"
  | .float b => .error s!"nmir.width|f{b}"
  | .void => .error "nmir.form|a value of type void"
  | .agg n => .error s!"nmir.form|aggregate {n}"
  | .fn _ _ => .error "nmir.form|function value"
  | .sum n => .error s!"nmir.form|sum {n}"
  | .array _ => .error "nmir.form|array"
  | .str => .error "nmir.form|text"
  | .big => .error "nmir.form|unbounded integer"
  | .clo _ _ => .error "nmir.form|closure"

/-- `k` of a type, inside the builder. -/
def withK (t : Codegen.Ty) (body : K → M) : M := fun d =>
  match kOf t with
  | .ok k => body k d
  | .error e => .error e

/-- The value of a word at view `k`. -/
def unpack (k : K) (x : M) : M :=
  match k with
  | .u .u64 => x
  | .u w => primM (.iConv .u64 w) [x]
  | .i w => primM (.iConv .u64 w) [x]
  | .f .f32 => primM (.fOfBits .f32) [primM (.iConv .u64 .u32) [x]]
  | .f .f64 => primM (.fOfBits .f64) [x]

/-- The word of a value at view `k` (its bit pattern, zero-extended). -/
def pack (k : K) (v : M) : M :=
  match k with
  | .u .u64 => v
  | .u w => primM (.iConv w .u64) [v]
  | .i .i64 => primM (.iConv .i64 .u64) [v]
  | .i w => primM (.iConv (unsignedOf w) .u64) [primM (.iConv w (unsignedOf w)) [v]]
  | .f .f32 => primM (.iConv .u32 .u64) [primM (.fToBits .f32) [v]]
  | .f .f64 => primM (.fToBits .f64) [v]

def kWidth : K → Option IntWidth
  | .u w => some w
  | .i w => some w
  | .f _ => none

def intOp : Codegen.BinOp → IntOp
  | .add => .add | .sub => .sub | .mul => .mul | .div => .div | .rem => .rem
  | .band => .and | .bor => .or | .bxor => .xor | .shl => .shl | .shr => .shr

def cmpOp : Codegen.CmpOp → NumCmp
  | .eq => .eq | .ne => .ne | .lt => .lt | .le => .le | .gt => .gt | .ge => .ge | .ord => .eq | .uno => .ne

def boolWordM (c : M) : M := iteM c (u64M 1) (u64M 0)

/-! ## Translating one lowered function -/

/-- What the translation of one function needs to know about the program. -/
structure Env where
  program : String
  /-- the index of every image symbol (statics and external data, by link name) -/
  image : Std.HashMap String Nat
  /-- the program's own functions, by link name -/
  defined : Std.HashSet String
  /-- the functions whose definitions may perform the host effect, by link name -/
  effectful : Std.HashSet String
  /-- the tail-call group of every member of a group whose members share the incoming-argument area -/
  areaGroup : Std.HashMap String Nat
  /-- the area's size per such group (the largest member's, as `Codegen.Tail.lift` declares it) -/
  areaSize : Std.HashMap Nat Nat
  /-- the parameter count of every defined function, by link name -/
  arity : Std.HashMap String Nat

/-- What the translation knows inside one function. -/
structure Fx where
  vars : Std.HashMap String (Nat × Codegen.Ty)
  slots : Std.HashMap String Nat
  /-- external functions by C name: link name and result type -/
  externs : Std.HashMap String (String × Codegen.Ty)
  /-- statics and external data by C name: link name -/
  datas : Std.HashMap String String
  trap : String
  labels : Std.HashMap String Nat
  /-- the incoming-argument area's address, in a member of an area group -/
  area : Option M := none
  /-- the C name of the callee of the block's merged tail-call site, if the block ends in one -/
  site : Option String := none

/-- The current image, memory, variables and frame address, as builder variables. -/
structure Here where
  img : M
  mem : M
  vars : M
  base : M

/-- An expression as a word.  `hole` is the word a call of the same statement gave (the lowering puts at most one call
in a statement, at its top or under one conversion). -/
def ex (fx : Fx) (env : Env) (h : Here) (hole : Option M) : Codegen.Ex → M
  | .var x =>
    match fx.vars.get? x with
    | some (i, _) => getVM h.vars i
    | none =>
      match (if x == "area" then fx.area else none) with
      | some a => a
      | none =>
      match fx.slots.get? x with
      | some off => addUM h.base (u64M off)
      | none => errM "nmir.form" s!"variable {x}"
  | .int t v => withK t fun _ => u64M v
  | .floatBits b v => withK (.float b) fun _ => u64M v
  | .bin op t a b => withK t fun k =>
    let x := ex fx env h hole a
    let y := ex fx env h hole b
    match k with
    | .f w =>
      match op with
      | .add => pack k (primM (.fBin .add w) [unpack k x, unpack k y])
      | .sub => pack k (primM (.fBin .sub w) [unpack k x, unpack k y])
      | .mul => pack k (primM (.fBin .mul w) [unpack k x, unpack k y])
      | .div => pack k (primM (.fBin .div w) [unpack k x, unpack k y])
      | _ => errM "nmir.form" "float bit operator"
    | .u w | .i w => pack k (primM (.iBin (intOp op) w) [unpack k x, unpack k y])
  | .cmp op t a b => withK t fun k =>
    let x := ex fx env h hole a
    let y := ex fx env h hole b
    match k with
    | .f w =>
      match op with
      | .ord => boolWordM (primM .boolNot [primM (.fUno w) [unpack k x, unpack k y]])
      | .uno => boolWordM (primM (.fUno w) [unpack k x, unpack k y])
      | o => boolWordM (primM (.fCmp (cmpOp o) w) [unpack k x, unpack k y])
    | .u w | .i w =>
      match op with
      | .ord | .uno => errM "nmir.form" "ordered comparison of integers"
      | o => boolWordM (primM (.iCmp (cmpOp o) w) [unpack k x, unpack k y])
  | .bnot t a => withK t fun k =>
    match k with
    | .u w | .i w => pack k (primM (.iUn .not w) [unpack k (ex fx env h hole a)])
    | .f _ => errM "nmir.form" "bit-not of a float"
  | .conv to fr a => withK to fun kt => withK fr fun kf =>
    let x := ex fx env h hole a
    match kf, kt with
    | .f .f32, .f .f64 => pack kt (primM .fExt [unpack kf x])
    | .f .f64, .f .f32 => pack kt (primM .fTrunc [unpack kf x])
    | .f _, .f _ => x
    | .f _, _ => errM "nmir.form" "float to integer by conversion"
    | _, .f wt =>
      match kWidth kf with
      | some w => pack kt (primM (.fOfInt wt) [primM (.iToInt w) [unpack kf x]])
      | none => errM "nmir.form" "conversion"
    | _, _ =>
      match kWidth kf, kWidth kt with
      | some wf, some wt => pack kt (primM (.iConv wf wt) [unpack kf x])
      | _, _ => errM "nmir.form" "conversion"
  | .bitcast to fr a => withK to fun _ => withK fr fun _ =>
    if Codegen.Ty.bits to = Codegen.Ty.bits fr then ex fx env h hole a
    else errM "nmir.form" "bitcast between widths"
  | .sat to fr a => withK to fun kt => withK fr fun kf =>
    match kf, kWidth kt with
    | .f wf, some wt => pack kt (primM (.fToIntSat wf wt) [unpack kf (ex fx env h hole a)])
    | _, _ => errM "nmir.form" "saturation"
  | .sqrt t a => withK t fun k =>
    match k with
    | .f w => pack k (primM (.fUn .sqrt w) [unpack k (ex fx env h hole a)])
    | _ => errM "nmir.form" "sqrt of an integer"
  | .load t a => withK t fun _ =>
    appsM (M.of (refB (ldId (Codegen.Ty.bits t / 8)))) [h.mem, ex fx env h hole a]
  | .offset a b => addUM (ex fx env h hole a) (ex fx env h hole b)
  | .addr x =>
    match fx.datas.get? x with
    | some link =>
      match env.image.get? link with
      | some i => getVM h.img i
      | none => errM "nmir.form" s!"image symbol {link}"
    | none => errM "nmir.form" s!"address of {x}"
  | .call f _ =>
    match hole with
    | some w => w
    | none => errM "nmir.form" s!"call of {f} inside an expression"
  | .select c a b =>
    iteM (primM (.iCmp .ne .u64) [ex fx env h hole c, u64M 0]) (ex fx env h hole a) (ex fx env h hole b)
  | .funcRef _ => errM "nmir.form" "funcRef"
  | .callInd _ _ _ => errM "nmir.form" "callInd"
  | .mkAgg n _ => errM "nmir.form" s!"mkAgg {n}"
  | .field _ f => errM "nmir.form" s!"field {f}"
  | .mkSum n _ _ => errM "nmir.form" s!"mkSum {n}"
  | .mkArr _ _ => errM "nmir.form" "mkArr"
  | .arrLen _ => errM "nmir.form" "arrLen"
  | .arrGet _ _ _ => errM "nmir.form" "arrGet"
  | .arrSet _ _ _ _ => errM "nmir.form" "arrSet"
  | .arrPush _ _ _ => errM "nmir.form" "arrPush"
  | .strLit _ => errM "nmir.form" "strLit"
  | .strOp _ _ => errM "nmir.form" "strOp"
  | .bigOp _ _ => errM "nmir.form" "bigOp"
  | .recUpd _ _ _ => errM "nmir.form" "recUpd"
  | .mkClo _ _ _ => errM "nmir.form" "mkClo"
  | .callClo _ _ _ => errM "nmir.form" "callClo"

/-- The call inside an expression, if any. -/
def callIn : Codegen.Ex → Option (String × List Codegen.Ex)
  | .call f args => some (f, args)
  | .conv _ _ a => callIn a
  | .bitcast _ _ a => callIn a
  | _ => none

/-- A call of `f`; the result word and the memory after it are handed to `k`. -/
def callM (fx : Fx) (env : Env) (h : Here) (spAfter : M) (f : String) (args : List Codegen.Ex)
    (k : M → M → M) : M :=
  if f == fx.trap then errM "nmir.form" "nyn_trap outside a trap statement"
  else
    match fx.externs.get? f with
    | none => errM "nmir.form" s!"call of {f}"
    | some (link, _) =>
      let areaArg : List M :=
        if env.areaGroup.contains link then
          [match fx.site, fx.area with
            | some g, some a => if g == f then a else u64M 0
            | _, _ => u64M 0]
        else []
      let ws := wordsM (args.map (ex fx env h none) ++ areaArg)
      let res : M :=
        if env.defined.contains link then
          appM (M.of (refB (fnDefId env.program link))) (conM tCall [ws, h.mem, spAfter, h.img])
        else performM effHost (conM tReq [M.of (litB (.str link)), ws, h.mem])
      letM res fun r => caseM2 r k

/-- The check kind of a trap call (`nyn_trap(kind, site, subject, bound)`). -/
def trapKind : List Codegen.Ex → Nat
  | .int _ k :: _ => k
  | _ => 7

def checkNames : List String :=
  ["divide-by-zero", "bounds", "shift-amount", "absent-optional", "nullable-cast", "assertion", "unreachable"]

def trapMsg (k : Nat) : String := s!"nyn_trap {(checkNames[k]?).getD s!"check {k}"}"

/-- What a block needs besides its statements. -/
structure Blk where
  img : M
  base : M
  spAfter : M
  self : M
  frame : Bool
  ret : Codegen.Ty

/-- The statements of a block, threading variables and memory; a terminator ends it. -/
def stmts (fx : Fx) (env : Env) (b : Blk) : List Codegen.St → M → M → M
  | [], _, _ => errM "nmir.form" "block without a terminator"
  | s :: rest, vars, mem =>
    let h : Here := ⟨b.img, mem, vars, b.base⟩
    let leave (m : M) : M := if b.frame then appsM (M.of (refB dropId)) [m, b.base] else m
    let jump (l : String) (vs ms : M) : M :=
      match fx.labels.get? l with
      | some i => appM b.self (conM tS [vs, ms, u64M i])
      | none => errM "nmir.form" s!"label {l}"
    match s with
    | .set x e =>
      match fx.vars.get? x with
      | none => errM "nmir.form" s!"assignment to {x}"
      | some (i, _) =>
        match callIn e with
        | some (f, args) =>
          callM fx env h b.spAfter f args fun w m =>
            letM (setVM vars i (ex fx env ⟨b.img, m, vars, b.base⟩ (some w) e)) fun vs => stmts fx env b rest vs m
        | none => letM (setVM vars i (ex fx env h none e)) fun vs => stmts fx env b rest vs mem
    | .store t a v => withK t fun _ =>
      letM (appsM (M.of (refB (stId (Codegen.Ty.bits t / 8)))) [mem, ex fx env h none a, ex fx env h none v])
        fun ms => stmts fx env b rest vars ms
    | .eval e =>
      match e with
      | .call f args =>
        if f == fx.trap then
          match rest with
          | [.unreachable] => M.of (failB retTy (trapMsg (trapKind args)))
          | _ => errM "nmir.form" "nyn_trap not followed by unreachable"
        else callM fx env h b.spAfter f args fun _ m => stmts fx env b rest vars m
      | .var x =>
        if x.startsWith "ECG_REFUSED_OPCODE_" then errM "nmir.opcode" (x.drop 19).toString
        else errM "nmir.form" s!"evaluation of {x}"
      | _ => errM "nmir.form" "evaluation of an expression"
    | .copyBytes dst src n =>
      letM (appsM (M.of (refB copyId)) [mem, ex fx env h none dst, ex fx env h none src, intM n])
        fun ms => stmts fx env b rest vars ms
    | .zeroBytes dst n =>
      letM (appsM (M.of (refB zeroId)) [mem, ex fx env h none dst, intM n]) fun ms => stmts fx env b rest vars ms
    | .trap c e =>
      match e with
      | .call f args =>
        if f == fx.trap then
          iteM (primM (.iCmp .ne .u64) [ex fx env h none c, u64M 0]) (M.of (failB retTy (trapMsg (trapKind args))))
            (stmts fx env b rest vars mem)
        else errM "nmir.form" "trap without nyn_trap"
      | _ => errM "nmir.form" "trap without a call"
    | .goto l => jump l vars mem
    | .branch c l1 l2 =>
      iteM (primM (.iCmp .ne .u64) [ex fx env h none c, u64M 0]) (jump l1 vars mem) (jump l2 vars mem)
    | .switch t e arms dflt => withK t fun _ =>
      letM (ex fx env h none e) fun v =>
        arms.foldr (fun (a : Codegen.Arm) acc => match a with
          | .mk pat l => iteM (primM (.iCmp .eq .u64) [v, u64M pat]) (jump l vars mem) acc) (jump dflt vars mem)
    | .ret e => conM tRet [ex fx env h none e, leave mem]
    | .retVoid => conM tRet [u64M 0, leave mem]
    | .unreachable => M.of (failB retTy "nmir3: unreachable")
    | .ite _ _ _ | .sw _ _ _ _ | .loop _ _ | .brk _ | .cont _ | .cases _ _ _ _ | .fail _ => errM "nmir.form" "structured control flow"

/-- Balanced dispatch over the block bodies `[lo, hi)` on the block index `pc`. -/
def dispatch (pc : M) (bodies : Array M) (lo hi : Nat) : Nat → M
  | 0 => errM "nmir.form" "dispatch depth"
  | fuel + 1 =>
    if hi ≤ lo + 1 then bodies[lo]?.getD (errM "nmir.form" "no block")
    else
      let mid := (lo + hi) / 2
      iteM (primM (.iCmp .lt .u64) [pc, u64M mid]) (dispatch pc bodies lo mid fuel) (dispatch pc bodies mid hi fuel)

def roundUp (n a : Nat) : Nat := if a ≤ 1 then n else (n + a - 1) / a * a

/-- The frame layout: each slot's offset, and the frame's size (a multiple of 16). -/
def frameOf (slots : List Codegen.Slot) : Std.HashMap String Nat × Nat :=
  let (m, n) := slots.foldl (fun (acc : Std.HashMap String Nat × Nat) (s : Codegen.Slot) => match s with
    | .mk name size align => let off := roundUp acc.2 align; (acc.1.insert name off, off + size)) ({}, 0)
  (m, roundUp n 16)

/-- One lowered function as a kernel definition. -/
def translateFunc (env : Env) (decls : List Codegen.Decl) (f : Codegen.Func) : Except String DefDecl := do
  let .mk _ link ret params locals slots0 entry blocks := f
  let hasArea := slots0.any (fun (s : Codegen.Slot) => match s with | .mk n _ _ => n == "area")
  let group := env.areaGroup.get? link
  if hasArea && group.isNone then
    throw "nmir.incoming-area|the incoming-argument area outside a tail-call cycle (unsized by the lowering)"
  -- a member of an area group: the area is its own (`area` in its frame) when entered from outside the group
  -- (area word 0), else the caller's, handed on by a merged tail-call site
  let slots := match group with
    | some g => slots0.filter (fun (s : Codegen.Slot) => match s with | .mk n _ _ => n != "area") ++
        [Codegen.Slot.mk "area" ((env.areaSize.get? g).getD 16) 16]
    | none => slots0
  let allVars := params ++ locals
  let vars : Std.HashMap String (Nat × Codegen.Ty) := allVars.zipIdx.foldl (fun m (v, i) => match v with
    | .mk n t => m.insert n (i, t)) {}
  let (slotOffs, frameSize) := frameOf slots
  let mut externs : Std.HashMap String (String × Codegen.Ty) := {}
  let mut datas : Std.HashMap String String := {}
  let mut trap := ""
  for d in decls do
    match d with
    | .externFunc n l r _ => if l == "nyn_trap" then trap := n else externs := externs.insert n (l, r)
    | .externData n l => datas := datas.insert n l
    | .data n l _ _ _ => datas := datas.insert n l
    | _ => pure ()
  let labels : Std.HashMap String Nat := blocks.zipIdx.foldl (fun m (b, i) => match b with
    | .mk l _ => m.insert l i) {}
  let fx0 : Fx := { vars, slots := slotOffs, externs, datas, trap, labels }
  let names : List (String × String) := Codegen.Tail.namesOf decls
  let eff := if env.effectful.contains link then [effHost] else []
  let entryIdx ← match labels.get? entry with
    | some i => pure i
    | none => throw s!"nmir.form|entry {entry}"
  let frame := frameSize > 0
  let body : M := fnM callTy eff retTy fun _ c =>
    caseM4 c fun args mem sp img =>
      letM (primM (.iBin .and .u64) [addUM sp (u64M 15), u64M (2 ^ 64 - 16)]) fun base =>
        letM (if frame then appsM (M.of (refB pushId)) [mem, base, intM frameSize] else mem) fun mem1 =>
          letM (addUM base (u64M (frameSize + 16))) fun spAfter =>
            -- the variables: zeros, then the parameters from the argument words
            let vars0 := params.zipIdx.foldl (fun acc (_, j) => setVM acc j (getVM args j))
              (primM (.arrMake .u64) [intM allVars.length, u64M 0])
            let areaOwn := addUM base (u64M ((slotOffs.get? "area").getD 0))
            let areaM : Option M := group.map fun _ =>
              -- a call without the area word (from outside the program) enters from outside the group
              let w := iteM (primM .intLt [intM params.length, primM (.arrLen .u64) [args]]) (getVM args params.length)
                (u64M 0)
              iteM (primM (.iCmp .eq .u64) [w, u64M 0]) areaOwn w
            let loop : M := fnM sTy eff retTy fun self st =>
              caseM3 st fun vs ms pc =>
                let blk : Blk := ⟨img, base, spAfter, self, frame, ret⟩
                let bodies := (blocks.map fun (bl : Codegen.Block) => match bl with
                  | .mk _ ss =>
                    let site := match group, Codegen.Tail.tailSplit ss with
                      | some g, some (_, callee, cargs) =>
                        match names.lookup callee with
                        | some l => if env.areaGroup.get? l == some g && some cargs.length == env.arity.get? l then some callee
                            else none
                        | none => none
                      | _, _ => none
                    stmts { fx0 with area := areaM, site } env blk ss vs ms).toArray
                dispatch pc bodies 0 bodies.size (bodies.size + 2)
            appM loop (conM tS [vars0, mem1, u64M entryIdx])
  let e ← body 0
  return { params := 0, ty := .arrow callTy eff retTy, body := e }

/-! ## A program -/

/-- The translation of a program's functions: the image, the effect fixpoint, and each function's definition or
refusal. -/
structure Prog where
  program : String
  /-- the link names of the image symbols, in index order -/
  image : Array String
  /-- per NMIR function (module order): its symbol and its definition, or its refusal `rule|reason` -/
  fns : Array (String × Except String DefDecl)
  /-- the statics' bytes, alignment and mutability, by link name -/
  statics : Std.HashMap String (List Nat × Nat × Bool)
  /-- per function: the data symbols it addresses and the functions it calls, by link name -/
  uses : Std.HashMap String (List String × List String)
  /-- per translated function: its parameter types and result type (the lowered signature) -/
  sigs : Std.HashMap String (List Codegen.Ty × Codegen.Ty)
  /-- every external function the program calls: result and parameter types, by link name -/
  externProtos : Std.HashMap String (Codegen.Ty × List Codegen.Ty)
  /-- the external data symbols (no static of the program defines them), by link name -/
  externData : List String
  /-- the functions that may perform the host effect -/
  effectful : Std.HashSet String

/-- The calls a lowered function makes, by link name. -/
def callsOf (decls : List Codegen.Decl) : List String :=
  decls.filterMap fun d => match d with
    | .externFunc _ l _ _ => if l == "nyn_trap" then none else some l
    | _ => none

/-- Translate every function of an adapted module.  `adapted` is `NynPlugin.Adapt`'s result per function (module
order): the function, or `none` when the adapter refuses it. -/
def translateWithEnv (program : String) (syms : Array String) (adapted : Array (Option Fn)) : Prog × Env := Id.run do
  let lowered : Array (String × Option (List Codegen.Decl)) :=
    (syms.zip adapted).map fun (s, o) => (s, o.map lowerFn)
  let defined : Std.HashSet String := syms.foldl (fun h s => h.insert s) {}
  -- image symbols: every static and external data symbol, by link name, in first-seen order
  let mut image : Array String := #[]
  let mut imageIdx : Std.HashMap String Nat := {}
  let mut statics : Std.HashMap String (List Nat × Nat × Bool) := {}
  for (_, o) in lowered do
    for d in o.getD [] do
      match d with
      | .data _ l bytes align isMut =>
        statics := statics.insert l (bytes, align, isMut)
        unless imageIdx.contains l do
          imageIdx := imageIdx.insert l image.size
          image := image.push l
      | .externData _ l =>
        unless imageIdx.contains l do
          imageIdx := imageIdx.insert l image.size
          image := image.push l
      | _ => pure ()
  -- effects: a function is effectful when it calls a symbol the program does not define, or an effectful function
  let calls : Std.HashMap String (List String) :=
    lowered.foldl (fun m (s, o) => m.insert s (callsOf (o.getD []))) {}
  let mut eff : Std.HashSet String :=
    lowered.foldl (fun h (s, o) => if (callsOf (o.getD [])).any (fun c => !defined.contains c) then h.insert s else h) {}
  let mut changed := true
  let mut rounds := 0
  while changed && rounds < syms.size + 1 do
    changed := false
    rounds := rounds + 1
    for s in syms do
      unless eff.contains s do
        if ((calls.get? s).getD []).any eff.contains then
          eff := eff.insert s
          changed := true
  -- tail-call groups (as `Codegen.Tail.lift` forms them): the cyclic components of the graph of tail-call sites
  -- whose callee is defined with the caller's result type
  let funcs : Std.HashMap String (Codegen.Func × List (String × String)) := lowered.foldl (fun m (s, o) =>
    match o with
    | some decls =>
      match decls.filterMap (fun d => match d with | .func f => some f | _ => none) with
      | [f] => m.insert s (f, Codegen.Tail.namesOf decls)
      | _ => m
    | none => m) {}
  let tailSucc : Std.HashMap String (List String) := funcs.fold (fun m s (f, names) =>
    let ret := Codegen.Func.retOf f
    let ts := (Codegen.Func.blocksOf f).filterMap fun (b : Codegen.Block) => match b with
      | .mk _ ss => match Codegen.Tail.tailSplit ss with
        | some (_, g, _) => match names.lookup g with
          | some l => match funcs.get? l with
            | some (c, _) => if Codegen.Tail.tyEq (Codegen.Func.retOf c) ret then some l else none
            | none => none
          | none => none
        | none => none
    m.insert s ts) {}
  let reachOf (start : String) : Std.HashSet String := Id.run do
    let mut seen : Std.HashSet String := {}
    let mut stack := (tailSucc.get? start).getD []
    let mut fuel := tailSucc.size * 8 + 16
    while fuel > 0 do
      fuel := fuel - 1
      match stack with
      | [] => fuel := 0
      | x :: rest =>
        stack := rest
        unless seen.contains x do
          seen := seen.insert x
          stack := (tailSucc.get? x).getD [] ++ stack
    return seen
  let reach : Std.HashMap String (Std.HashSet String) :=
    syms.foldl (fun m s => if ((tailSucc.get? s).getD []).isEmpty then m else m.insert s (reachOf s)) {}
  let hasArea (l : String) : Option Nat := (funcs.get? l).bind fun (f, _) =>
    (Codegen.Func.slotsOf f).findSome? fun (sl : Codegen.Slot) => match sl with
      | .mk n size _ => if n == "area" then some size else none
  let mut groupOf : Std.HashMap String Nat := {}
  let mut ngroups := 0
  let mut areaGroup : Std.HashMap String Nat := {}
  let mut areaSize : Std.HashMap Nat Nat := {}
  for s in syms do
    unless groupOf.contains s do
      match reach.get? s with
      | some rs =>
        if rs.contains s then
          let members := rs.toList.filter fun x => ((reach.get? x).map (·.contains s)).getD false
          let g := ngroups
          ngroups := ngroups + 1
          for x in members do groupOf := groupOf.insert x g
          let sizes := members.filterMap hasArea
          unless sizes.isEmpty do
            for x in members do areaGroup := areaGroup.insert x g
            areaSize := areaSize.insert g (max 16 (sizes.foldl max 0))
      | none => pure ()
  let arity : Std.HashMap String Nat := funcs.fold (fun m s (f, _) => m.insert s (Codegen.Func.paramsOf f).length) {}
  let env : Env := ⟨program, imageIdx, defined, eff, areaGroup, areaSize, arity⟩
  let fns0 : Array (String × Except String DefDecl) := lowered.map fun (s, o) =>
    match o with
    | none => (s, .error "nmir.adapt|the adapter refuses the function (an aggregate or vector register, a variadic signature or a static with pointers)")
    | some decls =>
      match decls.filterMap (fun d => match d with | .func f => some f | _ => none) with
      | [f] => (s, translateFunc env decls f)
      | _ => (s, .error "nmir.form|not one function")
  -- a function that calls a refused function is refused with it (its meaning needs the callee's)
  let mut refused : Std.HashMap String String :=
    fns0.foldl (fun m (s, r) => match r with | .error _ => m.insert s s | .ok _ => m) {}
  changed := true
  rounds := 0
  while changed && rounds < syms.size + 1 do
    changed := false
    rounds := rounds + 1
    for s in syms do
      unless refused.contains s do
        match ((calls.get? s).getD []).find? refused.contains with
        | some c => refused := refused.insert s c; changed := true
        | none => pure ()
  let fns := fns0.map fun (s, r) => match r with
    | .ok d => match refused.get? s with
      | some c => (s, .error s!"nmir.callee|calls the refused {c}")
      | none => (s, .ok d)
    | e => (s, e)
  let uses : Std.HashMap String (List String × List String) := lowered.foldl (fun m (s, o) =>
    let ds := (o.getD []).filterMap fun d => match d with
      | .data _ l _ _ _ => some l | .externData _ l => some l | _ => none
    m.insert s (ds, (calls.get? s).getD [])) {}
  let sigs : Std.HashMap String (List Codegen.Ty × Codegen.Ty) := funcs.fold (fun m s (f, _) =>
    m.insert s ((Codegen.Func.paramsOf f).map Codegen.Var.ty, Codegen.Func.retOf f)) {}
  let mut protos : Std.HashMap String (Codegen.Ty × List Codegen.Ty) := {}
  let mut xdata : Std.HashSet String := {}
  for (_, o) in lowered do
    for d in o.getD [] do
      match d with
      | .externFunc _ l r ps => unless defined.contains l do protos := protos.insert l (r, ps)
      | .externData _ l => unless statics.contains l do xdata := xdata.insert l
      | _ => pure ()
  return (⟨program, image, fns, statics, uses, sigs, protos, xdata.toList, eff⟩, env)

/-- Normal translation drops the environment. Inverse rules reuse it for candidate terms. -/
def translateProgram (program : String) (syms : Array String) (adapted : Array (Option Fn)) : Prog :=
  (translateWithEnv program syms adapted).1

/-- The data symbols a function and everything it can call address. -/
def Prog.dataClosure (p : Prog) (sym : String) : Std.HashSet String := Id.run do
  let mut seen : Std.HashSet String := {}
  let mut data : Std.HashSet String := {}
  let mut stack := [sym]
  let mut fuel := p.uses.size * 4 + 16
  while fuel > 0 do
    fuel := fuel - 1
    match stack with
    | [] => fuel := 0
    | x :: rest =>
      stack := rest
      unless seen.contains x do
        seen := seen.insert x
        match p.uses.get? x with
        | some (ds, cs) =>
          data := ds.foldl (·.insert ·) data
          stack := cs ++ stack
        | none => pure ()
  return data

end NynPlugin.Nmir3
