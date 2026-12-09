// Node side of the JavaScript agreement (WG-6576). Runs under the pinned Node 24.15.0 inside the sandbox
// (TZ=UTC, the launcher's minimal environment); it calls the program's own emitted functions and prints the textual
// form that `TypeScriptPlugin.JsAgree` renders on the reference machine.
//
//   node driver.mjs call DIST CASES    one line per case: id TAB output [TAB host-log]
//   node driver.mjs literals FILE      one line per numeric literal text: text TAB binary64 bits (Number(text))
//
// DIST is the directory of the program's emitted JavaScript (tsc output, with a package.json of type "module"); a case
// key `src/a/b.ts:name` or `src/a/b.ts:Ns.name` names the export `name` (member `name` of namespace `Ns`) of
// DIST/a/b.js. A key `lib:name` names a library model, answered by the Node builtin it models (see LIB below); its
// arguments are raw (`rf:`, `rs:`, `rb:`).
//
// Values (one per tab-separated argument): undef | null | bool:0 | bool:1 | num:<16 hex bits> | num:nan |
// str:<4 hex digits per UTF-16 unit> | arr:[v,...] | set:[v,...] | rec:{<hex key>=v,...} | err:<hex name>:<hex message> |
// hostfn:<hex name> | prom:v | rej:v. A case may end with `host:v|v|...`: the answers to the host calls the function makes
// (`fetch` and the host functions among its arguments), in order; `prom:` answers resolve, `rej:` answers reject.
// Output: a value, `throw:<hex name>:<hex message>` (`throw:value:<v>` for a thrown non-error); a promise result is
// awaited. After a tab, the host log: the host calls made, `;`-separated, each `[name,arg,...]`.
import { readFileSync } from "node:fs";
import { pathToFileURL } from "node:url";
import { join } from "node:path";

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

function hexOfString(v) {
  let r = "";
  for (let i = 0; i < v.length; i++) r += v.charCodeAt(i).toString(16).padStart(4, "0");
  return r;
}

function stringOfHex(h) {
  let r = "";
  for (let i = 0; i < h.length; i += 4) r += String.fromCharCode(parseInt(h.slice(i, i + 4), 16));
  return r;
}

// The host the current case runs against: the answers still to give and the log of calls made.
let answers = [];
let hostLog = [];

const HOSTFN = Symbol("hostfn");

function hostCall(name, args) {
  hostLog.push("[" + [name, ...args.map(render)].join(",") + "]");
  const a = answers.shift();
  if (a === undefined) throw new Error("nohost");
  return a;
}

function makeHostFn(name) {
  const f = (...args) => hostCall("hostfn:" + hexOfString(name), args);
  f[HOSTFN] = name;
  return f;
}

// A value of the text form, from `i`: the JavaScript value and the index after it.
function parseAt(s, i) {
  const items = (close, one, j) => {
    const out = [];
    while (s[j] !== close) {
      const [v, k] = one(j);
      out.push(v);
      j = k;
      if (s[j] === ",") j++;
    }
    return [out, j + 1];
  };
  if (s.startsWith("arr:[", i)) return items("]", (j) => parseAt(s, j), i + 5);
  if (s.startsWith("set:[", i)) {
    const [xs, k] = items("]", (j) => parseAt(s, j), i + 5);
    return [new Set(xs), k];
  }
  if (s.startsWith("rec:{", i)) {
    const [ps, k] = items("}", (j) => {
      const eq = s.indexOf("=", j);
      const key = stringOfHex(s.slice(j, eq));
      const [v, e] = parseAt(s, eq + 1);
      return [[key, v], e];
    }, i + 5);
    const o = {};
    for (const [key, v] of ps) o[key] = v;
    return [o, k];
  }
  if (s.startsWith("prom:", i)) {
    const [v, k] = parseAt(s, i + 5);
    return [Promise.resolve(v), k];
  }
  if (s.startsWith("rej:", i)) {
    const [v, k] = parseAt(s, i + 4);
    const p = Promise.reject(v);
    p.catch(() => {});
    return [p, k];
  }
  let j = i;
  while (j < s.length && s[j] !== "," && s[j] !== "]" && s[j] !== "}" && s[j] !== "|") j++;
  const t = s.slice(i, j);
  if (t === "undef") return [undefined, j];
  if (t === "null") return [null, j];
  if (t === "bool:0") return [false, j];
  if (t === "bool:1") return [true, j];
  if (t.startsWith("big:")) return [BigInt(t.slice(4)), j];
  if (t.startsWith("num:")) return [t === "num:nan" ? NaN : bitsToNumber(t.slice(4)), j];
  if (t.startsWith("str:")) return [stringOfHex(t.slice(4)), j];
  // raw (unboxed) arguments of the library models: rf:<hex bits> | rs:<hex units> | rb:0 | rb:1
  if (t.startsWith("rf:")) return [bitsToNumber(t.slice(3)), j];
  if (t.startsWith("rs:")) return [stringOfHex(t.slice(3)), j];
  if (t === "rb:0") return [false, j];
  if (t === "rb:1") return [true, j];
  if (t.startsWith("hostfn:")) return [makeHostFn(stringOfHex(t.slice(7))), j];
  if (t.startsWith("err:")) {
    const [n, m] = t.slice(4).split(":");
    const e = new Error(stringOfHex(m));
    e.name = stringOfHex(n);
    return [e, j];
  }
  throw new Error("bad value " + t);
}

function parseArg(s) {
  return parseAt(s, 0)[0];
}

function render(v) {
  if (v === undefined) return "undef";
  if (v === null) return "null";
  if (typeof v === "boolean") return v ? "bool:1" : "bool:0";
  if (typeof v === "bigint") return "big:" + v.toString();
  if (typeof v === "number") return Number.isNaN(v) ? "num:nan" : "num:" + numberToBits(v);
  if (typeof v === "string") return "str:" + hexOfString(v);
  if (typeof v === "function") return "hostfn:" + hexOfString(v[HOSTFN] ?? "");
  if (Array.isArray(v)) return "arr:[" + v.map(render).join(",") + "]";
  if (v instanceof Set) return "set:[" + [...v].map(render).join(",") + "]";
  if (v instanceof Error) return "err:" + hexOfString(v.name) + ":" + hexOfString(v.message);
  if (v instanceof Promise) return "prom";
  if (typeof v === "object") return "rec:{" + Object.keys(v).map((k) => hexOfString(k) + "=" + render(v[k])).join(",") + "}";
  return "other:" + typeof v;
}

function renderThrow(e) {
  if (e instanceof Error) return "throw:" + hexOfString(e.name) + ":" + hexOfString(e.message);
  return "throw:value:" + render(e);
}

// The host's `fetch`: the call is logged and answered with the next answer.
globalThis.fetch = (...args) => {
  const a = hostCall("str:" + hexOfString("fetch"), args);
  return a instanceof Promise ? a : Promise.resolve(a);
};

// Library models, by the Node builtin each one models (`lib:<name>` keys).
const LIB = {
  fmod: (a, b) => a % b,
  trunc: (a) => Math.trunc(a),
  floor: (a) => Math.floor(a),
  ceil: (a) => Math.ceil(a),
  round: (a) => Math.round(a),
  numToStr: (a) => String(a),
  min: (a, b) => Math.min(a, b),
  max: (a, b) => Math.max(a, b),
  padStart: (s, n, f) => s.padStart(n, f),
  slice: (s, a, b) => s.slice(a, b),
  startsWith: (s, p) => s.startsWith(p),
  endsWith: (s, p) => s.endsWith(p),
  strIncludes: (s, p) => s.includes(p),
  split: (s, p) => s.split(p),
  trim: (s) => s.trim(),
  isInteger: (a) => Number.isInteger(a),
  isFiniteV: (a) => Number.isFinite(a),
  strToNum: (s) => Number(s),
};

function lines(file) {
  return readFileSync(file, "utf8").split("\n").map((l) => l.replace(/\r$/, "")).filter((l) => l.length > 0);
}

const modules = new Map();

async function resolve(dist, key) {
  const colon = key.lastIndexOf(":");
  const file = key.slice(0, colon).replace(/^src\//, "").replace(/\.ts$/, ".js");
  const path = key.slice(colon + 1).split(".");
  if (!modules.has(file)) modules.set(file, await import(pathToFileURL(join(dist, file)).href));
  let target = modules.get(file);
  for (const p of path) target = target[p];
  return target;
}

if (mode === "call") {
  const out = [];
  for (const line of lines(second)) {
    const [id, key, ...rest] = line.split("\t");
    const hostField = rest.find((f) => f.startsWith("host:"));
    const argFields = rest.filter((f) => !f.startsWith("host:"));
    answers = [];
    hostLog = [];
    if (hostField) {
      let s = hostField.slice(5);
      let i = 0;
      while (i < s.length) {
        const [v, k] = parseAt(s, i);
        answers.push(v);
        i = k + (s[k] === "|" ? 1 : 0);
        if (k >= s.length) break;
      }
    }
    let res;
    try {
      const f = key.startsWith("lib:") ? LIB[key.slice(4)] : await resolve(first, key);
      let r = f(...argFields.map(parseArg));
      if (r instanceof Promise) r = await r;
      res = render(r);
    } catch (e) {
      res = renderThrow(e);
    }
    out.push(id + "\t" + res + (hostLog.length > 0 ? "\t" + hostLog.join(";") : ""));
  }
  process.stdout.write(out.join("\n") + "\n");
} else if (mode === "literals") {
  const out = lines(first).map((text) => text + "\t" + numberToBits(Number(text)));
  process.stdout.write(out.join("\n") + "\n");
} else if (mode === "regex") {
  // The RegExp corpus (WG-6621): each line `id TAB pattern TAB flags TAB op TAB input TAB arg`, hex-encoded units (see
  // JsRegexAgree.lean). The literal is a fresh RegExp per line, so lastIndex starts at 0.
  const out = [];
  for (const line of lines(first)) {
    const [id, patHex, flags, op, inHex, argHex] = line.split("\t");
    const input = stringOfHex(inHex);
    const arg = stringOfHex(argHex);
    const re = new RegExp(stringOfHex(patHex), flags);
    let v;
    switch (op) {
      case "test": v = re.test(input); break;
      case "search": v = input.search(re); break;
      case "split": v = input.split(re); break;
      case "match": v = input.match(re); break;
      case "replace-tpl": v = input.replace(re, arg); break;
      case "replace-fn": v = input.replace(re, (m) => m); break;
      default: throw new Error("unknown op " + op);
    }
    out.push(id + "\t" + render(v));
  }
  process.stdout.write(out.join("\n") + "\n");
} else {
  process.stderr.write("usage: driver.mjs call DIST CASES | literals FILE | regex CASES\n");
  process.exit(2);
}
