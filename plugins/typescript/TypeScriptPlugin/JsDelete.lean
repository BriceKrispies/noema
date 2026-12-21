import TypeScriptPlugin.JsLib
import TypeScriptPlugin.JsBuild
import TypeScriptPlugin.JsLibStd
import TypeScriptPlugin.JsHeap

/-!
# `delete o.p` and `k in o` through the heap (WG-6634d)

`delete` of a property of an object (ECMA-262 13.5.1.2, `[[Delete]]` on an ordinary object): the heap's `js.heap.delete`.
A `false` answer is the strict-mode failure of a non-configurable property; as for assignment (`js.heap.put`) it is the
runtime refusal `js.refused.delete-failure`, never an approximated `TypeError`. Deleting from a value that is not an object
(a primitive, `undefined`, `null`) is refused by name: the model does not give those a property table.

`k in o` (ECMA-262 13.10.1, `HasProperty`): `js.heap.hasProperty` on the key's property key. The right operand must be an
object; any other value is refused by name, since its `TypeError` text is not modelled.
-/
namespace TypeScriptPlugin.JsDelete

open Noema TypeScriptPlugin.JsLib TypeScriptPlugin.JsBuild TypeScriptPlugin.JsLibStd TypeScriptPlugin.JsHeap

/-- `delete v[key]` for a property key given as bytes: the result is `true`, or the refusal for a `false` answer. -/
def deleteVDef : DefDecl :=
  defN [vTy, .bytes, heapTy] resTy (args3 fun v key h =>
    refCase v (fun id =>
        resCase (callN "js.heap.delete" [id, key, h]) fun r h2 =>
          iteB (isTrueV r) (resB tV h2) (failB resTy "js.refused.delete-failure"))
      (failB resTy "js.refused.delete-non-object"))

/-- The names of the own properties of `Object.prototype` (ECMA-262 20.1.3, 21.1 for `__proto__`). The model's object 0 has
no slots, so a key with one of these names is found in the chain of the JavaScript object and not in the model's. -/
def objectProtoNames : List String :=
  ["constructor", "__defineGetter__", "__defineSetter__", "hasOwnProperty", "__lookupGetter__", "__lookupSetter__",
   "isPrototypeOf", "propertyIsEnumerable", "toString", "valueOf", "__proto__", "toLocaleString"]

/-- Whether the chain from object `id` reaches `Array.prototype` (object 1), whose members the model does not hold. -/
def reachesArrayProtoDef : DefDecl :=
  defN [.int, heapTy] .bool (args2 fun id h =>
    iteB (ieq id (il arrayProtoIndex)) bTrue
      (refCase (protoOf (objAt id h)) (fun p => callN "js.delOp.reachesArrayProto" [p, h]) bFalse))

/-- `key in v` for an object `v`: `HasProperty` on the property key of `key`. A `false` answer is given only where the model
is complete: a key that names a property of the built-in `Object.prototype`, or a non-index key on a chain reaching
`Array.prototype`, is refused by name. Neither intrinsic supplies numeric
indices. The preceding HasProperty lookup includes explicitly installed indices. -/
def inVDef : DefDecl :=
  defN [vTy, vTy, heapTy] vTy (args3 fun key v h =>
    refCase v (fun id =>
        letB (callN "js.heap.toKeyH" [key, h]) fun kb =>
          iteB (callN "js.heap.hasProperty" [id, kb, h]) (boolVB bTrue)
            (iteB (objectProtoNames.foldl (fun (acc : B) (nm : String) => bor acc (call2 "js.lib.bytesEq" kb (strLit nm))) bFalse)
              (failB vTy "js.refused.in-builtin-member")
              (iteB (band (callN "js.delOp.reachesArrayProto" [id, h])
                  (bor (ieq (imod (primB .bytesLen [kb]) (il 2)) (il 1))
                    (ilt (call1 "js.heap.indexOf" kb) (il 0))))
                (failB vTy "js.refused.in-builtin-member")
                (boolVB bFalse))))
      (failB vTy "js.refused.in-non-object"))

/-- The object rest of a destructuring pattern (ECMA-262 14.3.3.5, `CopyDataProperties` with the excluded keys): a record
of the properties of `src` whose keys are not in `keys` (an array of strings), in order. `src` is a record value. -/
def recOmitDef : DefDecl :=
  def2 vTy vTy vTy fun src keys =>
    valueCase src
      [ (6, 1, fun fs => arrFoldB propTy vTy (fst fs) (recVB (arrEmptyB propTy))
          (lam2 vTy propTy vTy fun acc p =>
            caseB p [(2, fun q =>
              iteB (call2 "js.lib.arrIncludes" keys (strVB (fst q))) acc (call3 "js.lib.setProp" acc (fst q) (snd q)))])) ]
      (failB vTy "js.refused.rest-source")

def defs : List (DefId × DefDecl) :=
  [ ("js.delOp.deleteV", deleteVDef), ("js.delOp.inV", inVDef), ("js.delOp.reachesArrayProto", reachesArrayProtoDef), ("js.lib.recOmit", recOmitDef) ]

end TypeScriptPlugin.JsDelete
