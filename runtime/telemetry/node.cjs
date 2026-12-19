"use strict";
// Shared Node runtime telemetry (WG-6711): spans, attributes, counters and gauges in the JSON Lines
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
// Workers inherit --require. Only the main thread may open the process file
// or start the sampling worker, otherwise the preload recursively spawns workers.
const target = require("node:worker_threads").isMainThread ? (explicit ? path : journalFile()) : null;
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


// Sampling is entirely in-process. No inspector port, network or target code
// evaluation. Close profiles at synchronous span boundaries too: a compiler
// may keep the event loop busy until the job's hard wall limit.
let checkpoint = () => {};
function startProfile() {
  const period = Number(process.env.NOEMA_SAMPLE_MS ?? 20);
  if (period === 0) return;
  const inspector = require("node:inspector");
  const session = new inspector.Session();
  session.connect();
  const post = (name, params = {}) => {
    let result, failure;
    session.post(name, params, (err, data) => { failure = err; result = data; });
    if (failure || !result) throw failure || new Error("profile unavailable");
    return result;
  };
  const label = f => {
    const file = (f.url || "").split(/[\\/]/).pop().split(/[?#]/)[0];
    return ((f.functionName || "(anonymous)") + (file ? "@" + file + ":" + (f.lineNumber+1) : "")).slice(0,256);
  };
  function emit(kind, t, frames, bytes = 0) {
    put({k:"stack", n:kind, tid, t, frames, v:bytes});
  }
  function cpu(profile, started) {
    const nodes = new Map(), parent = new Map();
    for (const n of profile.nodes) {
      nodes.set(n.id, label(n.callFrame));
      for (const c of n.children || []) parent.set(c, n.id);
    }
    let t = started;
    for (let i = 0; i < profile.samples.length; i++) {
      t += Math.max(0,profile.timeDeltas[i]) * 1000;
      const frames = [];
      let id = profile.samples[i];
      while (id && frames.length < 20) {
        frames.push(nodes.get(id) || "[unknown]");
        id = parent.get(id);
      }
      const kind = frames[0] === "(garbage collector)" ? "gc" :
        frames[0] === "(idle)" ? "idle" : "cpu";
      emit(kind,Math.min(t,Number(now())),frames);
    }
  }
  function heap(profile) {
    const todo = [[profile.head, []]];
    const t = Number(now());
    while (todo.length) {
      const [n, parents] = todo.pop();
      const frames = [label(n.callFrame), ...parents.slice(0,19)];
      if (n.selfSize > 0) emit("allocation", t, frames, Math.round(n.selfSize));
      for (const c of n.children || []) todo.push([c,frames]);
    }
  }
  let started, next, busy = false, timer, observer;
  const gc = rows => {
    for (const e of rows) {
      count("gc.events",1);
      count("gc.elapsed_ns",Math.round(e.duration * 1e6));
    }
  };
  const close = () => {
    checkpoint = () => {};
    clearInterval(timer);
    if (observer) { gc(observer.takeRecords()); observer.disconnect(); }
    session.disconnect();
  };
  // V8 may collect a large heap when ending a sampling session. Keep it
  // running across CPU windows and back off after expensive checkpoints.
  let heapNext = 0;
  function beginWindow(restartHeap, before) {
    if (restartHeap) {
      post("HeapProfiler.startSampling", {samplingInterval:4194304,
        includeObjectsCollectedByMajorGC:true,includeObjectsCollectedByMinorGC:true});
    }
    started = Number(now());
    post("Profiler.start");
    // Restarting the CPU profiler can dominate the checkpoint for large
    // compilations. Include it in the existing backoff, without changing
    // either sampling rate or the final flush.
    const cost = before === undefined ? 0 : Number(now()-before) / 1e6;
    const interval = Math.min(60000, Math.max(15000, 30 * cost));
    next = Date.now() + interval;
    if (restartHeap) heapNext = Date.now() + Math.max(45000, interval);
    count("profile.next_window_ms",Math.round(interval));
  }
  try {
    post("Profiler.enable");
    post("Profiler.setSamplingInterval", {interval: 1000 * (Number.isInteger(period) && period >= 5 && period <= 1000 ? period : 20)});
    observer = new (require("node:perf_hooks").PerformanceObserver)(list => gc(list.getEntries()));
    observer.observe({entryTypes:["gc"]});
    beginWindow(true);
    checkpoint = final => {
      if (busy || (!final && Date.now() < next)) return;
      busy = true;
      const id = begin("profile.checkpoint");
      const before = now();
      try {
        const closeHeap = final || Date.now() >= heapNext;
        const p = post("Profiler.stop").profile;
        cpu(p,started);
        if (closeHeap) {
          const h = post("HeapProfiler.stopSampling").profile;
          heap(h);
          count("profile.heap_windows",1);
        }
        gc(observer.takeRecords());
        count("profile.windows",1);
        if (final) close();
        else beginWindow(closeHeap,before);
      } catch (_) { count("profile.unavailable",1); close(); }
      finally {
        count("profile.checkpoint_ns",Number(now()-before));
        end(id);
        flush();
        busy = false;
      }
    };
    timer = setInterval(() => checkpoint(false), 3000);
    timer.unref();
  } catch (e) { close(); throw e; }
}

// Instrument the runtime API once, regardless of the frontend using it.
// Duration includes CPU in the call. Only a thread CPU delta can separate it.
function observeReads() {
  const read = fs.readFileSync;
  function threadCpu(previous) {
    try { return process.threadCpuUsage?.(previous); } catch (_) { return undefined; }
  }
  fs.readFileSync = function(...args) {
    if (fd < 0 || typeof args[0] !== "string") return Reflect.apply(read,this,args);
    const id = begin("io.read");
    attr("path",args[0]);
    const c = threadCpu();
    try { return Reflect.apply(read,this,args); }
    finally {
      if (c) {
        const delta = threadCpu(c);
        if (delta) attr("thread.cpu_ns",(delta.user+delta.system)*1000);
      }
      end(id);
    }
  };
}

if (on) {
  fd = fs.openSync(target, "w");
  t0 = process.hrtime.bigint();
  fs.writeSync(fd, header("node"));
  lastFlush = Date.now();
  gauges();
  process.on("exit", () => {
    checkpoint(true);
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
  checkpoint(false);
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

if (on) {
  const startup = begin("profile.start");
  try { startProfile(); } catch (_) { count("profile.unavailable",1); }
  finally { end(startup); }
  observeReads();
}
module.exports = { on, span, spanAsync, begin, end, attr, count, flush };
