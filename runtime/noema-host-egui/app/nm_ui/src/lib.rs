#![forbid(unsafe_code)]
#![allow(non_snake_case, non_camel_case_types, non_upper_case_globals, unused_mut, unused_assignments, unused_variables, unused_parens, unused_braces, unreachable_code, unreachable_patterns, dead_code, unused_imports, clippy::all)]
use std::sync::Arc;
use nm_rt::*;
use nm_std::*;

#[derive(Clone)]
pub struct Tui_demo_Out {
pub f_0: Tui_demo_State,
pub f_1: Arc<Vec<Tstd_app_Command>>,
}

impl Tui_demo_Out {
#[inline(never)]
pub fn __nm_zero() -> Self { Tui_demo_Out { f_0: Tui_demo_State { f_0: Big::default(), f_1: 0i64, f_2: Arc::<str>::from(""), f_3: Big::default(), f_4: Big::default() }, f_1: Arc::new(Vec::new()) } }
}

impl NmSame for Tui_demo_Out { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if b.n == 0 { return false } b.n -= 1; true && self.f_0.same(&o.f_0, b) && self.f_1.same(&o.f_1, b) } }

#[derive(Clone)]
pub struct Tui_demo_State {
pub f_0: Big,
pub f_1: i64,
pub f_2: Arc<str>,
pub f_3: Big,
pub f_4: Big,
}

impl Tui_demo_State {
#[inline(never)]
pub fn __nm_zero() -> Self { Tui_demo_State { f_0: Big::default(), f_1: 0i64, f_2: Arc::<str>::from(""), f_3: Big::default(), f_4: Big::default() } }
}

impl NmSame for Tui_demo_State { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if b.n == 0 { return false } b.n -= 1; true && self.f_0.same(&o.f_0, b) && self.f_1.same(&o.f_1, b) && self.f_2.same(&o.f_2, b) && self.f_3.same(&o.f_3, b) && self.f_4.same(&o.f_4, b) } }

pub fn k_ui_demo_at_54894e62_u(mut a0: Tstd_ui_Name, mut a1: u32) -> Tstd_ui_At {
let mut t_0: Tstd_ui_Key = Tstd_ui_Key::__nm_zero();
let mut t_1: Tstd_ui_Role = Tstd_ui_Role::__nm_zero();
t_0 = Tstd_ui_Key { v: Arc::new(__nm_Tstd_ui_Key::C0) };
t_1 = Tstd_ui_Role { v: Arc::new(__nm_Tstd_ui_Role::C0) };
return Tstd_ui_At { f_0: a0, f_1: t_0, f_2: t_1, f_3: a1 };
}

pub fn k_ui_demo_btn_f9d8f3ec_u(mut a0: Tstd_ui_At, mut a1: i32, mut a2: Arc<str>) -> Tstd_ui_Node {
let mut t_0: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_1: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_2: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_3: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_4: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
t_0 = k_ui_demo_rc_e68d1485_u(a1, (372u32 as i32), (150u32 as i32), (34u32 as i32));
t_1 = k_ui_demo_label_mk_47dd91ec(a2.clone());
t_2 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_3 = k_ui_demo_col_f526d72f_u(240u8, 244u8, 250u8, 255u8);
t_4 = Tstd_ui_Text { f_0: a2, f_1: f64::from_bits(4624633867356078080u64), f_2: t_2, f_3: t_3 };
return Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C4(a0, t_0, t_1, t_4, 1u8, 0u8, Arc::<str>::from(""), Arc::<str>::from(""))) };
}

pub fn k_ui_demo_cat_67cf33ca_u(mut a0: Arc<str>, mut a1: Arc<str>) -> Arc<str> {
return __nm_cat(&*(a0), &*(a1));
}

pub fn k_ui_demo_col_f526d72f_u(mut a0: u8, mut a1: u8, mut a2: u8, mut a3: u8) -> Tstd_ui_Color {
return Tstd_ui_Color { f_0: a0, f_1: a1, f_2: a2, f_3: a3 };
}

fn k_ui_demo_controls_9217cce0__nm_init() -> Tstd_ui_Controls {
let mut t_0: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_1: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_2: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_3: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_4: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_5: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_6: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_7: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_8: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_9: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_10: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_11: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_12: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_13: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_14: Tstd_ui_Mask = Tstd_ui_Mask::__nm_zero();
let mut t_15: Tstd_ui_Mask = Tstd_ui_Mask::__nm_zero();
let mut t_16: Tstd_ui_Mask = Tstd_ui_Mask::__nm_zero();
let mut t_17: Tstd_ui_Mask = Tstd_ui_Mask::__nm_zero();
let mut t_18: Tstd_ui_Marks = Tstd_ui_Marks::__nm_zero();
let mut t_19: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_20: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_21: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_22: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
t_0 = k_ui_demo_col_f526d72f_u(61u8, 139u8, 217u8, 255u8);
t_1 = k_ui_demo_col_f526d72f_u(90u8, 96u8, 106u8, 255u8);
t_2 = k_ui_demo_col_f526d72f_u(255u8, 255u8, 255u8, 255u8);
t_3 = k_ui_demo_col_f526d72f_u(60u8, 66u8, 76u8, 255u8);
t_4 = k_ui_demo_col_f526d72f_u(61u8, 139u8, 217u8, 255u8);
t_5 = k_ui_demo_col_f526d72f_u(235u8, 238u8, 242u8, 255u8);
t_6 = k_ui_demo_col_f526d72f_u(34u8, 38u8, 46u8, 255u8);
t_7 = k_ui_demo_col_f526d72f_u(150u8, 158u8, 170u8, 255u8);
t_8 = k_ui_demo_col_f526d72f_u(30u8, 66u8, 110u8, 255u8);
t_9 = k_ui_demo_col_f526d72f_u(240u8, 244u8, 250u8, 255u8);
t_10 = k_ui_demo_col_f526d72f_u(61u8, 139u8, 217u8, 255u8);
t_11 = k_ui_demo_col_f526d72f_u(30u8, 34u8, 42u8, 255u8);
t_12 = k_ui_demo_col_f526d72f_u(70u8, 78u8, 90u8, 255u8);
t_13 = k_ui_demo_col_f526d72f_u(44u8, 52u8, 64u8, 255u8);
t_14 = k_ui_demo_mask_88ac862e();
t_15 = k_ui_demo_mask_88ac862e();
t_16 = k_ui_demo_mask_88ac862e();
t_17 = k_ui_demo_mask_88ac862e();
t_18 = Tstd_ui_Marks { f_0: t_14, f_1: t_15, f_2: t_16, f_3: t_17 };
t_19 = k_ui_demo_col_f526d72f_u(30u8, 66u8, 110u8, 255u8);
t_20 = k_ui_demo_col_f526d72f_u(61u8, 139u8, 217u8, 255u8);
t_21 = k_ui_demo_col_f526d72f_u(58u8, 64u8, 74u8, 255u8);
t_22 = k_ui_demo_col_f526d72f_u(47u8, 52u8, 60u8, 255u8);
return Tstd_ui_Controls { f_0: (8u32 as i32), f_1: (6u32 as i32), f_2: (6u32 as i32), f_3: (16u32 as i32), f_4: 4u8, f_5: t_0, f_6: t_1, f_7: t_2, f_8: (4u32 as i32), f_9: t_3, f_10: t_4, f_11: (7u32 as i32), f_12: t_5, f_13: t_6, f_14: t_7, f_15: t_8, f_16: t_9, f_17: t_10, f_18: (2u32 as i32), f_19: 4u8, f_20: t_11, f_21: t_12, f_22: f64::from_bits(4607182418800017408u64), f_23: 6u8, f_24: t_13, f_25: (24u32 as i32), f_26: t_18, f_27: t_19, f_28: t_20, f_29: t_21, f_30: t_22, f_31: (2u32 as i32), f_32: (16u32 as i32), f_33: (4u32 as i32) };
}

pub fn k_ui_demo_controls_9217cce0() -> Tstd_ui_Controls {
thread_local! { static __NM_C: Tstd_ui_Controls = k_ui_demo_controls_9217cce0__nm_init(); }
__NM_C.with(|c| c.clone())
}

fn k_ui_demo_icons_3046e272__nm_init() -> Tstd_ui_IconPalette {
let mut t_0: Arc<Vec<Tstd_ui_Color>> = Arc::new(Vec::new());
let mut t_1: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_2: Arc<Vec<Tstd_ui_Color>> = Arc::new(Vec::new());
let mut t_3: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_4: Arc<Vec<Tstd_ui_Color>> = Arc::new(Vec::new());
let mut t_5: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_6: Arc<Vec<Tstd_ui_Color>> = Arc::new(Vec::new());
let mut t_7: Arc<Vec<Tstd_ui_Color>> = Arc::new(Vec::new());
let mut t_8: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_9: Arc<Vec<Tstd_ui_Color>> = Arc::new(Vec::new());
let mut t_10: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_11: Arc<Vec<Tstd_ui_Color>> = Arc::new(Vec::new());
let mut t_12: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_13: Arc<Vec<Tstd_ui_Color>> = Arc::new(Vec::new());
let mut t_14: Arc<Vec<Tstd_ui_Color>> = Arc::new(Vec::new());
let mut t_15: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_16: Arc<Vec<Tstd_ui_Color>> = Arc::new(Vec::new());
let mut t_17: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_18: Arc<Vec<Tstd_ui_Color>> = Arc::new(Vec::new());
let mut t_19: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_20: Arc<Vec<Tstd_ui_Color>> = Arc::new(Vec::new());
let mut t_21: Arc<Vec<Tstd_ui_Color>> = Arc::new(Vec::new());
let mut t_22: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_23: Arc<Vec<Tstd_ui_Color>> = Arc::new(Vec::new());
let mut t_24: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_25: Arc<Vec<Tstd_ui_Color>> = Arc::new(Vec::new());
let mut t_26: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_27: Arc<Vec<Tstd_ui_Color>> = Arc::new(Vec::new());
t_0 = Arc::new(Vec::<Tstd_ui_Color>::new());
t_1 = k_ui_demo_col_f526d72f_u(20u8, 22u8, 28u8, 255u8);
t_2 = { let mut __t = t_0; let __v = t_1; __nm_push("ui.demo.icons", &mut __t, __v); __t };
t_3 = k_ui_demo_col_f526d72f_u(150u8, 150u8, 160u8, 255u8);
t_4 = { let mut __t = t_2; let __v = t_3; __nm_push("ui.demo.icons", &mut __t, __v); __t };
t_5 = k_ui_demo_col_f526d72f_u(120u8, 170u8, 255u8, 255u8);
t_6 = { let mut __t = t_4; let __v = t_5; __nm_push("ui.demo.icons", &mut __t, __v); __t };
t_7 = Arc::new(Vec::<Tstd_ui_Color>::new());
t_8 = k_ui_demo_col_f526d72f_u(20u8, 22u8, 28u8, 255u8);
t_9 = { let mut __t = t_7; let __v = t_8; __nm_push("ui.demo.icons", &mut __t, __v); __t };
t_10 = k_ui_demo_col_f526d72f_u(190u8, 190u8, 200u8, 255u8);
t_11 = { let mut __t = t_9; let __v = t_10; __nm_push("ui.demo.icons", &mut __t, __v); __t };
t_12 = k_ui_demo_col_f526d72f_u(160u8, 200u8, 255u8, 255u8);
t_13 = { let mut __t = t_11; let __v = t_12; __nm_push("ui.demo.icons", &mut __t, __v); __t };
t_14 = Arc::new(Vec::<Tstd_ui_Color>::new());
t_15 = k_ui_demo_col_f526d72f_u(10u8, 11u8, 14u8, 255u8);
t_16 = { let mut __t = t_14; let __v = t_15; __nm_push("ui.demo.icons", &mut __t, __v); __t };
t_17 = k_ui_demo_col_f526d72f_u(110u8, 110u8, 120u8, 255u8);
t_18 = { let mut __t = t_16; let __v = t_17; __nm_push("ui.demo.icons", &mut __t, __v); __t };
t_19 = k_ui_demo_col_f526d72f_u(90u8, 140u8, 230u8, 255u8);
t_20 = { let mut __t = t_18; let __v = t_19; __nm_push("ui.demo.icons", &mut __t, __v); __t };
t_21 = Arc::new(Vec::<Tstd_ui_Color>::new());
t_22 = k_ui_demo_col_f526d72f_u(60u8, 62u8, 70u8, 255u8);
t_23 = { let mut __t = t_21; let __v = t_22; __nm_push("ui.demo.icons", &mut __t, __v); __t };
t_24 = k_ui_demo_col_f526d72f_u(80u8, 82u8, 90u8, 255u8);
t_25 = { let mut __t = t_23; let __v = t_24; __nm_push("ui.demo.icons", &mut __t, __v); __t };
t_26 = k_ui_demo_col_f526d72f_u(70u8, 74u8, 84u8, 255u8);
t_27 = { let mut __t = t_25; let __v = t_26; __nm_push("ui.demo.icons", &mut __t, __v); __t };
return Tstd_ui_IconPalette { f_0: t_6, f_1: t_13, f_2: t_20, f_3: t_27 };
}

pub fn k_ui_demo_icons_3046e272() -> Tstd_ui_IconPalette {
thread_local! { static __NM_C: Tstd_ui_IconPalette = k_ui_demo_icons_3046e272__nm_init(); }
__NM_C.with(|c| c.clone())
}

fn k_ui_demo_init_fb104201__nm_init() -> Tui_demo_State {
let mut t_0: Big = Big::default();
let mut t_1: Big = Big::default();
let mut t_2: Big = Big::default();
t_0 = Big::S(0i64);
t_1 = Big::S(0i64);
t_2 = Big::S(0i64);
return Tui_demo_State { f_0: t_0, f_1: (7u64 as i64), f_2: Arc::<str>::from("Noema"), f_3: t_1, f_4: t_2 };
}

pub fn k_ui_demo_init_fb104201() -> Tui_demo_State {
thread_local! { static __NM_C: Tui_demo_State = k_ui_demo_init_fb104201__nm_init(); }
__NM_C.with(|c| c.clone())
}

pub fn k_ui_demo_label_mk_47dd91ec(mut a0: Arc<str>) -> Tstd_ui_Label {
let mut t_0: Big = Big::default();
let mut t_1: Big = Big::default();
let mut t_2: u8 = 0u8;
let mut t_3: Big = Big::default();
let mut t_4: Big = Big::default();
let mut t_5: Big = Big::default();
let mut t_6: Big = Big::default();
let mut t_7: Big = Big::default();
let mut t_8: u64 = 0u64;
let mut t_9: Arc<str> = Arc::<str>::from("");
t_0 = Big::S(0i64);
t_1 = __nm_bofu(((__nm_sblen(&*(a0.clone()))) as u128));
if (((__nm_blt(t_0.clone(), Big::S(0i64))) | (__nm_ble(t_1, t_0.clone())))) != 0 {
__nm_fail("ui.demo.label.mk", &*(Arc::<str>::from("str.byteAt: index out of range")));
} else {
}
t_2 = __nm_sbat(&*(a0.clone()), ((__nm_btos(t_0)) as u64));
t_3 = Big::S(1i64);
t_4 = __nm_bofu(((__nm_sblen(&*(a0.clone()))) as u128));
t_5 = Big::S(1i64);
t_6 = __nm_bsub(t_4, t_5);
t_7 = __nm_bofu(((__nm_sblen(&*(a0.clone()))) as u128));
if (((__nm_blt(t_3.clone(), Big::S(0i64))) | (((__nm_blt(t_6.clone(), Big::S(0i64))) | (((__nm_blt(t_7.clone(), t_3.clone())) | (__nm_blt(__nm_bsub(t_7.clone(), t_3.clone()), t_6.clone())))))))) != 0 {
__nm_fail("ui.demo.label.mk", &*(Arc::<str>::from("str.slice: range out of bounds")));
} else {
}
t_8 = (((__nm_btos(t_3.clone())) as u64)).wrapping_add(((__nm_btos(t_6.clone())) as u64));
if ((((((__nm_sbound(&*(a0.clone()), ((__nm_btos(t_3.clone())) as u64))) == (0u8)) as u8)) | ((((__nm_sbound(&*(a0.clone()), t_8)) == (0u8)) as u8)))) != 0 {
__nm_fail("ui.demo.label.mk", &*(Arc::<str>::from("str.slice: not on character boundaries")));
} else {
}
t_9 = __nm_sslice(&*(a0), ((__nm_btos(t_3)) as u64), ((__nm_btos(t_6)) as u64));
return Tstd_ui_Label { f_0: t_2, f_1: t_9 };
}

fn k_ui_demo_mask_88ac862e__nm_init() -> Tstd_ui_Mask {
let mut t_0: Arc<Vec<u8>> = Arc::new(Vec::new());
let mut t_1: Arc<Vec<u8>> = Arc::new(Vec::new());
let mut t_2: Arc<Vec<u8>> = Arc::new(Vec::new());
let mut t_3: Arc<Vec<u8>> = Arc::new(Vec::new());
let mut t_4: Arc<Vec<u8>> = Arc::new(Vec::new());
let mut t_5: Arc<Vec<u8>> = Arc::new(Vec::new());
let mut t_6: Arc<Vec<u8>> = Arc::new(Vec::new());
let mut t_7: Arc<Vec<u8>> = Arc::new(Vec::new());
let mut t_8: Arc<Vec<u8>> = Arc::new(Vec::new());
let mut t_9: Arc<Vec<u8>> = Arc::new(Vec::new());
let mut t_10: Arc<Vec<u8>> = Arc::new(Vec::new());
let mut t_11: Arc<Vec<u8>> = Arc::new(Vec::new());
let mut t_12: Arc<Vec<u8>> = Arc::new(Vec::new());
let mut t_13: Arc<Vec<u8>> = Arc::new(Vec::new());
let mut t_14: Arc<Vec<u8>> = Arc::new(Vec::new());
let mut t_15: Arc<Vec<u8>> = Arc::new(Vec::new());
let mut t_16: Arc<Vec<u8>> = Arc::new(Vec::new());
t_0 = Arc::new(Vec::<u8>::new());
t_1 = { let mut __t = t_0; let __v = 0u8; __nm_push("ui.demo.mask", &mut __t, __v); __t };
t_2 = { let mut __t = t_1; let __v = 1u8; __nm_push("ui.demo.mask", &mut __t, __v); __t };
t_3 = { let mut __t = t_2; let __v = 1u8; __nm_push("ui.demo.mask", &mut __t, __v); __t };
t_4 = { let mut __t = t_3; let __v = 0u8; __nm_push("ui.demo.mask", &mut __t, __v); __t };
t_5 = { let mut __t = t_4; let __v = 1u8; __nm_push("ui.demo.mask", &mut __t, __v); __t };
t_6 = { let mut __t = t_5; let __v = 1u8; __nm_push("ui.demo.mask", &mut __t, __v); __t };
t_7 = { let mut __t = t_6; let __v = 1u8; __nm_push("ui.demo.mask", &mut __t, __v); __t };
t_8 = { let mut __t = t_7; let __v = 1u8; __nm_push("ui.demo.mask", &mut __t, __v); __t };
t_9 = { let mut __t = t_8; let __v = 1u8; __nm_push("ui.demo.mask", &mut __t, __v); __t };
t_10 = { let mut __t = t_9; let __v = 1u8; __nm_push("ui.demo.mask", &mut __t, __v); __t };
t_11 = { let mut __t = t_10; let __v = 1u8; __nm_push("ui.demo.mask", &mut __t, __v); __t };
t_12 = { let mut __t = t_11; let __v = 1u8; __nm_push("ui.demo.mask", &mut __t, __v); __t };
t_13 = { let mut __t = t_12; let __v = 0u8; __nm_push("ui.demo.mask", &mut __t, __v); __t };
t_14 = { let mut __t = t_13; let __v = 1u8; __nm_push("ui.demo.mask", &mut __t, __v); __t };
t_15 = { let mut __t = t_14; let __v = 1u8; __nm_push("ui.demo.mask", &mut __t, __v); __t };
t_16 = { let mut __t = t_15; let __v = 0u8; __nm_push("ui.demo.mask", &mut __t, __v); __t };
return Tstd_ui_Mask { f_0: 4u32, f_1: 4u32, f_2: t_16 };
}

pub fn k_ui_demo_mask_88ac862e() -> Tstd_ui_Mask {
thread_local! { static __NM_C: Tstd_ui_Mask = k_ui_demo_mask_88ac862e__nm_init(); }
__NM_C.with(|c| c.clone())
}

fn k_ui_demo_menus_b183e2f6__nm_init() -> Arc<Vec<Tstd_ui_Menu>> {
let mut t_0: Arc<Vec<Tstd_ui_Menu>> = Arc::new(Vec::new());
let mut t_1: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_2: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_3: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_4: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_5: Tstd_ui_At = Tstd_ui_At::__nm_zero();
let mut t_6: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_7: Tstd_ui_MenuItem = Tstd_ui_MenuItem::__nm_zero();
let mut t_8: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_9: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_10: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_11: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_12: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_13: Tstd_ui_At = Tstd_ui_At::__nm_zero();
let mut t_14: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_15: Tstd_ui_MenuItem = Tstd_ui_MenuItem::__nm_zero();
let mut t_16: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_17: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_18: Tstd_ui_At = Tstd_ui_At::__nm_zero();
let mut t_19: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_20: Tstd_ui_MenuItem = Tstd_ui_MenuItem::__nm_zero();
let mut t_21: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_22: Tstd_ui_MenuItem = Tstd_ui_MenuItem::__nm_zero();
let mut t_23: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_24: Tstd_ui_MenuItem = Tstd_ui_MenuItem::__nm_zero();
let mut t_25: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_26: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_27: Tstd_ui_At = Tstd_ui_At::__nm_zero();
let mut t_28: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_29: Tstd_ui_MenuItem = Tstd_ui_MenuItem::__nm_zero();
let mut t_30: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_31: Tstd_ui_Menu = Tstd_ui_Menu::__nm_zero();
let mut t_32: Arc<Vec<Tstd_ui_Menu>> = Arc::new(Vec::new());
let mut t_33: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_34: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_35: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_36: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_37: Tstd_ui_At = Tstd_ui_At::__nm_zero();
let mut t_38: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_39: Tstd_ui_MenuItem = Tstd_ui_MenuItem::__nm_zero();
let mut t_40: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_41: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_42: Tstd_ui_At = Tstd_ui_At::__nm_zero();
let mut t_43: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_44: Tstd_ui_MenuItem = Tstd_ui_MenuItem::__nm_zero();
let mut t_45: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_46: Tstd_ui_Menu = Tstd_ui_Menu::__nm_zero();
t_0 = Arc::new(Vec::<Tstd_ui_Menu>::new());
t_1 = k_std_ui_name_4afe3c10(Arc::<str>::from("file"));
t_2 = k_ui_demo_label_mk_47dd91ec(Arc::<str>::from("File"));
t_3 = Arc::new(Vec::<Tstd_ui_MenuItem>::new());
t_4 = k_std_ui_name_4afe3c10(Arc::<str>::from("count"));
t_5 = k_ui_demo_at_54894e62_u(t_4, 10u32);
t_6 = k_ui_demo_label_mk_47dd91ec(Arc::<str>::from("Count"));
t_7 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(t_5, t_6, Arc::<str>::from("Ctrl+K"), 1u8, 0u8, Arc::<str>::from(""), Arc::<str>::from(""))) };
t_8 = { let mut __t = t_3; let __v = t_7; __nm_push("ui.demo.menus", &mut __t, __v); __t };
t_9 = k_std_ui_name_4afe3c10(Arc::<str>::from("recent"));
t_10 = k_ui_demo_label_mk_47dd91ec(Arc::<str>::from("Recent"));
t_11 = Arc::new(Vec::<Tstd_ui_MenuItem>::new());
t_12 = k_std_ui_name_4afe3c10(Arc::<str>::from("first"));
t_13 = k_ui_demo_at_54894e62_u(t_12, 11u32);
t_14 = k_ui_demo_label_mk_47dd91ec(Arc::<str>::from("First"));
t_15 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(t_13, t_14, Arc::<str>::from(""), 1u8, 1u8, Arc::<str>::from(""), Arc::<str>::from(""))) };
t_16 = { let mut __t = t_11; let __v = t_15; __nm_push("ui.demo.menus", &mut __t, __v); __t };
t_17 = k_std_ui_name_4afe3c10(Arc::<str>::from("second"));
t_18 = k_ui_demo_at_54894e62_u(t_17, 12u32);
t_19 = k_ui_demo_label_mk_47dd91ec(Arc::<str>::from("Second (disabled)"));
t_20 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(t_18, t_19, Arc::<str>::from(""), 0u8, 0u8, Arc::<str>::from(""), Arc::<str>::from(""))) };
t_21 = { let mut __t = t_16; let __v = t_20; __nm_push("ui.demo.menus", &mut __t, __v); __t };
t_22 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C2(t_9, t_10, t_21, Arc::<str>::from(""), Arc::<str>::from(""))) };
t_23 = { let mut __t = t_8; let __v = t_22; __nm_push("ui.demo.menus", &mut __t, __v); __t };
t_24 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C1) };
t_25 = { let mut __t = t_23; let __v = t_24; __nm_push("ui.demo.menus", &mut __t, __v); __t };
t_26 = k_std_ui_name_4afe3c10(Arc::<str>::from("quit"));
t_27 = k_ui_demo_at_54894e62_u(t_26, 13u32);
t_28 = k_ui_demo_label_mk_47dd91ec(Arc::<str>::from("Quit"));
t_29 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(t_27, t_28, Arc::<str>::from("Ctrl+Q"), 1u8, 0u8, Arc::<str>::from(""), Arc::<str>::from(""))) };
t_30 = { let mut __t = t_25; let __v = t_29; __nm_push("ui.demo.menus", &mut __t, __v); __t };
t_31 = Tstd_ui_Menu { f_0: t_1, f_1: t_2, f_2: t_30, f_3: Arc::<str>::from(""), f_4: Arc::<str>::from("") };
t_32 = { let mut __t = t_0; let __v = t_31; __nm_push("ui.demo.menus", &mut __t, __v); __t };
t_33 = k_std_ui_name_4afe3c10(Arc::<str>::from("view"));
t_34 = k_ui_demo_label_mk_47dd91ec(Arc::<str>::from("View"));
t_35 = Arc::new(Vec::<Tstd_ui_MenuItem>::new());
t_36 = k_std_ui_name_4afe3c10(Arc::<str>::from("zoom-in"));
t_37 = k_ui_demo_at_54894e62_u(t_36, 20u32);
t_38 = k_ui_demo_label_mk_47dd91ec(Arc::<str>::from("Zoom in"));
t_39 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(t_37, t_38, Arc::<str>::from("Ctrl++"), 1u8, 0u8, Arc::<str>::from(""), Arc::<str>::from(""))) };
t_40 = { let mut __t = t_35; let __v = t_39; __nm_push("ui.demo.menus", &mut __t, __v); __t };
t_41 = k_std_ui_name_4afe3c10(Arc::<str>::from("zoom-out"));
t_42 = k_ui_demo_at_54894e62_u(t_41, 21u32);
t_43 = k_ui_demo_label_mk_47dd91ec(Arc::<str>::from("Zoom out"));
t_44 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(t_42, t_43, Arc::<str>::from("Ctrl+-"), 1u8, 0u8, Arc::<str>::from(""), Arc::<str>::from(""))) };
t_45 = { let mut __t = t_40; let __v = t_44; __nm_push("ui.demo.menus", &mut __t, __v); __t };
t_46 = Tstd_ui_Menu { f_0: t_33, f_1: t_34, f_2: t_45, f_3: Arc::<str>::from(""), f_4: Arc::<str>::from("") };
return { let mut __t = t_32; let __v = t_46; __nm_push("ui.demo.menus", &mut __t, __v); __t };
}

pub fn k_ui_demo_menus_b183e2f6() -> Arc<Vec<Tstd_ui_Menu>> {
thread_local! { static __NM_C: Arc<Vec<Tstd_ui_Menu>> = k_ui_demo_menus_b183e2f6__nm_init(); }
__NM_C.with(|c| c.clone())
}

pub fn k_ui_demo_num_text_a6c99f3d(mut a0: Big) -> Arc<str> {
return __nm_bdec(a0);
}

pub fn k_ui_demo_out_of_8b8360b5(mut a0: Tui_demo_State) -> Tui_demo_Out {
let mut t_0: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
t_0 = Arc::new(Vec::<Tstd_app_Command>::new());
return Tui_demo_Out { f_0: a0, f_1: t_0 };
}

pub fn k_ui_demo_pixel_3ddec324_u(mut a0: Big, mut a1: u32) -> u32 {
let mut t_0: Big = Big::default();
let mut t_1: Big = Big::default();
let mut t_2: u32 = 0u32;
let mut t_3: u32 = 0u32;
t_0 = Big::S(8i64);
if (__nm_beq(t_0.clone(), Big::S(0i64))) != 0 {
__nm_fail("ui.demo.pixel", &*(Arc::<str>::from("division by zero")));
} else {
}
t_1 = __nm_bemod(a0, t_0);
if (((__nm_blt(t_1.clone(), Big::S(0i64))) | (__nm_blt(Big::S(4294967295i64), t_1.clone())))) != 0 {
__nm_fail("ui.demo.pixel", &*(Arc::<str>::from("u32 out of range")));
} else {
}
t_2 = ((__nm_btos(t_1)) as u32);
t_3 = (t_2).wrapping_mul(32u32);
return (a1).wrapping_add(t_3);
}

pub fn k_ui_demo_rc_e68d1485_u(mut a0: i32, mut a1: i32, mut a2: i32, mut a3: i32) -> Tstd_ui_Rect {
return Tstd_ui_Rect { f_0: a0, f_1: a1, f_2: a2, f_3: a3 };
}

pub fn k_ui_demo_step_39e7000f(mut a0: Tui_demo_State) -> Arc<dyn Fn(u64) -> Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out>> {
return { let __c0 = a0; (Arc::new(move |_a0: u64| -> Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out> { k_ui_demo_step_39e7000f_l_0(__c0.clone(), _a0) }) as Arc<dyn Fn(u64) -> Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out>>) };
}

pub fn k_ui_demo_step_39e7000f_l_0(mut cp_4: Tui_demo_State, mut a0: u64) -> Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out> {
return { let __c0 = cp_4; let __c1 = a0; (Arc::new(move |_a0: Tstd_app_Event| -> Tui_demo_Out { k_ui_demo_step_39e7000f_l_1(__c0.clone(), __c1.clone(), _a0) }) as Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out>) };
}

pub fn k_ui_demo_step_39e7000f_l_1(mut cp_2: Tui_demo_State, mut cp_3: u64, mut a0: Tstd_app_Event) -> Tui_demo_Out {
return k_ui_demo_step_on_f934d93a_u(cp_2, cp_3, a0);
}

pub fn k_ui_demo_step_39e7000f_u(mut a0: Tui_demo_State, mut a1: u64, mut a2: Tstd_app_Event) -> Tui_demo_Out {
return k_ui_demo_step_on_f934d93a_u(a0, a1, a2);
}

pub fn k_ui_demo_step_on_f934d93a_u(mut a0: Tui_demo_State, mut a1: u64, mut a2: Tstd_app_Event) -> Tui_demo_Out {
let mut v_0: u32 = 0u32;
let mut v_1: Tstd_app_ClickInfo = Tstd_app_ClickInfo::__nm_zero();
let mut t_2: Big = Big::default();
let mut t_3: Big = Big::default();
let mut t_4: Big = Big::default();
let mut t_5: i64 = 0i64;
let mut t_6: Arc<str> = Arc::<str>::from("");
let mut t_7: Big = Big::default();
let mut t_8: Big = Big::default();
let mut x_9: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut t_10: u8 = 0u8;
let mut t_11: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut t_12: Tstd_app_Command = Tstd_app_Command::__nm_zero();
let mut t_13: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut t_14: u8 = 0u8;
let mut t_15: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut t_16: Tstd_app_Command = Tstd_app_Command::__nm_zero();
let mut t_17: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut t_18: u8 = 0u8;
let mut t_19: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut t_20: Arc<str> = Arc::<str>::from("");
let mut t_21: Tstd_app_Command = Tstd_app_Command::__nm_zero();
let mut t_22: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut r_23: Tui_demo_Out = Tui_demo_Out::__nm_zero();
let mut r_24: Tui_demo_Out = Tui_demo_Out::__nm_zero();
let mut r_25: Tui_demo_Out = Tui_demo_Out::__nm_zero();
let mut v_26: u32 = 0u32;
let mut v_27: i64 = 0i64;
let mut t_28: Big = Big::default();
let mut t_29: Arc<str> = Arc::<str>::from("");
let mut t_30: Big = Big::default();
let mut t_31: Big = Big::default();
let mut t_32: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut v_33: u32 = 0u32;
let mut v_34: Arc<str> = Arc::<str>::from("");
let mut t_35: Big = Big::default();
let mut t_36: i64 = 0i64;
let mut t_37: Big = Big::default();
let mut t_38: Big = Big::default();
let mut t_39: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut v_40: u32 = 0u32;
let mut t_41: Big = Big::default();
let mut t_42: i64 = 0i64;
let mut t_43: Arc<str> = Arc::<str>::from("");
let mut t_44: Big = Big::default();
let mut t_45: Big = Big::default();
let mut t_46: Big = Big::default();
let mut t_47: Big = Big::default();
let mut x_48: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut t_49: u8 = 0u8;
let mut t_50: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut t_51: Tstd_app_Command = Tstd_app_Command::__nm_zero();
let mut t_52: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut t_53: u8 = 0u8;
let mut t_54: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut t_55: Tstd_app_Command = Tstd_app_Command::__nm_zero();
let mut t_56: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut r_57: Tui_demo_Out = Tui_demo_Out::__nm_zero();
let mut r_58: Tui_demo_Out = Tui_demo_Out::__nm_zero();
let mut v_59: u32 = 0u32;
let mut v_60: u32 = 0u32;
let mut v_61: u32 = 0u32;
let mut v_62: u8 = 0u8;
let mut v_63: u8 = 0u8;
let mut t_64: Big = Big::default();
let mut t_65: i64 = 0i64;
let mut t_66: Arc<str> = Arc::<str>::from("");
let mut t_67: Big = Big::default();
let mut t_68: Big = Big::default();
let mut t_69: Big = Big::default();
let mut t_70: Big = Big::default();
let mut t_71: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut t_72: Big = Big::default();
let mut t_73: i64 = 0i64;
let mut t_74: Arc<str> = Arc::<str>::from("");
let mut t_75: Big = Big::default();
let mut t_76: Big = Big::default();
let mut t_77: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut r_78: Tui_demo_Out = Tui_demo_Out::__nm_zero();
let mut t_79: Big = Big::default();
let mut t_80: i64 = 0i64;
let mut t_81: Arc<str> = Arc::<str>::from("");
let mut t_82: Big = Big::default();
let mut t_83: Big = Big::default();
let mut t_84: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut v_85: u64 = 0u64;
let mut t_86: Big = Big::default();
let mut t_87: i64 = 0i64;
let mut t_88: Arc<str> = Arc::<str>::from("");
let mut t_89: Big = Big::default();
let mut t_90: Big = Big::default();
let mut t_91: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut v_92: u64 = 0u64;
let mut v_93: Arc<str> = Arc::<str>::from("");
let mut t_94: Big = Big::default();
let mut t_95: i64 = 0i64;
let mut t_96: Arc<str> = Arc::<str>::from("");
let mut t_97: Big = Big::default();
let mut t_98: Big = Big::default();
let mut t_99: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut t_100: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut t_101: Arc<str> = Arc::<str>::from("");
let mut t_102: Tstd_app_Command = Tstd_app_Command::__nm_zero();
let mut t_103: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut v_104: u64 = 0u64;
let mut t_105: Big = Big::default();
let mut t_106: i64 = 0i64;
let mut t_107: Arc<str> = Arc::<str>::from("");
let mut t_108: Big = Big::default();
let mut t_109: Big = Big::default();
let mut t_110: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut v_111: u64 = 0u64;
let mut t_112: Big = Big::default();
let mut t_113: i64 = 0i64;
let mut t_114: Arc<str> = Arc::<str>::from("");
let mut t_115: Big = Big::default();
let mut t_116: Big = Big::default();
let mut t_117: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut v_118: u64 = 0u64;
let mut v_119: Arc<str> = Arc::<str>::from("");
let mut t_120: Big = Big::default();
let mut t_121: i64 = 0i64;
let mut t_122: Arc<str> = Arc::<str>::from("");
let mut t_123: Big = Big::default();
let mut t_124: Big = Big::default();
let mut t_125: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut v_126: u64 = 0u64;
let mut t_127: Big = Big::default();
let mut t_128: i64 = 0i64;
let mut t_129: Arc<str> = Arc::<str>::from("");
let mut t_130: Big = Big::default();
let mut t_131: Big = Big::default();
let mut t_132: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut v_133: u32 = 0u32;
let mut v_134: Arc<str> = Arc::<str>::from("");
let mut t_135: Big = Big::default();
let mut t_136: i64 = 0i64;
let mut t_137: Arc<str> = Arc::<str>::from("");
let mut t_138: Big = Big::default();
let mut t_139: Big = Big::default();
let mut t_140: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut v_141: u32 = 0u32;
let mut v_142: i64 = 0i64;
let mut t_143: Big = Big::default();
let mut t_144: i64 = 0i64;
let mut t_145: Arc<str> = Arc::<str>::from("");
let mut t_146: Big = Big::default();
let mut t_147: Big = Big::default();
let mut t_148: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut v_149: i32 = 0i32;
let mut v_150: i32 = 0i32;
let mut v_151: i32 = 0i32;
let mut v_152: i32 = 0i32;
let mut v_153: i32 = 0i32;
let mut v_154: i32 = 0i32;
let mut v_155: u8 = 0u8;
let mut v_156: u8 = 0u8;
let mut t_157: Big = Big::default();
let mut t_158: i64 = 0i64;
let mut t_159: Arc<str> = Arc::<str>::from("");
let mut t_160: Big = Big::default();
let mut t_161: Big = Big::default();
let mut t_162: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut v_163: Arc<str> = Arc::<str>::from("");
let mut v_164: u8 = 0u8;
let mut v_165: u8 = 0u8;
let mut v_166: u8 = 0u8;
let mut t_167: Big = Big::default();
let mut t_168: i64 = 0i64;
let mut t_169: Arc<str> = Arc::<str>::from("");
let mut t_170: Big = Big::default();
let mut t_171: Big = Big::default();
let mut t_172: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut v_173: u8 = 0u8;
let mut v_174: u64 = 0u64;
let mut v_175: Arc<str> = Arc::<str>::from("");
let mut v_176: Arc<str> = Arc::<str>::from("");
let mut t_177: Big = Big::default();
let mut t_178: i64 = 0i64;
let mut t_179: Arc<str> = Arc::<str>::from("");
let mut t_180: Big = Big::default();
let mut t_181: Big = Big::default();
let mut t_182: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut v_183: u32 = 0u32;
let mut v_184: i64 = 0i64;
let mut v_185: i64 = 0i64;
let mut v_186: u8 = 0u8;
let mut v_187: u8 = 0u8;
let mut v_188: u8 = 0u8;
let mut v_189: u32 = 0u32;
let mut t_190: Big = Big::default();
let mut t_191: i64 = 0i64;
let mut t_192: Arc<str> = Arc::<str>::from("");
let mut t_193: Big = Big::default();
let mut t_194: Big = Big::default();
let mut t_195: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut v_196: u32 = 0u32;
let mut v_197: u8 = 0u8;
let mut t_198: Big = Big::default();
let mut t_199: i64 = 0i64;
let mut t_200: Arc<str> = Arc::<str>::from("");
let mut t_201: Big = Big::default();
let mut t_202: Big = Big::default();
let mut t_203: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut v_204: u32 = 0u32;
let mut v_205: u32 = 0u32;
let mut t_206: Big = Big::default();
let mut t_207: i64 = 0i64;
let mut t_208: Arc<str> = Arc::<str>::from("");
let mut t_209: Big = Big::default();
let mut t_210: Big = Big::default();
let mut t_211: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut r_212: Tui_demo_Out = Tui_demo_Out::__nm_zero();
{ let __nm_s = a2;
match &*__nm_s.v {
__nm_Tstd_app_Event::C0(__f0, __f1) => {
v_0 = __f0.clone();
v_1 = __f1.clone();
t_2 = a0.f_0.clone();
t_3 = Big::S(1i64);
t_4 = __nm_badd(t_2, t_3);
t_5 = a0.f_1.clone();
t_6 = a0.f_2.clone();
t_7 = a0.f_3.clone();
t_8 = a0.f_4.clone();
x_9 = Tui_demo_State { f_0: t_4, f_1: t_5, f_2: t_6, f_3: t_7, f_4: t_8 };
t_10 = (((v_0) == (6u32)) as u8);
if (t_10) != 0 {
t_11 = Arc::new(Vec::<Tstd_app_Command>::new());
t_12 = Tstd_app_Command { v: Arc::new(__nm_Tstd_app_Command::C8(Arc::<str>::from("https://example.org/noema"))) };
t_13 = { let mut __t = t_11; let __v = t_12; __nm_push("ui.demo.step.on", &mut __t, __v); __t };
r_25 = Tui_demo_Out { f_0: x_9, f_1: t_13 };
} else {
t_14 = (((v_0) == (7u32)) as u8);
if (t_14) != 0 {
t_15 = Arc::new(Vec::<Tstd_app_Command>::new());
t_16 = Tstd_app_Command { v: Arc::new(__nm_Tstd_app_Command::C9(1u64, Arc::<str>::from("*.txt"))) };
t_17 = { let mut __t = t_15; let __v = t_16; __nm_push("ui.demo.step.on", &mut __t, __v); __t };
r_24 = Tui_demo_Out { f_0: x_9, f_1: t_17 };
} else {
t_18 = (((v_0) == (8u32)) as u8);
if (t_18) != 0 {
t_19 = Arc::new(Vec::<Tstd_app_Command>::new());
t_20 = a0.f_2.clone();
t_21 = Tstd_app_Command { v: Arc::new(__nm_Tstd_app_Command::C10(2u64, Arc::<str>::from("app-files/note.txt"), t_20)) };
t_22 = { let mut __t = t_19; let __v = t_21; __nm_push("ui.demo.step.on", &mut __t, __v); __t };
r_23 = Tui_demo_Out { f_0: x_9, f_1: t_22 };
} else {
r_23 = k_ui_demo_out_of_8b8360b5(x_9);
}
r_24 = r_23;
}
r_25 = r_24;
}
r_212 = r_25;
}
__nm_Tstd_app_Event::C1(__f0, __f1) => {
v_26 = __f0.clone();
v_27 = __f1.clone();
t_28 = a0.f_0.clone();
t_29 = a0.f_2.clone();
t_30 = a0.f_3.clone();
t_31 = a0.f_4.clone();
t_32 = Tui_demo_State { f_0: t_28, f_1: v_27, f_2: t_29, f_3: t_30, f_4: t_31 };
r_212 = k_ui_demo_out_of_8b8360b5(t_32);
}
__nm_Tstd_app_Event::C2(__f0, __f1) => {
v_33 = __f0.clone();
v_34 = __f1.clone();
t_35 = a0.f_0.clone();
t_36 = a0.f_1.clone();
t_37 = a0.f_3.clone();
t_38 = a0.f_4.clone();
t_39 = Tui_demo_State { f_0: t_35, f_1: t_36, f_2: v_34, f_3: t_37, f_4: t_38 };
r_212 = k_ui_demo_out_of_8b8360b5(t_39);
}
__nm_Tstd_app_Event::C3(__f0) => {
v_40 = __f0.clone();
t_41 = a0.f_0.clone();
t_42 = a0.f_1.clone();
t_43 = a0.f_2.clone();
t_44 = a0.f_3.clone();
t_45 = Big::S(1i64);
t_46 = __nm_badd(t_44, t_45);
t_47 = a0.f_4.clone();
x_48 = Tui_demo_State { f_0: t_41, f_1: t_42, f_2: t_43, f_3: t_46, f_4: t_47 };
t_49 = (((v_40) == (13u32)) as u8);
if (t_49) != 0 {
t_50 = Arc::new(Vec::<Tstd_app_Command>::new());
t_51 = Tstd_app_Command { v: Arc::new(__nm_Tstd_app_Command::C7) };
t_52 = { let mut __t = t_50; let __v = t_51; __nm_push("ui.demo.step.on", &mut __t, __v); __t };
r_58 = Tui_demo_Out { f_0: x_48, f_1: t_52 };
} else {
t_53 = (((v_40) == (10u32)) as u8);
if (t_53) != 0 {
t_54 = Arc::new(Vec::<Tstd_app_Command>::new());
t_55 = Tstd_app_Command { v: Arc::new(__nm_Tstd_app_Command::C2(Arc::<str>::from("menu: count"))) };
t_56 = { let mut __t = t_54; let __v = t_55; __nm_push("ui.demo.step.on", &mut __t, __v); __t };
r_57 = Tui_demo_Out { f_0: x_48, f_1: t_56 };
} else {
r_57 = k_ui_demo_out_of_8b8360b5(x_48);
}
r_58 = r_57;
}
r_212 = r_58;
}
__nm_Tstd_app_Event::C4(__f0, __f1, __f2, __f3, __f4) => {
v_59 = __f0.clone();
v_60 = __f1.clone();
v_61 = __f2.clone();
v_62 = __f3.clone();
v_63 = __f4.clone();
if (v_62) != 0 {
t_64 = a0.f_0.clone();
t_65 = a0.f_1.clone();
t_66 = a0.f_2.clone();
t_67 = a0.f_3.clone();
t_68 = a0.f_4.clone();
t_69 = Big::S(1i64);
t_70 = __nm_badd(t_68, t_69);
t_71 = Tui_demo_State { f_0: t_64, f_1: t_65, f_2: t_66, f_3: t_67, f_4: t_70 };
r_78 = k_ui_demo_out_of_8b8360b5(t_71);
} else {
t_72 = a0.f_0.clone();
t_73 = a0.f_1.clone();
t_74 = a0.f_2.clone();
t_75 = a0.f_3.clone();
t_76 = a0.f_4.clone();
t_77 = Tui_demo_State { f_0: t_72, f_1: t_73, f_2: t_74, f_3: t_75, f_4: t_76 };
r_78 = k_ui_demo_out_of_8b8360b5(t_77);
}
r_212 = r_78;
}
__nm_Tstd_app_Event::C5 => {
t_79 = a0.f_0.clone();
t_80 = a0.f_1.clone();
t_81 = a0.f_2.clone();
t_82 = a0.f_3.clone();
t_83 = a0.f_4.clone();
t_84 = Tui_demo_State { f_0: t_79, f_1: t_80, f_2: t_81, f_3: t_82, f_4: t_83 };
r_212 = k_ui_demo_out_of_8b8360b5(t_84);
}
__nm_Tstd_app_Event::C6(__f0) => {
v_85 = __f0.clone();
t_86 = a0.f_0.clone();
t_87 = a0.f_1.clone();
t_88 = a0.f_2.clone();
t_89 = a0.f_3.clone();
t_90 = a0.f_4.clone();
t_91 = Tui_demo_State { f_0: t_86, f_1: t_87, f_2: t_88, f_3: t_89, f_4: t_90 };
r_212 = k_ui_demo_out_of_8b8360b5(t_91);
}
__nm_Tstd_app_Event::C7(__f0, __f1) => {
v_92 = __f0.clone();
v_93 = __f1.clone();
t_94 = a0.f_0.clone();
t_95 = a0.f_1.clone();
t_96 = a0.f_2.clone();
t_97 = a0.f_3.clone();
t_98 = a0.f_4.clone();
t_99 = Tui_demo_State { f_0: t_94, f_1: t_95, f_2: t_96, f_3: t_97, f_4: t_98 };
t_100 = Arc::new(Vec::<Tstd_app_Command>::new());
t_101 = a0.f_2.clone();
t_102 = Tstd_app_Command { v: Arc::new(__nm_Tstd_app_Command::C10(3u64, v_93, t_101)) };
t_103 = { let mut __t = t_100; let __v = t_102; __nm_push("ui.demo.step.on", &mut __t, __v); __t };
r_212 = Tui_demo_Out { f_0: t_99, f_1: t_103 };
}
__nm_Tstd_app_Event::C8(__f0) => {
v_104 = __f0.clone();
t_105 = a0.f_0.clone();
t_106 = a0.f_1.clone();
t_107 = a0.f_2.clone();
t_108 = a0.f_3.clone();
t_109 = a0.f_4.clone();
t_110 = Tui_demo_State { f_0: t_105, f_1: t_106, f_2: t_107, f_3: t_108, f_4: t_109 };
r_212 = k_ui_demo_out_of_8b8360b5(t_110);
}
__nm_Tstd_app_Event::C9(__f0) => {
v_111 = __f0.clone();
t_112 = a0.f_0.clone();
t_113 = a0.f_1.clone();
t_114 = a0.f_2.clone();
t_115 = a0.f_3.clone();
t_116 = a0.f_4.clone();
t_117 = Tui_demo_State { f_0: t_112, f_1: t_113, f_2: t_114, f_3: t_115, f_4: t_116 };
r_212 = k_ui_demo_out_of_8b8360b5(t_117);
}
__nm_Tstd_app_Event::C10(__f0, __f1) => {
v_118 = __f0.clone();
v_119 = __f1.clone();
t_120 = a0.f_0.clone();
t_121 = a0.f_1.clone();
t_122 = a0.f_2.clone();
t_123 = a0.f_3.clone();
t_124 = a0.f_4.clone();
t_125 = Tui_demo_State { f_0: t_120, f_1: t_121, f_2: t_122, f_3: t_123, f_4: t_124 };
r_212 = k_ui_demo_out_of_8b8360b5(t_125);
}
__nm_Tstd_app_Event::C11(__f0) => {
v_126 = __f0.clone();
t_127 = a0.f_0.clone();
t_128 = a0.f_1.clone();
t_129 = a0.f_2.clone();
t_130 = a0.f_3.clone();
t_131 = a0.f_4.clone();
t_132 = Tui_demo_State { f_0: t_127, f_1: t_128, f_2: t_129, f_3: t_130, f_4: t_131 };
r_212 = k_ui_demo_out_of_8b8360b5(t_132);
}
__nm_Tstd_app_Event::C12(__f0, __f1) => {
v_133 = __f0.clone();
v_134 = __f1.clone();
t_135 = a0.f_0.clone();
t_136 = a0.f_1.clone();
t_137 = a0.f_2.clone();
t_138 = a0.f_3.clone();
t_139 = a0.f_4.clone();
t_140 = Tui_demo_State { f_0: t_135, f_1: t_136, f_2: t_137, f_3: t_138, f_4: t_139 };
r_212 = k_ui_demo_out_of_8b8360b5(t_140);
}
__nm_Tstd_app_Event::C13(__f0, __f1) => {
v_141 = __f0.clone();
v_142 = __f1.clone();
t_143 = a0.f_0.clone();
t_144 = a0.f_1.clone();
t_145 = a0.f_2.clone();
t_146 = a0.f_3.clone();
t_147 = a0.f_4.clone();
t_148 = Tui_demo_State { f_0: t_143, f_1: t_144, f_2: t_145, f_3: t_146, f_4: t_147 };
r_212 = k_ui_demo_out_of_8b8360b5(t_148);
}
__nm_Tstd_app_Event::C14(__f0, __f1, __f2, __f3, __f4, __f5, __f6, __f7) => {
v_149 = __f0.clone();
v_150 = __f1.clone();
v_151 = __f2.clone();
v_152 = __f3.clone();
v_153 = __f4.clone();
v_154 = __f5.clone();
v_155 = __f6.clone();
v_156 = __f7.clone();
t_157 = a0.f_0.clone();
t_158 = a0.f_1.clone();
t_159 = a0.f_2.clone();
t_160 = a0.f_3.clone();
t_161 = a0.f_4.clone();
t_162 = Tui_demo_State { f_0: t_157, f_1: t_158, f_2: t_159, f_3: t_160, f_4: t_161 };
r_212 = k_ui_demo_out_of_8b8360b5(t_162);
}
__nm_Tstd_app_Event::C15(__f0, __f1, __f2, __f3) => {
v_163 = __f0.clone();
v_164 = __f1.clone();
v_165 = __f2.clone();
v_166 = __f3.clone();
t_167 = a0.f_0.clone();
t_168 = a0.f_1.clone();
t_169 = a0.f_2.clone();
t_170 = a0.f_3.clone();
t_171 = a0.f_4.clone();
t_172 = Tui_demo_State { f_0: t_167, f_1: t_168, f_2: t_169, f_3: t_170, f_4: t_171 };
r_212 = k_ui_demo_out_of_8b8360b5(t_172);
}
__nm_Tstd_app_Event::C16(__f0, __f1, __f2, __f3) => {
v_173 = __f0.clone();
v_174 = __f1.clone();
v_175 = __f2.clone();
v_176 = __f3.clone();
t_177 = a0.f_0.clone();
t_178 = a0.f_1.clone();
t_179 = a0.f_2.clone();
t_180 = a0.f_3.clone();
t_181 = a0.f_4.clone();
t_182 = Tui_demo_State { f_0: t_177, f_1: t_178, f_2: t_179, f_3: t_180, f_4: t_181 };
r_212 = k_ui_demo_out_of_8b8360b5(t_182);
}
__nm_Tstd_app_Event::C17(__f0, __f1, __f2, __f3, __f4, __f5, __f6) => {
v_183 = __f0.clone();
v_184 = __f1.clone();
v_185 = __f2.clone();
v_186 = __f3.clone();
v_187 = __f4.clone();
v_188 = __f5.clone();
v_189 = __f6.clone();
t_190 = a0.f_0.clone();
t_191 = a0.f_1.clone();
t_192 = a0.f_2.clone();
t_193 = a0.f_3.clone();
t_194 = a0.f_4.clone();
t_195 = Tui_demo_State { f_0: t_190, f_1: t_191, f_2: t_192, f_3: t_193, f_4: t_194 };
r_212 = k_ui_demo_out_of_8b8360b5(t_195);
}
__nm_Tstd_app_Event::C18(__f0, __f1) => {
v_196 = __f0.clone();
v_197 = __f1.clone();
t_198 = a0.f_0.clone();
t_199 = a0.f_1.clone();
t_200 = a0.f_2.clone();
t_201 = a0.f_3.clone();
t_202 = a0.f_4.clone();
t_203 = Tui_demo_State { f_0: t_198, f_1: t_199, f_2: t_200, f_3: t_201, f_4: t_202 };
r_212 = k_ui_demo_out_of_8b8360b5(t_203);
}
__nm_Tstd_app_Event::C19(__f0, __f1) => {
v_204 = __f0.clone();
v_205 = __f1.clone();
t_206 = a0.f_0.clone();
t_207 = a0.f_1.clone();
t_208 = a0.f_2.clone();
t_209 = a0.f_3.clone();
t_210 = a0.f_4.clone();
t_211 = Tui_demo_State { f_0: t_206, f_1: t_207, f_2: t_208, f_3: t_209, f_4: t_210 };
r_212 = k_ui_demo_out_of_8b8360b5(t_211);
}
_ => {
__nm_trap();
}
}
}
return r_212;
}

fn k_ui_demo_style_daaa816d__nm_init() -> Tstd_ui_Style {
let mut t_0: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_1: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_2: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_3: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_4: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_5: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_6: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_7: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_8: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_9: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_10: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_11: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_12: Arc<Vec<Tstd_ui_WidgetVisuals>> = Arc::new(Vec::new());
let mut t_13: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_14: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_15: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_16: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_17: Tstd_ui_WidgetVisuals = Tstd_ui_WidgetVisuals::__nm_zero();
let mut t_18: Arc<Vec<Tstd_ui_WidgetVisuals>> = Arc::new(Vec::new());
let mut t_19: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_20: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_21: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_22: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_23: Tstd_ui_WidgetVisuals = Tstd_ui_WidgetVisuals::__nm_zero();
let mut t_24: Arc<Vec<Tstd_ui_WidgetVisuals>> = Arc::new(Vec::new());
let mut t_25: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_26: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_27: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_28: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_29: Tstd_ui_WidgetVisuals = Tstd_ui_WidgetVisuals::__nm_zero();
let mut t_30: Arc<Vec<Tstd_ui_WidgetVisuals>> = Arc::new(Vec::new());
let mut t_31: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_32: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_33: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_34: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_35: Tstd_ui_WidgetVisuals = Tstd_ui_WidgetVisuals::__nm_zero();
let mut t_36: Arc<Vec<Tstd_ui_WidgetVisuals>> = Arc::new(Vec::new());
let mut t_37: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_38: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_39: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_40: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_41: Tstd_ui_WidgetVisuals = Tstd_ui_WidgetVisuals::__nm_zero();
let mut t_42: Arc<Vec<Tstd_ui_WidgetVisuals>> = Arc::new(Vec::new());
let mut t_43: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_44: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_45: Tstd_ui_TextStyle = Tstd_ui_TextStyle::__nm_zero();
let mut t_46: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_47: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_48: Tstd_ui_TextStyle = Tstd_ui_TextStyle::__nm_zero();
let mut t_49: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_50: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_51: Tstd_ui_TextStyle = Tstd_ui_TextStyle::__nm_zero();
let mut t_52: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_53: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_54: Tstd_ui_TextStyle = Tstd_ui_TextStyle::__nm_zero();
let mut t_55: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_56: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_57: Tstd_ui_TextStyle = Tstd_ui_TextStyle::__nm_zero();
let mut t_58: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_59: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_60: Tstd_ui_TextStyle = Tstd_ui_TextStyle::__nm_zero();
let mut t_61: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_62: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_63: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_64: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_65: Tstd_ui_Pressed = Tstd_ui_Pressed::__nm_zero();
let mut t_66: Tstd_ui_IconPalette = Tstd_ui_IconPalette::__nm_zero();
let mut t_67: Tstd_ui_Tooltips = Tstd_ui_Tooltips::__nm_zero();
let mut t_68: Tstd_ui_Controls = Tstd_ui_Controls::__nm_zero();
t_0 = k_ui_demo_col_f526d72f_u(26u8, 29u8, 36u8, 255u8);
t_1 = k_ui_demo_col_f526d72f_u(30u8, 34u8, 42u8, 255u8);
t_2 = k_ui_demo_col_f526d72f_u(70u8, 78u8, 92u8, 255u8);
t_3 = k_ui_demo_col_f526d72f_u(32u8, 36u8, 44u8, 255u8);
t_4 = k_ui_demo_col_f526d72f_u(18u8, 20u8, 26u8, 255u8);
t_5 = k_ui_demo_col_f526d72f_u(22u8, 25u8, 32u8, 255u8);
t_6 = k_ui_demo_col_f526d72f_u(255u8, 190u8, 80u8, 255u8);
t_7 = k_ui_demo_col_f526d72f_u(255u8, 100u8, 100u8, 255u8);
t_8 = k_ui_demo_col_f526d72f_u(110u8, 170u8, 255u8, 255u8);
t_9 = k_ui_demo_col_f526d72f_u(140u8, 148u8, 162u8, 255u8);
t_10 = k_ui_demo_col_f526d72f_u(50u8, 100u8, 180u8, 160u8);
t_11 = k_ui_demo_col_f526d72f_u(120u8, 170u8, 255u8, 255u8);
t_12 = Arc::new(Vec::<Tstd_ui_WidgetVisuals>::new());
t_13 = k_ui_demo_col_f526d72f_u(34u8, 38u8, 46u8, 255u8);
t_14 = k_ui_demo_col_f526d72f_u(34u8, 38u8, 46u8, 255u8);
t_15 = k_ui_demo_col_f526d72f_u(60u8, 66u8, 78u8, 255u8);
t_16 = k_ui_demo_col_f526d72f_u(190u8, 196u8, 208u8, 255u8);
t_17 = Tstd_ui_WidgetVisuals { f_0: t_13, f_1: t_14, f_2: f64::from_bits(4607182418800017408u64), f_3: t_15, f_4: 2u8, f_5: f64::from_bits(4607182418800017408u64), f_6: t_16, f_7: f64::from_bits(0u64) };
t_18 = { let mut __t = t_12; let __v = t_17; __nm_push("ui.demo.style", &mut __t, __v); __t };
t_19 = k_ui_demo_col_f526d72f_u(52u8, 58u8, 70u8, 255u8);
t_20 = k_ui_demo_col_f526d72f_u(48u8, 54u8, 66u8, 255u8);
t_21 = k_ui_demo_col_f526d72f_u(70u8, 78u8, 92u8, 255u8);
t_22 = k_ui_demo_col_f526d72f_u(220u8, 224u8, 230u8, 255u8);
t_23 = Tstd_ui_WidgetVisuals { f_0: t_19, f_1: t_20, f_2: f64::from_bits(4607182418800017408u64), f_3: t_21, f_4: 3u8, f_5: f64::from_bits(4607182418800017408u64), f_6: t_22, f_7: f64::from_bits(0u64) };
t_24 = { let mut __t = t_18; let __v = t_23; __nm_push("ui.demo.style", &mut __t, __v); __t };
t_25 = k_ui_demo_col_f526d72f_u(66u8, 76u8, 96u8, 255u8);
t_26 = k_ui_demo_col_f526d72f_u(62u8, 72u8, 92u8, 255u8);
t_27 = k_ui_demo_col_f526d72f_u(110u8, 150u8, 220u8, 255u8);
t_28 = k_ui_demo_col_f526d72f_u(255u8, 255u8, 255u8, 255u8);
t_29 = Tstd_ui_WidgetVisuals { f_0: t_25, f_1: t_26, f_2: f64::from_bits(4607182418800017408u64), f_3: t_27, f_4: 3u8, f_5: f64::from_bits(4609434218613702656u64), f_6: t_28, f_7: f64::from_bits(4607182418800017408u64) };
t_30 = { let mut __t = t_24; let __v = t_29; __nm_push("ui.demo.style", &mut __t, __v); __t };
t_31 = k_ui_demo_col_f526d72f_u(40u8, 84u8, 150u8, 255u8);
t_32 = k_ui_demo_col_f526d72f_u(40u8, 84u8, 150u8, 255u8);
t_33 = k_ui_demo_col_f526d72f_u(140u8, 180u8, 255u8, 255u8);
t_34 = k_ui_demo_col_f526d72f_u(255u8, 255u8, 255u8, 255u8);
t_35 = Tstd_ui_WidgetVisuals { f_0: t_31, f_1: t_32, f_2: f64::from_bits(4607182418800017408u64), f_3: t_33, f_4: 3u8, f_5: f64::from_bits(4611686018427387904u64), f_6: t_34, f_7: f64::from_bits(4607182418800017408u64) };
t_36 = { let mut __t = t_30; let __v = t_35; __nm_push("ui.demo.style", &mut __t, __v); __t };
t_37 = k_ui_demo_col_f526d72f_u(48u8, 56u8, 70u8, 255u8);
t_38 = k_ui_demo_col_f526d72f_u(48u8, 56u8, 70u8, 255u8);
t_39 = k_ui_demo_col_f526d72f_u(90u8, 110u8, 150u8, 255u8);
t_40 = k_ui_demo_col_f526d72f_u(220u8, 224u8, 230u8, 255u8);
t_41 = Tstd_ui_WidgetVisuals { f_0: t_37, f_1: t_38, f_2: f64::from_bits(4607182418800017408u64), f_3: t_39, f_4: 3u8, f_5: f64::from_bits(4607182418800017408u64), f_6: t_40, f_7: f64::from_bits(0u64) };
t_42 = { let mut __t = t_36; let __v = t_41; __nm_push("ui.demo.style", &mut __t, __v); __t };
t_43 = Arc::new(Vec::<Tstd_ui_TextStyle>::new());
t_44 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_45 = Tstd_ui_TextStyle { f_0: Arc::<str>::from("Small"), f_1: f64::from_bits(4622382067542392832u64), f_2: t_44 };
t_46 = { let mut __t = t_43; let __v = t_45; __nm_push("ui.demo.style", &mut __t, __v); __t };
t_47 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_48 = Tstd_ui_TextStyle { f_0: Arc::<str>::from("Body"), f_1: f64::from_bits(4624633867356078080u64), f_2: t_47 };
t_49 = { let mut __t = t_46; let __v = t_48; __nm_push("ui.demo.style", &mut __t, __v); __t };
t_50 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C1) };
t_51 = Tstd_ui_TextStyle { f_0: Arc::<str>::from("Monospace"), f_1: f64::from_bits(4624070917402656768u64), f_2: t_50 };
t_52 = { let mut __t = t_49; let __v = t_51; __nm_push("ui.demo.style", &mut __t, __v); __t };
t_53 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_54 = Tstd_ui_TextStyle { f_0: Arc::<str>::from("Button"), f_1: f64::from_bits(4624633867356078080u64), f_2: t_53 };
t_55 = { let mut __t = t_52; let __v = t_54; __nm_push("ui.demo.style", &mut __t, __v); __t };
t_56 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_57 = Tstd_ui_TextStyle { f_0: Arc::<str>::from("Heading"), f_1: f64::from_bits(4627448617123184640u64), f_2: t_56 };
t_58 = { let mut __t = t_55; let __v = t_57; __nm_push("ui.demo.style", &mut __t, __v); __t };
t_59 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_60 = Tstd_ui_TextStyle { f_0: Arc::<str>::from("Caption"), f_1: f64::from_bits(4622945017495814144u64), f_2: t_59 };
t_61 = { let mut __t = t_58; let __v = t_60; __nm_push("ui.demo.style", &mut __t, __v); __t };
t_62 = k_ui_demo_col_f526d72f_u(34u8, 38u8, 46u8, 255u8);
t_63 = k_ui_demo_col_f526d72f_u(18u8, 20u8, 26u8, 255u8);
t_64 = k_ui_demo_col_f526d72f_u(70u8, 78u8, 92u8, 255u8);
t_65 = Tstd_ui_Pressed { f_0: t_62, f_1: t_63, f_2: t_64, f_3: f64::from_bits(4607182418800017408u64), f_4: (1u32 as i32) };
t_66 = k_ui_demo_icons_3046e272();
t_67 = Tstd_ui_Tooltips { f_0: 1u8, f_1: 500u32, f_2: 1u8, f_3: Arc::<str>::from("F1"), f_4: 280u32, f_5: 420u32, f_6: 360u32 };
t_68 = k_ui_demo_controls_9217cce0();
return Tstd_ui_Style { f_0: 1u8, f_1: t_0, f_2: t_1, f_3: f64::from_bits(4607182418800017408u64), f_4: t_2, f_5: t_3, f_6: t_4, f_7: t_5, f_8: t_6, f_9: t_7, f_10: t_8, f_11: t_9, f_12: t_10, f_13: f64::from_bits(4607182418800017408u64), f_14: t_11, f_15: t_42, f_16: f64::from_bits(4620693217682128896u64), f_17: f64::from_bits(4618441417868443648u64), f_18: f64::from_bits(4621819117588971520u64), f_19: f64::from_bits(4617315517961601024u64), f_20: f64::from_bits(4618441417868443648u64), f_21: f64::from_bits(4621819117588971520u64), f_22: f64::from_bits(4630826316843712512u64), f_23: f64::from_bits(4627448617123184640u64), f_24: f64::from_bits(4624070917402656768u64), f_25: f64::from_bits(4616189618054758400u64), f_26: f64::from_bits(4621819117588971520u64), f_27: t_61, f_28: f64::from_bits(4591870180066957722u64), f_29: t_65, f_30: t_66, f_31: t_67, f_32: t_68 };
}

pub fn k_ui_demo_style_daaa816d() -> Tstd_ui_Style {
thread_local! { static __NM_C: Tstd_ui_Style = k_ui_demo_style_daaa816d__nm_init(); }
__NM_C.with(|c| c.clone())
}

pub fn k_ui_demo_view_e51d142d(mut a0: Tui_demo_State) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Frame>> {
return { let __c0 = a0; (Arc::new(move |_a0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Frame> { k_ui_demo_view_e51d142d_l_0(__c0.clone(), _a0) }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Frame>>) };
}

pub fn k_ui_demo_view_e51d142d_l_0(mut cp_225: Tui_demo_State, mut a0: i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Frame> {
return { let __c0 = cp_225; let __c1 = a0; (Arc::new(move |_a0: i32| -> Tstd_ui_Frame { k_ui_demo_view_e51d142d_l_1(__c0.clone(), __c1.clone(), _a0) }) as Arc<dyn Fn(i32) -> Tstd_ui_Frame>) };
}

pub fn k_ui_demo_view_e51d142d_l_1(mut cp_2: Tui_demo_State, mut cp_4: i32, mut a0: i32) -> Tstd_ui_Frame {
let mut t_3: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_5: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_6: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_7: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_8: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_9: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_10: Arc<Vec<Tstd_ui_Menu>> = Arc::new(Vec::new());
let mut t_11: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_12: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_13: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_14: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_15: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_16: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_17: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_18: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_19: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_20: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_21: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_22: Big = Big::default();
let mut t_23: Arc<str> = Arc::<str>::from("");
let mut t_24: Arc<str> = Arc::<str>::from("");
let mut t_25: Arc<str> = Arc::<str>::from("");
let mut t_26: Big = Big::default();
let mut t_27: Arc<str> = Arc::<str>::from("");
let mut t_28: Big = Big::default();
let mut t_29: Arc<str> = Arc::<str>::from("");
let mut t_30: Big = Big::default();
let mut t_31: Arc<str> = Arc::<str>::from("");
let mut t_32: Arc<str> = Arc::<str>::from("");
let mut t_33: Arc<str> = Arc::<str>::from("");
let mut t_34: Arc<str> = Arc::<str>::from("");
let mut t_35: Arc<str> = Arc::<str>::from("");
let mut t_36: Arc<str> = Arc::<str>::from("");
let mut t_37: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_38: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_39: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_40: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_41: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_42: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_43: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_44: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_45: Tstd_ui_At = Tstd_ui_At::__nm_zero();
let mut t_46: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_47: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_48: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_49: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_50: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_51: Big = Big::default();
let mut t_52: Big = Big::default();
let mut t_53: u8 = 0u8;
let mut t_54: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_55: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_56: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_57: Tstd_ui_At = Tstd_ui_At::__nm_zero();
let mut t_58: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_59: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_60: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_61: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_62: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_63: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_64: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_65: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_66: Tstd_ui_At = Tstd_ui_At::__nm_zero();
let mut t_67: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_68: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_69: Arc<str> = Arc::<str>::from("");
let mut t_70: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_71: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_72: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_73: Tstd_ui_At = Tstd_ui_At::__nm_zero();
let mut t_74: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_75: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_76: i64 = 0i64;
let mut t_77: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_78: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_79: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_80: Tstd_ui_At = Tstd_ui_At::__nm_zero();
let mut t_81: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_82: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_83: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_84: Big = Big::default();
let mut t_85: u32 = 0u32;
let mut t_86: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_87: Big = Big::default();
let mut t_88: u32 = 0u32;
let mut t_89: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_90: Big = Big::default();
let mut t_91: u32 = 0u32;
let mut t_92: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_93: Big = Big::default();
let mut t_94: u32 = 0u32;
let mut t_95: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_96: Big = Big::default();
let mut t_97: u32 = 0u32;
let mut t_98: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_99: Big = Big::default();
let mut t_100: u32 = 0u32;
let mut t_101: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_102: Big = Big::default();
let mut t_103: u32 = 0u32;
let mut t_104: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_105: Big = Big::default();
let mut t_106: u32 = 0u32;
let mut t_107: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_108: Big = Big::default();
let mut t_109: u32 = 0u32;
let mut t_110: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_111: Big = Big::default();
let mut t_112: u32 = 0u32;
let mut t_113: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_114: Big = Big::default();
let mut t_115: u32 = 0u32;
let mut t_116: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_117: Big = Big::default();
let mut t_118: u32 = 0u32;
let mut t_119: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_120: Big = Big::default();
let mut t_121: u32 = 0u32;
let mut t_122: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_123: Big = Big::default();
let mut t_124: u32 = 0u32;
let mut t_125: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_126: Big = Big::default();
let mut t_127: u32 = 0u32;
let mut t_128: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_129: Big = Big::default();
let mut t_130: u32 = 0u32;
let mut t_131: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_132: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_133: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_134: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_135: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_136: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_137: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_138: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_139: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_140: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_141: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_142: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_143: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_144: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_145: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_146: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_147: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_148: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_149: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_150: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_151: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_152: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_153: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_154: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_155: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_156: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_157: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_158: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_159: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_160: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_161: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_162: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_163: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_164: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_165: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_166: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_167: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_168: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_169: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_170: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_171: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_172: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_173: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_174: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_175: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_176: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_177: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_178: i32 = 0i32;
let mut t_179: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_180: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_181: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_182: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_183: i32 = 0i32;
let mut t_184: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_185: Arc<str> = Arc::<str>::from("");
let mut t_186: Arc<str> = Arc::<str>::from("");
let mut t_187: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_188: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_189: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_190: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_191: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_192: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_193: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_194: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_195: Tstd_ui_Mask = Tstd_ui_Mask::__nm_zero();
let mut t_196: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_197: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_198: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_199: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_200: Tstd_ui_At = Tstd_ui_At::__nm_zero();
let mut t_201: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_202: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_203: Tstd_ui_Mask = Tstd_ui_Mask::__nm_zero();
let mut t_204: Big = Big::default();
let mut t_205: Big = Big::default();
let mut t_206: u8 = 0u8;
let mut t_207: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut x_208: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_209: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_210: Tstd_ui_At = Tstd_ui_At::__nm_zero();
let mut t_212: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_213: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_214: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_215: Tstd_ui_At = Tstd_ui_At::__nm_zero();
let mut t_216: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_217: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_218: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_219: Tstd_ui_At = Tstd_ui_At::__nm_zero();
let mut t_220: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut x_221: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_222: Tstd_ui_Style = Tstd_ui_Style::__nm_zero();
let mut t_223: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_224: Arc<Vec<Tstd_app_Binding>> = Arc::new(Vec::new());
t_3 = Arc::new(Vec::<Tstd_ui_Node>::new());
t_5 = k_ui_demo_rc_e68d1485_u((0u32 as i32), (0u32 as i32), cp_4, (34u32 as i32));
t_6 = k_ui_demo_col_f526d72f_u(38u8, 43u8, 54u8, 255u8);
t_7 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(t_5, t_6)) };
t_8 = { let mut __t = t_3; let __v = t_7; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_9 = k_ui_demo_rc_e68d1485_u((0u32 as i32), (0u32 as i32), cp_4, (34u32 as i32));
t_10 = k_ui_demo_menus_b183e2f6();
t_11 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C9(t_9, t_10)) };
t_12 = { let mut __t = t_8; let __v = t_11; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_13 = k_ui_demo_rc_e68d1485_u((16u32 as i32), (44u32 as i32), (420u32 as i32), (36u32 as i32));
t_14 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_15 = k_ui_demo_col_f526d72f_u(240u8, 244u8, 250u8, 255u8);
t_16 = Tstd_ui_Text { f_0: Arc::<str>::from("Noema UI demo"), f_1: f64::from_bits(4627448617123184640u64), f_2: t_14, f_3: t_15 };
t_17 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
t_18 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C1) };
t_19 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_13, t_16, t_17, t_18)) };
t_20 = { let mut __t = t_12; let __v = t_19; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_21 = k_ui_demo_rc_e68d1485_u((16u32 as i32), (84u32 as i32), (640u32 as i32), (24u32 as i32));
t_22 = cp_2.f_0.clone();
t_23 = k_ui_demo_num_text_a6c99f3d(t_22);
t_24 = k_ui_demo_cat_67cf33ca_u(Arc::<str>::from("Clicks "), t_23);
t_25 = k_ui_demo_cat_67cf33ca_u(t_24, Arc::<str>::from(", menu picks "));
t_26 = cp_2.f_3.clone();
t_27 = k_ui_demo_num_text_a6c99f3d(t_26);
t_28 = __nm_bofs(((cp_4) as i128));
t_29 = k_ui_demo_num_text_a6c99f3d(t_28);
t_30 = __nm_bofs(((a0) as i128));
t_31 = k_ui_demo_num_text_a6c99f3d(t_30);
t_32 = k_ui_demo_cat_67cf33ca_u(Arc::<str>::from(" x "), t_31);
t_33 = k_ui_demo_cat_67cf33ca_u(t_29, t_32);
t_34 = k_ui_demo_cat_67cf33ca_u(Arc::<str>::from(", window "), t_33);
t_35 = k_ui_demo_cat_67cf33ca_u(t_27, t_34);
t_36 = k_ui_demo_cat_67cf33ca_u(t_25, t_35);
t_37 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C1) };
t_38 = k_ui_demo_col_f526d72f_u(170u8, 180u8, 196u8, 255u8);
t_39 = Tstd_ui_Text { f_0: t_36, f_1: f64::from_bits(4624070917402656768u64), f_2: t_37, f_3: t_38 };
t_40 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
t_41 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C1) };
t_42 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_21, t_39, t_40, t_41)) };
t_43 = { let mut __t = t_20; let __v = t_42; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_44 = k_std_ui_name_4afe3c10(Arc::<str>::from("count"));
t_45 = k_ui_demo_at_54894e62_u(t_44, 1u32);
t_46 = k_ui_demo_rc_e68d1485_u((16u32 as i32), (120u32 as i32), (150u32 as i32), (34u32 as i32));
t_47 = k_ui_demo_label_mk_47dd91ec(Arc::<str>::from("Count clicks"));
t_48 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_49 = k_ui_demo_col_f526d72f_u(240u8, 244u8, 250u8, 255u8);
t_50 = Tstd_ui_Text { f_0: Arc::<str>::from("Click me"), f_1: f64::from_bits(4624633867356078080u64), f_2: t_48, f_3: t_49 };
t_51 = Big::S(0i64);
t_52 = cp_2.f_0.clone();
t_53 = __nm_blt(t_51, t_52);
t_54 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C4(t_45, t_46, t_47, t_50, 1u8, t_53, Arc::<str>::from(""), Arc::<str>::from(""))) };
t_55 = { let mut __t = t_43; let __v = t_54; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_56 = k_std_ui_name_4afe3c10(Arc::<str>::from("disabled"));
t_57 = k_ui_demo_at_54894e62_u(t_56, 2u32);
t_58 = k_ui_demo_rc_e68d1485_u((176u32 as i32), (120u32 as i32), (150u32 as i32), (34u32 as i32));
t_59 = k_ui_demo_label_mk_47dd91ec(Arc::<str>::from("Disabled button"));
t_60 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_61 = k_ui_demo_col_f526d72f_u(240u8, 244u8, 250u8, 255u8);
t_62 = Tstd_ui_Text { f_0: Arc::<str>::from("Disabled"), f_1: f64::from_bits(4624633867356078080u64), f_2: t_60, f_3: t_61 };
t_63 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C4(t_57, t_58, t_59, t_62, 0u8, 0u8, Arc::<str>::from(""), Arc::<str>::from(""))) };
t_64 = { let mut __t = t_55; let __v = t_63; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_65 = k_std_ui_name_4afe3c10(Arc::<str>::from("name"));
t_66 = k_ui_demo_at_54894e62_u(t_65, 3u32);
t_67 = k_ui_demo_rc_e68d1485_u((16u32 as i32), (170u32 as i32), (310u32 as i32), (30u32 as i32));
t_68 = k_ui_demo_label_mk_47dd91ec(Arc::<str>::from("Name"));
t_69 = cp_2.f_2.clone();
t_70 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C5(t_66, t_67, t_68, t_69, Arc::<str>::from(""), Arc::<str>::from(""))) };
t_71 = { let mut __t = t_64; let __v = t_70; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_72 = k_std_ui_name_4afe3c10(Arc::<str>::from("amount"));
t_73 = k_ui_demo_at_54894e62_u(t_72, 4u32);
t_74 = k_ui_demo_rc_e68d1485_u((16u32 as i32), (210u32 as i32), (150u32 as i32), (30u32 as i32));
t_75 = k_ui_demo_label_mk_47dd91ec(Arc::<str>::from("Amount"));
t_76 = cp_2.f_1.clone();
t_77 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C6(t_73, t_74, t_75, t_76, (0u64 as i64), (100u64 as i64), Arc::<str>::from(""), Arc::<str>::from(""))) };
t_78 = { let mut __t = t_71; let __v = t_77; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_79 = k_std_ui_name_4afe3c10(Arc::<str>::from("pixels"));
t_80 = k_ui_demo_at_54894e62_u(t_79, 5u32);
t_81 = k_ui_demo_rc_e68d1485_u((360u32 as i32), (120u32 as i32), (128u32 as i32), (128u32 as i32));
t_82 = k_ui_demo_label_mk_47dd91ec(Arc::<str>::from("Pixels"));
t_83 = Arc::new(Vec::<u32>::new());
t_84 = cp_2.f_4.clone();
t_85 = k_ui_demo_pixel_3ddec324_u(t_84, 4280827080u32);
t_86 = { let mut __t = t_83; let __v = t_85; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_87 = cp_2.f_4.clone();
t_88 = k_ui_demo_pixel_3ddec324_u(t_87, 4280837290u32);
t_89 = { let mut __t = t_86; let __v = t_88; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_90 = cp_2.f_4.clone();
t_91 = k_ui_demo_pixel_3ddec324_u(t_90, 4280847500u32);
t_92 = { let mut __t = t_89; let __v = t_91; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_93 = cp_2.f_4.clone();
t_94 = k_ui_demo_pixel_3ddec324_u(t_93, 4280857710u32);
t_95 = { let mut __t = t_92; let __v = t_94; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_96 = cp_2.f_4.clone();
t_97 = k_ui_demo_pixel_3ddec324_u(t_96, 4284103880u32);
t_98 = { let mut __t = t_95; let __v = t_97; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_99 = cp_2.f_4.clone();
t_100 = k_ui_demo_pixel_3ddec324_u(t_99, 4284114090u32);
t_101 = { let mut __t = t_98; let __v = t_100; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_102 = cp_2.f_4.clone();
t_103 = k_ui_demo_pixel_3ddec324_u(t_102, 4284124300u32);
t_104 = { let mut __t = t_101; let __v = t_103; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_105 = cp_2.f_4.clone();
t_106 = k_ui_demo_pixel_3ddec324_u(t_105, 4284134510u32);
t_107 = { let mut __t = t_104; let __v = t_106; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_108 = cp_2.f_4.clone();
t_109 = k_ui_demo_pixel_3ddec324_u(t_108, 4287380680u32);
t_110 = { let mut __t = t_107; let __v = t_109; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_111 = cp_2.f_4.clone();
t_112 = k_ui_demo_pixel_3ddec324_u(t_111, 4287390890u32);
t_113 = { let mut __t = t_110; let __v = t_112; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_114 = cp_2.f_4.clone();
t_115 = k_ui_demo_pixel_3ddec324_u(t_114, 4287401100u32);
t_116 = { let mut __t = t_113; let __v = t_115; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_117 = cp_2.f_4.clone();
t_118 = k_ui_demo_pixel_3ddec324_u(t_117, 4287411310u32);
t_119 = { let mut __t = t_116; let __v = t_118; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_120 = cp_2.f_4.clone();
t_121 = k_ui_demo_pixel_3ddec324_u(t_120, 4290657480u32);
t_122 = { let mut __t = t_119; let __v = t_121; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_123 = cp_2.f_4.clone();
t_124 = k_ui_demo_pixel_3ddec324_u(t_123, 4290667690u32);
t_125 = { let mut __t = t_122; let __v = t_124; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_126 = cp_2.f_4.clone();
t_127 = k_ui_demo_pixel_3ddec324_u(t_126, 4290677900u32);
t_128 = { let mut __t = t_125; let __v = t_127; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_129 = cp_2.f_4.clone();
t_130 = k_ui_demo_pixel_3ddec324_u(t_129, 4290688110u32);
t_131 = { let mut __t = t_128; let __v = t_130; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_132 = k_ui_demo_rc_e68d1485_u((0u32 as i32), (0u32 as i32), (4u32 as i32), (4u32 as i32));
t_133 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C7(t_80, t_81, t_82, 4u32, 4u32, t_131, 0u64, t_132, Arc::<str>::from(""), Arc::<str>::from(""))) };
t_134 = { let mut __t = t_78; let __v = t_133; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_135 = k_ui_demo_rc_e68d1485_u((356u32 as i32), (116u32 as i32), (136u32 as i32), (136u32 as i32));
t_136 = k_ui_demo_col_f526d72f_u(110u8, 170u8, 255u8, 255u8);
t_137 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C1(t_135, f64::from_bits(4611686018427387904u64), t_136)) };
t_138 = { let mut __t = t_134; let __v = t_137; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_139 = k_ui_demo_col_f526d72f_u(70u8, 78u8, 92u8, 255u8);
t_140 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C2((16u32 as i32), (270u32 as i32), (492u32 as i32), (270u32 as i32), f64::from_bits(4611686018427387904u64), t_139)) };
t_141 = { let mut __t = t_138; let __v = t_140; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_142 = k_ui_demo_rc_e68d1485_u((16u32 as i32), (284u32 as i32), (200u32 as i32), (44u32 as i32));
t_143 = Arc::new(Vec::<Tstd_ui_Node>::new());
t_144 = k_ui_demo_rc_e68d1485_u((16u32 as i32), (284u32 as i32), (200u32 as i32), (44u32 as i32));
t_145 = k_ui_demo_col_f526d72f_u(48u8, 56u8, 70u8, 255u8);
t_146 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(t_144, t_145)) };
t_147 = { let mut __t = t_143; let __v = t_146; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_148 = k_ui_demo_rc_e68d1485_u((24u32 as i32), (284u32 as i32), (600u32 as i32), (44u32 as i32));
t_149 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_150 = k_ui_demo_col_f526d72f_u(255u8, 220u8, 140u8, 255u8);
t_151 = Tstd_ui_Text { f_0: Arc::<str>::from("This text is wider than its clip rectangle and is cut at the edge"), f_1: f64::from_bits(4624633867356078080u64), f_2: t_149, f_3: t_150 };
t_152 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
t_153 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C1) };
t_154 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_148, t_151, t_152, t_153)) };
t_155 = { let mut __t = t_147; let __v = t_154; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_156 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C8(t_142, t_155)) };
t_157 = { let mut __t = t_141; let __v = t_156; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_158 = k_ui_demo_rc_e68d1485_u((240u32 as i32), (284u32 as i32), (252u32 as i32), (44u32 as i32));
t_159 = k_ui_demo_col_f526d72f_u(140u8, 148u8, 162u8, 255u8);
t_160 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C1(t_158, f64::from_bits(4607182418800017408u64), t_159)) };
t_161 = { let mut __t = t_157; let __v = t_160; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_162 = k_ui_demo_rc_e68d1485_u((240u32 as i32), (284u32 as i32), (252u32 as i32), (44u32 as i32));
t_163 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_164 = k_ui_demo_col_f526d72f_u(200u8, 255u8, 200u8, 255u8);
t_165 = Tstd_ui_Text { f_0: Arc::<str>::from("Centered text"), f_1: f64::from_bits(4624633867356078080u64), f_2: t_163, f_3: t_164 };
t_166 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C1) };
t_167 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C1) };
t_168 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_162, t_165, t_166, t_167)) };
t_169 = { let mut __t = t_161; let __v = t_168; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_170 = k_ui_demo_rc_e68d1485_u((16u32 as i32), (340u32 as i32), (476u32 as i32), (24u32 as i32));
t_171 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_172 = k_ui_demo_col_f526d72f_u(140u8, 148u8, 162u8, 255u8);
t_173 = Tstd_ui_Text { f_0: Arc::<str>::from("Right aligned caption"), f_1: f64::from_bits(4622945017495814144u64), f_2: t_171, f_3: t_172 };
t_174 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C2) };
t_175 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
t_176 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_170, t_173, t_174, t_175)) };
t_177 = { let mut __t = t_169; let __v = t_176; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_178 = (a0).wrapping_sub((26u32 as i32));
t_179 = k_ui_demo_rc_e68d1485_u((0u32 as i32), t_178, cp_4, (26u32 as i32));
t_180 = k_ui_demo_col_f526d72f_u(38u8, 43u8, 54u8, 255u8);
t_181 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(t_179, t_180)) };
t_182 = { let mut __t = t_177; let __v = t_181; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_183 = (a0).wrapping_sub((26u32 as i32));
t_184 = k_ui_demo_rc_e68d1485_u((10u32 as i32), t_183, cp_4, (26u32 as i32));
t_185 = cp_2.f_2.clone();
t_186 = k_ui_demo_cat_67cf33ca_u(Arc::<str>::from("Name: "), t_185);
t_187 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_188 = k_ui_demo_col_f526d72f_u(170u8, 180u8, 196u8, 255u8);
t_189 = Tstd_ui_Text { f_0: t_186, f_1: f64::from_bits(4622945017495814144u64), f_2: t_187, f_3: t_188 };
t_190 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
t_191 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C1) };
t_192 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_184, t_189, t_190, t_191)) };
t_193 = { let mut __t = t_182; let __v = t_192; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_194 = k_ui_demo_rc_e68d1485_u((500u32 as i32), (120u32 as i32), (16u32 as i32), (16u32 as i32));
t_195 = k_ui_demo_mask_88ac862e();
t_196 = k_ui_demo_col_f526d72f_u(255u8, 200u8, 90u8, 255u8);
t_197 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C10(t_194, t_195, t_196)) };
t_198 = { let mut __t = t_193; let __v = t_197; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_199 = k_std_ui_name_4afe3c10(Arc::<str>::from("icon"));
t_200 = k_ui_demo_at_54894e62_u(t_199, 9u32);
t_201 = k_ui_demo_rc_e68d1485_u((500u32 as i32), (150u32 as i32), (24u32 as i32), (24u32 as i32));
t_202 = k_ui_demo_label_mk_47dd91ec(Arc::<str>::from("Icon button"));
t_203 = k_ui_demo_mask_88ac862e();
t_204 = Big::S(1i64);
t_205 = cp_2.f_0.clone();
t_206 = __nm_blt(t_204, t_205);
t_207 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C11(t_200, t_201, t_202, t_203, 1u8, t_206, Arc::<str>::from(""), Arc::<str>::from(""))) };
x_208 = { let mut __t = t_198; let __v = t_207; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_209 = k_std_ui_name_4afe3c10(Arc::<str>::from("open-url"));
t_210 = k_ui_demo_at_54894e62_u(t_209, 6u32);
t_212 = __nm_lazy3(1023094411901634952u64, t_210, (16u32 as i32), Arc::<str>::from("Open URL"), { (Arc::new(move |_a0: Tstd_ui_At, _a1: i32, _a2: Arc<str>| -> Tstd_ui_Node { k_ui_demo_btn_f9d8f3ec_u(_a0, _a1, _a2) }) as Arc<dyn Fn(Tstd_ui_At, i32, Arc<str>) -> Tstd_ui_Node>) });
t_213 = { let mut __t = x_208; let __v = t_212; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_214 = k_std_ui_name_4afe3c10(Arc::<str>::from("pick-file"));
t_215 = k_ui_demo_at_54894e62_u(t_214, 7u32);
t_216 = k_ui_demo_btn_f9d8f3ec_u(t_215, (176u32 as i32), Arc::<str>::from("Pick file"));
t_217 = { let mut __t = t_213; let __v = t_216; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_218 = k_std_ui_name_4afe3c10(Arc::<str>::from("write-file"));
t_219 = k_ui_demo_at_54894e62_u(t_218, 8u32);
t_220 = k_ui_demo_btn_f9d8f3ec_u(t_219, (336u32 as i32), Arc::<str>::from("Write file"));
x_221 = { let mut __t = t_217; let __v = t_220; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_222 = k_ui_demo_style_daaa816d();
t_223 = k_ui_demo_col_f526d72f_u(26u8, 29u8, 36u8, 255u8);
t_224 = Arc::new(Vec::<Tstd_app_Binding>::new());
return Tstd_ui_Frame { f_0: t_222, f_1: t_223, f_2: x_221, f_3: Arc::<str>::from("Noema UI demo"), f_4: t_224 };
}

pub fn k_ui_demo_view_e51d142d_u(mut a0: Tui_demo_State, mut a1: i32, mut a2: i32) -> Tstd_ui_Frame {
let mut t_0: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_1: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_2: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_3: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_4: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_5: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_6: Arc<Vec<Tstd_ui_Menu>> = Arc::new(Vec::new());
let mut t_7: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_8: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_9: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_10: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_11: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_12: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_13: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_14: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_15: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_16: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_17: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_18: Big = Big::default();
let mut t_19: Arc<str> = Arc::<str>::from("");
let mut t_20: Arc<str> = Arc::<str>::from("");
let mut t_21: Arc<str> = Arc::<str>::from("");
let mut t_22: Big = Big::default();
let mut t_23: Arc<str> = Arc::<str>::from("");
let mut t_24: Big = Big::default();
let mut t_25: Arc<str> = Arc::<str>::from("");
let mut t_26: Big = Big::default();
let mut t_27: Arc<str> = Arc::<str>::from("");
let mut t_28: Arc<str> = Arc::<str>::from("");
let mut t_29: Arc<str> = Arc::<str>::from("");
let mut t_30: Arc<str> = Arc::<str>::from("");
let mut t_31: Arc<str> = Arc::<str>::from("");
let mut t_32: Arc<str> = Arc::<str>::from("");
let mut t_33: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_34: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_35: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_36: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_37: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_38: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_39: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_40: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_41: Tstd_ui_At = Tstd_ui_At::__nm_zero();
let mut t_42: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_43: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_44: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_45: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_46: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_47: Big = Big::default();
let mut t_48: Big = Big::default();
let mut t_49: u8 = 0u8;
let mut t_50: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_51: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_52: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_53: Tstd_ui_At = Tstd_ui_At::__nm_zero();
let mut t_54: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_55: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_56: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_57: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_58: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_59: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_60: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_61: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_62: Tstd_ui_At = Tstd_ui_At::__nm_zero();
let mut t_63: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_64: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_65: Arc<str> = Arc::<str>::from("");
let mut t_66: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_67: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_68: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_69: Tstd_ui_At = Tstd_ui_At::__nm_zero();
let mut t_70: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_71: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_72: i64 = 0i64;
let mut t_73: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_74: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_75: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_76: Tstd_ui_At = Tstd_ui_At::__nm_zero();
let mut t_77: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_78: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_79: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_80: Big = Big::default();
let mut t_81: u32 = 0u32;
let mut t_82: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_83: Big = Big::default();
let mut t_84: u32 = 0u32;
let mut t_85: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_86: Big = Big::default();
let mut t_87: u32 = 0u32;
let mut t_88: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_89: Big = Big::default();
let mut t_90: u32 = 0u32;
let mut t_91: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_92: Big = Big::default();
let mut t_93: u32 = 0u32;
let mut t_94: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_95: Big = Big::default();
let mut t_96: u32 = 0u32;
let mut t_97: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_98: Big = Big::default();
let mut t_99: u32 = 0u32;
let mut t_100: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_101: Big = Big::default();
let mut t_102: u32 = 0u32;
let mut t_103: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_104: Big = Big::default();
let mut t_105: u32 = 0u32;
let mut t_106: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_107: Big = Big::default();
let mut t_108: u32 = 0u32;
let mut t_109: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_110: Big = Big::default();
let mut t_111: u32 = 0u32;
let mut t_112: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_113: Big = Big::default();
let mut t_114: u32 = 0u32;
let mut t_115: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_116: Big = Big::default();
let mut t_117: u32 = 0u32;
let mut t_118: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_119: Big = Big::default();
let mut t_120: u32 = 0u32;
let mut t_121: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_122: Big = Big::default();
let mut t_123: u32 = 0u32;
let mut t_124: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_125: Big = Big::default();
let mut t_126: u32 = 0u32;
let mut t_127: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_128: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_129: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_130: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_131: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_132: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_133: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_134: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_135: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_136: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_137: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_138: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_139: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_140: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_141: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_142: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_143: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_144: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_145: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_146: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_147: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_148: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_149: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_150: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_151: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_152: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_153: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_154: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_155: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_156: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_157: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_158: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_159: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_160: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_161: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_162: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_163: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_164: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_165: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_166: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_167: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_168: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_169: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_170: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_171: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_172: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_173: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_174: i32 = 0i32;
let mut t_175: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_176: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_177: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_178: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_179: i32 = 0i32;
let mut t_180: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_181: Arc<str> = Arc::<str>::from("");
let mut t_182: Arc<str> = Arc::<str>::from("");
let mut t_183: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_184: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_185: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_186: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_187: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_188: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_189: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_190: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_191: Tstd_ui_Mask = Tstd_ui_Mask::__nm_zero();
let mut t_192: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_193: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_194: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_195: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_196: Tstd_ui_At = Tstd_ui_At::__nm_zero();
let mut t_197: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_198: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_199: Tstd_ui_Mask = Tstd_ui_Mask::__nm_zero();
let mut t_200: Big = Big::default();
let mut t_201: Big = Big::default();
let mut t_202: u8 = 0u8;
let mut t_203: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut x_204: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_205: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_206: Tstd_ui_At = Tstd_ui_At::__nm_zero();
let mut t_208: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_209: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_210: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_211: Tstd_ui_At = Tstd_ui_At::__nm_zero();
let mut t_212: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_213: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_214: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_215: Tstd_ui_At = Tstd_ui_At::__nm_zero();
let mut t_216: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut x_217: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_218: Tstd_ui_Style = Tstd_ui_Style::__nm_zero();
let mut t_219: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_220: Arc<Vec<Tstd_app_Binding>> = Arc::new(Vec::new());
t_0 = Arc::new(Vec::<Tstd_ui_Node>::new());
t_1 = k_ui_demo_rc_e68d1485_u((0u32 as i32), (0u32 as i32), a1, (34u32 as i32));
t_2 = k_ui_demo_col_f526d72f_u(38u8, 43u8, 54u8, 255u8);
t_3 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(t_1, t_2)) };
t_4 = { let mut __t = t_0; let __v = t_3; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_5 = k_ui_demo_rc_e68d1485_u((0u32 as i32), (0u32 as i32), a1, (34u32 as i32));
t_6 = k_ui_demo_menus_b183e2f6();
t_7 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C9(t_5, t_6)) };
t_8 = { let mut __t = t_4; let __v = t_7; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_9 = k_ui_demo_rc_e68d1485_u((16u32 as i32), (44u32 as i32), (420u32 as i32), (36u32 as i32));
t_10 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_11 = k_ui_demo_col_f526d72f_u(240u8, 244u8, 250u8, 255u8);
t_12 = Tstd_ui_Text { f_0: Arc::<str>::from("Noema UI demo"), f_1: f64::from_bits(4627448617123184640u64), f_2: t_10, f_3: t_11 };
t_13 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
t_14 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C1) };
t_15 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_9, t_12, t_13, t_14)) };
t_16 = { let mut __t = t_8; let __v = t_15; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_17 = k_ui_demo_rc_e68d1485_u((16u32 as i32), (84u32 as i32), (640u32 as i32), (24u32 as i32));
t_18 = a0.f_0.clone();
t_19 = k_ui_demo_num_text_a6c99f3d(t_18);
t_20 = k_ui_demo_cat_67cf33ca_u(Arc::<str>::from("Clicks "), t_19);
t_21 = k_ui_demo_cat_67cf33ca_u(t_20, Arc::<str>::from(", menu picks "));
t_22 = a0.f_3.clone();
t_23 = k_ui_demo_num_text_a6c99f3d(t_22);
t_24 = __nm_bofs(((a1) as i128));
t_25 = k_ui_demo_num_text_a6c99f3d(t_24);
t_26 = __nm_bofs(((a2) as i128));
t_27 = k_ui_demo_num_text_a6c99f3d(t_26);
t_28 = k_ui_demo_cat_67cf33ca_u(Arc::<str>::from(" x "), t_27);
t_29 = k_ui_demo_cat_67cf33ca_u(t_25, t_28);
t_30 = k_ui_demo_cat_67cf33ca_u(Arc::<str>::from(", window "), t_29);
t_31 = k_ui_demo_cat_67cf33ca_u(t_23, t_30);
t_32 = k_ui_demo_cat_67cf33ca_u(t_21, t_31);
t_33 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C1) };
t_34 = k_ui_demo_col_f526d72f_u(170u8, 180u8, 196u8, 255u8);
t_35 = Tstd_ui_Text { f_0: t_32, f_1: f64::from_bits(4624070917402656768u64), f_2: t_33, f_3: t_34 };
t_36 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
t_37 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C1) };
t_38 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_17, t_35, t_36, t_37)) };
t_39 = { let mut __t = t_16; let __v = t_38; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_40 = k_std_ui_name_4afe3c10(Arc::<str>::from("count"));
t_41 = k_ui_demo_at_54894e62_u(t_40, 1u32);
t_42 = k_ui_demo_rc_e68d1485_u((16u32 as i32), (120u32 as i32), (150u32 as i32), (34u32 as i32));
t_43 = k_ui_demo_label_mk_47dd91ec(Arc::<str>::from("Count clicks"));
t_44 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_45 = k_ui_demo_col_f526d72f_u(240u8, 244u8, 250u8, 255u8);
t_46 = Tstd_ui_Text { f_0: Arc::<str>::from("Click me"), f_1: f64::from_bits(4624633867356078080u64), f_2: t_44, f_3: t_45 };
t_47 = Big::S(0i64);
t_48 = a0.f_0.clone();
t_49 = __nm_blt(t_47, t_48);
t_50 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C4(t_41, t_42, t_43, t_46, 1u8, t_49, Arc::<str>::from(""), Arc::<str>::from(""))) };
t_51 = { let mut __t = t_39; let __v = t_50; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_52 = k_std_ui_name_4afe3c10(Arc::<str>::from("disabled"));
t_53 = k_ui_demo_at_54894e62_u(t_52, 2u32);
t_54 = k_ui_demo_rc_e68d1485_u((176u32 as i32), (120u32 as i32), (150u32 as i32), (34u32 as i32));
t_55 = k_ui_demo_label_mk_47dd91ec(Arc::<str>::from("Disabled button"));
t_56 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_57 = k_ui_demo_col_f526d72f_u(240u8, 244u8, 250u8, 255u8);
t_58 = Tstd_ui_Text { f_0: Arc::<str>::from("Disabled"), f_1: f64::from_bits(4624633867356078080u64), f_2: t_56, f_3: t_57 };
t_59 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C4(t_53, t_54, t_55, t_58, 0u8, 0u8, Arc::<str>::from(""), Arc::<str>::from(""))) };
t_60 = { let mut __t = t_51; let __v = t_59; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_61 = k_std_ui_name_4afe3c10(Arc::<str>::from("name"));
t_62 = k_ui_demo_at_54894e62_u(t_61, 3u32);
t_63 = k_ui_demo_rc_e68d1485_u((16u32 as i32), (170u32 as i32), (310u32 as i32), (30u32 as i32));
t_64 = k_ui_demo_label_mk_47dd91ec(Arc::<str>::from("Name"));
t_65 = a0.f_2.clone();
t_66 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C5(t_62, t_63, t_64, t_65, Arc::<str>::from(""), Arc::<str>::from(""))) };
t_67 = { let mut __t = t_60; let __v = t_66; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_68 = k_std_ui_name_4afe3c10(Arc::<str>::from("amount"));
t_69 = k_ui_demo_at_54894e62_u(t_68, 4u32);
t_70 = k_ui_demo_rc_e68d1485_u((16u32 as i32), (210u32 as i32), (150u32 as i32), (30u32 as i32));
t_71 = k_ui_demo_label_mk_47dd91ec(Arc::<str>::from("Amount"));
t_72 = a0.f_1.clone();
t_73 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C6(t_69, t_70, t_71, t_72, (0u64 as i64), (100u64 as i64), Arc::<str>::from(""), Arc::<str>::from(""))) };
t_74 = { let mut __t = t_67; let __v = t_73; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_75 = k_std_ui_name_4afe3c10(Arc::<str>::from("pixels"));
t_76 = k_ui_demo_at_54894e62_u(t_75, 5u32);
t_77 = k_ui_demo_rc_e68d1485_u((360u32 as i32), (120u32 as i32), (128u32 as i32), (128u32 as i32));
t_78 = k_ui_demo_label_mk_47dd91ec(Arc::<str>::from("Pixels"));
t_79 = Arc::new(Vec::<u32>::new());
t_80 = a0.f_4.clone();
t_81 = k_ui_demo_pixel_3ddec324_u(t_80, 4280827080u32);
t_82 = { let mut __t = t_79; let __v = t_81; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_83 = a0.f_4.clone();
t_84 = k_ui_demo_pixel_3ddec324_u(t_83, 4280837290u32);
t_85 = { let mut __t = t_82; let __v = t_84; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_86 = a0.f_4.clone();
t_87 = k_ui_demo_pixel_3ddec324_u(t_86, 4280847500u32);
t_88 = { let mut __t = t_85; let __v = t_87; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_89 = a0.f_4.clone();
t_90 = k_ui_demo_pixel_3ddec324_u(t_89, 4280857710u32);
t_91 = { let mut __t = t_88; let __v = t_90; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_92 = a0.f_4.clone();
t_93 = k_ui_demo_pixel_3ddec324_u(t_92, 4284103880u32);
t_94 = { let mut __t = t_91; let __v = t_93; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_95 = a0.f_4.clone();
t_96 = k_ui_demo_pixel_3ddec324_u(t_95, 4284114090u32);
t_97 = { let mut __t = t_94; let __v = t_96; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_98 = a0.f_4.clone();
t_99 = k_ui_demo_pixel_3ddec324_u(t_98, 4284124300u32);
t_100 = { let mut __t = t_97; let __v = t_99; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_101 = a0.f_4.clone();
t_102 = k_ui_demo_pixel_3ddec324_u(t_101, 4284134510u32);
t_103 = { let mut __t = t_100; let __v = t_102; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_104 = a0.f_4.clone();
t_105 = k_ui_demo_pixel_3ddec324_u(t_104, 4287380680u32);
t_106 = { let mut __t = t_103; let __v = t_105; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_107 = a0.f_4.clone();
t_108 = k_ui_demo_pixel_3ddec324_u(t_107, 4287390890u32);
t_109 = { let mut __t = t_106; let __v = t_108; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_110 = a0.f_4.clone();
t_111 = k_ui_demo_pixel_3ddec324_u(t_110, 4287401100u32);
t_112 = { let mut __t = t_109; let __v = t_111; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_113 = a0.f_4.clone();
t_114 = k_ui_demo_pixel_3ddec324_u(t_113, 4287411310u32);
t_115 = { let mut __t = t_112; let __v = t_114; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_116 = a0.f_4.clone();
t_117 = k_ui_demo_pixel_3ddec324_u(t_116, 4290657480u32);
t_118 = { let mut __t = t_115; let __v = t_117; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_119 = a0.f_4.clone();
t_120 = k_ui_demo_pixel_3ddec324_u(t_119, 4290667690u32);
t_121 = { let mut __t = t_118; let __v = t_120; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_122 = a0.f_4.clone();
t_123 = k_ui_demo_pixel_3ddec324_u(t_122, 4290677900u32);
t_124 = { let mut __t = t_121; let __v = t_123; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_125 = a0.f_4.clone();
t_126 = k_ui_demo_pixel_3ddec324_u(t_125, 4290688110u32);
t_127 = { let mut __t = t_124; let __v = t_126; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_128 = k_ui_demo_rc_e68d1485_u((0u32 as i32), (0u32 as i32), (4u32 as i32), (4u32 as i32));
t_129 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C7(t_76, t_77, t_78, 4u32, 4u32, t_127, 0u64, t_128, Arc::<str>::from(""), Arc::<str>::from(""))) };
t_130 = { let mut __t = t_74; let __v = t_129; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_131 = k_ui_demo_rc_e68d1485_u((356u32 as i32), (116u32 as i32), (136u32 as i32), (136u32 as i32));
t_132 = k_ui_demo_col_f526d72f_u(110u8, 170u8, 255u8, 255u8);
t_133 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C1(t_131, f64::from_bits(4611686018427387904u64), t_132)) };
t_134 = { let mut __t = t_130; let __v = t_133; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_135 = k_ui_demo_col_f526d72f_u(70u8, 78u8, 92u8, 255u8);
t_136 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C2((16u32 as i32), (270u32 as i32), (492u32 as i32), (270u32 as i32), f64::from_bits(4611686018427387904u64), t_135)) };
t_137 = { let mut __t = t_134; let __v = t_136; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_138 = k_ui_demo_rc_e68d1485_u((16u32 as i32), (284u32 as i32), (200u32 as i32), (44u32 as i32));
t_139 = Arc::new(Vec::<Tstd_ui_Node>::new());
t_140 = k_ui_demo_rc_e68d1485_u((16u32 as i32), (284u32 as i32), (200u32 as i32), (44u32 as i32));
t_141 = k_ui_demo_col_f526d72f_u(48u8, 56u8, 70u8, 255u8);
t_142 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(t_140, t_141)) };
t_143 = { let mut __t = t_139; let __v = t_142; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_144 = k_ui_demo_rc_e68d1485_u((24u32 as i32), (284u32 as i32), (600u32 as i32), (44u32 as i32));
t_145 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_146 = k_ui_demo_col_f526d72f_u(255u8, 220u8, 140u8, 255u8);
t_147 = Tstd_ui_Text { f_0: Arc::<str>::from("This text is wider than its clip rectangle and is cut at the edge"), f_1: f64::from_bits(4624633867356078080u64), f_2: t_145, f_3: t_146 };
t_148 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
t_149 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C1) };
t_150 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_144, t_147, t_148, t_149)) };
t_151 = { let mut __t = t_143; let __v = t_150; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_152 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C8(t_138, t_151)) };
t_153 = { let mut __t = t_137; let __v = t_152; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_154 = k_ui_demo_rc_e68d1485_u((240u32 as i32), (284u32 as i32), (252u32 as i32), (44u32 as i32));
t_155 = k_ui_demo_col_f526d72f_u(140u8, 148u8, 162u8, 255u8);
t_156 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C1(t_154, f64::from_bits(4607182418800017408u64), t_155)) };
t_157 = { let mut __t = t_153; let __v = t_156; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_158 = k_ui_demo_rc_e68d1485_u((240u32 as i32), (284u32 as i32), (252u32 as i32), (44u32 as i32));
t_159 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_160 = k_ui_demo_col_f526d72f_u(200u8, 255u8, 200u8, 255u8);
t_161 = Tstd_ui_Text { f_0: Arc::<str>::from("Centered text"), f_1: f64::from_bits(4624633867356078080u64), f_2: t_159, f_3: t_160 };
t_162 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C1) };
t_163 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C1) };
t_164 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_158, t_161, t_162, t_163)) };
t_165 = { let mut __t = t_157; let __v = t_164; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_166 = k_ui_demo_rc_e68d1485_u((16u32 as i32), (340u32 as i32), (476u32 as i32), (24u32 as i32));
t_167 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_168 = k_ui_demo_col_f526d72f_u(140u8, 148u8, 162u8, 255u8);
t_169 = Tstd_ui_Text { f_0: Arc::<str>::from("Right aligned caption"), f_1: f64::from_bits(4622945017495814144u64), f_2: t_167, f_3: t_168 };
t_170 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C2) };
t_171 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
t_172 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_166, t_169, t_170, t_171)) };
t_173 = { let mut __t = t_165; let __v = t_172; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_174 = (a2).wrapping_sub((26u32 as i32));
t_175 = k_ui_demo_rc_e68d1485_u((0u32 as i32), t_174, a1, (26u32 as i32));
t_176 = k_ui_demo_col_f526d72f_u(38u8, 43u8, 54u8, 255u8);
t_177 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(t_175, t_176)) };
t_178 = { let mut __t = t_173; let __v = t_177; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_179 = (a2).wrapping_sub((26u32 as i32));
t_180 = k_ui_demo_rc_e68d1485_u((10u32 as i32), t_179, a1, (26u32 as i32));
t_181 = a0.f_2.clone();
t_182 = k_ui_demo_cat_67cf33ca_u(Arc::<str>::from("Name: "), t_181);
t_183 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_184 = k_ui_demo_col_f526d72f_u(170u8, 180u8, 196u8, 255u8);
t_185 = Tstd_ui_Text { f_0: t_182, f_1: f64::from_bits(4622945017495814144u64), f_2: t_183, f_3: t_184 };
t_186 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
t_187 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C1) };
t_188 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_180, t_185, t_186, t_187)) };
t_189 = { let mut __t = t_178; let __v = t_188; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_190 = k_ui_demo_rc_e68d1485_u((500u32 as i32), (120u32 as i32), (16u32 as i32), (16u32 as i32));
t_191 = k_ui_demo_mask_88ac862e();
t_192 = k_ui_demo_col_f526d72f_u(255u8, 200u8, 90u8, 255u8);
t_193 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C10(t_190, t_191, t_192)) };
t_194 = { let mut __t = t_189; let __v = t_193; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_195 = k_std_ui_name_4afe3c10(Arc::<str>::from("icon"));
t_196 = k_ui_demo_at_54894e62_u(t_195, 9u32);
t_197 = k_ui_demo_rc_e68d1485_u((500u32 as i32), (150u32 as i32), (24u32 as i32), (24u32 as i32));
t_198 = k_ui_demo_label_mk_47dd91ec(Arc::<str>::from("Icon button"));
t_199 = k_ui_demo_mask_88ac862e();
t_200 = Big::S(1i64);
t_201 = a0.f_0.clone();
t_202 = __nm_blt(t_200, t_201);
t_203 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C11(t_196, t_197, t_198, t_199, 1u8, t_202, Arc::<str>::from(""), Arc::<str>::from(""))) };
x_204 = { let mut __t = t_194; let __v = t_203; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_205 = k_std_ui_name_4afe3c10(Arc::<str>::from("open-url"));
t_206 = k_ui_demo_at_54894e62_u(t_205, 6u32);
t_208 = __nm_lazy3(466439831637265791u64, t_206, (16u32 as i32), Arc::<str>::from("Open URL"), { (Arc::new(move |_a0: Tstd_ui_At, _a1: i32, _a2: Arc<str>| -> Tstd_ui_Node { k_ui_demo_btn_f9d8f3ec_u(_a0, _a1, _a2) }) as Arc<dyn Fn(Tstd_ui_At, i32, Arc<str>) -> Tstd_ui_Node>) });
t_209 = { let mut __t = x_204; let __v = t_208; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_210 = k_std_ui_name_4afe3c10(Arc::<str>::from("pick-file"));
t_211 = k_ui_demo_at_54894e62_u(t_210, 7u32);
t_212 = k_ui_demo_btn_f9d8f3ec_u(t_211, (176u32 as i32), Arc::<str>::from("Pick file"));
t_213 = { let mut __t = t_209; let __v = t_212; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_214 = k_std_ui_name_4afe3c10(Arc::<str>::from("write-file"));
t_215 = k_ui_demo_at_54894e62_u(t_214, 8u32);
t_216 = k_ui_demo_btn_f9d8f3ec_u(t_215, (336u32 as i32), Arc::<str>::from("Write file"));
x_217 = { let mut __t = t_213; let __v = t_216; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_218 = k_ui_demo_style_daaa816d();
t_219 = k_ui_demo_col_f526d72f_u(26u8, 29u8, 36u8, 255u8);
t_220 = Arc::new(Vec::<Tstd_app_Binding>::new());
return Tstd_ui_Frame { f_0: t_218, f_1: t_219, f_2: x_217, f_3: Arc::<str>::from("Noema UI demo"), f_4: t_220 };
}

