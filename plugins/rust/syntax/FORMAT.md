# RSYN and RSYB: lossless Rust syntax (WG-6418)

`RSYN` is one `.rs` file's syntax tree; `RSYB` is a bundle of files. The exporter is
`exporter/` (`rsyn-export`, Rust, parser `tree-sitter-rust` 0.24.2 on `tree-sitter` 0.25.2, both pinned
with `=` and locked in `exporter/Cargo.lock`). The Noema side is `RustSyntax/Tree.lean` (decode, encode, print)
and `RustSyntax/Bundle.lean`; `RustSyntaxMain.lean` is the round-trip tool (`lake exe noemarustsyntax`).

Why tree-sitter and not rust-analyzer's `ra_ap_syntax`: no `ra_ap_*` or `rowan` crate is in the local cargo
registry, and nothing is downloaded. tree-sitter is a concrete syntax tree that is error tolerant. It does not
keep whitespace as nodes, so the exporter adds it: every byte of the file that no token covers becomes a `gap`
item. The tree therefore covers the file exactly, whatever the parser did, and printing it is
concatenation of leaf texts.

## Numbers and strings

* `number`: unsigned LEB128, shortest form (a trailing zero group is refused), at most 10 bytes.
* `bytes`: `number` length, then that many bytes. Token text is raw file bytes, not required to be UTF-8.
  Paths in a bundle are UTF-8.

## RSYN v1 (one file)

```
file    := "RSYN" version(=1) abi kindCount sourceLen item
abi        number   tree-sitter ABI version of the grammar (15 for tree-sitter-rust 0.24.2)
kindCount  number   number of node kinds of the grammar (355)
sourceLen  number   the file's length in bytes
item    := header body
header  := number   kind * 4 + form
body    := (form 0 token)    bytes
         | (form 1 branch)   count item^count          -- children in source order
         | (form 2 gap)      bytes                     -- kind is 0
         | (form 3 missing)  (nothing)                 -- zero-width token the parser inserted
```

The stream is pre-order. The first item is the root, always a branch (`source_file`;
its code is in the table below). The file ends exactly when the root's subtree ends.
The decoder accepts only this canonical encoding, so `encode (decode b) = b`.

Form codes: `0` token, `1` branch, `2` gap, `3` missing.

Kind codes are tree-sitter `kind_id` values (aliases keep their alias id) of tree-sitter-rust 0.24.2. Code 0 is
`end`, never used by a node; a gap's kind is 0 by rule. The table of every code is at the end of this file
(`rsyn-export kinds` prints it). A parse error is the node kind `ERROR`; no `MISSING` node occurs in the
exported files, and `missing` items would carry the kind of the token the parser expected.

What the printer reproduces: the text of every `token` and `gap` item, in order. A `branch` has no text of its
own. Field names (tree-sitter's `name:` labels) are not recorded; they are a function of kind and position in
the grammar and are not needed for the bytes.

Gaps are almost always runs of space, tab, CR and LF. The grammar leaves other text uncovered in one place:
the body text of line comments (`line_comment` node), which become gaps inside the comment node (8,244 gaps in
`modules/` and `crates/`, all inside `line_comment`). They are still bytes of the file and still printed. A
UTF-8 byte order mark, and any non-UTF-8 bytes, are covered the same way (a gap, or a token's text).

## RSYB v1 (a bundle)

```
bundle  := "RSYB" version(=1) count entry^count
entry   := path(bytes, UTF-8, relative to --base, '/' separators) blob(bytes, an RSYN file)
```

Entries are sorted by the path's bytes. A bundle is a pure function of the files' bytes and the pinned grammar,
so two exports give identical bytes.

## Commands

```
# build the exporter (offline; output outside the source tree)
CARGO_TARGET_DIR=out/rsyn-target cargo build --release --offline --manifest-path plugins/rust/syntax/exporter/Cargo.toml
# export a tree of files (paths are relative to --base)
out/rsyn-target/release/rsyn-export.exe bundle --base C:/dev/rho --out out/rsyn/all.rsyb modules crates
out/rsyn-target/release/rsyn-export.exe stats  --base C:/dev/rho modules crates     # per-kind node counts
# round trip: reads each file itself, decodes, prints, compares, re-encodes
lake build noemarustsyntax && .lake/build/bin/noema-rust-syntax.exe out/rsyn/all.rsyb C:/dev/rho
```

## Measured (rho at the time of the run)

| Set | Files | Source bytes | Blob bytes | Nodes | Tokens | Branches | Gaps |
|---|---|---|---|---|---|---|---|
| `crates/nyn-source` | 6 | 74,496 | 116,160 | 15,759 | 8,589 | 4,501 | 2,669 |
| `modules/` and `crates/` | 683 (506 + 177) | 13,280,829 | 21,588,799 | 3,188,283 | 1,778,317 | 877,958 | 532,008 |

The blob is about 1.6 times the source. No `ERROR` or `MISSING` node occurs in those files. Round trip:
0 mismatches in both sets, CR bytes in 0 files, BOM in 0 files. Edge files (CRLF, BOM, non-UTF-8 bytes in a string
and a comment, empty, blank, no final newline, a syntax-error file with 3 `ERROR` nodes) also round-trip, and a
flipped blob byte is reported with its file and the first differing offset.

SHA-256 of the bundles (two exports each, identical):
`crates/nyn-source` `a78f4941a2838e193a38d0a310424995c23a8e241168f9a4eb6ee4c9da05d59d`;
`modules` + `crates` `d3806653c07438b516a06d1f49354a1fe0170d1270175088a8cead1ef76f05dd`.

## Kind codes (tree-sitter-rust 0.24.2)

| code | named | name |
|---|---|---|
| 0 | anon | `end` |
| 1 | named | `identifier` |
| 2 | anon | `;` |
| 3 | anon | `macro_rules!` |
| 4 | anon | `(` |
| 5 | anon | `)` |
| 6 | anon | `[` |
| 7 | anon | `]` |
| 8 | anon | `{` |
| 9 | anon | `}` |
| 10 | anon | `=>` |
| 11 | anon | `:` |
| 12 | anon | `$` |
| 13 | anon | `token_repetition_pattern_token1` |
| 14 | anon | `+` |
| 15 | anon | `*` |
| 16 | anon | `?` |
| 17 | anon | `block` |
| 18 | anon | `expr` |
| 19 | anon | `expr_2021` |
| 20 | anon | `ident` |
| 21 | anon | `item` |
| 22 | anon | `lifetime` |
| 23 | anon | `literal` |
| 24 | anon | `meta` |
| 25 | anon | `pat` |
| 26 | anon | `pat_param` |
| 27 | anon | `path` |
| 28 | anon | `stmt` |
| 29 | anon | `tt` |
| 30 | anon | `ty` |
| 31 | anon | `vis` |
| 32 | named | `primitive_type` |
| 33 | named | `primitive_type` |
| 34 | named | `primitive_type` |
| 35 | named | `primitive_type` |
| 36 | named | `primitive_type` |
| 37 | named | `primitive_type` |
| 38 | named | `primitive_type` |
| 39 | named | `primitive_type` |
| 40 | named | `primitive_type` |
| 41 | named | `primitive_type` |
| 42 | named | `primitive_type` |
| 43 | named | `primitive_type` |
| 44 | named | `primitive_type` |
| 45 | named | `primitive_type` |
| 46 | named | `primitive_type` |
| 47 | named | `primitive_type` |
| 48 | named | `primitive_type` |
| 49 | anon | `-` |
| 50 | anon | `/` |
| 51 | anon | `%` |
| 52 | anon | `^` |
| 53 | anon | `!` |
| 54 | anon | `&` |
| 55 | anon | `|` |
| 56 | anon | `&&` |
| 57 | anon | `||` |
| 58 | anon | `<<` |
| 59 | anon | `>>` |
| 60 | anon | `+=` |
| 61 | anon | `-=` |
| 62 | anon | `*=` |
| 63 | anon | `/=` |
| 64 | anon | `%=` |
| 65 | anon | `^=` |
| 66 | anon | `&=` |
| 67 | anon | `|=` |
| 68 | anon | `<<=` |
| 69 | anon | `>>=` |
| 70 | anon | `=` |
| 71 | anon | `==` |
| 72 | anon | `!=` |
| 73 | anon | `>` |
| 74 | anon | `<` |
| 75 | anon | `>=` |
| 76 | anon | `<=` |
| 77 | anon | `@` |
| 78 | anon | `_` |
| 79 | anon | `.` |
| 80 | anon | `..` |
| 81 | anon | `...` |
| 82 | anon | `..=` |
| 83 | anon | `,` |
| 84 | anon | `::` |
| 85 | anon | `->` |
| 86 | anon | `#` |
| 87 | anon | `'` |
| 88 | anon | `as` |
| 89 | anon | `async` |
| 90 | anon | `await` |
| 91 | anon | `break` |
| 92 | anon | `const` |
| 93 | anon | `continue` |
| 94 | anon | `default` |
| 95 | anon | `enum` |
| 96 | anon | `fn` |
| 97 | anon | `for` |
| 98 | anon | `gen` |
| 99 | anon | `if` |
| 100 | anon | `impl` |
| 101 | anon | `let` |
| 102 | anon | `loop` |
| 103 | anon | `match` |
| 104 | anon | `mod` |
| 105 | anon | `pub` |
| 106 | anon | `return` |
| 107 | anon | `static` |
| 108 | anon | `struct` |
| 109 | anon | `trait` |
| 110 | anon | `type` |
| 111 | anon | `union` |
| 112 | anon | `unsafe` |
| 113 | anon | `use` |
| 114 | anon | `where` |
| 115 | anon | `while` |
| 116 | anon | `extern` |
| 117 | anon | `ref` |
| 118 | anon | `else` |
| 119 | anon | `in` |
| 120 | anon | `<` |
| 121 | anon | `dyn` |
| 122 | named | `mutable_specifier` |
| 123 | anon | `raw` |
| 124 | anon | `yield` |
| 125 | anon | `move` |
| 126 | anon | `try` |
| 127 | named | `integer_literal` |
| 128 | anon | `"` |
| 129 | named | `char_literal` |
| 130 | named | `escape_sequence` |
| 131 | anon | `true` |
| 132 | anon | `false` |
| 133 | anon | `//` |
| 134 | anon | `line_comment_token1` |
| 135 | anon | `line_comment_token2` |
| 136 | anon | `line_comment_token3` |
| 137 | anon | `!` |
| 138 | anon | `/` |
| 139 | anon | `/*` |
| 140 | anon | `*/` |
| 141 | named | `shebang` |
| 142 | named | `self` |
| 143 | named | `super` |
| 144 | named | `crate` |
| 145 | named | `metavariable` |
| 146 | named | `string_content` |
| 147 | anon | `"` |
| 148 | anon | `_raw_string_literal_start` |
| 149 | named | `string_content` |
| 150 | anon | `_raw_string_literal_end` |
| 151 | named | `float_literal` |
| 152 | named | `outer_doc_comment_marker` |
| 153 | named | `inner_doc_comment_marker` |
| 154 | anon | `_block_comment_content` |
| 155 | named | `doc_comment` |
| 156 | anon | `_error_sentinel` |
| 157 | named | `source_file` |
| 158 | anon | `_statement` |
| 159 | named | `empty_statement` |
| 160 | named | `expression_statement` |
| 161 | named | `macro_definition` |
| 162 | named | `macro_rule` |
| 163 | anon | `_token_pattern` |
| 164 | named | `token_tree_pattern` |
| 165 | named | `token_binding_pattern` |
| 166 | named | `token_repetition_pattern` |
| 167 | named | `fragment_specifier` |
| 168 | named | `token_tree` |
| 169 | named | `token_repetition` |
| 170 | named | `attribute_item` |
| 171 | named | `inner_attribute_item` |
| 172 | named | `attribute` |
| 173 | named | `mod_item` |
| 174 | named | `foreign_mod_item` |
| 175 | named | `declaration_list` |
| 176 | named | `struct_item` |
| 177 | named | `union_item` |
| 178 | named | `enum_item` |
| 179 | named | `enum_variant_list` |
| 180 | named | `enum_variant` |
| 181 | named | `field_declaration_list` |
| 182 | named | `field_declaration` |
| 183 | named | `ordered_field_declaration_list` |
| 184 | named | `extern_crate_declaration` |
| 185 | named | `const_item` |
| 186 | named | `static_item` |
| 187 | named | `type_item` |
| 188 | named | `function_item` |
| 189 | named | `function_signature_item` |
| 190 | named | `function_modifiers` |
| 191 | named | `where_clause` |
| 192 | named | `where_predicate` |
| 193 | named | `impl_item` |
| 194 | named | `trait_item` |
| 195 | named | `associated_type` |
| 196 | named | `trait_bounds` |
| 197 | named | `higher_ranked_trait_bound` |
| 198 | named | `removed_trait_bound` |
| 199 | named | `type_parameters` |
| 200 | named | `const_parameter` |
| 201 | named | `type_parameter` |
| 202 | named | `lifetime_parameter` |
| 203 | named | `let_declaration` |
| 204 | named | `use_declaration` |
| 205 | anon | `_use_clause` |
| 206 | named | `scoped_use_list` |
| 207 | named | `use_list` |
| 208 | named | `use_as_clause` |
| 209 | named | `use_wildcard` |
| 210 | named | `parameters` |
| 211 | named | `self_parameter` |
| 212 | named | `variadic_parameter` |
| 213 | named | `parameter` |
| 214 | named | `extern_modifier` |
| 215 | named | `visibility_modifier` |
| 216 | anon | `_type` |
| 217 | named | `bracketed_type` |
| 218 | named | `qualified_type` |
| 219 | named | `lifetime` |
| 220 | named | `array_type` |
| 221 | named | `for_lifetimes` |
| 222 | named | `function_type` |
| 223 | named | `tuple_type` |
| 224 | named | `unit_type` |
| 225 | named | `generic_function` |
| 226 | named | `generic_type` |
| 227 | named | `generic_type_with_turbofish` |
| 228 | named | `bounded_type` |
| 229 | named | `use_bounds` |
| 230 | named | `type_arguments` |
| 231 | named | `type_binding` |
| 232 | named | `reference_type` |
| 233 | named | `pointer_type` |
| 234 | named | `never_type` |
| 235 | named | `abstract_type` |
| 236 | named | `dynamic_type` |
| 237 | anon | `_expression_except_range` |
| 238 | anon | `_expression` |
| 239 | named | `macro_invocation` |
| 240 | named | `token_tree` |
| 241 | anon | `_delim_tokens` |
| 242 | anon | `_non_delim_token` |
| 243 | named | `scoped_identifier` |
| 244 | named | `scoped_type_identifier` |
| 245 | named | `scoped_type_identifier` |
| 246 | named | `range_expression` |
| 247 | named | `unary_expression` |
| 248 | named | `try_expression` |
| 249 | named | `reference_expression` |
| 250 | named | `binary_expression` |
| 251 | named | `assignment_expression` |
| 252 | named | `compound_assignment_expr` |
| 253 | named | `type_cast_expression` |
| 254 | named | `return_expression` |
| 255 | named | `yield_expression` |
| 256 | named | `call_expression` |
| 257 | named | `arguments` |
| 258 | named | `array_expression` |
| 259 | named | `parenthesized_expression` |
| 260 | named | `tuple_expression` |
| 261 | named | `unit_expression` |
| 262 | named | `struct_expression` |
| 263 | named | `field_initializer_list` |
| 264 | named | `shorthand_field_initializer` |
| 265 | named | `field_initializer` |
| 266 | named | `base_field_initializer` |
| 267 | named | `if_expression` |
| 268 | named | `let_condition` |
| 269 | anon | `_let_chain` |
| 270 | anon | `_condition` |
| 271 | named | `else_clause` |
| 272 | named | `match_expression` |
| 273 | named | `match_block` |
| 274 | named | `match_arm` |
| 275 | named | `match_arm` |
| 276 | named | `match_pattern` |
| 277 | named | `while_expression` |
| 278 | named | `loop_expression` |
| 279 | named | `for_expression` |
| 280 | named | `const_block` |
| 281 | named | `closure_expression` |
| 282 | named | `closure_parameters` |
| 283 | named | `label` |
| 284 | named | `break_expression` |
| 285 | named | `continue_expression` |
| 286 | named | `index_expression` |
| 287 | named | `await_expression` |
| 288 | named | `field_expression` |
| 289 | named | `unsafe_block` |
| 290 | named | `async_block` |
| 291 | named | `gen_block` |
| 292 | named | `try_block` |
| 293 | named | `block` |
| 294 | anon | `_pattern` |
| 295 | named | `generic_pattern` |
| 296 | named | `tuple_pattern` |
| 297 | named | `slice_pattern` |
| 298 | named | `tuple_struct_pattern` |
| 299 | named | `struct_pattern` |
| 300 | named | `field_pattern` |
| 301 | named | `remaining_field_pattern` |
| 302 | named | `mut_pattern` |
| 303 | named | `range_pattern` |
| 304 | named | `ref_pattern` |
| 305 | named | `captured_pattern` |
| 306 | named | `reference_pattern` |
| 307 | named | `or_pattern` |
| 308 | anon | `_literal` |
| 309 | anon | `_literal_pattern` |
| 310 | named | `negative_literal` |
| 311 | named | `string_literal` |
| 312 | named | `raw_string_literal` |
| 313 | named | `boolean_literal` |
| 314 | named | `line_comment` |
| 315 | anon | `_line_doc_comment_marker` |
| 316 | named | `inner_doc_comment_marker` |
| 317 | named | `outer_doc_comment_marker` |
| 318 | named | `block_comment` |
| 319 | anon | `_block_doc_comment_marker` |
| 320 | anon | `source_file_repeat1` |
| 321 | anon | `macro_definition_repeat1` |
| 322 | anon | `token_tree_pattern_repeat1` |
| 323 | anon | `token_tree_repeat1` |
| 324 | anon | `_non_special_token_repeat1` |
| 325 | anon | `declaration_list_repeat1` |
| 326 | anon | `enum_variant_list_repeat1` |
| 327 | anon | `enum_variant_list_repeat2` |
| 328 | anon | `field_declaration_list_repeat1` |
| 329 | anon | `ordered_field_declaration_list_repeat1` |
| 330 | anon | `function_modifiers_repeat1` |
| 331 | anon | `where_clause_repeat1` |
| 332 | anon | `trait_bounds_repeat1` |
| 333 | anon | `type_parameters_repeat1` |
| 334 | anon | `use_list_repeat1` |
| 335 | anon | `parameters_repeat1` |
| 336 | anon | `for_lifetimes_repeat1` |
| 337 | anon | `tuple_type_repeat1` |
| 338 | anon | `use_bounds_repeat1` |
| 339 | anon | `type_arguments_repeat1` |
| 340 | anon | `delim_token_tree_repeat1` |
| 341 | anon | `arguments_repeat1` |
| 342 | anon | `tuple_expression_repeat1` |
| 343 | anon | `field_initializer_list_repeat1` |
| 344 | anon | `match_block_repeat1` |
| 345 | anon | `match_arm_repeat1` |
| 346 | anon | `closure_parameters_repeat1` |
| 347 | anon | `tuple_pattern_repeat1` |
| 348 | anon | `slice_pattern_repeat1` |
| 349 | anon | `struct_pattern_repeat1` |
| 350 | anon | `string_literal_repeat1` |
| 351 | named | `field_identifier` |
| 352 | named | `let_chain` |
| 353 | named | `shorthand_field_identifier` |
| 354 | named | `type_identifier` |
