# GPX1, GPX2 and GPX3: the Ghidra P-code export (WG-6578, WG-6660, WG-6664)

`export/NoemaExport.java` (a Ghidra post-script) writes one ASCII text per binary; `GhidraPlugin/Export.lean`
decodes it. `GPX1` is the original format, with no section bytes. `GPX2` is identical except for the header line and
the `SECTIONDATA` lines of WG-6660, which carry each section's bytes as meaning. `GPX3` (WG-6664) adds the `ORPHANS`
and `OB` lines below, which carry the instructions Ghidra grouped into no function; the exporter now writes `GPX3`. The
decoder accepts only the canonical text of any version: it re-encodes what it parsed and refuses unless the bytes
are identical, so any mutated line, byte, order or spacing is refused (a stray byte, a reordered line, a changed count).
A final `DIGEST` line holds the SHA-256 of every byte before it; it detects accidental corruption of the text. It is
not authenticity: whoever alters the text can recompute it.

## Meaning and claims

* Meaning (the dialect `ghidra-pcode`): per instruction, its address, length, bytes (`I`) and its raw P-code
  operations (`O`), exactly as the pinned Ghidra's SLEIGH language emits them for those bytes. The instruction bytes
  are checked against the PE image by `noema-ghidra check`. In `GPX2` and `GPX3`, also each section's file-backed bytes
  (`SECTIONDATA`): the binary's own bytes at the section's addresses. In `GPX3`, also each orphan instruction (`OB`
  blocks): an instruction in executable memory that no exported function contains, with the same `I`/`X`/`O` records.
  An orphan instruction asserts only its own address, length, bytes and raw P-code; its block is the maximal
  contiguous run it sits in, which the addresses already state, and claims no function entry.
* Claims (Ghidra's analysis, kept for comparison, never meaning): function entries and the grouping of instructions
  into functions (`F`), function names, thunk flags, cross references (`X`), imports (`IMPORT`), section list.
* Never exported: decompiled C, recovered types, high P-code, comments, data typing.

## Lines

```
GPX1 | GPX2 | GPX3                         header line, the document version
TOOL ghidra <version>
LANG <language id> <compiler spec id>
OPTION <analysis option name> <0|1>        every boolean analysis option, sorted by name
USEROP <index> <name>                      CALLOTHER operation names of the language
BINARY <sha256 of the file> <image base hex>
SECTION <name> <addr hex> <size hex> <rwx> <i|u>      initialised / uninitialised
SECTIONDATA <index> <hex bytes | ->       GPX2/GPX3: one per SECTION, in order
IMPORT <lib> <name> <addr hex | ->
FUNCTIONS <n>
F <entry hex> <name> <t|-> <body bytes>
I <addr hex> <len> <hex bytes>             one per instruction, ascending
X <to hex|-> <kind>                        references of the instruction
O <OPNAME> <out> <in>...                   raw P-code of the instruction, in order
E                                           end of instruction / block
ORPHANS <n>                                GPX3 only, after all F blocks
OB <start hex>                             GPX3 only, one per orphan block
DIGEST <sha256 hex>
END
```

## `GPX2` section bytes and versioning (WG-6660)

The header line is the version: `GPX1`, `GPX2` or `GPX3`. The encoder follows the decoded document's version, so a `GPX1`
document (whose `sectionBytes` is `none` — it has no section bytes at all, not zero-filled ones) re-encodes as
exactly the `GPX1` text it was decoded from, digest included in what the re-encoding must reproduce, and the pinned
`GPX1` export still round-trips. A `GPX2` document's `sectionBytes` is `some arr`, with `arr[i]` the bytes of
`sections[i]`.

`SECTIONDATA` rules, mirroring the `GPX1` discipline: exactly one record per `SECTION` line, in the same order, the
records immediately after the `SECTION` block and before `IMPORT` (the order the encoder prints), keyed by decimal
section index `0, 1, …` in that order; the bytes are lowercase hex like instruction bytes, and `-` stands for a
section with no file-backed bytes (there is no empty hex token). Any other count, order, index, case or spacing is
refused, as for every other line. The `DIGEST` covers the new lines: it hashes every byte before the `DIGEST` line,
`SECTIONDATA` lines included.

What the bytes are: the original file-backed bytes of the memory block, as the loader mapped them (the block's
`FileBytes`-backed source segments, in address order) — for a PE section, its raw data (`rawPtr`/`rawSize` in the
file, aligned as the loader aligns it; on the pinned `noema.exe` the aligned size is the raw size). The `SECTION`
size is the block's virtual size, which is often larger (for `.data`, much larger): the difference is virtual space
the loader zero-fills or leaves uninitialised, and it is not carried — no byte is invented, and a section with raw
size 0 carries `-`. Ghidra blocks that are not PE sections follow the same rule (`Headers` carries the file's header
bytes; a block with no file bytes, such as the analyser's `tdb`, carries `-`).

## `GPX3` orphan blocks and versioning (WG-6664)

A `GPX3` document's `orphans` is the list of its `OB` blocks in file order; a `GPX1`/`GPX2` document's is empty —
it has no orphan records at all, not zero orphans written out — and re-encodes as exactly the `GPX1`/`GPX2` text it
was decoded from, so the pinned `GPX2` export still round-trips byte-identically (digest included) and a `GPX2`
text without orphans remains valid. The exporter writes `GPX3`; the header line is the version throughout.

`ORPHANS`/`OB` rules, mirroring the `F` discipline: exactly one `ORPHANS <n>` line, immediately after the last
`F … E` function block and before the first `OB`, with `n` the decimal count of the `OB` blocks that follow it;
exactly `n` blocks, each an `OB <start hex>` line (canonical lowercase hex, like every address), then one or more
instructions in the same `I`/`X`/`O` shape as a function body, then the `E` line that ends the block. The `OB` start
is the address of the block's first instruction: the decoder refuses an empty block and a block whose first
instruction's address differs from its `OB` start. An `ORPHANS` or `OB` line in a `GPX1`/`GPX2` text is refused, as
is any other count, order, case or spacing deviation, by the same re-encoding check as every other line. The
`DIGEST` covers the new lines: it hashes every byte before the `DIGEST` line, `ORPHANS` and `OB` lines included.

What an orphan block is: a maximal run of listing instructions, each starting at the previous instruction's end,
in the file-backed range of an executable memory block (for a PE section, its raw data — on the pinned `noema.exe`
the `.text` raw range), whose address is in no exported function's body. Blocks are written in ascending start
order, instructions ascending, as the exporter enumerates the listing. An orphan instruction is meaning exactly as
a function instruction is; nothing in the block claims a function entry, a name, or a body.

Completeness: every byte of an executable block's file-backed range is then accounted for exactly once — covered
by a function instruction, covered by an orphan instruction, or in the complement: the ranges the document's
`SECTION`/`SECTIONDATA` locate and no `I` record covers, which are padding or data and assert no instruction
meaning. (The virtual tail beyond the file-backed bytes — loader zero-fill such as the end of `.text` — carries no
bytes and asserts nothing; only the file-backed range is searched.) To close the gaps the analysis left
undisassembled (the switch case bodies reachable only through a jump table), the exporter disassembles each such
gap on demand before writing any function record, seeded to a fixpoint. A flow-following stream stops at the
first unconditional transfer out of its own fallthrough (a jump or a return), leaving the following bytes — the
next case body, whose start is a known instruction boundary — undefined, so each gap is seeded at its start and
at every address an existing instruction references inside it, then every still-undefined segment of the gap is
reseeded at its start, and whole rounds repeat with the reference targets of the instructions just created
collected afresh, until a round creates nothing. A leading uniform padding run of a segment (0xCC of any length,
or 0x00 of length at least four, classified by content equality alone) is not seeded: the seed is the first byte
after the run, and a segment that is all padding stays in the complement. Only when that fixpoint has stagnated
does one further phase also seed every 16-byte-aligned address in a remaining gap whose byte is neither 0xCC nor
0x00, after which the basic rounds run again. Seeds are in address order, restricted to their gap, with flow
following; code analysis is disabled for the disassembly, so it creates instructions only — no function, no new
claim, and the pinned analysis options are unchanged (enabling switch/decompiler analysis instead would rewrite
the `F` claims themselves, which is exactly what an orphan block must not do). A seed inside an existing
instruction is skipped, and a seed at defined data jumps over that data unit. Bytes no seed disassembles stay in
the complement above.

Varnodes: `C<hex>.<size>` constant, `R<hex>.<size>` register (offset into the language's register file),
`U<hex>.<size>` temporary, `M<hex>.<size>` memory (ram), `S<space>=<hex>.<size>` other space, `-` no varnode.

## Determinism

The analysis options are fixed by `export/NoemaOptions.java` (each switched-off analyzer is listed in the export as
an `OPTION` line); Ghidra runs single-threaded per file with a serial garbage collector. Orphan enumeration is by
ascending address (seeds and blocks sorted), so it adds no nondeterminism. Two exports of the same exe
with the same pins are byte-identical (`pins.json`, `agreement/`).

## Running

`scripts/toolchain-ghidra.sh` builds the toolchain tree (Ghidra, JDK 25) from the verified downloads;
`scripts/ghidra-run.sh EXE NAME` runs the export under the sandbox launcher (AppContainer, 8 GB job memory cap, wall
limit). Two JDK classes are patched through `--patch-module` because the AppContainer denies `GetVolumeInformation`
on the volume root and directory listing of ancestor directories (see GAPS.md).
