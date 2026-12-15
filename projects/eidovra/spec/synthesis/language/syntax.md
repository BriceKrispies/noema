# Eidos surface syntax

Owner: SYN. This document fixes the lexical rules, literals, units, comments, the grammar and the
round-trip rule for the Eidos textual form. The graph that the text denotes is specified in
`graph-model.md`; the types in `types.md`.

## 1. Language identity

Eidos is the language of procedural generation in Eidovra. A **generator source** is one UTF-8 text
that declares exactly one generator. The source is parsed into a `GenGraph` (`type:GenGraph`), which is
the canonical form. The text is a serialization of that graph; it is never the authority.

Language version: `eidos 1` is the only version in this specification. A source with no version line is
version 1. Version 1 is fixed by ADR-0250.

## 2. Source file

```
source       = [ version_line ] generator_def ;
version_line = "eidos" INT ";" ;
```

A source declares exactly one generator. Text after the closing brace of `generator_def` other than
whitespace and comments is `err:generator.syntax`.

## 3. Lexical rules

3.1 **Encoding.** UTF-8, no byte order mark. A BOM at offset 0 is `err:generator.syntax`. Line
terminators are LF or CRLF; CRLF is read as one line terminator. A source is at most `max_source_bytes`
(1 048 576 bytes, `limits-and-fuel.md` §2); a larger source is rejected before lexing with
`err:generator.limit_exceeded`.

3.2 **Whitespace.** Space U+0020, tab U+0009, CR and LF separate tokens and are otherwise insignificant.
Whitespace is not preserved by the canonical printer (§8).

3.3 **Comments.** Two forms:

| Form | Token | Attachment in the graph |
|---|---|---|
| Line comment | `// ...` to end of line | `GenNode.comments` of the next item in the same scope, in source order; if no following item exists in the scope, `GenScope.trailing_comments` |
| Doc comment | `/// ...` to end of line | `GenNode.doc`; each doc line is one `String` entry, in source order |

Block comments are not part of the language. A `/*` sequence is `err:generator.syntax`. The text of a
comment is the characters after the `//` or `///` token up to, but excluding, the line terminator, with
one leading space removed when present. Comment text is data: it is preserved by the round trip (§8).

3.4 **Identifiers.**

| Class | Pattern | Used for |
|---|---|---|
| Name | `[a-z][a-z0-9_]{0,63}` | binding, parameter and argument names; `GenNodeKey` |
| Type name | `[A-Z][A-Za-z0-9]{0,63}` | type names in annotations (§6) |

A name must not be a keyword (§7.3). Identifiers are ASCII only. An identifier longer than 64 bytes is
`err:generator.syntax`.

3.5 **Keywords.** `eidos generator param let output migrate from rename drop default in true false`. The
names `item`, `index`, `state` and `yield` are reserved (§7.3) and are not keywords outside scope blocks.

3.6 **String literals.** `"` ... `"`. Escapes: `\"`, `\\`, `\n`, `\t`, and `\u{H...}` where `H...` is one to
six hexadecimal digits denoting a Unicode scalar value (surrogates are rejected). A raw LF or CR inside a
string is an error. The unescaped value is at most `max_string_bytes` (4096) bytes; a longer string is
`err:generator.limit_exceeded`. Strings are UTF-8 `SmolStr` values in the graph.

3.7 **Integer literals.** `0 | [1-9][0-9]*`. No leading zeros, no sign in the token (a leading `-` is part
of the literal, §4.4). The value must fit in `i64`; otherwise `err:generator.invalid_literal`.

3.8 **Real literals.** `[0-9]+ "." [0-9]+ ( [eE] [+-]? [0-9]+ )?` or `[0-9]+ [eE] [+-]? [0-9]+`. The numeric
value is the correctly rounded IEEE 754 binary64 value of the decimal token (round to nearest, ties to
even; ADR-0008, contracts §10). A real literal that rounds to infinity is `err:generator.invalid_literal`.

3.9 **Unit suffixes.** An integer or real literal may be followed immediately (no whitespace) by one unit
suffix from §4.1. The suffix must be followed by a character that is not in `[A-Za-z0-9_]`.

3.10 **Operators and punctuation.** `( ) { } [ ] , ; : = -> . + - * / == != < <= > >= && || !`. The arrow
`->` is valid only in `rename` migrations.

## 4. Literals and units

4.1 **Unit table.** A unit literal with suffix `u` denotes the value `magnitude × factor(u)`, computed once at
parse time as one IEEE multiplication of two fixed f64 values, with no FMA. The factors are the nearest
f64 to the stated decimal, or the stated expression evaluated in f64.

| Suffix | Dimension | Factor to SI base unit | Factor value (f64) |
|---|---|---|---|
| `m` | Length | 1 | 1.0 |
| `cm` | Length | 0.01 | 0.01 |
| `mm` | Length | 0.001 | 0.001 |
| `rad` | Angle | 1 | 1.0 |
| `deg` | Angle | π/180 | 0.017453292519943295 |
| `s` | Time | 1 | 1.0 |
| `ms` | Time | 0.001 | 0.001 |
| `kg` | Mass | 1 | 1.0 |
| `g` | Mass | 0.001 | 0.001 |
| `px` | Pixel | 1 | 1.0 |

The base unit of Length is the metre, of Angle the radian, of Time the second, of Mass the kilogram and of
Pixel the pixel (contracts §7.1). For a literal with suffix `u`, `magnitude = parse_f64(token)` (for an
integer token, the integer converted to f64) and `value = magnitude * factor(u)`. The literal's
`GenValue::Scalar` stores both `value` and `unit = Some(UnitLiteral { unit: u, magnitude })`.

An integer literal with a suffix denotes a real value: `4m` is `Scalar<Length>` with magnitude 4.0.
An integer literal without a suffix is `Int`. A real literal without a suffix is `Scalar<Dimensionless>`.

4.2 **Booleans.** `true` and `false` denote `Bool`.

4.3 **Lists.** `[ operand, operand, ... ]` with an optional trailing comma (§6). Every element has the same
type. The empty list `[]` requires an annotation on its binding (`let xs: List<Int> = [];`).

4.4 **Signed numeric literals.** A numeric literal token may carry one leading `-` directly attached to the
digits (`-0.5`, `-3m`). The sign is part of the literal and yields a constant node. The unary operator `-`
(`neg`) applies only to a name operand (`-x`) (§6). The sign of a zero literal is kept: `-0.0` is the f64
negative zero and prints as `-0.0`.

## 5. Constant folding is forbidden

The parser does not fold `-`, `*` or any other operation on literals. `2.0 * 3.0` must be written as two
bindings, each a constant, and one `mul` binding. This keeps every computation a node in the graph
(inspectable, cacheable, fuel-metered). The only literal-level transformation is the unit factor of §4.1.

## 6. Grammar (EBNF)

Notation: `"x"` is a terminal; `IDENT` is a name token; `TYPE_IDENT` is a type-name token; `INT`, `REAL`,
`STRING` are literal tokens; `{ x }` is zero or more; `[ x ]` is optional; `x | y` is an alternative.
Whitespace and comments are skipped between tokens and are attached as trivia (§3.3).

```ebnf
source         = [ version_line ] generator_def ;
version_line   = "eidos" INT ";" ;

generator_def  = "generator" STRING "{" { item } "}" ;

item           = param_decl
               | binding
               | output_decl
               | migrate_decl ;

param_decl     = "param" IDENT ":" type "=" literal
                 [ "in" "[" literal "," literal "]" ] ";" ;

binding        = "let" IDENT [ ":" type ] "=" rhs ";" ;

output_decl    = "output" IDENT ":" type "=" rhs ";" ;

migrate_decl   = "migrate" "from" INT "{" { migration_op } "}" ;
migration_op   = "rename" IDENT "->" IDENT ";"
               | "drop" IDENT ";"
               | "default" IDENT "=" literal ";" ;

rhs            = operand
               | operand binop operand
               | "-" IDENT
               | "!" IDENT
               | IDENT "." IDENT
               | call
               | list_lit
               | "[" "]" ;

binop          = "+" | "-" | "*" | "/" | "==" | "!=" | "<" | "<=" | ">" | ">="
               | "&&" | "||" ;

call           = IDENT "(" [ argument { "," argument } [ "," ] ] ")" ;
argument       = IDENT ":" argument_value ;
argument_value = operand | list_lit | empty_list | scope_block ;
empty_list     = "[" "]" ;

scope_block    = "{" { binding } "yield" operand ";" "}" ;

list_lit       = "[" operand { "," operand } [ "," ] "]" ;

operand        = IDENT | literal ;
literal        = [ "-" ] INT [ unit ] | [ "-" ] REAL [ unit ] | STRING | "true" | "false" ;
unit           = "m" | "cm" | "mm" | "rad" | "deg" | "s" | "ms" | "kg" | "g" | "px" ;

type           = "List" "<" type ">"
               | "Option" "<" type ">"
               | "Scalar" "<" dim ">"
               | "Vec2" "<" dim ">"
               | "Vec3" "<" dim ">"
               | "Raster" "<" color_mode ">"
               | dim_alias
               | simple_type ;
dim_alias      = "Length" | "Angle" | "Time" | "Pixel" | "Mass" | "Real" ;
dim            = "Length" | "Angle" | "Time" | "Pixel" | "Mass" | "Dimensionless" ;
color_mode     = "Rgba" | "Grayscale" ;
simple_type    = "Bool" | "Int" | "Str" | "Quat" | "Transform" | "Curve2" | "Curve3" | "Shape"
               | "Polyline" | "Polygon" | "Mesh3" | "Skeleton" | "Palette" | "Pattern"
               | "Part" | "Parts" ;
```

Notes on the grammar:

- `"[" "]"` as an `rhs` is the empty list; the grammar admits it anywhere, and the type rules require an
  annotation (`types.md` §5.2). As an argument (`empty_list`), its element type is the element type of the catalog
  parameter it binds to, so no annotation is written (`GenArgValue::EmptyList`, `graph-model.md` §4; ADR-0268).
- `binop` appears only with operands that are names or literals. Nested expressions do not exist (§7.1).
  The unary forms `-` and `!` and the field access `.` take a name only; `-2.0` is a signed literal, not
  `neg` applied to a literal (§4.4).
- `scope_block` is an argument value only. It is not a statement and cannot be bound with `let`.
- Items may appear in any order, but name resolution follows declaration order (`graph-model.md` §8, G2),
  so a binding may refer only to names declared earlier.
- `Scalar<dim>` and the alias `dim_alias` denote the same type: `Length` is `Scalar<Length>` and `Real` is
  `Scalar<Dimensionless>`. The canonical printer prints the alias form.
- `Raster<Indexed>` is not a version-1 type. Indexed output is produced by export (`export/`), never by a
  generator, so no Eidos operation returns an indexed raster.

## 7. Restrictions on the grammar

7.1 **A-normal form.** Every `rhs` contains at most one operation. Operands are names or literals. A source
such as `let x = a * (b + c);` is `err:generator.syntax`; the diagnostic names the nested position. Users
write `let s = b + c; let x = a * s;`. Consequently each `let` is exactly one node, and the node keys of
`graph-model.md` §2 are the binding names.

7.2 **Named arguments only.** Every argument of a `call` is `name: value`. A positional argument is
`err:generator.syntax`. Operators are calls whose argument names are fixed by the catalog (`lhs`, `rhs`,
`value`) only when written in the call form; the binary operator form is a sugar that the parser maps to
the call form with those names (`types.md` §5.3).

7.3 **Keywords and reserved names.** `item`, `index`, `state` and `yield` are reserved inside scope blocks
(they are bound implicitly there, `semantics/evaluation.md` §6). A binding or parameter named with a
keyword, or with one of these reserved names, is `err:generator.syntax`. Outside scope blocks `item`,
`index` and `state` are ordinary names.

7.4 **Maximum nesting.** Scope blocks nest to at most `max_scope_depth` (8). Exceeding it is
`err:generator.limit_exceeded`, reported at the opening brace.

## 8. Round trip and canonical printing

8.1 **Canonical printer.** `print : GenGraph -> String` is defined by the rules below and produces the
canonical text `T(G)` for a graph `G`.

```noema syn.print_parse
def syn.print :: gen_graph -> str.
def syn.parse :: str -> gen_graph.
```

`syn.print(G)` is `print(G)` of this section. `syn.parse(S)` is the `GenGraph` into which the source `S` is parsed (section 1); it is
defined for a source that parses, and a source that does not parse has no graph and is refused with the codes of `semantics/errors.md`
(for example `err:generator.syntax`).

- One item per line; four-space indentation per scope level; a single space after `:` and around `=` and
  binary operators; a trailing comma is never printed.
- Items are printed in `GenScope.nodes` order (declaration order). A `param` declared after a binding is printed after
  it. Parameters are not moved to the top (ADR-0268).
- A `Const` node prints as its literal. A scalar with `unit = Some(UnitLiteral { unit, magnitude })` prints
  as `shortest(magnitude)` followed by the suffix of `unit`. A scalar without a unit prints as
  `shortest(value)`. Other constant values print only through the catalog constructors that produce them
  (for example `vec3(x:, y:, z:)` for `Vec3` constants); a constant with no printed form is a printer error
  and does not occur for graphs produced by the parser.
- `shortest(x)` is the shortest decimal string that parses back to the same f64 (the Ryu shortest-digit
  algorithm), written in plain decimal notation when `1e-5 <= |x| < 1e16` and in exponent notation
  otherwise. The printed token always contains `.` or `e`, so it is a real literal. Zero prints as `0.0`
  and negative zero as `-0.0`.
- Doc comments print as `///` lines above the item; line comments print as `//` lines above the item.
  Trailing scope comments print at the end of the scope.
- Operators print infix with the spacing of §8.1; `neg` prints as `-x`; `not` as `!x`; `field` as `x.name`.
- Names and keys print exactly as stored.
- Omitted optional arguments are not printed. Each argument is printed in the order it was supplied in the
  source; the parser records that order in `GenArg` sequence order.

8.2 **Round-trip properties.** For every valid graph `G`:

- `parse(print(G)) == G`, using the equality of `graph-model.md` §6 (spans excluded). Because the magnitude
  is stored, the unit literal round-trips exactly. This holds for every valid graph, including graphs whose `param`
  declarations follow bindings.
- `print(parse(S)) == S` holds for every source `S` already in canonical form (§8.1). For other sources, only
  the idempotence property below holds.
- For every source `S` that parses to `G`: `print(parse(print(G))) == print(G)` (idempotence).
- `Span` values are not part of graph equality. They are recomputed by parsing the canonical text.

8.3 **Whitespace and formatting are not data.** Two sources that differ only in whitespace, or in the
spelling of a numeric literal that denotes the same f64 (`0.090` and `0.09`), produce equal graphs and
identical canonical text. The formatter is the query `qry:generator.format` (`commands.md` §4), which
returns `print(G)`.

## 9. Example

A tapered limb. It is a valid version-1 source, and `print(parse(S))` equals `S` after the rules of §8.1 are
applied.

```
eidos 1;
/// A tapered limb built from one ellipsoid.
generator "limb.tapered" {
    param limb_length: Length = 0.45m in [0.2m, 0.8m];
    param taper_ratio: Real = 0.6 in [0.3, 1.0];
    param chord_error: Length = 0.0005m in [0.0001m, 0.01m];

    // Radius at the root.
    let r0: Length = 0.09m;
    let radii = vec3(x: r0, y: r0, z: limb_length);
    let shaft = ellipsoid(radii: radii, chord_error: chord_error);
    let profile = taper(mesh: shaft, axis: "z", start: 0.0m, end: limb_length,
                        scale_start: 1.0, scale_end: taper_ratio);
    let limb = part(key: "limb", body: profile);

    output parts: Parts = compose(items: [limb]);
}
```

The example uses the catalog operations `vec3`, `ellipsoid`, `taper`, `part` and `compose`
(`nodes/shape-and-topology.md`, `nodes/surface-and-composition.md`). Enumerated arguments such as the `axis`
of `taper` are string literals from a fixed set named by the catalog (`"x"`, `"y"`, `"z"`), never bare names.
Declarations not used by an output still exist in the graph and are type-checked; they are never evaluated
(demand-driven evaluation, `semantics/evaluation.md` §3).
