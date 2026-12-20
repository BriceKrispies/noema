import LeanElab.Catalog
import NoemaShell.Plugin
import Noema.Api.Codec
import Noema.Layer1.SourceSeq

/-! Lossless compiler syntax for ordinary Lean files. One isolated parser serves
a command's files sequentially with the installed Lean and Lake grammars.
Source commands are parsed without elaboration. -/
namespace LeanElab.Grammar
open Lean Noema NoemaShell Noema.Layer1

def pin := "leanprover/lean4:v" ++ Lean.versionString
def modelId := "lean.grammar.Syntax"
def key (sha : String) := "lean.grammar.source:" ++ sha
def types : List (ObjId × SemObject) :=
  [SourceSeq.object,(modelId,.type ⟨0,[⟨"CompilerTree",[SourceSeq.ty .str,.bytes]⟩]⟩)]

def render (v : ValueDecl) : Except String ByteArray := do
  let .con _ 0 [kinds,.lit (.bytes packed)] := v.val | throw "invalid Lean compiler tree"
  let some entries := SourceSeq.unpack kinds | throw "invalid Lean grammar kinds"
  let names ← entries.mapM fun e => do
    let .lit (.str n) := e | throw "invalid grammar kind"
    pure n
  let tree ← decode packed
  unless tree.grammar == "lean" && tree.pin == pin && tree.abi == 1 && tree.base == 0 &&
      tree.kindCount == names.length && names.head? == some "Lean.Parser.Module.module" do
    throw "invalid compiler grammar or version"
  for x in tree.items do
    unless x.kind < tree.kindCount do throw "unknown compiler node kind"
    if x.form == .region then throw "invalid Lean syntax trivia"
  let bytes ← printE 1 tree
  unless bytes.size == tree.length do throw "invalid compiler tree extent"
  return bytes

/-- Inverse of a direct argument-plus-numeral body. Change one token of
the compiler tree. In particular, intervening comments and physical line
endings remain writer facts. The caller authenticates the binding and the
typed old and new bodies before requesting this inverse. -/
def replaceNatAddend (v : ValueDecl) (lo hi : Nat) (ids : List String) (old new : Nat) :
    Except String ValueDecl := do
  let .con _ 0 [kinds,.lit (.bytes packed)] := v.val | throw "invalid compiler syntax"
  let tree ← decode packed
  let mut pos := 0
  let mut tokens := #[]
  for it in tree.items, i in [:tree.items.size] do
    let stop := pos + it.text.size
    if it.form == .token && pos < hi && lo < stop then
      unless lo ≤ pos && stop ≤ hi do throw "partial token in definition"
      let some text := String.fromUTF8? it.text | throw "invalid token encoding"
      tokens := tokens.push (i,text)
    pos := stop
  let #[(_,arg),(_,"+"),(idx,num)] := tokens | throw "unsupported inverse for Nat addition"
  unless ids.contains arg && num == toString old && old != new do
    throw "Nat addition differs from the checked body"
  let some it := tree.items[idx]? | throw "missing numeral"
  let text := (toString new).toUTF8
  let updated := {tree with
    length := tree.length - it.text.size + text.size
    items := tree.items.modify idx fun token => {token with text}}
  return ⟨.adt modelId [],.con modelId 0 [kinds,bytesD (encode updated)]⟩

def writer : SourceWriter := fun snap path sha => do
  guard (path.endsWith ".lean")
  let obj ← snap.get? (key sha)
  return do
    let .value v := obj | throw "missing Lean compiler tree"
    let bytes ← render v
    unless Hash.sha256HexBA bytes == sha do throw "Lean syntax writer differs from Git"
    Proof.verifyWriter snap path sha bytes
    return bytes

/-! The replay input is precisely one authenticated compiler step. Its output
list can repeat shared type declarations. Each distinct key has one canonical
encoding, in order of first occurrence. The caller supplies the original Git
blob independently of the step. No parser or declaration claim follows. -/
namespace Replay

abbrev Rows := List (ObjId × ByteArray)
abbrev Objects := List (ObjId × SemObject)

def Canonical (rows : Rows) (os : Objects) : Prop :=
  os.map (fun e => (e.1, Canon.encObject e.2)) = rows.map (fun e => (e.1, e.2.bytes))

private def found? {α : Type} (x : Option α) : Option {a // x = some a} :=
  match x with
  | some a => some ⟨a, rfl⟩
  | none => none

private def decodeRows : (rows : Rows) → Option { os : Objects // Canonical rows os }
  | [] => some ⟨[], rfl⟩
  | (k, b) :: rest => do
    let ⟨obj, h⟩ ← found? (Fast.decodeCanonicalBA b)
    let ⟨os, tail⟩ ← decodeRows rest
    return ⟨(k, obj) :: os, by
      unfold Canonical at *
      simp only [List.map_cons, (Fast.decodeCanonicalBA_spec h).2, tail]⟩

private def require? (p : Prop) [Decidable p] : Option (PLift p) :=
  if h : p then some ⟨h⟩ else none

private def success? {α : Type} (x : Except String α) : Option {a // x = .ok a} :=
  match x with
  | .ok a => some ⟨a, rfl⟩
  | .error _ => none

/-- The exact writer registered by this plugin succeeds on the isolated view
of the canonical step outputs. The tree it reads is a well-typed compiler tree.
Equality is on complete physical bytes, independent of digest injectivity. -/
def Exact (path compiler : String) (source : ByteArray) (rows : Rows) (outputs : List ObjId) : Prop :=
  let sha := Hash.sha256HexBA source
  compiler = Lean.versionString ∧
  ∃ (os : Objects) (view : Snapshot) (v : ValueDecl),
    Canonical rows os ∧ os.map Prod.fst = outputs.eraseDups ∧
    outputs.take 3 = [SourceSeq.id, modelId, key sha] ∧
    outputs.filter (·.startsWith "lean.grammar.source:") = [key sha] ∧
    Ingest.writerView Repo.genesisSnap (Snapshot.ofList os)
      (outputs.map (·, none)) = .ok view ∧
    (∀ e ∈ types, view.get? e.1 = some e.2) ∧
    view.get? (key sha) = some (.value v) ∧ v.ty = .adt modelId [] ∧
    ValTy view.toProgram v.val.toValue v.ty ∧
    writer view path sha = some (.ok source)

def certificate? (path compiler : String) (source : ByteArray) (rows : Rows) (outputs : List ObjId) :
    Option (PLift (Exact path compiler source rows outputs)) := do
  let ⟨version⟩ ← require? (compiler = Lean.versionString)
  guard (String.fromUTF8? source).isSome
  let sha := Hash.sha256HexBA source
  let ⟨head⟩ ← require? (outputs.take 3 = [SourceSeq.id, modelId, key sha])
  let ⟨unique⟩ ← require? (outputs.filter (·.startsWith "lean.grammar.source:") = [key sha])
  let ⟨os, canonical⟩ ← decodeRows rows
  let ⟨keys⟩ ← require? (os.map Prod.fst = outputs.eraseDups)
  let ⟨view, projected⟩ ← success? (Ingest.writerView Repo.genesisSnap (Snapshot.ofList os)
    (outputs.map (·, none)))
  let ⟨schema⟩ ← require? (types.all (fun e => decide (view.get? e.1 = some e.2)) = true)
  let ⟨.value v, hv⟩ ← found? (view.get? (key sha)) | none
  let ⟨model⟩ ← require? (v.ty = .adt modelId [])
  let ⟨typed⟩ ← require? (DataVal.check view.toProgram v.ty v.val = true)
  let ⟨result, called⟩ ← found? (writer view path sha)
  let ⟨printed, rendered⟩ ← success? result
  let ⟨same⟩ ← require? ((printed == source) = true)
  return ⟨⟨version, os, view, v, canonical, keys, head, unique, projected,
    fun e he => of_decide_eq_true (List.all_eq_true.mp schema e he), hv, model,
    DataVal.check_sound typed, by rw [called, rendered, beq_iff_eq.mp same]⟩⟩

end Replay

def replayExact (path compiler : String) (source : ByteArray) (rows : Replay.Rows)
    (outputs : List ObjId) : Bool :=
  (Replay.certificate? path compiler source rows outputs).isSome

theorem replayExact_sound {path compiler : String} {source : ByteArray}
    {rows : Replay.Rows} {outputs : List ObjId}
    (h : replayExact path compiler source rows outputs = true) :
    Replay.Exact path compiler source rows outputs :=
  ((Replay.certificate? path compiler source rows outputs).get h).down

private abbrev ParserProcess := IO.Process.Child {stdin := .piped,stdout := .piped}

/-- Resolve a module in a tracked source census. Each component is one filename
segment. A root match and a second suffix match are ambiguous. -/
def moduleSource? (files : Array String) (parts : List String) : Option String := Id.run do
  let valid := fun (s : String) => s != "" && s != "." && s != ".." &&
    s.toList.all (fun c => !['/', '\\', ':', '\x00'].contains c)
  unless !parts.isEmpty && parts.all valid do return none
  let suffix := String.intercalate "/" parts ++ ".lean"
  let nested := ("/" ++ suffix).toList
  let #[path] := files.filter (fun f => f == suffix || nested.isSuffixOf f.toList) | return none
  return some path

/-- Resolve only unambiguous project modules from the Git tree. The walk and
all imported blobs become dependencies of this file's incremental step. -/
private def sourceOf (inputs : SourceInputs) (files : Array String) (mod : String)
    (components : List Noema.Json.J) : IO Noema.Json.J := do
  let some parts := components.mapM Noema.Json.J.getStr? | return .null
  unless Lean.Name.toStringWithSep "." true (parts.foldl Lean.Name.str .anonymous) == mod do return .null
  let some path := moduleSource? files parts | return .null
  unless Ingest.safePath path && !path.contains '\x00' do return .null
  let .ok b ← inputs.bytes path | return .null
  let some text := String.fromUTF8? b | return .null
  return .arr [.str path,.str text]

private def request (inputs : SourceInputs) (ref : IO.Ref (Option ParserProcess)) (path src : String) : IO (Except String SemObject) := do
  try
    let child ← match ← ref.get with
    | some c => pure c
    | none => do
      let spec ← exporterArgs #["--lean-grammar-worker"]
      let c ← IO.Process.spawn {spec with stdin := .piped, stdout := .piped, stderr := .inherit}
      ref.set (some c)
      pure c
    child.stdin.putStrLn (Noema.Json.J.arr [.str path,.str src]).render
    child.stdin.flush
    let mut files := none
    repeat
      let response ← child.stdout.getLine
      if response.isEmpty then throw (IO.userError "Lean parser exited without a response")
      let j ← IO.ofExcept (Noema.Json.parse response)
      if let some (.str mod) := j.get? "import" then
        let some (.arr components) := j.get? "components"
          | throw (IO.userError "missing Lean grammar module components")
        if files.isNone then files := some (← inputs.list "")
        let reply ← sourceOf inputs (files.getD #[]) mod components
        child.stdin.putStrLn reply.render
        child.stdin.flush
      else
        return do
          if let some (.str msg) := j.get? "error" then throw msg
          let some obj := j.get? "tree" | throw "missing Lean parser response"
          Api.decObject obj
    throw (IO.userError "Lean parser stopped")
  catch e =>
    if let some child ← ref.get then
      try child.kill catch _ => pure ()
      try discard child.wait catch _ => pure ()
    ref.set none
    return .error e.toString

def plugin : IO NoemaShell.Plugin := do
  let proc ← IO.mkRef none
  let some bin := (← IO.appPath).parent | throw (IO.userError "missing distribution directory")
  let exe := (bin / "noema-lean-index").addExtension System.FilePath.exeExtension
  let catalog := bin / "lean.catalog"
  let load ← Catalog.loader pin catalog
  let claims := fun (p : String) => p.endsWith ".lean"
  return {name := "lean-compiler-syntax", ingestTools := [⟨exe,claims⟩,⟨catalog,claims⟩], methods := fun _ => Catalog.methods, elaborators := [{
    name := "lean-compiler-syntax"
    claims
    writer
    read := fun inputs path bytes => do
      let some src := String.fromUTF8? bytes | return .error "invalid UTF-8 Lean source"
      let toolchain ← inputs.bytes "lean-toolchain"
      if let .ok b := toolchain then
        unless (String.fromUTF8? b).any (fun s => s.trimAscii == pin.toSlice) do
          return .error "repository Lean toolchain differs from the compiler parser"
      let parsed ← request inputs proc path src
      let .ok obj := parsed | return .error (match parsed with | .error msg => msg | _ => "invalid Lean syntax")
      let sha := Hash.sha256HexBA bytes
      let result : SourceElaboration := {
        objects := types ++ [(key sha,obj)],level := .syntax
        reason := "Pinned Lean parser, exact syntax writer and matching compiler readback"}
      if toolchain.isOk then return .ok (← Catalog.enrich inputs load path sha result)
      return .ok result}]}

end LeanElab.Grammar
