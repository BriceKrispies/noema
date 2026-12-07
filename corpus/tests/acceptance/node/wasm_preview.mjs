// Loads the compiled frontend fee preview module (web/dist/fees/wasm-quote.js) and asks it for quotes
// through the wasm build.
// usage: node wasm_preview.mjs <absolute path to wasm-quote.js> <absolute path to quarry_fees.wasm>
// stdin:  {"points": [[class, minutes, tier, flags], ...]}
// stdout: {"export": "<name of the function used>", "values": [...]}
// The module is expected to export instantiateFees(wasmBytes) returning an object with
// quote(cls, minutes, tier, flags). If instantiateFees is absent, the first exported function is used.
// Any other shape throws, and the message names the exports found.
import { readFileSync } from "node:fs";
import { pathToFileURL } from "node:url";
import { readStdinJson, writeStdoutJson } from "./io.mjs";

const input = await readStdinJson();
const mod = await import(pathToFileURL(process.argv[2]).href);

let name = "instantiateFees";
let instantiate = mod.instantiateFees;
if (typeof instantiate !== "function") {
  name = Object.keys(mod).find((k) => typeof mod[k] === "function");
  instantiate = name === undefined ? undefined : mod[name];
}
if (typeof instantiate !== "function") {
  throw new Error(`wasm-quote.js exports no function; exports: ${Object.keys(mod).join(", ")}`);
}

const handle = await instantiate(readFileSync(process.argv[3]));
if (!handle || typeof handle.quote !== "function") {
  const keys = handle && typeof handle === "object" ? Object.keys(handle).join(", ") : typeof handle;
  throw new Error(`${name}(bytes) did not return an object with quote(); returned: ${keys}`);
}
const values = input.points.map(([c, m, t, f]) => Number(handle.quote(c, m, t, f)));
writeStdoutJson({ export: name, values });
