import TypeScriptPlugin.JsLib
import TypeScriptPlugin.JsBuild
import TypeScriptPlugin.JsLibStd
/-!
# Array methods as modelled builtins (WG-6624)

Arrays are `js.Value.arr` values (`JsLib`); a method over them is a fold, with the callback a translated closure of
two curried arguments (`JsTranslate.callback`, pure: it captures no mutable binding).

* `a.reduce(f, init)`: `f(acc, element)` from the first element, with `init` as the first accumulator.
* `a.reduce(f)`: the first element is the initial accumulator and the fold runs over the rest. On an empty array
  JavaScript throws a TypeError; the model refuses by name (`js.refused.reduce-empty`), not a throw completion.
-/
namespace TypeScriptPlugin.JsArrays

open Noema TypeScriptPlugin.JsLib TypeScriptPlugin.JsBuild TypeScriptPlugin.JsLibStd

/-- The type of a two-argument curried callback of values. -/
def binCbTy : Ty := .arrow vTy [] (.arrow vTy [] vTy)

/-- `a.reduce(f, init)` for a callback of two arguments (accumulator, element). -/
def arrReduce : DefDecl :=
  def3 vTy binCbTy vTy vTy fun a f z =>
    arrFoldB vTy vTy (call1 "js.lib.arrElems" a) z
      (lam2 vTy vTy vTy fun acc el => app2B f acc el)

/-- `a.reduce(f)` without an initial value: the first element starts the fold over the rest. -/
def arrReduce1 : DefDecl :=
  def2 vTy binCbTy vTy fun a f =>
    letB (call1 "js.lib.arrElems" a) fun xs =>
      iteB (ieq (arrLenB vTy xs) (il 0)) (failB vTy "js.refused.reduce-empty")
        (arrFoldB vTy vTy (arrSliceB vTy xs (il 1) (isub (arrLenB vTy xs) (il 1))) (arrGetB vTy xs (il 0))
          (lam2 vTy vTy vTy fun acc el => app2B f acc el))

/-- The library definitions of this module, by identifier. -/
def defs : List (DefId × DefDecl) :=
  [ ("js.lib.arrReduce", arrReduce), ("js.lib.arrReduce1", arrReduce1) ]

end TypeScriptPlugin.JsArrays
