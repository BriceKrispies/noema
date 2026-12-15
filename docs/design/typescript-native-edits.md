# Editing TypeScript through native Noema definitions

WG-7065 · Proposed TypeScript plugin contract

Given a checked project revision and an edited Noema definition, either commit a
new revision that reproduces the requested definition and the precise source
change, or explain why the edit has no checked inverse. Keep the original
revision. Use the [exact writer](writers-exact.md#6-edits) and the three layers
in [VISION](../VISION.md). No TypeScript rules enter the kernel.

## A change someone can inspect

In Quarry's `src/widgets/load.ts`, change the selection policy so that a listed
widget also resolves to the default. Keep the membership check. In the native
view of the function, change just the result of its second guard.

```diff
 'js.def:src/widgets/load.ts:resolveWidgetName'(X1, X3, X5) :=
     (   app(ref(js.lib.seq), X1, con(js.Value, [], null, [])) -> X5
-    ;   app(ref(js.lib.includesV), X3, X1) -> X1
+    ;   app(ref(js.lib.includesV), X3, X1) -> X5
     ;   X5 ).
```

The full input includes the original signature. In this view `X1` binds
`name`, `X3` binds `available`, and `X5` binds `defaultName`. The writer must
produce exactly this diff in a disposable checkout.

```diff
-  return available.includes(name) ? name : defaultName;
+  return available.includes(name) ? defaultName : defaultName;
```

Do not simplify the conditional. A membership test can have observable behavior.
With available names `["laser-panel"]` and default `"basic-card"`, the result
for `"laser-panel"` changes from `"laser-panel"` to `"basic-card"`. A missing
name and null still yield `"basic-card"`. Inspect callers too. `loadWidget`
can now warn and import a different module. The three examples say nothing
about its host effects.

### Reproducible acceptance target

Use the [Quarry cases](../../plugins/typescript/agreement/web.cases.tsv)
and their recorded baseline. The only allowed changed results for this edit
are below. All other results must be preserved.

| Case | Before | After |
|---|---|---|
| `w0124` | laser-panel | basic-card |
| `w0126` | laser-panel | heavy-gauge |
| `w0127` | heavy-gauge | basic-card |
| `w0145` | a | d |

The design experiment prepared the two sides independently. On one side,
load the original native runtime, then elaborate and commit the edited
equation with its signature in a scratch store. The existing environment
resolves the named `null` constructor of `js.Value`. On the other, apply
the explicit TypeScript diff above to a disposable writer checkout and run
the compiler export, census and agreement harness. Compare canonical runtime
objects after excluding identical store defaults. All 802 objects matched,
and the retranslated program agreed with fresh Node on all 1,529 cases.
This tests the endpoints. The inverse must derive the shown source change
from the native request without being given the TypeScript diff.

## What enters and leaves the edit

The plugin exposes three operations. These are proposed API contracts.

| Operation | Input | Result |
|---|---|---|
| Read | Project, revision, definition ID | One editable Noema definition, base identity and eligible return reads with their bindings |
| Preview | Base identity, replacement definition, declared behavior change and case set | Checked difference in meaning, exact writer diff, affected callers, agreement evidence and a receipt |
| Apply | Same inputs and the expected preview receipt | One new project revision or a refusal. A structurally unchanged definition returns the existing revision |

Base identity includes store and branch, revision and snapshot, project, target
ID and old content ID. Bind the receipt to those inputs, canonical old and new
objects, toolchain and rule versions, exact project inputs, candidate, cases
and outcomes. Recompute and compare on apply. Receipts select work, they grant
no authority. Use canonical equality on hash hits. Reopening the same text
in a different store requires a new read.

Use one authoritative project snapshot. Its writer inputs and query objects
are persisted together. Materialize a separate, reproducible native
`Snapshot` for that revision using the same library, effects and module
environment as execution. This keeps identical `js.def` names in different
projects separate. Cache only by the complete derivation, including dependencies.
A definition content ID alone misses changes behind a reference. Discarding
the cache must lose no edits. The public edit API commits to the project. It adds no kernel object kinds
and accepts no source patch.

Use `Noema.Lang` to print, parse and elaborate against that frozen environment.
Require exactly one definition, its unchanged signature and one equation, or
the single canonical object. Reject extra declarations, directives, derived
objects, duplicate keys, holes and unresolved references before building maps.
Ignore only the elaborator's own binder-display `#names` note when comparing
the definition. Reject any note supplied by the caller.
Check identity, type, effects and arity. Compare elaborated objects. Renaming
printed binders consistently is a no-op. A stale base fails even on this path.

## How a native occurrence reaches the writer

### Build one checked program

Today [project observation](../../plugins/typescript/project/project.cjs)
stages a second compiler export. The [project compiler](../../plugins/typescript/project/compiler.cjs)
uses a virtual file system while [the exporter](../../plugins/typescript/export/tsexport.cjs)
can consult the ambient file system. For edits, drive both from one pinned
TypeScript Program over the writer's immutable files and declared libraries.
Record compiler and library identities, effective options, normalized roots,
resolved modules, diagnostics, coverage and file identities. Check these again
on fresh ingestion. Refuse missing units, path aliases that collide, external
inputs outside that set, compiler errors, unchecked target code and diagnostic
suppressions in the target. Never re-read mutable source after checking it.

### Extend the existing translation links

[JsCensus.upOf](../../plugins/typescript/TypeScriptPlugin/JsCensus.lean) links
constructs to definitions or refusals. Keep that link. During
[JsTranslate.translateFnBody](../../plugins/typescript/TypeScriptPlugin/JsTranslate.lean),
record each eligible read when its symbol resolves in the translation
environment. Carry the origin alongside the expression as parents are built,
prefixing the final child path and tracking binder changes. Discard origins
from unsuccessful translation attempts. Mark generated, erased, copied or
merged occurrences explicitly. Require a unique inverse in both directions.
Rebuild the index from the base before trusting an entry.

| Layer | Identity within the checked revision |
|---|---|
| Native | Project, definition, path of expression children, binder path and rule |
| TypeScript | File, declaration and expression child paths, resolved parameter declaration and flow type at the read |
| Writer | File, concrete terminal path, token kind, spelling form and trivia ownership |

For Quarry, descend through three function bodies, the outer conditional's
else arm and the inner conditional's then arm. The kernel change is
`var(4)` to `var(0)`. Each function binds its argument and self. Derive the
indices from the environment. The other two `var(4)` reads remain unchanged.
No matching by printed name, source fragment, compiler symbol number or
subtree hash.

The checker traverses semantic children. [The concrete tree](../../plugins/typescript/project/syntax.cjs)
also includes punctuation and syntax lists. Join them using a unique identifier
token over the same file and half-open UTF-16 span excluding leading trivia,
then retain both paths. Establish the byte mapping against the writer output,
including BOM, CRLF and surrogate pairs. Reject a split code point or an
unexplained offset. Recompute positions after writing.

### Invert one result read

Accept a single differing variable leaf in the result of an explicit return,
optionally reached through conditional result arms. Its native path below
the function bodies may cross only conditional result edges. Require a
top-level synchronous function with explicit return type, no heap or host
effect, and simple, unmodified parameters. Both binders must be parameters
of that function. Exclude hidden slots, default or rest parameters, captures,
aliases, writes, shorthand, guards, call arguments and receivers.

Start with primitive string results under strict null checking. Require the
checker to give the old read and the replacement read in the candidate the
same concrete string type at this use site. Compare declaration bindings,
function signatures and exports independently. In Quarry, the earlier null
guard narrows `name` from `string | null` to `string`. A declaration-only
test would rule out this edit. Refuse shadowing, assertions used to make the
read fit, `any`, unknown types and unverified narrowing.

Change the resolved read in the checked dialect. Project its new spelling
from the parameter declaration onto the same identifier terminal. Preserve
the read's leading trivia and every other fact. Initially accept plain word
terminals only. Keep escaped spellings elsewhere. Print every file through
[ProjectSource](../../plugins/typescript/TypeScriptPlugin/ProjectSource.lean).
Compare the unchanged prefix and suffix outside the old and new token
boundaries, every other file, configuration, paths and modes exactly. Do not
copy saved source or feed a source search into `replace-expression`.

## Conditions for committing

Let **requested** be the frozen native program with just the parsed definition
replaced. Construct it before lowering. Let **candidate** be the project
re-ingested from the writer output in isolation.

* **Source and checker.** Compare the candidate to the planned concrete tree,
  including facts. Require exactly the intended read to resolve to the new
  parameter. Match other bindings by declaration paths across fresh compiler
  runs. Regenerate positions, query objects and links. Reprint, re-ingest and
  compare the resulting project objects exactly. Hold the compiler inputs
  fixed except for that one edit. Require clean compilation and identical
  emitted paths and bytes across independent builds of the edited project
  and its restored copy. The intentional output may differ from the base.
* **Native intent.** Require structural equality of the entire retranslated
  program with **requested**, including library references, types and effects.
  Compare the complete construct inventory, unique keys, verdicts and host
  boundary before filtering successes. Refuse missing or refused translations
  and key churn, including a later offset-derived `#stmt` that shifts. Report
  the first differing path. Coinciding outputs cannot waive this check.
* **Behavior.** Freeze case IDs, entry points, arguments, host answers,
  intended changes and unchanged controls before lowering. Run the original
  native program against fresh Node on the original, then **requested**
  against fresh Node on the candidate. Use the pinned sandbox and independent
  fresh state per side. Compare tagged values, throws and ordered host traces.
  Label host replay separately. Require at least one target case with the
  declared difference, controls for the other branches and no undeclared
  differences. Include the project's existing regression cases. Document
  unexercised callers and unknown dynamic dispatch. Bounded agreement applies
  only to the tested inputs and modeled host, never all JavaScript behavior.
* **Evidence integrity.** Validate a one-to-one ordered correspondence between
  cases and results before [JsAgree](../../plugins/typescript/TypeScriptPlugin/JsAgree.lean)
  builds any ID map. Reject duplicate, missing, extra or malformed rows,
  ambiguous host fields, unsupported encodings, missing host replies,
  exhaustion, refusals and failed runs. Distinguish a modeled throw from a
  failed evaluator. For the widget example use plain arrays with the standard
  `includes` method. An effect-free kernel signature does not establish that
  an arbitrary JavaScript receiver has that behavior.
* **Entry point.** For the primary case require a direct, uninstrumented
  named ESM export. Capture the compiler write callback's source-to-output
  mapping, emitted bytes, resolved module and export identity. Verify that
  exact file in a private checkout. A loader error fails the harness. For
  projects with instrumented regression cases, pin the driver, instrumented
  outputs and all extra inputs, including import maps. Keep those results
  separate from the direct target check.

## Publication and failure

Run the base project's existing verification before preparing any operations.
Derive the allowed object set from exact regenerated base and candidate
inventories, including expected kinds. Diff them within the project only.
A prefix match in [ProjectQuery.owned](../../plugins/typescript/TypeScriptPlugin/ProjectQuery.lean)
alone cannot authorize removal. Refuse unexpected objects, changed shared
schemas, cross-project collisions and attempts to change protected propositions.
Keep all guarded base IDs in the protected set. Pass only the validated changes
through the ordinary Noema transaction and its required properties.

The [project shell](../../plugins/typescript/TypeScriptMain.lean) must hold the
exact checked candidate through publication. Read the input once, validate it
against the trusted request and prepare immutable operations in memory. A
success signal followed by reopening a caller-writable envelope would permit
a different, internally consistent edit to be committed. Use the store's
[atomic append](../../NoemaShell/Store.lean) with branch, clock and revision
checks inside the write transaction. A changed head requires a new preview.
Do all acceptance checks, including a clean-store restore of the candidate,
before this point.

Before publication, any failure or cancellation leaves the project at its
original revision with no checkout. Return the failing phase, rule, project,
definition and child path, source span when available and the failed condition.
Use `writer.typescript.lower.unsupported` for an uncovered inverse and
`writer.reingest.mismatch` for structural drift. After publication, report
the committed revision even if readback or checkout fails. Always read that
revision, even if another writer has advanced the head. Checkout is separate,
to a fresh destination. Retain the base for comparison and undo.

Record separate telemetry for base verification, translation with origins,
elaboration, inverse selection, writing, fresh compilation, retranslation,
agreement, restoration and publication. Include counts of changed terminals,
objects, unknowns, cases and refusals with the first failed rule.

## Adversarial acceptance tests

Extend the project edit and agreement harnesses. Each refusal must leave the
base objects intact. Exercise the positive case again after a native text
export and import into an empty store, then reverse it using the new base.
Require the original source and native objects back. Revision history grows.

| Challenge | Required result |
|---|---|
| Repeat the same parameter in the guard, call and both arms. Rename the printed binders. | Only the chosen result token changes. A pure binder rename changes no object. |
| Shadow the replacement parameter in a block, or target an inner function's self slot. | Refuse before writing even if the types and spelling match. |
| Replace the receiver in `a.includes(s)` with `b`, where `b.includes` is overridden. | Refuse the receiver edit even if the modeled arrays give equal results. |
| Place an astral character, BOM, CRLF, comments and escaped identifiers before the read. | Preserve every unaffected byte. Refuse an unsupported edited spelling or ambiguous range. |
| Lengthen a read before a top-level statement keyed by its offset. | Refuse unexplained identity churn. Never drop a missing row from comparison. |
| Provide a second project with the same path and symbol, or an unexpected guarded object under a project prefix. | Leave the other project untouched and refuse any attempt to replace the guarded object. |
| Add a parent directory with ambient types or swap a file after export. | Ignore outside inputs in the sealed host. Reject any mismatch in the supplied inputs. |
| With root directory `.`, export `f` in both `src/x.ts` and `x.ts`. | Run the output identified by the compiler. Never strip `src/` to guess it. |
| Give two cases ID `d`. The first Node result is wrong and the second is correct. | Reject the duplicate before building a map, even if the last value would mask the error. |
| Exchange two valid candidate envelopes after preview, or advance the head before append. | Only the verified operations can commit. Reject a stale base. |
| Advance the head after append, then force checkout to fail. | Report the committed revision and the separate checkout failure. |

## Implementation order

Expose the read-only native view and demonstrate that each eligible read
round-trips through its binder and terminal paths. Then lower the single
result read into an isolated preview. Connect independent compiler and
behavior checks before enabling publication. Only extend the inverse to
another expression form when its evaluation order, binding, source facts
and refusal conditions have equally specific tests. A verified edit in
this subset does not imply that arbitrary native programs can be rendered
as TypeScript.
