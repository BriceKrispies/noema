import Noema.Api.Json
import Noema.Ingest.Repo
import Noema.Ingest.Steps
import Noema.Rev.Store

/-! A separately pinned projection of schema-1 ownership observations. A path
starts at a selected provider in one link origin and reaches a Git input of
that same origin. No inference from names, offered members or registration.
The caller pins observations independently, after observer replay. This
checks the join to the store, never the linker, roles or completeness. -/
namespace Noema.Api.Ownership
open Noema Noema.Json Noema.Ingest Noema.Layer1

def sha (s : String) (n := 64) := s.length == n && s.toList.all ("0123456789abcdef".contains ·)
def cid (o : SemObject) := (Hash.contentIdOfBA o).hex

def fields (j : J) : Except String (List (String × J)) := do
  let .obj xs := j | throw "expected an object"
  let mut seen : Std.HashSet String := {}
  for (k, _) in xs do
    if seen.contains k then throw s!"duplicate field '{k}'"
    seen := seen.insert k
  return xs

def exact (j : J) (keys : List String) : Except String Unit := do
  unless ((← fields j).map Prod.fst).mergeSort (· < ·) == keys.mergeSort (· < ·) do
    throw "missing or unsupported fields"

def string (j : J) (k : String) : Except String String := do
  let some (.str s) := j.get? k | throw s!"missing '{k}'"
  if s.isEmpty then throw s!"empty '{k}'"
  return s

def pin (j : J) (k : String) : Except String String := do
  let s ← string j k
  unless sha s do throw s!"invalid pin '{k}'"
  return s

def table (j : J) (k : String) : Except String (List (String × J)) := do
  let some v := j.get? k | throw s!"missing '{k}'"
  fields v

def pathTy := "ownership.InputPath.v1"
def imageTy := "ownership.Image.v1"
def genTy := "ownership.Generation.v1"
def key (graph : String) := "ownership.generation:" ++ graph
def kinds := ["compiled-from", "include", "embedded", "build-recorder"]

/-- Include observations in the reachability listing of their ingest root.
All path endpoints already belong to that root's census. -/
def attached (id : ObjId) : SemObject → Option ObjId
  | .value ⟨.adt ty [], .con t 0 [.lit (.str g), _, _, _, .lit (.str root), _, _, _]⟩ =>
    if ty == genTy && t == genTy && id == key g then some root else none
  | _ => none

/-- The image edge has ordinal zero. Each path retains its selected-provider
ordinal, optional generated-from ordinal (-1 for direct), and input ordinal.
The last fields identify a census source by path, object id and content id. -/
def types : List (ObjId × SemObject) :=
  [(pathTy, .type ⟨0, kinds.map fun k =>
    ⟨k, [.int, .str, .str, .int, .str, .str, .int, .str, .str, .str]⟩⟩),
   (imageTy, .type ⟨0, [⟨"Image", [.str, .str, .str, SourceSeq.ty (.adt pathTy [])]⟩]⟩),
   (genTy, .type ⟨0, [⟨"Generation", [.str, .str, .str, .str, .str, .str, .str,
      SourceSeq.ty (.adt imageTy [])]⟩]⟩)]

structure Node where
  content : String
  source : String := ""
  regular : Bool := false

abbrev Nodes := Std.HashMap String Node

private def nodesOf (rev : Revision) (c : CensusDecl) (graph : J) : Except String Nodes := do
  let snap := rev.snapshot
  let mut files : Std.HashMap String String := {}
  for e in c.entries do
    if files.contains e.path then throw "duplicate census path"
    files := files.insert e.path e.source
  if files.isEmpty then throw "empty census"
  let mut nodes : Nodes := {}
  for (id, node) in ← table graph "nodes" do
    discard <| fields node
    let kind ← string node "kind"
    let content ← pin node "content"
    unless ["generation", "source", "artifact", "tool", "reader", "object", "directory", "absent",
            "external", "process", "staged", "exit"].contains kind do throw "unknown ownership node"
    unless id.startsWith (kind ++ ":") && id.length > kind.length + 1 do throw "incorrect node kind"
    let mut source := ""
    let mut regular := false
    if kind == "source" then
      let path := (id.drop 7).toString
      let some sid := files[path]? | throw s!"source outside census '{path}'"
      files := files.erase path
      let some (.source s) := snap.get? sid | throw s!"missing source '{path}'"
      unless sid == (← string node "source") && s.repo == c.repo && s.path == path &&
          sourceId c.repo s.mode s.gitBlob path == sid && s.mode == (← string node "mode") &&
          s.gitBlob == (← string node "gitBlob") && s.sha256 == (← pin node "sha256") &&
          cid (.source s) == content do throw s!"stale source '{path}'"
      -- A reader can own a symlink blob. Only regular files participate in
      -- positive input lookups or selected-provider paths.
      source := sid
      regular := ["100644", "100755"].contains s.mode
      unless regular || s.mode == "120000" do throw "unknown Git mode"
    if kind == "object" || kind == "reader" then
      let k := (id.drop 7).toString
      unless (rev.cmap.get.get? k).map (·.hex) == some content do throw s!"stale stored object '{k}'"
    nodes := nodes.insert id ⟨content, source, regular⟩
  unless files.isEmpty do throw "missing census sources"
  return nodes

structure Edge where
  index : Nat
  rel : String
  src : String
  dst : String

/-- Only the link observer's vocabulary is accepted in a link origin. -/
private def linkSorts : String → Option (String × String)
  | "image" => some ("generation:", "artifact:")
  | "compiled-from" | "include" | "embedded" | "build-recorder" => some ("artifact:", "source:")
  | "uses-compiler" => some ("artifact:", "tool:")
  | "system-include" => some ("artifact:", "external:")
  | "generated-from" | "selected-provider" | "initializer" | "link-input" | "archive-member"
  | "direct-object" | "extracted-member" | "unextracted-member" | "discarded-object" =>
      some ("artifact:", "artifact:")
  | _ => none

private def bound (nodes : Nodes) (id : String) : Except String Node := do
  let some n := nodes[id]? | throw s!"missing endpoint '{id}'"
  return n

/-- Resolve each selected object through exactly one direct or generated
source. Repeated include and embedded edges remain distinct occurrences. -/
def imageValue (nodes : Nodes) (root origin image expected : String) (es : Array Edge) :
    Except String DataVal := do
  let some first := es[0]? | throw "empty link origin"
  unless first.rel == "image" && first.src == root && first.dst == image &&
      (← bound nodes image).content == expected do throw "wrong image binding"
  let mut outgoing : Std.HashMap String (Array Edge) := {}
  let mut selected : Array Edge := #[]
  let mut loaded : Std.HashSet String := {}
  let mut discarded : Std.HashSet String := {}
  let mut live : Std.HashSet String := {}
  for e in es, i in [:es.size] do
    let some (a,b) := linkSorts e.rel | throw s!"unsupported link relation '{e.rel}'"
    unless e.index == i && e.src.startsWith a && e.dst.startsWith b &&
        nodes.contains e.src && nodes.contains e.dst && (i == 0 || e.rel != "image") do
      throw "wrong link occurrence or endpoint"
    if ["direct-object", "selected-provider", "initializer", "discarded-object"].contains e.rel &&
        e.src != image then throw "foreign image in link origin"
    if e.rel == "direct-object" || e.rel == "extracted-member" then loaded := loaded.insert e.dst
    if e.rel == "discarded-object" then discarded := discarded.insert e.dst
    if e.rel == "selected-provider" then
      if live.contains e.dst then throw "duplicate selected provider"
      live := live.insert e.dst
      selected := selected.push e
    if e.rel == "generated-from" || kinds.contains e.rel then
      outgoing := outgoing.insert e.src ((outgoing.getD e.src #[]).push e)
  if selected.isEmpty then throw "missing selected providers"
  let mut paths := #[]
  for p in selected do
    unless loaded.contains p.dst && !discarded.contains p.dst do throw "inactive selected provider"
    let direct := outgoing.getD p.dst #[]
    let (via, target) ← match (direct.filter (·.rel == "generated-from")).toList with
      | [] => pure ((-1 : Int), p.dst)
      | [g] => do
        unless direct.size == 1 && g.dst != p.dst do throw "ambiguous generated source"
        pure (Int.ofNat g.index, g.dst)
      | _ => throw "multiple generated sources"
    let inputs := outgoing.getD target #[]
    unless (inputs.filter (·.rel == "compiled-from")).size == 1 do
      throw s!"missing or ambiguous source for '{p.dst}'"
    for input in inputs do
      let tag := kinds.idxOf input.rel
      if tag >= kinds.length then throw "unsupported generation chain"
      let n ← bound nodes input.dst
      unless n.regular && !n.source.isEmpty do throw "unbound or nonregular source"
      paths := paths.push (DataVal.con pathTy tag [natD p.index, strD p.dst,
        strD (← bound nodes p.dst).content, .lit (.int via), strD target, strD (← bound nodes target).content,
        natD input.index, strD (input.dst.drop 7).toString, strD n.source, strD n.content])
  return .con imageTy 0 [strD origin, strD image, strD expected, SourceSeq.pack paths]

private def otherSorts : String → Option (String × String)
  | "registration" => some ("generation:", "tool:")
  | "uses" => some ("reader:", "tool:")
  | "subject" | "read" => some ("reader:", "source:")
  | "miss" => some ("reader:", "absent:")
  | "walk" => some ("reader:", "directory:")
  | "output" => some ("reader:", "object:")
  | "declared-generator" | "declared-input" => some ("source:", "source:")
  | "launch" => some ("process:", "process:")
  | "load" | "runs" => some ("process:", "artifact:")
  | "stages" => some ("process:", "source:")
  | "present-at-start" | "mapped" | "named-in-argv" => some ("process:", "staged:")
  | "same-sha256" => some ("staged:", "source:")
  | "exited" => some ("process:", "exit:")
  | _ => none

/-- Reader events already have an authoritative ordered store representation.
Check the projection against it, retaining repeated outputs and misses. -/
private def checkReader (nodes : Nodes) (r : RootRec) (snap : Snapshot) (sid origin : String)
    (entries : List J) : Except String Unit := do
  let some obj := snap.get? sid | throw "missing reader"
  let some step := StepRec.ofObject obj | throw "invalid reader"
  unless step.toValue == obj && step.id == sid && toolId step.tool == r.tool do throw "stale reader"
  let reader := "reader:" ++ sid
  unless (← bound nodes reader).content == origin do throw "foreign reader origin"
  unless (← bound nodes ("source:" ++ step.path)).source ==
      sourceId r.repo step.mode step.blob step.path do throw "stale reader subject"
  let edge := fun (rel dst : String) => J.arr [.str rel, .str reader, .str dst]
  let mut expected := #[edge "uses" ("tool:" ++ r.tool), edge "subject" ("source:" ++ step.path)]
  for read in step.reads do
    match read with
    | .blob path mode blob =>
      if mode.isEmpty != blob.isEmpty then throw "incomplete lookup"
      let observed := match nodes["source:" ++ path]? with
        | some n => if n.regular then n.source else ""
        | none => ""
      unless observed == (if mode.isEmpty then "" else sourceId r.repo mode blob path) do
        throw "stale lookup"
      expected := expected.push (if mode.isEmpty then edge "miss" ("absent:" ++ path)
        else edge "read" ("source:" ++ path))
    | .walk pre filter digest =>
      let id := "directory:**/" ++ pre
      unless filter == "**" && (← bound nodes id).content == digest do throw "wrong walk binding"
      expected := expected.push (edge "walk" id)
  for (id, hash) in step.outputs do
    unless (← bound nodes ("object:" ++ id)).content == hash do throw "wrong output binding"
    expected := expected.push (edge "output" ("object:" ++ id))
  unless expected.size == entries.length do throw "incomplete reader observations"
  for actual in entries, wanted in expected do
    unless actual.render == wanted.render do throw "changed reader observation"

private def imageRows (nodes : Nodes) (root : String) (r : RootRec) (rev : Revision)
    (params graph : J) : Except String DataVal := do
  let some (.arr tools) := params.get? "toolHashes" | throw "missing tool pins"
  let mut registrations := #[]
  let mut hashes := #[]
  for value in tools, i in [:tools.length] do
    let .str hash := value | throw "invalid tool pin"
    hashes := hashes.push hash
    let id := "tool:registered/" ++ toString i
    if i > 0 && hash == "absent" then
      if nodes.contains id then throw "unexpected registered tool"
    else
      unless sha hash && (← bound nodes id).content == hash do throw "wrong registered tool"
      registrations := registrations.push (J.arr [.str "registration", .str root, .str id])
  let toolHash := if let [hash] := hashes.toList then hash else
    Hash.sha256HexBA ("\n".intercalate hashes.toList).toUTF8
  unless !registrations.isEmpty && toolId toolHash == r.tool do throw "wrong ingest toolchain"
  let generation := (← bound nodes root).content
  let mut registered := false
  let some (.arr pins) := params.get? "images" | throw "missing image policy"
  if pins.isEmpty then throw "empty image policy"
  let mut wanted : Std.HashMap String (String × String) := {}
  let mut ids : Std.HashSet String := {}
  for row in pins do
    let .arr [.str origin, .str image, .str content] := row | throw "invalid image pin"
    unless sha origin && sha content && image.startsWith "artifact:" &&
        !wanted.contains origin && !ids.contains image do throw "invalid or duplicate image pin"
    wanted := wanted.insert origin (image, content)
    ids := ids.insert image
  let mut readers : Std.HashMap String String := {}
  for sid in r.steps do
    let some hash := rev.cmap.get.get? sid | throw "missing reader content"
    if readers.contains hash.hex then throw "duplicate reader origin"
    readers := readers.insert hash.hex sid
  let mut out := #[]
  for (origin, rows) in ← table graph "observations" do
    let .arr entries := rows | throw "invalid origin"
    unless sha origin && !entries.isEmpty do throw "invalid or empty origin"
    if origin == generation then
      unless rows.render == (J.arr registrations.toList).render do throw "changed tool registrations"
      registered := true
    let mut es := #[]
    let link := wanted.contains origin
    for row in entries do
      let .arr [.str rel, .str src, .str dst] := row | throw "invalid ownership edge"
      unless nodes.contains src && nodes.contains dst do throw "dangling ownership edge"
      if link then
        es := es.push (Edge.mk es.size rel src dst)
      else
        let some (a,b) := otherSorts rel | throw "unknown relation or unselected link origin"
        unless src.startsWith a && dst.startsWith b do throw "wrong observation endpoint"
        if a == "reader:" && !readers.contains origin then throw "foreign reader"
        if rel == "registration" && origin != generation then throw "foreign registration"
    if let some sid := readers[origin]? then
      checkReader nodes r rev.snapshot sid origin entries
      readers := readers.erase origin
    if let some (image, expected) := wanted[origin]? then
      out := out.push (← imageValue nodes root origin image expected es)
      wanted := wanted.erase origin
  unless wanted.isEmpty do throw "missing pinned image"
  unless registered do throw "missing tool registrations"
  unless readers.isEmpty do throw "missing reader observations"
  return SourceSeq.pack out

/-- The base must be the original ingest. The next snapshot will contain
this value, so its own hash must never enter the value's preimage. -/
def project (rev : Revision) (params : J) : Except String (ObjId × SemObject) := do
  exact params ["graph", "graphSha256", "policySha256", "baseSnapshot", "commit", "images", "toolHashes"]
  let raw ← string params "graph"
  let graphPin ← pin params "graphSha256"
  unless Hash.sha256HexBA raw.toUTF8 == graphPin do throw "wrong graph pin"
  let graph ← parse raw
  exact graph ["schema", "subject", "nodes", "observations", "crossings"]
  let some (.num 1) := graph.get? "schema" | throw "unsupported graph schema"
  let some (.arr _) := graph.get? "crossings" | throw "invalid exclusions"
  let some subject := graph.get? "subject" | throw "missing subject"
  let names := ["commit", "policy", "revision", "root", "rootContent", "snapshot", "toolContent", "tree"]
  unless (← fields subject).map Prod.fst == names && subject.render.toList.all (fun c => c.toNat < 127) do
    throw "unsupported subject encoding"
  let generation := Hash.sha256HexBA subject.render.toUTF8
  let policy ← pin params "policySha256"
  let base ← pin params "baseSnapshot"
  let commit ← string params "commit"
  let some (.num 2) := subject.get? "revision" | throw "expected ingest revision"
  unless rev.id == 2 && rev.parents == [1] && rev.snapId.hex == base && base == (← pin subject "snapshot") &&
      policy == (← pin subject "policy") && sha commit 40 && commit == (← string subject "commit") do
    throw "wrong policy, commit or base snapshot"
  let root ← string subject "root"
  let snap := rev.snapshot
  let some obj := snap.get? root | throw "missing ingest root"
  let some r := RootRec.ofObject obj | throw "invalid ingest root"
  let some (.census c) := snap.get? r.census | throw "missing census"
  let some tool := snap.get? r.tool | throw "missing ingest tool"
  let toolHash := (r.tool.drop "ingest.tool:".length).toString
  unless r.path.isEmpty && r.toValue == obj && cid obj == (← pin subject "rootContent") &&
      r.tree == (← string subject "tree") && sha r.tree 40 && r.repo == c.repo && c.tree == r.tree &&
      r.census == censusIdOf c && root == rootId r.repo r.tree toolHash &&
      snap.get? (headId r.repo "") == some (headValue root) && sha toolHash &&
      r.tool == toolId toolHash && tool == toolValue toolHash Lean.versionString &&
      cid tool == (← pin subject "toolContent") do throw "different ingest root, tool or census"
  let nodes ← nodesOf rev c graph
  let rootNode := "generation:" ++ root
  unless (← bound nodes rootNode).content == generation &&
      (← bound nodes ("tool:" ++ r.tool)).content == cid tool do throw "unbound generation"
  let images ← imageRows nodes rootNode r rev params graph
  return (key graphPin, .value ⟨.adt genTy [], .con genTy 0 [strD graphPin, strD policy, strD base,
    strD commit, strD root, strD (cid obj), strD generation, images]⟩)

def maxConsumerSources := 256
def maxConsumerSourceBytes := 1048576

/-- A batch names every requested Git path explicitly. Reject the whole
request on any miss, and preserve the order of names and occurrences. -/
private def queryTargets (p : J) (reverse : Bool) : Except String (Bool × List String) := do
  let batch := reverse && (p.get? "sources").isSome
  let target := if batch then "sources" else if reverse then "source" else "image"
  exact p ["graphSha256", "policySha256", "baseSnapshot", "snapshot", "generationContent", target]
  if !batch then return (false, [← string p target])
  let some (.arr items) := p.get? "sources" | throw "expected source paths"
  if items.isEmpty || items.length > maxConsumerSources then throw "invalid source count"
  let mut seen : Std.HashSet String := {}
  let mut names := #[]
  let mut bytes := 0
  for item in items do
    let .str name := item | throw "expected source path"
    bytes := bytes + name.utf8ByteSize
    if bytes > maxConsumerSourceBytes then throw "source paths too large"
    if name.isEmpty || seen.contains name then throw "empty or repeated source path"
    seen := seen.insert name
    names := names.push name
  return (true, names.toList)

/-- Both directions use the very same typed path rows. A missing path is a
refusal, never evidence of absence or of a catalog-only role. -/
def query {m : Type → Type} [Monad m] (get : ObjId → m (Option SemObject))
    (p : J) (reverse : Bool) : ExceptT String m J := do
  let (batch, names) ← queryTargets p reverse
  let graph ← pin p "graphSha256"
  let snapshot ← pin p "snapshot"
  let content ← pin p "generationContent"
  let some obj ← get (key graph) | throw "missing ownership generation"
  unless cid obj == content do throw "wrong generation content"
  for (id, ty) in types ++ [SourceSeq.object] do
    unless (← get id) == some ty do throw "wrong ownership schema"
  let .value ⟨.adt ty [], .con t 0 [.lit (.str g), .lit (.str policy), .lit (.str base),
      .lit (.str commit), .lit (.str root), .lit (.str rootCid), .lit (.str generation), images]⟩ := obj
    | throw "invalid ownership record"
  unless ty == genTy && t == genTy && graph == g && policy == (← pin p "policySha256") &&
      base == (← pin p "baseSnapshot") && sha generation && sha commit 40 do throw "foreign generation"
  let some rootObj ← get root | throw "missing source root"
  let some r := RootRec.ofObject rootObj | throw "invalid source root"
  unless cid rootObj == rootCid && r.toValue == rootObj &&
      (← get (headId r.repo "")) == some (headValue root) do throw "stale source root"
  let some rows := SourceSeq.unpack images | throw "invalid image sequence"
  let mut out : Std.HashMap String (List J) := {}
  for name in names do out := out.insert name []
  for row in rows do
    let .con it 0 [.lit (.str origin), .lit (.str image), .lit (.str imageCid), paths] := row
      | throw "invalid image"
    unless it == imageTy && sha origin && sha imageCid do throw "invalid image binding"
    let some inputs := SourceSeq.unpack paths | throw "invalid input sequence"
    if inputs.isEmpty then throw "empty image"
    for input in inputs do
      let .con pt tag [.lit (.int pi), .lit (.str provider), .lit (.str pc), .lit (.int via),
        .lit (.str unit), .lit (.str uc), .lit (.int i), .lit (.str path), .lit (.str sid), .lit (.str sc)] := input
        | throw "invalid input path"
      let some rel := kinds[tag]? | throw "unsupported input relation"
      unless pt == pathTy && pi > 0 && i > 0 && sha pc && sha uc && sha sc &&
          (via > 0 || (via == -1 && provider == unit && pc == uc)) do throw "invalid path binding"
      let name := if reverse then path else image
      let some found := out[name]? | continue
      let some (.source s) ← get sid | throw "missing source endpoint"
      unless ["100644", "100755"].contains s.mode && s.path == path && s.repo == r.repo &&
          sourceId s.repo s.mode s.gitBlob path == sid &&
          cid (.source s) == sc do throw "stale source endpoint"
      let answer := J.obj [("origin", .str origin), ("image", .str image), ("imageSha256", .str imageCid),
        ("provider", .str provider), ("providerSha256", .str pc), ("unit", .str unit), ("unitSha256", .str uc),
        ("ordinals", .arr ([.num 0, .num pi] ++ (if via < 0 then [] else [.num via]) ++ [.num i])),
        ("relation", .str rel), ("path", .str path), ("source", .str sid), ("sourceContent", .str sc),
        ("mode", .str s.mode), ("gitBlob", .str s.gitBlob), ("sha256", .str s.sha256)]
      out := out.insert name (answer :: found)
  let mut results := #[]
  for name in names do
    let paths := out.getD name []
    if paths.isEmpty then throw "no observed selected-provider path"
    let result := J.obj [("generation", .str generation), ("generationContent", .str content), ("snapshot", .str snapshot),
      ("baseSnapshot", .str base), ("root", .str root), ("commit", .str commit), ("graphSha256", .str graph),
      ("policySha256", .str policy), ("scope", .str "observed selected-provider inputs"),
      ("complete", .bool false), ("paths", .arr paths.reverse)]
    if !batch then return result
    results := results.push result
  return .obj [("results", .arr results.toList)]

end Noema.Api.Ownership
