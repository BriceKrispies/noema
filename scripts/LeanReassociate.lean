import LeanElab.GrammarWorker

/-!
WG-7179. Match a Lean equality and project a single infix reassociation.

    lake env lean --run scripts/LeanReassociate.lean [--theorem NAME] --list INPUT DECL
    lake env lean --run scripts/LeanReassociate.lean [--theorem NAME] INPUT NEW_OUTPUT DECL ORDINAL

The default theorem is List.append_assoc. Nat.add_assoc and Nat.mul_assoc
use the same matcher and source inverse. Run only on trusted inputs. Lean
elaborates the original and, before writing, the complete proposed module.
Listing gives zero-based candidate ordinals and physical UTF-8 offsets.
The equality covers the matched expression in its local context. The caller
still binds the site to a store edit and verifies the re-ingested objects,
surrounding declaration, dependencies and obligations separately.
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

open Lean.Meta

/- Source metadata can change when punctuation moves. Keep all actual
arguments, including implicit types, coercions and resolved instances. -/
private def unannotate : Expr → Expr
  | .mdata _ e => unannotate e
  | .app f a => .app (unannotate f) (unannotate a)
  | .lam n d b bi => .lam n (unannotate d) (unannotate b) bi
  | .forallE n d b bi => .forallE n (unannotate d) (unannotate b) bi
  | .letE n t v b nd => .letE n (unannotate t) (unannotate v) (unannotate b) nd
  | .proj n i e => .proj n i (unannotate e)
  | e => e

structure Rewrite where
  rhs : Expr
  proof : Expr

/-- Match the whole target against a theorem's LHS. The kernel must infer
the actual equality from the fully instantiated proof. Unification alone
could accept a different operator by unfolding it. No syntax, arity or
operator assumptions are needed here. -/
def rewriteBy? (rule : Name) (target : Expr) : MetaM (Option Rewrite) := withoutModifyingState do
  let .thmInfo _ ← getConstInfo rule | throwError "expected a theorem {rule}"
  for ax in ← collectAxioms rule do
    unless [``propext, ``Classical.choice, ``Quot.sound].contains ax do
      throwError "unapproved axiom {ax} in {rule}"
  let target := unannotate (← instantiateMVars target)
  if target.hasMVar || target.hasSorry then return none
  let thm ← mkConstWithFreshMVarLevels rule
  let (args, _, conclusion) ← forallMetaTelescope (← inferType thm)
  let some (_, lhs, _) := conclusion.eq? | return none
  unless ← isDefEq lhs target do return none
  let proof ← instantiateMVars (mkAppN thm args)
  if proof.hasMVar || proof.hasSorry then return none
  let .ok checked := Kernel.check (← getEnv) (← getLCtx) proof | return none
  let some (_, before, after) := (unannotate checked).eq? | return none
  unless before == target do return none
  return some ⟨after, proof⟩

private structure Anchor where
  ctx : ContextInfo
  ti : TermInfo
  range : Syntax.Range

private def infixHead? (stx : Syntax) : Option Name :=
  match stx.getKind with
  | `«term_++_» => some ``HAppend.hAppend
  | `«term_+_» => some ``HAdd.hAdd
  | `«term_*_» => some ``HMul.hMul
  | _ => none

/-- Collect only original infix nodes owned by the requested declaration.
The parent context distinguishes siblings in one mutual command. -/
private def anchors (state : Command.State) (decl : Name) : Array Anchor :=
  state.infoState.trees.foldl (init := #[]) fun ranges tree =>
    tree.foldInfo (init := ranges) fun ctx info acc => Id.run do
      unless ctx.parentDecl? == some decl do return acc
      let .ofTermInfo ti := info | return acc
      unless (infixHead? ti.stx).isSome do return acc
      let some range := ti.stx.getRange? | return acc
      return acc.push ⟨ctx, ti, range⟩

private def Anchor.withTerm {α : Type} (anchor : Anchor) (k : Expr → MetaM α) : IO α :=
  anchor.ctx.runMetaM anchor.ti.lctx do
    withLCtx' (← instantiateLCtxMVars anchor.ti.lctx) do
      k (unannotate (← instantiateMVars anchor.ti.expr))

/-- Abstract every local in declaration order so a fresh elaboration can
be compared without relying on the allocator's choice of free variable ids.
Including unused locals distinguishes two identically typed operands. -/
private def closeTerm (e : Expr) : MetaM Expr := do
  return unannotate (← mkLambdaFVars (← getLCtx).getFVars e (usedLetOnly := false))

private structure Candidate where
  site : Site
  newStart : Nat
  expected : Expr
  kind : Name

private def rotation? (rule head : Name) (typed : Array Anchor) (full lhs : Syntax.Range)
    (kind : Name) : IO (Option Expr) := do
  for outer in typed do
    unless outer.range == full && outer.ti.stx.isOfKind kind do continue
    let expected ← outer.withTerm fun e => do
      unless e.isAppOfArity head 6 do return none
      let .app (.app op left) c := e | return none
      let .app (.app op' a) b := left | return none
      unless op == op' do return none
      unless typed.any (fun inner => inner.range == lhs && inner.ti.stx.isOfKind kind &&
          unannotate (instantiateMVarsCore inner.ctx.mctx inner.ti.expr).1 == left) do return none
      let some rewrite ← rewriteBy? rule e | return none
      unless rewrite.rhs == mkApp2 op a (mkApp2 op b c) do return none
      let closed ← closeTerm rewrite.rhs
      if closed.hasMVar || closed.hasFVar then return none
      return some closed
    if expected.isSome then return expected
  return none

/-- Lean normalizes line endings. Convert back before addressing the writer's
physical file so mixed CRLF/LF and multibyte characters survive the edit. -/
private def physical (normal raw : FileMap) (range : Syntax.Range) : Syntax.Range :=
  ⟨raw.ofPosition (normal.toPosition range.start), raw.ofPosition (normal.toPosition range.stop)⟩

private def candidate? (normal raw : FileMap) (decl rule : Name) (ordinal : Nat)
    (typed : Array Anchor) (outer : Syntax) : OptionT IO Candidate := do
  let some head := infixHead? outer | failure
  let #[left, _, c] := outer.getArgs | failure
  let parens := left.isOfKind ``Parser.Term.paren
  let inner := if parens then left[1] else left
  guard (inner.isOfKind outer.getKind)
  let #[a, _, b] := inner.getArgs | failure
  let some full := outer.getRange? | failure
  let some lhs := inner.getRange? | failure
  let expected ← OptionT.mk (rotation? rule head typed full lhs outer.getKind)
  let full := physical normal raw full
  let range := fun (s : Syntax) => OptionT.mk (pure (s.getRange?.map (physical normal raw)))
  let ar ← range a
  let br ← range b
  let cr ← range c
  let cut := String.Pos.Raw.extract raw.source
  guard (full.start ≤ ar.start && ar.start < ar.stop && ar.stop < br.start &&
    br.start < br.stop && br.stop < cr.start && cr.start < cr.stop && cr.stop == full.stop)
  let mut start := full.start
  let mut middle := cut br.start cr.start
  if parens then
    let l ← range left[0]
    let r ← range left[2]
    guard (l.start == full.start && l.stop ≤ ar.start && br.stop ≤ r.start && r.stop < cr.start &&
      cut l.start l.stop == "(" && cut r.start r.stop == ")")
    -- Move only punctuation, keeping trivia on both sides in its original order.
    start := l.stop
    middle := cut br.start r.start ++ cut r.stop cr.start
  let site : Site := {
    declaration := decl.toString, ordinal, startByte := full.start.byteIdx,
    endByte := full.stop.byteIdx, before := cut full.start full.stop,
    after := cut start br.start ++ "(" ++ middle ++ cut cr.start cr.stop ++ ")",
    operands := #[cut ar.start ar.stop, cut br.start br.stop, cut cr.start cr.stop] }
  return ⟨site, site.startByte + (ar.start.byteIdx - start.byteIdx), expected, outer.getKind⟩

/-- Use the registered compiler-tree codec for both projections and insist
that its parser consumed and represented the entire proposed input. -/
private def project (env : Environment) (path source : String) : IO String := do
  let tree ← LeanElab.Grammar.model env path source
  let bytes ← IO.ofExcept (LeanElab.Grammar.render tree)
  unless bytes == source.toUTF8 do throw (IO.userError s!"{path}: Lean writer round trip failed")
  let some text := String.fromUTF8? bytes | throw (IO.userError s!"{path}: invalid Lean writer UTF-8")
  return text

private def elaborate (input : Parser.InputContext) (parser : Parser.ModuleParserState)
    (initial : Command.State) (decl : Name) : IO Frontend.State := do
  let result ← Elab.IO.processCommands input parser initial
  let state := result.commandState
  if let some msg := state.messages.toList.find? (·.severity == .error) then
    throw (IO.userError (← msg.toString))
  unless result.commands.back?.any (·.isOfKind ``Parser.Command.eoi) &&
      result.parserState.pos == input.endPos do
    throw (IO.userError s!"{input.fileName}: incomplete command stream")
  unless state.env.constants.map₂.find? decl matches some (.defnInfo _) do
    throw (IO.userError s!"{input.fileName}: expected a local definition {decl}")
  return result

private def checkOutput (path emitted : String) (parser : Parser.ModuleParserState)
    (initial : Command.State) (decl : Name) (candidate : Candidate) : IO Unit := do
  let input := Parser.mkInputContext emitted path
  let result ← elaborate input parser initial decl
  let raw := FileMap.ofString emitted
  let stop := candidate.site.startByte + candidate.site.after.utf8ByteSize
  for term in anchors result.commandState decl do
    let range := physical input.fileMap raw term.range
    unless term.ti.stx.isOfKind candidate.kind && range.start.byteIdx == candidate.newStart &&
        range.stop.byteIdx == stop do continue
    if (← term.withTerm closeTerm) == candidate.expected then return
  throw (IO.userError s!"{path}: edited expression differs from the proved right-hand side")

def run (path declaration : String) (request : Option (String × Nat))
    (rule : Name := ``List.append_assoc) : IO Json := do
  let decl := declaration.toName
  let some source := String.fromUTF8? (← IO.FS.readBinFile path)
    | throw (IO.userError s!"{path}: invalid UTF-8")
  let input := Parser.mkInputContext source path
  let (header, parser, messages) ← Parser.parseHeader input
  let opts := Elab.async.set {} false
  unsafe enableInitializersExecution
  let (env, messages) ← processHeader header opts messages input (mainModule := `ReassociateInput)
  -- The header is outside every editable term. Both passes start from
  -- the same imported environment, before any local commands were run.
  let initial := Command.mkState env messages opts
  let result ← elaborate input parser initial decl
  let text ← project result.commandState.env path source
  let raw := FileMap.ofString text
  let typed := anchors result.commandState decl
  let mut sites := #[]
  for cmd in result.commands do
    for stx in cmd.topDown (firstChoiceOnly := true) do
      if let some candidate ← (candidate? input.fileMap raw decl rule sites.size typed stx).run then
        sites := sites.push candidate
  let some (out, ordinal) := request | return toJson (sites.map (·.site))
  let some candidate := sites[ordinal]? | do
    let label := if rule == ``List.append_assoc then "list append" else rule.toString
    throw (IO.userError s!"{path}: no {label} reassociation {ordinal} in {declaration}")
  let site := candidate.site
  let cut := String.Pos.Raw.extract text
  let proposal := cut 0 ⟨site.startByte⟩ ++ site.after ++ cut ⟨site.endByte⟩ text.rawEndPos
  let emitted ← project result.commandState.env path proposal
  checkOutput path emitted parser initial decl candidate
  let handle ← IO.FS.Handle.mk out .writeNew
  handle.write emitted.toUTF8
  handle.flush
  return toJson site

end LeanReassociate

def main (args : List String) : IO Unit := do
  initSearchPath (← findSysroot)
  let (rule, args) := match args with
    | "--theorem" :: name :: rest => (name.toName, rest)
    | _ => (``List.append_assoc, args)
  let result ← match args with
    | ["--list", path, decl] => LeanReassociate.run path decl none rule
    | [path, out, decl, index] => do
      let some i := index.toNat? | throw (IO.userError "expected a natural ordinal")
      LeanReassociate.run path decl (some (out, i)) rule
    | _ => throw (IO.userError "expected [--theorem NAME] (--list INPUT DECL | INPUT NEW_OUTPUT DECL ORDINAL)")
  IO.println result.compress
