import TypeScriptPlugin.JsSymbols
/-!
# The iteration protocol and generators on the object heap (WG-6638)

Iteration (ECMA-262 7.4) is the protocol of `GetIterator`, `IteratorStep` and `IteratorClose`, written once over the heap:

* `js.heap.itOpen v` is `GetIterator(v, sync)`. An array uses its current `[Symbol.iterator]` method.
  The default method produces a list iterator (class 7) over the live source. The iterator record
  captures the returned object and its next method once, before the first step.
* `js.heap.itStep it mode arg` resumes the iterator with `next` (mode 0), `throw` (1) or `return` (2): it answers the pack
  `[done, value]` (`iterPack`), a thrown completion in place of the pack for an error, and the heap that follows.
* `js.heap.itClose it quiet` is `IteratorClose`: the iterator's `return` method, when it has one. A close after a throw
  (`quiet`) ignores an error of `return`.
* `js.heap.itCollect` and `js.heap.itTake` read the iterator to its end, or its first `n` values and then close it
  (spread, array destructuring).

A generator (14.4) is an object of class 6 holding its state: `%st` (`0` suspended at the start, `1` suspended at a `yield`,
`2` completed) and `%k`, the *continuation*: a `js.Value.kont` holding a kernel function of the heap, the sent value and the
resumption mode (`0` next, `1` throw, `2` return). The translation of the generator's body (`TypeScriptPlugin.JsTranslate`)
makes that function: the rest of the body after the `yield`, closed over the variables it uses, so the saved locals are the
kernel closure's own environment. `js.heap.genStep` is `GeneratorResume`, `GeneratorResumeAbrupt` and the state checks of
27.5.3: it calls the continuation and reads its answer, which is either a thrown completion (the generator is completed and
the exception goes on), `genRet v` (the generator returned `v`) or `genYield v k` (it yielded `v` and will go on at `k`).
A `return(v)` request on a generator suspended at a `yield` is delivered to the continuation, which raises the marker
`genRetMark v` as a thrown completion, so the `finally` blocks around the `yield` run; the marker leaves the body and
`genStep` answers `{ value: v, done: true }`.

The well-known symbol `Symbol.iterator` has permanent realm identity. Its key is independent
of the mutable global Symbol binding.
-/
namespace TypeScriptPlugin.JsIter

open Noema TypeScriptPlugin.JsLib TypeScriptPlugin.JsBuild TypeScriptPlugin.JsLibStd TypeScriptPlugin.JsHeap

def genClass : Int := 6
def listClass : Int := 7

-- Single-byte internal slots never alias JavaScript strings or symbol keys.
def kontKey : B := litB (.bytes (ByteArray.mk #[20]))
def stKey : B := litB (.bytes (ByteArray.mk #[21]))
def srcKey : B := litB (.bytes (ByteArray.mk #[22]))
def posKey : B := litB (.bytes (ByteArray.mk #[23]))
def wkSlotKey : B := wellKnownKey

/-- The property key of the well-known symbol `Symbol.<name>`: the byte `2`, then the name. -/
def wkKeyOf (name : B) : B := bcat (primB .bytesMake [il 1, litB (.u8 2)]) name
def wkIterKey : B := wkKeyOf (strLit "iterator")

/-- A loop that indexes its input directly needs an ordinary intrinsic
iteration method. In particular a static array type cannot rule out an
own Symbol.iterator. A collection view resolves its named method instead.
Unrepresented iterator records are refused before any indexed read. -/
private def patternSourceDef : DefDecl :=
  defN [vTy, .int, .bytes, heapTy] vTy (args4 fun src kind method h =>
    let no := failB vTy "js.refused.pattern-iterator"
    let key := iteB (ieq (primB .bytesLen [method]) (il 0)) wkIterKey method
    refCase src (fun id =>
      letB (objAt id h) fun obj =>
        let proto := iteB (ieq kind (il 1)) (il arrayProtoIndex)
          (iteB (ieq kind (il 3)) (il setProtoIndex) (il mapProtoIndex))
        let ordinary := band (ieq (classOf obj) kind)
          (refCase (protoOf obj) (fun p => ieq p proto) bFalse)
        let unmodified := iteB (ieq kind (il 1))
          (arrayIntrinsic obj key h)
          (ilt (call3 "js.heap.find" (slotsOf obj) key (il 0)) (il 0))
        iteB (band ordinary unmodified) src no)
      (iteB (ieq kind (il 1)) (valueCase src [
          (4, 1, fun _ => src),
          (5, 1, fun _ => iteB (arrayIntrinsic emptyArrayObject key h) src no)] no) no))

def isThrownB (v : B) : B := call1 "js.lib.isThrown" v
def invokeB : B := refB "js.heap.invoke"
def noArgs : B := arrVB (arrEmptyB vTy)
def oneArg (a : B) : B := arrVB (arrPushB vTy (arrEmptyB vTy) a)
def typeErr (msg : B) : B := throwVB (errVB (strLit "TypeError") msg)

/-- `r` is a `js.Res`; continue with its value and heap unless the value is a thrown completion, which is the answer. -/
def thenB (r : B) (k : B → B → B) : B :=
  resCase r fun v h => iteB (isThrownB v) (resB v h) (k v h)

/-- The pack an iterator step answers: whether the iterator is done, and the value. -/
def iterPack (done v : B) : B := pack2 (boolVB done) v
def packDone (p : B) : B :=
  valueCase p [(5, 1, fun f => valueCase (arrGetB vTy (fst f) (il 0)) [(2, 1, fst)] bFalse)] bFalse
def packVal (p : B) : B :=
  valueCase p [(5, 1, fun f => arrGetB vTy (fst f) (il 1))] undefB

/-! ### Well-known symbols -/

/-- The key of the hidden property of `Object.prototype` that holds the well-known symbol of a name. -/
def wkRegKey (nameBytes : B) : B := bcat (primB .bytesMake [il 1, litB (.u8 3)]) nameBytes

/-- The intrinsic and the language protocol share the same permanent
identity even when the global Symbol binding has been replaced. -/
def wkSymDef : DefDecl :=
  defN [vTy, heapTy] resTy (args2 fun nm h =>
    letB (call1 "js.lib.toStr" nm) fun name =>
      wellKnownNames.zipIdx.foldr (fun (s, i) rest =>
        iteB (call2 "js.lib.bytesEq" name (strLit s))
          (resB (refVB (il (Int.ofNat (firstWellKnown+i)))) h) rest)
        (failB resTy "js.refused.well-known-symbol"))

/-! ### Generator objects -/

def kontSlot (k : B) : B := slotB kontKey (dataPd k bTrue bFalse bTrue)
def stSlot (st : B) : B := slotB stKey (dataPd (numVB (fofIntB st)) bTrue bFalse bTrue)

/-- `genNew k`: a generator object suspended at its start, with the continuation `k`. -/
def genNewDef : DefDecl :=
  defN [vTy, heapTy] resTy (args2 fun k h =>
    callN "js.heap.alloc"
      [ objB (il genClass) (refVB (il objectProtoIndex)) bTrue
          (arrPushB slotTy (arrPushB slotTy emptySlots (kontSlot k)) (stSlot (il 0))),
        h ])

/-- The heap with the continuation and state of generator `id` replaced. -/
def setGen (id k st h : B) : B :=
  letB (objAt id h) fun o =>
    setObjAt id
      (withSlots o (primB (.arrSet slotTy)
        [primB (.arrSet slotTy) [slotsOf o, il 0, kontSlot k], il 1, stSlot st])) h

/-- What a continuation answers when the body returns `v` (a thrown completion goes on as it is). -/
def genRetDef : DefDecl :=
  def1 vTy vTy fun v => iteB (isThrownB v) v (pack2 (numVB fZeroB) v)

/-- What a continuation answers at a `yield`: the yielded value and the continuation to resume. -/
def genYieldDef : DefDecl :=
  def2 vTy vTy vTy fun p k => pack3 (numVB fOneB) p k

/-- The thrown value that carries a `return(v)` request through the `finally` blocks around a `yield`. -/
def genRetMarkDef : DefDecl :=
  def1 vTy vTy fun v => recVB (arrPushB propTy (arrEmptyB propTy) (propB (strLit "%gr") v))

def isGenRetDef : DefDecl :=
  def1 vTy .bool fun v =>
    valueCase v
      [ (6, 1, fun f => iteB (ieq (arrLenB propTy (fst f)) (il 1))
          (caseB (arrGetB propTy (fst f) (il 0)) [(2, fun fs => call2 "js.lib.bytesEq" (fld fs 0) (strLit "%gr"))])
          bFalse) ]
      bFalse

def genRetValDef : DefDecl :=
  def1 vTy vTy fun v =>
    valueCase v
      [ (6, 1, fun f => caseB (arrGetB propTy (fst f) (il 0)) [(2, fun fs => fld fs 1)]) ]
      v

/-- Whether the resumption mode value `mode` is the number `k`. -/
def modeIsDef : DefDecl :=
  def2 vTy .int .bool fun mode k =>
    valueCase mode [(3, 1, fun f => fcmpB .eq (fst f) (fofIntB k))] bFalse

/-- `GeneratorResume` and the abrupt resumptions (mode 0 next, 1 throw, 2 return) of generator `id`: the pack
`[done, value]`, or a thrown completion, with the heap that follows. -/
def genStepDef : DefDecl :=
  defN [.int, .int, vTy, heapTy] resTy (args4 fun id mode arg h =>
    letB (slotsOf (objAt id h)) fun slots =>
    letB (valueCase (pdField (slotPd slots (il 1)) 1) [(3, 1, fun f => ftoIntB (fst f))] (il 2)) fun st =>
    letB (pdField (slotPd slots (il 0)) 1) fun kont =>
      let completed (h' : B) : B :=
        iteB (ieq mode (il 0)) (resB (iterPack bTrue undefB) h')
          (iteB (ieq mode (il 2)) (resB (iterPack bTrue arg) h') (resB (throwVB arg) h'))
      iteB (ieq st (il 3)) (resB (typeErr (strLit "Generator is already running")) h)
       (iteB (ieq st (il 2)) (completed h)
        (iteB (band (ieq st (il 0)) (bnot (ieq mode (il 0))))
          (completed (setGen id undefB (il 2) h))
          (resCase (valueCase kont [(15, 1, fun f => app3B (fst f) (setGen id kont (il 3) h) arg (numVB (fofIntB mode)))]
              (failB resTy "js.refused.generator-state")) fun v h1 =>
            valueCase v
              [ (9, 1, fun f =>
                  iteB (call1 "js.heap.isGenRet" (fst f))
                    (resB (iterPack bTrue (call1 "js.heap.genRetVal" (fst f))) (setGen id undefB (il 2) h1))
                    (resB v (setGen id undefB (il 2) h1))),
                (5, 1, fun f =>
                  iteB (ieq (arrLenB vTy (fst f)) (il 3))
                    (resB (iterPack bFalse (arrGetB vTy (fst f) (il 1))) (setGen id (arrGetB vTy (fst f) (il 2)) (il 1) h1))
                    (resB (iterPack bTrue (arrGetB vTy (fst f) (il 1))) (setGen id undefB (il 2) h1))) ]
              (failB resTy "js.refused.generator-protocol")))))

/-! ### Iterators -/

/-- The list iterator over `src` (an array object or an array value). -/
def listNewDef (proto : Int) : DefDecl :=
  defN [vTy, heapTy] resTy (args2 fun src h =>
    callN "js.heap.alloc"
      [ objB (il listClass) (refVB (il proto)) bTrue
          (arrPushB slotTy (arrPushB slotTy emptySlots (slotB srcKey (dataPd src bFalse bFalse bFalse)))
            (slotB posKey (dataPd (numVB fZeroB) bFalse bFalse bFalse))),
        h ])

/-- A live Get on an iterator or a result. The receiver remains the
original reference even for inherited accessors. -/
def getKey (id key rcv h : B) : B := callN "js.heap.get" [id, key, rcv, invokeB, h]

private def iterError (message : String) (h : B) : B :=
  JsRealmDispatch.typeError message h

/-- A primitive result violates the object contract, including a Symbol
represented as a reference. Packed array/record results need an identity
before a property can be read with the correct receiver. -/
private def iteratorObject (v h : B) (message : String) (k : B → B → B → B) : B :=
  iteB (JsRealmDispatch.primitive v h) (iterError message h) <|
  thenB (call2 "js.heap.promoteDeep" v h) fun obj h1 =>
    refCase obj (fun id => k obj id h1) (failB resTy "js.refused.iterator-object")

/-- Generators have implicit intrinsic methods while
their modeled default prototype and unshadowed method remain in place.
An own property, including an accessor returning undefined, must win. -/
private def inheritedDefault (obj key : B) : B :=
  band (refCase (protoOf obj) (fun p => ieq p (il objectProtoIndex)) bFalse)
    (ilt (call3 "js.heap.find" (slotsOf obj) key (il 0)) (il 0))

private def implicitIterator (cls : B) : B := ieq cls (il genClass)

/-- An iterator record is never exposed to JavaScript. The unmodified
intrinsic generator next is represented by the generator reference itself.
Otherwise the internal pair holds [[Iterator]] and the single captured
[[NextMethod]]. Callability of next is tested only on the first step. -/
private def iteratorRecordDef : DefDecl :=
  def2 vTy heapTy resTy fun it h =>
    iteratorObject it h "Result of the Symbol.iterator method is not an object" fun obj id h1 =>
      letB (objAt id h1) fun o =>
      let key := strLit "next"
      iteB (band (implicitIterator (classOf o)) (inheritedDefault o key)) (resB obj h1) <|
      thenB (getKey id key obj h1) fun next h2 =>
        -- An unmodified captured ArrayIteratorNext needs no observable
        -- result object for an internal step. The receiver brand is stable.
        iteB (band (ieq (classOf o) (il listClass)) (JsRealmDispatch.isRef next arrayIteratorNextIndex))
          (resB obj h2) (resB (pack2 obj next) h2)

def iteratorTarget (record : B) : B :=
  valueCase record [(5, 1, fun f => arrGetB vTy (fst f) (il 0))] record

/-- Packaging a user iterator never executes its captured method. These
eleven machine steps start at the already evaluated receiver and method. -/
theorem packIteratorRecord (P : Program) (fuel : Nat) (it method : Value)
    (env : List Value) (k : List Frame) :
    (Noema.run P (fuel + 11)
      (.eval (pack2 (vB 0) (vB 1) 2) (method :: it :: env) k)).1 =
    (Noema.run P fuel (.ret (.con valueId 5 [.arr #[it, method]]) k)).1 := by
  rfl

/-- Both projections in IteratorNext recover the same values regardless
of later heap state or continuation. Neither projection performs Get. -/
theorem readIteratorRecord (P : Program) (fuel : Nat) (it method : Value)
    (env : List Value) (k : List Frame) :
    let saved := Value.con valueId 5 [.arr #[it, method]]
    (Noema.run P (fuel + 8) (.eval (iteratorTarget (vB 0) 1) (saved :: env) k)).1 =
      (Noema.run P fuel (.ret it k)).1 ∧
    (Noema.run P (fuel + 8) (.eval (packVal (vB 0) 1) (saved :: env) k)).1 =
      (Noema.run P fuel (.ret method k)).1 := by
  exact ⟨rfl, rfl⟩

/-- GetIteratorFromMethod after a live method lookup. Even an array may
have an accessor, a replaced method, or no iterator at all. -/
def itOpenDef : DefDecl :=
  def2 vTy heapTy resTy fun v h =>
    let capture (it heap : B) := call2 "js.heap.iteratorRecord" it heap
    let no := iterError "object is not iterable" h
    refCase v (fun id =>
      letB (objAt id h) fun obj =>
      letB (classOf obj) fun cls =>
      iteB (band (implicitIterator cls) (inheritedDefault obj wkIterKey)) (capture v h) <|
      iteB (band (ieq cls (il 9)) (inheritedDefault obj wkIterKey))
        (thenB (call2 "js.heap.listNew" v h) capture) <|
      iteB (bor (ieq cls (il 3)) (ieq cls (il 4))) (failB resTy "js.refused.collection-iterator") <|
      thenB (getKey id wkIterKey v h) fun f h1 =>
        iteB (JsRealmDispatch.callable f h1)
          (thenB (app4B invokeB f v noArgs h1) capture)
          (iterError "object is not iterable" h1))
      (valueCase v [
        (4, 1, fun _ => call2 "js.heap.privateList" (call1 "js.lib.iterArr" v) h),
        (5, 1, fun _ =>
          thenB (call2 "js.heap.promote" v h) fun a h1 => call2 "js.heap.itOpen" a h1)]
        (iteB (JsRealmDispatch.primitive v h) no (failB resTy "js.refused.iterator-source")))

/-- The next index advances before Get. A getter can re-enter this
iterator, mutate the source or throw. Never restore the pre-get heap.
Once exhausted, the iterator stays exhausted even if its array grows. -/
private def listStepDef : DefDecl :=
  def2 .int heapTy resTy fun id h =>
    letB (slotsOf (objAt id h)) fun slots =>
    letB (pdField (slotPd slots (il 0)) 1) fun src =>
    letB (valueCase (pdField (slotPd slots (il 1)) 1) [(3, 1, fst)] fZeroB) fun i =>
    let done (heap : B) := resB (iterPack bTrue undefB) heap
    let update (pos : Int) (key v heap : B) :=
      letB (objAt id heap) fun obj =>
        setObjAt id (withSlots obj (primB (.arrSet slotTy)
          [slotsOf obj, il pos, slotB key (dataPd v bFalse bFalse bFalse)])) heap
    let atLength (len heap : B) :=
      iteB (bnot (fcmpB .lt i len)) (done (update 0 srcKey undefB heap)) <|
      letB (update 1 posKey (numVB (fadd i fOneB)) heap) fun h1 =>
      refCase src (fun sid =>
        thenB (getKey sid (call1 "js.lib.numToStr" i) src h1) fun item h2 =>
          resB (iterPack bFalse item) h2)
        (resB (iterPack bFalse (call2 "js.lib.arrAt" src i)) h1)
    iteB (JsRealmDispatch.tag src 0) (done h) <|
    refCase src (fun sid =>
      thenB (getKey sid lengthKey src h) fun v h1 =>
      thenB (call2 "js.realm.toLength" v h1) fun n h2 =>
        atLength (call1 "js.lib.toNumber" n) h2)
      (atLength (call1 "js.lib.arrLenNum" src) h)

/-- IteratorClose looks up return at the point of closing, even though
next was captured at open. A pending throw takes precedence over a
language exception during closing. All heap effects still survive. -/
def itCloseDef : DefDecl :=
  defN [vTy, .bool, heapTy] resTy (args3 fun record quiet h =>
    letB (iteratorTarget record) fun it =>
    refCase it (fun id =>
      letB (objAt id h) fun obj =>
      let key := strLit "return"
      let settle (v heap : B) := resB (iteB quiet undefB v) heap
      let invalid (msg : String) (heap : B) := iteB quiet (resB undefB heap) (iterError msg heap)
      iteB (band (ieq (classOf obj) (il genClass)) (inheritedDefault obj key))
        (resCase (callN "js.heap.genStep" [id, il 2, undefB, h]) fun r h1 =>
          settle (iteB (isThrownB r) r undefB) h1) <|
      resCase (getKey id key it h) fun f h1 =>
        iteB (isThrownB f) (settle f h1) <|
        iteB (call1 "js.lib.isNullish" f) (resB undefB h1) <|
        iteB (bnot (JsRealmDispatch.callable f h1)) (invalid "Iterator return is not callable" h1) <|
        resCase (app4B invokeB f it noArgs h1) fun r h2 =>
          iteB (isThrownB r) (settle r h2) <|
          iteB quiet (resB undefB h2) <|
          iteratorObject r h2 "Iterator result is not an object" fun _ _ h3 => resB undefB h3)
      (failB resTy "js.refused.internal-iterator-record"))

/-- Consume an ordinary iterator result. Iteration skips the terminal
value property. Delegated yield needs the completion value as well. -/
private def iteratorReadDef : DefDecl :=
  def3 vTy .bool heapTy resTy fun result delegated h =>
    iteratorObject result h "Iterator result is not an object" fun r rid h1 =>
    thenB (getKey rid (strLit "done") r h1) fun d h2 =>
    letB (call1 "js.lib.truthyVal" d) fun done =>
      iteB (band done (bnot delegated)) (resB (iterPack bTrue undefB) h2) <|
      thenB (getKey rid (strLit "value") r h2) fun v h3 =>
        resB (iterPack done v) h3

/-- IteratorNext consumes the captured next, including when return or
throw was replaced after open. Delegated yield passes one operand even
on its initial next(undefined). The sync consumers pass no operands. -/
private def itAdvanceDef : DefDecl :=
  defN [vTy, .int, vTy, .bool, heapTy] resTy (args5 fun record mode arg delegated h =>
    letB (iteratorTarget record) fun it =>
    refCase it (fun id =>
      letB (objAt id h) fun obj =>
      let gen := callN "js.heap.genStep" [id, mode, arg, h]
      let user (f args heap : B) :=
        iteB (JsRealmDispatch.callable f heap)
          (thenB (app4B invokeB f it args heap) fun r h1 => call3 "js.heap.iteratorRead" r delegated h1)
          (iterError "Iterator method is not callable" heap)
      iteB (ieq mode (il 0))
        (refCase record (fun _ =>
          iteB (ieq (classOf obj) (il genClass)) gen <|
          iteB (ieq (classOf obj) (il listClass)) (call2 "js.heap.listStep" id h)
            (failB resTy "js.refused.internal-iterator-record"))
          (user (packVal record) (iteB delegated (oneArg arg) noArgs) h)) <|
      letB (iteB (ieq mode (il 1)) (strLit "throw") (strLit "return")) fun key =>
      iteB (band (ieq (classOf obj) (il genClass)) (inheritedDefault obj key)) gen <|
      thenB (getKey id key it h) fun f h1 =>
        iteB (bnot (call1 "js.lib.isNullish" f)) (user f (oneArg arg) h1) <|
        iteB (ieq mode (il 2)) (resB (iterPack bTrue arg) h1) <|
        thenB (call3 "js.heap.itClose" record bFalse h1) fun _ h2 =>
          iterError "The iterator does not provide a 'throw' method." h2)
      (failB resTy "js.refused.internal-iterator-record"))

def itStepDef : DefDecl :=
  def4 vTy .int vTy heapTy resTy fun it mode arg h =>
    callN "js.heap.itAdvance" [it, mode, arg, bFalse, h]

/-- All the remaining values of the iterator, appended to `acc`, as an array value. -/
def itCollectGoDef : DefDecl :=
  defN [vTy, .array vTy, heapTy] resTy (args3 fun it acc h =>
    thenB (callN "js.heap.itStep" [it, il 0, undefB, h]) fun p h1 =>
      iteB (packDone p) (resB (arrVB acc) h1)
        (callN "js.heap.itCollectGo" [it, arrPushB vTy acc (packVal p), h1]))

def itCollectDef : DefDecl :=
  defN [vTy, heapTy] resTy (args2 fun it h => callN "js.heap.itCollectGo" [it, arrEmptyB vTy, h])

/-- The intrinsic, un-mapped Array.from consumes the source once, then
allocates a fresh dense array. Validate the actual input before selecting
the iterator. Ordinary array iteration performs Get at holes, primitive
strings iterate by code point, and set traversal skips deleted slots.
Other iterators, including user-defined overrides, need separate evidence. -/
private def fromIterableDef : DefDecl :=
  defN [vTy, .int, heapTy] resTy (args3 fun src kind h =>
    let no := failB resTy "js.refused.array-from-source"
    let checked (cls : Int) := callN "js.heap.patternSource" [src, il cls, strLit "", h]
    let promote (v h' : B) := call2 "js.heap.promote" v h'
    let ordinary (v : B) :=
      thenB (call2 "js.heap.itOpen" v h) fun it h1 =>
        thenB (call2 "js.heap.itCollect" it h1) promote
    iteB (ieq kind (il 1))
      (valueCase src [(5, 1, fun _ => ordinary src), (13, 1, fun _ => ordinary (checked 1))] no)
      (iteB (ieq kind (il 3))
        (valueCase src [
          (7, 1, fun _ => promote (call1 "js.lib.iterArr" src) h),
          (13, 1, fun _ => promote (call3 "js.heap.arrSpreadValue" noArgs (checked 3) h) h)] no)
        (valueCase src [(4, 1, fun _ => promote (call1 "js.lib.iterArr" src) h)] no)))

/-- The first `n` values of the iterator as an array value; an iterator that is not done after them is closed. -/
def itTakeGoDef : DefDecl :=
  defN [vTy, .int, .array vTy, heapTy] resTy (fun
    | [it, n, acc, h] =>
      iteB (ile n (arrLenB vTy acc))
        (resCase (callN "js.heap.itClose" [it, bFalse, h]) fun r h1 =>
          iteB (isThrownB r) (resB r h1) (resB (arrVB acc) h1))
        (thenB (callN "js.heap.itStep" [it, il 0, undefB, h]) fun p h1 =>
          iteB (packDone p) (resB (arrVB acc) h1)
            (callN "js.heap.itTakeGo" [it, n, arrPushB vTy acc (packVal p), h1]))
    | _ => failB resTy "js.refused.internal-arity")

def itTakeDef : DefDecl :=
  defN [vTy, .int, heapTy] resTy (args3 fun it n h => callN "js.heap.itTakeGo" [it, n, arrEmptyB vTy, h])

/-- The iterator-result object `{ value, done }` of a pack (what `next()` answers). -/
def itResultDef : DefDecl :=
  defN [vTy, heapTy] resTy (args2 fun p h =>
    callN "js.heap.alloc"
      [ objB (il 0) (refVB (il objectProtoIndex)) bTrue
          (arrPushB slotTy (arrPushB slotTy emptySlots (slotB (strLit "value") (dataPd (packVal p) bTrue bTrue bTrue)))
            (slotB (strLit "done") (dataPd (boolVB (packDone p)) bTrue bTrue bTrue))),
        h ])

/-- GetValue for an explicit iterator method reference. Generator methods
are implicit on the modeled default parent. Capture their realm identities
only if no own property shadows them. All other receivers use ordinary Get.
The caller evaluates arguments only after this result has been saved. -/
private def iteratorMethodDef : DefDecl :=
  def3 vTy .bytes heapTy resTy fun it key h =>
    refCase it (fun id =>
      letB (objAt id h) fun obj =>
      let get := getKey id key it h
      let builtin (name : String) (idx : Int) (rest : B) :=
        iteB (call2 "js.lib.bytesEq" key (strLit name)) (resB (refVB (il idx)) h) rest
      iteB (band (implicitIterator (classOf obj)) (inheritedDefault obj key))
        (builtin "next" generatorNextIndex <| builtin "throw" generatorThrowIndex <|
          builtin "return" generatorReturnIndex get) get)
      (call3 "js.heap.getVH" it key h)

/-- `itStep` with the mode as a number value (the mode a continuation was resumed with). -/
def itStepVDef : DefDecl :=
  defN [vTy, vTy, vTy, heapTy] resTy (args4 fun it mode arg h =>
    callN "js.heap.itAdvance"
      [it, valueCase mode [(3, 1, fun f => ftoIntB (fst f))] (il 0), arg, bTrue, h])

def packDoneDef : DefDecl := def1 vTy .bool packDone
def packValDef : DefDecl := def1 vTy vTy packVal

/-- The definitions of the iteration library, by identifier. -/
def defs : List (DefId × DefDecl) :=
  [ ("js.heap.patternSource", patternSourceDef), ("js.heap.wkSym", wkSymDef), ("js.heap.genNew", genNewDef), ("js.heap.genRet", genRetDef),
    ("js.heap.genYield", genYieldDef), ("js.heap.genRetMark", genRetMarkDef), ("js.heap.isGenRet", isGenRetDef),
    ("js.heap.genRetVal", genRetValDef), ("js.heap.modeIs", modeIsDef), ("js.heap.genStep", genStepDef),
    ("js.heap.listNew", listNewDef arrayIteratorProtoIndex),
    ("js.heap.privateList", listNewDef iteratorProtoIndex), ("js.heap.listStep", listStepDef),
    ("js.heap.iteratorRecord", iteratorRecordDef), ("js.heap.iteratorRead", iteratorReadDef),
    ("js.heap.itOpen", itOpenDef), ("js.heap.itAdvance", itAdvanceDef), ("js.heap.itStep", itStepDef),
    ("js.heap.itClose", itCloseDef), ("js.heap.itCollectGo", itCollectGoDef), ("js.heap.itCollect", itCollectDef),
    ("js.heap.fromIterable", fromIterableDef),
    ("js.heap.itTakeGo", itTakeGoDef), ("js.heap.itTake", itTakeDef), ("js.heap.itResult", itResultDef),
    ("js.heap.iteratorMethod", iteratorMethodDef), ("js.heap.itStepV", itStepVDef), ("js.heap.packDone", packDoneDef),
    ("js.heap.packVal", packValDef) ]

end TypeScriptPlugin.JsIter
