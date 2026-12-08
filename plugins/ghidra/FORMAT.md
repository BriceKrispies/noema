# GPX1: the Ghidra P-code export (WG-6578)

`export/NoemaExport.java` (a Ghidra post-script) writes one ASCII text per binary; `GhidraPlugin/Export.lean`
decodes it. The decoder accepts only the canonical text: it re-encodes what it parsed and refuses unless the bytes are
identical, so any mutated line, byte, order or spacing is refused (a stray byte, a reordered line, a changed count).
A final `DIGEST` line holds the SHA-256 of every byte before it; it detects accidental corruption of the text. It is
not authenticity: whoever alters the text can recompute it.

## Meaning and claims

* Meaning (the dialect `ghidra-pcode`): per instruction, its address, length, bytes (`I`) and its raw P-code
  operations (`O`), exactly as the pinned Ghidra's SLEIGH language emits them for those bytes. The instruction bytes
  are checked against the PE image by `noema-ghidra check`.
* Claims (Ghidra's analysis, kept for comparison, never meaning): function entries and the grouping of instructions
  into functions (`F`), function names, thunk flags, cross references (`X`), imports (`IMPORT`), section list.
* Never exported: decompiled C, recovered types, high P-code, comments, data typing.

## Lines

```
GPX1
TOOL ghidra <version>
LANG <language id> <compiler spec id>
OPTION <analysis option name> <0|1>        every boolean analysis option, sorted by name
USEROP <index> <name>                      CALLOTHER operation names of the language
BINARY <sha256 of the file> <image base hex>
SECTION <name> <addr hex> <size hex> <rwx> <i|u>      initialised / uninitialised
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
