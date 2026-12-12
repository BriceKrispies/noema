//! The browser entry (wasm32): the same app on an HTML canvas through eframe's `WebRunner` on WebGPU/WebGL.

use crate::command::Authority;
use crate::sample::SampleProgram;
use wasm_bindgen::prelude::*;

#[cfg(feature = "window")]
#[wasm_bindgen]
pub async fn start(canvas_id: String) -> Result<(), JsValue> {
    use wasm_bindgen::JsCast;
    let document = web_sys::window().and_then(|w| w.document()).ok_or("no document")?;
    let canvas = document
        .get_element_by_id(&canvas_id)
        .ok_or("canvas not found")?
        .dyn_into::<web_sys::HtmlCanvasElement>()?;
    let host = crate::host::Host::<SampleProgram>::new(Authority::none().grant("ui.window").grant("log.write"));
    let app = crate::window::App::<SampleProgram>::new(host, crate::window::WindowOpts::default());
    eframe::WebRunner::new()
        .start(canvas, eframe::WebOptions::default(), Box::new(move |_cc| Ok(Box::new(app))))
        .await
}
