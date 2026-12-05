import Noema.Core.Syntax
/-!
# Authority: pure path model

A path *request* is a string supplied by a program.  `parsePath` turns it into
a list of components or **rejects** it; nothing is silently repaired.

Both `/` and `\` are separators.  Rejected (the whole path, not just a
component):

* empty components: leading separator (absolute path, UNC `\\server`), empty
  string, doubled or trailing separators;
* `.` and `..` components (no normalisation: they are refused outright);
* any `:` (drive letters `C:`, alternate data streams `file:stream`);
* NUL and every control character below U+0020 and U+007F, and the Windows
  wildcard/reserved characters `* ? " < > |`;
* components ending in `.` or a space (Windows strips them, so `a.` and `a`
  would otherwise alias);
* reserved Windows device names (`CON PRN AUX NUL COM1-9 LPT1-9` and the
  superscript variants), case-insensitively, with any extension and
  trailing spaces before the extension (`con.txt`, `NUL .x`).

Scope checking is a *lexical prefix* test on the parsed components; because no
component can be `..`, a lexical prefix is a real containment.  Resolving
symbolic links / junctions / short names is the shell's job and is outside this
pure model (recorded as a limitation in the capability manifest).
-/
namespace Noema.Authority

/-- Path separators (both Unix and Windows styles). -/
def isSep (c : Char) : Bool := c == '/' || c == '\\'

/-- Characters no component may contain. -/
def badChar (c : Char) : Bool :=
  isSep c || c == ':' || decide (c.toNat < 32) || c.toNat == 127 ||
  c == '*' || c == '?' || c == '"' || c == '<' || c == '>' || c == '|'

/-- Split on separators; `acc` is the reversed current component. -/
def splitSep : List Char → List Char → List (List Char)
  | [], acc => [acc.reverse]
  | c :: cs, acc =>
      if isSep c then acc.reverse :: splitSep cs [] else splitSep cs (c :: acc)

/-- Windows reserved device names (upper case). -/
def reservedNames : List String :=
  ["CON", "PRN", "AUX", "NUL"] ++
  (["COM", "LPT"].flatMap fun p =>
    ["1", "2", "3", "4", "5", "6", "7", "8", "9", "¹", "²", "³"].map (p ++ ·))

/-- Part of the component before the first `.`, with trailing spaces removed. -/
def deviceBase (c : List Char) : String :=
  String.ofList ((c.takeWhile (· != '.')).reverse.dropWhile (· == ' ')).reverse

def isReserved (c : List Char) : Bool := reservedNames.contains (deviceBase c).toUpper

def endsBad (c : List Char) : Bool :=
  match c.getLast? with
  | some '.' => true
  | some ' ' => true
  | _ => false

/-- A component is acceptable. -/
def validComp (c : List Char) : Bool :=
  !c.isEmpty && c.all (fun ch => !badChar ch) && !endsBad c && !isReserved c

/-- Parse a path given as characters: every component must be valid. -/
def parsePathChars (cs : List Char) : Except String (List (List Char)) :=
  let comps := splitSep cs []
  match comps.find? (fun c => !validComp c) with
  | none => .ok comps
  | some bad => .error s!"rejected path component {repr (String.ofList bad)}"

/-- Parse a path request.  Rejects rather than repairs (see module docs). -/
def parsePath (s : String) : Except String (List String) :=
  (parsePathChars s.toList).map (List.map String.ofList)

theorem validComp_props {c : List Char} (h : validComp c = true) :
    c ≠ [] ∧ c ≠ ['.'] ∧ c ≠ ['.', '.'] ∧
    ∀ ch ∈ c, ch ≠ '/' ∧ ch ≠ '\\' ∧ ch ≠ ':' ∧ ch ≠ '\x00' := by
  unfold validComp at h
  simp only [Bool.and_eq_true, Bool.not_eq_true'] at h
  obtain ⟨⟨⟨h1, h2⟩, h3⟩, _⟩ := h
  have hne : c ≠ [] := by
    intro e; subst e; simp at h1
  refine ⟨hne, ?_, ?_, ?_⟩
  · intro e; subst e; simp [endsBad] at h3
  · intro e; subst e; simp [endsBad] at h3
  · intro ch hch
    have := List.all_eq_true.mp h2 ch hch
    refine ⟨?_, ?_, ?_, ?_⟩ <;> intro e <;> subst e <;> simp [badChar, isSep] at this

theorem find_none_all {l : List (List Char)}
    (h : l.find? (fun c => !validComp c) = none) : ∀ c ∈ l, validComp c = true := by
  intro c hc
  have := List.find?_eq_none.mp h c hc
  simpa using this


theorem splitSep_ne_nil : ∀ (cs acc : List Char), splitSep cs acc ≠ []
  | [], _ => by simp [splitSep]
  | c :: cs, acc => by
      unfold splitSep
      split
      · simp
      · exact splitSep_ne_nil cs (c :: acc)

/-- **Path parsing is a rejecting normaliser.**  An accepted path is a nonempty
list of components none of which is empty, `.`, `..`, or contains a separator
(`/` or `\`), a colon or NUL. -/
theorem parsePath_ok {s : String} {cs : List String} (h : parsePath s = .ok cs) :
    cs ≠ [] ∧ ∀ c ∈ cs, c ≠ "" ∧ c ≠ "." ∧ c ≠ ".." ∧
      ∀ ch ∈ c.toList, ch ≠ '/' ∧ ch ≠ '\\' ∧ ch ≠ ':' ∧ ch ≠ '\x00' := by
  unfold parsePath parsePathChars at h
  have hne := splitSep_ne_nil s.toList []
  generalize splitSep s.toList [] = comps at h hne
  cases hf : comps.find? (fun c => !validComp c) with
  | some bad => simp only [hf] at h; cases h
  | none =>
    simp only [hf] at h
    have hcs : cs = comps.map String.ofList := by
      simp [Except.map] at h; exact h.symm
    subst hcs
    have hall := find_none_all hf
    refine ⟨by simpa using hne, ?_⟩
    intro c hc
    obtain ⟨l, hl, rfl⟩ := List.mem_map.mp hc
    obtain ⟨p1, p2, p3, p4⟩ := validComp_props (hall l hl)
    refine ⟨?_, ?_, ?_, ?_⟩
    · intro e
      apply p1
      have := congrArg String.toList e
      simpa using this
    · intro e
      apply p2
      have := congrArg String.toList e
      simpa using this
    · intro e
      apply p3
      have := congrArg String.toList e
      simpa using this
    · intro ch hch
      rw [String.toList_ofList] at hch
      exact p4 ch hch

/-- A scope root is a list of components; a request is in scope when the root
is a prefix of its components. -/
def withinScope (root cs : List String) : Bool := decide (root <+: cs)

theorem withinScope_spec {root cs : List String} :
    withinScope root cs = true ↔ ∃ suffix, cs = root ++ suffix := by
  unfold withinScope
  rw [decide_eq_true_iff]
  constructor
  · rintro ⟨t, ht⟩; exact ⟨t, ht.symm⟩
  · rintro ⟨t, ht⟩; exact ⟨t, ht.symm⟩

/-- **Containment.**  A parsed request inside a scope root resolves to exactly
`root ++ suffix`, and the suffix contains no empty, `.` or `..` component, so
the request cannot climb out of the root. -/
theorem parsePath_within {s : String} {cs root : List String}
    (h : parsePath s = .ok cs) (hw : withinScope root cs = true) :
    ∃ suffix, cs = root ++ suffix ∧ ∀ c ∈ suffix, c ≠ "" ∧ c ≠ "." ∧ c ≠ ".." := by
  obtain ⟨suffix, hs⟩ := withinScope_spec.mp hw
  refine ⟨suffix, hs, ?_⟩
  intro c hc
  have := (parsePath_ok h).2 c (by rw [hs]; exact List.mem_append_right _ hc)
  exact ⟨this.1, this.2.1, this.2.2.1⟩

/-- Canonical rendering of a parsed path. -/
def renderPath (cs : List String) : String := "/".intercalate cs

end Noema.Authority
