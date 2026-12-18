import Lake.Build.Trace
import Init.System.Platform

/-! Recompute Lake hashes in batches, without loading a project. -/

-- Git blobs arrive on stdin. Never resolve or open a path from a build trace.
-- Like CatalogWorker, accept either binary or string hashing for the whole
-- input. A trace does not say which was used. Never normalize the bytes.
private def hashInputs : IO Unit := do
  let stdin ← IO.getStdin
  repeat
    let line ← stdin.getLine
    if line.isEmpty then break
    let .arr #[.str label, .arr files] ← IO.ofExcept (Lean.Json.parse line)
      | throw (IO.userError "invalid input group")
    let dir := label.endsWith "/"
    unless dir || files.size == 1 do throw (IO.userError "invalid file input")
    let combine := fun h x => if dir then Lake.Hash.mix h x else x
    let mut binary := Lake.Hash.nil
    let mut text := some Lake.Hash.nil
    for file in files do
      let bytes ← match file with
        | .str s => pure s.toUTF8
        | .arr cells => ByteArray.mk <$> cells.mapM fun cell => do
          let n ← IO.ofExcept cell.getNat?
          unless n < 256 do throw (IO.userError "invalid input byte")
          return n.toUInt8
        | _ => throw (IO.userError "invalid input bytes")
      binary := combine binary (Lake.Hash.ofByteArray bytes)
      text := text.bind fun h => (String.fromUTF8? bytes).map (fun s => combine h (Lake.Hash.ofString s))
    let hashes := #[binary.hex] ++ text.toArray.map (·.hex)
    IO.println (Lean.Json.arr #[.str label, Lean.toJson hashes]).compress

-- Lake.inputTextFile uses ofText. Only this hash, with Lake's own line
-- ending normalization, can witness a native source dependency.
private def hashNativeText : IO Unit := do
  let stdin ← IO.getStdin
  repeat
    let line ← stdin.getLine
    if line.isEmpty then break
    match ← IO.ofExcept (Lean.Json.parse line) with
    | .arr #[.str label, .str source] =>
      IO.println (Lean.Json.arr #[.str label, .str (Lake.Hash.ofText source).hex]).compress
    | .arr #[.str label, .str source, .arr options, .str stamp] =>
      -- Reconstruct recordedObject's three addTrace calls, including the
      -- typed Array String hash rather than a hash of its printed caption.
      let flags ← IO.ofExcept (options.mapM Lean.Json.getStr?)
      let target := System.Platform.target
      let src := Lake.Hash.ofText source
      let platform := Lake.pureHash target
      let args := Lake.pureHash flags
      let native := Lake.pureHash stamp
      let inputs := #[(target, platform.hex), (s!"traceArgs: {flags}", args.hex),
                      (s!"native: {stamp}", native.hex)]
      let dep := #[src, platform, args, native].foldl Lake.Hash.mix Lake.Hash.nil
      let result := Lean.Json.arr #[.str src.hex, Lean.toJson inputs, .str dep.hex]
      IO.println (Lean.Json.arr #[.str label, result]).compress
    | _ => throw (IO.userError "invalid native text input")

def main (args : List String) : IO Unit := do
  if args == ["--inputs"] then return ← hashInputs
  if args == ["--native-text"] then return ← hashNativeText
  let [build] := args | throw (IO.userError "expected a trusted build directory")
  let root ← IO.FS.realPath build
  let stdin ← IO.getStdin
  repeat
    let line ← stdin.getLine
    if line.isEmpty then break
    let .str name ← IO.ofExcept (Lean.Json.parse line)
      | throw (IO.userError "expected a relative artifact name")
    let rel : System.FilePath := name
    unless rel.isRelative && !name.contains ':' &&
        rel.components.all (fun s => !s.isEmpty && s != "." && s != "..") do
      throw (IO.userError "invalid artifact path")
    let path ← IO.FS.realPath (root / rel)
    unless path.normalize == (root / rel).normalize do
      throw (IO.userError "redirected artifact path")
    let hash := Lake.Hash.ofByteArray (← IO.FS.readBinFile path)
    IO.println (Lean.Json.arr #[.str name, .str hash.hex]).compress
