import LeanElab.Closure

/-! Lean proof and import records for a trusted compiler catalog (WG-6996).
The worker supplies the complete kernel term table of a theorem-only module.
Records describe what the Lean kernel checked. They confer no authority to
discharge a Noema contract or change a transaction's acceptance. -/
namespace LeanElab.Proof
open Noema Noema.Layer1 NoemaShell

def proofTy := "lean.proof.Theorem"
def moduleTy := "lean.proof.CheckedModule"
def termsTy := "lean.proof.KernelTerms"
private def receiptTy := "lean.proof.Source"

def types : List (ObjId × SemObject) :=
  [SourceSeq.object, (Header.importId, Header.importType),
   (proofTy, .type ⟨0, [⟨"Theorem", [.str, .str, SourceSeq.ty .str]⟩]⟩),
   (termsTy, .type ⟨0, [⟨"LeanExport", [.int, .bytes]⟩]⟩),
   (moduleTy, .type ⟨0, [⟨"CheckedModule", [.str, .str, .str, .bool,
      SourceSeq.ty (.adt Header.importId []), SourceSeq.ty (.adt proofTy []),
      .adt termsTy [], .str]⟩]⟩),
   (receiptTy, .type ⟨0, [⟨"Source", [.str, .str, .str, .str, .str]⟩]⟩)]

def receiptKey (path sha : String) := "lean.proof.source:" ++ sha ++ ":" ++ path

private def proofKey (v : DataVal) :=
  "lean.proof.checked:" ++ Hash.sha256HexBA (Fast.encodeDataBA v)

def allowed : List Lean.Name := [``propext,``Classical.choice,``Quot.sound]

private def check (digest : String) (m v : DataVal) : Except String (String × Nat) := do
  let .con t 0 [.lit (.str name), .lit (.str version), .lit (.str src), .lit (.bool _),
                imports, thms, terms, .lit (.str graph)] := v | throw "invalid proof record"
  let .con mt 0 [.lit (.str mn), deps, rows] := m | throw "invalid module graph"
  unless t == moduleTy && mt == Closure.modTy && version == Lean.versionString &&
      src == digest && name == mn && Hash.sha256HexBA (Fast.encodeDataBA m) == graph do
    throw "proof module, compiler, source or declaration graph mismatch"
  let some imps := (SourceSeq.unpack imports).bind (·.mapM Header.readImport)
    | throw "malformed checked imports"
  unless SourceSeq.unpack deps == some (imps.map (fun i => strD i.module.toString)) do
    throw "checked import order differs from compiler graph"
  let some proofs := SourceSeq.unpack thms | throw "invalid theorem list"
  let some decls := SourceSeq.unpack rows | throw "invalid declaration list"
  unless proofs.length == decls.length do throw "incomplete proof coverage"
  for proof in proofs, decl in decls do
    let .con ty 0 [.lit (.str n), .lit (.str statement), axioms] := proof | throw "invalid theorem"
    let .con row 2 [.lit (.str d), .lit (.bool false), _, .lit (.int body), _, _, _] := decl
      | throw "unchecked declaration in proof module"
    unless ty == proofTy && row == Closure.rowTy && body >= 0 && n == d && !statement.isEmpty do
      throw "theorem differs from compiled declaration"
    let some assumptions := SourceSeq.unpack axioms | throw "invalid assumption list"
    unless assumptions.all (fun a => allowed.any (fun ax => strD ax.toString == a)) do
      throw "unapproved theorem assumption"
  let .con table 0 [.lit (.int size), .lit (.bytes data)] := terms | throw "invalid proof term table"
  unless table == termsTy && size >= (proofs.length : Int) &&
      (size == 0) == proofs.isEmpty && (data.size == 0) == proofs.isEmpty do
    throw "proof term coverage mismatch"
  return (mn, proofs.length)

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
  discard <| check (Hash.sha256HexBA text.toUTF8) m v
  let .con _ 0 [_, _, _, .lit (.bool isModule), imports, _, _, _] := v | throw "missing proof header"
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
  let (mn, count) ← check digest m v
  let some (link, obj) := result.objects.find? (fun (id,_) => id.startsWith "lean.resolved:")
    | throw "missing compiler graph for checked module"
  let k := proofKey v
  let source := DataVal.con receiptTy 0 [strD path, strD sha, strD k, strD link, strD (Repo.contentHex obj)]
  let objects := result.objects ++ types ++ [(k, .value ⟨.adt moduleTy [], v⟩),
    (receiptKey path sha, .value ⟨.adt receiptTy [], source⟩)]
  let reason := if count == 0 then
      s!"{mn}: checked import order, visibility, meta and prelude modes. No local declarations"
    else
      s!"{mn}: checked imports and {count} Lean kernel proofs replayed over their imports. Statements, terms and assumptions recorded"
  return {objects, level := .meaning, reason}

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
                imports, thms, terms, _] := v | throw "invalid checked proof object"
  let .con _ 0 [.lit (.int size), .lit (.bytes data)] := terms | throw "invalid kernel export"
  unless t == moduleTy && version == Lean.versionString do throw "invalid proof checker version"
  let some imps := (SourceSeq.unpack imports).bind (·.mapM Header.readImport)
    | throw "invalid checked imports"
  let some proofs := SourceSeq.unpack thms | throw "invalid theorem list"
  let name := Repo.param? p "name"
  let selected := Repo.param? p "module"
  let mut rows := #[]
  if selected.all (· == mn) && (selected.isSome || name.isSome) then
    for thm in proofs do
      let .con _ 0 [.lit (.str n), .lit (.str statement), axioms] := thm | throw "invalid theorem"
      unless name.all (· == n) do continue
      let some deps := SourceSeq.unpack axioms | throw "invalid theorem assumptions"
      let used ← deps.mapM fun dep => do
        let .lit (.str ax) := dep | throw "invalid axiom"
        return Noema.Json.J.str ax
      rows := rows.push (Noema.Json.J.obj [("name", .str n), ("type", .str statement), ("axioms", .arr used)])
  let mut records := []
  if let some (.num start) := p.get? "termsFrom" then
    if start < 0 then throw "negative kernel record index"
    unless selected.isSome do throw "select a module for kernel term records"
    if selected == some mn && start < size then records ← termPage data start.toNat
  return .obj [("module", .str mn), ("compiler", .str version), ("sourceLF", .str digest),
    ("termCount", .num size), ("terms", .arr records),
    ("isModule", .bool isModule), ("checked", .num proofs.length), ("matches", .arr rows.toList),
    ("imports", .arr (imps.map fun i => .obj [("module", .str i.module.toString),
      ("all", .bool i.importAll), ("exported", .bool i.isExported), ("meta", .bool i.isMeta)]))]

end LeanElab.Proof
