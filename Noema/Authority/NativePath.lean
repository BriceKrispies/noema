import Noema.Authority.Path
/-!
# Authority: native absolute paths (WG-6426)

The `host.file.*` kinds name *native* paths: absolute, drive-lettered (`C:\dir\f`, or with `/`) or
UNC (`\server\share\f`).  `parsePath` (module `Path`) refuses all of those by design; this module is
the parser for them, a **rejecting normaliser** exactly like it.

`parseNative` accepts only

* `D:` followed by a separator, `D` an ASCII letter, then one or more components; or
* two separators (UNC), then at least two components (server and share) and any more;

where every component is `validComp`: nonempty, no `:` (so no alternate data stream and no
`C:name` drive-relative form), no control or wildcard character, no `.` or `..` (a component
ending in `.` is refused), no trailing space, no Windows device name.  Everything else is refused:
a relative path, a drive-relative path, a path with `..`, an alternate data stream, the device
namespaces `\.\` and `\?\` (their `.` / `?` server is not a valid component), the bare drive root
`C:\`, an empty or doubled separator.

The result is a list of components whose head is the **root marker**: `"x:"` (the drive letter
lower-cased) or `"//"` (UNC).  It is compared with a grant's root by `withinScope` (a lexical
component prefix, case-sensitive except for the drive letter), so a request is in scope only when it
spells the granted root and then components that cannot climb out of it.  A drive root never covers
a UNC request and the reverse: UNC paths are admitted only by a UNC root.  Links, junctions and short
names are not seen here; the executor checks the *opened* file's final path (see SECURITY.md).
-/
namespace Noema.Authority

/-- ASCII drive letters with their lower-case form. -/
def driveTable : List (Char × Char) :=
  ("abcdefghijklmnopqrstuvwxyz".toList.zip "abcdefghijklmnopqrstuvwxyz".toList) ++
  ("ABCDEFGHIJKLMNOPQRSTUVWXYZ".toList.zip "abcdefghijklmnopqrstuvwxyz".toList)

/-- The lower-case drive letter of `d`, if `d` is an ASCII letter. -/
def driveNorm (d : Char) : Option Char := (driveTable.find? (·.1 == d)).map (·.2)

theorem driveTable_norm : ∀ p ∈ driveTable, driveNorm p.2 = some p.2 := by decide +kernel

theorem driveNorm_idem {d d' : Char} (h : driveNorm d = some d') : driveNorm d' = some d' := by
  unfold driveNorm at h
  cases hf : driveTable.find? (·.1 == d) with
  | none => simp [hf] at h
  | some p =>
    simp only [hf, Option.map_some, Option.some.injEq] at h
    subst h
    exact driveTable_norm p (List.mem_of_find?_eq_some hf)

/-- The components of the part after the root marker: all valid. -/
def compsChars (cs : List Char) : Except String (List (List Char)) :=
  let comps := splitSep cs []
  match comps.find? (fun c => !validComp c) with
  | none => .ok comps
  | some bad => .error s!"rejected path component {repr (String.ofList bad)}"

/-- Parse a native absolute path given as characters (see the module docs). -/
def parseNativeChars : List Char → Except String (List (List Char))
  | d :: c :: s :: rest =>
    if c == ':' then
      match driveNorm d with
      | some d' =>
        if isSep s then (compsChars rest).map (fun cs => [d', ':'] :: cs)
        else .error "drive-relative path refused: a drive letter must be followed by a separator"
      | none => .error "a path with a colon must start with a drive letter"
    else if isSep d && isSep c then
      match compsChars (s :: rest) with
      | .error e => .error e
      | .ok cs =>
        if 2 ≤ cs.length then .ok (['/', '/'] :: cs)
        else .error "UNC path needs a server and a share"
    else .error "native path must be absolute: a drive letter or UNC"
  | _ => .error "native path must be absolute: a drive letter or UNC"

/-- Parse a native path request.  Rejects rather than repairs.  The result starts with the root
marker (`"x:"` or `"//"`). -/
def parseNative (s : String) : Except String (List String) :=
  (parseNativeChars s.toList).map (List.map String.ofList)

/-- Components joined by `/`. -/
def joinSep (L : List (List Char)) : List Char := List.intercalate ['/'] L

/-- The canonical text of a parsed native path (`x:/a/b` or `//server/share/a`). -/
def renderChars : List (List Char) → List Char
  | [] => []
  | h :: t => if h = ['/', '/'] then ['/', '/'] ++ joinSep t else h ++ ['/'] ++ joinSep t

def renderNative (cs : List String) : String := String.ofList (renderChars (cs.map String.toList))

/-! ### Shape of an accepted path -/

theorem compsChars_ok {cs : List Char} {L : List (List Char)} (h : compsChars cs = .ok L) :
    L = splitSep cs [] ∧ ∀ c ∈ L, validComp c = true := by
  unfold compsChars at h
  generalize splitSep cs [] = comps at h
  cases hf : comps.find? (fun c => !validComp c) with
  | some bad => simp only [hf] at h; cases h
  | none =>
    simp only [hf] at h
    injection h with h
    subst h
    exact ⟨rfl, find_none_all hf⟩

theorem compsChars_ne_nil {cs : List Char} {L : List (List Char)} (h : compsChars cs = .ok L) :
    L ≠ [] := by
  rw [(compsChars_ok h).1]; exact splitSep_ne_nil cs []

/-- **Shape.**  An accepted native path is a root marker followed by valid components: a drive
(`x:`, `x` a lower-case ASCII letter, one or more components) or UNC (`//`, two or more). -/
theorem parseNativeChars_shape {cs : List Char} {L : List (List Char)}
    (h : parseNativeChars cs = .ok L) :
    (∃ d t, driveNorm d = some d ∧ L = [d, ':'] :: t ∧ t ≠ [] ∧ ∀ c ∈ t, validComp c = true) ∨
    (∃ t, L = ['/', '/'] :: t ∧ 2 ≤ t.length ∧ ∀ c ∈ t, validComp c = true) := by
  match cs, h with
  | [], h => simp [parseNativeChars] at h
  | [_], h => simp [parseNativeChars] at h
  | [_, _], h => simp [parseNativeChars] at h
  | d :: c :: s :: rest, h =>
    simp only [parseNativeChars] at h
    split at h
    · split at h
      · rename_i d' hd
        split at h
        · cases hr : compsChars rest with
          | error e => simp [hr, Except.map] at h
          | ok comps =>
            simp only [hr, Except.map, Except.ok.injEq] at h
            subst h
            exact Or.inl ⟨d', comps, driveNorm_idem hd, rfl, compsChars_ne_nil hr,
              (compsChars_ok hr).2⟩
        · cases h
      · cases h
    · split at h
      · cases hr : compsChars (s :: rest) with
        | error e => simp [hr] at h
        | ok comps =>
          simp only [hr] at h
          split at h
          · rename_i hl
            injection h with h
            subst h
            exact Or.inr ⟨comps, rfl, hl, (compsChars_ok hr).2⟩
          · cases h
      · cases h


theorem validComp_nosep {c : List Char} (h : validComp c = true) : ∀ ch ∈ c, isSep ch = false := by
  intro ch hch
  obtain ⟨_, _, _, hp⟩ := validComp_props h
  obtain ⟨h1, h2, _, _⟩ := hp ch hch
  simp only [isSep, Bool.or_eq_false_iff, beq_eq_false_iff_ne, ne_eq]
  exact ⟨h1, h2⟩

theorem splitSep_comp {c : List Char} (hc : ∀ ch ∈ c, isSep ch = false) (rest acc : List Char) :
    splitSep (c ++ rest) acc = splitSep rest (c.reverse ++ acc) := by
  induction c generalizing acc with
  | nil => simp
  | cons x xs ih =>
    have hx : isSep x = false := hc x (by simp)
    have hxs : ∀ ch ∈ xs, isSep ch = false := fun ch h => hc ch (by simp [h])
    simp only [List.cons_append, splitSep, hx]
    simp only [Bool.false_eq_true, ↓reduceIte]
    rw [ih hxs]
    simp

theorem splitSep_join : ∀ (L : List (List Char)), L ≠ [] →
    (∀ c ∈ L, ∀ ch ∈ c, isSep ch = false) → splitSep (joinSep L) [] = L
  | [], h, _ => absurd rfl h
  | [c], _, hs => by
    simp only [joinSep, List.intercalate_singleton]
    rw [← List.append_nil c, splitSep_comp (hs c (by simp))]
    simp [splitSep]
  | c :: l :: zs, _, hs => by
    have hc := hs c (by simp)
    have hrest : ∀ x ∈ l :: zs, ∀ ch ∈ x, isSep ch = false := fun x hx => hs x (by simp [hx])
    have ih := splitSep_join (l :: zs) (by simp) hrest
    simp only [joinSep, List.intercalate_cons_of_ne_nil (by simp : l :: zs ≠ [])] at ih ⊢
    rw [List.append_assoc, splitSep_comp hc]
    simp [splitSep, isSep]
    exact ih


theorem compsChars_join {t : List (List Char)} (hne : t ≠ []) (hv : ∀ c ∈ t, validComp c = true) :
    compsChars (joinSep t) = .ok t := by
  unfold compsChars
  rw [splitSep_join t hne (fun c hc => validComp_nosep (hv c hc))]
  have : t.find? (fun c => !validComp c) = none :=
    List.find?_eq_none.mpr (by intro c hc; simpa using hv c hc)
  simp [this]

/-- **Idempotence (characters).**  Re-parsing the canonical text of an accepted path gives the same
path. -/
theorem parseNativeChars_idem {cs : List Char} {L : List (List Char)}
    (h : parseNativeChars cs = .ok L) : parseNativeChars (renderChars L) = .ok L := by
  rcases parseNativeChars_shape h with ⟨d, t, hd, rfl, hne, hv⟩ | ⟨t, rfl, hl, hv⟩
  · have hr : renderChars ([d, ':'] :: t) = d :: ':' :: '/' :: joinSep t := by
      simp [renderChars]
    rw [hr]
    simp only [parseNativeChars, hd, beq_self_eq_true, ↓reduceIte, isSep, Bool.true_or]
    rw [compsChars_join hne hv]
    rfl
  · obtain ⟨c1, t', rfl⟩ : ∃ c1 t', t = c1 :: t' := by
      cases t with
      | nil => simp at hl
      | cons c1 t' => exact ⟨c1, t', rfl⟩
    obtain ⟨x, xs, rfl⟩ : ∃ x xs, c1 = x :: xs := by
      have := (validComp_props (hv c1 (by simp))).1
      cases c1 with
      | nil => exact absurd rfl this
      | cons x xs => exact ⟨x, xs, rfl⟩
    obtain ⟨r, hj⟩ : ∃ r, joinSep ((x :: xs) :: t') = x :: r := by
      cases t' with
      | nil => exact ⟨xs, by simp [joinSep]⟩
      | cons y ys =>
        simp only [joinSep, List.intercalate_cons_of_ne_nil (by simp : y :: ys ≠ [])]
        exact ⟨_, rfl⟩
    have hrc : renderChars (['/', '/'] :: (x :: xs) :: t') = '/' :: '/' :: x :: r := by
      simp [renderChars, hj]
    rw [hrc]
    have hc := compsChars_join (t := (x :: xs) :: t') (by simp) hv
    rw [hj] at hc
    have h1 : ('/' == ':') = false := by decide
    simp only [parseNativeChars, hc]
    have ht : t' ≠ [] := by intro e; subst e; simp at hl
    simp [isSep, h1, ht]


/-! ### The string-level API -/

/-- A component after the root marker: not empty, `.` or `..`; no separator, colon (so no alternate
data stream) or NUL; not a reserved device name. -/
def StrictComp (c : String) : Prop :=
  c ≠ "" ∧ c ≠ "." ∧ c ≠ ".." ∧ (∀ ch ∈ c.toList, ch ≠ '/' ∧ ch ≠ '\\' ∧ ch ≠ ':' ∧ ch ≠ '\x00') ∧
    isReserved c.toList = false

/-- What an accepted native path looks like: a root marker (`"x:"` for a lower-case ASCII letter, or
`"//"` with at least two components after it) and strict components. -/
def NativeOk (cs : List String) : Prop :=
  ∃ h t, cs = h :: t ∧ t ≠ [] ∧
    ((h = "//" ∧ 2 ≤ t.length) ∨ ∃ d, driveNorm d = some d ∧ h = String.ofList [d, ':']) ∧
    ∀ c ∈ t, StrictComp c

theorem validComp_strict {c : List Char} (h : validComp c = true) : StrictComp (String.ofList c) := by
  obtain ⟨p1, p2, p3, p4⟩ := validComp_props h
  have hr : isReserved c = false := by
    unfold validComp at h
    simp only [Bool.and_eq_true, Bool.not_eq_true'] at h
    exact h.2
  refine ⟨?_, ?_, ?_, ?_, ?_⟩
  · intro e; apply p1; have := congrArg String.toList e; simpa using this
  · intro e; apply p2; have := congrArg String.toList e; simpa using this
  · intro e; apply p3; have := congrArg String.toList e; simpa using this
  · intro ch hch; rw [String.toList_ofList] at hch; exact p4 ch hch
  · rw [String.toList_ofList]; exact hr

theorem parseNative_ok {s : String} {cs : List String} (h : parseNative s = .ok cs) : NativeOk cs := by
  unfold parseNative at h
  cases hp : parseNativeChars s.toList with
  | error e => simp [hp, Except.map] at h
  | ok L =>
    simp only [hp, Except.map, Except.ok.injEq] at h
    subst h
    rcases parseNativeChars_shape hp with ⟨d, t, hd, rfl, hne, hv⟩ | ⟨t, rfl, hl, hv⟩
    · refine ⟨String.ofList [d, ':'], t.map String.ofList, rfl, by simpa using hne,
        Or.inr ⟨d, hd, rfl⟩, ?_⟩
      intro c hc
      obtain ⟨l, hl, rfl⟩ := List.mem_map.mp hc
      exact validComp_strict (hv l hl)
    · refine ⟨String.ofList ['/', '/'], t.map String.ofList, rfl, by
          intro e; simp at e; subst e; simp at hl,
        Or.inl ⟨by decide +kernel, by simpa using hl⟩, ?_⟩
      intro c hc
      obtain ⟨l, hl, rfl⟩ := List.mem_map.mp hc
      exact validComp_strict (hv l hl)

/-- **Normalisation is idempotent.**  The canonical text of an accepted path parses back to exactly
that path. -/
theorem parseNative_idem {s : String} {cs : List String} (h : parseNative s = .ok cs) :
    parseNative (renderNative cs) = .ok cs := by
  unfold parseNative at h ⊢
  cases hp : parseNativeChars s.toList with
  | error e => simp [hp, Except.map] at h
  | ok L =>
    simp only [hp, Except.map, Except.ok.injEq] at h
    subst h
    have hmap : (L.map String.ofList).map String.toList = L := by
      simp [List.map_map, Function.comp_def, String.toList_ofList]
    unfold renderNative
    rw [hmap, String.toList_ofList, parseNativeChars_idem hp]
    rfl

/-- **Containment.**  A request accepted by `parseNative` that lies within a root accepted by
`parseNative` is the root followed by strict components: it cannot climb out (`..`), name a stream
(`:`), a device, or change drive or server. -/
theorem parseNative_within {rs s : String} {root cs : List String}
    (hr : parseNative rs = .ok root) (h : parseNative s = .ok cs)
    (hw : withinScope root cs = true) :
    ∃ suffix, cs = root ++ suffix ∧ ∀ c ∈ suffix, StrictComp c := by
  obtain ⟨suffix, hs⟩ := withinScope_spec.mp hw
  refine ⟨suffix, hs, ?_⟩
  obtain ⟨h0, t0, hrt, _, _, _⟩ := parseNative_ok hr
  obtain ⟨h1, t1, hct, _, _, hall⟩ := parseNative_ok h
  intro c hc
  rw [hct] at hs
  rw [hrt] at hs
  simp only [List.cons_append, List.cons.injEq] at hs
  exact hall c (by rw [hs.2]; exact List.mem_append_right _ hc)

/-- **No `..`, no stream, no device.**  An accepted path has no `.` or `..` component, no colon
beyond the drive marker (so no alternate data stream), no reserved device name, and no empty
component. -/
theorem parseNative_refusals {s : String} {cs : List String} (h : parseNative s = .ok cs) :
    "." ∉ cs ∧ ".." ∉ cs ∧ "" ∉ cs ∧
    ∃ t, cs.tail = t ∧ ∀ c ∈ t, ':' ∉ c.toList ∧ isReserved c.toList = false := by
  obtain ⟨hd, t, rfl, _, hh, hall⟩ := parseNative_ok h
  have hhd : hd ≠ "." ∧ hd ≠ ".." ∧ hd ≠ "" := by
    rcases hh with ⟨rfl, _⟩ | ⟨d, _, rfl⟩
    · refine ⟨?_, ?_, ?_⟩ <;> decide +kernel
    · refine ⟨?_, ?_, ?_⟩ <;> intro e <;> have := congrArg String.toList e <;> simp at this
  refine ⟨?_, ?_, ?_, t, rfl, ?_⟩
  · intro hm
    rcases List.mem_cons.mp hm with e | e
    · exact hhd.1 e.symm
    · exact (hall _ e).2.1 rfl
  · intro hm
    rcases List.mem_cons.mp hm with e | e
    · exact hhd.2.1 e.symm
    · exact (hall _ e).2.2.1 rfl
  · intro hm
    rcases List.mem_cons.mp hm with e | e
    · exact hhd.2.2 e.symm
    · exact (hall _ e).1 rfl
  · intro c hc
    obtain ⟨_, _, _, h4, h5⟩ := hall c hc
    exact ⟨fun hm => (h4 ':' hm).2.2.1 rfl, h5⟩

/-- A request's root marker is its root's: a drive root never covers a UNC request (nor the reverse,
nor another drive). -/
theorem withinScope_head {m : String} {r cs : List String} (h : withinScope (m :: r) cs = true) :
    cs.head? = some m := by
  obtain ⟨suffix, hs⟩ := withinScope_spec.mp h
  rw [hs]; rfl

/-- **UNC only by grant.**  A UNC request (root marker `//`) is never within a root that is not a
UNC root, in particular never within a drive root. -/
theorem unc_needs_unc_root {m : String} {r cs : List String} (hm : m ≠ "//")
    (hc : cs.head? = some "//") : withinScope (m :: r) cs = false := by
  cases hw : withinScope (m :: r) cs
  · rfl
  · have := withinScope_head hw
    rw [hc] at this
    exact absurd (Option.some.inj this).symm hm

/-- Requests the normaliser refuses (negative cases): `..` escapes, alternate data streams, device
paths and namespaces, drive-relative and relative paths, the bare drive root, doubled and trailing
separators, wildcards, reserved names, UNC without a share. -/
def nativeNegatives : List String :=
  ["C:/a/../b", "C:/a/./b", "C:/a/..", "C:/a/b/file.txt:stream", "C:/a/b:stream/c",
   "C:" ++ "/a/b::$DATA", "C:/a/b/NUL", "C:/a/b/nul.txt", "C:/a/COM1", "C:/a/LPT9.x", "C:/a/CON ",
   "C:/a/b.", "C:/a/b ", "C:/a//b", "C:/a/b/", "C:/", "C:", "C:a/b", "a/b", "/a/b", "", "C",
   "C:/a/b*", "C:/a/b?", "C:/a/<b>", "C:/a/\"b\"", "C:/a/b|c", "1:/a/b", "@:/a/b",
   "\\\\.\\C:\\a", "\\\\?\\C:\\a", "\\\\.\\PIPE\\x", "\\\\?\\UNC\\s\\h\\f",
   "\\\\server", "\\\\server\\", "\\\\server\\share\\..\\x", "\\\\\\\\x\\y",
   "C:\\a\\..\\b", "C:\\a\\b:ads", "C:\\a\\aux", "C:\\a\\b\\"]

theorem nativeNegatives_refused : nativeNegatives.all (fun s =>
    match parseNative s with | .error _ => true | .ok _ => false) = true := by decide +kernel

/-- Positive cases: drive letters of either case and either separator, UNC. -/
theorem native_accepts_examples :
    (parseNative "C:\\Dev\\Valley\\x.bin").toOption = some ["c:", "Dev", "Valley", "x.bin"] ∧
    (parseNative "c:/Dev/Valley/x.bin").toOption = some ["c:", "Dev", "Valley", "x.bin"] ∧
    (parseNative "D:/w").toOption = some ["d:", "w"] ∧
    (parseNative "\\\\srv\\share\\dir\\f").toOption = some ["//", "srv", "share", "dir", "f"] := by
  decide +kernel

end Noema.Authority
