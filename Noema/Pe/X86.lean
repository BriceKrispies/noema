import Noema.Pe.Bytes
/-!
# Instruction lengths of x86-64 code (WG-6428)

The PE checker needs the boundaries of instructions, for two reasons: a `syscall` (`0F 05`) or `int 2e`
(`CD 2E`) is only an instruction when it starts one (the same two bytes occur inside displacements and
immediates all the time), and a call or jump is an import reference only when its opcode is read as one.

`decode` gives the length of the instruction at a position and what the checker needs of it: the
displacement of a direct branch, the displacement of a rip-relative memory operand, the opcode and the
`reg` field of its ModRM byte, and whether it is a system-call instruction.  It covers the one-byte map,
the `0F` map, the `0F38`/`0F3A` maps and VEX (2 and 3 byte forms), which is what the compilers used by
Noema emit.  It is a *length* decoder: it does not name instructions.  An opcode it does not know
(EVEX, 3DNow, opcodes invalid in 64-bit mode) is `none`, and the checker refuses code it cannot decode.

`decode_spec`: a decoded instruction is at least one byte and ends inside the region it was asked to read.
-/
namespace Noema.Pe

structure Insn where
  len : Nat
  /-- the opcode: one byte, or `0x0F00 + second byte` for the `0F` map; `0x10000 + ...` for VEX maps -/
  opc : Nat
  /-- the `reg` field of the ModRM byte (0 when there is none) -/
  reg : Nat
  /-- the displacement of a direct branch or call, relative to the end of the instruction -/
  branch : Option Int
  /-- the displacement of a rip-relative memory operand, relative to the end of the instruction -/
  ripDisp : Option Int
  /-- `syscall`, `sysenter` or `int 2e` -/
  sys : Bool
deriving Repr

def signed (v bits : Nat) : Int := if v ≥ 2 ^ (bits - 1) then (v : Int) - 2 ^ bits else (v : Int)

/-- Prefix state: operand size 16, address size 32. -/
structure Pfx where
  pos : Nat
  op16 : Bool := false
  addr32 : Bool := false

def isPrefix (c : Nat) : Bool :=
  c == 0x26 || c == 0x2E || c == 0x36 || c == 0x3E || c == 0x64 || c == 0x65 || c == 0x66 || c == 0x67 ||
  c == 0xF0 || c == 0xF2 || c == 0xF3

def scanPrefixes (b : ByteArray) (lim : Nat) (p : Pfx) : Nat → Option Pfx
  | 0 => none
  | fuel + 1 =>
    if p.pos < lim then
      match rd8 b p.pos with
      | none => none
      | some c =>
        if isPrefix c then
          scanPrefixes b lim { p with pos := p.pos + 1, op16 := p.op16 || c == 0x66, addr32 := p.addr32 || c == 0x67 } fuel
        else some p
    else none

/-- What an opcode needs after it: a ModRM byte, immediate bytes, a direct branch (displacement size). -/
structure Shape where
  modrm : Bool := false
  imm : Nat := 0
  rel : Nat := 0
  /-- the group forms of `F6`/`F7` take an immediate only for `reg` 0 and 1; this is its size -/
  grpImm : Nat := 0
  sys : Bool := false

def sh (modrm : Bool := false) (imm : Nat := 0) (rel : Nat := 0) : Option Shape :=
  some { modrm, imm, rel }

/-- The one-byte opcode map (64-bit mode). -/
def oneByte (op : Nat) (rexW op16 addr32 : Bool) : Option Shape :=
  let immz := if op16 then 2 else 4
  if op < 0x40 then
    match op % 8 with
    | 0 | 1 | 2 | 3 => sh true
    | 4 => sh false 1
    | 5 => sh false immz
    | _ => none
  else if op < 0x50 then none
  else if op < 0x60 then sh
  else if op == 0x63 then sh true
  else if op == 0x68 then sh false immz
  else if op == 0x69 then sh true immz
  else if op == 0x6A then sh false 1
  else if op == 0x6B then sh true 1
  else if 0x6C ≤ op ∧ op ≤ 0x6F then sh
  else if 0x70 ≤ op ∧ op ≤ 0x7F then sh false 0 1
  else if op == 0x80 || op == 0x83 then sh true 1
  else if op == 0x81 then sh true immz
  else if 0x84 ≤ op ∧ op ≤ 0x8F then sh true
  else if 0x90 ≤ op ∧ op ≤ 0x99 then sh
  else if 0x9B ≤ op ∧ op ≤ 0x9F then sh
  else if 0xA0 ≤ op ∧ op ≤ 0xA3 then sh false (if addr32 then 4 else 8)
  else if 0xA4 ≤ op ∧ op ≤ 0xA7 then sh
  else if op == 0xA8 then sh false 1
  else if op == 0xA9 then sh false immz
  else if 0xAA ≤ op ∧ op ≤ 0xAF then sh
  else if 0xB0 ≤ op ∧ op ≤ 0xB7 then sh false 1
  else if 0xB8 ≤ op ∧ op ≤ 0xBF then sh false (if rexW then 8 else immz)
  else if op == 0xC0 || op == 0xC1 then sh true 1
  else if op == 0xC2 then sh false 2
  else if op == 0xC3 then sh
  else if op == 0xC6 then sh true 1
  else if op == 0xC7 then sh true immz
  else if op == 0xC8 then sh false 3
  else if op == 0xC9 then sh
  else if op == 0xCA then sh false 2
  else if op == 0xCB || op == 0xCC then sh
  else if op == 0xCD then sh false 1
  else if op == 0xCF then sh
  else if 0xD0 ≤ op ∧ op ≤ 0xD3 then sh true
  else if op == 0xD7 then sh
  else if 0xD8 ≤ op ∧ op ≤ 0xDF then sh true
  else if 0xE0 ≤ op ∧ op ≤ 0xE3 then sh false 0 1
  else if 0xE4 ≤ op ∧ op ≤ 0xE7 then sh false 1
  else if op == 0xE8 || op == 0xE9 then sh false 0 4
  else if op == 0xEB then sh false 0 1
  else if 0xEC ≤ op ∧ op ≤ 0xEF then sh
  else if op == 0xF1 || op == 0xF4 || op == 0xF5 then sh
  else if op == 0xF6 then some { modrm := true, grpImm := 1 }
  else if op == 0xF7 then some { modrm := true, grpImm := immz }
  else if 0xF8 ≤ op ∧ op ≤ 0xFD then sh
  else if op == 0xFE || op == 0xFF then sh true
  else none

/-- The `0F` opcode map. -/
def twoByte (op : Nat) : Option Shape :=
  if op == 0x05 || op == 0x34 then some { sys := true }
  else if op == 0x04 || op == 0x0A || op == 0x0C || op == 0x0F || op == 0x38 || op == 0x3A then none
  else if op < 0x10 then
    if op ≤ 0x03 || op == 0x0D then sh true else sh
  else if op < 0x30 then
    if 0x24 ≤ op ∧ op ≤ 0x27 then none else sh true
  else if op < 0x40 then (if op == 0x36 then none else if op ≤ 0x37 then sh else none)
  else if op < 0x70 then sh true
  else if op ≤ 0x73 then sh true 1
  else if op ≤ 0x76 then sh true
  else if op == 0x77 then sh
  else if op < 0x80 then sh true
  else if op < 0x90 then sh false 0 4
  else if op < 0xA0 then sh true
  else if op == 0xA0 || op == 0xA1 || op == 0xA2 || op == 0xA8 || op == 0xA9 || op == 0xAA then sh
  else if op == 0xA6 || op == 0xA7 then none
  else if op == 0xA4 || op == 0xAC || op == 0xBA || op == 0xC2 || op == 0xC4 || op == 0xC5 || op == 0xC6 then
    sh true 1
  else if 0xC8 ≤ op ∧ op ≤ 0xCF then sh
  else sh true

/-- Bytes of ModRM, SIB and displacement at `p`, the `reg` field, and the rip-relative displacement. -/
def modrmInfo (b : ByteArray) (p lim : Nat) : Option (Nat × Nat × Option Int) :=
  match rd8 b p with
  | none => none
  | some m =>
    let md := m / 64
    let reg := (m / 8) % 8
    let rm := m % 8
    if md == 3 then some (1, reg, none)
    else
      let sibLen := if rm == 4 then 1 else 0
      let sib := if rm == 4 then (rd8 b (p + 1)).getD 0 else 0
      let dispLen :=
        if md == 0 then (if rm == 5 then 4 else if rm == 4 && sib % 8 == 5 then 4 else 0)
        else if md == 1 then 1 else 4
      let total := 1 + sibLen + dispLen
      if p + total ≤ lim then
        let rip :=
          if md == 0 && rm == 5 then (rd32 b (p + 1)).map fun v => signed v 32 else none
        some (total, reg, rip)
      else none

def vexImm1 (op : Nat) : Bool := op == 0x70 || op == 0x71 || op == 0x72 || op == 0x73 || op == 0xC2 || op == 0xC4 || op == 0xC5 || op == 0xC6

/-- Everything after the opcode: ModRM, immediate, branch displacement. -/
def finish (b : ByteArray) (i lim p : Nat) (opc : Nat) (s : Shape) : Option Insn :=
  let mi : Option (Nat × Nat × Option Int) := if s.modrm then modrmInfo b p lim else some (0, 0, none)
  match mi with
  | none => none
  | some (ml, reg, rip) =>
    let imm := s.imm + (if reg < 2 then s.grpImm else 0)
    let q := p + ml
    let relv : Option Int := if s.rel = 0 then none else (rdLE b q s.rel).map fun v => signed v (8 * s.rel)
    if s.rel ≠ 0 ∧ relv.isNone then none
    else
      let e := q + imm + s.rel
      -- `int n`: n = 0x2e is the system-call gate of the kernel
      let intgate := opc == 0xCD && rd8 b q == some 0x2E
      some { len := e - i, opc, reg, branch := relv, ripDisp := rip, sys := s.sys || intgate }

def decodeRaw (b : ByteArray) (i lim : Nat) : Option Insn :=
  match scanPrefixes b lim { pos := i } 15 with
  | none => none
  | some pf =>
    match rd8 b pf.pos with
    | none => none
    | some c =>
      let hasRex := 0x40 ≤ c ∧ c ≤ 0x4F
      let rexW := hasRex && (c % 16) / 8 == 1
      let p := if hasRex then pf.pos + 1 else pf.pos
      match rd8 b p with
      | none => none
      | some op =>
        if op == 0x0F then
          match rd8 b (p + 1) with
          | none => none
          | some op2 =>
            if op2 == 0x38 then
              match rd8 b (p + 2) with
              | none => none
              | some _ => finish b i lim (p + 3) (0x0F00 + op2) { modrm := true }
            else if op2 == 0x3A then
              match rd8 b (p + 2) with
              | none => none
              | some _ => finish b i lim (p + 3) (0x0F00 + op2) { modrm := true, imm := 1 }
            else
              match twoByte op2 with
              | none => none
              | some s => finish b i lim (p + 2) (0x0F00 + op2) s
        else if op == 0xC5 then
          match rd8 b (p + 2) with
          | none => none
          | some vop =>
            if vop == 0x77 then finish b i lim (p + 3) (0x10000 + vop) {}
            else finish b i lim (p + 3) (0x10000 + vop) { modrm := true, imm := if vexImm1 vop then 1 else 0 }
        else if op == 0xC4 then
          match rd8 b (p + 1), rd8 b (p + 3) with
          | some m1, some vop =>
            let mm := m1 % 32
            if mm == 1 then
              finish b i lim (p + 4) (0x10000 + vop) { modrm := true, imm := if vexImm1 vop then 1 else 0 }
            else if mm == 2 then finish b i lim (p + 4) (0x20000 + vop) { modrm := true }
            else if mm == 3 then finish b i lim (p + 4) (0x30000 + vop) { modrm := true, imm := 1 }
            else none
          | _, _ => none
        else
          match oneByte op rexW pf.op16 pf.addr32 with
          | none => none
          | some s => finish b i lim (p + 1) op s

/-- The instruction at `i`, reading no byte at or past `lim` (itself at most the file's size). -/
def decode (b : ByteArray) (i lim : Nat) : Option Insn :=
  if lim ≤ b.size then
    match decodeRaw b i lim with
    | some x => if 0 < x.len ∧ x.len ≤ 15 ∧ i + x.len ≤ lim then some x else none
    | none => none
  else none

theorem decode_spec (b : ByteArray) (i lim : Nat) (x : Insn) (h : decode b i lim = some x) :
    0 < x.len ∧ i + x.len ≤ lim ∧ lim ≤ b.size := by
  unfold decode at h
  split at h
  · rename_i hl
    split at h
    · rename_i y hy
      split at h
      · rename_i hc
        simp at h
        subst h
        exact ⟨hc.1, hc.2.2, hl⟩
      · simp at h
    · simp at h
  · simp at h

end Noema.Pe
