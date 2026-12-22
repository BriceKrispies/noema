import TypeScriptPlugin.JsLib
import TypeScriptPlugin.JsBuild
import TypeScriptPlugin.JsLibStd
/-!
# The object heap and ordinary objects (WG-6620)

Decision D1, option (b), of `docs/proposals/js-layer3-synthesis.md`: JavaScript objects are references into a heap that is
threaded as a value, as `RustTranslate/Heap.lean` threads the heap of cells. There is no kernel addition. A reference is the
value `js.Value.ref i` (`i` the index of the object in the heap's array). The heap is the last parameter and the last
result component of every operation that allocates, mutates or reads an object: an operation answers a `js.Res`, the value
and the heap that follows it. A value that is a thrown completion (`js.Value.throw`, decision D9) is an exception in flight,
exactly as for a translated function.

The model is the ordinary object of ECMA-262 (section 10.1), written once as kernel definitions over the existing types:

* `js.heap.getPrototypeOf`, `js.heap.setPrototypeOf` (`OrdinarySetPrototypeOf`, with its cycle check),
  `js.heap.preventExtensions`;
* `js.heap.getOwn` (`[[GetOwnProperty]]`), `js.heap.defineOwn` (`[[DefineOwnProperty]]`, that is
  `ValidateAndApplyPropertyDescriptor` over partial descriptors, with the array exotic `length` rules of section 10.4.2);
* `js.heap.hasProperty`, `js.heap.get` (`OrdinaryGet`), `js.heap.set` (`OrdinarySet`), `js.heap.put` (the strict-mode
  assignment: a `false` result is the runtime refusal `js.refused.assignment-failure`, never an approximated `TypeError`
  text), `js.heap.delete`, `js.heap.ownKeys` (`[[OwnPropertyKeys]]`: array indices ascending, then strings in insertion
  order), `js.heap.protoHas` (the chain test of `OrdinaryHasInstance`);
* arrays are exotic objects (class 1) whose own property `length` is kept consistent by `js.heap.defineOwn`.

A property descriptor is `js.PD`, twelve fields: for each of value, writable, get, set, enumerable, configurable, a flag
saying whether the field is present, then the field. The own properties of an object are an array of `js.Slot` (key and a
complete `js.PD`) in insertion order, so every order the specification asks for is a function of that array. A key is a
string (UTF-16LE bytes); symbols are not modelled and a translation that needs one refuses it by name.

The operations that may run user code (`get` through a getter, `set` through a setter) take `call`, a function of the
function value, receiver, packed argument list and heap, answering a `js.Res`. Accessor calls use the same argument
convention as ordinary calls, including when the single value being written is itself an array.

The heap starts with Object.prototype, Array.prototype and Function.prototype at indices 0, 1 and 2.
-/
namespace TypeScriptPlugin.JsHeap

open Noema TypeScriptPlugin.JsLib TypeScriptPlugin.JsBuild TypeScriptPlugin.JsLibStd

/-! ### Types -/

def pdId : TypeId := "js.PD"
def slotId : TypeId := "js.Slot"
def objId : TypeId := "js.Obj"
def heapId : TypeId := "js.Heap"
def resId : TypeId := "js.Res"

def pdTy : Ty := .adt pdId []
def slotTy : Ty := .adt slotId []
def objTy : Ty := .adt objId []
def heapTy : Ty := .adt heapId []
def resTy : Ty := .adt resId []

/-- The invoker of a function value: the function, the receiver, one argument, the heap. -/
def callTy : Ty := arrowN [vTy, vTy, vTy, heapTy] resTy

/-- A property descriptor: `hasValue value hasWritable writable hasGet get hasSet set hasEnumerable enumerable
hasConfigurable configurable`. -/
def pdDecl : TypeDecl :=
  ⟨0, [⟨"pd", [.bool, vTy, .bool, .bool, .bool, vTy, .bool, vTy, .bool, .bool, .bool, .bool]⟩]⟩
/-- An own property: its key and its complete descriptor. -/
def slotDecl : TypeDecl := ⟨0, [⟨"slot", [.bytes, pdTy]⟩]⟩
/-- An object: its class (0 ordinary, 1 array), `[[Prototype]]` (`null` or a `ref`), `[[Extensible]]` and its own properties
in insertion order. -/
def objDecl : TypeDecl := ⟨0, [⟨"obj", [.int, vTy, .bool, .array slotTy]⟩]⟩
def heapDecl : TypeDecl := ⟨0, [⟨"heap", [.array objTy]⟩]⟩
def resDecl : TypeDecl := ⟨0, [⟨"res", [vTy, heapTy]⟩]⟩

/-- The types the heap adds to the program. -/
def types : List (TypeId × TypeDecl) :=
  [(pdId, pdDecl), (slotId, slotDecl), (objId, objDecl), (heapId, heapDecl), (resId, resDecl)]

/-- The intrinsic objects of `js.heap.start`. -/
def objectProtoIndex : Int := 0
def arrayProtoIndex : Int := 1
def functionProtoIndex : Int := 2
def setProtoIndex : Int := 3
def mapProtoIndex : Int := 4
def weakSetProtoIndex : Int := 5
def weakMapProtoIndex : Int := 6

/-- The weak collections have separate brands and prototype objects. Only
the private entry layout is shared with the enumerable collections. -/
def weakSetClass : Int := 14
def weakMapClass : Int := 15

/-! ### Builders -/

/-- Collection slots belong to the collection methods exclusively. -/
def hasCollectionEntries (cls : B) : B :=
  bor (bor (ieq cls (il 3)) (ieq cls (il 4)))
    (bor (ieq cls (il weakSetClass)) (ieq cls (il weakMapClass)))

/-- The `i`-th field of an alternative (total: the unreachable case is a named refusal). -/
def fld (fs : List B) (i : Nat) : B := fs.getD i (failB .f64 "js.refused.internal-field")

/-- A curried function of `tys`, defined by its body over the arguments. -/
def lamN (tys : List Ty) (cod : Ty) (body : List B → B) : B :=
  go tys []
where
  go : List Ty → List B → B
    | [], acc => body acc
    | t :: rest, acc => fnB t [] (arrowN rest cod) fun x _ => go rest (acc ++ [x])

def defN (tys : List Ty) (cod : Ty) (body : List B → B) : DefDecl :=
  { params := 0, ty := arrowN tys cod, body := (lamN tys cod body).run }

/-- The definition applied to its arguments. -/
def callN (d : DefId) (args : List B) : B := args.foldl appB (refB d)

/-- A body over the named arguments (a list of the arity the definition declares). -/
def args4 (k : B → B → B → B → B) : List B → B
  | [a, b, c, d] => k a b c d
  | _ => failB resTy "js.refused.internal-arity"

def args3 (k : B → B → B → B) : List B → B
  | [a, b, c] => k a b c
  | _ => failB resTy "js.refused.internal-arity"

def args2 (k : B → B → B) : List B → B
  | [a, b] => k a b
  | _ => failB resTy "js.refused.internal-arity"

def args5 (k : B → B → B → B → B → B) : List B → B
  | [a, b, c, d, e] => k a b c d e
  | _ => failB resTy "js.refused.internal-arity"

def args6 (k : B → B → B → B → B → B → B) : List B → B
  | [a, b, c, d, e, f] => k a b c d e f
  | _ => failB resTy "js.refused.internal-arity"

def pdB (fs : List B) : B := conB pdId 0 fs
def slotB (key pd : B) : B := conB slotId 0 [key, pd]
def objB (cls proto ext slots : B) : B := conB objId 0 [cls, proto, ext, slots]
def heapB (objs : B) : B := conB heapId 0 [objs]
def resB (v h : B) : B := conB resId 0 [v, h]
def tV : B := boolVB bTrue
def fV : B := boolVB bFalse
def throwVB (e : B) : B := conB valueId 9 [e]
def errVB (name msg : B) : B := conB valueId 8 [name, msg]

/-- A data descriptor, complete: value, writable, enumerable, configurable. -/
def dataPd (v w e c : B) : B := pdB [bTrue, v, bTrue, w, bFalse, undefB, bFalse, undefB, bTrue, e, bTrue, c]
/-- An accessor descriptor, complete: get, set, enumerable, configurable. -/
def accPd (g s e c : B) : B := pdB [bFalse, undefB, bFalse, bFalse, bTrue, g, bTrue, s, bTrue, e, bTrue, c]
/-- The descriptor with no field (also the answer of `getOwn` for an absent property). -/
def pdNone : B := pdB [bFalse, undefB, bFalse, bFalse, bFalse, undefB, bFalse, undefB, bFalse, bFalse, bFalse, bFalse]
/-- A descriptor with only a value. -/
def valuePd (v : B) : B := pdB [bTrue, v, bFalse, bFalse, bFalse, undefB, bFalse, undefB, bFalse, bFalse, bFalse, bFalse]
/-- A descriptor with only `writable`. -/
def writablePd (w : B) : B := pdB [bFalse, undefB, bTrue, w, bFalse, undefB, bFalse, undefB, bFalse, bFalse, bFalse, bFalse]

/-- A body over the twelve fields of a descriptor. -/
def withPd (pd : B) (k : List B → B) : B := caseB pd [(12, k)]

/-- Field `i` of a descriptor. -/
def pdField (pd : B) (i : Nat) : B := withPd pd fun fs => fld fs i

/-- The descriptor made of `base` with every field that `desc` has. -/
def mergePd (base desc : B) : B :=
  withPd base fun bs => withPd desc fun ds =>
    pdB (List.flatten ((List.range 6).map fun k =>
      let i := 2 * k
      [bor (fld ds i) (fld bs i), iteB (fld ds i) (fld ds (i + 1)) (fld bs (i + 1))]))

/-- The complete descriptor a new property gets from `desc` (`ValidateAndApplyPropertyDescriptor`, step 2). -/
def completePd (pd : B) : B :=
  withPd pd fun ds =>
    iteB (bor (fld ds 4) (fld ds 6))
      (accPd (iteB (fld ds 4) (fld ds 5) undefB) (iteB (fld ds 6) (fld ds 7) undefB)
        (band (fld ds 8) (fld ds 9)) (band (fld ds 10) (fld ds 11)))
      (dataPd (iteB (fld ds 0) (fld ds 1) undefB) (band (fld ds 2) (fld ds 3))
        (band (fld ds 8) (fld ds 9)) (band (fld ds 10) (fld ds 11)))

def objAt (id h : B) : B := caseB h [(1, fun fs => arrGetB objTy (fld fs 0) id)]
def setObjAt (id o h : B) : B := caseB h [(1, fun fs => heapB (primB (.arrSet objTy) [fld fs 0, id, o]))]
def classOf (o : B) : B := caseB o [(4, fun fs => fld fs 0)]
def protoOf (o : B) : B := caseB o [(4, fun fs => fld fs 1)]
def extOf (o : B) : B := caseB o [(4, fun fs => fld fs 2)]
def slotsOf (o : B) : B := caseB o [(4, fun fs => fld fs 3)]
def withSlots (o s : B) : B := caseB o [(4, fun fs => objB (fld fs 0) (fld fs 1) (fld fs 2) s)]
def withProto (o p : B) : B := caseB o [(4, fun fs => objB (fld fs 0) p (fld fs 2) (fld fs 3))]
def slotPd (slots i : B) : B := caseB (arrGetB slotTy slots i) [(2, fun fs => fld fs 1)]

/-- A result's value and heap. -/
def resCase (r : B) (k : B → B → B) : B := caseB r [(2, fun fs => k (fld fs 0) (fld fs 1))]
/-- Whether a value is the boolean `true`. -/
def isTrueV (v : B) : B := valueCase v [(2, 1, fun f => fst f)] bFalse
/-- The reference stored in a value, with `dflt` when the value is not a reference. -/
def refCase (v : B) (k : B → B) (dflt : B) : B := valueCase v [(13, 1, fun f => k (fst f))] dflt

def lengthKey : B := strLit "length"
def lengthSlot (n : B) : B := slotB lengthKey (dataPd (numVB n) bTrue bFalse bFalse)
def emptySlots : B := arrEmptyB slotTy
def emptyObject (proto : B) : B := objB (il 0) proto bTrue emptySlots
def emptyArrayObject : B := objB (il 1) (refVB (il arrayProtoIndex)) bTrue (arrPushB slotTy emptySlots (lengthSlot fZeroB))

/-- UTF-16 property names have even byte lengths, symbol keys start with
byte 2. No JavaScript property key can address these private slots. -/
def codeKey : B := litB (.bytes (ByteArray.mk #[1]))
def envKey : B := litB (.bytes (ByteArray.mk #[3]))
def ordinaryFnKey : B := litB (.bytes (ByteArray.mk #[4]))
private def constructKindKey : B := litB (.bytes (ByteArray.mk #[24]))
def collectionEntryKey : B := litB (.bytes (ByteArray.mk #[5]))

/-- Internal method identity is fixed by allocation. Neither the presence
of an own "prototype" property nor code availability proves [[Construct]].
A class constructor also has distinct ordinary-call behavior. -/
inductive ConstructKind where
  | callOnly | ordinary | classConstructor | bound

private def ConstructKind.code : ConstructKind → Int
  | .callOnly => 0
  | .ordinary => 1
  | .classConstructor => 2
  | .bound => 3

def withConstructKind (slots : B) (kind : ConstructKind) : B :=
  arrPushB slotTy slots (slotB constructKindKey
    (dataPd (numVB (fofIntB (il kind.code))) bFalse bFalse bFalse))

/-- Read only a private own slot. No property lookup, proxy trap, call,
or evaluation of a constructor body is involved. Missing allocation
evidence is an implementation limitation, never a negative predicate. -/
private def constructKindDef : DefDecl :=
  def1 objTy .int fun obj =>
    let unknown := failB .int "js.refused.constructor-eligibility"
    letB (slotsOf obj) fun slots =>
    letB (call3 "js.heap.find" slots constructKindKey (il 0)) fun idx =>
      iteB (ilt idx (il 0)) unknown <|
      valueCase (pdField (slotPd slots idx) 1) [(3, 1, fun f =>
        [ConstructKind.callOnly, .ordinary, .classConstructor, .bound].foldr (fun k rest =>
          iteB (fcmpB .eq (fst f) (fofIntB (il k.code))) (il k.code) rest) unknown)] unknown

/-- For an already identified function object. This is separate from
IsConstructor, which accepts ordinary constructors as well. -/
def isClassConstructor (obj : B) : B :=
  ieq (call1 "js.heap.constructKind" obj) (il ConstructKind.classConstructor.code)

def isConstructor (v h : B) : B := call2 "js.heap.isConstructor" v h

/-- Proxies have the target's callability, fixed at allocation. Reading
the internal target does not consult the handler or invoke any traps. -/
def isCallable (v h : B) : B := call2 "js.heap.isCallable" v h

private def isCallableDef : DefDecl :=
  def2 vTy heapTy .bool fun v h =>
    refCase v (fun id =>
      letB (objAt id h) fun obj =>
      letB (classOf obj) fun cls =>
        iteB (ieq cls (il 8))
          (isCallable (pdField (slotPd (slotsOf obj) (il 0)) 1) h) (ieq cls (il 2)))
      (iteB (ieq (call1 "js.lib.tag" v) (il 10)) (failB .bool "js.refused.host-callable") bFalse)

/-- A bound function owns immutable, unaddressable slots. Rebinding
creates a fresh wrapper. The target retains the first receiver and the
innermost argument prefix is applied first. -/
private def boundTargetKey : B := litB (.bytes (ByteArray.mk #[25]))
private def boundThisKey : B := litB (.bytes (ByteArray.mk #[26]))
private def boundArgsKey : B := litB (.bytes (ByteArray.mk #[27]))

def boundFunctionSlots (target recv args : B) : B :=
  let slot (key v : B) := slotB key (dataPd v bFalse bFalse bFalse)
  let ss := arrPushB slotTy emptySlots (slot boundTargetKey target)
  let ss := arrPushB slotTy ss (slot boundThisKey recv)
  withConstructKind (arrPushB slotTy ss (slot boundArgsKey args)) .bound

def isBound (obj : B) : B :=
  band (ieq (classOf obj) (il 2))
    (ile (il 0) (call3 "js.heap.find" (slotsOf obj) boundTargetKey (il 0)))

private def readBoundSlot (obj key : B) : B :=
  letB (slotsOf obj) fun ss =>
    letB (call3 "js.heap.find" ss key (il 0)) fun i =>
      iteB (ilt i (il 0)) (failB vTy "js.refused.internal-bound-slot") (pdField (slotPd ss i) 1)

def boundTarget (obj : B) : B := readBoundSlot obj boundTargetKey
def boundThis (obj : B) : B := readBoundSlot obj boundThisKey
def boundArgs (obj : B) : B := readBoundSlot obj boundArgsKey

/-- Both operands are internal argument lists. Their iterators, if any,
have already been consumed during argument evaluation. -/
def prependBound (obj args : B) : B := call2 "js.lib.arrSpread" (boundArgs obj) args

/-- IsConstructor. The proxy's internal method set is fixed from its
target. Reading the immutable target slot is independent of its handler.
Host handles and internal control values carry no constructor evidence. -/
private def isConstructorDef : DefDecl :=
  def2 vTy heapTy .bool fun v h =>
    refCase v (fun id =>
      letB (objAt id h) fun obj =>
      letB (classOf obj) fun cls =>
        iteB (ieq cls (il 8))
          (isConstructor (pdField (slotPd (slotsOf obj) (il 0)) 1) h) <|
        iteB (isBound obj) (isConstructor (boundTarget obj) h) <|
        band (ieq cls (il 2))
          (bnot (ieq (call1 "js.heap.constructKind" obj) (il ConstructKind.callOnly.code))))
      (letB (call1 "js.lib.tag" v) fun tag =>
        let value := [11, 12, 14, 19].foldr (fun i rest => bor (ieq tag (il i)) rest) (ile tag (il 8))
        iteB value bFalse (failB .bool "js.refused.constructor-eligibility"))

/-- The slots with the slot named `key` removed, the order of the others kept. -/
def removeSlot (slots key : B) : B :=
  arrFoldB slotTy (.array slotTy) slots emptySlots
    (lam2 (.array slotTy) slotTy (.array slotTy) fun acc s =>
      caseB s [(2, fun fs => iteB (call2 "js.lib.bytesEq" (fld fs 0) key) acc (arrPushB slotTy acc s))])

/-! ### Keys -/

/-- The accumulated value of the decimal digits of `s` from unit `i`, or -1 at a unit that is not a digit. -/
def idxAcc : DefDecl :=
  def3 .bytes .int .int .int fun s i acc =>
    iteB (ile (ulen s) i) acc
      (letB (uget s i) fun u =>
        iteB (bor (ilt u (il 48)) (ilt (il 57) u)) (il (-1))
          (call3 "js.heap.idxAcc" s (iadd i (il 1)) (iadd (imul acc (il 10)) (isub u (il 48)))))

/-- The array index a key names (a canonical decimal string of a number below 2^32 - 1), or -1. -/
def indexOfKey : DefDecl :=
  def1 .bytes .int fun s =>
    letB (ulen s) fun n =>
      letB (iteB (bor (ieq n (il 0)) (bor (ilt (il 10) n) (band (ilt (il 1) n) (ieq (uget s (il 0)) (il 48)))))
              (il (-1)) (call3 "js.heap.idxAcc" s (il 0) (il 0))) fun r =>
        iteB (ilt (il 4294967294) r) (il (-1)) r

/-- The position of the slot named `key` from position `i` on, or -1. -/
def findSlot : DefDecl :=
  def3 (.array slotTy) .bytes .int .int fun slots key i =>
    iteB (ile (arrLenB slotTy slots) i) (il (-1))
      (caseB (arrGetB slotTy slots i)
        [(2, fun fs => iteB (call2 "js.lib.bytesEq" (fld fs 0) key) i (call3 "js.heap.find" slots key (iadd i (il 1))))])

/-- `SameValue` on the values a property can hold (scalars and references). -/
def sameValue : DefDecl :=
  def2 vTy vTy .bool fun a b =>
    let numSame (x y : B) : B :=
      bor (band (fnanB x) (fnanB y))
        (band (fcmpB .eq x y) (bor (bnot (fcmpB .eq x fZeroB)) (fcmpB .eq (fdiv fOneB x) (fdiv fOneB y))))
    valueCase a
      [ (0, 0, fun _ => valueCase b [(0, 0, fun _ => bTrue)] bFalse),
        (1, 0, fun _ => valueCase b [(1, 0, fun _ => bTrue)] bFalse),
        (2, 1, fun f => valueCase b [(2, 1, fun g => primB .boolEq [fst f, fst g])] bFalse),
        (3, 1, fun f => valueCase b [(3, 1, fun g => numSame (fst f) (fst g))] bFalse),
        (4, 1, fun f => valueCase b [(4, 1, fun g => call2 "js.lib.bytesEq" (fst f) (fst g))] bFalse),
        (13, 1, fun f => valueCase b [(13, 1, fun g => ieq (fst f) (fst g))] bFalse) ]
      (failB .bool "js.refused.object-identity")

/-! ### The heap -/

/-- Shared by the standalone heap and every class table. Collection
prototypes have distinct identities even though all inherit from Object. -/
def realmIndex : Int := 7
def symbolFnIndex : Int := 8
def symbolForIndex : Int := 9
def symbolProtoIndex : Int := 10
def regexpCtorIndex : Int := 11
def regexpProtoIndex : Int := 12
def stringProtoIndex : Int := 13
def firstWellKnown : Nat := 35

def slotsB (xs : List B) : B := xs.foldl (arrPushB slotTy) emptySlots
def wkBytes (name : String) : B := bcat (primB .bytesMake [il 1, litB (.u8 2)]) (strLit name)

def builtinFn (name : String) (arity : Nat) (extra : List B := []) (kind : ConstructKind := .callOnly) : B :=
  objB (il 2) (refVB (il functionProtoIndex)) bTrue (withConstructKind (slotsB (
    [slotB lengthKey (dataPd (numVB (fofIntB (il (Int.ofNat arity)))) bFalse bFalse bTrue),
     slotB (strLit "name") (dataPd (strVB (strLit name)) bFalse bFalse bTrue)] ++ extra)) kind)

private def builtinCtor (name : String) (arity : Nat) (extra : List B) : B :=
  builtinFn name arity extra .ordinary

def wellKnownNames := ["iterator", "match", "matchAll", "replace", "search", "split", "toPrimitive",
  "toStringTag", "hasInstance", "isConcatSpreadable", "species", "unscopables", "asyncIterator"]

def symbolDescriptionKey : B := litB (.bytes (ByteArray.mk #[8]))
def wellKnownKey : B := litB (.bytes (ByteArray.mk #[9]))
def symbolDescriptionGetterIndex : Int := Int.ofNat (firstWellKnown + wellKnownNames.length + 1)

def symbolKeyForIndex : Int := symbolDescriptionGetterIndex + 1
def objectCtorIndex : Int := symbolKeyForIndex + 1
def definePropertyIndex : Int := objectCtorIndex + 1
def getDescriptorIndex : Int := objectCtorIndex + 2
def hasOwnIndex : Int := objectCtorIndex + 3

private def descriptorIntrinsics (valuesIndex getProtoIndex setProtoIndex keysIndex : Int) : List B :=
  let methodSlot (name : String) (id : Int) := slotB (strLit name) (dataPd (refVB (il id)) bTrue bFalse bTrue)
  [builtinFn "keyFor" 1,
   builtinCtor "Object" 1 [slotB (strLit "prototype") (dataPd (refVB (il objectProtoIndex)) bFalse bFalse bFalse),
     methodSlot "defineProperty" definePropertyIndex, methodSlot "getOwnPropertyDescriptor" getDescriptorIndex,
     methodSlot "hasOwn" hasOwnIndex, methodSlot "values" valuesIndex, methodSlot "keys" keysIndex,
     methodSlot "getPrototypeOf" getProtoIndex, methodSlot "setPrototypeOf" setProtoIndex],
   builtinFn "defineProperty" 3, builtinFn "getOwnPropertyDescriptor" 2, builtinFn "hasOwn" 2]

private def wellKnownObjects : List B := wellKnownNames.map fun nm =>
  objB (il 5) (refVB (il symbolProtoIndex)) bTrue (slotsB [
    slotB symbolDescriptionKey (dataPd (strVB (strLit ("Symbol." ++ nm))) bFalse bFalse bFalse),
    slotB wellKnownKey (dataPd (strVB (strLit nm)) bFalse bFalse bFalse)])

private def realmObjects (stringConstructor arrayConstructor functionConstructor reflect : Int) : List B :=
  let methodSlot := fun (name : String) (id : Int) =>
    slotB (strLit name) (dataPd (refVB (il id)) bTrue bFalse bTrue)
  let symbols := wellKnownNames.zipIdx.map fun (nm, i) =>
    slotB (strLit nm) (dataPd (refVB (il (Int.ofNat (firstWellKnown + i)))) bFalse bFalse bFalse)
  [objB (il 0) (refVB (il objectProtoIndex)) bTrue
      (slotsB [methodSlot "globalThis" realmIndex, methodSlot "Symbol" symbolFnIndex, methodSlot "RegExp" regexpCtorIndex,
        methodSlot "Object" objectCtorIndex, methodSlot "String" stringConstructor, methodSlot "Array" arrayConstructor,
        methodSlot "Function" functionConstructor, methodSlot "Reflect" reflect]),
   builtinCtor "Symbol" 0 ([slotB (strLit "prototype") (dataPd (refVB (il symbolProtoIndex)) bFalse bFalse bFalse),
      methodSlot "for" symbolForIndex, methodSlot "keyFor" symbolKeyForIndex] ++ symbols),
   builtinFn "for" 1,
   objB (il 0) (refVB (il objectProtoIndex)) bTrue (slotsB [methodSlot "constructor" symbolFnIndex,
     slotB (strLit "description") (accPd (refVB (il symbolDescriptionGetterIndex)) undefB bFalse bTrue)])]

def regexpSpeciesGetterIndex : Int := Int.ofNat (firstWellKnown + wellKnownNames.length)
def regexpFnFirst : Int := 14
def regexpFnLast : Int := 34
def regexpClass : Int := 16

/-- Accessors read the receiver's actual internal slots on every lookup.
Flags are asked for in the order specified by RegExp.prototype.flags. -/
def regexpFlags : List (String × String) :=
  [("hasIndices","d"), ("global","g"), ("ignoreCase","i"), ("multiline","m"),
   ("dotAll","s"), ("unicode","u"), ("unicodeSets","v"), ("sticky","y")]

def regexpProtocols : List String := ["match", "search", "replace", "split", "matchAll"]

private def regexIntrinsicsAt (sourceGetter : Int) : List B :=
  let data (key : B) (id : Int) := slotB key (dataPd (refVB (il id)) bTrue bFalse bTrue)
  let access (name : String) (id : Int) := slotB (strLit name) (accPd (refVB (il id)) undefB bFalse bTrue)
  let names := "flags" :: regexpFlags.map Prod.fst
  let rx := [data (strLit "constructor") regexpCtorIndex, data (strLit "exec") 14, data (strLit "test") 15] ++
    (names.zipIdx.map fun entry => access entry.1 (26 + Int.ofNat entry.2)) ++ [access "source" sourceGetter] ++
    (regexpProtocols.zipIdx.map fun entry => data (wkBytes entry.1) (16 + Int.ofNat entry.2))
  let strings := regexpProtocols.zipIdx.map fun entry => data (strLit entry.1) (21 + Int.ofNat entry.2)
  let methods (symbol : Bool) := regexpProtocols.map fun name =>
    builtinFn (if symbol then "[Symbol." ++ name ++ "]" else name) (if name == "replace" || name == "split" then 2 else 1)
  [builtinCtor "RegExp" 2 [slotB (strLit "prototype") (dataPd (refVB (il regexpProtoIndex)) bFalse bFalse bFalse),
      slotB (wkBytes "species") (accPd (refVB (il regexpSpeciesGetterIndex)) undefB bFalse bTrue)],
   objB (il 0) (refVB (il objectProtoIndex)) bTrue (slotsB rx),
   objB (il 0) (refVB (il objectProtoIndex)) bTrue (slotsB strings),
   builtinFn "exec" 1, builtinFn "test" 1] ++
  methods true ++ methods false ++ (names.map fun name => builtinFn ("get " ++ name) 0)


def errorProtoStart : Nat := firstWellKnown + wellKnownNames.length + 7
def errorClass : Int := 27
def errorPrototypeNames : List String := ["Error", "RangeError", "TypeError"]

/-- Error objects inherit their name. User code can change the name without
changing the object's identity or its `instanceof` result. -/
def errorIntrinsics : List B := errorPrototypeNames.map fun name =>
  let parent := if name == "Error" then objectProtoIndex else Int.ofNat errorProtoStart
  objB (il 0) (refVB (il parent)) bTrue (slotsB [
    slotB (strLit "name") (dataPd (strVB (strLit name)) bTrue bFalse bTrue),
    slotB (strLit "message") (dataPd (strVB (strLit "")) bTrue bFalse bTrue)])

def errorPrototype (name : B) : B :=
  errorPrototypeNames.zipIdx.foldr (fun (s, i) rest =>
    iteB (call2 "js.lib.bytesEq" name (strLit s)) (il (Int.ofNat (errorProtoStart + i))) rest) (il (-1))

def regexpSourceGetterIndex : Int := Int.ofNat (errorProtoStart + errorIntrinsics.length)
def regexpIteratorClass : Int := 28
def regexpIteratorProtoIndex : Int := regexpSourceGetterIndex + 1
def regexpIteratorNextIndex : Int := regexpIteratorProtoIndex + 1
def stringCtorIndex : Int := regexpIteratorNextIndex + 1
def arrayFlatIndex : Int := stringCtorIndex + 1
def arrayCtorIndex : Int := arrayFlatIndex + 1
def arraySpeciesGetterIndex : Int := arrayCtorIndex + 1
def objectValuesIndex : Int := arraySpeciesGetterIndex + 1
def arrayIsArrayIndex : Int := objectValuesIndex + 1
def hasInstanceIndex : Int := arrayIsArrayIndex + 1
def arrayValuesIndex : Int := hasInstanceIndex + 1
def iteratorProtoIndex : Int := arrayValuesIndex + 1
def iteratorIdentityIndex : Int := iteratorProtoIndex + 1
def arrayIteratorProtoIndex : Int := iteratorIdentityIndex + 1
def arrayIteratorNextIndex : Int := arrayIteratorProtoIndex + 1
def generatorNextIndex : Int := arrayIteratorNextIndex + 1
def generatorThrowIndex : Int := generatorNextIndex + 1
def generatorReturnIndex : Int := generatorThrowIndex + 1
def functionCallIndex : Int := generatorReturnIndex + 1
def functionApplyIndex : Int := functionCallIndex + 1
def functionCtorIndex : Int := functionApplyIndex + 1
def reflectIndex : Int := functionCtorIndex + 1
def reflectApplyIndex : Int := reflectIndex + 1

/-- The same method table supplies the live descriptors, actual builtin
identities and the arities checked by their existing implementations. -/
def reflectMethods : List (String × Nat) :=
  [("get", 2), ("set", 3), ("has", 2), ("deleteProperty", 2), ("ownKeys", 1),
   ("getPrototypeOf", 1), ("setPrototypeOf", 2)]

def reflectMethodIndex (i : Nat) : Int := reflectApplyIndex + 1 + Int.ofNat i
def functionBindIndex : Int := reflectMethodIndex reflectMethods.length
def reflectConstructIndex : Int := functionBindIndex + 1
def objectGetProtoIndex : Int := reflectConstructIndex + 1
def objectSetProtoIndex : Int := objectGetProtoIndex + 1
def objectKeysIndex : Int := objectSetProtoIndex + 1
def arrayPopIndex : Int := objectKeysIndex + 1
def arrayShiftIndex : Int := arrayPopIndex + 1
def arrayUnshiftIndex : Int := arrayShiftIndex + 1
def reflectMethodNames : List String := "apply" :: "construct" :: reflectMethods.map Prod.fst
private def reflectObject : B :=
  let method (name : String) (id : Int) := slotB (strLit name) (dataPd (refVB (il id)) bTrue bFalse bTrue)
  objB (il 0) (refVB (il objectProtoIndex)) bTrue (slotsB (method "apply" reflectApplyIndex :: method "construct" reflectConstructIndex ::
    reflectMethods.zipIdx.map (fun (spec, i) => method spec.1 (reflectMethodIndex i))))

def arrayValuesKey (key : B) : B :=
  bor (call2 "js.lib.bytesEq" key (strLit "values")) (call2 "js.lib.bytesEq" key (wkBytes "iterator"))
def regexIntrinsics : List B := regexIntrinsicsAt regexpSourceGetterIndex

/-- The inherited @@hasInstance is non-writable and non-configurable.
Other unrepresented methods are guarded by missingFunctionMember. -/
def functionPrototype : B :=
  objB (il 2) (refVB (il objectProtoIndex)) bTrue (withConstructKind (slotsB [
    slotB lengthKey (dataPd (numVB fZeroB) bFalse bFalse bTrue),
    slotB (strLit "name") (dataPd (strVB (strLit "")) bFalse bFalse bTrue),
    slotB (strLit "call") (dataPd (refVB (il functionCallIndex)) bTrue bFalse bTrue),
    slotB (strLit "bind") (dataPd (refVB (il functionBindIndex)) bTrue bFalse bTrue),
    slotB (strLit "apply") (dataPd (refVB (il functionApplyIndex)) bTrue bFalse bTrue),
    slotB (wkBytes "hasInstance") (dataPd (refVB (il hasInstanceIndex)) bFalse bFalse bFalse)]) .callOnly)

def intrinsicPrototypes : List B :=
  [ objB (il 0) nullB bTrue (slotsB [
      slotB (strLit "constructor") (dataPd (refVB (il objectCtorIndex)) bTrue bFalse bTrue)]),
    objB (il 1) (refVB (il objectProtoIndex)) bTrue (slotsB [lengthSlot fZeroB,
      slotB (strLit "constructor") (dataPd (refVB (il arrayCtorIndex)) bTrue bFalse bTrue),
      slotB (strLit "flat") (dataPd (refVB (il arrayFlatIndex)) bTrue bFalse bTrue),
      slotB (strLit "pop") (dataPd (refVB (il arrayPopIndex)) bTrue bFalse bTrue),
      slotB (strLit "shift") (dataPd (refVB (il arrayShiftIndex)) bTrue bFalse bTrue),
      slotB (strLit "unshift") (dataPd (refVB (il arrayUnshiftIndex)) bTrue bFalse bTrue),
      slotB (strLit "values") (dataPd (refVB (il arrayValuesIndex)) bTrue bFalse bTrue),
      slotB (wkBytes "iterator") (dataPd (refVB (il arrayValuesIndex)) bTrue bFalse bTrue)]),
    functionPrototype,
    emptyObject (refVB (il objectProtoIndex)), emptyObject (refVB (il objectProtoIndex)),
    emptyObject (refVB (il objectProtoIndex)), emptyObject (refVB (il objectProtoIndex)) ] ++
    realmObjects stringCtorIndex arrayCtorIndex functionCtorIndex reflectIndex ++ regexIntrinsics ++ wellKnownObjects ++
    [builtinFn "get [Symbol.species]" 0, builtinFn "get description" 0] ++ descriptorIntrinsics objectValuesIndex objectGetProtoIndex objectSetProtoIndex objectKeysIndex ++ errorIntrinsics ++
    [builtinFn "get source" 0,
      objB (il 0) (refVB (il objectProtoIndex)) bTrue (slotsB [
        slotB (strLit "next") (dataPd (refVB (il regexpIteratorNextIndex)) bTrue bFalse bTrue)]),
      builtinFn "next" 0,
      builtinCtor "String" 1 [slotB (strLit "prototype") (dataPd (refVB (il stringProtoIndex)) bFalse bFalse bFalse)],
      builtinFn "flat" 0,
      builtinCtor "Array" 1 [slotB (strLit "prototype") (dataPd (refVB (il arrayProtoIndex)) bFalse bFalse bFalse),
        slotB (strLit "isArray") (dataPd (refVB (il arrayIsArrayIndex)) bTrue bFalse bTrue),
        slotB (wkBytes "species") (accPd (refVB (il arraySpeciesGetterIndex)) undefB bFalse bTrue)],
      builtinFn "get [Symbol.species]" 0, builtinFn "values" 1, builtinFn "isArray" 1,
      builtinFn "[Symbol.hasInstance]" 1, builtinFn "values" 0,
      objB (il 0) (refVB (il objectProtoIndex)) bTrue (slotsB [
        slotB (wkBytes "iterator") (dataPd (refVB (il iteratorIdentityIndex)) bTrue bFalse bTrue)]),
      builtinFn "[Symbol.iterator]" 0,
      objB (il 0) (refVB (il iteratorProtoIndex)) bTrue (slotsB [
        slotB (strLit "next") (dataPd (refVB (il arrayIteratorNextIndex)) bTrue bFalse bTrue),
        slotB (wkBytes "toStringTag") (dataPd (strVB (strLit "Array Iterator")) bFalse bFalse bTrue)]),
      builtinFn "next" 0, builtinFn "next" 1, builtinFn "throw" 1, builtinFn "return" 1, builtinFn "call" 1,
      builtinFn "apply" 2,
      builtinCtor "Function" 1 [slotB (strLit "prototype") (dataPd (refVB (il functionProtoIndex)) bFalse bFalse bFalse)],
      reflectObject, builtinFn "apply" 3] ++ reflectMethods.map (fun spec => builtinFn spec.1 spec.2) ++
    [builtinFn "bind" 1, builtinFn "construct" 2, builtinFn "getPrototypeOf" 1, builtinFn "setPrototypeOf" 2,
      builtinFn "keys" 1, builtinFn "pop" 0, builtinFn "shift" 0, builtinFn "unshift" 1]

#guard regexIntrinsics.length == firstWellKnown - 11
#guard intrinsicPrototypes.length == arrayUnshiftIndex.toNat + 1

def startDef : DefDecl :=
  { params := 0, ty := heapTy
    body := (heapB (intrinsicPrototypes.foldl (arrPushB objTy) (arrEmptyB objTy))).run }

/-- Add an object; answers a reference to it. -/
def allocDef : DefDecl :=
  def2 objTy heapTy resTy fun o h =>
    caseB h [(1, fun fs => resB (refVB (arrLenB objTy (fld fs 0))) (heapB (arrPushB objTy (fld fs 0) o)))]

/-- Attach identity at the creation of a fresh native error with a message.
An existing reference (including a rethrow), normal result or non-error
throw passes through unchanged. Only fresh completions may enter this
adapter. Catching a value can never itself allocate a new exception. -/
def materializeErrorDef : DefDecl :=
  def2 vTy heapTy resTy fun result h =>
    let same := resB result h
    valueCase result [(9, 1, fun marker =>
      valueCase (fst marker) [(8, 2, fun fields =>
        letB (errorPrototype (fst fields)) fun proto =>
          iteB (ilt proto (il 0)) (failB resTy "js.refused.error-prototype") <|
          let own := slotB (strLit "message") (dataPd (strVB (fld fields 1)) bTrue bFalse bTrue)
          let obj := objB (il errorClass) (refVB proto) bTrue (slotsB [own])
          resCase (call2 "js.heap.alloc" obj h) fun ref next => resB (throwVB ref) next)] same)] same

/-- `OrdinaryObjectCreate(proto)`: an empty ordinary object whose prototype is `proto` (`null` or a `ref`). -/
def newObjectDef : DefDecl :=
  def2 vTy heapTy resTy fun proto h => callN "js.heap.alloc" [emptyObject proto, h]

/-- Object.create, without a descriptor map. Preserve the prototype reference
itself, including null. A heap symbol has identity but is still a primitive.
Never manufacture an identity for a host handle or a value-only record. -/
def objectCreateDef : DefDecl :=
  def2 vTy heapTy resTy fun proto h =>
    let make := call2 "js.heap.newObject" proto h
    let bad (description : B) := resB (throwVB (errVB (strLit "TypeError")
      (bcat (strLit "Object prototype may only be an Object or null: ") description))) h
    let invalid := bad (call1 "js.lib.toStr" proto)
    valueCase proto [
      (0, 0, fun _ => invalid), (1, 0, fun _ => make), (2, 1, fun _ => invalid),
      (3, 1, fun _ => invalid), (4, 1, fun _ => invalid), (14, 1, fun _ => invalid),
      (13, 1, fun fs =>
        letB (objAt (fst fs) h) fun o =>
        iteB (ieq (classOf o) (il 5))
          (let desc := pdField (slotPd (slotsOf o) (il 0)) 1
           bad (bcat (strLit "Symbol(") (bcat
             (valueCase desc [(0, 0, fun _ => strLit ""), (4, 1, fun s => fst s)]
               (failB .bytes "js.refused.symbol-description")) (strLit ")"))))
          make)]
      (failB resTy "js.refused.prototype-identity")

/-- OrdinaryHasInstance for the intrinsic Object and Function constructors.
Even a non-callable object can inherit from Function.prototype. A null
prototype, a proxy, or a changed ancestor must be observed on the live heap.
Only the value model's unescaped objects have a known default ancestry. -/
def intrinsicInstanceDef : DefDecl :=
  def3 vTy .int heapTy .bool fun v target h =>
    let ordinary := ieq target (il objectProtoIndex)
    valueCase v [
      (0, 0, fun _ => bFalse), (1, 0, fun _ => bFalse), (2, 1, fun _ => bFalse),
      (3, 1, fun _ => bFalse), (4, 1, fun _ => bFalse), (14, 1, fun _ => bFalse),
      (5, 1, fun _ => ordinary), (6, 1, fun _ => ordinary), (7, 1, fun _ => ordinary),
      (8, 2, fun _ => ordinary), (11, 1, fun _ => ordinary), (12, 1, fun _ => ordinary),
      (19, 1, fun _ => ordinary),
      (13, 1, fun fs =>
        iteB (ieq (classOf (objAt (fst fs) h)) (il 5)) bFalse
          (call3 "js.heap.protoHas" target (fst fs) h))]
      (failB .bool "js.refused.host-prototype")

/-- `ArrayCreate(0)`. -/
def newArrayDef : DefDecl :=
  def1 heapTy resTy fun h => callN "js.heap.alloc" [emptyArrayObject, h]

/-- An elision in a fresh array literal advances its length without
defining an own index or consulting an inherited setter. -/
private def elideDef : DefDecl :=
  def2 vTy heapTy resTy fun src h =>
    let invalid := failB resTy "js.refused.array-elision"
    refCase src (fun id =>
      iteB (ieq (classOf (objAt id h)) (il 1))
        (letB (iadd (call2 "js.heap.arrLength" id h) (il 1)) fun n =>
          resCase (call3 "js.heap.arrSetLength" id (valuePd (numVB (fofIntB n))) h) fun ok h1 =>
            iteB (bor (isTrueV ok) (call1 "js.lib.isThrown" ok)) (resB ok h1) invalid)
        invalid) invalid

/-- The own data properties of a fresh dense array. Keep the numeric names
and the exotic length descriptor common to literals and built-in results. -/
def arraySlots (vals : B) : B :=
  arrFoldB vTy (.array slotTy) vals (arrPushB slotTy emptySlots (lengthSlot (fofIntB (arrLenB vTy vals))))
    (lam2 (.array slotTy) vTy (.array slotTy) fun acc el =>
      arrPushB slotTy acc
        (slotB (call1 "js.lib.numToStr" (fofIntB (isub (arrLenB slotTy acc) (il 1)))) (dataPd el bTrue bTrue bTrue)))

/-- An array whose elements are the values of an array of values (an array literal without holes or spreads). -/
def arrayFromDef : DefDecl :=
  def2 (.array vTy) heapTy resTy fun vals h =>
    callN "js.heap.alloc" [objB (il 1) (refVB (il arrayProtoIndex)) bTrue (arraySlots vals), h]

def getPrototypeOfDef : DefDecl :=
  def2 .int heapTy vTy fun id h =>
    letB (objAt id h) fun o =>
      -- BoundFunctionCreate copies a known target prototype, including Object.prototype.
      -- An unsupported callable (e.g. a generator) carries no parent evidence.
      iteB (band (ieq (classOf o) (il 2)) (band (bnot (bor (ieq id (il functionProtoIndex)) (isBound o)))
        (refCase (protoOf o) (fun p => ieq p (il objectProtoIndex)) bFalse)))
        (failB vTy "js.refused.function-property") (protoOf o)

/-- Whether the object `target` is on the prototype chain of the object `id` (not `id` itself): the loop of
`OrdinaryHasInstance` and of `OrdinarySetPrototypeOf`. -/
def protoHasDef : DefDecl :=
  def3 .int .int heapTy .bool fun target id h =>
    refCase (call2 "js.heap.getPrototypeOfOrd" id h)
      (fun p => iteB (ieq p target) bTrue (callN "js.heap.protoHas" [target, p, h])) bFalse

/-- `[[SetPrototypeOf]]` (ordinary): the new prototype is `null` or a `ref`. Answers the boolean. -/
def setPrototypeOfDef : DefDecl :=
  defN [.int, vTy, heapTy] resTy (args3 fun id v h =>
    letB (objAt id h) fun o =>
      iteB (call2 "js.heap.sameValue" v (protoOf o)) (resB tV h)
        (iteB (bnot (extOf o)) (resB fV h)
          (iteB (refCase v (fun p => bor (ieq p id) (callN "js.heap.protoHas" [id, p, h])) bFalse)
            (resB fV h)
            (resB tV (setObjAt id (withProto o v) h)))))

/-- `[[PreventExtensions]]`. -/
def preventExtensionsDef : DefDecl :=
  def2 .int heapTy heapTy fun id h =>
    setObjAt id (caseB (objAt id h) [(4, fun fs => objB (fld fs 0) (fld fs 1) bFalse (fld fs 3))]) h

/-! ### Own properties -/

/-- Class 2 holds callable objects. Missing slots for unrepresented built-ins
cannot be reported as absent, including through aliases and computed keys.
Own slots (for example a class's real prototype) still win. -/
private def hiddenPrototype (id o key : B) : B :=
  band (ieq (classOf o) (il 2))
    (band (call2 "js.lib.bytesEq" key (strLit "prototype"))
      (bnot (bor (ieq id (il functionProtoIndex)) (isBound o))))

private def missingFunctionMember (id o key : B) (ty : Ty) (fallback : B) : B :=
  iteB (ieq (classOf o) (il 2))
    (iteB (["caller", "arguments", "constructor", "toString"].foldr
      (fun name rest => bor (call2 "js.lib.bytesEq" key (strLit name)) rest) (hiddenPrototype id o key))
      (failB ty "js.refused.function-property") fallback) fallback

/-- The prototypes model identity and ancestry only. Missing built-in
descriptors cannot be observed as absent, replaced or enumerated. -/
private def checkPrototype (id : B) (ty : Ty) (body : B) : B :=
  iteB (band (ile (il setProtoIndex) id) (ile id (il weakMapProtoIndex)))
    (failB ty "js.refused.collection-prototype-property") body

/-- Object.prototype owns these non-enumerable properties. Their presence
is known even when the descriptor and function value are not represented. -/
def objectProtoNames : List String :=
  ["__defineGetter__", "__defineSetter__", "hasOwnProperty", "__lookupGetter__", "__lookupSetter__",
   "isPrototypeOf", "propertyIsEnumerable", "toString", "valueOf", "__proto__", "toLocaleString"]

private def objectMemberDef : DefDecl :=
  def1 .bytes .bool fun key =>
    objectProtoNames.foldr (fun name rest => bor (call2 "js.lib.bytesEq" key (strLit name)) rest) bFalse

/-- Array.prototype stores length, constructor, flat, values and @@iterator explicitly. The
remaining ECMA-262 methods and well-known symbols are implicit descriptors.
Use the same private key encoding as the symbol heap. -/
private def arrayMemberDef : DefDecl :=
  def1 .bytes .bool fun key =>
    let names := ["at", "concat", "copyWithin", "fill", "find", "findIndex",
      "findLast", "findLastIndex", "lastIndexOf", "push", "reverse",
      "slice", "sort", "splice", "includes", "indexOf", "join", "keys", "entries",
      "forEach", "filter", "flatMap", "map", "every", "some", "reduce", "reduceRight",
      "toReversed", "toSorted", "toSpliced", "with", "toLocaleString", "toString"]
    let symbol (name : String) :=
      call2 "js.lib.bytesEq" key (bcat (primB .bytesMake [il 1, litB (.u8 2)]) (strLit name))
    iteB (ieq (imod (primB .bytesLen [key]) (il 2)) (il 1))
      (symbol "unscopables")
      (names.foldr (fun name rest => bor (call2 "js.lib.bytesEq" key (strLit name)) rest) bFalse)

private def implicitArrayMember (id key : B) : B :=
  band (ieq id (il arrayProtoIndex)) (call1 "js.heap.arrayMember" key)

private def implicitMember (id key : B) : B :=
  band (ieq id (il objectProtoIndex)) (call1 "js.heap.objectMember" key)

private def isErrorPrototype (id : B) : B :=
  band (ile (il (Int.ofNat errorProtoStart)) id)
    (ilt id (il (Int.ofNat (errorProtoStart + errorIntrinsics.length))))

/-- The standard name/message descriptors are represented. The stack and
the functions on Error prototypes cannot be observed as absent. -/
private def checkErrorMember (id key h : B) (ty : Ty) (body : B) : B :=
  let gap := iteB (isErrorPrototype id)
    (bor (call2 "js.lib.bytesEq" key (strLit "constructor"))
         (call2 "js.lib.bytesEq" key (strLit "toString")))
    (iteB (call2 "js.lib.bytesEq" key (strLit "stack")) (ieq (classOf (objAt id h)) (il errorClass)) bFalse)
  iteB gap (failB ty "js.refused.error-property") body

/-- Incomplete intrinsic descriptors are not evidence of absence. Limit
the exposed realm view to the bindings and surfaces implemented here. -/
private def realmMemberDef : DefDecl :=
  def2 .int .bytes .bool fun id key =>
    let named (xs : List String) := xs.foldr (fun n r => bor (call2 "js.lib.bytesEq" key (strLit n)) r) bFalse
    iteB (ieq id (il realmIndex)) (named ["globalThis", "Symbol", "RegExp", "Object", "String", "Array", "Function", "Reflect"]) <|
    iteB (ieq id (il reflectIndex)) (named reflectMethodNames) <|
    let ctor := [functionCtorIndex, symbolFnIndex, stringCtorIndex, objectCtorIndex, arrayCtorIndex, regexpCtorIndex].foldr
      (fun i rest => bor (ieq id (il i)) rest) bFalse
    iteB (band ctor (named ["call", "apply", "bind"])) bTrue <|
    iteB (ieq id (il functionCtorIndex)) (named ["prototype", "name", "length"]) <|
    iteB (ieq id (il symbolFnIndex)) (named (["for","keyFor","prototype","name","length"] ++ wellKnownNames)) <|
    iteB (ieq id (il iteratorProtoIndex))
      (bor (named ["next","return","throw"]) (call2 "js.lib.bytesEq" key (wkBytes "iterator"))) <|
    iteB (ieq id (il regexpIteratorProtoIndex)) (named ["next"]) <|
    iteB (ieq id (il stringCtorIndex)) (named ["prototype","name","length"]) <|
    iteB (ieq id (il arrayCtorIndex)) (bor (named ["prototype","name","length","isArray"])
        (bor (call2 "js.lib.bytesEq" key (wkBytes "species")) (call2 "js.lib.bytesEq" key (wkBytes "hasInstance")))) <|
    iteB (ieq id (il objectCtorIndex)) (named ["defineProperty","getOwnPropertyDescriptor","hasOwn","values","keys","getPrototypeOf","setPrototypeOf","prototype","name","length"]) <|
    iteB (ieq id (il symbolProtoIndex)) (bnot (bor (named ["valueOf","toString"])
      (bor (call2 "js.lib.bytesEq" key (wkBytes "toPrimitive")) (call2 "js.lib.bytesEq" key (wkBytes "toStringTag"))))) <|
    iteB (ieq id (il regexpCtorIndex)) (bor (named ["prototype","name","length"])
        (call2 "js.lib.bytesEq" key (wkBytes "species"))) <|
    iteB (ieq id (il regexpProtoIndex)) (bnot (named ["toString","compile"])) <|
    iteB (ieq id (il stringProtoIndex)) (named regexpProtocols) bTrue

private def checkRealmMember (id key : B) (ty : Ty) (body : B) : B :=
  iteB (bor (ieq id (il iteratorProtoIndex)) (bor (ieq id (il reflectIndex)) (ieq id (il functionCtorIndex))))
    (iteB (call2 "js.heap.realmMember" id key) body (failB ty "js.refused.incomplete-intrinsic-property")) <|
  iteB (bor (bor (bor (ieq id (il stringCtorIndex)) (ieq id (il arrayCtorIndex))) (ieq id (il regexpIteratorProtoIndex)))
    (bor (ieq id (il objectCtorIndex)) (band (ile (il realmIndex) id) (ile id (il stringProtoIndex)))))
    (iteB (call2 "js.heap.realmMember" id key) body (failB ty "js.refused.incomplete-intrinsic-property")) body

private def checkObjectMember (id key h : B) (ty : Ty) (body : B) : B :=
  checkRealmMember id key ty <|
  checkErrorMember id key h ty <|
  iteB (implicitMember id key) (failB ty "js.refused.object-prototype-property")
    (iteB (implicitArrayMember id key) (failB ty "js.refused.array-prototype-property") body)

/-- `[[GetOwnProperty]]`: the complete descriptor, or the empty descriptor when the property is absent. -/
def getOwnDef : DefDecl :=
  defN [.int, .bytes, heapTy] pdTy (args3 fun id key h =>
    checkPrototype id pdTy <|
    checkObjectMember id key h pdTy <|
    letB (slotsOf (objAt id h)) fun slots =>
      letB (call3 "js.heap.find" slots key (il 0)) fun idx =>
        iteB (ilt idx (il 0))
          (iteB (hiddenPrototype id (objAt id h) key)
            (failB pdTy "js.refused.function-property") pdNone)
          (slotPd slots idx))

/-- Whether the change `desc` is allowed on the existing property `cur` (`ValidateAndApplyPropertyDescriptor`, step 4). -/
def pdAllowedDef : DefDecl :=
  def2 pdTy pdTy .bool fun cur desc =>
    withPd cur fun cs => withPd desc fun ds =>
      let curAcc := fld cs 4
      let descAcc := bor (fld ds 4) (fld ds 6)
      let generic := bnot (bor (bor (fld ds 0) (fld ds 2)) descAcc)
      let differs (a b : B) : B := bnot (call2 "js.heap.sameValue" a b)
      iteB (fld cs 11) bTrue
        (iteB (band (fld ds 10) (fld ds 11)) bFalse
          (iteB (band (fld ds 8) (bnot (primB .boolEq [fld ds 9, fld cs 9]))) bFalse
            (iteB (band (bnot generic) (bnot (primB .boolEq [descAcc, curAcc]))) bFalse
              (iteB curAcc
                (band (bnot (band (fld ds 4) (differs (fld ds 5) (fld cs 5))))
                  (bnot (band (fld ds 6) (differs (fld ds 7) (fld cs 7)))))
                (iteB (fld cs 3) bTrue
                  (band (bnot (band (fld ds 2) (fld ds 3)))
                    (bnot (band (fld ds 0) (differs (fld ds 1) (fld cs 1))))))))))

/-- The descriptor stored after applying `desc` to `cur`, converting between data and accessor as the specification does. -/
def pdApplyDef : DefDecl :=
  def2 pdTy pdTy pdTy fun cur desc =>
    withPd cur fun cs => withPd desc fun ds =>
      let curAcc := fld cs 4
      let descData := bor (fld ds 0) (fld ds 2)
      let descAcc := bor (fld ds 4) (fld ds 6)
      mergePd
        (iteB (band curAcc descData) (dataPd undefB bFalse (fld cs 9) (fld cs 11))
          (iteB (band (bnot curAcc) descAcc) (accPd undefB undefB (fld cs 9) (fld cs 11)) cur))
        desc

/-- `OrdinaryDefineOwnProperty`. Answers the boolean. -/
def ordDefineDef : DefDecl :=
  defN [.int, .bytes, pdTy, heapTy] resTy (args4 fun id key pd h =>
    letB (objAt id h) fun o =>
      letB (slotsOf o) fun slots =>
        letB (call3 "js.heap.find" slots key (il 0)) fun idx =>
          iteB (ilt idx (il 0))
            (iteB (bnot (extOf o)) (resB fV h)
              (resB tV (setObjAt id (withSlots o (arrPushB slotTy slots (slotB key (completePd pd)))) h)))
            (letB (slotPd slots idx) fun cur =>
              iteB (call2 "js.heap.pdAllowed" cur pd)
                (resB tV (setObjAt id
                  (withSlots o (primB (.arrSet slotTy) [slots, idx, slotB key (call2 "js.heap.pdApply" cur pd)])) h))
                (resB fV h)))

/-- The length of an array object. -/
def arrLengthDef : DefDecl :=
  def2 .int heapTy .int fun id h =>
    valueCase (pdField (callN "js.heap.getOwn" [id, lengthKey, h]) 1)
      [(3, 1, fun f => ftoIntB (fst f))] (il 0)

/-- The largest array index of the slots that is at least `from_`, or -1. -/
def maxIndexDef : DefDecl :=
  def2 (.array slotTy) .int .int fun slots from_ =>
    arrFoldB slotTy .int slots (il (-1))
      (lam2 .int slotTy .int fun acc s =>
        caseB s [(2, fun fs =>
          letB (call1 "js.heap.indexOf" (fld fs 0)) fun ix =>
            iteB (band (ile from_ ix) (ilt acc ix)) ix acc)])

/-- The deletion loop of `ArraySetLength`: remove the elements from the end down to `newLen`; on a non-configurable
element stop, set the length just above it and answer `false`. Then restore `writable` if it was asked to be false. -/
def arrTrimDef : DefDecl :=
  defN [.int, .int, .bool, heapTy] resTy (args4 fun id newLen newWritable h =>
    letB (call2 "js.heap.maxIndex" (slotsOf (objAt id h)) newLen) fun m =>
      iteB (ilt m (il 0))
        (iteB newWritable (resB tV h)
          (resCase (callN "js.heap.ordDefine" [id, lengthKey, writablePd bFalse, h]) fun _ h2 => resB tV h2))
        (letB (call1 "js.lib.numToStr" (fofIntB m)) fun key =>
          letB (objAt id h) fun o =>
            letB (call3 "js.heap.find" (slotsOf o) key (il 0)) fun idx =>
              iteB (pdField (slotPd (slotsOf o) idx) 11)
                (callN "js.heap.arrTrim"
                  [id, newLen, newWritable, setObjAt id (withSlots o (removeSlot (slotsOf o) key)) h])
                (resCase (callN "js.heap.ordDefine"
                    [id, lengthKey, valuePd (numVB (fofIntB (iadd m (il 1)))), h]) fun _ h2 =>
                  iteB newWritable (resB fV h2)
                    (resCase (callN "js.heap.ordDefine" [id, lengthKey, writablePd bFalse, h2]) fun _ h3 =>
                      resB fV h3))))

/-- `ArraySetLength` for a descriptor whose value is the valid length `newLen`. -/
def arrSetLen2Def : DefDecl :=
  defN [.int, pdTy, .int, heapTy] resTy (args4 fun id pd newLen h =>
    letB (mergePd pd (valuePd (numVB (fofIntB newLen)))) fun newPd =>
      letB (callN "js.heap.arrLength" [id, h]) fun oldLen =>
        iteB (ile oldLen newLen) (callN "js.heap.ordDefine" [id, lengthKey, newPd, h])
          (iteB (bnot (pdField (callN "js.heap.getOwn" [id, lengthKey, h]) 3)) (resB fV h)
            (letB (bnot (band (pdField pd 2) (bnot (pdField pd 3)))) fun newWritable =>
              resCase (callN "js.heap.ordDefine"
                  [id, lengthKey, iteB newWritable newPd (mergePd newPd (writablePd bTrue)), h]) fun ok h2 =>
                iteB (isTrueV ok) (callN "js.heap.arrTrim" [id, newLen, newWritable, h2]) (resB fV h2))))

/-- `ArraySetLength`: a value that is not a valid array length is a `RangeError`; a value that is not a number is the runtime
refusal `js.refused.array-length-coercion` (the coercions of `ToUint32` are not modelled here). -/
def arrSetLengthDef : DefDecl :=
  defN [.int, pdTy, heapTy] resTy (args3 fun id pd h =>
    iteB (bnot (pdField pd 0)) (callN "js.heap.ordDefine" [id, lengthKey, pd, h])
      (valueCase (pdField pd 1)
        [(3, 1, fun f =>
          letB (fst f) fun x =>
            iteB (band (fcmpB .ge x fZeroB) (band (fcmpB .le x (fl 0x41EFFFFFFFE00000)) (fcmpB .eq (fofIntB (ftoIntB x)) x)))
              (callN "js.heap.arrSetLen2" [id, pd, ftoIntB x, h])
              (resB (throwVB (errVB (strLit "RangeError") (strLit "Invalid array length"))) h))]
        (failB resTy "js.refused.array-length-coercion")))

/-- The array exotic `[[DefineOwnProperty]]`. -/
def arrDefineDef : DefDecl :=
  defN [.int, .bytes, pdTy, heapTy] resTy (args4 fun id key pd h =>
    iteB (call2 "js.lib.bytesEq" key lengthKey) (callN "js.heap.arrSetLength" [id, pd, h])
      (letB (call1 "js.heap.indexOf" key) fun ix =>
        iteB (ilt ix (il 0)) (callN "js.heap.ordDefine" [id, key, pd, h])
          (letB (callN "js.heap.arrLength" [id, h]) fun oldLen =>
            iteB (band (ile oldLen ix) (bnot (pdField (callN "js.heap.getOwn" [id, lengthKey, h]) 3))) (resB fV h)
              (resCase (callN "js.heap.ordDefine" [id, key, pd, h]) fun ok h2 =>
                iteB (bnot (isTrueV ok)) (resB fV h2)
                  (iteB (ile oldLen ix)
                    (resCase (callN "js.heap.ordDefine"
                      [id, lengthKey, valuePd (numVB (fofIntB (iadd ix (il 1)))), h2]) fun _ h3 => resB tV h3)
                    (resB tV h2))))))

/-- `[[DefineOwnProperty]]`. Answers the boolean (or a thrown `RangeError` for an invalid array length). -/
def defineOwnDef : DefDecl :=
  defN [.int, .bytes, pdTy, heapTy] resTy (args4 fun id key pd h =>
    checkPrototype id resTy <|
    checkObjectMember id key h resTy <|
    letB (classOf (objAt id h)) fun cls =>
    -- The collection's slots are exclusively private entries. Reject own
    -- property definitions through any alias, including a Reflect receiver.
    iteB (hasCollectionEntries cls) (failB resTy "js.refused.collection-own-property") <|
    iteB (ieq cls (il 1)) (callN "js.heap.arrDefine" [id, key, pd, h])
      (callN "js.heap.ordDefine" [id, key, pd, h]))

/-- `CreateDataProperty`. -/
def createDataPropertyDef : DefDecl :=
  defN [.int, .bytes, vTy, heapTy] resTy (args4 fun id key v h =>
    callN "js.heap.defineOwn" [id, key, dataPd v bTrue bTrue bTrue, h])

/-- Dense array construction places index i in slot i+1 after length.
Treat that position only as a hint. Check the live full property key,
and fall back to the ordinary search for holes, deletions, reordering
or non-index keys. Both Get and HasProperty still see the descriptor. -/
private def findOwnSlot (obj key : B) : B :=
  letB (slotsOf obj) fun slots =>
    let scan := call3 "js.heap.find" slots key (il 0)
    iteB (band (ieq (classOf obj) (il 1)) (ilt (il 1) (arrLenB slotTy slots)))
      (letB (iadd (call1 "js.heap.indexOf" key) (il 1)) fun hint =>
        iteB (band (ilt (il 0) hint) (ilt hint (arrLenB slotTy slots)))
          (caseB (arrGetB slotTy slots hint)
            [(2, fun fs => iteB (call2 "js.lib.bytesEq" (fld fs 0) key) hint scan)])
          scan) scan

/-- HasOwnProperty never walks the prototype chain or invokes a getter.
Only fully represented ordinary descriptors can prove absence. In particular
an exotic object may run a trap, and shared prototypes omit built-in slots. -/
def hasOwnDef : DefDecl :=
  defN [vTy, vTy, heapTy] vTy (args3 fun v k h =>
    let refused := failB vTy "js.refused.own-descriptor"
    iteB (call1 "js.lib.isNullish" v)
      (throwVB (errVB (strLit "TypeError") (strLit "Cannot convert undefined or null to object")))
      (letB (call2 "js.heap.toKeyH" k h) fun key =>
        let indexed (len : B) := boolVB <| bor (call2 "js.lib.bytesEq" key lengthKey)
          (letB (call1 "js.heap.indexOf" key) fun idx => band (ile (il 0) idx) (ilt idx len))
        valueCase v [
          (2, 1, fun _ => fV), (3, 1, fun _ => fV),
          (4, 1, fun f => indexed (ulen (fst f))),
          (5, 1, fun f => indexed (arrLenB vTy (fst f))),
          (6, 1, fun f => boolVB (arrFoldB propTy .bool (fst f) bFalse
            (lam2 .bool propTy .bool fun seen p =>
              caseB p [(2, fun fields => bor seen (call2 "js.lib.bytesEq" (fst fields) key))]))),
          (13, 1, fun f =>
            let id := fst f
            letB (objAt id h) fun obj =>
              checkRealmMember id key vTy <|
              checkErrorMember id key h vTy <|
              iteB (ieq (classOf obj) (il 5)) fV <|
              iteB (bor (ile id (il weakMapProtoIndex))
                (band (ilt (il 2) (classOf obj)) (bnot (ieq (classOf obj) (il errorClass))))) refused
                (iteB (ile (il 0) (findOwnSlot obj key)) tV
                  (iteB (band (ieq (classOf obj) (il 2))
                    (bor (call2 "js.lib.bytesEq" key lengthKey)
                         (call2 "js.lib.bytesEq" key (strLit "name"))))
                    refused (missingFunctionMember id obj key vTy fV))))] refused))

/-- `[[HasProperty]]`. -/
def hasPropertyDef : DefDecl :=
  defN [.int, .bytes, heapTy] .bool (args3 fun id key h =>
    checkPrototype id .bool <|
    checkRealmMember id key .bool <|
    checkErrorMember id key h .bool <|
    iteB (bor (implicitMember id key) (implicitArrayMember id key)) bTrue <|
    letB (objAt id h) fun o =>
      iteB (ile (il 0) (findOwnSlot o key)) bTrue
        (missingFunctionMember id o key .bool
          (refCase (call2 "js.heap.getPrototypeOfOrd" id h) (fun p => callN "js.heap.hasProperty" [p, key, h]) bFalse)))

/-- `[[Get]]` (`OrdinaryGet`): `get id key receiver call heap`. -/
def getDef : DefDecl :=
  defN [.int, .bytes, vTy, callTy, heapTy] resTy (args5 fun id key rcv call h =>
    checkPrototype id resTy <|
    checkObjectMember id key h resTy <|
    letB (objAt id h) fun o =>
      letB (slotsOf o) fun slots =>
        letB (findOwnSlot o key) fun idx =>
          iteB (ilt idx (il 0))
            (missingFunctionMember id o key resTy
              (refCase (call2 "js.heap.getPrototypeOfOrd" id h) (fun p => callN "js.heap.get" [p, key, rcv, call, h]) (resB undefB h)))
            (withPd (slotPd slots idx) fun ds =>
              iteB (fld ds 4)
                (valueCase (fld ds 5) [(0, 0, fun _ => resB undefB h)] (callN "js.heap.callWith" [call, fld ds 5, rcv, arrVB (arrEmptyB vTy), h]))
                (resB (fld ds 1) h)))

/-- Apply the invoker (named so that the generated code stays readable). -/
def callWithDef : DefDecl :=
  defN [callTy, vTy, vTy, vTy, heapTy] resTy (args5 fun call f rcv arg h => app4B call f rcv arg h)

/-- Steps 3 to 5 of `OrdinarySet` on the receiver: `setOnReceiver key v receiver heap`. -/
def setOnReceiverDef : DefDecl :=
  defN [.bytes, vTy, vTy, heapTy] resTy (args4 fun key v rcv h =>
    refCase rcv (fun rid =>
      letB (callN "js.heap.getOwn" [rid, key, h]) fun cur =>
        iteB (bnot (bor (pdField cur 0) (pdField cur 4)))
          (callN "js.heap.createDataProperty" [rid, key, v, h])
          (iteB (bor (pdField cur 4) (bnot (pdField cur 3))) (resB fV h)
            (callN "js.heap.defineOwn" [rid, key, valuePd v, h]))) (resB fV h))

/-- `[[Set]]` (`OrdinarySet`): `set id key value receiver call heap`; answers the boolean. -/
def setDef : DefDecl :=
  defN [.int, .bytes, vTy, vTy, callTy, heapTy] resTy (args6 fun id key v rcv call h =>
    checkPrototype id resTy <|
    -- A write to an inherited writable method creates an own receiver
    -- property. Never install an implicit descriptor on the prototype.
    iteB (implicitArrayMember id key)
      (iteB (band (extOf (objAt id h))
          (bnot (call2 "js.lib.bytesEq" key (bcat (primB .bytesMake [il 1, litB (.u8 2)]) (strLit "unscopables")))))
        (callN "js.heap.setOnReceiver" [key, v, rcv, h])
        (failB resTy "js.refused.array-prototype-property")) <|
    checkObjectMember id key h resTy <|
    letB (objAt id h) fun o =>
      letB (slotsOf o) fun slots =>
        letB (call3 "js.heap.find" slots key (il 0)) fun idx =>
          iteB (ilt idx (il 0))
            (refCase (call2 "js.heap.getPrototypeOfOrd" id h) (fun p => callN "js.heap.set" [p, key, v, rcv, call, h])
              (callN "js.heap.setOnReceiver" [key, v, rcv, h]))
            (withPd (slotPd slots idx) fun ds =>
              iteB (fld ds 4)
                (valueCase (fld ds 7) [(0, 0, fun _ => resB fV h)]
                  (resCase (callN "js.heap.callWith" [call, fld ds 7, rcv, arrVB (arrPushB vTy (arrEmptyB vTy) v), h]) fun r h2 =>
                    iteB (call1 "js.lib.isThrown" r) (resB r h2) (resB tV h2)))
                (iteB (fld ds 3) (callN "js.heap.setOnReceiver" [key, v, rcv, h]) (resB fV h))))

/-- The TypeError completion of a rejected strict-mode write of `key` to a plain object (V8's messages): a read-only data
property, or an add to a non-extensible object. Any other rejection stays the runtime refusal `js.refused.assignment-failure`
(an array, an accessor without a setter, a property inherited from the prototype chain). -/
def rejectedWriteDef : DefDecl :=
  defN [.int, .bytes, heapTy] resTy (args3 fun id key h =>
    letB (objAt id h) fun o =>
      letB (call3 "js.heap.find" (slotsOf o) key (il 0)) fun ix =>
        let typeErr (msg : B) : B := conB valueId 9 [conB valueId 8 [strLit "TypeError", msg]]
        let inheritedGetter := band (ilt ix (il 0))
          (band (ieq (classOf o) (il regexpClass)) (call2 "js.heap.sameValue" (protoOf o) (refVB (il regexpProtoIndex))))
        iteB inheritedGetter
          (letB (call3 "js.heap.getOwnOrd" (il regexpProtoIndex) key h) fun pd =>
            iteB (band (pdField pd 4) (call2 "js.lib.seq" (pdField pd 7) undefB))
              (call2 "js.heap.materializeError" (typeErr (bcat (strLit "Cannot set property ")
                (bcat key (strLit " of [object Object] which has only a getter")))) h)
              (failB resTy "js.refused.assignment-failure")) <|
        iteB (band (ieq (classOf o) (il regexpClass)) (call2 "js.lib.bytesEq" key (strLit "lastIndex")))
          (call2 "js.heap.materializeError" (typeErr (strLit "Cannot assign to read only property 'lastIndex' of object '[object RegExp]'")) h) <|
        iteB (ieq (classOf o) (il 0))
          (iteB (ilt ix (il 0))
            (iteB (extOf o) (failB resTy "js.refused.assignment-failure")
              (resB (typeErr (bcat (strLit "Cannot add property ") (bcat key (strLit ", object is not extensible")))) h))
            (letB (slotPd (slotsOf o) ix) fun pd =>
              iteB (band (pdField pd 2) (bnot (pdField pd 3)))
                (resB (typeErr (bcat (strLit "Cannot assign to read only property '") (bcat key (strLit "' of object '#<Object>'")))) h)
                (failB resTy "js.refused.assignment-failure")))
          (failB resTy "js.refused.assignment-failure"))

/-- The strict-mode assignment `o.key = v`: the boolean `true`, a thrown completion from a setter, a TypeError completion for
a write that a frozen object or a non-extensible one rejects (`rejectedWriteDef`), or the runtime refusal of any other rejection. -/
def putDef : DefDecl :=
  defN [.int, .bytes, vTy, callTy, heapTy] resTy (args5 fun id key v call h =>
    resCase (callN "js.heap.set" [id, key, v, refVB id, call, h]) fun r h2 =>
      iteB (bor (call1 "js.lib.isThrown" r) (isTrueV r)) (resB r h2)
        (iteB (ieq (classOf (objAt id h2)) (il 8)) (callN "js.proxy.rejected" [id, key, h2])
          (callN "js.heap.rejectedWrite" [id, key, h2])))

/-- `Object.freeze`'s pass over the own properties from index `i` (`OrdinaryDefineOwnProperty` with `{configurable: false}`
and, for a data property, `{writable: false}`): the heap after it. -/
def freezeGoDef : DefDecl :=
  defN [.int, .int, heapTy] heapTy (fun
    | [id, i, h] =>
      letB (slotsOf (objAt id h)) fun slots =>
        iteB (ile (arrLenB slotTy slots) i) h
          (caseB (arrGetB slotTy slots i) [(2, fun fs =>
            let key := fld fs 0
            let pd := slotPd slots i
            let dataPd := pdB [bFalse, undefB, bTrue, bFalse, bFalse, undefB, bFalse, undefB, bFalse, bFalse, bTrue, bFalse]
            let accPd := pdB [bFalse, undefB, bFalse, bFalse, bFalse, undefB, bFalse, undefB, bFalse, bFalse, bTrue, bFalse]
            resCase (callN "js.heap.defineOwn" [id, key, iteB (bor (pdField pd 4) (pdField pd 6)) accPd dataPd, h]) fun _ h2 =>
              callN "js.heap.freezeGo" [id, iadd i (il 1), h2])])
    | _ => failB heapTy "js.refused.internal-arity")

/-- `Object.freeze(v)`: a plain object or an array is made non-extensible and all its own properties non-configurable (and the
data ones non-writable); any other value is itself. Answers the value and the heap. -/
def freezeDef : DefDecl :=
  defN [vTy, heapTy] resTy (args2 fun v h =>
    refCase v (fun id =>
      letB (classOf (objAt id h)) fun cls =>
      letB (callN "js.heap.preventExtensions" [id, h]) fun h1 =>
      -- Object.freeze never freezes a collection's internal entry list.
      resB v (iteB (hasCollectionEntries cls) h1
        (callN "js.heap.freezeGo" [id, il 0, h1])))
      (resB v h))

/-- `[[Delete]]` (ordinary). -/
def deleteDef : DefDecl :=
  defN [.int, .bytes, heapTy] resTy (args3 fun id key h =>
    checkPrototype id resTy <|
    checkObjectMember id key h resTy <|
    -- Only the named prototype descriptors represented as live slots
    -- may be deleted. Unknown intrinsic members remain fail-closed.
    let explicitKey := bor (arrayValuesKey key) <| bor (call2 "js.lib.bytesEq" key lengthKey)
      (bor (call2 "js.lib.bytesEq" key (strLit "constructor")) (call2 "js.lib.bytesEq" key (strLit "flat")))
    iteB (band (ieq id (il arrayProtoIndex))
      (band (bor (bnot (ieq (imod (primB .bytesLen [key]) (il 2)) (il 0))) (ilt (call1 "js.heap.indexOf" key) (il 0)))
        (bnot explicitKey)))
      (failB resTy "js.refused.array-prototype-property") <|
    letB (objAt id h) fun o =>
      letB (call3 "js.heap.find" (slotsOf o) key (il 0)) fun idx =>
        -- Ordinary functions have a nonconfigurable own prototype even
        -- when the prototype value itself is unsupported.
        let absent := iteB (band (call2 "js.lib.bytesEq" key (strLit "prototype"))
            (ile (il 0) (call3 "js.heap.find" (slotsOf o) ordinaryFnKey (il 0))))
          (resB fV h) (missingFunctionMember id o key resTy (resB tV h))
        iteB (ilt idx (il 0)) absent
          (iteB (pdField (slotPd (slotsOf o) idx) 11)
            (resB tV (setObjAt id (withSlots o (removeSlot (slotsOf o) key)) h))
            (resB fV h)))

/-- The smallest array index of the slots greater than `prev`, or -1. -/
def nextIndexDef : DefDecl :=
  def2 (.array slotTy) .int .int fun slots prev =>
    arrFoldB slotTy .int slots (il (-1))
      (lam2 .int slotTy .int fun acc s =>
        caseB s [(2, fun fs =>
          letB (call1 "js.heap.indexOf" (fld fs 0)) fun ix =>
            iteB (band (ilt prev ix) (bor (ilt acc (il 0)) (ilt ix acc))) ix acc)])

/-- The index keys above `prev` in ascending order, appended to `acc`. -/
def idxKeysDef : DefDecl :=
  def3 (.array slotTy) .int (.array vTy) (.array vTy) fun slots prev acc =>
    letB (call2 "js.heap.nextIndex" slots prev) fun m =>
      iteB (ilt m (il 0)) acc
        (call3 "js.heap.idxKeys" slots m (arrPushB vTy acc (strVB (call1 "js.lib.numToStr" (fofIntB m)))))

/-- A symbol key is an unforgeable internal encoding. Resolve it to
the original value, never to the description or a new symbol. Metadata
has no matching symbol, so it cannot appear in the result. -/
def decodedKeyDef : DefDecl :=
  def3 .bytes .int heapTy vTy fun key i h =>
    letB (caseB h [(1, fun fs => arrLenB objTy (fld fs 0))]) fun n =>
      iteB (ile n i) undefB <|
      let next := call3 "js.heap.decodedKey" key (iadd i (il 1)) h
      iteB (ieq (classOf (objAt i h)) (il 5))
        (iteB (call2 "js.lib.bytesEq" key (call2 "js.heap.toKeyH" (refVB i) h)) (refVB i) next) next

/-- [[OwnPropertyKeys]] orders indices, then strings, then symbols.
String and symbol insertion orders are independent. -/
def ownKeysDef : DefDecl :=
  def2 .int heapTy vTy fun id h =>
    -- Never expose internal slots or an incomplete descriptor list.
    iteB (bor (ieq id (il iteratorProtoIndex)) (ieq id (il reflectIndex)))
      (failB vTy "js.refused.incomplete-intrinsic-keys") <|
    iteB (bor (band (ile (il realmIndex) id) (ile id (il stringProtoIndex))) (ieq (classOf (objAt id h)) (il 5)))
      (failB vTy "js.refused.incomplete-intrinsic-keys") <|
    checkPrototype id vTy <|
    iteB (bor (isErrorPrototype id) (ieq (classOf (objAt id h)) (il errorClass)))
      (failB vTy "js.refused.error-property") <|
    iteB (ieq id (il objectProtoIndex)) (failB vTy "js.refused.object-prototype-property") <|
    iteB (ieq id (il arrayProtoIndex)) (failB vTy "js.refused.array-prototype-property") <|
    iteB (band (ieq (classOf (objAt id h)) (il 2)) (bnot (isBound (objAt id h))))
      (failB vTy "js.refused.function-property") <|
    letB (slotsOf (objAt id h)) fun slots =>
      let stringKey (key : B) := ieq (imod (primB .bytesLen [key]) (il 2)) (il 0)
      letB (arrFoldB slotTy (.array vTy) slots (call3 "js.heap.idxKeys" slots (il (-1)) (arrEmptyB vTy))
        (lam2 (.array vTy) slotTy (.array vTy) fun acc s =>
          caseB s [(2, fun fs =>
            let key := fld fs 0
            iteB (band (stringKey key) (ilt (call1 "js.heap.indexOf" key) (il 0)))
              (arrPushB vTy acc (strVB key)) acc)])) fun strings =>
      arrVB (arrFoldB slotTy (.array vTy) slots strings
        (lam2 (.array vTy) slotTy (.array vTy) fun acc s =>
          caseB s [(2, fun fs =>
            let key := fld fs 0
            iteB (bor (stringKey key) (ile (primB .bytesLen [key]) (il 1))) acc <|
            letB (call3 "js.heap.decodedKey" key (il (Int.ofNat firstWellKnown)) h) fun v =>
              iteB (call2 "js.lib.seq" v undefB) acc (arrPushB vTy acc v))]))

/-! ### Reads, writes and literals for the translation -/

/-- The reference that the next allocation answers. -/
def nextRefDef : DefDecl :=
  def1 heapTy vTy fun h => caseB h [(1, fun fs => refVB (arrLenB objTy (fld fs 0)))]

/-- The heap with one more empty ordinary object (the object literal `{}`), whose reference is `nextRef` of the old heap. -/
def allocObjectDef : DefDecl :=
  def1 heapTy heapTy fun h =>
    caseB h [(1, fun fs => heapB (arrPushB objTy (fld fs 0) (emptyObject (refVB (il objectProtoIndex)))))]

/-- The heap with one more empty array (the array literal `[]`). -/
def allocArrayDef : DefDecl :=
  def1 heapTy heapTy fun h => caseB h [(1, fun fs => heapB (arrPushB objTy (fld fs 0) emptyArrayObject))]

/-- The descriptor of an object literal's getter (enumerable, configurable): the get half only; a setter of the same name
is defined by its own descriptor, which leaves the get half as it is. -/
def literalGetterPd (g : B) : B := pdB [bFalse, undefB, bFalse, bFalse, bTrue, g, bFalse, undefB, bTrue, bTrue, bTrue, bTrue]

/-- The descriptor of an object literal's setter (enumerable, configurable): the set half only. -/
def literalSetterPd (s : B) : B := pdB [bFalse, undefB, bFalse, bFalse, bFalse, undefB, bTrue, s, bTrue, bTrue, bTrue, bTrue]

/-- A getter of an object literal, defined on the literal at `r` (`CreateDataProperty`-style: it replaces a property of the
same name). -/
def initGetterDef : DefDecl :=
  defN [vTy, .bytes, vTy, heapTy] heapTy (args4 fun r key g h =>
    refCase r (fun id => resCase (callN "js.heap.defineOwn" [id, key, literalGetterPd g, h]) fun _ h2 => h2)
      (failB heapTy "js.refused.internal-literal"))

/-- A setter of an object literal (see `initGetterDef`). -/
def initSetterDef : DefDecl :=
  defN [vTy, .bytes, vTy, heapTy] heapTy (args4 fun r key f h =>
    refCase r (fun id => resCase (callN "js.heap.defineOwn" [id, key, literalSetterPd f, h]) fun _ h2 => h2)
      (failB heapTy "js.refused.internal-literal"))

/-- `CreateDataProperty` of a property of a fresh literal (it cannot fail on an extensible object); the new heap. -/
def initPropDef : DefDecl :=
  defN [vTy, .bytes, vTy, heapTy] heapTy (args4 fun r key v h =>
    refCase r (fun id => resCase (callN "js.heap.createDataProperty" [id, key, v, h]) fun _ h2 => h2)
      (failB heapTy "js.refused.internal-literal"))

/-- The special colon form in an object literal acts on a fresh,
unobservable receiver. Primitives other than null leave its parent alone.
Computed keys and shorthand properties use CreateDataProperty instead. -/
def initProtoDef : DefDecl :=
  def3 vTy vTy heapTy heapTy fun r v h =>
    let unknown := failB heapTy "js.refused.prototype-identity"
    refCase r (fun id =>
      let install := setObjAt id (withProto (objAt id h) v) h
      valueCase v [
        (0, 0, fun _ => h), (1, 0, fun _ => install), (2, 1, fun _ => h),
        (3, 1, fun _ => h), (4, 1, fun _ => h), (14, 1, fun _ => h),
        (13, 1, fun f => iteB (ieq (classOf (objAt (fst f) h)) (il 5)) h install)] unknown)
      unknown

/-- The invoker of expression positions: a getter or a setter would run user code that may allocate and write, which an
expression cannot thread, so reaching one is a named runtime refusal. -/
def noCallDef : DefDecl :=
  defN [vTy, vTy, vTy, heapTy] resTy (fun _ => failB resTy "js.refused.accessor-call")

/-- `ToPropertyKey` of a string or a number (a number is on the exact domain of `numToStr`). -/
def toKeyDef : DefDecl :=
  def1 vTy .bytes fun v =>
    valueCase v [(4, 1, fun f => fst f), (3, 1, fun f => call1 "js.lib.numToStr" (fst f))]
      (failB .bytes "js.refused.property-key")

/-- The property key of a symbol (the object of class 5 at `id`): the byte `2` then its index as text. A string key is a
whole number of UTF-16 units, so every byte length of a string key is even and the length of this one is odd: no string
names the same property. -/
def symKeyDef : DefDecl :=
  defN [.int] .bytes (fun
    | [id] => bcat (primB .bytesMake [il 1, litB (.u8 2)]) (call1 "js.lib.numToStr" (fofIntB id))
    | _ => failB .bytes "js.refused.internal-arity")

/-- `ToPropertyKey` with the heap: a symbol is its `symKey`, any other reference is refused (its string form needs
`toString`), a string or a number as `js.heap.toKey` reads it. -/
def toKeyHDef : DefDecl :=
  defN [vTy, heapTy] .bytes (args2 fun k h =>
    refCase k
      (fun id => iteB (ieq (classOf (objAt id h)) (il 5))
        -- a well-known symbol (`Symbol.iterator`, WG-6638) is keyed by its name: the byte `2`, then the name
        (letB (call3 "js.heap.find" (slotsOf (objAt id h)) wellKnownKey (il 0)) fun wi =>
          iteB (ilt wi (il 0)) (callN "js.heap.symKey" [id])
            (valueCase (pdField (slotPd (slotsOf (objAt id h)) wi) 1)
              [(4, 1, fun f => bcat (primB .bytesMake [il 1, litB (.u8 2)]) (fst f))] (failB .bytes "js.refused.property-key")))
        (failB .bytes "js.refused.property-key"))
      (call1 "js.heap.toKey" k))

/-- A reference keeps its runtime array brand even if its prototype changes.
The prototype test instead follows the actual chain. IsArray on a proxy
recurses on its target, without invoking a getPrototypeOf trap. -/
def arrayTestDef : DefDecl :=
  defN [vTy, .bool, heapTy] .bool (args3 fun v byProto h =>
    refCase v (fun id =>
      iteB byProto (call3 "js.heap.protoHas" (il arrayProtoIndex) id h)
        (letB (objAt id h) fun o =>
          iteB (ieq (classOf o) (il 8))
            (call3 "js.heap.arrayTest" (pdField (slotPd (slotsOf o) (il 0)) 1) bFalse h)
            (ieq (classOf o) (il 1))))
      (valueCase v [(5, 1, fun _ => bTrue)] bFalse))

/-- `typeof` with the heap: a function object is `"function"`, a symbol `"symbol"`, any other reference `"object"`. -/
def typeOfHDef : DefDecl :=
  defN [vTy, heapTy] .bytes (args2 fun v h =>
    refCase v
      (fun id => letB (classOf (objAt id h)) fun cls =>
        iteB (ieq cls (il 2)) (strLit "function") (iteB (ieq cls (il 5)) (strLit "symbol")
          -- a proxy is a function exactly when its target is
          (iteB (band (ieq cls (il 8)) (isCallable v h)) (strLit "function") (strLit "object"))))
      (call1 "js.lib.typeOf" v))

/-- `o.key` where `o` is a reference (the heap's property) or a value (the value model's property). -/
def getVDef : DefDecl :=
  defN [vTy, .bytes, heapTy] vTy (args3 fun v key h =>
    refCase v
      (fun id => resCase (callN "js.heap.get" [id, key, refVB id, refB "js.heap.noCall", h]) fun r _ => r)
      (call2 "js.lib.getProp" v key))

/-- `o[k]` where `o` is a reference or a value. -/
def getElemDef : DefDecl :=
  defN [vTy, vTy, heapTy] vTy (args3 fun v k h =>
    refCase v
      (fun id => resCase (callN "js.heap.get"
        [id, callN "js.heap.toKeyH" [k, h], refVB id, refB "js.heap.noCall", h]) fun r _ => r)
      (call2 "js.lib.idxGet" v k))

/-- A fresh array value (what `map`, `filter` and the like answer) given an identity: allocated on the heap as an array
object with the same elements. Any other value is answered as it is. -/
def promoteDef : DefDecl :=
  defN [vTy, heapTy] resTy (args2 fun v h =>
    valueCase v
      [ (5, 1, fun fs =>
          caseB h [(1, fun hs =>
            letB (arrFoldB vTy (.array slotTy) (fst fs)
              (arrPushB slotTy emptySlots (lengthSlot (fofIntB (arrLenB vTy (fst fs)))))
              (lam2 (.array slotTy) vTy (.array slotTy) fun acc el =>
                arrPushB slotTy acc (slotB (call1 "js.lib.numToStr" (fofIntB (isub (arrLenB slotTy acc) (il 1))))
                  (dataPd el bTrue bTrue bTrue)))) fun slots =>
            resB (refVB (arrLenB objTy (fld hs 0)))
              (heapB (arrPushB objTy (fld hs 0)
                (objB (il 1) (refVB (il arrayProtoIndex)) bTrue slots)))) ]) ]
      (resB v h))

/-- Test the current heap at each index. A callback can delete a later element, add
one below the initial length, or leave a present property whose value is undefined.
The dense value representation has every index. `find` intentionally uses Get alone. -/
private def indexPresent (src i h : B) : B :=
  refCase src (fun id => call3 "js.heap.hasProperty" id (call1 "js.lib.numToStr" (fofIntB i)) h) bTrue

/-- A hole must not become a present undefined when moving to a dense array.
Only a consumer with explicit Get semantics may materialize that value. -/
private def denseElement (src i h : B) : B :=
  iteB (indexPresent src i h) (call3 "js.heap.iterAt" src (fofIntB i) h)
    (failB vTy "js.refused.sparse-array-conversion")

/-- The elements of the array object `src` from index `i` to `n`, appended to `acc`. -/
def toArrGoDef : DefDecl :=
  defN [vTy, .int, .int, heapTy, .array vTy] (.array vTy) (fun
    | [src, i, n, h, acc] =>
      iteB (ile n i) acc
        (callN "js.heap.toArrGo" [src, iadd i (il 1), n, h,
          arrPushB vTy acc (denseElement src i h)])
    | _ => failB (.array vTy) "js.refused.internal-arity")

/-- A reference to an array as the array value of its elements (what the value-model methods read); any other value as is. -/
def toArrDef : DefDecl :=
  defN [vTy, heapTy] vTy (args2 fun v h =>
    refCase v (fun _ => arrVB (callN "js.heap.toArrGo"
      [v, il 0, ftoIntB (call2 "js.heap.iterLen" v h), h, arrEmptyB vTy])) v)

/-! ### Closures and cells -/

/-- A closure: a function object (class 2) holding the number of its definition and the array of the values it
captured. Answers its reference. -/
def allocClosureDef : DefDecl :=
  defN [.f64, vTy, heapTy] resTy (args3 fun code env h =>
    caseB h [(1, fun hs =>
      resB (refVB (arrLenB objTy (fld hs 0)))
        (heapB (arrPushB objTy (fld hs 0)
          (objB (il 2) (refVB (il objectProtoIndex)) bTrue
            (arrPushB slotTy (arrPushB slotTy emptySlots (slotB codeKey (dataPd (numVB code) bFalse bFalse bFalse)))
              (slotB envKey (dataPd env bFalse bFalse bFalse)))))))])

/-- The number of the definition of a closure object, or -1 for any other object. -/
def closureCodeDef : DefDecl :=
  defN [.int, heapTy] .int (args2 fun id h =>
    valueCase (pdField (callN "js.heap.getOwn" [id, codeKey, h]) 1) [(3, 1, fun f => ftoIntB (fst f))] (il (-1)))

/-- The captured values of a closure object. -/
def closureEnvDef : DefDecl :=
  defN [.int, heapTy] vTy (args2 fun id h => pdField (callN "js.heap.getOwn" [id, envKey, h]) 1)

/-- A heap cell: an ordinary object with one slot, the value of a captured variable that is assigned. -/
def newCellDef : DefDecl :=
  defN [vTy, heapTy] resTy (args2 fun v h =>
    caseB h [(1, fun hs =>
      resB (refVB (arrLenB objTy (fld hs 0)))
        (heapB (arrPushB objTy (fld hs 0)
          (objB (il 0) (refVB (il objectProtoIndex)) bTrue
            (arrPushB slotTy emptySlots (slotB (strLit "v") (dataPd v bTrue bTrue bTrue)))))))])

/-! ### Array methods taking a function value -/

def packArgs (xs : List B) : B := arrVB (xs.foldl (arrPushB vTy) (arrEmptyB vTy))
def pack2 (a b : B) : B := packArgs [a, b]
def pack3 (a b c : B) : B := packArgs [a, b, c]

/-- Even an empty array checks its callback. The invoker handles the specific
implementation (including a refused body) only when an index is visited. -/
private def withCallback (f h body : B) : B :=
  iteB (refCase f (fun id => ieq (classOf (objAt id h)) (il 2)) bFalse)
    body (failB resTy "js.refused.not-callable")

/-- After proving that the receiver's direct parent is Array.prototype,
check the actual inherited intrinsic and exclude any installed override.
HasProperty itself is true for the implicit descriptor. -/
def arrayIntrinsic (obj key h : B) : B :=
  letB (objAt (il arrayProtoIndex) h) fun parent =>
  letB (findOwnSlot parent key) fun idx =>
    band (ilt (findOwnSlot obj key) (il 0))
      (iteB (arrayValuesKey key)
        (iteB (ilt idx (il 0)) bFalse <|
          withPd (slotPd (slotsOf parent) idx) fun fields =>
            band (fld fields 0)
              (refCase (fld fields 1) (fun id => ieq id (il arrayValuesIndex)) bFalse))
        (band (call1 "js.heap.arrayMember" key) (ilt idx (il 0))))

/-- Resolve a built-in method before arguments run. Ordinary method overrides
and non-array receivers cannot be dispatched by the name of a library fold. -/
def hofReceiverDef : DefDecl :=
  defN [vTy, .bytes, heapTy] vTy (args3 fun src key h =>
    let no := failB vTy "js.refused.array-method-receiver"
    refCase src (fun id =>
      letB (objAt id h) fun o =>
        iteB (band (ieq (classOf o) (il 1))
          (band (refCase (protoOf o) (fun p => ieq p (il arrayProtoIndex)) bFalse)
            (arrayIntrinsic o key h))) src no)
      (valueCase src [(5, 1, fun _ => src)]
        (iteB (call1 "js.lib.isNullish" src) (call2 "js.lib.checkNullish" src key) no)))

/-- Append the evaluated arguments in order, then perform the final
length write even for zero arguments. A setter or failed write must never
be silently converted into an ordinary data-property append. -/
private def appendGoDef : DefDecl :=
  defN [.int, .array vTy, .int, .int, heapTy] resTy (args5 fun id items i len h =>
    let done := numVB (fofIntB len)
    let put (key v : B) := callN "js.heap.put" [id, key, v, refB "js.heap.noCall", h]
    iteB (ile (arrLenB vTy items) i)
      (resCase (put lengthKey done) fun result h' =>
        resB (iteB (call1 "js.lib.isThrown" result) result done) h')
      (resCase (put (call1 "js.lib.numToStr" (fofIntB len)) (arrGetB vTy items i)) fun result h' =>
        iteB (call1 "js.lib.isThrown" result) (resB result h')
          (callN "js.heap.appendGo" [id, items, iadd i (il 1), iadd len (il 1), h'])))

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
    ieq (arrLenB slotTy (slotsOf op)) (il 0),
    ieq (arrLenB slotTy (slotsOf ap)) (il 5),
    ieq (call3 "js.heap.find" (slotsOf ap) lengthKey (il 0)) (il 0),
    ieq (call3 "js.heap.find" (slotsOf ap) (strLit "constructor") (il 0)) (il 1),
    ieq (call3 "js.heap.find" (slotsOf ap) (strLit "flat") (il 0)) (il 2),
    ieq (call3 "js.heap.find" (slotsOf ap) (strLit "values") (il 0)) (il 3),
    ieq (call3 "js.heap.find" (slotsOf ap) (wkBytes "iterator") (il 0)) (il 4),
    ieq (call3 "js.heap.find" slots lengthKey (il 0)) (il 0),
    pdField (slotPd slots (il 0)) 3].foldr band bTrue
  iteB plain
    (letB (primB (.arrSet slotTy) [slots, il 0, lengthSlot (fofIntB finish)]) fun start =>
     letB (arrFoldB vTy (.array slotTy) items start
       (lam2 (.array slotTy) vTy (.array slotTy) fun acc v =>
         let i := iadd len (isub (arrLenB slotTy acc) (arrLenB slotTy slots))
         arrPushB slotTy acc (slotB (call1 "js.lib.numToStr" (fofIntB i)) (dataPd v bTrue bTrue bTrue)))) fun out =>
       resB (numVB (fofIntB finish)) (setObjAt id (withSlots obj out) h))
    (callN "js.heap.appendGo" [id, items, il 0, len, h])

/-- An array method is resolved before argument evaluation. Use its
original receiver and current length, never a rebound local or a copy. -/
private def appendArgsDef : DefDecl :=
  defN [vTy, vTy, heapTy] resTy (args3 fun src items h =>
    refCase src (fun id =>
      valueCase items [(5, 1, fun fs =>
        appendArray id (fst fs) h)]
        (failB resTy "js.refused.internal-arity"))
      (failB resTy "js.refused.alias-mutation"))

/-- ForEach has no species or output array. Map and filter live with
the species-producing operations in JsRealmDispatch. -/
def forEachGoDef : DefDecl :=
  defN [vTy, vTy, .int, .int, heapTy] resTy (args5 fun src f i n h =>
    let next (heap : B) := callN "js.heap.forEachGo" [src, f, iadd i (il 1), n, heap]
    iteB (ile n i) (resB undefB h) <|
    iteB (bnot (indexPresent src i h)) (next h) <|
    letB (call3 "js.heap.iterAt" src (fofIntB i) h) fun el =>
    resCase (callN "js.heap.invoke" [f, undefB, pack3 el (numVB (fofIntB i)) src, h]) fun v h2 =>
      iteB (call1 "js.lib.isThrown" v) (resB v h2) (next h2))

def forEachFDef : DefDecl :=
  def3 vTy vTy heapTy resTy fun src f h =>
    letB (call2 "js.heap.iterLen" src h) fun len =>
      withCallback f h (callN "js.heap.forEachGo" [src, f, il 0, ftoIntB len, h])

/-- With no initial value, the first present element seeds the accumulator.
An explicit undefined is an initial value. The callback's fourth argument
is the original source, including its heap identity. -/
def reduceGoDef : DefDecl :=
  defN [vTy, vTy, .int, .int, heapTy, vTy, .bool] resTy (fun
    | [src, f, i, n, h, acc, seeded] =>
      let next (h' a ready : B) := callN "js.heap.reduceGo" [src, f, iadd i (il 1), n, h', a, ready]
      iteB (ile n i)
        (iteB seeded (resB acc h)
          (resB (throwVB (errVB (strLit "TypeError") (strLit "Reduce of empty array with no initial value"))) h))
        (iteB (indexPresent src i h)
          (letB (call3 "js.heap.iterAt" src (fofIntB i) h) fun el =>
            iteB seeded
              (resCase (callN "js.heap.invoke" [f, undefB, packArgs [acc, el, numVB (fofIntB i), src], h]) fun v h2 =>
                iteB (call1 "js.lib.isThrown" v) (resB v h2) (next h2 v bTrue))
              (next h el bTrue))
          (next h acc seeded))
    | _ => failB resTy "js.refused.internal-arity")

def reduceFDef : DefDecl :=
  defN [vTy, vTy, vTy, .bool, heapTy] resTy (args5 fun src f init seeded h =>
    letB (call2 "js.heap.iterLen" src h) fun len =>
      withCallback f h (callN "js.heap.reduceGo" [src, f, il 0, ftoIntB len, h, init, seeded]))

/-- `find(pred, thisArg)`: the length is read once, the elements are read at every step (as `Array.prototype.find`,
ECMA-262 23.1.3.9, reads them), the predicate is called with `thisArg` and (element, index, array), and the first
element it answers truthy for is the answer; none is `undefined`. -/
def findGoDef : DefDecl :=
  defN [vTy, vTy, vTy, .int, .int, heapTy] resTy (fun
    | [src, f, th, i, n, h] =>
      iteB (ile n i) (resB undefB h)
        (letB (call3 "js.heap.iterAt" src (fofIntB i) h) fun el =>
          resCase (callN "js.heap.invoke" [f, th, pack3 el (numVB (fofIntB i)) src, h]) fun v h2 =>
            iteB (call1 "js.lib.isThrown" v) (resB v h2)
              (iteB (call1 "js.lib.truthyVal" v) (resB el h2)
                (callN "js.heap.findGo" [src, f, th, iadd i (il 1), n, h2])))
    | _ => failB resTy "js.refused.internal-arity")

def findFDef : DefDecl :=
  defN [vTy, vTy, vTy, heapTy] resTy (args4 fun src f th h =>
    letB (call2 "js.heap.iterLen" src h) fun len =>
      withCallback f h (callN "js.heap.findGo" [src, f, th, il 0, ftoIntB len, h]))

/-! ### `sort` -/

/-- Whether the element `a` comes after `x` (`a > x` by the comparator, or by `ToString` when there is none), as a
value; a thrown completion of the comparator is the answer. -/
def sortAfterDef : DefDecl :=
  defN [vTy, vTy, vTy, heapTy] resTy (fun
    | [a, x, f, h] =>
      iteB (call2 "js.lib.seq" f undefB)
        (resB (boolVB (call2 "js.lib.strLt" (call1 "js.lib.toStr" x) (call1 "js.lib.toStr" a))) h)
        (resCase (callN "js.heap.invoke" [f, undefB, pack2 a x, h]) fun v h2 =>
          iteB (call1 "js.lib.isThrown" v) (resB v h2)
            (resB (boolVB (fcmpB .lt fZeroB (call1 "js.lib.toNumber" v))) h2))
    | _ => failB resTy "js.refused.internal-arity")

/-- The position, from `i` down, where `x` goes in the sorted `acc`: after the last element that is not after it. -/
def sortPosDef : DefDecl :=
  defN [.array vTy, vTy, vTy, .int, heapTy] resTy (fun
    | [acc, x, f, i, h] =>
      iteB (ile i (il 0)) (resB (numVB (fofIntB (il 0))) h)
        (resCase (callN "js.heap.sortAfter" [arrGetB vTy acc (isub i (il 1)), x, f, h]) fun v h2 =>
          iteB (call1 "js.lib.isThrown" v) (resB v h2)
            (iteB (isTrueV v) (callN "js.heap.sortPos" [acc, x, f, isub i (il 1), h2])
              (resB (numVB (fofIntB i)) h2)))
    | _ => failB resTy "js.refused.internal-arity")

/-- `acc` with `x` inserted at position `i`. -/
def insertAtDef : DefDecl :=
  defN [.array vTy, .int, vTy] (.array vTy) (fun
    | [acc, i, x] =>
      letB (arrFoldB vTy (.array vTy) acc (arrEmptyB vTy)
        (lam2 (.array vTy) vTy (.array vTy) fun a e =>
          arrPushB vTy (iteB (ieq (arrLenB vTy a) i) (arrPushB vTy a x) a) e)) fun r =>
        iteB (ieq (arrLenB vTy acc) i) (arrPushB vTy r x) r
    | _ => failB (.array vTy) "js.refused.internal-arity")

/-- A stable insertion sort of the elements `i` to `n` of `src` into `acc`. -/
def sortGoDef : DefDecl :=
  defN [vTy, vTy, .int, .int, heapTy, .array vTy] resTy (fun
    | [src, f, i, n, h, acc] =>
      iteB (ile n i) (resB (arrVB acc) h)
        (letB (call3 "js.heap.iterAt" src (fofIntB i) h) fun el =>
          resCase (callN "js.heap.sortPos" [acc, el, f, arrLenB vTy acc, h]) fun pv h2 =>
            iteB (call1 "js.lib.isThrown" pv) (resB pv h2)
              (callN "js.heap.sortGo" [src, f, iadd i (il 1), n, h2,
                callN "js.heap.insertAt" [acc, valueCase pv [(3, 1, fun fs => ftoIntB (fst fs))] (il 0), el]]))
    | _ => failB resTy "js.refused.internal-arity")

/-- The sorted elements written back to the array, from index `i`. -/
def sortBackDef : DefDecl :=
  defN [vTy, .array vTy, .int, heapTy] resTy (fun
    | [arr, sorted, i, h] =>
      iteB (ile (arrLenB vTy sorted) i) (resB undefB h)
        (resCase (callN "js.heap.putElem" [arr, numVB (fofIntB i), arrGetB vTy sorted i, h]) fun _ h2 =>
          callN "js.heap.sortBack" [arr, sorted, iadd i (il 1), h2])
    | _ => failB resTy "js.refused.internal-arity")

/-- `a.sort(f)` (or `a.sort()`) on an array object: stable, in place, answers the array. -/
def sortFDef : DefDecl :=
  defN [vTy, vTy, heapTy] resTy (args3 fun src f h =>
    refCase src
      (fun _ =>
        resCase (callN "js.heap.sortGo" [src, f, il 0, ftoIntB (call2 "js.heap.iterLen" src h), h, arrEmptyB vTy]) fun v h2 =>
          iteB (call1 "js.lib.isThrown" v) (resB v h2)
            (resCase (callN "js.heap.sortBack" [src, valueCase v [(5, 1, fun fs => fst fs)] (arrEmptyB vTy), il 0, h2]) fun _ h3 =>
              resB src h3))
      (failB resTy "js.refused.alias-mutation"))

/-! ### The boundary between heap functions and value functions -/

/-- The elements `i` to `n` of the array object `v`, demoted, appended to `acc`. -/
def demoteElemsDef : DefDecl :=
  defN [vTy, .int, .int, heapTy, .int, .array vTy] (.array vTy) (fun
    | [v, i, n, h, d, acc] =>
      iteB (ile n i) acc
        (callN "js.heap.demoteElems" [v, iadd i (il 1), n, h, d,
          arrPushB vTy acc (callN "js.heap.demote" [denseElement v i h, h, isub d (il 1)])])
    | _ => failB (.array vTy) "js.refused.internal-arity")

/-- A reference read into the value model, to the depth `d`: an array object as an array value, an ordinary object as a
record of its enumerable data properties; a function object stays a reference. Other values are as they are. -/
def demoteDef : DefDecl :=
  defN [vTy, heapTy, .int] vTy (args3 fun v h d =>
    refCase v
      (fun id =>
        iteB (ile d (il 0)) (failB vTy "js.refused.object-depth")
          (letB (classOf (objAt id h)) fun cls =>
            iteB (ieq cls (il 1))
              (arrVB (callN "js.heap.demoteElems" [v, il 0, ftoIntB (call2 "js.heap.iterLen" v h), h, d, arrEmptyB vTy]))
              (iteB (ieq cls (il 0))
                -- an enumerable accessor (a getter or a setter of an object literal) has no value to demote: named refusal
                (letB (arrFoldB slotTy .int (slotsOf (objAt id h)) (il 0)
                    (lam2 .int slotTy .int fun n s =>
                      caseB s [(2, fun fs =>
                        withPd (fld fs 1) fun ps =>
                          iteB (band (fld ps 8) (band (fld ps 9) (bor (fld ps 4) (fld ps 6)))) (iadd n (il 1)) n)])) fun nAcc =>
                iteB (ilt (il 0) nAcc) (failB vTy "js.refused.accessor-value")
                (recVB (arrFoldB slotTy (.array propTy) (slotsOf (objAt id h)) (arrEmptyB propTy)
                  (lam2 (.array propTy) slotTy (.array propTy) fun acc s =>
                    caseB s [(2, fun fs =>
                      withPd (fld fs 1) fun ps =>
                        iteB (band (fld ps 8) (band (fld ps 9) (fld ps 0)))
                          (arrPushB propTy acc (propB (fld fs 0) (callN "js.heap.demote" [fld ps 1, h, isub d (il 1)])))
                          acc)]))))
                (iteB (ieq cls (il 3))
                  -- a `Set` (class 3) as a set value of its present elements (the entry list of `JsCollections`)
                  (setVB (arrFoldB slotTy (.array vTy) (slotsOf (objAt id h)) (arrEmptyB vTy)
                    (lam2 (.array vTy) slotTy (.array vTy) fun acc s =>
                      caseB s [(2, fun fs =>
                        withPd (fld fs 1) fun ps =>
                          iteB (fld ps 3) (arrPushB vTy acc (callN "js.heap.demote" [fld ps 5, h, isub d (il 1)])) acc)])))
                  v))))
      v)

/-- The entries of a record promoted one by one, in order. -/
def promoteRecGoDef : DefDecl :=
  defN [.array propTy, .int, heapTy, .array slotTy] resTy (fun
    | [ps, i, h, acc] =>
      iteB (ile (arrLenB propTy ps) i)
        (caseB h [(1, fun hs =>
          resB (refVB (arrLenB objTy (fld hs 0)))
            (heapB (arrPushB objTy (fld hs 0) (objB (il 0) (refVB (il objectProtoIndex)) bTrue acc))))])
        (caseB (arrGetB propTy ps i) [(2, fun fs =>
          resCase (callN "js.heap.promoteDeep" [fld fs 1, h]) fun x h2 =>
            callN "js.heap.promoteRecGo" [ps, iadd i (il 1), h2,
              arrPushB slotTy acc (slotB (fld fs 0) (dataPd x bTrue bTrue bTrue))])])
    | _ => failB resTy "js.refused.internal-arity")

/-- The elements of an array value promoted one by one, in order, then the array itself. -/
def promoteArrGoDef : DefDecl :=
  defN [.array vTy, .int, heapTy, .array vTy] resTy (fun
    | [es, i, h, acc] =>
      iteB (ile (arrLenB vTy es) i) (callN "js.heap.promote" [arrVB acc, h])
        (resCase (callN "js.heap.promoteDeep" [arrGetB vTy es i, h]) fun x h2 =>
          callN "js.heap.promoteArrGo" [es, iadd i (il 1), h2, arrPushB vTy acc x])
    | _ => failB resTy "js.refused.internal-arity")

/-- A value of the value model given identities on the heap, nested arrays and records too. -/
def promoteDeepDef : DefDecl :=
  defN [vTy, heapTy] resTy (args2 fun v h =>
    valueCase v
      [ (5, 1, fun fs => callN "js.heap.promoteArrGo" [fst fs, il 0, h, arrEmptyB vTy]),
        (6, 1, fun fs => callN "js.heap.promoteRecGo" [fst fs, il 0, h, emptySlots]) ]
      (resB v h))

/-! ### `slice`, `concat`, `reverse` and `splice` on array objects -/

/-- The elements of an array object (or value) as a raw array. -/
def rawElems (v h : B) : B :=
  valueCase (call2 "js.heap.toArr" v h) [(5, 1, fun fs => fst fs)] (arrEmptyB vTy)

/-- A relative index of `slice` and `splice`: `ToIntegerOrInfinity`, a negative one counted from the end, clamped to the
length; `dflt` for `undefined`. -/
def relIdxDef : DefDecl :=
  defN [vTy, .int, .int] .int (args3 fun v len dflt =>
    iteB (call2 "js.lib.seq" v undefB) dflt
      (letB (call1 "js.lib.toNumber" v) fun x0 =>
        letB (iteB (fcmpB .eq x0 x0) (call1 "js.lib.trunc" x0) fZeroB) fun x =>
          iteB (fcmpB .lt x fZeroB)
            (letB (fadd (fofIntB len) x) fun r => iteB (fcmpB .lt r fZeroB) (il 0) (ftoIntB r))
            (iteB (fcmpB .lt (fofIntB len) x) len (ftoIntB x))))

/-- The elements `i` to `n` of `elems`, appended to `acc`. -/
def rangeGoDef : DefDecl :=
  defN [.array vTy, .int, .int, .array vTy] (.array vTy) (fun
    | [es, i, n, acc] =>
      iteB (ile n i) acc (callN "js.heap.rangeGo" [es, iadd i (il 1), n, arrPushB vTy acc (arrGetB vTy es i)])
    | _ => failB (.array vTy) "js.refused.internal-arity")

/-- The elements from the end down to `i`, reversed into `acc`. -/
def revGoDef : DefDecl :=
  defN [.array vTy, .int, .array vTy] (.array vTy) (fun
    | [es, i, acc] =>
      iteB (ilt i (il 0)) acc (callN "js.heap.revGo" [es, isub i (il 1), arrPushB vTy acc (arrGetB vTy es i)])
    | _ => failB (.array vTy) "js.refused.internal-arity")

def reverseFDef : DefDecl :=
  defN [vTy, heapTy] resTy (args2 fun src h =>
    refCase src
      (fun _ =>
        letB (rawElems src h) fun es =>
          resCase (callN "js.heap.sortBack" [src, callN "js.heap.revGo" [es, isub (arrLenB vTy es) (il 1), arrEmptyB vTy], il 0, h]) fun _ h2 =>
            resB src h2)
      (failB resTy "js.refused.alias-mutation"))

/-- `a.splice(start, deleteCount, ...items)`; `hasDc` says whether `deleteCount` was given, `hasStart` whether `start` was. -/
def spliceFDef : DefDecl :=
  defN [vTy, vTy, vTy, vTy, .bool, .bool, heapTy] resTy (fun
    | [src, start, dc, items, hasStart, hasDc, h] =>
      refCase src
        (fun _ =>
          letB (rawElems src h) fun es =>
            letB (arrLenB vTy es) fun len =>
              letB (callN "js.heap.relIdx" [start, len, il 0]) fun s =>
                letB (iteB hasStart
                    (iteB hasDc
                      (letB (call1 "js.lib.toNumber" dc) fun d0 =>
                        letB (iteB (fcmpB .eq d0 d0) (call1 "js.lib.trunc" d0) fZeroB) fun d =>
                          iteB (fcmpB .lt d fZeroB) (il 0)
                            (iteB (fcmpB .lt (fofIntB (isub len s)) d) (isub len s) (ftoIntB d)))
                      (isub len s))
                    (il 0)) fun dcount =>
                  letB (callN "js.heap.rangeGo" [es, s, iadd s dcount, arrEmptyB vTy]) fun removed =>
                    letB (callN "js.heap.rangeGo" [es, iadd s dcount, len,
                      arrFoldB vTy (.array vTy) (valueCase items [(5, 1, fun fs => fst fs)] (arrEmptyB vTy))
                        (callN "js.heap.rangeGo" [es, il 0, s, arrEmptyB vTy])
                        (lam2 (.array vTy) vTy (.array vTy) fun acc x => arrPushB vTy acc x)]) fun newEs =>
                      resCase (callN "js.heap.sortBack" [src, newEs, il 0, h]) fun _ h2 =>
                        resCase (callN "js.heap.putV" [src, lengthKey, numVB (fofIntB (arrLenB vTy newEs)), h2]) fun _ h3 =>
                          callN "js.heap.promote" [arrVB removed, h3])
        (failB resTy "js.refused.alias-mutation")
    | _ => failB resTy "js.refused.internal-arity")

/-- `a.pop()`: the last element (`undefined` for an empty array), which `splice(-1, 1)` removes. -/
def popFDef : DefDecl :=
  defN [vTy, heapTy] resTy (args2 fun src h =>
    resCase (callN "js.heap.spliceF" [src, numVB (fofIntB (il (-1))), numVB (fofIntB (il 1)), arrVB (arrEmptyB vTy), bTrue, bTrue, h]) fun rem h2 =>
      resB (call3 "js.heap.getElem" rem (numVB (fofIntB (il 0))) h2) h2)

/-- `a.shift()`: the first element (`undefined` for an empty array), which `splice(0, 1)` removes. -/
def shiftFDef : DefDecl :=
  defN [vTy, heapTy] resTy (args2 fun src h =>
    resCase (callN "js.heap.spliceF" [src, numVB (fofIntB (il 0)), numVB (fofIntB (il 1)), arrVB (arrEmptyB vTy), bTrue, bTrue, h]) fun rem h2 =>
      resB (call3 "js.heap.getElem" rem (numVB (fofIntB (il 0))) h2) h2)

/-- `a.unshift(...items)`: `splice(0, 0, ...items)`, answering the new length. -/
def unshiftFDef : DefDecl :=
  defN [vTy, vTy, heapTy] resTy (args3 fun src items h =>
    resCase (callN "js.heap.spliceF" [src, numVB (fofIntB (il 0)), numVB (fofIntB (il 0)), items, bTrue, bTrue, h]) fun _ h2 =>
      resB (call3 "js.heap.getV" src lengthKey h2) h2)

/-- Whether the cell of a module binding (a reference) holds its value: a `let` or `const` cell has no slot `v` until its
declaration has run. -/
def cellHasDef : DefDecl :=
  defN [vTy, heapTy] .bool (args2 fun r h =>
    refCase r (fun id => ile (il 0) (call3 "js.heap.find" (slotsOf (objAt id h)) (strLit "v") (il 0))) bFalse)

/-! ### Object spread -/

def spreadSlotsDef : DefDecl :=
  defN [.int, .array slotTy, .int, heapTy] heapTy (fun
    | [tid, slots, i, h] =>
      iteB (ile (arrLenB slotTy slots) i) h
        (caseB (arrGetB slotTy slots i) [(2, fun fs =>
          withPd (fld fs 1) fun ps =>
            callN "js.heap.spreadSlots" [tid, slots, iadd i (il 1),
              iteB (band (fld ps 9) (fld ps 0))
                (resCase (callN "js.heap.createDataProperty" [tid, fld fs 0, fld ps 1, h]) fun _ h2 => h2)
                h])])
    | _ => failB heapTy "js.refused.internal-arity")

def spreadPropsDef : DefDecl :=
  defN [.int, .array propTy, .int, heapTy] heapTy (fun
    | [tid, ps, i, h] =>
      iteB (ile (arrLenB propTy ps) i) h
        (caseB (arrGetB propTy ps i) [(2, fun fs =>
          callN "js.heap.spreadProps" [tid, ps, iadd i (il 1),
            resCase (callN "js.heap.createDataProperty" [tid, fld fs 0, fld fs 1, h]) fun _ h2 => h2])])
    | _ => failB heapTy "js.refused.internal-arity")

/-- `{...src}` into the object `target`: the own enumerable data properties of `src`, in order. -/
def spreadObjDef : DefDecl :=
  defN [vTy, vTy, heapTy] heapTy (args3 fun target src h =>
    refCase target
      (fun tid =>
        refCase src (fun sid => callN "js.heap.spreadSlots" [tid, slotsOf (objAt sid h), il 0, h])
          (valueCase src [(6, 1, fun fs => callN "js.heap.spreadProps" [tid, fst fs, il 0, h])] h))
      h)

/-- What `for...of` walks: a reference is walked through the heap (so elements added during the loop are seen), any other
value as the array `iterArr` makes of it. -/
def iterSrcDef : DefDecl :=
  defN [vTy] vTy (fun
    | [v] => refCase v (fun _ => v) (call1 "js.lib.iterArr" v)
    | _ => failB vTy "js.refused.internal-arity")

/-- The length of what `for...of` walks, read at every step. -/
def iterLenDef : DefDecl :=
  defN [vTy, heapTy] .f64 (args2 fun v h =>
    refCase v (fun _ => valueCase (call3 "js.heap.getV" v lengthKey h) [(3, 1, fun f => fst f)] fZeroB)
      (call1 "js.lib.arrLenNum" v))

/-- The element of what `for...of` walks at a number index. -/
def iterAtDef : DefDecl :=
  defN [vTy, .f64, heapTy] vTy (args3 fun v i h =>
    refCase v (fun _ => call3 "js.heap.getElem" v (numVB i) h) (call2 "js.lib.arrAt" v i))

/-- `o.key = x` (strict): writing through a value that is not a reference is the runtime refusal
`js.refused.alias-mutation` (a value has no identity to write through). -/
def putVDef : DefDecl :=
  defN [vTy, .bytes, vTy, heapTy] resTy (args4 fun v key x h =>
    refCase v (fun id => callN "js.heap.put" [id, key, x, refB "js.heap.noCall", h])
      (failB resTy "js.refused.alias-mutation"))

/-- `o[k] = x` (strict). -/
def putElemDef : DefDecl :=
  defN [vTy, vTy, vTy, heapTy] resTy (args4 fun v k x h =>
    refCase v (fun id => callN "js.heap.put" [id, callN "js.heap.toKeyH" [k, h], x, refB "js.heap.invoke", h])
      (failB resTy "js.refused.alias-mutation"))


/-! ### Dispatch to the exotic objects (WG-6642, `TypeScriptPlugin.JsExotic`) -/

/-- `js.heap.<name>`: an object of class above 7 (a proxy, a typed array, an array buffer) goes to `js.exotic.<name>`, any
other object to the ordinary body `js.heap.<name>Ord`. `idIdx` is the position of the object's index among the arguments. -/
def dispatchDef (name : String) (tys : List Ty) (cod : Ty) (idIdx : Nat) : DefDecl :=
  defN tys cod fun args =>
    let id := args.getD idIdx (failB .int "js.refused.internal-arity")
    let h := args.getD (args.length - 1) (failB heapTy "js.refused.internal-arity")
    iteB (ilt (il 7) (classOf (objAt id h))) (callN ("js.exotic." ++ name) args) (callN ("js.heap." ++ name ++ "Ord") args)

def dispatchDefs : List (DefId × DefDecl) :=
  [ ("js.heap.getOwn", dispatchDef "getOwn" [.int, .bytes, heapTy] pdTy 0),
    ("js.heap.defineOwn", dispatchDef "defineOwn" [.int, .bytes, pdTy, heapTy] resTy 0),
    ("js.heap.hasProperty", dispatchDef "hasProperty" [.int, .bytes, heapTy] .bool 0),
    ("js.heap.get", dispatchDef "get" [.int, .bytes, vTy, callTy, heapTy] resTy 0),
    ("js.heap.set", dispatchDef "set" [.int, .bytes, vTy, vTy, callTy, heapTy] resTy 0),
    ("js.heap.delete", dispatchDef "delete" [.int, .bytes, heapTy] resTy 0),
    ("js.heap.decodedKey", decodedKeyDef), ("js.heap.ownKeys", dispatchDef "ownKeys" [.int, heapTy] vTy 0),
    ("js.heap.getPrototypeOf", dispatchDef "getPrototypeOf" [.int, heapTy] vTy 0),
    ("js.heap.setPrototypeOf", dispatchDef "setPrototypeOf" [.int, vTy, heapTy] resTy 0),
    ("js.heap.preventExtensions", dispatchDef "preventExtensions" [.int, heapTy] heapTy 0),
    ("js.heap.protoHas", dispatchDef "protoHas" [.int, .int, heapTy] .bool 1) ]

/-- The definitions of the heap library, by identifier. -/
def defs : List (DefId × DefDecl) :=
  dispatchDefs ++
  [ ("js.heap.idxAcc", idxAcc), ("js.heap.indexOf", indexOfKey), ("js.heap.find", findSlot),
    ("js.heap.appendGo", appendGoDef), ("js.heap.appendArgs", appendArgsDef),
    ("js.heap.hofReceiver", hofReceiverDef), ("js.heap.arrayTest", arrayTestDef),
    ("js.heap.isCallable", isCallableDef), ("js.heap.constructKind", constructKindDef), ("js.heap.isConstructor", isConstructorDef),
    ("js.heap.sameValue", sameValue), ("js.heap.start", startDef), ("js.heap.alloc", allocDef),
    ("js.heap.realmMember", realmMemberDef), ("js.heap.materializeError", materializeErrorDef),
    ("js.heap.newObject", newObjectDef), ("js.heap.newArray", newArrayDef), ("js.heap.arrayFrom", arrayFromDef),
    ("js.heap.elide", elideDef),
    ("js.heap.objectCreate", objectCreateDef), ("js.heap.intrinsicInstance", intrinsicInstanceDef),
    ("js.heap.objectMember", objectMemberDef),
    ("js.heap.arrayMember", arrayMemberDef),
    ("js.heap.getPrototypeOfOrd", getPrototypeOfDef), ("js.heap.protoHasOrd", protoHasDef),
    ("js.heap.setPrototypeOfOrd", setPrototypeOfDef), ("js.heap.rejectedWrite", rejectedWriteDef), ("js.heap.freezeGo", freezeGoDef), ("js.heap.freeze", freezeDef), ("js.heap.preventExtensionsOrd", preventExtensionsDef), ("js.heap.getOwnOrd", getOwnDef),
    ("js.heap.pdAllowed", pdAllowedDef), ("js.heap.pdApply", pdApplyDef), ("js.heap.ordDefine", ordDefineDef),
    ("js.heap.arrLength", arrLengthDef), ("js.heap.maxIndex", maxIndexDef), ("js.heap.arrTrim", arrTrimDef),
    ("js.heap.arrSetLen2", arrSetLen2Def), ("js.heap.arrSetLength", arrSetLengthDef),
    ("js.heap.arrDefine", arrDefineDef), ("js.heap.defineOwnOrd", defineOwnDef),
    ("js.heap.createDataProperty", createDataPropertyDef), ("js.heap.hasPropertyOrd", hasPropertyDef),
    ("js.heap.hasOwn", hasOwnDef),
    ("js.heap.callWith", callWithDef), ("js.heap.getOrd", getDef), ("js.heap.setOnReceiver", setOnReceiverDef),
    ("js.heap.setOrd", setDef), ("js.heap.put", putDef), ("js.heap.deleteOrd", deleteDef),
    ("js.heap.nextIndex", nextIndexDef), ("js.heap.idxKeys", idxKeysDef), ("js.heap.ownKeysOrd", ownKeysDef),
    ("js.heap.nextRef", nextRefDef), ("js.heap.allocObject", allocObjectDef), ("js.heap.allocArray", allocArrayDef),
    ("js.heap.initProto", initProtoDef), ("js.heap.initProp", initPropDef), ("js.heap.initGetter", initGetterDef), ("js.heap.initSetter", initSetterDef), ("js.heap.noCall", noCallDef), ("js.heap.invoke", noCallDef), ("js.heap.toKey", toKeyDef),
    ("js.heap.symKey", symKeyDef), ("js.heap.toKeyH", toKeyHDef), ("js.heap.typeOfH", typeOfHDef), ("js.heap.getV", getVDef), ("js.heap.getElem", getElemDef), ("js.heap.promote", promoteDef), ("js.heap.spreadSlots", spreadSlotsDef), ("js.heap.spreadProps", spreadPropsDef), ("js.heap.spreadObj", spreadObjDef), ("js.heap.relIdx", relIdxDef), ("js.heap.rangeGo", rangeGoDef), ("js.heap.revGo", revGoDef), ("js.heap.reverseF", reverseFDef), ("js.heap.spliceF", spliceFDef), ("js.heap.demoteElems", demoteElemsDef), ("js.heap.demote", demoteDef), ("js.heap.promoteRecGo", promoteRecGoDef), ("js.heap.promoteArrGo", promoteArrGoDef), ("js.heap.promoteDeep", promoteDeepDef), ("js.heap.sortAfter", sortAfterDef), ("js.heap.sortPos", sortPosDef), ("js.heap.insertAt", insertAtDef), ("js.heap.sortGo", sortGoDef), ("js.heap.sortBack", sortBackDef), ("js.heap.sortF", sortFDef), ("js.heap.forEachGo", forEachGoDef), ("js.heap.forEachF", forEachFDef), ("js.heap.reduceGo", reduceGoDef), ("js.heap.reduceF", reduceFDef), ("js.heap.findGo", findGoDef), ("js.heap.findF", findFDef), ("js.heap.allocClosure", allocClosureDef), ("js.heap.closureCode", closureCodeDef), ("js.heap.closureEnv", closureEnvDef), ("js.heap.newCell", newCellDef), ("js.heap.toArr", toArrDef), ("js.heap.toArrGo", toArrGoDef), ("js.heap.iterSrc", iterSrcDef), ("js.heap.iterLen", iterLenDef), ("js.heap.iterAt", iterAtDef), ("js.heap.putV", putVDef), ("js.heap.popF", popFDef), ("js.heap.shiftF", shiftFDef), ("js.heap.unshiftF", unshiftFDef), ("js.heap.cellHas", cellHasDef),
    ("js.heap.putElem", putElemDef) ]

end TypeScriptPlugin.JsHeap
