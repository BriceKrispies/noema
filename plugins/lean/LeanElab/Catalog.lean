import LeanElab.Closure
import LeanElab.Finite
import LeanElab.Coverage

/-! Join trusted, checked build records to the files of a specific Git tree.
Every local transitive import is a traced input. The build index is installed
beside the exporter, never discovered in the repository being ingested. -/
namespace LeanElab.Catalog
open Noema Noema.Layer1 NoemaShell Noema.Ingest
open Noema.Json (J)

structure Entry where
  name : String
  path : String
  digest : String
  dependencies : List String
  extras : DataVal
  payload : ByteArray

structure Index where
  config : String
  entries : Std.HashMap String Entry := {}
  paths : Std.HashMap String String := {}

private def decode (pin : String) (data : ByteArray) : Except String Index := do
  let some (.con "Catalog" 0 [.lit (.str version),.lit (.str config),rows]) := Fast.decodeDataBA data
    | throw "invalid build index"
  unless version == pin do throw "wrong compiler version in build index"
  let some rows := SourceSeq.unpack rows | throw "invalid build table"
  let mut idx : Index := {config}
  for row in rows do
    let .con "Entry" 0 [.lit (.str name),.lit (.str path),.lit (.str digest),deps,extras,.lit (.bytes payload)] := row
      | throw "invalid module record"
    let some imports := SourceSeq.unpack deps | throw "invalid project imports"
    let dependencies ← imports.mapM fun dep => do
      let .lit (.str s) := dep | throw "invalid project dependency"
      unless idx.entries.contains s do throw s!"unresolved project dependency {s}"
      return s
    if idx.paths.contains path || idx.entries.contains name then throw s!"ambiguous compiler input {path}"
    idx := ⟨config,idx.entries.insert name ⟨name,path,digest,dependencies,extras,payload⟩,idx.paths.insert path name⟩
  return idx

private def checkExtras (inputs : SourceInputs) (e : Entry) : IO (Except String Unit) := do
  let some rows := SourceSeq.unpack e.extras | return .error "invalid extra inputs"
  for row in rows do
    match row with
    | .con "Input" 0 [.lit (.str path),.lit (.str digest)] =>
      let .ok bytes ← inputs.bytes path | return .error s!"missing compiler input: {path}"
      unless Hash.sha256HexBA bytes == digest do
        return .error s!"compiler input differs from Git: {path}"
    | .con "Walk" 0 [.lit (.str pre),names] =>
      let paths := (← inputs.list pre).qsort (· < ·)
      unless SourceSeq.pack (paths.map strD) == names do
        return .error s!"compiler directory differs from Git: {pre}"
    | _ => return .error s!"unverified Lake inputs for {e.name}"
  return .ok ()

abbrev Loader := SourceInputs → IO (Except String Index)

def loader (pin : String) (file : System.FilePath) : IO Loader := do
  let cache ← IO.mkRef none
  return fun inputs => do
    let some digest := inputs.toolDigest file | return .error "unregistered compiler index"
    if digest == "absent" then return .error "no installed build index"
    if let some (old,result) ← cache.get then
      if old == digest then return result
    let data ← IO.FS.readBinFile file
    unless Hash.sha256HexBA data == digest do throw (IO.userError "compiler index changed during ingest")
    let result := decode pin data
    cache.set (some (digest,result))
    return result

def checkInputs (inputs : SourceInputs) (idx : Index) (path : String) : IO (Except String Entry) := do
  let some name := idx.paths[path]? | return .error "outside indexed build"
  let some root := idx.entries[name]? | return .error "missing compiler input"
  unless (← inputs.textDigest "lakefile.lean") == some idx.config do
    return .error "compiler input differs from Git: lakefile.lean"
  let mut queue := #[root]
  let mut visited : Std.HashSet String := {name}
  for i in [:idx.entries.size] do
    let some e := queue[i]? | break
    unless (← inputs.textDigest e.path) == some e.digest do
      return .error s!"compiler input differs from Git: {e.path}"
    if let .error why ← checkExtras inputs e then return .error why
    for s in e.dependencies do
      unless visited.contains s do
        let some dep := idx.entries[s]? | return .error s!"missing import {s}"
        visited := visited.insert s
        queue := queue.push dep
  return .ok root

private def key (v : DataVal) := "lean.resolved:" ++ Hash.sha256HexBA (Fast.encodeDataBA v)
private def linkedTy := "lean.graph.SourceModule"
private def roleKey (bs : ByteArray) := "lean.roles:" ++ Hash.sha256HexBA bs

private def roleObject (link : String) (rows : DataVal) : ObjId × SemObject :=
  let bs := Fast.encodeDataBA (.con "DependencyRoles" 0 [strD link,rows])
  (roleKey bs,.value ⟨.bytes,.lit (.bytes bs)⟩)

def enrich (inputs : SourceInputs) (load : Loader) (path sha : String)
    (syntaxResult : SourceElaboration) : IO SourceElaboration := do
  let fallback := fun (msg : String) => {syntaxResult with reason := syntaxResult.reason ++ ". " ++ msg}
  let .ok idx ← load inputs | return fallback "No compatible compiler index"
  let result ← checkInputs inputs idx path
  let .ok e := result | return fallback (match result with | .error msg => msg | _ => "missing module")
  let (m,proofs,scalars,diagnostics) ← match Fast.decodeDataBA e.payload with
    | some (.con "Module" 0 [m,proofs,scalars]) => pure (m,proofs,scalars,none)
    | some (.con "Module" 1 [m,proofs,scalars,rows]) => pure (m,proofs,scalars,some rows)
    | _ => return fallback "invalid compiled declarations"
  let .con ty 0 [.lit (.str mn),_,_] := m | return fallback "invalid module"
  unless ty == Closure.modTy && mn == e.name do return fallback "wrong compiled module"
  let .ok checked := Finite.unpack scalars | return fallback "failed executable readback"
  let calls := checked.filterMap fun (k,_) => if k.startsWith "lean.calls:" then some k else none
  let count := calls.length
  let val := DataVal.con linkedTy 0 [strD path,strD sha,strD Lean.versionString,m]
  let schema := SemObject.type ⟨0,[⟨"SourceModule",[.str,.str,.str,.adt Closure.modTy []]⟩]⟩
  let mut notes := []
  if let some data := diagnostics then
    let some rows := SourceSeq.unpack data | return fallback "invalid compiler diagnostics"
    let mut reasons := #[]
    for row in rows do
      if let .con "DependencyRoles" 0 [roles] := row then
        unless notes.isEmpty do return fallback "duplicate dependency role table"
        notes := [roleObject (key val) roles]
      else reasons := reasons.push row
    notes := Coverage.pack (key val) (SourceSeq.pack reasons) :: notes
  let objects := syntaxResult.objects ++ Closure.types ++
    [(linkedTy,schema),(key val,.value ⟨.adt linkedTy [],val⟩)] ++ checked ++ notes
  let result : SourceElaboration := {
    objects, level := .semantics,
    reason := s!"{mn}: resolved imports, bindings and references matched to Git. {count} executable definitions verified. No whole-module behavioral agreement"}
  match SourceSeq.unpack proofs with
  | some [] => return if calls.isEmpty then result else fallback "missing kernel evidence"
  | some [v] =>
    if let .error msg := Proof.checkPrograms (some v) calls then return fallback msg
    match Proof.enrich path sha e.digest m v result with
    | .ok r => return r
    | .error msg => return fallback msg
  | _ => return fallback "invalid proof table"

/-- A compiler trace records the Git name, not the stored input bytes.
Verify both names of the bytes before using a positive read as evidence. -/
private def checkInputBytes (file : String) (src : SourceDecl) : Except String Unit := do
  let bytes := src.bytes.toByteArray
  unless blobIdOf bytes == src.gitBlob && Hash.sha256HexBA bytes == src.sha256 do
    throw s!"stale compiler input bytes {file}"

private inductive Inspection where
  | declarations | coverage | dependencies

private def inspect (snap : Snapshot) (p : J) (mode : Inspection) :
    Except String (J × Array Coverage.File × Array (String × String)) := do
  let collect := mode matches .coverage
  let diagnostic := mode matches .dependencies
  let some id := Repo.param? p "root" | throw "ingest root id is required"
  let some r := (snap.get? id).bind RootRec.ofObject | throw "unknown ingest root"
  unless r.tool.startsWith "ingest.tool:" &&
      id == rootId r.repo r.tree (r.tool.drop "ingest.tool:".length).toString do throw "invalid ingest root"
  let path := Repo.param? p "path"
  -- A path pins the target. It must never remove a caller from impact.
  let rootImpact := (Repo.param? p "impact").isSome
  if (p.get? "impact").isSome && !rootImpact then throw "impact must be a declaration name"
  if (p.get? "expectedImpactSha256").isSome && !rootImpact then throw "expectedImpactSha256 requires impact"
  let mut inputs : Std.HashMap String (String × String) := {}
  -- An input can occur in many transitive import traces. Hash it once,
  -- even when it has no declaration graph of its own.
  let mut unchecked : Std.HashMap String SourceDecl := {}
  let mut missing : Std.HashMap String SourceDecl := {}
  if rootImpact then
    -- The path controls which reads the census can check. Bind it to the
    -- Git tree key before trusting the prefix or claiming whole-tree scope.
    unless Git.isId (r.tree.take 40).toString &&
        (r.tree.drop 40).toString == (if r.path.isEmpty then "" else ":" ++ r.path) do
      throw "wrong ingest subtree"
    let tool := (r.tool.drop "ingest.tool:".length).toString
    unless snap.get? r.tool == some (toolValue tool Lean.versionString) do throw "stale ingest toolchain"
    discard <| r.stepIndex
    for field in ["path","module","impact"] do
      if let some v := p.get? field then
        unless v.getStr?.any (!·.isEmpty) do throw s!"expected a nonempty {field}"
    let some (.census c) := snap.get? r.census | throw "missing ingest census"
    unless c.repo == r.repo && c.tree == r.tree && censusIdOf c == r.census do
      throw "stale ingest census"
    for e in c.entries do
      let file := if r.path.isEmpty then e.path else r.path ++ "/" ++ e.path
      -- a submodule (WG-7309) is not a Lean input of this tree: its own root holds its files
      if ((snap.get? e.source).bind GitlinkRec.ofObject).isSome then continue
      let some (.source src) := snap.get? e.source | throw s!"missing census input {file}"
      unless src.repo == r.repo && src.path == e.path && e.source == sourceId r.repo src.mode src.gitBlob e.path do
        throw s!"stale census input {file}"
      if unchecked.contains file then throw s!"duplicate census input {file}"
      unchecked := unchecked.insert file src
      if src.mode == "100644" || src.mode == "100755" then inputs := inputs.insert file (src.mode,src.gitBlob)
      if e.path.endsWith ".lean" then missing := missing.insert file src
  let observe ← match p.get? "observation" with
    | none => pure none
    | some (.str op) => do
      unless op == "BEq.beq" || op == Decision.operation do throw "unsupported observation"
      let some n := Repo.param? p "name" | throw "an observation requires a dictionary name"
      unless path.isSome && (p.get? "typeArguments").isNone do
        throw "an observation requires a path and no type arguments"
      pure (some (n,op))
    | _ => throw "unsupported observation"
  let invocation ← match p.get? "arguments" with
    | none => pure none
    | some (.arr values) =>
      unless path.isSome && (Repo.param? p "name").isSome do throw "a checked call requires path and name"
      pure (some values)
    | _ => throw "arguments must be a JSON array"
  let typeArgs ← match p.get? "typeArguments" with
    | none => pure none
    | some (.arr ts) =>
      unless invocation.isSome do throw "typeArguments requires arguments"
      pure (some ts)
    | _ => throw "typeArguments must be an array"
  let bindCall ← match p.get? "applicationBinding" with
    | none | some (.bool false) => pure false
    | some (.bool true) => do
      unless invocation.isSome && typeArgs.isNone && observe.isNone do
        throw "application binding requires a monomorphic definition call"
      pure true
    | _ => throw "applicationBinding must be a boolean"
  let mut files := #[]
  let mut unindexed := #[]
  let mut literals := #[]
  let mut modules := #[]
  let mut sources := #[]
  let mut proofs := #[]
  let mut bodies := #[]
  let mut definitions := #[]
  let mut observations := #[]
  let mut evidence : Std.HashMap String Closure.SourceInfo := {}
  let mut walks : Std.HashMap (String × String) String := {}
  let mut pins := #[]
  let mut targetModule := none
  for sid in r.steps do
    let some s := (snap.get? sid).bind StepRec.ofObject | throw "missing ingest step"
    let selectedPath := path.all (· == s.path)
    let compiler := s.name == "elaborator:lean-compiler-syntax"
    unless rootImpact || (selectedPath && compiler) do continue
    -- An impact query has to authenticate the writer before filtering by
    -- name. Relabelling a step must not hide an imported caller.
    unless s.id == sid && toolId s.tool == r.tool do throw s!"invalid ingest step identity {sid}"
    unless compiler do continue
    if rootImpact then
      -- The subject is part of the step identity, separate from its reads.
      -- Bind it even when parsing failed or the file has no compiled graph.
      let some subject := missing[s.path]? | throw s!"duplicate or stale compiler source {s.path}"
      unless subject.mode == s.mode && subject.gitBlob == s.blob do
        throw s!"stale compiler subject {s.path}"
      if unchecked.contains s.path then
        checkInputBytes s.path subject
        unchecked := unchecked.erase s.path
      unless diagnostic do pins := pins.push (strD (Repo.contentHex s.toValue))
      for read in s.reads do
        match read with
        | .blob file mode blob =>
          if r.path.isEmpty || file.startsWith (r.path ++ "/") then
            unless inputs.getD file ("","") == (mode,blob) do throw s!"stale compiler input {file} in {s.path}"
            if !blob.isEmpty then
              if let some src := unchecked[file]? then
                checkInputBytes file src
                unchecked := unchecked.erase file
        | .walk pre filter digest =>
          if r.path.isEmpty || pre.startsWith (r.path ++ "/") then
            unless filter == "**" do throw s!"unknown compiler walk filter {filter}"
            unless walks.contains (pre,filter) do
              walks := walks.insert (pre,filter) (walkDigest inputs.toList pre filter)
            unless walks[(pre,filter)]? == some digest do throw s!"stale compiler walk {pre} in {s.path}"
    let mut notes := none
    let mut roles := none
    let mut checks := #[]
    let mut owner := none
    let mut proof := none
    let mut receipt := none
    for (k,h) in s.outputs do
      let some obj := snap.get? k | throw s!"missing compiler output {k}"
      unless Repo.contentHex obj == h do throw s!"stale compiler output {k}"
      if k.startsWith "lean.roles:" then
        let .value ⟨.bytes,.lit (.bytes bs)⟩ := obj | throw "invalid compiler roles"
        unless roles.isNone && k == roleKey bs do throw "wrong or duplicate dependency role key"
        roles := some bs
      if k.startsWith "lean.diagnostics:" then
        let .value ⟨.bytes,.lit (.bytes bs)⟩ := obj | throw "invalid compiler diagnostics"
        unless notes.isNone && k == Coverage.key bs do throw "wrong or duplicate diagnostic key"
        notes := some bs
      if k.startsWith "lean.calls:" then
        let .value ⟨_,v⟩ := obj | throw "invalid scalar check"
        unless k == Finite.tableKey v && obj == Finite.tableObject v do throw "invalid scalar key or type"
        checks := checks.push v
      if k.startsWith "lean.proof.source:" then
        if receipt.isSome then throw "duplicate proof receipt"
        receipt := some k
      if k.startsWith "lean.proof.checked:" then
        let .value ⟨_,v⟩ := obj | throw "invalid proof check"
        if proof.isSome then throw "duplicate proof check"
        proof := some (k,v)
      unless k.startsWith "lean.resolved:" do continue
      let .value ⟨_,v⟩ := obj | throw "invalid compiler output"
      let .con _ 0 [.lit (.str file),.lit (.str sha),.lit (.str version),m] := v
        | throw "invalid compiler link"
      let .con _ 0 [.lit (.str mn),_,_] := m | throw "missing module name"
      unless file == s.path && version == Lean.versionString && key v == k do throw "compiler link mismatch"
      if owner.isSome then throw "duplicate compiler link"
      let rel := if r.path.isEmpty then file else (file.drop (r.path.length + 1)).toString
      let srcId := sourceId r.repo s.mode s.blob rel
      let some (.source src) := snap.get? srcId | throw "missing compiler source"
      unless src.sha256 == sha do throw "compiler source digest mismatch"
      if rootImpact then missing := missing.erase file
      owner := some (mn,k,sha,src,m)
      if selectedPath then
        targetModule := some mn
        unless diagnostic do
          sources := sources.push (J.obj [("path",.str file),("sha256",.str sha),("module",.str mn)])
      modules := modules.push m
    let some (mn,link,sha,src,m) := owner | do
      unless checks.isEmpty && proof.isNone && receipt.isNone && notes.isNone && roles.isNone do
        throw "missing compiler link for checked outputs"
      unindexed := unindexed.push (s.path,s.reason)
      continue
    let mut source : Closure.SourceInfo := {path := s.path,link}
    if rootImpact then
      if let some bs := roles then
        let some (.con "DependencyRoles" 0 [.lit (.str k),rows]) := Fast.decodeDataBA bs
          | throw "invalid compiler dependency roles"
        unless k == link do throw "dependency roles belong to another compiler graph"
        source := {source with roles := some rows}
      evidence := evidence.insert mn source
    -- The diagnostic authenticates the graph, roles, trace and output hashes.
    -- It neither replays programs nor returns any proof or executable claims.
    if diagnostic then continue
    let stepSnap := Snapshot.ofList (s.outputs.filterMap fun (id,_) => (snap.get? id).map (id,·))
    let info ← notes.mapM (Coverage.decode link)
    let selectedModule := selectedPath && (Repo.param? p "module").all (· == mn)
    let mut selected : Option Proof.Observation := none
    if selectedModule then
      for (n,l) in (info.getD {}).literals do
        if (Repo.param? p "name").all (· == n) then
          literals := literals.push (J.obj [("module",.str mn),("name",.str n),("result",Api.encLit l)])
    unless proof.isSome == receipt.isSome do throw "incomplete proof receipt"
    Proof.checkPrograms (proof.map Prod.snd) (checks.toList.map Finite.tableKey)
    if let some (k,v) := proof then
      unless receipt == some (Proof.receiptKey s.path sha) do throw "wrong proof source"
      Proof.verifyStep stepSnap s.path sha link k src.bytes.toByteArray
      let (base,obs) ← Proof.unpackObservations v
      if rootImpact then
        let .con _ 0 [_,_,_,_,_,ps,_,_,_] := base | throw "invalid checked module"
        let some rows := SourceSeq.unpack ps | throw "invalid checked member list"
        let mut members := {}
        for row in rows do
          let .con _ _ [.lit (.str n),_,_,_] := row | throw "invalid checked member"
          members := Std.HashSet.insert members n
        source := {source with proof := some k,members}
        evidence := evidence.insert mn source
      if selectedModule then
        if let some (n,op) := observe then selected := obs.find? (fun o => o.dictionary == n && o.operation == op)
      if !collect && selectedModule then
        let details ← Proof.describe v p
        let some (.num bodyCount) := details.get? "checkedBodies" | throw "missing checked body count"
        let some (.num proofCount) := details.get? "checked" | throw "missing checked theorem count"
        if bodyCount > 0 then bodies := bodies.push details
        if proofCount > 0 || bodyCount == 0 then
          proofs := proofs.push details
    if collect then
      let base ← proof.mapM fun (_,v) => return (← Proof.unpackObservations v).1
      files := files.push ⟨s.path,sha,m,base,info⟩
    unless rootImpact || selectedModule do continue
    if checks.isEmpty && selected.isNone then continue
    let some text := String.fromUTF8? src.bytes.toByteArray | throw "invalid scalar source encoding"
    let pre := "lean.eval." ++ Hash.sha256HexBA text.crlfToLf.toUTF8 ++ "."
    let localSnap := Finite.programOfStep stepSnap
    if let .error _ := Check.checkSnapshot localSnap then throw "invalid reconstructed scalar program"
    if let some o := selected then
      if let some s := o.decision then
        let tid := pre ++ o.carrier
        let dom := Api.encTy (.adt tid [])
        let call ← invocation.mapM fun args => Finite.invokeMono localSnap o.key args [] (some (s.layout tid))
        let binding := [("module",J.str mn),("name",.str o.dictionary),("observation",.str o.operation),
          ("carrier",.str o.carrier),("method",.str o.method),("id",.str o.key),
          ("domains",.arr [dom,dom]),("returns",.str "bool"),("calls",.arr []),
          ("agreement",.str "derivedDecision")]
        observations := observations.push (.obj (binding ++ call.toList.map fun x => ("invocation",x)))
    for v in checks do
      let .obj fields ← Finite.replay localSnap v | throw "invalid scalar replay"
      let row := J.obj (("module",.str mn) :: fields)
      unless (Repo.param? row "id").any (·.startsWith pre) do throw "scalar program belongs to another source"
      if rootImpact then
        let some id := Repo.param? row "id" | throw "missing stored program id"
        let some n := Repo.param? row "name" | throw "missing stored program name"
        let some (.defn d) := localSnap.get? id | throw "missing stored program"
        if source.programs.contains n then throw s!"ambiguous program for {mn}: {n}"
        let program := J.obj [("id",.str id),("content",.str (Repo.contentHex (.defn d))),
          ("type",Api.encTy d.ty),("entryEffects",.arr ((Authority.latentEffects d.ty).map J.str))]
        source := {source with programs := source.programs.insert n program}
      unless selectedModule do continue
      if observe.isSome then
        let some o := selected | continue
        unless o.decision.isNone && Finite.tableKey v == o.key do continue
        let call ← invocation.mapM fun args => Finite.invoke localSnap v args
        let binding := [("module",J.str mn),("name",.str o.dictionary),("observation",.str "BEq.beq"),
          ("carrier",.str o.carrier),("method",.str o.method)]
        observations := observations.push (J.obj (binding ++ (fields.filter (·.1 != "name")) ++
          (call.toList.map fun x => ("invocation",x))))
      else if !collect && (Repo.param? p "name").all (fun n => Repo.param? row "name" == some n) then
        if let some args := invocation then
          let binding ← if bindCall then do
            let some (k,_) := proof | throw "missing application receipt"
            let some prepared ← Finite.prepare localSnap v args | throw "expected a monomorphic call"
            let encoded := J.arr (prepared.inputs.map Api.encValue)
            unless (Repo.param? row "id") == some prepared.key && encoded.render == (J.arr args).render do
              throw "different prepared entry or arguments"
            pure [("applicationBinding", J.obj [("step", .str sid), ("proof", .str k),
              ("table", .str (Finite.tableKey v)), ("entry", .str prepared.key), ("inputs", encoded)])]
          else pure []
          let call ← Finite.invoke localSnap v args typeArgs
          definitions := definitions.push (J.obj (("invocation",call) :: ("module",.str mn) :: binding ++ fields))
        else definitions := definitions.push row
    if rootImpact then evidence := evidence.insert mn source
  if observe.isSome then
    unless observations.size == 1 do throw "expected one source-bound observation"
  else if invocation.isSome && definitions.size != 1 then throw "expected one source-bound executable agreement"
  if collect then return (.null,files,unindexed)
  if modules.isEmpty then throw "no verified compiler records for this selection"
  let graph := DataVal.con Closure.graphTy 0 [strD Lean.versionString,SourceSeq.pack #[],SourceSeq.pack modules]
  let mut params := p
  if rootImpact && path.isSome then
    let some mn := targetModule | throw "impact target path is not indexed"
    unless (Repo.param? p "module").all (· == mn) do throw "impact target path and module disagree"
    let .obj ps := p | throw "invalid impact parameters"
    if (Repo.param? p "module").isNone then params := .obj (("module",.str mn) :: ps)
  if diagnostic then
    let .obj fields ← Closure.inspectDependencies graph params evidence | throw "invalid dependency inspection"
    return (.obj ([("root",.str id),("subtree",.str r.path),
      ("unindexedLean",.arr ((missing.keys.mergeSort (· ≤ ·)).map J.str))] ++ fields),files,unindexed)
  let .obj fields ← Closure.describe graph params evidence | throw "invalid compiler graph"
  let extra := if observe.isSome then [("checkedObservations",J.arr observations.toList)] else []
  let mut extra := extra
  if rootImpact then
    let pin := Hash.sha256HexBA (Fast.encodeDataBA (.con "Impact" 0 [strD id,strD r.census,
      strD ((Repo.param? params "module").getD ""),strD ((Repo.param? params "impact").getD ""),SourceSeq.pack pins]))
    if let some expected := p.get? "expectedImpactSha256" then
      unless (expected.getStr? == some pin) do throw "stale impact identity"
    extra := [("impactSha256",J.str pin),("unindexedLean",J.arr ((missing.keys.mergeSort (· ≤ ·)).map J.str)),
      ("wholeTreeTraceChecked",J.bool r.path.isEmpty)] ++ extra
  return (.obj (extra ++ [("kernelLiterals",.arr literals.toList),("sources",.arr sources.toList),("proofs",.arr proofs.toList),
    ("kernelBodies",.arr bodies.toList), ("checkedDefinitions",.arr definitions.toList)] ++ fields),files,unindexed)

def query (snap : Snapshot) (p : J) : Except String J := do
  return (← inspect snap p .declarations).1

private def dependencies (snap : Snapshot) (p : J) : Except String J := do
  let .obj fields := p | throw "expected dependency inspection parameters"
  let keys := fields.map Prod.fst
  unless keys.eraseDups.length == keys.length && keys.all (["root","path","module","name"].contains ·) do
    throw "duplicate or unknown dependency inspection field"
  let some n := Repo.param? p "name" | throw "name is required"
  return (← inspect snap (.obj (("impact",.str n) :: fields)) .dependencies).1

private def readIndex (snap : Snapshot) (root : String) (edges : Bool) :
    Except String (Coverage.Index × Array (String × String)) := do
  let (_,files,missing) ← inspect snap (.obj [("root",.str root)]) .coverage
  if files.isEmpty && missing.isEmpty then throw "no Lean sources on this ingest root"
  return (← Coverage.index files edges,missing)

def blockers (snap : Snapshot) (p : J) : Except String J := do
  let some root := Repo.param? p "root" | throw "expected root"
  let (idx,missing) ← readIndex snap root true
  Coverage.blockers root idx missing p

/-- An unchanged importing file may hold a new copy of a helper under
the old local key. Read each step against its own immutable revision. -/
def compareSnapshots (parent candidate : Snapshot) (before after : String) : Except String J := do
  let some a := (parent.get? before).bind RootRec.ofObject | throw "unknown baseline"
  let some b := (candidate.get? after).bind RootRec.ofObject | throw "unknown candidate"
  unless a.repo == b.repo && a.path == b.path do throw "different repository or subtree"
  let (old,_) ← readIndex parent before false
  let (next,_) ← readIndex candidate after false
  return Coverage.compare before after old next

def compareCoverage (snap : Snapshot) (p : J) : Except String J := do
  let some before := Repo.param? p "before" | throw "expected before"
  let some after := Repo.param? p "after" | throw "expected after"
  compareSnapshots snap snap before after

private def method (name doc : String) (f : Snapshot → J → Except String J) : ShellMethod :=
  (name,doc,fun sv p => pure do
    let some snap := Repo.headSnapshot sv | Repo.errOf Api.eNotFound "no snapshot"
    (f snap p).mapError (fun msg => (Api.eRejected,msg,.null)))

def methods : List ShellMethod := [method "lean.sourceDeclarations"
  "Query compiler evidence by ingest root id. Optional path, module, name, uses, typeUses, impact, inventory. Impact resolves the target by path and module, then follows all indexed callers. Check unindexedLean, null dependencies and unknown executable effects. Optional expectedImpactSha256 pins the source and compiler steps. Supply path, name and arguments to run one verified definition on first-order data. Set applicationBinding to true for the source step, proof, table and ordered canonical inputs of a monomorphic call. Generic projections also require typeArguments in declaration order (Nat, Int, String, Bool or UInt8). Supply path, dictionary name and observation BEq.beq or Decidable.decide, with optional arguments, to inspect or run the linked Boolean observation in checkedObservations." query,
  method "lean.inspectDependencies"
    "Read possible callers by root and name, optionally selecting a path or module. Includes the target and all indexed consumers across ambiguous imports. Check ownerCandidates, ambiguousOwners, unknown and unindexed paths and imports. No proof, program or edit evidence." dependencies,
  method "lean.blockers"
    "Rank recorded refusals by direct count with transitive caller and proof impact. Params root, optional path, module, name, dependency, code, proposalsOnly, includeGenerated, offset and limit (up to 500)." blockers,
  method "lean.compareCoverage"
    "Compare replayed declaration, proof and executable evidence between before and after ingest roots. The result does not establish behavior equivalence." compareCoverage]

end LeanElab.Catalog
