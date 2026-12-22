import TypeScriptPlugin.JsRealmDispatch
/-!
# `Symbol` on the object heap (WG-6635)

A symbol is a heap object of class 5 (ECMA-262 20.4): its identity is its reference, so `Symbol("a") !== Symbol("a")`
and `s === s` are the heap's own identity. Its private description slot backs the inherited `description` accessor (a string, or `undefined` when none was
given), read through the ordinary `[[Get]]`. `typeof` of a reference to such an object is `"symbol"`
(`js.heap.typeOfH`).

A symbol used as a property key is the key `js.heap.symKey` of its index: a byte string of odd length, which no string
key can equal (a string key has two bytes per UTF-16 unit), so symbol-keyed properties never collide with string-keyed
ones and keep their place in the insertion order of the object.

`Symbol.for(key)` is the global symbol registry: the registered symbol of a key is held as a hidden non-enumerable
property of `Object.prototype` (object 0) whose key is the byte `1` followed by the key, again of odd length.
-/
namespace TypeScriptPlugin.JsSymbols

open Noema TypeScriptPlugin.JsLib TypeScriptPlugin.JsBuild TypeScriptPlugin.JsLibStd TypeScriptPlugin.JsHeap

def symbolClass : Int := 5

/-- `Symbol(description)`: a fresh symbol and the heap; a description that is not `undefined` is its string form. -/
def symNewDef : DefDecl :=
  defN [vTy, heapTy] resTy (args2 fun desc h =>
    callN "js.heap.alloc"
      [ objB (il symbolClass) (refVB (il symbolProtoIndex)) bTrue
          (arrPushB slotTy emptySlots
            (slotB symbolDescriptionKey
              (dataPd (valueCase desc [(0, 0, fun _ => undefB)] (strVB (call1 "js.lib.toStr" desc))) bFalse bFalse bFalse))),
        h ])

/-- The hidden property of `Object.prototype` that holds the symbol registered for a key. -/
def regKey (keyBytes : B) : B := bcat (primB .bytesMake [il 1, litB (.u8 1)]) keyBytes

/-- `Symbol.for(key)`: the symbol registered under the string form of `key`, made and registered on first use. -/
def symForDef : DefDecl :=
  defN [vTy, heapTy] resTy (args2 fun key h =>
    letB (call1 "js.lib.toStr" key) fun kb =>
    letB (slotsAt0 h) fun slots =>
    letB (call3 "js.heap.find" slots (regKey kb) (il 0)) fun ix =>
      iteB (ilt ix (il 0))
        (resCase (callN "js.heap.symNew" [strVB kb, h]) fun r h1 =>
          letB (objAt (il 0) h1) fun o =>
            resB r (setObjAt (il 0)
              (withSlots o (arrPushB slotTy (slotsOf o) (slotB (regKey kb) (dataPd r bFalse bFalse bFalse)))) h1))
        (resB (pdField (slotPd slots ix) 1) h))
where
  slotsAt0 (h : B) : B := slotsOf (objAt (il 0) h)

/-- GetBindingValue for the realm's mutable object record. The global
environment is hidden from program data unless globalThis is evaluated.
A missing binding is a language throw, distinct from reading an absent property. -/
def bindingDef : DefDecl :=
  defN [.bytes, heapTy] resTy (args2 fun name h =>
    let id := il realmIndex
    -- The realm record is ordinary. A current own data descriptor
    -- establishes HasProperty and the value of Get in the same heap.
    -- No intervening operation can run user code. Accessors and inherited
    -- properties still use the full protocol with the original receiver.
    withPd (call3 "js.heap.getOwn" id name h) fun fields =>
      iteB (fld fields 0) (resB (fld fields 1) h) <|
      iteB (callN "js.heap.hasProperty" [id, name, h])
        (callN "js.heap.get" [id, name, refVB id, refB "js.heap.invoke", h])
        (resB (throwVB (errVB (strLit "ReferenceError") (bcat name (strLit " is not defined")))) h))

/-- An offset is a search hint only. No value or descriptor is retained.
For an ordinary intrinsic object a current matching own data slot is
exactly the value of Get. A deleted or shifted property, accessor or
replacement receiver always takes the original path in the same heap. -/
private def ownDataAt (id key pos h fallback : B) : B :=
  letB (slotsOf (objAt id h)) fun slots =>
    iteB (band (ile (il 0) pos) (ilt pos (arrLenB slotTy slots)))
      (caseB (arrGetB slotTy slots pos) [(2, fun fs =>
        withPd (fld fs 1) fun ds =>
          iteB (band (fld ds 0) (call2 "js.lib.bytesEq" key (fld fs 0)))
            (resB (fld ds 1) h) fallback)]) fallback

def bindingAtDef : DefDecl :=
  def3 .bytes .int heapTy resTy fun key pos h =>
    ownDataAt (il realmIndex) key pos h (call2 "js.realm.binding" key h)

def namespaceAtDef : DefDecl :=
  defN [vTy, .bytes, .int, .int, heapTy] resTy (args5 fun recv key expected pos h =>
    let fallback := call3 "js.heap.getVH" recv key h
    -- Only ordinary, fully identified namespace records qualify. Proxies
    -- and other replacement values must execute their own [[Get]].
    iteB (band (bor (ieq expected (il mathIndex)) (ieq expected (il reflectIndex)))
        (refCase recv (fun id => ieq id expected) bFalse))
      (ownDataAt expected key pos h fallback) fallback)

/-- Both intrinsic calls use the same observable conversion protocol.
Only bare Symbol(undefined) omits ToString. -/
def creationDef (registry : Bool) : DefDecl :=
  defN [vTy, heapTy] resTy (args2 fun packed h =>
    letB (call2 "js.lib.idxGet" packed (numVB fZeroB)) fun arg =>
      let convert := resCase (call2 "js.realm.toText" arg h) fun text h1 =>
        iteB (call1 "js.lib.isThrown" text) (resB text h1)
          (call2 (if registry then "js.heap.symFor" else "js.heap.symNew") text h1)
      if registry then convert else
        valueCase arg [(0, 0, fun _ => call2 "js.heap.symNew" undefB h)] convert)

/-- Symbol.prototype.description is an inherited accessor. The internal
slot has no public property key and is never obtained via [[Get]]. -/
def descriptionDef : DefDecl :=
  def2 vTy heapTy resTy fun recv h =>
    let no := failB resTy "js.refused.symbol-description-receiver"
    refCase recv (fun id =>
      letB (objAt id h) fun obj =>
        let payload (o : B) := pdField (slotPd (slotsOf o) (il 0)) 1
        iteB (ieq (classOf obj) (il symbolClass)) (resB (payload obj) h) <|
        iteB (ieq (classOf obj) (il symbolBoxClass))
          (refCase (payload obj) (fun token => resB (payload (objAt token h)) h) no)
          no) no

open TypeScriptPlugin.JsRealmDispatch

/-- Look up a registry entry by the internal description, then compare
identity. Equal descriptions alone do not establish registry membership. -/
def keyForDef : DefDecl :=
  def2 vTy heapTy resTy fun v h =>
    iteB (symbolPrimitive v h)
      (step (call2 "js.realm.description" v h) fun d h1 =>
        letB (slotsOf (objAt (il 0) h1)) fun slots =>
        letB (call3 "js.heap.find" slots (regKey (call1 "js.lib.toStr" d)) (il 0)) fun ix =>
          iteB (ilt ix (il 0)) (resB undefB h1)
            (letB (pdField (slotPd slots ix) 1) fun registered =>
              resB (iteB (ieq (refIndex v) (refIndex registered)) d undefB) h1))
      (iteB (primitive v h)
        (call2 "js.heap.materializeError" (throwVB (errVB (strLit "TypeError")
          (bcat (call1 "js.lib.toStr" v) (strLit " is not a symbol")))) h)
        (failB resTy "js.refused.key-for-error-display"))

/-- Nullish ToObject fails before observable key conversion. -/
def hasOwnDef : DefDecl :=
  def3 vTy vTy heapTy resTy fun target key h =>
    iteB (call1 "js.lib.isNullish" target) (typeError "Cannot convert undefined or null to object" h)
      (step (call3 "js.realm.toPrimitive" key bTrue h) fun k h1 =>
        resB (call3 "js.heap.hasOwn" target k h1) h1)

/-- The definitions of the symbol library, by identifier. -/
def defs : List (DefId × DefDecl) :=
  [ ("js.realm.keyFor", keyForDef), ("js.realm.hasOwn", hasOwnDef), ("js.realm.description", descriptionDef), ("js.realm.binding", bindingDef),
    ("js.realm.bindingAt", bindingAtDef), ("js.realm.namespaceAt", namespaceAtDef), ("js.realm.symbolCall", creationDef false),
    ("js.realm.registryCall", creationDef true), ("js.heap.symNew", symNewDef), ("js.heap.symFor", symForDef) ]

end TypeScriptPlugin.JsSymbols
