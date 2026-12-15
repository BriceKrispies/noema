# Dependency supply chain, unsafe code, browser sandbox and process properties

Owner: SEC. Index: [index.md](index.md). Platform pins and toolchains are owned by PLAT (`platforms/technology-baseline.md`);
the bootstrap files are infrastructure under ADR-0002. The shipped Rust graph contains the crates emitted from Noema definitions and the
trusted runtime (ADR-0015); WGSL shaders are not crates and are outside cargo-deny and cargo-vet. Decisions: [ADR-1007](../decisions/ADR-1007.md) (dependency policy),
[ADR-1008](../decisions/ADR-1008.md) (unsafe code and browser sandbox properties).

Verified facts used here (checked 2026-12-07):
- cargo-deny checks advisories, bans, licenses and sources; its `[advisories]` table accepts `yanked` (`deny`, `warn`, `allow`),
  `unmaintained` and `unsound` (`all`, `workspace`, `transitive`, `none`), and `ignore`; vulnerability advisories are always errors.
  https://embarkstudios.github.io/cargo-deny/checks/advisories/cfg.html
- cargo-vet records, for each dependency, whether it is audited or exempted, so that new dependencies need a reviewed audit or
  an explicit exemption. https://mozilla.github.io/cargo-vet/
- The browser's Local Network Access rules cover fetch and subresource requests to loopback and private addresses; WebSocket
  connections were not yet gated in Chrome 138 (checked 2026-12-07). https://developer.chrome.com/blog/local-network-access

## 1. Dependency policy

### 1.1 cargo-deny (`deny.toml` at the repository root)

| Section | Setting | Value |
|---|---|---|
| `[advisories]` | `yanked` | `deny` |
| `[advisories]` | `unmaintained` | `workspace` |
| `[advisories]` | `unsound` | `workspace` |
| `[advisories]` | `ignore` | empty array at creation; each entry needs `reason` and an expiry date recorded in `deny.toml` (advisory expiry prevents permanent exceptions) |
| `[bans]` | `multiple-versions` | `warn` |
| `[bans]` | `wildcards` | `deny` |
| `[bans]` | `deny` | `openssl`, `openssl-sys`, `native-tls` (the product uses pure-Rust TLS only where needed; none is needed in v1) |
| `[licenses]` | `allow` | `MIT`, `Apache-2.0`, `Apache-2.0 WITH LLVM-exception`, `BSD-2-Clause`, `BSD-3-Clause`, `ISC`, `Unicode-3.0`, `Zlib`, `MPL-2.0`, `CC0-1.0` |
| `[licenses]` | any other licence | refused; a new licence is added by ADR |
| `[sources]` | `unknown-registry` | `deny` (crates.io only) |
| `[sources]` | `unknown-git` | `deny` |
| `[sources]` | `allow-git` | empty |

### 1.2 cargo-vet (`supply-chain/`)

| Rule | Statement |
|---|---|
| V1 | Every third-party crate in the shipped dependency graph has a `safe-to-deploy` audit, imported from a trusted source named in `supply-chain/config.toml`, or an entry in `exemptions`. |
| V2 | The exemptions list only shrinks: adding an exemption needs an ADR-listed reason, and the gate fails if the exemption count increases relative to the committed value. |
| V3 | Dependencies used only by tests and fuzz harnesses carry the `safe-to-run` criterion instead. |
| V4 | Audit records are committed in `supply-chain/audits.toml`; the lock of imported audits is `supply-chain/imports.lock`. |

### 1.3 Lockfile and updates

- `Cargo.lock` is committed. Every update is a commit of the lockfile alone, with the `cargo deny` and `cargo vet` results of
  the stack in the commit message body. No update is merged without both checks passing on the stacked tip.
- A dependency upgrade that changes a crate's licence or adds a crate with a build script is listed in the commit body.

### 1.4 Vendored decoders (ADR-1518)

The audio decoders (WAV, OGG Vorbis, MP3; `animation/markers-audio.md` §2.1) are vendored: their source is copied into the repository at a pinned upstream version under `vendor/audio/<crate>/`, with the upstream licence file, and `vendor/audio/MANIFEST` records, per file, the upstream crate and version, the licence identifier and the BLAKE3-256 of the file as vendored (patched files are listed with the patch). Each vendored crate's licence is in the allow-list of §1.1 (the candidates are MIT, Apache-2.0, BSD-3-Clause and MPL-2.0 crates; the licence of the exact version is re-verified when it is vendored). Vendored code is not compiled with `unsafe` (the confined `unsafe` of §2 does not cover it), has no build script and no dependency outside the vendored set. A change to a vendored byte raises `AUDIO_DECODER_EPOCH` and needs an ADR, because the decoded PCM is stored project data that must stay bit-identical (AC-ANI-121.4).

## 2. Unsafe code policy

| Rule | Statement |
|---|---|
| U1 | `#![forbid(unsafe_code)]` is set in the root of every core crate emitted from Noema definitions (`eidovra-base`, all crates of the functional core, `eidovra-security`) and of every parser crate of [untrusted-input.md](untrusted-input.md) §1 (ADR-0015). Noema's kernel already guarantees the absence of hidden state and effects in the core definitions; the lint is kept in the emitted root as a regression check and is enforced by archlint (ARCH enforcement-lints). |
| U2 | Boundary crates may contain `unsafe` only in an explicit allow-list kept in the workspace lint configuration, with a `// SAFETY:` comment on every block stating the invariant and the test that exercises it. |
| U3 | A new `unsafe` block outside the allow-list fails the gate. |
| U4 | Dependencies that expose `unsafe` APIs to the core are not permitted; the core uses safe wrappers only. |

## 3. Browser bootstrap and Content-Security-Policy

The browser page is `index.html` (ADR-0002, infrastructure). The host serves the page itself, from its own loopback
listener at the self origin `http://127.0.0.1:<P>` (host-hardening.md §3.1, ADR-1021). The host sends the policy with every
page response, so `<P>` is the bound port of the listener, known before the first request is served. PLAT names the
header mechanism (DEF-PLAT-R11-900). The value is fixed here:

```text
Content-Security-Policy:
  default-src 'none';
  script-src 'self' 'wasm-unsafe-eval';
  worker-src 'self';
  connect-src 'self' http://127.0.0.1:<P> ws://127.0.0.1:<P>;
  img-src 'self' blob: data:;
  style-src 'self';
  font-src 'self';
  object-src 'none';
  base-uri 'none';
  form-action 'none';
  frame-ancestors 'none'
```

| Rule | Statement |
|---|---|
| C1 | No inline script. The bootstrap script is a file; `'unsafe-inline'` and `'unsafe-eval'` are absent. `'wasm-unsafe-eval'` allows WebAssembly compilation only. |
| C2 | `connect-src` admits loopback only, and only on the port `<P>` of the host's listener (`EdgePolicy::listen` after rule B3, from the `pairing.port` preference; `pairing.port` = `0` gives the bound port). The host writes `<P>` into each page response from that bound port; the page is served with no other value. The host is the only server of the page, so `localhost` and `[::1]` are not listed. A page served from an `https` origin in `pairing.origins` is not covered by C1 to C5; the hosted service's page has the policy of `service/security-abuse.md` §2 (ADR-1602), and REQ-SEC-031 covers the host-served page only. Every other network destination, including another local port, is refused by the browser. |
| C3 | `frame-ancestors 'none'` and `X-Frame-Options: DENY` on the page response: the app cannot be framed by another origin (clickjacking). |
| C4 | The CSP is checked by a conformance test that loads the page and asserts that a blocked `fetch` to `https://example.invalid/` fails. |
| C5 | Conformance also asserts, in 20 of 20 probe ports `Q` drawn from the range 1024 to 65535 that exclude `<P>`, that a listener on `Q` accepts a TCP connection from the test harness and that a `fetch` to `http://127.0.0.1:<Q>/` from the page fails because of `connect-src`: the browser reports a `securitypolicyviolation` event for `connect-src` and the request fails with no response. A failure caused by a closed port does not satisfy C5. |

## 4. WebAssembly sandbox properties

| Property | Requirement |
|---|---|
| W-S1 | The module imports only the functions that `wasm-bindgen` generates for the APIs PLAT lists (fetch, WebSocket, OPFS, clipboard, file input, timers, canvas). No other import exists; the import list is compared with the PLAT list by the conformance suite. |
| W-S2 | Linear memory maximum is the main-instance budget of `platforms/browser-host.md` section 4.1, 3 GiB (`-C link-arg=--max-memory=3221225472`, ADR-1642), below the 4 GiB wasm32 addressable limit, so a runaway allocation traps instead of exhausting the browser. Worker instances of the same module are held to their 1 GiB budget by the helper of browser-host section 4.2. The browser derived-store budget of 256 MiB (PERF) applies within these budgets. |
| W-S3 | The wasm release profile uses `panic = "abort"`. A panic terminates the module with a trap; no unwinding code runs in untrusted input paths. |
| W-S4 | Workers are separate instances of the same module with no shared memory (ADR-0005); no `SharedArrayBuffer` is used, so no cross-origin isolation headers are required and none are relied upon. |
| W-S5 | The module has no access to the file system except OPFS (origin-private) and to files the user explicitly selected through a file input (filesystem-scope §4). |
| W-S6 | A wasm module cannot open a listening socket, spawn a process or be an MCP server (MCP security §8). Its MCP access is the paired WebSocket. |

## 5. Native process properties

| Property | Requirement |
|---|---|
| N1 | The host never spawns a child process for MCP or for export (MCP §8). The stdio launcher is the parent, not a child. |
| N2 | The host does not request elevated privileges. A start that finds itself elevated continues without any additional privilege and records `HostStarted` with the elevation state. |
| N3 | The host holds no file handle to the project except the one the store adapter opened for the current operation. |
| N4 | The host's network use is limited to its loopback listener (host-hardening.md §5); outbound connections are not made by the core, and the boundary makes none for MCP. |
| N5 | Exports are written by the boundary under filesystem-scope.md only. |

## 6. Requirements

### REQ-SEC-029 — Dependencies pass the supply-chain policy
- **Statement:** The shipped dependency graph passes cargo-deny with the settings of §1.1 and cargo-vet with the rules V1 to V4, on the stacked tip before any merge.
- **Priority:** must

#### AC-SEC-029.1 — Gate result
- **Criterion:** The gate's `cargo deny check` reports zero errors for all four sections, and zero warnings except `multiple-versions` (§1.1); `cargo vet check` reports zero unaudited, unexempted dependencies; the exemption count equals the committed count (V2). Zero exceptions.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(S, deny_section,
        holds(array.len(cargo.deny_errors(S)) == 0)
        & all(W, deny_warning,
              holds(array.any(cargo.deny_warnings(S), Same(W))) => holds(check_name(W) == "multiple-versions")))
    & holds(array.len(cargo.vet_unaudited_unexempted()) == 0 and cargo.exemption_count() == committed_exemption_count()).
evidence := [static("cargo deny check"), static("cargo vet check")].
```

### REQ-SEC-030 — Unsafe code is confined to the allow-list
- **Statement:** The core and parser crates contain no `unsafe` code, and every `unsafe` block elsewhere is on the allow-list with a `// SAFETY:` comment.
- **Priority:** must

#### AC-SEC-030.1 — Static scan
- **Criterion:** A static scan of all workspace crates finds zero `unsafe` tokens in the forbidden set of U1 and zero `unsafe` blocks without a `// SAFETY:` comment in the rest of the workspace; the lint `forbid(unsafe_code)` is present in each forbidden crate root. Zero violations.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(M, workspace_member,
        holds(unsafe_forbidden_crate(M))
        => holds(array.len(rust.unsafe_tokens(M)) == 0 and rust.root_has_forbid_unsafe_code(M)))
    & all(M, workspace_member,
        holds((\+ unsafe_forbidden_crate(M)))
        => holds(array.len(rust.unsafe_blocks_without_safety_comment(M)) == 0)).
evidence := [static("static scan of all workspace crates"), static("static scan of all workspace crates")].
```

### REQ-SEC-031 — The browser page is sandboxed
- **Statement:** The browser build serves the CSP of §3 and its module has the imports and memory bound of §4, and no other network or file destination is reachable from the page.
- **Priority:** must

#### AC-SEC-031.1 — Conformance of the sandbox
- **Criterion:** The conformance run of the browser build, with the host serving the page at `http://127.0.0.1:<P>` (the self origin of host-hardening.md §3.1), reports: the CSP header that the host sends with that page equals §3 byte for byte with `<P>` the bound port, in 100 of 100 runs with `pairing.port` set to `0` and to a fixed value; the module import list equals the PLAT list (W-S1) with zero extra imports; the memory maximum is 2,147,483,648 bytes; and blocked in 20 of 20 cases each: 20 `fetch` probes to loopback ports `Q` ≠ `<P>`, each with a listener on `Q` (C5), reported as `connect-src` violations; and 20 probe requests (to non-loopback hosts, to a file URL, to an inline script), each reported as a policy violation. Zero deviations.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [fixture("browser_build", 1), fixture("page_origin", "http://127.0.0.1:<P>"), generated(100, "conformance_run"), fixture("pairing_port", [0, "fixed"]),
          generated(20, "loopback_fetch_probe_to_port_Q_not_P_with_listener"), generated(20, "policy_probe"), fixture("policy_probe_kinds", ["non_loopback_host", "file_url", "inline_script"])].
reference := ["section 3 CSP policy", "PLAT import list (W-S1)"].
tolerance := exact.
expect := [bytes_equal(csp_header_sent, csp_policy(bound_port)),
           runs_with_equal_csp_header == 100,
           module_imports == plat_import_list,
           extra_imports == 0,
           memory_maximum_bytes == 2147483648,
           blocked_loopback_probes == 20,
           loopback_probes_reported_as_connect_src_violations == 20,
           blocked_policy_probes == 20,
           policy_probes_reported_as_policy_violations == 20,
           deviations == 0].
```

## 7. Testing

See [tests.md](tests.md) (TEST-SEC-036 to TEST-SEC-038).
