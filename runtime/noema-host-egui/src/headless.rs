//! Drive a program through real egui frames with no window: an explicit clock, a fixed screen, scripted input.
//! This is the loop the window runs, minus the GPU; it is how input traces are recorded and replayed.

use crate::command::Authority;
use crate::host::{Host, Program};
use crate::model::ModelError;
use crate::trace::{Frames, Input};
use crate::ui::{draw, Layout};

pub const SCREEN: (f32, f32) = (640.0, 400.0);
/// seconds per frame: the clock is a function of the frame number, never the wall clock
pub const FRAME_DT: f64 = 1.0 / 60.0;

/// The program clock (ms) of a frame: 60 frames a second, in integers.
pub fn clock_ms(frame: u64) -> u64 { frame * 50 / 3 }

pub struct Session<P: Program> {
    pub host: Host<P>,
    pub layout: Layout,
    ctx: egui::Context,
    frame: u64,
    /// the inputs fed so far, per frame: the trace being recorded
    pub trace: Frames,
}

impl<P: Program> Session<P> {
    pub fn new(authority: Authority) -> Self {
        let ctx = egui::Context::default();
        ctx.set_pixels_per_point(1.0);
        Session { host: Host::new(authority), layout: Layout::default(), ctx, frame: 0, trace: Vec::new() }
    }

    /// One frame: feed `inputs`, draw the current view, dispatch the typed events it produced.
    pub fn frame(&mut self, inputs: Vec<Input>) -> Result<usize, ModelError> {
        let now = clock_ms(self.frame);
        self.host.advance(now);
        let view = self.host.view()?;
        let mut raw = egui::RawInput::default();
        raw.screen_rect = Some(egui::Rect::from_min_size(egui::Pos2::ZERO, egui::vec2(SCREEN.0, SCREEN.1)));
        raw.time = Some(self.frame as f64 * FRAME_DT);
        raw.events = inputs.iter().map(Input::to_egui).collect();
        let mut events = Vec::new();
        let layout = &mut self.layout;
        let out = self.ctx.run_ui(raw, |ui| { events = draw(ui, &view, layout); });
        out.drop_without_applying_deltas();
        self.frame += 1;
        self.trace.push(inputs);
        let n = events.len();
        for e in events { self.host.dispatch(now, e); }
        Ok(n)
    }

    /// The host with everything it did, and the program clock of the next frame: a window resumes from here.
    pub fn into_host(self) -> (Host<P>, u64) {
        let now = clock_ms(self.frame);
        (self.host, now)
    }

    /// The program clock of the next frame (ms).
    pub fn now(&self) -> u64 { clock_ms(self.frame) }

    /// Run empty frames until the program clock has reached `ms` (a user who waits).
    pub fn wait_until(&mut self, ms: u64) -> Result<(), ModelError> {
        while self.now() < ms { self.frame(vec![])?; }
        Ok(())
    }

    pub fn replay(&mut self, frames: &Frames) -> Result<(), ModelError> {
        for f in frames { self.frame(f.clone())?; }
        Ok(())
    }

    fn center(&self, id: u32) -> (f32, f32) {
        let r = self.layout.rects.get(&id).unwrap_or_else(|| panic!("widget {id} is not on screen"));
        let c = r.center();
        (c.x, c.y)
    }

    /// Click a widget by id: move, press, release, each in its own frame.
    pub fn click(&mut self, id: u32) -> Result<(), ModelError> {
        let (x, y) = self.center(id);
        self.frame(vec![Input::Move(x, y)])?;
        self.frame(vec![Input::Down(x, y)])?;
        self.frame(vec![Input::Up(x, y)])?;
        self.frame(vec![])?;
        Ok(())
    }
}

/// The scripted user of the sample: counts three times, edits the name, drags the number, draws, and tries the
/// File menu (reset is allowed by the default grants, copy and save are not).
pub fn script<P: Program>(s: &mut Session<P>) -> Result<(), ModelError> {
    s.frame(vec![])?;
    s.frame(vec![])?;
    for _ in 0..3 { s.click(1)?; }
    // the name field: focus it, select nothing, type
    s.click(3)?;
    s.frame(vec![Input::Text("hello".into())])?;
    s.frame(vec![])?;
    // drag the number field to the right
    let (x, y) = s.center(2);
    s.frame(vec![Input::Move(x, y)])?;
    s.frame(vec![Input::Down(x, y)])?;
    s.frame(vec![Input::Move(x + 14.0, y)])?;
    s.frame(vec![Input::Move(x + 28.0, y)])?;
    s.frame(vec![Input::Up(x + 28.0, y)])?;
    s.frame(vec![])?;
    // draw on the canvas: press at pixel (2,3) and drag to (4,3)
    let r = *s.layout.rects.get(&4).expect("canvas");
    let at = |px: f32, py: f32| (r.min.x + (px + 0.5) * crate::ui::CANVAS_SCALE, r.min.y + (py + 0.5) * crate::ui::CANVAS_SCALE);
    let (x0, y0) = at(2.0, 3.0);
    let (x1, y1) = at(4.0, 3.0);
    s.frame(vec![Input::Move(x0, y0)])?;
    s.frame(vec![Input::Down(x0, y0)])?;
    s.frame(vec![Input::Move(x1, y1)])?;
    s.frame(vec![Input::Up(x1, y1)])?;
    s.frame(vec![])?;
    // File menu: open, copy name (refused: ui.clipboard is not granted), open, save name (refused), open, reset
    for item in [11u32, 12, 10] {
        s.click(crate::ui::MENU_TITLE_BASE)?;
        s.frame(vec![])?;
        s.click(item)?;
    }
    s.frame(vec![])?;
    Ok(())
}
