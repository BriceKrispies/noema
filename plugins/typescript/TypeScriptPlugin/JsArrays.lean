import TypeScriptPlugin.JsLib
import TypeScriptPlugin.JsBuild
import TypeScriptPlugin.JsLibStd
/-!
# Array methods as modelled builtins (WG-6624)

Arrays are `js.Value.arr` values (`JsLib`); a method over them is a fold, with the callback a translated closure of
two curried arguments (`JsTranslate.callback`, pure: it captures no mutable binding).

* `a.reduce(f, init)`: `f(acc, element)` from the first element, with `init` as the first accumulator.
* `a.reduce(f)`: the first element is the initial accumulator and the fold runs over the rest. On an empty array
  JavaScript throws a TypeError: the model answers the thrown completion (a `TypeError` error value, WG-6629), which the
  translator checks at the statement that holds the call (`needsCheck`).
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

/-- The type of a three-argument curried callback (accumulator, element, index). -/
def ternCbTy : Ty := .arrow vTy [] (.arrow vTy [] (.arrow vTy [] vTy))

/-- `a.reduce(f, init)` for a callback of three arguments (accumulator, element, index): the elements are first paired
with their indexes (each pair is the array `[element, index]`), then the fold runs over the pairs. -/
def arrReduceI : DefDecl :=
  def3 vTy ternCbTy vTy vTy fun a f z =>
    letB (arrFoldB vTy (.array vTy) (call1 "js.lib.arrElems" a) (arrEmptyB vTy)
        (lam2 (.array vTy) vTy (.array vTy) fun acc el =>
          arrPushB vTy acc (arrVB (arrPushB vTy (arrPushB vTy (arrEmptyB vTy) el) (numVB (fofIntB (arrLenB vTy acc)))))))
      fun ps =>
      arrFoldB vTy vTy ps z (lam2 vTy vTy vTy fun acc p =>
        app3B f acc (arrGetB vTy (call1 "js.lib.arrElems" p) (il 0)) (arrGetB vTy (call1 "js.lib.arrElems" p) (il 1)))

/-- `a.reduce(f)` without an initial value: the first element starts the fold over the rest. -/
def arrReduce1 : DefDecl :=
  def2 vTy binCbTy vTy fun a f =>
    letB (call1 "js.lib.arrElems" a) fun xs =>
      iteB (ieq (arrLenB vTy xs) (il 0))
        (conB valueId 9 [conB valueId 8 [JsLibStd.strLit "TypeError", JsLibStd.strLit "Reduce of empty array with no initial value"]])
        (arrFoldB vTy vTy (arrSliceB vTy xs (il 1) (isub (arrLenB vTy xs) (il 1))) (arrGetB vTy xs (il 0))
          (lam2 vTy vTy vTy fun acc el => app2B f acc el))

/-- `a.reduce(f)` without an initial value for a callback of three arguments (accumulator, element, index): the elements
are paired with their indexes, the first pair's element starts the fold over the rest (the empty array throws). -/
def arrReduce1I : DefDecl :=
  def2 vTy ternCbTy vTy fun a f =>
    letB (call1 "js.lib.arrElems" a) fun xs =>
      iteB (ieq (arrLenB vTy xs) (il 0))
        (conB valueId 9 [conB valueId 8 [JsLibStd.strLit "TypeError", JsLibStd.strLit "Reduce of empty array with no initial value"]])
        (letB (arrFoldB vTy (.array vTy) xs (arrEmptyB vTy)
            (lam2 (.array vTy) vTy (.array vTy) fun acc el =>
              arrPushB vTy acc (arrVB (arrPushB vTy (arrPushB vTy (arrEmptyB vTy) el) (numVB (fofIntB (arrLenB vTy acc)))))))
          fun ps =>
          arrFoldB vTy vTy (arrSliceB vTy ps (il 1) (isub (arrLenB vTy ps) (il 1)))
            (arrGetB vTy (call1 "js.lib.arrElems" (arrGetB vTy ps (il 0))) (il 0))
            (lam2 vTy vTy vTy fun acc p =>
              app3B f acc (arrGetB vTy (call1 "js.lib.arrElems" p) (il 0)) (arrGetB vTy (call1 "js.lib.arrElems" p) (il 1))))

/-- `a.findLast(pred)` for a predicate of one argument: the last element for which it is truthy, else `undefined`. -/
def arrFindLast1 : DefDecl :=
  def2 vTy (.arrow vTy [] vTy) vTy fun a f =>
    arrFoldB vTy vTy (call1 "js.lib.arrElems" a) undefB
      (lam2 vTy vTy vTy fun acc el => iteB (call1 "js.lib.truthyVal" (appB f el)) el acc)

/-- The elements of `a` paired with their indexes (each pair is the array `[element, index]`), for a predicate that
takes an index (`find` of two or three arguments, as `reduce` of three). -/
def indexedPairs (a : B) : B :=
  arrFoldB vTy (.array vTy) (call1 "js.lib.arrElems" a) (arrEmptyB vTy)
    (lam2 (.array vTy) vTy (.array vTy) fun acc el =>
      arrPushB vTy acc (arrVB (arrPushB vTy (arrPushB vTy (arrEmptyB vTy) el) (numVB (fofIntB (arrLenB vTy acc))))))

/-- The first element of the pairs `ps` for which `testOf` of the pair is truthy, else `undefined`: the found element
is held as a one-element array, so the test is not applied again once one is found (in order, and it stops). -/
def findInPairs (ps : B) (testOf : B → B) : B :=
  letB (arrFoldB vTy (.array vTy) ps (arrEmptyB vTy)
      (lam2 (.array vTy) vTy (.array vTy) fun acc p =>
        iteB (ieq (arrLenB vTy acc) (il 0))
          (iteB (call1 "js.lib.truthyVal" (testOf p))
            (arrPushB vTy acc (arrGetB vTy (call1 "js.lib.arrElems" p) (il 0))) acc) acc)) fun acc =>
    iteB (ieq (arrLenB vTy acc) (il 0)) undefB (arrGetB vTy acc (il 0))

/-- The element and index of a pair `[element, index]`. -/
def pairEl (p : B) : B := arrGetB vTy (call1 "js.lib.arrElems" p) (il 0)
def pairIdx (p : B) : B := arrGetB vTy (call1 "js.lib.arrElems" p) (il 1)

/-- `a.find(pred)` for a predicate of one argument: the first element for which it is truthy, in order and stopping
there, else `undefined` (`Array.prototype.find`, ECMA-262 23.1.3.9). -/
def arrFind1 : DefDecl :=
  def2 vTy (.arrow vTy [] vTy) vTy fun a f =>
    findInPairs (indexedPairs a) fun p => appB f (pairEl p)

/-- `a.find(pred)` for a predicate of two arguments (element, index). -/
def arrFind2 : DefDecl :=
  def2 vTy binCbTy vTy fun a f =>
    findInPairs (indexedPairs a) fun p => app2B f (pairEl p) (pairIdx p)

/-- `a.find(pred)` for a predicate of three arguments (element, index, array). -/
def arrFind3 : DefDecl :=
  def2 vTy ternCbTy vTy fun a f =>
    findInPairs (indexedPairs a) fun p => app3B f (pairEl p) (pairIdx p) a

/-- Only the dense array constructor denotes an array in the value model.
A Set also contains an array of values but has its own prototype. -/
def isArrayV : DefDecl :=
  def1 vTy .bool fun a => valueCase a [(5, 1, fun _ => bTrue)] bFalse

/-- Append a value to a raw array for `flat`: an array contributes its elements (one level), any other value itself. -/
def flatAppend : DefDecl :=
  def2 (.array vTy) vTy (.array vTy) fun acc el =>
    valueCase el [(5, 1, fun fs => arrFoldB vTy (.array vTy) (fst fs) acc
        (lam2 (.array vTy) vTy (.array vTy) fun a x => arrPushB vTy a x))]
      (arrPushB vTy acc el)

/-- `a.flat()`: the elements of `a`, with each array element spread one level (`Array.prototype.flat`, depth 1). -/
def arrFlat1 : DefDecl :=
  def1 vTy vTy fun a =>
    arrVB (arrFoldB vTy (.array vTy) (call1 "js.lib.arrElems" a) (arrEmptyB vTy)
      (lam2 (.array vTy) vTy (.array vTy) fun acc el => call2 "js.lib.flatAppend" acc el))

/-- `a.flatMap(f)` for a callback of one argument: `flat` of the results (`Array.prototype.flatMap`). -/
def arrFlatMap1 : DefDecl :=
  def2 vTy (.arrow vTy [] vTy) vTy fun a f =>
    arrVB (arrFoldB vTy (.array vTy) (call1 "js.lib.arrElems" a) (arrEmptyB vTy)
      (lam2 (.array vTy) vTy (.array vTy) fun acc el => call2 "js.lib.flatAppend" acc (appB f el)))

/-- The library definitions of this module, by identifier. -/
def defs : List (DefId × DefDecl) :=
  [ ("js.lib.arrReduce", arrReduce), ("js.lib.arrReduce1", arrReduce1), ("js.lib.arrReduceI", arrReduceI), ("js.lib.arrReduce1I", arrReduce1I), ("js.lib.arrFindLast1", arrFindLast1),
    ("js.lib.arrFind1", arrFind1), ("js.lib.arrFind2", arrFind2), ("js.lib.arrFind3", arrFind3),
    ("js.lib.flatAppend", flatAppend),
    ("js.lib.arrFlat1", arrFlat1), ("js.lib.arrFlatMap1", arrFlatMap1), ("js.lib.isArrayV", isArrayV) ]

end TypeScriptPlugin.JsArrays
