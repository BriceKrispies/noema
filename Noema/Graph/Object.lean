import Noema.Core.Syntax
import Noema.Graph.DataVal
import Noema.Graph.OMap
import Noema.Graph.DepMap
/-!
# Semantic objects and snapshots

The canonical program is a set of semantic objects keyed by *logical
identity* (`ObjId`).  A `Snapshot` is one complete, immutable program.  Every
other representation (text, docs, binaries, graphs) is derived from snapshots.

Identity notions (see `docs/SPEC.md` §3):
* logical identity — the `ObjId` key; stable across revisions;
* structural identity — equality of `SemObject` values (decidable);
* content identity — hash of the canonical encoding (`Noema.Graph.Canon`);
  structural identity is authoritative, hashes are an index whose collisions
  are detected by comparing encodings;
* semantic / observational equivalence and refinement — `Noema.Semantics.Equiv`.

References between objects go by logical identity, so recursive and cyclic
structures (mutually recursive definitions, recursive types) are represented
directly; no object embeds another.
-/
namespace Noema

abbrev ObjId := String
abbrev PropId := String
abbrev MachineId := String

/-- One transition of a state machine.
* `guard : state → param → bool` (pure): the precondition;
* `update : state → param -[eff]→ state`: the state change. -/
structure TransitionDecl where
  name : String
  param : Ty
  eff : List EffId
  guard : Expr
  update : Expr
  deriving Repr, Inhabited, DecidableEq

/-- An explicit state machine: the unit of state and state transition.
Each invariant is a pure `state → bool`. -/
structure MachineDecl where
  state : Ty
  init : Expr
  transitions : List TransitionDecl
  invariants : List Expr
  deriving Repr, Inhabited, DecidableEq

/-- Noema propositions.  Their meaning is an interpretation into Lean
propositions (`Noema.Proof.Prop.denote`):
* `holds e` — the closed boolean expression `e` evaluates to `true`;
* `all ty p` — for every value of type `ty`, `p` holds with it bound at index 0;
* `obsEq a b` — `a` and `b` are observationally equivalent;
* `imp`, `and` — the connectives. -/
inductive PropExpr where
  | holds (e : Expr)
  | all (ty : Ty) (body : PropExpr)
  | obsEq (a b : Expr)
  | imp (a b : PropExpr)
  | and (a b : PropExpr)
  deriving Repr, Inhabited, DecidableEq

/-- What a proposition is attached to, and how it may be discharged. -/
inductive PropRole where
  /-- A protected behavioural contract: transactions must preserve it. -/
  | contract
  /-- A machine invariant (redundant with the machine's own invariant list,
  but nameable and provable). -/
  | invariant (m : MachineId)
  /-- An executable property used for testing only; never counts as proof. -/
  | property
  deriving Repr, Inhabited, DecidableEq

structure PropDecl where
  role : PropRole
  stmt : PropExpr
  deriving Repr, Inhabited, DecidableEq

/-- Verification status of an obligation.  Kept distinct on purpose: a test
pass is never `proven`. -/
inductive VStatus where
  | proven
  | disproven
  | runtimeEnforced
  | boundedVerified
  | assumed
  | unresolved
  deriving Repr, Inhabited, DecidableEq

/-- Evidence submitted for a proposition.  Checked by `Noema.Proof.Check`;
never trusted because its submitter claims success. -/
inductive Evidence where
  /-- Exhaustive enumeration over finite domains, checked by a verified decision
  procedure (sound and complete for the finite fragment). -/
  | decide (fuel : Nat)
  /-- Checked only on the listed inputs (bounded verification). -/
  | bounded (inputs : List (List Lit)) (fuel : Nat)
  /-- A Lean proof term (serialized kernel expression) of the proposition's
  Lean interpretation, checked by the Lean kernel in an isolated checker. -/
  | leanTerm (term : String)
  /-- An explicitly recorded assumption. -/
  | assume (reason : String)
  /-- A rewrite certificate for `obsEq a b`: the steps (registered rule name,
  position path) that rewrite `a` into exactly `b`.  Replayed against the
  verified rule registry (`Noema.Optimize.checkCert`). -/
  | rewrite (steps : List (String × List Nat))
  deriving Repr, Inhabited, DecidableEq

structure EvidenceDecl where
  prop : PropId
  evidence : Evidence
  deriving Repr, Inhabited, DecidableEq

/-- A first-class resource constraint on a definition or machine transition. -/
inductive ResourceBound where
  | steps (n : Nat)
  | allocations (n : Nat)
  | stackDepth (n : Nat)
  | effectCalls (op : EffId) (n : Nat)
  deriving Repr, Inhabited, DecidableEq

/-- Where a resource figure comes from.  Only `proven` is a guarantee. -/
inductive ResourceBasis where
  | proven | analytical | simulated | measured | assumed
  deriving Repr, Inhabited, DecidableEq

structure ResourceDecl where
  target : ObjId
  bound : ResourceBound
  basis : ResourceBasis
  deriving Repr, Inhabited, DecidableEq

/-- A pure foreign function, implemented by trusted host code (the C symbol
`symbol`).  It is pure *by declaration*: the declaration and the linked
symbol are part of the trusted base (`docs/SPEC.md`).  Parameter and result
types must be base types (`Ty.isBase`); calls are `Prim.callForeign`. -/
structure ForeignDecl where
  params : List Ty
  res : Ty
  symbol : String
  /-- Why the function is trusted (provenance, numeric profile, ...). -/
  trust : String
  deriving Repr, Inhabited, DecidableEq

/-- Which characters a caller-supplied string hole admits. -/
inductive ArgCharset where
  /-- `0-9` -/
  | digits
  /-- `A-Z a-z 0-9` -/
  | alnum
  /-- `A-Z a-z 0-9 _ .` -/
  | ident
  /-- `A-Z a-z 0-9 _ . -` (target triples and the like); a hole that begins an
  argument may not start with `-`. -/
  | dashed
  /-- Any character.  The only charset that lets a caller inject arbitrary
  text (including flags); a tool author must choose it explicitly. -/
  | any
  deriving Repr, Inhabited, DecidableEq

/-- One piece of a command-line argument template.  An argument is the
concatenation of its pieces; the holes (every piece but `lit`) are filled, in
order of appearance over the whole template, by the caller's values. -/
inductive ArgPiece where
  /-- fixed text -/
  | lit (s : String)
  /-- a path of an input blob: must lie within a declared input scope -/
  | inPath
  /-- a path of an output file: must lie within a declared output scope -/
  | outPath
  /-- a caller string of at most `maxLen` characters from `cs` -/
  | str (cs : ArgCharset) (maxLen : Nat)
  deriving Repr, Inhabited, DecidableEq

/-- Resource limits of one tool run (the sandbox enforces them). -/
structure ToolLimits where
  memoryMb : Nat
  cpuMs : Nat
  wallMs : Nat
  /-- largest single output file read back, in bytes -/
  maxOutputBytes : Nat
  deriving Repr, Inhabited, DecidableEq

/-- Where an external tool runs (WG-6277).  An image is named by its registry reference and the
SHA-256 of its manifest (`digest`, 64 lowercase hex digits; the run refuses any local image with
another digest). -/
inductive ToolTier where
  /-- the host AppContainer (the original tier) -/
  | appContainer
  /-- a pinned container image, run with no network, a read-only root and only the run's work
  directory mounted; the isolation is the container runtime's and the WSL2 VM's -/
  | container (image : String) (digest : String)
  deriving Repr, Inhabited, DecidableEq

/-- One file of a toolchain tree manifest (WG-6575): its path relative to the tree root (`/`-separated),
its size in bytes and the SHA-256 of its bytes (64 lowercase hex digits). -/
structure TreeFile where
  path : String
  size : Nat
  sha256 : String
  deriving Repr, Inhabited, DecidableEq

/-- A toolchain directory tree a tool needs around its binary (an SDK whose executable finds its own files
relative to itself), as a hash manifest (WG-6575).  `files` is the whole tree, strictly sorted by path; the
tree is copied once into a user-owned folder keyed by the manifest hash, every file verified, and granted
read-only to the sandbox (`docs/SECURITY.md`, "Toolchain trees").  `exe` is the tool's binary inside the tree
(its entry must hash to the tool's `sha256`).  `sources` are hints (tree path prefix, host directory) that
say where to read the files from when staging; like `paths` they are never trusted without the hashes. -/
structure ToolTree where
  exe : String
  files : List TreeFile
  sources : List (String × String)
  /-- the tool may start and load what it writes into its work directory (a compiler toolchain builds code and
  runs it: .NET loads managed assemblies as images, which needs the execute right).  Such code runs under the
  same AppContainer token and Job Object as the tool, so it has no authority the tool lacks; the default `false`
  grants the work directory without execute (only the traverse right on its directories). -/
  execWork : Bool := false
  deriving Repr, Inhabited, DecidableEq

/-- An external tool as data: a binary pinned by SHA-256 plus everything the
sandbox may give it.  Running it needs the `host.tool.run` capability for this
tool's identity (`docs/SPEC.md`, `docs/SECURITY.md`). -/
structure ToolDecl where
  name : String
  /-- lowercase hex SHA-256 of the binary: the only thing that makes a file on
  disk this tool -/
  sha256 : String
  /-- candidate locations of the binary (hints; never trusted without the hash) -/
  paths : List String
  /-- argument templates: each argument is a concatenation of pieces -/
  args : List (List ArgPiece)
  /-- relative path scopes input blobs may be written under -/
  inputs : List String
  /-- relative path scopes output files may be read back from -/
  outputs : List String
  env : List (String × String)
  /-- directories granted read-only to the sandbox (the tool's installation data) -/
  readRoots : List String
  /-- companion files (file name, sha256) found beside the binary and staged next
  to it; each must hash as declared -/
  staged : List (String × String)
  limits : ToolLimits
  /-- the most processes alive at once under the run's Job Object: the binary itself plus the
  children it starts (a compiler driver starts a compiler, an assembler and a linker).  1 = the
  binary alone. -/
  maxProcs : Nat := 1
  /-- pinned child files (path hint, sha256): each is hash-checked before launch and copied into
  the run's private tool tree at the same place relative to the binary as on disk (the tree root
  is the deepest directory containing the binary and every child).  A child written `SRC>DEST`
  is read from SRC and placed where DEST would be.  Only these files (and the
  companions in `staged`) can be executed; limits apply to the whole process tree. -/
  children : List (String × String) := []
  /-- Where the binary runs (WG-6277).  `appContainer` (the default): on the host, in the
  AppContainer, the binary copied out of a hash-checked host file.  `container`: inside a pinned
  container image (run by the shell through podman under WSL2, see `docs/SECURITY.md`); the
  binary is then an in-image path and `sha256` is checked inside the image. -/
  tier : ToolTier := .appContainer
  /-- A toolchain directory tree staged by hash manifest (WG-6575; `none` = the binary and its pinned
  companions only).  The binary then runs in place inside the staged tree. -/
  tree : Option ToolTree := none
  deriving Repr, Inhabited, DecidableEq

/-- A fast implementation offered for a registered primitive (`PrimitiveDecl`).
It may replace the reference definition in a backend only when the agreement
evidence is accepted by operator policy (`Noema.Primitive`). -/
inductive FastImpl where
  /-- an existing kernel primitive -/
  | prim (p : Prim)
  /-- a `foreign` object (trusted host code) -/
  | foreign (id : ObjId)
  /-- a backend intrinsic, by name -/
  | intrinsic (name : String)
  deriving Repr, Inhabited, DecidableEq

/-- Evidence that the fast implementation agrees with the reference definition.
`status` is the *claimed* label (`proven`, `boundedVerified` for tested/differential,
`assumed`, ...): the transaction gate recomputes what the evidence supports and refuses
an over-claim.  The Lean obligation of a `leanTerm` proof is the data `binders`/`fast`/
`reference` (the statement is `∀ binders, fast binders = reference binders`, see
`Noema.Evidence.Obligation.primAgree`). -/
structure PrimAgreement where
  status : VStatus
  evidence : Evidence
  binders : List (String × String)
  fast : String
  reference : String
  deriving Repr, Inhabited, DecidableEq

/-- A primitive registered as data.  Its meaning is the reference definition `ref`
(a closed Noema definition whose type is a curried function type over base types):
the kernel sees a primitive exactly as the plain definition `ref`
(`Snapshot.toProgram`).  `fast` is an optional faster implementation, substituted by
a backend only under an operator policy that accepts `agreement`. -/
structure PrimitiveDecl where
  ref : DefDecl
  fast : Option FastImpl
  agreement : Option PrimAgreement
  deriving Repr, Inhabited, DecidableEq

/-- The type of one field of a command (`CmdDecl`): a signed 64-bit integer, an arbitrary byte
string, or a *resource path* (a relative, portable path with no traversal: see
`Noema.Gate.pathOk`). -/
inductive FieldTy where
  | int
  | str
  | path
  deriving Repr, Inhabited, DecidableEq

/-- One typed, named field of a command. -/
structure CmdField where
  name : String
  ty : FieldTy
  deriving Repr, Inhabited, DecidableEq

/-- One command of a host command schema: a name and its ordered, typed fields. -/
structure CmdDecl where
  name : String
  fields : List CmdField
  deriving Repr, Inhabited, DecidableEq

/-- A command schema: the closed vocabulary of commands a program may emit towards its host
(`docs/SECURITY.md`, "Command gate").  Policies over it live in `Noema.Gate`. -/
structure CmdSchemaDecl where
  commands : List CmdDecl
  deriving Repr, Inhabited, DecidableEq

/-- One file of an ingested repository (layer 1, WG-6539): its exact bytes and where they sit in a tree.
It names no commit (WG-7042, `docs/design/incremental-ingest.md`): the same file is the same object, with the
same content, at every commit, and the commit is named only by the ingest's root. `mode` is git's mode string,
`gitBlob` the git blob id (SHA-1, hex), `sha256` the SHA-256 of `bytes` (hex). -/
structure SourceDecl where
  repo : String
  path : String
  mode : String
  gitBlob : String
  sha256 : String
  bytes : List UInt8
  deriving Repr, Inhabited, DecidableEq

/-- One file of a census: the source object holding its bytes, the level it reached and the reason. -/
structure CensusEntry where
  path : String
  source : ObjId
  level : String
  reason : String
  deriving Repr, Inhabited, DecidableEq

/-- The census of one ingested tree (WG-6539): every file with its level and reason, in tree order. `tree` is the
tree's key (git's tree id, with `:path` for a subtree; WG-7042): a census names no commit, so equal trees ingested
by the same toolchain give the same census. -/
structure CensusDecl where
  repo : String
  tree : String
  entries : List CensusEntry
  deriving Repr, Inhabited, DecidableEq

/-- Every kind of semantic object. -/
inductive SemObject where
  | type (d : TypeDecl)
  | effect (d : EffDecl)
  | defn (d : DefDecl)
  | machine (m : MachineDecl)
  | prop (p : PropDecl)
  | evidence (e : EvidenceDecl)
  | resource (r : ResourceDecl)
  /-- Free-form annotation attached to an object (documentation input). -/
  | note (target : ObjId) (text : String)
  /-- A trusted pure foreign function (see `ForeignDecl`). -/
  | foreign (d : ForeignDecl)
  /-- An opaque MIR module (a source plugin's IR exchange encoding) with its
  format version.  No semantics yet: stored, hashed, transported. -/
  | mir (version : Nat) (bytes : List UInt8)
  /-- An opaque SPIR-V module. -/
  | spirv (bytes : List UInt8)
  /-- An external tool run in the sandbox under a default-deny capability
  (see `ToolDecl`). -/
  | tool (d : ToolDecl)
  /-- A primitive operation registered as data (see `PrimitiveDecl`). -/
  | primitive (d : PrimitiveDecl)
  /-- A host command schema (see `CmdSchemaDecl`). -/
  | cmdschema (d : CmdSchemaDecl)
  /-- Structured data with its declared type, stored in the compact canonical encoding
  (`Noema.DataVal`, WG-6261): inputs supplied to programs at run time. -/
  | value (d : ValueDecl)
  /-- A file of an ingested repository: exact bytes with provenance (WG-6539). -/
  | source (d : SourceDecl)
  /-- The census of an ingested commit: each file's level and reason (WG-6539). -/
  | census (d : CensusDecl)
  deriving Repr, Inhabited, DecidableEq

def SemObject.kind : SemObject → String
  | .type _ => "type" | .effect _ => "effect" | .defn _ => "defn" | .machine _ => "machine"
  | .prop _ => "prop" | .evidence _ => "evidence" | .resource _ => "resource" | .note _ _ => "note"
  | .foreign _ => "foreign" | .mir _ _ => "mir" | .spirv _ => "spirv"
  | .tool _ => "tool" | .primitive _ => "primitive"
  | .cmdschema _ => "cmdschema" | .value _ => "value"
  | .source _ => "source" | .census _ => "census"

/-- The definition a kernel sees for an object: the object itself, except that a
primitive is its reference definition. -/
def SemObject.asDef : SemObject → SemObject
  | .primitive d => .defn d.ref
  | o => o

/-! ## Dependencies of an object

The identities an object mentions.  They are defined here, before the snapshot, because a snapshot indexes
them (`Snapshot.dependents`). -/

mutual
/-- Identities referenced by a type. -/
def Ty.refs : Ty → List ObjId
  | .arrow a e b => Ty.refs a ++ e ++ Ty.refs b
  | .adt n args => n :: Ty.refsList args
  | .array t => Ty.refs t
  | _ => []
def Ty.refsList : List Ty → List ObjId
  | [] => []
  | t :: ts => Ty.refs t ++ Ty.refsList ts
end

/-- Identities a primitive refers to: the foreign object a foreign call names, and
the types an array primitive's element types mention. -/
def Prim.refs : Prim → List ObjId
  | .callForeign id _ _ => [id]
  | .arrMake t | .arrLen t | .arrGet t | .arrSet t | .arrPush t | .arrSlice t => Ty.refs t
  | .arrFold t s | .arrMap t s | .arrFoldK t s | .arrMapK t s => Ty.refs t ++ Ty.refs s
  | .arrEmpty t => Ty.refs t
  | _ => []

mutual
/-- Identities referenced by an expression (definitions, types, effects,
foreign functions). -/
def Expr.refs : Expr → List ObjId
  | .var _ | .lit _ => []
  | .fn a e c b => Ty.refs a ++ e ++ Ty.refs c ++ Expr.refs b
  | .app f a => Expr.refs f ++ Expr.refs a
  | .letE v b => Expr.refs v ++ Expr.refs b
  | .ref d ts => d :: Ty.refsList ts
  | .con t ts _ args => t :: Ty.refsList ts ++ Expr.refsList args
  | .case s alts => Expr.refs s ++ Expr.refsList alts
  | .prim p args => Prim.refs p ++ Expr.refsList args
  | .ite c t e => Expr.refs c ++ Expr.refs t ++ Expr.refs e
  | .perform op a => op :: Expr.refs a
  | .fail ty _ => Ty.refs ty
def Expr.refsList : List Expr → List ObjId
  | [] => []
  | e :: es => Expr.refs e ++ Expr.refsList es
end

mutual
def PropExpr.refs : PropExpr → List ObjId
  | .holds e => Expr.refs e
  | .all ty b => Ty.refs ty ++ PropExpr.refs b
  | .obsEq a b => Expr.refs a ++ Expr.refs b
  | .imp a b => PropExpr.refs a ++ PropExpr.refs b
  | .and a b => PropExpr.refs a ++ PropExpr.refs b
end

def TransitionDecl.refs (t : TransitionDecl) : List ObjId :=
  Ty.refs t.param ++ t.eff ++ Expr.refs t.guard ++ Expr.refs t.update

/-- Direct dependencies of a semantic object. -/
def SemObject.deps : SemObject → List ObjId
  | .type d => (d.ctors.map fun c => Ty.refsList c.fields).flatten
  | .effect d => Ty.refs d.arg ++ Ty.refs d.res
  | .defn d => Ty.refs d.ty ++ Expr.refs d.body
  | .machine m => Ty.refs m.state ++ Expr.refs m.init ++ (m.transitions.map TransitionDecl.refs).flatten ++
      (m.invariants.map Expr.refs).flatten
  | .prop p => (match p.role with | .invariant m => [m] | _ => []) ++ PropExpr.refs p.stmt
  | .evidence e => [e.prop]
  | .resource r => [r.target]
  | .note t _ => [t]
  | .primitive d => Ty.refs d.ref.ty ++ Expr.refs d.ref.body ++
      (match d.fast with | some (.foreign id) => [id] | _ => [])
  -- a value depends on its declared type; the types of its constructors are reached through it
  -- (a value is used only after `DataVal.check` against that type), so the data is never scanned
  | .value d => Ty.refs d.ty
  | .foreign _ | .mir _ _ | .spirv _ | .tool _ | .cmdschema _ => []
  -- source bytes and census entries are data: a census names its sources but does not depend on them
  | .source _ | .census _ => []

/-- A complete immutable program: objects sorted by logical identity, with no
duplicate keys (`Snapshot.WF`).  The objects are an ordered map (`DepMap`, a persistent balanced tree: lookups,
inserts and removals are O(log n) and a revision shares all but the touched paths with its parent); the
specification is its sorted listing `entries`, and two snapshots with the same listing are equal
(`Snapshot.ext_entries`).  Well-formedness holds of every snapshot by construction (`Snapshot.wf`). -/
structure Snapshot where
  map : DepMap SemObject SemObject.deps
  deriving Inhabited, DecidableEq

/-- The sorted listing of the snapshot: keys strictly increasing. -/
def Snapshot.entries (s : Snapshot) : List (ObjId × SemObject) := s.map.toList

instance : Repr Snapshot := ⟨fun s n => reprPrec s.entries n⟩

/-- The snapshot of a list of entries (a later entry replaces an earlier one with the same key); for a
sorted list it is that list (`Snapshot.entries_ofList`). -/
def Snapshot.ofList (l : List (ObjId × SemObject)) : Snapshot := ⟨DepMap.ofList l⟩

def Snapshot.empty : Snapshot := ⟨DepMap.empty⟩

@[simp] theorem Snapshot.entries_empty : Snapshot.empty.entries = [] := rfl

def Snapshot.get? (s : Snapshot) (id : ObjId) : Option SemObject := s.map.get? id

/-- Lookup is the association-list lookup of the listing. -/
theorem Snapshot.get?_eq_lookup (s : Snapshot) (id : ObjId) : s.get? id = s.entries.lookup id :=
  DepMap.get?_eq_lookup s.map id

theorem Snapshot.mem_of_get? {s : Snapshot} {id : ObjId} {o : SemObject} (h : s.get? id = some o) :
    (id, o) ∈ s.entries :=
  (lookup_eq_some_iff_mem s.map.sorted).1 (by have := Snapshot.get?_eq_lookup s id; rw [h] at this; exact this.symm)

/-- Keys strictly increasing: canonical order, hence no duplicate keys. -/
def Snapshot.WF (s : Snapshot) : Prop := (s.entries.map Prod.fst).Pairwise (· < ·)

/-- Every snapshot is well formed: the map keeps its keys ordered. -/
theorem Snapshot.wf (s : Snapshot) : s.WF := s.map.sorted

theorem Snapshot.ofList_entries {l : List (ObjId × SemObject)} (h : SortedL l) : (Snapshot.ofList l).entries = l :=
  DepMap.toList_ofList _ h

/-- Snapshots with the same listing are equal. -/
theorem Snapshot.ext_entries {a b : Snapshot} (h : a.entries = b.entries) : a = b := by
  cases a; cases b; simp only [Snapshot.mk.injEq]; exact DepMap.ext h

theorem Snapshot.ofList_entries_self (s : Snapshot) : Snapshot.ofList s.entries = s :=
  Snapshot.ext_entries (Snapshot.ofList_entries s.wf)

/-- Whether the keys of `es` increase strictly from the key `a`: adjacent pairs only. -/
def Snapshot.chainB (a : ObjId) : List (ObjId × SemObject) → Bool
  | [] => true
  | e :: es => decide (a < e.1) && Snapshot.chainB e.1 es

theorem Snapshot.chainB_iff : ∀ (es : List (ObjId × SemObject)) (a : ObjId),
    Snapshot.chainB a es = true ↔ List.Pairwise (· < ·) (a :: es.map Prod.fst)
  | [], a => by simp [Snapshot.chainB]
  | e :: es, a => by
    have ih := Snapshot.chainB_iff es e.1
    simp only [Snapshot.chainB, Bool.and_eq_true, decide_eq_true_eq]
    rw [List.map_cons, List.pairwise_cons]
    constructor
    · rintro ⟨h1, h2⟩
      have h2' := ih.1 h2
      refine ⟨fun x hx => ?_, h2'⟩
      rcases List.mem_cons.1 hx with rfl | hx
      · exact h1
      · exact Std.lt_trans h1 ((List.pairwise_cons.1 h2').1 x hx)
    · rintro ⟨h1, h2⟩
      exact ⟨h1 _ (List.mem_cons_self ..), ih.2 h2⟩

/-- Well-formedness always holds (`Snapshot.wf`), so deciding it costs nothing. -/
instance (s : Snapshot) : Decidable s.WF := isTrue s.wf

/-- The identities whose object mentions `d` (in identity order): the reverse dependencies, answered from the
snapshot's index in O(log n) plus the size of the answer. -/
def Snapshot.dependents (s : Snapshot) (d : ObjId) : List ObjId := s.map.dependents d

/-- The index agrees with the objects: `k` is a dependent of `d` exactly when its object mentions `d`. -/
theorem Snapshot.mem_dependents (s : Snapshot) (d k : ObjId) :
    k ∈ s.dependents d ↔ ∃ o, s.get? k = some o ∧ d ∈ o.deps := DepMap.mem_dependents s.map d k

/-- The number of objects (O(1)). -/
def Snapshot.size (s : Snapshot) : Nat := s.map.size

theorem Snapshot.size_eq (s : Snapshot) : s.size = s.entries.length := DepMap.size_eq s.map

/-- Insert or replace in a sorted listing. -/
abbrev Snapshot.insertSorted (id : ObjId) (o : SemObject) : List (ObjId × SemObject) → List (ObjId × SemObject) :=
  OMap.insertL id o

abbrev Snapshot.eraseKey (id : ObjId) : List (ObjId × SemObject) → List (ObjId × SemObject) := OMap.eraseL id

def Snapshot.insert (s : Snapshot) (id : ObjId) (o : SemObject) : Snapshot := ⟨s.map.insert id o⟩
def Snapshot.erase (s : Snapshot) (id : ObjId) : Snapshot := ⟨s.map.erase id⟩

theorem Snapshot.entries_insert (s : Snapshot) (id : ObjId) (o : SemObject) :
    (s.insert id o).entries = Snapshot.insertSorted id o s.entries := DepMap.toList_insert s.map id o

theorem Snapshot.entries_erase (s : Snapshot) (id : ObjId) :
    (s.erase id).entries = Snapshot.eraseKey id s.entries := DepMap.toList_erase s.map id

/-- The kernel's view of a snapshot. -/
def Snapshot.toProgram (s : Snapshot) : Program where
  type? id := match s.get? id with | some (.type d) => some d | _ => none
  eff? id := match s.get? id with | some (.effect d) => some d | _ => none
  def? id := match s.get? id with | some (.defn d) => some d | some (.primitive p) => some p.ref | _ => none
  foreign? id := match s.get? id with | some (.foreign d) => some (d.params, d.res) | _ => none

/-- Replace every primitive by its reference definition (the semantic reading). -/
def Snapshot.lowerPrims (s : Snapshot) : Snapshot := Snapshot.ofList (s.entries.map fun e => (e.1, e.2.asDef))

theorem Snapshot.lookup_map_asDef (id : ObjId) : (es : List (ObjId × SemObject)) →
    (es.map fun e => (e.1, e.2.asDef)).lookup id = (es.lookup id).map SemObject.asDef
  | [] => rfl
  | (k, v) :: rest => by
    simp only [List.map_cons, List.lookup]
    by_cases h : id == k
    · simp [h]
    · simp [h, Snapshot.lookup_map_asDef id rest]

theorem Snapshot.entries_lowerPrims (s : Snapshot) :
    s.lowerPrims.entries = s.entries.map fun e => (e.1, e.2.asDef) := by
  have hs : SortedL (s.entries.map fun e => (e.1, e.2.asDef)) := by
    have := s.wf
    unfold Snapshot.WF at this
    unfold SortedL
    simpa [Function.comp_def] using this
  exact Snapshot.ofList_entries hs

theorem Snapshot.lowerPrims_get? (s : Snapshot) (id : ObjId) :
    s.lowerPrims.get? id = (s.get? id).map SemObject.asDef := by
  have hs : SortedL (s.entries.map fun e => (e.1, e.2.asDef)) := by
    have := s.wf
    unfold Snapshot.WF at this
    unfold SortedL
    simpa [Function.comp_def] using this
  rw [Snapshot.get?_eq_lookup, Snapshot.get?_eq_lookup, Snapshot.lowerPrims, Snapshot.ofList_entries hs,
    Snapshot.lookup_map_asDef]

/-- A snapshot with primitives means exactly the snapshot with each primitive replaced by the
plain definition of its reference body: the kernel's view (`Snapshot.toProgram`) is equal, so
typing, evaluation and every theorem about programs apply unchanged. -/
theorem Snapshot.toProgram_lowerPrims (s : Snapshot) : s.lowerPrims.toProgram = s.toProgram := by
  have h : ∀ id, s.lowerPrims.get? id = (s.get? id).map SemObject.asDef := Snapshot.lowerPrims_get? s
  unfold Snapshot.toProgram
  congr 1
  · funext id; rw [h id]; cases hg : s.get? id with
      | none => rfl
      | some o => cases o <;> simp [SemObject.asDef]
  · funext id; rw [h id]; cases hg : s.get? id with
      | none => rfl
      | some o => cases o <;> simp [SemObject.asDef]
  · funext id; rw [h id]; cases hg : s.get? id with
      | none => rfl
      | some o => cases o <;> simp [SemObject.asDef]
  · funext id; rw [h id]; cases hg : s.get? id with
      | none => rfl
      | some o => cases o <;> simp [SemObject.asDef]

end Noema
