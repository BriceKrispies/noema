// Node side of the JavaScript agreement (WG-6576). Runs under the pinned Node 24.15.0 inside the sandbox
// (TZ=UTC, the launcher's minimal environment); it calls the program's own functions and prints the textual form
// that `TypeScriptPlugin.JsAgree` renders on the reference machine.
//
//   node driver.mjs call MODULE CASES   one line per case: id TAB output (the case key's last segment names the export)
//   node driver.mjs literals FILE       one line per numeric literal text: text TAB binary64 bits (Number(text))
//
// Argument forms (one js.Value per tab-separated field): undef | null | bool:0 | bool:1 | num:<16 hex bits> |
// str:<4 hex digits per UTF-16 unit>. Output forms: undef | null | bool:0 | bool:1 | num:<16 hex> | num:nan |
// str:<hex units> | throw:<name>:<message>.
import { readFileSync } from "node:fs";
import { pathToFileURL } from "node:url";

const [mode, first, second] = process.argv.slice(2);

function bitsToNumber(hex) {
  const dv = new DataView(new ArrayBuffer(8));
  dv.setBigUint64(0, BigInt("0x" + hex));
  return dv.getFloat64(0);
}

function numberToBits(v) {
  const dv = new DataView(new ArrayBuffer(8));
  dv.setFloat64(0, v);
  return dv.getBigUint64(0).toString(16).padStart(16, "0");
}

function parseArg(s) {
  if (s === "undef") return undefined;
  if (s === "null") return null;
  if (s === "bool:0") return false;
  if (s === "bool:1") return true;
  if (s.startsWith("num:")) return bitsToNumber(s.slice(4));
  if (s.startsWith("str:")) {
    const h = s.slice(4);
    let r = "";
    for (let i = 0; i < h.length; i += 4) r += String.fromCharCode(parseInt(h.slice(i, i + 4), 16));
    return r;
  }
  throw new Error("bad argument " + s);
}

function render(v) {
  if (v === undefined) return "undef";
  if (v === null) return "null";
  if (typeof v === "boolean") return v ? "bool:1" : "bool:0";
  if (typeof v === "number") return Number.isNaN(v) ? "num:nan" : "num:" + numberToBits(v);
  if (typeof v === "string") {
    let r = "str:";
    for (let i = 0; i < v.length; i++) r += v.charCodeAt(i).toString(16).padStart(4, "0");
    return r;
  }
  return "other:" + typeof v;
}

if (mode === "call") {
  const mod = await import(pathToFileURL(first).href);
  const lines = readFileSync(second, "utf8").split("\n").map((l) => l.replace(/\r$/, "")).filter((l) => l.length > 0);
  const out = [];
  for (const line of lines) {
    const [id, key, ...args] = line.split("\t");
    const name = key.slice(key.lastIndexOf(":") + 1);
    let res;
    try {
      res = render(mod[name](...args.map(parseArg)));
    } catch (e) {
      res = "throw:" + (e && e.name) + ":" + (e && e.message);
    }
    out.push(id + "\t" + res);
  }
  process.stdout.write(out.join("\n") + "\n");
} else if (mode === "literals") {
  const lines = readFileSync(first, "utf8").split("\n").map((l) => l.replace(/\r$/, "")).filter((l) => l.length > 0);
  const out = lines.map((text) => text + "\t" + numberToBits(Number(text)));
  process.stdout.write(out.join("\n") + "\n");
} else {
  process.stderr.write("usage: driver.mjs call MODULE CASES | literals FILE\n");
  process.exit(2);
}
