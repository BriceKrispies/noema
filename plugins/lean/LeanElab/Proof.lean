import LeanElab.Closure
import LeanElab.Finite

/-! Lean proof and import records for a trusted compiler catalog (WG-6996).
The worker supplies full kernel terms for the declarations it replayed.
Records describe what the Lean kernel checked. They confer no authority to
discharge a Noema contract or change a transaction's acceptance. -/
namespace LeanElab.Proof
open Noema Noema.Layer1 NoemaShell

def proofTy := "lean.proof.CheckedDeclaration"
def memberTy := "lean.proof.ProgramMember"
def moduleTy := "lean.proof.ReplayedModule"
def matchedTy := "lean.proof.CheckedMatchModule"
def proofOnlyTy := "lean.proof.TheoremsWithMatchAuxiliaries"
def logicTy := "lean.proof.LogicalModule"
def logicDeclTy := "lean.proof.LogicalDeclaration"
def logicKinds := ["Theorem", "Predicate", "ProofHelper", "Inductive", "Constructor", "Recursor"]
def termsTy := "lean.proof.KernelTerms"
private def receiptTy := "lean.proof.Source"

private def moduleSchema (ctor : String) (row : String := proofTy) : SemObject :=
  .type ⟨0, [⟨ctor, [.str, .str, .str, .bool,
    SourceSeq.ty (.adt Header.importId []), SourceSeq.ty (.adt row []),
    .adt termsTy [], .str, .bool]⟩]⟩

def types : List (ObjId × SemObject) :=
  [SourceSeq.object, (Header.importId, Header.importType),
   (memberTy, .type ⟨0, [⟨"Member", [.str, .str]⟩]⟩),
   (proofTy, .type ⟨0, [⟨"Theorem", [.str, .str, SourceSeq.ty .str, SourceSeq.ty (.adt memberTy [])]⟩,
     ⟨"Definition", [.str, .str, SourceSeq.ty .str, SourceSeq.ty (.adt memberTy [])]⟩]⟩),
   (termsTy, .type ⟨0, [⟨"LeanExport", [.int, .bytes]⟩]⟩),
   (moduleTy, moduleSchema "CheckedModule"),
   (matchedTy, moduleSchema "CheckedMatchModule"),
   (proofOnlyTy, moduleSchema "CheckedProofModule"),
   (logicDeclTy, .type ⟨0, logicKinds.map fun n =>
     ⟨n, [.str, .str, SourceSeq.ty .str, SourceSeq.ty (.adt memberTy [])]⟩⟩),
   (logicTy, moduleSchema "CheckedLogicalModule" logicDeclTy),
   (receiptTy, .type ⟨0, [⟨"Source", [.str, .str, .str, .str, .str]⟩]⟩)]

def receiptKey (path sha : String) := "lean.proof.source:" ++ sha ++ ":" ++ path

private def proofKey (v : DataVal) :=
  "lean.proof.checked:" ++ Hash.sha256HexBA (Fast.encodeDataBA v)

def allowed : List Lean.Name := [``propext,``Classical.choice,``Quot.sound]

/-- A body only counts as executable agreement if the original lowering and
its entire dependency closure still match and the Noema checks replay. -/
private def executable (snap : Snapshot) (digest name : String) (links : List DataVal) :
    Except String Unit := do
  let members : List (String × SemObject) ← links.mapM fun link => do
    let .con t 0 [.lit (.str id), .lit (.str h)] := link | throw "invalid program member"
    let some obj := snap.get? id | throw s!"missing program member {id}"
    unless t == memberTy && Repo.contentHex obj == h do throw s!"changed program member {id}"
    return (id,obj)
  unless (members.map Prod.fst).eraseDups.length == members.length do throw "duplicate executable member"
  let (key,.value ⟨_,table⟩) :: defs := members | throw "missing call table"
  let .con ty _ [.lit (.str n),.lit (.str id),_,_] := table | throw "invalid call table"
  unless ([Finite.tableTy,Finite.symbolicTy,Finite.dataTy,Enumerated.tableTy].contains ty || Structural.isTable ty) && key == Finite.tableKey table && n == name &&
      id.startsWith ("lean.eval." ++ digest ++ ".") do throw "call table belongs to another declaration"
  let localSnap := Snapshot.ofList defs
  if let .error _ := Check.checkSnapshot localSnap then throw "invalid checked program"
  discard <| Finite.replay localSnap table

/-- The compiler can generate match eliminators with no separate source
command. For an executable module each such declaration must be reachable
from a checked source function in this module's actual dependency graph.
Their use is covered in context, never reported as independent agreement. -/
def coveredMatchers (graph : DataVal) (roots : List String) : Bool := Id.run do
  let .con _ 0 [_,_,items] := graph | return false
  let some rows := SourceSeq.unpack items | return false
  let mut helpers : Std.HashSet String := {}
  let mut edges : Std.HashMap String (List String) := {}
  for row in rows do
    let .con _ k [.lit (.str name),.lit (.bool false),_,_,span,_,refs] := row | return false
    if k == 2 then continue
    unless k == 1 do return false
    unless roots.contains name do
      unless SourceSeq.unpack span == some [] do return false
      helpers := helpers.insert name
    let some children := SourceSeq.unpack refs | return false
    let some ns := children.mapM (fun x => match x with | .lit (.str s) => some s | _ => none) | return false
    edges := edges.insert name ns
  if helpers.isEmpty || roots.isEmpty then return false
  let mut pending := roots.toArray
  for i in [:rows.length] do
    let some name := pending[i]? | break
    for dep in edges.getD name [] do
      if helpers.contains dep then
        helpers := helpers.erase dep
        pending := pending.push dep
  return helpers.isEmpty

private def termIndex (j : Noema.Json.J) (field : String) : Except String Nat := do
  let some i := (j.get? field).bind Noema.Json.J.getNat? | throw s!"missing kernel index {field}"
  return i

/-- Recompute logical roles from the numbered kernel export. In particular,
changing a declaration's receipt tag cannot turn a computational definition
into a predicate. The type must end in Sort 0 through forall binders only. -/
private def checkLogicTerms (data : ByteArray) (size : Nat)
    (roles : Std.HashMap String Nat) (noRange : Std.HashSet String) : Except String Unit := do
  let mut names : Array Lean.Name := #[.anonymous]
  let mut prop : Array Bool := #[]
  let mut pending := roles
  let mut allowedHelpers : Std.HashSet String := {}
  let mut helpers := #[]
  let mut start := 0
  let mut count := 0
  for h : i in [:data.size] do
    if data[i] != 10 then continue
    let some line := String.fromUTF8? (data.extract start i) | throw "invalid logical term encoding"
    let j ← Noema.Json.parse line
    start := i + 1
    count := count + 1
    if (j.get? "in").isSome then
      unless (← termIndex j "in") == names.size do throw "noncanonical kernel name index"
      let some part := j.get? "str" <|> j.get? "num" | throw "missing name component"
      let some pre := names[← termIndex part "pre"]? | throw "invalid name prefix"
      if let some (.str s) := part.get? "str" then names := names.push (.str pre s)
      else names := names.push (.num pre (← termIndex part "i"))
    if (j.get? "ie").isSome then
      unless (← termIndex j "ie") == prop.size do throw "noncanonical kernel term index"
      if let some binder := j.get? "forallE" then
        let some result := prop[← termIndex binder "body"]? | throw "invalid binder body"
        prop := prop.push result
      else prop := prop.push ((j.get? "sort").bind Noema.Json.J.getNat? == some 0)
    for field in ["thm", "def"] do
      let some entry := j.get? field | continue
      let some n := names[← termIndex entry "name"]? | throw "invalid kernel declaration name"
      let some isPredicate := prop[← termIndex entry "type"]? | throw "invalid declaration type"
      let some tag := pending[n.toString]? | throw "unbound logical declaration"
      unless (← termIndex entry "value") < prop.size do throw "missing logical declaration value"
      if field == "thm" then
        unless tag == 0 do throw "theorem role mismatch"
      else if tag == 2 then helpers := helpers.push n
      else unless tag == 1 && isPredicate do throw "expected a proposition-valued definition"
      pending := pending.erase n.toString
    if let some block := j.get? "inductive" then
      let some (.arr [ty]) := block.get? "types" | throw "missing logical type"
      let some (.arr [ctor]) := block.get? "ctors" | throw "missing logical constructor"
      let some (.arr [elim]) := block.get? "recs" | throw "missing logical recursor"
      let tid ← termIndex ty "name"
      let cid ← termIndex ctor "name"
      let some t := names[tid]? | throw "invalid logical type"
      let some c := names[cid]? | throw "invalid logical constructor"
      let some r := names[← termIndex elim "name"]? | throw "invalid logical recursor"
      let some (.arr [rule]) := elim.get? "rules" | throw "expected one reduction rule"
      let some (.arr [.num ctorRef]) := ty.get? "ctors" | throw "missing constructor index"
      let some (.arr [.num typeRef]) := elim.get? "all" | throw "missing inductive index"
      unless prop[← termIndex ty "type"]? == some true && c.getPrefix == t && r == Lean.mkRecName t &&
          ctorRef == cid && (← termIndex ctor "induct") == tid &&
          typeRef == tid && (← termIndex rule "ctor") == cid &&
          (← termIndex rule "rhs") < prop.size do throw "inconsistent logical family"
      for e in [ty,ctor,elim], n in [t,c,r], tag in [3,4,5] do
        unless pending[n.toString]? == some tag && (← termIndex e "type") < prop.size &&
            (e.get? "isUnsafe").bind Noema.Json.J.getBool? == some false do throw "logical family role mismatch"
        pending := pending.erase n.toString
      for n in [Lean.mkRecOnName t, Lean.mkCasesOnName t, Lean.mkFlatCtorOfStructCtorName c] do
        allowedHelpers := allowedHelpers.insert n.toString
  for n in helpers do
    if allowedHelpers.contains n.toString then
      allowedHelpers := allowedHelpers.erase n.toString
    else unless Lean.isPrivateName n && noRange.contains n.toString do
      throw "unexpected logical helper"
  unless pending.isEmpty && allowedHelpers.isEmpty && start == data.size && count == size do
    throw "incomplete logical kernel archive"

private def check (snap : Snapshot) (digest : String) (m v : DataVal) :
    Except String (String × Nat × Nat × Nat × Bool) := do
  let .con t 0 [.lit (.str name), .lit (.str version), .lit (.str src), .lit (.bool _),
                imports, thms, terms, .lit (.str graph), .lit (.bool commands)] := v | throw "invalid proof record"
  let .con mt 0 [.lit (.str mn), deps, rows] := m | throw "invalid module graph"
  let withHelpers := t == proofOnlyTy
  let logical := t == logicTy
  unless (t == moduleTy || withHelpers || logical || t == matchedTy) && mt == Closure.modTy && version == Lean.versionString &&
      src == digest && name == mn && Hash.sha256HexBA (Fast.encodeDataBA m) == graph do
    throw "proof module, compiler, source or declaration graph mismatch"
  let some imps := (SourceSeq.unpack imports).bind (·.mapM Header.readImport)
    | throw "malformed checked imports"
  unless SourceSeq.unpack deps == some (imps.map (fun i => strD i.module.toString)) do
    throw "checked import order differs from compiler graph"
  let some proofs := SourceSeq.unpack thms | throw "invalid theorem list"
  let some decls := SourceSeq.unpack rows | throw "invalid declaration list"
  let mut table : Std.HashMap String Nat := {}
  let mut noRange : Std.HashSet String := {}
  for decl in decls do
    let .con row k [.lit (.str n), .lit (.bool uns), _, .lit (.int body), span, _, _] := decl
      | throw "invalid compiler declaration"
    unless row == Closure.rowTy do throw "wrong compiler declaration type"
    if logical && SourceSeq.unpack span == some [] then noRange := noRange.insert n
    if withHelpers && k == 1 then
      unless Lean.isPrivateName n.toName && SourceSeq.unpack span == some [] do
        throw "a proof helper must be private and have no source declaration range"
    if !uns && ((body >= 0 && (k == 1 || k == 2)) ||
        (logical && body == -1 && k >= 5 && k <= 7)) then
      if table.contains n then throw "duplicate compiler declaration"
      table := table.insert n k
  let mut thmCount := 0
  let mut predicates := 0
  let mut families := 0
  let mut constructors := 0
  let mut recursors := 0
  let mut executed := 0
  let mut roots := []
  let mut roles : Std.HashMap String Nat := {}
  for proof in proofs do
    let .con ty tag [.lit (.str n), .lit (.str statement), axioms, members] := proof
      | throw "invalid checked declaration"
    let valid := if logical then
        ty == logicDeclTy && table.contains n && table[n]? == [2,1,1,5,6,7][tag]?
      else ty == proofTy && tag <= 1 && table[n]? == some (2 - tag)
    unless valid && !statement.isEmpty do
      throw "checked declaration differs from compiler graph"
    table := table.erase n
    let some links := SourceSeq.unpack members | throw "invalid program link"
    if logical then
      roles := roles.insert n tag
      unless links.isEmpty do throw "executable attached to a logical declaration"
      match tag with
      | 1 => predicates := predicates + 1
      | 3 => families := families + 1
      | 4 => constructors := constructors + 1
      | 5 => recursors := recursors + 1
      | _ => pure ()
    if tag == 0 then
      unless links.isEmpty do throw "unexpected executable attached to theorem"
      thmCount := thmCount + 1
    else if !links.isEmpty then
      executable snap digest n links
      executed := executed + 1
      roots := n :: roots
    let some assumptions := SourceSeq.unpack axioms | throw "invalid assumption list"
    unless assumptions.all (fun a => allowed.any (fun ax => strD ax.toString == a)) do
      throw "unapproved theorem assumption"
  let .con termType 0 [.lit (.int size), .lit (.bytes data)] := terms | throw "invalid proof term table"
  unless termType == termsTy && size >= (proofs.length : Int) &&
      (size == 0) == proofs.isEmpty && (data.size == 0) == proofs.isEmpty do
    throw "proof term coverage mismatch"
  if withHelpers then
    unless commands && thmCount > 0 && thmCount < proofs.length && executed == 0 &&
        proofs.length == decls.length do throw "incomplete proof module or executable proof helper"
  if t == matchedTy then
    unless commands && proofs.length == decls.length && coveredMatchers m roots do
      throw "incomplete or unreferenced compiler matchers"
  if logical then
    unless commands && proofs.length == decls.length && table.isEmpty &&
        predicates + families > 0 && families == constructors && families == recursors do
      throw "incomplete logical module"
    checkLogicTerms data size.toNat roles noRange
  let complete := commands && (withHelpers || logical || t == matchedTy || thmCount + executed == decls.length)
  return (mn, thmCount, proofs.length - thmCount, executed, complete)

/-- No executable result may be advertised independently of its originating
kernel declaration. Check both directions, including when the step has
no kernel record or a caller filters the reported definition names. -/
def checkPrograms (receipt : Option DataVal) (keys : List String) : Except String Unit := do
  let mut remaining := Std.HashSet.ofList keys
  unless remaining.size == keys.length do throw "duplicate executable table"
  if let some v := receipt then
    let .con _ 0 [_,_,_,_,_,rows,_,_,_] := v | throw "invalid kernel evidence"
    let some decls := SourceSeq.unpack rows | throw "invalid kernel declarations"
    for row in decls do
      let .con _ _ [_,_,_,links] := row | throw "invalid kernel declaration"
      let some members := SourceSeq.unpack links | throw "invalid kernel links"
      if members.isEmpty then continue
      let .con _ _ [.lit (.str key),_] :: _ := members | throw "invalid kernel link"
      unless remaining.contains key do throw "missing or repeated executable agreement"
      remaining := remaining.erase key
  unless remaining.isEmpty do throw "executable agreement without kernel evidence"

/-- Reconstruct the import modes, order and implicit prelude on every writer
pass. Source facts such as newlines may differ between equivalent checkouts. -/
def verifyWriter (snap : Snapshot) (path sha : String) (bytes : ByteArray) : Except String Unit := do
  let some source := snap.get? (receiptKey path sha) | return ()
  let .value ⟨_, .con ty 0 [.lit (.str p), .lit (.str s), .lit (.str k),
                            .lit (.str link), .lit (.str linkDigest)]⟩ := source
    | throw "invalid proof source link"
  unless ty == receiptTy && path == p && sha == s && Hash.sha256HexBA bytes == sha do
    throw "proof source digest changed"
  let some (.value ⟨_, v⟩) := snap.get? k | throw "missing checked proof table"
  unless proofKey v == k do throw "checked proof table changed"
  let some obj := snap.get? link | throw "missing proof declaration graph"
  unless Repo.contentHex obj == linkDigest do throw "proof declaration graph changed"
  let .value ⟨_, .con _ 0 [.lit (.str file), .lit (.str gitSha), _, m]⟩ := obj
    | throw "invalid proof declaration link"
  unless file == path && gitSha == sha do throw "wrong proof declaration source"
  let some raw := String.fromUTF8? bytes | throw "invalid proof module encoding"
  let text := raw.crlfToLf
  discard <| check snap (Hash.sha256HexBA text.toUTF8) m v
  let .con _ 0 [_, _, _, .lit (.bool isModule), imports, _, _, _, _] := v | throw "missing proof header"
  let parsed := Lean.ParseImports.main text (Lean.ParseImports.whitespace text {})
  unless parsed.error?.isNone && parsed.isModule == isModule &&
      SourceSeq.pack (parsed.imports.map Header.importD) == imports do
    throw "reconstructed import modes differ from the checked module"

/-- A query must find the *same* proof and graph in this step's receipt.
Checking hashes of unrelated, individually valid objects is insufficient. -/
def verifyStep (snap : Snapshot) (path sha link k : String) (bytes : ByteArray) : Except String Unit := do
  let some (.value ⟨_, .con _ 0 [_, _, .lit (.str proof), .lit (.str graph), _]⟩) :=
      snap.get? (receiptKey path sha) | throw "missing proof source receipt"
  unless proof == k && graph == link do throw "proof receipt belongs to another compiler step"
  verifyWriter snap path sha bytes

/-- Attach the checked module to this source step, preserving the syntax
writer. The receipt owns a content-addressed module, so old revisions remain
queryable alongside new revisions of the same module. -/
def enrich (path sha digest : String) (m v : DataVal) (result : SourceElaboration) :
    Except String SourceElaboration := do
  let (mn, count, bodies, executed, complete) ← check (Snapshot.ofList result.objects) digest m v
  let some (link, obj) := result.objects.find? (fun (id,_) => id.startsWith "lean.resolved:")
    | throw "missing compiler graph for checked module"
  let k := proofKey v
  let .con schema _ _ := v | throw "invalid checked module"
  let source := DataVal.con receiptTy 0 [strD path, strD sha, strD k, strD link, strD (Repo.contentHex obj)]
  let objects := result.objects ++ types ++ [(k, .value ⟨.adt schema [], v⟩),
    (receiptKey path sha, .value ⟨.adt receiptTy [], source⟩)]
  let reason := if count + bodies == 0 && complete then
      s!"{mn}: checked import order, visibility, meta and prelude modes. No local declarations"
    else if schema == logicTy then
      s!"{mn}: kernel replayed {count} proofs and {bodies} logical declarations, including generated members. Every command covered"
    else if schema == proofOnlyTy then
      s!"{mn}: Lean kernel replayed {count} proofs and {bodies} private match auxiliaries. Every command covered"
    else if schema == matchedTy then
      s!"{mn}: kernel replayed {count} proofs. Verified {executed} functions including all uses of {bodies - executed} generated matchers. Every command covered"
    else
      s!"{mn}: Lean kernel replayed {count} proofs and {bodies} definition bodies. Noema agreed on {executed} definitions. " ++
      if complete then "Every declaration and command covered" else "Incomplete behavioral or command coverage"
  return {objects, level := if complete then .meaning else .semantics, reason}

/-- Numbered Lean kernel DAG records are separate from all source text.
Only materialize the requested page, even for a large proof. -/
private def termPage (data : ByteArray) (start : Nat) : Except String (List Noema.Json.J) := do
  let mut rows := #[]
  let mut lo := 0
  let mut index := 0
  for h : i in [:data.size] do
    if data[i] != 10 then continue
    if index >= start then
      let some line := String.fromUTF8? (data.extract lo i) | throw "invalid kernel record encoding"
      rows := rows.push (← Noema.Json.parse line)
      if rows.size == 64 then break
    lo := i + 1
    index := index + 1
  return rows.toList

/-- Query the checked import surface and theorem assumptions of a specific
ingest. The caller selects outputs from the root's validated step records. -/
def describe (v : DataVal) (p : Noema.Json.J) : Except String Noema.Json.J := do
  let .con t 0 [.lit (.str mn), .lit (.str version), .lit (.str digest), .lit (.bool isModule),
                imports, thms, terms, _, .lit (.bool commands)] := v | throw "invalid checked proof object"
  let .con _ 0 [.lit (.int size), .lit (.bytes data)] := terms | throw "invalid kernel export"
  unless [moduleTy,proofOnlyTy,matchedTy,logicTy].contains t && version == Lean.versionString do throw "invalid proof checker version"
  let some imps := (SourceSeq.unpack imports).bind (·.mapM Header.readImport)
    | throw "invalid checked imports"
  let some proofs := SourceSeq.unpack thms | throw "invalid theorem list"
  let name := Repo.param? p "name"
  let selected := Repo.param? p "module"
  let mut rows := #[]
  let mut bodies := #[]
  let mut logical := #[]
  let mut familyCount := 0
  let mut predicateCount := 0
  let mut helpers := 0
  let mut count := 0
  let mut agreements := 0
  for thm in proofs do
      let .con _ tag [.lit (.str n), .lit (.str statement), axioms, members] := thm | throw "invalid declaration"
      let some links := SourceSeq.unpack members | throw "invalid program members"
      if tag == 0 then count := count + 1
      if t == logicTy then
        if tag >= 3 then familyCount := familyCount + 1
        if tag == 1 then predicateCount := predicateCount + 1
        if tag == 2 then helpers := helpers + 1
      if !links.isEmpty then agreements := agreements + 1
      unless selected.all (· == mn) && (selected.isSome || name.isSome) do continue
      unless name.all (· == n) do continue
      let some deps := SourceSeq.unpack axioms | throw "invalid theorem assumptions"
      let used ← deps.mapM fun dep => do
        let .lit (.str ax) := dep | throw "invalid axiom"
        return Noema.Json.J.str ax
      let fields := [("name", Noema.Json.J.str n), ("type", .str statement), ("axioms", .arr used)]
      if tag == 0 then rows := rows.push (Noema.Json.J.obj fields)
      else if t == logicTy && tag >= 3 then
        let some label := logicKinds[tag]? | throw "invalid logical declaration"
        logical := logical.push (Noema.Json.J.obj (("kind", .str label) :: fields))
      else bodies := bodies.push (Noema.Json.J.obj (("executableAgreement", .bool (!links.isEmpty)) ::
        ("logicalPredicate", .bool (t == logicTy && tag == 1)) ::
        ("proofAuxiliary", .bool (t == proofOnlyTy || (t == logicTy && tag == 2))) ::
        ("inlinedMatcher", .bool (t == matchedTy && links.isEmpty)) :: fields))
  let mut records := []
  if let some (.num start) := p.get? "termsFrom" then
    if start < 0 then throw "negative kernel record index"
    unless selected.isSome do throw "select a module for kernel term records"
    if selected == some mn && start < size then records ← termPage data start.toNat
  return .obj [("module", .str mn), ("compiler", .str version), ("sourceLF", .str digest),
    ("termCount", .num size), ("terms", .arr records),
    ("isModule", .bool isModule), ("checked", .num count), ("matches", .arr rows.toList),
    ("checkedBodies", .num (proofs.length - count - familyCount)), ("definitions", .arr bodies.toList),
    ("logicalPredicates", .num predicateCount), ("logicalFamilyMembers", .num familyCount),
    ("logicalDeclarations", .arr logical.toList),
    ("proofAuxiliaries", .num (if t == proofOnlyTy then proofs.length - count else helpers)),
    ("inlinedMatchers", .num (if t == matchedTy then proofs.length - count - agreements else 0)),
    ("agreements", .num agreements), ("commandsCovered", .bool commands),
    ("imports", .arr (imps.map fun i => .obj [("module", .str i.module.toString),
      ("all", .bool i.importAll), ("exported", .bool i.isExported), ("meta", .bool i.isMeta)]))]

end LeanElab.Proof
