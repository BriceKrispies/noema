"use strict";
// WG-7236. A synchronous, read-only input batch. Never use this view for a
// live editor, an integrity check or an output. Keep the decoder in the caller.
const fs = require("node:fs");
const path = require("node:path");
const {fileURLToPath, URL} = require("node:url");
const digest = data => require("node:crypto").createHash("sha256").update(data).digest("hex");
const same = require("node:util").isDeepStrictEqual;
const readers = new WeakMap();
const outputDirs = new WeakMap();
const {types} = require("node:util");

// Clone only data. A generic structuredClone can still alias shared backing
// memory, omit accessors and strip custom prototypes from directory entries.
function snapshot(value, seen) {
  if (value === null || typeof value !== "object") {
    if (typeof value === "function") throw new TypeError("non-replayable lookup");
    return value;
  }
  if (types.isProxy(value)) throw new TypeError("non-replayable lookup");
  if (Buffer.isBuffer(value)) return Buffer.from(value);
  if (ArrayBuffer.isView(value) && !types.isSharedArrayBuffer(value.buffer)) return structuredClone(value);
  const proto = Object.getPrototypeOf(value);
  const array = Array.isArray(value);
  if (array ? proto !== Array.prototype : proto !== Object.prototype && proto !== null)
    throw new TypeError("non-replayable lookup");
  seen ??= new Map();
  if (seen.has(value)) return seen.get(value);
  const copy = array ? [] : Object.create(proto);
  seen.set(value,copy);
  for (const key of Reflect.ownKeys(value)) {
    if (array && key === "length") continue;
    const field = Object.getOwnPropertyDescriptor(value,key);
    if (!field.enumerable || !Object.hasOwn(field,"value")) throw new TypeError("non-replayable lookup");
    Object.defineProperty(copy,key,{...field,value:snapshot(field.value,seen)});
  }
  if (array) copy.length = value.length;
  return copy;
}

function stamp(file) {
  const s = fs.statSync(file, {bigint:true});
  if (!s.isFile() || !s.ino) return null;
  return [s.dev,s.ino,s.size,s.birthtimeNs,s.ctimeNs,s.mtimeNs,s.mode];
}

function matchesStamp(file, expected) {
  const now = stamp(file);
  if (!now || !expected) return now === expected;
  for (let i=0;i<expected.length;i++) if (now[i] !== expected[i]) return false;
  return true;
}

function batch(tel, {bytes = 128 * 1024 * 1024, entries = 32768} = {}) {
  const saved = new Map(), missing = new Map(), overflow = new Map(), observations = [];
  // Track lookups independently of byte caching, including false and empty
  // answers. Only synchronous read-only queries may be replayed.
  function observe(name, lookup) {
    if (closed) throw new Error("closed input batch");
    try {
      const value = lookup();
      observations.push([name,lookup,snapshot(value),undefined]);
      return value;
    } catch (err) {
      // A consumer can catch an exception and turn it into a negative answer.
      failure ??= new Error("input lookup failed: "+name,{cause:err});
      throw err;
    }
  }
  // Do not retain caller-owned argument arrays in the final replay.
  // Clone before the first call as the reader can also mutate its arguments.
  function lookup(name, reader, args) {
    if (closed) throw new Error("closed input batch");
    try {
      // The common directory and realpath lookups accept a single immutable
      // string. Keep their value with no deep cloning or retained rest array.
      if (args.length === 1 && typeof args[0] === "string")
        return observe(name,reader.bind(undefined,args[0]));
      const original = snapshot(args);
      return observe(name,()=>reader(...snapshot(original)));
    } catch (err) {
      failure ??= new Error("input lookup failed: "+name,{cause:err});
      throw err;
    }
  }
  // A synchronous, deterministic path predicate from one reader. Keep each
  // invocation live, including negative answers. Equal observations impose
  // one final obligation per exact path within this wrapper only. A mismatch
  // poisons the batch even when a caller catches it or restores the path.
  let repeated = 0;
  function pathPredicate(name, reader) {
    const seen = new Map();
    return function(file) {
      if (closed) throw new Error("closed input batch");
      if (arguments.length !== 1 || typeof file !== "string" || !path.isAbsolute(file))
        return lookup(name,reader,[...arguments]);
      let value;
      try {
        value = reader(file);
        if (typeof value !== "boolean") throw new TypeError("expected boolean from "+name);
      } catch (err) {
        failure ??= new Error("input lookup failed: "+name+" "+file,{cause:err});
        throw err;
      }
      const prior = seen.get(file);
      if (prior !== undefined) {
        if (prior !== value) changed(name+" "+file);
        repeated++;
      } else {
        seen.set(file,value);
        // Keep an ordered tuple for every distinct obligation. Bind no
        // per-path closure and only construct diagnostic strings on failure.
        observations.push([name,reader,value,file]);
      }
      return value;
    };
  }
  // Even when a loader creates a nested batch, the final check must reach
  // the physical reader rather than the enclosing view's cached bytes.
  const physical = readers.get(fs.readFileSync) ?? fs.readFileSync;
  readers.set(read, physical);
  let used = 0, failure, closed = false;

  function changed(file, cause) {
    failure ??= new Error("input changed during batch: " + file, {cause});
    throw failure;
  }

  // Every accepted request resolves to a stable path and a read-only byte
  // operation. Unsupported inputs poison publication even if a loader catches
  // the exception. In particular, an open fd has mutable position and rights.
  function inputPath(file) {
    if (closed) throw new Error("closed input batch");
    try {
      if (file instanceof URL) file = fileURLToPath(file);
      if (Buffer.isBuffer(file)) {
        const name = file.toString();
        if (!Buffer.from(name).equals(file)) throw new TypeError("non-UTF8 path");
        file = name;
      }
      if (typeof file !== "string" || !file || file.includes("\0"))
        throw new TypeError("expected a replayable file path");
      if (path.isAbsolute(file)) return file;
      if (path.parse(file).root) throw new TypeError("drive-relative path");
      // Preserve lexical ".." segments across symlinks. Resolve at the call,
      // not during validation when the working directory may have changed.
      return process.cwd()+path.sep+file;
    } catch (err) { changed("unsupported input path",err); }
  }
  function encodingOf(options) {
    if (options == null || options === "utf8") return options;
    try {
      if (typeof options === "object") {
        const flag = options.flag;
        if (flag != null && flag !== "r" && flag !== fs.constants.O_RDONLY)
          throw new TypeError("expected a read-only file");
        options = options.encoding;
      }
      if (options != null && (typeof options !== "string" || !Buffer.isEncoding(options)))
        throw new TypeError("unsupported read encoding");
      return options;
    } catch (err) { changed("unsupported input options",err); }
  }
  // Verification always crosses the original filesystem boundary, including
  // its path, permission and sharing checks. Metadata alone never certifies bytes.
  function recheck(file, e) {
    try {
      const data = physical(file);
      if (!matchesStamp(file,e.stamp) || !data.equals(e.data)) changed(file);
      return data;
    } catch (err) { changed(file,err); }
  }
  function fresh(file) {
    file = inputPath(file);
    const e = saved.get(file);
    return e ? recheck(file,e) : read(file);
  }

  function read(file, options) {
    file = inputPath(file);
    const encoding = encodingOf(options);
    const e = saved.get(file);
    if (e) return tel.span("input.reuse", () => {
      tel.attr("path",file);
      try {
        fs.accessSync(file, fs.constants.R_OK);
        if (!matchesStamp(file,e.stamp)) changed(file);
      } catch (err) { changed(file,err); }
      tel.count("input.hits",1);
      tel.count("input.bytes_reused",e.data.length);
      return encoding ? e.data.toString(encoding) : Buffer.from(e.data);
    });

    let before, data;
    try { before = stamp(file); } catch (_) { /* physical read decides */ }
    try { data = physical(file); }
    catch (err) {
      if (overflow.has(file) || (missing.has(file) && missing.get(file) !== err.code)) changed(file,err);
      if (err.code) missing.set(file,err.code);
      else changed(file,err);
      throw err;
    }
    if (missing.has(file)) changed(file);
    try { if (!matchesStamp(file,before)) changed(file); }
    catch (err) { changed(file,err); }
    if (before && !overflow.has(file) && saved.size < entries && used + data.length <= bytes) {
      saved.set(file,{data:Buffer.from(data), stamp:before});
      used += data.length;
      tel.count("input.fills",1);
    } else {
      // No bytes are reused here. Keep a bounded-size witness per lookup.
      const signature = [before,digest(data)];
      if (overflow.has(file) && !same(overflow.get(file),signature)) changed(file);
      overflow.set(file,signature);
    }
    return encoding ? data.toString(encoding) : data;
  }

  // Adapt a synchronous loader that owns its own decoding (BOMs, UTF-16 etc).
  // The original API is restored even if it throws or swallows an IO error.
  function wrap(loader) {
    return function(...args) {
      if (closed) throw new Error("closed input batch");
      const prior = fs.readFileSync;
      fs.readFileSync = read;
      try {
        const result = Reflect.apply(loader,this,args);
        if (result && typeof result.then === "function") changed("asynchronous input loader");
        return result;
      }
      finally { fs.readFileSync = prior; }
    };
  }

  function finish() {
    if (closed) throw new Error("closed input batch");
    closed = true;
    if (failure) throw failure;
    tel.span("input.validate", () => {
      tel.count("input.lookup_observations",observations.length+repeated);
      tel.count("input.lookup_repeated",repeated);
      tel.span("input.validate-lookups", () => {
        let checked = 0;
        try {
          for (const [name,lookup,expected,file] of observations) {
            try {
              if (file === undefined) {
                if (!same(snapshot(lookup()),expected)) changed(name);
              } else if (Reflect.apply(lookup,null,[file]) !== expected) changed(name+" "+file);
            } catch (err) { changed(file === undefined ? name : name+" "+file,err); }
            checked++;
          }
        } finally { tel.count("input.lookup_rechecks",checked); }
      });
      for (const [file,code] of missing) {
        try { physical(file); }
        catch (err) {
          if (err.code !== code) changed(file,err);
          tel.count("input.negative_rechecks",1);
          continue;
        }
        changed(file);
      }
      for (const [file,signature] of overflow) {
        tel.count("input.overflow_rechecks",1);
        try { if (!same(signature,[stamp(file),digest(physical(file))])) changed(file); }
        catch (err) { changed(file,err); }
      }
      for (const file of saved.keys()) {
        recheck(file,saved.get(file));
        tel.count("input.rechecks",1);
      }
    });
    saved.clear(); missing.clear(); overflow.clear(); observations.length = 0;
  }
  return {read, fresh, wrap, observe, lookup, pathPredicate, finish};
}

// A consumer may need intermediate results from earlier units in the batch.
// Keep these private until all rechecks have passed, even on a hard kill.
function outputs(root,{replace=false}={}) {
  const dir = fs.mkdtempSync(path.join(root, ".pending-"));
  const destinations = new Map();
  let verified, failure, closed = false;
  function output(name) {
    if (closed || verified) throw new Error("closed batch output");
    if (!name || path.basename(name) !== name || name === "." || name === "..")
      throw new Error("invalid batch output");
    const file = path.join(dir,name);
    destinations.set(file,path.join(root,name));
    return file;
  }
  function visible(file) {
    if (fs.existsSync(file)) return file;
    return path.join(root,path.basename(file));
  }
  // Some destinations are optional (for example an empty refusal list).
  // Verify the *actual* complete set before making any destination visible.
  function staged() {
    const names = fs.readdirSync(dir).sort();
    for (const name of names) {
      const file = path.join(dir,name);
      const stat = fs.lstatSync(file);
      if (!destinations.has(file) || !stat.isFile() || stat.nlink !== 1)
        throw new Error("unexpected batch output: "+name);
    }
    return names;
  }
  function publish(inputs) {
    if (closed) throw new Error("closed batch output");
    closed = true;
    if (failure) throw failure;
    inputs.finish();
    const names = staged();
    if (verified) {
      if (!same(names,[...verified.keys()])) throw new Error("reuse mismatch: output names");
      for (const name of names)
        if (verified.get(name) !== digest(fs.readFileSync(path.join(dir,name))))
          throw new Error("reuse mismatch: "+name);
    }
    // Check all target names before moving the first output. The caller
    // owns a fresh output directory. This is not a multi-file OS transaction.
    for (const name of names) {
      const existing = fs.lstatSync(path.join(root,name),{throwIfNoEntry:false});
      if (existing && !(replace && existing.isFile() && existing.nlink === 1))
        throw new Error("batch output already exists: "+name);
    }
    for (const name of names) {
      const file = path.join(dir,name);
      fs.renameSync(file,destinations.get(file));
    }
    fs.rmdirSync(dir);
  }
  function compare(other) {
    if (closed) throw new Error("closed batch output");
    try {
      const names = staged();
      const reference = outputDirs.get(other);
      if (!reference || reference === dir || !fs.lstatSync(reference).isDirectory())
        throw new Error("reuse mismatch: independent output required");
      if (!same(names,fs.readdirSync(reference).sort()))
        throw new Error("reuse mismatch: output names");
      const checked = new Map();
      for (const name of names) {
        const bytes = fs.readFileSync(path.join(dir,name));
        const control = path.join(reference,name);
        if (!fs.lstatSync(control).isFile() || !bytes.equals(fs.readFileSync(control)))
          throw new Error("reuse mismatch: "+name);
        checked.set(name,digest(bytes));
      }
      verified = checked;
    } catch (err) {
      failure ??= new Error("reuse mismatch: failed output comparison",{cause:err});
      throw err;
    }
  }
  const sink = {output,visible,publish,compare,dir};
  outputDirs.set(sink,dir);
  return sink;
}
module.exports = {batch, outputs};
