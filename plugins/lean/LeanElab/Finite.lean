import LeanElab.BoundedEval
import Noema.Ingest.CallSemantics
import LeanElab.Index
import LeanElab.Symbolic
import LeanElab.Enumerated
import LeanElab.Structural
import Noema.Graph.DataEval

/-! Executable results are scoped to a source module. The Noema program and
the complete table of calls are persisted together. Recheck the program and
evaluate it on readback, independently of the compiler process. -/
namespace LeanElab.Finite
open Noema Noema.Layer1
open Noema.Json (J)

def callTy := "lean.checked.ScalarCall"
def tableTy := "lean.checked.ScalarDefinition"
def symbolicTy := "lean.checked.ScalarBody"
def projectionTy := "lean.checked.ParametricProjection"
def dataTy := "lean.checked.ClosedData"
def types : List (ObjId × SemObject) :=
  Enumerated.types ++ Structural.types ++
  [(callTy,.type ⟨0,[⟨"Call",[SourceSeq.ty .str,.str]⟩]⟩),
   (projectionTy,.type ⟨0,[⟨"Projection",[.str,.str,.str,SourceSeq.ty .str]⟩]⟩),
   (dataTy,.type ⟨0,[⟨"Result",[.str,.str,.str,.bytes]⟩]⟩),
   (symbolicTy,.type ⟨0,[⟨"Body",[.str,.str,SourceSeq.ty .str,.str]⟩]⟩),
   (tableTy,.type ⟨0,[⟨"Definition",[.str,.str,SourceSeq.ty .str,SourceSeq.ty (.adt callTy [])]⟩]⟩)]

/-- A compact domain descriptor determines every input, including the
singleton domain of a closed value. Do not sample larger domains. -/
def inputs (domains : List String) : Except String (List (List Lit)) := do
  let mut cases := [[]]
  for d in domains.reverse do
    let values ← match d with
    | "Bool" => pure [Lit.bool false,.bool true]
    | "Unit" => pure [Lit.unit]
    | _ => throw "unknown finite input domain"
    cases := values.flatMap fun v => cases.map (v :: ·)
    if cases.length > 64 then throw "scalar input limit exceeded"
  return cases

private def strings (v : DataVal) : Except String (List String) := do
  let some fields := SourceSeq.unpack v | throw "invalid scalar sequence"
  fields.mapM fun f => do
    let .lit (.str s) := f | throw "invalid scalar field"
    return s

def projectionCarriers := ["Nat","Int","String","Bool","UInt8"]

/-- The source carriers remain explicit because Nat and Int lower to the same Ty.
Parameter i is encoded by "$i" in declaration order. -/
structure Projection where
  ctor : String
  params : Nat
  names : List String
  fields : List String
  deriving BEq

def Projection.table (p : Projection) (name id : String) : DataVal :=
  .con projectionTy 0 [strD name,strD id,strD p.ctor,SourceSeq.pack
    ((toString p.params :: (p.names ++ p.fields)).map strD).toArray]

private def projectionType (params : Nat) (s : String) : Option Ty := do
  if projectionCarriers.contains s then return (← Symbolic.carrier s).2
  let i ← (s.drop 1).toString.toNat?
  guard (s == "$" ++ toString i && i < params)
  return .tvar i

def Projection.objects (p : Projection) (name id : String) : Option (List (ObjId × SemObject)) := do
  let owner := name.toName.getPrefix
  let n := p.names.length
  guard (p.params > 0 && p.params <= 32 && n <= 64 && n == p.fields.length &&
    !owner.isAnonymous && id.endsWith ("." ++ name) && p.ctor.toName.getPrefix == owner &&
    p.names.all (fun x => x.toName.getPrefix == owner && x.toName.toString == x) &&
    p.names.eraseDups.length == n)
  let idx ← p.names.idxOf? name
  let fields ← p.fields.mapM (projectionType p.params)
  let result ← fields[idx]?
  let t := (id.dropEnd name.length).toString ++ owner.toString
  let dom := Ty.adt t ((List.range p.params).map Ty.tvar)
  return [(t,.type ⟨p.params,[⟨p.ctor,fields⟩]⟩),
    (id,.defn ⟨p.params,.arrow dom [] result,
      .fn dom [] result (.case (.var 0) [.var (n - 1 - idx)])⟩)]

def readProjection (snap : Snapshot) (table : DataVal) : Except String Projection := do
  let .con t 0 [.lit (.str name),.lit (.str id),.lit (.str ctor),sig] := table
    | throw "invalid projection"
  let arity :: tail ← strings sig | throw "missing parameter count"
  let some params := arity.toNat? | throw "invalid parameter count"
  let n := tail.length / 2
  let p : Projection := ⟨ctor, params, tail.take n, tail.drop n⟩
  let some objects := p.objects name id | throw "invalid projection layout"
  unless t == projectionTy && arity == toString params &&
      objects.all (fun (k,v) => snap.get? k == some v) do throw "projection changed"
  return p

/-- The worker and readback use the same bounded, typed grammar, including
the actual linked definitions reached by a fully applied scalar call. -/
def reflectBody := Symbolic.reflectBody

/-- The singleton input domain of a closed definition. Require a completely
first-order result, checked against the actual Noema type of the definition. -/
def dataResult (snap : Snapshot) (id : String) : Option DataVal := do
  let some (.defn d) := snap.get? id | none
  guard (d.params == 0 && (d.ty matches .adt ..))
  let prog := snap.toProgram
  let some v := BoundedEval.run prog (Config.start (.ref id [])) | none
  let data ← DataVal.ofValue? v
  guard (DataVal.check prog d.ty data)
  return data

def replay (snap : Snapshot) (value : DataVal) : Except String J := do
  let .con ty 0 [.lit (.str name),.lit (.str id),dom,checks] := value | throw "invalid scalar table"
  if ty == Enumerated.tableTy then return ← Enumerated.replay snap value
  if Structural.isTable ty then return ← Structural.replay snap value
  if ty == projectionTy then
    let shape ← readProjection snap value
    return .obj [("name",.str name),("id",.str id),("agreement",.str "parametricProjection"),
      ("parameters",.num shape.params),("fields",.arr (shape.fields.map J.str)),("calls",.arr [])]
  if ty == dataTy then
    let .lit (.str digest) := dom | throw "missing closed program digest"
    let .lit (.bytes expected) := checks | throw "invalid closed data result"
    let some (.defn d) := snap.get? id | throw "missing closed definition"
    let some actual := dataResult snap id | throw "closed definition did not return typed data"
    unless (Hash.contentIdOfBA (.defn d)).hex == digest && Fast.encodeDataBA actual == expected do
      throw "closed definition or its evaluated data changed"
    return .obj [("name",.str name),("id",.str id),("agreement",.str "closedKernelDefEq"),
      ("returns",Api.encTy d.ty),("calls",.arr [.obj [("args",.arr []),("result",Api.encValue actual.toValue)]])]
  if ty == symbolicTy then
    let result :: domains ← strings dom | throw "missing symbolic signature"
    let some (.defn d) := snap.get? id | throw "missing symbolic definition"
    let .lit (.str digest) := checks | throw "missing symbolic digest"
    unless (Hash.contentIdOfBA (.defn d)).hex == digest && (reflectBody d domains result snap).isSome do
      throw "symbolic lowering differs from checked body"
    return .obj <| [("name",.str name),("id",.str id),("calls",.arr []),
      ("domains", .arr (domains.map J.str)), ("returns", .str result), ("agreement",.str "kernelDefEq")] ++
      (if Symbolic.needsSpecialization d domains result snap then [("specialized",.bool true)] else [])
  unless ty == tableTy do throw "unknown agreement type"
  let cases ← inputs (← strings dom)
  let some rows := SourceSeq.unpack checks | throw "invalid scalar calls"
  unless cases.length == rows.length do throw "incomplete scalar calls"
  let prog := snap.toProgram
  let mut checked := #[]
  for args in cases, row in rows do
    let .con _ 0 [xs,.lit (.str expected)] := row | throw "invalid scalar call"
    let lits := args.map Api.encLit
    unless (← strings xs) == lits.map J.render do throw "scalar input changed"
    let call := args.foldl (fun f a => Expr.app f (.lit a)) (.ref id [])
    let some (.lit result) := BoundedEval.run prog (Config.start call)
      | throw s!"failed to evaluate {name}"
    unless (Api.encLit result).render == expected do throw s!"scalar agreement changed for {name}"
    checked := checked.push (J.obj [("args",.arr lits),("result",Api.encLit result)])
  return .obj [("name",.str name),("id",.str id),("calls",.arr checked.toList),("agreement",.str "exhaustive")]

def tableKey (table : DataVal) := "lean.calls:" ++ Hash.sha256HexBA (Fast.encodeDataBA table)

/-- Nat and Int share an integer representation. For structural carriers
whose fields have been erased, only accept the common nonnegative subset.
This restriction applies to a user-provided argument, never to a result. -/
private def commonInput : Nat → DataVal → Bool
  | 0,_ => false
  | _+1,.lit (.int n) => n >= 0
  | _+1,.lit _ => true
  | depth+1,.con _ _ xs => xs.all (commonInput depth)

private def invokeProjection (snap : Snapshot) (table : DataVal) (args : List J)
    (typeArgs : Option (List J)) : Except String J := do
  let p ← readProjection snap table
  let .con _ _ [.lit (.str name),.lit (.str id),_,_] := table | throw "invalid projection"
  let some inputs := typeArgs | throw "missing typeArguments"
  unless inputs.length == p.params do throw "wrong number of type arguments"
  let carriers ← inputs.mapM fun j => do
    let .str s := j | throw "expected a scalar type name"
    unless projectionCarriers.contains s do throw "unsupported projection carrier"
    let some (_,ty) := Symbolic.carrier s | throw "unknown type argument"
    return (s,ty)
  let ts := carriers.map Prod.snd
  let some (.defn d) := snap.get? id | throw "missing projection"
  let .arrow dom [] result := Ty.subst ts d.ty | throw "invalid projection type"
  let [arg] := args | throw "expected a single record"
  let v ← Api.decValue 128 arg
  let some data@(.con _ 0 fields) := DataVal.ofValue? v | throw "expected record data"
  let prog := snap.toProgram
  unless DataVal.check prog dom data && fields.length == p.fields.length do throw "mistyped record"
  for f in p.fields, x in fields do
    let actual ← if f.startsWith "$" then do
      let some i := (f.drop 1).toString.toNat? | throw "missing parameter"
      let some (s,_) := carriers[i]? | throw "missing type argument"
      pure s
    else pure f
    if actual == "Nat" && !commonInput 1 x then throw "negative natural field"
  let some out := BoundedEval.run prog (.eval (.ref id ts) [] [.appArg [v] (.var 0)])
    | throw "projection exceeded execution bound"
  let some value := DataVal.ofValue? out | throw "non-data projection result"
  let some expected := fields[p.names.idxOf name]? | throw "missing projected field"
  unless DataVal.check prog result value && Fast.encodeDataBA value == Fast.encodeDataBA expected do
    throw "projection result mismatch"
  return .obj [("args",.arr args),("typeArguments",.arr inputs),("result",Api.encValue out)]

/-- The exact invocation selected by the table and checked argument decoder.
The order here is the order supplied to the CEK application frames. -/
structure MonoCall where
  key : String
  inputs : List Value
  result : Ty
  layout : Option Structural.Layout

/-- Only definitions and layouts in this source step are visible to the
catalog evaluator. Both receipt verification and invocation start at step. -/
def programOfStep (step : Snapshot) : Snapshot :=
  Snapshot.ofList (step.entries.filter fun (_, obj) => match obj with
    | .defn _ | .type _ => true
    | _ => false)

private def prepareMono (snap : Snapshot) (id : String) (args : List J)
    (domains : List String) (layout : Option Structural.Layout) : Except String MonoCall := do
  let some (.defn d) := snap.get? id | throw "missing executable body"
  unless d.params == 0 && args.length <= 12 do throw "expected a monomorphic first-order call"
  let prog := snap.toProgram
  let mut ty := d.ty
  let mut inputs := #[]
  for arg in args, i in [:args.length] do
    let .arrow dom [] rest := ty | throw "unexpected argument or effect"
    let value ← Api.decValue 128 arg
    if let some g := layout then
      unless g.validValue prog (i+1) dom value do throw s!"invalid structural argument {i}"
    else
      let some data := DataVal.ofValue? value | throw "expected a first-order argument"
      unless DataVal.check prog dom data do throw s!"mistyped argument {i}"
      if domains[i]? != some "Int" && !commonInput 128 data then
        throw s!"argument {i} could be outside the Lean natural number domain"
    inputs := inputs.push value
    ty := rest
  if ty matches .arrow .. then throw "missing argument"
  return ⟨id, inputs.toList, ty, layout⟩

def MonoCall.checkResult (call : MonoCall) (prog : Program) (result : Value) :
    Except String Unit := do
  if let some g := call.layout then
    unless g.validValue prog 0 call.result result do throw "invalid structural result"
  else
    let some out := DataVal.ofValue? result | throw "expected a data result"
    unless DataVal.check prog call.result out do throw "ill-typed checked result"

private def MonoCall.execute (call : MonoCall) (prog : Program) (args : List J) :
    Except String J := do
  let some result := BoundedEval.run prog (Ingest.callConfig call.key call.inputs)
    | throw "checked call exceeded the execution bound"
  call.checkResult prog result
  return .obj [("args",.arr args),("result",Api.encValue result)]

/-- Shared execution for checked definitions and separately bound observations. -/
def invokeMono (snap : Snapshot) (id : String) (args : List J)
    (domains : List String) (layout : Option Structural.Layout) : Except String J := do
  (← prepareMono snap id args domains layout).execute snap.toProgram args

/-- A projection has a separate type-argument convention and is deliberately
outside the monomorphic application theorem. -/
def prepare (snap : Snapshot) (table : DataVal) (args : List J)
    (typeArgs : Option (List J) := none) : Except String (Option MonoCall) := do
  let .con tag 0 [_,.lit (.str id),signature,_] := table | throw "invalid checked definition"
  if tag == projectionTy then return none
  if typeArgs.isSome then throw "unexpected type arguments"
  let domains ← if tag == symbolicTy then pure (← strings signature).tail else pure []
  let layout ← if tag == Structural.tableTy then do
    let some (.defn d) := snap.get? id | throw "missing executable body"
    let some g := Structural.Layout.forCall signature snap.toProgram d.ty args.length
      | throw "invalid structural call signature"
    pure (some g)
  else pure none
  return some (← prepareMono snap id args domains layout)

/-- Exact symbolic table for one natural argument and a natural result.
The two occurrences are the return carrier and the sole argument carrier. -/
def natTable (name id digest : String) : DataVal :=
  .con symbolicTy 0 [.lit (.str name), .lit (.str id),
    .con SourceSeq.id 2 [.con SourceSeq.id 1 [.lit (.str "Nat")],
      .con SourceSeq.id 1 [.lit (.str "Nat")]], .lit (.str digest)]

/-- Preparation is total on encoded naturals. This statement assumes only
the executable lookup, with no hypothesis about decoding or evaluation. -/
theorem prepare_nat {snap : Snapshot} {id : String} {body : Expr}
    (found : snap.get? id = some (.defn ⟨0, .arrow .int [] .int, body⟩))
    (name digest : String) (x : Nat) :
    prepare snap (natTable name id digest) [Api.encValue (.lit (.int (.ofNat x)))] =
      .ok (some ⟨id, [.lit (.int (.ofNat x))], .int, none⟩) := by
  change (do
    let c ← prepareMono snap id [Api.encValue (.lit (.int (.ofNat x)))] ["Nat"] none
    pure (some c)) = _
  unfold prepareMono
  rw [found]
  rfl

/-- The symbolic signature stores the result before both ordered inputs.
Use the same balanced sequence layout as the compiler's three-element pack. -/
def binaryNatTable (name id digest : String) : DataVal :=
  .con symbolicTy 0 [.lit (.str name), .lit (.str id),
    .con SourceSeq.id 2 [.con SourceSeq.id 1 [.lit (.str "Nat")],
      .con SourceSeq.id 2 [.con SourceSeq.id 1 [.lit (.str "Nat")],
        .con SourceSeq.id 1 [.lit (.str "Nat")]]], .lit (.str digest)]

theorem binaryNatTable_eq_pack (name id digest : String) : binaryNatTable name id digest =
    .con symbolicTy 0 [.lit (.str name), .lit (.str id), SourceSeq.pack
      #[.lit (.str "Nat"), .lit (.str "Nat"), .lit (.str "Nat")], .lit (.str digest)] := by cbv

/-- Both arguments are decoded, validated and passed in source order.
The call is fully applied even when the two values happen to be equal. -/
theorem prepare_binaryNat {snap : Snapshot} {id : String} {body : Expr}
    (found : snap.get? id = some (.defn ⟨0, .arrow .int [] (.arrow .int [] .int), body⟩))
    (name digest : String) (x y : Nat) :
    prepare snap (binaryNatTable name id digest)
      [Api.encValue (.lit (.int (.ofNat x))), Api.encValue (.lit (.int (.ofNat y)))] =
      .ok (some ⟨id, [.lit (.int (.ofNat x)), .lit (.int (.ofNat y))], .int, none⟩) := by
  change (do
    let c ← prepareMono snap id
      [Api.encValue (.lit (.int (.ofNat x))), Api.encValue (.lit (.int (.ofNat y)))] ["Nat", "Nat"] none
    pure (some c)) = _
  unfold prepareMono
  rw [found]
  rfl

/-- Run the stored program after its kernel receipt and agreement have
been replayed. The caller cannot supply a body, an untyped closure, a
foreign constructor or a partial application. -/
def invoke (snap : Snapshot) (table : DataVal) (args : List J)
    (typeArgs : Option (List J) := none) : Except String J := do
  match ← prepare snap table args typeArgs with
  | none => invokeProjection snap table args typeArgs
  | some call => call.execute snap.toProgram args

/-- A prepared call must run. It can refuse only at the evaluator limit or
the final validation of the specified result. -/
theorem invoke_exact {snap : Snapshot} {table : DataVal} {args : List J}
    {call : MonoCall} {out : Value}
    (prepared : prepare snap table args = .ok (some call))
    (unique : ∀ v, BoundedEval.run snap.toProgram (Ingest.callConfig call.key call.inputs) =
      some v → v = out) :
    invoke snap table args =
      match BoundedEval.run snap.toProgram (Ingest.callConfig call.key call.inputs) with
      | none => .error "checked call exceeded the execution bound"
      | some _ => do
        call.checkResult snap.toProgram out
        return .obj [("args", .arr args), ("result", Api.encValue out)] := by
  unfold invoke
  rw [prepared]
  change call.execute snap.toProgram args = _
  unfold MonoCall.execute
  cases h : BoundedEval.run snap.toProgram (Ingest.callConfig call.key call.inputs) with
  | none => rfl
  | some v => rw [unique v h]

/-- Refusal is allowed. An accepted monomorphic invocation reports exactly
the encoded reference-machine result of the decoded, ordered call. -/
theorem invoke_sound {snap : Snapshot} {table : DataVal} {args : List J}
    {call : MonoCall} {reply : J}
    (prepared : prepare snap table args = .ok (some call))
    (accepted : invoke snap table args = .ok reply) :
    ∃ v, reply = .obj [("args", .arr args), ("result", Api.encValue v)] ∧
      ∃ n, (Noema.run snap.toProgram n (Ingest.callConfig call.key call.inputs)).1 = .value v := by
  unfold invoke at accepted
  rw [prepared] at accepted
  change call.execute snap.toProgram args = .ok reply at accepted
  unfold MonoCall.execute at accepted
  split at accepted
  · next result found =>
    cases h : call.checkResult snap.toProgram result with
    | error _ => rw [h] at accepted; contradiction
    | ok _ =>
      rw [h] at accepted
      exact ⟨result, (Except.ok.inj accepted).symm, BoundedEval.run_sound found⟩
  · contradiction

def tableObject (v : DataVal) : SemObject :=
  let ty := match v with | .con t _ _ => t | _ => tableTy
  .value ⟨.adt ty [],v⟩

def program (row : DataVal) : Except String (DataVal × List (ObjId × SemObject)) := do
  let .con "Program" 0 [table,objs] := row | throw "invalid scalar program"
  let some items := SourceSeq.unpack objs | throw "invalid scalar objects"
  let objects ← items.mapM fun item => do
    let .con "Object" 0 [.lit (.str id),.lit (.bytes b)] := item | throw "invalid scalar definition"
    let some o := Fast.decodeCanonicalBA b | throw "noncanonical scalar object"
    return (id,o)
  return (table,objects)

def unpack (data : DataVal) : Except String (List (ObjId × SemObject)) := do
  let some rows := SourceSeq.unpack data | throw "invalid executable manifest"
  let mut seen : Std.HashMap ObjId SemObject := {}
  let mut out := #[]
  for row in rows do
    let (table,objects) ← program row
    let snap := Snapshot.ofList objects
    if let .error _ := Check.checkSnapshot snap then throw "invalid executable translation"
    discard <| replay snap table
    let key := tableKey table
    -- Multiple checked definitions can share imported values and types.
    -- Conflicting translations of the same member invalidate the module.
    for (id,obj) in objects do
      if let some prev := seen[id]? then
        unless Fast.encObjectBA prev == Fast.encObjectBA obj do throw "conflicting executable members"
      else
        seen := seen.insert id obj
        out := out.push (id,obj)
    out := out.push (key,tableObject table)
  return if out.isEmpty then [] else types ++ out.toList

end LeanElab.Finite
