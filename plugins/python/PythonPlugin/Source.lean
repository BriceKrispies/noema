import PythonPlugin.Link
import PythonPlugin.Ast
import Noema.Layer1.SourceSeq
import Noema.Api.Json

/-! A compiler product belongs to the exact path as well as its contents.
CPython uses the path as co_filename in every nested code object. PYX1
preserves the AST, flags, constants, bytecode, closures and line tables in
the plugin's data format. Never unmarshal or instantiate a code object. -/
namespace PythonPlugin.Source
open Noema Noema.Layer1
open Noema.Json (J)

def version := "3.10.6"
def key (path sha : String) := "py.source.compiler:" ++ sha ++ ":" ++ path
private def fileTy := "py.source.Module"
private def codeTy := "py.source.Code"

private def types : List (ObjId × SemObject) :=
  [SourceSeq.object,
   (codeTy, .type ⟨0, [⟨"Code", [.str,.int,.int,.int,.int,.int,.int,.int,.str,
      SourceSeq.ty .str, SourceSeq.ty .str, SourceSeq.ty .str, SourceSeq.ty .str]⟩]⟩),
   (fileTy, .type ⟨0, [⟨"CPython", [.str,.str,.str,.str,.str,.str,.bytes,
      SourceSeq.ty (.adt codeTy [])]⟩]⟩)]

private def names (v : PVal) : Except String DataVal := do
  let .tuple xs := v | throw "expected CPython symbol tuple"
  let strings ← xs.toArray.mapM fun x => do
    let some s := textOf? x | throw "invalid CPython symbol"
    return strD s
  return SourceSeq.pack strings

private def number (v : PVal) : Except String DataVal := do
  let .int false _ := v | throw "expected a nonnegative code field"
  return natD (natV v)

/-- Depth-first code inventory. The outer table, closure names and line
information are immediately queryable, with nested constants kept in PYX. -/
private def codes : Nat → String → PVal → Array DataVal → Except String (Array DataVal)
  | 0, _, _, _ => throw "CPython code nesting exceeds the input"
  | fuel+1, path, v, acc => do
    let .code [argc, pos, kw, locals, stack, flags, .bytes instructions, .tuple constants, ns, vars,
               free, cells, filename, nm, first, .bytes _, .bytes _] := v | throw "invalid CPython code layout"
    let some name := textOf? nm | throw "invalid code name"
    unless textOf? filename == some path do throw "CPython code filename differs from source"
    if acc.isEmpty && name != "<module>" then throw "missing CPython module code"
    let row := DataVal.con codeTy 0 [strD name, ← number first, ← number argc, ← number pos,
      ← number kw, ← number locals, ← number stack, ← number flags, strD (Hash.sha256HexBA instructions),
      ← names ns, ← names vars, ← names free, ← names cells]
    let mut out := acc.push row
    for child in constants do
      if child matches .code _ then out ← codes fuel path child out
    return out

private def checked (path : String) (size : Nat) (data : ByteArray) : Except String (Blob × DataVal) := do
  let b ← decodeBlob data
  unless b.pyVersion == version.toUTF8 && b.sourceLen == size && b.path == path.toUTF8 &&
      putBlob b == data do throw "CPython input, version or canonical encoding differs"
  discard (moduleOf (size + 64) b.tree)
  let rows ← codes (size + 1) path b.code #[]
  return (b, SourceSeq.pack rows)

def objects (path sha : String) (size : Nat) (syntaxId : ObjId) (tree : SemObject) (data : ByteArray) :
    Except String (List (ObjId × SemObject)) := do
  let (_, rows) ← checked path size data
  let v := DataVal.con fileTy 0 [strD version, strD path, strD sha, strD syntaxId,
    strD (Hash.contentIdOfBA tree).hex, strD (Hash.sha256HexBA data), bytesD data, rows]
  return types ++ [(key path sha, .value ⟨.adt fileTy [],v⟩)]

def replay (snap : Snapshot) (path sha : String) (bytes : ByteArray) : Except String (Blob × DataVal) := do
  let some (.value ⟨.adt t [], .con id 0 [.lit (.str pin), .lit (.str p), .lit (.str s), .lit (.str treeId),
        .lit (.str treeHash), .lit (.str digest), .lit (.bytes data), rows]⟩) := snap.get? (key path sha)
    | throw "missing CPython compiler product"
  let some tree := snap.get? treeId | throw "missing linked Python syntax"
  unless t == fileTy && id == fileTy && pin == version && p == path && s == sha &&
      Hash.sha256HexBA bytes == sha && treeId == "syn.tree:python:" ++ sha &&
      (Hash.contentIdOfBA tree).hex == treeHash && Hash.sha256HexBA data == digest do
    throw "CPython source, syntax or compiler digest changed"
  let (blob, rebuilt) ← checked path bytes.size data
  unless rebuilt == rows do throw "CPython code inventory changed"
  return (blob, rows)

private def symbols (v : DataVal) : Except String J := do
  let some ns := SourceSeq.unpack v | throw "invalid symbol table"
  let names ← ns.mapM fun x => do
    let .lit (.str s) := x | throw "invalid symbol"
    return J.str s
  return .arr names

def describe (blob : Blob) (tree : DataVal) (kind name : Option String) : Except String J := do
  let some entries := SourceSeq.unpack tree | throw "invalid code table"
  let mut code := #[]
  for row in entries do
    let .con _ 0 [.lit (.str n),.lit (.int first),.lit (.int argc),.lit (.int pos),.lit (.int kw),
        .lit (.int locals),.lit (.int stack),.lit (.int flags),.lit (.str sha),ns,vars,free,cells] := row
      | throw "invalid CPython inventory row"
    if name.all (· == n) then
      code := code.push (J.obj [("name",.str n),("line",.num first),("arguments",.num argc),
        ("positionalOnly",.num pos),("keywordOnly",.num kw),("localCount",.num locals),
        ("stack",.num stack),("flags",.num flags),("bytecodeSha256",.str sha),
        ("names",← symbols ns),("variables",← symbols vars),("free",← symbols free),("cells",← symbols cells)])
  let nodes := collectAst (blob.sourceLen + 64) blob.tree 0 "" #[]
  let mut spans := #[]
  for n in nodes, index in [:nodes.size] do
    if (kind.any (· == n.cls) || (kind.isNone && !n.codeName.isEmpty)) && name.all (· == n.codeName) then
      spans := spans.push (J.obj [("index",.num index),("parent",.num n.parent),("kind",.str n.cls),
        ("name",.str n.codeName),("qualified",.str n.qual),
        ("range",if n.hasPos then .arr [.num n.sl,.num n.sc,.num n.el,.num n.ec] else .null)])
  return .obj [("compiler",.str ("CPython " ++ version)),("code",.arr code.toList),
    ("nodeCount",.num nodes.size),("nodes",.arr spans.toList)]

end PythonPlugin.Source
