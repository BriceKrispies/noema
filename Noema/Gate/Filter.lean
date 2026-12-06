import Noema.Gate.Wf
import Noema.Authority.NativePath
/-!
# The command gate

A program hosted as a pure step function emits *commands* (a name and typed arguments) towards its
host.  `filter` is the whole decision: default deny, a command passes only if it is well typed
against a command schema (`CmdSchemaDecl`) and some grant of the policy admits it.

* `Val`, `Command`: a command is a name and a list of values, one per schema field, in order.
* `Cons`: a constraint on one field: an integer range, a set of allowed strings, a maximum byte
  length, or "under one of these roots" for a resource path.
* `Grant`: a command name and constraints that must all hold.  Fields without a constraint are
  unconstrained (but still typed).  A command passes if *any* grant for its name admits it, so
  adding grants only widens what passes (`filter_mono`).
* Types: `int` is a signed 64-bit integer; `str` any string; `path` a resource path, which must
  satisfy `pathOk` (relative, `/`-separated, no `.`/`..`/empty components, portable ASCII only, no
  reserved device names).  A path constraint is a lexical component prefix, which is a real
  containment because no component can be `..`.

The decision is total and fails closed: an unknown command, an ill-typed command, a constraint that
names a missing field or the wrong field type all deny.  The C mirror (`Noema.Gate.CGen`,
`ffi/gate`) is checked against this definition by a differential test.
-/
namespace Noema.Gate

open Noema

inductive Val where
  | int (i : Int)
  | str (s : String)
  | path (p : String)
  deriving Repr, Inhabited, DecidableEq

structure Command where
  name : String
  args : List Val
  deriving Repr, Inhabited, DecidableEq

inductive Cons where
  /-- `lo ≤ i ≤ hi` on an `int` field -/
  | intRange (lo hi : Int)
  /-- the value is one of these, on a `str` field -/
  | strIn (xs : List String)
  /-- at most `n` bytes, on a `str` field -/
  | strMaxLen (n : Nat)
  /-- the path lies under one of these roots (component prefix), on a `path` field -/
  | pathUnder (roots : List String)
  /-- the string is a native absolute path (`Noema.Authority.parseNative`: drive-lettered or UNC, no `..`,
  stream, device name or link syntax) lying under one of these native roots (each accepted by
  `parseNative`), on a `str` field (WG-6426) -/
  | nativeUnder (roots : List String)
  deriving Repr, Inhabited, DecidableEq

structure Constraint where
  field : String
  c : Cons
  deriving Repr, Inhabited, DecidableEq

structure Grant where
  cmd : String
  cons : List Constraint
  deriving Repr, Inhabited, DecidableEq

structure Policy where
  schema : CmdSchemaDecl
  grants : List Grant
  deriving Repr, Inhabited, DecidableEq

inductive Reason where
  | unknownCommand | illTyped | notGranted
  deriving Repr, DecidableEq

inductive Decision where
  | allow
  | deny (r : Reason)
  deriving Repr, DecidableEq

/-! ## Resource paths -/

def reservedBases : List String :=
  ["CON", "PRN", "AUX", "NUL"] ++
  (["COM", "LPT"].flatMap fun p => ["1", "2", "3", "4", "5", "6", "7", "8", "9"].map (p ++ ·))

def pathChar (c : Char) : Bool := c.isAlphanum || c == '_' || c == '.' || c == '-'

/-- One path component: nonempty, not `.`/`..`, no trailing `.`, not a reserved device name. -/
def compOk (c : String) : Bool :=
  !c.isEmpty && c != "." && c != ".." && !c.endsWith "." &&
  !reservedBases.contains ((c.splitOn ".").headD "").toUpper

/-- A resource path: at most 4096 bytes, characters `A-Z a-z 0-9 _ . - /` only, and every
`/`-separated component acceptable. -/
def pathOk (p : String) : Bool :=
  !p.isEmpty && decide (p.utf8ByteSize ≤ 4096) && p.all (fun c => pathChar c || c == '/') &&
  (p.splitOn "/").all compOk

/-- `root` is a component-wise prefix of `p`. -/
def under (root p : String) : Bool := (root.splitOn "/").isPrefixOf (p.splitOn "/")

/-- `s` is a native path (`parseNative` accepts it) under one of the native roots (WG-6426).  A root
`parseNative` refuses admits nothing. -/
def nativeUnder (rs : List String) (s : String) : Bool :=
  match Authority.parseNative s with
  | .error _ => false
  | .ok cs => rs.any fun r =>
      match Authority.parseNative r with
      | .ok rc => Authority.withinScope rc cs
      | .error _ => false

/-! ## Typing -/

def intOk (i : Int) : Bool := decide ((-9223372036854775808 : Int) ≤ i ∧ i ≤ 9223372036854775807)

def valOk : FieldTy → Val → Bool
  | .int, .int i => intOk i
  | .str, .str _ => true
  | .path, .path p => pathOk p
  | _, _ => false

/-- Arguments match the field list in length and type. -/
def typedB : List CmdField → List Val → Bool
  | [], [] => true
  | f :: fs, v :: vs => valOk f.ty v && typedB fs vs
  | _, _ => false

def _root_.Noema.CmdSchemaDecl.find? (s : CmdSchemaDecl) (n : String) : Option CmdDecl :=
  s.commands.find? (·.name == n)

/-! ## Grants -/

def fieldIdx? (d : CmdDecl) (n : String) : Option Nat := d.fields.findIdx? (·.name == n)

def consOk (d : CmdDecl) (args : List Val) (k : Constraint) : Bool :=
  match fieldIdx? d k.field with
  | none => false
  | some i =>
    match k.c, args[i]? with
    | .intRange lo hi, some (.int v) => decide (lo ≤ v ∧ v ≤ hi)
    | .strIn xs, some (.str s) => xs.contains s
    | .strMaxLen n, some (.str s) => decide (s.utf8ByteSize ≤ n)
    | .pathUnder rs, some (.path p) => rs.any (under · p)
    | .nativeUnder rs, some (.str p) => nativeUnder rs p
    | _, _ => false

def admits (d : CmdDecl) (g : Grant) (c : Command) : Bool :=
  g.cmd == c.name && g.cons.all (consOk d c.args)

/-! ## The gate -/

/-- Default deny: `allow` only for a known, well-typed command that some grant admits. -/
def filter (p : Policy) (c : Command) : Decision :=
  match p.schema.find? c.name with
  | none => .deny .unknownCommand
  | some d =>
    if !typedB d.fields c.args then .deny .illTyped
    else if p.grants.any (admits d · c) then .allow
    else .deny .notGranted

/-- The specification of `allow`: a schema command, typed arguments, a granting grant. -/
def _root_.Noema.Gate.Policy.Allows (p : Policy) (c : Command) : Prop :=
  ∃ d, p.schema.find? c.name = some d ∧ typedB d.fields c.args = true ∧
    ∃ g ∈ p.grants, admits d g c = true

theorem filter_eq_allow_iff (p : Policy) (c : Command) :
    filter p c = .allow ↔ p.Allows c := by
  unfold filter Policy.Allows
  cases h : p.schema.find? c.name with
  | none => simp
  | some d =>
    by_cases ht : typedB d.fields c.args = true
    · by_cases hg : p.grants.any (admits d · c) = true
      · simp [ht, hg]
        exact List.any_eq_true.mp hg
      · have : ¬ ∃ g ∈ p.grants, admits d g c = true := fun ⟨g, hm, ha⟩ =>
          hg (List.any_eq_true.mpr ⟨g, hm, ha⟩)
        simp [ht, hg]
        intro g hm; cases hb : admits d g c
        · rfl
        · exact absurd ⟨g, hm, hb⟩ this
    · simp [ht]

/-- A decision allows only commands the policy grants. -/
theorem allow_granted {p : Policy} {c : Command} (h : filter p c = .allow) :
    ∃ g ∈ p.grants, g.cmd = c.name := by
  obtain ⟨d, _, _, g, hg, ha⟩ := (filter_eq_allow_iff p c).mp h
  refine ⟨g, hg, ?_⟩
  simp only [admits, Bool.and_eq_true, beq_iff_eq] at ha
  exact ha.1

/-- An allowed command is a command of the schema with well-typed arguments. -/
theorem allow_typed {p : Policy} {c : Command} (h : filter p c = .allow) :
    ∃ d, p.schema.find? c.name = some d ∧ typedB d.fields c.args = true := by
  obtain ⟨d, h1, h2, _⟩ := (filter_eq_allow_iff p c).mp h
  exact ⟨d, h1, h2⟩

/-- Default deny: a policy without grants allows nothing. -/
theorem default_deny (s : CmdSchemaDecl) (c : Command) : filter ⟨s, []⟩ c ≠ .allow := by
  intro h
  obtain ⟨g, hg, _⟩ := allow_granted h
  simp at hg

/-- A command the schema does not declare is denied, whatever the grants. -/
theorem deny_unknown (p : Policy) (c : Command) (h : p.schema.find? c.name = none) :
    filter p c = .deny .unknownCommand := by
  simp [filter, h]

/-- A policy with no grant for a command's name denies it. -/
theorem deny_ungranted {p : Policy} {c : Command} (h : ∀ g ∈ p.grants, g.cmd ≠ c.name) :
    filter p c ≠ .allow := fun he => by
  obtain ⟨g, hg, hc⟩ := allow_granted he
  exact h g hg hc

/-- Monotone in grants: more grants (over the same schema) never turn an allow into a deny. -/
theorem filter_mono {p q : Policy} (hs : p.schema = q.schema)
    (hg : ∀ g ∈ p.grants, g ∈ q.grants) {c : Command}
    (h : filter p c = .allow) : filter q c = .allow := by
  obtain ⟨d, h1, h2, g, hm, ha⟩ := (filter_eq_allow_iff p c).mp h
  exact (filter_eq_allow_iff q c).mpr ⟨d, hs ▸ h1, h2, g, hg g hm, ha⟩

/-- Tightening a grant (adding constraints) only narrows what it admits. -/
theorem admits_tighten {d : CmdDecl} {g g' : Grant} {c : Command}
    (hn : g'.cmd = g.cmd) (hc : ∀ k ∈ g.cons, k ∈ g'.cons) (h : admits d g' c = true) :
    admits d g c = true := by
  simp only [admits, Bool.and_eq_true, List.all_eq_true] at h ⊢
  exact ⟨by rw [← hn]; exact h.1, fun k hk => h.2 k (hc k hk)⟩

/-- Every path argument of an allowed command is a safe resource path: relative, with no
traversal component. -/
theorem allow_paths_safe {p : Policy} {c : Command} (h : filter p c = .allow)
    {s : String} (hs : Val.path s ∈ c.args) : pathOk s = true ∧ (∀ x ∈ s.splitOn "/", x ≠ "..") := by
  obtain ⟨d, _, ht⟩ := allow_typed h
  have key : ∀ (fs : List CmdField) (vs : List Val), typedB fs vs = true →
      Val.path s ∈ vs → pathOk s = true := by
    intro fs
    induction fs with
    | nil => intro vs h hv; cases vs <;> simp [typedB] at h hv
    | cons f fs ih =>
      intro vs h hv
      cases vs with
      | nil => simp [typedB] at h
      | cons v vs =>
        simp only [typedB, Bool.and_eq_true] at h
        cases hv with
        | head =>
          have h1 := h.1
          revert h1; cases f.ty <;> simp [valOk]
        | tail _ hv => exact ih vs h.2 hv
  have hp := key _ _ ht hs
  refine ⟨hp, fun x hx hxx => ?_⟩
  simp only [pathOk, Bool.and_eq_true, List.all_eq_true] at hp
  have := hp.2 x hx
  simp [compOk, hxx] at this

/-! ## Native paths (WG-6426) -/

/-- **A native path constraint admits only a normalised native path in a granted root.** -/
theorem nativeUnder_sound {rs : List String} {s : String} (h : nativeUnder rs s = true) :
    ∃ cs r rc, Authority.parseNative s = .ok cs ∧ r ∈ rs ∧ Authority.parseNative r = .ok rc ∧
      Authority.withinScope rc cs = true := by
  unfold nativeUnder at h
  cases hp : Authority.parseNative s with
  | error e => simp [hp] at h
  | ok cs =>
    simp only [hp, List.any_eq_true] at h
    obtain ⟨r, hr, hm⟩ := h
    cases hq : Authority.parseNative r with
    | error e => simp [hq] at hm
    | ok rc =>
      simp only [hq] at hm
      exact ⟨cs, r, rc, rfl, hr, hq, hm⟩

/-- A path `parseNative` refuses (`..`, stream, device, relative, UNC without share) is never under
any root. -/
theorem nativeUnder_refuses {rs : List String} {s : String} {e : String}
    (h : Authority.parseNative s = .error e) : nativeUnder rs s = false := by
  simp [nativeUnder, h]

/-- No roots, no native path: a constraint without roots denies. -/
theorem nativeUnder_nil (s : String) : nativeUnder [] s = false := by
  unfold nativeUnder
  cases Authority.parseNative s <;> simp

/-- Whatever `nativeUnder` admits lies in the root as the root followed by strict components (no
`..`, no stream, no device name). -/
theorem nativeUnder_contained {rs : List String} {s : String} (h : nativeUnder rs s = true) :
    ∃ r rc cs suffix, r ∈ rs ∧ Authority.parseNative r = .ok rc ∧ Authority.parseNative s = .ok cs ∧
      cs = rc ++ suffix ∧ ∀ c ∈ suffix, Authority.StrictComp c := by
  obtain ⟨cs, r, rc, hs, hr, hq, hw⟩ := nativeUnder_sound h
  obtain ⟨suffix, e, hsc⟩ := Authority.parseNative_within hq hs hw
  exact ⟨r, rc, cs, suffix, hr, hq, hs, e, hsc⟩

end Noema.Gate
