import Lean
import Lake.Build.Trace

/-! Read command boundaries from Git text with the toolchain's parser.
Never load the project's modules or execute its commands. A parse failure
leaves an explicit gap, including when it requires a custom grammar. -/
open Lean

private def span (kind : String) (stx : Syntax) : IO Json := do
  let some r := stx.getRange? | throw (IO.userError "missing command range")
  -- Walk the same first alternative the syntax writer retains. Include
  -- original leaf kinds and extents so an opaque blob cannot stand in for
  -- the tokens of a command with the same outer range.
  let mut todo := #[stx]
  let mut tokens := #[]
  while let some s := todo.back? do
    todo := todo.pop
    match s with
    | .node _ k args =>
      if k == choiceKind then
        if let some child := args[0]? then todo := todo.push child
      else
        for child in args.reverse do todo := todo.push child
    | .atom (.original _ a _ b) _ | .ident (.original _ a _ b) .. =>
      tokens := tokens.push <| Json.arr #[toJson s.isIdent, toJson a.byteIdx, toJson b.byteIdx]
    | _ => pure ()
  return Json.arr #[.str kind, toJson r.start.byteIdx, toJson r.stop.byteIdx, .arr tokens]

/-- A closed set of parser combinators. Never resolve or evaluate a constant
named by the input. In particular the body of a macro/elaborator is inert. -/
private def part? (arg : Syntax) : Option Parser.Parser := do
  if arg.isOfKind ``Parser.Syntax.atom then
    let word := (← arg[0].isStrLit?).trimAscii.copy
    guard (!word.isEmpty && !word.any Char.isWhitespace && !word.front.isDigit &&
      !['\'', '"', '`', '«'].contains word.front)
    return Parser.symbol word
  guard (arg.isOfKind ``Parser.Syntax.cat && arg[1].isNone)
  match arg[0].getId with
  | `ident => return Parser.ident
  | `num => return Parser.numLit
  | `str => return Parser.strLit
  | `char => return Parser.charLit
  | `term => return Parser.categoryParser `term 0
  | _ => none

/-- Only unscoped leading grammars with default precedence and priority.
Use Lean's category-specific reservation rule. A tactic keyword can still
be an identifier in a declaration. Reject a competing parser for the head. -/
private def extend? (env : Environment) (cmd : Syntax) : Option Environment := do
  let standalone := cmd.isOfKind ``Parser.Command.syntax
  guard (cmd[1].getArgs.isEmpty && cmd[2][0].isNone &&
    #[4,5,6].all (fun i => cmd[i].getArgs.isEmpty))
  let cat := if standalone then cmd[9].getId else cmd[8][1].getId
  guard ([`command, `tactic, `term].contains cat)
  let category ← Parser.getParserCategory? env cat
  let args := cmd[7].getArgs.map fun a => if standalone then a else a[1]
  let some head := args[0]? | none
  guard (head.isOfKind ``Parser.Syntax.atom)
  let word := (← head[0].isStrLit?).trimAscii.copy
  guard (category.tables.leadingTable.get? (.mkSimple word)).isNone
  let mut p ← part? head
  if category.behavior != .default then p := Parser.nonReservedSymbol word
  for arg in args[1...*] do
    p := Parser.andthen p (← part? arg)
  let prec := if args.back?.any (·.isOfKind ``Parser.Syntax.atom) then Parser.maxPrec else Parser.leadPrec
  let kind := Name.str (`sourceGrammar ++ cat) word
  p := Parser.leadingNode kind prec p
  let ext := Parser.parserExtension
  let state := ext.getState env
  let _ ← (Parser.addParserTokens state.tokens p.info).toOption
  let _ ← (Parser.addParser state.categories cat kind true p 1000).toOption
  let env := (p.info.collectTokens []).foldl (fun e tk => ext.addEntry e (.token tk)) env
  return ext.addEntry (ext.addEntry env (.kind kind)) (.parser cat kind true p 1000)

private def inventory (initial : Environment) (path source : String) : IO Json := do
  let mut env := initial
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
    if cmd.isOfKind choiceKind then
      return result commands imports s!"ambiguous command at normalized byte {state.pos.byteIdx}"
    commands := commands.push (← span cmd.getKind.toString cmd)
    if [``Parser.Command.syntax, ``Parser.Command.macro, ``Parser.Command.elab].contains cmd.getKind then
      let some extended := extend? env cmd
        | return result commands imports s!"unsupported grammar {cmd.getKind} at normalized byte {state.pos.byteIdx}"
      env := extended
    if [``Parser.Command.syntaxCat, ``Parser.Command.syntaxAbbrev, ``Parser.Command.notation,
        ``Parser.Command.mixfix].contains cmd.getKind then
      return result commands imports s!"unsupported grammar {cmd.getKind} at normalized byte {state.pos.byteIdx}"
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
