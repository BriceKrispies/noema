# Enforcement: compiler, clippy and dependency lints

Owner: ARCH. Subsystem index: [index.md](index.md). Structural checks that lints cannot express are in
[archlint.md](archlint.md). Decision: [ADR-0105](../decisions/ADR-0105.md); toolchain pin: ADR-0900 (Rust 1.100.1).
Allow-list rows: [crate-graph.md](crate-graph.md) §4 and ADR-0120.

Every workspace member has `[lints] workspace = true`, so every crate inherits the workspace tables
below. A core crate adds `[lints.rust] unsafe_code = "forbid"`, which takes precedence over the workspace
`deny` for that crate. Lints are at `deny` level in CI; a `warn` that is not clean is a failure of the
stack verification.

Under ADR-0015 the core crates are emitted by Noema, whose kernel and audit guarantee purity, totality and the
absence of hidden state for the emitted code. The lints of this file therefore apply to the emitted Rust as a
regression check and to the trusted-runtime crates as their primary enforcement. The lists of §2 and the
Rust-level forms in §1 describe the shape of the emitted code; they are not a requirement to hand-write it.

## 1. Workspace lint tables

### 1.1 `[workspace.lints.rust]`

| Lint | Level | Reason |
|---|---|---|
| `unsafe_code` | `deny` | Boundary crates may opt out only by ADR; the exception list is empty at creation. Core crates set `forbid` (§1.3). |
| `unused_must_use` | `deny` | A discarded `Result` is a lost error (contracts §16). |
| `unreachable_pub` | `warn` | Keeps the public surface of each crate explicit. |
| `missing_debug_implementations` | `warn` | Every state type is debuggable. |
| `dead_code` | `deny` | No unused domain code survives. |
| `static_mut_refs` | `deny` | No `static mut` (also ARCH-LINT-007). |

### 1.2 `[workspace.lints.clippy]`

| Lint | Level | Reason |
|---|---|---|
| `unwrap_used` | `deny` | Contracts §16: no unwrap on reachable input. |
| `expect_used` | `deny` | Same. |
| `panic` | `deny` | Core never panics on reachable input. |
| `unreachable` | `deny` | Same; a provably unreachable branch returns a typed error. |
| `unimplemented` | `deny` | Same. |
| `todo` | `deny` | No placeholder code in committed source (DEF-ARCH-R1-134). The lint name appears in code spans, which the forbidden-phrase check skips (rulings-r1 R7.10). |
| `indexing_slicing` | `deny` | Indexing can panic; use `get`. |
| `string_slice` | `deny` | Byte slicing of strings can panic. |
| `arithmetic_side_effects` | `deny` | Integer overflow must be explicit (`checked_`, `saturating_`, `wrapping_`). |
| `cast_possible_truncation` | `deny` | Integer narrowing must use `try_from`; float-to-integer `as` casts are covered here and by `cast_sign_loss`. |
| `cast_sign_loss` | `deny` | Same. |
| `cast_possible_wrap` | `deny` | Same. |
| `cast_precision_loss` | `deny` | Integer to float conversion of `u64` and `i64` is inexact above 2^53; it is written as an explicit conversion (contracts §10 rule 6). |
| `dbg_macro` | `deny` | No debug output in committed code. |
| `print_stdout` | `deny` | Output is an effect. |
| `print_stderr` | `deny` | Same. |
| `exit` | `deny` | Only the host exits (REQ-ARCH-036). |
| `mem_forget` | `deny` | Forgetting values hides drops of resources. |
| `let_underscore_must_use` | `deny` | `let _ = fallible()` would bypass `unused_must_use`. |
| `float_cmp` | `warn` | Exact comparisons of f64 are explicit (`to_bits`) or tolerance-based. |
| `mutex_atomic` | `deny` | Interior mutability is forbidden in core (contracts §2 rule 4). |

The clippy lints are checked per crate with `cargo clippy --all-targets -- -D warnings`. Test code may
use `unwrap`, `expect`, indexing and the panicking macros only under `#[cfg(test)]` (rulings-r1 R7.6: panics are allowed in test code only), through the crate-level attribute
`#![cfg_attr(test, allow(clippy::unwrap_used, clippy::expect_used, clippy::indexing_slicing, clippy::panic, clippy::unreachable, clippy::unimplemented))]` (the
only permitted `allow` in core, checked by ARCH-LINT-015). `clippy::todo` is never allowed, in test code too. The
attribute applies to test builds only, so ARCH-LINT-016 and the `deny` levels above still hold for non-test code,
and `cargo clippy --all-targets -- -D warnings` accepts a test that calls `panic!` or `unreachable!`.

### 1.3 Core crate attributes

Each core crate's `lib.rs` starts with `#![forbid(unsafe_code)]` and `#![deny(clippy::all)]`. ARCH-LINT-015
checks the attribute's presence.

## 2. clippy.toml

Clippy reads the nearest `clippy.toml`, so core crates carry their own copy. The root `clippy.toml` has
no disallowed entries; boundary crates use the root file. ARCH-LINT-028 checks that every core crate
directory (27 at this revision, ADR-0135) contains a `clippy.toml` byte-identical to the canonical text in §2.3.

### 2.1 disallowed-types

Entries are the `path` form. Each entry has a `reason`. The paths total 35; §2.3 lists the same 35.

| Path | Reason |
|---|---|
| `std::cell::Cell` | interior mutability (contracts §2.4) |
| `std::cell::RefCell` | same |
| `std::cell::UnsafeCell` | same |
| `std::cell::OnceCell` | computed state held in a cell |
| `std::sync::Mutex` | shared mutable state |
| `std::sync::RwLock` | same |
| `std::sync::Condvar` | same |
| `std::sync::OnceLock` | same |
| `std::sync::LazyLock` | same |
| `std::sync::atomic::AtomicBool` | atomics are interior mutability |
| `std::sync::atomic::AtomicI8`, `AtomicI16`, `AtomicI32`, `AtomicI64`, `AtomicIsize` | same |
| `std::sync::atomic::AtomicU8`, `AtomicU16`, `AtomicU32`, `AtomicU64`, `AtomicUsize` | same |
| `std::sync::atomic::AtomicPtr` | same |
| `std::collections::HashMap` | hash-ordered iteration (contracts §2 rule 7) |
| `std::collections::HashSet` | same |
| `std::collections::hash_map::RandomState` | same |
| `std::time::Instant` | ambient clock (contracts §8) |
| `std::time::SystemTime` | same |
| `std::fs::File` | ambient authority (contracts §2 rule 5) |
| `std::net::TcpStream` | same |
| `std::net::TcpListener` | same |
| `std::net::UdpSocket` | same |
| `std::thread::JoinHandle` | thread spawning |
| `std::process::Command` | process spawning |
| `rand::rngs::ThreadRng` | OS randomness (contracts §12) |
| `rand::rngs::StdRng` | hidden RNG state; use `Seed` |
| `std::rc::Rc` | shared ownership of mutable-by-design values is not allowed; use `Arc` for immutable data only |

Rows that name several atomic types list each type; §2.3 has one line per path, and the total is 35 paths.

### 2.2 disallowed-methods

The table has 47 entries.

| Path | Reason | Replacement |
|---|---|---|
| `std::time::Instant::now` | clock | explicit `Timestamp` input |
| `std::time::SystemTime::now` | clock | explicit `Timestamp` input |
| `std::thread::spawn` | thread | boundary jobs pool |
| `std::thread::sleep` | blocking | timer effect |
| `std::env::var` | environment | explicit input |
| `std::env::vars` | environment | explicit input |
| `std::env::args` | environment | explicit input |
| `std::env::current_dir` | environment | explicit input |
| `std::fs::read` | file system | `Effect::Store` |
| `std::fs::write` | file system | `Effect::Store` |
| `std::fs::read_to_string` | file system | `Effect::Store` |
| `std::fs::remove_file` | file system | `Effect::Store` |
| `std::fs::metadata` | file system | `Effect::Store` |
| `std::fs::read_dir` | file system | `Effect::Store` |
| `std::fs::File::open` | file system | `Effect::Store` |
| `std::fs::File::create` | file system | `Effect::Store` |
| `std::process::exit` | exit | `app.quit` |
| `std::process::abort` | exit | none |
| `std::io::stdin` | input | command input |
| `std::io::stdout` | output | `Effect::Log` |
| `std::io::stderr` | output | `Effect::Log` |
| `rand::thread_rng` | OS randomness | `Seed` |
| `getrandom::getrandom` | OS randomness | `Seed` |
| `f64::sin` | libm rule (contracts §10 rule 3) | `eidovra_math::sin` |
| `f64::cos` | same | `eidovra_math::cos` |
| `f64::tan` | same | `eidovra_math::tan` |
| `f64::asin` | same | `eidovra_math::asin` |
| `f64::acos` | same | `eidovra_math::acos` |
| `f64::atan` | same | `eidovra_math::atan` |
| `f64::atan2` | same | `eidovra_math::atan2` |
| `f64::sinh` | same | `eidovra_math::sinh` |
| `f64::cosh` | same | `eidovra_math::cosh` |
| `f64::tanh` | same | `eidovra_math::tanh` |
| `f64::exp` | same | `eidovra_math::exp` |
| `f64::exp2` | same | `eidovra_math::exp2` |
| `f64::exp_m1` | same | `eidovra_math::expm1` |
| `f64::ln` | same | `eidovra_math::ln` |
| `f64::ln_1p` | same | `eidovra_math::ln1p` |
| `f64::log` | same | `eidovra_math::log` |
| `f64::log2` | same | `eidovra_math::log2` |
| `f64::log10` | same | `eidovra_math::log10` |
| `f64::powf` | same | `eidovra_math::pow` |
| `f64::powi` | not correctly rounded (contracts §10) | `eidovra_math::powi_exact` (repeated multiplication in fixed order) |
| `f64::cbrt` | libm rule | `eidovra_math::cbrt` |
| `f64::hypot` | libm rule | `eidovra_math::hypot` |
| `f64::mul_add` | FMA is forbidden (contracts §10 rule 2) | `a * b + c` |
| `f64::round` | ties away from zero; contracts §10 rule 7 requires ties to even | `f64::round_ties_even` |

`f64::sqrt` is not listed: it is correctly rounded under IEEE 754 (contracts §10 rule 2). Float-to-integer
conversions are `as` casts, which `cast_possible_truncation`, `cast_sign_loss` and `cast_possible_wrap` deny;
the rounding of such a conversion is written as `f64::round_ties_even(x)` followed by `i64::try_from`. The
math crate `eidovra-math` is the only core crate allowed to call the libm functions, through a file-level
`#[allow(clippy::disallowed_methods)]` that ARCH-LINT-015 permits only in `crates/eidovra-math/src/`.

### 2.3 Canonical core clippy.toml

```toml
# Canonical text for every core crate (ARCH-LINT-028). Do not edit per crate.
msrv = "1.100.1"
allow-unwrap-in-tests = true
allow-expect-in-tests = true
disallowed-types = [
  { path = "std::cell::Cell", reason = "interior mutability (contracts 2.4)" },
  { path = "std::cell::RefCell", reason = "interior mutability (contracts 2.4)" },
  { path = "std::cell::UnsafeCell", reason = "interior mutability (contracts 2.4)" },
  { path = "std::cell::OnceCell", reason = "computed state in a cell" },
  { path = "std::sync::Mutex", reason = "shared mutable state" },
  { path = "std::sync::RwLock", reason = "shared mutable state" },
  { path = "std::sync::Condvar", reason = "shared mutable state" },
  { path = "std::sync::OnceLock", reason = "computed state in a cell" },
  { path = "std::sync::LazyLock", reason = "computed state in a cell" },
  { path = "std::sync::atomic::AtomicBool", reason = "atomics are interior mutability" },
  { path = "std::sync::atomic::AtomicI8", reason = "atomics are interior mutability" },
  { path = "std::sync::atomic::AtomicI16", reason = "atomics are interior mutability" },
  { path = "std::sync::atomic::AtomicI32", reason = "atomics are interior mutability" },
  { path = "std::sync::atomic::AtomicI64", reason = "atomics are interior mutability" },
  { path = "std::sync::atomic::AtomicIsize", reason = "atomics are interior mutability" },
  { path = "std::sync::atomic::AtomicU8", reason = "atomics are interior mutability" },
  { path = "std::sync::atomic::AtomicU16", reason = "atomics are interior mutability" },
  { path = "std::sync::atomic::AtomicU32", reason = "atomics are interior mutability" },
  { path = "std::sync::atomic::AtomicU64", reason = "atomics are interior mutability" },
  { path = "std::sync::atomic::AtomicUsize", reason = "atomics are interior mutability" },
  { path = "std::sync::atomic::AtomicPtr", reason = "atomics are interior mutability" },
  { path = "std::collections::HashMap", reason = "hash-ordered iteration (contracts 2 rule 7)" },
  { path = "std::collections::HashSet", reason = "hash-ordered iteration (contracts 2 rule 7)" },
  { path = "std::collections::hash_map::RandomState", reason = "hash-ordered iteration" },
  { path = "std::time::Instant", reason = "ambient clock (contracts 8)" },
  { path = "std::time::SystemTime", reason = "ambient clock (contracts 8)" },
  { path = "std::fs::File", reason = "ambient authority (contracts 2 rule 5)" },
  { path = "std::net::TcpStream", reason = "ambient authority" },
  { path = "std::net::TcpListener", reason = "ambient authority" },
  { path = "std::net::UdpSocket", reason = "ambient authority" },
  { path = "std::thread::JoinHandle", reason = "thread spawning" },
  { path = "std::process::Command", reason = "process spawning" },
  { path = "rand::rngs::ThreadRng", reason = "OS randomness (contracts 12)" },
  { path = "rand::rngs::StdRng", reason = "hidden RNG state; use Seed" },
  { path = "std::rc::Rc", reason = "shared ownership; use Arc for immutable data" },
]
disallowed-methods = [
  { path = "std::time::Instant::now", reason = "clock; use explicit Timestamp" },
  { path = "std::time::SystemTime::now", reason = "clock; use explicit Timestamp" },
  { path = "std::thread::spawn", reason = "thread; use the jobs pool" },
  { path = "std::thread::sleep", reason = "blocking; use a timer effect" },
  { path = "std::env::var", reason = "environment" },
  { path = "std::env::vars", reason = "environment" },
  { path = "std::env::args", reason = "environment; explicit input" },
  { path = "std::env::current_dir", reason = "environment; explicit input" },
  { path = "std::fs::read", reason = "file system; use Effect::Store" },
  { path = "std::fs::write", reason = "file system; use Effect::Store" },
  { path = "std::fs::read_to_string", reason = "file system; use Effect::Store" },
  { path = "std::fs::remove_file", reason = "file system; use Effect::Store" },
  { path = "std::fs::metadata", reason = "file system; use Effect::Store" },
  { path = "std::fs::read_dir", reason = "file system; use Effect::Store" },
  { path = "std::fs::File::open", reason = "file system; use Effect::Store" },
  { path = "std::fs::File::create", reason = "file system; use Effect::Store" },
  { path = "std::process::exit", reason = "only the host exits" },
  { path = "std::process::abort", reason = "only the host exits" },
  { path = "std::io::stdin", reason = "input is a command" },
  { path = "std::io::stdout", reason = "output is an effect" },
  { path = "std::io::stderr", reason = "output is an effect" },
  { path = "rand::thread_rng", reason = "OS randomness; use Seed" },
  { path = "getrandom::getrandom", reason = "OS randomness; use Seed" },
  { path = "f64::sin", reason = "libm rule; use eidovra_math::sin" },
  { path = "f64::cos", reason = "libm rule; use eidovra_math::cos" },
  { path = "f64::tan", reason = "libm rule; use eidovra_math::tan" },
  { path = "f64::asin", reason = "libm rule; use eidovra_math::asin" },
  { path = "f64::acos", reason = "libm rule; use eidovra_math::acos" },
  { path = "f64::atan", reason = "libm rule; use eidovra_math::atan" },
  { path = "f64::atan2", reason = "libm rule; use eidovra_math::atan2" },
  { path = "f64::sinh", reason = "libm rule; use eidovra_math::sinh" },
  { path = "f64::cosh", reason = "libm rule; use eidovra_math::cosh" },
  { path = "f64::tanh", reason = "libm rule; use eidovra_math::tanh" },
  { path = "f64::exp", reason = "libm rule; use eidovra_math::exp" },
  { path = "f64::exp2", reason = "libm rule; use eidovra_math::exp2" },
  { path = "f64::exp_m1", reason = "libm rule; use eidovra_math::expm1" },
  { path = "f64::ln", reason = "libm rule; use eidovra_math::ln" },
  { path = "f64::ln_1p", reason = "libm rule; use eidovra_math::ln1p" },
  { path = "f64::log", reason = "libm rule; use eidovra_math::log" },
  { path = "f64::log2", reason = "libm rule; use eidovra_math::log2" },
  { path = "f64::log10", reason = "libm rule; use eidovra_math::log10" },
  { path = "f64::powf", reason = "libm rule; use eidovra_math::pow" },
  { path = "f64::powi", reason = "not correctly rounded; use eidovra_math::powi_exact" },
  { path = "f64::cbrt", reason = "libm rule; use eidovra_math::cbrt" },
  { path = "f64::hypot", reason = "libm rule; use eidovra_math::hypot" },
  { path = "f64::mul_add", reason = "FMA is forbidden; write a * b + c" },
  { path = "f64::round", reason = "ties away from zero; use f64::round_ties_even" },
]
```

Note on the Clippy configuration format: the `path` entries and `reason` keys follow the Clippy lint
configuration reference (https://doc.rust-lang.org/clippy/lint_configuration.html). The `msrv` value is
PLAT's pinned toolchain (`platforms/technology-baseline.md`, ADR-0900: Rust 1.100.1). When PLAT changes the pin,
ARCH updates this text in the same change, and ARCH-LINT-028 then checks the new text.

## 3. Compiler-level guarantees

| Guarantee | Mechanism |
|---|---|
| No `unsafe` in core | `#![forbid(unsafe_code)]` (§1.3) |
| No `static mut` | `static_mut_refs` lint at `deny` plus ARCH-LINT-007 |
| No `thread_local!` | ARCH-LINT-007 |
| Exhaustive matches on commands | `#![deny(non_exhaustive_omitted_patterns)]` is not used; instead every `match` on `Command` has no wildcard arm, checked by ARCH-LINT-018 |
| No `&mut` in core API | ARCH-LINT-011 (`pub` and private functions, ADR-0105 and DEF-ARCH-R1-136) |

## 4. Forbidden paths

### 4.1 Forbidden external crates in core

`wgpu`, `naga`, `egui`, `egui_*`, `eframe`, `winit`, `getrandom`, `rand`, `rand_core`, `tokio`, `async-std`,
`rayon`, `glam`, `nalgebra`, `wasm-bindgen`, `web-sys`, `js-sys`, `tungstenite`, `crossbeam-channel`,
`clap`, `libc`, `nix`, `windows`, `windows-sys`, `objc2-app-kit`, `rmcp`, `arboard`, `rfd`, `open`, `x11rb`, `wayland-protocols`, `proptest`, `insta`, `egui_kittest`, `jsonschema`,
`wasm-bindgen-test`, `libfuzzer-sys`, `arbitrary` (`libm` is named only by `eidovra-math`; crate-graph §4).

### 4.2 Forbidden std and core paths in core source

Outside `#[cfg(test)]` items: `std::fs`, `std::net`, `std::env`, `std::process`, `std::thread`,
`std::io::stdin`, `std::io::stdout`, `std::io::stderr`, `std::time::Instant`, `std::time::SystemTime`,
`std::sync::Mutex`, `std::sync::RwLock`, `std::sync::atomic`, `std::cell`, `std::collections::HashMap`,
`std::collections::HashSet`, `std::ptr`, `std::mem::transmute`, `std::arch`, `core::arch`.
Macros: `println!`, `eprintln!`, `print!`, `eprint!`, `dbg!`, `panic!`, `unreachable!`,
`unimplemented!`, `thread_local!`, `include_bytes!` of paths outside the crate, `env!`, `option_env!`.

`Arc` from `std::sync` is allowed only for immutable shared data (state-model §4).

## 5. cargo-deny (deny.toml)

`deny.toml` is generated from crate-graph §4 (ADR-0120): every `wrappers` list is the set of direct
dependents that §4 allows for the crate, so the per-class rule is "a crate may be named only by the crates of its
class". Third-party crates appear in a wrapper list only where §4 requires them, because the direct dependent of
`wgpu` under `eframe` is `egui-wgpu`. `wrappers` exempts a direct dependent only, so the transitive check of
ARCH-LINT-021 remains the authority.

```toml
[bans]
multiple-versions = "warn"
deny = [
  # core-forbidden (boundary or tool only)
  { crate = "wgpu", wrappers = ["eidovra-gpu", "egui-wgpu", "eframe"] },
  { crate = "naga", wrappers = ["eidovra-gpu", "wgpu"] },
  { crate = "egui", wrappers = ["eidovra-ui", "eframe", "egui-wgpu", "egui_dock", "egui_kittest", "eidovra-app-native", "eidovra-app-web"] },
  { crate = "eframe", wrappers = ["eidovra-ui", "egui_kittest", "eidovra-app-native", "eidovra-app-web"] },
  { crate = "egui-wgpu", wrappers = ["eframe", "eidovra-ui", "eidovra-app-native", "eidovra-app-web"] },
  { crate = "egui_dock", wrappers = ["eidovra-ui"] },
  { crate = "winit", wrappers = ["eframe", "eidovra-app-native", "eidovra-platform-native"] },
  { crate = "arboard", wrappers = ["eidovra-platform-native"] },
  { crate = "rfd", wrappers = ["eidovra-platform-native"] },
  { crate = "open", wrappers = ["eidovra-platform-native"] },
  { crate = "windows", wrappers = ["eidovra-platform-native"] },
  { crate = "objc2-app-kit", wrappers = ["eidovra-platform-native"] },
  { crate = "x11rb", wrappers = ["eidovra-platform-native"] },
  { crate = "wayland-protocols", wrappers = ["eidovra-platform-native"] },
  { crate = "rmcp", wrappers = ["eidovra-mcp-host"] },
  { crate = "tokio", wrappers = ["rmcp"] },
  { crate = "tungstenite", wrappers = ["eidovra-mcp-host", "eidovra-mcp-bridge"] },
  { crate = "crossbeam-channel", wrappers = ["eidovra-runtime", "eidovra-jobs", "eidovra-store-fs", "eidovra-store-opfs", "eidovra-platform-native", "eidovra-platform-web", "eidovra-gpu", "eidovra-ui", "eidovra-sdk", "eidovra-mcp-host", "eidovra-mcp-bridge", "eidovra-app-native", "eidovra-app-web", "eidovra-cli"] },
  { crate = "clap", wrappers = ["eidovra-cli"] },
  { crate = "wasm-bindgen", wrappers = ["eidovra-app-web", "eidovra-platform-web", "eidovra-store-opfs", "eidovra-jobs", "eidovra-mcp-bridge", "web-sys", "js-sys", "eframe", "winit", "wasm-bindgen-test"] },
  { crate = "web-sys", wrappers = ["eidovra-app-web", "eidovra-platform-web", "eidovra-store-opfs", "eidovra-jobs", "eidovra-mcp-bridge", "eframe", "winit"] },
  { crate = "js-sys", wrappers = ["eidovra-app-web", "eidovra-platform-web", "eidovra-store-opfs", "eidovra-jobs", "eidovra-mcp-bridge", "web-sys"] },
  { crate = "getrandom", wrappers = ["eidovra-app-native", "eidovra-app-web", "eidovra-cli", "rand_core"] },
  # tool-restricted (crate-graph §4 tool rows)
  { crate = "insta", wrappers = ["eidovra-conformance"] },
  { crate = "egui_kittest", wrappers = ["eidovra-conformance"] },
  { crate = "jsonschema", wrappers = ["eidovra-conformance"] },
  { crate = "wasm-bindgen-test", wrappers = ["eidovra-conformance"] },
  { crate = "proptest", wrappers = ["eidovra-conformance"] },
  # core-restricted (one core crate may name it; a tool crate where §4 says so)
  { crate = "libm", wrappers = ["eidovra-math"] },
  { crate = "schemars", wrappers = ["eidovra-mcp"] },
  { crate = "png", wrappers = ["eidovra-export", "eidovra-pixel-editor", "eidovra-conformance"] },
  { crate = "gif", wrappers = ["eidovra-export", "eidovra-pixel-editor"] },
  { crate = "miniz_oxide", wrappers = ["eidovra-export", "eidovra-pixel-editor", "png", "flate2"] }, # png route: ADR-0143
  { crate = "sha2", wrappers = ["eidovra-export", "eidovra-conformance"] },
  # forbidden in every class (no crate-graph §4 row)
  { crate = "rand", wrappers = ["proptest"] }, # transitive route: ADR-0143
  { crate = "rand_core", wrappers = ["rand"] }, # ADR-0143
  { crate = "rayon", wrappers = [] },
  { crate = "glam", wrappers = [] },
  { crate = "nalgebra", wrappers = [] },
  { crate = "async-std", wrappers = [] },
]
```

Per-class rules (ADR-0137, ADR-0143). Each wrapper list is the §4 class of its crate, read as direct dependents:
**core** rows name only core crates (`libm`, `schemars`, `png`, `gif`, `sha2`, `miniz_oxide` through `png` and
`flate2`); the forbidden rows (`rayon`, `glam`, `nalgebra`, `async-std`) have an empty list; `rand` and `rand_core`
name only their tool route (`proptest`, then `rand`), so no core crate reaches them. **Boundary** rows name exactly the
boundary crates of their §4 row, plus the third-party routes of the route table after the §4 table (ADR-0143):
`eframe` (also a route to `egui-wgpu`), `winit`, `egui-wgpu` (a route to `wgpu` and `egui`), `egui_dock` (a route to `egui`), `wgpu` (the route to `naga`), `web-sys` and `js-sys` (wasm
routes), `tokio` under `rmcp`, and `rand_core` under `getrandom`. `crossbeam-channel` names every boundary crate, because §4 gives its class only.
**Tool** rows (`insta`, `egui_kittest`, `jsonschema`, `wasm-bindgen-test`, `proptest`, and the tool wrappers of `png`
and `sha2`) name only `eidovra-conformance`, plus the tool routes above (`egui_kittest` under `egui` and `eframe`,
`wasm-bindgen-test` under `wasm-bindgen`; both are in the route table of crate-graph §4). The tool crates
`syn`, `proc-macro2`, `quote`, `toml`, `walkdir`, `cargo_metadata` and `serde_json` have no row. `libfuzzer-sys`
and `arbitrary` have no row because the `fuzz/` package is outside the workspace (crate-graph §2.3).
`libc`, `nix` and `windows-sys` are not listed: nearly every boundary crate reaches them transitively, so
ARCH-LINT-021 (the transitive check) is their authority. The `multiple-versions` setting is `warn`.
Wrapper lists are regenerated from crate-graph §4 when that table changes; the resolved-graph check is done by
the stack verification, which adds a third-party wrapper only where §4 names that route.
`cargo deny check bans` must pass on the stack tip (REQ-ARCH-003 AC 003.2).

## 6. Requirements

### REQ-ARCH-110 — Lint configuration is complete and inherited
- **Statement:** Every workspace member inherits the lint tables of §1, and every core crate carries the canonical clippy.toml of §2.3 and the attributes of §1.3.
- **Priority:** must

#### AC-ARCH-110.1 — Lint tables inherited
- **Criterion:** Every workspace member `Cargo.toml` contains `[lints] workspace = true`. Zero members without it.
- **Verification:** static-analysis (TEST-ARCH-113; ARCH-LINT-027)
- **Class:** exact

```formal
statement := all(M, arch.workspace_member, holds(toml.value(cargo_toml(M), ["lints", "workspace"]) == Some(true))).
evidence := static("ARCH-LINT-027").
```

#### AC-ARCH-110.2 — Core clippy.toml canonical
- **Criterion:** Each of the 27 core crates of crate-graph §2.1 has a `clippy.toml` byte-identical to §2.3. Zero differences.
- **Verification:** static-analysis (TEST-ARCH-113; ARCH-LINT-028)
- **Class:** exact

```formal
statement := holds(array.len(arch.core_crates()) == 27) & all(C, arch.core_crate, holds(arch.clippy_toml_bytes(C) == arch.canonical_clippy_toml())).
evidence := [static("crate-graph section 2.1"), static("ARCH-LINT-028")].
```

#### AC-ARCH-110.3 — Lints deny violations
- **Criterion:** The fixture crate of TEST-ARCH-110 that contains one `unwrap()` call, one `HashMap` type and one `f64::sin` call fails `cargo clippy` with three diagnostics, one per lint, and exit code non-zero. Exact.
- **Verification:** integration (TEST-ARCH-110)
- **Class:** exact

```test
kind := integration.
given := [fixture("TEST-ARCH-110", ["unwrap()", "HashMap", "f64::sin"])].
do := [cargo_clippy("TEST-ARCH-110")].
expect := [clippy_diagnostic_count == 3, clippy_diagnostics_per_lint == 1, clippy_exit_code \== 0].
```

### REQ-ARCH-111 — Disallowed lists are enforced by clippy
- **Statement:** Each entry of §2.1 and §2.2 produces a clippy diagnostic when used in a core crate.
- **Priority:** must

#### AC-ARCH-111.1 — One fixture use per entry
- **Criterion:** A fixture crate with one use per entry of §2.1 and §2.2 produces one diagnostic per entry. The entry count is 35 types and 47 methods, 82 in total, as counted from the tables of §2.1 and §2.2. Zero missing diagnostics.
- **Verification:** integration (TEST-ARCH-111)
- **Class:** exact

```test
kind := integration.
given := [fixture("TEST-ARCH-111", one_use_per_entry), disallowed_entries(types(35), methods(47))].
do := [cargo_clippy("TEST-ARCH-111")].
expect := [entry_count == 82, clippy_diagnostic_count == 82, diagnostics_per_entry == 1, missing_diagnostics == 0].
```

### REQ-ARCH-112 — Forbidden crates are refused at the direct level
- **Statement:** `cargo deny check bans` rejects any direct dependency of a non-wrapper crate on the forbidden crates of §5.
- **Priority:** must

#### AC-ARCH-112.1 — Deny check passes and rejects a violation
- **Criterion:** On the stack tip `cargo deny check bans` exits 0; on the fixture that adds `rand` to `eidovra-core` it exits non-zero. Exact.
- **Verification:** static-analysis (TEST-ARCH-112)
- **Class:** exact

```formal
statement := holds(arch.deny_bans_exit_code("stack tip") == 0 and arch.deny_bans_exit_code(arch.fixture_adding("rand", "eidovra-core")) \== 0).
evidence := static("cargo deny check bans").
```

## 7. Invariants

### INV-ARCH-014 — No lint is silenced in core
- **Statement:** No `#[allow(...)]` or `#![allow(...)]` attribute exists in core crates except the test attribute of §1.2 and the libm attribute of §2.2, and ARCH-LINT-015 reports zero others.
- **Verification:** static-analysis (ARCH-LINT-015)

```formal
statement := all(A, arch.core_allow_attribute, holds(arch.is_test_attribute(A) or arch.is_libm_attribute(A))).
evidence := static("ARCH-LINT-015").
```

## 8. Platform, security, testing

- Platform: the canonical lists are the same for every target; `msrv` is PLAT's pinned toolchain.
- Security: the lists block ambient authority at the source level; archlint blocks it at the graph level.
- Testing: TEST-ARCH-110 to TEST-ARCH-113 in [tests.md](tests.md).

## 9. Acceptance criteria

The acceptance criteria are those of REQ-ARCH-110 to REQ-ARCH-112 in §6.
