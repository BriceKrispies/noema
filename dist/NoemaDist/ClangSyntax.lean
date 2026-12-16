import Lean
import Noema.Api.Json
import Noema.Layer1.Plugin
import Noema.Graph.Hash
import NoemaShell.Plugin
import Noema.Layer1.SourceSeq

/-! The C preprocessor's raw token language. Includes, macros and C evaluation
are outside this lexer. Each terminal is checked against Clang's spelling and
physical byte offset before its NSYN tree enters the store, including Clang's
escaped diagnostic spelling and line-spliced physical lexemes. -/
namespace NoemaDist.ClangSyntax
open Noema NoemaShell Noema.Layer1

private def pin := "clang version 23.1.1"
private def modelId := "c.source.RawTokenSequence"
private def key (sha : String) := "c.source.raw-tokens:" ++ sha
private def types : List (ObjId × SemObject) :=
  [SourceSeq.object,(modelId,.type ⟨0,[⟨"ClangTokens",[SourceSeq.ty .str,.bytes]⟩]⟩)]

private def punctuation : List (String × String) :=
  (("l_square r_square l_paren r_paren l_brace r_brace period ellipsis amp ampamp ampequal " ++
    "star starequal plus plusplus plusequal minus arrow minusminus minusequal tilde exclaim " ++
    "exclaimequal slash slashequal percent percentequal less lessless lessequal lesslessequal " ++
    "greater greatergreater greaterequal greatergreaterequal caret caretequal pipe pipepipe " ++
    "pipeequal question colon semi equal equalequal comma hash hashhash").splitOn " ").zip
    ("[ ] ( ) { } . ... & && &= * *= + ++ += - -> -- -= ~ ! != / /= % %= < << <= <<= > >> >= >>= ^ ^= | || |= ? : ; = == , # ##".splitOn " ")

private def validToken (kind spelling : String) (fixed : Option String) : Bool := Id.run do
  let clean := (spelling.replace "\\\r\n" "").replace "\\\n" ""
  if let some op := fixed then return clean == op
  if kind == "unknown" then return clean.toList.all (fun c => c.isWhitespace || c.toNat == 11 || c.toNat == 12)
  if kind == "comment" then return clean.startsWith "//" || (clean.startsWith "/*" && clean.endsWith "*/")
  if kind == "raw_identifier" then
    let c :: cs := clean.toList | return false
    let first := fun (x : Char) => x.isAlpha || x == '_' || x == '$'
    return first c && cs.all (fun x => first x || x.isDigit)
  if kind == "numeric_constant" then return clean.toList.head?.any (fun c => c.isDigit || c == '.')
  for pref in ["","wide_","utf8_","utf16_","utf32_"] do
    for (tag,q) in [("string_literal","\""),("char_constant","'")] do
      if kind == pref ++ tag then return clean.endsWith q && ["","L","U","u","u8"].any (fun s => clean.startsWith (s ++ q))
  return false

private def render (v : ValueDecl) : Except String ByteArray := do
  let .con _ 0 [names,.lit (.bytes blob)] := v.val | throw "invalid C raw-token model"
  let some kinds := SourceSeq.unpack names | throw "invalid Clang token vocabulary"
  let kinds ← kinds.toArray.mapM fun d => do
    let .lit (.str s) := d | throw "invalid Clang token kind"
    pure s
  -- Stream the canonical NSYN production for one sequence of terminals. The
  -- general decoder materializes every item; an amalgamation only needs its
  -- input blob, a small vocabulary and the growing writer output here.
  unless blob.extract 0 4 == magic do throw "invalid C NSYN header"
  let (version,p) ← readNum blob 4
  let (grammar,p) ← readString blob p
  let (compiler,p) ← readString blob p
  let (abi,p) ← readNum blob p
  let (codes,p) ← readNum blob p
  let (base,p) ← readNum blob p
  let (length,p) ← readNum blob p
  unless version == 1 && grammar == "clang-c-raw" && compiler == pin && abi == 1 && base == 0 &&
      codes == kinds.size && kinds[0]? == some "preprocessing-token-sequence" do
    throw "invalid C raw-token grammar"
  let (root,p) ← readNum blob p
  let (count,start) ← readNum blob p
  unless root == 1 && length ≤ 16 * 1024 * 1024 && count ≤ 4000000 && count ≤ blob.size - start do
    throw "invalid C token sequence size"
  let vocabulary := kinds.map fun k => (k,punctuation.lookup k)
  let mut pos := start
  let mut bytes := ByteArray.emptyWithCapacity length
  for _ in [:count] do
    let (tag,next) ← readNum blob pos
    unless tag % 4 == 0 && tag > 0 do throw "invalid raw terminal"
    let some (kind,fixed) := vocabulary[tag / 4]? | throw "unknown raw token code"
    let (raw,stop) ← readBytes blob next
    let some spelling := String.fromUTF8? raw | throw "unsupported C source encoding"
    unless validToken kind spelling fixed do throw s!"unsupported Clang token {kind}"
    bytes := bytes ++ raw
    pos := stop
  unless bytes.size == length && pos == blob.size do throw "invalid C lexical tree extent"
  return bytes

private def claims (path : String) : Bool :=
  (extensionOf path).any (fun ext => ["c","h","inc"].contains ext)

/-- Clang is part of the installed Lean distribution. Do not search a
target directory, use a command shell, run Lake, or consult target settings. -/
def resolve : IO (Option System.FilePath) := do
  unless System.Platform.isWindows do return none
  if let some rootPath ← IO.getEnv "LEAN_SYSROOT" then
    let root := System.FilePath.mk rootPath
    if root.isAbsolute then return some (root / "bin")
  let home ← match ← IO.getEnv "ELAN_HOME" with
    | some dir => pure (some (System.FilePath.mk dir))
    | none => pure ((← IO.getEnv "USERPROFILE").map fun d => System.FilePath.mk d / ".elan")
  let some home := home | return none
  unless home.isAbsolute do return none
  return some (home / "toolchains" / ("leanprover--lean4---v" ++ Lean.versionString) / "bin")

private def pins : List (String × String) := [
  ("clang.exe","8cf0b3d3c1b0211e3f2798074a376d01254d17e4ae8e5b3c510f2613727da449"),
  ("libclang-cpp.dll","b991ed9af92868e4f9fe3aa13350ecef526086ee2e133396baa6f8df195c8c95"),
  ("libLLVM-23.dll","9f2a5cf9abb17ff828a8abc05e9d70fa58753f709e95be98ecb24ae7c14c1962"),
  ("libc++.dll","8a9deaac6d2f4d2de468a544d1f35cd0dd4bcde03cda3cfb76fb9674749828d4"),
  ("zlib1.dll","94dd0a72d4da79e25294a91d1edf902d76eade7512d9218609a5fe43e3a7397a")]

def tools (dir : Option System.FilePath) : List IngestTool :=
  dir.toList.flatMap fun root => pins.map fun (name,_) => ⟨root / name,claims⟩

private def checkCompiler (inputs : SourceInputs) (bin : System.FilePath) : IO Unit := do
  for (name,digest) in pins do
    unless inputs.toolDigest (bin / name) == some digest do
      throw (IO.userError s!"Clang compiler pin differs for {name}")

private def parseRefusal (reason : String) : Bool := Id.run do
  let [errors,"ERROR,",missing,"MISSING","nodes"] := reason.splitOn " " | return false
  let some n := errors.toNat? | return false
  let some m := missing.toNat? | return false
  return n + m > 0

def writer (normal : SourceWriter) : SourceWriter := fun snap path sha =>
  normal snap path sha <|> do
    guard (claims path)
    let obj ← snap.get? (key sha)
    return do
      let .value v := obj | throw "missing C raw-token sequence"
      unless v.ty == .adt modelId [] do throw "invalid Clang model type"
      let bytes ← render v
      unless Hash.sha256HexBA bytes == sha do throw "C token writer differs from Git"
      return bytes

def read (inputs : SourceInputs) (worker : System.FilePath) (compiler : Option System.FilePath)
    (bytes : ByteArray) (reason : String) : IO (Except String SourceElaboration) := do
  unless parseRefusal reason do return .error reason
  let some bin := compiler | return .error s!"{reason}. No installed Clang raw lexer"
  if bytes.size > 16 * 1024 * 1024 then return .error "C source exceeds the 16 MiB raw-token input limit"
  try
    checkCompiler inputs bin
    IO.FS.withTempDir fun dir => do
      IO.FS.writeBinFile (dir / "input.c") bytes
      let p ← IO.Process.output {
        cmd := worker.toString, cwd := dir
        args := #["--clang-raw",(bin / "clang.exe").toString]}
      unless p.exitCode == 0 do return .error s!"{reason}. Clang raw lexer: {p.stderr.trimAscii}"
      let blob ← IO.FS.readBinFile (dir / "tree.nsyn")
      return do
        let .arr names ← Noema.Json.parse p.stdout | throw "missing token vocabulary"
        let kinds ← names.toArray.mapM fun j => do
          let .str name := j | throw "invalid token kind"
          pure (strD name)
        let v : ValueDecl := ⟨.adt modelId [],.con modelId 0 [SourceSeq.pack kinds,bytesD blob]⟩
        unless (← render v) == bytes do throw "Clang token tree differs from Git"
        return {
          objects := types ++ [(key (Hash.sha256HexBA bytes),.value v)]
          level := .syntax
          reason := s!"{pin} raw preprocessing tokens with exact lexical replay. C parse refused: {reason}"}
  catch e => return .error s!"{reason}. Clang raw lexer: {e}"

end NoemaDist.ClangSyntax
