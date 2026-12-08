# TypeScript and JavaScript plugin: formats and the agreement oracle

## Oracle environment (WG-6576)

Node 24.15.0 runs the agreement (`plugins/typescript/agreement/driver.mjs`) under the sandbox launcher
(`noema-sandbox-demo.exe`). The environment the oracle sees is the launcher's, not an empty one:

* added by the launcher: `LOCALAPPDATA` (the staging directory), `SystemRoot`, `TEMP` and `TMP`
  (the probe on 2026-12-07 showed all four);
* added by the agreement: `TZ=UTC` (`--env TZ=UTC`), nothing else;
* not provided: `Intl` is part of Node's build and is present, but no construct the agreement exercises
  calls it. A construct that does must be refused or run with that fact recorded.

The oracle is therefore "pinned Node under the launcher's minimal environment, `TZ=UTC`", never "empty
environment". `NoemaShell/Sandbox.lean` documents the launcher's environment rule.

## Case files

`agreement/<function>.cases.tsv`: one case per line, tab-separated:
`id TAB construct-key TAB argument TAB ...`. Each argument is one `js.Value`:
`undef`, `null`, `bool:0`, `bool:1`, `num:<16 hex digits of the binary64 bits>`, `str:<4 hex digits per UTF-16 unit>`.

`agreement/<function>.node.tsv`: the expectations, `id TAB output`, produced by
`node driver.mjs call MODULE CASES`. Outputs: `undef`, `null`, `bool:0`, `bool:1`, `num:<16 hex>`,
`num:nan` (any NaN), `str:<hex units>`, `throw:<name>:<message>`, and on the reference side `fail:<name>`
(a kernel refusal in the translated code) and `stuck:...`, `fuel`, `effect:...` (none expected).

Recorded sets for `legacyQuote` (`make_cases.py`):

* `e`-cases, the edge classes of each argument (NaN, signed zeros, out-of-domain classes and tiers, undefined, null);
* `d`-cases, the in-domain inputs of `corpus/CONTRACT.md`'s fee formula: classes 0..3, minutes 1..1440 (32
  boundary values plus 170 draws from `random.Random(20261207)`), tiers 0..2, both weekend values.

The owner values (`make_values.py`, `legacy-quote.values.node.tsv`), decoded from Node's bits:

| call | Node | contract (integer rule) |
|---|---|---|
| `legacyQuote(1, 15, 2, true)` | 68 | 67 |
| `legacyQuote(0, 15, 2, true)` | 23 | 22 |
| `legacyQuote(0, 15, 2, false)` | 19 | 18 |

The synthesis's 68 is the value Node gives: `75 * 1.2 * 0.75 = 67.5` rounds to 68. The contract gives 67 because
its integer division truncates 90 * 75 / 100 to 67.

## Refusals

Refusal names are the final names. A construct the translation does not cover is refused by name, and the
census (`noema-ts js-census`) counts them over the checked program.

Owner-level refusals (`js.refused.*`, permanent by owner decision): listed in
`plugins/typescript/TypeScriptPlugin/JsCensus.lean` (`permanentName`) with the reason in its comment.

Refusals outside the increment are `js.todo.*` until they are implemented; each row here gives the reason.
