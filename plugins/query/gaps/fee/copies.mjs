// The text copies of the legacy fee formula, run (WG-6553): the `legacy` function of two JavaScript files and the formula string of
// web/legacy/legacy.js (which the script itself evaluates with eval), over the claim's domain (classes 0-3, tiers 0-2, flags 0-1,
// minutes 1-1440). Each copy is cut out of its file by its own text and run as written.
//   node copies.mjs CORPUS OUT      writes OUT lines `name TAB class minutes tier flags TAB value`
import { readFileSync, writeFileSync } from "node:fs";
const [corpus, outPath] = process.argv.slice(2);
const read = (p) => readFileSync(`${corpus}/${p}`, "utf8");
const BASE = [25, 75, 200, 350], DISCOUNT = [0, 10, 25];
const fromFile = (p) => {
  const src = read(p);
  const m = src.match(/const BASE[\s\S]*?\nfunction legacy[\s\S]*?\n}\n/);
  if (!m) throw new Error(`no legacy function in ${p}`);
  return new Function(`${m[0]}; return legacy;`)();
};
const copies = {
  "tools/wasm_fee_table.mjs:legacy": fromFile("tools/wasm_fee_table.mjs"),
  "tests/acceptance/node/legacy_divergence.mjs:legacy": fromFile("tests/acceptance/node/legacy_divergence.mjs"),
};
const formula = read("web/legacy/legacy.js").match(/var DEFAULT_FORMULA = "([^"]*)";/)[1];
const evaluated = new Function("minutes", "base", "weekend", "discount", `return ${formula}`);
copies["web/legacy/legacy.js:DEFAULT_FORMULA"] = (c, m, t, f) => evaluated(m, BASE[c], (f & 1) === 1, DISCOUNT[t]);
const lines = [];
for (const [name, fn] of Object.entries(copies))
  for (let c = 0; c < 4; c++) for (let t = 0; t < 3; t++) for (let f = 0; f < 2; f++) for (let m = 1; m <= 1440; m++)
    lines.push(`${name}\t${c} ${m} ${t} ${f}\t${fn(c, m, t, f)}`);
writeFileSync(outPath, lines.join("\n") + "\n");
console.log("copies", Object.keys(copies).length, "points", lines.length);
