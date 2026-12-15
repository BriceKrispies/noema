import Noema.Layer1.SourceSeq
import Noema.Graph.Hash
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
   (toolTyId, .type ⟨0, [⟨"Tool", [.str, .str]⟩]⟩)]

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

/-- The ids an object reaches: its kernel dependencies, and the ingest's links (root to census, tool and steps;
head to root; step to outputs; census to sources). -/
def reaches (o : SemObject) : List ObjId :=
  o.deps ++ match o with
    | .census c => c.entries.map (·.source)
    | o => match RootRec.ofObject o with
      | some r => r.census :: r.tool :: r.steps
      | none => match StepRec.ofObject o with
        | some s => s.outputs.map (·.1)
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
