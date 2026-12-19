import NoemaShell.Ingest

/-! WG-7202. Check the actual sparse matcher and the bindings in its lowered branches. -/
namespace SparseCasesChecks

open Lean Meta Noema.Ingest NoemaShell.Ingest

inductive Parcel (α : Type) where
  | empty
  | single (x : α)
  | pair (x y : α)
  | stamped (code : Nat) (x y : α)
  | marked (original : Parcel α) (tag : α)

-- The sparse split must preserve a reducible callee and its ignored argument.
@[reducible] def carry (α : Type) (_p : Parcel α) (v : α) : Parcel α := .single v

set_option backward.match.sparseCases true in
def swap (α : Type) (outer : α) (p : Parcel α) : Parcel α :=
  match p with
  | .pair x y => .pair y x
  | .empty => carry α p outer
  | _ => .marked p outer

inductive Indexed : Bool → Type where
  | first : Indexed true
  | second : Indexed true
  | third : Indexed true
  | last : Indexed false

def indexed (p : Indexed true) : Bool :=
  match p with
  | .second => true
  | _ => false

-- Each function binds its argument and self. The wildcard captures p and outer
-- beneath one, three and two fields respectively, including the recursive case.
private def expected : Noema.DefDecl :=
  let id := "check.SparseCasesChecks.Parcel"
  let a := Noema.Ty.tvar 0
  let t := Noema.Ty.adt id [a]
  let fallback (fields : Nat) : Noema.Expr := .con id [a] 4 [.var fields, .var (fields + 2)]
  ⟨1, .arrow a [] (.arrow t [] t), .fn a [] (.arrow t [] t) (.fn t [] t (.case (.var 0) [
    .app (.app (.ref "check.SparseCasesChecks.carry" [a]) (.var 0)) (.var 2),
    fallback 1, .con id [a] 2 [.var 0, .var 1], fallback 3, fallback 2]))⟩

private def checkLowering : MetaM Unit := do
  let extracted ← ingest [``swap]
  unless extracted.unsupported.isEmpty do
    throwError "sparse extraction failed: {extracted.unsupported.map (·.reason)}"
  let .ok entries := translate "check" extracted.decls
    | throwError "could not lower the extracted sparse definition"
  let some (.defn actual) := entries.lookup "check.SparseCasesChecks.swap"
    | throwError "missing lowered sparse definition"
  unless actual = expected do
    throwError "sparse constructor order, field bindings or captures changed: {repr actual}"

/-- A typed use of the otherwise ignored fallback proof. -/
def keepProof {α : Type} {p : Prop} (_ : p) (value : α) : α := value

private def checkProofUse : MetaM Unit := do
  let dv ← getConstInfoDefn ``swap
  lambdaTelescope dv.value fun xs call => do
    let call := call.consumeMData
    let .const matcher levels := call.getAppFn | throwError "expected a matcher call"
    let helper ← getConstInfoDefn matcher
    let sparse := ((helper.value.instantiateLevelParams helper.levelParams levels).beta
      call.getAppArgs).consumeMData
    let .const name _ := sparse.getAppFn | throwError "expected a sparse recursor call"
    let some info := getSparseCasesOnInfoCore (← getEnv) name
      | throwError "fixture no longer uses a registered sparse recursor"
    unless info.indName == ``Parcel && info.insterestingCtors == #[``Parcel.pair, ``Parcel.empty] do
      throwError "fixture no longer exercises reordering of sparse branches"
    let args := sparse.getAppArgs
    let some fallback := args.back? | throwError "missing fallback"
    let .lam _ proof body _ := fallback.headBeta | throwError "expected fallback lambda"
    let changed ← withLocalDeclD `h proof fun h => do
      mkLambdaFVars #[h] (← mkAppM ``keepProof #[h, body.instantiate1 h])
    let edited := mkApp (mkAppN sparse.getAppFn args.pop) changed
    check edited
    let some a := xs[0]? | throwError "missing type parameter"
    let (result, _) ← ((tr [(a.fvarId!, "a")] edited).run).run {}
    let .error u := result | throwError "accepted a proof-dependent fallback"
    unless u.head == name.toString && u.reason == "proof-dependent sparse fallback" do
      throwError "unexpected sparse refusal: {u.head} {u.reason}"

private def checkIndexed : MetaM Unit := do
  let extracted ← ingest [``indexed]
  unless extracted.decls.all (·.name != irName ``indexed) &&
      extracted.unsupported.any (fun u => u.name == irName ``indexed &&
        u.head == toString ``Indexed && u.reason == "indexed inductive family") do
    throwError "indexed family was not refused at its input type"

run_meta do
  checkLowering
  checkProofUse
  checkIndexed

end SparseCasesChecks
