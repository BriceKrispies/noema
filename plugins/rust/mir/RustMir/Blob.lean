import RustMir.Model
/-!
# NMRX v5 files: decode, encode, and the round-trip theorem (WG-6440)

`decode : ByteArray → Except Err Crate` reads a whole blob (`FORMAT.md` section 2): the magic, the version,
the header, the tables, the item records, the bodies, the promoted bodies, the callee records, the instance records and the ADT projection records, and refuses trailing bytes.  `encode` writes the
same layout.  The theorem `decode_encode` says `decode (encode c) = ok c` for every `c : Crate`: the data
types lose nothing, so a blob that decodes and re-encodes to identical bytes (the check `noema-rust-mir
check` runs on every exported crate) is proved exact, not just observed to be.
-/
set_option linter.unusedSimpArgs false
-- the crate record has twenty fields: unfolding its decoder needs more than the default heartbeats
set_option maxHeartbeats 1000000

namespace RustMir

/-- A crate's export: the header, the shared tables, the item records and the bodies. -/
structure Crate where
  crateName : Ix
  crateType : Ix
  edition : Ix
  overflowChecks : Bool
  strings : List ByteArray
  spans : List Span
  defs : List DefRef
  types : List Ty
  consts : List Const
  allocs : List Alloc
  adts : List AdtDef
  impls : List ImplDef
  traits : List TraitDef
  aliases : List (Ix × Ix)
  foreign : List Ix
  bodies : List Body
  promoted : List PromotedBody
  callees : List CalleeDef
  instances : List InstanceBody
  adtProjs : List AdtProj

def Crate.enc (c : Crate) : ByteArray :=
  lebE c.crateName ++ lebE c.crateType ++ lebE c.edition ++ boolE c.overflowChecks ++
    listE bytesE c.strings ++ listE Span.enc c.spans ++ listE DefRef.enc c.defs ++ listE Ty.enc c.types ++
    listE Const.enc c.consts ++ listE Alloc.enc c.allocs ++ listE AdtDef.enc c.adts ++
    listE ImplDef.enc c.impls ++ listE TraitDef.enc c.traits ++ listE (pairE lebE lebE) c.aliases ++
    listE lebE c.foreign ++ listE Body.enc c.bodies ++
    listE PromotedBody.enc c.promoted ++ listE CalleeDef.enc c.callees ++ listE InstanceBody.enc c.instances ++
    listE AdtProj.enc c.adtProjs

def Crate.dec : D Crate := do
  let crateName ← lebD
  let crateType ← lebD
  let edition ← lebD
  let overflowChecks ← boolD
  let strings ← listD bytesD
  let spans ← listD Span.dec
  let defs ← listD DefRef.dec
  let types ← listD Ty.dec
  let consts ← listD Const.dec
  let allocs ← listD Alloc.dec
  let adts ← listD AdtDef.dec
  let impls ← listD ImplDef.dec
  let traits ← listD TraitDef.dec
  let aliases ← listD (pairD lebD lebD)
  let foreign ← listD lebD
  let bodies ← listD Body.dec
  let promoted ← listD PromotedBody.dec
  let callees ← listD CalleeDef.dec
  let instances ← listD InstanceBody.dec
  let adtProjs ← listD AdtProj.dec
  pure ⟨crateName, crateType, edition, overflowChecks, strings, spans, defs, types, consts, allocs, adts,
    impls, traits, aliases, foreign, bodies, promoted, callees, instances, adtProjs⟩

instance : Dc Crate.enc Crate.dec where law := by rt [Crate.enc, Crate.dec]

/-- `"NMRX"`. -/
def magic : ByteArray := ⟨#[0x4E, 0x4D, 0x52, 0x58]⟩

/-- The version this decoder reads. -/
def version : UInt8 := 5

def magicD : D Unit := fun bs p =>
  if p + magic.size ≤ bs.size ∧ bs.extract p (p + magic.size) = magic then .ok () (p + magic.size)
  else .err ⟨p, "not an NMRX blob (bad magic)", []⟩

def versionD : D Unit := do
  let v ← byteD
  if v = version then pure ()
  else if v = 4 then fun _ p => .err ⟨p - 1, "NMRX version 4: no ADT projection records (FORMAT.md 5.9); re-export with version 5", []⟩
  else fun _ p => .err ⟨p - 1, s!"unsupported NMRX version {v.toNat}", []⟩

/-- The whole file: magic, version, then the crate. -/
def encode (c : Crate) : ByteArray := magic ++ (byteE version ++ Crate.enc c)

def fileD : D Crate := do
  magicD
  versionD
  Crate.dec

/-- Decode a whole blob; refuses what is not exactly one blob. -/
def decode (bs : ByteArray) : Except Err Crate :=
  match fileD bs 0 with
  | .ok c q => if q = bs.size then .ok c else .error ⟨q, "trailing bytes after the last ADT projection record", []⟩
  | .err e => .error e

/-- A decoder inverts an encoder, whatever the data type (every construct of the format has an instance). -/
theorem dec_enc {α : Type} (e : α → ByteArray) (d : D α) [Dc e d] (x : α) :
    d (e x) 0 = .ok x (e x).size := by
  have := Dc.eq (e := e) (d := d) (x := x) (bs := e x) (p := 0) (At_self _)
  simpa using this

/-- Decoding what `encode` wrote gives the crate back: nothing the format holds is lost. -/
theorem decode_encode (c : Crate) : decode (encode c) = .ok c := by
  have hA : At (encode c) 0 (encode c) := At_self _
  have h : At (encode c) 0 (magic ++ (byteE version ++ Crate.enc c)) := hA
  rw [At_append, At_append] at h
  simp only [Nat.zero_add, byteE_size] at h
  have h1 : magicD (encode c) 0 = .ok () magic.size := by
    obtain ⟨⟨a, b⟩, _⟩ := h
    simp only [Nat.zero_add] at a b
    simp only [magicD, Nat.zero_add, a, b, and_self, ite_true]
  have h2 : versionD (encode c) magic.size = .ok () (magic.size + 1) := by
    have := Dc.eq (e := byteE) (d := byteD) h.2.1
    simp [versionD, this, version]
  have h3 := Dc.eq (e := Crate.enc) (d := Crate.dec) h.2.2
  have hs : (encode c).size = magic.size + 1 + (Crate.enc c).size := by
    simp [encode, ByteArray.size_append]; omega
  simp only [decode, fileD, bind_apply, h1, h2, h3, hs, ite_true]

end RustMir
