import Noema.Authority.Policy
/-!
# Authority: the authority manifest

Every produced executable carries an `AuthorityManifest`: the five capability
sets of SPEC §6 (required, requested, permitted, granted, enforced), the
resource limits of the run, and the identities needed to reproduce and audit
it.  `defaultManifest` denies everything.  `render` is a pure deterministic
text rendering (JSON syntax, keys in a fixed order, no whitespace).
-/
namespace Noema.Authority

/-- Resource limits of a run.  `processes = 0` forbids spawning processes. -/
structure Limits where
  steps : Nat
  memoryBytes : Nat
  wallClockMs : Nat
  processes : Nat
  deriving DecidableEq, Repr

inductive VerifStatus where
  | notVerified | verified | failed
  deriving DecidableEq, Repr

/-- Summary of what was verified about the artifact. -/
structure VerifSummary where
  status : VerifStatus
  provenTheorems : Nat
  openItems : Nat
  deriving DecidableEq, Repr

structure AuthorityManifest where
  /-- what the program cannot work without (declared by its author) -/
  required : Policy
  /-- effect operations reachable from the entry point -/
  requested : Policy
  /-- allowed by the compilation policy -/
  permitted : Policy
  /-- allowed by the execution policy -/
  granted : Policy
  /-- what the runtime / sandbox actually enforces -/
  enforced : Policy
  limits : Limits
  executionPolicy : String
  semanticRevision : String
  compilerRevision : String
  verification : VerifSummary
  artifactId : String
  deriving Repr

/-- Everything denied: no grants anywhere, no processes, finite limits. -/
def defaultManifest : AuthorityManifest where
  required := []
  requested := []
  permitted := []
  granted := []
  enforced := []
  limits := ⟨1000000, 67108864, 10000, 0⟩
  executionPolicy := "deny-all"
  semanticRevision := ""
  compilerRevision := ""
  verification := ⟨.notVerified, 0, 0⟩
  artifactId := ""

def AuthorityManifest.authority (m : AuthorityManifest) : EffectiveAuthority :=
  ⟨m.requested, m.permitted, m.granted⟩

/-- **The default manifest grants nothing** and forbids processes; every
request is denied under its authority. -/
theorem defaultManifest_grants_nothing :
    defaultManifest.required = [] ∧ defaultManifest.requested = [] ∧
    defaultManifest.permitted = [] ∧ defaultManifest.granted = [] ∧
    defaultManifest.enforced = [] ∧ defaultManifest.limits.processes = 0 ∧
    ∀ op arg, (authorize defaultManifest.authority op arg).isAllow = false :=
  ⟨rfl, rfl, rfl, rfl, rfl, rfl, fun op arg => default_deny_none op arg⟩

/-! ### Rendering -/

def hexDigit (n : Nat) : Char :=
  if n < 10 then Char.ofNat (48 + n) else Char.ofNat (87 + n)

def jsonEscChar (c : Char) : String :=
  if c = '"' then "\\\""
  else if c = '\\' then "\\\\"
  else if c = '\n' then "\\n"
  else if c = '\r' then "\\r"
  else if c = '\t' then "\\t"
  else if c.toNat < 32 then
    "\\u00" ++ (hexDigit (c.toNat / 16)).toString ++ (hexDigit (c.toNat % 16)).toString
  else c.toString

def jsonStr (s : String) : String :=
  "\"" ++ s.foldl (fun acc c => acc ++ jsonEscChar c) "" ++ "\""

def jsonList (xs : List String) : String := "[" ++ ",".intercalate xs ++ "]"

def Host.renderJson : Host → String
  | h => jsonStr h.render

def HostPat.render : HostPat → String
  | .exact h => "{\"exact\":" ++ jsonStr h.render ++ "}"
  | .suffix rl => "{\"suffix\":" ++ jsonStr (".".intercalate rl.reverse) ++ "}"
  | .anyPublic => "{\"anyPublic\":true}"

def Scope.render : Scope → String
  | .any => "{\"any\":true}"
  | .unscoped => "{\"unscoped\":true}"
  | .path root => "{\"path\":" ++ jsonStr (renderPath root) ++ "}"
  | .net pat lo hi =>
      "{\"net\":" ++ pat.render ++ ",\"ports\":[" ++ toString lo ++ "," ++ toString hi ++ "]}"

def Capability.render (c : Capability) : String :=
  "{\"op\":" ++ jsonStr c.kind.op ++ ",\"scope\":" ++ c.scope.render ++ "}"

def Policy.render (p : Policy) : String := jsonList (p.map Capability.render)

def VerifStatus.render : VerifStatus → String
  | .notVerified => "not-verified"
  | .verified => "verified"
  | .failed => "failed"

/-- Deterministic text rendering of a manifest. -/
def AuthorityManifest.render (m : AuthorityManifest) : String :=
  "{\"required\":" ++ m.required.render ++
  ",\"requested\":" ++ m.requested.render ++
  ",\"permitted\":" ++ m.permitted.render ++
  ",\"granted\":" ++ m.granted.render ++
  ",\"enforced\":" ++ m.enforced.render ++
  ",\"limits\":{\"steps\":" ++ toString m.limits.steps ++
    ",\"memoryBytes\":" ++ toString m.limits.memoryBytes ++
    ",\"wallClockMs\":" ++ toString m.limits.wallClockMs ++
    ",\"processes\":" ++ toString m.limits.processes ++ "}" ++
  ",\"executionPolicy\":" ++ jsonStr m.executionPolicy ++
  ",\"semanticRevision\":" ++ jsonStr m.semanticRevision ++
  ",\"compilerRevision\":" ++ jsonStr m.compilerRevision ++
  ",\"verification\":{\"status\":" ++ jsonStr m.verification.status.render ++
    ",\"provenTheorems\":" ++ toString m.verification.provenTheorems ++
    ",\"openItems\":" ++ toString m.verification.openItems ++ "}" ++
  ",\"artifactId\":" ++ jsonStr m.artifactId ++ "}"

end Noema.Authority
