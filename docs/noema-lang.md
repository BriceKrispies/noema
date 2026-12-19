# The Noema language card

Noema is a small Prolog-style language for **stored definitions**. A file is read into content-addressed objects (a definition's id is the hash of what it means, never of its text) and committed to the store as one transaction; the store, not the file, is the source. Translators write it from other languages, and people write it directly. Full detail: `docs/design/noema-lang-tier0.md` (the canonical clause form of every object), `docs/design/noema-lang-tier1.md` (the readable sugar below), `docs/proposals/noema-lang-synthesis.md` (the adopted design). Generated tables: `docs/noema-lang-reference.md`.

## Syntax

<!-- generated:grammar -->
Operators (priority, type), loosest first: `:=` 1200 xfx, `;` 1100 xfy, `::` 1099 xfx, `|` 1090 xfy, `->` 1050 xfy, `,` 1000 xfy, `=>` 995 xfx, `is` 700 xfx, `:` 200 xfy. Arguments and list items are read at 999. A clause ends with `.` and white space.

Declarators: `type` `def` `contract` `property` `note` `module` `derive` `entity`. Spec ids: `REQ-..` `AC-..` `TEST-..` `INV-..` `ADR-..` `SCN-..` `WP-..` `DEF-..`; implementation ids `type:name` `cmd:name` `qry:name` `err:name` `eff:name` `evt:name` `ui:name` `term:name`. A capitalised word is a variable; `$x` is `module.x`.
<!-- end generated -->

<!-- generated:types -->
Types: `int` `bool` `str` `unit` `u64` `u8` `u16` `u32` `i32` `i64` `i8` `i16` `u128` `i128` `char` `f32` `f64` `bytes`; `array(elem)` `tvar(i)` `arrow(dom, eff, cod)` `adt(name, args)`. Library sugar: `map(K, V)` `set(K)` `option(A)` `tuple(A1, .., An)` `ordering` (`tuple` takes 2 to 8 types).
<!-- end generated -->

Every clause below is checked by `noema-docs`; the fences continue one file.

## Clauses

`module` sets the prefix: `$x` means `card.x`. `type` declares constructors (named fields are optional); `type T :: .` has none. `derive` writes structural `T#eq` and `T#cmp`.

```noema
module card.
type $Shape :: Circle(r: int) | Rect(w: int, h: int).
type $Never :: .
derive $Shape :: [eq, cmp].
```

`entity w :: [of(Ty), in(Parent, [Path]), ..]` states where an entity lives, its key and its refusal code. The front end derives `w.lookup`, `exists`, `get`, `check`, `ids`, `all`, `count` (and `find`, `ordered` under `unique`, `order`) as ordinary defs. A type change re-derives them; emission refuses stale ones. See `docs/design/entity-queries.md`.

```noema+
type $lib :: Lib(shelves: map(int, adt($shelf, []))).
type $shelf :: Shelf(name: str).
entity $shelf :: [of(adt($shelf, [])), in(adt($lib, []), [shelves]), code("shelf.not_found")].
```

`def D :: Ty.` states the signature; one equation per constructor follows, with patterns in the head. Equations become nested `case`.

```noema+
def $area :: arrow(adt($Shape, []), [], int).
$area(Circle(R)) := prim(intMul, [R, prim(intMul, [R, lit(int(3))])]).
$area(Rect(W, H)) := prim(intMul, [W, H]).
```

`X is V, Body` binds; `( C -> T ; E )` chooses. `hole(Ty, "why")` is a stated gap: the commit passes, but emitting anything that reaches it is refused (`noema-lang holes`).

```noema+
def $inc :: arrow(int, [], int).
$inc(X) := Y is prim(intAdd, [X, lit(int(1))]), Y.
def $half :: arrow(int, [], int).
$half(N) := ( prim(intLt, [N, lit(int(0))]) -> hole(int, "negative-undecided") ; prim(intDiv, [N, lit(int(2))]) ).
```

A `contract` is protected: every later transaction re-verifies it, so it must be proven. A `property` may be bounded-checked, unstated or a hole. `evidence(TEST, AC, Ev)` supplies `decide(Fuel)` or `bounded(Inputs, Fuel)`. `note T :: kind(..)` links objects (satisfies, verifies, gate, surface, assumes, emit, doc, refused). Spec ids (`AC-X`, `cmd:name`) must exist in the spec store when `--db` is given.

```noema+
contract AC-CARD-1 :: all(N, int, holds(prim(intLe, [N, app(ref($inc), N)]))).
evidence(TEST-CARD-1, AC-CARD-1, bounded([[int(0)], [int(5)]], 1000)).
note $area :: doc("The area of a shape.").
```

`object(Id, Term).` writes any object in the Tier 0 form; the printer falls back to it whenever sugar would not read back identically.

## Terms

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

## Explicit types

Nothing is inferred. A signature is written for every `def`; `con`, `ref`, `prim` and `hole` carry their types. The stored object is then exactly what was written, so equal text is equal id, a translator states what it knows, and no checker choice can change an id. Type variables are the parameters of the declaration head. Omit a signature and the file is refused:

```noema-refused lang.no_signature
module card.
$f(X) := X.
```

## Names, holes and the store

Ids are dotted atoms. Binder names are not part of a definition: they live in the sidecar note `D#names`, so renaming a variable keeps the id. Each hole also writes `D#holes`. `check` reads a file and reports holes and gates; with `--db` it adds the kernel check. `commit` makes one transaction through `Txn.commit`; nothing writes the store directly. A refusal carries a code and `line:col` and writes nothing.

<!-- generated:command-names -->
Commands: `print` `parse` `roundtrip` `check` `fmt` `commit` `show` `gates` `holes` `eval` `std`. Flags: `--db` `--in` `--out` `--author` `--message` `--authorize` `--tier0` `--prefix` `--home` `--root` `--batch` `--fuel`.
<!-- end generated -->

Refusal codes and flags are in the reference.
