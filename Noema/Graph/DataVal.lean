import Noema.Core.Syntax
/-!
# Data values and their compact canonical encoding (WG-6261)

A `DataVal` is a first-order Noema value: a literal, or constructor `k` of algebraic type `t`
applied to data values.  It is exactly the closure-free part of the reference machine's `Value`
(`Noema.DataVal.toValue`, `Noema.Graph.DataEval`), so large structured inputs (a compiler's IR, a
mesh, a table) can be stored and supplied to programs as data instead of being written as
constructor expressions and evaluated.

Value objects (`SemObject.value`) hold a `DataVal` with its declared type.  Their canonical
encoding is the compact binary format below, built for size (an expression encoding of the same
data repeats the type id, the type arguments and the argument count at every node).

## Format (version 1)

All integers are unsigned LEB128 (`pVar`) unless stated otherwise.

```
value   := version(=1) count sig* node
sig     := typeId(string) ctor arity          -- the constructor table
node    := 0  zigzag(int)                     -- int
         | 1 | 2                              -- false | true
         | 3  string                          -- str
         | 4                                  -- unit
         | 5  u64 | 6 u8 | 7 u16 | 8 u32      -- unsigned fixed width, as numbers
         | 9  i32 | 10 i64                    -- signed fixed width: bit pattern as a number
         | 11 4 bytes LE | 12 8 bytes LE      -- f32 | f64 bit patterns
         | 13 length bytes                    -- bytes
         | 14+j  node^arity(j)                -- constructor j of the table (j < count)
         | 14+count+0 i8 | +1 i16             -- WG-6416: further literals, after the table's tags,
         | 14+count+2 u128 | +3 i128          --   as numbers (a signed width: bit pattern);
         | 14+count+4 char                    --   char: its code point
string  := length utf8-bytes
```

A constructor node costs one byte (for tables of fewer than 114 entries) plus its arguments:
the type id, constructor index and argument count are stated once, in the table.  The table
lists the distinct `(type, ctor, arity)` triples in order of first occurrence (pre-order), so
the encoding is a function of the value: `DataVal.encode` is canonical, and
`DataVal.decode_encode` (decoding inverts encoding) makes it injective.

Encoders are written in accumulator style (`enc x rest`), so encoding is linear in the output
even for long right-nested values (lists): an append-based encoder would copy a list's tail once
per element.  `encodeAcc_eq` relates the two styles.
-/
namespace Noema

/-- First-order data: literals and constructor trees.  No closures, no code. -/
inductive DataVal where
  | lit (l : Lit)
  | con (t : TypeId) (k : Nat) (args : List DataVal)
  deriving Inhabited

namespace DataVal

mutual
/-- Structural rendering (derived `Repr` would be `partial` for nested types). -/
def fmt : DataVal → String
  | .lit l => reprStr l
  | .con t k as => s!"({t}#{k} [" ++ fmtList as ++ "])"
def fmtList : List DataVal → String
  | [] => ""
  | [d] => fmt d
  | d :: ds => fmt d ++ ", " ++ fmtList ds
end

instance : Repr DataVal := ⟨fun d _ => Std.Format.text d.fmt⟩

mutual
def beq : DataVal → DataVal → Bool
  | .lit a, .lit b => a == b
  | .con t k as, .con t' k' as' => t == t' && k == k' && beqList as as'
  | _, _ => false
def beqList : List DataVal → List DataVal → Bool
  | [], [] => true
  | a :: as, b :: bs => beq a b && beqList as bs
  | _, _ => false
end

mutual
theorem eq_of_beq : (a b : DataVal) → beq a b = true → a = b
  | .lit _, b, h => by cases b <;> simp_all [beq]
  | .con t k as, b, h => by
      cases b <;> simp [beq] at h
      case con t' k' as' => rw [h.1.1, h.1.2, eq_of_beqList as as' h.2]
theorem eq_of_beqList : (a b : List DataVal) → beqList a b = true → a = b
  | [], b, h => by cases b <;> simp_all [beqList]
  | x :: xs, b, h => by
      cases b <;> simp [beqList] at h
      case cons y ys => rw [eq_of_beq x y h.1, eq_of_beqList xs ys h.2]
end

mutual
theorem beq_refl : (a : DataVal) → beq a a = true
  | .lit _ => by simp [beq]
  | .con _ _ as => by simp [beq, beqList_refl as]
theorem beqList_refl : (a : List DataVal) → beqList a a = true
  | [] => rfl
  | x :: xs => by simp [beqList, beq_refl x, beqList_refl xs]
end

instance : DecidableEq DataVal := fun a b =>
  if h : beq a b = true then isTrue (eq_of_beq a b h)
  else isFalse (fun e => h (e ▸ beq_refl a))

/-! ## Size, constructor signatures -/

mutual
/-- Number of nodes. -/
def size : DataVal → Nat
  | .lit _ => 1
  | .con _ _ as => sizeList as + 1
def sizeList : List DataVal → Nat
  | [] => 0
  | a :: as => size a + sizeList as
end

/-- A constructor signature: type id, constructor index, number of arguments. -/
abbrev Sig := TypeId × Nat × Nat

mutual
/-- Every constructor signature occurring in a value (pre-order, with repetitions). -/
def sigs : DataVal → List Sig
  | .lit _ => []
  | .con t k as => (t, k, as.length) :: sigsList as
def sigsList : List DataVal → List Sig
  | [] => []
  | a :: as => sigs a ++ sigsList as
end

def addSig (acc : List Sig) (s : Sig) : List Sig := if s ∈ acc then acc else acc ++ [s]

mutual
/-- The constructor table: distinct signatures in order of first occurrence. -/
def collect : DataVal → List Sig → List Sig
  | .lit _, acc => acc
  | .con t k as, acc => collectList as (addSig acc (t, k, as.length))
def collectList : List DataVal → List Sig → List Sig
  | [], acc => acc
  | a :: as, acc => collectList as (collect a acc)
end

theorem mem_addSig_of_mem {acc : List Sig} {s x : Sig} (h : x ∈ acc) : x ∈ addSig acc s := by
  unfold addSig; split
  · exact h
  · exact List.mem_append_left _ h

theorem mem_addSig_self (acc : List Sig) (s : Sig) : s ∈ addSig acc s := by
  unfold addSig; split
  · assumption
  · exact List.mem_append_right _ (List.mem_singleton_self s)

mutual
theorem collect_mono : (d : DataVal) → (acc : List Sig) → ∀ x ∈ acc, x ∈ collect d acc
  | .lit _, acc, x, h => h
  | .con t k as, acc, x, h => by
      simp only [collect]
      exact collectList_mono as _ x (mem_addSig_of_mem h)
theorem collectList_mono : (ds : List DataVal) → (acc : List Sig) → ∀ x ∈ acc, x ∈ collectList ds acc
  | [], acc, x, h => h
  | d :: ds, acc, x, h => by
      simp only [collectList]
      exact collectList_mono ds _ x (collect_mono d acc x h)
end

mutual
theorem collect_complete : (d : DataVal) → (acc : List Sig) → ∀ x ∈ sigs d, x ∈ collect d acc
  | .lit _, acc, x, h => by simp [sigs] at h
  | .con t k as, acc, x, h => by
      simp only [sigs, List.mem_cons] at h
      simp only [collect]
      rcases h with rfl | h
      · exact collectList_mono as _ _ (mem_addSig_self acc _)
      · exact collectList_complete as _ x h
theorem collectList_complete : (ds : List DataVal) → (acc : List Sig) → ∀ x ∈ sigsList ds, x ∈ collectList ds acc
  | [], acc, x, h => by simp [sigsList] at h
  | d :: ds, acc, x, h => by
      simp only [sigsList, List.mem_append] at h
      simp only [collectList]
      rcases h with h | h
      · exact collectList_mono ds _ x (collect_complete d acc x h)
      · exact collectList_complete ds _ x h
end

/-- Position of a signature in the table (the table's length if absent). -/
def sigIdx (s : Sig) : List Sig → Nat
  | [] => 0
  | x :: xs => if x = s then 0 else sigIdx s xs + 1

theorem getElem?_sigIdx {s : Sig} : {tb : List Sig} → s ∈ tb → tb[sigIdx s tb]? = some s
  | [], h => by simp at h
  | x :: xs, h => by
      simp only [sigIdx]
      split
      · next he => simp [he]
      · next he =>
        have : s ∈ xs := by
          rcases List.mem_cons.1 h with h | h
          · exact absurd h.symm he
          · exact h
        simpa using getElem?_sigIdx this

theorem size_le_sizeList {x : DataVal} : {ds : List DataVal} → x ∈ ds → size x ≤ sizeList ds
  | [], h => by simp at h
  | d :: ds, h => by
      simp only [sizeList]
      rcases List.mem_cons.1 h with rfl | h
      · omega
      · have := size_le_sizeList h; omega

theorem sigs_sub_sigsList {x : DataVal} : {ds : List DataVal} → x ∈ ds → ∀ s ∈ sigs x, s ∈ sigsList ds
  | [], h => by simp at h
  | d :: ds, h => by
      intro s hs
      simp only [sigsList, List.mem_append]
      rcases List.mem_cons.1 h with rfl | h
      · exact Or.inl hs
      · exact Or.inr (sigs_sub_sigsList h s hs)

/-! ## Byte-level primitives (accumulator style) -/

abbrev Bytes := List UInt8

/-- Unsigned LEB128, prepended to `r`. -/
def pVar (n : Nat) (r : Bytes) : Bytes :=
  if n < 128 then n.toUInt8 :: r else (n % 128 + 128).toUInt8 :: pVar (n / 128) r
decreasing_by omega

def dVar : Bytes → Option (Nat × Bytes)
  | [] => none
  | b :: rest =>
    if b.toNat < 128 then some (b.toNat, rest)
    else (dVar rest).map fun p => ((b.toNat - 128) + 128 * p.1, p.2)

theorem dVar_pVar (n : Nat) (r : Bytes) : dVar (pVar n r) = some (n, r) := by
  induction n using Nat.strongRecOn with
  | _ n ih =>
    rw [pVar]
    split
    · next h =>
      have : n.toUInt8.toNat = n := by
        simp [Nat.toUInt8]; omega
      simp [dVar, this, h]
    · next h =>
      have h1 : (n % 128 + 128).toUInt8.toNat = n % 128 + 128 := by
        simp [Nat.toUInt8]; omega
      have h2 := ih (n / 128) (by omega)
      simp only [dVar, h1, h2]
      have : ¬ (n % 128 + 128 < 128) := by omega
      simp [this]
      omega

theorem pVar_acc (n : Nat) (r : Bytes) : pVar n r = pVar n [] ++ r := by
  induction n using Nat.strongRecOn with
  | _ n ih =>
    unfold pVar
    by_cases h : n < 128
    · simp [h]
    · simp [h, ih (n / 128) (by omega)]

theorem pVar_len (n : Nat) (r : Bytes) : r.length + 1 ≤ (pVar n r).length := by
  induction n using Nat.strongRecOn with
  | _ n ih =>
    unfold pVar
    split
    · simp
    · have := ih (n / 128) (by omega); simp; omega

/-- Exactly `k` bytes, little endian (the low `8k` bits of `n`). -/
def pFix : Nat → Nat → Bytes → Bytes
  | 0, _, r => r
  | k + 1, n, r => (n % 256).toUInt8 :: pFix k (n / 256) r

def dFix : Nat → Bytes → Option (Nat × Bytes)
  | 0, r => some (0, r)
  | _ + 1, [] => none
  | k + 1, b :: r => (dFix k r).map fun p => (b.toNat + 256 * p.1, p.2)

theorem dFix_pFix : (k n : Nat) → (r : Bytes) → n < 256 ^ k → dFix k (pFix k n r) = some (n, r)
  | 0, n, r, h => by simp at h; simp [pFix, dFix, h]
  | k + 1, n, r, h => by
      have hk : n / 256 < 256 ^ k := by
        rw [Nat.pow_succ] at h
        exact (Nat.div_lt_iff_lt_mul (by decide)).2 h
      have h1 : (n % 256).toUInt8.toNat = n % 256 := by
        simp [Nat.toUInt8]
      simp only [pFix, dFix, dFix_pFix k (n / 256) r hk, Option.map, h1]
      congr 2
      omega

theorem pFix_acc : (k n : Nat) → (r : Bytes) → pFix k n r = pFix k n [] ++ r
  | 0, _, _ => rfl
  | k + 1, n, r => by simp [pFix, pFix_acc k (n / 256) r]

/-- Zigzag: non-negative `n` ↦ `2n`, `-(n+1)` ↦ `2n+1`. -/
def zz : Int → Nat
  | .ofNat n => 2 * n
  | .negSucc n => 2 * n + 1

def unzz (m : Nat) : Int := if m % 2 = 0 then .ofNat (m / 2) else .negSucc (m / 2)

theorem unzz_zz (x : Int) : unzz (zz x) = x := by
  cases x with
  | ofNat n =>
    have h1 : 2 * n % 2 = 0 := by omega
    have h2 : 2 * n / 2 = n := by omega
    simp [zz, unzz, h1, h2]
  | negSucc n =>
    have h1 : (2 * n + 1) % 2 = 1 := by omega
    have h2 : (2 * n + 1) / 2 = n := by omega
    simp [zz, unzz, h1, h2]

def pStr (s : String) (r : Bytes) : Bytes := pVar s.toUTF8.size (s.toUTF8.data.toList ++ r)

/-- Strings and byte buffers check their length on the prefix taken, never on the whole rest of
the input (`r.length` per string would make decoding quadratic in the input size). -/
def dStr (bs : Bytes) : Option (String × Bytes) := do
  let (n, r) ← dVar bs
  let t := r.take n
  if t.length = n then
    match String.fromUTF8? ⟨⟨t⟩⟩ with
    | some s => some (s, r.drop n)
    | none => none
  else none

theorem dStr_pStr (s : String) (rest : Bytes) : dStr (pStr s rest) = some (s, rest) := by
  have hba : (⟨⟨s.toUTF8.data.toList⟩⟩ : ByteArray) = s.toUTF8 := by
    cases s.toUTF8 with | mk a => cases a; rfl
  have hlen : s.toUTF8.size = s.toUTF8.data.toList.length := by
    show s.toUTF8.data.size = _
    exact Array.length_toList.symm
  have key : String.fromUTF8? ⟨⟨s.toUTF8.data.toList⟩⟩ = some s := by
    rw [hba]; simp [String.fromUTF8?]; exact s.isValidUTF8
  simp only [pStr, dStr, dVar_pVar, Bind.bind, Option.bind]
  rw [hlen, List.take_left' rfl, List.drop_left' rfl, key]
  simp

theorem pStr_acc (s : String) (r : Bytes) : pStr s r = pStr s [] ++ r := by
  simp only [pStr]; rw [pVar_acc, pVar_acc (r := s.toUTF8.data.toList ++ [])]; simp

def pBytes (bs : List UInt8) (r : Bytes) : Bytes := pVar bs.length (bs ++ r)

def dBytes (bs : Bytes) : Option (List UInt8 × Bytes) := do
  let (n, r) ← dVar bs
  let t := r.take n
  if t.length = n then some (t, r.drop n) else none

theorem dBytes_pBytes (v : List UInt8) (rest : Bytes) : dBytes (pBytes v rest) = some (v, rest) := by
  simp [pBytes, dBytes, dVar_pVar]

theorem pBytes_acc (v : List UInt8) (r : Bytes) : pBytes v r = pBytes v [] ++ r := by
  simp only [pBytes]; rw [pVar_acc, pVar_acc (r := v ++ [])]; simp

/-! ## Literals -/

/-- Number of literal tags; constructor nodes start here. -/
def litTags : Nat := 14

/-- Tag of a literal that has no tag below `litTags`: after the `n` constructor tags of the table, so
that every value without these literals keeps its encoding (WG-6416). -/
def pLit (n : Nat) : Lit → Bytes → Bytes
  | .int v, r => pVar 0 (pVar (zz v) r)
  | .bool false, r => pVar 1 r
  | .bool true, r => pVar 2 r
  | .str s, r => pVar 3 (pStr s r)
  | .unit, r => pVar 4 r
  | .u64 v, r => pVar 5 (pVar v.toNat r)
  | .u8 v, r => pVar 6 (pVar v.toNat r)
  | .u16 v, r => pVar 7 (pVar v.toNat r)
  | .u32 v, r => pVar 8 (pVar v.toNat r)
  | .i32 v, r => pVar 9 (pVar v.toNat r)
  | .i64 v, r => pVar 10 (pVar v.toNat r)
  | .f32 v, r => pVar 11 (pFix 4 v.toNat r)
  | .f64 v, r => pVar 12 (pFix 8 v.toNat r)
  | .bytes v, r => pVar 13 (pBytes v.bytes r)
  | .i8 v, r => pVar (litTags + n + 0) (pVar v.toNat r)
  | .i16 v, r => pVar (litTags + n + 1) (pVar v.toNat r)
  | .u128 lo hi, r => pVar (litTags + n + 2) (pVar (lo.toNat + 2 ^ 64 * hi.toNat) r)
  | .i128 lo hi, r => pVar (litTags + n + 3) (pVar (lo.toNat + 2 ^ 64 * hi.toNat) r)
  | .char c, r => pVar (litTags + n + 4) (pVar c.val.toNat r)

/-- Decode the payload of a literal whose tag `h` has been read. -/
def dLit (h : Nat) (r : Bytes) : Option (Lit × Bytes) :=
  match h with
  | 0 => (dVar r).map fun p => (.int (unzz p.1), p.2)
  | 1 => some (.bool false, r)
  | 2 => some (.bool true, r)
  | 3 => (dStr r).map fun p => (.str p.1, p.2)
  | 4 => some (.unit, r)
  | 5 => do let (n, r) ← dVar r; if n < UInt64.size then some (.u64 (UInt64.ofNat n), r) else none
  | 6 => do let (n, r) ← dVar r; if n < UInt8.size then some (.u8 (UInt8.ofNat n), r) else none
  | 7 => do let (n, r) ← dVar r; if n < UInt16.size then some (.u16 (UInt16.ofNat n), r) else none
  | 8 => do let (n, r) ← dVar r; if n < UInt32.size then some (.u32 (UInt32.ofNat n), r) else none
  | 9 => do let (n, r) ← dVar r; if n < UInt32.size then some (.i32 (UInt32.ofNat n), r) else none
  | 10 => do let (n, r) ← dVar r; if n < UInt64.size then some (.i64 (UInt64.ofNat n), r) else none
  | 11 => do let (n, r) ← dFix 4 r; if n < UInt32.size then some (.f32 (UInt32.ofNat n), r) else none
  | 12 => do let (n, r) ← dFix 8 r; if n < UInt64.size then some (.f64 (UInt64.ofNat n), r) else none
  | 13 => (dBytes r).map fun p => (.bytes (.ofBytes p.1), p.2)
  | _ => none

/-- Decode the payload of a literal whose tag is `litTags + n + m` (`m` counted past the table). -/
def dLitX (m : Nat) (r : Bytes) : Option (Lit × Bytes) :=
  match m with
  | 0 => do let (n, r) ← dVar r; if n < UInt8.size then some (.i8 (UInt8.ofNat n), r) else none
  | 1 => do let (n, r) ← dVar r; if n < UInt16.size then some (.i16 (UInt16.ofNat n), r) else none
  | 2 => do
    let (n, r) ← dVar r
    if n < 2 ^ 128 then some (.u128 (UInt64.ofNat n) (UInt64.ofNat (n / 2 ^ 64)), r) else none
  | 3 => do
    let (n, r) ← dVar r
    if n < 2 ^ 128 then some (.i128 (UInt64.ofNat n) (UInt64.ofNat (n / 2 ^ 64)), r) else none
  | 4 => do
    let (n, r) ← dVar r
    match charOfNat n with
    | .ok c => some (.char c, r)
    | .error _ => none
  | _ => none

theorem word128_lo (lo hi : UInt64) : UInt64.ofNat (lo.toNat + 18446744073709551616 * hi.toNat) = lo := by
  have h1 := lo.toNat_lt_size
  apply UInt64.toNat_inj.mp
  rw [UInt64.toNat_ofNat']
  simp only [UInt64.size] at h1 ⊢
  omega

theorem word128_hi (lo hi : UInt64) :
    UInt64.ofNat ((lo.toNat + 18446744073709551616 * hi.toNat) / 18446744073709551616) = hi := by
  have h1 := lo.toNat_lt_size
  have h2 := hi.toNat_lt_size
  apply UInt64.toNat_inj.mp
  rw [UInt64.toNat_ofNat']
  simp only [UInt64.size] at h1 h2 ⊢
  omega

/-- Every literal is either a tag below `litTags` followed by a payload that `dLit` decodes, or (for
the literals added by WG-6416) a tag past the `n` constructor tags that `dLitX` decodes. -/
theorem pLit_spec (n : Nat) (l : Lit) (r : Bytes) :
    ∃ h p, pLit n l r = pVar h p ∧
      ((h < litTags ∧ dLit h p = some (l, r)) ∨ (litTags + n ≤ h ∧ dLitX (h - litTags - n) p = some (l, r))) := by
  cases l with
  | int v => exact ⟨0, _, rfl, Or.inl ⟨by decide, by simp [dLit, dVar_pVar, unzz_zz]⟩⟩
  | bool b => cases b
              · exact ⟨1, _, rfl, Or.inl ⟨by decide, rfl⟩⟩
              · exact ⟨2, _, rfl, Or.inl ⟨by decide, rfl⟩⟩
  | str s => exact ⟨3, _, rfl, Or.inl ⟨by decide, by simp [dLit, dStr_pStr]⟩⟩
  | unit => exact ⟨4, _, rfl, Or.inl ⟨by decide, rfl⟩⟩
  | u64 v => exact ⟨5, _, rfl, Or.inl ⟨by decide, by simp [dLit, dVar_pVar, v.toNat_lt_size]⟩⟩
  | u8 v => exact ⟨6, _, rfl, Or.inl ⟨by decide, by simp [dLit, dVar_pVar, v.toNat_lt_size]⟩⟩
  | u16 v => exact ⟨7, _, rfl, Or.inl ⟨by decide, by simp [dLit, dVar_pVar, v.toNat_lt_size]⟩⟩
  | u32 v => exact ⟨8, _, rfl, Or.inl ⟨by decide, by simp [dLit, dVar_pVar, v.toNat_lt_size]⟩⟩
  | i32 v => exact ⟨9, _, rfl, Or.inl ⟨by decide, by simp [dLit, dVar_pVar, v.toNat_lt_size]⟩⟩
  | i64 v => exact ⟨10, _, rfl, Or.inl ⟨by decide, by simp [dLit, dVar_pVar, v.toNat_lt_size]⟩⟩
  | f32 v =>
    have hv : v.toNat < 256 ^ 4 := v.toNat_lt_size
    exact ⟨11, _, rfl, Or.inl ⟨by decide, by simp [dLit, dFix_pFix 4 v.toNat r hv, v.toNat_lt_size]⟩⟩
  | f64 v =>
    have hv : v.toNat < 256 ^ 8 := v.toNat_lt_size
    exact ⟨12, _, rfl, Or.inl ⟨by decide, by simp [dLit, dFix_pFix 8 v.toNat r hv, v.toNat_lt_size]⟩⟩
  | bytes v => exact ⟨13, _, rfl, Or.inl ⟨by decide, by simp [dLit, dBytes_pBytes]⟩⟩
  | i8 v =>
    have e : litTags + n + 0 - litTags - n = 0 := by unfold litTags; omega
    exact ⟨litTags + n + 0, _, rfl, Or.inr ⟨by omega, by simp [dLitX, dVar_pVar, v.toNat_lt_size]⟩⟩
  | i16 v =>
    have e : litTags + n + 1 - litTags - n = 1 := by unfold litTags; omega
    exact ⟨litTags + n + 1, _, rfl, Or.inr ⟨by omega, by simp [e, dLitX, dVar_pVar, v.toNat_lt_size]⟩⟩
  | u128 lo hi =>
    have h1 := lo.toNat_lt_size
    have h2 := hi.toNat_lt_size
    have hlt : lo.toNat + 2 ^ 64 * hi.toNat < 2 ^ 128 := by
      simp only [UInt64.size] at h1 h2; omega
    have e : litTags + n + 2 - litTags - n = 2 := by unfold litTags; omega
    refine ⟨litTags + n + 2, _, rfl, Or.inr ⟨by omega, ?_⟩⟩
    simp [e, dLitX, dVar_pVar, hlt, word128_hi]
  | i128 lo hi =>
    have h1 := lo.toNat_lt_size
    have h2 := hi.toNat_lt_size
    have hlt : lo.toNat + 2 ^ 64 * hi.toNat < 2 ^ 128 := by
      simp only [UInt64.size] at h1 h2; omega
    have e : litTags + n + 3 - litTags - n = 3 := by unfold litTags; omega
    refine ⟨litTags + n + 3, _, rfl, Or.inr ⟨by omega, ?_⟩⟩
    simp [e, dLitX, dVar_pVar, hlt, word128_hi]
  | char c =>
    have e : litTags + n + 4 - litTags - n = 4 := by unfold litTags; omega
    refine ⟨litTags + n + 4, _, rfl, Or.inr ⟨by omega, ?_⟩⟩
    simp [e, dLitX, dVar_pVar]
    rw [show c.toNat = c.val.toNat from rfl, charOfNat_ok]

theorem pVar2_acc (t x : Nat) (r : Bytes) : pVar t (pVar x r) = pVar t (pVar x []) ++ r := by
  rw [pVar_acc, pVar_acc x, pVar_acc t (pVar x [])]; simp

theorem pLit_acc (n : Nat) (l : Lit) (r : Bytes) : pLit n l r = pLit n l [] ++ r := by
  cases l with
  | bool b => cases b <;> simp only [pLit] <;> rw [pVar_acc]
  | int v => simp only [pLit]; rw [pVar_acc, pVar_acc (zz v), pVar_acc 0 (pVar (zz v) [])]; simp
  | str s => simp only [pLit]; rw [pVar_acc, pStr_acc, pVar_acc 3 (pStr s [])]; simp
  | unit => simp only [pLit]; rw [pVar_acc]
  | u64 v | u8 v | u16 v | u32 v | i32 v | i64 v =>
    simp only [pLit]; rw [pVar_acc, pVar_acc v.toNat, pVar_acc _ (pVar v.toNat [])]; simp
  | f32 v => simp only [pLit]; rw [pVar_acc, pFix_acc, pVar_acc 11 (pFix 4 v.toNat [])]; simp
  | f64 v => simp only [pLit]; rw [pVar_acc, pFix_acc, pVar_acc 12 (pFix 8 v.toNat [])]; simp
  | bytes v => simp only [pLit]; rw [pVar_acc, pBytes_acc, pVar_acc 13 (pBytes v.bytes [])]; simp
  | i8 v | i16 v => simp only [pLit]; exact pVar2_acc _ _ r
  | u128 lo hi | i128 lo hi => simp only [pLit]; exact pVar2_acc _ _ r
  | char c => simp only [pLit]; exact pVar2_acc _ _ r

theorem pLit_len (n : Nat) (l : Lit) (r : Bytes) : r.length + 1 ≤ (pLit n l r).length := by
  rw [pLit_acc, List.length_append]
  obtain ⟨h, p, he, _⟩ := pLit_spec n l []
  have := pVar_len h p
  rw [← he] at this
  omega

/-! ## Nodes -/

mutual
/-- A node, given the constructor table `tb`, prepended to `r`. -/
def encD (tb : List Sig) : DataVal → Bytes → Bytes
  | .lit l, r => pLit tb.length l r
  | .con t k as, r => pVar (litTags + sigIdx (t, k, as.length) tb) (encDs tb as r)
def encDs (tb : List Sig) : List DataVal → Bytes → Bytes
  | [], r => r
  | a :: as, r => encD tb a (encDs tb as r)
end

/-- `n` items decoded with `d`. -/
def dRep {α : Type} (d : Bytes → Option (α × Bytes)) : Nat → Bytes → Option (List α × Bytes)
  | 0, bs => some ([], bs)
  | n + 1, bs => do
    let (a, r) ← d bs
    let (as, r') ← dRep d n r
    some (a :: as, r')

/-- Node decoder with fuel (every node occupies at least one byte, so the input length is
enough: `encD_len`). -/
def decD (tb : List Sig) : Nat → Bytes → Option (DataVal × Bytes)
  | 0, _ => none
  | f + 1, bs =>
    match dVar bs with
    | none => none
    | some (h, r) =>
      if h < litTags then (dLit h r).map fun p => (.lit p.1, p.2)
      else match tb[h - litTags]? with
        | some (t, k, n) => (dRep (decD tb f) n r).map fun p => (.con t k p.1, p.2)
        | none => (dLitX (h - litTags - tb.length) r).map fun p => (.lit p.1, p.2)

mutual
theorem encD_acc (tb : List Sig) : (d : DataVal) → (r : Bytes) → encD tb d r = encD tb d [] ++ r
  | .lit l, r => by simp only [encD]; exact pLit_acc tb.length l r
  | .con t k as, r => by
      simp only [encD]
      rw [pVar_acc, encDs_acc tb as r, pVar_acc _ (encDs tb as [])]; simp
theorem encDs_acc (tb : List Sig) : (ds : List DataVal) → (r : Bytes) → encDs tb ds r = encDs tb ds [] ++ r
  | [], r => rfl
  | d :: ds, r => by
      simp only [encDs]
      rw [encDs_acc tb ds r, encD_acc tb d (encDs tb ds [] ++ r), encD_acc tb d (encDs tb ds [])]; simp
end

mutual
theorem encD_len (tb : List Sig) : (d : DataVal) → (r : Bytes) → size d + r.length ≤ (encD tb d r).length
  | .lit l, r => by simp only [encD, size]; have := pLit_len tb.length l r; omega
  | .con t k as, r => by
      simp only [encD, size]
      have h1 := encDs_len tb as r
      have h2 := pVar_len (litTags + sigIdx (t, k, as.length) tb) (encDs tb as r)
      omega
theorem encDs_len (tb : List Sig) : (ds : List DataVal) → (r : Bytes) → sizeList ds + r.length ≤ (encDs tb ds r).length
  | [], r => by simp [sizeList, encDs]
  | d :: ds, r => by
      simp only [encDs, sizeList]
      have h1 := encDs_len tb ds r
      have h2 := encD_len tb d (encDs tb ds r)
      omega
end

theorem dRep_encDs {tb : List Sig} {dec : Bytes → Option (DataVal × Bytes)} :
    (ds : List DataVal) → (∀ x ∈ ds, ∀ r, dec (encD tb x r) = some (x, r)) →
    ∀ r, dRep dec ds.length (encDs tb ds r) = some (ds, r)
  | [], _, r => rfl
  | d :: ds, h, r => by
      have hd := h d (List.mem_cons_self ..) (encDs tb ds r)
      have hs := dRep_encDs ds (fun x hx => h x (List.mem_cons_of_mem _ hx)) r
      simp [dRep, encDs, hd, hs]

/-- Decoding a node inverts encoding it, when the table holds every signature of the value and
the fuel covers its size. -/
theorem decD_encD (tb : List Sig) : (f : Nat) → (d : DataVal) → (r : Bytes) →
    (∀ s ∈ sigs d, s ∈ tb) → size d ≤ f → decD tb f (encD tb d r) = some (d, r)
  | 0, d, r, _, hf => by cases d <;> simp [size] at hf
  | f + 1, .lit l, r, _, _ => by
      obtain ⟨h, p, he, hh⟩ := pLit_spec tb.length l r
      rcases hh with ⟨hlt, hd⟩ | ⟨hge, hd⟩
      · simp [encD, decD, he, dVar_pVar, hlt, hd]
      · have hnot : ¬ h < litTags := by omega
        have hnone : tb[h - litTags]? = none := List.getElem?_eq_none (by omega)
        simp [encD, decD, he, dVar_pVar, hnot, hnone, hd]
  | f + 1, .con t k as, r, hs, hf => by
      have hmem : (t, k, as.length) ∈ tb := hs _ (by simp [sigs])
      have hget := getElem?_sigIdx hmem
      have hch : ∀ x ∈ as, ∀ r, decD tb f (encD tb x r) = some (x, r) := by
        intro x hx r'
        apply decD_encD tb f x r'
        · intro s h'
          exact hs s (by simp only [sigs, List.mem_cons]; exact Or.inr (sigs_sub_sigsList hx s h'))
        · have := size_le_sizeList hx
          simp [size] at hf
          omega
      have hnot : ¬ (litTags + sigIdx (t, k, as.length) tb < litTags) := by omega
      have hsub : litTags + sigIdx (t, k, as.length) tb - litTags = sigIdx (t, k, as.length) tb := by omega
      simp [encD, decD, dVar_pVar, hnot, hsub, hget, dRep_encDs as hch r]

/-! ## Whole values -/

def pSigs : List Sig → Bytes → Bytes
  | [], r => r
  | (t, k, n) :: ss, r => pStr t (pVar k (pVar n (pSigs ss r)))

def dSigs : Nat → Bytes → Option (List Sig × Bytes)
  | 0, r => some ([], r)
  | m + 1, r => do
    let (t, r) ← dStr r
    let (k, r) ← dVar r
    let (n, r) ← dVar r
    let (ss, r) ← dSigs m r
    some ((t, k, n) :: ss, r)

theorem dSigs_pSigs : (ss : List Sig) → (r : Bytes) → dSigs ss.length (pSigs ss r) = some (ss, r)
  | [], r => rfl
  | (t, k, n) :: ss, r => by simp [pSigs, dSigs, dStr_pStr, dVar_pVar, dSigs_pSigs ss r]

theorem pSigs_acc : (ss : List Sig) → (r : Bytes) → pSigs ss r = pSigs ss [] ++ r
  | [], r => rfl
  | (t, k, n) :: ss, r => by
      simp only [pSigs]
      rw [pSigs_acc ss r, pStr_acc, pStr_acc t (pVar k (pVar n (pSigs ss []))), pVar_acc k,
        pVar_acc k (pVar n (pSigs ss [])), pVar_acc n, pVar_acc n (pSigs ss [])]
      simp

def formatVersion : Nat := 1

/-- The table of a value: its distinct constructor signatures in pre-order of first occurrence. -/
def table (d : DataVal) : List Sig := collect d []

/-- Canonical compact encoding, prepended to `r`. -/
def encodeAcc (d : DataVal) (r : Bytes) : Bytes :=
  let tb := table d
  pVar formatVersion (pVar tb.length (pSigs tb (encD tb d r)))

/-- **The canonical compact encoding of a data value.** -/
def encode (d : DataVal) : Bytes := encodeAcc d []

/-- Prefix decoder of `encode`. -/
def dec (bs : Bytes) : Option (DataVal × Bytes) := do
  let (v, r) ← dVar bs
  if v = formatVersion then
    let (m, r) ← dVar r
    let (tb, r) ← dSigs m r
    decD tb r.length r
  else none

/-- Decode a whole byte string; all input must be consumed. -/
def decode (bs : Bytes) : Option DataVal :=
  match dec bs with
  | some (d, []) => some d
  | _ => none

theorem encodeAcc_eq (d : DataVal) (r : Bytes) : encodeAcc d r = encode d ++ r := by
  simp only [encode, encodeAcc]
  rw [encD_acc _ d r, pSigs_acc, pSigs_acc _ (encD _ d []), pVar_acc (table d).length,
    pVar_acc (table d).length (pSigs (table d) [] ++ encD (table d) d []), pVar_acc formatVersion,
    pVar_acc formatVersion (pVar (table d).length [] ++ (pSigs (table d) [] ++ encD (table d) d []))]
  simp

theorem dec_encodeAcc (d : DataVal) (r : Bytes) : dec (encodeAcc d r) = some (d, r) := by
  have hs : ∀ s ∈ sigs d, s ∈ table d := fun s h => collect_complete d [] s h
  have hf : size d ≤ (encD (table d) d r).length := by
    have := encD_len (table d) d r; omega
  simp [dec, encodeAcc, dVar_pVar, dSigs_pSigs, decD_encD (table d) _ d r hs hf]

/-- **Round trip**: the decoder inverts the canonical compact encoding, as a prefix decoder. -/
theorem dec_encode (d : DataVal) (r : Bytes) : dec (encode d ++ r) = some (d, r) := by
  rw [← encodeAcc_eq]; exact dec_encodeAcc d r

/-- **Round trip** of whole encodings. -/
theorem decode_encode (d : DataVal) : decode (encode d) = some d := by
  have := dec_encode d []
  rw [List.append_nil] at this
  simp [decode, this]

/-- The canonical encoding is injective: equal encodings are equal values. -/
theorem encode_injective {a b : DataVal} (h : encode a = encode b) : a = b := by
  have ha := decode_encode a
  rw [h, decode_encode b] at ha
  exact (Option.some.inj ha).symm

#guard decode (encode (.con "lean.List" 1 [.lit (.int (-3)), .con "lean.List" 0 []])) ==
  some (.con "lean.List" 1 [.lit (.int (-3)), .con "lean.List" 0 []])
#guard (encode (.con "lean.List" 1 [.lit (.int 5), .con "lean.List" 0 []])).length == 30

end DataVal

/-- A value object: a data value with its declared type (checked against the snapshot's type
declarations where it is used: `Noema.DataVal.check`). -/
structure ValueDecl where
  ty : Ty
  val : DataVal
  deriving Inhabited, DecidableEq

instance : Repr ValueDecl := ⟨fun d _ => Std.Format.text s!"value : {d.ty.fmt} := {d.val.fmt}"⟩

end Noema
