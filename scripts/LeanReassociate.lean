import LeanElab.GrammarWorker

/-!
WG-7179. Source inverse for a single reassociation of standard list append.

    lake env lean --run scripts/LeanReassociate.lean --list INPUT DECL
    lake env lean --run scripts/LeanReassociate.lean INPUT NEW_OUTPUT DECL ORDINAL

Run only on trusted build inputs. The Lean frontend elaborates the input and
loads its imports. Both modes report the same zero-based, source-ordered sites
with physical UTF-8 offsets. The caller binds one site to a checked store edit
and verifies the re-ingested objects and the equivalence proof separately.
-/
open Lean Lean.Elab

namespace LeanReassociate

structure Site where
  declaration : String
  ordinal : Nat
  startByte : Nat
  endByte : Nat
  before : String
  after : String
  operands : Array String
  deriving ToJson

/-- Check the resolved instance too. A local HAppend on lists need not be
associative, even when both operand types and the result type coincide. -/
private def listAppend (e : Expr) : Bool := Id.run do
  let e := e.consumeMData
  unless e.isAppOfArity ``HAppend.hAppend 6 do return false
  let #[ty, _, _, inst, _, _] := e.getAppArgs | return false
  unless ty.isAppOfArity ``List 1 && inst.isAppOfArity ``instHAppendOfAppend 2 do
    return false
  let #[_, app] := inst.getAppArgs | return false
  return app.isAppOfArity ``List.instAppend 1

/-- Collect only original infix nodes owned by the requested declaration.
The parent context distinguishes siblings in one mutual command. -/
private def typedRanges (state : Command.State) (decl : Name) : Array Syntax.Range :=
  state.infoState.trees.foldl (init := #[]) fun ranges tree =>
    tree.foldInfo (init := ranges) fun ctx info acc => Id.run do
      unless ctx.parentDecl? == some decl do return acc
      let .ofTermInfo ti := info | return acc
      unless ti.stx.isOfKind `«term_++_» do return acc
      let some range := ti.stx.getRange? | return acc
      let expr := (instantiateMVarsCore ctx.mctx ti.expr).1
      if listAppend expr then return acc.push range
      return acc

/-- Lean normalizes line endings. Convert back before addressing the writer's
physical file so mixed CRLF/LF and multibyte characters survive the edit. -/
private def physical (normal raw : FileMap) (range : Syntax.Range) : Syntax.Range :=
  ⟨raw.ofPosition (normal.toPosition range.start), raw.ofPosition (normal.toPosition range.stop)⟩

private def candidate? (normal raw : FileMap) (decl : Name) (ordinal : Nat)
    (typed : Array Syntax.Range) (outer : Syntax) : Option Site := do
  guard (outer.isOfKind `«term_++_»)
  let #[left, _, c] := outer.getArgs | none
  let parens := left.isOfKind ``Parser.Term.paren
  let inner := if parens then left[1] else left
  guard (inner.isOfKind `«term_++_»)
  let #[a, _, b] := inner.getArgs | none
  let full ← outer.getRange?
  let lhs ← inner.getRange?
  guard (typed.contains full && typed.contains lhs)
  let full := physical normal raw full
  let ar := physical normal raw (← a.getRange?)
  let br := physical normal raw (← b.getRange?)
  let cr := physical normal raw (← c.getRange?)
  let cut := String.Pos.Raw.extract raw.source
  guard (full.start ≤ ar.start && ar.start < ar.stop && ar.stop < br.start &&
    br.start < br.stop && br.stop < cr.start && cr.start < cr.stop && cr.stop == full.stop)
  let mut start := full.start
  let mut middle := cut br.start cr.start
  if parens then
    let l := physical normal raw (← left[0].getRange?)
    let r := physical normal raw (← left[2].getRange?)
    guard (l.start == full.start && l.stop ≤ ar.start && br.stop ≤ r.start && r.stop < cr.start &&
      cut l.start l.stop == "(" && cut r.start r.stop == ")")
    -- Move only punctuation, keeping trivia on both sides in its original order.
    start := l.stop
    middle := cut br.start r.start ++ cut r.stop cr.start
  return {
    declaration := decl.toString, ordinal, startByte := full.start.byteIdx,
    endByte := full.stop.byteIdx, before := cut full.start full.stop,
    after := cut start br.start ++ "(" ++ middle ++ cut cr.start cr.stop ++ ")",
    operands := #[cut ar.start ar.stop, cut br.start br.stop, cut cr.start cr.stop] }

/-- Use the registered compiler-tree codec for both projections and insist
that its parser consumed and represented the entire proposed input. -/
private def project (env : Environment) (path source : String) : IO String := do
  let tree ← LeanElab.Grammar.model env path source
  let bytes ← IO.ofExcept (LeanElab.Grammar.render tree)
  unless bytes == source.toUTF8 do throw (IO.userError s!"{path}: Lean writer round trip failed")
  let some text := String.fromUTF8? bytes | throw (IO.userError s!"{path}: invalid Lean writer UTF-8")
  return text

private def discover (path : String) (decl : Name) : IO (Environment × String × Array Site) := do
  let some source := String.fromUTF8? (← IO.FS.readBinFile path)
    | throw (IO.userError s!"{path}: invalid UTF-8")
  let input := Parser.mkInputContext source path
  let (header, parser, messages) ← Parser.parseHeader input
  let opts := Elab.async.set {} false
  unsafe enableInitializersExecution
  let (env, messages) ← processHeader header opts messages input (mainModule := `ReassociateInput)
  let result ← Elab.IO.processCommands input parser (Command.mkState env messages opts)
  let state := result.commandState
  if let some msg := state.messages.toList.find? (·.severity == .error) then
    throw (IO.userError (← msg.toString))
  unless result.commands.back?.any (·.isOfKind ``Parser.Command.eoi) &&
      result.parserState.pos == input.endPos do
    throw (IO.userError s!"{path}: incomplete command stream")
  unless state.env.constants.map₂.find? decl matches some (.defnInfo _) do
    throw (IO.userError s!"{path}: expected a local definition {decl}")
  let text ← project state.env path source
  let raw := FileMap.ofString text
  let typed := typedRanges state decl
  let mut sites := #[]
  for cmd in result.commands do
    for stx in cmd.topDown (firstChoiceOnly := true) do
      if let some site := candidate? input.fileMap raw decl sites.size typed stx then
        sites := sites.push site
  return (state.env, text, sites)

def run (path declaration : String) (request : Option (String × Nat)) : IO Json := do
  let (env, text, sites) ← discover path declaration.toName
  let some (out, ordinal) := request | return toJson sites
  let some site := sites[ordinal]?
    | throw (IO.userError s!"{path}: no list append reassociation {ordinal} in {declaration}")
  let cut := String.Pos.Raw.extract text
  let proposal := cut 0 ⟨site.startByte⟩ ++ site.after ++ cut ⟨site.endByte⟩ text.rawEndPos
  let emitted ← project env path proposal
  let handle ← IO.FS.Handle.mk out .writeNew
  handle.write emitted.toUTF8
  handle.flush
  return toJson site

end LeanReassociate

def main (args : List String) : IO Unit := do
  initSearchPath (← findSysroot)
  let result ← match args with
    | ["--list", path, decl] => LeanReassociate.run path decl none
    | [path, out, decl, index] => do
      let some i := index.toNat? | throw (IO.userError "expected a natural ordinal")
      LeanReassociate.run path decl (some (out, i))
    | _ => throw (IO.userError "expected --list INPUT DECL or INPUT NEW_OUTPUT DECL ORDINAL")
  IO.println result.compress
