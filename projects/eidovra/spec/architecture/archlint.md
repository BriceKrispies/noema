# Architecture linter (eidovra-archlint)

Owner: ARCH. Subsystem index: [index.md](index.md). Crate: `eidovra-archlint` (tool, [crate-graph.md](crate-graph.md) §2.3).
Decision: [ADR-0105](../decisions/ADR-0105.md). Lints that the compiler and clippy can express are in
[enforcement-lints.md](enforcement-lints.md).

`eidovra-archlint` is a command-line tool that reads the workspace and exits non-zero on any violation.
It parses Rust source with `syn` (full feature set, spans kept), reads manifests with `toml`, and reads the
dependency graph with `cargo_metadata`. It never builds code and never runs the crates it checks. Every rule
is decided syntactically and by name resolution inside the workspace; the approximations are stated per rule
in §3 (DEF-ARCH-R1-135).

## 1. Run

```
eidovra-archlint --workspace <path> [--rule ARCH-LINT-NNN] [--format json|text]
eidovra-archlint --self-test
```

- Exit code 0: no violation. Exit code 1: at least one violation. Exit code 2: the tool itself failed
  (I/O error, unparsable source). Exit code 2 is a failure of the stack verification, never a pass.
- Each violation is one JSON line: `{"rule": "ARCH-LINT-0nn", "file": "<repo-relative path>", "line": <u32>, "column": <u32>, "message": "<text>"}`.
- Paths are repository-relative with `/` separators on every platform.
- The tool reads `cargo metadata --format-version 1` (no `--no-deps`) so transitive edges are present.
- The workspace scan excludes `crates/eidovra-fixtures/fixtures/` (§4). Fixture manifests are never workspace members.

## 2. Scope terms

- **Core source**: every `.rs` file of a core crate under `src/`, excluding every item with `#[cfg(test)]`
  and every file under the crate's `tests/` directory (which are compiled only for tests).
- **Boundary source**: every `.rs` file of a boundary crate under `src/` and `tests/`.
- **Layer types**: the closure, by name, of the roots `AppState`, `SessionState`, `ProjectState`, `DerivedStore`,
  `DerivedEntry`, `DerivedValue`, `OpenDocument`, `JobRecord`, `DiagRing`, `DiagRecord`, `ProjectState`.
  The closure adds every struct or enum name that appears in a field type of a member of the set, when the
  name is defined in a core crate of the workspace. Name-based closure over-approximates; it never misses a
  type that is reachable by name. Generic arguments are followed.
- **Registry names**: the names of the `cmd:` and `qry:` identifiers of `spec/traceability/registry.json`.

## 3. Rules

Each rule has an ID, a scope, the exact check and the failure message. Every rule has one violating and
one passing fixture (§4).

| ID | Scope | Check | Failure message |
|---|---|---|---|
| ARCH-LINT-001 | workspace | The set of member package names equals the 47 names of crate-graph §2 (ADR-0023, ADR-0135, ADR-0107); the only `bin` targets are `eidovra-app-native`, `eidovra-app-web`, `eidovra-cli` (binary `eidovra-headless`, ADR-0137) and `eidovra-archlint`. | `workspace member set differs from crate-graph §2` |
| ARCH-LINT-002 | each member | `Cargo.toml` `[package.metadata.eidovra]` has `class` and `owner` equal to crate-graph §2, and `source` equal to crate-graph §1.1 (`noema` for core, `trusted` for boundary, absent for tool). | `missing or wrong class/owner/source metadata` |
| ARCH-LINT-003 | core crates | No `build.rs` file, and no `build` key in `Cargo.toml`. | `build script in core crate` |
| ARCH-LINT-004 | core source, layer types | Syntactic: no field of a layer type has a type path whose last segment is one of `Cell`, `RefCell`, `UnsafeCell`, `Mutex`, `RwLock`, `Condvar`, any name starting with `Atomic`, `OnceCell`, `OnceLock`, `LazyLock`, `Rc`, `Weak`, `Sender`, `Receiver`, `File`, `TcpStream`, or is a `dyn` type or a `fn`-closure trait object (`Box<dyn ...>`, `Arc<dyn ...>`). | `interior mutability or handle in layer type` |
| ARCH-LINT-005 | core source, layer types | Every field type of every layer type is, syntactically, one of: a primitive, `String`, `SmolStr`, an `Id<_>`, `Vec`, `Vector`, `OrdMap`, `OrdSet`, `Option`, `Result`, `Arc<_>`, `Box<_>`, a tuple, an array, or a path whose last segment is a layer type or another type defined in a core crate. | `layer field has a non-value type` |
| ARCH-LINT-006 | core source | No path, type or method name `rand`, `getrandom`, `thread_rng`, `OsRng`, `SmallRng`, `StdRng`, `RandomState` or `random` outside `#[cfg(test)]`. | `randomness outside Seed` |
| ARCH-LINT-007 | core source | No `static mut` item; no `thread_local!` macro invocation. | `static mut or thread_local in core` |
| ARCH-LINT-008 | core source | No path or macro of enforcement-lints §4.2 appears outside `#[cfg(test)]`; no call path ending in `process::exit`, `process::abort` or `Command::new`. | `effectful path in core: <path>` |
| ARCH-LINT-009 | core and boundary source | No `unsafe` block, `unsafe fn` or `unsafe impl` in core source; in boundary source only in the crates listed in enforcement-lints §1.1 under the exception list, which is empty at creation. | `unsafe outside permitted crate` |
| ARCH-LINT-010 | `eidovra-ui` source | Every path that begins with `eidovra_core` names one of: `AppState`, `Command`, `CommandEnvelope`, `ExecutionMode`, `Precondition`, `QueryRequest`, `QueryEnvelope`, `QueryResult`, `QueryError`, `CommandError`, `query` (the list of crate-graph §3.2). Every path beginning with `eidovra_runtime` is rejected. Every other `eidovra_*` path is rejected, except the items of `eidovra_model`, `eidovra_ui_model`, `eidovra_design`, `eidovra_view` and `eidovra_gpu` allowed by crate-graph §3.2. | `UI uses domain item: <path>` |
| ARCH-LINT-011 | core source | No function in a core crate (any visibility, including private, and any trait method) has a parameter of type `&mut T` where `T` is a layer type (§2), nor a `&mut self` receiver on a layer type. A `&mut` parameter of a type that is not a layer type is permitted, because the value is then local to the caller's computation (contracts §2 rule 3). | `&mut layer value in core signature` |
| ARCH-LINT-012 | workspace | Syntactic: an assignment (`=` or a compound assignment) whose left side is a field access named `session`, `derived`, `project` or `ui` is reported, unless it is in `eidovra-runtime::apply`, or its left side's root identifier is a local `let mut` binding of the enclosing function in `eidovra-core` (the transition implementation assigns its own locals). Every call of `transition` or `Runtime::apply` outside its permitted module is reported. Permitted: `Runtime::apply` in `eidovra-runtime`, and `transition` calls in `eidovra-core` tests, `eidovra-conformance`, and `eidovra-fixtures`. | `AppState written outside transition/apply` |
| ARCH-LINT-013 | core source | No `HashMap`, `HashSet`, `hash_map`, `hash_set` or `RandomState` path, and no `.iter()`, `.keys()` or `.values()` call on a value whose declared type is a hash collection. | `hash-ordered collection in core` |
| ARCH-LINT-014 | core source; geometry closure | (a) No method call or path call (`x.sin()`, `f64::sin(x)`, `<f64>::sin(x)`) named `sin`, `cos`, `tan`, `asin`, `acos`, `atan`, `atan2`, `sinh`, `cosh`, `tanh`, `exp`, `exp2`, `exp_m1`, `ln`, `ln_1p`, `log`, `log2`, `log10`, `powf`, `powi`, `cbrt`, `hypot`, `mul_add`, outside `crates/eidovra-math/src/`. (b) The normal-dependency closure of `eidovra-geometry` names no external crate except `libm`, which it reaches only through `eidovra-math` (ADR-0109, ADR-0015; the elementary functions are Noema definitions). | `non-libm transcendental or FMA` / `third-party crate in geometry closure` |
| ARCH-LINT-015 | core source | Core crate root has `#![forbid(unsafe_code)]`; every `allow` attribute is one of the two permitted forms of enforcement-lints §1.2 and §2.2. No `#![allow]` at crate level. | `lint silenced in core` |
| ARCH-LINT-016 | core source | No macro invocation of `panic`, `unreachable`, `unimplemented`, `assert`, `assert_eq`, `assert_ne`, `debug_assert`, `debug_assert_eq` or `debug_assert_ne`, no method call `unwrap`, `expect`, `unwrap_err` or `expect_err`, and no index expression (`a[i]`, `a[range]`), outside `#[cfg(test)]`. Index expressions are replaced by `get`. | `panicking construct in core` |
| ARCH-LINT-017 | each member manifest | No `[dependencies]` or `[dev-dependencies]` entry of a core member names a crate of enforcement-lints §4.1. No entry of any member names an external crate that crate-graph §4 does not allow for that member's class and name; §4 is the allow-list table (ADR-0137). | `external crate not allowed for member by crate-graph §4` |
| ARCH-LINT-018 | `eidovra-core` | The `Command` enum has one variant per namespace of contracts §9.1 plus E1–E3, the variant names map to `cmd:` identifiers by commands.md §1.1, and every `match` whose scrutinee is a path named `command` has no wildcard arm (`_` or a bare binding). The mapped names equal the `cmd:` identifiers of the registry. | `Command variants differ from cmd: registry` |
| ARCH-LINT-019 | `eidovra-core` | The `QueryRequest` enum has one variant per namespace that has a `qry:` identifier (queries.md §1), each variant mapping to `qry:` identifiers by the rule of ARCH-LINT-018, and the mapped names equal the `qry:` identifiers of the registry minus the names of `HOST_ANSWERED_QUERIES` (queries.md §7; the host-answered class has no `QueryRequest` variant, and a variant that maps to one is reported). | `QueryRequest variants differ from qry: registry` |
| ARCH-LINT-020 | workspace | For every workspace member A and every normal dependency B that is a member, the pair (A, B) is in crate-graph §3.1–§3.3 or is a universal edge of §3.5, and every row of §3.1–§3.3 is present in the manifests (ADR-0119). | `dependency edge not permitted by crate-graph §3` |
| ARCH-LINT-021 | core crates | The transitive closure of normal and dev-dependencies of each core crate (crate-graph §3.4, DEF-ARCH-R1-803), from the `cargo metadata` resolve graph for `x86_64-unknown-linux-gnu` and `wasm32-unknown-unknown`, contains none of: boundary crates, `eidovra-conformance`, and every name of enforcement-lints §4.1. | `core crate reaches forbidden crate: <path>` |
| ARCH-LINT-022 | workspace | Every `DomainEvent::Owned` construction names a `(namespace, name)` pair named by an `evt:` table row of the workspace specifications (domain-events.md §7). In addition, the command that emits the event belongs to the same area as the namespace of the event (domain-events.md §2, ADR-0092 item 4, AC-ARCH-167.1): an `evt:` row whose emitting command is of another area than the namespace owner is reported. | `undeclared domain event name` or `domain event emitted by a command of another area` |
| ARCH-LINT-023 | `eidovra-ui` source | No call to `transition`, `apply`, `Runtime::apply` or `Effect` constructors appears; UI code produces `CommandEnvelope` values and calls `query` only. | `UI calls transition, apply or builds Effect` |
| ARCH-LINT-024 | core source | No function named `main` and no `#[no_mangle]` item. | `process entry point in core` |
| ARCH-LINT-025 | `eidovra-seed` and every caller of `new_derive_key` | The argument of every `new_derive_key` call is a string literal, or a path to a `const` item of the same crate whose initializer is a string literal. | `derive-key context is not constant` |
| ARCH-LINT-026 | core source | No `mem::swap`, `mem::replace`, `mem::take` whose argument's root identifier is a parameter of a layer type (§2). Local values are exempt. | `in-place swap of layer value` |
| ARCH-LINT-027 | each member | `Cargo.toml` has `[lints] workspace = true`. | `lint tables not inherited` |
| ARCH-LINT-028 | each core crate directory | `clippy.toml` is byte-identical to enforcement-lints §2.3. | `core clippy.toml differs from canonical` |

Scope notes and approximations:

- ARCH-LINT-012 is syntactic. A mutation through a helper that receives `&mut AppState` is impossible
  because ARCH-LINT-011 forbids the parameter in core, and the only `&mut AppState` in the workspace is the
  runtime's own field (checked by the same rule).
- ARCH-LINT-013 is conservative: it forbids the types, not only their iteration, so that the rule
  does not depend on type inference. The `.iter()`, `.keys()`, `.values()` check applies to a binding whose
  declared or constructed type is named in the same function.
- ARCH-LINT-021 uses resolved features; a feature that adds a forbidden crate fails the rule even if
  the default feature set does not.
- Type-dependent rules (004, 005, 011, 018, 019, 026) use the name-based closure of §2 and the
  syntactic forms stated in the row. A form the tool cannot decide is a tool failure (exit 2), not a pass.

## 4. Fixtures

`eidovra-fixtures` is a tool crate of the workspace, never published, with one directory per rule:
`crates/eidovra-fixtures/fixtures/ARCH-LINT-0nn/violating/` and `.../passing/`. Each violating fixture
is a minimal crate (or source file set) that contains exactly one violation of its rule and nothing
else that another rule would report. Each passing fixture is the minimal correct version. The archlint
self-test runs the tool on every fixture and checks that the violating fixture reports exactly its own
rule code once and the passing fixture reports nothing.

- The workspace scan (`--workspace`) excludes `crates/eidovra-fixtures/fixtures/` and never reads fixture manifests as members.
- Rules ARCH-LINT-001, 002 and 020 use a fixture workspace (a set of manifests). `--self-test` materialises each
  fixture workspace in a temporary directory under `target/archlint-fixtures/<rule>/` and runs the tool there.
- The fixture for AC-ARCH-112.1 (a core crate that adds `rand`) is materialised the same way: the self-test copies
  the workspace manifests to the temporary directory and adds the line to the copy of `eidovra-core`'s manifest.
  The real manifest is never changed.

### 4.1 Named case fixtures

Twelve named fixtures sit beside the 56 rule fixtures: seven rule cases (the two added cases are the host-answered query case of ARCH-LINT-019 and the cross-area emitter case of ARCH-LINT-022), two cases for a conformance dev-dependency (DEF-ARCH-R6-315, DEF-ARCH-R2-111) and three exit-code-2 cases (AC-ARCH-122.1). Each is a directory under
`crates/eidovra-fixtures/fixtures/<rule>/<case>/`, the three exit-code-2 cases under `crates/eidovra-fixtures/fixtures/exit-2/<case>/`. The self-test reports exactly the expected diagnostic, or exactly the expected exit code, for each.
The cases cover DEF-ARCH-R3-120 (the `eidovra_view` path of ARCH-LINT-010) and DEF-ARCH-R3-121 (ARCH-LINT-021 on
dev-dependencies and ARCH-LINT-002 on a missing `source` key).

| Fixture | Rule | Input | Expected |
|---|---|---|---|
| `ARCH-LINT-010/named-view-passing` | ARCH-LINT-010 | `eidovra-ui` source with `use eidovra_view::view_*;` (one `view_*` function), `use eidovra_core::AppState;` and `use eidovra_ui_model::HostSnapshot;` (ADR-0144) | zero diagnostics |
| `ARCH-LINT-021/devdep-violating` | ARCH-LINT-021 | core crate whose `[dev-dependencies]` lists the boundary crate `eidovra-runtime` | one diagnostic: `core crate reaches forbidden crate: eidovra-runtime` |
| `ARCH-LINT-021/devdep-passing` | ARCH-LINT-021 | the same core crate, with `[dev-dependencies]` listing the core crate `eidovra-seed` | zero diagnostics |
| `ARCH-LINT-021/devdep-conformance-violating` | ARCH-LINT-021 | core crate `eidovra-geometry` whose `[dev-dependencies]` lists the tool crate `eidovra-conformance` (crate-graph §3.4) | one diagnostic: `core crate reaches forbidden crate: eidovra-conformance` |
| `ARCH-LINT-021/devdep-conformance-passing` | ARCH-LINT-021 | the same core crate with `[dev-dependencies]` listing no tool or boundary crate | zero diagnostics |
| `exit-2/syntax-error` | none | a core crate source file `src/lib.rs` that does not parse | exit code 2, no pass line, no rule diagnostic |
| `exit-2/missing-manifest` | none | a workspace member directory without `Cargo.toml` | exit code 2, no pass line, no rule diagnostic |
| `exit-2/unreadable-file` | none | a `.rs` file of a member whose bytes are not valid UTF-8 (so it cannot be read as source on every host) | exit code 2, no pass line, no rule diagnostic |
| `ARCH-LINT-002/no-source-violating` | ARCH-LINT-002 | boundary crate `eidovra-jobs` whose `[package.metadata.eidovra]` has `class` and `owner` and no `source` key | one diagnostic: `missing or wrong class/owner/source metadata` |
| `ARCH-LINT-002/no-source-passing` | ARCH-LINT-002 | the same crate with `source = "trusted"` | zero diagnostics |
| `ARCH-LINT-019/host-answered-violating` | ARCH-LINT-019 | `QueryRequest::Agent(AgentQuery)` with a variant `Audit` mapping to `qry:agent.audit`, a name of `HOST_ANSWERED_QUERIES` | one diagnostic: `QueryRequest variants differ from qry: registry` |
| `ARCH-LINT-019/host-answered-passing` | ARCH-LINT-019 | the same enum without the `Audit` variant, `HOST_ANSWERED_QUERIES = ["agent.audit"]` | zero diagnostics |
| `ARCH-LINT-022/cross-area-emitter-violating` | ARCH-LINT-022 | an `evt:` row `evt:history.loaded` (namespace owned by PER) whose emitting command `cmd:sprite.create` belongs to area PXL | one diagnostic: `domain event emitted by a command of another area` |
| `ARCH-LINT-022/cross-area-emitter-passing` | ARCH-LINT-022 | the same row emitted by `cmd:branch.load_history` of PER | zero diagnostics |

Each violating named fixture is built so that no other rule reports: ARCH-LINT-020 checks normal edges only, and
ARCH-LINT-017 checks external crates only, so a dev-dependency on a workspace member triggers ARCH-LINT-021 alone.

## 5. Requirements

### REQ-ARCH-120 — Every rule has a fixture pair
- **Statement:** Every rule of §3 has one violating fixture and one passing fixture, and the self-test passes for all 28 rules.
- **Priority:** must

#### AC-ARCH-120.1 — Self-test passes
- **Criterion:** `eidovra-archlint --self-test` runs all 68 fixtures, the 56 rule fixtures of §4 (28 rules, violating and passing) and the 12 named fixtures of §4.1; each violating fixture reports exactly its expected diagnostics, each passing fixture reports zero, each exit-2 fixture exits 2. 68 of 68 correct.
- **Verification:** unit (TEST-ARCH-120)
- **Class:** exact

```formal
statement := all(F, archlint_fixture,
        (holds(archlint.fixture_kind(F) == Violating()) => holds(archlint.diagnostics(archlint.run_fixture(F)) == archlint.expected_diagnostics(F)))
      & (holds(archlint.fixture_kind(F) == Passing()) => holds(array.len(archlint.diagnostics(archlint.run_fixture(F))) == 0))
      & (holds(archlint.fixture_kind(F) == Exit2()) => holds(archlint.exit_code(archlint.run_fixture(F)) == 2)))
    & holds(archlint.fixture_count() == 68 and archlint.rule_fixture_count() == 56 and archlint.named_fixture_count() == 12).
evidence := [exhaustive, concrete].
```

#### AC-ARCH-120.2 — Rule table is complete
- **Criterion:** The rule IDs in §3 are exactly `ARCH-LINT-001` through `ARCH-LINT-028`, with no gaps, and each has a fixture directory. Zero differences.
- **Verification:** static-analysis (TEST-ARCH-121)
- **Class:** exact

```formal
statement := holds(archlint.rule_ids() == archlint.rule_id_range(1, 28))
    & all(R, archlint_rule, holds(archlint.has_fixture_dir(R))).
evidence := [static("archlint.md section 3 rule table"), exhaustive].
```

### REQ-ARCH-121 — The stack tip passes archlint
- **Statement:** On every stack verification the tool runs on the integrated tree and must exit 0.
- **Priority:** must

#### AC-ARCH-121.1 — Clean tree
- **Criterion:** On the stack tip, `eidovra-archlint --workspace .` exits 0 with zero diagnostics. Exact.
- **Verification:** static-analysis (TEST-ARCH-122)
- **Class:** exact

```formal
statement := holds(archlint.exit_code(archlint.run_workspace(".")) == 0 and array.len(archlint.diagnostics(archlint.run_workspace("."))) == 0).
evidence := static("eidovra-archlint --workspace .").
```

### REQ-ARCH-122 — Exit codes are distinct
- **Statement:** The tool exits 0 for a clean tree, 1 for violations, and 2 for tool failure; an unparsable file is exit 2 and never exit 0.
- **Priority:** must

#### AC-ARCH-122.1 — Unparsable source fails
- **Criterion:** A fixture with a syntax error exits 2 and emits no pass line. Exact over the 3 fixtures `exit-2/syntax-error`, `exit-2/missing-manifest` and `exit-2/unreadable-file` of §4.1.
- **Verification:** unit (TEST-ARCH-123)
- **Class:** exact

```formal
statement := all(F, archlint_exit2_fixture, holds(archlint.exit_code(F) == 2 and (\+ archlint.emits_pass_line(F)))).
evidence := exhaustive.
```

## 6. Invariants

### INV-ARCH-015 — archlint never reports a pass for an unread file
- **Statement:** Every `.rs` and `Cargo.toml` file in scope is either parsed successfully or causes exit 2.
- **Verification:** unit (TEST-ARCH-123)

```formal
statement := all(F, archlint_scope_file, holds(archlint.parses(F) or archlint.causes_exit_2(F))).
evidence := universal.
```

## 7. Platform, security, testing

- Platform: the tool runs on the developer's host (Windows, macOS, Linux); it never targets wasm.
- Security: archlint reads files only inside the workspace root and writes only to stdout. It does not follow symbolic links out of the root.
- Testing: TEST-ARCH-120 to TEST-ARCH-123 in [tests.md](tests.md).
