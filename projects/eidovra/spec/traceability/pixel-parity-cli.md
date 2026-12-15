# pixel editor parity matrix (aggregate, round 4): command-line options

Companion to `pixel-editor-parity.md` (method, status vocabulary, counts) and `pixel-editor-parity-tools.md`. One row per option of the pixel editor CLI page
(https://www.pixel-editor.org/docs/cli/, fetched 2026-12-07), in the order of the page's option groups. The option table with the Eidovra spelling is `editor/pixel-editor/parity/part-d.md` §3.2;
the requirement column names the requirement that states the behaviour. Round 3 listed these options in grouped rows only, and 18 of them (`--dithering-algorithm`, `--dithering-matrix`, `--import-layer`,
`--sheet-width`, `--sheet-height`, `--trim-sprite`, `--trim-by-grid`, `--slice`, `--filename-format`, `--tagname-format`, `--oneframe`, `--frame-tag`, `--split-grid`, `--inner-padding`,
`--border-padding`, `--shape-padding`, `--merge-duplicates`, `--crop`) had no row of their own.

| Option (pixel editor CLI) | REQ-ASE | Status |
|---|---|---|
| `-b, --batch` | REQ-ASE-680, REQ-ASE-681 | specified |
| `-p, --preview` | REQ-ASE-692 | specified |
| `-v, --verbose` | REQ-ASE-680 | specified |
| `--debug` | REQ-ASE-680 | specified-with-difference: the trace log goes to the log directory, not the desktop |
| `--noinapp` | REQ-ASE-988 | specified-with-difference: accepted with no effect, because there is no launcher presence to disable; ADR-1231 |
| `-?, --help` | REQ-ASE-680 | specified |
| `--version` | REQ-ASE-680 | specified |
| `--shell` | REQ-ASE-1016 | specified (`script --shell`; ADR-1244) |
| `--script` | REQ-ASE-1015 | specified (`script --script`; ADR-1244) |
| `--script-param` | REQ-ASE-1015, REQ-ASE-1005 | specified (`script --script-param`; ADR-1244) |
| `--save-as` | REQ-ASE-683 | specified |
| `--palette` | REQ-ASE-684 | specified |
| `--scale` | REQ-ASE-684 | specified |
| `--dithering-algorithm` | REQ-ASE-684 | specified (none, ordered, old) |
| `--dithering-matrix` | REQ-ASE-684 | specified (bayer8x8, bayer4x4, bayer2x2, and extension matrix ids `publisher/name#id`, REQ-ASE-1030, ADR-1241) |
| `--color-mode` | REQ-ASE-684 | specified |
| `--data` | REQ-ASE-667, REQ-ASE-669, REQ-ASE-691 | specified |
| `--format` | REQ-ASE-669 | specified (json-hash default, json-array) |
| `--sheet` | REQ-ASE-667 | specified |
| `--sheet-type` | REQ-ASE-651, REQ-ASE-653, REQ-ASE-682 | specified |
| `--sheet-width` | REQ-ASE-654, REQ-ASE-682 | specified |
| `--sheet-height` | REQ-ASE-654, REQ-ASE-682 | specified |
| `--sheet-columns` | REQ-ASE-654, REQ-ASE-682 | specified (the page gives no description; the meaning is Eidovra's, `part-d.md` §3.2) |
| `--sheet-rows` | REQ-ASE-654, REQ-ASE-682 | specified (the page gives no description; the meaning is Eidovra's, `part-d.md` §3.2) |
| `--sheet-pack` | REQ-ASE-653, REQ-ASE-682 | specified |
| `--split-layers` | REQ-ASE-662 | specified |
| `--split-tags` | REQ-ASE-662 | specified |
| `--split-slices` | REQ-ASE-662 | specified |
| `--split-grid` | REQ-ASE-662 | specified (needs a grid, else err:sprite.export_grid_missing) |
| `--layer, --import-layer` | REQ-ASE-689 | specified (group path head/hat) |
| `--all-layers` | REQ-ASE-689 | specified |
| `--ignore-layer` | REQ-ASE-689 | specified |
| `--tag, --frame-tag` | REQ-ASE-688 | specified |
| `--frame-range` | REQ-ASE-688 | specified |
| `--ignore-empty` | REQ-ASE-661 | specified |
| `--merge-duplicates` | REQ-ASE-656, REQ-ASE-657 | specified |
| `--border-padding` | REQ-ASE-659 | specified |
| `--shape-padding` | REQ-ASE-659 | specified |
| `--inner-padding` | REQ-ASE-659 | specified |
| `--trim` | REQ-ASE-655 | specified (per frame) |
| `--trim-sprite` | REQ-ASE-655 | specified (whole sprite, the union of the per-frame boxes) |
| `--trim-by-grid` | REQ-ASE-660 | specified |
| `--extrude` | REQ-ASE-658 | specified |
| `--crop` | REQ-ASE-820 | specified (new requirement, `parity-gaps/sequence-cli.md` §5) |
| `--slice` | REQ-ASE-820 | specified (new requirement; crop to the first Rect key of the slice) |
| `--filename-format` | REQ-ASE-690, REQ-ASE-666, REQ-ASE-672 | specified |
| `--tagname-format` | REQ-ASE-690, REQ-ASE-670 | specified (the page gives no detail; the token grammar of the filename format is the decision, `part-d.md` §3.2) |
| `--list-layers` | REQ-ASE-685 | specified |
| `--list-layer-hierarchy` | REQ-ASE-685 | specified |
| `--list-tags` | REQ-ASE-685 | specified |
| `--list-slices` | REQ-ASE-685 | specified |
| `--oneframe` | REQ-ASE-688, REQ-ASE-819 | specified (an image sequence is loaded as one frame with this option) |
| `--export-tileset` | REQ-ASE-680 | specified-with-difference: referenced to the tileset part (`part-d.md` §3.2) |

Options not on the page, and named in `part-d.md` §3.2.1, are refused with exit 2 (REQ-ASE-686). Eidovra additions `--json`, `--continue` and `--dry-run` have their row in section 7 of `pixel-editor-parity-tools.md`.
