import LeanElab.Closure
import LeanElab.Finite
import LeanElab.Decision

/-! Lean proof and import records for a trusted compiler catalog (WG-6996).
The worker supplies full kernel terms for the declarations it replayed.
Records describe what the Lean kernel checked. They confer no authority to
discharge a Noema contract or change a transaction's acceptance. -/
namespace LeanElab.Proof
open Noema Noema.Layer1 NoemaShell

def proofTy := "lean.proof.CheckedDeclaration"
def memberTy := "lean.proof.ProgramMember"
def moduleTy := "lean.proof.ReplayedModule"
def matchedTy := "lean.proof.CheckedMatchModule"
def proofOnlyTy := "lean.proof.TheoremsWithMatchAuxiliaries"
def logicTy := "lean.proof.LogicalModule"
def logicDeclTy := "lean.proof.LogicalDeclaration"
def logicKinds := ["Theorem", "Predicate", "ProofHelper", "Inductive", "Constructor", "Recursor"]
-- Preserve the old module and declaration types for existing snapshots.
def familyTy := "lean.proof.CheckedFamilyModule"
def familyDeclTy := "lean.proof.FamilyDeclaration"
def familyKinds := logicKinds ++
  ["DataInductive","DataConstructor","DataRecursor","DataHelper","Projection","Program","EmbeddedProof","ProofMatcher"]
-- Preserve historical schemas. Regeneration identifies compiler provenance,
-- independently of any executable agreement for the resulting operation.
def derivedTy := "lean.proof.ReplayedDerivations"
def derivedFamilyTy := "lean.proof.CheckedDerivedFamily"
def derivedDeclTy := "lean.proof.DerivedDeclaration"
def termsTy := "lean.proof.KernelTerms"
private def receiptTy := "lean.proof.Source"

/-- A dictionary stays a source declaration. A BEq projection uses the
method's existing table. A decision bit owns a separate executable entry. -/
structure Observation where
  dictionary : String
  carrier : String
  method : String
  key : String
  decision : Option Decision.Shape := none

def Observation.operation (o : Observation) : String :=
  if o.decision.isSome then Decision.operation else "BEq.beq"

private def observationTy := "lean.proof.BEqProjection"
private def observedTy := "lean.proof.WithObservations"
private def operationTy := "lean.proof.EqualityObservation"
private def operationsTy := "lean.proof.WithEqualityObservations"
private def observedSchemas := [moduleTy,derivedTy,derivedFamilyTy]
private def observationTypes (decisions : Bool) : List (ObjId × SemObject) :=
  let (outer,row) := if decisions then (operationsTy,operationTy) else (observedTy,observationTy)
  let extra := if decisions then [CtorDecl.mk "Decision" [.str,.str,.str,.str,.str,SourceSeq.ty .str]] else []
  [(row,.type ⟨0,⟨"BEq",[.str,.str,.str,.str]⟩ :: extra⟩),
   (outer,.type ⟨0,observedSchemas.map fun t =>
      ⟨t,[.adt t [],SourceSeq.ty (.adt row [])]⟩⟩)]

def withObservations (v : DataVal) (obs : Array Observation) : DataVal := Id.run do
  if obs.isEmpty then return v
  let .con t 0 _ := v | return v
  let some i := observedSchemas.idxOf? t | return v
  let decisions := obs.any (·.decision.isSome)
  let rows := obs.map fun o =>
    let base := [strD o.dictionary,strD o.carrier,strD o.method,strD o.key]
    match o.decision with
    | none => DataVal.con (if decisions then operationTy else observationTy) 0 base
    | some s => .con operationTy 1 (base ++ [strD s.ctor,SourceSeq.pack (s.fields.toArray.map strD)])
  return .con (if decisions then operationsTy else observedTy) i [v,SourceSeq.pack rows]

def unpackObservations (v : DataVal) : Except String (DataVal × List Observation) := do
  let .con ty tag fields := v | throw "invalid kernel receipt"
  let decisions := ty == operationsTy
  if !decisions && ty != observedTy then return (v,[])
  let [base@(.con t 0 _),rows] := fields | throw "missing observed module"
  let some items := SourceSeq.unpack rows | throw "invalid observations"
  unless observedSchemas[tag]? == some t && !items.isEmpty do throw "wrong observed module"
  let mut seen : Std.HashSet String := {}
  let mut obs := #[]
  for item in items do
    let .con kind i (.lit (.str d) :: .lit (.str r) :: .lit (.str m) :: .lit (.str k) :: rest) := item
      | throw "invalid equality observation"
    unless kind == (if decisions then operationTy else observationTy) && !seen.contains d && d != m do
      throw "ambiguous equality observation"
    let shape ← match i,rest with
      | 0,[] => pure none
      | 1,[.lit (.str ctor),fs] => do
        let some xs := SourceSeq.unpack fs | throw "missing decision fields"
        let fields ← xs.mapM fun x => do
          let .lit (.str f) := x | throw "invalid decision field"
          pure f
        pure (some (Decision.Shape.mk ctor fields))
      | _,_ => throw "invalid observation payload"
    seen := seen.insert d
    obs := obs.push (Observation.mk d r m k shape)
  unless decisions == obs.any (·.decision.isSome) do throw "wrong equality observation schema"
  return (base,obs.toList)

def Observation.program (o : Observation) (snap : Snapshot) (digest : String) (table : DataVal) : Bool :=
  Id.run do
    let .con ty 0 [.lit (.str n),.lit (.str id),_,_] := table | return false
    let some (.defn d) := snap.get? id | return false
    let pre := "lean.eval." ++ digest ++ "."
    let carrier := Ty.adt (pre ++ o.carrier) []
    return (ty == Structural.tableTy || ty == Enumerated.tableTy) && n == o.method &&
      id == pre ++ n && Finite.tableKey table == o.key && d.params == 0 &&
      d.ty == .arrow carrier [] (.arrow carrier [] .bool)

private def moduleSchema (ctor : String) (row : String := proofTy) : SemObject :=
  .type ⟨0, [⟨ctor, [.str, .str, .str, .bool,
    SourceSeq.ty (.adt Header.importId []), SourceSeq.ty (.adt row []),
    .adt termsTy [], .str, .bool]⟩]⟩

def types : List (ObjId × SemObject) :=
  [SourceSeq.object, (Header.importId, Header.importType),
   (memberTy, .type ⟨0, [⟨"Member", [.str, .str]⟩]⟩),
   (proofTy, .type ⟨0, [⟨"Theorem", [.str, .str, SourceSeq.ty .str, SourceSeq.ty (.adt memberTy [])]⟩,
     ⟨"Definition", [.str, .str, SourceSeq.ty .str, SourceSeq.ty (.adt memberTy [])]⟩]⟩),
   (termsTy, .type ⟨0, [⟨"LeanExport", [.int, .bytes]⟩]⟩),
   (moduleTy, moduleSchema "CheckedModule"),
   (matchedTy, moduleSchema "CheckedMatchModule"),
   (proofOnlyTy, moduleSchema "CheckedProofModule"),
   (logicDeclTy, .type ⟨0, logicKinds.map fun n =>
     ⟨n, [.str, .str, SourceSeq.ty .str, SourceSeq.ty (.adt memberTy [])]⟩⟩),
   (familyDeclTy, .type ⟨0, familyKinds.map fun n =>
     ⟨n, [.str, .str, SourceSeq.ty .str, SourceSeq.ty (.adt memberTy [])]⟩⟩),
   (derivedDeclTy, .type ⟨0, (familyKinds ++ ["DerivedOperation"]).map fun n =>
     ⟨n, [.str, .str, SourceSeq.ty .str, SourceSeq.ty (.adt memberTy [])]⟩⟩),
   (derivedTy, moduleSchema "ReplayedDerivations" derivedDeclTy),
   (derivedFamilyTy, moduleSchema "CheckedDerivedFamily" derivedDeclTy),
   (familyTy, moduleSchema "CheckedFamilyModule" familyDeclTy),
   (logicTy, moduleSchema "CheckedLogicalModule" logicDeclTy),
   (receiptTy, .type ⟨0, [⟨"Source", [.str, .str, .str, .str, .str]⟩]⟩)]

def receiptKey (path sha : String) := "lean.proof.source:" ++ sha ++ ":" ++ path

private def proofKey (v : DataVal) :=
  "lean.proof.checked:" ++ Hash.sha256HexBA (Fast.encodeDataBA v)

def allowed : List Lean.Name := [``propext,``Classical.choice,``Quot.sound]

structure Field where
  owner : Lean.Name
  ctor : Lean.Name
  index : Nat
  fields : List Lean.Name
  params : Nat := 0
  names : List String := []

/-- Check the actual object shape required by field_checked. Identical field
types are not a license to select a different de Bruijn index. -/
def checkField (snap : Snapshot) (digest name id : String) (table : DataVal) (f : Field) :
    Except String Unit := do
  let pre := "lean.eval." ++ digest ++ "."
  if f.params > 0 then
    let p ← Finite.readProjection snap table
    let carriers := f.fields.map fun x => match x with
      | .num .anonymous j => "$" ++ toString j
      | _ => x.toString
    unless id == pre ++ name && p.params == f.params && p.names == f.names && p.names[f.index]? == some name &&
        p.ctor == f.ctor.toString && p.fields == carriers do throw "different parameterized projection"
    return
  let t := pre ++ f.owner.toString
  let some (.type ⟨0,[⟨ctor, types⟩]⟩) := snap.get? t | throw "missing record layout"
  let some result := types[f.index]? | throw "missing projected field"
  let expected := SemObject.defn ⟨0,.arrow (.adt t []) [] result,
    .fn (.adt t []) [] result (.case (.var 0) [.var (types.length - 1 - f.index)])⟩
  unless id == pre ++ name && snap.get? id == some expected && ctor == f.ctor.toString &&
      types.length == f.fields.length do throw "different record projection"
  let .con ty 0 [_,_,scope,_] := table | throw "missing structural evidence"
  if ty == Enumerated.tableTy then
    -- Finite.replay checks every tuple rather than a structural graph.
    for source in f.fields, field in types do
      unless (source == ``Bool && field == .bool) || (source == ``PUnit && field == .unit) do
        throw "unsupported enumerated field carrier"
    return
  let some (_,layout) := Structural.Layout.decode scope | throw "missing structural layout"
  let [out,root] := layout.roots | throw "expected a unary projection"
  let some node := layout.nodes[root]? | throw "missing record"
  let [children] := node.branches | throw "expected one record constructor"
  unless ty == Structural.tableTy && node.tag == t && node.params.isEmpty &&
      children.length == f.fields.length && children[f.index]? == some out do
    throw "incorrect projection layout"
  for child in children, source in f.fields do
    let some carrier := layout.nodes[child]? | throw "missing field carrier"
    unless carrier.params.isEmpty && (carrier.tag == source.toString || carrier.tag == pre ++ source.toString) do
      throw "different record field carrier"

/-- A body only counts as executable agreement if the original lowering and
its entire dependency closure still match and the Noema checks replay. -/
private def executable (snap : Snapshot) (digest name : String) (links : List DataVal)
    (field : Option Field := none) : Except String Unit := do
  let members : List (String × SemObject) ← links.mapM fun link => do
    let .con t 0 [.lit (.str id), .lit (.str h)] := link | throw "invalid program member"
    let some obj := snap.get? id | throw s!"missing program member {id}"
    unless t == memberTy && Repo.contentHex obj == h do throw s!"changed program member {id}"
    return (id,obj)
  unless (members.map Prod.fst).eraseDups.length == members.length do throw "duplicate executable member"
  let (key,.value ⟨_,table⟩) :: defs := members | throw "missing call table"
  let .con ty _ [.lit (.str n),.lit (.str id),_,_] := table | throw "invalid call table"
  unless ([Finite.tableTy,Finite.symbolicTy,Finite.dataTy,Finite.projectionTy,Enumerated.tableTy].contains ty || Structural.isTable ty) && key == Finite.tableKey table && n == name &&
      id.startsWith ("lean.eval." ++ digest ++ ".") do throw "call table belongs to another declaration"
  let localSnap := Snapshot.ofList defs
  if let .error _ := Check.checkSnapshot localSnap then throw "invalid checked program"
  discard <| Finite.replay localSnap table
  if let some f := field then checkField localSnap digest name id table f

/-- The compiler can generate match eliminators with no separate source
command. For an executable module each such declaration must be reachable
from a checked source function in this module's actual dependency graph.
Their use is covered in context, never reported as independent agreement. -/
def coveredMatchers (graph : DataVal) (roots : List String) : Bool := Id.run do
  let .con _ 0 [_,_,items] := graph | return false
  let some rows := SourceSeq.unpack items | return false
  let mut helpers : Std.HashSet String := {}
  let mut edges : Std.HashMap String (List String) := {}
  for row in rows do
    let .con _ k [.lit (.str name),.lit (.bool false),_,_,span,_,refs] := row | return false
    if k == 2 then continue
    unless k == 1 do return false
    unless roots.contains name do
      unless SourceSeq.unpack span == some [] do return false
      helpers := helpers.insert name
    let some children := SourceSeq.unpack refs | return false
    let some ns := children.mapM (fun x => match x with | .lit (.str s) => some s | _ => none) | return false
    edges := edges.insert name ns
  if helpers.isEmpty || roots.isEmpty then return false
  let mut pending := roots.toArray
  for i in [:rows.length] do
    let some name := pending[i]? | break
    for dep in edges.getD name [] do
      if helpers.contains dep then
        helpers := helpers.erase dep
        pending := pending.push dep
  return helpers.isEmpty

private def termIndex (j : Noema.Json.J) (field : String) : Except String Nat := do
  let some i := (j.get? field).bind Noema.Json.J.getNat? | throw s!"missing kernel index {field}"
  return i

private abbrev Term := Noema.Json.J
private def entryAt {α : Type} (xs : Array α) (j : Term) (key : String) : Except String α := do
  let some e := xs[← termIndex j key]? | throw s!"invalid kernel reference {key}"
  return e

private def recordLayout (names : Array Lean.Name) (terms : Array Term)
    (t c : Lean.Name) (ctor : Term) : Except String (List (String × Field)) := do
  let mut binders := #[]
  let mut types := #[]
  let mut e ← entryAt terms ctor "type"
  let arity ← termIndex ctor "numFields"
  let params ← termIndex ctor "numParams"
  unless arity > 0 && arity <= terms.size && params <= 32 do
    throw "unsupported data constructor arity"
  for _ in [:params] do
    let some b := e.get? "forallE" | throw "missing type parameter"
    unless ((← entryAt terms b "type").get? "sort").isSome do throw "expected type parameter"
    e ← entryAt terms b "body"
  for i in [:arity] do
    let some b := e.get? "forallE" | throw "missing field binder"
    let n ← entryAt names b "name"
    let domain ← entryAt terms b "type"
    let source ← if let some ty := domain.get? "const" then entryAt names ty "name"
      else do
        let some j := (domain.get? "bvar").bind Noema.Json.J.getNat? | throw "unsupported field type"
        unless i <= j && j < params+i do throw "dependent record field"
        pure (Lean.Name.num .anonymous (params+i-1-j))
    unless n.isAtomic && !n.isAnonymous && !binders.contains n do throw "invalid field name"
    binders := binders.push n
    types := types.push source
    e ← entryAt terms b "body"
  for i in [:params] do
    let some a := e.get? "app" | throw "missing record type argument"
    unless ((← entryAt terms a "arg").get? "bvar").bind Noema.Json.J.getNat? == some (arity+i) do
      throw "different record type argument"
    e ← entryAt terms a "fn"
  let some result := e.get? "const" | throw "invalid constructor result"
  unless (← entryAt names result "name") == t do throw "wrong constructor result"
  let fields := binders.toList.map fun n => (t ++ n).toString
  return fields.mapIdx fun i n => (n, ⟨t,c,i,types.toList,params,fields⟩)

/-- LeanExport groups all the members of a mutual family. Validate the group
as a unit. Check the minor premise count and the ordered rule references.
The trusted worker checks the actual terms during kernel replay. -/
private def familyBlock (names : Array Lean.Name) (terms : Array Term) (prop : Array Bool)
    (block : Term) (roles : Std.HashMap String Nat) (extended : Bool) :
    Except String (List String × List (String × Nat) × List (String × Field)) := do
  let some (.arr tys) := block.get? "types" | throw "missing inductive types"
  let some (.arr cs) := block.get? "ctors" | throw "missing constructors"
  let some (.arr rs) := block.get? "recs" | throw "missing recursors"
  let first :: _ := tys | throw "empty family"
  let root ← entryAt names first "name"
  let nested ← termIndex first "numNested"
  unless tys.length + nested == rs.length && (nested == 0 || extended) do
    throw "incomplete recursor group"
  let group ← tys.mapM fun ty => termIndex ty "name"
  let mut members := []
  let mut minors := cs.length
  for i in [:nested] do
    let aux := (Lean.mkRecName root).appendIndexAfter (i+1)
    let [r] := rs.filter fun r => (entryAt names r "name").toOption == some aux
      | throw "missing or duplicate nested recursor"
    let some (.arr rules) := r.get? "rules" | throw "missing nested rules"
    let some (.arr allTypes) := r.get? "all" | throw "missing nested owners"
    unless roles[aux.toString]? == some 5 && (allTypes.mapM Noema.Json.J.getNat?) == some group &&
        (← termIndex r "numParams") == (← termIndex first "numParams") &&
        (← termIndex r "numMotives") == rs.length && !rules.isEmpty &&
        (r.get? "isUnsafe").bind Noema.Json.J.getBool? == some false do
      throw "wrong nested recursor"
    let major := (← termIndex r "numParams") + rs.length + (← termIndex r "numMinors") +
      (← termIndex r "numIndices")
    unless major < terms.size do throw "invalid nested telescope"
    let mut e ← entryAt terms r "type"
    for _ in [:major] do
      let some b := e.get? "forallE" | throw "missing nested binder"
      e ← entryAt terms b "body"
    let some b := e.get? "forallE" | throw "missing nested major"
    e ← entryAt terms b "type"
    for _ in [:terms.size] do
      let some app := e.get? "app" | break
      e ← entryAt terms app "fn"
    let some head := e.get? "const" | throw "invalid nested major"
    let container ← entryAt names head "name"
    let mut seen := #[]
    for rule in rules do
      let c ← entryAt names rule "ctor"
      unless c.getPrefix == container && !seen.contains c &&
          (← termIndex rule "rhs") < terms.size && (← termIndex rule "nfields") < terms.size do
        throw "different nested rule"
      seen := seen.push c
    let below := (root ++ `below).appendIndexAfter (i+1)
    let brec := (Lean.mkBRecOnName root).appendIndexAfter (i+1)
    unless roles[below.toString]? == some 3 && roles[brec.toString]? == some 0 do
      throw "missing nested recursion helpers"
    members := aux.toString :: members
    minors := minors + rules.length
  for r in rs do
    unless (← termIndex r "numMinors") == minors do throw "wrong number of minor premises"
  let mut required := []
  let mut fields := []
  let mut remaining := cs
  for ty in tys do
    let tid ← termIndex ty "name"
    let t ← entryAt names ty "name"
    let params ← termIndex ty "numParams"
    let indices ← termIndex ty "numIndices"
    let isData := roles[t.toString]? == some 6
    let tag := if isData then 6 else 3
    let some (.arr ctors) := ty.get? "ctors" | throw "missing constructor list"
    let some (.arr allTypes) := ty.get? "all" | throw "missing inductive group"
    unless (allTypes.mapM Noema.Json.J.getNat?) == some group && (← termIndex ty "numNested") == nested &&
        (nested == 0 || (!isData && indices > 0)) &&
        (← entryAt prop ty "type") == !isData do throw "wrong inductive family"
    if isData || indices == 0 then
      unless group.length == 1 && ctors.length == 1 &&
          (ty.get? "isRec").bind Noema.Json.J.getBool? == some false do throw "not a plain record"
    if isData then
      unless extended && indices == 0 && params <= 32 do throw "invalid data record"
      let mut typ ← entryAt terms ty "type"
      for _ in [:params] do
        let some b := typ.get? "forallE" | throw "missing record parameter"
        unless ((← entryAt terms b "type").get? "sort").isSome do throw "expected a type binder"
        typ ← entryAt terms b "body"
      unless (typ.get? "sort").isSome do throw "expected a data sort"
    else if indices > 0 && !extended then throw "unexpected indexed relation"
    let [elim] := rs.filter fun r => (entryAt names r "name").toOption == some (Lean.mkRecName t)
      | throw "missing or duplicate recursor"
    let some (.arr rules) := elim.get? "rules" | throw "missing reduction rules"
    let some (.arr allRecs) := elim.get? "all" | throw "missing recursor group"
    unless (allRecs.mapM Noema.Json.J.getNat?) == some group && (← termIndex elim "numParams") == params &&
        (← termIndex elim "numIndices") == indices && (← termIndex elim "numMotives") == rs.length &&
        rules.length == ctors.length do
      throw "inconsistent recursor arity"
    let mut entries := [(ty,tag),(elim,tag+2)]
    let helper := if isData then 9 else 2
    required := ((Lean.mkCasesOnName t).toString,helper) :: required
    let below := t.getPrefix ++ `below
    let isBelow := (t == below && roles[(Lean.mkBRecOnName t.getPrefix).toString]? == some 0) ||
      (List.range group.length).any fun i =>
        t == below.appendIndexAfter (i+1) && roles[((Lean.mkRecName t.getPrefix).appendIndexAfter (i+1)).toString]? == some 5
    if indices == 0 || !isBelow then
      required := ((Lean.mkRecOnName t).toString,helper) :: required
    for ctorRef in ctors, rule in rules, i in [:ctors.length] do
      let ctor :: rest := remaining | throw "missing constructor"
      remaining := rest
      let cid ← termIndex ctor "name"
      let c ← entryAt names ctor "name"
      unless ctorRef.getNat? == some cid && c.getPrefix == t && (← termIndex ctor "induct") == tid &&
          (← termIndex ctor "cidx") == i && (← termIndex ctor "numParams") == params &&
          (← termIndex rule "ctor") == cid && (← termIndex rule "nfields") == (← termIndex ctor "numFields") &&
          (← termIndex rule "rhs") < terms.size do throw "inconsistent constructor or recursor rule"
      entries := (ctor,tag+1) :: entries
      if indices == 0 then required := ((Lean.mkFlatCtorOfStructCtorName c).toString,helper) :: required
      if isData then
        fields := (← recordLayout names terms t c ctor) ++ fields
        for n in [t ++ `ctorIdx,t ++ `noConfusionType,t ++ `noConfusion,c ++ `noConfusion,
                  t ++ `_sizeOf_1,t ++ `_sizeOf_inst] do required := (n.toString,9) :: required
    for (e,k) in entries do
      let n ← entryAt names e "name"
      unless roles[n.toString]? == some k && (← termIndex e "type") < terms.size &&
          (e.get? "isUnsafe").bind Noema.Json.J.getBool? == some false do throw "family role mismatch"
      members := n.toString :: members
  unless remaining.isEmpty do throw "extra constructor"
  return (members,required,fields)

private def requireConst (names : Array Lean.Name) (e : Term) (n : Lean.Name)
    (atZero := false) : Except String Unit := do
  let some c := e.get? "const" | throw "expected a constant in equality evidence"
  let some (.arr us) := c.get? "us" | throw "missing constant universes"
  unless (← entryAt names c "name") == n && (if atZero then us matches [.num 0] else us.isEmpty) do
    throw "different equality constant or universes"

/-- A DecidableEq instance is a direct alias of a dependent method. Check
both de Bruijn indices and the universe of Eq, and recover the ordered
field types from both halves of the actual generated matcher arm. -/
private def Observation.checkDecision (o : Observation) (s : Decision.Shape)
    (names : Array Lean.Name) (terms : Array Term) (dict method : Term)
    (one : Option Nat) (roles : Std.HashMap String Nat) : Except String Unit := do
  let some u := one | throw "missing type universe"
  let atOne := fun (e : Term) (n : Lean.Name) => do
    let some c := e.get? "const" | throw "missing decision constant"
    let some (.arr [level]) := c.get? "us" | throw "wrong decision universe arity"
    unless level.getNat? == some u && (← entryAt names c "name") == n do throw "wrong decision constant"
  let binder := fun (e : Term) (kind : String) (ty : Lean.Name) => do
    let some b := e.get? kind | throw "missing decision binder"
    let some (.str "default") := b.get? "binderInfo" | throw "implicit decision argument"
    requireConst names (← entryAt terms b "type") ty
    entryAt terms b "body"
  let app := fun (e : Term) => do
    let some a := e.get? "app" | throw "missing decision application"
    pure (← entryAt terms a "fn", ← entryAt terms a "arg")
  let arguments := fun (e : Term) => do
    let (fx,y) ← app e
    let (f,x) ← app fx
    unless (← termIndex x "bvar") == 1 && (← termIndex y "bvar") == 0 do
      throw "wrong decision operands"
    pure f
  let (cls,r) ← app (← entryAt terms dict "type")
  atOne cls ``DecidableEq
  requireConst names r o.carrier.toName
  requireConst names (← entryAt terms dict "value") o.method.toName
  let mut ty ← entryAt terms method "type"
  let mut body ← entryAt terms method "value"
  for _ in [:2] do
    ty ← binder ty "forallE" o.carrier.toName
    body ← binder body "lam" o.carrier.toName
  let (dec,p) ← app ty
  requireConst names dec ``Decidable
  let (eq,carrier) ← app (← arguments p)
  atOne eq ``Eq
  requireConst names carrier o.carrier.toName
  let (call,arm) ← app body
  let (matcher,_) ← app (← arguments call)
  let some c := matcher.get? "const" | throw "missing decision matcher"
  let n ← entryAt names c "name"
  atOne matcher n
  unless roles[n.toString]? == some 14 && n != o.method.toName && n != o.dictionary.toName do
    throw "unreplayed decision matcher"
  let mut branch := arm
  for f in s.fields ++ s.fields do branch ← binder branch "lam" f.toName
  unless (branch.get? "app").isSome do throw "incorrect decision field count"

/-- Independently follow the *actual* archived constructor argument and
the two binders of its method. No convention about generated names enters
this check. A different, even equally typed, method invalidates the link. -/
private def Observation.checkTerms (o : Observation) (names : Array Lean.Name) (terms : Array Term)
    (defs : Std.HashMap String Term) (one : Option Nat) (roles : Std.HashMap String Nat) : Except String Unit := do
  let some dict := defs[o.dictionary]? | throw "missing equality dictionary body"
  let some method := defs[o.method]? | throw "missing equality method body"
  for (entry,n) in [(dict,o.dictionary),(method,o.method)] do
    let some (.arr []) := entry.get? "levelParams" | throw "polymorphic equality observation"
    let some (.str "safe") := entry.get? "safety" | throw "unsafe equality observation"
    unless (← entryAt names entry "name") == n.toName do throw "ambiguous equality declaration"
  if let some s := o.decision then return ← o.checkDecision s names terms dict method one roles
  let some ty := (← entryAt terms dict "type").get? "app" | throw "missing BEq type"
  let some value := (← entryAt terms dict "value").get? "app" | throw "missing BEq constructor"
  let some ctor := (← entryAt terms value "fn").get? "app" | throw "missing BEq carrier"
  requireConst names (← entryAt terms ty "fn") ``BEq true
  requireConst names (← entryAt terms ctor "fn") ``BEq.mk true
  requireConst names (← entryAt terms value "arg") o.method.toName
  for app in [ty,ctor] do requireConst names (← entryAt terms app "arg") o.carrier.toName
  let mut result ← entryAt terms method "type"
  for _ in [:2] do
    let some b := result.get? "forallE" | throw "missing BEq argument"
    let some (.str "default") := b.get? "binderInfo" | throw "implicit BEq argument"
    requireConst names (← entryAt terms b "type") o.carrier.toName
    result ← entryAt terms b "body"
  requireConst names result ``Bool

/-- Recompute logical roles from the numbered kernel export. In particular,
changing a declaration's receipt tag cannot turn a computational definition
into a predicate. For a mixed module only check the selected declarations
and observations, without claiming complete family or command coverage. -/
private def checkTerms (data : ByteArray) (size : Nat)
    (roles : Std.HashMap String Nat) (noRange : Std.HashSet String)
    (logical extended : Bool) (obs : List Observation) : Except String (Std.HashMap String Field) := do
  let mut names : Array Lean.Name := #[.anonymous]
  let mut one := none
  let mut prop : Array Bool := #[]
  let mut pending := roles
  let mut allowedHelpers : Std.HashMap String Nat := {}
  let mut fields : Std.HashMap String Field := {}
  let mut projections : Std.HashMap String Nat := {}
  let mut terms : Array Term := #[]
  let mut defs : Std.HashMap String Term := {}
  let mut helpers := #[]
  let mut start := 0
  let mut count := 0
  for h : i in [:data.size] do
    if data[i] != 10 then continue
    let some line := String.fromUTF8? (data.extract start i) | throw "invalid logical term encoding"
    let j ← Noema.Json.parse line
    start := i + 1
    count := count + 1
    if (j.get? "succ").bind Noema.Json.J.getNat? == some 0 then
      if one.isSome then throw "duplicate kernel universe"
      one := some (← termIndex j "il")
    if (j.get? "in").isSome then
      unless (← termIndex j "in") == names.size do throw "noncanonical kernel name index"
      let some part := j.get? "str" <|> j.get? "num" | throw "missing name component"
      let some pre := names[← termIndex part "pre"]? | throw "invalid name prefix"
      if let some (.str s) := part.get? "str" then names := names.push (.str pre s)
      else names := names.push (.num pre (← termIndex part "i"))
    if (j.get? "ie").isSome then
      unless (← termIndex j "ie") == prop.size do throw "noncanonical kernel term index"
      terms := terms.push j
      if let some binder := j.get? "forallE" then
        let some result := prop[← termIndex binder "body"]? | throw "invalid binder body"
        prop := prop.push result
      else prop := prop.push ((j.get? "sort").bind Noema.Json.J.getNat? == some 0)
    for field in ["thm", "def"] do
      let some entry := j.get? field | continue
      let some n := names[← termIndex entry "name"]? | throw "invalid kernel declaration name"
      let some isPredicate := prop[← termIndex entry "type"]? | throw "invalid declaration type"
      let some tag := pending[n.toString]? | throw "unbound logical declaration"
      unless (← termIndex entry "value") < prop.size do throw "missing logical declaration value"
      if field == "def" && !obs.isEmpty then defs := defs.insert n.toString entry
      if field == "thm" then
        unless tag == 0 do throw "theorem role mismatch"
      else if !logical then unless tag == 1 || tag == 14 do throw "invalid observed definition"
      else if tag == 2 || tag == 9 then helpers := helpers.push (n,tag)
      else if tag == 10 then projections := projections.insert n.toString (← termIndex entry "value")
      else if tag == 14 then pure ()
      else if tag == 11 then unless !isPredicate do throw "computational tag on predicate"
      else if tag == 12 || tag == 13 then
        unless noRange.contains n.toString && (tag == 12 || roles[n.getPrefix.toString]? == some 0) do
          throw "unexpected generated proof"
      else unless tag == 1 && isPredicate do throw "expected a proposition-valued definition"
      pending := pending.erase n.toString
    if let some block := j.get? "inductive" then
      let (ns,required,layout) ← familyBlock names terms prop block roles extended
      for n in ns do
        unless pending.contains n do throw "duplicate family member"
        pending := pending.erase n
      for (n,tag) in required do allowedHelpers := allowedHelpers.insert n tag
      for (n,f) in layout do fields := fields.insert n f
  for (n,k) in helpers do
    if allowedHelpers[n.toString]? == some k then
      allowedHelpers := allowedHelpers.erase n.toString
    else unless k == 2 && Lean.isPrivateName n && noRange.contains n.toString do
      throw "unexpected family helper"
  unless fields.size == projections.size do throw "missing record projections"
  for (n,f) in fields do
    let some i := projections[n]? | throw "missing projection body"
    let some value := terms[i]? | throw "missing projection term"
    let mut term := value
    for _ in [:f.params] do
      let some param := term.get? "lam" | throw "missing parameter abstraction"
      term ← entryAt terms param "body"
    let some lam := term.get? "lam" | throw "invalid projection"
    let some proj := (← entryAt terms lam "body").get? "proj" | throw "invalid projected body"
    unless (← entryAt names proj "typeName") == f.owner && (← termIndex proj "idx") == f.index &&
        ((← entryAt terms proj "struct").get? "bvar").bind Noema.Json.J.getNat? == some 0 do
      throw "projection differs from constructor field"
  unless pending.isEmpty && allowedHelpers.isEmpty && start == data.size && count == size do
    throw "incomplete logical kernel archive"
  for o in obs do o.checkTerms names terms defs one roles
  return fields

private def Observation.checkGraph (o : Observation) (s : Decision.Shape)
    (decls : List DataVal) (digest : String) : Except String Unit := do
  let source := fun (n : String) (kind : Nat) (t : Lean.Expr) => do
    let [.con _ k [_,.lit (.bool false),h,b,span,_,refs]] := decls.filter (fun x => match x with
      | .con _ _ (.lit (.str name) :: _) => name == n
      | _ => false) | throw "missing or ambiguous decision source"
    unless k == kind && h == natD t.hash.toNat do throw "different decision source type"
    return (b,span,refs)
  let r := Lean.mkConst o.carrier.toName
  let (body,span,refs) ← source o.dictionary 1 (Lean.mkApp (Lean.mkConst ``DecidableEq [.one]) r)
  let some [_,_,_,_] := SourceSeq.unpack span | throw "missing deriving range"
  let some used := SourceSeq.unpack refs | throw "missing decision references"
  unless used.contains (strD o.method) && body == natD (Lean.mkConst o.method.toName).hash.toNat do
    throw "different decision method"
  let eq := Lean.mkApp3 (Lean.mkConst ``Eq [.one]) r (.bvar 1) (.bvar 0)
  let binder := Lean.mkForall .anonymous .default r
  discard <| source o.method 1 (binder (binder (Lean.mkApp (Lean.mkConst ``Decidable) eq)))
  discard <| source o.carrier 5 (Lean.mkSort .one)
  let ctor := s.fields.foldr (fun f t => Lean.mkForall .anonymous .default (Lean.mkConst f.toName) t) r
  discard <| source s.ctor 6 ctor
  let entry := Decision.entry o.method
  unless o.key == "lean.eval." ++ digest ++ "." ++ entry && !decls.any (fun x => match x with
      | .con _ _ (.lit (.str name) :: _) => name == entry
      | _ => false) do throw "wrong or shadowed decision entry"

private def check (snap : Snapshot) (digest : String) (m v : DataVal) :
    Except String (String × Nat × Nat × Nat × Bool) := do
  let (v,obs) ← unpackObservations v
  let .con t 0 [.lit (.str name), .lit (.str version), .lit (.str src), .lit (.bool _),
                imports, thms, terms, .lit (.str graph), .lit (.bool commands)] := v | throw "invalid proof record"
  let .con mt 0 [.lit (.str mn), deps, rows] := m | throw "invalid module graph"
  let withHelpers := t == proofOnlyTy
  let derived := t == derivedTy || t == derivedFamilyTy
  let extended := t == familyTy || t == derivedFamilyTy
  let logical := t == logicTy || extended
  unless (t == moduleTy || derived || withHelpers || logical || t == matchedTy) && mt == Closure.modTy && version == Lean.versionString &&
      src == digest && name == mn && Hash.sha256HexBA (Fast.encodeDataBA m) == graph do
    throw "proof module, compiler, source or declaration graph mismatch"
  let some imps := (SourceSeq.unpack imports).bind (·.mapM Header.readImport)
    | throw "malformed checked imports"
  unless SourceSeq.unpack deps == some (imps.map (fun i => strD i.module.toString)) do
    throw "checked import order differs from compiler graph"
  let some proofs := SourceSeq.unpack thms | throw "invalid theorem list"
  let some decls := SourceSeq.unpack rows | throw "invalid declaration list"
  let mut table : Std.HashMap String Nat := {}
  let mut noRange : Std.HashSet String := {}
  for decl in decls do
    let .con row k [.lit (.str n), .lit (.bool uns), typeHash, .lit (.int body), span, _, refs] := decl
      | throw "invalid compiler declaration"
    unless row == Closure.rowTy do throw "wrong compiler declaration type"
    if logical && SourceSeq.unpack span == some [] then noRange := noRange.insert n
    if !obs.isEmpty && obs.any (fun o => o.decision.isNone && (o.dictionary == n || o.method == n)) then
      let some [_,_,_,_] := SourceSeq.unpack span | throw "missing BEq source range"
      if let some o := obs.find? (·.dictionary == n) then
        let some used := SourceSeq.unpack refs | throw "invalid BEq reference list"
        let carrier := Lean.mkConst o.carrier.toName
        let ty := Lean.mkApp (Lean.mkConst ``BEq [.zero]) carrier
        let ctor := Lean.mkApp2 (Lean.mkConst ``BEq.mk [.zero]) carrier (Lean.mkConst o.method.toName)
        unless used.contains (strD o.method) && typeHash == natD ty.hash.toNat &&
            body == (ctor.hash.toNat : Int) do throw "BEq observation differs from compiler graph"
    if withHelpers && k == 1 then
      unless Lean.isPrivateName n.toName && SourceSeq.unpack span == some [] do
        throw "a proof helper must be private and have no source declaration range"
    if !uns && ((body >= 0 && (k == 1 || k == 2)) ||
        (logical && body == -1 && k >= 5 && k <= 7)) then
      if table.contains n then throw "duplicate compiler declaration"
      table := table.insert n k
  let mut thmCount := 0
  let mut predicates := 0
  let mut families := 0
  let mut programs := #[]
  let mut proofRoots := #[]
  let mut embedded : Std.HashSet String := {}
  let mut derivedCount := 0
  let mut missingOperation := false
  let mut recursors := 0
  let mut executed := 0
  let mut roots := []
  let mut roles : Std.HashMap String Nat := {}
  let mut linked : Std.HashMap String String := {}
  for proof in proofs do
    let .con ty tag [.lit (.str n), .lit (.str statement), axioms, members] := proof
      | throw "invalid checked declaration"
    let valid := if logical then
        ty == (if derived then derivedDeclTy else if extended then familyDeclTy else logicDeclTy) &&
          (extended || tag < 6) && (derived || tag < 14) &&
          table.contains n && table[n]? == [2,1,1,5,6,7,5,6,7,1,1,1,1,1,1][tag]?
      else if derived then ty == derivedDeclTy && (tag <= 1 || tag == 14) &&
        table[n]? == some (if tag == 0 then 2 else 1)
      else ty == proofTy && tag <= 1 && table[n]? == some (2 - tag)
    unless valid && !statement.isEmpty do
      throw "checked declaration differs from compiler graph"
    table := table.erase n
    let some links := SourceSeq.unpack members | throw "invalid program link"
    if tag == 14 then
      if links.isEmpty then missingOperation := true
      derivedCount := derivedCount + 1
    if logical || !obs.isEmpty then roles := roles.insert n tag
    if logical then
      unless tag == 14 || (tag == 10 || tag == 11) == !links.isEmpty do throw "wrong executable role"
      if tag == 0 || tag == 1 || tag == 13 then proofRoots := proofRoots.push n
      match tag with
      | 1 => predicates := predicates + 1
      | 3 | 6 => families := families + 1
      | 5 | 8 => recursors := recursors + 1
      | 12 => embedded := embedded.insert n
      | _ => pure ()
    if tag == 0 then
      unless links.isEmpty do throw "unexpected executable attached to theorem"
      thmCount := thmCount + 1
    else if !links.isEmpty then
      if !obs.isEmpty then
        let .con _ 0 [.lit (.str key),_] :: _ := links | throw "invalid observed program"
        linked := linked.insert n key
      if extended then programs := programs.push (n,links)
      else executable snap digest n links
      executed := executed + 1
      roots := n :: roots
    let some assumptions := SourceSeq.unpack axioms | throw "invalid assumption list"
    unless assumptions.all (fun a => allowed.any (fun ax => strD ax.toString == a)) do
      throw "unapproved theorem assumption"
  let .con termType 0 [.lit (.int size), .lit (.bytes data)] := terms | throw "invalid proof term table"
  unless termType == termsTy && size >= (proofs.length : Int) &&
      (size == 0) == proofs.isEmpty && (data.size == 0) == proofs.isEmpty do
    throw "proof term coverage mismatch"
  if withHelpers then
    unless commands && thmCount > 0 && thmCount < proofs.length && executed == 0 &&
        proofs.length == decls.length do throw "incomplete proof module or executable proof helper"
  if t == matchedTy then
    unless commands && proofs.length == decls.length && coveredMatchers m roots do
      throw "incomplete or unreferenced compiler matchers"
  if logical || !obs.isEmpty then
    let fields ← checkTerms data size.toNat roles noRange logical extended obs
    for (n,links) in programs do executable snap digest n links fields[n]?
    for o in obs do
      if let some s := o.decision then
        unless derived && roles[o.dictionary]? == some 14 && roles[o.method]? == some 14 &&
            !linked.contains o.dictionary && !linked.contains o.method do throw "wrong decision source role"
        o.checkGraph s decls digest
        let some objects := s.program digest o.carrier o.method | throw "unsupported decision program"
        unless objects.all (fun (k,obj) => snap.get? k == some obj) do throw "different decision program"
        continue
      unless !linked.contains o.dictionary && linked[o.method]? == some o.key do
        throw "BEq observation differs from the checked method link"
      let some (.value ⟨_,callTable⟩) := snap.get? o.key | throw "missing BEq method table"
      unless o.program snap digest callTable do throw "different BEq method program"
  if logical then
    unless commands && proofs.length == decls.length && table.isEmpty &&
        predicates + families > 0 && families <= recursors && (!extended || families > 0) do
      throw "incomplete logical module"
    if !embedded.isEmpty then
      let mut edges : Std.HashMap String (List DataVal) := {}
      for row in decls do
        let .con _ _ [.lit (.str n),_,_,_,_,_,refs] := row | throw "invalid proof graph"
        let some children := SourceSeq.unpack refs | throw "invalid references"
        edges := edges.insert n children
      for i in [:decls.length] do
        let some n := proofRoots[i]? | break
        for ref in edges.getD n [] do
          let .lit (.str dep) := ref | throw "bad dependency"
          if embedded.contains dep then
            embedded := embedded.erase dep
            proofRoots := proofRoots.push dep
      unless embedded.isEmpty do throw "unreachable proof auxiliary"
  unless derived == (derivedCount > 0) do throw "inconsistent derivation evidence"
  let complete := commands && !missingOperation && (withHelpers || logical || t == matchedTy || thmCount + executed == decls.length)
  return (mn, thmCount, proofs.length - thmCount, executed, complete)

/-- No executable result may be advertised independently of its originating
kernel declaration. Check both directions, including when the step has
no kernel record or a caller filters the reported definition names. -/
def checkPrograms (receipt : Option DataVal) (keys : List String) : Except String Unit := do
  let mut remaining := Std.HashSet.ofList keys
  unless remaining.size == keys.length do throw "duplicate executable table"
  if let some v := receipt then
    let (v,_) ← unpackObservations v
    let .con _ 0 [_,_,_,_,_,rows,_,_,_] := v | throw "invalid kernel evidence"
    let some decls := SourceSeq.unpack rows | throw "invalid kernel declarations"
    for row in decls do
      let .con _ _ [_,_,_,links] := row | throw "invalid kernel declaration"
      let some members := SourceSeq.unpack links | throw "invalid kernel links"
      if members.isEmpty then continue
      let .con _ _ [.lit (.str key),_] :: _ := members | throw "invalid kernel link"
      unless remaining.contains key do throw "missing or repeated executable agreement"
      remaining := remaining.erase key
  unless remaining.isEmpty do throw "executable agreement without kernel evidence"

/-- Reconstruct the import modes, order and implicit prelude on every writer
pass. Source facts such as newlines may differ between equivalent checkouts. -/
def verifyWriter (snap : Snapshot) (path sha : String) (bytes : ByteArray) : Except String Unit := do
  let some source := snap.get? (receiptKey path sha) | return ()
  let .value ⟨_, .con ty 0 [.lit (.str p), .lit (.str s), .lit (.str k),
                            .lit (.str link), .lit (.str linkDigest)]⟩ := source
    | throw "invalid proof source link"
  unless ty == receiptTy && path == p && sha == s && Hash.sha256HexBA bytes == sha do
    throw "proof source digest changed"
  let some (.value ⟨_, v⟩) := snap.get? k | throw "missing checked proof table"
  unless proofKey v == k do throw "checked proof table changed"
  let some obj := snap.get? link | throw "missing proof declaration graph"
  unless Repo.contentHex obj == linkDigest do throw "proof declaration graph changed"
  let .value ⟨_, .con _ 0 [.lit (.str file), .lit (.str gitSha), _, m]⟩ := obj
    | throw "invalid proof declaration link"
  unless file == path && gitSha == sha do throw "wrong proof declaration source"
  let some raw := String.fromUTF8? bytes | throw "invalid proof module encoding"
  let text := raw.crlfToLf
  discard <| check snap (Hash.sha256HexBA text.toUTF8) m v
  let (v,_) ← unpackObservations v
  let .con _ 0 [_, _, _, .lit (.bool isModule), imports, _, _, _, _] := v | throw "missing proof header"
  let parsed := Lean.ParseImports.main text (Lean.ParseImports.whitespace text {})
  unless parsed.error?.isNone && parsed.isModule == isModule &&
      SourceSeq.pack (parsed.imports.map Header.importD) == imports do
    throw "reconstructed import modes differ from the checked module"

/-- A query must find the *same* proof and graph in this step's receipt.
Checking hashes of unrelated, individually valid objects is insufficient. -/
def verifyStep (snap : Snapshot) (path sha link k : String) (bytes : ByteArray) : Except String Unit := do
  let some (.value ⟨_, .con _ 0 [_, _, .lit (.str proof), .lit (.str graph), _]⟩) :=
      snap.get? (receiptKey path sha) | throw "missing proof source receipt"
  unless proof == k && graph == link do throw "proof receipt belongs to another compiler step"
  verifyWriter snap path sha bytes

/-- Attach the checked module to this source step, preserving the syntax
writer. The receipt owns a content-addressed module, so old revisions remain
queryable alongside new revisions of the same module. -/
def enrich (path sha digest : String) (m v : DataVal) (result : SourceElaboration) :
    Except String SourceElaboration := do
  let (.con schema _ _,obs) ← unpackObservations v | throw "invalid checked module"
  let mut snap := Snapshot.ofList result.objects
  let mut added := #[]
  for o in obs do
    let some s := o.decision | continue
    let some entries := s.program digest o.carrier o.method | throw "invalid decision layout"
    for (id,obj) in entries do
      if let some prev := snap.get? id then
        unless prev == obj do throw "conflicting decision program member"
      else
        snap := snap.insert id obj
        added := added.push (id,obj)
  let (mn, count, bodies, executed, complete) ← check snap digest m v
  let some (link, obj) := result.objects.find? (fun (id,_) => id.startsWith "lean.resolved:")
    | throw "missing compiler graph for checked module"
  let k := proofKey v
  let .con outer _ _ := v | throw "invalid checked module"
  let source := DataVal.con receiptTy 0 [strD path, strD sha, strD k, strD link, strD (Repo.contentHex obj)]
  let extra := if obs.isEmpty then [] else observationTypes (outer == operationsTy)
  let objects := result.objects ++ added.toList ++ types ++ extra ++ [(k, .value ⟨.adt outer [], v⟩),
    (receiptKey path sha, .value ⟨.adt receiptTy [], source⟩)]
  let reason := if count + bodies == 0 && complete then
      s!"{mn}: checked import order, visibility, meta and prelude modes. No local declarations"
    else if schema == derivedTy || schema == derivedFamilyTy then
      s!"{mn}: replayed {count} proofs and {bodies} kernel declarations including regenerated derived operations. Verified {executed} executable definitions. " ++
        if complete then "Every command covered" else "Incomplete behavioral or command coverage"
    else if schema == familyTy then
      s!"{mn}: replayed {count} proofs and {bodies} kernel declarations including generated family members. Verified {executed} executable definitions. Every command covered"
    else if schema == logicTy then
      s!"{mn}: kernel replayed {count} proofs and {bodies} logical declarations, including generated members. Every command covered"
    else if schema == proofOnlyTy then
      s!"{mn}: Lean kernel replayed {count} proofs and {bodies} private match auxiliaries. Every command covered"
    else if schema == matchedTy then
      s!"{mn}: kernel replayed {count} proofs. Verified {executed} functions including all uses of {bodies - executed} generated matchers. Every command covered"
    else
      s!"{mn}: Lean kernel replayed {count} proofs and {bodies} definition bodies. Noema agreed on {executed} definitions. " ++
      if complete then "Every declaration and command covered" else "Incomplete behavioral or command coverage"
  return {objects, level := if complete then .meaning else .semantics, reason}

/-- Numbered Lean kernel DAG records are separate from all source text.
Only materialize the requested page, even for a large proof. -/
private def termPage (data : ByteArray) (start : Nat) : Except String (List Noema.Json.J) := do
  let mut rows := #[]
  let mut lo := 0
  let mut index := 0
  for h : i in [:data.size] do
    if data[i] != 10 then continue
    if index >= start then
      let some line := String.fromUTF8? (data.extract lo i) | throw "invalid kernel record encoding"
      rows := rows.push (← Noema.Json.parse line)
      if rows.size == 64 then break
    lo := i + 1
    index := index + 1
  return rows.toList

/-- Query the checked import surface and theorem assumptions of a specific
ingest. The caller selects outputs from the root's validated step records. -/
def describe (v : DataVal) (p : Noema.Json.J) : Except String Noema.Json.J := do
  let (v,_) ← unpackObservations v
  let .con t 0 [.lit (.str mn), .lit (.str version), .lit (.str digest), .lit (.bool isModule),
                imports, thms, terms, _, .lit (.bool commands)] := v | throw "invalid checked proof object"
  let .con _ 0 [.lit (.int size), .lit (.bytes data)] := terms | throw "invalid kernel export"
  unless [moduleTy,proofOnlyTy,matchedTy,logicTy,familyTy,derivedTy,derivedFamilyTy].contains t && version == Lean.versionString do throw "invalid proof checker version"
  let some imps := (SourceSeq.unpack imports).bind (·.mapM Header.readImport)
    | throw "invalid checked imports"
  let some proofs := SourceSeq.unpack thms | throw "invalid theorem list"
  let name := Repo.param? p "name"
  let selected := Repo.param? p "module"
  let mut rows := #[]
  let mut bodies := #[]
  let mut logical := #[]
  let mut dataRows := #[]
  let mut dataCount := 0
  let mut dataHelpers := 0
  let checkedFamily := t == logicTy || t == familyTy || t == derivedFamilyTy
  let mut familyCount := 0
  let mut predicateCount := 0
  let mut helpers := 0
  let mut count := 0
  let mut agreements := 0
  for thm in proofs do
      let .con _ tag [.lit (.str n), .lit (.str statement), axioms, members] := thm | throw "invalid declaration"
      let some links := SourceSeq.unpack members | throw "invalid program members"
      if tag == 0 then count := count + 1
      if checkedFamily then
        if tag >= 3 && tag <= 5 then familyCount := familyCount + 1
        if tag >= 6 && tag <= 8 then dataCount := dataCount + 1
        if tag == 9 then dataHelpers := dataHelpers + 1
        if tag == 1 then predicateCount := predicateCount + 1
        if tag == 2 || tag == 12 || tag == 13 then helpers := helpers + 1
      if !links.isEmpty then agreements := agreements + 1
      unless selected.all (· == mn) && (selected.isSome || name.isSome) do continue
      unless name.all (· == n) do continue
      let some deps := SourceSeq.unpack axioms | throw "invalid theorem assumptions"
      let used ← deps.mapM fun dep => do
        let .lit (.str ax) := dep | throw "invalid axiom"
        return Noema.Json.J.str ax
      let fields := [("name", Noema.Json.J.str n), ("type", .str statement), ("axioms", .arr used)]
      if tag == 0 then rows := rows.push (Noema.Json.J.obj fields)
      else if checkedFamily && tag >= 3 && tag <= 8 then
        let k := if tag >= 6 then tag - 3 else tag
        let some label := logicKinds[k]? | throw "invalid family member"
        let owner := if k == 3 then n else n.toName.getPrefix.toString
        let row := Noema.Json.J.obj (("family", .str owner) :: ("kind", .str label) :: fields)
        if tag >= 6 then dataRows := dataRows.push row else logical := logical.push row
      else bodies := bodies.push (Noema.Json.J.obj (("executableAgreement", .bool (!links.isEmpty)) ::
        ("logicalPredicate", .bool (checkedFamily && tag == 1)) ::
        ("derivedOperation", .bool (tag == 14)) ::
        ("dataProjection", .str (if checkedFamily && tag == 10 then n.toName.getPrefix.toString else "")) ::
        ("dataAuxiliary", .bool (checkedFamily && tag == 9)) ::
        ("proofAuxiliary", .bool (t == proofOnlyTy || (checkedFamily && (tag == 2 || tag == 12 || tag == 13)))) ::
        ("inlinedMatcher", .bool (t == matchedTy && links.isEmpty)) :: fields))
  let mut records := []
  if let some (.num start) := p.get? "termsFrom" then
    if start < 0 then throw "negative kernel record index"
    unless selected.isSome do throw "select a module for kernel term records"
    if selected == some mn && start < size then records ← termPage data start.toNat
  return .obj [("module", .str mn), ("compiler", .str version), ("sourceLF", .str digest),
    ("termCount", .num size), ("terms", .arr records),
    ("isModule", .bool isModule), ("checked", .num count), ("matches", .arr rows.toList),
    ("checkedBodies", .num (proofs.length - count - familyCount - dataCount)), ("definitions", .arr bodies.toList),
    ("logicalPredicates", .num predicateCount), ("logicalFamilyMembers", .num familyCount),
    ("logicalDeclarations", .arr logical.toList),
    ("dataDeclarations", .arr dataRows.toList), ("dataFamilyMembers", .num dataCount),
    ("dataAuxiliaries", .num dataHelpers),
    ("proofAuxiliaries", .num (if t == proofOnlyTy then proofs.length - count else helpers)),
    ("inlinedMatchers", .num (if t == matchedTy then proofs.length - count - agreements else 0)),
    ("agreements", .num agreements), ("commandsCovered", .bool commands),
    ("imports", .arr (imps.map fun i => .obj [("module", .str i.module.toString),
      ("all", .bool i.importAll), ("exported", .bool i.isExported), ("meta", .bool i.isMeta)]))]

end LeanElab.Proof
