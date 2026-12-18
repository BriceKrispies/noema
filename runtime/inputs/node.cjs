"use strict";
// WG-7236. A synchronous, read-only input batch. Never use this view for a
// live editor, an integrity check or an output. Keep the decoder in the caller.
const fs = require("node:fs");
const path = require("node:path");

function stamp(file) {
  const s = fs.statSync(file, {bigint:true});
  if (!s.isFile() || !s.ino) return null;
  return [s.dev,s.ino,s.size,s.birthtimeNs,s.ctimeNs,s.mtimeNs,s.mode].join("/");
}

function batch(tel, {bytes = 128 * 1024 * 1024, entries = 32768} = {}) {
  const saved = new Map();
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
    if (!e) return physical(file);
    try {
      const data = physical(file);
      if (stamp(file) !== e.stamp || !data.equals(e.data)) changed(file);
      e.pending = false;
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
        if (stamp(file) !== e.stamp) changed(file);
      } catch (err) { changed(file,err); }
      e.pending = true;
      tel.count("input.hits",1);
      tel.count("input.bytes_reused",e.data.length);
      return options === "utf8" ? e.data.toString("utf8") : Buffer.from(e.data);
    });

    // Failure, special files, oversized entries and cache pressure fall back
    // to normal reads. Never cache an absence or evict pending evidence.
    if (saved.size >= entries || used >= bytes) return physical(file,options);
    let before;
    try { before = stamp(file); } catch (_) { return physical(file,options); }
    if (!before) return physical(file,options);
    const data = physical(file);
    if (used + data.length <= bytes) {
      try { if (stamp(file) !== before) changed(file); }
      catch (err) { changed(file,err); }
      saved.set(file,{data:Buffer.from(data), stamp:before, pending:false});
      used += data.length;
      tel.count("input.fills",1);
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
      for (const [file,e] of saved) if (e.pending) {
        fresh(file);
        tel.count("input.rechecks",1);
      }
    });
    saved.clear();
  }
  return {read, fresh, wrap, finish};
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
  return {output,visible,publish};
}
module.exports = {batch, outputs};
