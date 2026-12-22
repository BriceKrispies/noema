import Noema.Lib.Regex.Matcher
import TypeScriptPlugin.JsRealmDispatch

/-!
# RegExp and string protocol dispatch over the mutable heap

A literal creates a fresh object. Its private, immutable payload pairs the
compiled matcher with the observable source getter value. Execution uses
only the matcher. The getter text is never parsed or evaluated at runtime.
Its prototype and lastIndex are ordinary heap state. The caller gets the
member before evaluating arguments. Only the invoked function's identity
chooses an intrinsic definition. The protocols subsequently perform their
own live lookups, including Get(exec) on every iteration.

All definitions below are ordinary Noema terms. Each observable step
receives the previous heap and propagates a thrown completion unchanged.
-/
namespace TypeScriptPlugin.JsRegexDispatch
open Noema TypeScriptPlugin.JsLib TypeScriptPlugin.JsBuild TypeScriptPlugin.JsLibStd
open TypeScriptPlugin.JsHeap TypeScriptPlugin.JsRealmDispatch

private def refusal (reason : String) := failB resTy ("js.refused.regexp-" ++ reason)
private def numKey (i : B) := call1 "js.lib.numToStr" (fofIntB i)
private def arg (vs : B) (i : Int) := call2 "js.lib.idxGet" vs (intV (il i))
private def textOf (v : B) := valueCase v [(4, 1, fst)] (failB .bytes "js.refused.regexp-string")
private def arrayOf (v : B) := valueCase v [(5, 1, fst)] (failB (.array vTy) "js.refused.regexp-arguments")
private def minI (x y : B) := iteB (ilt x y) x y
private def writeIndex (rx v h : B) :=
  callN "js.heap.put" [refIndex rx, strLit "lastIndex", v, refB "js.heap.invoke", h]

/-- The shared private slot key is disjoint from all public property keys
and is excluded from OwnPropertyKeys. Only a branded object can contain
this matcher. The public lastIndex is writable and nonconfigurable. -/
private def allocDef : DefDecl :=
  defN [Noema.Regex.nodeTy, .bool, .bool, .int, .bool, .bool, .bytes, heapTy] resTy fun xs =>
    match xs with
    | [node, g, y, count, m, s, source, h] =>
      let matcher := conB valueId 24 [node, g, y, count, m, s, source]
      let props := slotsB [
        slotB collectionEntryKey (dataPd matcher bFalse bFalse bFalse),
        slotB (strLit "lastIndex") (dataPd (numVB fZeroB) bTrue bFalse bFalse)]
      call2 "js.heap.alloc" (objB (il regexpClass) (refVB (il regexpProtoIndex)) bTrue props) h
    | _ => refusal "internal-arity"

private def withMatcher (rx h : B) (next : List B → B) : B :=
  letB (refIndex rx) fun i =>
    iteB (band (ile (il 0) i) (ieq (classOf (objAt i h)) (il regexpClass)))
      (valueCase (pdField (slotPd (slotsOf (objAt i h)) (il 0)) 1)
        [(24, 7, next)] (refusal "private-slot"))
      (refusal "matcher-receiver")

/-- The prototype is the only unbranded receiver for which this getter
succeeds. Merely inheriting a matcher does not confer its internal slots.
Reading an own shadowing property never invokes this accessor. -/
private def sourceDef : DefDecl :=
  def2 vTy heapTy resTy fun rx h =>
    iteB (isRef rx regexpProtoIndex) (resB (strVB (strLit "(?:)")) h) <|
    let branded := refCase rx (fun i => ieq (classOf (objAt i h)) (il regexpClass)) bFalse
    iteB branded (withMatcher rx h fun ms => resB (strVB (fld ms 6)) h)
      (typeError "RegExp.prototype.source getter called on non-RegExp object" h)

private def capAt (caps : B) (i : Nat) := caseB caps [(0, fun _ => il 0), (4, fun fs => fld fs i)]

private def resultDef : DefDecl :=
  defN [.bytes, Noema.Regex.capsTy, .int, heapTy] resTy (args4 fun s caps count h =>
    letB (callN "js.regex.appendCaptures" [s, caps, il 0, count, arrEmptyB vTy]) fun vals =>
      let add (slots : B) (name : String) (v : B) :=
        arrPushB slotTy slots (slotB (strLit name) (dataPd v bTrue bTrue bTrue))
      let slots := add (arraySlots vals) "index" (intV (capAt caps 1))
      let slots := add slots "input" (strVB s)
      let slots := add slots "groups" undefB
      call2 "js.heap.alloc" (objB (il 1) (refVB (il arrayProtoIndex)) bTrue slots) h)

/-- RegExpBuiltinExec: scan from the live cursor for g/y, reset on a
failed scan, commit the successful end before exposing the result. -/
private def execDef : DefDecl :=
  defN [vTy, vTy, heapTy] resTy (args3 fun rx input h =>
    withMatcher rx h fun ms =>
      step (toText input h) fun str h1 =>
      step (read rx (strLit "lastIndex") h1) fun index h2 =>
      withLength index h2 fun start h2 =>
      letB (textOf str) fun s =>
      letB (bor (fld ms 1) (fld ms 2)) fun stateful =>
      let miss := iteB stateful
        (step (writeIndex rx (numVB fZeroB) h2) fun _ h3 => resB nullB h3) (resB nullB h2)
      letB (iteB stateful start (il 0)) fun pos =>
        iteB (ilt (ulen s) pos) miss <|
        caseB (callN "js.regex.scan" [s, fld ms 0, pos, fld ms 2]) [
          (0, fun _ => miss),
          (1, fun gs =>
            letB (fld gs 0) fun caps =>
              let result (h3 : B) := call4 "js.regex.result" s caps (fld ms 3) h3
              iteB stateful (step (writeIndex rx (intV (capAt caps 2)) h2) fun _ h3 => result h3)
                (result h2))])

/-- RegExpExec is distinct from invoking the method explicitly. Only
the protocol falls back to internal matching for a non-callable exec. -/
private def protocolExecDef : DefDecl :=
  defN [vTy, vTy, heapTy] resTy (args3 fun rx str h =>
    step (read rx (strLit "exec") h) fun f h1 =>
      iteB (callable f h1)
        (step (invoke f rx (packArgs [str]) h1) fun r h2 =>
          let object := refCase r (fun i => bnot (ieq (classOf (objAt i h2)) (il 5))) bFalse
          iteB (bor (tag r 1) object) (resB r h2)
            (iteB (primitive r h2) (typeError "RegExp exec method returned something other than an Object or null" h2)
              (refusal "exec-result")))
        (call3 "js.regex.builtinExec" rx str h1))

private def exec (rx str h : B) := call3 "js.regex.protocolExec" rx str h

private def searchDef : DefDecl :=
  defN [vTy, vTy, heapTy] resTy (args3 fun rx input h =>
    step (toText input h) fun s h1 =>
    step (read rx (strLit "lastIndex") h1) fun prev h2 =>
    let zero := numVB fZeroB
    step (iteB (call2 "js.heap.sameValue" prev zero) (resB undefB h2)
      (writeIndex rx zero h2)) fun _ h3 =>
    step (exec rx s h3) fun matched h4 =>
    step (read rx (strLit "lastIndex") h4) fun current h5 =>
    step (iteB (call2 "js.heap.sameValue" current prev) (resB undefB h5)
      (writeIndex rx prev h5)) fun _ h6 =>
    iteB (tag matched 1) (resB (intV (il (-1))) h6) (read matched (strLit "index") h6))

/-- These accessors read the private payload even after public members
have been redefined. The separate flags getter reads each *public*
member, in order, through the actual receiver. -/
private def bitGetterDef : DefDecl :=
  def3 .int vTy heapTy resTy fun op rx h =>
    iteB (isRef rx regexpProtoIndex) (resB undefB h) <|
    withMatcher rx h fun ms =>
      let flag := iteB (ieq op (il 28)) (fld ms 1) <|
        iteB (ieq op (il 30)) (fld ms 4) <|
        iteB (ieq op (il 31)) (fld ms 5) <|
        iteB (ieq op (il 34)) (fld ms 2) bFalse
      resB (boolVB flag) h

private def flagsDef : DefDecl :=
  def2 vTy heapTy resTy fun rx h =>
    let loop := regexpFlags.foldr (fun (name, flag) (next : B → B → B) acc heap =>
      step (read rx (strLit name) heap) fun v h' =>
      letB (iteB (call1 "js.lib.truthyVal" v) (bcat acc (strLit flag)) acc) fun out =>
      next out h') (fun acc heap => resB (strVB acc) heap)
    loop emptyBytes h

private def flagDef : DefDecl :=
  def3 .bytes .int .int .bool fun s c i =>
    band (ilt i (ulen s)) (bor (ieq (uget s i) c) (call3 "js.regex.flag" s c (iadd i (il 1))))

private def hasFlag (s : B) (c : Int) := call3 "js.regex.flag" s (il c) (il 0)
private def readFlags (rx h : B) (k : B → B → B) :=
  step (read rx (strLit "flags") h) fun f h1 =>
  step (toText f h1) fun v h2 => letB (textOf v) fun flags => k flags h2

private def advance (s i unicode : B) : B :=
  let inRange (x lo hi : B) := band (ile lo x) (ile x hi)
  let j := iadd i (il 1)
  iteB (band unicode (band (ilt j (ulen s))
    (band (inRange (uget s i) (il 55296) (il 56319)) (inRange (uget s j) (il 56320) (il 57343)))))
    (iadd j (il 1)) j

/-- A global match, replacement, and string iterator all read and coerce
the matched text once here. Only an empty match observes the live cursor
after that coercion, which may itself mutate the matcher or throw. -/
private def globalWordDef : DefDecl :=
  defN [vTy, vTy, .bool, vTy, heapTy] resTy (args5 fun rx s unicode r h =>
    step (read r (strLit "0") h) fun whole h1 =>
    step (toText whole h1) fun word h2 =>
    iteB (ieq (ulen (textOf word)) (il 0))
      (step (read rx (strLit "lastIndex") h2) fun current h3 =>
        withLength current h3 fun i h4 =>
        step (writeIndex rx (intV (advance (textOf s) i unicode)) h4) fun _ h5 =>
        resB word h5)
      (resB word h2))

/-- Global matching consumes live exec results one at a time. For
replacement, keep references until the second pass, so earlier callbacks
can change the properties read from a later result. -/
private def collectDef : DefDecl :=
  defN [vTy, vTy, .bool, .bool, .array vTy, heapTy] resTy (args6 fun rx s unicode replace acc h =>
    step (exec rx s h) fun r h1 =>
    let finish := iteB replace (resB (arrVB acc) h1)
      (iteB (ieq (arrLenB vTy acc) (il 0)) (resB nullB h1) (call2 "js.heap.arrayFrom" acc h1))
    iteB (tag r 1) finish <|
    step (callN "js.regex.globalWord" [rx, s, unicode, r, h1]) fun word h2 =>
    letB (arrPushB vTy acc (iteB replace r word)) fun vals =>
    callN "js.regex.collect" [rx, s, unicode, replace, vals, h2])

private def matchesDef : DefDecl :=
  def4 vTy vTy .bool heapTy resTy fun rx s replace h =>
    readFlags rx h fun flags h1 =>
    iteB (hasFlag flags 103)
      (step (writeIndex rx (numVB fZeroB) h1) fun _ h2 =>
        callN "js.regex.collect" [rx, s, bor (hasFlag flags 117) (hasFlag flags 118), replace, arrEmptyB vTy, h2])
      (step (exec rx s h1) fun result h2 =>
        let singleton := iteB (tag result 1) (packArgs []) (packArgs [result])
        resB (iteB replace singleton result) h2)

/-- GetSubstitution for numbered captures. Capture zero is included in
the input for $&. Named groups are a separate capability. -/
private def substituteDef : DefDecl :=
  defN [.bytes, .bytes, .int, .array vTy, .int, .bytes] .bytes (args6 fun tpl s pos caps i acc =>
    iteB (ile (ulen tpl) i) acc <|
    letB (iadd i (il 1)) fun j =>
    letB (iadd j (il 1)) fun k =>
    let digit (ix : B) :=
      iteB (ilt ix (ulen tpl))
        (letB (uget tpl ix) fun u =>
          iteB (band (ile (il 48) u) (ile u (il 57))) (isub u (il 48)) (il (-1)))
        (il (-1))
    let cont (ix piece : B) := callN "js.regex.substitute" [tpl, s, pos, caps, ix, bcat acc piece]
    let plain := cont j (usub tpl i (il 1))
    iteB (band (ieq (uget tpl i) (il 36)) (ilt j (ulen tpl)))
      (letB (uget tpl j) fun code =>
        letB (textOf (arrGetB vTy caps (il 0))) fun whole =>
        letB (minI (ulen s) (iadd pos (ulen whole))) fun after =>
        iteB (ieq code (il 36)) (cont k (strLit "$")) <|
        iteB (ieq code (il 38)) (cont k whole) <|
        iteB (ieq code (il 96)) (cont k (usub s (il 0) pos)) <|
        iteB (ieq code (il 39)) (cont k (usub s after (isub (ulen s) after))) <|
        letB (digit j) fun d1 =>
        letB (digit k) fun d2 =>
        letB (iadd (imul d1 (il 10)) d2) fun both =>
        let valid (n : B) := band (ilt (il 0) n) (ilt n (arrLenB vTy caps))
        letB (band (ile (il 0) d2) (valid both)) fun pair =>
        letB (iteB pair both d1) fun ix =>
        iteB (valid ix)
          (letB (arrGetB vTy caps ix) fun cap =>
            cont (iteB pair (iadd k (il 1)) k) (iteB (tag cap 0) emptyBytes (textOf cap))) plain)
      plain)

/-- Retrieve and optionally coerce numbered captures one-by-one. Keep an
unmatched capture undefined. Array indexing is observable on custom exec
results, so neither the reads nor conversions can be batched. -/
private def capturesDef : DefDecl :=
  defN [vTy, .int, .int, .bool, .array vTy, heapTy] resTy (args6 fun r i n stringMode acc h =>
    iteB (ile n i) (resB (arrVB acc) h) <|
    step (read r (numKey i) h) fun raw h1 =>
    step (iteB (band stringMode (bnot (tag raw 0))) (toText raw h1) (resB raw h1)) fun val h2 =>
    callN "js.regex.captures" [r, iadd i (il 1), n, stringMode, arrPushB vTy acc val, h2])

private def substituteOneDef : DefDecl :=
  defN [vTy, .int, .array vTy, vTy, vTy, heapTy] resTy (args6 fun s pos caps named repl h =>
    let args := arrPushB vTy (arrPushB vTy caps (intV pos)) s
    let args := iteB (tag named 0) args (arrPushB vTy args named)
    iteB (callable repl h)
      (step (invoke repl undefB (arrVB args) h) fun v h1 => toText v h1)
      (iteB (tag named 0)
        (resB (strVB (callN "js.regex.substitute" [textOf repl, textOf s, pos, caps, il 0, emptyBytes])) h)
        (refusal "named-substitution")))

private def replaceLoopDef : DefDecl :=
  defN [vTy, vTy, .array vTy, .int, .int, .bytes, heapTy] resTy fun xs =>
    match xs with
    | [s, repl, results, i, cursor, acc, h] =>
      letB (textOf s) fun src =>
      letB (ulen src) fun size =>
      let suffix := iteB (ilt cursor size) (usub src cursor (isub size cursor)) emptyBytes
      iteB (ile (arrLenB vTy results) i) (resB (strVB (bcat acc suffix)) h) <|
      letB (arrGetB vTy results i) fun r =>
      step (read r lengthKey h) fun length h1 =>
      withLength length h1 fun n h1 =>
      step (read r (strLit "0") h1) fun raw h2 =>
      step (toText raw h2) fun word h3 =>
      step (read r (strLit "index") h3) fun index h4 =>
      withLength index h4 fun position h4 =>
      letB (minI position size) fun pos =>
      step (callN "js.regex.captures" [r, il 1, n, bTrue, arrPushB vTy (arrEmptyB vTy) word, h4]) fun vs h5 =>
      step (read r (strLit "groups") h5) fun named h6 =>
      step (callN "js.regex.substituteOne" [s, pos, arrayOf vs, named, repl, h6]) fun replacement h7 =>
      letB (ile cursor pos) fun append =>
      let text := bcat (bcat acc (usub src cursor (isub pos cursor))) (textOf replacement)
      callN "js.regex.replaceLoop" [s, repl, results, iadd i (il 1),
        iteB append (iadd pos (ulen (textOf word))) cursor, iteB append text acc, h7]
    | _ => refusal "internal-arity"

private def replaceDef : DefDecl :=
  def4 vTy vTy vTy heapTy resTy fun rx input replacement h =>
    step (toText input h) fun s h1 =>
    step (iteB (callable replacement h1) (resB replacement h1) (toText replacement h1)) fun repl h2 =>
    step (call4 "js.regex.matches" rx s bTrue h2) fun results h3 =>
    callN "js.regex.replaceLoop" [s, repl, arrayOf results, il 0, il 0, emptyBytes, h3]

/-- Split iterates a distinct sticky matcher, with Get(exec) at each
candidate position. Split captures are copied as-is, without ToString. -/
private def splitLoopDef : DefDecl :=
  defN [vTy, vTy, .int, .int, .array vTy, .int, heapTy] resTy fun
  | [rx, input, p, q, acc, limit, h] =>
    letB (textOf input) fun s =>
    letB (ulen s) fun n =>
    let append (endPos : B) := arrPushB vTy acc (strVB (usub s p (isub endPos p)))
    let again (h' : B) := callN "js.regex.splitLoop" [rx, input, p, iadd q (il 1), acc, limit, h']
    iteB (ile n q) (call2 "js.heap.arrayFrom" (append n) h) <|
    step (writeIndex rx (intV q) h) fun _ h1 =>
    step (exec rx input h1) fun r h2 =>
    iteB (tag r 1) (again h2) <|
    step (read rx (strLit "lastIndex") h2) fun last h3 =>
    withLength last h3 fun endPos h3 =>
    letB (minI endPos n) fun e =>
    iteB (ieq e p) (again h3) <|
    letB (append q) fun parts =>
    -- Stop before Get(length) when the prefix filled the result. Limit
    -- the capture reads too, since a later getter can throw or mutate.
    letB (isub limit (arrLenB vTy parts)) fun room =>
    iteB (ieq room (il 0)) (call2 "js.heap.arrayFrom" parts h3) <|
    step (read r lengthKey h3) fun count h4 =>
    withLength count h4 fun nCaps h4 =>
    let n := minI nCaps (iadd room (il 1))
    step (callN "js.regex.captures" [r, il 1, n, bFalse, parts, h4]) fun vals h5 =>
    letB (arrayOf vals) fun out =>
    iteB (ieq (arrLenB vTy out) limit) (call2 "js.heap.arrayFrom" out h5)
      (callN "js.regex.splitLoop" [rx, input, e, e, out, limit, h5])
  | _ => refusal "internal-arity"

/-- Only the intrinsic species has native construction here. Cloning an
existing compiled matcher is correct if the public flags describe the
same matching semantics. Accessors are observed before this test. -/
private def cloneDef : DefDecl :=
  def3 vTy .bool heapTy resTy fun rx sticky h1 =>
    step (read rx (strLit "constructor") h1) fun ctor h2 =>
    iteB (band (bnot (tag ctor 0)) (primitive ctor h2))
      (typeError "The .constructor property is not an object" h2) <|
    step (iteB (tag ctor 0) (resB undefB h2) (read ctor (wkBytes "species") h2)) fun species h3 =>
    selectSpecies species regexpCtorIndex h3 fun selected =>
    readFlags rx h3 fun flags h4 =>
    let effective := iteB (band sticky (bnot (hasFlag flags 121))) (bcat flags (strLit "y")) flags
    iteB (bnot (isRef selected regexpCtorIndex))
      (step (call4 "js.heap.construct" selected (packArgs [rx, strVB effective]) selected h4) fun result h5 =>
         resB (pack2 result (strVB flags)) h5) <|
    -- The constructor calls IsRegExp, including the observable Get.
    step (read rx (wkBytes "match") h4) fun _ h5 =>
    withMatcher rx h5 fun ms =>
      -- g and y are execution state, independent of the compiled nodes.
      -- m and s affect the compiled pattern and must still agree.
      letB (hasFlag flags 103) fun isGlobal =>
      letB (hasFlag flags 121) fun requestedSticky =>
      let flag (enabled : B) (c : String) := iteB enabled (strLit c) emptyBytes
      let expected := bcat (bcat (flag isGlobal "g") (flag (fld ms 4) "m"))
        (bcat (flag (fld ms 5) "s") (flag requestedSticky "y"))
      iteB (bnot (call2 "js.lib.bytesEq" flags expected)) (refusal "clone-flags") <|
      step (callN "js.regex.alloc" [fld ms 0, isGlobal, bor sticky requestedSticky, fld ms 3,
        fld ms 4, fld ms 5, fld ms 6, h5]) fun clone h6 =>
      resB (pack2 clone (strVB flags)) h6

private def splitDef : DefDecl :=
  def4 vTy vTy vTy heapTy resTy fun rx input limit h =>
    step (toText input h) fun s h1 =>
    step (call3 "js.regex.clone" rx bTrue h1) fun pair h6 =>
    letB (arg pair 0) fun clone =>
      step (iteB (tag limit 0) (resB (intV (il 4294967295)) h6)
        (call2 "js.realm.toUint32" limit h6)) fun lv h6 =>
      letB (ftoIntB (call1 "js.lib.toNumber" lv)) fun bound =>
      iteB (ieq bound (il 0)) (call2 "js.heap.arrayFrom" (arrEmptyB vTy) h6) <|
      iteB (ieq (ulen (textOf s)) (il 0))
        (step (exec clone s h6) fun r h7 =>
          let empty := arrEmptyB vTy
          call2 "js.heap.arrayFrom" (iteB (tag r 1) (arrPushB vTy empty s) empty) h7)
        (callN "js.regex.splitLoop" [clone, s, il 0, il 0, arrEmptyB vTy, bound, h6])

/-- The four captured slots live in the same unforgeable, non-enumerated
heap entry as a matcher payload. An undefined entry denotes [[Done]]. -/
private def iteratorSlot (state : B) :=
  slotB collectionEntryKey (dataPd state bFalse bFalse bFalse)

/-- @@matchAll copies the original cursor *after* species construction.
No exec property is read until the iterator is advanced. -/
private def matchAllDef : DefDecl :=
  def3 vTy vTy heapTy resTy fun rx input h =>
    step (toText input h) fun s h1 =>
    step (call3 "js.regex.clone" rx bFalse h1) fun pair h2 =>
    letB (arg pair 0) fun clone =>
    letB (textOf (arg pair 1)) fun flags =>
    step (read rx (strLit "lastIndex") h2) fun cursor h3 =>
    withLength cursor h3 fun i h4 =>
    step (writeIndex clone (intV i) h4) fun _ h5 =>
    let unicode := bor (hasFlag flags 117) (hasFlag flags 118)
    let state := packArgs [clone, s, boolVB (hasFlag flags 103), boolVB unicode]
    let it := objB (il regexpIteratorClass) (refVB (il regexpIteratorProtoIndex)) bTrue (slotsB [iteratorSlot state])
    call2 "js.heap.alloc" it h5

/-- Render only the receiver diagnostics known without invoking user
code. Objects with custom prototypes or fields can carry a custom tag. -/
private def wrongIterator (recv h : B) : B :=
  let plain := refCase recv (fun i =>
    letB (objAt i h) fun obj =>
      band (ieq (classOf obj) (il 0))
        (band (isRef (protoOf obj) objectProtoIndex) (ieq (arrLenB slotTy (slotsOf obj)) (il 0)))) bFalse
  let shown := iteB plain (strLit "#<Object>") (call1 "js.lib.toStr" recv)
  let msg := bcat (strLit "Method %RegExpStringIterator%.prototype.next called on incompatible receiver ") shown
  iteB (bor plain (tag recv 3))
    (call2 "js.heap.materializeError" (throwVB (errVB (strLit "TypeError") msg)) h)
    (refusal "iterator-receiver")

/-- End the iteration on the *current* heap, preserving public writes
and any nested iteration performed by exec. Throws do not close it. -/
private def markDone (i h : B) :=
  letB (objAt i h) fun obj =>
    let slots := primB (.arrSet slotTy) [slotsOf obj, il 0, iteratorSlot undefB]
    setObjAt i (withSlots obj slots) h

private def iteratorNextDef : DefDecl :=
  def2 vTy heapTy resTy fun it h =>
    let result (done value heap : B) := call2 "js.heap.itResult" (pack2 (boolVB done) value) heap
    let branded := refCase it (fun i => ieq (classOf (objAt i h)) (il regexpIteratorClass)) bFalse
    iteB (bnot branded) (wrongIterator it h) <|
    letB (refIndex it) fun i =>
    letB (pdField (slotPd (slotsOf (objAt i h)) (il 0)) 1) fun state =>
    iteB (tag state 0) (result bTrue undefB h) <|
    letB (arg state 0) fun clone =>
    letB (arg state 1) fun s =>
    step (exec clone s h) fun r h1 =>
    iteB (tag r 1) (result bTrue undefB (markDone i h1)) <|
    iteB (bnot (call1 "js.lib.truthyVal" (arg state 2))) (result bFalse r (markDone i h1)) <|
    let unicode := call1 "js.lib.truthyVal" (arg state 3)
    step (callN "js.regex.globalWord" [clone, s, unicode, r, h1]) fun _ h2 =>
    result bFalse r h2

/-- String.prototype.matchAll performs IsRegExp and validates flags
before GetMethod(@@matchAll). This is required even for overrides. -/
private def checkMatchAllDef : DefDecl :=
  def2 vTy heapTy resTy fun rx h =>
    step (read rx (wkBytes "match") h) fun matchMethod h1 =>
      let isRx := iteB (tag matchMethod 0) (ieq (classOf (objAt (refIndex rx) h1)) (il regexpClass))
        (call1 "js.lib.truthyVal" matchMethod)
      iteB isRx
        (step (read rx (strLit "flags") h1) fun f h2 =>
          iteB (call1 "js.lib.isNullish" f)
            (typeError "The .flags property of the argument to String.prototype.matchAll cannot be null or undefined" h2) <|
          step (toText f h2) fun flags h2 =>
          iteB (hasFlag (textOf flags) 103) (resB undefB h2)
            (typeError "String.prototype.matchAll called with a non-global RegExp argument" h2))
        (resB undefB h1)

/-- GetMethod rejects a present non-callable before invoking exec.
Diagnostic rendering must not itself call any user code. -/
private def invalidMethodDef : DefDecl :=
  def4 .int vTy vTy heapTy resTy fun op rx method h =>
    let unavailable := refusal "protocol-fallback"
    let text := call1 "js.lib.toStr" method
    let formatted := valueCase method [
      (2, 1, fun _ => bcat (strLit "boolean ") text),
      (3, 1, fun _ => bcat (strLit "number ") text),
      (4, 1, fun _ => bcat (strLit "string \"") (bcat text (strLit "\"")))] text
    let abrupt (message : B) := call2 "js.heap.materializeError" (throwVB (errVB (strLit "TypeError") message)) h
    let symbolic := bor (ieq op (il 21)) (ieq op (il 22))
    iteB (band (ile (il 2) (call1 "js.lib.tag" method)) (ile (call1 "js.lib.tag" method) (il 4)))
      (iteB symbolic
        (iteB (ieq (classOf (objAt (refIndex rx) h)) (il regexpClass))
          (abrupt (bcat (strLit "'") (bcat text (bcat (strLit "' returned for property 'Symbol(Symbol.")
            (bcat (iteB (ieq op (il 21)) (strLit "match") (strLit "search"))
              (strLit ")' of object '[object RegExp]' is not a function")))))) unavailable)
        (abrupt (bcat formatted (strLit " is not a function")))) unavailable

/-- String methods delegate to a live symbol-keyed method on the
argument. A user override receives the original receiver, even when an
intrinsic implementation would subsequently coerce it to a string. -/
private def stringMethodDef : DefDecl :=
  def4 .int vTy vTy heapTy resTy fun op recv args h =>
    letB (arg args 0) fun rx =>
    iteB (call1 "js.lib.isNullish" recv) (refusal "nullish-receiver") <|
    iteB (bnot (tag rx 13)) (refusal "string-pattern") <|
    step (iteB (ieq op (il 25)) (call2 "js.regex.checkMatchAll" rx h) (resB undefB h)) fun _ h1 =>
    let key := regexpProtocols.zipIdx.foldr (fun (name, i) rest =>
        iteB (ieq op (il (21 + Int.ofNat i))) (wkBytes name) rest)
      (failB .bytes "js.refused.regexp-protocol")
    step (read rx key h1) fun method h2 =>
      let passExtra := bor (ieq op (il 23)) (ieq op (il 24))
      let vs := iteB passExtra (packArgs [recv, arg args 1]) (packArgs [recv])
      iteB (callable method h2) (invoke method rx vs h2) (call4 "js.regex.invalidMethod" op rx method h2)

/-- The method value was fetched *before* argument evaluation. No
property is fetched a second time to select an intrinsic fast path. -/
private def invokeDef : DefDecl :=
  def4 vTy vTy vTy heapTy resTy fun fn recv args h =>
    letB (refIndex fn) fun op =>
    let is (n : Int) := ieq op (il n)
    let input := arg args 0
    iteB (is 26) (call2 "js.regex.flags" recv h) <|
    iteB (ile (il 27) op) (call3 "js.regex.bitGetter" op recv h) <|
    iteB (ile (il 21) op) (call4 "js.regex.stringMethod" op recv args h) <|
    iteB (bnot (tag recv 13)) (refusal "method-receiver") <|
    iteB (ieq (classOf (objAt (refIndex recv) h)) (il 5)) (refusal "method-receiver") <|
    iteB (is 14) (call3 "js.regex.builtinExec" recv input h) <|
    iteB (is 15)
      (step (toText input h) fun str h1 =>
        step (exec recv str h1) fun result h2 => resB (boolVB (bnot (tag result 1))) h2) <|
    iteB (is 16) (step (toText input h) fun s h1 => call4 "js.regex.matches" recv s bFalse h1) <|
    iteB (is 17) (call3 "js.regex.protocolSearch" recv input h) <|
    iteB (is 18) (call4 "js.regex.protocolReplace" recv input (arg args 1) h) <|
    iteB (is 19) (call4 "js.regex.protocolSplit" recv input (arg args 1) h) <|
    call3 "js.regex.protocolMatchAll" recv input h

def defs : List (DefId × DefDecl) :=
  [("js.regex.invalidMethod", invalidMethodDef), ("js.regex.alloc", allocDef), ("js.regex.invoke", invokeDef), ("js.regex.source", sourceDef),
   ("js.regex.result", resultDef), ("js.regex.builtinExec", execDef), ("js.regex.protocolExec", protocolExecDef),
   ("js.regex.flag", flagDef), ("js.regex.flags", flagsDef), ("js.regex.bitGetter", bitGetterDef),
   ("js.regex.stringMethod", stringMethodDef), ("js.regex.checkMatchAll", checkMatchAllDef),
   ("js.regex.clone", cloneDef), ("js.regex.globalWord", globalWordDef),
   ("js.regex.protocolMatchAll", matchAllDef), ("js.regex.iteratorNext", iteratorNextDef),
   ("js.regex.matches", matchesDef), ("js.regex.collect", collectDef), ("js.regex.protocolSearch", searchDef),
   ("js.regex.captures", capturesDef), ("js.regex.substitute", substituteDef),
   ("js.regex.substituteOne", substituteOneDef), ("js.regex.replaceLoop", replaceLoopDef),
   ("js.regex.protocolReplace", replaceDef), ("js.regex.splitLoop", splitLoopDef), ("js.regex.protocolSplit", splitDef)]

end TypeScriptPlugin.JsRegexDispatch
