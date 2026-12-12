# Writer-only exact write-back (WG-6796)

Status: design reviewed; the owner decided the one-way choices of section 9 on 2026-12-12 (recorded there). Nothing
here is built yet. Implementation is broken into child tasks of WG-6796 in the order of section 10.

## 0. The decision this note implements

Owner, 2026-12-12: "whatever path is just letting it roundtrip from codebase->store->codebase, we completely remove
that, and the only way to write it back is through the writer. Itll be more work but i want this thing to be very
sharp and exact. Like i want ingest ->store ->write to keep the diff the same, if it cant it needs to refuse and say
exactly why it cant."

Owner, same day, on everything that is not code: "Might have to have cases for comments id think? Or any other not
code nonsense, might need a design for that." Section 4 answers this.

So:

* There is one way out of the store and into source text: a **writer** per language (or per file format) that prints
  from the store's meaning (layer 3 and the layer-2 dialect constructs) and from typed, non-semantic **source facts**
  attached to that meaning.
* Every path that reproduces a file by copying stored bytes is removed (inventory, section 1; removal, section 7).
* **Exactness law:** for every file, `write(ingest(C)) == C`, byte for byte, or a refusal that names the file, the
  span, the node, the rule and the missing fact. No partial file and no "close enough" file is ever written.
* An edit and an unchanged file go through the same writer. Re-ingesting what the writer printed must give back the
  store it was printed from.

Terms. Layer numbers are VISION's (1 lossless source, 2 dialect, 3 shared kernel). A **construct** is a layer-2
object (`Noema/Layer2/Contract.lean`). A **node** below is any layer-2 node the writer prints: a construct or a node
inside one (an expression, a statement, a type annotation). A **fact** is a typed record of a source property that
carries no program meaning (layout, a comment, a literal's spelling). An **anchor** is the link from a fact to the
node it belongs to.

## 1. Inventory: every path that reproduces source from stored bytes

Read from the code at `master` d19f16c. Classes: **W** writes files or returns file bytes to a caller (a write path),
**G** a gate or check that prints stored bytes and compares them with the original, **I** an ingest-time trust check
(prints a tree the exporter just made, before storing), **A** an analysis that rebuilds source text from stored bytes
to read it, **S** the stored byte payloads every path above reads.

### 1.1 The stored bytes (S)

| Where | What holds bytes | Used for |
|---|---|---|
| `Noema/Layer1/Model.lean:13-21`, `typeObjects` 47-55 | `syn.Node.Token (kind, text : bytes)`, `syn.Node.Gap (text : bytes)`, `syn.Item.trailing : bytes`, `syn.Raw.bytes`, `syn.Config.bytes`, `syn.Node.Region.map` | the layer-1 tree: every byte of the file, in source order |
| `Noema/Layer1/Model.lean:122` `bytesOfObject?` | reads the bytes of a `syn.Raw` or `syn.Config` | the raw and config readers below |
| `Noema/Layer1/Ingest.lean:42`, `:48` | `rawD src reason bytes`, `configD kind src bytes` | a file with no trusted tree, a project configuration file |
| `Noema/Layer1/Source.lean:26` `sourceObject`; `Noema/Ingest/Repo.lean:40-42` `sourceOf` | `SourceDecl.bytes`: the exact bytes of every ingested file, beside path, mode, git blob id, SHA-256 | provenance; the checkout prints from it |
| `plugins/nyn/syntax/NynStore/Model.lean:54`, `:99` `itemBytes?`; `NynStore/Data.lean` text and blob objects | nyn items and file skeletons as bytes, data files as `text` or JSON trees with token bytes | nyn's layer 1 and data inputs (WG-6469) |
| `plugins/syntax/SyntaxMain.lean:216` (in `commit`, 146) | stores the source object (with bytes) and a `syn.File`, `syn.Raw` or `syn.Config` per file | the generic layer-1 ingest of every tree-sitter language |
| `plugins/rust/store/RustStoreMain.lean:146`; `plugins/rust/graph/RustGraphMain.lean:399-400` | source objects with bytes for Rust files | Rust layer 1 |
| `plugins/nyn/syntax/NynSyntaxMain.lean:319`, `:346-347` | source objects and `syn.Config` (`nyn.package`) with bytes | nyn layer 1 |

### 1.2 Printers

| Where | Class | What it does |
|---|---|---|
| `Noema/Layer1/Model.lean:259` `printNodeM`, `:300` `printNode`, `:304` `printFileM`, `:311` `printFile` | W (the core of every W and G below) | concatenates `Token` and `Gap` bytes in order, through `Ref` items (leading, core, trailing) and `Region` maps |
| `Noema/Layer1/Nsyn.lean:315` `printE`, `:332` `print` | W, I | the same over a decoded NSYN tree |
| `plugins/nyn/syntax/NynStore/Data.lean:205` `printNodeF`, `:211` `printTreeOf` | W, G | prints a stored JSON data tree from its token bytes |
| `plugins/nyn/syntax/NynSyntax/Print.lean` (`canon`, `NynSyntaxMain.lean:1358`) | W | the canonical nyn printer: drops layout and comments, prints every token "with its exact bytes" |
| `plugins/syntax/exporter/src/main.rs:844` (`decode`/print), `check` command (line 14 of the usage, compare at 1070-1081) | I | Rust-side print of a just-encoded NSYN blob, compared with the file |

### 1.3 Write paths (W)

| Where | What it writes |
|---|---|
| `Noema/Ingest/Repo.lean:71` `checkoutFiles`; `NoemaShell/Repo.lean:178` `writeCheckout`, `:188` `checkoutH`, RPC `checkout.print` (`:212`), `noema checkout` (`:274`) | a whole commit, byte for byte, straight from `SourceDecl.bytes`: no tree, no writer at all |
| `plugins/syntax/SyntaxMain.lean:321` `printBack` (`noema-syntax print --out`), 355-361 | every stored file through `printFileM`, or `bytesOfObject?` for raw and config files |
| `plugins/syntax/SyntaxLang/Seed.lean:200` `bytesOfPayload`, `:209` `compileFiles`; `SyntaxMain.lean:388` `seedExport`, `:458` `seedCompile` | the lossless seed (WG-6663): every layer-1 value as hex terms, compiled back through `printFile` |
| `plugins/nyn/syntax/NynSyntaxMain.lean:368` `printBack` (394-412, `--out` writes) | nyn files as skeleton gaps plus item bytes |
| `plugins/nyn/syntax/NynSyntaxMain.lean:763` `seedMake`, `:788` `seedExpand`; `NynSyntax/Seed.lean` (`L` records carry the original trivia bytes, `R` records whole files) | nyn's lossless and canonical seeds (WG-6480) |
| `plugins/nyn/syntax/NynSyntaxMain.lean:884` `itemCmd` (`noema-nyn-syntax item`) | an item's bytes from the store, to stdout |
| `plugins/rust/graph/RustGraphMain.lean:691` `printBack` (710) and `plugins/rust/store/RustStoreMain.lean:214` `printBack` (233) | Rust files through `printFile`, compared with the originals, `--out` writes them |

### 1.4 Gates and trust checks (G, I)

| Where | Class | What it checks |
|---|---|---|
| `Noema/Ingest/Repo.lean:83` `verifyStored`; `NoemaShell/Repo.lean:150` `verifyH` (171: stored bytes equal the blobs) | G | stored source bytes hash to the recorded SHA-256 and equal git's blobs |
| `noema-syntax print` (above) | G | the printed file equals `BASE/path`, and the source object's SHA-256 names those bytes |
| `noema-rust-store print`, `noema-rust-graph print` | G | printed Rust files equal the originals |
| `plugins/rust/graph/RustGraphMain.lean:389-397` (in `build`) | I | the file cut into items prints back to the file |
| `Noema/Layer1/Ingest.lean:26` `untrusted` (34: `print t != bytes`) | I | a tree is trusted only if it prints to the file; otherwise the file becomes `syn.Raw` |
| `plugins/syntax/exporter` `nsyn-export check` | I | encode, decode and print each file; compare bytes |
| `plugins/nyn/syntax/NynSyntaxMain.lean:643` `check` (lex concatenation), `:997` (a JSON data tree must print back), `:1084` `checkRowData` | I, G | nyn tokens concatenate to the file; data trees print to their files |
| `plugins/nyn/syntax/scripts/seed-check.sh` | G | a seed expands to the recorded snapshot |
| `plugins/data/oracle/check.sh` | G | the config decoders' "print-back must be ok" |
| `scripts/quarry-layer1.sh`, `scripts/ts-ingest.sh` stage 03 | (drive) | run `noema-syntax commit`, which stores the bytes; the print gate is run on top |

### 1.5 Analyses that rebuild text from stored bytes (A)

These do not write files, but they reproduce source from stored bytes in memory, so under the owner's rule
("whatever path") they go too.

| Where | What it reads the text for |
|---|---|
| `Noema/Layer1/Query.lean:35` `nodesText` | an item's size in bytes (prints it to count) |
| `NoemaShell/QueryMain.lean:51` `fileBytes` | resolves fact spans in `commit-facts` against the file's text |
| `plugins/sql/SqlQueryMain.lean:25-28` | the SQL analysis reads the stored file's bytes |
| `plugins/python/PythonPlugin/Link.lean:246` | line starts of a file, from `Layer1.print tree` |
| `plugins/nyn/syntax/NynSyntaxMain.lean:470`, `:504`, `:587`, `:1173`, `:1281` | nyn link, NMIR objects and field queries read item bytes and data-node text |

### 1.6 Not in scope (no source is reproduced)

* Codec round trips of exporter formats: `noema-ts roundtrip` (the TSX1 export), `noema-python roundtrip` (PYXB),
  `noema-csharp check`, `RustMir` codecs, `Noema/Persist/Roundtrip.lean`. They re-encode an intermediate form, not
  source text, and stay.
* `Noema/Lang/PrintObj.lean` `printFile` and `noema-lang fmt/show`: this is already a writer in this note's sense. It
  prints the Noema language from layer-3 objects and keeps only a candidate that reads back to the same objects. It is
  the precedent for the writer below, not a path to remove.
* `TypeScriptPlugin.JsTree.Tree.srcs` (`JsTree.lean:36`): the translation reads the original file (not the store) for
  operators the export does not record. Not a write path, but it means the meaning depends on source text the export
  leaves out. The TypeScript work below has the exporter emit those operators, so the dependency goes (section 8).

## 2. What the writer prints from

### 2.1 Inputs

A file is written from three things, all objects in the store:

1. **Meaning.** The layer-2 constructs of the file, with every node inside them (statements, expressions, patterns,
   type syntax, declarations), each node carrying its resolved names and types as the front end reported them, and
   the `l2.up` link to the layer-3 definition it translates to where there is one.
2. **Source facts.** Typed records of every source property that has no program meaning (section 4), each anchored to
   one node.
3. **The file record.** Path, git mode, encoding, byte-order mark, line-ending default, final newline, the order of the
   file's top-level nodes, and the SHA-256 of the original bytes (a hash, not the bytes).

The writer is a pure function `write : FileModel -> Except Refusal ByteArray`, one per language, plus the generic pieces
shared by all writers: the layout printer (fact-driven whitespace and line breaks), the parenthesis pass (precedence
and associativity per language, as data), name hygiene for new names, and the refusal record.

### 2.2 Why printing comes from layer 2 and not from layer 3 alone

Layer 3 cannot be the only input, and the note says so plainly because the decision text says "prints from the store's
meaning":

* **Translation forgets source form.** Many source forms give the same kernel term (`x += 1` and `x = x + 1`;
  `for...of` and an explicit iterator loop; a method and a function on a prototype). A writer from layer 3 alone
  would have to guess which one the source used. Guessing is what the owner has ruled out.
* **TypeScript erases types.** Type annotations, interfaces, type aliases, `declare`, overload signatures, `as`
  casts and the non-null `!` have no layer-3 image at all (`plugins/typescript/FORMAT.md`, "Refusals": "Type-only
  syntax is erased wherever it occurs"). They are layer-2 meaning: the checker reads them.
* **Most source does not reach layer 3 yet.** On Angular's `service-worker` package 1,775 runtime nodes translate and
  24,032 are refused (`docs/perf/WG-6711-angular-ingest.md`, tenth sample).

So the writer prints **layer-2 nodes**. Layer 3 enters in two ways: an edit made at layer 3 is lowered into layer-2
nodes before printing (section 6), and the `l2.up` link is what lets the meaning-level checks run on the result. The
one-way choice of what exactness requires from layer 3 is choice C1 in section 9.

For TypeScript this means layer 2 grows from today's two construct kinds (`ts.fn`, `ts.class`,
`TypeScriptPlugin/Layer2.lean`) into the whole checked AST of a file: every node the checker reports (the TSX1 export
already lists them, `TypeScriptPlugin.JsTree`), as typed nodes with symbol and type links.

### 2.3 Facts are typed, never a byte stream

Every fact has a type with named fields. No fact type, and no layer-2 node type, has a field of type `bytes` that holds
source text. Text that is content of the program is held as decoded values of the type the language gives it:

| Source text | Held as | Not held as |
|---|---|---|
| an identifier | the node's name (a string the front end resolved) | token bytes |
| a keyword, a punctuator | nothing: the node kind determines it | token bytes |
| a numeric literal `0x10` | the value (binary64 `16`) plus a spelling fact `{radix: 16, digits-case: lower, separators: [], ...}` | the text `0x10` |
| a string literal `'a\x41'` | the value (UTF-16 units `a A`) plus a spelling fact `{quote: single, escapes: [{at: 1, form: hex2}]}` | the text |
| whitespace | layout facts: counts of spaces, tabs and line breaks of named kinds | the gap bytes |
| a comment | a comment fact: its kind (`line`, `block`, `doc`), its body text decoded, its anchor and placement | the gap bytes |

**The test that separates a fact from a disguised byte copy:** every byte the writer emits is derived from a node
kind (keywords and punctuation), a meaning value (names, literal values), or a typed fact field, by the language's
printing rules. A fact may only **choose among the spellings the language allows for the same meaning**; it can never
supply text that changes the meaning. Two checks make this mechanical:

* **Consistency check per fact, at ingest.** A spelling fact is checked against its value: printing the value with the
  spelling and reading it back must give the same value. A spelling that would carry information the value does not
  determine (an arbitrary string) cannot be built, because the fact type has no field to hold it.
* **Audit rule `verbatim-write`** (section 7.3): no constant reachable from a writer may read a stored source byte
  payload.

The information in the facts plus the meaning is, by construction, enough to rebuild the file: that is what exactness
means. What changes from today is that every byte is accounted for by a named, typed property of a named node, so an
edit can move, keep or refuse each property, and a refusal can name what is missing.

### 2.4 Anchors

Every fact has exactly one anchor: `(node id, slot)`. The node id is stable across ingests (the layer-2 key plus a
path inside the construct, never a position or a table index, as the layer-2 contract already requires of keys). The
slot says where around the node the fact sits:

| Slot | Meaning |
|---|---|
| `before` / `after` | in front of the node's first token, or behind its last |
| `between(i)` | between the node's child `i` and child `i + 1` (or between a token the kind fixes and the next) |
| `inner-empty` | inside an empty body (`{ /* nothing */ }`) |
| `file-start` / `file-end` | on the file record, before the first or after the last top-level node |

A fact never anchors to a byte offset. Positions are recomputed by the writer.

## 3. The exactness law

### 3.1 Statement

For every ingested file `F` with original bytes `C(F)`:

```
write(model(F)) = C(F)          byte for byte, or
write(model(F)) = refusal(F)    with every field of 3.2 filled
```

* **Per file.** One file's refusal does not refuse another file.
* **No partial output.** A refused file writes nothing: no prefix, no file with a marker, no best effort. A run that
  writes a directory writes every file that passed, and a refusal list for the rest.
* **Checked at ingest.** Ingest runs the writer on the model it just built while the original bytes are in hand and
  compares. Agreement is recorded per file as `exact`, with the SHA-256. Disagreement is a refusal recorded with the
  file, at ingest time, and the file is marked not writable. The store never claims a file is writable without that
  comparison.
* **Checked again at write.** The writer's output is hashed and compared with the recorded SHA-256 before anything
  is written. A mismatch is a refusal (`writer.hash-mismatch`), never a written file. This catches a writer change
  that breaks exactness after ingest, without keeping the bytes.
* **Re-ingest check.** For a written file, ingesting the output again must give the same model (the same node ids,
  meaning and facts). For an unchanged file this follows from equal bytes. For an edited file it is the check that the
  edit was printed faithfully (section 6).
* **Counts.** Every ingest and every write reports: files, exact, refused, refused by rule name (sorted by count), and
  the first refusal of each rule with its location. Refusals are the coverage worklist, like the TypeScript census.

### 3.2 The refusal record

```
writer.Refusal = Refusal
  (file : str)                       -- path in the repository
  (span : Span)                      -- line:col-line:col and byte range in the ORIGINAL file, when known
  (node : str) (nodeKind : str)      -- the anchor node's id and its language kind ("ts.FunctionDeclaration")
  (construct : str)                  -- the enclosing layer-2 construct key, or "" for file-level
  (phase : str)                      -- extract | write | hash | reingest | edit
  (rule : str)                       -- the named rule, e.g. writer.ts.spelling.unrepresentable
  (missing : str)                    -- the fact or construct that is missing, in words a reviewer can act on
  (firstDiff : int)                  -- for hash and reingest refusals: the first differing byte, else -1
```

Printed one per line:

```
REFUSED src/fees/flags.ts 12:3-12:41 [480..518] ts.NumericLiteral node=ts.fn:src/fees/flags.ts:mask/body/2/init
  phase=extract rule=writer.ts.spelling.unrepresentable
  missing: numeric literal spelling "0B1010" (upper-case binary prefix) has no spelling fact field
```

Rule names are fixed strings registered per language, like the `js.refused.*` names of the translation. A refusal is
never "printed bytes differ" alone: if the writer's output differs from the original at ingest, the extractor failed to
capture a fact, and the refusal names the node whose printed range contains the first difference and the fact class
that would have been needed there (`missing: layout between child 2 and 3 of ts.CallExpression`).

## 4. Everything that is not program meaning

The owner's addition. Each class below is typed data with an **attachment rule** (which node it anchors to), an
**edit rule** (what happens when its anchor is edited, moved or deleted), an **exactness test**, and the **refusal**
when it cannot be placed. TypeScript is the worked language; the rules are general and each language plugin lists its
own instances (as VISION already requires: "Each plugin lists its language's layout- and comment-sensitive rules").

### 4.1 Comments

**Typed data.** `Comment (kind : line | block | doc | shebang-like) (body : str) (placement : own-line | end-of-line |
inline) (blankBefore blankAfter : int) (anchor)`. The body is the text between the delimiters, decoded. Delimiters are
derived from the kind. For block comments with an inner layout that matters (`/** ... */` with leading `*`), the body
keeps the lines and a `decoration` field records the leading-star style per line (`" * "`, `" *"`, none).

**Doc comments.** A doc comment (JSDoc `/** */` before a declaration, Rust `///`, C# `///`) is parsed into its tags
(`@param x`, `@returns`, `@type {T}`) where the language's tooling defines tags, and the parsed form is held, with a
spelling fact for anything the parse normalises. A tag that names a parameter links to that parameter's node, so a
rename of the parameter can carry into the tag.

**Is a JSDoc `@type` meaning?** Only where the language's front end reads it. In a `.js` file under `checkJs` the
checker takes types from JSDoc, so those tags are layer-2 type meaning, held as type nodes, with the comment form as
their spelling. In a `.ts` file the checker ignores JSDoc types, so they are documentation. The rule is mechanical:
the exporter reports, per tag, whether the checker consumed it.

**License headers.** A comment at `file-start` before the first node, held as a comment on the file record with
`role: header`. Nothing special beyond its anchor: it does not move with the first declaration.

**Commented-out code.** A comment. Its body is text; it is not parsed as code. (Parsing it would assign meaning to
something the compiler never sees.)

**Attachment rule** (the same for every language, with per-language overrides as data):

1. A comment on its own line(s) attaches `before` the next node at the same nesting level, if there is one in the same
   block and no blank line separates them; with a blank line between, it still attaches `before` that next node but
   records `blankAfter`.
2. A comment at the end of a line attaches `after` the last node that ends on that line.
3. A comment between tokens of one node attaches `between(i)` of that node (`f(a, /* b */ c)`).
4. A comment that is last in a block attaches `after` the block's last node, or `inner-empty` for an empty block.
5. A comment before the first node of a file with a blank line after it is a header (`file-start`).

**Edit rule.**

| Anchor event | What happens |
|---|---|
| node unchanged | the comment prints where it was |
| node changed in place (its body edited, its name changed) | comments anchored to the node and to child nodes that still exist stay with them; comments anchored to child nodes the edit removed are orphaned (below) |
| node moved (reordered, moved to another file) | its `before`, `after` and inner comments move with it |
| node deleted | its comments are orphaned |
| orphaned comment | **refusal by default**: the edit must state a disposition for each orphan, `drop` or `keep-at (node, slot)`. An edit transaction that orphans a comment without a disposition is refused: `writer.comment.orphaned` |

Recommendation (choice C6): refuse orphans by default and require an explicit disposition. The alternative, dropping
comments of deleted nodes silently, is what most refactoring tools do and is exactly the kind of silent loss VISION
forbids. **Decided (owner, 2026-12-12):** an edit that deletes commented code is refused unless it says, per comment,
`drop` or `keep-at` a named node.

**Exactness test.** Ingest-time comparison as in 3.1; per comment, the re-ingest check gives the same comment at the
same anchor. Fixture per placement rule.

**Refusals.** `writer.comment.unanchored` (extract: a comment no rule places, e.g. between two tokens the node kind
fixes with no child slot), `writer.comment.orphaned` (edit), `writer.comment.body-not-text` (body is not valid text in
the file's encoding).

### 4.2 Directives and pragmas

A directive is a comment-shaped or string-shaped thing some tool reads. It is classified by who reads it:

| Directive | Who reads it | Held as | Edit rule |
|---|---|---|---|
| `// @ts-ignore`, `// @ts-expect-error`, `// @ts-nocheck`, `// @ts-check` | the TypeScript checker | a layer-2 **directive node** anchored `before` the node whose diagnostics it suppresses (or on the file record for `nocheck`/`check`), plus the comment's spelling | moves with its node; deleting the node orphans it (refusal like a comment); the re-ingest check compares checker diagnostics, so a directive that now suppresses a different line is caught |
| `"use strict"`, `"use client"` (directive prologue) | the runtime (strict mode) or a bundler | a layer-2 **prologue node** of the function or file, with its quote spelling; strictness is meaning (layer 3 already treats modules as strict) | part of the function or file; never moves on its own |
| `/// <reference path= types= lib= />` | the checker (program graph) | a layer-2 **reference node** on the file record, linked to the referenced file or library | file-level; changes are layer-2 edits |
| `#!/usr/bin/env node` (hashbang) | the OS launcher, and the JS grammar since ES2023 | a field of the file record (`hashbang: str`) | file-level |
| `/* eslint-disable ... */`, `// prettier-ignore`, `// istanbul ignore next` | a tool Noema does not ingest | a comment with `role: foreign-directive` and the tool's name | moves with its anchor like a comment; the role is recorded so an edit report can say "this edit moves a lint directive" |
| `//#region` / `//#endregion` | editors | a comment with `role: region-marker`, paired | like comments; an edit that would unbalance a pair is refused (`writer.directive.region-unbalanced`) |
| `//# sourceMappingURL=...` | debuggers, bundlers | a comment with `role: source-map`, on `file-end` | file-level; when the file is a build output (4.5) the map is checked by rebuilding |

Rule for a new language: if the language's own toolchain changes its result because of the directive, it is a
layer-2 node; otherwise it is a comment with a role. The plugin lists its directives with a fixture each.

### 4.3 Layout and spelling

| Fact | Typed data | Anchor | Edit rule for new or changed nodes |
|---|---|---|---|
| whitespace between tokens | `Gap (items : List (spaces n | tabs n | break(kind)) )` where `kind` is `lf`, `crlf`, `cr`, `ls`, `ps`; comments are separate facts placed in the gap | `between(i)`, `before`, `after` | from the style profile (section 6.2) |
| blank lines | counted as consecutive breaks in a gap | same | profile |
| indentation | part of the gap after a break; additionally a per-file `indentUnit` (2 spaces, 4, tab) inferred for new lines | same; file record | profile |
| line endings | per break (above) and a file default | file record | file default |
| BOM | `bom : none | utf8 | utf16le | utf16be` | file record | kept |
| encoding | `encoding : utf8 | ...`; a file not valid in its encoding is refused (`writer.layout.not-text`) | file record | kept |
| final newline | `finalBreak : none | kind` and trailing gap | file record | kept |
| trailing commas | `trailingComma : bool` on each list node (arguments, parameters, array and object literals, type lists) | the list node | profile |
| optional semicolons | `semicolon : explicit | omitted` per statement; omission checked ASI-safe at write | the statement | profile; an omission that would change parsing is refused (`writer.ts.asi-unsafe`) |
| redundant parentheses | `extraParens : int` on an expression (required parentheses are derived from the precedence table and never stored) | the expression | none for new code |
| quote style | `quote : single | double | backtick` on a string literal | the literal | profile |
| escapes | `escapes : List (index, form)` where `form` is `simple` (`\n`), `hex2`, `hex4`, `codepoint` (`\u{..}`), `octal-legacy`, `line-continuation`, with letter case | the literal | none: new strings use the canonical escaping |
| numeric spelling | `radix`, `separators` (positions of `_`), `exponent` (form and case), `leadingZeros`, `trailingDot`, `fractionDigits` beyond the shortest form, `bigintSuffix` | the literal | canonical shortest spelling |
| template vs string | a different node kind when the meaning differs (tagged templates see the raw text, which is meaning); an untagged template with no substitutions is a string literal with `quote: backtick` | the literal | profile |
| declaration order | the order of children is part of every layer-2 node (it is meaning where evaluation order is observable, and a fact where it is not); the file record lists its top-level nodes in order | node, file record | a new node goes where the edit says; order is never re-sorted |
| file layout | path, mode (executable bit), and which file a construct lives in | file record | an edit that moves a construct across files names both files |
| type syntax spelling | `T[]` vs `Array<T>`, `{ a: T }` with `;` or `,` separators, optional `readonly` order: spelling facts on the layer-2 type node | the type node | profile |

**Exactness test** for every row: a fixture per row with the variations the language allows, ingested and written
back; plus the consistency check of 2.3 for spellings.

**Refusals.** `writer.layout.not-text`, `writer.<lang>.spelling.unrepresentable` (a spelling the fact type has no field
for: the fact type is extended, never bypassed), `writer.<lang>.asi-unsafe`,
`writer.layout.gap-unexplained` (bytes between tokens that are neither whitespace nor a comment).

### 4.4 Text the compiler never sees

| Case | Example | Options |
|---|---|---|
| inactive conditional compilation | C `#if 0`, C# `#if DEBUG`, Rust `#[cfg(windows)]` items on Linux | (a) ingest each configuration the project declares, so the inactive text of one is active meaning in another, and the file is written from the union with the conditions as layer-2 nodes; (b) hold inactive text as tokens without meaning (a syntax-level node tree: token kinds, names, literal values and spellings, but no binding or types), where the language requires inactive text to tokenise (Rust requires `cfg`-ed items to parse; C `#if 0` does not); (c) refuse the file (`writer.inactive.unconfigured`) |
| build-define dead code | Angular's `ngDevMode` branches, removed by a bundler | none needed: the TypeScript checker sees these, they are ordinary meaning |
| unreachable code | statements after `return` | ordinary meaning: the front end parses and checks it |
| TypeScript generally | | TypeScript has no preprocessor, so this class does not arise for the first language |

Recommendation (choice C7): (a) where the configurations are declared and enumerable, (b) only for languages whose
grammar forces inactive text to tokenise, (c) otherwise; decided as recommended (owner, 2026-12-12). Never hold inactive text as bytes: that is the byte copy the
decision removes, and it is the first place one would sneak back in.

### 4.5 Files that are not program source

| Class | Examples | Treatment (recommended) | Exactness law |
|---|---|---|---|
| structured data with a format plugin | `tsconfig.json` (JSONC), `package.json`, YAML, TOML, `Cargo.toml` | modelled: the decoded value (the data plugin's decoders, already checked against reference parsers, `plugins/data/oracle/check.sh`) plus the same fact classes as code: layout, comments (JSONC, YAML, TOML), key order, string and number spellings, duplicate keys as an explicit list | per file, empty diff or refusal; today's `syn.Config` bytes are replaced by this |
| lockfiles | `pnpm-lock.yaml`, `package-lock.json`, `Cargo.lock` | the same data writers (they are YAML, JSON, TOML); their meaning (resolved versions, integrity hashes) is queryable data | per file |
| prose with a grammar | `README.md`, docs in Markdown | modelled: the document tree (headings, paragraphs, lists, code blocks, links) with text runs as content values and spelling facts (`#` vs underline headings, `*` vs `_`, list markers, hard-break forms); code blocks are regions handled by their language's plugin or held as text content | per file |
| plain text | `LICENSE`, `.txt`, `.gitignore`-style line formats | modelled as a list of lines (decoded text) plus line-ending and final-newline facts; formats with a known line grammar (`.gitignore`, `.editorconfig`) get it | per file; a file that is not valid text in its encoding is refused |
| binary assets and opaque files | images, fonts, `.wasm`, archives, any format no plugin understands | see choice C4 | see C4 |
| generated files | build outputs checked in (`dist/`, generated `.d.ts`, generated parsers) | if the generator is ingested: a build output, reproduced by running the build from the store and compared (VISION's second fidelity level), not printed by a writer; if not: treated as its format's ordinary source | rebuild agreement, or per file as source |

For plain text the writer is close to printing the text itself. That is correct, not a loophole: the meaning of a
text file is its text, held as a decoded string value with typed line structure, and the audit rule still holds (no
stored byte payload is read). It stops being acceptable the moment a format that has structure is held as plain text
to avoid writing its writer; the census lists every file held as plain text with its extension so that is visible.

**Opaque files (choice C4).** Options:

* (a) **Refuse.** No writer, so the file is refused at ingest (`writer.no-model <format>`) and only its path, mode and
  SHA-256 are stored. The store cannot reproduce it. Every report counts these files under their own heading.
* (b) **A byte-buffer value with an explicit "opaque" class.** VISION already makes byte buffers a core primitive
  ("byte buffers that stay bytes"). The file's meaning is declared to be a byte buffer; the writer prints the buffer.
  This is a copy of bytes by definition, so the audit rule would have to exempt exactly one writer, and reports would
  count these as `opaque`, never as `exact`.
* (c) A format plugin per binary format (PNG chunks, Wasm sections, fonts) with its own exact writer, as for text.

Recommendation: (a) by default, (c) for a format when Noema needs its meaning (Wasm is the obvious first). (b) only
if the owner wants whole-repository reproduction to include assets before their format plugins exist; if chosen, it
must be a separate value class that never counts towards "exact" and is listed in every report.

**Decided (owner, 2026-12-12): (a).** Binaries and unknown formats are refused; their path, mode and hash are stored;
format plugins come later. A plain-text file's decoded text is content the writer emits.

## 5. The writer for one language, in parts

| Part | Shared or per language | What it does |
|---|---|---|
| node printer | per language (rules as data where possible: keyword and punctuation per node kind, child order, separators) | prints a node from its kind, children and meaning values |
| spelling printers | per language | literal value plus spelling fact to text; the inverse reader is the language's own literal reader, used for the consistency check |
| layout printer | shared | turns gap facts and the style profile into whitespace and line breaks; places comment facts |
| parenthesis pass | shared, with a precedence table per language | inserts required parentheses; adds `extraParens` |
| name hygiene | shared, with reserved words per language | fresh names for new bindings (edits only) |
| refusal reporting | shared | the record of 3.2 |
| exactness harness | shared | compare, first difference, attribution of the difference to a node and fact class |

`writers-and-translation.md` names the same shared printer and per-language style table for printing translated
code. This note makes that printer the only printer: an unchanged file is the case where every fact comes from
ingest; a translated or edited file is the case where some facts come from the profile.

## 6. Edits

### 6.1 The path

1. The edit is made where the meaning lives (`multi-level-ir.md`, "Edit at the lowest level that holds the meaning"):
   a layer-2 edit on the node, or a layer-3 edit on the definition.
2. A layer-3 edit is lowered to layer-2 nodes by the dialect's **inverse rules**: for each translation rule that made
   the old definition, the rule that prints a kernel term back as the language's form. Where the old node and the
   new term still match a rule's pattern, the old node is kept and only the changed children are replaced, so their
   facts survive. A kernel term no inverse rule covers is a refusal (`writer.<lang>.lower.unsupported`, naming the
   term's constructor). This is the same rule set as `writers-and-translation.md`'s lowering rules, with the source
   language as the target.
3. Facts are carried: facts anchored to nodes the edit keeps stay; facts anchored to removed nodes are orphaned and
   need a disposition (4.1); new nodes have no facts and take the style profile.
4. The writer prints the file. Bytes outside the changed nodes' ranges are equal to the original's, because the same
   facts and the same nodes produce them. This is checked, not assumed: the harness compares the unchanged prefix and
   suffix ranges with the recorded hashes of the original's top-level nodes.
5. **Re-ingest check:** the printed file is ingested again; its model must equal the edited model (node ids, meaning,
   facts). A mismatch refuses the edit (`writer.reingest.mismatch`, with the first differing node), and nothing is
   written. This catches a printer that prints something that parses differently (an ASI hazard, a precedence error,
   a name capture).
6. Meaning-level checks as `multi-level-ir.md` already states: the changed definitions are translated again and
   compared with the edit's intent.

### 6.2 Style for new code (choice C5)

Where a new node needs a fact the edit did not give:

| Option | How | Strength | Weakness |
|---|---|---|---|
| (a) inherit from neighbours | the nearest sibling of the same kind in the same block, then the enclosing construct | local consistency with no global model | can pick an outlier; two inserts in different places can differ |
| (b) project style profile | derived at ingest per repository (and per directory where styles differ): for each fact class and node kind, the most frequent value with its count; stored as an object; edits read it | one answer per question, queryable, recorded with evidence | a majority can be wrong for one file that has its own style |
| (c) the project's declared formatter configuration | `.editorconfig`, `.prettierrc`, `rustfmt.toml` as data, interpreted by a per-format rule set | what the project itself says it wants | needs a model of each formatter's behaviour; a declared config the files do not follow is common |
| (d) one canonical style per language | fixed, like the nyn canonical printer | simplest | foreign to the file it is inserted into |

Recommendation: (b) with (a) as the first lookup: a file-level profile first (the file's own majority), then the
directory, then the repository; the neighbour rule only for facts that are positional (indentation depth, blank lines
before a sibling). (c) later as an input to (b) where the project declares one and its files follow it (the profile
records disagreement). (d) only for files with no facts at all (newly created files with no neighbours).
Decided as recommended (owner, 2026-12-12).

## 7. Removal plan

### 7.1 What replaces each path

| Path (section 1) | Replacement |
|---|---|
| `printNodeM`, `printNode`, `printFileM`, `printFile`, `Nsyn.print`, `printE`, `printNodeF`, `printTreeOf` | deleted; the writers |
| `checkoutFiles`, `checkout.print`, `noema checkout` | the same command, implemented as: for each census entry, the writer of its language, refusals listed, nothing written for a refused file |
| `noema-syntax print`, `noema-rust-store print`, `noema-rust-graph print`, `noema-nyn-syntax print` | one command `noema write --db DB --repo R [--out DIR]` that runs the writers and reports exact and refused counts; the per-plugin print commands go |
| `SyntaxLang.Seed` (lossless seed), nyn `seed make/expand` (`L` and `R` records) | a seed is the writer's input (layer-2 nodes, facts and file records) in a compact form; expanding it is running the writers. The canonical seed is the same input with the facts left out, printed with the canonical profile, still subject to VISION's "canonical only where proven" |
| nyn `canon` (token bytes, canonical layout) | the nyn writer with the canonical profile |
| `noema-nyn-syntax item` | prints an item through the nyn writer |
| `Ingest.untrusted` (`print t != bytes`), `nsyn-export check`, `RustGraphMain` cut-file check, nyn `check` and JSON print-back checks, `check.sh` print-back | the ingest-time exactness check of 3.1 (writer output against the bytes in hand); the parser trust question becomes "did extraction explain every byte", answered by the same comparison |
| `verifyStored`, `verifyH` (stored bytes equal the blobs) | the recorded SHA-256 and git blob id equal git's (no bytes needed); `noema write` with `--verify` re-hashes the writer output |
| analyses of 1.5 (`nodesText`, `fileBytes`, SQL, Python line starts, nyn link and field queries) | read the layer-2 nodes and facts (spans and sizes are derived by the writer's position map, section 7.2), or, at ingest only, the original file in hand |
| `syn.Raw` (a file with no trusted tree) | a refusal at ingest with the parser's reason (`writer.no-model` or `extract.parse-error`), per choice C4 |
| `syn.Config` | the data-format model (4.5) |

### 7.2 What layer 1 keeps (choice C2)

Options:

* (a) **Keep the NSYN trees and the source bytes**, and forbid writers to read them (audit only). Cheapest. Two copies
  of the truth (trees for queries, facts for writing) can drift, and the byte path is one import away.
* (b) **Layer 1 becomes the facts.** Layer 1 holds the file records (path, mode, encoding, BOM, line-ending default,
  the original's SHA-256 and git blob id), the source facts of section 4, and the anchors into layer 2. Token text and
  gap bytes are not stored. `SourceDecl.bytes` is removed from the source object (provenance stays: repository,
  commit, path, mode, blob id, SHA-256). Spans for queries come from a **position map** the writer computes (node id
  to line, column and byte range in the written file), cached as a derived object.
* (c) (b), plus a cold archive of the original bytes of **refused** files only, unreachable from any writer, kept so a
  refused file can be re-ingested when its writer improves without going back to the repository.

Recommendation: (b). It is the only option in which "no code path reproduces source by copying stored bytes" is true
of the data and not only of the code. Its cost is real: a refused file cannot be reproduced from the store at all
until its writer covers it (re-ingest from the repository is the way back), and every query that reads token text
today moves to layer 2. (c) is a reasonable compromise if the owner wants refused files to stay recoverable from the
store alone; the archive must then be outside the object model the writers see, and the audit forbids reading it.

**Decided (owner, 2026-12-12): (b).** No source bytes at all in the store.

The parse tree of a tree-sitter grammar is still used **during** ingest, to find tokens, gaps and comments for
languages whose front end does not export them. It is an ingest input, like the file bytes, and is not stored.

### 7.3 The audit rule that refuses reintroduction

New rule `verbatim-write` in `NoemaShell/Audit.lean`, alongside `io`, `unsafe-ref` and the others:

* **Denied constants** (per (b) these mostly no longer exist; the list guards against their return): any accessor of a
  source byte payload: the `bytes` field of `Noema.Ingest.SourceDecl` (if kept under (a) or (c)), constructors and
  pattern matches on `syn.Node.Token`/`Gap` byte fields, `bytesOfObject?`, `itemBytes?`, `Nsyn.decode` outside the
  ingest modules, and any constant a plugin tags `@[source_bytes]`.
* **Writer roots**: every constant of type `Writer` (the writer interface), every shell method that writes files or
  returns file text (`checkout.print`, `noema write`, seed expansion), registered in a list the audit checks for
  completeness (a module that calls `IO.FS.writeBinFile` on a path derived from a census entry must be a registered
  root).
* **The check**: no constant transitively reachable from a writer root mentions a denied constant. Violations are
  reported with the path from the root to the denied constant.
* **Negative fixture** in `NoemaAuditFixture`: a writer that reads `SourceDecl.bytes`; `scripts/audit-fixture.sh`
  expects the rule to fire.
* **Data side**: a store-level check (`noema-audit store` or part of `noema write --verify`) that no object of a fact or
  layer-2 type holds a `bytes` field, so a plugin cannot store source text in a field the type system calls something
  else. Fact types are declared through one constructor that rejects `bytes` fields; the few legitimate byte fields
  (a byte-string literal's value in a language that has them) are typed as that language's value, and the consistency
  check of 2.3 applies.

## 8. First language: TypeScript

### 8.1 What exists

* **Layer 1:** tree-sitter `typescript` and `tsx` grammars through `nsyn-export`; every byte held as tokens and gaps;
  the verbatim print gate passes.
* **Checker export (TSX1):** every node of the checked AST in pre-order with its parent, kind, span, symbol and type,
  literal texts (`TEXT`), files, imports and exports, diagnostics (`plugins/typescript/export/tsexport.cjs`,
  `TypeScriptPlugin/Export.lean`, `JsTree.lean`). It records no comments and no whitespace, and leaves out some
  operator tokens (the translation reads them from the source, `JsTree.lean:36`).
* **Layer 2:** two construct kinds, `ts.fn` and `ts.class` (`TypeScriptPlugin/Layer2.lean`); the query dialect
  `ts-syntax` (`Query.lean`) names functions from layer-1 trees. Not the whole AST.
* **Layer 3:** the JavaScript translation (`JsTranslate.lean`, 7,266 lines, and the library models) reaches functions,
  classes, members, closures and module initialisers within its subset; type syntax is erased by rule; everything
  outside is a named `js.refused.*` refusal (`FORMAT.md`, "Refusals" and the rounds after it).

### 8.2 What exact write needs, and what that means for coverage

Exact write of a TypeScript file needs: every checker node of the file as a layer-2 node (including type syntax and
module syntax), every token explained by a node kind or a fact, every gap explained by layout and comment facts, and
the file record. It does **not** need layer-3 translation under choice C1 (b). Coverage is then bounded by the export
and the fact extractor, not by `js.refused.*`.

Under C1 (b) (recommended):

* **TypeScript corpus fixtures** (`plugins/typescript/fixtures`: 56 fixtures, 82 `.ts` files; 69 of them have
  comments, 76 have type syntax; each fixture also has `tsconfig.json`, `cases.tsv`, `node.tsv`): all fixtures are
  programs the checker accepts, so once the layer-2 AST, the fact extractor and the writer cover the constructs they
  use, all 82 `.ts` files are in reach. The first refusals will be spelling and layout classes not yet modelled
  (escapes, numeric spellings in `literals-comma-nullish` and `string-raw`, tagged templates in `tagged-template`,
  comments between tokens). Each `tsconfig.json` needs the JSONC writer (4.5); the `.tsv` files are plain text.
  `corpus/web` (the Quarry web client, 1,187 lines of `.ts`) is in the same position.
* **A sampled Angular package** (`service-worker`: 54 files exported in the tenth sample, none refused by the
  export): exact write is reachable for every file the checker exported, independently of the 24,032 refused runtime
  nodes. The likely first refusals are decorators with arguments, JSDoc blocks with tags, license headers (every
  Angular file has one: a `file-start` comment), and `// @ts-ignore`-style directives.

Under C1 (a) (exact write only for files whose every construct reaches layer 3): from the tenth sample, functions 27 of
80, classes 19 of 56, members 49 of 307, module initialisers 1 of 28 translate in `service-worker`; a file is writable
only if all of its constructs translate, so few or none of the package's files would be writable, and most fixtures
with a deliberate negative case (several state that "its last case is the negative one") would refuse whole. Nothing
here was measured for this note; these are read from the existing reports.

### 8.3 Where the TypeScript facts come from (choice C3)

* (a) **The checker's own scanner**: extend `tsexport.cjs` to emit, per node, the leading and trailing trivia ranges
  (`ts.getLeadingCommentRanges`, `getTrailingCommentRanges`), every token including the operators it leaves out today,
  and the literal raw texts for spelling extraction. One oracle (VISION: "Prefer the language's own toolchain as the
  oracle"), node identities already match layer 2.
* (b) **Align the tree-sitter tree with the checker's nodes**: tokens and gaps from NSYN, meaning from TSX1, joined by
  span. Reuses existing code; two parsers can disagree (ASI, regex versus division, JSX), and every disagreement is a
  refusal to explain.

Recommendation: (a). The export grows, and the dependence of the translation on source text (`JsTree.srcs`) goes with
it. Decided as recommended (owner, 2026-12-12).

## 9. One-way choices for the owner

| # | Choice | Options | Recommendation | Decided (owner, 2026-12-12) |
|---|---|---|---|---|
| C1 | What exact write requires from layer 3 | (a) every construct of the file translated to layer 3; (b) the whole file as layer-2 nodes with facts, layer 3 where translated, and layer-3 edits only on translated constructs | (b) | **(b)**: print from the language layer (layer 2) plus typed facts; layer 3 where translated and for edits |
| C2 | What layer 1 keeps | (a) trees and bytes, audit only; (b) facts, file records and hashes, no bytes; (c) (b) plus a cold archive of refused files' bytes | (b) | **(b)**: no source bytes at all in the store, not even for refused files |
| C3 | Source of TypeScript facts | (a) the checker's scanner via the exporter; (b) alignment of tree-sitter and checker | (a) | **(a)** |
| C4 | Opaque files (binary, unknown formats) | (a) refuse, store hash only; (b) a byte-buffer "opaque" class, written but never counted exact; (c) a format plugin per format | (a), with (c) per format as needed | **(a)**: refused; path, mode and hash stored; format plugins later. A plain-text file's decoded text is content the writer emits (4.5) |
| C5 | Style of new code | (a) neighbours; (b) a derived style profile; (c) the declared formatter config; (d) one canonical style | (b) with (a) for positional facts; (c) later as an input to (b) | **as recommended** |
| C6 | Comments whose anchor is deleted | refuse unless the edit gives a disposition; or drop silently; or move to the nearest surviving node | refuse unless a disposition is given | **refuse**: an edit that deletes commented code is refused unless it says, per comment, `drop` or `keep-at` a named node |
| C7 | Text the compiler never sees | per-configuration ingest; token-level syntax nodes where the grammar forces tokenising; refusal | all three in that order; never bytes | **as recommended** |
| C8 | Order of removal | (a) remove every verbatim write path when the TypeScript writer lands; (b) remove each language's path when its writer lands | (a) for the write paths; ingest-time checks of other languages stay until their writer replaces them | **(a)** as recommended |
| C9 | Existing stores and content ids | (a) re-ingest every store under the new model; (b) a migration from stored trees | (a) | **(a)**: re-ingest, no migration |

C2 and C9 change the object model of layer 1 and of `SourceDecl`, which is core: they are kernel-adjacent changes and
are proposed here for that reason (BRIEF: each core change proposed to the owner first).

## 10. Dependency order of the implementation

Each step needs the ones before it. No durations. Each step is a child task of WG-6796 (key in brackets); the
Workgraph dependencies follow this order (steps 3 and 7 can start beside step 1).

1. **Core fact model and refusal record** (WG-6798). Typed fact types (section 4), anchors, file record, `writer.Refusal`,
   the `Writer` interface, the shared layout printer, the parenthesis pass with its table format, the exactness harness
   (compare, first difference, attribution). Pure, in `Noema/`.
2. **Audit rule `verbatim-write`** (WG-6799) with its negative fixture, run in report-only mode against the writer roots that
   exist (none yet), so step 6 lands into a rule that already exists.
3. **TypeScript exporter extension** (WG-6800) (C3 (a)): trivia ranges, all tokens, literal raw texts, directive consumption
   flags, JSDoc tag consumption.
4. **TypeScript layer 2 as the whole checked AST** (WG-6801), with stable node ids under the existing construct keys; `l2.link`
   and `l2.up` as today.
5. **TypeScript fact extraction** (WG-6802) at ingest (every token and gap explained or refused) and the **TypeScript writer**,
   with the ingest-time exactness check. Fixture per row of section 4.
6. **`noema write`** (WG-6803) (and `checkout.print` reimplemented on it) with counts and the refusal list; the re-ingest check.
7. **JSONC/JSON writer** (WG-6804) (tsconfig, package.json) and the plain-text writer, so whole fixture directories write.
8. **Removal for the write paths** (WG-6805) (C8): delete the printers of 1.2 and the write paths of 1.3, drop `syn.Raw`,
   `syn.Config` and `SourceDecl.bytes` per C2, re-ingest stores per C9, switch the audit rule to enforcing.
   Other languages refuse write with `writer.no-writer <lang>` from here.
9. **Acceptance runs** (WG-6806): the TypeScript fixtures, `corpus/web`, and one Angular package (`service-worker`): exact or
   refused per file, refusals counted and listed.
10. **Edit path** (WG-6807): the style profile (C5), comment dispositions (C6), layer-2 edits, then the inverse rules for
    layer-3 edits on translated constructs; the acceptance edit (one layer-3 definition changed, only its region
    changes, re-ingest reproduces the edited store).
11. **VISION.md** updated (section 12; done with this note under WG-6796), and the design notes that describe the verbatim printer
    (`multi-level-ir.md` "The writer", `writers-and-translation.md` "Today" and "Anatomy of a writer"): WG-6808.
12. **The other languages** (WG-6809), each: fact extraction, writer, removal of its ingest-time byte checks. Order by what
    unblocks most: nyn (Noema absorbs nyn, WG-6468; its lexer and canonical printer exist, and its lossless seed
    already stores trivia as a difference from the canonical printing, the closest existing thing to this design),
    then Markdown and the data formats (every repository has them), then Rust (macros: MIR is after expansion, so
    macro invocations need layer-2 syntax-level nodes for their token trees, which is the C7 (b) question again),
    then Python, C#, SQL.

## 11. Things in the decision that are not feasible exactly as stated

1. **"Prints from the store's meaning" cannot mean layer 3 alone.** Translation is many to one and TypeScript types
   are erased (2.2). Printing exactly needs the layer-2 form of every node. This note reads "meaning" as layers 2 and
   3 together, which VISION's three layers support; the owner confirmed it (C1, 2026-12-12).
2. **"No code path reproduces source by copying stored bytes" and plain text.** For files whose meaning is their text
   (prose, licences, `.txt`), any writer emits that text. The note treats decoded text values as content (allowed)
   and stored source byte payloads as copies (forbidden) (2.3, 4.5). The owner confirmed this reading (C4, 2026-12-12).
3. **Binary and unknown files.** A writer for a format Noema does not model is a byte copy by definition. Under the
   rule they are refused (C4 (a)); "produce the same codebase" then holds only for the files Noema models, and VISION's
   "Ingesting loses nothing" has to change to "loses nothing, or refuses by name" (section 12).
4. **Refused files are not recoverable from the store** under C2 (b), which the owner chose: VISION's lossless seed
   of a whole repository holds only if every file is writable; a refused file comes back only by re-ingesting it from
   its repository once its writer covers it.
5. **Existing evidence goes.** The current byte-identical gates (`noema-syntax print`, the Rust print commands, the
   nyn seeds and their recorded snapshot ids in `plugins/nyn/syntax/SEED.md`) stop being evidence when the printers
   are removed; for nyn and Rust there is no exact write-back between step 8 and their own writers (C8). If any nyn
   compile from the store (WG-6443) takes source text from layer-1 item bytes rather than from NMIR, it is a further
   verbatim path; this note did not find one among the call sites above, but the nyn work should confirm it before
   step 8.

## 12. VISION.md changes

Applied to `docs/VISION.md` with the owner's decisions (2026-12-12). The diff below is what was proposed; the applied
text follows it, with "Ingesting loses nothing, or refuses by name".

```diff
@@ What Noema is for
 2. **Produce the same codebase.** From the ingested objects, Noema reproduces the codebase:
-   - the source files, byte for byte;
+   - the source files, byte for byte, printed by each language's writer from the stored meaning and the
+     source facts attached to it, never copied from stored bytes;
    - the build outputs, identical to what the language's own toolchain makes from those files.
-   Ingesting loses nothing.
+   Ingesting loses nothing, or refuses by name: a file the writer cannot reproduce exactly is refused with
+   its file, span, node, rule and the missing fact, and nothing is written for it.

@@ Two levels of fidelity, both required
 | Level | What is held | What proves it |
 |---|---|---|
-| Text | A lossless syntax tree of every file, comments and layout included | Printing the tree gives the original bytes |
+| Text | Every non-semantic source fact of every file (layout, comments, directives, literal spellings, order,
+  file layout, line endings, BOM) as typed data attached to the meaning node it belongs to | The writer, printing
+  from meaning and facts, gives the original bytes; re-ingesting its output gives the same store |
 | Meaning | ... | ... |

-Each text node is linked to the meaning it produces, so a change made at either level can be shown at
-the other. A change to the meaning is printed back into source text in the language's own style.
+Each source fact is anchored to the meaning node it belongs to. There is one way from the store to source
+text: the writer (owner decision, 2026-12-12, WG-6796). An unchanged file and an edited file go through the
+same writer; an edit is printed in the language's own style, untouched regions reproduce exactly from the
+same data, and re-ingesting the written code must reproduce the edited store. No code path reproduces
+source by copying stored bytes; the audit refuses any that would.

@@ Three layers of representation
-| 1. Lossless source representation | Syntax trees with comments, formatting and directives; project configuration (build files, manifests); source provenance (repository, commit, path, hashes) | One shared object model; node kinds per language |
+| 1. Source facts | The non-semantic facts of every file (formatting, comments, directives, spellings), typed and anchored to layer-2 nodes; file records; project configuration as data; source provenance (repository, commit, path, mode, hashes; not the bytes) | One shared object model; fact kinds per language |

 Rules:
@@
-- Layer 2 to layer 3 is a stated translation per dialect ... a change made at layer 3
-  is carried back down through layer 2 and printed into layer 1 in the language's own style.
+- Layer 2 to layer 3 is a stated translation per dialect ... a change made at layer 3
+  is carried back down through layer 2 by the dialect's inverse rules and printed by the language's writer
+  with the facts of layer 1, new code taking the project's style.
+- A source file is written only by its language's writer. Exactness is per file: the written bytes equal the
+  original, or the file is refused by name; no partial or approximate file is ever written.

@@ Seeds
-... **By default a seed is lossless**: expanding it gives back every file at its original path with its original bytes, ...
+... **By default a seed is lossless**: it holds the writers' input (meaning, facts, file records), and expanding it
+runs the writers, giving back every file at its original path with its original bytes, ...

@@ Canonical form only where proven; positions are behaviour
-Noema can ingest any codebase, in any mix of languages: every file is stored losslessly and prints back to its
-original bytes. A file in a language no plugin understands is stored as exact bytes, marked not understood;
-nested languages (...) are regions handled by their own plugin or kept as bytes. ...
-... Otherwise the file is kept as its exact bytes, never "close enough".
+Noema can ingest any codebase, in any mix of languages: every file its plugins model is written back to its
+original bytes by its writer. A file in a format no plugin models is refused by name (its path, mode and
+hash are recorded); nested languages (...) are regions handled by their own plugin, or the host file is
+refused. ... Otherwise the file is written with its own facts, never "close enough".

@@ How an ingestor is built
-2. **Lossless syntax.** A parser that keeps every byte, stored as syntax objects.
+2. **Source facts.** The language's own scanner and parser explain every byte of a file as a node of its
+   meaning or a typed fact anchored to one; a byte nothing explains is a named refusal.
@@
 6. **Gates.**
-   - Text round trip.
+   - Exact write: the writer reproduces every file, or refuses it by name; re-ingesting the output gives the same store.
```

Section 4.5's treatment of opaque files and the "loses nothing, or refuses by name" wording follow C4 as decided.
