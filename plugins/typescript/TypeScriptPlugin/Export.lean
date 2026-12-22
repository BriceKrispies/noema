import Std.Data.HashSet.Basic

/-!
# The TypeScript checker export, `TSX1` (WG-6541)

The tsc the repository declares (else the pinned 5.0.2; `plugins/typescript/TOOLCHAIN.md`), run under node by
`plugins/typescript/export/tsexport.cjs` in the sandbox, writes the checked
program of one tsconfig as text, one record per line, in a fixed section order:

| line | fields | holds |
|---|---|---|
| `TSX1` | | the format |
| `TOOL typescript <u16>` | | the compiler version |
| `TOOLCHAIN <u16 source> <integrity> <u16 tarball>` | | only for a compiler the repository declares (WG-6726, `plugins/typescript/TOOLCHAIN.md`): where it is declared, the package's sha512 integrity and the registry tarball it came from |
| `HOST node <u16>` | | the node version that ran the exporter |
| `PROGRAM <u16 tsconfig> <rank> <ranks>` | | only in an export of a plan (WG-6725, WG-6733, `plugins/typescript/TOOLCHAIN.md`): the configuration, relative to the project's directory, that checked and accepted every file of the export, and its place in its tie group |
| `OPTIONS <u16>` | | the options that decide the meaning (no paths), as JSON |
| `TYPEFLAGS <masks>` | | single-bit masks in stable semantic order, preserving the compiler's raw TYPE rows |
| `FILE <i> <u16 path> <sha256> <bytes>` | | one line per source file, sorted by path, with the bytes' digest |
| `TYPE <i> <u16 text> <flags>` | | a checker type, interned in first-occurrence order (a claim: TypeScript's types are unsound and erased) |
| `SYM <i> <u16 name> <flags> <declFile> <declPos>` | | a checker symbol, interned in first-occurrence order |
| `ORIGIN <sym> <u16 origin>` | | right after the `SYM` of a symbol declared outside the project's files (`declFile` 0): its declaration file, `lib/<name>` (a default library file), `pkg/<path under node_modules>` or `file/<name>` (WG-6643) |
| `NODE <file> <id> <parent> <kind> <start> <end> <line> <col> <flags> <sym> <type>` | | a node of the checked AST, pre-order, ids from 1, parent 0 at the root |
| `TEXT <id> <u16 value> <u16 raw>` | | the value and source text of a literal node (string, numeric, no-substitution template, and the head, middle and tail of a template) |
| `INTRINSIC <file> <contract>` | | runtime implementation the host must witness before entry evaluation |
| `DECGUARD <class id> <refusal>` | | a legacy decorator helper whose implementation or global bindings are outside the inline helper model |
| `METADATA <id> <key> <values>` | | a compiler-injected decorator helper on a class or member, in node and evaluation order. Values are comma-separated builtin constructors, `class:<declaration id>`, `undefined`, or `?` for an unsupported emitted expression. `-` is the empty parameter array. |
| `REQUESTS <count>` | | optional complete map of source-level static requests after TypeScript erasure |
| `REQUEST <id> <kept or erased>` | | whether a top-level import or re-export still requests its module at runtime |
| `IMPORT <file> <id> <u16 spec> <target>` | | a module reference: `F<file>` (a project file), `X<u16 name>` (an external package), `E<u16 base name>` (a library file), `U<u16 spec>` (unresolved) or `-` |
| `DIAG <file> <code> <pos> <category> <u16 message>` | | a diagnostic the checker reports on an exported file or the program; a file with errors is refused by name and left out (WG-6725: `<export>.refused.tsv`) |
| `END` | | the last line |

Fields are separated by one space. A number is decimal with no sign and no leading zero. A `u16` field is the JavaScript
string as UTF-16 code units, four lowercase hex digits per unit, so lone surrogates survive. A word has no space. Start and
end are UTF-16 offsets in the source file; line and column are 1-based.

`decode` accepts only the canonical text: the sections come in the order above, every field is in its canonical form, and
`encode (decode s) = s` for every text it accepts. `Doc.check` then validates the references (file, type and symbol
indices, node parents, literal and import records) so that a decoded export is a well-formed program, not only bytes.
-/
namespace TypeScriptPlugin.Export

/-- A JavaScript string: UTF-16 code units, lone surrogates included. -/
abbrev JsStr := Array UInt16

/-- One field of a record. -/
inductive Field where
  | n (v : Nat)
  | w (s : String)
  | h (u : JsStr)
  deriving BEq, Repr

/-- One record: its tag and its fields in order. -/
structure Line where
  tag : String
  fields : List Field
  deriving BEq, Repr

/-- The field kinds of each tag; `none` for a tag the format does not have. -/
inductive K where
  | n | w | h
  deriving BEq

def schema : String → Option (List K)
  | "TOOL" => some [.w, .h]
  | "TOOLCHAIN" => some [.h, .w, .h]
  | "HOST" => some [.w, .h]
  | "PROGRAM" => some [.h, .n, .n]
  | "OPTIONS" => some [.h]
  | "TYPEFLAGS" => some [.w]
  | "FILE" => some [.n, .h, .w, .n]
  | "TYPE" => some [.n, .h, .n]
  | "SYM" => some [.n, .h, .n, .n, .n]
  | "ORIGIN" => some [.n, .h]
  | "NODE" => some [.n, .n, .n, .w, .n, .n, .n, .n, .n, .n, .n]
  | "TEXT" => some [.n, .h, .h]
  | "INTRINSIC" | "DECGUARD" => some [.n, .w]
  | "METADATA" => some [.n, .w, .w]
  | "REQUESTS" => some [.n]
  | "REQUEST" => some [.n, .w]
  | "IMPORT" => some [.n, .n, .h, .w]
  | "DIAG" => some [.n, .n, .n, .n, .h]
  | _ => none

/-- The section a tag belongs to; the sections must come in this order. -/
def phase : String → Option Nat
  | "TOOL" | "TOOLCHAIN" | "HOST" | "PROGRAM" | "OPTIONS" | "TYPEFLAGS" => some 0
  | "FILE" => some 1
  | "TYPE" => some 2
  | "SYM" | "ORIGIN" => some 3
  | "NODE" | "TEXT" => some 4
  | "INTRINSIC" | "DECGUARD" => some 5
  | "METADATA" => some 6
  | "REQUESTS" => some 7
  | "REQUEST" => some 8
  | "IMPORT" => some 9
  | "DIAG" => some 10
  | _ => none

/-! ## Canonical printing -/

def hexDigit (d : Nat) : Char :=
  if d < 10 then Char.ofNat (48 + d) else Char.ofNat (87 + d)

def hex4 (u : UInt16) : String :=
  let v := u.toNat
  String.ofList [hexDigit (v / 4096 % 16), hexDigit (v / 256 % 16), hexDigit (v / 16 % 16), hexDigit (v % 16)]

def printU16 (s : JsStr) : String :=
  s.foldl (fun acc u => acc ++ hex4 u) ""

def printField : Field → String
  | .n v => toString v
  | .w s => s
  | .h u => printU16 u

def Line.print (l : Line) : String :=
  " ".intercalate (l.tag :: l.fields.map printField)

/-! ## Canonical parsing -/

def unhex (c : Char) : Option Nat :=
  if 48 ≤ c.toNat ∧ c.toNat ≤ 57 then some (c.toNat - 48)
  else if 97 ≤ c.toNat ∧ c.toNat ≤ 102 then some (c.toNat - 87)
  else none

def hex4Val : List Char → Option Nat
  | [a, b, c, d] => do
    let x ← unhex a
    let y ← unhex b
    let z ← unhex c
    let w ← unhex d
    pure (x * 4096 + y * 256 + z * 16 + w)
  | _ => none

def unitsOf : List Char → Option (List UInt16)
  | [] => some []
  | a :: b :: c :: d :: rest => do
    let v ← hex4Val [a, b, c, d]
    let r ← unitsOf rest
    pure (UInt16.ofNat v :: r)
  | _ => none

def parseU16 (s : String) : Option JsStr := do
  let us ← unitsOf s.toList
  pure us.toArray

def parseNat (s : String) : Option Nat :=
  if s.isEmpty then none
  else if !s.all Char.isDigit then none
  else if s.length > 1 && s.front == '0' then none
  else s.toNat?

def parseWord (s : String) : Option String :=
  if s.isEmpty then none
  else if s.any Char.isWhitespace then none
  else some s

def parseField : K → String → Option Field
  | .n, s => (parseNat s).map Field.n
  | .w, s => (parseWord s).map Field.w
  | .h, s => (parseU16 s).map Field.h

/-- The fields of a record with their schema; the count must match exactly. -/
def parseFields : List K → List String → Option (List Field)
  | [], [] => some []
  | k :: ks, s :: ss => do
    let f ← parseField k s
    let r ← parseFields ks ss
    pure (f :: r)
  | _, _ => none

/-- Runtime expressions selected by TypeScript's legacy decorator transform.
In particular, an erased source type is not a constructor identity. -/
inductive MetadataValue where
  | builtin (name : String)
  | classRef (node : Nat)
  | undef
  | unsupported
  deriving BEq, Repr

structure MetadataRec where
  key : String
  values : List MetadataValue
  deriving BEq, Repr

private def metadataValue? (s : String) : Option MetadataValue := do
  if s == "?" then return .unsupported
  if s == "undefined" then return .undef
  if s.startsWith "class:" then
    let id ← parseNat (s.drop 6).toString
    guard (id > 0)
    return .classRef id
  guard (["Object", "Function", "Array", "String", "Number", "Boolean", "Symbol", "BigInt",
    "Promise", "Date", "RegExp", "Map", "Set", "WeakMap", "WeakSet", "Error"].contains s)
  return .builtin s

def metadataOf? : Line → Option (Nat × MetadataRec)
  | ⟨"METADATA", [.n id, .w key, .w raw]⟩ => do
    guard (id > 0 && ["design:type", "design:paramtypes", "design:returntype"].contains key)
    let values ← if raw == "-" then pure [] else (raw.splitOn ",").mapM metadataValue?
    guard (key == "design:paramtypes" || values.length == 1)
    return (id, ⟨key, values⟩)
  | _ => none

def intrinsicOf? : Line → Option (Nat × String)
  | ⟨"INTRINSIC", [.n file, .w contract]⟩ => do
    guard (file != 0 && contract == "tslib.legacy.v1")
    return (file, contract)
  | _ => none

def decoratorGuardOf? : Line → Option (Nat × String)
  | ⟨"DECGUARD", [.n id, .w reason]⟩ => do
    guard (id > 0 && ["js.refused.decorator-helper-options", "js.refused.decorator-helper-shadowed"].contains reason)
    return (id, reason)
  | _ => none

def typeMasks? : Line → Option (List Nat)
  | ⟨"TYPEFLAGS", [.w raw]⟩ => do
    let masks ← (raw.splitOn ",").mapM parseNat
    guard (masks.length == 29 && masks.eraseDups.length == 29)
    guard (masks.all fun m => m > 0 && m ≤ 1073741824 && m &&& (m - 1) == 0)
    return masks
  | _ => none

def requestOf? : Line → Option (Nat × Bool)
  | ⟨"REQUEST", [.n id, .w "kept"]⟩ => some (id, true)
  | ⟨"REQUEST", [.n id, .w "erased"]⟩ => some (id, false)
  | _ => none

def parseLine (s : String) : Option Line :=
  match s.splitOn " " with
  | tag :: rest => do
    let ks ← schema tag
    let fs ← parseFields ks rest
    let row : Line := ⟨tag, fs⟩
    if tag == "TYPEFLAGS" then guard (typeMasks? row).isSome
    if tag == "INTRINSIC" then guard (intrinsicOf? row).isSome
    if tag == "DECGUARD" then guard (decoratorGuardOf? row).isSome
    if tag == "METADATA" then guard (metadataOf? row).isSome
    if tag == "REQUEST" then guard (requestOf? row).isSome
    pure row
  | [] => none

/-! ## The document -/

/-- The export as its records, in file order. The section order is checked by `decode`. -/
structure Doc where
  lines : List Line
  deriving BEq

def header : String := "TSX1"

def Doc.encode (d : Doc) : String :=
  String.join ((header :: d.lines.map Line.print ++ ["END"]).map (· ++ "\n"))

/-- Decode the canonical text, or say why it is not one. -/
def decode (text : String) : Except String Doc := do
  let raw := text.splitOn "\n"
  let ls := match raw.getLast? with
    | some "" => raw.dropLast
    | _ => raw
  match ls with
  | [] => throw "empty export"
  | h :: body =>
    if h != header then throw s!"not a TSX1 export (first line {h})"
    let rec go (prev : Nat) (acc : List Line) : List String → Except String (List Line)
      | [] => throw "no END line"
      | ["END"] => pure acc.reverse
      | "END" :: _ => throw "text after END"
      | s :: rest => do
        match parseLine s with
        | none => throw s!"bad record: {s.take 60}"
        | some l =>
          match phase l.tag with
          | none => throw s!"unknown record {l.tag}"
          | some p =>
            if p < prev then throw s!"record {l.tag} out of section order"
            go p (l :: acc) rest
    let lines ← go 0 [] body
    let d : Doc := ⟨lines⟩
    let headerRows := lines.takeWhile fun l => phase l.tag == some 0
    if (headerRows.filter (·.tag == "TYPEFLAGS")).length > 1 then throw "duplicate TYPEFLAGS"
    -- the canonical text must print back to the input: nothing else in the text is allowed
    if d.encode != text then throw "not canonical: printing does not reproduce the text"
    pure d

/-! ## Typed views -/

structure FileRec where
  idx : Nat
  path : JsStr
  sha256 : String
  bytes : Nat
  deriving Repr

structure TypeRec where
  idx : Nat
  text : JsStr
  flags : Nat
  deriving Repr

structure SymRec where
  idx : Nat
  name : JsStr
  flags : Nat
  declFile : Nat
  declPos : Nat
  deriving Repr

structure NodeRec where
  file : Nat
  id : Nat
  parent : Nat
  kind : String
  start : Nat
  stop : Nat
  line : Nat
  col : Nat
  flags : Nat
  sym : Nat
  ty : Nat
  deriving Repr, BEq

structure ImportRec where
  file : Nat
  node : Nat
  spec : JsStr
  target : String
  deriving Repr

structure DiagRec where
  file : Nat
  code : Nat
  pos : Nat
  category : Nat
  message : JsStr
  deriving Repr

def fileOf? : Line → Option FileRec
  | ⟨"FILE", [.n i, .h p, .w s, .n b]⟩ => some ⟨i, p, s, b⟩
  | _ => none

def typeOf? : Line → Option TypeRec
  | ⟨"TYPE", [.n i, .h t, .n f]⟩ => some ⟨i, t, f⟩
  | _ => none

def symOf? : Line → Option SymRec
  | ⟨"SYM", [.n i, .h nm, .n f, .n df, .n dp]⟩ => some ⟨i, nm, f, df, dp⟩
  | _ => none

def nodeOf? : Line → Option NodeRec
  | ⟨"NODE", [.n fi, .n id, .n pa, .w k, .n st, .n en, .n ln, .n co, .n fl, .n sy, .n ty]⟩ =>
    some ⟨fi, id, pa, k, st, en, ln, co, fl, sy, ty⟩
  | _ => none

/-- An `ORIGIN` record: the symbol and its declaration file. -/
def originOf? : Line → Option (Nat × JsStr)
  | ⟨"ORIGIN", [.n i, .h o]⟩ => some (i, o)
  | _ => none

def importOf? : Line → Option ImportRec
  | ⟨"IMPORT", [.n fi, .n nd, .h sp, .w tg]⟩ => some ⟨fi, nd, sp, tg⟩
  | _ => none

def diagOf? : Line → Option DiagRec
  | ⟨"DIAG", [.n fi, .n co, .n po, .n ca, .h me]⟩ => some ⟨fi, co, po, ca, me⟩
  | _ => none

/-- The value of a `TEXT` record: the value and the raw source text of a literal node. -/
def textOf? : Line → Option (Nat × JsStr × JsStr)
  | ⟨"TEXT", [.n id, .h v, .h r]⟩ => some (id, v, r)
  | _ => none

def Doc.files (d : Doc) : List FileRec := d.lines.filterMap fileOf?
def Doc.types (d : Doc) : List TypeRec := d.lines.filterMap typeOf?
def Doc.syms (d : Doc) : List SymRec := d.lines.filterMap symOf?
def Doc.nodes (d : Doc) : List NodeRec := d.lines.filterMap nodeOf?
def Doc.imports (d : Doc) : List ImportRec := d.lines.filterMap importOf?
def Doc.requests (d : Doc) : List (Nat × Bool) := d.lines.filterMap requestOf?
def Doc.origins (d : Doc) : List (Nat × JsStr) := d.lines.filterMap originOf?
def Doc.diags (d : Doc) : List DiagRec := d.lines.filterMap diagOf?
def Doc.texts (d : Doc) : List (Nat × JsStr × JsStr) := d.lines.filterMap textOf?
def Doc.metadata (d : Doc) : List (Nat × MetadataRec) := d.lines.filterMap metadataOf?
def Doc.intrinsics (d : Doc) : List (Nat × String) := d.lines.filterMap intrinsicOf?

def Doc.decoratorGuards (d : Doc) : List (Nat × String) := d.lines.filterMap decoratorGuardOf?

/-! ## Checks -/

def isHex64 (s : String) : Bool :=
  s.length == 64 && s.all (fun (c : Char) => (unhex c).isSome)

private def metadataKeys : String → List String
  | "ClassDeclaration" | "ClassExpression" => ["design:paramtypes"]
  | "PropertyDeclaration" => ["design:type"]
  | "GetAccessor" | "SetAccessor" => ["design:type", "design:paramtypes"]
  | "MethodDeclaration" => ["design:type", "design:paramtypes", "design:returntype"]
  | _ => []

/-- A helper group belongs to one declaration, in the compiler's order. Reject
duplicate, truncated and reordered groups, as well as references that could
not denote an already visible class of this file. -/
private def checkMetadata (ns : List NodeRec) (guards : List (Nat × String))
    (rows : List (Nat × MetadataRec)) : List String := Id.run do
  if rows.isEmpty && guards.isEmpty then return []
  let nodes := ns.toArray
  let mut prior := 0
  for (id, _) in guards do
    let some cls := nodes[id - 1]? | return [s!"DECGUARD for unknown node {id}"]
    unless id > prior && (cls.kind == "ClassDeclaration" || cls.kind == "ClassExpression") do
      return [s!"DECGUARD unordered or invalid class {id}"]
    prior := id
  let mut last := 0
  let mut pending : List String := []
  for (id, r) in rows do
    let some owner := nodes[id - 1]? | return [s!"METADATA for unknown node {id}"]
    if id != last then
      unless id > last && pending.isEmpty do return [s!"METADATA out of order or incomplete at {id}"]
      last := id
      pending := metadataKeys owner.kind
    unless pending.head? == some r.key do return [s!"METADATA unexpected {r.key} at {id}"]
    pending := pending.drop 1
    for v in r.values do
      if let .classRef target := v then
        let some cls := nodes[target - 1]? | return [s!"METADATA unknown class {target} at {id}"]
        unless cls.kind == "ClassDeclaration" && cls.file == owner.file && target ≤ id do
          return [s!"METADATA invalid class {target} at {id}"]
  if !pending.isEmpty then return [s!"METADATA incomplete at {last}"]
  return []

/-- Runtime requests join to the original static declarations in source order.
Dynamic imports and nested ambient declarations never participate. A legacy
document without the section keeps its syntax-based module graph. -/
private def checkRequests (d : Doc) (ns : List NodeRec) (imports : List ImportRec) : List String := Id.run do
  let counts := d.lines.filterMap fun l => match l with
    | ⟨"REQUESTS", [.n n]⟩ => some n
    | _ => none
  let rows := d.requests
  if counts.isEmpty && rows.isEmpty then return []
  unless counts == [rows.length] && !rows.isEmpty do return ["REQUESTS invalid section length"]
  let nodes := ns.toArray
  -- Validate against the tree as well as IMPORT. Removing both an import
  -- row and its request must not erase a side effect from a checked graph.
  let sourceRequests := ns.foldl (fun (ids : Std.HashSet Nat) n => Id.run do
    if n.kind != "StringLiteral" then return ids
    let some decl := nodes[n.parent - 1]? | return ids
    if (decl.kind == "ImportDeclaration" || decl.kind == "ExportDeclaration") &&
        (nodes[decl.parent - 1]?).any (·.kind == "SourceFile") then return ids.insert decl.id
    return ids) {}
  let mut missing := sourceRequests
  let mut pending := rows
  let mut prior := 0
  for im in imports do
    let some owner := nodes[im.node - 1]? | return [s!"REQUEST missing owner {im.node}"]
    unless owner.id == im.node && owner.file == im.file do return [s!"REQUEST invalid owner {im.node}"]
    if owner.kind == "ImportDeclaration" || owner.kind == "ExportDeclaration" then
      if (nodes[owner.parent - 1]?).any (·.kind == "SourceFile") then
        unless prior < im.node && pending.head?.map Prod.fst == some im.node do
          return [s!"REQUEST missing or unordered at {im.node}"]
        prior := im.node
        missing := missing.erase im.node
        pending := pending.drop 1
  if !missing.isEmpty then return ["REQUEST missing static declaration"]
  if !pending.isEmpty then return ["REQUEST without a corresponding static import or re-export"]
  return []

/-- Every reference of the export resolves, and the indices are the record positions. The empty list is a
well-formed export. -/
def Doc.check (d : Doc) : List String := Id.run do
  let mut errs : List String := []
  let fs := d.files
  let ts := d.types
  let ss := d.syms
  let ns := d.nodes
  let nFiles := fs.length
  for (f, i) in fs.zip (List.range fs.length) do
    if f.idx != i + 1 then errs := errs ++ [s!"FILE index {f.idx} at position {i + 1}"]
    if !isHex64 f.sha256 then errs := errs ++ [s!"FILE {f.idx}: digest is not 64 lowercase hex digits"]
  for (t, i) in ts.zip (List.range ts.length) do
    if t.idx != i + 1 then errs := errs ++ [s!"TYPE index {t.idx} at position {i + 1}"]
  for (s, i) in ss.zip (List.range ss.length) do
    if s.idx != i + 1 then errs := errs ++ [s!"SYM index {s.idx} at position {i + 1}"]
    if s.declFile > nFiles then errs := errs ++ [s!"SYM {s.idx}: declaration file {s.declFile} unknown"]
  for (n, i) in ns.zip (List.range ns.length) do
    if n.id != i + 1 then errs := errs ++ [s!"NODE id {n.id} at position {i + 1}"]
    if n.parent ≥ n.id then errs := errs ++ [s!"NODE {n.id}: parent {n.parent} does not precede it"]
    if n.parent == 0 && n.kind != "SourceFile" then errs := errs ++ [s!"NODE {n.id}: {n.kind} has no parent"]
    if n.file == 0 || n.file > nFiles then errs := errs ++ [s!"NODE {n.id}: file {n.file} unknown"]
    if n.sym > ss.length then errs := errs ++ [s!"NODE {n.id}: symbol {n.sym} unknown"]
    if n.ty > ts.length then errs := errs ++ [s!"NODE {n.id}: type {n.ty} unknown"]
    if n.start > n.stop then errs := errs ++ [s!"NODE {n.id}: start after end"]
  let mut prevFile := 0
  for (file, _) in d.intrinsics do
    if file ≤ prevFile || file > nFiles then errs := errs ++ [s!"INTRINSIC invalid file order or reference {file}"]
    prevFile := file
  for (i, _) in d.origins do
    match ss[i - 1]? with
    | some s => if i == 0 || s.declFile != 0 then errs := errs ++ [s!"ORIGIN for symbol {i} declared in the project"]
    | none => errs := errs ++ [s!"ORIGIN for unknown symbol {i}"]
  for (id, _, _) in d.texts do
    if id == 0 || id > ns.length then errs := errs ++ [s!"TEXT for unknown node {id}"]
  let imports := d.imports
  for im in imports do
    if im.node == 0 || im.node > ns.length then errs := errs ++ [s!"IMPORT for unknown node {im.node}"]
    if im.file == 0 || im.file > nFiles then errs := errs ++ [s!"IMPORT in unknown file {im.file}"]
    if im.target.startsWith "F" then
      let target := parseNat (im.target.drop 1).toString
      unless target.any (fun f => f > 0 && f ≤ nFiles) do
        errs := errs ++ [s!"IMPORT invalid file target {im.target}"]
  for dg in d.diags do
    if dg.file > nFiles then errs := errs ++ [s!"DIAG in unknown file {dg.file}"]
  pure (errs ++ checkRequests d ns imports ++ checkMetadata ns d.decoratorGuards d.metadata)

-- The wire format must distinguish an explicit empty parameter array,
-- a missing helper, an unsupported expression and the emitted void 0.
private def checkMetadataEncoding : Bool := Id.run do
  let headerRows := "TSX1\nFILE 1 0061 " ++ String.ofList (List.replicate 64 '0') ++ " 1\n" ++
    "NODE 1 1 0 SourceFile 0 1 1 1 0 0 0\nNODE 1 2 1 ClassDeclaration 0 1 1 1 0 0 0\n" ++
    "NODE 1 3 2 MethodDeclaration 0 1 1 1 0 0 0\n"
  let helpers := "METADATA 2 design:paramtypes -\nMETADATA 3 design:type Function\n" ++
    "METADATA 3 design:paramtypes class:2,?,String\nMETADATA 3 design:returntype undefined\n"
  let guardRow := "DECGUARD 2 js.refused.decorator-helper-options\n"
  let text := headerRows ++ guardRow ++ helpers ++ "END\n"
  let .ok d := decode text | return false
  unless d.encode == text && d.check.isEmpty &&
      d.decoratorGuards == [(2, "js.refused.decorator-helper-options")] && d.metadata == [
      (2, ⟨"design:paramtypes", []⟩), (3, ⟨"design:type", [.builtin "Function"]⟩),
      (3, ⟨"design:paramtypes", [.classRef 2, .unsupported, .builtin "String"]⟩),
      (3, ⟨"design:returntype", [.undef]⟩)] do return false
  for bad in [guardRow ++ guardRow, "DECGUARD 3 js.refused.decorator-helper-options\n", helpers ++ guardRow,
              "METADATA 2 design:paramtypes class:02\n", "METADATA 2 design:paramtypes class:1\n",
              "METADATA 3 design:type Function\n", helpers ++ helpers,
              "METADATA 2 design:paramtypes ArbitraryIdentifier\n"] do
    if let .ok invalid := decode (headerRows ++ bad ++ "END\n") then
      if invalid.check.isEmpty then return false
  return true

#guard checkMetadataEncoding

private def checkTypeMasks : Bool := Id.run do
  let tailMasks := (List.range 28).map fun i => toString ((1 : Nat) <<< (i + 1))
  let line := fun s => "TYPEFLAGS " ++ String.intercalate "," (s :: tailMasks) ++ "\n"
  let good := line "1"
  let text := "TSX1\n" ++ good ++ "END\n"
  let .ok d := decode text | return false
  unless d.encode == text do return false
  for bad in [line "0", line "2", line "3", line "01", line "2147483648", good ++ good, "TYPEFLAGS 1,2\n"] do
    if let .ok _ := decode ("TSX1\n" ++ bad ++ "END\n") then return false
  return true

#guard checkTypeMasks

private def checkRequestEncoding : Bool := Id.run do
  let head := "TSX1\nFILE 1 0061 " ++ String.ofList (List.replicate 64 '0') ++ " 1\n" ++
    "NODE 1 1 0 SourceFile 0 1 1 1 0 0 0\nNODE 1 2 1 ImportDeclaration 0 1 1 1 0 0 0\n" ++
    "NODE 1 3 1 ExportDeclaration 0 1 1 1 0 0 0\nNODE 1 4 1 CallExpression 0 1 1 1 0 0 0\n"
  let tail := "IMPORT 1 2 0061 F1\nIMPORT 1 3 0061 F1\nIMPORT 1 4 0061 F1\nEND\n"
  let valid := fun middle => match decode (head ++ middle ++ tail) with
    | .ok d => d.check.isEmpty
    | .error _ => false
  let a := "REQUEST 2 kept\n"
  let b := "REQUEST 3 erased\n"
  let h := "REQUESTS 2\n"
  unless valid "" && valid (h ++ a ++ b) do return false
  for bad in [a ++ b, h ++ h ++ a ++ b, h ++ a, "REQUESTS 1\n" ++ a, h ++ b ++ a,
      h ++ a ++ a, h ++ a ++ "REQUEST 4 kept\n", h ++ a ++ "REQUEST 3 unknown\n"] do
    if valid bad then return false
  return true

#guard checkRequestEncoding

end TypeScriptPlugin.Export
