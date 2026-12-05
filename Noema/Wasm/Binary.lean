import Noema.Wasm.Syntax
import Noema.Graph.Canon
/-!
# WebAssembly binary format: encoder and decoder for the backend subset

`encode : Module → List UInt8` writes the standard binary format (magic `\0asm`,
version 1, sections in id order: type 1, import 2, function 3, table 4, memory 5,
global 6, export 7, element 9, code 10, data 11; empty sections are omitted).
Unsigned integers use LEB128 (`Noema.Canon.encNat`), constants of `i32.const` /
`i64.const` use signed LEB128 of their two's-complement value.

`decode : List UInt8 → Option Module` parses the same subset (sections may be
absent; unknown sections, custom sections and instructions outside the subset are
rejected with `none`).

**Round trip.**  `decode (encode m) = some m` is *not proved*: it is checked by
`#guard` on a hand-written module here and on every generated module in
`Noema.Wasm.Diff` (`Report.roundTrip`).  It can only hold for modules whose
element and data offsets are below 2^32 (they are encoded as `i32.const`).
-/
namespace Noema.Wasm

abbrev Bytes := List UInt8

/-! ## Integers -/

def uleb (n : Nat) : Bytes := Noema.Canon.encNat n

/-- Signed LEB128 with a byte budget (`fuel` ≥ 10 suffices for 64-bit values). -/
def slebF : Nat → Int → Bytes
  | 0, x => [(x % 128).toNat.toUInt8]
  | fuel + 1, x =>
    let b := (x % 128).toNat
    let x' := x / 128
    if (x' = 0 ∧ b < 64) ∨ (x' = -1 ∧ 64 ≤ b) then [b.toUInt8]
    else (b + 128).toUInt8 :: slebF fuel x'

def sleb (x : Int) : Bytes := slebF 10 x

def toS32 (v : UInt32) : Int := if v.toNat < 2 ^ 31 then v.toNat else (v.toNat : Int) - 2 ^ 32
def toS64 (v : UInt64) : Int := if v.toNat < 2 ^ 63 then v.toNat else (v.toNat : Int) - 2 ^ 64
def ofInt32 (x : Int) : UInt32 := UInt32.ofNat (x % 2 ^ 32).toNat
def ofInt64 (x : Int) : UInt64 := UInt64.ofNat (x % 2 ^ 64).toNat

/-! ## Encoder -/

def encVec {α : Type} (f : α → Bytes) (xs : List α) : Bytes := uleb xs.length ++ xs.flatMap f

def encName (s : String) : Bytes := uleb s.toUTF8.size ++ s.toUTF8.data.toList

def encValType : ValType → Bytes
  | .i32 => [0x7F]
  | .i64 => [0x7E]
  | .f32 => [0x7D]
  | .f64 => [0x7C]

def encFuncType (t : FuncType) : Bytes := [0x60] ++ encVec encValType t.params ++ encVec encValType t.results

def encLimits (l : Limits) : Bytes :=
  match l.max with
  | none => [0x00] ++ uleb l.min
  | some mx => [0x01] ++ uleb l.min ++ uleb mx

def encBlockType : BlockType → Bytes
  | .empty => [0x40]
  | .val t => encValType t

def IBinOp.code32 : IBinOp → UInt8
  | .add => 0x6A | .sub => 0x6B | .mul => 0x6C | .divS => 0x6D | .divU => 0x6E
  | .remS => 0x6F | .remU => 0x70 | .and => 0x71 | .or => 0x72 | .xor => 0x73
  | .shl => 0x74 | .shrS => 0x75 | .shrU => 0x76

def IBinOp.code64 : IBinOp → UInt8
  | .add => 0x7C | .sub => 0x7D | .mul => 0x7E | .divS => 0x7F | .divU => 0x80
  | .remS => 0x81 | .remU => 0x82 | .and => 0x83 | .or => 0x84 | .xor => 0x85
  | .shl => 0x86 | .shrS => 0x87 | .shrU => 0x88

def IRelOp.code32 : IRelOp → UInt8
  | .eq => 0x46 | .ne => 0x47 | .ltS => 0x48 | .ltU => 0x49 | .gtS => 0x4A
  | .gtU => 0x4B | .leS => 0x4C | .leU => 0x4D | .geS => 0x4E | .geU => 0x4F

def IRelOp.code64 : IRelOp → UInt8
  | .eq => 0x51 | .ne => 0x52 | .ltS => 0x53 | .ltU => 0x54 | .gtS => 0x55
  | .gtU => 0x56 | .leS => 0x57 | .leU => 0x58 | .geS => 0x59 | .geU => 0x5A

def FRelOp.code32 : FRelOp → UInt8
  | .eq => 0x5B | .ne => 0x5C | .lt => 0x5D | .gt => 0x5E | .le => 0x5F | .ge => 0x60

def FRelOp.code64 : FRelOp → UInt8
  | .eq => 0x61 | .ne => 0x62 | .lt => 0x63 | .gt => 0x64 | .le => 0x65 | .ge => 0x66

def FUnOp.code32 : FUnOp → UInt8
  | .abs => 0x8B | .neg => 0x8C | .sqrt => 0x91

def FUnOp.code64 : FUnOp → UInt8
  | .abs => 0x99 | .neg => 0x9A | .sqrt => 0x9F

def FBinOp.code32 : FBinOp → UInt8
  | .add => 0x92 | .sub => 0x93 | .mul => 0x94 | .div => 0x95

def FBinOp.code64 : FBinOp → UInt8
  | .add => 0xA0 | .sub => 0xA1 | .mul => 0xA2 | .div => 0xA3

def FRelOp.all : List FRelOp := [.eq, .ne, .lt, .gt, .le, .ge]
def FUnOp.all : List FUnOp := [.abs, .neg, .sqrt]
def FBinOp.all : List FBinOp := [.add, .sub, .mul, .div]

/-- Little-endian bytes of the low `k` bytes of `n`. -/
def leBytes : Nat → Nat → Bytes
  | 0, _ => []
  | k + 1, n => (n % 256).toUInt8 :: leBytes k (n / 256)

def IBinOp.all : List IBinOp :=
  [.add, .sub, .mul, .divS, .divU, .remS, .remU, .and, .or, .xor, .shl, .shrS, .shrU]
def IRelOp.all : List IRelOp := [.eq, .ne, .ltS, .ltU, .gtS, .gtU, .leS, .leU, .geS, .geU]

def memarg (align off : Nat) : Bytes := uleb align ++ uleb off

def encInstr : Instr → Bytes
  | .unreachable => [0x00]
  | .nop => [0x01]
  | .block bt => [0x02] ++ encBlockType bt
  | .loop bt => [0x03] ++ encBlockType bt
  | .if_ bt => [0x04] ++ encBlockType bt
  | .else_ => [0x05]
  | .end_ => [0x0B]
  | .br l => [0x0C] ++ uleb l
  | .brIf l => [0x0D] ++ uleb l
  | .return_ => [0x0F]
  | .call f => [0x10] ++ uleb f
  | .callIndirect t => [0x11] ++ uleb t ++ [0x00]
  | .drop => [0x1A]
  | .select => [0x1B]
  | .localGet i => [0x20] ++ uleb i
  | .localSet i => [0x21] ++ uleb i
  | .localTee i => [0x22] ++ uleb i
  | .globalGet i => [0x23] ++ uleb i
  | .globalSet i => [0x24] ++ uleb i
  | .i32Load o => [0x28] ++ memarg 2 o
  | .i64Load o => [0x29] ++ memarg 3 o
  | .i32Load8u o => [0x2D] ++ memarg 0 o
  | .i32Load16u o => [0x2F] ++ memarg 1 o
  | .i32Store o => [0x36] ++ memarg 2 o
  | .i64Store o => [0x37] ++ memarg 3 o
  | .i32Store8 o => [0x3A] ++ memarg 0 o
  | .i32Store16 o => [0x3B] ++ memarg 1 o
  | .memorySize => [0x3F, 0x00]
  | .memoryGrow => [0x40, 0x00]
  | .i32Const v => [0x41] ++ sleb (toS32 v)
  | .i64Const v => [0x42] ++ sleb (toS64 v)
  | .i32Eqz => [0x45]
  | .i32Rel op => [op.code32]
  | .i32Bin op => [op.code32]
  | .i64Eqz => [0x50]
  | .i64Rel op => [op.code64]
  | .i64Bin op => [op.code64]
  | .i32WrapI64 => [0xA7]
  | .i64ExtendI32s => [0xAC]
  | .i64ExtendI32u => [0xAD]
  | .f32Const v => [0x43] ++ leBytes 4 v.toNat
  | .f64Const v => [0x44] ++ leBytes 8 v.toNat
  | .f32Rel op => [op.code32]
  | .f64Rel op => [op.code64]
  | .f32Un op => [op.code32]
  | .f64Un op => [op.code64]
  | .f32Bin op => [op.code32]
  | .f64Bin op => [op.code64]
  | .f32ConvertI64s => [0xB4]
  | .f64ConvertI64s => [0xB9]
  | .f32DemoteF64 => [0xB6]
  | .f64PromoteF32 => [0xBB]
  | .i32ReinterpretF32 => [0xBC]
  | .i64ReinterpretF64 => [0xBD]
  | .f32ReinterpretI32 => [0xBE]
  | .f64ReinterpretI64 => [0xBF]
  | .i32TruncSatF64 signed => [0xFC] ++ uleb (if signed then 2 else 3)
  | .i64TruncSatF64 signed => [0xFC] ++ uleb (if signed then 6 else 7)

def encConstExpr : Val → Bytes
  | .i32 v => encInstr (.i32Const v) ++ [0x0B]
  | .i64 v => encInstr (.i64Const v) ++ [0x0B]
  | .f32 v => encInstr (.f32Const v) ++ [0x0B]
  | .f64 v => encInstr (.f64Const v) ++ [0x0B]

/-- Run-length grouping of declared locals. -/
def groupLocals : List ValType → List (Nat × ValType)
  | [] => []
  | t :: ts =>
    match groupLocals ts with
    | (n, t') :: rest => if t = t' then (n + 1, t) :: rest else (1, t) :: (n, t') :: rest
    | [] => [(1, t)]

def encFuncBody (f : Func) : Bytes :=
  let body := encVec (fun (p : Nat × ValType) => uleb p.1 ++ encValType p.2) (groupLocals f.locals) ++
    f.body.flatMap encInstr ++ [0x0B]
  uleb body.length ++ body

def encImport (i : Import) : Bytes := encName i.module ++ encName i.name ++ [0x00] ++ uleb i.typeIdx

def encGlobal (g : Global) : Bytes :=
  encValType g.ty ++ [if g.mutable then 0x01 else 0x00] ++ encConstExpr g.init

def ExportKind.code : ExportKind → UInt8
  | .func => 0 | .table => 1 | .mem => 2 | .global => 3

def encExport (e : Export) : Bytes := encName e.name ++ [e.kind.code] ++ uleb e.idx

def encElem (e : Elem) : Bytes :=
  [0x00] ++ encConstExpr (.i32 (UInt32.ofNat e.offset)) ++ encVec uleb e.funcs

def encData (d : Data) : Bytes :=
  [0x00] ++ encConstExpr (.i32 (UInt32.ofNat d.offset)) ++ encVec (fun b => [b]) d.bytes

def mkSection (id : UInt8) (contents : Bytes) : Bytes := [id] ++ uleb contents.length ++ contents

def vecSection {α : Type} (id : UInt8) (f : α → Bytes) (xs : List α) : Bytes :=
  if xs.isEmpty then [] else mkSection id (encVec f xs)

def magic : Bytes := [0x00, 0x61, 0x73, 0x6D]
def version : Bytes := [0x01, 0x00, 0x00, 0x00]

def encode (m : Module) : Bytes :=
  magic ++ version ++
  vecSection 1 encFuncType m.types ++
  vecSection 2 encImport m.imports ++
  vecSection 3 (fun (f : Func) => uleb f.typeIdx) m.funcs ++
  vecSection 4 (fun l => [0x70] ++ encLimits l) m.table.toList ++
  vecSection 5 encLimits m.mem.toList ++
  vecSection 6 encGlobal m.globals ++
  vecSection 7 encExport m.exports ++
  vecSection 9 encElem m.elems ++
  vecSection 10 encFuncBody m.funcs ++
  vecSection 11 encData m.datas

/-- The encoded module as a byte array (what the shell writes to a `.wasm` file). -/
def encodeBytes (m : Module) : ByteArray := ⟨(encode m).toArray⟩

/-! ## Decoder -/

/-- Parser over the remaining input. -/
abbrev P := StateT Bytes Option

def pfail {α : Type} : P α := fun _ => none

def byte : P UInt8 := fun bs =>
  match bs with
  | [] => none
  | b :: rest => some (b, rest)

def expect (b : UInt8) : P Unit := do
  let x ← byte
  if x = b then pure () else pfail

def pUleb : P Nat := fun bs => Noema.Canon.decNat bs

/-- Signed LEB128 (at most `fuel` bytes). -/
def slebDecF : Nat → Nat → P Int
  | 0, _ => pfail
  | fuel + 1, shift => do
    let b ← byte
    let low : Int := (b.toNat % 128 : Nat)
    if b.toNat < 128 then
      if 64 ≤ b.toNat % 128 then pure (low * 2 ^ shift - 2 ^ (shift + 7))
      else pure (low * 2 ^ shift)
    else do
      let rest ← slebDecF fuel (shift + 7)
      pure (low * 2 ^ shift + rest)

def pSleb : P Int := slebDecF 10 0

def pN {α : Type} (p : P α) : Nat → P (List α)
  | 0 => pure []
  | n + 1 => do
    let x ← p
    let xs ← pN p n
    pure (x :: xs)

def pVec {α : Type} (p : P α) : P (List α) := do
  let n ← pUleb
  pN p n

def takeN (n : Nat) : P Bytes := fun bs =>
  if n ≤ bs.length then some (bs.take n, bs.drop n) else none

def pName : P String := do
  let n ← pUleb
  let bs ← takeN n
  match String.fromUTF8? ⟨bs.toArray⟩ with
  | some s => pure s
  | none => pfail

def pValType : P ValType := do
  let b ← byte
  if b = 0x7F then pure .i32 else if b = 0x7E then pure .i64
  else if b = 0x7D then pure .f32 else if b = 0x7C then pure .f64 else pfail

def pFuncType : P FuncType := do
  expect 0x60
  let ps ← pVec pValType
  let rs ← pVec pValType
  pure ⟨ps, rs⟩

def pLimits : P Limits := do
  let b ← byte
  if b = 0x00 then do
    let mn ← pUleb
    pure ⟨mn, none⟩
  else if b = 0x01 then do
    let mn ← pUleb
    let mx ← pUleb
    pure ⟨mn, some mx⟩
  else pfail

def pBlockType : P BlockType := do
  let b ← byte
  if b = 0x40 then pure .empty
  else if b = 0x7F then pure (.val .i32)
  else if b = 0x7E then pure (.val .i64)
  else if b = 0x7D then pure (.val .f32)
  else if b = 0x7C then pure (.val .f64)
  else pfail

def pMemarg : P Nat := do
  let _ ← pUleb
  pUleb

def binOf32 (b : UInt8) : Option IBinOp := IBinOp.all.find? (·.code32 = b)
def binOf64 (b : UInt8) : Option IBinOp := IBinOp.all.find? (·.code64 = b)
def relOf32 (b : UInt8) : Option IRelOp := IRelOp.all.find? (·.code32 = b)
def relOf64 (b : UInt8) : Option IRelOp := IRelOp.all.find? (·.code64 = b)

def relOfF32 (b : UInt8) : Option FRelOp := FRelOp.all.find? (·.code32 = b)
def relOfF64 (b : UInt8) : Option FRelOp := FRelOp.all.find? (·.code64 = b)
def unOfF32 (b : UInt8) : Option FUnOp := FUnOp.all.find? (·.code32 = b)
def unOfF64 (b : UInt8) : Option FUnOp := FUnOp.all.find? (·.code64 = b)
def binOfF32 (b : UInt8) : Option FBinOp := FBinOp.all.find? (·.code32 = b)
def binOfF64 (b : UInt8) : Option FBinOp := FBinOp.all.find? (·.code64 = b)

/-- `n` little-endian bytes as a number. -/
def pLE (n : Nat) : P Nat := do
  let bs ← takeN n
  pure (bs.foldr (fun b acc => b.toNat + 256 * acc) 0)

def pInstr : P Instr := do
  let op ← byte
  match op.toNat with
  | 0x00 => pure .unreachable
  | 0x01 => pure .nop
  | 0x02 => return .block (← pBlockType)
  | 0x03 => return .loop (← pBlockType)
  | 0x04 => return .if_ (← pBlockType)
  | 0x05 => pure .else_
  | 0x0B => pure .end_
  | 0x0C => return .br (← pUleb)
  | 0x0D => return .brIf (← pUleb)
  | 0x0F => pure .return_
  | 0x10 => return .call (← pUleb)
  | 0x11 => do
    let t ← pUleb
    expect 0x00
    pure (.callIndirect t)
  | 0x1A => pure .drop
  | 0x1B => pure .select
  | 0x20 => return .localGet (← pUleb)
  | 0x21 => return .localSet (← pUleb)
  | 0x22 => return .localTee (← pUleb)
  | 0x23 => return .globalGet (← pUleb)
  | 0x24 => return .globalSet (← pUleb)
  | 0x28 => return .i32Load (← pMemarg)
  | 0x29 => return .i64Load (← pMemarg)
  | 0x2D => return .i32Load8u (← pMemarg)
  | 0x2F => return .i32Load16u (← pMemarg)
  | 0x36 => return .i32Store (← pMemarg)
  | 0x37 => return .i64Store (← pMemarg)
  | 0x3A => return .i32Store8 (← pMemarg)
  | 0x3B => return .i32Store16 (← pMemarg)
  | 0x3F => do expect 0x00; pure .memorySize
  | 0x40 => do expect 0x00; pure .memoryGrow
  | 0x41 => return .i32Const (ofInt32 (← pSleb))
  | 0x42 => return .i64Const (ofInt64 (← pSleb))
  | 0x45 => pure .i32Eqz
  | 0x50 => pure .i64Eqz
  | 0xA7 => pure .i32WrapI64
  | 0xAC => pure .i64ExtendI32s
  | 0xAD => pure .i64ExtendI32u
  | 0x43 => return .f32Const (UInt32.ofNat (← pLE 4))
  | 0x44 => return .f64Const (UInt64.ofNat (← pLE 8))
  | 0xB4 => pure .f32ConvertI64s
  | 0xB9 => pure .f64ConvertI64s
  | 0xB6 => pure .f32DemoteF64
  | 0xBB => pure .f64PromoteF32
  | 0xBC => pure .i32ReinterpretF32
  | 0xBD => pure .i64ReinterpretF64
  | 0xBE => pure .f32ReinterpretI32
  | 0xBF => pure .f64ReinterpretI64
  | 0xFC => do
    match ← pUleb with
    | 2 => pure (.i32TruncSatF64 true)
    | 3 => pure (.i32TruncSatF64 false)
    | 6 => pure (.i64TruncSatF64 true)
    | 7 => pure (.i64TruncSatF64 false)
    | _ => pfail
  | _ =>
    match relOf32 op, binOf32 op, relOf64 op, binOf64 op with
    | some r, _, _, _ => pure (.i32Rel r)
    | _, some o, _, _ => pure (.i32Bin o)
    | _, _, some r, _ => pure (.i64Rel r)
    | _, _, _, some o => pure (.i64Bin o)
    | _, _, _, _ =>
      match relOfF32 op, relOfF64 op, unOfF32 op, unOfF64 op, binOfF32 op, binOfF64 op with
      | some r, _, _, _, _, _ => pure (.f32Rel r)
      | _, some r, _, _, _, _ => pure (.f64Rel r)
      | _, _, some o, _, _, _ => pure (.f32Un o)
      | _, _, _, some o, _, _ => pure (.f64Un o)
      | _, _, _, _, some o, _ => pure (.f32Bin o)
      | _, _, _, _, _, some o => pure (.f64Bin o)
      | _, _, _, _, _, _ => pfail

/-- Decode instructions until the input is exhausted (at most `fuel` of them). -/
def pInstrsF : Nat → P (List Instr)
  | 0 => fun bs => if bs.isEmpty then some ([], []) else none
  | fuel + 1 => fun bs =>
    if bs.isEmpty then some ([], [])
    else match pInstr bs with
      | some (i, rest) =>
        match pInstrsF fuel rest with
        | some (is, rest') => some (i :: is, rest')
        | none => none
      | none => none

def pConstExpr : P Val := do
  let i ← pInstr
  expect 0x0B
  match i with
  | .i32Const v => pure (.i32 v)
  | .i64Const v => pure (.i64 v)
  | .f32Const v => pure (.f32 v)
  | .f64Const v => pure (.f64 v)
  | _ => pfail

def pOffset : P Nat := do
  match ← pConstExpr with
  | .i32 v => pure v.toNat
  | _ => pfail

def pImport : P Import := do
  let md ← pName
  let nm ← pName
  expect 0x00
  let t ← pUleb
  pure ⟨md, nm, t⟩

def pGlobal : P Global := do
  let t ← pValType
  let mb ← byte
  let mu ← if mb = 0x00 then pure false else if mb = 0x01 then pure true else pfail
  let v ← pConstExpr
  pure ⟨t, mu, v⟩

def pExportKind : P ExportKind := do
  let b ← byte
  match b.toNat with
  | 0 => pure .func | 1 => pure .table | 2 => pure .mem | 3 => pure .global
  | _ => pfail

def pExport : P Export := do
  let n ← pName
  let k ← pExportKind
  let i ← pUleb
  pure ⟨n, k, i⟩

def pElem : P Elem := do
  expect 0x00
  let o ← pOffset
  let fs ← pVec pUleb
  pure ⟨o, fs⟩

def pData : P Data := do
  expect 0x00
  let o ← pOffset
  let bs ← pVec byte
  pure ⟨o, bs⟩

def pTable : P Limits := do
  expect 0x70
  pLimits

/-- A code entry: declared locals (expanded) and body without its final `end`. -/
def pCode : P (List ValType × List Instr) := do
  let n ← pUleb
  let bs ← takeN n
  let r : Option ((List ValType × List Instr) × Bytes) := (do
    let groups ← pVec (do let c ← pUleb; let t ← pValType; pure (c, t))
    let locals := groups.flatMap fun (p : Nat × ValType) => List.replicate p.1 p.2
    let is ← pInstrsF bs.length
    match is.getLast? with
    | some .end_ => pure (locals, is.dropLast)
    | _ => pfail).run bs
  match r with
  | some (x, []) => pure x
  | _ => pfail

/-- Read one section if its id is `id`; otherwise leave the input untouched. -/
def pSection {α : Type} (id : UInt8) (p : P (List α)) : P (List α) := fun bs =>
  match bs with
  | b :: rest =>
    if b = id then
      match pUleb rest with
      | some (n, rest') =>
        if n ≤ rest'.length then
          match p (rest'.take n) with
          | some (xs, []) => some (xs, rest'.drop n)
          | _ => none
        else none
      | none => none
    else some ([], bs)
  | [] => some ([], [])

def zipFuncs : List Nat → List (List ValType × List Instr) → Option (List Func)
  | [], [] => some []
  | t :: ts, (ls, b) :: cs => (zipFuncs ts cs).map fun fs => ⟨t, ls, b⟩ :: fs
  | _, _ => none

def pModule : P Module := do
  expect 0x00; expect 0x61; expect 0x73; expect 0x6D
  expect 0x01; expect 0x00; expect 0x00; expect 0x00
  let types ← pSection 1 (pVec pFuncType)
  let imports ← pSection 2 (pVec pImport)
  let ftys ← pSection 3 (pVec pUleb)
  let tables ← pSection 4 (pVec pTable)
  let mems ← pSection 5 (pVec pLimits)
  let globals ← pSection 6 (pVec pGlobal)
  let exports ← pSection 7 (pVec pExport)
  let elems ← pSection 9 (pVec pElem)
  let codes ← pSection 10 (pVec pCode)
  let datas ← pSection 11 (pVec pData)
  let funcs ← match zipFuncs ftys codes with
    | some fs => pure fs
    | none => pfail
  let table ← match tables with
    | [] => pure none
    | [t] => pure (some t)
    | _ => pfail
  let mem ← match mems with
    | [] => pure none
    | [l] => pure (some l)
    | _ => pfail
  pure { types, imports, funcs, table, mem, globals, exports, elems, datas }

/-- Decode a whole binary module (all input must be consumed). -/
def decode (bs : Bytes) : Option Module :=
  match pModule bs with
  | some (m, []) => some m
  | _ => none

/-! ## Checks -/

#guard sleb 0 = [0x00]
#guard sleb (-1) = [0x7F]
#guard sleb 63 = [0x3F]
#guard sleb 64 = [0xC0, 0x00]
#guard sleb (-64) = [0x40]
#guard sleb (-65) = [0xBF, 0x7F]
#guard (pSleb (sleb (toS64 0x8000000000000000))).map Prod.fst = some (-(2 ^ 63))
#guard (pSleb (sleb (2 ^ 63 - 1))).map Prod.fst = some (2 ^ 63 - 1)

private def sampleModule : Module where
  types := [⟨[.i32], [.i32]⟩, ⟨[], []⟩, ⟨[.i64, .i64], [.i64]⟩]
  imports := [⟨"noema", "perform.ask", 0⟩]
  funcs := [
    ⟨0, [.i32, .i32, .i64], [.localGet 0, .i32Const 0xFFFFFFFF, .i32Bin .add, .block (.val .i32),
      .i32Const 7, .br 0, .end_, .drop, .loop .empty, .br 1, .end_, .i64Const 0x8000000000000000,
      .i64Const 5, .i64Bin .divS, .drop, .callIndirect 0]⟩,
    ⟨1, [], [.nop, .memorySize, .memoryGrow, .drop, .i32Const 3, .if_ .empty, .nop, .else_, .unreachable, .end_]⟩,
    ⟨2, [], [.localGet 0, .localGet 1, .i64Rel .leU, .i64ExtendI32u, .i64Store 8, .i32Load8u 3]⟩]
  table := some ⟨3, some 3⟩
  mem := some ⟨1, none⟩
  globals := [⟨.i32, true, .i32 1024⟩, ⟨.i64, false, .i64 0xFFFFFFFFFFFFFFFF⟩]
  exports := [⟨"main", .func, 1⟩, ⟨"memory", .mem, 0⟩]
  elems := [⟨0, [1, 2, 3]⟩]
  datas := [⟨16, [1, 2, 3, 255]⟩, ⟨300, "héllo".toUTF8.data.toList⟩]

#guard decode (encode sampleModule) = some sampleModule
private def floatModule : Module where
  types := [⟨[.f32, .f64], [.f64]⟩]
  funcs := [⟨0, [.f32, .f64, .i32], [.localGet 0, .f32Const 0x7FC00000, .f32Bin .mul, .f32Un .sqrt, .f32Rel .ge,
    .f64Const 0xFFF8000000000123, .f64Bin .div, .f64Un .neg, .f64Rel .ne, .f64ConvertI64s, .f32ConvertI64s,
    .f32DemoteF64, .f64PromoteF32, .i32ReinterpretF32, .i64ReinterpretF64, .f32ReinterpretI32,
    .f64ReinterpretI64, .i32TruncSatF64 true, .i32TruncSatF64 false, .i64TruncSatF64 true,
    .i64TruncSatF64 false, .i32Load16u 2, .i32Store16 6]⟩]
  globals := [⟨.f32, false, .f32 0x3F800000⟩, ⟨.f64, true, .f64 0xBFF0000000000000⟩]
  exports := [⟨"f", .func, 0⟩]

#guard decode (encode floatModule) = some floatModule
#guard (encode (.f32Const 0x3F800000 |> fun i => ({ funcs := [⟨0, [], [i]⟩] } : Module))).length > 8
#guard decode (encode {}) = some {}
#guard (encode {}) = [0x00, 0x61, 0x73, 0x6D, 0x01, 0x00, 0x00, 0x00]

end Noema.Wasm
