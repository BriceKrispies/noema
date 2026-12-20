# Noema language, Tier 1 front end and spec vocabulary (WG-6694)

Tier 1 is sugar over the Tier 0 clause form of `docs/design/noema-lang-tier0.md`. Every sugar has a stated inverse and a Tier 0 fallback: a file is read to objects (`Noema.Lang.File.elabFile`), and objects are printed back by candidates that are accepted only when they read back to the same object (`Noema.Lang.PrintObj.printFile`). When no candidate verifies, the object is printed as its Tier 0 `object(Id, Term)` clause, so print never loses information and `parse(print)` is the identity on objects. There are no comments (documentation is a `doc` note), no modes and no determinism switch (D2). Tier 2 typed sugar is out of scope: write the explicit forms.

## Clauses

| clause | objects |
|---|---|
| `module eid.impl.` | none: `$x` stands for `eid.impl.x` |
| `type T(A) :: c1(f: Ty, Ty) \| c2().` | `T`, and `T#names` when a field is named |
| `type T(A) :: .` | `T` with no constructors (an uninhabited type); the right operand of `::` is empty |
| `def D :: Ty.` with `D(Pat..) := Body.` | `D` (`defn`), `D#names`, `D#holes` |
| `contract AC-X :: Stmt.` / `property AC-X :: Stmt.` | `eid.claim.ac-x` (`prop`), `#names`, `#holes` |
| `evidence(TEST-X, AC-X, Ev).` / `evidence(AC-X, Ev).` | an `evidence` object on the claim |
| `note T :: kind(..).` | the note `T#kind` |
| `derive T :: [eq, cmp].` | `T#eq`, `T#cmp`: the structural equality and order of `T` (definitions) |
| `object(Id, Term).` | any object, the Tier 0 clause |

Bodies use the canonical forms `var lit ref app con prim case fn perform fail hole refused`, plus `X is V, Body` (let) and `( C -> T ; E )` chains. Equations with pattern heads are compiled to nested `case`. A binder's name is not part of the definition: names live in the `D#names` sidecar note (one name per slot, and the field count of each case alternative), so renaming a binder changes that note only and the definition keeps its content id (tested).

Holes: `hole(Ty, "reason")` is `fail Ty "hole:reason"` with a `D#holes` marker note; `refused(Ty, "code")` is `fail Ty "refused:code"`.

## The standard library (WG-6706)

The standard library `Noema.Stdlib` (`Noema/Lib/Stdlib*.lean`) is a set of ordinary `std.*` kernel definitions and
types; nothing in it is a primitive, and it needed no kernel change. Its type declarations are visible to every file
(the reader resolves them without a store); `check` and `commit` add the library objects a file reaches and the store
lacks to the snapshot and the transaction; `noema-lang std` prints the whole library as Tier 1 text (checked to read
back to the same objects).

| construct | Tier 1 sugar | Tier 0 | meaning |
|---|---|---|---|
| ordered map | `map(K, V)` | `adt(std.Map, [K, V])` | entries sorted by key under a comparator; iteration is in key order on every target. `std.map.{empty, singleton, entries, size, search, get, get_or, has, insert, remove, keys, values, of_entries, union}`, each taking `cmp(K)` first |
| set | `set(K)` | `adt(std.Set, [K])` | sorted, no duplicates: `std.set.{empty, singleton, elements, size, has, insert, remove, of_array, union, inter, diff}` |
| tuple | `tuple(A1, .., An)`, `n` in `2..8` | `adt(std.TupleN, [..])` | one constructor `Mk`; `std.fst`, `std.snd` |
| option, ordering | `option(A)`, `ordering` | `adt(std.Option, [A])`, `adt(std.Ordering, [])` | `None`/`Some`; `Lt`/`Eq`/`Gt` |
| result | | `adt(std.Result, [A, E])` | `Ok(A)`/`Err(E)` (no Tier 1 sugar) |
| structural equality, order | `eq(Ty)`, `cmp(Ty)` (expressions) | the `ref`/`app` spine `Noema.Stdlib.dictOf` builds | from `std.eq.<base>`, `std.eq.array` and the derived `T#eq`; floats: IEEE equality and IEEE totalOrder; a function type or `bytes` is refused (`lang.no_structural_order`) |
| derived equality, order | `derive T :: [eq, cmp].` | the definitions `T#eq`, `T#cmp` | one dictionary argument per type parameter the fields use (a phantom parameter takes none), then the two values; constructor index first, then fields from the left |
| arrays | | `std.array.{range, tabulate, concat, insert_at, remove_at, filter, any, all, bsearch, merge, sort}` | `range(lo, hi)` is `[lo, hi)`; `tabulate(n, f)` fails for `n < 0` |
| hashing | | `std.crypto.{sha256, sha256_hex}`, `std.hash.blake3` | `sha256(bytes)` is the 32-byte FIPS 180-4 digest; `sha256_hex` its 64 lowercase hex digits |
| JSON | | `std.json.{parse, error_text, error_message, as_u64, as_i64, as_f64, is_u64, is_i64, is_f64, as_str, as_bool, as_array, as_object, is_null, get, get_index, number_as_u64, number_as_i64, number_as_f64, number_text, f64_text}`; types `std.json.{Value, Number, Error, ErrorCode}` | `parse(text)` accepts exactly what serde_json 1.0.154 `from_str::<Value>` accepts and gives `Ok(value)` or `Err(Mk(code, line, column))`, whose `error_text` is serde_json's `Display`; objects are `map(str, Value)` (sorted, a repeated key keeps its last value); a number keeps serde_json's class (`PosInt(u64)`, `NegInt(i64)`, `Float(f64)` with serde_json's bits) and its source text; `f64_text(x)` is `serde_json::to_string(&x)` for an `f64`: the shortest round-trip text (ryu's digits, zmij's layout: `1.0`, `1e+16`, `1.2345e-7`, `-0.0`), `null` for NaN and the infinities |
| int | | `std.int.{and, or, xor, not, shl, shr, pow2, pow, div_trunc, rem_trunc, div_floor, mod_floor, div_euclid, rem_euclid, div_round_half_even, abs, min, max, clamp}` | two's-complement bitwise operations on unbounded integers |
| PRNG | | `std.rand.{draw_u64, unit_f64, range, pick, derive, derive_indexed}`, `std.hash.{blake3, blake3_keyed, blake3_derive_key, blake3_xof, blake3_keyed_xof, blake3_derive_key_xof}` | Eidovra's seed contract: SplitMix64 draws, BLAKE3 `derive_key("eidovra.seed.v1", le8(seed) ++ key)` seeds |
| f64 | | `std.f64.{floor, ceil, trunc, round, round_half_even, fract, copysign, is_finite, scalbn, pow2, exp, ln, sin, cos, tan, atan, atan2, acos, pow, to_text}` | ADR-1160: only correctly rounded operations, no fused multiply-add; the transcendental functions transcribe the pure-Rust `libm` crate operation for operation, so every target returns its bits. `sin`/`cos`/`tan` of `|x| >= 2^20*pi/2` fail by name (no Payne-Hanek reduction); `to_text(x)` is the shortest round-trip text as serde_json and zmij write it (`NaN`, `inf`, `-inf` for the non-finite values) |
| text | | `std.char.{is_whitespace, is_control, is_ascii*, code}`, `std.str.{chars, char_len, trim*, lower_ascii, upper_ascii, has_control, is_printable_ascii, prefix_bytes, prefix_chars, starts_with, ends_with, find, contains, nfd, nfc, is_nfc}` | Unicode `White_Space` and `Cc`; `nfd`, `nfc` and `is_nfc` are canonical normalization of Unicode 18.0.0 (`docs/unicode-data.md`) |
| Unicode text | | `std.char.{is_alphabetic, is_numeric, is_alphanumeric, is_emoji, is_emoji_presentation, is_emoji_modifier, is_emoji_modifier_base, is_emoji_component, is_extended_pictographic, to_lowercase, to_lowercase_chars, to_uppercase_chars, simple_fold}`, `std.str.{to_lowercase, to_uppercase, graphemes, grapheme_count}` | Unicode 18.0.0 (`docs/unicode-data.md`): `Alphabetic`; numeric is general category `Nd`, `Nl` or `No`; the emoji properties of `emoji-data.txt`; `to_lowercase` is the full default mapping, and on a string with Final_Sigma, as Rust's `str::to_lowercase`; `std.char.to_lowercase` builds a string from a character through a byte buffer (the kernel has no character-to-string primitive), so the Rust target refuses it, and `to_lowercase_chars` gives the same mapping as characters without one; `to_uppercase_chars` and `std.str.to_uppercase` are the full default uppercase mapping (SpecialCasing's unconditional entries, no locale or context rule: `ß` gives `SS`), as Rust's `char::to_uppercase` and `str::to_uppercase`; `simple_fold` is CaseFolding C and S; `graphemes` is the extended grapheme clusters of UAX #29 |

A type with no constructors is written `type T :: .` (WG-6720; it prints back the same way). No value of it exists, so `derive T :: [eq, cmp].` emits the vacuous bodies `T#eq := true` and `T#cmp := Eq` (a `case` over it would need no arms, but the kernel gives `case s []` no type, so none is written; a case over such a value is deferred on WG-6720). A type that carries it, such as `type B :: wrap(v: adt(T, [])) | none().`, derives as any other type once `T` is derived. Lowered to Rust it becomes an `enum` whose only variant is the filler `__Z`: the zero value a local of the type is declared with, which no program builds and on which every match traps (`codegen/Codegen/Rust.lean` section 4); an agreement case checks it.

Phantom type parameters need nothing new: a `type` may declare more parameters than its fields use.

## Spec vocabulary

Spec ids are atoms that map to the WG-6671 store: `AC-RAS-020.4` is the spec record `eid.spec.ac-ras-020.4` and the claim `prop` `eid.claim.ac-ras-020.4`; `cmd:sprite.create` is the implementation `eid.cmd.sprite.create`. An id absent from the spec store is refused with `lang.dangling_id` and its position. Link notes (`satisfies`, `verifies`, `gate`, `surface`, `assumes`: lists, merged and sorted; `emit`, `doc`, `refused(code, "why")`: one each) have a fixed schema.

Claim roles matter to the kernel. A `contract` is protected: every later transaction must re-verify it, so it must be proven (`decide`) or the commit is rejected. A claim that is bounded-checked, not yet stated, or a hole is a `property`.

## Gates (D7)

`gates` live in notes, and the kernel's `requiredProps` is per transaction, so the front end computes it. For every definition a transaction writes, `note D :: gate([TEST..])` lists tests, each test's `verifies` note lists ACs, and `requiredProps` is the set of those ACs' claims. The kernel then refuses the commit when a required claim is missing or disproven, and the front end refuses before that when a gating test verifies nothing or an AC has no claim (`unresolved`). A hole claim is a stated gap: the commit passes and the audit shows `hole`, while emission stays blocked. `noema-lang gates --db DB` is the Datalog audit of the whole store (`Noema.Lang.Gate.auditProgram`): every gated definition with its ACs and their status (`unresolved`, `hole`, `claimed`, `evidenced`), the gating tests that verify nothing, and the ACs the spec's `Gating` field requires of the command that its authored gate does not reach. The command also checks that the audit and the `requiredProps` builder agree.

## Emission

`Noema.Lang.Gate.reachableHoles snapshot roots` lists every hole or refusal reachable from the roots through definitions. The emitters call it before emitting a root and refuse when it is not empty; `noema-lang holes --root ID` is that check.

## Commands

<!-- generated:command-names -->
Commands: `print` `parse` `roundtrip` `check` `fmt` `commit` `show` `gates` `holes` `eval` `std`. Flags: `--db` `--in` `--out` `--author` `--message` `--authorize` `--tier0` `--prefix` `--home` `--root` `--batch` `--fuel`.
<!-- end generated -->

The full usage is in `docs/noema-lang-reference.md`. `commit` builds one `Txn` on the head and goes through `Txn.commit`; the store is never written directly. Run under `plugins/syntax/scripts/sandboxed.sh`.

## Slices

`examples/noema-lang/eidovra-slice/`: `1-palette.nl` (the palette model, REQ-RAS-010/020), `2-sprite-create.nl` (`cmd:sprite.create`, REQ-PXL-498 size rules), `3-status-hole.nl` (a hole and the emission refusal), `negative/` (a gating test that verifies nothing, a disproven gating AC, a dangling id).

## What emitters need

A stable function from root ids to the definitions to emit (`reachableHoles` walks `deps`); the `#names` notes for readable binder names; the `emit` note for targets; and the refusal of holes above. The first runnable slice also needs `decide` over finite domains wider than the kernel now accepts: `all` over `u8` is outside the decidable fragment, so quantified claims are `bounded` (boundary inputs) for now.
