//! The browser entry (wasm32): the same app on an HTML canvas through eframe's `WebRunner` on WebGPU/WebGL.

use crate::app::AppProgram;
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
    let host = crate::host::Host::<AppProgram>::new(crate::app::default_authority());
    let app = crate::window::App::<AppProgram>::new(host, crate::window::WindowOpts::default(),
        std::rc::Rc::new(std::cell::RefCell::new(crate::shim::Shared::new(crate::shim::Mode::Pass))));
    eframe::WebRunner::new()
        .start(canvas, eframe::WebOptions::default(), Box::new(move |cc| { crate::ui::install_fonts(&cc.egui_ctx); Ok(Box::new(app)) }))
        .await
}
