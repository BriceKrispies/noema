import Lean
import Noema
import NoemaShell.Ingest
import Codegen.Backend.Lower
/-!
# The C backend's shell side (WG-6274): adapter, ingest, and the run on the reference machine

* `xOfProgram` turns a `Noema.Compile.IRProgram` into the backend's mirror
  (`Codegen.Backend.XProgram`): literal payloads, primitive names and numeric codes, UTF-8
  bytes of strings.  A primitive the C runtime does not implement is refused here with its name.
* `ingestBackend` ingests `Codegen.Backend.emitC` (the lowering and the printer, as Noema
  definitions) and returns its kernel objects.
* `emitC` runs that definition on the reference machine (`Noema.run`) over the mirror of an IR
  program: the C text of the program is the machine's output.

Only the conversions that a Noema program cannot perform are here (Lean `Lit`, `Prim`, `String`).
Numeric codes are those of `codegen/runtime/noema_rt.c`.
-/
namespace NoemaTests.CBackend

open Lean Noema Noema.Compile Noema.Json

/-! ## IR → mirror -/

def intOpCode : IntOp → Nat
  | .add => 0 | .sub => 1 | .mul => 2 | .addChecked => 3 | .subChecked => 4 | .mulChecked => 5
  | .div => 6 | .rem => 7 | .and => 8 | .or => 9 | .xor => 10 | .shl => 11 | .shr => 12

def intUnOpCode : IntUnOp → Nat
  | .not => 0 | .neg => 1

def numCmpCode : NumCmp → Nat
  | .eq => 0 | .ne => 1 | .lt => 2 | .le => 3 | .gt => 4 | .ge => 5

def widthCode : IntWidth → Nat
  | .u8 => 0 | .u16 => 1 | .u32 => 2 | .u64 => 3 | .i32 => 4 | .i64 => 5
  | .i8 => 6 | .i16 => 7 | .u128 => 8 | .i128 => 9

/-- Scalar codes of the runtime's byte-buffer primitives (`Noema.Canon.MemScalar.toN`): an integer
width is its width code, a float is 6 or 7, and the widths added by WG-6416 follow as `code + 2`. -/
def memCode : MemScalar → Nat
  | .int w => if widthCode w < 6 then widthCode w else widthCode w + 2
  | .float .f32 => 6
  | .float .f64 => 7

def floatOpCode : FloatOp → Nat
  | .add => 0 | .sub => 1 | .mul => 2 | .div => 3 | .min => 4 | .max => 5

def floatUnOpCode : FloatUnOp → Nat
  | .neg => 0 | .abs => 1 | .sqrt => 2

/-- Float width codes of the runtime: binary32 0, binary64 1. -/
def fwCode : FloatWidth → Nat
  | .f32 => 0 | .f64 => 1

/-- Host operations the C runtime does not decide (network and tool kinds): a program that performs
one is refused by the backend, with its name.  The list is the C target's table (`Codegen.C.spec`,
WG-6497), not a copy of it. -/
def refusedOps : List String := Codegen.C.refusedHostOps

/-- Kind codes of the runtime's operation table (the order of `Noema.Authority.Kind.all`); the
window and input kinds (14 to 21, WG-6286) are decided by `codegen/runtime/noema_win.c`. -/
def kindCode : Noema.Authority.Kind → Option Nat
  | .consoleWrite => some 0 | .consoleRead => some 1 | .clock => some 2 | .random => some 3
  | .fsRead => some 4 | .fsWrite => some 5 | .fsCreate => some 6 | .fsDelete => some 7
  | .fsList => some 8 | .fsMeta => some 9
  | .windowOpen => some 14 | .windowClose => some 15 | .windowTitle => some 16
  | .windowPlace => some 17 | .windowInfo => some 18
  | .inputCapture => some 19 | .inputShow => some 20 | .inputPoll => some 21
  | .windowRestore => some 22 | .windowPresent => some 23
  | .fileRead => some 24 | .fileWrite => some 25 | .fileMove => some 26 | .fileRemove => some 27
  | .fileReadBegin => some 28 | .fileReadPoll => some 29 | .streamWrite => some 30
  | .memRead => some 31 | .memBlock => some 32 | .fileMeta => some 33 | .fileList => some 34
  | .gpuOpen => some 40 | .gpuClose => some 41 | .gpuCreate => some 42 | .gpuDestroy => some 43
  | .gpuWrite => some 44 | .gpuSubmit => some 45 | .gpuPresent => some 46 | .gpuRead => some 47
  | _ => none

def primCode (p : Prim) : Except String (String × List Nat) :=
  let ok (n : String) (ns : List Nat) : Except String (String × List Nat) := .ok (n, ns)
  match p with
  | .intAdd => ok "intAdd" [] | .intSub => ok "intSub" [] | .intMul => ok "intMul" []
  | .intDiv => ok "intDiv" [] | .intMod => ok "intMod" [] | .intNeg => ok "intNeg" []
  | .intLt => ok "intLt" [] | .intLe => ok "intLe" [] | .intEq => ok "intEq" []
  | .boolNot => ok "boolNot" [] | .boolAnd => ok "boolAnd" [] | .boolOr => ok "boolOr" []
  | .boolEq => ok "boolEq" []
  | .strAppend => ok "strAppend" [] | .strEq => ok "strEq" [] | .strLen => ok "strLen" []
  | .strOfInt => ok "strOfInt" [] | .strLt => ok "strLt" []
  | .strByteLen => ok "strByteLen" [] | .strByteAt => ok "strByteAt" []
  | .strOfBytes => ok "strOfBytes" [] | .strSlice => ok "strSlice" []
  | .u64Add => ok "u64Add" [] | .u64Sub => ok "u64Sub" [] | .u64Mul => ok "u64Mul" []
  | .u64AddChecked => ok "u64AddChecked" [] | .u64SubChecked => ok "u64SubChecked" []
  | .u64MulChecked => ok "u64MulChecked" [] | .u64Lt => ok "u64Lt" [] | .u64Eq => ok "u64Eq" []
  | .u64OfInt => ok "u64OfInt" [] | .u64ToInt => ok "u64ToInt" []
  | .iBin op w => ok "iBin" [intOpCode op, widthCode w]
  | .iUn op w => ok "iUn" [intUnOpCode op, widthCode w]
  | .iCmp c w => ok "iCmp" [numCmpCode c, widthCode w]
  | .iConv s d => ok "iConv" [widthCode s, widthCode d]
  | .iOfInt w => ok "iOfInt" [widthCode w]
  | .iToInt w => ok "iToInt" [widthCode w]
  | .bytesMake => ok "bytesMake" []
  | .bytesLen => ok "bytesLen" []
  | .bytesGet k => ok "bytesGet" [memCode k]
  | .bytesSet k => ok "bytesSet" [memCode k]
  | .charOfU32 => ok "charOfU32" []
  | .charToU32 => ok "charToU32" []
  | .charCmp c => ok "charCmp" [numCmpCode c]
  | .bytesConcat => ok "bytesConcat" []
  | .bytesSlice => ok "bytesSlice" []
  | .arrEmpty _ => ok "arrEmpty" []
  | .arrLen _ => ok "arrLen" []
  | .arrGet _ => ok "arrGet" []
  | .arrPush _ => ok "arrPush" []
  | .arrSet _ => ok "arrSet" []
  | .arrMake _ => ok "arrMake" []
  | .arrSlice _ => ok "arrSlice" []
  | .arrFold _ _ => ok "arrFold" []
  | .arrMap _ _ => ok "arrMap" []
  | .arrFoldK _ _ => ok "arrFoldK" []
  | .arrMapK _ _ => ok "arrMapK" []
  | .fBin op w => ok "fBin" [floatOpCode op, fwCode w]
  | .fUn op w => ok "fUn" [floatUnOpCode op, fwCode w]
  | .fFma w => ok "fFma" [fwCode w]
  | .fCmp c w => ok "fCmp" [numCmpCode c, fwCode w]
  | .fUno w => ok "fUno" [fwCode w]
  | .fExt => ok "fExt" []
  | .fTrunc => ok "fTrunc" []
  | .fOfInt w => ok "fOfInt" [fwCode w]
  | .fToInt w => ok "fToInt" [fwCode w]
  | .fToIntSat w d => ok "fToIntSat" [fwCode w, widthCode d]
  | .fToBits w => ok "fToBits" [fwCode w]
  | .fOfBits w => ok "fOfBits" [fwCode w]
  | p => .error s!"primitive {reprStr p} is not implemented by the C backend"

def utf8 (s : String) : List Nat := s.toUTF8.toList.map (·.toNat)

def bytesList (b : ByteArray) : List Nat := b.toList.map (·.toNat)

/-- The backend's capability of a kind the C runtime decides (`kindCode`), if its scope is one the plan
can express. -/
def xCapOf (c : Noema.Authority.Capability) (bit : Nat := 0) : Option Codegen.Backend.XCap :=
  match kindCode c.kind, c.scope with
  | some k, .any => some (.mk (k + bit) .any)
  | some k, .unscoped => some (.mk (k + bit) .unscoped)
  | some k, .path r => some (.mk (k + bit) (.path (r.map utf8)))
  | _, _ => none

/-- Capabilities of a manifest are the plan's with this bit or-ed into the kind code (`nrt_auth_cap`). -/
def manifestBit : Nat := 256

/-- The authority manifest the executable embeds (WG-6427): `Noema.Authority.manifestOf` of what the
program requests and its policy permits, restricted to what the C plan can hold (file kinds with a
path scope or any; the C backend refuses every network operation, so no network capability). -/
def embeddedManifest (eff : Noema.Authority.EffectiveAuthority) : Noema.Authority.Policy :=
  (Noema.Authority.manifestOf eff.requested eff.permitted).filter fun c =>
    c.kind.isFile && (xCapOf c).isSome && (match c.scope with | .unscoped => false | _ => true)

/-- The build record entry of the manifest the executable embeds: its text and SHA-256
(`Noema.Authority.manifestRecord`).  `--print-authority` prints the same text from the executable. -/
def authorityRecord (eff : Noema.Authority.EffectiveAuthority) : String :=
  Noema.Authority.manifestRecord (embeddedManifest eff)

/-- The capabilities of the run's plan.  Grants (`granted`) are installed only for kinds that are
neither file nor network kinds: those arrive at run time, from `--allow-read`, `--allow-write` and
`--allow-net` (WG-6427), bounded by the embedded manifest, which the plan carries as capabilities
tagged with `manifestBit`.  Network and tool kinds and network scopes are dropped: no request of a
kind the runtime decides can be covered by them.  The operator's flags (WG-6426) decide whether a
kind granted without a path root survives; a compiled-in file grant never does. -/
def xCapsOf (eff : Noema.Authority.EffectiveAuthority) (flags : Noema.Authority.OperatorFlags := {}) :
    List Codegen.Backend.XCap :=
  ((Noema.Authority.effective eff.requested eff.permitted eff.granted).forOperator flags).filterMap
      (fun c => if c.kind.isFile || c.kind.isNetwork then none else xCapOf c) ++
    (embeddedManifest eff).filterMap (xCapOf · manifestBit)

/-- Name and numeric parameters of a primitive, if the C runtime implements it. -/

def xLit : Lit → Except String Codegen.Backend.XLit
  | .int v =>
    if -(2 ^ 63 : Int) ≤ v ∧ v < 2 ^ 63 then .ok (.int v)
    else .error s!"integer literal {v} is outside 64 bits (the C backend's integers are 64-bit)"
  | .bool b => .ok (.bool b)
  | .str s => .ok (.str (utf8 s))
  | .unit => .ok .unit
  | .u8 v => .ok (.bits 4 v.toNat)
  | .u16 v => .ok (.bits 5 v.toNat)
  | .u32 v => .ok (.bits 6 v.toNat)
  | .u64 v => .ok (.bits 7 v.toNat)
  | .i32 v => .ok (.bits 8 v.toNat)
  | .i64 v => .ok (.bits 9 v.toNat)
  | .f32 v => .ok (.bits 10 v.toNat)
  | .f64 v => .ok (.bits 11 v.toNat)
  | .i8 v => .ok (.bits 13 v.toNat)
  | .i16 v => .ok (.bits 14 v.toNat)
  | .u128 lo hi => .ok (.wide 15 lo.toNat hi.toNat)
  | .i128 lo hi => .ok (.wide 16 lo.toNat hi.toNat)
  | .char c => .ok (.bits 17 c.val.toNat)
  | .bytes b => .ok (.bytes (bytesList b))

open Codegen.Backend in
mutual
/-- Lower a kernel expression to the mirror, as `Noema.Compile.lowerE` lowers it to the IR (the same
function table, in the same order), typing it on the way: a `case` carries the field count of each
alternative's constructor, which the scrutinee's type fixes (the IR leaves it to the value).  `G` is the
typing context, `fs` the lifted functions so far. -/
def xlE (P : Program) (names : List DefId) (G : List Ty) : Noema.Expr → Array XExpr → Except String (XExpr × Ty × Array XExpr)
  | .var i, fs =>
    match G[i]? with
    | some t => .ok (.vr i, t, fs)
    | none => .error "unbound variable"
  | .lit l, fs => do return (.lt (← xLit l), l.ty, fs)
  | .fn dom L cod b, fs => do
    let (b', _, fs1) ← xlE P names (dom :: .arrow dom L cod :: G) b fs
    return (.clo fs1.size, .arrow dom L cod, fs1.push b')
  | .app f a, fs => do
    let (f', tf, fs1) ← xlE P names G f fs
    let (a', _, fs2) ← xlE P names G a fs1
    match tf with
    | .arrow _ _ B => return (.app f' a', B, fs2)
    | _ => throw "application of a non-function"
  | .letE v b, fs => do
    let (v', tv, fs1) ← xlE P names G v fs
    let (b', tb, fs2) ← xlE P names (tv :: G) b fs1
    return (.letb v' b', tb, fs2)
  | .ref d targs, fs =>
    match Noema.Compile.lookupIdx d names, P.def? d with
    | some g, some dd => .ok (.glob g, dd.ty.subst targs, fs)
    | _, _ => .error s!"unknown definition {d}"
  | .con t targs k args, fs => do
    let (args', fs1) ← xlEs P names G args fs
    return (.con (utf8 t) k args', .adt t targs, fs1)
  | .case s alts, fs => do
    let (s', ts, fs1) ← xlE P names G s fs
    match ts with
    | .adt t targs =>
      match P.type? t with
      | some td =>
        let fss := td.ctors.map (·.inst targs)
        let (alts', ty, fs2) ← xlAlts P names G fss alts fs1
        return (.cas s' (fss.map List.length) alts', ty, fs2)
      | none => throw s!"unknown type {t}"
    | _ => throw "case on a non-algebraic value"
  | .prim p args, fs => do
    let (n, ns) ← primCode p.erase
    unless Codegen.C.spec.supports? (String.append "prim." n) do
      throw s!"primitive {n} is not in the C target's supported set"
    let (args', fs1) ← xlEs P names G args fs
    return (.prm n ns args', p.sig.2, fs1)
  | .ite c t e, fs => do
    let (c', _, fs1) ← xlE P names G c fs
    let (t', tt, fs2) ← xlE P names G t fs1
    let (e', _, fs3) ← xlE P names G e fs2
    return (.ifx c' t' e', tt, fs3)
  | .perform op a, fs => do
    if refusedOps.contains op then throw s!"host operation {op} is not decided by the C backend"
    let (a', _, fs1) ← xlE P names G a fs
    match P.eff? op with
    | some sg => return (.perf (utf8 op) a', sg.res, fs1)
    | none => throw s!"unknown effect {op}"
  | .fail ty m, fs => .ok (.fl (utf8 m), ty, fs)
def xlEs (P : Program) (names : List DefId) (G : List Ty) : List Noema.Expr → Array XExpr → Except String (List XExpr × Array XExpr)
  | [], fs => .ok ([], fs)
  | e :: es, fs => do
    let (e', _, fs1) ← xlE P names G e fs
    let (es', fs2) ← xlEs P names G es fs1
    return (e' :: es', fs2)
/-- The alternatives of a `case`: alternative `k` binds the fields `fss[k]`; the type is the first's. -/
def xlAlts (P : Program) (names : List DefId) (G : List Ty) : List (List Ty) → List Noema.Expr → Array XExpr →
    Except String (List XExpr × Ty × Array XExpr)
  | fs :: fss, a :: as, acc => do
    let (a', ty, acc1) ← xlE P names (fs.reverse ++ G) a acc
    let (as', _, acc2) ← xlAlts P names G fss as acc1
    return (a' :: as', ty, acc2)
  | [], [], acc => .ok ([], .unit, acc)
  | _, _, _ => .error "case alternatives do not match the constructors"
end

/-! ## Closed local functions become globals (WG-6448)

A local function that reads nothing of its creation environment but itself (the loops the ingest translation
of `Array.ofList` and `toList` build, a lambda that captures nothing) needs no closure per use: it is made a
global of its own.  Its own variable, and the variable a closed function's creation environment holds for it,
become `glob` references, so that the backend's known-global machinery (fused direct entries, self tail calls as
loops) applies.  A `let` of a `glob` is an alias, replaced the same way. -/
open Codegen.Backend in
/-- The variables an expression reads that are bound outside it (as indices relative to depth `d`). -/
partial def freeIx (fs : Array XExpr) : XExpr → Nat → List Nat
  | .vr i, d => if i ≥ d then [i - d] else []
  | .lt _, _ => []
  | .glob _, _ => []
  | .fl _, _ => []
  | .inp, _ => []
  | .clo f, d => ((freeIx fs (fs.getD f .inp) 2).filter (fun m => m ≥ d)).map (fun m => m - d)
  | .app a b, d => freeIx fs a d ++ freeIx fs b d
  | .letb v b, d => freeIx fs v d ++ freeIx fs b (d + 1)
  | .con _ _ args, d => args.flatMap (fun a => freeIx fs a d)
  | .cas s ar alts, d => freeIx fs s d ++ (alts.zip ar).flatMap (fun (a, n) => freeIx fs a (d + n))
  | .prm _ _ args, d => args.flatMap (fun a => freeIx fs a d)
  | .ifx c t e, d => freeIx fs c d ++ freeIx fs t d ++ freeIx fs e d
  | .perf _ a, d => freeIx fs a d

open Codegen.Backend in
partial def liftRw (base : Nat) : XExpr → List (Option Nat) → StateM (Array XExpr × Array XExpr) XExpr
  | .vr i, env => pure (match env[i]? with | some (some k) => .glob k | _ => .vr i)
  | .lt l, _ => pure (.lt l)
  | .glob k, _ => pure (.glob k)
  | .fl m, _ => pure (.fl m)
  | .inp, _ => pure .inp
  | .clo f, env => do
    let (fs, _) ← get
    let body := fs.getD f .inp
    let closed := (freeIx fs body 2).all (fun m => match env[m]? with | some (some _) => true | _ => false)
    if closed then
      let (fs0, ns) ← get
      let gid := base + ns.size
      set (fs0, ns.push (.clo f))
      let b' ← liftRw base body (none :: some gid :: env)
      modify (fun (fs1, ns1) => (fs1.set! f b', ns1))
      pure (.glob gid)
    else
      let b' ← liftRw base body (none :: none :: env)
      modify (fun (fs1, ns1) => (fs1.set! f b', ns1))
      pure (.clo f)
  | .app a b, env => do pure (.app (← liftRw base a env) (← liftRw base b env))
  | .letb v b, env => do
    let v' ← liftRw base v env
    let k : Option Nat := match v' with | .glob g => some g | _ => none
    pure (.letb v' (← liftRw base b (k :: env)))
  | .con t k args, env => do pure (.con t k (← args.mapM (fun a => liftRw base a env)))
  | .cas s ar alts, env => do
    let s' ← liftRw base s env
    let alts' ← (alts.zip ar).mapM (fun (a, n) => liftRw base a (List.replicate n none ++ env))
    pure (.cas s' ar alts')
  | .prm n ns args, env => do pure (.prm n ns (← args.mapM (fun a => liftRw base a env)))
  | .ifx c t e, env => do pure (.ifx (← liftRw base c env) (← liftRw base t env) (← liftRw base e env))
  | .perf op a, env => do pure (.perf op (← liftRw base a env))

open Codegen.Backend in
def liftClosed (fs : List XExpr) (gs : List XExpr) (e : XExpr) : List XExpr × List XExpr × XExpr :=
  let base := gs.length
  let act : StateM (Array XExpr × Array XExpr) (List XExpr × XExpr) := do
    -- a global that is a closure stays one (its arity is what direct calls rely on); its own variable is the global
    let gs' ← (gs.zip (List.range gs.length)).mapM (fun (g, i) =>
      match g with
      | .clo f => do
        let (fs0, _) ← get
        let b' ← liftRw base (fs0.getD f .inp) (none :: some i :: [])
        modify (fun (fs1, ns1) => (fs1.set! f b', ns1))
        pure (.clo f)
      | _ => liftRw base g [])
    let e' ← liftRw base e []
    pure (gs', e')
  let ((gs', e'), (fs', ns)) := act.run (fs.toArray, #[])
  (fs'.toList, gs' ++ ns.toList, e')

/-- The backend's mirror of a snapshot and an entry expression (evaluated), typed as above: one
global per definition in canonical order, the entry last. -/
def xOfProgram (s : Snapshot) (entry : Noema.Expr) (eff : Noema.Authority.EffectiveAuthority) (input : Bool := false) (lift : Bool := true) :
    Except String Codegen.Backend.XProgram := do
  let P := s.toProgram
  let names := defNames s
  let mut fs : Array Codegen.Backend.XExpr := #[]
  let mut gs : Array Codegen.Backend.XExpr := #[]
  for d in names do
    match P.def? d with
    | none => throw s!"unknown definition {d}"
    | some dd =>
      let (b, _, fs1) ← xlE P names [] dd.body fs
      fs := fs1
      gs := gs.push b
  let (e, _, fs2) ← xlE P names [] entry fs
  let e' := if input then Codegen.Backend.XExpr.app e .inp else e
  let (fl, gl, el) := if lift then liftClosed fs2.toList gs.toList e' else (fs2.toList, gs.toList, e')
  return .mk fl gl el (xCapsOf eff)

/-- The mirror of a program whose entry is a function of the run-time input: the entry is applied to
the input the program reads at start (`Codegen.Backend.XExpr.inp`). -/
def xOfProgramInput (s : Snapshot) (entry : Noema.Expr) (eff : Noema.Authority.EffectiveAuthority) :
    Except String Codegen.Backend.XProgram := xOfProgram s entry eff true

/-! ## Mirror → data value (the input of the ingested backend) -/

def dNat (n : Nat) : DataVal := .lit (.int n)
def dNats (xs : List Nat) : DataVal := xs.foldr (fun x acc => .con "lean.List" 1 [dNat x, acc]) (.con "lean.List" 0 [])
def dList (xs : List DataVal) : DataVal := xs.foldr (fun x acc => .con "lean.List" 1 [x, acc]) (.con "lean.List" 0 [])
def dLit : Codegen.Backend.XLit → DataVal
  | .int v => .con "lean.Codegen.Backend.XLit" 0 [.lit (.int v)]
  | .bool b => .con "lean.Codegen.Backend.XLit" 1 [.lit (.bool b)]
  | .unit => .con "lean.Codegen.Backend.XLit" 2 []
  | .str bs => .con "lean.Codegen.Backend.XLit" 3 [dNats bs]
  | .bits k v => .con "lean.Codegen.Backend.XLit" 4 [dNat k, dNat v]
  | .bytes bs => .con "lean.Codegen.Backend.XLit" 5 [dNats bs]
  | .wide k lo hi => .con "lean.Codegen.Backend.XLit" 6 [dNat k, dNat lo, dNat hi]

mutual
def dExpr : Codegen.Backend.XExpr → DataVal
  | .vr i => .con "lean.Codegen.Backend.XExpr" 0 [dNat i]
  | .lt l => .con "lean.Codegen.Backend.XExpr" 1 [dLit l]
  | .clo f => .con "lean.Codegen.Backend.XExpr" 2 [dNat f]
  | .app f a => .con "lean.Codegen.Backend.XExpr" 3 [dExpr f, dExpr a]
  | .letb v b => .con "lean.Codegen.Backend.XExpr" 4 [dExpr v, dExpr b]
  | .glob g => .con "lean.Codegen.Backend.XExpr" 5 [dNat g]
  | .con t k args => .con "lean.Codegen.Backend.XExpr" 6 [dNats t, dNat k, dExprs args]
  | .cas s ar alts => .con "lean.Codegen.Backend.XExpr" 7 [dExpr s, dNats ar, dExprs alts]
  | .prm n ns args => .con "lean.Codegen.Backend.XExpr" 8 [.lit (.str n), dNats ns, dExprs args]
  | .ifx c t e => .con "lean.Codegen.Backend.XExpr" 9 [dExpr c, dExpr t, dExpr e]
  | .perf op a => .con "lean.Codegen.Backend.XExpr" 10 [dNats op, dExpr a]
  | .fl m => .con "lean.Codegen.Backend.XExpr" 11 [dNats m]
  | .inp => .con "lean.Codegen.Backend.XExpr" 12 []
def dExprs : List Codegen.Backend.XExpr → DataVal
  | [] => .con "lean.List" 0 []
  | e :: es => .con "lean.List" 1 [dExpr e, dExprs es]
end

def dScope : Codegen.Backend.XScope → DataVal
  | .any => .con "lean.Codegen.Backend.XScope" 0 []
  | .unscoped => .con "lean.Codegen.Backend.XScope" 1 []
  | .path cs => .con "lean.Codegen.Backend.XScope" 2 [dList (cs.map dNats)]

def dCap : Codegen.Backend.XCap → DataVal
  | .mk k s => .con "lean.Codegen.Backend.XCap" 0 [dNat k, dScope s]

def dProgram : Codegen.Backend.XProgram → DataVal
  | .mk fs gs e caps => .con "lean.Codegen.Backend.XProgram" 0 [dExprs fs, dExprs gs, dExpr e, dList (caps.map dCap)]

/-! ## Ingest and run -/

/-- Ingest `Codegen.Backend.emitC` (and what it refers to) into kernel objects. -/
def ingestBackend : IO (Except String (List (ObjId × SemObject))) := do
  unsafe enableInitializersExecution
  initSearchPath (← findSysroot)
  let env ← importModules #[{ module := `Codegen.Backend.Lower }] {} (loadExts := true)
  let ctx : Core.Context := { fileName := "<cbackend>", fileMap := default, maxHeartbeats := 0 }
  let consts := [`Codegen.Backend.emitC, `Codegen.Backend.emitBatch]
  let (ing0, _) ← ((NoemaShell.Ingest.ingest consts).run').toIO ctx { env }
  let ing := ing0.pruneTo (consts.map NoemaShell.Ingest.irName)
  unless ing.unsupported.isEmpty do
    return .error ("unsupported: " ++ "; ".intercalate (ing.unsupported.map fun u => s!"{u.name}: {u.head}: {u.reason}"))
  match Noema.Ingest.translate "lean" ing.decls with
  | .ok es => return .ok es
  | .error ds => return .error s!"translate: {ds.length} errors"

/-- The C text of a backend program, computed by the ingested backend on the reference machine. -/
def emitOf (objs : List (ObjId × SemObject)) (xp : Codegen.Backend.XProgram) : Except String String := do
  let snap := objs.foldl (fun (s : Snapshot) (kv : ObjId × SemObject) => s.insert kv.1 kv.2) Snapshot.empty
  let prog := snap.toProgram
  match (Noema.run prog 100000000000 (applyConfig (.ref "lean.Codegen.Backend.emitC" []) (dProgram xp).toValue)).1 with
  | .value (.lit (.str c)) => return c
  | _ => throw "emitC: the backend did not return a string"

/-- The C text of several backend programs as one translation unit (WG-6324): program `i` is named
`p<i>` (its entry `p<i>main_entry`), with one prelude and no name shared between programs. -/
def emitOfBatch (objs : List (ObjId × SemObject)) (xps : List Codegen.Backend.XProgram) : Except String String := do
  let snap := objs.foldl (fun (s : Snapshot) (kv : ObjId × SemObject) => s.insert kv.1 kv.2) Snapshot.empty
  let prog := snap.toProgram
  match (Noema.run prog 100000000000 (applyConfig (.ref "lean.Codegen.Backend.emitBatch" []) (dList (xps.map dProgram)).toValue)).1 with
  | .value (.lit (.str c)) => return c
  | _ => throw "emitBatch: the backend did not return a string"

/-- The C text of an IR program (its entry evaluated). -/
def emitC (objs : List (ObjId × SemObject)) (s : Snapshot) (entry : Noema.Expr) (eff : Noema.Authority.EffectiveAuthority) :
    Except String String := do
  emitOf objs (← xOfProgram s entry eff)

/-- The C text of an IR program whose entry is applied to the run-time input. -/
def emitCInput (objs : List (ObjId × SemObject)) (s : Snapshot) (entry : Noema.Expr) (eff : Noema.Authority.EffectiveAuthority) :
    Except String String := do
  emitOf objs (← xOfProgramInput s entry eff)

/-! ## Compile flags

The C text is compiled by the pinned gcc tool object (`NoemaTests.PinnedGcc`), with these flags.
The generated code calls itself for every call of the program (a closure body is a C function and
there is no loop construct), so a program that recurses a million deep needs a stack of that many
frames.  The backend's compile flags therefore carry the stack reservation (`-Wl,--stack`): the
operating system commits it page by page, so a program that does not recurse deeply pays nothing. -/

def cflags : List String := Codegen.C.flags ++ ["-w"]

/-- The stack the generated program may use: 1 GiB reserved (not committed). -/
def stackBytes : Nat := 1073741824

def ldflags : List String := [s!"-Wl,--stack,{stackBytes}", "-luser32", "-lgdi32", "-luserenv", "-ladvapi32"]

end NoemaTests.CBackend
