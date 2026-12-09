import TypeScriptPlugin.JsLib
import TypeScriptPlugin.JsBuild
import TypeScriptPlugin.JsLibStd
import TypeScriptPlugin.JsHeap

/-!
# `for (k in o)` over the heap (WG-6634d)

ECMA-262 14.7.5.9 `EnumerateObjectProperties`, for an ordinary object: the keys of the object and then of its prototypes,
in `[[OwnPropertyKeys]]` order, each once; a key is skipped when an object nearer the start of the chain has an own
property of that name (enumerable or not), and only enumerable keys are visited. Keys are string values.

The keys are computed once, when the loop starts; a property deleted during the loop is not yet skipped (the model has no
delete through this path, so the snapshot is the whole of it).

`null` and `undefined` enumerate nothing. Any other non-reference value is refused by name.
-/
namespace TypeScriptPlugin.JsForIn

open Noema TypeScriptPlugin.JsLib TypeScriptPlugin.JsBuild TypeScriptPlugin.JsLibStd TypeScriptPlugin.JsHeap

/-- The own string keys of object `id` in `[[OwnPropertyKeys]]` order, as an array of key values. -/
def ownKeysArrDef : DefDecl :=
  def2 .int heapTy (.array vTy) fun id h =>
    letB (slotsOf (objAt id h)) fun slots =>
      arrFoldB slotTy (.array vTy) slots (call3 "js.heap.idxKeys" slots (il (-1)) (arrEmptyB vTy))
        (lam2 (.array vTy) slotTy (.array vTy) fun acc s =>
          caseB s [(2, fun fs =>
            -- a symbol key is a byte string of odd length (`JsSymbols`): it is not a string key
            let isSymKey := ieq (primB .intMod [primB .bytesLen [fld fs 0], il 2]) (il 1)
            iteB (bor isSymKey (ilt (call1 "js.heap.indexOf" (fld fs 0)) (il 0)))
              (iteB isSymKey acc (arrPushB vTy acc (strVB (fld fs 0)))) acc)])

/-- Whether an object strictly before `cur` on the chain from `id` has an own property `key`. -/
def shadowedDef : DefDecl :=
  defN [.int, .int, .bytes, heapTy] .bool (fun
    | [id, cur, key, h] =>
      iteB (ieq id cur) bFalse
        (iteB (ile (il 0) (call3 "js.heap.find" (slotsOf (objAt id h)) key (il 0))) bTrue
          (refCase (protoOf (objAt id h)) (fun pid => callN "js.forIn.shadowed" [pid, cur, key, h]) bFalse))
    | _ => failB .bool "js.refused.internal-arity")

/-- The enumerable keys of `cur` from index `i` of its own keys (`keys`), appended to `acc`, skipping those shadowed by an
object between `origin` and `cur`. -/
def ownDef : DefDecl :=
  defN [.int, .int, .array vTy, .int, heapTy, .array vTy] (.array vTy) (fun
    | [origin, cur, keys, i, h, acc] =>
      iteB (ile (arrLenB vTy keys) i) acc
        (letB (arrGetB vTy keys i) fun kv =>
          letB (valueCase kv [(4, 1, fun f => fst f)] (failB .bytes "js.refused.internal-key")) fun key =>
            letB (slotsOf (objAt cur h)) fun slots =>
              letB (call3 "js.heap.find" slots key (il 0)) fun ix =>
                let next (acc' : B) : B := callN "js.forIn.own" [origin, cur, keys, iadd i (il 1), h, acc']
                iteB (ilt ix (il 0)) (next acc)
                  (iteB (band (pdField (slotPd slots ix) 9) (bnot (callN "js.forIn.shadowed" [origin, cur, key, h])))
                    (next (arrPushB vTy acc (strVB key)))
                    (next acc)))
    | _ => failB (.array vTy) "js.refused.internal-arity")

/-- The enumerable keys of the chain from `cur` upward, appended to `acc`. -/
def chainDef : DefDecl :=
  defN [.int, .int, heapTy, .array vTy] (.array vTy) (fun
    | [origin, cur, h, acc] =>
      letB (callN "js.forIn.ownKeysArr" [cur, h]) fun keys =>
        letB (callN "js.forIn.own" [origin, cur, keys, il 0, h, acc]) fun acc2 =>
          refCase (protoOf (objAt cur h)) (fun pid => callN "js.forIn.chain" [origin, pid, h, acc2]) acc2
    | _ => failB (.array vTy) "js.refused.internal-arity")

/-- The enumerable own string keys of the object `oid` (`Object.keys`, `Object.values`, `Object.entries`), in
`[[OwnPropertyKeys]]` order: the keys of `js.forIn.own` with no shadowing (the object is its own origin). -/
def enumKeysOf (oid h : B) : B :=
  callN "js.forIn.own" [oid, oid, callN "js.forIn.ownKeysArr" [oid, h], il 0, h, arrEmptyB vTy]

/-- `Object.keys(o)` for a value: an array of the enumerable own keys; a non-object is refused by name. -/
def keysOwnDef : DefDecl :=
  defN [vTy, heapTy] vTy (fun
    | [v, h] => refCase v (fun oid => arrVB (enumKeysOf oid h)) (failB vTy "js.refused.object-keys-value")
    | _ => failB vTy "js.refused.internal-arity")

/-- The values of the keys `keys` from index `i` of the object `v`, read with `[[Get]]` and appended to `acc`. A getter is a
named runtime refusal (`js.refused.accessor-call`, from `js.heap.getV`). -/
def valuesGoDef : DefDecl :=
  defN [vTy, .array vTy, .int, heapTy, .array vTy] (.array vTy) (fun
    | [v, keys, i, h, acc] =>
      iteB (ile (arrLenB vTy keys) i) acc
        (letB (valueCase (arrGetB vTy keys i) [(4, 1, fun f => fst f)] (failB .bytes "js.refused.internal-key")) fun key =>
          callN "js.forIn.valuesGo" [v, keys, iadd i (il 1), h, arrPushB vTy acc (call3 "js.heap.getV" v key h)])
    | _ => failB (.array vTy) "js.refused.internal-arity")

/-- `Object.values(o)` for a value (see `valuesGoDef`). -/
def valuesOwnDef : DefDecl :=
  defN [vTy, heapTy] vTy (fun
    | [v, h] => refCase v (fun oid => arrVB (callN "js.forIn.valuesGo" [v, enumKeysOf oid h, il 0, h, arrEmptyB vTy]))
        (failB vTy "js.refused.object-keys-value")
    | _ => failB vTy "js.refused.internal-arity")

/-- The `[key, value]` pairs of the keys `keys` from index `i` of the object `v`, appended to `acc`. -/
def entriesGoDef : DefDecl :=
  defN [vTy, .array vTy, .int, heapTy, .array vTy] (.array vTy) (fun
    | [v, keys, i, h, acc] =>
      iteB (ile (arrLenB vTy keys) i) acc
        (letB (valueCase (arrGetB vTy keys i) [(4, 1, fun f => fst f)] (failB .bytes "js.refused.internal-key")) fun key =>
          callN "js.forIn.entriesGo" [v, keys, iadd i (il 1), h,
            arrPushB vTy acc (arrVB (arrPushB vTy (arrPushB vTy (arrEmptyB vTy) (strVB key)) (call3 "js.heap.getV" v key h)))])
    | _ => failB (.array vTy) "js.refused.internal-arity")

/-- `Object.entries(o)` for a value (see `entriesGoDef`). -/
def entriesOwnDef : DefDecl :=
  defN [vTy, heapTy] vTy (fun
    | [v, h] => refCase v (fun oid => arrVB (callN "js.forIn.entriesGo" [v, enumKeysOf oid h, il 0, h, arrEmptyB vTy]))
        (failB vTy "js.refused.object-keys-value")
    | _ => failB vTy "js.refused.internal-arity")

/-- One step of `Object.assign(t, s)`: each enumerable own key of `s` from index `i` of `keys`, its value read with
`[[Get]]` and written to `t` with the strict `[[Set]]` (a rejected write throws its TypeError, a getter is a runtime
refusal). Answers the heap and the target. -/
def assignGoDef : DefDecl :=
  defN [.int, .int, .array vTy, .int, heapTy] resTy (fun
    | [tid, sid, keys, i, h] =>
      let stepK (key : B) : B :=
        letB (call3 "js.heap.getV" (refVB sid) key h) fun v =>
          resCase (callN "js.heap.put" [tid, key, v, refB "js.heap.noCall", h]) fun r h2 =>
            iteB (call1 "js.lib.isThrown" r) (resB r h2)
              (callN "js.forIn.assignGo" [tid, sid, keys, iadd i (il 1), h2])
      let keyOf : B := valueCase (arrGetB vTy keys i) [(4, 1, fun f => fst f)] (failB .bytes "js.refused.internal-key")
      iteB (ile (arrLenB vTy keys) i) (resB (refVB tid) h) (letB keyOf stepK)
    | _ => failB resTy "js.refused.internal-arity")

/-- `Object.assign(t, s)` for one source (see `assignGoDef`): `undefined` and `null` sources copy nothing; a source that is not
an object is refused by name. -/
def assign1Def : DefDecl :=
  defN [vTy, vTy, heapTy] resTy (fun
    | [t, s, h] =>
      refCase t (fun tid =>
        refCase s (fun sid => callN "js.forIn.assignGo" [tid, sid, enumKeysOf sid h, il 0, h])
          (iteB (bor (ieq (call1 "js.lib.tag" s) (il 0)) (ieq (call1 "js.lib.tag" s) (il 1))) (resB t h)
            (failB resTy "js.refused.assign-source")))
        (failB resTy "js.refused.assign-target")
    | _ => failB resTy "js.refused.internal-arity")

/-- The pairs of `Object.fromEntries`: each entry of `es` from index `i` is a `[key, value]` array; the key is a string and the
pair defines a data property of the object `id` (`CreateDataPropertyOrThrow`). -/
def fillEntriesDef : DefDecl :=
  defN [.int, .array vTy, .int, heapTy] resTy (fun
    | [id, es, i, h] =>
      let pairK (pair : B) : B :=
        let keyOf : B := valueCase (arrGetB vTy pair (il 0)) [(4, 1, fun g => fst g)] (failB .bytes "js.refused.from-entries-key")
        letB keyOf fun key =>
          resCase (callN "js.heap.createDataProperty" [id, key, arrGetB vTy pair (il 1), h]) fun _ h2 =>
            callN "js.forIn.fillEntries" [id, es, iadd i (il 1), h2]
      -- an entry is an array value, or a reference to an array object on the heap (read as its elements)
      let entryK : B := valueCase (callN "js.heap.toArr" [arrGetB vTy es i, h]) [(5, 1, fun f => letB (fst f) pairK)]
        (failB resTy "js.refused.from-entries-entry")
      iteB (ile (arrLenB vTy es) i) (resB (refVB id) h) entryK
    | _ => failB resTy "js.refused.internal-arity")

/-- `Object.fromEntries(es)` for an array value `es`: a new plain object (its own properties the pairs in order). -/
def fromEntriesDef : DefDecl :=
  defN [vTy, heapTy] resTy (fun
    | [es, h] =>
      valueCase (callN "js.heap.toArr" [es, h]) [(5, 1, fun f =>
        resCase (callN "js.heap.alloc" [emptyObject (refVB (il objectProtoIndex)), h]) fun r h1 =>
          refCase r (fun id => callN "js.forIn.fillEntries" [id, fst f, il 0, h1])
            (failB resTy "js.refused.internal-literal"))]
        (failB resTy "js.refused.from-entries-source")
    | _ => failB resTy "js.refused.internal-arity")

/-- The keys a `for...in` over the value `v` visits, as an array value of strings. -/
def keysDef : DefDecl :=
  defN [vTy, heapTy] vTy (fun
    | [v, h] =>
      refCase v (fun oid => arrVB (callN "js.forIn.chain" [oid, oid, h, arrEmptyB vTy]))
        (valueCase v [(0, 0, fun _ => arrVB (arrEmptyB vTy)), (1, 0, fun _ => arrVB (arrEmptyB vTy))]
          (failB vTy "js.refused.for-in-value"))
    | _ => failB vTy "js.refused.internal-arity")

def defs : List (DefId × DefDecl) :=
  [ ("js.forIn.ownKeysArr", ownKeysArrDef), ("js.forIn.shadowed", shadowedDef), ("js.forIn.own", ownDef),
    ("js.forIn.chain", chainDef), ("js.forIn.keys", keysDef), ("js.forIn.keysOwn", keysOwnDef),
    ("js.forIn.valuesGo", valuesGoDef), ("js.forIn.valuesOwn", valuesOwnDef), ("js.forIn.entriesGo", entriesGoDef),
    ("js.forIn.entriesOwn", entriesOwnDef), ("js.forIn.assignGo", assignGoDef), ("js.forIn.assign1", assign1Def),
    ("js.forIn.fillEntries", fillEntriesDef), ("js.forIn.fromEntries", fromEntriesDef) ]

end TypeScriptPlugin.JsForIn
