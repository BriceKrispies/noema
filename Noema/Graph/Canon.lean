import Noema.Graph.Object
/-!
# Canonical encoding of semantic data

A deterministic, tagged, length-prefixed binary encoding (`List UInt8`) of every
piece of semantic data (types, expressions, declarations, objects, snapshots),
with a prefix decoder for each and a proof that decoding inverts encoding.

Format
* a natural number is unsigned LEB128 (`encNat`); every tag is a natural number,
  so tags below 128 are a single byte;
* an `Int` is a sign tag (`0` = non-negative `ofNat n`, `1` = `negSucc n`) and a natural;
* a `UInt64` is its value as a natural;
* a `String` is the byte length followed by its UTF-8 bytes;
* a `List` is the length followed by the concatenated element encodings;
* an inductive value is a constructor tag followed by its fields in order.

Decoders are *prefix* decoders `Bytes → Option (X × Bytes)`; the top level
(`decodeAll`) requires all input to be consumed.  Nested types (`Ty`, `Expr`,
`PropExpr`) use fuel that is the input length; adequacy of that fuel is part of
the proofs (every constructor consumes at least one byte).

Consequence (`Noema.Canon.encodeSnapshot_injective` and friends): equality of
objects is decided by equality of their canonical encodings.  Hashes of encodings
(`Noema.Graph.Hash`) are only an index.

Value objects (tag 13) embed their data in the compact format of `Noema.Graph.DataVal`
(constructor table, one byte per constructor node), whose round trip is `DataVal.dec_encode`.
-/
namespace Noema.Canon

abbrev Bytes := List UInt8
abbrev Dec (α : Type) := Bytes → Option (α × Bytes)

/-- Round trip law of an encoder/prefix-decoder pair. -/
def RT {α : Type} (enc : α → Bytes) (dec : Dec α) : Prop :=
  ∀ x rest, dec (enc x ++ rest) = some (x, rest)

theorem RT.injective {α : Type} {enc : α → Bytes} {dec : Dec α} (h : RT enc dec) :
    Function.Injective enc := by
  intro a b hab
  have ha := h a []
  have hb := h b []
  rw [hab] at ha
  rw [ha] at hb
  exact (Prod.mk.inj (Option.some.inj hb)).1

/-- Decode a whole byte string: the decoder must consume all input. -/
def decodeAll {α : Type} (d : Dec α) (bs : Bytes) : Option α :=
  match d bs with
  | some (x, []) => some x
  | _ => none

theorem decodeAll_enc {α : Type} {enc : α → Bytes} {dec : Dec α} (h : RT enc dec) (x : α) :
    decodeAll dec (enc x) = some x := by
  have := h x []
  rw [List.append_nil] at this
  simp [decodeAll, this]

/-! ### Natural numbers (unsigned LEB128) -/

def encNat (n : Nat) : Bytes :=
  if n < 128 then [n.toUInt8] else (n % 128 + 128).toUInt8 :: encNat (n / 128)
decreasing_by omega

def decNat : Dec Nat
  | [] => none
  | b :: rest =>
    if b.toNat < 128 then some (b.toNat, rest)
    else (decNat rest).map fun p => ((b.toNat - 128) + 128 * p.1, p.2)

theorem encNat_ne_nil (n : Nat) : encNat n ≠ [] := by
  unfold encNat; split <;> simp

theorem encNat_length_pos (n : Nat) : 1 ≤ (encNat n).length := by
  have := encNat_ne_nil n
  cases h : encNat n with
  | nil => exact absurd h this
  | cons a l => simp

@[simp] theorem decNat_enc (n : Nat) (rest : Bytes) : decNat (encNat n ++ rest) = some (n, rest) := by
  induction n using Nat.strongRecOn generalizing rest with
  | _ n ih =>
    rw [encNat]
    split
    · next h =>
      have : n.toUInt8.toNat = n := by
        simp [Nat.toUInt8]; omega
      simp [decNat, this, h]
    · next h =>
      have h1 : (n % 128 + 128).toUInt8.toNat = n % 128 + 128 := by
        simp [Nat.toUInt8]; omega
      have h2 := ih (n / 128) (by omega) rest
      simp only [List.cons_append, decNat, h1, h2]
      have : ¬ (n % 128 + 128 < 128) := by omega
      simp [this]
      omega

@[simp] theorem rt_nat : RT encNat decNat := decNat_enc

/-! ### Lists -/

def encList {α : Type} (enc : α → Bytes) (l : List α) : Bytes :=
  encNat l.length ++ l.flatMap enc

def decN {α : Type} (dec : Dec α) : Nat → Dec (List α)
  | 0, bs => some ([], bs)
  | n + 1, bs => do
    let (a, r) ← dec bs
    let (as, r') ← decN dec n r
    some (a :: as, r')

/-- `decN` with an accumulator.  `decN` recurses once per element, which overflows the stack on
multi-megabyte lists (an ingested source's bytes, WG-6743); compiled code uses this version
(`@[csimp]` below), and the definition and its theorems are unchanged. -/
def decNAux {α : Type} (dec : Dec α) : Nat → Bytes → List α → Option (List α × Bytes)
  | 0, bs, acc => some (acc.reverse, bs)
  | n + 1, bs, acc =>
    match dec bs with
    | none => none
    | some (a, r) => decNAux dec n r (a :: acc)

theorem decNAux_eq {α : Type} (dec : Dec α) : (n : Nat) → (bs : Bytes) → (acc : List α) →
    decNAux dec n bs acc = (decN dec n bs).map (fun p => (acc.reverse ++ p.1, p.2))
  | 0, bs, acc => by simp [decNAux, decN]
  | n + 1, bs, acc => by
    simp only [decNAux, decN, Bind.bind, Option.bind]
    cases dec bs with
    | none => rfl
    | some p =>
      obtain ⟨a, r⟩ := p
      simp only
      rw [decNAux_eq dec n r (a :: acc)]
      cases decN dec n r with
      | none => rfl
      | some q => simp

def decNTR {α : Type} (dec : Dec α) (n : Nat) (bs : Bytes) : Option (List α × Bytes) :=
  decNAux dec n bs []

@[csimp] theorem decN_eq_decNTR : @decN = @decNTR := by
  funext α dec n bs
  simp only [decNTR, decNAux_eq]
  cases decN dec n bs <;> simp

def decList {α : Type} (dec : Dec α) : Dec (List α) := fun bs => do
  let (n, r) ← decNat bs
  decN dec n r

theorem decN_enc {α : Type} (enc : α → Bytes) (dec : Dec α) (l : List α)
    (h : ∀ x ∈ l, ∀ rest, dec (enc x ++ rest) = some (x, rest)) (rest : Bytes) :
    decN dec l.length (l.flatMap enc ++ rest) = some (l, rest) := by
  induction l with
  | nil => simp [decN]
  | cons a as ih =>
    have ha := h a (List.mem_cons_self ..)
    have hs := ih (fun x hx => h x (List.mem_cons_of_mem _ hx))
    simp [decN, List.flatMap_cons, List.append_assoc, ha, hs]

theorem decList_enc_mem {α : Type} (enc : α → Bytes) (dec : Dec α) (l : List α)
    (h : ∀ x ∈ l, ∀ rest, dec (enc x ++ rest) = some (x, rest)) (rest : Bytes) :
    decList dec (encList enc l ++ rest) = some (l, rest) := by
  simp [decList, encList, List.append_assoc, decNat_enc, decN_enc enc dec l h]

@[simp] theorem decList_enc {α : Type} {enc : α → Bytes} {dec : Dec α} (h : RT enc dec)
    (l : List α) (rest : Bytes) : decList dec (encList enc l ++ rest) = some (l, rest) :=
  decList_enc_mem enc dec l (fun x _ rest => h x rest) rest

@[simp] theorem rt_list {α : Type} {enc : α → Bytes} {dec : Dec α} (h : RT enc dec) :
    RT (encList enc) (decList dec) := fun l rest => decList_enc h l rest

@[simp] theorem encList_length {α : Type} (enc : α → Bytes) (l : List α) :
    (encList enc l).length = (encNat l.length).length + (l.flatMap enc).length := by
  simp [encList]

theorem len_le_flatMap {α : Type} (enc : α → Bytes) {x : α} {l : List α} (hx : x ∈ l) :
    (enc x).length ≤ (l.flatMap enc).length := by
  induction l with
  | nil => simp at hx
  | cons a as ih =>
    simp only [List.flatMap_cons, List.length_append]
    rcases List.mem_cons.mp hx with rfl | hx
    · omega
    · have := ih hx; omega

/-- Every encoding starts with a tag of at most 12, hence is non-empty. -/
macro "lenpos" : tactic => `(tactic| (
  have := encNat_length_pos 0; have := encNat_length_pos 1; have := encNat_length_pos 2
  have := encNat_length_pos 3; have := encNat_length_pos 4; have := encNat_length_pos 5
  have := encNat_length_pos 6; have := encNat_length_pos 7; have := encNat_length_pos 8
  have := encNat_length_pos 9; have := encNat_length_pos 10; have := encNat_length_pos 11
  omega))

/-! ### Basic values -/

def encInt : Int → Bytes
  | .ofNat n => encNat 0 ++ encNat n
  | .negSucc n => encNat 1 ++ encNat n

def decInt : Dec Int := fun bs => do
  let (t, r) ← decNat bs
  let (n, r) ← decNat r
  match t with
  | 0 => some (Int.ofNat n, r)
  | 1 => some (Int.negSucc n, r)
  | _ => none

@[simp] theorem decInt_enc (x : Int) (rest : Bytes) :
    decInt (encInt x ++ rest) = some (x, rest) := by
  cases x <;> simp [encInt, decInt, List.append_assoc, decNat_enc]

@[simp] theorem rt_int : RT encInt decInt := decInt_enc

def encBool (b : Bool) : Bytes := encNat (if b then 1 else 0)

def decBool : Dec Bool := fun bs => do
  let (t, r) ← decNat bs
  match t with
  | 0 => some (false, r)
  | 1 => some (true, r)
  | _ => none

@[simp] theorem decBool_enc (x : Bool) (rest : Bytes) :
    decBool (encBool x ++ rest) = some (x, rest) := by
  cases x <;> simp [encBool, decBool, decNat_enc]

@[simp] theorem rt_bool : RT encBool decBool := decBool_enc

def encU64 (v : UInt64) : Bytes := encNat v.toNat

def decU64 : Dec UInt64 := fun bs => do
  let (n, r) ← decNat bs
  if n < UInt64.size then some (UInt64.ofNat n, r) else none

@[simp] theorem decU64_enc (x : UInt64) (rest : Bytes) :
    decU64 (encU64 x ++ rest) = some (x, rest) := by
  have h : x.toNat < UInt64.size := x.toNat_lt_size
  simp [encU64, decU64, decNat_enc, h]

@[simp] theorem rt_u64 : RT encU64 decU64 := decU64_enc

def encStr (s : String) : Bytes := encNat s.toUTF8.size ++ s.toUTF8.data.toList

/-- Reference decoder, including malformed lengths, invalid UTF-8 and the exact remaining input. -/
def decStrSpec : Dec String := fun bs => do
  let (n, r) ← decNat bs
  if n ≤ r.length then
    match String.fromUTF8? ⟨⟨r.take n⟩⟩ with
    | some s => some (s, r.drop n)
    | none => none
  else none

/-- Advance the byte cursor only over the requested field. Measuring the
remaining input here would traverse every subsequent field for each string.
A truncated field must still fail even if its available prefix is valid UTF-8. -/
def decStr : Dec String := fun bs => do
  let (n, r) ← decNat bs
  let (field, rest) := r.splitAt n
  if n ≤ field.length then
    match String.fromUTF8? ⟨⟨field⟩⟩ with
    | some s => some (s, rest)
    | none => none
  else none

theorem decStr_eq_spec (bs : Bytes) : decStr bs = decStrSpec bs := by
  simp [decStr, decStrSpec, List.splitAt_eq, List.length_take, Nat.le_min]

theorem fromUTF8_toUTF8 (s : String) : String.fromUTF8? s.toUTF8 = some s := by
  simp [String.fromUTF8?]
  exact s.isValidUTF8

@[simp] theorem decStr_enc (s : String) (rest : Bytes) :
    decStr (encStr s ++ rest) = some (s, rest) := by
  have hba : (⟨⟨s.toUTF8.data.toList⟩⟩ : ByteArray) = s.toUTF8 := by
    cases s.toUTF8 with | mk a => cases a; rfl
  have hlen : s.toUTF8.size = s.toUTF8.data.toList.length := by
    show s.toUTF8.data.size = _
    exact Array.length_toList.symm
  have key : String.fromUTF8? ⟨⟨s.toUTF8.data.toList⟩⟩ = some s := by
    rw [hba]; exact fromUTF8_toUTF8 s
  rw [decStr_eq_spec]
  simp only [encStr, decStrSpec, List.append_assoc, decNat_enc, Bind.bind, Option.bind]
  rw [hlen]
  split
  · rw [List.take_left' rfl, List.drop_left' rfl, key]
  · next h => exact absurd (by simp [List.length_append]) h

@[simp] theorem rt_str : RT encStr decStr := decStr_enc

/-! ### Types -/

def encTy : Ty → Bytes
  | .int => encNat 0
  | .bool => encNat 1
  | .str => encNat 2
  | .unit => encNat 3
  | .u64 => encNat 4
  | .tvar i => encNat 5 ++ encNat i
  | .arrow a e b => encNat 6 ++ encTy a ++ encList encStr e ++ encTy b
  | .adt n as => encNat 7 ++ encStr n ++ encNat as.length ++ as.flatMap encTy
  | .u8 => encNat 8
  | .u16 => encNat 9
  | .u32 => encNat 10
  | .i32 => encNat 11
  | .i64 => encNat 12
  | .f32 => encNat 13
  | .f64 => encNat 14
  | .bytes => encNat 15
  | .array t => encNat 16 ++ encTy t
  | .i8 => encNat 17
  | .i16 => encNat 18
  | .u128 => encNat 19
  | .i128 => encNat 20
  | .char => encNat 21

def decTyF : Nat → Dec Ty
  | 0, _ => none
  | f + 1, bs => do
    let (t, r) ← decNat bs
    match t with
    | 0 => some (.int, r)
    | 1 => some (.bool, r)
    | 2 => some (.str, r)
    | 3 => some (.unit, r)
    | 4 => some (.u64, r)
    | 5 => do let (i, r) ← decNat r; some (.tvar i, r)
    | 6 => do
        let (a, r) ← decTyF f r
        let (e, r) ← decList decStr r
        let (b, r) ← decTyF f r
        some (.arrow a e b, r)
    | 7 => do
        let (n, r) ← decStr r
        let (as, r) ← decList (decTyF f) r
        some (.adt n as, r)
    | 8 => some (.u8, r)
    | 9 => some (.u16, r)
    | 10 => some (.u32, r)
    | 11 => some (.i32, r)
    | 12 => some (.i64, r)
    | 13 => some (.f32, r)
    | 14 => some (.f64, r)
    | 15 => some (.bytes, r)
    | 16 => do let (t, r) ← decTyF f r; some (.array t, r)
    | 17 => some (.i8, r)
    | 18 => some (.i16, r)
    | 19 => some (.u128, r)
    | 20 => some (.i128, r)
    | 21 => some (.char, r)
    | _ => none

/-- Types decode with fuel equal to the input length. -/
def decTy : Dec Ty := fun bs => decTyF bs.length bs

theorem encTy_adt (n : String) (as : List Ty) :
    encTy (.adt n as) = encNat 7 ++ encStr n ++ encList encTy as := by
  simp [encTy, encList]

theorem encTy_length_pos (t : Ty) : 1 ≤ (encTy t).length := by
  cases t <;> simp only [encTy, List.length_append] <;>
    first | lenpos | exact encNat_length_pos _ | (have := encNat_length_pos 16; omega)

theorem decTyF_enc : ∀ (f : Nat) (t : Ty) (rest : Bytes), (encTy t).length ≤ f →
    decTyF f (encTy t ++ rest) = some (t, rest) := by
  intro f
  induction f with
  | zero =>
    intro t rest h
    have := encTy_length_pos t
    omega
  | succ f ih =>
    intro t rest h
    cases t with
    | int | bool | str | unit | u64 | u8 | u16 | u32 | i32 | i64 | f32 | f64 | bytes
    | i8 | i16 | u128 | i128 | char =>
      simp [encTy, decTyF, decNat_enc]
    | tvar i => simp [encTy, decTyF, decNat_enc, List.append_assoc]
    | array a =>
      have hp := encNat_length_pos 16
      simp only [encTy, List.length_append] at h
      have ha := ih a rest (by omega)
      simp [encTy, decTyF, List.append_assoc, decNat_enc, ha]
    | arrow a e b =>
      have hp := encNat_length_pos 6
      simp only [encTy, List.length_append, encList_length] at h
      have ha := ih a (encList encStr e ++ (encTy b ++ rest)) (by omega)
      have hb := ih b rest (by omega)
      simp [encTy, decTyF, List.append_assoc, decNat_enc, ha, hb]
    | adt n as =>
      have hp := encNat_length_pos 7
      rw [encTy_adt] at h
      simp only [encList, List.length_append] at h
      have hm : ∀ x ∈ as, ∀ rest, decTyF f (encTy x ++ rest) = some (x, rest) := by
        intro x hx r
        have := len_le_flatMap encTy hx
        exact ih x r (by omega)
      simp [encTy_adt, decTyF, List.append_assoc, decNat_enc,
        decList_enc_mem encTy (decTyF f) as hm]

@[simp] theorem decTy_enc (t : Ty) (rest : Bytes) : decTy (encTy t ++ rest) = some (t, rest) := by
  unfold decTy
  apply decTyF_enc
  simp [List.length_append]

@[simp] theorem rt_ty : RT encTy decTy := decTy_enc

/-! ### Fixed-width words and finite enumerations -/

def encU8 (v : UInt8) : Bytes := encNat v.toNat
def decU8 : Dec UInt8 := fun bs => do
  let (n, r) ← decNat bs
  if n < UInt8.size then some (UInt8.ofNat n, r) else none
@[simp] theorem decU8_enc (x : UInt8) (rest : Bytes) : decU8 (encU8 x ++ rest) = some (x, rest) := by
  have h : x.toNat < UInt8.size := x.toNat_lt_size
  simp [encU8, decU8, decNat_enc, h]
@[simp] theorem rt_u8 : RT encU8 decU8 := decU8_enc

def encU16 (v : UInt16) : Bytes := encNat v.toNat
def decU16 : Dec UInt16 := fun bs => do
  let (n, r) ← decNat bs
  if n < UInt16.size then some (UInt16.ofNat n, r) else none
@[simp] theorem decU16_enc (x : UInt16) (rest : Bytes) : decU16 (encU16 x ++ rest) = some (x, rest) := by
  have h : x.toNat < UInt16.size := x.toNat_lt_size
  simp [encU16, decU16, decNat_enc, h]

def encU32 (v : UInt32) : Bytes := encNat v.toNat
def decU32 : Dec UInt32 := fun bs => do
  let (n, r) ← decNat bs
  if n < UInt32.size then some (UInt32.ofNat n, r) else none
@[simp] theorem decU32_enc (x : UInt32) (rest : Bytes) : decU32 (encU32 x ++ rest) = some (x, rest) := by
  have h : x.toNat < UInt32.size := x.toNat_lt_size
  simp [encU32, decU32, decNat_enc, h]

/-- A 128-bit word as one natural number: `lo + 2^64 * hi`. -/
def encU128 (lo hi : UInt64) : Bytes := encNat (lo.toNat + 2 ^ 64 * hi.toNat)
def decU128 : Dec (UInt64 × UInt64) := fun bs => do
  let (n, r) ← decNat bs
  if n < 2 ^ 128 then some ((UInt64.ofNat n, UInt64.ofNat (n / 2 ^ 64)), r) else none
@[simp] theorem decU128_enc (lo hi : UInt64) (rest : Bytes) :
    decU128 (encU128 lo hi ++ rest) = some ((lo, hi), rest) := by
  have h1 := lo.toNat_lt_size
  have h2 := hi.toNat_lt_size
  have hlt : lo.toNat + 2 ^ 64 * hi.toNat < 2 ^ 128 := by
    simp only [UInt64.size] at h1 h2; omega
  simp [encU128, decU128, decNat_enc, hlt, word128_hi]

/-- A Unicode scalar value as its code point. -/
def encChar (c : Char) : Bytes := encNat c.val.toNat
def decChar : Dec Char := fun bs => do
  let (n, r) ← decNat bs
  match charOfNat n with
  | .ok c => some (c, r)
  | .error _ => none
@[simp] theorem decChar_enc (c : Char) (rest : Bytes) :
    decChar (encChar c ++ rest) = some (c, rest) := by
  simp [encChar, decChar, decNat_enc]
  rw [show c.toNat = c.val.toNat from rfl, charOfNat_ok]

/-- A finite enumeration encoded as a natural number. -/
def encEnum {α : Type} (toN : α → Nat) (a : α) : Bytes := encNat (toN a)
def decEnum {α : Type} (ofN : Nat → Option α) : Dec α := fun bs => do
  let (n, r) ← decNat bs
  let a ← ofN n
  some (a, r)
theorem decEnum_enc {α : Type} {toN : α → Nat} {ofN : Nat → Option α} (h : ∀ a, ofN (toN a) = some a)
    (a : α) (rest : Bytes) : decEnum ofN (encEnum toN a ++ rest) = some (a, rest) := by
  simp [encEnum, decEnum, decNat_enc, h]

/-- Widths 0 – 5 are those of the first encoding; WG-6416 appended `i8 i16 u128 i128` as 6 – 9. -/
def _root_.Noema.IntWidth.toN : IntWidth → Nat
  | .u8 => 0 | .u16 => 1 | .u32 => 2 | .u64 => 3 | .i32 => 4 | .i64 => 5
  | .i8 => 6 | .i16 => 7 | .u128 => 8 | .i128 => 9
def _root_.Noema.IntWidth.ofN : Nat → Option IntWidth
  | 0 => some .u8 | 1 => some .u16 | 2 => some .u32 | 3 => some .u64 | 4 => some .i32 | 5 => some .i64
  | 6 => some .i8 | 7 => some .i16 | 8 => some .u128 | 9 => some .i128
  | _ => none
theorem _root_.Noema.IntWidth.ofN_toN (a : IntWidth) : IntWidth.ofN a.toN = some a := by cases a <;> rfl

def _root_.Noema.FloatWidth.toN : FloatWidth → Nat | .f32 => 0 | .f64 => 1
def _root_.Noema.FloatWidth.ofN : Nat → Option FloatWidth | 0 => some .f32 | 1 => some .f64 | _ => none
theorem _root_.Noema.FloatWidth.ofN_toN (a : FloatWidth) : FloatWidth.ofN a.toN = some a := by cases a <;> rfl

def _root_.Noema.IntOp.toN : IntOp → Nat
  | .add => 0 | .sub => 1 | .mul => 2 | .addChecked => 3 | .subChecked => 4 | .mulChecked => 5
  | .div => 6 | .rem => 7 | .and => 8 | .or => 9 | .xor => 10 | .shl => 11 | .shr => 12
def _root_.Noema.IntOp.ofN : Nat → Option IntOp
  | 0 => some .add | 1 => some .sub | 2 => some .mul | 3 => some .addChecked | 4 => some .subChecked
  | 5 => some .mulChecked | 6 => some .div | 7 => some .rem | 8 => some .and | 9 => some .or
  | 10 => some .xor | 11 => some .shl | 12 => some .shr | _ => none
theorem _root_.Noema.IntOp.ofN_toN (a : IntOp) : IntOp.ofN a.toN = some a := by cases a <;> rfl

def _root_.Noema.IntUnOp.toN : IntUnOp → Nat | .not => 0 | .neg => 1
def _root_.Noema.IntUnOp.ofN : Nat → Option IntUnOp | 0 => some .not | 1 => some .neg | _ => none
theorem _root_.Noema.IntUnOp.ofN_toN (a : IntUnOp) : IntUnOp.ofN a.toN = some a := by cases a <;> rfl

def _root_.Noema.NumCmp.toN : NumCmp → Nat | .eq => 0 | .ne => 1 | .lt => 2 | .le => 3 | .gt => 4 | .ge => 5
def _root_.Noema.NumCmp.ofN : Nat → Option NumCmp
  | 0 => some .eq | 1 => some .ne | 2 => some .lt | 3 => some .le | 4 => some .gt | 5 => some .ge
  | _ => none
theorem _root_.Noema.NumCmp.ofN_toN (a : NumCmp) : NumCmp.ofN a.toN = some a := by cases a <;> rfl

def _root_.Noema.FloatOp.toN : FloatOp → Nat
  | .add => 0 | .sub => 1 | .mul => 2 | .div => 3 | .min => 4 | .max => 5
def _root_.Noema.FloatOp.ofN : Nat → Option FloatOp
  | 0 => some .add | 1 => some .sub | 2 => some .mul | 3 => some .div | 4 => some .min
  | 5 => some .max | _ => none
theorem _root_.Noema.FloatOp.ofN_toN (a : FloatOp) : FloatOp.ofN a.toN = some a := by cases a <;> rfl

def _root_.Noema.FloatUnOp.toN : FloatUnOp → Nat | .neg => 0 | .abs => 1 | .sqrt => 2
def _root_.Noema.FloatUnOp.ofN : Nat → Option FloatUnOp | 0 => some .neg | 1 => some .abs | 2 => some .sqrt | _ => none
theorem _root_.Noema.FloatUnOp.ofN_toN (a : FloatUnOp) : FloatUnOp.ofN a.toN = some a := by cases a <;> rfl

/-- The first six `int w` are `w`'s number, `float w` is `6 +` `w`'s number, and the integer widths
added by WG-6416 (`w`'s number 6 – 9) follow the floats as `2 +` `w`'s number (8 – 11), so no
existing scalar changes its number. -/
def _root_.Noema.MemScalar.toN : MemScalar → Nat
  | .int w => if w.toN < 6 then w.toN else w.toN + 2
  | .float w => 6 + w.toN
def _root_.Noema.MemScalar.ofN (n : Nat) : Option MemScalar :=
  if n < 6 then (IntWidth.ofN n).map .int
  else if n < 8 then (FloatWidth.ofN (n - 6)).map .float
  else (IntWidth.ofN (n - 2)).map .int
theorem _root_.Noema.MemScalar.ofN_toN (a : MemScalar) : MemScalar.ofN a.toN = some a := by
  cases a with
  | int w => cases w <;> rfl
  | float w => cases w <;> rfl

@[simp] theorem decIW_enc (a : IntWidth) (rest : Bytes) :
    decEnum IntWidth.ofN (encEnum IntWidth.toN a ++ rest) = some (a, rest) := decEnum_enc IntWidth.ofN_toN a rest
@[simp] theorem decFW_enc (a : FloatWidth) (rest : Bytes) :
    decEnum FloatWidth.ofN (encEnum FloatWidth.toN a ++ rest) = some (a, rest) :=
  decEnum_enc FloatWidth.ofN_toN a rest
@[simp] theorem decIntOp_enc (a : IntOp) (rest : Bytes) :
    decEnum IntOp.ofN (encEnum IntOp.toN a ++ rest) = some (a, rest) := decEnum_enc IntOp.ofN_toN a rest
@[simp] theorem decIntUnOp_enc (a : IntUnOp) (rest : Bytes) :
    decEnum IntUnOp.ofN (encEnum IntUnOp.toN a ++ rest) = some (a, rest) := decEnum_enc IntUnOp.ofN_toN a rest
@[simp] theorem decNumCmp_enc (a : NumCmp) (rest : Bytes) :
    decEnum NumCmp.ofN (encEnum NumCmp.toN a ++ rest) = some (a, rest) := decEnum_enc NumCmp.ofN_toN a rest
@[simp] theorem decFloatOp_enc (a : FloatOp) (rest : Bytes) :
    decEnum FloatOp.ofN (encEnum FloatOp.toN a ++ rest) = some (a, rest) := decEnum_enc FloatOp.ofN_toN a rest
@[simp] theorem decFloatUnOp_enc (a : FloatUnOp) (rest : Bytes) :
    decEnum FloatUnOp.ofN (encEnum FloatUnOp.toN a ++ rest) = some (a, rest) :=
  decEnum_enc FloatUnOp.ofN_toN a rest
@[simp] theorem decMemScalar_enc (a : MemScalar) (rest : Bytes) :
    decEnum MemScalar.ofN (encEnum MemScalar.toN a ++ rest) = some (a, rest) :=
  decEnum_enc MemScalar.ofN_toN a rest

/-! ### Literals, primitives -/

def encLit : Lit → Bytes
  | .int v => encNat 0 ++ encInt v
  | .bool b => encNat 1 ++ encBool b
  | .str s => encNat 2 ++ encStr s
  | .unit => encNat 3
  | .u64 v => encNat 4 ++ encU64 v
  | .u8 v => encNat 5 ++ encU8 v
  | .u16 v => encNat 6 ++ encU16 v
  | .u32 v => encNat 7 ++ encU32 v
  | .i32 v => encNat 8 ++ encU32 v
  | .i64 v => encNat 9 ++ encU64 v
  | .f32 v => encNat 10 ++ encU32 v
  | .f64 v => encNat 11 ++ encU64 v
  | .bytes v => encNat 12 ++ encList encU8 v.bytes
  | .i8 v => encNat 13 ++ encU8 v
  | .i16 v => encNat 14 ++ encU16 v
  | .u128 lo hi => encNat 15 ++ encU128 lo hi
  | .i128 lo hi => encNat 16 ++ encU128 lo hi
  | .char c => encNat 17 ++ encChar c

def decLit : Dec Lit := fun bs => do
  let (t, r) ← decNat bs
  match t with
  | 0 => do let (v, r) ← decInt r; some (.int v, r)
  | 1 => do let (v, r) ← decBool r; some (.bool v, r)
  | 2 => do let (v, r) ← decStr r; some (.str v, r)
  | 3 => some (.unit, r)
  | 4 => do let (v, r) ← decU64 r; some (.u64 v, r)
  | 5 => do let (v, r) ← decU8 r; some (.u8 v, r)
  | 6 => do let (v, r) ← decU16 r; some (.u16 v, r)
  | 7 => do let (v, r) ← decU32 r; some (.u32 v, r)
  | 8 => do let (v, r) ← decU32 r; some (.i32 v, r)
  | 9 => do let (v, r) ← decU64 r; some (.i64 v, r)
  | 10 => do let (v, r) ← decU32 r; some (.f32 v, r)
  | 11 => do let (v, r) ← decU64 r; some (.f64 v, r)
  | 12 => do let (v, r) ← decList decU8 r; some (.bytes (.ofBytes v), r)
  | 13 => do let (v, r) ← decU8 r; some (.i8 v, r)
  | 14 => do let (v, r) ← decU16 r; some (.i16 v, r)
  | 15 => do let (v, r) ← decU128 r; some (.u128 v.1 v.2, r)
  | 16 => do let (v, r) ← decU128 r; some (.i128 v.1 v.2, r)
  | 17 => do let (v, r) ← decChar r; some (.char v, r)
  | _ => none

@[simp] theorem decLit_enc (x : Lit) (rest : Bytes) :
    decLit (encLit x ++ rest) = some (x, rest) := by
  cases x <;> simp [encLit, decLit, List.append_assoc, decNat_enc]

@[simp] theorem rt_lit : RT encLit decLit := decLit_enc

/-- Tags of the field-less primitives (0 – 26) and of the parameterised ones (27 –). -/
def primToNat : Prim → Nat
  | .intAdd => 0 | .intSub => 1 | .intMul => 2 | .intDiv => 3 | .intMod => 4 | .intNeg => 5
  | .intLt => 6 | .intLe => 7 | .intEq => 8
  | .boolNot => 9 | .boolAnd => 10 | .boolOr => 11 | .boolEq => 12
  | .strAppend => 13 | .strEq => 14 | .strLen => 15 | .strOfInt => 16
  | .u64Add => 17 | .u64Sub => 18 | .u64Mul => 19
  | .u64AddChecked => 20 | .u64SubChecked => 21 | .u64MulChecked => 22
  | .u64Lt => 23 | .u64Eq => 24 | .u64OfInt => 25 | .u64ToInt => 26
  | .iBin .. => 27 | .iUn .. => 28 | .iCmp .. => 29 | .iConv .. => 30 | .iOfInt _ => 31
  | .iToInt _ => 32 | .fBin .. => 33 | .fUn .. => 34 | .fFma _ => 35 | .fCmp .. => 36
  | .fUno _ => 37 | .fExt => 38 | .fTrunc => 39 | .fOfInt _ => 40 | .fToInt _ => 41
  | .fToIntSat .. => 42 | .fToBits _ => 43 | .fOfBits _ => 44 | .bytesMake => 45
  | .bytesLen => 46 | .bytesGet _ => 47 | .bytesSet _ => 48 | .bytesSlice => 49
  | .bytesConcat => 50 | .callForeign .. => 51
  | .arrMake _ => 52 | .arrLen _ => 53 | .arrGet _ => 54 | .arrSet _ => 55 | .arrPush _ => 56
  | .arrSlice _ => 57 | .arrFold .. => 58 | .arrMap .. => 59 | .arrFoldK .. => 60 | .arrMapK .. => 61
  | .arrEmpty _ => 62
  | .strLt => 63
  | .strByteLen => 64
  | .strByteAt => 65
  | .strOfBytes => 66
  | .strSlice => 67
  | .charOfU32 => 68
  | .charToU32 => 69
  | .charCmp _ => 70

/-- Field-less primitives by tag. -/
def fieldlessPrims : List Prim :=
  [.intAdd, .intSub, .intMul, .intDiv, .intMod, .intNeg, .intLt, .intLe, .intEq,
   .boolNot, .boolAnd, .boolOr, .boolEq, .strAppend, .strEq, .strLen, .strOfInt,
   .u64Add, .u64Sub, .u64Mul, .u64AddChecked, .u64SubChecked, .u64MulChecked,
   .u64Lt, .u64Eq, .u64OfInt, .u64ToInt]

def primOfNat? (n : Nat) : Option Prim := fieldlessPrims[n]?

abbrev encIW := encEnum IntWidth.toN
abbrev encFW := encEnum FloatWidth.toN

/-- The fields of a primitive. -/
def encPrimFields : Prim → Bytes
  | .iBin o w => encEnum IntOp.toN o ++ encIW w
  | .iUn o w => encEnum IntUnOp.toN o ++ encIW w
  | .iCmp c w => encEnum NumCmp.toN c ++ encIW w
  | .iConv s d => encIW s ++ encIW d
  | .iOfInt w | .iToInt w => encIW w
  | .fBin o w => encEnum FloatOp.toN o ++ encFW w
  | .fUn o w => encEnum FloatUnOp.toN o ++ encFW w
  | .fCmp c w => encEnum NumCmp.toN c ++ encFW w
  | .fFma w | .fUno w | .fOfInt w | .fToInt w | .fToBits w | .fOfBits w => encFW w
  | .fToIntSat w d => encFW w ++ encIW d
  | .bytesGet k | .bytesSet k => encEnum MemScalar.toN k
  | .charCmp c => encEnum NumCmp.toN c
  | .callForeign id ps r => encStr id ++ encList encTy ps ++ encTy r
  | .arrMake t | .arrLen t | .arrGet t | .arrSet t | .arrPush t | .arrSlice t | .arrEmpty t => encTy t
  | .arrFold t s | .arrMap t s | .arrFoldK t s | .arrMapK t s => encTy t ++ encTy s
  | _ => []

def encPrim (p : Prim) : Bytes := encNat (primToNat p) ++ encPrimFields p

/-- Decoders of the array primitives (WG-6253), tags 52 – 62. -/
def arrDecoders : List (Bytes → Option (Prim × Bytes)) :=
  [fun r => do let (t, r) ← decTy r; some (.arrMake t, r),
   fun r => do let (t, r) ← decTy r; some (.arrLen t, r),
   fun r => do let (t, r) ← decTy r; some (.arrGet t, r),
   fun r => do let (t, r) ← decTy r; some (.arrSet t, r),
   fun r => do let (t, r) ← decTy r; some (.arrPush t, r),
   fun r => do let (t, r) ← decTy r; some (.arrSlice t, r),
   fun r => do let (t, r) ← decTy r; let (s, r) ← decTy r; some (.arrFold t s, r),
   fun r => do let (t, r) ← decTy r; let (s, r) ← decTy r; some (.arrMap t s, r),
   fun r => do let (t, r) ← decTy r; let (s, r) ← decTy r; some (.arrFoldK t s, r),
   fun r => do let (t, r) ← decTy r; let (s, r) ← decTy r; some (.arrMapK t s, r),
   fun r => do let (t, r) ← decTy r; some (.arrEmpty t, r)]

/-- Decoders of the WG-6232 primitives, by tag `27 + i` (fields follow the tag). -/
def primDecoders : List (Bytes → Option (Prim × Bytes)) :=
  let dIW := decEnum IntWidth.ofN
  let dFW := decEnum FloatWidth.ofN
  [fun r => do let (o, r) ← decEnum IntOp.ofN r; let (w, r) ← dIW r; some (.iBin o w, r),
   fun r => do let (o, r) ← decEnum IntUnOp.ofN r; let (w, r) ← dIW r; some (.iUn o w, r),
   fun r => do let (c, r) ← decEnum NumCmp.ofN r; let (w, r) ← dIW r; some (.iCmp c w, r),
   fun r => do let (s, r) ← dIW r; let (d, r) ← dIW r; some (.iConv s d, r),
   fun r => do let (w, r) ← dIW r; some (.iOfInt w, r),
   fun r => do let (w, r) ← dIW r; some (.iToInt w, r),
   fun r => do let (o, r) ← decEnum FloatOp.ofN r; let (w, r) ← dFW r; some (.fBin o w, r),
   fun r => do let (o, r) ← decEnum FloatUnOp.ofN r; let (w, r) ← dFW r; some (.fUn o w, r),
   fun r => do let (w, r) ← dFW r; some (.fFma w, r),
   fun r => do let (c, r) ← decEnum NumCmp.ofN r; let (w, r) ← dFW r; some (.fCmp c w, r),
   fun r => do let (w, r) ← dFW r; some (.fUno w, r),
   fun r => some (.fExt, r),
   fun r => some (.fTrunc, r),
   fun r => do let (w, r) ← dFW r; some (.fOfInt w, r),
   fun r => do let (w, r) ← dFW r; some (.fToInt w, r),
   fun r => do let (w, r) ← dFW r; let (d, r) ← dIW r; some (.fToIntSat w d, r),
   fun r => do let (w, r) ← dFW r; some (.fToBits w, r),
   fun r => do let (w, r) ← dFW r; some (.fOfBits w, r),
   fun r => some (.bytesMake, r),
   fun r => some (.bytesLen, r),
   fun r => do let (k, r) ← decEnum MemScalar.ofN r; some (.bytesGet k, r),
   fun r => do let (k, r) ← decEnum MemScalar.ofN r; some (.bytesSet k, r),
   fun r => some (.bytesSlice, r),
   fun r => some (.bytesConcat, r),
   fun r => do
     let (id, r) ← decStr r
     let (ps, r) ← decList decTy r
     let (t, r) ← decTy r
     some (.callForeign id ps t, r)] ++ arrDecoders ++ [fun r => some (.strLt, r),
     fun r => some (.strByteLen, r), fun r => some (.strByteAt, r),
     fun r => some (.strOfBytes, r), fun r => some (.strSlice, r),
     fun r => some (.charOfU32, r), fun r => some (.charToU32, r),
     fun r => do let (c, r) ← decEnum NumCmp.ofN r; some (.charCmp c, r)]

def decPrim : Dec Prim := fun bs => do
  let (n, r) ← decNat bs
  if n < 27 then do let p ← primOfNat? n; some (p, r)
  else match primDecoders[n - 27]? with
    | some d => d r
    | none => none

@[simp] theorem decPrim_enc (p : Prim) (rest : Bytes) :
    decPrim (encPrim p ++ rest) = some (p, rest) := by
  cases p <;> simp [encPrim, decPrim, primToNat, encPrimFields, primOfNat?, fieldlessPrims, primDecoders, arrDecoders,
    decNat_enc]

@[simp] theorem rt_prim : RT encPrim decPrim := decPrim_enc

/-! ### Expressions -/

def encExpr : Expr → Bytes
  | .var i => encNat 0 ++ encNat i
  | .lit l => encNat 1 ++ encLit l
  | .fn d e c b => encNat 2 ++ encTy d ++ encList encStr e ++ encTy c ++ encExpr b
  | .app f a => encNat 3 ++ encExpr f ++ encExpr a
  | .letE v b => encNat 4 ++ encExpr v ++ encExpr b
  | .ref d ts => encNat 5 ++ encStr d ++ encList encTy ts
  | .con t ts k as =>
    encNat 6 ++ encStr t ++ encList encTy ts ++ encNat k ++ encNat as.length ++ as.flatMap encExpr
  | .case s as => encNat 7 ++ encExpr s ++ encNat as.length ++ as.flatMap encExpr
  | .prim p as => encNat 8 ++ encPrim p ++ encNat as.length ++ as.flatMap encExpr
  | .ite c t e => encNat 9 ++ encExpr c ++ encExpr t ++ encExpr e
  | .perform o a => encNat 10 ++ encStr o ++ encExpr a
  | .fail t m => encNat 11 ++ encTy t ++ encStr m

theorem encExpr_con (t : TypeId) (ts : List Ty) (k : Nat) (as : List Expr) :
    encExpr (.con t ts k as) = encNat 6 ++ encStr t ++ encList encTy ts ++ encNat k ++ encList encExpr as := by
  simp [encExpr, encList, List.append_assoc]
theorem encExpr_case (s : Expr) (as : List Expr) :
    encExpr (.case s as) = encNat 7 ++ encExpr s ++ encList encExpr as := by
  simp [encExpr, encList, List.append_assoc]
theorem encExpr_prim (p : Prim) (as : List Expr) :
    encExpr (.prim p as) = encNat 8 ++ encPrim p ++ encList encExpr as := by
  simp [encExpr, encList, List.append_assoc]

def decExprF : Nat → Dec Expr
  | 0, _ => none
  | f + 1, bs => do
    let (t, r) ← decNat bs
    match t with
    | 0 => do let (i, r) ← decNat r; some (.var i, r)
    | 1 => do let (l, r) ← decLit r; some (.lit l, r)
    | 2 => do
        let (d, r) ← decTy r
        let (e, r) ← decList decStr r
        let (c, r) ← decTy r
        let (b, r) ← decExprF f r
        some (.fn d e c b, r)
    | 3 => do
        let (a, r) ← decExprF f r
        let (b, r) ← decExprF f r
        some (.app a b, r)
    | 4 => do
        let (a, r) ← decExprF f r
        let (b, r) ← decExprF f r
        some (.letE a b, r)
    | 5 => do
        let (d, r) ← decStr r
        let (ts, r) ← decList decTy r
        some (.ref d ts, r)
    | 6 => do
        let (n, r) ← decStr r
        let (ts, r) ← decList decTy r
        let (k, r) ← decNat r
        let (as, r) ← decList (decExprF f) r
        some (.con n ts k as, r)
    | 7 => do
        let (s, r) ← decExprF f r
        let (as, r) ← decList (decExprF f) r
        some (.case s as, r)
    | 8 => do
        let (p, r) ← decPrim r
        let (as, r) ← decList (decExprF f) r
        some (.prim p as, r)
    | 9 => do
        let (c, r) ← decExprF f r
        let (a, r) ← decExprF f r
        let (b, r) ← decExprF f r
        some (.ite c a b, r)
    | 10 => do
        let (o, r) ← decStr r
        let (a, r) ← decExprF f r
        some (.perform o a, r)
    | 11 => do
        let (t, r) ← decTy r
        let (m, r) ← decStr r
        some (.fail t m, r)
    | _ => none

def decExpr : Dec Expr := fun bs => decExprF bs.length bs

theorem encExpr_length_pos (e : Expr) : 1 ≤ (encExpr e).length := by
  cases e <;> simp only [encExpr, List.length_append] <;> lenpos

theorem decExprF_enc : ∀ (f : Nat) (e : Expr) (rest : Bytes), (encExpr e).length ≤ f →
    decExprF f (encExpr e ++ rest) = some (e, rest) := by
  intro f
  induction f with
  | zero =>
    intro e rest h
    have := encExpr_length_pos e
    omega
  | succ f ih =>
    intro e rest h
    cases e with
    | var i => simp [encExpr, decExprF, List.append_assoc]
    | lit l => simp [encExpr, decExprF, List.append_assoc]
    | fn d e c b =>
      simp only [encExpr, List.length_append, encList_length] at h
      have hp := encNat_length_pos 2
      have hb : (encExpr b).length ≤ f := by omega
      simp [encExpr, decExprF, List.append_assoc, ih b rest hb]
    | app a b =>
      simp only [encExpr, List.length_append] at h
      have hp := encNat_length_pos 3
      have hb : (encExpr b).length ≤ f := by omega
      have ha : (encExpr a).length ≤ f := by omega
      simp [encExpr, decExprF, List.append_assoc, ih a (encExpr b ++ rest) ha, ih b rest hb]
    | letE a b =>
      simp only [encExpr, List.length_append] at h
      have hp := encNat_length_pos 4
      have hb : (encExpr b).length ≤ f := by omega
      have ha : (encExpr a).length ≤ f := by omega
      simp [encExpr, decExprF, List.append_assoc, ih a (encExpr b ++ rest) ha, ih b rest hb]
    | ref d ts => simp [encExpr, decExprF, List.append_assoc]
    | con t ts k as =>
      rw [encExpr_con] at h
      simp only [List.length_append, encList_length] at h
      have hp := encNat_length_pos 6
      have hm : ∀ x ∈ as, ∀ rest, decExprF f (encExpr x ++ rest) = some (x, rest) := by
        intro x hx r
        have := len_le_flatMap encExpr hx
        exact ih x r (by omega)
      simp [encExpr_con, decExprF, List.append_assoc, decList_enc_mem encExpr (decExprF f) as hm]
    | case s as =>
      rw [encExpr_case] at h
      simp only [List.length_append, encList_length] at h
      have hp := encNat_length_pos 7
      have hm : ∀ x ∈ as, ∀ rest, decExprF f (encExpr x ++ rest) = some (x, rest) := by
        intro x hx r
        have := len_le_flatMap encExpr hx
        exact ih x r (by omega)
      have hs : (encExpr s).length ≤ f := by omega
      simp [encExpr_case, decExprF, List.append_assoc, decList_enc_mem encExpr (decExprF f) as hm,
        ih s (encList encExpr as ++ rest) hs]
    | prim p as =>
      rw [encExpr_prim] at h
      simp only [List.length_append, encList_length] at h
      have hp := encNat_length_pos 8
      have hm : ∀ x ∈ as, ∀ rest, decExprF f (encExpr x ++ rest) = some (x, rest) := by
        intro x hx r
        have := len_le_flatMap encExpr hx
        exact ih x r (by omega)
      simp [encExpr_prim, decExprF, List.append_assoc, decList_enc_mem encExpr (decExprF f) as hm]
    | ite c a b =>
      simp only [encExpr, List.length_append] at h
      have hp := encNat_length_pos 9
      have hc : (encExpr c).length ≤ f := by omega
      have ha : (encExpr a).length ≤ f := by omega
      have hb : (encExpr b).length ≤ f := by omega
      simp [encExpr, decExprF, List.append_assoc, ih c (encExpr a ++ (encExpr b ++ rest)) hc,
        ih a (encExpr b ++ rest) ha, ih b rest hb]
    | perform o a =>
      simp only [encExpr, List.length_append] at h
      have hp := encNat_length_pos 10
      have ha : (encExpr a).length ≤ f := by omega
      simp [encExpr, decExprF, List.append_assoc, ih a rest ha]
    | fail t m => simp [encExpr, decExprF, List.append_assoc]

@[simp] theorem decExpr_enc (e : Expr) (rest : Bytes) :
    decExpr (encExpr e ++ rest) = some (e, rest) := by
  unfold decExpr
  apply decExprF_enc
  simp [List.length_append]

@[simp] theorem rt_expr : RT encExpr decExpr := decExpr_enc

/-! ### Declarations -/

def encCtor (c : CtorDecl) : Bytes := encStr c.name ++ encList encTy c.fields
def decCtor : Dec CtorDecl := fun bs => do
  let (n, r) ← decStr bs
  let (fs, r) ← decList decTy r
  some (⟨n, fs⟩, r)
@[simp] theorem decCtor_enc (c : CtorDecl) (rest : Bytes) :
    decCtor (encCtor c ++ rest) = some (c, rest) := by
  cases c; simp [encCtor, decCtor, List.append_assoc]
@[simp] theorem rt_ctor : RT encCtor decCtor := decCtor_enc

def encTypeDecl (d : TypeDecl) : Bytes := encNat d.arity ++ encList encCtor d.ctors
def decTypeDecl : Dec TypeDecl := fun bs => do
  let (a, r) ← decNat bs
  let (cs, r) ← decList decCtor r
  some (⟨a, cs⟩, r)
@[simp] theorem decTypeDecl_enc (d : TypeDecl) (rest : Bytes) :
    decTypeDecl (encTypeDecl d ++ rest) = some (d, rest) := by
  cases d; simp [encTypeDecl, decTypeDecl, List.append_assoc]
@[simp] theorem rt_typeDecl : RT encTypeDecl decTypeDecl := decTypeDecl_enc

def encEffDecl (d : EffDecl) : Bytes := encTy d.arg ++ encTy d.res
def decEffDecl : Dec EffDecl := fun bs => do
  let (a, r) ← decTy bs
  let (b, r) ← decTy r
  some (⟨a, b⟩, r)
@[simp] theorem decEffDecl_enc (d : EffDecl) (rest : Bytes) :
    decEffDecl (encEffDecl d ++ rest) = some (d, rest) := by
  cases d; simp [encEffDecl, decEffDecl, List.append_assoc]
@[simp] theorem rt_effDecl : RT encEffDecl decEffDecl := decEffDecl_enc

def encDefDecl (d : DefDecl) : Bytes := encNat d.params ++ encTy d.ty ++ encExpr d.body
def decDefDecl : Dec DefDecl := fun bs => do
  let (p, r) ← decNat bs
  let (t, r) ← decTy r
  let (b, r) ← decExpr r
  some (⟨p, t, b⟩, r)
@[simp] theorem decDefDecl_enc (d : DefDecl) (rest : Bytes) :
    decDefDecl (encDefDecl d ++ rest) = some (d, rest) := by
  cases d; simp [encDefDecl, decDefDecl, List.append_assoc]
@[simp] theorem rt_defDecl : RT encDefDecl decDefDecl := decDefDecl_enc

def encTransition (d : TransitionDecl) : Bytes :=
  encStr d.name ++ encTy d.param ++ encList encStr d.eff ++ encExpr d.guard ++ encExpr d.update
def decTransition : Dec TransitionDecl := fun bs => do
  let (n, r) ← decStr bs
  let (p, r) ← decTy r
  let (e, r) ← decList decStr r
  let (g, r) ← decExpr r
  let (u, r) ← decExpr r
  some (⟨n, p, e, g, u⟩, r)
@[simp] theorem decTransition_enc (d : TransitionDecl) (rest : Bytes) :
    decTransition (encTransition d ++ rest) = some (d, rest) := by
  cases d; simp [encTransition, decTransition, List.append_assoc]
@[simp] theorem rt_transition : RT encTransition decTransition := decTransition_enc

def encMachine (m : MachineDecl) : Bytes :=
  encTy m.state ++ encExpr m.init ++ encList encTransition m.transitions ++ encList encExpr m.invariants
def decMachine : Dec MachineDecl := fun bs => do
  let (s, r) ← decTy bs
  let (i, r) ← decExpr r
  let (ts, r) ← decList decTransition r
  let (inv, r) ← decList decExpr r
  some (⟨s, i, ts, inv⟩, r)
@[simp] theorem decMachine_enc (m : MachineDecl) (rest : Bytes) :
    decMachine (encMachine m ++ rest) = some (m, rest) := by
  cases m; simp [encMachine, decMachine, List.append_assoc]
@[simp] theorem rt_machine : RT encMachine decMachine := decMachine_enc

/-! ### Propositions -/

def encProp : PropExpr → Bytes
  | .holds e => encNat 0 ++ encExpr e
  | .all t b => encNat 1 ++ encTy t ++ encProp b
  | .obsEq a b => encNat 2 ++ encExpr a ++ encExpr b
  | .imp a b => encNat 3 ++ encProp a ++ encProp b
  | .and a b => encNat 4 ++ encProp a ++ encProp b

def decPropF : Nat → Dec PropExpr
  | 0, _ => none
  | f + 1, bs => do
    let (t, r) ← decNat bs
    match t with
    | 0 => do let (e, r) ← decExpr r; some (.holds e, r)
    | 1 => do
        let (ty, r) ← decTy r
        let (b, r) ← decPropF f r
        some (.all ty b, r)
    | 2 => do
        let (a, r) ← decExpr r
        let (b, r) ← decExpr r
        some (.obsEq a b, r)
    | 3 => do
        let (a, r) ← decPropF f r
        let (b, r) ← decPropF f r
        some (.imp a b, r)
    | 4 => do
        let (a, r) ← decPropF f r
        let (b, r) ← decPropF f r
        some (.and a b, r)
    | _ => none

def decProp : Dec PropExpr := fun bs => decPropF bs.length bs

theorem encProp_length_pos (p : PropExpr) : 1 ≤ (encProp p).length := by
  cases p <;> simp only [encProp, List.length_append] <;> lenpos

theorem decPropF_enc : ∀ (f : Nat) (p : PropExpr) (rest : Bytes), (encProp p).length ≤ f →
    decPropF f (encProp p ++ rest) = some (p, rest) := by
  intro f
  induction f with
  | zero =>
    intro p rest h
    have := encProp_length_pos p
    omega
  | succ f ih =>
    intro p rest h
    cases p with
    | holds e => simp [encProp, decPropF, List.append_assoc]
    | all t b =>
      simp only [encProp, List.length_append] at h
      have hp := encNat_length_pos 1
      have hb : (encProp b).length ≤ f := by omega
      simp [encProp, decPropF, List.append_assoc, ih b rest hb]
    | obsEq a b => simp [encProp, decPropF, List.append_assoc]
    | imp a b =>
      simp only [encProp, List.length_append] at h
      have hp := encNat_length_pos 3
      have hb : (encProp b).length ≤ f := by omega
      have ha : (encProp a).length ≤ f := by omega
      simp [encProp, decPropF, List.append_assoc, ih a (encProp b ++ rest) ha, ih b rest hb]
    | and a b =>
      simp only [encProp, List.length_append] at h
      have hp := encNat_length_pos 4
      have hb : (encProp b).length ≤ f := by omega
      have ha : (encProp a).length ≤ f := by omega
      simp [encProp, decPropF, List.append_assoc, ih a (encProp b ++ rest) ha, ih b rest hb]

@[simp] theorem decProp_enc (p : PropExpr) (rest : Bytes) :
    decProp (encProp p ++ rest) = some (p, rest) := by
  unfold decProp
  apply decPropF_enc
  simp [List.length_append]

@[simp] theorem rt_prop : RT encProp decProp := decProp_enc

def encRole : PropRole → Bytes
  | .contract => encNat 0
  | .invariant m => encNat 1 ++ encStr m
  | .property => encNat 2

def decRole : Dec PropRole := fun bs => do
  let (t, r) ← decNat bs
  match t with
  | 0 => some (.contract, r)
  | 1 => do let (m, r) ← decStr r; some (.invariant m, r)
  | 2 => some (.property, r)
  | _ => none

@[simp] theorem decRole_enc (x : PropRole) (rest : Bytes) :
    decRole (encRole x ++ rest) = some (x, rest) := by
  cases x <;> simp [encRole, decRole, List.append_assoc]
@[simp] theorem rt_role : RT encRole decRole := decRole_enc

def encPropDecl (d : PropDecl) : Bytes := encRole d.role ++ encProp d.stmt
def decPropDecl : Dec PropDecl := fun bs => do
  let (ro, r) ← decRole bs
  let (s, r) ← decProp r
  some (⟨ro, s⟩, r)
@[simp] theorem decPropDecl_enc (d : PropDecl) (rest : Bytes) :
    decPropDecl (encPropDecl d ++ rest) = some (d, rest) := by
  cases d; simp [encPropDecl, decPropDecl, List.append_assoc]
@[simp] theorem rt_propDecl : RT encPropDecl decPropDecl := decPropDecl_enc

def vstatusToNat : VStatus → Nat
  | .proven => 0 | .disproven => 1 | .runtimeEnforced => 2
  | .boundedVerified => 3 | .assumed => 4 | .unresolved => 5
def vstatusOfNat? : Nat → Option VStatus
  | 0 => some .proven | 1 => some .disproven | 2 => some .runtimeEnforced
  | 3 => some .boundedVerified | 4 => some .assumed | 5 => some .unresolved | _ => none
theorem vstatusOfNat?_toNat (x : VStatus) : vstatusOfNat? (vstatusToNat x) = some x := by
  cases x <;> rfl

def encVStatus (x : VStatus) : Bytes := encNat (vstatusToNat x)
def decVStatus : Dec VStatus := fun bs => do
  let (n, r) ← decNat bs
  let x ← vstatusOfNat? n
  some (x, r)
@[simp] theorem decVStatus_enc (x : VStatus) (rest : Bytes) :
    decVStatus (encVStatus x ++ rest) = some (x, rest) := by
  simp [encVStatus, decVStatus, vstatusOfNat?_toNat]
@[simp] theorem rt_vstatus : RT encVStatus decVStatus := decVStatus_enc

/-- One rewrite-certificate step: rule name, then the position path. -/
def encRwStep (s : String × List Nat) : Bytes := encStr s.1 ++ encList encNat s.2
def decRwStep : Dec (String × List Nat) := fun bs => do
  let (n, r) ← decStr bs
  let (p, r) ← decList decNat r
  some ((n, p), r)
@[simp] theorem decRwStep_enc (s : String × List Nat) (rest : Bytes) :
    decRwStep (encRwStep s ++ rest) = some (s, rest) := by
  cases s; simp [encRwStep, decRwStep, List.append_assoc]
@[simp] theorem rt_rwStep : RT encRwStep decRwStep := decRwStep_enc

def encEvidence : Evidence → Bytes
  | .decide fuel => encNat 0 ++ encNat fuel
  | .bounded inputs fuel => encNat 1 ++ encList (encList encLit) inputs ++ encNat fuel
  | .leanTerm t => encNat 2 ++ encStr t
  | .assume r => encNat 3 ++ encStr r
  | .rewrite steps => encNat 4 ++ encList encRwStep steps

def decEvidence : Dec Evidence := fun bs => do
  let (t, r) ← decNat bs
  match t with
  | 0 => do let (n, r) ← decNat r; some (.decide n, r)
  | 1 => do
      let (i, r) ← decList (decList decLit) r
      let (n, r) ← decNat r
      some (.bounded i n, r)
  | 2 => do let (s, r) ← decStr r; some (.leanTerm s, r)
  | 3 => do let (s, r) ← decStr r; some (.assume s, r)
  | 4 => do let (st, r) ← decList decRwStep r; some (.rewrite st, r)
  | _ => none

@[simp] theorem decEvidence_enc (x : Evidence) (rest : Bytes) :
    decEvidence (encEvidence x ++ rest) = some (x, rest) := by
  cases x <;> simp [encEvidence, decEvidence, List.append_assoc]
@[simp] theorem rt_evidence : RT encEvidence decEvidence := decEvidence_enc

def encEvidenceDecl (d : EvidenceDecl) : Bytes := encStr d.prop ++ encEvidence d.evidence
def decEvidenceDecl : Dec EvidenceDecl := fun bs => do
  let (p, r) ← decStr bs
  let (e, r) ← decEvidence r
  some (⟨p, e⟩, r)
@[simp] theorem decEvidenceDecl_enc (d : EvidenceDecl) (rest : Bytes) :
    decEvidenceDecl (encEvidenceDecl d ++ rest) = some (d, rest) := by
  cases d; simp [encEvidenceDecl, decEvidenceDecl, List.append_assoc]
@[simp] theorem rt_evidenceDecl : RT encEvidenceDecl decEvidenceDecl := decEvidenceDecl_enc

/-! ### Resources -/

def encBound : ResourceBound → Bytes
  | .steps n => encNat 0 ++ encNat n
  | .allocations n => encNat 1 ++ encNat n
  | .stackDepth n => encNat 2 ++ encNat n
  | .effectCalls op n => encNat 3 ++ encStr op ++ encNat n

def decBound : Dec ResourceBound := fun bs => do
  let (t, r) ← decNat bs
  match t with
  | 0 => do let (n, r) ← decNat r; some (.steps n, r)
  | 1 => do let (n, r) ← decNat r; some (.allocations n, r)
  | 2 => do let (n, r) ← decNat r; some (.stackDepth n, r)
  | 3 => do
      let (op, r) ← decStr r
      let (n, r) ← decNat r
      some (.effectCalls op n, r)
  | _ => none

@[simp] theorem decBound_enc (x : ResourceBound) (rest : Bytes) :
    decBound (encBound x ++ rest) = some (x, rest) := by
  cases x <;> simp [encBound, decBound, List.append_assoc]
@[simp] theorem rt_bound : RT encBound decBound := decBound_enc

def basisToNat : ResourceBasis → Nat
  | .proven => 0 | .analytical => 1 | .simulated => 2 | .measured => 3 | .assumed => 4
def basisOfNat? : Nat → Option ResourceBasis
  | 0 => some .proven | 1 => some .analytical | 2 => some .simulated
  | 3 => some .measured | 4 => some .assumed | _ => none
theorem basisOfNat?_toNat (x : ResourceBasis) : basisOfNat? (basisToNat x) = some x := by
  cases x <;> rfl

def encBasis (x : ResourceBasis) : Bytes := encNat (basisToNat x)
def decBasis : Dec ResourceBasis := fun bs => do
  let (n, r) ← decNat bs
  let x ← basisOfNat? n
  some (x, r)
@[simp] theorem decBasis_enc (x : ResourceBasis) (rest : Bytes) :
    decBasis (encBasis x ++ rest) = some (x, rest) := by
  simp [encBasis, decBasis, basisOfNat?_toNat]
@[simp] theorem rt_basis : RT encBasis decBasis := decBasis_enc

def encResourceDecl (d : ResourceDecl) : Bytes := encStr d.target ++ encBound d.bound ++ encBasis d.basis
def decResourceDecl : Dec ResourceDecl := fun bs => do
  let (t, r) ← decStr bs
  let (b, r) ← decBound r
  let (ba, r) ← decBasis r
  some (⟨t, b, ba⟩, r)
@[simp] theorem decResourceDecl_enc (d : ResourceDecl) (rest : Bytes) :
    decResourceDecl (encResourceDecl d ++ rest) = some (d, rest) := by
  cases d; simp [encResourceDecl, decResourceDecl, List.append_assoc]
@[simp] theorem rt_resourceDecl : RT encResourceDecl decResourceDecl := decResourceDecl_enc

def encForeignDecl (d : ForeignDecl) : Bytes :=
  encList encTy d.params ++ encTy d.res ++ encStr d.symbol ++ encStr d.trust
def decForeignDecl : Dec ForeignDecl := fun bs => do
  let (ps, r) ← decList decTy bs
  let (t, r) ← decTy r
  let (s, r) ← decStr r
  let (n, r) ← decStr r
  some (⟨ps, t, s, n⟩, r)
@[simp] theorem decForeignDecl_enc (d : ForeignDecl) (rest : Bytes) :
    decForeignDecl (encForeignDecl d ++ rest) = some (d, rest) := by
  cases d; simp [encForeignDecl, decForeignDecl, List.append_assoc]
@[simp] theorem rt_foreignDecl : RT encForeignDecl decForeignDecl := decForeignDecl_enc

/-! ### Tool declarations -/

def charsetToNat : ArgCharset → Nat
  | .digits => 0 | .alnum => 1 | .ident => 2 | .dashed => 3 | .any => 4
def charsetOfNat? : Nat → Option ArgCharset
  | 0 => some .digits | 1 => some .alnum | 2 => some .ident | 3 => some .dashed | 4 => some .any
  | _ => none
theorem charsetOfNat?_toNat (x : ArgCharset) : charsetOfNat? (charsetToNat x) = some x := by
  cases x <;> rfl
def encCharset (x : ArgCharset) : Bytes := encNat (charsetToNat x)
def decCharset : Dec ArgCharset := fun bs => do
  let (n, r) ← decNat bs
  let x ← charsetOfNat? n
  some (x, r)
@[simp] theorem decCharset_enc (x : ArgCharset) (rest : Bytes) :
    decCharset (encCharset x ++ rest) = some (x, rest) := by
  simp [encCharset, decCharset, charsetOfNat?_toNat]
@[simp] theorem rt_charset : RT encCharset decCharset := decCharset_enc

def encPiece : ArgPiece → Bytes
  | .lit s => encNat 0 ++ encStr s
  | .inPath => encNat 1
  | .outPath => encNat 2
  | .str cs n => encNat 3 ++ encCharset cs ++ encNat n
def decPiece : Dec ArgPiece := fun bs => do
  let (t, r) ← decNat bs
  match t with
  | 0 => do let (s, r) ← decStr r; some (.lit s, r)
  | 1 => some (.inPath, r)
  | 2 => some (.outPath, r)
  | 3 => do
      let (cs, r) ← decCharset r
      let (n, r) ← decNat r
      some (.str cs n, r)
  | _ => none
@[simp] theorem decPiece_enc (x : ArgPiece) (rest : Bytes) :
    decPiece (encPiece x ++ rest) = some (x, rest) := by
  cases x <;> simp [encPiece, decPiece, List.append_assoc]
@[simp] theorem rt_piece : RT encPiece decPiece := decPiece_enc

def encPair (p : String × String) : Bytes := encStr p.1 ++ encStr p.2
def decPair : Dec (String × String) := fun bs => do
  let (a, r) ← decStr bs
  let (b, r) ← decStr r
  some ((a, b), r)
@[simp] theorem decPair_enc (p : String × String) (rest : Bytes) :
    decPair (encPair p ++ rest) = some (p, rest) := by
  cases p; simp [encPair, decPair, List.append_assoc]
@[simp] theorem rt_pair : RT encPair decPair := decPair_enc

def encLimits (l : ToolLimits) : Bytes :=
  encNat l.memoryMb ++ encNat l.cpuMs ++ encNat l.wallMs ++ encNat l.maxOutputBytes
def decLimits : Dec ToolLimits := fun bs => do
  let (a, r) ← decNat bs
  let (b, r) ← decNat r
  let (c, r) ← decNat r
  let (d, r) ← decNat r
  some (⟨a, b, c, d⟩, r)
@[simp] theorem decLimits_enc (l : ToolLimits) (rest : Bytes) :
    decLimits (encLimits l ++ rest) = some (l, rest) := by
  cases l; simp [encLimits, decLimits, List.append_assoc]
@[simp] theorem rt_limits : RT encLimits decLimits := decLimits_enc

def encToolTier : ToolTier → Bytes
  | .appContainer => encNat 0
  | .container img dg => encNat 1 ++ encStr img ++ encStr dg
def decToolTier : Dec ToolTier := fun bs => do
  let (t, r) ← decNat bs
  match t with
  | 0 => some (.appContainer, r)
  | 1 => do
      let (img, r) ← decStr r
      let (dg, r) ← decStr r
      some (.container img dg, r)
  | _ => none
@[simp] theorem decToolTier_enc (x : ToolTier) (rest : Bytes) :
    decToolTier (encToolTier x ++ rest) = some (x, rest) := by
  cases x <;> simp [encToolTier, decToolTier, List.append_assoc]
@[simp] theorem rt_toolTier : RT encToolTier decToolTier := decToolTier_enc
def encTreeFile (f : TreeFile) : Bytes := encStr f.path ++ encNat f.size ++ encStr f.sha256
def decTreeFile : Dec TreeFile := fun bs => do
  let (p, r) ← decStr bs
  let (n, r) ← decNat r
  let (h, r) ← decStr r
  some (⟨p, n, h⟩, r)
@[simp] theorem decTreeFile_enc (f : TreeFile) (rest : Bytes) :
    decTreeFile (encTreeFile f ++ rest) = some (f, rest) := by
  cases f; simp [encTreeFile, decTreeFile, List.append_assoc]
@[simp] theorem rt_treeFile : RT encTreeFile decTreeFile := decTreeFile_enc

def encOptTree : Option ToolTree → Bytes
  | none => encNat 0
  | some t => encNat 1 ++ encStr t.exe ++ encList encTreeFile t.files ++ encList encPair t.sources ++
      encNat (if t.execWork then 1 else 0)
def decOptTree : Dec (Option ToolTree) := fun bs => do
  let (t, r) ← decNat bs
  match t with
  | 0 => some (none, r)
  | 1 => do
      let (e, r) ← decStr r
      let (fs, r) ← decList decTreeFile r
      let (srcs, r) ← decList decPair r
      let (x, r) ← decNat r
      match x with
      | 0 => some (some ⟨e, fs, srcs, false⟩, r)
      | 1 => some (some ⟨e, fs, srcs, true⟩, r)
      | _ => none
  | _ => none
@[simp] theorem decOptTree_enc (x : Option ToolTree) (rest : Bytes) :
    decOptTree (encOptTree x ++ rest) = some (x, rest) := by
  cases x with
  | none => simp [encOptTree, decOptTree]
  | some t =>
    obtain ⟨e, fs, srcs, x⟩ := t
    cases x <;> simp [encOptTree, decOptTree, List.append_assoc]
@[simp] theorem rt_optTree : RT encOptTree decOptTree := decOptTree_enc

def encToolDecl (d : ToolDecl) : Bytes :=
  encStr d.name ++ encStr d.sha256 ++ encList encStr d.paths ++ encList (encList encPiece) d.args ++
  encList encStr d.inputs ++ encList encStr d.outputs ++ encList encPair d.env ++
  encList encStr d.readRoots ++ encList encPair d.staged ++ encLimits d.limits ++
  encNat d.maxProcs ++ encList encPair d.children ++ encToolTier d.tier ++ encOptTree d.tree
def decToolDecl : Dec ToolDecl := fun bs => do
  let (name, r) ← decStr bs
  let (sha, r) ← decStr r
  let (paths, r) ← decList decStr r
  let (args, r) ← decList (decList decPiece) r
  let (ins, r) ← decList decStr r
  let (outs, r) ← decList decStr r
  let (env, r) ← decList decPair r
  let (roots, r) ← decList decStr r
  let (stg, r) ← decList decPair r
  let (lim, r) ← decLimits r
  let (mp, r) ← decNat r
  let (kids, r) ← decList decPair r
  let (tier, r) ← decToolTier r
  let (tree, r) ← decOptTree r
  some (⟨name, sha, paths, args, ins, outs, env, roots, stg, lim, mp, kids, tier, tree⟩, r)
@[simp] theorem decToolDecl_enc (d : ToolDecl) (rest : Bytes) :
    decToolDecl (encToolDecl d ++ rest) = some (d, rest) := by
  cases d; simp [encToolDecl, decToolDecl, List.append_assoc]
@[simp] theorem rt_toolDecl : RT encToolDecl decToolDecl := decToolDecl_enc

/-! ### Primitive declarations -/

def encFastImpl : FastImpl → Bytes
  | .prim p => encNat 0 ++ encPrim p
  | .foreign id => encNat 1 ++ encStr id
  | .intrinsic n => encNat 2 ++ encStr n
def decFastImpl : Dec FastImpl := fun bs => do
  let (t, r) ← decNat bs
  match t with
  | 0 => do let (p, r) ← decPrim r; some (.prim p, r)
  | 1 => do let (i, r) ← decStr r; some (.foreign i, r)
  | 2 => do let (n, r) ← decStr r; some (.intrinsic n, r)
  | _ => none
@[simp] theorem decFastImpl_enc (x : FastImpl) (rest : Bytes) :
    decFastImpl (encFastImpl x ++ rest) = some (x, rest) := by
  cases x <;> simp [encFastImpl, decFastImpl, List.append_assoc]
@[simp] theorem rt_fastImpl : RT encFastImpl decFastImpl := decFastImpl_enc

def encOptFast : Option FastImpl → Bytes
  | none => encNat 0
  | some f => encNat 1 ++ encFastImpl f
def decOptFast : Dec (Option FastImpl) := fun bs => do
  let (t, r) ← decNat bs
  match t with
  | 0 => some (none, r)
  | 1 => do let (f, r) ← decFastImpl r; some (some f, r)
  | _ => none
@[simp] theorem decOptFast_enc (x : Option FastImpl) (rest : Bytes) :
    decOptFast (encOptFast x ++ rest) = some (x, rest) := by
  cases x <;> simp [encOptFast, decOptFast, List.append_assoc]

def encAgreement (a : PrimAgreement) : Bytes :=
  encVStatus a.status ++ encEvidence a.evidence ++ encList encPair a.binders ++ encStr a.fast ++ encStr a.reference
def decAgreement : Dec PrimAgreement := fun bs => do
  let (st, r) ← decVStatus bs
  let (ev, r) ← decEvidence r
  let (bs', r) ← decList decPair r
  let (f, r) ← decStr r
  let (rf, r) ← decStr r
  some (⟨st, ev, bs', f, rf⟩, r)
@[simp] theorem decAgreement_enc (a : PrimAgreement) (rest : Bytes) :
    decAgreement (encAgreement a ++ rest) = some (a, rest) := by
  cases a; simp [encAgreement, decAgreement, List.append_assoc]

def encOptAgreement : Option PrimAgreement → Bytes
  | none => encNat 0
  | some a => encNat 1 ++ encAgreement a
def decOptAgreement : Dec (Option PrimAgreement) := fun bs => do
  let (t, r) ← decNat bs
  match t with
  | 0 => some (none, r)
  | 1 => do let (a, r) ← decAgreement r; some (some a, r)
  | _ => none
@[simp] theorem decOptAgreement_enc (x : Option PrimAgreement) (rest : Bytes) :
    decOptAgreement (encOptAgreement x ++ rest) = some (x, rest) := by
  cases x <;> simp [encOptAgreement, decOptAgreement, List.append_assoc]

def encPrimitiveDecl (d : PrimitiveDecl) : Bytes :=
  encDefDecl d.ref ++ encOptFast d.fast ++ encOptAgreement d.agreement
def decPrimitiveDecl : Dec PrimitiveDecl := fun bs => do
  let (rf, r) ← decDefDecl bs
  let (f, r) ← decOptFast r
  let (a, r) ← decOptAgreement r
  some (⟨rf, f, a⟩, r)
@[simp] theorem decPrimitiveDecl_enc (d : PrimitiveDecl) (rest : Bytes) :
    decPrimitiveDecl (encPrimitiveDecl d ++ rest) = some (d, rest) := by
  cases d; simp [encPrimitiveDecl, decPrimitiveDecl, List.append_assoc]
@[simp] theorem rt_primitiveDecl : RT encPrimitiveDecl decPrimitiveDecl := decPrimitiveDecl_enc

/-! ### Command schemas -/

def encFieldTy : FieldTy → Bytes
  | .int => encNat 0 | .str => encNat 1 | .path => encNat 2
def decFieldTy : Dec FieldTy := fun bs => do
  let (n, r) ← decNat bs
  match n with
  | 0 => some (.int, r) | 1 => some (.str, r) | 2 => some (.path, r) | _ => none
@[simp] theorem decFieldTy_enc (x : FieldTy) (rest : Bytes) :
    decFieldTy (encFieldTy x ++ rest) = some (x, rest) := by
  cases x <;> simp [encFieldTy, decFieldTy]
@[simp] theorem rt_fieldTy : RT encFieldTy decFieldTy := decFieldTy_enc

def encCmdField (f : CmdField) : Bytes := encStr f.name ++ encFieldTy f.ty
def decCmdField : Dec CmdField := fun bs => do
  let (n, r) ← decStr bs
  let (t, r) ← decFieldTy r
  some (⟨n, t⟩, r)
@[simp] theorem decCmdField_enc (f : CmdField) (rest : Bytes) :
    decCmdField (encCmdField f ++ rest) = some (f, rest) := by
  cases f; simp [encCmdField, decCmdField, List.append_assoc]
@[simp] theorem rt_cmdField : RT encCmdField decCmdField := decCmdField_enc

def encCmdDecl (c : CmdDecl) : Bytes := encStr c.name ++ encList encCmdField c.fields
def decCmdDecl : Dec CmdDecl := fun bs => do
  let (n, r) ← decStr bs
  let (fs, r) ← decList decCmdField r
  some (⟨n, fs⟩, r)
@[simp] theorem decCmdDecl_enc (c : CmdDecl) (rest : Bytes) :
    decCmdDecl (encCmdDecl c ++ rest) = some (c, rest) := by
  cases c; simp [encCmdDecl, decCmdDecl, List.append_assoc]
@[simp] theorem rt_cmdDecl : RT encCmdDecl decCmdDecl := decCmdDecl_enc

def encCmdSchemaDecl (d : CmdSchemaDecl) : Bytes := encList encCmdDecl d.commands
def decCmdSchemaDecl : Dec CmdSchemaDecl := fun bs => do
  let (cs, r) ← decList decCmdDecl bs
  some (⟨cs⟩, r)
@[simp] theorem decCmdSchemaDecl_enc (d : CmdSchemaDecl) (rest : Bytes) :
    decCmdSchemaDecl (encCmdSchemaDecl d ++ rest) = some (d, rest) := by
  cases d; simp [encCmdSchemaDecl, decCmdSchemaDecl]
@[simp] theorem rt_cmdSchemaDecl : RT encCmdSchemaDecl decCmdSchemaDecl := decCmdSchemaDecl_enc

/-! ### Ingested sources and censuses (WG-6539) -/

def encSourceDecl (d : SourceDecl) : Bytes :=
  encStr d.repo ++ encStr d.path ++ encStr d.mode ++ encStr d.gitBlob ++ encStr d.sha256 ++
    encList encU8 d.bytes
def decSourceDecl : Dec SourceDecl := fun bs => do
  let (repo, r) ← decStr bs
  let (path, r) ← decStr r
  let (mode, r) ← decStr r
  let (gitBlob, r) ← decStr r
  let (sha256, r) ← decStr r
  let (bytes, r) ← decList decU8 r
  some (⟨repo, path, mode, gitBlob, sha256, bytes⟩, r)
@[simp] theorem decSourceDecl_enc (d : SourceDecl) (rest : Bytes) :
    decSourceDecl (encSourceDecl d ++ rest) = some (d, rest) := by
  cases d; simp [encSourceDecl, decSourceDecl, List.append_assoc]
@[simp] theorem rt_sourceDecl : RT encSourceDecl decSourceDecl := decSourceDecl_enc

def encCensusEntry (e : CensusEntry) : Bytes :=
  encStr e.path ++ encStr e.source ++ encStr e.level ++ encStr e.reason
def decCensusEntry : Dec CensusEntry := fun bs => do
  let (path, r) ← decStr bs
  let (source, r) ← decStr r
  let (level, r) ← decStr r
  let (reason, r) ← decStr r
  some (⟨path, source, level, reason⟩, r)
@[simp] theorem decCensusEntry_enc (e : CensusEntry) (rest : Bytes) :
    decCensusEntry (encCensusEntry e ++ rest) = some (e, rest) := by
  cases e; simp [encCensusEntry, decCensusEntry, List.append_assoc]
@[simp] theorem rt_censusEntry : RT encCensusEntry decCensusEntry := decCensusEntry_enc

def encCensusDecl (d : CensusDecl) : Bytes :=
  encStr d.repo ++ encStr d.tree ++ encList encCensusEntry d.entries
def decCensusDecl : Dec CensusDecl := fun bs => do
  let (repo, r) ← decStr bs
  let (tree, r) ← decStr r
  let (entries, r) ← decList decCensusEntry r
  some (⟨repo, tree, entries⟩, r)
@[simp] theorem decCensusDecl_enc (d : CensusDecl) (rest : Bytes) :
    decCensusDecl (encCensusDecl d ++ rest) = some (d, rest) := by
  cases d; simp [encCensusDecl, decCensusDecl, List.append_assoc]
@[simp] theorem rt_censusDecl : RT encCensusDecl decCensusDecl := decCensusDecl_enc

/-! ### Objects and snapshots -/

def encObject : SemObject → Bytes
  | .type d => encNat 0 ++ encTypeDecl d
  | .effect d => encNat 1 ++ encEffDecl d
  | .defn d => encNat 2 ++ encDefDecl d
  | .machine m => encNat 3 ++ encMachine m
  | .prop p => encNat 4 ++ encPropDecl p
  | .evidence e => encNat 5 ++ encEvidenceDecl e
  | .resource r => encNat 6 ++ encResourceDecl r
  | .note t s => encNat 7 ++ encStr t ++ encStr s
  | .foreign d => encNat 8 ++ encForeignDecl d
  | .mir v b => encNat 9 ++ encNat v ++ encList encU8 b
  | .spirv b => encNat 10 ++ encList encU8 b
  | .tool d => encNat 11 ++ encToolDecl d
  | .primitive d => encNat 12 ++ encPrimitiveDecl d
  | .cmdschema d => encNat 13 ++ encCmdSchemaDecl d
  | .value d => encNat 14 ++ encTy d.ty ++ DataVal.encode d.val
  | .source d => encNat 15 ++ encSourceDecl d
  | .census d => encNat 16 ++ encCensusDecl d

def decObject : Dec SemObject := fun bs => do
  let (t, r) ← decNat bs
  match t with
  | 0 => do let (d, r) ← decTypeDecl r; some (.type d, r)
  | 1 => do let (d, r) ← decEffDecl r; some (.effect d, r)
  | 2 => do let (d, r) ← decDefDecl r; some (.defn d, r)
  | 3 => do let (d, r) ← decMachine r; some (.machine d, r)
  | 4 => do let (d, r) ← decPropDecl r; some (.prop d, r)
  | 5 => do let (d, r) ← decEvidenceDecl r; some (.evidence d, r)
  | 6 => do let (d, r) ← decResourceDecl r; some (.resource d, r)
  | 7 => do
      let (t, r) ← decStr r
      let (s, r) ← decStr r
      some (.note t s, r)
  | 8 => do let (d, r) ← decForeignDecl r; some (.foreign d, r)
  | 9 => do
      let (v, r) ← decNat r
      let (b, r) ← decList decU8 r
      some (.mir v b, r)
  | 10 => do let (b, r) ← decList decU8 r; some (.spirv b, r)
  | 11 => do let (d, r) ← decToolDecl r; some (.tool d, r)
  | 12 => do let (d, r) ← decPrimitiveDecl r; some (.primitive d, r)
  | 13 => do let (d, r) ← decCmdSchemaDecl r; some (.cmdschema d, r)
  | 14 => do
      let (ty, r) ← decTy r
      let (v, r) ← DataVal.dec r
      some (.value ⟨ty, v⟩, r)
  | 15 => do let (d, r) ← decSourceDecl r; some (.source d, r)
  | 16 => do let (d, r) ← decCensusDecl r; some (.census d, r)
  | _ => none

@[simp] theorem decObject_enc (x : SemObject) (rest : Bytes) :
    decObject (encObject x ++ rest) = some (x, rest) := by
  cases x <;> simp [encObject, decObject, List.append_assoc, DataVal.dec_encode]
@[simp] theorem rt_object : RT encObject decObject := decObject_enc

def encEntry (p : ObjId × SemObject) : Bytes := encStr p.1 ++ encObject p.2
def decEntry : Dec (ObjId × SemObject) := fun bs => do
  let (k, r) ← decStr bs
  let (o, r) ← decObject r
  some ((k, o), r)
@[simp] theorem decEntry_enc (p : ObjId × SemObject) (rest : Bytes) :
    decEntry (encEntry p ++ rest) = some (p, rest) := by
  cases p; simp [encEntry, decEntry, List.append_assoc]
@[simp] theorem rt_entry : RT encEntry decEntry := decEntry_enc

/-- Canonical encoding of a snapshot: its entries in stored order. -/
def encSnapshot (s : Snapshot) : Bytes := encList encEntry s.entries
def decSnapshot : Dec Snapshot := fun bs => do
  let (es, r) ← decList decEntry bs
  some (Snapshot.ofList es, r)
@[simp] theorem decSnapshot_enc (s : Snapshot) (rest : Bytes) :
    decSnapshot (encSnapshot s ++ rest) = some (s, rest) := by
  simp [encSnapshot, decSnapshot, Snapshot.ofList_entries_self]
@[simp] theorem rt_snapshot : RT encSnapshot decSnapshot := decSnapshot_enc

/-! ### Top level -/

/-- Decode a whole byte string as a snapshot; all input must be consumed. -/
def decodeSnapshot (bs : Bytes) : Option Snapshot := decodeAll decSnapshot bs
/-- Decode a whole byte string as a semantic object; all input must be consumed. -/
def decodeObject (bs : Bytes) : Option SemObject := decodeAll decObject bs

theorem decodeSnapshot_encSnapshot (s : Snapshot) : decodeSnapshot (encSnapshot s) = some s :=
  decodeAll_enc rt_snapshot s
theorem decodeObject_encObject (o : SemObject) : decodeObject (encObject o) = some o :=
  decodeAll_enc rt_object o

theorem encSnapshot_injective : Function.Injective encSnapshot := rt_snapshot.injective
theorem encObject_injective : Function.Injective encObject := rt_object.injective
theorem encExpr_injective : Function.Injective encExpr := rt_expr.injective
theorem encTy_injective : Function.Injective encTy := rt_ty.injective

/-! ### Hex rendering -/

def hexDigit (n : Nat) : Char := if n < 10 then Char.ofNat (48 + n) else Char.ofNat (87 + n)

def byteHex (b : UInt8) : String :=
  (hexDigit (b.toNat / 16)).toString ++ (hexDigit (b.toNat % 16)).toString

/-- Lower-case hexadecimal rendering of a byte string. -/
def toHex (bs : Bytes) : String := String.join (bs.map byteHex)

/-! ## WG-6416: no existing object's encoding changed

The types, literals, primitives, widths and scalars that existed before the 128-bit, 8- and 16-bit
integers and `char` keep their tags and payloads: the tags of the new ones are appended past them.
These vectors pin the bytes (hand-derived from the tag tables, not computed), so a renumbering fails
the build; the content id of an object is a hash of this encoding, so an unchanged encoding is an
unchanged id. -/

#guard encTy .int = [0] && encTy .bool = [1] && encTy .str = [2] && encTy .unit = [3] &&
  encTy .u64 = [4] && encTy (.tvar 3) = [5, 3] && encTy .u8 = [8] && encTy .u16 = [9] &&
  encTy .u32 = [10] && encTy .i32 = [11] && encTy .i64 = [12] && encTy .f32 = [13] &&
  encTy .f64 = [14] && encTy .bytes = [15] && encTy (.array .int) = [16, 0]
#guard encTy (.arrow .int ["e"] .bool) = [6, 0, 1, 1, 101, 1]
#guard encTy .i8 = [17] && encTy .i16 = [18] && encTy .u128 = [19] && encTy .i128 = [20] &&
  encTy .char = [21]
#guard encLit (.int 5) = [0] ++ encInt 5 && encLit (.bool true) = [1, 1] && encLit .unit = [3] &&
  encLit (.u64 7) = [4, 7] && encLit (.u8 200) = [5, 200, 1] && encLit (.u16 300) = [6, 172, 2] &&
  encLit (.u32 1) = [7, 1] && encLit (.i32 2) = [8, 2] && encLit (.i64 3) = [9, 3] &&
  encLit (.f32 4) = [10, 4] && encLit (.f64 5) = [11, 5]
#guard encLit (.i8 1) = [13, 1] && encLit (.i16 2) = [14, 2] && encLit (.u128 1 0) = [15, 1] &&
  encLit (.i128 1 0) = [16, 1] && encLit (.char 'a') = [17, 97]
#guard (List.range 6).all fun n => (IntWidth.ofN n).map IntWidth.toN = some n
#guard IntWidth.u8.toN = 0 && IntWidth.u16.toN = 1 && IntWidth.u32.toN = 2 && IntWidth.u64.toN = 3 &&
  IntWidth.i32.toN = 4 && IntWidth.i64.toN = 5
#guard (MemScalar.int .u8).toN = 0 && (MemScalar.int .i64).toN = 5 &&
  (MemScalar.float .f32).toN = 6 && (MemScalar.float .f64).toN = 7
#guard encPrim .intAdd = encNat (primToNat .intAdd) ++ encPrimFields .intAdd
#guard primToNat (.iBin .add .u8) = primToNat (.iBin .add .u8) && primToNat .strSlice = 67 &&
  primToNat .charOfU32 = 68 && primToNat .charToU32 = 69 && primToNat (.charCmp .eq) = 70

end Noema.Canon
