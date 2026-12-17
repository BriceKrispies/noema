# Comparing behavior across stored revisions

A semantic diff asks whether the same call under the same simulated environment
produced a different outcome or a different sequence of external requests.
A match applies to that case only. It gives no guarantee for other inputs, tapes
or hosts.

## Native definitions

For a definition `mail.notify` taking an integer and performing a Boolean-returning
operation, put the following in `calls.json`.

```json
[
  {"id":"allowed","args":[7],"answers":[true,true]},
  {"id":"denied","args":[7],"answers":[false]},
  {"id":"first-request","args":[7]}
]
```

```sh
noema-query --db app.db semantic-diff mail.notify --base 12 --head 17 --cases calls.json > diff.json
noema-query --db app.db semantic-diff mail.notify --base 12 --head 17 --verify diff.json
jq '.cases[] | select(.hiddenChange) | {id, firstEffectDifference, before, after}' diff.json
```

Both revision numbers and branch names resolve inside one store. Both snapshots
must check, and the fully qualified definition must exist in each. The report
pins both revision numbers and snapshot digests. Verification reruns the embedded
inputs and compares the whole report. Supply the original revision numbers when
a branch has moved. Replay checks consistency, not authorship or the completeness
of the chosen cases.

Each unique case ID selects a positional argument list and an optional ordered
answer tape. JSON integers, strings, booleans and null denote Int, Str, Bool
and Unit. The native API's typed value format also accepts arrays, constructors,
bytes and numeric bit patterns. For example, `{"array":[{"f64bits":0}]}`
contains a positive zero. Use a monomorphic wrapper for generic definitions.
An incompatible argument invalidates the batch. A missing or ill-typed reply
stops that execution at the request. Extra answers are ignored.

No live operation is performed. Each side uses the reference machine, the
selected snapshot's dependencies, and the same step budget across all request
resumptions. The default is 200000 steps per side per case. Override it with
`--fuel N`. Step counts are diagnostic and do not determine equality.

## Reading a case

* `resultChanged` compares typed values or failure messages. A failure and a
  successful return differ. A closure anywhere in a value is opaque.
* `effectsChanged` compares external requests in order, including duplicates,
  operation signatures, typed arguments and the reached constructor names in
  payloads and consumed answers. The first proven difference has a zero-based
  `firstEffectDifference`. An extra request can be proven when the shorter
  trace has ended. A request is visible even when no answer is available.
* `hiddenChange` means equal known outcomes with different observed effects.
  For example, two runs can return the same receipt while only one requests a
  second send. This also catches different requests before the same failure.
* A known difference yields `changed`. Two fully observed equal runs yield
  `matched`. Otherwise the case is `inconclusive`. An unknown comparison is
  JSON null. Fuel exhaustion, holes, refusals and unexecuted foreign calls
  cannot establish equality. A proven difference survives an incomplete run.

Only operations visible outside the program contribute to the trace. Internal
work, locally handled operations and unused declarations can change without
changing an observation.

## Stored TypeScript projects

```sh
noema-ts project runtime --db web.db --repo web --base 12 semantic-diff --head 17 --cases plugins/typescript/agreement/web.cases.tsv
```

Use the project's existing agreement case TSV. Every case must resolve in both
checked runtimes. The query needs neither the source tree nor a compiler. It
replays module initialization, the entry point, host answers and the microtask
checkpoint using the same observer as `runtime observe`. The comparison uses
the agreement completion and the ordered host log before joining messages for
display. JavaScript exceptions are observable completions. Missing host answers,
refusals, opaque callback identities and unknown renderings cannot certify a match.

This scope excludes heap mutations invisible to the agreement protocol, host
implementation details and the behavior of callbacks that were never invoked.
Use cases that read back the state of interest or supply the relevant callback
events. The query does not infer equivalence of two arbitrary programs.
