import Noema.Wasm.Gen
import Noema.Wasm.Interp
import Noema.Compile.IRLower
import Noema.Build.Named
/-!
# Differential testing of the Wasm backend against the IR machine

Relates outcomes of the generated Wasm module, run by `Noema.Wasm.Interp`, back to
outcomes of `Noema.Compile.irRun` on the same IR program:

* `decodeVal` reads a boxed value out of linear memory as an `IRValue` (closures
  included: code index and environment, constructors with their type name);
* `writeVal` is the host side of effect responses: it allocates a boxed value in the
  instance's memory with the module's own bump allocator;
* `runIR` / `runWasm` drive both machines with the same host (`Host`), recording the
  trace of effect requests (operation and decoded argument);
* `DOut` is the common outcome: value, kernel failure with its message, the backend's
  documented range trap, other traps, fuel exhaustion, refused instantiation.

`diffReport s e host env` lowers `e` over snapshot `s`, generates the module, checks
validation and the binary round trip `decode (encode m) = some m`, and runs both
sides.  The `#guard`s below are the differential checks (evaluated at build time).
This is *testing*: the code generator has no correctness proof.
-/
namespace Noema.Wasm.Diff

open Noema Noema.Compile Noema.Wasm Noema.Wasm.Gen

/-! ## Comparing IR values -/

mutual
def valBeq : IRValue → IRValue → Bool
  | .lit a, .lit b => a == b
  | .clo f e, .clo g e' => f == g && valsBeq e e'
  | .con t k fs, .con t' k' fs' => t == t' && k == k' && valsBeq fs fs'
  | .arr ⟨vs⟩, .arr ⟨ws⟩ => valsBeq vs ws
  | _, _ => false
def valsBeq : List IRValue → List IRValue → Bool
  | [], [] => true
  | a :: as, b :: bs => valBeq a b && valsBeq as bs
  | _, _ => false
end

mutual
def valFmt : IRValue → String
  | .lit l => reprStr l
  | .clo f e => s!"<clo f{f} [" ++ valsFmt e ++ "]>"
  | .con t k fs => s!"{t}#{k}(" ++ valsFmt fs ++ ")"
  | .arr ⟨vs⟩ => "#[" ++ valsFmt vs ++ "]"
def valsFmt : List IRValue → String
  | [] => ""
  | [v] => valFmt v
  | v :: vs => valFmt v ++ ", " ++ valsFmt vs
end

/-! ## Reading boxed values -/

def rd (mem : ByteArray) (a n : Nat) : Option Nat := readLE mem a n

def readBytes (mem : ByteArray) (p : Nat) : Option (List UInt8) := do
  let len ← rd mem (p + 4) 4
  if p + 8 + len ≤ mem.size then some (mem.extract (p + 8) (p + 8 + len)).toList else none

/-- The scalar literal of kind `kind` with bit pattern `v`. -/
def scalarLit (kind : Nat) (v : Nat) : Option Lit :=
  if kind = kU8 then some (.u8 (UInt8.ofNat v))
  else if kind = kU16 then some (.u16 (UInt16.ofNat v))
  else if kind = kU32 then some (.u32 (UInt32.ofNat v))
  else if kind = kI32 then some (.i32 (UInt32.ofNat v))
  else if kind = kI64 then some (.i64 (UInt64.ofNat v))
  else if kind = kF32 then some (.f32 (UInt32.ofNat v))
  else if kind = kF64 then some (.f64 (UInt64.ofNat v))
  else none

def readStr (mem : ByteArray) (p : Nat) : Option String := do
  let len ← rd mem (p + 4) 4
  if p + 12 + len ≤ mem.size then String.fromUTF8? (mem.extract (p + 12) (p + 12 + len)) else none

mutual
/-- Decode the boxed value at address `p` (at most `fuel` nested boxes). -/
def decodeVal (tys : List TypeId) (mem : ByteArray) : Nat → Nat → Option IRValue
  | 0, _ => none
  | fuel + 1, p => do
    let kind ← rd mem p 4
    if kind = kInt then
      let v ← rd mem (p + 8) 8
      pure (.lit (.int (toS64 (UInt64.ofNat v))))
    else if kind = kBool then
      let b ← rd mem (p + 4) 4
      pure (.lit (.bool (b ≠ 0)))
    else if kind = kUnit then pure (.lit .unit)
    else if kind = kU64 then
      let v ← rd mem (p + 8) 8
      pure (.lit (.u64 (UInt64.ofNat v)))
    else if kind = kStr then
      let s ← readStr mem p
      pure (.lit (.str s))
    else if kind = kBytes then
      let bs ← readBytes mem p
      pure (.lit (.bytes (ByteArray.ofBytes bs)))
    else if kind = kU8 ∨ kind = kU16 ∨ kind = kU32 ∨ kind = kI32 ∨ kind = kI64 ∨ kind = kF32 ∨ kind = kF64 then
      let v ← rd mem (p + 8) 8
      let l ← scalarLit kind v
      pure (.lit l)
    else if kind = kClo then
      let f ← rd mem (p + 4) 4
      let env ← rd mem (p + 8) 4
      let vs ← decodeEnv tys mem fuel env
      pure (.clo f vs)
    else if kind = kCon then
      let tid ← rd mem (p + 4) 4
      let tag ← rd mem (p + 8) 4
      let n ← rd mem (p + 12) 4
      let t ← tys[tid]?
      let fs ← (List.range n).mapM fun j => do
        let fp ← rd mem (p + 16 + 4 * j) 4
        decodeVal tys mem fuel fp
      pure (.con t tag fs)
    else none
/-- Decode an environment (linked list of cons cells, `0` = empty). -/
def decodeEnv (tys : List TypeId) (mem : ByteArray) : Nat → Nat → Option (List IRValue)
  | 0, _ => none
  | fuel + 1, c =>
    if c = 0 then some []
    else do
      let h ← rd mem c 4
      let t ← rd mem (c + 4) 4
      let v ← decodeVal tys mem fuel h
      let vs ← decodeEnv tys mem fuel t
      pure (v :: vs)
end

/-! ## Writing host responses -/

/-- Allocate `n` bytes with the module's bump allocator (global 0), growing memory. -/
def hostAlloc (s : Store) (n : Nat) : Option (Store × Nat) :=
  match s.globals[gHp]? with
  | some (.i32 hp) =>
    let p := hp.toNat
    let new := align8 (p + n)
    let mem := if new ≤ s.mem.size then s.mem
      else s.mem ++ zeroBytes ((new - s.mem.size + pageSize - 1) / pageSize * pageSize)
    if mem.size > maxPagesLimit * pageSize then none
    else some ({ mem := mem, globals := s.globals.setIfInBounds gHp (.i32 (UInt32.ofNat new)) }, p)
  | _ => none

def writePtrs (mem : ByteArray) (a : Nat) : List Nat → Option ByteArray
  | [] => some mem
  | p :: ps => do
    let mem' ← writeLE mem a 4 p
    writePtrs mem' (a + 4) ps

def boxScalar (s : Store) (kind : Nat) (size : Nat) (payloadOff payloadWidth payload : Nat) : Option (Store × Nat) := do
  let (s, p) ← hostAlloc s size
  let mem ← writeLE s.mem p 4 kind
  let mem ← writeLE mem (p + payloadOff) payloadWidth payload
  pure ({ s with mem := mem }, p)

mutual
/-- Box an IR value in the instance's memory (closures cannot be supplied by a host). -/
def writeVal (tys : List TypeId) (s : Store) : IRValue → Option (Store × Nat)
  | .lit (.int v) => if minI64 ≤ v ∧ v ≤ maxI64 then boxScalar s kInt 16 8 8 (wrapInt 64 v) else none
  | .lit (.bool b) => boxScalar s kBool 8 4 4 (if b then 1 else 0)
  | .lit .unit => some (s, unitAddr)
  | .lit (.u64 v) => boxScalar s kU64 16 8 8 v.toNat
  | .lit (.str str) => do
    let bs := str.toUTF8.data.toList
    let (s, p) ← hostAlloc s (12 + bs.length)
    let mem ← writeLE s.mem p 4 kStr
    let mem ← writeLE mem (p + 4) 4 bs.length
    let mem ← writeLE mem (p + 8) 4 str.length
    pure ({ s with mem := writeBytes mem (p + 12) bs }, p)
  | .lit (.u8 v) => boxScalar s kU8 16 8 8 v.toNat
  | .lit (.u16 v) => boxScalar s kU16 16 8 8 v.toNat
  | .lit (.u32 v) => boxScalar s kU32 16 8 8 v.toNat
  | .lit (.i32 v) => boxScalar s kI32 16 8 8 v.toNat
  | .lit (.i64 v) => boxScalar s kI64 16 8 8 v.toNat
  | .lit (.f32 v) => boxScalar s kF32 16 8 8 v.toNat
  | .lit (.f64 v) => boxScalar s kF64 16 8 8 v.toNat
  | .lit (.bytes bs) => do
    let (s, p) ← hostAlloc s (8 + bs.bytes.length)
    let mem ← writeLE s.mem p 4 kBytes
    let mem ← writeLE mem (p + 4) 4 bs.bytes.length
    pure ({ s with mem := writeBytes mem (p + 8) bs.bytes }, p)
  | .lit (.i8 _) | .lit (.i16 _) | .lit (.u128 _ _) | .lit (.i128 _ _) | .lit (.char _) => none
  | .clo _ _ => none
  | .arr _ => none
  | .con t tag fs => do
    let tid ← tys.idxOf? t
    let (s, ptrs) ← writeVals tys s fs
    let (s, p) ← hostAlloc s (16 + 4 * ptrs.length)
    let mem ← writeLE s.mem p 4 kCon
    let mem ← writeLE mem (p + 4) 4 tid
    let mem ← writeLE mem (p + 8) 4 tag
    let mem ← writeLE mem (p + 12) 4 ptrs.length
    let mem ← writePtrs mem (p + 16) ptrs
    pure ({ s with mem := mem }, p)
def writeVals (tys : List TypeId) (s : Store) : List IRValue → Option (Store × List Nat)
  | [] => some (s, [])
  | v :: vs => do
    let (s, p) ← writeVal tys s v
    let (s, ps) ← writeVals tys s vs
    pure (s, p :: ps)
end

/-! ## Common outcomes and drivers -/

inductive DOut where
  | value (v : IRValue)
  | failed (msg : String)
  /-- The backend's documented range trap ("int out of backend range"). -/
  | rangeTrap
  | trap (msg : String)
  | exhausted
  | refused (name : String)
  | error (why : String)
  deriving Inhabited

def DOut.beq : DOut → DOut → Bool
  | .value a, .value b => valBeq a b
  | .failed a, .failed b => a == b
  | .rangeTrap, .rangeTrap => true
  | .trap a, .trap b => a == b
  | .exhausted, .exhausted => true
  | .refused a, .refused b => a == b
  | .error a, .error b => a == b
  | _, _ => false

def DOut.fmt : DOut → String
  | .value v => "value " ++ valFmt v
  | .failed m => "failed " ++ m
  | .rangeTrap => "trap " ++ rangeMsg
  | .trap m => "trap " ++ m
  | .exhausted => "exhausted"
  | .refused n => "refused " ++ n
  | .error w => "error " ++ w

abbrev Trace := List (EffId × IRValue)

def traceBeq : Trace → Trace → Bool
  | [], [] => true
  | (o, v) :: as, (o', v') :: bs => o == o' && valBeq v v' && traceBeq as bs
  | _, _ => false

/-- A host: answers effect requests (or refuses with `none`). -/
abbrev Host := EffId → IRValue → Option IRValue

def noHost : Host := fun _ _ => none

def irLoop (prog : IRProgram) (host : Host) (fuel : Nat) : Nat → IRConfig → Trace → DOut × Trace
  | 0, _, tr => (.error "too many host calls", tr.reverse)
  | r + 1, c, tr =>
    match (irRun prog fuel c).1 with
    | .value v => (.value v, tr.reverse)
    | .failed m => (.failed m, tr.reverse)
    | .stuck w => (.trap ("stuck: " ++ w), tr.reverse)
    | .exhausted _ => (.exhausted, tr.reverse)
    | .request op v k =>
      match host op v with
      | some resp => irLoop prog host fuel r (irResume k resp) ((op, v) :: tr)
      | none => (.error ("host refused " ++ op), ((op, v) :: tr).reverse)

def decodeFuel : Nat := 1000000

def classifyTrap (inst : Inst) (msg : String) : DOut :=
  match inst.store.globals[gKind]? with
  | some (.i32 k) =>
    if k.toNat = fkFail then
      match inst.store.globals[gMsg]? with
      | some (.i32 mp) =>
        match readStr inst.store.mem mp.toNat with
        | some s => .failed s
        | none => .error "undecodable failure message"
      | _ => .error "missing failure message"
    else if k.toNat = fkRange then .rangeTrap
    else if k.toNat = fkOom then .trap "out of memory"
    else .trap msg
  | _ => .trap msg

def opOfImport (info : Info) (name : String) : Option EffId :=
  info.ops.find? fun op => importModule ++ "." ++ importName op == name

def wasmLoop (info : Info) (host : Host) (fuel : Nat) : Nat → Outcome → Trace → DOut × Trace
  | 0, _, tr => (.error "too many host calls", tr.reverse)
  | r + 1, o, tr =>
    match o with
    | .value [.i32 p] inst =>
      match decodeVal info.tys inst.store.mem decodeFuel p.toNat with
      | some v => (.value v, tr.reverse)
      | none => (.error "undecodable result", tr.reverse)
    | .value _ _ => (.error "unexpected result shape", tr.reverse)
    | .trap msg inst => (classifyTrap inst msg, tr.reverse)
    | .exhausted _ => (.exhausted, tr.reverse)
    | .hostCall name [.i32 p] k =>
      match opOfImport info name with
      | none => (.error ("unknown import " ++ name), tr.reverse)
      | some op =>
        match decodeVal info.tys k.st.store.mem decodeFuel p.toNat with
        | none => (.error "undecodable effect argument", tr.reverse)
        | some arg =>
          match host op arg with
          | none => (.error ("host refused " ++ op), ((op, arg) :: tr).reverse)
          | some resp =>
            match writeVal info.tys k.st.store resp with
            | none => (.error "host response not representable", ((op, arg) :: tr).reverse)
            | some (store', rp) =>
              wasmLoop info host fuel r
                (resume { k with st := { k.st with store := store' } } [.i32 (UInt32.ofNat rp)] fuel)
                ((op, arg) :: tr)
    | .hostCall _ _ _ => (.error "unexpected host call shape", tr.reverse)

def irFuel : Nat := 2000000
def wasmFuel : Nat := 100000000
def maxRounds : Nat := 64

/-- Run an IR program to completion with `host`. -/
def runIR (prog : IRProgram) (host : Host) : DOut × Trace :=
  irLoop prog host irFuel maxRounds prog.start []

/-- Instantiate the generated module under `env` and run `main` with `host`. -/
def runWasm (m : Module) (info : Info) (env : ImportEnv) (host : Host) : DOut × Trace :=
  match instantiate m env with
  | .error (.ungrantedImport n) => (.refused n, [])
  | .error (.invalid ds) => (.error s!"invalid module ({ds.length} diagnostics)", [])
  | .error (.malformed w) => (.error ("malformed module: " ++ w), [])
  | .ok inst => wasmLoop info host wasmFuel maxRounds (invoke inst "main" [] wasmFuel) []

structure Report where
  ir : DOut
  irTrace : Trace
  wasm : DOut
  wasmTrace : Trace
  valid : Bool
  roundTrip : Bool
  deriving Inhabited

/-- Lower, generate, validate, round-trip the binary, and run both sides.  `env`
defaults to exactly the imports the module needs. -/
def diffReport (s : Snapshot) (e : Expr) (host : Host := noHost) (env : Option ImportEnv := none) : Report :=
  match lower s e with
  | .error _ => ⟨.error "lowering failed", [], .error "lowering failed", [], false, false⟩
  | .ok prog =>
    let (m, info) := genWasmInfo prog
    let (io, it) := runIR prog host
    let (wo, wt) := runWasm m info (env.getD (requiredImports prog)) host
    ⟨io, it, wo, wt, (validate m).isEmpty, decode (encode m) == some m⟩

/-- The differential verdict: both sides agree on the outcome and on the effect trace,
and the module validates and survives the binary round trip. -/
def Report.agree (r : Report) : Bool :=
  r.valid && r.roundTrip && r.ir.beq r.wasm && traceBeq r.irTrace r.wasmTrace

def Report.fmt (r : Report) : String :=
  s!"ir: {r.ir.fmt} | wasm: {r.wasm.fmt} | valid {r.valid} | roundtrip {r.roundTrip} | " ++
  s!"traces {r.irTrace.length}/{r.wasmTrace.length}"

/-! ## Batched differential runs (WG-6266)

Building the Wasm module of a one-primitive program, validating it, round-tripping its binary and
instantiating it costs far more than evaluating the primitive, and every such module carries the same
runtime.  `diffMany` therefore packs consecutive cases that complete on the IR machine with a plain value
and no effect into one program, the tuple of their expressions, and compares the two machines on that one
module.  The tuple's value is the tuple of the cases' values, so agreement on it is agreement on every
case, with the same value comparison (`valBeq`, bit-exact literals).  Everything else is left to
`diffReport` one case at a time: cases that fail or trap, effects, and every case of a tuple that does
not agree, so a disagreement is always reported against the single case that causes it. -/

def batchSize : Nat := 48

def tupleTy : TypeId := "t.Tup"

/-- The value of `e` on the IR machine when it is a plain value reached with no effect. -/
def plainValue (s : Snapshot) (e : Expr) : Option IRValue :=
  match lower s e with
  | .error _ => none
  | .ok prog =>
    match runIR prog noHost with
    | (.value v, []) => some v
    | _ => none

def tupleFields : IRValue → Option (List IRValue)
  | .con t 0 fs => if t == tupleTy then some fs else none
  | _ => none

/-- Reports for the cases of `cands`, from one comparison of their tuple, when it agrees. -/
def batchReports (s : Snapshot) (cands : List Expr) : Option (List Report) :=
  let r := diffReport s (.con tupleTy [] 0 cands)
  if !r.agree then none else
  match r.ir, r.wasm with
  | .value iv, .value wv =>
    match tupleFields iv, tupleFields wv with
    | some ics, some wcs =>
      if ics.length == cands.length && wcs.length == cands.length then
        some ((ics.zip wcs).map fun (i, w) => ⟨.value i, [], .value w, [], r.valid, r.roundTrip⟩)
      else none
    | _, _ => none
  | _, _ => none

/-- Merge: the next batch report for each candidate, a single-case report for every other case. -/
def mergeReports (s : Snapshot) : List (Expr × Bool) → List Report → List Report
  | [], _ => []
  | (_, true) :: rest, r :: rs => r :: mergeReports s rest rs
  | (e, _) :: rest, rs => diffReport s e :: mergeReports s rest rs

def diffChunk (s : Snapshot) (chunk : List Expr) : List Report :=
  let tagged := chunk.map fun e => (e, (plainValue s e).isSome)
  let cands := tagged.filterMap fun (e, c) => if c then some e else none
  match (if cands.length < 2 then none else batchReports s cands) with
  | some rs => mergeReports s tagged rs
  | none => chunk.map (diffReport s)

/-- `diffReport` of every expression, in order, batched as described above. -/
def diffMany (s : Snapshot) (es : List Expr) : List Report :=
  let rec go : Nat → List Expr → List Report
    | 0, _ => []
    | _ + 1, [] => []
    | fuel + 1, es => diffChunk s (es.take batchSize) ++ go fuel (es.drop batchSize)
  go (es.length + 1) es

/-! ## Test programs -/

open N

def ex (n : NExpr) : Expr :=
  match n.toDB [] with
  | .ok e => e
  | .error m => .fail .unit m

def defn (id : DefId) (ty : Ty) (body : NExpr) : ObjId × SemObject := (id, .defn ⟨0, ty, ex body⟩)

def intList : Ty := .adt "t.List" []
def nilE : NExpr := .con "t.List" [] 0 []
def consE (h t : NExpr) : NExpr := .con "t.List" [] 1 [h, t]
def listOf : List Int → NExpr
  | [] => nilE
  | x :: xs => consE (int x) (listOf xs)

def factBody : NExpr :=
  .fn "fact" "n" .int [] .int
    (.ite (le (v "n") (int 0)) (int 1) (mul (v "n") (.app (.ref "t.fact" []) (sub (v "n") (int 1)))))

def fibBody : NExpr :=
  .fn "fib" "n" .int [] .int
    (.ite (lt (v "n") (int 2)) (v "n")
      (add (.app (v "fib") (sub (v "n") (int 1))) (.app (v "fib") (sub (v "n") (int 2)))))

def evenBody : NExpr :=
  .fn "_" "n" .int [] .bool (.ite (eq (v "n") (int 0)) (bool true) (.app (.ref "t.odd" []) (sub (v "n") (int 1))))
def oddBody : NExpr :=
  .fn "_" "n" .int [] .bool (.ite (eq (v "n") (int 0)) (bool false) (.app (.ref "t.even" []) (sub (v "n") (int 1))))

def mapBody : NExpr :=
  .fn "_" "f" (Ty.fn1 .int .int) [] (Ty.fn1 intList intList)
    (.fn "go" "l" intList [] intList
      (.case (v "l") [([], nilE), (["h", "t"], consE (.app (v "f") (v "h")) (.app (v "go") (v "t")))]))

def sumBody : NExpr :=
  .fn "sum" "l" intList [] .int
    (.case (v "l") [([], int 0), (["h", "t"], add (v "h") (.app (v "sum") (v "t")))])

def listType : ObjId × SemObject := ("t.List", .type ⟨0, [⟨"nil", []⟩, ⟨"cons", [.int, intList]⟩]⟩)

/-- One snapshot with every test definition. -/
def snap : Snapshot := Snapshot.ofList [
  listType,
  defn "t.even" (Ty.fn1 .int .bool) evenBody,
  defn "t.fact" (Ty.fn1 .int .int) factBody,
  defn "t.fib" (Ty.fn1 .int .int) fibBody,
  defn "t.map" (Ty.fn2 (Ty.fn1 .int .int) intList intList) mapBody,
  defn "t.odd" (Ty.fn1 .int .bool) oddBody,
  defn "t.sum" (Ty.fn1 intList .int) sumBody]

def call1 (d : DefId) (a : NExpr) : NExpr := .app (.ref d []) a

def tup (args : List NExpr) : NExpr := .con "t.Tup" [] 0 args

def eFact (n : Int) : Expr := ex (call1 "t.fact" (int n))
def eFib : Expr := ex (call1 "t.fib" (int 15))
def eEven : Expr := ex (tup [call1 "t.even" (int 7), call1 "t.odd" (int 7), call1 "t.even" (int 10)])
def eListSum : Expr :=
  ex (call1 "t.sum" (app2 (.ref "t.map" []) (lam "x" .int .int (mul (v "x") (v "x"))) (listOf [1, 2, 3, 4])))
def eListMap : Expr :=
  ex (app2 (.ref "t.map" []) (lam "x" .int .int (add (v "x") (int 1))) (listOf [1, -2, 3]))
def eClosures : Expr :=
  ex (.letE "k" (int 5)
    (.letE "addk" (lam "x" .int .int (add (v "x") (v "k")))
      (.letE "twice" (lam "f" (Ty.fn1 .int .int) (Ty.fn1 .int .int) (lam "y" .int .int (.app (v "f") (.app (v "f") (v "y")))))
        (.app (.app (v "twice") (v "addk")) (int 1)))))
def eClosureValue : Expr := ex (.letE "k" (int 5) (lam "x" .int .int (add (v "x") (v "k"))))
def eStrings : Expr :=
  ex (.letE "s" (.prim .strAppend [str "héllo", str " wörld ∀"])
    (tup [v "s", .prim .strLen [v "s"],
      .prim .strAppend [.prim .strOfInt [int (-(2 ^ 63))], .prim .strAppend [str ",", .prim .strOfInt [int 0]]],
      .prim .strOfInt [int 1234567890123],
      .prim .strEq [v "s", str "héllo wörld ∀"], .prim .strEq [v "s", str "héllo"],
      .prim .strEq [str "abc", str "abd"]]))
def eU64Overflow : Expr := ex (.prim .u64AddChecked [u64 0xFFFFFFFFFFFFFFFF, u64 1])
def eU64Ops : Expr :=
  ex (tup [.prim .u64Add [u64 0xFFFFFFFFFFFFFFFF, u64 2], .prim .u64Sub [u64 0, u64 1],
    .prim .u64Mul [u64 0x100000000, u64 0x100000001], .prim .u64MulChecked [u64 0xFFFFFFFF, u64 0xFFFFFFFF],
    .prim .u64SubChecked [u64 10, u64 3], .prim .u64Lt [u64 0x8000000000000000, u64 1],
    .prim .u64Eq [u64 7, u64 7], .prim .u64OfInt [int 12345], .prim .u64ToInt [u64 0x7FFFFFFFFFFFFFFF]])
def eU64Underflow : Expr := ex (.prim .u64SubChecked [u64 1, u64 2])
def eU64MulOverflow : Expr := ex (.prim .u64MulChecked [u64 0x100000000, u64 0x100000000])
def eU64OfNeg : Expr := ex (.prim .u64OfInt [int (-1)])
def eDivZero : Expr := ex (add (int 1) (.prim .intDiv [int 7, int 0]))
def eModZero : Expr := ex (.prim .intMod [int 7, int 0])
def eDivSemantics : Expr :=
  ex (tup [.prim .intDiv [int (-7), int 2], .prim .intDiv [int 7, int (-2)], .prim .intDiv [int (-7), int (-2)],
    .prim .intMod [int (-7), int 2], .prim .intMod [int 7, int (-2)], .prim .intMod [int (-7), int (-2)],
    .prim .intMod [int (-(2 ^ 63)), int (-1)], .prim .intDiv [int (-(2 ^ 63)), int 1],
    .prim .intNeg [int 5], .prim .intLt [int (-1), int 0], .prim .intLe [int 3, int 3],
    .prim .boolNot [bool false], .prim .boolAnd [bool true, bool false], .prim .boolOr [bool false, bool true],
    .prim .boolEq [bool false, bool false]])
def eFail : Expr := ex (.ite (lt (int 1) (int 2)) (add (int 1) (.fail .int "boom: explicit failure")) (int 0))
def eEffects : Expr :=
  ex (.letE "name" (.perform "ask" N.unit)
    (.letE "n" (.perform "num" N.unit)
      (.letE "_" (.perform "say" (.prim .strAppend [str "hi ", .prim .strAppend [v "name", .prim .strOfInt [v "n"]]]))
        (tup [add (v "n") (int 1), .perform "pair" (int 3)]))))

/-- A host answering `ask` with "world", `num` with 41, `say` with unit and `pair n`
with a list value `[n, n]`. -/
def testHost : Host := fun op arg =>
  if op = "ask" then some (.lit (.str "world"))
  else if op = "num" then some (.lit (.int 41))
  else if op = "say" then some (.lit .unit)
  else if op = "pair" then
    match arg with
    | .lit (.int n) => some (.con "t.List" 1 [.lit (.int n), .con "t.List" 1 [.lit (.int n), .con "t.List" 0 []]])
    | _ => none
  else none

def eRangeLit : Expr := ex (add (int (2 ^ 70)) (int 1))
def eRangeMul : Expr := ex (mul (int (2 ^ 62)) (int 2))
def eRangeU64 : Expr := ex (.prim .u64ToInt [u64 0x8000000000000000])
def eRangeDiv : Expr := ex (.prim .intDiv [int (-(2 ^ 63)), int (-1)])
def eRangeAdd : Expr := ex (add (int (2 ^ 63 - 1)) (int 1))
def eRangeNeg : Expr := ex (.prim .intNeg [int (-(2 ^ 63))])

/-- The IR result is an integer outside the `i64` range and the Wasm side stopped with
the documented range trap. -/
def rangeOk (r : Report) : Bool :=
  r.valid && r.roundTrip &&
  (match r.ir with
   | .value (.lit (.int n)) => decide (n < minI64 ∨ maxI64 < n)
   | _ => false) &&
  (match r.wasm with | .rangeTrap => true | _ => false)

/-! ## Differential checks (evaluated at build time) -/

#guard (diffReport snap (eFact 10)).agree
#guard (diffReport snap eFib).agree
#guard (diffReport snap eEven).agree
#guard (diffReport snap eListSum).agree
#guard (diffReport snap eListMap).agree
#guard (diffReport snap eClosures).agree
#guard (diffReport snap eClosureValue).agree
#guard (diffReport snap eStrings).agree
#guard (diffReport snap eU64Overflow).agree
#guard (diffReport snap eU64Ops).agree
#guard (diffReport snap eU64Underflow).agree
#guard (diffReport snap eU64MulOverflow).agree
#guard (diffReport snap eU64OfNeg).agree
#guard (diffReport snap eDivZero).agree
#guard (diffReport snap eModZero).agree
#guard (diffReport snap eDivSemantics).agree
#guard (diffReport snap eFail).agree
#guard (diffReport snap eEffects testHost).agree
-- the effect program actually performed its four requests on both sides
#guard (diffReport snap eEffects testHost).wasmTrace.length = 4
-- the same module, instantiated with no grants, is refused before running
#guard match (diffReport snap eEffects testHost (some [])).wasm with
  | .refused "noema.perform.ask" => true
  | _ => false
-- granting only some of the imports is refused as well (default deny)
#guard match (diffReport snap eEffects testHost (some ["noema.perform.ask", "noema.perform.num"])).wasm with
  | .refused "noema.perform.say" => true
  | _ => false
-- documented divergence: results outside i64 trap with "int out of backend range"
#guard rangeOk (diffReport snap (eFact 25))
#guard rangeOk (diffReport snap eRangeLit)
#guard rangeOk (diffReport snap eRangeMul)
#guard rangeOk (diffReport snap eRangeU64)
#guard rangeOk (diffReport snap eRangeDiv)
#guard rangeOk (diffReport snap eRangeAdd)
#guard rangeOk (diffReport snap eRangeNeg)
-- the largest factorial inside i64 still agrees
#guard (diffReport snap (eFact 20)).agree

/-! ### Fixed-width integers, floats and byte buffers

Smoke checks at build time; the generated, exhaustive agreement run over the bit-exact
float vectors and the integer edge cases is `NoemaTests/WasmNumDiff.lean`. -/

def nTup (args : List Expr) : Expr := .con "t.Tup" [] 0 args
def nl (l : Lit) : Expr := .lit l

def eNumMix : Expr :=
  nTup [.prim (.iBin .add .u8) [nl (.u8 200), nl (.u8 100)],
        .prim (.iBin .mulChecked .i32) [nl (.i32 0x10000), nl (.i32 3)],
        .prim (.iBin .rem .i64) [nl (.i64 0xFFFFFFFFFFFFFFF9), nl (.i64 2)],
        .prim (.iBin .shr .i32) [nl (.i32 0xFFFFFFF9), nl (.i32 1)],
        .prim (.iConv .i32 .u64) [nl (.i32 0xFFFFFFFF)],
        .prim (.fBin .div .f64) [nl (.f64 0x3FF0000000000000), nl (.f64 0x4008000000000000)],
        .prim (.fBin .sub .f64) [nl (.f64 0x7FF0000000000000), nl (.f64 0x7FF0000000000000)],
        .prim (.fBin .add .f32) [nl (.f32 0x7FA00001), nl (.f32 0xFFC00123)],
        .prim .fExt [nl (.f32 0x7FA00001)],
        .prim .fTrunc [nl (.f64 0x7FF4000000000001)],
        .prim (.fBin .min .f64) [nl (.f64 0x8000000000000000), nl (.f64 0)],
        .prim (.fToIntSat .f64 .u8) [nl (.f64 0x4070000000000000)],
        .prim (.bytesSet (.int .u32)) [nl (.bytes (ByteArray.ofBytes [0, 0, 0, 0, 0])), nl (.int 1), nl (.u32 0x12345678)],
        .prim (.bytesGet (.float .f32)) [nl (.bytes (ByteArray.ofBytes [0, 0, 0x80, 0x3F])), nl (.int 0)]]

#guard (diffReport snap eNumMix).agree
-- the NaN results are the kernel's x86 policy, not the interpreter's choice
#guard match (diffReport snap (.prim (.fBin .sub .f64) [nl (.f64 0x7FF0000000000000), nl (.f64 0x7FF0000000000000)])).wasm with
  | .value (.lit (.f64 0xFFF8000000000000)) => true
  | _ => false
#guard match (diffReport snap (.prim .fTrunc [nl (.f64 0xFFF8000000000123)])).wasm with
  | .value (.lit (.f32 0xFFC00000)) => true
  | _ => false
-- structured failures with the kernel's messages
#guard (diffReport snap (.prim (.iBin .div .i32) [nl (.i32 0x80000000), nl (.i32 0xFFFFFFFF)])).agree
#guard (diffReport snap (.prim (.iBin .shl .u8) [nl (.u8 1), nl (.u8 8)])).agree
#guard (diffReport snap (.prim (.iBin .addChecked .u32) [nl (.u32 0xFFFFFFFF), nl (.u32 1)])).agree
#guard (diffReport snap (.prim (.fToInt .f64) [nl (.f64 0x7FF8000000000000)])).agree
#guard (diffReport snap (.prim (.bytesGet (.int .u32)) [nl (.bytes (ByteArray.ofBytes [1, 2, 3])), nl (.int 0)])).agree
#guard match (diffReport snap (.prim (.iBin .div .i32) [nl (.i32 0x80000000), nl (.i32 0xFFFFFFFF)])).wasm with
  | .failed "signed division overflow" => true
  | _ => false
-- refused structurally (WG-6416): the types and primitives of the wider family have no box layout
#guard match genWasmChecked ⟨[], [], .lit (.i128 1 0)⟩ with | .error _ => true | .ok _ => false
#guard match genWasmChecked ⟨[], [], .lit (.char 'a')⟩ with | .error _ => true | .ok _ => false
#guard match genWasmChecked ⟨[], [], .prim (.iBin .add .i8) [.lit (.u8 0), .lit (.u8 0)]⟩ with
  | .error _ => true
  | .ok _ => false
#guard match genWasmChecked ⟨[], [], .prim .charToU32 [.lit (.u8 0)]⟩ with | .error _ => true | .ok _ => false
-- refused structurally: fused multiply-add (no Wasm 1.0 instruction)
#guard match genWasmChecked ⟨[], [], .prim (.fFma .f64) [.lit (.f64 0), .lit (.f64 0), .lit (.f64 0)]⟩ with
  | .error _ => true
  | .ok _ => false

end Noema.Wasm.Diff
