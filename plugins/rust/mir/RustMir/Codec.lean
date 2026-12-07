import Lean
/-!
# Byte codecs with a round-trip law (WG-6440)

The pieces the NMRX decoder (`RustMir.Model`, `RustMir.Blob`) and its encoder are built from.  Everything here is
pure and total: a decoder reads a `ByteArray` at a position and answers a value and the next position, or a
refusal carrying the byte offset and the construct (`Err`).  No `List UInt8` is built: the input is read in
place, which is what keeps loading fast (WG-6436).

## The law

`At bs p e` says the bytes `e` sit in `bs` at position `p`.  A decoder `d` inverts an encoder `e` when, for
every `x`, `d bs p = ok x (p + (e x).size)` whenever `At bs p (e x)` (class `Dc`).  `Dc` instances compose:
for a list, an option, a pair, and for every record or tagged union built from decoders that have one.
`Dc.eq` is the law used as a rewrite; the tactic `dlaws` turns each `At` fact of a hypothesis into the
equation of its decoder, so a union's law is a `cases` plus a `simp`.

Encoders are written with `++`; a list is the left fold of its items' encodings, so encoding is linear in the
output (each `acc ++ item` appends in place).
-/
set_option linter.unusedSimpArgs false

namespace RustMir

/-- Where bytes are present: `e` occurs in `bs` at `p`. -/
def At (bs : ByteArray) (p : Nat) (e : ByteArray) : Prop :=
  p + e.size ≤ bs.size ∧ bs.extract p (p + e.size) = e

theorem At_append {bs : ByteArray} {p : Nat} {a b : ByteArray} :
    At bs p (a ++ b) ↔ At bs p a ∧ At bs (p + a.size) b := by
  unfold At
  simp only [ByteArray.size_append]
  constructor
  · rintro ⟨h1, h2⟩
    have e1 : bs.extract p (p + a.size) = a := by
      have := congrArg (fun x => x.extract 0 a.size) h2
      simp only [ByteArray.extract_extract] at this
      rw [ByteArray.extract_append_eq_left rfl] at this
      refine Eq.trans ?_ this
      congr 1 <;> omega
    have e2 : bs.extract (p + a.size) (p + a.size + b.size) = b := by
      have := congrArg (fun x => x.extract a.size (a.size + b.size)) h2
      simp only [ByteArray.extract_extract] at this
      rw [ByteArray.extract_append_eq_right rfl rfl] at this
      refine Eq.trans ?_ this
      congr 1 <;> omega
    exact ⟨⟨by omega, e1⟩, ⟨by omega, e2⟩⟩
  · rintro ⟨⟨h1, e1⟩, ⟨h2, e2⟩⟩
    refine ⟨by omega, ?_⟩
    rw [show p + (a.size + b.size) = p + a.size + b.size by omega,
      ByteArray.extract_eq_extract_append_extract (p + a.size) (by omega) (by omega), e1, e2]

theorem At_self (bs : ByteArray) : At bs 0 bs := by
  unfold At
  refine ⟨by omega, ?_⟩
  simp

/-! ## Decoders -/

/-- A refusal: the byte offset, the construct, and the item indices of the enclosing lists (innermost first). -/
structure Err where
  pos : Nat
  what : String
  path : List Nat := []

inductive Res (α : Type) where
  | ok (a : α) (p : Nat)
  | err (e : Err)

abbrev D (α : Type) := ByteArray → Nat → Res α

namespace D
@[always_inline, inline] protected def pure (a : α) : D α := fun _ p => .ok a p
@[always_inline, inline] protected def bind (m : D α) (f : α → D β) : D β :=
  fun bs p => match m bs p with
    | .ok a q => f a bs q
    | .err e => .err e
end D

instance : Monad D where
  pure := D.pure
  bind := D.bind

@[simp] theorem bind_apply (m : D α) (f : α → D β) (bs p) :
    (m >>= f) bs p = match m bs p with | .ok a q => f a bs q | .err e => .err e := rfl
@[simp] theorem pure_apply (a : α) (bs p) : (pure a : D α) bs p = .ok a p := rfl

/-- Refuse at the current position. -/
def refuse (what : String) : D α := fun _ p => .err ⟨p, what, []⟩

/-- An unknown tag byte that has just been read (the offset is the tag's own). -/
def badTag (what : String) (t : UInt8) : D α :=
  fun _ p => .err ⟨p - 1, s!"unknown {what} tag {t.toNat}", []⟩

/-- A decoder inverts an encoder. -/
class Dc {α : Type} (e : α → ByteArray) (d : outParam (D α)) : Prop where
  law : ∀ x bs p, At bs p (e x) → d bs p = .ok x (p + (e x).size)

theorem Dc.eq {α : Type} {e : α → ByteArray} {d : D α} [Dc e d] {bs : ByteArray} {p : Nat} {x : α}
    (h : At bs p (e x)) : d bs p = .ok x (p + (e x).size) := Dc.law x bs p h

open Lean Elab Tactic Meta in
/-- Splits the conjunction `h` of `At` facts and adds, for each fact whose encoder has a `Dc` instance, the
equation of its decoder. -/
elab "dlaws " h:ident : tactic => withMainContext do
  let hE ← elabTerm h none
  let rec go : Nat → Expr → Array Expr → MetaM (Array Expr)
    | 0, e, acc => pure (acc.push e)
    | f + 1, e, acc => do
      let t ← whnfR (← inferType e)
      if t.isAppOf ``And then
        let l ← mkAppM ``And.left #[e]
        let r ← mkAppM ``And.right #[e]
        go f r (← go f l acc)
      else pure (acc.push e)
  let comps ← go 64 hE #[]
  for c in comps do
    let some eq ← (try some <$> mkAppM ``Dc.eq #[c] catch _ => pure none) | continue
    let ty ← inferType eq
    let g ← getMainGoal
    let (_, g') ← (← g.assert `hl ty eq).intro1
    replaceMainGoal [g']

/-! ## Bytes -/

def byteE (b : UInt8) : ByteArray := ⟨#[b]⟩
@[simp] theorem byteE_size (b : UInt8) : (byteE b).size = 1 := rfl

def byteD : D UInt8 := fun bs p =>
  if h : p < bs.size then .ok bs[p] (p + 1) else .err ⟨p, "unexpected end of blob", []⟩

instance : Dc byteE byteD where
  law b bs p h := by
    obtain ⟨h1, h2⟩ := h
    rw [byteE_size] at h1 h2 ⊢
    have h3 := ByteArray.extract_add_one (a := bs) (i := p) h1
    rw [h3] at h2
    have hp : p < bs.size := by omega
    have h4 : bs[p] = b := by
      have := congrArg (fun x : ByteArray => x.data[0]?) h2
      simp [byteE] at this
      exact this
    simp [byteD, hp, h4]

/-! ## Booleans and bounded codes -/

def boolE (b : Bool) : ByteArray := byteE (if b then 1 else 0)
@[simp] theorem boolE_size (b : Bool) : (boolE b).size = 1 := rfl

def boolD : D Bool := do
  match (← byteD) with
  | 0 => pure false
  | 1 => pure true
  | t => badTag "bool" t

instance : Dc boolE boolD where
  law b bs p h := by
    cases b <;> simp only [boolE] at h <;> dlaws h <;> simp [boolD, boolE, *]

/-- Codes below a small bound (at most 256). -/
class Small (n : Nat) : Prop where
  le : n ≤ 256

instance : Small 2 := ⟨by decide⟩
instance : Small 3 := ⟨by decide⟩
instance : Small 4 := ⟨by decide⟩
instance : Small 5 := ⟨by decide⟩
instance : Small 6 := ⟨by decide⟩
instance : Small 8 := ⟨by decide⟩
instance : Small 11 := ⟨by decide⟩
instance : Small 26 := ⟨by decide⟩
instance : Small 32 := ⟨by decide⟩

def finE {n : Nat} (f : Fin n) : ByteArray := byteE (UInt8.ofNat f.val)
@[simp] theorem finE_size {n : Nat} (f : Fin n) : (finE f).size = 1 := rfl

def finD (n : Nat) : D (Fin n) := do
  let b ← byteD
  if h : b.toNat < n then pure ⟨b.toNat, h⟩ else badTag s!"code (below {n})" b

instance {n : Nat} [Small n] : Dc (@finE n) (finD n) where
  law f bs p h := by
    have hs := Small.le (n := n)
    have hf := f.isLt
    have h1 := Dc.eq (e := byteE) (d := byteD) (x := UInt8.ofNat f.val) (bs := bs) (p := p) h
    have h2 : (UInt8.ofNat f.val).toNat = f.val := by simp; omega
    simp [finD, h1, h2, hf]

/-- The law of a record or a tagged union: split the value, unfold both sides, use the laws of the parts. -/
syntax "rt " "[" Lean.Parser.Tactic.simpLemma,* "]" : tactic
macro_rules
  | `(tactic| rt [$ls,*]) =>
    `(tactic| (intro x bs p h
               cases x <;> simp only [$ls,*, ByteArray.append_assoc, At_append] at h <;>
                 dlaws h <;> simp only [$ls,*, bind_apply, pure_apply, *] <;>
                 (try simp only [ByteArray.size_append, Nat.add_assoc])))

/-! ## LEB128 (shortest form only) -/

def lebE (n : Nat) : ByteArray :=
  if n < 128 then byteE n.toUInt8
  else byteE (n % 128 + 128).toUInt8 ++ lebE (n / 128)
decreasing_by omega

def lebAt (bs : ByteArray) (p : Nat) : Res Nat :=
  if h : p < bs.size then
    let b := bs[p].toNat
    if b < 128 then .ok b (p + 1)
    else
      match lebAt bs (p + 1) with
      | .ok v q => if v = 0 then .err ⟨p, "non-shortest LEB128", []⟩ else .ok (v * 128 + (b - 128)) q
      | .err e => .err e
  else .err ⟨p, "unexpected end of blob", []⟩
termination_by bs.size - p

def lebD : D Nat := lebAt

theorem lebE_lt {n : Nat} (h : n < 128) : lebE n = byteE n.toUInt8 := by
  rw [lebE]; simp [h]

theorem lebE_ge {n : Nat} (h : ¬ n < 128) : lebE n = byteE (n % 128 + 128).toUInt8 ++ lebE (n / 128) := by
  rw [lebE]; simp [h]

theorem lebE_law (n : Nat) : ∀ bs p, At bs p (lebE n) → lebAt bs p = .ok n (p + (lebE n).size) := by
  induction n using Nat.strongRecOn with
  | _ n ih =>
    intro bs p h
    by_cases hn : n < 128
    · rw [lebE_lt hn] at h ⊢
      have h1 := Dc.eq (e := byteE) (d := byteD) h
      have h2 : n.toUInt8.toNat = n := by simp [Nat.toUInt8]; omega
      have hp : p < bs.size := by have := h.1; simp at this; omega
      have h3 : bs[p] = n.toUInt8 := by
        simpa [byteD, hp] using h1
      rw [lebAt]
      simp [hp, h3, h2, hn]
    · rw [lebE_ge hn] at h ⊢
      rw [At_append] at h
      have h1 := Dc.eq (e := byteE) (d := byteD) h.1
      have h2 : (n % 128 + 128).toUInt8.toNat = n % 128 + 128 := by simp [Nat.toUInt8]; omega
      have hp : p < bs.size := by have := h.1.1; simp at this; omega
      have h3 : bs[p] = (n % 128 + 128).toUInt8 := by
        simpa [byteD, hp] using h1
      have h4 := ih (n / 128) (by omega) bs (p + (byteE (n % 128 + 128).toUInt8).size) h.2
      rw [byteE_size] at h4
      rw [lebAt]
      simp only [hp, dite_true, h3, h2]
      have h5 : ¬ (n % 128 + 128 < 128) := by omega
      simp only [h5, ite_false]
      rw [h4]
      have h6 : n / 128 ≠ 0 := by omega
      simp [h6, ByteArray.size_append]
      omega

instance : Dc lebE lebD where
  law n bs p h := lebE_law n bs p h

/-! ## Raw and length-prefixed bytes -/

/-- `n` raw bytes. -/
def rawD (n : Nat) : D ByteArray := fun bs p =>
  if p + n ≤ bs.size then .ok (bs.extract p (p + n)) (p + n)
  else .err ⟨p, "unexpected end of blob", []⟩

def bytesE (b : ByteArray) : ByteArray := lebE b.size ++ b

def bytesD : D ByteArray := do
  let n ← lebD
  rawD n

instance : Dc bytesE bytesD where
  law b bs p h := by
    simp only [bytesE] at h
    rw [At_append] at h
    have h1 := Dc.eq (e := lebE) (d := lebD) h.1
    have h2 := h.2
    have hs : p + (lebE b.size).size + b.size ≤ bs.size := h2.1
    simp only [bytesD, bind_apply, h1, rawD, hs, ite_true]
    rw [h2.2]
    simp [bytesE, Nat.add_assoc]

/-! ## Options, pairs, lists -/

def optE {α : Type} (e : α → ByteArray) : Option α → ByteArray
  | none => boolE false
  | some x => boolE true ++ e x

def optD {α : Type} (d : D α) : D (Option α) := do
  if (← boolD) then do let x ← d; pure (some x) else pure none

instance {α : Type} (e : α → ByteArray) (d : D α) [Dc e d] : Dc (optE e) (optD d) where
  law x bs p h := by
    cases x <;> simp only [optE, At_append, boolE_size] at h <;> dlaws h <;>
      simp [optD, optE, ByteArray.size_append, Nat.add_assoc, *]

def pairE {α β : Type} (e : α → ByteArray) (f : β → ByteArray) (x : α × β) : ByteArray := e x.1 ++ f x.2

def pairD {α β : Type} (d : D α) (d' : D β) : D (α × β) := do
  let a ← d
  let b ← d'
  pure (a, b)

instance {α β : Type} (e : α → ByteArray) (d : D α) (f : β → ByteArray) (d' : D β) [Dc e d] [Dc f d'] :
    Dc (pairE e f) (pairD d d') where
  law x bs p h := by
    obtain ⟨a, b⟩ := x
    simp only [pairE, At_append] at h
    dlaws h
    simp [pairD, pairE, ByteArray.size_append, Nat.add_assoc, *]

/-- The items of a list, one after the other. -/
def itemsE {α : Type} (e : α → ByteArray) (xs : List α) : ByteArray :=
  xs.foldl (fun acc x => acc ++ e x) ByteArray.empty

theorem itemsE_cons {α : Type} (e : α → ByteArray) (x : α) (xs : List α) :
    itemsE e (x :: xs) = e x ++ itemsE e xs := by
  have key : ∀ (ys : List α) (acc : ByteArray),
      ys.foldl (fun acc x => acc ++ e x) acc = acc ++ ys.foldl (fun acc x => acc ++ e x) ByteArray.empty := by
    intro ys
    induction ys with
    | nil => intro acc; simp
    | cons y ys ih =>
      intro acc
      simp only [List.foldl_cons]
      rw [ih (acc ++ e y), ih (ByteArray.empty ++ e y)]
      simp [ByteArray.empty_append, ByteArray.append_assoc]
  simp only [itemsE, List.foldl_cons, ByteArray.empty_append]
  exact key xs (e x)

/-- `n` items; `i` is the index of the first, kept to say where a refusal is. -/
def itemsD {α : Type} (d : D α) (i : Nat) : Nat → D (List α)
  | 0 => pure []
  | n + 1 => fun bs p =>
    match d bs p with
    | .ok x q =>
      match itemsD d (i + 1) n bs q with
      | .ok xs r => .ok (x :: xs) r
      | .err e => .err e
    | .err e => .err { e with path := e.path ++ [i] }

theorem itemsD_law {α : Type} (e : α → ByteArray) (d : D α) [Dc e d] (xs : List α) :
    ∀ i bs p, At bs p (itemsE e xs) → itemsD d i xs.length bs p = .ok xs (p + (itemsE e xs).size) := by
  induction xs with
  | nil => intro i bs p h; simp [itemsD, itemsE]
  | cons x xs ih =>
    intro i bs p h
    rw [itemsE_cons, At_append] at h
    have h1 := Dc.eq (e := e) (d := d) h.1
    have h2 := ih (i + 1) bs _ h.2
    simp only [List.length_cons, itemsD, h1, h2, itemsE_cons, ByteArray.size_append]
    congr 1
    omega

def listE {α : Type} (e : α → ByteArray) (xs : List α) : ByteArray := lebE xs.length ++ itemsE e xs

def listD {α : Type} (d : D α) : D (List α) := do
  let n ← lebD
  itemsD d 0 n

instance {α : Type} (e : α → ByteArray) (d : D α) [Dc e d] : Dc (listE e) (listD d) where
  law xs bs p h := by
    simp only [listE, At_append] at h
    have h1 := Dc.eq (e := lebE) (d := lebD) h.1
    have h2 := itemsD_law e d xs 0 bs _ h.2
    simp only [listD, bind_apply, h1, h2, listE, ByteArray.size_append, Nat.add_assoc]

end RustMir
