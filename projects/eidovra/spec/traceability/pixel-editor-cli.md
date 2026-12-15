# Classic-editing parity matrix (aggregate, round 4): command-line options

Companion to `pixel-editor.md` (method, status vocabulary, counts) and `pixel-editor-tools.md`. One row per option of the reference command-line page
(reference editor command-line documentation, no address kept, fetched 2026-12-07), in the order of the page's option groups. The option table with the Eidovra spelling is `editor/pixel/classic/part-d.md` §3.2;
the requirement column names the requirement that states the behaviour. Round 3 listed these options in grouped rows only, and 18 of them (`--dithering-algorithm`, `--dithering-matrix`, `--import-layer`,
`--sheet-width`, `--sheet-height`, `--trim-sprite`, `--trim-by-grid`, `--slice`, `--filename-format`, `--tagname-format`, `--oneframe`, `--frame-tag`, `--split-grid`, `--inner-padding`,
`--border-padding`, `--shape-padding`, `--merge-duplicates`, `--crop`) had no row of their own.

| Option (reference CLI) | REQ-PXL | Status |
|---|---|---|
| `-b, --batch` | REQ-PXL-680, REQ-PXL-681 | specified |
| `-p, --preview` | REQ-PXL-692 | specified |
| `-v, --verbose` | REQ-PXL-680 | specified |
| `--debug` | REQ-PXL-680 | specified-with-difference: the trace log goes to the log directory, not the desktop |
| `--noinapp` | REQ-PXL-988 | specified-with-difference: accepted with no effect, because there is no launcher presence to disable; ADR-1231 |
| `-?, --help` | REQ-PXL-680 | specified |
| `--version` | REQ-PXL-680 | specified |
| `--shell` | REQ-PXL-1016 | specified (`script --shell`; ADR-1244) |
| `--script` | REQ-PXL-1015 | specified (`script --script`; ADR-1244) |
| `--script-param` | REQ-PXL-1015, REQ-PXL-1005 | specified (`script --script-param`; ADR-1244) |
| `--save-as` | REQ-PXL-683 | specified |
| `--palette` | REQ-PXL-684 | specified |
| `--scale` | REQ-PXL-684 | specified |
| `--dithering-algorithm` | REQ-PXL-684 | specified (none, ordered, old) |
| `--dithering-matrix` | REQ-PXL-684 | specified (bayer8x8, bayer4x4, bayer2x2, and extension matrix ids `publisher/name#id`, REQ-PXL-1030, ADR-1241) |
| `--color-mode` | REQ-PXL-684 | specified |
| `--data` | REQ-PXL-667, REQ-PXL-669, REQ-PXL-691 | specified |
| `--format` | REQ-PXL-669 | specified (json-hash default, json-array) |
| `--sheet` | REQ-PXL-667 | specified |
| `--sheet-type` | REQ-PXL-651, REQ-PXL-653, REQ-PXL-682 | specified |
| `--sheet-width` | REQ-PXL-654, REQ-PXL-682 | specified |
| `--sheet-height` | REQ-PXL-654, REQ-PXL-682 | specified |
| `--sheet-columns` | REQ-PXL-654, REQ-PXL-682 | specified (the page gives no description; the meaning is Eidovra's, `part-d.md` §3.2) |
| `--sheet-rows` | REQ-PXL-654, REQ-PXL-682 | specified (the page gives no description; the meaning is Eidovra's, `part-d.md` §3.2) |
| `--sheet-pack` | REQ-PXL-653, REQ-PXL-682 | specified |
| `--split-layers` | REQ-PXL-662 | specified |
| `--split-tags` | REQ-PXL-662 | specified |
| `--split-slices` | REQ-PXL-662 | specified |
| `--split-grid` | REQ-PXL-662 | specified (needs a grid, else err:sprite.export_grid_missing) |
| `--layer, --import-layer` | REQ-PXL-689 | specified (group path head/hat) |
| `--all-layers` | REQ-PXL-689 | specified |
| `--ignore-layer` | REQ-PXL-689 | specified |
| `--tag, --frame-tag` | REQ-PXL-688 | specified |
| `--frame-range` | REQ-PXL-688 | specified |
| `--ignore-empty` | REQ-PXL-661 | specified |
| `--merge-duplicates` | REQ-PXL-656, REQ-PXL-657 | specified |
| `--border-padding` | REQ-PXL-659 | specified |
| `--shape-padding` | REQ-PXL-659 | specified |
| `--inner-padding` | REQ-PXL-659 | specified |
| `--trim` | REQ-PXL-655 | specified (per frame) |
| `--trim-sprite` | REQ-PXL-655 | specified (whole sprite, the union of the per-frame boxes) |
| `--trim-by-grid` | REQ-PXL-660 | specified |
| `--extrude` | REQ-PXL-658 | specified |
| `--crop` | REQ-PXL-820 | specified (new requirement, `classic-gaps/sequence-cli.md` §5) |
| `--slice` | REQ-PXL-820 | specified (new requirement; crop to the first Rect key of the slice) |
| `--filename-format` | REQ-PXL-690, REQ-PXL-666, REQ-PXL-672 | specified |
| `--tagname-format` | REQ-PXL-690, REQ-PXL-670 | specified (the page gives no detail; the token grammar of the filename format is the decision, `part-d.md` §3.2) |
| `--list-layers` | REQ-PXL-685 | specified |
| `--list-layer-hierarchy` | REQ-PXL-685 | specified |
| `--list-tags` | REQ-PXL-685 | specified |
| `--list-slices` | REQ-PXL-685 | specified |
| `--oneframe` | REQ-PXL-688, REQ-PXL-819 | specified (an image sequence is loaded as one frame with this option) |
| `--export-tileset` | REQ-PXL-680 | specified-with-difference: referenced to the tileset part (`part-d.md` §3.2) |

Options not on the page, and named in `part-d.md` §3.2.1, are refused with exit 2 (REQ-PXL-686). Eidovra additions `--json`, `--continue` and `--dry-run` have their row in section 7 of `pixel-editor-tools.md`.
