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
pub fn __nm_zero() -> Self { Tui_demo_Out { f_0: Tui_demo_State { f_0: Big::default(), f_1: 0i64, f_2: Arc::new(String::new()), f_3: Big::default(), f_4: Big::default() }, f_1: Arc::new(Vec::new()) } }
}

impl NmSame for Tui_demo_Out { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if b.n == 0 { return false } b.n -= 1; true && self.f_0.same(&o.f_0, b) && self.f_1.same(&o.f_1, b) } }

#[derive(Clone)]
pub struct Tui_demo_State {
pub f_0: Big,
pub f_1: i64,
pub f_2: Arc<String>,
pub f_3: Big,
pub f_4: Big,
}

impl Tui_demo_State {
#[inline(never)]
pub fn __nm_zero() -> Self { Tui_demo_State { f_0: Big::default(), f_1: 0i64, f_2: Arc::new(String::new()), f_3: Big::default(), f_4: Big::default() } }
}

impl NmSame for Tui_demo_State { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if b.n == 0 { return false } b.n -= 1; true && self.f_0.same(&o.f_0, b) && self.f_1.same(&o.f_1, b) && self.f_2.same(&o.f_2, b) && self.f_3.same(&o.f_3, b) && self.f_4.same(&o.f_4, b) } }

pub fn k_ui_demo_at_54894e62_u(mut a0: Tstd_ui_Name, mut a1: u32) -> Tstd_ui_At {
let mut t_0: Tstd_ui_Key;
let mut t_1: Tstd_ui_Role;
t_0 = __nm_cd9d9d1905ee815bb();
t_1 = __nm_c2b99c9a6c24fc188();
return Tstd_ui_At { f_0: a0, f_1: t_0, f_2: t_1, f_3: a1 };
}

pub fn k_ui_demo_btn_f9d8f3ec_u(mut a0: Tstd_ui_At, mut a1: i32, mut a2: Arc<String>) -> Tstd_ui_Node {
let mut t_0: Tstd_ui_Rect;
let mut t_1: Tstd_ui_Label;
let mut t_2: Tstd_ui_Font;
let mut t_3: Tstd_ui_Color;
let mut t_4: Tstd_ui_Text;
t_0 = k_ui_demo_rc_e68d1485_u(a1, (372u32 as i32), (150u32 as i32), (34u32 as i32));
t_1 = k_ui_demo_label_mk_47dd91ec(a2.clone());
t_2 = __nm_cc75374be2a7eced7();
t_3 = k_ui_demo_col_f526d72f_u(240u8, 244u8, 250u8, 255u8);
t_4 = Tstd_ui_Text { f_0: a2, f_1: f64::from_bits(4624633867356078080u64), f_2: t_2, f_3: t_3 };
return Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C4(a0, t_0, t_1, t_4, 1u8, 0u8, __nm_t3776096e9733584b(), __nm_t3776096e9733584b())) };
}

pub fn k_ui_demo_cat_67cf33ca_u(mut a0: Arc<String>, mut a1: Arc<String>) -> Arc<String> {
return __nm_cat(a0, &*{a1});
}

pub fn k_ui_demo_col_f526d72f_u(mut a0: u8, mut a1: u8, mut a2: u8, mut a3: u8) -> Tstd_ui_Color {
return Tstd_ui_Color { f_0: a0, f_1: a1, f_2: a2, f_3: a3 };
}

fn k_ui_demo_controls_9217cce0__nm_init() -> Tstd_ui_Controls {
let mut t_0: Tstd_ui_Color;
let mut t_1: Tstd_ui_Color;
let mut t_2: Tstd_ui_Color;
let mut t_3: Tstd_ui_Color;
let mut t_4: Tstd_ui_Color;
let mut t_5: Tstd_ui_Color;
let mut t_6: Tstd_ui_Color;
let mut t_7: Tstd_ui_Color;
let mut t_8: Tstd_ui_Color;
let mut t_9: Tstd_ui_Color;
let mut t_10: Tstd_ui_Color;
let mut t_11: Tstd_ui_Color;
let mut t_12: Tstd_ui_Color;
let mut t_13: Tstd_ui_Color;
let mut t_14: Tstd_ui_Mask;
let mut t_15: Tstd_ui_Mask;
let mut t_16: Tstd_ui_Mask;
let mut t_17: Tstd_ui_Mask;
let mut t_18: Tstd_ui_Marks;
let mut t_19: Tstd_ui_Color;
let mut t_20: Tstd_ui_Color;
let mut t_21: Tstd_ui_Color;
let mut t_22: Tstd_ui_Color;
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

pub fn k_ui_demo_controls_9217cce0() -> Tstd_ui_Controls { __NM_KS.with(|k| __nm_kget(&k.k_ui_demo_controls_9217cce0, k_ui_demo_controls_9217cce0__nm_init)) }

fn k_ui_demo_icons_3046e272__nm_init() -> Tstd_ui_IconPalette {
let mut t_0: Arc<Vec<Tstd_ui_Color>>;
let mut t_1: Tstd_ui_Color;
let mut t_2: Arc<Vec<Tstd_ui_Color>>;
let mut t_3: Tstd_ui_Color;
let mut t_4: Arc<Vec<Tstd_ui_Color>>;
let mut t_5: Tstd_ui_Color;
let mut t_6: Arc<Vec<Tstd_ui_Color>>;
let mut t_7: Arc<Vec<Tstd_ui_Color>>;
let mut t_8: Tstd_ui_Color;
let mut t_9: Arc<Vec<Tstd_ui_Color>>;
let mut t_10: Tstd_ui_Color;
let mut t_11: Arc<Vec<Tstd_ui_Color>>;
let mut t_12: Tstd_ui_Color;
let mut t_13: Arc<Vec<Tstd_ui_Color>>;
let mut t_14: Arc<Vec<Tstd_ui_Color>>;
let mut t_15: Tstd_ui_Color;
let mut t_16: Arc<Vec<Tstd_ui_Color>>;
let mut t_17: Tstd_ui_Color;
let mut t_18: Arc<Vec<Tstd_ui_Color>>;
let mut t_19: Tstd_ui_Color;
let mut t_20: Arc<Vec<Tstd_ui_Color>>;
let mut t_21: Arc<Vec<Tstd_ui_Color>>;
let mut t_22: Tstd_ui_Color;
let mut t_23: Arc<Vec<Tstd_ui_Color>>;
let mut t_24: Tstd_ui_Color;
let mut t_25: Arc<Vec<Tstd_ui_Color>>;
let mut t_26: Tstd_ui_Color;
let mut t_27: Arc<Vec<Tstd_ui_Color>>;
t_0 = k_ui_demo_icons_3046e272_ka0deddeb();
t_1 = k_ui_demo_col_f526d72f_u(20u8, 22u8, 28u8, 255u8);
t_2 = { let mut __t = t_0; let __v = t_1; __nm_push("ui.demo.icons", &mut __t, __v); __t };
t_3 = k_ui_demo_col_f526d72f_u(150u8, 150u8, 160u8, 255u8);
t_4 = { let mut __t = t_2; let __v = t_3; __nm_push("ui.demo.icons", &mut __t, __v); __t };
t_5 = k_ui_demo_col_f526d72f_u(120u8, 170u8, 255u8, 255u8);
t_6 = { let mut __t = t_4; let __v = t_5; __nm_push("ui.demo.icons", &mut __t, __v); __t };
t_7 = k_ui_demo_icons_3046e272_ka0deddeb();
t_8 = k_ui_demo_col_f526d72f_u(20u8, 22u8, 28u8, 255u8);
t_9 = { let mut __t = t_7; let __v = t_8; __nm_push("ui.demo.icons", &mut __t, __v); __t };
t_10 = k_ui_demo_col_f526d72f_u(190u8, 190u8, 200u8, 255u8);
t_11 = { let mut __t = t_9; let __v = t_10; __nm_push("ui.demo.icons", &mut __t, __v); __t };
t_12 = k_ui_demo_col_f526d72f_u(160u8, 200u8, 255u8, 255u8);
t_13 = { let mut __t = t_11; let __v = t_12; __nm_push("ui.demo.icons", &mut __t, __v); __t };
t_14 = k_ui_demo_icons_3046e272_ka0deddeb();
t_15 = k_ui_demo_col_f526d72f_u(10u8, 11u8, 14u8, 255u8);
t_16 = { let mut __t = t_14; let __v = t_15; __nm_push("ui.demo.icons", &mut __t, __v); __t };
t_17 = k_ui_demo_col_f526d72f_u(110u8, 110u8, 120u8, 255u8);
t_18 = { let mut __t = t_16; let __v = t_17; __nm_push("ui.demo.icons", &mut __t, __v); __t };
t_19 = k_ui_demo_col_f526d72f_u(90u8, 140u8, 230u8, 255u8);
t_20 = { let mut __t = t_18; let __v = t_19; __nm_push("ui.demo.icons", &mut __t, __v); __t };
t_21 = k_ui_demo_icons_3046e272_ka0deddeb();
t_22 = k_ui_demo_col_f526d72f_u(60u8, 62u8, 70u8, 255u8);
t_23 = { let mut __t = t_21; let __v = t_22; __nm_push("ui.demo.icons", &mut __t, __v); __t };
t_24 = k_ui_demo_col_f526d72f_u(80u8, 82u8, 90u8, 255u8);
t_25 = { let mut __t = t_23; let __v = t_24; __nm_push("ui.demo.icons", &mut __t, __v); __t };
t_26 = k_ui_demo_col_f526d72f_u(70u8, 74u8, 84u8, 255u8);
t_27 = { let mut __t = t_25; let __v = t_26; __nm_push("ui.demo.icons", &mut __t, __v); __t };
return Tstd_ui_IconPalette { f_0: t_6, f_1: t_13, f_2: t_20, f_3: t_27 };
}

pub fn k_ui_demo_icons_3046e272() -> Tstd_ui_IconPalette { __NM_KS.with(|k| __nm_kget(&k.k_ui_demo_icons_3046e272, k_ui_demo_icons_3046e272__nm_init)) }

fn k_ui_demo_icons_3046e272_ka0deddeb__nm_init() -> Arc<Vec<Tstd_ui_Color>> {
return Arc::new(Vec::<Tstd_ui_Color>::new());
}

pub fn k_ui_demo_icons_3046e272_ka0deddeb() -> Arc<Vec<Tstd_ui_Color>> { __NM_KS.with(|k| __nm_kget(&k.k_ui_demo_icons_3046e272_ka0deddeb, k_ui_demo_icons_3046e272_ka0deddeb__nm_init)) }

fn k_ui_demo_init_fb104201__nm_init() -> Tui_demo_State {
return k_ui_demo_init_fb104201_k1239eb18();
}

pub fn k_ui_demo_init_fb104201() -> Tui_demo_State { __NM_KS.with(|k| __nm_kget(&k.k_ui_demo_init_fb104201, k_ui_demo_init_fb104201__nm_init)) }

fn k_ui_demo_init_fb104201_k1239eb18__nm_init() -> Tui_demo_State {
let mut t_0: Big;
let mut t_1: Big;
let mut t_2: Big;
t_0 = Big::S(0i64);
t_1 = Big::S(0i64);
t_2 = Big::S(0i64);
return Tui_demo_State { f_0: t_0, f_1: (7u64 as i64), f_2: __nm_tee1c853fcc48d412(), f_3: t_1, f_4: t_2 };
}

pub fn k_ui_demo_init_fb104201_k1239eb18() -> Tui_demo_State { __NM_KS.with(|k| __nm_kget(&k.k_ui_demo_init_fb104201_k1239eb18, k_ui_demo_init_fb104201_k1239eb18__nm_init)) }

pub fn k_ui_demo_label_mk_47dd91ec(mut a0: Arc<String>) -> Tstd_ui_Label {
let mut t_0: Big;
let mut t_1: Big;
let mut t_2: u8;
let mut t_3: Big;
let mut t_4: Big;
let mut t_5: Big;
let mut t_6: Big;
let mut t_7: Big;
let mut t_8: u64;
let mut t_9: Arc<String>;
t_0 = Big::S(0i64);
t_1 = __nm_bofu(((__nm_sblen(&*{a0.clone()})) as u128));
if (((__nm_blt(t_0.clone(), Big::S(0i64))) | (__nm_ble(t_1, t_0.clone())))) != 0 {
__nm_fail("ui.demo.label.mk", &*{"str.byteAt: index out of range"});
} else {
}
t_2 = __nm_sbat(&*{a0.clone()}, ((__nm_btos(t_0)) as u64));
t_3 = Big::S(1i64);
t_4 = __nm_bofu(((__nm_sblen(&*{a0.clone()})) as u128));
t_5 = Big::S(1i64);
t_6 = __nm_bsub(t_4, t_5);
t_7 = __nm_bofu(((__nm_sblen(&*{a0.clone()})) as u128));
if (((__nm_blt(t_3.clone(), Big::S(0i64))) | (((__nm_blt(t_6.clone(), Big::S(0i64))) | (((__nm_blt(t_7.clone(), t_3.clone())) | (__nm_blt(__nm_bsub(t_7.clone(), t_3.clone()), t_6.clone())))))))) != 0 {
__nm_fail("ui.demo.label.mk", &*{"str.slice: range out of bounds"});
} else {
}
t_8 = (((__nm_btos(t_3.clone())) as u64)).wrapping_add(((__nm_btos(t_6.clone())) as u64));
if ((((((__nm_sbound(&*{a0.clone()}, ((__nm_btos(t_3.clone())) as u64))) == (0u8)) as u8)) | ((((__nm_sbound(&*{a0.clone()}, t_8)) == (0u8)) as u8)))) != 0 {
__nm_fail("ui.demo.label.mk", &*{"str.slice: not on character boundaries"});
} else {
}
t_9 = __nm_sslice(&*{a0}, ((__nm_btos(t_3)) as u64), ((__nm_btos(t_6)) as u64));
return Tstd_ui_Label { f_0: t_2, f_1: t_9 };
}

fn k_ui_demo_mask_88ac862e__nm_init() -> Tstd_ui_Mask {
return k_ui_demo_mask_88ac862e_kb6fedae5();
}

pub fn k_ui_demo_mask_88ac862e() -> Tstd_ui_Mask { __NM_KS.with(|k| __nm_kget(&k.k_ui_demo_mask_88ac862e, k_ui_demo_mask_88ac862e__nm_init)) }

fn k_ui_demo_mask_88ac862e_kb6fedae5__nm_init() -> Tstd_ui_Mask {
let mut t_0: Arc<Vec<u8>>;
let mut t_1: Arc<Vec<u8>>;
let mut t_2: Arc<Vec<u8>>;
let mut t_3: Arc<Vec<u8>>;
let mut t_4: Arc<Vec<u8>>;
let mut t_5: Arc<Vec<u8>>;
let mut t_6: Arc<Vec<u8>>;
let mut t_7: Arc<Vec<u8>>;
let mut t_8: Arc<Vec<u8>>;
let mut t_9: Arc<Vec<u8>>;
let mut t_10: Arc<Vec<u8>>;
let mut t_11: Arc<Vec<u8>>;
let mut t_12: Arc<Vec<u8>>;
let mut t_13: Arc<Vec<u8>>;
let mut t_14: Arc<Vec<u8>>;
let mut t_15: Arc<Vec<u8>>;
let mut t_16: Arc<Vec<u8>>;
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

pub fn k_ui_demo_mask_88ac862e_kb6fedae5() -> Tstd_ui_Mask { __NM_KS.with(|k| __nm_kget(&k.k_ui_demo_mask_88ac862e_kb6fedae5, k_ui_demo_mask_88ac862e_kb6fedae5__nm_init)) }

fn k_ui_demo_menus_b183e2f6__nm_init() -> Arc<Vec<Tstd_ui_Menu>> {
let mut t_0: Arc<Vec<Tstd_ui_Menu>>;
let mut t_1: Tstd_ui_Name;
let mut t_2: Tstd_ui_Label;
let mut t_3: Arc<Vec<Tstd_ui_MenuItem>>;
let mut t_4: Tstd_ui_Name;
let mut t_5: Tstd_ui_At;
let mut t_6: Tstd_ui_Label;
let mut t_7: Tstd_ui_MenuItem;
let mut t_8: Arc<Vec<Tstd_ui_MenuItem>>;
let mut t_9: Tstd_ui_Name;
let mut t_10: Tstd_ui_Label;
let mut t_11: Arc<Vec<Tstd_ui_MenuItem>>;
let mut t_12: Tstd_ui_Name;
let mut t_13: Tstd_ui_At;
let mut t_14: Tstd_ui_Label;
let mut t_15: Tstd_ui_MenuItem;
let mut t_16: Arc<Vec<Tstd_ui_MenuItem>>;
let mut t_17: Tstd_ui_Name;
let mut t_18: Tstd_ui_At;
let mut t_19: Tstd_ui_Label;
let mut t_20: Tstd_ui_MenuItem;
let mut t_21: Arc<Vec<Tstd_ui_MenuItem>>;
let mut t_22: Tstd_ui_MenuItem;
let mut t_23: Arc<Vec<Tstd_ui_MenuItem>>;
let mut t_24: Tstd_ui_MenuItem;
let mut t_25: Arc<Vec<Tstd_ui_MenuItem>>;
let mut t_26: Tstd_ui_Name;
let mut t_27: Tstd_ui_At;
let mut t_28: Tstd_ui_Label;
let mut t_29: Tstd_ui_MenuItem;
let mut t_30: Arc<Vec<Tstd_ui_MenuItem>>;
let mut t_31: Tstd_ui_Menu;
let mut t_32: Arc<Vec<Tstd_ui_Menu>>;
let mut t_33: Tstd_ui_Name;
let mut t_34: Tstd_ui_Label;
let mut t_35: Arc<Vec<Tstd_ui_MenuItem>>;
let mut t_36: Tstd_ui_Name;
let mut t_37: Tstd_ui_At;
let mut t_38: Tstd_ui_Label;
let mut t_39: Tstd_ui_MenuItem;
let mut t_40: Arc<Vec<Tstd_ui_MenuItem>>;
let mut t_41: Tstd_ui_Name;
let mut t_42: Tstd_ui_At;
let mut t_43: Tstd_ui_Label;
let mut t_44: Tstd_ui_MenuItem;
let mut t_45: Arc<Vec<Tstd_ui_MenuItem>>;
let mut t_46: Tstd_ui_Menu;
t_0 = k_ui_demo_menus_b183e2f6_k45dd86f4();
t_1 = k_std_ui_name_4afe3c10(__nm_t001af81b3a657f43());
t_2 = k_ui_demo_label_mk_47dd91ec(__nm_tb53111bab9468bfa());
t_3 = k_ui_demo_menus_b183e2f6_ke93c61c3();
t_4 = k_std_ui_name_4afe3c10(__nm_t991a18b1bd070677());
t_5 = k_ui_demo_at_54894e62_u(t_4, 10u32);
t_6 = k_ui_demo_label_mk_47dd91ec(__nm_t4a498fcf92ec0520());
t_7 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(t_5, t_6, __nm_tf7c48809faf6ef3e(), 1u8, 0u8, __nm_t3776096e9733584b(), __nm_t3776096e9733584b())) };
t_8 = { let mut __t = t_3; let __v = t_7; __nm_push("ui.demo.menus", &mut __t, __v); __t };
t_9 = k_std_ui_name_4afe3c10(__nm_t3e07fb17d6b700f9());
t_10 = k_ui_demo_label_mk_47dd91ec(__nm_t231b167c89f6c82d());
t_11 = k_ui_demo_menus_b183e2f6_ke93c61c3();
t_12 = k_std_ui_name_4afe3c10(__nm_tfa50e56aef1edacc());
t_13 = k_ui_demo_at_54894e62_u(t_12, 11u32);
t_14 = k_ui_demo_label_mk_47dd91ec(__nm_tff1e598e17955ab1());
t_15 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(t_13, t_14, __nm_t3776096e9733584b(), 1u8, 1u8, __nm_t3776096e9733584b(), __nm_t3776096e9733584b())) };
t_16 = { let mut __t = t_11; let __v = t_15; __nm_push("ui.demo.menus", &mut __t, __v); __t };
t_17 = k_std_ui_name_4afe3c10(__nm_tf08a4150a5920381());
t_18 = k_ui_demo_at_54894e62_u(t_17, 12u32);
t_19 = k_ui_demo_label_mk_47dd91ec(__nm_t3799a3ed7d8e2161());
t_20 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(t_18, t_19, __nm_t3776096e9733584b(), 0u8, 0u8, __nm_t3776096e9733584b(), __nm_t3776096e9733584b())) };
t_21 = { let mut __t = t_16; let __v = t_20; __nm_push("ui.demo.menus", &mut __t, __v); __t };
t_22 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C2(t_9, t_10, t_21, __nm_t3776096e9733584b(), __nm_t3776096e9733584b())) };
t_23 = { let mut __t = t_8; let __v = t_22; __nm_push("ui.demo.menus", &mut __t, __v); __t };
t_24 = __nm_ca26d64c4ba35ab51();
t_25 = { let mut __t = t_23; let __v = t_24; __nm_push("ui.demo.menus", &mut __t, __v); __t };
t_26 = k_std_ui_name_4afe3c10(__nm_t1dc429e902aee824());
t_27 = k_ui_demo_at_54894e62_u(t_26, 13u32);
t_28 = k_ui_demo_label_mk_47dd91ec(__nm_tdbf8ec1d6cd223f1());
t_29 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(t_27, t_28, __nm_t84357ff24e337898(), 1u8, 0u8, __nm_t3776096e9733584b(), __nm_t3776096e9733584b())) };
t_30 = { let mut __t = t_25; let __v = t_29; __nm_push("ui.demo.menus", &mut __t, __v); __t };
t_31 = Tstd_ui_Menu { f_0: t_1, f_1: t_2, f_2: t_30, f_3: __nm_t3776096e9733584b(), f_4: __nm_t3776096e9733584b() };
t_32 = { let mut __t = t_0; let __v = t_31; __nm_push("ui.demo.menus", &mut __t, __v); __t };
t_33 = k_std_ui_name_4afe3c10(__nm_t95151d61bd33b1e6());
t_34 = k_ui_demo_label_mk_47dd91ec(__nm_t605df4f4b4cdcbc1());
t_35 = k_ui_demo_menus_b183e2f6_ke93c61c3();
t_36 = k_std_ui_name_4afe3c10(__nm_t3ad262e83c12540b());
t_37 = k_ui_demo_at_54894e62_u(t_36, 20u32);
t_38 = k_ui_demo_label_mk_47dd91ec(__nm_t95b33727b0504518());
t_39 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(t_37, t_38, __nm_t303d8b1d77262703(), 1u8, 0u8, __nm_t3776096e9733584b(), __nm_t3776096e9733584b())) };
t_40 = { let mut __t = t_35; let __v = t_39; __nm_push("ui.demo.menus", &mut __t, __v); __t };
t_41 = k_std_ui_name_4afe3c10(__nm_tdc538d65bce0ada3());
t_42 = k_ui_demo_at_54894e62_u(t_41, 21u32);
t_43 = k_ui_demo_label_mk_47dd91ec(__nm_t9ff51a0561b8dc0e());
t_44 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(t_42, t_43, __nm_t70c74e941181a734(), 1u8, 0u8, __nm_t3776096e9733584b(), __nm_t3776096e9733584b())) };
t_45 = { let mut __t = t_40; let __v = t_44; __nm_push("ui.demo.menus", &mut __t, __v); __t };
t_46 = Tstd_ui_Menu { f_0: t_33, f_1: t_34, f_2: t_45, f_3: __nm_t3776096e9733584b(), f_4: __nm_t3776096e9733584b() };
return { let mut __t = t_32; let __v = t_46; __nm_push("ui.demo.menus", &mut __t, __v); __t };
}

pub fn k_ui_demo_menus_b183e2f6() -> Arc<Vec<Tstd_ui_Menu>> { __NM_KS.with(|k| __nm_kget(&k.k_ui_demo_menus_b183e2f6, k_ui_demo_menus_b183e2f6__nm_init)) }

fn k_ui_demo_menus_b183e2f6_k45dd86f4__nm_init() -> Arc<Vec<Tstd_ui_Menu>> {
return Arc::new(Vec::<Tstd_ui_Menu>::new());
}

pub fn k_ui_demo_menus_b183e2f6_k45dd86f4() -> Arc<Vec<Tstd_ui_Menu>> { __NM_KS.with(|k| __nm_kget(&k.k_ui_demo_menus_b183e2f6_k45dd86f4, k_ui_demo_menus_b183e2f6_k45dd86f4__nm_init)) }

fn k_ui_demo_menus_b183e2f6_ke93c61c3__nm_init() -> Arc<Vec<Tstd_ui_MenuItem>> {
return Arc::new(Vec::<Tstd_ui_MenuItem>::new());
}

pub fn k_ui_demo_menus_b183e2f6_ke93c61c3() -> Arc<Vec<Tstd_ui_MenuItem>> { __NM_KS.with(|k| __nm_kget(&k.k_ui_demo_menus_b183e2f6_ke93c61c3, k_ui_demo_menus_b183e2f6_ke93c61c3__nm_init)) }

pub fn k_ui_demo_num_text_a6c99f3d(mut a0: Big) -> Arc<String> {
return __nm_bdec(a0);
}

pub fn k_ui_demo_out_of_8b8360b5(mut a0: Tui_demo_State) -> Tui_demo_Out {
let mut t_0: Arc<Vec<Tstd_app_Command>>;
t_0 = k_ui_demo_out_of_8b8360b5_kfe3c317e();
return Tui_demo_Out { f_0: a0, f_1: t_0 };
}

fn k_ui_demo_out_of_8b8360b5_kfe3c317e__nm_init() -> Arc<Vec<Tstd_app_Command>> {
return Arc::new(Vec::<Tstd_app_Command>::new());
}

pub fn k_ui_demo_out_of_8b8360b5_kfe3c317e() -> Arc<Vec<Tstd_app_Command>> { __NM_KS.with(|k| __nm_kget(&k.k_ui_demo_out_of_8b8360b5_kfe3c317e, k_ui_demo_out_of_8b8360b5_kfe3c317e__nm_init)) }

pub fn k_ui_demo_pixel_3ddec324_u(mut a0: Big, mut a1: u32) -> u32 {
let mut t_0: Big;
let mut t_1: Big;
let mut t_2: u32;
let mut t_3: u32;
t_0 = Big::S(8i64);
if (__nm_beq(t_0.clone(), Big::S(0i64))) != 0 {
__nm_fail("ui.demo.pixel", &*{"division by zero"});
} else {
}
t_1 = __nm_bemod(a0, t_0);
if (((__nm_blt(t_1.clone(), Big::S(0i64))) | (__nm_blt(Big::S(4294967295i64), t_1.clone())))) != 0 {
__nm_fail("ui.demo.pixel", &*{"u32 out of range"});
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
let mut r_99: Tui_demo_Out;
{ let __nm_s = a2;
match Arc::unwrap_or_clone(__nm_s.v) {
__nm_Tstd_app_Event::C0(__f0, __f1) => {
let mut v_0: u32;
let mut t_2: Big;
let mut t_3: Big;
let mut x_4: Tui_demo_State;
let mut t_5: u8;
let mut r_15: Tui_demo_Out;
v_0 = __f0;
t_2 = Big::S(1i64);
t_3 = __nm_badd(a0.f_0, t_2);
x_4 = Tui_demo_State { f_0: t_3, f_1: a0.f_1, f_2: a0.f_2.clone(), f_3: a0.f_3, f_4: a0.f_4 };
t_5 = (((v_0) == (6u32)) as u8);
if (t_5) != 0 {
let mut t_6: Arc<Vec<Tstd_app_Command>>;
t_6 = k_ui_demo_step_on_f934d93a_u_k22199f6b();
r_15 = Tui_demo_Out { f_0: x_4, f_1: t_6 };
} else {
let mut t_7: u8;
let mut r_14: Tui_demo_Out;
t_7 = (((v_0) == (7u32)) as u8);
if (t_7) != 0 {
let mut t_8: Arc<Vec<Tstd_app_Command>>;
t_8 = k_ui_demo_step_on_f934d93a_u_kac1efaec();
r_14 = Tui_demo_Out { f_0: x_4, f_1: t_8 };
} else {
let mut t_9: u8;
let mut r_13: Tui_demo_Out;
t_9 = (((v_0) == (8u32)) as u8);
if (t_9) != 0 {
let mut t_10: Arc<Vec<Tstd_app_Command>>;
let mut t_11: Tstd_app_Command;
let mut t_12: Arc<Vec<Tstd_app_Command>>;
t_10 = k_ui_demo_step_on_f934d93a_u_k7a3ad894();
t_11 = Tstd_app_Command { v: Arc::new(__nm_Tstd_app_Command::C10(2u64, __nm_t89e90bc60e50f122(), a0.f_2)) };
t_12 = { let mut __t = t_10; let __v = t_11; __nm_push("ui.demo.step.on", &mut __t, __v); __t };
r_13 = Tui_demo_Out { f_0: x_4, f_1: t_12 };
} else {
r_13 = k_ui_demo_out_of_8b8360b5(x_4);
}
r_14 = r_13;
}
r_15 = r_14;
}
r_99 = r_15;
}
__nm_Tstd_app_Event::C1(__f0, __f1) => {
let mut v_17: i64;
let mut t_18: Tui_demo_State;
v_17 = __f1;
t_18 = Tui_demo_State { f_0: a0.f_0, f_1: v_17, f_2: a0.f_2, f_3: a0.f_3, f_4: a0.f_4 };
r_99 = k_ui_demo_out_of_8b8360b5(t_18);
}
__nm_Tstd_app_Event::C2(__f0, __f1) => {
let mut v_20: Arc<String>;
let mut t_21: Tui_demo_State;
v_20 = __f1;
t_21 = Tui_demo_State { f_0: a0.f_0, f_1: a0.f_1, f_2: v_20, f_3: a0.f_3, f_4: a0.f_4 };
r_99 = k_ui_demo_out_of_8b8360b5(t_21);
}
__nm_Tstd_app_Event::C3(__f0) => {
let mut v_22: u32;
let mut t_23: Big;
let mut t_24: Big;
let mut x_25: Tui_demo_State;
let mut t_26: u8;
let mut r_31: Tui_demo_Out;
v_22 = __f0;
t_23 = Big::S(1i64);
t_24 = __nm_badd(a0.f_3, t_23);
x_25 = Tui_demo_State { f_0: a0.f_0, f_1: a0.f_1, f_2: a0.f_2, f_3: t_24, f_4: a0.f_4 };
t_26 = (((v_22) == (13u32)) as u8);
if (t_26) != 0 {
let mut t_27: Arc<Vec<Tstd_app_Command>>;
t_27 = k_ui_demo_step_on_f934d93a_u_kc1c2a7b4();
r_31 = Tui_demo_Out { f_0: x_25, f_1: t_27 };
} else {
let mut t_28: u8;
let mut r_30: Tui_demo_Out;
t_28 = (((v_22) == (10u32)) as u8);
if (t_28) != 0 {
let mut t_29: Arc<Vec<Tstd_app_Command>>;
t_29 = k_ui_demo_step_on_f934d93a_u_k0a0b10d8();
r_30 = Tui_demo_Out { f_0: x_25, f_1: t_29 };
} else {
r_30 = k_ui_demo_out_of_8b8360b5(x_25);
}
r_31 = r_30;
}
r_99 = r_31;
}
__nm_Tstd_app_Event::C4(__f0, __f1, __f2, __f3, __f4) => {
let mut v_35: u8;
let mut r_41: Tui_demo_Out;
v_35 = __f3;
if (v_35) != 0 {
let mut t_37: Big;
let mut t_38: Big;
let mut t_39: Tui_demo_State;
t_37 = Big::S(1i64);
t_38 = __nm_badd(a0.f_4, t_37);
t_39 = Tui_demo_State { f_0: a0.f_0, f_1: a0.f_1, f_2: a0.f_2, f_3: a0.f_3, f_4: t_38 };
r_41 = k_ui_demo_out_of_8b8360b5(t_39);
} else {
let mut t_40: Tui_demo_State;
t_40 = Tui_demo_State { f_0: a0.f_0, f_1: a0.f_1, f_2: a0.f_2, f_3: a0.f_3, f_4: a0.f_4 };
r_41 = k_ui_demo_out_of_8b8360b5(t_40);
}
r_99 = r_41;
}
__nm_Tstd_app_Event::C7(__f0, __f1) => {
let mut v_46: Arc<String>;
let mut t_47: Tui_demo_State;
let mut t_48: Arc<Vec<Tstd_app_Command>>;
let mut t_49: Tstd_app_Command;
let mut t_50: Arc<Vec<Tstd_app_Command>>;
v_46 = __f1;
t_47 = Tui_demo_State { f_0: a0.f_0, f_1: a0.f_1, f_2: a0.f_2.clone(), f_3: a0.f_3, f_4: a0.f_4 };
t_48 = k_ui_demo_step_on_f934d93a_u_k7a3ad894();
t_49 = Tstd_app_Command { v: Arc::new(__nm_Tstd_app_Command::C10(3u64, v_46, a0.f_2)) };
t_50 = { let mut __t = t_48; let __v = t_49; __nm_push("ui.demo.step.on", &mut __t, __v); __t };
r_99 = Tui_demo_Out { f_0: t_47, f_1: t_50 };
}
_ => {
let mut t_42: Tui_demo_State;
t_42 = Tui_demo_State { f_0: a0.f_0, f_1: a0.f_1, f_2: a0.f_2, f_3: a0.f_3, f_4: a0.f_4 };
r_99 = k_ui_demo_out_of_8b8360b5(t_42);
}
}
}
return r_99;
}

fn k_ui_demo_step_on_f934d93a_u_k0a0b10d8__nm_init() -> Arc<Vec<Tstd_app_Command>> {
let mut t_0: Arc<Vec<Tstd_app_Command>>;
let mut t_1: Tstd_app_Command;
t_0 = Arc::new(Vec::<Tstd_app_Command>::new());
t_1 = Tstd_app_Command { v: Arc::new(__nm_Tstd_app_Command::C2(__nm_tb6add65c9ccb9da5())) };
return { let mut __t = t_0; let __v = t_1; __nm_push("ui.demo.step.on", &mut __t, __v); __t };
}

pub fn k_ui_demo_step_on_f934d93a_u_k0a0b10d8() -> Arc<Vec<Tstd_app_Command>> { __NM_KS.with(|k| __nm_kget(&k.k_ui_demo_step_on_f934d93a_u_k0a0b10d8, k_ui_demo_step_on_f934d93a_u_k0a0b10d8__nm_init)) }

fn k_ui_demo_step_on_f934d93a_u_k22199f6b__nm_init() -> Arc<Vec<Tstd_app_Command>> {
let mut t_0: Arc<Vec<Tstd_app_Command>>;
let mut t_1: Tstd_app_Command;
t_0 = Arc::new(Vec::<Tstd_app_Command>::new());
t_1 = Tstd_app_Command { v: Arc::new(__nm_Tstd_app_Command::C8(__nm_t41b871931c367356())) };
return { let mut __t = t_0; let __v = t_1; __nm_push("ui.demo.step.on", &mut __t, __v); __t };
}

pub fn k_ui_demo_step_on_f934d93a_u_k22199f6b() -> Arc<Vec<Tstd_app_Command>> { __NM_KS.with(|k| __nm_kget(&k.k_ui_demo_step_on_f934d93a_u_k22199f6b, k_ui_demo_step_on_f934d93a_u_k22199f6b__nm_init)) }

fn k_ui_demo_step_on_f934d93a_u_k7a3ad894__nm_init() -> Arc<Vec<Tstd_app_Command>> {
return Arc::new(Vec::<Tstd_app_Command>::new());
}

pub fn k_ui_demo_step_on_f934d93a_u_k7a3ad894() -> Arc<Vec<Tstd_app_Command>> { __NM_KS.with(|k| __nm_kget(&k.k_ui_demo_step_on_f934d93a_u_k7a3ad894, k_ui_demo_step_on_f934d93a_u_k7a3ad894__nm_init)) }

fn k_ui_demo_step_on_f934d93a_u_kac1efaec__nm_init() -> Arc<Vec<Tstd_app_Command>> {
let mut t_0: Arc<Vec<Tstd_app_Command>>;
let mut t_1: Tstd_app_Command;
t_0 = Arc::new(Vec::<Tstd_app_Command>::new());
t_1 = Tstd_app_Command { v: Arc::new(__nm_Tstd_app_Command::C9(1u64, __nm_t5c5486a2d2f27a33())) };
return { let mut __t = t_0; let __v = t_1; __nm_push("ui.demo.step.on", &mut __t, __v); __t };
}

pub fn k_ui_demo_step_on_f934d93a_u_kac1efaec() -> Arc<Vec<Tstd_app_Command>> { __NM_KS.with(|k| __nm_kget(&k.k_ui_demo_step_on_f934d93a_u_kac1efaec, k_ui_demo_step_on_f934d93a_u_kac1efaec__nm_init)) }

fn k_ui_demo_step_on_f934d93a_u_kc1c2a7b4__nm_init() -> Arc<Vec<Tstd_app_Command>> {
let mut t_0: Arc<Vec<Tstd_app_Command>>;
let mut t_1: Tstd_app_Command;
t_0 = Arc::new(Vec::<Tstd_app_Command>::new());
t_1 = __nm_c091e86e1dd6ecb1e();
return { let mut __t = t_0; let __v = t_1; __nm_push("ui.demo.step.on", &mut __t, __v); __t };
}

pub fn k_ui_demo_step_on_f934d93a_u_kc1c2a7b4() -> Arc<Vec<Tstd_app_Command>> { __NM_KS.with(|k| __nm_kget(&k.k_ui_demo_step_on_f934d93a_u_kc1c2a7b4, k_ui_demo_step_on_f934d93a_u_kc1c2a7b4__nm_init)) }

fn k_ui_demo_style_daaa816d__nm_init() -> Tstd_ui_Style {
let mut t_0: Tstd_ui_Color;
let mut t_1: Tstd_ui_Color;
let mut t_2: Tstd_ui_Color;
let mut t_3: Tstd_ui_Color;
let mut t_4: Tstd_ui_Color;
let mut t_5: Tstd_ui_Color;
let mut t_6: Tstd_ui_Color;
let mut t_7: Tstd_ui_Color;
let mut t_8: Tstd_ui_Color;
let mut t_9: Tstd_ui_Color;
let mut t_10: Tstd_ui_Color;
let mut t_11: Tstd_ui_Color;
let mut t_12: Arc<Vec<Tstd_ui_WidgetVisuals>>;
let mut t_13: Tstd_ui_Color;
let mut t_14: Tstd_ui_Color;
let mut t_15: Tstd_ui_Color;
let mut t_16: Tstd_ui_Color;
let mut t_17: Tstd_ui_WidgetVisuals;
let mut t_18: Arc<Vec<Tstd_ui_WidgetVisuals>>;
let mut t_19: Tstd_ui_Color;
let mut t_20: Tstd_ui_Color;
let mut t_21: Tstd_ui_Color;
let mut t_22: Tstd_ui_Color;
let mut t_23: Tstd_ui_WidgetVisuals;
let mut t_24: Arc<Vec<Tstd_ui_WidgetVisuals>>;
let mut t_25: Tstd_ui_Color;
let mut t_26: Tstd_ui_Color;
let mut t_27: Tstd_ui_Color;
let mut t_28: Tstd_ui_Color;
let mut t_29: Tstd_ui_WidgetVisuals;
let mut t_30: Arc<Vec<Tstd_ui_WidgetVisuals>>;
let mut t_31: Tstd_ui_Color;
let mut t_32: Tstd_ui_Color;
let mut t_33: Tstd_ui_Color;
let mut t_34: Tstd_ui_Color;
let mut t_35: Tstd_ui_WidgetVisuals;
let mut t_36: Arc<Vec<Tstd_ui_WidgetVisuals>>;
let mut t_37: Tstd_ui_Color;
let mut t_38: Tstd_ui_Color;
let mut t_39: Tstd_ui_Color;
let mut t_40: Tstd_ui_Color;
let mut t_41: Tstd_ui_WidgetVisuals;
let mut t_42: Arc<Vec<Tstd_ui_WidgetVisuals>>;
let mut t_43: Arc<Vec<Tstd_ui_TextStyle>>;
let mut t_44: Tstd_ui_Color;
let mut t_45: Tstd_ui_Color;
let mut t_46: Tstd_ui_Color;
let mut t_47: Tstd_ui_Pressed;
let mut t_48: Tstd_ui_IconPalette;
let mut t_49: Tstd_ui_Tooltips;
let mut t_50: Tstd_ui_Controls;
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
t_12 = k_ui_demo_style_daaa816d_k9552a8e1();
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
t_43 = k_ui_demo_style_daaa816d_kab9d8764();
t_44 = k_ui_demo_col_f526d72f_u(34u8, 38u8, 46u8, 255u8);
t_45 = k_ui_demo_col_f526d72f_u(18u8, 20u8, 26u8, 255u8);
t_46 = k_ui_demo_col_f526d72f_u(70u8, 78u8, 92u8, 255u8);
t_47 = Tstd_ui_Pressed { f_0: t_44, f_1: t_45, f_2: t_46, f_3: f64::from_bits(4607182418800017408u64), f_4: (1u32 as i32) };
t_48 = k_ui_demo_icons_3046e272();
t_49 = k_ui_demo_style_daaa816d_ke348c863();
t_50 = k_ui_demo_controls_9217cce0();
return Tstd_ui_Style { f_0: 1u8, f_1: t_0, f_2: t_1, f_3: f64::from_bits(4607182418800017408u64), f_4: t_2, f_5: t_3, f_6: t_4, f_7: t_5, f_8: t_6, f_9: t_7, f_10: t_8, f_11: t_9, f_12: t_10, f_13: f64::from_bits(4607182418800017408u64), f_14: t_11, f_15: t_42, f_16: f64::from_bits(4620693217682128896u64), f_17: f64::from_bits(4618441417868443648u64), f_18: f64::from_bits(4621819117588971520u64), f_19: f64::from_bits(4617315517961601024u64), f_20: f64::from_bits(4618441417868443648u64), f_21: f64::from_bits(4621819117588971520u64), f_22: f64::from_bits(4630826316843712512u64), f_23: f64::from_bits(4627448617123184640u64), f_24: f64::from_bits(4624070917402656768u64), f_25: f64::from_bits(4616189618054758400u64), f_26: f64::from_bits(4621819117588971520u64), f_27: t_43, f_28: f64::from_bits(4591870180066957722u64), f_29: t_47, f_30: t_48, f_31: t_49, f_32: t_50 };
}

pub fn k_ui_demo_style_daaa816d() -> Tstd_ui_Style { __NM_KS.with(|k| __nm_kget(&k.k_ui_demo_style_daaa816d, k_ui_demo_style_daaa816d__nm_init)) }

fn k_ui_demo_style_daaa816d_k9552a8e1__nm_init() -> Arc<Vec<Tstd_ui_WidgetVisuals>> {
return Arc::new(Vec::<Tstd_ui_WidgetVisuals>::new());
}

pub fn k_ui_demo_style_daaa816d_k9552a8e1() -> Arc<Vec<Tstd_ui_WidgetVisuals>> { __NM_KS.with(|k| __nm_kget(&k.k_ui_demo_style_daaa816d_k9552a8e1, k_ui_demo_style_daaa816d_k9552a8e1__nm_init)) }

fn k_ui_demo_style_daaa816d_kab9d8764__nm_init() -> Arc<Vec<Tstd_ui_TextStyle>> {
let mut t_0: Arc<Vec<Tstd_ui_TextStyle>>;
let mut t_1: Tstd_ui_Font;
let mut t_2: Tstd_ui_TextStyle;
let mut t_3: Arc<Vec<Tstd_ui_TextStyle>>;
let mut t_4: Tstd_ui_Font;
let mut t_5: Tstd_ui_TextStyle;
let mut t_6: Arc<Vec<Tstd_ui_TextStyle>>;
let mut t_7: Tstd_ui_Font;
let mut t_8: Tstd_ui_TextStyle;
let mut t_9: Arc<Vec<Tstd_ui_TextStyle>>;
let mut t_10: Tstd_ui_Font;
let mut t_11: Tstd_ui_TextStyle;
let mut t_12: Arc<Vec<Tstd_ui_TextStyle>>;
let mut t_13: Tstd_ui_Font;
let mut t_14: Tstd_ui_TextStyle;
let mut t_15: Arc<Vec<Tstd_ui_TextStyle>>;
let mut t_16: Tstd_ui_Font;
let mut t_17: Tstd_ui_TextStyle;
t_0 = Arc::new(Vec::<Tstd_ui_TextStyle>::new());
t_1 = __nm_cc75374be2a7eced7();
t_2 = Tstd_ui_TextStyle { f_0: __nm_t46b672a0dd12ea08(), f_1: f64::from_bits(4622382067542392832u64), f_2: t_1 };
t_3 = { let mut __t = t_0; let __v = t_2; __nm_push("ui.demo.style", &mut __t, __v); __t };
t_4 = __nm_cc75374be2a7eced7();
t_5 = Tstd_ui_TextStyle { f_0: __nm_tdeba40c1ea83b112(), f_1: f64::from_bits(4624633867356078080u64), f_2: t_4 };
t_6 = { let mut __t = t_3; let __v = t_5; __nm_push("ui.demo.style", &mut __t, __v); __t };
t_7 = __nm_c604963935a60f193();
t_8 = Tstd_ui_TextStyle { f_0: __nm_ta60b4412add220dd(), f_1: f64::from_bits(4624070917402656768u64), f_2: t_7 };
t_9 = { let mut __t = t_6; let __v = t_8; __nm_push("ui.demo.style", &mut __t, __v); __t };
t_10 = __nm_cc75374be2a7eced7();
t_11 = Tstd_ui_TextStyle { f_0: __nm_t2c02a2c4ef4261ad(), f_1: f64::from_bits(4624633867356078080u64), f_2: t_10 };
t_12 = { let mut __t = t_9; let __v = t_11; __nm_push("ui.demo.style", &mut __t, __v); __t };
t_13 = __nm_cc75374be2a7eced7();
t_14 = Tstd_ui_TextStyle { f_0: __nm_t4ba5035e4332d127(), f_1: f64::from_bits(4627448617123184640u64), f_2: t_13 };
t_15 = { let mut __t = t_12; let __v = t_14; __nm_push("ui.demo.style", &mut __t, __v); __t };
t_16 = __nm_cc75374be2a7eced7();
t_17 = Tstd_ui_TextStyle { f_0: __nm_t516cc3f623f2a3a2(), f_1: f64::from_bits(4622945017495814144u64), f_2: t_16 };
return { let mut __t = t_15; let __v = t_17; __nm_push("ui.demo.style", &mut __t, __v); __t };
}

pub fn k_ui_demo_style_daaa816d_kab9d8764() -> Arc<Vec<Tstd_ui_TextStyle>> { __NM_KS.with(|k| __nm_kget(&k.k_ui_demo_style_daaa816d_kab9d8764, k_ui_demo_style_daaa816d_kab9d8764__nm_init)) }

fn k_ui_demo_style_daaa816d_ke348c863__nm_init() -> Tstd_ui_Tooltips {
return Tstd_ui_Tooltips { f_0: 1u8, f_1: 500u32, f_2: 1u8, f_3: __nm_teeb600cab8924170(), f_4: 280u32, f_5: 420u32, f_6: 360u32 };
}

pub fn k_ui_demo_style_daaa816d_ke348c863() -> Tstd_ui_Tooltips { __NM_KS.with(|k| __nm_kget(&k.k_ui_demo_style_daaa816d_ke348c863, k_ui_demo_style_daaa816d_ke348c863__nm_init)) }

pub fn k_ui_demo_view_e51d142d(mut a0: Tui_demo_State) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Frame>> {
return { let __c0 = a0; (Arc::new(move |_a0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Frame> { k_ui_demo_view_e51d142d_l_0(__c0.clone(), _a0) }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Frame>>) };
}

fn k_ui_demo_view_e51d142d_k39ff6b39__nm_init() -> Arc<Vec<Tstd_ui_Node>> {
return Arc::new(Vec::<Tstd_ui_Node>::new());
}

pub fn k_ui_demo_view_e51d142d_k39ff6b39() -> Arc<Vec<Tstd_ui_Node>> { __NM_KS.with(|k| __nm_kget(&k.k_ui_demo_view_e51d142d_k39ff6b39, k_ui_demo_view_e51d142d_k39ff6b39__nm_init)) }

fn k_ui_demo_view_e51d142d_k6ad4f435__nm_init() -> Arc<Vec<u32>> {
return Arc::new(Vec::<u32>::new());
}

pub fn k_ui_demo_view_e51d142d_k6ad4f435() -> Arc<Vec<u32>> { __NM_KS.with(|k| __nm_kget(&k.k_ui_demo_view_e51d142d_k6ad4f435, k_ui_demo_view_e51d142d_k6ad4f435__nm_init)) }

fn k_ui_demo_view_e51d142d_ked45a962__nm_init() -> Arc<Vec<Tstd_app_Binding>> {
return Arc::new(Vec::<Tstd_app_Binding>::new());
}

pub fn k_ui_demo_view_e51d142d_ked45a962() -> Arc<Vec<Tstd_app_Binding>> { __NM_KS.with(|k| __nm_kget(&k.k_ui_demo_view_e51d142d_ked45a962, k_ui_demo_view_e51d142d_ked45a962__nm_init)) }

pub fn k_ui_demo_view_e51d142d_l_0(mut cp_202: Tui_demo_State, mut a0: i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Frame> {
return { let __c0 = cp_202; let __c1 = a0; (Arc::new(move |_a0: i32| -> Tstd_ui_Frame { k_ui_demo_view_e51d142d_l_1(__c0.clone(), __c1.clone(), _a0) }) as Arc<dyn Fn(i32) -> Tstd_ui_Frame>) };
}

pub fn k_ui_demo_view_e51d142d_l_1(mut cp_2: Tui_demo_State, mut cp_4: i32, mut a0: i32) -> Tstd_ui_Frame {
let mut t_3: Arc<Vec<Tstd_ui_Node>>;
let mut t_5: Tstd_ui_Rect;
let mut t_6: Tstd_ui_Color;
let mut t_7: Tstd_ui_Node;
let mut t_8: Arc<Vec<Tstd_ui_Node>>;
let mut t_9: Tstd_ui_Rect;
let mut t_10: Arc<Vec<Tstd_ui_Menu>>;
let mut t_11: Tstd_ui_Node;
let mut t_12: Arc<Vec<Tstd_ui_Node>>;
let mut t_13: Tstd_ui_Rect;
let mut t_14: Tstd_ui_Font;
let mut t_15: Tstd_ui_Color;
let mut t_16: Tstd_ui_Text;
let mut t_17: Tstd_ui_Align;
let mut t_18: Tstd_ui_Align;
let mut t_19: Tstd_ui_Node;
let mut t_20: Arc<Vec<Tstd_ui_Node>>;
let mut t_21: Tstd_ui_Rect;
let mut t_22: Arc<String>;
let mut t_23: Arc<String>;
let mut t_24: Arc<String>;
let mut t_25: Arc<String>;
let mut t_26: Big;
let mut t_27: Arc<String>;
let mut t_28: Big;
let mut t_29: Arc<String>;
let mut t_30: Arc<String>;
let mut t_31: Arc<String>;
let mut t_32: Arc<String>;
let mut t_33: Arc<String>;
let mut t_34: Arc<String>;
let mut t_35: Tstd_ui_Font;
let mut t_36: Tstd_ui_Color;
let mut t_37: Tstd_ui_Text;
let mut t_38: Tstd_ui_Align;
let mut t_39: Tstd_ui_Align;
let mut t_40: Tstd_ui_Node;
let mut t_41: Arc<Vec<Tstd_ui_Node>>;
let mut t_42: Tstd_ui_Name;
let mut t_43: Tstd_ui_At;
let mut t_44: Tstd_ui_Rect;
let mut t_45: Tstd_ui_Label;
let mut t_46: Tstd_ui_Font;
let mut t_47: Tstd_ui_Color;
let mut t_48: Tstd_ui_Text;
let mut t_49: Big;
let mut t_50: u8;
let mut t_51: Tstd_ui_Node;
let mut t_52: Arc<Vec<Tstd_ui_Node>>;
let mut t_53: Tstd_ui_Name;
let mut t_54: Tstd_ui_At;
let mut t_55: Tstd_ui_Rect;
let mut t_56: Tstd_ui_Label;
let mut t_57: Tstd_ui_Font;
let mut t_58: Tstd_ui_Color;
let mut t_59: Tstd_ui_Text;
let mut t_60: Tstd_ui_Node;
let mut t_61: Arc<Vec<Tstd_ui_Node>>;
let mut t_62: Tstd_ui_Name;
let mut t_63: Tstd_ui_At;
let mut t_64: Tstd_ui_Rect;
let mut t_65: Tstd_ui_Label;
let mut t_66: Tstd_ui_Node;
let mut t_67: Arc<Vec<Tstd_ui_Node>>;
let mut t_68: Tstd_ui_Name;
let mut t_69: Tstd_ui_At;
let mut t_70: Tstd_ui_Rect;
let mut t_71: Tstd_ui_Label;
let mut t_72: Tstd_ui_Node;
let mut t_73: Arc<Vec<Tstd_ui_Node>>;
let mut t_74: Tstd_ui_Name;
let mut t_75: Tstd_ui_At;
let mut t_76: Tstd_ui_Rect;
let mut t_77: Tstd_ui_Label;
let mut t_78: Arc<Vec<u32>>;
let mut t_79: u32;
let mut t_80: Arc<Vec<u32>>;
let mut t_81: u32;
let mut t_82: Arc<Vec<u32>>;
let mut t_83: u32;
let mut t_84: Arc<Vec<u32>>;
let mut t_85: u32;
let mut t_86: Arc<Vec<u32>>;
let mut t_87: u32;
let mut t_88: Arc<Vec<u32>>;
let mut t_89: u32;
let mut t_90: Arc<Vec<u32>>;
let mut t_91: u32;
let mut t_92: Arc<Vec<u32>>;
let mut t_93: u32;
let mut t_94: Arc<Vec<u32>>;
let mut t_95: u32;
let mut t_96: Arc<Vec<u32>>;
let mut t_97: u32;
let mut t_98: Arc<Vec<u32>>;
let mut t_99: u32;
let mut t_100: Arc<Vec<u32>>;
let mut t_101: u32;
let mut t_102: Arc<Vec<u32>>;
let mut t_103: u32;
let mut t_104: Arc<Vec<u32>>;
let mut t_105: u32;
let mut t_106: Arc<Vec<u32>>;
let mut t_107: u32;
let mut t_108: Arc<Vec<u32>>;
let mut t_109: u32;
let mut t_110: Arc<Vec<u32>>;
let mut t_111: Tstd_ui_Rect;
let mut t_112: Tstd_ui_Node;
let mut t_113: Arc<Vec<Tstd_ui_Node>>;
let mut t_114: Tstd_ui_Rect;
let mut t_115: Tstd_ui_Color;
let mut t_116: Tstd_ui_Node;
let mut t_117: Arc<Vec<Tstd_ui_Node>>;
let mut t_118: Tstd_ui_Color;
let mut t_119: Tstd_ui_Node;
let mut t_120: Arc<Vec<Tstd_ui_Node>>;
let mut t_121: Tstd_ui_Rect;
let mut t_122: Arc<Vec<Tstd_ui_Node>>;
let mut t_123: Tstd_ui_Rect;
let mut t_124: Tstd_ui_Color;
let mut t_125: Tstd_ui_Node;
let mut t_126: Arc<Vec<Tstd_ui_Node>>;
let mut t_127: Tstd_ui_Rect;
let mut t_128: Tstd_ui_Font;
let mut t_129: Tstd_ui_Color;
let mut t_130: Tstd_ui_Text;
let mut t_131: Tstd_ui_Align;
let mut t_132: Tstd_ui_Align;
let mut t_133: Tstd_ui_Node;
let mut t_134: Arc<Vec<Tstd_ui_Node>>;
let mut t_135: Tstd_ui_Node;
let mut t_136: Arc<Vec<Tstd_ui_Node>>;
let mut t_137: Tstd_ui_Rect;
let mut t_138: Tstd_ui_Color;
let mut t_139: Tstd_ui_Node;
let mut t_140: Arc<Vec<Tstd_ui_Node>>;
let mut t_141: Tstd_ui_Rect;
let mut t_142: Tstd_ui_Font;
let mut t_143: Tstd_ui_Color;
let mut t_144: Tstd_ui_Text;
let mut t_145: Tstd_ui_Align;
let mut t_146: Tstd_ui_Align;
let mut t_147: Tstd_ui_Node;
let mut t_148: Arc<Vec<Tstd_ui_Node>>;
let mut t_149: Tstd_ui_Rect;
let mut t_150: Tstd_ui_Font;
let mut t_151: Tstd_ui_Color;
let mut t_152: Tstd_ui_Text;
let mut t_153: Tstd_ui_Align;
let mut t_154: Tstd_ui_Align;
let mut t_155: Tstd_ui_Node;
let mut t_156: Arc<Vec<Tstd_ui_Node>>;
let mut t_157: i32;
let mut t_158: Tstd_ui_Rect;
let mut t_159: Tstd_ui_Color;
let mut t_160: Tstd_ui_Node;
let mut t_161: Arc<Vec<Tstd_ui_Node>>;
let mut t_162: i32;
let mut t_163: Tstd_ui_Rect;
let mut t_164: Arc<String>;
let mut t_165: Tstd_ui_Font;
let mut t_166: Tstd_ui_Color;
let mut t_167: Tstd_ui_Text;
let mut t_168: Tstd_ui_Align;
let mut t_169: Tstd_ui_Align;
let mut t_170: Tstd_ui_Node;
let mut t_171: Arc<Vec<Tstd_ui_Node>>;
let mut t_172: Tstd_ui_Rect;
let mut t_173: Tstd_ui_Mask;
let mut t_174: Tstd_ui_Color;
let mut t_175: Tstd_ui_Node;
let mut t_176: Arc<Vec<Tstd_ui_Node>>;
let mut t_177: Tstd_ui_Name;
let mut t_178: Tstd_ui_At;
let mut t_179: Tstd_ui_Rect;
let mut t_180: Tstd_ui_Label;
let mut t_181: Tstd_ui_Mask;
let mut t_182: Big;
let mut t_183: u8;
let mut t_184: Tstd_ui_Node;
let mut x_185: Arc<Vec<Tstd_ui_Node>>;
let mut t_186: Tstd_ui_Name;
let mut t_187: Tstd_ui_At;
let mut t_189: Tstd_ui_Node;
let mut t_190: Arc<Vec<Tstd_ui_Node>>;
let mut t_191: Tstd_ui_Name;
let mut t_192: Tstd_ui_At;
let mut t_193: Tstd_ui_Node;
let mut t_194: Arc<Vec<Tstd_ui_Node>>;
let mut t_195: Tstd_ui_Name;
let mut t_196: Tstd_ui_At;
let mut t_197: Tstd_ui_Node;
let mut x_198: Arc<Vec<Tstd_ui_Node>>;
let mut t_199: Tstd_ui_Style;
let mut t_200: Tstd_ui_Color;
let mut t_201: Arc<Vec<Tstd_app_Binding>>;
t_3 = k_ui_demo_view_e51d142d_k39ff6b39();
t_5 = k_ui_demo_rc_e68d1485_u((0u32 as i32), (0u32 as i32), cp_4, (34u32 as i32));
t_6 = k_ui_demo_col_f526d72f_u(38u8, 43u8, 54u8, 255u8);
t_7 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(t_5, t_6)) };
t_8 = { let mut __t = t_3; let __v = t_7; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_9 = k_ui_demo_rc_e68d1485_u((0u32 as i32), (0u32 as i32), cp_4, (34u32 as i32));
t_10 = k_ui_demo_menus_b183e2f6();
t_11 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C9(t_9, t_10)) };
t_12 = { let mut __t = t_8; let __v = t_11; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_13 = k_ui_demo_rc_e68d1485_u((16u32 as i32), (44u32 as i32), (420u32 as i32), (36u32 as i32));
t_14 = __nm_cc75374be2a7eced7();
t_15 = k_ui_demo_col_f526d72f_u(240u8, 244u8, 250u8, 255u8);
t_16 = Tstd_ui_Text { f_0: __nm_t60c54875dcad78f2(), f_1: f64::from_bits(4627448617123184640u64), f_2: t_14, f_3: t_15 };
t_17 = __nm_cae1395b87290576d();
t_18 = __nm_c91b2d2278884ebad();
t_19 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_13, t_16, t_17, t_18)) };
t_20 = { let mut __t = t_12; let __v = t_19; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_21 = k_ui_demo_rc_e68d1485_u((16u32 as i32), (84u32 as i32), (640u32 as i32), (24u32 as i32));
t_22 = k_ui_demo_num_text_a6c99f3d(cp_2.f_0.clone());
t_23 = k_ui_demo_cat_67cf33ca_u(__nm_t54ed64774ac9301b(), t_22);
t_24 = k_ui_demo_cat_67cf33ca_u(t_23, __nm_t490aa62b7cfe0b08());
t_25 = k_ui_demo_num_text_a6c99f3d(cp_2.f_3);
t_26 = __nm_bofs(((cp_4) as i128));
t_27 = k_ui_demo_num_text_a6c99f3d(t_26);
t_28 = __nm_bofs(((a0) as i128));
t_29 = k_ui_demo_num_text_a6c99f3d(t_28);
t_30 = k_ui_demo_cat_67cf33ca_u(__nm_tde27ae48fd8704af(), t_29);
t_31 = k_ui_demo_cat_67cf33ca_u(t_27, t_30);
t_32 = k_ui_demo_cat_67cf33ca_u(__nm_tb46c4e122a26c65e(), t_31);
t_33 = k_ui_demo_cat_67cf33ca_u(t_25, t_32);
t_34 = k_ui_demo_cat_67cf33ca_u(t_24, t_33);
t_35 = __nm_c604963935a60f193();
t_36 = k_ui_demo_col_f526d72f_u(170u8, 180u8, 196u8, 255u8);
t_37 = Tstd_ui_Text { f_0: t_34, f_1: f64::from_bits(4624070917402656768u64), f_2: t_35, f_3: t_36 };
t_38 = __nm_cae1395b87290576d();
t_39 = __nm_c91b2d2278884ebad();
t_40 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_21, t_37, t_38, t_39)) };
t_41 = { let mut __t = t_20; let __v = t_40; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_42 = k_std_ui_name_4afe3c10(__nm_t991a18b1bd070677());
t_43 = k_ui_demo_at_54894e62_u(t_42, 1u32);
t_44 = k_ui_demo_rc_e68d1485_u((16u32 as i32), (120u32 as i32), (150u32 as i32), (34u32 as i32));
t_45 = k_ui_demo_label_mk_47dd91ec(__nm_t821034be16665bfd());
t_46 = __nm_cc75374be2a7eced7();
t_47 = k_ui_demo_col_f526d72f_u(240u8, 244u8, 250u8, 255u8);
t_48 = Tstd_ui_Text { f_0: __nm_te13c2d70770db892(), f_1: f64::from_bits(4624633867356078080u64), f_2: t_46, f_3: t_47 };
t_49 = Big::S(0i64);
t_50 = __nm_blt(t_49, cp_2.f_0.clone());
t_51 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C4(t_43, t_44, t_45, t_48, 1u8, t_50, __nm_t3776096e9733584b(), __nm_t3776096e9733584b())) };
t_52 = { let mut __t = t_41; let __v = t_51; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_53 = k_std_ui_name_4afe3c10(__nm_t7b0690bc76490886());
t_54 = k_ui_demo_at_54894e62_u(t_53, 2u32);
t_55 = k_ui_demo_rc_e68d1485_u((176u32 as i32), (120u32 as i32), (150u32 as i32), (34u32 as i32));
t_56 = k_ui_demo_label_mk_47dd91ec(__nm_t206e5d4ad0da121e());
t_57 = __nm_cc75374be2a7eced7();
t_58 = k_ui_demo_col_f526d72f_u(240u8, 244u8, 250u8, 255u8);
t_59 = Tstd_ui_Text { f_0: __nm_t211e364326bfd74b(), f_1: f64::from_bits(4624633867356078080u64), f_2: t_57, f_3: t_58 };
t_60 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C4(t_54, t_55, t_56, t_59, 0u8, 0u8, __nm_t3776096e9733584b(), __nm_t3776096e9733584b())) };
t_61 = { let mut __t = t_52; let __v = t_60; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_62 = k_std_ui_name_4afe3c10(__nm_tb3567205c278791d());
t_63 = k_ui_demo_at_54894e62_u(t_62, 3u32);
t_64 = k_ui_demo_rc_e68d1485_u((16u32 as i32), (170u32 as i32), (310u32 as i32), (30u32 as i32));
t_65 = k_ui_demo_label_mk_47dd91ec(__nm_t113fb5b69288801e());
t_66 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C5(t_63, t_64, t_65, cp_2.f_2.clone(), __nm_t3776096e9733584b(), __nm_t3776096e9733584b())) };
t_67 = { let mut __t = t_61; let __v = t_66; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_68 = k_std_ui_name_4afe3c10(__nm_tbc88312ff8400cb2());
t_69 = k_ui_demo_at_54894e62_u(t_68, 4u32);
t_70 = k_ui_demo_rc_e68d1485_u((16u32 as i32), (210u32 as i32), (150u32 as i32), (30u32 as i32));
t_71 = k_ui_demo_label_mk_47dd91ec(__nm_t98c45f609dabb341());
t_72 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C6(t_69, t_70, t_71, cp_2.f_1, (0u64 as i64), (100u64 as i64), __nm_t3776096e9733584b(), __nm_t3776096e9733584b())) };
t_73 = { let mut __t = t_67; let __v = t_72; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_74 = k_std_ui_name_4afe3c10(__nm_t6fa830bc8bd3c8b3());
t_75 = k_ui_demo_at_54894e62_u(t_74, 5u32);
t_76 = k_ui_demo_rc_e68d1485_u((360u32 as i32), (120u32 as i32), (128u32 as i32), (128u32 as i32));
t_77 = k_ui_demo_label_mk_47dd91ec(__nm_t9967af701c41e48b());
t_78 = k_ui_demo_view_e51d142d_k6ad4f435();
t_79 = k_ui_demo_pixel_3ddec324_u(cp_2.f_4.clone(), 4280827080u32);
t_80 = { let mut __t = t_78; let __v = t_79; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_81 = k_ui_demo_pixel_3ddec324_u(cp_2.f_4.clone(), 4280837290u32);
t_82 = { let mut __t = t_80; let __v = t_81; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_83 = k_ui_demo_pixel_3ddec324_u(cp_2.f_4.clone(), 4280847500u32);
t_84 = { let mut __t = t_82; let __v = t_83; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_85 = k_ui_demo_pixel_3ddec324_u(cp_2.f_4.clone(), 4280857710u32);
t_86 = { let mut __t = t_84; let __v = t_85; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_87 = k_ui_demo_pixel_3ddec324_u(cp_2.f_4.clone(), 4284103880u32);
t_88 = { let mut __t = t_86; let __v = t_87; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_89 = k_ui_demo_pixel_3ddec324_u(cp_2.f_4.clone(), 4284114090u32);
t_90 = { let mut __t = t_88; let __v = t_89; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_91 = k_ui_demo_pixel_3ddec324_u(cp_2.f_4.clone(), 4284124300u32);
t_92 = { let mut __t = t_90; let __v = t_91; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_93 = k_ui_demo_pixel_3ddec324_u(cp_2.f_4.clone(), 4284134510u32);
t_94 = { let mut __t = t_92; let __v = t_93; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_95 = k_ui_demo_pixel_3ddec324_u(cp_2.f_4.clone(), 4287380680u32);
t_96 = { let mut __t = t_94; let __v = t_95; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_97 = k_ui_demo_pixel_3ddec324_u(cp_2.f_4.clone(), 4287390890u32);
t_98 = { let mut __t = t_96; let __v = t_97; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_99 = k_ui_demo_pixel_3ddec324_u(cp_2.f_4.clone(), 4287401100u32);
t_100 = { let mut __t = t_98; let __v = t_99; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_101 = k_ui_demo_pixel_3ddec324_u(cp_2.f_4.clone(), 4287411310u32);
t_102 = { let mut __t = t_100; let __v = t_101; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_103 = k_ui_demo_pixel_3ddec324_u(cp_2.f_4.clone(), 4290657480u32);
t_104 = { let mut __t = t_102; let __v = t_103; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_105 = k_ui_demo_pixel_3ddec324_u(cp_2.f_4.clone(), 4290667690u32);
t_106 = { let mut __t = t_104; let __v = t_105; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_107 = k_ui_demo_pixel_3ddec324_u(cp_2.f_4.clone(), 4290677900u32);
t_108 = { let mut __t = t_106; let __v = t_107; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_109 = k_ui_demo_pixel_3ddec324_u(cp_2.f_4, 4290688110u32);
t_110 = { let mut __t = t_108; let __v = t_109; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_111 = k_ui_demo_rc_e68d1485_u((0u32 as i32), (0u32 as i32), (4u32 as i32), (4u32 as i32));
t_112 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C7(t_75, t_76, t_77, 4u32, 4u32, t_110, 0u64, t_111, __nm_t3776096e9733584b(), __nm_t3776096e9733584b())) };
t_113 = { let mut __t = t_73; let __v = t_112; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_114 = k_ui_demo_rc_e68d1485_u((356u32 as i32), (116u32 as i32), (136u32 as i32), (136u32 as i32));
t_115 = k_ui_demo_col_f526d72f_u(110u8, 170u8, 255u8, 255u8);
t_116 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C1(t_114, f64::from_bits(4611686018427387904u64), t_115)) };
t_117 = { let mut __t = t_113; let __v = t_116; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_118 = k_ui_demo_col_f526d72f_u(70u8, 78u8, 92u8, 255u8);
t_119 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C2((16u32 as i32), (270u32 as i32), (492u32 as i32), (270u32 as i32), f64::from_bits(4611686018427387904u64), t_118)) };
t_120 = { let mut __t = t_117; let __v = t_119; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_121 = k_ui_demo_rc_e68d1485_u((16u32 as i32), (284u32 as i32), (200u32 as i32), (44u32 as i32));
t_122 = k_ui_demo_view_e51d142d_k39ff6b39();
t_123 = k_ui_demo_rc_e68d1485_u((16u32 as i32), (284u32 as i32), (200u32 as i32), (44u32 as i32));
t_124 = k_ui_demo_col_f526d72f_u(48u8, 56u8, 70u8, 255u8);
t_125 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(t_123, t_124)) };
t_126 = { let mut __t = t_122; let __v = t_125; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_127 = k_ui_demo_rc_e68d1485_u((24u32 as i32), (284u32 as i32), (600u32 as i32), (44u32 as i32));
t_128 = __nm_cc75374be2a7eced7();
t_129 = k_ui_demo_col_f526d72f_u(255u8, 220u8, 140u8, 255u8);
t_130 = Tstd_ui_Text { f_0: __nm_t1103aeb035fbf55d(), f_1: f64::from_bits(4624633867356078080u64), f_2: t_128, f_3: t_129 };
t_131 = __nm_cae1395b87290576d();
t_132 = __nm_c91b2d2278884ebad();
t_133 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_127, t_130, t_131, t_132)) };
t_134 = { let mut __t = t_126; let __v = t_133; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_135 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C8(t_121, t_134)) };
t_136 = { let mut __t = t_120; let __v = t_135; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_137 = k_ui_demo_rc_e68d1485_u((240u32 as i32), (284u32 as i32), (252u32 as i32), (44u32 as i32));
t_138 = k_ui_demo_col_f526d72f_u(140u8, 148u8, 162u8, 255u8);
t_139 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C1(t_137, f64::from_bits(4607182418800017408u64), t_138)) };
t_140 = { let mut __t = t_136; let __v = t_139; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_141 = k_ui_demo_rc_e68d1485_u((240u32 as i32), (284u32 as i32), (252u32 as i32), (44u32 as i32));
t_142 = __nm_cc75374be2a7eced7();
t_143 = k_ui_demo_col_f526d72f_u(200u8, 255u8, 200u8, 255u8);
t_144 = Tstd_ui_Text { f_0: __nm_tc6357f8985e81e9a(), f_1: f64::from_bits(4624633867356078080u64), f_2: t_142, f_3: t_143 };
t_145 = __nm_c91b2d2278884ebad();
t_146 = __nm_c91b2d2278884ebad();
t_147 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_141, t_144, t_145, t_146)) };
t_148 = { let mut __t = t_140; let __v = t_147; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_149 = k_ui_demo_rc_e68d1485_u((16u32 as i32), (340u32 as i32), (476u32 as i32), (24u32 as i32));
t_150 = __nm_cc75374be2a7eced7();
t_151 = k_ui_demo_col_f526d72f_u(140u8, 148u8, 162u8, 255u8);
t_152 = Tstd_ui_Text { f_0: __nm_t9ece4a6d885bd7c7(), f_1: f64::from_bits(4622945017495814144u64), f_2: t_150, f_3: t_151 };
t_153 = __nm_c6f4dceb9c323dc6b();
t_154 = __nm_cae1395b87290576d();
t_155 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_149, t_152, t_153, t_154)) };
t_156 = { let mut __t = t_148; let __v = t_155; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_157 = (a0).wrapping_sub((26u32 as i32));
t_158 = k_ui_demo_rc_e68d1485_u((0u32 as i32), t_157, cp_4, (26u32 as i32));
t_159 = k_ui_demo_col_f526d72f_u(38u8, 43u8, 54u8, 255u8);
t_160 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(t_158, t_159)) };
t_161 = { let mut __t = t_156; let __v = t_160; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_162 = (a0).wrapping_sub((26u32 as i32));
t_163 = k_ui_demo_rc_e68d1485_u((10u32 as i32), t_162, cp_4, (26u32 as i32));
t_164 = k_ui_demo_cat_67cf33ca_u(__nm_t0ab3c5f175c5c77a(), cp_2.f_2);
t_165 = __nm_cc75374be2a7eced7();
t_166 = k_ui_demo_col_f526d72f_u(170u8, 180u8, 196u8, 255u8);
t_167 = Tstd_ui_Text { f_0: t_164, f_1: f64::from_bits(4622945017495814144u64), f_2: t_165, f_3: t_166 };
t_168 = __nm_cae1395b87290576d();
t_169 = __nm_c91b2d2278884ebad();
t_170 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_163, t_167, t_168, t_169)) };
t_171 = { let mut __t = t_161; let __v = t_170; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_172 = k_ui_demo_rc_e68d1485_u((500u32 as i32), (120u32 as i32), (16u32 as i32), (16u32 as i32));
t_173 = k_ui_demo_mask_88ac862e();
t_174 = k_ui_demo_col_f526d72f_u(255u8, 200u8, 90u8, 255u8);
t_175 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C10(t_172, t_173, t_174)) };
t_176 = { let mut __t = t_171; let __v = t_175; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_177 = k_std_ui_name_4afe3c10(__nm_tf58361de42a313ac());
t_178 = k_ui_demo_at_54894e62_u(t_177, 9u32);
t_179 = k_ui_demo_rc_e68d1485_u((500u32 as i32), (150u32 as i32), (24u32 as i32), (24u32 as i32));
t_180 = k_ui_demo_label_mk_47dd91ec(__nm_te8b18cd0778a634e());
t_181 = k_ui_demo_mask_88ac862e();
t_182 = Big::S(1i64);
t_183 = __nm_blt(t_182, cp_2.f_0);
t_184 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C11(t_178, t_179, t_180, t_181, 1u8, t_183, __nm_t3776096e9733584b(), __nm_t3776096e9733584b())) };
x_185 = { let mut __t = t_176; let __v = t_184; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_186 = k_std_ui_name_4afe3c10(__nm_t6a2d24b8ab41fe12());
t_187 = k_ui_demo_at_54894e62_u(t_186, 6u32);
t_189 = __nm_lazy3(511910230567982596u64, t_187, (16u32 as i32), __nm_tfcfdc6384384ad31(), { (Arc::new(move |_a0: Tstd_ui_At, _a1: i32, _a2: Arc<String>| -> Tstd_ui_Node { k_ui_demo_btn_f9d8f3ec_u(_a0, _a1, _a2) }) as Arc<dyn Fn(Tstd_ui_At, i32, Arc<String>) -> Tstd_ui_Node>) });
t_190 = { let mut __t = x_185; let __v = t_189; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_191 = k_std_ui_name_4afe3c10(__nm_td553a9aeef666876());
t_192 = k_ui_demo_at_54894e62_u(t_191, 7u32);
t_193 = k_ui_demo_btn_f9d8f3ec_u(t_192, (176u32 as i32), __nm_t993104a0f1c10fff());
t_194 = { let mut __t = t_190; let __v = t_193; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_195 = k_std_ui_name_4afe3c10(__nm_t34082ca11cd3d24e());
t_196 = k_ui_demo_at_54894e62_u(t_195, 8u32);
t_197 = k_ui_demo_btn_f9d8f3ec_u(t_196, (336u32 as i32), __nm_ta91a4f5bc35b723f());
x_198 = { let mut __t = t_194; let __v = t_197; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_199 = k_ui_demo_style_daaa816d();
t_200 = k_ui_demo_col_f526d72f_u(26u8, 29u8, 36u8, 255u8);
t_201 = k_ui_demo_view_e51d142d_ked45a962();
return Tstd_ui_Frame { f_0: t_199, f_1: t_200, f_2: x_198, f_3: __nm_t60c54875dcad78f2(), f_4: t_201 };
}

pub fn k_ui_demo_view_e51d142d_u(mut a0: Tui_demo_State, mut a1: i32, mut a2: i32) -> Tstd_ui_Frame {
let mut t_0: Arc<Vec<Tstd_ui_Node>>;
let mut t_1: Tstd_ui_Rect;
let mut t_2: Tstd_ui_Color;
let mut t_3: Tstd_ui_Node;
let mut t_4: Arc<Vec<Tstd_ui_Node>>;
let mut t_5: Tstd_ui_Rect;
let mut t_6: Arc<Vec<Tstd_ui_Menu>>;
let mut t_7: Tstd_ui_Node;
let mut t_8: Arc<Vec<Tstd_ui_Node>>;
let mut t_9: Tstd_ui_Rect;
let mut t_10: Tstd_ui_Font;
let mut t_11: Tstd_ui_Color;
let mut t_12: Tstd_ui_Text;
let mut t_13: Tstd_ui_Align;
let mut t_14: Tstd_ui_Align;
let mut t_15: Tstd_ui_Node;
let mut t_16: Arc<Vec<Tstd_ui_Node>>;
let mut t_17: Tstd_ui_Rect;
let mut t_18: Arc<String>;
let mut t_19: Arc<String>;
let mut t_20: Arc<String>;
let mut t_21: Arc<String>;
let mut t_22: Big;
let mut t_23: Arc<String>;
let mut t_24: Big;
let mut t_25: Arc<String>;
let mut t_26: Arc<String>;
let mut t_27: Arc<String>;
let mut t_28: Arc<String>;
let mut t_29: Arc<String>;
let mut t_30: Arc<String>;
let mut t_31: Tstd_ui_Font;
let mut t_32: Tstd_ui_Color;
let mut t_33: Tstd_ui_Text;
let mut t_34: Tstd_ui_Align;
let mut t_35: Tstd_ui_Align;
let mut t_36: Tstd_ui_Node;
let mut t_37: Arc<Vec<Tstd_ui_Node>>;
let mut t_38: Tstd_ui_Name;
let mut t_39: Tstd_ui_At;
let mut t_40: Tstd_ui_Rect;
let mut t_41: Tstd_ui_Label;
let mut t_42: Tstd_ui_Font;
let mut t_43: Tstd_ui_Color;
let mut t_44: Tstd_ui_Text;
let mut t_45: Big;
let mut t_46: u8;
let mut t_47: Tstd_ui_Node;
let mut t_48: Arc<Vec<Tstd_ui_Node>>;
let mut t_49: Tstd_ui_Name;
let mut t_50: Tstd_ui_At;
let mut t_51: Tstd_ui_Rect;
let mut t_52: Tstd_ui_Label;
let mut t_53: Tstd_ui_Font;
let mut t_54: Tstd_ui_Color;
let mut t_55: Tstd_ui_Text;
let mut t_56: Tstd_ui_Node;
let mut t_57: Arc<Vec<Tstd_ui_Node>>;
let mut t_58: Tstd_ui_Name;
let mut t_59: Tstd_ui_At;
let mut t_60: Tstd_ui_Rect;
let mut t_61: Tstd_ui_Label;
let mut t_62: Tstd_ui_Node;
let mut t_63: Arc<Vec<Tstd_ui_Node>>;
let mut t_64: Tstd_ui_Name;
let mut t_65: Tstd_ui_At;
let mut t_66: Tstd_ui_Rect;
let mut t_67: Tstd_ui_Label;
let mut t_68: Tstd_ui_Node;
let mut t_69: Arc<Vec<Tstd_ui_Node>>;
let mut t_70: Tstd_ui_Name;
let mut t_71: Tstd_ui_At;
let mut t_72: Tstd_ui_Rect;
let mut t_73: Tstd_ui_Label;
let mut t_74: Arc<Vec<u32>>;
let mut t_75: u32;
let mut t_76: Arc<Vec<u32>>;
let mut t_77: u32;
let mut t_78: Arc<Vec<u32>>;
let mut t_79: u32;
let mut t_80: Arc<Vec<u32>>;
let mut t_81: u32;
let mut t_82: Arc<Vec<u32>>;
let mut t_83: u32;
let mut t_84: Arc<Vec<u32>>;
let mut t_85: u32;
let mut t_86: Arc<Vec<u32>>;
let mut t_87: u32;
let mut t_88: Arc<Vec<u32>>;
let mut t_89: u32;
let mut t_90: Arc<Vec<u32>>;
let mut t_91: u32;
let mut t_92: Arc<Vec<u32>>;
let mut t_93: u32;
let mut t_94: Arc<Vec<u32>>;
let mut t_95: u32;
let mut t_96: Arc<Vec<u32>>;
let mut t_97: u32;
let mut t_98: Arc<Vec<u32>>;
let mut t_99: u32;
let mut t_100: Arc<Vec<u32>>;
let mut t_101: u32;
let mut t_102: Arc<Vec<u32>>;
let mut t_103: u32;
let mut t_104: Arc<Vec<u32>>;
let mut t_105: u32;
let mut t_106: Arc<Vec<u32>>;
let mut t_107: Tstd_ui_Rect;
let mut t_108: Tstd_ui_Node;
let mut t_109: Arc<Vec<Tstd_ui_Node>>;
let mut t_110: Tstd_ui_Rect;
let mut t_111: Tstd_ui_Color;
let mut t_112: Tstd_ui_Node;
let mut t_113: Arc<Vec<Tstd_ui_Node>>;
let mut t_114: Tstd_ui_Color;
let mut t_115: Tstd_ui_Node;
let mut t_116: Arc<Vec<Tstd_ui_Node>>;
let mut t_117: Tstd_ui_Rect;
let mut t_118: Arc<Vec<Tstd_ui_Node>>;
let mut t_119: Tstd_ui_Rect;
let mut t_120: Tstd_ui_Color;
let mut t_121: Tstd_ui_Node;
let mut t_122: Arc<Vec<Tstd_ui_Node>>;
let mut t_123: Tstd_ui_Rect;
let mut t_124: Tstd_ui_Font;
let mut t_125: Tstd_ui_Color;
let mut t_126: Tstd_ui_Text;
let mut t_127: Tstd_ui_Align;
let mut t_128: Tstd_ui_Align;
let mut t_129: Tstd_ui_Node;
let mut t_130: Arc<Vec<Tstd_ui_Node>>;
let mut t_131: Tstd_ui_Node;
let mut t_132: Arc<Vec<Tstd_ui_Node>>;
let mut t_133: Tstd_ui_Rect;
let mut t_134: Tstd_ui_Color;
let mut t_135: Tstd_ui_Node;
let mut t_136: Arc<Vec<Tstd_ui_Node>>;
let mut t_137: Tstd_ui_Rect;
let mut t_138: Tstd_ui_Font;
let mut t_139: Tstd_ui_Color;
let mut t_140: Tstd_ui_Text;
let mut t_141: Tstd_ui_Align;
let mut t_142: Tstd_ui_Align;
let mut t_143: Tstd_ui_Node;
let mut t_144: Arc<Vec<Tstd_ui_Node>>;
let mut t_145: Tstd_ui_Rect;
let mut t_146: Tstd_ui_Font;
let mut t_147: Tstd_ui_Color;
let mut t_148: Tstd_ui_Text;
let mut t_149: Tstd_ui_Align;
let mut t_150: Tstd_ui_Align;
let mut t_151: Tstd_ui_Node;
let mut t_152: Arc<Vec<Tstd_ui_Node>>;
let mut t_153: i32;
let mut t_154: Tstd_ui_Rect;
let mut t_155: Tstd_ui_Color;
let mut t_156: Tstd_ui_Node;
let mut t_157: Arc<Vec<Tstd_ui_Node>>;
let mut t_158: i32;
let mut t_159: Tstd_ui_Rect;
let mut t_160: Arc<String>;
let mut t_161: Tstd_ui_Font;
let mut t_162: Tstd_ui_Color;
let mut t_163: Tstd_ui_Text;
let mut t_164: Tstd_ui_Align;
let mut t_165: Tstd_ui_Align;
let mut t_166: Tstd_ui_Node;
let mut t_167: Arc<Vec<Tstd_ui_Node>>;
let mut t_168: Tstd_ui_Rect;
let mut t_169: Tstd_ui_Mask;
let mut t_170: Tstd_ui_Color;
let mut t_171: Tstd_ui_Node;
let mut t_172: Arc<Vec<Tstd_ui_Node>>;
let mut t_173: Tstd_ui_Name;
let mut t_174: Tstd_ui_At;
let mut t_175: Tstd_ui_Rect;
let mut t_176: Tstd_ui_Label;
let mut t_177: Tstd_ui_Mask;
let mut t_178: Big;
let mut t_179: u8;
let mut t_180: Tstd_ui_Node;
let mut x_181: Arc<Vec<Tstd_ui_Node>>;
let mut t_182: Tstd_ui_Name;
let mut t_183: Tstd_ui_At;
let mut t_185: Tstd_ui_Node;
let mut t_186: Arc<Vec<Tstd_ui_Node>>;
let mut t_187: Tstd_ui_Name;
let mut t_188: Tstd_ui_At;
let mut t_189: Tstd_ui_Node;
let mut t_190: Arc<Vec<Tstd_ui_Node>>;
let mut t_191: Tstd_ui_Name;
let mut t_192: Tstd_ui_At;
let mut t_193: Tstd_ui_Node;
let mut x_194: Arc<Vec<Tstd_ui_Node>>;
let mut t_195: Tstd_ui_Style;
let mut t_196: Tstd_ui_Color;
let mut t_197: Arc<Vec<Tstd_app_Binding>>;
t_0 = k_ui_demo_view_e51d142d_u_k29006735();
t_1 = k_ui_demo_rc_e68d1485_u((0u32 as i32), (0u32 as i32), a1, (34u32 as i32));
t_2 = k_ui_demo_col_f526d72f_u(38u8, 43u8, 54u8, 255u8);
t_3 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(t_1, t_2)) };
t_4 = { let mut __t = t_0; let __v = t_3; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_5 = k_ui_demo_rc_e68d1485_u((0u32 as i32), (0u32 as i32), a1, (34u32 as i32));
t_6 = k_ui_demo_menus_b183e2f6();
t_7 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C9(t_5, t_6)) };
t_8 = { let mut __t = t_4; let __v = t_7; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_9 = k_ui_demo_rc_e68d1485_u((16u32 as i32), (44u32 as i32), (420u32 as i32), (36u32 as i32));
t_10 = __nm_cc75374be2a7eced7();
t_11 = k_ui_demo_col_f526d72f_u(240u8, 244u8, 250u8, 255u8);
t_12 = Tstd_ui_Text { f_0: __nm_t60c54875dcad78f2(), f_1: f64::from_bits(4627448617123184640u64), f_2: t_10, f_3: t_11 };
t_13 = __nm_cae1395b87290576d();
t_14 = __nm_c91b2d2278884ebad();
t_15 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_9, t_12, t_13, t_14)) };
t_16 = { let mut __t = t_8; let __v = t_15; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_17 = k_ui_demo_rc_e68d1485_u((16u32 as i32), (84u32 as i32), (640u32 as i32), (24u32 as i32));
t_18 = k_ui_demo_num_text_a6c99f3d(a0.f_0.clone());
t_19 = k_ui_demo_cat_67cf33ca_u(__nm_t54ed64774ac9301b(), t_18);
t_20 = k_ui_demo_cat_67cf33ca_u(t_19, __nm_t490aa62b7cfe0b08());
t_21 = k_ui_demo_num_text_a6c99f3d(a0.f_3);
t_22 = __nm_bofs(((a1) as i128));
t_23 = k_ui_demo_num_text_a6c99f3d(t_22);
t_24 = __nm_bofs(((a2) as i128));
t_25 = k_ui_demo_num_text_a6c99f3d(t_24);
t_26 = k_ui_demo_cat_67cf33ca_u(__nm_tde27ae48fd8704af(), t_25);
t_27 = k_ui_demo_cat_67cf33ca_u(t_23, t_26);
t_28 = k_ui_demo_cat_67cf33ca_u(__nm_tb46c4e122a26c65e(), t_27);
t_29 = k_ui_demo_cat_67cf33ca_u(t_21, t_28);
t_30 = k_ui_demo_cat_67cf33ca_u(t_20, t_29);
t_31 = __nm_c604963935a60f193();
t_32 = k_ui_demo_col_f526d72f_u(170u8, 180u8, 196u8, 255u8);
t_33 = Tstd_ui_Text { f_0: t_30, f_1: f64::from_bits(4624070917402656768u64), f_2: t_31, f_3: t_32 };
t_34 = __nm_cae1395b87290576d();
t_35 = __nm_c91b2d2278884ebad();
t_36 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_17, t_33, t_34, t_35)) };
t_37 = { let mut __t = t_16; let __v = t_36; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_38 = k_std_ui_name_4afe3c10(__nm_t991a18b1bd070677());
t_39 = k_ui_demo_at_54894e62_u(t_38, 1u32);
t_40 = k_ui_demo_rc_e68d1485_u((16u32 as i32), (120u32 as i32), (150u32 as i32), (34u32 as i32));
t_41 = k_ui_demo_label_mk_47dd91ec(__nm_t821034be16665bfd());
t_42 = __nm_cc75374be2a7eced7();
t_43 = k_ui_demo_col_f526d72f_u(240u8, 244u8, 250u8, 255u8);
t_44 = Tstd_ui_Text { f_0: __nm_te13c2d70770db892(), f_1: f64::from_bits(4624633867356078080u64), f_2: t_42, f_3: t_43 };
t_45 = Big::S(0i64);
t_46 = __nm_blt(t_45, a0.f_0.clone());
t_47 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C4(t_39, t_40, t_41, t_44, 1u8, t_46, __nm_t3776096e9733584b(), __nm_t3776096e9733584b())) };
t_48 = { let mut __t = t_37; let __v = t_47; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_49 = k_std_ui_name_4afe3c10(__nm_t7b0690bc76490886());
t_50 = k_ui_demo_at_54894e62_u(t_49, 2u32);
t_51 = k_ui_demo_rc_e68d1485_u((176u32 as i32), (120u32 as i32), (150u32 as i32), (34u32 as i32));
t_52 = k_ui_demo_label_mk_47dd91ec(__nm_t206e5d4ad0da121e());
t_53 = __nm_cc75374be2a7eced7();
t_54 = k_ui_demo_col_f526d72f_u(240u8, 244u8, 250u8, 255u8);
t_55 = Tstd_ui_Text { f_0: __nm_t211e364326bfd74b(), f_1: f64::from_bits(4624633867356078080u64), f_2: t_53, f_3: t_54 };
t_56 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C4(t_50, t_51, t_52, t_55, 0u8, 0u8, __nm_t3776096e9733584b(), __nm_t3776096e9733584b())) };
t_57 = { let mut __t = t_48; let __v = t_56; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_58 = k_std_ui_name_4afe3c10(__nm_tb3567205c278791d());
t_59 = k_ui_demo_at_54894e62_u(t_58, 3u32);
t_60 = k_ui_demo_rc_e68d1485_u((16u32 as i32), (170u32 as i32), (310u32 as i32), (30u32 as i32));
t_61 = k_ui_demo_label_mk_47dd91ec(__nm_t113fb5b69288801e());
t_62 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C5(t_59, t_60, t_61, a0.f_2.clone(), __nm_t3776096e9733584b(), __nm_t3776096e9733584b())) };
t_63 = { let mut __t = t_57; let __v = t_62; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_64 = k_std_ui_name_4afe3c10(__nm_tbc88312ff8400cb2());
t_65 = k_ui_demo_at_54894e62_u(t_64, 4u32);
t_66 = k_ui_demo_rc_e68d1485_u((16u32 as i32), (210u32 as i32), (150u32 as i32), (30u32 as i32));
t_67 = k_ui_demo_label_mk_47dd91ec(__nm_t98c45f609dabb341());
t_68 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C6(t_65, t_66, t_67, a0.f_1, (0u64 as i64), (100u64 as i64), __nm_t3776096e9733584b(), __nm_t3776096e9733584b())) };
t_69 = { let mut __t = t_63; let __v = t_68; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_70 = k_std_ui_name_4afe3c10(__nm_t6fa830bc8bd3c8b3());
t_71 = k_ui_demo_at_54894e62_u(t_70, 5u32);
t_72 = k_ui_demo_rc_e68d1485_u((360u32 as i32), (120u32 as i32), (128u32 as i32), (128u32 as i32));
t_73 = k_ui_demo_label_mk_47dd91ec(__nm_t9967af701c41e48b());
t_74 = k_ui_demo_view_e51d142d_u_k1ade38fa();
t_75 = k_ui_demo_pixel_3ddec324_u(a0.f_4.clone(), 4280827080u32);
t_76 = { let mut __t = t_74; let __v = t_75; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_77 = k_ui_demo_pixel_3ddec324_u(a0.f_4.clone(), 4280837290u32);
t_78 = { let mut __t = t_76; let __v = t_77; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_79 = k_ui_demo_pixel_3ddec324_u(a0.f_4.clone(), 4280847500u32);
t_80 = { let mut __t = t_78; let __v = t_79; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_81 = k_ui_demo_pixel_3ddec324_u(a0.f_4.clone(), 4280857710u32);
t_82 = { let mut __t = t_80; let __v = t_81; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_83 = k_ui_demo_pixel_3ddec324_u(a0.f_4.clone(), 4284103880u32);
t_84 = { let mut __t = t_82; let __v = t_83; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_85 = k_ui_demo_pixel_3ddec324_u(a0.f_4.clone(), 4284114090u32);
t_86 = { let mut __t = t_84; let __v = t_85; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_87 = k_ui_demo_pixel_3ddec324_u(a0.f_4.clone(), 4284124300u32);
t_88 = { let mut __t = t_86; let __v = t_87; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_89 = k_ui_demo_pixel_3ddec324_u(a0.f_4.clone(), 4284134510u32);
t_90 = { let mut __t = t_88; let __v = t_89; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_91 = k_ui_demo_pixel_3ddec324_u(a0.f_4.clone(), 4287380680u32);
t_92 = { let mut __t = t_90; let __v = t_91; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_93 = k_ui_demo_pixel_3ddec324_u(a0.f_4.clone(), 4287390890u32);
t_94 = { let mut __t = t_92; let __v = t_93; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_95 = k_ui_demo_pixel_3ddec324_u(a0.f_4.clone(), 4287401100u32);
t_96 = { let mut __t = t_94; let __v = t_95; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_97 = k_ui_demo_pixel_3ddec324_u(a0.f_4.clone(), 4287411310u32);
t_98 = { let mut __t = t_96; let __v = t_97; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_99 = k_ui_demo_pixel_3ddec324_u(a0.f_4.clone(), 4290657480u32);
t_100 = { let mut __t = t_98; let __v = t_99; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_101 = k_ui_demo_pixel_3ddec324_u(a0.f_4.clone(), 4290667690u32);
t_102 = { let mut __t = t_100; let __v = t_101; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_103 = k_ui_demo_pixel_3ddec324_u(a0.f_4.clone(), 4290677900u32);
t_104 = { let mut __t = t_102; let __v = t_103; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_105 = k_ui_demo_pixel_3ddec324_u(a0.f_4, 4290688110u32);
t_106 = { let mut __t = t_104; let __v = t_105; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_107 = k_ui_demo_rc_e68d1485_u((0u32 as i32), (0u32 as i32), (4u32 as i32), (4u32 as i32));
t_108 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C7(t_71, t_72, t_73, 4u32, 4u32, t_106, 0u64, t_107, __nm_t3776096e9733584b(), __nm_t3776096e9733584b())) };
t_109 = { let mut __t = t_69; let __v = t_108; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_110 = k_ui_demo_rc_e68d1485_u((356u32 as i32), (116u32 as i32), (136u32 as i32), (136u32 as i32));
t_111 = k_ui_demo_col_f526d72f_u(110u8, 170u8, 255u8, 255u8);
t_112 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C1(t_110, f64::from_bits(4611686018427387904u64), t_111)) };
t_113 = { let mut __t = t_109; let __v = t_112; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_114 = k_ui_demo_col_f526d72f_u(70u8, 78u8, 92u8, 255u8);
t_115 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C2((16u32 as i32), (270u32 as i32), (492u32 as i32), (270u32 as i32), f64::from_bits(4611686018427387904u64), t_114)) };
t_116 = { let mut __t = t_113; let __v = t_115; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_117 = k_ui_demo_rc_e68d1485_u((16u32 as i32), (284u32 as i32), (200u32 as i32), (44u32 as i32));
t_118 = k_ui_demo_view_e51d142d_u_k29006735();
t_119 = k_ui_demo_rc_e68d1485_u((16u32 as i32), (284u32 as i32), (200u32 as i32), (44u32 as i32));
t_120 = k_ui_demo_col_f526d72f_u(48u8, 56u8, 70u8, 255u8);
t_121 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(t_119, t_120)) };
t_122 = { let mut __t = t_118; let __v = t_121; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_123 = k_ui_demo_rc_e68d1485_u((24u32 as i32), (284u32 as i32), (600u32 as i32), (44u32 as i32));
t_124 = __nm_cc75374be2a7eced7();
t_125 = k_ui_demo_col_f526d72f_u(255u8, 220u8, 140u8, 255u8);
t_126 = Tstd_ui_Text { f_0: __nm_t1103aeb035fbf55d(), f_1: f64::from_bits(4624633867356078080u64), f_2: t_124, f_3: t_125 };
t_127 = __nm_cae1395b87290576d();
t_128 = __nm_c91b2d2278884ebad();
t_129 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_123, t_126, t_127, t_128)) };
t_130 = { let mut __t = t_122; let __v = t_129; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_131 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C8(t_117, t_130)) };
t_132 = { let mut __t = t_116; let __v = t_131; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_133 = k_ui_demo_rc_e68d1485_u((240u32 as i32), (284u32 as i32), (252u32 as i32), (44u32 as i32));
t_134 = k_ui_demo_col_f526d72f_u(140u8, 148u8, 162u8, 255u8);
t_135 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C1(t_133, f64::from_bits(4607182418800017408u64), t_134)) };
t_136 = { let mut __t = t_132; let __v = t_135; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_137 = k_ui_demo_rc_e68d1485_u((240u32 as i32), (284u32 as i32), (252u32 as i32), (44u32 as i32));
t_138 = __nm_cc75374be2a7eced7();
t_139 = k_ui_demo_col_f526d72f_u(200u8, 255u8, 200u8, 255u8);
t_140 = Tstd_ui_Text { f_0: __nm_tc6357f8985e81e9a(), f_1: f64::from_bits(4624633867356078080u64), f_2: t_138, f_3: t_139 };
t_141 = __nm_c91b2d2278884ebad();
t_142 = __nm_c91b2d2278884ebad();
t_143 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_137, t_140, t_141, t_142)) };
t_144 = { let mut __t = t_136; let __v = t_143; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_145 = k_ui_demo_rc_e68d1485_u((16u32 as i32), (340u32 as i32), (476u32 as i32), (24u32 as i32));
t_146 = __nm_cc75374be2a7eced7();
t_147 = k_ui_demo_col_f526d72f_u(140u8, 148u8, 162u8, 255u8);
t_148 = Tstd_ui_Text { f_0: __nm_t9ece4a6d885bd7c7(), f_1: f64::from_bits(4622945017495814144u64), f_2: t_146, f_3: t_147 };
t_149 = __nm_c6f4dceb9c323dc6b();
t_150 = __nm_cae1395b87290576d();
t_151 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_145, t_148, t_149, t_150)) };
t_152 = { let mut __t = t_144; let __v = t_151; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_153 = (a2).wrapping_sub((26u32 as i32));
t_154 = k_ui_demo_rc_e68d1485_u((0u32 as i32), t_153, a1, (26u32 as i32));
t_155 = k_ui_demo_col_f526d72f_u(38u8, 43u8, 54u8, 255u8);
t_156 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(t_154, t_155)) };
t_157 = { let mut __t = t_152; let __v = t_156; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_158 = (a2).wrapping_sub((26u32 as i32));
t_159 = k_ui_demo_rc_e68d1485_u((10u32 as i32), t_158, a1, (26u32 as i32));
t_160 = k_ui_demo_cat_67cf33ca_u(__nm_t0ab3c5f175c5c77a(), a0.f_2);
t_161 = __nm_cc75374be2a7eced7();
t_162 = k_ui_demo_col_f526d72f_u(170u8, 180u8, 196u8, 255u8);
t_163 = Tstd_ui_Text { f_0: t_160, f_1: f64::from_bits(4622945017495814144u64), f_2: t_161, f_3: t_162 };
t_164 = __nm_cae1395b87290576d();
t_165 = __nm_c91b2d2278884ebad();
t_166 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_159, t_163, t_164, t_165)) };
t_167 = { let mut __t = t_157; let __v = t_166; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_168 = k_ui_demo_rc_e68d1485_u((500u32 as i32), (120u32 as i32), (16u32 as i32), (16u32 as i32));
t_169 = k_ui_demo_mask_88ac862e();
t_170 = k_ui_demo_col_f526d72f_u(255u8, 200u8, 90u8, 255u8);
t_171 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C10(t_168, t_169, t_170)) };
t_172 = { let mut __t = t_167; let __v = t_171; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_173 = k_std_ui_name_4afe3c10(__nm_tf58361de42a313ac());
t_174 = k_ui_demo_at_54894e62_u(t_173, 9u32);
t_175 = k_ui_demo_rc_e68d1485_u((500u32 as i32), (150u32 as i32), (24u32 as i32), (24u32 as i32));
t_176 = k_ui_demo_label_mk_47dd91ec(__nm_te8b18cd0778a634e());
t_177 = k_ui_demo_mask_88ac862e();
t_178 = Big::S(1i64);
t_179 = __nm_blt(t_178, a0.f_0);
t_180 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C11(t_174, t_175, t_176, t_177, 1u8, t_179, __nm_t3776096e9733584b(), __nm_t3776096e9733584b())) };
x_181 = { let mut __t = t_172; let __v = t_180; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_182 = k_std_ui_name_4afe3c10(__nm_t6a2d24b8ab41fe12());
t_183 = k_ui_demo_at_54894e62_u(t_182, 6u32);
t_185 = __nm_lazy3(557704670423829477u64, t_183, (16u32 as i32), __nm_tfcfdc6384384ad31(), { (Arc::new(move |_a0: Tstd_ui_At, _a1: i32, _a2: Arc<String>| -> Tstd_ui_Node { k_ui_demo_btn_f9d8f3ec_u(_a0, _a1, _a2) }) as Arc<dyn Fn(Tstd_ui_At, i32, Arc<String>) -> Tstd_ui_Node>) });
t_186 = { let mut __t = x_181; let __v = t_185; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_187 = k_std_ui_name_4afe3c10(__nm_td553a9aeef666876());
t_188 = k_ui_demo_at_54894e62_u(t_187, 7u32);
t_189 = k_ui_demo_btn_f9d8f3ec_u(t_188, (176u32 as i32), __nm_t993104a0f1c10fff());
t_190 = { let mut __t = t_186; let __v = t_189; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_191 = k_std_ui_name_4afe3c10(__nm_t34082ca11cd3d24e());
t_192 = k_ui_demo_at_54894e62_u(t_191, 8u32);
t_193 = k_ui_demo_btn_f9d8f3ec_u(t_192, (336u32 as i32), __nm_ta91a4f5bc35b723f());
x_194 = { let mut __t = t_190; let __v = t_193; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_195 = k_ui_demo_style_daaa816d();
t_196 = k_ui_demo_col_f526d72f_u(26u8, 29u8, 36u8, 255u8);
t_197 = k_ui_demo_view_e51d142d_u_k2eb5acf4();
return Tstd_ui_Frame { f_0: t_195, f_1: t_196, f_2: x_194, f_3: __nm_t60c54875dcad78f2(), f_4: t_197 };
}

fn k_ui_demo_view_e51d142d_u_k1ade38fa__nm_init() -> Arc<Vec<u32>> {
return Arc::new(Vec::<u32>::new());
}

pub fn k_ui_demo_view_e51d142d_u_k1ade38fa() -> Arc<Vec<u32>> { __NM_KS.with(|k| __nm_kget(&k.k_ui_demo_view_e51d142d_u_k1ade38fa, k_ui_demo_view_e51d142d_u_k1ade38fa__nm_init)) }

fn k_ui_demo_view_e51d142d_u_k29006735__nm_init() -> Arc<Vec<Tstd_ui_Node>> {
return Arc::new(Vec::<Tstd_ui_Node>::new());
}

pub fn k_ui_demo_view_e51d142d_u_k29006735() -> Arc<Vec<Tstd_ui_Node>> { __NM_KS.with(|k| __nm_kget(&k.k_ui_demo_view_e51d142d_u_k29006735, k_ui_demo_view_e51d142d_u_k29006735__nm_init)) }

fn k_ui_demo_view_e51d142d_u_k2eb5acf4__nm_init() -> Arc<Vec<Tstd_app_Binding>> {
return Arc::new(Vec::<Tstd_app_Binding>::new());
}

pub fn k_ui_demo_view_e51d142d_u_k2eb5acf4() -> Arc<Vec<Tstd_app_Binding>> { __NM_KS.with(|k| __nm_kget(&k.k_ui_demo_view_e51d142d_u_k2eb5acf4, k_ui_demo_view_e51d142d_u_k2eb5acf4__nm_init)) }

struct __nm_Ks {
__nm_c091e86e1dd6ecb1e: std::cell::RefCell<Option<Tstd_app_Command>>,
__nm_c2b99c9a6c24fc188: std::cell::RefCell<Option<Tstd_ui_Role>>,
__nm_c604963935a60f193: std::cell::RefCell<Option<Tstd_ui_Font>>,
__nm_c6f4dceb9c323dc6b: std::cell::RefCell<Option<Tstd_ui_Align>>,
__nm_c91b2d2278884ebad: std::cell::RefCell<Option<Tstd_ui_Align>>,
__nm_ca26d64c4ba35ab51: std::cell::RefCell<Option<Tstd_ui_MenuItem>>,
__nm_cae1395b87290576d: std::cell::RefCell<Option<Tstd_ui_Align>>,
__nm_cc75374be2a7eced7: std::cell::RefCell<Option<Tstd_ui_Font>>,
__nm_cd9d9d1905ee815bb: std::cell::RefCell<Option<Tstd_ui_Key>>,
__nm_t001af81b3a657f43: std::cell::RefCell<Option<Arc<String>>>,
__nm_t0ab3c5f175c5c77a: std::cell::RefCell<Option<Arc<String>>>,
__nm_t1103aeb035fbf55d: std::cell::RefCell<Option<Arc<String>>>,
__nm_t113fb5b69288801e: std::cell::RefCell<Option<Arc<String>>>,
__nm_t1dc429e902aee824: std::cell::RefCell<Option<Arc<String>>>,
__nm_t206e5d4ad0da121e: std::cell::RefCell<Option<Arc<String>>>,
__nm_t211e364326bfd74b: std::cell::RefCell<Option<Arc<String>>>,
__nm_t231b167c89f6c82d: std::cell::RefCell<Option<Arc<String>>>,
__nm_t2c02a2c4ef4261ad: std::cell::RefCell<Option<Arc<String>>>,
__nm_t303d8b1d77262703: std::cell::RefCell<Option<Arc<String>>>,
__nm_t34082ca11cd3d24e: std::cell::RefCell<Option<Arc<String>>>,
__nm_t3776096e9733584b: std::cell::RefCell<Option<Arc<String>>>,
__nm_t3799a3ed7d8e2161: std::cell::RefCell<Option<Arc<String>>>,
__nm_t3ad262e83c12540b: std::cell::RefCell<Option<Arc<String>>>,
__nm_t3e07fb17d6b700f9: std::cell::RefCell<Option<Arc<String>>>,
__nm_t41b871931c367356: std::cell::RefCell<Option<Arc<String>>>,
__nm_t46b672a0dd12ea08: std::cell::RefCell<Option<Arc<String>>>,
__nm_t490aa62b7cfe0b08: std::cell::RefCell<Option<Arc<String>>>,
__nm_t4a498fcf92ec0520: std::cell::RefCell<Option<Arc<String>>>,
__nm_t4ba5035e4332d127: std::cell::RefCell<Option<Arc<String>>>,
__nm_t516cc3f623f2a3a2: std::cell::RefCell<Option<Arc<String>>>,
__nm_t54ed64774ac9301b: std::cell::RefCell<Option<Arc<String>>>,
__nm_t5c5486a2d2f27a33: std::cell::RefCell<Option<Arc<String>>>,
__nm_t605df4f4b4cdcbc1: std::cell::RefCell<Option<Arc<String>>>,
__nm_t60c54875dcad78f2: std::cell::RefCell<Option<Arc<String>>>,
__nm_t6a2d24b8ab41fe12: std::cell::RefCell<Option<Arc<String>>>,
__nm_t6fa830bc8bd3c8b3: std::cell::RefCell<Option<Arc<String>>>,
__nm_t70c74e941181a734: std::cell::RefCell<Option<Arc<String>>>,
__nm_t7b0690bc76490886: std::cell::RefCell<Option<Arc<String>>>,
__nm_t821034be16665bfd: std::cell::RefCell<Option<Arc<String>>>,
__nm_t84357ff24e337898: std::cell::RefCell<Option<Arc<String>>>,
__nm_t89e90bc60e50f122: std::cell::RefCell<Option<Arc<String>>>,
__nm_t95151d61bd33b1e6: std::cell::RefCell<Option<Arc<String>>>,
__nm_t95b33727b0504518: std::cell::RefCell<Option<Arc<String>>>,
__nm_t98c45f609dabb341: std::cell::RefCell<Option<Arc<String>>>,
__nm_t991a18b1bd070677: std::cell::RefCell<Option<Arc<String>>>,
__nm_t993104a0f1c10fff: std::cell::RefCell<Option<Arc<String>>>,
__nm_t9967af701c41e48b: std::cell::RefCell<Option<Arc<String>>>,
__nm_t9ece4a6d885bd7c7: std::cell::RefCell<Option<Arc<String>>>,
__nm_t9ff51a0561b8dc0e: std::cell::RefCell<Option<Arc<String>>>,
__nm_ta60b4412add220dd: std::cell::RefCell<Option<Arc<String>>>,
__nm_ta91a4f5bc35b723f: std::cell::RefCell<Option<Arc<String>>>,
__nm_tb3567205c278791d: std::cell::RefCell<Option<Arc<String>>>,
__nm_tb46c4e122a26c65e: std::cell::RefCell<Option<Arc<String>>>,
__nm_tb53111bab9468bfa: std::cell::RefCell<Option<Arc<String>>>,
__nm_tb6add65c9ccb9da5: std::cell::RefCell<Option<Arc<String>>>,
__nm_tbc88312ff8400cb2: std::cell::RefCell<Option<Arc<String>>>,
__nm_tc6357f8985e81e9a: std::cell::RefCell<Option<Arc<String>>>,
__nm_td553a9aeef666876: std::cell::RefCell<Option<Arc<String>>>,
__nm_tdbf8ec1d6cd223f1: std::cell::RefCell<Option<Arc<String>>>,
__nm_tdc538d65bce0ada3: std::cell::RefCell<Option<Arc<String>>>,
__nm_tde27ae48fd8704af: std::cell::RefCell<Option<Arc<String>>>,
__nm_tdeba40c1ea83b112: std::cell::RefCell<Option<Arc<String>>>,
__nm_te13c2d70770db892: std::cell::RefCell<Option<Arc<String>>>,
__nm_te8b18cd0778a634e: std::cell::RefCell<Option<Arc<String>>>,
__nm_tee1c853fcc48d412: std::cell::RefCell<Option<Arc<String>>>,
__nm_teeb600cab8924170: std::cell::RefCell<Option<Arc<String>>>,
__nm_tf08a4150a5920381: std::cell::RefCell<Option<Arc<String>>>,
__nm_tf58361de42a313ac: std::cell::RefCell<Option<Arc<String>>>,
__nm_tf7c48809faf6ef3e: std::cell::RefCell<Option<Arc<String>>>,
__nm_tfa50e56aef1edacc: std::cell::RefCell<Option<Arc<String>>>,
__nm_tfcfdc6384384ad31: std::cell::RefCell<Option<Arc<String>>>,
__nm_tff1e598e17955ab1: std::cell::RefCell<Option<Arc<String>>>,
k_ui_demo_controls_9217cce0: std::cell::RefCell<Option<Tstd_ui_Controls>>,
k_ui_demo_icons_3046e272: std::cell::RefCell<Option<Tstd_ui_IconPalette>>,
k_ui_demo_icons_3046e272_ka0deddeb: std::cell::RefCell<Option<Arc<Vec<Tstd_ui_Color>>>>,
k_ui_demo_init_fb104201: std::cell::RefCell<Option<Tui_demo_State>>,
k_ui_demo_init_fb104201_k1239eb18: std::cell::RefCell<Option<Tui_demo_State>>,
k_ui_demo_mask_88ac862e: std::cell::RefCell<Option<Tstd_ui_Mask>>,
k_ui_demo_mask_88ac862e_kb6fedae5: std::cell::RefCell<Option<Tstd_ui_Mask>>,
k_ui_demo_menus_b183e2f6: std::cell::RefCell<Option<Arc<Vec<Tstd_ui_Menu>>>>,
k_ui_demo_menus_b183e2f6_k45dd86f4: std::cell::RefCell<Option<Arc<Vec<Tstd_ui_Menu>>>>,
k_ui_demo_menus_b183e2f6_ke93c61c3: std::cell::RefCell<Option<Arc<Vec<Tstd_ui_MenuItem>>>>,
k_ui_demo_out_of_8b8360b5_kfe3c317e: std::cell::RefCell<Option<Arc<Vec<Tstd_app_Command>>>>,
k_ui_demo_step_on_f934d93a_u_k0a0b10d8: std::cell::RefCell<Option<Arc<Vec<Tstd_app_Command>>>>,
k_ui_demo_step_on_f934d93a_u_k22199f6b: std::cell::RefCell<Option<Arc<Vec<Tstd_app_Command>>>>,
k_ui_demo_step_on_f934d93a_u_k7a3ad894: std::cell::RefCell<Option<Arc<Vec<Tstd_app_Command>>>>,
k_ui_demo_step_on_f934d93a_u_kac1efaec: std::cell::RefCell<Option<Arc<Vec<Tstd_app_Command>>>>,
k_ui_demo_step_on_f934d93a_u_kc1c2a7b4: std::cell::RefCell<Option<Arc<Vec<Tstd_app_Command>>>>,
k_ui_demo_style_daaa816d: std::cell::RefCell<Option<Tstd_ui_Style>>,
k_ui_demo_style_daaa816d_k9552a8e1: std::cell::RefCell<Option<Arc<Vec<Tstd_ui_WidgetVisuals>>>>,
k_ui_demo_style_daaa816d_kab9d8764: std::cell::RefCell<Option<Arc<Vec<Tstd_ui_TextStyle>>>>,
k_ui_demo_style_daaa816d_ke348c863: std::cell::RefCell<Option<Tstd_ui_Tooltips>>,
k_ui_demo_view_e51d142d_k39ff6b39: std::cell::RefCell<Option<Arc<Vec<Tstd_ui_Node>>>>,
k_ui_demo_view_e51d142d_k6ad4f435: std::cell::RefCell<Option<Arc<Vec<u32>>>>,
k_ui_demo_view_e51d142d_ked45a962: std::cell::RefCell<Option<Arc<Vec<Tstd_app_Binding>>>>,
k_ui_demo_view_e51d142d_u_k1ade38fa: std::cell::RefCell<Option<Arc<Vec<u32>>>>,
k_ui_demo_view_e51d142d_u_k29006735: std::cell::RefCell<Option<Arc<Vec<Tstd_ui_Node>>>>,
k_ui_demo_view_e51d142d_u_k2eb5acf4: std::cell::RefCell<Option<Arc<Vec<Tstd_app_Binding>>>>,
}
thread_local! { static __NM_KS: __nm_Ks = const { __nm_Ks { __nm_c091e86e1dd6ecb1e: std::cell::RefCell::new(None), __nm_c2b99c9a6c24fc188: std::cell::RefCell::new(None), __nm_c604963935a60f193: std::cell::RefCell::new(None), __nm_c6f4dceb9c323dc6b: std::cell::RefCell::new(None), __nm_c91b2d2278884ebad: std::cell::RefCell::new(None), __nm_ca26d64c4ba35ab51: std::cell::RefCell::new(None), __nm_cae1395b87290576d: std::cell::RefCell::new(None), __nm_cc75374be2a7eced7: std::cell::RefCell::new(None), __nm_cd9d9d1905ee815bb: std::cell::RefCell::new(None), __nm_t001af81b3a657f43: std::cell::RefCell::new(None), __nm_t0ab3c5f175c5c77a: std::cell::RefCell::new(None), __nm_t1103aeb035fbf55d: std::cell::RefCell::new(None), __nm_t113fb5b69288801e: std::cell::RefCell::new(None), __nm_t1dc429e902aee824: std::cell::RefCell::new(None), __nm_t206e5d4ad0da121e: std::cell::RefCell::new(None), __nm_t211e364326bfd74b: std::cell::RefCell::new(None), __nm_t231b167c89f6c82d: std::cell::RefCell::new(None), __nm_t2c02a2c4ef4261ad: std::cell::RefCell::new(None), __nm_t303d8b1d77262703: std::cell::RefCell::new(None), __nm_t34082ca11cd3d24e: std::cell::RefCell::new(None), __nm_t3776096e9733584b: std::cell::RefCell::new(None), __nm_t3799a3ed7d8e2161: std::cell::RefCell::new(None), __nm_t3ad262e83c12540b: std::cell::RefCell::new(None), __nm_t3e07fb17d6b700f9: std::cell::RefCell::new(None), __nm_t41b871931c367356: std::cell::RefCell::new(None), __nm_t46b672a0dd12ea08: std::cell::RefCell::new(None), __nm_t490aa62b7cfe0b08: std::cell::RefCell::new(None), __nm_t4a498fcf92ec0520: std::cell::RefCell::new(None), __nm_t4ba5035e4332d127: std::cell::RefCell::new(None), __nm_t516cc3f623f2a3a2: std::cell::RefCell::new(None), __nm_t54ed64774ac9301b: std::cell::RefCell::new(None), __nm_t5c5486a2d2f27a33: std::cell::RefCell::new(None), __nm_t605df4f4b4cdcbc1: std::cell::RefCell::new(None), __nm_t60c54875dcad78f2: std::cell::RefCell::new(None), __nm_t6a2d24b8ab41fe12: std::cell::RefCell::new(None), __nm_t6fa830bc8bd3c8b3: std::cell::RefCell::new(None), __nm_t70c74e941181a734: std::cell::RefCell::new(None), __nm_t7b0690bc76490886: std::cell::RefCell::new(None), __nm_t821034be16665bfd: std::cell::RefCell::new(None), __nm_t84357ff24e337898: std::cell::RefCell::new(None), __nm_t89e90bc60e50f122: std::cell::RefCell::new(None), __nm_t95151d61bd33b1e6: std::cell::RefCell::new(None), __nm_t95b33727b0504518: std::cell::RefCell::new(None), __nm_t98c45f609dabb341: std::cell::RefCell::new(None), __nm_t991a18b1bd070677: std::cell::RefCell::new(None), __nm_t993104a0f1c10fff: std::cell::RefCell::new(None), __nm_t9967af701c41e48b: std::cell::RefCell::new(None), __nm_t9ece4a6d885bd7c7: std::cell::RefCell::new(None), __nm_t9ff51a0561b8dc0e: std::cell::RefCell::new(None), __nm_ta60b4412add220dd: std::cell::RefCell::new(None), __nm_ta91a4f5bc35b723f: std::cell::RefCell::new(None), __nm_tb3567205c278791d: std::cell::RefCell::new(None), __nm_tb46c4e122a26c65e: std::cell::RefCell::new(None), __nm_tb53111bab9468bfa: std::cell::RefCell::new(None), __nm_tb6add65c9ccb9da5: std::cell::RefCell::new(None), __nm_tbc88312ff8400cb2: std::cell::RefCell::new(None), __nm_tc6357f8985e81e9a: std::cell::RefCell::new(None), __nm_td553a9aeef666876: std::cell::RefCell::new(None), __nm_tdbf8ec1d6cd223f1: std::cell::RefCell::new(None), __nm_tdc538d65bce0ada3: std::cell::RefCell::new(None), __nm_tde27ae48fd8704af: std::cell::RefCell::new(None), __nm_tdeba40c1ea83b112: std::cell::RefCell::new(None), __nm_te13c2d70770db892: std::cell::RefCell::new(None), __nm_te8b18cd0778a634e: std::cell::RefCell::new(None), __nm_tee1c853fcc48d412: std::cell::RefCell::new(None), __nm_teeb600cab8924170: std::cell::RefCell::new(None), __nm_tf08a4150a5920381: std::cell::RefCell::new(None), __nm_tf58361de42a313ac: std::cell::RefCell::new(None), __nm_tf7c48809faf6ef3e: std::cell::RefCell::new(None), __nm_tfa50e56aef1edacc: std::cell::RefCell::new(None), __nm_tfcfdc6384384ad31: std::cell::RefCell::new(None), __nm_tff1e598e17955ab1: std::cell::RefCell::new(None), k_ui_demo_controls_9217cce0: std::cell::RefCell::new(None), k_ui_demo_icons_3046e272: std::cell::RefCell::new(None), k_ui_demo_icons_3046e272_ka0deddeb: std::cell::RefCell::new(None), k_ui_demo_init_fb104201: std::cell::RefCell::new(None), k_ui_demo_init_fb104201_k1239eb18: std::cell::RefCell::new(None), k_ui_demo_mask_88ac862e: std::cell::RefCell::new(None), k_ui_demo_mask_88ac862e_kb6fedae5: std::cell::RefCell::new(None), k_ui_demo_menus_b183e2f6: std::cell::RefCell::new(None), k_ui_demo_menus_b183e2f6_k45dd86f4: std::cell::RefCell::new(None), k_ui_demo_menus_b183e2f6_ke93c61c3: std::cell::RefCell::new(None), k_ui_demo_out_of_8b8360b5_kfe3c317e: std::cell::RefCell::new(None), k_ui_demo_step_on_f934d93a_u_k0a0b10d8: std::cell::RefCell::new(None), k_ui_demo_step_on_f934d93a_u_k22199f6b: std::cell::RefCell::new(None), k_ui_demo_step_on_f934d93a_u_k7a3ad894: std::cell::RefCell::new(None), k_ui_demo_step_on_f934d93a_u_kac1efaec: std::cell::RefCell::new(None), k_ui_demo_step_on_f934d93a_u_kc1c2a7b4: std::cell::RefCell::new(None), k_ui_demo_style_daaa816d: std::cell::RefCell::new(None), k_ui_demo_style_daaa816d_k9552a8e1: std::cell::RefCell::new(None), k_ui_demo_style_daaa816d_kab9d8764: std::cell::RefCell::new(None), k_ui_demo_style_daaa816d_ke348c863: std::cell::RefCell::new(None), k_ui_demo_view_e51d142d_k39ff6b39: std::cell::RefCell::new(None), k_ui_demo_view_e51d142d_k6ad4f435: std::cell::RefCell::new(None), k_ui_demo_view_e51d142d_ked45a962: std::cell::RefCell::new(None), k_ui_demo_view_e51d142d_u_k1ade38fa: std::cell::RefCell::new(None), k_ui_demo_view_e51d142d_u_k29006735: std::cell::RefCell::new(None), k_ui_demo_view_e51d142d_u_k2eb5acf4: std::cell::RefCell::new(None), } }; }
#[inline]
fn __nm_c091e86e1dd6ecb1e() -> Tstd_app_Command { __NM_KS.with(|k| __nm_kget(&k.__nm_c091e86e1dd6ecb1e, || Tstd_app_Command { v: Arc::new(__nm_Tstd_app_Command::C7) })) }
#[inline]
fn __nm_c2b99c9a6c24fc188() -> Tstd_ui_Role { __NM_KS.with(|k| __nm_kget(&k.__nm_c2b99c9a6c24fc188, || Tstd_ui_Role { v: Arc::new(__nm_Tstd_ui_Role::C0) })) }
#[inline]
fn __nm_c604963935a60f193() -> Tstd_ui_Font { __NM_KS.with(|k| __nm_kget(&k.__nm_c604963935a60f193, || Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C1) })) }
#[inline]
fn __nm_c6f4dceb9c323dc6b() -> Tstd_ui_Align { __NM_KS.with(|k| __nm_kget(&k.__nm_c6f4dceb9c323dc6b, || Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C2) })) }
#[inline]
fn __nm_c91b2d2278884ebad() -> Tstd_ui_Align { __NM_KS.with(|k| __nm_kget(&k.__nm_c91b2d2278884ebad, || Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C1) })) }
#[inline]
fn __nm_ca26d64c4ba35ab51() -> Tstd_ui_MenuItem { __NM_KS.with(|k| __nm_kget(&k.__nm_ca26d64c4ba35ab51, || Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C1) })) }
#[inline]
fn __nm_cae1395b87290576d() -> Tstd_ui_Align { __NM_KS.with(|k| __nm_kget(&k.__nm_cae1395b87290576d, || Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) })) }
#[inline]
fn __nm_cc75374be2a7eced7() -> Tstd_ui_Font { __NM_KS.with(|k| __nm_kget(&k.__nm_cc75374be2a7eced7, || Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) })) }
#[inline]
fn __nm_cd9d9d1905ee815bb() -> Tstd_ui_Key { __NM_KS.with(|k| __nm_kget(&k.__nm_cd9d9d1905ee815bb, || Tstd_ui_Key { v: Arc::new(__nm_Tstd_ui_Key::C0) })) }
#[inline]
fn __nm_t001af81b3a657f43() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_t001af81b3a657f43, || Arc::new(String::from("file")))) }
#[inline]
fn __nm_t0ab3c5f175c5c77a() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_t0ab3c5f175c5c77a, || Arc::new(String::from("Name: ")))) }
#[inline]
fn __nm_t1103aeb035fbf55d() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_t1103aeb035fbf55d, || Arc::new(String::from("This text is wider than its clip rectangle and is cut at the edge")))) }
#[inline]
fn __nm_t113fb5b69288801e() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_t113fb5b69288801e, || Arc::new(String::from("Name")))) }
#[inline]
fn __nm_t1dc429e902aee824() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_t1dc429e902aee824, || Arc::new(String::from("quit")))) }
#[inline]
fn __nm_t206e5d4ad0da121e() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_t206e5d4ad0da121e, || Arc::new(String::from("Disabled button")))) }
#[inline]
fn __nm_t211e364326bfd74b() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_t211e364326bfd74b, || Arc::new(String::from("Disabled")))) }
#[inline]
fn __nm_t231b167c89f6c82d() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_t231b167c89f6c82d, || Arc::new(String::from("Recent")))) }
#[inline]
fn __nm_t2c02a2c4ef4261ad() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_t2c02a2c4ef4261ad, || Arc::new(String::from("Button")))) }
#[inline]
fn __nm_t303d8b1d77262703() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_t303d8b1d77262703, || Arc::new(String::from("Ctrl++")))) }
#[inline]
fn __nm_t34082ca11cd3d24e() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_t34082ca11cd3d24e, || Arc::new(String::from("write-file")))) }
#[inline]
fn __nm_t3776096e9733584b() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_t3776096e9733584b, || Arc::new(String::from("")))) }
#[inline]
fn __nm_t3799a3ed7d8e2161() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_t3799a3ed7d8e2161, || Arc::new(String::from("Second (disabled)")))) }
#[inline]
fn __nm_t3ad262e83c12540b() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_t3ad262e83c12540b, || Arc::new(String::from("zoom-in")))) }
#[inline]
fn __nm_t3e07fb17d6b700f9() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_t3e07fb17d6b700f9, || Arc::new(String::from("recent")))) }
#[inline]
fn __nm_t41b871931c367356() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_t41b871931c367356, || Arc::new(String::from("https://example.org/noema")))) }
#[inline]
fn __nm_t46b672a0dd12ea08() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_t46b672a0dd12ea08, || Arc::new(String::from("Small")))) }
#[inline]
fn __nm_t490aa62b7cfe0b08() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_t490aa62b7cfe0b08, || Arc::new(String::from(", menu picks ")))) }
#[inline]
fn __nm_t4a498fcf92ec0520() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_t4a498fcf92ec0520, || Arc::new(String::from("Count")))) }
#[inline]
fn __nm_t4ba5035e4332d127() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_t4ba5035e4332d127, || Arc::new(String::from("Heading")))) }
#[inline]
fn __nm_t516cc3f623f2a3a2() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_t516cc3f623f2a3a2, || Arc::new(String::from("Caption")))) }
#[inline]
fn __nm_t54ed64774ac9301b() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_t54ed64774ac9301b, || Arc::new(String::from("Clicks ")))) }
#[inline]
fn __nm_t5c5486a2d2f27a33() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_t5c5486a2d2f27a33, || Arc::new(String::from("*.txt")))) }
#[inline]
fn __nm_t605df4f4b4cdcbc1() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_t605df4f4b4cdcbc1, || Arc::new(String::from("View")))) }
#[inline]
fn __nm_t60c54875dcad78f2() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_t60c54875dcad78f2, || Arc::new(String::from("Noema UI demo")))) }
#[inline]
fn __nm_t6a2d24b8ab41fe12() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_t6a2d24b8ab41fe12, || Arc::new(String::from("open-url")))) }
#[inline]
fn __nm_t6fa830bc8bd3c8b3() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_t6fa830bc8bd3c8b3, || Arc::new(String::from("pixels")))) }
#[inline]
fn __nm_t70c74e941181a734() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_t70c74e941181a734, || Arc::new(String::from("Ctrl+-")))) }
#[inline]
fn __nm_t7b0690bc76490886() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_t7b0690bc76490886, || Arc::new(String::from("disabled")))) }
#[inline]
fn __nm_t821034be16665bfd() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_t821034be16665bfd, || Arc::new(String::from("Count clicks")))) }
#[inline]
fn __nm_t84357ff24e337898() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_t84357ff24e337898, || Arc::new(String::from("Ctrl+Q")))) }
#[inline]
fn __nm_t89e90bc60e50f122() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_t89e90bc60e50f122, || Arc::new(String::from("app-files/note.txt")))) }
#[inline]
fn __nm_t95151d61bd33b1e6() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_t95151d61bd33b1e6, || Arc::new(String::from("view")))) }
#[inline]
fn __nm_t95b33727b0504518() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_t95b33727b0504518, || Arc::new(String::from("Zoom in")))) }
#[inline]
fn __nm_t98c45f609dabb341() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_t98c45f609dabb341, || Arc::new(String::from("Amount")))) }
#[inline]
fn __nm_t991a18b1bd070677() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_t991a18b1bd070677, || Arc::new(String::from("count")))) }
#[inline]
fn __nm_t993104a0f1c10fff() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_t993104a0f1c10fff, || Arc::new(String::from("Pick file")))) }
#[inline]
fn __nm_t9967af701c41e48b() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_t9967af701c41e48b, || Arc::new(String::from("Pixels")))) }
#[inline]
fn __nm_t9ece4a6d885bd7c7() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_t9ece4a6d885bd7c7, || Arc::new(String::from("Right aligned caption")))) }
#[inline]
fn __nm_t9ff51a0561b8dc0e() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_t9ff51a0561b8dc0e, || Arc::new(String::from("Zoom out")))) }
#[inline]
fn __nm_ta60b4412add220dd() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_ta60b4412add220dd, || Arc::new(String::from("Monospace")))) }
#[inline]
fn __nm_ta91a4f5bc35b723f() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_ta91a4f5bc35b723f, || Arc::new(String::from("Write file")))) }
#[inline]
fn __nm_tb3567205c278791d() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_tb3567205c278791d, || Arc::new(String::from("name")))) }
#[inline]
fn __nm_tb46c4e122a26c65e() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_tb46c4e122a26c65e, || Arc::new(String::from(", window ")))) }
#[inline]
fn __nm_tb53111bab9468bfa() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_tb53111bab9468bfa, || Arc::new(String::from("File")))) }
#[inline]
fn __nm_tb6add65c9ccb9da5() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_tb6add65c9ccb9da5, || Arc::new(String::from("menu: count")))) }
#[inline]
fn __nm_tbc88312ff8400cb2() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_tbc88312ff8400cb2, || Arc::new(String::from("amount")))) }
#[inline]
fn __nm_tc6357f8985e81e9a() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_tc6357f8985e81e9a, || Arc::new(String::from("Centered text")))) }
#[inline]
fn __nm_td553a9aeef666876() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_td553a9aeef666876, || Arc::new(String::from("pick-file")))) }
#[inline]
fn __nm_tdbf8ec1d6cd223f1() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_tdbf8ec1d6cd223f1, || Arc::new(String::from("Quit")))) }
#[inline]
fn __nm_tdc538d65bce0ada3() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_tdc538d65bce0ada3, || Arc::new(String::from("zoom-out")))) }
#[inline]
fn __nm_tde27ae48fd8704af() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_tde27ae48fd8704af, || Arc::new(String::from(" x ")))) }
#[inline]
fn __nm_tdeba40c1ea83b112() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_tdeba40c1ea83b112, || Arc::new(String::from("Body")))) }
#[inline]
fn __nm_te13c2d70770db892() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_te13c2d70770db892, || Arc::new(String::from("Click me")))) }
#[inline]
fn __nm_te8b18cd0778a634e() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_te8b18cd0778a634e, || Arc::new(String::from("Icon button")))) }
#[inline]
fn __nm_tee1c853fcc48d412() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_tee1c853fcc48d412, || Arc::new(String::from("Noema")))) }
#[inline]
fn __nm_teeb600cab8924170() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_teeb600cab8924170, || Arc::new(String::from("F1")))) }
#[inline]
fn __nm_tf08a4150a5920381() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_tf08a4150a5920381, || Arc::new(String::from("second")))) }
#[inline]
fn __nm_tf58361de42a313ac() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_tf58361de42a313ac, || Arc::new(String::from("icon")))) }
#[inline]
fn __nm_tf7c48809faf6ef3e() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_tf7c48809faf6ef3e, || Arc::new(String::from("Ctrl+K")))) }
#[inline]
fn __nm_tfa50e56aef1edacc() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_tfa50e56aef1edacc, || Arc::new(String::from("first")))) }
#[inline]
fn __nm_tfcfdc6384384ad31() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_tfcfdc6384384ad31, || Arc::new(String::from("Open URL")))) }
#[inline]
fn __nm_tff1e598e17955ab1() -> Arc<String> { __NM_KS.with(|k| __nm_kget(&k.__nm_tff1e598e17955ab1, || Arc::new(String::from("First")))) }

