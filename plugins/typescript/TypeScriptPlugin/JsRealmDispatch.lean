import TypeScriptPlugin.JsHeap
import Noema.Core.Machine

/-!
# Operations over live JavaScript references

Callable acquisition precedes argument evaluation. The resolved value and
its receiver are passed separately to the invocation machinery. Every
coercion can re-enter program code or throw. Both numeric and string
conversion use the same execution path, including symbols returned by
accessors or methods.
-/
namespace TypeScriptPlugin.JsRealmDispatch
open Noema TypeScriptPlugin.JsLib TypeScriptPlugin.JsBuild TypeScriptPlugin.JsLibStd
open TypeScriptPlugin.JsHeap

/-- At the identity guard, the machine has already evaluated the
receiver, property and arguments. The selected arm starts with their
exact environment and continuation, even when execution subsequently
throws, makes an external request, fails or runs out of fuel. This proves
branch selection, not the implementation of any ECMAScript intrinsic. -/
theorem capturedGuard (P : Program) (fuel : Nat) (env : List Value) (k : List Frame)
    (selected : Bool) (special general : Expr) :
    (Noema.run P (fuel+1) (.ret (.lit (.bool selected)) (.iteBranch env special general :: k))).1 =
    (Noema.run P fuel (.eval (if selected then special else general) env k)).1 := by
  cases selected <;> rfl

def step (action : B) (next : B → B → B) : B :=
  resCase action fun v h => iteB (call1 "js.lib.isThrown" v) (resB v h) (next v h)

def typeError (text : String) (h : B) :=
  call2 "js.heap.materializeError" (throwVB (errVB (strLit "TypeError") (strLit text))) h
def tag (v : B) (n : Int) := ieq (call1 "js.lib.tag" v) (il n)
def refIndex (v : B) := refCase v id (il (-1))
def isRef (v : B) (n : Int) := ieq (refIndex v) (il n)
def intV (i : B) := numVB (fofIntB i)
def read (obj key h : B) := call3 "js.realm.getMethodValue" obj key h
def invoke (fn recv args h : B) := call4 "js.heap.invoke" fn recv args h
def callable (v h : B) : B :=
  refCase v (fun i =>
    letB (classOf (objAt i h)) fun cls =>
      iteB (ieq cls (il 8)) (failB .bool "js.refused.callable-proxy") (ieq cls (il 2)))
    (iteB (tag v 10) (failB .bool "js.refused.host-callable") bFalse)

private def lookupDef : DefDecl :=
  defN [vTy, .bytes, heapTy] resTy (args3 fun recv key h =>
    let get (id : B) := callN "js.heap.get" [id, key, recv, refB "js.heap.invoke", h]
    iteB (tag recv 4) (get (il stringProtoIndex))
      (iteB (tag recv 13) (get (refIndex recv)) (failB resTy "js.refused.lookup-receiver")))

def symbolPrimitive (v h : B) :=
  band (tag v 13) (ieq (classOf (objAt (refIndex v) h)) (il 5))
def primitive (v h : B) :=
  bor (bor (ile (call1 "js.lib.tag" v) (il 4)) (tag v 14)) (symbolPrimitive v h)
def toText (v h : B) := call2 "js.realm.toText" v h

/-- OrdinaryToPrimitive. Both hints use the same ordered lookups,
observed invocations and exception propagation. Missing inherited
Object.prototype functions remain capability refusals in heap.get. -/
private def ordinaryPrimitiveDef : DefDecl :=
  def4 vTy .bool .bool heapTy resTy fun v stringHint first h =>
    let key := iteB (primB .boolEq [stringHint, first]) (strLit "toString") (strLit "valueOf")
    step (read v key h) fun f h1 =>
      let fallback (h2 : B) := iteB first (call4 "js.realm.ordinaryPrimitive" v stringHint bFalse h2)
        (typeError "Cannot convert object to primitive value" h2)
      iteB (callable f h1)
        (step (invoke f v (packArgs []) h1) fun answer h2 =>
          iteB (primitive answer h2) (resB answer h2) (fallback h2))
        (fallback h1)

private def primitiveDef : DefDecl :=
  def3 vTy .bool heapTy resTy fun v stringHint h =>
    iteB (primitive v h) (resB v h) <|
    iteB (bnot (tag v 13)) (failB resTy "js.refused.coercion-receiver") <|
    step (read v (wkBytes "toPrimitive") h) fun f h1 =>
      iteB (call1 "js.lib.isNullish" f) (call4 "js.realm.ordinaryPrimitive" v stringHint bTrue h1) <|
      let hint := strVB (iteB stringHint (strLit "string") (strLit "number"))
      iteB (callable f h1)
        (step (invoke f v (packArgs [hint]) h1) fun answer h2 =>
          iteB (primitive answer h2) (resB answer h2)
            (typeError "Cannot convert object to primitive value" h2))
        (failB resTy "js.refused.to-primitive-method")

private def toTextDef : DefDecl :=
  def2 vTy heapTy resTy fun v h =>
    step (call3 "js.realm.toPrimitive" v bTrue h) fun p h1 =>
      iteB (symbolPrimitive p h1) (typeError "Cannot convert a Symbol value to a string" h1)
        (resB (strVB (call1 "js.lib.toStr" p)) h1)

/-- Numeric-hint ToPrimitive includes a catchable TypeError for
BigInt and Symbol. Conversion runs once, before the caller observes the
number or applies its operation-specific bounds. -/
private def numberDef : DefDecl :=
  def2 vTy heapTy resTy fun v h =>
    step (call3 "js.realm.toPrimitive" v bFalse h) fun p h1 =>
    iteB (symbolPrimitive p h1) (typeError "Cannot convert a Symbol value to a number" h1) <|
    iteB (tag p 14) (typeError "Cannot convert a BigInt value to a number" h1) <|
    resB (numVB (call1 "js.lib.toNumber" p)) h1

private def lengthDef : DefDecl :=
  def2 vTy heapTy resTy fun v h =>
    step (call2 "js.realm.toNumber" v h) fun p h1 =>
    letB (call1 "js.lib.toNumber" p) fun n =>
      let len := iteB (fcmpB .lt fZeroB n)
        (iteB (fcmpB .lt n fTwo53) (ftoIntB (call1 "js.lib.floor" n)) (il 9007199254740991)) (il 0)
      resB (intV len) h1

private def uint32Def : DefDecl :=
  def2 vTy heapTy resTy fun v h =>
    step (call2 "js.realm.toNumber" v h) fun p h1 =>
    resB (intV (JsBitwise.toU32Int (call1 "js.lib.toNumber" p))) h1

def withLength (v h : B) (next : B → B → B) :=
  step (call2 "js.realm.toLength" v h) fun len h1 =>
    letB (ftoIntB (call1 "js.lib.toNumber" len)) fun n => next n h1

def defs : List (DefId × DefDecl) :=
  [("js.realm.primitive", def2 vTy heapTy .bool primitive), ("js.realm.getMethodValue", lookupDef),
   ("js.realm.toNumber", numberDef), ("js.realm.toUint32", uint32Def),
   ("js.realm.toLength", lengthDef), ("js.realm.ordinaryPrimitive", ordinaryPrimitiveDef),
   ("js.realm.toPrimitive", primitiveDef), ("js.realm.toText", toTextDef)]

end TypeScriptPlugin.JsRealmDispatch
