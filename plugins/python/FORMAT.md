# The Python plugin: layers 1, 2 and 3 for CPython 3.10 (WG-6551)

Python is ingested at the three layers of `docs/VISION.md`:

| Layer | What is held | Produced by |
|---|---|---|
| 1 | the lossless tree-sitter tree of every `.py` file | `plugins/syntax` (grammar `tree-sitter-python 0.25.0`, WG-6475) |
| 2 | the `ast` tree and the code objects of the pinned interpreter, exact | `plugins/python/exporter/export.py`, decoded by `PythonPlugin.Blob` and `PythonPlugin.Ast` |
| 3 | kernel definitions | `PythonPlugin.Translate` and `PythonPlugin.Module`, with named refusals |

The meeting point with the language is its bytecode compiler under a pinned interpreter: "same results under the same
interpreter" (`docs/proposals/codebase-plugins.md`). Nothing about Python's meaning is re-implemented by hand: the
parse and the compile come from CPython, and the Lean side only decodes what it exported.

## The pinned interpreter

| | |
|---|---|
| version | CPython 3.10.6 (`tags/v3.10.6:9c7b4bd`, MSC v.1932, 64 bit), the version `corpus/CONTRACT.md` pins |
| executable | `C:/python/python.exe` |
| sha256 | `32ce1d2650ea8b9d394f5b8f94677d27888dccdc3713365bf903a8c465c9d776` |

`scripts/ingest.sh` stops when the executable's sha256 differs. Python is always run as `python -I` (no user site, no
environment, no script directory on the path), under the sandbox driver with an 8 GB memory cap and a wall limit
(`scripts/pyrun.sh`), from a staged runtime: `scripts/make-runtime.ps1` packs the pure-Python standard library into
`out/pyrt/python310.zip` (not committed) and writes `python310._pth`. The sandbox copies only the executable, the runtime
DLLs and the files it is given, so the install's `Lib` tree is not readable by the run. Extension modules a run needs are
staged next to the executable (`NOEMA_PY_STAGE`): `_sqlite3.pyd` and `sqlite3.dll` for the recorder, which imports the
corpus's real `tools/seed.py`.

`_csv` is not a file of this install's `DLLs` directory. This CPython links it into `python310.dll`: it is in
`sys.builtin_module_names`, and `csv` imports without any extension file (`records/provides.tsv`:
`module csv python _csv(built-in)`). Nothing about `csv` is refused for being unavailable.

## Layer 2: the PYX encoding

`export.py ROOT OUT` writes a bundle of every `*.py` under `ROOT`, sorted by relative path (UTF-8 bytes, forward slashes).
No path, clock or host name enters the bytes; files are compiled under their relative names, `dont_inherit`, optimisation 0.

```
bundle := "PYXB" version(=1) count (path(bytes) blob(bytes))*      sorted by path
blob   := "PYX1" version(=1) pyVersion(str) path(str) sourceLength value(ast.Module) value(code object)
value  := tag body
  0 None, 1 False, 2 True, 3 Ellipsis
  4 int     sign(0|1) magnitude(bytes, big endian, shortest)
  5 float   repr text            6 complex   repr text
  7 str     UTF-8 bytes          8 bytes
  9 tuple   count value*         10 list     count value*      11 frozenset  count value* (sorted by encoding)
  12 node   class(str) fieldCount (name(str) value)* attrCount (name(str) value)*    fields in `_fields` order, then `_attributes`
  13 code   17 values: argcount posonlyargcount kwonlyargcount nlocals stacksize flags co_code co_consts co_names
            co_varnames co_freevars co_cellvars co_filename co_name co_firstlineno co_lnotab co_linetable
numbers are unsigned LEB128 in shortest form; bytes and str are a length then the bytes
```

`PythonPlugin.Blob` reads only this canonical encoding and writes it back; `noema-python roundtrip` checks that every blob
and the bundle re-encode to identical bytes and that the blob's recorded version is `3.10.6` and its path is its entry's.
`PythonPlugin.Ast` is the typed view: the classes the translation covers have constructors, every other class stays as
`other class children`, so no node is dropped. It fails by name on a node it does not know.

Measured on the corpus (9 files, 1694 lines): the bundle is 960754 bytes, sha256
`79b1c6bd1346302d4e72499ef5f3706556d13b32abeb0cad68e04d0f5fa55b34`; exporting twice (and three more times during
development) gives the same bytes; 71452 values decode and the 9 blobs and the bundle re-encode identically
(`records/export.txt`).

## Layer 1 to layer 2: the links

`noema-python link BUNDLE NSYB KINDS` links the file's tree-sitter nodes to its `ast` nodes by identical span (line and
UTF-8 byte column, as `ast` reports `lineno` and `col_offset`) and by kind (`Link.kindClasses`, one tree-sitter kind to the
`ast` classes it can be). A node with no `ast` node of its own is part of its parent's construct for a named reason
(`Link.partReasons`: whitespace, comment, keyword or punctuation, block, grouping parenthesis, argument list, f-string
interpolation, and so on). A node that is neither is `unmapped`, and the command fails. The other direction is checked too:
every `ast` node with a position is matched by a tree-sitter node or has a named reason (`Link.astReasons`).

**Constructs** are the code objects: the module, each function, class body, lambda and comprehension. Key =
`<module path>:<qualified name>`, e.g. `tools/seed.py:fee_quote`, `tests/acceptance/support.py:Api.get`, with `#n`
(from 1, source order) when a file has several constructs of one qualified name (`<listcomp>#2`). Each code object is
matched to the `ast` node that defines it by `co_name` and `co_firstlineno`; an unmatched code object or definition is a
failure. The construct links down to the node that defines it (`function_definition`, `class_definition`, `lambda`, a
comprehension, the `module` root), how = exact.

Measured on the corpus (`records/link.txt`): 27875 tree-sitter nodes, 9022 linked to `ast` nodes, 18853 part of a parent
with a stated reason, 0 unmapped; 13940 `ast` nodes, every positioned one matched except 311 `FormattedValue` (CPython 3.10
positions an f-string's pieces at the whole string, so the tree-sitter `interpolation` has no node at its span) and one `If`
(an `elif` followed by `else`: the `ast` node spans the `else`, the tree-sitter `elif_clause` does not); 159 constructs
(`records/constructs.tsv`), each with its layer-3 outcome.

## Layer 2 to layer 3: translation

Definitions are named `python.<module path without .py, / as .>.<function>` (`python.tools.seed.fee_quote`). Their type is
the curried arrow of the parameter types to the result type. The rules are stated at the head of `Translate.lean` and are
exercised by the agreement run:

* `int` is the kernel `int`; `bool` and `str` likewise; a test (`if`, `not`, a conditional expression) takes Python's
  truth value (an int is true when not 0, a string when not empty);
* `//` and `%` only with a positive literal divisor, where the kernel's Euclidean `intDiv`/`intMod` equal Python's floor
  forms; other divisors are refused by name;
* `x & c` for a constant `c` (bits of `c >= 0`, or `-2^k`), exact for every integer; other bitwise forms are refused;
* `and`/`or` short-circuit, comparison chains, `k in D` and `D[k]` for module dictionary constants (a missing key fails with
  `KeyError`), module constants inlined, a block ends at its first `return`, a block that can fall off the end is refused.

Every other construct is a named refusal with its position: `stmt:For`, `expr:ListComp`, `call:attribute:decode`,
`name:global:X`, `type:unknown-param`, `param:default`, `module:ClassDef` and so on (`records/translate.txt`). A function is
translated only when every construct in it is covered and every parameter has a declared type. Declared types are an
input: `Module.signatures` states `fee_quote : (int, int, int, int) -> int`, and the recorder checks it against the function
CPython holds (the parameter names, no defaults, no annotations, and that every recorded result is exactly of type `int`).

On the corpus: 71 top-level functions, 1 translated (`tools/seed.py:fee_quote`), 70 refused by name. A refusal list names
every construct that blocks a function (no first-failure cut), so a function's list is its missing work.

## Library models: the census

`noema-python census BUNDLE PROVIDES` lists every call and every attribute use of the standard library and the builtins, with
a status. No Python library model exists yet: each item is a named refusal (`refused:effect:<class>` for files, process,
network, clock, threads, database and foreign calls; `refused:unmodelled:<library>` for pure libraries with no model;
`refused:receiver-type-unknown` for a method call on a value whose type is not inferred; `refused:dynamic-callee`). An item
no rule classifies is `UNCLASSIFIED` and fails the command. `plugins/python/agree/provides.py` records what the pinned
interpreter provides (the builtin names, and for each imported module its kind and the C modules its import pulled in).
On the corpus (`records/census.tsv`): 185 items, 66 of them standard library or builtins, 0 unclassified.

## Agreement with the pinned interpreter

`agree/record.py` imports the corpus's own `tools/seed.py` under the pinned interpreter and records, for every input,
`function TAB args TAB result type TAB result`: the four rows of the fee table in `corpus/CONTRACT.md`, then the product of
boundary values of every parameter (6 tool classes, 32 minutes, 5 tiers, 12 flags, up to 64-bit and beyond), 11524 inputs,
sha256 `d3c3b05acc0719ade883b7b5b065e3d5c48848935c1b3a7ecbf1654ee1a6f484`. `noema-python agree` applies the translated
definition on the reference machine to every input and compares: 0 disagreements, and the definition is well typed under
the kernel checker. A deliberately altered record line is reported (checked once, not kept as a test).

## Running it

```
cargo build --release --offline --manifest-path plugins/syntax/exporter/Cargo.toml    (once, the layer-1 exporter)
powershell plugins/python/scripts/make-runtime.ps1                                    (once, the staged runtime)
lake build noemapython
bash plugins/python/scripts/ingest.sh out/python/<fresh directory>
```

`ingest.sh` runs every program under the sandbox, stops at the first failed gate (pin, two identical exports, round trip,
link, census, agreement), and writes `records/`; the committed `plugins/python/records/` are two identical runs of it. It is
not part of `scripts/test.sh`.

## The layer-2 contract (WG-6476)

`Noema.Layer2.Contract` is on master and `PythonPlugin.Layer2` declares the dialect `python-ast` (audited by rule `dialect`):

* grammar `python`; construct kinds `module`, `function`, `class`, `lambda`, `comprehension`, all of the type `py.Construct`
  (`Module | Function | Class | Lambda | Comprehension (path : str) (qual : str) (line : int)`), object ids `py.construct:<key>`;
* key = `<module path>:<qualified name>[#n]`: a name CPython gives; `#n` (from 1, source order) separates equal qualified
  names in one file, the one ordinal in a key, because two lambdas on a line share a qualified name;
* `l2.link:python-ast:<key>`: one `Node` entry, the `syn.File` of the module (Python files are not cut into items), how = 1
  exact, span = the defining tree-sitter node's (columns from 1, bytes); the module construct links to the `module` root;
* `l2.up:python-ast:<key>`: `Defined` with `python.<module>.<function>` and rule `python-ast.function`; `Refused` with
  `python-ast.function` and the refusal names; `python-ast.module` for the statements outside functions;
  `python-ast.construct` for a class, a lambda, a comprehension and a function nested in another construct;
* rules: `python-ast.function`, `python-ast.module`, `python-ast.construct`.

`noema-python link` builds these objects for the corpus and runs `Noema.Layer2.conformsOne` on every construct against the
objects of the run: 159 constructs, 159 linked to a layer-1 node, 1 translated, 158 refused, 0 problems, 0 declaration
problems (`records/link.txt`).

What is not done: the objects are checked in memory, not written to a store (there is no Python store tool yet, as
`noema-rust-graph` is the Rust one); the per-node links (a tree-sitter node to an `ast` node) are a report, not objects,
because the contract links constructs, not nodes. Whether the `ast` nodes inside a function should be constructs of their
own, whether `#n` is acceptable in a key, and a store tool for the objects are questions for the owner (see the task report).
