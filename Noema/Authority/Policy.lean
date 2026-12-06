import Noema.Authority.Host
import Noema.Authority.Path
import Noema.Authority.Net
import Noema.Authority.NativePath
/-!
# Authority: capabilities, policies and the pure `authorize` decision

* A `Capability` is a `Kind` (one per host operation) with a `Scope`.
* A `Policy` is a list of capabilities (grants).  The empty policy grants
  nothing, and **programs cannot construct policies**: they exist only as data
  handed to the shell by its caller.
* `EffectiveAuthority` carries the four-way split of SPEC §6 as far as the pure
  core is concerned: `requested`, `permitted` and `granted`.  (`enforced` is
  what the sandbox actually does; it is recorded in the manifest, not decided
  here.)  `effective` is their intersection, every entry carrying the
  narrowest scope (`Scope.meet`).
* `authorize eff op arg` is the single runtime decision.  It is a total pure
  function.  Non-`host.` operations are **never** authority: they are denied
  here, which means the real host never answers them (they are answered by the
  program's own handlers, simulators or tests, or fail).  Unknown `host.*`
  operations and malformed arguments are denied.
-/
namespace Noema.Authority

/-- A normalised scope subject: what a request acts on. -/
inductive Subject where
  | unit
  | path (cs : List String)
  | net (h : Host) (port : Nat)
  | name (h : Host)
  /-- both paths of a move (WG-6426): each must be in scope -/
  | pair (a b : List String)
  deriving DecidableEq, Repr

/-- The extent of a grant. -/
inductive Scope where
  /-- every subject of the capability's kind (used for *requested* sets; as a
  grant it is the explicit unrestricted grant) -/
  | any
  /-- operations that have no subject (console, clock, random) -/
  | unscoped
  /-- paths below a root (list of validated components) -/
  | path (root : List String)
  /-- destinations admitted by a rule, ports `lo ..= hi` (ports are ignored
  for name resolution) -/
  | net (pat : HostPat) (lo hi : Nat)
  deriving DecidableEq, Repr

def Scope.covers : Scope → Subject → Bool
  | .any, _ => true
  | .unscoped, .unit => true
  | .path root, .path cs => withinScope root cs
  | .path root, .pair a b => withinScope root a && withinScope root b
  | .net pat lo hi, .net h port => pat.admits h && decide (lo ≤ port) && decide (port ≤ hi)
  | .net pat _ _, .name h => pat.admits h
  | _, _ => false

/-- Narrowest common scope; `none` when no common scope is representable
(disjoint, or incompatible kinds of scope). -/
def Scope.meet : Scope → Scope → Option Scope
  | .any, t => some t
  | s, .any => some s
  | .unscoped, .unscoped => some .unscoped
  | .path a, .path b =>
      if decide (a <+: b) then some (.path b)
      else if decide (b <+: a) then some (.path a) else none
  | .net p l₁ h₁, .net q l₂ h₂ =>
      (p.meet q).map fun r => .net r (max l₁ l₂) (min h₁ h₂)
  | _, _ => none

theorem Scope.meet_sound {s t u : Scope} {x : Subject} (hm : s.meet t = some u)
    (hu : u.covers x = true) : s.covers x = true ∧ t.covers x = true := by
  cases s with
  | any => simp only [Scope.meet, Option.some.injEq] at hm; subst hm; exact ⟨by simp [Scope.covers], hu⟩
  | unscoped =>
    cases t with
    | any => simp only [Scope.meet, Option.some.injEq] at hm; subst hm; exact ⟨hu, by simp [Scope.covers]⟩
    | unscoped => simp only [Scope.meet, Option.some.injEq] at hm; subst hm; exact ⟨hu, hu⟩
    | path _ => simp [Scope.meet] at hm
    | net _ _ _ => simp [Scope.meet] at hm
  | path a =>
    cases t with
    | any => simp only [Scope.meet, Option.some.injEq] at hm; subst hm; exact ⟨hu, by simp [Scope.covers]⟩
    | unscoped => simp [Scope.meet] at hm
    | net _ _ _ => simp [Scope.meet] at hm
    | path b =>
      simp only [Scope.meet] at hm
      split at hm
      · rename_i hab0
        have hab := of_decide_eq_true hab0
        simp only [Option.some.injEq] at hm
        subst hm
        refine ⟨?_, hu⟩
        cases x <;> simp_all only [Scope.covers, withinScope, decide_eq_true_eq]
        · exact hab.trans hu
        · simp only [Bool.and_eq_true, decide_eq_true_eq] at hu ⊢
          exact ⟨hab.trans hu.1, hab.trans hu.2⟩
      · split at hm
        · rename_i hba0
          have hba := of_decide_eq_true hba0
          simp only [Option.some.injEq] at hm
          subst hm
          refine ⟨hu, ?_⟩
          cases x <;> simp_all only [Scope.covers, withinScope, decide_eq_true_eq]
          · exact hba.trans hu
          · simp only [Bool.and_eq_true, decide_eq_true_eq] at hu ⊢
            exact ⟨hba.trans hu.1, hba.trans hu.2⟩
        · cases hm
  | net p l₁ h₁ =>
    cases t with
    | any => simp only [Scope.meet, Option.some.injEq] at hm; subst hm; exact ⟨hu, by simp [Scope.covers]⟩
    | unscoped => simp [Scope.meet] at hm
    | path _ => simp [Scope.meet] at hm
    | net q l₂ h₂ =>
      simp only [Scope.meet] at hm
      cases hp : p.meet q with
      | none => simp [hp] at hm
      | some r =>
        simp only [hp, Option.map_some, Option.some.injEq] at hm
        subst hm
        cases x with
        | unit => simp [Scope.covers] at hu
        | path _ => simp [Scope.covers] at hu
        | pair _ _ => simp [Scope.covers] at hu
        | name h =>
          simp only [Scope.covers] at hu ⊢
          exact HostPat.meet_sound hp hu
        | net h port =>
          simp only [Scope.covers, Bool.and_eq_true, decide_eq_true_eq] at hu ⊢
          obtain ⟨⟨h1, h2⟩, h3⟩ := hu
          have := HostPat.meet_sound hp h1
          refine ⟨⟨⟨this.1, ?_⟩, ?_⟩, ⟨⟨this.2, ?_⟩, ?_⟩⟩ <;> omega

/-- A capability: a kind of host authority with a scope. -/
structure Capability where
  kind : Kind
  scope : Scope
  deriving DecidableEq, Repr

def Capability.covers (c : Capability) (k : Kind) (x : Subject) : Bool :=
  decide (c.kind = k) && c.scope.covers x

theorem Capability.covers_kind {c : Capability} {k : Kind} {x : Subject}
    (h : c.covers k x = true) : c.kind = k := by
  simp only [Capability.covers, Bool.and_eq_true, decide_eq_true_eq] at h
  exact h.1

/-- Delegation / intersection of two capabilities: same kind, narrowest scope. -/
def Capability.meet (c d : Capability) : Option Capability :=
  if c.kind = d.kind then (c.scope.meet d.scope).map fun s => ⟨c.kind, s⟩ else none

theorem Capability.meet_sound {c d e : Capability} {k : Kind} {x : Subject}
    (hm : c.meet d = some e) (he : e.covers k x = true) :
    c.covers k x = true ∧ d.covers k x = true := by
  unfold Capability.meet at hm
  split at hm
  · rename_i hk
    cases hs : c.scope.meet d.scope with
    | none => simp [hs] at hm
    | some s =>
      simp only [hs, Option.map_some, Option.some.injEq] at hm
      subst hm
      have hek := Capability.covers_kind he
      simp only [Capability.covers, Bool.and_eq_true, decide_eq_true_eq] at he ⊢
      have := Scope.meet_sound hs he.2
      refine ⟨⟨hek, this.1⟩, ⟨hk ▸ hek, this.2⟩⟩
  · cases hm

/-- A delegated capability never authorizes more than the delegator's
(nor more than the one it was narrowed with), and keeps the kind. -/
def Capability.delegate (parent child : Capability) : Option Capability := parent.meet child

theorem delegate_le {p c d : Capability} (hd : p.delegate c = some d) {k : Kind} {x : Subject}
    (h : d.covers k x = true) : p.covers k x = true ∧ c.covers k x = true :=
  Capability.meet_sound hd h

/-- A policy is a list of grants. -/
abbrev Policy := List Capability

def Policy.allows (G : Policy) (k : Kind) (x : Subject) : Bool := G.any (·.covers k x)

/-- Attenuate a policy by a limit: pairwise narrowest meets.  Can only remove
allowed requests. -/
def Policy.attenuate (G L : Policy) : Policy :=
  G.flatMap fun g => L.filterMap fun l => g.meet l

/-- **Attenuation is monotone**: whatever the attenuated policy allows, both
the original and the limit allow. -/
theorem attenuate_mono {G L : Policy} {k : Kind} {x : Subject}
    (h : (G.attenuate L).allows k x = true) : G.allows k x = true ∧ L.allows k x = true := by
  simp only [Policy.allows, Policy.attenuate, List.any_eq_true, List.mem_flatMap,
    List.mem_filterMap] at h ⊢
  obtain ⟨e, ⟨g, hg, l, hl, hm⟩, he⟩ := h
  have := Capability.meet_sound hm (by simpa using he)
  exact ⟨⟨g, hg, this.1⟩, ⟨l, hl, this.2⟩⟩

/-- Everything a run is asked for, allowed by the compilation policy, and
granted by the execution policy. -/
structure EffectiveAuthority where
  requested : Policy
  permitted : Policy
  granted : Policy
  deriving Repr

/-- Requested ∩ permitted ∩ granted, every entry with the narrowest scope. -/
def effective (R P G : Policy) : Policy :=
  R.flatMap fun r => P.flatMap fun p => G.filterMap fun g => (r.meet p).bind (·.meet g)

theorem effective_sound {R P G : Policy} {k : Kind} {x : Subject}
    (h : (effective R P G).allows k x = true) :
    R.allows k x = true ∧ P.allows k x = true ∧ G.allows k x = true := by
  simp only [Policy.allows, effective, List.any_eq_true, List.mem_flatMap,
    List.mem_filterMap] at h ⊢
  obtain ⟨e, ⟨r, hr, p, hp, g, hg, hm⟩, he⟩ := h
  cases hrp : r.meet p with
  | none => simp [hrp] at hm
  | some rp =>
    simp only [hrp, Option.bind_some] at hm
    have h1 := Capability.meet_sound hm (by simpa using he)
    have h2 := Capability.meet_sound hrp h1.1
    exact ⟨⟨r, hr, h2.1⟩, ⟨p, hp, h2.2⟩, ⟨g, hg, h1.2⟩⟩

theorem effective_nil_granted (R P : Policy) : effective R P [] = [] := by
  simp [effective]

/-- The host's decision on one request. -/
inductive Decision where
  | allow
  | deny (reason : String)
  deriving Repr

def Decision.isAllow : Decision → Bool
  | .allow => true
  | .deny _ => false

/-- Normalise a request's raw subject (parse path / destination). -/
def subjectOf (k : Kind) (arg : Value) : Except String Subject :=
  match rawSubject k arg with
  | none => .error "malformed host request argument"
  | some .unit => .ok .unit
  | some (.path p) => (parsePath p).map .path
  | some (.native p) => (parseNative p).map .path
  | some (.nativePair a b) =>
      match parseNative a, parseNative b with
      | .ok ca, .ok cb => .ok (.pair ca cb)
      | .error e, _ => .error e
      | _, .error e => .error e
  | some (.name h) => (parseHost h).map .name
  | some (.net h port) =>
      match parseHost h, parsePort port with
      | .ok host, some p => .ok (.net host p)
      | .error e, _ => .error e
      | _, none => .error "port out of range"

/-- **The runtime authority decision** (pure).  Allows only a known `host.*`
operation, with a well-formed argument whose normalised subject lies within
the effective authority. -/
def authorize (eff : EffectiveAuthority) (op : EffId) (arg : Value) : Decision :=
  if !isHostOp op then .deny "not a host operation"
  else match Kind.ofOp op with
    | none => .deny "unknown host operation"
    | some k =>
      match subjectOf k arg with
      | .error e => .deny e
      | .ok x =>
        if (effective eff.requested eff.permitted eff.granted).allows k x then .allow
        else .deny "not authorized by requested, permitted and granted authority"

/-- **Soundness / non-escalation.**  An allowed request is a known host
operation with a well-formed argument, and its normalised subject is covered by
each of the requested, the permitted and the granted authority. -/
theorem authorize_sound {eff : EffectiveAuthority} {op : EffId} {arg : Value}
    (h : (authorize eff op arg).isAllow = true) :
    ∃ k x, isHostOp op = true ∧ Kind.ofOp op = some k ∧ subjectOf k arg = .ok x ∧
      eff.requested.allows k x = true ∧ eff.permitted.allows k x = true ∧
      eff.granted.allows k x = true := by
  unfold authorize at h
  split at h
  · simp [Decision.isAllow] at h
  · rename_i hop
    split at h
    · simp [Decision.isAllow] at h
    · rename_i k hk
      split at h
      · simp [Decision.isAllow] at h
      · rename_i x hx
        split at h
        · rename_i hall
          have := effective_sound hall
          refine ⟨k, x, by simpa using hop, hk, hx, this⟩
        · simp [Decision.isAllow] at h

/-- **Default deny.**  With nothing granted, every request is denied. -/
theorem default_deny (R P : Policy) (op : EffId) (arg : Value) :
    (authorize ⟨R, P, []⟩ op arg).isAllow = false := by
  cases hc : (authorize ⟨R, P, []⟩ op arg).isAllow
  · rfl
  · have := authorize_sound hc
    obtain ⟨k, x, _, _, _, _, _, hg⟩ := this
    simp [Policy.allows] at hg

/-- The authority of a run whose policies are all empty. -/
def EffectiveAuthority.none : EffectiveAuthority := ⟨[], [], []⟩

theorem default_deny_none (op : EffId) (arg : Value) :
    (authorize EffectiveAuthority.none op arg).isAllow = false :=
  default_deny [] [] op arg

/-- **Non-host operations are never host authority**: whatever the policies, an
operation outside the reserved `host.` namespace is denied, so the real host
never answers it. -/
theorem non_host_denied (eff : EffectiveAuthority) {op : EffId} (h : isHostOp op = false)
    (arg : Value) : (authorize eff op arg).isAllow = false := by
  cases hc : (authorize eff op arg).isAllow
  · rfl
  · have := authorize_sound hc
    obtain ⟨_, _, h1, _⟩ := this
    rw [h] at h1
    cases h1

/-- Only known host operations are ever allowed. -/
theorem allow_known_host (eff : EffectiveAuthority) {op : EffId} {arg : Value}
    (h : (authorize eff op arg).isAllow = true) :
    isHostOp op = true ∧ ∃ k, Kind.ofOp op = some k := by
  obtain ⟨k, _, h1, h2, _⟩ := authorize_sound h
  exact ⟨h1, k, h2⟩

/-- **Attenuation end to end.**  If a run whose granted policy is `G`
attenuated by `L` is allowed a request, then `G` and `L` each allow it too. -/
theorem authorize_attenuate_sound {R P G L : Policy} {op : EffId} {arg : Value}
    (h : (authorize ⟨R, P, G.attenuate L⟩ op arg).isAllow = true) :
    ∃ k x, Kind.ofOp op = some k ∧ subjectOf k arg = .ok x ∧
      R.allows k x = true ∧ P.allows k x = true ∧ G.allows k x = true ∧ L.allows k x = true := by
  obtain ⟨k, x, _, h2, h3, h4, h5, h6⟩ := authorize_sound h
  have := attenuate_mono h6
  exact ⟨k, x, h2, h3, h4, h5, this.1, this.2⟩

/-- A capability of one kind never authorizes another kind. -/
theorem allows_kind {G : Policy} {k : Kind} {x : Subject} (h : G.allows k x = true) :
    ∃ c ∈ G, c.kind = k := by
  simp only [Policy.allows, List.any_eq_true] at h
  obtain ⟨c, hc, hk⟩ := h
  exact ⟨c, hc, Capability.covers_kind hk⟩

/-- **Outbound grants never authorize listening.**  A policy that holds only
`netConnect` capabilities allows no `netListen` request. -/
theorem outbound_never_listen {G : Policy} (hG : ∀ c ∈ G, c.kind = .netConnect) (x : Subject) :
    G.allows .netListen x = false := by
  cases h : G.allows .netListen x
  · rfl
  · obtain ⟨c, hc, hk⟩ := allows_kind h
    rw [hG c hc] at hk
    cases hk

/-- The explicitly supplied stdin / stdout channels.  The shell adds this to an
execution policy only when its caller supplied those channels. -/
def Policy.consoleChannels : Policy :=
  [⟨.consoleRead, .unscoped⟩, ⟨.consoleWrite, .unscoped⟩]

theorem consoleChannels_only_console :
    ∀ c ∈ Policy.consoleChannels, c.kind = .consoleRead ∨ c.kind = .consoleWrite := by
  intro c hc
  simp only [Policy.consoleChannels, List.mem_cons, List.not_mem_nil, or_false] at hc
  rcases hc with rfl | rfl <;> simp

/-! ### Requested authority of an entry point -/

/-- The latent effects of an entry point's type (an arrow's effect list). -/
def latentEffects : Ty → List EffId
  | .arrow _ e _ => e
  | _ => []

/-- Requested capabilities: one unrestricted-scope entry per known host
operation among the effect ids (non-host operations request no host
authority). -/
def requestedOf (effs : List EffId) : Policy :=
  effs.filterMap fun op => (Kind.ofOp op).map fun k => ⟨k, .any⟩

def requestedOfEntry (t : Ty) : Policy := requestedOf (latentEffects t)

/-- Every known host operation among the effects is requested for every subject. -/
theorem requestedOf_covers {effs : List EffId} {op : EffId} {k : Kind}
    (hop : op ∈ effs) (hk : Kind.ofOp op = some k) (x : Subject) :
    (requestedOf effs).allows k x = true := by
  simp only [Policy.allows, requestedOf, List.any_eq_true, List.mem_filterMap]
  exact ⟨⟨k, .any⟩, ⟨op, hop, by simp [hk]⟩, by simp [Capability.covers, Scope.covers]⟩

/-- Non-host effects request nothing. -/
theorem requestedOf_nonhost {effs : List EffId} (h : ∀ op ∈ effs, Kind.ofOp op = none) :
    requestedOf effs = [] := by
  unfold requestedOf
  rw [List.filterMap_eq_nil_iff]
  intro op hop
  simp [h op hop]

end Noema.Authority
