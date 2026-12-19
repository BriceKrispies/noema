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
| `FILE <i> <u16 path> <sha256> <bytes>` | | one line per source file, sorted by path, with the bytes' digest |
| `TYPE <i> <u16 text> <flags>` | | a checker type, interned in first-occurrence order (a claim: TypeScript's types are unsound and erased) |
| `SYM <i> <u16 name> <flags> <declFile> <declPos>` | | a checker symbol, interned in first-occurrence order |
| `ORIGIN <sym> <u16 origin>` | | right after the `SYM` of a symbol declared outside the project's files (`declFile` 0): its declaration file, `lib/<name>` (a default library file), `pkg/<path under node_modules>` or `file/<name>` (WG-6643) |
| `NODE <file> <id> <parent> <kind> <start> <end> <line> <col> <flags> <sym> <type>` | | a node of the checked AST, pre-order, ids from 1, parent 0 at the root |
| `TEXT <id> <u16 value> <u16 raw>` | | the value and source text of a literal node (string, numeric, no-substitution template, and the head, middle and tail of a template) |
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
  | "FILE" => some [.n, .h, .w, .n]
  | "TYPE" => some [.n, .h, .n]
  | "SYM" => some [.n, .h, .n, .n, .n]
  | "ORIGIN" => some [.n, .h]
  | "NODE" => some [.n, .n, .n, .w, .n, .n, .n, .n, .n, .n, .n]
  | "TEXT" => some [.n, .h, .h]
  | "IMPORT" => some [.n, .n, .h, .w]
  | "DIAG" => some [.n, .n, .n, .n, .h]
  | _ => none

/-- The section a tag belongs to; the sections must come in this order. -/
def phase : String → Option Nat
  | "TOOL" | "TOOLCHAIN" | "HOST" | "PROGRAM" | "OPTIONS" => some 0
  | "FILE" => some 1
  | "TYPE" => some 2
  | "SYM" | "ORIGIN" => some 3
  | "NODE" | "TEXT" => some 4
  | "IMPORT" => some 5
  | "DIAG" => some 6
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

def parseLine (s : String) : Option Line :=
  match s.splitOn " " with
  | tag :: rest => do
    let ks ← schema tag
    let fs ← parseFields ks rest
    pure ⟨tag, fs⟩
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
def Doc.origins (d : Doc) : List (Nat × JsStr) := d.lines.filterMap originOf?
def Doc.diags (d : Doc) : List DiagRec := d.lines.filterMap diagOf?
def Doc.texts (d : Doc) : List (Nat × JsStr × JsStr) := d.lines.filterMap textOf?

/-! ## Checks -/

def isHex64 (s : String) : Bool :=
  s.length == 64 && s.all (fun (c : Char) => (unhex c).isSome)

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
  for (i, _) in d.origins do
    match ss[i - 1]? with
    | some s => if i == 0 || s.declFile != 0 then errs := errs ++ [s!"ORIGIN for symbol {i} declared in the project"]
    | none => errs := errs ++ [s!"ORIGIN for unknown symbol {i}"]
  for (id, _, _) in d.texts do
    if id == 0 || id > ns.length then errs := errs ++ [s!"TEXT for unknown node {id}"]
  for im in d.imports do
    if im.node == 0 || im.node > ns.length then errs := errs ++ [s!"IMPORT for unknown node {im.node}"]
    if im.file == 0 || im.file > nFiles then errs := errs ++ [s!"IMPORT in unknown file {im.file}"]
  for dg in d.diags do
    if dg.file > nFiles then errs := errs ++ [s!"DIAG in unknown file {dg.file}"]
  pure errs

end TypeScriptPlugin.Export
