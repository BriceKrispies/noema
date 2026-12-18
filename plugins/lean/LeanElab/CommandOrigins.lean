import Lean

/-!
WG-7193. Observe the first appearance of local kernel constants in the full
command snapshots of one Lean compilation. The caller supplies the snapshots
from a trusted compiler run with `internal.cmdlineSnapshots` disabled. This
observer never elaborates source or loads modules, in particular in the
parser-only inventory process.

A command may force a deferred declaration on behalf of earlier code. Each
entry records the first command boundary exposing its name, and must match
the final local record. A replacement restored before the final snapshot
can go undetected. This observation identifies no generating expression
and provides no receipt, proof or coverage credit.
-/
namespace LeanElab.CommandOrigins
open Lean Lean.Language.Lean

/-- One non-header command, including commands with no new constants. Positions
are UTF-8 byte offsets into the compiler's input after line normalization. -/
structure Command where
  kind : Name
  startByte : Nat
  endByte : Nat
  added : Array ConstantInfo

structure Observation where
  moduleName : Name
  fileName : String
  commands : Array Command

private structure Cursor where
  env : Environment
  pos : String.Pos.Raw
  commands : Array Command := #[]
  finished : Bool := false

private def advance (endPos : String.Pos.Raw) (state : Except String Cursor)
    (cmd : CommandParsedSnapshot) : Except String Cursor := do
  let s ← state
  let stx := cmd.stx
  let next := cmd.parserState
  if s.finished || stx.isMissing || stx.isOfKind choiceKind || next.recovering then
    throw s!"missing or ambiguous command at byte {s.pos.byteIdx}"
  let env := cmd.elabSnap.resultSnap.get.cmdState.env
  if env.header.mainModule != s.env.header.mainModule then
    throw "main module changed during elaboration"
  -- Environment.constants waits for the kernel. Only map₂ belongs to this
  -- module. Shared persistent nodes are skipped in both directions.
  let before := s.env.constants.map₂
  let after := env.constants.map₂
  if PersistentHashMap.foldlNewEntries (fun _ _ _ => true) before after false then
    throw s!"local declaration disappeared at byte {s.pos.byteIdx}"
  let added := PersistentHashMap.foldlNewEntries (fun acc _ ci => acc.push ci)
    after before (#[] : Array ConstantInfo)
  if Parser.isTerminalCommand stx then
    unless stx.isOfKind ``Parser.Command.eoi && next.pos == endPos && added.isEmpty do
      throw "unexpected terminal command or unattributed final declarations"
    return { s with env, finished := true }
  let some r := stx.getRange? | throw "missing command range"
  unless s.pos ≤ r.start && r.start < r.stop && r.stop ≤ next.pos && next.pos ≤ endPos do
    throw s!"invalid command extent at byte {s.pos.byteIdx}"
  let row := { kind := stx.getKind, startByte := r.start.byteIdx, endByte := r.stop.byteIdx,
               added := added.qsort (fun a b => Name.quickLt a.name b.name) : Command }
  return { env, pos := next.pos, commands := s.commands.push row }

-- ConstantInfo's derived equality uses alpha equivalence for expressions.
-- Include binder names and annotations in types, bodies and recursor rules.
private def sameRecord (a b : ConstantInfo) : Bool :=
  a == b && a.type.equal b.type &&
    (a.value? true).map ExprStructEq.mk == (b.value? true).map ExprStructEq.mk &&
    match a, b with
    | .recInfo x, .recInfo y => x.rules.isEqv y.rules (fun r s => r.rhs.equal s.rhs)
    | _, _ => true

-- Deltas compare keys only. Check the records once at end of input, avoiding
-- a traversal of all previous declarations after every command.
private def checkFinal (s : Cursor) : Except String Unit := do
  let locals := s.env.constants.map₂
  let mut count := 0
  for cmd in s.commands do
    for ci in cmd.added do
      unless (locals.find? ci.name).any (sameRecord ci) do
        throw s!"final local declaration differs from first observation: {ci.name}"
      count := count + 1
  unless count == locals.foldl (fun n _ _ => n + 1) 0 do
    throw "final local declaration count differs from observations"

/-- Refuse the entire observation on any error, including one reported only
by an asynchronous proof task. The result retains compiler names and constant
records so a consumer can reconcile them without guessing from spellings. -/
def observe (snap : InitialSnapshot) : Except String Observation := do
  let some parsed := snap.result? | throw "invalid header"
  let some initial := parsed.processedSnap.get.result? | throw "header processing failed"
  let env := initial.cmdState.env
  unless env.constants.map₂.isEmpty do throw "unattributed header declarations"
  let ctx := snap.ictx
  unless ctx.endPos == ctx.inputString.rawEndPos do throw "partial compiler input"
  let start : Cursor := { env, pos := parsed.parserState.pos }
  let some result := foldCmdSnaps? snap (.ok start) (advance ctx.endPos)
    | throw "missing command snapshots"
  let final ← result
  unless final.finished do throw "missing end of input"
  if (Language.toSnapshotTree snap).getAll.any (fun s => s.isFatal || s.diagnostics.msgLog.hasErrors) then
    throw "compiler diagnostics contain errors"
  checkFinal final
  return { moduleName := env.header.mainModule, fileName := ctx.fileName, commands := final.commands }

end LeanElab.CommandOrigins
