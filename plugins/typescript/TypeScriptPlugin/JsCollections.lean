import TypeScriptPlugin.JsHeap
import TypeScriptPlugin.JsSymbols
/-!
# `Set` and `Map` on the object heap (WG-6635)

A `Set` is a heap object of class 3 and a `Map` one of class 4 (class 0 is an ordinary object, 1 an array, 2 a function
object). Its own property array is the *entry list* of ECMA-262 24.1 and 24.2, in insertion order: one slot per entry ever
added, each with an odd-width internal key no program can write. The descriptor of an entry slot holds the entry in three of its
fields: the `get` field is the key, the `value` field is the value of a `Map` entry (a `Set` entry repeats its key), and
the `writable` flag says whether the entry is still present. Deleting an entry (or `clear`) clears the flag and keeps the
slot, so the list keeps its holes exactly as the specification's list keeps `empty` markers:

* an iteration is a position in the list, read again at every step, so it skips the holes and sees the entries appended
  after it started;
* a key is stored after `-0` becomes `+0` (`Set.prototype.add`, `Map.prototype.set`), and found by `SameValueZero`
  (`js.lib.svz`, which treats `NaN` as equal to itself and compares references by identity).

The size is the number of present entries. `keys()`, `values()` and `entries()` are not objects: the translation walks
them where an iteration consumes them (`for...of`, a spread), reading the list live, and refuses them anywhere else.

Weak collections use distinct brands and prototypes and share only the private
entry representation. No operation can enumerate them or inspect their size.
Entries can be retained in the abstract heap because the only way to observe
a weak association requires a live key. This gives no model of finalization,
weak references, or a collector schedule.
-/
namespace TypeScriptPlugin.JsCollections

open Noema TypeScriptPlugin.JsLib TypeScriptPlugin.JsBuild TypeScriptPlugin.JsLibStd TypeScriptPlugin.JsHeap

def setClass : Int := 3
def mapClass : Int := 4

def entryKey : B := collectionEntryKey

/-- The descriptor of an entry: key (in `get`), value, and whether it is present (`writable`). -/
def entryPd (key val alive : B) : B :=
  pdB [bTrue, val, bTrue, alive, bTrue, key, bFalse, undefB, bFalse, bFalse, bFalse, bFalse]

def entrySlot (key val alive : B) : B := slotB entryKey (entryPd key val alive)

/-- The slot of a deleted entry. -/
def deadSlot : B := entrySlot undefB undefB bFalse

/-- A body over the twelve fields of the descriptor of an entry slot (field 1 value, 3 present, 5 key). -/
def entryOf (s : B) (k : List B → B) : B := caseB s [(2, fun fs => withPd (fld fs 1) k)]

def slotsAt (id h : B) : B := slotsOf (objAt id h)

private def collectionPrototype (cls : B) : B :=
  iteB (ieq cls (il setClass)) (il setProtoIndex)
    (iteB (ieq cls (il mapClass)) (il mapProtoIndex)
      (iteB (ieq cls (il weakSetClass)) (il weakSetProtoIndex)
        (iteB (ieq cls (il weakMapClass)) (il weakMapProtoIndex)
          (failB .int "js.refused.collection-dispatch"))))

/-- The intrinsic is available only on its actual receiver. Own properties
are excluded by defineOwn and the shared prototypes reject descriptor writes.
Check at member lookup, before evaluating any method arguments. -/
def collReceiverDef : DefDecl :=
  defN [vTy, .int, heapTy] vTy (args3 fun r cls h =>
    let reject := failB vTy "js.refused.collection-dispatch"
    refCase r (fun id =>
      letB (objAt id h) fun obj =>
      let proto := collectionPrototype cls
      iteB (band (ieq cls (classOf obj))
        (refCase (protoOf obj) (fun p => ieq p proto) bFalse)) r reject)
      (valueCase r [(7, 1, fun _ => iteB (ieq cls (il setClass)) r reject)] reject))

/-- The position of the present entry whose key is `SameValueZero` to `key`, from `i` on, or -1. -/
def collFindDef : DefDecl :=
  defN [.array slotTy, vTy, .int] .int (args3 fun slots key i =>
    iteB (ile (arrLenB slotTy slots) i) (il (-1))
      (entryOf (arrGetB slotTy slots i) fun ps =>
        iteB (band (fld ps 3) (call2 "js.lib.svz" (fld ps 5) key)) i
          (callN "js.heap.collFind" [slots, key, iadd i (il 1)])))

/-- The first position from `i` on that holds a present entry, or the length of the list. -/
def collSkipDef : DefDecl :=
  defN [.array slotTy, .int] .int (args2 fun slots i =>
    iteB (ile (arrLenB slotTy slots) i) (arrLenB slotTy slots)
      (entryOf (arrGetB slotTy slots i) fun ps =>
        iteB (fld ps 3) i (callN "js.heap.collSkip" [slots, iadd i (il 1)])))

/-- The number of present entries. -/
def collCountDef : DefDecl :=
  defN [.int, heapTy] .int (args2 fun id h =>
    arrFoldB slotTy .int (slotsAt id h) (il 0)
      (lam2 .int slotTy .int fun acc s => entryOf s fun ps => iteB (fld ps 3) (iadd acc (il 1)) acc))

/-- `size`: the count of a collection reference, or the length of a set held as a value. -/
def collSizeVDef : DefDecl :=
  defN [vTy, heapTy] vTy (args2 fun r h =>
    refCase r (fun id => numVB (fofIntB (callN "js.heap.collCount" [id, h])))
      (valueCase r [(7, 1, fun fs => numVB (fofIntB (arrLenB vTy (fst fs))))] (failB vTy "js.refused.not-a-collection")))

/-- A fresh empty collection of the class: its reference and the heap. -/
def collNewDef : DefDecl :=
  defN [.int, heapTy] resTy (args2 fun cls h =>
    let proto := collectionPrototype cls
    callN "js.heap.alloc" [objB cls (refVB proto) bTrue emptySlots, h])

/-- OrdinaryHasInstance follows the live prototype chain, not the internal
collection brand. A value-model set has not been exposed to prototype writes. -/
def collectionInstanceDef : DefDecl :=
  defN [vTy, .int, heapTy] .bool (args3 fun v proto h =>
    refCase v (fun id => call3 "js.heap.protoHas" proto id h)
      (valueCase v
        [(7, 1, fun _ => ieq proto (il setProtoIndex)),
         (10, 1, fun _ => failB .bool "js.refused.host-prototype")]
        bFalse))

/-- Store an entry: the key (`-0` as `+0`) keeps its place when present, else the entry is appended. -/
def collPutDef : DefDecl :=
  defN [.int, vTy, vTy, heapTy] heapTy (args4 fun id key val h =>
    letB (call1 "js.lib.normZero" key) fun k =>
    letB (objAt id h) fun o =>
    letB (slotsOf o) fun slots =>
    letB (callN "js.heap.collFind" [slots, k, il 0]) fun ix =>
      iteB (ilt ix (il 0))
        (setObjAt id (withSlots o (arrPushB slotTy slots (entrySlot k val bTrue))) h)
        (setObjAt id (withSlots o (primB (.arrSet slotTy) [slots, ix, entrySlot k val bTrue])) h))

/-- `s.add(x)`: the receiver and the heap. -/
def collAddFDef : DefDecl :=
  defN [vTy, vTy, heapTy] resTy (args3 fun r x h =>
    refCase r (fun id => letB (call1 "js.lib.normZero" x) fun k => resB r (callN "js.heap.collPut" [id, k, k, h]))
      (failB resTy "js.refused.not-a-collection"))

/-- `m.set(k, v)`: the receiver and the heap. -/
def collSetFDef : DefDecl :=
  defN [vTy, vTy, vTy, heapTy] resTy (args4 fun r k v h =>
    refCase r (fun id => resB r (callN "js.heap.collPut" [id, k, v, h])) (failB resTy "js.refused.not-a-collection"))

/-- `m.get(k)`. -/
def collGetFDef : DefDecl :=
  defN [vTy, vTy, heapTy] resTy (args3 fun r k h =>
    refCase r
      (fun id => letB (slotsAt id h) fun slots =>
        letB (callN "js.heap.collFind" [slots, k, il 0]) fun ix =>
          resB (iteB (ilt ix (il 0)) undefB (pdField (slotPd slots ix) 1)) h)
      (failB resTy "js.refused.not-a-collection"))

/-- `s.has(x)`, on a collection reference or a set held as a value. -/
def collHasFDef : DefDecl :=
  defN [vTy, vTy, heapTy] resTy (args3 fun r k h =>
    refCase r
      (fun id => resB (boolVB (ile (il 0) (callN "js.heap.collFind" [slotsAt id h, k, il 0]))) h)
      (resB (boolVB (call2 "js.lib.setHas" r k)) h))

/-- `s.delete(x)`: `true` when an entry was present; its slot stays, marked absent. -/
def collDelFDef : DefDecl :=
  defN [vTy, vTy, heapTy] resTy (args3 fun r k h =>
    refCase r
      (fun id => letB (objAt id h) fun o =>
        letB (slotsOf o) fun slots =>
        letB (callN "js.heap.collFind" [slots, k, il 0]) fun ix =>
          iteB (ilt ix (il 0)) (resB fV h)
            (resB tV (setObjAt id (withSlots o (primB (.arrSet slotTy) [slots, ix, deadSlot])) h)))
      (failB resTy "js.refused.not-a-collection"))

/-- `s.clear()`: every entry is marked absent, the list keeps its length. -/
def collClearFDef : DefDecl :=
  defN [vTy, heapTy] resTy (args2 fun r h =>
    refCase r
      (fun id => letB (objAt id h) fun o =>
        resB undefB (setObjAt id (withSlots o (arrMapB slotTy slotTy (slotsOf o) (lam1 slotTy slotTy fun _ => deadSlot))) h))
      (failB resTy "js.refused.not-a-collection"))

/-- The loop of `forEach`: from position `i`, call `f(value, key, collection)` for each present entry; the list is read
again at every step, so entries appended meanwhile are visited and deleted ones skipped. A thrown completion stops it. -/
def collEachDef : DefDecl :=
  defN [.int, vTy, .int, heapTy] resTy (fun
    | [id, f, i, h] =>
      letB (slotsAt id h) fun slots =>
        iteB (ile (arrLenB slotTy slots) i) (resB undefB h)
          (entryOf (arrGetB slotTy slots i) fun ps =>
            iteB (bnot (fld ps 3)) (callN "js.heap.collEach" [id, f, iadd i (il 1), h])
              (resCase (callN "js.heap.invoke" [f, undefB, pack3 (fld ps 1) (fld ps 5) (refVB id), h]) fun v h2 =>
                iteB (call1 "js.lib.isThrown" v) (resB v h2) (callN "js.heap.collEach" [id, f, iadd i (il 1), h2])))
    | _ => failB resTy "js.refused.internal-arity")

def collEachFDef : DefDecl :=
  defN [vTy, vTy, heapTy] resTy (args3 fun r f h =>
    refCase r (fun id => callN "js.heap.collEach" [id, f, il 0, h]) (failB resTy "js.refused.not-a-collection"))

/-! ### Iteration -/

/-- The length of the list of a collection, holes included (what a `for...of` re-reads at each step); for a source that is
not a reference (an array made of a value set), its length. -/
def collIterLenDef : DefDecl :=
  defN [vTy, heapTy] .f64 (args2 fun v h =>
    refCase v (fun id => fofIntB (arrLenB slotTy (slotsAt id h))) (call1 "js.lib.arrLenNum" v))

/-- The first position from `i` on holding a present entry (the length when there is none). -/
def collIterSkipDef : DefDecl :=
  defN [vTy, .f64, heapTy] .f64 (args3 fun v i h =>
    refCase v (fun id => fofIntB (callN "js.heap.collSkip" [slotsAt id h, ftoIntB i])) i)

/-- The element at a position of the list: `mode` 0 the key, 1 the value, 2 the pair `[key, value]`. -/
def elemOf (mode : B) (ps : List B) : B :=
  iteB (ieq mode (il 1)) (fld ps 1)
    (iteB (ieq mode (il 2)) (arrVB (arrPushB vTy (arrPushB vTy (arrEmptyB vTy) (fld ps 5)) (fld ps 1))) (fld ps 5))

def collIterAtDef : DefDecl :=
  defN [vTy, .f64, .int, heapTy] vTy (fun
    | [v, i, mode, h] =>
      refCase v
        (fun id => entryOf (arrGetB slotTy (slotsAt id h) (ftoIntB i)) fun ps => elemOf mode ps)
        (call2 "js.lib.arrAt" v i)
    | _ => failB vTy "js.refused.internal-arity")

/-! ### Spread and construction -/

/-- Append the elements of a built-in iterable to an array value. When the source lives on the heap,
read its current elements and preserve the identity of any objects among them. -/
def arrSpreadValueDef : DefDecl :=
  defN [vTy, vTy, heapTy] vTy (args3 fun base src h =>
    refCase src (fun id =>
      letB (objAt id h) fun obj =>
      letB (classOf obj) fun cls =>
        iteB (ieq cls (il 1))
          (call2 "js.lib.arrSpread" base (call2 "js.heap.toArr" src h))
          (iteB (ieq cls (il setClass))
            (arrFoldB slotTy vTy (slotsOf obj) base (lam2 vTy slotTy vTy fun acc slot =>
              caseB slot [(2, fun fields =>
                withPd (fld fields 1) fun pd =>
                  iteB (band (call2 "js.lib.bytesEq" (fld fields 0) entryKey) (fld pd 3))
                    (call2 "js.lib.push" acc (fld pd 5)) acc)]))
            (failB vTy "js.refused.spread-source")))
      (call2 "js.lib.arrSpread" base src))

/-- Append a value to the array object `tgt`. -/
def pushElemDef : DefDecl :=
  defN [.int, vTy, heapTy] heapTy (args3 fun tgt v h =>
    resCase (callN "js.heap.createDataProperty"
      [tgt, call1 "js.heap.toKey" (numVB (fofIntB (callN "js.heap.arrLength" [tgt, h]))), v, h]) fun _ h2 => h2)

def spreadCollDef : DefDecl :=
  defN [.int, .int, .int, .int, heapTy] heapTy (fun
    | [tgt, src, i, mode, h] =>
      letB (slotsAt src h) fun slots =>
        iteB (ile (arrLenB slotTy slots) i) h
          (entryOf (arrGetB slotTy slots i) fun ps =>
            iteB (fld ps 3)
              (callN "js.heap.spreadColl" [tgt, src, iadd i (il 1), mode, callN "js.heap.pushElem" [tgt, elemOf mode ps, h]])
              (callN "js.heap.spreadColl" [tgt, src, iadd i (il 1), mode, h]))
    | _ => failB heapTy "js.refused.internal-arity")

/-- Consume the captured iterator record. Never read the source again by
index or reread its next method. The fresh literal is not aliased by the
iterator. Each property is defined before the subsequent IteratorStep. -/
private def spreadStepsDef : DefDecl :=
  def3 vTy vTy heapTy resTy fun target record h =>
    JsRealmDispatch.step (call4 "js.heap.itStep" record (il 0) undefB h) fun result h1 =>
      iteB (call1 "js.heap.packDone" result) (resB target h1) <|
      let key := call2 "js.heap.nextKey" target h1
      let item := call1 "js.heap.packVal" result
      JsRealmDispatch.step (call4 "js.heap.createDataProperty"
        (JsRealmDispatch.refIndex target) key item h1) fun ok h2 =>
        iteB (isTrueV ok) (call3 "js.heap.spreadSteps" target record h2)
          (JsRealmDispatch.typeError "Cannot define array element" h2)

/-- Spread uses the runtime value. The only direct enumeration is an
existing collection view with a checked receiver and unmodified method.
Neither the spelling of a tuple nor a type assertion can bypass GetIterator. -/
def spreadIntoDef : DefDecl :=
  def4 vTy vTy .int heapTy resTy fun target src mode h =>
    let ordinary :=
      JsRealmDispatch.step (call2 "js.heap.itOpen" src h) fun record h1 =>
        call3 "js.heap.spreadSteps" target record h1
    refCase target (fun tgt =>
      refCase src (fun sid =>
        letB (classOf (objAt sid h)) fun cls =>
          let view := iteB (ilt mode (il 0)) (iteB (ieq cls (il mapClass)) (il 2) (il 0)) mode
          let method := iteB (ilt mode (il 0)) (strLit "")
            (iteB (ieq mode (il 0)) (strLit "keys")
              (iteB (ieq mode (il 1)) (strLit "values") (strLit "entries")))
          let checked := call4 "js.heap.patternSource" src cls method h
          iteB (bor (ieq cls (il setClass)) (ieq cls (il mapClass)))
            (resB target (callN "js.heap.spreadColl" [tgt, JsRealmDispatch.refIndex checked, il 0, view, h]))
            ordinary)
        (valueCase src [(7, 1, fun _ =>
          JsRealmDispatch.step (call2 "js.heap.privateList" (call1 "js.lib.iterArr" src) h) fun record h1 =>
            call3 "js.heap.spreadSteps" target record h1)] ordinary))
      (failB resTy "js.refused.internal-literal")

/-- The key of the next element of the array object `tgtV` (its length, as a property key). -/
def nextKeyDef : DefDecl :=
  defN [vTy, heapTy] .bytes (args2 fun tgtV h =>
    refCase tgtV (fun tgt => call1 "js.heap.toKey" (numVB (fofIntB (callN "js.heap.arrLength" [tgt, h]))))
      (failB .bytes "js.refused.internal-literal"))

/-- The entries of an array (a value or the array made of a value set) added to the collection `id` of class `cls`: a set
takes each element, a map takes `element[0]` and `element[1]`. -/
def collFillArrDef : DefDecl :=
  defN [.int, .int, vTy, .int, .int, heapTy] heapTy (fun
    | [cls, id, src, i, n, h] =>
      iteB (ile n i) h
        (letB (call3 "js.heap.iterAt" src (fofIntB i) h) fun el =>
          callN "js.heap.collFillArr" [cls, id, src, iadd i (il 1), n,
            iteB (ieq cls (il 3))
              (callN "js.heap.collPut" [id, el, call1 "js.lib.normZero" el, h])
              (callN "js.heap.collPut"
                [id, call3 "js.heap.getElem" el (numVB fZeroB) h, call3 "js.heap.getElem" el (numVB fOneB) h, h])])
    | _ => failB heapTy "js.refused.internal-arity")

/-- The present entries of the collection `src` of the same class added to `id`. -/
def collFillCollDef : DefDecl :=
  defN [.int, .int, .int, .int, heapTy] heapTy (fun
    | [cls, id, src, i, h] =>
      letB (slotsAt src h) fun slots =>
        iteB (ile (arrLenB slotTy slots) i) h
          (entryOf (arrGetB slotTy slots i) fun ps =>
            iteB (fld ps 3)
              (callN "js.heap.collFillColl" [cls, id, src, iadd i (il 1), callN "js.heap.collPut" [id, fld ps 5, fld ps 1, h]])
              (callN "js.heap.collFillColl" [cls, id, src, iadd i (il 1), h]))
    | _ => failB heapTy "js.refused.internal-arity")

/-- `new Set(src)` and `new Map(src)`: the source is `undefined`, `null`, an array (a reference or a value), a value set, or
a collection of the same class; any other iterable is refused by name. -/
def collFillDef : DefDecl :=
  defN [.int, .int, vTy, heapTy] heapTy (fun
    | [cls, id, src, h] =>
      refCase src
        (fun sid => letB (classOf (objAt sid h)) fun sc =>
          iteB (ieq sc (il 1))
            (callN "js.heap.collFillArr" [cls, id, src, il 0, ftoIntB (call2 "js.heap.iterLen" src h), h])
            (iteB (ieq sc cls) (callN "js.heap.collFillColl" [cls, id, sid, il 0, h])
              (failB heapTy "js.refused.collection-source")))
        (valueCase src
          [ (0, 0, fun _ => h), (1, 0, fun _ => h),
            (5, 1, fun _ => callN "js.heap.collFillArr" [cls, id, src, il 0, ftoIntB (call1 "js.lib.arrLenNum" src), h]),
            (7, 1, fun _ => letB (call1 "js.lib.iterArr" src) fun a =>
              callN "js.heap.collFillArr" [cls, id, a, il 0, ftoIntB (call1 "js.lib.arrLenNum" a), h]) ]
          (failB heapTy "js.refused.collection-source"))
    | _ => failB heapTy "js.refused.internal-arity")

/-- `new Set()`, `new Set(src)`, `new Map()`, `new Map(src)` of the class: the reference and the heap. -/
def collNewFromFDef : DefDecl :=
  defN [.int, vTy, heapTy] resTy (args3 fun cls src h =>
    resCase (callN "js.heap.collNew" [cls, h]) fun r h1 =>
      refCase r (fun id => resB r (callN "js.heap.collFill" [cls, id, src, h1])) (failB resTy "js.refused.internal-literal"))

/-- CanBeHeldWeakly. A symbol's description is not its identity: a fresh
symbol may share a description with one stored in the global registry. Only
the registry's actual reference is disallowed. A value-model object or host
handle without reference identity cannot be checked. -/
private def weakKeyDef : DefDecl :=
  defN [vTy, heapTy] .bool (args2 fun key h =>
    refCase key (fun id =>
      letB (objAt id h) fun obj =>
      iteB (ieq (classOf obj) (il JsSymbols.symbolClass))
        (letB (slotsOf obj) fun slots =>
         letB (call3 "js.heap.find" slots symbolDescriptionKey (il 0)) fun ix =>
         iteB (ilt ix (il 0)) (failB .bool "js.refused.weak-key-identity")
           (valueCase (pdField (slotPd slots ix) 1)
             [(0, 0, fun _ => bTrue),
              (4, 1, fun fs =>
                letB (slotsAt (il objectProtoIndex) h) fun registry =>
                letB (call3 "js.heap.find" registry (JsSymbols.regKey (fst fs)) (il 0)) fun pos =>
                  iteB (ilt pos (il 0)) bTrue
                    (bnot (call2 "js.heap.sameValue" key (pdField (slotPd registry pos) 1))))]
             (failB .bool "js.refused.weak-key-identity")))
        bTrue)
      (letB (call1 "js.lib.tag" key) fun tag =>
        iteB (bor (ile tag (il 4)) (ieq tag (il 14))) bFalse
          (failB .bool "js.refused.weak-key-identity")))

/-- A weak insertion throws on a primitive or registered symbol after
evaluating all arguments. Lookup and deletion instead report absence. The
receiver has already been checked at method lookup, before arguments. -/
private def weakOpDef : DefDecl :=
  defN [.int, vTy, vTy, vTy, heapTy] resTy (fun
    | [op, r, key, v, h] =>
      iteB (call2 "js.heap.weakKey" key h)
        (iteB (ieq op (il 0)) (call3 "js.heap.collGetF" r key h)
          (iteB (ieq op (il 1)) (call3 "js.heap.collHasF" r key h)
            (iteB (ieq op (il 2)) (call3 "js.heap.collDelF" r key h)
              (callN "js.heap.collSetF" [r, key, iteB (ieq op (il 3)) v key, h]))))
        (iteB (ilt op (il 3)) (resB (iteB (ieq op (il 0)) undefB fV) h)
          (resB (throwVB (errVB (strLit "TypeError")
            (iteB (ieq op (il 3)) (strLit "Invalid value used as weak map key")
              (strLit "Invalid value used in weak set")))) h))
    | _ => failB resTy "js.refused.internal-arity")

/-- The definitions of the collection library, by identifier. -/
def defs : List (DefId × DefDecl) :=
  [ ("js.heap.weakKey", weakKeyDef), ("js.heap.weakOp", weakOpDef),
    ("js.heap.collectionInstance", collectionInstanceDef), ("js.heap.collReceiver", collReceiverDef),
    ("js.heap.collFind", collFindDef), ("js.heap.collSkip", collSkipDef), ("js.heap.collCount", collCountDef),
    ("js.heap.collSizeV", collSizeVDef), ("js.heap.collNew", collNewDef), ("js.heap.collPut", collPutDef),
    ("js.heap.collAddF", collAddFDef), ("js.heap.collSetF", collSetFDef), ("js.heap.collGetF", collGetFDef),
    ("js.heap.collHasF", collHasFDef), ("js.heap.collDelF", collDelFDef), ("js.heap.collClearF", collClearFDef),
    ("js.heap.collEach", collEachDef), ("js.heap.collEachF", collEachFDef), ("js.heap.collIterLen", collIterLenDef),
    ("js.heap.collIterSkip", collIterSkipDef), ("js.heap.collIterAt", collIterAtDef), ("js.heap.pushElem", pushElemDef),
    ("js.heap.arrSpreadValue", arrSpreadValueDef), ("js.heap.spreadColl", spreadCollDef), ("js.heap.spreadSteps", spreadStepsDef), ("js.heap.spreadInto", spreadIntoDef), ("js.heap.nextKey", nextKeyDef),
    ("js.heap.collFillArr", collFillArrDef), ("js.heap.collFillColl", collFillCollDef), ("js.heap.collFill", collFillDef),
    ("js.heap.collNewFromF", collNewFromFDef) ]

end TypeScriptPlugin.JsCollections
