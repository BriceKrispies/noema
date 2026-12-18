import Noema.Query.Impact
import Noema.Ingest.Steps
import NoemaDist.Datalog

/-! Expected relations of the query commands. Only a rule program can supply
a schema, including the empty export set of a helper file. Fixtures record
displayed columns. Escaped line breaks and literal backslashes are ambiguous
in this format, so the original database tuples cannot always be inferred. -/
namespace NoemaDist.DatalogFixture
open Noema Noema.Query Noema.Layer1 NoemaShell

private def columnTy := "datalog.fixture.Column"
private def headTy := "datalog.fixture.Head"
private def cellTy := "datalog.fixture.Cell"
private def rowTy := "datalog.fixture.Row"
private def tableTy := "datalog.fixture.Table"
private def bindingTy := "datalog.fixture.Binding"
private def companionTy := "datalog.fixture.Companion"
private def seq (ty : String) := SourceSeq.ty (.adt ty [])
private def types : List (ObjId × SemObject) :=
  let head := [.str, .int, seq columnTy]
  let row := [.int, seq cellTy, .bool, .bool]
  [SourceSeq.object,
   (columnTy, .type ⟨0, [⟨"Text", []⟩, ⟨"Natural", []⟩, ⟨"Node", []⟩]⟩),
   (headTy, .type ⟨0, [⟨"Edge", head⟩, ⟨"Unknown", head⟩, ⟨"Declared", head⟩, ⟨"Compare", head⟩]⟩),
   (cellTy, .type ⟨0, [⟨"Text", [.str]⟩, ⟨"Natural", [.int]⟩, ⟨"Node", [.str, SourceSeq.ty .int]⟩]⟩),
   (rowTy, .type ⟨0, [⟨"Located", row ++ [.str, .str, .int]⟩, ⟨"Comparison", row⟩]⟩),
   (tableTy, .type ⟨0, [⟨"Table", [seq headTy, seq rowTy]⟩]⟩),
   (bindingTy, .type ⟨0, [⟨"Binding", [.str, .str, .adt tableTy []]⟩]⟩),
   (companionTy, .type ⟨0, [⟨"RuleSource", [.str, .str]⟩]⟩)]

private def key (path sha : String) := "datalog.fixture:" ++ sha ++ ":" ++ path
private def rulePath (path : String) := (path.dropEnd ".expected".length).toString ++ ".dl"
private def companionKey (path : String) := "datalog.fixture.companion:" ++ rulePath path

/-- The query command prints paths relative to its rules directory. Use the
default directory when present, otherwise the repository root. -/
private def provenance (path : String) :=
  if path.startsWith "rules/" then (path.drop 6).toString else path

private inductive Kind where
  | edge | unknown | declared | compare
  deriving BEq

private structure Head where
  kind : Kind
  name : String
  line : Nat
  columns : List Relations.Col

private def columnTag : Relations.Col → Nat
  | .str => 0 | .nat => 1 | .node => 2

private def encodeHead (h : Head) : DataVal :=
  let tag := match h.kind with
    | .edge => 0 | .unknown => 1 | .declared => 2 | .compare => 3
  .con headTy tag [strD h.name, natD h.line,
    SourceSeq.pack (h.columns.toArray.map fun c => .con columnTy (columnTag c) [])]

private def decodeHead : DataVal → Option Head
  | .con _ tag [.lit (.str name), ln, cs] => do
    let kind ← match tag with
      | 0 => some Kind.edge | 1 => some .unknown | 2 => some .declared | 3 => some .compare | _ => none
    let columns ← (← SourceSeq.unpack cs).mapM fun
      | .con _ 0 [] => some Relations.Col.str
      | .con _ 1 [] => some .nat
      | .con _ 2 [] => some .node
      | _ => none
    let line ← natOf? ln
    guard (!name.isEmpty && name.all (fun c => c.isAlphanum || c == '_'))
    match kind with
    | .declared => guard (line > 0)
    | .compare => guard (line == 0 && !columns.isEmpty && columns.all (· == .str))
    | _ => guard (line > 0 && (columns == [.str] || columns == [.str, .str]))
    return ⟨kind, name, line, columns⟩
  | _ => none

/-- Project just the fixture grammar of the traced sibling. A lowering adds an
edge at its declaring head's rule line. Comparison rows carry no rule line. -/
private def schema (f : Derive.RuleFile) : Except String (Array Head) := do
  let mut heads := #[]
  if Impact.isCompare f.text then
    let cmp ← Impact.load [f]
    if cmp.rules.isEmpty || cmp.exports.isEmpty then throw "comparison has no exported rules"
    let header := Derive.header f.text
    unless header.schemas.isEmpty && header.lowers.isEmpty do throw "unsupported comparison declarations"
    for r in cmp.rules do r.check []
    Query.Datalog.checkConstructs cmp.rules
    discard <| Query.Datalog.strata cmp.rules
    for (name, _) in cmp.exports do
      let [arity] := ((cmp.rules.filter (·.head.pred == name)).map (·.head.args.length)).eraseDups
        | throw s!"missing or ambiguous comparison head {name}"
      if arity == 0 || name == "unknown" || name == "unknown_" then throw s!"unsupported comparison head {name}"
      heads := heads.push ⟨.compare, name, 0, List.replicate arity .str⟩
  else
    unless (← Query.Datalog.parse f.text).queries.isEmpty do throw "unexpected query in derivation rules"
    let [loaded] ← Derive.load [f] | throw "missing rule program"
    if loaded.rules.isEmpty then throw "empty derivation program"
    for r in loaded.rules do r.check (Derive.loweredRel :: Query.Datalog.reservedNames)
    Query.Datalog.checkConstructs loaded.rules
    discard <| Query.Datalog.strata loaded.rules
    let late := Derive.lateHeads loaded.rules
    if let some lw := loaded.lowers.find? (late.contains ·.rel) then
      throw s!"derive.lowered_cycle: {lw.rel} reads {Derive.loweredRel}"
    for r in loaded.rules do
      let name := r.head.pred
      if !loaded.exported name then continue
      if let some sp := loaded.schemas.find? (·.name == name) then
        heads := heads.push ⟨.declared, name, r.line, sp.cols.dropLast.map Prod.snd⟩
        for lw in loaded.lowers.filter (·.rel == name) do
          heads := heads.push ⟨.edge, lw.edge, r.line, [.str, .str]⟩
      else
        let unknown := name.startsWith "unknown_"
        if name == "unknown_" then throw "empty derivation reason"
        heads := heads.push ⟨if unknown then .unknown else .edge,
          if unknown then (name.drop 8).toString else name, r.line, List.replicate (r.head.args.length - 1) .str⟩
  let ids := heads.toList.map fun h => (h.kind, h.name, h.line)
  unless ids.eraseDups.length == ids.length do throw "ambiguous fixture head"
  return heads

private def decimal (s : String) : Option Nat := do
  let n ← s.toNat?
  guard (toString n == s)
  return n

private def cell (c : Relations.Col) (s : String) : Option DataVal := do
  match c with
  | .str => return .con cellTy 0 [strD s]
  | .nat => return .con cellTy 1 [natD (← decimal s)]
  | .node =>
    let [file, indices] := s.splitOn "#" | none
    guard (!file.isEmpty)
    let ns ← (indices.splitOn "/").mapM decimal
    return .con cellTy 2 [strD file, SourceSeq.pack (ns.toArray.map natD)]

private def showCell : DataVal → Option String
  | .con _ 0 [.lit (.str s)] => some s
  | .con _ 1 [n] => return toString (← natOf? n)
  | .con _ 2 [.lit (.str file), ns] => do
    let indices ← (← SourceSeq.unpack ns).mapM natOf?
    return file ++ "#" ++ "/".intercalate (indices.map toString)
  | _ => none

private def place (s : String) : Option (String × Nat) := do
  let pieces := s.splitOn ":"
  let file := ":".intercalate pieces.dropLast
  let line ← decimal (← pieces.getLast?)
  guard (!file.isEmpty && line > 0)
  return (file, line)

/-- Row references are indices into the exported heads. LF, CRLF and an
unterminated final row remain distinct. Order and repeats are significant. -/
private def readRow (heads : Array Head) (f : Derive.RuleFile) (text : String) (lf : Bool) :
    Except String DataVal := do
  let cr := lf && text.endsWith "\r"
  let line := if cr then (text.dropEnd 1).toString else text
  if line.contains '\r' || line.contains '\x00' then throw "invalid control character"
  let fields := line.splitOn "\t"
  let mut tail := []
  let mut values := []
  let mut index := none
  if heads[0]?.any (·.kind == .compare) then
    let rel :: cols := fields | throw "missing comparison head"
    if rel.startsWith "unknown_" then throw "comparison reason requires an unknown row"
    let (name, args) ← if rel == "unknown" then do
        let reason :: args := cols | throw "missing comparison reason"
        let pre := f.stem ++ "."
        unless reason.startsWith pre do throw "wrong comparison reason"
        pure ("unknown_" ++ (reason.drop pre.length).toString, args)
      else pure (rel, cols)
    index := heads.findIdx? (fun h => h.name == name && h.columns.length == args.length)
    values := args
  else
    let tag :: name :: rest := fields | throw "missing derivation head"
    let site :: how :: rev := rest.reverse | throw "missing provenance"
    let some (source, sl) := place site | throw "invalid site"
    let some (origin, ln) := place how | throw "invalid rule line"
    let rule := (origin.drop 5).toString
    unless origin.startsWith "rule:" && rule == provenance f.path do
      throw "wrong rule path"
    let kind ← match tag with
      | "derived" => pure Kind.edge
      | "derived_unknown" => pure .unknown
      | "derived_row" => pure .declared
      | _ => throw "unknown derivation kind"
    values := rev.reverse
    if kind == .unknown then
      unless values.getLast? == some (f.stem ++ "." ++ name) do throw "wrong derivation reason"
      values := values.dropLast
    index := heads.findIdx? (fun h => h.name == name && h.line == ln && h.kind == kind)
    tail := [strD rule, strD source, natD sl]
  let some i := index | throw "no matching exported rule or lowering"
  let some h := heads[i]? | throw "invalid head index"
  if (h.kind == .edge || h.kind == .unknown) && h.columns.length == 1 then
    unless values.getLast? == some "" do throw "expected empty target"
    values := values.dropLast
  unless h.columns.length == values.length do throw s!"wrong arity for {h.name}"
  let mut cells := #[]
  for kind in h.columns, value in values do
    let some v := cell kind value | throw s!"{h.name} column {cells.size + 1} requires {colName kind}"
    cells := cells.push v
  return .con rowTy (if tail.isEmpty then 1 else 0)
    ([natD i, SourceSeq.pack cells, .lit (.bool cr), .lit (.bool lf)] ++ tail)

private def readTable (path : String) (heads : Array Head) (bytes : ByteArray) : Except String DataVal := do
  let some text := String.fromUTF8? bytes | throw "non-UTF-8 fixture"
  let lines := text.splitOn "\n"
  let count := lines.length
  let mut rows := #[]
  for l in lines, i in [:count] do
    let lf := i + 1 < count
    if !lf && l.isEmpty then break
    let row ← (readRow heads ⟨rulePath path, ""⟩ l lf).mapError (s!"{path}:{i+1}: " ++ ·)
    rows := rows.push row
  return .con tableTy 0 [SourceSeq.pack (heads.map encodeHead), SourceSeq.pack rows]

private def showRow (heads : Array Head) (stem : String) (row : DataVal) : Option String := do
  let .con _ _ (idx :: cells :: .lit (.bool cr) :: .lit (.bool lf) :: tail) := row | none
  let h ← heads[← natOf? idx]?
  let args ← (← SourceSeq.unpack cells).mapM showCell
  let line ← match h.kind, tail with
    | .compare, [] => some (Impact.line h.name stem (args.map .str))
    | kind, [.lit (.str rule), .lit (.str file), sl] => do
      let how := "rule:" ++ rule ++ ":" ++ toString h.line
      let site := file ++ ":" ++ toString (← natOf? sl)
      let args := if kind != .declared && args.length == 1 then args ++ [""] else args
      let fields ← match kind with
        | .edge => some (["derived", h.name] ++ args)
        | .unknown => some (["derived_unknown", h.name] ++ args ++ [stem ++ "." ++ h.name])
        | .declared => some (["derived_row", h.name] ++ args)
        | .compare => none
      pure ("\t".intercalate (fields ++ [how, site]))
    | _, _ => none
  return line ++ (if cr then "\r" else "") ++ (if lf then "\n" else "")

private def printTable (path : String) (v : DataVal) : Except String (Array Head × ByteArray) := do
  let .con _ 0 [hs, rs] := v | throw "invalid fixture table"
  let some heads := (SourceSeq.unpack hs).bind (·.mapM decodeHead) | throw "invalid fixture schema"
  if heads.any (·.kind == .compare) && !heads.all (·.kind == .compare) then throw "mixed fixture grammars"
  let some rows := SourceSeq.unpack rs | throw "invalid fixture rows"
  let heads := heads.toArray
  let stem := (Derive.RuleFile.mk (rulePath path) "").stem
  let mut text := ""
  for row in rows do
    let some line := showRow heads stem row | throw "invalid fixture row"
    text := text ++ line
  return (heads, text.toUTF8)

/-- Re-reading the printed rows under the stored schema must recover the
whole value, including the typed positions, head indices and line endings. -/
def render (path : String) (v : DataVal) : Except String ByteArray := do
  unless DataVal.check (Snapshot.ofList types).toProgram (.adt tableTy []) v do throw "ill-typed fixture"
  let (heads, bytes) ← printTable path v
  let back ← readTable path heads bytes
  unless decide (back = v) do throw "fixture cells or layout do not survive printing"
  return bytes

def Recovers (path : String) (v : DataVal) (bytes : ByteArray) : Prop :=
  ValTy (Snapshot.ofList types).toProgram v.toValue (.adt tableTy []) ∧
  ∃ heads, printTable path v = .ok (heads, bytes) ∧ readTable path heads bytes = .ok v

theorem render_recovers (path : String) (v : DataVal) (bytes : ByteArray)
    (h : render path v = .ok bytes) : Recovers path v bytes := by
  unfold render at h
  have ht : DataVal.check (Snapshot.ofList types).toProgram (.adt tableTy []) v = true := by
    cases hc : DataVal.check (Snapshot.ofList types).toProgram (.adt tableTy []) v with
    | false => simp [hc, bind, Except.bind] at h
    | true => rfl
  refine ⟨DataVal.check_sound ht, ?_⟩
  simp only [ht, ↓reduceIte, bind, Except.bind, pure, Except.pure] at h
  cases hp : printTable path v with
  | error => simp [hp] at h
  | ok pair =>
    obtain ⟨heads, out⟩ := pair
    cases hr : readTable path heads out with
    | error => simp [hp, hr] at h
    | ok back =>
      simp [hp, hr] at h
      split at h <;> simp_all

private def claims (path : String) := extensionOf path == some "expected"

private def binding (path ruleSha : String) (v : DataVal) : SemObject :=
  .value ⟨.adt bindingTy [], .con bindingTy 0 [strD (rulePath path), strD ruleSha, v]⟩

/-- The traced source identity is a path and digest pair. The same program
may supply several fixture schemas, including identical empty results. -/
private def companion (path sha : String) : SemObject :=
  .value ⟨.adt companionTy [], .con companionTy 0 [strD (rulePath path), strD sha]⟩

private def read (path : String) (rules bytes : ByteArray) : Except String SourceElaboration := do
  let source ← Datalog.readSource rules
  let some program := String.fromUTF8? rules | throw "non-UTF-8 fixture schema"
  let heads ← schema ⟨rulePath path, program⟩
  let v ← readTable path heads bytes
  let ruleSha := Hash.sha256HexBA rules
  -- Ingest checks each reader's writer on its outputs alone. Include the
  -- companion's typed program, sharing the same objects with the .dl reader.
  return {
    objects := source.objects ++ types.filter (·.1 != SourceSeq.object.1) ++
      [(companionKey path, companion path ruleSha), (key path (Hash.sha256HexBA bytes), binding path ruleSha v)]
    level := .syntax
    reason := "Typed query fixture rows and source layout. Query results and site resolution unchecked" }

def elaborator : SourceElaborator where
  name := "datalog-fixture"
  claims
  read := fun inputs path bytes => do
    let rules ← inputs.bytes (rulePath path)
    return rules.bind (fun b => read path b bytes)
  writer := fun snap path sha => do
    guard (claims path)
    let obj ← snap.get? (key path sha)
    return do
      let .value ⟨.adt ty [], .con t 0 [.lit (.str file), .lit (.str digest), v]⟩ := obj
        | throw "invalid fixture binding"
      unless ty == bindingTy && t == bindingTy && file == rulePath path &&
          snap.get? (companionKey path) == some (companion path digest) do throw "wrong fixture companion"
      for (id, expected) in types do
        unless snap.get? id == some expected do throw s!"missing or changed fixture schema {id}"
      let some rules := Datalog.elaborator.writer snap file digest | throw "missing fixture program"
      let some program := String.fromUTF8? (← rules) | throw "invalid fixture program"
      let heads ← schema ⟨file, program⟩
      let .con _ 0 [hs, _] := v | throw "invalid fixture table"
      unless decide (hs = SourceSeq.pack (heads.map encodeHead)) do throw "fixture schema differs from program"
      let bytes ← render path v
      unless Hash.sha256HexBA bytes == sha do throw "fixture digest mismatch"
      return bytes

/-! Controls use the same reader and registered writer as repository ingest. -/
private def fixturePath := "rules/other/check.expected"

private def exact (program text : String) : Bool := Id.run do
  let bytes := text.toUTF8
  let .ok model := read fixturePath program.toUTF8 bytes | return false
  let .ok snap := Ingest.writerView (Snapshot.ofList []) (Snapshot.ofList model.objects)
    (model.objects.map fun (id, obj) => (id, some (Hash.contentIdOfBA obj).hex)) | return false
  let sha := Hash.sha256HexBA bytes
  let some (.ok out) := elaborator.writer snap fixturePath sha | return false
  return out == bytes && (elaborator.writer snap "other/different.expected" sha).isNone &&
    (elaborator.writer snap "other/check.dl" sha).isNone

private def exampleRules := "% exports: fact_a, unknown_x, wide
% schema: wide(N: nat, V: node, S: node)
% lower: wide(N, V, S) -> reads V N
fact_a(X, S) :- literal(S, X).
unknown_x(X, Y, S) :- helper(X, Y, S).
wide(2, V, S) :- helper(X, V, S).
"

private def wide := "derived_row\twide\t2\ts.ts#5/0\trule:other/check.dl:6\ts.ts:10"
private def edge := "derived\tfact_a\tα\t\trule:other/check.dl:4\ts.ts:1"
private def impact := "% compare: base head\n% exports: added, unknown_miss
added(X) :- head_x(X), !base_x(X).
unknown_miss(X, Y) :- base_x(X), head_x(Y)."

#guard exact exampleRules (edge ++ "\r\n" ++ edge ++ "\n" ++
  "derived_unknown\tx\tα\tb\tcheck.x\trule:other/check.dl:5\ts.ts:4\n" ++
  "derived\treads\ts.ts#5/0\t2\trule:other/check.dl:6\ts.ts:10\n" ++ wide)
#guard exact impact "added\tb\nunknown\tcheck.miss\ta\tb\n"
#guard exact "% exports: total\n% schema: total(N: nat, S: node)\ntotal(N, S) :- parent(S), N = count X : child(S, X)."
  "derived_row\ttotal\t3\trule:other/check.dl:3\ts.ts:7\n"
#guard exact "helper(1)." "" && exact exampleRules "" && !exact "" "" && !exact "helper(X)." ""
#guard !exact "helper(1). ? helper(X)." "" && !exact "helper(01)." "" &&
  !exact "p(X) :- e(X, _). p(R) :- p(X), concat(X, \"z\", R)." "" &&
  !exact "% compare: base head\nhelper(1)." "" &&
  !exact "% exports: foo\nfoo(1, 2). foo(1, 2, 3)." "" &&
  !exact "% exports: unknown_\nunknown_(1, 2)." "" &&
  !exact "% exports: p\n% schema: p(A: str, S: node)\n% lower: p(A, S) -> reads A A\np(A, S) :- lowered(_, A, _, S)." ""
#guard (read fixturePath impact.toUTF8 "unknown_miss\ta\tb".toUTF8).toOption.isNone &&
  (read fixturePath exampleRules.toUTF8 (wide.replace "other/check.dl" "check.dl").toUTF8).toOption.isNone
#guard !exact impact edge && !exact exampleRules "added\tb" && !exact exampleRules "\n" &&
  !exact exampleRules (wide.replace "\t2\t" "\tNaN\t") && !exact exampleRules (wide.replace "#5" "#x") &&
  !exact exampleRules (wide.replace "check.dl" "other.dl") && !exact exampleRules (wide.replace ":6" ":4") &&
  !exact exampleRules (edge.replace "\t\t" "\textra\t") && !exact impact "added\ta\tb"

-- Changing a typed natural changes its column. The old digest can no longer
-- identify the result, and an injected separator cannot survive re-reading.
#guard (Id.run do
  let .ok heads := schema ⟨rulePath fixturePath, exampleRules⟩ | return false
  let .ok (.con t k [hs, rs]) := readTable fixturePath heads wide.toUTF8 | return false
  let some [.con rt tag (idx :: cells :: tail)] := SourceSeq.unpack rs | return false
  let some (_ :: rest) := SourceSeq.unpack cells | return false
  let edit (x : DataVal) := DataVal.con t k [hs, SourceSeq.pack #[
    .con rt tag (idx :: SourceSeq.pack (x :: rest).toArray :: tail)]]
  let changed := edit (.con cellTy 1 [natD 7])
  let sha := Hash.sha256HexBA wide.toUTF8
  let .ok model := read fixturePath exampleRules.toUTF8 wide.toUTF8 | return false
  let obj := binding fixturePath (Hash.sha256HexBA exampleRules.toUTF8) changed
  let snap := (Snapshot.ofList model.objects).insert (key fixturePath sha) obj
  let some (.error _) := elaborator.writer snap fixturePath sha | return false
  let .ok bytes := render fixturePath changed | return false
  return bytes == (wide.replace "\t2\t" "\t7\t").toUTF8 &&
    (render fixturePath (edit (.con cellTy 0 [strD "2\t3"]))).toOption.isNone)

-- Empty bytes do not authenticate the schema. Check the companion path,
-- program digest and all heads, even when there are no referenced rows.
#guard (Id.run do
  let empty := "".toUTF8
  let .ok a := read fixturePath exampleRules.toUTF8 empty | return false
  let .ok b := read fixturePath "helper(1).".toUTF8 empty | return false
  let sha := Hash.sha256HexBA empty
  let ruleSha := Hash.sha256HexBA exampleRules.toUTF8
  let id := key fixturePath sha
  let snap := Snapshot.ofList a.objects
  let some obj := snap.get? id | return false
  let .ok noHeads := readTable fixturePath #[] empty | return false
  let rejects := fun s => match elaborator.writer s fixturePath sha with
    | some (.error _) => true | _ => false
  let other := "rules/else/check.expected"
  let some (.error _) := elaborator.writer (snap.insert (key other sha) obj) other sha | return false
  return rejects (snap.insert id (binding fixturePath ruleSha noHeads)) &&
    rejects ((Snapshot.ofList b.objects).insert id obj) &&
    rejects (snap.erase ("datalog.program:" ++ ruleSha)) &&
    rejects (snap.insert (companionKey fixturePath) (companion other ruleSha)) &&
    rejects (snap.insert (companionKey fixturePath) (.value ⟨.str, strD ruleSha⟩)) &&
    rejects (snap.insert (companionKey fixturePath) (companion fixturePath (Hash.sha256HexBA "helper(1).".toUTF8))))

end NoemaDist.DatalogFixture
