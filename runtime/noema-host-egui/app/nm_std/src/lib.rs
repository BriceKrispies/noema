#![forbid(unsafe_code)]
#![allow(non_snake_case, non_camel_case_types, non_upper_case_globals, unused_mut, unused_assignments, unused_variables, unused_parens, unused_braces, unreachable_code, unreachable_patterns, dead_code, unused_imports, clippy::all)]
use std::sync::Arc;
use nm_rt::*;

#[derive(Clone)]
pub enum __nm_Tstd_app_Command {
C0(Arc<str>),
C1(Arc<str>),
C2(Arc<str>),
C3(Arc<str>, Arc<str>),
C4(u64, Arc<str>),
C5(u64),
C6,
C7,
C8(Arc<str>),
C9(u64, Arc<str>),
C10(u64, Arc<str>, Arc<str>),
}
#[derive(Clone)]
pub struct Tstd_app_Command { pub v: Arc<__nm_Tstd_app_Command> }

impl Tstd_app_Command {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_app_Command { v: Arc::new(__nm_Tstd_app_Command::C0(Arc::<str>::from(""))) } }
}

#[derive(Clone)]
pub enum __nm_Tstd_app_Event {
C0(u32),
C1(u32, i64),
C2(u32, Arc<str>),
C3(u32),
C4(u32, u32, u32, u8, u8),
C5,
C6(u64),
C7(u64, Arc<str>),
C8(u64),
C9(u64),
C10(u64, Arc<str>),
C11(u64),
C12(u32, Arc<str>),
C13(u32, i64),
C14(i32, i32, i32, i32, i32, i32, u8, u8),
C15(Arc<str>, u8, u8, u8),
}
#[derive(Clone)]
pub struct Tstd_app_Event { pub v: Arc<__nm_Tstd_app_Event> }

impl Tstd_app_Event {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_app_Event { v: Arc::new(__nm_Tstd_app_Event::C0(0u32)) } }
}

#[derive(Clone)]
pub enum __nm_Tstd_ui_Align {
C0,
C1,
C2,
}
#[derive(Clone)]
pub struct Tstd_ui_Align { pub v: Arc<__nm_Tstd_ui_Align> }

impl Tstd_ui_Align {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) } }
}

#[derive(Clone)]
pub struct Tstd_ui_Color {
pub f0: u8,
pub f1: u8,
pub f2: u8,
pub f3: u8,
}

impl Tstd_ui_Color {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 } }
}

#[derive(Clone)]
pub enum __nm_Tstd_ui_Font {
C0,
C1,
}
#[derive(Clone)]
pub struct Tstd_ui_Font { pub v: Arc<__nm_Tstd_ui_Font> }

impl Tstd_ui_Font {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) } }
}

#[derive(Clone)]
pub struct Tstd_ui_Frame {
pub f0: Tstd_ui_Style,
pub f1: Tstd_ui_Color,
pub f2: Arc<Vec<Tstd_ui_Node>>,
pub f3: Arc<str>,
}

impl Tstd_ui_Frame {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Frame { f0: Tstd_ui_Style { f0: 0u8, f1: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f2: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f3: 0.0f64, f4: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f5: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f6: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f7: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f8: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f9: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f10: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f11: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f12: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f13: 0.0f64, f14: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f15: Arc::new(Vec::new()), f16: 0.0f64, f17: 0.0f64, f18: 0.0f64, f19: 0.0f64, f20: 0.0f64, f21: 0.0f64, f22: 0.0f64, f23: 0.0f64, f24: 0.0f64, f25: 0.0f64, f26: 0.0f64, f27: Arc::new(Vec::new()), f28: 0.0f64, f29: Tstd_ui_Pressed { f0: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f1: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f2: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f3: 0.0f64, f4: 0i32 }, f30: Tstd_ui_IconPalette { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Arc::new(Vec::new()), f3: Arc::new(Vec::new()) }, f31: Tstd_ui_Tooltips { f0: 0u8, f1: 0u32, f2: 0u8, f3: Arc::<str>::from(""), f4: 0u32, f5: 0u32, f6: 0u32 } }, f1: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f2: Arc::new(Vec::new()), f3: Arc::<str>::from("") } }
}

#[derive(Clone)]
pub struct Tstd_ui_Glyph {
pub f0: u32,
pub f1: u32,
pub f2: Arc<Vec<u8>>,
}

impl Tstd_ui_Glyph {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Glyph { f0: 0u32, f1: 0u32, f2: Arc::new(Vec::new()) } }
}

#[derive(Clone)]
pub struct Tstd_ui_IconPalette {
pub f0: Arc<Vec<Tstd_ui_Color>>,
pub f1: Arc<Vec<Tstd_ui_Color>>,
pub f2: Arc<Vec<Tstd_ui_Color>>,
pub f3: Arc<Vec<Tstd_ui_Color>>,
}

impl Tstd_ui_IconPalette {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_IconPalette { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Arc::new(Vec::new()), f3: Arc::new(Vec::new()) } }
}

#[derive(Clone)]
pub struct Tstd_ui_Label {
pub f0: u8,
pub f1: Arc<str>,
}

impl Tstd_ui_Label {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") } }
}

#[derive(Clone)]
pub struct Tstd_ui_Mask {
pub f0: u32,
pub f1: u32,
pub f2: Arc<Vec<u8>>,
}

impl Tstd_ui_Mask {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Mask { f0: 0u32, f1: 0u32, f2: Arc::new(Vec::new()) } }
}

#[derive(Clone)]
pub struct Tstd_ui_Menu {
pub f0: Tstd_ui_Label,
pub f1: Arc<Vec<Tstd_ui_MenuItem>>,
pub f2: Arc<str>,
pub f3: Arc<str>,
}

impl Tstd_ui_Menu {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Menu { f0: Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") }, f1: Arc::new(Vec::new()), f2: Arc::<str>::from(""), f3: Arc::<str>::from("") } }
}

#[derive(Clone)]
pub enum __nm_Tstd_ui_MenuItem {
C0(u32, Tstd_ui_Label, Arc<str>, u8, u8, Arc<str>, Arc<str>),
C1,
C2(Tstd_ui_Label, Arc<Vec<Tstd_ui_MenuItem>>, Arc<str>, Arc<str>),
}
#[derive(Clone)]
pub struct Tstd_ui_MenuItem { pub v: Arc<__nm_Tstd_ui_MenuItem> }

impl Tstd_ui_MenuItem {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(0u32, Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") }, Arc::<str>::from(""), 0u8, 0u8, Arc::<str>::from(""), Arc::<str>::from(""))) } }
}

#[derive(Clone)]
pub enum __nm_Tstd_ui_Node {
C0(Tstd_ui_Rect, Tstd_ui_Color),
C1(Tstd_ui_Rect, f64, Tstd_ui_Color),
C2(i32, i32, i32, i32, f64, Tstd_ui_Color),
C3(Tstd_ui_Rect, Tstd_ui_Text, Tstd_ui_Align, Tstd_ui_Align),
C4(u32, Tstd_ui_Rect, Tstd_ui_Label, Tstd_ui_Text, u8, u8, Arc<str>, Arc<str>),
C5(u32, Tstd_ui_Rect, Tstd_ui_Label, Arc<str>, Arc<str>, Arc<str>),
C6(u32, Tstd_ui_Rect, Tstd_ui_Label, i64, i64, i64, Arc<str>, Arc<str>),
C7(u32, Tstd_ui_Rect, Tstd_ui_Label, u32, u32, Arc<Vec<u32>>, u64, Tstd_ui_Rect, Arc<str>, Arc<str>),
C8(Tstd_ui_Rect, Arc<Vec<Tstd_ui_Node>>),
C9(Tstd_ui_Rect, Arc<Vec<Tstd_ui_Menu>>),
C10(Tstd_ui_Rect, Tstd_ui_Mask, Tstd_ui_Color),
C11(u32, Tstd_ui_Rect, Tstd_ui_Label, Tstd_ui_Mask, u8, u8, Arc<str>, Arc<str>),
C12(Tstd_ui_Rect, Tstd_ui_Glyph, u8),
C13(u32, Tstd_ui_Rect, Tstd_ui_Label, Tstd_ui_Glyph, u8, u8, Arc<str>, Arc<str>),
C14(Tstd_ui_Rect, Tstd_ui_Label, Arc<str>, Arc<str>),
}
#[derive(Clone)]
pub struct Tstd_ui_Node { pub v: Arc<__nm_Tstd_ui_Node> }

impl Tstd_ui_Node {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 }, Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 })) } }
}

#[derive(Clone)]
pub struct Tstd_ui_Pressed {
pub f0: Tstd_ui_Color,
pub f1: Tstd_ui_Color,
pub f2: Tstd_ui_Color,
pub f3: f64,
pub f4: i32,
}

impl Tstd_ui_Pressed {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Pressed { f0: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f1: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f2: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f3: 0.0f64, f4: 0i32 } }
}

#[derive(Clone)]
pub struct Tstd_ui_Rect {
pub f0: i32,
pub f1: i32,
pub f2: i32,
pub f3: i32,
}

impl Tstd_ui_Rect {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 } }
}

#[derive(Clone)]
pub struct Tstd_ui_Style {
pub f0: u8,
pub f1: Tstd_ui_Color,
pub f2: Tstd_ui_Color,
pub f3: f64,
pub f4: Tstd_ui_Color,
pub f5: Tstd_ui_Color,
pub f6: Tstd_ui_Color,
pub f7: Tstd_ui_Color,
pub f8: Tstd_ui_Color,
pub f9: Tstd_ui_Color,
pub f10: Tstd_ui_Color,
pub f11: Tstd_ui_Color,
pub f12: Tstd_ui_Color,
pub f13: f64,
pub f14: Tstd_ui_Color,
pub f15: Arc<Vec<Tstd_ui_WidgetVisuals>>,
pub f16: f64,
pub f17: f64,
pub f18: f64,
pub f19: f64,
pub f20: f64,
pub f21: f64,
pub f22: f64,
pub f23: f64,
pub f24: f64,
pub f25: f64,
pub f26: f64,
pub f27: Arc<Vec<Tstd_ui_TextStyle>>,
pub f28: f64,
pub f29: Tstd_ui_Pressed,
pub f30: Tstd_ui_IconPalette,
pub f31: Tstd_ui_Tooltips,
}

impl Tstd_ui_Style {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Style { f0: 0u8, f1: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f2: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f3: 0.0f64, f4: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f5: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f6: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f7: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f8: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f9: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f10: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f11: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f12: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f13: 0.0f64, f14: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f15: Arc::new(Vec::new()), f16: 0.0f64, f17: 0.0f64, f18: 0.0f64, f19: 0.0f64, f20: 0.0f64, f21: 0.0f64, f22: 0.0f64, f23: 0.0f64, f24: 0.0f64, f25: 0.0f64, f26: 0.0f64, f27: Arc::new(Vec::new()), f28: 0.0f64, f29: Tstd_ui_Pressed { f0: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f1: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f2: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f3: 0.0f64, f4: 0i32 }, f30: Tstd_ui_IconPalette { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Arc::new(Vec::new()), f3: Arc::new(Vec::new()) }, f31: Tstd_ui_Tooltips { f0: 0u8, f1: 0u32, f2: 0u8, f3: Arc::<str>::from(""), f4: 0u32, f5: 0u32, f6: 0u32 } } }
}

#[derive(Clone)]
pub struct Tstd_ui_Text {
pub f0: Arc<str>,
pub f1: f64,
pub f2: Tstd_ui_Font,
pub f3: Tstd_ui_Color,
}

impl Tstd_ui_Text {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Text { f0: Arc::<str>::from(""), f1: 0.0f64, f2: Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) }, f3: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 } } }
}

#[derive(Clone)]
pub struct Tstd_ui_TextStyle {
pub f0: Arc<str>,
pub f1: f64,
pub f2: Tstd_ui_Font,
}

impl Tstd_ui_TextStyle {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_TextStyle { f0: Arc::<str>::from(""), f1: 0.0f64, f2: Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) } } }
}

#[derive(Clone)]
pub struct Tstd_ui_Tooltips {
pub f0: u8,
pub f1: u32,
pub f2: u8,
pub f3: Arc<str>,
pub f4: u32,
pub f5: u32,
pub f6: u32,
}

impl Tstd_ui_Tooltips {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Tooltips { f0: 0u8, f1: 0u32, f2: 0u8, f3: Arc::<str>::from(""), f4: 0u32, f5: 0u32, f6: 0u32 } }
}

#[derive(Clone)]
pub struct Tstd_ui_WidgetVisuals {
pub f0: Tstd_ui_Color,
pub f1: Tstd_ui_Color,
pub f2: f64,
pub f3: Tstd_ui_Color,
pub f4: u8,
pub f5: f64,
pub f6: Tstd_ui_Color,
pub f7: f64,
}

impl Tstd_ui_WidgetVisuals {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_WidgetVisuals { f0: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f1: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f2: 0.0f64, f3: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f4: 0u8, f5: 0.0f64, f6: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f7: 0.0f64 } }
}

