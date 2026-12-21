#![forbid(unsafe_code)]
#![allow(non_snake_case, non_camel_case_types, non_upper_case_globals, unused_mut, unused_assignments, unused_variables, unused_parens, unused_braces, unreachable_code, unreachable_patterns, dead_code, unused_imports, clippy::all)]
use std::sync::Arc;
use nm_rt::*;

#[derive(Clone)]
pub struct Tstd_app_Binding {
pub f_0: Arc<String>,
pub f_1: Arc<String>,
pub f_2: Arc<String>,
}

impl Tstd_app_Binding {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_app_Binding { f_0: Arc::new(String::new()), f_1: Arc::new(String::new()), f_2: Arc::new(String::new()) } }
}

impl NmSame for Tstd_app_Binding { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if b.n == 0 { return false } b.n -= 1; true && self.f_0.same(&o.f_0, b) && self.f_1.same(&o.f_1, b) && self.f_2.same(&o.f_2, b) } }

#[derive(Clone)]
pub struct Tstd_app_ClickInfo {
pub f_0: Tstd_app_MouseButton,
pub f_1: u8,
pub f_2: Tstd_app_Mods,
pub f_3: Tstd_app_ClickSource,
pub f_4: Tstd_ui_Key,
}

impl Tstd_app_ClickInfo {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_app_ClickInfo { f_0: Tstd_app_MouseButton { v: Arc::new(__nm_Tstd_app_MouseButton::C0) }, f_1: 0u8, f_2: Tstd_app_Mods { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_3: Tstd_app_ClickSource { v: Arc::new(__nm_Tstd_app_ClickSource::C0) }, f_4: Tstd_ui_Key { v: Arc::new(__nm_Tstd_ui_Key::C0) } } }
}

impl NmSame for Tstd_app_ClickInfo { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if b.n == 0 { return false } b.n -= 1; true && self.f_0.same(&o.f_0, b) && self.f_1.same(&o.f_1, b) && self.f_2.same(&o.f_2, b) && self.f_3.same(&o.f_3, b) && self.f_4.same(&o.f_4, b) } }

#[derive(Clone)]
pub enum __nm_Tstd_app_ClickSource {
C0,
C1,
C2,
C3,
C4,
}
#[derive(Clone)]
pub struct Tstd_app_ClickSource { pub v: Arc<__nm_Tstd_app_ClickSource> }

impl Tstd_app_ClickSource {
#[inline(never)]
pub fn __nm_zero() -> Self { __nm_c25e1f831a4310fe2() }
}

impl NmSame for Tstd_app_ClickSource { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if Arc::ptr_eq(&self.v, &o.v) { return true } if b.n == 0 || b.d == 0 { return false } b.n -= 1; b.d -= 1; let r = match (&*self.v, &*o.v) { (__nm_Tstd_app_ClickSource::C0, __nm_Tstd_app_ClickSource::C0) => true, (__nm_Tstd_app_ClickSource::C1, __nm_Tstd_app_ClickSource::C1) => true, (__nm_Tstd_app_ClickSource::C2, __nm_Tstd_app_ClickSource::C2) => true, (__nm_Tstd_app_ClickSource::C3, __nm_Tstd_app_ClickSource::C3) => true, (__nm_Tstd_app_ClickSource::C4, __nm_Tstd_app_ClickSource::C4) => true, _ => false }; b.d += 1; r } }

#[derive(Clone)]
pub enum __nm_Tstd_app_Command {
C0(Arc<String>),
C1(Arc<String>),
C2(Arc<String>),
C3(Arc<String>, Arc<String>),
C4(u64, Arc<String>),
C5(u64),
C6,
C7,
C8(Arc<String>),
C9(u64, Arc<String>),
C10(u64, Arc<String>, Arc<String>),
C11(u32, u32, u32, u32),
C12(u32, u32, u32, u32, u32, Arc<Vec<u32>>),
C13(u32, u32, u32, u32, u32, u32),
C14(u32),
}
#[derive(Clone)]
pub struct Tstd_app_Command { pub v: Arc<__nm_Tstd_app_Command> }

impl Tstd_app_Command {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_app_Command { v: Arc::new(__nm_Tstd_app_Command::C0(Arc::new(String::new()))) } }
}

impl NmSame for Tstd_app_Command { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if Arc::ptr_eq(&self.v, &o.v) { return true } if b.n == 0 || b.d == 0 { return false } b.n -= 1; b.d -= 1; let r = match (&*self.v, &*o.v) { (__nm_Tstd_app_Command::C0(x0), __nm_Tstd_app_Command::C0(y0)) => true && x0.same(y0, b), (__nm_Tstd_app_Command::C1(x0), __nm_Tstd_app_Command::C1(y0)) => true && x0.same(y0, b), (__nm_Tstd_app_Command::C2(x0), __nm_Tstd_app_Command::C2(y0)) => true && x0.same(y0, b), (__nm_Tstd_app_Command::C3(x0, x1), __nm_Tstd_app_Command::C3(y0, y1)) => true && x0.same(y0, b) && x1.same(y1, b), (__nm_Tstd_app_Command::C4(x0, x1), __nm_Tstd_app_Command::C4(y0, y1)) => true && x0.same(y0, b) && x1.same(y1, b), (__nm_Tstd_app_Command::C5(x0), __nm_Tstd_app_Command::C5(y0)) => true && x0.same(y0, b), (__nm_Tstd_app_Command::C6, __nm_Tstd_app_Command::C6) => true, (__nm_Tstd_app_Command::C7, __nm_Tstd_app_Command::C7) => true, (__nm_Tstd_app_Command::C8(x0), __nm_Tstd_app_Command::C8(y0)) => true && x0.same(y0, b), (__nm_Tstd_app_Command::C9(x0, x1), __nm_Tstd_app_Command::C9(y0, y1)) => true && x0.same(y0, b) && x1.same(y1, b), (__nm_Tstd_app_Command::C10(x0, x1, x2), __nm_Tstd_app_Command::C10(y0, y1, y2)) => true && x0.same(y0, b) && x1.same(y1, b) && x2.same(y2, b), (__nm_Tstd_app_Command::C11(x0, x1, x2, x3), __nm_Tstd_app_Command::C11(y0, y1, y2, y3)) => true && x0.same(y0, b) && x1.same(y1, b) && x2.same(y2, b) && x3.same(y3, b), (__nm_Tstd_app_Command::C12(x0, x1, x2, x3, x4, x5), __nm_Tstd_app_Command::C12(y0, y1, y2, y3, y4, y5)) => true && x0.same(y0, b) && x1.same(y1, b) && x2.same(y2, b) && x3.same(y3, b) && x4.same(y4, b) && x5.same(y5, b), (__nm_Tstd_app_Command::C13(x0, x1, x2, x3, x4, x5), __nm_Tstd_app_Command::C13(y0, y1, y2, y3, y4, y5)) => true && x0.same(y0, b) && x1.same(y1, b) && x2.same(y2, b) && x3.same(y3, b) && x4.same(y4, b) && x5.same(y5, b), (__nm_Tstd_app_Command::C14(x0), __nm_Tstd_app_Command::C14(y0)) => true && x0.same(y0, b), _ => false }; b.d += 1; r } }

#[derive(Clone)]
pub enum __nm_Tstd_app_Event {
C0(u32, Tstd_app_ClickInfo),
C1(u32, i64),
C2(u32, Arc<String>),
C3(u32),
C4(u32, u32, u32, u8, u8),
C5,
C6(u64),
C7(u64, Arc<String>),
C8(u64),
C9(u64),
C10(u64, Arc<String>),
C11(u64),
C12(u32, Arc<String>),
C13(u32, i64),
C14(i32, i32, i32, i32, i32, i32, u8, u8),
C15(Arc<String>, u8, u8, u8),
C16(u8, u64, Arc<String>, Arc<String>),
C17(u32, i64, i64, u8, u8, u8, u32),
C18(u32, u8),
C19(u32, u32),
}
#[derive(Clone)]
pub struct Tstd_app_Event { pub v: Arc<__nm_Tstd_app_Event> }

impl Tstd_app_Event {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_app_Event { v: Arc::new(__nm_Tstd_app_Event::C0(0u32, Tstd_app_ClickInfo { f_0: Tstd_app_MouseButton { v: Arc::new(__nm_Tstd_app_MouseButton::C0) }, f_1: 0u8, f_2: Tstd_app_Mods { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_3: Tstd_app_ClickSource { v: Arc::new(__nm_Tstd_app_ClickSource::C0) }, f_4: Tstd_ui_Key { v: Arc::new(__nm_Tstd_ui_Key::C0) } })) } }
}

impl NmSame for Tstd_app_Event { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if Arc::ptr_eq(&self.v, &o.v) { return true } if b.n == 0 || b.d == 0 { return false } b.n -= 1; b.d -= 1; let r = match (&*self.v, &*o.v) { (__nm_Tstd_app_Event::C0(x0, x1), __nm_Tstd_app_Event::C0(y0, y1)) => true && x0.same(y0, b) && x1.same(y1, b), (__nm_Tstd_app_Event::C1(x0, x1), __nm_Tstd_app_Event::C1(y0, y1)) => true && x0.same(y0, b) && x1.same(y1, b), (__nm_Tstd_app_Event::C2(x0, x1), __nm_Tstd_app_Event::C2(y0, y1)) => true && x0.same(y0, b) && x1.same(y1, b), (__nm_Tstd_app_Event::C3(x0), __nm_Tstd_app_Event::C3(y0)) => true && x0.same(y0, b), (__nm_Tstd_app_Event::C4(x0, x1, x2, x3, x4), __nm_Tstd_app_Event::C4(y0, y1, y2, y3, y4)) => true && x0.same(y0, b) && x1.same(y1, b) && x2.same(y2, b) && x3.same(y3, b) && x4.same(y4, b), (__nm_Tstd_app_Event::C5, __nm_Tstd_app_Event::C5) => true, (__nm_Tstd_app_Event::C6(x0), __nm_Tstd_app_Event::C6(y0)) => true && x0.same(y0, b), (__nm_Tstd_app_Event::C7(x0, x1), __nm_Tstd_app_Event::C7(y0, y1)) => true && x0.same(y0, b) && x1.same(y1, b), (__nm_Tstd_app_Event::C8(x0), __nm_Tstd_app_Event::C8(y0)) => true && x0.same(y0, b), (__nm_Tstd_app_Event::C9(x0), __nm_Tstd_app_Event::C9(y0)) => true && x0.same(y0, b), (__nm_Tstd_app_Event::C10(x0, x1), __nm_Tstd_app_Event::C10(y0, y1)) => true && x0.same(y0, b) && x1.same(y1, b), (__nm_Tstd_app_Event::C11(x0), __nm_Tstd_app_Event::C11(y0)) => true && x0.same(y0, b), (__nm_Tstd_app_Event::C12(x0, x1), __nm_Tstd_app_Event::C12(y0, y1)) => true && x0.same(y0, b) && x1.same(y1, b), (__nm_Tstd_app_Event::C13(x0, x1), __nm_Tstd_app_Event::C13(y0, y1)) => true && x0.same(y0, b) && x1.same(y1, b), (__nm_Tstd_app_Event::C14(x0, x1, x2, x3, x4, x5, x6, x7), __nm_Tstd_app_Event::C14(y0, y1, y2, y3, y4, y5, y6, y7)) => true && x0.same(y0, b) && x1.same(y1, b) && x2.same(y2, b) && x3.same(y3, b) && x4.same(y4, b) && x5.same(y5, b) && x6.same(y6, b) && x7.same(y7, b), (__nm_Tstd_app_Event::C15(x0, x1, x2, x3), __nm_Tstd_app_Event::C15(y0, y1, y2, y3)) => true && x0.same(y0, b) && x1.same(y1, b) && x2.same(y2, b) && x3.same(y3, b), (__nm_Tstd_app_Event::C16(x0, x1, x2, x3), __nm_Tstd_app_Event::C16(y0, y1, y2, y3)) => true && x0.same(y0, b) && x1.same(y1, b) && x2.same(y2, b) && x3.same(y3, b), (__nm_Tstd_app_Event::C17(x0, x1, x2, x3, x4, x5, x6), __nm_Tstd_app_Event::C17(y0, y1, y2, y3, y4, y5, y6)) => true && x0.same(y0, b) && x1.same(y1, b) && x2.same(y2, b) && x3.same(y3, b) && x4.same(y4, b) && x5.same(y5, b) && x6.same(y6, b), (__nm_Tstd_app_Event::C18(x0, x1), __nm_Tstd_app_Event::C18(y0, y1)) => true && x0.same(y0, b) && x1.same(y1, b), (__nm_Tstd_app_Event::C19(x0, x1), __nm_Tstd_app_Event::C19(y0, y1)) => true && x0.same(y0, b) && x1.same(y1, b), _ => false }; b.d += 1; r } }

#[derive(Clone)]
pub struct Tstd_app_Mods {
pub f_0: u8,
pub f_1: u8,
pub f_2: u8,
pub f_3: u8,
}

impl Tstd_app_Mods {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_app_Mods { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 } }
}

impl NmSame for Tstd_app_Mods { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if b.n == 0 { return false } b.n -= 1; true && self.f_0.same(&o.f_0, b) && self.f_1.same(&o.f_1, b) && self.f_2.same(&o.f_2, b) && self.f_3.same(&o.f_3, b) } }

#[derive(Clone)]
pub enum __nm_Tstd_app_MouseButton {
C0,
C1,
C2,
C3,
C4,
}
#[derive(Clone)]
pub struct Tstd_app_MouseButton { pub v: Arc<__nm_Tstd_app_MouseButton> }

impl Tstd_app_MouseButton {
#[inline(never)]
pub fn __nm_zero() -> Self { __nm_c50312e1e0d170c62() }
}

impl NmSame for Tstd_app_MouseButton { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if Arc::ptr_eq(&self.v, &o.v) { return true } if b.n == 0 || b.d == 0 { return false } b.n -= 1; b.d -= 1; let r = match (&*self.v, &*o.v) { (__nm_Tstd_app_MouseButton::C0, __nm_Tstd_app_MouseButton::C0) => true, (__nm_Tstd_app_MouseButton::C1, __nm_Tstd_app_MouseButton::C1) => true, (__nm_Tstd_app_MouseButton::C2, __nm_Tstd_app_MouseButton::C2) => true, (__nm_Tstd_app_MouseButton::C3, __nm_Tstd_app_MouseButton::C3) => true, (__nm_Tstd_app_MouseButton::C4, __nm_Tstd_app_MouseButton::C4) => true, _ => false }; b.d += 1; r } }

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
pub fn __nm_zero() -> Self { __nm_cae1395b87290576d() }
}

impl NmSame for Tstd_ui_Align { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if Arc::ptr_eq(&self.v, &o.v) { return true } if b.n == 0 || b.d == 0 { return false } b.n -= 1; b.d -= 1; let r = match (&*self.v, &*o.v) { (__nm_Tstd_ui_Align::C0, __nm_Tstd_ui_Align::C0) => true, (__nm_Tstd_ui_Align::C1, __nm_Tstd_ui_Align::C1) => true, (__nm_Tstd_ui_Align::C2, __nm_Tstd_ui_Align::C2) => true, _ => false }; b.d += 1; r } }

#[derive(Clone)]
pub struct Tstd_ui_At {
pub f_0: Tstd_ui_Name,
pub f_1: Tstd_ui_Key,
pub f_2: Tstd_ui_Role,
pub f_3: u32,
}

impl Tstd_ui_At {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_At { f_0: Tstd_ui_Name { f_0: Arc::new(String::new()) }, f_1: Tstd_ui_Key { v: Arc::new(__nm_Tstd_ui_Key::C0) }, f_2: Tstd_ui_Role { v: Arc::new(__nm_Tstd_ui_Role::C0) }, f_3: 0u32 } }
}

impl NmSame for Tstd_ui_At { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if b.n == 0 { return false } b.n -= 1; true && self.f_0.same(&o.f_0, b) && self.f_1.same(&o.f_1, b) && self.f_2.same(&o.f_2, b) && self.f_3.same(&o.f_3, b) } }

#[derive(Clone)]
pub enum __nm_Tstd_ui_Backdrop {
C0,
C1(Tstd_ui_Color, Tstd_ui_Color, u32),
}
#[derive(Clone)]
pub struct Tstd_ui_Backdrop { pub v: Arc<__nm_Tstd_ui_Backdrop> }

impl Tstd_ui_Backdrop {
#[inline(never)]
pub fn __nm_zero() -> Self { __nm_c6d837856eb8e4099() }
}

impl NmSame for Tstd_ui_Backdrop { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if Arc::ptr_eq(&self.v, &o.v) { return true } if b.n == 0 || b.d == 0 { return false } b.n -= 1; b.d -= 1; let r = match (&*self.v, &*o.v) { (__nm_Tstd_ui_Backdrop::C0, __nm_Tstd_ui_Backdrop::C0) => true, (__nm_Tstd_ui_Backdrop::C1(x0, x1, x2), __nm_Tstd_ui_Backdrop::C1(y0, y1, y2)) => true && x0.same(y0, b) && x1.same(y1, b) && x2.same(y2, b), _ => false }; b.d += 1; r } }

#[derive(Clone)]
pub struct Tstd_ui_ChoiceItem {
pub f_0: Tstd_ui_Label,
pub f_1: Tstd_ui_Face,
pub f_2: u8,
}

impl Tstd_ui_ChoiceItem {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_ChoiceItem { f_0: Tstd_ui_Label { f_0: 0u8, f_1: Arc::new(String::new()) }, f_1: Tstd_ui_Face { f_0: Tstd_ui_Pic { v: Arc::new(__nm_Tstd_ui_Pic::C0) }, f_1: Tstd_ui_Text { f_0: Arc::new(String::new()), f_1: 0.0f64, f_2: Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) }, f_3: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 } }, f_2: 0u8, f_3: Tstd_ui_Trail { v: Arc::new(__nm_Tstd_ui_Trail::C0) } }, f_2: 0u8 } }
}

impl NmSame for Tstd_ui_ChoiceItem { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if b.n == 0 { return false } b.n -= 1; true && self.f_0.same(&o.f_0, b) && self.f_1.same(&o.f_1, b) && self.f_2.same(&o.f_2, b) } }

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

impl NmSame for Tstd_ui_Color { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if b.n == 0 { return false } b.n -= 1; true && self.f_0.same(&o.f_0, b) && self.f_1.same(&o.f_1, b) && self.f_2.same(&o.f_2, b) && self.f_3.same(&o.f_3, b) } }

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
pub f_29: Tstd_ui_Color,
pub f_30: Tstd_ui_Color,
pub f_31: i32,
pub f_32: i32,
pub f_33: i32,
}

impl Tstd_ui_Controls {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Controls { f_0: 0i32, f_1: 0i32, f_2: 0i32, f_3: 0i32, f_4: 0u8, f_5: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_6: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_7: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_8: 0i32, f_9: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_10: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_11: 0i32, f_12: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_13: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_14: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_15: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_16: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_17: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_18: 0i32, f_19: 0u8, f_20: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_21: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_22: 0.0f64, f_23: 0u8, f_24: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_25: 0i32, f_26: Tstd_ui_Marks { f_0: Tstd_ui_Mask { f_0: 0u32, f_1: 0u32, f_2: Arc::new(Vec::new()) }, f_1: Tstd_ui_Mask { f_0: 0u32, f_1: 0u32, f_2: Arc::new(Vec::new()) }, f_2: Tstd_ui_Mask { f_0: 0u32, f_1: 0u32, f_2: Arc::new(Vec::new()) }, f_3: Tstd_ui_Mask { f_0: 0u32, f_1: 0u32, f_2: Arc::new(Vec::new()) } }, f_27: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_28: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_29: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_30: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_31: 0i32, f_32: 0i32, f_33: 0i32 } }
}

impl NmSame for Tstd_ui_Controls { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if b.n == 0 { return false } b.n -= 1; true && self.f_0.same(&o.f_0, b) && self.f_1.same(&o.f_1, b) && self.f_2.same(&o.f_2, b) && self.f_3.same(&o.f_3, b) && self.f_4.same(&o.f_4, b) && self.f_5.same(&o.f_5, b) && self.f_6.same(&o.f_6, b) && self.f_7.same(&o.f_7, b) && self.f_8.same(&o.f_8, b) && self.f_9.same(&o.f_9, b) && self.f_10.same(&o.f_10, b) && self.f_11.same(&o.f_11, b) && self.f_12.same(&o.f_12, b) && self.f_13.same(&o.f_13, b) && self.f_14.same(&o.f_14, b) && self.f_15.same(&o.f_15, b) && self.f_16.same(&o.f_16, b) && self.f_17.same(&o.f_17, b) && self.f_18.same(&o.f_18, b) && self.f_19.same(&o.f_19, b) && self.f_20.same(&o.f_20, b) && self.f_21.same(&o.f_21, b) && self.f_22.same(&o.f_22, b) && self.f_23.same(&o.f_23, b) && self.f_24.same(&o.f_24, b) && self.f_25.same(&o.f_25, b) && self.f_26.same(&o.f_26, b) && self.f_27.same(&o.f_27, b) && self.f_28.same(&o.f_28, b) && self.f_29.same(&o.f_29, b) && self.f_30.same(&o.f_30, b) && self.f_31.same(&o.f_31, b) && self.f_32.same(&o.f_32, b) && self.f_33.same(&o.f_33, b) } }

#[derive(Clone)]
pub enum __nm_Tstd_ui_Cursor {
C0,
C1(Tstd_ui_Mask, i32, i32),
C2,
}
#[derive(Clone)]
pub struct Tstd_ui_Cursor { pub v: Arc<__nm_Tstd_ui_Cursor> }

impl Tstd_ui_Cursor {
#[inline(never)]
pub fn __nm_zero() -> Self { __nm_cf0962dceb1101d35() }
}

impl NmSame for Tstd_ui_Cursor { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if Arc::ptr_eq(&self.v, &o.v) { return true } if b.n == 0 || b.d == 0 { return false } b.n -= 1; b.d -= 1; let r = match (&*self.v, &*o.v) { (__nm_Tstd_ui_Cursor::C0, __nm_Tstd_ui_Cursor::C0) => true, (__nm_Tstd_ui_Cursor::C1(x0, x1, x2), __nm_Tstd_ui_Cursor::C1(y0, y1, y2)) => true && x0.same(y0, b) && x1.same(y1, b) && x2.same(y2, b), (__nm_Tstd_ui_Cursor::C2, __nm_Tstd_ui_Cursor::C2) => true, _ => false }; b.d += 1; r } }

#[derive(Clone)]
pub enum __nm_Tstd_ui_Extent {
C0,
C1(u32, u32),
}
#[derive(Clone)]
pub struct Tstd_ui_Extent { pub v: Arc<__nm_Tstd_ui_Extent> }

impl Tstd_ui_Extent {
#[inline(never)]
pub fn __nm_zero() -> Self { __nm_cb387b4e9dccca8ce() }
}

impl NmSame for Tstd_ui_Extent { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if Arc::ptr_eq(&self.v, &o.v) { return true } if b.n == 0 || b.d == 0 { return false } b.n -= 1; b.d -= 1; let r = match (&*self.v, &*o.v) { (__nm_Tstd_ui_Extent::C0, __nm_Tstd_ui_Extent::C0) => true, (__nm_Tstd_ui_Extent::C1(x0, x1), __nm_Tstd_ui_Extent::C1(y0, y1)) => true && x0.same(y0, b) && x1.same(y1, b), _ => false }; b.d += 1; r } }

#[derive(Clone)]
pub struct Tstd_ui_Face {
pub f_0: Tstd_ui_Pic,
pub f_1: Tstd_ui_Text,
pub f_2: u8,
pub f_3: Tstd_ui_Trail,
}

impl Tstd_ui_Face {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Face { f_0: Tstd_ui_Pic { v: Arc::new(__nm_Tstd_ui_Pic::C0) }, f_1: Tstd_ui_Text { f_0: Arc::new(String::new()), f_1: 0.0f64, f_2: Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) }, f_3: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 } }, f_2: 0u8, f_3: Tstd_ui_Trail { v: Arc::new(__nm_Tstd_ui_Trail::C0) } } }
}

impl NmSame for Tstd_ui_Face { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if b.n == 0 { return false } b.n -= 1; true && self.f_0.same(&o.f_0, b) && self.f_1.same(&o.f_1, b) && self.f_2.same(&o.f_2, b) && self.f_3.same(&o.f_3, b) } }

#[derive(Clone)]
pub enum __nm_Tstd_ui_FitSnap {
C0,
C1,
}
#[derive(Clone)]
pub struct Tstd_ui_FitSnap { pub v: Arc<__nm_Tstd_ui_FitSnap> }

impl Tstd_ui_FitSnap {
#[inline(never)]
pub fn __nm_zero() -> Self { __nm_c14d8f4043c9f745c() }
}

impl NmSame for Tstd_ui_FitSnap { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if Arc::ptr_eq(&self.v, &o.v) { return true } if b.n == 0 || b.d == 0 { return false } b.n -= 1; b.d -= 1; let r = match (&*self.v, &*o.v) { (__nm_Tstd_ui_FitSnap::C0, __nm_Tstd_ui_FitSnap::C0) => true, (__nm_Tstd_ui_FitSnap::C1, __nm_Tstd_ui_FitSnap::C1) => true, _ => false }; b.d += 1; r } }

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
pub fn __nm_zero() -> Self { __nm_cc75374be2a7eced7() }
}

impl NmSame for Tstd_ui_Font { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if Arc::ptr_eq(&self.v, &o.v) { return true } if b.n == 0 || b.d == 0 { return false } b.n -= 1; b.d -= 1; let r = match (&*self.v, &*o.v) { (__nm_Tstd_ui_Font::C0, __nm_Tstd_ui_Font::C0) => true, (__nm_Tstd_ui_Font::C1, __nm_Tstd_ui_Font::C1) => true, (__nm_Tstd_ui_Font::C2, __nm_Tstd_ui_Font::C2) => true, _ => false }; b.d += 1; r } }

#[derive(Clone)]
pub struct Tstd_ui_Frame {
pub f_0: Tstd_ui_Style,
pub f_1: Tstd_ui_Color,
pub f_2: Arc<Vec<Tstd_ui_Node>>,
pub f_3: Arc<String>,
pub f_4: Arc<Vec<Tstd_app_Binding>>,
}

impl Tstd_ui_Frame {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Frame { f_0: Tstd_ui_Style { f_0: 0u8, f_1: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_2: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_3: 0.0f64, f_4: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_5: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_6: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_7: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_8: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_9: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_10: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_11: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_12: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_13: 0.0f64, f_14: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_15: Arc::new(Vec::new()), f_16: 0.0f64, f_17: 0.0f64, f_18: 0.0f64, f_19: 0.0f64, f_20: 0.0f64, f_21: 0.0f64, f_22: 0.0f64, f_23: 0.0f64, f_24: 0.0f64, f_25: 0.0f64, f_26: 0.0f64, f_27: Arc::new(Vec::new()), f_28: 0.0f64, f_29: Tstd_ui_Pressed { f_0: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_1: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_2: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_3: 0.0f64, f_4: 0i32 }, f_30: Tstd_ui_IconPalette { f_0: Arc::new(Vec::new()), f_1: Arc::new(Vec::new()), f_2: Arc::new(Vec::new()), f_3: Arc::new(Vec::new()) }, f_31: Tstd_ui_Tooltips { f_0: 0u8, f_1: 0u32, f_2: 0u8, f_3: Arc::new(String::new()), f_4: 0u32, f_5: 0u32, f_6: 0u32 }, f_32: Tstd_ui_Controls { f_0: 0i32, f_1: 0i32, f_2: 0i32, f_3: 0i32, f_4: 0u8, f_5: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_6: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_7: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_8: 0i32, f_9: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_10: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_11: 0i32, f_12: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_13: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_14: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_15: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_16: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_17: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_18: 0i32, f_19: 0u8, f_20: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_21: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_22: 0.0f64, f_23: 0u8, f_24: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_25: 0i32, f_26: Tstd_ui_Marks { f_0: Tstd_ui_Mask { f_0: 0u32, f_1: 0u32, f_2: Arc::new(Vec::new()) }, f_1: Tstd_ui_Mask { f_0: 0u32, f_1: 0u32, f_2: Arc::new(Vec::new()) }, f_2: Tstd_ui_Mask { f_0: 0u32, f_1: 0u32, f_2: Arc::new(Vec::new()) }, f_3: Tstd_ui_Mask { f_0: 0u32, f_1: 0u32, f_2: Arc::new(Vec::new()) } }, f_27: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_28: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_29: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_30: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_31: 0i32, f_32: 0i32, f_33: 0i32 } }, f_1: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_2: Arc::new(Vec::new()), f_3: Arc::new(String::new()), f_4: Arc::new(Vec::new()) } }
}

impl NmSame for Tstd_ui_Frame { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if b.n == 0 { return false } b.n -= 1; true && self.f_0.same(&o.f_0, b) && self.f_1.same(&o.f_1, b) && self.f_2.same(&o.f_2, b) && self.f_3.same(&o.f_3, b) && self.f_4.same(&o.f_4, b) } }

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

impl NmSame for Tstd_ui_Glyph { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if b.n == 0 { return false } b.n -= 1; true && self.f_0.same(&o.f_0, b) && self.f_1.same(&o.f_1, b) && self.f_2.same(&o.f_2, b) } }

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

impl NmSame for Tstd_ui_IconPalette { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if b.n == 0 { return false } b.n -= 1; true && self.f_0.same(&o.f_0, b) && self.f_1.same(&o.f_1, b) && self.f_2.same(&o.f_2, b) && self.f_3.same(&o.f_3, b) } }

#[derive(Clone)]
pub enum __nm_Tstd_ui_Key {
C0,
C1(u64),
C2(Arc<String>),
}
#[derive(Clone)]
pub struct Tstd_ui_Key { pub v: Arc<__nm_Tstd_ui_Key> }

impl Tstd_ui_Key {
#[inline(never)]
pub fn __nm_zero() -> Self { __nm_cd9d9d1905ee815bb() }
}

impl NmSame for Tstd_ui_Key { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if Arc::ptr_eq(&self.v, &o.v) { return true } if b.n == 0 || b.d == 0 { return false } b.n -= 1; b.d -= 1; let r = match (&*self.v, &*o.v) { (__nm_Tstd_ui_Key::C0, __nm_Tstd_ui_Key::C0) => true, (__nm_Tstd_ui_Key::C1(x0), __nm_Tstd_ui_Key::C1(y0)) => true && x0.same(y0, b), (__nm_Tstd_ui_Key::C2(x0), __nm_Tstd_ui_Key::C2(y0)) => true && x0.same(y0, b), _ => false }; b.d += 1; r } }

#[derive(Clone)]
pub struct Tstd_ui_Label {
pub f_0: u8,
pub f_1: Arc<String>,
}

impl Tstd_ui_Label {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Label { f_0: 0u8, f_1: Arc::new(String::new()) } }
}

impl NmSame for Tstd_ui_Label { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if b.n == 0 { return false } b.n -= 1; true && self.f_0.same(&o.f_0, b) && self.f_1.same(&o.f_1, b) } }

#[derive(Clone)]
pub enum __nm_Tstd_ui_Mark {
C0(i64, i64, i64, i64, f64, Tstd_ui_Color),
C1(i64, i64, i64, i64, f64, Tstd_ui_Color),
C2(i32, i32, u32, u32, Arc<Vec<u8>>, Tstd_ui_Color),
}
#[derive(Clone)]
pub struct Tstd_ui_Mark { pub v: Arc<__nm_Tstd_ui_Mark> }

impl Tstd_ui_Mark {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Mark { v: Arc::new(__nm_Tstd_ui_Mark::C0(0i64, 0i64, 0i64, 0i64, 0.0f64, Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 })) } }
}

impl NmSame for Tstd_ui_Mark { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if Arc::ptr_eq(&self.v, &o.v) { return true } if b.n == 0 || b.d == 0 { return false } b.n -= 1; b.d -= 1; let r = match (&*self.v, &*o.v) { (__nm_Tstd_ui_Mark::C0(x0, x1, x2, x3, x4, x5), __nm_Tstd_ui_Mark::C0(y0, y1, y2, y3, y4, y5)) => true && x0.same(y0, b) && x1.same(y1, b) && x2.same(y2, b) && x3.same(y3, b) && x4.same(y4, b) && x5.same(y5, b), (__nm_Tstd_ui_Mark::C1(x0, x1, x2, x3, x4, x5), __nm_Tstd_ui_Mark::C1(y0, y1, y2, y3, y4, y5)) => true && x0.same(y0, b) && x1.same(y1, b) && x2.same(y2, b) && x3.same(y3, b) && x4.same(y4, b) && x5.same(y5, b), (__nm_Tstd_ui_Mark::C2(x0, x1, x2, x3, x4, x5), __nm_Tstd_ui_Mark::C2(y0, y1, y2, y3, y4, y5)) => true && x0.same(y0, b) && x1.same(y1, b) && x2.same(y2, b) && x3.same(y3, b) && x4.same(y4, b) && x5.same(y5, b), _ => false }; b.d += 1; r } }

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

impl NmSame for Tstd_ui_Marks { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if b.n == 0 { return false } b.n -= 1; true && self.f_0.same(&o.f_0, b) && self.f_1.same(&o.f_1, b) && self.f_2.same(&o.f_2, b) && self.f_3.same(&o.f_3, b) } }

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

impl NmSame for Tstd_ui_Mask { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if b.n == 0 { return false } b.n -= 1; true && self.f_0.same(&o.f_0, b) && self.f_1.same(&o.f_1, b) && self.f_2.same(&o.f_2, b) } }

#[derive(Clone)]
pub struct Tstd_ui_Menu {
pub f_0: Tstd_ui_Name,
pub f_1: Tstd_ui_Label,
pub f_2: Arc<Vec<Tstd_ui_MenuItem>>,
pub f_3: Arc<String>,
pub f_4: Arc<String>,
}

impl Tstd_ui_Menu {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Menu { f_0: Tstd_ui_Name { f_0: Arc::new(String::new()) }, f_1: Tstd_ui_Label { f_0: 0u8, f_1: Arc::new(String::new()) }, f_2: Arc::new(Vec::new()), f_3: Arc::new(String::new()), f_4: Arc::new(String::new()) } }
}

impl NmSame for Tstd_ui_Menu { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if b.n == 0 { return false } b.n -= 1; true && self.f_0.same(&o.f_0, b) && self.f_1.same(&o.f_1, b) && self.f_2.same(&o.f_2, b) && self.f_3.same(&o.f_3, b) && self.f_4.same(&o.f_4, b) } }

#[derive(Clone)]
pub enum __nm_Tstd_ui_MenuItem {
C0(Tstd_ui_At, Tstd_ui_Label, Arc<String>, u8, u8, Arc<String>, Arc<String>),
C1,
C2(Tstd_ui_Name, Tstd_ui_Label, Arc<Vec<Tstd_ui_MenuItem>>, Arc<String>, Arc<String>),
}
#[derive(Clone)]
pub struct Tstd_ui_MenuItem { pub v: Arc<__nm_Tstd_ui_MenuItem> }

impl Tstd_ui_MenuItem {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(Tstd_ui_At { f_0: Tstd_ui_Name { f_0: Arc::new(String::new()) }, f_1: Tstd_ui_Key { v: Arc::new(__nm_Tstd_ui_Key::C0) }, f_2: Tstd_ui_Role { v: Arc::new(__nm_Tstd_ui_Role::C0) }, f_3: 0u32 }, Tstd_ui_Label { f_0: 0u8, f_1: Arc::new(String::new()) }, Arc::new(String::new()), 0u8, 0u8, Arc::new(String::new()), Arc::new(String::new()))) } }
}

impl NmSame for Tstd_ui_MenuItem { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if Arc::ptr_eq(&self.v, &o.v) { return true } if b.n == 0 || b.d == 0 { return false } b.n -= 1; b.d -= 1; let r = match (&*self.v, &*o.v) { (__nm_Tstd_ui_MenuItem::C0(x0, x1, x2, x3, x4, x5, x6), __nm_Tstd_ui_MenuItem::C0(y0, y1, y2, y3, y4, y5, y6)) => true && x0.same(y0, b) && x1.same(y1, b) && x2.same(y2, b) && x3.same(y3, b) && x4.same(y4, b) && x5.same(y5, b) && x6.same(y6, b), (__nm_Tstd_ui_MenuItem::C1, __nm_Tstd_ui_MenuItem::C1) => true, (__nm_Tstd_ui_MenuItem::C2(x0, x1, x2, x3, x4), __nm_Tstd_ui_MenuItem::C2(y0, y1, y2, y3, y4)) => true && x0.same(y0, b) && x1.same(y1, b) && x2.same(y2, b) && x3.same(y3, b) && x4.same(y4, b), _ => false }; b.d += 1; r } }

#[derive(Clone)]
pub struct Tstd_ui_Name {
pub f_0: Arc<String>,
}

impl Tstd_ui_Name {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Name { f_0: Arc::new(String::new()) } }
}

impl NmSame for Tstd_ui_Name { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if b.n == 0 { return false } b.n -= 1; true && self.f_0.same(&o.f_0, b) } }

#[derive(Clone)]
pub enum __nm_Tstd_ui_Node {
C0(Tstd_ui_Rect, Tstd_ui_Color),
C1(Tstd_ui_Rect, f64, Tstd_ui_Color),
C2(i32, i32, i32, i32, f64, Tstd_ui_Color),
C3(Tstd_ui_Rect, Tstd_ui_Text, Tstd_ui_Align, Tstd_ui_Align),
C4(Tstd_ui_At, Tstd_ui_Rect, Tstd_ui_Label, Tstd_ui_Text, u8, u8, Arc<String>, Arc<String>),
C5(Tstd_ui_At, Tstd_ui_Rect, Tstd_ui_Label, Arc<String>, Arc<String>, Arc<String>),
C6(Tstd_ui_At, Tstd_ui_Rect, Tstd_ui_Label, i64, i64, i64, Arc<String>, Arc<String>),
C7(Tstd_ui_At, Tstd_ui_Rect, Tstd_ui_Label, u32, u32, Arc<Vec<u32>>, u64, Tstd_ui_Rect, Arc<String>, Arc<String>),
C8(Tstd_ui_Rect, Arc<Vec<Tstd_ui_Node>>),
C9(Tstd_ui_Rect, Arc<Vec<Tstd_ui_Menu>>),
C10(Tstd_ui_Rect, Tstd_ui_Mask, Tstd_ui_Color),
C11(Tstd_ui_At, Tstd_ui_Rect, Tstd_ui_Label, Tstd_ui_Mask, u8, u8, Arc<String>, Arc<String>),
C12(Tstd_ui_Rect, Tstd_ui_Glyph, u8),
C13(Tstd_ui_At, Tstd_ui_Rect, Tstd_ui_Label, Tstd_ui_Glyph, u8, u8, Arc<String>, Arc<String>),
C14(Tstd_ui_Rect, Tstd_ui_Label, Arc<String>, Arc<String>),
C15(Tstd_ui_At, Tstd_ui_Rect, Tstd_ui_Label, Tstd_ui_SurfaceView, Arc<Vec<Tstd_ui_Mark>>, Arc<String>, Arc<String>),
C16(Tstd_ui_Rect, Tstd_ui_Color, Tstd_ui_Color, f64, u8),
C17(Tstd_ui_At, Tstd_ui_Rect, Tstd_ui_Label, Tstd_ui_Face, u8, u8, Arc<String>, Arc<String>),
C18(Tstd_ui_At, Tstd_ui_Rect, Tstd_ui_Label, Tstd_ui_Face, Arc<Vec<Tstd_ui_ChoiceItem>>, u32, u8, Arc<String>, Arc<String>),
C19(Tstd_ui_At, Tstd_ui_Rect, Tstd_ui_Label, u8, Tstd_ui_Text, u8, Arc<String>, Arc<String>),
C20(Tstd_ui_At, Tstd_ui_Rect, Tstd_ui_Label, i64, i64, i64, i64, u8, Arc<String>, Arc<String>),
C21(Tstd_ui_At, Tstd_ui_Rect, Tstd_ui_Label, i64, i64, i64, i64, u8, Arc<String>, Arc<String>),
C22(Tstd_ui_At, Tstd_ui_Rect, Tstd_ui_Label, u32, Tstd_ui_Backdrop, Arc<String>, Arc<String>),
C23(Tstd_ui_At, Tstd_ui_Rect, Tstd_ui_Label, Tstd_ui_Face, u8, u8, Arc<String>, Arc<String>),
C24(Tstd_ui_At, Tstd_ui_Rect, Tstd_ui_Label, u8, u8, Arc<String>, Arc<String>, Arc<Vec<Tstd_ui_Node>>),
C25(Tstd_ui_Rect, Tstd_ui_Label, Arc<Vec<Tstd_ui_Node>>),
C26(Tstd_ui_Rect, Tstd_ui_At, Tstd_ui_Scope, Tstd_ui_Label, Arc<Vec<Tstd_ui_Node>>),
C27(Tstd_ui_Rect, Tstd_ui_At, Tstd_ui_Text, Tstd_ui_Align, Tstd_ui_Align),
C28(Tstd_ui_At, Tstd_ui_Rect, Tstd_ui_Label, Arc<Vec<Tstd_ui_TabItem>>, u32),
C29(Tstd_ui_At, Tstd_ui_Rect, Tstd_ui_Label, Tstd_ui_Face, u8, u8, Arc<String>, Arc<String>),
}
#[derive(Clone)]
pub struct Tstd_ui_Node { pub v: Arc<__nm_Tstd_ui_Node> }

impl Tstd_ui_Node {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(Tstd_ui_Rect { f_0: 0i32, f_1: 0i32, f_2: 0i32, f_3: 0i32 }, Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 })) } }
}

impl NmSame for Tstd_ui_Node { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if Arc::ptr_eq(&self.v, &o.v) { return true } if b.n == 0 || b.d == 0 { return false } b.n -= 1; b.d -= 1; let r = match (&*self.v, &*o.v) { (__nm_Tstd_ui_Node::C0(x0, x1), __nm_Tstd_ui_Node::C0(y0, y1)) => true && x0.same(y0, b) && x1.same(y1, b), (__nm_Tstd_ui_Node::C1(x0, x1, x2), __nm_Tstd_ui_Node::C1(y0, y1, y2)) => true && x0.same(y0, b) && x1.same(y1, b) && x2.same(y2, b), (__nm_Tstd_ui_Node::C2(x0, x1, x2, x3, x4, x5), __nm_Tstd_ui_Node::C2(y0, y1, y2, y3, y4, y5)) => true && x0.same(y0, b) && x1.same(y1, b) && x2.same(y2, b) && x3.same(y3, b) && x4.same(y4, b) && x5.same(y5, b), (__nm_Tstd_ui_Node::C3(x0, x1, x2, x3), __nm_Tstd_ui_Node::C3(y0, y1, y2, y3)) => true && x0.same(y0, b) && x1.same(y1, b) && x2.same(y2, b) && x3.same(y3, b), (__nm_Tstd_ui_Node::C4(x0, x1, x2, x3, x4, x5, x6, x7), __nm_Tstd_ui_Node::C4(y0, y1, y2, y3, y4, y5, y6, y7)) => true && x0.same(y0, b) && x1.same(y1, b) && x2.same(y2, b) && x3.same(y3, b) && x4.same(y4, b) && x5.same(y5, b) && x6.same(y6, b) && x7.same(y7, b), (__nm_Tstd_ui_Node::C5(x0, x1, x2, x3, x4, x5), __nm_Tstd_ui_Node::C5(y0, y1, y2, y3, y4, y5)) => true && x0.same(y0, b) && x1.same(y1, b) && x2.same(y2, b) && x3.same(y3, b) && x4.same(y4, b) && x5.same(y5, b), (__nm_Tstd_ui_Node::C6(x0, x1, x2, x3, x4, x5, x6, x7), __nm_Tstd_ui_Node::C6(y0, y1, y2, y3, y4, y5, y6, y7)) => true && x0.same(y0, b) && x1.same(y1, b) && x2.same(y2, b) && x3.same(y3, b) && x4.same(y4, b) && x5.same(y5, b) && x6.same(y6, b) && x7.same(y7, b), (__nm_Tstd_ui_Node::C7(x0, x1, x2, x3, x4, x5, x6, x7, x8, x9), __nm_Tstd_ui_Node::C7(y0, y1, y2, y3, y4, y5, y6, y7, y8, y9)) => true && x0.same(y0, b) && x1.same(y1, b) && x2.same(y2, b) && x3.same(y3, b) && x4.same(y4, b) && x5.same(y5, b) && x6.same(y6, b) && x7.same(y7, b) && x8.same(y8, b) && x9.same(y9, b), (__nm_Tstd_ui_Node::C8(x0, x1), __nm_Tstd_ui_Node::C8(y0, y1)) => true && x0.same(y0, b) && x1.same(y1, b), (__nm_Tstd_ui_Node::C9(x0, x1), __nm_Tstd_ui_Node::C9(y0, y1)) => true && x0.same(y0, b) && x1.same(y1, b), (__nm_Tstd_ui_Node::C10(x0, x1, x2), __nm_Tstd_ui_Node::C10(y0, y1, y2)) => true && x0.same(y0, b) && x1.same(y1, b) && x2.same(y2, b), (__nm_Tstd_ui_Node::C11(x0, x1, x2, x3, x4, x5, x6, x7), __nm_Tstd_ui_Node::C11(y0, y1, y2, y3, y4, y5, y6, y7)) => true && x0.same(y0, b) && x1.same(y1, b) && x2.same(y2, b) && x3.same(y3, b) && x4.same(y4, b) && x5.same(y5, b) && x6.same(y6, b) && x7.same(y7, b), (__nm_Tstd_ui_Node::C12(x0, x1, x2), __nm_Tstd_ui_Node::C12(y0, y1, y2)) => true && x0.same(y0, b) && x1.same(y1, b) && x2.same(y2, b), (__nm_Tstd_ui_Node::C13(x0, x1, x2, x3, x4, x5, x6, x7), __nm_Tstd_ui_Node::C13(y0, y1, y2, y3, y4, y5, y6, y7)) => true && x0.same(y0, b) && x1.same(y1, b) && x2.same(y2, b) && x3.same(y3, b) && x4.same(y4, b) && x5.same(y5, b) && x6.same(y6, b) && x7.same(y7, b), (__nm_Tstd_ui_Node::C14(x0, x1, x2, x3), __nm_Tstd_ui_Node::C14(y0, y1, y2, y3)) => true && x0.same(y0, b) && x1.same(y1, b) && x2.same(y2, b) && x3.same(y3, b), (__nm_Tstd_ui_Node::C15(x0, x1, x2, x3, x4, x5, x6), __nm_Tstd_ui_Node::C15(y0, y1, y2, y3, y4, y5, y6)) => true && x0.same(y0, b) && x1.same(y1, b) && x2.same(y2, b) && x3.same(y3, b) && x4.same(y4, b) && x5.same(y5, b) && x6.same(y6, b), (__nm_Tstd_ui_Node::C16(x0, x1, x2, x3, x4), __nm_Tstd_ui_Node::C16(y0, y1, y2, y3, y4)) => true && x0.same(y0, b) && x1.same(y1, b) && x2.same(y2, b) && x3.same(y3, b) && x4.same(y4, b), (__nm_Tstd_ui_Node::C17(x0, x1, x2, x3, x4, x5, x6, x7), __nm_Tstd_ui_Node::C17(y0, y1, y2, y3, y4, y5, y6, y7)) => true && x0.same(y0, b) && x1.same(y1, b) && x2.same(y2, b) && x3.same(y3, b) && x4.same(y4, b) && x5.same(y5, b) && x6.same(y6, b) && x7.same(y7, b), (__nm_Tstd_ui_Node::C18(x0, x1, x2, x3, x4, x5, x6, x7, x8), __nm_Tstd_ui_Node::C18(y0, y1, y2, y3, y4, y5, y6, y7, y8)) => true && x0.same(y0, b) && x1.same(y1, b) && x2.same(y2, b) && x3.same(y3, b) && x4.same(y4, b) && x5.same(y5, b) && x6.same(y6, b) && x7.same(y7, b) && x8.same(y8, b), (__nm_Tstd_ui_Node::C19(x0, x1, x2, x3, x4, x5, x6, x7), __nm_Tstd_ui_Node::C19(y0, y1, y2, y3, y4, y5, y6, y7)) => true && x0.same(y0, b) && x1.same(y1, b) && x2.same(y2, b) && x3.same(y3, b) && x4.same(y4, b) && x5.same(y5, b) && x6.same(y6, b) && x7.same(y7, b), (__nm_Tstd_ui_Node::C20(x0, x1, x2, x3, x4, x5, x6, x7, x8, x9), __nm_Tstd_ui_Node::C20(y0, y1, y2, y3, y4, y5, y6, y7, y8, y9)) => true && x0.same(y0, b) && x1.same(y1, b) && x2.same(y2, b) && x3.same(y3, b) && x4.same(y4, b) && x5.same(y5, b) && x6.same(y6, b) && x7.same(y7, b) && x8.same(y8, b) && x9.same(y9, b), (__nm_Tstd_ui_Node::C21(x0, x1, x2, x3, x4, x5, x6, x7, x8, x9), __nm_Tstd_ui_Node::C21(y0, y1, y2, y3, y4, y5, y6, y7, y8, y9)) => true && x0.same(y0, b) && x1.same(y1, b) && x2.same(y2, b) && x3.same(y3, b) && x4.same(y4, b) && x5.same(y5, b) && x6.same(y6, b) && x7.same(y7, b) && x8.same(y8, b) && x9.same(y9, b), (__nm_Tstd_ui_Node::C22(x0, x1, x2, x3, x4, x5, x6), __nm_Tstd_ui_Node::C22(y0, y1, y2, y3, y4, y5, y6)) => true && x0.same(y0, b) && x1.same(y1, b) && x2.same(y2, b) && x3.same(y3, b) && x4.same(y4, b) && x5.same(y5, b) && x6.same(y6, b), (__nm_Tstd_ui_Node::C23(x0, x1, x2, x3, x4, x5, x6, x7), __nm_Tstd_ui_Node::C23(y0, y1, y2, y3, y4, y5, y6, y7)) => true && x0.same(y0, b) && x1.same(y1, b) && x2.same(y2, b) && x3.same(y3, b) && x4.same(y4, b) && x5.same(y5, b) && x6.same(y6, b) && x7.same(y7, b), (__nm_Tstd_ui_Node::C24(x0, x1, x2, x3, x4, x5, x6, x7), __nm_Tstd_ui_Node::C24(y0, y1, y2, y3, y4, y5, y6, y7)) => true && x0.same(y0, b) && x1.same(y1, b) && x2.same(y2, b) && x3.same(y3, b) && x4.same(y4, b) && x5.same(y5, b) && x6.same(y6, b) && x7.same(y7, b), (__nm_Tstd_ui_Node::C25(x0, x1, x2), __nm_Tstd_ui_Node::C25(y0, y1, y2)) => true && x0.same(y0, b) && x1.same(y1, b) && x2.same(y2, b), (__nm_Tstd_ui_Node::C26(x0, x1, x2, x3, x4), __nm_Tstd_ui_Node::C26(y0, y1, y2, y3, y4)) => true && x0.same(y0, b) && x1.same(y1, b) && x2.same(y2, b) && x3.same(y3, b) && x4.same(y4, b), (__nm_Tstd_ui_Node::C27(x0, x1, x2, x3, x4), __nm_Tstd_ui_Node::C27(y0, y1, y2, y3, y4)) => true && x0.same(y0, b) && x1.same(y1, b) && x2.same(y2, b) && x3.same(y3, b) && x4.same(y4, b), (__nm_Tstd_ui_Node::C28(x0, x1, x2, x3, x4), __nm_Tstd_ui_Node::C28(y0, y1, y2, y3, y4)) => true && x0.same(y0, b) && x1.same(y1, b) && x2.same(y2, b) && x3.same(y3, b) && x4.same(y4, b), (__nm_Tstd_ui_Node::C29(x0, x1, x2, x3, x4, x5, x6, x7), __nm_Tstd_ui_Node::C29(y0, y1, y2, y3, y4, y5, y6, y7)) => true && x0.same(y0, b) && x1.same(y1, b) && x2.same(y2, b) && x3.same(y3, b) && x4.same(y4, b) && x5.same(y5, b) && x6.same(y6, b) && x7.same(y7, b), _ => false }; b.d += 1; r } }

#[derive(Clone)]
pub enum __nm_Tstd_ui_Pic {
C0,
C1(Arc<String>, Tstd_ui_Glyph),
C2(Arc<String>, Tstd_ui_Mask),
}
#[derive(Clone)]
pub struct Tstd_ui_Pic { pub v: Arc<__nm_Tstd_ui_Pic> }

impl Tstd_ui_Pic {
#[inline(never)]
pub fn __nm_zero() -> Self { __nm_c287869757a7b4c44() }
}

impl NmSame for Tstd_ui_Pic { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if Arc::ptr_eq(&self.v, &o.v) { return true } if b.n == 0 || b.d == 0 { return false } b.n -= 1; b.d -= 1; let r = match (&*self.v, &*o.v) { (__nm_Tstd_ui_Pic::C0, __nm_Tstd_ui_Pic::C0) => true, (__nm_Tstd_ui_Pic::C1(x0, x1), __nm_Tstd_ui_Pic::C1(y0, y1)) => true && x0.same(y0, b) && x1.same(y1, b), (__nm_Tstd_ui_Pic::C2(x0, x1), __nm_Tstd_ui_Pic::C2(y0, y1)) => true && x0.same(y0, b) && x1.same(y1, b), _ => false }; b.d += 1; r } }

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

impl NmSame for Tstd_ui_Pressed { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if b.n == 0 { return false } b.n -= 1; true && self.f_0.same(&o.f_0, b) && self.f_1.same(&o.f_1, b) && self.f_2.same(&o.f_2, b) && self.f_3.same(&o.f_3, b) && self.f_4.same(&o.f_4, b) } }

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

impl NmSame for Tstd_ui_Rect { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if b.n == 0 { return false } b.n -= 1; true && self.f_0.same(&o.f_0, b) && self.f_1.same(&o.f_1, b) && self.f_2.same(&o.f_2, b) && self.f_3.same(&o.f_3, b) } }

#[derive(Clone)]
pub enum __nm_Tstd_ui_Role {
C0,
C1,
C2,
}
#[derive(Clone)]
pub struct Tstd_ui_Role { pub v: Arc<__nm_Tstd_ui_Role> }

impl Tstd_ui_Role {
#[inline(never)]
pub fn __nm_zero() -> Self { __nm_c2b99c9a6c24fc188() }
}

impl NmSame for Tstd_ui_Role { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if Arc::ptr_eq(&self.v, &o.v) { return true } if b.n == 0 || b.d == 0 { return false } b.n -= 1; b.d -= 1; let r = match (&*self.v, &*o.v) { (__nm_Tstd_ui_Role::C0, __nm_Tstd_ui_Role::C0) => true, (__nm_Tstd_ui_Role::C1, __nm_Tstd_ui_Role::C1) => true, (__nm_Tstd_ui_Role::C2, __nm_Tstd_ui_Role::C2) => true, _ => false }; b.d += 1; r } }

#[derive(Clone)]
pub enum __nm_Tstd_ui_Scope {
C0,
C1(Tstd_ui_Extent),
C2,
C3,
C4,
C5,
C6,
}
#[derive(Clone)]
pub struct Tstd_ui_Scope { pub v: Arc<__nm_Tstd_ui_Scope> }

impl Tstd_ui_Scope {
#[inline(never)]
pub fn __nm_zero() -> Self { __nm_cbabc133c133ee521() }
}

impl NmSame for Tstd_ui_Scope { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if Arc::ptr_eq(&self.v, &o.v) { return true } if b.n == 0 || b.d == 0 { return false } b.n -= 1; b.d -= 1; let r = match (&*self.v, &*o.v) { (__nm_Tstd_ui_Scope::C0, __nm_Tstd_ui_Scope::C0) => true, (__nm_Tstd_ui_Scope::C1(x0), __nm_Tstd_ui_Scope::C1(y0)) => true && x0.same(y0, b), (__nm_Tstd_ui_Scope::C2, __nm_Tstd_ui_Scope::C2) => true, (__nm_Tstd_ui_Scope::C3, __nm_Tstd_ui_Scope::C3) => true, (__nm_Tstd_ui_Scope::C4, __nm_Tstd_ui_Scope::C4) => true, (__nm_Tstd_ui_Scope::C5, __nm_Tstd_ui_Scope::C5) => true, (__nm_Tstd_ui_Scope::C6, __nm_Tstd_ui_Scope::C6) => true, _ => false }; b.d += 1; r } }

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
pub fn __nm_zero() -> Self { Tstd_ui_Style { f_0: 0u8, f_1: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_2: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_3: 0.0f64, f_4: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_5: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_6: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_7: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_8: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_9: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_10: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_11: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_12: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_13: 0.0f64, f_14: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_15: Arc::new(Vec::new()), f_16: 0.0f64, f_17: 0.0f64, f_18: 0.0f64, f_19: 0.0f64, f_20: 0.0f64, f_21: 0.0f64, f_22: 0.0f64, f_23: 0.0f64, f_24: 0.0f64, f_25: 0.0f64, f_26: 0.0f64, f_27: Arc::new(Vec::new()), f_28: 0.0f64, f_29: Tstd_ui_Pressed { f_0: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_1: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_2: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_3: 0.0f64, f_4: 0i32 }, f_30: Tstd_ui_IconPalette { f_0: Arc::new(Vec::new()), f_1: Arc::new(Vec::new()), f_2: Arc::new(Vec::new()), f_3: Arc::new(Vec::new()) }, f_31: Tstd_ui_Tooltips { f_0: 0u8, f_1: 0u32, f_2: 0u8, f_3: Arc::new(String::new()), f_4: 0u32, f_5: 0u32, f_6: 0u32 }, f_32: Tstd_ui_Controls { f_0: 0i32, f_1: 0i32, f_2: 0i32, f_3: 0i32, f_4: 0u8, f_5: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_6: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_7: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_8: 0i32, f_9: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_10: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_11: 0i32, f_12: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_13: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_14: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_15: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_16: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_17: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_18: 0i32, f_19: 0u8, f_20: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_21: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_22: 0.0f64, f_23: 0u8, f_24: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_25: 0i32, f_26: Tstd_ui_Marks { f_0: Tstd_ui_Mask { f_0: 0u32, f_1: 0u32, f_2: Arc::new(Vec::new()) }, f_1: Tstd_ui_Mask { f_0: 0u32, f_1: 0u32, f_2: Arc::new(Vec::new()) }, f_2: Tstd_ui_Mask { f_0: 0u32, f_1: 0u32, f_2: Arc::new(Vec::new()) }, f_3: Tstd_ui_Mask { f_0: 0u32, f_1: 0u32, f_2: Arc::new(Vec::new()) } }, f_27: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_28: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_29: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_30: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 }, f_31: 0i32, f_32: 0i32, f_33: 0i32 } } }
}

impl NmSame for Tstd_ui_Style { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if b.n == 0 { return false } b.n -= 1; true && self.f_0.same(&o.f_0, b) && self.f_1.same(&o.f_1, b) && self.f_2.same(&o.f_2, b) && self.f_3.same(&o.f_3, b) && self.f_4.same(&o.f_4, b) && self.f_5.same(&o.f_5, b) && self.f_6.same(&o.f_6, b) && self.f_7.same(&o.f_7, b) && self.f_8.same(&o.f_8, b) && self.f_9.same(&o.f_9, b) && self.f_10.same(&o.f_10, b) && self.f_11.same(&o.f_11, b) && self.f_12.same(&o.f_12, b) && self.f_13.same(&o.f_13, b) && self.f_14.same(&o.f_14, b) && self.f_15.same(&o.f_15, b) && self.f_16.same(&o.f_16, b) && self.f_17.same(&o.f_17, b) && self.f_18.same(&o.f_18, b) && self.f_19.same(&o.f_19, b) && self.f_20.same(&o.f_20, b) && self.f_21.same(&o.f_21, b) && self.f_22.same(&o.f_22, b) && self.f_23.same(&o.f_23, b) && self.f_24.same(&o.f_24, b) && self.f_25.same(&o.f_25, b) && self.f_26.same(&o.f_26, b) && self.f_27.same(&o.f_27, b) && self.f_28.same(&o.f_28, b) && self.f_29.same(&o.f_29, b) && self.f_30.same(&o.f_30, b) && self.f_31.same(&o.f_31, b) && self.f_32.same(&o.f_32, b) } }

#[derive(Clone)]
pub struct Tstd_ui_SurfaceView {
pub f_0: u32,
pub f_1: Tstd_ui_Zoom,
pub f_2: i64,
pub f_3: i64,
pub f_4: Arc<Vec<u32>>,
pub f_5: Tstd_ui_Backdrop,
pub f_6: u8,
pub f_7: Tstd_ui_Cursor,
}

impl Tstd_ui_SurfaceView {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_SurfaceView { f_0: 0u32, f_1: Tstd_ui_Zoom { v: Arc::new(__nm_Tstd_ui_Zoom::C0(Tstd_ui_FitSnap { v: Arc::new(__nm_Tstd_ui_FitSnap::C0) }, 0u32)) }, f_2: 0i64, f_3: 0i64, f_4: Arc::new(Vec::new()), f_5: Tstd_ui_Backdrop { v: Arc::new(__nm_Tstd_ui_Backdrop::C0) }, f_6: 0u8, f_7: Tstd_ui_Cursor { v: Arc::new(__nm_Tstd_ui_Cursor::C0) } } }
}

impl NmSame for Tstd_ui_SurfaceView { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if b.n == 0 { return false } b.n -= 1; true && self.f_0.same(&o.f_0, b) && self.f_1.same(&o.f_1, b) && self.f_2.same(&o.f_2, b) && self.f_3.same(&o.f_3, b) && self.f_4.same(&o.f_4, b) && self.f_5.same(&o.f_5, b) && self.f_6.same(&o.f_6, b) && self.f_7.same(&o.f_7, b) } }

#[derive(Clone)]
pub struct Tstd_ui_TabItem {
pub f_0: Tstd_ui_At,
pub f_1: Tstd_ui_Label,
pub f_2: Tstd_ui_Face,
pub f_3: u8,
pub f_4: Arc<String>,
pub f_5: Arc<String>,
}

impl Tstd_ui_TabItem {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_TabItem { f_0: Tstd_ui_At { f_0: Tstd_ui_Name { f_0: Arc::new(String::new()) }, f_1: Tstd_ui_Key { v: Arc::new(__nm_Tstd_ui_Key::C0) }, f_2: Tstd_ui_Role { v: Arc::new(__nm_Tstd_ui_Role::C0) }, f_3: 0u32 }, f_1: Tstd_ui_Label { f_0: 0u8, f_1: Arc::new(String::new()) }, f_2: Tstd_ui_Face { f_0: Tstd_ui_Pic { v: Arc::new(__nm_Tstd_ui_Pic::C0) }, f_1: Tstd_ui_Text { f_0: Arc::new(String::new()), f_1: 0.0f64, f_2: Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) }, f_3: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 } }, f_2: 0u8, f_3: Tstd_ui_Trail { v: Arc::new(__nm_Tstd_ui_Trail::C0) } }, f_3: 0u8, f_4: Arc::new(String::new()), f_5: Arc::new(String::new()) } }
}

impl NmSame for Tstd_ui_TabItem { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if b.n == 0 { return false } b.n -= 1; true && self.f_0.same(&o.f_0, b) && self.f_1.same(&o.f_1, b) && self.f_2.same(&o.f_2, b) && self.f_3.same(&o.f_3, b) && self.f_4.same(&o.f_4, b) && self.f_5.same(&o.f_5, b) } }

#[derive(Clone)]
pub struct Tstd_ui_Text {
pub f_0: Arc<String>,
pub f_1: f64,
pub f_2: Tstd_ui_Font,
pub f_3: Tstd_ui_Color,
}

impl Tstd_ui_Text {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Text { f_0: Arc::new(String::new()), f_1: 0.0f64, f_2: Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) }, f_3: Tstd_ui_Color { f_0: 0u8, f_1: 0u8, f_2: 0u8, f_3: 0u8 } } }
}

impl NmSame for Tstd_ui_Text { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if b.n == 0 { return false } b.n -= 1; true && self.f_0.same(&o.f_0, b) && self.f_1.same(&o.f_1, b) && self.f_2.same(&o.f_2, b) && self.f_3.same(&o.f_3, b) } }

#[derive(Clone)]
pub struct Tstd_ui_TextStyle {
pub f_0: Arc<String>,
pub f_1: f64,
pub f_2: Tstd_ui_Font,
}

impl Tstd_ui_TextStyle {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_TextStyle { f_0: Arc::new(String::new()), f_1: 0.0f64, f_2: Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) } } }
}

impl NmSame for Tstd_ui_TextStyle { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if b.n == 0 { return false } b.n -= 1; true && self.f_0.same(&o.f_0, b) && self.f_1.same(&o.f_1, b) && self.f_2.same(&o.f_2, b) } }

#[derive(Clone)]
pub struct Tstd_ui_Tooltips {
pub f_0: u8,
pub f_1: u32,
pub f_2: u8,
pub f_3: Arc<String>,
pub f_4: u32,
pub f_5: u32,
pub f_6: u32,
}

impl Tstd_ui_Tooltips {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Tooltips { f_0: 0u8, f_1: 0u32, f_2: 0u8, f_3: Arc::new(String::new()), f_4: 0u32, f_5: 0u32, f_6: 0u32 } }
}

impl NmSame for Tstd_ui_Tooltips { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if b.n == 0 { return false } b.n -= 1; true && self.f_0.same(&o.f_0, b) && self.f_1.same(&o.f_1, b) && self.f_2.same(&o.f_2, b) && self.f_3.same(&o.f_3, b) && self.f_4.same(&o.f_4, b) && self.f_5.same(&o.f_5, b) && self.f_6.same(&o.f_6, b) } }

#[derive(Clone)]
pub enum __nm_Tstd_ui_Trail {
C0,
C1,
}
#[derive(Clone)]
pub struct Tstd_ui_Trail { pub v: Arc<__nm_Tstd_ui_Trail> }

impl Tstd_ui_Trail {
#[inline(never)]
pub fn __nm_zero() -> Self { __nm_c6dee72f2a91689e9() }
}

impl NmSame for Tstd_ui_Trail { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if Arc::ptr_eq(&self.v, &o.v) { return true } if b.n == 0 || b.d == 0 { return false } b.n -= 1; b.d -= 1; let r = match (&*self.v, &*o.v) { (__nm_Tstd_ui_Trail::C0, __nm_Tstd_ui_Trail::C0) => true, (__nm_Tstd_ui_Trail::C1, __nm_Tstd_ui_Trail::C1) => true, _ => false }; b.d += 1; r } }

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

impl NmSame for Tstd_ui_WidgetVisuals { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if b.n == 0 { return false } b.n -= 1; true && self.f_0.same(&o.f_0, b) && self.f_1.same(&o.f_1, b) && self.f_2.same(&o.f_2, b) && self.f_3.same(&o.f_3, b) && self.f_4.same(&o.f_4, b) && self.f_5.same(&o.f_5, b) && self.f_6.same(&o.f_6, b) && self.f_7.same(&o.f_7, b) } }

#[derive(Clone)]
pub enum __nm_Tstd_ui_Zoom {
C0(Tstd_ui_FitSnap, u32),
C1(u32),
}
#[derive(Clone)]
pub struct Tstd_ui_Zoom { pub v: Arc<__nm_Tstd_ui_Zoom> }

impl Tstd_ui_Zoom {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Zoom { v: Arc::new(__nm_Tstd_ui_Zoom::C0(Tstd_ui_FitSnap { v: Arc::new(__nm_Tstd_ui_FitSnap::C0) }, 0u32)) } }
}

impl NmSame for Tstd_ui_Zoom { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if Arc::ptr_eq(&self.v, &o.v) { return true } if b.n == 0 || b.d == 0 { return false } b.n -= 1; b.d -= 1; let r = match (&*self.v, &*o.v) { (__nm_Tstd_ui_Zoom::C0(x0, x1), __nm_Tstd_ui_Zoom::C0(y0, y1)) => true && x0.same(y0, b) && x1.same(y1, b), (__nm_Tstd_ui_Zoom::C1(x0), __nm_Tstd_ui_Zoom::C1(y0)) => true && x0.same(y0, b), _ => false }; b.d += 1; r } }

pub fn k_std_ui_name_4afe3c10(mut a0: Arc<String>) -> Tstd_ui_Name {
return Tstd_ui_Name { f_0: a0 };
}

struct __nm_Ks {
__nm_c14d8f4043c9f745c: std::cell::RefCell<Option<Tstd_ui_FitSnap>>,
__nm_c25e1f831a4310fe2: std::cell::RefCell<Option<Tstd_app_ClickSource>>,
__nm_c287869757a7b4c44: std::cell::RefCell<Option<Tstd_ui_Pic>>,
__nm_c2b99c9a6c24fc188: std::cell::RefCell<Option<Tstd_ui_Role>>,
__nm_c50312e1e0d170c62: std::cell::RefCell<Option<Tstd_app_MouseButton>>,
__nm_c6d837856eb8e4099: std::cell::RefCell<Option<Tstd_ui_Backdrop>>,
__nm_c6dee72f2a91689e9: std::cell::RefCell<Option<Tstd_ui_Trail>>,
__nm_cae1395b87290576d: std::cell::RefCell<Option<Tstd_ui_Align>>,
__nm_cb387b4e9dccca8ce: std::cell::RefCell<Option<Tstd_ui_Extent>>,
__nm_cbabc133c133ee521: std::cell::RefCell<Option<Tstd_ui_Scope>>,
__nm_cc75374be2a7eced7: std::cell::RefCell<Option<Tstd_ui_Font>>,
__nm_cd9d9d1905ee815bb: std::cell::RefCell<Option<Tstd_ui_Key>>,
__nm_cf0962dceb1101d35: std::cell::RefCell<Option<Tstd_ui_Cursor>>,
}
thread_local! { static __NM_KS: __nm_Ks = const { __nm_Ks { __nm_c14d8f4043c9f745c: std::cell::RefCell::new(None), __nm_c25e1f831a4310fe2: std::cell::RefCell::new(None), __nm_c287869757a7b4c44: std::cell::RefCell::new(None), __nm_c2b99c9a6c24fc188: std::cell::RefCell::new(None), __nm_c50312e1e0d170c62: std::cell::RefCell::new(None), __nm_c6d837856eb8e4099: std::cell::RefCell::new(None), __nm_c6dee72f2a91689e9: std::cell::RefCell::new(None), __nm_cae1395b87290576d: std::cell::RefCell::new(None), __nm_cb387b4e9dccca8ce: std::cell::RefCell::new(None), __nm_cbabc133c133ee521: std::cell::RefCell::new(None), __nm_cc75374be2a7eced7: std::cell::RefCell::new(None), __nm_cd9d9d1905ee815bb: std::cell::RefCell::new(None), __nm_cf0962dceb1101d35: std::cell::RefCell::new(None), } }; }
#[inline]
fn __nm_c14d8f4043c9f745c() -> Tstd_ui_FitSnap { __NM_KS.with(|k| __nm_kget(&k.__nm_c14d8f4043c9f745c, || Tstd_ui_FitSnap { v: Arc::new(__nm_Tstd_ui_FitSnap::C0) })) }
#[inline]
fn __nm_c25e1f831a4310fe2() -> Tstd_app_ClickSource { __NM_KS.with(|k| __nm_kget(&k.__nm_c25e1f831a4310fe2, || Tstd_app_ClickSource { v: Arc::new(__nm_Tstd_app_ClickSource::C0) })) }
#[inline]
fn __nm_c287869757a7b4c44() -> Tstd_ui_Pic { __NM_KS.with(|k| __nm_kget(&k.__nm_c287869757a7b4c44, || Tstd_ui_Pic { v: Arc::new(__nm_Tstd_ui_Pic::C0) })) }
#[inline]
fn __nm_c2b99c9a6c24fc188() -> Tstd_ui_Role { __NM_KS.with(|k| __nm_kget(&k.__nm_c2b99c9a6c24fc188, || Tstd_ui_Role { v: Arc::new(__nm_Tstd_ui_Role::C0) })) }
#[inline]
fn __nm_c50312e1e0d170c62() -> Tstd_app_MouseButton { __NM_KS.with(|k| __nm_kget(&k.__nm_c50312e1e0d170c62, || Tstd_app_MouseButton { v: Arc::new(__nm_Tstd_app_MouseButton::C0) })) }
#[inline]
fn __nm_c6d837856eb8e4099() -> Tstd_ui_Backdrop { __NM_KS.with(|k| __nm_kget(&k.__nm_c6d837856eb8e4099, || Tstd_ui_Backdrop { v: Arc::new(__nm_Tstd_ui_Backdrop::C0) })) }
#[inline]
fn __nm_c6dee72f2a91689e9() -> Tstd_ui_Trail { __NM_KS.with(|k| __nm_kget(&k.__nm_c6dee72f2a91689e9, || Tstd_ui_Trail { v: Arc::new(__nm_Tstd_ui_Trail::C0) })) }
#[inline]
fn __nm_cae1395b87290576d() -> Tstd_ui_Align { __NM_KS.with(|k| __nm_kget(&k.__nm_cae1395b87290576d, || Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) })) }
#[inline]
fn __nm_cb387b4e9dccca8ce() -> Tstd_ui_Extent { __NM_KS.with(|k| __nm_kget(&k.__nm_cb387b4e9dccca8ce, || Tstd_ui_Extent { v: Arc::new(__nm_Tstd_ui_Extent::C0) })) }
#[inline]
fn __nm_cbabc133c133ee521() -> Tstd_ui_Scope { __NM_KS.with(|k| __nm_kget(&k.__nm_cbabc133c133ee521, || Tstd_ui_Scope { v: Arc::new(__nm_Tstd_ui_Scope::C0) })) }
#[inline]
fn __nm_cc75374be2a7eced7() -> Tstd_ui_Font { __NM_KS.with(|k| __nm_kget(&k.__nm_cc75374be2a7eced7, || Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) })) }
#[inline]
fn __nm_cd9d9d1905ee815bb() -> Tstd_ui_Key { __NM_KS.with(|k| __nm_kget(&k.__nm_cd9d9d1905ee815bb, || Tstd_ui_Key { v: Arc::new(__nm_Tstd_ui_Key::C0) })) }
#[inline]
fn __nm_cf0962dceb1101d35() -> Tstd_ui_Cursor { __NM_KS.with(|k| __nm_kget(&k.__nm_cf0962dceb1101d35, || Tstd_ui_Cursor { v: Arc::new(__nm_Tstd_ui_Cursor::C0) })) }

