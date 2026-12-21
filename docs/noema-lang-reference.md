# Noema language reference, generated (WG-6771)

Every table below is written by `noema-docs` from the code it describes and checked for drift (`lake exe noema-docs`).
Do not edit between the markers; change the code and run `lake exe noema-docs --write`. The narrative is `docs/noema-lang.md`;
the full tiers are `docs/design/noema-lang-tier0.md` and `docs/design/noema-lang-tier1.md`.

## Grammar

<!-- generated:grammar -->
Operators (priority, type), loosest first: `:=` 1200 xfx, `;` 1100 xfy, `::` 1099 xfx, `|` 1090 xfy, `->` 1050 xfy, `,` 1000 xfy, `=>` 995 xfx, `is` 700 xfx, `:` 200 xfy. Arguments and list items are read at 999. A clause ends with `.` and white space.

Declarators: `type` `def` `contract` `property` `note` `module` `derive` `entity`. Spec ids: `REQ-..` `AC-..` `TEST-..` `INV-..` `ADR-..` `SCN-..` `WP-..` `DEF-..`; implementation ids `type:name` `cmd:name` `qry:name` `err:name` `eff:name` `evt:name` `ui:name` `term:name`. A capitalised word is a variable; `$x` is `module.x`.
<!-- end generated -->

## Types

<!-- generated:types -->
Types: `int` `bool` `str` `unit` `u64` `u8` `u16` `u32` `i32` `i64` `i8` `i16` `u128` `i128` `char` `f32` `f64` `bytes`; `array(elem)` `tvar(i)` `arrow(dom, eff, cod)` `adt(name, args)`. Library sugar: `map(K, V)` `set(K)` `option(A)` `tuple(A1, .., An)` `ordering` (`tuple` takes 2 to 8 types).
<!-- end generated -->

## Clause forms

<!-- generated:clauses -->
| clause | reads as |
| --- | --- |
| `module eid.impl.` | the prefix `$x` stands for (`eid.impl.x`); no object |
| `type T(A) :: c1(f: Ty, Ty) \| c2().` | an algebraic type; a named field also writes the note `T#names` |
| `type T(A) :: .` | a type with no constructors |
| `def D :: Ty.` | the signature of `D`; the equations below give its body |
| `D(Pat, ..) := Body.` | one equation; patterns compile to nested `case` |
| `derive T :: [eq, cmp].` | the definitions `T#eq` and `T#cmp` |
| `entity w :: [of(Ty), in(Parent, [Path]), ..].` | an entity's home, key and code: the note `w#entity` and the members `w.lookup`, `w.exists`, `w.get`, `w.check`, `w.ids`, `w.all`, `w.count`, and with options `w.find`, `w.ordered` (`entity-queries.md`) |
| `contract AC-X :: Stmt.` | a protected claim: it must be proven (`decide`) to commit |
| `property AC-X :: Stmt.` | a claim that may be bounded-checked, unstated or a hole |
| `evidence(TEST-X, AC-X, Ev).` | evidence for a claim: `decide(Fuel)` or `bounded(Inputs, Fuel)` |
| `note T :: kind(..).` | a link note on `T`: satisfies, verifies, gate, surface, assumes, emit, doc, refused |
| `object(Id, Term).` | any object, in the Tier 0 clause form |
<!-- end generated -->

## Body forms

<!-- generated:body -->
| form | meaning |
| --- | --- |
| `lit(int(3))` | a literal: `int bool str unit u8 .. u128 i8 .. i128 char f32 f64 bytes` constructors |
| `ref(Id)  ref(Id, [Ty])` | a definition, with type arguments when it has parameters |
| `app(F, A, ..)` | application, curried |
| `con(T, [Ty], 'Ctor', [Arg])` | a constructor of type `T` (name or index) |
| `prim(P, [Arg])` | a primitive operation |
| `case(S, [[X, ..] => Body])` | one alternative per constructor, in constructor order |
| `fn(Self, X, Dom, [Eff], Cod, Body)` | a function value |
| `perform(Op, Arg)` | an effect operation |
| `fail(Ty, "msg")` | a structured failure |
| `hole(Ty, "reason")` | a stated gap: the commit passes, emission is refused |
| `refused(Ty, "code")` | a refusal: failure marked `refused:code` |
| `eq(Ty)` | the structural equality of a closed type, `Ty -> Ty -> bool` |
| `cmp(Ty)` | the structural order of a closed type, `Ty -> Ty -> ordering` |
| `X is V, Body` | let: `X` names `V` in `Body` |
| `( C -> T ; E )` | conditional chain, right-nested; a chain ends with an `E` arm |
| `X` | a variable (capitalised word); `_` is a wildcard pattern |
<!-- end generated -->

## Refusal codes

<!-- generated:refusals -->
| code | raised when |
| --- | --- |
| `lang.entity_code` | an `entity` code that is empty, starts with `err:`, `hole:` or `refused:`, or is not `<area>.<name>` |
| `lang.entity_cycle` | an `entity` whose parent chain reaches itself, or whose key path exceeds 8 keys |
| `lang.entity_home` | an `entity` path step that names no field, crosses a sum type without `as`, crosses a container without `at`, ends on a type `of` does not match; a home name that is a member name or used twice; a dotted word |
| `lang.entity_key` | an `entity` key that disagrees with its container, a set home whose `of` is not its key, a further home with another own key, `distinct` outside an array keyed by `field(f)` |
| `lang.entity_stale` | emission and the audit: a member of an `entity` family that is not the derivation of its stored declaration and the current types |
| `lang.entity_unique` | an `entity` `unique(A)` whose ancestor chain cannot be enumerated, or `order(..)` that is not an array of the own key |
| `lang.dangling_id` | a spec id (`REQ-..`, `AC-..`, `cmd:..`) is absent from the spec store |
| `lang.duplicate` | an id is written twice in one text |
| `lang.no_clause` | a definition has a signature but no equation |
| `lang.no_signature` | equations with no `def D :: Type` before them |
| `lang.no_structural_order` | `eq` or `cmp` of a type that is not derived, or of a function or `bytes` |
| `lang.note_schema` | a note kind that is not one of the fixed link notes, or a list note given a non-list |
| `lang.pattern_shape` | equations that overlap, miss a constructor, mix variable and constructor patterns, or bind a name twice |
| `lang.unknown_ctor` | a pattern or `con` names a constructor the type lacks |
| `lang.unknown_target` | a note names an id that is neither in the file nor in the store |
| `lang.unknown_type` | a type id that is neither in the file, the store nor the standard library |
<!-- end generated -->

## Commands and flags

<!-- generated:commands -->
| command | usage | does |
| --- | --- | --- |
| `noema-lang print` | `--db DB [--out FILE]` | the head snapshot of a store as Tier 0 clauses |
| `noema-lang parse` | `--in FILE` | read a Tier 0 text: counts per kind and the snapshot id, or `line:col: reason` |
| `noema-lang roundtrip` | `--db DB [--out FILE]` | print a store, read it back, compare every object and id |
| `noema-lang check` | `--in FILE [--db DB]` | read a Tier 1 file, its holes and gates; with `--db` also the kernel check |
| `noema-lang fmt` | `--in FILE [--out FILE] [--db DB] [--tier0]` | the canonical Tier 1 text (`--tier0`: the Tier 0 normal form) |
| `noema-lang commit` | `--in FILE --db DB --author A [--message M] [--authorize ID]...` | commit a file as one transaction |
| `noema-lang commit` | `--batch LIST --db DB --author A [--authorize ID]...` | commit every file named in LIST, loading the store once |
| `noema-lang show` | `--db DB --prefix P [--home H] [--out FILE]` | stored objects as Tier 1 text |
| `noema-lang gates` | `--db DB` | the Datalog gate audit of the whole store |
| `noema-lang holes` | `--db DB --root ID...` | refuse (exit 1) when a hole or refusal is reachable from a root |
| `noema-lang eval` | `--in FILE [--db DB] --root ID... [--fuel N]` | read a file against the store and run each root definition, of type `unit -> T`, on the reference machine: `ID = value`; exit 1 when one fails, gets stuck or runs out of fuel |
| `noema-lang std` | `[--out FILE]` | the standard library as Tier 1 text, checked to read back to the same objects |

| flag | argument | meaning |
| --- | --- | --- |
| `--db` | `DB` | the store (a SQLite file) |
| `--in` | `FILE` | the input text |
| `--out` | `FILE` | write the output here, not to standard output |
| `--author` | `A` | the author of a commit |
| `--message` | `M` | the commit message |
| `--authorize` | `ID` | an object id whose change the commit authorizes (repeatable) |
| `--tier0` |  | print Tier 0 clauses |
| `--prefix` | `P` | the object-id prefix to show |
| `--home` | `H` | the module prefix `$x` is printed against |
| `--root` | `ID` | a root definition for the emission check (repeatable) |
| `--batch` | `LIST` | a file listing one input file a line |
| `--fuel` | `N` | the step budget of `eval` (default 10000000) |
<!-- end generated -->

## Primitives

The kernel primitives, from `Noema.Prim` (`Noema/Core/Syntax.lean`): `prim(Name, [Arg, ..])`.

<!-- generated:primitives -->
| primitive | parameters | signature |
| --- | --- | --- |
| `intAdd` |  | `int, int -> int` |
| `intSub` |  | `int, int -> int` |
| `intMul` |  | `int, int -> int` |
| `intDiv` |  | `int, int -> int` |
| `intMod` |  | `int, int -> int` |
| `intNeg` |  | `int -> int` |
| `intLt` |  | `int, int -> bool` |
| `intLe` |  | `int, int -> bool` |
| `intEq` |  | `int, int -> bool` |
| `boolNot` |  | `bool -> bool` |
| `boolAnd` |  | `bool, bool -> bool` |
| `boolOr` |  | `bool, bool -> bool` |
| `boolEq` |  | `bool, bool -> bool` |
| `strAppend` |  | `str, str -> str` |
| `strEq` |  | `str, str -> bool` |
| `strLen` |  | `str -> int` |
| `strOfInt` |  | `int -> str` |
| `strLt` |  | `str, str -> bool` |
| `strByteLen` |  | `str -> int` |
| `strByteAt` |  | `str, int -> u8` |
| `strOfBytes` |  | `bytes -> str` |
| `strSlice` |  | `str, int, int -> str` |
| `u64Add` |  | `u64, u64 -> u64` |
| `u64Sub` |  | `u64, u64 -> u64` |
| `u64Mul` |  | `u64, u64 -> u64` |
| `u64AddChecked` |  | `u64, u64 -> u64` |
| `u64SubChecked` |  | `u64, u64 -> u64` |
| `u64MulChecked` |  | `u64, u64 -> u64` |
| `u64Lt` |  | `u64, u64 -> bool` |
| `u64Eq` |  | `u64, u64 -> bool` |
| `u64OfInt` |  | `int -> u64` |
| `u64ToInt` |  | `u64 -> int` |
| `iBin(op, w)` | IntOp, IntWidth | `u8, u8 -> u8` at `iBin(add, u8)` |
| `iUn(op, w)` | IntUnOp, IntWidth | `u8 -> u8` at `iUn(not, u8)` |
| `iCmp(op, w)` | NumCmp, IntWidth | `u8, u8 -> bool` at `iCmp(eq, u8)` |
| `iConv(src, dst)` | IntWidth, IntWidth | `u8 -> u8` at `iConv(u8, u8)` |
| `iOfInt(w)` | IntWidth | `int -> u8` at `iOfInt(u8)` |
| `iToInt(w)` | IntWidth | `u8 -> int` at `iToInt(u8)` |
| `charOfU32` |  | `u32 -> char` |
| `charToU32` |  | `char -> u32` |
| `charCmp(op)` | NumCmp | `char, char -> bool` at `charCmp(eq)` |
| `fBin(op, w)` | FloatOp, FloatWidth | `f32, f32 -> f32` at `fBin(add, f32)` |
| `fUn(op, w)` | FloatUnOp, FloatWidth | `f32 -> f32` at `fUn(neg, f32)` |
| `fFma(w)` | FloatWidth | `f32, f32, f32 -> f32` at `fFma(f32)` |
| `fCmp(op, w)` | NumCmp, FloatWidth | `f32, f32 -> bool` at `fCmp(eq, f32)` |
| `fUno(w)` | FloatWidth | `f32, f32 -> bool` at `fUno(f32)` |
| `fExt` |  | `f32 -> f64` |
| `fTrunc` |  | `f64 -> f32` |
| `fOfInt(w)` | FloatWidth | `int -> f32` at `fOfInt(f32)` |
| `fToInt(w)` | FloatWidth | `f32 -> int` at `fToInt(f32)` |
| `fToIntSat(w, dst)` | FloatWidth, IntWidth | `f32 -> u8` at `fToIntSat(f32, u8)` |
| `fToBits(w)` | FloatWidth | `f32 -> u32` at `fToBits(f32)` |
| `fOfBits(w)` | FloatWidth | `u32 -> f32` at `fOfBits(f32)` |
| `bytesMake` |  | `int, u8 -> bytes` |
| `bytesLen` |  | `bytes -> int` |
| `bytesGet(k)` | MemScalar | `bytes, int -> u8` at `bytesGet(int(u8))` |
| `bytesSet(k)` | MemScalar | `bytes, int, u8 -> bytes` at `bytesSet(int(u8))` |
| `bytesSlice` |  | `bytes, int, int -> bytes` |
| `bytesConcat` |  | `bytes, bytes -> bytes` |
| `arrMake(t)` | Ty | `int, int -> array(int)` at `arrMake(int)` |
| `arrLen(t)` | Ty | `array(int) -> int` at `arrLen(int)` |
| `arrGet(t)` | Ty | `array(int), int -> int` at `arrGet(int)` |
| `arrSet(t)` | Ty | `array(int), int, int -> array(int)` at `arrSet(int)` |
| `arrPush(t)` | Ty | `array(int), int -> array(int)` at `arrPush(int)` |
| `arrSlice(t)` | Ty | `array(int), int, int -> array(int)` at `arrSlice(int)` |
| `arrFold(t, s)` | Ty, Ty | `array(int), int, arrow(int, [], arrow(int, [], int)) -> int` at `arrFold(int, int)` |
| `arrMap(t, s)` | Ty, Ty | `array(int), arrow(int, [], int) -> array(int)` at `arrMap(int, int)` |
| `arrFoldK(t, s)` | Ty, Ty | `array(int), arrow(int, [], arrow(int, [], int)), int, int -> int` at `arrFoldK(int, int)` |
| `arrMapK(t, s)` | Ty, Ty | `array(int), arrow(int, [], int), int, array(int), int -> array(int)` at `arrMapK(int, int)` |
| `arrEmpty(t)` | Ty | ` -> array(int)` at `arrEmpty(int)` |
| `callForeign(id, params, res)` | String, List Ty, Ty | ` -> int` at `callForeign("", [], int)` |

Parameter values, written as atoms: IntWidth: `u8` `u16` `u32` `u64` `i32` `i64` `u128` `i8` `i16` `i128`; FloatWidth: `f32` `f64`; IntOp: `add` `sub` `mul` `addChecked` `subChecked` `mulChecked` `div` `rem` `and` `or` `xor` `shl` `shr`; IntUnOp: `not` `neg`; NumCmp: `eq` `ne` `lt` `le` `gt` `ge`; FloatOp: `add` `sub` `mul` `div` `min` `max`; FloatUnOp: `neg` `abs` `sqrt`; MemScalar: `int(w)` `float(w)`.
<!-- end generated -->

## Standard library

The `std.*` definitions and types of `Noema.Stdlib`, visible to every file.

<!-- generated:std -->
60 types and 330 definitions.

| type | constructors |
| --- | --- |
| `std.Map(A, B)` | `Mk(array(tuple(A, B)))` |
| `std.Option(A)` | `None() \| Some(A)` |
| `std.Ordering` | `Lt() \| Eq() \| Gt()` |
| `std.Result(A, B)` | `Ok(A) \| Err(B)` |
| `std.Set(A)` | `Mk(array(A))` |
| `std.Tuple2(A, B)` | `Mk(A, B)` |
| `std.Tuple3(A, B, C)` | `Mk(A, B, C)` |
| `std.Tuple4(A, B, C, D)` | `Mk(A, B, C, D)` |
| `std.Tuple5(A, B, C, D, E)` | `Mk(A, B, C, D, E)` |
| `std.Tuple6(A, B, C, D, E, F)` | `Mk(A, B, C, D, E, F)` |
| `std.Tuple7(A, B, C, D, E, F, G)` | `Mk(A, B, C, D, E, F, G)` |
| `std.Tuple8(A, B, C, D, E, F, G, H)` | `Mk(A, B, C, D, E, F, G, H)` |
| `std.app.Binding` | `Mk(str, str, str)` |
| `std.app.ClickInfo` | `Mk(adt(std.app.MouseButton, []), u8, adt(std.app.Mods, []), adt(std.app.ClickSource, []), adt(std.ui.Key, []))` |
| `std.app.ClickSource` | `Mouse() \| Pen() \| Touch() \| Keyboard() \| Assistive()` |
| `std.app.Command` | `WindowSetTitle(str) \| ClipboardWrite(str) \| LogWrite(str) \| StorageWrite(str, str) \| StoreAppend(u64, str) \| TimerWakeAt(u64) \| TimerCancel() \| WindowClose() \| OpenUrl(str) \| PickFile(u64, str) \| WriteFile(u64, str, str) \| SurfaceAlloc(u32, u32, u32, u32) \| SurfacePatch(u32, u32, u32, u32, u32, array(u32)) \| SurfaceFill(u32, u32, u32, u32, u32, u32) \| SurfaceFree(u32)` |
| `std.app.Event` | `Click(u32, adt(std.app.ClickInfo, [])) \| NumberChanged(u32, i64) \| TextChanged(u32, str) \| MenuPick(u32) \| CanvasPointer(u32, u32, u32, bool, u8) \| Tick() \| StoreDone(u64) \| FilePicked(u64, str) \| FilePickCancelled(u64) \| FileWritten(u64) \| HostRefused(u64, str) \| Started(u64) \| FieldCommitted(u32, str) \| NumberCommitted(u32, i64) \| Wheel(i32, i32, i32, i32, i32, i32, u8, u8) \| Key(str, bool, bool, u8) \| Fault(u8, u64, str, str) \| SurfacePointer(u32, i64, i64, u8, u8, u8, u32) \| Toggled(u32, bool) \| Choice(u32, u32)` |
| `std.app.Mods` | `Mk(bool, bool, bool, bool)` |
| `std.app.MouseButton` | `Primary() \| Secondary() \| Middle() \| Back() \| Forward()` |
| `std.json.Error` | `Mk(adt(std.json.ErrorCode, []), int, int)` |
| `std.json.ErrorCode` | `EofWhileParsingList() \| EofWhileParsingObject() \| EofWhileParsingString() \| EofWhileParsingValue() \| ExpectedColon() \| ExpectedListCommaOrEnd() \| ExpectedObjectCommaOrEnd() \| ExpectedSomeIdent() \| ExpectedSomeValue() \| InvalidEscape() \| InvalidNumber() \| NumberOutOfRange() \| ControlCharacterWhileParsingString() \| KeyMustBeAString() \| LoneLeadingSurrogateInHexEscape() \| TrailingComma() \| TrailingCharacters() \| UnexpectedEndOfHexEscape() \| RecursionLimitExceeded()` |
| `std.json.Number` | `PosInt(u64, str) \| NegInt(i64, str) \| Float(f64, str)` |
| `std.json.Value` | `Null() \| Bool(bool) \| Number(adt(std.json.Number, [])) \| String(str) \| Array(array(adt(std.json.Value, []))) \| Object(map(str, adt(std.json.Value, [])))` |
| `std.ui.Align` | `Start() \| Center() \| End()` |
| `std.ui.At` | `Mk(adt(std.ui.Name, []), adt(std.ui.Key, []), adt(std.ui.Role, []), u32)` |
| `std.ui.Backdrop` | `NoBackdrop() \| Checker(adt(std.ui.Color, []), adt(std.ui.Color, []), u32)` |
| `std.ui.ChoiceItem` | `Mk(adt(std.ui.Label, []), adt(std.ui.Face, []), bool)` |
| `std.ui.Color` | `Mk(u8, u8, u8, u8)` |
| `std.ui.Controls` | `Mk(i32, i32, i32, i32, u8, adt(std.ui.Color, []), adt(std.ui.Color, []), adt(std.ui.Color, []), i32, adt(std.ui.Color, []), adt(std.ui.Color, []), i32, adt(std.ui.Color, []), adt(std.ui.Color, []), adt(std.ui.Color, []), adt(std.ui.Color, []), adt(std.ui.Color, []), adt(std.ui.Color, []), i32, u8, adt(std.ui.Color, []), adt(std.ui.Color, []), f64, u8, adt(std.ui.Color, []), i32, adt(std.ui.Marks, []), adt(std.ui.Color, []), adt(std.ui.Color, []), adt(std.ui.Color, []), adt(std.ui.Color, []), i32, i32, i32)` |
| `std.ui.Cursor` | `NoCursor() \| OutlineCursor(adt(std.ui.Mask, []), i32, i32) \| CrossCursor()` |
| `std.ui.Extent` | `Whole() \| Window(u32, u32)` |
| `std.ui.Face` | `Mk(adt(std.ui.Pic, []), adt(std.ui.Text, []), bool, adt(std.ui.Trail, []))` |
| `std.ui.FitSnap` | `FitExact() \| FitSteps()` |
| `std.ui.Font` | `Proportional() \| Monospace() \| Strong()` |
| `std.ui.Frame` | `Mk(adt(std.ui.Style, []), adt(std.ui.Color, []), array(adt(std.ui.Node, [])), str, array(adt(std.app.Binding, [])))` |
| `std.ui.Glyph` | `Mk(u32, u32, array(u8))` |
| `std.ui.IconPalette` | `Mk(array(adt(std.ui.Color, [])), array(adt(std.ui.Color, [])), array(adt(std.ui.Color, [])), array(adt(std.ui.Color, [])))` |
| `std.ui.Key` | `NoKey() \| KeyNum(u64) \| KeyText(str)` |
| `std.ui.Label` | `Mk(u8, str)` |
| `std.ui.Mark` | `MarkLine(i64, i64, i64, i64, f64, adt(std.ui.Color, [])) \| MarkRect(i64, i64, i64, i64, f64, adt(std.ui.Color, [])) \| MarkCells(i32, i32, u32, u32, array(u8), adt(std.ui.Color, []))` |
| `std.ui.Marks` | `Mk(adt(std.ui.Mask, []), adt(std.ui.Mask, []), adt(std.ui.Mask, []), adt(std.ui.Mask, []))` |
| `std.ui.Mask` | `Mk(u32, u32, array(u8))` |
| `std.ui.Menu` | `Mk(adt(std.ui.Name, []), adt(std.ui.Label, []), array(adt(std.ui.MenuItem, [])), str, str)` |
| `std.ui.MenuItem` | `Entry(adt(std.ui.At, []), adt(std.ui.Label, []), str, bool, bool, str, str) \| Separator() \| Sub(adt(std.ui.Name, []), adt(std.ui.Label, []), array(adt(std.ui.MenuItem, [])), str, str)` |
| `std.ui.Name` | `Mk(str)` |
| `std.ui.Node` | `Fill(adt(std.ui.Rect, []), adt(std.ui.Color, [])) \| Border(adt(std.ui.Rect, []), f64, adt(std.ui.Color, [])) \| Line(i32, i32, i32, i32, f64, adt(std.ui.Color, [])) \| Text(adt(std.ui.Rect, []), adt(std.ui.Text, []), adt(std.ui.Align, []), adt(std.ui.Align, [])) \| Button(adt(std.ui.At, []), adt(std.ui.Rect, []), adt(std.ui.Label, []), adt(std.ui.Text, []), bool, bool, str, str) \| Field(adt(std.ui.At, []), adt(std.ui.Rect, []), adt(std.ui.Label, []), str, str, str) \| Number(adt(std.ui.At, []), adt(std.ui.Rect, []), adt(std.ui.Label, []), i64, i64, i64, str, str) \| Canvas(adt(std.ui.At, []), adt(std.ui.Rect, []), adt(std.ui.Label, []), u32, u32, array(u32), u64, adt(std.ui.Rect, []), str, str) \| Clip(adt(std.ui.Rect, []), array(adt(std.ui.Node, []))) \| MenuBar(adt(std.ui.Rect, []), array(adt(std.ui.Menu, []))) \| Icon(adt(std.ui.Rect, []), adt(std.ui.Mask, []), adt(std.ui.Color, [])) \| IconButton(adt(std.ui.At, []), adt(std.ui.Rect, []), adt(std.ui.Label, []), adt(std.ui.Mask, []), bool, bool, str, str) \| GlyphIcon(adt(std.ui.Rect, []), adt(std.ui.Glyph, []), u8) \| GlyphButton(adt(std.ui.At, []), adt(std.ui.Rect, []), adt(std.ui.Label, []), adt(std.ui.Glyph, []), bool, bool, str, str) \| Hint(adt(std.ui.Rect, []), adt(std.ui.Label, []), str, str) \| Surface(adt(std.ui.At, []), adt(std.ui.Rect, []), adt(std.ui.Label, []), adt(std.ui.SurfaceView, []), array(adt(std.ui.Mark, [])), str, str) \| Panel(adt(std.ui.Rect, []), adt(std.ui.Color, []), adt(std.ui.Color, []), f64, u8) \| FaceButton(adt(std.ui.At, []), adt(std.ui.Rect, []), adt(std.ui.Label, []), adt(std.ui.Face, []), bool, bool, str, str) \| Dropdown(adt(std.ui.At, []), adt(std.ui.Rect, []), adt(std.ui.Label, []), adt(std.ui.Face, []), array(adt(std.ui.ChoiceItem, [])), u32, bool, str, str) \| Checkbox(adt(std.ui.At, []), adt(std.ui.Rect, []), adt(std.ui.Label, []), bool, adt(std.ui.Text, []), bool, str, str) \| Spin(adt(std.ui.At, []), adt(std.ui.Rect, []), adt(std.ui.Label, []), i64, i64, i64, i64, bool, str, str) \| Slider(adt(std.ui.At, []), adt(std.ui.Rect, []), adt(std.ui.Label, []), i64, i64, i64, i64, bool, str, str) \| Image(adt(std.ui.At, []), adt(std.ui.Rect, []), adt(std.ui.Label, []), u32, adt(std.ui.Backdrop, []), str, str) \| Tab(adt(std.ui.At, []), adt(std.ui.Rect, []), adt(std.ui.Label, []), adt(std.ui.Face, []), bool, bool, str, str) \| Region(adt(std.ui.At, []), adt(std.ui.Rect, []), adt(std.ui.Label, []), bool, bool, str, str, array(adt(std.ui.Node, []))) \| Group(adt(std.ui.Rect, []), adt(std.ui.Label, []), array(adt(std.ui.Node, []))) \| Scoped(adt(std.ui.Rect, []), adt(std.ui.At, []), adt(std.ui.Scope, []), adt(std.ui.Label, []), array(adt(std.ui.Node, []))) \| NamedText(adt(std.ui.Rect, []), adt(std.ui.At, []), adt(std.ui.Text, []), adt(std.ui.Align, []), adt(std.ui.Align, [])) \| TabStrip(adt(std.ui.At, []), adt(std.ui.Rect, []), adt(std.ui.Label, []), array(adt(std.ui.TabItem, [])), u32) \| CellButton(adt(std.ui.At, []), adt(std.ui.Rect, []), adt(std.ui.Label, []), adt(std.ui.Face, []), bool, bool, str, str)` |
| `std.ui.Pic` | `NoPic() \| PicGlyph(str, adt(std.ui.Glyph, [])) \| PicMask(str, adt(std.ui.Mask, []))` |
| `std.ui.Pressed` | `Mk(adt(std.ui.Color, []), adt(std.ui.Color, []), adt(std.ui.Color, []), f64, i32)` |
| `std.ui.Rect` | `Mk(i32, i32, i32, i32)` |
| `std.ui.Role` | `Auto() \| Toggle() \| Radio()` |
| `std.ui.Scope` | `Panel() \| List(adt(std.ui.Extent, [])) \| Row() \| Dialog() \| Popup() \| Toolbar() \| GroupScope()` |
| `std.ui.Style` | `Mk(bool, adt(std.ui.Color, []), adt(std.ui.Color, []), f64, adt(std.ui.Color, []), adt(std.ui.Color, []), adt(std.ui.Color, []), adt(std.ui.Color, []), adt(std.ui.Color, []), adt(std.ui.Color, []), adt(std.ui.Color, []), adt(std.ui.Color, []), adt(std.ui.Color, []), f64, adt(std.ui.Color, []), array(adt(std.ui.WidgetVisuals, [])), f64, f64, f64, f64, f64, f64, f64, f64, f64, f64, f64, array(adt(std.ui.TextStyle, [])), f64, adt(std.ui.Pressed, []), adt(std.ui.IconPalette, []), adt(std.ui.Tooltips, []), adt(std.ui.Controls, []))` |
| `std.ui.SurfaceView` | `Mk(u32, adt(std.ui.Zoom, []), i64, i64, array(u32), adt(std.ui.Backdrop, []), bool, adt(std.ui.Cursor, []))` |
| `std.ui.TabItem` | `Mk(adt(std.ui.At, []), adt(std.ui.Label, []), adt(std.ui.Face, []), bool, str, str)` |
| `std.ui.Text` | `Mk(str, f64, adt(std.ui.Font, []), adt(std.ui.Color, []))` |
| `std.ui.TextStyle` | `Mk(str, f64, adt(std.ui.Font, []))` |
| `std.ui.Tooltips` | `Mk(bool, u32, bool, str, u32, u32, u32)` |
| `std.ui.Trail` | `NoTrail() \| Chevron()` |
| `std.ui.WidgetVisuals` | `Mk(adt(std.ui.Color, []), adt(std.ui.Color, []), f64, adt(std.ui.Color, []), u8, f64, adt(std.ui.Color, []), f64)` |
| `std.ui.Zoom` | `ZoomFit(adt(std.ui.FitSnap, []), u32) \| ZoomScale(u32)` |

| definition | type |
| --- | --- |
| `std.Map#cmp` | `arrow(arrow(A, [], arrow(A, [], ordering)), [], arrow(arrow(B, [], arrow(B, [], ordering)), [], arrow(map(A, B), [], arrow(map(A, B), [], ordering))))` |
| `std.Map#eq` | `arrow(arrow(A, [], arrow(A, [], bool)), [], arrow(arrow(B, [], arrow(B, [], bool)), [], arrow(map(A, B), [], arrow(map(A, B), [], bool))))` |
| `std.Option#cmp` | `arrow(arrow(A, [], arrow(A, [], ordering)), [], arrow(option(A), [], arrow(option(A), [], ordering)))` |
| `std.Option#eq` | `arrow(arrow(A, [], arrow(A, [], bool)), [], arrow(option(A), [], arrow(option(A), [], bool)))` |
| `std.Ordering#cmp` | `arrow(ordering, [], arrow(ordering, [], ordering))` |
| `std.Ordering#eq` | `arrow(ordering, [], arrow(ordering, [], bool))` |
| `std.Result#cmp` | `arrow(arrow(A, [], arrow(A, [], ordering)), [], arrow(arrow(B, [], arrow(B, [], ordering)), [], arrow(adt(std.Result, [A, B]), [], arrow(adt(std.Result, [A, B]), [], ordering))))` |
| `std.Result#eq` | `arrow(arrow(A, [], arrow(A, [], bool)), [], arrow(arrow(B, [], arrow(B, [], bool)), [], arrow(adt(std.Result, [A, B]), [], arrow(adt(std.Result, [A, B]), [], bool))))` |
| `std.Set#cmp` | `arrow(arrow(A, [], arrow(A, [], ordering)), [], arrow(set(A), [], arrow(set(A), [], ordering)))` |
| `std.Set#eq` | `arrow(arrow(A, [], arrow(A, [], bool)), [], arrow(set(A), [], arrow(set(A), [], bool)))` |
| `std.Tuple2#cmp` | `arrow(arrow(A, [], arrow(A, [], ordering)), [], arrow(arrow(B, [], arrow(B, [], ordering)), [], arrow(tuple(A, B), [], arrow(tuple(A, B), [], ordering))))` |
| `std.Tuple2#eq` | `arrow(arrow(A, [], arrow(A, [], bool)), [], arrow(arrow(B, [], arrow(B, [], bool)), [], arrow(tuple(A, B), [], arrow(tuple(A, B), [], bool))))` |
| `std.Tuple3#cmp` | `arrow(arrow(A, [], arrow(A, [], ordering)), [], arrow(arrow(B, [], arrow(B, [], ordering)), [], arrow(arrow(C, [], arrow(C, [], ordering)), [], arrow(tuple(A, B, C), [], arrow(tuple(A, B, C), [], ordering)))))` |
| `std.Tuple3#eq` | `arrow(arrow(A, [], arrow(A, [], bool)), [], arrow(arrow(B, [], arrow(B, [], bool)), [], arrow(arrow(C, [], arrow(C, [], bool)), [], arrow(tuple(A, B, C), [], arrow(tuple(A, B, C), [], bool)))))` |
| `std.Tuple4#cmp` | `arrow(arrow(A, [], arrow(A, [], ordering)), [], arrow(arrow(B, [], arrow(B, [], ordering)), [], arrow(arrow(C, [], arrow(C, [], ordering)), [], arrow(arrow(D, [], arrow(D, [], ordering)), [], arrow(tuple(A, B, C, D), [], arrow(tuple(A, B, C, D), [], ordering))))))` |
| `std.Tuple4#eq` | `arrow(arrow(A, [], arrow(A, [], bool)), [], arrow(arrow(B, [], arrow(B, [], bool)), [], arrow(arrow(C, [], arrow(C, [], bool)), [], arrow(arrow(D, [], arrow(D, [], bool)), [], arrow(tuple(A, B, C, D), [], arrow(tuple(A, B, C, D), [], bool))))))` |
| `std.Tuple5#cmp` | `arrow(arrow(A, [], arrow(A, [], ordering)), [], arrow(arrow(B, [], arrow(B, [], ordering)), [], arrow(arrow(C, [], arrow(C, [], ordering)), [], arrow(arrow(D, [], arrow(D, [], ordering)), [], arrow(arrow(E, [], arrow(E, [], ordering)), [], arrow(tuple(A, B, C, D, E), [], arrow(tuple(A, B, C, D, E), [], ordering)))))))` |
| `std.Tuple5#eq` | `arrow(arrow(A, [], arrow(A, [], bool)), [], arrow(arrow(B, [], arrow(B, [], bool)), [], arrow(arrow(C, [], arrow(C, [], bool)), [], arrow(arrow(D, [], arrow(D, [], bool)), [], arrow(arrow(E, [], arrow(E, [], bool)), [], arrow(tuple(A, B, C, D, E), [], arrow(tuple(A, B, C, D, E), [], bool)))))))` |
| `std.Tuple6#cmp` | `arrow(arrow(A, [], arrow(A, [], ordering)), [], arrow(arrow(B, [], arrow(B, [], ordering)), [], arrow(arrow(C, [], arrow(C, [], ordering)), [], arrow(arrow(D, [], arrow(D, [], ordering)), [], arrow(arrow(E, [], arrow(E, [], ordering)), [], arrow(arrow(F, [], arrow(F, [], ordering)), [], arrow(tuple(A, B, C, D, E, F), [], arrow(tuple(A, B, C, D, E, F), [], ordering))))))))` |
| `std.Tuple6#eq` | `arrow(arrow(A, [], arrow(A, [], bool)), [], arrow(arrow(B, [], arrow(B, [], bool)), [], arrow(arrow(C, [], arrow(C, [], bool)), [], arrow(arrow(D, [], arrow(D, [], bool)), [], arrow(arrow(E, [], arrow(E, [], bool)), [], arrow(arrow(F, [], arrow(F, [], bool)), [], arrow(tuple(A, B, C, D, E, F), [], arrow(tuple(A, B, C, D, E, F), [], bool))))))))` |
| `std.Tuple7#cmp` | `arrow(arrow(A, [], arrow(A, [], ordering)), [], arrow(arrow(B, [], arrow(B, [], ordering)), [], arrow(arrow(C, [], arrow(C, [], ordering)), [], arrow(arrow(D, [], arrow(D, [], ordering)), [], arrow(arrow(E, [], arrow(E, [], ordering)), [], arrow(arrow(F, [], arrow(F, [], ordering)), [], arrow(arrow(G, [], arrow(G, [], ordering)), [], arrow(tuple(A, B, C, D, E, F, G), [], arrow(tuple(A, B, C, D, E, F, G), [], ordering)))))))))` |
| `std.Tuple7#eq` | `arrow(arrow(A, [], arrow(A, [], bool)), [], arrow(arrow(B, [], arrow(B, [], bool)), [], arrow(arrow(C, [], arrow(C, [], bool)), [], arrow(arrow(D, [], arrow(D, [], bool)), [], arrow(arrow(E, [], arrow(E, [], bool)), [], arrow(arrow(F, [], arrow(F, [], bool)), [], arrow(arrow(G, [], arrow(G, [], bool)), [], arrow(tuple(A, B, C, D, E, F, G), [], arrow(tuple(A, B, C, D, E, F, G), [], bool)))))))))` |
| `std.Tuple8#cmp` | `arrow(arrow(A, [], arrow(A, [], ordering)), [], arrow(arrow(B, [], arrow(B, [], ordering)), [], arrow(arrow(C, [], arrow(C, [], ordering)), [], arrow(arrow(D, [], arrow(D, [], ordering)), [], arrow(arrow(E, [], arrow(E, [], ordering)), [], arrow(arrow(F, [], arrow(F, [], ordering)), [], arrow(arrow(G, [], arrow(G, [], ordering)), [], arrow(arrow(H, [], arrow(H, [], ordering)), [], arrow(tuple(A, B, C, D, E, F, G, H), [], arrow(tuple(A, B, C, D, E, F, G, H), [], ordering))))))))))` |
| `std.Tuple8#eq` | `arrow(arrow(A, [], arrow(A, [], bool)), [], arrow(arrow(B, [], arrow(B, [], bool)), [], arrow(arrow(C, [], arrow(C, [], bool)), [], arrow(arrow(D, [], arrow(D, [], bool)), [], arrow(arrow(E, [], arrow(E, [], bool)), [], arrow(arrow(F, [], arrow(F, [], bool)), [], arrow(arrow(G, [], arrow(G, [], bool)), [], arrow(arrow(H, [], arrow(H, [], bool)), [], arrow(tuple(A, B, C, D, E, F, G, H), [], arrow(tuple(A, B, C, D, E, F, G, H), [], bool))))))))))` |
| `std.array.all` | `arrow(arrow(A, [], bool), [], arrow(array(A), [], bool))` |
| `std.array.any` | `arrow(arrow(A, [], bool), [], arrow(array(A), [], bool))` |
| `std.array.bsearch` | `arrow(arrow(B, [], arrow(B, [], ordering)), [], arrow(arrow(A, [], B), [], arrow(array(A), [], arrow(B, [], int))))` |
| `std.array.bsearch_go` | `arrow(arrow(B, [], arrow(B, [], ordering)), [], arrow(arrow(A, [], B), [], arrow(array(A), [], arrow(B, [], arrow(i64, [], arrow(i64, [], i64))))))` |
| `std.array.concat` | `arrow(array(A), [], arrow(array(A), [], array(A)))` |
| `std.array.filter` | `arrow(arrow(A, [], bool), [], arrow(array(A), [], array(A)))` |
| `std.array.insert_at` | `arrow(array(A), [], arrow(int, [], arrow(A, [], array(A))))` |
| `std.array.merge` | `arrow(arrow(A, [], arrow(A, [], ordering)), [], arrow(array(A), [], arrow(array(A), [], array(A))))` |
| `std.array.merge_go` | `arrow(arrow(A, [], arrow(A, [], ordering)), [], arrow(array(A), [], arrow(array(A), [], arrow(i64, [], arrow(i64, [], arrow(i64, [], arrow(i64, [], arrow(array(A), [], array(A)))))))))` |
| `std.array.range` | `arrow(int, [], arrow(int, [], array(int)))` |
| `std.array.remove_at` | `arrow(array(A), [], arrow(int, [], array(A)))` |
| `std.array.shift_in` | `arrow(array(A), [], arrow(i64, [], arrow(i64, [], arrow(A, [], array(A)))))` |
| `std.array.sort` | `arrow(arrow(A, [], arrow(A, [], ordering)), [], arrow(array(A), [], array(A)))` |
| `std.array.sort_go` | `arrow(arrow(A, [], arrow(A, [], ordering)), [], arrow(array(A), [], arrow(i64, [], arrow(i64, [], array(A)))))` |
| `std.array.tabulate` | `arrow(int, [], arrow(arrow(int, [], A), [], array(A)))` |
| `std.blake3.chunk` | `arrow(array(u32), [], arrow(array(u8), [], arrow(int, [], arrow(u32, [], arrow(bool, [], arrow(u64, [], array(u32)))))))` |
| `std.blake3.compress` | `arrow(array(u32), [], arrow(array(u32), [], arrow(u64, [], arrow(u32, [], arrow(u32, [], array(u32))))))` |
| `std.blake3.left_len` | `arrow(int, [], int)` |
| `std.blake3.left_len_go` | `arrow(int, [], arrow(int, [], int))` |
| `std.blake3.node` | `arrow(array(u32), [], arrow(array(u8), [], arrow(u32, [], arrow(int, [], arrow(int, [], arrow(bool, [], arrow(u64, [], array(u32))))))))` |
| `std.blake3.out` | `arrow(array(u32), [], arrow(int, [], array(u8)))` |
| `std.blake3.root` | `arrow(array(u32), [], arrow(u32, [], arrow(array(u8), [], array(u32))))` |
| `std.blake3.root_at` | `arrow(array(u32), [], arrow(u32, [], arrow(array(u8), [], arrow(u64, [], array(u32)))))` |
| `std.blake3.words` | `arrow(array(u8), [], arrow(int, [], arrow(int, [], array(u32))))` |
| `std.blake3.xof` | `arrow(array(u32), [], arrow(u32, [], arrow(array(u8), [], arrow(int, [], array(u8)))))` |
| `std.char.code` | `arrow(char, [], int)` |
| `std.char.is_alphabetic` | `arrow(char, [], bool)` |
| `std.char.is_alphanumeric` | `arrow(char, [], bool)` |
| `std.char.is_ascii` | `arrow(char, [], bool)` |
| `std.char.is_ascii_alnum` | `arrow(char, [], bool)` |
| `std.char.is_ascii_alpha` | `arrow(char, [], bool)` |
| `std.char.is_ascii_digit` | `arrow(char, [], bool)` |
| `std.char.is_ascii_lower` | `arrow(char, [], bool)` |
| `std.char.is_ascii_printable` | `arrow(char, [], bool)` |
| `std.char.is_ascii_upper` | `arrow(char, [], bool)` |
| `std.char.is_control` | `arrow(char, [], bool)` |
| `std.char.is_emoji` | `arrow(char, [], bool)` |
| `std.char.is_emoji_component` | `arrow(char, [], bool)` |
| `std.char.is_emoji_modifier` | `arrow(char, [], bool)` |
| `std.char.is_emoji_modifier_base` | `arrow(char, [], bool)` |
| `std.char.is_emoji_presentation` | `arrow(char, [], bool)` |
| `std.char.is_extended_pictographic` | `arrow(char, [], bool)` |
| `std.char.is_numeric` | `arrow(char, [], bool)` |
| `std.char.is_whitespace` | `arrow(char, [], bool)` |
| `std.char.simple_fold` | `arrow(char, [], char)` |
| `std.char.to_lowercase` | `arrow(char, [], str)` |
| `std.char.to_lowercase_chars` | `arrow(char, [], array(char))` |
| `std.char.to_uppercase_chars` | `arrow(char, [], array(char))` |
| `std.cmp.array` | `arrow(arrow(A, [], arrow(A, [], ordering)), [], arrow(array(A), [], arrow(array(A), [], ordering)))` |
| `std.cmp.bool` | `arrow(bool, [], arrow(bool, [], ordering))` |
| `std.cmp.char` | `arrow(char, [], arrow(char, [], ordering))` |
| `std.cmp.f32` | `arrow(f32, [], arrow(f32, [], ordering))` |
| `std.cmp.f64` | `arrow(f64, [], arrow(f64, [], ordering))` |
| `std.cmp.i128` | `arrow(i128, [], arrow(i128, [], ordering))` |
| `std.cmp.i16` | `arrow(i16, [], arrow(i16, [], ordering))` |
| `std.cmp.i32` | `arrow(i32, [], arrow(i32, [], ordering))` |
| `std.cmp.i64` | `arrow(i64, [], arrow(i64, [], ordering))` |
| `std.cmp.i8` | `arrow(i8, [], arrow(i8, [], ordering))` |
| `std.cmp.int` | `arrow(int, [], arrow(int, [], ordering))` |
| `std.cmp.str` | `arrow(str, [], arrow(str, [], ordering))` |
| `std.cmp.u128` | `arrow(u128, [], arrow(u128, [], ordering))` |
| `std.cmp.u16` | `arrow(u16, [], arrow(u16, [], ordering))` |
| `std.cmp.u32` | `arrow(u32, [], arrow(u32, [], ordering))` |
| `std.cmp.u64` | `arrow(u64, [], arrow(u64, [], ordering))` |
| `std.cmp.u8` | `arrow(u8, [], arrow(u8, [], ordering))` |
| `std.cmp.unit` | `arrow(unit, [], arrow(unit, [], ordering))` |
| `std.crypto.sha256` | `arrow(array(u8), [], array(u8))` |
| `std.crypto.sha256_block` | `arrow(array(u32), [], arrow(array(u8), [], arrow(int, [], array(u32))))` |
| `std.crypto.sha256_hex` | `arrow(array(u8), [], str)` |
| `std.crypto.sha256_k` | `array(u32)` |
| `std.crypto.sha256_pad` | `arrow(array(u8), [], array(u8))` |
| `std.crypto.sha256_schedule` | `arrow(array(u8), [], arrow(int, [], array(u32)))` |
| `std.eq.array` | `arrow(arrow(A, [], arrow(A, [], bool)), [], arrow(array(A), [], arrow(array(A), [], bool)))` |
| `std.eq.bool` | `arrow(bool, [], arrow(bool, [], bool))` |
| `std.eq.char` | `arrow(char, [], arrow(char, [], bool))` |
| `std.eq.f32` | `arrow(f32, [], arrow(f32, [], bool))` |
| `std.eq.f64` | `arrow(f64, [], arrow(f64, [], bool))` |
| `std.eq.i128` | `arrow(i128, [], arrow(i128, [], bool))` |
| `std.eq.i16` | `arrow(i16, [], arrow(i16, [], bool))` |
| `std.eq.i32` | `arrow(i32, [], arrow(i32, [], bool))` |
| `std.eq.i64` | `arrow(i64, [], arrow(i64, [], bool))` |
| `std.eq.i8` | `arrow(i8, [], arrow(i8, [], bool))` |
| `std.eq.int` | `arrow(int, [], arrow(int, [], bool))` |
| `std.eq.str` | `arrow(str, [], arrow(str, [], bool))` |
| `std.eq.u128` | `arrow(u128, [], arrow(u128, [], bool))` |
| `std.eq.u16` | `arrow(u16, [], arrow(u16, [], bool))` |
| `std.eq.u32` | `arrow(u32, [], arrow(u32, [], bool))` |
| `std.eq.u64` | `arrow(u64, [], arrow(u64, [], bool))` |
| `std.eq.u8` | `arrow(u8, [], arrow(u8, [], bool))` |
| `std.eq.unit` | `arrow(unit, [], arrow(unit, [], bool))` |
| `std.f64.acos` | `arrow(f64, [], f64)` |
| `std.f64.atan` | `arrow(f64, [], f64)` |
| `std.f64.atan2` | `arrow(f64, [], arrow(f64, [], f64))` |
| `std.f64.atan_poly` | `arrow(f64, [], f64)` |
| `std.f64.ceil` | `arrow(f64, [], f64)` |
| `std.f64.copysign` | `arrow(f64, [], arrow(f64, [], f64))` |
| `std.f64.cos` | `arrow(f64, [], f64)` |
| `std.f64.exp` | `arrow(f64, [], f64)` |
| `std.f64.floor` | `arrow(f64, [], f64)` |
| `std.f64.fract` | `arrow(f64, [], f64)` |
| `std.f64.is_finite` | `arrow(f64, [], bool)` |
| `std.f64.k_cos` | `arrow(f64, [], arrow(f64, [], f64))` |
| `std.f64.k_sin` | `arrow(f64, [], arrow(f64, [], arrow(int, [], f64)))` |
| `std.f64.k_tan` | `arrow(f64, [], arrow(f64, [], arrow(int, [], f64)))` |
| `std.f64.ln` | `arrow(f64, [], f64)` |
| `std.f64.ln_core` | `arrow(f64, [], arrow(int, [], f64))` |
| `std.f64.pow` | `arrow(f64, [], arrow(f64, [], f64))` |
| `std.f64.pow2` | `arrow(int, [], f64)` |
| `std.f64.pow_tail` | `arrow(f64, [], arrow(f64, [], arrow(f64, [], arrow(f64, [], f64))))` |
| `std.f64.powi` | `arrow(f64, [], arrow(int, [], f64))` |
| `std.f64.powi_step` | `arrow(f64, [], arrow(f64, [], arrow(int, [], f64)))` |
| `std.f64.rem_pio2` | `arrow(f64, [], tuple(int, f64, f64))` |
| `std.f64.rem_pio2_large` | `arrow(f64, [], tuple(int, f64, f64))` |
| `std.f64.rem_pio2_medium` | `arrow(f64, [], arrow(int, [], tuple(int, f64, f64)))` |
| `std.f64.round` | `arrow(f64, [], f64)` |
| `std.f64.round_half_even` | `arrow(f64, [], f64)` |
| `std.f64.ryu` | `arrow(int, [], arrow(int, [], tuple(int, int)))` |
| `std.f64.ryu_common` | `arrow(int, [], arrow(int, [], arrow(int, [], arrow(bool, [], arrow(int, [], tuple(int, int))))))` |
| `std.f64.ryu_general` | `arrow(int, [], arrow(int, [], arrow(int, [], arrow(bool, [], arrow(bool, [], arrow(int, [], arrow(int, [], arrow(bool, [], tuple(int, int)))))))))` |
| `std.f64.ryu_round` | `arrow(int, [], arrow(int, [], arrow(bool, [], arrow(bool, [], arrow(int, [], arrow(int, [], arrow(bool, [], tuple(int, int))))))))` |
| `std.f64.ryu_trailing` | `arrow(int, [], arrow(int, [], arrow(int, [], arrow(bool, [], arrow(int, [], arrow(int, [], arrow(bool, [], tuple(int, int))))))))` |
| `std.f64.scalbn` | `arrow(f64, [], arrow(int, [], f64))` |
| `std.f64.sin` | `arrow(f64, [], f64)` |
| `std.f64.tan` | `arrow(f64, [], f64)` |
| `std.f64.to_text` | `arrow(f64, [], str)` |
| `std.f64.trunc` | `arrow(f64, [], f64)` |
| `std.fst` | `arrow(tuple(A, B), [], A)` |
| `std.hash.blake3` | `arrow(array(u8), [], array(u8))` |
| `std.hash.blake3_derive_key` | `arrow(str, [], arrow(array(u8), [], array(u8)))` |
| `std.hash.blake3_derive_key_xof` | `arrow(str, [], arrow(array(u8), [], arrow(int, [], array(u8))))` |
| `std.hash.blake3_keyed` | `arrow(array(u8), [], arrow(array(u8), [], array(u8)))` |
| `std.hash.blake3_keyed_xof` | `arrow(array(u8), [], arrow(array(u8), [], arrow(int, [], array(u8))))` |
| `std.hash.blake3_xof` | `arrow(array(u8), [], arrow(int, [], array(u8)))` |
| `std.int.abs` | `arrow(int, [], int)` |
| `std.int.and` | `arrow(int, [], arrow(int, [], int))` |
| `std.int.and_go` | `arrow(int, [], arrow(int, [], arrow(int, [], arrow(int, [], int))))` |
| `std.int.bit_length` | `arrow(int, [], int)` |
| `std.int.bit_length_go` | `arrow(int, [], arrow(int, [], arrow(int, [], int)))` |
| `std.int.clamp` | `arrow(int, [], arrow(int, [], arrow(int, [], int)))` |
| `std.int.div_euclid` | `arrow(int, [], arrow(int, [], int))` |
| `std.int.div_floor` | `arrow(int, [], arrow(int, [], int))` |
| `std.int.div_round_half_even` | `arrow(int, [], arrow(int, [], int))` |
| `std.int.div_trunc` | `arrow(int, [], arrow(int, [], int))` |
| `std.int.max` | `arrow(int, [], arrow(int, [], int))` |
| `std.int.min` | `arrow(int, [], arrow(int, [], int))` |
| `std.int.mod_floor` | `arrow(int, [], arrow(int, [], int))` |
| `std.int.not` | `arrow(int, [], int)` |
| `std.int.or` | `arrow(int, [], arrow(int, [], int))` |
| `std.int.or_go` | `arrow(int, [], arrow(int, [], arrow(int, [], arrow(int, [], int))))` |
| `std.int.pow` | `arrow(int, [], arrow(int, [], int))` |
| `std.int.pow2` | `arrow(int, [], int)` |
| `std.int.pow_go` | `arrow(int, [], arrow(int, [], arrow(int, [], int)))` |
| `std.int.rem_euclid` | `arrow(int, [], arrow(int, [], int))` |
| `std.int.rem_trunc` | `arrow(int, [], arrow(int, [], int))` |
| `std.int.shl` | `arrow(int, [], arrow(int, [], int))` |
| `std.int.shr` | `arrow(int, [], arrow(int, [], int))` |
| `std.int.xor` | `arrow(int, [], arrow(int, [], int))` |
| `std.int.xor_go` | `arrow(int, [], arrow(int, [], arrow(int, [], arrow(int, [], int))))` |
| `std.json.array` | `arrow(str, [], arrow(int, [], arrow(int, [], arrow(bool, [], arrow(array(adt(std.json.Value, [])), [], (adt(std.Result, [tuple(adt(std.json.Value, []), int), tuple(adt(std.json.ErrorCode, []), int)])))))))` |
| `std.json.as_array` | `arrow(adt(std.json.Value, []), [], option(array(adt(std.json.Value, []))))` |
| `std.json.as_bool` | `arrow(adt(std.json.Value, []), [], option(bool))` |
| `std.json.as_f64` | `arrow(adt(std.json.Value, []), [], option(f64))` |
| `std.json.as_i64` | `arrow(adt(std.json.Value, []), [], option(i64))` |
| `std.json.as_object` | `arrow(adt(std.json.Value, []), [], option(map(str, adt(std.json.Value, []))))` |
| `std.json.as_str` | `arrow(adt(std.json.Value, []), [], option(str))` |
| `std.json.as_u64` | `arrow(adt(std.json.Value, []), [], option(u64))` |
| `std.json.count_nl` | `arrow(str, [], arrow(int, [], arrow(int, [], arrow(int, [], int))))` |
| `std.json.decimal_go` | `arrow(str, [], arrow(int, [], arrow(bool, [], arrow(int, [], arrow(int, [], arrow(int, [], arrow(int, [], (adt(std.Result, [tuple(adt(std.json.Number, []), int), tuple(adt(std.json.ErrorCode, []), int)])))))))))` |
| `std.json.error_at` | `arrow(str, [], arrow(adt(std.json.ErrorCode, []), [], arrow(int, [], adt(std.json.Error, []))))` |
| `std.json.error_message` | `arrow(adt(std.json.ErrorCode, []), [], str)` |
| `std.json.error_text` | `arrow(adt(std.json.Error, []), [], str)` |
| `std.json.escape` | `arrow(str, [], arrow(int, [], arrow(str, [], adt(std.Result, [tuple(str, int), tuple(adt(std.json.ErrorCode, []), int)]))))` |
| `std.json.exp_go` | `arrow(str, [], arrow(int, [], arrow(bool, [], arrow(int, [], arrow(int, [], arrow(bool, [], arrow(int, [], arrow(int, [], (adt(std.Result, [tuple(adt(std.json.Number, []), int), tuple(adt(std.json.ErrorCode, []), int)]))))))))))` |
| `std.json.exponent` | `arrow(str, [], arrow(int, [], arrow(bool, [], arrow(int, [], arrow(int, [], arrow(int, [], (adt(std.Result, [tuple(adt(std.json.Number, []), int), tuple(adt(std.json.ErrorCode, []), int)]))))))))` |
| `std.json.f64_text` | `arrow(f64, [], str)` |
| `std.json.get` | `arrow(adt(std.json.Value, []), [], arrow(str, [], option(adt(std.json.Value, []))))` |
| `std.json.get_index` | `arrow(adt(std.json.Value, []), [], arrow(int, [], option(adt(std.json.Value, []))))` |
| `std.json.hex4` | `arrow(str, [], arrow(int, [], adt(std.Result, [tuple(int, int), tuple(adt(std.json.ErrorCode, []), int)])))` |
| `std.json.hex_digit` | `arrow(int, [], int)` |
| `std.json.ident` | `arrow(str, [], arrow(int, [], arrow(str, [], arrow(int, [], adt(std.Result, [tuple(unit, int), tuple(adt(std.json.ErrorCode, []), int)])))))` |
| `std.json.int_digits` | `arrow(str, [], arrow(int, [], arrow(bool, [], arrow(int, [], arrow(int, [], (adt(std.Result, [tuple(adt(std.json.Number, []), int), tuple(adt(std.json.ErrorCode, []), int)])))))))` |
| `std.json.integer` | `arrow(str, [], arrow(int, [], arrow(bool, [], arrow(int, [], (adt(std.Result, [tuple(adt(std.json.Number, []), int), tuple(adt(std.json.ErrorCode, []), int)]))))))` |
| `std.json.is_f64` | `arrow(adt(std.json.Value, []), [], bool)` |
| `std.json.is_i64` | `arrow(adt(std.json.Value, []), [], bool)` |
| `std.json.is_null` | `arrow(adt(std.json.Value, []), [], bool)` |
| `std.json.is_u64` | `arrow(adt(std.json.Value, []), [], bool)` |
| `std.json.line_start` | `arrow(str, [], arrow(int, [], int))` |
| `std.json.long_int` | `arrow(str, [], arrow(int, [], arrow(bool, [], arrow(int, [], arrow(int, [], arrow(int, [], (adt(std.Result, [tuple(adt(std.json.Number, []), int), tuple(adt(std.json.ErrorCode, []), int)]))))))))` |
| `std.json.number` | `arrow(str, [], arrow(int, [], arrow(bool, [], arrow(int, [], arrow(int, [], (adt(std.Result, [tuple(adt(std.json.Number, []), int), tuple(adt(std.json.ErrorCode, []), int)])))))))` |
| `std.json.number_as_f64` | `arrow(adt(std.json.Number, []), [], option(f64))` |
| `std.json.number_as_i64` | `arrow(adt(std.json.Number, []), [], option(i64))` |
| `std.json.number_as_u64` | `arrow(adt(std.json.Number, []), [], option(u64))` |
| `std.json.number_text` | `arrow(adt(std.json.Number, []), [], str)` |
| `std.json.object` | `arrow(str, [], arrow(int, [], arrow(int, [], arrow(bool, [], arrow(array(tuple(str, adt(std.json.Value, []))), [], (adt(std.Result, [tuple(adt(std.json.Value, []), int), tuple(adt(std.json.ErrorCode, []), int)])))))))` |
| `std.json.parse` | `arrow(str, [], adt(std.Result, [adt(std.json.Value, []), adt(std.json.Error, [])]))` |
| `std.json.pow10` | `array(f64)` |
| `std.json.scale` | `arrow(str, [], arrow(int, [], arrow(bool, [], arrow(f64, [], arrow(int, [], arrow(int, [], (adt(std.Result, [tuple(adt(std.json.Number, []), int), tuple(adt(std.json.ErrorCode, []), int)]))))))))` |
| `std.json.skip_digits` | `arrow(str, [], arrow(int, [], int))` |
| `std.json.skip_ws` | `arrow(str, [], arrow(int, [], int))` |
| `std.json.str_scan` | `arrow(str, [], arrow(int, [], int))` |
| `std.json.string` | `arrow(str, [], arrow(int, [], arrow(str, [], adt(std.Result, [tuple(str, int), tuple(adt(std.json.ErrorCode, []), int)]))))` |
| `std.json.unicode` | `arrow(str, [], arrow(int, [], arrow(str, [], adt(std.Result, [tuple(str, int), tuple(adt(std.json.ErrorCode, []), int)]))))` |
| `std.json.value` | `arrow(str, [], arrow(int, [], arrow(int, [], (adt(std.Result, [tuple(adt(std.json.Value, []), int), tuple(adt(std.json.ErrorCode, []), int)])))))` |
| `std.map.empty` | `map(A, B)` |
| `std.map.entries` | `arrow(map(A, B), [], array(tuple(A, B)))` |
| `std.map.get` | `arrow(arrow(A, [], arrow(A, [], ordering)), [], arrow(map(A, B), [], arrow(A, [], option(B))))` |
| `std.map.get_or` | `arrow(arrow(A, [], arrow(A, [], ordering)), [], arrow(map(A, B), [], arrow(A, [], arrow(B, [], B))))` |
| `std.map.has` | `arrow(arrow(A, [], arrow(A, [], ordering)), [], arrow(map(A, B), [], arrow(A, [], bool)))` |
| `std.map.insert` | `arrow(arrow(A, [], arrow(A, [], ordering)), [], arrow(map(A, B), [], arrow(A, [], arrow(B, [], map(A, B)))))` |
| `std.map.keys` | `arrow(map(A, B), [], array(A))` |
| `std.map.of_entries` | `arrow(arrow(A, [], arrow(A, [], ordering)), [], arrow(array(tuple(A, B)), [], map(A, B)))` |
| `std.map.remove` | `arrow(arrow(A, [], arrow(A, [], ordering)), [], arrow(map(A, B), [], arrow(A, [], map(A, B))))` |
| `std.map.search` | `arrow(arrow(A, [], arrow(A, [], ordering)), [], arrow(map(A, B), [], arrow(A, [], int)))` |
| `std.map.singleton` | `arrow(A, [], arrow(B, [], map(A, B)))` |
| `std.map.size` | `arrow(map(A, B), [], int)` |
| `std.map.union` | `arrow(arrow(A, [], arrow(A, [], ordering)), [], arrow(map(A, B), [], arrow(map(A, B), [], map(A, B))))` |
| `std.map.values` | `arrow(map(A, B), [], array(B))` |
| `std.rand.derive` | `arrow(str, [], arrow(u64, [], arrow(str, [], u64)))` |
| `std.rand.derive_indexed` | `arrow(str, [], arrow(u64, [], arrow(str, [], arrow(u64, [], u64))))` |
| `std.rand.draw_u64` | `arrow(u64, [], arrow(u64, [], u64))` |
| `std.rand.pick` | `arrow(u64, [], arrow(u64, [], arrow(array(A), [], A)))` |
| `std.rand.range` | `arrow(u64, [], arrow(u64, [], arrow(int, [], arrow(int, [], int))))` |
| `std.rand.unit_f64` | `arrow(u64, [], arrow(u64, [], f64))` |
| `std.set.diff` | `arrow(arrow(A, [], arrow(A, [], ordering)), [], arrow(set(A), [], arrow(set(A), [], set(A))))` |
| `std.set.elements` | `arrow(set(A), [], array(A))` |
| `std.set.empty` | `set(A)` |
| `std.set.has` | `arrow(arrow(A, [], arrow(A, [], ordering)), [], arrow(set(A), [], arrow(A, [], bool)))` |
| `std.set.insert` | `arrow(arrow(A, [], arrow(A, [], ordering)), [], arrow(set(A), [], arrow(A, [], set(A))))` |
| `std.set.inter` | `arrow(arrow(A, [], arrow(A, [], ordering)), [], arrow(set(A), [], arrow(set(A), [], set(A))))` |
| `std.set.of_array` | `arrow(arrow(A, [], arrow(A, [], ordering)), [], arrow(array(A), [], set(A)))` |
| `std.set.remove` | `arrow(arrow(A, [], arrow(A, [], ordering)), [], arrow(set(A), [], arrow(A, [], set(A))))` |
| `std.set.singleton` | `arrow(A, [], set(A))` |
| `std.set.size` | `arrow(set(A), [], int)` |
| `std.set.union` | `arrow(arrow(A, [], arrow(A, [], ordering)), [], arrow(set(A), [], arrow(set(A), [], set(A))))` |
| `std.snd` | `arrow(tuple(A, B), [], B)` |
| `std.str.all_chars` | `arrow(str, [], arrow(arrow(char, [], bool), [], bool))` |
| `std.str.all_chars_go` | `arrow(str, [], arrow(arrow(char, [], bool), [], arrow(int, [], bool)))` |
| `std.str.any_chars` | `arrow(str, [], arrow(arrow(char, [], bool), [], bool))` |
| `std.str.any_chars_go` | `arrow(str, [], arrow(arrow(char, [], bool), [], arrow(int, [], bool)))` |
| `std.str.bytes` | `arrow(str, [], array(u8))` |
| `std.str.char_at` | `arrow(str, [], arrow(int, [], char))` |
| `std.str.char_len` | `arrow(str, [], int)` |
| `std.str.char_offset` | `arrow(str, [], arrow(int, [], arrow(int, [], int)))` |
| `std.str.chars` | `arrow(str, [], array(char))` |
| `std.str.chars_from` | `arrow(str, [], arrow(int, [], arrow(array(char), [], array(char))))` |
| `std.str.contains` | `arrow(str, [], arrow(str, [], bool))` |
| `std.str.ends_with` | `arrow(str, [], arrow(str, [], bool))` |
| `std.str.find` | `arrow(str, [], arrow(str, [], int))` |
| `std.str.grapheme_count` | `arrow(str, [], int)` |
| `std.str.grapheme_count_go` | `arrow(str, [], arrow(int, [], arrow(int, [], arrow(int, [], arrow(int, [], arrow(int, [], arrow(int, [], arrow(int, [], int))))))))` |
| `std.str.graphemes` | `arrow(str, [], array(str))` |
| `std.str.graphemes_go` | `arrow(str, [], arrow(int, [], arrow(int, [], arrow(int, [], arrow(int, [], arrow(int, [], arrow(int, [], arrow(array(str), [], array(str)))))))))` |
| `std.str.has_control` | `arrow(str, [], bool)` |
| `std.str.is_ascii` | `arrow(str, [], bool)` |
| `std.str.is_nfc` | `arrow(str, [], bool)` |
| `std.str.is_printable_ascii` | `arrow(str, [], bool)` |
| `std.str.lower_ascii` | `arrow(str, [], str)` |
| `std.str.lower_ascii_from` | `arrow(str, [], arrow(int, [], arrow(str, [], str)))` |
| `std.str.match_at` | `arrow(str, [], arrow(str, [], arrow(int, [], bool)))` |
| `std.str.nfc` | `arrow(str, [], str)` |
| `std.str.nfd` | `arrow(str, [], str)` |
| `std.str.prefix_bytes` | `arrow(str, [], arrow(int, [], str))` |
| `std.str.prefix_chars` | `arrow(str, [], arrow(int, [], str))` |
| `std.str.prev_char_start` | `arrow(str, [], arrow(int, [], int))` |
| `std.str.starts_with` | `arrow(str, [], arrow(str, [], bool))` |
| `std.str.to_lowercase` | `arrow(str, [], str)` |
| `std.str.to_lowercase_from` | `arrow(str, [], arrow(int, [], arrow(str, [], str)))` |
| `std.str.to_uppercase` | `arrow(str, [], str)` |
| `std.str.to_uppercase_from` | `arrow(str, [], arrow(int, [], arrow(str, [], str)))` |
| `std.str.trim` | `arrow(str, [], str)` |
| `std.str.trim_end` | `arrow(str, [], str)` |
| `std.str.trim_start` | `arrow(str, [], str)` |
| `std.str.upper_ascii` | `arrow(str, [], str)` |
| `std.str.upper_ascii_from` | `arrow(str, [], arrow(int, [], arrow(str, [], str)))` |
| `std.str.ws_end` | `arrow(str, [], arrow(int, [], arrow(int, [], int)))` |
| `std.str.ws_start` | `arrow(str, [], arrow(int, [], int))` |
| `std.ui.lazy` | `arrow(arrow(A, [], B), [], arrow(A, [], B))` |
| `std.ui.name` | `arrow(str, [], adt(std.ui.Name, []))` |
| `std.unicode.bytes_of` | `arrow(array(u8), [], bytes)` |
| `std.unicode.cased_after` | `arrow(str, [], arrow(int, [], bool))` |
| `std.unicode.cased_before` | `arrow(str, [], arrow(int, [], bool))` |
| `std.unicode.compose_all` | `arrow(bytes, [], arrow(array(int), [], array(int)))` |
| `std.unicode.compose_step` | `arrow(bytes, [], arrow(tuple(array(int), tuple(int, int)), [], arrow(int, [], tuple(array(int), tuple(int, int)))))` |
| `std.unicode.cps_from` | `arrow(str, [], arrow(int, [], arrow(array(int), [], array(int))))` |
| `std.unicode.decomp_at` | `arrow(bytes, [], arrow(int, [], array(int)))` |
| `std.unicode.decompose` | `arrow(bytes, [], arrow(array(int), [], array(int)))` |
| `std.unicode.encode` | `arrow(array(int), [], str)` |
| `std.unicode.fold_find` | `arrow(str, [], arrow(i64, [], arrow(i64, [], arrow(i64, [], i64))))` |
| `std.unicode.grapheme_break` | `arrow(int, [], arrow(int, [], arrow(int, [], arrow(int, [], arrow(int, [], bool)))))` |
| `std.unicode.grapheme_class` | `arrow(int, [], int)` |
| `std.unicode.is_case_ignorable` | `arrow(char, [], bool)` |
| `std.unicode.is_cased` | `arrow(char, [], bool)` |
| `std.unicode.lower_find` | `arrow(str, [], arrow(i64, [], arrow(i64, [], arrow(i64, [], i64))))` |
| `std.unicode.nf_data` | `bytes` |
| `std.unicode.nf_rec` | `arrow(bytes, [], arrow(int, [], int))` |
| `std.unicode.nfc_full` | `arrow(str, [], str)` |
| `std.unicode.nfd_full` | `arrow(str, [], str)` |
| `std.unicode.norm_go` | `arrow(bytes, [], arrow(bool, [], arrow(str, [], arrow(int, [], arrow(int, [], arrow(int, [], arrow(bool, [], arrow(str, [], str))))))))` |
| `std.unicode.pair_scan` | `arrow(bytes, [], arrow(int, [], arrow(int, [], arrow(int, [], int))))` |
| `std.unicode.put_utf8` | `arrow(tuple(bytes, int), [], arrow(int, [], tuple(bytes, int)))` |
| `std.unicode.range_find` | `arrow(str, [], arrow(i64, [], arrow(i64, [], arrow(i64, [], arrow(i64, [], i64)))))` |
| `std.unicode.reorder` | `arrow(bytes, [], arrow(array(int), [], array(int)))` |
| `std.unicode.reorder_step` | `arrow(bytes, [], arrow(tuple(array(int), array(int)), [], arrow(int, [], tuple(array(int), array(int)))))` |
| `std.unicode.upper_find` | `arrow(str, [], arrow(i64, [], arrow(i64, [], arrow(i64, [], i64))))` |
| `std.unicode.utf8_all` | `arrow(array(int), [], array(u8))` |
| `std.utf8.width` | `arrow(str, [], arrow(int, [], int))` |
<!-- end generated -->
