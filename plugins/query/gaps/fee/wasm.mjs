import { readFileSync, writeFileSync } from "node:fs";
const [wasmPath, outPath] = process.argv.slice(2);
const { instance } = await WebAssembly.instantiate(readFileSync(wasmPath), {});
const q = instance.exports.quarry_fee_quote;
const out = [];
for (let c = 0; c < 5; c++) for (let t = 0; t < 4; t++) for (let f = 0; f < 5; f++) for (let m = 0; m < 1442; m++)
  out.push(`0 ${c} ${m} ${t} ${f} => ${q(c, m, t, f)}`);
writeFileSync(outPath, out.join("\n") + "\n");
console.log("done", Object.keys(instance.exports).join(","));
