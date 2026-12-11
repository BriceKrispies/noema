// Replays the embedded input trace inside the wasm32 build of the headless runtime and compares the
// transcript with the one recorded natively.  usage: node replay.mjs <module.wasm> <sample.transcript>
import { readFileSync } from "node:fs";

const [wasmPath, transcriptPath] = process.argv.slice(2);
const bytes = readFileSync(wasmPath);
const mod = await WebAssembly.compile(bytes);
const imports = {};
for (const i of WebAssembly.Module.imports(mod)) {
  console.log(`import ${i.module}.${i.name} (${i.kind})`);
}
const instance = await WebAssembly.instantiate(mod, imports);
const e = instance.exports;
const ptr = e.transcript_ptr();
const len = e.transcript_len();
const got = new TextDecoder().decode(new Uint8Array(e.memory.buffer, ptr, len));
const expected = readFileSync(transcriptPath, "utf8");
if (got === expected) {
  console.log(`wasm replay identical: ${got.split("\n").length - 1} transcript lines`);
} else {
  console.log("wasm replay DIFFERS\n--- expected\n" + expected + "--- got\n" + got);
  process.exit(1);
}
