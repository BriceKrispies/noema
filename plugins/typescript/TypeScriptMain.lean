import TypeScriptPlugin.Export
import TypeScriptPlugin.Census
import TypeScriptPlugin.NumStr
import TypeScriptPlugin.JsCensus
import TypeScriptPlugin.JsAgree
import TypeScriptPlugin.QueryCmd
/-!
# `noema-ts`: the TypeScript checker export, decoded and checked (WG-6541)

    noema-ts roundtrip EXPORT    decode, check the references, re-encode: the bytes must be identical
    noema-ts census EXPORT       the census: every node kind classified, every refusal with its location
    noema-ts numbers FIXTURE     the JavaScript number and string fixture checked against the kernel's binary64 model
    noema-ts js-census EXPORT PROJECT OUT.tsv
                                 the JavaScript layer-3 census of the checked program; the l2.up rows go to OUT.tsv
    noema-ts js-agree EXPORT PROJECT CASES EXPECTED
                                 per-function agreement: the reference machine against the expectations (WG-6576)
    noema-ts js-literals NODE.tsv the numeric literal bits of Node against the translation's decimal reading

Both exit 1 when the export is not canonical or not well formed.
-/
open TypeScriptPlugin.Export TypeScriptPlugin.Census
open TypeScriptPlugin.JsTree TypeScriptPlugin.JsTranslate TypeScriptPlugin.JsCensus TypeScriptPlugin.JsAgree

/-- The checked program as a tree, with the source text of each file read from the project directory. -/
def loadTree (exportPath projectDir : String) : IO (Except String Tree) := do
  let text ← IO.FS.readFile exportPath
  match decode text with
  | .error e => return .error e
  | .ok d =>
    let mut srcs : Array (Array UInt16) := #[]
    for f in d.files do
      let s ← IO.FS.readFile (projectDir ++ "/" ++ unitsStr f.path)
      srcs := srcs.push (utf16Units s)
    return .ok { Tree.ofDoc d with srcs := srcs }

/-- The definitions that do not have their declared type under the program: named, or none. -/
def untyped (P : Noema.Program) (defs : List (Noema.DefId × Noema.DefDecl)) : List String :=
  defs.filterMap fun (p : Noema.DefId × Noema.DefDecl) => if typeChecks P p.2 then none else some s!"UNTYPED {p.1}"

def loadDoc (path : String) : IO (Except String Doc) := do
  let text ← IO.FS.readFile path
  pure (decode text)

def main (args : List String) : IO UInt32 := do
  match args with
  | ["roundtrip", path] =>
    match ← loadDoc path with
    | .error e =>
      IO.eprintln s!"ROUNDTRIP-FAIL decode: {e}"
      pure 1
    | .ok d =>
      let problems := d.check
      if !problems.isEmpty then
        for p in problems do IO.eprintln s!"CHECK {p}"
        IO.eprintln s!"ROUNDTRIP-FAIL {problems.length} reference problem(s)"
        pure 1
      else
        let text ← IO.FS.readFile path
        if d.encode == text then
          IO.println s!"ROUNDTRIP-OK bytes={text.utf8ByteSize} files={d.files.length} nodes={d.nodes.length} types={d.types.length} symbols={d.syms.length} imports={d.imports.length} diags={d.diags.length}"
          pure 0
        else
          IO.eprintln "ROUNDTRIP-FAIL re-encoding differs from the input"
          pure 1
  | ["census", path] =>
    match ← loadDoc path with
    | .error e =>
      IO.eprintln s!"CENSUS-FAIL decode: {e}"
      pure 1
    | .ok d =>
      let problems := d.check
      if !problems.isEmpty then
        for p in problems do IO.eprintln s!"CHECK {p}"
        pure 1
      else
        for l in report path d do IO.println l
        pure 0
  | ["numbers", path] =>
    let text ← IO.FS.readFile path
    match TypeScriptPlugin.NumStr.check text with
    | .error e =>
      IO.eprintln s!"NUMBERS-FAIL {e}"
      pure 1
    | .ok (n, s) =>
      IO.println s!"NUMBERS-OK numbers={n} strings={s} selftest=ok"
      pure 0
  | ["js-census", exp, proj, out] =>
    match ← loadTree exp proj with
    | .error e =>
      IO.eprintln s!"JS-CENSUS-FAIL {e}"
      pure 1
    | .ok t =>
      let r := run t
      let rows := r.rows
      let defs := defsOf r
      let P := program defs
      for l in report exp t rows do IO.println l
      for l in untyped P defs do IO.println l
      IO.FS.writeFile out (String.join (upRows rows |>.map (· ++ "
")))
      IO.println s!"JS-CENSUS-OK upRows={rows.length} wrote {out}"
      pure (if (untyped P defs).isEmpty then 0 else 1)
  | ["js-agree", exp, proj, cases, expected] =>
    match ← loadTree exp proj with
    | .error e =>
      IO.eprintln s!"JS-AGREE-FAIL {e}"
      pure 1
    | .ok t =>
      let defs := defsOf (run t)
      let P := program defs
      let lines := caseLines (← IO.FS.readFile cases)
      let (n, bad) := agreeAll P lines (parseExpected (← IO.FS.readFile expected))
      for b in bad do IO.println b
      IO.println s!"AGREE {n} of {lines.length} cases; disagreements {bad.length}"
      pure (if bad.isEmpty then 0 else 1)
  | ["js-dump", exp, proj, name] =>
    match ← loadTree exp proj with
    | .error e =>
      IO.eprintln s!"JS-DUMP-FAIL {e}"
      pure 1
    | .ok t =>
      for n in t.nodes do
        if (n.kind == "FunctionDeclaration" || n.kind == "VariableDeclaration" || n.kind == "EnumDeclaration") && (t.nameSym? n.id).map t.symName == some name then
          for l in dump t n.id 0 do IO.println l
      pure 0
  | ["js-literals", nodeFile] =>
    let (n, bad) := literalCheck (caseLines (← IO.FS.readFile nodeFile))
    for b in bad do IO.println b
    IO.println s!"LITERALS {n} agree; disagreements {bad.length}"
    pure (if bad.isEmpty then 0 else 1)
  | "query-l2" :: r => TypeScriptPlugin.QueryCmd.run r true
  | "query-facts" :: r => TypeScriptPlugin.QueryCmd.run r false
  | _ =>
    IO.eprintln "usage: noema-ts roundtrip EXPORT | census EXPORT | numbers FIXTURE | js-census EXPORT PROJECT OUT.tsv | js-agree EXPORT PROJECT CASES EXPECTED | js-literals NODE.tsv"
    pure 2
