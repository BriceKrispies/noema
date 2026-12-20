"use strict";
// WG-7236. A synchronous, read-only input batch. Never use this view for a
// live editor, an integrity check or an output. Keep the decoder in the caller.
const fs = require("node:fs");
const path = require("node:path");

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
  const digest = data => require("node:crypto").createHash("sha256").update(data).digest("hex");
  const same = require("node:util").isDeepStrictEqual;
  // Track lookups independently of byte caching, including false and empty
  // answers. Only synchronous read-only queries may be replayed.
  function observe(name, lookup) {
    if (closed) throw new Error("closed input batch");
    try {
      const value = lookup();
      observations.push([name,lookup,typeof value === "object" ? structuredClone(value) : value,undefined]);
      return value;
    } catch (err) {
      // A consumer can catch an exception and turn it into a negative answer.
      failure ??= new Error("input lookup failed: "+name,{cause:err});
      throw err;
    }
  }
  // A synchronous, deterministic path predicate from one reader. Keep each
  // invocation live, including negative answers. Equal observations impose
  // one final obligation per exact path within this wrapper only. A mismatch
  // poisons the batch even when a caller catches it or restores the path.
  let repeated = 0;
  function pathPredicate(name, lookup) {
    const seen = new Map();
    return function(file) {
      if (closed) throw new Error("closed input batch");
      if (arguments.length !== 1 || typeof file !== "string" || !path.isAbsolute(file))
        return observe(name,()=>lookup(...arguments));
      let value;
      try {
        value = lookup(file);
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
        observations.push([name,lookup,value,file]);
      }
      return value;
    };
  }
  const physical = fs.readFileSync;
  let used = 0, failure, closed = false;

  function changed(file, cause) {
    failure ??= new Error("input changed during batch: " + file, {cause});
    throw failure;
  }

  // Verification always crosses the original filesystem boundary, including
  // its path, permission and sharing checks. Metadata alone never certifies bytes.
  function fresh(file) {
    const e = saved.get(file);
    if (!e) return read(file);
    try {
      const data = physical(file);
      if (!matchesStamp(file,e.stamp) || !data.equals(e.data)) changed(file);
      return data;
    } catch (err) { changed(file,err); }
  }

  function read(file, options) {
    if (closed) throw new Error("closed input batch");
    if (typeof file !== "string" || !path.isAbsolute(file) ||
        (options !== undefined && options !== null && options !== "utf8"))
      return physical(file, options);
    const e = saved.get(file);
    if (e) return tel.span("input.reuse", () => {
      tel.attr("path",file);
      try {
        fs.accessSync(file, fs.constants.R_OK);
        if (!matchesStamp(file,e.stamp)) changed(file);
      } catch (err) { changed(file,err); }
      tel.count("input.hits",1);
      tel.count("input.bytes_reused",e.data.length);
      return options === "utf8" ? e.data.toString("utf8") : Buffer.from(e.data);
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
    return options === "utf8" ? data.toString("utf8") : data;
  }

  // Adapt a synchronous loader that owns its own decoding (BOMs, UTF-16 etc).
  // The original API is restored even if it throws or swallows an IO error.
  function wrap(loader) {
    return function(...args) {
      const prior = fs.readFileSync;
      fs.readFileSync = read;
      try { return Reflect.apply(loader,this,args); }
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
                if (!same(lookup(),expected)) changed(name);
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
        fresh(file);
        tel.count("input.rechecks",1);
      }
    });
    saved.clear(); missing.clear(); overflow.clear(); observations.length = 0;
  }
  return {read, fresh, wrap, observe, pathPredicate, finish};
}

// A consumer may need intermediate results from earlier units in the batch.
// Keep these private until all rechecks have passed, even on a hard kill.
function outputs(root) {
  const dir = fs.mkdtempSync(path.join(root, ".pending-"));
  const destinations = new Map();
  function output(name) {
    if (path.basename(name) !== name || name === "." || name === "..")
      throw new Error("invalid batch output");
    const file = path.join(dir,name);
    destinations.set(file,path.join(root,name));
    return file;
  }
  function visible(file) {
    if (fs.existsSync(file)) return file;
    return path.join(root,path.basename(file));
  }
  function publish(inputs) {
    inputs.finish();
    for (const [file, target] of destinations)
      if (fs.existsSync(file)) fs.renameSync(file,target);
    fs.rmdirSync(dir);
  }
  function compare(other) {
    const names = fs.readdirSync(dir).sort();
    if (!require("node:util").isDeepStrictEqual(names,fs.readdirSync(other.dir).sort()))
      throw new Error("reuse mismatch: output names");
    for (const name of names)
      if (!fs.readFileSync(path.join(dir,name)).equals(fs.readFileSync(path.join(other.dir,name))))
        throw new Error("reuse mismatch: "+name);
  }
  return {output,visible,publish,compare,dir};
}
module.exports = {batch, outputs};
