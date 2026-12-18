import NoemaDist.StructuredProof
import DataFormats.Cargo
import DataFormats.CargoLock
import SyntaxLang.Repository

/-! Link a selected family of ordinary path-only libraries against an
enclosing lock. All data steps and auxiliary syntax objects are checked in
one snapshot. The caller authenticates the regular-file inventory, step
identities, Git bytes, parser responses and the choice of enclosing build. -/

namespace NoemaDist.CargoProof
open Noema Noema.Layer1 DataFormats DataProof

structure Input where
  path : String
  bytes : ByteArray
  /-- Ordered outputs of the data step. -/
  ids : List ObjId
  /-- Pinned parser response and ordered syntax outputs, exactly when claimed. -/
  parsed : Option (ByteArray × List ObjId) := none

/-- A syntax receipt is required whenever the registered grammar applies.
Reconstruct both objects from the supplied NSYN result, check their types
and contents in the live snapshot, and invoke the actual syntax writer. -/
inductive SyntaxReplay (snap : Snapshot) (path : String) (bytes : ByteArray) :
    Option (ByteArray × List ObjId) → Prop where
  | unclaimed (absent : claimFirst SyntaxLang.plugins path = none) :
      SyntaxReplay snap path bytes none
  | parsed (grammar : SyntaxPlugin) (data : ByteArray) (ids : List ObjId)
      (claimed : claimFirst SyntaxLang.plugins path = some grammar)
      (name : grammar.name = "toml" ∨ grammar.name = "json")
      (live : Live snap ids (SyntaxLang.Repository.objects grammar.name bytes data))
      (written : (SyntaxLang.Repository.writer snap path (Hash.sha256HexBA bytes)).bind
        Except.toOption = some bytes) :
      SyntaxReplay snap path bytes (some (data,ids))

private def syntax? (snap : Snapshot) (path : String) (bytes : ByteArray) :
    (p : Option (ByteArray × List ObjId)) → Option (PLift (SyntaxReplay snap path bytes p))
  | none =>
    match h : claimFirst SyntaxLang.plugins path with
    | none => some ⟨.unclaimed h⟩
    | some _ => none
  | some (data,ids) => do
    let ⟨g,claimed⟩ ← (claimFirst SyntaxLang.plugins path).attach
    let ⟨name⟩ ← prove? (g.name = "toml" ∨ g.name = "json")
    let ⟨live⟩ ← live? snap ids (SyntaxLang.Repository.objects g.name bytes data)
    let ⟨written⟩ ← prove? ((SyntaxLang.Repository.writer snap path (Hash.sha256HexBA bytes)).bind
      Except.toOption = some bytes)
    return ⟨.parsed g data ids claimed name live written⟩

def syntaxCheck (snap : Snapshot) (input : Input) : Bool :=
  (syntax? snap input.path input.bytes input.parsed).isSome

theorem syntaxCheck_sound {snap : Snapshot} {input : Input}
    (h : syntaxCheck snap input = true) :
    SyntaxReplay snap input.path input.bytes input.parsed :=
  ((syntax? snap input.path input.bytes input.parsed).get h).down

/-- The exact document is TOML, with the same typed value in the independent
decoder, the registered data reader, query replay and the consumer. -/
def DocumentProof (snap : Snapshot) (i : Input) (v : DataFormats.Value) : Prop :=
  Document.Format.ofPath i.path = some .toml ∧
  StructuredProof.Corresponds snap i.path "elaborator:data" i.bytes i.ids v ∧
  SyntaxReplay snap i.path i.bytes i.parsed

private def document? (snap : Snapshot) (i : Input) :
    Option {v // DocumentProof snap i v} := do
  let ⟨.toml,format⟩ ← (Document.Format.ofPath i.path).attach | none
  let ⟨v,decoded⟩ ← (StructuredProof.decode? snap i.path "elaborator:data" i.bytes i.ids).attach
  let ⟨replayed⟩ ← syntax? snap i.path i.bytes i.parsed
  return ⟨v,format,StructuredProof.decode_sound decoded,replayed⟩

/-- Resolve the graph from the same live value used for reconstruction. -/
def checkLock (snap : Snapshot) (i : Input) : Option (List CargoLock.Node) := do
  let doc ← document? snap i
  CargoLock.check doc.val

theorem checkLock_sound {snap : Snapshot} {i : Input} {graph : List CargoLock.Node}
    (h : checkLock snap i = some graph) :
    ∃ v, DocumentProof snap i v ∧ ∃ xs rows, CargoLock.Exact v graph xs rows := by
  obtain ⟨doc, _, checked⟩ := Option.bind_eq_some_iff.mp h
  exact ⟨doc.val, doc.property, CargoLock.check_sound checked⟩

abbrev Documents := List (String × DataFormats.Value)

/-- Pair inputs with consumer documents in order, including all occurrences. -/
def Ordered (snap : Snapshot) (inputs : List Input) (docs : Documents) : Prop :=
  Forall2 (fun i d => i.path = d.1 ∧ DocumentProof snap i d.2) inputs docs

private def documents? (snap : Snapshot) :
    (inputs : List Input) → Option {docs // Ordered snap inputs docs}
  | [] => some ⟨[],.nil⟩
  | i :: is => do
    let ⟨v,doc⟩ ← document? snap i
    let ⟨docs,ordered⟩ ← documents? snap is
    return ⟨(i.path,v) :: docs,.cons ⟨rfl,doc⟩ ordered⟩

/-- The input lock is a unique regular file enclosing all selected manifests.
Choosing the build root and its applicable configuration is a separate claim. -/
def Encloses (files : List String) (manifests : List Input) (lock : Input) : Prop :=
  Ingest.safePath lock.path = true ∧ (lock.path.splitOn "/").getLast? = some "Cargo.lock" ∧
  files.filter (fun f => f.toLower == lock.path.toLower) = [lock.path] ∧
  ∀ i ∈ manifests, i.path.startsWith (lock.path.dropEnd "Cargo.lock".length).toString = true

private instance (files : List String) (manifests : List Input) (lock : Input) :
    Decidable (Encloses files manifests lock) := by
  unfold Encloses
  infer_instance

/-- Every manifest and the selected lock have checked live correspondence.
The exact same decoded values determine the parsed packages, the unique lock
rows and every edge of a dependency-before-dependent ordering. -/
def Linked (snap : Snapshot) (files : List String) (manifests : List Input)
    (lock : Input) (ps : List Cargo.Package) : Prop :=
  Encloses files manifests lock ∧
  ∃ docs lockValue, Ordered snap manifests docs ∧ DocumentProof snap lock lockValue ∧
    Cargo.check files docs lockValue = some ps ∧
    docs.mapM Cargo.readManifest = some ps ∧
    ∃ locks order, Cargo.readLock lockValue = some locks ∧ Cargo.Linked files locks ps order

private def certificate? (snap : Snapshot) (files : List String)
    (manifests : List Input) (lock : Input) :
    Option {ps // Linked snap files manifests lock ps} := do
  let ⟨enclosing⟩ ← prove? (Encloses files manifests lock)
  let ⟨docs,ordered⟩ ← documents? snap manifests
  let ⟨lockValue,lockProof⟩ ← document? snap lock
  let ⟨ps,checked⟩ ← (Cargo.check files docs lockValue).attach
  return ⟨ps,enclosing,docs,lockValue,ordered,lockProof,checked,Cargo.check_sound checked⟩

def check (snap : Snapshot) (files : List String) (manifests : List Input) (lock : Input) :
    Option (List Cargo.Package) :=
  (certificate? snap files manifests lock).map Subtype.val

theorem check_sound {snap : Snapshot} {files : List String} {manifests : List Input}
    {lock : Input} {ps : List Cargo.Package} (h : check snap files manifests lock = some ps) :
    Linked snap files manifests lock ps := by
  obtain ⟨v,_,rfl⟩ := Option.map_eq_some_iff.mp h
  exact v.property

end NoemaDist.CargoProof
