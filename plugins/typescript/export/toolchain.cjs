"use strict";
// The TypeScript compiler a repository declares (WG-6726): resolve its version, and give the checker export that exact
// compiler from a verified, content-addressed store. See plugins/typescript/TOOLCHAIN.md.
//
//   node toolchain.cjs resolve --repo DIR --project DIR --pinned DIR --out FILE [--telemetry=PATH --telemetry-run=ID]
//       writes FILE (JSON): tslib (the directory holding typescript.js), version, source, integrity, tarball, entry;
//       source "pinned" when the repository declares no TypeScript (then tslib is --pinned and nothing is fetched)
//   node toolchain.cjs resolve-batch --repo DIR --pinned DIR --list FILE
//       the same for each line KEY<TAB>PROJECT<TAB>OUT of FILE, in one process; prints KEY<TAB>TSLIB or KEY<TAB>REFUSED<TAB>why
//   node toolchain.cjs list            the verified store entries
//   node toolchain.cjs clear [VERSION] remove store entries (all, or those of one version)
//
// The declared version: the nearest lockfile between the project and the repository root (pnpm-lock.yaml,
// package-lock.json, yarn.lock), else the nearest package.json that names typescript with an exact version.
// A declaration this cannot read exactly (a range with no lockfile, two candidates) is refused by name.
//
// A store miss downloads once from the official npm registry and is refused by name unless: the registry's integrity
// equals the lockfile's; the tarball's sha512 equals that integrity and its sha1 the registry's shasum; at least one
// registry signature verifies against npm's published registry keys; and Windows Defender finds no threat in the
// tarball or the unpacked entry. Nothing is installed and no script of the package runs: the tarball is unpacked by
// this file. An entry is written beside its final name and renamed into place only when all of that held; a later use
// rehashes every file against the entry's record before handing it out.
const fs = require("fs");
const path = require("path");
const crypto = require("crypto");
const https = require("https");
const zlib = require("zlib");
const cp = require("child_process");
const tel = require("./telemetry.cjs");

const REGISTRY = "https://registry.npmjs.org";
const DEFENDER = "C:\\Program Files\\Windows Defender\\MpCmdRun.exe";
const NAME = "typescript";

class Refusal extends Error {
  constructor(name, detail) { super(`${name}: ${detail}`); this.refusal = name; }
}

function flag(name, dflt) {
  const i = process.argv.indexOf(name);
  if (i < 0 || i + 1 >= process.argv.length) {
    if (dflt !== undefined) return dflt;
    throw new Error("missing " + name);
  }
  return process.argv[i + 1];
}

function storeRoot() {
  const la = process.env.LOCALAPPDATA;
  if (!la) throw new Error("LOCALAPPDATA is not set");
  return path.join(la, "Noema", "toolchains", "npm", NAME);
}

// ---- the declared version -------------------------------------------------------------------------------------

const exactVersion = /^=?v?(\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?)$/;

/** The directories from `project` up to `repo`, nearest first. */
function dirsUp(project, repo) {
  const out = [];
  let d = path.resolve(project);
  const top = path.resolve(repo);
  for (;;) {
    out.push(d);
    if (d.toLowerCase() === top.toLowerCase()) break;
    const up = path.dirname(d);
    if (up === d) break;
    d = up;
  }
  return out;
}

/** pnpm-lock.yaml (lockfile v5 to v9): the importer of the project's package (else the root importer), its resolved
 * typescript version, and that package's integrity. Line-based: the lockfile's layout is fixed by pnpm. */
function fromPnpm(file, importerKeys) {
  const lines = fs.readFileSync(file, "utf8").split(/\r?\n/);
  // a lockfile may hold several YAML documents (pnpm 11 and later put the package manager's own importers first), so
  // every importer block of that key is read
  const heads = (key) => lines.flatMap((l, i) => (l === `  ${key}:` || l === `  '${key}':`) &&
    lines.slice(0, i).reverse().find((x) => /^\S/.test(x)) === "importers:" ? [i] : []);
  let version = null, importer = null;
  {
    for (const key of importerKeys) for (const head of heads(key)) {
      if (version) break;
      for (let i = head + 1; i < lines.length && (lines[i].startsWith("   ") || lines[i] === ""); i++) {
        if (/^      typescript:\s*$/.test(lines[i])) {
          for (let j = i + 1; j < lines.length && lines[j].startsWith("        "); j++) {
            const m = /^        version:\s*'?([^'\s(]+)/.exec(lines[j]);
            if (m) { version = m[1]; break; }
          }
        } else {
          const m = /^      typescript:\s*'?([^'\s(]+)/.exec(lines[i]);
          if (m && /^\d/.test(m[1])) version = m[1];
        }
        if (version) break;
      }
      if (version) { importer = key; break; }
    }
  }
  if (!version) return null;
  const keys = [`  typescript@${version}:`, `  /typescript@${version}:`, `  /typescript/${version}:`,
    `  'typescript@${version}':`, `  '/typescript@${version}':`];
  const at = lines.findIndex((l) => keys.includes(l));
  if (at < 0) throw new Refusal("ts.toolchain.lockfile-unreadable", `${file}: no package entry for typescript@${version}`);
  for (let i = at + 1; i < lines.length && lines[i].startsWith("   "); i++) {
    const m = /integrity:\s*([A-Za-z0-9+/=-]+)/.exec(lines[i]);
    if (m) return { version, integrity: m[1], source: `pnpm-lock.yaml (importer ${importer})` };
  }
  throw new Refusal("ts.toolchain.lockfile-unreadable", `${file}: typescript@${version} has no integrity`);
}

function fromNpm(file) {
  const j = JSON.parse(fs.readFileSync(file, "utf8"));
  const p = (j.packages && j.packages["node_modules/typescript"]) || (j.dependencies && j.dependencies.typescript);
  if (!p) return null;
  if (!p.version || !p.integrity) throw new Refusal("ts.toolchain.lockfile-unreadable", `${file}: typescript has no version or integrity`);
  return { version: p.version, integrity: p.integrity, source: "package-lock.json" };
}

function fromYarn(file) {
  const text = fs.readFileSync(file, "utf8");
  const found = [];
  for (const block of text.split(/\r?\n(?=\S)/)) {
    const head = block.split(/\r?\n/)[0];
    if (!/^"?typescript@/.test(head)) continue;
    const v = /\n\s+version:?\s+"?([^"\s]+)"?/.exec(block);
    const g = /\n\s+(?:integrity|checksum):?\s+"?([^"\s]+)"?/.exec(block);
    if (v) found.push({ version: v[1], integrity: g ? g[1] : null });
  }
  if (found.length === 0) return null;
  const versions = new Set(found.map((f) => f.version));
  if (versions.size > 1) throw new Refusal("ts.toolchain.ambiguous", `${file}: several typescript versions (${[...versions].join(", ")})`);
  if (!found[0].integrity || !found[0].integrity.startsWith("sha512-"))
    throw new Refusal("ts.toolchain.lockfile-unreadable", `${file}: typescript@${found[0].version} has no sha512 integrity`);
  return { version: found[0].version, integrity: found[0].integrity, source: "yarn.lock" };
}

// bun.lock (text form, JSON with trailing commas): the workspace's own `<name>/typescript` entry of `packages`, which bun
// writes when that workspace needs another version than the hoisted one, else the hoisted `typescript` entry.
function fromBun(file, workspace) {
  let j;
  try { j = JSON.parse(fs.readFileSync(file, "utf8").replace(/,(\s*[}\]])/g, "$1")); }
  catch (e) { throw new Refusal("ts.toolchain.lockfile-unreadable", `${file}: ${e.message}`); }
  const pkgs = j.packages || {};
  const ws = (j.workspaces || {})[workspace];
  const own = ws && ws.name ? pkgs[`${ws.name}/typescript`] : undefined;
  const key = own ? `${ws.name}/typescript` : "typescript";
  const e = own || pkgs.typescript;
  if (!e) return null;
  const m = Array.isArray(e) && typeof e[0] === "string" ? /^typescript@(.+)$/.exec(e[0]) : null;
  const integrity = Array.isArray(e) ? e.find((x) => typeof x === "string" && x.startsWith("sha512-")) : null;
  if (!m || !integrity) throw new Refusal("ts.toolchain.lockfile-unreadable", `${file}: ${key} has no version or sha512 integrity`);
  return { version: m[1], integrity, source: `bun.lock (${key})` };
}

function fromPackageJson(file) {
  const j = JSON.parse(fs.readFileSync(file, "utf8"));
  const spec = (j.devDependencies && j.devDependencies.typescript) || (j.dependencies && j.dependencies.typescript);
  if (!spec) return null;
  const m = exactVersion.exec(spec.trim());
  if (!m) throw new Refusal("ts.toolchain.range-without-lockfile", `${file} declares typescript ${spec}, a range, and no lockfile fixes it`);
  return { version: m[1], integrity: null, source: "package.json" };
}

/** The declaration: the nearest lockfile, else the nearest package.json naming typescript, else null. */
function declared(project, repo) {
  const dirs = dirsUp(project, repo);
  const pkgDir = dirs.find((d) => fs.existsSync(path.join(d, "package.json")));
  for (const d of dirs) {
    const rel = pkgDir ? path.relative(d, pkgDir).split(path.sep).join("/") : "";
    const importers = rel && !rel.startsWith("..") ? [rel, "."] : ["."];
    const pnpm = path.join(d, "pnpm-lock.yaml"), npm = path.join(d, "package-lock.json"), yarn = path.join(d, "yarn.lock"), bun = path.join(d, "bun.lock");
    if (fs.existsSync(pnpm)) { const r = fromPnpm(pnpm, importers); if (r) return { ...r, file: pnpm }; }
    if (fs.existsSync(npm)) { const r = fromNpm(npm); if (r) return { ...r, file: npm }; }
    if (fs.existsSync(yarn)) { const r = fromYarn(yarn); if (r) return { ...r, file: yarn }; }
    if (fs.existsSync(bun)) { const r = fromBun(bun, rel); if (r) return { ...r, file: bun }; }
  }
  for (const d of dirs) {
    const pj = path.join(d, "package.json");
    if (fs.existsSync(pj)) { const r = fromPackageJson(pj); if (r) return { ...r, file: pj }; }
  }
  return null;
}

// ---- the store ------------------------------------------------------------------------------------------------

function sha512b64(buf) { return "sha512-" + crypto.createHash("sha512").update(buf).digest("base64"); }
function entryName(version, integrity) {
  const hex = Buffer.from(integrity.replace(/^sha512-/, ""), "base64").toString("hex").slice(0, 16);
  return `${version}+${hex}`;
}

function walkFiles(dir, base = dir, out = []) {
  for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
    const p = path.join(dir, e.name);
    if (e.isDirectory()) walkFiles(p, base, out);
    else out.push(path.relative(base, p).split(path.sep).join("/"));
  }
  return out.sort();
}

function hashTree(dir) {
  const files = {};
  for (const rel of walkFiles(dir)) files[rel] = crypto.createHash("sha256").update(fs.readFileSync(path.join(dir, rel))).digest("hex");
  return files;
}

/** A verified entry, or null when the store has none. An entry whose files differ from its record is refused. */
function lookup(version, integrity) {
  const dir = path.join(storeRoot(), entryName(version, integrity));
  const rec = path.join(dir, "entry.json");
  if (!fs.existsSync(rec)) return null;
  const entry = JSON.parse(fs.readFileSync(rec, "utf8"));
  if (entry.version !== version || entry.integrity !== integrity)
    throw new Refusal("ts.toolchain.store-mismatch", `${dir}: the entry records ${entry.version} ${entry.integrity}`);
  const id = tel.begin("ts.toolchain.store.check");
  const now = hashTree(path.join(dir, "package"));
  tel.attr("files", Object.keys(now).length);
  tel.end(id);
  const want = entry.files;
  const names = new Set([...Object.keys(now), ...Object.keys(want)]);
  for (const n of names) if (now[n] !== want[n])
    throw new Refusal("ts.toolchain.store-changed", `${dir}: ${n} differs from the entry's record (clear the entry: node toolchain.cjs clear ${version})`);
  return { dir, entry };
}

// ---- the registry ---------------------------------------------------------------------------------------------

let requests = 0;
function get(url, redirects = 5) {
  requests++;
  tel.count("ts.toolchain.network_requests", 1);
  return new Promise((resolve, reject) => {
    https.get(url, { headers: { "user-agent": "noema-toolchain", accept: "application/json, application/octet-stream" } }, (res) => {
      if (res.statusCode >= 300 && res.statusCode < 400 && res.headers.location && redirects > 0) {
        res.resume();
        const next = new URL(res.headers.location, url);
        if (next.protocol !== "https:" || next.hostname !== "registry.npmjs.org")
          return reject(new Refusal("ts.toolchain.offsite-redirect", `${url} redirects to ${next}`));
        return get(next.toString(), redirects - 1).then(resolve, reject);
      }
      if (res.statusCode !== 200) { res.resume(); return reject(new Refusal("ts.toolchain.registry", `${url}: HTTP ${res.statusCode}`)); }
      const parts = [];
      res.on("data", (c) => parts.push(c));
      res.on("end", () => resolve(Buffer.concat(parts)));
      res.on("error", reject);
    }).on("error", reject);
  });
}

async function timedGet(what, url) {
  const id = tel.begin("ts.toolchain.fetch");
  tel.attr("what", what);
  try {
    const b = await get(url);
    tel.attr("bytes", b.length);
    return b;
  } finally { tel.end(id); }
}

/** npm registry signatures: ECDSA over `name@version:integrity`, checked with the registry's published keys. */
function verifySignatures(meta, keys) {
  const sigs = (meta.dist && meta.dist.signatures) || [];
  if (sigs.length === 0) throw new Refusal("ts.toolchain.unsigned", `${NAME}@${meta.version}: the registry offers no signature`);
  const msg = Buffer.from(`${meta.name}@${meta.version}:${meta.dist.integrity}`);
  for (const s of sigs) {
    const k = keys.find((x) => x.keyid === s.keyid);
    if (!k) continue;
    const key = crypto.createPublicKey({ key: Buffer.from(k.key, "base64"), format: "der", type: "spki" });
    if (crypto.verify("sha256", msg, key, Buffer.from(s.sig, "base64"))) return s.keyid;
  }
  throw new Refusal("ts.toolchain.bad-signature", `${NAME}@${meta.version}: no registry signature verifies`);
}

/** Windows Defender on a file or directory: refused by name unless it reports no threat. */
function defender(target) {
  const id = tel.begin("ts.toolchain.defender");
  try {
    const r = cp.spawnSync(DEFENDER, ["-Scan", "-ScanType", "3", "-File", target, "-DisableRemediation"], { encoding: "utf8" });
    const text = `${r.stdout || ""}${r.stderr || ""}`.trim();
    if (r.error) throw new Refusal("ts.toolchain.defender-unavailable", `${target}: ${r.error.message}`);
    if (r.status !== 0 || !/found no threats/i.test(text))
      throw new Refusal("ts.toolchain.defender-threat", `${target}: exit ${r.status}: ${text.split(/\r?\n/).slice(-3).join(" ")}`);
    return text.split(/\r?\n/).filter((l) => /found no threats/i.test(l)).join(" ");
  } finally { tel.end(id); }
}

/** Unpack an npm tarball (gzip, ustar with pax and GNU long names) under `dest`: regular files and directories only,
 * every path inside `package/`; anything else (links, devices, a path that leaves the package) is refused. */
function untar(gz, dest) {
  const buf = zlib.gunzipSync(gz);
  let off = 0, longName = null, paxPath = null, n = 0;
  const str = (b) => { const z = b.indexOf(0); return b.subarray(0, z < 0 ? b.length : z).toString("utf8"); };
  while (off + 512 <= buf.length) {
    const h = buf.subarray(off, off + 512);
    if (h.every((x) => x === 0)) break;
    const size = parseInt(str(h.subarray(124, 136)).trim() || "0", 8);
    const type = String.fromCharCode(h[156] || 48);
    const body = buf.subarray(off + 512, off + 512 + size);
    off += 512 + Math.ceil(size / 512) * 512;
    if (type === "x") {
      for (const rec of body.toString("utf8").split("\n")) { const m = /^\d+ path=(.*)$/.exec(rec); if (m) paxPath = m[1]; }
      continue;
    }
    if (type === "g") continue;
    if (type === "L") { longName = str(body); continue; }
    const prefix = str(h.subarray(345, 500));
    let name = paxPath || longName || (prefix ? prefix + "/" : "") + str(h.subarray(0, 100));
    paxPath = null; longName = null;
    name = name.replace(/\\/g, "/");
    const parts = name.split("/").filter((p) => p !== "" && p !== ".");
    if (/^[A-Za-z]:/.test(name) || name.startsWith("/") || parts.includes("..") || parts[0] !== "package")
      throw new Refusal("ts.toolchain.bad-tarball", `entry ${JSON.stringify(name)} leaves the package`);
    const target = path.join(dest, ...parts);
    if (type === "5") { fs.mkdirSync(target, { recursive: true }); continue; }
    if (type !== "0" && type !== "\0") throw new Refusal("ts.toolchain.bad-tarball", `entry ${name} has type ${JSON.stringify(type)}`);
    fs.mkdirSync(path.dirname(target), { recursive: true });
    fs.writeFileSync(target, body, { flag: "wx" });
    n++;
  }
  return n;
}

/** Download, verify and store `version` (integrity `want`, null when only package.json declares it). */
async function fetchVerified(version, want, decl) {
  const meta = JSON.parse((await timedGet("packument", `${REGISTRY}/${NAME}/${version}`)).toString("utf8"));
  if (meta.name !== NAME || meta.version !== version) throw new Refusal("ts.toolchain.registry", `the registry answered ${meta.name}@${meta.version}`);
  const integrity = meta.dist && meta.dist.integrity;
  if (!integrity || !integrity.startsWith("sha512-")) throw new Refusal("ts.toolchain.registry", `${NAME}@${version}: no sha512 integrity in the registry`);
  if (want && want !== integrity)
    throw new Refusal("ts.toolchain.integrity-mismatch", `${NAME}@${version}: the lockfile says ${want}, the registry ${integrity}`);
  const hit = lookup(version, integrity);
  if (hit) return { ...hit, fetched: false };
  const keys = JSON.parse((await timedGet("keys", `${REGISTRY}/-/npm/v1/keys`)).toString("utf8")).keys || [];
  const keyid = verifySignatures(meta, keys);
  const tarUrl = meta.dist.tarball;
  if (!tarUrl.startsWith(`${REGISTRY}/`)) throw new Refusal("ts.toolchain.offsite-tarball", tarUrl);
  const tgz = await timedGet("tarball", tarUrl);
  if (sha512b64(tgz) !== integrity) throw new Refusal("ts.toolchain.integrity-mismatch", `${tarUrl}: the tarball's sha512 is not ${integrity}`);
  if (meta.dist.shasum && crypto.createHash("sha1").update(tgz).digest("hex") !== meta.dist.shasum)
    throw new Refusal("ts.toolchain.integrity-mismatch", `${tarUrl}: the tarball's sha1 is not the registry's shasum`);
  const root = storeRoot();
  fs.mkdirSync(root, { recursive: true });
  const final = path.join(root, entryName(version, integrity));
  const stage = `${final}.staging-${process.pid}-${crypto.randomBytes(4).toString("hex")}`;
  fs.mkdirSync(stage);
  try {
  const tgzPath = path.join(stage, `${NAME}-${version}.tgz`);
  fs.writeFileSync(tgzPath, tgz);
  const scanTarball = defender(tgzPath);
  const uid = tel.begin("ts.toolchain.unpack");
  const nfiles = untar(tgz, stage);
  tel.attr("files", nfiles);
  tel.end(uid);
  const scanUnpacked = defender(path.join(stage, "package"));
  if (!fs.existsSync(path.join(stage, "package", "lib", "typescript.js")))
    throw new Refusal("ts.toolchain.bad-tarball", `${NAME}@${version} has no lib/typescript.js`);
  const att = meta.dist.attestations;
  const entry = {
    name: NAME, version, integrity, shasum: meta.dist.shasum, tarball: tarUrl,
    declared: { source: decl.source, file: decl.file },
    signature: { keyid, verified: true },
    provenance: att ? { offered: att.url, verified: false, note: "Sigstore attestations are recorded, not verified" } : { offered: null },
    defender: { tarball: scanTarball, unpacked: scanUnpacked },
    fetched: new Date().toISOString(),
    files: hashTree(path.join(stage, "package")),
  };
  fs.writeFileSync(path.join(stage, "entry.json"), JSON.stringify(entry, null, 1) + "\n");
  try { fs.renameSync(stage, final); }
  catch (e) { if (!fs.existsSync(path.join(final, "entry.json"))) throw e; /* another run stored it first */ }
  } finally {
    // a refused or interrupted download leaves nothing: the staging directory is this run's own
    if (fs.existsSync(stage)) fs.rmSync(stage, { recursive: true, force: true });
  }
  return { ...lookup(version, integrity), fetched: true };
}

/** The compiler of one project: its declaration, and the verified store entry (fetched on a miss). */
async function resolveOne(repo, project, pinned) {
  const root = tel.begin("ts.toolchain.resolve");
  try {
    const decl = tel.span("ts.toolchain.declared", () => declared(project, repo));
    if (!decl) return { tslib: path.resolve(pinned), version: null, source: "pinned", integrity: null, tarball: null, entry: null };
    tel.attr("declared", `${decl.version} ${decl.source}`);
    let got = decl.integrity ? lookup(decl.version, decl.integrity) : null;
    if (got) tel.attr("store", "hit");
    else { got = await fetchVerified(decl.version, decl.integrity, decl); tel.attr("store", got.fetched ? "fetched" : "hit"); }
    return { tslib: path.join(got.dir, "package", "lib"), version: decl.version, source: decl.source,
      integrity: got.entry.integrity, tarball: got.entry.tarball, entry: got.dir };
  } finally { tel.attr("network_requests", requests); tel.end(root); }
}

async function resolve() {
  const repo = flag("--repo"), project = flag("--project"), pinned = flag("--pinned"), out = flag("--out");
  const result = await resolveOne(repo, project, pinned);
  fs.writeFileSync(out, JSON.stringify(result, null, 1) + "\n");
  process.stdout.write(`TSLIB ${result.tslib}\nVERSION ${result.version || "pinned"}\nSOURCE ${result.source}\nNETWORK ${requests}\n`);
}

// One process for many projects: each line of --list is KEY<TAB>PROJECT<TAB>OUT, resolved exactly as `resolve` does
// (nothing is shared between lines). Prints KEY<TAB>TSLIB, or KEY<TAB>REFUSED<TAB>reason and goes on.
async function resolveBatch() {
  const repo = flag("--repo"), pinned = flag("--pinned"), list = flag("--list");
  for (const line of fs.readFileSync(list, "utf8").split(/\r?\n/)) {
    if (!line) continue;
    const [key, project, out] = line.split("\t");
    try {
      const result = await resolveOne(repo, project, pinned);
      fs.writeFileSync(out, JSON.stringify(result, null, 1) + "\n");
      process.stdout.write(`${key}\t${result.tslib}\n`);
    } catch (e) {
      if (!e.refusal) throw e;
      tel.count(`ts.toolchain.refusal ${e.refusal}`, 1);
      process.stdout.write(`${key}\tREFUSED\t${e.message}\n`);
    }
  }
}

function list() {
  const root = storeRoot();
  if (!fs.existsSync(root)) return;
  for (const d of fs.readdirSync(root).sort()) {
    const rec = path.join(root, d, "entry.json");
    if (fs.existsSync(rec)) { const e = JSON.parse(fs.readFileSync(rec, "utf8")); process.stdout.write(`${e.version} ${e.integrity} ${path.join(root, d)}\n`); }
    else process.stdout.write(`incomplete ${path.join(root, d)}\n`);
  }
}

function clear() {
  const root = storeRoot();
  if (!fs.existsSync(root)) return;
  const only = process.argv[3];
  for (const d of fs.readdirSync(root)) {
    if (only && !d.startsWith(`${only}+`)) continue;
    fs.rmSync(path.join(root, d), { recursive: true, force: true });
    process.stdout.write(`removed ${path.join(root, d)}\n`);
  }
}

const cmd = process.argv[2];
(async () => {
  try {
    if (cmd === "resolve") await resolve();
    else if (cmd === "resolve-batch") await resolveBatch();
    else if (cmd === "list") list();
    else if (cmd === "clear") clear();
    else { process.stderr.write("usage: node toolchain.cjs resolve|resolve-batch|list|clear ...\n"); process.exitCode = 2; }
  } catch (e) {
    if (e.refusal) tel.count(`ts.toolchain.refusal ${e.refusal}`, 1);
    process.stderr.write(`toolchain: ${e.message}\n`);
    process.exitCode = 1;
  } finally { tel.flush(); }
})();
