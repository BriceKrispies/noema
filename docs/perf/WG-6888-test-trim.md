# WG-6888: test suite trim (scripts/test.sh, 60 s cap)

Starting point: master 7119446d, the measured run at 58.2 s total (two lanes; the total is the longer lane).
Target: at most 45 s total, one concrete-behaviour test per rule, the cheapest test that can really fail.

Measured walls are from the run the task reports. The new walls are estimates and are labelled so; they
come from removing work in proportion to what each check does, not from a timed run. The owner's run of
`scripts/test.sh` is the measurement.

## Lanes

| lane | exes | measured wall | estimated wall after trim |
|---|---|---|---|
| A | cbackend 8.8, gcc 12.1, evidence 14.1, gate 4.0, filemeta 4.4, store 0.8 | 44.2 s | about 42.9 s |
| B | primitive 8.5, target 2.3, container 1.7, tool 4.4, native 6.2, wasm-num-diff 3.1, replay 1.6, startup 12.0, nyn-render 0.3, lang 10.0, rust-target 3.3, host 1.3, docs 3.1 | 57.8 s | about 39.6 s |

Estimated total after the trim: about 43 s (estimate). No lane was moved: lane A is unchanged apart from
evidence and gate, and lane B carries the reductions.

## Removed or shrunk checks, and the test that still covers each rule

### noema-lang-test (lang, 10.0 s, lane B): BLAKE3 official vectors

Shrunk from seven input lengths to six. Removed: length 8193 (nine chunks, all three modes, through the
evaluator).

- The rule (the evaluator computes BLAKE3 as the official vectors say) is still covered at 0, 1, 64, 1024,
  1025 and 2049 bytes in all three modes: the empty input, a partial block, a full block, one full chunk, a
  partial second chunk, and a three-chunk tree.
- The full file of vectors still runs in `noema-blake3-vectors` (heavy check, outside the budget).
- 8193 is the largest length and most of the evaluator's time for this check; the byte total goes from 12356
  to 4156 (measured from the lengths in the vector file).
- The 8193 length still runs in the agreement tests through `StdCorpus.blakeVectorGroups` (every target
  against the reference), so the length is not untested in the suite, only its official-value check.

### noema-startup-test (startup, 12.0 s, lane B): switches and authority grammar

Cases cut from 80 to 54 (26 removed). Each removed case is a duplicate of a kept case in the same rule, or a second
spelling of a rule. Kept case covering the rule in brackets.

Removed (no switches / inside the manifest):
- "no switches: no arguments" (kept: "no switches: full manifest", the empty grant set);
- "no switches: empty manifest" (kept: "no switches: full manifest");
- "read inside any" (kept: "read and write, other arguments kept");
- "write inside any" (kept: "write inside a write manifest");
- "read below the manifest root" (kept: "read at the manifest root", the containment boundary);
- "drive letter case folds" (kept: "backslashes and case", the case folding rule);

Removed (beyond the manifest):
- "read beside the manifest root" (kept: "sibling with the root as a string prefix", the stronger form);
- "read above the manifest root" (kept: "read above (parent)");
- "write switch, read manifest" (kept: "write switch, read-only manifest", the kind mismatch);
- "empty manifest, write" (kept: "empty manifest, read");
- "write switch, scan manifest" (kept: "meta and list beyond the manifest" and "write switch, read-only manifest");
- network: "network wildcard: beyond the manifest", "network loopback by address: beyond the manifest",
  "network IPv6 literal: beyond the manifest", "network upper case host" (kept:
  "network switch: the manifest holds no network capability", one refusal of a network grant with no network
  capability in the manifest).

Removed (malformed switches):
- "write without a value" and "net without a value" (kept: "read without a value", the missing-value rule);
- "dot" (kept: "dotdot");
- "device name with an extension" (kept: "device name");
- "extended prefix" (kept: "device namespace");
- "unknown access switch, all" and "unknown access switch after a good one" (kept: "unknown access switch");
- "net: empty port" (kept: "net: port with a sign", the non-canonical port rule);
- "net: short IPv4" and "net: hexadecimal IPv4" (kept: "net: octal IPv4", the numeric-literal rule);
- "net: underscore" (kept: "net: label starting with a dash", the label rule);

Removed (`main`, compiled-in grants and print-authority):
- compiled-in grant kinds 25, 26, 27, 28, 10, 11, 12 (kept: kinds 24 and 33, one file and one network grant
  kind, the refusal rule is the same for every kind);
- `--print-authority` for "read-only" and "empty" manifests (kept: "full" and "data").

The startup test runs one sandboxed process per case. The new count is 54 cases plus 2 + 2 launches, from
80 cases plus 10 + 4 launches. Estimated wall 6.5 s (estimate, proportional to launches).

### noema-native-test (native, 6.2 s, lane B): four of 17 cases kept

Native cases that repeated a program the C backend corpus (`NoemaTests.AgreementCorpus`, run by
`noema-cbackend-test` on every case) already runs against the reference. Kept: four cases that test
what only the native build path does (generate Lean, build, run under the sandbox with grants).

Kept: "factorial (self recursion)" (the build and run path), "console write with grant", "fs write+read inside
grant", "fs write climbing out of grant (denied)" (the native grant wiring, grant allowed and denied).

Removed, with the test that still covers the rule:
- "fibonacci (recursion through a global)": `k: fibonacci` in `AgreementCorpus`;
- "mutual recursion (even/odd)": `isEven`/`isOdd` in `CBackendCorpus` (mutual tail recursion);
- "ADT list: range, map, fold" and "ADT list value": list ADT cases in `CBackendCorpus` (the `List` type
  and the array fold and map cases);
- "closures capturing variables": `k: closure captures a value` in `AgreementCorpus`;
- "closure as result value": "closure: returned, capturing a closure" in `CBackendCorpus`;
- "strings: append, len, ofInt": `cat` and `ios` in `AgreementCorpus`, text lengths in `AgreementCorpus`;
- "u64 checked overflow fails": `k: failure checked u64` and the checked-overflow failure cases in `CBackendCorpus`;
- "division by zero fails": `k: failure division by zero` in `AgreementCorpus`;
- "explicit fail inside case": `k: failure explicit` and "failure: fail inside a closure" in `AgreementCorpus`/`CBackendCorpus`;
- "console write without grant (denied)": the denial rule (an effect without its grant is refused) is covered
  by "effect: clock denied without grant" in `CBackendCorpus`, the same authority check;
- "fs write outside grant (denied)": "effect: absolute refused" and "effect: dotdot refused" in
  `CBackendCorpus` (writes outside the granted root).

Estimated wall 2.5 s (estimate).

### noema-gate-test (gate, 4.0 s, lane A): C differential

Differential against C reduced from four policies of 1000 commands to two policies of 2000 commands
(the demo policy and one random policy). Each policy is one gcc compile, so this removes two compiles.
The command total (4000) and the bars (3000 total, 100 per decision class) are unchanged. The demo and
object checks are unchanged. Removed rule coverage: the three extra random policies (sloppy schemas, grants
for unknown commands); the rule "the C engine decides exactly as the filter" stays covered by the demo
policy and one random policy.

The owner's run must confirm that every decision class still reaches 100 in the two-policy sample; if one
class falls short, the bar is the thing to look at, not the policy count.

Estimated wall 3.0 s (estimate).

### noema-evidence-test (evidence, 14.1 s, lane A): two fixtures

Removed:
- `neg-sorry-filtered`: the forbidden-token filter refuses `sorry`. The rule (the filter refuses a forbidden
  token) is still covered by `neg-axiom-filtered` (forbidden token `axiom`), and `neg-mismatch-filtered`
  (forbidden-token refusal with the filter on).
- `neg-macro-poison-raw`: `macro_rules` with the filter off, refused as an extra declaration. The rule (the
  trailer refuses an extra declaration when the filter is off) is still covered by `neg-axiom-raw`, the
  same refusal code and the same check.

Estimated wall: about 13.8 s (estimate). The evidence wall is set by the one batched Lean launch (import of
the Noema oleans) and the 6 s timeout fixture, which runs beside it; removing two fixtures from the batch
saves elaboration time only, so the saving here is small.

## Checks kept, with reasons

- gcc (12.1 s): the compile of two translation units and the process-tree probe are the only tests of the
  pinned child tree, undeclared children and child hash mismatch. No other test covers them.
- primitive (8.5 s): its Lean-proof steps are RPC-level (the attestation hook and `primitiveRefused`
  reasons). They duplicate evidence fixtures only at the checker level, so they stay.
- evidence `neg-timeout`: the only timeout rule test; it runs beside the batch, so it is not on the critical path.
- wasm-num-diff, rust-target, cbackend: each is the only test of its backend's agreement with the reference.

## Not done

- filemeta, container, tool, replay, target, host, docs, store: not read in full for this trim; no duplicate
  identified from the test headers and case names.
- The heavy checks outside the budget (`noema-blake3-vectors`, `cstage`) are unchanged.

## Verification

- `lake build` for the four changed test targets (lang, startup, native, gate) under the heavy queue, one at a
  time, with LEAN_NUM_THREADS=2. The evidence change is data only and needs no build.
- The suite itself was not run (owner's run).
