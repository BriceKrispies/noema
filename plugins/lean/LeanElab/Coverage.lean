import LeanElab.Proof

/-! Queryable negative evidence. Only replayed proof members can establish
agreement. Diagnostic rows, syntax-only sources and suggested constants
never contribute positive evidence. -/
namespace LeanElab.Coverage
open Noema NoemaShell Noema.Layer1
open Noema.Json (J)

abbrev Key := String × String
abbrev Keys := Std.HashSet Key

structure Reason where
  name : String
  stage : String
  code : String
  detail : String
  dependency : String
  deriving Inhabited

structure Notes where
  issues : Array Reason := #[]
  literals : Array (String × Lit) := #[]
  deriving Inhabited

def key (bs : ByteArray) := "lean.diagnostics:" ++ Hash.sha256HexBA bs

def pack (link : String) (data : DataVal) : ObjId × SemObject :=
  let bs := Fast.encodeDataBA (.con "Diagnostics" 0 [strD link,data])
  (key bs, .value ⟨.bytes,.lit (.bytes bs)⟩)

def decode (link : String) (bs : ByteArray) : Except String Notes := do
  let some (.con "Diagnostics" 0 [.lit (.str owner),data]) := Fast.decodeDataBA bs
    | throw "invalid diagnostics"
  unless owner == link do throw "diagnostics belong to another compiler graph"
  let some rows := SourceSeq.unpack data | throw "invalid diagnostic table"
  let mut out : Notes := {}
  for row in rows do
    match row with
    | .con "Blocker" 0 [.lit (.str name),.lit (.str stage),.lit (.str code),.lit (.str detail),.lit (.str dep)] =>
      unless !code.isEmpty && !stage.isEmpty do throw "missing refusal classification"
      out := {out with issues := out.issues.push ⟨name,stage,code,detail,dep⟩}
    | .con "Literal" 0 [.lit (.str n),.lit l] =>
      unless l matches .int _ | .bool _ do throw "invalid kernel literal"
      out := {out with literals := out.literals.push (n,l)}
    | _ => throw "unknown diagnostic record"
  return out

structure File where
  path : String
  sha : String
  graph : DataVal
  receipt : Option DataVal
  notes : Option Notes

structure Index where
  paths : Std.HashMap String String := {}
  sources : Std.HashMap String String := {}
  imports : Std.HashMap String (List String) := {}
  declarations : Keys := {}
  users : Std.HashMap String (Array Key) := {}
  owners : Std.HashMap String (List String) := {}
  checked : Keys := {}
  proofs : Keys := {}
  bodies : Keys := {}
  logicalRoles : Std.HashMap Key String := {}
  commands : Std.HashSet String := {}
  issues : Array (Key × Reason) := #[]
  proposals : Keys := {}
  legacy : Array String := #[]

private def strings (s : DataVal) : Except String (List String) := do
  let some xs := SourceSeq.unpack s | throw "invalid reference sequence"
  xs.mapM fun v => do
    let .lit (.str n) := v | throw "invalid reference"
    return n

/-- Consume only files whose full step, proof links and executable programs
were already checked by the catalog reader. Retain generated declarations
in the graph, but distinguish them from direct source refusals. -/
def index (files : Array File) (edges : Bool) : Except String Index := do
  let mut paths := {}
  let mut sources := {}
  let mut imports := {}
  let mut decls : Keys := {}
  let mut users : Std.HashMap String (Array Key) := {}
  let mut owners : Std.HashMap String (List String) := {}
  let mut checks : Keys := {}
  let mut proofs : Keys := {}
  let mut bodies : Keys := {}
  let mut logicalRoles : Std.HashMap Key String := {}
  let mut commands : Std.HashSet String := {}
  let mut issues := #[]
  let mut proposals : Keys := {}
  let mut legacy := #[]
  for f in files do
    let .con _ 0 [.lit (.str mn),imps,rows] := f.graph | throw "invalid module graph"
    if Std.HashMap.contains paths mn || Std.HashMap.contains sources f.path then throw "duplicate module or path"
    paths := Std.HashMap.insert paths mn f.path
    sources := Std.HashMap.insert sources f.path f.sha
    imports := Std.HashMap.insert imports mn (← strings imps)
    let mut explained : Std.HashSet String := {}
    let mut auxiliary := false
    if let some v := f.receipt then
      let .con schema 0 [_,_,_,_,_,ps,_,_,.lit (.bool covered)] := v | throw "invalid proof"
      if covered then commands := commands.insert f.path
      auxiliary := schema == Proof.proofOnlyTy || schema == Proof.matchedTy || schema == Proof.logicTy
      let some verified := SourceSeq.unpack ps | throw "invalid kernel rows"
      for a in verified do
        let .con _ tag [.lit (.str n),_,_,ms] := a | throw "invalid proof member"
        let some members := SourceSeq.unpack ms | throw "invalid executable members"
        -- A regenerated operation still needs executable evidence. Keep
        -- its diagnostic visible even in a fully reconstructed family.
        let extended := schema == Proof.familyTy || schema == Proof.derivedFamilyTy
        if (schema == Proof.logicTy || extended) && tag != 14 then
          unless (extended && (tag == 10 || tag == 11)) == !members.isEmpty do
            throw "inconsistent executable family evidence"
          let kinds := if extended then Proof.familyKinds else Proof.logicKinds
          let some role := kinds[tag]? | throw "invalid declaration role"
          if tag != 0 && tag != 11 then logicalRoles := logicalRoles.insert (mn,n) role
          -- Predicates and helpers have kernel bodies. Family declarations
          -- are replayed without one. Neither carries executable agreement.
          if tag >= 3 && tag <= 8 then continue
        if tag == 0 then proofs := proofs.insert (mn,n)
        else
          bodies := bodies.insert (mn,n)
          if !members.isEmpty then checks := checks.insert (mn,n)
    if f.notes.isNone then legacy := legacy.push f.path
    if edges then
      for b in (f.notes.getD {}).issues do
        let k := (mn,b.name)
        if !b.name.isEmpty then
          if checks.contains k || proofs.contains k then throw "conflicting refusal and agreement"
          if logicalRoles.contains k || (auxiliary && bodies.contains k) then continue
          explained := explained.insert b.name
        issues := issues.push (k,b)
      for (n,_) in (f.notes.getD {}).literals do
        unless explained.contains n && bodies.contains (mn,n) do throw "unbound literal proposal"
        proposals := proposals.insert (mn,n)
    let some ds := SourceSeq.unpack rows | throw "invalid declarations"
    for d in ds do
      let .con _ kind [.lit (.str n),_,_,_,span,_,refs] := d | throw "invalid declaration"
      let k := (mn,n)
      if decls.contains k then throw "duplicate declaration"
      decls := decls.insert k
      unless edges do continue
      owners := owners.insert n (mn :: owners.getD n [])
      for dep in ← strings refs do
        let old := users.getD dep #[]
        users := users.insert dep (old.push k)
      if explained.contains n || logicalRoles.contains k || proofs.contains k || checks.contains k ||
          (auxiliary && bodies.contains k) then continue
      let generated := SourceSeq.unpack span == some []
      let kindName := (kinds[kind]?).getD "unknown"
      let code := if generated then "generated/" ++ kindName else "uncovered/" ++ kindName
      issues := issues.push (k,⟨n,"declaration",code,"No independent agreement or covered auxiliary", ""⟩)
    for n in explained do
      unless decls.contains (mn,n) do throw "refusal outside compiler graph"
  return ⟨paths,sources,imports,decls,users,owners,checks,proofs,bodies,logicalRoles,commands,issues,proposals,legacy⟩

private def identityRow (idx : Index) (k : Key) (fields : List (String × J) := []) : J :=
  .obj ([("module",.str k.1),("name",.str k.2),("path",.str (idx.paths.getD k.1 ""))] ++ fields)

private def keyLt (a b : Key) : Bool := a.1 < b.1 || (a.1 == b.1 && a.2 < b.2)

private def diff (idx : Index) (a b : Keys) : J :=
  let xs := a.toArray.filter fun k => !b.contains k
  .arr ((xs.qsort keyLt).toList.map fun k => identityRow idx k)

/-- Keeping a declaration or its kernel body does not preserve its logical
role. Report the original role even if the candidate reuses the name. -/
private def lostLogicalRoles (a b : Index) : J :=
  let xs := a.logicalRoles.toArray.filter fun (k,role) => b.logicalRoles[k]? != some role
  .arr ((xs.qsort (fun x y => keyLt x.1 y.1)).toList.map fun (k,role) =>
    identityRow a k [("kind",.str role)])

private def pathsJson (xs : List String) : J := .arr ((xs.mergeSort (· ≤ ·)).map J.str)

def compare (before after : String) (a b : Index) : J :=
  let changed := (a.sources.keys ++ b.sources.keys.filter (!a.sources.contains ·)).filter
    fun p => a.sources[p]? != b.sources[p]?
  .obj [("before",.str before),("after",.str after),
    ("beforeAgreements",.num a.checked.size),("afterAgreements",.num b.checked.size),
    ("gained",diff b b.checked a.checked),("lost",diff a a.checked b.checked),
    ("removedDeclarations",diff a a.declarations b.declarations),
    ("lostProofs",diff a a.proofs b.proofs),("lostBodies",diff a a.bodies b.bodies),
    ("lostLogicalRoles",lostLogicalRoles a b),
    ("lostCommandCoverage",pathsJson (a.commands.toList.filter (!b.commands.contains ·))),
    ("lostModules",pathsJson (a.paths.toList.filterMap fun (m,p) => if b.paths[m]? == some p then none else some p)),
    ("changedSources",pathsJson changed),("behaviorEquivalent",.null)]

private structure Rank where
  code : String
  direct : Nat
  report : J

/-- Names in different executable roots are not interchangeable. Resolve
an ambiguous use only in the caller's actual import closure. -/
private def reaches (idx : Index) (roots : Keys)
    (scope : Std.HashMap String (Std.HashSet String)) : Keys := Id.run do
  let mut seen := roots
  let mut queue := roots.toArray
  for i in [:idx.declarations.size] do
    let some k := queue[i]? | break
    for user in idx.users.getD k.2 #[] do
      if seen.contains user then continue
      if user.1 != k.1 then
        let visible := scope.getD user.1 {}
        if !visible.contains k.1 then continue
        if (idx.owners.getD k.2 []).any (fun m => m != k.1 && visible.contains m) then continue
      seen := seen.insert user
      queue := queue.push user
  return seen

private def issue (idx : Index) (k : Key) (b : Reason) : J :=
  .obj [("module",.str k.1),("path",.str (idx.paths.getD k.1 "")),("name",.str k.2),
    ("stage",.str b.stage),("code",.str b.code),("detail",.str b.detail),
    ("dependency",if b.dependency.isEmpty then .null else .str b.dependency),
    ("kernelBody",.bool (idx.bodies.contains k)),("kernelLiteral",.bool (idx.proposals.contains k))]

/-- A reach count describes references, not a prediction of successful
verification. Only the first observed failure is known for each attempt. -/
def blockers (root : String) (idx : Index) (missing : Array (String × String)) (p : J) :
    Except String J := do
  let pick := fun (key value : String) => (Repo.param? p key).all (· == value)
  let allGenerated := (p.get? "includeGenerated").bind J.getBool? == some true
  let proposalsOnly := (p.get? "proposalsOnly").bind J.getBool? == some true
  let limit := min 500 (((p.get? "limit").bind J.getNat?).getD 50)
  let offset := ((p.get? "offset").bind J.getNat?).getD 0
  let mut groups : Std.HashMap String (Array (Key × Reason)) := {}
  let mut lines := #[]
  let mut direct := 0
  let mut blocked : Keys := {}
  for (k,b) in idx.issues do
    if b.code.startsWith "generated/" && !allGenerated && (p.get? "name").isNone then continue
    if !k.2.isEmpty then blocked := blocked.insert k
    unless pick "name" k.2 && pick "module" k.1 && pick "path" (idx.paths.getD k.1 "") &&
        pick "code" b.code && pick "dependency" b.dependency &&
        (!proposalsOnly || idx.proposals.contains k) do continue
    if offset ≤ direct && lines.size < limit then lines := lines.push (issue idx k b)
    direct := direct + 1
    let previous := groups.getD b.code #[]
    groups := groups.insert b.code (previous.push (k,b))
  let mut ranks : Array Rank := #[]
  let mut scope := {}
  for m in idx.imports.keys do
    scope := Std.HashMap.insert scope m (Closure.visibleModules idx.imports m)
  for (code,items) in groups do
    let mut seeds : Keys := {}
    let mut files : Std.HashSet String := {}
    let mut examples := #[]
    for (k,b) in items do
      files := files.insert k.1
      unless k.2.isEmpty do seeds := seeds.insert k
      if examples.size < 3 then examples := examples.push (issue idx k b)
    let reached := reaches idx seeds scope
    let mut downstream := 0
    let mut proofs := 0
    let mut callers := #[]
    for k in reached do
      if seeds.contains k then continue
      if idx.proofs.contains k then proofs := proofs + 1
      if blocked.contains k then
        downstream := downstream + 1
        if callers.size < 5 then callers := callers.push (identityRow idx k)
    ranks := ranks.push ⟨code,items.size,.obj [
      ("code",.str code),("direct",.num items.size),("modules",.num files.size),
      ("downstreamBlocked",.num downstream),("dependentProofs",.num proofs),
      ("examples",.arr examples.toList),("callerExamples",.arr callers.toList)]⟩
  let ordered := ranks.qsort (fun a b => a.direct > b.direct || (a.direct == b.direct && a.code < b.code))
  return .obj [("root",.str root),("agreements",.num idx.checked.size),
    ("modules",.num idx.paths.size),("unindexed",.arr (missing.toList.map fun (path,why) =>
      .obj [("path",.str path),("reason",.str why)])),
    ("legacyWithoutDiagnostics",pathsJson idx.legacy.toList),
    ("ranking",.arr (ordered.toList.map (·.report))),("total",.num direct),
    ("offset",.num offset),("blockers",.arr lines.toList),
    ("interpretation",.str "First observed blockers. Dependency counts overlap and do not guarantee gains.")]

end LeanElab.Coverage
