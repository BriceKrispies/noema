# Replaying lowered code (WG-7213)

`Noema.Compile.LoweringReplay.check` checks one entry against actual program
images. The verifier fixes `Inputs` from the trusted build request, including the
snapshot **after** primitive specialization, the closed entry expression, its
effects and result type, and the authority manifest. Supply the observed
`Emission` separately. Changing both sides changes the claim. There is no hash
or certificate field that a producer can update to bypass a comparison.

## What to collect

| Observation | Executable producer | Meaning of acceptance |
| --- | --- | --- |
| `raw` | `IRProgram.encode p` where `lower snapshot entry = .ok p` | Every global and closure body, their order, indices and entry decode to the exact lowering. |
| `folded` | `p.cfold.encode` | Successful literal primitives may fold. A failing primitive retains its original failure. |
| `optimized` | `p.cfold.dle.encode` | Dead-let elimination respects variable renumbering, effects and closure capture. |
| `nativeSource` | `genLeanChecked p manifest (snapshotTypes snapshot p) false` | Exact Lean text from the raw program, including generated calls, representation choices and manifest. Foreign calls anywhere in the program cause refusal. |

The two optimized images are separate pass observations. The closed-entry
native path in `NoemaShell/ExecMethods.lean` feeds **raw** IR to the generator.
For that path also check that the derived type tables match those from the
original snapshot used by the shell. The validator does not establish the
preceding specialization step, provenance of files or runtime-input marshalling.

## Reading the proof

`decode_iff` identifies exactly the canonical bytes, including the version and
complete input consumption. `check_sound` derives snapshot and entry typing
from executable checks. At every fuel the raw IR runs in lock-step with the
kernel and cannot get stuck. `Simulates` composes both optimizer simulations
from the entry through a value, failure or the first request.
For each non-exhausted kernel observation it finds matching folded and final
runs using no more fuel. Every non-exhausted final run has corresponding
folded, raw and kernel observations. `Observed` links the actual runs through
`OutRel` and `OptOut`, including the argument, operation and related suspended
stacks for a request.
`check_unique` rules out any second distinct set of images or source text
for fixed inputs.

### Continuing after a request

Apply `check_resume` to the decoded raw program, a typed kernel configuration
and the four matching runs in `ObservedFrom`. At startup, `start_safe` supplies
configuration typing from `check_sound` and `Positions.start` supplies the
four initial configurations. The kernel request determines its effect
signature and argument type. `CanResume` recovers the actual three IR requests,
including their common argument and the three related stacks. Callers need
no separate premise that the suspended stacks correspond.

For each kernel response of the declared result type, supply an IR response
related by `ValRel` for the raw program. Use the same IR response in the raw,
folded and optimized continuations. `Positions.resume` resumes each machine
on its own stack. The conclusion supplies both the next kernel configuration's
typing and `SimulatesFrom` for the resumed segment, in both directions as
above. Repeat at each matched request. This rule does not choose or authorize a
response, prove that one exists for any given host, or guarantee termination.

The guards supply an independently written IR table for a shared signed shift
helper and a polymorphic identity whose type arguments disappear. They replay
the generator and decoder and check the resulting ordered constructor fields,
signed overflow failure and two successive nonempty request stacks. The
response paths include failure and two distinct results. The kernel, raw and
folded machines retain a dead binding that the final machine drops. A changed
second request is rejected even when the first operation and argument match.
Other mutations change signedness,
the closure argument slot, field order, pass results, native parameter width,
typing and wire format. The foreign-call control supplies a declared symbol
and still requires refusal. These are pointwise controls, separate from the
quantified theorem.

## Where simulation stops

The IR uses mathematical environments, tagged fields and immutable values.
An IR argument slot is a logical calling convention. The proof gives no
physical offset, pointer ownership, allocation failure or machine register
guarantee. The text comparison detects divergence from the generator, including
a changed signature. It cannot detect a defect shared by that generator and its
own output. It supplies no semantics for Lean elaboration of generated code,
the generated runtime, erased or inlined C symbols, signed C promotions,
boxing, allocation, failure unwinding, external optimization, linking or FFI.

`scripts/inventory_artifacts.py` relates observed files, traces and link inputs
to their pinned identities. That inventory by itself cannot establish any of
these missing semantic steps. A consumer requiring native execution agreement
must block on them, even when every inventory digest matches. The pure checker
grants no authority and changes no execution gate.
