import TypeScriptPlugin.JsLib
import TypeScriptPlugin.JsBuild
import TypeScriptPlugin.JsLibStd
import TypeScriptPlugin.JsHeap
import TypeScriptPlugin.JsForIn

/-!
# `JSON.stringify` and `JSON.parse` (WG-6639)

`JSON.stringify(value, replacer, space)` is `SerializeJSONProperty`, `SerializeJSONObject` and `SerializeJSONArray` of
ECMA-262 25.5.2, over the heap: the object is read with `[[Get]]` (a getter runs through `js.heap.invoke`), `toJSON` and a
replacer function are called through `js.heap.invoke`, the keys are the enumerable own string keys in `[[OwnPropertyKeys]]`
order (or the property list of a replacer array), `QuoteJSONString` escapes control characters, quotes, backslashes and
lone surrogates, numbers are `numToStr` (`null` when not finite), and `undefined`, functions and symbols are omitted from
objects and `null` in arrays. A cycle is the TypeError of V8, with its multi-line message; a BigInt is the TypeError
`Do not know how to serialize a BigInt`. The `space` argument (a number of spaces, at most 10, or a string of at most 10
units) indents as the specification says. An object of a class other than ordinary objects, arrays and functions is a named
runtime refusal (`js.refused.json-object-class`), and so is a constructor name outside `Object` and `Array` in the cycle
message (`js.refused.json-constructor-name`).

`JSON.parse(text, reviver)` is the grammar of ECMA-404 with V8's `SyntaxError` messages (the message of each error, its
position, line and column, and the context of an unexpected token), building objects on the heap in the order of their
properties (`CreateDataProperty`, so integer keys come first). A reviver is `InternalizeJSONProperty` of ECMA-262 25.5.1:
it is called with the key and the value (V8 adds a third argument, the source text of a primitive, which is not passed here,
so the translation refuses a reviver that could read it).
-/
namespace TypeScriptPlugin.JsJson

open Noema TypeScriptPlugin.JsLib TypeScriptPlugin.JsBuild TypeScriptPlugin.JsLibStd TypeScriptPlugin.JsHeap TypeScriptPlugin.JsForIn

def invokeB : B := refB "js.heap.invoke"
def isThrownB (v : B) : B := call1 "js.lib.isThrown" v
def intStr (i : B) : B := call1 "js.lib.numToStr" (fofIntB i)
def oneArgB (a : B) : B := arrVB (arrPushB vTy (arrEmptyB vTy) a)
def twoArgs (a b : B) : B := arrVB (arrPushB vTy (arrPushB vTy (arrEmptyB vTy) a) b)
def throwErr (name msg : B) : B := throwVB (errVB name msg)

/-- Continue with the value and heap of a result unless the value is a thrown completion, which is the answer. -/
def thenR (r : B) (k : B → B → B) : B :=
  resCase r fun v h => iteB (isThrownB v) (resB v h) (k v h)

/-- Whether a value is a reference to a function object (class 2). -/
def isCallable (v h : B) : B :=
  refCase v (fun id => ieq (classOf (objAt id h)) (il 2)) bFalse

/-- The text of a key value: an index (a number) or a string. -/
def keyBytes (kv : B) : B :=
  valueCase kv [(3, 1, fun f => call1 "js.lib.numToStr" (fst f)), (4, 1, fun f => fst f)]
    (failB .bytes "js.refused.json-key")

def strOf (v : B) : B := valueCase v [(4, 1, fun f => fst f)] (failB .bytes "js.refused.internal-json")

/-! ### QuoteJSONString -/

def hexDigitUnit (d : B) : B := unitStr (iteB (ilt d (il 10)) (iadd d (il 48)) (iadd d (il 87)))

/-- `\uXXXX` with lowercase hex digits. -/
def uEscape (c : B) : B :=
  bcat (strLit "\\u")
    (bcat (hexDigitUnit (idiv c (il 4096)))
      (bcat (hexDigitUnit (imod (idiv c (il 256)) (il 16)))
        (bcat (hexDigitUnit (imod (idiv c (il 16)) (il 16))) (hexDigitUnit (imod c (il 16))))))

def quoteGoDef : DefDecl :=
  defN [.bytes, .int, .bytes] .bytes (fun
    | [s, i, acc] =>
      let next (j : B) (acc' : B) : B := callN "js.json.quoteGo" [s, j, acc']
      iteB (ile (ulen s) i) (bcat acc (strLit "\""))
        (letB (uget s i) fun c =>
          iteB (ieq c (il 34)) (next (iadd i (il 1)) (bcat acc (strLit "\\\"")))
          (iteB (ieq c (il 92)) (next (iadd i (il 1)) (bcat acc (strLit "\\\\")))
          (iteB (ilt c (il 32))
            (next (iadd i (il 1))
              (bcat acc
                (iteB (ieq c (il 8)) (strLit "\\b")
                  (iteB (ieq c (il 9)) (strLit "\\t")
                    (iteB (ieq c (il 10)) (strLit "\\n")
                      (iteB (ieq c (il 12)) (strLit "\\f")
                        (iteB (ieq c (il 13)) (strLit "\\r") (uEscape c))))))))
          (iteB (band (ile (il 55296) c) (ile c (il 56319)))
            -- a high surrogate: kept with a following low surrogate, else escaped
            (iteB (band (ilt (iadd i (il 1)) (ulen s))
                    (band (ile (il 56320) (uget s (iadd i (il 1)))) (ile (uget s (iadd i (il 1))) (il 57343))))
              (next (iadd i (il 2)) (bcat acc (usub s i (il 2))))
              (next (iadd i (il 1)) (bcat acc (uEscape c))))
            (iteB (band (ile (il 56320) c) (ile c (il 57343)))
              (next (iadd i (il 1)) (bcat acc (uEscape c)))
              (next (iadd i (il 1)) (bcat acc (unitStr c))))))))
    | _ => failB .bytes "js.refused.internal-arity")

def quote (s : B) : B := callN "js.json.quoteGo" [s, il 0, strLit "\""]

/-! ### The cycle error of V8 -/

/-- The name of the constructor of an object, for the message of a cycle. -/
def ctorName (oid h : B) : B :=
  iteB (ieq (classOf (objAt oid h)) (il 1)) (strLit "Array")
    (iteB (ieq (classOf (objAt oid h)) (il 0))
      (valueCase (protoOf (objAt oid h))
        [(1, 0, fun _ => strLit "Object"), (13, 1, fun f => iteB (ieq (fst f) (il objectProtoIndex)) (strLit "Object") (failB .bytes "js.refused.json-constructor-name"))]
        (failB .bytes "js.refused.json-constructor-name"))
      (failB .bytes "js.refused.json-constructor-name"))

/-- `property 'k'`, `index 3` or `<anonymous>` (for the empty key). -/
def keyText (kv : B) : B :=
  valueCase kv
    [ (3, 1, fun f => bcat (strLit "index ") (call1 "js.lib.numToStr" (fst f))),
      (4, 1, fun f => iteB (ieq (ulen (fst f)) (il 0)) (strLit "<anonymous>")
        (bcat (strLit "property '") (bcat (fst f) (strLit "'")))) ]
    (failB .bytes "js.refused.json-key")

def stackKey (stack i : B) : B := arrGetB vTy (valueCase (arrGetB vTy stack i) [(5, 1, fst)] (arrEmptyB vTy)) (il 0)
def stackObj (stack i : B) : B := arrGetB vTy (valueCase (arrGetB vTy stack i) [(5, 1, fst)] (arrEmptyB vTy)) (il 1)
def objIdOf (v : B) : B := valueCase v [(13, 1, fst)] (failB .int "js.refused.internal-json")

/-- The lines `from` to `to` of the cycle path, appended to `acc`. -/
def circLinesDef : DefDecl :=
  defN [.array vTy, .int, .int, heapTy, .bytes] .bytes (fun
    | [stack, i, e, h, acc] =>
      iteB (ile e i) acc
        (callN "js.json.circLines"
          [stack, iadd i (il 1), e, h,
           bcat acc (bcat (strLit "\n    |     ")
             (bcat (keyText (stackKey stack i))
               (bcat (strLit " -> object with constructor '") (bcat (ctorName (objIdOf (stackObj stack i)) h) (strLit "'")))))])
    | _ => failB .bytes "js.refused.internal-arity")

/-- The index of the object `oid` in the stack, or -1. -/
def stackFindDef : DefDecl :=
  defN [.array vTy, .int, .int] .int (fun
    | [stack, oid, i] =>
      iteB (ile (arrLenB vTy stack) i) (il (-1))
        (iteB (ieq (objIdOf (stackObj stack i)) oid) i (callN "js.json.stackFind" [stack, oid, iadd i (il 1)]))
    | _ => failB .int "js.refused.internal-arity")

/-- The message of the TypeError for a cycle (`ConstructCircularStructureErrorMessage` of V8): the path from the object that
is met again (index `start` of the stack), with at most two lines after the first and one before the closing line. -/
def circMsg (stack start kv h : B) : B :=
  letB (arrLenB vTy stack) fun size =>
    letB (iadd start (il 1)) fun idx =>
      letB (iteB (ilt size (iadd idx (il 2))) size (iadd idx (il 2))) fun prefixEnd =>
        letB (callN "js.json.circLines" [stack, idx, prefixEnd, h, strLit ""]) fun pre =>
          letB (iteB (ilt (iadd prefixEnd (il 1)) size) (bcat pre (strLit "\n    |     ...")) pre) fun pre2 =>
            letB (iteB (ilt prefixEnd (isub size (il 1))) (isub size (il 1)) prefixEnd) fun idx3 =>
              letB (callN "js.json.circLines" [stack, idx3, size, h, pre2]) fun body =>
                bcat (strLit "Converting circular structure to JSON")
                  (bcat (strLit "\n    --> starting at object with constructor '")
                    (bcat (ctorName (objIdOf (stackObj stack start)) h)
                      (bcat (strLit "'")
                        (bcat body (bcat (strLit "\n    --- ") (bcat (keyText kv) (strLit " closes the circle")))))))

/-! ### SerializeJSONProperty -/

/-- `SerializeJSONProperty(key, holder)`: the value of the property of the holder, through `toJSON` and the replacer, as a
string value, or `undefined`. The arguments: replacer function (or `undefined`), property list (an array of strings, or
`undefined`), gap, indent, the stack of objects being serialized (entries `[key, reference]`), the holder, the key, the heap. -/
def propDef : DefDecl :=
  defN [vTy, vTy, .bytes, .bytes, .array vTy, .int, vTy, heapTy] resTy (fun
    | [rep, pl, gap, indent, stack, hid, kv, h] =>
      thenR (callN "js.heap.get" [hid, keyBytes kv, refVB hid, invokeB, h]) fun v h1 =>
        callN "js.json.prop2" [rep, pl, gap, indent, stack, refVB hid, kv, v, h1]
    | _ => failB resTy "js.refused.internal-arity")

/-- The `toJSON` step: an object with a callable `toJSON` is replaced by its result. -/
def prop2Def : DefDecl :=
  defN [vTy, vTy, .bytes, .bytes, .array vTy, vTy, vTy, vTy, heapTy] resTy (fun
    | [rep, pl, gap, indent, stack, holder, kv, v, h] =>
      let next (v' h' : B) : B := callN "js.json.prop2b" [rep, pl, gap, indent, stack, holder, kv, v', h']
      refCase v
        (fun vid =>
          thenR (callN "js.heap.get" [vid, strLit "toJSON", v, invokeB, h]) fun f h2 =>
            iteB (isCallable f h2)
              (thenR (app4B invokeB f v (oneArgB (strVB (keyBytes kv))) h2) fun v3 h3 => next v3 h3)
              (next v h2))
        (next v h)
    | _ => failB resTy "js.refused.internal-arity")

/-- The replacer step: the replacer function is called on the holder with the key and the value. -/
def prop2bDef : DefDecl :=
  defN [vTy, vTy, .bytes, .bytes, .array vTy, vTy, vTy, vTy, heapTy] resTy (fun
    | [rep, pl, gap, indent, stack, holder, kv, v, h] =>
      iteB (isCallable rep h)
        (thenR (app4B invokeB rep holder (twoArgs (strVB (keyBytes kv)) v) h) fun v2 h2 =>
          callN "js.json.prop3" [rep, pl, gap, indent, stack, kv, v2, h2])
        (callN "js.json.prop3" [rep, pl, gap, indent, stack, kv, v, h])
    | _ => failB resTy "js.refused.internal-arity")

/-- The serialization of a value by its type. -/
def prop3Def : DefDecl :=
  defN [vTy, vTy, .bytes, .bytes, .array vTy, vTy, vTy, heapTy] resTy (fun
    | [rep, pl, gap, indent, stack, kv, v, h] =>
      valueCase v
        [ (0, 0, fun _ => resB undefB h),
          (1, 0, fun _ => resB (strVB (strLit "null")) h),
          (2, 1, fun f => resB (strVB (iteB (fst f) (strLit "true") (strLit "false"))) h),
          (3, 1, fun f =>
            resB (strVB (iteB (fcmpB .lt (fabsB (fst f)) fInf) (call1 "js.lib.numToStr" (fst f)) (strLit "null"))) h),
          (4, 1, fun f => resB (strVB (quote (fst f))) h),
          (13, 1, fun f => callN "js.json.objDispatch" [rep, pl, gap, indent, stack, kv, fst f, h]),
          (14, 1, fun _ => resB (throwErr (strLit "TypeError") (strLit "Do not know how to serialize a BigInt")) h) ]
        (failB resTy "js.refused.json-value-form")
    | _ => failB resTy "js.refused.internal-arity")

def objDispatchDef : DefDecl :=
  defN [vTy, vTy, .bytes, .bytes, .array vTy, vTy, .int, heapTy] resTy (fun
    | [rep, pl, gap, indent, stack, kv, oid, h] =>
      letB (classOf (objAt oid h)) fun cls =>
        iteB (ieq cls (il 0)) (callN "js.json.serObj" [rep, pl, gap, indent, stack, kv, oid, h])
          (iteB (ieq cls (il 1)) (callN "js.json.serArr" [rep, pl, gap, indent, stack, kv, oid, h])
            (iteB (bor (ieq cls (il 2)) (ieq cls (il 5))) (resB undefB h)
              (failB resTy "js.refused.json-object-class")))
    | _ => failB resTy "js.refused.internal-arity")

/-- The cycle test and the stack for the members of the object `oid` reached by `kv`: a cycle is the TypeError, else
`k stack' indent'`. -/
def enter (stack oid kv h indent gap : B) (k : B → B → B) : B :=
  letB (callN "js.json.stackFind" [stack, oid, il 0]) fun at_ =>
    iteB (ile (il 0) at_)
      (resB (throwErr (strLit "TypeError") (circMsg stack at_ kv h)) h)
      (k (arrPushB vTy stack (arrVB (arrPushB vTy (arrPushB vTy (arrEmptyB vTy) kv) (refVB oid)))) (bcat indent gap))

/-- The members of an object: each key from index `i` of `keys`, the member `"key":value` appended to `acc` unless the value
is `undefined`. `indent` is the new indent (the one inside the braces). -/
def objLoopDef : DefDecl :=
  defN [vTy, vTy, .bytes, .bytes, .array vTy, .int, .array vTy, .int, heapTy, .bytes] resTy (fun
    | [rep, pl, gap, indent, stack, oid, keys, i, h, acc] =>
      iteB (ile (arrLenB vTy keys) i) (resB (strVB acc) h)
        (letB (arrGetB vTy keys i) fun kv =>
          thenR (callN "js.json.prop" [rep, pl, gap, indent, stack, oid, kv, h]) fun sv h2 =>
            valueCase sv
              [ (4, 1, fun f =>
                  let sep := iteB (ieq (ulen acc) (il 0)) (strLit "")
                    (iteB (ieq (ulen gap) (il 0)) (strLit ",") (bcat (strLit ",\n") indent))
                  let member := bcat (quote (keyBytes kv)) (bcat (strLit ":") (bcat (iteB (ieq (ulen gap) (il 0)) (strLit "") (strLit " ")) (fst f)))
                  callN "js.json.objLoop" [rep, pl, gap, indent, stack, oid, keys, iadd i (il 1), h2, bcat acc (bcat sep member)]) ]
              (callN "js.json.objLoop" [rep, pl, gap, indent, stack, oid, keys, iadd i (il 1), h2, acc]))
    | _ => failB resTy "js.refused.internal-arity")

/-- The elements of an array: each index from `i` to `len`, the element or `null` appended to `acc`. -/
def arrLoopDef : DefDecl :=
  defN [vTy, vTy, .bytes, .bytes, .array vTy, .int, .int, .int, heapTy, .bytes] resTy (fun
    | [rep, pl, gap, indent, stack, oid, len, i, h, acc] =>
      iteB (ile len i) (resB (strVB acc) h)
        (thenR (callN "js.json.prop" [rep, pl, gap, indent, stack, oid, numVB (fofIntB i), h]) fun sv h2 =>
          let piece := valueCase sv [(4, 1, fst)] (strLit "null")
          let sep := iteB (ieq i (il 0)) (strLit "")
            (iteB (ieq (ulen gap) (il 0)) (strLit ",") (bcat (strLit ",\n") indent))
          callN "js.json.arrLoop" [rep, pl, gap, indent, stack, oid, len, iadd i (il 1), h2, bcat acc (bcat sep piece)])
    | _ => failB resTy "js.refused.internal-arity")

def serObjDef : DefDecl :=
  defN [vTy, vTy, .bytes, .bytes, .array vTy, vTy, .int, heapTy] resTy (fun
    | [rep, pl, gap, indent, stack, kv, oid, h] =>
      enter stack oid kv h indent gap fun stack2 indent2 =>
        letB (valueCase pl [(5, 1, fst)] (enumKeysOf oid h)) fun keys =>
          thenR (callN "js.json.objLoop" [rep, pl, gap, indent2, stack2, oid, keys, il 0, h, strLit ""]) fun bv h2 =>
            letB (strOf bv) fun body =>
              resB (strVB
                (iteB (ieq (ulen body) (il 0)) (strLit "{}")
                  (iteB (ieq (ulen gap) (il 0)) (bcat (strLit "{") (bcat body (strLit "}")))
                    (bcat (strLit "{\n") (bcat indent2 (bcat body (bcat (strLit "\n") (bcat indent (strLit "}")))))))))
                h2
    | _ => failB resTy "js.refused.internal-arity")

def serArrDef : DefDecl :=
  defN [vTy, vTy, .bytes, .bytes, .array vTy, vTy, .int, heapTy] resTy (fun
    | [rep, pl, gap, indent, stack, kv, oid, h] =>
      enter stack oid kv h indent gap fun stack2 indent2 =>
        letB (ftoIntB (call2 "js.heap.iterLen" (refVB oid) h)) fun len =>
          thenR (callN "js.json.arrLoop" [rep, pl, gap, indent2, stack2, oid, len, il 0, h, strLit ""]) fun bv h2 =>
            letB (strOf bv) fun body =>
              resB (strVB
                (iteB (ieq len (il 0)) (strLit "[]")
                  (iteB (ieq (ulen gap) (il 0)) (bcat (strLit "[") (bcat body (strLit "]")))
                    (bcat (strLit "[\n") (bcat indent2 (bcat body (bcat (strLit "\n") (bcat indent (strLit "]")))))))))
                h2
    | _ => failB resTy "js.refused.internal-arity")

/-! ### The arguments of `JSON.stringify` -/

/-- The `n` spaces of a gap, appended to `acc`. -/
def spacesDef : DefDecl :=
  defN [.int, .bytes] .bytes (fun
    | [n, acc] => iteB (ile n (il 0)) acc (callN "js.json.spaces" [isub n (il 1), bcat acc (strLit " ")])
    | _ => failB .bytes "js.refused.internal-arity")

/-- The gap of the `space` argument: `min(10, ToIntegerOrInfinity(space))` spaces for a number, the first ten units for a
string, otherwise empty. -/
def gapOf (space : B) : B :=
  valueCase space
    [ (3, 1, fun f =>
        letB (iteB (fnanB (fst f)) fZeroB (call1 "js.lib.trunc" (fst f))) fun x =>
          callN "js.json.spaces" [iteB (fcmpB .lt (fl 0x4024000000000000) x) (il 10) (ftoIntB (iteB (fcmpB .lt x fZeroB) fZeroB x)), strLit ""]),
      (4, 1, fun f => usub (fst f) (il 0) (iteB (ilt (il 10) (ulen (fst f))) (il 10) (ulen (fst f)))) ]
    (strLit "")

/-- The property list of a replacer array: the strings and numbers of its elements (numbers as text), without duplicates. -/
def plPushDef : DefDecl :=
  defN [.array vTy, vTy] (.array vTy) (fun
    | [acc, x] =>
      letB (valueCase x [(3, 1, fun f => call1 "js.lib.numToStr" (fst f)), (4, 1, fst)] (strLit "")) fun k =>
        iteB (ieq (call1 "js.lib.tag" x) (il 3))
          (callN "js.json.plAdd" [acc, k])
          (iteB (ieq (call1 "js.lib.tag" x) (il 4)) (callN "js.json.plAdd" [acc, k]) acc)
    | _ => failB (.array vTy) "js.refused.internal-arity")

def plAddDef : DefDecl :=
  defN [.array vTy, .bytes] (.array vTy) (fun
    | [acc, k] =>
      iteB (arrFoldB vTy .bool acc bFalse
          (lam2 .bool vTy .bool fun f e => bor f (valueCase e [(4, 1, fun g => call2 "js.lib.bytesEq" (fst g) k)] bFalse)))
        acc (arrPushB vTy acc (strVB k))
    | _ => failB (.array vTy) "js.refused.internal-arity")

def plOfDef : DefDecl :=
  defN [vTy, heapTy] vTy (fun
    | [rep, h] =>
      iteB (refCase rep (fun id => ieq (classOf (objAt id h)) (il 1)) bFalse)
        (valueCase (callN "js.heap.toArr" [rep, h])
          [(5, 1, fun f => arrVB (arrFoldB vTy (.array vTy) (fst f) (arrEmptyB vTy)
            (lam2 (.array vTy) vTy (.array vTy) fun acc x => callN "js.json.plPush" [acc, x])))]
          undefB)
        undefB
    | _ => failB vTy "js.refused.internal-arity")

/-- `JSON.stringify(v, replacer, space)`: a string value, or `undefined`. -/
def stringifyDef : DefDecl :=
  defN [vTy, vTy, vTy, heapTy] resTy (fun
    | [v, rep, space, h] =>
      thenR (callN "js.heap.promoteDeep" [v, h]) fun v1 h1 =>
        resCase (callN "js.heap.alloc" [emptyObject (refVB (il objectProtoIndex)), h1]) fun w h2 =>
          refCase w (fun wid =>
            resCase (callN "js.heap.createDataProperty" [wid, strLit "", v1, h2]) fun _ h3 =>
              callN "js.json.prop"
                [iteB (isCallable rep h3) rep undefB, callN "js.json.plOf" [rep, h3], gapOf space, strLit "",
                 arrEmptyB vTy, wid, strVB (strLit ""), h3])
            (failB resTy "js.refused.internal-literal")
    | _ => failB resTy "js.refused.internal-arity")

/-! ### JSON.parse -/

def isWs (c : B) : B := bor (ieq c (il 32)) (bor (ieq c (il 9)) (bor (ieq c (il 10)) (ieq c (il 13))))
def isDigit (c : B) : B := band (ile (il 48) c) (ile c (il 57))

def skipWsDef : DefDecl :=
  defN [.bytes, .int, .int] .int (fun
    | [s, n, i] => iteB (ile n i) i (iteB (isWs (uget s i)) (callN "js.json.skipWs" [s, n, iadd i (il 1)]) i)
    | _ => failB .int "js.refused.internal-arity")

def digitsEndDef : DefDecl :=
  defN [.bytes, .int, .int] .int (fun
    | [s, n, i] => iteB (ile n i) i (iteB (isDigit (uget s i)) (callN "js.json.digitsEnd" [s, n, iadd i (il 1)]) i)
    | _ => failB .int "js.refused.internal-arity")

/-- The line and the offset of the last line start for an error at `e`, scanning from `i` (V8's `CalculateFileLocation`):
`[line, lastBreak]`. A `\r\n` counts once. -/
def lineColDef : DefDecl :=
  defN [.bytes, .int, .int, .int, .int] vTy (fun
    | [s, i, e, line, last] =>
      iteB (ile e i) (twoArgs (numVB (fofIntB line)) (numVB (fofIntB last)))
        (letB (uget s i) fun c =>
          letB (iteB (band (ieq c (il 13)) (band (ilt i (isub e (il 1))) (ieq (uget s (iadd i (il 1))) (il 10)))) (iadd i (il 1)) i) fun j =>
            letB (uget s j) fun d =>
              iteB (bor (ieq d (il 13)) (ieq d (il 10)))
                (callN "js.json.lineCol" [s, iadd j (il 1), e, iadd line (il 1), iadd j (il 1)])
                (callN "js.json.lineCol" [s, iadd j (il 1), e, line, last]))
    | _ => failB vTy "js.refused.internal-arity")

def syntaxErr (msg : B) : B := throwErr (strLit "SyntaxError") msg

/-- The SyntaxError `<what> at position P (line L column C)` for an error at position `p` of `s`. -/
def errAt (what s p h : B) : B :=
  letB (callN "js.json.lineCol" [s, il 0, p, il 1, il 0]) fun lc =>
    letB (ftoIntB (valueCase (arrGetB vTy (valueCase lc [(5, 1, fst)] (arrEmptyB vTy)) (il 0)) [(3, 1, fst)] fZeroB)) fun line =>
      letB (ftoIntB (valueCase (arrGetB vTy (valueCase lc [(5, 1, fst)] (arrEmptyB vTy)) (il 1)) [(3, 1, fst)] fZeroB)) fun last =>
        resB (syntaxErr (bcat what (bcat (strLit " at position ") (bcat (intStr p)
          (bcat (strLit " (line ") (bcat (intStr line) (bcat (strLit " column ") (bcat (intStr (iadd (il 1) (isub p last))) (strLit ")")))))))))
          h

/-- An unexpected token at position `p`: the end of the input, a special whole text, or the character with its context. -/
def tokErrDef : DefDecl :=
  defN [.bytes, .int, heapTy] resTy (fun
    | [s, p, h] =>
      letB (ulen s) fun n =>
        iteB (ile n p) (resB (syntaxErr (strLit "Unexpected end of JSON input")) h)
          (letB (bcat (strLit "Unexpected token '") (bcat (unitStr (uget s p)) (strLit "', "))) fun head =>
            let tail := strLit " is not valid JSON"
            let q (b : B) : B := bcat (strLit "\"") (bcat b (strLit "\""))
            resB (syntaxErr
              (iteB (bor (bor (call2 "js.lib.bytesEq" s (strLit "NaN")) (call2 "js.lib.bytesEq" s (strLit "Infinity")))
                         (bor (call2 "js.lib.bytesEq" s (strLit "undefined")) (call2 "js.lib.bytesEq" s (strLit "[object Object]"))))
                (bcat (q s) tail)
                (iteB (ilt n (il 21)) (bcat head (bcat (q s) tail))
                  (iteB (ilt p (il 10)) (bcat head (bcat (q (usub s (il 0) (iadd p (il 10)))) (bcat (strLit "...") tail)))
                    (iteB (ilt p (isub n (il 10)))
                      (bcat head (bcat (strLit "...") (bcat (q (usub s (isub p (il 10)) (il 20))) (bcat (strLit "...") tail))))
                      (bcat head (bcat (strLit "...") (bcat (q (usub s (isub p (il 10)) (isub n (isub p (il 10))))) tail))))))))
              h)
    | _ => failB resTy "js.refused.internal-arity")

/-- A result `[value, position]`. -/
def okAt (v i h : B) : B := resB (twoArgs v (numVB (fofIntB i))) h
def resVal (p : B) : B := arrGetB vTy (valueCase p [(5, 1, fst)] (arrEmptyB vTy)) (il 0)
def resPos (p : B) : B := ftoIntB (valueCase (arrGetB vTy (valueCase p [(5, 1, fst)] (arrEmptyB vTy)) (il 1)) [(3, 1, fst)] fZeroB)

def hexVal (c : B) : B :=
  iteB (isDigit c) (isub c (il 48))
    (iteB (band (ile (il 97) c) (ile c (il 102))) (isub c (il 87))
      (iteB (band (ile (il 65) c) (ile c (il 70))) (isub c (il 55)) (il (-1))))

/-- The four hex digits at `i`: the code unit, or the position of the first bad digit as `-(position) - 1`. -/
def hex4GoDef : DefDecl :=
  defN [.bytes, .int, .int, .int, .int] .int (fun
    | [s, n, i, cnt, acc] =>
      iteB (ieq cnt (il 4)) acc
        (iteB (ile n i) (isub (il (-1)) i)
          (letB (hexVal (uget s i)) fun d =>
            iteB (ilt d (il 0)) (isub (il (-1)) i)
              (callN "js.json.hex4Go" [s, n, iadd i (il 1), iadd cnt (il 1), iadd (imul acc (il 16)) d])))
    | _ => failB .int "js.refused.internal-arity")

/-- A run of ordinary string characters from `j`: the index of the first quote, backslash or control character, or the end. -/
def scanRunDef : DefDecl :=
  defN [.bytes, .int, .int] .int (fun
    | [s, n, j] =>
      iteB (ile n j) j
        (letB (uget s j) fun c =>
          iteB (bor (ilt c (il 32)) (bor (ieq c (il 34)) (ieq c (il 92)))) j (callN "js.json.scanRun" [s, n, iadd j (il 1)]))
    | _ => failB .int "js.refused.internal-arity")

/-- The unit a simple escape (`\"`, `\`, `\/`, `\b`, `\f`, `\n`, `\r`, `\t`) stands for, or -1. -/
def simpleEscape (e : B) : B :=
  iteB (ieq e (il 34)) (il 34) (iteB (ieq e (il 92)) (il 92) (iteB (ieq e (il 47)) (il 47)
    (iteB (ieq e (il 98)) (il 8) (iteB (ieq e (il 102)) (il 12) (iteB (ieq e (il 110)) (il 10)
      (iteB (ieq e (il 114)) (il 13) (iteB (ieq e (il 116)) (il 9) (il (-1)))))))))

/-- The escape at `k` (a backslash) of the string being read, `acc2` the text so far. -/
def escGoDef : DefDecl :=
  defN [.bytes, .int, .int, .bytes, heapTy] resTy (fun
    | [s, n, k, acc2, h] =>
      iteB (ile n (iadd k (il 1))) (resB (syntaxErr (strLit "Unexpected end of JSON input")) h)
        (letB (uget s (iadd k (il 1))) fun e =>
          letB (simpleEscape e) fun u =>
            iteB (ile (il 0) u) (callN "js.json.strGo" [s, n, iadd k (il 2), bcat acc2 (unitStr u), h])
              (iteB (ieq e (il 117))
                (letB (callN "js.json.hex4Go" [s, n, iadd k (il 2), il 0, il 0]) fun w =>
                  iteB (ilt w (il 0))
                    (errAt (strLit "Bad Unicode escape in JSON") s (isub (il (-1)) w) h)
                    (callN "js.json.strGo" [s, n, iadd k (il 6), bcat acc2 (unitStr w), h]))
                (iteB (ilt (il 255) e) (callN "js.json.tokErr" [s, iadd k (il 1), h])
                  (errAt (strLit "Bad escaped character in JSON") s (iadd k (il 1)) h))))
    | _ => failB resTy "js.refused.internal-arity")

/-- The string whose opening quote is before `j`: `[string value, position after the closing quote]`. -/
def strGoDef : DefDecl :=
  defN [.bytes, .int, .int, .bytes, heapTy] resTy (fun
    | [s, n, j, acc, h] =>
      letB (callN "js.json.scanRun" [s, n, j]) fun k =>
        letB (bcat acc (usub s j (isub k j))) fun acc2 =>
          iteB (ile n k) (errAt (strLit "Unterminated string in JSON") s k h)
            (letB (uget s k) fun c =>
              iteB (ieq c (il 34)) (okAt (strVB acc2) (iadd k (il 1)) h)
                (iteB (ilt c (il 32)) (errAt (strLit "Bad control character in string literal in JSON") s k h)
                  (callN "js.json.escGo" [s, n, k, acc2, h])))
    | _ => failB resTy "js.refused.internal-arity")

def numDone (s i j h : B) : B :=
  okAt (numVB (call1 "js.lib.strToNum" (usub s i (isub j i)))) j h

/-- The exponent of a number whose integer and fraction parts end at `j4`. -/
def numExpDef : DefDecl :=
  defN [.bytes, .int, .int, .int, heapTy] resTy (fun
    | [s, n, i, j4, h] =>
      iteB (band (ilt j4 n) (bor (ieq (uget s j4) (il 101)) (ieq (uget s j4) (il 69))))
        (letB (iadd j4 (il 1)) fun j5 =>
          letB (iteB (band (ilt j5 n) (bor (ieq (uget s j5) (il 43)) (ieq (uget s j5) (il 45)))) (iadd j5 (il 1)) j5) fun j6 =>
            iteB (bor (ile n j6) (bnot (isDigit (uget s j6))))
              (errAt (strLit "Exponent part is missing a number in JSON") s j6 h)
              (numDone s i (callN "js.json.digitsEnd" [s, n, j6]) h))
        (numDone s i j4 h)
    | _ => failB resTy "js.refused.internal-arity")

/-- The fraction of a number whose integer part ends at `j2`. -/
def numFracDef : DefDecl :=
  defN [.bytes, .int, .int, .int, heapTy] resTy (fun
    | [s, n, i, j2, h] =>
      iteB (band (ilt j2 n) (ieq (uget s j2) (il 46)))
        (letB (iadd j2 (il 1)) fun j3 =>
          iteB (bor (ile n j3) (bnot (isDigit (uget s j3))))
            (errAt (strLit "Unterminated fractional number in JSON") s j3 h)
            (callN "js.json.numExp" [s, n, i, callN "js.json.digitsEnd" [s, n, j3], h]))
        (callN "js.json.numExp" [s, n, i, j2, h])
    | _ => failB resTy "js.refused.internal-arity")

/-- A number at `i` (a `-` or a digit): `[number, position after it]`, or the error of its grammar. -/
def numGoDef : DefDecl :=
  defN [.bytes, .int, .int, heapTy] resTy (fun
    | [s, n, i, h] =>
      letB (iteB (ieq (uget s i) (il 45)) (iadd i (il 1)) i) fun j0 =>
        iteB (bor (ile n j0) (bnot (isDigit (uget s j0)))) (errAt (strLit "No number after minus sign in JSON") s j0 h)
          (letB (iadd j0 (il 1)) fun j1 =>
            iteB (band (ieq (uget s j0) (il 48)) (band (ilt j1 n) (isDigit (uget s j1))))
              (errAt (strLit "Unexpected number in JSON") s j1 h)
              (callN "js.json.numFrac"
                [s, n, i, iteB (ieq (uget s j0) (il 48)) j1 (callN "js.json.digitsEnd" [s, n, j1]), h]))
    | _ => failB resTy "js.refused.internal-arity")

/-- A literal (`true`, `false`, `null`) at `i`: each character is compared, a mismatch is an unexpected token, the end of the
input an unexpected end. -/
def litGoDef : DefDecl :=
  defN [.bytes, .int, .int, .bytes, .int, vTy, heapTy] resTy (fun
    | [s, n, i, lit, k, v, h] =>
      iteB (ile (ulen lit) k) (okAt v i h)
        (iteB (ile n i) (resB (syntaxErr (strLit "Unexpected end of JSON input")) h)
          (iteB (ieq (uget s i) (uget lit k)) (callN "js.json.litGo" [s, n, iadd i (il 1), lit, iadd k (il 1), v, h])
            (callN "js.json.tokErr" [s, i, h])))
    | _ => failB resTy "js.refused.internal-arity")

/-- A value at or after `i` (white space skipped): `[value, position after it]`. -/
def valueGoDef : DefDecl :=
  defN [.bytes, .int, .int, heapTy] resTy (fun
    | [s, n, i0, h] =>
      letB (callN "js.json.skipWs" [s, n, i0]) fun i =>
        iteB (ile n i) (resB (syntaxErr (strLit "Unexpected end of JSON input")) h)
          (letB (uget s i) fun c =>
            iteB (ieq c (il 34)) (callN "js.json.strGo" [s, n, iadd i (il 1), strLit "", h])
              (iteB (ieq c (il 123)) (callN "js.json.objGo" [s, n, iadd i (il 1), h])
                (iteB (ieq c (il 91)) (callN "js.json.arrGo" [s, n, iadd i (il 1), h])
                  (iteB (bor (ieq c (il 45)) (isDigit c)) (callN "js.json.numGo" [s, n, i, h])
                    (iteB (ieq c (il 116)) (callN "js.json.litGo" [s, n, i, strLit "true", il 0, boolVB bTrue, h])
                      (iteB (ieq c (il 102)) (callN "js.json.litGo" [s, n, i, strLit "false", il 0, boolVB bFalse, h])
                        (iteB (ieq c (il 110)) (callN "js.json.litGo" [s, n, i, strLit "null", il 0, nullB, h])
                          (callN "js.json.tokErr" [s, i, h]))))))))
    | _ => failB resTy "js.refused.internal-arity")

/-- The elements of an array, `i` after `[` or after a comma (`first`: after `[`, where `]` is allowed). -/
def arrElemsDef : DefDecl :=
  defN [.bytes, .int, .int, .array vTy, heapTy] resTy (fun
    | [s, n, i, acc, h] =>
      thenR (callN "js.json.valueGo" [s, n, i, h]) fun r h2 =>
        letB (callN "js.json.skipWs" [s, n, resPos r]) fun p =>
          letB (arrPushB vTy acc (resVal r)) fun acc2 =>
            iteB (bor (ile n p) (bnot (bor (ieq (uget s p) (il 44)) (ieq (uget s p) (il 93)))))
              (errAt (strLit "Expected ',' or ']' after array element in JSON") s p h2)
              (iteB (ieq (uget s p) (il 44)) (callN "js.json.arrElems" [s, n, iadd p (il 1), acc2, h2])
                (resCase (callN "js.heap.arrayFrom" [acc2, h2]) fun a h3 => okAt a (iadd p (il 1)) h3))
    | _ => failB resTy "js.refused.internal-arity")

def arrGoDef : DefDecl :=
  defN [.bytes, .int, .int, heapTy] resTy (fun
    | [s, n, i, h] =>
      letB (callN "js.json.skipWs" [s, n, i]) fun p =>
        iteB (band (ilt p n) (ieq (uget s p) (il 93)))
          (resCase (callN "js.heap.arrayFrom" [arrEmptyB vTy, h]) fun a h2 => okAt a (iadd p (il 1)) h2)
          (callN "js.json.arrElems" [s, n, p, arrEmptyB vTy, h])
    | _ => failB resTy "js.refused.internal-arity")

/-- The members of the object `oid`: `i` at the place of a key; `first` is true right after the `{`. -/
def objMembersDef : DefDecl :=
  defN [.bytes, .int, .int, .int, .bool, heapTy] resTy (fun
    | [s, n, oid, i, first, h] =>
      letB (callN "js.json.skipWs" [s, n, i]) fun k0 =>
        iteB (bor (ile n k0) (bnot (ieq (uget s k0) (il 34))))
          (errAt (iteB first (strLit "Expected property name or '}' in JSON") (strLit "Expected double-quoted property name in JSON")) s k0 h)
          (thenR (callN "js.json.strGo" [s, n, iadd k0 (il 1), strLit "", h]) fun kr h2 =>
            letB (callN "js.json.skipWs" [s, n, resPos kr]) fun c0 =>
              iteB (bor (ile n c0) (bnot (ieq (uget s c0) (il 58))))
                (errAt (strLit "Expected ':' after property name in JSON") s c0 h2)
                (thenR (callN "js.json.valueGo" [s, n, iadd c0 (il 1), h2]) fun vr h3 =>
                  resCase (callN "js.heap.createDataProperty" [oid, strOf (resVal kr), resVal vr, h3]) fun _ h4 =>
                    letB (callN "js.json.skipWs" [s, n, resPos vr]) fun p =>
                      iteB (bor (ile n p) (bnot (bor (ieq (uget s p) (il 44)) (ieq (uget s p) (il 125)))))
                        (errAt (strLit "Expected ',' or '}' after property value in JSON") s p h4)
                        (iteB (ieq (uget s p) (il 44)) (callN "js.json.objMembers" [s, n, oid, iadd p (il 1), bFalse, h4])
                          (okAt (refVB oid) (iadd p (il 1)) h4))))
    | _ => failB resTy "js.refused.internal-arity")

def objGoDef : DefDecl :=
  defN [.bytes, .int, .int, heapTy] resTy (fun
    | [s, n, i, h] =>
      resCase (callN "js.heap.alloc" [emptyObject (refVB (il objectProtoIndex)), h]) fun r h2 =>
        refCase r (fun oid =>
          letB (callN "js.json.skipWs" [s, n, i]) fun p =>
            iteB (band (ilt p n) (ieq (uget s p) (il 125))) (okAt r (iadd p (il 1)) h2)
              (callN "js.json.objMembers" [s, n, oid, p, bTrue, h2]))
          (failB resTy "js.refused.internal-literal")
    | _ => failB resTy "js.refused.internal-arity")

/-- The text of a JSON document: its value, or the SyntaxError. -/
def topDef : DefDecl :=
  defN [.bytes, heapTy] resTy (fun
    | [s, h] =>
      letB (ulen s) fun n =>
        thenR (callN "js.json.valueGo" [s, n, il 0, h]) fun r h2 =>
          letB (callN "js.json.skipWs" [s, n, resPos r]) fun p =>
            iteB (ilt p n)
              (errAt (strLit "Unexpected non-whitespace character after JSON") s p h2)
              (resB (resVal r) h2)
    | _ => failB resTy "js.refused.internal-arity")

/-! ### The reviver -/

/-- After a property was revived: `undefined` deletes it, any other value is stored. -/
def storeRevived (vid key nv h : B) : B :=
  iteB (ieq (call1 "js.lib.tag" nv) (il 0))
    (resCase (callN "js.heap.delete" [vid, key, h]) fun _ h2 => h2)
    (resCase (callN "js.heap.createDataProperty" [vid, key, nv, h]) fun _ h2 => h2)

/-- Revive the properties `keys` from index `i` of the object `vid` (the keys are text values), then answer the heap. -/
def reviveKeysDef : DefDecl :=
  defN [.int, .array vTy, .int, vTy, heapTy] resTy (fun
    | [vid, keys, i, rev, h] =>
      iteB (ile (arrLenB vTy keys) i) (resB undefB h)
        (letB (strOf (arrGetB vTy keys i)) fun key =>
          thenR (callN "js.json.walk" [vid, key, rev, h]) fun nv h2 =>
            callN "js.json.reviveKeys" [vid, keys, iadd i (il 1), rev, storeRevived vid key nv h2])
    | _ => failB resTy "js.refused.internal-arity")

def reviveIdxDef : DefDecl :=
  defN [.int, .int, .int, vTy, heapTy] resTy (fun
    | [vid, len, i, rev, h] =>
      iteB (ile len i) (resB undefB h)
        (letB (call1 "js.lib.numToStr" (fofIntB i)) fun key =>
          thenR (callN "js.json.walk" [vid, key, rev, h]) fun nv h2 =>
            callN "js.json.reviveIdx" [vid, len, iadd i (il 1), rev, storeRevived vid key nv h2])
    | _ => failB resTy "js.refused.internal-arity")

/-- `InternalizeJSONProperty(holder, name, reviver)`. -/
def walkDef : DefDecl :=
  defN [.int, .bytes, vTy, heapTy] resTy (fun
    | [hid, name, rev, h] =>
      thenR (callN "js.heap.get" [hid, name, refVB hid, invokeB, h]) fun v h1 =>
        let call (h' : B) : B := app4B invokeB rev (refVB hid) (twoArgs (strVB name) v) h'
        refCase v
          (fun vid =>
            letB (classOf (objAt vid h1)) fun cls =>
              iteB (ieq cls (il 1))
                (thenR (callN "js.json.reviveIdx" [vid, ftoIntB (call2 "js.heap.iterLen" v h1), il 0, rev, h1]) fun _ h2 => call h2)
                (iteB (ieq cls (il 0))
                  (thenR (callN "js.json.reviveKeys" [vid, enumKeysOf vid h1, il 0, rev, h1]) fun _ h2 => call h2)
                  (call h1)))
          (call h1)
    | _ => failB resTy "js.refused.internal-arity")

/-- `JSON.parse(text, reviver)`. -/
def parseDef : DefDecl :=
  defN [vTy, vTy, heapTy] resTy (fun
    | [text, rev, h] =>
      thenR (callN "js.json.top" [call1 "js.lib.toStr" text, h]) fun v h1 =>
        iteB (isCallable rev h1)
          (resCase (callN "js.heap.alloc" [emptyObject (refVB (il objectProtoIndex)), h1]) fun w h2 =>
            refCase w (fun wid =>
              resCase (callN "js.heap.createDataProperty" [wid, strLit "", v, h2]) fun _ h3 =>
                callN "js.json.walk" [wid, strLit "", rev, h3])
              (failB resTy "js.refused.internal-literal"))
          (resB v h1)
    | _ => failB resTy "js.refused.internal-arity")

def defs : List (DefId × DefDecl) :=
  [ ("js.json.quoteGo", quoteGoDef), ("js.json.circLines", circLinesDef), ("js.json.stackFind", stackFindDef),
    ("js.json.prop", propDef), ("js.json.prop2", prop2Def), ("js.json.prop2b", prop2bDef), ("js.json.prop3", prop3Def),
    ("js.json.objDispatch", objDispatchDef), ("js.json.objLoop", objLoopDef), ("js.json.arrLoop", arrLoopDef),
    ("js.json.serObj", serObjDef), ("js.json.serArr", serArrDef), ("js.json.spaces", spacesDef),
    ("js.json.plPush", plPushDef), ("js.json.plAdd", plAddDef), ("js.json.plOf", plOfDef),
    ("js.json.stringify", stringifyDef), ("js.json.skipWs", skipWsDef), ("js.json.digitsEnd", digitsEndDef),
    ("js.json.lineCol", lineColDef), ("js.json.tokErr", tokErrDef), ("js.json.hex4Go", hex4GoDef),
    ("js.json.scanRun", scanRunDef), ("js.json.strGo", strGoDef), ("js.json.escGo", escGoDef), ("js.json.numGo", numGoDef), ("js.json.numFrac", numFracDef), ("js.json.numExp", numExpDef),
    ("js.json.litGo", litGoDef), ("js.json.valueGo", valueGoDef), ("js.json.arrElems", arrElemsDef),
    ("js.json.arrGo", arrGoDef), ("js.json.objMembers", objMembersDef), ("js.json.objGo", objGoDef),
    ("js.json.top", topDef), ("js.json.reviveKeys", reviveKeysDef), ("js.json.reviveIdx", reviveIdxDef),
    ("js.json.walk", walkDef), ("js.json.parse", parseDef) ]

end TypeScriptPlugin.JsJson
