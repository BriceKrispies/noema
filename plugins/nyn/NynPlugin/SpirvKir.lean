import Std.Data.HashMap
/-!
# `NynPlugin.SpirvKir`: nyn's kernel HIR as Noema data, and its byte format (WG-6399)

The input of nyn's SPIR-V lowering is, per kernel, every reached body's HIR (`crates/nyn-hir`), the
semantic types those bodies name (`nyn-semantics::TypeArena`), the kernel's declared shape and the
build's call resolution.  `nyn build --emit-kernel-hir` (WG-6404) writes exactly that, as the `.nkhr`
file `docs/kernel-hir.md` of nyn describes; these types are that file field for field, so the decoder
below is the whole front half of the emitter and the lowering (`NynPlugin.SpirvLower`) reads nothing
else.

* Integers are LEB128 (signed ones zig-zagged first), flags are one byte, raw text is a length and
  UTF-8 bytes, a text is an index into the file's text table, an optional is `0` or `value + 1`, a run
  is a count and its items.
* `decode` refuses what nyn's own reader refuses: a wrong magic or version, a run that claims more
  items than the file has bytes, trailing bytes, an index outside its table, a child range past the
  child arena, a flag byte other than 0 or 1, a site byte with a bit beyond the three defined.
* `encode (decode bytes) = bytes`: the text table is rebuilt in the order the encoder first meets a
  text, which is what nyn's encoder does, so the check (`noema-spirv khir`) is byte equality.
-/
namespace NynPlugin
namespace Spv

/-- A member of a record, tuple, enumeration or variant type. -/
structure KMember where
  name : Option String
  ty : Nat
  owned : Bool
  flat : Bool
  disc : Int
  deriving Inhabited

/-- One type of the arena closure, field for field the arena's `Type` less its declaration site. -/
structure KType where
  kind : Nat
  name : Option String
  prim : Option Nat
  target : Option Nat
  members : Array KMember
  args : Array Nat
  length : Nat
  reqAlign : Nat
  flags : Nat
  abi : Nat
  deriving Inhabited

structure KLocal where
  name : String
  ty : Nat
  flags : Nat
  deriving Inhabited

/-- How one `call` resolved at its own site: callee body, device operation, `march` binding. -/
structure KSite where
  callee : Option Nat
  op : Option String
  march : Option (String × String)
  deriving Inhabited

/-- One HIR expression. -/
structure KExpr where
  kind : Nat
  ty : Nat
  aux : Nat
  flags : Nat
  loc : Option Nat
  name : Option String
  imm : Int
  cstart : Nat
  ccount : Nat
  site : KSite
  deriving Inhabited

/-- One reached body. -/
structure KBody where
  identity : Nat
  flags : Nat
  name : String
  result : Nat
  body : Option Nat
  params : Array Nat
  locals : Array KLocal
  exprs : Array KExpr
  children : Array Nat
  calls : Array (String × Nat)
  ops : Array (String × String)
  unresolved : Array String
  marched : Array String
  deriving Inhabited

/-- One kernel: its declared shape and every body it reaches, the entry first. -/
structure KKernel where
  name : String
  stage : Nat
  extent : Nat × Nat × Nat
  earlyDepth : Bool
  contract : Bool
  bindings : Array (Option (Nat × Nat))
  functions : Array KBody
  deriving Inhabited

/-- The whole dump. -/
structure KFile where
  producer : String
  vocab : Array (String × Array String)
  types : Array KType
  kernels : Array KKernel

/-! ## Reading -/

structure Rd where
  bytes : ByteArray
  pos : Nat
  texts : Array String

abbrev P := StateT Rd (Except String)

def fail {α : Type} (msg : String) : P α := throw msg

def getByte : P Nat := do
  let s ← get
  if h : s.pos < s.bytes.size then
    set { s with pos := s.pos + 1 }
    return (s.bytes.get s.pos h).toNat
  else fail "the file ends inside a record"

def take (n : Nat) : P ByteArray := do
  let s ← get
  if s.pos + n ≤ s.bytes.size then
    set { s with pos := s.pos + n }
    return s.bytes.extract s.pos (s.pos + n)
  else fail "the file ends inside a record"

/-- An unsigned LEB128 integer of at most 19 bytes. -/
def getU : P Nat := do
  let mut value := 0
  let mut shift := 0
  for _ in [0:19] do
    let b ← getByte
    value := value + (b % 128) * 2 ^ shift
    shift := shift + 7
    if b < 128 then return value
  fail "an integer is longer than 19 bytes"

def getI : P Int := do
  let v ← getU
  return if v % 2 == 0 then Int.ofNat (v / 2) else -(Int.ofNat (v / 2)) - 1

def getFlag : P Bool := do
  let b ← getByte
  if b == 0 then return false
  else if b == 1 then return true
  else fail "a flag byte is not 0 or 1"

def getRaw : P String := do
  let n ← getU
  let bs ← take n
  match String.fromUTF8? bs with
  | some s => return s
  | none => fail "a text is not UTF-8"

def getText : P String := do
  let i ← getU
  let s ← get
  match s.texts[i]? with
  | some t => return t
  | none => fail s!"text index {i} is outside the {s.texts.size} texts"

def getOptText : P (Option String) := do
  let t ← getU
  if t == 0 then return none
  else if t == 1 then return some (← getText)
  else fail "an optional text is tagged beyond 1"

def getOpt : P (Option Nat) := do
  let v ← getU
  return if v == 0 then none else some (v - 1)

/-- A run: a count, then that many items. -/
def getRun {α : Type} (item : P α) : P (Array α) := do
  let n ← getU
  let s ← get
  if n > s.bytes.size then fail "a run claims more items than the file has bytes"
  let mut out : Array α := #[]
  for _ in [0:n] do
    out := out.push (← item)
  return out

def getType : P KType := do
  let kind ← getByte
  let name ← getOptText
  let prim ← getOpt
  let target ← getOpt
  let members ← getRun (do
    let name ← getOptText
    let ty ← getU
    let fl ← getByte
    let disc ← getI
    return { name := name, ty := ty, owned := fl % 2 == 1, flat := (fl / 2) % 2 == 1, disc := disc : KMember })
  let args ← getRun getU
  let length ← getU
  let reqAlign ← getU
  let flags ← getU
  let abi ← getByte
  return { kind, name, prim, target, members, args, length, reqAlign, flags, abi }

def getExpr : P KExpr := do
  let kind ← getByte
  let ty ← getU
  let aux ← getByte
  let flags ← getByte
  let loc ← getOpt
  let name ← getOptText
  let imm ← getI
  let cstart ← getU
  let ccount ← getU
  let bits ← getByte
  if bits ≥ 8 then fail "a site byte has bits beyond the three defined"
  let callee ← if bits % 2 == 1 then (do let c ← getU; pure (some c)) else pure none
  let op ← if (bits / 2) % 2 == 1 then (do let t ← getText; pure (some t)) else pure none
  let march ← if (bits / 4) % 2 == 1 then (do
      let a ← getText
      let b ← getText
      pure (some (a, b))) else pure none
  return { kind, ty, aux, flags, loc, name, imm, cstart, ccount, site := { callee, op, march } }

def getBody : P KBody := do
  let identity ← getU
  let flags ← getByte
  let name ← getText
  let result ← getU
  let body ← getOpt
  let params ← getRun getU
  let locals ← getRun (do
    let name ← getText
    let ty ← getU
    let fl ← getByte
    return { name := name, ty := ty, flags := fl : KLocal })
  let exprs ← getRun getExpr
  let children ← getRun getU
  let calls ← getRun (do
    let n ← getText
    let c ← getU
    return (n, c))
  let ops ← getRun (do
    let n ← getText
    let c ← getText
    return (n, c))
  let unresolved ← getRun getText
  let marched ← getRun getText
  return { identity, flags, name, result, body, params, locals, exprs, children, calls, ops, unresolved, marched }

def getKernel : P KKernel := do
  let name ← getText
  let stage ← getByte
  let x ← getU
  let y ← getU
  let z ← getU
  let earlyDepth ← getFlag
  let contract ← getFlag
  let bindings ← getRun (do
    let t ← getU
    if t == 0 then return none
    else if t == 1 then
      let s ← getU
      let b ← getU
      return some (s, b)
    else fail "a binding is tagged beyond 1")
  let functions ← getRun getBody
  return { name, stage, extent := (x, y, z), earlyDepth, contract, bindings, functions }

/-- Every index the file holds names something the file holds. -/
def checkFile (f : KFile) : Except String Unit := do
  let types := f.types.size
  let ty (what : String) (v : Nat) : Except String Unit :=
    if v < types then pure () else throw s!"{what}: type index {v} is outside the {types} types"
  for t in f.types do
    if let some v := t.target then ty "type target" v
    for m in t.members do ty "member" m.ty
    for a in t.args do ty "argument" a
  for k in f.kernels do
    let bodies := k.functions.size
    for b in k.functions do
      let exprs := b.exprs.size
      let locals := b.locals.size
      let within (what : String) (v bound : Nat) : Except String Unit :=
        if v < bound then pure () else throw s!"{b.name}: {what} {v} is out of range {bound}"
      ty "result" b.result
      if let some r := b.body then within "body" r exprs
      for p in b.params do within "parameter" p locals
      for l in b.locals do ty "local" l.ty
      for c in b.children do within "child" c exprs
      for (_, c) in b.calls do within "callee" c bodies
      for e in b.exprs do
        ty "expression" e.ty
        if let some l := e.loc then within "local" l locals
        if let some c := e.site.callee then within "site callee" c bodies
        if e.cstart + e.ccount > b.children.size then throw s!"{b.name}: a child range ends past the child arena"

def magic : List Nat := [78, 75, 72, 82]

/-- Decode a dump, or say why the bytes are not one. -/
def decode (bytes : ByteArray) : Except String KFile := do
  let act : P KFile := do
    let m ← take 4
    if m.toList.map (·.toNat) != magic then fail "not a kernel HIR dump: the magic is not NKHR"
    let v ← getByte
    if v != 1 then fail s!"kernel HIR version {v} is refused: this reader reads version 1 only"
    let producer ← getRaw
    let vocab ← getRun (do
      let n ← getRaw
      let rows ← getRun getRaw
      return (n, rows))
    let texts ← getRun getRaw
    modify fun s => { s with texts := texts }
    let types ← getRun getType
    let kernels ← getRun getKernel
    let s ← get
    if s.pos != s.bytes.size then fail "trailing bytes after the last kernel"
    return { producer, vocab, types, kernels }
  let (file, _) ← act.run { bytes := bytes, pos := 0, texts := #[] }
  checkFile file
  return file

/-! ## Writing -/

structure Wr where
  bytes : ByteArray
  texts : Array String
  seen : Std.HashMap String Nat

abbrev W := StateM Wr

def putByte (b : Nat) : W Unit := modify fun s => { s with bytes := s.bytes.push b.toUInt8 }

def putU (v : Nat) : W Unit := do
  let mut v := v
  for _ in [0:20] do
    let low := v % 128
    v := v / 128
    if v == 0 then
      putByte low
      return
    else putByte (low + 128)

def putI (v : Int) : W Unit :=
  putU (if v ≥ 0 then 2 * v.toNat else 2 * (-(v + 1)).toNat + 1)

def putFlag (b : Bool) : W Unit := putByte (if b then 1 else 0)

def putRaw (t : String) : W Unit := do
  let b := t.toUTF8
  putU b.size
  modify fun s => { s with bytes := s.bytes ++ b }

def putText (t : String) : W Unit := do
  let s ← get
  match s.seen[t]? with
  | some i => putU i
  | none =>
    let i := s.texts.size
    set { s with texts := s.texts.push t, seen := s.seen.insert t i }
    putU i

def putOptText : Option String → W Unit
  | none => putU 0
  | some t => do putU 1; putText t

def putOpt : Option Nat → W Unit
  | none => putU 0
  | some v => putU (v + 1)

def putRun {α : Type} (items : Array α) (item : α → W Unit) : W Unit := do
  putU items.size
  for i in items do item i

def putType (t : KType) : W Unit := do
  putByte t.kind
  putOptText t.name
  putOpt t.prim
  putOpt t.target
  putRun t.members fun m => do
    putOptText m.name
    putU m.ty
    putByte ((if m.owned then 1 else 0) + (if m.flat then 2 else 0))
    putI m.disc
  putRun t.args putU
  putU t.length
  putU t.reqAlign
  putU t.flags
  putByte t.abi

def putExpr (e : KExpr) : W Unit := do
  putByte e.kind
  putU e.ty
  putByte e.aux
  putByte e.flags
  putOpt e.loc
  putOptText e.name
  putI e.imm
  putU e.cstart
  putU e.ccount
  putByte ((if e.site.callee.isSome then 1 else 0) + (if e.site.op.isSome then 2 else 0)
    + (if e.site.march.isSome then 4 else 0))
  if let some c := e.site.callee then putU c
  if let some o := e.site.op then putText o
  if let some (a, b) := e.site.march then
    putText a
    putText b

def putBody (b : KBody) : W Unit := do
  putU b.identity
  putByte b.flags
  putText b.name
  putU b.result
  putOpt b.body
  putRun b.params putU
  putRun b.locals fun l => do
    putText l.name
    putU l.ty
    putByte l.flags
  putRun b.exprs putExpr
  putRun b.children putU
  putRun b.calls fun (n, c) => do
    putText n
    putU c
  putRun b.ops fun (n, s) => do
    putText n
    putText s
  putRun b.unresolved putText
  putRun b.marched putText

def putKernel (k : KKernel) : W Unit := do
  putText k.name
  putByte k.stage
  putU k.extent.1
  putU k.extent.2.1
  putU k.extent.2.2
  putFlag k.earlyDepth
  putFlag k.contract
  putRun k.bindings fun b => do
    match b with
    | none => putU 0
    | some (s, i) => do putU 1; putU s; putU i
  putRun k.functions putBody

/-- The file's bytes. -/
def encode (f : KFile) : ByteArray :=
  let body : Wr := (do
      putRun f.types putType
      putRun f.kernels putKernel : W Unit).run
    { bytes := ByteArray.empty, texts := #[], seen := {} } |>.2
  let head : Wr := (do
      for m in magic do putByte m
      putByte 1
      putRaw f.producer
      putRun f.vocab fun (n, rows) => do
        putRaw n
        putRun rows putRaw
      putRun body.texts putRaw : W Unit).run
    { bytes := ByteArray.empty, texts := #[], seen := {} } |>.2
  head.bytes ++ body.bytes

end Spv
end NynPlugin
