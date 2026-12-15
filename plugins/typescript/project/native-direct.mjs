// WG-7066. Run only in the AppContainer. The checked module itself is never rewritten.
import {readFileSync} from "node:fs";
import {registerHooks} from "node:module";
import {pathToFileURL} from "node:url";

const {entry, name, files, calls} = JSON.parse(readFileSync(process.argv[2], "utf8"));
const urls = new Set(files.map(file => pathToFileURL(file).href));
const url = pathToFileURL(entry).href;
const includes = Array.prototype.includes;

// Every call gets a fresh ESM graph. Refuse ambient dependencies, package redirects
// and builtins even if the sandbox would allow them. No loader errors are throws
// attributed to the target.
let tag;
registerHooks({
  resolve(spec, context, next) {
    const result = next(spec, context);
    if (!urls.has(result.url)) throw Error("module outside checked emit: " + spec);
    return {...result, url:result.url + tag};
  }
});

function atom(s) {
  if (s === "null") return null;
  if (s === "undef") return undefined;
  if (/^bool:[01]$/.test(s)) return s === "bool:1";
  if (s === "num:nan") return NaN;
  if (/^num:[0-9a-f]{16}$/.test(s)) return Buffer.from(s.slice(4),"hex").readDoubleBE();
  if (/^str:(?:[0-9a-f]{4})*$/.test(s)) return Buffer.from(s.slice(4),"hex").swap16().toString("utf16le");
  throw Error("unsupported direct argument");
}
function argument(s) {
  if (!s.startsWith("arr:[") || !s.endsWith("]")) return atom(s);
  return s === "arr:[]" ? [] : s.slice(5,-1).split(",").map(atom);
}
const hex = s => Buffer.from(s,"utf16le").swap16().toString("hex");
function value(v) {
  if (typeof v === "string") return "str:" + hex(v);
  if (v === null) return "null";
  if (v === undefined) return "undef";
  if (typeof v === "boolean") return v ? "bool:1" : "bool:0";
  if (typeof v === "number") {
    if (Number.isNaN(v)) return "num:nan";
    const b = Buffer.alloc(8);
    b.writeDoubleBE(v);
    return "num:" + b.toString("hex");
  }
  throw Error("unsupported direct outcome");
}

const results = [];
for (const [i, {id, args}] of calls.entries()) {
  tag = "?case=" + i;
  const mod = await import(url);
  if (!Object.hasOwn(mod,name) || typeof mod[name] !== "function") throw Error("missing named export " + name);
  const f = mod[name], inputs = args.map(argument);
  if (Array.prototype.includes !== includes || inputs.some(x => Array.isArray(x) && x.includes !== includes))
    throw Error("nonstandard includes method");
  let result;
  try { result = f(...inputs); }
  catch (e) {
    const thrown = e instanceof Error ? hex(e.name) + ":" + hex(e.message) : "value:" + value(e);
    results.push(id + "\tthrow:" + thrown);
    continue;
  }
  results.push(id + "\t" + value(result));
}
process.stdout.write(results.join("\n") + "\n");
