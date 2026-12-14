#!/usr/bin/env python3
"""Latency of canvas gestures in a driven window run (WG-6867; the gate of WG-6889, docs/design/app-runtime.md 13a).

    python scripts/stroke-latency.py TRACE FRAMELOG [--gestures 3,4,5] [--names pencil,pencil,line] [--json OUT]
                                     [--budget-ms 16.7]

Two latencies per sample, both ending at the present of the first frame that shows it:

- **receive-to-present** (`receive_ms`, gated): from the app receiving the sample, the hand-over of its frame's input to
  the program (`inject_us`).  Its p95 over every selected sample must be at most `--budget-ms`, one refresh interval
  (16.7 ms at 60 Hz); the script exits 1 when it is not, and prints `GATE FAIL`.
- **sample-to-screen** (`sample_ms`, reported, no gate): from the sample's recorded time, as below.  The vsync floor
  makes it about 1.5 frames.

TRACE is the platform trace the window was driven with (`noema-app window --drive TRACE --pace --frame-log FRAMELOG`),
FRAMELOG the frame log it wrote (`runtime/noema-host-egui/src/framelog.rs`).

A gesture is a left press to its release.  A sample of a gesture is each pointer event of it (the press, every cursor
move while the button is held, the release).  Its wall time is the frame log's first injection plus the sample's
recorded time after the first frame's (the drive is paced, so the recording's clock is the wall clock).  A log with
`due_us` (WG-6874) re-anchors the schedule at every frame handed over late, so a sample's wall time is its frame's due
time minus the sample's lead on that frame: a stall delays the samples that waited for it, not every later one.  The sample is
visible in the first frame, from the one it was handed over in, whose canvas revision is above the revision of the
frame presented before it: its latency is that frame's present time minus the sample's time.  A gesture whose canvas
never changes is not a canvas gesture and is skipped (button clicks).

Prints, per gesture and over all selected gestures, p50/p95/p99/max of both sample latencies, of the handling latency of
the gesture's frames (handed over to presented) and of the phases of those frames.
"""
import json
import sys


def pct(xs, p):
    if not xs:
        return float("nan")
    s = sorted(xs)
    k = min(len(s) - 1, max(0, int(round(p / 100.0 * (len(s) - 1)))))
    return s[k]


def stats(xs):
    return {"n": len(xs), "p50": pct(xs, 50), "p95": pct(xs, 95), "p99": pct(xs, 99), "max": max(xs) if xs else float("nan")}


def read_trace(path):
    frames = []
    for line in open(path, encoding="utf-8"):
        line = line.rstrip("\n")
        if line.startswith("frame "):
            frames.append((int(line[6:]), []))
        elif line.startswith("p ") and frames:
            _, t, rest = line.split(" ", 2)
            frames[-1][1].append((int(t), rest))
    return frames


def read_log(path):
    lines = open(path, encoding="utf-8").read().splitlines()
    head = lines[0].split(",")
    return [dict(zip(head, map(int, l.split(",")))) for l in lines[1:] if l]


def gestures(frames):
    """(press frame, release frame, [(frame index, sample time)]) for each left press and release."""
    out, cur = [], None
    for k, (_, evs) in enumerate(frames):
        for t, e in evs:
            if e == "button left down":
                cur = (k, [(k, t)])
            elif cur is not None and e.startswith("cursor "):
                cur[1].append((k, t))
            elif cur is not None and e == "button left up":
                cur[1].append((k, t))
                out.append((cur[0], k, cur[1]))
                cur = None
    return out


def main():
    args = sys.argv[1:]
    opt = {}
    pos = []
    while args:
        a = args.pop(0)
        if a.startswith("--"):
            opt[a[2:]] = args.pop(0)
        else:
            pos.append(a)
    frames, rows = read_trace(pos[0]), read_log(pos[1])
    by = {r["idx"]: r for r in rows}
    t0 = frames[0][0]
    origin = by[0]["inject_us"]
    gs = []
    for (a, b, samples) in gestures(frames):
        before = by.get(a - 1, {}).get("canvas_rev", 0)
        after = max(by.get(j, {}).get("canvas_rev", 0) for j in range(a, min(len(frames), b + 10)))
        if after > before:
            gs.append((a, b, samples))
    sel = [int(x) for x in opt["gestures"].split(",")] if "gestures" in opt else list(range(len(gs)))
    names = opt.get("names", "").split(",") if "names" in opt else [f"g{i}" for i in sel]
    report = {"gestures": []}
    all_lat, all_rec, all_frames = [], [], []
    for name, gi in zip(names, sel):
        a, b, samples = gs[gi]
        lat, rec = [], []
        for (k, t) in samples:
            prev = by.get(k - 1, {}).get("canvas_rev", 0)
            j = k
            while j < len(rows) and by[j]["canvas_rev"] <= prev:
                j += 1
            if j >= len(rows) or by[j]["presented_us"] == 0:
                continue
            at = by[k]["due_us"] - (frames[k][0] - t) if "due_us" in by[k] else origin + t - t0
            lat.append((by[j]["presented_us"] - at) / 1000.0)
            rec.append((by[j]["presented_us"] - by[k]["inject_us"]) / 1000.0)
        fr = [by[j] for j in range(a, min(len(rows), b + 3))]
        g = {"name": name, "frames": [a, b], "samples": len(samples), "receive_ms": stats(rec), "sample_ms": stats(lat),
             "handling_ms": stats([(r["presented_us"] - r["inject_us"]) / 1000.0 for r in fr if r["presented_us"]])}
        for k in ("step_ns", "view_ns", "draw_ns", "cpu_ns"):
            g[k[:-3] + "_ms"] = stats([r[k] / 1e6 for r in fr])
        g["upload_texels"] = stats([r["upload_texels"] for r in fr])
        g["nodes"] = stats([r["nodes"] for r in fr])
        g["release_step_ms"] = by[b]["step_ns"] / 1e6
        report["gestures"].append(g)
        all_lat += lat
        all_rec += rec
        all_frames += fr
    report["all"] = {"receive_ms": stats(all_rec), "sample_ms": stats(all_lat),
                     "handling_ms": stats([(r["presented_us"] - r["inject_us"]) / 1000.0 for r in all_frames if r["presented_us"]]),
                     "step_ms": stats([r["step_ns"] / 1e6 for r in all_frames]),
                     "view_ms": stats([r["view_ns"] / 1e6 for r in all_frames]),
                     "draw_ms": stats([r["draw_ns"] / 1e6 for r in all_frames]),
                     "cpu_ms": stats([r["cpu_ns"] / 1e6 for r in all_frames])}
    f = lambda s: f"p50 {s['p50']:8.1f}  p95 {s['p95']:8.1f}  p99 {s['p99']:8.1f}  max {s['max']:8.1f}  (n {s['n']})"
    for g in report["gestures"]:
        print(f"{g['name']}: frames {g['frames'][0]}..{g['frames'][1]}, {g['samples']} samples, release step {g['release_step_ms']:.1f} ms")
        for k in ("receive_ms", "sample_ms", "handling_ms", "step_ms", "view_ms", "draw_ms", "cpu_ms"):
            print(f"  {k:12s} {f(g[k])}")
        print(f"  {'upload_tx':12s} {f(g['upload_texels'])}")
    print("all selected gestures:")
    for k, s in report["all"].items():
        print(f"  {k:12s} {f(s)}")
    budget = float(opt.get("budget-ms", "16.7"))
    p95 = report["all"]["receive_ms"]["p95"]
    ok = report["all"]["receive_ms"]["n"] > 0 and p95 <= budget
    report["gate"] = {"metric": "receive_ms p95", "value": p95, "budget_ms": budget, "pass": ok}
    print(f"{'GATE PASS' if ok else 'GATE FAIL'}: receive-to-present p95 {p95:.1f} ms, budget {budget:.1f} ms "
          f"(sample-to-screen p95 {report['all']['sample_ms']['p95']:.1f} ms, not gated)")
    if "json" in opt:
        json.dump(report, open(opt["json"], "w"), indent=1)
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
