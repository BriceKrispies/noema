import Noema.Layer1.SourceSeq
import Noema.Graph.Hash
import Std.Data.HashMap
import Std.Data.HashSet
/-!
# Ingest steps, roots and reachability (WG-7042, `docs/design/incremental-ingest.md`)

`ingest(tree, toolchain)` is one definition; an incremental run is that definition with a cache in front of its
steps. This module is the pure part of that cache:

* a **step record** (`ingest.Step`) holds what one step of one file read (its trace), what it produced (each
  output id with its content id), and the level and reason it gave the file. It is named by the hash of its identity
  (step name, toolchain, subject path, mode, blob) and the hash of its trace, so its key hashes everything it read;
* a **root** (`ingest.Root`) names the commit, the tree, the census, the toolchain and every step record of one ingest;
  the **head** (`ingest.Head`) names the root of the last ingest of a repository (and subtree). Both are written in the
  same transaction as the content they name;
* `holds` decides whether a recorded read still holds against a tree, and `closure` is the reachability from roots
  that defines garbage (whatever no root reaches).

It performs no I/O.
-/
namespace Noema.Ingest
open Noema Noema.Layer1

/-- One read of a step, with the value it saw (`docs/design/incremental-ingest.md`, "The step interface").
`blob path mode id`: the git mode and blob id at a full repository path (both `""`: absent, a failed lookup).
`walk prefix filter digest`: the digest of the sorted `(path, mode)` of every file under `prefix` that `filter` matches
(`"**"`: every file); blob ids are not part of it. -/
inductive Read where
  | blob (path mode id : String)
  | walk (pre filter digest : String)
  deriving Inhabited, BEq, Repr

/-- The record of one step of one file. -/
structure StepRec where
  name : String
  tool : String
  path : String
  mode : String
  blob : String
  reads : List Read
  /-- Every object the step produced: id and content id, in the order produced. -/
  outputs : List (ObjId × String)
  level : String
  reason : String
  deriving Inhabited, BEq

/-- The root of one ingest of a tree. It names no commit: equal trees give equal roots. -/
structure RootRec where
  repo : String
  path : String
  tree : String
  census : ObjId
  tool : ObjId
  steps : List ObjId
  deriving Inhabited, BEq

def readTyId := "ingest.Read"
def outTyId := "ingest.Out"
def stepTyId := "ingest.Step"
def rootTyId := "ingest.Root"
def headTyId := "ingest.Head"
def toolTyId := "ingest.Tool"
def gitlinkTyId := "ingest.Gitlink"

/-- A gitlink (submodule) entry of a tree (WG-7309). It is the census source of the entry: `path` and `mode` (`160000`)
name it, `commit` is the pinned commit, and `child` is the root of the submodule ingested at that commit, or `""` when the
commit is not present locally (a named gap, census level `reference`). -/
structure GitlinkRec where
  path : String
  mode : String
  commit : String
  child : ObjId
  deriving Inhabited, BEq

/-- The id of a gitlink record: the repository, the gitlink mode, the pinned commit, the path (as a source id) and the
root of the submodule's ingest (`""` for a gap). The child is in the id so that ingesting the same pin with another
toolchain, or once the submodule is present, adds a record instead of rewriting one. -/
def gitlinkId (repo commit path child : String) : ObjId :=
  s!"ingest.gitlink:{repo}:160000:{commit}:{path}:{child}"

private def seqTy (t : Ty) : Ty := SourceSeq.ty t

/-- The types of the ingest's records (stored with the first ingest; values depend on them). -/
def recordTypes : List (ObjId × SemObject) :=
  [SourceSeq.object,
   (readTyId, .type ⟨0, [⟨"Blob", [.str, .str, .str]⟩, ⟨"Walk", [.str, .str, .str]⟩]⟩),
   (outTyId, .type ⟨0, [⟨"Out", [.str, .str]⟩]⟩),
   (stepTyId, .type ⟨0, [⟨"Step", [.str, .str, .str, .str, .str, seqTy (.adt readTyId []),
      seqTy (.adt outTyId []), .str, .str]⟩]⟩),
   (rootTyId, .type ⟨0, [⟨"Root", [.str, .str, .str, .str, .str, seqTy .str]⟩]⟩),
   (headTyId, .type ⟨0, [⟨"Head", [.str]⟩]⟩),
   (toolTyId, .type ⟨0, [⟨"Tool", [.str, .str]⟩]⟩),
   (gitlinkTyId, .type ⟨0, [⟨"Gitlink", [.str, .str, .str, .str]⟩]⟩)]

def Read.enc : Read → DataVal
  | .blob p m i => .con readTyId 0 [strD p, strD m, strD i]
  | .walk p f d => .con readTyId 1 [strD p, strD f, strD d]

def Read.dec : DataVal → Option Read
  | .con _ 0 [.lit (.str p), .lit (.str m), .lit (.str i)] => some (.blob p m i)
  | .con _ 1 [.lit (.str p), .lit (.str f), .lit (.str d)] => some (.walk p f d)
  | _ => none

private def strs (xs : List String) : DataVal := SourceSeq.pack (xs.toArray.map strD)
private def unstrs (v : DataVal) : Option (List String) := do
  (← SourceSeq.unpack v).mapM fun | .lit (.str s) => some s | _ => none

def StepRec.toValue (s : StepRec) : SemObject :=
  .value ⟨.adt stepTyId [], .con stepTyId 0 [strD s.name, strD s.tool, strD s.path, strD s.mode, strD s.blob,
    SourceSeq.pack (s.reads.toArray.map Read.enc),
    SourceSeq.pack (s.outputs.toArray.map fun (i, c) => .con outTyId 0 [strD i, strD c]),
    strD s.level, strD s.reason]⟩

def StepRec.ofObject : SemObject → Option StepRec
  | .value ⟨_, .con t 0 [.lit (.str name), .lit (.str tool), .lit (.str path), .lit (.str mode), .lit (.str blob),
      reads, outs, .lit (.str level), .lit (.str reason)]⟩ => do
    guard (t == stepTyId)
    let reads ← (← SourceSeq.unpack reads).mapM Read.dec
    let outputs ← (← SourceSeq.unpack outs).mapM fun
      | .con _ 0 [.lit (.str i), .lit (.str c)] => some (i, c)
      | _ => none
    return { name, tool, path, mode, blob, reads, outputs, level, reason }
  | _ => none

def RootRec.toValue (r : RootRec) : SemObject :=
  .value ⟨.adt rootTyId [], .con rootTyId 0 [strD r.repo, strD r.path, strD r.tree, strD r.census,
    strD r.tool, strs r.steps]⟩

def RootRec.ofObject : SemObject → Option RootRec
  | .value ⟨_, .con t 0 [.lit (.str repo), .lit (.str path), .lit (.str tree),
      .lit (.str census), .lit (.str tool), steps]⟩ => do
    guard (t == rootTyId)
    return { repo, path, tree, census, tool, steps := ← unstrs steps }
  | _ => none

def GitlinkRec.toValue (g : GitlinkRec) : SemObject :=
  .value ⟨.adt gitlinkTyId [], .con gitlinkTyId 0 [strD g.path, strD g.mode, strD g.commit, strD g.child]⟩

def GitlinkRec.ofObject : SemObject → Option GitlinkRec
  | .value ⟨_, .con t 0 [.lit (.str path), .lit (.str mode), .lit (.str commit), .lit (.str child)]⟩ => do
    guard (t == gitlinkTyId)
    return { path, mode, commit, child }
  | _ => none

def headValue (root : ObjId) : SemObject := .value ⟨.adt headTyId [], .con headTyId 0 [strD root]⟩

def headRoot? : SemObject → Option ObjId
  | .value ⟨_, .con t 0 [.lit (.str r)]⟩ => if t == headTyId then some r else none
  | _ => none

def toolValue (exeSha leanVersion : String) : SemObject :=
  .value ⟨.adt toolTyId [], .con toolTyId 0 [strD exeSha, strD leanVersion]⟩

/-- The hash of a step's identity: what the step is and which file it is about. -/
def stepIdentity (name tool path mode blob : String) : String :=
  Hash.sha256HexBA s!"{name}\x00{tool}\x00{path}\x00{mode}\x00{blob}".toUTF8

/-- The hash of a trace: every read with the value it saw, in order. -/
def traceDigest (reads : List Read) : String :=
  Hash.sha256HexBA (String.join (reads.map fun
    | .blob p m i => s!"b\x00{p}\x00{m}\x00{i}\n"
    | .walk p f d => s!"w\x00{p}\x00{f}\x00{d}\n")).toUTF8

def stepPrefix (identity : String) : String := s!"ingest.step:{identity}:"

def StepRec.identity (s : StepRec) : String := stepIdentity s.name s.tool s.path s.mode s.blob

/-- The id of a step record: its identity and its trace. -/
def StepRec.id (s : StepRec) : ObjId := stepPrefix s.identity ++ traceDigest s.reads

/-- A selected checkout need not open unrelated step objects. Its authenticated
root still has to choose a unique trace for each writer subject. Looking up
the whole id in a set would silently collapse duplicates and would let the
request choose between competing traces for the same identity. -/
def RootRec.stepIndex (root : RootRec) : Except String (Std.HashMap String ObjId) := do
  let mut index : Std.HashMap String ObjId := {}
  for id in root.steps do
    let ["ingest.step", identity, trace] := id.splitOn ":" | throw "malformed writer step id"
    unless [identity, trace].all (fun h =>
        h.length == 64 && h.toList.all ("0123456789abcdef".contains ·)) do
      throw "malformed writer step digest"
    if index.contains identity then throw "ambiguous writer step identity"
    index := index.insert identity id
  return index

def toolId (exeSha : String) : ObjId := s!"ingest.tool:{exeSha}"

/-- The root of an ingest of `repo`'s tree `treeKey` (the git tree id, with `:path` for a subtree) by the toolchain
`exeSha`. -/
def rootId (repo treeKey exeSha : String) : ObjId :=
  s!"ingest.root:{repo}:{treeKey}:{exeSha}"

def headId (repo path : String) : ObjId :=
  s!"ingest.head:{repo}{if path.isEmpty then "" else ":" ++ path}"

/-- The census's id: its own content hash, so equal trees with equal levels give the same census. -/
def censusIdOf (c : CensusDecl) : ObjId :=
  s!"census:{c.repo}:{(Hash.contentIdOfBA (.census c)).hex}"

/-- The reads a step records first when it reads `path` through submodules (WG-7309): every gitlink above `path`,
outermost first, as a `blob` read of the gitlink's path at mode `160000` with its pinned commit as the id. Followed by the
step's own `blob` read of `path`, the trace holds (child commit, path, blob), and a moved pin stops it from holding. -/
def pinReads (gitlinks : List (String × String)) (path : String) : List Read :=
  let above := gitlinks.filter fun (g, _) => path.startsWith (g ++ "/")
  (above.toArray.qsort fun a b => a.1.length < b.1.length).toList.map fun (g, c) => .blob g "160000" c

/-- Why a read of `path` fails when it lies under a submodule whose commit is not present (`unavailable`: gitlink path
and pinned commit): the failure names the gitlink path and the commit. `none` when the read is possible. -/
def absentRead (unavailable : List (String × String)) (path : String) : Option String :=
  (unavailable.find? fun (g, _) => path.startsWith (g ++ "/")).map fun (g, c) =>
    s!"'{path}' lies in submodule '{g}' at commit {c}, which is not present locally"

/-- The paths under `pre` that a walk filter matches. Only `"**"` (every file) is defined so far; another filter is a
new read kind's work, and matches nothing until then. -/
def walkMatches (filter : String) (path : String) : Bool := filter == "**" && !path.isEmpty

/-- The digest of a walk: the sorted `(path, mode)` of the files under `pre` that `filter` matches. -/
def walkDigest (entries : List (String × String × String)) (pre filter : String) : String :=
  let sel := (entries.filter fun (p, _, _) => p.startsWith pre && walkMatches filter p).map fun (p, m, _) => s!"{p}\t{m}\n"
  Hash.sha256HexBA (String.join (sel.toArray.qsort (· < ·)).toList).toUTF8

/-- Whether a recorded read still holds against a tree: `at_` gives the mode and blob id at a path (`("", "")` when
absent), `digestOf` a walk's digest. -/
def Read.holds (at_ : String → String × String) (digestOf : String → String → String) : Read → Bool
  | .blob p m i => at_ p == (m, i)
  | .walk p f d => digestOf p f == d

/-- A prepared call holds only the selected writer, its checked inputs and
payload-free provenance. Rendering has no argument for the original store. -/
structure WriterCall where
  subject : WriterSubject
  fullPath : String
  name : String
  inputs : Snapshot
  write : WriterFn

def WriterCall.render (call : WriterCall) : Except String ByteArray := do
  let some result := call.write call.inputs call.fullPath call.subject.sha
    | throw s!"{call.name}: declared inputs do not supply an exact writer"
  let bytes ← result
  unless Hash.sha256HexBA bytes == call.subject.sha && Git.objectName .blob bytes == call.subject.blob do
    throw s!"{call.name}: writer output has the wrong digest or Git blob identity"
  return bytes

private def opaquePayload : SemObject → Bool
  | .value ⟨_, .lit (.bytes _)⟩ | .value ⟨_, .lit (.str _)⟩
  | .mir .. | .spirv .. | .tool .. | .note .. => true
  | _ => false

private def sourcePayload (obj : SemObject) : Bool :=
  match obj with
  | .source _ | .census _ => true
  | .value v => (Layer1.bytesOfObject? v.val).isSome
  | _ => false

/-- Rebuild the isolated view used by the ingest-time writer check.
Check the contents of *every* output, including opaque ancillary evidence
such as compiler diagnostics. Such evidence never enters the writer view.
Source objects and raw source encodings are refused even under aliases. -/
def writerView (foundation snap : Snapshot) (outputs : List (ObjId × Option String)) :
    Except String Snapshot := do
  let mut view := foundation
  for (id, expected) in outputs do
    let some obj := snap.get? id | throw s!"missing writer input '{id}'"
    if let some cid := expected then
      unless (Hash.contentIdOfBA obj).hex == cid do throw s!"stale writer input '{id}'"
    if sourcePayload obj then throw s!"source payload in writer input '{id}'"
    if id.startsWith "ingest.writer:" then throw s!"reserved writer input '{id}'"
    if opaquePayload obj then continue
    if let some old := view.get? id then
      unless old == obj do throw s!"conflicting writer input '{id}'"
    else view := view.insert id obj
  return view

private def subjectPath (r : RootRec) (s : WriterSubject) :=
  if r.path.isEmpty then s.path else r.path ++ "/" ++ s.path

/-- The root content commits to the census, tool and complete ordered step list.
The suffix distinguishes registrations, paths, modes and both source digests. -/
private def independentScope (rootContent full : String) (s : WriterSubject) (w : IndependentWriter) :=
  "ingest.writer:" ++ rootContent ++ ":" ++ stepIdentity w.name s.sha full s.mode s.blob

/-- A post-ingest producer supplies its newly produced objects, never a list
of arbitrary references into the store. Store them in a distinct namespace.
The receipt hashes the scoped keys and canonical contents together. -/
def independentObjects (r : RootRec) (s : WriterSubject) (w : IndependentWriter)
    (fresh : List (ObjId × SemObject)) : Except String (List (ObjId × SemObject)) := do
  let full := subjectPath r s
  let ids := w.inputs full s.sha
  unless !ids.isEmpty && ids.eraseDups == ids && fresh.map Prod.fst == ids do
    throw s!"{full}: missing or ambiguous independent inputs"
  if fresh.any (fun (_, obj) => sourcePayload obj || opaquePayload obj) then
    throw s!"{full}: source payload or opaque independent input"
  let scope := independentScope (Hash.contentIdOfBA r.toValue).hex full s w
  let entries := fresh.map fun (id, obj) => (scope ++ ":" ++ id, obj)
  let digest := (Hash.snapshotId (Snapshot.ofList entries)).hex
  return (scope, .value ⟨.str, .lit (.str digest)⟩) :: entries

/-- The receipt and the complete set of scoped keys needed to check it.
The unscoped writer view is constructed only after receipt validation. -/
def independentKeys (r : RootRec) (s : WriterSubject) (w : IndependentWriter) : List ObjId :=
  let full := subjectPath r s
  let scope := independentScope (Hash.contentIdOfBA r.toValue).hex full s w
  scope :: (w.inputs full s.sha).map (scope ++ ":" ++ ·)

/-- A matching blob in some other step, root or historical index cannot
supply a standalone writer. Only its scoped dependencies are opened. -/
def independentView (foundation snap : Snapshot) (r : RootRec) (s : WriterSubject)
    (w : IndependentWriter) : Except String Snapshot := do
  let full := subjectPath r s
  let scope := independentScope (Hash.contentIdOfBA r.toValue).hex full s w
  let ids := w.inputs full s.sha
  let fresh ← ids.mapM fun id => do
    let some obj := snap.get? (scope ++ ":" ++ id) | throw s!"{full}: missing independent input '{id}'"
    return (id, obj)
  let (key, receipt) :: _ ← independentObjects r s w fresh | throw "missing independent receipt"
  unless snap.get? key == some receipt do throw s!"{full}: missing or stale independent receipt"
  writerView foundation (Snapshot.ofList fresh) (ids.map (·, none))

/-- Resolve the complete root against one immutable snapshot. A writer sees
only its own step's canonical outputs, even when another root or another
grammar parsed the same blob. Missing coverage is left absent for inventory.
Checkout must require a call for every file before writing. -/
def projectWriters (foundation snap : Snapshot) (writers : List WriterSpec)
    (rid tool version : String) (r : RootRec) (c : CensusDecl) :
    Except String (Std.HashMap String WriterCall) := do
  if foundation.entries.any (fun (_, o) => sourcePayload o || opaquePayload o) then
    throw "source payload in writer foundation"
  unless rid == rootId c.repo c.tree tool && snap.get? rid == some r.toValue &&
      r.repo == c.repo && r.tree == c.tree && r.census == censusIdOf c &&
      snap.get? r.census == some (.census c) do throw "wrong writer root or census"
  unless r.tool == toolId tool && snap.get? r.tool == some (toolValue tool version) do
    throw "wrong writer tool"
  let base := if r.path.isEmpty then "" else r.path ++ "/"
  unless r.tree.length ≥ 40 && (r.tree.drop 40).toString == (if r.path.isEmpty then "" else ":" ++ r.path) do
    throw "wrong writer subtree"
  let mut subjects : Std.HashMap String WriterSubject := {}
  let mut regular := []
  for e in c.entries do
    let full := base ++ e.path
    if subjects.contains full then throw s!"duplicate writer path '{full}'"
    -- A gitlink names a submodule: its pointer has no source file and no writer (checkout writes it as a directory)
    if ((snap.get? e.source).bind GitlinkRec.ofObject).isSome then continue
    let subject ← writerSubject snap c.repo e
    subjects := subjects.insert full subject
    if subject.mode == "100644" || subject.mode == "100755" then
      regular := (full, subject.mode, subject.blob) :: regular
  let atPath := fun (p : String) => match subjects[p]? with
    | some f => if f.mode == "100644" || f.mode == "100755" then (f.mode, f.blob) else ("", "")
    | none => ("", "")
  let mut walks : Std.HashMap String String := {}
  let mut views : Std.HashMap (String × String) Snapshot := {}
  let mut previous : Option (String × String) := none
  for sid in r.steps do
    let some obj := snap.get? sid | throw s!"missing writer step '{sid}'"
    let some s := StepRec.ofObject obj | throw s!"invalid writer step '{sid}'"
    unless s.id == sid && s.tool == tool && s.toValue == obj do throw s!"wrong writer step identity '{sid}'"
    let some subject := subjects[s.path]? | throw s!"foreign writer step '{sid}'"
    unless s.mode == subject.mode && s.blob == subject.blob do throw s!"{s.path}: wrong writer step subject"
    if let some (path, name) := previous then
      unless path < s.path || (path == s.path && name < s.name) do
        throw s!"duplicate or unordered writer step '{sid}'"
    previous := some (s.path, s.name)
    unless ["bytes", "syntax", "semantics", "meaning"].contains s.level do throw s!"invalid step level '{sid}'"
    -- A subtree does not carry its siblings' provenance. Check every read
    -- covered by this census, including negative lookups and directory walks.
    for read in s.reads do
      match read with
      | .blob p _ _ => if !p.startsWith base then continue
      | .walk pre filter _ =>
        if filter != "**" then throw s!"unsupported writer walk '{sid}'"
        if !pre.startsWith base then continue
        if !walks.contains pre then walks := walks.insert pre (walkDigest regular pre filter)
      unless read.holds atPath (fun pre _ => walks.getD pre "") do throw s!"stale writer read '{sid}'"
    let view ← (writerView foundation snap (s.outputs.map fun (i, cid) => (i, some cid))).mapError
      (fun why => s!"{s.path}: {s.name}: {why}")
    if s.level == "bytes" || s.outputs.isEmpty then continue
    views := views.insert (s.path, s.name) view
  let names := writers.map fun
    | .step name _ => name
    | .independent w => "independent:" ++ w.name
  unless names.eraseDups == names do throw "ambiguous writer registration"
  let rootContent := (Hash.contentIdOfBA r.toValue).hex
  let mut calls : Std.HashMap String WriterCall := {}
  for (full, subject) in subjects.toList do
    for w in writers do
      match w with
      | .step name write =>
        let some inputs := views[(full, name)]? | continue
        calls := calls.insert subject.path {subject, fullPath := full, name, inputs, write}
      | .independent writer =>
        if (writer.inputs full subject.sha).isEmpty then continue
        if (snap.get? (independentScope rootContent full subject writer)).isNone then continue
        let inputs ← independentView foundation snap r subject writer
        let name := "independent:" ++ writer.name
        calls := calls.insert subject.path {subject, fullPath := full, name, inputs, write := writer.write}
      break
  return calls

/-- The ids an object reaches: its kernel dependencies, and the ingest's links (root to census, tool and steps;
head to root; step to outputs; census to sources; gitlink to the root of its submodule, when it has one). -/
def reaches (o : SemObject) : List ObjId :=
  o.deps ++ match o with
    | .census c => c.entries.map (·.source)
    | o => match RootRec.ofObject o with
      | some r => r.census :: r.tool :: r.steps
      | none => match StepRec.ofObject o with
        | some s => s.outputs.map (·.1)
        | none => match GitlinkRec.ofObject o with
          | some g => if g.child.isEmpty then [] else [g.child]
          | none => (headRoot? o).toList

/-- Every id reachable from `roots` (the roots included; ids not stored are kept, so a dangling link shows).
Expanded frontier by frontier: each round adds at least one id or stops, so `fuel` (the store's size plus the
roots) bounds the rounds. -/
def closure (get : ObjId → Option SemObject) (fuel : Nat) (roots : List ObjId) : Std.HashSet ObjId := Id.run do
  let mut seen : Std.HashSet ObjId := {}
  let mut frontier : Array ObjId := #[]
  for r in roots do
    unless seen.contains r do
      seen := seen.insert r
      frontier := frontier.push r
  for _ in [0:fuel + 1] do
    if frontier.isEmpty then break
    let mut next := #[]
    for i in frontier do
      for j in ((get i).map reaches).getD [] do
        unless seen.contains j do
          seen := seen.insert j
          next := next.push j
    frontier := next
  return seen

end Noema.Ingest
