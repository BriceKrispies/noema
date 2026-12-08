import Noema.Authority.Scoped
import Noema.Authority.Manifest
import Noema.Graph.Hash
/-!
# Authority: how a Noema-built executable starts (WG-6427)

Owner decision (WG-6425): every Noema-built executable is default-deny for the file system and the
network, and reaches either only through explicit switches.  This module is the pure model of
startup; the C runtime (`codegen/runtime/noema_rt.c`: `nrt_take_switches`, `nrt_auth_done`) mirrors
it and `noema-startup-test` checks the two against each other.

* **Grants come only from switches.**  `startup` reads the command line (`parseArgs`): `--allow-read
  DIR`, `--allow-write DIR` and `--allow-net HOST:PORT` are turned into capabilities
  (`readGrants`, `writeGrants`, `netGrants`); any other `--allow-` argument is refused.  The grant
  set is a function of the arguments and the manifest and of nothing else: no environment, no
  default, no compiled-in root.  Without switches it is empty (`startup_no_switch_empty`).
* **The embedded authority manifest** (`manifestOf`) is what the build computes from the program's
  effect types and authority: the file and network capabilities that `requested` and `permitted`
  both allow, the most the program may ever be granted.  It is embedded in the executable and its
  rendering and hash go in the build record (`manifestRecord`).
* **A switch that exceeds the manifest refuses startup** with the named error
  `authority-manifest-exceeded` (`StartupError.exceedsManifest`).  A switch is admitted
  (`admit`) when every capability it grants for a kind the manifest mentions lies within the
  manifest (`Capability.within`: some manifest capability's meet with it is the capability itself),
  and at least one does; a capability of a kind the program never requests (for example
  `host.file.readbegin` under `--allow-read` for a program that only reads whole files) is dropped.
-/
namespace Noema.Authority

/-! ### Switches -/

inductive SwitchKind where
  | read | write | net
  deriving DecidableEq, Repr

def SwitchKind.flag : SwitchKind → String
  | .read => "--allow-read"
  | .write => "--allow-write"
  | .net => "--allow-net"

def flagKind? : String → Option SwitchKind
  | "--allow-read" => some .read
  | "--allow-write" => some .write
  | "--allow-net" => some .net
  | _ => none

/-- The capabilities of one switch and its value. -/
def switchGrants : SwitchKind → String → Except String Policy
  | .read, v => readGrants v
  | .write, v => writeGrants v
  | .net, v => netGrants v

/-- A switch as read from the command line: its kind, its value and the capabilities it grants. -/
structure Switch where
  kind : SwitchKind
  value : String
  grants : Policy
  deriving Repr

/-- The refusals of startup.  Each has a fixed text (`render`), which the C runtime prints. -/
inductive StartupError where
  | missingValue (flag : String)
  | unknownSwitch (arg : String)
  | malformed (flag value msg : String)
  | exceedsManifest (flag value : String)
  deriving DecidableEq, Repr

def StartupError.render : StartupError → String
  | .missingValue f => f ++ " needs a value"
  | .unknownSwitch a => "unknown access switch " ++ a
  | .malformed f v m => f ++ " " ++ v ++ ": " ++ m
  | .exceedsManifest f v =>
      "authority-manifest-exceeded: " ++ f ++ " " ++ v ++
      " asks for more than this executable's authority manifest allows"

/-- Read the access switches of a command line (without the program name).  Other arguments are
kept in order.  The first malformed switch in argument order is the error. -/
def parseArgs : List String → Except StartupError (List Switch × List String)
  | [] => .ok ([], [])
  | a :: rest =>
    match flagKind? a with
    | some k =>
      match rest with
      | [] => .error (.missingValue a)
      | v :: rest' =>
        match switchGrants k v with
        | .error m => .error (.malformed a v m)
        | .ok gs =>
          match parseArgs rest' with
          | .error e => .error e
          | .ok (sws, others) => .ok (⟨k, v, gs⟩ :: sws, others)
    | none =>
      if a.startsWith "--allow-" then .error (.unknownSwitch a)
      else
        match parseArgs rest with
        | .error e => .error e
        | .ok (sws, others) => .ok (sws, a :: others)

/-! ### The manifest -/

/-- The kinds the switches can grant. -/
def Kind.switchable (k : Kind) : Bool := k.isFile || k.isNetwork

/-- **The authority manifest** of a program: what its effect types request and its compilation
policy permits, for the switchable kinds, each with the narrowest scope.  It is the most the
program may ever be granted. -/
def manifestOf (R P : Policy) : Policy :=
  (R.flatMap fun r => P.filterMap fun p => r.meet p).filter (·.kind.switchable)

theorem manifestOf_sound {R P : Policy} {k : Kind} {x : Subject}
    (h : (manifestOf R P).allows k x = true) : R.allows k x = true ∧ P.allows k x = true := by
  simp only [Policy.allows, manifestOf, List.any_eq_true, List.mem_filter, List.mem_flatMap,
    List.mem_filterMap] at h ⊢
  obtain ⟨e, ⟨⟨r, hr, p, hp, hm⟩, _⟩, he⟩ := h
  have := Capability.meet_sound hm he
  exact ⟨⟨r, hr, this.1⟩, ⟨p, hp, this.2⟩⟩

/-- **The manifest bounds the effective authority.**  For a switchable kind, whatever the effective
authority of a run allows, the manifest allows, whatever was granted. -/
theorem effective_in_manifest {R P G : Policy} {k : Kind} {x : Subject} (hk : k.switchable = true)
    (h : (effective R P G).allows k x = true) : (manifestOf R P).allows k x = true := by
  simp only [Policy.allows, effective, manifestOf, List.any_eq_true, List.mem_flatMap,
    List.mem_filterMap, List.mem_filter] at h ⊢
  obtain ⟨e, ⟨r, hr, p, hp, g, hg, hm⟩, he⟩ := h
  cases hrp : r.meet p with
  | none => simp [hrp] at hm
  | some rp =>
    simp only [hrp, Option.bind_some] at hm
    have h1 := Capability.meet_sound hm he
    have hkind : rp.kind = k := Capability.covers_kind h1.1
    exact ⟨rp, ⟨⟨r, hr, p, hp, hrp⟩, by rw [hkind]; exact hk⟩, h1.1⟩

/-- The text embedded in the executable and recorded in the build record: the manifest's
deterministic rendering. -/
def manifestText (M : Policy) : String := M.render

/-- The build record entry of an embedded manifest: its text and the SHA-256 of that text. -/
def manifestRecord (M : Policy) : String :=
  "{\"authorityManifest\":" ++ manifestText M ++ ",\"authorityManifestSha256\":\"" ++
    Noema.Hash.sha256Hex (manifestText M).toUTF8.data.toList ++ "\"}"

/-! ### Admission -/

/-- A capability lies within the manifest when some manifest capability narrows to exactly it. -/
def Capability.within (c : Capability) (M : Policy) : Bool :=
  M.any fun m => m.meet c == some c

theorem Capability.within_covers {c : Capability} {M : Policy} (h : c.within M = true)
    {k : Kind} {x : Subject} (hc : c.covers k x = true) : M.allows k x = true := by
  simp only [Capability.within, List.any_eq_true, beq_iff_eq] at h
  obtain ⟨m, hm, hmeet⟩ := h
  have := Capability.meet_sound hmeet hc
  exact List.any_eq_true.2 ⟨m, hm, this.1⟩

def Policy.hasKind (M : Policy) (k : Kind) : Bool := M.any (·.kind == k)

/-- The capabilities of a switch that the manifest admits: those of a kind the manifest mentions,
all of which must lie within it, and at least one.  `none`: the switch exceeds the manifest. -/
def admit (M : Policy) (gs : Policy) : Option Policy :=
  let kept := gs.filter fun c => M.hasKind c.kind
  if !kept.isEmpty && kept.all (·.within M) then some kept else none

theorem admit_sub {M gs kept : Policy} (h : admit M gs = some kept) :
    (∀ c ∈ kept, c ∈ gs) ∧ (∀ c ∈ kept, c.within M = true) := by
  unfold admit at h
  simp only at h
  split at h
  · rename_i hc
    simp only [Option.some.injEq] at h
    subst h
    simp only [Bool.and_eq_true, Bool.not_eq_true', List.all_eq_true] at hc
    exact ⟨fun c hc' => (List.mem_filter.1 hc').1, hc.2⟩
  · cases h

/-- Admit every switch in order; the first one that exceeds the manifest is the error. -/
def admitAll (M : Policy) : List Switch → Except StartupError Policy
  | [] => .ok []
  | s :: ss =>
    match admit M s.grants with
    | none => .error (.exceedsManifest s.kind.flag s.value)
    | some g =>
      match admitAll M ss with
      | .error e => .error e
      | .ok r => .ok (g ++ r)

/-- **Startup.**  The grant set of a run from its command line and the embedded manifest, with the
arguments left over, or the refusal. -/
def startup (M : Policy) (args : List String) : Except StartupError (Policy × List String) :=
  match parseArgs args with
  | .error e => .error e
  | .ok (sws, rest) =>
    match admitAll M sws with
    | .error e => .error e
    | .ok G => .ok (G, rest)

/-! ### What startup guarantees -/

theorem admitAll_mem {M : Policy} {sws : List Switch} {G : Policy} (h : admitAll M sws = .ok G) :
    ∀ c ∈ G, (∃ s ∈ sws, c ∈ s.grants) ∧ c.within M = true := by
  induction sws generalizing G with
  | nil =>
    simp only [admitAll, Except.ok.injEq] at h
    subst h
    intro c hc
    cases hc
  | cons s ss ih =>
    simp only [admitAll] at h
    cases ha : admit M s.grants with
    | none => simp [ha] at h
    | some g =>
      simp only [ha] at h
      cases hr : admitAll M ss with
      | error e => simp [hr] at h
      | ok r =>
        simp only [hr, Except.ok.injEq] at h
        subst h
        intro c hc
        rcases List.mem_append.1 hc with hc | hc
        · obtain ⟨h1, h2⟩ := admit_sub ha
          exact ⟨⟨s, List.mem_cons_self, h1 c hc⟩, h2 c hc⟩
        · obtain ⟨⟨t, ht, hct⟩, hw⟩ := ih hr c hc
          exact ⟨⟨t, List.mem_cons_of_mem _ ht, hct⟩, hw⟩

theorem admitAll_admits {M : Policy} {sws : List Switch} {G : Policy} (h : admitAll M sws = .ok G) :
    ∀ s ∈ sws, ∃ g, admit M s.grants = some g := by
  induction sws generalizing G with
  | nil => intro s hs; cases hs
  | cons s ss ih =>
    simp only [admitAll] at h
    cases ha : admit M s.grants with
    | none => simp [ha] at h
    | some g =>
      simp only [ha] at h
      cases hr : admitAll M ss with
      | error e => simp [hr] at h
      | ok r =>
        intro t ht
        rcases List.mem_cons.1 ht with rfl | ht
        · exact ⟨g, ha⟩
        · exact ih hr t ht

/-- **Grants come only from switches, and only within the manifest.**  When startup succeeds, every
granted capability is a capability of some switch on the command line, and lies within the
manifest. -/
theorem startup_grants_from_switches {M : Policy} {args rest : List String} {G : Policy}
    (h : startup M args = .ok (G, rest)) :
    ∃ sws, parseArgs args = .ok (sws, rest) ∧
      ∀ c ∈ G, (∃ s ∈ sws, c ∈ s.grants) ∧ c.within M = true := by
  unfold startup at h
  cases hp : parseArgs args with
  | error e => simp [hp] at h
  | ok v =>
    obtain ⟨sws, rest'⟩ := v
    simp only [hp] at h
    cases ha : admitAll M sws with
    | error e => simp [ha] at h
    | ok G' =>
      simp only [ha, Except.ok.injEq, Prod.mk.injEq] at h
      obtain ⟨rfl, rfl⟩ := h
      exact ⟨sws, rfl, admitAll_mem ha⟩

/-- **The effective grant set is a subset of the manifest and of the switches.**  Whatever the
granted set allows, the manifest allows and some switch of the command line grants. -/
theorem startup_allows_bounded {M : Policy} {args rest : List String} {G : Policy}
    (h : startup M args = .ok (G, rest)) {k : Kind} {x : Subject} (ha : G.allows k x = true) :
    M.allows k x = true ∧ ∃ sws, parseArgs args = .ok (sws, rest) ∧
      ∃ s ∈ sws, s.grants.allows k x = true := by
  obtain ⟨sws, hp, hall⟩ := startup_grants_from_switches h
  simp only [Policy.allows, List.any_eq_true] at ha
  obtain ⟨c, hc, hcov⟩ := ha
  obtain ⟨⟨s, hs, hcs⟩, hw⟩ := hall c hc
  refine ⟨Capability.within_covers hw hcov, sws, hp, s, hs, ?_⟩
  simp only [Policy.allows, List.any_eq_true]
  exact ⟨c, hcs, hcov⟩

/-- The same for the effective authority of a run: whatever `effective` allows when the grants are
those of startup, the manifest and the switches allow too, as do the request and the compilation
policy. -/
theorem startup_effective_bounded {M R P : Policy} {args rest : List String} {G : Policy}
    (h : startup M args = .ok (G, rest)) {k : Kind} {x : Subject}
    (he : (effective R P G).allows k x = true) :
    R.allows k x = true ∧ P.allows k x = true ∧ M.allows k x = true ∧
      ∃ sws, parseArgs args = .ok (sws, rest) ∧ ∃ s ∈ sws, s.grants.allows k x = true := by
  obtain ⟨hr, hp, hg⟩ := effective_sound he
  obtain ⟨hm, hs⟩ := startup_allows_bounded h hg
  exact ⟨hr, hp, hm, hs⟩

/-- An argument that is not an access switch: it is none of the three switches and does not start
with `--allow-`. -/
def Plain (a : String) : Prop := flagKind? a = none ∧ a.startsWith "--allow-" = false

/-- A command line without access switches is passed on whole. -/
theorem parseArgs_no_switch : ∀ {args : List String}, (∀ a ∈ args, Plain a) →
    parseArgs args = .ok ([], args)
  | [], _ => rfl
  | a :: rest, h => by
    obtain ⟨hk, ha⟩ := h a List.mem_cons_self
    have hr := parseArgs_no_switch (fun b hb => h b (List.mem_cons_of_mem _ hb))
    simp only [parseArgs, hk, ha, hr]
    simp

/-- **No switches, no grants.**  Without an access switch the grant set is empty, whatever the
manifest, and the command line is passed on whole. -/
theorem startup_no_switch_empty {M : Policy} {args : List String}
    (h : ∀ a ∈ args, Plain a) : startup M args = .ok ([], args) := by
  simp [startup, parseArgs_no_switch h, admitAll]

/-- With no switch nothing is granted: the effective authority of the run allows nothing of any
kind, whatever the program requests and its policy permits. -/
theorem startup_no_switch_denies {M R P : Policy} {args : List String}
    (h : ∀ a ∈ args, Plain a) (k : Kind) (x : Subject) :
    ∃ G rest, startup M args = .ok (G, rest) ∧ (effective R P G).allows k x = false := by
  refine ⟨[], args, startup_no_switch_empty h, ?_⟩
  rw [effective_nil_granted]
  rfl

/-- **A switch that exceeds the manifest refuses startup.**  If the command line parses and some
switch has no admitted capability, startup is an error. -/
theorem startup_refuses_exceeding {M : Policy} {args : List String} {sws : List Switch}
    {rest : List String} (hp : parseArgs args = .ok (sws, rest))
    {s : Switch} (hs : s ∈ sws) (hx : admit M s.grants = none) : ∃ e, startup M args = .error e := by
  unfold startup
  rw [hp]
  simp only
  cases ha : admitAll M sws with
  | error e => exact ⟨e, rfl⟩
  | ok G =>
    obtain ⟨g, hg⟩ := admitAll_admits ha s hs
    rw [hx] at hg
    cases hg

/-- The error of an exceeding switch is the named one. -/
theorem exceeds_error_named (f v : String) :
    (StartupError.exceedsManifest f v).render =
      "authority-manifest-exceeded: " ++ f ++ " " ++ v ++
      " asks for more than this executable's authority manifest allows" := rfl

/-- A read switch asks for read access only, a write switch for write access only, and a network
switch never for listening: no switch grants a kind outside its family. -/
theorem readGrants_kinds {d : String} {G : Policy} (h : readGrants d = .ok G) :
    ∀ c ∈ G, c.kind = .fileRead ∨ c.kind = .fileReadBegin ∨ c.kind = .fileMeta ∨ c.kind = .fileList := by
  unfold readGrants at h
  simp only [List.mapM_cons, List.mapM_nil] at h
  cases h1 : fileGrant .fileRead d with
  | error e => simp [h1, bind, Except.bind] at h
  | ok c1 =>
    cases h2 : fileGrant .fileReadBegin d with
    | error e => simp [h1, h2, bind, Except.bind] at h
    | ok c2 =>
      cases h3 : fileGrant .fileMeta d with
      | error e => simp [h1, h2, h3, bind, Except.bind] at h
      | ok c3 =>
        cases h4 : fileGrant .fileList d with
        | error e => simp [h1, h2, h3, h4, bind, Except.bind] at h
        | ok c4 =>
          simp only [h1, h2, h3, h4, bind, Except.bind, pure, Except.pure, Except.ok.injEq] at h
          subst h
          intro c hc
          simp only [List.mem_cons, List.not_mem_nil, or_false] at hc
          rcases hc with rfl | rfl | rfl | rfl
          · exact Or.inl (fileGrant_scope h1).2.1
          · exact Or.inr (Or.inl (fileGrant_scope h2).2.1)
          · exact Or.inr (Or.inr (Or.inl (fileGrant_scope h3).2.1))
          · exact Or.inr (Or.inr (Or.inr (fileGrant_scope h4).2.1))

theorem writeGrants_kinds {d : String} {G : Policy} (h : writeGrants d = .ok G) :
    ∀ c ∈ G, c.kind = .fileWrite ∨ c.kind = .fileMove ∨ c.kind = .fileRemove := by
  unfold writeGrants at h
  simp only [List.mapM_cons, List.mapM_nil] at h
  cases h1 : fileGrant .fileWrite d with
  | error e => simp [h1, bind, Except.bind] at h
  | ok c1 =>
    cases h2 : fileGrant .fileMove d with
    | error e => simp [h1, h2, bind, Except.bind] at h
    | ok c2 =>
      cases h3 : fileGrant .fileRemove d with
      | error e => simp [h1, h2, h3, bind, Except.bind] at h
      | ok c3 =>
        simp only [h1, h2, h3, bind, Except.bind, pure, Except.pure, Except.ok.injEq] at h
        subst h
        intro c hc
        simp only [List.mem_cons, List.not_mem_nil, or_false] at hc
        rcases hc with rfl | rfl | rfl
        · exact Or.inl (fileGrant_scope h1).2.1
        · exact Or.inr (Or.inl (fileGrant_scope h2).2.1)
        · exact Or.inr (Or.inr (fileGrant_scope h3).2.1)

end Noema.Authority
