import Lean
import Lake.Build.Trace

/-! Read command boundaries from Git text with the toolchain's parser.
Never load the project's modules or execute its commands. A parse failure
leaves an explicit gap, including when it requires a custom grammar. -/
open Lean

private def span (kind : String) (stx : Syntax) : IO Json := do
  let some r := stx.getRange? | throw (IO.userError "missing command range")
  return Json.arr #[.str kind, toJson r.start.byteIdx, toJson r.stop.byteIdx]

private def inventory (env : Environment) (path source : String) : IO Json := do
  let ctx := Parser.mkInputContext source path (normalizeLineEndings := false)
  let (header, first, messages) ← Parser.parseHeader ctx
  let mut commands := #[]
  let mut imports := #[]
  let result := fun (cmds imps : Array Json) (problem : String) =>
    Json.arr #[.str path, .arr cmds, .arr imps, .str problem]
  if messages.hasErrors then return result commands imports "invalid header"
  unless header.raw.getNumArgs == 3 do return result commands imports "unknown header syntax"
  for s in header.raw[0].getArgs do commands := commands.push (← span "module" s)
  for s in header.raw[1].getArgs do commands := commands.push (← span "prelude" s)
  for s in header.raw[2].getArgs do commands := commands.push (← span "import" s)
  imports := (Elab.HeaderSyntax.imports header).map fun i => Json.str i.module.toString
  let mut state := first
  repeat
    let (cmd, next, errors) := Parser.parseCommand ctx {env, options := {}} state {}
    if errors.hasErrors || next.recovering || cmd.isMissing then
      return result commands imports s!"unparsed command at normalized byte {state.pos.byteIdx}"
    if cmd.isOfKind ``Parser.Command.eoi then
      unless next.pos.byteIdx == source.utf8ByteSize do
        return result commands imports "unconsumed input"
      break
    unless state.pos < next.pos do return result commands imports "parser made no progress"
    commands := commands.push (← span cmd.getKind.toString cmd)
    if Parser.isTerminalCommand cmd then
      return result commands imports "unexpected terminal command"
    state := next
  return result commands imports ""

def main : IO Unit := do
  searchPathRef.set [((← findSysroot) / "lib" / "lean")]
  unsafe enableInitializersExecution
  let env ← importModules #[{module := `Lean}] {} (loadExts := true)
  let input ← IO.getStdin
  IO.println Lean.versionString
  repeat
    let line ← input.getLine
    if line.isEmpty then break
    let .arr #[.str path, .str source] ← IO.ofExcept (Json.parse line)
      | throw (IO.userError "invalid inventory input")
    let row ← try inventory env path source
      catch e => pure (Json.arr #[.str path, .arr #[], .arr #[], .str e.toString])
    IO.println (Json.arr #[.str (Lake.Hash.ofText source).hex, row]).compress
