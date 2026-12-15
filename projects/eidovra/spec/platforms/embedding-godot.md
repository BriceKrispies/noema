# Annex (non-normative): an adapter for the Godot editor

**This annex is non-normative.** It names one game engine as the first adapter of the embedding specification [embedding.md](embedding.md). The C ABI, the draw list, the frame, the live-canvas stream and the two modes of that file never depend on this annex, and nothing here changes a byte layout, a function, a status or a requirement of REQ-PLAT-037 to REQ-PLAT-047. Another engine's adapter is a different annex with the same shape. The conformance of this annex is REQ-PLAT-048 to REQ-PLAT-052 ([requirements-embedding.md](requirements-embedding.md), annex conformance) and TEST-PLAT-068 to TEST-PLAT-072 ([tests-embedding.md](tests-embedding.md)). Task: WG-6767, a child of WG-6766.

## 1. What the adapter is

The adapter has two parts, both outside the Eidovra core:

| Part | What it is | Role |
|---|---|---|
| native extension | a GDExtension: a native library that links `eidovra_embed` (the C ABI of embedding section 2) and registers the classes below with the engine | every ABI call; owns one `EidEditor` per open project; owns no graphics object (embedding section 3) |
| editor plugin | an `EditorPlugin` written in the engine's scripting language, loaded by the engine editor | docks the editor panel, forwards engine input, shows the canvas texture, starts the child process of mode 1 |

Registered classes (names are the adapter's, not the spec's): `EidovraEditor` (wraps one `EidEditor`: `step`, `input`, `command`, `query`, `poll_event`), `EidovraCanvasTexture` (an image texture resource that a canvas stream keeps equal to the canvas), and `EidovraPanel` (a control that draws a draw list).

## 2. The two modes in the engine

| Mode of the spec | Adapter name | Behaviour |
|---|---|---|
| mode 2, in-engine | docked | The plugin adds `EidovraPanel` as a dock of the engine editor. Each frame of the editor's main loop it calls `eid_input_event` for the forwarded input (positions in points relative to the panel), `eid_step` with the engine's time (`unix_ms` from the engine's wall clock, `mono_us` from its monotonic clock), drains `eid_canvas_next` into the image of `EidovraCanvasTexture` (a full message replaces the image, a delta updates its rectangles, then the texture is marked changed), and draws `eid_draw_list` into the panel with the engine's 2D drawing calls (one textured triangle mesh per mesh record, with the scissor of embedding section 4.4). Scenes that use `EidovraCanvasTexture` as a sprite's texture change as the user draws. |
| mode 1, separate window | separate-window | The plugin starts the native Eidovra application as a child with `--embed-child`, passes the pairing token on its standard input (embedding section 7.2), connects to the control and canvas channels, and feeds the same `EidovraCanvasTexture` from the socket. The child's window is the editor; the engine shows only the texture. |

Both modes are selected by a project setting of the plugin and can be switched without restarting the engine editor: switching destroys one editor, waits for the store to flush, and creates the other, because a project has one writer (embedding section 8).

The panel's engine input mapping is the table of embedding section 2.10; the mapping from the engine's key constants to `KeyCode` ordinals and the engine's pointer events to `EidInputEvent` is the adapter's own table, checked by the conformance run (section 5), not by the spec.

## 3. Pinning and verifying the engine release

The conformance run uses one exact release of the engine. The pin is a record in `fixtures/embedding/godot-pin.json` with these fields:

| Field | Content |
|---|---|
| `version` | the exact release (major, minor, patch and status such as `stable`), the value of ledger row R9 of `tools/eidovra-spec/ledger-WG-6766.md`, filled in when WG-6767 starts and never a range or a "latest" |
| `source_url` | the URL of the archive on the engine publisher's official download site or the publisher's official release page on its source host, whichever the publisher documents as the official download |
| `archive_name` | the file name of the editor archive for the test host |
| `sha512` | the 128-hex-character SHA-512 digest **published by the engine's publisher** for that archive (the publisher's checksum file of the same release) |
| `signature_file` | the name of the publisher's signature file for the archive or its checksum file, or the text `none provided` when the publisher provides none for that release |
| `signature_key_id` | the key id that verifies the signature, or `none provided` |

Verification, in this order, by a script in the repository (`tools/embedding/fetch_engine.py`), none of which runs at test time:

1. Fetch the archive and the publisher's checksum file over HTTPS from `source_url`'s host only, into a new empty directory.
2. Compute the SHA-512 of the archive and compare it with both the pin's `sha512` and the digest line of the publisher's checksum file for `archive_name`. All three must be equal; a difference stops the script and keeps nothing.
3. When `signature_file` is not `none provided`, verify the signature with the publisher's key of `signature_key_id`, whose fingerprint the pin records; a failure stops the script.
4. Scan the archive and the extracted tree with the operating system's malware scanner and record the result in the run report; a detection stops the script.
5. Extract into a new empty directory and record the BLAKE3 of the editor executable. The test run compares it with the recorded value before it starts.

The archive is fetched once, then kept in the local cache of verified artifacts. The test run takes it from there, with the network disabled (section 4). Nothing is downloaded by the specification work or by the conformance run.

## 4. How the engine runs in the test

- **Sandbox.** The engine editor runs in a restricted environment: a job object or container with a memory cap of at most 8 GiB, a wall-clock limit of 10 minutes for the whole suite, a working directory that is a new empty directory per run, and a read-only copy of the pinned engine and of the fixtures.
- **No network.** The run has no network access: the process has no outbound sockets (the loopback interface only, for mode 1), the engine's update and asset-library checks are disabled by its settings, and a connection attempt to a non-loopback address fails the run.
- **Headless display.** The engine runs with its software renderer or its headless display driver as available, so that no physical display or GPU is required; screenshots are taken from the engine's own viewport textures, not from the operating system's screen.
- **Determinism.** The run uses the trace and the clock of the trace (embedding section 10.3): the adapter's `unix_ms` and `mono_us` come from the trace, not from the machine.

## 5. The conformance suite

### 5.1 The fixture project and the runner

`fixtures/embedding/godot/project/` is an engine project with the adapter, one scene `scene_sprite` with a sprite whose texture is an `EidovraCanvasTexture` of the fixture sprite (64 x 64), and the plugin enabled. `fixtures/embedding/godot/runner/` is the automated runner: a script that starts the pinned editor on that project with the adapter loaded, then replays a trace of `fixtures/embedding/traces/` step by step through the adapter, in the sandbox of section 4. After **every step** it reads back the texture's bytes from the engine (the image data of `EidovraCanvasTexture`) and compares them with the golden canvas of the step (`fixtures/embedding/canvas/`, embedding section 10.2), byte for byte. A step is the unit of a trace line (embedding section 10.3).

The criteria of the conformance run, each with exact counts, are the annex conformance requirements:

| Criterion | Counts | Requirement |
|---|---|---|
| pin and verification | 6 pin fields, 5 verification fetches, 1 tampered archive refused, 3 offline runs | REQ-PLAT-048 |
| binding and docking | 19 of 19 symbols, 3 viewport sizes, 24 forwarded steps | REQ-PLAT-049 |
| texture equals canvas after every step | 24 + 10 + 12 = 46 steps, 4 viewport captures, 12 draw lists, 6 frames, 24 mode 1 steps | REQ-PLAT-050 |
| reopen shows the saved art | 5 cycles | REQ-PLAT-051 |
| screenshots at named points | 8 screenshots | REQ-PLAT-052 |

### 5.2 Goldens

The adapter's draw lists and frames are checked against the same goldens as the reference host (embedding section 10.2), not against goldens of its own: for the 12 states of the draw-list table the adapter, driven by the runner with the engine's input events, produces the draw list through `eid_draw_list`, and the runner writes it to a file and compares it byte for byte (12 of 12); for the 6 frame fixtures it calls `eid_frame` and compares byte for byte (6 of 6). The adapter's drawing of a draw list into the engine's panel is not compared byte for byte (it uses the engine's renderer); the draw list it was given is.

### 5.3 Persistence and screenshots

**Persistence.** After the 24 steps of `t01` (which end with `cmd:project.save` at step 21), the runner closes the editor, starts the engine editor again, opens `scene_sprite`, and compares the texture with the canvas saved. This is repeated for 5 cycles.

**Screenshots at named points.** The run saves 8 PNG files of the engine's viewports under `out/screenshots/`:

| # | Name | Taken | Size (px) |
|---|---|---|---|
| 1 | `docked-01-open-empty` | the docked panel after trace step 2 (sprite created and viewport set) | 1920 x 1080 |
| 2 | `docked-02-after-strokes` | the docked panel after step 12 | 1920 x 1080 |
| 3 | `docked-03-menu-open` | the docked panel after step 22 (a menu open) | 1920 x 1080 |
| 4 | `docked-04-after-reopen` | the docked panel after the first reopen cycle | 1920 x 1080 |
| 5 | `scene-01-before` | the scene viewport before step 3 | 1280 x 720 |
| 6 | `scene-02-after-strokes` | the scene viewport after step 12 | 1280 x 720 |
| 7 | `scene-03-after-undo` | the scene viewport after step 14 | 1280 x 720 |
| 8 | `scene-04-after-reopen` | the scene viewport after the first reopen cycle | 1280 x 720 |

The run report lists the 8 files with their BLAKE3 and the result of every comparison of this section.

## 6. What this annex does not specify

The engine's own scripting API, its resource formats, and the layout of the adapter's source are the adapter's. A change to the engine version is a change of the pin record and a new run of the suite; it needs no change to the specification.
