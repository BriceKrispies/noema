import Noema.Layer1.Model
import Noema.Ingest.Repo
import Noema.Graph.Hash
/-!
# The native seed syntax (WG-6663): a codebase as Prolog-derivative terms

A derivation of an ingested repository as one text file that stands alone: given only this file, a
fresh session compiles it back to the repository byte for byte. It is the lossless **seed** of
`docs/VISION.md` ("Seeds", owner decision 2026-12-07) written in a native Noema syntax whose
vocabulary is the term language of `docs/design/multi-level-ir.md`: facts and compound terms over
the layer-1 object model, no second semantics.

```
% comment lines start with %
repository("quarry").
commit("4b972365a8ec962eb8e163eb5bbc2311b0501f5e").
object("syn.item:quarry:...", id_("rust", "fn_item", "quote", [...], [...], "deadbeef")).
file("crates/fees/src/lib.rs", "100644", "<sha256>", "syntax",
     syn(fd("rust", "tree-sitter-rust 0.24.2", 1, 96, 0, 812, "source:...", "",
            branch(0, [tok(3, "707562"), gap("20"), ...])))).
file("Cargo.lock", "100644", "<sha256>", "bytes",
     cfg("cargo-lock", "source:...", "<hex of the exact bytes>")).
file("web/wasm/quarry_fees.wasm", "100644", "<sha256>", "bytes", raw("<hex>")).
```

* One `file/4` clause per census entry, in census order: path, git mode, the SHA-256 of its exact
  bytes, the layer-1 level the ingest reached (`syntax` or `bytes`), and a payload.
* A payload is `syn(fd(...))` when the file is held as a `syn.File`, `cfg(kind, source, hex)` for a
  `syn.Config`, and `raw(hex)` for a `syn.Raw` — the three forms `Noema.Layer1` stores. Byte
  payloads (token text, gaps, raw bytes, region maps) are hex strings, so the seed is plain ASCII
  text whatever the corpus holds.
* `object(id, term)` clauses carry every `syn.Item` a `Ref` node names and every region child a
  `Region` node names, expanded once. A compiler therefore needs no store: it rebuilds the
  id → value map from the seed alone.
* Terms use `tok/gap/missing/branch/ref/region` for `syn.Node`, `fd` for `syn.File` and `id_` for
  `syn.Item`, with kernel constructors (`tokenD`, `branchD`, `fileD`, `itemD`) on the way back in.
  Names are surface only; the values are the layer-1 values themselves.

Compiling a seed (`compileFiles`) prints each file with the layer-1 printer (`printFile`, through
the seed's own object map), checks it against the recorded SHA-256 and a safe relative path, and
only then may the caller write anything. A seed that does not hash to its clause is refused whole.
Everything here is pure; file I/O is the caller's (`noema-syntax seed-export|seed-compile`).

Scope of version 1: the lossless layer only. Layer-2 constructs and layer-3 definitions are a
second clause family to add once the term language grows them; byte-exact reconstruction depends
on this layer alone, which is exactly the seed contract in VISION.
-/
namespace SyntaxLang.Seed
open Noema Noema.Layer1

/-! ## Hex and string escapes -/

def hexDigit (n : Nat) : Char :=
  match n % 16 with
  | 0 => '0' | 1 => '1' | 2 => '2' | 3 => '3' | 4 => '4' | 5 => '5' | 6 => '6' | 7 => '7'
  | 8 => '8' | 9 => '9' | 10 => 'a' | 11 => 'b' | 12 => 'c' | 13 => 'd' | 14 => 'e' | _ => 'f'

def hexPair (n : Nat) : String :=
  let s := [hexDigit (n / 16), hexDigit n]
  String.ofList s

def hexEncode (b : ByteArray) : String :=
  b.bytes.foldl (fun acc x => acc ++ hexPair x.toNat) ""

def hexVal (c : Char) : Option Nat :=
  if '0' ≤ c && c ≤ '9' then some (c.toNat - '0'.toNat)
  else if 'a' ≤ c && c ≤ 'f' then some (c.toNat - 'a'.toNat + 10)
  else if 'A' ≤ c && c ≤ 'F' then some (c.toNat - 'A'.toNat + 10)
  else none

def hexDecode : List Char → Option (List UInt8)
  | [] => some []
  | [_c] => none
  | c1 :: c2 :: rest => do
    let a ← hexVal c1
    let b ← hexVal c2
    let tail ← hexDecode rest
    some (UInt8.ofNat (a * 16 + b) :: tail)

def hexBytes (s : String) : Option ByteArray :=
  (hexDecode s.toList).map fun l => ByteArray.mk l.toArray

def escChar (c : Char) : String :=
  match c with
  | '"' => "\\\""
  | '\\' => "\\\\"
  | '\n' => "\\n"
  | '\r' => "\\r"
  | '\t' => "\\t"
  | _ => if c.toNat < 32 || c.toNat == 127 then "\\x" ++ hexPair (c.toNat % 256) else String.singleton c

/-- A quoted seed string literal (paths, ids, names: always short). -/
def escStr (s : String) : String :=
  "\"" ++ s.foldl (fun acc c => acc ++ escChar c) "" ++ "\""

/-! ## Rendering layer-1 values as terms -/

def optErr {α} (msg : String) : Option α → Except String α
  | some a => .ok a
  | none => .error msg

mutual
def renderNode : Nat → DataVal → Except String String
  | 0, _ => .error "seed: syntax tree too deep"
  | _n + 1, .con t 0 [kd, .lit (.bytes b)] => do
    if t != tNode then throw "seed: not a syntax node"
    let k ← optErr "seed: token kind is not a natural" (natOf? kd)
    return s!"tok({k}, {escStr (hexEncode b)})"
  | _n + 1, .con t 1 [.lit (.bytes b)] => do
    if t != tNode then throw "seed: not a syntax node"
    return s!"gap({escStr (hexEncode b)})"
  | _n + 1, .con t 2 [kd] => do
    if t != tNode then throw "seed: not a syntax node"
    let k ← optErr "seed: missing kind is not a natural" (natOf? kd)
    return s!"missing({k})"
  | n + 1, .con t 3 [kd, kids] => do
    if t != tNode then throw "seed: not a syntax node"
    let k ← optErr "seed: branch kind is not a natural" (natOf? kd)
    let ks ← optErr "seed: branch children are not a node list" (nodesList (n + 2) kids [])
    let parts ← ks.mapM (renderNode n)
    return s!"branch({k}, [{String.intercalate ", " parts}])"
  | _n + 1, .con t 4 [.lit (.str s)] => do
    if t != tNode then throw "seed: not a syntax node"
    return s!"ref({escStr s})"
  | _n + 1, .con t 5 [pd, td, lod, hid, .lit (.bytes mb)] => do
    if t != tNode then throw "seed: not a syntax node"
    let p ← optErr "seed: region plugin is not a string" (strOf? pd)
    let tr ← optErr "seed: region tree is not a string" (strOf? td)
    let lo ← optErr "seed: region lo is not a natural" (natOf? lod)
    let hi ← optErr "seed: region hi is not a natural" (natOf? hid)
    return s!"region({escStr p}, {escStr tr}, {lo}, {hi}, {escStr (hexEncode mb)})"
  | _, _ => .error "seed: not a syntax node"

def renderNodes (fuel : Nat) (ks : List DataVal) : Except String String := do
  let parts ← ks.mapM (renderNode fuel)
  return "[" ++ String.intercalate ", " parts ++ "]"
end

/-- The `fd(...)` term of a `syn.File` value. -/
def renderFileTerm (d : DataVal) : Except String String := do
  let fi ← optErr "seed: not a syn.File value" (fileInfo? d)
  let root ← renderNode (d.size + 2) fi.root
  let h := fi.head
  return s!"fd({escStr h.grammar}, {escStr h.pin}, {h.abi}, {h.kindCount}, {h.base}, {h.length}, " ++
    s!"{escStr h.source}, {escStr h.unit}, {root})"

/-- The `id_(...)` term of a `syn.Item` value. -/
def renderItemTerm (d : DataVal) : Except String String := do
  let it ← optErr "seed: not a syn.Item value" (itemInfo? d)
  let lead ← renderNodes (d.size + 2) it.leading
  let core ← renderNodes (d.size + 2) it.core
  return s!"id_({escStr it.grammar}, {escStr it.kind}, {escStr it.name}, {lead}, {core}, {escStr (hexEncode it.trailing)})"

/-- The term of a support object (`syn.File` of a region child, or `syn.Item` of a `Ref`). -/
def renderObjectTerm (d : DataVal) : Except String String :=
  match fileInfo? d with
  | some _ => renderFileTerm d
  | none => renderItemTerm d

/-- The object references a value makes: every `Ref` key and `Region` tree id inside it. -/
def refsOf : Nat → DataVal → List String
  | 0, _ => []
  | n + 1, .con t k args =>
    let here :=
      if t == tNode && k == 4 then
        match args with | .lit (.str s) :: _ => [s] | _ => []
      else if t == tNode && k == 5 then
        match args with | _ :: .lit (.str s) :: _ => [s] | _ => []
      else []
    here ++ args.flatMap (refsOf n)
  | _, .lit _ => []

def refsOfValue (d : DataVal) : List String := refsOf (d.size + 1) d

/-! ## The parsed seed -/

inductive Payload where
  | raw (b : ByteArray)
  | cfg (kind source : String) (b : ByteArray)
  | syn (fv : DataVal)
  deriving DecidableEq, Inhabited

structure SeedFile where
  path : String
  mode : String
  sha256 : String
  level : String
  payload : Payload
  deriving DecidableEq, Inhabited

structure Seed where
  repo : String := ""
  commit : String := ""
  objects : List (String × DataVal) := []
  files : List SeedFile := []
  deriving DecidableEq, Inhabited

/-! ## Compiling a seed: terms to verified bytes (no store, no originals) -/

def bytesOfPayload (fetch : String → Option DataVal) : Payload → Except String ByteArray
  | .raw b => .ok b
  | .cfg _ _ b => .ok b
  | .syn fv => printFile fetch fv

def nodup : List String → List String → Bool
  | [], _ => true
  | p :: rest, seen => !seen.contains p && nodup rest (p :: seen)

def compileFiles (s : Seed) : Except String (List (String × ByteArray)) := do
  if !nodup (s.files.map SeedFile.path) [] then throw "seed: a path is written twice"
  s.files.mapM fun f => do
    if !Noema.Ingest.safePath f.path then throw s!"seed: '{f.path}' is not a safe relative path"
    let b ← bytesOfPayload (fun id => s.objects.lookup id) f.payload
    if Noema.Hash.sha256HexBA b != f.sha256 then
      throw s!"seed: '{f.path}' does not hash to its recorded SHA-256 (refusing the whole seed)"
    return (f.path, b)

/-! ## Lexer -/

inductive Tok where
  | ident (s : String)
  | str (s : String)
  | nat (n : Nat)
  | sym (s : String)
  deriving BEq, Repr, Inhabited

def Tok.show : Tok → String
  | .ident s => s
  | .str s => escStr s
  | .nat n => toString n
  | .sym s => s

def lex (text : String) : Except String (Array (Tok × Nat)) := Id.run do
  let cs := text.toList.toArray
  let mut out : Array (Tok × Nat) := #[]
  let mut i := 0
  let mut line := 1
  for _ in [0:cs.size + 1] do
    if i ≥ cs.size then break
    let c := cs[i]?.getD ' '
    if c == '\n' then
      line := line + 1; i := i + 1
    else if c.isWhitespace then
      i := i + 1
    else if c == '%' then
      while i < cs.size && cs[i]?.getD '\n' != '\n' do i := i + 1
    else if c == '"' then
      let mut s := ""
      let mut j := i + 1
      let mut closed := false
      while j < cs.size do
        let d := cs[j]?.getD '"'
        if d == '"' then closed := true; break
        else if d == '\n' then break
        else if d == '\\' then
          let e := cs[j + 1]?.getD ' '
          if e == 'x' then
            let h1 := cs[j + 2]?.getD ' '
            let h2 := cs[j + 3]?.getD ' '
            match hexVal h1, hexVal h2 with
            | some a, some b =>
              s := s.push (Char.ofNat (a * 16 + b))
              j := j + 4
            | _, _ => return .error s!"line {line}: bad \\x escape in string"
          else
            s := s.push (match e with | 'n' => '\n' | 'r' => '\r' | 't' => '\t' | x => x)
            j := j + 2
        else
          s := s.push d; j := j + 1
      if !closed then return .error s!"line {line}: unterminated string"
      out := out.push (.str s, line); i := j + 1
    else if c.isDigit then
      let mut n := 0
      let mut j := i
      while j < cs.size && (cs[j]?.getD 'x').isDigit do
        n := n * 10 + ((cs[j]?.getD '0').toNat - '0'.toNat); j := j + 1
      out := out.push (.nat n, line); i := j
    else if c.isLower || c == '_' then
      let mut s := ""
      let mut j := i
      while j < cs.size && ((cs[j]?.getD ' ').isLower || (cs[j]?.getD ' ').isDigit || cs[j]?.getD ' ' == '_') do
        s := s.push (cs[j]?.getD ' '); j := j + 1
      out := out.push (.ident s, line); i := j
    else if "()[].,'-".toList.contains c then
      out := out.push (.sym (String.singleton c), line); i := i + 1
    else return .error s!"line {line}: unexpected character `{c}`"
  return .ok out

/-! ## Parser -/

abbrev P := StateT Nat (Except String)

structure Src where
  toks : Array (Tok × Nat)

def Src.peek (s : Src) (i : Nat) : Option Tok := (s.toks[i]?).map (·.1)
def Src.lineAt (s : Src) (i : Nat) : Nat :=
  (s.toks[i]?).map (·.2) |>.getD ((s.toks.back?.map (·.2)).getD 1)

def fail {α} (s : Src) (msg : String) : P α := do
  let i ← get
  let at_ := match s.peek i with | some t => s!"at `{t.show}`" | none => "at the end"
  throw s!"line {s.lineAt i}: {msg} {at_}"

def next (s : Src) : P (Option Tok) := do
  let i ← get
  let t := s.peek i
  if t.isSome then set (i + 1)
  return t

def isSym (s : Src) (x : String) : P Bool := do
  return s.peek (← get) == some (.sym x)

def expectSym (s : Src) (x : String) : P Unit := do
  if ← isSym s x then set ((← get) + 1) else fail s s!"expected `{x}`"

def peekIdent (s : Src) : P (Option String) := do
  match s.peek (← get) with
  | some (.ident n) => return some n
  | _ => return none

def expectIdent (s : Src) (name : String) : P Unit := do
  match ← next s with
  | some (.ident n) => if n == name then return () else fail s s!"expected `{name}`"
  | _ => fail s s!"expected `{name}`"

def strLit (s : Src) : P String := do
  match ← next s with
  | some (.str x) => return x
  | _ => fail s "expected a string"

def natLit (s : Src) : P Nat := do
  match ← next s with
  | some (.nat n) => return n
  | _ => fail s "expected a natural number"

def hexLit (s : Src) : P ByteArray := do
  let x ← strLit s
  match hexBytes x with
  | some b => return b
  | none => fail s "expected a hex string"

def openParen (s : Src) (name : String) : P Unit := do
  expectIdent s name
  expectSym s "("

mutual
-- Fuel is the token count: every nesting level consumes at least one token.
def nodeTerm : Nat → Src → P DataVal
  | 0, s => fail s "seed: term nesting too deep"
  | n + 1, s => do
    match ← peekIdent s with
    | some "tok" => do
      openParen s "tok"; let k ← natLit s; expectSym s ","; let b ← hexLit s; expectSym s ")"
      return tokenD k b
    | some "gap" => do
      openParen s "gap"; let b ← hexLit s; expectSym s ")"
      return gapD b
    | some "missing" => do
      openParen s "missing"; let k ← natLit s; expectSym s ")"
      return missingD k
    | some "branch" => do
      openParen s "branch"; let k ← natLit s; expectSym s ","; let ks ← nodeList n s; expectSym s ")"
      return branchD k (nodesD ks)
    | some "ref" => do
      openParen s "ref"; let x ← strLit s; expectSym s ")"
      return refD x
    | some "region" => do
      openParen s "region"
      let p ← strLit s; expectSym s ","
      let t ← strLit s; expectSym s ","
      let lo ← natLit s; expectSym s ","
      let hi ← natLit s; expectSym s ","
      let m ← hexLit s; expectSym s ")"
      return regionD p t lo hi m
    | _ => fail s "expected a syntax node term (tok/gap/missing/branch/ref/region)"

def nodeList : Nat → Src → P (List DataVal)
  | 0, s => fail s "seed: term nesting too deep"
  | n + 1, s => do
    expectSym s "["
    if ← isSym s "]" then set ((← get) + 1); return []
    let mut out : Array DataVal := #[]
    for _ in [0:s.toks.size] do
      out := out.push (← nodeTerm n s)
      if ← isSym s "," then set ((← get) + 1) else break
    expectSym s "]"
    return out.toList
end

def fileTerm (s : Src) : P DataVal := do
  openParen s "fd"
  let g ← strLit s; expectSym s ","
  let p ← strLit s; expectSym s ","
  let a ← natLit s; expectSym s ","
  let kc ← natLit s; expectSym s ","
  let b ← natLit s; expectSym s ","
  let l ← natLit s; expectSym s ","
  let src ← strLit s; expectSym s ","
  let u ← strLit s; expectSym s ","
  let root ← nodeTerm (s.toks.size + 1) s; expectSym s ")"
  return fileD ⟨g, p, a, kc, b, l, src, u⟩ root

def itemTerm (s : Src) : P DataVal := do
  openParen s "id_"
  let g ← strLit s; expectSym s ","
  let k ← strLit s; expectSym s ","
  let n ← strLit s; expectSym s ","
  let lead ← nodeList (s.toks.size + 1) s; expectSym s ","
  let core ← nodeList (s.toks.size + 1) s; expectSym s ","
  let tr ← hexLit s; expectSym s ")"
  return itemD g k n lead core tr

def objectTerm (s : Src) : P DataVal := do
  match ← peekIdent s with
  | some "fd" => fileTerm s
  | some "id_" => itemTerm s
  | _ => fail s "expected an object term (fd/id_)"

def payloadTerm (s : Src) : P Payload := do
  match ← peekIdent s with
  | some "raw" => do
    openParen s "raw"; let b ← hexLit s; expectSym s ")"
    return .raw b
  | some "cfg" => do
    openParen s "cfg"
    let k ← strLit s; expectSym s ","
    let src ← strLit s; expectSym s ","
    let b ← hexLit s; expectSym s ")"
    return .cfg k src b
  | some "syn" => do
    openParen s "syn"
    let fdv ← fileTerm s; expectSym s ")"
    match fileInfo? fdv with
    | some _ => return .syn fdv
    | none => fail s "syn payload does not hold a syn.File"
  | _ => fail s "expected a payload term (raw/cfg/syn)"

def parse (text : String) : Except String Seed := do
  let toks ← lex text
  let s : Src := { toks }
  let go : P Seed := do
    let mut seed : Seed := {}
    for _ in [0:toks.size + 1] do
      if (← get) ≥ toks.size then break
      match ← peekIdent s with
      | some "repository" => do
        openParen s "repository"; seed := { seed with repo := ← strLit s }; expectSym s ")"; expectSym s "."
      | some "commit" => do
        openParen s "commit"; seed := { seed with commit := ← strLit s }; expectSym s ")"; expectSym s "."
      | some "object" => do
        openParen s "object"
        let id ← strLit s; expectSym s ","
        let v ← objectTerm s; expectSym s ")"; expectSym s "."
        seed := { seed with objects := seed.objects ++ [(id, v)] }
      | some "file" => do
        openParen s "file"
        let path ← strLit s; expectSym s ","
        let mode ← strLit s; expectSym s ","
        let sha ← strLit s; expectSym s ","
        let lvl ← strLit s; expectSym s ","
        let pl ← payloadTerm s; expectSym s ")"; expectSym s "."
        seed := { seed with files := seed.files ++ [{ path, mode, sha256 := sha, level := lvl, payload := pl }] }
      | _ => fail s "expected a seed clause (repository/commit/object/file)"
    return seed
  return (← go.run 0).1

/-! ## Guards: a tiny tree survives derivation and compilation blind -/

def guardRoot : DataVal :=
  branchD 0 (nodesD [tokenD 5 "fn".toUTF8, gapD " ".toUTF8, tokenD 6 "main".toUTF8, gapD "\n".toUTF8])

def guardFile : DataVal :=
  fileD ⟨"rust", "pin", 1, 3, 0, 8, "source:guard", ""⟩ guardRoot

def guardBytes : ByteArray := "fn main\n".toUTF8

#guard hexBytes (hexEncode guardBytes) == some guardBytes
#guard (renderFileTerm guardFile).toOption.isSome
#guard match renderFileTerm guardFile with
  | .ok t =>
    let text := s!"repository(\"r\").\nfile(\"a.txt\", \"100644\", \"{Noema.Hash.sha256HexBA guardBytes}\", \"syntax\", syn({t})).\n"
    match parse text with
    | .ok seed =>
      match compileFiles seed with
      | .ok [("a.txt", b)] => b == guardBytes
      | _ => false
    | .error _ => false
  | .error _ => false
#guard match parse "file(\"a.txt\", \"100644\", \"00\", \"bytes\", raw(\"ff\"))." with
  | .ok seed =>
    match compileFiles seed with
    | .error _ => true
    | .ok _ => false
  | .error _ => false

end SyntaxLang.Seed
