//! The frame log of a driven window run (`window --drive TRACE --frame-log FILE`, WG-6867): one row per recorded frame,
//! with the wall-clock times the shim saw (the frame's events handed to eframe, the frame painted and presented) and the
//! phases the application measured in it (the program's steps and views, the egui pass, the texture uploads).  With
//! `--pace` the frames are handed over at the recording's own times, so `presented_us - inject_us` is what a person
//! waits from the moment the frame's input arrives until its result is on screen, and the recording's event times give
//! the latency of each sample (`scripts/stroke-latency.py`).  Nothing here reads or changes the program.

/// One recorded frame of a drive.  Times are microseconds since the session start (`shim::Shared::start`).
#[derive(Clone, Debug, Default)]
pub struct Row {
    pub idx: usize,
    /// the frame's events were handed to eframe
    pub inject_us: u64,
    /// when a paced drive was due to hand them over (the recording's time of the frame on the drive's schedule); a
    /// frame handed over late, because the frame before it ran past this time, re-anchors the schedule at its
    /// hand-over, so a stall delays the samples that waited for it and not every later one, as a live window takes
    /// the input that waited during a stall in its next frame
    pub due_us: u64,
    /// the frame's first egui pass started
    pub start_us: u64,
    /// eframe returned from the redraw that ran the frame: painted, submitted and presented
    pub presented_us: u64,
    /// egui passes run for the frame
    pub passes: u32,
    /// the program's steps and the time in them
    pub steps: u32,
    pub step_ns: u64,
    /// the program's views computed (a cached frame is not one), the time in them and in checking them
    pub views: u32,
    pub view_ns: u64,
    pub validate_ns: u64,
    /// drawing the frame into egui (all passes)
    pub draw_ns: u64,
    /// nodes of the last view, and the canvas pixels it carries
    pub nodes: u64,
    pub canvas_px: u64,
    /// the largest canvas revision of the last view drawn (what the presented frame shows), or the host's surface
    /// writes drawn so far when it shows surfaces (WG-6874)
    pub canvas_rev: u64,
    /// texture uploads egui asked of the renderer for the frame: whole textures and patches, and their texels
    pub uploads: u32,
    pub upload_texels: u64,
    /// eframe's CPU time of the frame (egui passes, tessellation, paint), reported by eframe at the next frame
    pub cpu_ns: u64,
}

/// The canvas revision a frame shows: the largest revision among its canvases.
pub fn canvas_rev(ns: &[crate::model::Node]) -> u64 {
    use crate::model::Node;
    ns.iter().map(|n| match n {
        Node::Clip(_, c) => canvas_rev(c),
        Node::Canvas { revision, .. } => *revision,
        _ => 0,
    }).max().unwrap_or(0)
}

pub const HEADER: &str = "idx,inject_us,due_us,start_us,presented_us,passes,steps,step_ns,views,view_ns,validate_ns,draw_ns,nodes,canvas_px,canvas_rev,uploads,upload_texels,cpu_ns";

/// The log as CSV, with `HEADER` as its first line.
pub fn encode(rows: &[Row]) -> String {
    let mut s = String::from(HEADER);
    s.push('\n');
    for r in rows {
        s += &format!("{},{},{},{},{},{},{},{},{},{},{},{},{},{},{},{},{},{}\n", r.idx, r.inject_us, r.due_us, r.start_us, r.presented_us, r.passes,
            r.steps, r.step_ns, r.views, r.view_ns, r.validate_ns, r.draw_ns, r.nodes, r.canvas_px, r.canvas_rev, r.uploads,
            r.upload_texels, r.cpu_ns);
    }
    s
}
