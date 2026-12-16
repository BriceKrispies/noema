import Noema.Query.Relations
/-!
# The C# semantic export, decoded (WG-6542)

The exporter (`plugins/csharp/exporter`, built against the SDK's own Roslyn) writes one text file per run: `NSEM` version 4, one record per
line, tab-separated fields.  This module decodes it into records, checks every field against the record's schema,
and encodes the records back; a file is exact when encoding the decoded records gives its bytes.

A field is one of four token classes, each with a canonical text:

* `hex`: lowercase hexadecimal of a UTF-8 string (even length; the empty string is the empty field);
* `nat`: a decimal natural without leading zeros;
* `word`: a non-empty name of letters, digits, `.` and `-` (a Roslyn enum name, a record tag);
* `hexOrDash` / `natOrDash`: the class, or the single field `-` (no value).

Because every class has exactly one canonical text, a token that passes its class re-encodes to itself, and the
file re-encodes to its bytes.  The check is run on every file (`check`), not assumed.

Record shapes (the exporter writes them in this order; `schema` is the single list of them):

| tag | fields |
|---|---|
| `nsem` | version |
| `project` | name (hex), number of files, assembly name (hex): the records up to the next `project` are that assembly's |
| `file` | relative path (hex), bytes, SHA-256 (hex), kind (`src`, `sdk`, `gen`), generator (hex or `-`), generator input (hex or `-`) |
| `type` | doc id (hex), TypeKind, display name (hex), base type (hex), file (hex), line, column, end line, end column, generated (0/1) |
| `member` | doc id (hex), containing doc id (hex), kind (`method`, `ctor`, `property`), name (hex), return type (hex), extern (0/1), attributes (hex), file (hex), span, generated |
| `body` | owner member doc id (hex, as hex of the id), index, parent index or `-`, OperationKind, type (hex), class (`supported`, `refused`, `effect`), file (hex), span, extra (hex) |
| `binding` | invocation owner (hex), index, target (hex), assembly name, identity and filename (hex), SHA-256 of the bound image, original declaration (hex) |
| `attribute` | property id, attribute class, first string argument (all hex), literal span or four zeroes |
| `effect` | owner (hex), kind (`reflection`, `dynamic`, `pinvoke`, `expression-compile`), detail (hex; a `DllImport`/`LibraryImport` declaration: `attribute|library|entry point`), file (hex), span |
| `refusal` | owner (hex), name (hex, `op:<OperationKind>`), file (hex), span |
| `text` | owner doc id (hex, empty outside a member), file (hex), span, kind (`literal`, `constant`, `interpolated`, `dynamic`), SQL sink (hex), unresolved holes (nat), the holes' expressions (hex, `;`-separated), text (hex) |
| `build` | the folder of the corpus projects as the build saw it (hex, with its trailing separator): the compiler writes a source file's path under it into the program where a parameter is `[CallerFilePath]` |
| `startup` | static property doc id (hex), its type (hex), the constant assigned (hex, invariant text), file (hex), span: a top-level statement of the program that sets library state before anything runs |
| `census` | key (hex), count |
| `const` | doc id (hex), kind (`const`, `static-readonly`, `static-readonly-array`, `static-readonly-regex` (value: options, U+0001, pattern), `partial-no-impl` (a partial method with no implementation: its calls are removed)), type (hex), value (hex of the invariant text; read by type), file (hex), span, generated |
| `load` | what was loaded (NM-20): entry kind (`sln`, `slnx`, `csproj`, ...), entry path (hex), configuration (hex) |
| `unloaded` | a project the entry lists that is not loaded: path (hex), reason (`missing-file`, `not-msbuild`, `not-csharp`, `not-in-build`, `evaluation-failed`), detail (hex) |
| `loaded` | how a project was loaded: project file (hex), target framework (hex), mode (`design-time`, `evaluation`), restore (`ok`, `failed`, `missing`, `stale`, `not-needed`, `skipped`), build (`ok`, `failed`, `skipped`) |
| `analyzer` | an analyzer the project declares: file (hex), state (`generators`, `no-generators`, `newer-compiler`, `load-failed`, `missing`), its generators (hex, `;`-separated), detail (hex) |
| `loadproblem` | something that did not load: kind (`restore-failed`, `build-failed`, `design-time-failed`, `reference-missing`, `source-missing`, `hintpath-missing`, `generator-failed`, `cmdline`, `entry-error`, `solution-parser`), subject (hex), detail (hex) |
| `loaddiag` | a type or namespace the compilation cannot resolve: diagnostic id (`CS0246`, `CS0234`, `CS0012`, `CS0518`), file (hex), span, message (hex) |
| `row` | a resolver row (NM-21): relation (a name of `Noema.Query.Relations.schema`, or `unknown`), file (hex), byte range (two nats), then one hex field per column of the relation; a node column is a byte range `bLO-HI` in the same file. `CsharpExport.Rows` checks the columns |

Paths in the load records are relative to the export's root, or start with `{nuget}/` (the package folder) or `{dotnet}/`
(the .NET installation). The load records are counted like the others: `unloaded.REASON`, `load.KIND`, `diag.ID`,
`analyzer.STATE` and `load.mode.MODE`; the `unloaded` records and the entry's own problems come before the first project
and are counted in a census of their own there.

The `body` owner and the `effect`/`refusal` owners are the hex of the member's documentation id (`M:...`).
-/
namespace CsharpExport

/-- The token classes of a record field. -/
inductive Cls where
  | hex | nat | word | hexOrDash | natOrDash
  deriving BEq, Repr, Inhabited

/-- One decoded record: its tag and its fields, as the canonical text of each field. -/
structure Rec where
  tag : String
  toks : List String
  deriving BEq, Repr, Inhabited

def isHexDigit (c : Char) : Bool := c.isDigit || ('a' ≤ c && c ≤ 'f')

def isHex (s : String) : Bool := s.length % 2 == 0 && s.all isHexDigit

def isNat (s : String) : Bool := !s.isEmpty && s.all Char.isDigit && (s == "0" || s.front != '0')

def isWord (s : String) : Bool :=
  !s.isEmpty && s.all (fun c => c.isAlphanum || c == '.' || c == '-')

def clsOk : Cls → String → Bool
  | .hex, s => isHex s
  | .nat, s => isNat s
  | .word, s => isWord s
  | .hexOrDash, s => s == "-" || isHex s
  | .natOrDash, s => s == "-" || isNat s

/-- The field classes of each record tag, in order. -/
def schema : String → Option (List Cls)
  | "nsem" => some [.nat]
  | "project" => some [.hex, .nat, .hex]
  | "binding" => some [.hex, .nat, .hex, .hex, .hex, .hex, .hex, .hex]
  | "attribute" => some [.hex, .hex, .hex, .nat, .nat, .nat, .nat]
  | "file" => some [.hex, .nat, .hex, .word, .hexOrDash, .hexOrDash]
  | "type" => some [.hex, .word, .hex, .hex, .hex, .nat, .nat, .nat, .nat, .nat]
  | "member" => some [.hex, .hex, .word, .hex, .hex, .nat, .hex, .hex, .nat, .nat, .nat, .nat, .nat]
  | "body" => some [.hex, .nat, .natOrDash, .word, .hex, .word, .hex, .nat, .nat, .nat, .nat, .hex]
  | "effect" => some [.hex, .word, .hex, .hex, .nat, .nat, .nat, .nat]
  | "refusal" => some [.hex, .hex, .hex, .nat, .nat, .nat, .nat]
  | "const" => some [.hex, .word, .hex, .hex, .hex, .nat, .nat, .nat, .nat, .nat]
  | "text" => some [.hex, .hex, .nat, .nat, .nat, .nat, .word, .hex, .nat, .hex, .hex]
  | "build" => some [.hex]
  | "startup" => some [.hex, .hex, .hex, .hex, .nat, .nat, .nat, .nat]
  | "census" => some [.hex, .nat]
  | "load" => some [.word, .hex, .hex]
  | "unloaded" => some [.hex, .word, .hex]
  | "loaded" => some [.hex, .hex, .word, .word, .word]
  | "analyzer" => some [.hex, .word, .hex, .hex]
  | "loadproblem" => some [.word, .hex, .hex]
  | "loaddiag" => some [.word, .hex, .nat, .nat, .nat, .nat, .hex]
  | _ => none

/-- The tags, in the exporter's own order of first use. -/
def tags : List String := ["nsem", "project", "file", "type", "member", "body", "binding", "attribute", "effect", "refusal", "const", "text", "build", "startup", "census",
  "load", "unloaded", "loaded", "analyzer", "loadproblem", "loaddiag", "row"]

/-- A relation name: letters, digits and `_`. -/
def isRelName (s : String) : Bool := !s.isEmpty && s.all (fun c => c.isAlphanum || c == '_')

/-- The field classes of a `row` record with `n` columns. -/
def rowSchema (n : Nat) : List Cls := [.word, .hex, .nat, .nat] ++ List.replicate n .hex

/-- Decodes one line.  The line must have the tag's schema exactly: every field of its class, no more, no less. A `row`
record has its relation's columns, `arity` giving their number. -/
def decodeLineWith (arity : String → Option Nat) (line : String) : Except String Rec :=
  match line.splitOn "\t" with
  | [] => .error "empty line"
  | "row" :: rel :: toks =>
    match arity rel with
    | none => .error s!"row: unknown relation '{rel}'"
    | some n =>
      if !isRelName rel then .error s!"row: bad relation name '{rel}'"
      else if toks.length != n + 3 then .error s!"row '{rel}' has {toks.length - min toks.length 3} columns, the relation has {n}"
      else
        match (List.zip ((rowSchema n).drop 1) toks).find? (fun p => !clsOk p.1 p.2) with
        | some (c, t) => .error s!"row '{rel}': field '{t}' is not {repr c}"
        | none => .ok ⟨"row", rel :: toks⟩
  | tag :: toks =>
    match schema tag with
    | none => .error s!"unknown record tag '{tag}'"
    | some cls =>
      if cls.length != toks.length then
        .error s!"record '{tag}' has {toks.length} fields, its schema has {cls.length}"
      else
        match (List.zip cls toks).find? (fun p => !clsOk p.1 p.2) with
        | some (c, t) => .error s!"record '{tag}': field '{t}' is not {repr c}"
        | none => .ok ⟨tag, toks⟩

/-- The columns of a `row` record's relation: the resolver schema (`Noema.Query.Relations`), and `unknown` (relation,
subject, node, reason), which the C# facts write as an `unknown` fact. -/
def rowArity (rel : String) : Option Nat :=
  if rel == "unknown" then some 4 else (Noema.Query.Relations.spec? rel).map (·.arity)

def decodeLine : String → Except String Rec := decodeLineWith rowArity

def encodeRec (r : Rec) : String := "\t".intercalate (r.tag :: r.toks)

/-- Decodes a whole file.  The file is `NSEM 4` followed by records; every record is one line ending in a line feed,
and the file must start with `nsem 4` (version 2 added the load records, NM-20; version 3 the `row` records, NM-21;
version 4 the assembly of each `project` and assembly-qualified repository ids, NM-38). -/
def decodeFileWith (arity : String → Option Nat) (s : String) : Except String (List Rec) := do
  if s.any (fun c => c == '\r') then throw "carriage return in the export"
  if s.isEmpty || s.back != '\n' then throw "the export does not end with a line feed"
  let lines := (String.ofList s.toList.dropLast).splitOn "\n"
  let recs ← lines.mapM (decodeLineWith arity)
  match recs with
  | r :: _ =>
    if r.tag == "nsem" && r.toks == ["4"] then pure recs
    else throw "the export does not start with nsem 4"
  | [] => throw "the export has no records"

def decodeFile : String → Except String (List Rec) := decodeFileWith rowArity

def encodeFile (recs : List Rec) : String :=
  String.join (recs.map fun r => encodeRec r ++ "\n")

/-- A file is exact when its records encode back to its bytes. -/
def roundTrips (s : String) : Bool :=
  match decodeFile s with
  | .ok recs => encodeFile recs == s
  | .error _ => false

/-! ## Reading fields -/

def hexVal (c : Char) : Nat :=
  if c.isDigit then c.toNat - '0'.toNat else c.toNat - 'a'.toNat + 10

/-- The UTF-8 text of a hex field (the empty string for the empty field). -/
def unhex (s : String) : String :=
  let cs := s.toList
  let rec go : List Char → List UInt8
    | a :: b :: rest => (hexVal a * 16 + hexVal b).toUInt8 :: go rest
    | _ => []
  match String.fromUTF8? (ByteArray.mk (go cs).toArray) with
  | some t => t
  | none => s

def natOf (s : String) : Nat := s.toNat?.getD 0

/-- The span of a record's four numbers starting at field `i`: start line, start column, end line, end column. -/
def spanAt (r : Rec) (i : Nat) : Nat × Nat × Nat × Nat :=
  (natOf (r.toks.getD i "0"), natOf (r.toks.getD (i + 1) "0"),
   natOf (r.toks.getD (i + 2) "0"), natOf (r.toks.getD (i + 3) "0"))

/-! ## Census: the exporter's counts, recounted from the records -/

/-- The census keys the exporter writes, recounted from the records (the same keys as its `census` records). -/
def recount (recs : List Rec) : List (String × Nat) :=
  let keys : List String := recs.filterMap fun r =>
    match r.tag with
    | "type" => (r.toks[1]?).map fun k => "type." ++ k
    | "member" => (r.toks[2]?).map fun k => "member." ++ k
    | "body" => (r.toks[3]?).map fun k => "op." ++ k
    | "effect" => (r.toks[1]?).map fun k => "effect." ++ k
    | "refusal" => (r.toks[1]?).map fun n => "refusal." ++ unhex n
    | "unloaded" => (r.toks[1]?).map fun k => "unloaded." ++ k
    | "loaded" => (r.toks[2]?).map fun k => "load.mode." ++ k
    | "analyzer" => (r.toks[1]?).map fun k => "analyzer." ++ k
    | "loadproblem" => (r.toks[0]?).map fun k => "load." ++ k
    | "loaddiag" => (r.toks[0]?).map fun k => "diag." ++ k
    | "row" => (r.toks[0]?).map fun k => "row." ++ k
    | _ => none
  let classKeys : List String := recs.filterMap fun r =>
    if r.tag == "body" then (r.toks[5]?).map fun c => "class." ++ c else none
  let all := keys ++ classKeys
  let ks := all.eraseDups
  ks.map fun k => (k, all.countP (· == k))

/-- The census records: key and count, decoded. -/
def censusOf (recs : List Rec) : List (String × Nat) :=
  recs.filterMap fun r =>
    if r.tag == "census" then
      match r.toks with
      | [k, n] => some (unhex k, natOf n)
      | _ => none
    else none

/-- The records of each project: a `project` record starts a segment (the exporter writes a project's census after
its records, so a project's census is the census within its own segment). -/
def projectSegments (recs : List Rec) : List (List Rec) :=
  let (segs, cur) := recs.foldl (fun (acc : Array (List Rec) × Array Rec) r =>
    if r.tag == "project" && !acc.2.isEmpty then (acc.1.push acc.2.toList, #[r]) else (acc.1, acc.2.push r))
    (#[], #[])
  (if cur.isEmpty then segs else segs.push cur.toList).toList

/-- Checks that every census record equals the recount of its project, and that the recount has no key the census
lacks. -/
def segmentProblems (recs : List Rec) : List String :=
  let got := censusOf recs
  let want := recount recs
  let a := got.filterMap fun (k, n) =>
    match List.lookup k want with
    | some m => if m == n then none else some s!"census {k} = {n}, recount {m}"
    | none => some s!"census {k} has no record"
  let b := want.filterMap fun (k, m) =>
    match List.lookup k got with
    | some _ => none
    | none => some s!"recount {k} = {m} has no census record"
  let bindings := recs.filter (·.tag == "binding")
  let sites := bindings.map (fun r => r.toks.take 2)
  let dup := if sites.eraseDups.length == sites.length then [] else ["duplicate invocation binding"]
  let invalid := bindings.filterMap fun r =>
    let site := r.toks.take 2
    let calls := recs.filter fun op =>
      op.tag == "body" && op.toks.take 2 == site && op.toks[3]? == some "Invocation" &&
        op.toks[11]? == r.toks[2]?
    if calls.length != 1 || (r.toks[6]?.getD "").length != 64 || r.toks.any String.isEmpty
    then some "incomplete or unmatched invocation binding" else none
  let attrs := (recs.filter (·.tag == "attribute")).filterMap fun r =>
    if recs.any (fun m => m.tag == "member" && m.toks.head? == r.toks.head? && m.toks[2]? == some "property")
    then none else some "attribute without a property"
  a ++ b ++ dup ++ invalid ++ attrs

/-- The census problems of every project of the export. -/
def censusProblems (recs : List Rec) : List String :=
  (projectSegments recs).flatMap segmentProblems

end CsharpExport
