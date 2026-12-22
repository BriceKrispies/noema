import TypeScriptPlugin.JsRealmDispatch
import TypeScriptPlugin.JsIter

/-!
# Live descriptor conversion (WG-7341)

The external descriptor is an ordinary JavaScript object. The internal
descriptor records presence separately from each value. Conversion in
either direction preserves existing references, including getter and
setter identity. Missing property and present-but-undefined are distinct.
-/
namespace TypeScriptPlugin.JsDescriptors

open Noema TypeScriptPlugin.JsLib TypeScriptPlugin.JsBuild TypeScriptPlugin.JsLibStd
open TypeScriptPlugin.JsHeap TypeScriptPlugin.JsRealmDispatch

private def unsupported (reason : String) : B :=
  failB resTy ("js.refused.descriptor-" ++ reason)

private def throwType (msg h : B) : B :=
  call2 "js.heap.materializeError" (throwVB (errVB (strLit "TypeError") msg)) h

/-- The reference runtime's display of a primitive in a TypeError. A
symbol uses its internal description, without invoking a user getter. -/
private def displayDef : DefDecl :=
  def2 vTy heapTy .bytes fun v h =>
    iteB (symbolPrimitive v h)
      (resCase (call2 "js.realm.description" v h) fun d _ =>
        bcat (strLit "Symbol(") (bcat (iteB (tag d 0) (strLit "") (call1 "js.lib.toStr" d)) (strLit ")")))
      (iteB (primitive v h) (call1 "js.lib.toStr" v)
        (failB .bytes "js.refused.descriptor-error-display"))

/-- ToPropertyKey runs once. A user-defined conversion can return a
symbol, mutate the target or throw before the descriptor is consulted. -/
private def withKey (k h : B) (next : B → B → B → B) : B :=
  step (call3 "js.realm.toPrimitive" k bTrue h) fun p h1 =>
    letB (iteB (symbolPrimitive p h1) (call2 "js.heap.toKeyH" p h1) (call1 "js.lib.toStr" p))
      fun key => next key p h1

private def representedTarget (id h : B) : B :=
  letB (classOf (objAt id h)) fun cls =>
    -- Iterator state is stored under inaccessible single-byte keys.
    -- User properties, including an own next, use ordinary descriptors.
    bor (bor (ieq cls (il JsIter.genClass)) (ieq cls (il JsIter.listClass)))
      (bor (ile cls (il 2)) (bor (ieq cls (il regexpClass)) (ieq cls (il errorClass))))

/-- FromPropertyDescriptor builds fresh own data properties in specification
order. Neither reading an accessor descriptor nor copying it calls the getter. -/
private def fromDescriptor (pd h : B) : B :=
  withPd pd fun f =>
    let slot (key : String) (v : B) := slotB (strLit key) (dataPd v bTrue bTrue bTrue)
    let value := [slot "value" (fld f 1), slot "writable" (boolVB (fld f 3))]
    let accessor := [slot "get" (fld f 5), slot "set" (fld f 7)]
    let attrs := [slot "enumerable" (boolVB (fld f 9)), slot "configurable" (boolVB (fld f 11))]
    let slots := iteB (fld f 0) (slotsB (value ++ attrs)) (slotsB (accessor ++ attrs))
    iteB (bor (fld f 0) (fld f 4))
      (call2 "js.heap.alloc" (objB (il 0) (refVB (il objectProtoIndex)) bTrue slots) h)
      (resB undefB h)

def getDescriptorDef : DefDecl :=
  def3 vTy vTy heapTy resTy fun target k h =>
    iteB (call1 "js.lib.isNullish" target)
      (typeError "Cannot convert undefined or null to object" h) <|
    iteB (bnot (tag target 13)) (unsupported "boxed-target") <|
    letB (refIndex target) fun id =>
      iteB (bnot (representedTarget id h)) (unsupported "target") <|
      withKey k h fun key _ h1 =>
        fromDescriptor (call3 "js.heap.getOwn" id key h1) h1

/-- Each HasProperty uses the state left by the preceding Get. A
descriptor getter may change any subsequent field, including via its
prototype. A non-callable get must throw before consulting set. -/
private def readAttribute (d : B) (name : String) (h : B) (next : B → B → B → B) : B :=
  let key := strLit name
  letB (call3 "js.heap.hasProperty" (refIndex d) key h) fun present =>
    step (iteB present (read d key h) (resB undefB h)) fun v h1 =>
      let cont := next present v h1
      if name == "get" || name == "set" then
        let msg := if name == "get" then "Getter must be a function: " else "Setter must be a function: "
        iteB (bor (tag v 0) (callable v h1)) cont
          (throwType (bcat (strLit msg) (call2 "js.realm.descriptorDisplay" v h1)) h1)
      else cont

/-- The pinned runtime includes the descriptor's diagnostic display in
the mixed-kind error. Do not invoke user conversion to obtain it. -/
private def mixedKind (d h : B) : B :=
  letB (objAt (refIndex d) h) fun o =>
    let absent (key : String) := ilt (call3 "js.heap.find" (slotsOf o) (strLit key) (il 0)) (il 0)
    iteB (band (isRef (protoOf o) objectProtoIndex) (band (absent "constructor") (absent "toString")))
      (typeError "Invalid property descriptor. Cannot both specify accessors and a value or writable attribute, #<Object>" h)
      (unsupported "error-display")

/-- ToPropertyDescriptor. Preserve presence bits so partial redefinitions
retain omitted fields. Defaults apply only in ValidateAndApplyPropertyDescriptor. -/
private def withDescriptor (d h : B) (next : B → B → B) : B :=
  iteB (primitive d h)
    (throwType (bcat (strLit "Property description must be an object: ")
      (call2 "js.realm.descriptorDisplay" d h)) h) <|
  iteB (bnot (tag d 13)) (unsupported "object") <|
  iteB (bnot (ieq (classOf (objAt (refIndex d) h)) (il 0))) (unsupported "object") <|
  readAttribute d "enumerable" h fun he e h1 =>
  readAttribute d "configurable" h1 fun hc c h2 =>
  readAttribute d "value" h2 fun hv v h3 =>
  readAttribute d "writable" h3 fun hw w h4 =>
  readAttribute d "get" h4 fun hg g h5 =>
  readAttribute d "set" h5 fun hs s h6 =>
    let flag (x : B) := call1 "js.lib.truthyVal" x
    iteB (band (bor hg hs) (bor hv hw)) (mixedKind d h6) <|
    next (pdB [hv, v, hw, flag w, hg, g, hs, s, he, flag e, hc, flag c]) h6

def definePropertyDef : DefDecl :=
  def4 vTy vTy vTy heapTy resTy fun target k d h =>
    iteB (primitive target h) (typeError "Object.defineProperty called on non-object" h) <|
    iteB (bnot (tag target 13)) (unsupported "target") <|
    letB (refIndex target) fun id =>
      iteB (bnot (representedTarget id h)) (unsupported "target") <|
      withKey k h fun key p h1 =>
      withDescriptor d h1 fun pd h2 =>
        step (call4 "js.heap.defineOwn" id key pd h2) fun ok h3 =>
          iteB (isTrueV ok) (resB target h3) <|
          letB (call2 "js.realm.descriptorDisplay" p h2) fun label =>
          letB (call3 "js.heap.getOwn" id key h2) fun old =>
            iteB (bor (pdField old 0) (pdField old 4))
              (throwType (bcat (strLit "Cannot redefine property: ") label) h3) <|
            iteB (extOf (objAt id h2)) (unsupported "definition-failure")
              (throwType (bcat (strLit "Cannot define property ")
                (bcat label (strLit ", object is not extensible"))) h3)

def defs : List (DefId × DefDecl) :=
  [("js.realm.descriptorDisplay", displayDef),
   ("js.realm.getDescriptor", getDescriptorDef),
   ("js.realm.defineProperty", definePropertyDef)]

end TypeScriptPlugin.JsDescriptors
