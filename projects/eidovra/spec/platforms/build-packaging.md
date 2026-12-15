# Build and packaging

Owner: PLAT. Index: [index.md](index.md). Pins: [technology-baseline.md](technology-baseline.md) §2. Bootstrap rules: ADR-0002.

## 1. Build products

| Product | Crate | Target | Output |
|---|---|---|---|
| Native desktop | `eidovra-app-native` | six native targets of ADR-0906 | executable `eidovra` (`eidovra.exe` on Windows) |
| Browser | `eidovra-app-web` | `wasm32-unknown-unknown` | `dist/` bundle (§3) |
| Headless CLI | `eidovra-cli` (its only binary target) | six native targets | executable `eidovra-headless` (`eidovra-headless.exe` on Windows; `automation/cli.md` §1) |
| Pairing host | `eidovra-host`, a native build of `eidovra-mcp-host` with the pairing server enabled (mcp/hosting.md §4) | six native targets | executable `eidovra-host` (`eidovra-host.exe` on Windows); packaged in the native bundle next to `eidovra` and `eidovra-headless` (§6); required for browser pairing (browser-host §11.4) |
| MCP in-process | `eidovra-mcp-host` inside `eidovra-app-native` and `eidovra-cli` | native | not a separate binary; no pairing server. Only `eidovra-host` serves pairing (native-host §9.2) |

The native desktop and headless executables are built with the same dependency graph except for `eidovra-ui`, `eidovra-gpu` and the window crates, which `eidovra-cli` does not depend on (crate-graph §6). Every native bundle of §6 therefore holds three executables: `eidovra`, `eidovra-host` and `eidovra-headless`.

## 2. Cargo profiles and targets

### 2.1 Profiles

```toml
[profile.release]
opt-level = 3
lto = "fat"
codegen-units = 1
panic = "abort"
debug = "line-tables-only"
strip = "debuginfo"

[profile.wasm-release]
inherits = "release"
opt-level = "s"          # size-oriented for the browser bundle; see §11 limits
```

- `panic = "abort"` is required on `wasm32-unknown-unknown` (unwinding is not supported there). The core never panics on reachable input (contracts §16), so abort is not a designed path.
- `wasm-release` is used only for the browser target. `opt-level = "s"` is chosen for download size; the performance budgets of the browser (PERF) are measured on this profile.
- The native release profile uses `opt-level = 3`.

### 2.2 Targets

| Triple | Product | Rust toolchain |
|---|---|---|
| `x86_64-pc-windows-msvc` | native | pinned `1.100.1` |
| `aarch64-pc-windows-msvc` | native | pinned `1.100.1` |
| `x86_64-apple-darwin` | native | pinned `1.100.1` |
| `aarch64-apple-darwin` | native | pinned `1.100.1` |
| `x86_64-unknown-linux-gnu` | native | pinned `1.100.1` |
| `aarch64-unknown-linux-gnu` | native | pinned `1.100.1` |
| `wasm32-unknown-unknown` | browser | pinned `1.100.1` with the `wasm32-unknown-unknown` target |

`rust-toolchain.toml` pins `channel = "1.100.1"` and `targets` listing the seven triples.

### 2.3 Target features

- `wasm32`: no `simd128` target feature (default off). Determinism of f64 arithmetic does not depend on SIMD, but the fixed reduction tree of contracts §10.5 is written for scalar code.
- Native x86-64: no `target-cpu=native`. Builds use the baseline ISA of the target triple, so one artifact runs on every machine of the triple.
- `RUSTFLAGS` may not contain `-C target-cpu` or `-C target-feature` in any committed configuration (checked by TEST-PLAT-024).

## 3. Browser bundle layout

```
dist/
  index.html                   bootstrap (ADR-0002), under 100 lines
  eidovra_app_web.js           wasm-bindgen glue (generated)
  eidovra_app_web_bg.wasm      application module (generated, after wasm-opt)
  worker.js                    worker bootstrap, under 100 lines
  sw.js                        service worker for offline caching, under 100 lines (optional, present)
  manifest.json                bundle manifest: file list, sizes, BLAKE3 digests, build_id
  fonts/                       bundled UI fonts (woff2), listed in manifest.json
  assets/                      bundled static resources (palettes, sample projects, icons)
```

- No file other than those listed is in `dist/`. The check of TEST-PLAT-015 rejects any `.js` or `.ts` file other than `eidovra_app_web.js`, `worker.js` and `sw.js`.
- The bundle contains no CDN references. `index.html` loads only relative URLs.
- `manifest.json` is written after every file it lists. Its `build_id` is the BLAKE3 of the canonical manifest bytes without the `build_id` field (§8).
- Excluded from the digest set of §8: `manifest.json` itself, `index.html` and `sw.js`. These two are templates that the build fills with the build id after `manifest.json` is written (§8.1). Every other file of §3 is listed in `files`.

## 4. wasm-bindgen

- Command: `wasm-bindgen --target web --out-dir dist --out-name eidovra_app_web --no-typescript target/wasm32-unknown-unknown/wasm-release/eidovra_app_web.wasm`.
- `--no-typescript` is required: TypeScript declarations are not produced (brief section 2).
- The CLI version must equal the library pin `=0.2.130` (technology-baseline §2.2). The build script compares `wasm-bindgen --version` with the lock file and fails on mismatch.

## 5. wasm-opt

- Tool: Binaryen `version_134` (`wasm-opt`), pinned by SHA-256 of its release archive in the build configuration.
- Command: `wasm-opt -Os --enable-bulk-memory --enable-nontrapping-float-to-int --enable-sign-ext --enable-mutable-globals --enable-reference-types dist/eidovra_app_web_bg.wasm -o dist/eidovra_app_web_bg.wasm`.
- The feature flags must match the features rustc emits for the target; a validation failure of the optimized module fails the build. The features list is verified by TEST-PLAT-024.
- wasm-opt output is deterministic for a fixed binaryen version and fixed input bytes; the build records the input and output digests in `manifest.json`.

## 6. Native packaging

- Windows: the executables (`eidovra.exe`, `eidovra-host.exe`, `eidovra-headless.exe`), `build-manifest.json` (§8) and the required runtime DLLs are shipped in one folder. The MSVC runtime is linked dynamically (Rust's default for `*-pc-windows-msvc`; `+crt-static` is **not** set in any committed configuration), so the Visual C++ runtime redistributable is required and is documented in the install notes.
- All native targets: `build-manifest.json` (§8) is written next to the executables.
- macOS: a `.app` bundle with `Info.plist` containing the minimum system version 13.0 (ADR-0906) and the bundle identifier from the release configuration; `eidovra-host`, `eidovra-headless` and `build-manifest.json` sit in `Contents/MacOS`. Code signing and notarization are release steps, not part of the build.
- Linux: a tarball containing the binaries `eidovra`, `eidovra-host` and `eidovra-headless`, `build-manifest.json`, a desktop entry, and the icon set. The binaries link dynamically to glibc; the build fails if any binary requires a glibc symbol version newer than 2.31 (checked with `objdump -T` or the equivalent reader). Browser pairing therefore has a distributed binary on all six native targets.

## 7. Static checks run by the build

| Check | Tool | Fails the build when |
|---|---|---|
| Lints | clippy with `clippy.toml` (`msrv = "1.100.1"`, `disallowed_methods`) on the trusted runtime and on the emitted Rust as a regression check. Purity, totality and the absence of hidden state of the core are guaranteed by Noema's kernel and audit (ADR-0015), not by these lints | any deny-level lint |
| Architecture | `eidovra-archlint` | any ARCH-LINT violation (ADR-0105) |
| Dependencies | `cargo deny` | a crate outside the allow-list of crate-graph §4, a duplicate version of a pinned crate, or a licence outside the allow-list |
| Pin conformance | `tools/platform-pins.py` (reads the table of technology-baseline §2 and `Cargo.lock`) | a locked version differs from the table |
| Bundle | `tools/bundle-check.py` (TEST-PLAT-015) | a file outside §3, or a bootstrap file over 100 lines |
| Flags | `tools/platform-pins.py` | `-C target-cpu` or `-C target-feature` in committed config |

The tools named here are build-support scripts, not application code; they are checked by the same rules.

## 8. Build identity

One definition serves every build, native and browser:

- The **build manifest** is `manifest.json` in `dist/` for the browser and `build-manifest.json` next to the executables for native builds. Both hold `build_id` (absent while the identity is computed), `version`, `git_commit`, `protocol` (1), the target triple, and `files`, a list of `{ "path", "bytes", "blake3" }` entries. For native builds the single file entry is the executable.
- **Canonical JSON** of a manifest: UTF-8; object keys sorted by Unicode code point at every level; no insignificant whitespace; integers in decimal without leading zeros; no floating-point numbers. A string escapes exactly three kinds of character: `"` is written `\"`; `\` is written `\\` (two backslash characters); and each control character from U+0000 to U+001F is written `\u00xx` with two lowercase hex digits. No other escape exists, so U+000A is written `\u000a` and not `\n`. Every other character, including U+007F and all non-ASCII characters, is written as its UTF-8 bytes. This is a PLAT rule for manifests. Test vectors: conformance §7, TEST-PLAT-035 (one with a backslash and a control character).
- A manifest that does not parse, or whose canonical re-serialization differs from its bytes, returns `err:platform.manifest_invalid` (errors.md); the build fails.
- `build_id` is the BLAKE3 of the canonical bytes of the manifest with the `build_id` member removed (`blake3::hash`, not derive-key mode), as 32 raw bytes. The same definition applies to browser and native builds.
- `CapabilityReport.build_id` of a running process is the `build_id` of the manifest it was built with (types §6).
- Worker pools compare `build_id` at start (browser-host §7.1). The wasm module and the worker script come from the same bundle, so they match by construction; a mismatch means a stale cache and is reported as `err:platform.worker_protocol_mismatch`.

### 8.1 Provenance of `build_id`

The value cannot be embedded in a file it is computed from, so each host takes it from a file outside the digest set.

- **Browser.** The build computes `build_id` from `manifest.json` (its `files` list covers the wasm module, the glue, `worker.js`, fonts and assets, and none of the excluded files of §3). It then writes the value as 64 lowercase hex digits into `index.html` as `<meta name="eidovra-build-id" content="…">` and into `sw.js` as the constant `BUILD_ID`, and writes `manifest.json` with the value in its `build_id` member. The module never reads its own bytes for the value: `index.html` passes it to `start` (browser-host §2.3), and `worker.js` receives it in its URL (browser-host §2.4). `CapabilityReport.build_id` is the decoded 32 bytes.
- **Native.** The build writes `build-manifest.json` next to the executables (§6), with the `build_id` member. At start the process reads that file under the size limit of 1,048,576 bytes, parses it, and requires that its canonical re-serialization equals its bytes (§8). It then requires that the `build_id` member equals the BLAKE3 of the canonical bytes with that member removed. An absent file, a parse failure, a changed file or a mismatched value refuses start with `err:platform.manifest_invalid` (reason "absent", "invalid" or "build_id mismatch") before any window or device is created. The native executable is not hashed at start: its digest is in the manifest for the installer, not for the running process.
- **Test.** TEST-PLAT-056 checks that the value in `index.html` reaches `CapabilityReport.build_id` of the module and of a worker, that a worker's `Ready` carries the same bytes, and that a worker whose URL carries a different build value is terminated at its `Ready` with `err:platform.worker_protocol_mismatch` (AC-PLAT-021.4).

## 9. Reproducibility

- Domain outputs are reproducible across builds and platforms (REQ-PLAT-002), not the binaries. Binaries are not required to be bit-identical between builds.
- The build does not read the clock; `SOURCE_DATE_EPOCH` is not used. Version strings come from `Cargo.toml` and the git commit recorded in the manifest.

## 10. Service worker

- `sw.js` caches the files listed in `manifest.json` under the cache name `eidovra-<build_id first 16 hex>`. On activation it deletes a cache of another name only when no open client (`clients.matchAll()`) is controlled by a page that still uses that cache. An open page keeps running its own bundle until it reloads.
- It serves cached files when offline. It never caches responses to requests other than those listed in the manifest, and it never intercepts requests to `ws://` (MCP pairing) or to other origins.
- Updating the bundle installs the new service worker; the page reloads only when the user accepts the update in the Diagnostics panel, so no work is lost. A worker created by an open page after an update carries the new build; its `Ready` reports a different `build_id`, the pool terminates it (browser-host §7.1), runs its jobs on the remaining Ready workers or on the main thread (browser-host §7.5), and the Diagnostics panel shows "Reload to finish the update". The mismatch does not reach the project state.

## 11. Size and speed limits

| Item | Limit | Measured on |
|---|---|---|
| `eidovra_app_web_bg.wasm` after wasm-opt | 16 MiB | `dist/` |
| gzip of the wasm file | 5 MiB | `dist/` |
| gzip of the code bundle (the wasm file and every code and bootstrap file: `index.html`, the generated glue, `worker.js`, `sw.js`) | 8 MiB | `dist/` |
| Total `dist/` excluding fonts and assets | 24 MiB | `dist/` |
| Fonts | 4 MiB | `dist/fonts/` |
| Native executable (release, stripped) | 60 MiB per target | target folder |
| Cold build of the browser bundle in CI | recorded per build; no budget is set here (PERF owns CI budgets) | CI log |

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.browser_wasm_max_bytes` | `16777216` | bytes | `REQ-PLAT-020` |
| `limit.browser_wasm_gzip_max_bytes` | `5242880` | bytes | `REQ-PLAT-020` |
| `limit.browser_bundle_gzip_max_bytes` | `8388608` | bytes | `REQ-PLAT-020` |
| `limit.browser_fonts_max_bytes` | `4194304` | bytes | `REQ-PLAT-020` |

Which bytes each count (ADR-1642, owner PLAT; `performance/` refers to these names and does not restate the values): `limit.browser_wasm_max_bytes` is the size of `eidovra_app_web_bg.wasm` after wasm-opt; `limit.browser_wasm_gzip_max_bytes` is the gzip (level 9) of that file alone; `limit.browser_bundle_gzip_max_bytes` is the gzip (level 9) of every code and bootstrap file of the bundle together (the wasm file, `eidovra_app_web.js`, `worker.js`, `index.html` and `sw.js`), so it contains the wasm gzip and is the larger of the two gzip limits; `limit.browser_fonts_max_bytes` is the size of `fonts/`, outside every code limit.

The limits are Eidovra decisions. A change requires a new ADR when it exceeds the limit, because the limit is part of the download contract.
