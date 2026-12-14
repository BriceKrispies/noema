import TypeScriptPlugin.JsHeap
/-!
# JavaScript promises as settled values (WG-6976)

A promise in the model is a settled `js.Value`: `prom v` (constructor 11, fulfilled) or `rej v`
(constructor 12, rejected), the same values `js.lib.awaitV`, `js.lib.finishAsync` and
`js.heap.promiseResolve` already use. There is no pending promise: an async function runs its body
(the sequential `await` of the adopted design, D17) and answers a settled promise, and a host
promise is answered as a settled value. The operations below are the ECMA-262 reaction algorithms
(27.2.5.3 `Promise.prototype.then`, 27.2.5.4 `catch`, 27.2.5.6 `finally`, 27.2.4.1 `Promise.all`)
read over settled promises:

* `Promise.prototype.then(onF, onR)`: the reaction runs at registration, which for a settled
  promise is the order the specification enqueues its reactions (registration order). A fulfilled
  promise with a callable `onF` calls it with the value; a non-callable `onF` passes the value
  through. A rejected promise is the mirror image with `onR` (a non-callable `onR` re-rejects). A
  thrown completion from the handler rejects the derived promise with the thrown value; any other
  result is adopted through promise resolution (`js.heap.promiseResolve` with the heap,
  `js.lib.promiseResolveV` without it).
* `Promise.prototype.finally(onF)`: `onF` is called with no arguments on either settlement; a
  throw or a rejected adoption replaces the settlement, a fulfilled adoption (or a non-callable
  `onF`) passes the original settlement through.
* `Promise.all(iterable)`: the elements are resolved in iteration order, the fulfilled values are
  collected in iteration order, and the first rejection in iteration order (the order settled
  reactions are enqueued) rejects the result.

Bound, by name, never approximated (`plugins/typescript/FORMAT.md` records the same bounds): a
receiver that is not a settled promise value is `js.refused.promise-receiver`; a heap reference
(a thenable of the program), whose adoption would be a promise job, is
`js.refused.promise-thenable`, exactly as `Promise.resolve` already refuses it. The reaction runs
when `then` is called, not as a microtask after the synchronous turn: that is the sequential model
the translation already uses for `await`, and its exact domain excludes every program in which
synchronous code between a `.then()` registration and the `await` (or other observation) of its
derived promise has an observable side effect that would order against the handler — for example a
handler that pushes to an array or increments a captured variable while intervening synchronous code
also writes that array or variable, or reads it before the handler's write would have run in Node.
In such a program the model's order differs from Node's; the fixtures pin the cases outside that
shape. `Promise.all` keeps the first rejection in iteration order, which is the specification's
time-order rule specialised to settled promises (every element is already settled, so reactions
enqueue in iteration order); pending promises, thenables and `new Promise` settlement are refused
by name, so no temporal race is approximated.

Two forms, as everywhere in the plugin: a value form over `js.Value` for a function that does not
thread the heap (the handler is a kernel function, as `js.lib.arrMap1` takes it), and a heap form
answering a `js.Res` for a function that does (the handler is a function value of the program,
called through `js.heap.invoke`; the host-lifted copies `js.heap.promiseThen.host` and
`js.heap.promiseFinally.host` are made by `JsHost.liftHost`, as for `map` and its kin).
-/
namespace TypeScriptPlugin.JsPromise

open Noema TypeScriptPlugin.JsLib TypeScriptPlugin.JsBuild TypeScriptPlugin.JsLibStd TypeScriptPlugin.JsHeap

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

/-- The arguments array of a one-argument handler call. -/
def pack1 (a : B) : B := arrVB (arrPushB vTy (arrEmptyB vTy) a)

/-- The reaction of `then` on a settled receiver with handler `h` for its settlement, through the
invoker: a thrown completion rejects, any other result is adopted by `js.heap.promiseResolve`. -/
def reactB (hnd h : B) (v : B) : B :=
  resCase (callN "js.heap.invoke" [hnd, undefB, pack1 v, h]) fun r h2 =>
    iteB (call1 "js.lib.isThrown" r)
      (resB (conB valueId 12 [call1 "js.lib.thrownVal" r]) h2)
      (callN "js.heap.promiseResolve" [r, h2])

/-- The refusal a non-promise receiver gets in the heap form: a reference is a thenable, anything
else is not a promise at all. -/
def badRecvB : B :=
  failB resTy "js.refused.promise-receiver"

/-- `p.then(onF, onR)` with the heap: a non-callable handler (anything that is neither a function
reference nor a host handle) is the specification's pass-through. -/
def promiseThenDef : DefDecl :=
  defN [vTy, vTy, vTy, heapTy] resTy (args4 fun recv onF onR h =>
    valueCase recv
      [ (11, 1, fun fs => iteB (call1 "js.lib.isCallableV" onF) (reactB onF h (fst fs)) (resB recv h)),
        (12, 1, fun fs => iteB (call1 "js.lib.isCallableV" onR) (reactB onR h (fst fs)) (resB recv h)) ]
      (refCase recv (fun _ => failB resTy "js.refused.promise-thenable") badRecvB))

/-- `p.finally(onF)` with the heap (27.2.5.6), as `promiseFinallyV` over values. -/
def promiseFinallyDef : DefDecl :=
  defN [vTy, vTy, heapTy] resTy (args3 fun recv onF h =>
    let fin : B :=
      resCase (callN "js.heap.invoke" [onF, undefB, arrVB (arrEmptyB vTy), h]) fun r h2 =>
        iteB (call1 "js.lib.isThrown" r)
          (resB (conB valueId 12 [call1 "js.lib.thrownVal" r]) h2)
          (resCase (callN "js.heap.promiseResolve" [r, h2]) fun pr h3 =>
            valueCase pr [(11, 1, fun _ => resB recv h3)] (resB pr h3))
    valueCase recv
      [ (11, 1, fun _ => iteB (call1 "js.lib.isCallableV" onF) fin (resB recv h)),
        (12, 1, fun _ => iteB (call1 "js.lib.isCallableV" onF) fin (resB recv h)) ]
      (refCase recv (fun _ => failB resTy "js.refused.promise-thenable") badRecvB))

/-- The step of the heap `Promise.all` loop: element `i` resolved, its value appended in order or
its rejection kept (the first rejection in iteration order, thereafter kept). -/
def promiseAllGoDef : DefDecl :=
  defN [vTy, .int, vTy, heapTy] resTy (args4 fun items i st h =>
    letB (ftoIntB (call2 "js.heap.iterLen" items h)) fun len =>
      iteB (ile len i) (resB st h)
        (letB (call3 "js.heap.iterAt" items (fofIntB i) h) fun el =>
          resCase (callN "js.heap.promiseResolve" [el, h]) fun pr h2 =>
            letB (valueCase st
                    [ (11, 1, fun fs =>
                        valueCase (fst fs) [(5, 1, fun xs =>
                          valueCase pr
                            [ (11, 1, fun gs => conB valueId 11 [arrVB (arrPushB vTy (fst xs) (fst gs))]),
                              (12, 1, fun _ => pr) ]
                            pr)] (failB vTy "js.refused.promise-all-value")) ]
                    st) fun st2 =>
              callN "js.heap.promiseAllGo" [items, iadd i (il 1), st2, h2]))

/-- `Promise.all(iterable)` with the heap (27.2.4.1): the elements resolved in iteration order. -/
def promiseAllDef : DefDecl :=
  defN [vTy, heapTy] resTy (args2 fun items h =>
    callN "js.heap.promiseAllGo" [items, il 0, conB valueId 11 [arrVB (arrEmptyB vTy)], h])

/-- The library definitions of this module, by identifier. -/
def defs : List (DefId × DefDecl) :=
  [ ("js.lib.isCallableV", isCallableVDef), ("js.lib.promiseResolveV", promiseResolveVDef),
    ("js.lib.promiseId", promiseIdDef), ("js.lib.promiseThrow", promiseThrowDef),
    ("js.lib.promiseThenV", promiseThenVDef), ("js.lib.promiseFinallyV", promiseFinallyVDef),
    ("js.lib.promiseAllV", promiseAllVDef),
    ("js.heap.promiseThen", promiseThenDef), ("js.heap.promiseFinally", promiseFinallyDef),
    ("js.heap.promiseAll", promiseAllDef), ("js.heap.promiseAllGo", promiseAllGoDef) ]

end TypeScriptPlugin.JsPromise
