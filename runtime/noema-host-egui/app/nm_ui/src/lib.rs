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

pub fn k_ui_demo_btn_f9d8f3ec(mut a0: u32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>> {
return { let __c0 = a0; (Arc::new(move |_a0: i32| -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node> { k_ui_demo_btn_f9d8f3ec_l_0(__c0.clone(), _a0) }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>>) };
}

pub fn k_ui_demo_btn_f9d8f3ec_l_0(mut cp_15: u32, mut a0: i32) -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node> {
return { let __c0 = cp_15; let __c1 = a0; (Arc::new(move |_a0: Arc<str>| -> Tstd_ui_Node { k_ui_demo_btn_f9d8f3ec_l_1(__c0.clone(), __c1.clone(), _a0) }) as Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>) };
}

pub fn k_ui_demo_btn_f9d8f3ec_l_1(mut cp_2: u32, mut cp_3: i32, mut a0: Arc<str>) -> Tstd_ui_Node {
let mut t_4: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_5: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_6: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_7: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_8: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_9: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_10: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_11: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_12: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_13: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_14: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
t_4 = k_ui_demo_rc_e68d1485(cp_3);
t_5 = (&*(t_4.clone()))((372u32 as i32));
t_6 = (&*(t_5.clone()))((150u32 as i32));
t_7 = (&*(t_6.clone()))((34u32 as i32));
t_8 = k_ui_demo_label_mk_47dd91ec(a0.clone());
t_9 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_10 = k_ui_demo_col_f526d72f(240u8);
t_11 = (&*(t_10.clone()))(244u8);
t_12 = (&*(t_11.clone()))(250u8);
t_13 = (&*(t_12.clone()))(255u8);
t_14 = Tstd_ui_Text { f_0: a0.clone(), f_1: f64::from_bits(4624633867356078080u64), f_2: t_9.clone(), f_3: t_13.clone() };
return Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C4(cp_2, t_7.clone(), t_8.clone(), t_14.clone(), 1u8, 0u8, Arc::<str>::from(""), Arc::<str>::from(""))) };
}

pub fn k_ui_demo_cat_67cf33ca(mut a0: Arc<str>) -> Arc<dyn Fn(Arc<str>) -> Arc<str>> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: Arc<str>| -> Arc<str> { k_ui_demo_cat_67cf33ca_l_0(__c0.clone(), _a0) }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>) };
}

pub fn k_ui_demo_cat_67cf33ca_l_0(mut cp_1: Arc<str>, mut a0: Arc<str>) -> Arc<str> {
return __nm_cat(&*(cp_1.clone()), &*(a0.clone()));
}

pub fn k_ui_demo_col_f526d72f(mut a0: u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> {
return { let __c0 = a0; (Arc::new(move |_a0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { k_ui_demo_col_f526d72f_l_0(__c0.clone(), _a0) }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>) };
}

pub fn k_ui_demo_col_f526d72f_l_0(mut cp_8: u8, mut a0: u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> {
return { let __c0 = cp_8; let __c1 = a0; (Arc::new(move |_a0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { k_ui_demo_col_f526d72f_l_1(__c0.clone(), __c1.clone(), _a0) }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>) };
}

pub fn k_ui_demo_col_f526d72f_l_1(mut cp_6: u8, mut cp_7: u8, mut a0: u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color> {
return { let __c0 = cp_6; let __c1 = cp_7; let __c2 = a0; (Arc::new(move |_a0: u8| -> Tstd_ui_Color { k_ui_demo_col_f526d72f_l_2(__c0.clone(), __c1.clone(), __c2.clone(), _a0) }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>) };
}

pub fn k_ui_demo_col_f526d72f_l_2(mut cp_3: u8, mut cp_4: u8, mut cp_5: u8, mut a0: u8) -> Tstd_ui_Color {
return Tstd_ui_Color { f_0: cp_3, f_1: cp_4, f_2: cp_5, f_3: a0 };
}

pub fn k_ui_demo_icons_3046e272() -> Tstd_ui_IconPalette {
let mut t_0: Arc<Vec<Tstd_ui_Color>> = Arc::new(Vec::new());
let mut t_1: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_2: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_3: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_4: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_5: Arc<Vec<Tstd_ui_Color>> = Arc::new(Vec::new());
let mut t_6: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_7: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_8: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_9: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_10: Arc<Vec<Tstd_ui_Color>> = Arc::new(Vec::new());
let mut t_11: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_12: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_13: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_14: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_15: Arc<Vec<Tstd_ui_Color>> = Arc::new(Vec::new());
let mut t_16: Arc<Vec<Tstd_ui_Color>> = Arc::new(Vec::new());
let mut t_17: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_18: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_19: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_20: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_21: Arc<Vec<Tstd_ui_Color>> = Arc::new(Vec::new());
let mut t_22: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_23: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_24: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_25: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_26: Arc<Vec<Tstd_ui_Color>> = Arc::new(Vec::new());
let mut t_27: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_28: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_29: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_30: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_31: Arc<Vec<Tstd_ui_Color>> = Arc::new(Vec::new());
let mut t_32: Arc<Vec<Tstd_ui_Color>> = Arc::new(Vec::new());
let mut t_33: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_34: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_35: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_36: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_37: Arc<Vec<Tstd_ui_Color>> = Arc::new(Vec::new());
let mut t_38: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_39: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_40: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_41: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_42: Arc<Vec<Tstd_ui_Color>> = Arc::new(Vec::new());
let mut t_43: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_44: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_45: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_46: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_47: Arc<Vec<Tstd_ui_Color>> = Arc::new(Vec::new());
let mut t_48: Arc<Vec<Tstd_ui_Color>> = Arc::new(Vec::new());
let mut t_49: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_50: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_51: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_52: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_53: Arc<Vec<Tstd_ui_Color>> = Arc::new(Vec::new());
let mut t_54: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_55: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_56: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_57: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_58: Arc<Vec<Tstd_ui_Color>> = Arc::new(Vec::new());
let mut t_59: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_60: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_61: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_62: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_63: Arc<Vec<Tstd_ui_Color>> = Arc::new(Vec::new());
t_0 = Arc::new(Vec::<Tstd_ui_Color>::new());
t_1 = k_ui_demo_col_f526d72f(20u8);
t_2 = (&*(t_1.clone()))(22u8);
t_3 = (&*(t_2.clone()))(28u8);
t_4 = (&*(t_3.clone()))(255u8);
t_5 = { let mut __t = t_0.clone(); let __v = t_4.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_6 = k_ui_demo_col_f526d72f(150u8);
t_7 = (&*(t_6.clone()))(150u8);
t_8 = (&*(t_7.clone()))(160u8);
t_9 = (&*(t_8.clone()))(255u8);
t_10 = { let mut __t = t_5.clone(); let __v = t_9.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_11 = k_ui_demo_col_f526d72f(120u8);
t_12 = (&*(t_11.clone()))(170u8);
t_13 = (&*(t_12.clone()))(255u8);
t_14 = (&*(t_13.clone()))(255u8);
t_15 = { let mut __t = t_10.clone(); let __v = t_14.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_16 = Arc::new(Vec::<Tstd_ui_Color>::new());
t_17 = k_ui_demo_col_f526d72f(20u8);
t_18 = (&*(t_17.clone()))(22u8);
t_19 = (&*(t_18.clone()))(28u8);
t_20 = (&*(t_19.clone()))(255u8);
t_21 = { let mut __t = t_16.clone(); let __v = t_20.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_22 = k_ui_demo_col_f526d72f(190u8);
t_23 = (&*(t_22.clone()))(190u8);
t_24 = (&*(t_23.clone()))(200u8);
t_25 = (&*(t_24.clone()))(255u8);
t_26 = { let mut __t = t_21.clone(); let __v = t_25.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_27 = k_ui_demo_col_f526d72f(160u8);
t_28 = (&*(t_27.clone()))(200u8);
t_29 = (&*(t_28.clone()))(255u8);
t_30 = (&*(t_29.clone()))(255u8);
t_31 = { let mut __t = t_26.clone(); let __v = t_30.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_32 = Arc::new(Vec::<Tstd_ui_Color>::new());
t_33 = k_ui_demo_col_f526d72f(10u8);
t_34 = (&*(t_33.clone()))(11u8);
t_35 = (&*(t_34.clone()))(14u8);
t_36 = (&*(t_35.clone()))(255u8);
t_37 = { let mut __t = t_32.clone(); let __v = t_36.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_38 = k_ui_demo_col_f526d72f(110u8);
t_39 = (&*(t_38.clone()))(110u8);
t_40 = (&*(t_39.clone()))(120u8);
t_41 = (&*(t_40.clone()))(255u8);
t_42 = { let mut __t = t_37.clone(); let __v = t_41.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_43 = k_ui_demo_col_f526d72f(90u8);
t_44 = (&*(t_43.clone()))(140u8);
t_45 = (&*(t_44.clone()))(230u8);
t_46 = (&*(t_45.clone()))(255u8);
t_47 = { let mut __t = t_42.clone(); let __v = t_46.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_48 = Arc::new(Vec::<Tstd_ui_Color>::new());
t_49 = k_ui_demo_col_f526d72f(60u8);
t_50 = (&*(t_49.clone()))(62u8);
t_51 = (&*(t_50.clone()))(70u8);
t_52 = (&*(t_51.clone()))(255u8);
t_53 = { let mut __t = t_48.clone(); let __v = t_52.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_54 = k_ui_demo_col_f526d72f(80u8);
t_55 = (&*(t_54.clone()))(82u8);
t_56 = (&*(t_55.clone()))(90u8);
t_57 = (&*(t_56.clone()))(255u8);
t_58 = { let mut __t = t_53.clone(); let __v = t_57.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_59 = k_ui_demo_col_f526d72f(70u8);
t_60 = (&*(t_59.clone()))(74u8);
t_61 = (&*(t_60.clone()))(84u8);
t_62 = (&*(t_61.clone()))(255u8);
t_63 = { let mut __t = t_58.clone(); let __v = t_62.clone(); Arc::make_mut(&mut __t).push(__v); __t };
return Tstd_ui_IconPalette { f_0: t_15.clone(), f_1: t_31.clone(), f_2: t_47.clone(), f_3: t_63.clone() };
}

pub fn k_ui_demo_init_fb104201() -> Tui_demo_State {
let mut t_0: Big = Big::default();
let mut t_1: Big = Big::default();
let mut t_2: Big = Big::default();
t_0 = __nm_blit(&*(Arc::<str>::from("0")));
t_1 = __nm_blit(&*(Arc::<str>::from("0")));
t_2 = __nm_blit(&*(Arc::<str>::from("0")));
return Tui_demo_State { f_0: t_0.clone(), f_1: (7u64 as i64), f_2: Arc::<str>::from("Noema"), f_3: t_1.clone(), f_4: t_2.clone() };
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
t_0 = __nm_blit(&*(Arc::<str>::from("0")));
t_1 = __nm_bofu(((__nm_sblen(&*(a0.clone()))) as u128));
if (((__nm_blt(t_0.clone(), __nm_blit(&*(Arc::<str>::from("0"))))) | (__nm_ble(t_1.clone(), t_0.clone())))) != 0 {
__nm_fail("ui.demo.label.mk", &*(Arc::<str>::from("str.byteAt: index out of range")));
} else {
}
t_2 = __nm_sbat(&*(a0.clone()), ((__nm_btos(t_0.clone())) as u64));
t_3 = __nm_blit(&*(Arc::<str>::from("1")));
t_4 = __nm_bofu(((__nm_sblen(&*(a0.clone()))) as u128));
t_5 = __nm_blit(&*(Arc::<str>::from("1")));
t_6 = __nm_bsub(t_4.clone(), t_5.clone());
t_7 = __nm_bofu(((__nm_sblen(&*(a0.clone()))) as u128));
if (((__nm_blt(t_3.clone(), __nm_blit(&*(Arc::<str>::from("0"))))) | (((__nm_blt(t_6.clone(), __nm_blit(&*(Arc::<str>::from("0"))))) | (((__nm_blt(t_7.clone(), t_3.clone())) | (__nm_blt(__nm_bsub(t_7.clone(), t_3.clone()), t_6.clone())))))))) != 0 {
__nm_fail("ui.demo.label.mk", &*(Arc::<str>::from("str.slice: range out of bounds")));
} else {
}
t_8 = (((__nm_btos(t_3.clone())) as u64)).wrapping_add(((__nm_btos(t_6.clone())) as u64));
if ((((((__nm_sbound(&*(a0.clone()), ((__nm_btos(t_3.clone())) as u64))) == (0u8)) as u8)) | ((((__nm_sbound(&*(a0.clone()), t_8)) == (0u8)) as u8)))) != 0 {
__nm_fail("ui.demo.label.mk", &*(Arc::<str>::from("str.slice: not on character boundaries")));
} else {
}
t_9 = __nm_sslice(&*(a0.clone()), ((__nm_btos(t_3.clone())) as u64), ((__nm_btos(t_6.clone())) as u64));
return Tstd_ui_Label { f_0: t_2, f_1: t_9.clone() };
}

pub fn k_ui_demo_mask_88ac862e() -> Tstd_ui_Mask {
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
t_1 = { let mut __t = t_0.clone(); let __v = 0u8; Arc::make_mut(&mut __t).push(__v); __t };
t_2 = { let mut __t = t_1.clone(); let __v = 1u8; Arc::make_mut(&mut __t).push(__v); __t };
t_3 = { let mut __t = t_2.clone(); let __v = 1u8; Arc::make_mut(&mut __t).push(__v); __t };
t_4 = { let mut __t = t_3.clone(); let __v = 0u8; Arc::make_mut(&mut __t).push(__v); __t };
t_5 = { let mut __t = t_4.clone(); let __v = 1u8; Arc::make_mut(&mut __t).push(__v); __t };
t_6 = { let mut __t = t_5.clone(); let __v = 1u8; Arc::make_mut(&mut __t).push(__v); __t };
t_7 = { let mut __t = t_6.clone(); let __v = 1u8; Arc::make_mut(&mut __t).push(__v); __t };
t_8 = { let mut __t = t_7.clone(); let __v = 1u8; Arc::make_mut(&mut __t).push(__v); __t };
t_9 = { let mut __t = t_8.clone(); let __v = 1u8; Arc::make_mut(&mut __t).push(__v); __t };
t_10 = { let mut __t = t_9.clone(); let __v = 1u8; Arc::make_mut(&mut __t).push(__v); __t };
t_11 = { let mut __t = t_10.clone(); let __v = 1u8; Arc::make_mut(&mut __t).push(__v); __t };
t_12 = { let mut __t = t_11.clone(); let __v = 1u8; Arc::make_mut(&mut __t).push(__v); __t };
t_13 = { let mut __t = t_12.clone(); let __v = 0u8; Arc::make_mut(&mut __t).push(__v); __t };
t_14 = { let mut __t = t_13.clone(); let __v = 1u8; Arc::make_mut(&mut __t).push(__v); __t };
t_15 = { let mut __t = t_14.clone(); let __v = 1u8; Arc::make_mut(&mut __t).push(__v); __t };
t_16 = { let mut __t = t_15.clone(); let __v = 0u8; Arc::make_mut(&mut __t).push(__v); __t };
return Tstd_ui_Mask { f_0: 4u32, f_1: 4u32, f_2: t_16.clone() };
}

pub fn k_ui_demo_menus_b183e2f6() -> Arc<Vec<Tstd_ui_Menu>> {
let mut t_0: Arc<Vec<Tstd_ui_Menu>> = Arc::new(Vec::new());
let mut t_1: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_2: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_3: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_4: Tstd_ui_MenuItem = Tstd_ui_MenuItem::__nm_zero();
let mut t_5: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_6: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_7: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_8: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_9: Tstd_ui_MenuItem = Tstd_ui_MenuItem::__nm_zero();
let mut t_10: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_11: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_12: Tstd_ui_MenuItem = Tstd_ui_MenuItem::__nm_zero();
let mut t_13: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_14: Tstd_ui_MenuItem = Tstd_ui_MenuItem::__nm_zero();
let mut t_15: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_16: Tstd_ui_MenuItem = Tstd_ui_MenuItem::__nm_zero();
let mut t_17: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_18: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_19: Tstd_ui_MenuItem = Tstd_ui_MenuItem::__nm_zero();
let mut t_20: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_21: Tstd_ui_Menu = Tstd_ui_Menu::__nm_zero();
let mut t_22: Arc<Vec<Tstd_ui_Menu>> = Arc::new(Vec::new());
let mut t_23: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_24: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_25: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_26: Tstd_ui_MenuItem = Tstd_ui_MenuItem::__nm_zero();
let mut t_27: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_28: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_29: Tstd_ui_MenuItem = Tstd_ui_MenuItem::__nm_zero();
let mut t_30: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_31: Tstd_ui_Menu = Tstd_ui_Menu::__nm_zero();
t_0 = Arc::new(Vec::<Tstd_ui_Menu>::new());
t_1 = k_ui_demo_label_mk_47dd91ec(Arc::<str>::from("File"));
t_2 = Arc::new(Vec::<Tstd_ui_MenuItem>::new());
t_3 = k_ui_demo_label_mk_47dd91ec(Arc::<str>::from("Count"));
t_4 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(10u32, t_3.clone(), Arc::<str>::from("Ctrl+K"), 1u8, 0u8, Arc::<str>::from(""), Arc::<str>::from(""))) };
t_5 = { let mut __t = t_2.clone(); let __v = t_4.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_6 = k_ui_demo_label_mk_47dd91ec(Arc::<str>::from("Recent"));
t_7 = Arc::new(Vec::<Tstd_ui_MenuItem>::new());
t_8 = k_ui_demo_label_mk_47dd91ec(Arc::<str>::from("First"));
t_9 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(11u32, t_8.clone(), Arc::<str>::from(""), 1u8, 1u8, Arc::<str>::from(""), Arc::<str>::from(""))) };
t_10 = { let mut __t = t_7.clone(); let __v = t_9.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_11 = k_ui_demo_label_mk_47dd91ec(Arc::<str>::from("Second (disabled)"));
t_12 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(12u32, t_11.clone(), Arc::<str>::from(""), 0u8, 0u8, Arc::<str>::from(""), Arc::<str>::from(""))) };
t_13 = { let mut __t = t_10.clone(); let __v = t_12.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_14 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C2(t_6.clone(), t_13.clone(), Arc::<str>::from(""), Arc::<str>::from(""))) };
t_15 = { let mut __t = t_5.clone(); let __v = t_14.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_16 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C1) };
t_17 = { let mut __t = t_15.clone(); let __v = t_16.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_18 = k_ui_demo_label_mk_47dd91ec(Arc::<str>::from("Quit"));
t_19 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(13u32, t_18.clone(), Arc::<str>::from("Ctrl+Q"), 1u8, 0u8, Arc::<str>::from(""), Arc::<str>::from(""))) };
t_20 = { let mut __t = t_17.clone(); let __v = t_19.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_21 = Tstd_ui_Menu { f_0: t_1.clone(), f_1: t_20.clone(), f_2: Arc::<str>::from(""), f_3: Arc::<str>::from("") };
t_22 = { let mut __t = t_0.clone(); let __v = t_21.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_23 = k_ui_demo_label_mk_47dd91ec(Arc::<str>::from("View"));
t_24 = Arc::new(Vec::<Tstd_ui_MenuItem>::new());
t_25 = k_ui_demo_label_mk_47dd91ec(Arc::<str>::from("Zoom in"));
t_26 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(20u32, t_25.clone(), Arc::<str>::from("Ctrl++"), 1u8, 0u8, Arc::<str>::from(""), Arc::<str>::from(""))) };
t_27 = { let mut __t = t_24.clone(); let __v = t_26.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_28 = k_ui_demo_label_mk_47dd91ec(Arc::<str>::from("Zoom out"));
t_29 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(21u32, t_28.clone(), Arc::<str>::from("Ctrl+-"), 1u8, 0u8, Arc::<str>::from(""), Arc::<str>::from(""))) };
t_30 = { let mut __t = t_27.clone(); let __v = t_29.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_31 = Tstd_ui_Menu { f_0: t_23.clone(), f_1: t_30.clone(), f_2: Arc::<str>::from(""), f_3: Arc::<str>::from("") };
return { let mut __t = t_22.clone(); let __v = t_31.clone(); Arc::make_mut(&mut __t).push(__v); __t };
}

pub fn k_ui_demo_num_text_a6c99f3d(mut a0: Big) -> Arc<str> {
return __nm_bdec(a0.clone());
}

pub fn k_ui_demo_out_of_8b8360b5(mut a0: Tui_demo_State) -> Tui_demo_Out {
let mut t_0: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
t_0 = Arc::new(Vec::<Tstd_app_Command>::new());
return Tui_demo_Out { f_0: a0.clone(), f_1: t_0.clone() };
}

pub fn k_ui_demo_pixel_3ddec324(mut a0: Big) -> Arc<dyn Fn(u32) -> u32> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: u32| -> u32 { k_ui_demo_pixel_3ddec324_l_0(__c0.clone(), _a0) }) as Arc<dyn Fn(u32) -> u32>) };
}

pub fn k_ui_demo_pixel_3ddec324_l_0(mut cp_1: Big, mut a0: u32) -> u32 {
let mut t_2: Big = Big::default();
let mut t_3: Big = Big::default();
let mut t_4: u32 = 0u32;
let mut t_5: u32 = 0u32;
t_2 = __nm_blit(&*(Arc::<str>::from("8")));
if (__nm_beq(t_2.clone(), __nm_blit(&*(Arc::<str>::from("0"))))) != 0 {
__nm_fail("ui.demo.pixel", &*(Arc::<str>::from("division by zero")));
} else {
}
t_3 = __nm_bemod(cp_1.clone(), t_2.clone());
if (((__nm_blt(t_3.clone(), __nm_blit(&*(Arc::<str>::from("0"))))) | (__nm_blt(__nm_blit(&*(Arc::<str>::from("4294967295"))), t_3.clone())))) != 0 {
__nm_fail("ui.demo.pixel", &*(Arc::<str>::from("u32 out of range")));
} else {
}
t_4 = ((__nm_btos(t_3.clone())) as u32);
t_5 = (t_4).wrapping_mul(32u32);
return (a0).wrapping_add(t_5);
}

pub fn k_ui_demo_rc_e68d1485(mut a0: i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> {
return { let __c0 = a0; (Arc::new(move |_a0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { k_ui_demo_rc_e68d1485_l_0(__c0.clone(), _a0) }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>) };
}

pub fn k_ui_demo_rc_e68d1485_l_0(mut cp_8: i32, mut a0: i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> {
return { let __c0 = cp_8; let __c1 = a0; (Arc::new(move |_a0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { k_ui_demo_rc_e68d1485_l_1(__c0.clone(), __c1.clone(), _a0) }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>) };
}

pub fn k_ui_demo_rc_e68d1485_l_1(mut cp_6: i32, mut cp_7: i32, mut a0: i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> {
return { let __c0 = cp_6; let __c1 = cp_7; let __c2 = a0; (Arc::new(move |_a0: i32| -> Tstd_ui_Rect { k_ui_demo_rc_e68d1485_l_2(__c0.clone(), __c1.clone(), __c2.clone(), _a0) }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>) };
}

pub fn k_ui_demo_rc_e68d1485_l_2(mut cp_3: i32, mut cp_4: i32, mut cp_5: i32, mut a0: i32) -> Tstd_ui_Rect {
return Tstd_ui_Rect { f_0: cp_3, f_1: cp_4, f_2: cp_5, f_3: a0 };
}

pub fn k_ui_demo_step_39e7000f(mut a0: Tui_demo_State) -> Arc<dyn Fn(u64) -> Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out>> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: u64| -> Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out> { k_ui_demo_step_39e7000f_l_0(__c0.clone(), _a0) }) as Arc<dyn Fn(u64) -> Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out>>) };
}

pub fn k_ui_demo_step_39e7000f_l_0(mut cp_6: Tui_demo_State, mut a0: u64) -> Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out> {
return { let __c0 = cp_6.clone(); let __c1 = a0; (Arc::new(move |_a0: Tstd_app_Event| -> Tui_demo_Out { k_ui_demo_step_39e7000f_l_1(__c0.clone(), __c1.clone(), _a0) }) as Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out>) };
}

pub fn k_ui_demo_step_39e7000f_l_1(mut cp_2: Tui_demo_State, mut cp_4: u64, mut a0: Tstd_app_Event) -> Tui_demo_Out {
let mut t_3: Arc<dyn Fn(u64) -> Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out>> = (Arc::new(|_p0: u64| -> Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out> { __nm_trap() }) as Arc<dyn Fn(u64) -> Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out>>);
let mut t_5: Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out> = (Arc::new(|_p0: Tstd_app_Event| -> Tui_demo_Out { __nm_trap() }) as Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out>);
t_3 = k_ui_demo_step_on_f934d93a(cp_2.clone());
t_5 = (&*(t_3.clone()))(cp_4);
return (&*(t_5.clone()))(a0.clone());
}

pub fn k_ui_demo_step_on_f934d93a(mut a0: Tui_demo_State) -> Arc<dyn Fn(u64) -> Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out>> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: u64| -> Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out> { k_ui_demo_step_on_f934d93a_l_0(__c0.clone(), _a0) }) as Arc<dyn Fn(u64) -> Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out>>) };
}

pub fn k_ui_demo_step_on_f934d93a_l_0(mut cp_176: Tui_demo_State, mut a0: u64) -> Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out> {
return { let __c0 = cp_176.clone(); (Arc::new(move |_a0: Tstd_app_Event| -> Tui_demo_Out { k_ui_demo_step_on_f934d93a_l_1(__c0.clone(), _a0) }) as Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out>) };
}

pub fn k_ui_demo_step_on_f934d93a_l_1(mut cp_2: Tui_demo_State, mut a0: Tstd_app_Event) -> Tui_demo_Out {
let mut v_3: u32 = 0u32;
let mut t_4: Big = Big::default();
let mut t_5: Big = Big::default();
let mut t_6: Big = Big::default();
let mut t_7: i64 = 0i64;
let mut t_8: Arc<str> = Arc::<str>::from("");
let mut t_9: Big = Big::default();
let mut t_10: Big = Big::default();
let mut x_11: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut t_12: u8 = 0u8;
let mut t_13: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut t_14: Tstd_app_Command = Tstd_app_Command::__nm_zero();
let mut t_15: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut t_16: u8 = 0u8;
let mut t_17: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut t_18: Tstd_app_Command = Tstd_app_Command::__nm_zero();
let mut t_19: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut t_20: u8 = 0u8;
let mut t_21: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut t_22: Arc<str> = Arc::<str>::from("");
let mut t_23: Tstd_app_Command = Tstd_app_Command::__nm_zero();
let mut t_24: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut r_25: Tui_demo_Out = Tui_demo_Out::__nm_zero();
let mut r_26: Tui_demo_Out = Tui_demo_Out::__nm_zero();
let mut r_27: Tui_demo_Out = Tui_demo_Out::__nm_zero();
let mut v_28: u32 = 0u32;
let mut v_29: i64 = 0i64;
let mut t_30: Big = Big::default();
let mut t_31: Arc<str> = Arc::<str>::from("");
let mut t_32: Big = Big::default();
let mut t_33: Big = Big::default();
let mut t_34: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut v_35: u32 = 0u32;
let mut v_36: Arc<str> = Arc::<str>::from("");
let mut t_37: Big = Big::default();
let mut t_38: i64 = 0i64;
let mut t_39: Big = Big::default();
let mut t_40: Big = Big::default();
let mut t_41: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut v_42: u32 = 0u32;
let mut t_43: Big = Big::default();
let mut t_44: i64 = 0i64;
let mut t_45: Arc<str> = Arc::<str>::from("");
let mut t_46: Big = Big::default();
let mut t_47: Big = Big::default();
let mut t_48: Big = Big::default();
let mut t_49: Big = Big::default();
let mut x_50: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut t_51: u8 = 0u8;
let mut t_52: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut t_53: Tstd_app_Command = Tstd_app_Command::__nm_zero();
let mut t_54: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut t_55: u8 = 0u8;
let mut t_56: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut t_57: Tstd_app_Command = Tstd_app_Command::__nm_zero();
let mut t_58: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut r_59: Tui_demo_Out = Tui_demo_Out::__nm_zero();
let mut r_60: Tui_demo_Out = Tui_demo_Out::__nm_zero();
let mut v_61: u32 = 0u32;
let mut v_62: u32 = 0u32;
let mut v_63: u32 = 0u32;
let mut v_64: u8 = 0u8;
let mut v_65: u8 = 0u8;
let mut t_66: Big = Big::default();
let mut t_67: i64 = 0i64;
let mut t_68: Arc<str> = Arc::<str>::from("");
let mut t_69: Big = Big::default();
let mut t_70: Big = Big::default();
let mut t_71: Big = Big::default();
let mut t_72: Big = Big::default();
let mut t_73: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut t_74: Big = Big::default();
let mut t_75: i64 = 0i64;
let mut t_76: Arc<str> = Arc::<str>::from("");
let mut t_77: Big = Big::default();
let mut t_78: Big = Big::default();
let mut t_79: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut r_80: Tui_demo_Out = Tui_demo_Out::__nm_zero();
let mut t_81: Big = Big::default();
let mut t_82: i64 = 0i64;
let mut t_83: Arc<str> = Arc::<str>::from("");
let mut t_84: Big = Big::default();
let mut t_85: Big = Big::default();
let mut t_86: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut v_87: u64 = 0u64;
let mut t_88: Big = Big::default();
let mut t_89: i64 = 0i64;
let mut t_90: Arc<str> = Arc::<str>::from("");
let mut t_91: Big = Big::default();
let mut t_92: Big = Big::default();
let mut t_93: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut v_94: u64 = 0u64;
let mut v_95: Arc<str> = Arc::<str>::from("");
let mut t_96: Big = Big::default();
let mut t_97: i64 = 0i64;
let mut t_98: Arc<str> = Arc::<str>::from("");
let mut t_99: Big = Big::default();
let mut t_100: Big = Big::default();
let mut t_101: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut t_102: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut t_103: Arc<str> = Arc::<str>::from("");
let mut t_104: Tstd_app_Command = Tstd_app_Command::__nm_zero();
let mut t_105: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut v_106: u64 = 0u64;
let mut t_107: Big = Big::default();
let mut t_108: i64 = 0i64;
let mut t_109: Arc<str> = Arc::<str>::from("");
let mut t_110: Big = Big::default();
let mut t_111: Big = Big::default();
let mut t_112: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut v_113: u64 = 0u64;
let mut t_114: Big = Big::default();
let mut t_115: i64 = 0i64;
let mut t_116: Arc<str> = Arc::<str>::from("");
let mut t_117: Big = Big::default();
let mut t_118: Big = Big::default();
let mut t_119: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut v_120: u64 = 0u64;
let mut v_121: Arc<str> = Arc::<str>::from("");
let mut t_122: Big = Big::default();
let mut t_123: i64 = 0i64;
let mut t_124: Arc<str> = Arc::<str>::from("");
let mut t_125: Big = Big::default();
let mut t_126: Big = Big::default();
let mut t_127: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut v_128: u64 = 0u64;
let mut t_129: Big = Big::default();
let mut t_130: i64 = 0i64;
let mut t_131: Arc<str> = Arc::<str>::from("");
let mut t_132: Big = Big::default();
let mut t_133: Big = Big::default();
let mut t_134: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut v_135: u32 = 0u32;
let mut v_136: Arc<str> = Arc::<str>::from("");
let mut t_137: Big = Big::default();
let mut t_138: i64 = 0i64;
let mut t_139: Arc<str> = Arc::<str>::from("");
let mut t_140: Big = Big::default();
let mut t_141: Big = Big::default();
let mut t_142: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut v_143: u32 = 0u32;
let mut v_144: i64 = 0i64;
let mut t_145: Big = Big::default();
let mut t_146: i64 = 0i64;
let mut t_147: Arc<str> = Arc::<str>::from("");
let mut t_148: Big = Big::default();
let mut t_149: Big = Big::default();
let mut t_150: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut v_151: i32 = 0i32;
let mut v_152: i32 = 0i32;
let mut v_153: i32 = 0i32;
let mut v_154: i32 = 0i32;
let mut v_155: i32 = 0i32;
let mut v_156: i32 = 0i32;
let mut v_157: u8 = 0u8;
let mut v_158: u8 = 0u8;
let mut t_159: Big = Big::default();
let mut t_160: i64 = 0i64;
let mut t_161: Arc<str> = Arc::<str>::from("");
let mut t_162: Big = Big::default();
let mut t_163: Big = Big::default();
let mut t_164: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut v_165: Arc<str> = Arc::<str>::from("");
let mut v_166: u8 = 0u8;
let mut v_167: u8 = 0u8;
let mut v_168: u8 = 0u8;
let mut t_169: Big = Big::default();
let mut t_170: i64 = 0i64;
let mut t_171: Arc<str> = Arc::<str>::from("");
let mut t_172: Big = Big::default();
let mut t_173: Big = Big::default();
let mut t_174: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut r_175: Tui_demo_Out = Tui_demo_Out::__nm_zero();
{ let __nm_s = a0.clone();
match &*__nm_s.v {
__nm_Tstd_app_Event::C0(__f0) => {
v_3 = __f0.clone();
t_4 = cp_2.f_0.clone();
t_5 = __nm_blit(&*(Arc::<str>::from("1")));
t_6 = __nm_badd(t_4.clone(), t_5.clone());
t_7 = cp_2.f_1.clone();
t_8 = cp_2.f_2.clone();
t_9 = cp_2.f_3.clone();
t_10 = cp_2.f_4.clone();
x_11 = Tui_demo_State { f_0: t_6.clone(), f_1: t_7, f_2: t_8.clone(), f_3: t_9.clone(), f_4: t_10.clone() };
t_12 = (((v_3) == (6u32)) as u8);
if (t_12) != 0 {
t_13 = Arc::new(Vec::<Tstd_app_Command>::new());
t_14 = Tstd_app_Command { v: Arc::new(__nm_Tstd_app_Command::C8(Arc::<str>::from("https://example.org/noema"))) };
t_15 = { let mut __t = t_13.clone(); let __v = t_14.clone(); Arc::make_mut(&mut __t).push(__v); __t };
r_27 = Tui_demo_Out { f_0: x_11.clone(), f_1: t_15.clone() };
} else {
t_16 = (((v_3) == (7u32)) as u8);
if (t_16) != 0 {
t_17 = Arc::new(Vec::<Tstd_app_Command>::new());
t_18 = Tstd_app_Command { v: Arc::new(__nm_Tstd_app_Command::C9(1u64, Arc::<str>::from("*.txt"))) };
t_19 = { let mut __t = t_17.clone(); let __v = t_18.clone(); Arc::make_mut(&mut __t).push(__v); __t };
r_26 = Tui_demo_Out { f_0: x_11.clone(), f_1: t_19.clone() };
} else {
t_20 = (((v_3) == (8u32)) as u8);
if (t_20) != 0 {
t_21 = Arc::new(Vec::<Tstd_app_Command>::new());
t_22 = cp_2.f_2.clone();
t_23 = Tstd_app_Command { v: Arc::new(__nm_Tstd_app_Command::C10(2u64, Arc::<str>::from("app-files/note.txt"), t_22.clone())) };
t_24 = { let mut __t = t_21.clone(); let __v = t_23.clone(); Arc::make_mut(&mut __t).push(__v); __t };
r_25 = Tui_demo_Out { f_0: x_11.clone(), f_1: t_24.clone() };
} else {
r_25 = k_ui_demo_out_of_8b8360b5(x_11.clone());
}
r_26 = r_25.clone();
}
r_27 = r_26.clone();
}
r_175 = r_27.clone();
}
__nm_Tstd_app_Event::C1(__f0, __f1) => {
v_28 = __f0.clone();
v_29 = __f1.clone();
t_30 = cp_2.f_0.clone();
t_31 = cp_2.f_2.clone();
t_32 = cp_2.f_3.clone();
t_33 = cp_2.f_4.clone();
t_34 = Tui_demo_State { f_0: t_30.clone(), f_1: v_29, f_2: t_31.clone(), f_3: t_32.clone(), f_4: t_33.clone() };
r_175 = k_ui_demo_out_of_8b8360b5(t_34.clone());
}
__nm_Tstd_app_Event::C2(__f0, __f1) => {
v_35 = __f0.clone();
v_36 = __f1.clone();
t_37 = cp_2.f_0.clone();
t_38 = cp_2.f_1.clone();
t_39 = cp_2.f_3.clone();
t_40 = cp_2.f_4.clone();
t_41 = Tui_demo_State { f_0: t_37.clone(), f_1: t_38, f_2: v_36.clone(), f_3: t_39.clone(), f_4: t_40.clone() };
r_175 = k_ui_demo_out_of_8b8360b5(t_41.clone());
}
__nm_Tstd_app_Event::C3(__f0) => {
v_42 = __f0.clone();
t_43 = cp_2.f_0.clone();
t_44 = cp_2.f_1.clone();
t_45 = cp_2.f_2.clone();
t_46 = cp_2.f_3.clone();
t_47 = __nm_blit(&*(Arc::<str>::from("1")));
t_48 = __nm_badd(t_46.clone(), t_47.clone());
t_49 = cp_2.f_4.clone();
x_50 = Tui_demo_State { f_0: t_43.clone(), f_1: t_44, f_2: t_45.clone(), f_3: t_48.clone(), f_4: t_49.clone() };
t_51 = (((v_42) == (13u32)) as u8);
if (t_51) != 0 {
t_52 = Arc::new(Vec::<Tstd_app_Command>::new());
t_53 = Tstd_app_Command { v: Arc::new(__nm_Tstd_app_Command::C7) };
t_54 = { let mut __t = t_52.clone(); let __v = t_53.clone(); Arc::make_mut(&mut __t).push(__v); __t };
r_60 = Tui_demo_Out { f_0: x_50.clone(), f_1: t_54.clone() };
} else {
t_55 = (((v_42) == (10u32)) as u8);
if (t_55) != 0 {
t_56 = Arc::new(Vec::<Tstd_app_Command>::new());
t_57 = Tstd_app_Command { v: Arc::new(__nm_Tstd_app_Command::C2(Arc::<str>::from("menu: count"))) };
t_58 = { let mut __t = t_56.clone(); let __v = t_57.clone(); Arc::make_mut(&mut __t).push(__v); __t };
r_59 = Tui_demo_Out { f_0: x_50.clone(), f_1: t_58.clone() };
} else {
r_59 = k_ui_demo_out_of_8b8360b5(x_50.clone());
}
r_60 = r_59.clone();
}
r_175 = r_60.clone();
}
__nm_Tstd_app_Event::C4(__f0, __f1, __f2, __f3, __f4) => {
v_61 = __f0.clone();
v_62 = __f1.clone();
v_63 = __f2.clone();
v_64 = __f3.clone();
v_65 = __f4.clone();
if (v_64) != 0 {
t_66 = cp_2.f_0.clone();
t_67 = cp_2.f_1.clone();
t_68 = cp_2.f_2.clone();
t_69 = cp_2.f_3.clone();
t_70 = cp_2.f_4.clone();
t_71 = __nm_blit(&*(Arc::<str>::from("1")));
t_72 = __nm_badd(t_70.clone(), t_71.clone());
t_73 = Tui_demo_State { f_0: t_66.clone(), f_1: t_67, f_2: t_68.clone(), f_3: t_69.clone(), f_4: t_72.clone() };
r_80 = k_ui_demo_out_of_8b8360b5(t_73.clone());
} else {
t_74 = cp_2.f_0.clone();
t_75 = cp_2.f_1.clone();
t_76 = cp_2.f_2.clone();
t_77 = cp_2.f_3.clone();
t_78 = cp_2.f_4.clone();
t_79 = Tui_demo_State { f_0: t_74.clone(), f_1: t_75, f_2: t_76.clone(), f_3: t_77.clone(), f_4: t_78.clone() };
r_80 = k_ui_demo_out_of_8b8360b5(t_79.clone());
}
r_175 = r_80.clone();
}
__nm_Tstd_app_Event::C5 => {
t_81 = cp_2.f_0.clone();
t_82 = cp_2.f_1.clone();
t_83 = cp_2.f_2.clone();
t_84 = cp_2.f_3.clone();
t_85 = cp_2.f_4.clone();
t_86 = Tui_demo_State { f_0: t_81.clone(), f_1: t_82, f_2: t_83.clone(), f_3: t_84.clone(), f_4: t_85.clone() };
r_175 = k_ui_demo_out_of_8b8360b5(t_86.clone());
}
__nm_Tstd_app_Event::C6(__f0) => {
v_87 = __f0.clone();
t_88 = cp_2.f_0.clone();
t_89 = cp_2.f_1.clone();
t_90 = cp_2.f_2.clone();
t_91 = cp_2.f_3.clone();
t_92 = cp_2.f_4.clone();
t_93 = Tui_demo_State { f_0: t_88.clone(), f_1: t_89, f_2: t_90.clone(), f_3: t_91.clone(), f_4: t_92.clone() };
r_175 = k_ui_demo_out_of_8b8360b5(t_93.clone());
}
__nm_Tstd_app_Event::C7(__f0, __f1) => {
v_94 = __f0.clone();
v_95 = __f1.clone();
t_96 = cp_2.f_0.clone();
t_97 = cp_2.f_1.clone();
t_98 = cp_2.f_2.clone();
t_99 = cp_2.f_3.clone();
t_100 = cp_2.f_4.clone();
t_101 = Tui_demo_State { f_0: t_96.clone(), f_1: t_97, f_2: t_98.clone(), f_3: t_99.clone(), f_4: t_100.clone() };
t_102 = Arc::new(Vec::<Tstd_app_Command>::new());
t_103 = cp_2.f_2.clone();
t_104 = Tstd_app_Command { v: Arc::new(__nm_Tstd_app_Command::C10(3u64, v_95.clone(), t_103.clone())) };
t_105 = { let mut __t = t_102.clone(); let __v = t_104.clone(); Arc::make_mut(&mut __t).push(__v); __t };
r_175 = Tui_demo_Out { f_0: t_101.clone(), f_1: t_105.clone() };
}
__nm_Tstd_app_Event::C8(__f0) => {
v_106 = __f0.clone();
t_107 = cp_2.f_0.clone();
t_108 = cp_2.f_1.clone();
t_109 = cp_2.f_2.clone();
t_110 = cp_2.f_3.clone();
t_111 = cp_2.f_4.clone();
t_112 = Tui_demo_State { f_0: t_107.clone(), f_1: t_108, f_2: t_109.clone(), f_3: t_110.clone(), f_4: t_111.clone() };
r_175 = k_ui_demo_out_of_8b8360b5(t_112.clone());
}
__nm_Tstd_app_Event::C9(__f0) => {
v_113 = __f0.clone();
t_114 = cp_2.f_0.clone();
t_115 = cp_2.f_1.clone();
t_116 = cp_2.f_2.clone();
t_117 = cp_2.f_3.clone();
t_118 = cp_2.f_4.clone();
t_119 = Tui_demo_State { f_0: t_114.clone(), f_1: t_115, f_2: t_116.clone(), f_3: t_117.clone(), f_4: t_118.clone() };
r_175 = k_ui_demo_out_of_8b8360b5(t_119.clone());
}
__nm_Tstd_app_Event::C10(__f0, __f1) => {
v_120 = __f0.clone();
v_121 = __f1.clone();
t_122 = cp_2.f_0.clone();
t_123 = cp_2.f_1.clone();
t_124 = cp_2.f_2.clone();
t_125 = cp_2.f_3.clone();
t_126 = cp_2.f_4.clone();
t_127 = Tui_demo_State { f_0: t_122.clone(), f_1: t_123, f_2: t_124.clone(), f_3: t_125.clone(), f_4: t_126.clone() };
r_175 = k_ui_demo_out_of_8b8360b5(t_127.clone());
}
__nm_Tstd_app_Event::C11(__f0) => {
v_128 = __f0.clone();
t_129 = cp_2.f_0.clone();
t_130 = cp_2.f_1.clone();
t_131 = cp_2.f_2.clone();
t_132 = cp_2.f_3.clone();
t_133 = cp_2.f_4.clone();
t_134 = Tui_demo_State { f_0: t_129.clone(), f_1: t_130, f_2: t_131.clone(), f_3: t_132.clone(), f_4: t_133.clone() };
r_175 = k_ui_demo_out_of_8b8360b5(t_134.clone());
}
__nm_Tstd_app_Event::C12(__f0, __f1) => {
v_135 = __f0.clone();
v_136 = __f1.clone();
t_137 = cp_2.f_0.clone();
t_138 = cp_2.f_1.clone();
t_139 = cp_2.f_2.clone();
t_140 = cp_2.f_3.clone();
t_141 = cp_2.f_4.clone();
t_142 = Tui_demo_State { f_0: t_137.clone(), f_1: t_138, f_2: t_139.clone(), f_3: t_140.clone(), f_4: t_141.clone() };
r_175 = k_ui_demo_out_of_8b8360b5(t_142.clone());
}
__nm_Tstd_app_Event::C13(__f0, __f1) => {
v_143 = __f0.clone();
v_144 = __f1.clone();
t_145 = cp_2.f_0.clone();
t_146 = cp_2.f_1.clone();
t_147 = cp_2.f_2.clone();
t_148 = cp_2.f_3.clone();
t_149 = cp_2.f_4.clone();
t_150 = Tui_demo_State { f_0: t_145.clone(), f_1: t_146, f_2: t_147.clone(), f_3: t_148.clone(), f_4: t_149.clone() };
r_175 = k_ui_demo_out_of_8b8360b5(t_150.clone());
}
__nm_Tstd_app_Event::C14(__f0, __f1, __f2, __f3, __f4, __f5, __f6, __f7) => {
v_151 = __f0.clone();
v_152 = __f1.clone();
v_153 = __f2.clone();
v_154 = __f3.clone();
v_155 = __f4.clone();
v_156 = __f5.clone();
v_157 = __f6.clone();
v_158 = __f7.clone();
t_159 = cp_2.f_0.clone();
t_160 = cp_2.f_1.clone();
t_161 = cp_2.f_2.clone();
t_162 = cp_2.f_3.clone();
t_163 = cp_2.f_4.clone();
t_164 = Tui_demo_State { f_0: t_159.clone(), f_1: t_160, f_2: t_161.clone(), f_3: t_162.clone(), f_4: t_163.clone() };
r_175 = k_ui_demo_out_of_8b8360b5(t_164.clone());
}
__nm_Tstd_app_Event::C15(__f0, __f1, __f2, __f3) => {
v_165 = __f0.clone();
v_166 = __f1.clone();
v_167 = __f2.clone();
v_168 = __f3.clone();
t_169 = cp_2.f_0.clone();
t_170 = cp_2.f_1.clone();
t_171 = cp_2.f_2.clone();
t_172 = cp_2.f_3.clone();
t_173 = cp_2.f_4.clone();
t_174 = Tui_demo_State { f_0: t_169.clone(), f_1: t_170, f_2: t_171.clone(), f_3: t_172.clone(), f_4: t_173.clone() };
r_175 = k_ui_demo_out_of_8b8360b5(t_174.clone());
}
_ => {
__nm_trap();
}
}
}
return r_175.clone();
}

pub fn k_ui_demo_style_daaa816d() -> Tstd_ui_Style {
let mut t_0: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_1: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_2: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_3: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_4: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_5: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_6: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_7: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_8: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_9: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_10: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_11: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_12: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_13: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_14: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_15: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_16: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_17: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_18: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_19: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_20: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_21: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_22: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_23: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_24: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_25: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_26: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_27: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_28: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_29: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_30: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_31: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_32: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_33: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_34: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_35: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_36: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_37: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_38: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_39: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_40: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_41: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_42: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_43: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_44: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_45: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_46: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_47: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_48: Arc<Vec<Tstd_ui_WidgetVisuals>> = Arc::new(Vec::new());
let mut t_49: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_50: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_51: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_52: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_53: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_54: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_55: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_56: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_57: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_58: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_59: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_60: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_61: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_62: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_63: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_64: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_65: Tstd_ui_WidgetVisuals = Tstd_ui_WidgetVisuals::__nm_zero();
let mut t_66: Arc<Vec<Tstd_ui_WidgetVisuals>> = Arc::new(Vec::new());
let mut t_67: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_68: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_69: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_70: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_71: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_72: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_73: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_74: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_75: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_76: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_77: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_78: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_79: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_80: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_81: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_82: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_83: Tstd_ui_WidgetVisuals = Tstd_ui_WidgetVisuals::__nm_zero();
let mut t_84: Arc<Vec<Tstd_ui_WidgetVisuals>> = Arc::new(Vec::new());
let mut t_85: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_86: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_87: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_88: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_89: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_90: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_91: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_92: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_93: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_94: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_95: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_96: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_97: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_98: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_99: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_100: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_101: Tstd_ui_WidgetVisuals = Tstd_ui_WidgetVisuals::__nm_zero();
let mut t_102: Arc<Vec<Tstd_ui_WidgetVisuals>> = Arc::new(Vec::new());
let mut t_103: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_104: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_105: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_106: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_107: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_108: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_109: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_110: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_111: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_112: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_113: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_114: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_115: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_116: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_117: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_118: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_119: Tstd_ui_WidgetVisuals = Tstd_ui_WidgetVisuals::__nm_zero();
let mut t_120: Arc<Vec<Tstd_ui_WidgetVisuals>> = Arc::new(Vec::new());
let mut t_121: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_122: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_123: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_124: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_125: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_126: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_127: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_128: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_129: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_130: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_131: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_132: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_133: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_134: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_135: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_136: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_137: Tstd_ui_WidgetVisuals = Tstd_ui_WidgetVisuals::__nm_zero();
let mut t_138: Arc<Vec<Tstd_ui_WidgetVisuals>> = Arc::new(Vec::new());
let mut t_139: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_140: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_141: Tstd_ui_TextStyle = Tstd_ui_TextStyle::__nm_zero();
let mut t_142: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_143: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_144: Tstd_ui_TextStyle = Tstd_ui_TextStyle::__nm_zero();
let mut t_145: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_146: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_147: Tstd_ui_TextStyle = Tstd_ui_TextStyle::__nm_zero();
let mut t_148: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_149: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_150: Tstd_ui_TextStyle = Tstd_ui_TextStyle::__nm_zero();
let mut t_151: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_152: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_153: Tstd_ui_TextStyle = Tstd_ui_TextStyle::__nm_zero();
let mut t_154: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_155: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_156: Tstd_ui_TextStyle = Tstd_ui_TextStyle::__nm_zero();
let mut t_157: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_158: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_159: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_160: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_161: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_162: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_163: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_164: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_165: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_166: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_167: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_168: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_169: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_170: Tstd_ui_Pressed = Tstd_ui_Pressed::__nm_zero();
let mut t_171: Tstd_ui_IconPalette = Tstd_ui_IconPalette::__nm_zero();
let mut t_172: Tstd_ui_Tooltips = Tstd_ui_Tooltips::__nm_zero();
t_0 = k_ui_demo_col_f526d72f(26u8);
t_1 = (&*(t_0.clone()))(29u8);
t_2 = (&*(t_1.clone()))(36u8);
t_3 = (&*(t_2.clone()))(255u8);
t_4 = k_ui_demo_col_f526d72f(30u8);
t_5 = (&*(t_4.clone()))(34u8);
t_6 = (&*(t_5.clone()))(42u8);
t_7 = (&*(t_6.clone()))(255u8);
t_8 = k_ui_demo_col_f526d72f(70u8);
t_9 = (&*(t_8.clone()))(78u8);
t_10 = (&*(t_9.clone()))(92u8);
t_11 = (&*(t_10.clone()))(255u8);
t_12 = k_ui_demo_col_f526d72f(32u8);
t_13 = (&*(t_12.clone()))(36u8);
t_14 = (&*(t_13.clone()))(44u8);
t_15 = (&*(t_14.clone()))(255u8);
t_16 = k_ui_demo_col_f526d72f(18u8);
t_17 = (&*(t_16.clone()))(20u8);
t_18 = (&*(t_17.clone()))(26u8);
t_19 = (&*(t_18.clone()))(255u8);
t_20 = k_ui_demo_col_f526d72f(22u8);
t_21 = (&*(t_20.clone()))(25u8);
t_22 = (&*(t_21.clone()))(32u8);
t_23 = (&*(t_22.clone()))(255u8);
t_24 = k_ui_demo_col_f526d72f(255u8);
t_25 = (&*(t_24.clone()))(190u8);
t_26 = (&*(t_25.clone()))(80u8);
t_27 = (&*(t_26.clone()))(255u8);
t_28 = k_ui_demo_col_f526d72f(255u8);
t_29 = (&*(t_28.clone()))(100u8);
t_30 = (&*(t_29.clone()))(100u8);
t_31 = (&*(t_30.clone()))(255u8);
t_32 = k_ui_demo_col_f526d72f(110u8);
t_33 = (&*(t_32.clone()))(170u8);
t_34 = (&*(t_33.clone()))(255u8);
t_35 = (&*(t_34.clone()))(255u8);
t_36 = k_ui_demo_col_f526d72f(140u8);
t_37 = (&*(t_36.clone()))(148u8);
t_38 = (&*(t_37.clone()))(162u8);
t_39 = (&*(t_38.clone()))(255u8);
t_40 = k_ui_demo_col_f526d72f(50u8);
t_41 = (&*(t_40.clone()))(100u8);
t_42 = (&*(t_41.clone()))(180u8);
t_43 = (&*(t_42.clone()))(160u8);
t_44 = k_ui_demo_col_f526d72f(120u8);
t_45 = (&*(t_44.clone()))(170u8);
t_46 = (&*(t_45.clone()))(255u8);
t_47 = (&*(t_46.clone()))(255u8);
t_48 = Arc::new(Vec::<Tstd_ui_WidgetVisuals>::new());
t_49 = k_ui_demo_col_f526d72f(34u8);
t_50 = (&*(t_49.clone()))(38u8);
t_51 = (&*(t_50.clone()))(46u8);
t_52 = (&*(t_51.clone()))(255u8);
t_53 = k_ui_demo_col_f526d72f(34u8);
t_54 = (&*(t_53.clone()))(38u8);
t_55 = (&*(t_54.clone()))(46u8);
t_56 = (&*(t_55.clone()))(255u8);
t_57 = k_ui_demo_col_f526d72f(60u8);
t_58 = (&*(t_57.clone()))(66u8);
t_59 = (&*(t_58.clone()))(78u8);
t_60 = (&*(t_59.clone()))(255u8);
t_61 = k_ui_demo_col_f526d72f(190u8);
t_62 = (&*(t_61.clone()))(196u8);
t_63 = (&*(t_62.clone()))(208u8);
t_64 = (&*(t_63.clone()))(255u8);
t_65 = Tstd_ui_WidgetVisuals { f_0: t_52.clone(), f_1: t_56.clone(), f_2: f64::from_bits(4607182418800017408u64), f_3: t_60.clone(), f_4: 2u8, f_5: f64::from_bits(4607182418800017408u64), f_6: t_64.clone(), f_7: f64::from_bits(0u64) };
t_66 = { let mut __t = t_48.clone(); let __v = t_65.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_67 = k_ui_demo_col_f526d72f(52u8);
t_68 = (&*(t_67.clone()))(58u8);
t_69 = (&*(t_68.clone()))(70u8);
t_70 = (&*(t_69.clone()))(255u8);
t_71 = k_ui_demo_col_f526d72f(48u8);
t_72 = (&*(t_71.clone()))(54u8);
t_73 = (&*(t_72.clone()))(66u8);
t_74 = (&*(t_73.clone()))(255u8);
t_75 = k_ui_demo_col_f526d72f(70u8);
t_76 = (&*(t_75.clone()))(78u8);
t_77 = (&*(t_76.clone()))(92u8);
t_78 = (&*(t_77.clone()))(255u8);
t_79 = k_ui_demo_col_f526d72f(220u8);
t_80 = (&*(t_79.clone()))(224u8);
t_81 = (&*(t_80.clone()))(230u8);
t_82 = (&*(t_81.clone()))(255u8);
t_83 = Tstd_ui_WidgetVisuals { f_0: t_70.clone(), f_1: t_74.clone(), f_2: f64::from_bits(4607182418800017408u64), f_3: t_78.clone(), f_4: 3u8, f_5: f64::from_bits(4607182418800017408u64), f_6: t_82.clone(), f_7: f64::from_bits(0u64) };
t_84 = { let mut __t = t_66.clone(); let __v = t_83.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_85 = k_ui_demo_col_f526d72f(66u8);
t_86 = (&*(t_85.clone()))(76u8);
t_87 = (&*(t_86.clone()))(96u8);
t_88 = (&*(t_87.clone()))(255u8);
t_89 = k_ui_demo_col_f526d72f(62u8);
t_90 = (&*(t_89.clone()))(72u8);
t_91 = (&*(t_90.clone()))(92u8);
t_92 = (&*(t_91.clone()))(255u8);
t_93 = k_ui_demo_col_f526d72f(110u8);
t_94 = (&*(t_93.clone()))(150u8);
t_95 = (&*(t_94.clone()))(220u8);
t_96 = (&*(t_95.clone()))(255u8);
t_97 = k_ui_demo_col_f526d72f(255u8);
t_98 = (&*(t_97.clone()))(255u8);
t_99 = (&*(t_98.clone()))(255u8);
t_100 = (&*(t_99.clone()))(255u8);
t_101 = Tstd_ui_WidgetVisuals { f_0: t_88.clone(), f_1: t_92.clone(), f_2: f64::from_bits(4607182418800017408u64), f_3: t_96.clone(), f_4: 3u8, f_5: f64::from_bits(4609434218613702656u64), f_6: t_100.clone(), f_7: f64::from_bits(4607182418800017408u64) };
t_102 = { let mut __t = t_84.clone(); let __v = t_101.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_103 = k_ui_demo_col_f526d72f(40u8);
t_104 = (&*(t_103.clone()))(84u8);
t_105 = (&*(t_104.clone()))(150u8);
t_106 = (&*(t_105.clone()))(255u8);
t_107 = k_ui_demo_col_f526d72f(40u8);
t_108 = (&*(t_107.clone()))(84u8);
t_109 = (&*(t_108.clone()))(150u8);
t_110 = (&*(t_109.clone()))(255u8);
t_111 = k_ui_demo_col_f526d72f(140u8);
t_112 = (&*(t_111.clone()))(180u8);
t_113 = (&*(t_112.clone()))(255u8);
t_114 = (&*(t_113.clone()))(255u8);
t_115 = k_ui_demo_col_f526d72f(255u8);
t_116 = (&*(t_115.clone()))(255u8);
t_117 = (&*(t_116.clone()))(255u8);
t_118 = (&*(t_117.clone()))(255u8);
t_119 = Tstd_ui_WidgetVisuals { f_0: t_106.clone(), f_1: t_110.clone(), f_2: f64::from_bits(4607182418800017408u64), f_3: t_114.clone(), f_4: 3u8, f_5: f64::from_bits(4611686018427387904u64), f_6: t_118.clone(), f_7: f64::from_bits(4607182418800017408u64) };
t_120 = { let mut __t = t_102.clone(); let __v = t_119.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_121 = k_ui_demo_col_f526d72f(48u8);
t_122 = (&*(t_121.clone()))(56u8);
t_123 = (&*(t_122.clone()))(70u8);
t_124 = (&*(t_123.clone()))(255u8);
t_125 = k_ui_demo_col_f526d72f(48u8);
t_126 = (&*(t_125.clone()))(56u8);
t_127 = (&*(t_126.clone()))(70u8);
t_128 = (&*(t_127.clone()))(255u8);
t_129 = k_ui_demo_col_f526d72f(90u8);
t_130 = (&*(t_129.clone()))(110u8);
t_131 = (&*(t_130.clone()))(150u8);
t_132 = (&*(t_131.clone()))(255u8);
t_133 = k_ui_demo_col_f526d72f(220u8);
t_134 = (&*(t_133.clone()))(224u8);
t_135 = (&*(t_134.clone()))(230u8);
t_136 = (&*(t_135.clone()))(255u8);
t_137 = Tstd_ui_WidgetVisuals { f_0: t_124.clone(), f_1: t_128.clone(), f_2: f64::from_bits(4607182418800017408u64), f_3: t_132.clone(), f_4: 3u8, f_5: f64::from_bits(4607182418800017408u64), f_6: t_136.clone(), f_7: f64::from_bits(0u64) };
t_138 = { let mut __t = t_120.clone(); let __v = t_137.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_139 = Arc::new(Vec::<Tstd_ui_TextStyle>::new());
t_140 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_141 = Tstd_ui_TextStyle { f_0: Arc::<str>::from("Small"), f_1: f64::from_bits(4622382067542392832u64), f_2: t_140.clone() };
t_142 = { let mut __t = t_139.clone(); let __v = t_141.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_143 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_144 = Tstd_ui_TextStyle { f_0: Arc::<str>::from("Body"), f_1: f64::from_bits(4624633867356078080u64), f_2: t_143.clone() };
t_145 = { let mut __t = t_142.clone(); let __v = t_144.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_146 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C1) };
t_147 = Tstd_ui_TextStyle { f_0: Arc::<str>::from("Monospace"), f_1: f64::from_bits(4624070917402656768u64), f_2: t_146.clone() };
t_148 = { let mut __t = t_145.clone(); let __v = t_147.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_149 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_150 = Tstd_ui_TextStyle { f_0: Arc::<str>::from("Button"), f_1: f64::from_bits(4624633867356078080u64), f_2: t_149.clone() };
t_151 = { let mut __t = t_148.clone(); let __v = t_150.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_152 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_153 = Tstd_ui_TextStyle { f_0: Arc::<str>::from("Heading"), f_1: f64::from_bits(4627448617123184640u64), f_2: t_152.clone() };
t_154 = { let mut __t = t_151.clone(); let __v = t_153.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_155 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_156 = Tstd_ui_TextStyle { f_0: Arc::<str>::from("Caption"), f_1: f64::from_bits(4622945017495814144u64), f_2: t_155.clone() };
t_157 = { let mut __t = t_154.clone(); let __v = t_156.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_158 = k_ui_demo_col_f526d72f(34u8);
t_159 = (&*(t_158.clone()))(38u8);
t_160 = (&*(t_159.clone()))(46u8);
t_161 = (&*(t_160.clone()))(255u8);
t_162 = k_ui_demo_col_f526d72f(18u8);
t_163 = (&*(t_162.clone()))(20u8);
t_164 = (&*(t_163.clone()))(26u8);
t_165 = (&*(t_164.clone()))(255u8);
t_166 = k_ui_demo_col_f526d72f(70u8);
t_167 = (&*(t_166.clone()))(78u8);
t_168 = (&*(t_167.clone()))(92u8);
t_169 = (&*(t_168.clone()))(255u8);
t_170 = Tstd_ui_Pressed { f_0: t_161.clone(), f_1: t_165.clone(), f_2: t_169.clone(), f_3: f64::from_bits(4607182418800017408u64), f_4: (1u32 as i32) };
t_171 = k_ui_demo_icons_3046e272();
t_172 = Tstd_ui_Tooltips { f_0: 1u8, f_1: 500u32, f_2: 1u8, f_3: Arc::<str>::from("F1"), f_4: 280u32, f_5: 420u32, f_6: 360u32 };
return Tstd_ui_Style { f_0: 1u8, f_1: t_3.clone(), f_2: t_7.clone(), f_3: f64::from_bits(4607182418800017408u64), f_4: t_11.clone(), f_5: t_15.clone(), f_6: t_19.clone(), f_7: t_23.clone(), f_8: t_27.clone(), f_9: t_31.clone(), f_10: t_35.clone(), f_11: t_39.clone(), f_12: t_43.clone(), f_13: f64::from_bits(4607182418800017408u64), f_14: t_47.clone(), f_15: t_138.clone(), f_16: f64::from_bits(4620693217682128896u64), f_17: f64::from_bits(4618441417868443648u64), f_18: f64::from_bits(4621819117588971520u64), f_19: f64::from_bits(4617315517961601024u64), f_20: f64::from_bits(4618441417868443648u64), f_21: f64::from_bits(4621819117588971520u64), f_22: f64::from_bits(4630826316843712512u64), f_23: f64::from_bits(4627448617123184640u64), f_24: f64::from_bits(4624070917402656768u64), f_25: f64::from_bits(4616189618054758400u64), f_26: f64::from_bits(4621819117588971520u64), f_27: t_157.clone(), f_28: f64::from_bits(4591870180066957722u64), f_29: t_170.clone(), f_30: t_171.clone(), f_31: t_172.clone() };
}

pub fn k_ui_demo_view_e51d142d(mut a0: Tui_demo_State) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Frame>> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Frame> { k_ui_demo_view_e51d142d_l_0(__c0.clone(), _a0) }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Frame>>) };
}

pub fn k_ui_demo_view_e51d142d_l_0(mut cp_346: Tui_demo_State, mut a0: i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Frame> {
return { let __c0 = cp_346.clone(); let __c1 = a0; (Arc::new(move |_a0: i32| -> Tstd_ui_Frame { k_ui_demo_view_e51d142d_l_1(__c0.clone(), __c1.clone(), _a0) }) as Arc<dyn Fn(i32) -> Tstd_ui_Frame>) };
}

pub fn k_ui_demo_view_e51d142d_l_1(mut cp_2: Tui_demo_State, mut cp_6: i32, mut a0: i32) -> Tstd_ui_Frame {
let mut t_3: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_4: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_5: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_7: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_8: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_9: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_10: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_11: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_12: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_13: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_14: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_15: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_16: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_17: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_18: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_19: Arc<Vec<Tstd_ui_Menu>> = Arc::new(Vec::new());
let mut t_20: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_21: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_22: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_23: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_24: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_25: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_26: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_27: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_28: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_29: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_30: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_31: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_32: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_33: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_34: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_35: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_36: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_37: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_38: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_39: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_40: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_41: Big = Big::default();
let mut t_42: Arc<str> = Arc::<str>::from("");
let mut t_43: Arc<str> = Arc::<str>::from("");
let mut t_44: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_45: Arc<str> = Arc::<str>::from("");
let mut t_46: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_47: Big = Big::default();
let mut t_48: Arc<str> = Arc::<str>::from("");
let mut t_49: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_50: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_51: Big = Big::default();
let mut t_52: Arc<str> = Arc::<str>::from("");
let mut t_53: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_54: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_55: Big = Big::default();
let mut t_56: Arc<str> = Arc::<str>::from("");
let mut t_57: Arc<str> = Arc::<str>::from("");
let mut t_58: Arc<str> = Arc::<str>::from("");
let mut t_59: Arc<str> = Arc::<str>::from("");
let mut t_60: Arc<str> = Arc::<str>::from("");
let mut t_61: Arc<str> = Arc::<str>::from("");
let mut t_62: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_63: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_64: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_65: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_66: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_67: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_68: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_69: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_70: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_71: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_72: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_73: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_74: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_75: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_76: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_77: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_78: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_79: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_80: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_81: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_82: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_83: Big = Big::default();
let mut t_84: Big = Big::default();
let mut t_85: u8 = 0u8;
let mut t_86: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_87: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_88: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_89: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_90: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_91: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_92: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_93: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_94: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_95: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_96: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_97: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_98: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_99: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_100: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_101: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_102: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_103: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_104: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_105: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_106: Arc<str> = Arc::<str>::from("");
let mut t_107: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_108: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_109: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_110: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_111: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_112: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_113: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_114: i64 = 0i64;
let mut t_115: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_116: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_117: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_118: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_119: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_120: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_121: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_122: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_123: Big = Big::default();
let mut t_124: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_125: u32 = 0u32;
let mut t_126: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_127: Big = Big::default();
let mut t_128: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_129: u32 = 0u32;
let mut t_130: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_131: Big = Big::default();
let mut t_132: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_133: u32 = 0u32;
let mut t_134: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_135: Big = Big::default();
let mut t_136: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_137: u32 = 0u32;
let mut t_138: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_139: Big = Big::default();
let mut t_140: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_141: u32 = 0u32;
let mut t_142: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_143: Big = Big::default();
let mut t_144: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_145: u32 = 0u32;
let mut t_146: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_147: Big = Big::default();
let mut t_148: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_149: u32 = 0u32;
let mut t_150: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_151: Big = Big::default();
let mut t_152: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_153: u32 = 0u32;
let mut t_154: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_155: Big = Big::default();
let mut t_156: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_157: u32 = 0u32;
let mut t_158: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_159: Big = Big::default();
let mut t_160: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_161: u32 = 0u32;
let mut t_162: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_163: Big = Big::default();
let mut t_164: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_165: u32 = 0u32;
let mut t_166: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_167: Big = Big::default();
let mut t_168: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_169: u32 = 0u32;
let mut t_170: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_171: Big = Big::default();
let mut t_172: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_173: u32 = 0u32;
let mut t_174: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_175: Big = Big::default();
let mut t_176: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_177: u32 = 0u32;
let mut t_178: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_179: Big = Big::default();
let mut t_180: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_181: u32 = 0u32;
let mut t_182: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_183: Big = Big::default();
let mut t_184: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_185: u32 = 0u32;
let mut t_186: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_187: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_188: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_189: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_190: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_191: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_192: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_193: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_194: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_195: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_196: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_197: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_198: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_199: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_200: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_201: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_202: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_203: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_204: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_205: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_206: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_207: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_208: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_209: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_210: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_211: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_212: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_213: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_214: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_215: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_216: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_217: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_218: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_219: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_220: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_221: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_222: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_223: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_224: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_225: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_226: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_227: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_228: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_229: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_230: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_231: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_232: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_233: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_234: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_235: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_236: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_237: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_238: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_239: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_240: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_241: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_242: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_243: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_244: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_245: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_246: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_247: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_248: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_249: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_250: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_251: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_252: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_253: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_254: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_255: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_256: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_257: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_258: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_259: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_260: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_261: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_262: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_263: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_264: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_265: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_266: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_267: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_268: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_269: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_270: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_271: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_272: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_273: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_274: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_275: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_276: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_277: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_278: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_279: i32 = 0i32;
let mut t_280: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_281: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_282: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_283: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_284: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_285: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_286: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_287: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_288: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_289: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_290: i32 = 0i32;
let mut t_291: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_292: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_293: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_294: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_295: Arc<str> = Arc::<str>::from("");
let mut t_296: Arc<str> = Arc::<str>::from("");
let mut t_297: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_298: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_299: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_300: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_301: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_302: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_303: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_304: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_305: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_306: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_307: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_308: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_309: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_310: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_311: Tstd_ui_Mask = Tstd_ui_Mask::__nm_zero();
let mut t_312: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_313: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_314: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_315: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_316: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_317: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_318: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_319: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_320: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_321: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_322: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_323: Tstd_ui_Mask = Tstd_ui_Mask::__nm_zero();
let mut t_324: Big = Big::default();
let mut t_325: Big = Big::default();
let mut t_326: u8 = 0u8;
let mut t_327: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut x_328: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_329: Arc<dyn Fn(i32) -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>>);
let mut t_330: Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node> = (Arc::new(|_p0: Arc<str>| -> Tstd_ui_Node { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>);
let mut t_331: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_332: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_333: Arc<dyn Fn(i32) -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>>);
let mut t_334: Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node> = (Arc::new(|_p0: Arc<str>| -> Tstd_ui_Node { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>);
let mut t_335: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_336: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_337: Arc<dyn Fn(i32) -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>>);
let mut t_338: Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node> = (Arc::new(|_p0: Arc<str>| -> Tstd_ui_Node { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>);
let mut t_339: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut x_340: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_341: Tstd_ui_Style = Tstd_ui_Style::__nm_zero();
let mut t_342: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_343: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_344: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_345: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
t_3 = Arc::new(Vec::<Tstd_ui_Node>::new());
t_4 = k_ui_demo_rc_e68d1485((0u32 as i32));
t_5 = (&*(t_4.clone()))((0u32 as i32));
t_7 = (&*(t_5.clone()))(cp_6);
t_8 = (&*(t_7.clone()))((34u32 as i32));
t_9 = k_ui_demo_col_f526d72f(38u8);
t_10 = (&*(t_9.clone()))(43u8);
t_11 = (&*(t_10.clone()))(54u8);
t_12 = (&*(t_11.clone()))(255u8);
t_13 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(t_8.clone(), t_12.clone())) };
t_14 = { let mut __t = t_3.clone(); let __v = t_13.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_15 = k_ui_demo_rc_e68d1485((0u32 as i32));
t_16 = (&*(t_15.clone()))((0u32 as i32));
t_17 = (&*(t_16.clone()))(cp_6);
t_18 = (&*(t_17.clone()))((34u32 as i32));
t_19 = k_ui_demo_menus_b183e2f6();
t_20 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C9(t_18.clone(), t_19.clone())) };
t_21 = { let mut __t = t_14.clone(); let __v = t_20.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_22 = k_ui_demo_rc_e68d1485((16u32 as i32));
t_23 = (&*(t_22.clone()))((44u32 as i32));
t_24 = (&*(t_23.clone()))((420u32 as i32));
t_25 = (&*(t_24.clone()))((36u32 as i32));
t_26 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_27 = k_ui_demo_col_f526d72f(240u8);
t_28 = (&*(t_27.clone()))(244u8);
t_29 = (&*(t_28.clone()))(250u8);
t_30 = (&*(t_29.clone()))(255u8);
t_31 = Tstd_ui_Text { f_0: Arc::<str>::from("Noema UI demo"), f_1: f64::from_bits(4627448617123184640u64), f_2: t_26.clone(), f_3: t_30.clone() };
t_32 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
t_33 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C1) };
t_34 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_25.clone(), t_31.clone(), t_32.clone(), t_33.clone())) };
t_35 = { let mut __t = t_21.clone(); let __v = t_34.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_36 = k_ui_demo_rc_e68d1485((16u32 as i32));
t_37 = (&*(t_36.clone()))((84u32 as i32));
t_38 = (&*(t_37.clone()))((640u32 as i32));
t_39 = (&*(t_38.clone()))((24u32 as i32));
t_40 = k_ui_demo_cat_67cf33ca(Arc::<str>::from("Clicks "));
t_41 = cp_2.f_0.clone();
t_42 = k_ui_demo_num_text_a6c99f3d(t_41.clone());
t_43 = (&*(t_40.clone()))(t_42.clone());
t_44 = k_ui_demo_cat_67cf33ca(t_43.clone());
t_45 = (&*(t_44.clone()))(Arc::<str>::from(", menu picks "));
t_46 = k_ui_demo_cat_67cf33ca(t_45.clone());
t_47 = cp_2.f_3.clone();
t_48 = k_ui_demo_num_text_a6c99f3d(t_47.clone());
t_49 = k_ui_demo_cat_67cf33ca(t_48.clone());
t_50 = k_ui_demo_cat_67cf33ca(Arc::<str>::from(", window "));
t_51 = __nm_bofs(((cp_6) as i128));
t_52 = k_ui_demo_num_text_a6c99f3d(t_51.clone());
t_53 = k_ui_demo_cat_67cf33ca(t_52.clone());
t_54 = k_ui_demo_cat_67cf33ca(Arc::<str>::from(" x "));
t_55 = __nm_bofs(((a0) as i128));
t_56 = k_ui_demo_num_text_a6c99f3d(t_55.clone());
t_57 = (&*(t_54.clone()))(t_56.clone());
t_58 = (&*(t_53.clone()))(t_57.clone());
t_59 = (&*(t_50.clone()))(t_58.clone());
t_60 = (&*(t_49.clone()))(t_59.clone());
t_61 = (&*(t_46.clone()))(t_60.clone());
t_62 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C1) };
t_63 = k_ui_demo_col_f526d72f(170u8);
t_64 = (&*(t_63.clone()))(180u8);
t_65 = (&*(t_64.clone()))(196u8);
t_66 = (&*(t_65.clone()))(255u8);
t_67 = Tstd_ui_Text { f_0: t_61.clone(), f_1: f64::from_bits(4624070917402656768u64), f_2: t_62.clone(), f_3: t_66.clone() };
t_68 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
t_69 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C1) };
t_70 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_39.clone(), t_67.clone(), t_68.clone(), t_69.clone())) };
t_71 = { let mut __t = t_35.clone(); let __v = t_70.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_72 = k_ui_demo_rc_e68d1485((16u32 as i32));
t_73 = (&*(t_72.clone()))((120u32 as i32));
t_74 = (&*(t_73.clone()))((150u32 as i32));
t_75 = (&*(t_74.clone()))((34u32 as i32));
t_76 = k_ui_demo_label_mk_47dd91ec(Arc::<str>::from("Count clicks"));
t_77 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_78 = k_ui_demo_col_f526d72f(240u8);
t_79 = (&*(t_78.clone()))(244u8);
t_80 = (&*(t_79.clone()))(250u8);
t_81 = (&*(t_80.clone()))(255u8);
t_82 = Tstd_ui_Text { f_0: Arc::<str>::from("Click me"), f_1: f64::from_bits(4624633867356078080u64), f_2: t_77.clone(), f_3: t_81.clone() };
t_83 = __nm_blit(&*(Arc::<str>::from("0")));
t_84 = cp_2.f_0.clone();
t_85 = __nm_blt(t_83.clone(), t_84.clone());
t_86 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C4(1u32, t_75.clone(), t_76.clone(), t_82.clone(), 1u8, t_85, Arc::<str>::from(""), Arc::<str>::from(""))) };
t_87 = { let mut __t = t_71.clone(); let __v = t_86.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_88 = k_ui_demo_rc_e68d1485((176u32 as i32));
t_89 = (&*(t_88.clone()))((120u32 as i32));
t_90 = (&*(t_89.clone()))((150u32 as i32));
t_91 = (&*(t_90.clone()))((34u32 as i32));
t_92 = k_ui_demo_label_mk_47dd91ec(Arc::<str>::from("Disabled button"));
t_93 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_94 = k_ui_demo_col_f526d72f(240u8);
t_95 = (&*(t_94.clone()))(244u8);
t_96 = (&*(t_95.clone()))(250u8);
t_97 = (&*(t_96.clone()))(255u8);
t_98 = Tstd_ui_Text { f_0: Arc::<str>::from("Disabled"), f_1: f64::from_bits(4624633867356078080u64), f_2: t_93.clone(), f_3: t_97.clone() };
t_99 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C4(2u32, t_91.clone(), t_92.clone(), t_98.clone(), 0u8, 0u8, Arc::<str>::from(""), Arc::<str>::from(""))) };
t_100 = { let mut __t = t_87.clone(); let __v = t_99.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_101 = k_ui_demo_rc_e68d1485((16u32 as i32));
t_102 = (&*(t_101.clone()))((170u32 as i32));
t_103 = (&*(t_102.clone()))((310u32 as i32));
t_104 = (&*(t_103.clone()))((30u32 as i32));
t_105 = k_ui_demo_label_mk_47dd91ec(Arc::<str>::from("Name"));
t_106 = cp_2.f_2.clone();
t_107 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C5(3u32, t_104.clone(), t_105.clone(), t_106.clone(), Arc::<str>::from(""), Arc::<str>::from(""))) };
t_108 = { let mut __t = t_100.clone(); let __v = t_107.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_109 = k_ui_demo_rc_e68d1485((16u32 as i32));
t_110 = (&*(t_109.clone()))((210u32 as i32));
t_111 = (&*(t_110.clone()))((150u32 as i32));
t_112 = (&*(t_111.clone()))((30u32 as i32));
t_113 = k_ui_demo_label_mk_47dd91ec(Arc::<str>::from("Amount"));
t_114 = cp_2.f_1.clone();
t_115 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C6(4u32, t_112.clone(), t_113.clone(), t_114, (0u64 as i64), (100u64 as i64), Arc::<str>::from(""), Arc::<str>::from(""))) };
t_116 = { let mut __t = t_108.clone(); let __v = t_115.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_117 = k_ui_demo_rc_e68d1485((360u32 as i32));
t_118 = (&*(t_117.clone()))((120u32 as i32));
t_119 = (&*(t_118.clone()))((128u32 as i32));
t_120 = (&*(t_119.clone()))((128u32 as i32));
t_121 = k_ui_demo_label_mk_47dd91ec(Arc::<str>::from("Pixels"));
t_122 = Arc::new(Vec::<u32>::new());
t_123 = cp_2.f_4.clone();
t_124 = k_ui_demo_pixel_3ddec324(t_123.clone());
t_125 = (&*(t_124.clone()))(4280827080u32);
t_126 = { let mut __t = t_122.clone(); let __v = t_125; Arc::make_mut(&mut __t).push(__v); __t };
t_127 = cp_2.f_4.clone();
t_128 = k_ui_demo_pixel_3ddec324(t_127.clone());
t_129 = (&*(t_128.clone()))(4280837290u32);
t_130 = { let mut __t = t_126.clone(); let __v = t_129; Arc::make_mut(&mut __t).push(__v); __t };
t_131 = cp_2.f_4.clone();
t_132 = k_ui_demo_pixel_3ddec324(t_131.clone());
t_133 = (&*(t_132.clone()))(4280847500u32);
t_134 = { let mut __t = t_130.clone(); let __v = t_133; Arc::make_mut(&mut __t).push(__v); __t };
t_135 = cp_2.f_4.clone();
t_136 = k_ui_demo_pixel_3ddec324(t_135.clone());
t_137 = (&*(t_136.clone()))(4280857710u32);
t_138 = { let mut __t = t_134.clone(); let __v = t_137; Arc::make_mut(&mut __t).push(__v); __t };
t_139 = cp_2.f_4.clone();
t_140 = k_ui_demo_pixel_3ddec324(t_139.clone());
t_141 = (&*(t_140.clone()))(4284103880u32);
t_142 = { let mut __t = t_138.clone(); let __v = t_141; Arc::make_mut(&mut __t).push(__v); __t };
t_143 = cp_2.f_4.clone();
t_144 = k_ui_demo_pixel_3ddec324(t_143.clone());
t_145 = (&*(t_144.clone()))(4284114090u32);
t_146 = { let mut __t = t_142.clone(); let __v = t_145; Arc::make_mut(&mut __t).push(__v); __t };
t_147 = cp_2.f_4.clone();
t_148 = k_ui_demo_pixel_3ddec324(t_147.clone());
t_149 = (&*(t_148.clone()))(4284124300u32);
t_150 = { let mut __t = t_146.clone(); let __v = t_149; Arc::make_mut(&mut __t).push(__v); __t };
t_151 = cp_2.f_4.clone();
t_152 = k_ui_demo_pixel_3ddec324(t_151.clone());
t_153 = (&*(t_152.clone()))(4284134510u32);
t_154 = { let mut __t = t_150.clone(); let __v = t_153; Arc::make_mut(&mut __t).push(__v); __t };
t_155 = cp_2.f_4.clone();
t_156 = k_ui_demo_pixel_3ddec324(t_155.clone());
t_157 = (&*(t_156.clone()))(4287380680u32);
t_158 = { let mut __t = t_154.clone(); let __v = t_157; Arc::make_mut(&mut __t).push(__v); __t };
t_159 = cp_2.f_4.clone();
t_160 = k_ui_demo_pixel_3ddec324(t_159.clone());
t_161 = (&*(t_160.clone()))(4287390890u32);
t_162 = { let mut __t = t_158.clone(); let __v = t_161; Arc::make_mut(&mut __t).push(__v); __t };
t_163 = cp_2.f_4.clone();
t_164 = k_ui_demo_pixel_3ddec324(t_163.clone());
t_165 = (&*(t_164.clone()))(4287401100u32);
t_166 = { let mut __t = t_162.clone(); let __v = t_165; Arc::make_mut(&mut __t).push(__v); __t };
t_167 = cp_2.f_4.clone();
t_168 = k_ui_demo_pixel_3ddec324(t_167.clone());
t_169 = (&*(t_168.clone()))(4287411310u32);
t_170 = { let mut __t = t_166.clone(); let __v = t_169; Arc::make_mut(&mut __t).push(__v); __t };
t_171 = cp_2.f_4.clone();
t_172 = k_ui_demo_pixel_3ddec324(t_171.clone());
t_173 = (&*(t_172.clone()))(4290657480u32);
t_174 = { let mut __t = t_170.clone(); let __v = t_173; Arc::make_mut(&mut __t).push(__v); __t };
t_175 = cp_2.f_4.clone();
t_176 = k_ui_demo_pixel_3ddec324(t_175.clone());
t_177 = (&*(t_176.clone()))(4290667690u32);
t_178 = { let mut __t = t_174.clone(); let __v = t_177; Arc::make_mut(&mut __t).push(__v); __t };
t_179 = cp_2.f_4.clone();
t_180 = k_ui_demo_pixel_3ddec324(t_179.clone());
t_181 = (&*(t_180.clone()))(4290677900u32);
t_182 = { let mut __t = t_178.clone(); let __v = t_181; Arc::make_mut(&mut __t).push(__v); __t };
t_183 = cp_2.f_4.clone();
t_184 = k_ui_demo_pixel_3ddec324(t_183.clone());
t_185 = (&*(t_184.clone()))(4290688110u32);
t_186 = { let mut __t = t_182.clone(); let __v = t_185; Arc::make_mut(&mut __t).push(__v); __t };
t_187 = k_ui_demo_rc_e68d1485((0u32 as i32));
t_188 = (&*(t_187.clone()))((0u32 as i32));
t_189 = (&*(t_188.clone()))((4u32 as i32));
t_190 = (&*(t_189.clone()))((4u32 as i32));
t_191 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C7(5u32, t_120.clone(), t_121.clone(), 4u32, 4u32, t_186.clone(), 0u64, t_190.clone(), Arc::<str>::from(""), Arc::<str>::from(""))) };
t_192 = { let mut __t = t_116.clone(); let __v = t_191.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_193 = k_ui_demo_rc_e68d1485((356u32 as i32));
t_194 = (&*(t_193.clone()))((116u32 as i32));
t_195 = (&*(t_194.clone()))((136u32 as i32));
t_196 = (&*(t_195.clone()))((136u32 as i32));
t_197 = k_ui_demo_col_f526d72f(110u8);
t_198 = (&*(t_197.clone()))(170u8);
t_199 = (&*(t_198.clone()))(255u8);
t_200 = (&*(t_199.clone()))(255u8);
t_201 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C1(t_196.clone(), f64::from_bits(4611686018427387904u64), t_200.clone())) };
t_202 = { let mut __t = t_192.clone(); let __v = t_201.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_203 = k_ui_demo_col_f526d72f(70u8);
t_204 = (&*(t_203.clone()))(78u8);
t_205 = (&*(t_204.clone()))(92u8);
t_206 = (&*(t_205.clone()))(255u8);
t_207 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C2((16u32 as i32), (270u32 as i32), (492u32 as i32), (270u32 as i32), f64::from_bits(4611686018427387904u64), t_206.clone())) };
t_208 = { let mut __t = t_202.clone(); let __v = t_207.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_209 = k_ui_demo_rc_e68d1485((16u32 as i32));
t_210 = (&*(t_209.clone()))((284u32 as i32));
t_211 = (&*(t_210.clone()))((200u32 as i32));
t_212 = (&*(t_211.clone()))((44u32 as i32));
t_213 = Arc::new(Vec::<Tstd_ui_Node>::new());
t_214 = k_ui_demo_rc_e68d1485((16u32 as i32));
t_215 = (&*(t_214.clone()))((284u32 as i32));
t_216 = (&*(t_215.clone()))((200u32 as i32));
t_217 = (&*(t_216.clone()))((44u32 as i32));
t_218 = k_ui_demo_col_f526d72f(48u8);
t_219 = (&*(t_218.clone()))(56u8);
t_220 = (&*(t_219.clone()))(70u8);
t_221 = (&*(t_220.clone()))(255u8);
t_222 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(t_217.clone(), t_221.clone())) };
t_223 = { let mut __t = t_213.clone(); let __v = t_222.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_224 = k_ui_demo_rc_e68d1485((24u32 as i32));
t_225 = (&*(t_224.clone()))((284u32 as i32));
t_226 = (&*(t_225.clone()))((600u32 as i32));
t_227 = (&*(t_226.clone()))((44u32 as i32));
t_228 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_229 = k_ui_demo_col_f526d72f(255u8);
t_230 = (&*(t_229.clone()))(220u8);
t_231 = (&*(t_230.clone()))(140u8);
t_232 = (&*(t_231.clone()))(255u8);
t_233 = Tstd_ui_Text { f_0: Arc::<str>::from("This text is wider than its clip rectangle and is cut at the edge"), f_1: f64::from_bits(4624633867356078080u64), f_2: t_228.clone(), f_3: t_232.clone() };
t_234 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
t_235 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C1) };
t_236 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_227.clone(), t_233.clone(), t_234.clone(), t_235.clone())) };
t_237 = { let mut __t = t_223.clone(); let __v = t_236.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_238 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C8(t_212.clone(), t_237.clone())) };
t_239 = { let mut __t = t_208.clone(); let __v = t_238.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_240 = k_ui_demo_rc_e68d1485((240u32 as i32));
t_241 = (&*(t_240.clone()))((284u32 as i32));
t_242 = (&*(t_241.clone()))((252u32 as i32));
t_243 = (&*(t_242.clone()))((44u32 as i32));
t_244 = k_ui_demo_col_f526d72f(140u8);
t_245 = (&*(t_244.clone()))(148u8);
t_246 = (&*(t_245.clone()))(162u8);
t_247 = (&*(t_246.clone()))(255u8);
t_248 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C1(t_243.clone(), f64::from_bits(4607182418800017408u64), t_247.clone())) };
t_249 = { let mut __t = t_239.clone(); let __v = t_248.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_250 = k_ui_demo_rc_e68d1485((240u32 as i32));
t_251 = (&*(t_250.clone()))((284u32 as i32));
t_252 = (&*(t_251.clone()))((252u32 as i32));
t_253 = (&*(t_252.clone()))((44u32 as i32));
t_254 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_255 = k_ui_demo_col_f526d72f(200u8);
t_256 = (&*(t_255.clone()))(255u8);
t_257 = (&*(t_256.clone()))(200u8);
t_258 = (&*(t_257.clone()))(255u8);
t_259 = Tstd_ui_Text { f_0: Arc::<str>::from("Centered text"), f_1: f64::from_bits(4624633867356078080u64), f_2: t_254.clone(), f_3: t_258.clone() };
t_260 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C1) };
t_261 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C1) };
t_262 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_253.clone(), t_259.clone(), t_260.clone(), t_261.clone())) };
t_263 = { let mut __t = t_249.clone(); let __v = t_262.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_264 = k_ui_demo_rc_e68d1485((16u32 as i32));
t_265 = (&*(t_264.clone()))((340u32 as i32));
t_266 = (&*(t_265.clone()))((476u32 as i32));
t_267 = (&*(t_266.clone()))((24u32 as i32));
t_268 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_269 = k_ui_demo_col_f526d72f(140u8);
t_270 = (&*(t_269.clone()))(148u8);
t_271 = (&*(t_270.clone()))(162u8);
t_272 = (&*(t_271.clone()))(255u8);
t_273 = Tstd_ui_Text { f_0: Arc::<str>::from("Right aligned caption"), f_1: f64::from_bits(4622945017495814144u64), f_2: t_268.clone(), f_3: t_272.clone() };
t_274 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C2) };
t_275 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
t_276 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_267.clone(), t_273.clone(), t_274.clone(), t_275.clone())) };
t_277 = { let mut __t = t_263.clone(); let __v = t_276.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_278 = k_ui_demo_rc_e68d1485((0u32 as i32));
t_279 = (a0).wrapping_sub((26u32 as i32));
t_280 = (&*(t_278.clone()))(t_279);
t_281 = (&*(t_280.clone()))(cp_6);
t_282 = (&*(t_281.clone()))((26u32 as i32));
t_283 = k_ui_demo_col_f526d72f(38u8);
t_284 = (&*(t_283.clone()))(43u8);
t_285 = (&*(t_284.clone()))(54u8);
t_286 = (&*(t_285.clone()))(255u8);
t_287 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(t_282.clone(), t_286.clone())) };
t_288 = { let mut __t = t_277.clone(); let __v = t_287.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_289 = k_ui_demo_rc_e68d1485((10u32 as i32));
t_290 = (a0).wrapping_sub((26u32 as i32));
t_291 = (&*(t_289.clone()))(t_290);
t_292 = (&*(t_291.clone()))(cp_6);
t_293 = (&*(t_292.clone()))((26u32 as i32));
t_294 = k_ui_demo_cat_67cf33ca(Arc::<str>::from("Name: "));
t_295 = cp_2.f_2.clone();
t_296 = (&*(t_294.clone()))(t_295.clone());
t_297 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_298 = k_ui_demo_col_f526d72f(170u8);
t_299 = (&*(t_298.clone()))(180u8);
t_300 = (&*(t_299.clone()))(196u8);
t_301 = (&*(t_300.clone()))(255u8);
t_302 = Tstd_ui_Text { f_0: t_296.clone(), f_1: f64::from_bits(4622945017495814144u64), f_2: t_297.clone(), f_3: t_301.clone() };
t_303 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
t_304 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C1) };
t_305 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_293.clone(), t_302.clone(), t_303.clone(), t_304.clone())) };
t_306 = { let mut __t = t_288.clone(); let __v = t_305.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_307 = k_ui_demo_rc_e68d1485((500u32 as i32));
t_308 = (&*(t_307.clone()))((120u32 as i32));
t_309 = (&*(t_308.clone()))((16u32 as i32));
t_310 = (&*(t_309.clone()))((16u32 as i32));
t_311 = k_ui_demo_mask_88ac862e();
t_312 = k_ui_demo_col_f526d72f(255u8);
t_313 = (&*(t_312.clone()))(200u8);
t_314 = (&*(t_313.clone()))(90u8);
t_315 = (&*(t_314.clone()))(255u8);
t_316 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C10(t_310.clone(), t_311.clone(), t_315.clone())) };
t_317 = { let mut __t = t_306.clone(); let __v = t_316.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_318 = k_ui_demo_rc_e68d1485((500u32 as i32));
t_319 = (&*(t_318.clone()))((150u32 as i32));
t_320 = (&*(t_319.clone()))((24u32 as i32));
t_321 = (&*(t_320.clone()))((24u32 as i32));
t_322 = k_ui_demo_label_mk_47dd91ec(Arc::<str>::from("Icon button"));
t_323 = k_ui_demo_mask_88ac862e();
t_324 = __nm_blit(&*(Arc::<str>::from("1")));
t_325 = cp_2.f_0.clone();
t_326 = __nm_blt(t_324.clone(), t_325.clone());
t_327 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C11(9u32, t_321.clone(), t_322.clone(), t_323.clone(), 1u8, t_326, Arc::<str>::from(""), Arc::<str>::from(""))) };
x_328 = { let mut __t = t_317.clone(); let __v = t_327.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_329 = k_ui_demo_btn_f9d8f3ec(6u32);
t_330 = (&*(t_329.clone()))((16u32 as i32));
t_331 = (&*(t_330.clone()))(Arc::<str>::from("Open URL"));
t_332 = { let mut __t = x_328.clone(); let __v = t_331.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_333 = k_ui_demo_btn_f9d8f3ec(7u32);
t_334 = (&*(t_333.clone()))((176u32 as i32));
t_335 = (&*(t_334.clone()))(Arc::<str>::from("Pick file"));
t_336 = { let mut __t = t_332.clone(); let __v = t_335.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_337 = k_ui_demo_btn_f9d8f3ec(8u32);
t_338 = (&*(t_337.clone()))((336u32 as i32));
t_339 = (&*(t_338.clone()))(Arc::<str>::from("Write file"));
x_340 = { let mut __t = t_336.clone(); let __v = t_339.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_341 = k_ui_demo_style_daaa816d();
t_342 = k_ui_demo_col_f526d72f(26u8);
t_343 = (&*(t_342.clone()))(29u8);
t_344 = (&*(t_343.clone()))(36u8);
t_345 = (&*(t_344.clone()))(255u8);
return Tstd_ui_Frame { f_0: t_341.clone(), f_1: t_345.clone(), f_2: x_340.clone(), f_3: Arc::<str>::from("Noema UI demo") };
}

