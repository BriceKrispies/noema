import LeanElab.CommandOrigins

/-! WG-7193. Build with `lake build LeanElab.CommandOrigins`, then run
`lake env lean --run scripts/CheckCommandOrigins.lean`.
Elaborate only fixed fixtures with the toolchain's Init, never a path or
program supplied by an inventory request. -/
open Lean Lean.Language.Lean LeanElab.CommandOrigins

private def compileFixture (source : String) (minimal := false) : IO InitialSnapshot := do
  let opts := Lean.internal.cmdlineSnapshots.set (Elab.async.set {} true) minimal
  let inputCtx := Parser.mkInputContext source "Fixture.lean"
  unsafe enableInitializersExecution
  process (fun header => pure <| .ok {
    mainModuleName := `Fixture, imports := header.imports, isModule := header.isModule, opts
  }) none { inputCtx with }

private def checkRefused (snap : InitialSnapshot) : IO Unit := do
  if let .ok _ := observe snap then throw (IO.userError "accepted incomplete compilation")

-- Splice the terminal snapshot of a different one-command compilation onto
-- the first. The local name set and byte extents agree across the splice.
private def checkReplacement (first last : String) : IO Unit := do
  let a ← compileFixture first
  let b ← compileFixture last
  let some parsed := a.result? | throw (IO.userError "missing fixture header")
  let processed := parsed.processedSnap.get
  let some initial := processed.result? | throw (IO.userError "missing fixture commands")
  let some other := b.processedResult.get | throw (IO.userError "missing replacement commands")
  let cmd := { initial.firstCmdSnap.get with nextCmdSnap? := other.firstCmdSnap.get.nextCmdSnap? }
  let mixed := { processed with result? := some { initial with firstCmdSnap := .finished none cmd } }
  let snap := { a with result? := some { parsed with processedSnap := .finished none mixed } }
  unless observe snap matches .error "final local declaration differs from first observation: marker" do
    throw (IO.userError "failed to detect a same-name replacement")

def main : IO Unit := do
  searchPathRef.set [((← findSysroot) / "lib" / "lean")]
  let prologue := "-- Ω\r\nnamespace Palette\r\n"
  let decl := "inductive Shade where | pale | dark"
  let snap ← compileFixture (prologue ++ decl ++
    "\r\ndef Shade.decoy := 7\r\nprivate def secret := 3\r\nend Palette\r\n")
  let obs ← IO.ofExcept (observe snap)
  let #[ns, family, later, hidden, closing] := obs.commands
    | throw (IO.userError "wrong command count")
  unless obs.moduleName == `Fixture && obs.fileName == "Fixture.lean" &&
      ns.added.isEmpty && closing.added.isEmpty &&
      family.kind == ``Parser.Command.declaration &&
      family.startByte == prologue.crlfToLf.utf8ByteSize &&
      family.endByte == family.startByte + decl.utf8ByteSize do
    throw (IO.userError "wrong module, normalized extent or empty command")
  let names := family.added.map (·.name)
  unless names.contains `Palette.Shade && names.contains `Palette.Shade.pale &&
      family.added.any (fun ci => ci matches .recInfo _) &&
      !names.contains `Palette.Shade.decoy &&
      later.added.any (·.name == `Palette.Shade.decoy) &&
      hidden.added.any (fun ci => privateToUserName? ci.name == some `Palette.secret) do
    throw (IO.userError "lost or misplaced local declaration")
  let some state := waitForFinalCmdState? snap | throw (IO.userError "missing final state")
  let locals := state.env.constants.foldStage2 (fun acc _ ci => acc.push ci) (#[] : Array ConstantInfo)
  let collected := obs.commands.flatMap (·.added)
  let ordered := fun (cs : Array ConstantInfo) => cs.qsort (fun a b => Name.quickLt a.name b.name)
  unless ordered collected == ordered locals do
    throw (IO.userError "observations differ from final local constants")
  checkRefused (truncateToHeader snap)
  checkRefused (← compileFixture "def lost := 3\n" true)
  checkRefused (← compileFixture "theorem broken : False := by exact True.intro\n")
  checkRefused (← compileFixture "def first := 1\n#exit\ndef ignored := 2\n")
  checkReplacement "def marker := 1\n" "def marker := 2\n"
  checkReplacement "axiom marker (x : Nat) : Nat\n" "axiom marker (y : Nat) : Nat\n"
