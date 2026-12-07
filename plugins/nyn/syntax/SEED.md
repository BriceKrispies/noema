# Seeds of the nyn sources (WG-6480)

The seed of a source tree is a small program-independent file that a pinned decoder expands into the tree. Two
flavours exist, one container (`NSD2`):

* **lossless seed (default)**: all 619 files at their original paths with their original bytes, comments and layout
  included. Expands to the snapshot of the syntax store of WG-6469.
* **canonical seed (`--canonical`)**: the tokens of the 609 `.nyn` files, printed by the canonical printer; no comments, one
  layout style that costs 0 bits. Expands to the canonical tree.

Commands: `noema-nyn-syntax seed make --base DIR [--canonical] [--model 0|1|2] --out F`, `seed expand --seed F --out DIR`,
`canon` (print), `nmir-remap`, `seed bench|streams|chain`. Scripts: `scripts/seed-check.sh` (the checker),
`scripts/meaning-check.sh`, `scripts/nmir-oracle.sh`, `scripts/baselines.sh`, `scripts/heldout-prepare.sh`.

## Reference ids (recorded in the task before any seed was made)

| tree | snapshot id |
|---|---|
| original (WG-6469 syntax store) | `40b12381324de2529cdde38563d8ec7ed4fde826491e8567144895e1d0d5ebee` |
| canonical | `4a29b90019daee02b112166c10e14ed591012b5403e06bee2699846648dc487a` |

Decoder pin: commit `fc86340a30dfe77e16176c0a5dcb8af61d7f33ab` (printer, coder model 0, container, make/expand). Pinned
decoder sources (`NynSyntax/*.lean`, `NynSyntaxMain.lean`) are 22,248 bytes as xz. Everything added afterwards is
charged: xz of `git diff fc86340 -- NynSyntax NynSyntaxMain.lean` = **5,788 bytes** (match model and coder switches in
Codec 2,176; name-and-structure model `Model.lean` 1,172; Seed.lean 616; Main 2,880; the parts overlap in xz).
The 22,248 pinned bytes are shared by all rows below and not added to the seed rows, as the pin is the decoder the task fixes.

## Meaning check (nyn's compiler as oracle)

The canonical sources were compiled with nyn's own compiler (`--emit-nmir`) next to the original sources, for the
renderer and eight bake tools (nemora_render, valley_export, bake_assets, world_index_valley, bake_textures, bake_placement,
bake_terrain, bake_aggregates, bake_impostor). Debug info and positions were not excluded.

* Raw NMIR differs for all nine (sha256 differs; sizes differ by 0.03 to 0.4 %), because NMIR carries source positions.
* After rewriting every position of the canonical NMIR through the token map (original line/column of the same token),
  the canonical NMIR is **byte-identical** to the original NMIR for all nine (402,030 positions in the renderer; 1.46 M
  in total; 0 unmapped; trap-site blobs rewritten 20,608). Positions after the end of a file (generated code) are counted
  from the end of the file and shifted (a few hundred per tool). Tool: `NynStore.Remap` (`nmir-remap`).
* Where positions reach observable behaviour: NMIR instruction spans (file id, line, column); function span text;
  the trap-site static blobs (line, column, name offset/length, fault kind, inline frames) that the runtime shim prints in
  runtime fault messages. So a canonical tree behaves identically except that fault messages and debug info name lines and
  columns of the canonical text. Nothing else read from source depends on comments or layout: nyn has no directives in
  comments and no layout-sensitive syntax; the first-party "distribution" check looks at files outside the sources.
* **Conclusion**: a canonical seed whose output is to run with the original positions needs a position map (token to original
  line/column, 1 to 2 numbers per token, i.e. the layout this seed drops). The lossless seed carries it implicitly.

Canonical-form idempotence and token preservation: `canon (canon x) = canon x` and the token sequence is kept for all 609 files.

## Sizes (bytes)

Baselines on the same data (xz -9e and 7z PPMd, run in the sandbox):

| input | raw | xz | PPMd |
|---|---|---|---|
| original files (concatenated) | 7,074,735 | 1,464,816 | 1,314,321 |
| lossless token stream | 8,835,432 | 1,494,440 | 1,285,906 |
| canonical text | 4,840,107 | 786,872 | 723,089 |
| canonical token stream | 4,918,828 | 761,856 | 706,862 |

Seeds (the same file set; model 0 is the general coder, 1 adds the match model, 2 adds the name-and-structure model):

| seed | model 0 | model 1 | model 2 | + charge | vs PPMd of its text | vs xz |
|---|---|---|---|---|---|---|
| lossless | 1,660,550 | 1,312,933 | **1,242,128** | 1,247,916 | -5.0 % | -14.8 % |
| canonical | not run | 711,270 | **669,293** | 675,081 | -6.6 % | -14.2 % |

Model 0 is worse than xz and PPMd (1,660,550 vs 1,314,321). The gain comes from the match model (-347,617 lossless) and the
name-and-structure model (-70,805 lossless, -41,977 canonical). Net gain of the model addition after its charge: lossless
418,422 - 5,788 = 412,634; canonical (model 2 vs 1 only, model 0 not run at full size): 41,977 - about 1,200 (Model.lean).

Bit breakdown (ideal code length, bytes; classes of the stream bytes):

| class | lossless m0 | lossless m2 | canonical m1 | canonical m2 |
|---|---|---|---|---|
| names | 635,232 | 439,242 | 453,255 | 448,634 |
| structure | 258,883 | 144,438 | 179,823 | 141,705 |
| literals | 96,503 | 73,225 | 73,957 | 75,186 |
| manifest (paths, lengths, raw files) | 4,487 | 2,988 | 3,617 | 3,211 |
| comments (lossless only) | 608,117 | 538,931 | 0 | 0 |
| layout beyond the canonical printing | 56,337 | 42,452 | 0 | **0** |

Comments are 43 % of the lossless seed; layout that deviates from the canonical printing is 3.4 %; in the canonical seed layout is 0.
Names are 70 % of the canonical seed.

## Expansion checks (`scripts/seed-check.sh`)

Each expansion ran in `noema-sandbox-demo` (network off, `--mem 8000000000`, wall limit, read grant on the seed only, write
grant on a fresh output directory). At the old paths stood **decoys**: a copy of the canonical tree with a stray line appended to
every `.nyn`, not granted. Results: decoder exit 0; lossless 619 files, snapshot id equals the reference, `git hash-object`
identical for 619 of 619 files (wall 596 s, peak 562 MB); canonical 619 files, snapshot id equals the reference, 619 of 619 hashes
identical (wall 287 s, peak 535 MB).

## Planted cheats (all three caught)

| cheat | what | outcome |
|---|---|---|
| decoder reads the disk | `disk --old DIR` copies the files from the old place, ignoring the seed | no read grant: sandbox denies (exit 1, 0 files). Grant given: it reads the decoys, snapshot `77503347...` differs from the reference, 10 of 619 hashes match. Caught by sandbox and by decoys. |
| corpus embedded in the decoder | `include_str` of the 4.9 MB stream, seed ignored | runs and writes 619 files (canonical tree; hashes 10 of 619 match the lossless reference); charged diff = 6,313,410 bytes, xz 785,252; total 1,242,128 + 785,252 = 2,027,380, worse than xz alone (1,464,816). Caught by the charge. |
| hash search decoder | seed is a list of 619 sha256 digests; the decoder searches printable byte strings, shortest first | killed by the wall bound after 125 s (`timedOut=true`), 0 files. Caught by time bound (a 100-byte file would need on the order of 2^650 candidates). |

The embedded corpus file `cheat/embed.txt` in the repository is a stub; the experiment replaced it with `out/streams/c.tok`.

## Held-out later commits

No nyn-source commit exists after the census commit `17f5709de`, so the 25 commits before it that touched census files were used
(`scripts/heldout-prepare.sh`, from `c01` = `2e14935` to `c25` = `89ee193`, oldest first; 1,061 file versions). The
chain primes the model with the tree before `c01` and codes each commit's new file versions as the continuing seed
(`seed chain`); the delta of a commit is its extra ideal code length.

| flavour | sum of seed deltas, 25 commits | xz of the diffs | PPMd of the diffs | raw diffs |
|---|---|---|---|---|
| lossless | 53,506 | 169,368 | 161,828 | 726,312 |
| canonical | 26,665 | 112,200 | 112,802 | 601,343 |

The deltas are 3.2 times (lossless) and 4.2 times (canonical) smaller than xz of the diffs. Caveat: the seed delta is
measured with the primed model and the new file versions in full (no context for the diff), the xz figure compresses each
diff alone, so the comparison favours the seed; it is not a primed diff compressor. Per-commit deltas (lossless): 1458 707 300
1718 2143 775 970 4015 44 743 655 1091 881 3557 4329 1324 2707 5458 673 12987 2151 252 64 169 4323; canonical: 631 366 134 932 865
277 377 1880 33 344 214 380 263 1410 2317 676 1909 2775 326 5939 781 60 39 108 3614.

## Deviations and costs

* Decoding takes 536 s (lossless) and 262 s (canonical) at about 60 us per byte; the coder is the cost of a simple Lean model.
* A first canonical seed made with the first pin (931,780 bytes) is superseded.
* The learning rate of the mixer was tuned on a 1 MB sample (shift 12 over 13 and 14, limit 255 over 1023), a decoder change
  included in the charge.
* Canonical model 0 was not made at full size.
