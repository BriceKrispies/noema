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

/-- `key in v` for an object `v`: `HasProperty` on the property key of `key`. -/
def inVDef : DefDecl :=
  defN [vTy, vTy, heapTy] vTy (args3 fun key v h =>
    refCase v (fun id => boolVB (callN "js.heap.hasProperty" [id, callN "js.heap.toKeyH" [key, h], h]))
      (failB vTy "js.refused.in-non-object"))

def defs : List (DefId × DefDecl) :=
  [ ("js.delOp.deleteV", deleteVDef), ("js.delOp.inV", inVDef) ]

end TypeScriptPlugin.JsDelete
