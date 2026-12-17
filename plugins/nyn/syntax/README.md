# nyn syntax in the store (WG-6469)

Every `.nyn` source the valley needs, held losslessly in the Noema store at the text level: a lexer and an item cut
that keep every byte, one content-addressed object per top-level item, a skeleton object per file, printed back from
the store byte for byte, and links from function items to the NMIR functions they produce. Part of WG-6468 (Noema
absorbs nyn): at cut-over nothing in Noema reads the nyn codebase, and changes to nyn programs are made in this store.
The census of files is `CENSUS.md` (list: `census.tsv`).

## Parts

| module | what it is |
|---|---|
| `NynSyntax/Lex.lean` | the lexer of nyn's compiler (`modules/nyn-lexing`) over bytes: whitespace, line and nested block comments, identifiers, the 40 keywords, numbers, strings, runes, the 51 punctuators, unknown bytes. Every byte is in exactly one token; a bad file still lexes. |
| `NynSyntax/Tree.lean` | tokens grouped by `( )`, `[ ]`, `{ }` into nodes: `leaf kind text` and `branch kind kids`; printing is the concatenation of leaves. Grouping never rejects. |
| `NynSyntax/Parse.lean` | the cut of a file into items by nyn's statement rule (a top-level `;`, or the close of a body `{ }`, not an initialiser `T.{ }`; `else` and continuing operators glue on), and the classification of each item. |
| `NynSyntax/Keys.lean` | item keys `<module>#<name>`. |
| `NynSyntax/Census.lean` | reading a `build.nyn` (source directories, root module), import targets. |
| `NynStore/Model.lean` | the value-object types and the conversion to and from `DataVal`. |
| `NynStore/Link.lean` | item positions, the link rule, the link types. |
| `NynSyntaxMain.lean` | `noema-nyn-syntax`: `census`, `check`, `commit`, `print`, `link`. |

## Design

* **Lossless by construction.** A file is `gap`, then per item `attached ++ core ++ trailing`, then `tail`. The lexer
  covers every byte, the cut slices bytes, and the store holds the slices as token trees, so printing is concatenation
  and no layout, comment or odd byte needs a special case. The parser refuses nothing: text that is not a well-formed
  item is an `other` item and still prints.
* **One object per item, keyed by module and name.** `nyn.syn:<module>#<name>` (`objects_build`, `import a.b`, `impl A
  for B`, `module`, `#assert`; a file without a `module` header, a `build.nyn`, is `file:<path>`). A repeated name (an
  overload) is numbered `#2`, `#3` in file order. A key has no position in it, so moving an item or editing another
  one leaves its id alone. The item holds its kind, its name, the comments attached to it (the trivia after the last
  blank line before it), its tokens and the rest of its last line. The layout between items (blank lines, detached
  comments) is in the file skeleton, so a blank line edit changes the skeleton, not any item.
* **File skeleton.** `nyn.file:<path>` = the module and a list of `Gap bytes` and `Ref <item id>`. Printing a file reads
  the skeleton and each referenced item.
* **Token trees, not blobs.** A query walks kinds and children in the store (`nyn.kinds` names the kind codes). Items
  are classified (`fn`, `struct`, `enum`, `variant`, `union`, `interface`, `const`, `typed`, `inferred`, `import`,
  `module`, `impl`, `foreign`, `directive`, `tuple`, `statement`), but the inside of an item is bracket groups of
  tokens, not an expression tree; the meaning side (WG-6441..6443, the NMIR) owns semantics.
* **Links.** `link` reads the NMIR file of the renderer and, for each NMIR function, finds the item: `1` exact (module,
  written name and the position of the `fn` keyword agree), `2` by name only (position differs, meaning the source
  moved), `3` contained (closure or drop glue: the item whose text holds the span), `0` none. `nyn.link:<item key>`
  holds the meaning object's name (`nmir.nemora_render`) and, per NMIR function, its symbol, its index in the NMIR module
  and how it was found; `nyn.linkset:nemora_render` holds the counts and the symbols that match no item. The NMIR was
  not in this store when the links were made (WG-6442/6443 own its import), so the link names the function by symbol and
  index, which is how `nmir.<name>` addresses it.

## Commands

All program runs go through the sandbox (`scripts/rustmir-sandboxed.sh`, 8 GB cap, wall limit).

```
lake build noemanynsyntax
scripts/rustmir-sandboxed.sh noema-nyn-syntax --ro STAGING --rw out -- census --base STAGING --out census.tsv --md census.md
scripts/rustmir-sandboxed.sh noema-nyn-syntax --ro STAGING --rw out -- check  --base STAGING
scripts/rustmir-sandboxed.sh noema-nyn-syntax --ro STAGING --rw out -- commit --base STAGING --db out/nyn.db
scripts/rustmir-sandboxed.sh noema-nyn-syntax --ro STAGING --ro NMIRDIR --rw out -- link --base STAGING --db out/nyn.db --nmir NMIRDIR/nemora_render.nmir
scripts/rustmir-sandboxed.sh noema-nyn-syntax --ro STAGING --rw out -- print  --base STAGING --db out/nyn.db
```

`STAGING` is a copy of the nyn checkout's `tools/`, `engine/*/src` and `libraries/*/src` (the sandbox could not be
granted read access to one engine directory of the checkout itself, whose owner is another account, so the sources are
staged; the copy is byte for byte). `print` reads every file back from the store (reopened from the database) and
compares with the staged source.

## Measured (nyn commit 17f5709de, NMIR of the renderer written by nyn)

* Census: 10 programs, 599 `.nyn` source files (7,042,908 bytes) + 10 `build.nyn` + 10 `nyn.package`; 475 sources
  reached by imports from a root.
* Lexer: 609 files, 2,117,228 tokens, 0 unknown bytes. Round trip: 609 of 609 files and 7,052,201 bytes identical, through
  the lexer, through every item's token tree, and printed back from the store.
* Objects: 17,978 item objects, 609 file skeletons, 10 package texts, 1 kind table, 7 + 3 type objects, 2,619 link objects
  + 1 link set. Identical-content objects share one row: 17,473 new object rows from the first commit, 46,157,120 object
  bytes, database file 60.1 MB (61.7 MB with links). Source is 7.05 MB.
* Items by kind: fn 10,245; const 2,715; import 2,786; module 599; struct 1,398; statement 124; variant 44; enum 25;
  inferred 20; foreign 10; typed 10; directive 2. Keys numbered for a repeated name: 275 (overloads).
* Links (renderer): 2,862 of 2,878 NMIR functions have an item (2,622 exact, 240 contained, 0 by name only: the NMIR was
  made from these sources). The 16 without: 3 compiler-generated host entries (`nyn_program_init`, `nyn_program_step`,
  `nyn_program_state_size`) and 13 drop-glue functions with no source position. Of the function items, 2,619 of 2,619 in
  the files the renderer reaches are linked; 3,228 are in files the renderer compiles (609 sit in 16 unreached modules
  and have no NMIR function). 7,017 function items belong to files only the bake programs compile: no NMIR in Noema yet
  (WG-6470), so they carry no link.
* Not covered here: the semantics of the programs (WG-6441..6443, WG-6470) and the data and asset inputs of the bake chain.

## Data inputs (WG-6645)

The files the valley's programs read at run time, held beside the sources: the scenes, cameras and floor table of the
renderer, the art looks, the bake chain's textures and products (the export, the assets, the worlds with their paks)
and the golden-1 inputs. The census is `DATA-INPUTS.tsv` (one row per file, from `scripts/data-census.sh`; the notes
are in `CENSUS.md`).

| class | held as | format named by |
|---|---|---|
| `json` | `data.Json`: the file's token tree, each leaf holding the whitespace before it | the file |
| `text` | `data.Text`: exact bytes, the reason it is not structured | the census (`nyn.scene`, `nyn.ncam`, `nyn.names`, `tsv`, ...) |
| `bin` | `data.Bin`: exact bytes | the census (`pak`, `f32-grid`, `jpeg`, `png`, ...) |
| blob | `data.Blob`: size and sha256 of a file over the store limit (16 MiB, `--bin-limit`); its bytes stay on disk | the census |
| link | `data.Link`: the nyn items that read the file, with the rule and the literal count | |

Ids: `data.json:<root>:<rel>` and so on; `<root>` is a census name (`rho`, `nemora`, `target`, `inputs`, `plugin`), given
on the command line with `--root NAME=DIR`, so no checkout path is stored.

```
scripts/data-census.sh > DATA-INPUTS.tsv
scripts/rustmir-sandboxed.sh noema-nyn-syntax --ro STAGING --ro ROOTS... --rw out -- data-commit --base STAGING --db out/nyn.db --data DATA-INPUTS.tsv --root rho=DIR ... --out out
scripts/rustmir-sandboxed.sh noema-nyn-syntax ... -- data-print  --base STAGING --db out/nyn.db --data DATA-INPUTS.tsv --root ...
scripts/rustmir-sandboxed.sh noema-nyn-syntax ... -- data-query  --db out/nyn.db --look painted-valley --path palette.foliage
scripts/rustmir-sandboxed.sh noema-nyn-syntax ... -- data-query  --db out/nyn.db --id data.json:rho:assets/art-looks/painted-valley.v2.json --path palette
```

`data-query` prints one JSON line: the object, the path, the value's type and the value as JSON, for example
`{"object":"data.json:rho:assets/art-looks/painted-valley.v2.json","path":"palette.foliage","type":"string","value":"#4f7a2e"}`.

Links: rule 1 (a string literal in an item equals the file's path), rule 2 (a literal's file name equals the file's name),
rule 4 (the item is in the entry file `tools/<reader>/src/main.nyn` of a program that reads the file). Files no item or
program names are listed with the reason in `data-unlinked.tsv`. Blob hashes are checked with `sha256sum -c` outside the
sandbox (a blob's bytes are not in the store).

## Write back layer-3 edits (WG-7146)

On Windows, build `lake build noemanynsyntax noemasandboxdemo`. Use a store from this version of
`commit`, `data-commit` (package configurations), `nmir-objects` and `nmir3-commit`. Include each
program you want checked. Use the same compiler and host support tree as the original export.
The compiler must support `--emit-nmir`. The driver builds the Job Object launcher with gcc,
or takes `--joblaunch PATH` for an existing build of `plugins/nyn/tools/joblaunch.c`.

From the Noema root in PowerShell, with `$db`, `$rho` and `$nyn` pointing to the store, distribution
and compiler executable, respectively, run

```powershell
python plugins/nyn/syntax/scripts/edit.py --db $db --out ../edited-valley `
  --distribution $rho --compiler $nyn `
  --set valley_export 'engine.flora.species#oak' Genome.leaf_a.y 0.37 `
  --set valley_export 'engine.flora.species#oak' Genome.fan.0 7 `
  --set valley_export 'engine.flora.species#spruce' Genome.height 31.25 `
  --replace valley_export 'engine.flora.species#growth' f32 1.6 1.8
```

* `--set PROGRAM MODULE#FUNCTION RESULT.PATH VALUE` evaluates a function without user arguments on
  the kernel machine. Start the path with its return type. Use field names or zero-based array
  indices separated by dots. A scalar result takes just its type. Each candidate must leave all
  bytes outside the selected field unchanged in that result.
* `--replace PROGRAM MODULE#FUNCTION TYPE OLD NEW` changes the old scalar bit pattern in the stored
  layer-3 function body, including functions with parameters. Use the enclosing declaration's
  name for an anonymous function. The driver checks its stored containment link against the
  source file and rejects a literal shared by multiple candidate bodies. Nmir3 represents these constants as
  kernel u64 words. The complete edited definition must equal the re-lift of a single source
  change. If the same bits come from distinct tokens or unrelated kernel machinery, the driver
  refuses the request.
* Field edits run first in the order supplied, then body edits in their own order. Each uses the
  preceding candidate. All field requests are checked again together. Every edit needs a unique
  literal inside the selected function's exact source item. Values are booleans, nonnegative
  decimal integers or fixed-point decimal spellings for f32/f64. Arithmetic, a separate minus
  operator and changes to control flow have no inverse rule here.

The public entry point is `edit.py`. It takes a read-only SQLite backup, runs Noema's internal
`edit-stage` in an AppContainer and rebuilds each stored program whose file table names the
changed file. The compiler runs under Job Object resource limits with normal host access.
Use trusted inputs. The driver copies the distribution's host support files unchanged and never
runs the generated executables.

Choose a **new** output directory outside the distribution. It appears only after all rebuilt
NMIR files match the predictions byte for byte. It contains `store.db` for the next edit,
`source/` for the printed tree, `expected/` and `build/` for comparing modules, and `plan.json`
with the base and candidate snapshots, source sites, changed definitions and compiler output hashes.
An inlined definition may change even when a later assignment overrides its result. The comparison
covers stored programs and compiler outputs. Runtime behavior beyond the checked results needs
its own tests.
