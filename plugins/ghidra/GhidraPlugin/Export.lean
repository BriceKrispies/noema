import Noema.Graph.Hash
/-!
# The Ghidra P-code export, `GPX1` and `GPX2` (WG-6578, WG-6660)

Ghidra (pinned, run in the sandbox by `plugins/ghidra/scripts/ghidra-run.sh`) analyses one PE image and its exporter
(`plugins/ghidra/export/NoemaExport.java`) writes the text below; `plugins/ghidra/FORMAT.md` is the documentation.
This module decodes it, checks it, and prints it back to identical bytes.

`GPX2` adds the file-backed bytes of every memory block (`SECTIONDATA` lines, WG-6660); `GPX1` has none and a
`GPX1` document re-encodes as exactly the `GPX1` text it was decoded from.

What the format holds, and what it means:

* **Raw P-code per instruction** (`O` lines) and, in `GPX2`, **the section bytes** (`SECTIONDATA` lines): the meaning
  of the program. SLEIGH's semantics for the processor's instructions, as Ghidra's language definition gives them,
  and the binary's own bytes at each section's addresses. This is the layer-2 meaning of the dialect `ghidra-pcode`.
* **Claims** (never meaning): functions (`F`), references (`X`), imports, the analysis options, the user-defined
  operation names. They say how Ghidra grouped the instructions; a wrong claim changes a census, never the meaning of
  an instruction.
* **Never exported**: decompiled C, recovered types, high P-code.
-/
namespace GhidraPlugin.Export

/-- A P-code address space as the exporter names it. -/
inductive Space where
  | const | reg | uniq | ram
  | other (name : String)
  deriving BEq, Repr

/-- A varnode: `space`, offset, size in bytes. -/
structure Vn where
  space : Space
  off : Nat
  size : Nat
  deriving BEq, Repr

/-- One raw P-code operation: SLEIGH's name, its optional output, its inputs. -/
structure Op where
  name : String
  out : Option Vn
  ins : Array Vn
  deriving BEq, Repr

/-- A reference of an instruction (a claim): the target address (`none` for a non-memory reference), and its kind. -/
structure Ref where
  to : Option Nat
  kind : String
  deriving BEq, Repr

/-- One instruction: address, length, its bytes (lowercase hex), its references and its raw P-code. -/
structure Insn where
  addr : Nat
  len : Nat
  bytes : String
  refs : Array Ref
  ops : Array Op
  deriving BEq, Repr

/-- A function Ghidra found (a claim): entry, name, whether a thunk, the number of addresses of its body, instructions. -/
structure Func where
  entry : Nat
  name : String
  thunk : Bool
  body : Nat
  insns : Array Insn
  deriving BEq, Repr

structure Section where
  name : String
  addr : Nat
  size : Nat
  perms : String
  init : Bool
  deriving BEq, Repr

structure Import where
  lib : String
  name : String
  addr : Option Nat
  deriving BEq, Repr

/-- The export format version, from the header line: `GPX1` carries no section bytes, `GPX2` carries them. -/
inductive Version where
  | v1 | v2
  deriving BEq, Repr

/-- The decoded export. `digest` is the SHA-256 the exporter wrote for the text before its `DIGEST` line.
`sectionBytes` is `none` exactly for a `GPX1` document (which has no section bytes at all, not zero-filled ones)
and `some arr` for a `GPX2` document, where `arr[i]` is the lowercase hex of the file-backed bytes of
`sections[i]` (`""` for a section with no file-backed bytes). The encoder follows `version`. -/
structure Doc where
  version : Version
  tool : String
  lang : String
  cspec : String
  userops : Array (Nat × String)
  options : Array (String × Bool)
  binary : String
  base : Nat
  sections : Array Section
  sectionBytes : Option (Array String)
  imports : Array Import
  funcs : Array Func
  digest : String
  deriving BEq, Repr

/-- The section bytes a document carries, parallel to `sections`: the `SECTIONDATA` hex strings of a `GPX2`
document, and the empty array for a `GPX1` document (which carries none). -/
def Doc.sectionData (d : Doc) : Array String := d.sectionBytes.getD #[]

/-! ## Canonical printing -/

def hexStr (n : Nat) : String := String.ofList (Nat.toDigits 16 n)

def Space.tag : Space → String
  | .const => "C" | .reg => "R" | .uniq => "U" | .ram => "M"
  | .other n => "S" ++ n ++ "="

def Vn.print (v : Vn) : String := v.space.tag ++ hexStr v.off ++ "." ++ toString v.size

def printVn : Option Vn → String
  | none => "-"
  | some v => v.print

def Op.print (o : Op) : String :=
  "O " ++ o.name ++ " " ++ printVn o.out ++ o.ins.foldl (fun acc v => acc ++ " " ++ v.print) ""

def Ref.print (r : Ref) : String :=
  "X " ++ (match r.to with | none => "x" | some a => hexStr a) ++ " " ++ r.kind

def Insn.print (i : Insn) : String :=
  let head := "I " ++ hexStr i.addr ++ " " ++ toString i.len ++ " " ++ i.bytes ++ "\n"
  let refs := i.refs.foldl (fun acc r => acc ++ r.print ++ "\n") ""
  i.ops.foldl (fun acc o => acc ++ o.print ++ "\n") (head ++ refs)

def Func.print (f : Func) : String :=
  let head := "F " ++ hexStr f.entry ++ " " ++ f.name ++ " " ++ (if f.thunk then "t" else "-") ++ " " ++ hexStr f.body ++ "\n"
  (f.insns.foldl (fun acc i => acc ++ i.print) head) ++ "E\n"

/-- The text before the `DIGEST` line: everything the digest covers. -/
def Doc.body (d : Doc) : String := Id.run do
  let mut s := match d.version with | .v1 => "GPX1\n" | .v2 => "GPX2\n"
  s := s ++ "TOOL " ++ d.tool ++ "\n"
  s := s ++ "LANG " ++ d.lang ++ " " ++ d.cspec ++ "\n"
  for (n, b) in d.options do s := s ++ "OPTION " ++ n ++ " " ++ (if b then "1" else "0") ++ "\n"
  for (i, n) in d.userops do s := s ++ "USEROP " ++ toString i ++ " " ++ n ++ "\n"
  s := s ++ "BINARY " ++ d.binary ++ " " ++ hexStr d.base ++ "\n"
  for x in d.sections do
    s := s ++ "SECTION " ++ x.name ++ " " ++ hexStr x.addr ++ " " ++ hexStr x.size ++ " " ++ x.perms ++ " " ++ (if x.init then "i" else "u") ++ "\n"
  match d.version, d.sectionBytes with
  | .v2, some arr =>
    for h : i in [0:arr.size] do
      let b := arr[i]
      s := s ++ "SECTIONDATA " ++ toString i ++ " " ++ (if b.isEmpty then "-" else b) ++ "\n"
  | _, _ => pure ()
  for m in d.imports do
    s := s ++ "IMPORT " ++ m.lib ++ " " ++ m.name ++ " " ++ (match m.addr with | none => "-" | some a => hexStr a) ++ "\n"
  s := s ++ "FUNCTIONS " ++ toString d.funcs.size ++ "\n"
  for f in d.funcs do s := s ++ f.print
  return s

def Doc.encode (d : Doc) : String := d.body ++ "DIGEST " ++ d.digest ++ "\nEND\n"

/-! ## Canonical parsing -/

def hexVal (c : Char) : Option Nat :=
  if '0' ≤ c ∧ c ≤ '9' then some (c.toNat - 48)
  else if 'a' ≤ c ∧ c ≤ 'f' then some (c.toNat - 87)
  else none

/-- A canonical hexadecimal number: lowercase, no leading zero (except `0` itself). -/
def parseHex (s : String) : Option Nat :=
  match s.toList with
  | [] => none
  | '0' :: rest => if rest.isEmpty then some 0 else none
  | cs => cs.foldlM (fun a c => (hexVal c).map fun d => a * 16 + d) 0

/-- A canonical decimal number: no sign, no leading zero. -/
def parseDec (s : String) : Option Nat :=
  match s.toList with
  | [] => none
  | '0' :: rest => if rest.isEmpty then some 0 else none
  | cs => cs.foldlM (fun a c => if '0' ≤ c ∧ c ≤ '9' then some (a * 10 + (c.toNat - 48)) else none) 0

/-- A word of the exporter's escape alphabet. -/
def wordOk (s : String) : Bool :=
  !s.isEmpty && s.toList.all fun c =>
    c.isAlphanum && c.toNat < 128 || c == '_' || c == '.' || c == '$' || c == '@' || c == '?' || c == '-' ||
    c == ':' || c == '<' || c == '>' || c == '%'

def isHexBytes (s : String) : Bool := s.length % 2 == 0 && s.toList.all fun c => (hexVal c).isSome

def parseVn (s : String) : Option (Option Vn) :=
  if s == "-" then some none
  else
    match s.splitOn "." with
    | [head, size] => do
      let sz ← parseDec size
      if sz == 0 then none else
      match head.toList with
      | 'C' :: r => (parseHex (String.ofList r)).map fun o => some { space := .const, off := o, size := sz }
      | 'R' :: r => (parseHex (String.ofList r)).map fun o => some { space := .reg, off := o, size := sz }
      | 'U' :: r => (parseHex (String.ofList r)).map fun o => some { space := .uniq, off := o, size := sz }
      | 'M' :: r => (parseHex (String.ofList r)).map fun o => some { space := .ram, off := o, size := sz }
      | 'S' :: r =>
        match (String.ofList r).splitOn "=" with
        | [n, o] => if wordOk n then (parseHex o).map fun o => some { space := .other n, off := o, size := sz } else none
        | _ => none
      | _ => none
    | _ => none

def parseOp (ws : List String) : Except String Op :=
  match ws with
  | name :: out :: ins =>
    if !wordOk name then .error s!"bad op name {name}" else
    match parseVn out with
    | none => .error s!"bad output varnode {out}"
    | some o =>
      match ins.mapM fun w => (parseVn w).bind id with
      | none => .error s!"bad input varnode in {name}"
      | some vs => .ok { name := name, out := o, ins := vs.toArray }
  | _ => .error "short O line"

/-- The decoder's state: the pieces of the document read so far. -/
structure St where
  doc : Doc
  curF : Option Func := none
  curI : Option Insn := none
  funcsLeft : Option Nat := none
  seenEnd : Bool := false

def emptyDoc : Doc :=
  { version := .v1, tool := "", lang := "", cspec := "", userops := #[], options := #[], binary := "", base := 0,
    sections := #[], sectionBytes := none, imports := #[], funcs := #[], digest := "" }

def closeInsn (st : St) : Except String St :=
  match st.curI, st.curF with
  | none, _ => .ok st
  | some i, some f => .ok { st with curI := none, curF := some { f with insns := f.insns.push i } }
  | some _, none => .error "an instruction outside a function"

def step (st : St) (line : String) : Except String St := do
  if st.seenEnd then throw "text after END"
  let ws := line.splitOn " "
  match ws with
  | ["TOOL", a, b] =>
    unless wordOk a && wordOk b do throw "bad TOOL"
    return { st with doc := { st.doc with tool := a ++ " " ++ b } }
  | ["LANG", a, b] =>
    unless wordOk a && wordOk b do throw "bad LANG"
    return { st with doc := { st.doc with lang := a, cspec := b } }
  | ["USEROP", i, n] =>
    match parseDec i with
    | some k => if wordOk n then return { st with doc := { st.doc with userops := st.doc.userops.push (k, n) } } else throw "bad USEROP"
    | none => throw "bad USEROP index"
  | ["OPTION", n, v] =>
    unless wordOk n do throw "bad OPTION name"
    if v == "1" then return { st with doc := { st.doc with options := st.doc.options.push (n, true) } }
    else if v == "0" then return { st with doc := { st.doc with options := st.doc.options.push (n, false) } }
    else throw "bad OPTION value"
  | ["BINARY", h, b] =>
    unless h.length == 64 && isHexBytes h do throw "bad BINARY digest"
    match parseHex b with
    | some base => return { st with doc := { st.doc with binary := h, base := base } }
    | none => throw "bad BINARY base"
  | ["SECTION", n, a, s, p, k] =>
    match parseHex a, parseHex s with
    | some a', some s' =>
      unless wordOk n && p.length == 3 && (k == "i" || k == "u") do throw "bad SECTION"
      return { st with doc := { st.doc with sections := st.doc.sections.push { name := n, addr := a', size := s', perms := p, init := k == "i" } } }
    | _, _ => throw "bad SECTION numbers"
  | ["SECTIONDATA", i, b] =>
    unless st.doc.version == .v2 do throw "SECTIONDATA in a GPX1 text"
    match parseDec i, st.doc.sectionBytes with
    | some k, some arr =>
      unless k == arr.size && k < st.doc.sections.size do throw "bad SECTIONDATA index"
      if b == "-" then
        return { st with doc := { st.doc with sectionBytes := some (arr.push "") } }
      else if !b.isEmpty && isHexBytes b then
        return { st with doc := { st.doc with sectionBytes := some (arr.push b) } }
      else throw "bad SECTIONDATA bytes"
    | _, _ => throw "bad SECTIONDATA"
  | ["IMPORT", l, n, a] =>
    unless wordOk l && wordOk n do throw "bad IMPORT"
    if a == "-" then return { st with doc := { st.doc with imports := st.doc.imports.push { lib := l, name := n, addr := none } } }
    else match parseHex a with
      | some a' => return { st with doc := { st.doc with imports := st.doc.imports.push { lib := l, name := n, addr := some a' } } }
      | none => throw "bad IMPORT address"
  | ["FUNCTIONS", n] =>
    match parseDec n with
    | some k => return { st with funcsLeft := some k }
    | none => throw "bad FUNCTIONS"
  | ["F", e, n, t, b] =>
    if st.curF.isSome then throw "F inside a function"
    match parseHex e, parseHex b with
    | some e', some b' =>
      unless wordOk n && (t == "t" || t == "-") do throw "bad F"
      return { st with curF := some { entry := e', name := n, thunk := t == "t", body := b', insns := #[] } }
    | _, _ => throw "bad F numbers"
  | ["I", a, l, b] =>
    let st ← closeInsn st
    if st.curF.isNone then throw "I outside a function"
    match parseHex a, parseDec l with
    | some a', some l' =>
      unless isHexBytes b && b.length == 2 * l' do throw "bad I bytes"
      return { st with curI := some { addr := a', len := l', bytes := b, refs := #[], ops := #[] } }
    | _, _ => throw "bad I numbers"
  | ["X", t, k] =>
    match st.curI with
    | none => throw "X outside an instruction"
    | some i =>
      unless wordOk k do throw "bad X kind"
      if t == "x" then return { st with curI := some { i with refs := i.refs.push { to := none, kind := k } } }
      else match parseHex t with
        | some t' => return { st with curI := some { i with refs := i.refs.push { to := some t', kind := k } } }
        | none => throw "bad X target"
  | "O" :: rest =>
    match st.curI with
    | none => throw "O outside an instruction"
    | some i =>
      let o ← parseOp rest
      return { st with curI := some { i with ops := i.ops.push o } }
  | ["E"] =>
    let st ← closeInsn st
    match st.curF with
    | none => throw "E outside a function"
    | some f => return { st with curF := none, doc := { st.doc with funcs := st.doc.funcs.push f } }
  | ["DIGEST", h] =>
    unless h.length == 64 && isHexBytes h do throw "bad DIGEST"
    return { st with doc := { st.doc with digest := h } }
  | ["END"] => return { st with seenEnd := true }
  | _ => throw s!"unknown or malformed line: {line.take 60}"

/-- Decode the text. Only the canonical text decodes: `encode (decode s) = s` is checked here (`decode` refuses
a text whose re-encoding differs, which also fixes the order and number of the sections and their `SECTIONDATA`
records). A `GPX1` text decodes with `sectionBytes = none` and re-encodes as the identical `GPX1` text; a `GPX2`
text must carry exactly one `SECTIONDATA` record per `SECTION`, in order. -/
def decode (text : String) : Except String Doc := do
  let lines := text.splitOn "\n"
  let (ver, sb, rest) ← match lines with
    | "GPX1" :: r => .ok (Version.v1, (none : Option (Array String)), r)
    | "GPX2" :: r => .ok (Version.v2, (some #[] : Option (Array String)), r)
    | _ => .error "not a GPX1/GPX2 text"
  let mut st : St := { doc := { emptyDoc with version := ver, sectionBytes := sb } }
  for l in rest do
    if l.isEmpty then continue
    st ← step st l
  unless st.seenEnd && st.curF.isNone do throw "the text does not end with END"
  if st.funcsLeft != some st.doc.funcs.size then throw "FUNCTIONS count differs from the functions"
  if ver == .v2 then
    match st.doc.sectionBytes with
    | some arr =>
      unless arr.size == st.doc.sections.size do throw "SECTIONDATA count differs from the sections"
    | none => throw "bad GPX2 section bytes"
  let d := st.doc
  if d.encode == text then return d else throw "not the canonical text: re-encoding differs"

/-- The SHA-256 of the text the digest covers (everything before the `DIGEST` line), in lowercase hex. -/
def bodyDigest (d : Doc) : String := Noema.Hash.sha256HexBA d.body.toUTF8

end GhidraPlugin.Export
