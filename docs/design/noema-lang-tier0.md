# The Noema language, Tier 0: the canonical clause form of every layer-3 object (WG-6693)

Build step 1 of `docs/proposals/noema-lang-synthesis.md` section 8 (owner decision recorded on WG-6688). Code:
`Noema/Lang/` (core), the tool `noema-lang` (`NoemaShell/LangMain.lean`), tests `NoemaTests/LangTest.lean`.

## Why it is core and not a plugin

`docs/plugins.md`: a plugin holds code for one codebase or one toolchain. This format covers every kind the kernel
defines (`SemObject`, 17 kinds) and nothing of any language or project, exactly as the store codec does, so it is part
of the core (`Noema.Lang`, pure, audited). It is the layer-2/3 clause family that `docs/design/native-seed.md`
("Where the layers go next", item 1) lists after the layer-1 family; `object(Id, Term)` is the same clause shape as
the seed's `object(id, term)`.

## The form

One clause per object, in object-id order, one line each:

```
object(eid.palette.len, defn(defDecl(0, arrow(adt(eid.Palette, []), [], int), fn(adt(eid.Palette, []), [], int, ...)))).
object('eid.spec.REQ-ASE-400', note('eid.spec.REQ-ASE-400', "...")).
```

The term grammar is the subset of Prolog of `docs/proposals/noema-lang-b.md` section 3.1 that the canonical form needs:
atoms (bare `[a-z][A-Za-z0-9_]*('.'[A-Za-z0-9_]+)*`, else `'quoted'`), decimal integers, `"strings"`, `f(args)` and
`[lists]`. No operators, no variables, no comments.

The mapping of values to terms is **derived from the Lean declarations** by `deriving NmTerm`
(`Noema/Lang/Derive.lean`), one rule for every type:

| Lean | term |
|---|---|
| constructor `c f1 .. fn` | `c(F1, .., Fn)`, constructor name in lower camel case; nullary: the atom `c` |
| structure `S f1 .. fn` | `s(F1, .., Fn)`, fields in declaration order |
| `List`, `Option`, pair | `[..]`, `none` / `some(X)`, `pair(A, B)` |
| `Nat`, `Int`, `UInt8..64`, `Char` | decimal (a `Char` is its code point); range-checked on reading |
| `Bool`, `String`, `Unit` | `true`/`false`, `"..."`, `unit` |
| `ByteArray`, `List UInt8` | `bytes("hex")` |
| a field of an identifier type (abbreviation of `String` named `...Id`: `ObjId`, `DefId`, `TypeId`, `EffId`, `PropId`, `MachineId`) | an atom |

`Noema/Lang/Kernel.lean` is a list of `deriving instance NmTerm for ...` over the kernel's types; it mentions no
constructor. A constructor added to a derived type (or a kind added to `SemObject`) is printable and readable when the
type is rebuilt, with no change to the printer or the reader (fixture: `LangTest.derivation`). A new *type* that an
existing type starts to use is one more name in that list, in dependency order; deriving refuses a field with no instance.
`Derive` supports non-parameterised, non-mutual types, occurrences of the type itself, `List` or `Option` of it, and
identifier fields; anything else is refused at derivation time with the field named.

The object model is not copied: reading builds the `SemObject` values the store holds, so equal text is equal object
and equal content id (`Noema.Hash.contentIdOf`), and `Noema.Hash.snapshotId` of the objects read equals that of the
store.

## Decisions taken inside the task

* **Comments are refused** (`%` outside a string): the store is the source and a dropped comment would be lost
  information (synthesis D8, `noema-lang-b.md` S9). Documentation is a `note`.
* **Normal form (`fmt`).** `noema-lang fmt` is parse, order by object id, print. Layout and clause order are normalised, objects
  are not touched. Text that is the printer's output is a fixed point; any other accepted text normalises to the
  same objects and the same ids (synthesis D8 option a).
* **Ids are atoms, not strings** (readability; `native-seed` writes ids as strings). A quoted atom is used for ids that
  are not of the bare shape (`'eid.spec.REQ-ASE-400'`). A string is never accepted where an id is expected.
* Reading is **all or nothing**: a refusal returns one `line:column` and no objects; the tool commits nothing at all
  (committing parsed objects through `txn.commit` is build step 2).
* **Duplicate ids** in one text are refused (position of the second).

## Cost

`Noema.Lang.Derive` imports `Lean` (it is a deriving handler), and `Noema.Lang.Kernel` imports it, so a program that
links the kernel instances links Lean's runtime modules. Only `noema-lang` and its test do; `Noema` and the shell
do not import `Noema.Lang`. The audit exempts `Derive` from the `io` rule only (`shellModules`); the instances it
generates are ordinary audited code (no `partial`, no `unsafe`).

## Tool

```
noema-lang print     --db DB [--out FILE]    head snapshot as clauses
noema-lang parse     --in FILE               objects per kind and the snapshot id, or `line:col: reason` and exit 1
noema-lang fmt       --in FILE [--out FILE]  normal form
noema-lang roundtrip --db DB [--out FILE]    print, parse back, compare every object, content id, snapshot id, and the text
```

Run it under the sandbox launcher (`plugins/syntax/scripts/sandboxed.sh noema-lang --ro DIR --rw DIR -- ...`). The
output of `print` is large (every `source` object carries its bytes as hex): measured 131,667,156 bytes for the 2,186
objects of the Quarry layer-1 store and 84,256,135 bytes for the 19,991 objects of the Eidovra spec store.
