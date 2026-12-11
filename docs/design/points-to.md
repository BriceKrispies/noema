# Points-to analysis for dynamic branch targets (WG-6677)

Research design for resolving indirect branch targets in the pinned `noema.exe`
GPX3b export (round 8 of campaign WG-6656). This note is the deliverable of
WG-6677: a measured Python prototype (temp, not committed) and the Lean
implementation plan that follows from it. No translator changes are made here.
The consumer is WG-6678 (translator dispatch over analysis target sets); the
store-collector base case is WG-6675.

Pinned facts (coordinator-verified): GPX3b at
`out/ghidra/noema-self-v3b.gpx` (349233967 bytes, sha256
`3b8489277b0ddadcdcd9deee488f51044d3dc45b2d92f0da67491995817c8ab9`;
functions=16003, orphan blocks=17112, total insns=2059791;
SECTIONDATA == PE raw bytes). Round-7 census: translated=15458, refused:
indirect-jump 333 (host-effect-branch 295 by missing-tag: ram slots ~198 funcs,
loaded-register/vtable ~91, dynamic-branch-target 15,
instruction-boundary-branch 23), callother 105, intra-instruction-backward-branch
87, varnode-size 16, branch-out-of-function 4.

## 1. Problem

`GhidraPlugin.Translate.Flow.branchIndOp` translates a `BRANCHIND` only when
the target is a const varnode (direct branch) or a size-8 register carrying an
enumerated switch dispatch (`switchDispatch`/`enumGo` over carried section
bytes, WG-6660, extended to surviving orphan instructions by WG-6664). Every
other shape is refused `indirect-jump`. The remaining shapes (WG-6665
explanations over the pinned export) are:

- a ram varnode target `M<va>.8` — the branch target is the contents of a
  constant address slot (`jmp [va]`);
- a register/temporary loaded from memory (`LOAD` then branch) — vtable-style
  (`[this] -> vptr`, `[vptr+off] -> target`) and pointer-table loads;
- a register computed from an incoming value (no modelled defining value);
- switch shapes whose enumeration prefix is empty because the first target is
  an exported instruction outside the unit (instruction-boundary), or whose
  bytes are not carried.

352 `BRANCHIND` sites sit in the 333 refused functions; 39 of them already have
a non-empty switch dispatch (own + orphan landable, upper bound) and are not
the refusing site. The dynamic denominator for this study is the other
**313 sites in 310 functions** (a few functions carry two dynamic sites).
`CALLIND` sites (7882 whole-program) are secondary: the translator already
lowers them to the `ghidra.call` effect in translated functions, so a
points-to set there buys effect-free calls, not coverage of refused functions.

## 2. Why the fail fallback changes the soundness bargain

The switch dispatch (`dispatchExpr`) is an ite chain comparing the runtime
target value against each enumerated target; no match is the structured
failure `dynamic-branch-target`. It never lands on a guessed target. This
already shipped for switch tables, where the enumerated prefix is routinely a
prefix (incomplete) of the true table (WG-6660 limitations).

Consequence: a points-to analysis for this consumer trades in **precision**
(which functions get translated, how large the enumerated sets are), not in
soundness of landings. Three things follow, and the design exploits all three:

1. **Incomplete sets are safe.** If the analysis misses a possible target,
   the runtime branch to that target fails loudly with
   `dynamic-branch-target`; it never mis-lands. "May-target set" here means
   "enumerated dispatch set", not a sound over-approximation. Formally the
   analysis is an under-approximation with a fail-safe consumer.
2. **"Poison" is a policy choice, not a safety requirement.** A computed
   store through an unknown address, an opaque call, or an unknown initial
   slot does not endanger any landing. Poisoning only matters for what claim
   the translation makes: strict mode (below) claims the set is complete;
   dispatchable mode claims only "these targets, and fail otherwise".
3. **Cheap unsound-looking propagations are admissible as precision
   experiments** (concrete-subset seeding at may-calls, dropping a ⊤
   companion) provided the explanation text says what was enumerated and on
   what derivations, never "all targets".

The design therefore reports two resolvability notions throughout:

- **strict**: the site set has no ⊤ element, is non-empty, and every concrete
  value is a landable instruction address. This is the "closed" set a
  completeness-claiming dispatch wants.
- **dispatchable**: the concrete landable subset is non-empty (⊤ companions
  allowed). The dispatch enumerates that subset; everything else fails at
  runtime. This is what the shipped switch dispatch already does with prefixes.

Which notion closes a census row is a consumer decision (WG-6678, and the
owner's host-effect decision); the measurement reports both so the decision
is priced.

## 3. Microcosm (running example)

Per the owner refinement, the domain was designed and iterated on three
concrete sites first. Universe: the three seed functions, every function that
stores to their slots or constructs their objects (found by a whole-program
fold scan, §5 iteration 0 machinery), their direct callees and direct callers
one hop, and the `__func` chain functions by symbol: **92 functions, 2631
instructions**. Orphan blocks are not in the microcosm universe (no microcosm
site lands in one; landability is checked against all 2059791 exported
instruction addresses).

### 3.1 Site A1 — `_mi_prim_commit` (0x14041cc50), ram slot 0x1408754d0

P-code tail: `I 14041cc7a` (`jmp [rip+0x45884f]`) → `BRANCHIND - M1408754d0.8`.

Trace (all variants): the slot's value set is exactly its carried initial
bytes, `{0x876a58}` — one concrete value, no ⊤, not a landable instruction.
No folded write to 0x1408754d0 exists anywhere in the export (the slot is in
read-only `.rdata`; the only references in the whole file are reads
`COPY reg, M1408754d0.8`). The initial qword `0x876a58` is the RVA of the
hint/name string `GetLastError` (bytes at that RVA in `.rdata`:
`00 47 65 74 4c 61 73 74 45 72 72 6f 72` = hint 0 + "GetLastError"). I.e. the
slot is an **IAT entry**: the loader overwrites it at load time with the
runtime VA of the import, which is not a function of the file bytes.
`IMPORT KERNEL32.DLL GetLastError 876a58` in the export names the same RVA
(the export's IMPORT address field is the hint/name RVA).

Verdict for A1: the target is outside the image. No points-to analysis over
file meaning can enumerate it. This subclass closes only by an explicit
import/host-effect model (already the translator's `ghidra.call` effect for
`CALL`), never by set computation. See §8.1: this is the dominant ram-slot
case, not an exception.

### 3.2 Site A2 — `sqlite3PcacheDrop` (0x140450e70), slot 0x1408b90e8

P-code: `BRANCHIND - M1408b90e8.8` at 0x140450e94. Census: `prov=ram-slot`,
`target-addr=1408b90e8`.

Trace (all variants): value set = `{0}` (carried initial bytes; the slot is
in `.data` file-backed range, zero). No folded write to the exact slot exists
in the closure; whole-program, the fold scan finds writes to neighbouring
`.data` struct fields (`0x1408b91c8`, `0x1408b91d0`, … from ten functions in
the sqlite pcache registration cluster) but none to `0x1408b90e8` itself.
The slot is a method-pointer field of a `.data` struct instance initialised
at registration time through a computed struct pointer (the struct base is
passed/loaded, so the store address does not fold to a constant VA;
whole-program there are 392202 computed-address stores against 12868
constant-address known-value stores).

Verdict for A2: resolvable in principle (the values are in-image function
pointers written once at init), but neither iteration 0 nor the iteration-1
domain below finds the writer: the missing piece is address points-to for
the struct base (a global struct pointer loaded from `.data`, or the struct
passed as an argument), i.e. precisely the heap/global pointer propagation
§5 specifies — under the closed universe and ABI entry assumptions it still
bottoms out at the registration function's incoming struct pointer.
A2 is the honest `.data`-slot representative: **1 concrete non-landable
initial value, 0 landable, no ⊤** — it fails strictness on the initial zero
and on writer discovery, not on set explosion.

### 3.3 Site B — `std::__function` destroy thunk (0x140405890), vtable load

The whole function is two instructions:

```
I 140405890  LOAD  rax, [rcx]        ; vptr = *this
I 140405893  INT_ADD rax, rax, 8
             LOAD  rax, [rax]        ; target = vptr[1]
             BRANCHIND rax
```

Value side (solved): the vtable for this `__func` instantiation is unique.
Searching carried `.rdata` for the qword equal to this entry finds exactly
one candidate table; the stored vptr value written by the two constructor
functions (0x140405270 `enqueue_core` at insn 0x140405298, and
0x140405830 `__clone` at 0x140405849) is `0x140810578`. Its slots:
`[+0]=0x140406300, [+8]=0x140405820, [+0x10]=0x140405830,
[+0x18]=0x140405860, [+0x20]=0x140405880, [+0x28]=0x140405890 (this thunk)`.
So the correct set is `{0x140405820}` — note: an instruction inside the
exported body of function 0x140405760 (next entry 0x140405830), not an entry.

Pointer-identity side (the break): `rcx` (`this`) at entry is
`⊤(entry-param)`. The thunk has **no direct callers** (callgraph reverse set
empty) and no direct callees; it is reached only through the vtable by
`std::function` machinery. The analysis chain
enqueue_core (stores vptr into the object) → object pointer stored into a
task/queue field → run_task (0x140405410) loads it and calls through the
vtable breaks at three named points:

1. `LOAD rax, [rcx]` with `rcx = ⊤(entry-param)` →
   `⊤(load-unknown-addr)` at the very first op (the trace's explosion point;
   everything downstream is `computed-arith` on that ⊤).
2. run_task's `CALLIND` target through slot+8 is the mid-function instruction
   0x140405820, which is not a function entry, so entry-seeding has nowhere
   to land (owner-seeding is a design refinement, §9).
3. The object pointer reaches run_task through a field of an incoming
   object (`this` of run_task), i.e. a load from a ⊤ base; the field-summary
   location returns the pointer only ⊔ ⊤.

Domain iterations on the microcosm (measured, per-site):

| variant | A1 set | A2 set | B set |
|---|---|---|---|
| V1 ABI-⊤ entry seeds | {0x876a58} non-landable | {0} non-landable | ⊤(load-unknown-addr) |
| V2 V1 + caller-seed-only entry (drop ABI ⊤ when a caller seed exists) | same | same | same (B has no direct caller seed) |
| V3 V2 + heap-may-result on unknown calls + concrete-subset seeding at may-`CALLIND` | same | same | same (breaks are 1–3 above, not return values) |

V3 is still the recommended domain (§5): it is strictly more precise in
general and costs nothing on the microcosm, but B needs owner-seeding for
mid-function call targets and field-sensitive heap flow through the queue —
both specified in §9 as follow-up refinements with their own predicted
deltas, not smuggled into microcosm claims.

### 3.4 Control C — switch site already dispatched

`lean_mark_persistent` (0x1403fa920), site 0x1403faae2: `abs=sw`,
`abs-base=14080ff08`, signed 4-byte entries, `prefix=0`,
`fail-target=1403faae4`, `fail-target-exported=yes`,
`missing=instruction-boundary-branch`. The first table entry targets the
next instruction after the branch — exported, but grouped into no function
(or another function's interior). Under WG-6664 landability (own + surviving
orphans) the prefix is empty, so the site refuses; under the
own+all-orphans upper bound used for exclusion in §5 it counts among the 39
already-dispatched sites only when the prefix over that larger set is
non-empty. Points-to adds nothing here that enumeration does not already
express, except the landability question: whether a dispatch may land on any
translated function's interior instruction (§9, decision D2). C is the
control showing the boundary between "analysis" and "landability policy".

## 4. Prototype method

Two Python (stdlib) programs over the pinned GPX3b, kept in temp
(`wg6677-proto/stage1.py`, `iter1_engine.py`, `micro.py`, `gen.py`):

- **Iteration 0 (whole program, one streaming pass, ~50 s):** per-unit
  list-order fold scan mirroring `scanSwitch` (register abstracts persist,
  uniq abstracts cleared per instruction, overlapping writes dropped, `STORE`
  drops non-const abstracts), extended with constant folding (const
  arithmetic, `LOAD`/`COPY` from a const ram varnode reads carried bytes).
  Every `STORE` whose address folds to a constant VA is recorded per slot
  (size, folded value or unknown, source insn); computed-address stores are
  counted, not attributed. Slot initial value = carried bytes, else PE
  zero-fill for initialised sections, else unknown. A dynamic ram slot
  (BRANCHIND `M<va>.8` in a seed function) is reported with
  values = initial ∪ exact-size folded writes, poisoned by partial-size or
  unknown-valued overlapping writes.
- **Iteration 1 (abstract interpretation):** the domain of §5 over a
  universe of units, CFG worklist per function, global rounds carrying
  entry seeds, return summaries and accumulated global/heap stores to a
  fixpoint (site sets compared between rounds). Microcosm universe: §3.
  Generalized universe: the 333 seed functions plus their direct-`CALL`
  closure (836 functions; §6). Orphan blocks are analysed only where they
  are in a universe; landability is checked against all exported
  instructions.

Measured universes: iteration 0 = whole program (16003 functions, 17112
orphan blocks, 2059791 insns, 956 BRANCHIND sites, 7882 CALLIND sites).
Iteration 1 generalized = 836 functions / 84126 insns.

## 5. Domain and transfer rules

Locations (all exact-varnode keyed; overlapping writes drop overlapped
entries, as in `dropOverlap`):

| location | key | notes |
|---|---|---|
| register | `(r, off, size)` | exact varnode; sub-register reads slice a containing wider location or ⊤ |
| uniq | `(q, off, size)` | instruction-local; cleared at each instruction boundary |
| global mem | `(g, va, size)` | constant-VA memory; initial from carried bytes / zero-fill |
| stack slot | `(s, func, rspΔ, size)` | `rspΔ` relative to the function's entry `rsp` |
| heap slot | `(h, allocsite, off, size)` | allocsite = call instruction address, or the summary site |
| unknown mem | `(u, size)` | summary for stores/loads through ⊤ addresses |

Values: `('c', v)` constants (masked to the producing width), `('k', d)`
stack pointers (`entry_rsp + d`), `('p', site, off)` heap pointers,
`('t', reason)` ⊤ with a reason tag (`entry-param`, `load-unknown-addr`,
`computed-arith`, `opaque-call-write`, `uninit-*`, `widen-*`, …). The reason
tag is what makes the ⊤ inventory and the WG-6665-style explanations
derivable. Sets wider than a cap (512 in the prototype) widen to
`⊤(widen-set-size)`.

Entry state (Win64): `rsp = ('k',0)`; `rip = entry`; first four integer args
`rcx=0x8, rdx=0x10, r8=0x80, r9=0x88` (offsets as in `Agree.intSlots`) =
⊤(entry-param); other GP registers ⊤(incoming) by class (callee-saved,
caller-saved, flag, xmm); stack-argument slots (`rspΔ ≥ 40`) ⊤ unless seeded
by a caller. Rounds add caller seeds (§6) by union; V2/V3 drop the ABI ⊤
for a register that has any caller seed (closed-world experiment, safe only
under §2).

Transfer rules by op class (prototype semantics; Lean plan in §7):

| op class | rule |
|---|---|
| COPY | read input set, slice/truncate to output width (const slices fold; pointer slices ⊤) |
| LOAD | per address value: const VA → global location (state, else accumulated stores ∪ initial); stack ptr → stack slot; heap ptr → heap slot; ⊤ → ⊤(load-unknown-addr) ⊔ unknown-mem |
| STORE | per address value, write value set to the location (strong update for singleton concrete addresses inside a transfer; accumulated into the round-global store set). ⊤ address → unknown-mem summary, `[REDACTED:CREDENTIAL] |
| INT_ADD/SUB | const⊕const folds; stack/heap ptr ± const shifts the abstract offset; ptr−ptr folds; anything else ⊤(computed-arith). Pairwise cap → ⊤(widen-pairs) |
| INT_MULT, shifts, AND/OR/XOR/NEG/NOT, PIECE, SUBPIECE, POPCOUNT | const folds when all operands are single consts; else ⊤ with class reason |
| INT_SEXT/ZEXT | const sign/zero extension folds; pointer extension ⊤(extend-ptr) |
| comparisons, INT_DIV/REM family, carries | const folds; else ⊤ |
| FLOAT_*, INT2FLOAT, FLOAT2INT, CAST-nonconst | ⊤(floatop / computed) — pointer values never legitimately flow through these |
| CALL (direct) | seed callee arg regs (`rcx,rdx,r8,r9`) and stack args (`caller_rspΔ+0x20+8j` → callee `40+8j`) into its entry seed; result `rax` = callee return summary (previous round) else ⊤; caller-saved clobbered |
| CALLIND | record site set. If all concrete values are in-universe entries: seed each, `rax` = union of return summaries. V3: seed the concrete subset even with ⊤ companions |
| CALLOTHER | LOCK/UNLOCK no-op (as translator); else opaque-call clamp |
| opaque call (unknown CALLIND/CALLOTHER/import) | caller-saved ⊤; `rax` = ⊤ ⊔ heap(callsite) in V3 (heap-may-result); unknown-mem poisoned |
| BRANCH/CBRANCH | no state change; CFG edges (§6) |
| BRANCHIND | record site set (ram target reads the global location); add intra-function CFG edges from concrete values |
| RETURN | record `rax` into the function's return summary |

## 6. Interprocedural strategy and CFG mutual fixpoint

**Strategy: context-insensitive summaries with entry seeds (0-CFA-lite), no
inlining.** One joined entry state per function: ABI seeds (§5) unioned with
every call site's argument values (direct always; `CALLIND` when its set is
concrete, or its concrete subset in V3). Return summaries are per-function
`rax` sets at `RETURN`s. Global and heap stores accumulate across the whole
universe between rounds; a function's reads of global/heap locations fall
back to accumulated stores ∪ initial bytes. This is the cheapest strategy
that carries the three microcosm chains (slot writes, ctor vptr stores,
call-site `this` pointers) and it is the one the prototype measures. Its
known loss is exactly microcosm break 3: field loads from incoming objects
join all writers into the summary, and mid-function call targets have no
entry to seed (§9 refinements).

**CFG.** Static edges per function: fallthrough to a contiguous next
instruction, direct `BRANCH`/`CBRANCH` to in-function ram targets.
`BRANCHIND` edges are added from computed sets (concrete values that are
instructions of the same function), and the analysis re-runs to a fixpoint
over rounds: entry seeds, return summaries, accumulated stores and dynamic
edges all feed the next round; rounds stop when every dynamic site set is
unchanged between rounds (microcosm: stable at round 2; generalized run:
2 rounds completed, the second still changed one site's set slightly, and a
third round exceeded the session's run limit — §11).
Cross-function branches to entries are recorded as site values (they are
dispatch targets) but do not create intra-function edges; tail-branch
argument seeding is the same mechanism as `CALL` seeding without a return.

**Termination (count).** The value universe per location is finite: constants
reachable from carried bytes, folded immediates and entry/instruction
addresses in the universe, stack offsets named by instructions, heap sites
(call instructions), plus one ⊤ per reason (≤ 25 in the prototype) and the
widening ⊤. With the cap, each location's chain height is ≤ 513 + reasons.
Locations are named by varnodes/addresses present in the universe text.
Total lattice height ≤ Σ_locations (cap + reasons) — finite, and the
prototype's per-function pops budget is the practical fuel guard (microcosm
`max(3000, 40·insns)`, 7 of 92 functions truncated; generalized
`max(1500, 15·insns)`, 206 of 836 truncated — the first generalized
attempt at the microcosm budget did not finish one round in-session: a few
large loop-heavy functions in the closure enumerate address sets pop by pop
under strong updates, which is the scaling obstacle §9.3's weak-update
requirement removes). Truncated functions' site sets are reported as
measured under the budget, not as fixpoints. In Lean the fuel must be derived from the document
(an explicit height bound), following `enumGo`/`jointLoop` (§7), and
weak updates must replace the prototype's strong-update-plus-fallback reads
so the transfer is monotone and the height argument is exact rather than
budgeted (§9, D3).

## 7. Measurements

### 7.1 Iteration 0 (whole program)

Store census: 4832 distinct constant VAs written; 12868 constant-address
known-value stores, 9099 constant-address unknown-value stores, **392202
computed-address stores** (the writer-discovery problem in one number).

Dynamic ram slots (§3.1/3.2 method): 182 distinct slots behind the 200
ram-target seed sites. Breakdown by section and initial value:

| slot class | count |
|---|---|
| `.rdata`, initial = small RVA (< 0x2000000) | 172 |
| `.data`, initial = small RVA | 6 |
| `.data`, initial = landable VA | 4 |

Exactly **one** slot has any folded exact write (0x1408b93a8, also
partial-write poisoned). The 172 `.rdata` RVA-initial slots are IAT entries
(§3.1 pattern: initial qword is the hint/name RVA; verified for the
microcosm slot against the export's IMPORT table and the `.reloc` directory,
which contains no entry for the slot — the loader, not a relocation, fills
it). Iteration-0 site accounting over the 313 dynamic sites:

| bucket | sites |
|---|---|
| ram, landable set size 1, unpoisoned (strict) | 4 |
| ram, poisoned (dispatchable subset non-empty) | 1 |
| ram, 0 landable (initial RVA/zero, no folded landable write) | 195 |
| non-ram (register/uniq targets) — iteration 0 does not address these | 113 |
| functions fully strict-resolvable | 4 |
| functions fully dispatchable (≤8) | 5 |

Iteration 0 therefore closes **4 functions** strictly (the four `.data`
landable-initial slots; each such function's every dynamic site is that
slot). This is the WG-6675 base case measured: necessary, tiny, and mostly
not about mimalloc tables — the slots it cannot see are IAT slots (172) and
`.data` init-written slots whose writers use computed addresses.

### 7.2 Iteration 1 (generalized, closure universe)

836 functions / 84126 insns, V1 domain (§5, ABI-⊤ entry seeds; microcosm
showed V2/V3 change no microcosm site), 2 rounds (round 1 still changed
sets slightly; see §11), 206 functions budget-truncated. Over the 313
dynamic sites in 310 seed functions:

| bucket (landable concretes; ⊤ = any ⊤ element) | iter0 | iter1 |
|---|---|---|
| ⊤ | — (113 non-ram unaddressed) | 105 |
| nonlandable only (concrete, 0 landable) | 195 ram | 199 |
| 0 (empty) | 0 | 2 |
| 1 | 4 | 6 |
| 2–8 | 0 | 1 |
| 9–64 / 65–512 / >512 | 0 | 0 |
| functions all-sites strict-resolvable (≤8, hence ≤64) | 4 | **7** |
| functions all-sites dispatchable (≤8, hence ≤64) | 5 | **22** |

No site produces a landable set above 8: precision failure in this program
is never set explosion, it is non-landable initials (IAT/zero slots, §8.1)
or ⊤ (pointer-identity breaks, §8.2). Cross-tabulation by the census
missing-tag of the containing function:

| missing-tag (func) | ⊤ | nonlandable | 1 | 2–8 | 0 |
|---|---|---|---|---|---|
| host-effect-branch (297 sites) | 96 | 195 | 3 | 1 | 2 |
| dynamic-branch-target (16 sites) | 9 | 4 | 3 | 0 | 0 |

Secondary, `CALLIND` sites in translated functions inside the universe
(845 sites): ⊤ 600, nonlandable-only 226, size-1: 4, 2–8: 15. Points-to
precision for effect-free indirect calls is therefore also small under this
domain — the same two walls (IAT-style slots are `LOAD [slot]` call targets
too, and vtable `this` chains) dominate.

Iteration 1 over iteration 0: **+3 strict functions** (7 vs 4) and **+17
dispatchable functions** (22 vs 5). The strict gain is three
dynamic-branch-target sites resolved to singletons through caller/call
propagation; the dispatchable gain is sites whose concrete landable subset
is known even though a ⊤ companion remains.

### 7.3 ⊤ inventory

Reasons present at the 105 ⊤ dynamic sites (a site counts once per reason):

| reason | sites |
|---|---|
| load-unknown-addr | 96 |
| opaque-call-write | 50 |
| store-unknown-addr | 40 |
| computed-arith | 35 |
| call-ret-unknown | 30 |
| uninit-mem | 12 |
| entry-param | 9 |
| computed-intop | 4 |
| widen-set-size | 3 |
| uninit-heap / uninit-stack | 3 / 3 |
| entry-calleesaved, stack-arg-incoming, entry-rax, computed-shift | 2 / 2 / 1 / 1 |

The inventory is the design's worklist in disguise: `load-unknown-addr`
(pointer-identity into memory) is the wall for the loaded/vtable class;
`opaque-call-write`/`store-unknown-addr` (50/40) are the prices of treating
unknown calls and computed stores as memory ⊤ sinks — under §2 those sinks
could instead be *ignored* (sets stay dispatchable, explanations lose a
completeness claim), which is exactly the strict→dispatchable delta
measured above. `widen-set-size` (3) shows the 512 cap is not the binding
constraint anywhere in the dynamic set.

## 8. Honest verdict by subclass

### 8.1 Ram slots — mostly not points-to at all

172 of 182 dynamic ram slots are `.rdata` IAT entries whose runtime contents
are loader-resolved import VAs. They stay refused (or close by an explicit
host-effect/import lowering, owner decision 2) — no in-image analysis
enumerates them, and enumerating the file RVA would be enumerating a string
address. The remaining 10 `.data` slots are genuine points-to territory:
4 close at iteration 0, 1 is partial-poisoned but dispatchable, 5 have zero
initials and computed-address init writers (A2 pattern). Predicted census
effect of the ram-slot work alone: **4 functions strict, 5 dispatchable**,
bounded above by the 10 `.data` slots' functions.

### 8.2 Vtable / loaded-register sites

The value side is solved by carried bytes (unique vtable, §3.3); the break is
object identity flow through incoming `this` pointers and mid-function call
targets. These 91-ish functions stay refused under the measured domain.
Closing them needs (a) owner-seeding for `CALLIND`/`BRANCHIND` targets that
are interior instructions, and (b) field-sensitive-enough heap flow for
`this` chains, or a closed-world caller-seed assumption run over a
backward closure that includes allocation sites. Both are specified as
refinements in §9 with predicted deltas to be re-measured; neither is
claimed by the generalized numbers in §7.2.

### 8.3 Computed/incoming register sites (dynamic-branch-target 15)

Targets arrive as function arguments or through pointer chains from them.
Under ABI entry ⊤ they are ⊤ by construction; under caller-seed-only entry
(V2/V3) they resolve only when every caller chain grounds out at a
constant/allocation site inside the universe. Measured (§7.2 cross-tab):
of the 16 dynamic-branch-target sites, 3 resolve strict to singletons under
plain V1 propagation, 9 remain ⊤, 4 are nonlandable concretes.

### 8.4 Switch boundary sites (instruction-boundary 23–27)

Not an analysis gap: enumeration exists, landability policy refuses.
Decision D2 (§9) prices it: extending dispatch landability from
own+surviving-orphans to any surviving translated function's instructions
would close sites like control C where the first entry is exported. This is
a translator-policy decision for WG-6678, independent of points-to.

## 9. Lean implementation plan

### 9.1 Module shape

New module `GhidraPlugin.PointsTo` (plugin, not core), imported by
`GhidraPlugin.Translate` census/agreement callers:

- `Pointsto.Doc` → `Pointsto.Result`: per-`BRANCHIND`/`CALLIND`-site value
  sets with derivations, computed once per document (like `jointSucc`),
  alongside it in `GhidraMain` census and `Agree` case assembly.
- `Ctx` gains a per-instruction field beside `switchTargets`, e.g.
  `dynTargets : List Nat` (enumerated landable subset, capped) plus
  derivation ids for explanations. `translateFn` threads it exactly as it
  threads `switchTargets`/`orphans` today; `branchIndOp` consults
  switch ∪ dyn targets through the existing `dispatchExpr` shape.
- `unitDeps` gains the dynamic-target dependency form so `jointSucc`
  pruning keeps a dispatch's landing units alive (the WG-6664 pattern:
  enumerate every form an outcome can depend on the landable set through).
- `explainRefusal` gains `pt-*` fields (set size, ⊤ reasons, derivation
  site ids) in the WG-6665 vocabulary.

Derivations: each claimed target carries the chain that produced it —
initial-bytes (section, VA), store (instruction address, folded value), or
load/seed steps — recorded during the fixpoint, sectioned like the
`scanSwitch` records. This is the WG-6675 acceptance requirement ("every
claimed target has a re-derivable derivation") and the reason §9.2 rejects
the Datalog engine as the analysis itself.

### 9.2 Datalog vs direct fixpoint — verdict: direct fixpoint

Evidence from `Noema/Query/Datalog` (`Syntax.lean`, `Eval.lean`,
`docs/design/query-datalog.md`):

- **Values/terms fit, arithmetic does not.** `Val` is `str | nat`; addresses
  and sites encode as `nat` fine. But `Expr` is only term/`+`/`−` with
  subtraction stopping at zero: no `2^64` wrap for sign-extended switch
  entries (`entryTarget`), no multiplication for `index*scale` table
  pointers, no shifts/masks for sub-register slices. All of those would have
  to be precomputed into base facts by Lean — i.e. the hard part of the
  analysis moves into fact generation anyway.
- **Fixpoint expressible only for the monotone fragment.** Positive
  recursion in one stratum (semi-naive `stratum`) can express Andersen-style
  propagation over precomputed edges (`pts(L,V) :- copy(E,L,V)` etc.), and a
  stratified second stratum can classify poisoned/⊤ sites by negation over
  the completed fixpoint. But any rule where a ⊤/poison fact feeds back into
  propagation (widening, concrete-subset seeding) is unstratifiable by
  construction (`datalog.unstratifiable`, `Eval.strata`). The prototype's
  V3 rules are exactly of that kind.
- **No derivation provenance.** `Db.add` records only presence;
  `docs/design/query-datalog.md` states "An answer does not carry the
  derivation of each row". WG-6665/WG-6675 explanations need per-target
  derivations; the engine cannot return them without an extension that
  changes its semantics (owner-gated core work).
- **Cost shape.** `Db.add` folds over every built index on every insertion
  (`d.idx.fold …` in `Eval.Db.add`), and evaluation materialises whole
  relations of nat/str tuples. A whole-program points-to fact base
  (instruction edges, per-op transfers) is millions of rows before the first
  join; the direct fixpoint over the in-memory `Doc` shares the existing
  scan machinery (`scanSwitch`, `jointSucc` dependency pruning) and proved
  patterns.

Verdict: implement the analysis as a **direct fuelled fixpoint** in
`GhidraPlugin.PointsTo`, mirroring `jointSucc` (dependency-pruned retest
loop) and `enumGo` (fuel from document size). Derived sets may later be
exposed as Datalog base relations for querying; the analysis itself does not
run there.

### 9.3 Fuel and termination in Lean (no `partial`)

The codebase forbids `partial` in audited code; the patterns already used
are: structural recursion on an explicit fuel (`enumGo` fuel = total carried
bytes; Datalog `stratum` fuel = rounds), and recursion on a measure that
strictly decreases (`jointLoop` fuel = unit count + 1, every recursing pass
removes ≥1 unit). For points-to:

- Fuel = the lattice-height bound of §6 computed from the document:
  `Σlocations (distinct reachable values + reasons + 1)`, over-approximated
  by (instructions × ops-per-insn × (cap+1)) if exact counting is impractical.
  Each fuel step must add ≥1 (location, value) pair or widen a location to ⊤;
  the loop recurses on `fuel-1`.
- Monotonicity precondition (design decision D3): global/heap/unknown-mem
  stores are **weak updates** (union) at merges; strong updates only for
  registers/uniq/stack slots with singleton concrete addresses. The
  prototype's strong-update-plus-global-fallback reads are what made
  loop-heavy functions oscillate (30k pops on a 106-insn function before the
  budget guard); the Lean transfer must be a monotone function of the joined
  state for the height argument to be exact.
- The per-function worklist is `jointLoop`-shaped: dirty sets of instructions
  whose joined state changed, dependents retested; fuel from the same bound.

### 9.4 Validation plan

1. **Census delta prediction (mirror):** the Python prototype is the mirror.
   Predict: indirect-jump drops by exactly the strictly-resolvable seed
   functions (§7.2) minus those with a second, independent refusal the
   prototype cannot see (the WG-6664 caveat: explanations select the first
   refusing site; a function may hide a later callother). Coordinator gate:
   pinned GPX3b census, no other class regresses, `untyped=0`.
2. **Agreement cases:** at least one `.data` ram-slot function (init-written
   slot; the slot-0x1408b93a8 function or an A2-class case once its writer
   grounds out) and one vtable-dispatched function, run natively through the
   harness oracle (WG-6678 acceptance). A dispatchable-but-incomplete set
   must show the fail fallback firing on an out-of-set target in a synthetic
   fixture, mirroring the WG-6660 switch fixture.
3. **Mutation checks:** flip one carried initial byte of a resolved slot and
   one folded store value; the derived set and the explanation must change
   accordingly and nothing else (the WG-6665 mutation pattern). Remove a
   writer instruction in a fixture; the set must lose exactly its target.
4. **Derivation re-derivation:** an independent checker (Python mirror of the
   Lean derivation replay) verifies every claimed target's derivation chain
   against `Doc` meaning only — no `X` refs, no names, no IMPORT claims.

### 9.5 Implementation order with predicted census deltas

1. **Iteration 0 in Lean** (const-VA store collector + initial union, strict
   mode): predicted **−4 indirect-jump functions** (the four `.data`
   landable-initial slots), definitions gained as in the census.
2. **Iteration 1 direct fixpoint, strict mode** (domain §5, mutual CFG):
   predicted −7 indirect-jump functions total, i.e. −3 further over step 1
   (§7.2). This is the bulk of the work; landable filtering and `unitDeps`
   extension ride along.
3. **Owner decisions (§10):** IAT host-effect lowering would address the
   172-slot/≈198-function ram class without points-to precision; dispatchable
   mode (⊤ companions enumerated by concrete subset) adds 15 further
   functions (22 total) at a weaker claim; landability extension (D2)
   addresses the instruction-boundary class. Each is priced separately so
   the census gate attributes deltas correctly.

## 10. Risks and open questions

- **D1 (owner): IAT/import tail-jumps.** 172 ram slots are loader-filled
  import entries. Points-to cannot enumerate them from file meaning. Options:
  keep refused, or host-effect lowering (`effect:` with the import identity
  derived from SECTIONDATA import-directory bytes — meaning, not the IMPORT
  claim lines). This is the largest single block (≈198 census rows share
  these slots) and is a semantics decision, not an analysis refinement.
- **D2 (consumer): dispatch landability.** May `dispatchExpr` land on any
  surviving translated function's interior instruction (control C), or only
  own-unit + surviving orphans (current `Ctx.hasInsn`)? The former closes
  part of instruction-boundary-23/27; it changes what a translated function
  may reference across claims boundaries and needs an explicit ruling.
- **D3 (design): weak vs strong updates** (§9.3). Weak global updates are
  required for the exact fuel argument; measure the precision cost in the
  mirror before committing (§7.2 is strong-update; a weak-update variant is
  the first follow-up measurement).
- **Heap model.** Per-callsite abstraction + one summary site; the summary
  site is where vtable-object identity goes to die (microcosm break 3).
  Allocation-site precision for mimalloc (allocations through copied
  function pointers / `mi_malloc` wrappers) is untested by the microcosm.
- **C++ ABI specifics.** `this` in `rcx`; vptr stored pointing past
  RTTI/offset-to-top headers (microcosm: stored `0x140810578`, branch slot
  at `+8`, thunk's own entry at `+0x28` — offsets must come from the load,
  never assumed); thunks that adjust `this` before loading; multiple
  inheritance adjustments. All are handled by the generic transfer rules if
  the pointer arrives concrete; none is special-cased.
- **Mimalloc slots written via computed addresses** (392202 whole-program):
  iteration 0 misses them by construction; iteration 1 finds them only when
  the struct base grounds out. A2 (§3.2) is the measured witness.
- **Relocation-shaped initials.** `.data` slots whose file bytes are RVAs
  (6 slots) need loader semantics to become VAs; GPX meaning carries file
  bytes only. Whether to model DIR64 relocation from `.reloc` SECTIONDATA
  (meaning) is an exporter/dialect question, flagged not assumed.
- **Orphan-block interplay.** Points-to computed over the whole document,
  filtered to survivors; `jointSucc` dependency forms must include dynamic
  targets or a survivor can dispatch into a pruned block (the WG-6664
  completeness obligation, extended).

## 11. What was not done

- No whole-program iteration 1 (16003 functions): the generalized run is the
  836-function direct-call closure of the seed set. Whole-program would add
  caller-side seeds for points-to in functions nobody in the closure calls
  directly; the closure is the §4 universe the brief specifies first.
- The generalized run completed 2 of 3 planned rounds (round 1 still changed
  sets slightly; the third round exceeded the session's 1800 s run limit and
  was not restarted — the scaling obstacle is the strong-update address
  enumeration of §6, and the reported sets are round-2 sets, 206/836
  functions budget-truncated). A weak-update monotone variant (D3) is the
  prerequisite for both termination-exactness and affordable scaling.
- No weak-update variant measurement (D3 follow-up), no owner-seeding or
  field-sensitive heap refinement (microcosm breaks 2–3), no orphan-block
  units in the generalized universe (orphan instructions count as landable
  targets but their internal stores/calls are unmodelled).
- No translator code changed; no census/agreement run (coordinator gates).

## 12. Prototype artefacts (temp, not committed)

- `wg6677-proto/stage1.py` — iteration 0 + callgraph/closure/seed sites.
- `wg6677-proto/iter1_engine.py` — iteration-1 domain (§5) used by both runs.
- `wg6677-proto/micro.py` — microcosm (§3) with V1/V2/V3 variants.
- `wg6677-proto/gen.py` — generalized run (§7.2).
