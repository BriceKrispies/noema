import Noema.Pe.Bytes
/-!
# The PE/COFF image of an executable (WG-6428)

A parser for 64-bit Windows executables (PE32+, x86-64) over the file's bytes.  It reads headers, the
section table, the data directories and the import directory, and nothing else.  Every read goes through
the bounds-checked readers of `Noema.Pe.Bytes`; a section whose raw data would pass the end of the file
is refused when the headers are read (`parse_sections_in_file`), and a relative virtual address resolves
to a file offset only inside a section's raw data (`rvaToOff_bound`), so a table that points outside the
file is refused rather than read.
-/
namespace Noema.Pe

structure Section where
  name : String
  vsize : Nat
  rva : Nat
  rawSize : Nat
  rawPtr : Nat
  flags : Nat
deriving Repr, BEq

def Section.executable (s : Section) : Bool := s.flags &&& 0x20000000 != 0
def Section.writable (s : Section) : Bool := s.flags &&& 0x80000000 != 0
def Section.hasCode (s : Section) : Bool := s.flags &&& 0x20 != 0

/-- One imported function: the DLL, the name (empty for an import by ordinal), the ordinal when there is
one, and the RVA of its 8-byte slot in the import address table. -/
structure Import where
  dll : String
  name : String
  ordinal : Option Nat
  slot : Nat
deriving Repr, BEq

structure Image where
  size : Nat
  imageBase : Nat
  entryRva : Nat
  sizeOfImage : Nat
  sections : List Section
  /-- the sixteen data directories: (RVA, size) -/
  dirs : List (Nat × Nat)
  imports : List Import
deriving Repr

/-- The file offset of an RVA: only inside a section's raw data. -/
def rvaToOff : List Section → Nat → Option Nat
  | [], _ => none
  | s :: ss, r =>
    if s.rva ≤ r ∧ r - s.rva < s.rawSize then some (s.rawPtr + (r - s.rva)) else rvaToOff ss r

/-- A resolved RVA is an offset inside the file, provided every section's raw data is. -/
theorem rvaToOff_bound (n : Nat) :
    ∀ (ss : List Section), (∀ s ∈ ss, s.rawPtr + s.rawSize ≤ n) → ∀ r o, rvaToOff ss r = some o → o < n := by
  intro ss
  induction ss with
  | nil => intro _ r o h; simp [rvaToOff] at h
  | cons s ss ih =>
    intro hs r o h
    unfold rvaToOff at h
    split at h
    · rename_i hc
      have hb := hs s (by simp)
      simp at h
      omega
    · exact ih (fun t ht => hs t (by simp [ht])) r o h

/-- The section whose virtual range holds an RVA. -/
def sectionOfRva (ss : List Section) (r : Nat) : Option Section :=
  ss.find? fun s => s.rva ≤ r && r < s.rva + max s.vsize s.rawSize

def readSection (b : ByteArray) (o : Nat) : Except String Section :=
  match rdLE b o 8, rd32 b (o + 8), rd32 b (o + 12), rd32 b (o + 16), rd32 b (o + 20), rd32 b (o + 36) with
  | some nm, some vs, some rva, some rs, some rp, some fl =>
    let name := String.ofList ((List.range 8).filterMap fun k =>
      let c := (nm / 256 ^ k) % 256
      if c = 0 then none else some (Char.ofNat c))
    .ok { name, vsize := vs, rva, rawSize := rs, rawPtr := if rs = 0 then 0 else rp, flags := fl }
  | _, _, _, _, _, _ => .error "truncated section table"

def readSections (b : ByteArray) (o : Nat) : Nat → Except String (List Section)
  | 0 => .ok []
  | k + 1 =>
    match readSection b o with
    | .error e => .error e
    | .ok s =>
      match readSections b (o + 40) k with
      | .error e => .error e
      | .ok rest => .ok (s :: rest)

/-- Every section's raw data lies inside the file. -/
def sectionsInFile (n : Nat) (ss : List Section) : Bool :=
  ss.all fun s => decide (s.rawPtr + s.rawSize ≤ n)

theorem sectionsInFile_spec (n : Nat) (ss : List Section) (h : sectionsInFile n ss = true) :
    ∀ s ∈ ss, s.rawPtr + s.rawSize ≤ n := by
  intro s hs
  unfold sectionsInFile at h
  have := List.all_eq_true.mp h s hs
  simpa using this

/-! ### Imports -/

/-- The thunks of one import descriptor: `tbl` is the RVA of the lookup table, `iat` that of the address
table; entry `idx` has its slot at `iat + 8 * idx`. -/
def readThunks (b : ByteArray) (ss : List Section) (dll : String) (tbl iat idx : Nat) :
    Nat → List Import → Except String (List Import)
  | 0, _ => .error s!"{dll}: import table does not end"
  | fuel + 1, acc =>
    match rvaToOff ss (tbl + 8 * idx) with
    | none => .error s!"{dll}: lookup table outside the image"
    | some off =>
      match rd64 b off with
      | none => .error s!"{dll}: lookup table passes the end of the file"
      | some 0 => .ok acc.reverse
      | some v =>
        if v ≥ 2 ^ 63 then
          readThunks b ss dll tbl iat (idx + 1) fuel
            ({ dll, name := "", ordinal := some (v % 65536), slot := iat + 8 * idx } :: acc)
        else
          match rvaToOff ss ((v % 2 ^ 31) + 2) with
          | none => .error s!"{dll}: import name outside the image"
          | some noff =>
            match rdCStr b noff with
            | none => .error s!"{dll}: unreadable import name"
            | some nm =>
              readThunks b ss dll tbl iat (idx + 1) fuel
                ({ dll, name := nm, ordinal := none, slot := iat + 8 * idx } :: acc)

def readDescriptors (b : ByteArray) (ss : List Section) (dirRva idx : Nat) :
    Nat → List Import → Except String (List Import)
  | 0, _ => .error "import directory does not end"
  | fuel + 1, acc =>
    match rvaToOff ss (dirRva + 20 * idx) with
    | none => .error "import directory outside the image"
    | some off =>
      match rd32 b off, rd32 b (off + 12), rd32 b (off + 16), rd32 b (off + 4), rd32 b (off + 8) with
      | some ilt, some nameRva, some iat, some t0, some t1 =>
        if ilt = 0 ∧ nameRva = 0 ∧ iat = 0 ∧ t0 = 0 ∧ t1 = 0 then .ok acc
        else
          match rvaToOff ss nameRva with
          | none => .error "import DLL name outside the image"
          | some noff =>
            match rdCStr b noff with
            | none => .error "unreadable import DLL name"
            | some dll =>
              match readThunks b ss dll (if ilt = 0 then iat else ilt) iat 0 65536 [] with
              | .error e => .error e
              | .ok is => readDescriptors b ss dirRva (idx + 1) fuel (acc ++ is)
      | _, _, _, _, _ => .error "import directory passes the end of the file"

def readDirs (b : ByteArray) (o : Nat) : Nat → Nat → List (Nat × Nat)
  | 0, _ => []
  | k + 1, i =>
    match rd32 b (o + 8 * i), rd32 b (o + 8 * i + 4) with
    | some r, some s => (r, s) :: readDirs b o k (i + 1)
    | _, _ => []

/-- The image once the headers are read: refused unless every section's raw data is in the file. -/
def buildImage (b : ByteArray) (base entry soi : Nat) (ss : List Section) (dirs : List (Nat × Nat)) :
    Except String Image :=
  if sectionsInFile b.size ss then
    match (if (dirs.getD 1 (0, 0)).1 = 0 then Except.ok [] else readDescriptors b ss (dirs.getD 1 (0, 0)).1 0 4096 []) with
    | .error e => .error e
    | .ok is =>
      .ok { size := b.size, imageBase := base, entryRva := entry, sizeOfImage := soi, sections := ss, dirs,
            imports := is }
  else .error "a section's raw data passes the end of the file"

theorem buildImage_in_file (b : ByteArray) (base entry soi : Nat) (ss : List Section) (dirs : List (Nat × Nat))
    (img : Image) (h : buildImage b base entry soi ss dirs = .ok img) :
    ∀ s ∈ img.sections, s.rawPtr + s.rawSize ≤ b.size := by
  unfold buildImage at h
  split at h
  · rename_i hin
    split at h
    · simp at h
    · simp at h
      subst h
      exact sectionsInFile_spec _ _ hin
  · simp at h

/-- Parse a PE32+ x86-64 executable.  An error names why the file is refused. -/
def parse (b : ByteArray) : Except String Image :=
  match rd16 b 0, rd32 b 0x3c with
  | some 0x5A4D, some pe =>
    match rd32 b pe, rd16 b (pe + 4), rd16 b (pe + 6), rd16 b (pe + 20), rd16 b (pe + 24) with
    | some 0x4550, some 0x8664, some nsec, some optSize, some 0x20B =>
      if nsec > 96 then .error "too many sections" else
      match rd32 b (pe + 24 + 16), rd64 b (pe + 24 + 24), rd32 b (pe + 24 + 56), rd32 b (pe + 24 + 108) with
      | some entry, some base, some soi, some ndir =>
        match readSections b (pe + 24 + optSize) nsec with
        | .error e => .error e
        | .ok ss => buildImage b base entry soi ss (readDirs b (pe + 24 + 112) (min ndir 16) 0)
      | _, _, _, _ => .error "truncated optional header"
    | some 0x4550, some _, _, _, _ => .error "not an x86-64 PE"
    | some 0x4550, _, _, _, some _ => .error "not a PE32+ image"
    | _, _, _, _, _ => .error "no PE signature"
  | _, _ => .error "no DOS header"

/-- Every section of a parsed image has its raw data inside the file. -/
theorem parse_sections_in_file (b : ByteArray) (img : Image) (h : parse b = .ok img) :
    ∀ s ∈ img.sections, s.rawPtr + s.rawSize ≤ b.size := by
  unfold parse at h
  split at h <;> try (simp at h; done)
  split at h <;> try (simp at h; done)
  split at h <;> try (simp at h; done)
  split at h <;> try (simp at h; done)
  split at h <;> try (simp at h; done)
  exact buildImage_in_file _ _ _ _ _ _ _ h

/-- A file too short for the DOS header is refused. -/
theorem parse_refuses_tiny (b : ByteArray) (h : b.size < 0x40) : ∃ e, parse b = .error e := by
  have h0 : rd32 b 0x3c = none := rd32_truncated b 0x3c (by omega)
  cases hp : parse b with
  | error e => exact ⟨e, rfl⟩
  | ok img =>
    unfold parse at hp
    rw [h0] at hp
    split at hp <;> first | (simp at hp; done) | (exfalso; rename_i hh; simp at hh)

end Noema.Pe
