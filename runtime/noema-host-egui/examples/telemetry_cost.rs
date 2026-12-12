//! The cost of the host's telemetry calls (WG-6833): `mark`, `span` and `has` per call, off (no `--telemetry=PATH`)
//! and on.  `cargo run --release --example telemetry_cost [-- --telemetry=PATH]`.
use noema_host_egui::telemetry;
use std::hint::black_box;
use std::time::Instant;

#[global_allocator]
static ALLOC: telemetry::CountingAlloc = telemetry::CountingAlloc;

fn per_call(n: u32, f: impl Fn(u32)) -> f64 {
    let t = Instant::now();
    for i in 0..n { f(black_box(i)); }
    t.elapsed().as_nanos() as f64 / n as f64
}

fn main() {
    let _ = telemetry::init(std::env::args().collect());
    let n = 10_000_000;
    let bare = per_call(n, |i| { black_box(i.wrapping_mul(3)); });
    let mark = per_call(n, |i| { telemetry::mark("cost.mark"); black_box(i); });
    let span = per_call(n, |i| { black_box(telemetry::span("cost.span", || i.wrapping_mul(3))); });
    let alloc = per_call(n, |i| { black_box(Box::new(black_box(i))); });
    let has = per_call(n, |i| { black_box(telemetry::has("cost.mark")); black_box(i); });
    println!("telemetry {}: bare {bare:.2} ns, mark {mark:.2} ns, span {span:.2} ns, has {has:.2} ns, box alloc+free {alloc:.2} ns per call ({n} calls)",
        if telemetry::enabled() { "on" } else { "off" });
    telemetry::finish();
}
