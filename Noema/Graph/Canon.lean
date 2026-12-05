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

def decStr : Dec String := fun bs => do
  let (n, r) ← decNat bs
  if n ≤ r.length then
    match String.fromUTF8? ⟨⟨r.take n⟩⟩ with
    | some s => some (s, r.drop n)
    | none => none
  else none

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
  simp only [encStr, decStr, List.append_assoc, decNat_enc, Bind.bind, Option.bind]
  rw [hlen]
  split
  · rw [List.take_left' rfl, List.drop_left' rfl, key]
  · next h => exact absurd (by simp [List.length_append]) h

@[simp] theorem rt_str : RT encStr decStr := decStr_enc

/-! ### Literals, primitives -/

def encLit : Lit → Bytes
  | .int v => encNat 0 ++ encInt v
  | .bool b => encNat 1 ++ encBool b
  | .str s => encNat 2 ++ encStr s
  | .unit => encNat 3
  | .u64 v => encNat 4 ++ encU64 v

def decLit : Dec Lit := fun bs => do
  let (t, r) ← decNat bs
  match t with
  | 0 => do let (v, r) ← decInt r; some (.int v, r)
  | 1 => do let (v, r) ← decBool r; some (.bool v, r)
  | 2 => do let (v, r) ← decStr r; some (.str v, r)
  | 3 => some (.unit, r)
  | 4 => do let (v, r) ← decU64 r; some (.u64 v, r)
  | _ => none

@[simp] theorem decLit_enc (x : Lit) (rest : Bytes) :
    decLit (encLit x ++ rest) = some (x, rest) := by
  cases x <;> simp [encLit, decLit, List.append_assoc, decNat_enc]

@[simp] theorem rt_lit : RT encLit decLit := decLit_enc

def primToNat : Prim → Nat
  | .intAdd => 0 | .intSub => 1 | .intMul => 2 | .intDiv => 3 | .intMod => 4 | .intNeg => 5
  | .intLt => 6 | .intLe => 7 | .intEq => 8
  | .boolNot => 9 | .boolAnd => 10 | .boolOr => 11 | .boolEq => 12
  | .strAppend => 13 | .strEq => 14 | .strLen => 15 | .strOfInt => 16
  | .u64Add => 17 | .u64Sub => 18 | .u64Mul => 19
  | .u64AddChecked => 20 | .u64SubChecked => 21 | .u64MulChecked => 22
  | .u64Lt => 23 | .u64Eq => 24 | .u64OfInt => 25 | .u64ToInt => 26

def primOfNat? : Nat → Option Prim
  | 0 => some .intAdd | 1 => some .intSub | 2 => some .intMul | 3 => some .intDiv
  | 4 => some .intMod | 5 => some .intNeg | 6 => some .intLt | 7 => some .intLe
  | 8 => some .intEq | 9 => some .boolNot | 10 => some .boolAnd | 11 => some .boolOr
  | 12 => some .boolEq | 13 => some .strAppend | 14 => some .strEq | 15 => some .strLen
  | 16 => some .strOfInt | 17 => some .u64Add | 18 => some .u64Sub | 19 => some .u64Mul
  | 20 => some .u64AddChecked | 21 => some .u64SubChecked | 22 => some .u64MulChecked
  | 23 => some .u64Lt | 24 => some .u64Eq | 25 => some .u64OfInt | 26 => some .u64ToInt
  | _ => none

theorem primOfNat?_toNat (p : Prim) : primOfNat? (primToNat p) = some p := by cases p <;> rfl

def encPrim (p : Prim) : Bytes := encNat (primToNat p)

def decPrim : Dec Prim := fun bs => do
  let (n, r) ← decNat bs
  let p ← primOfNat? n
  some (p, r)

@[simp] theorem decPrim_enc (p : Prim) (rest : Bytes) :
    decPrim (encPrim p ++ rest) = some (p, rest) := by
  simp [encPrim, decPrim, decNat_enc, primOfNat?_toNat]

@[simp] theorem rt_prim : RT encPrim decPrim := decPrim_enc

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
    | _ => none

/-- Types decode with fuel equal to the input length. -/
def decTy : Dec Ty := fun bs => decTyF bs.length bs

theorem encTy_adt (n : String) (as : List Ty) :
    encTy (.adt n as) = encNat 7 ++ encStr n ++ encList encTy as := by
  simp [encTy, encList]

theorem encTy_length_pos (t : Ty) : 1 ≤ (encTy t).length := by
  cases t <;> simp only [encTy, List.length_append] <;> lenpos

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
    | int | bool | str | unit | u64 => simp [encTy, decTyF, decNat_enc]
    | tvar i => simp [encTy, decTyF, decNat_enc, List.append_assoc]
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
  | _ => none

@[simp] theorem decObject_enc (x : SemObject) (rest : Bytes) :
    decObject (encObject x ++ rest) = some (x, rest) := by
  cases x <;> simp [encObject, decObject, List.append_assoc]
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
  some (⟨es⟩, r)
@[simp] theorem decSnapshot_enc (s : Snapshot) (rest : Bytes) :
    decSnapshot (encSnapshot s ++ rest) = some (s, rest) := by
  cases s; simp [encSnapshot, decSnapshot]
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

end Noema.Canon
