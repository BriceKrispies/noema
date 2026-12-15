# Technology baseline

Owner: PLAT. Index: [index.md](index.md). Decisions: ADR-0900 (pins), ADR-0901 (docking), ADR-0906 (native floor), ADR-1640 (browser floor: WebGPU only, supported browsers), ADR-1642 (wgpu pin 30.0.2), ADR-0914 (sha2 pin), ADR-0916 (pen bindings: `windows`, `objc2-app-kit`, `x11rb`, `wayland-protocols`), ADR-0918 (`MoveFileExW`). The `glam` pin was removed by rulings-r1 R1.3 (GEO defines its own f64 types, ADR-0109).

This document pins every external technology the application uses, records the capabilities and limitations that were verified for that pin, and states what each limitation means for the design. Facts were read on **2026-12-07** from the crates.io API (`https://crates.io/api/v1/crates/<name>`), the Rust distribution manifest, the wgpu repository, the docs.rs pages cited, MDN, web.dev and the MCP specification. Where a fact was not verified in that session it is marked **not verified** and is covered by a conformance test (`platforms/conformance.md`), never assumed.

## 1. Method and status rules

1. A pin is the newest non-pre-release version on crates.io that satisfies the rules of §2.
2. A capability is **verified** when a cited primary source (docs.rs, MDN, the vendor changelog, the MCP specification) states it. A capability stated by a search summary only is recorded as **not verified**.
3. Every crate listed in §2 is pinned exactly. A version bump is a change to `rust-toolchain.toml`, `[workspace.dependencies]` and `Cargo.lock` together, and requires a new ADR if the MSRV or any listed capability changes.
4. The MSRV column is the `rust_version` of the pinned version from crates.io. The workspace MSRV is `1.100.1` (§2.1), so every row below is compatible.

## 2. Pinned versions

### 2.1 Toolchain

| Item | Pin | Verified fact | Source |
|---|---|---|---|
| Rust stable toolchain | `1.100.1` | Distribution `1.100.1 (20ddd0171 2026-11-25)`, release date `2026-11-27` | static.rust-lang.org channel manifest `[pkg.rust]`; blog.rust-lang.org releases list |
| Rust nightly toolchain (verification tiers only) | `nightly-2026-12-07` (tool-pins §1.1, ADR-1100) | Manifest dated 2026-12-07 names `1.102.0-nightly (d25cb0721 2026-12-06)`. Verified: cargo-fuzz `run --sanitizer` defaults to `address` and accepts `address`, `leak`, `memory`, `thread`, `none` (fuzzing.md §3); cargo-llvm-cov `--branch` is unstable and needs nightly (coverage-mutation.md §2). **Not verified:** that rustup accepts the component name `llvm-tools` (cargo-llvm-cov's README names `llvm-tools-preview`); TEST-PLAT-001 checks the name and the manifest at pin time | static.rust-lang.org nightly manifest (`channel-rust-nightly.toml`, read 2026-12-07); cargo-fuzz `src/options.rs` (main branch) and the cargo-llvm-cov README, read 2026-12-07 |
| Rust edition | `2024` | ADR-0001 | ADR-0001 |
| Targets | [build-packaging.md](build-packaging.md) §2.2 | — | — |

### 2.2 Crates

| Crate | Pin | MSRV (`rust_version`) | Used by | Verified facts (see §3 for detail) |
|---|---|---|---|---|
| `wgpu` | `=30.0.2` | 1.87 | `eidovra-gpu`; `eidovra-app-*` via eframe | Resolved by the eframe 0.38.0 lock of the Noema host (§3.1, ADR-1642); the browser build enables `webgpu` only (ADR-1640); features `webgpu` and `webgl` exist in 30.0.2 (crates.io, read 2026-12-13) |
| `egui` | `=0.38.0` | 1.95 | `eidovra-ui` | `Event::Touch.force: Option<f32>` in 0–1 (§3.2) |
| `eframe` | `=0.38.0` | 1.95 | `eidovra-app-native`, `eidovra-app-web` | Native and web runners; docs.rs `eframe` pages returned HTTP 404 in this session; `WebOptions` / `WebRunner` shape **not verified** |
| `egui_dock` | `=0.23.0` | 1.95 | `eidovra-ui` | `DockState`, `TabViewer`, `DockArea`, main and window surfaces (§3.3); normal dependency `egui ^0.38` (§3.3) |
| `winit` | `=0.30.13` (the version eframe 0.38.0 resolves to; checked in `Cargo.lock` at pin time, see §3.4) | 1.70.0 | transitively through eframe; `eidovra-platform-native` events | Touch, TouchpadPressure, ScaleFactorChanged facts (§3.4). 0.31.0 exists only as beta.4 (2026-10-24, MSRV 1.86) and is not pinned |
| `wasm-bindgen` | `=0.2.130` | 1.81 | `eidovra-app-web`, `eidovra-platform-web`, `eidovra-store-opfs`, `eidovra-jobs` | Version only; `web-sys` and `js-sys` are pinned to the same `0.2.130` |
| `wasm-bindgen-cli` | `=0.2.130` | — | build (`build-packaging.md` §4) | Must equal the library version; mismatch is a build error |
| `imbl` | `=7.0.2` | 1.85 | `eidovra-core` and all core crates (ADR-0009) | Version only; `OrdMap`, `OrdSet`, `Vector` used by ADR-0009 **not re-verified in this session** |
| `libm` | `=0.2.16` | 1.63 | `eidovra-math` (contracts §10.3): the interim implementation of the elementary functions in emitted Rust until Noema WG-6582 supplies them as Noema definitions (ADR-0015); the row is removed by ADR when that happens | Pure-Rust transcendental functions (contracts §10.3) |
| `windows` | `=0.101.0` | 1.85 | `eidovra-platform-native` only (ADR-0120 row in crate-graph §4): `MoveFileExW` write-through (ADR-0918), `GetPointerPenInfo` and `SetWindowSubclass` for the Windows pen binding (ADR-0916) | crates.io read 2026-12-07: newest stable 0.101.0, created 2026-11-30, `rust_version` 1.85. Feature flags of the Win32 modules used; API behaviour verified against learn.microsoft.com for `MoveFileExW` and `POINTER_PEN_INFO` (§3.7) |
| `objc2-app-kit` | `=0.3.2` | 1.71 | `eidovra-platform-native` only (ADR-0120 row): `NSEvent` tablet points for the macOS pen binding (ADR-0916) | crates.io read 2026-12-07: newest stable 0.3.2, created 2025-10-04, `rust_version` 1.71. `NSEvent` tilt and eraser facts in §3.7 |
| `x11rb` | `=0.14.0` | 1.68 | `eidovra-platform-native` only: XInput2 valuators for the Linux X11 pen binding (ADR-0916). Needs an allow-list row from ARCH (DEF-ARCH-R2-700) | crates.io read 2026-12-07: newest stable 0.14.0, created 2026-07-16, `rust_version` 1.68. API **not verified** |
| `wayland-protocols` | `=0.32.13` | 1.86 | `eidovra-platform-native` only: `zwp_tablet_v2` for the Linux Wayland pen binding (ADR-0916). Its `wayland-client` version is the one winit resolves; TEST-PLAT-001 checks there is one. Needs an allow-list row from ARCH (DEF-ARCH-R2-700) | crates.io read 2026-12-07: newest stable 0.32.13, created 2026-06-19, `rust_version` 1.86. API **not verified** |
| `blake3` | `=1.8.9` | none declared | core (ADR-0006, ADR-0103, ADR-0207) | `derive_key` and `hash` (ADR-0103); crate declares no MSRV |
| `postcard` | `=1.2.0` | 1.88 | core canonical encoding (ADR-0006) | Canonical encoding; field-order and ordered-map rules are Eidovra rules (DATA) |
| `serde` | `=1.0.229` | 1.56 | core and boundary | Version only |
| `serde_json` | `=1.0.157` | 1.71 | core JSON shapes; MCP | Version only |
| `schemars` | `=1.2.3` | 1.74 | `eidovra-mcp` schema generation (MCP) | Version only; MCP tool input schemas are generated from command types (ADR-0010) |
| `smol_str` | `=0.3.7` | 1.89 | core short identifiers (ADR-0104) | Version only |
| `rmcp` | `=3.12.1` | 1.88 | `eidovra-mcp-host` (MCP SDK) | Newest stable on crates.io. `mcp/protocol.md` cites 3.6.0; that citation is out of date (Contract issue C-PLAT-03). MCP specification `2025-11-25` is the current published version (§5.3) |
| `png` | `=0.18.1` | 1.73 | `eidovra-pixel-editor` / `eidovra-export` PNG codec (PNG rules in `editor/pixel-editor/formats/png-gif.md`) | Version only; decode and encode APIs **not verified** |
| `gif` | `=0.14.2` | 1.62 | GIF codec (`editor/pixel-editor/formats/png-gif.md`) | Version only |
| `miniz_oxide` | `=0.9.1` | none declared | `eidovra-export`, through the `png` codec route and `flate2` (ADR-0120, ADR-0143), and `eidovra-pixel-editor` as a direct dependent for pixel editor zlib cels, deflate and inflate (`crate-graph.md` §4, `enforcement-lints.md` §5, `editor/pixel-editor/formats/ase-chunks.md` §5.6, ADR-1156) | Pure Rust; version pin required by export determinism rules |
| `getrandom` | `=0.4.4` | 1.85 | boundary only: `eidovra-app-native`, `eidovra-app-web`, `eidovra-cli`; OS entropy for `ReplicaId` and root seeds (contracts §12, ADR-0120); its `rand_core` route is ADR-0143 | Newest entry of the local crates.io index cache read 2026-12-08 (version 0.4.4, not yanked, `rust_version` 1.85). The wasm32 entropy feature set is **not verified**; TEST-PLAT-001 checks it at pin time |
| `sha2` | `=0.11.0` | 1.85 | `eidovra-export`, `eidovra-conformance` (SHA-256 of exported files, ADR-0914); `eidovra-platform-model` (the digest rule of `FileWriteRequest::validate`, ADR-0922, effective when crate-graph §4 names it) | crates.io metadata read 2026-12-07: published 2026-03-25; normal dependencies `digest ^0.11`, `cfg-if ^1`, `cpufeatures ^0.3` |
| `tungstenite` | `=0.30.0` | 1.85 | `eidovra-mcp-host`, `eidovra-mcp-bridge` (ADR-0010) | Version only |
| `crossbeam-channel` | `=0.5.17` | 1.60 | host channels (crate-graph §4) | Version only |
| `clap` | `=4.6.10` | 1.85 | `eidovra-cli` | Version only |
| `arboard` | `=3.7.0` | 1.71.0 | `eidovra-platform-native` clipboard | Text, HTML (set only), RGBA images; platform notes (§3.5) |
| `rfd` | `=0.18.0` | 1.92 | `eidovra-platform-native` file dialogs | Version and MSRV only; dialog behaviour per OS **not verified** |
| `open` | `=5.4.5` | 1.62 | `eidovra-platform-native` external open | Version only |
| `wasmi` | `=2.0.6` | 1.86 | the script host of `eidovra-script-host` (native build only; the browser build runs the same module through the browser's `WebAssembly` API with `js-sys`): hosts the Lua 5.4 module `eidovra-lua.wasm` with `host_call` and `tick` as its only imports (`editor/pixel-editor/parity-gaps/scripting.md` §1.1; ADR-1237) | crates.io read 2026-12-12: newest stable 2.0.6, created 2026-12-11, `rust_version` 1.86. A pure-Rust interpreter with no native code generation. Decided dependency of the platform (owner decision 2026-12-12, WG-6836); the runtime's own fuel feature is not used, the fuel counter being part of the module. API **not verified**; TEST-PLAT-001 checks the pin and the absence of any import beyond the two functions |
| `binaryen` (`wasm-opt`) | release `version_134` (tag `version_134.a`, 2026-12-03) | — | build (`build-packaging.md` §5) | Latest release on the GitHub releases page at read time |

Crates not in this table are forbidden in every class until ARCH adds a row by ADR (crate-graph §4). The three crates named as contract-level necessities but absent from crate-graph §4 are listed in `_interfaces.md`, Contract issues C-PLAT-01 and C-PLAT-02.

**No HTTP client is pinned.** This table names no HTTP client crate, so the SDK's Streamable HTTP transport is not built. The SDK's only remote transport is the stdio child process of `eidovra-headless mcp --stdio`, which needs no HTTP crate (ADR-0817 point 2; automation/sdk.md §2). An HTTP client enters only as a row of this table plus a row of crate-graph §4 by ADR, and this paragraph is then removed in the same change.

### 2.3 Workspace rules tied to the pins

- `[workspace.package] rust-version = "1.100.1"`; `clippy.toml` `msrv = "1.100.1"` (enforcement-lints §2.3).
- Every crate in §2.2 that a workspace member uses is declared once in `[workspace.dependencies]` with `=` and is consumed with `workspace = true`. A second declaration with a different version fails `cargo deny` (`build-packaging.md` §7).

### 2.2a Verification tools

The verification tools and the nightly toolchain are pinned in [tool-pins.md](tool-pins.md) §1; they serve the test kinds of verification/test-kinds-tooling.md §2. The JPEG reference encoder is `libjpeg-turbo` 3.2.1 (tool-pins §1.1, conformance only); the product JPEG codec is not a pinned crate (other-formats §4.1).

### 2.4 Reference runner

The reference runner and its platform facts are in [tool-pins.md](tool-pins.md) §2.

## 3. Verified capabilities and limitations by library

### 3.1 wgpu 30.0.2

- Pin evidence (ADR-1642): the resolved lockfile of the Noema host, `C:/dev/noema/runtime/noema-host-egui/Cargo.lock`, resolves `eframe` 0.38.0 and `egui-wgpu` 0.38.0 to `wgpu` 30.0.2 (entries at lines 685, 738 and 3062), with `wgpu-core` and `wgpu-types` at 30.0.2 (lines 3092 and 3229). The pin of this file is therefore 30.0.2, not 31.0.1.
- crates.io API, `https://crates.io/api/v1/crates/wgpu/30.0.2`, read 2026-12-13: `rust_version` 1.87.0, published 2026-11-12, not yanked; the features `webgpu` and `webgl` exist.
- The browser build enables the feature `webgpu` only. `webgl` is not enabled in any build of the browser host (ADR-1640 decision 1; TEST-PLAT-003).
- **Limits.** No fixed table of wgpu limits is a design input. The required and optional limits of the browser are those of browser-host §3.5, read from the adapter at start. The values recorded in earlier revisions of this section for wgpu 31.0.1 and its WebGL2 downlevel defaults are withdrawn as sources (ADR-1640, ADR-1642); they are not restated for 30.0.2.
- **Not verified:** the default backend order on `wasm32` for 30.0.2 and the `Device::on_uncaptured_error` behaviour on each browser. TEST-PLAT-003 and TEST-PLAT-078 check them at pin time and on each browser class.

### 3.2 egui 0.38.0 and eframe 0.38.0

- egui `Event::Touch { device_id, id, phase, pos, force }`: `force` is `Option<f32>` from 0.0 (none) to 1.0 (maximum), and `None` when the platform does not report pressure. `PointerMoved(Pos2)`, `MouseMoved(Vec2)` (unfiltered, optional) and `PointerButton` with `pos`, `button`, `pressed`, `modifiers`. Touch-up sends `PointerButton { pressed: false }` and then `PointerGone` (docs.rs `egui::Event`, read 2026-12-07). Pen pressure reaches egui through `Touch.force`; the docs do not state per-platform reporting.
- egui 0.38.0 is the egui version required by egui_dock 0.23.0 (§3.3).
- eframe web runner and `WebOptions` were **not verified**: `docs.rs/eframe/latest/eframe/struct.WebOptions.html` returned HTTP 404 at read time. TEST-PLAT-004 verifies the entry points of `browser-host.md` §2.3 and the backend order of §2.2 at build time. Until TEST-PLAT-004 has passed on a W-* class, the browser pen source is reported `Degraded` (ADR-0905, ADR-0910), and the path from `PointerEvent.pressure` through eframe into egui is a conformance step (TEST-PLAT-006), not an assumed fact.

### 3.3 egui_dock 0.23.0

- `DockState<Tab>` is generic over the tab type; `DockState::new(tabs)` creates the main surface's root node; `add_window(tabs)` creates a window surface for an undocked tab; `main_surface_mut()` returns the `Tree` for programmatic `split_left` and `split_below` with a `NodeIndex` (docs.rs `egui_dock`, read 2026-12-07).
- `TabViewer` has an associated `Tab` type; `id`, `title` and `ui` are required methods; tab ids must be unique per tab (`Id::new(tab)` in the example).
- Rendering: `DockArea::new(&mut dock_state).style(...).show_inside(ui, &mut viewer)`.
- Limitation: `DockState` is not used as the persisted format (ADR-0901). Its internal serialization is **not verified**.
- MSRV 1.95 (crates.io `rust_version` of 0.23.0).
- Dependency metadata read 2026-12-07 (`https://crates.io/api/v1/crates/egui_dock/0.23.0/dependencies`): normal dependency `egui` requirement `^0.38`; `eframe` appears only as a dev dependency. The workspace therefore links one egui version, `=0.38.0`, which satisfies `^0.38`.
- Licence (crates.io metadata): MIT.

### 3.4 winit 0.30.13

- The newest stable winit on crates.io is 0.30.13 (created 2026-03-02, MSRV 1.70.0). 0.31.0 exists only as pre-releases (beta.1 and beta.2 from 2025-11-16, beta.3 from 2026-09-04, beta.4 from 2026-10-24).
- `WindowEvent::Touch(Touch)`: on the web, touch positions ignore CSS border, padding and transform; **macOS does not support touch events** (docs.rs `winit::event::WindowEvent`, read 2026-12-07).
- `TouchpadPressure { pressure, stage }`: pressure 0–1 with an integer stage; supported only on Apple MacBooks with Force Touch.
- `MouseInput { device_id, state, button }` and `CursorMoved { device_id, position: PhysicalPosition<f64> }` carry no pressure. `CursorMoved` positions are physical pixels from the window's top-left.
- `ScaleFactorChanged { scale_factor: f64, inner_size_writer }` fires on resolution change, scale change, or moving the window between displays; by default the window adopts the OS-suggested size; the application may set another size through `InnerSizeWriter`.
- `event::Force`: `Calibrated { force, max_possible_force, altitude_angle }` (documented as iOS-specific) and `Normalized(f64)` (1.0 is the maximum). Platforms that report force for touch or pen were not listed on the page (**not verified** beyond iOS).
- Pen support: winit issue #99 (pen pressure, tilt and azimuth) is open at read time, and a summary of its comments says Windows has pressure support in the event loop and that Wayland stylus support was not implemented (`https://github.com/rust-windowing/winit/issues/99`, search summary; **not verified** from the issue page). ADR-0905 is written so that this status does not change the design.

### 3.5 arboard 3.7.0 (clipboard, native)

- Text via `get_text` and `set_text`; HTML via `set_html`, which writes HTML with a plain-text alternative and has no getter; images via `get_image` returning `ImageData` and `set_image` (docs.rs `arboard::Clipboard`, read 2026-12-07). The page did not state the pixel format of `ImageData`; **not verified** whether it is RGBA8 with `width` and `height` fields. TEST-PLAT-008 checks the pixel layout. Native image clipboard use is therefore specified in terms of the adapter's own conversion (`native-host.md` §6.3).
- Linux (Wayland and X11): the application that set the clipboard hosts the data; when its last `Clipboard` is dropped the contents may become unavailable.
- Windows: the clipboard is global and one thread can hold it at a time; parallel use from several threads can fail or deadlock. The adapter owns one `Clipboard` on the UI thread (boundary-adapters §3.2).
- macOS: images are written as `NSImage`.

### 3.6 Other crates (versions only, behaviour specified in their owners' documents)

- `png` 0.18.1 and `gif` 0.14.2: codecs used by the pixel editor format rules (`editor/pixel-editor/formats/png-gif.md`). API behaviour **not verified**; the conformance suite decodes every fixture.
- `miniz_oxide` 0.9.1: pure-Rust Deflate; export level 6 default strategy (`export/raster-maps.md` §2.2).
- `rfd` 0.18.0: file dialogs on native platforms. Requires Rust 1.92, which the pinned toolchain satisfies.
- `open` 5.4.5: opens URLs and paths with the operating system's default handler.
- `tungstenite` 0.30.0: localhost WebSocket for the browser pairing (ADR-0010).

### 3.7 Platform bindings added by ADR-0916 and ADR-0918

- `MoveFileExW` (learn.microsoft.com, read 2026-12-07): `MOVEFILE_WRITE_THROUGH` (value 8) makes the function not return until the move is on disk, and a move performed as copy and delete is flushed before return. It may be combined with `MOVEFILE_REPLACE_EXISTING` (value 1). Used by ADR-0918. The documented guarantee is the function's own; the behaviour on each file system is **not verified** and TEST-PLAT-038 injects failures to check the result.
- `POINTER_PEN_INFO` (learn.microsoft.com, read 2026-12-07): `pressure` normalized to 0..1024 (0 when the device reports none); `tiltX` and `tiltY` in −90..+90 (positive x tilts right, positive y tilts toward the user), default 0; `penFlags` takes the Pen Flags constants, among them the eraser flag. Retrieved by `GetPointerPenInfo` and related functions; minimum client Windows 8 (desktop apps). Used by ADR-0916.
- `NSEvent.tilt` (Apple developer documentation page read 2026-12-07 shows only its title; the range −1..+1 and the eraser pointing device type are **not verified** from the page and are checked by TEST-PLAT-006 on an Apple silicon Mac in the release check). Used by ADR-0916 with the scale of 90 degrees.
- Pointer Events: the eraser end is `PointerEvent.button == 5` during contact and `buttons` bit 32; the MDN page for `PointerEvent.button` could not be read in this session (HTTP 404), so this fact is **not verified** and TEST-PLAT-006 checks it on a W-* class.
- wgpu `force_fallback_adapter` (the request option that returns only a fallback adapter): present in the wgpu API and in the WebGPU header; wgpu CI notes name WARP for DX12, llvmpipe for GL and lavapipe for Vulkan on Linux. The selection rule is **not verified** beyond those CI notes; TEST-PLAT-030 records the adapter each native class selects. Used by ADR-0917.

## 4. Browser platform facts

### 4.1 WebAssembly

- `WebAssembly.Memory` with the default `i32` addressing: at most 65,536 pages, which is 4 GiB (4,294,967,296 bytes); `maximum` is a hint the engine may clamp; a request beyond the browser's memory raises `RangeError`. `memory64` addressing has no page limit stated on MDN and is not used (MDN `WebAssembly.Memory`, read 2026-12-07).
- Consequence: the 4 GiB address space is a hard ceiling; the application budget of the main instance is 3 GiB (`browser-host.md` §4.1, the owner of the browser memory numbers, ADR-1642).

### 4.2 WebGPU availability

Verified on 2026-12-13 from the official pages named in ADR-1640 (decision 2 and its table):

- Chrome and Edge version 113 or later on Windows (Direct3D 12), macOS and ChromeOS (Chrome for Developers, `https://developer.chrome.com/blog/webgpu-io2023`; web.dev article of 2025-11-25, `https://web.dev/blog/webgpu-supported-major-browsers`). Linux support is in progress.
- Firefox 141 on Windows (Firefox 141 release notes); Firefox 145 on macOS 26 on Apple silicon (Firefox 145 release notes); Firefox 147 on every supported macOS version on Apple silicon (Firefox 147 release notes). Linux, Android and Intel Macs are in progress (web.dev). Whether WebGPU is enabled by default on each platform is **not verified**.
- Safari 26.0 added WebGPU (WebKit blog, `https://webkit.org/blog/17640/webgpu-is-now-available-in-safari-26/`, post of 2025-12-12). web.dev states macOS Tahoe 26, iOS 26, iPadOS 26 and visionOS 26; the WebKit post names no operating-system version.
- The value "Chrome and Edge 144" of an earlier search summary is **not verified** and is not used.
- MDN `WebGPU_API` (read 2026-12-07): WebGPU is available only in secure contexts (HTTPS). The compatibility table did not load.
- The supported set and its minimums are ADR-1640 decision 2. Firefox and Chrome on Linux are not supported in version 1.

### 4.3 Browser graphics API

- The browser build has no WebGL2 path and no WebGL limits (ADR-1640 decision 1). A browser without WebGPU is shown the unsupported page (browser-host §3.1).

### 4.4 Origin Private File System (OPFS)

- Baseline "widely available" since March 2023; secure contexts only; available in Web Workers (MDN OPFS, read 2026-12-07).
- `FileSystemSyncAccessHandle` (`createSyncAccessHandle()`, asynchronous to obtain) provides synchronous `read`, `write`, `truncate`, `getSize`, `flush`, `close`, in Workers only.
- Subject to the storage quota (`navigator.storage.estimate()`); clearing site data deletes it; no permission prompt; files do not map one-to-one to visible files.
- Browser version minima: **not verified** from the page; ADR-1640 minimums apply.
- `FileSystemHandle.move()` (used by PER compaction and by atomic replacement, browser-host §5): support per browser **not verified**. browser-host §5 defines behaviour where it is absent, and TEST-PLAT-021 records its presence per host class.

### 4.5 File System Access API

- `showOpenFilePicker`: secure context; transient user activation required, the call "was not called via a user interaction" throws `SecurityError` (MDN, read 2026-12-07). The compatibility table did not load; MDN marks the API as not Baseline. Firefox and Safari support is **not verified**. Feature detection by `typeof window.showOpenFilePicker === "function"` is therefore required (ADR-0904).

### 4.6 Clipboard API

- `navigator.clipboard`, `Clipboard` and `ClipboardItem` are available only in secure contexts and are not available in Web Workers (MDN Clipboard API, read 2026-12-07).
- Reading: transient activation, or a browser or OS paste element. Chromium requests the `clipboard-read` permission when the document has focus and the spec conditions are not met. Firefox and Safari show an ephemeral "Paste" menu after one second of activation; they do not support `clipboard-read` or `clipboard-write` permissions.
- Writing: Chromium needs the `clipboard-write` permission or transient activation; Firefox and Safari need transient activation.
- Required MIME types for `read()` and `write()`: `text/plain`, `text/html` and `image/png`. Other types are optional; `ClipboardItem.supports(type)` tests support.
- Some browsers allow only one `ClipboardItem` per write.
- `clipboardchange` fires only with sticky activation or after `clipboard-read` is granted.
- Baseline "widely available" since March 2020.

### 4.7 PointerEvent pressure

- `PointerEvent.pressure`: number from 0 to 1 inclusive. Mouse: `0.5` while a button is pressed, `0` otherwise. Pen: intermediate values reflecting the hardware (MDN `PointerEvent/pressure`, read 2026-12-07). `pointerType` values include `"mouse"`, `"pen"` and `"touch"`.
- Baseline "widely available" since July 2020.

### 4.8 Fullscreen API

- Transient user activation required to enter fullscreen (MDN `Fullscreen_API`, read 2026-12-07). Controlled by the `fullscreen` Permissions-Policy directive; the default allowlist is `self`; a third-party frame needs `allow="fullscreen"` and a header allowing its origin.
- Marked "limited availability", not Baseline. Secure-context requirement and Escape behaviour **not verified** from the page; the application does not depend on either (`browser-host.md` §9.3).

### 4.9 Keyboard Lock API

- `navigator.keyboard.lock(keyCodes?)`: experimental, limited availability, secure contexts only. Captures only keys the operating system grants; a later call replaces the earlier set; invalid codes throw `InvalidAccessError` (MDN `Keyboard/lock`, read 2026-12-07).
- Whether reserved browser chords (Ctrl+N, Ctrl+T, Ctrl+W) can be locked: **not verified**. ADR-0903 does not depend on it.

### 4.10 Module workers

- `Worker` constructor: Baseline since July 2015 (some parts vary). Module workers use CORS for imports; the worker script must be same-origin, `blob:` or `data:`; `data:` has an opaque origin (MDN `Worker/Worker`, read 2026-12-07).
- Module worker support per browser: **not verified** from the page; ADR-1640 minimums make it a requirement and TEST-PLAT-004 records it.

## 5. Native platform facts

### 5.1 Window and DPI

- winit `ScaleFactorChanged` and `CursorMoved` physical coordinates (§3.4). egui uses logical points; `pixels_per_point` is the scale factor the UI receives.
- The raster and canonical renders are independent of the display scale; the viewport displays them at the integer or fractional zoom of ADR-0414.

### 5.2 Pen and touch

- See ADR-0916 and native-host §4.3 for the per-OS pen bindings (pressure, tilt, eraser). The winit pen status of §3.4 does not change the design, because the bindings do not use winit's pen data.

### 5.3 MCP

- MCP specification latest version `2025-11-25` on `https://modelcontextprotocol.io/specification/2025-11-25` (read 2026-12-07). The specification defines JSON-RPC 2.0 messages, stateful connections, server and client capability negotiation, resources, prompts, tools, and the client features sampling, roots and elicitation. Transports are specified in `mcp/` (MCP owner); PLAT's host layer only supplies stdio and localhost sockets.

## 6. Alternatives considered and rejected

| Alternative | Rejected because |
|---|---|
| `egui_dock` replacement by a bespoke docking implementation | Docking is commodity; the owner's UI rules are met by a conversion layer (ADR-0901) |
| `image` crate for PNG and GIF | Pins above name the codec crates the format rules cite; `image` pulls codecs outside the pinned set |
| `winit` 0.31 beta | Pre-release; ADR-0900 pins stable only |
| Shared-memory wasm threads with `SharedArrayBuffer` | Requires cross-origin isolation and a nightly toolchain (ADR-0005) |
| `keyboard.lock` for reserved chords | Experimental, secure-context and OS-permission dependent (ADR-0903) |
| Electron or a WebView wrapper | Forbidden by the brief (section 2) and ADR-0002 |

## 7. Cross-area consequences

- `architecture/crate-graph.md` §4 must gain rows for `libm` (already named), `miniz_oxide`, `png`, `gif`, `schemars`, `rmcp`, `arboard`, `rfd`, `open`, `egui_dock` and `winit`, or these crates are forbidden by the allow-list. Recorded as Consumes ARCH in `_interfaces.md`.
- `mcp/protocol.md` must cite `rmcp` 3.12.1 (Contract issue C-PLAT-03).
- `export/raster-maps.md` cites `miniz_oxide` by PLAT pin, which §2.2 satisfies. `editor/pixel-editor/formats/ase-chunks.md` places the pixel editor zlib cel codec in `eidovra-pixel-editor`, which the allow-list routes directly to `miniz_oxide` (ADR-1156).

## 8. References

1. crates.io API, per crate: `https://crates.io/api/v1/crates/<name>` for wgpu, eframe, egui, egui_dock, winit, wasm-bindgen, imbl, libm, blake3, postcard, serde, serde_json, schemars, smol_str, rmcp, png, gif, miniz_oxide, tungstenite, crossbeam-channel, clap, arboard, rfd, open (read 2026-12-07).
2. Rust distribution manifest `https://static.rust-lang.org/dist/channel-rust-stable.toml`; Rust release announcements `https://blog.rust-lang.org/releases/`.
3. wgpu CHANGELOG `https://github.com/gfx-rs/wgpu/blob/trunk/CHANGELOG.md`; wgpu limits `https://raw.githubusercontent.com/gfx-rs/wgpu/trunk/wgpu-types/src/limits.rs`.
4. docs.rs egui_dock `https://docs.rs/egui_dock/latest/egui_dock/` and `https://docs.rs/egui_dock/0.23.0/egui_dock/`.
5. docs.rs egui `https://docs.rs/egui/latest/egui/enum.Event.html`.
6. docs.rs winit 0.30.13 `https://docs.rs/winit/0.30.13/winit/event/enum.WindowEvent.html`; `https://docs.rs/winit/latest/winit/event/enum.Force.html`.
7. winit issue 99 `https://github.com/rust-windowing/winit/issues/99`.
8. arboard `https://docs.rs/arboard/latest/arboard/struct.Clipboard.html`.
9. Binaryen releases `https://github.com/WebAssembly/binaryen/releases`.
10. MDN: WebAssembly.Memory `https://developer.mozilla.org/en-US/docs/WebAssembly/Reference/JavaScript_interface/Memory/Memory`; WebGPU API `https://developer.mozilla.org/en-US/docs/Web/API/WebGPU_API`; showOpenFilePicker `https://developer.mozilla.org/en-US/docs/Web/API/Window/showOpenFilePicker`; Clipboard API `https://developer.mozilla.org/en-US/docs/Web/API/Clipboard_API`; OPFS `https://developer.mozilla.org/en-US/docs/Web/API/File_System_API/Origin_private_file_system`; Keyboard.lock `https://developer.mozilla.org/en-US/docs/Web/API/Keyboard/lock`; Worker `https://developer.mozilla.org/en-US/docs/Web/API/Worker/Worker`; Fullscreen API `https://developer.mozilla.org/en-US/docs/Web/API/Fullscreen_API`; PointerEvent.pressure `https://developer.mozilla.org/en-US/docs/Web/API/PointerEvent/pressure`.
11. web.dev, WebGPU in major browsers `https://web.dev/blog/webgpu-supported-major-browsers`.
12. MCP specification 2025-11-25 `https://modelcontextprotocol.io/specification/2025-11-25`.
