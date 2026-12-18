import NoemaShell.Ownership
import NoemaShell.Rpc

/-! WG-7194 integration control for the combined stack. RPC dispatch calls
native telemetry, so the interpreter alone cannot execute this control.
On Windows run these commands from the repository root after scripts/test.sh.
Use a fresh output directory outside the repository in place of OUT.

    lake env lean -DwarningAsError=true -c OUT/controller.c scripts/TestOwnership.lean
    lake env leanc -O1 -o OUT/controller.exe OUT/controller.c .lake/build/lib/noema_NoemaShell.a .lake/build/lib/noema_Noema.a .lake/build/lib/noemasqlite.a -lbcrypt -ladvapi32 -luserenv -lpsapi -lws2_32 -lole32 -lshell32
    OUT/controller.exe

The synthetic observation exercises both directions and the exact transaction
delta. Release coverage requires independent production observations. -/
open Noema Noema.Api Noema.Api.Ownership Noema.Ingest Noema.Json NoemaShell

private def h (s : String) := Hash.sha256HexBA s.toUTF8

private def replaceField (p : J) (k : String) (v : J) : J :=
  match p with
  | .obj kvs => .obj (kvs.map fun (n,x) => (n, if n == k then v else x))
  | _ => .null

private def runRpc (sv : Server) (method : String) (p : J) : IO (Server × J) := do
  let hooks : Rpc.Hooks := { shell := NoemaShell.Ownership.plugin.methods "." }
  let (next, raw) ← Rpc.step hooks sv (Rpc.request method p.render)
  return (next, ← IO.ofExcept (parse raw))

private def mustRefuse (sv : Server) (method : String) (params : J) : IO Unit := do
  let (after, j) ← runRpc sv method params
  if Rpc.storeChanged sv after || (j.get? "error").isNone then
    throw (IO.userError s!"unexpected success in {method}: {j.render}")

private def checkBatch (sv : Server) (params : J) : IO Unit := do
  let (next, reply) ← runRpc sv "ownership.record" params
  let some result := reply.get? "result" | throw (IO.userError reply.render)
  let some rev := next.api.store.getRev 3 | throw (IO.userError reply.render)
  let some content := result.get? "generationContent" | throw (IO.userError "no generation pin")
  let pins := [("snapshot", J.str rev.snapId.hex), ("generationContent", content)] ++
    ["graphSha256", "policySha256", "baseSnapshot"].map (fun k => (k, (params.get? k).getD .null))
  let consumers := "ownership.consumers"
  let batch := fun v => J.obj (("sources", v) :: pins)
  let ask : J → IO J := fun p => do
    let (after, j) ← runRpc next consumers p
    let some r := j.get? "result" | throw (IO.userError j.render)
    if Rpc.storeChanged next after then throw (IO.userError "read changed store")
    pure r
  let a ← ask (.obj (("source", .str "a.h") :: pins))
  let b ← ask (.obj (("source", .str "unit") :: pins))
  let some (.arr inputs) := a.get? "paths" | throw (IO.userError "missing repeated includes")
  unless inputs.map (fun v => ((v.get? "ordinals").getD .null).render) == ["[0,2,4]", "[0,2,6]"] do
    throw (IO.userError "changed include occurrences")
  for (names, expected) in [(["a.h","unit"], [a,b]), (["unit","a.h"], [b,a]), (["unit"], [b])] do
    let q := batch (.arr (names.map J.str))
    let actual ← ask q
    unless actual.render == (J.obj [("results", .arr expected)]).render do
      throw (IO.userError "batched and scalar consumers disagree")
    for (k,_) in pins do mustRefuse next consumers (replaceField q k (.str (h "wrong")))
  for bad in [J.null, .str "unit", .arr [], .arr [.str "unit", .str ""], .arr [.str "a.h", .null],
              .arr [.str "unit", .str "unit"], .arr [.str "unit", .str "absent"]] do
    mustRefuse next consumers (batch bad)
  let one := J.arr [.str "unit"]
  mustRefuse next consumers (.obj (("source", .str "unit") :: ("sources", one) :: pins))
  mustRefuse next "ownership.sources" (batch one)
  -- Check limits before any object lookup, independently of whether the paths exist.
  let many := (List.range (maxConsumerSources + 1)).map fun i => J.str (toString i)
  let large := J.str (String.ofList (List.replicate (maxConsumerSourceBytes / 2) 'π'))
  for (items, why) in [(many, "invalid source count"), ([large, .str "x"], "source paths too large")] do
    let .error reason := (query (m := Id) (fun _ => none) (batch (.arr items)) true).run
      | throw (IO.userError "accepted oversized request")
    unless reason == why do throw (IO.userError s!"unexpected batch refusal: {reason}")

def main : IO Unit := do
  let tool := h "tool"
  let tree := (h "tree" |>.take 40).toString
  let commit := (h "commit" |>.take 40).toString
  let rid := rootId "sample" tree tool
  let source := sourceOf "sample" ⟨"unit", "100644", Git.objectName .blob "x".toUTF8, [120]⟩
  let sid := sourceId "sample" source.mode source.gitBlob source.path
  let inc := { source with path := "a.h" }
  let iid := sourceId "sample" inc.mode inc.gitBlob inc.path
  let config := { source with path := "config" }
  let configId := sourceId "sample" config.mode config.gitBlob config.path
  let toolPin := { source with path := "pin" }
  let pinId := sourceId "sample" toolPin.mode toolPin.gitBlob toolPin.path
  -- A reader can own the Git symlink blob and still observe a miss when
  -- probing the same name through the regular-file lookup interface.
  let link := sourceOf "sample" ⟨"link", "120000", Git.objectName .blob "unit".toUTF8, "unit".toUTF8.toList⟩
  let lid := sourceId "sample" link.mode link.gitBlob link.path
  let step : StepRec := ⟨"fixture", tool, link.path, link.mode, link.gitBlob,
    [.blob link.path "" "", .walk "other/" "**" (h "")], [], "bytes", "fixture"⟩
  let compiler : StepRec := ⟨"compiler", tool, source.path, source.mode, source.gitBlob,
    [.walk "empty/" "**" (h ""), .walk "empty/" "**" (h "")], [], "bytes", "fixture"⟩
  let c : CensusDecl := ⟨"sample", tree, [⟨"a.h", iid, "bytes", "fixture"⟩,
    ⟨"config", configId, "bytes", "fixture"⟩, ⟨"link", lid, "bytes", "fixture"⟩,
    ⟨"pin", pinId, "bytes", "fixture"⟩, ⟨"unit", sid, "bytes", "fixture"⟩]⟩
  let r : RootRec := ⟨"sample", "", tree, censusIdOf c, toolId tool, [step.id, compiler.id]⟩
  let worker := toolValue tool Lean.versionString
  let snap := (recordTypes ++ [(sid, .source source), (iid, .source inc), (lid, .source link), (step.id, step.toValue),
    (configId, .source config), (pinId, .source toolPin), (compiler.id, compiler.toValue),
    (r.census, .census c), (r.tool, worker),
    (rid, r.toValue), (headId "sample" "", headValue rid)]).foldl
      (fun s (id,o) => s.insert id o) genesisSnapshot
  let store := (genesisStore.commitRev Store.mainBranch [1] snap "sample" "ingest" 1 []).1
  let sv := { Server.init with api := { Server.init.api with store } }
  let some rev := store.getRev 2 | throw (IO.userError "missing fixture")
  let base := rev.snapId.hex
  let subject := J.obj [("commit", .str commit), ("policy", .str (h "policy")), ("revision", .num 2),
    ("root", .str rid), ("rootContent", .str (cid r.toValue)), ("snapshot", .str base),
    ("toolContent", .str (cid worker)), ("tree", .str tree)]
  let root := "generation:" ++ rid
  let image := "artifact:bin/image"
  let provider := "artifact:input.o"
  let generated := "artifact:generated"
  let sectionOnly := "artifact:static.o"
  let reader := "reader:" ++ step.id
  let compilerReader := "reader:" ++ compiler.id
  let node := fun (kind content : String) => J.obj [("kind", .str kind), ("content", .str content)]
  let runtime := "artifact:runtime/" ++ h "trace" ++ "/1"
  let ns := J.obj [(root, node "generation" (h subject.render)), ("tool:" ++ r.tool, node "tool" (cid worker)),
    ("tool:registered/0", node "tool" tool),
    (runtime, node "artifact" (h "image")),
    (generated, node "artifact" (h "generated")),
    (sectionOnly, node "artifact" (h "static")),
    (image, node "artifact" (h "image")), (provider, node "artifact" (h "provider")),
    (reader, node "reader" (cid step.toValue)),
    (compilerReader, node "reader" (cid compiler.toValue)),
    ("directory:**/empty/", node "directory" (h "")), ("directory:**/other/", node "directory" (h "")),
    ("absent:link", node "absent" (h (J.arr [.str "blob", .str "link", .str "", .str ""]).render)),
    ("source:a.h", .obj [("kind", .str "source"), ("content", .str (cid (.source inc))),
      ("mode", .str inc.mode), ("gitBlob", .str inc.gitBlob), ("source", .str iid),
      ("sha256", .str inc.sha256)]),
    ("source:config", .obj [("kind", .str "source"), ("content", .str (cid (.source config))),
      ("mode", .str config.mode), ("gitBlob", .str config.gitBlob), ("source", .str configId),
      ("sha256", .str config.sha256)]),
    ("source:pin", .obj [("kind", .str "source"), ("content", .str (cid (.source toolPin))),
      ("mode", .str toolPin.mode), ("gitBlob", .str toolPin.gitBlob), ("source", .str pinId),
      ("sha256", .str toolPin.sha256)]),
    ("source:link", .obj [("kind", .str "source"), ("content", .str (cid (.source link))),
      ("mode", .str link.mode), ("gitBlob", .str link.gitBlob), ("source", .str lid),
      ("sha256", .str link.sha256)]),
    ("source:unit", .obj [("kind", .str "source"), ("content", .str (cid (.source source))),
      ("mode", .str source.mode), ("gitBlob", .str source.gitBlob), ("source", .str sid),
      ("sha256", .str source.sha256)])]
  let edge := fun (k a b : String) => J.arr [.str k, .str a, .str b]
  let subjectEdges := [edge "image" root image, edge "direct-object" image provider]
  let selected := edge "selected-provider" image provider
  let owner := edge "compiled-from" provider "source:unit"
  let header := edge "include" provider "source:unit"
  let via := edge "generated-from" provider generated
  let embedded := edge "embedded" generated "source:unit"
  let generatedOwner := edge "compiled-from" generated "source:unit"
  let configEdge := edge "build-config" generated "source:config"
  let pinEdge := edge "toolchain-pin" generated "source:pin"
  let membership := edge "compiler-walk" generated "directory:**/empty/"
  let walkRead := edge "walk" compilerReader "directory:**/empty/"
  let paramsOf := fun (origin : String) (es : List J) =>
    let graph := (J.obj [("schema", .num 1), ("nodes", ns), ("subject", subject), ("crossings", .arr []),
      ("observations", .obj [(h subject.render, .arr [edge "registration" root "tool:registered/0"]),
        (cid step.toValue, .arr [edge "uses" reader ("tool:" ++ r.tool),
          edge "subject" reader "source:link", edge "miss" reader "absent:link", edge "walk" reader "directory:**/other/"]),
        (cid compiler.toValue, .arr [edge "uses" compilerReader ("tool:" ++ r.tool),
          edge "subject" compilerReader "source:unit", walkRead, walkRead]),
        (origin, .arr (subjectEdges ++ es))])]).render
    J.obj [("graph", .str graph), ("graphSha256", .str (h graph)), ("policySha256", .str (h "policy")),
      ("baseSnapshot", .str base), ("commit", .str commit), ("toolHashes", .arr [.str tool]),
      ("images", .arr [.arr [.str origin, .str image, .str (h "image")]])]
  let params := paramsOf (h "origin")
  -- The producer comes from the original observation. Rehashing a
  -- different graph cannot remove even one of several contributors.
  let unit := fun (name digest : String) (count : Int) => J.obj [
    ("object", .str name), ("sha256", .str (h digest)), ("selectedDefinitions", .num count),
    ("contributesSections", .bool true)]
  let symbols := J.obj [("input.o", .arr [.arr [.str "main", .num 1]]),
    ("generated", .arr [.arr [.str "other", .num 2]]), ("static.o", .arr [])]
  let raw := (J.arr [.str "lake-image/image", .obj [("exe", .str "bin/image"), ("sha256", .str (h "image")),
    ("selection", .obj [("providers", symbols)]), ("objects", .arr [
      unit "input.o" "provider" 1, unit "generated" "generated" 1, unit "static.o" "static" 0])]]).render
  let origin := h raw
  let request := fun es => match paramsOf origin es with
    | .obj fs => J.obj (("producers", .arr [.str raw]) :: fs)
    | _ => .null
  let observed := [edge "direct-object" image generated, edge "direct-object" image sectionOnly]
  let live := [edge "selected-provider" image generated, selected, owner, generatedOwner]
  let full := request (observed ++ live)
  mustRefuse sv "ownership.record" (request (observed ++ [selected, owner, generatedOwner]))
  mustRefuse sv "ownership.record" (request (observed ++ [selected, edge "selected-provider" image generated,
    owner, generatedOwner]))
  mustRefuse sv "ownership.record" (request (observed.take 1 ++ live))
  mustRefuse sv "ownership.record" (request (observed ++ live ++ [edge "discarded-object" image sectionOnly]))
  mustRefuse sv "ownership.record" (replaceField full "producers" (.arr [.str (raw ++ " ")]))
  mustRefuse sv "ownership.record" (replaceField full "producers" (.arr []))
  let (produced, recorded) ← runRpc sv "ownership.record" full
  let some producedRev := produced.api.store.getRev 3 | throw (IO.userError recorded.render)
  let some stored := producedRev.snapshot.get? (producerKey origin) | throw (IO.userError "missing producer")
  unless attached (producerKey origin) stored == some rid do throw (IO.userError "orphan producer")
  let some receipt := recorded.get? "result" | throw (IO.userError recorded.render)
  let ask := J.obj [("snapshot", .str producedRev.snapId.hex), ("image", .str image),
    ("generationContent", (receipt.get? "generationContent").getD .null), ("baseSnapshot", .str base),
    ("policySha256", .str (h "policy")), ("graphSha256", (full.get? "graphSha256").getD .null)]
  let (_, reply) ← runRpc produced "ownership.sources" ask
  let some answer := reply.get? "result" | throw (IO.userError reply.render)
  let expected := J.arr [.arr [.str origin, .str image, .str (cid stored), .num 2,
    .arr [.arr [.str sectionOnly, .str (h "static")]]]]
  unless (answer.get? "producerRecords").map J.render == some expected.render &&
      (answer.get? "complete").map J.render == some "false" do throw (IO.userError "wrong producer scope")
  for replacement in [none, some worker] do
    let broken := fun k => if k == producerKey origin then replacement else producedRev.snapshot.get? k
    if ((query (m := Id) broken ask false).run).isOk then throw (IO.userError "accepted missing or stale producer")
  let p := params [selected, owner, header, header]
  -- Both endpoints exist and the runtime image has the installed bytes.
  -- Neither direction can make a loader occurrence a build input.
  for extra in [edge "link-input" image runtime, edge "generated-from" runtime image] do
    mustRefuse sv "ownership.record" (params [selected, owner, header, header, extra])
  let repeated := edge "include" provider "source:a.h"
  checkBatch sv (params [selected, owner, repeated, header, repeated])
  let generatedInputs := [selected, via, generatedOwner]
  let completeInputs := generatedInputs ++ [configEdge, pinEdge, embedded]
  let generatedRecord ← IO.ofExcept (project rev (params (completeInputs ++ [membership, membership])))
  unless attached generatedRecord.1 generatedRecord.2 == some rid do throw (IO.userError "orphan generation")
  mustRefuse sv "ownership.record" (params (completeInputs ++ [edge "compiler-walk" generated "directory:**/other/"]))
  mustRefuse sv "ownership.record" (params (completeInputs ++ [membership, membership, membership]))
  for tail in [[], [configEdge], [pinEdge], [pinEdge, configEdge], [configEdge, configEdge, pinEdge],
               [configEdge, edge "toolchain-pin" generated "source:config"], [embedded, configEdge, pinEdge]] do
    mustRefuse sv "ownership.record" (params (generatedInputs ++ tail))
  mustRefuse sv "ownership.record" (params [selected, owner, edge "build-config" provider "source:config"])
  mustRefuse sv "ownership.record" (replaceField p "images" (.arr []))
  mustRefuse sv "ownership.record" (replaceField p "toolHashes" (.arr [.str (h "other")]))
  for k in ["graphSha256", "policySha256", "baseSnapshot", "commit"] do
    mustRefuse sv "ownership.record" (replaceField p k (.str (h "foreign")))
  for es in [[owner], [selected], [selected, selected, owner], [selected, owner, owner],
             [selected, via, embedded], [selected, via, owner, generatedOwner],
             [selected, owner, edge "discarded-object" image provider],
             [selected, edge "compiled-from" provider "source:link"],
             [selected, edge "compiled-from" provider "source:absent"]] do
    mustRefuse sv "ownership.record" (params es)
  let (next, reply) ← runRpc sv "ownership.record" p
  let some result := reply.get? "result" | throw (IO.userError reply.render)
  let some head := next.api.store.getRev 3 | throw (IO.userError reply.render)
  unless head.parents == [2] && head.snapshot.entries.length == snap.entries.length + 4 do
    throw (IO.userError "unexpected transaction delta")
  mustRefuse next "ownership.record" p
  let some graph := p.get? "graphSha256" | throw (IO.userError "no graph pin")
  let some content := result.get? "generationContent" | throw (IO.userError "no generation pin")
  let pins := [("graphSha256",graph), ("policySha256", J.str (h "policy")), ("snapshot", J.str head.snapId.hex),
    ("baseSnapshot", J.str base), ("generationContent", content)]
  let mut answers := #[]
  for (method, target, value) in [("ownership.sources","image",image), ("ownership.consumers","source","unit")] do
    let q := J.obj ((target,J.str value) :: pins)
    let (_, response) ← runRpc next method q
    let some result := response.get? "result" | throw (IO.userError response.render)
    let some (.bool false) := result.get? "complete" | throw (IO.userError "incorrect certification")
    let some (.arr paths) := result.get? "paths" | throw (IO.userError "missing paths")
    unless paths.map (fun v => ((v.get? "ordinals").getD .null).render) == ["[0,2,3]", "[0,2,4]", "[0,2,5]"] do
      throw (IO.userError "repeated occurrences changed")
    answers := answers.push result.render
    for (k,_) in pins do mustRefuse next method (replaceField q k (.str (h "wrong")))
    mustRefuse next method (replaceField q target (.str "other"))
  unless answers[0]? == answers[1]? do throw (IO.userError "query directions disagree")
