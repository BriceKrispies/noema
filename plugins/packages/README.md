# Semantic packages

A language adapter identifies a call and the exact code it binds to. A package
supplies a native Noema function for a specified observation of that call. The
same machine runs definitions from any package. The language adapter and the
kernel do not import library models.

## Run the C# adapter

Build `noemacsharp`, `noemalang`, `noemapackages`, `noemaquery`, `noemasyntax`,
`noemasandboxdemo` and `noemacli` with Lake. Use the staged Windows SDK, pinned
offline feed and syntax exporter described in the [C# format](../csharp/FORMAT.md).
Run these commands from the repository root with a fresh output directory.

```powershell
python -I plugins/csharp/scripts/package_bindings.py --out out/consumer --package packages/newtonsoft-json --package packages/dapper --package packages/aspnet
.lake/build/bin/noema-query.exe --db out/consumer/store.db effects 'csharp-roslyn:Quarry.Service:M:Quarry.Service.Reports.UtilizationReport.RunAsync(System.String,Microsoft.AspNetCore.Http.IQueryCollection)'
```

The adapter sends only the reconstructed C# bytes to the build. It commits
compiler-derived facts and package obligations to the same query store. The
effects query follows calls. It shows bound assembly hashes, model keys, declared
effects and unresolved conditions. The package layer reports an unmatched site
even when a separate built-in interpreter can handle it. A contract never changes
the language translator's refusal count.

`contracts.json` contains the dependency graph, use sites and proposals grouped
by reference image, declaration and refusal reason. `package_sources.discover`
takes snapshot bytes, virtual project roots and optional mappings from
`(NuGet ID, exact version)` to a project path. It follows literal project and
analyzer references and includes build settings and additional files. A mapped
candidate takes priority over a package. It stays pending until compiler and
source evidence establish its implementation. Unsupported project conditions
and incomplete graphs fail closed. Discovery does not execute MSBuild.

## Author a package

Copy the structure of [the status package](../../packages/aspnet). A package
has two inputs, `package.json` and `model.noema`. The manifest names the
language, namespace, entry, exact dependency, compiler and runtime binding,
call shape, domain, assumptions and effects. Obtain hashes and documentation
IDs from a trusted compiler capture. In the C# adapter a NuGet package must
have the same name as its assembly. Both its archive and the runtime DLL are
pinned. Framework bindings distinguish the reference assembly from the runtime
image. Ambiguous matches, mismatched hashes, changed result types and missing
guards cannot select a model.

The model can declare namespaced types, definitions and notes. Installation
checks the entry, commits through `noema-lang`, checks reachable holes and
round-trips the stored program through the native printer. Each installation
has its own database, canonical print and lock in `installed/`. Use
`semantic.reopen(lock_path, expected_key)` with the key pinned by the consumer.
A changed snapshot or descriptor invalidates that key. The package contains
no executable host adapter and cannot declare its own evidence level.

An entry takes one monomorphic input and returns a string without host effects.
Use integers, booleans, strings, null for unit, arrays, or a constructor array
whose first element is its zero-based tag. The remaining elements are its
fields. The wire is checked against the stored types. For example, the status
package accepts this batch in `noema-packages eval DATABASE CALLS.json`.

```json
[["a", "aspnet.status", 404], ["b", "aspnet.status", 503]]
```

The output names the snapshot and gives an ID, result and machine step count
for each input. These are model predictions. A failed operation, invalid input,
request for host authority or exhausted fuel aborts the batch.

## Compare with the real dependency

```powershell
python -I scripts/check-semantic-packages.py --out out/checked-consumer
.lake/build/bin/noema-query.exe --db out/checked-consumer/store.db report semantic-packages
.lake/build/bin/noema-query.exe --db out/checked-consumer/edited/store.db report semantic-packages
```

The verifier stages its independently maintained [oracle](tests/PackageOracle.cs)
only in the isolated test build. It runs the actual dependencies in the
AppContainer. Adding a contract needs no change to the compiler adapter. Testing
a new kind of observation requires a trusted oracle and a matching input codec.
The package author cannot supply executable test code through the manifest.

* Newtonsoft.Json serializes ordered report records using the real settings
  and property attributes. The native model escapes Unicode strings and
  preserves order, nulls and signed integers.
* Dapper materializes rows from a real in-memory SQLite query with permuted
  aliases. The comparison starts at the row boundary. It cannot establish
  the meaning of arbitrary SQL or database state.
* ASP.NET exposes the numeric status on the result object. The verifier
  enumerates every integer from 100 through 599. It does not execute middleware
  or transmit an HTTP response.

The check changes one compiler-selected property attribute, rebuilds from the
edited syntax store, compares the outputs and applies the inverse using the new
compiler span. It requires every original source byte back. The two stores
retain separate evidence. The verifier also generates competing native models
from one example, compares them with held-out observations and saves the
smallest failing input in that batch. Proposals are never installed into the
consumer automatically.

`semantics.json` records evidence for the exact model, use, source graph,
toolchain, configuration, runtime, adapter and observations. A sampled match
is differential. An integer interval is bounded only after every distinct input
in it agrees. Neither confers proof. Unobserved pairs have at most contract
support and a changed context invalidates the comparison. Reports are for
inspection. No report is accepted as an authority for a new build. Passing
`--replay` rechecks saved observations without issuing fresh evidence.
