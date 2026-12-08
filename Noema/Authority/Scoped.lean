import Noema.Authority.Policy
/-!
# Authority: path-scoped file grants and host:port network grants (WG-6426)

Owner decision (WG-6308): every Noema-built executable is default-deny for the file system and the
network, and reaches either only through explicit grants.  This module is the pure model of those
grants; the C executor (`codegen/runtime/noema_rt.c`, `noema_fx_file.c`) and the command gate
(`Noema.Gate.Filter`, `ffi/gate`) enforce the same checks.

* **File kinds** (`host.file.read`, `.write`, `.move`, `.remove`, `.readbegin`, `.meta`, `.list`) have a *native path*
  subject (a move has two).  A grant is `⟨kind, .path root⟩` with `root` accepted by `parseNative`
  (`fileGrant`): the request is covered only when `parseNative` accepts it and `root` is a prefix of
  its components (`..` escapes, alternate data streams, device paths, UNC without a UNC root, and
  relative paths are refused by the parser).  `--allow-read DIR` grants `readGrants`, `--allow-write
  DIR` grants `writeGrants`.  A link or junction that leads out of a root is not visible to the
  lexical check: the executor verifies the final path of what it opened (SECURITY.md).
* **Network kinds** (`host.net.connect`, `.listen`, `.resolve`) have the destination `host:port` as
  subject and are covered by `.net pat lo hi` scopes only.  `--allow-net HOST:PORT` grants `netGrants`
  (connect to that exact port, resolve that host; never listen).  There is no network executor: the
  runtime answers a network request that is authorized with a refusal, and one without a matching
  grant is denied before that.
* **Operator flags.**  A file kind granted with a scope other than a path root (`.any`, the
  whole-filesystem authority of the old unit subject, or `.unscoped`) is dropped by `forOperator`
  unless the operator sets `allowUnscopedFiles` (and likewise `allowUnscopedNet` for the network).
  Both flags are off by default.
-/
namespace Noema.Authority

/-- The kinds that name native paths. -/
def Kind.isFile : Kind → Bool
  | .fileRead | .fileWrite | .fileMove | .fileRemove | .fileReadBegin | .fileMeta | .fileList => true
  | _ => false

/-- The kinds that name a network destination. -/
def Kind.isNetwork : Kind → Bool
  | .netConnect | .netListen | .netResolve => true
  | _ => false

/-! ### Grants from switches -/

/-- A file grant for one kind on one native root (`parseNative` accepts the root). -/
def fileGrant (k : Kind) (root : String) : Except String Capability :=
  if k.isFile then (parseNative root).map fun r => ⟨k, .path r⟩
  else .error "not a file kind"

/-- `--allow-read DIR`: read (whole, ranged, asynchronous), metadata and listing (WG-6519) under `DIR`. -/
def readGrants (dir : String) : Except String Policy :=
  [Kind.fileRead, .fileReadBegin, .fileMeta, .fileList].mapM (fileGrant · dir)

/-- `--allow-write DIR`: write, move and remove under `DIR`. -/
def writeGrants (dir : String) : Except String Policy :=
  [Kind.fileWrite, .fileMove, .fileRemove].mapM (fileGrant · dir)

theorem fileGrant_scope {k : Kind} {root : String} {c : Capability}
    (h : fileGrant k root = .ok c) :
    k.isFile = true ∧ c.kind = k ∧ ∃ r, parseNative root = .ok r ∧ c.scope = .path r := by
  unfold fileGrant at h
  split at h
  · rename_i hk
    cases hp : parseNative root with
    | error e => simp [hp, Except.map] at h
    | ok r =>
      simp only [hp, Except.map, Except.ok.injEq] at h
      subst h
      exact ⟨hk, rfl, r, rfl, rfl⟩
  · cases h

/-- Split `HOST:PORT` (`[v6]:PORT` for IPv6). -/
def splitHostPort (s : String) : Option (String × String) :=
  if s.startsWith "[" then
    match s.splitOn "]:" with
    | [h, p] => some (h ++ "]", p)
    | _ => none
  else
    match s.splitOn ":" with
    | [h, p] => some (h, p)
    | _ => none

/-- A canonical decimal port: digits only, no leading zero, 1 to 65535. -/
def parsePortText (p : String) : Option Nat :=
  match p.toNat? with
  | some n => if !p.isEmpty && p.all Char.isDigit && toString n == p then parsePort (Int.ofNat n) else none
  | none => none

/-- `--allow-net HOST:PORT`: the destination as a rule and a port.  `*.domain` is the suffix rule
(never loopback, private or IPv6 destinations); anything else is that exact canonical host. -/
def parseNetGrant (s : String) : Except String (HostPat × Nat) :=
  match splitHostPort s with
  | none => .error "expected HOST:PORT"
  | some (h, p) =>
    match parsePortText p with
    | none => .error "port must be a decimal number from 1 to 65535"
    | some port =>
      if h.startsWith "*." then
        match parseHost (h.drop 2).toString with
        | .ok (.name rl) => .ok (.suffix rl, port)
        | _ => .error "a wildcard host must be *.name"
      else (parseHost h).map fun host => (.exact host, port)

/-- The capabilities of `--allow-net HOST:PORT`: connect to that port, resolve that host.  Never
listen. -/
def netGrants (s : String) : Except String Policy :=
  (parseNetGrant s).map fun (pat, port) =>
    [⟨.netConnect, .net pat port port⟩, ⟨.netResolve, .net pat 0 65535⟩]

theorem netGrants_no_listen {s : String} {G : Policy} (h : netGrants s = .ok G) :
    ∀ c ∈ G, c.kind ≠ .netListen := by
  unfold netGrants at h
  cases hp : parseNetGrant s with
  | error e => simp [hp, Except.map] at h
  | ok v =>
    simp only [hp, Except.map, Except.ok.injEq] at h
    subst h
    intro c hc
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hc
    rcases hc with rfl | rfl <;> simp

/-! ### Operator flags -/

/-- What the operator may switch on explicitly; everything is off by default. -/
structure OperatorFlags where
  /-- admit file kinds granted with `.any` or `.unscoped` (whole-filesystem authority) -/
  allowUnscopedFiles : Bool := false
  /-- admit network kinds granted with `.any` or `.unscoped` (every destination) -/
  allowUnscopedNet : Bool := false
  deriving DecidableEq, Repr

/-- A capability is *scoped* when a file kind carries a path root and a network kind a `.net` rule;
a file or network kind with any other scope is admitted only by the matching flag.  Other kinds are
not the business of the flags. -/
def Capability.scoped (f : OperatorFlags) (c : Capability) : Bool :=
  if c.kind.isFile then
    match c.scope with
    | .path _ => true
    | _ => f.allowUnscopedFiles
  else if c.kind.isNetwork then
    match c.scope with
    | .net _ _ _ => true
    | _ => f.allowUnscopedNet
  else true

/-- The grants the operator's flags admit.  It only removes capabilities. -/
def Policy.forOperator (f : OperatorFlags) (G : Policy) : Policy := G.filter (·.scoped f)

theorem forOperator_mem {f : OperatorFlags} {G : Policy} {c : Capability}
    (h : c ∈ G.forOperator f) : c ∈ G ∧ c.scoped f = true := by
  simpa [Policy.forOperator] using h

/-- **Operator filtering only removes authority.** -/
theorem forOperator_allows {f : OperatorFlags} {G : Policy} {k : Kind} {x : Subject}
    (h : (G.forOperator f).allows k x = true) : G.allows k x = true := by
  simp only [Policy.allows, List.any_eq_true] at h ⊢
  obtain ⟨c, hc, hk⟩ := h
  exact ⟨c, (forOperator_mem hc).1, hk⟩

/-- **Unit-subject file kinds are refused by default.**  With the default flags no file capability
survives unless it is scoped to a path root, and no network capability unless it is scoped to a
destination rule. -/
theorem forOperator_default_scoped {G : Policy} :
    ∀ c ∈ G.forOperator {}, (c.kind.isFile = true → ∃ r, c.scope = .path r) ∧
      (c.kind.isNetwork = true → ∃ p lo hi, c.scope = .net p lo hi) := by
  intro c hc
  have := (forOperator_mem hc).2
  unfold Capability.scoped at this
  have hnn : c.kind.isFile = true → c.kind.isNetwork = false := by
    cases c.kind <;> simp [Kind.isFile, Kind.isNetwork]
  constructor
  · intro hf
    simp only [hf, ↓reduceIte] at this
    cases hs : c.scope <;> rw [hs] at this <;> simp_all
  · intro hn
    have hf : c.kind.isFile = false := by
      cases hk : c.kind <;> simp_all [Kind.isFile, Kind.isNetwork]
    simp only [hf, hn, Bool.false_eq_true, ↓reduceIte] at this
    cases hs : c.scope <;> rw [hs] at this <;> simp_all

/-! ### A request outside every granted root or host is refused -/

/-- Under file grants that are all path roots, an allowed file request is covered by one root. -/
theorem allows_scoped_file {G : Policy}
    (hG : ∀ c ∈ G, c.kind.isFile = true → ∃ r, c.scope = .path r)
    {k : Kind} (hk : k.isFile = true) {x : Subject} (h : G.allows k x = true) :
    ∃ c ∈ G, c.kind = k ∧ ∃ r, c.scope = .path r ∧ (Scope.path r).covers x = true := by
  simp only [Policy.allows, List.any_eq_true] at h
  obtain ⟨c, hc, hcov⟩ := h
  have hck := Capability.covers_kind hcov
  obtain ⟨r, hr⟩ := hG c hc (hck ▸ hk)
  refine ⟨c, hc, hck, r, hr, ?_⟩
  simp only [Capability.covers, Bool.and_eq_true, decide_eq_true_eq, hr] at hcov
  exact hcov.2

/-- Under network grants that are all destination rules, an allowed network request is covered by
one rule. -/
theorem allows_scoped_net {G : Policy}
    (hG : ∀ c ∈ G, c.kind.isNetwork = true → ∃ pat lo hi, c.scope = .net pat lo hi)
    {k : Kind} (hk : k.isNetwork = true) {x : Subject} (h : G.allows k x = true) :
    ∃ c ∈ G, c.kind = k ∧ ∃ pat lo hi, c.scope = .net pat lo hi ∧
      (Scope.net pat lo hi).covers x = true := by
  simp only [Policy.allows, List.any_eq_true] at h
  obtain ⟨c, hc, hcov⟩ := h
  have hck := Capability.covers_kind hcov
  obtain ⟨pat, lo, hi, hr⟩ := hG c hc (hck ▸ hk)
  refine ⟨c, hc, hck, pat, lo, hi, hr, ?_⟩
  simp only [Capability.covers, Bool.and_eq_true, decide_eq_true_eq, hr] at hcov
  exact hcov.2

/-- **File requests outside every granted root are refused** (`default_deny` extended).  If the
request's path is accepted by `parseNative` and lies in no granted root of its kind, `authorize`
denies it; if `parseNative` refuses it, `authorize` denies it too (`authorize_file_unparsed`). -/
theorem authorize_file_outside_refused {eff : EffectiveAuthority} {op : EffId} {arg : Value}
    {k : Kind} {p : String} (hk : Kind.ofOp op = some k) (hf : k.isFile = true)
    (hraw : rawSubject k arg = some (.native p))
    (hG : ∀ c ∈ eff.granted, c.kind.isFile = true → ∃ r, c.scope = .path r)
    (hout : ∀ c ∈ eff.granted, c.kind = k → ∀ r, c.scope = .path r →
      ∀ cs, parseNative p = .ok cs → withinScope r cs = false) :
    (authorize eff op arg).isAllow = false := by
  cases hc : (authorize eff op arg).isAllow
  · rfl
  · exfalso
    obtain ⟨k', x, _, hk', hx, _, _, hgr⟩ := authorize_sound hc
    rw [hk] at hk'
    obtain rfl := Option.some.inj hk'
    unfold subjectOf at hx
    rw [hraw] at hx
    cases hp : parseNative p with
    | error e => simp [hp, Except.map] at hx
    | ok cs =>
      simp only [hp, Except.map, Except.ok.injEq] at hx
      subst hx
      obtain ⟨c, hcg, hck, r, hr, hcov⟩ := allows_scoped_file hG hf hgr
      have := hout c hcg hck r hr cs hp
      simp only [Scope.covers] at hcov
      rw [this] at hcov
      cases hcov

/-- A file request whose path `parseNative` refuses is denied, whatever is granted. -/
theorem authorize_file_unparsed {eff : EffectiveAuthority} {op : EffId} {arg : Value}
    {k : Kind} {p : String} (hk : Kind.ofOp op = some k)
    (hraw : rawSubject k arg = some (.native p)) {e : String} (hp : parseNative p = .error e) :
    (authorize eff op arg).isAllow = false := by
  cases hc : (authorize eff op arg).isAllow
  · rfl
  · exfalso
    obtain ⟨k', x, _, hk', hx, _⟩ := authorize_sound hc
    rw [hk] at hk'
    obtain rfl := Option.some.inj hk'
    unfold subjectOf at hx
    rw [hraw] at hx
    simp [hp, Except.map] at hx

/-- **Moves.**  Both paths of a move must lie in one granted root. -/
theorem authorize_move_outside_refused {eff : EffectiveAuthority} {op : EffId} {arg : Value}
    {k : Kind} {a b : String} (hk : Kind.ofOp op = some k) (hf : k.isFile = true)
    (hraw : rawSubject k arg = some (.nativePair a b))
    (hG : ∀ c ∈ eff.granted, c.kind.isFile = true → ∃ r, c.scope = .path r)
    (hout : ∀ c ∈ eff.granted, c.kind = k → ∀ r, c.scope = .path r →
      ∀ ca cb, parseNative a = .ok ca → parseNative b = .ok cb →
        (withinScope r ca && withinScope r cb) = false) :
    (authorize eff op arg).isAllow = false := by
  cases hc : (authorize eff op arg).isAllow
  · rfl
  · exfalso
    obtain ⟨k', x, _, hk', hx, _, _, hgr⟩ := authorize_sound hc
    rw [hk] at hk'
    obtain rfl := Option.some.inj hk'
    unfold subjectOf at hx
    rw [hraw] at hx
    cases hpa : parseNative a with
    | error e => simp [hpa] at hx
    | ok ca =>
      cases hpb : parseNative b with
      | error e => simp [hpa, hpb] at hx
      | ok cb =>
        simp only [hpa, hpb, Except.ok.injEq] at hx
        subst hx
        obtain ⟨c, hcg, hck, r, hr, hcov⟩ := allows_scoped_file hG hf hgr
        have := hout c hcg hck r hr ca cb hpa hpb
        simp only [Scope.covers] at hcov
        rw [this] at hcov
        cases hcov

/-- **Network requests outside every granted host:port are refused.**  A `connect` or `listen`
request whose destination is accepted by `parseHost`/`parsePort` and admitted by no granted rule of
its kind is denied. -/
theorem authorize_net_outside_refused {eff : EffectiveAuthority} {op : EffId} {arg : Value}
    {k : Kind} {h : String} {port : Int} (hk : Kind.ofOp op = some k) (hn : k.isNetwork = true)
    (hraw : rawSubject k arg = some (.net h port))
    (hG : ∀ c ∈ eff.granted, c.kind.isNetwork = true → ∃ pat lo hi, c.scope = .net pat lo hi)
    (hout : ∀ c ∈ eff.granted, c.kind = k → ∀ pat lo hi, c.scope = .net pat lo hi →
      ∀ host n, parseHost h = .ok host → parsePort port = some n →
        (pat.admits host && decide (lo ≤ n) && decide (n ≤ hi)) = false) :
    (authorize eff op arg).isAllow = false := by
  cases hc : (authorize eff op arg).isAllow
  · rfl
  · exfalso
    obtain ⟨k', x, _, hk', hx, _, _, hgr⟩ := authorize_sound hc
    rw [hk] at hk'
    obtain rfl := Option.some.inj hk'
    unfold subjectOf at hx
    rw [hraw] at hx
    cases hph : parseHost h with
    | error e => simp [hph] at hx
    | ok host =>
      cases hpp : parsePort port with
      | none => simp [hph, hpp] at hx
      | some n =>
        simp only [hph, hpp, Except.ok.injEq] at hx
        subst hx
        obtain ⟨c, hcg, hck, pat, lo, hi, hr, hcov⟩ := allows_scoped_net hG hn hgr
        have := hout c hcg hck pat lo hi hr host n hph hpp
        simp only [Scope.covers] at hcov
        rw [this] at hcov
        cases hcov

/-- A network request that holds no grant of its kind is denied (the empty-grant case of the above,
for any granted set without that kind). -/
theorem authorize_net_no_grant {eff : EffectiveAuthority} {op : EffId} {arg : Value} {k : Kind}
    (hk : Kind.ofOp op = some k) (hno : ∀ c ∈ eff.granted, c.kind ≠ k) :
    (authorize eff op arg).isAllow = false := by
  cases hc : (authorize eff op arg).isAllow
  · rfl
  · exfalso
    obtain ⟨k', x, _, hk', _, _, _, hgr⟩ := authorize_sound hc
    rw [hk] at hk'
    obtain rfl := Option.some.inj hk'
    obtain ⟨c, hcg, hck⟩ := allows_kind hgr
    exact hno c hcg hck

/-- **Containment of an allowed file request.**  When every granted file root is a root accepted by
`parseNative` (as `fileGrant` makes them), an allowed single-path request is exactly a granted root
followed by strict components: no `..`, no stream, no device name. -/
theorem authorize_file_contained {eff : EffectiveAuthority} {op : EffId} {arg : Value}
    {k : Kind} {p : String} (hk : Kind.ofOp op = some k) (hf : k.isFile = true)
    (hraw : rawSubject k arg = some (.native p))
    (hG : ∀ c ∈ eff.granted, c.kind.isFile = true → ∃ rs r, parseNative rs = .ok r ∧ c.scope = .path r)
    (h : (authorize eff op arg).isAllow = true) :
    ∃ c ∈ eff.granted, c.kind = k ∧ ∃ rs r cs suffix, parseNative rs = .ok r ∧ c.scope = .path r ∧
      parseNative p = .ok cs ∧ cs = r ++ suffix ∧ ∀ s ∈ suffix, StrictComp s := by
  obtain ⟨k', x, _, hk', hx, _, _, hgr⟩ := authorize_sound h
  rw [hk] at hk'
  obtain rfl := Option.some.inj hk'
  unfold subjectOf at hx
  rw [hraw] at hx
  cases hp : parseNative p with
  | error e => simp [hp, Except.map] at hx
  | ok cs =>
    simp only [hp, Except.map, Except.ok.injEq] at hx
    subst hx
    have hG' : ∀ c ∈ eff.granted, c.kind.isFile = true → ∃ r, c.scope = .path r :=
      fun c hc hcf => by obtain ⟨_, r, _, hr⟩ := hG c hc hcf; exact ⟨r, hr⟩
    obtain ⟨c, hcg, hck, r, hr, hcov⟩ := allows_scoped_file hG' hf hgr
    obtain ⟨rs, r', hrs, hr'⟩ := hG c hcg (hck ▸ hf)
    rw [hr] at hr'
    obtain rfl := Scope.path.inj hr'
    simp only [Scope.covers] at hcov
    obtain ⟨suffix, hs, hsc⟩ := parseNative_within hrs hp hcov
    exact ⟨c, hcg, hck, rs, r, cs, suffix, hrs, hr, rfl, hs, hsc⟩

/-! ### Attenuation -/

/-- A narrower root attenuates a wider one to the narrower. -/
theorem meet_path_narrower {r r' : List String} (h : r <+: r') :
    Scope.meet (.path r) (.path r') = some (.path r') := by
  simp [Scope.meet, h]

/-- **Attenuation is monotone for file grants.**  A request allowed by the attenuation of a granted
file policy by a limit lies in a root of the grant *and* in a root of the limit. -/
theorem attenuate_file_in_both_roots {G L : Policy}
    (hG : ∀ c ∈ G, c.kind.isFile = true → ∃ r, c.scope = .path r)
    (hL : ∀ c ∈ L, c.kind.isFile = true → ∃ r, c.scope = .path r)
    {k : Kind} (hk : k.isFile = true) {x : Subject} (h : (G.attenuate L).allows k x = true) :
    (∃ c ∈ G, c.kind = k ∧ ∃ r, c.scope = .path r ∧ (Scope.path r).covers x = true) ∧
    (∃ c ∈ L, c.kind = k ∧ ∃ r, c.scope = .path r ∧ (Scope.path r).covers x = true) := by
  obtain ⟨h1, h2⟩ := attenuate_mono h
  exact ⟨allows_scoped_file hG hk h1, allows_scoped_file hL hk h2⟩

/-- The same for network grants. -/
theorem attenuate_net_in_both_rules {G L : Policy}
    (hG : ∀ c ∈ G, c.kind.isNetwork = true → ∃ pat lo hi, c.scope = .net pat lo hi)
    (hL : ∀ c ∈ L, c.kind.isNetwork = true → ∃ pat lo hi, c.scope = .net pat lo hi)
    {k : Kind} (hk : k.isNetwork = true) {x : Subject} (h : (G.attenuate L).allows k x = true) :
    (∃ c ∈ G, c.kind = k ∧ ∃ pat lo hi, c.scope = .net pat lo hi ∧ (Scope.net pat lo hi).covers x = true) ∧
    (∃ c ∈ L, c.kind = k ∧ ∃ pat lo hi, c.scope = .net pat lo hi ∧ (Scope.net pat lo hi).covers x = true) := by
  obtain ⟨h1, h2⟩ := attenuate_mono h
  exact ⟨allows_scoped_net hG hk h1, allows_scoped_net hL hk h2⟩

/-- **No listening without a listen grant.**  A policy built from `netGrants` allows no
`host.net.listen` request. -/
theorem netGrants_never_listen {s : String} {G : Policy} (h : netGrants s = .ok G) (x : Subject) :
    G.allows .netListen x = false := by
  cases hc : G.allows .netListen x
  · rfl
  · obtain ⟨c, hcg, hck⟩ := allows_kind hc
    exact absurd hck (netGrants_no_listen h c hcg)

/-! ### The authority of the nyn executor parts -/

/-- The kinds of the file family: their grants are path roots, given by the operator at run time. -/
def executorFileKinds : List Kind :=
  [.fileRead, .fileWrite, .fileMove, .fileRemove, .fileReadBegin]

/-- The kinds that carry no path: the standard streams, the poll of finished reads and the
memory-descriptor requests of nyn's protocol (unit subject). -/
def executorUnitKinds : List Kind := [.fileReadPoll, .streamWrite, .memRead, .memBlock]

/-- What the executor parts request and are permitted: any root for the file kinds. -/
def executorRequested : Policy :=
  executorFileKinds.map (fun k => (⟨k, .any⟩ : Capability)) ++
    executorUnitKinds.map (fun k => (⟨k, .unscoped⟩ : Capability))

/-- What the executor parts are *compiled* with granted: no file root at all.  The roots (the
valley's world, shader directory and output or serve directory) arrive at run time as
`--allow-read DIR` / `--allow-write DIR` (`nrt_allow_read`, `nrt_allow_write`), so a part started
without them can read and write nothing. -/
def executorGranted : Policy :=
  executorUnitKinds.map (fun k => (⟨k, .unscoped⟩ : Capability))

/-- **The executor is compiled without file authority.**  Nothing it is compiled to hold lets it
touch a file: with only the compiled grant, no file request is allowed. -/
theorem executor_no_file_authority {k : Kind} (hk : k.isFile = true) (x : Subject) :
    (effective executorRequested executorRequested executorGranted).allows k x = false := by
  cases h : (effective executorRequested executorRequested executorGranted).allows k x
  · rfl
  · exfalso
    obtain ⟨_, _, hg⟩ := effective_sound h
    obtain ⟨c, hc, hck⟩ := allows_kind hg
    simp only [executorGranted, List.mem_map] at hc
    obtain ⟨k', hk', rfl⟩ := hc
    subst hck
    simp [executorUnitKinds] at hk'
    rcases hk' with rfl | rfl | rfl | rfl <;> simp [Kind.isFile] at hk

/-- The operator's flags applied to an effective authority: only the granted policy is filtered. -/
def EffectiveAuthority.forOperator (f : OperatorFlags) (e : EffectiveAuthority) : EffectiveAuthority :=
  ⟨e.requested, e.permitted, e.granted.forOperator f⟩

/-- A larger granted policy allows whatever a smaller one does, in `effective`. -/
theorem effective_mono_granted {R P G G' : Policy} (hsub : ∀ c ∈ G', c ∈ G) {k : Kind} {x : Subject}
    (h : (effective R P G').allows k x = true) : (effective R P G).allows k x = true := by
  simp only [Policy.allows, effective, List.any_eq_true, List.mem_flatMap, List.mem_filterMap] at h ⊢
  obtain ⟨e, ⟨r, hr, p, hp, g, hg, hm⟩, he⟩ := h
  exact ⟨e, ⟨r, hr, p, hp, g, hsub g hg, hm⟩, he⟩

/-- Filtering by the operator's flags never allows a request the unfiltered authority denies. -/
theorem forOperator_authorize_sound {f : OperatorFlags} {eff : EffectiveAuthority} {op : EffId}
    {arg : Value} (h : (authorize (eff.forOperator f) op arg).isAllow = true) :
    (authorize eff op arg).isAllow = true := by
  obtain ⟨k, x, h1, h2, h3, _⟩ := authorize_sound h
  have heff : (effective eff.requested eff.permitted eff.granted).allows k x = true := by
    unfold authorize at h
    simp only [h1, h2, h3, Bool.not_true, Bool.false_eq_true, ↓reduceIte] at h
    split at h
    · rename_i hall
      exact effective_mono_granted (fun c hc => (forOperator_mem hc).1) hall
    · simp [Decision.isAllow] at h
  unfold authorize
  simp [h1, h2, h3, heff, Decision.isAllow]

end Noema.Authority
