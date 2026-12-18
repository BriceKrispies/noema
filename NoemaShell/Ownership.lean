import Noema.Api.Ownership
import NoemaShell.Plugin
import NoemaShell.Store

/-! A generation is a plugin output of its own checked transaction, not a
source elaboration. The two projections can use the session snapshot or
the shell's read-only pinned transaction. -/
namespace NoemaShell.Ownership
open Noema Noema.Api Noema.Json Noema.Api.Ownership

abbrev Reply := Except (Int × String × J) J

private def receipt (sv : Server) (p : J) : Except String J := do
  let some rev := sv.api.store.head Noema.Store.mainBranch >>= sv.api.store.getRev
    | throw "no source revision"
  let (id, obj, additional) ← projectBundle rev p
  unless rev.snapshot.get? Noema.Layer1.SourceSeq.id == some Noema.Layer1.SourceSeq.object.2 do
    throw "missing or changed sequence type"
  let mut ops := #[]
  for (k, v) in types ++ additional ++ [(id, obj)] do
    if (rev.snapshot.get? k).isSome then throw s!"ownership object already present '{k}'"
    ops := ops.push (J.obj [("put", .arr [.str k, encObject v])])
  let tx := J.obj [("ops", .arr ops.toList), ("author", .str "noema-ingest"),
    ("message", .str "Record selected link inputs"), ("authorizedChanges", .arr [])]
  return .obj [("generationObject", .str id), ("generationContent", .str (cid obj)),
    ("baseSnapshot", .str rev.snapId.hex), ("complete", .bool false), ("_commit", tx)]

private def asReply (r : Except String J) : Reply :=
  r.mapError fun why => (eRejected, "ownership: " ++ why, .null)

private def session (sv : Server) (p : J) (reverse : Bool) : Except String J := do
  let some rev := sv.api.store.head Noema.Store.mainBranch >>= sv.api.store.getRev
    | throw "no ownership revision"
  unless rev.snapId.hex == (← pin p "snapshot") do throw "wrong current snapshot"
  (query (m := Id) rev.snapshot.get? p reverse).run

def sources := "ownership.sources"
def consumers := "ownership.consumers"

def plugin : Plugin := {
  name := "ownership"
  methods := fun _ => [
    ("ownership.record", "Record observed selected-provider paths in a checked transaction. Pass graph (schema-1 JSON text), external graphSha256, policySha256, baseSnapshot, commit, ordered toolHashes, and images [[origin, artifact ID, SHA-256], ...]. Optional producers are pinned [label, image] JSON strings, one per origin. Requires the original ingest revision. Verify the commit receipt. No release or role certificate.",
      fun sv p => pure (asReply (receipt sv p))),
    (sources, "Selected link inputs for image (artifact ID). Requires snapshot, generationContent, baseSnapshot, policySha256, graphSha256.",
      fun sv p => pure (asReply (session sv p false))),
    (consumers, s!"Selected link consumers for source (Git path) or sources (1–{maxConsumerSources} distinct paths, at most {maxConsumerSourceBytes} UTF-8 bytes total). Batch results are in request order and any missing path refuses the batch. Requires snapshot, generationContent, baseSnapshot, policySha256, graphSha256.",
      fun sv p => pure (asReply (session sv p true)))]
}

def pinned (db method : String) (p : J) : IO Reply := do
  let .ok snapshot := pin p "snapshot" | return .error (eParams, "missing ownership snapshot", .null)
  let read := Store.withPinnedRead db Noema.Store.mainBranch snapshot fun get =>
    (query get p (method == consumers)).run
  match ← read.run with
  | .ok result => return asReply result
  | .error e => return .error (eRejected, "ownership: " ++ e.describe, .null)

end NoemaShell.Ownership
