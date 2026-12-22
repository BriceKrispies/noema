import TypeScriptPlugin.JsHeap
import Noema.Core.Machine

/-!
# Operations over live JavaScript references

Callable acquisition precedes argument evaluation. The resolved value and
its receiver are passed separately to the invocation machinery. Every
coercion can re-enter program code or throw. Both numeric and string
conversion use the same execution path, including symbols returned by
accessors or methods.
-/
namespace TypeScriptPlugin.JsRealmDispatch
open Noema TypeScriptPlugin.JsLib TypeScriptPlugin.JsBuild TypeScriptPlugin.JsLibStd
open TypeScriptPlugin.JsHeap

/-- At the identity guard, the machine has already evaluated the
receiver, property and arguments. The selected arm starts with their
exact environment and continuation, even when execution subsequently
throws, makes an external request, fails or runs out of fuel. This proves
branch selection, not the implementation of any ECMAScript intrinsic. -/
theorem capturedGuard (P : Program) (fuel : Nat) (env : List Value) (k : List Frame)
    (selected : Bool) (special general : Expr) :
    (Noema.run P (fuel+1) (.ret (.lit (.bool selected)) (.iteBranch env special general :: k))).1 =
    (Noema.run P fuel (.eval (if selected then special else general) env k)).1 := by
  cases selected <;> rfl

def step (action : B) (next : B → B → B) : B :=
  resCase action fun v h => iteB (call1 "js.lib.isThrown" v) (resB v h) (next v h)

/-- This is the continuation emitted by step, using the two fields
of the actual js.Res. The second field is the post-operation heap. -/
def stepBody (next : B → B → B) (d : Nat) : Expr :=
  let v := vB d
  let h := vB (d + 1)
  iteB (call1 "js.lib.isThrown" v) (resB v h) (next v h) (d + 2)

/-- Sequencing starts by evaluating the action once. Neither branch
is evaluated before the action has produced its completion and heap. -/
theorem stepStartsWithAction (P : Program) (action : B) (next : B → B → B)
    (d fuel : Nat) (env : List Value) (k : List Frame) :
    (Noema.run P (fuel+1) (.eval (step action next d) env k)).1 =
    (Noema.run P fuel (.eval (action d) env (.caseAlts env [stepBody next d] :: k))).1 := by
  rfl

/-- On return from the action the completion test and both branches
share its exact value and post-heap, with the caller's continuation.
This also covers exhaustion or requests at the next machine step. -/
theorem stepBindsResult (P : Program) (next : B → B → B) (d fuel : Nat)
    (env : List Value) (k : List Frame) (v h : Value) :
    (Noema.run P (fuel+1) (.ret (.con resId 0 [v, h]) (.caseAlts env [stepBody next d] :: k))).1 =
    (Noema.run P fuel (.eval (stepBody next d) (h :: v :: env) k)).1 := by
  rfl

def typeError (text : String) (h : B) :=
  call2 "js.heap.materializeError" (throwVB (errVB (strLit "TypeError") (strLit text))) h
def tag (v : B) (n : Int) := ieq (call1 "js.lib.tag" v) (il n)
def refIndex (v : B) := refCase v id (il (-1))
def isRef (v : B) (n : Int) := ieq (refIndex v) (il n)
/-- SpeciesConstructor validates eligibility before later argument effects.
An unavailable implementation is still eligible. Null and undefined
select the intrinsic of this realm independently of mutable globals. -/
def selectSpecies (species : B) (intrinsic : Int) (h : B) (k : B → B) : B :=
  letB (iteB (call1 "js.lib.isNullish" species) (refVB (il intrinsic)) species) fun ctor =>
    iteB (JsHeap.isConstructor ctor h) (k ctor)
      (typeError "object.constructor[Symbol.species] is not a constructor" h)

/-- The Symbol constructor has [[Construct]] but throws when NewTarget
is supplied (ECMA-262 20.4.1). Run this body only at Construct, after
any intervening observable operations such as RegExp flags coercion. -/
def constructBody (ctor h other : B) : B :=
  iteB (isRef ctor symbolFnIndex) (typeError "Symbol is not a constructor" h) other

def intV (i : B) := numVB (fofIntB i)
def read (obj key h : B) := call3 "js.realm.getMethodValue" obj key h
def invoke (fn recv args h : B) := call4 "js.heap.invoke" fn recv args h
def callable (v h : B) : B := JsHeap.isCallable v h

private def lookupDef : DefDecl :=
  defN [vTy, .bytes, heapTy] resTy (args3 fun recv key h =>
    let get (id : B) := callN "js.heap.get" [id, key, recv, refB "js.heap.invoke", h]
    iteB (tag recv 4) (get (il stringProtoIndex))
      (iteB (tag recv 13) (get (refIndex recv)) (failB resTy "js.refused.lookup-receiver")))

def symbolPrimitive (v h : B) :=
  band (tag v 13) (ieq (classOf (objAt (refIndex v) h)) (il 5))
def primitive (v h : B) :=
  bor (bor (ile (call1 "js.lib.tag" v) (il 4)) (tag v 14)) (symbolPrimitive v h)
def toText (v h : B) := call2 "js.realm.toText" v h

/-- OrdinaryToPrimitive. Both hints use the same ordered lookups,
observed invocations and exception propagation. Missing inherited
Object.prototype functions remain capability refusals in heap.get. -/
private def ordinaryPrimitiveDef : DefDecl :=
  def4 vTy .bool .bool heapTy resTy fun v stringHint first h =>
    let key := iteB (primB .boolEq [stringHint, first]) (strLit "toString") (strLit "valueOf")
    step (read v key h) fun f h1 =>
      let fallback (h2 : B) := iteB first (call4 "js.realm.ordinaryPrimitive" v stringHint bFalse h2)
        (typeError "Cannot convert object to primitive value" h2)
      iteB (callable f h1)
        (step (invoke f v (packArgs []) h1) fun answer h2 =>
          iteB (primitive answer h2) (resB answer h2) (fallback h2))
        (fallback h1)

private def primitiveDef (defaultHint := false) : DefDecl :=
  def3 vTy .bool heapTy resTy fun v stringHint h =>
    iteB (primitive v h) (resB v h) <|
    iteB (bnot (tag v 13)) (failB resTy "js.refused.coercion-receiver") <|
    step (read v (wkBytes "toPrimitive") h) fun f h1 =>
      iteB (call1 "js.lib.isNullish" f) (call4 "js.realm.ordinaryPrimitive" v stringHint bTrue h1) <|
      let hint := strVB (if defaultHint then strLit "default" else iteB stringHint (strLit "string") (strLit "number"))
      iteB (callable f h1)
        (step (invoke f v (packArgs [hint]) h1) fun answer h2 =>
          iteB (primitive answer h2) (resB answer h2)
            (typeError "Cannot convert object to primitive value" h2))
        (failB resTy "js.refused.to-primitive-method")

/-- Addition evaluates both operands before either conversion. The default
hint is observable and differs from both property-key and numeric coercion. -/
private def plusDef : DefDecl :=
  def3 vTy vTy heapTy resTy fun a b h =>
    step (call3 "js.realm.toDefault" a bFalse h) fun x h1 =>
    step (call3 "js.realm.toDefault" b bFalse h1) fun y h2 =>
      let concat := bor (tag x 4) (tag y 4)
      iteB (bor (symbolPrimitive x h2) (symbolPrimitive y h2))
        (iteB concat (typeError "Cannot convert a Symbol value to a string" h2)
          (typeError "Cannot convert a Symbol value to a number" h2)) <|
      iteB (band (bnot concat) (bnot (primB .boolEq [tag x 14, tag y 14])))
        (typeError "Cannot mix BigInt and other types, use explicit conversions" h2)
        (resB (call2 "js.lib.plusV" x y) h2)

/-- String() distinguishes omitted and explicit undefined. Only a direct
symbol argument uses SymbolDescriptiveString, not one returned by a hook. -/
private def stringCallDef : DefDecl :=
  def2 vTy heapTy resTy fun args h =>
    valueCase args [(5, 1, fun xs =>
      iteB (ieq (arrLenB vTy (fst xs)) (il 0)) (resB (strVB (strLit "")) h) <|
      letB (call2 "js.lib.idxGet" args (intV (il 0))) fun v =>
      iteB (bor (ile (call1 "js.lib.tag" v) (il 4)) (tag v 14))
        (resB (strVB (call1 "js.lib.toStr" v)) h) <|
      iteB (symbolPrimitive v h)
        (step (call2 "js.realm.description" v h) fun desc h1 =>
          let body := iteB (tag desc 0) (strLit "") (call1 "js.lib.toStr" desc)
          resB (strVB (bcat (strLit "Symbol(") (bcat body (strLit ")")))) h1)
        (toText v h))] (failB resTy "js.refused.internal-argument-list")

private def toTextDef : DefDecl :=
  def2 vTy heapTy resTy fun v h =>
    step (call3 "js.realm.toPrimitive" v bTrue h) fun p h1 =>
      iteB (symbolPrimitive p h1) (typeError "Cannot convert a Symbol value to a string" h1)
        (resB (strVB (call1 "js.lib.toStr" p)) h1)

/-- Numeric-hint ToPrimitive includes a catchable TypeError for
BigInt and Symbol. Conversion runs once, before the caller observes the
number or applies its operation-specific bounds. -/
private def numberDef : DefDecl :=
  def2 vTy heapTy resTy fun v h =>
    step (call3 "js.realm.toPrimitive" v bFalse h) fun p h1 =>
    iteB (symbolPrimitive p h1) (typeError "Cannot convert a Symbol value to a number" h1) <|
    iteB (tag p 14) (typeError "Cannot convert a BigInt value to a number" h1) <|
    resB (numVB (call1 "js.lib.toNumber" p)) h1

/-- The argument list already exists. Convert each element even after a
NaN, stopping only on an abrupt completion. The pure folds implement the
signed-zero choice. Their result is not exposed between conversions. -/
private def extremaDef (maximum : Bool) : DefDecl :=
  let self := if maximum then "js.realm.max" else "js.realm.min"
  defN [.array vTy, .int, .f64, heapTy] resTy (args4 fun items i acc h =>
    iteB (ile (arrLenB vTy items) i) (resB (numVB acc) h) <|
    step (call2 "js.realm.toNumber" (arrGetB vTy items i) h) fun n h1 =>
      let next := call2 (if maximum then "js.lib.max" else "js.lib.min") acc (call1 "js.lib.toNumber" n)
      call4 self items (iadd i (il 1)) next h1)

def mathCall (name : String) (pack h : B) : B :=
  if name == "max" || name == "min" then
    call4 ("js.realm." ++ name) (call1 "js.lib.arrElems" pack) (il 0)
      (if name == "max" then fl 0xFFF0000000000000 else fl 0x7FF0000000000000) h
  else
    step (call2 "js.realm.toNumber" (call2 "js.lib.idxGet" pack (intV (il 0))) h) fun n h1 =>
      let x := call1 "js.lib.toNumber" n
      let answer := if name == "abs" then primB (.fUn .abs .f64) [x]
        else if name == "sqrt" then primB (.fUn .sqrt .f64) [x] else call1 ("js.lib." ++ name) x
      resB (numVB answer) h1

private def lengthDef : DefDecl :=
  def2 vTy heapTy resTy fun v h =>
    step (call2 "js.realm.toNumber" v h) fun p h1 =>
    letB (call1 "js.lib.toNumber" p) fun n =>
      let len := iteB (fcmpB .lt fZeroB n)
        (iteB (fcmpB .lt n fTwo53) (ftoIntB (call1 "js.lib.floor" n)) (il 9007199254740991)) (il 0)
      resB (intV len) h1

private def uint32Def : DefDecl :=
  def2 vTy heapTy resTy fun v h =>
    step (call2 "js.realm.toNumber" v h) fun p h1 =>
    resB (intV (JsBitwise.toU32Int (call1 "js.lib.toNumber" p))) h1

def withLength (v h : B) (next : B → B → B) :=
  step (call2 "js.realm.toLength" v h) fun len h1 =>
    letB (ftoIntB (call1 "js.lib.toNumber" len)) fun n => next n h1

/-- EnumerableOwnProperties for values. Snapshot the keys once, then
check each current descriptor before reading the property. A getter can
delete or hide a later key, change its value, or throw. -/
private def enumerableValuesDef : DefDecl :=
  defN [vTy, .array vTy, .int, .array vTy, heapTy] resTy (args5 fun obj keys i acc h =>
    let next (out heap : B) := callN "js.realm.enumerableValues" [obj, keys, iadd i (il 1), out, heap]
    iteB (ile (arrLenB vTy keys) i) (call2 "js.heap.arrayFrom" acc h) <|
    valueCase (arrGetB vTy keys i) [
      (4, 1, fun fields =>
        let key := fst fields
        letB (call3 "js.heap.getOwn" (refIndex obj) key h) fun pd =>
          iteB (pdField pd 9)
            (step (read obj key h) fun v h1 => next (arrPushB vTy acc v) h1)
            (next acc h)),
      (13, 1, fun _ => next acc h)]
      (failB resTy "js.refused.internal-key"))

private def stringValuesDef : DefDecl :=
  def4 .bytes .int (.array vTy) heapTy resTy fun s i acc h =>
    iteB (ile (ulen s) i) (call2 "js.heap.arrayFrom" acc h)
      (call4 "js.realm.stringValues" s (iadd i (il 1)) (arrPushB vTy acc (strVB (usub s i (il 1)))) h)

private def objectValuesDef : DefDecl :=
  def2 vTy heapTy resTy fun v h =>
    iteB (call1 "js.lib.isNullish" v) (typeError "Cannot convert undefined or null to object" h) <|
    iteB (tag v 4) (call4 "js.realm.stringValues" (call1 "js.lib.unStr" v) (il 0) (arrEmptyB vTy) h) <|
    iteB (primitive v h) (call1 "js.heap.newArray" h) <|
    step (call2 "js.heap.promoteDeep" v h) fun obj h1 =>
      refCase obj (fun id =>
        valueCase (call2 "js.heap.ownKeys" id h1)
          [(5, 1, fun fields => callN "js.realm.enumerableValues" [obj, fst fields, il 0, arrEmptyB vTy, h1])]
          (failB resTy "js.refused.internal-keys"))
        (failB resTy "js.refused.object-values-receiver")

/-- ArraySpeciesCreate. The length and the point at which this call is
made are supplied by the calling algorithm. The constructor and species
getters see the live heap, even when the result uses the default Array.
A selected foreign constructor remains an explicit capability boundary. -/
private def arraySpeciesDef : DefDecl :=
  def3 vTy .int heapTy resTy fun src len h =>
    let fresh (heap : B) :=
      iteB (ilt (il 4294967295) len)
        (call2 "js.heap.materializeError" (throwVB (errVB (strLit "RangeError") (strLit "Invalid array length"))) heap)
        (call2 "js.heap.alloc" (objB (il 1) (refVB (il arrayProtoIndex)) bTrue
          (arrPushB slotTy emptySlots (lengthSlot (fofIntB len)))) heap)
    let invalid (heap : B) := typeError "object.constructor[Symbol.species] is not a constructor" heap
    let create (species heap : B) :=
      selectSpecies species arrayCtorIndex heap fun ctor =>
      iteB (isRef ctor arrayCtorIndex) (fresh heap)
        (call4 "js.heap.construct" ctor (packArgs [intV len]) ctor heap)
    iteB (bnot (call3 "js.heap.arrayTest" src bFalse h)) (fresh h) <|
    step (read src (strLit "constructor") h) fun ctor h1 =>
      iteB (tag ctor 0) (fresh h1) <|
      iteB (primitive ctor h1) (invalid h1) <|
      step (read ctor (wkBytes "species") h1) create

private def arraySpecies (src len h : B) := call3 "js.realm.arraySpecies" src len h

private def withArraySource (v h : B) (k : B → B → B) :=
  step (call2 "js.heap.promoteDeep" v h) fun src h1 =>
    iteB (tag src 13) (k src h1) (failB resTy "js.refused.array-method-receiver")

private def arrayLikeLength (src h : B) (k : B → B → B) :=
  step (read src lengthKey h) fun size h1 => withLength size h1 k

private def keyAt (i : B) := call1 "js.lib.numToStr" (fofIntB i)

/-- Set with Throw and DeletePropertyOrThrow on an object. A returning
false is a language error. An abrupt trap result retains its identity. -/
private def checkedMutation (act : B) (message : String) : B :=
  step act fun ok h => iteB (isTrueV ok) (resB ok h) (typeError message h)

private def writeKey (src key v h : B) :=
  step (callN "js.heap.set" [refIndex src, key, v, src, refB "js.heap.invoke", h]) fun ok h1 =>
    iteB (isTrueV ok) (resB ok h1) <|
    letB (refIndex src) fun id =>
    iteB (ieq (classOf (objAt id h1)) (il 1)) (call3 "js.heap.rejectedWrite" id key h1)
      (typeError "Cannot assign to property" h1)

/-- ToObject for represented references. The hidden carrier of a symbol
is never itself a JavaScript object. Allocate a fresh wrapper on every
conversion, retaining the primitive and the realm's original prototype. -/
private def objectReceiverDef : DefDecl :=
  def2 vTy heapTy resTy fun v h =>
    iteB (call1 "js.lib.isNullish" v) (typeError "Cannot convert undefined or null to object" h) <|
    iteB (symbolPrimitive v h)
      (call2 "js.heap.alloc" (objB (il symbolBoxClass) (refVB (il symbolProtoIndex)) bTrue
        (arrPushB slotTy emptySlots (slotB symbolDataKey (dataPd v bFalse bFalse bFalse)))) h) <|
    refCase v (fun _ => resB v h) (failB resTy "js.refused.primitive-box")

/-- Snapshot keys, including symbols, but re-check each descriptor on
the current heap. An earlier getter or setter can remove or hide a key. -/
private def assignKeysDef : DefDecl :=
  defN [vTy, vTy, .array vTy, .int, heapTy] resTy (args5 fun target src keys i h =>
    let next (heap : B) := callN "js.realm.assignKeys" [target, src, keys, iadd i (il 1), heap]
    iteB (ile (arrLenB vTy keys) i) (resB target h) <|
    letB (call2 "js.heap.toKeyH" (arrGetB vTy keys i) h) fun key =>
    letB (call3 "js.heap.getOwn" (refIndex src) key h) fun pd =>
    iteB (bnot (pdField pd 9)) (next h) <|
    step (read src key h) fun v h1 =>
    step (writeKey target key v h1) fun _ h2 => next h2)

private def assignSourcesDef : DefDecl :=
  defN [vTy, .array vTy, .int, heapTy] resTy (args4 fun target items i h =>
    let next (heap : B) := call4 "js.realm.assignSources" target items (iadd i (il 1)) heap
    iteB (ile (arrLenB vTy items) i) (resB target h) <|
    letB (arrGetB vTy items i) fun src =>
    iteB (call1 "js.lib.isNullish" src) (next h) <|
    step (call2 "js.heap.promoteDeep" src h) fun promoted h0 =>
    step (call2 "js.realm.objectReceiver" promoted h0) fun obj h1 =>
    refCase obj (fun id =>
      letB (call2 "js.heap.ownKeys" id h1) fun keys =>
      step (callN "js.realm.assignKeys" [target, obj, call1 "js.lib.arrElems" keys, il 0, h1])
        fun _ h2 => next h2)
      (failB resTy "js.refused.assign-source"))

private def assignDef : DefDecl :=
  def2 vTy heapTy resTy fun pack h =>
    letB (call2 "js.lib.idxGet" pack (intV (il 0))) fun target =>
    step (call2 "js.realm.objectReceiver" target h) fun obj h1 =>
    call4 "js.realm.assignSources" obj (call1 "js.lib.arrElems" pack) (il 1) h1

private def deleteIndex (src i h : B) :=
  checkedMutation (call3 "js.heap.delete" (refIndex src) (keyAt i) h) "Cannot delete property"

private def withMutableLength (value h : B) (k : B → B → B → B) :=
  step (call2 "js.realm.objectReceiver" value h) fun src h1 =>
  arrayLikeLength src h1 (k src)

/-- Move only present entries, consulting the current heap on each step.
The absent case deletes the destination, preserving holes. Descending
order protects unread entries when moving towards larger indices. -/
private def moveIndicesDef : DefDecl :=
  defN [vTy, .int, .int, .int, .int, heapTy] resTy (args6 fun src fromIx dest count delta h =>
    iteB (ieq count (il 0)) (resB undefB h) <|
    letB (keyAt fromIx) fun key =>
    step (call3 "js.exotic.hasH" (refIndex src) key h) fun present h1 =>
    step (iteB (isTrueV present)
      (step (read src key h1) fun v h2 => writeKey src (keyAt dest) v h2)
      (deleteIndex src dest h1)) fun _ h3 =>
    callN "js.realm.moveIndices" [src, iadd fromIx delta, iadd dest delta, isub count (il 1), delta, h3])

/-- Pop and shift read the result first. Deletion precedes the length
write, so a rejected length write cannot undo an observable deletion. -/
private def removeEndDef (front : Bool) : DefDecl :=
  def2 vTy heapTy resTy fun src h =>
    withMutableLength src h fun src n h1 =>
    let finish (v len heap : B) :=
      step (writeKey src lengthKey (intV len) heap) fun _ h2 => resB v h2
    iteB (ieq n (il 0)) (finish undefB (il 0) h1) <|
    letB (isub n (il 1)) fun last =>
    step (read src (keyAt (if front then il 0 else last)) h1) fun result h2 =>
    let remove (heap : B) := step (deleteIndex src last heap) fun _ h3 => finish result last h3
    if front then
      step (callN "js.realm.moveIndices" [src, il 1, il 0, last, il 1, h2]) fun _ h3 => remove h3
    else remove h2

private def writeItemsDef : DefDecl :=
  defN [vTy, .array vTy, .int, .int, heapTy] resTy (args5 fun src items start i h =>
    iteB (ile (arrLenB vTy items) i) (resB undefB h) <|
    step (writeKey src (keyAt (iadd start i)) (arrGetB vTy items i) h) fun _ h1 =>
    callN "js.realm.writeItems" [src, items, start, iadd i (il 1), h1])

/-- Generic tail of push after the length read. Indexed setters may
change extensibility or length before the next write. -/
private def appendAtDef : DefDecl :=
  def4 vTy (.array vTy) .int heapTy resTy fun src items start h =>
    letB (iadd start (arrLenB vTy items)) fun size =>
    iteB (ilt (il 9007199254740991) size) (typeError "Invalid array length" h) <|
    step (callN "js.realm.writeItems" [src, items, start, il 0, h]) fun _ h1 =>
    step (writeKey src lengthKey (intV size) h1) fun _ h2 => resB (intV size) h2

/-- ArraySetLength maintains the invariant that every own array index is
below length. Fresh indices can be defined together iff the live
length is writable, the array is extensible, the result fits, and neither
prototype can intercept any indexed write. Otherwise use the stepwise
descriptor operations (including their partial writes and exceptions). -/
private def appendArray (id items h : B) : B :=
  letB (call2 "js.heap.arrLength" id h) fun len =>
  letB (iadd len (arrLenB vTy items)) fun finish =>
  letB (objAt id h) fun obj =>
  letB (slotsOf obj) fun slots =>
  letB (objAt (il arrayProtoIndex) h) fun ap =>
  letB (objAt (il objectProtoIndex) h) fun op =>
  let inherits (o : B) (idx : Int) := refCase (protoOf o) (fun p => ieq p (il idx)) bFalse
  let plain := [ieq (classOf obj) (il 1), extOf obj, ile finish (il 4294967295),
    inherits obj arrayProtoIndex, inherits ap objectProtoIndex,
    valueCase (protoOf op) [(1, 0, fun _ => bTrue)] bFalse,
    -- Only inherited numeric keys at or above len can intercept a fresh
    -- write. Never depend on a particular list or order of built-ins.
    -- ArraySetLength bounds all live indexed properties of the array
    -- prototype. Object.prototype is ordinary, so inspect its own keys.
    ieq (classOf ap) (il 1), ieq (classOf op) (il 0),
    ile (call2 "js.heap.arrLength" (il arrayProtoIndex) h) len,
    ilt (call2 "js.heap.maxIndex" (slotsOf op) len) (il 0),
    ieq (call3 "js.heap.find" slots lengthKey (il 0)) (il 0),
    pdField (slotPd slots (il 0)) 3].foldr band bTrue
  iteB plain
    (letB (primB (.arrSet slotTy) [slots, il 0, lengthSlot (fofIntB finish)]) fun start =>
     letB (arrFoldB vTy (.array slotTy) items start
       (lam2 (.array slotTy) vTy (.array slotTy) fun acc v =>
         let i := iadd len (isub (arrLenB slotTy acc) (arrLenB slotTy slots))
         arrPushB slotTy acc (slotB (call1 "js.lib.numToStr" (fofIntB i)) (dataPd v bTrue bTrue bTrue)))) fun out =>
       resB (numVB (fofIntB finish)) (setObjAt id (withSlots obj out) h))
    (callN "js.realm.appendAt" [refVB id, items, len, h])

/-- An array method is resolved before argument evaluation. Use its
original receiver and current length, never a rebound local or a copy. -/
private def appendArgsDef : DefDecl :=
  defN [vTy, vTy, heapTy] resTy (args3 fun src items h =>
    refCase src (fun id =>
      valueCase items [(5, 1, fun fs =>
        appendArray id (fst fs) h)]
        (failB resTy "js.refused.internal-arity"))
      (failB resTy "js.refused.alias-mutation"))

private def unshiftDef : DefDecl :=
  def3 vTy vTy heapTy resTy fun src pack h =>
    withMutableLength src h fun src n h1 =>
    letB (call1 "js.lib.arrElems" pack) fun items =>
    letB (arrLenB vTy items) fun count =>
    letB (iadd n count) fun size =>
    iteB (ilt (il 9007199254740991) size) (typeError "Invalid array length" h1) <|
    let finish (heap : B) :=
      step (writeKey src lengthKey (intV size) heap) fun _ h2 => resB (intV size) h2
    iteB (ieq count (il 0)) (finish h1) <|
    step (callN "js.realm.moveIndices" [src, isub n (il 1), isub size (il 1), n, il (-1), h1]) fun _ h2 =>
    step (callN "js.realm.writeItems" [src, items, il 0, il 0, h2]) fun _ h3 => finish h3

/-- [[Get]] observes inherited entries and holes alike. A successful
SameValueZero comparison stops before the next getter. -/
private def includesGoDef : DefDecl :=
  defN [vTy, vTy, .int, .int, heapTy] resTy (args5 fun src needle i n h =>
    iteB (ile n i) (resB (boolVB bFalse) h) <|
    step (read src (call1 "js.lib.numToStr" (fofIntB i)) h) fun item h1 =>
      iteB (call2 "js.lib.svz" item needle) (resB (boolVB bTrue) h1)
        (callN "js.realm.includesGo" [src, needle, iadd i (il 1), n, h1]))

/-- Read length before coercing fromIndex. An empty receiver never
converts that argument, even when its conversion would throw. -/
private def includesDef : DefDecl :=
  def4 vTy vTy vTy heapTy resTy fun src needle start h =>
    iteB (call1 "js.lib.isNullish" src) (typeError "Cannot convert undefined or null to object" h) <|
    arrayLikeLength src h fun n h1 =>
      iteB (ieq n (il 0)) (resB (boolVB bFalse) h1) <|
      step (call2 "js.realm.toNumber" start h1) fun index h2 =>
        callN "js.realm.includesGo" [src, needle, call3 "js.heap.relIdx" index n (il 0), n, h2]

/-- CreateListFromArrayLike reads each index, including holes, through
ordinary Get. The length is fixed before index zero. Each getter sees the
receiver, mutations and completion of every previous read. No iterator or
HasProperty check belongs here. -/
private def listFromArrayLikeGoDef : DefDecl :=
  defN [vTy, .int, .int, .array vTy, heapTy] resTy (args5 fun src i n acc h =>
    iteB (ile n i) (resB (arrVB acc) h) <|
    step (read src (call1 "js.lib.numToStr" (fofIntB i)) h) fun item h1 =>
      callN "js.realm.listFromArrayLikeGo" [src, iadd i (il 1), n, arrPushB vTy acc item, h1])

private def createListFromArrayLikeDef : DefDecl :=
  def2 vTy heapTy resTy fun source h =>
    iteB (primitive source h) (typeError "CreateListFromArrayLike called on non-object" h) <|
    step (call2 "js.heap.promoteDeep" source h) fun obj h1 =>
    iteB (bnot (tag obj 13)) (failB resTy "js.refused.array-like-object") <|
    arrayLikeLength obj h1 fun n h2 =>
      callN "js.realm.listFromArrayLikeGo" [obj, il 0, n, arrEmptyB vTy, h2]

/-- Both apply builtins receive already evaluated operands. Test the
captured target before observing the list. Only Function.prototype.apply
permits a nullish list. Dispatch through the same program-specific
invoker that selected this method, retaining its effect boundary. -/
def applyWith (invoker : DefId) (allowEmpty : Bool) (target recv source h : B) : B :=
  let expand := call2 "js.realm.createListFromArrayLike" source h
  let args := if allowEmpty then iteB (call1 "js.lib.isNullish" source) (resB (packArgs []) h) expand else expand
  iteB (bnot (callable target h)) (typeError "apply target is not a function" h) <|
  step args fun packed h1 => call4 invoker target recv packed h1

private def dataAt (dst i v h : B) (k : B → B) :=
  let key := call1 "js.lib.numToStr" (fofIntB i)
  step (call4 "js.heap.createDataProperty" (refIndex dst) key v h) fun ok h1 =>
    iteB (isTrueV ok) (k h1) (typeError "Cannot define array element" h1)

private def finishLength (dst n h : B) :=
  step (callN "js.heap.put" [refIndex dst, lengthKey, intV n, refB "js.heap.invoke", h]) fun _ h1 =>
    resB dst h1

/-- The callback and thisArg are already evaluated values. Keep both
across species construction and every iteration. Map preserves source
indices and holes. Filter advances the output index only on selection.
A getter or callback can affect all subsequent reads. -/
private def transformGoDef : DefDecl :=
  defN [vTy, vTy, vTy, vTy, .bool, .int, .int, .int, heapTy] resTy (fun
    | [src, dst, f, thisArg, filtering, i, n, pos, h] =>
      let next (p heap : B) :=
        callN "js.realm.transformGo" [src, dst, f, thisArg, filtering, iadd i (il 1), n, p, heap]
      iteB (ile n i) (resB dst h) <|
      letB (call1 "js.lib.numToStr" (fofIntB i)) fun key =>
      iteB (bnot (call3 "js.heap.hasProperty" (refIndex src) key h)) (next pos h) <|
      step (read src key h) fun item h1 =>
      step (invoke f thisArg (pack3 item (intV i) src) h1) fun value h2 =>
        iteB (band filtering (bnot (call1 "js.lib.truthyVal" value))) (next pos h2) <|
        dataAt dst (iteB filtering pos i) (iteB filtering item value) h2 (next (iadd pos (il 1)))
    | _ => failB resTy "js.refused.internal-arity")

private def transformDef (filtering : Bool) : DefDecl :=
  def4 vTy vTy vTy heapTy resTy fun v f thisArg h =>
    withArraySource v h fun src h1 =>
    arrayLikeLength src h1 fun len h2 =>
    iteB (bnot (callable f h2)) (typeError "Callback is not a function" h2) <|
    step (arraySpecies src (if filtering then il 0 else len) h2) fun dst h3 =>
      callN "js.realm.transformGo" [src, dst, f, thisArg, litB (.bool filtering), il 0, len, il 0, h3]

/-- Both Slice and Concat preserve missing indices while observing live
inherited indices. Every present index is read once with its receiver. -/
private def copyIndicesDef : DefDecl :=
  defN [vTy, vTy, .int, .int, .int, heapTy] resTy (args6 fun src dst i stop pos h =>
    let next (heap : B) := callN "js.realm.copyIndices" [src, dst, iadd i (il 1), stop, iadd pos (il 1), heap]
    iteB (ile stop i) (resB (intV pos) h) <|
    letB (call1 "js.lib.numToStr" (fofIntB i)) fun key =>
    step (call3 "js.exotic.hasH" (refIndex src) key h) fun present heap =>
    iteB (bnot (isTrueV present)) (next heap) <|
    step (read src key heap) fun item h1 => dataAt dst pos item h1 next)

private def relativeIndex (v len dflt h : B) (k : B → B → B) :=
  step (iteB (tag v 0) (resB undefB h) (call2 "js.realm.toNumber" v h)) fun num h1 =>
    letB (call3 "js.heap.relIdx" num len dflt) fun i => k i h1

/-- Shrinking a range deletes the obsolete suffix right to left.
No rollback is possible if an earlier delete already succeeded. -/
private def deleteSuffixDef : DefDecl :=
  def4 vTy .int .int heapTy resTy fun src stop len h =>
    iteB (ile len stop) (resB undefB h) <|
    letB (isub len (il 1)) fun last =>
    step (deleteIndex src last h) fun _ h1 =>
    call4 "js.realm.deleteSuffix" src stop last h1

/-- Make room for a replacement range without touching unchanged indices.
Read and write each element against the heap left by the preceding step. -/
private def resizeRangeDef : DefDecl :=
  defN [vTy, .int, .int, .int, .int, heapTy] resTy (args6 fun src start len removed inserted h =>
    letB (iadd start removed) fun after =>
    letB (isub len after) fun count =>
    letB (iadd (isub len removed) inserted) fun size =>
    iteB (ilt inserted removed)
      (step (callN "js.realm.moveIndices" [src, after, iadd start inserted, count, il 1, h]) fun _ h1 =>
        call4 "js.realm.deleteSuffix" src size len h1) <|
    iteB (ilt removed inserted)
      (callN "js.realm.moveIndices" [src, isub len (il 1), isub size (il 1), count, il (-1), h])
      (resB undefB h))

/-- The argument pack distinguishes omitted and explicit undefined.
Capture the original length before coercion. Only after the size check
may species construction and the first removed-element read occur. -/
private def spliceDef : DefDecl :=
  def3 vTy vTy heapTy resTy fun src pack h =>
    withMutableLength src h fun src len h1 =>
    letB (arrLenB vTy (call1 "js.lib.arrElems" pack)) fun argc =>
    let arg (i : Int) := call2 "js.lib.idxGet" pack (intV (il i))
    relativeIndex (arg 0) len (il 0) h1 fun first h2 =>
    letB (isub len first) fun remaining =>
    step (iteB (ieq argc (il 0)) (resB (intV (il 0)) h2) <|
      iteB (ieq argc (il 1)) (resB (intV remaining) h2)
        (call2 "js.realm.toLength" (arg 1) h2)) fun dc h3 =>
    letB (ftoIntB (call1 "js.lib.toNumber" dc)) fun requested =>
    letB (iteB (ilt remaining requested) remaining requested) fun removed =>
    letB (call2 "js.lib.arrRestRaw" pack (il 2)) fun items =>
    letB (arrLenB vTy items) fun inserted =>
    letB (iadd (isub len removed) inserted) fun size =>
    iteB (ilt (il 9007199254740991) size) (typeError "Invalid array length" h3) <|
    step (arraySpecies src removed h3) fun dst h4 =>
    step (callN "js.realm.copyIndices" [src, dst, first, iadd first removed, il 0, h4]) fun _ h5 =>
    step (writeKey dst lengthKey (intV removed) h5) fun _ h6 =>
    step (callN "js.realm.resizeRange" [src, first, len, removed, inserted, h6]) fun _ h7 =>
    step (callN "js.realm.writeItems" [src, items, first, il 0, h7]) fun _ h8 =>
    step (writeKey src lengthKey (intV size) h8) fun _ h9 => resB dst h9

private def sliceDef : DefDecl :=
  def4 vTy vTy vTy heapTy resTy fun v start stop h =>
    withArraySource v h fun src h1 =>
    arrayLikeLength src h1 fun len h2 =>
    relativeIndex start len (il 0) h2 fun first h3 =>
    relativeIndex stop len len h3 fun last h4 =>
    letB (iteB (ilt first last) (isub last first) (il 0)) fun count =>
    step (arraySpecies src count h4) fun dst h5 =>
    step (callN "js.realm.copyIndices" [src, dst, first, last, il 0, h5]) fun _ h6 =>
      finishLength dst count h6

/-- IsConcatSpreadable precedes LengthOfArrayLike. A non-spread
object contributes its existing reference, with no length access. -/
private def concatItemDef : DefDecl :=
  def4 vTy vTy .int heapTy resTy fun dst value pos h =>
    let limit (heap : B) := typeError "Invalid array length" heap
    let one (item heap : B) :=
      iteB (ile (il 9007199254740991) pos) (limit heap) <|
      dataAt dst pos item heap fun h1 => resB (intV (iadd pos (il 1))) h1
    iteB (primitive value h) (one value h) <|
    withArraySource value h fun item h1 =>
    step (read item (wkBytes "isConcatSpreadable") h1) fun flag h2 =>
      let spread := iteB (tag flag 0) (call3 "js.heap.arrayTest" item bFalse h2) (call1 "js.lib.truthyVal" flag)
      iteB (bnot spread) (one item h2) <|
      arrayLikeLength item h2 fun len h3 =>
        iteB (ilt (il 9007199254740991) (iadd pos len)) (limit h3)
          (callN "js.realm.copyIndices" [item, dst, il 0, len, pos, h3])

private def concatDef : DefDecl :=
  def3 vTy vTy heapTy resTy fun v arg h =>
    withArraySource v h fun src h1 =>
    step (arraySpecies src (il 0) h1) fun dst h2 =>
    step (call4 "js.realm.concatItem" dst src (il 0) h2) fun index h3 =>
    step (call4 "js.realm.concatItem" dst arg (ftoIntB (call1 "js.lib.toNumber" index)) h3) fun endPos h4 =>
      finishLength dst (ftoIntB (call1 "js.lib.toNumber" endPos)) h4

/-- FlattenIntoArray. The source length belongs to this level, while
HasProperty and Get see every intervening mutation. The returned index
is independent of the target's array length. Depth -1 denotes infinity. -/
private def flattenDef : DefDecl :=
  defN [vTy, vTy, .int, .int, .int, .int, heapTy] resTy (fun
    | [dst, src, n, i, pos, depth, h] =>
      let next (index heap : B) :=
        callN "js.realm.flattenInto" [dst, src, n, iadd i (il 1), index, depth, heap]
      iteB (ile n i) (resB (intV pos) h) <|
      letB (call1 "js.lib.numToStr" (fofIntB i)) fun key =>
      iteB (bnot (call3 "js.heap.hasProperty" (refIndex src) key h)) (next pos h) <|
      step (read src key h) fun item h1 =>
        let descend :=
          step (call2 "js.heap.promote" item h1) fun nested h2 =>
          step (read nested lengthKey h2) fun size h3 =>
          withLength size h3 fun len h4 =>
            let d := iteB (ilt depth (il 0)) depth (isub depth (il 1))
            step (callN "js.realm.flattenInto" [dst, nested, len, il 0, pos, d, h4]) fun index h5 =>
              next (ftoIntB (call1 "js.lib.toNumber" index)) h5
        iteB (band (bnot (ieq depth (il 0))) (call3 "js.heap.arrayTest" item bFalse h1)) descend <|
        iteB (ile (il 9007199254740991) pos) (typeError "Flattened array exceeds supported length" h1) <|
        let name := call1 "js.lib.numToStr" (fofIntB pos)
        step (call4 "js.heap.createDataProperty" (refIndex dst) name item h1) fun ok h2 =>
          iteB (isTrueV ok) (next (iadd pos (il 1)) h2) (typeError "Cannot define array element" h2)
    | _ => failB resTy "js.refused.internal-arity")

private def flatDef : DefDecl :=
  def3 vTy vTy heapTy resTy fun recv depthArg h =>
    iteB (call1 "js.lib.isNullish" recv) (typeError "Cannot convert undefined or null to object" h) <|
    step (call2 "js.heap.promoteDeep" recv h) fun src h1 =>
    iteB (bor (bnot (tag src 13)) (symbolPrimitive src h1)) (failB resTy "js.refused.array-like-receiver") <|
    step (read src lengthKey h1) fun size h2 =>
    withLength size h2 fun n h3 =>
    step (iteB (tag depthArg 0) (resB (intV (il 1)) h3) (call2 "js.realm.toNumber" depthArg h3)) fun v h4 =>
    letB (call1 "js.lib.toNumber" v) fun num =>
    letB (iteB (fcmpB .eq num fInf) (il (-1))
      (iteB (fcmpB .lt fZeroB num) (ftoIntB (call1 "js.lib.trunc" num)) (il 0))) fun depth =>
    step (arraySpecies src (il 0) h4) fun dst h5 =>
    step (callN "js.realm.flattenInto" [dst, src, n, il 0, il 0, depth, h5]) fun _ h6 => resB dst h6

def defs : List (DefId × DefDecl) :=
  [("js.realm.primitive", def2 vTy heapTy .bool primitive), ("js.realm.getMethodValue", lookupDef),
   ("js.realm.toNumber", numberDef), ("js.realm.toUint32", uint32Def),
   ("js.realm.toLength", lengthDef), ("js.realm.ordinaryPrimitive", ordinaryPrimitiveDef),
   ("js.realm.toDefault", primitiveDef true), ("js.realm.plus", plusDef),
   ("js.realm.stringCall", stringCallDef), ("js.realm.toPrimitive", primitiveDef false), ("js.realm.toText", toTextDef),
   ("js.realm.enumerableValues", enumerableValuesDef), ("js.realm.stringValues", stringValuesDef),
   ("js.realm.objectValues", objectValuesDef), ("js.realm.arraySpecies", arraySpeciesDef),
   ("js.realm.max", extremaDef true), ("js.realm.min", extremaDef false),
   ("js.realm.objectReceiver", objectReceiverDef), ("js.realm.assign", assignDef), ("js.realm.assignSources", assignSourcesDef),
   ("js.realm.assignKeys", assignKeysDef), ("js.realm.deleteSuffix", deleteSuffixDef), ("js.realm.resizeRange", resizeRangeDef),
   ("js.realm.splice", spliceDef), ("js.realm.moveIndices", moveIndicesDef), ("js.heap.appendArgs", appendArgsDef), ("js.realm.appendAt", appendAtDef), ("js.realm.writeItems", writeItemsDef),
   ("js.heap.popF", removeEndDef false), ("js.heap.shiftF", removeEndDef true), ("js.heap.unshiftF", unshiftDef),
   ("js.realm.includes", includesDef), ("js.realm.includesGo", includesGoDef),
   ("js.realm.listFromArrayLikeGo", listFromArrayLikeGoDef),
   ("js.realm.createListFromArrayLike", createListFromArrayLikeDef),
   ("js.realm.transformGo", transformGoDef), ("js.heap.mapF", transformDef false), ("js.heap.filterF", transformDef true),
   ("js.realm.copyIndices", copyIndicesDef), ("js.heap.sliceF", sliceDef),
   ("js.realm.concatItem", concatItemDef), ("js.heap.concatF", concatDef),
   ("js.realm.flattenInto", flattenDef), ("js.realm.flat", flatDef)]

end TypeScriptPlugin.JsRealmDispatch
