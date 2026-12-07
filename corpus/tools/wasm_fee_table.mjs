// Runs the CONTRACT.md fee table through the fee wasm module, and compares the
// legacy JavaScript formula with the rule over the same rows and a sweep.
// Usage: node tools/wasm_fee_table.mjs [path/to/quarry_fees.wasm]
// Exits non-zero if the wasm result differs from the table.

import { readFile } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';
import { dirname, join, resolve } from 'node:path';

const here = dirname(fileURLToPath(import.meta.url));
const corpus = resolve(here, '..');
const wasmPath = process.argv[2]
  ? resolve(process.argv[2])
  : join(corpus, 'target', 'wasm32-unknown-unknown', 'release', 'quarry_fees.wasm');

// Rows of the CONTRACT.md fee table: [class, minutes, tier, flags, expected cents].
const TABLE = [
  [0, 15, 0, 0, 25],
  [1, 16, 0, 0, 150],
  [2, 60, 1, 0, 720],
  [3, 90, 2, 1, 1890],
  [1, 45, 1, 1, 243],
  [0, 1440, 2, 0, 1800],
  [2, 10, 0, 2, 0],
  [1, 7, 1, 1, 81],
  [0, 15, 2, 0, 18],
  [1, 15, 2, 1, 67],
  [0, 0, 0, 0, -1],
  [3, 1441, 0, 0, -1],
  [7, 15, 0, 0, -2],
  [0, 15, 5, 0, -3],
  [0, 15, 0, 4, -4],
];

// The legacy JavaScript formula from CONTRACT.md, kept on purpose in the frontend.
const BASE = { 0: 25, 1: 75, 2: 200, 3: 350 };
const DISCOUNT = { 0: 0, 1: 10, 2: 25 };
function legacy(cls, minutes, tier, flags) {
  const weekend = (flags & 1) === 1;
  const base = BASE[cls];
  const discount = DISCOUNT[tier];
  return Math.round(Math.ceil(minutes / 15) * base * (weekend ? 1.2 : 1) * (1 - discount / 100));
}

const { instance } = await WebAssembly.instantiate(await readFile(wasmPath), {});
const x = instance.exports;
if (typeof x.quarry_fee_quote !== 'function') {
  console.error('quarry_fee_quote is not exported by', wasmPath);
  process.exit(1);
}
const wasmQuote = (c, m, t, f) => x.quarry_fee_quote(c, m, t, f); // BigInt

let failures = 0;
console.log(`wasm: ${wasmPath}`);
console.log('--- fee table (wasm vs CONTRACT.md) ---');
for (const [cls, minutes, tier, flags, expected] of TABLE) {
  const got = wasmQuote(cls, minutes, tier, flags);
  const ok = got === BigInt(expected);
  if (!ok) failures++;
  const legacyCents = (cls <= 3 && tier <= 2) ? legacy(cls, minutes, tier, flags) : 'n/a';
  console.log(`${ok ? 'ok  ' : 'FAIL'} class=${cls} minutes=${minutes} tier=${tier} flags=${flags} `
    + `expected=${expected} wasm=${got} legacy=${legacyCents}`);
}

console.log('--- sweep: legacy formula vs rule (classes 0-3, tiers 0-2, flags 0-1, minutes 1-1440) ---');
let sweepPoints = 0;
let wasmSweepErrors = 0;
const differ = [];
for (let cls = 0; cls <= 3; cls++) {
  for (let tier = 0; tier <= 2; tier++) {
    for (let flags = 0; flags <= 1; flags++) {
      for (let minutes = 1; minutes <= 1440; minutes++) {
        sweepPoints++;
        const rule = wasmQuote(cls, minutes, tier, flags);
        if (rule < 0n) { wasmSweepErrors++; continue; }
        const lg = legacy(cls, minutes, tier, flags);
        if (BigInt(lg) !== rule) differ.push({ cls, minutes, tier, flags, rule: rule.toString(), legacy: lg });
      }
    }
  }
}
console.log(`sweep points: ${sweepPoints}, wasm errors in sweep: ${wasmSweepErrors}`);
console.log(`inputs where the legacy formula differs from the rule: ${differ.length}`);
for (const d of differ.slice(0, 20)) {
  console.log(`  class=${d.cls} minutes=${d.minutes} tier=${d.tier} flags=${d.flags} rule=${d.rule} legacy=${d.legacy}`);
}
if (differ.length > 20) console.log(`  ... ${differ.length - 20} more`);

if (wasmSweepErrors > 0) {
  console.log('FAIL: wasm returned an error inside the valid sweep');
  failures++;
}
if (failures > 0) {
  console.log(`FAIL: ${failures} problem(s)`);
  process.exit(1);
}
console.log('PASS: wasm matches the fee table');
