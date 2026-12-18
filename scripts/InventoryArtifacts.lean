import Lake.Build.Trace

/-! Recompute Lake's binary hashes in one process, without loading a project. -/

def main (args : List String) : IO Unit := do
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
