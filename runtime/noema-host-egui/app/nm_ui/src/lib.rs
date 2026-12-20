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
let mut t_0: Tstd_ui_Key = Tstd_ui_Key::__nm_zero();
let mut t_1: Tstd_ui_Role = Tstd_ui_Role::__nm_zero();
t_0 = k_ui_demo_at_54894e62_u_kc506358f();
t_1 = k_ui_demo_at_54894e62_u_k168ac701();
return Tstd_ui_At { f_0: a0, f_1: t_0, f_2: t_1, f_3: a1 };
}

fn k_ui_demo_at_54894e62_u_k168ac701__nm_init() -> Tstd_ui_Role {
return Tstd_ui_Role { v: Arc::new(__nm_Tstd_ui_Role::C0) };
}

pub fn k_ui_demo_at_54894e62_u_k168ac701() -> Tstd_ui_Role { __nm_konst(13012764892606124351u64, "k_ui_demo_at_54894e62_u_k168ac701", k_ui_demo_at_54894e62_u_k168ac701__nm_init) }

fn k_ui_demo_at_54894e62_u_kc506358f__nm_init() -> Tstd_ui_Key {
return Tstd_ui_Key { v: Arc::new(__nm_Tstd_ui_Key::C0) };
}

pub fn k_ui_demo_at_54894e62_u_kc506358f() -> Tstd_ui_Key { __nm_konst(8071963644485336615u64, "k_ui_demo_at_54894e62_u_kc506358f", k_ui_demo_at_54894e62_u_kc506358f__nm_init) }

pub fn k_ui_demo_btn_f9d8f3ec_u(mut a0: Tstd_ui_At, mut a1: i32, mut a2: Arc<String>) -> Tstd_ui_Node {
let mut t_0: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_1: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_2: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_3: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_4: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_5: Arc<String> = Arc::new(String::new());
let mut t_6: Arc<String> = Arc::new(String::new());
t_0 = k_ui_demo_rc_e68d1485_u(a1, (372u32 as i32), (150u32 as i32), (34u32 as i32));
t_1 = k_ui_demo_label_mk_47dd91ec(a2.clone());
t_2 = k_ui_demo_btn_f9d8f3ec_u_k62ff9be0();
t_3 = k_ui_demo_col_f526d72f_u(240u8, 244u8, 250u8, 255u8);
t_4 = Tstd_ui_Text { f_0: a2, f_1: f64::from_bits(4624633867356078080u64), f_2: t_2, f_3: t_3 };
t_5 = k_ui_demo_btn_f9d8f3ec_u_kfae54e8e();
t_6 = k_ui_demo_btn_f9d8f3ec_u_kfae54e8e();
return Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C4(a0, t_0, t_1, t_4, 1u8, 0u8, t_5, t_6)) };
}

fn k_ui_demo_btn_f9d8f3ec_u_k62ff9be0__nm_init() -> Tstd_ui_Font {
return Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
}

pub fn k_ui_demo_btn_f9d8f3ec_u_k62ff9be0() -> Tstd_ui_Font { __nm_konst(3097291855834679166u64, "k_ui_demo_btn_f9d8f3ec_u_k62ff9be0", k_ui_demo_btn_f9d8f3ec_u_k62ff9be0__nm_init) }

fn k_ui_demo_btn_f9d8f3ec_u_kfae54e8e__nm_init() -> Arc<String> {
return Arc::new(String::new());
}

pub fn k_ui_demo_btn_f9d8f3ec_u_kfae54e8e() -> Arc<String> { __nm_konst(6558518079378727165u64, "k_ui_demo_btn_f9d8f3ec_u_kfae54e8e", k_ui_demo_btn_f9d8f3ec_u_kfae54e8e__nm_init) }

pub fn k_ui_demo_cat_67cf33ca_u(mut a0: Arc<String>, mut a1: Arc<String>) -> Arc<String> {
return __nm_cat(a0, &*{a1});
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

pub fn k_ui_demo_controls_9217cce0() -> Tstd_ui_Controls { __nm_konst(5192672938542531855u64, "k_ui_demo_controls_9217cce0", k_ui_demo_controls_9217cce0__nm_init) }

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

pub fn k_ui_demo_icons_3046e272() -> Tstd_ui_IconPalette { __nm_konst(4836529742729408410u64, "k_ui_demo_icons_3046e272", k_ui_demo_icons_3046e272__nm_init) }

fn k_ui_demo_icons_3046e272_ka0deddeb__nm_init() -> Arc<Vec<Tstd_ui_Color>> {
return Arc::new(Vec::<Tstd_ui_Color>::new());
}

pub fn k_ui_demo_icons_3046e272_ka0deddeb() -> Arc<Vec<Tstd_ui_Color>> { __nm_konst(1346179470902180935u64, "k_ui_demo_icons_3046e272_ka0deddeb", k_ui_demo_icons_3046e272_ka0deddeb__nm_init) }

fn k_ui_demo_init_fb104201__nm_init() -> Tui_demo_State {
return k_ui_demo_init_fb104201_k1239eb18();
}

pub fn k_ui_demo_init_fb104201() -> Tui_demo_State { __nm_konst(8956212379383997306u64, "k_ui_demo_init_fb104201", k_ui_demo_init_fb104201__nm_init) }

fn k_ui_demo_init_fb104201_k1239eb18__nm_init() -> Tui_demo_State {
let mut t_0: Big = Big::default();
let mut t_1: Big = Big::default();
let mut t_2: Big = Big::default();
t_0 = Big::S(0i64);
t_1 = Big::S(0i64);
t_2 = Big::S(0i64);
return Tui_demo_State { f_0: t_0, f_1: (7u64 as i64), f_2: Arc::new(String::from("Noema")), f_3: t_1, f_4: t_2 };
}

pub fn k_ui_demo_init_fb104201_k1239eb18() -> Tui_demo_State { __nm_konst(3445503407886763089u64, "k_ui_demo_init_fb104201_k1239eb18", k_ui_demo_init_fb104201_k1239eb18__nm_init) }

pub fn k_ui_demo_label_mk_47dd91ec(mut a0: Arc<String>) -> Tstd_ui_Label {
let mut t_0: Big = Big::default();
let mut t_1: Big = Big::default();
let mut t_2: u8 = 0u8;
let mut t_3: Big = Big::default();
let mut t_4: Big = Big::default();
let mut t_5: Big = Big::default();
let mut t_6: Big = Big::default();
let mut t_7: Big = Big::default();
let mut t_8: u64 = 0u64;
let mut t_9: Arc<String> = Arc::new(String::new());
t_0 = Big::S(0i64);
t_1 = __nm_bofu(((__nm_sblen(&*{a0.clone()})) as u128));
if (((__nm_blt(t_0.clone(), Big::S(0i64))) | (__nm_ble(t_1, t_0.clone())))) != 0 {
__nm_fail("ui.demo.label.mk", &*{Arc::new(String::from("str.byteAt: index out of range"))});
} else {
}
t_2 = __nm_sbat(&*{a0.clone()}, ((__nm_btos(t_0)) as u64));
t_3 = Big::S(1i64);
t_4 = __nm_bofu(((__nm_sblen(&*{a0.clone()})) as u128));
t_5 = Big::S(1i64);
t_6 = __nm_bsub(t_4, t_5);
t_7 = __nm_bofu(((__nm_sblen(&*{a0.clone()})) as u128));
if (((__nm_blt(t_3.clone(), Big::S(0i64))) | (((__nm_blt(t_6.clone(), Big::S(0i64))) | (((__nm_blt(t_7.clone(), t_3.clone())) | (__nm_blt(__nm_bsub(t_7.clone(), t_3.clone()), t_6.clone())))))))) != 0 {
__nm_fail("ui.demo.label.mk", &*{Arc::new(String::from("str.slice: range out of bounds"))});
} else {
}
t_8 = (((__nm_btos(t_3.clone())) as u64)).wrapping_add(((__nm_btos(t_6.clone())) as u64));
if ((((((__nm_sbound(&*{a0.clone()}, ((__nm_btos(t_3.clone())) as u64))) == (0u8)) as u8)) | ((((__nm_sbound(&*{a0.clone()}, t_8)) == (0u8)) as u8)))) != 0 {
__nm_fail("ui.demo.label.mk", &*{Arc::new(String::from("str.slice: not on character boundaries"))});
} else {
}
t_9 = __nm_sslice(&*{a0}, ((__nm_btos(t_3)) as u64), ((__nm_btos(t_6)) as u64));
return Tstd_ui_Label { f_0: t_2, f_1: t_9 };
}

fn k_ui_demo_mask_88ac862e__nm_init() -> Tstd_ui_Mask {
return k_ui_demo_mask_88ac862e_kb6fedae5();
}

pub fn k_ui_demo_mask_88ac862e() -> Tstd_ui_Mask { __nm_konst(15708341629021443456u64, "k_ui_demo_mask_88ac862e", k_ui_demo_mask_88ac862e__nm_init) }

fn k_ui_demo_mask_88ac862e_kb6fedae5__nm_init() -> Tstd_ui_Mask {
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

pub fn k_ui_demo_mask_88ac862e_kb6fedae5() -> Tstd_ui_Mask { __nm_konst(7683236588477425287u64, "k_ui_demo_mask_88ac862e_kb6fedae5", k_ui_demo_mask_88ac862e_kb6fedae5__nm_init) }

fn k_ui_demo_menus_b183e2f6__nm_init() -> Arc<Vec<Tstd_ui_Menu>> {
let mut t_0: Arc<Vec<Tstd_ui_Menu>> = Arc::new(Vec::new());
let mut t_1: Arc<String> = Arc::new(String::new());
let mut t_2: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_3: Arc<String> = Arc::new(String::new());
let mut t_4: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_5: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_6: Arc<String> = Arc::new(String::new());
let mut t_7: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_8: Tstd_ui_At = Tstd_ui_At::__nm_zero();
let mut t_9: Arc<String> = Arc::new(String::new());
let mut t_10: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_11: Arc<String> = Arc::new(String::new());
let mut t_12: Arc<String> = Arc::new(String::new());
let mut t_13: Arc<String> = Arc::new(String::new());
let mut t_14: Tstd_ui_MenuItem = Tstd_ui_MenuItem::__nm_zero();
let mut t_15: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_16: Arc<String> = Arc::new(String::new());
let mut t_17: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_18: Arc<String> = Arc::new(String::new());
let mut t_19: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_20: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_21: Arc<String> = Arc::new(String::new());
let mut t_22: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_23: Tstd_ui_At = Tstd_ui_At::__nm_zero();
let mut t_24: Arc<String> = Arc::new(String::new());
let mut t_25: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_26: Arc<String> = Arc::new(String::new());
let mut t_27: Arc<String> = Arc::new(String::new());
let mut t_28: Arc<String> = Arc::new(String::new());
let mut t_29: Tstd_ui_MenuItem = Tstd_ui_MenuItem::__nm_zero();
let mut t_30: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_31: Arc<String> = Arc::new(String::new());
let mut t_32: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_33: Tstd_ui_At = Tstd_ui_At::__nm_zero();
let mut t_34: Arc<String> = Arc::new(String::new());
let mut t_35: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_36: Arc<String> = Arc::new(String::new());
let mut t_37: Arc<String> = Arc::new(String::new());
let mut t_38: Arc<String> = Arc::new(String::new());
let mut t_39: Tstd_ui_MenuItem = Tstd_ui_MenuItem::__nm_zero();
let mut t_40: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_41: Arc<String> = Arc::new(String::new());
let mut t_42: Arc<String> = Arc::new(String::new());
let mut t_43: Tstd_ui_MenuItem = Tstd_ui_MenuItem::__nm_zero();
let mut t_44: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_45: Tstd_ui_MenuItem = Tstd_ui_MenuItem::__nm_zero();
let mut t_46: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_47: Arc<String> = Arc::new(String::new());
let mut t_48: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_49: Tstd_ui_At = Tstd_ui_At::__nm_zero();
let mut t_50: Arc<String> = Arc::new(String::new());
let mut t_51: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_52: Arc<String> = Arc::new(String::new());
let mut t_53: Arc<String> = Arc::new(String::new());
let mut t_54: Arc<String> = Arc::new(String::new());
let mut t_55: Tstd_ui_MenuItem = Tstd_ui_MenuItem::__nm_zero();
let mut t_56: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_57: Arc<String> = Arc::new(String::new());
let mut t_58: Arc<String> = Arc::new(String::new());
let mut t_59: Tstd_ui_Menu = Tstd_ui_Menu::__nm_zero();
let mut t_60: Arc<Vec<Tstd_ui_Menu>> = Arc::new(Vec::new());
let mut t_61: Arc<String> = Arc::new(String::new());
let mut t_62: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_63: Arc<String> = Arc::new(String::new());
let mut t_64: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_65: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_66: Arc<String> = Arc::new(String::new());
let mut t_67: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_68: Tstd_ui_At = Tstd_ui_At::__nm_zero();
let mut t_69: Arc<String> = Arc::new(String::new());
let mut t_70: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_71: Arc<String> = Arc::new(String::new());
let mut t_72: Arc<String> = Arc::new(String::new());
let mut t_73: Arc<String> = Arc::new(String::new());
let mut t_74: Tstd_ui_MenuItem = Tstd_ui_MenuItem::__nm_zero();
let mut t_75: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_76: Arc<String> = Arc::new(String::new());
let mut t_77: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_78: Tstd_ui_At = Tstd_ui_At::__nm_zero();
let mut t_79: Arc<String> = Arc::new(String::new());
let mut t_80: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_81: Arc<String> = Arc::new(String::new());
let mut t_82: Arc<String> = Arc::new(String::new());
let mut t_83: Arc<String> = Arc::new(String::new());
let mut t_84: Tstd_ui_MenuItem = Tstd_ui_MenuItem::__nm_zero();
let mut t_85: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_86: Arc<String> = Arc::new(String::new());
let mut t_87: Arc<String> = Arc::new(String::new());
let mut t_88: Tstd_ui_Menu = Tstd_ui_Menu::__nm_zero();
t_0 = k_ui_demo_menus_b183e2f6_k45dd86f4();
t_1 = k_ui_demo_menus_b183e2f6_k0c0eb6b0();
t_2 = k_std_ui_name_4afe3c10(t_1);
t_3 = k_ui_demo_menus_b183e2f6_k01827c6c();
t_4 = k_ui_demo_label_mk_47dd91ec(t_3);
t_5 = k_ui_demo_menus_b183e2f6_ke93c61c3();
t_6 = k_ui_demo_menus_b183e2f6_kb4efd76d();
t_7 = k_std_ui_name_4afe3c10(t_6);
t_8 = k_ui_demo_at_54894e62_u(t_7, 10u32);
t_9 = k_ui_demo_menus_b183e2f6_k1d84e11b();
t_10 = k_ui_demo_label_mk_47dd91ec(t_9);
t_11 = k_ui_demo_menus_b183e2f6_k5c7560f3();
t_12 = k_ui_demo_menus_b183e2f6_ka3098d98();
t_13 = k_ui_demo_menus_b183e2f6_ka3098d98();
t_14 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(t_8, t_10, t_11, 1u8, 0u8, t_12, t_13)) };
t_15 = { let mut __t = t_5; let __v = t_14; __nm_push("ui.demo.menus", &mut __t, __v); __t };
t_16 = k_ui_demo_menus_b183e2f6_k38d081be();
t_17 = k_std_ui_name_4afe3c10(t_16);
t_18 = k_ui_demo_menus_b183e2f6_ka946f2ff();
t_19 = k_ui_demo_label_mk_47dd91ec(t_18);
t_20 = k_ui_demo_menus_b183e2f6_ke93c61c3();
t_21 = k_ui_demo_menus_b183e2f6_kfe3db162();
t_22 = k_std_ui_name_4afe3c10(t_21);
t_23 = k_ui_demo_at_54894e62_u(t_22, 11u32);
t_24 = k_ui_demo_menus_b183e2f6_k317edaf6();
t_25 = k_ui_demo_label_mk_47dd91ec(t_24);
t_26 = k_ui_demo_menus_b183e2f6_ka3098d98();
t_27 = k_ui_demo_menus_b183e2f6_ka3098d98();
t_28 = k_ui_demo_menus_b183e2f6_ka3098d98();
t_29 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(t_23, t_25, t_26, 1u8, 1u8, t_27, t_28)) };
t_30 = { let mut __t = t_20; let __v = t_29; __nm_push("ui.demo.menus", &mut __t, __v); __t };
t_31 = k_ui_demo_menus_b183e2f6_k450988bf();
t_32 = k_std_ui_name_4afe3c10(t_31);
t_33 = k_ui_demo_at_54894e62_u(t_32, 12u32);
t_34 = k_ui_demo_menus_b183e2f6_k820b42de();
t_35 = k_ui_demo_label_mk_47dd91ec(t_34);
t_36 = k_ui_demo_menus_b183e2f6_ka3098d98();
t_37 = k_ui_demo_menus_b183e2f6_ka3098d98();
t_38 = k_ui_demo_menus_b183e2f6_ka3098d98();
t_39 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(t_33, t_35, t_36, 0u8, 0u8, t_37, t_38)) };
t_40 = { let mut __t = t_30; let __v = t_39; __nm_push("ui.demo.menus", &mut __t, __v); __t };
t_41 = k_ui_demo_menus_b183e2f6_ka3098d98();
t_42 = k_ui_demo_menus_b183e2f6_ka3098d98();
t_43 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C2(t_17, t_19, t_40, t_41, t_42)) };
t_44 = { let mut __t = t_15; let __v = t_43; __nm_push("ui.demo.menus", &mut __t, __v); __t };
t_45 = k_ui_demo_menus_b183e2f6_k9438acdd();
t_46 = { let mut __t = t_44; let __v = t_45; __nm_push("ui.demo.menus", &mut __t, __v); __t };
t_47 = k_ui_demo_menus_b183e2f6_k754ca791();
t_48 = k_std_ui_name_4afe3c10(t_47);
t_49 = k_ui_demo_at_54894e62_u(t_48, 13u32);
t_50 = k_ui_demo_menus_b183e2f6_k26cf90aa();
t_51 = k_ui_demo_label_mk_47dd91ec(t_50);
t_52 = k_ui_demo_menus_b183e2f6_ke87d2256();
t_53 = k_ui_demo_menus_b183e2f6_ka3098d98();
t_54 = k_ui_demo_menus_b183e2f6_ka3098d98();
t_55 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(t_49, t_51, t_52, 1u8, 0u8, t_53, t_54)) };
t_56 = { let mut __t = t_46; let __v = t_55; __nm_push("ui.demo.menus", &mut __t, __v); __t };
t_57 = k_ui_demo_menus_b183e2f6_ka3098d98();
t_58 = k_ui_demo_menus_b183e2f6_ka3098d98();
t_59 = Tstd_ui_Menu { f_0: t_2, f_1: t_4, f_2: t_56, f_3: t_57, f_4: t_58 };
t_60 = { let mut __t = t_0; let __v = t_59; __nm_push("ui.demo.menus", &mut __t, __v); __t };
t_61 = k_ui_demo_menus_b183e2f6_k3987d0a4();
t_62 = k_std_ui_name_4afe3c10(t_61);
t_63 = k_ui_demo_menus_b183e2f6_k09cbde3e();
t_64 = k_ui_demo_label_mk_47dd91ec(t_63);
t_65 = k_ui_demo_menus_b183e2f6_ke93c61c3();
t_66 = k_ui_demo_menus_b183e2f6_k738e31bf();
t_67 = k_std_ui_name_4afe3c10(t_66);
t_68 = k_ui_demo_at_54894e62_u(t_67, 20u32);
t_69 = k_ui_demo_menus_b183e2f6_kab9d7295();
t_70 = k_ui_demo_label_mk_47dd91ec(t_69);
t_71 = k_ui_demo_menus_b183e2f6_k49fd52c2();
t_72 = k_ui_demo_menus_b183e2f6_ka3098d98();
t_73 = k_ui_demo_menus_b183e2f6_ka3098d98();
t_74 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(t_68, t_70, t_71, 1u8, 0u8, t_72, t_73)) };
t_75 = { let mut __t = t_65; let __v = t_74; __nm_push("ui.demo.menus", &mut __t, __v); __t };
t_76 = k_ui_demo_menus_b183e2f6_k5037ca6a();
t_77 = k_std_ui_name_4afe3c10(t_76);
t_78 = k_ui_demo_at_54894e62_u(t_77, 21u32);
t_79 = k_ui_demo_menus_b183e2f6_k09fdceee();
t_80 = k_ui_demo_label_mk_47dd91ec(t_79);
t_81 = k_ui_demo_menus_b183e2f6_kc54ca91b();
t_82 = k_ui_demo_menus_b183e2f6_ka3098d98();
t_83 = k_ui_demo_menus_b183e2f6_ka3098d98();
t_84 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(t_78, t_80, t_81, 1u8, 0u8, t_82, t_83)) };
t_85 = { let mut __t = t_75; let __v = t_84; __nm_push("ui.demo.menus", &mut __t, __v); __t };
t_86 = k_ui_demo_menus_b183e2f6_ka3098d98();
t_87 = k_ui_demo_menus_b183e2f6_ka3098d98();
t_88 = Tstd_ui_Menu { f_0: t_62, f_1: t_64, f_2: t_85, f_3: t_86, f_4: t_87 };
return { let mut __t = t_60; let __v = t_88; __nm_push("ui.demo.menus", &mut __t, __v); __t };
}

pub fn k_ui_demo_menus_b183e2f6() -> Arc<Vec<Tstd_ui_Menu>> { __nm_konst(718786876645128978u64, "k_ui_demo_menus_b183e2f6", k_ui_demo_menus_b183e2f6__nm_init) }

fn k_ui_demo_menus_b183e2f6_k01827c6c__nm_init() -> Arc<String> {
return Arc::new(String::from("File"));
}

pub fn k_ui_demo_menus_b183e2f6_k01827c6c() -> Arc<String> { __nm_konst(6981222633366485875u64, "k_ui_demo_menus_b183e2f6_k01827c6c", k_ui_demo_menus_b183e2f6_k01827c6c__nm_init) }

fn k_ui_demo_menus_b183e2f6_k09cbde3e__nm_init() -> Arc<String> {
return Arc::new(String::from("View"));
}

pub fn k_ui_demo_menus_b183e2f6_k09cbde3e() -> Arc<String> { __nm_konst(17351585291155576604u64, "k_ui_demo_menus_b183e2f6_k09cbde3e", k_ui_demo_menus_b183e2f6_k09cbde3e__nm_init) }

fn k_ui_demo_menus_b183e2f6_k09fdceee__nm_init() -> Arc<String> {
return Arc::new(String::from("Zoom out"));
}

pub fn k_ui_demo_menus_b183e2f6_k09fdceee() -> Arc<String> { __nm_konst(4845913524465823381u64, "k_ui_demo_menus_b183e2f6_k09fdceee", k_ui_demo_menus_b183e2f6_k09fdceee__nm_init) }

fn k_ui_demo_menus_b183e2f6_k0c0eb6b0__nm_init() -> Arc<String> {
return Arc::new(String::from("file"));
}

pub fn k_ui_demo_menus_b183e2f6_k0c0eb6b0() -> Arc<String> { __nm_konst(4471630571125239363u64, "k_ui_demo_menus_b183e2f6_k0c0eb6b0", k_ui_demo_menus_b183e2f6_k0c0eb6b0__nm_init) }

fn k_ui_demo_menus_b183e2f6_k1d84e11b__nm_init() -> Arc<String> {
return Arc::new(String::from("Count"));
}

pub fn k_ui_demo_menus_b183e2f6_k1d84e11b() -> Arc<String> { __nm_konst(9863573505604430314u64, "k_ui_demo_menus_b183e2f6_k1d84e11b", k_ui_demo_menus_b183e2f6_k1d84e11b__nm_init) }

fn k_ui_demo_menus_b183e2f6_k26cf90aa__nm_init() -> Arc<String> {
return Arc::new(String::from("Quit"));
}

pub fn k_ui_demo_menus_b183e2f6_k26cf90aa() -> Arc<String> { __nm_konst(4449100393646062821u64, "k_ui_demo_menus_b183e2f6_k26cf90aa", k_ui_demo_menus_b183e2f6_k26cf90aa__nm_init) }

fn k_ui_demo_menus_b183e2f6_k317edaf6__nm_init() -> Arc<String> {
return Arc::new(String::from("First"));
}

pub fn k_ui_demo_menus_b183e2f6_k317edaf6() -> Arc<String> { __nm_konst(2151857179998056418u64, "k_ui_demo_menus_b183e2f6_k317edaf6", k_ui_demo_menus_b183e2f6_k317edaf6__nm_init) }

fn k_ui_demo_menus_b183e2f6_k38d081be__nm_init() -> Arc<String> {
return Arc::new(String::from("recent"));
}

pub fn k_ui_demo_menus_b183e2f6_k38d081be() -> Arc<String> { __nm_konst(8207760272610215608u64, "k_ui_demo_menus_b183e2f6_k38d081be", k_ui_demo_menus_b183e2f6_k38d081be__nm_init) }

fn k_ui_demo_menus_b183e2f6_k3987d0a4__nm_init() -> Arc<String> {
return Arc::new(String::from("view"));
}

pub fn k_ui_demo_menus_b183e2f6_k3987d0a4() -> Arc<String> { __nm_konst(1374887234423131641u64, "k_ui_demo_menus_b183e2f6_k3987d0a4", k_ui_demo_menus_b183e2f6_k3987d0a4__nm_init) }

fn k_ui_demo_menus_b183e2f6_k450988bf__nm_init() -> Arc<String> {
return Arc::new(String::from("second"));
}

pub fn k_ui_demo_menus_b183e2f6_k450988bf() -> Arc<String> { __nm_konst(740920475520668554u64, "k_ui_demo_menus_b183e2f6_k450988bf", k_ui_demo_menus_b183e2f6_k450988bf__nm_init) }

fn k_ui_demo_menus_b183e2f6_k45dd86f4__nm_init() -> Arc<Vec<Tstd_ui_Menu>> {
return Arc::new(Vec::<Tstd_ui_Menu>::new());
}

pub fn k_ui_demo_menus_b183e2f6_k45dd86f4() -> Arc<Vec<Tstd_ui_Menu>> { __nm_konst(13828682101016389443u64, "k_ui_demo_menus_b183e2f6_k45dd86f4", k_ui_demo_menus_b183e2f6_k45dd86f4__nm_init) }

fn k_ui_demo_menus_b183e2f6_k49fd52c2__nm_init() -> Arc<String> {
return Arc::new(String::from("Ctrl++"));
}

pub fn k_ui_demo_menus_b183e2f6_k49fd52c2() -> Arc<String> { __nm_konst(3142482384687548250u64, "k_ui_demo_menus_b183e2f6_k49fd52c2", k_ui_demo_menus_b183e2f6_k49fd52c2__nm_init) }

fn k_ui_demo_menus_b183e2f6_k5037ca6a__nm_init() -> Arc<String> {
return Arc::new(String::from("zoom-out"));
}

pub fn k_ui_demo_menus_b183e2f6_k5037ca6a() -> Arc<String> { __nm_konst(16000735887780729123u64, "k_ui_demo_menus_b183e2f6_k5037ca6a", k_ui_demo_menus_b183e2f6_k5037ca6a__nm_init) }

fn k_ui_demo_menus_b183e2f6_k5c7560f3__nm_init() -> Arc<String> {
return Arc::new(String::from("Ctrl+K"));
}

pub fn k_ui_demo_menus_b183e2f6_k5c7560f3() -> Arc<String> { __nm_konst(2061988663877246897u64, "k_ui_demo_menus_b183e2f6_k5c7560f3", k_ui_demo_menus_b183e2f6_k5c7560f3__nm_init) }

fn k_ui_demo_menus_b183e2f6_k738e31bf__nm_init() -> Arc<String> {
return Arc::new(String::from("zoom-in"));
}

pub fn k_ui_demo_menus_b183e2f6_k738e31bf() -> Arc<String> { __nm_konst(3036880638119297310u64, "k_ui_demo_menus_b183e2f6_k738e31bf", k_ui_demo_menus_b183e2f6_k738e31bf__nm_init) }

fn k_ui_demo_menus_b183e2f6_k754ca791__nm_init() -> Arc<String> {
return Arc::new(String::from("quit"));
}

pub fn k_ui_demo_menus_b183e2f6_k754ca791() -> Arc<String> { __nm_konst(9362448539546459699u64, "k_ui_demo_menus_b183e2f6_k754ca791", k_ui_demo_menus_b183e2f6_k754ca791__nm_init) }

fn k_ui_demo_menus_b183e2f6_k820b42de__nm_init() -> Arc<String> {
return Arc::new(String::from("Second (disabled)"));
}

pub fn k_ui_demo_menus_b183e2f6_k820b42de() -> Arc<String> { __nm_konst(2782283337021079100u64, "k_ui_demo_menus_b183e2f6_k820b42de", k_ui_demo_menus_b183e2f6_k820b42de__nm_init) }

fn k_ui_demo_menus_b183e2f6_k9438acdd__nm_init() -> Tstd_ui_MenuItem {
return Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C1) };
}

pub fn k_ui_demo_menus_b183e2f6_k9438acdd() -> Tstd_ui_MenuItem { __nm_konst(216942981631370236u64, "k_ui_demo_menus_b183e2f6_k9438acdd", k_ui_demo_menus_b183e2f6_k9438acdd__nm_init) }

fn k_ui_demo_menus_b183e2f6_ka3098d98__nm_init() -> Arc<String> {
return Arc::new(String::new());
}

pub fn k_ui_demo_menus_b183e2f6_ka3098d98() -> Arc<String> { __nm_konst(12911947290000169119u64, "k_ui_demo_menus_b183e2f6_ka3098d98", k_ui_demo_menus_b183e2f6_ka3098d98__nm_init) }

fn k_ui_demo_menus_b183e2f6_ka946f2ff__nm_init() -> Arc<String> {
return Arc::new(String::from("Recent"));
}

pub fn k_ui_demo_menus_b183e2f6_ka946f2ff() -> Arc<String> { __nm_konst(17447899575598792227u64, "k_ui_demo_menus_b183e2f6_ka946f2ff", k_ui_demo_menus_b183e2f6_ka946f2ff__nm_init) }

fn k_ui_demo_menus_b183e2f6_kab9d7295__nm_init() -> Arc<String> {
return Arc::new(String::from("Zoom in"));
}

pub fn k_ui_demo_menus_b183e2f6_kab9d7295() -> Arc<String> { __nm_konst(6756496284628365227u64, "k_ui_demo_menus_b183e2f6_kab9d7295", k_ui_demo_menus_b183e2f6_kab9d7295__nm_init) }

fn k_ui_demo_menus_b183e2f6_kb4efd76d__nm_init() -> Arc<String> {
return Arc::new(String::from("count"));
}

pub fn k_ui_demo_menus_b183e2f6_kb4efd76d() -> Arc<String> { __nm_konst(6712140033977259214u64, "k_ui_demo_menus_b183e2f6_kb4efd76d", k_ui_demo_menus_b183e2f6_kb4efd76d__nm_init) }

fn k_ui_demo_menus_b183e2f6_kc54ca91b__nm_init() -> Arc<String> {
return Arc::new(String::from("Ctrl+-"));
}

pub fn k_ui_demo_menus_b183e2f6_kc54ca91b() -> Arc<String> { __nm_konst(2636313023680153540u64, "k_ui_demo_menus_b183e2f6_kc54ca91b", k_ui_demo_menus_b183e2f6_kc54ca91b__nm_init) }

fn k_ui_demo_menus_b183e2f6_ke87d2256__nm_init() -> Arc<String> {
return Arc::new(String::from("Ctrl+Q"));
}

pub fn k_ui_demo_menus_b183e2f6_ke87d2256() -> Arc<String> { __nm_konst(11535596567537420772u64, "k_ui_demo_menus_b183e2f6_ke87d2256", k_ui_demo_menus_b183e2f6_ke87d2256__nm_init) }

fn k_ui_demo_menus_b183e2f6_ke93c61c3__nm_init() -> Arc<Vec<Tstd_ui_MenuItem>> {
return Arc::new(Vec::<Tstd_ui_MenuItem>::new());
}

pub fn k_ui_demo_menus_b183e2f6_ke93c61c3() -> Arc<Vec<Tstd_ui_MenuItem>> { __nm_konst(12132997111266124669u64, "k_ui_demo_menus_b183e2f6_ke93c61c3", k_ui_demo_menus_b183e2f6_ke93c61c3__nm_init) }

fn k_ui_demo_menus_b183e2f6_kfe3db162__nm_init() -> Arc<String> {
return Arc::new(String::from("first"));
}

pub fn k_ui_demo_menus_b183e2f6_kfe3db162() -> Arc<String> { __nm_konst(9134144388709591938u64, "k_ui_demo_menus_b183e2f6_kfe3db162", k_ui_demo_menus_b183e2f6_kfe3db162__nm_init) }

pub fn k_ui_demo_num_text_a6c99f3d(mut a0: Big) -> Arc<String> {
return __nm_bdec(a0);
}

pub fn k_ui_demo_out_of_8b8360b5(mut a0: Tui_demo_State) -> Tui_demo_Out {
let mut t_0: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
t_0 = k_ui_demo_out_of_8b8360b5_kfe3c317e();
return Tui_demo_Out { f_0: a0, f_1: t_0 };
}

fn k_ui_demo_out_of_8b8360b5_kfe3c317e__nm_init() -> Arc<Vec<Tstd_app_Command>> {
return Arc::new(Vec::<Tstd_app_Command>::new());
}

pub fn k_ui_demo_out_of_8b8360b5_kfe3c317e() -> Arc<Vec<Tstd_app_Command>> { __nm_konst(2887182208769650458u64, "k_ui_demo_out_of_8b8360b5_kfe3c317e", k_ui_demo_out_of_8b8360b5_kfe3c317e__nm_init) }

pub fn k_ui_demo_pixel_3ddec324_u(mut a0: Big, mut a1: u32) -> u32 {
let mut t_0: Big = Big::default();
let mut t_1: Big = Big::default();
let mut t_2: u32 = 0u32;
let mut t_3: u32 = 0u32;
t_0 = Big::S(8i64);
if (__nm_beq(t_0.clone(), Big::S(0i64))) != 0 {
__nm_fail("ui.demo.pixel", &*{Arc::new(String::from("division by zero"))});
} else {
}
t_1 = __nm_bemod(a0, t_0);
if (((__nm_blt(t_1.clone(), Big::S(0i64))) | (__nm_blt(Big::S(4294967295i64), t_1.clone())))) != 0 {
__nm_fail("ui.demo.pixel", &*{Arc::new(String::from("u32 out of range"))});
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
let mut x_4: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut t_5: u8 = 0u8;
let mut t_6: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut t_7: u8 = 0u8;
let mut t_8: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut t_9: u8 = 0u8;
let mut t_10: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut t_11: Arc<String> = Arc::new(String::new());
let mut t_12: Tstd_app_Command = Tstd_app_Command::__nm_zero();
let mut t_13: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut r_14: Tui_demo_Out = Tui_demo_Out::__nm_zero();
let mut r_15: Tui_demo_Out = Tui_demo_Out::__nm_zero();
let mut r_16: Tui_demo_Out = Tui_demo_Out::__nm_zero();
let mut v_17: u32 = 0u32;
let mut v_18: i64 = 0i64;
let mut t_19: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut v_20: u32 = 0u32;
let mut v_21: Arc<String> = Arc::new(String::new());
let mut t_22: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut v_23: u32 = 0u32;
let mut t_24: Big = Big::default();
let mut t_25: Big = Big::default();
let mut x_26: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut t_27: u8 = 0u8;
let mut t_28: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut t_29: u8 = 0u8;
let mut t_30: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut r_31: Tui_demo_Out = Tui_demo_Out::__nm_zero();
let mut r_32: Tui_demo_Out = Tui_demo_Out::__nm_zero();
let mut v_33: u32 = 0u32;
let mut v_34: u32 = 0u32;
let mut v_35: u32 = 0u32;
let mut v_36: u8 = 0u8;
let mut v_37: u8 = 0u8;
let mut t_38: Big = Big::default();
let mut t_39: Big = Big::default();
let mut t_40: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut t_41: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut r_42: Tui_demo_Out = Tui_demo_Out::__nm_zero();
let mut t_43: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut v_44: u64 = 0u64;
let mut t_45: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut v_46: u64 = 0u64;
let mut v_47: Arc<String> = Arc::new(String::new());
let mut t_48: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut t_49: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut t_50: Tstd_app_Command = Tstd_app_Command::__nm_zero();
let mut t_51: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut v_52: u64 = 0u64;
let mut t_53: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut v_54: u64 = 0u64;
let mut t_55: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut v_56: u64 = 0u64;
let mut v_57: Arc<String> = Arc::new(String::new());
let mut t_58: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut v_59: u64 = 0u64;
let mut t_60: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut v_61: u32 = 0u32;
let mut v_62: Arc<String> = Arc::new(String::new());
let mut t_63: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut v_64: u32 = 0u32;
let mut v_65: i64 = 0i64;
let mut t_66: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut v_67: i32 = 0i32;
let mut v_68: i32 = 0i32;
let mut v_69: i32 = 0i32;
let mut v_70: i32 = 0i32;
let mut v_71: i32 = 0i32;
let mut v_72: i32 = 0i32;
let mut v_73: u8 = 0u8;
let mut v_74: u8 = 0u8;
let mut t_75: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut v_76: Arc<String> = Arc::new(String::new());
let mut v_77: u8 = 0u8;
let mut v_78: u8 = 0u8;
let mut v_79: u8 = 0u8;
let mut t_80: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut v_81: u8 = 0u8;
let mut v_82: u64 = 0u64;
let mut v_83: Arc<String> = Arc::new(String::new());
let mut v_84: Arc<String> = Arc::new(String::new());
let mut t_85: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut v_86: u32 = 0u32;
let mut v_87: i64 = 0i64;
let mut v_88: i64 = 0i64;
let mut v_89: u8 = 0u8;
let mut v_90: u8 = 0u8;
let mut v_91: u8 = 0u8;
let mut v_92: u32 = 0u32;
let mut t_93: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut v_94: u32 = 0u32;
let mut v_95: u8 = 0u8;
let mut t_96: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut v_97: u32 = 0u32;
let mut v_98: u32 = 0u32;
let mut t_99: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut r_100: Tui_demo_Out = Tui_demo_Out::__nm_zero();
{ let __nm_s = a2;
match Arc::unwrap_or_clone(__nm_s.v) {
__nm_Tstd_app_Event::C0(__f0, __f1) => {
v_0 = __f0;
v_1 = __f1;
t_2 = Big::S(1i64);
t_3 = __nm_badd(a0.f_0, t_2);
x_4 = Tui_demo_State { f_0: t_3, f_1: a0.f_1, f_2: a0.f_2.clone(), f_3: a0.f_3, f_4: a0.f_4 };
t_5 = (((v_0) == (6u32)) as u8);
if (t_5) != 0 {
t_6 = k_ui_demo_step_on_f934d93a_u_k22199f6b();
r_16 = Tui_demo_Out { f_0: x_4, f_1: t_6 };
} else {
t_7 = (((v_0) == (7u32)) as u8);
if (t_7) != 0 {
t_8 = k_ui_demo_step_on_f934d93a_u_kac1efaec();
r_15 = Tui_demo_Out { f_0: x_4, f_1: t_8 };
} else {
t_9 = (((v_0) == (8u32)) as u8);
if (t_9) != 0 {
t_10 = k_ui_demo_step_on_f934d93a_u_k7a3ad894();
t_11 = k_ui_demo_step_on_f934d93a_u_ka4a321b5();
t_12 = Tstd_app_Command { v: Arc::new(__nm_Tstd_app_Command::C10(2u64, t_11, a0.f_2)) };
t_13 = { let mut __t = t_10; let __v = t_12; __nm_push("ui.demo.step.on", &mut __t, __v); __t };
r_14 = Tui_demo_Out { f_0: x_4, f_1: t_13 };
} else {
r_14 = k_ui_demo_out_of_8b8360b5(x_4);
}
r_15 = r_14;
}
r_16 = r_15;
}
r_100 = r_16;
}
__nm_Tstd_app_Event::C1(__f0, __f1) => {
v_17 = __f0;
v_18 = __f1;
t_19 = Tui_demo_State { f_0: a0.f_0, f_1: v_18, f_2: a0.f_2, f_3: a0.f_3, f_4: a0.f_4 };
r_100 = k_ui_demo_out_of_8b8360b5(t_19);
}
__nm_Tstd_app_Event::C2(__f0, __f1) => {
v_20 = __f0;
v_21 = __f1;
t_22 = Tui_demo_State { f_0: a0.f_0, f_1: a0.f_1, f_2: v_21, f_3: a0.f_3, f_4: a0.f_4 };
r_100 = k_ui_demo_out_of_8b8360b5(t_22);
}
__nm_Tstd_app_Event::C3(__f0) => {
v_23 = __f0;
t_24 = Big::S(1i64);
t_25 = __nm_badd(a0.f_3, t_24);
x_26 = Tui_demo_State { f_0: a0.f_0, f_1: a0.f_1, f_2: a0.f_2, f_3: t_25, f_4: a0.f_4 };
t_27 = (((v_23) == (13u32)) as u8);
if (t_27) != 0 {
t_28 = k_ui_demo_step_on_f934d93a_u_kc1c2a7b4();
r_32 = Tui_demo_Out { f_0: x_26, f_1: t_28 };
} else {
t_29 = (((v_23) == (10u32)) as u8);
if (t_29) != 0 {
t_30 = k_ui_demo_step_on_f934d93a_u_k0a0b10d8();
r_31 = Tui_demo_Out { f_0: x_26, f_1: t_30 };
} else {
r_31 = k_ui_demo_out_of_8b8360b5(x_26);
}
r_32 = r_31;
}
r_100 = r_32;
}
__nm_Tstd_app_Event::C4(__f0, __f1, __f2, __f3, __f4) => {
v_33 = __f0;
v_34 = __f1;
v_35 = __f2;
v_36 = __f3;
v_37 = __f4;
if (v_36) != 0 {
t_38 = Big::S(1i64);
t_39 = __nm_badd(a0.f_4, t_38);
t_40 = Tui_demo_State { f_0: a0.f_0, f_1: a0.f_1, f_2: a0.f_2, f_3: a0.f_3, f_4: t_39 };
r_42 = k_ui_demo_out_of_8b8360b5(t_40);
} else {
t_41 = Tui_demo_State { f_0: a0.f_0, f_1: a0.f_1, f_2: a0.f_2, f_3: a0.f_3, f_4: a0.f_4 };
r_42 = k_ui_demo_out_of_8b8360b5(t_41);
}
r_100 = r_42;
}
__nm_Tstd_app_Event::C5 => {
t_43 = Tui_demo_State { f_0: a0.f_0, f_1: a0.f_1, f_2: a0.f_2, f_3: a0.f_3, f_4: a0.f_4 };
r_100 = k_ui_demo_out_of_8b8360b5(t_43);
}
__nm_Tstd_app_Event::C6(__f0) => {
v_44 = __f0;
t_45 = Tui_demo_State { f_0: a0.f_0, f_1: a0.f_1, f_2: a0.f_2, f_3: a0.f_3, f_4: a0.f_4 };
r_100 = k_ui_demo_out_of_8b8360b5(t_45);
}
__nm_Tstd_app_Event::C7(__f0, __f1) => {
v_46 = __f0;
v_47 = __f1;
t_48 = Tui_demo_State { f_0: a0.f_0, f_1: a0.f_1, f_2: a0.f_2.clone(), f_3: a0.f_3, f_4: a0.f_4 };
t_49 = k_ui_demo_step_on_f934d93a_u_k7a3ad894();
t_50 = Tstd_app_Command { v: Arc::new(__nm_Tstd_app_Command::C10(3u64, v_47, a0.f_2)) };
t_51 = { let mut __t = t_49; let __v = t_50; __nm_push("ui.demo.step.on", &mut __t, __v); __t };
r_100 = Tui_demo_Out { f_0: t_48, f_1: t_51 };
}
__nm_Tstd_app_Event::C8(__f0) => {
v_52 = __f0;
t_53 = Tui_demo_State { f_0: a0.f_0, f_1: a0.f_1, f_2: a0.f_2, f_3: a0.f_3, f_4: a0.f_4 };
r_100 = k_ui_demo_out_of_8b8360b5(t_53);
}
__nm_Tstd_app_Event::C9(__f0) => {
v_54 = __f0;
t_55 = Tui_demo_State { f_0: a0.f_0, f_1: a0.f_1, f_2: a0.f_2, f_3: a0.f_3, f_4: a0.f_4 };
r_100 = k_ui_demo_out_of_8b8360b5(t_55);
}
__nm_Tstd_app_Event::C10(__f0, __f1) => {
v_56 = __f0;
v_57 = __f1;
t_58 = Tui_demo_State { f_0: a0.f_0, f_1: a0.f_1, f_2: a0.f_2, f_3: a0.f_3, f_4: a0.f_4 };
r_100 = k_ui_demo_out_of_8b8360b5(t_58);
}
__nm_Tstd_app_Event::C11(__f0) => {
v_59 = __f0;
t_60 = Tui_demo_State { f_0: a0.f_0, f_1: a0.f_1, f_2: a0.f_2, f_3: a0.f_3, f_4: a0.f_4 };
r_100 = k_ui_demo_out_of_8b8360b5(t_60);
}
__nm_Tstd_app_Event::C12(__f0, __f1) => {
v_61 = __f0;
v_62 = __f1;
t_63 = Tui_demo_State { f_0: a0.f_0, f_1: a0.f_1, f_2: a0.f_2, f_3: a0.f_3, f_4: a0.f_4 };
r_100 = k_ui_demo_out_of_8b8360b5(t_63);
}
__nm_Tstd_app_Event::C13(__f0, __f1) => {
v_64 = __f0;
v_65 = __f1;
t_66 = Tui_demo_State { f_0: a0.f_0, f_1: a0.f_1, f_2: a0.f_2, f_3: a0.f_3, f_4: a0.f_4 };
r_100 = k_ui_demo_out_of_8b8360b5(t_66);
}
__nm_Tstd_app_Event::C14(__f0, __f1, __f2, __f3, __f4, __f5, __f6, __f7) => {
v_67 = __f0;
v_68 = __f1;
v_69 = __f2;
v_70 = __f3;
v_71 = __f4;
v_72 = __f5;
v_73 = __f6;
v_74 = __f7;
t_75 = Tui_demo_State { f_0: a0.f_0, f_1: a0.f_1, f_2: a0.f_2, f_3: a0.f_3, f_4: a0.f_4 };
r_100 = k_ui_demo_out_of_8b8360b5(t_75);
}
__nm_Tstd_app_Event::C15(__f0, __f1, __f2, __f3) => {
v_76 = __f0;
v_77 = __f1;
v_78 = __f2;
v_79 = __f3;
t_80 = Tui_demo_State { f_0: a0.f_0, f_1: a0.f_1, f_2: a0.f_2, f_3: a0.f_3, f_4: a0.f_4 };
r_100 = k_ui_demo_out_of_8b8360b5(t_80);
}
__nm_Tstd_app_Event::C16(__f0, __f1, __f2, __f3) => {
v_81 = __f0;
v_82 = __f1;
v_83 = __f2;
v_84 = __f3;
t_85 = Tui_demo_State { f_0: a0.f_0, f_1: a0.f_1, f_2: a0.f_2, f_3: a0.f_3, f_4: a0.f_4 };
r_100 = k_ui_demo_out_of_8b8360b5(t_85);
}
__nm_Tstd_app_Event::C17(__f0, __f1, __f2, __f3, __f4, __f5, __f6) => {
v_86 = __f0;
v_87 = __f1;
v_88 = __f2;
v_89 = __f3;
v_90 = __f4;
v_91 = __f5;
v_92 = __f6;
t_93 = Tui_demo_State { f_0: a0.f_0, f_1: a0.f_1, f_2: a0.f_2, f_3: a0.f_3, f_4: a0.f_4 };
r_100 = k_ui_demo_out_of_8b8360b5(t_93);
}
__nm_Tstd_app_Event::C18(__f0, __f1) => {
v_94 = __f0;
v_95 = __f1;
t_96 = Tui_demo_State { f_0: a0.f_0, f_1: a0.f_1, f_2: a0.f_2, f_3: a0.f_3, f_4: a0.f_4 };
r_100 = k_ui_demo_out_of_8b8360b5(t_96);
}
__nm_Tstd_app_Event::C19(__f0, __f1) => {
v_97 = __f0;
v_98 = __f1;
t_99 = Tui_demo_State { f_0: a0.f_0, f_1: a0.f_1, f_2: a0.f_2, f_3: a0.f_3, f_4: a0.f_4 };
r_100 = k_ui_demo_out_of_8b8360b5(t_99);
}
_ => {
__nm_trap();
}
}
}
return r_100;
}

fn k_ui_demo_step_on_f934d93a_u_k0a0b10d8__nm_init() -> Arc<Vec<Tstd_app_Command>> {
let mut t_0: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut t_1: Tstd_app_Command = Tstd_app_Command::__nm_zero();
t_0 = Arc::new(Vec::<Tstd_app_Command>::new());
t_1 = Tstd_app_Command { v: Arc::new(__nm_Tstd_app_Command::C2(Arc::new(String::from("menu: count")))) };
return { let mut __t = t_0; let __v = t_1; __nm_push("ui.demo.step.on", &mut __t, __v); __t };
}

pub fn k_ui_demo_step_on_f934d93a_u_k0a0b10d8() -> Arc<Vec<Tstd_app_Command>> { __nm_konst(3742421820932951958u64, "k_ui_demo_step_on_f934d93a_u_k0a0b10d8", k_ui_demo_step_on_f934d93a_u_k0a0b10d8__nm_init) }

fn k_ui_demo_step_on_f934d93a_u_k22199f6b__nm_init() -> Arc<Vec<Tstd_app_Command>> {
let mut t_0: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut t_1: Tstd_app_Command = Tstd_app_Command::__nm_zero();
t_0 = Arc::new(Vec::<Tstd_app_Command>::new());
t_1 = Tstd_app_Command { v: Arc::new(__nm_Tstd_app_Command::C8(Arc::new(String::from("https://example.org/noema")))) };
return { let mut __t = t_0; let __v = t_1; __nm_push("ui.demo.step.on", &mut __t, __v); __t };
}

pub fn k_ui_demo_step_on_f934d93a_u_k22199f6b() -> Arc<Vec<Tstd_app_Command>> { __nm_konst(1445002515190780207u64, "k_ui_demo_step_on_f934d93a_u_k22199f6b", k_ui_demo_step_on_f934d93a_u_k22199f6b__nm_init) }

fn k_ui_demo_step_on_f934d93a_u_k7a3ad894__nm_init() -> Arc<Vec<Tstd_app_Command>> {
return Arc::new(Vec::<Tstd_app_Command>::new());
}

pub fn k_ui_demo_step_on_f934d93a_u_k7a3ad894() -> Arc<Vec<Tstd_app_Command>> { __nm_konst(11784399613217643452u64, "k_ui_demo_step_on_f934d93a_u_k7a3ad894", k_ui_demo_step_on_f934d93a_u_k7a3ad894__nm_init) }

fn k_ui_demo_step_on_f934d93a_u_ka4a321b5__nm_init() -> Arc<String> {
return Arc::new(String::from("app-files/note.txt"));
}

pub fn k_ui_demo_step_on_f934d93a_u_ka4a321b5() -> Arc<String> { __nm_konst(10722325660872802072u64, "k_ui_demo_step_on_f934d93a_u_ka4a321b5", k_ui_demo_step_on_f934d93a_u_ka4a321b5__nm_init) }

fn k_ui_demo_step_on_f934d93a_u_kac1efaec__nm_init() -> Arc<Vec<Tstd_app_Command>> {
let mut t_0: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut t_1: Tstd_app_Command = Tstd_app_Command::__nm_zero();
t_0 = Arc::new(Vec::<Tstd_app_Command>::new());
t_1 = Tstd_app_Command { v: Arc::new(__nm_Tstd_app_Command::C9(1u64, Arc::new(String::from("*.txt")))) };
return { let mut __t = t_0; let __v = t_1; __nm_push("ui.demo.step.on", &mut __t, __v); __t };
}

pub fn k_ui_demo_step_on_f934d93a_u_kac1efaec() -> Arc<Vec<Tstd_app_Command>> { __nm_konst(11597549790511965506u64, "k_ui_demo_step_on_f934d93a_u_kac1efaec", k_ui_demo_step_on_f934d93a_u_kac1efaec__nm_init) }

fn k_ui_demo_step_on_f934d93a_u_kc1c2a7b4__nm_init() -> Arc<Vec<Tstd_app_Command>> {
let mut t_0: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut t_1: Tstd_app_Command = Tstd_app_Command::__nm_zero();
t_0 = Arc::new(Vec::<Tstd_app_Command>::new());
t_1 = Tstd_app_Command { v: Arc::new(__nm_Tstd_app_Command::C7) };
return { let mut __t = t_0; let __v = t_1; __nm_push("ui.demo.step.on", &mut __t, __v); __t };
}

pub fn k_ui_demo_step_on_f934d93a_u_kc1c2a7b4() -> Arc<Vec<Tstd_app_Command>> { __nm_konst(7965007045064408239u64, "k_ui_demo_step_on_f934d93a_u_kc1c2a7b4", k_ui_demo_step_on_f934d93a_u_kc1c2a7b4__nm_init) }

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
let mut t_44: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_45: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_46: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_47: Tstd_ui_Pressed = Tstd_ui_Pressed::__nm_zero();
let mut t_48: Tstd_ui_IconPalette = Tstd_ui_IconPalette::__nm_zero();
let mut t_49: Tstd_ui_Tooltips = Tstd_ui_Tooltips::__nm_zero();
let mut t_50: Tstd_ui_Controls = Tstd_ui_Controls::__nm_zero();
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

pub fn k_ui_demo_style_daaa816d() -> Tstd_ui_Style { __nm_konst(8225019302393836369u64, "k_ui_demo_style_daaa816d", k_ui_demo_style_daaa816d__nm_init) }

fn k_ui_demo_style_daaa816d_k9552a8e1__nm_init() -> Arc<Vec<Tstd_ui_WidgetVisuals>> {
return Arc::new(Vec::<Tstd_ui_WidgetVisuals>::new());
}

pub fn k_ui_demo_style_daaa816d_k9552a8e1() -> Arc<Vec<Tstd_ui_WidgetVisuals>> { __nm_konst(12805871861297491161u64, "k_ui_demo_style_daaa816d_k9552a8e1", k_ui_demo_style_daaa816d_k9552a8e1__nm_init) }

fn k_ui_demo_style_daaa816d_kab9d8764__nm_init() -> Arc<Vec<Tstd_ui_TextStyle>> {
let mut t_0: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_1: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_2: Tstd_ui_TextStyle = Tstd_ui_TextStyle::__nm_zero();
let mut t_3: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_4: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_5: Tstd_ui_TextStyle = Tstd_ui_TextStyle::__nm_zero();
let mut t_6: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_7: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_8: Tstd_ui_TextStyle = Tstd_ui_TextStyle::__nm_zero();
let mut t_9: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_10: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_11: Tstd_ui_TextStyle = Tstd_ui_TextStyle::__nm_zero();
let mut t_12: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_13: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_14: Tstd_ui_TextStyle = Tstd_ui_TextStyle::__nm_zero();
let mut t_15: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_16: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_17: Tstd_ui_TextStyle = Tstd_ui_TextStyle::__nm_zero();
t_0 = Arc::new(Vec::<Tstd_ui_TextStyle>::new());
t_1 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_2 = Tstd_ui_TextStyle { f_0: Arc::new(String::from("Small")), f_1: f64::from_bits(4622382067542392832u64), f_2: t_1 };
t_3 = { let mut __t = t_0; let __v = t_2; __nm_push("ui.demo.style", &mut __t, __v); __t };
t_4 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_5 = Tstd_ui_TextStyle { f_0: Arc::new(String::from("Body")), f_1: f64::from_bits(4624633867356078080u64), f_2: t_4 };
t_6 = { let mut __t = t_3; let __v = t_5; __nm_push("ui.demo.style", &mut __t, __v); __t };
t_7 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C1) };
t_8 = Tstd_ui_TextStyle { f_0: Arc::new(String::from("Monospace")), f_1: f64::from_bits(4624070917402656768u64), f_2: t_7 };
t_9 = { let mut __t = t_6; let __v = t_8; __nm_push("ui.demo.style", &mut __t, __v); __t };
t_10 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_11 = Tstd_ui_TextStyle { f_0: Arc::new(String::from("Button")), f_1: f64::from_bits(4624633867356078080u64), f_2: t_10 };
t_12 = { let mut __t = t_9; let __v = t_11; __nm_push("ui.demo.style", &mut __t, __v); __t };
t_13 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_14 = Tstd_ui_TextStyle { f_0: Arc::new(String::from("Heading")), f_1: f64::from_bits(4627448617123184640u64), f_2: t_13 };
t_15 = { let mut __t = t_12; let __v = t_14; __nm_push("ui.demo.style", &mut __t, __v); __t };
t_16 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_17 = Tstd_ui_TextStyle { f_0: Arc::new(String::from("Caption")), f_1: f64::from_bits(4622945017495814144u64), f_2: t_16 };
return { let mut __t = t_15; let __v = t_17; __nm_push("ui.demo.style", &mut __t, __v); __t };
}

pub fn k_ui_demo_style_daaa816d_kab9d8764() -> Arc<Vec<Tstd_ui_TextStyle>> { __nm_konst(10761423227509817527u64, "k_ui_demo_style_daaa816d_kab9d8764", k_ui_demo_style_daaa816d_kab9d8764__nm_init) }

fn k_ui_demo_style_daaa816d_ke348c863__nm_init() -> Tstd_ui_Tooltips {
return Tstd_ui_Tooltips { f_0: 1u8, f_1: 500u32, f_2: 1u8, f_3: Arc::new(String::from("F1")), f_4: 280u32, f_5: 420u32, f_6: 360u32 };
}

pub fn k_ui_demo_style_daaa816d_ke348c863() -> Tstd_ui_Tooltips { __nm_konst(15012242658050775750u64, "k_ui_demo_style_daaa816d_ke348c863", k_ui_demo_style_daaa816d_ke348c863__nm_init) }

pub fn k_ui_demo_view_e51d142d(mut a0: Tui_demo_State) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Frame>> {
return { let __c0 = a0; (Arc::new(move |_a0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Frame> { k_ui_demo_view_e51d142d_l_0(__c0.clone(), _a0) }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Frame>>) };
}

fn k_ui_demo_view_e51d142d_k08d88286__nm_init() -> Arc<String> {
return Arc::new(String::from("Clicks "));
}

pub fn k_ui_demo_view_e51d142d_k08d88286() -> Arc<String> { __nm_konst(9256116572126158633u64, "k_ui_demo_view_e51d142d_k08d88286", k_ui_demo_view_e51d142d_k08d88286__nm_init) }

fn k_ui_demo_view_e51d142d_k095be514__nm_init() -> Arc<String> {
return Arc::new(String::from("disabled"));
}

pub fn k_ui_demo_view_e51d142d_k095be514() -> Arc<String> { __nm_konst(1612698243403287851u64, "k_ui_demo_view_e51d142d_k095be514", k_ui_demo_view_e51d142d_k095be514__nm_init) }

fn k_ui_demo_view_e51d142d_k14a9fffc__nm_init() -> Arc<String> {
return Arc::new(String::from("This text is wider than its clip rectangle and is cut at the edge"));
}

pub fn k_ui_demo_view_e51d142d_k14a9fffc() -> Arc<String> { __nm_konst(8326684874655773687u64, "k_ui_demo_view_e51d142d_k14a9fffc", k_ui_demo_view_e51d142d_k14a9fffc__nm_init) }

fn k_ui_demo_view_e51d142d_k15717f84__nm_init() -> Arc<String> {
return Arc::new(String::from("Right aligned caption"));
}

pub fn k_ui_demo_view_e51d142d_k15717f84() -> Arc<String> { __nm_konst(12497129655538755906u64, "k_ui_demo_view_e51d142d_k15717f84", k_ui_demo_view_e51d142d_k15717f84__nm_init) }

fn k_ui_demo_view_e51d142d_k1867ec98__nm_init() -> Arc<String> {
return Arc::new(String::from("Pick file"));
}

pub fn k_ui_demo_view_e51d142d_k1867ec98() -> Arc<String> { __nm_konst(335925338195765225u64, "k_ui_demo_view_e51d142d_k1867ec98", k_ui_demo_view_e51d142d_k1867ec98__nm_init) }

fn k_ui_demo_view_e51d142d_k201d1135__nm_init() -> Arc<String> {
return Arc::new(String::from("Name: "));
}

pub fn k_ui_demo_view_e51d142d_k201d1135() -> Arc<String> { __nm_konst(9596857433916029413u64, "k_ui_demo_view_e51d142d_k201d1135", k_ui_demo_view_e51d142d_k201d1135__nm_init) }

fn k_ui_demo_view_e51d142d_k22cef748__nm_init() -> Arc<String> {
return Arc::new(String::from("Centered text"));
}

pub fn k_ui_demo_view_e51d142d_k22cef748() -> Arc<String> { __nm_konst(13511962681859539613u64, "k_ui_demo_view_e51d142d_k22cef748", k_ui_demo_view_e51d142d_k22cef748__nm_init) }

fn k_ui_demo_view_e51d142d_k27b2297a__nm_init() -> Arc<String> {
return Arc::new(String::from("pixels"));
}

pub fn k_ui_demo_view_e51d142d_k27b2297a() -> Arc<String> { __nm_konst(6068338219441418683u64, "k_ui_demo_view_e51d142d_k27b2297a", k_ui_demo_view_e51d142d_k27b2297a__nm_init) }

fn k_ui_demo_view_e51d142d_k33fcdeff__nm_init() -> Tstd_ui_Align {
return Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
}

pub fn k_ui_demo_view_e51d142d_k33fcdeff() -> Tstd_ui_Align { __nm_konst(5692089481638906651u64, "k_ui_demo_view_e51d142d_k33fcdeff", k_ui_demo_view_e51d142d_k33fcdeff__nm_init) }

fn k_ui_demo_view_e51d142d_k353543ef__nm_init() -> Arc<String> {
return Arc::new(String::from("Write file"));
}

pub fn k_ui_demo_view_e51d142d_k353543ef() -> Arc<String> { __nm_konst(6096905937272139476u64, "k_ui_demo_view_e51d142d_k353543ef", k_ui_demo_view_e51d142d_k353543ef__nm_init) }

fn k_ui_demo_view_e51d142d_k37fd2a01__nm_init() -> Arc<String> {
return Arc::new(String::from("Click me"));
}

pub fn k_ui_demo_view_e51d142d_k37fd2a01() -> Arc<String> { __nm_konst(5969926935056783469u64, "k_ui_demo_view_e51d142d_k37fd2a01", k_ui_demo_view_e51d142d_k37fd2a01__nm_init) }

fn k_ui_demo_view_e51d142d_k39ff6b39__nm_init() -> Arc<Vec<Tstd_ui_Node>> {
return Arc::new(Vec::<Tstd_ui_Node>::new());
}

pub fn k_ui_demo_view_e51d142d_k39ff6b39() -> Arc<Vec<Tstd_ui_Node>> { __nm_konst(16801108151977259767u64, "k_ui_demo_view_e51d142d_k39ff6b39", k_ui_demo_view_e51d142d_k39ff6b39__nm_init) }

fn k_ui_demo_view_e51d142d_k3ff330cd__nm_init() -> Tstd_ui_Font {
return Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
}

pub fn k_ui_demo_view_e51d142d_k3ff330cd() -> Tstd_ui_Font { __nm_konst(2248873265849949513u64, "k_ui_demo_view_e51d142d_k3ff330cd", k_ui_demo_view_e51d142d_k3ff330cd__nm_init) }

fn k_ui_demo_view_e51d142d_k55141f43__nm_init() -> Arc<String> {
return Arc::new(String::from("Open URL"));
}

pub fn k_ui_demo_view_e51d142d_k55141f43() -> Arc<String> { __nm_konst(12561070735397072737u64, "k_ui_demo_view_e51d142d_k55141f43", k_ui_demo_view_e51d142d_k55141f43__nm_init) }

fn k_ui_demo_view_e51d142d_k5ea404ed__nm_init() -> Arc<String> {
return Arc::new(String::from("Noema UI demo"));
}

pub fn k_ui_demo_view_e51d142d_k5ea404ed() -> Arc<String> { __nm_konst(6499276731311641754u64, "k_ui_demo_view_e51d142d_k5ea404ed", k_ui_demo_view_e51d142d_k5ea404ed__nm_init) }

fn k_ui_demo_view_e51d142d_k6ad4f435__nm_init() -> Arc<Vec<u32>> {
return Arc::new(Vec::<u32>::new());
}

pub fn k_ui_demo_view_e51d142d_k6ad4f435() -> Arc<Vec<u32>> { __nm_konst(17037178545424405437u64, "k_ui_demo_view_e51d142d_k6ad4f435", k_ui_demo_view_e51d142d_k6ad4f435__nm_init) }

fn k_ui_demo_view_e51d142d_k7cc26475__nm_init() -> Arc<String> {
return Arc::new(String::from("count"));
}

pub fn k_ui_demo_view_e51d142d_k7cc26475() -> Arc<String> { __nm_konst(11334883743492616652u64, "k_ui_demo_view_e51d142d_k7cc26475", k_ui_demo_view_e51d142d_k7cc26475__nm_init) }

fn k_ui_demo_view_e51d142d_k8dfc529b__nm_init() -> Arc<String> {
return Arc::new(String::new());
}

pub fn k_ui_demo_view_e51d142d_k8dfc529b() -> Arc<String> { __nm_konst(3316076428608634066u64, "k_ui_demo_view_e51d142d_k8dfc529b", k_ui_demo_view_e51d142d_k8dfc529b__nm_init) }

fn k_ui_demo_view_e51d142d_k94a74081__nm_init() -> Arc<String> {
return Arc::new(String::from(" x "));
}

pub fn k_ui_demo_view_e51d142d_k94a74081() -> Arc<String> { __nm_konst(8615494894968398554u64, "k_ui_demo_view_e51d142d_k94a74081", k_ui_demo_view_e51d142d_k94a74081__nm_init) }

fn k_ui_demo_view_e51d142d_k9a000411__nm_init() -> Arc<String> {
return Arc::new(String::from("icon"));
}

pub fn k_ui_demo_view_e51d142d_k9a000411() -> Arc<String> { __nm_konst(13356560427540844975u64, "k_ui_demo_view_e51d142d_k9a000411", k_ui_demo_view_e51d142d_k9a000411__nm_init) }

fn k_ui_demo_view_e51d142d_ka0054c8c__nm_init() -> Arc<String> {
return Arc::new(String::from("amount"));
}

pub fn k_ui_demo_view_e51d142d_ka0054c8c() -> Arc<String> { __nm_konst(18290680419994218193u64, "k_ui_demo_view_e51d142d_ka0054c8c", k_ui_demo_view_e51d142d_ka0054c8c__nm_init) }

fn k_ui_demo_view_e51d142d_ka19ffc2d__nm_init() -> Arc<String> {
return Arc::new(String::from("Icon button"));
}

pub fn k_ui_demo_view_e51d142d_ka19ffc2d() -> Arc<String> { __nm_konst(4761074298643374760u64, "k_ui_demo_view_e51d142d_ka19ffc2d", k_ui_demo_view_e51d142d_ka19ffc2d__nm_init) }

fn k_ui_demo_view_e51d142d_kadf3aba2__nm_init() -> Arc<String> {
return Arc::new(String::from(", menu picks "));
}

pub fn k_ui_demo_view_e51d142d_kadf3aba2() -> Arc<String> { __nm_konst(10001137191535043267u64, "k_ui_demo_view_e51d142d_kadf3aba2", k_ui_demo_view_e51d142d_kadf3aba2__nm_init) }

fn k_ui_demo_view_e51d142d_kb0b6f1b6__nm_init() -> Arc<String> {
return Arc::new(String::from("write-file"));
}

pub fn k_ui_demo_view_e51d142d_kb0b6f1b6() -> Arc<String> { __nm_konst(2426393121633533956u64, "k_ui_demo_view_e51d142d_kb0b6f1b6", k_ui_demo_view_e51d142d_kb0b6f1b6__nm_init) }

fn k_ui_demo_view_e51d142d_kba180bd8__nm_init() -> Arc<String> {
return Arc::new(String::from("pick-file"));
}

pub fn k_ui_demo_view_e51d142d_kba180bd8() -> Arc<String> { __nm_konst(4267333542164381804u64, "k_ui_demo_view_e51d142d_kba180bd8", k_ui_demo_view_e51d142d_kba180bd8__nm_init) }

fn k_ui_demo_view_e51d142d_kc3cf2f14__nm_init() -> Arc<String> {
return Arc::new(String::from("Disabled button"));
}

pub fn k_ui_demo_view_e51d142d_kc3cf2f14() -> Arc<String> { __nm_konst(1988801578910960239u64, "k_ui_demo_view_e51d142d_kc3cf2f14", k_ui_demo_view_e51d142d_kc3cf2f14__nm_init) }

fn k_ui_demo_view_e51d142d_kc5330138__nm_init() -> Arc<String> {
return Arc::new(String::from("Disabled"));
}

pub fn k_ui_demo_view_e51d142d_kc5330138() -> Arc<String> { __nm_konst(6792942153029534602u64, "k_ui_demo_view_e51d142d_kc5330138", k_ui_demo_view_e51d142d_kc5330138__nm_init) }

fn k_ui_demo_view_e51d142d_kcd44fac9__nm_init() -> Arc<String> {
return Arc::new(String::from("Name"));
}

pub fn k_ui_demo_view_e51d142d_kcd44fac9() -> Arc<String> { __nm_konst(137546341480152034u64, "k_ui_demo_view_e51d142d_kcd44fac9", k_ui_demo_view_e51d142d_kcd44fac9__nm_init) }

fn k_ui_demo_view_e51d142d_kd6cfc9ae__nm_init() -> Tstd_ui_Font {
return Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C1) };
}

pub fn k_ui_demo_view_e51d142d_kd6cfc9ae() -> Tstd_ui_Font { __nm_konst(477569925587382897u64, "k_ui_demo_view_e51d142d_kd6cfc9ae", k_ui_demo_view_e51d142d_kd6cfc9ae__nm_init) }

fn k_ui_demo_view_e51d142d_kda8bffe2__nm_init() -> Arc<String> {
return Arc::new(String::from("name"));
}

pub fn k_ui_demo_view_e51d142d_kda8bffe2() -> Arc<String> { __nm_konst(11193732977810601929u64, "k_ui_demo_view_e51d142d_kda8bffe2", k_ui_demo_view_e51d142d_kda8bffe2__nm_init) }

fn k_ui_demo_view_e51d142d_kdca583c5__nm_init() -> Tstd_ui_Align {
return Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C1) };
}

pub fn k_ui_demo_view_e51d142d_kdca583c5() -> Tstd_ui_Align { __nm_konst(8590930572394035493u64, "k_ui_demo_view_e51d142d_kdca583c5", k_ui_demo_view_e51d142d_kdca583c5__nm_init) }

fn k_ui_demo_view_e51d142d_ke32498c6__nm_init() -> Arc<String> {
return Arc::new(String::from("Amount"));
}

pub fn k_ui_demo_view_e51d142d_ke32498c6() -> Arc<String> { __nm_konst(6071888181147205747u64, "k_ui_demo_view_e51d142d_ke32498c6", k_ui_demo_view_e51d142d_ke32498c6__nm_init) }

fn k_ui_demo_view_e51d142d_ke64982e1__nm_init() -> Arc<String> {
return Arc::new(String::from("open-url"));
}

pub fn k_ui_demo_view_e51d142d_ke64982e1() -> Arc<String> { __nm_konst(13494278642821028994u64, "k_ui_demo_view_e51d142d_ke64982e1", k_ui_demo_view_e51d142d_ke64982e1__nm_init) }

fn k_ui_demo_view_e51d142d_ke69bca6b__nm_init() -> Arc<String> {
return Arc::new(String::from("Count clicks"));
}

pub fn k_ui_demo_view_e51d142d_ke69bca6b() -> Arc<String> { __nm_konst(7908428247359644302u64, "k_ui_demo_view_e51d142d_ke69bca6b", k_ui_demo_view_e51d142d_ke69bca6b__nm_init) }

fn k_ui_demo_view_e51d142d_ke79316c5__nm_init() -> Tstd_ui_Align {
return Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C2) };
}

pub fn k_ui_demo_view_e51d142d_ke79316c5() -> Tstd_ui_Align { __nm_konst(9742678059543217839u64, "k_ui_demo_view_e51d142d_ke79316c5", k_ui_demo_view_e51d142d_ke79316c5__nm_init) }

fn k_ui_demo_view_e51d142d_ked45a962__nm_init() -> Arc<Vec<Tstd_app_Binding>> {
return Arc::new(Vec::<Tstd_app_Binding>::new());
}

pub fn k_ui_demo_view_e51d142d_ked45a962() -> Arc<Vec<Tstd_app_Binding>> { __nm_konst(15493802903526020310u64, "k_ui_demo_view_e51d142d_ked45a962", k_ui_demo_view_e51d142d_ked45a962__nm_init) }

fn k_ui_demo_view_e51d142d_kf34a3bf1__nm_init() -> Arc<String> {
return Arc::new(String::from(", window "));
}

pub fn k_ui_demo_view_e51d142d_kf34a3bf1() -> Arc<String> { __nm_konst(17993870434836875579u64, "k_ui_demo_view_e51d142d_kf34a3bf1", k_ui_demo_view_e51d142d_kf34a3bf1__nm_init) }

fn k_ui_demo_view_e51d142d_kfbbf084b__nm_init() -> Arc<String> {
return Arc::new(String::from("Pixels"));
}

pub fn k_ui_demo_view_e51d142d_kfbbf084b() -> Arc<String> { __nm_konst(17363302542460982242u64, "k_ui_demo_view_e51d142d_kfbbf084b", k_ui_demo_view_e51d142d_kfbbf084b__nm_init) }

pub fn k_ui_demo_view_e51d142d_l_0(mut cp_244: Tui_demo_State, mut a0: i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Frame> {
return { let __c0 = cp_244; let __c1 = a0; (Arc::new(move |_a0: i32| -> Tstd_ui_Frame { k_ui_demo_view_e51d142d_l_1(__c0.clone(), __c1.clone(), _a0) }) as Arc<dyn Fn(i32) -> Tstd_ui_Frame>) };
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
let mut t_14: Arc<String> = Arc::new(String::new());
let mut t_15: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_16: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_17: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_18: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_19: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_20: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_21: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_22: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_23: Arc<String> = Arc::new(String::new());
let mut t_24: Arc<String> = Arc::new(String::new());
let mut t_25: Arc<String> = Arc::new(String::new());
let mut t_26: Arc<String> = Arc::new(String::new());
let mut t_27: Arc<String> = Arc::new(String::new());
let mut t_28: Arc<String> = Arc::new(String::new());
let mut t_29: Arc<String> = Arc::new(String::new());
let mut t_30: Big = Big::default();
let mut t_31: Arc<String> = Arc::new(String::new());
let mut t_32: Arc<String> = Arc::new(String::new());
let mut t_33: Big = Big::default();
let mut t_34: Arc<String> = Arc::new(String::new());
let mut t_35: Arc<String> = Arc::new(String::new());
let mut t_36: Arc<String> = Arc::new(String::new());
let mut t_37: Arc<String> = Arc::new(String::new());
let mut t_38: Arc<String> = Arc::new(String::new());
let mut t_39: Arc<String> = Arc::new(String::new());
let mut t_40: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_41: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_42: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_43: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_44: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_45: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_46: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_47: Arc<String> = Arc::new(String::new());
let mut t_48: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_49: Tstd_ui_At = Tstd_ui_At::__nm_zero();
let mut t_50: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_51: Arc<String> = Arc::new(String::new());
let mut t_52: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_53: Arc<String> = Arc::new(String::new());
let mut t_54: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_55: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_56: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_57: Big = Big::default();
let mut t_58: u8 = 0u8;
let mut t_59: Arc<String> = Arc::new(String::new());
let mut t_60: Arc<String> = Arc::new(String::new());
let mut t_61: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_62: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_63: Arc<String> = Arc::new(String::new());
let mut t_64: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_65: Tstd_ui_At = Tstd_ui_At::__nm_zero();
let mut t_66: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_67: Arc<String> = Arc::new(String::new());
let mut t_68: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_69: Arc<String> = Arc::new(String::new());
let mut t_70: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_71: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_72: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_73: Arc<String> = Arc::new(String::new());
let mut t_74: Arc<String> = Arc::new(String::new());
let mut t_75: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_76: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_77: Arc<String> = Arc::new(String::new());
let mut t_78: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_79: Tstd_ui_At = Tstd_ui_At::__nm_zero();
let mut t_80: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_81: Arc<String> = Arc::new(String::new());
let mut t_82: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_83: Arc<String> = Arc::new(String::new());
let mut t_84: Arc<String> = Arc::new(String::new());
let mut t_85: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_86: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_87: Arc<String> = Arc::new(String::new());
let mut t_88: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_89: Tstd_ui_At = Tstd_ui_At::__nm_zero();
let mut t_90: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_91: Arc<String> = Arc::new(String::new());
let mut t_92: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_93: Arc<String> = Arc::new(String::new());
let mut t_94: Arc<String> = Arc::new(String::new());
let mut t_95: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_96: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_97: Arc<String> = Arc::new(String::new());
let mut t_98: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_99: Tstd_ui_At = Tstd_ui_At::__nm_zero();
let mut t_100: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_101: Arc<String> = Arc::new(String::new());
let mut t_102: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_103: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_104: u32 = 0u32;
let mut t_105: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_106: u32 = 0u32;
let mut t_107: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_108: u32 = 0u32;
let mut t_109: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_110: u32 = 0u32;
let mut t_111: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_112: u32 = 0u32;
let mut t_113: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_114: u32 = 0u32;
let mut t_115: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_116: u32 = 0u32;
let mut t_117: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_118: u32 = 0u32;
let mut t_119: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_120: u32 = 0u32;
let mut t_121: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_122: u32 = 0u32;
let mut t_123: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_124: u32 = 0u32;
let mut t_125: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_126: u32 = 0u32;
let mut t_127: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_128: u32 = 0u32;
let mut t_129: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_130: u32 = 0u32;
let mut t_131: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_132: u32 = 0u32;
let mut t_133: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_134: u32 = 0u32;
let mut t_135: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_136: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_137: Arc<String> = Arc::new(String::new());
let mut t_138: Arc<String> = Arc::new(String::new());
let mut t_139: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_140: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_141: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_142: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_143: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_144: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_145: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_146: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_147: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_148: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_149: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_150: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_151: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_152: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_153: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_154: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_155: Arc<String> = Arc::new(String::new());
let mut t_156: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_157: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_158: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_159: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_160: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_161: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_162: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_163: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_164: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_165: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_166: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_167: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_168: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_169: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_170: Arc<String> = Arc::new(String::new());
let mut t_171: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_172: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_173: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_174: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_175: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_176: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_177: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_178: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_179: Arc<String> = Arc::new(String::new());
let mut t_180: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_181: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_182: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_183: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_184: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_185: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_186: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_187: i32 = 0i32;
let mut t_188: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_189: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_190: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_191: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_192: i32 = 0i32;
let mut t_193: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_194: Arc<String> = Arc::new(String::new());
let mut t_195: Arc<String> = Arc::new(String::new());
let mut t_196: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_197: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_198: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_199: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_200: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_201: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_202: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_203: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_204: Tstd_ui_Mask = Tstd_ui_Mask::__nm_zero();
let mut t_205: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_206: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_207: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_208: Arc<String> = Arc::new(String::new());
let mut t_209: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_210: Tstd_ui_At = Tstd_ui_At::__nm_zero();
let mut t_211: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_212: Arc<String> = Arc::new(String::new());
let mut t_213: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_214: Tstd_ui_Mask = Tstd_ui_Mask::__nm_zero();
let mut t_215: Big = Big::default();
let mut t_216: u8 = 0u8;
let mut t_217: Arc<String> = Arc::new(String::new());
let mut t_218: Arc<String> = Arc::new(String::new());
let mut t_219: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut x_220: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_221: Arc<String> = Arc::new(String::new());
let mut t_222: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_223: Tstd_ui_At = Tstd_ui_At::__nm_zero();
let mut t_224: Arc<String> = Arc::new(String::new());
let mut t_226: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_227: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_228: Arc<String> = Arc::new(String::new());
let mut t_229: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_230: Tstd_ui_At = Tstd_ui_At::__nm_zero();
let mut t_231: Arc<String> = Arc::new(String::new());
let mut t_232: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_233: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_234: Arc<String> = Arc::new(String::new());
let mut t_235: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_236: Tstd_ui_At = Tstd_ui_At::__nm_zero();
let mut t_237: Arc<String> = Arc::new(String::new());
let mut t_238: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut x_239: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_240: Tstd_ui_Style = Tstd_ui_Style::__nm_zero();
let mut t_241: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_242: Arc<String> = Arc::new(String::new());
let mut t_243: Arc<Vec<Tstd_app_Binding>> = Arc::new(Vec::new());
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
t_14 = k_ui_demo_view_e51d142d_k5ea404ed();
t_15 = k_ui_demo_view_e51d142d_k3ff330cd();
t_16 = k_ui_demo_col_f526d72f_u(240u8, 244u8, 250u8, 255u8);
t_17 = Tstd_ui_Text { f_0: t_14, f_1: f64::from_bits(4627448617123184640u64), f_2: t_15, f_3: t_16 };
t_18 = k_ui_demo_view_e51d142d_k33fcdeff();
t_19 = k_ui_demo_view_e51d142d_kdca583c5();
t_20 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_13, t_17, t_18, t_19)) };
t_21 = { let mut __t = t_12; let __v = t_20; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_22 = k_ui_demo_rc_e68d1485_u((16u32 as i32), (84u32 as i32), (640u32 as i32), (24u32 as i32));
t_23 = k_ui_demo_view_e51d142d_k08d88286();
t_24 = k_ui_demo_num_text_a6c99f3d(cp_2.f_0.clone());
t_25 = k_ui_demo_cat_67cf33ca_u(t_23, t_24);
t_26 = k_ui_demo_view_e51d142d_kadf3aba2();
t_27 = k_ui_demo_cat_67cf33ca_u(t_25, t_26);
t_28 = k_ui_demo_num_text_a6c99f3d(cp_2.f_3);
t_29 = k_ui_demo_view_e51d142d_kf34a3bf1();
t_30 = __nm_bofs(((cp_4) as i128));
t_31 = k_ui_demo_num_text_a6c99f3d(t_30);
t_32 = k_ui_demo_view_e51d142d_k94a74081();
t_33 = __nm_bofs(((a0) as i128));
t_34 = k_ui_demo_num_text_a6c99f3d(t_33);
t_35 = k_ui_demo_cat_67cf33ca_u(t_32, t_34);
t_36 = k_ui_demo_cat_67cf33ca_u(t_31, t_35);
t_37 = k_ui_demo_cat_67cf33ca_u(t_29, t_36);
t_38 = k_ui_demo_cat_67cf33ca_u(t_28, t_37);
t_39 = k_ui_demo_cat_67cf33ca_u(t_27, t_38);
t_40 = k_ui_demo_view_e51d142d_kd6cfc9ae();
t_41 = k_ui_demo_col_f526d72f_u(170u8, 180u8, 196u8, 255u8);
t_42 = Tstd_ui_Text { f_0: t_39, f_1: f64::from_bits(4624070917402656768u64), f_2: t_40, f_3: t_41 };
t_43 = k_ui_demo_view_e51d142d_k33fcdeff();
t_44 = k_ui_demo_view_e51d142d_kdca583c5();
t_45 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_22, t_42, t_43, t_44)) };
t_46 = { let mut __t = t_21; let __v = t_45; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_47 = k_ui_demo_view_e51d142d_k7cc26475();
t_48 = k_std_ui_name_4afe3c10(t_47);
t_49 = k_ui_demo_at_54894e62_u(t_48, 1u32);
t_50 = k_ui_demo_rc_e68d1485_u((16u32 as i32), (120u32 as i32), (150u32 as i32), (34u32 as i32));
t_51 = k_ui_demo_view_e51d142d_ke69bca6b();
t_52 = k_ui_demo_label_mk_47dd91ec(t_51);
t_53 = k_ui_demo_view_e51d142d_k37fd2a01();
t_54 = k_ui_demo_view_e51d142d_k3ff330cd();
t_55 = k_ui_demo_col_f526d72f_u(240u8, 244u8, 250u8, 255u8);
t_56 = Tstd_ui_Text { f_0: t_53, f_1: f64::from_bits(4624633867356078080u64), f_2: t_54, f_3: t_55 };
t_57 = Big::S(0i64);
t_58 = __nm_blt(t_57, cp_2.f_0.clone());
t_59 = k_ui_demo_view_e51d142d_k8dfc529b();
t_60 = k_ui_demo_view_e51d142d_k8dfc529b();
t_61 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C4(t_49, t_50, t_52, t_56, 1u8, t_58, t_59, t_60)) };
t_62 = { let mut __t = t_46; let __v = t_61; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_63 = k_ui_demo_view_e51d142d_k095be514();
t_64 = k_std_ui_name_4afe3c10(t_63);
t_65 = k_ui_demo_at_54894e62_u(t_64, 2u32);
t_66 = k_ui_demo_rc_e68d1485_u((176u32 as i32), (120u32 as i32), (150u32 as i32), (34u32 as i32));
t_67 = k_ui_demo_view_e51d142d_kc3cf2f14();
t_68 = k_ui_demo_label_mk_47dd91ec(t_67);
t_69 = k_ui_demo_view_e51d142d_kc5330138();
t_70 = k_ui_demo_view_e51d142d_k3ff330cd();
t_71 = k_ui_demo_col_f526d72f_u(240u8, 244u8, 250u8, 255u8);
t_72 = Tstd_ui_Text { f_0: t_69, f_1: f64::from_bits(4624633867356078080u64), f_2: t_70, f_3: t_71 };
t_73 = k_ui_demo_view_e51d142d_k8dfc529b();
t_74 = k_ui_demo_view_e51d142d_k8dfc529b();
t_75 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C4(t_65, t_66, t_68, t_72, 0u8, 0u8, t_73, t_74)) };
t_76 = { let mut __t = t_62; let __v = t_75; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_77 = k_ui_demo_view_e51d142d_kda8bffe2();
t_78 = k_std_ui_name_4afe3c10(t_77);
t_79 = k_ui_demo_at_54894e62_u(t_78, 3u32);
t_80 = k_ui_demo_rc_e68d1485_u((16u32 as i32), (170u32 as i32), (310u32 as i32), (30u32 as i32));
t_81 = k_ui_demo_view_e51d142d_kcd44fac9();
t_82 = k_ui_demo_label_mk_47dd91ec(t_81);
t_83 = k_ui_demo_view_e51d142d_k8dfc529b();
t_84 = k_ui_demo_view_e51d142d_k8dfc529b();
t_85 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C5(t_79, t_80, t_82, cp_2.f_2.clone(), t_83, t_84)) };
t_86 = { let mut __t = t_76; let __v = t_85; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_87 = k_ui_demo_view_e51d142d_ka0054c8c();
t_88 = k_std_ui_name_4afe3c10(t_87);
t_89 = k_ui_demo_at_54894e62_u(t_88, 4u32);
t_90 = k_ui_demo_rc_e68d1485_u((16u32 as i32), (210u32 as i32), (150u32 as i32), (30u32 as i32));
t_91 = k_ui_demo_view_e51d142d_ke32498c6();
t_92 = k_ui_demo_label_mk_47dd91ec(t_91);
t_93 = k_ui_demo_view_e51d142d_k8dfc529b();
t_94 = k_ui_demo_view_e51d142d_k8dfc529b();
t_95 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C6(t_89, t_90, t_92, cp_2.f_1, (0u64 as i64), (100u64 as i64), t_93, t_94)) };
t_96 = { let mut __t = t_86; let __v = t_95; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_97 = k_ui_demo_view_e51d142d_k27b2297a();
t_98 = k_std_ui_name_4afe3c10(t_97);
t_99 = k_ui_demo_at_54894e62_u(t_98, 5u32);
t_100 = k_ui_demo_rc_e68d1485_u((360u32 as i32), (120u32 as i32), (128u32 as i32), (128u32 as i32));
t_101 = k_ui_demo_view_e51d142d_kfbbf084b();
t_102 = k_ui_demo_label_mk_47dd91ec(t_101);
t_103 = k_ui_demo_view_e51d142d_k6ad4f435();
t_104 = k_ui_demo_pixel_3ddec324_u(cp_2.f_4.clone(), 4280827080u32);
t_105 = { let mut __t = t_103; let __v = t_104; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_106 = k_ui_demo_pixel_3ddec324_u(cp_2.f_4.clone(), 4280837290u32);
t_107 = { let mut __t = t_105; let __v = t_106; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_108 = k_ui_demo_pixel_3ddec324_u(cp_2.f_4.clone(), 4280847500u32);
t_109 = { let mut __t = t_107; let __v = t_108; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_110 = k_ui_demo_pixel_3ddec324_u(cp_2.f_4.clone(), 4280857710u32);
t_111 = { let mut __t = t_109; let __v = t_110; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_112 = k_ui_demo_pixel_3ddec324_u(cp_2.f_4.clone(), 4284103880u32);
t_113 = { let mut __t = t_111; let __v = t_112; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_114 = k_ui_demo_pixel_3ddec324_u(cp_2.f_4.clone(), 4284114090u32);
t_115 = { let mut __t = t_113; let __v = t_114; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_116 = k_ui_demo_pixel_3ddec324_u(cp_2.f_4.clone(), 4284124300u32);
t_117 = { let mut __t = t_115; let __v = t_116; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_118 = k_ui_demo_pixel_3ddec324_u(cp_2.f_4.clone(), 4284134510u32);
t_119 = { let mut __t = t_117; let __v = t_118; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_120 = k_ui_demo_pixel_3ddec324_u(cp_2.f_4.clone(), 4287380680u32);
t_121 = { let mut __t = t_119; let __v = t_120; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_122 = k_ui_demo_pixel_3ddec324_u(cp_2.f_4.clone(), 4287390890u32);
t_123 = { let mut __t = t_121; let __v = t_122; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_124 = k_ui_demo_pixel_3ddec324_u(cp_2.f_4.clone(), 4287401100u32);
t_125 = { let mut __t = t_123; let __v = t_124; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_126 = k_ui_demo_pixel_3ddec324_u(cp_2.f_4.clone(), 4287411310u32);
t_127 = { let mut __t = t_125; let __v = t_126; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_128 = k_ui_demo_pixel_3ddec324_u(cp_2.f_4.clone(), 4290657480u32);
t_129 = { let mut __t = t_127; let __v = t_128; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_130 = k_ui_demo_pixel_3ddec324_u(cp_2.f_4.clone(), 4290667690u32);
t_131 = { let mut __t = t_129; let __v = t_130; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_132 = k_ui_demo_pixel_3ddec324_u(cp_2.f_4.clone(), 4290677900u32);
t_133 = { let mut __t = t_131; let __v = t_132; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_134 = k_ui_demo_pixel_3ddec324_u(cp_2.f_4, 4290688110u32);
t_135 = { let mut __t = t_133; let __v = t_134; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_136 = k_ui_demo_rc_e68d1485_u((0u32 as i32), (0u32 as i32), (4u32 as i32), (4u32 as i32));
t_137 = k_ui_demo_view_e51d142d_k8dfc529b();
t_138 = k_ui_demo_view_e51d142d_k8dfc529b();
t_139 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C7(t_99, t_100, t_102, 4u32, 4u32, t_135, 0u64, t_136, t_137, t_138)) };
t_140 = { let mut __t = t_96; let __v = t_139; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_141 = k_ui_demo_rc_e68d1485_u((356u32 as i32), (116u32 as i32), (136u32 as i32), (136u32 as i32));
t_142 = k_ui_demo_col_f526d72f_u(110u8, 170u8, 255u8, 255u8);
t_143 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C1(t_141, f64::from_bits(4611686018427387904u64), t_142)) };
t_144 = { let mut __t = t_140; let __v = t_143; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_145 = k_ui_demo_col_f526d72f_u(70u8, 78u8, 92u8, 255u8);
t_146 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C2((16u32 as i32), (270u32 as i32), (492u32 as i32), (270u32 as i32), f64::from_bits(4611686018427387904u64), t_145)) };
t_147 = { let mut __t = t_144; let __v = t_146; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_148 = k_ui_demo_rc_e68d1485_u((16u32 as i32), (284u32 as i32), (200u32 as i32), (44u32 as i32));
t_149 = k_ui_demo_view_e51d142d_k39ff6b39();
t_150 = k_ui_demo_rc_e68d1485_u((16u32 as i32), (284u32 as i32), (200u32 as i32), (44u32 as i32));
t_151 = k_ui_demo_col_f526d72f_u(48u8, 56u8, 70u8, 255u8);
t_152 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(t_150, t_151)) };
t_153 = { let mut __t = t_149; let __v = t_152; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_154 = k_ui_demo_rc_e68d1485_u((24u32 as i32), (284u32 as i32), (600u32 as i32), (44u32 as i32));
t_155 = k_ui_demo_view_e51d142d_k14a9fffc();
t_156 = k_ui_demo_view_e51d142d_k3ff330cd();
t_157 = k_ui_demo_col_f526d72f_u(255u8, 220u8, 140u8, 255u8);
t_158 = Tstd_ui_Text { f_0: t_155, f_1: f64::from_bits(4624633867356078080u64), f_2: t_156, f_3: t_157 };
t_159 = k_ui_demo_view_e51d142d_k33fcdeff();
t_160 = k_ui_demo_view_e51d142d_kdca583c5();
t_161 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_154, t_158, t_159, t_160)) };
t_162 = { let mut __t = t_153; let __v = t_161; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_163 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C8(t_148, t_162)) };
t_164 = { let mut __t = t_147; let __v = t_163; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_165 = k_ui_demo_rc_e68d1485_u((240u32 as i32), (284u32 as i32), (252u32 as i32), (44u32 as i32));
t_166 = k_ui_demo_col_f526d72f_u(140u8, 148u8, 162u8, 255u8);
t_167 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C1(t_165, f64::from_bits(4607182418800017408u64), t_166)) };
t_168 = { let mut __t = t_164; let __v = t_167; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_169 = k_ui_demo_rc_e68d1485_u((240u32 as i32), (284u32 as i32), (252u32 as i32), (44u32 as i32));
t_170 = k_ui_demo_view_e51d142d_k22cef748();
t_171 = k_ui_demo_view_e51d142d_k3ff330cd();
t_172 = k_ui_demo_col_f526d72f_u(200u8, 255u8, 200u8, 255u8);
t_173 = Tstd_ui_Text { f_0: t_170, f_1: f64::from_bits(4624633867356078080u64), f_2: t_171, f_3: t_172 };
t_174 = k_ui_demo_view_e51d142d_kdca583c5();
t_175 = k_ui_demo_view_e51d142d_kdca583c5();
t_176 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_169, t_173, t_174, t_175)) };
t_177 = { let mut __t = t_168; let __v = t_176; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_178 = k_ui_demo_rc_e68d1485_u((16u32 as i32), (340u32 as i32), (476u32 as i32), (24u32 as i32));
t_179 = k_ui_demo_view_e51d142d_k15717f84();
t_180 = k_ui_demo_view_e51d142d_k3ff330cd();
t_181 = k_ui_demo_col_f526d72f_u(140u8, 148u8, 162u8, 255u8);
t_182 = Tstd_ui_Text { f_0: t_179, f_1: f64::from_bits(4622945017495814144u64), f_2: t_180, f_3: t_181 };
t_183 = k_ui_demo_view_e51d142d_ke79316c5();
t_184 = k_ui_demo_view_e51d142d_k33fcdeff();
t_185 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_178, t_182, t_183, t_184)) };
t_186 = { let mut __t = t_177; let __v = t_185; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_187 = (a0).wrapping_sub((26u32 as i32));
t_188 = k_ui_demo_rc_e68d1485_u((0u32 as i32), t_187, cp_4, (26u32 as i32));
t_189 = k_ui_demo_col_f526d72f_u(38u8, 43u8, 54u8, 255u8);
t_190 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(t_188, t_189)) };
t_191 = { let mut __t = t_186; let __v = t_190; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_192 = (a0).wrapping_sub((26u32 as i32));
t_193 = k_ui_demo_rc_e68d1485_u((10u32 as i32), t_192, cp_4, (26u32 as i32));
t_194 = k_ui_demo_view_e51d142d_k201d1135();
t_195 = k_ui_demo_cat_67cf33ca_u(t_194, cp_2.f_2);
t_196 = k_ui_demo_view_e51d142d_k3ff330cd();
t_197 = k_ui_demo_col_f526d72f_u(170u8, 180u8, 196u8, 255u8);
t_198 = Tstd_ui_Text { f_0: t_195, f_1: f64::from_bits(4622945017495814144u64), f_2: t_196, f_3: t_197 };
t_199 = k_ui_demo_view_e51d142d_k33fcdeff();
t_200 = k_ui_demo_view_e51d142d_kdca583c5();
t_201 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_193, t_198, t_199, t_200)) };
t_202 = { let mut __t = t_191; let __v = t_201; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_203 = k_ui_demo_rc_e68d1485_u((500u32 as i32), (120u32 as i32), (16u32 as i32), (16u32 as i32));
t_204 = k_ui_demo_mask_88ac862e();
t_205 = k_ui_demo_col_f526d72f_u(255u8, 200u8, 90u8, 255u8);
t_206 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C10(t_203, t_204, t_205)) };
t_207 = { let mut __t = t_202; let __v = t_206; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_208 = k_ui_demo_view_e51d142d_k9a000411();
t_209 = k_std_ui_name_4afe3c10(t_208);
t_210 = k_ui_demo_at_54894e62_u(t_209, 9u32);
t_211 = k_ui_demo_rc_e68d1485_u((500u32 as i32), (150u32 as i32), (24u32 as i32), (24u32 as i32));
t_212 = k_ui_demo_view_e51d142d_ka19ffc2d();
t_213 = k_ui_demo_label_mk_47dd91ec(t_212);
t_214 = k_ui_demo_mask_88ac862e();
t_215 = Big::S(1i64);
t_216 = __nm_blt(t_215, cp_2.f_0);
t_217 = k_ui_demo_view_e51d142d_k8dfc529b();
t_218 = k_ui_demo_view_e51d142d_k8dfc529b();
t_219 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C11(t_210, t_211, t_213, t_214, 1u8, t_216, t_217, t_218)) };
x_220 = { let mut __t = t_207; let __v = t_219; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_221 = k_ui_demo_view_e51d142d_ke64982e1();
t_222 = k_std_ui_name_4afe3c10(t_221);
t_223 = k_ui_demo_at_54894e62_u(t_222, 6u32);
t_224 = k_ui_demo_view_e51d142d_k55141f43();
t_226 = __nm_lazy3(1082991284687269249u64, t_223, (16u32 as i32), t_224, { (Arc::new(move |_a0: Tstd_ui_At, _a1: i32, _a2: Arc<String>| -> Tstd_ui_Node { k_ui_demo_btn_f9d8f3ec_u(_a0, _a1, _a2) }) as Arc<dyn Fn(Tstd_ui_At, i32, Arc<String>) -> Tstd_ui_Node>) });
t_227 = { let mut __t = x_220; let __v = t_226; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_228 = k_ui_demo_view_e51d142d_kba180bd8();
t_229 = k_std_ui_name_4afe3c10(t_228);
t_230 = k_ui_demo_at_54894e62_u(t_229, 7u32);
t_231 = k_ui_demo_view_e51d142d_k1867ec98();
t_232 = k_ui_demo_btn_f9d8f3ec_u(t_230, (176u32 as i32), t_231);
t_233 = { let mut __t = t_227; let __v = t_232; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_234 = k_ui_demo_view_e51d142d_kb0b6f1b6();
t_235 = k_std_ui_name_4afe3c10(t_234);
t_236 = k_ui_demo_at_54894e62_u(t_235, 8u32);
t_237 = k_ui_demo_view_e51d142d_k353543ef();
t_238 = k_ui_demo_btn_f9d8f3ec_u(t_236, (336u32 as i32), t_237);
x_239 = { let mut __t = t_233; let __v = t_238; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_240 = k_ui_demo_style_daaa816d();
t_241 = k_ui_demo_col_f526d72f_u(26u8, 29u8, 36u8, 255u8);
t_242 = k_ui_demo_view_e51d142d_k5ea404ed();
t_243 = k_ui_demo_view_e51d142d_ked45a962();
return Tstd_ui_Frame { f_0: t_240, f_1: t_241, f_2: x_239, f_3: t_242, f_4: t_243 };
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
let mut t_10: Arc<String> = Arc::new(String::new());
let mut t_11: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_12: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_13: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_14: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_15: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_16: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_17: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_18: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_19: Arc<String> = Arc::new(String::new());
let mut t_20: Arc<String> = Arc::new(String::new());
let mut t_21: Arc<String> = Arc::new(String::new());
let mut t_22: Arc<String> = Arc::new(String::new());
let mut t_23: Arc<String> = Arc::new(String::new());
let mut t_24: Arc<String> = Arc::new(String::new());
let mut t_25: Arc<String> = Arc::new(String::new());
let mut t_26: Big = Big::default();
let mut t_27: Arc<String> = Arc::new(String::new());
let mut t_28: Arc<String> = Arc::new(String::new());
let mut t_29: Big = Big::default();
let mut t_30: Arc<String> = Arc::new(String::new());
let mut t_31: Arc<String> = Arc::new(String::new());
let mut t_32: Arc<String> = Arc::new(String::new());
let mut t_33: Arc<String> = Arc::new(String::new());
let mut t_34: Arc<String> = Arc::new(String::new());
let mut t_35: Arc<String> = Arc::new(String::new());
let mut t_36: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_37: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_38: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_39: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_40: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_41: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_42: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_43: Arc<String> = Arc::new(String::new());
let mut t_44: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_45: Tstd_ui_At = Tstd_ui_At::__nm_zero();
let mut t_46: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_47: Arc<String> = Arc::new(String::new());
let mut t_48: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_49: Arc<String> = Arc::new(String::new());
let mut t_50: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_51: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_52: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_53: Big = Big::default();
let mut t_54: u8 = 0u8;
let mut t_55: Arc<String> = Arc::new(String::new());
let mut t_56: Arc<String> = Arc::new(String::new());
let mut t_57: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_58: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_59: Arc<String> = Arc::new(String::new());
let mut t_60: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_61: Tstd_ui_At = Tstd_ui_At::__nm_zero();
let mut t_62: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_63: Arc<String> = Arc::new(String::new());
let mut t_64: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_65: Arc<String> = Arc::new(String::new());
let mut t_66: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_67: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_68: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_69: Arc<String> = Arc::new(String::new());
let mut t_70: Arc<String> = Arc::new(String::new());
let mut t_71: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_72: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_73: Arc<String> = Arc::new(String::new());
let mut t_74: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_75: Tstd_ui_At = Tstd_ui_At::__nm_zero();
let mut t_76: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_77: Arc<String> = Arc::new(String::new());
let mut t_78: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_79: Arc<String> = Arc::new(String::new());
let mut t_80: Arc<String> = Arc::new(String::new());
let mut t_81: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_82: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_83: Arc<String> = Arc::new(String::new());
let mut t_84: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_85: Tstd_ui_At = Tstd_ui_At::__nm_zero();
let mut t_86: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_87: Arc<String> = Arc::new(String::new());
let mut t_88: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_89: Arc<String> = Arc::new(String::new());
let mut t_90: Arc<String> = Arc::new(String::new());
let mut t_91: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_92: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_93: Arc<String> = Arc::new(String::new());
let mut t_94: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_95: Tstd_ui_At = Tstd_ui_At::__nm_zero();
let mut t_96: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_97: Arc<String> = Arc::new(String::new());
let mut t_98: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_99: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_100: u32 = 0u32;
let mut t_101: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_102: u32 = 0u32;
let mut t_103: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_104: u32 = 0u32;
let mut t_105: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_106: u32 = 0u32;
let mut t_107: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_108: u32 = 0u32;
let mut t_109: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_110: u32 = 0u32;
let mut t_111: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_112: u32 = 0u32;
let mut t_113: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_114: u32 = 0u32;
let mut t_115: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_116: u32 = 0u32;
let mut t_117: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_118: u32 = 0u32;
let mut t_119: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_120: u32 = 0u32;
let mut t_121: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_122: u32 = 0u32;
let mut t_123: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_124: u32 = 0u32;
let mut t_125: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_126: u32 = 0u32;
let mut t_127: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_128: u32 = 0u32;
let mut t_129: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_130: u32 = 0u32;
let mut t_131: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_132: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_133: Arc<String> = Arc::new(String::new());
let mut t_134: Arc<String> = Arc::new(String::new());
let mut t_135: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_136: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_137: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_138: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_139: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_140: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_141: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_142: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_143: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_144: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_145: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_146: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_147: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_148: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_149: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_150: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_151: Arc<String> = Arc::new(String::new());
let mut t_152: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_153: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_154: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_155: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_156: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_157: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_158: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_159: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_160: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_161: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_162: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_163: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_164: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_165: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_166: Arc<String> = Arc::new(String::new());
let mut t_167: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_168: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_169: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_170: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_171: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_172: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_173: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_174: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_175: Arc<String> = Arc::new(String::new());
let mut t_176: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_177: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_178: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_179: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_180: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_181: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_182: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_183: i32 = 0i32;
let mut t_184: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_185: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_186: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_187: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_188: i32 = 0i32;
let mut t_189: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_190: Arc<String> = Arc::new(String::new());
let mut t_191: Arc<String> = Arc::new(String::new());
let mut t_192: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_193: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_194: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_195: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_196: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_197: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_198: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_199: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_200: Tstd_ui_Mask = Tstd_ui_Mask::__nm_zero();
let mut t_201: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_202: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_203: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_204: Arc<String> = Arc::new(String::new());
let mut t_205: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_206: Tstd_ui_At = Tstd_ui_At::__nm_zero();
let mut t_207: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_208: Arc<String> = Arc::new(String::new());
let mut t_209: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_210: Tstd_ui_Mask = Tstd_ui_Mask::__nm_zero();
let mut t_211: Big = Big::default();
let mut t_212: u8 = 0u8;
let mut t_213: Arc<String> = Arc::new(String::new());
let mut t_214: Arc<String> = Arc::new(String::new());
let mut t_215: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut x_216: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_217: Arc<String> = Arc::new(String::new());
let mut t_218: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_219: Tstd_ui_At = Tstd_ui_At::__nm_zero();
let mut t_220: Arc<String> = Arc::new(String::new());
let mut t_222: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_223: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_224: Arc<String> = Arc::new(String::new());
let mut t_225: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_226: Tstd_ui_At = Tstd_ui_At::__nm_zero();
let mut t_227: Arc<String> = Arc::new(String::new());
let mut t_228: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_229: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_230: Arc<String> = Arc::new(String::new());
let mut t_231: Tstd_ui_Name = Tstd_ui_Name::__nm_zero();
let mut t_232: Tstd_ui_At = Tstd_ui_At::__nm_zero();
let mut t_233: Arc<String> = Arc::new(String::new());
let mut t_234: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut x_235: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_236: Tstd_ui_Style = Tstd_ui_Style::__nm_zero();
let mut t_237: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_238: Arc<String> = Arc::new(String::new());
let mut t_239: Arc<Vec<Tstd_app_Binding>> = Arc::new(Vec::new());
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
t_10 = k_ui_demo_view_e51d142d_u_k504dcb51();
t_11 = k_ui_demo_view_e51d142d_u_k7192fe9d();
t_12 = k_ui_demo_col_f526d72f_u(240u8, 244u8, 250u8, 255u8);
t_13 = Tstd_ui_Text { f_0: t_10, f_1: f64::from_bits(4627448617123184640u64), f_2: t_11, f_3: t_12 };
t_14 = k_ui_demo_view_e51d142d_u_k7afd4efa();
t_15 = k_ui_demo_view_e51d142d_u_k59bc3404();
t_16 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_9, t_13, t_14, t_15)) };
t_17 = { let mut __t = t_8; let __v = t_16; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_18 = k_ui_demo_rc_e68d1485_u((16u32 as i32), (84u32 as i32), (640u32 as i32), (24u32 as i32));
t_19 = k_ui_demo_view_e51d142d_u_k3f5e2876();
t_20 = k_ui_demo_num_text_a6c99f3d(a0.f_0.clone());
t_21 = k_ui_demo_cat_67cf33ca_u(t_19, t_20);
t_22 = k_ui_demo_view_e51d142d_u_k782707cb();
t_23 = k_ui_demo_cat_67cf33ca_u(t_21, t_22);
t_24 = k_ui_demo_num_text_a6c99f3d(a0.f_3);
t_25 = k_ui_demo_view_e51d142d_u_k106155f7();
t_26 = __nm_bofs(((a1) as i128));
t_27 = k_ui_demo_num_text_a6c99f3d(t_26);
t_28 = k_ui_demo_view_e51d142d_u_kd064d2d4();
t_29 = __nm_bofs(((a2) as i128));
t_30 = k_ui_demo_num_text_a6c99f3d(t_29);
t_31 = k_ui_demo_cat_67cf33ca_u(t_28, t_30);
t_32 = k_ui_demo_cat_67cf33ca_u(t_27, t_31);
t_33 = k_ui_demo_cat_67cf33ca_u(t_25, t_32);
t_34 = k_ui_demo_cat_67cf33ca_u(t_24, t_33);
t_35 = k_ui_demo_cat_67cf33ca_u(t_23, t_34);
t_36 = k_ui_demo_view_e51d142d_u_kd0941057();
t_37 = k_ui_demo_col_f526d72f_u(170u8, 180u8, 196u8, 255u8);
t_38 = Tstd_ui_Text { f_0: t_35, f_1: f64::from_bits(4624070917402656768u64), f_2: t_36, f_3: t_37 };
t_39 = k_ui_demo_view_e51d142d_u_k7afd4efa();
t_40 = k_ui_demo_view_e51d142d_u_k59bc3404();
t_41 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_18, t_38, t_39, t_40)) };
t_42 = { let mut __t = t_17; let __v = t_41; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_43 = k_ui_demo_view_e51d142d_u_k11735ad5();
t_44 = k_std_ui_name_4afe3c10(t_43);
t_45 = k_ui_demo_at_54894e62_u(t_44, 1u32);
t_46 = k_ui_demo_rc_e68d1485_u((16u32 as i32), (120u32 as i32), (150u32 as i32), (34u32 as i32));
t_47 = k_ui_demo_view_e51d142d_u_k46e52dbd();
t_48 = k_ui_demo_label_mk_47dd91ec(t_47);
t_49 = k_ui_demo_view_e51d142d_u_k4417e4da();
t_50 = k_ui_demo_view_e51d142d_u_k7192fe9d();
t_51 = k_ui_demo_col_f526d72f_u(240u8, 244u8, 250u8, 255u8);
t_52 = Tstd_ui_Text { f_0: t_49, f_1: f64::from_bits(4624633867356078080u64), f_2: t_50, f_3: t_51 };
t_53 = Big::S(0i64);
t_54 = __nm_blt(t_53, a0.f_0.clone());
t_55 = k_ui_demo_view_e51d142d_u_k31da06f1();
t_56 = k_ui_demo_view_e51d142d_u_k31da06f1();
t_57 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C4(t_45, t_46, t_48, t_52, 1u8, t_54, t_55, t_56)) };
t_58 = { let mut __t = t_42; let __v = t_57; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_59 = k_ui_demo_view_e51d142d_u_k58bdc4bb();
t_60 = k_std_ui_name_4afe3c10(t_59);
t_61 = k_ui_demo_at_54894e62_u(t_60, 2u32);
t_62 = k_ui_demo_rc_e68d1485_u((176u32 as i32), (120u32 as i32), (150u32 as i32), (34u32 as i32));
t_63 = k_ui_demo_view_e51d142d_u_k58853d55();
t_64 = k_ui_demo_label_mk_47dd91ec(t_63);
t_65 = k_ui_demo_view_e51d142d_u_k1721c661();
t_66 = k_ui_demo_view_e51d142d_u_k7192fe9d();
t_67 = k_ui_demo_col_f526d72f_u(240u8, 244u8, 250u8, 255u8);
t_68 = Tstd_ui_Text { f_0: t_65, f_1: f64::from_bits(4624633867356078080u64), f_2: t_66, f_3: t_67 };
t_69 = k_ui_demo_view_e51d142d_u_k31da06f1();
t_70 = k_ui_demo_view_e51d142d_u_k31da06f1();
t_71 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C4(t_61, t_62, t_64, t_68, 0u8, 0u8, t_69, t_70)) };
t_72 = { let mut __t = t_58; let __v = t_71; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_73 = k_ui_demo_view_e51d142d_u_ke6172b3b();
t_74 = k_std_ui_name_4afe3c10(t_73);
t_75 = k_ui_demo_at_54894e62_u(t_74, 3u32);
t_76 = k_ui_demo_rc_e68d1485_u((16u32 as i32), (170u32 as i32), (310u32 as i32), (30u32 as i32));
t_77 = k_ui_demo_view_e51d142d_u_kc299bca8();
t_78 = k_ui_demo_label_mk_47dd91ec(t_77);
t_79 = k_ui_demo_view_e51d142d_u_k31da06f1();
t_80 = k_ui_demo_view_e51d142d_u_k31da06f1();
t_81 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C5(t_75, t_76, t_78, a0.f_2.clone(), t_79, t_80)) };
t_82 = { let mut __t = t_72; let __v = t_81; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_83 = k_ui_demo_view_e51d142d_u_kd0fdaefe();
t_84 = k_std_ui_name_4afe3c10(t_83);
t_85 = k_ui_demo_at_54894e62_u(t_84, 4u32);
t_86 = k_ui_demo_rc_e68d1485_u((16u32 as i32), (210u32 as i32), (150u32 as i32), (30u32 as i32));
t_87 = k_ui_demo_view_e51d142d_u_ka9778004();
t_88 = k_ui_demo_label_mk_47dd91ec(t_87);
t_89 = k_ui_demo_view_e51d142d_u_k31da06f1();
t_90 = k_ui_demo_view_e51d142d_u_k31da06f1();
t_91 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C6(t_85, t_86, t_88, a0.f_1, (0u64 as i64), (100u64 as i64), t_89, t_90)) };
t_92 = { let mut __t = t_82; let __v = t_91; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_93 = k_ui_demo_view_e51d142d_u_keb7076d1();
t_94 = k_std_ui_name_4afe3c10(t_93);
t_95 = k_ui_demo_at_54894e62_u(t_94, 5u32);
t_96 = k_ui_demo_rc_e68d1485_u((360u32 as i32), (120u32 as i32), (128u32 as i32), (128u32 as i32));
t_97 = k_ui_demo_view_e51d142d_u_k290c11d7();
t_98 = k_ui_demo_label_mk_47dd91ec(t_97);
t_99 = k_ui_demo_view_e51d142d_u_k1ade38fa();
t_100 = k_ui_demo_pixel_3ddec324_u(a0.f_4.clone(), 4280827080u32);
t_101 = { let mut __t = t_99; let __v = t_100; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_102 = k_ui_demo_pixel_3ddec324_u(a0.f_4.clone(), 4280837290u32);
t_103 = { let mut __t = t_101; let __v = t_102; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_104 = k_ui_demo_pixel_3ddec324_u(a0.f_4.clone(), 4280847500u32);
t_105 = { let mut __t = t_103; let __v = t_104; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_106 = k_ui_demo_pixel_3ddec324_u(a0.f_4.clone(), 4280857710u32);
t_107 = { let mut __t = t_105; let __v = t_106; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_108 = k_ui_demo_pixel_3ddec324_u(a0.f_4.clone(), 4284103880u32);
t_109 = { let mut __t = t_107; let __v = t_108; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_110 = k_ui_demo_pixel_3ddec324_u(a0.f_4.clone(), 4284114090u32);
t_111 = { let mut __t = t_109; let __v = t_110; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_112 = k_ui_demo_pixel_3ddec324_u(a0.f_4.clone(), 4284124300u32);
t_113 = { let mut __t = t_111; let __v = t_112; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_114 = k_ui_demo_pixel_3ddec324_u(a0.f_4.clone(), 4284134510u32);
t_115 = { let mut __t = t_113; let __v = t_114; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_116 = k_ui_demo_pixel_3ddec324_u(a0.f_4.clone(), 4287380680u32);
t_117 = { let mut __t = t_115; let __v = t_116; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_118 = k_ui_demo_pixel_3ddec324_u(a0.f_4.clone(), 4287390890u32);
t_119 = { let mut __t = t_117; let __v = t_118; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_120 = k_ui_demo_pixel_3ddec324_u(a0.f_4.clone(), 4287401100u32);
t_121 = { let mut __t = t_119; let __v = t_120; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_122 = k_ui_demo_pixel_3ddec324_u(a0.f_4.clone(), 4287411310u32);
t_123 = { let mut __t = t_121; let __v = t_122; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_124 = k_ui_demo_pixel_3ddec324_u(a0.f_4.clone(), 4290657480u32);
t_125 = { let mut __t = t_123; let __v = t_124; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_126 = k_ui_demo_pixel_3ddec324_u(a0.f_4.clone(), 4290667690u32);
t_127 = { let mut __t = t_125; let __v = t_126; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_128 = k_ui_demo_pixel_3ddec324_u(a0.f_4.clone(), 4290677900u32);
t_129 = { let mut __t = t_127; let __v = t_128; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_130 = k_ui_demo_pixel_3ddec324_u(a0.f_4, 4290688110u32);
t_131 = { let mut __t = t_129; let __v = t_130; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_132 = k_ui_demo_rc_e68d1485_u((0u32 as i32), (0u32 as i32), (4u32 as i32), (4u32 as i32));
t_133 = k_ui_demo_view_e51d142d_u_k31da06f1();
t_134 = k_ui_demo_view_e51d142d_u_k31da06f1();
t_135 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C7(t_95, t_96, t_98, 4u32, 4u32, t_131, 0u64, t_132, t_133, t_134)) };
t_136 = { let mut __t = t_92; let __v = t_135; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_137 = k_ui_demo_rc_e68d1485_u((356u32 as i32), (116u32 as i32), (136u32 as i32), (136u32 as i32));
t_138 = k_ui_demo_col_f526d72f_u(110u8, 170u8, 255u8, 255u8);
t_139 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C1(t_137, f64::from_bits(4611686018427387904u64), t_138)) };
t_140 = { let mut __t = t_136; let __v = t_139; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_141 = k_ui_demo_col_f526d72f_u(70u8, 78u8, 92u8, 255u8);
t_142 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C2((16u32 as i32), (270u32 as i32), (492u32 as i32), (270u32 as i32), f64::from_bits(4611686018427387904u64), t_141)) };
t_143 = { let mut __t = t_140; let __v = t_142; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_144 = k_ui_demo_rc_e68d1485_u((16u32 as i32), (284u32 as i32), (200u32 as i32), (44u32 as i32));
t_145 = k_ui_demo_view_e51d142d_u_k29006735();
t_146 = k_ui_demo_rc_e68d1485_u((16u32 as i32), (284u32 as i32), (200u32 as i32), (44u32 as i32));
t_147 = k_ui_demo_col_f526d72f_u(48u8, 56u8, 70u8, 255u8);
t_148 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(t_146, t_147)) };
t_149 = { let mut __t = t_145; let __v = t_148; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_150 = k_ui_demo_rc_e68d1485_u((24u32 as i32), (284u32 as i32), (600u32 as i32), (44u32 as i32));
t_151 = k_ui_demo_view_e51d142d_u_k4be145f9();
t_152 = k_ui_demo_view_e51d142d_u_k7192fe9d();
t_153 = k_ui_demo_col_f526d72f_u(255u8, 220u8, 140u8, 255u8);
t_154 = Tstd_ui_Text { f_0: t_151, f_1: f64::from_bits(4624633867356078080u64), f_2: t_152, f_3: t_153 };
t_155 = k_ui_demo_view_e51d142d_u_k7afd4efa();
t_156 = k_ui_demo_view_e51d142d_u_k59bc3404();
t_157 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_150, t_154, t_155, t_156)) };
t_158 = { let mut __t = t_149; let __v = t_157; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_159 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C8(t_144, t_158)) };
t_160 = { let mut __t = t_143; let __v = t_159; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_161 = k_ui_demo_rc_e68d1485_u((240u32 as i32), (284u32 as i32), (252u32 as i32), (44u32 as i32));
t_162 = k_ui_demo_col_f526d72f_u(140u8, 148u8, 162u8, 255u8);
t_163 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C1(t_161, f64::from_bits(4607182418800017408u64), t_162)) };
t_164 = { let mut __t = t_160; let __v = t_163; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_165 = k_ui_demo_rc_e68d1485_u((240u32 as i32), (284u32 as i32), (252u32 as i32), (44u32 as i32));
t_166 = k_ui_demo_view_e51d142d_u_k4e71ff69();
t_167 = k_ui_demo_view_e51d142d_u_k7192fe9d();
t_168 = k_ui_demo_col_f526d72f_u(200u8, 255u8, 200u8, 255u8);
t_169 = Tstd_ui_Text { f_0: t_166, f_1: f64::from_bits(4624633867356078080u64), f_2: t_167, f_3: t_168 };
t_170 = k_ui_demo_view_e51d142d_u_k59bc3404();
t_171 = k_ui_demo_view_e51d142d_u_k59bc3404();
t_172 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_165, t_169, t_170, t_171)) };
t_173 = { let mut __t = t_164; let __v = t_172; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_174 = k_ui_demo_rc_e68d1485_u((16u32 as i32), (340u32 as i32), (476u32 as i32), (24u32 as i32));
t_175 = k_ui_demo_view_e51d142d_u_k7edf8ae4();
t_176 = k_ui_demo_view_e51d142d_u_k7192fe9d();
t_177 = k_ui_demo_col_f526d72f_u(140u8, 148u8, 162u8, 255u8);
t_178 = Tstd_ui_Text { f_0: t_175, f_1: f64::from_bits(4622945017495814144u64), f_2: t_176, f_3: t_177 };
t_179 = k_ui_demo_view_e51d142d_u_k0e8f3f19();
t_180 = k_ui_demo_view_e51d142d_u_k7afd4efa();
t_181 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_174, t_178, t_179, t_180)) };
t_182 = { let mut __t = t_173; let __v = t_181; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_183 = (a2).wrapping_sub((26u32 as i32));
t_184 = k_ui_demo_rc_e68d1485_u((0u32 as i32), t_183, a1, (26u32 as i32));
t_185 = k_ui_demo_col_f526d72f_u(38u8, 43u8, 54u8, 255u8);
t_186 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(t_184, t_185)) };
t_187 = { let mut __t = t_182; let __v = t_186; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_188 = (a2).wrapping_sub((26u32 as i32));
t_189 = k_ui_demo_rc_e68d1485_u((10u32 as i32), t_188, a1, (26u32 as i32));
t_190 = k_ui_demo_view_e51d142d_u_k38dd1123();
t_191 = k_ui_demo_cat_67cf33ca_u(t_190, a0.f_2);
t_192 = k_ui_demo_view_e51d142d_u_k7192fe9d();
t_193 = k_ui_demo_col_f526d72f_u(170u8, 180u8, 196u8, 255u8);
t_194 = Tstd_ui_Text { f_0: t_191, f_1: f64::from_bits(4622945017495814144u64), f_2: t_192, f_3: t_193 };
t_195 = k_ui_demo_view_e51d142d_u_k7afd4efa();
t_196 = k_ui_demo_view_e51d142d_u_k59bc3404();
t_197 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_189, t_194, t_195, t_196)) };
t_198 = { let mut __t = t_187; let __v = t_197; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_199 = k_ui_demo_rc_e68d1485_u((500u32 as i32), (120u32 as i32), (16u32 as i32), (16u32 as i32));
t_200 = k_ui_demo_mask_88ac862e();
t_201 = k_ui_demo_col_f526d72f_u(255u8, 200u8, 90u8, 255u8);
t_202 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C10(t_199, t_200, t_201)) };
t_203 = { let mut __t = t_198; let __v = t_202; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_204 = k_ui_demo_view_e51d142d_u_kfea10b9e();
t_205 = k_std_ui_name_4afe3c10(t_204);
t_206 = k_ui_demo_at_54894e62_u(t_205, 9u32);
t_207 = k_ui_demo_rc_e68d1485_u((500u32 as i32), (150u32 as i32), (24u32 as i32), (24u32 as i32));
t_208 = k_ui_demo_view_e51d142d_u_k949ff3c7();
t_209 = k_ui_demo_label_mk_47dd91ec(t_208);
t_210 = k_ui_demo_mask_88ac862e();
t_211 = Big::S(1i64);
t_212 = __nm_blt(t_211, a0.f_0);
t_213 = k_ui_demo_view_e51d142d_u_k31da06f1();
t_214 = k_ui_demo_view_e51d142d_u_k31da06f1();
t_215 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C11(t_206, t_207, t_209, t_210, 1u8, t_212, t_213, t_214)) };
x_216 = { let mut __t = t_203; let __v = t_215; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_217 = k_ui_demo_view_e51d142d_u_k166b4d29();
t_218 = k_std_ui_name_4afe3c10(t_217);
t_219 = k_ui_demo_at_54894e62_u(t_218, 6u32);
t_220 = k_ui_demo_view_e51d142d_u_k80a71539();
t_222 = __nm_lazy3(427362849147808234u64, t_219, (16u32 as i32), t_220, { (Arc::new(move |_a0: Tstd_ui_At, _a1: i32, _a2: Arc<String>| -> Tstd_ui_Node { k_ui_demo_btn_f9d8f3ec_u(_a0, _a1, _a2) }) as Arc<dyn Fn(Tstd_ui_At, i32, Arc<String>) -> Tstd_ui_Node>) });
t_223 = { let mut __t = x_216; let __v = t_222; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_224 = k_ui_demo_view_e51d142d_u_k185f35f1();
t_225 = k_std_ui_name_4afe3c10(t_224);
t_226 = k_ui_demo_at_54894e62_u(t_225, 7u32);
t_227 = k_ui_demo_view_e51d142d_u_k16c15787();
t_228 = k_ui_demo_btn_f9d8f3ec_u(t_226, (176u32 as i32), t_227);
t_229 = { let mut __t = t_223; let __v = t_228; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_230 = k_ui_demo_view_e51d142d_u_k39b54b28();
t_231 = k_std_ui_name_4afe3c10(t_230);
t_232 = k_ui_demo_at_54894e62_u(t_231, 8u32);
t_233 = k_ui_demo_view_e51d142d_u_k69f92ed0();
t_234 = k_ui_demo_btn_f9d8f3ec_u(t_232, (336u32 as i32), t_233);
x_235 = { let mut __t = t_229; let __v = t_234; __nm_push("ui.demo.view", &mut __t, __v); __t };
t_236 = k_ui_demo_style_daaa816d();
t_237 = k_ui_demo_col_f526d72f_u(26u8, 29u8, 36u8, 255u8);
t_238 = k_ui_demo_view_e51d142d_u_k504dcb51();
t_239 = k_ui_demo_view_e51d142d_u_k2eb5acf4();
return Tstd_ui_Frame { f_0: t_236, f_1: t_237, f_2: x_235, f_3: t_238, f_4: t_239 };
}

fn k_ui_demo_view_e51d142d_u_k0e8f3f19__nm_init() -> Tstd_ui_Align {
return Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C2) };
}

pub fn k_ui_demo_view_e51d142d_u_k0e8f3f19() -> Tstd_ui_Align { __nm_konst(14299332252285839526u64, "k_ui_demo_view_e51d142d_u_k0e8f3f19", k_ui_demo_view_e51d142d_u_k0e8f3f19__nm_init) }

fn k_ui_demo_view_e51d142d_u_k106155f7__nm_init() -> Arc<String> {
return Arc::new(String::from(", window "));
}

pub fn k_ui_demo_view_e51d142d_u_k106155f7() -> Arc<String> { __nm_konst(4879829351035438339u64, "k_ui_demo_view_e51d142d_u_k106155f7", k_ui_demo_view_e51d142d_u_k106155f7__nm_init) }

fn k_ui_demo_view_e51d142d_u_k11735ad5__nm_init() -> Arc<String> {
return Arc::new(String::from("count"));
}

pub fn k_ui_demo_view_e51d142d_u_k11735ad5() -> Arc<String> { __nm_konst(13268291775961893522u64, "k_ui_demo_view_e51d142d_u_k11735ad5", k_ui_demo_view_e51d142d_u_k11735ad5__nm_init) }

fn k_ui_demo_view_e51d142d_u_k166b4d29__nm_init() -> Arc<String> {
return Arc::new(String::from("open-url"));
}

pub fn k_ui_demo_view_e51d142d_u_k166b4d29() -> Arc<String> { __nm_konst(9567452813664982822u64, "k_ui_demo_view_e51d142d_u_k166b4d29", k_ui_demo_view_e51d142d_u_k166b4d29__nm_init) }

fn k_ui_demo_view_e51d142d_u_k16c15787__nm_init() -> Arc<String> {
return Arc::new(String::from("Pick file"));
}

pub fn k_ui_demo_view_e51d142d_u_k16c15787() -> Arc<String> { __nm_konst(13631662066710660223u64, "k_ui_demo_view_e51d142d_u_k16c15787", k_ui_demo_view_e51d142d_u_k16c15787__nm_init) }

fn k_ui_demo_view_e51d142d_u_k1721c661__nm_init() -> Arc<String> {
return Arc::new(String::from("Disabled"));
}

pub fn k_ui_demo_view_e51d142d_u_k1721c661() -> Arc<String> { __nm_konst(15965537243524173028u64, "k_ui_demo_view_e51d142d_u_k1721c661", k_ui_demo_view_e51d142d_u_k1721c661__nm_init) }

fn k_ui_demo_view_e51d142d_u_k185f35f1__nm_init() -> Arc<String> {
return Arc::new(String::from("pick-file"));
}

pub fn k_ui_demo_view_e51d142d_u_k185f35f1() -> Arc<String> { __nm_konst(12860051811664353143u64, "k_ui_demo_view_e51d142d_u_k185f35f1", k_ui_demo_view_e51d142d_u_k185f35f1__nm_init) }

fn k_ui_demo_view_e51d142d_u_k1ade38fa__nm_init() -> Arc<Vec<u32>> {
return Arc::new(Vec::<u32>::new());
}

pub fn k_ui_demo_view_e51d142d_u_k1ade38fa() -> Arc<Vec<u32>> { __nm_konst(17578276879334186243u64, "k_ui_demo_view_e51d142d_u_k1ade38fa", k_ui_demo_view_e51d142d_u_k1ade38fa__nm_init) }

fn k_ui_demo_view_e51d142d_u_k29006735__nm_init() -> Arc<Vec<Tstd_ui_Node>> {
return Arc::new(Vec::<Tstd_ui_Node>::new());
}

pub fn k_ui_demo_view_e51d142d_u_k29006735() -> Arc<Vec<Tstd_ui_Node>> { __nm_konst(10106614410592581643u64, "k_ui_demo_view_e51d142d_u_k29006735", k_ui_demo_view_e51d142d_u_k29006735__nm_init) }

fn k_ui_demo_view_e51d142d_u_k290c11d7__nm_init() -> Arc<String> {
return Arc::new(String::from("Pixels"));
}

pub fn k_ui_demo_view_e51d142d_u_k290c11d7() -> Arc<String> { __nm_konst(859101345913856594u64, "k_ui_demo_view_e51d142d_u_k290c11d7", k_ui_demo_view_e51d142d_u_k290c11d7__nm_init) }

fn k_ui_demo_view_e51d142d_u_k2eb5acf4__nm_init() -> Arc<Vec<Tstd_app_Binding>> {
return Arc::new(Vec::<Tstd_app_Binding>::new());
}

pub fn k_ui_demo_view_e51d142d_u_k2eb5acf4() -> Arc<Vec<Tstd_app_Binding>> { __nm_konst(3003053978540986897u64, "k_ui_demo_view_e51d142d_u_k2eb5acf4", k_ui_demo_view_e51d142d_u_k2eb5acf4__nm_init) }

fn k_ui_demo_view_e51d142d_u_k31da06f1__nm_init() -> Arc<String> {
return Arc::new(String::new());
}

pub fn k_ui_demo_view_e51d142d_u_k31da06f1() -> Arc<String> { __nm_konst(1784955198259229603u64, "k_ui_demo_view_e51d142d_u_k31da06f1", k_ui_demo_view_e51d142d_u_k31da06f1__nm_init) }

fn k_ui_demo_view_e51d142d_u_k38dd1123__nm_init() -> Arc<String> {
return Arc::new(String::from("Name: "));
}

pub fn k_ui_demo_view_e51d142d_u_k38dd1123() -> Arc<String> { __nm_konst(832353810506395782u64, "k_ui_demo_view_e51d142d_u_k38dd1123", k_ui_demo_view_e51d142d_u_k38dd1123__nm_init) }

fn k_ui_demo_view_e51d142d_u_k39b54b28__nm_init() -> Arc<String> {
return Arc::new(String::from("write-file"));
}

pub fn k_ui_demo_view_e51d142d_u_k39b54b28() -> Arc<String> { __nm_konst(1927975463091084426u64, "k_ui_demo_view_e51d142d_u_k39b54b28", k_ui_demo_view_e51d142d_u_k39b54b28__nm_init) }

fn k_ui_demo_view_e51d142d_u_k3f5e2876__nm_init() -> Arc<String> {
return Arc::new(String::from("Clicks "));
}

pub fn k_ui_demo_view_e51d142d_u_k3f5e2876() -> Arc<String> { __nm_konst(10873873242015713461u64, "k_ui_demo_view_e51d142d_u_k3f5e2876", k_ui_demo_view_e51d142d_u_k3f5e2876__nm_init) }

fn k_ui_demo_view_e51d142d_u_k4417e4da__nm_init() -> Arc<String> {
return Arc::new(String::from("Click me"));
}

pub fn k_ui_demo_view_e51d142d_u_k4417e4da() -> Arc<String> { __nm_konst(16858944876455459289u64, "k_ui_demo_view_e51d142d_u_k4417e4da", k_ui_demo_view_e51d142d_u_k4417e4da__nm_init) }

fn k_ui_demo_view_e51d142d_u_k46e52dbd__nm_init() -> Arc<String> {
return Arc::new(String::from("Count clicks"));
}

pub fn k_ui_demo_view_e51d142d_u_k46e52dbd() -> Arc<String> { __nm_konst(8067687588881809830u64, "k_ui_demo_view_e51d142d_u_k46e52dbd", k_ui_demo_view_e51d142d_u_k46e52dbd__nm_init) }

fn k_ui_demo_view_e51d142d_u_k4be145f9__nm_init() -> Arc<String> {
return Arc::new(String::from("This text is wider than its clip rectangle and is cut at the edge"));
}

pub fn k_ui_demo_view_e51d142d_u_k4be145f9() -> Arc<String> { __nm_konst(12604444688192631241u64, "k_ui_demo_view_e51d142d_u_k4be145f9", k_ui_demo_view_e51d142d_u_k4be145f9__nm_init) }

fn k_ui_demo_view_e51d142d_u_k4e71ff69__nm_init() -> Arc<String> {
return Arc::new(String::from("Centered text"));
}

pub fn k_ui_demo_view_e51d142d_u_k4e71ff69() -> Arc<String> { __nm_konst(10177668371632417183u64, "k_ui_demo_view_e51d142d_u_k4e71ff69", k_ui_demo_view_e51d142d_u_k4e71ff69__nm_init) }

fn k_ui_demo_view_e51d142d_u_k504dcb51__nm_init() -> Arc<String> {
return Arc::new(String::from("Noema UI demo"));
}

pub fn k_ui_demo_view_e51d142d_u_k504dcb51() -> Arc<String> { __nm_konst(15415806825402524821u64, "k_ui_demo_view_e51d142d_u_k504dcb51", k_ui_demo_view_e51d142d_u_k504dcb51__nm_init) }

fn k_ui_demo_view_e51d142d_u_k58853d55__nm_init() -> Arc<String> {
return Arc::new(String::from("Disabled button"));
}

pub fn k_ui_demo_view_e51d142d_u_k58853d55() -> Arc<String> { __nm_konst(11940850629054500197u64, "k_ui_demo_view_e51d142d_u_k58853d55", k_ui_demo_view_e51d142d_u_k58853d55__nm_init) }

fn k_ui_demo_view_e51d142d_u_k58bdc4bb__nm_init() -> Arc<String> {
return Arc::new(String::from("disabled"));
}

pub fn k_ui_demo_view_e51d142d_u_k58bdc4bb() -> Arc<String> { __nm_konst(8941919121252748938u64, "k_ui_demo_view_e51d142d_u_k58bdc4bb", k_ui_demo_view_e51d142d_u_k58bdc4bb__nm_init) }

fn k_ui_demo_view_e51d142d_u_k59bc3404__nm_init() -> Tstd_ui_Align {
return Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C1) };
}

pub fn k_ui_demo_view_e51d142d_u_k59bc3404() -> Tstd_ui_Align { __nm_konst(6607638829254016983u64, "k_ui_demo_view_e51d142d_u_k59bc3404", k_ui_demo_view_e51d142d_u_k59bc3404__nm_init) }

fn k_ui_demo_view_e51d142d_u_k69f92ed0__nm_init() -> Arc<String> {
return Arc::new(String::from("Write file"));
}

pub fn k_ui_demo_view_e51d142d_u_k69f92ed0() -> Arc<String> { __nm_konst(4896778458490953217u64, "k_ui_demo_view_e51d142d_u_k69f92ed0", k_ui_demo_view_e51d142d_u_k69f92ed0__nm_init) }

fn k_ui_demo_view_e51d142d_u_k7192fe9d__nm_init() -> Tstd_ui_Font {
return Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
}

pub fn k_ui_demo_view_e51d142d_u_k7192fe9d() -> Tstd_ui_Font { __nm_konst(2455579801694292526u64, "k_ui_demo_view_e51d142d_u_k7192fe9d", k_ui_demo_view_e51d142d_u_k7192fe9d__nm_init) }

fn k_ui_demo_view_e51d142d_u_k782707cb__nm_init() -> Arc<String> {
return Arc::new(String::from(", menu picks "));
}

pub fn k_ui_demo_view_e51d142d_u_k782707cb() -> Arc<String> { __nm_konst(828612862276473984u64, "k_ui_demo_view_e51d142d_u_k782707cb", k_ui_demo_view_e51d142d_u_k782707cb__nm_init) }

fn k_ui_demo_view_e51d142d_u_k7afd4efa__nm_init() -> Tstd_ui_Align {
return Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
}

pub fn k_ui_demo_view_e51d142d_u_k7afd4efa() -> Tstd_ui_Align { __nm_konst(14607263166228709024u64, "k_ui_demo_view_e51d142d_u_k7afd4efa", k_ui_demo_view_e51d142d_u_k7afd4efa__nm_init) }

fn k_ui_demo_view_e51d142d_u_k7edf8ae4__nm_init() -> Arc<String> {
return Arc::new(String::from("Right aligned caption"));
}

pub fn k_ui_demo_view_e51d142d_u_k7edf8ae4() -> Arc<String> { __nm_konst(17286223139896938483u64, "k_ui_demo_view_e51d142d_u_k7edf8ae4", k_ui_demo_view_e51d142d_u_k7edf8ae4__nm_init) }

fn k_ui_demo_view_e51d142d_u_k80a71539__nm_init() -> Arc<String> {
return Arc::new(String::from("Open URL"));
}

pub fn k_ui_demo_view_e51d142d_u_k80a71539() -> Arc<String> { __nm_konst(8818530895250188045u64, "k_ui_demo_view_e51d142d_u_k80a71539", k_ui_demo_view_e51d142d_u_k80a71539__nm_init) }

fn k_ui_demo_view_e51d142d_u_k949ff3c7__nm_init() -> Arc<String> {
return Arc::new(String::from("Icon button"));
}

pub fn k_ui_demo_view_e51d142d_u_k949ff3c7() -> Arc<String> { __nm_konst(16817367569675069393u64, "k_ui_demo_view_e51d142d_u_k949ff3c7", k_ui_demo_view_e51d142d_u_k949ff3c7__nm_init) }

fn k_ui_demo_view_e51d142d_u_ka9778004__nm_init() -> Arc<String> {
return Arc::new(String::from("Amount"));
}

pub fn k_ui_demo_view_e51d142d_u_ka9778004() -> Arc<String> { __nm_konst(2138196664896457018u64, "k_ui_demo_view_e51d142d_u_ka9778004", k_ui_demo_view_e51d142d_u_ka9778004__nm_init) }

fn k_ui_demo_view_e51d142d_u_kc299bca8__nm_init() -> Arc<String> {
return Arc::new(String::from("Name"));
}

pub fn k_ui_demo_view_e51d142d_u_kc299bca8() -> Arc<String> { __nm_konst(2734918276027740587u64, "k_ui_demo_view_e51d142d_u_kc299bca8", k_ui_demo_view_e51d142d_u_kc299bca8__nm_init) }

fn k_ui_demo_view_e51d142d_u_kd064d2d4__nm_init() -> Arc<String> {
return Arc::new(String::from(" x "));
}

pub fn k_ui_demo_view_e51d142d_u_kd064d2d4() -> Arc<String> { __nm_konst(9944199052360819440u64, "k_ui_demo_view_e51d142d_u_kd064d2d4", k_ui_demo_view_e51d142d_u_kd064d2d4__nm_init) }

fn k_ui_demo_view_e51d142d_u_kd0941057__nm_init() -> Tstd_ui_Font {
return Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C1) };
}

pub fn k_ui_demo_view_e51d142d_u_kd0941057() -> Tstd_ui_Font { __nm_konst(1869376863781035914u64, "k_ui_demo_view_e51d142d_u_kd0941057", k_ui_demo_view_e51d142d_u_kd0941057__nm_init) }

fn k_ui_demo_view_e51d142d_u_kd0fdaefe__nm_init() -> Arc<String> {
return Arc::new(String::from("amount"));
}

pub fn k_ui_demo_view_e51d142d_u_kd0fdaefe() -> Arc<String> { __nm_konst(2404977197135280256u64, "k_ui_demo_view_e51d142d_u_kd0fdaefe", k_ui_demo_view_e51d142d_u_kd0fdaefe__nm_init) }

fn k_ui_demo_view_e51d142d_u_ke6172b3b__nm_init() -> Arc<String> {
return Arc::new(String::from("name"));
}

pub fn k_ui_demo_view_e51d142d_u_ke6172b3b() -> Arc<String> { __nm_konst(5815636693235619565u64, "k_ui_demo_view_e51d142d_u_ke6172b3b", k_ui_demo_view_e51d142d_u_ke6172b3b__nm_init) }

fn k_ui_demo_view_e51d142d_u_keb7076d1__nm_init() -> Arc<String> {
return Arc::new(String::from("pixels"));
}

pub fn k_ui_demo_view_e51d142d_u_keb7076d1() -> Arc<String> { __nm_konst(13444948795730865718u64, "k_ui_demo_view_e51d142d_u_keb7076d1", k_ui_demo_view_e51d142d_u_keb7076d1__nm_init) }

fn k_ui_demo_view_e51d142d_u_kfea10b9e__nm_init() -> Arc<String> {
return Arc::new(String::from("icon"));
}

pub fn k_ui_demo_view_e51d142d_u_kfea10b9e() -> Arc<String> { __nm_konst(11213805962494651905u64, "k_ui_demo_view_e51d142d_u_kfea10b9e", k_ui_demo_view_e51d142d_u_kfea10b9e__nm_init) }

