# NMRX v4: the Rust MIR export format (Task-ID: WG-6417; version 3: WG-6441; version 4: WG-6519)

The exporter is a rustc driver on `nightly-2026-04-16-x86_64-pc-windows-msvc`. It runs after type
checking and borrow checking (an erroring crate is never exported) and writes one blob and one census
per crate. The MIR is `optimized_mir` for functions and closures and `mir_for_ctfe` for consts and
statics, taken with `-Zmir-opt-level=0`: drop elaboration and the other mandatory lowering passes have
run, no inlining or optimisation has. Bodies are generic: type parameters stay as `Param`. Since version 4 a
function's or closure's body is normalised in its own typing environment (`TypingEnv::post_analysis`): opaque types
(`impl Trait`) are revealed and projections that do not depend on a parameter are normalised. Version 4 adds,
beside them, the monomorphised instances the crate's monomorphic bodies reach (section 5.8). The reference decoder is `scripts/verify_blob.py`; it follows this document and refuses
every blob that breaks a rule below. Every blob under `work/out/` decodes with it.

## 1. Encoding rules

- Unsigned integers are LEB128, shortest form only. A final byte of 0 after a continuation byte is
  refused. `u128` values (switch values, scalar bits, discriminants) use the same encoding.
- `u8` is one raw byte. `bool` is one byte, 0 or 1; any other value is refused.
- A **count** is an LEB128 integer followed by that many items.
- A **string** is a count of bytes, then UTF-8. Strings live in a table, and everything else refers to
  them by index.
- A **table** is a count, then that many entries. Entries are interned: each distinct byte string
  appears once, indices are assigned in order of first use, and a decoder re-encoding a table must
  reproduce the bytes.
- No unordered container is iterated while writing. Items are written sorted by their unique path
  (section 3.3), then by `DefId` index. Two runs give identical bytes (checked with sha256, see the
  task report).
- Regions (lifetimes) are erased in the types table and in bodies. A lifetime generic argument is kept as a
  placeholder so argument lists keep their arity. Version 3 adds the regions of signatures (section 3.8).
- All spans are call-site spans: a span inside a macro expansion is exported as the span of the macro
  call. File names are the paths cargo gave rustc, relative to the workspace root.
- Index kinds below: `str` (strings table), `span`, `def`, `ty`, `const`, `alloc`, `local`, `block`,
  `field`, `variant`. Every index must be smaller than its table's count (locals: the body's local
  count; blocks: the body's block count). Forward references between tables are allowed only where
  stated.

## 2. File layout

```
magic        4 bytes  "NMRX"
version      u8       5
crate_name   str
crate_type   str      "lib", "bin", ...
edition      str      "2021", ...
overflow     u8       1 if the build had overflow checks on (the rho release profile: 0)
strings      table    entry = string
spans        table    entry = file:str, line_lo, col_lo, line_hi, col_hi   (lines 1-based, columns 0-based)
defs         table    entry = kind:u8, class:u8, crate:str, unique_path:str, display_path:str
types        table    entry = type (section 3.4); may refer to any const index
consts       table    entry = const (section 3.5); may refer to any type index
allocs       table    entry = alloc (section 3.6); refers only to earlier allocs
adts         count, then ADT records (section 4.1)
impls        count, then impl records (section 4.2)
traits       count, then trait records (section 4.3)
aliases      count, then (def, ty)
foreign      count, then def     (items declared in extern blocks of this crate)
bodies       count, then body records (section 5)
promoted     count, then promoted-body records (section 5.6)
callees      count, then callee records (section 5.7)
instances    count, then instance records (section 5.8; version 4)
adt_projs    count, then ADT projection records (section 5.9; version 5)
```
The file ends after the last ADT projection record; trailing bytes are refused. Version 5 is version 4 with the
`adt_projs` section added; a reader of version 5 refuses a version-4 blob by name (re-export it).

## 3. Shared pieces

### 3.1 Generic arguments
`count`, then per argument a tag: `0` lifetime (no payload), `1` type then `ty`, `2` const then `const`.

### 3.2 Term (associated-type value)
tag `1` then `ty`, or tag `2` then `const`.

### 3.3 Def references (`defs` table)
`kind` is the def-kind code. `class` says what the reference means for ingest, decided by the crate that
owns the item:

| class | name | meaning |
|---|---|---|
| 0 | local | defined in the exported crate |
| 1 | ingest | defined in another crate of the workspace; ingest from its own blob |
| 2 | std_model | in `core`, `alloc`, `std` or their support crates, or in a model crate (section 7): needs a library model |
| 3 | effect | std item that reaches the world (fs, process, env, net, thread, time, stdio, sync, panic catching); needs an effect or tool |
| 4 | foreign | declared in an `extern` block, or in a third-party (non-workspace, non-std) crate |

`unique_path` is the crate name followed by the def path with disambiguators, e.g.
`nyn_source::paths::{impl#3}::display::{closure#0}`; it identifies the item inside the build.
`display_path` is rustc's readable path, e.g. `<std::vec::Vec<T, A> as std::ops::Deref>::deref`; it is
not unique (generic impls of one trait print alike).

Def-kind codes: 0 Mod, 1 Struct, 2 Union, 3 Enum, 4 Variant, 5 Trait, 6 TyAlias, 7 ForeignTy,
8 TraitAlias, 9 AssocTy, 10 TyParam, 11 Fn, 12 Const, 13 ConstParam, 14 Static, 15 Static mut,
16 Ctor, 17 AssocFn, 18 AssocConst, 19 Macro, 20 ExternCrate, 21 Use, 22 ForeignMod, 23 AnonConst,
24 InlineConst, 25 OpaqueTy, 26 Field, 27 LifetimeParam, 28 GlobalAsm, 29 Impl, 30 Closure,
31 SyntheticCoroutineBody.

### 3.4 Types (`types` table entry = tag, payload)

| tag | type | payload |
|---|---|---|
| 0 | bool | |
| 1 | char | |
| 2 | signed int | u8: 0 isize, 1 i8, 2 i16, 3 i32, 4 i64, 5 i128 |
| 3 | unsigned int | u8: 0 usize, 1 u8, 2 u16, 3 u32, 4 u64, 5 u128 |
| 4 | float | u8: 0 f16, 1 f32, 2 f64, 3 f128 |
| 5 | adt | def, args |
| 6 | foreign type | def |
| 7 | str | |
| 8 | array | ty, const (length) |
| 9 | pattern type | ty |
| 10 | slice | ty |
| 11 | raw pointer | mut:u8, ty |
| 12 | reference | mut:u8, ty (region erased) |
| 13 | fn item | def, args |
| 14 | fn pointer | unsafe:u8, c_variadic:u8, abi:str, count, then `ty` for each input and last the output |
| 15 | unsafe binder | |
| 16 | dyn | count, then predicates: tag 0 trait (def, args), tag 1 projection (def, args, term), tag 2 auto trait (def) |
| 17 | closure | def, args |
| 18 | coroutine closure | def, args |
| 19 | coroutine | def, args |
| 20 | coroutine witness | def, args |
| 21 | never | |
| 22 | tuple | count, then `ty` each |
| 23 | alias | kind:u8 (0 projection, 1 inherent, 2 opaque, 3 free), def, args |
| 24 | type parameter | index, name:str |
| 25 | bound | |
| 26 | placeholder | |
| 27 | infer | |
| 28 | error | |

For closures the args carry the closure kind, signature and captured-upvar types as rustc stores them
(the last argument is the upvar tuple type).

### 3.5 Consts (`consts` table entry)
tag `0` value: `ty`, valtree; tag `1` param: index, name:str; tag `2` unevaluated: def, args;
tags `3` infer, `4` bound, `5` placeholder, `6` error, `7` expr: no payload.
Valtree: tag `0` leaf: size:u8 (bytes), bits (LEB128 u128); tag `1` branch: count, then `const` each;
tag `2` other.

### 3.6 Allocs (`allocs` table entry)
Static data referenced by constants.
tag `0` memory: mutable:u8, align, len, `len` raw bytes (uninitialised bytes are written as 0), count of
uninitialised runs then (start, length) each, count of relocations then (offset, alloc) each (the alloc
index is smaller than this entry's own index);
tag `1` static: def, is_mut:u8; tag `2` function: def, args; tag `3` vtable: ty; tag `4` type id;
tag `9` nesting deeper than 64 (an unexpected shape, reported as such).

### 3.7 Generics record (`generics`)
```
parent_count
count of own params, each: kind:u8 then payload, index, name:str
    kind 0 lifetime: no payload;  1 type: has_default:bool, synthetic:bool;  2 const: has_default:bool
count of where-clauses, each: tag, payload
    0 trait: polarity:u8 (0 positive, 1 negative), def, args
    1 projection: def, args, term
    2 region outlives: a, b (region ids of 3.8; `a: b`), 4 const arg has type, 5 well-formed, 6 const evaluatable, 7 host effect, 8 unstable feature: no payload
    3 type outlives: ty
```

### 3.8 Signature regions (version 3)
Every signature record (a body's, a callee's: `unsafe`, `c_variadic`, `abi`, the input and output types) is followed by
the regions of its types, because the types table erases them and the borrow structure of a call (which result
holds a borrow of which argument) is read from them:
```
count (the number of types of the signature, inputs then output)
per type: count, then a region id per region slot
```
The slots of a type are listed in pre-order over the exported type tree: a reference is one slot (its region), then
the slots of its referent; an ADT, fn item, closure, coroutine or alias lists its arguments in order, a lifetime
argument being one slot and a type argument the slots of that type; array, slice, pattern and raw pointer list the
element; a tuple its elements; `dyn` the arguments of its predicates (and of a projection's type term) in order; a fn
pointer lists the slots of its inputs and output, every one with id 1. Other types have none.

A region id is a LEB128 integer: `0` is `'static`; `2 + 2i` is the early-bound parameter with index `i` (the
`index` of the lifetime parameter in the generics record, so the same name in a where-clause of 3.7); `3 + 2v` is the
late-bound variable `v` of the signature's own binder (each elided lifetime and each `for<'a>` lifetime has its own
number; two slots with the same id are one lifetime); `1` is any other region. A region outlives where-clause
(3.7 tag 2) carries the ids of the two sides, `a: b`.

## 4. Item records

### 4.1 ADT (struct, enum, union)
`def`, kind:u8 (0 struct, 1 enum, 2 union), repr:u8 (bit 0 `repr(C)`, bit 1 packed, bit 2 transparent,
bit 3 simd, bit 4 explicit integer repr), generics, `span`, variant count, then per variant:
name:str, ctor:u8 (0 none, 1 tuple-like, 2 unit-like), has_discriminant:u8 then (if 1) discriminant
(LEB128 u128, enums only), field count, then per field: name:str, public:u8, `ty` (declared type, with
type parameters).

### 4.2 Impl
`def`, generics, self `ty`, has_trait:u8; if 1: trait `def`, trait args (includes the self type as the
first argument), polarity:u8 (0 positive, 1 negative, 2 reservation), unsafe:u8. Then a count of
associated items, each: `def`, has_trait_item:u8 then (if 1) the trait item `def` it implements,
has_value:u8 then (if 1) `ty` (associated type values only).

### 4.3 Trait
`def`, generics, unsafe:u8, dyn_compatible:u8, auto:u8, count of associated items, each: `def`,
has_default:bool.

## 5. Body record (`bodies`)

```
def, kind:u8 (the def-kind code: 11 fn, 17 assoc fn, 30 closure, 12/18 const, 14/15 static, 23/24 anon/inline const)
has_signature:u8        1 for fns and assoc fns (not closures)
  if 1: unsafe:u8, c_variadic:u8, abi:str, count (inputs + 1), then ty for each input and last the output,
        then the region lists of 3.8
generics
span                    of the item
arg_count
local count, then per local: ty, mutable:u8, span          (local 0 is the return place, 1..=arg_count the arguments)
debug-info count, then per entry: name:str, span, tag (0 place then place | 1 constant, no payload)
block count, then per block: is_cleanup:bool, statement count, statements, terminator
```

### 5.1 Place
`local`, projection count, then per element a tag: `0` deref; `1` field: field index, `ty`;
`2` index: local; `3` constant index: offset, min_length, from_end:bool; `4` subslice: from, to,
from_end:bool; `5` downcast: variant index; `6` opaque cast: ty; `7` unwrap unsafe binder: ty.

### 5.2 Operand
tag `0` copy place; `1` move place; `2` constant (below); `3` runtime check: u8 (0 ub checks,
1 contract checks, 2 overflow checks).
Constant: tag `0` type-level: `ty`, `const`; `1` unevaluated: `ty`, def, args, promoted:u8 (0 none, 1 then
index); `2` value: `ty`, value. Value: tag `0` scalar int: size:u8, bits (u128); `1` scalar pointer:
alloc, offset; `2` zero-sized; `3` slice: alloc, length (u128); `4` indirect: alloc, offset.

### 5.3 Statement
Every statement starts with `span`, then a tag:

| tag | statement | payload |
|---|---|---|
| 0 | assign | place, rvalue |
| 1 | fake read | cause:u8 (0 match guard, 1 matched place, 2 guard binding, 3 let, 4 index), place |
| 2 | set discriminant | place, variant index |
| 3 | storage live | local |
| 4 | storage dead | local |
| 5 | retag | kind:u8 (0 fn entry, 1 two phase, 2 raw, 3 default), place |
| 6 | place mention | place |
| 7 | ascribe user type | place, variance:u8 (0 co, 1 in, 2 contra, 3 bi) |
| 8 | coverage | |
| 9 | assume (intrinsic) | operand |
| 10 | copy nonoverlapping | operand src, operand dst, operand count |
| 11 | const eval counter | |
| 12 | nop | |
| 13 | backward-incompatible drop hint | place, reason:u8 (0 edition 2024) |

### 5.4 Rvalue
| tag | rvalue | payload |
|---|---|---|
| 0 | use | operand |
| 1 | repeat | operand, `const` (length) |
| 2 | ref | borrow:u8 (0 shared, 1 fake shallow, 2 fake deep, 3 mut, 4 mut two-phase, 5 mut closure capture), place |
| 3 | thread-local ref | def |
| 4 | raw pointer | kind:u8 (0 mut, 1 const, 2 fake for ptr metadata), place |
| 5 | cast | cast:u8, [if cast is 2: coercion:u8, source:u8], operand, `ty` (target) |
| 6 | binary op | op:u8, operand, operand |
| 7 | unary op | op:u8 (0 not, 1 neg, 2 ptr metadata), operand |
| 8 | discriminant | place |
| 9 | aggregate | kind (below), operand count, operands |
| 10 | copy for deref | place |
| 11 | wrap unsafe binder | operand, `ty` |

Cast codes: 0 expose provenance, 1 with exposed provenance, 2 pointer coercion, 3 int to int,
4 float to int, 5 float to float, 6 int to float, 7 ptr to ptr, 8 fn ptr to ptr, 9 transmute, 10 subtype.
Pointer coercion: 0 reify fn pointer, 1 unsafe fn pointer, 2 closure fn pointer, 3 mut to const pointer,
4 array to pointer, 5 unsize (this includes every `dyn` coercion). Coercion source: 0 `as` cast, 1 implicit.

Binary op codes: 0 add, 1 add unchecked, 2 add with overflow, 3 sub, 4 sub unchecked, 5 sub with
overflow, 6 mul, 7 mul unchecked, 8 mul with overflow, 9 div, 10 rem, 11 bitxor, 12 bitand, 13 bitor,
14 shl, 15 shl unchecked, 16 shr, 17 shr unchecked, 18 eq, 19 lt, 20 le, 21 ne, 22 ge, 23 gt, 24 cmp,
25 offset.

Aggregate kinds: `0` array: `ty` (element); `1` tuple; `2` adt: def, variant index, args,
has_active_field:u8 then (if 1) field index; `3` closure: def, args; `4` coroutine: def, args;
`5` coroutine closure: def, args; `6` raw pointer: `ty`, mut:u8.

### 5.5 Terminator
Every terminator starts with `span`, then a tag:

| tag | terminator | payload |
|---|---|---|
| 0 | goto | block |
| 1 | switch int | discriminant operand, number of value targets, then (value u128, block) each, then the otherwise block |
| 2 | unwind resume | |
| 3 | unwind terminate | reason:u8 (0 abi, 1 in cleanup) |
| 4 | return | |
| 5 | unreachable | |
| 6 | drop | place, target block, unwind, replace:bool |
| 7 | call | func operand, argument count, argument operands, destination place, has_target:u8 then (if 1) block, unwind, call source:u8, resolution |
| 8 | tail call | func operand, argument count, argument operands, resolution |
| 9 | assert | condition operand, expected:bool, message code:u8, message payload, target block, unwind |
| 10 | yield | |
| 11 | coroutine drop | |
| 12 | false edge | real block, imaginary block |
| 13 | false unwind | real block, unwind |
| 14 | inline asm | operand count, target count, target blocks, unwind |

Unwind: tag `0` continue, `1` unreachable, `2` terminate then reason:u8, `3` cleanup then block.
Call source: 0 overloaded operator, 1 match comparison, 2 misc, 3 use, 4 normal.

Assert message codes and payloads: `0` bounds check: operand len, operand index; `1` overflow:
op:u8 (0 add, 1 sub, 2 mul, 3 div, 4 rem, 5 shl, 6 shr, 7 other), operand, operand; `2` overflow on
negation: operand; `3` division by zero: operand; `4` remainder by zero: operand; `5` resumed after
return, `6` after panic, `7` after drop: none; `8` misaligned pointer dereference: operand required,
operand found; `9` null pointer dereference: none; `10` invalid enum construction: operand.

**Resolution of a call** (written after the other call fields). It is rustc's own answer to "which
function does this call reach", computed with the body's own typing environment:

| tag | meaning | payload |
|---|---|---|
| 0 | callee type unknown to the exporter | |
| 1 | resolved to an item (a function or method with a body, possibly in another crate) | def, args |
| 2 | virtual: a call through a `dyn` vtable | def (the trait method), vtable slot, args |
| 3 | not resolved: the callee depends on a type parameter and is chosen after substitution | def (the trait method or fn), args (as written) |
| 4 | compiler intrinsic | def, args |
| 5 | compiler-generated shim | shim:u8 (1 vtable shim, 2 reify shim, 3 fn pointer shim, 4 closure once shim, 5 construct coroutine in closure, 6 thread-local shim, 7 drop glue, 8 clone shim, 9 fn pointer addr shim, 99 other), def, args |
| 6 | call through a function pointer | |
| 7 | call of a closure value | |

For tags 1, 4 and 5 the args are the instance's arguments after normalisation; they may still contain
type parameters when the caller is generic.

### 5.6 Promoted bodies (`promoted`)
Version 2 adds the promoted constants of every body: rustc's `promoted_mir(def)` of each exported body
(the same `-Zmir-opt-level=0` MIR as the ordinary bodies). A `Constant` of tag 1 (unevaluated) whose
`promoted` field is `Some(i)` names promoted body `i` of its `def`. A record is
```
owner     def     the body the promoted constant belongs to (a `def` of the bodies table)
index     LEB128  the promoted index, as written in the constant (0, 1, ... in order per owner)
arg_count, locals, debug info, blocks     exactly as in section 5, from `arg_count` onwards
```
That is, the body record with its `def`, kind, signature, generics and span replaced by (owner, index).
Local 0 is the value of the promoted constant (usually a reference); `arg_count` is 0. Records are
written in the order of the `bodies` section, then by index. Owners without promoted constants write
nothing. The census counts locals, blocks and statements of promoted bodies with the others and
records their number in `sizes.promoted_bodies`; `bodies` counts ordinary bodies only. The generic parameters of the owner are in scope in a promoted body. Calls inside it are
resolved against the owner.

### 5.7 Callee records (`callees`)
A body that calls a function the file has no body for (a standard-library function, a trait method, a
function of another crate) names it by `def` only. Version 2 adds one record for every def that is the
target of a call resolution of tag 1, 2, 3, 4 or 5 (the original callee `def`, the resolved instance's `def`,
or the shim's `def`), or the type of a fn-item constant operand, and that has no record in `bodies`. A
record is
```
def             def     the callee
has_signature   u8      1 for fns, assoc fns and constructors
  if 1: unsafe:u8, c_variadic:u8, abi:str, count (inputs + 1), then ty for each input and last the output,
        then the region lists of 3.8
generics        as section 3.7, but flattened
```
The flattened generics are `parent_count` and the parameters of the whole parent chain followed by the item's
own, parents first (the `index` of each is its slot, so the list is the full substitution layout of a call), followed by the
where-clauses of the item and of every parent (impl or trait), parents first, each in the encoding of 3.7;
`Fn`, `FnMut`, `FnOnce` bounds and their `Output` projections are ordinary tag 0 and tag 1 clauses.
Records are sorted by unique path, then def index. The census reports the number as `sizes.callee_records`.

### 5.8 Monomorphised instances (`instances`, version 4)
A generic body is written once, with its parameters as `Param`; a call inside it whose callee depends on a parameter
is resolution tag 3, and an associated type of a parameter is an alias type. Version 4 also writes, for each crate,
rustc's instances of the generic items its monomorphic code reaches, so a consumer does not resolve traits or
normalise projections itself.

The set is a fixed point. It starts from every monomorphic body of the crate (a fn, assoc fn or closure whose
generics, parents included, need no monomorphisation; a closure needs it when the function it is written in does, its
own synthetic parameters aside). For a body in the set, every type of its locals and of its
constant operands is walked; each fn item type `FnDef(d, args)` with argument-free `args` is resolved in the empty
typing environment (`Instance::try_resolve`), and each closure type `Closure(c, args)` is the instance `(c, args)`.
An instance `(d, args)` joins the set when `d` is a fn, assoc fn or closure of a crate that is not a std crate
(section 7), it needs monomorphisation (as above), and its MIR is available; its body is then
`instance_mir(d)` with `args` substituted and every projection normalised (erasing regions), and is walked in
turn. An instance whose body does not normalise is counted (`sizes.instances_unnormalisable`) and not written; at most
20,000 instances are written per crate (more are counted in `sizes.instances_capped`).

To make the MIR of other crates' generic items available, the driver passes `-Zalways-encode-mir` to every crate it
compiles.

A record is
```
def             def     the generic item
args            3.1     the instance's arguments (regions erased)
has_signature   u8      1 for fns and assoc fns (not closures)
  if 1: unsafe:u8, c_variadic:u8, abi:str, count (inputs + 1), then ty for each input and last the output,
        then the region lists of 3.8: the item's signature with `args` substituted; a type that had a projection
        is normalised and its slots are 1
span            of the item
arg_count, locals, debug info, blocks     exactly as in section 5, from `arg_count` onwards
```
Inside an instance body every call is resolved in the empty typing environment, so a call is never tag 3 there.
Promoted constants keep naming the generic owner's promoted bodies (5.6). Records are sorted by the unique path
of `def`, then by the debug rendering of `args`. The census reports the number as `sizes.instances`.

### 5.9 ADT projection records (`adt_projs`, version 5)
An ADT whose declaration names an associated type of its parameters (`buffer: BlockBuffer<T::BlockSize,
T::BufferKind>`) has field types that only a concrete argument list resolves. Its **alias slots** are the distinct
alias types of its declaration, in order of first occurrence: the variants and their fields in order, each declared
field type walked pre-order, where an alias type is a slot and is not entered; the type arguments of an ADT, fn item or
closure, the element of an array, slice, pattern type, raw pointer or reference, the elements of a tuple, and a fn
pointer's inputs then its output are entered; no other type is.

For every type `Adt(d, args)` in the types table whose `args` mention no parameter or alias, whose `d` is local or
ingest (section 7), and whose declaration has at least one slot, a record gives each slot's value at `args`, normalised
in the empty typing environment (regions erased):
```
ty      ty      the ADT type (index into types)
count   n       the number of slots
slot    ty      per slot, in slot order, its value
```
Records are written after every other section has interned its types, and the types table is visited in index order,
the types the records add included, to a fixed point; records are in the order of their `ty`. A type whose slots do not
normalise is counted (`sizes.adt_projections_unnormalisable`) and has no record. The census reports the number as
`sizes.adt_projections`. A consumer treats the slots as extra type parameters of the ADT, after its own.

## 6. Census (`<crate>.<type>.census.json`)
One JSON object, keys sorted as written below; all lists are in deterministic order.

- `bodies`, `body_kinds`, `locals`, `blocks`, `statements` (all MIR statements, including storage
  markers), `terminators`, `statement_kinds`, `terminator_kinds`, `rvalue_kinds`, `items`, `sizes`.
- `external`: every def reference whose class is not 0, one entry per unique path:
  `path` (display), `id` (unique path), `crate`, `kind`, `class` (`ingest`, `std_model`, `effect`,
  `foreign`), `reason`, `calls` (call sites that resolve to it), `refs` (times written to the defs table;
  1 per crate). `external_classes` gives items, call sites and references per class and per reason.
  Reasons: `workspace_crate`; `std`; `static_mut`; for effects the area (`fs`, `process`, `env`, `net`,
  `thread`, `time`, `stdio`, `os`, `sync`, `alloc`, `panic_catch`, `backtrace`); `extern_block`;
  `third_party_crate`.
- `unsafe_counts` / `unsafe_sites`: category and `name:written|expanded` (expanded = produced by a macro
  or derive). Categories: `unsafe_block`, `unsafe_fn`, `unsafe_impl`, `unsafe_trait`, `unsafe_call`
  (call of an `unsafe fn`), `raw_deref`, `union_field`, `transmute`, `intrinsic` (copy nonoverlapping),
  `inline_asm`, `extern_item`, `static_ref` (a reference to a static, `static` or `static_mut`).
  `box_deref_lowering` lists the raw-pointer reads rustc itself generates for `Box` dereference; they are
  not unsafe code and are kept apart.
- `shared_state_counts` / `shared_state_sites`: categories `interior_mutability` (Cell, RefCell,
  OnceCell, LazyCell, UnsafeCell), `atomic`, `shared_state` (Mutex, RwLock, OnceLock, LazyLock, Condvar,
  Barrier, Once, mpsc, `static mut`), `thread` (std::thread types, thread-local), `shared_ownership`
  (Rc, Arc). Each site is a local variable, field or static whose type contains the type, or a call.
- `unordered_iteration_counts` / `_sites`: calls to an iterating method (iter, iter_mut, into_iter, keys,
  values, values_mut, into_keys, into_values, drain, retain, extract_if, next, fold, for_each, extend)
  whose callee or self type is a HashMap or HashSet.
- `kernel_type_gaps`: per type (`i8`, `i16`, `i128`, `u128`, `char`, `usize`, `isize`, `f16`, `f128`) how
  many local-variable types, ADT field types, constants, cast targets and fn signatures mention it
  (each type node counted once per mention).
- `type_shapes_outside_kernel`: local-variable type nodes that are references, raw pointers, slices,
  tuples, fixed arrays, `str`, fn pointers, `dyn`, closures, never, floats.
- `panics`: assert terminators by message (`assert_bounds_check`, `assert_overflow_*`,
  `assert_div_by_zero`, ...), `unreachable_terminator`, `panic_call` (calls into `core::panicking`),
  `unwrap_failed_call`, `unwrap_expect_call`. Overflow asserts in function bodies exist only when the
  build has overflow checks (`overflow` header byte); const bodies always keep them.
- `dyn`: `virtual_calls` (tag 2 resolutions), `unresolved_generic_calls` (tag 3), `closure_bodies`, and
  sites of virtual calls and function-pointer calls.
- `blob_sha256`: sha256 of the blob file.

## 7. How the classes are decided
Std crates: `core`, `alloc`, `std`, `proc_macro`, `panic_unwind`, `panic_abort`, `compiler_builtins`,
`unwind`, `test`, `hashbrown`, `std_detect`, `libc` and the other crates the standard library links.
A std item is an effect when its readable path contains one of: `std::fs`, `std::process`, `std::env`,
`std::net`, `std::thread`, `std::time::SystemTime`, `std::time::Instant`, `std::os::`, the stdio
types and functions, the `Path` methods that touch the file system, `std::alloc::System`,
`std::sync::{Mutex, RwLock, Condvar, Barrier, mpsc}`, `std::panic::catch_unwind`, `std::backtrace`.
Workspace crates are the crates named in `NOEMA_WORKSPACE_CRATES` (comma separated, underscore names),
or every crate whose name starts with `nyn_` when it is unset. Any item of another crate is foreign, as
is any item in an extern block.
Model crates are the crates named in `NOEMA_MODEL_CRATES` (comma separated, underscore names): third-party crates
whose items are library models of the trusted base, with agreement tests against the crate itself (`generic_array`,
WG-6519). Their items are `std_model` (reason `model_crate`) and their generic items get no instances (section 5.8).
Model items are the unique paths named in `NOEMA_MODEL_ITEMS` (comma separated): single items of a workspace crate
that are library models of the trusted base (`block_buffer`'s `split_blocks` and `sha2::sha256::compress256`, which
reinterpret a byte slice as a slice of blocks by pointer; WG-6519). They are `std_model` (reason `model_item`) in every
crate, their own included; their bodies and their closures' bodies are not written (a callee record is), and they get
no instances. The lists are heuristics for sizing the library-model work; each
classified item is listed with its path in the census, so a wrong class is visible.

## 8. Running it
`scripts/export.sh <out-dir> <package>...` (or `--workspace`) runs `cargo check --release --offline`
over `work/rho-src` with this driver as `RUSTC_WORKSPACE_WRAPPER`; nothing is compiled to machine code.
`work/rho-src` is a copy of rho's `Cargo.toml`, `Cargo.lock`, `crates/` and `modules/` (the `apps/`
members removed from the copy's workspace list); rho itself is only read. `scripts/aggregate.py` sums the
censuses in layer dependency order; `scripts/verify_blob.py` decodes blobs strictly.
