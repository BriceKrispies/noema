import NoemaShell.Ingest

/-!
Quote the actual closed frontend output as data, including inductive layouts,
recursive groups and polymorphic helpers. Quotation makes no assumption about
compiler-generated recursive companions. The consumer must prove agreement
against the original safe definitions and exact lowering of the quoted data.
-/
namespace LeanElab.ExtractClosure
open Lean Meta Elab Noema.Ingest
open NoemaShell.Ingest (ingest irName baseName isMachinery)

deriving instance ToExpr for IngestTy
deriving instance ToExpr for IngestTerm, IngestAlt
deriving instance ToExpr for IngestCtor
deriving instance ToExpr for IngestDecl

private def checkOrigin (n : Name) : MetaM Unit := do
  unless (irName n).toName == n && baseName n == n && !n.isInternal &&
      !n.hasMacroScopes && !isPrivateName n && !isMachinery n do
    throwError "extract_closure%: noncanonical dependency name {n}"
  match (← getEnv).find? n with
  | some (.defnInfo d) =>
    unless d.safety == .safe do throwError "extract_closure%: unsafe definition {n}"
  | some (.inductInfo d) =>
    if d.isUnsafe then throwError "extract_closure%: unsafe datatype {n}"
  | _ => throwError "extract_closure%: unsupported declaration {n}"
  for ax in ← collectAxioms n do
    unless [``propext, ``Classical.choice, ``Quot.sound].contains ax do
      throwError "extract_closure%: {n} depends on disallowed axiom {ax}"

elab "extract_closure% " ident:ident : term => do
  let root ← realizeGlobalConstNoOverloadWithInfo ident
  let some (.defnInfo _) := (← getEnv).find? root
    | throwError "extract_closure%: expected a definition at {root}"
  let ir ← ingest [root]
  if let u :: _ := ir.unsupported then
    throwError "extract_closure%: {u.name} ({u.head}): {u.reason}"
  -- Check actual Name identities before trusting the frontend's unescaped strings.
  let (result, st) ← NoemaShell.Ingest.drain.run.run {pending := [root], seen := {root}}
  unless result.isOk && st.unsupported.isEmpty && st.seen.size == ir.decls.length do
    throwError "extract_closure%: incomplete dependency closure for {root}"
  let mut names : Std.HashSet String := {}
  for n in st.seen do
    checkOrigin n
    if names.contains (irName n) then throwError "extract_closure%: ambiguous name {n}"
    names := names.insert (irName n)
  let mut remaining := names
  for d in ir.decls do
    unless remaining.contains d.name && d.refs.all names.contains do
      throwError "extract_closure%: duplicate or unresolved dependency at {d.name}"
    remaining := remaining.erase d.name
  unless remaining.isEmpty && names.contains (irName root) do
    throwError "extract_closure%: missing dependency for {root}"
  return toExpr ir.decls

end LeanElab.ExtractClosure
