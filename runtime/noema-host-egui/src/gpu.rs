//! The window's graphics device: which backend, chosen explicitly, and created early on its own thread.
//!
//! Policy.  wgpu's default instance starts every backend the platform has (on Windows Vulkan, DX12 and GL) and then
//! picks among all their adapters; starting the unused backends is most of a window's startup.  The host starts one
//! backend instead, in a fixed order per platform, and takes the first that gives a device:
//!
//! | platform | order                           |
//! |----------|---------------------------------|
//! | Windows  | GL, DX12, Vulkan ([`WINDOWS_ORDER`], by measurement) |
//! | macOS    | Metal                           |
//! | other    | Vulkan, then GL                 |
//!
//! `NOEMA_GPU_BACKEND` overrides the order: `dx12`, `vulkan`, `gl` or `metal` names the one backend to try, and
//! `auto` hands the choice back to egui/wgpu's default (every backend).  If no backend in the order gives a device,
//! the window falls back to that default too, so a machine the order does not suit still gets a window.  Within a
//! backend the adapter is wgpu's choice for the power preference egui uses (`WGPU_POWER_PREF`, default high
//! performance), and the device asks for egui's own limits, so a chosen backend renders as egui would render on it.
//!
//! Overlap.  [`prepare`] starts the device on a thread at once; the caller parses its arguments, builds the host
//! (and replays a preloaded trace) meanwhile, and [`setup`] joins the thread just before the window opens.

use crate::telemetry;
use eframe::egui_wgpu::{WgpuSetup, WgpuSetupCreateNew, WgpuSetupExisting};
use eframe::wgpu;

/// The Windows order, by startup measured on the host (WG-6833; i7-8700K, GTX 1080 Ti, Windows 10; 30 warm launches
/// each, ms from launch to the first frame presented, p50 / p95 / p99 / max):
///
/// | backend | device ready (`gpu.prepare`) p50 | first frame p50 | p95 | p99 | max | peak working set |
/// |---------|------|-----|-----|-----|-----|---------|
/// | GL      | 265  | 414 | 447 | 453 | 456 | 91 MiB  |
/// | DX12    | 273  | 470 | 515 | 548 | 560 | 195 MiB |
/// | Vulkan  | 341  | 629 | 685 | 732 | 748 | 137 MiB |
///
/// GL is fastest at every percentile, cold too (first-launch-from-a-new-path p50 591 ms, DX12 688, Vulkan 836), and
/// all three render the same pixels on that machine.  GL's device has WebGL2-level limits (egui's own choice for GL):
/// enough for the host's drawing; a program that needs more (compute, storage buffers) needs this order revisited.
pub const WINDOWS_ORDER: &[wgpu::Backends] = &[wgpu::Backends::GL, wgpu::Backends::DX12, wgpu::Backends::VULKAN];

/// The backends to try, in order; empty means egui/wgpu's default.
pub fn order() -> Vec<wgpu::Backends> {
    match std::env::var("NOEMA_GPU_BACKEND").ok().as_deref().map(str::to_ascii_lowercase).as_deref() {
        Some("dx12") => vec![wgpu::Backends::DX12],
        Some("vulkan") => vec![wgpu::Backends::VULKAN],
        Some("gl") => vec![wgpu::Backends::GL],
        Some("metal") => vec![wgpu::Backends::METAL],
        Some("auto") => Vec::new(),
        Some(other) => {
            eprintln!("NOEMA_GPU_BACKEND={other}: not dx12, vulkan, gl, metal or auto; using the platform order");
            platform_order()
        }
        None => platform_order(),
    }
}

fn platform_order() -> Vec<wgpu::Backends> {
    if cfg!(windows) { WINDOWS_ORDER.to_vec() }
    else if cfg!(target_os = "macos") { vec![wgpu::Backends::METAL] }
    else { vec![wgpu::Backends::VULKAN, wgpu::Backends::GL] }
}

/// A device being created on its own thread.
pub struct Prepared(Option<std::thread::JoinHandle<Option<WgpuSetupExisting>>>);

/// Start creating the device for the first backend of [`order`] that gives one.
pub fn prepare() -> Prepared {
    let order = order();
    if order.is_empty() { return Prepared(None); }
    let t = std::thread::Builder::new().name("noema-gpu".into()).spawn(move || {
        telemetry::span("gpu.prepare", || order.iter().find_map(|&b| create(b)))
    });
    Prepared(t.ok())
}

/// The window's wgpu setup: the prepared device, or egui/wgpu's default when there is none.
pub fn setup(p: Prepared) -> WgpuSetup {
    let ready = telemetry::span("gpu.join", || p.0.and_then(|t| t.join().ok().flatten()));
    match ready {
        Some(existing) => WgpuSetup::Existing(existing),
        None => {
            telemetry::note("gpu.fallback", || vec![("setup", "egui/wgpu default (every backend)".into())]);
            WgpuSetupCreateNew::without_display_handle().into()
        }
    }
}

/// An instance of the one backend `b`, its adapter and a device with egui's limits, or `None` if it has none.
fn create(b: wgpu::Backends) -> Option<WgpuSetupExisting> {
    let defaults = WgpuSetupCreateNew::without_display_handle();
    let mut desc = defaults.instance_descriptor;
    desc.backends = b;
    let instance = telemetry::span("gpu.instance", || wgpu::Instance::new(desc));
    let adapter = telemetry::span("gpu.adapter", || {
        block_on(instance.request_adapter(&wgpu::RequestAdapterOptions {
            power_preference: defaults.power_preference,
            force_fallback_adapter: false,
            compatible_surface: None,
            apply_limit_buckets: false,
        }))
    });
    let adapter = match adapter {
        Ok(a) => a,
        Err(e) => { eprintln!("gpu: no {b:?} adapter: {e}"); return None; }
    };
    let (device, queue) = match telemetry::span("gpu.device", || block_on(adapter.request_device(&(defaults.device_descriptor)(&adapter)))) {
        Ok(dq) => dq,
        Err(e) => { eprintln!("gpu: no {b:?} device: {e}"); return None; }
    };
    telemetry::note("gpu.prepared", || { let i = adapter.get_info(); vec![("backend", format!("{:?}", i.backend)), ("adapter", i.name)] });
    Some(WgpuSetupExisting { instance, adapter, device, queue })
}

/// Drive a wgpu future to completion; on native backends they are ready at once.
fn block_on<F: std::future::Future>(f: F) -> F::Output {
    let mut f = std::pin::pin!(f);
    let mut cx = std::task::Context::from_waker(std::task::Waker::noop());
    loop {
        if let std::task::Poll::Ready(v) = f.as_mut().poll(&mut cx) { return v; }
        std::thread::yield_now();
    }
}
