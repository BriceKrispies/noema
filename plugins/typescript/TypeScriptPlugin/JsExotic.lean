import TypeScriptPlugin.JsHeap
import TypeScriptPlugin.JsHost
import TypeScriptPlugin.JsIter
import TypeScriptPlugin.JsBitwise
/-!
# Proxy, Reflect, ArrayBuffer and typed arrays (WG-6642)

Three kinds of exotic object on the heap, by class: a proxy is class 8, a typed array class 9 and an array buffer class 10.
The internal methods of `TypeScriptPlugin.JsHeap` (`getOwn`, `defineOwn`, `hasProperty`, `get`, `set`, `delete`, `ownKeys`,
`getPrototypeOf`, `setPrototypeOf`, `preventExtensions`, `protoHas`) are dispatchers: an object of class 8 or above goes to
`js.exotic.<name>` and any other object to the ordinary body, kept as `js.heap.<name>Ord`.

* **Proxy** (ECMA-262 10.5). The slots `%target` and `%handler` hold the two objects. The traps `apply`, `get`, `set`, `has`
  (through `Reflect.has`) and `deleteProperty` are called with their invariant checks. A method that has
  no trap forwards to the target. A trap that is not modelled (`getOwnPropertyDescriptor`, `defineProperty`, `ownKeys`,
  `getPrototypeOf`, `setPrototypeOf`, `preventExtensions`, and `has` where the heap cannot be threaded) is a named runtime
  refusal when the handler defines it, never an approximation.
* **ArrayBuffer**: an object of class 10 whose `%data` slot holds its bytes (a `str` value of the raw bytes).
* **Typed arrays**: the integer-indexed exotic object (10.4.5) over a buffer: slots `%buf`, `%off`, `%len` (elements),
  `%kind`. Element types 0 Int8, 1 Uint8, 2 Uint8Clamped, 3 Int16, 4 Uint16, 5 Int32, 6 Uint32, 7 Float32, 8 Float64.
  `length`, `byteLength`, `byteOffset` and `buffer` are read through `get`.
-/
namespace TypeScriptPlugin.JsExotic

open Noema TypeScriptPlugin.JsLib TypeScriptPlugin.JsBuild TypeScriptPlugin.JsLibStd TypeScriptPlugin.JsHeap TypeScriptPlugin.JsIter

def proxyClass : Int := 8
def typedClass : Int := 9
def bufClass : Int := 10

def cat (xs : List B) : B := xs.foldl bcat emptyBytes
def pack4 (a b c d : B) : B := arrVB (arrPushB vTy (arrPushB vTy (arrPushB vTy (arrPushB vTy (arrEmptyB vTy) a) b) c) d)
def rangeErr (msg : B) : B := throwVB (errVB (strLit "RangeError") msg)
def numOf (v : B) : B := valueCase v [(3, 1, fst)] fZeroB
def idOf (v : B) : B := refCase v (fun x => x) (il 0)
def rawField (id : B) (i : Nat) (h : B) : B := pdField (slotPd (slotsOf (objAt id h)) (il (Int.ofNat i))) 1
def isPresent (pd : B) : B := bor (pdField pd 0) (pdField pd 4)
def absentV (v : B) : B := valueCase v [(0, 0, fun _ => bTrue), (1, 0, fun _ => bTrue)] bFalse
def truthy (v : B) : B := call1 "js.lib.truthyVal" v
def toS (v : B) : B := call1 "js.lib.toStr" v
def keyBad (key : B) : B := ieq (imod (primB .bytesLen [key]) (il 2)) (il 1)
def beq (a b : B) : B := call2 "js.lib.bytesEq" a b
def bad (h msg : B) : B := call2 "js.heap.materializeError" (typeErr msg) h

/-- ProxyCreate and Reflect both require object references. A class-5
symbol has a heap identity but is still a primitive. -/
private def withObjectRef (t h : B) (k : B → B) (no : B) : B :=
  refCase t (fun id => iteB (ieq (classOf (objAt id h)) (il 5)) no (k id)) no

/-- GetMethod accepts either null or undefined as a missing trap. Accessor
invariants require exactly undefined. Put the sentinel first so SameValue
can discriminate any result without comparing object contents. -/
private def isUndefined (v : B) : B := call2 "js.heap.sameValue" undefB v

/-! ### Proxy -/

def targetOf (id h : B) : B := rawField id 0 h
def handlerOf (id h : B) : B := rawField id 1 h

/-- The trap `name` of the handler of the proxy `id`: a value, and the heap after a getter of the handler. -/
def trapOf (call id : B) (name : String) (h : B) : B :=
  letB (handlerOf id h) fun hv => callN "js.heap.get" [idOf hv, strLit name, hv, call, h]

/-- `GetMethod` on the handler: `absent h'` when there is no trap, `present trap h'` for a function, else a named refusal. -/
def withTrap (call id : B) (name : String) (h : B) (absent : B → B) (present : B → B → B) : B :=
  thenB (trapOf call id name h) fun tr h1 =>
    iteB (absentV tr) (absent h1)
      (iteB (refCase tr (fun x => ieq (classOf (objAt x h1)) (il 2)) bFalse)
        (present tr h1) (failB resTy "js.refused.proxy-trap-not-callable"))

/-- Whether the handler of `id` defines the trap, read without running user code (a getter on the handler is refused). -/
def trapPresent (id : B) (name : String) (h : B) : B :=
  letB (handlerOf id h) fun hv =>
    resCase (callN "js.heap.get" [idOf hv, strLit name, hv, refB "js.heap.noCall", h]) fun v _ => bnot (absentV v)

def callTrap (call tr id h args : B) : B := callN "js.heap.callWith" [call, tr, handlerOf id h, args, h]

/-- Proxy [[Call]] receives the evaluated receiver and argument list.
IsCallable has already checked the target chain without reading the handler.
Capture both slots before GetMethod. The Get uses the ordinary heap getter
contract, including its explicit limit on host-effecting accessors. A missing
trap forwards the original pack directly. An actual trap gets a fresh dense
array, with element identities preserved. Both calls use the caller's invoker. -/
private def pxApplyDef (host : Bool) : DefDecl :=
  let invoke := if host then "js.heap.invokeH" else "js.heap.invoke"
  (if host then JsHost.defE else defN) [.int, vTy, vTy, heapTy] resTy (args4 fun id recv args h =>
    letB (targetOf id h) fun target =>
    letB (handlerOf id h) fun handler =>
    JsRealmDispatch.step (JsRealmDispatch.read handler (strLit "apply") h) fun trap h1 =>
      iteB (absentV trap) (call4 invoke target recv args h1) <|
      iteB (bnot (JsHeap.isCallable trap h1))
        (JsRealmDispatch.typeError "value is not a function" h1) <|
      valueCase args [(5, 1, fun fields =>
        JsRealmDispatch.step (call2 "js.heap.arrayFrom" (fst fields) h1) fun array h2 =>
          call4 invoke trap handler (pack3 target recv array) h2)]
        (failB resTy "js.refused.internal-argument-list"))

/-- Proxy [[Construct]] preserves the supplied newTarget on fallback.
A selected trap sees a fresh array. Its result must be an object. -/
private def pxConstructDef (host : Bool) : DefDecl :=
  let invoke := if host then "js.heap.invokeH" else "js.heap.invoke"
  let construct := if host then "js.heap.constructH" else "js.heap.construct"
  (if host then JsHost.defE else defN) [.int, vTy, vTy, heapTy] resTy (args4 fun id args nt h =>
    letB (targetOf id h) fun target =>
    letB (handlerOf id h) fun handler =>
    JsRealmDispatch.step (JsRealmDispatch.read handler (strLit "construct") h) fun trap h1 =>
      iteB (absentV trap) (call4 construct target args nt h1) <|
      iteB (bnot (JsHeap.isCallable trap h1))
        (JsRealmDispatch.typeError "construct is not a function" h1) <|
      valueCase args [(5, 1, fun fields =>
        JsRealmDispatch.step (call2 "js.heap.arrayFrom" (fst fields) h1) fun array h2 =>
        JsRealmDispatch.step (call4 invoke trap handler (pack3 target array nt) h2) fun v h3 =>
          iteB (JsRealmDispatch.primitive v h3)
            (JsRealmDispatch.typeError "construct trap returned non-object" h3)
            (call2 "js.heap.promote" v h3))]
        (failB resTy "js.refused.internal-argument-list"))

def pxGet : DefDecl :=
  defN [.int, .bytes, vTy, callTy, heapTy] resTy (args5 fun id key rcv call h =>
    letB (targetOf id h) fun tv =>
      letB (idOf tv) fun tid =>
        withTrap call id "get" h (fun h1 => callN "js.heap.get" [tid, key, rcv, call, h1])
          (fun tr h1 =>
            iteB (keyBad key) (failB resTy "js.refused.proxy-symbol-key")
              (thenB (callTrap call tr id h1 (pack3 tv (strVB key) rcv)) fun r h2 =>
                withPd (callN "js.heap.getOwn" [tid, key, h2]) fun ds =>
                  iteB (band (isPresent (pdB ds)) (bnot (fld ds 11)))
                    (iteB (bnot (fld ds 4))
                      (iteB (fld ds 3) (resB r h2)
                        (iteB (call2 "js.heap.sameValue" r (fld ds 1)) (resB r h2)
                          (bad h2 (cat [strLit "'get' on proxy: property '", key,
                            strLit "' is a read-only and non-configurable data property on the proxy target but the proxy did not return its actual value (expected '",
                            toS (fld ds 1), strLit "' but got '", toS r, strLit "')"]))))
                      (iteB (isUndefined (fld ds 5))
                        (iteB (isUndefined r) (resB r h2)
                          (bad h2 (cat [strLit "'get' on proxy: property '", key,
                            strLit "' is a non-configurable accessor property on the proxy target and does not have a getter function, but the trap did not return 'undefined' (got '",
                            toS r, strLit "')"])))
                        (resB r h2)))
                    (resB r h2))))

def pxSet : DefDecl :=
  defN [.int, .bytes, vTy, vTy, callTy, heapTy] resTy (args6 fun id key v rcv call h =>
    letB (targetOf id h) fun tv =>
      letB (idOf tv) fun tid =>
        withTrap call id "set" h (fun h1 => callN "js.heap.set" [tid, key, v, rcv, call, h1])
          (fun tr h1 =>
            iteB (keyBad key) (failB resTy "js.refused.proxy-symbol-key")
              (thenB (callTrap call tr id h1 (pack4 tv (strVB key) v rcv)) fun r h2 =>
                iteB (bnot (truthy r)) (resB fV h2)
                  (withPd (callN "js.heap.getOwn" [tid, key, h2]) fun ds =>
                    iteB (band (isPresent (pdB ds)) (bnot (fld ds 11)))
                      (iteB (bnot (fld ds 4))
                        (iteB (fld ds 3) (resB tV h2)
                          (iteB (call2 "js.heap.sameValue" v (fld ds 1)) (resB tV h2)
                            (bad h2 (cat [strLit "'set' on proxy: trap returned truish for property '", key,
                              strLit "' which exists in the proxy target as a non-configurable and non-writable data property with a different value"]))))
                        (iteB (isUndefined (fld ds 7))
                          (bad h2 (cat [strLit "'set' on proxy: trap returned truish for property '", key,
                            strLit "' which exists in the proxy target as a non-configurable and non-writable accessor property without a setter"]))
                          (resB tV h2)))
                      (resB tV h2)))))

/-- `[[Set]]` answered false through `put`: with a `set` trap it is V8's TypeError, without one the target's own rejection. -/
def pxRejected : DefDecl :=
  defN [.int, .bytes, heapTy] resTy (args3 fun id key h =>
    iteB (trapPresent id "set" h)
      (bad h (cat [strLit "'set' on proxy: trap returned falsish for property '", key, strLit "'"]))
      (callN "js.heap.rejectedWrite" [idOf (targetOf id h), key, h]))

/-- `[[HasProperty]]` with the heap threaded (`Reflect.has`): the value `true` or `false`. -/
def pxHasH : DefDecl :=
  defN [.int, .bytes, heapTy] resTy (args3 fun id key h =>
    iteB (ieq (classOf (objAt id h)) (il proxyClass))
      (letB (idOf (targetOf id h)) fun tid =>
        withTrap (refB "js.heap.invoke") id "has" h
          (fun h1 => callN "js.exotic.hasH" [tid, key, h1])
          (fun tr h1 =>
            iteB (keyBad key) (failB resTy "js.refused.proxy-symbol-key")
              (thenB (callTrap (refB "js.heap.invoke") tr id h1 (pack2 (targetOf id h1) (strVB key))) fun r h2 =>
                iteB (truthy r) (resB tV h2)
                  (withPd (callN "js.heap.getOwn" [tid, key, h2]) fun ds =>
                    iteB (isPresent (pdB ds))
                      (iteB (bnot (fld ds 11))
                        (bad h2 (cat [strLit "'has' on proxy: trap returned falsish for property '", key,
                          strLit "' which exists in the proxy target as non-configurable"]))
                        (iteB (extOf (objAt tid h2)) (resB fV h2)
                          (bad h2 (cat [strLit "'has' on proxy: trap returned falsish for property '", key,
                            strLit "' but the proxy target is not extensible"]))))
                      (resB fV h2)))))
      (resB (boolVB (callN "js.heap.hasProperty" [id, key, h])) h))

def pxDelete : DefDecl :=
  defN [.int, .bytes, heapTy] resTy (args3 fun id key h =>
    letB (idOf (targetOf id h)) fun tid =>
      withTrap (refB "js.heap.invoke") id "deleteProperty" h
        (fun h1 => callN "js.heap.delete" [tid, key, h1])
        (fun tr h1 =>
          iteB (keyBad key) (failB resTy "js.refused.proxy-symbol-key")
            (thenB (callTrap (refB "js.heap.invoke") tr id h1 (pack2 (targetOf id h1) (strVB key))) fun r h2 =>
              iteB (bnot (truthy r)) (resB fV h2)
                (withPd (callN "js.heap.getOwn" [tid, key, h2]) fun ds =>
                  iteB (isPresent (pdB ds))
                    (iteB (bnot (fld ds 11))
                      (bad h2 (cat [strLit "'deleteProperty' on proxy: trap returned truish for property '", key,
                        strLit "' which is non-configurable in the proxy target"]))
                      (iteB (extOf (objAt tid h2)) (resB tV h2)
                        (bad h2 (cat [strLit "'deleteProperty' on proxy: trap returned truish for property '", key,
                          strLit "' but the proxy target is non-extensible"]))))
                    (resB tV h2)))))

/-- The methods that read only (no heap result): a defined trap is a named refusal, an absent one forwards. -/
def pxGetOwn : DefDecl :=
  defN [.int, .bytes, heapTy] pdTy (args3 fun id key h =>
    iteB (trapPresent id "getOwnPropertyDescriptor" h) (failB pdTy "js.refused.proxy-trap-getOwnPropertyDescriptor")
      (callN "js.heap.getOwn" [idOf (targetOf id h), key, h]))

def pxHas : DefDecl :=
  defN [.int, .bytes, heapTy] .bool (args3 fun id key h =>
    iteB (trapPresent id "has" h) (failB .bool "js.refused.proxy-trap-has")
      (callN "js.heap.hasProperty" [idOf (targetOf id h), key, h]))

def pxOwnKeys : DefDecl :=
  defN [.int, heapTy] vTy (args2 fun id h =>
    iteB (trapPresent id "ownKeys" h) (failB vTy "js.refused.proxy-trap-ownKeys")
      (callN "js.heap.ownKeys" [idOf (targetOf id h), h]))

def pxGetProto : DefDecl :=
  defN [.int, heapTy] vTy (args2 fun id h =>
    iteB (trapPresent id "getPrototypeOf" h) (failB vTy "js.refused.proxy-trap-getPrototypeOf")
      (callN "js.heap.getPrototypeOf" [idOf (targetOf id h), h]))

def pxSetProto : DefDecl :=
  defN [.int, vTy, heapTy] resTy (args3 fun id v h =>
    iteB (trapPresent id "setPrototypeOf" h) (failB resTy "js.refused.proxy-trap-setPrototypeOf")
      (callN "js.heap.setPrototypeOf" [idOf (targetOf id h), v, h]))

def pxPrevent : DefDecl :=
  defN [.int, heapTy] heapTy (args2 fun id h =>
    iteB (trapPresent id "preventExtensions" h) (failB heapTy "js.refused.proxy-trap-preventExtensions")
      (callN "js.heap.preventExtensions" [idOf (targetOf id h), h]))

def pxDefine : DefDecl :=
  defN [.int, .bytes, pdTy, heapTy] resTy (args4 fun id key pd h =>
    iteB (trapPresent id "defineProperty" h) (failB resTy "js.refused.proxy-trap-defineProperty")
      (callN "js.heap.defineOwn" [idOf (targetOf id h), key, pd, h]))

def pxProtoHas : DefDecl :=
  defN [.int, .int, heapTy] .bool (args3 fun t id h =>
    iteB (trapPresent id "getPrototypeOf" h) (failB .bool "js.refused.proxy-trap-getPrototypeOf")
      (callN "js.heap.protoHas" [t, idOf (targetOf id h), h]))

/-- `new Proxy(target, handler)`. -/
def proxyNew : DefDecl :=
  defN [vTy, vTy, heapTy] resTy (args3 fun t hd h =>
    let invalid := bad h (strLit "Cannot create proxy with a non-object as target or handler")
    withObjectRef t h
      (fun _ => withObjectRef hd h
        (fun _ => callN "js.heap.alloc"
          [ objB (il proxyClass) nullB bTrue
              (arrPushB slotTy (arrPushB slotTy emptySlots (slotB (strLit "%target") (dataPd t bFalse bFalse bFalse)))
                (slotB (strLit "%handler") (dataPd hd bFalse bFalse bFalse))), h ])
        invalid)
      invalid)

/-! ### Element types -/

def kindName (k : B) : B :=
  iteB (ieq k (il 0)) (strLit "Int8Array") (iteB (ieq k (il 1)) (strLit "Uint8Array")
    (iteB (ieq k (il 2)) (strLit "Uint8ClampedArray") (iteB (ieq k (il 3)) (strLit "Int16Array")
      (iteB (ieq k (il 4)) (strLit "Uint16Array") (iteB (ieq k (il 5)) (strLit "Int32Array")
        (iteB (ieq k (il 6)) (strLit "Uint32Array") (iteB (ieq k (il 7)) (strLit "Float32Array") (strLit "Float64Array"))))))))

def elemSize (k : B) : B :=
  iteB (ilt k (il 3)) (il 1) (iteB (ilt k (il 5)) (il 2) (iteB (ilt k (il 8)) (il 4) (il 8)))

/-- The element of kind `k` at byte position `pos` of `bytes`, as a binary64. -/
def taRead : DefDecl :=
  def3 .bytes .int .int .f64 fun bytes k pos =>
    let u8 : B := primB (.iToInt .u8) [primB (.bytesGet (.int .u8)) [bytes, pos]]
    let u16 : B := primB (.iToInt .u16) [primB (.bytesGet (.int .u16)) [bytes, pos]]
    iteB (ieq k (il 0)) (fofIntB (iteB (ile (il 128) u8) (isub u8 (il 256)) u8))
      (iteB (ilt k (il 3)) (fofIntB u8)
        (iteB (ieq k (il 3)) (fofIntB (iteB (ile (il 32768) u16) (isub u16 (il 65536)) u16))
          (iteB (ieq k (il 4)) (fofIntB u16)
            (iteB (ieq k (il 5)) (fofIntB (primB (.iToInt .i32) [primB (.bytesGet (.int .i32)) [bytes, pos]]))
              (iteB (ieq k (il 6)) (fofIntB (primB (.iToInt .u32) [primB (.bytesGet (.int .u32)) [bytes, pos]]))
                (iteB (ieq k (il 7)) (primB .fExt [primB (.bytesGet (.float .f32)) [bytes, pos]])
                  (primB (.bytesGet (.float .f64)) [bytes, pos])))))))

/-- `ToUint8Clamp`: the nearest integer of `x` in `0..255`, ties to even. -/
def clamp8 (x : B) : B :=
  iteB (bor (fnanB x) (fcmpB .le x fZeroB)) (il 0)
    (iteB (fcmpB .ge x (fl 0x406FE00000000000)) (il 255)
      (letB (call1 "js.lib.floor" x) fun f =>
        letB (fsub x f) fun d =>
          iteB (fcmpB .lt d (fl 0x3FE0000000000000)) (ftoIntB f)
            (iteB (fcmpB .lt (fl 0x3FE0000000000000) d) (iadd (ftoIntB f) (il 1))
              (iteB (ieq (imod (ftoIntB f) (il 2)) (il 0)) (ftoIntB f) (iadd (ftoIntB f) (il 1))))))

/-- The bytes after storing the number `x` as an element of kind `k` at byte position `pos`. -/
def taWrite : DefDecl :=
  def4 .bytes .int .int .f64 .bytes fun bytes k pos x =>
    letB (JsBitwise.toU32Int x) fun u =>
      let set8 (v : B) : B := primB (.bytesSet (.int .u8)) [bytes, pos, primB (.iOfInt .u8) [v]]
      let set16 (v : B) : B := primB (.bytesSet (.int .u16)) [bytes, pos, primB (.iOfInt .u16) [v]]
      iteB (ilt k (il 2)) (set8 (imod u (il 256)))
        (iteB (ieq k (il 2)) (set8 (clamp8 x))
          (iteB (ilt k (il 5)) (set16 (imod u (il 65536)))
            (iteB (ilt k (il 7)) (primB (.bytesSet (.int .u32)) [bytes, pos, primB (.iOfInt .u32) [u]])
              (iteB (ieq k (il 7)) (primB (.bytesSet (.float .f32)) [bytes, pos, primB .fTrunc [x]])
                (primB (.bytesSet (.float .f64)) [bytes, pos, x])))))

/-! ### Array buffer and typed array objects -/

def dataKey : B := strLit "%data"
def bufBytes (bid h : B) : B := valueCase (rawField bid 0 h) [(4, 1, fst)] emptyBytes
def zeroBytes (n : B) : B := primB .bytesMake [n, litB (.u8 0)]
def bufSlots (bytes : B) : B := arrPushB slotTy emptySlots (slotB dataKey (dataPd (strVB bytes) bFalse bFalse bFalse))

def taBuf (id h : B) : B := idOf (rawField id 0 h)
def taOff (id h : B) : B := ftoIntB (numOf (rawField id 1 h))
def taLen (id h : B) : B := ftoIntB (numOf (rawField id 2 h))
def taKind (id h : B) : B := ftoIntB (numOf (rawField id 3 h))

/-- The element `i` of the typed array `id`, as a binary64. -/
def taGetAt (id i h : B) : B :=
  letB (taKind id h) fun k =>
    callN "js.typed.read" [bufBytes (taBuf id h) h, k, iadd (taOff id h) (imul i (elemSize k))]

/-- The heap after storing the number `x` as element `i` of the typed array `id`. -/
def taPut (id i x h : B) : B :=
  letB (taBuf id h) fun bid =>
    letB (taKind id h) fun k =>
      setObjAt bid (withSlots (objAt bid h)
        (bufSlots (callN "js.typed.write" [bufBytes bid h, k, iadd (taOff id h) (imul i (elemSize k)), x]))) h

/-- The kind of a property key of a typed array: `-2` not a canonical numeric string (an ordinary key), `-1` a numeric key that
is not a valid index, otherwise the index. -/
def keyKind : DefDecl :=
  def2 .bytes .int .int fun key len =>
    letB (call1 "js.lib.strToNum" key) fun n =>
      iteB (bor (beq key (strLit "-0")) (beq (call1 "js.lib.numToStr" n) key))
        (iteB (beq key (strLit "-0")) (il (-1))
          (iteB (band (fcmpB .lt (fabsB n) fInf)
                  (band (fcmpB .eq (fofIntB (ftoIntB n)) n) (band (fcmpB .ge n fZeroB) (fcmpB .lt n (fofIntB len)))))
            (ftoIntB n) (il (-1))))
        (il (-2))

def isLenKey (key : B) : B :=
  bor (bor (beq key (strLit "length")) (beq key (strLit "byteLength"))) (bor (beq key (strLit "byteOffset")) (beq key (strLit "buffer")))

def tyGet : DefDecl :=
  defN [.int, .bytes, vTy, callTy, heapTy] resTy (args5 fun id key rcv call h =>
    letB (taLen id h) fun len =>
      letB (call2 "js.typed.keyKind" key len) fun k =>
        iteB (ile (il 0) k) (resB (numVB (taGetAt id k h)) h)
          (iteB (ieq k (il (-1))) (resB undefB h)
            (iteB (beq key (strLit "length")) (resB (numVB (fofIntB len)) h)
              (iteB (beq key (strLit "byteLength")) (resB (numVB (fofIntB (imul len (elemSize (taKind id h))))) h)
                (iteB (beq key (strLit "byteOffset")) (resB (numVB (fofIntB (taOff id h))) h)
                  (iteB (beq key (strLit "buffer")) (resB (rawField id 0 h) h)
                    (callN "js.heap.getOrd" [id, key, rcv, call, h])))))))

def tySet : DefDecl :=
  defN [.int, .bytes, vTy, vTy, callTy, heapTy] resTy (args6 fun id key v rcv call h =>
    letB (taLen id h) fun len =>
      letB (call2 "js.typed.keyKind" key len) fun k =>
        iteB (ilt (il (-2)) k)
          (iteB (valueCase rcv [(13, 1, fun f => ieq (fst f) id)] bFalse)
            (letB (call1 "js.lib.toNumber" v) fun x =>
              resB tV (iteB (ile (il 0) k) (taPut id k x h) h))
            (failB resTy "js.refused.typed-array-receiver"))
          (callN "js.heap.setOrd" [id, key, v, rcv, call, h]))

def tyGetOwn : DefDecl :=
  defN [.int, .bytes, heapTy] pdTy (args3 fun id key h =>
    letB (call2 "js.typed.keyKind" key (taLen id h)) fun k =>
      iteB (ile (il 0) k) (dataPd (numVB (taGetAt id k h)) bTrue bTrue bTrue)
        (iteB (ieq k (il (-1))) pdNone (callN "js.heap.getOwnOrd" [id, key, h])))

def tyHas : DefDecl :=
  defN [.int, .bytes, heapTy] .bool (args3 fun id key h =>
    letB (call2 "js.typed.keyKind" key (taLen id h)) fun k =>
      iteB (ilt (il (-2)) k) (ile (il 0) k)
        (iteB (isLenKey key) bTrue (callN "js.heap.hasPropertyOrd" [id, key, h])))

def tyDelete : DefDecl :=
  defN [.int, .bytes, heapTy] resTy (args3 fun id key h =>
    letB (call2 "js.typed.keyKind" key (taLen id h)) fun k =>
      iteB (ilt (il (-2)) k) (resB (boolVB (ilt k (il 0))) h) (callN "js.heap.deleteOrd" [id, key, h]))

def tyDefine : DefDecl :=
  defN [.int, .bytes, pdTy, heapTy] resTy (args4 fun id key pd h =>
    letB (call2 "js.typed.keyKind" key (taLen id h)) fun k =>
      iteB (ilt (il (-2)) k)
        (iteB (bor (ilt k (il 0))
              (bor (band (pdField pd 10) (bnot (pdField pd 11)))
                (bor (band (pdField pd 8) (bnot (pdField pd 9)))
                  (bor (bor (pdField pd 4) (pdField pd 6)) (band (pdField pd 2) (bnot (pdField pd 3)))))))
          (resB fV h)
          (iteB (pdField pd 0)
            (letB (call1 "js.lib.toNumber" (pdField pd 1)) fun x => resB tV (taPut id k x h))
            (resB tV h)))
      (callN "js.heap.defineOwnOrd" [id, key, pd, h]))

def keysGo : DefDecl :=
  defN [.int, .int, .array vTy] vTy (fun
    | [len, i, acc] =>
      iteB (ile len i) (arrVB acc)
        (callN "js.typed.keysGo" [len, iadd i (il 1), arrPushB vTy acc (strVB (call1 "js.lib.numToStr" (fofIntB i)))])
    | _ => failB vTy "js.refused.internal-arity")

def tyOwnKeys : DefDecl :=
  defN [.int, heapTy] vTy (args2 fun id h => callN "js.typed.keysGo" [taLen id h, il 0, arrEmptyB vTy])

def bufGet : DefDecl :=
  defN [.int, .bytes, vTy, callTy, heapTy] resTy (args5 fun id key rcv call h =>
    iteB (beq key (strLit "byteLength")) (resB (numVB (fofIntB (primB .bytesLen [bufBytes id h]))) h)
      (callN "js.heap.getOrd" [id, key, rcv, call, h]))

/-! ### Constructors -/

/-- A typed array of kind `k` over the buffer `bref` (a reference), from byte `off`, of `len` elements. -/
def taMake : DefDecl :=
  defN [.int, vTy, .int, .int, heapTy] resTy (args5 fun k bref off len h =>
    callN "js.heap.alloc"
      [ objB (il typedClass) (refVB (il objectProtoIndex)) bTrue
          (arrPushB slotTy (arrPushB slotTy (arrPushB slotTy (arrPushB slotTy emptySlots
            (slotB (strLit "%buf") (dataPd bref bFalse bFalse bFalse)))
            (slotB (strLit "%off") (dataPd (numVB (fofIntB off)) bFalse bFalse bFalse)))
            (slotB (strLit "%len") (dataPd (numVB (fofIntB len)) bFalse bFalse bFalse)))
            (slotB (strLit "%kind") (dataPd (numVB (fofIntB k)) bFalse bFalse bFalse))), h ])

def bufMake : DefDecl :=
  defN [.int, heapTy] resTy (args2 fun n h =>
    callN "js.heap.alloc" [objB (il bufClass) (refVB (il objectProtoIndex)) bTrue (bufSlots (zeroBytes n)), h])

/-- A typed array of `len` zeroed elements. -/
def taFresh : DefDecl :=
  defN [.int, .int, heapTy] resTy (args3 fun k len h =>
    resCase (callN "js.typed.bufMake" [imul len (elemSize k), h]) fun bref h1 =>
      callN "js.typed.make" [k, bref, il 0, len, h1])

/-- The loop that stores the elements of `src` (read through `iterAt`) into the typed array `id`. -/
def fillGo : DefDecl :=
  defN [.int, vTy, .int, .int, heapTy] resTy (fun
    | [id, src, i, n, h] =>
      iteB (ile n i) (resB undefB h)
        (letB (call1 "js.lib.toNumber" (call3 "js.heap.iterAt" src (fofIntB i) h)) fun x =>
          callN "js.typed.fillGo" [id, src, iadd i (il 1), n, taPut id i x h])
    | _ => failB resTy "js.refused.internal-arity")

/-- `ToIndex` of a number: the truncated value (NaN is 0), or `-1` when it is negative or above `2^30`. -/
def toIndex (x : B) : B :=
  letB (call1 "js.lib.trunc" (iteB (fnanB x) fZeroB x)) fun t =>
    iteB (bor (fcmpB .lt t fZeroB) (fcmpB .gt t (fl 0x41D0000000000000))) (il (-1)) (ftoIntB t)

def taNew : DefDecl :=
  defN [.int, vTy, vTy, vTy, heapTy] resTy (args5 fun k a0 a1 a2 h =>
    let badLen (x : B) : B := resB (rangeErr (bcat (strLit "Invalid typed array length: ") (call1 "js.lib.numToStr" x))) h
    valueCase a0
      [ (0, 0, fun _ => callN "js.typed.fresh" [k, il 0, h]),
        (3, 1, fun f =>
          letB (toIndex (fst f)) fun n =>
            iteB (ilt n (il 0)) (badLen (fst f)) (callN "js.typed.fresh" [k, n, h])),
        (5, 1, fun _ =>
          letB (ftoIntB (call2 "js.heap.iterLen" a0 h)) fun n =>
            resCase (callN "js.typed.fresh" [k, n, h]) fun r h1 =>
              resCase (callN "js.typed.fillGo" [idOf r, a0, il 0, n, h1]) fun _ h2 => resB r h2),
        (13, 1, fun f =>
          letB (fst f) fun sid =>
            letB (classOf (objAt sid h)) fun cls =>
              iteB (ieq cls (il bufClass))
                (letB (primB .bytesLen [bufBytes sid h]) fun blen =>
                  letB (valueCase a1 [(0, 0, fun _ => il 0), (3, 1, fun g => toIndex (fst g))] (il (-2))) fun off =>
                    iteB (ilt off (il (-1))) (failB resTy "js.refused.typed-array-argument")
                      (iteB (ieq off (il (-1)))
                        (resB (rangeErr (bcat (strLit "Start offset ") (bcat (call1 "js.lib.numToStr" (numOf a1))
                          (strLit " is outside the bounds of the buffer")))) h)
                        (iteB (ieq (imod off (elemSize k)) (il 0))
                          (iteB (absentV a2)
                            (iteB (ilt blen off)
                              (resB (rangeErr (bcat (strLit "Start offset ") (bcat (call1 "js.lib.numToStr" (fofIntB off))
                                (strLit " is outside the bounds of the buffer")))) h)
                              (iteB (ieq (imod (isub blen off) (elemSize k)) (il 0))
                                (callN "js.typed.make" [k, a0, off, idiv (isub blen off) (elemSize k), h])
                                (resB (rangeErr (cat [strLit "byte length of ", kindName k,
                                  strLit " should be a multiple of ", call1 "js.lib.numToStr" (fofIntB (elemSize k))])) h)))
                            (valueCase a2
                              [(3, 1, fun g =>
                                letB (toIndex (fst g)) fun n =>
                                  iteB (ilt n (il 0)) (badLen (fst g))
                                    (iteB (ilt blen (iadd off (imul n (elemSize k)))) (badLen (fst g))
                                      (callN "js.typed.make" [k, a0, off, n, h])))]
                              (failB resTy "js.refused.typed-array-argument")))
                          (resB (rangeErr (cat [strLit "start offset of ", kindName k,
                            strLit " should be a multiple of ", call1 "js.lib.numToStr" (fofIntB (elemSize k))])) h))))
                (iteB (bor (ieq cls (il 1)) (ieq cls (il typedClass)))
                  (letB (ftoIntB (call2 "js.heap.iterLen" a0 h)) fun n =>
                    resCase (callN "js.typed.fresh" [k, n, h]) fun r h1 =>
                      resCase (callN "js.typed.fillGo" [idOf r, a0, il 0, n, h1]) fun _ h2 => resB r h2)
                  (failB resTy "js.refused.typed-array-argument"))) ]
      (failB resTy "js.refused.typed-array-argument"))

def bufNew : DefDecl :=
  defN [vTy, heapTy] resTy (args2 fun a0 h =>
    valueCase a0
      [ (0, 0, fun _ => callN "js.typed.bufMake" [il 0, h]),
        (3, 1, fun f =>
          letB (toIndex (fst f)) fun n =>
            iteB (ilt n (il 0))
              (iteB (fcmpB .lt (fst f) fZeroB) (resB (rangeErr (strLit "Invalid array buffer length")) h)
                (failB resTy "js.refused.array-buffer-size"))
              (callN "js.typed.bufMake" [n, h])) ]
      (failB resTy "js.refused.array-buffer-argument"))

/-- `ArrayBuffer.isView(v)`: a typed array (a `DataView` is not modelled). -/
def isView : DefDecl :=
  defN [vTy, heapTy] resTy (args2 fun v h =>
    resB (boolVB (refCase v (fun id => ieq (classOf (objAt id h)) (il typedClass)) bFalse)) h)

/-- `v instanceof ArrayBuffer`. -/
def isBuffer : DefDecl :=
  defN [vTy, heapTy] .bool (args2 fun v h =>
    refCase v (fun id => ieq (classOf (objAt id h)) (il bufClass)) bFalse)

/-! ### Reflect -/

def nonObj (nm : String) (h : B) : B := call2 "js.heap.materializeError" (typeErr (strLit ("Reflect." ++ nm ++ " called on non-object"))) h

/-- `o[k]` with the getters and traps run: the value and the heap. -/
def getElemH : DefDecl :=
  defN [vTy, vTy, heapTy] resTy (args3 fun v k h =>
    refCase v (fun id => callN "js.heap.get" [id, callN "js.heap.toKeyH" [k, h], v, invokeB, h])
      (resB (call2 "js.lib.idxGet" v k) h))

def reflGet : DefDecl :=
  defN [vTy, vTy, vTy, .bool, heapTy] resTy (args5 fun t k rcv has h =>
    withObjectRef t h (fun id => callN "js.heap.get" [id, callN "js.heap.toKeyH" [k, h], iteB has rcv t, invokeB, h]) (nonObj "get" h))

def reflSet : DefDecl :=
  defN [vTy, vTy, vTy, vTy, .bool, heapTy] resTy (args6 fun t k v rcv has h =>
    withObjectRef t h (fun id => callN "js.heap.set" [id, callN "js.heap.toKeyH" [k, h], v, iteB has rcv t, invokeB, h]) (nonObj "set" h))

def reflHas : DefDecl :=
  defN [vTy, vTy, heapTy] resTy (args3 fun t k h =>
    withObjectRef t h (fun id => callN "js.exotic.hasH" [id, callN "js.heap.toKeyH" [k, h], h]) (nonObj "has" h))

def reflDelete : DefDecl :=
  defN [vTy, vTy, heapTy] resTy (args3 fun t k h =>
    withObjectRef t h (fun id => callN "js.heap.delete" [id, callN "js.heap.toKeyH" [k, h], h]) (nonObj "deleteProperty" h))

def reflOwnKeys : DefDecl :=
  defN [vTy, heapTy] resTy (args2 fun t h =>
    withObjectRef t h (fun id => callN "js.heap.promote" [callN "js.heap.ownKeys" [id, h], h]) (nonObj "ownKeys" h))

def reflGetProto : DefDecl :=
  defN [vTy, heapTy] resTy (args2 fun t h =>
    withObjectRef t h (fun id => resB (callN "js.heap.getPrototypeOf" [id, h]) h) (nonObj "getPrototypeOf" h))

/-- Preserve the boolean completion and the live heap, including a rejected
cycle or a non-extensible receiver. Symbols are primitive despite their heap
identity. Never mutate a synthetic intrinsic prototype or invent identity
for a host value. -/
def reflSetProto : DefDecl :=
  defN [vTy, vTy, heapTy] resTy (args3 fun target proto h =>
    let unsupported := failB resTy "js.refused.reflect-prototype"
    refCase target (fun id =>
      let apply := callN "js.heap.setPrototypeOf" [id, proto, h]
      iteB (ilt id (il intrinsicPrototypes.length)) unsupported
        (iteB (ieq (classOf (objAt id h)) (il 5)) (nonObj "setPrototypeOf" h)
          (valueCase proto [
            (1, 0, fun _ => apply),
            (13, 1, fun fs => iteB (ieq (classOf (objAt (fst fs) h)) (il 5)) unsupported apply)]
            unsupported))) unsupported)

/-- Existing Reflect implementations are selected by the captured
function identity. Keep their previous arity limits at the point of use.
A replaced method never enters this definition. -/
private def reflectDispatchDef : DefDecl :=
  def3 .int vTy heapTy resTy fun id args h =>
    letB (ftoIntB (call1 "js.lib.arrLenNum" args)) fun n =>
    let a (i : Int) := call2 "js.lib.idxGet" args (numVB (fofIntB (il i)))
    let invalid := failB resTy "js.refused.internal-reflect-method"
    reflectMethods.zipIdx.foldr (fun (spec, i) rest =>
      let arity := il (Int.ofNat spec.2)
      let optional := ieq n (iadd arity (il 1))
      let accepts := if spec.1 == "get" || spec.1 == "set" then bor (ieq n arity) optional else ieq n arity
      let body := match spec.1 with
        | "get" => callN "js.reflect.get" [a 0, a 1, a 2, optional, h]
        | "set" => callN "js.reflect.set" [a 0, a 1, a 2, a 3, optional, h]
        | "has" => call3 "js.reflect.has" (a 0) (a 1) h
        | "deleteProperty" => call3 "js.reflect.delete" (a 0) (a 1) h
        | "ownKeys" => call2 "js.reflect.ownKeys" (a 0) h
        | "getPrototypeOf" => call2 "js.reflect.getPrototypeOf" (a 0) h
        | "setPrototypeOf" => call3 "js.reflect.setPrototypeOf" (a 0) (a 1) h
        | _ => invalid
      iteB (ieq id (il (reflectMethodIndex i)))
        (iteB accepts body (failB resTy "js.refused.call-arity")) rest) invalid

/-! ### The dispatch of the internal methods -/

/-- `js.exotic.<name>`: by class, a proxy, a typed array or an array buffer (the listed ones), else the ordinary body. -/
def exoticDispatch (name : String) (tys : List Ty) (cod : Ty) (idIdx : Nat) (cases : List (Int × String)) : DefDecl :=
  defN tys cod fun args =>
    let id := args.getD idIdx (failB .int "js.refused.internal-arity")
    let h := args.getD (args.length - 1) (failB heapTy "js.refused.internal-arity")
    letB (classOf (objAt id h)) fun cls =>
      cases.foldr (fun (p : Int × String) acc => iteB (ieq cls (il p.1)) (callN p.2 args) acc)
        (callN ("js.heap." ++ name ++ "Ord") args)

def defs : List (DefId × DefDecl) :=
  [ ("js.proxy.get", pxGet), ("js.proxy.set", pxSet), ("js.proxy.rejected", pxRejected), ("js.exotic.hasH", pxHasH),
    ("js.proxy.delete", pxDelete), ("js.proxy.getOwn", pxGetOwn), ("js.proxy.has", pxHas), ("js.proxy.ownKeys", pxOwnKeys),
    ("js.proxy.getProto", pxGetProto), ("js.proxy.setProto", pxSetProto), ("js.proxy.prevent", pxPrevent),
    ("js.proxy.define", pxDefine), ("js.proxy.protoHas", pxProtoHas), ("js.proxy.new", proxyNew),
    ("js.proxy.construct", pxConstructDef false), ("js.proxy.constructH", pxConstructDef true),
    ("js.proxy.apply", pxApplyDef false), ("js.proxy.applyH", pxApplyDef true),
    ("js.typed.read", taRead), ("js.typed.write", taWrite), ("js.typed.keyKind", keyKind), ("js.typed.get", tyGet),
    ("js.typed.set", tySet), ("js.typed.getOwn", tyGetOwn), ("js.typed.has", tyHas), ("js.typed.delete", tyDelete),
    ("js.typed.define", tyDefine), ("js.typed.keysGo", keysGo), ("js.typed.ownKeys", tyOwnKeys), ("js.buf.get", bufGet),
    ("js.typed.make", taMake), ("js.typed.bufMake", bufMake), ("js.typed.fresh", taFresh), ("js.typed.fillGo", fillGo),
    ("js.reflect.dispatch", reflectDispatchDef),
    ("js.typed.new", taNew), ("js.reflect.get", reflGet), ("js.exotic.getElemH", getElemH), ("js.reflect.set", reflSet), ("js.reflect.has", reflHas),
    ("js.reflect.delete", reflDelete), ("js.reflect.ownKeys", reflOwnKeys), ("js.reflect.getPrototypeOf", reflGetProto), ("js.reflect.setPrototypeOf", reflSetProto), ("js.buf.new", bufNew), ("js.typed.isView", isView), ("js.typed.isBuffer", isBuffer),
    ("js.exotic.getOwn", exoticDispatch "getOwn" [.int, .bytes, heapTy] pdTy 0 [(8, "js.proxy.getOwn"), (9, "js.typed.getOwn")]),
    ("js.exotic.defineOwn", exoticDispatch "defineOwn" [.int, .bytes, pdTy, heapTy] resTy 0 [(8, "js.proxy.define"), (9, "js.typed.define")]),
    ("js.exotic.hasProperty", exoticDispatch "hasProperty" [.int, .bytes, heapTy] .bool 0 [(8, "js.proxy.has"), (9, "js.typed.has")]),
    ("js.exotic.get", exoticDispatch "get" [.int, .bytes, vTy, callTy, heapTy] resTy 0 [(8, "js.proxy.get"), (9, "js.typed.get"), (10, "js.buf.get")]),
    ("js.exotic.set", exoticDispatch "set" [.int, .bytes, vTy, vTy, callTy, heapTy] resTy 0 [(8, "js.proxy.set"), (9, "js.typed.set")]),
    ("js.exotic.delete", exoticDispatch "delete" [.int, .bytes, heapTy] resTy 0 [(8, "js.proxy.delete"), (9, "js.typed.delete")]),
    ("js.exotic.ownKeys", exoticDispatch "ownKeys" [.int, heapTy] vTy 0 [(8, "js.proxy.ownKeys"), (9, "js.typed.ownKeys")]),
    ("js.exotic.getPrototypeOf", exoticDispatch "getPrototypeOf" [.int, heapTy] vTy 0 [(8, "js.proxy.getProto")]),
    ("js.exotic.setPrototypeOf", exoticDispatch "setPrototypeOf" [.int, vTy, heapTy] resTy 0 [(8, "js.proxy.setProto")]),
    ("js.exotic.preventExtensions", exoticDispatch "preventExtensions" [.int, heapTy] heapTy 0 [(8, "js.proxy.prevent")]),
    ("js.exotic.protoHas", exoticDispatch "protoHas" [.int, .int, heapTy] .bool 1 [(8, "js.proxy.protoHas")]) ]

end TypeScriptPlugin.JsExotic
