import LeanElab.Intent
import LeanElab.RebindEvidence
import LeanElab.RebindImpact

/-! Replay a pending typed change from its parent, print through the syntax
writer, then compare the result against a newly elaborated ingest. Neither
operation writes to the store or confers approval. -/
namespace LeanElab.Regenerate
open Noema Noema.Ingest Noema.Layer1 NoemaShell
open Noema.Json (J)

private structure Shift where
  line : Nat
  stop : Nat
  before : Nat
  after : Nat

private structure Edit where
  parent : Revision
  staged : Revision
  intent : Api.Candidate.Intent
  path : String
  name : String
  source : String
  tree : ValueDecl
  text : String
  shift : Shift
  impact : J

private def field (j : J) (k : String) : Except String String := do
  let some s := Repo.param? j k | throw s!"missing {k}"
  return s

private def recover (s : Store) (p : J) : Except String Edit := do
  let some pid := (p.get? "proposal").bind J.getNat? | throw "proposal id required"
  let some rev := (p.get? "rev").bind J.getNat? | throw "candidate revision required"
  let [pr] := s.proposals.filter (·.id == pid) | throw "missing or ambiguous draft"
  let t := pr.txn
  let some staged := s.getRev rev | throw "missing candidate revision"
  let some parent := s.getRev t.base | throw "missing candidate parent"
  unless pr.state == .pending && pr.approvals.isEmpty && Api.candidatePair pr staged &&
      s.head t.branch == some rev && t.base > 1 && t.role == "agent" && t.author == "agent" &&
      staged.info.author == t.author && staged.info.time == t.time && staged.info.txnId == t.time &&
      t.extraParents.isEmpty && t.protectedContracts.isEmpty && t.requiredProps.isEmpty &&
      t.evidence.isEmpty do throw "stale or inactive draft"
  let [.put target (.defn after)] := t.ops | throw "expected one definition edit"
  unless Api.Candidate.checkStagedReport parent.snapshot pr staged.info do
    throw "stored preview or revision summary differs from parent replay"
  unless t.authorizedChanges == [target] && staged.snapshot.get? target == some (.defn after) &&
      diffIdx parent.snapshot staged.snapshot == ⟨[],[],[target]⟩ && pr.preview.diff == ⟨[],[],[target]⟩ &&
      pr.preview.problems.isEmpty && diffIdx pr.preview.result staged.snapshot == ⟨[],[],[]⟩ do
    throw "candidate differs from draft"
  let record ← Json.parse (t.message.drop (Api.candidateMarker rev).length).toString
  let root ← field record "root"
  let some rule := record.get? "rule" | throw "missing typed rule"
  let some r := parent.snapshot.get? root | throw "missing parent root"
  let some (.defn before) := parent.snapshot.get? target | throw "missing original definition"
  let i : Api.Candidate.Intent := ⟨t.base,parent.snapId.hex,root,Repo.contentHex r,target,
    Repo.contentHex (.defn before),t.branch,← field record "intent",rule⟩
  let (body,binding) ← Intent.rule.construct parent.snapshot i before
  unless after == {before with body} && t.message == Api.candidateMarker rev ++
      (Api.Candidate.record Intent.rule pid i (.defn after) binding).render do throw "draft replay differs"
  let path ← field rule "path"
  let name ← field rule "name"
  let source ← field rule "sourceSha256"
  let (tree,impact) ← Proposal.regenerateWithImpact parent.snapshot root path name source before after
  let some text := String.fromUTF8? (← Grammar.render tree) | throw "invalid writer output"
  let some (.arr [_,_,line,col]) := (binding.get? "declaration").bind (·.get? "range")
    | throw "missing target range"
  let some l := line.getNat? | throw "invalid target line"
  let some c := col.getNat? | throw "invalid target column"
  let some x := (rule.get? "from").bind J.getNat? | throw "missing original numeral"
  let some y := (rule.get? "to").bind J.getNat? | throw "missing edited numeral"
  return ⟨parent,staged,i,path,name,source,tree,text,⟨l,c,(toString x).length,(toString y).length⟩,impact⟩

private def normalized (text : String) := Hash.sha256HexBA text.crlfToLf.toUTF8

def render (s : Store) (p : J) : Except String J := do
  Api.Candidate.fields p ["proposal","rev"]
  let e ← recover s p
  unless s.head Store.mainBranch == some e.parent.id do throw "stale candidate parent"
  return .obj [("root",.str e.intent.root),("path",.str e.path),("name",.str e.name),
    ("sourceSha256",.str e.source),("candidateSha256",.str (Hash.sha256HexBA e.text.toUTF8)),
    ("normalizedSha256",.str (normalized e.text)),("source",.str e.text),("verified",.bool false)]

/-- Rebind only actual references. A string literal equal to a program id,
for example, is still literal data. -/
private abbrev Keys := Std.HashMap String String

mutual
private def ty (ids : Keys) : Ty → Ty
  | .array t => .array (ty ids t)
  | .arrow a eff b => .arrow (ty ids a) eff (ty ids b)
  | .adt n ts => .adt (ids.getD n n) (tys ids ts)
  | t => t
private def tys (ids : Keys) : List Ty → List Ty
  | [] => []
  | t :: ts => ty ids t :: tys ids ts
end

mutual
private def expr (ids : Keys) : Expr → Expr
  | .fn a eff b x => .fn (ty ids a) eff (ty ids b) (expr ids x)
  | .app f x => .app (expr ids f) (expr ids x)
  | .letE x b => .letE (expr ids x) (expr ids b)
  | .ref n ts => .ref (ids.getD n n) (tys ids ts)
  | .con n ts k xs => .con (ids.getD n n) (tys ids ts) k (exprs ids xs)
  | .case x xs => .case (expr ids x) (exprs ids xs)
  | .prim op xs => .prim op (exprs ids xs)
  | .ite c x y => .ite (expr ids c) (expr ids x) (expr ids y)
  | .perform op x => .perform op (expr ids x)
  | .fail t msg => .fail (ty ids t) msg
  | x => x
private def exprs (ids : Keys) : List Expr → List Expr
  | [] => []
  | x :: xs => expr ids x :: exprs ids xs
end

private def remap (ids : Keys) : SemObject → SemObject
  | .defn d => .defn {d with ty := ty ids d.ty, body := expr ids d.body}
  | .type t => .type {t with ctors := t.ctors.map fun c => {c with fields := tys ids c.fields}}
  | o => o

/-- A slot is scoped by the file's path. Names of executable entries and
generated helpers are independent of the normalized source digest. -/
private abbrev Slot := String × String × String

private structure Inventory where
  entries : Std.HashMap Slot String := {}
  traces : Std.HashMap String (List Read) := {}
  modules : Std.HashMap String String := {}
  imports : Std.HashMap String (List String) := {}
  declarations : Std.HashMap (String × String) DataVal := {}
  references : Std.HashMap (String × String) (String × List String) := {}
  linked : Std.HashSet (String × String) := {}
  digests : Std.HashMap String String := {}

private def add (inv : Inventory) (path role name id : String) : Except String Inventory := do
  let slot := (path,role,name)
  if inv.entries.contains slot then throw s!"ambiguous {role} in {path}: {name}"
  return {inv with entries := inv.entries.insert slot id}

private def shifted (s : Shift) (span : DataVal) : Except String DataVal := do
  let some xs := (SourceSeq.unpack span).bind (·.mapM natOf?) | throw "invalid declaration range"
  if xs.isEmpty then return span
  let [a,b,c,d] := xs | throw "invalid declaration range"
  let column := fun l k => if l == s.line && k ≥ s.stop then k - s.before + s.after else k
  return SourceSeq.pack #[natD a,natD (column a b),natD c,natD (column c d)]

private def graph (inv : Inventory) (path changed target : String) (v : DataVal) (shift : Option Shift) :
    Except String Inventory := do
  let .con _ 0 [_,_,_,.con _ 0 [.lit (.str mn),deps,ds]] := v | throw "invalid compiler graph"
  let some imps := SourceSeq.unpack deps | throw "invalid imports"
  let names ← imps.mapM fun item => do
    let .lit (.str name) := item | throw "invalid module name"
    pure name
  let some rows := SourceSeq.unpack ds | throw "invalid declarations"
  let mut decls := inv.declarations
  let mut references := inv.references
  for row in rows do
    let .con t k [.lit (.str n),safe,sig,body,span,ts,refs] := row | throw "invalid declaration"
    if decls.contains (path,n) then throw "ambiguous declaration"
    let some kind := kinds[k]? | throw "invalid compiler declaration kind"
    let some uses := SourceSeq.unpack refs | throw "invalid compiler references"
    let names ← uses.mapM fun ref => do
      let .lit (.str name) := ref | throw "invalid compiler reference"
      pure name
    references := references.insert (mn,n) (kind,names)
    let span ← if path == changed then
        match shift with | some s => shifted s span | none => pure span
      else pure span
    let hash := if path == changed && n == target then [] else [body]
    decls := decls.insert (path,n) (.con t k ([safe,sig,span,ts,refs] ++ hash))
  return {inv with
    modules := inv.modules.insert path mn
    imports := inv.imports.insert mn names
    declarations := decls
    references}

private def proof (inv : Inventory) (path : String) (v : DataVal) : Except String Inventory := do
  let (base,_) ← Proof.unpackObservations v
  let .con _ 0 [_,_,_,_,_,ds,_,_,_] := base | throw "invalid proof"
  let some rows := SourceSeq.unpack ds | throw "invalid proof members"
  let mut linked := inv.linked
  for row in rows do
    let .con _ _ [_,_,_,links] := row | throw "invalid member"
    let some ls := SourceSeq.unpack links | throw "invalid links"
    for link in ls do
      let .con _ 0 [.lit (.str key),_] := link | throw "invalid link"
      linked := linked.insert (path,key)
  return {inv with linked}

private def inventory (snap : Snapshot) (root changed target : String) (shift : Option Shift) :
    Except String Inventory := do
  let some r := (snap.get? root).bind RootRec.ofObject | throw "missing ingest root"
  unless r.path.isEmpty && (snap.get? (headId r.repo r.path)).bind headRoot? == some root do
    throw "expected current whole-tree ingest"
  let some (.census c) := snap.get? r.census | throw "missing census"
  let mut inv ← add {} "" "root" r.repo root
  inv ← add inv "" "census" r.repo r.census
  inv ← add inv "" "tool" r.repo r.tool
  for file in c.entries do
    inv ← add inv file.path "source" "" file.source
    if file.path.endsWith ".lean" then
      let some (.source src) := snap.get? file.source | throw "missing source"
      let some text := String.fromUTF8? src.bytes.toByteArray | throw "invalid source encoding"
      inv := {inv with digests := inv.digests.insert file.path (normalized text)}
  for sid in r.steps do
    let some step := (snap.get? sid).bind StepRec.ofObject | throw "missing compiler step"
    unless step.name == "elaborator:lean-compiler-syntax" do continue
    let path := step.path
    let some digest := inv.digests[path]? | throw "source outside census"
    let pre := "lean.eval." ++ digest ++ "."
    inv ← add inv path "step" "" sid
    inv := {inv with traces := inv.traces.insert path step.reads}
    let mut schemaCounts : Std.HashMap String Nat := {}
    for (id,_) in step.outputs do
      let some obj := snap.get? id | throw "missing compiler member"
      if id.startsWith "lean.eval." then
        unless id.startsWith pre && (obj matches .defn _ | .type _) do throw "foreign program member"
        inv ← add inv path "program" (id.drop pre.length).toString id
      else if id.startsWith "lean.calls:" then
        let .value ⟨ty,.con t 0 [.lit (.str n),.lit (.str key),_,_]⟩ := obj | throw "invalid call table"
        unless key.startsWith pre && ty == .adt t [] do throw "stale call entry"
        inv ← add inv path "calls" (t ++ "/" ++ n) id
      else if let some role := ["lean.resolved:","lean.proof.checked:","lean.proof.source:",
          "lean.roles:","lean.diagnostics:","lean.grammar.source:"].find? (id.startsWith ·) then
        inv ← add inv path role "" id
        let .value ⟨ty,v⟩ := obj | throw "invalid compiler artifact"
        if role == "lean.resolved:" then inv ← graph inv path changed target v shift
        if role == "lean.proof.checked:" || role == "lean.proof.source:" then
          let .con t _ _ := v | throw "invalid proof artifact"
          unless ty == .adt t [] do throw "wrong proof artifact type"
        if role == "lean.proof.checked:" then inv ← proof inv path v
      else
        -- Several schemas emit SourceSeq in one step, and different steps
        -- share schemas. Match each occurrence before deduplicating the
        -- public identity map so another file cannot hide a dropped output.
        unless obj matches .type _ do throw s!"unclassified compiler member {id}"
        let count := schemaCounts.getD id 0
        inv ← add inv path "schema" s!"{count}/{id}" id
        schemaCounts := schemaCounts.insert id (count + 1)
  return inv

/-- Catalog has checked the values read against each whole-tree census.
The literal edit can refresh the edited blob, but cannot omit an import,
redirect a lookup, or change the order or multiplicity of recorded reads. -/
private def sameRead (edited : String) (a b : Read) : Bool :=
  match a, b with
  | .blob p m x, .blob q n y => p == q && m == n && (p == edited || x == y)
  | _, _ => a == b

private def relate (e : Edit) (snap : Snapshot) (root newTarget : String) (impact : J) : Except String J := do
  let old := e.parent.snapshot
  let a ← inventory old e.intent.root e.path e.name (some e.shift)
  let b ← inventory snap root e.path e.name none
  unless a.entries.size == b.entries.size && a.modules.size == b.modules.size &&
      a.declarations.size == b.declarations.size do
    throw "changed compiler inventory"
  let some owner := a.modules[e.path]? | throw "missing target module"
  RebindImpact.checkClosure a.modules a.imports a.traces a.references (owner,e.name) e.impact
  RebindImpact.checkClosure b.modules b.imports b.traces b.references (owner,e.name) impact
  for (path,reads) in a.traces do
    unless b.traces[path]?.any (reads.isEqv · (sameRead e.path)) do
      throw s!"changed compiler read trace in {path}"
  let mut copies : Std.HashSet String := {}
  let mut refreshed : Std.HashSet String := {}
  for (p,m) in a.modules do
    unless b.modules[p]? == some m && a.imports[m]? == b.imports[m]? do throw "module binding changed"
    if p == e.path then continue
    let some copy := a.entries[(p,"program",e.name)]? | continue
    let visible := Closure.visibleModules a.imports m
    unless visible.contains owner do continue
    let owners := a.modules.toList.filter fun (f,n) =>
      visible.contains n && a.declarations.contains (f,e.name)
    unless owners == [(e.path,owner)] && old.get? copy == old.get? e.intent.target &&
        a.linked.contains (p,copy) do
      throw s!"ambiguous imported target in {p}"
    copies := copies.insert copy
    refreshed := refreshed.insert p
  for (key,d) in a.declarations do
    unless b.declarations[key]? == some d do throw s!"missing or changed declaration {key.2}"
  let mut ids : Keys := {}
  let mut reverse : Keys := {}
  let mut receipts : Std.HashSet String := {}
  for (slot,x) in a.entries do
    let some y := b.entries[slot]? | throw s!"missing regenerated {slot.2.1} in {slot.1}"
    if ids.getD x y != y || reverse.getD y x != x then throw "ambiguous identity map"
    let (path,role,_) := slot
    if path != e.path && !path.isEmpty && role != "step" then
      if refreshed.contains path && role == "lean.proof.source:" then receipts := receipts.insert x
      unless x == y || (refreshed.contains path && ["calls","lean.proof.checked:"].contains role) do
        throw s!"unrelated {role} changed in {path}"
    ids := ids.insert x y
    reverse := reverse.insert y x
  unless ids[e.intent.target]? == some newTarget && newTarget != e.intent.target do
    throw "stale target binding"
  for ((path,role,_),x) in a.entries do
    unless ["calls","lean.proof.checked:","lean.roles:"].contains role do continue
    let some (.value a) := old.get? x | throw "missing original evidence"
    let some (.value b) := ids[x]?.bind snap.get? | throw "missing regenerated evidence"
    if role == "calls" then RebindEvidence.checkCall ids a.val b.val
    else if role == "lean.proof.checked:" then
      RebindEvidence.checkProof ids snap (if path == e.path then some e.name else none) a.val b.val
    else
      let .lit (.bytes src) := a.val | throw "invalid original roles"
      let .lit (.bytes dst) := b.val | throw "invalid regenerated roles"
      let some (.con "DependencyRoles" 0 [_,rows]) := Fast.decodeDataBA src | throw "invalid original roles"
      let some (.con "DependencyRoles" 0 [_,next]) := Fast.decodeDataBA dst | throw "invalid regenerated roles"
      unless rows == next do throw s!"changed dependency roles in {path}"
  let mut rows := #[]
  for (x,y) in ids.toList.mergeSort (fun a b => a.1 ≤ b.1) do
    let some original := old.get? x | throw "missing original object"
    let some fresh := snap.get? y | throw "missing regenerated object"
    if let .source src := original then
      let .source next := fresh | throw "missing regenerated source"
      unless src.mode == next.mode do throw "source mode changed"
    if x.startsWith "lean.eval." then
      let expectedKey := if copies.contains x then e.intent.target else x
      let some expected := e.staged.snapshot.get? expectedKey | throw "missing staged program"
      unless Hash.sameContentBA (remap ids expected) fresh &&
          fresh.deps == expected.deps.map (fun k => ids.getD k k) do throw s!"rebound program differs at {x}"
    else if x == y && !receipts.contains x && !Hash.sameContentBA original fresh then
      throw s!"identity changed in place: {x}"
    rows := rows.push (J.obj [("old",.str x),("new",.str y),("oldContent",.str (Repo.contentHex original)),
      ("newContent",.str (Repo.contentHex fresh))])
  let some oldDigest := a.digests[e.path]? | throw "missing original source"
  let some r := (snap.get? root).bind RootRec.ofObject | throw "missing candidate root"
  let invalidation ← RebindImpact.pair ids (owner,e.name) e.impact impact
  let changes ← RebindImpact.snapshot old snap r ids reverse
  let coverage ← Catalog.compareSnapshots old snap e.intent.root root
  return .obj [("before",.str e.intent.root),("after",.str root),("target",.str newTarget),
    ("sourceSha256",.str e.source),("normalizedSha256",.str oldDigest),
    ("candidateSha256",.str (Hash.sha256HexBA e.text.toUTF8)),
    ("candidateNormalizedSha256",.str (normalized e.text)),("identities",.arr rows.toList),
    ("invalidation",invalidation),("snapshotImpact",changes),
    ("coverage",coverage),("promotionAuthorized",.bool false)]

/-- Repeating the compiler query with impact checks the whole root's
traces, proof receipts and call tables before either inventory is used. -/
def rebind (s : Store) (p : J) : Except String J := do
  Api.Candidate.fields p ["proposal","rev","after"]
  let e ← recover s p
  let root ← field p "after"
  let some head := s.head Store.mainBranch | throw "missing current ingest"
  let some current := s.getRev head | throw "missing current revision"
  unless current.parents == [e.parent.id] do throw "stale candidate parent"
  let snap := current.snapshot
  let sha := Hash.sha256HexBA e.text.toUTF8
  unless snap.get? (Grammar.key sha) == some (.value e.tree) do throw "writer tree differs on re-ingest"
  let (_,_,row,impact) ← Proposal.checkedTargetWithImpact snap root e.path e.name sha
  let newTarget ← field row "id"
  unless Repo.param? row "agreement" == some "kernelDefEq" && Repo.param? row "returns" == some "Nat" &&
      (row.get? "domains" matches some (.arr [.str "Nat"])) do throw "re-elaborated signature differs"
  relate e snap root newTarget impact

private def method (name doc : String) (run : Store → J → Except String J) : Rpc.StoreRead :=
  (name,doc,fun sv p => (run sv.api.store p).mapError fun msg => (Api.eRejected,msg,.null))

def methods : List Rpc.StoreRead := [
  method "lean.regenerateEdit" "Render a pending typed edit through the Lean writer. Params proposal, rev." render,
  method "lean.rebindEdit" "Check a fresh ingest against a pending edit. Params proposal, rev, after (new ingest root)." rebind]

end LeanElab.Regenerate
