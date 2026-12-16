import DataFormats.Json
import Noema.Layer1.SourceSeq

/-! Exact TOML source facts and an ordered, typed table builder (WG-6996).
The syntax model records punctuation, whitespace, comments and literal styles.
Table declarations, dotted assignments and arrays of tables have distinct
insertion rules. Inline values are sealed against subsequent extension.
The separate line decoder in DataFormats.Toml checks the resulting tree. -/
namespace DataFormats.TomlSource
open Noema Noema.Layer1

private def token := "data.toml.Token"
private def punctuation := #['[',']','{','}','=',',','.']

def types : List (ObjId × SemObject) :=
  [(token,.type ⟨0,[⟨"Word",[.str]⟩,⟨"Basic",[.str,.str]⟩,⟨"Literal",[.str]⟩,
    ⟨"Space",[.str]⟩,⟨"Comment",[.str]⟩,⟨"LF",[]⟩,⟨"CRLF",[]⟩,
    ⟨"OpenArray",[]⟩,⟨"CloseArray",[]⟩,⟨"OpenInline",[]⟩,⟨"CloseInline",[]⟩,
    ⟨"Equals",[]⟩,⟨"Comma",[]⟩,⟨"Dot",[]⟩]⟩)]

private inductive Tok where
  | word (s : String)
  | basic (s spelling : String)
  | literal (s : String)
  | ws (s : String)
  | comment (s : String)
  | eol (cr : Bool)
  | punct (c : Char)
  deriving BEq

private def encode : Tok → DataVal
  | .word s => .con token 0 [strD s]
  | .basic s alt => .con token 1 [strD s,strD alt]
  | .literal s => .con token 2 [strD s]
  | .ws s => .con token 3 [strD s]
  | .comment s => .con token 4 [strD s]
  | .eol cr => .con token (if cr then 6 else 5) []
  | .punct c => .con token (7 + punctuation.idxOf c) []

private def space (c : Char) := c == ' ' || c == '\t'
private def bare (c : Char) := c.isAlphanum || c == '_' || c == '-'
private def printable (c : Char) := c == '\t' || (c.toNat >= 32 && c.toNat != 127)

private def readBasic : List Char → String → Nat → Option (String × Nat × List Char)
  | [],_,_ => none
  | '"' :: cs,s,n => some (s,n,cs)
  | '\\' :: 'U' :: a :: b :: c :: d :: e :: f :: g :: h :: cs,s,n => do
    let hi ← Json.hex4 a b c d
    let lo ← Json.hex4 e f g h
    readBasic cs (s.push (← Json.scalar (hi*65536+lo))) (n+10)
  | '\\' :: 'u' :: a :: b :: c :: d :: cs,s,n => do
    readBasic cs (s.push (← Json.scalar (← Json.hex4 a b c d))) (n+6)
  | '\\' :: x :: cs,s,n => do
    guard (x != '/')
    readBasic cs (s.push (← Json.simpleEsc x)) (n+2)
  | c :: cs,s,n => if printable c then readBasic cs (s.push c) (n+1) else none

private def scan : Nat → List Char → Array Tok → Except String (Array Tok)
  | _,[],acc => .ok acc
  | 0,_,_ => .error "TOML scanner exhausted"
  | n+1,'\n' :: cs,acc => scan n cs (acc.push (.eol false))
  | n+1,'\r' :: '\n' :: cs,acc => scan n cs (acc.push (.eol true))
  | n+1,'#' :: cs,acc => do
    let (body,rest) := cs.span printable
    scan n rest (acc.push (.comment (String.ofList body)))
  | n+1,'\'' :: cs,acc => do
    let (body,'\'' :: rest) := cs.span (fun c => printable c && c != '\'')
      | throw "invalid literal TOML string"
    scan n rest (acc.push (.literal (String.ofList body)))
  | n+1,'"' :: cs,acc => do
    let some (s,len,rest) := readBasic cs "" 0 | throw "invalid basic TOML string or escape"
    let raw := String.ofList (cs.take len)
    scan n rest (acc.push (.basic s (if s == raw then "" else raw)))
  | n+1,c :: cs,acc => do
    if punctuation.contains c then scan n cs (acc.push (.punct c))
    else if space c then
      let (more,rest) := cs.span space
      scan n rest (acc.push (.ws (String.ofList (c :: more))))
    else if bare c || c == '+' then
      let (more,rest) := cs.span bare
      scan n rest (acc.push (.word (String.ofList (c :: more))))
    else throw "unsupported TOML token or control character"

private def render : DataVal → Option String
  | .con _ 0 [.lit (.str s)] => some s
  | .con _ 1 [.lit (.str s),.lit (.str alt)] => do
    let body := if alt.isEmpty then s else alt
    guard (readBasic (body.toList ++ ['"']) "" 0 == some (s,body.length,[]))
    return "\"" ++ body ++ "\""
  | .con _ 2 [.lit (.str s)] => some ("'" ++ s ++ "'")
  | .con _ 3 [.lit (.str s)] => some s
  | .con _ 4 [.lit (.str s)] => some ("#" ++ s)
  | .con _ 5 [] => some "\n"
  | .con _ 6 [] => some "\r\n"
  | .con _ (n+7) [] => return String.singleton (← punctuation[n]?)
  | _ => none

def write (source : ValueDecl) : Option ByteArray := do
  let mut text := ""
  for t in ← SourceSeq.unpack source.val do
    text := text ++ (← render t)
  return text.toUTF8

private abbrev Parser := StateT (List Tok) (Except String)

private def takeTok : Parser Tok := do
  let t :: rest ← get | throw "incomplete TOML statement"
  set rest
  return t

private def accept (c : Char) : Parser Bool := do
  if let .punct p :: rest ← get then
    if p == c then
      set rest
      return true
  return false

private def requirePunct (c : Char) : Parser Unit := do
  unless ← accept c do throw s!"expected TOML punctuation {c}"

private def key : Parser String := do
  match ← takeTok with
  | .word k =>
    unless k.toList.all bare do throw "invalid TOML bare key"
    return k
  | .basic k _ | .literal k => return k
  | _ => throw "expected TOML key"

private def keyPath : Parser (List String) := do
  let mut keys := #[← key]
  for _ in [:128] do
    unless ← accept '.' do return keys.toList
    keys := keys.push (← key)
  throw "TOML key exceeds 128 segments"

private def value : Nat → Parser Value
  | 0 => throw "TOML value exceeds nesting limit"
  | n+1 => do
    match ← takeTok with
    | .basic s _ | .literal s => return .str s
    | .word "true" => return .bool true
    | .word "false" => return .bool false
    | .word s =>
      let signed := if s.startsWith "+" then (s.drop 1).toString else s
      let some i := signed.toInt? | throw "unsupported TOML scalar"
      unless signed == toString i || s == "-0" do throw "invalid TOML decimal integer"
      return .num (toString i)
    | .punct '[' =>
      let mut items := #[]
      for _ in [:(← get).length+1] do
        if ← accept ']' then return .arr items.toList
        items := items.push (← value n)
        if ← accept ']' then return .arr items.toList
        requirePunct ','
      throw "unterminated TOML array"
    | .punct '{' =>
      let mut fields := #[]
      if ← accept '}' then return .obj []
      for _ in [:(← get).length+1] do
        let k := Key.str (← key)
        if fields.any (fun (name,_) => name == k) then throw "duplicate TOML inline key"
        requirePunct '='
        fields := fields.push (k,← value n)
        if ← accept '}' then return .obj fields.toList
        requirePunct ','
      throw "unterminated TOML inline table"
    | _ => throw "expected TOML value"

private inductive Statement where
  | header (path : List String) (many : Bool)
  | assign (path : List String) (v : Value)

private def statement : Parser Statement := do
  if ← accept '[' then
    let many ← accept '['
    let path ← keyPath
    requirePunct ']'
    if many then requirePunct ']'
    return .header path many
  let path ← keyPath
  requirePunct '='
  return .assign path (← value 96)

private inductive Kind where
  | implicitParent | declared | dotted
  deriving BEq

private inductive Entry where
  | leaf (v : Value)
  | table (kind : Kind) (fields : List (String × Entry))
  | tables (current : List (String × Entry)) (previous : List Entry)

private abbrev Fields := List (String × Entry)
private abbrev Change := Option Entry → Except String Entry

private def openTable (many : Bool) : Change
  | none => return if many then .tables [] [] else .table .declared []
  | some (.table .implicitParent fields) => do
    if many then throw "TOML array of tables conflicts with implicit parent"
    return .table .declared fields
  | some (.tables fields prev) => do
    unless many do throw "TOML table conflicts with array of tables"
    return .tables [] (.table .declared fields :: prev)
  | _ => throw "duplicate or conflicting TOML table"

private def put (fields : Fields) (keyName : String) (v : Entry) : Fields :=
  if fields.any (fun p => p.1 == keyName) then
    fields.map fun p => if p.1 == keyName then (keyName,v) else p
  else fields ++ [(keyName,v)]

/-- The first scope segments are the current header or its parents. Beyond
that prefix each intermediate segment defines a table by a dotted key. -/
private def insert : List String → Nat → Change → Fields → Except String Fields
  | [],_,_,_ => throw "empty TOML path"
  | k :: ks,scope,change,fields => do
    let old := (fields.find? (fun p => p.1 == k)).map Prod.snd
    if ks.isEmpty then return put fields k (← change old)
    let next := insert ks (scope-1) change
    let child ← match old with
      | none => do
        let kind := if scope == 0 then Kind.dotted else Kind.implicitParent
        pure (Entry.table kind (← next []))
      | some (.table kind sub) => do
        if scope == 0 && kind == .declared then throw "TOML dotted key redefines a table"
        pure (.table (if scope == 0 then .dotted else kind) (← next sub))
      | some (.tables sub prev) => do
        if scope == 0 then throw "TOML dotted key extends an array of tables"
        pure (.tables (← next sub) prev)
      | _ => throw "TOML path extends a scalar, inline table or array"
    return put fields k child

private def finish : Nat → Entry → Except String Value
  | 0,_ => throw "TOML table nesting limit"
  | _+1,.leaf v => return v
  | n+1,.table _ fields => do
    return .obj (← fields.mapM fun (k,v) => do return (Key.str k,← finish n v))
  | n+1,.tables current prev => do
    return .arr (← (.table .declared current :: prev).reverse.mapM (finish n))

private def parse (tokens : Array Tok) : Except String Value := do
  let mut current := #[]
  let mut depth := 0
  let mut fields := []
  let mut scope := []
  for t in tokens.push (.eol false) do
    match t with
    | .comment _ | .ws _ => continue
    | .eol _ =>
      if depth != 0 || current.isEmpty then continue
      let (item,[]) ← statement.run current.toList | throw "unexpected trailing TOML tokens"
      current := #[]
      match item with
      | .header path many =>
        fields ← insert path path.length (openTable many) fields
        scope := path
      | .assign path v =>
        fields ← insert (scope ++ path) scope.length (fun old => do
          if old.isSome then throw "duplicate TOML key"
          return .leaf v) fields
    | _ =>
      if t == .punct '[' then depth := depth + 1
      if t == .punct ']' then depth := depth - 1
      current := current.push t
  if !current.isEmpty then throw "unterminated TOML array or table"
  finish 260 (.table .declared fields)

def readDocument (bytes : ByteArray) : Except String (ValueDecl × Value) := do
  let some s := String.fromUTF8? bytes | throw "expected UTF-8 TOML"
  let ts ← scan (bytes.size+1) s.toList #[]
  let v ← parse ts
  return (⟨SourceSeq.ty (.adt token []), SourceSeq.pack (ts.map encode)⟩, v)

end DataFormats.TomlSource
