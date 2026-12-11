# GPX1 and GPX2: the Ghidra P-code export (WG-6578, WG-6660)

`export/NoemaExport.java` (a Ghidra post-script) writes one ASCII text per binary; `GhidraPlugin/Export.lean`
decodes it. `GPX1` is the original format, with no section bytes. `GPX2` is identical except for the header line and
the `SECTIONDATA` lines of WG-6660, which carry each section's bytes as meaning; the exporter now writes `GPX2`. The
decoder accepts only the canonical text of either version: it re-encodes what it parsed and refuses unless the bytes
are identical, so any mutated line, byte, order or spacing is refused (a stray byte, a reordered line, a changed count).
A final `DIGEST` line holds the SHA-256 of every byte before it; it detects accidental corruption of the text. It is
not authenticity: whoever alters the text can recompute it.

## Meaning and claims

* Meaning (the dialect `ghidra-pcode`): per instruction, its address, length, bytes (`I`) and its raw P-code
  operations (`O`), exactly as the pinned Ghidra's SLEIGH language emits them for those bytes. The instruction bytes
  are checked against the PE image by `noema-ghidra check`. In `GPX2`, also each section's file-backed bytes
  (`SECTIONDATA`): the binary's own bytes at the section's addresses.
* Claims (Ghidra's analysis, kept for comparison, never meaning): function entries and the grouping of instructions
  into functions (`F`), function names, thunk flags, cross references (`X`), imports (`IMPORT`), section list.
* Never exported: decompiled C, recovered types, high P-code, comments, data typing.

## Lines

```
GPX1 | GPX2                                header line, the document version
TOOL ghidra <version>
LANG <language id> <compiler spec id>
OPTION <analysis option name> <0|1>        every boolean analysis option, sorted by name
USEROP <index> <name>                      CALLOTHER operation names of the language
BINARY <sha256 of the file> <image base hex>
SECTION <name> <addr hex> <size hex> <rwx> <i|u>      initialised / uninitialised
SECTIONDATA <index> <hex bytes | ->       GPX2 only: one per SECTION, in order
IMPORT <lib> <name> <addr hex | ->
FUNCTIONS <n>
F <entry hex> <name> <t|-> <body bytes>
I <addr hex> <len> <hex bytes>             one per instruction, ascending
X <to hex|-> <kind>                        references of the instruction
O <OPNAME> <out> <in>...                   raw P-code of the instruction, in order
E                                           end of instruction
DIGEST <sha256 hex>
END
```

## `GPX2` section bytes and versioning (WG-6660)

The header line is the version: `GPX1` or `GPX2`. The encoder follows the decoded document's version, so a `GPX1`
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

Varnodes: `C<hex>.<size>` constant, `R<hex>.<size>` register (offset into the language's register file),
`U<hex>.<size>` temporary, `M<hex>.<size>` memory (ram), `S<space>=<hex>.<size>` other space, `-` no varnode.

## Determinism

The analysis options are fixed by `export/NoemaOptions.java` (each switched-off analyzer is listed in the export as
an `OPTION` line); Ghidra runs single-threaded per file with a serial garbage collector. Two exports of the same exe
with the same pins are byte-identical (`pins.json`, `agreement/`).

## Running

`scripts/toolchain-ghidra.sh` builds the toolchain tree (Ghidra, JDK 25) from the verified downloads;
`scripts/ghidra-run.sh EXE NAME` runs the export under the sandbox launcher (AppContainer, 8 GB job memory cap, wall
limit). Two JDK classes are patched through `--patch-module` because the AppContainer denies `GetVolumeInformation`
on the volume root and directory listing of ancestor directories (see GAPS.md).
