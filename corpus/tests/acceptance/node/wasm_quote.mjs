// Runs the fee rule through the wasm build of quarry_fees for a list of points.
// usage: node wasm_quote.mjs <absolute path to quarry_fees.wasm>
// stdin:  {"points": [[class, minutes, tier, flags], ...]}
// stdout: {"values": [...], "loopSeconds": n}; each BigInt result is written as a number.
// Everything else goes to stderr, so stdout carries only the JSON answer.
import { readFileSync } from "node:fs";

console.log = console.error;

const input = JSON.parse(await readStdin());
const { instance } = await WebAssembly.instantiate(readFileSync(process.argv[2]), {});
const quote = instance.exports.quarry_fee_quote;
if (typeof quote !== "function") throw new Error("wasm module exports no quarry_fee_quote");

const points = input.points;
const values = new Array(points.length);
const t0 = performance.now();
for (let i = 0; i < points.length; i++) {
  const [c, m, t, f] = points[i];
  values[i] = Number(quote(c, m, t, f));
}
const loopSeconds = (performance.now() - t0) / 1000;
process.stdout.write(JSON.stringify({ values, loopSeconds }));

async function readStdin() {
  let s = "";
  process.stdin.setEncoding("utf8");
  for await (const chunk of process.stdin) s += chunk;
  return s;
}
