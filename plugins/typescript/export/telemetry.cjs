"use strict";
// Telemetry for the Node side of the TypeScript ingest (WG-6711): spans, attributes, counters and gauges in the JSON Lines
// schema of docs/telemetry.md (version 1), so one profile merges them with the Lean tools' traces of the same run.
//
//   --telemetry=PATH       record to PATH (WG-6760: without it, a process of a run in the run journal records there)
//   --telemetry-run=ID     the run id written in the header, shared by every process of one run
//
// Times are nanoseconds since this process's start of recording (process.hrtime.bigint); the header's `epoch_ns` is
// the wall clock at t = 0, so traces of several processes line up. Records are written with a synchronous write at
// least every FLUSH_MS (checked at every record) and at exit, so a process killed at its wall or memory limit keeps its
// trace up to the last record written. A worker thread samples the process memory (rss) and CPU every SAMPLE_MS into
// PATH.sampler.jsonl, because the main thread is blocked inside long synchronous calls (createProgram, the checker).
const fs = require("fs");

const FLUSH_MS = 100;
const SAMPLE_MS = 100;

function argValue(prefix) {
  let v = null;
  for (const a of process.argv) if (a.startsWith(prefix)) v = a.slice(prefix.length);
  return v;
}

const path = argValue("--telemetry=");
let run = argValue("--telemetry-run=");

// WG-6760: without --telemetry=PATH, a process of a run recorded in the run journal joins that run: NOEMA_RUN_DIR (the
// folder the top-level process exported) gets this process's trace as its next NN-node.jsonl. A sandboxed process has
// NOEMA_JOURNAL=off and records only with an explicit path. A standalone process (no run) records nothing unless given a path.
// Reserves the file with an exclusive create, so two processes of one run never share a name.
function journalFile() {
  if (process.env.NOEMA_JOURNAL === "off") return null;
  const dir = process.env.NOEMA_RUN_DIR;
  if (!dir || !fs.existsSync(dir)) return null;
  let top = 0;
  for (const f of fs.readdirSync(dir)) {
    const m = /^(\d+)-.*\.jsonl$/.exec(f);
    if (m) top = Math.max(top, Number(m[1]));
  }
  for (let i = 1; i <= 64; i++) {
    const p = require("path").join(dir, String(top + i).padStart(2, "0") + "-node.jsonl");
    try {
      fs.closeSync(fs.openSync(p, "wx"));
      if (run === null) run = require("path").basename(dir);
      // the start line of this process in the run's peaks.log (no stop line: the owner reads the trace)
      try {
        fs.appendFileSync(require("path").join(dir, "peaks.log"),
          JSON.stringify({ file: require("path").basename(p), clean: false }) + "\n");
      } catch (_) {
        // best effort: the owner then summarises this trace from the file
      }
      return p;
    } catch (_) {
      // taken by another process of the run: try the next number
    }
  }
  return null;
}

const explicit = path !== null && path !== "";
const target = explicit ? path : journalFile();
const on = target !== null;

let fd = -1;
let t0 = 0n;
let buf = [];
let lastFlush = 0;
let nextId = 1;
const stack = [];
const tid = 1;

function now() {
  return process.hrtime.bigint() - t0;
}

function flush() {
  if (fd < 0 || buf.length === 0) return;
  fs.writeSync(fd, buf.join(""));
  buf = [];
  lastFlush = Date.now();
}

function put(rec) {
  buf.push(JSON.stringify(rec) + "\n");
  if (Date.now() - lastFlush >= FLUSH_MS || buf.length >= 4096) flush();
}

function header(kind) {
  const epoch = BigInt(Math.round((performance.timeOrigin + performance.now()) * 1e6));
  const h = { schema: "noema-telemetry", version: 1, unit: "ns", clock: "hrtime", pid: process.pid, epoch_ns: Number(epoch), process: kind };
  if (run !== null) h.run = run;
  return JSON.stringify(h) + "\n";
}

function gauges() {
  const m = process.memoryUsage();
  const c = process.cpuUsage();
  const t = Number(now());
  put({ k: "g", n: "proc.ws_bytes", v: m.rss, t });
  put({ k: "g", n: "node.heap_used_bytes", v: m.heapUsed, t });
  put({ k: "g", n: "node.heap_total_bytes", v: m.heapTotal, t });
  put({ k: "g", n: "node.external_bytes", v: m.external, t });
  put({ k: "g", n: "node.array_buffers_bytes", v: m.arrayBuffers, t });
  put({ k: "g", n: "proc.cpu_ns", v: (c.user + c.system) * 1000, t });
}

if (on) {
  fd = fs.openSync(target, "w");
  t0 = process.hrtime.bigint();
  fs.writeSync(fd, header("node"));
  lastFlush = Date.now();
  gauges();
  process.on("exit", () => {
    // spans still open at exit (an exception) are closed here, so a failed export has its whole timeline
    while (stack.length) end(stack[stack.length - 1]);
    gauges();
    const r = process.resourceUsage();
    put({ k: "g", n: "proc.peak_ws_bytes", v: r.maxRSS * 1024, t: Number(now()) });
    flush();
    fs.closeSync(fd);
    fd = -1;
  });
  try {
    const { Worker } = require("worker_threads");
    const w = new Worker(
      `const fs = require("fs"); const { workerData: d } = require("worker_threads");
       const fd = fs.openSync(d.path, "w");
       const t0 = process.hrtime.bigint() - BigInt(d.offset);
       fs.writeSync(fd, d.header);
       setInterval(() => {
         const t = Number(process.hrtime.bigint() - t0);
         const c = process.cpuUsage();
         fs.writeSync(fd, JSON.stringify({ k: "g", n: "proc.ws_bytes", v: process.memoryUsage.rss(), t }) + "\\n" +
           JSON.stringify({ k: "g", n: "proc.cpu_ns", v: (c.user + c.system) * 1000, t }) + "\\n");
       }, ${SAMPLE_MS});`,
      { eval: true, workerData: { path: target + ".sampler.jsonl", header: header("node-sampler"), offset: Number(now()) } }
    );
    w.unref();
  } catch (_) {
    // no worker threads: the gauges at span boundaries remain
  }
}

function begin(name) {
  if (!on) return 0;
  const id = nextId++;
  const p = stack.length ? stack[stack.length - 1] : 0;
  stack.push(id);
  put({ k: "b", id, p, n: name, t: Number(now()), tid });
  return id;
}

function end(id) {
  if (!on || id === 0) return;
  const i = stack.lastIndexOf(id);
  if (i >= 0) stack.splice(i, 1);
  put({ k: "e", id, t: Number(now()), tid });
}

/** A span around `f`; a stage (`mem`) also records the memory gauges at its begin and end. */
function span(name, f, mem) {
  if (!on) return f();
  const id = begin(name);
  if (mem) gauges();
  try {
    return f();
  } finally {
    if (mem) gauges();
    end(id);
  }
}

async function spanAsync(name, f) {
  // Surround the full await on the foreground path. Concurrent sibling jobs
  // record their own process traces rather than sharing this synchronous stack.
  const id = begin(name);
  try { return await f(); } finally { end(id); }
}

/** Attach key = value (a string or a number) to the innermost open span. */
function attr(key, value) {
  if (!on || stack.length === 0) return;
  const rec = { k: "a", id: stack[stack.length - 1], n: key, tid };
  if (typeof value === "number") rec.v = value;
  else rec.s = String(value);
  put(rec);
}

function count(name, v) {
  if (!on) return;
  put({ k: "c", n: name, v, t: Number(now()), tid });
}

module.exports = { on, span, spanAsync, begin, end, attr, count, flush };
