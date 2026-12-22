"use strict";
// WG-7328. Resolve against a source-relative ESM image, independently of TS.
// No node_modules search, inferred workspace mapping, project code execution,
// extension fallback or tsconfig paths. A caller can explicitly configure an
// exact, project-root import map. Otherwise honor package self references
// and #imports in the nearest package scope of the emitted module.
const fs = require("node:fs");
const path = require("node:path");
const crypto = require("node:crypto");
const {isBuiltin} = require("node:module");
const assert = require("node:assert/strict");
const digest = bytes => crypto.createHash("sha256").update(bytes).digest("hex");
const own = (o,k) => Object.prototype.hasOwnProperty.call(o,k);
const object = o => o && typeof o === "object" && !Array.isArray(o);
const segment = s => /^[\w@+.$-]+$/.test(s) && ![".","..","node_modules"].includes(s.toLowerCase());
const clean = s => typeof s === "string" && s.split("/").every(segment);
const local = s => typeof s === "string" && s.startsWith("./") && clean(s.slice(2));
const bare = s => clean(s) && !s.startsWith(".") && !s.startsWith("@/") ||
  s.startsWith("#") && clean(s.slice(1));
function emitted(file) {
  if (!clean(file) || !/\.m?ts$/.test(file) || /\.d\.m?ts$/.test(file)) return;
  return file.replace(/\.mts$/, ".mjs").replace(/\.ts$/, ".js");
}
function exactMap(doc) {
  assert(object(doc) && Object.keys(doc).every(k=>k==="imports" || k==="scopes"),"unsupported import map");
  const scopes = own(doc,"scopes") ? doc.scopes : {};
  assert(object(scopes));
  function entries(table) {
    assert(object(table));
    for (const [k,v] of Object.entries(table)) {
      assert(bare(k) || local(k),"unsupported import map key");
      assert(v===null || local(v) && /\.m?js$/.test(v),"unsupported import map target");
    }
    return table;
  }
  const imports = own(doc,"imports") ? entries(doc.imports) : {};
  const keys = Object.keys(scopes).sort((a,b)=>b.length-a.length);
  for (const key of keys) {
    assert(key.endsWith("/") && local(key.slice(0,-1)), "unsupported import map scope");
    entries(scopes[key]);
  }
  return (file,spec) => {
    for (const key of keys)
      if (("./"+file).startsWith(key) && own(scopes[key],spec)) return {scope:key,to:scopes[key][spec]};
    if (own(imports,spec)) return {scope:"./",to:imports[spec]};
  };
}

// Deliberately support a strict subset of Node package targets. Unknown
// conditions, patterns, fallbacks and redirects never select a provider.
function conditional(value) {
  if (!object(value)) return local(value) ? value : undefined;
  for (const [k,v] of Object.entries(value)) {
    if (["node","import","default"].includes(k)) return conditional(v);
    if (!["types","require","browser"].includes(k)) return;
  }
}
function target(pkg,spec) {
  if (spec.startsWith("#")) {
    if (object(pkg.imports) && own(pkg.imports,spec)) return conditional(pkg.imports[spec]);
    return;
  }
  if (isBuiltin(spec) || !pkg.name || !clean(pkg.name) || !own(pkg,"exports")) return;
  const name = pkg.name;
  if (!(name[0]==="@" ? /^@[^/]+\/[^/]+$/ : !name.includes("/"))) return;
  if (spec!==name && !spec.startsWith(name+"/")) return;
  const key = spec===name ? "." : "."+spec.slice(name.length);
  const ex = pkg.exports;
  if (object(ex) && Object.keys(ex).some(k=>k.startsWith("."))) {
    if (Object.keys(ex).every(k=>k.startsWith(".")) && own(ex,key)) return conditional(ex[key]);
  } else if (key===".") return conditional(ex);
}
function loader(root,mapName) {
  assert(root && path.isAbsolute(root),"missing runtime project root");
  const policy = {version:1,mode:"source-relative-esm",conditions:["node","import","default"]};
  let lookup;
  if (mapName!=null) {
    assert(/^[\w.-]+\.json$/.test(mapName),"expected a project-root import map filename");
    const bytes=fs.readFileSync(path.join(root,mapName));
    lookup=exactMap(JSON.parse(bytes.toString("utf8")));
    policy.map={name:mapName,sha:digest(bytes)};
  }
  function scope(file) {
    for (let dir=path.posix.dirname(file);;dir=path.posix.dirname(dir)) {
      const name=path.posix.join(dir,"package.json");
      let bytes;
      try { bytes=fs.readFileSync(path.join(root,name)); }
      catch (e) {
        if (e.code!=="ENOENT") throw e;
        if (dir===".") return;
        continue;
      }
      let pkg;
      try { pkg=JSON.parse(bytes.toString("utf8")); }
      catch { return null; }
      if (object(pkg)) return {dir,name,sha:digest(bytes),pkg};
      return null;
    }
  }
  function resolve(file,spec,to) {
    const from=emitted(file), dest=emitted(to);
    if (!from || !dest) return;
    const relative=/^\.\.?\//.test(spec);
    if (!relative && !bare(spec)) return;
    // Source extensions can change in TypeScript's final module emit
    // after the erasure transform. Do not certify the pre-rewrite token.
    if (relative && /\.[cm]?tsx?$/i.test(spec)) return;
    if (relative && (!segment(spec.split("/").at(-1)) ||
        !spec.split("/").every(s=>s==="." || s===".." || segment(s)))) return;
    const url=relative ? path.posix.join(path.posix.dirname(from),spec) : null;
    const mapping=lookup?.(from,relative ? "./"+url : spec);
    if (relative && !mapping && url!==dest) return;
    const p=scope(from);
    if (p===null || (!from.endsWith(".mjs") && p?.pkg.type!=="module")) return;
    if (!relative && !mapping && (!p || !target(p.pkg,spec))) return;
    const q=scope(dest);
    if (q===null || (!dest.endsWith(".mjs") && q?.pkg.type!=="module")) return;
    const scopes=[p,q].map(s=>s ? [s.name,s.sha] : null);
    if (mapping) {
      if (mapping.to==="./"+dest) return {kind:"import-map",scope:mapping.scope,map:policy.map,scopes};
      return;
    }
    if (relative) return {kind:"relative-esm",scopes};
    const selected=target(p.pkg,spec);
    if (!selected || path.posix.join(p.dir,selected)!==dest) return;
    if (!q || q.name!==p.name || q.sha!==p.sha) return;
    return {kind:spec.startsWith("#") ? "package-imports" : "package-self",
      scope:p.name,sha:p.sha,selected};
  }
  return {resolve,policy};
}
module.exports={loader};
