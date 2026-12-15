# Reference consumer and conformance suite

Owner: EXP. Identifiers: REQ-EXP-060..062, TEST-EXP-060..062.
Consumes: every ERF file of this directory; VER (test strategy and golden-image handling); PLAT (build targets).

The reference consumer is the executable form of `engine-interop.md` and `runtime-format.md`. It exists so that
an independent implementation can be checked against it, and so that the specification has one machine-checked
reader. It is not part of the synthesis application.

## 1. The crate

| Item | Value |
|---|---|
| Crate name | `erf-reference` (package name; library target `erf_reference`) |
| Location | `runtime-ref/` at the repository root (created by the implementation work package, not by this specification) |
| Edition | 2024, the workspace toolchain (`platforms/technology-baseline.md`) |
| `#![forbid(unsafe_code)]` | yes |
| Dependencies (allowed) | `serde` and `serde_json` (manifest), `sha2` (SHA-256), `png` (PNG decode), `libm` (transcendentals) |
| Dependencies (forbidden) | any crate of the Eidovra application, renderer, solver, synthesis or store families; in particular `eidovra-*`, `egui`, `eframe`, `wgpu`, `imbl`, `postcard`, `blake3` |
| Floating point | f64 everywhere; `libm` for transcendentals; no `mul_add` (contracts §10) |
| Side effects | none in the library. File access is confined to the `ByteSource` trait the caller supplies |

The forbidden-dependency rule is what AC-EXP-055.1 checks. The crate's dependency graph is printed by the build and compared
against the allowed list.

## 2. Public interface

```rust
pub trait ByteSource {
    /// Returns the bytes of a package-relative path, for example "erf.json" or "buffers/0000.bin".
    /// Paths are validated by the crate before the call (runtime-format.md section 14).
    fn read(&self, path: &str) -> Result<Vec<u8>, SourceError>;
}

/// A decoded PNG of the package: straight (non-premultiplied) alpha, `width * height * 4` bytes of `r, g, b, a`, the dimensions checked against the declaration.
pub struct DecodedTexture {
    pub width: u32,
    pub height: u32,
    pub rgba: Vec<u8>,
}

pub struct LoadedPackage {
    pub manifest: ErfManifest,                 // runtime-format.md section 6.1
    pub buffers: Vec<Vec<u8>>,                 // bytes per BufferDecl, every buffer verified (SHA-256, length)
    pub textures: Vec<DecodedTexture>,         // decoded PNG, straight alpha, width and height checked
}

// Verification is not optional: every payload is checked by `load` (runtime-format.md section 6.1, rule `integrity`).
// There is no policy argument, so no caller can skip it (ADR-0769).
pub fn load(source: &dyn ByteSource) -> Result<LoadedPackage, LoadError>;
pub fn validate(manifest: &ErfManifest, package: &LoadedPackage) -> ValidationReport;   // runtime-format.md section 10

pub fn composite_frame(sprite: &SpriteDecl, frame: usize, pkg: &LoadedPackage) -> Result<PixelGrid, LoadError>; // section 4
pub fn draw_order(scene: &SceneDecl) -> Vec<u32>;                                       // engine-interop.md section 3, objects
pub fn layer_order(sprite: &SpriteDecl) -> Vec<u32>;                                    // engine-interop.md section 3, layers
pub fn skinning_matrices(asset: &AssetDecl, pose: &Pose) -> Vec<[f64; 16]>;            // section 5, J_j = W_j * IB_j
pub fn skin_positions(mesh: &MeshDecl, skin: &SkinDecl, mats: &[[f64; 16]], pkg: &LoadedPackage) -> Vec<[f64; 3]>;
pub fn solve_chain(chain: &IkChainDecl, skel: &SkeletonDecl, pose: &mut Pose) -> IkReport;   // engine-interop.md section 5
// Playback samples at the unwrapped playback time `now_us`; `prev_us` is the previous sample (None at playback start).
pub fn sample_clip(clip: &ClipDecl, prev_us: Option<i64>, now_us: i64, pkg: &LoadedPackage) -> ClipSample; // section 6
pub fn body_inertia(body: &BodyDecl) -> Result<Inertia, LoadError>;                      // engine-interop.md section 7.2
pub fn convert_position(target: Convention, p: [f64; 3]) -> [f64; 3];                    // runtime-format.md section 4.3
pub fn convert_quat(target: Convention, q: [f64; 4]) -> [f64; 4];

pub enum Convention { EidovraV1, YDownRh, YUpLh, YDownLh }
```

`Pose` holds, per bone, a TRS value (rest values unless overridden). `IkReport` lists the chains with `ik.target_at_root` and
`ik.not_converged` diagnostics. `ClipSample` holds the sampled bone TRS values, the sprite frame index (when a `SpriteFrame`
channel exists), the deform positions when a `DeformTrack` exists, and the events fired by the step from `prev_us` to `now_us`
(section 6.4 of the engine file, with `U_prev = -1` when `prev_us` is `None`).

Errors (`LoadError`) carry the stable codes of `runtime-format.md` section 10 (`format`, `digest`, `reference_range`, ...) and a
JSON pointer. The crate never panics on package input (fuzzing target `erf_load`).

## 3. Behaviour

The crate implements, one to one:

| Function | Specification |
|---|---|
| `load`, `validate` | `runtime-format.md` sections 1, 7.2, 10 |
| `composite_frame` | `engine-interop.md` section 2 (placement and frame geometry, pixel-exact at integer scale) |
| `draw_order` | `engine-interop.md` section 3 (partitions, depth-order fallback) |
| `skinning_matrices`, `skin_positions` | `engine-interop.md` section 4 |
| `solve_chain` | `engine-interop.md` section 5 (analytic two-link, FABRIK for three or more, limits) |
| `sample_clip` | `engine-interop.md` section 6 (time mapping, key search, interpolation, events) |
| `body_inertia` | `engine-interop.md` section 7.2 |
| `convert_*` | `runtime-format.md` section 4.3 |

Pixel composition in `composite_frame` is the over operator of engine-interop.md section 2.6 (ADR-0763) applied to the
frame's texels, placed by section 2.1 of the engine file. A single texture composited on a transparent canvas reproduces its
texel values exactly, and a texel with alpha 0 yields `(0, 0, 0, 0)`; the expected composite of AC-EXP-050.1 is defined this
way. Layered composition uses `LayerRecordDecl.opacity` and `blend` per engine-interop.md section 2.5; the crate implements
`normal` and reports `UnsupportedBlend` for other names so that no substitution happens silently. The worked vector of section
2.6 (AC-EXP-035.3) is a unit test of this crate and of the oracle of section 4.1.

## 4. Conformance suite

### 4.1 Golden corpus

The corpus is generated by the exporter from the 30 scene definitions of section 4.2, stored as profile and source value files
under `conformance/scenes/`, with the exporter version of `compile-pipeline.md` section 3.2. Its packages are stored under `conformance/golden/` with a manifest
`conformance/manifest.json` that lists, for every package, its directory name, `request_hash`, the SHA-256 of every file, and
the expected outputs listed in section 4.3.

The corpus is also recorded in VER's golden manifest (`verification/types.md`, `type:GoldenManifestEntry`), one entry per
package: `key` is the package's golden key (its directory name under `conformance/golden/`), `content_hash` is the package digest
of `compile-pipeline.md` section 6.2, `file_hash` is the BLAKE3 hash of that package's `manifest.json` bytes, and `review` is set
only by an accepted GoldenChange review (`verification/golden-snapshot-subjective.md` section 4). `conformance/manifest.json`
keeps the per-file SHA-256 list, which `GoldenManifestEntry` does not carry.

Expected outputs (composites, traces, sampled values) are computed by an independent oracle written from the formulas of the
engine file, never by the Eidovra renderer. This keeps the conformance decision separate from the application.

### 4.2 Package categories

| Category | Packages | Content |
|---|---|---|
| S (sprites) | GP-01 .. GP-08 | 1 to 4 tags; trimmed and untrimmed frames; layers with opacity and blend; Indexed, Grayscale and RGBA sprites; attachments and slices; one hand-written fixture with frames of zero duration (a defensive case: Eidovra exports none, ruling R6.4) |
| R (rigs) | GP-09 .. GP-14 | 2 to 60 bones; skins with 1 to 4 influences; rigid meshes; corner-uv expansion; sockets; joint limits |
| I (IK) | GP-15 .. GP-18 | two-link chains; three-link to eight-link chains; pole targets; contact points |
| C (clips) | GP-19 .. GP-22 | Step, Linear and Bezier (translation and scale) channels with handles at one third of the interval; all three loop modes; events; sprite-frame clips of all four tag directions with `repeat` 0 and 2; deform tracks; one hand-written sprite clip of an all-zero-duration cycle (defensive, as in category S) |
| P (physics) | GP-23 .. GP-25 | spheres, capsules, boxes, convex hulls, ellipsoids and one heightfield on a static body; trigger colliders of each shape; the two v1 constraint kinds (`Distance`, `Hinge`); kinematic bodies; multi-collider bodies; one unsupported collider of each refused kind and one unsupported constraint of each refused kind (ADR-0770, ADR-0772) |
| N (scenes) | GP-26 .. GP-27 | partitions; object order; terrain grids |
| E (errors) | GP-28 .. GP-30 | negative packages, one defect each (wrong digest, dangling index, non-finite value); each must yield exactly its code |

### 4.3 Expected outputs

For each category the manifest lists the outputs the suite compares:

| Output | Format | Compared by |
|---|---|---|
| Composite of each frame at scales 1, 2, 3 | raw RGBA8 of the framebuffer | exact equality (REQ-EXP-050) |
| Draw order of each scene and layer set | list of indices | exact equality (REQ-EXP-051) |
| Skinned positions at sampled poses | f64 per vertex | absolute `1e-9` m (AC-EXP-052.1) |
| IK tip errors and analytic solutions | f64 | `1e-6` m tip; `1e-9` m analytic (AC-EXP-052.2) |
| Clip samples at generated times | f64 per channel | `1e-9` (AC-EXP-053.1) |
| Event sequences | ordered list | exact (AC-EXP-053.2) |
| Over-operator vectors (section 2.6) | RGBA8 values | exact (AC-EXP-035.3) |
| Inertia tensors | f64 per body | relative `1e-9` (AC-EXP-054.1) |
| Constructed constraints | kind, body pair, anchor, axis | exact (AC-EXP-054.2) |

### 4.4 Atlas traces

The 200 atlas bins of AC-EXP-020.2 are stored as input rectangle lists with their expected placements, in
`conformance/atlas/`. Their digests are listed in `conformance/manifest.json` under `atlas_traces`. The worked check of
`atlas-sheet.md` section 2.9 is the first entry.

### 4.5 pixel editor sheet fixtures

The 20 sprites of AC-EXP-023.1 and their pixel editor outputs (the pixel editor version is recorded in the fixture manifest) are stored
under `conformance/pixel-editor/`. Fixtures are regenerated only by the coordinator; implementation agents do not regenerate them.

## 5. Reference implementation rules

1. The reference crate and the oracle share no code. The oracle is a separate, small implementation of the formulas, using the
   same `f64` operations in the same order as `engine-interop.md` states.
2. Summation order follows the text: slot index ascending for skinning, key order for clips, FABRIK loop order as written.
3. `acos`, `asin`, `atan2`, `sin`, `cos` and `sqrt` use `libm` (for `sqrt`, the correctly rounded IEEE operation).
4. The crate reads only the declared files; it never scans the directory.
5. Native packages (`runtime-format.md` section 9) are not read by this crate. A separate conformance reader, `erf-native-ref`
   (library `erf_native_ref`, package directory `native-ref/`), implements the envelope decoding of `runtime-format.md` section 9
   with the dependencies `blake3` and `postcard` and the DATA encoding rules. It is independent of `erf-reference`, so the engine
   crate keeps its dependency list of section 1 (ADR-0766). It is checked by REQ-EXP-062.
6. ADR-0015. The compile functions, encoders and job steps of this area are Noema definitions, emitted as Rust. The conformance
   suite is their agreement check: the emitted exporter must reproduce the expected outputs of sections 4.1 to 4.5 exactly, and
   the Noema reference machine provides the purity and totality evidence (`compile-pipeline.md` section 1, rule 5). The
   oracle of section 4.1 and the reference crates of this section are deliberately not emitted from Noema: their value is
   independence from the exporter, so they stay hand-written and keep their own dependency lists.

## 6. Requirements

### REQ-EXP-060 — The reference consumer implements the specification

- **Statement:** The reference crate implements every function of section 2 with the behaviour of section 3, and passes the
  full conformance suite on native and wasm32 builds.
- **Priority:** must

#### AC-EXP-060.1 — Suite pass

- **Criterion:** The conformance suite of sections 4.2 to 4.4 passes in 100% of its tests on native x86-64, native aarch64 and
  wasm32, with each test's comparison rule of section 4.3.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [conformance_suite_sections_4_2_to_4_4].
reference := native_build.
expect := [every_test_passes_on_native_x86_64 == true, every_test_passes_on_native_aarch64 == true, every_test_passes_on_wasm32 == true, each_test_uses_its_comparison_rule_of_section_4_3 == true].
```

#### AC-EXP-060.2 — No panic on package input

- **Criterion:** The `erf_load` fuzz target runs for the fixed seed corpus of the suite with zero panics and zero aborts.
- **Verification:** fuzz
- **Class:** exact

```formal
statement := all(B, export.erf_load_seed_corpus_input,
        holds((\+ export.panics(export.erf_load(B))) and (\+ export.aborts(export.erf_load(B))))).
evidence := exhaustive.
```

### REQ-EXP-061 — The golden corpus is reproducible

- **Statement:** The exporter regenerates the golden corpus byte for byte from the fixed scene set and the exporter version, and
  the manifest digests match.
- **Priority:** must

#### AC-EXP-061.1 — Corpus digests

- **Criterion:** Regenerating the corpus twice gives identical digests for every package and every expected output in 100% of
  cases, and the manifest's digests equal the regenerated digests.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [corpus(regenerate_twice)].
forward := [regenerate_corpus].
backward := [regenerate_corpus_again].
expect := [digests_identical_for_every_package_and_expected_output == true, manifest_digests_equal_regenerated == true].
```

### REQ-EXP-062 — The native package conformance reader decodes what the writer encodes

- **Statement:** The native conformance reader `erf-native-ref` decodes every object of a native package under the envelope
  rules of `runtime-format.md` section 9 (BLAKE3 content check, magic, kind, schema gate, postcard body decode, id check), and
  reports every violation with the DATA code of that rule.
- **Priority:** must

#### AC-EXP-062.1 — Native reader agreement

- **Criterion:** For 300 native packages written from generated asset sets, the reader accepts each package and decodes each
  object to a value equal to the encoded value in 100% of objects; for 300 packages with one defect each (one flipped byte in an
  object, a wrong `kind`, a schema above `CURRENT_SCHEMA`, a truncated body, a wrong id), the reader returns exactly the code
  of its rule (`err:validate.decode_failed` for a magic, kind, truncated-body, content-hash or id mismatch, with the rule named in its
  details; `err:validate.schema_too_new` for the schema gate) in 100% of cases.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [native_packages_from_generated_asset_sets(300), packages_with_one_defect_each(300, [flipped_byte_in_object, wrong_kind, schema_above_current_schema, truncated_body, wrong_id])].
forward := [write_native_package].
backward := [native_reader_decode].
expect := [reader_accepts_each_valid_package == true, decoded_object_equals_encoded_value == true, reader_error(flipped_byte_in_object) == Err("validate.decode_failed"), reader_error(wrong_kind) == Err("validate.decode_failed"), reader_error(truncated_body) == Err("validate.decode_failed"), reader_error(wrong_id) == Err("validate.decode_failed"), reader_error(schema_above_current_schema) == Err("validate.schema_too_new"), reader_error_details_name_the_rule == true].
```

## 7. Invariants

The suite treats every INV of `runtime-format.md`, `rig-physics-scene.md` and `compile-pipeline.md` as a checked property on the
golden packages; a failing invariant fails the suite regardless of the output comparison.

## 8. Testing requirements

### TEST-EXP-060 — Reference suite run

- **Verifies:** AC-EXP-060.1, AC-EXP-060.2, AC-EXP-036.1, AC-EXP-055.1
- **Method:** the conformance suite of section 4 on each target; the fuzz target of section 2; the dependency graph of section 1.

### TEST-EXP-061 — Corpus reproducibility

- **Verifies:** AC-EXP-061.1
- **Method:** regenerate the corpus twice in separate processes and compare every digest with the manifest.

### TEST-EXP-062 — Native reader suite

- **Verifies:** AC-EXP-062.1
- **Method:** the round-trip and defect corpora of AC-EXP-062.1, run by the native conformance reader on native and wasm32 builds.

## 9. Platform notes

- The browser conformance run uses the same packages through a `ByteSource` backed by in-memory bytes; no browser API is used by the
  reference crate.
- The reference crate is a library. A command-line runner for conformance is a thin wrapper that the implementation work package
  may add, and it does not change the library behaviour.

## 10. Security notes

- Package input is untrusted. The loader validates paths, digests, lengths and references before using them (section 2).
- The reference crate contains no network code and no code that executes package content.

## 11. Acceptance criteria summary

All ACs of this file are exact. The suite's comparison rules are the tolerances stated in `engine-interop.md`.

## 12. References

- JSON Schema draft 2020-12 (`runtime-schema.md`).
- FABRIK, Aristidou and Lasenby, 2011 (`engine-interop.md` references).
- Engine file sections 1 to 10 and the runtime format file sections 1 to 10 of this directory.
