# What Noema lacks for the Ghidra ingestor (WG-6578)

Each item is filed as a Workgraph task (project noema, repository noema, tag `ghidra`).

| Gap | Task |
|---|---|
| No evaluator of an NMIR function; the second oracle is the probe's hand-written kernel reference for the three pow10 functions only | WG-6586 |
| Indirect jumps dispatch over the function's own instruction addresses (a target outside them is a structured failure); backward branches inside one instruction are loop definitions capturing the temporaries live at the header | WG-6587 |
| CALLOTHER: the LOCK/UNLOCK/XACQUIRE/XRELEASE markers are no-ops, `invalidInstructionException` and `swi` are structured failures (traps), and the packed SSE ops (psllw, psraw, psubusw, psadbw, packsswb, packssdw, divpd, pshuflw, pshufhw, movmskps, movmskpd) are translated lane by lane. Still refused: the cpuid family and rdtsc/rdtscp (host-dependent values), and x87 80-bit arithmetic (`float-size`; tbyte copies and moves translate as 8+2-byte compositions) | WG-6588 |
| Calls to imports and untranslated functions are the unhandled effect `ghidra.call` (403 translated valley functions); calling convention set by hand for scalar signatures; x86 float-to-int indefinite value vs the kernel's saturating conversion not tested | WG-6589 |
| Memory: one bytes buffer with a region table; a cross-region access is not detected | WG-6590 |
| The AppContainer denies volume-root and ancestor-directory queries; the JVM needs two patched JDK classes; Ghidra refuses a dot-prefixed project path | WG-6591 |
| No l2.link/l2.up objects emitted, the export is not stored as an object, no translator-rule mutation check | WG-6592 |

Other limits, stated and not filed separately: the oracle covers 29 scalar valley functions (458 cases), not the
2305 effect-free translated valley functions; the DIGEST of an export detects corruption, not forgery (a mutation that
recomputes it passes `roundtrip`; `check` catches changed instruction bytes against the image, only the agreement run
would catch a changed operation).
