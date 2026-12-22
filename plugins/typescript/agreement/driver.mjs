// Node side of the JavaScript agreement (WG-6576). Runs under the pinned Node 24.15.0 inside the sandbox
// (TZ=UTC, the launcher's minimal environment); it calls the program's own emitted functions and prints the textual
// form that `TypeScriptPlugin.JsAgree` renders on the reference machine.
//
//   node driver.mjs call DIST CASES BOUNDARY
//                                      one line per case: id TAB output [TAB host-log]
//   node driver.mjs literals FILE      one line per numeric literal text: text TAB binary64 bits (Number(text))
//   node driver.mjs instrument SRC DST PROJECT BOUNDARY   the run's instrumented copy of the emitted JavaScript SRC,
//                                      written to DST (an out directory; the project is only read): every module gets an
//                                      export list of its module-internal functions and classes, an import of a host module
//                                      (BOUNDARY) is rewritten to its generated stub module, and the other bare import
//                                      specifiers to the files PROJECT's import map names (see `instrument` below)
//
// DIST is the directory of the program's emitted JavaScript (tsc output, with a package.json of type "module"); a case
// key `src/a/b.ts:name` or `src/a/b.ts:Ns.name` names the export `name` (member `name` of namespace `Ns`) of
// DIST/a/b.js. A key `lib:name` names a library model, answered by the Node builtin it models (see LIB below); its
// arguments are raw (`rf:`, `rs:`, `rb:`). A key `new:src/a/b.ts:C` constructs the class `C` (`new C(args)`), and the
// result is the instance.
//
// Values (one per tab-separated argument): undef | null | bool:0 | bool:1 | num:<16 hex bits> | num:nan |
// str:<4 hex digits per UTF-16 unit> | arr:[v,...] | set:[v,...] | rec:{<hex key>=v,...} | err:<hex name>:<hex message> |
// hostfn:<hex name> (a host handle) | prom:v | rej:v. A case may end with `host:a|a|...`: the host's answers to the
// requests the run makes, in order (WG-6643): a value (`prom:` resolves, `rej:` rejects), `thr:v` (the host throws `v`) or
// `cb:<i>(v,...)` (the host calls the request's argument `i` back with the values; the program's result is a request of its
// own, `[ret,v]` or `[thrown,v]`, and the next answer continues the first request). A case with a `turns` field
// supplies all external turns from this tape. When its result is still pending after the native microtasks, the driver
// requests `[promiseWait]`. Its `event:<k>(v,...)` answer calls the function previously logged as `fn:<k>`.
// Output: a value, `throw:<hex name>:<hex message>` (`throw:value:<v>` for a thrown non-error); a promise result is
// awaited; `nohost` when the answers run out. After a tab, the host log: the requests made, `;`-separated, each
// `[op,operand,...]` (see `TypeScriptPlugin.JsHost`), a function of the program written `fn:<k>` by first appearance.
//
// The optional field `reflect` observes TypeScript's emitted legacy decorator
// helpers through real Reflect property reads, using the case's host tape.
// The recording stub host is generated from BOUNDARY (`noema-ts host-boundary`, the declarations the project compiles
// against): every host global and every binding of a host module the program refers to. No host name is written here.
// Each case runs on a fresh module graph (every module URL carries the case), so a module's evaluation, its host
// requests included, happens in every case, as the translation evaluates it.
import { cpSync, readdirSync, readFileSync, writeFileSync } from "node:fs";
import { fileURLToPath, pathToFileURL } from "node:url";
import { registerHooks } from "node:module";
import { join, resolve as resolvePath } from "node:path";

const [mode, first, second] = process.argv.slice(2);
// A program can read the writable globalThis binding through a provider.
// The driver must never consume that provider's replies during setup.
const nativeGlobal = globalThis;
const setImm = nativeGlobal.setImmediate;
const RealDate = nativeGlobal.Date;
const realReflect = nativeGlobal.Reflect;
// A program can define a class named Number. Only the intrinsic constructor
// itself gets this stable wire name. Other functions keep their case-local ids.
const intrinsicNames = new WeakMap(Object.entries({
  Object, Function, Array, String, Number, Boolean, Symbol, BigInt, Promise,
  Date, RegExp, Map, Set, WeakMap, WeakSet, Error,
}).map(([name, value]) => [value, name]));
let observingReflect = false;
// Force Node's lazy web globals to load now, while the real constructors are installed: Node internals load several
// of them (and undici's modules, which construct some of them) on first touch, and loading one after `installHost`
// replaced the globals it constructs (TextDecoder, FormData, URL, ...) would run its module against the stub handles.
for (const name of Object.getOwnPropertyNames(nativeGlobal)) {
  try { void nativeGlobal[name]; } catch { /* a lazy global this Node does not provide */ }
}
const settle = () => new Promise((r) => setImm(r));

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

// The host the current case runs against: the answers still to give, the log of requests made, the handles by name, the
// functions of the program by the order the log first names them, and whether the answers ran out.
let answers = [];
let hostLog = [];
// the requests as (op, raw parts): the recorded inputs a loadModule intercept reads back (the Blob source)
let reqLog = [];
let handles = new Map();
let fnIds = new Map();
let exhausted = false;

const HOSTFN = Symbol("hostfn");
// the handles, with their names: a class that extends a host class inherits the handle's members, so a handle is known by
// identity, not by a member
const handleNames = new WeakMap();
class Thrown { constructor(value) { this.value = value; } }
class Callback { constructor(index, args) { this.index = index; this.args = args; } }
class HostEvent { constructor(id, args) { this.id = id; this.args = args; } }
class NewAnswer { constructor(index, args) { this.index = index; this.args = args; } }
class CallAnswer { constructor(target, method, args) { this.target = target; this.method = method; this.args = args; } }
// the instances of classes that extend a host class, with the handle each holds (WG-6643)
let links = new Map();
class NoHost extends Error {}

function resetHost(as) {
  answers = as;
  hostLog = [];
  reqLog = [];
  handles = new Map();
  links = new Map();
  fnIds = new Map();
  exhausted = false;
}

function renderPart(v) {
  if (links.has(v)) return render(links.get(v));
  if (observingReflect) {
    if (v === realReflect) return render(handle("Reflect"));
    if (intrinsicNames.has(v)) return render(handle(intrinsicNames.get(v)));
  }
  if (typeof v === "function" && !handleNames.has(v)) {
    if (!fnIds.has(v)) fnIds.set(v, fnIds.size + 1);
    return "fn:" + fnIds.get(v);
  }
  if (Array.isArray(v)) return "arr:[" + v.map(renderPart).join(",") + "]";
  if (v !== null && typeof v === "object" && !(v instanceof Set) && !(v instanceof Error) && !(v instanceof Promise))
    return "rec:{" + Object.keys(v).map((k) => hexOfString(k) + "=" + renderPart(v[k])).join(",") + "}";
  return render(v);
}

// A request: logged, then answered; a call-back answer calls the program and reports its result as a request of its own.
function request(op, parts, args = []) {
  if (exhausted) throw new NoHost("nohost");
  hostLog.push("[" + [op, ...parts.map(renderPart)].join(",") + "]");
  reqLog.push([op, ...parts]);
  for (;;) {
    if (answers.length === 0) { exhausted = true; throw new NoHost("nohost"); }
    const a = answers.shift();
    if ((a instanceof HostEvent) !== (op === "promiseWait")) throw new Error("expected host event only at promiseWait");
    if (a instanceof Callback || a instanceof NewAnswer || a instanceof CallAnswer) {
      let rep;
      try {
        if (a instanceof Callback) {
          // A plain callback receives undefined in strict code. A member
          // call here would expose the driver's private argument array.
          const callback = args[a.index];
          rep = ["ret", [callback(...a.args)]];
        } else if (a instanceof NewAnswer) rep = ["ret", [new args[a.index](...a.args)]];
        else {
          const inst = [...links.entries()].find(([, h]) => h === a.target);
          if (inst === undefined) throw new Error("no instance holds the handle");
          rep = ["ret", [inst[0][a.method](...a.args)]];
        }
      } catch (e) { if (e instanceof NoHost) throw e; rep = ["thrown", [e]]; }
      if (exhausted) throw new NoHost("nohost");
      hostLog.push("[" + [rep[0], ...rep[1].map(renderPart)].join(",") + "]");
      continue;
    }
    if (a instanceof Thrown) throw a.value;
    return a;
  }
}

// A recorded event runs on a fresh turn, after all native promise reactions from the preceding turn.
// A host callback may resolve, reject, or leave the promise pending until another recorded turn.
async function observeTurns(promise) {
  let done = false;
  promise.then(() => { done = true; }, () => { done = true; });
  while (!done) {
    await settle();
    if (done) break;
    const event = request("promiseWait", []);
    const registration = [...fnIds].find(([, id]) => id === event.id);
    if (registration === undefined) throw new Error("event names an unregistered callback");
    let op = "ret", result;
    try {
      const [callback] = registration;
      result = callback(...event.args);
    } catch (error) {
      if (error instanceof NoHost) throw error;
      op = "thrown";
      result = error;
    }
    request(op, [result]);
  }
  return promise;
}

// The recorded-elements operation behind a handle's `Symbol.iterator` (`[iter, h]`, answered as an array value whose
// iterator the iteration then walks; a set or a string answer is walked as itself).
function iterFactory(h) {
  return () => {
    const r = request("iter", [h]);
    if (Array.isArray(r) || typeof r === "string" || r instanceof Set) return r[Symbol.iterator]();
    throw new TypeError("object is not iterable");
  };
}

// A handle: an opaque host value, the same object for the same name within a case. Every access to it is a request; a
// handle is never a thenable (promise resolution reads `then`). Its `prototype` is the
// handle `<name>.prototype`, read without a request (the structure of a host class, as the translation has it). A member
// read or written through a prototype handle on an instance of a class that extends a host class is a request on the
// handle that instance holds. `new` with another new target (`super(...)` of such a class) makes the instance an object of
// the program whose prototype is the new target's, holding the handle the host answered.
function handle(name) {
  let p = handles.get(name);
  if (p !== undefined) return p;
  const target = (rcv) => (links.has(rcv) ? links.get(rcv) : p);
  p = new Proxy(function () {}, {
    get: (_t, k, rcv) =>
      k === HOSTFN ? name : k === Symbol.iterator ? iterFactory(target(rcv))
        : typeof k === "symbol" || k === "then" ? undefined
        : k === "prototype" ? handle(name + ".prototype") : request("get", [target(rcv), k]),
    set: (_t, k, v, rcv) => { request("set", [target(rcv), k, v], [v]); return true; },
    apply: (_t, th, args) => request("apply", [p, th, ...args], args),
    construct: (_t, args, newTarget) => {
      const r = request("new", [p, ...args], args);
      const hd = (typeof r === "object" && r !== null) || typeof r === "function" ? r : handle(name + "#new");
      if (newTarget === p) return hd;
      const inst = Object.create(newTarget.prototype);
      links.set(inst, hd);
      return inst;
    },
  });
  handles.set(name, p);
  handleNames.set(p, name);
  return p;
}

function makeHostFn(name) {
  return handle(name);
}

// Do not implement __metadata or __decorate here. Let the actual emitted
// helpers decide what to read, how often to read it, and which calls to make.
// The Reflect object stays an object, including during typeof checks.
function installReflection() {
  if (nativeGlobal.Reflect !== realReflect) throw Error("shadowed host Reflect");
  const binding = Object.getOwnPropertyDescriptor(nativeGlobal, "Reflect");
  const saved = ["metadata", "decorate"].map(key =>
    [key, Object.getOwnPropertyDescriptor(realReflect, key)]);
  function restore() {
    observingReflect = false;
    Object.defineProperty(nativeGlobal, "Reflect", binding);
    for (const [key, descriptor] of saved) {
      if (descriptor) Object.defineProperty(realReflect, key, descriptor);
      else delete realReflect[key];
    }
  }
  try {
    for (const [key] of saved) {
      Object.defineProperty(realReflect, key, {
        configurable: true,
        get: () => request("get", [realReflect, key]),
      });
    }
    observingReflect = true;
    return restore;
  } catch (error) {
    restore();
    throw error;
  }
}

// The stub host generated from the boundary: a host global variable is read by a request; a host global function or class
// is the handle of its name. Installed for each case (the handles are the case's).
let boundary = [];
let clockOn = false;
// A boundary with a CLOCK line (WG-6978): the program reads the host clock (`new Date()`/`Date.now()` with no
// argument), so `Date` is replaced for the case by a delegating constructor whose no-argument form and `now` are the
// request `[clock]`, answered from the case; every other form delegates to the real `Date`.
function installClock() {
  function ClockDate(...args) {
    if (!new.target) return new RealDate(...args).toString();
    if (args.length === 0) return new RealDate(request("clock", []));
    return new RealDate(...args);
  }
  ClockDate.prototype = RealDate.prototype;
  ClockDate.parse = RealDate.parse;
  ClockDate.UTC = RealDate.UTC;
  // The clock adapter is also the constructor emitted for Date metadata.
  intrinsicNames.set(ClockDate, "Date");
  ClockDate.now = () => request("clock", []);
  Object.defineProperty(nativeGlobal, "Date", { configurable: true, writable: true, value: ClockDate });
}
function installHost() {
  if (clockOn) installClock();
  for (const [kind, name] of boundary) {
    if (kind === "var") {
      Object.defineProperty(nativeGlobal, name, {
        configurable: true,
        get: () => request("global", [name]),
        set: (v) => { request("setglobal", [name, v], [v]); },
      });
    } else {
      Object.defineProperty(nativeGlobal, name, { configurable: true, writable: true, value: handle(name) });
    }
  }
}

function readBoundary(file) {
  const globals = [];
  const modules = new Map();
  for (const line of lines(file)) {
    const f = line.split(" ");
    if (line === "CLOCK") clockOn = true;
    else if (f[0] === "GLOBAL") globals.push([f[1], stringOfHex(f[2])]);
    else if (f[0] === "MODULE") {
      const spec = stringOfHex(f[1]);
      if (!modules.has(spec)) modules.set(spec, new Set());
      modules.get(spec).add(stringOfHex(f[2]));
    }
  }
  return { globals, modules };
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
  if (/^new:\d{1,3}\(/.test(s.slice(i, i + 9))) {
    // `new:i(<values>)` (fewer than four digits; a host answer, WG-6643): the host constructs the request's argument `i`
    const open = s.indexOf("(", i);
    const [xs, k] = items(")", (j) => parseAt(s, j), open + 1);
    return [new NewAnswer(Number(s.slice(i + 4, open)), xs), k];
  }
  if (s.startsWith("call:", i)) {
    // `call:v.<hex method>(<values>)`: the host calls the method of the instance that holds the handle `v`
    const [v, dot] = parseAt(s, i + 5);
    const open = s.indexOf("(", dot);
    const [xs, k] = items(")", (j) => parseAt(s, j), open + 1);
    return [new CallAnswer(v, stringOfHex(s.slice(dot + 1, open)), xs), k];
  }
  if (s.startsWith("new:", i)) {
    // `new:<hex class key>(<values>)`: an instance of the class, constructed with the values (WG-6640)
    const open = s.indexOf("(", i);
    const C = preloaded.get(stringOfHex(s.slice(i + 4, open)));
    if (C === undefined) throw new Error("class not loaded " + s.slice(i + 4, open));
    const [xs, k] = items(")", (j) => parseAt(s, j), open + 1);
    return [new C(...xs), k];
  }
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
  if (s.startsWith("thr:", i)) {
    const [v, k] = parseAt(s, i + 4);
    return [new Thrown(v), k];
  }
  if (s.startsWith("cb:", i)) {
    const open = s.indexOf("(", i);
    const index = Number(s.slice(i + 3, open));
    const [xs, k] = items(")", (j) => parseAt(s, j), open + 1);
    return [new Callback(index, xs), k];
  }
  if (s.startsWith("event:", i)) {
    const open = s.indexOf("(", i);
    const id = s.slice(i + 6, open);
    if (!/^[1-9]\d*$/.test(id)) throw new Error("invalid host event ID");
    const [xs, k] = items(")", (j) => parseAt(s, j), open + 1);
    return [new HostEvent(Number(id), xs), k];
  }
  if (s.startsWith("rej:", i)) {
    const [v, k] = parseAt(s, i + 4);
    const p = Promise.reject(v);
    p.catch(() => {});
    return [p, k];
  }
  let j = i;
  // no atom of the value forms holds a `.`: it ends the handle of a `call:` answer
  while (j < s.length && s[j] !== "," && s[j] !== "]" && s[j] !== "}" && s[j] !== "|" && s[j] !== ")" && s[j] !== ".") j++;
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
  if (typeof v === "function") return "hostfn:" + hexOfString(handleNames.get(v) ?? "");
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

// The classes named by the `new:` values of the current line, by their key.
let preloaded = new Map();
// The case whose module graph is being loaded: every module URL carries it (`registerHooks` below).
let caseTag = "";
// A dynamic import made while a case call runs (WG-6979): the translation's modelled module-load effect
// (`[loadModule, specifier]`, `TypeScriptPlugin.JsHost`). The resolve hook below intercepts it, logs and
// answers it as a host request, then loads the recorded module source for the specifier -- the resolved
// file, a data: URL's text, or the source string recorded at the boundary in the Blob construction that
// minted the blob: URL -- and hands the program a module whose exports are host handles, so every call
// into the loaded module is a recorded request on both sides. Static imports (the case's module graph,
// loaded before the call) are never intercepted.
let inCall = false;

function recordedSource(url) {
  if (url.startsWith("file:")) return readFileSync(fileURLToPath(url), "utf8");
  if (url.startsWith("data:")) {
    const comma = url.indexOf(",");
    const meta = url.slice(5, comma);
    const data = url.slice(comma + 1);
    return meta.includes("base64") ? Buffer.from(data, "base64").toString("utf8") : decodeURIComponent(data);
  }
  if (url.startsWith("blob:")) {
    for (const req of reqLog) {
      if (req[0] === "new" && handleNames.get(req[1]) === "Blob") {
        const first = Array.isArray(req[2]) ? req[2][0] : undefined;
        if (typeof first === "string") return first;
      }
    }
  }
  throw new Error("loadModule has no recorded source for " + url);
}

function exportNames(source) {
  const names = [];
  const add = (n) => { if (n && !names.includes(n)) names.push(n); };
  for (const m of source.matchAll(/export\s+default\b/g)) add("default");
  for (const m of source.matchAll(/export\s+(?:async\s+)?function\s*\*?\s*([A-Za-z_$][\w$]*)/g)) add(m[1]);
  for (const m of source.matchAll(/export\s+(?:const|let|var|class)\s+([A-Za-z_$][\w$]*)/g)) add(m[1]);
  for (const m of source.matchAll(/export\s*\{([^}]*)\}/g)) {
    for (const item of m[1].split(",")) {
      const parts = item.trim().split(/\s+as\s+/);
      if (parts[0]) add((parts[1] ?? parts[0]).trim());
    }
  }
  return names;
}

function wrapperSource(source) {
  let text = "const host = Symbol[Symbol.for(\"noema.host\")];\n";
  for (const n of exportNames(source)) {
    text += n === "default" ? "export default host(\"default\");\n" : "export const " + n + " = host(" + JSON.stringify(n) + ");\n";
  }
  return text;
}

// Native edits supply the compiler's exact source -> product mapping. Keep the
// original layout convention only for legacy coverage runs without a map.
const lockedRealm = mode === "call" && process.argv[6] === "--locked-realm";
const emitted = mode === "call" && !lockedRealm && process.argv[6] ? new Map(JSON.parse(readFileSync(process.argv[6], "utf8"))) : null;
async function resolve(dist, key) {
  const colon = key.lastIndexOf(":");
  const source = key.slice(0, colon);
  const file = emitted ? emitted.get(source) : source.replace(/^src\//, "").replace(/\.ts$/, ".js");
  if (!file) throw Error("missing compiler output: " + source);
  const path = key.slice(colon + 1).split(".");
  let target = await import(pathToFileURL(join(dist, file)).href + "?noemacase=" + caseTag);
  for (const p of path) target = target[p];
  return target;
}

// The instrumented copy (`instrument` mode). The declarations are the top-level `function` and `class` statements of the
// emitted module (tsc emits them at column 0; an exported one starts with `export` and is not one of them). An internal
// name the module already exports (an `export { f }` list) is not added twice.
function instrumentModule(text) {
  const exported = new Set();
  for (const m of text.matchAll(/^export\s+(?:default\s+)?(?:async\s+)?(?:function\s*\*?|class|const|let|var)\s*([A-Za-z_$][\w$]*)/gm)) exported.add(m[1]);
  for (const m of text.matchAll(/export\s*\{([^}]*)\}/g)) {
    for (const item of m[1].split(",")) {
      const parts = item.trim().split(/\s+as\s+/);
      if (parts[0]) exported.add((parts[1] ?? parts[0]).trim());
    }
  }
  const internal = [];
  for (const m of text.matchAll(/^(?:async\s+)?function\s*\*?\s*([A-Za-z_$][\w$]*)\s*\(/gm)) internal.push(m[1]);
  for (const m of text.matchAll(/^class\s+([A-Za-z_$][\w$]*)/gm)) internal.push(m[1]);
  const names = [...new Set(internal)].filter((n) => !exported.has(n));
  return names.length === 0 ? text : text + "\nexport { " + names.join(", ") + " };\n";
}

function importMapOf(projectDir) {
  const map = {};
  for (const file of readdirSync(projectDir).filter((f) => f.endsWith(".html"))) {
    const html = readFileSync(join(projectDir, file), "utf8");
    const m = html.match(/<script type="importmap">([\s\S]*?)<\/script>/);
    if (!m) continue;
    for (const [name, target] of Object.entries(JSON.parse(m[1]).imports ?? {})) {
      map[name] = pathToFileURL(resolvePath(projectDir, target)).href;
    }
  }
  return map;
}

function instrumentTree(dir, map, hostMods, prefix = "") {
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    const path = join(dir, entry.name);
    if (entry.isDirectory()) instrumentTree(path, map, hostMods, prefix + entry.name + "/");
    else if (entry.name.endsWith(".js")) {
      const text = readFileSync(path, "utf8").replace(/(\bfrom\s*|\bimport\s*)(["'])([^"'.\/][^"']*)\2/g, (whole, lead, q, spec) => {
        if (hostMods.has(spec)) {
          const stub = hostMods.get(spec);
          const rel = prefix ? "../".repeat(prefix.split("/").length - 1) : "./";
          return lead + q + (stub.startsWith("file:") ? stub : rel + stub) + q;
        }
        if (process.argv[7] === "--sealed") throw Error("unmodelled bare import: " + spec);
        return spec in map ? lead + q + map[spec] + q : whole;
      });
      // Let Node evaluate each import.meta.url read at the original expression.
      const loader = text.includes("import.meta") ?
        'Symbol[Symbol.for("noema.moduleURL")](import.meta, ' + JSON.stringify(prefix + entry.name) + ');\n' : "";
      writeFileSync(path, loader + instrumentModule(text));
    }
  }
}

// The stub module of a host module: each binding the program imports is the handle `<module>.<export>`.
function hostModuleText(spec, names) {
  let text = "const host = Symbol[Symbol.for(\"noema.host\")];\n";
  [...names].forEach((n, i) => {
    text += "const b" + i + " = host(" + JSON.stringify(spec + "." + n) + ");\nexport { b" + i + " as " + JSON.stringify(n) + " };\n";
  });
  return text;
}

if (mode === "closed") {
  // The launcher places only Node and this driver in an OS sandbox. Each
  // case also gets a fresh module realm with no host bindings or imports.
  // Decode arguments inside that realm so even arrays have local prototypes.
  const vm = await import("node:vm");
  const input = JSON.parse(readFileSync(0, "utf8"));
  const codec = [bitsToNumber, numberToBits, stringOfHex, hexOfString, parseAt, render,
    renderThrow].map(fn => fn.toString()).join("\n");
  const call = new vm.Script(`(() => {
    "use strict";
    ${codec}
    const fields = JSON.parse(argumentsJSON);
    const args = fields.map(s => {
      const [v, end] = parseAt(s, 0);
      if (end !== s.length) throw Error("trailing argument data");
      return v;
    });
    const fn = entry;
    delete globalThis.argumentsJSON;
    delete globalThis.entry;
    return (async () => {
      let result;
      try {
        result = fn(...args);
        if (result instanceof Promise) result = await result;
      } catch (err) { return renderThrow(err); }
      return render(result);
    })();
  })()`);
  const answers = [];
  for (const row of input.cases) {
    const [id, key, ...args] = row.split("\t");
    const name = key.slice(key.lastIndexOf(":") + 1);
    const context = vm.createContext(Object.create(null), {codeGeneration: {strings: false, wasm: false}});
    const mod = new vm.SourceTextModule(input.js, {context});
    await mod.link(() => { throw Error("closed module required"); });
    await mod.evaluate({timeout: 1000});
    if (!Object.hasOwn(mod.namespace, name) || typeof mod.namespace[name] !== "function")
      throw Error("missing exported function");
    context.entry = mod.namespace[name];
    context.argumentsJSON = JSON.stringify(args);
    const result = await call.runInContext(context, {timeout: 1000});
    if (typeof result !== "string" || /[\r\n\t]/.test(result)) throw Error("invalid observation");
    answers.push(id + "\t" + result);
  }
  process.stdout.write(answers.join("\n") + "\n");
} else if (mode === "instrument") {
  // node driver.mjs instrument SRC DST PROJECT BOUNDARY
  const src = first;
  const dst = second;
  const project = process.argv[5];
  const { modules: hostModules } = readBoundary(process.argv[6]);
  cpSync(src, dst, { recursive: true });
  const hostMods = new Map();
  [...hostModules.entries()].forEach(([spec, names], i) => {
    const file = join(dst, "__host__" + i + ".js");
    const sealed = process.argv[7] === "--sealed";
    writeFileSync(file, hostModuleText(spec, names), sealed ? {flag:"wx"} : {});
    hostMods.set(spec, sealed ? "__host__" + i + ".js" : pathToFileURL(file).href);
  });
  instrumentTree(dst, importMapOf(project), hostMods);
  process.stdout.write("instrumented " + dst + "\n");
} else if (mode === "call") {
  boundary = readBoundary(process.argv[5]).globals;
  // Generated module helpers must also bypass an intercepted globalThis.
  // Keep them on the same intrinsic used to look up their private keys.
  Symbol[Symbol.for("noema.host")] = handle;
  Symbol[Symbol.for("noema.moduleURL")] = (meta, path) => {
    Object.defineProperty(meta, "url", { configurable: true, enumerable: true, get: () => request("moduleURL", [path]) });
  };
  // A separate reference process checks the conditional execution
  // contract. Never freeze the ordinary oracle or change its tape.
  if (lockedRealm) {
    const roots = ["Object", "Function", "String", "RegExp", "WeakMap", "WeakSet", "Array", "Set", "Symbol"];
    for (const name of roots) {
      const ctor = nativeGlobal[name];
      Object.freeze(ctor.prototype);
      Object.freeze(ctor);
      Object.defineProperty(nativeGlobal, name, { value: ctor, writable: false, configurable: false });
    }
    for (const value of [[], "", new Set()]) {
      const proto = Object.getPrototypeOf(value[Symbol.iterator]());
      Object.freeze(proto);
      Object.freeze(Object.getPrototypeOf(proto));
    }
  }
  // every module of a case's graph carries the case in its URL, so each case evaluates its modules afresh
  registerHooks({
    resolve(spec, context, nextResolve) {
      if (inCall) {
        const r = nextResolve(spec, context);
        request("loadModule", [spec]);
        // the wrapper module as a data: URL: Node's loader handles data: natively (a custom scheme makes it
        // construct URLs through the stubbed global instead)
        const url = "data:text/javascript," + encodeURIComponent(wrapperSource(recordedSource(r.url)));
        return { url, shortCircuit: true };
      }
      const r = nextResolve(spec, context);
      const p = context.parentURL ?? "";
      const q = p.indexOf("?noemacase=");
      if (q >= 0 && r.url.startsWith("file:") && !r.url.includes("?")) return { ...r, url: r.url + p.slice(q) };
      return r;
    },
  });
  const out = [];
  let caseNo = 0;
  for (const line of lines(second)) {
    const [id, key, ...rest] = line.split("\t");
    caseNo += 1;
    caseTag = String(caseNo);
    const hostField = rest.find((f) => f.startsWith("host:"));
    const turns = rest.includes("turns");
    const reflect = rest.includes("reflect");
    if (reflect && (rest.filter(f => f.startsWith("host:")).length !== 1 ||
        rest.filter(f => f === "reflect").length !== 1))
      throw Error("invalid reflection case " + id);
    const argFields = rest.filter((f) => f !== "turns" && f !== "reflect" && !f.startsWith("host:"));
    const as = [];
    // Parsing creates handles. They must belong to this case, including when
    // the program itself subsequently obtains the same handle by name.
    resetHost(as);
    if (hostField) {
      let s = hostField.slice(5);
      let i = 0;
      while (i < s.length) {
        // An external globalThis provider may return the original realm.
        const [v, k] = /^realm(?:\||$)/.test(s.slice(i)) ? [nativeGlobal, i + 5] : parseAt(s, i);
        as.push(v);
        i = k + (s[k] === "|" ? 1 : 0);
        if (k >= s.length) break;
      }
    }
    inCall = false;
    installHost();
    preloaded = new Map();
    const restore = reflect ? installReflection() : null;
    let res;
    try {
      // the classes of the `new:` values of the line, loaded before the values are read (WG-6640)
      for (const m of argFields.join("	").matchAll(/new:([0-9a-f]{4,})\(/g)) {
        const cls = stringOfHex(m[1]);
        if (!preloaded.has(cls)) preloaded.set(cls, await resolve(first, cls));
      }
      const isNew = key.startsWith("new:");
      const target = key.startsWith("lib:") ? LIB[key.slice(4)] : await resolve(first, isNew ? key.slice(4) : key);
      if (emitted && typeof target !== "function") throw Error("missing callable entry " + key);
      const inputs = emitted ? argFields.map(parseArg) : null;
      inCall = true;
      let r = isNew ? new target(...(inputs ?? argFields.map(parseArg))) : target(...(inputs ?? argFields.map(parseArg)));
      if (r instanceof Promise) r = turns ? await observeTurns(r) : await r;
      res = render(r);
    } catch (e) {
      if (emitted && !inCall && !exhausted) throw e;
      res = renderThrow(e);
    } finally {
      // Include requests made by queued jobs before restoring the original
      // descriptors, even if the module, target or host threw.
      try { await settle(); }
      finally {
        inCall = false;
        if (restore) restore();
      }
    }
    if (reflect && (exhausted || answers.length !== 0))
      throw Error("reflection tape length differs from requests in " + id);
    if (exhausted) res = "nohost";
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
