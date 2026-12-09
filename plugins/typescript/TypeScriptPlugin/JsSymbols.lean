import TypeScriptPlugin.JsHeap
/-!
# `Symbol` on the object heap (WG-6635)

A symbol is a heap object of class 5 (ECMA-262 20.4): its identity is its reference, so `Symbol("a") !== Symbol("a")`
and `s === s` are the heap's own identity. Its only own property is `description` (a string, or `undefined` when none was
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
      [ objB (il symbolClass) (refVB (il objectProtoIndex)) bTrue
          (arrPushB slotTy emptySlots
            (slotB (strLit "description")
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

/-- The definitions of the symbol library, by identifier. -/
def defs : List (DefId × DefDecl) :=
  [ ("js.heap.symNew", symNewDef), ("js.heap.symFor", symForDef) ]

end TypeScriptPlugin.JsSymbols
