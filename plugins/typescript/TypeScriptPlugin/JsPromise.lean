import TypeScriptPlugin.JsHost
/-!
# JavaScript promise capabilities and jobs

Constructed and derived promises have heap identity. Their resolving functions share one lock.
A pending promise holds its reactions in registration order; settlement publishes those reactions
to the same FIFO used by every promise on the heap. The entry driver runs jobs with the latest
heap before requesting a recorded host event. Jobs scheduled by a handler follow every job already
in the queue. Each await continuation is itself a reaction, so suspension returns control to the
surrounding JavaScript turn.

The value-only definitions below operate on already settled values without observable heap or
host effects. Arbitrary user thenables remain outside the heap model.
-/
namespace TypeScriptPlugin.JsPromise

open Noema TypeScriptPlugin.JsLib TypeScriptPlugin.JsBuild TypeScriptPlugin.JsLibStd TypeScriptPlugin.JsHeap

/-- A constructed promise has a stable reference throughout its life. -/
def promiseClass : Int := 11

/-- Generated function codes are natural numbers, and an absent code reads as -1. -/
def resolveCode : Int := -2
def rejectCode : Int := -3

def isPromiseRef (v h : B) : B :=
  refCase v (fun id => ieq (classOf (objAt id h)) (il promiseClass)) bFalse

/-- Slots of these internal heap objects use odd-length keys outside the UTF-16 string space. -/
private def privateSlot (i : Nat) (v : B) : B :=
  slotB (primB .bytesMake [il 1, litB (.u8 i.toUInt8)]) (dataPd v bFalse bFalse bFalse)

private def raw (id : B) (i : Nat) (h : B) : B :=
  pdField (slotPd (slotsOf (objAt id h)) (il (Int.ofNat i))) 1

private def putRaw (id : B) (i : Nat) (v h : B) : B :=
  letB (objAt id h) fun o =>
    setObjAt id (withSlots o (primB (.arrSet slotTy) [slotsOf o, il (Int.ofNat i), privateSlot i v])) h

private def allocInternal (cls : Int) (values : List B) (h : B) : B :=
  let slots := values.zipIdx.foldl (fun acc (v, i) => arrPushB slotTy acc (privateSlot i v)) emptySlots
  callN "js.heap.alloc" [objB (il cls) (refVB (il objectProtoIndex)) bTrue slots, h]

private def emptyList : B := arrVB (arrEmptyB vTy)
private def number (i : B) : B := numVB (fofIntB i)
private def integer (v : B) : B := valueCase v [(3, 1, fun fs => ftoIntB (fst fs))] (failB .int "js.refused.promise-job")
private def arrData (v : B) : B := valueCase v [(5, 1, fst)] (failB (.array vTy) "js.refused.promise-job")
private def fields (xs : List B) : B := arrVB (xs.foldl (arrPushB vTy) (arrEmptyB vTy))
private def element (a : B) (i : Nat) : B := arrGetB vTy a (il (Int.ofNat i))
private def pending (h : B) : B := allocInternal promiseClass [undefB, emptyList] h
private def settled (v : B) : B :=
  letB (call1 "js.lib.tag" v) fun t => bor (ieq t (il 11)) (ieq t (il 12))

/-- A capability holds the settlement (undefined=open, true=locked, prom/rej=settled) and the
ordered reactions waiting for settlement. A separate, unreachable class-12 heap object carries
the global FIFO. Looking it up by class preserves every source-visible intrinsic's properties. -/
private def queueClass : Int := 12
private def allClass : Int := 13

def queueIdDef : DefDecl :=
  defN [.int, heapTy] .int (args2 fun i h =>
    iteB (ile (caseB h [(1, fun fs => arrLenB objTy (fst fs))]) i) (il (-1))
      (iteB (ieq (classOf (objAt i h)) (il queueClass)) i
        (call2 "js.heap.promiseQueueId" (iadd i (il 1)) h)))

/-- The queue stores a cursor and a vector of (reaction, settlement) jobs. -/
def enqueueDef : DefDecl :=
  defN [vTy, vTy, heapTy] heapTy (args3 fun reaction outcome h =>
    letB (fields [reaction, outcome]) fun job =>
      letB (call2 "js.heap.promiseQueueId" (il 0) h) fun id =>
        iteB (ilt id (il 0))
          (resCase (allocInternal queueClass [number (il 0), fields [job]] h) fun _ h' => h')
          (putRaw id 1 (arrVB (arrPushB vTy (arrData (raw id 1 h)) job)) h))

private inductive JobKind where
  | thenDo | finallyDo | resume | adopt | forward | preserve | allElement

private def kindNum : JobKind → Int
  | .thenDo => 0 | .finallyDo => 1 | .resume => 2 | .adopt => 3
  | .forward => 4 | .preserve => 5 | .allElement => 6

private def reaction (kind : JobKind) (dest : B) (args : List B := []) : B :=
  fields (number (il (kindNum kind)) :: dest :: args)

/-- Schedule immediately for a settled source, or append the reaction to its pending list. -/
def subscribeDef : DefDecl :=
  defN [vTy, vTy, heapTy] heapTy (args3 fun source r h =>
    let schedule (v : B) := callN "js.heap.promiseEnqueue" [r, v, h]
    iteB (settled source) (schedule source)
      (refCase source (fun id =>
        iteB (ieq (classOf (objAt id h)) (il promiseClass))
          (letB (raw id 0 h) fun state =>
            iteB (settled state) (schedule state)
              (putRaw id 1 (arrVB (arrPushB vTy (arrData (raw id 1 h)) r)) h))
          (failB heapTy "js.refused.promise-thenable")) (failB heapTy "js.refused.promise-receiver")))

def publishDef : DefDecl :=
  defN [vTy, vTy, heapTy] heapTy (args3 fun p outcome h =>
    refCase p (fun id =>
      letB (arrData (raw id 1 h)) fun reactions =>
        arrFoldB vTy heapTy reactions (putRaw id 1 emptyList (putRaw id 0 outcome h))
          (lam2 heapTy vTy heapTy fun acc r => callN "js.heap.promiseEnqueue" [r, outcome, acc]))
      (failB heapTy "js.refused.promise-state"))

/-- Invoke the resolve/reject function only once. Adoption first enqueues the equivalent of
NewPromiseResolveThenableJob, whose registration schedules a separate forwarding reaction. -/
def settleDef : DefDecl :=
  defN [vTy, .bool, vTy, heapTy] resTy (args4 fun p reject x h =>
    refCase p (fun id =>
      valueCase (raw id 0 h) [(0, 0, fun _ =>
        let put (v h' : B) := resB undefB (callN "js.heap.promisePublish" [p, v, h'])
        letB (putRaw id 0 tV h) fun locked =>
          iteB reject (put (conB valueId 12 [x]) locked)
            (iteB (bor (isPromiseRef x locked) (settled x))
              (iteB (refCase x (fun other => ieq id other) bFalse)
                (put (conB valueId 12 [errVB (strLit "TypeError") (strLit "Chaining cycle detected for promise #<Promise>")]) locked)
                (resB undefB (callN "js.heap.promiseEnqueue" [reaction .adopt p, x, locked])))
              (refCase x (fun other =>
                resCase (callN "js.heap.get" [other, strLit "then", x, refB "js.heap.invoke", locked]) fun th h' =>
                  iteB (call1 "js.lib.isThrown" th) (put (conB valueId 12 [call1 "js.lib.thrownVal" th]) h')
                    (iteB (bor (valueCase th [(10, 1, fun _ => bTrue)] bFalse)
                               (refCase th (fun f => ieq (classOf (objAt f h')) (il 2)) bFalse))
                      (failB resTy "js.refused.promise-thenable") (put (conB valueId 11 [x]) h')))
                (put (call1 "js.lib.promiseResolveV" x) locked))))] (resB undefB h))
      (failB resTy "js.refused.promise-state"))

/-- Invoke the executor with the resolving functions for a new promise, synchronously. -/
def promiseNewDef : DefDecl :=
  defN [vTy, heapTy] resTy (args2 fun executor h =>
    resCase (pending h) fun p h1 =>
      -- Both resolving functions are callable but lack [[Construct]].
      let resolver (code : Int) (heap : B) :=
        callN "js.classes.allocFunction" [fofIntB (il code), p, strVB emptyBytes, fOneB, il 1, heap]
      resCase (resolver resolveCode h1) fun resolve h2 =>
        resCase (resolver rejectCode h2) fun reject h3 =>
          resCase (callN "js.heap.invoke" [executor, undefB, pack2 resolve reject, h3]) fun outcome h4 =>
            iteB (call1 "js.lib.isThrown" outcome)
              (resCase (callN "js.heap.promiseSettle" [p, bTrue, call1 "js.lib.thrownVal" outcome, h4])
                fun _ h5 => resB p h5)
              (resB p h4))

/-- Return a settlement when available. A pending or locked promise retains its heap identity. -/
def promiseViewDef : DefDecl :=
  defN [vTy, heapTy] vTy (args2 fun p h =>
    refCase p (fun id => iteB (ieq (classOf (objAt id h)) (il promiseClass))
      (letB (raw id 0 h) fun state => iteB (settled state) state p) p) p)

/-- Whether a value may be called: a host handle (10) or a reference to a function object (13). -/
def isCallableVDef : DefDecl :=
  def1 vTy .bool fun a =>
    let t := call1 "js.lib.tag" a
    bor (ieq t (il 10)) (ieq t (il 13))

/-- Promise resolution over values (ECMA-262 27.2.1.3.2), the value form of `js.heap.promiseResolve`:
a settled promise is answered as it is, a thrown completion becomes a rejection (the handler-threw
case of a reaction), a primitive, a BigInt, a Date, an array, a set or an error fulfils with
itself, a record fulfils unless its `then` is callable, and a heap reference (whose `then` only the
heap form can read) or a host handle is the named refusal. -/
def promiseResolveVDef : DefDecl :=
  def1 vTy vTy fun a =>
    let t := call1 "js.lib.tag" a
    valueCase a
      [ (9, 1, fun fs => conB valueId 12 [(fst fs)]),
        (11, 1, fun _ => a),
        (12, 1, fun _ => a),
        (6, 1, fun fs =>
          letB (call2 "js.lib.recGet" (fst fs) (strLit "then")) fun th =>
            iteB (call1 "js.lib.isCallableV" th) (failB vTy "js.refused.promise-thenable")
              (conB valueId 11 [a])),
        (13, 1, fun _ => failB vTy "js.refused.promise-thenable") ]
      (iteB (bor (ile t (il 4)) (bor (ieq t (il 14)) (ieq t (il 19))))
        (conB valueId 11 [a])
        (iteB (bor (bor (ieq t (il 5)) (ieq t (il 7))) (ieq t (il 8)))
          (conB valueId 11 [a]) (failB vTy "js.refused.promise-resolve-value")))

/-- The identity handler: the pass-through of a missing fulfilment handler in `then`. -/
def promiseIdDef : DefDecl :=
  def1 vTy vTy fun a => a

/-- The re-throwing handler: the pass-through of a missing rejection handler in `then`, whose
thrown completion promise resolution turns back into a rejection with the same reason. -/
def promiseThrowDef : DefDecl :=
  def1 vTy vTy fun a => conB valueId 9 [a]

/-- `p.then(onF, onR)` over values (27.2.5.3): the reaction at registration, its result adopted.
The translation passes `js.lib.promiseId` for a missing fulfilment handler and
`js.lib.promiseThrow` for a missing rejection handler, which is the specification's pass-through. -/
def promiseThenVDef : DefDecl :=
  def3 vTy (.arrow vTy [] vTy) (.arrow vTy [] vTy) vTy fun recv onF onR =>
    valueCase recv
      [ (11, 1, fun fs => call1 "js.lib.promiseResolveV" (appB onF (fst fs))),
        (12, 1, fun fs => call1 "js.lib.promiseResolveV" (appB onR (fst fs))) ]
      (failB vTy "js.refused.promise-receiver")

/-- `p.finally(onF)` over values (27.2.5.6): `onF` runs on either settlement; its throw or
rejection replaces the settlement, its fulfilment (a non-callable handler reaches here as the
identity of `undefined`) passes the original settlement through. -/
def promiseFinallyVDef : DefDecl :=
  def2 vTy (.arrow vTy [] vTy) vTy fun recv onF =>
    let settle (orig : B) : B :=
      letB (appB onF undefB) fun r =>
        letB (call1 "js.lib.promiseResolveV" r) fun res =>
          valueCase res [(11, 1, fun _ => orig)] res
    valueCase recv
      [ (11, 1, fun fs => settle (conB valueId 11 [(fst fs)])),
        (12, 1, fun fs => settle (conB valueId 12 [(fst fs)])) ]
      (failB vTy "js.refused.promise-receiver")

/-- `Promise.all(iterable)` over values (27.2.4.1): each element resolved in iteration order, the
values collected in that order, the first rejection in that order kept. -/
def promiseAllVDef : DefDecl :=
  def1 vTy vTy fun items =>
    letB (call1 "js.lib.iterArr" items) fun elems =>
      valueCase elems [(5, 1, fun fs =>
        arrFoldB vTy vTy (fst fs) (conB valueId 11 [arrVB (arrEmptyB vTy)])
          (lam2 vTy vTy vTy fun acc el =>
            valueCase acc
              [ (11, 1, fun as =>
                  valueCase (fst as) [(5, 1, fun xs =>
                    letB (call1 "js.lib.promiseResolveV" el) fun pr =>
                      valueCase pr
                        [ (11, 1, fun gs => conB valueId 11 [arrVB (arrPushB vTy (fst xs) (fst gs))]),
                          (12, 1, fun _ => pr) ]
                        pr)] (failB vTy "js.refused.promise-all-value")) ]
              acc))] (failB vTy "js.refused.promise-all-value")

/-- PromiseResolve for await and aggregation: a native promise is used directly. -/
private def asPromise (v h : B) : B :=
  refCase v (fun _ => callN "js.heap.promiseResolve" [v, h])
    (resB (call1 "js.lib.promiseResolveV" v) h)

private def register (source : B) (kind : JobKind) (args : List B) (h : B) : B :=
  resCase (pending h) fun dest h' =>
    resB dest (callN "js.heap.promiseSubscribe" [source, reaction kind dest args, h'])

def promiseThenDef : DefDecl :=
  defN [vTy, vTy, vTy, heapTy] resTy (args4 fun source onF onR h => register source .thenDo [onF, onR] h)

def promiseFinallyDef : DefDecl :=
  defN [vTy, vTy, heapTy] resTy (args3 fun source onF h => register source .finallyDo [onF] h)

def promiseSuspendDef : DefDecl :=
  defN [vTy, vTy, heapTy] resTy (args3 fun value continuation h =>
    resCase (asPromise value h) fun pr h' => resB (conB valueId 23 [pr, continuation]) h')

private def registrationHost (name : DefId) (args : List Ty) : DefDecl :=
  JsHost.defE args resTy fun xs => callN name xs

/-- Convert the completion of a reaction into a resolving-function call. -/
private def complete (dest v h : B) : B :=
  callN "js.heap.promiseSettle" [dest, call1 "js.lib.isThrown" v, call1 "js.lib.thrownVal" v, h]

/-- Each activation owns a single result promise. Reaching a second await registers
a new continuation on the same capability. Only an actual return adopts its value. -/
private def finishStep (dest v h : B) : B :=
  valueCase v [(23, 2, fun fs =>
    resB dest (callN "js.heap.promiseSubscribe" [fld fs 0, reaction .resume dest [fld fs 1], h]))]
    (resCase (complete dest v h) fun _ h' => resB dest h')

def promiseFinishAsyncDef : DefDecl :=
  defN [vTy, heapTy] resTy (args2 fun v h =>
    resCase (pending h) fun dest h' => finishStep dest v h')

private def callable (f h : B) : B :=
  bor (JsHost.isHostB f) (refCase f (fun id => ieq (classOf (objAt id h)) (il 2)) bFalse)

private def applyHandler (host : Bool) (fn args h : B) : B :=
  if host then callN "js.host.applyH" [fn, undefB, args, h]
  else callN "js.heap.invoke" [fn, undefB, args, h]

private def rejected (outcome : B) : B := valueCase outcome [(12, 1, fun _ => bTrue)] bFalse

/-- Each input of Promise.all has a single reaction and a fixed output index. A rejection
settles the aggregate immediately, even while an earlier input remains pending. -/
def allElementDef : DefDecl :=
  defN [vTy, vTy, .int, vTy, heapTy] resTy (args5 fun dest storage index outcome h =>
    letB (call1 "js.lib.awaitV" outcome) fun v =>
      iteB (rejected outcome) (complete dest v h)
        (refCase storage (fun id =>
          letB (isub (integer (raw id 0 h)) (il 1)) fun remaining =>
            letB (arrVB (primB (.arrSet vTy) [arrData (raw id 1 h), index, v])) fun ordered =>
              letB (putRaw id 1 ordered (putRaw id 0 (number remaining) h)) fun h' =>
                iteB (ieq remaining (il 0)) (complete dest ordered h') (resB undefB h'))
          (failB resTy "js.refused.promise-all-state")))

def promiseAllGoDef : DefDecl :=
  defN [vTy, .int, .int, vTy, vTy, heapTy] resTy (args6 fun items i len dest storage h =>
    iteB (ile len i) (resB dest h)
      (letB (call3 "js.heap.iterAt" items (fofIntB i) h) fun el =>
        resCase (asPromise el h) fun pr h' =>
          callN "js.heap.promiseAllGo" [items, iadd i (il 1), len, dest, storage,
            callN "js.heap.promiseSubscribe" [pr, reaction .allElement dest [storage, number i], h']]))

def promiseAllDef : DefDecl :=
  defN [vTy, heapTy] resTy (args2 fun items h =>
    resCase (pending h) fun dest h' =>
      letB (ftoIntB (call2 "js.heap.iterLen" items h')) fun len =>
        iteB (ieq len (il 0))
          (resB dest (callN "js.heap.promisePublish" [dest, conB valueId 11 [emptyList], h']))
          (resCase (allocInternal allClass [number len, arrVB (primB (.arrMake vTy) [len, undefB])] h')
            fun storage h'' => callN "js.heap.promiseAllGo" [items, il 0, len, dest, storage, h'']))

/-- Run one reaction job. A finally handler registers a preservation reaction on its result;
the derived promise adopts that intermediate promise, exactly as the built-in then-finally does. -/
def runJobDef (host : Bool) : DefDecl :=
  (if host then JsHost.defE else defN) [vTy, vTy, heapTy] resTy (args3 fun job outcome h =>
    letB (arrData job) fun r =>
    letB (integer (element r 0)) fun kind =>
    letB (element r 1) fun dest =>
      let on (k : JobKind) (body next : B) := iteB (ieq kind (il (kindNum k))) body next
      let first := element r 2
      let second := element r 3
      let passthrough := complete dest (call1 "js.lib.awaitV" outcome) h
      on .adopt (resB undefB (callN "js.heap.promiseSubscribe" [outcome, reaction .forward dest, h])) <|
      on .forward (resB undefB (callN "js.heap.promisePublish" [dest, outcome, h])) <|
      on .allElement (callN "js.heap.promiseAllElement" [dest, first, integer second, outcome, h]) <|
      on .preserve (complete dest (call1 "js.lib.awaitV" (iteB (rejected outcome) outcome first)) h) <|
      on .resume
        (let kcall (f : B) := resCase (appB (appB f (call1 "js.lib.awaitV" outcome)) h) fun v h' => finishStep dest v h'
         valueCase first [(21, 1, fun fs => kcall (fst fs)),
           (22, 1, fun fs => if host then kcall (fst fs) else failB resTy "js.refused.host-function-in-exact-call")]
           (failB resTy "js.refused.promise-continuation")) <|
      on .finallyDo
        (iteB (callable first h)
          (resCase (applyHandler host first emptyList h) fun v h' =>
            iteB (call1 "js.lib.isThrown" v) (complete dest v h')
              (resCase (asPromise v h') fun pr h'' =>
                resCase (register pr .preserve [outcome] h'') fun intermediate h''' => complete dest intermediate h'''))
          passthrough) <|
      on .thenDo
        (letB (iteB (rejected outcome) second first) fun fn =>
          iteB (callable fn h)
            (resCase (applyHandler host fn (fields [call1 "js.lib.thrownVal" (call1 "js.lib.awaitV" outcome)]) h)
              fun v h' => complete dest v h')
            passthrough)
        (failB resTy "js.refused.promise-job"))

/-- Advance the head before invoking a job. A job added during invocation is therefore queued
after all jobs already present, including await continuations of other async functions. -/
def drainDef (host : Bool) : DefDecl :=
  (if host then JsHost.defE else defN) [.int, heapTy] heapTy (args2 fun id h =>
    letB (integer (raw id 0 h)) fun head =>
    letB (arrData (raw id 1 h)) fun jobs =>
    letB (arrLenB vTy jobs) fun len =>
      iteB (ile len head) h
        (letB (iadd head (il 1)) fun next =>
          letB (iteB (ieq next len) (putRaw id 1 emptyList (putRaw id 0 (number (il 0)) h))
                  (putRaw id 0 (number next) h)) fun h' =>
            letB (arrData (arrGetB vTy jobs head)) fun pair =>
              resCase (callN (if host then "js.host.promiseRunJob" else "js.heap.promiseRunJob")
                  [element pair 0, element pair 1, h']) fun _ h'' =>
                callN (if host then "js.host.promiseDrain" else "js.heap.promiseDrain") [id, h'']))

private def drainQueue (host : Bool) (h : B) : B :=
  letB (call2 "js.heap.promiseQueueId" (il 0) h) fun id =>
    iteB (ilt id (il 0)) h (callN (if host then "js.host.promiseDrain" else "js.heap.promiseDrain") [id, h])

def promiseAwaitDef : DefDecl :=
  defN [vTy, heapTy] resTy (args2 fun value h0 =>
    letB (drainQueue false h0) fun h =>
    letB (call2 "js.heap.promiseView" value h) fun v =>
      iteB (isPromiseRef v h) (failB resTy "js.refused.promise-pending") (resB (call1 "js.lib.awaitV" v) h))

def promiseAwaitHostDef : DefDecl :=
  JsHost.defE [vTy, heapTy] resTy (args2 fun value h0 =>
    letB (drainQueue true h0) fun h =>
    letB (call2 "js.heap.promiseView" value h) fun v =>
      iteB (isPromiseRef v h)
        (valueCase (JsHost.performB (JsHost.reqB "promiseWait" []))
          [(20, 2, fun fs =>
            resCase (callN "js.heap.invokeH" [fld fs 0, undefB, arrVB (fld fs 1), h]) fun r h' =>
              letB (iteB (JsHost.thrownB r) (JsHost.reqB "thrown" [JsHost.sendB (call1 "js.lib.thrownVal" r) h'])
                     (JsHost.reqB "ret" [JsHost.sendB r h'])) fun report =>
                letB (JsHost.performB report) fun ack =>
                  valueCase ack [(0, 0, fun _ => callN "js.host.promiseAwait" [value, h'])]
                    (failB resTy "js.refused.promise-event-ack"))]
          (failB resTy "js.refused.promise-event"))
        (resB (call1 "js.lib.awaitV" v) h))

/-- The library definitions of this module, by identifier. -/
def defs : List (DefId × DefDecl) :=
  [ ("js.heap.promiseSettle", settleDef), ("js.heap.promiseNew", promiseNewDef),
    ("js.heap.promiseQueueId", queueIdDef), ("js.heap.promiseEnqueue", enqueueDef),
    ("js.heap.promiseSubscribe", subscribeDef), ("js.heap.promisePublish", publishDef),
    ("js.heap.promiseView", promiseViewDef), ("js.heap.promiseSuspend", promiseSuspendDef),
    ("js.heap.promiseSuspend.host", registrationHost "js.heap.promiseSuspend" [vTy, vTy, heapTy]),
    ("js.heap.promiseThen.host", registrationHost "js.heap.promiseThen" [vTy, vTy, vTy, heapTy]),
    ("js.heap.promiseFinally.host", registrationHost "js.heap.promiseFinally" [vTy, vTy, heapTy]),
    ("js.heap.promiseRunJob", runJobDef false), ("js.host.promiseRunJob", runJobDef true),
    ("js.heap.promiseDrain", drainDef false), ("js.host.promiseDrain", drainDef true),
    ("js.heap.promiseAllElement", allElementDef),
    ("js.heap.promiseAwait", promiseAwaitDef), ("js.host.promiseAwait", promiseAwaitHostDef),
    ("js.heap.promiseFinishAsync", promiseFinishAsyncDef),
    ("js.lib.isCallableV", isCallableVDef), ("js.lib.promiseResolveV", promiseResolveVDef),
    ("js.lib.promiseId", promiseIdDef), ("js.lib.promiseThrow", promiseThrowDef),
    ("js.lib.promiseThenV", promiseThenVDef), ("js.lib.promiseFinallyV", promiseFinallyVDef),
    ("js.lib.promiseAllV", promiseAllVDef),
    ("js.heap.promiseThen", promiseThenDef), ("js.heap.promiseFinally", promiseFinallyDef),
    ("js.heap.promiseAll", promiseAllDef), ("js.heap.promiseAllGo", promiseAllGoDef) ]

end TypeScriptPlugin.JsPromise
