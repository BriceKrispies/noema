# Cut-over census: references to the nyn checkouts (WG-6471)

Scope: every tracked file on `master` (commit 255f0d3) and in the cut-over worktree. A line counts when it names one of
three checkouts, with either slash spelling: `rho` (the nyn codebase, the checkout of the rho repository), `nc` (the
consolidation workspace `nyn-consolidate`, with the golden-1 build and data) and `t3` (the reference bake workspace
`target3-r4`). Doubled backslashes (Lean and JSON literals) are read as single ones. The audit rule (`noemaaudit`,
`cutover-reference`) refuses new `rho` and `nc` lines; `t3` lines are not audited, they are records of the reference
bake and are listed here only.

## Numbers

| | lines naming a checkout | files | `rho` + `nc` lines (audited) | files (audited) |
|---|---|---|---|---|
| master (255f0d3) | 94 | 34 | 80 | 31 |
| cut-over worktree | 88 | 33 | 73 | 30 |

The files column counts the tracked files that name a checkout (of 1735 tracked on master, 1736 in the worktree).

The audited count after the change still holds 73 lines in 30 files. Each one is on the allowlist
(`manifest/cutover-allowlist.tsv`), with the task that retires it. The allowlist holds nothing else.

## Inputs brought under Noema

Copied out of the checkouts (read only), hashed in `plugins/nyn/CUTOVER-INPUTS.tsv`. Their data lives in the git-ignored
`out/inputs` of the Noema checkout; `plugins/nyn/scripts/cutover-inputs.sh --check out/inputs` verifies them, and checks the
golden-1 frames against the manifest's own `## png` section.

| input | was | now | record |
|---|---|---|---|
| golden camera file `golden.ncam` (33 poses) | `nc/golden1/scenes/` | `out/inputs/golden1/scenes/golden.ncam` | `ncam` |
| scene `golden1.scene` | `nc/golden1/scenes/` | `out/inputs/golden1/scenes/golden1.scene` | `scene` |
| scene key names `golden.names` | `nc/golden1/scenes/` | `out/inputs/golden1/scenes/golden.names` | `names` |
| golden-1 manifest | `nc/golden1/manifest.txt` | `out/inputs/golden1/manifest.txt` | `manifest` |
| golden-1 frames, 33 PNGs and `answer.txt` | `nc/golden1/render/g1/` | `out/inputs/golden1/render/g1/` (PNGs) | `png` rows, checked against the manifest |
| reference image `valley-target.png` | `rho/docs/visual/reference/` | `out/inputs/reference/valley-target.png` | `reference` |
| contact-sheet tool `contact_sheet.py` | `rho/tools/nemora_render/` | `plugins/nyn/tools/contact_sheet.py` (tracked) | `tool` |
| Poly Haven texture sources, 21 files | `C:/dev/nemora/assets/source/polyhaven_textures` | `out/inputs/polyhaven_textures` | checked against the `texture` rows of `plugins/nyn/BAKE-INPUTS.tsv` (21 of 21 equal) |

Not copied, and why:

- The golden-1 host trace `nc/golden1/trace/` (5.4 GB, 760,868 command lists): the replay input of `NynReplay.lean` and the
  `devsmoke`/`devtel`/`devtime`/`devcalls` scripts. It is too large for the Noema data area as a copy; it stays where it is
  until the replay is retired with the compiler (WG-6443).
- The golden-1 executable and SPIR-V (`nc/stack2/build/`): nyn-built, the subject of the baseline run. They are the
  compiler's product (WG-6443), so they are not copied to be re-run.
- `nc/golden1/serve/`, `nc/golden1/gpu_turn.*`, `nc/golden1/replay-same.txt`, `nc/golden1/g1-vs-stack2-on1.md`: run logs and
  notes of the golden-1 capture. They are records; no default reads them.
- `out/look-r1/poses-b.jsonl`: not tracked (out/ is git-ignored) and read by no tracked default. The look-round notes
  name `poses-big.jsonl`, which is also not tracked. Nothing to repoint in git.
- The world `world_imp`: not copied. The render default is `out/world-final/world_imp`, the Noema bake's output (BAKE.md
  section 14). Until the coordinator runs that bake, the default has no directory behind it.

## Each reference

Kinds: `input` (a file the render or bake reads), `golden` (a golden manifest, frame or trace), `reference image`, `oracle`
(a nyn source or executor the agreement runs compare against), `NMIR` (an exported program, the compiler's product),
`default` (a script or tool default), `record` (a document or comment naming a past run).

`before` and `after` count lines per checkout (`rho`, `nc` = nyn-consolidate, `t3` = target3-r4).

| file | before | after | kind | uses | disposition |
|---|---|---|---|---|---|
| `NoemaAuditFixture/cutover-reference.txt` | - | rho 1 | record | negative fixture line for the cut-over rule | allowlisted: the refusal it must produce |
| `NoemaShell/Audit.lean` | - | rho 3 | default | the cut-over rule itself: the two checkout prefixes it refuses (doc comment and rule) | allowlisted: the rule definition, kept for as long as the rule exists |
| `docs/design/p8-runtime-port.md` | rho 3 | rho 3 | oracle | the rho executor sources (`executors/effect/`) the P8 runtime port is checked against | allowlisted, blocked by WG-6443 (compiler) |
| `docs/design/spirv-emitter.md` | nc 3 | nc 3 | golden | golden-1 build identity: the consolidation build summary and build script (executable, SPIR-V) | allowlisted, blocked by WG-6443 (compiler) |
| `docs/plugins.md` | nc 7 | nc 3 | golden | golden-1 executable and SPIR-V (three lines); the inputs and world of the same section were repointed to Noema | allowlisted, blocked by WG-6443 (compiler) |
| `docs/proposals/nyn-port-a.md` | rho 2, nc 2, t3 2 | rho 2, nc 2, t3 2 | record | proposal record: rho main commit, golden-1 manifest, consolidation workspace | allowlisted, blocked by WG-6443 (compiler) (rewritten with the compiler) |
| `docs/proposals/nyn-port-b.md` | rho 3, nc 2 | rho 3, nc 2 | record | proposal record: golden-1 data and consolidation workspace | allowlisted, blocked by WG-6443 (compiler) (rewritten with the compiler) |
| `docs/proposals/nyn-port-c.md` | rho 2, nc 3, t3 2 | rho 2, nc 3, t3 2 | record | proposal record: golden-1 build for the byte rungs, consolidation workspace | allowlisted, blocked by WG-6443 (compiler) (rewritten with the compiler) |
| `plugins/nyn/BAKE.md` | t3 2 | t3 4 | record | reference bake records: the bake log and texture path of the reference world (section 4, 8, 13) | not audited (t3); section 14 is the Noema world |
| `plugins/nyn/CEmitProbe.lean` | rho 1 | rho 1 | NMIR | NMIR of nemora_render exported from an rho worktree (compiler output) | allowlisted, blocked by WG-6443 (compiler) |
| `plugins/nyn/FxAgree.lean` | rho 2 | rho 2 | oracle | rho executor and runtime directories of the effects agreement (the reference) | allowlisted, blocked by WG-6443 (compiler) |
| `plugins/nyn/FxDevEmit.lean` | rho 2 | rho 2 | oracle | rho executor and runtime directories (the reference) | allowlisted, blocked by WG-6443 (compiler) |
| `plugins/nyn/NynBuild.lean` | rho 1, nc 2 | rho 1, nc 2 | NMIR | NMIR of nemora_render from an rho worktree, and the nyn-consolidate runtime and effects objects of the NMIR route | allowlisted, blocked by WG-6443 (compiler) |
| `plugins/nyn/NynPlugin/Bench.lean` | rho 1 | rho 1 | NMIR | NMIR of an rho worktree output used by the bench | allowlisted, blocked by WG-6443 (compiler) |
| `plugins/nyn/NynPlugin/Lower.lean` | rho 1 | rho 1 | record | comment: the rho worktree pin of the lowering | allowlisted, blocked by WG-6443 (compiler) |
| `plugins/nyn/NynPlugin/Render.lean` | rho 1 | - | default | render.sheet default script (was the rho contact-sheet tool) | fixed: plugins/nyn/tools/contact_sheet.py, a tracked copy |
| `plugins/nyn/NynReplay.lean` | nc 1 | nc 1 | golden | golden-1 host trace default (5.4 GB, not copied) | allowlisted, blocked by WG-6443 (compiler) |
| `plugins/nyn/examples/render/golden1.env.json` | nc 1, t3 1 | - | golden | golden-1 environment record: the world (now out/world-final) and a note on the inputs | fixed: no line names a checkout |
| `plugins/nyn/examples/render/look-r1/NOTES.md` | rho 6, nc 2 | rho 5 | record | look-round notes: citations of rho sources (kernels, engine, tools) and the reference image of the round | allowlisted, blocked by WG-6443 (compiler) for the rho citations; the inputs are repointed |
| `plugins/nyn/examples/render/look-r1/ROUND2.md` | rho 6, t3 3 | rho 6, t3 3 | record | round-2 notes: citations of rho kernel and bake sources; t3 round records | allowlisted, blocked by WG-6443 (compiler) for the rho citations (t3 not audited) |
| `plugins/nyn/examples/render/look-r1/look-r1.scene` | t3 2 | t3 2 | record | scene header: the round records of the reference world | not audited (t3); world repointed to out/world-final |
| `plugins/nyn/examples/render/look-r1/look-r1b.scene` | t3 2 | t3 2 | record | scene header: the round records of the reference world | not audited (t3); world repointed to out/world-final |
| `plugins/nyn/examples/render/look-r1/render-request.json` | nc 1 | - | input | render request: world and camera file (both repointed to Noema); the executable is a Noema build | fixed: no line names a checkout |
| `plugins/nyn/examples/rpc/render-golden.jsonl` | nc 3 | nc 2 | golden | RPC example: executable and SPIR-V of golden-1 (lines 1, 2); world, camera, scene and manifest repointed to Noema | allowlisted, blocked by WG-6443 (compiler) for the executable and SPIR-V |
| `plugins/rust/syntax/FORMAT.md` | rho 3 | rho 3 | input | rust-syntax export: `--base` names the rho codebase as the ingestion source | allowlisted, blocked by WG-6443 (compiler) |
| `scripts/devcalls.sh` | nc 2 | nc 2 | golden | golden-1 trace default and the nyn-consolidate SPIR-V grant | allowlisted, blocked by WG-6443 (compiler) |
| `scripts/devfakevk.py` | rho 1 | rho 1 | oracle | glob of the rho executor sources | allowlisted, blocked by WG-6443 (compiler) |
| `scripts/devmin.sh` | nc 1 | nc 1 | golden | the nyn-consolidate SPIR-V grant | allowlisted, blocked by WG-6443 (compiler) |
| `scripts/devnynsmoke.py` | rho 2 | rho 2 | oracle | rho executor and runtime sources (the reference effect executor) | allowlisted, blocked by WG-6443 (compiler) |
| `scripts/devsmoke.sh` | nc 2 | nc 2 | golden | golden-1 trace default and the SPIR-V grant | allowlisted, blocked by WG-6443 (compiler) |
| `scripts/devtel.sh` | nc 2 | nc 2 | golden | golden-1 trace default and the SPIR-V grant | allowlisted, blocked by WG-6443 (compiler) |
| `scripts/devtime.sh` | nc 2 | nc 2 | golden | golden-1 trace default and the SPIR-V grant | allowlisted, blocked by WG-6443 (compiler) |
| `scripts/fxagree.sh` | rho 1 | rho 1 | oracle | comment: the rho executor the agreement run compares against | allowlisted, blocked by WG-6443 (compiler) |
| `scripts/fxdev.sh` | rho 2 | rho 2 | oracle | NYN_DIR default: the rho executor (reference) | allowlisted, blocked by WG-6443 (compiler) |
| `scripts/gpuagree.sh` | rho 2 | rho 2 | oracle | NYN_DIR default: the rho executor (reference) | allowlisted, blocked by WG-6443 (compiler) |
| `scripts/gxagree.py` | rho 2 | rho 2 | oracle | NYN default: the rho executor (reference) | allowlisted, blocked by WG-6443 (compiler) |

## Disposition, in short

- Fixed in WG-6471 (zero lines now): the render defaults and examples that read an input (`golden1.env.json`,
  `render-request.json`, the `rpc` example's world, camera, scene and manifest), the look-round scene headers' world, the
  contact-sheet default in `NynPlugin/Render.lean`. Their inputs are the Noema copies above.
- Still named, allowlisted with blocking task WG-6443 (the compiler, which builds the NMIR, the executables and the
  oracles from the store): the executable, SPIR-V, NMIR and trace references; the oracle directories of the agreement
  scripts and Lean drivers; the rust-syntax export base; the proposals and design notes that record how the port was decided.
- Not audited (`t3`): the reference bake records (`plugins/nyn/BAKE.md`, the look-round notes and scene headers). They name the
  round the reference world came from; the rule is about `rho` and `nc` only.
- Added by this change: `NoemaShell/Audit.lean` names the two checkouts in the rule that refuses them (allowlisted),
  and `NoemaAuditFixture/cutover-reference.txt` is the negative fixture the audit must refuse (allowlisted, one line).
