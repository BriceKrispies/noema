import Noema.Layer2.Contract
/-!
# The `ghidra-pcode` dialect, layer 2 (WG-6578)

A binary analysed by Ghidra is one dialect of the layer-2 contract (`docs/plugins.md`). Its meaning is the raw P-code
of each instruction (SLEIGH semantics as the pinned Ghidra's language definition gives them). Everything else Ghidra
says (the functions it groups instructions into, references, imports, symbols, names) is a claim; decompiled C,
recovered types and high P-code are annotations and are never exported.

The constructs are the functions of the image: one object `ghidra.fn:<key>` each, with the key
`<first 16 hex digits of the image's SHA-256>:<entry address in hex>`: the image digest and the entry are the stable
name a binary gives a function (Ghidra's own names, `FUN_<address>` or a symbol, are claims and can change).

Layer 1 for this dialect is the binary's exact bytes and PE structure (`Noema.Pe`), not a syntax tree, so the dialect's
grammar is `pe`; the link of a construct points at the PE image object, and a construct without it is `Unlinked`
(`no-image`).

Deviation (WG-6662): `LOCK`/`UNLOCK` markers and the `XACQUIRE`/`XRELEASE` hints are dropped, translated as sequential no-ops under the rule
`ghidra-pcode.lock` — atomicity against concurrent threads is not modelled, and the claim for a function translated
this way is sequential step-for-step equivalence, the same claim level as every other translated function. The memory
operation a marker guards keeps its own P-code translation.
-/
namespace GhidraPlugin.L2

open Noema.Layer2

def dialect : Dialect :=
  { name := "ghidra-pcode"
    grammar := "pe"
    kinds := [ { name := "fn", typeId := "ghidra.Fn", idPrefix := "ghidra.fn:" } ]
    rules :=
      [ "ghidra-pcode.copy", "ghidra-pcode.int", "ghidra-pcode.bool", "ghidra-pcode.compare", "ghidra-pcode.shift",
        "ghidra-pcode.carry", "ghidra-pcode.convert", "ghidra-pcode.popcount", "ghidra-pcode.float",
        "ghidra-pcode.memory", "ghidra-pcode.flow", "ghidra-pcode.lock",
        "ghidra-pcode.simd" ]
    keys := "the first 16 hex digits of the image's SHA-256, a colon and the function's entry address in hex" }

end GhidraPlugin.L2
