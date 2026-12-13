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
C16(u32, u8),
C17(u32, u32),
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
pub struct Tstd_ui_ChoiceItem {
pub f_0: Tstd_ui_Label,
pub f_1: Tstd_ui_Face,
pub f_2: u8,
}

impl Tstd_ui_ChoiceItem {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_ChoiceItem { f_0: Tstd_ui_Label { f_0: 0u8, f_1: Arc::<str>::from("") }, f_1: Tstd_ui_Face { f_0: Tstd_ui_Pic { v: Arc::new(__nm_Tstd_ui_Pic::C0) }, f_1: Tstd_ui_Text { f_0: Arc::<str>::from(""), f_1: 0.0f64, f_2: Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) }, f_3: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 } }, f_2: 0u8, f_3: Tstd_ui_Trail { v: Arc::new(__nm_Tstd_ui_Trail::C0) } }, f_2: 0u8 } }
}

#[derive(Clone)]
pub struct Tstd_ui_Color {
pub f_0: u8,
pub f_1: u8,
pub f_2: u8,
pub f_3: u8,
}

impl Tstd_ui_Color {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 } }
}

#[derive(Clone)]
pub struct Tstd_ui_Controls {
pub f_0: i32,
pub f_1: i32,
pub f_2: i32,
pub f_3: i32,
pub f_4: u8,
pub f_5: Tstd_ui_Color,
pub f_6: Tstd_ui_Color,
pub f_7: Tstd_ui_Color,
pub f_8: i32,
pub f_9: Tstd_ui_Color,
pub f_10: Tstd_ui_Color,
pub f_11: i32,
pub f_12: Tstd_ui_Color,
pub f_13: Tstd_ui_Color,
pub f_14: Tstd_ui_Color,
pub f_15: Tstd_ui_Color,
pub f_16: Tstd_ui_Color,
pub f_17: Tstd_ui_Color,
pub f_18: i32,
pub f_19: u8,
pub f_20: Tstd_ui_Color,
pub f_21: Tstd_ui_Color,
pub f_22: f64,
pub f_23: u8,
pub f_24: Tstd_ui_Color,
pub f_25: i32,
pub f_26: Tstd_ui_Marks,
pub f_27: Tstd_ui_Color,
pub f_28: Tstd_ui_Color,
}

impl Tstd_ui_Controls {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Controls { f_0: 0i32, f_1: 0i32, f_2: 0i32, f_3: 0i32, f_4: 0u8, f_5: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_6: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_7: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_8: 0i32, f_9: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_10: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_11: 0i32, f_12: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_13: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_14: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_15: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_16: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_17: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_18: 0i32, f_19: 0u8, f_20: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_21: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_22: 0.0f64, f_23: 0u8, f_24: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_25: 0i32, f_26: Tstd_ui_Marks { f_0: Tstd_ui_Mask { f_0: 0u32, f_1: 0u32, f_2: Arc::new(Vec::new()) }, f_1: Tstd_ui_Mask { f_0: 0u32, f_1: 0u32, f_2: Arc::new(Vec::new()) }, f_2: Tstd_ui_Mask { f_0: 0u32, f_1: 0u32, f_2: Arc::new(Vec::new()) }, f_3: Tstd_ui_Mask { f_0: 0u32, f_1: 0u32, f_2: Arc::new(Vec::new()) } }, f_27: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_28: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 } } }
}

#[derive(Clone)]
pub struct Tstd_ui_Face {
pub f_0: Tstd_ui_Pic,
pub f_1: Tstd_ui_Text,
pub f_2: u8,
pub f_3: Tstd_ui_Trail,
}

impl Tstd_ui_Face {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Face { f_0: Tstd_ui_Pic { v: Arc::new(__nm_Tstd_ui_Pic::C0) }, f_1: Tstd_ui_Text { f_0: Arc::<str>::from(""), f_1: 0.0f64, f_2: Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) }, f_3: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 } }, f_2: 0u8, f_3: Tstd_ui_Trail { v: Arc::new(__nm_Tstd_ui_Trail::C0) } } }
}

#[derive(Clone)]
pub enum __nm_Tstd_ui_Font {
C0,
C1,
C2,
}
#[derive(Clone)]
pub struct Tstd_ui_Font { pub v: Arc<__nm_Tstd_ui_Font> }

impl Tstd_ui_Font {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) } }
}

#[derive(Clone)]
pub struct Tstd_ui_Frame {
pub f_0: Tstd_ui_Style,
pub f_1: Tstd_ui_Color,
pub f_2: Arc<Vec<Tstd_ui_Node>>,
pub f_3: Arc<str>,
}

impl Tstd_ui_Frame {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Frame { f_0: Tstd_ui_Style { f_0: 0u8, f_1: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_2: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_3: 0.0f64, f_4: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_5: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_6: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_7: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_8: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_9: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_10: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_11: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_12: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_13: 0.0f64, f_14: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_15: Arc::new(Vec::new()), f_16: 0.0f64, f_17: 0.0f64, f_18: 0.0f64, f_19: 0.0f64, f_20: 0.0f64, f_21: 0.0f64, f_22: 0.0f64, f_23: 0.0f64, f_24: 0.0f64, f_25: 0.0f64, f_26: 0.0f64, f_27: Arc::new(Vec::new()), f_28: 0.0f64, f_29: Tstd_ui_Pressed { f_0: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_1: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_2: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_3: 0.0f64, f_4: 0i32 }, f_30: Tstd_ui_IconPalette { f_0: Arc::new(Vec::new()), f_1: Arc::new(Vec::new()), f_2: Arc::new(Vec::new()), f_3: Arc::new(Vec::new()) }, f_31: Tstd_ui_Tooltips { f_0: 0u8, f_1: 0u32, f_2: 0u8, f_3: Arc::<str>::from(""), f_4: 0u32, f_5: 0u32, f_6: 0u32 }, f_32: Tstd_ui_Controls { f_0: 0i32, f_1: 0i32, f_2: 0i32, f_3: 0i32, f_4: 0u8, f_5: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_6: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_7: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_8: 0i32, f_9: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_10: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_11: 0i32, f_12: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_13: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_14: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_15: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_16: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_17: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_18: 0i32, f_19: 0u8, f_20: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_21: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_22: 0.0f64, f_23: 0u8, f_24: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_25: 0i32, f_26: Tstd_ui_Marks { f_0: Tstd_ui_Mask { f_0: 0u32, f_1: 0u32, f_2: Arc::new(Vec::new()) }, f_1: Tstd_ui_Mask { f_0: 0u32, f_1: 0u32, f_2: Arc::new(Vec::new()) }, f_2: Tstd_ui_Mask { f_0: 0u32, f_1: 0u32, f_2: Arc::new(Vec::new()) }, f_3: Tstd_ui_Mask { f_0: 0u32, f_1: 0u32, f_2: Arc::new(Vec::new()) } }, f_27: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_28: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 } } }, f_1: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_2: Arc::new(Vec::new()), f_3: Arc::<str>::from("") } }
}

#[derive(Clone)]
pub struct Tstd_ui_Glyph {
pub f_0: u32,
pub f_1: u32,
pub f_2: Arc<Vec<u8>>,
}

impl Tstd_ui_Glyph {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Glyph { f_0: 0u32, f_1: 0u32, f_2: Arc::new(Vec::new()) } }
}

#[derive(Clone)]
pub struct Tstd_ui_IconPalette {
pub f_0: Arc<Vec<Tstd_ui_Color>>,
pub f_1: Arc<Vec<Tstd_ui_Color>>,
pub f_2: Arc<Vec<Tstd_ui_Color>>,
pub f_3: Arc<Vec<Tstd_ui_Color>>,
}

impl Tstd_ui_IconPalette {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_IconPalette { f_0: Arc::new(Vec::new()), f_1: Arc::new(Vec::new()), f_2: Arc::new(Vec::new()), f_3: Arc::new(Vec::new()) } }
}

#[derive(Clone)]
pub struct Tstd_ui_Label {
pub f_0: u8,
pub f_1: Arc<str>,
}

impl Tstd_ui_Label {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Label { f_0: 0u8, f_1: Arc::<str>::from("") } }
}

#[derive(Clone)]
pub struct Tstd_ui_Marks {
pub f_0: Tstd_ui_Mask,
pub f_1: Tstd_ui_Mask,
pub f_2: Tstd_ui_Mask,
pub f_3: Tstd_ui_Mask,
}

impl Tstd_ui_Marks {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Marks { f_0: Tstd_ui_Mask { f_0: 0u32, f_1: 0u32, f_2: Arc::new(Vec::new()) }, f_1: Tstd_ui_Mask { f_0: 0u32, f_1: 0u32, f_2: Arc::new(Vec::new()) }, f_2: Tstd_ui_Mask { f_0: 0u32, f_1: 0u32, f_2: Arc::new(Vec::new()) }, f_3: Tstd_ui_Mask { f_0: 0u32, f_1: 0u32, f_2: Arc::new(Vec::new()) } } }
}

#[derive(Clone)]
pub struct Tstd_ui_Mask {
pub f_0: u32,
pub f_1: u32,
pub f_2: Arc<Vec<u8>>,
}

impl Tstd_ui_Mask {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Mask { f_0: 0u32, f_1: 0u32, f_2: Arc::new(Vec::new()) } }
}

#[derive(Clone)]
pub struct Tstd_ui_Menu {
pub f_0: Tstd_ui_Label,
pub f_1: Arc<Vec<Tstd_ui_MenuItem>>,
pub f_2: Arc<str>,
pub f_3: Arc<str>,
}

impl Tstd_ui_Menu {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Menu { f_0: Tstd_ui_Label { f_0: 0u8, f_1: Arc::<str>::from("") }, f_1: Arc::new(Vec::new()), f_2: Arc::<str>::from(""), f_3: Arc::<str>::from("") } }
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
pub fn __nm_zero() -> Self { Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(0u32, Tstd_ui_Label { f_0: 0u8, f_1: Arc::<str>::from("") }, Arc::<str>::from(""), 0u8, 0u8, Arc::<str>::from(""), Arc::<str>::from(""))) } }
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
C15(Tstd_ui_Rect, Tstd_ui_Color, Tstd_ui_Color, f64, u8),
C16(u32, Tstd_ui_Rect, Tstd_ui_Label, Tstd_ui_Face, u8, u8, Arc<str>, Arc<str>),
C17(u32, Tstd_ui_Rect, Tstd_ui_Label, Tstd_ui_Face, Arc<Vec<Tstd_ui_ChoiceItem>>, u32, u8, Arc<str>, Arc<str>),
C18(u32, Tstd_ui_Rect, Tstd_ui_Label, u8, Tstd_ui_Text, u8, Arc<str>, Arc<str>),
C19(u32, Tstd_ui_Rect, Tstd_ui_Label, i64, i64, i64, i64, u8, Arc<str>, Arc<str>),
C20(u32, Tstd_ui_Rect, Tstd_ui_Label, i64, i64, i64, i64, u8, Arc<str>, Arc<str>),
C21(u32, Tstd_ui_Rect, Tstd_ui_Label, u32, u32, Arc<Vec<u32>>, u32, Tstd_ui_Color, Tstd_ui_Color, Arc<str>, Arc<str>),
C22(u32, Tstd_ui_Rect, Tstd_ui_Label, Tstd_ui_Face, u8, u8, Arc<str>, Arc<str>),
C23(u32, Tstd_ui_Rect, Tstd_ui_Label, u8, u8, Arc<str>, Arc<str>, Arc<Vec<Tstd_ui_Node>>),
C24(Tstd_ui_Rect, Tstd_ui_Label, Arc<Vec<Tstd_ui_Node>>),
}
#[derive(Clone)]
pub struct Tstd_ui_Node { pub v: Arc<__nm_Tstd_ui_Node> }

impl Tstd_ui_Node {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(Tstd_ui_Rect { f_0: 0i32, f_1: 0i32, f_2: 0i32, f_3: 0i32 }, Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 })) } }
}

#[derive(Clone)]
pub enum __nm_Tstd_ui_Pic {
C0,
C1(Arc<str>, Tstd_ui_Glyph),
C2(Arc<str>, Tstd_ui_Mask),
}
#[derive(Clone)]
pub struct Tstd_ui_Pic { pub v: Arc<__nm_Tstd_ui_Pic> }

impl Tstd_ui_Pic {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Pic { v: Arc::new(__nm_Tstd_ui_Pic::C0) } }
}

#[derive(Clone)]
pub struct Tstd_ui_Pressed {
pub f_0: Tstd_ui_Color,
pub f_1: Tstd_ui_Color,
pub f_2: Tstd_ui_Color,
pub f_3: f64,
pub f_4: i32,
}

impl Tstd_ui_Pressed {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Pressed { f_0: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_1: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_2: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_3: 0.0f64, f_4: 0i32 } }
}

#[derive(Clone)]
pub struct Tstd_ui_Rect {
pub f_0: i32,
pub f_1: i32,
pub f_2: i32,
pub f_3: i32,
}

impl Tstd_ui_Rect {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Rect { f_0: 0i32, f_1: 0i32, f_2: 0i32, f_3: 0i32 } }
}

#[derive(Clone)]
pub struct Tstd_ui_Style {
pub f_0: u8,
pub f_1: Tstd_ui_Color,
pub f_2: Tstd_ui_Color,
pub f_3: f64,
pub f_4: Tstd_ui_Color,
pub f_5: Tstd_ui_Color,
pub f_6: Tstd_ui_Color,
pub f_7: Tstd_ui_Color,
pub f_8: Tstd_ui_Color,
pub f_9: Tstd_ui_Color,
pub f_10: Tstd_ui_Color,
pub f_11: Tstd_ui_Color,
pub f_12: Tstd_ui_Color,
pub f_13: f64,
pub f_14: Tstd_ui_Color,
pub f_15: Arc<Vec<Tstd_ui_WidgetVisuals>>,
pub f_16: f64,
pub f_17: f64,
pub f_18: f64,
pub f_19: f64,
pub f_20: f64,
pub f_21: f64,
pub f_22: f64,
pub f_23: f64,
pub f_24: f64,
pub f_25: f64,
pub f_26: f64,
pub f_27: Arc<Vec<Tstd_ui_TextStyle>>,
pub f_28: f64,
pub f_29: Tstd_ui_Pressed,
pub f_30: Tstd_ui_IconPalette,
pub f_31: Tstd_ui_Tooltips,
pub f_32: Tstd_ui_Controls,
}

impl Tstd_ui_Style {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Style { f_0: 0u8, f_1: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_2: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_3: 0.0f64, f_4: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_5: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_6: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_7: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_8: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_9: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_10: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_11: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_12: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_13: 0.0f64, f_14: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_15: Arc::new(Vec::new()), f_16: 0.0f64, f_17: 0.0f64, f_18: 0.0f64, f_19: 0.0f64, f_20: 0.0f64, f_21: 0.0f64, f_22: 0.0f64, f_23: 0.0f64, f_24: 0.0f64, f_25: 0.0f64, f_26: 0.0f64, f_27: Arc::new(Vec::new()), f_28: 0.0f64, f_29: Tstd_ui_Pressed { f_0: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_1: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_2: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_3: 0.0f64, f_4: 0i32 }, f_30: Tstd_ui_IconPalette { f_0: Arc::new(Vec::new()), f_1: Arc::new(Vec::new()), f_2: Arc::new(Vec::new()), f_3: Arc::new(Vec::new()) }, f_31: Tstd_ui_Tooltips { f_0: 0u8, f_1: 0u32, f_2: 0u8, f_3: Arc::<str>::from(""), f_4: 0u32, f_5: 0u32, f_6: 0u32 }, f_32: Tstd_ui_Controls { f_0: 0i32, f_1: 0i32, f_2: 0i32, f_3: 0i32, f_4: 0u8, f_5: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_6: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_7: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_8: 0i32, f_9: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_10: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_11: 0i32, f_12: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_13: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_14: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_15: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_16: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_17: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_18: 0i32, f_19: 0u8, f_20: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_21: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_22: 0.0f64, f_23: 0u8, f_24: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_25: 0i32, f_26: Tstd_ui_Marks { f_0: Tstd_ui_Mask { f_0: 0u32, f_1: 0u32, f_2: Arc::new(Vec::new()) }, f_1: Tstd_ui_Mask { f_0: 0u32, f_1: 0u32, f_2: Arc::new(Vec::new()) }, f_2: Tstd_ui_Mask { f_0: 0u32, f_1: 0u32, f_2: Arc::new(Vec::new()) }, f_3: Tstd_ui_Mask { f_0: 0u32, f_1: 0u32, f_2: Arc::new(Vec::new()) } }, f_27: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_28: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 } } } }
}

#[derive(Clone)]
pub struct Tstd_ui_Text {
pub f_0: Arc<str>,
pub f_1: f64,
pub f_2: Tstd_ui_Font,
pub f_3: Tstd_ui_Color,
}

impl Tstd_ui_Text {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Text { f_0: Arc::<str>::from(""), f_1: 0.0f64, f_2: Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) }, f_3: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 } } }
}

#[derive(Clone)]
pub struct Tstd_ui_TextStyle {
pub f_0: Arc<str>,
pub f_1: f64,
pub f_2: Tstd_ui_Font,
}

impl Tstd_ui_TextStyle {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_TextStyle { f_0: Arc::<str>::from(""), f_1: 0.0f64, f_2: Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) } } }
}

#[derive(Clone)]
pub struct Tstd_ui_Tooltips {
pub f_0: u8,
pub f_1: u32,
pub f_2: u8,
pub f_3: Arc<str>,
pub f_4: u32,
pub f_5: u32,
pub f_6: u32,
}

impl Tstd_ui_Tooltips {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Tooltips { f_0: 0u8, f_1: 0u32, f_2: 0u8, f_3: Arc::<str>::from(""), f_4: 0u32, f_5: 0u32, f_6: 0u32 } }
}

#[derive(Clone)]
pub enum __nm_Tstd_ui_Trail {
C0,
C1,
}
#[derive(Clone)]
pub struct Tstd_ui_Trail { pub v: Arc<__nm_Tstd_ui_Trail> }

impl Tstd_ui_Trail {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Trail { v: Arc::new(__nm_Tstd_ui_Trail::C0) } }
}

#[derive(Clone)]
pub struct Tstd_ui_WidgetVisuals {
pub f_0: Tstd_ui_Color,
pub f_1: Tstd_ui_Color,
pub f_2: f64,
pub f_3: Tstd_ui_Color,
pub f_4: u8,
pub f_5: f64,
pub f_6: Tstd_ui_Color,
pub f_7: f64,
}

impl Tstd_ui_WidgetVisuals {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_WidgetVisuals { f_0: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_1: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_2: 0.0f64, f_3: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_4: 0u8, f_5: 0.0f64, f_6: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_7: 0.0f64 } }
}

