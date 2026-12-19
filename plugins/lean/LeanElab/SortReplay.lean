import Lean
import LeanElab.AxiomIndex

/-!
WG-7179. Replay a stored Lean definition at its entire dependent type.
This is layer-2 evidence in a caller-pinned private environment. It says
nothing about erasure, compiled code, or a layer-3 translation.

As in SharedExport, intern expressions by structural equality. Its
diagnostic metadata strings are not reversible, so use typed entries
here. The postorder table has one index space, with checked references
to names, levels and expressions. No printed identifier is parsed.
-/
namespace LeanElab.SortReplay
open Lean

private inductive Annotation where
  | str (s : String)
  | bool (b : Bool)
  | name (id : Nat)
  | nat (n : Nat)
  | int (i : Int)
  deriving ToJson, FromJson

private inductive Node where
  | anonymous
  | str (parent : Nat) (s : String)
  | num (parent index : Nat)
  | zero
  | succ (base : Nat)
  | param (name : Nat)
  | max (a b : Nat)
  | imax (a b : Nat)
  | bvar (index : Nat)
  | sort (level : Nat)
  | const (name : Nat) (levels : List Nat)
  | app (fn arg : Nat)
  | lam (name domain body : Nat) (info : String)
  | forallE (name domain body : Nat) (info : String)
  | letE (name domain value body : Nat) (nondep : Bool)
  | proj (name field body : Nat)
  | natVal (n : String)
  | strVal (s : String)
  | mdata (fields : List (Nat × Annotation)) (body : Nat)
  deriving ToJson, FromJson

private inductive Hints where
  | opaqueHint
  | abbrevHint
  | regular (height : Nat)
  deriving ToJson, FromJson

private structure Record where
  name : Nat
  levelParams : List Nat
  type : Nat
  value : Nat
  all : List Nat
  hints : Hints
  nodes : Array Node
  deriving ToJson, FromJson

private structure Table where
  names : Std.HashMap Name Nat := {}
  levels : Std.HashMap Level Nat := {}
  terms : ExprStructMap Nat := {}
  nodes : Array Node := #[]

private abbrev Encode := StateT Table (Except String)

private def nameId (n : Name) : Encode Nat := do
  if let some id := (← get).names[n]? then return id
  let node : Node ← match n with
    | .anonymous => pure .anonymous
    | .str p s => pure (.str (← nameId p) s)
    | .num p i => pure (.num (← nameId p) i)
  let id := (← get).nodes.size
  modify fun t => {t with names := t.names.insert n id, nodes := t.nodes.push node}
  return id

private def levelId (u : Level) : Encode Nat := do
  if let some id := (← get).levels[u]? then return id
  let node : Node ← match u with
    | .zero => pure .zero
    | .param n => pure (.param (← nameId n))
    | .succ a => pure (.succ (← levelId a))
    | .max a b => pure (.max (← levelId a) (← levelId b))
    | .imax a b => pure (.imax (← levelId a) (← levelId b))
    | .mvar _ => throw "unresolved universe"
  let id := (← get).nodes.size
  modify fun t => {t with levels := t.levels.insert u id, nodes := t.nodes.push node}
  return id

private def annotation : DataValue → Encode Annotation
  | .ofString s => pure (.str s)
  | .ofBool b => pure (.bool b)
  | .ofName n => return .name (← nameId n)
  | .ofNat n => pure (.nat n)
  | .ofInt i => pure (.int i)
  | .ofSyntax _ => throw "syntax in expression metadata"

private def binder : BinderInfo → String
  | .default => "default"
  | .implicit => "implicit"
  | .strictImplicit => "strictImplicit"
  | .instImplicit => "instImplicit"

private def exprId (e : Expr) : Encode Nat := do
  if let some id := (← get).terms[ExprStructEq.mk e]? then return id
  let node : Node ← match e with
    | .bvar i => pure (.bvar i)
    | .sort u => pure (.sort (← levelId u))
    | .const n us => pure (.const (← nameId n) (← us.mapM levelId))
    | .app f a => pure (.app (← exprId f) (← exprId a))
    | .lam n t b bi => pure (.lam (← nameId n) (← exprId t) (← exprId b) (binder bi))
    | .forallE n t b bi => pure (.forallE (← nameId n) (← exprId t) (← exprId b) (binder bi))
    | .letE n t a b nd => pure (.letE (← nameId n) (← exprId t) (← exprId a) (← exprId b) nd)
    | .proj n i a => pure (.proj (← nameId n) i (← exprId a))
    | .lit (.natVal n) => pure (.natVal (toString n))
    | .lit (.strVal s) => pure (.strVal s)
    | .mdata m b => do
      let fields ← m.entries.mapM fun (k,v) => return (← nameId k, ← annotation v)
      pure (.mdata fields (← exprId b))
    | .fvar _ | .mvar _ => throw "open expression"
  let id := (← get).nodes.size
  modify fun t => {t with terms := t.terms.insert ⟨e⟩ id, nodes := t.nodes.push node}
  return id

private def encode (d : DefinitionVal) : Encode Record := do
  let name ← nameId d.name
  let levelParams ← d.levelParams.mapM nameId
  let type ← exprId d.type
  let value ← exprId d.value
  let all ← d.all.mapM nameId
  let hints : Hints := match d.hints with
    | .opaque => .opaqueHint
    | .abbrev => .abbrevHint
    | .regular h => .regular h.toNat
  return ⟨name,levelParams,type,value,all,hints,(← get).nodes⟩

private inductive Entry where
  | name (n : Name)
  | level (u : Level)
  | term (e : Expr)

private def readBinder : String → Except String BinderInfo
  | "default" => pure .default
  | "implicit" => pure .implicit
  | "strictImplicit" => pure .strictImplicit
  | "instImplicit" => pure .instImplicit
  | _ => throw "invalid binder"

private def nameAt (xs : Array Entry) (i : Nat) : Except String Name := do
  let some (.name n) := xs[i]? | throw s!"invalid name reference {i}"
  return n

private def levelAt (xs : Array Entry) (i : Nat) : Except String Level := do
  let some (.level u) := xs[i]? | throw s!"invalid level reference {i}"
  return u

private def termAt (xs : Array Entry) (i : Nat) : Except String Expr := do
  let some (.term e) := xs[i]? | throw s!"invalid expression reference {i}"
  return e

private def readAnnotation (xs : Array Entry) : Annotation → Except String DataValue
  | .str s => pure (.ofString s)
  | .bool b => pure (.ofBool b)
  | .name i => return .ofName (← nameAt xs i)
  | .nat n => pure (.ofNat n)
  | .int i => pure (.ofInt i)

private def readNode (xs : Array Entry) (node : Node) : Except String Entry := do
  let n := nameAt xs
  let u := levelAt xs
  let e := termAt xs
  match node with
  | .anonymous => return .name .anonymous
  | .str p s => return .name (.str (← n p) s)
  | .num p i => return .name (.num (← n p) i)
  | .zero => return .level .zero
  | .param i => return .level (.param (← n i))
  | .succ a => return .level (.succ (← u a))
  | .max a b => return .level (.max (← u a) (← u b))
  | .imax a b => return .level (.imax (← u a) (← u b))
  | .bvar i => return .term (.bvar i)
  | .sort i => return .term (.sort (← u i))
  | .const i us => return .term (.const (← n i) (← us.mapM u))
  | .app f a => return .term (.app (← e f) (← e a))
  | .lam i t b bi => return .term (.lam (← n i) (← e t) (← e b) (← readBinder bi))
  | .forallE i t b bi => return .term (.forallE (← n i) (← e t) (← e b) (← readBinder bi))
  | .letE i t a b nd => return .term (.letE (← n i) (← e t) (← e a) (← e b) nd)
  | .proj i k a => return .term (.proj (← n i) k (← e a))
  | .natVal s =>
    let some v := s.toNat? | throw "invalid natural literal"
    return .term (.lit (.natVal v))
  | .strVal s => return .term (.lit (.strVal s))
  | .mdata fields b =>
    let entries ← fields.mapM fun (k,v) => return (← n k, ← readAnnotation xs v)
    return .term (.mdata ⟨entries⟩ (← e b))

private def decode (r : Record) : Except String DefinitionVal := do
  let mut xs := #[]
  for node in r.nodes do
    let entry ← readNode xs node
    xs := xs.push entry
  let hints : ReducibilityHints ← match r.hints with
    | .opaqueHint => pure .opaque
    | .abbrevHint => pure .abbrev
    | .regular h => do
      unless h.toUInt32.toNat == h do throw "invalid reduction height"
      pure (.regular h.toUInt32)
  return {
    name := ← nameAt xs r.name
    levelParams := ← r.levelParams.mapM (nameAt xs)
    type := ← termAt xs r.type
    value := ← termAt xs r.value
    safety := .safe
    all := ← r.all.mapM (nameAt xs)
    hints }

private def fresh (env : Kernel.Environment) (base : Name) : Name := Id.run do
  let mut i := 0
  while (env.find? (.num base i)).isSome do
    i := i + 1
  return .num base i

-- Use addDeclCore on the private kernel environment, with checking enabled
-- unconditionally. Each proof and its fresh definition are discarded together.
private def certify (env : Environment) (d : DefinitionVal) : Except String Unit := do
  let k := env.toKernelEnv
  let copy := fresh k d.name
  let .ok k := k.addDeclCore 0 0 (.defnDecl {d with name := copy, all := [copy]}) none
    | throw s!"kernel rejected replay of {d.name}"
  let .ok sort := Kernel.check env {} d.type | throw s!"invalid type of {d.name}"
  let .ok (.sort u) := Kernel.whnf env {} sort | throw s!"not a type: {d.name}"
  let us := d.levelParams.map Level.param
  let lhs := mkConst d.name us
  let rhs := mkConst copy us
  let statement := mkApp3 (mkConst ``Eq [u]) d.type lhs rhs
  let proof := mkApp2 (mkConst ``Eq.refl [u]) d.type rhs
  let theoremDecl := Declaration.thmDecl {
    name := fresh k copy, levelParams := d.levelParams, type := statement, value := proof }
  unless (k.addDeclCore 0 0 theoremDecl none).isOk do
    throw s!"kernel rejected whole-type agreement for {d.name}"

private def lookup (env : Environment) (n : Name) : Except String DefinitionVal := do
  let some (.defnInfo d) := env.toKernelEnv.find? n | throw s!"missing definition {n}"
  unless d.name == n && d.safety == .safe do throw s!"unsafe or mismatched definition {n}"
  if d.type.hasLooseBVars || d.value.hasLooseBVars then throw s!"open definition {n}"
  return d

private def audit (env : Environment) (roots : Array Name) :
    Except String (NameMap (Array Name)) :=
  Proof.auditAxioms env (roots.filter fun n => (lookup env n).isOk)

private def assumptions (index : NameMap (Array Name)) (n : Name) : Except String (Array Name) := do
  let some axioms := index.find? n | throw s!"changed or cyclic proof dependency of {n}"
  for ax in axioms do
    unless [``propext,``Classical.choice,``Quot.sound].contains ax do
      throw s!"{n} depends on unapproved axiom {ax}"
  return axioms

/-- Preserve request order and refusals. Only malformed dependency environments
fail the whole batch. The caller must bind the imported files to the records. -/
def capture (env : Environment) (roots : Array Name) : Except String (Array (Except String Json)) := do
  let index ← audit env roots
  return roots.map fun n => do
    let d ← lookup env n
    discard <| assumptions index n
    return toJson (← (encode d).run' {})

/-- Read back the stored DAG, require an exact match to the pinned declaration
(even binder names and annotations), then kernel check the reconstructed
definition and the equality theorem. The new proof only adds Eq and Eq.refl
to the dependencies already audited for the original declaration. -/
def replay (env : Environment) (rows : Array (Name × Json)) :
    Except String (Array (Except String (Array Name))) := do
  let index ← audit env (rows.map Prod.fst)
  return rows.map fun (n,payload) => do
    let d ← lookup env n
    let axioms ← assumptions index n
    unless payload == toJson (← (encode d).run' {}) do throw s!"stale record for {n}"
    let stored ← decode (← fromJson? payload)
    unless stored == d && stored.type.equal d.type && stored.value.equal d.value do
      throw s!"decoded declaration differs from {n}"
    certify env stored
    return axioms

end LeanElab.SortReplay
