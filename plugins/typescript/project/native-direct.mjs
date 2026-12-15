// The runner is invoked only inside the pinned AppContainer. The coordinator
// imports the same strict decoder to check the case and observation framing.
import {readFileSync} from "node:fs";
import {registerHooks} from "node:module";
import {pathToFileURL} from "node:url";
import {types} from "node:util";

const hex = s => Buffer.from(s,"utf16le").swap16().toString("hex");
const units = h => Buffer.from(h,"hex").swap16().toString("utf16le");
const encoded = /^(?:[0-9a-f]{4})*$/;
const errorParts = /^(?:[0-9a-f]{4})*:(?:[0-9a-f]{4})*$/;

// JsAgree parses complete fields. In particular, driver.mjs's legacy parser
// alone would accept a trailing suffix, omit a comma or overwrite a record key.
// Never create a live host handle or a promise when validating a recording.
export function parseTagged(s, mode) {
  let i = 0;
  const input = ["direct","argument","answer"].includes(mode);
  function need(ok) {
    if (!ok) throw Error("unsupported or malformed " + mode + " at offset " + i);
  }
  function take(prefix) {
    if (!s.startsWith(prefix,i)) return false;
    i += prefix.length;
    return true;
  }
  function through(delimiter) {
    const end = s.indexOf(delimiter,i);
    need(end >= i);
    const item = s.slice(i,end);
    i = end + 1;
    return item;
  }
  function list(end, read) {
    const xs = [];
    if (!take(end)) {
      do { xs.push(read()); } while (take(","));
      need(take(end));
    }
    return xs;
  }
  function parse(depth = 0) {
    need(depth < 1000);
    const nested = () => parse(depth+1);
    if (take("arr:[")) return list("]",nested);
    if (take("set:[")) {
      const xs = list("]",nested), set = new Set(xs);
      need(set.size === xs.length);
      return set;
    }
    if (take("rec:{")) {
      const keys = new Set();
      const entries = list("}",() => {
        const h = through("=");
        need(encoded.test(h) && !keys.has(h));
        keys.add(h);
        const key = units(h);
        // Legacy replay builds objects by assignment, which invokes this setter.
        need(!input || key !== "__proto__");
        return [key,nested()];
      });
      return Object.fromEntries(entries);
    }
    const rejected = input && take("rej:");
    if (rejected || (input && take("prom:"))) {
      const x = nested();
      if (mode !== "direct") return Symbol();
      if (!rejected) return Promise.resolve(x);
      const p = Promise.reject(x);
      p.catch(() => {});
      return p;
    }
    if (!depth && mode === "answer") {
      if (take("thr:")) return nested();
      if (take("call:")) {
        need(take("hostfn:"));
        const handle = through("."), method = through("(");
        need(handle && encoded.test(handle) && encoded.test(method));
        return list(")",nested);
      }
      if (take("cb:") || take("new:") || take("event:")) {
        const n = through("(");
        need(/^(?:0|[1-9]\d*)$/.test(n) && Number.isSafeInteger(Number(n)) &&
          (!s.startsWith("event:") || n !== "0") && (!s.startsWith("new:") || n.length <= 3));
        return list(")",nested);
      }
    }
    if (!depth && mode === "argument" && take("new:")) {
      const key = through("(");
      need(key && encoded.test(key) && /^[^:]+:[^:]+$/.test(units(key)));
      return list(")",nested);
    }
    const start = i;
    while (i < s.length && !",]})".includes(s[i])) i++;
    const t = s.slice(start,i);
    if (t === "null") return null;
    if (t === "undef") return undefined;
    if (/^bool:[01]$/.test(t)) return t === "bool:1";
    if (t === "num:nan") return NaN;
    if (/^num:[0-9a-f]{16}$/.test(t)) return Buffer.from(t.slice(4),"hex").readDoubleBE();
    if (t.startsWith("str:") && encoded.test(t.slice(4))) return units(t.slice(4));
    if (/^big:(?:0|-?[1-9]\d*)$/.test(t)) return BigInt(t.slice(4));
    if (t.startsWith("err:") && errorParts.test(t.slice(4))) {
      const [,name,message] = t.split(":");
      const e = new Error(units(message));
      e.name = units(name);
      return e;
    }
    if (mode !== "direct" && /^hostfn:(?:[0-9a-f]{4})+$/.test(t)) return Symbol(t);
    if (mode === "trace" && /^fn:[1-9]\d*$/.test(t)) return Symbol(t);
    need(false);
  }
  if (mode === "library") {
    need(/^(?:rb:[01]|rf:[0-9a-f]{16}|rs:(?:[0-9a-f]{4})*)$/.test(s));
    return;
  }
  if (mode === "trace") {
    need(take("["));
    const op = /^[A-Za-z]+/.exec(s.slice(i))?.[0];
    const fixed = {clock:0, promiseWait:0, global:1, setglobal:2, iter:1, get:2, set:3,
      ret:1, thrown:1, moduleURL:1, loadModule:1};
    need(op && take(op));
    let n = 0;
    if (take(",")) {
      need(s[i] !== "]");
      n = list("]",parse).length;
    } else need(take("]"));
    need(i === s.length && (op === "apply" ? n >= 2 : op === "new" ? n >= 1 :
      Object.hasOwn(fixed,op) && n === fixed[op]));
    return op;
  }
  if (mode === "outcome" && take("throw:") && !take("value:")) {
    need(errorParts.test(s.slice(i)));
    return;
  }
  const result = parse();
  need(i === s.length);
  return result;
}

function data(o,key) {
  if (types.isProxy(o)) throw Error("proxy in direct observation");
  const d = Object.getOwnPropertyDescriptor(o,key);
  if (!d || !Object.hasOwn(d,"value")) throw Error("missing or accessor property " + key);
  return d.value;
}
function errorValue(e) {
  const field = key => {
    for (let p = e; p !== null; p = Object.getPrototypeOf(p)) {
      if (types.isProxy(p)) throw Error("proxy in direct error");
      if (Object.hasOwn(p,key)) {
        const x = data(p,key);
        if (typeof x === "string") return hex(x);
        break;
      }
    }
    throw Error("unsupported error " + key);
  };
  return field("name") + ":" + field("message");
}
function value(v, stack = new Set()) {
  if (typeof v === "string") return "str:" + hex(v);
  if (v === null) return "null";
  if (v === undefined) return "undef";
  if (typeof v === "boolean") return v ? "bool:1" : "bool:0";
  if (typeof v === "bigint") return "big:" + v.toString();
  if (typeof v === "number") {
    if (Number.isNaN(v)) return "num:nan";
    const b = Buffer.alloc(8);
    b.writeDoubleBE(v);
    return "num:" + b.toString("hex");
  }
  if (typeof v !== "object" || types.isProxy(v) || stack.has(v) || stack.size >= 1000)
    throw Error("unsupported or cyclic direct outcome");
  if (types.isNativeError(v)) return "err:" + errorValue(v);
  stack.add(v);
  const item = x => value(x,stack);
  const proto = Object.getPrototypeOf(v), keys = Reflect.ownKeys(v);
  let text;
  if (Array.isArray(v) && proto === Array.prototype && keys.length === v.length + 1) {
    const xs = Array.from({length:v.length},(_,i) => item(data(v,String(i))));
    text = "arr:[" + xs.join(",") + "]";
  } else if (types.isSet(v) && proto === Set.prototype && !keys.length) {
    text = "set:[" + Array.from(Set.prototype.values.call(v),item).join(",") + "]";
  } else if ((proto === Object.prototype || proto === null) && keys.length === Object.keys(v).length) {
    text = "rec:{" + keys.map(k => hex(k) + "=" + item(data(v,k))).join(",") + "}";
  } else throw Error("expected a dense array, Set or plain data record");
  stack.delete(v);
  return text;
}

async function main() {
  const {entry,name,files,calls} = JSON.parse(readFileSync(process.argv[2],"utf8"));
  const urls = new Set(files.map(file => pathToFileURL(file).href));
  const url = pathToFileURL(entry).href;
  const includes = Array.prototype.includes;
  // Every call gets a fresh ESM graph, restricted to the checked emit.
  // A loader failure, even one caught by project code, invalidates this run.
  let tag, loaderError, inCall = false;
  registerHooks({
    resolve(spec, context, next) {
      try {
        if (inCall) throw Error("dynamic import requires host replay: " + spec);
        const result = next(spec,context);
        if (!urls.has(result.url) || result.url.endsWith(".cjs"))
          throw Error("module outside checked ESM emit: " + spec);
        return {...result,url:result.url + tag};
      } catch (e) { loaderError = e; throw e; }
    }
  });
  const results = [];
  for (const [i,{id,args}] of calls.entries()) {
    tag = "?case=" + i;
    const mod = await import(url);
    if (!types.isModuleNamespaceObject(mod)) throw Error("invalid module namespace");
    const f = name.split(".").reduce(data,mod);
    if (typeof f !== "function" || types.isProxy(f)) throw Error("missing named export " + name);
    const inputs = args.map(x => parseTagged(x,"direct"));
    if (Array.prototype.includes !== includes || inputs.some(x => Array.isArray(x) && x.includes !== includes))
      throw Error("nonstandard includes method");
    let result, thrown = false;
    inCall = true;
    try { result = f(...inputs); }
    catch (e) { result = e; thrown = true; }
    if (!thrown && types.isPromise(result)) {
      if (Object.getPrototypeOf(result) !== Promise.prototype || Reflect.ownKeys(result).length)
        throw Error("unsupported promise subclass or override");
      try { result = await result; }
      catch (e) { result = e; thrown = true; }
    }
    // Serialization failures must never become throws attributed to the target.
    const outcome = !thrown ? value(result) : "throw:" + (types.isNativeError(result) ?
      errorValue(result) : "value:" + value(result));
    await new Promise(resolve => setImmediate(resolve));
    inCall = false;
    if (loaderError) throw loaderError;
    results.push(id + "\t" + outcome);
  }
  process.stdout.write(results.join("\n") + "\n");
}

// Unsettled promises with an empty event loop must fail the sandbox run.
if (import.meta.main) {
  process.exitCode = 1;
  main().then(() => { process.exitCode = 0; }, e => { console.error(e); });
}
