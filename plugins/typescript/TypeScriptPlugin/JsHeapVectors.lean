import TypeScriptPlugin.JsCompare
import TypeScriptPlugin.JsHeap
import TypeScriptPlugin.JsExotic
import Noema.Core.Machine
import Noema.Core.Check
/-!
# Test vectors of the object heap (WG-6620)

Every `#guard` runs a closed kernel expression on the reference machine when the plugin is built: the semantics of the
ordinary object operations of `TypeScriptPlugin.JsHeap` (aliasing, prototype lookup and shadowing, property order, arrays,
descriptors, accessors, deletion, prototype cycles), and that every library definition has its declared type. The
expected strings are the answers of the ECMAScript algorithms worked by hand from ECMA-262 sections 10.1 and 10.4.2.
-/
namespace TypeScriptPlugin.JsHeapVectors

open Noema TypeScriptPlugin.JsLib TypeScriptPlugin.JsBuild TypeScriptPlugin.JsLibStd TypeScriptPlugin.JsHeap

/-- The program of the heap library: the value types, the heap types and every library definition. -/
def P : Program :=
  let m : Std.HashMap DefId DefDecl :=
    (JsLib.defs ++ JsLibStd.defs ++ JsCompare.defs ++ JsHeap.defs ++ JsExotic.defs).foldl (fun acc p => acc.insert p.1 p.2) {}
  { type? := fun ty =>
      if ty == valueId then some valueDecl else if ty == propId then some propDecl
      else (types.find? (·.1 == ty)).map (·.2)
    eff? := fun _ => none
    def? := fun d => m.get? d }

/-- Whether a definition has exactly its declared type under the program. -/
def typed (d : DefDecl) : Bool :=
  match Noema.Check.infer P [] [] d.body with
  | .ok τ => Ty.beq τ d.ty
  | .error _ => false

#guard JsHeap.defs.all fun p => typed p.2

/-! ### Rendering -/

def asciiOf (b : ByteArray) : String :=
  String.ofList ((b.toList.zipIdx.filter fun p => p.2 % 2 == 0).map fun p => Char.ofNat p.1.toNat)

def numText (bits : UInt64) : String :=
  let f := Float.ofBits bits
  if f != f then "NaN"
  else if f == f.floor && f.abs < 1.0e15 then
    (if f < 0.0 then "-" else "") ++ toString f.abs.toUInt64.toNat
  else toString f

mutual
def showV : Nat → Value → String
  | 0, _ => "?"
  | n + 1, v =>
    match v with
    | .con _ 0 _ => "undef"
    | .con _ 1 _ => "null"
    | .con _ 2 [.lit (.bool b)] => if b then "true" else "false"
    | .con _ 3 [.lit (.f64 bits)] => numText bits
    | .con _ 4 [.lit (.bytes b)] => asciiOf b
    | .con _ 5 [.arr es] => "[" ++ showList n es.toList ++ "]"
    | .con _ 8 [.lit (.bytes a), .lit (.bytes b)] => asciiOf a ++ ":" ++ asciiOf b
    | .con _ 9 [x] => "throw(" ++ showV n x ++ ")"
    | .con _ 13 [.lit (.int i)] => "#" ++ toString i
    | _ => "?"
def showList : Nat → List Value → String
  | _, [] => ""
  | n, [x] => showV n x
  | n, x :: xs => showV n x ++ "," ++ showList n xs
end

def run (b : B) : String :=
  match (runFast P 50000000 (.start b.run)).1 with
  | .value v => showV 50 v
  | .failed m => "failed:" ++ m
  | .stuck w => "stuck:" ++ w
  | _ => "exhausted"

/-! ### Scenario builders -/

def numI (n : Nat) : B := numVB (fl (Float.ofNat n).toBits)
def sV (s : String) : B := strVB (strLit s)
def startH : B := refB "js.heap.start"

-- ToBoolean treats every modeled object as true, including empty containers,
-- an invalid Date, a host handle and promises carrying falsy payloads.
private def booleanText (v : B) : String := run (boolVB (call1 "js.lib.truthyVal" v))
#guard [arrVB (arrEmptyB vTy), recVB (arrEmptyB (.adt propId [])), setVB (arrEmptyB vTy),
  conB valueId 8 [emptyBytes, emptyBytes], conB valueId 10 [strLit "handle"],
  conB valueId 11 [nullB], conB valueId 12 [undefB], refVB (il 0),
  conB valueId 19 [fl 0x7ff8000000000000]].all (fun v => booleanText v == "true")
#guard [nullB, undefB, sV "", numI 0, conB valueId 14 [il 0]].all (fun v => booleanText v == "false")
#guard booleanText (conB valueId 9 [nullB]) == "failed:js.refused.object-truthiness"

/-- A host that answers the function value `getter` with 42 and runs `setter` as `receiver.backing = argument`. -/
def invoker : B :=
  lamN [vTy, vTy, vTy, heapTy] resTy fun a =>
    match a with
    | [f, rcv, args, h] =>
      let arg := call2 "js.lib.idxGet" args (numI 0)
      iteB (call2 "js.heap.sameValue" f (sV "getter")) (resB (numI 42) h)
        (iteB (call2 "js.heap.sameValue" f (sV "setter"))
          (refCase rcv (fun rid => resCase (callN "js.heap.createDataProperty" [rid, strLit "backing", arg, h])
            fun _ h2 => resB undefB h2) (resB undefB h))
          (resB undefB h))
    | _ => failB resTy "arity"

def obs (xs : List B) : B := arrVB (xs.foldl (fun acc x => arrPushB vTy acc x) (arrEmptyB vTy))

/-- `o.key` (the receiver is `o`). -/
def gv (id : B) (key : String) (h : B) : B :=
  resCase (callN "js.heap.get" [id, strLit key, refVB id, invoker, h]) fun v _ => v
/-- `o.key = v`, answering the boolean of `[[Set]]` and the heap. -/
def setR (id : B) (key : String) (v : B) (h : B) (k : B → B → B) : B :=
  resCase (callN "js.heap.set" [id, strLit key, v, refVB id, invoker, h]) k
def newObj (proto : B) (h : B) (k : B → B → B) : B :=
  resCase (callN "js.heap.newObject" [proto, h]) fun o h1 => refCase o (fun i => k i h1) (failB vTy "not a ref")
def newArr (h : B) (k : B → B → B) : B :=
  resCase (callN "js.heap.newArray" [h]) fun o h1 => refCase o (fun i => k i h1) (failB vTy "not a ref")
def defn (id : B) (key : String) (pd : B) (h : B) (k : B → B → B) : B :=
  resCase (callN "js.heap.defineOwn" [id, strLit key, pd, h]) k

/-! ### Aliasing and mutation -/

/-- Two names of one object: a write through one is seen through the other; an unwritten key is `undefined`. -/
def aliasing : B :=
  newObj (refVB (il 0)) startH fun a h1 =>
  newObj (refVB (il 0)) h1 fun b h2 =>
  setR a "x" (numI 5) h2 fun _ h3 =>
  obs [gv a "x" h3, gv b "x" h3, boolVB (call2 "js.heap.sameValue" (refVB a) (refVB a)), boolVB (call2 "js.heap.sameValue" (refVB a) (refVB b))]

#guard run aliasing == "[5,undef,true,false]"

/-! ### Prototype lookup, shadowing and the `in` operator -/

def shadowing : B :=
  newObj (refVB (il 0)) startH fun p h1 =>
  setR p "x" (numI 1) h1 fun _ h2 =>
  newObj (refVB p) h2 fun c h3 =>
  setR c "y" (numI 9) h3 fun _ h4 =>
  letB (gv c "x" h4) fun before =>
  setR c "x" (numI 2) h4 fun _ h5 =>
  obs [before, gv c "x" h5, gv p "x" h5, gv c "y" h5, gv p "y" h5,
    boolVB (callN "js.heap.hasProperty" [c, strLit "x", h5]), boolVB (callN "js.heap.hasProperty" [p, strLit "y", h5]),
    boolVB (callN "js.heap.protoHas" [p, c, h5]), boolVB (callN "js.heap.protoHas" [c, p, h5])]

#guard run shadowing == "[1,2,1,9,undef,true,false,true,false]"

/-! ### Property order: array indices ascending, then strings in insertion order -/

def order : B :=
  newObj (refVB (il 0)) startH fun o h1 =>
  setR o "b" (numI 1) h1 fun _ h2 =>
  setR o "10" (numI 2) h2 fun _ h3 =>
  setR o "a" (numI 3) h3 fun _ h4 =>
  setR o "2" (numI 4) h4 fun _ h5 =>
  setR o "01" (numI 5) h5 fun _ h6 =>
  setR o "1" (numI 6) h6 fun _ h7 =>
  setR o "4294967295" (numI 7) h7 fun _ h8 =>
  callN "js.heap.ownKeys" [o, h8]

#guard run order == "[1,2,10,b,a,01,4294967295]"

/-! ### Arrays -/

def arrays : B :=
  newArr startH fun a h1 =>
  setR a "0" (numI 10) h1 fun _ h2 =>
  setR a "1" (numI 20) h2 fun _ h3 =>
  letB (gv a "length" h3) fun len2 =>
  setR a "length" (numI 1) h3 fun ok h4 =>
  letB (callN "js.heap.ownKeys" [a, h4]) fun keys1 =>
  setR a "7" (numI 70) h4 fun _ h5 =>
  letB (gv a "length" h5) fun len8 =>
  setR a "length" (numI 3) h5 fun _ h6 =>
  obs [len2, ok, gv a "1" h4, gv a "0" h4, keys1, len8, gv a "7" h6, gv a "length" h6, callN "js.heap.ownKeys" [a, h6]]

#guard run arrays == "[2,true,undef,10,[0,length],8,undef,3,[0,length]]"

/-- An array made from values; a negative or fractional length is a `RangeError`. -/
def arrayFromVals : B :=
  resCase (callN "js.heap.arrayFrom" [arrPushB vTy (arrPushB vTy (arrPushB vTy (arrEmptyB vTy) (numI 1)) (numI 2)) (numI 3), startH])
    fun r h1 => refCase r (fun a =>
      setR a "length" (numVB (fnegB fOneB)) h1 fun bad h2 =>
      setR a "length" (numVB (fl 0x3FF8000000000000)) h2 fun bad2 _ =>
      obs [gv a "length" h1, gv a "2" h1, bad, bad2]) (failB vTy "not a ref")

#guard run arrayFromVals == "[3,3,throw(RangeError:Invalid array length),throw(RangeError:Invalid array length)]"

/-! ### Descriptors -/

def descriptors : B :=
  newObj (refVB (il 0)) startH fun o h1 =>
  defn o "k" (dataPd (numI 1) bFalse bTrue bFalse) h1 fun d1 h2 =>
  setR o "k" (numI 2) h2 fun set1 h3 =>
  -- a non-configurable, non-writable property: the same value may be defined again, another may not
  defn o "k" (valuePd (numI 1)) h3 fun same h4 =>
  defn o "k" (valuePd (numI 3)) h4 fun other h5 =>
  defn o "k" (pdB [bFalse, undefB, bFalse, bFalse, bFalse, undefB, bFalse, undefB, bTrue, bFalse, bFalse, bFalse]) h5 fun enumChange h6 =>
  -- a configurable property can be turned into an accessor and back
  defn o "m" (dataPd (numI 1) bTrue bTrue bTrue) h6 fun _ h7 =>
  defn o "m" (pdB [bFalse, undefB, bFalse, bFalse, bTrue, sV "getter", bFalse, undefB, bFalse, bFalse, bFalse, bFalse]) h7 fun toAcc h8 =>
  letB (gv o "m" h8) fun viaGetter =>
  defn o "m" (valuePd (numI 7)) h8 fun toData h9 =>
  obs [d1, set1, gv o "k" h3, same, other, enumChange, toAcc, viaGetter, toData, gv o "m" h9,
    callN "js.heap.ownKeys" [o, h9]]

#guard run descriptors == "[true,false,1,true,false,false,true,42,true,7,[k,m]]"

/-- A non-extensible object takes no new key and keeps its prototype; its existing keys can still change. -/
def nonExtensible : B :=
  newObj (refVB (il 0)) startH fun o h1 =>
  setR o "a" (numI 1) h1 fun _ h2 =>
  letB (callN "js.heap.preventExtensions" [o, h2]) fun h3 =>
  setR o "b" (numI 2) h3 fun addB h4 =>
  setR o "a" (numI 3) h4 fun setA h5 =>
  resCase (callN "js.heap.setPrototypeOf" [o, nullB, h5]) fun moved h6 =>
  resCase (callN "js.heap.setPrototypeOf" [o, refVB (il 0), h6]) fun kept h7 =>
  obs [addB, setA, moved, kept, gv o "a" h7, gv o "b" h7]

#guard run nonExtensible == "[false,true,false,true,3,undef]"

/-! ### Accessors -/

def accessors : B :=
  newObj (refVB (il 0)) startH fun p h1 =>
  defn p "g" (accPd (sV "getter") (sV "setter") bFalse bTrue) h1 fun _ h2 =>
  newObj (refVB p) h2 fun c h3 =>
  letB (gv c "g" h3) fun got =>
  setR c "g" (numI 7) h3 fun ok h4 =>
  -- the setter ran with the child as receiver: the child has the backing property, the parent does not
  obs [got, ok, gv c "backing" h4, gv p "backing" h4,
    boolVB (callN "js.heap.hasProperty" [c, strLit "backing", h4])]

#guard run accessors == "[42,true,7,undef,true]"

-- An array assigned through a setter is a single argument, never the argument vector.
#guard run (newObj (refVB (il 0)) startH fun o h1 =>
  defn o "g" (accPd (sV "getter") (sV "setter") bFalse bTrue) h1 fun _ h2 =>
  setR o "g" (pack2 (numI 7) (numI 8)) h2 fun _ h3 => gv o "backing" h3) == "[7,8]"

/-- A getter-only accessor: assignment is refused (`false`), and the strict `put` is the named runtime refusal. -/
def getterOnly : B :=
  newObj (refVB (il 0)) startH fun o h1 =>
  defn o "g" (accPd (sV "getter") undefB bFalse bTrue) h1 fun _ h2 =>
  setR o "g" (numI 1) h2 fun ok _ => obs [ok]

#guard run getterOnly == "[false]"

def putRefused : B :=
  newObj (refVB (il 0)) startH fun o h1 =>
  defn o "g" (accPd (sV "getter") undefB bFalse bTrue) h1 fun _ h2 =>
  resCase (callN "js.heap.put" [o, strLit "g", numI 1, invoker, h2]) fun r _ => r

#guard run putRefused == "failed:js.refused.assignment-failure"

def putOk : B :=
  newObj (refVB (il 0)) startH fun o h1 =>
  resCase (callN "js.heap.put" [o, strLit "x", numI 3, invoker, h1]) fun r h2 => obs [r, gv o "x" h2]

#guard run putOk == "[true,3]"

/-! ### Deletion and prototype changes -/

def deletion : B :=
  newObj (refVB (il 0)) startH fun o h1 =>
  setR o "a" (numI 1) h1 fun _ h2 =>
  setR o "b" (numI 2) h2 fun _ h3 =>
  defn o "c" (dataPd (numI 3) bTrue bTrue bFalse) h3 fun _ h4 =>
  resCase (callN "js.heap.delete" [o, strLit "a", h4]) fun d1 h5 =>
  resCase (callN "js.heap.delete" [o, strLit "c", h5]) fun d2 h6 =>
  resCase (callN "js.heap.delete" [o, strLit "zz", h6]) fun d3 h7 =>
  obs [d1, d2, d3, gv o "a" h7, gv o "c" h7, callN "js.heap.ownKeys" [o, h7]]

#guard run deletion == "[true,false,true,undef,3,[b,c]]"

def cycle : B :=
  newObj (refVB (il 0)) startH fun a h1 =>
  newObj (refVB a) h1 fun b h2 =>
  resCase (callN "js.heap.setPrototypeOf" [a, refVB b, h2]) fun cyc h3 =>
  resCase (callN "js.heap.setPrototypeOf" [b, refVB (il 0), h3]) fun ok h4 =>
  obs [cyc, ok, callN "js.heap.getPrototypeOf" [b, h4], boolVB (callN "js.heap.protoHas" [a, b, h4])]

#guard run cycle == "[false,true,#0,false]"

/-! ### SameValue -/

def sameVals : B :=
  let nan := numVB fNaNB
  let pz := numVB fZeroB
  let nz := numVB (fnegB fZeroB)
  obs [boolVB (call2 "js.heap.sameValue" nan nan), boolVB (call2 "js.heap.sameValue" pz nz),
    boolVB (call2 "js.heap.sameValue" pz pz), boolVB (call2 "js.heap.sameValue" (sV "a") (sV "a")),
    boolVB (call2 "js.heap.sameValue" undefB nullB), boolVB (call2 "js.heap.sameValue" (numI 1) (sV "1"))]

#guard run sameVals == "[true,false,true,true,false,false]"

/-! ### The operations the translation emits -/

def literals : B :=
  letB (callN "js.heap.nextRef" [startH]) fun r =>
  letB (callN "js.heap.allocObject" [startH]) fun h1 =>
  letB (callN "js.heap.initProp" [r, strLit "a", numI 1, h1]) fun h2 =>
  letB (callN "js.heap.nextRef" [h2]) fun ra =>
  letB (callN "js.heap.allocArray" [h2]) fun h3 =>
  letB (callN "js.heap.initProp" [ra, strLit "0", numI 5, h3]) fun h4 =>
  letB (callN "js.heap.initProp" [ra, strLit "1", numI 6, h4]) fun h5 =>
  resCase (callN "js.heap.putV" [r, strLit "a", numI 9, h5]) fun _ h6 =>
  resCase (callN "js.heap.putElem" [ra, numI 0, numI 8, h6]) fun _ h7 =>
  letB (recVB (arrPushB propTy (arrEmptyB propTy) (propB (strLit "k") (numI 7)))) fun recv =>
  obs [r, ra, callN "js.heap.getV" [r, strLit "a", h7], callN "js.heap.getV" [ra, strLit "length", h7],
    callN "js.heap.getElem" [ra, numI 1, h7], callN "js.heap.getElem" [ra, numI 0, h7],
    callN "js.heap.getV" [recv, strLit "k", h7], boolVB (call2 "js.lib.seq" r r), boolVB (call2 "js.lib.seq" r ra),
    refCase ra (fun i => callN "js.heap.ownKeys" [i, h7]) (failB vTy "not a ref")]

-- Odd-width internal keys must not alias one another or the empty string.
#guard run (obs [boolVB (call2 "js.lib.bytesEq" codeKey envKey),
  boolVB (call2 "js.lib.bytesEq" codeKey (strLit "")),
  boolVB (call2 "js.lib.bytesEq" envKey envKey)]) == "[false,false,true]"

-- Test every byte of property keys, including odd lengths and private
-- names. A differing byte cannot alias.
#guard (List.range 19).all fun n =>
  let bytes := Array.replicate n (255 : UInt8)
  let key := litB (.bytes (ByteArray.mk bytes))
  let slots := arrPushB slotTy emptySlots (slotB key pdNone)
  let matchesKey (other : Array UInt8) := run (boolVB (ieq
    (call3 "js.heap.find" slots (litB (.bytes (ByteArray.mk other))) (il 0)) (il 0)))
  matchesKey bytes == "true" && matchesKey (bytes.push 255) == "false" &&
    (List.range n).all fun i => matchesKey (bytes.set! i 127) == "false"

-- Intrinsic prototypes precede both fresh, distinct allocations.
#guard run literals == s!"[#{intrinsicPrototypes.length},#{intrinsicPrototypes.length + 1},9,2,6,8,7,true,false,[0,1,length]]"

def writeThroughValue : B :=
  resCase (callN "js.heap.putV" [numI 1, strLit "a", numI 9, startH]) fun r _ => r

#guard run writeThroughValue == "failed:js.refused.alias-mutation"

/-! ### What stays refused, by name -/

/-- A getter reached in an expression position runs user code that the expression cannot thread. -/
def getterInExpression : B :=
  newObj (refVB (il 0)) startH fun o h1 =>
  defn o "g" (accPd (sV "getter") undefB bFalse bTrue) h1 fun _ h2 =>
  obs [callN "js.heap.getV" [refVB o, strLit "g", h2]]

#guard run getterInExpression == "failed:js.refused.accessor-call"

/-- An array length that is not a number needs `ToUint32`'s coercions, which the model does not carry. -/
def lengthCoercion : B :=
  newArr startH fun a h1 =>
  setR a "length" (sV "3") h1 fun r _ => r

#guard run lengthCoercion == "failed:js.refused.array-length-coercion"

/-- A reference read in a callback (no heap) is a named refusal, never a guess. -/
def readWithoutHeap : B :=
  newObj (refVB (il 0)) startH fun o _ => call2 "js.lib.getProp" (refVB o) (strLit "x")

#guard run readWithoutHeap == "failed:js.refused.object-property-without-heap"

end TypeScriptPlugin.JsHeapVectors

