import TypeScriptPlugin.JsSymbols
/-!
# The iteration protocol and generators on the object heap (WG-6638)

Iteration (ECMA-262 7.4) is the protocol of `GetIterator`, `IteratorStep` and `IteratorClose`, written once over the heap:

* `js.heap.itOpen v` is `GetIterator(v, sync)`: an array or a string is walked by a *list iterator* (an object of class 7
  holding the source and a position, read again at every step so elements pushed during the walk are seen); a generator
  object (class 6) and a list iterator are their own iterators; any other object is asked for its `[Symbol.iterator]`
  method (the property `js.heap.wkKey "iterator"`), which is called with the object as `this`, and must answer an object.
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

The well-known symbol `Symbol.iterator` is a symbol object made on first use (`js.heap.wkSym`) and registered under a hidden
key of `Object.prototype`; as a property key it is `js.heap.wkKey "iterator"`, a fixed byte string of odd length (so a class
prototype of the starting heap can name it without the heap index of the symbol).
-/
namespace TypeScriptPlugin.JsIter

open Noema TypeScriptPlugin.JsLib TypeScriptPlugin.JsBuild TypeScriptPlugin.JsLibStd TypeScriptPlugin.JsHeap

def genClass : Int := 6
def listClass : Int := 7

def kontKey : B := strLit "%k"
def stKey : B := strLit "%st"
def srcKey : B := strLit "%src"
def posKey : B := strLit "%i"
def wkSlotKey : B := strLit "%wk"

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
      (iteB (ieq kind (il 1)) (valueCase src [(4, 1, fun _ => src), (5, 1, fun _ => src)] no) no))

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

/-- `Symbol.<name>`: the symbol object, made on first use. Answers its reference. -/
def wkSymDef : DefDecl :=
  defN [vTy, heapTy] resTy (args2 fun nm h =>
    letB (call1 "js.lib.toStr" nm) fun nb =>
    letB (slotsOf (objAt (il 0) h)) fun slots =>
    letB (call3 "js.heap.find" slots (wkRegKey nb) (il 0)) fun ix =>
      iteB (ilt ix (il 0))
        (resCase (callN "js.heap.alloc"
            [ objB (il 5) (refVB (il objectProtoIndex)) bTrue
                (arrPushB slotTy
                  (arrPushB slotTy emptySlots
                    (slotB (strLit "description") (dataPd (strVB (bcat (strLit "Symbol.") nb)) bFalse bFalse bFalse)))
                  (slotB wkSlotKey (dataPd (strVB nb) bFalse bFalse bFalse))),
              h ]) fun r h1 =>
          letB (objAt (il 0) h1) fun o =>
            resB r (setObjAt (il 0)
              (withSlots o (arrPushB slotTy (slotsOf o) (slotB (wkRegKey nb) (dataPd r bFalse bFalse bFalse)))) h1))
        (resB (pdField (slotPd slots ix) 1) h))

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
def listNewDef : DefDecl :=
  defN [vTy, heapTy] resTy (args2 fun src h =>
    callN "js.heap.alloc"
      [ objB (il listClass) (refVB (il objectProtoIndex)) bTrue
          (arrPushB slotTy (arrPushB slotTy emptySlots (slotB srcKey (dataPd src bFalse bFalse bFalse)))
            (slotB posKey (dataPd (numVB fZeroB) bTrue bFalse bTrue))),
        h ])

def notIterableObj : B := typeErr (strLit "object is not iterable")
def notIterable (v : B) : B :=
  typeErr (bcat (call1 "js.lib.toStr" v) (strLit " is not iterable"))

/-- `GetIterator(v)`: the iterator value, or a thrown completion, and the heap that follows. -/
def itOpenDef : DefDecl :=
  defN [vTy, heapTy] resTy (args2 fun v h =>
    refCase v
      (fun id =>
        letB (classOf (objAt id h)) fun cls =>
          iteB (bor (ieq cls (il genClass)) (ieq cls (il listClass))) (resB v h)
            (iteB (bor (ieq cls (il 1)) (ieq cls (il 9))) (callN "js.heap.listNew" [v, h])
              (iteB (bor (ieq cls (il 3)) (ieq cls (il 4)))
                (failB resTy "js.refused.collection-iterator")
                (thenB (callN "js.heap.get" [id, wkIterKey, v, invokeB, h]) fun f h1 =>
                  valueCase f [(0, 0, fun _ => resB notIterableObj h1), (1, 0, fun _ => resB notIterableObj h1)]
                    (thenB (app4B invokeB f v noArgs h1) fun it h2 =>
                      refCase it (fun _ => resB it h2)
                        (resB (typeErr (strLit "Result of the Symbol.iterator method is not an object")) h2))))))
      (valueCase v
        [ (4, 1, fun _ => callN "js.heap.listNew" [call1 "js.lib.iterArr" v, h]),
          (5, 1, fun _ => callN "js.heap.listNew" [v, h]) ]
        (resB (notIterable v) h)))

/-- The property of the iterator-result object `r` named `key`, answered with the heap that follows. -/
def getKey (id key rcv h : B) : B := callN "js.heap.get" [id, key, rcv, invokeB, h]

/-- `IteratorStep` with a resumption mode: `next` (0), `throw` (1) or `return` (2) with argument `arg`. -/
def itStepDef : DefDecl :=
  defN [vTy, .int, vTy, heapTy] resTy (args4 fun it mode arg h =>
    let listStep (id : B) : B :=
      letB (slotsOf (objAt id h)) fun slots =>
        iteB (ieq mode (il 0))
          (letB (pdField (slotPd slots (il 0)) 1) fun src =>
            letB (valueCase (pdField (slotPd slots (il 1)) 1) [(3, 1, fst)] fZeroB) fun i =>
              iteB (fcmpB .lt i (call2 "js.heap.iterLen" src h))
                (resB (iterPack bFalse (call3 "js.heap.iterAt" src i h))
                  (setObjAt id (withSlots (objAt id h)
                    (primB (.arrSet slotTy) [slots, il 1,
                      slotB posKey (dataPd (numVB (fadd i fOneB)) bTrue bFalse bTrue)])) h))
                (resB (iterPack bTrue undefB) h))
          (iteB (ieq mode (il 2)) (resB (iterPack bTrue arg) h) (resB (throwVB arg) h))
    let userStep (id : B) : B :=
      thenB (getKey id (iteB (ieq mode (il 0)) (strLit "next")
                (iteB (ieq mode (il 1)) (strLit "throw") (strLit "return"))) it h) fun f h1 =>
        let absent : B :=
          iteB (ieq mode (il 2)) (resB (iterPack bTrue arg) h1)
            (iteB (ieq mode (il 1)) (resB (throwVB arg) h1) (failB resTy "js.refused.not-callable"))
        valueCase f [(0, 0, fun _ => absent), (1, 0, fun _ => absent)]
          (thenB (app4B invokeB f it (oneArg arg) h1) fun r h2 =>
            refCase r
              (fun rid =>
                thenB (getKey rid (strLit "done") r h2) fun d h3 =>
                  thenB (getKey rid (strLit "value") r h3) fun x h4 =>
                    resB (iterPack (call1 "js.lib.truthyVal" d) x) h4)
              (resB (typeErr (bcat (strLit "Iterator result ")
                  (bcat (call1 "js.lib.toStr" r) (strLit " is not an object")))) h2))
    refCase it
      (fun id =>
        letB (classOf (objAt id h)) fun cls =>
          iteB (ieq cls (il genClass)) (callN "js.heap.genStep" [id, mode, arg, h])
            (iteB (ieq cls (il listClass)) (listStep id) (userStep id)))
      (resB (typeErr (strLit "not an iterator")) h))

/-- `IteratorClose`: the `return` method of the iterator, when it has one. `quiet` ignores an error of the call (the close of
a throw completion). Answers `undefined`, or the thrown completion of the call. -/
def itCloseDef : DefDecl :=
  defN [vTy, .bool, heapTy] resTy (args3 fun it quiet h =>
    refCase it
      (fun id =>
        letB (classOf (objAt id h)) fun cls =>
          let settle (r h' : B) : B :=
            resB (iteB (band (isThrownB r) (bnot quiet)) r undefB) h'
          iteB (ieq cls (il genClass))
            (resCase (callN "js.heap.genStep" [id, il 2, undefB, h]) fun r h1 => settle r h1)
            (iteB (ieq cls (il listClass)) (resB undefB h)
              (resCase (getKey id (strLit "return") it h) fun f h1 =>
                iteB (isThrownB f) (settle f h1)
                  (valueCase f [(0, 0, fun _ => resB undefB h1), (1, 0, fun _ => resB undefB h1)]
                    (resCase (app4B invokeB f it noArgs h1) fun r h2 => settle r h2)))))
      (resB undefB h))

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

/-- `it.next(arg)`, `it.throw(arg)` or `it.return(arg)` (mode 0, 1, 2) on a value typed as an iterator: a generator or a list
iterator is resumed natively and answers an iterator-result object; any other object is called through its method. -/
def iterCallDef : DefDecl :=
  defN [vTy, .int, vTy, heapTy] resTy (args4 fun it mode arg h =>
    refCase it
      (fun id =>
        letB (classOf (objAt id h)) fun cls =>
          iteB (bor (ieq cls (il genClass)) (ieq cls (il listClass)))
            (thenB (callN "js.heap.itStep" [it, mode, arg, h]) fun p h1 => callN "js.heap.itResult" [p, h1])
            (thenB (getKey id (iteB (ieq mode (il 0)) (strLit "next")
                        (iteB (ieq mode (il 1)) (strLit "throw") (strLit "return"))) it h) fun f h1 =>
              app4B invokeB f it (oneArg arg) h1))
      (resB (typeErr (strLit "not an iterator")) h))

/-- `itStep` with the mode as a number value (the mode a continuation was resumed with). -/
def itStepVDef : DefDecl :=
  defN [vTy, vTy, vTy, heapTy] resTy (args4 fun it mode arg h =>
    callN "js.heap.itStep"
      [it, valueCase mode [(3, 1, fun f => ftoIntB (fst f))] (il 0), arg, h])

def packDoneDef : DefDecl := def1 vTy .bool packDone
def packValDef : DefDecl := def1 vTy vTy packVal

/-- The definitions of the iteration library, by identifier. -/
def defs : List (DefId × DefDecl) :=
  [ ("js.heap.patternSource", patternSourceDef), ("js.heap.wkSym", wkSymDef), ("js.heap.genNew", genNewDef), ("js.heap.genRet", genRetDef),
    ("js.heap.genYield", genYieldDef), ("js.heap.genRetMark", genRetMarkDef), ("js.heap.isGenRet", isGenRetDef),
    ("js.heap.genRetVal", genRetValDef), ("js.heap.modeIs", modeIsDef), ("js.heap.genStep", genStepDef),
    ("js.heap.listNew", listNewDef), ("js.heap.itOpen", itOpenDef), ("js.heap.itStep", itStepDef),
    ("js.heap.itClose", itCloseDef), ("js.heap.itCollectGo", itCollectGoDef), ("js.heap.itCollect", itCollectDef),
    ("js.heap.fromIterable", fromIterableDef),
    ("js.heap.itTakeGo", itTakeGoDef), ("js.heap.itTake", itTakeDef), ("js.heap.itResult", itResultDef),
    ("js.heap.iterCall", iterCallDef), ("js.heap.itStepV", itStepVDef), ("js.heap.packDone", packDoneDef),
    ("js.heap.packVal", packValDef) ]

end TypeScriptPlugin.JsIter
