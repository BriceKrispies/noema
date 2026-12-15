# Golden images

Golden images are the stored canonical output of the reference scenes (`reference-scenes.md`). They
are byte-exact: a golden test passes only when the freshly rendered bytes equal the stored bytes. The
goldens are produced by the canonical renderer from the scene tables, never traced from external art
(ADR-0014, ADR-0421).

## Reference scene data

### type:RefSceneId

- **Owner:** ART

```rust
pub struct RefSceneId(pub SmolStr);   // one of: meadow-edge, creature-grove, small-character-depth
```

### type:RefView

- **Owner:** ART

```rust
pub struct RefView {
    pub name: SmolStr,            // unique within the scene; matches [a-z][a-z0-9-]{0,31}
    pub target_m: [f64; 3],       // world point at the centre of the canvas
}
```

A view has no zoom. Every golden and every buffer of the reference scenes is at zoom 1, because the
canonical renderer's per-pixel output does not depend on zoom (ADR-0414, ADR-0421). Zoomed presentation
is export scaling of a zoom-1 golden, which is not a golden (AC-ART-023.4).

### type:RefScene

- **Owner:** ART

```rust
pub struct RefScene {
    pub id: RefSceneId,
    pub canvas: (u32, u32),       // output pixels at zoom 1; both even
    pub views: Vec<RefView>,      // 1 ..= 8 views
}
```

The objects of each scene are in `reference-scenes.md`. The scene is built in memory as an ENV `Scene`
value by the test harness; ENV owns the `Scene` type and its placement rules. The command
`cmd:artdir.golden_regenerate` does not read that value: the version 1 set below is a constant table of the ART crate,
which holds the canvas and the view names that the command checks, and the bytes come from the stored `ShadeBuffer` of
the view's render (DEF-ART-R7-240).

The version 1 set is:

| Scene | Canvas | Views (names and targets) |
|---|---|---|
| `meadow-edge` | 320 by 240 | `main` `(0, 1.0, 0)`; `close` `(-3, 0.8, 2)` |
| `creature-grove` | 160 by 160 | `main` `(0, 0.6, 0)` |
| `small-character-depth` | 256 by 192 | `main` `(0, 1.2, 0)` |

Four golden views exist in version 1.

## Golden file format

A golden image is the canonical byte encoding of one view's `ShadeBuffer` output indices and
palette. All integers are little-endian.

```text
offset  size        field
0       8           magic "EDGOLD01"
8       4  u32      width                     // canvas width at zoom 1
12      4  u32      height                    // canvas height at zoom 1
16      2  u16      palette_len               // 1 ..= 256
18      4*palette_len  RGBA8 entries          // alpha byte is 255 for every entry
...     2*width*height u16 pixel records      // row-major; 0xFFFF = uncovered, else palette index
```

The file is written only through EXP's canonical write path, row by row. `golden_encode(buf: &ShadeBuffer,
palette: &Palette) -> Result<Vec<u8>, ArtDirError>` is the pure encoder of this format and the only encoder of goldens. It
returns `BufferMismatch` when the buffer's sides differ from the canvas of the scene. Its digest is
`ContentHash = BLAKE3(bytes)` (DATA's `ContentHash`). A golden is valid only when its header matches
the scene's canvas (INV-ART-009). The length of a golden is `18 + 4 * palette_len + 2 * width * height`
bytes (AC-ART-023.1).

### Manifest entry (VER)

The manifest entry of a golden is VER's `type:GoldenManifestEntry` (`verification/types.md`), with its
`type:GoldenKey` (scene, view and width). ART defines no manifest type of its own (ADR-0427). The golden of
a reference view is keyed by `GoldenKey { scene: <RefSceneId>, view: <view name>, width: <canvas width> }`,
and its file is the one VER's `file_hash` names. The width of a reference canvas is fixed by
`reference-scenes.md`, so the key is one-to-one with the `(scene, view)` pairs of the table above.

### type:GoldenRevision

- **Owner:** ART

```rust
pub struct GoldenRevision {
    pub key: GoldenKey,                         // VER type; the golden this revision belongs to
    pub previous_digest: Option<ContentHash>,   // None for the first golden
    pub new_digest: ContentHash,
    pub art_direction_hash: ContentHash,        // the art direction the new golden was rendered with
    pub reason: SmolStr,                        // 1 ..= 500 characters, non-empty after trimming
    pub actor: ActorId,                         // ARCH; the actor of the command
    pub issued_at: Timestamp,                   // DATA; metadata only (contracts section 8)
}
```

The revision history of every golden is an ordered list of `GoldenRevision` values in the project's
`golden/` directory, ordered by `key`. Its serialized form is the canonical encoding of the list. Every
previous digest stays in the list, so an earlier image is never lost even though undo does not restore it
(`propagation.md`). The manifest entry of VER carries the current digest; the history is ART's.

### type:GoldenStatus

- **Owner:** ART

```rust
pub struct GoldenStatus {
    pub key: GoldenKey,                         // VER type
    pub golden_digest: ContentHash,             // GoldenManifestEntry::digest of the key
    pub render_digest: Option<ContentHash>,     // BLAKE3 of the stored canonical render in golden format; None when not stored
    pub state: GoldenMatchState,
}

pub enum GoldenMatchState {
    Match,       // render_digest is Some and equals golden_digest
    Differs,     // render_digest is Some and differs from golden_digest
    NotRendered, // render_digest is None
}
```

`GoldenStatus` is the row of `qry:artdir.golden_status` (`commands-artdir.md`). It is derived on each read and never stored.

## Comparison rule

A golden test compares the freshly rendered canonical bytes with the stored file, byte for byte.
Equality is the only pass condition; there is no tolerance. The rendering is the canonical
renderer's, so the comparison is exact on native and wasm32 (contracts section 10 point 1).

On failure, the test reports: the first differing record `(x, y)` in row-major order, its expected and
actual record, and the BLAKE3 digest of both files. The test does not overwrite the golden.

## Golden testing protocol

1. Build the reference project of `reference-scenes.md` (setup list) and the ENV `Scene` of the scene.
2. For each view, build the `RenderRequest` at zoom 1 with the target of the view and the effective art
   direction of document `REF` of the setup, which is the project value of `P` (no override). The request
   carries that value's `art_direction_hash`, and the check of step 3 uses the scope `Project` of `P`.
3. Issue `cmd:artdir.check_render` for the render hash of step 2 and run the jobs it returns to completion: the
   first issue returns the `CanonicalRender` job that produces and stores the `ShadeBuffer` (REN), the second
   returns the `ArtConstraintCheck` job that stores the one `ConstraintReport` under that hash
   (`commands-artdir.md`, two steps). Then read `qry:artdir.report` for the hash. The check must complete with a
   stored report, and that report must hold no failing constraint. A failing constraint is a test failure even
   if the golden matches, because the golden would then enshrine a violation. The `ArtConstraintCheck` job
   runs the pure `check_constraints` function (`constraints-metrics.md`); the test drives the command and reads
   the stored report, and does not call that function itself.
4. Encode the output as the golden format and compare with the stored file (comparison rule).
5. Store the `ConstraintReport` read in step 3 as the test's output artefact.

## Regeneration procedure

Goldens change only through `cmd:artdir.golden_regenerate` (`commands-artdir.md`). The procedure is:

1. The author changes the art direction or a scene table and runs the test; the golden test fails and
   prints the location of the first difference.
2. The author confirms that the new output is intended by inspecting the views in the golden viewer
   and the constraint report, and records the reason.
3. The author issues `cmd:artdir.golden_regenerate` for the scene, the view, a non-empty reason and the `render_hash`
   of the view's render (protocol step 2). The command runs in two steps: the first returns the `CanonicalRender` job
   when the buffer is not stored; the second, issued after that job has completed, writes the golden.
4. The second step of the command (`commands-artdir.md`) encodes the stored buffer with `golden_encode`, and its
   transition writes the new bytes through `Effect::Store` and appends a `GoldenRevision` with the
   previous and new digests. When the new digest equals the stored digest, nothing is written and no
   revision is appended (AC-ART-024.2).
5. The manifest and file are committed together; the history keeps every previous digest.

Regeneration of goldens is never performed by the test runner itself, and no test writes goldens.

## Reference scene and golden rules

- The golden set is the table of this file plus the scenario goldens registered in `verification/golden-snapshot-subjective.md` section 1.1 (image goldens of scenario scenes and value goldens under `goldens/values/`, for SCN-01 and SCN-05). A golden of ART's table exists for every `(scene, view)` pair of the table in this file; ART's table holds the reference scenes of `reference-scenes.md` only, and ART owns no scenario golden.
- A scene change that alters the canvas size or the view list is a scene change, not a golden change; it
  requires a new scene id (ids are never reused).
- The goldens are rendered at the preset (`preset.md`) unless a test names another art direction
  explicitly; those tests are listed in `testing.md`.

## State transitions

Goldens are files plus a manifest; the transition of `cmd:artdir.golden_regenerate` appends a
revision and replaces one entry's `digest` and file. No other transition exists.

## Invariants

- `INV-ART-009`: every golden's width and height equal its scene canvas, and its palette length is in
  1 ..= 256.
- `INV-ART-010`: every manifest digest equals the BLAKE3 digest of the stored file.

## Error behaviour

| Condition | Result |
|---|---|
| Golden missing for a scene view | test fails with the missing path |
| Header mismatch | test fails before comparison |
| Reason empty after trimming, or longer than 500 characters | `err:artdir.golden_reason_missing` |
| Digest mismatch between manifest and file | test fails; the file is not used |

## Edge cases

- A view whose render has zero covered pixels produces a golden with all records `0xFFFF`; it is
  valid.
- A palette with 256 entries encodes `palette_len = 256`; the index values stay below 256 and so
  never equal `0xFFFF`.
- A regeneration with an identical digest returns success with no write and no revision (AC-ART-024.2).

## Resource constraints

- Golden size: `18 + 4 * palette_len + 2 * width * height` bytes. The largest golden is `meadow-edge`
  `main` and `close` at 320 by 240 pixels with a 50-entry palette: `18 + 200 + 2 * 76800 = 153818` bytes.
- Views per scene: at most 8. Scenes: 3 in version 1.

## Platform considerations

Golden bytes are identical on native and wasm32, which is what makes the exact comparison valid. The
test runner for wasm32 reads the same files through the platform's file access (`platforms/`). The
largest golden is 153818 bytes, and the largest reference buffer is 76800 pixels, so the wasm32 test
holds one buffer and one golden at a time.

## Security considerations

Golden files are data; the loader rejects any header that does not match the magic and any length
field that exceeds the file size.

## Interaction behaviour

The golden viewer in the UI shows the stored golden and the fresh render side by side with the first
differing pixel highlighted. It does not write goldens.

## Testing requirements

`TEST-ART-019` (reference scenes pass constraints at the preset), `TEST-ART-020` (golden format
round trip), `TEST-ART-021` (exact comparison and difference reporting), `TEST-ART-022` (regeneration
command appends revision), `TEST-ART-035` (exact comparison on wasm32). See `testing.md`.

## Acceptance criteria

See `requirements-constraints.md`, `REQ-ART-023` and `REQ-ART-024`.

## References

- Contracts section 8 (timestamps as metadata), section 10 (determinism), section 13 (canonical output authority).
- ADR-0004 (canonical renderer authoritative for golden images), ADR-0014 (reference scenes replace reference images), ADR-0414 (integer zoom for canonical output), ADR-0421 (fixed reference scenes, zoom 1): `spec/decisions/`.
