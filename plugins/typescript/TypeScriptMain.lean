import TypeScriptPlugin.Export
import TypeScriptPlugin.Census
import TypeScriptPlugin.NumStr
/-!
# `noema-ts`: the TypeScript checker export, decoded and checked (WG-6541)

    noema-ts roundtrip EXPORT    decode, check the references, re-encode: the bytes must be identical
    noema-ts census EXPORT       the census: every node kind classified, every refusal with its location
    noema-ts numbers FIXTURE     the JavaScript number and string fixture checked against the kernel's binary64 model

Both exit 1 when the export is not canonical or not well formed.
-/
open TypeScriptPlugin.Export TypeScriptPlugin.Census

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
  | _ =>
    IO.eprintln "usage: noema-ts roundtrip EXPORT | census EXPORT | numbers FIXTURE"
    pure 2
