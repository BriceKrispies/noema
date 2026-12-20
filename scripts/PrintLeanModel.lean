import LeanElab.Grammar

/- WG-7262. Print one persisted Lean compiler model. There is no source-file input. -/
def main (args : List String) : IO Unit := do
  let mut rest := args
  for _ in [:args.length / 2] do
    let src :: dest :: tail := rest | throw (IO.userError "expected value-hex and output paths")
    rest := tail
    let val ← IO.ofExcept (Noema.Api.decDataHexBA (← IO.FS.readFile src))
    let bytes ← IO.ofExcept (LeanElab.Grammar.render ⟨.adt LeanElab.Grammar.modelId [], val⟩)
    IO.FS.writeBinFile dest bytes
  unless rest.isEmpty do throw (IO.userError "unpaired input")
