#![forbid(unsafe_code)]
#![allow(non_snake_case, non_camel_case_types, non_upper_case_globals, unused_mut, unused_assignments, unused_variables, unused_parens, unused_braces, unreachable_code, unreachable_patterns, dead_code, clippy::all)]
use std::sync::Arc;
#[inline(always)]
fn __nm_ix(i: u64) -> usize { usize::try_from(i).unwrap_or(usize::MAX) }
#[cold]
#[inline(never)]
fn __nm_trap() -> ! { panic!("trap") }

fn __nm_cat(a: &str, b: &str) -> Arc<str> { let mut t = String::with_capacity(a.len() + b.len()); t.push_str(a); t.push_str(b); Arc::from(t) }
fn __nm_seq(a: &str, b: &str) -> u8 { (a == b) as u8 }
fn __nm_slt(a: &str, b: &str) -> u8 { (a < b) as u8 }
fn __nm_slen(a: &str) -> u64 { a.chars().count() as u64 }
fn __nm_sblen(a: &str) -> u64 { a.len() as u64 }
fn __nm_sbat(a: &str, i: u64) -> u8 { let k = __nm_ix(i); if k < a.len() { a.as_bytes()[k] } else { __nm_trap() } }
fn __nm_sbound(a: &str, i: u64) -> u8 { let k = __nm_ix(i); (k <= a.len() && a.is_char_boundary(k)) as u8 }
fn __nm_sslice(a: &str, o: u64, n: u64) -> Arc<str> { let o = __nm_ix(o); let n = __nm_ix(n); match o.checked_add(n) { Some(e) if e <= a.len() && a.is_char_boundary(o) && a.is_char_boundary(e) => Arc::from(&a[o..e]), _ => __nm_trap() } }
fn __nm_sofs(x: i128) -> Arc<str> { Arc::from(x.to_string()) }
fn __nm_sofu(x: u128) -> Arc<str> { Arc::from(x.to_string()) }
fn __nm_squote(a: &str) -> Arc<str> { let mut t = String::with_capacity(a.len() + 2); t.push('"'); for c in a.chars() { match c { '"' => t.push_str("\\\""), '\\' => t.push_str("\\\\"), '\n' => t.push_str("\\n"), '\r' => t.push_str("\\r"), '\t' => t.push_str("\\t"), c if (c as u32) < 0x20 => t.push_str(&format!("\\u{:04x}", c as u32)), c => t.push(c) } } t.push('"'); Arc::from(t) }
#[derive(Clone, Default, PartialEq, Eq)]
struct Big { neg: bool, mag: Vec<u32> }
fn __nm_bnorm(mut b: Big) -> Big { while b.mag.last() == Some(&0) { b.mag.pop(); } if b.mag.is_empty() { b.neg = false; } b }
fn __nm_mcmp(a: &[u32], b: &[u32]) -> std::cmp::Ordering { if a.len() != b.len() { return a.len().cmp(&b.len()); } for i in (0..a.len()).rev() { if a[i] != b[i] { return a[i].cmp(&b[i]); } } std::cmp::Ordering::Equal }
fn __nm_madd(a: &[u32], b: &[u32]) -> Vec<u32> { let n = a.len().max(b.len()); let mut r = Vec::with_capacity(n + 1); let mut c = 0u64; for i in 0..n { let s = c + *a.get(i).unwrap_or(&0) as u64 + *b.get(i).unwrap_or(&0) as u64; r.push(s as u32); c = s >> 32; } if c > 0 { r.push(c as u32); } r }
fn __nm_msub(a: &[u32], b: &[u32]) -> Vec<u32> { let mut r = Vec::with_capacity(a.len()); let mut br = 0i64; for i in 0..a.len() { let mut d = a[i] as i64 - br - *b.get(i).unwrap_or(&0) as i64; if d < 0 { d += 1i64 << 32; br = 1; } else { br = 0; } r.push(d as u32); } while r.last() == Some(&0) { r.pop(); } r }
fn __nm_mmul(a: &[u32], b: &[u32]) -> Vec<u32> { if a.is_empty() || b.is_empty() { return Vec::new(); } let mut r = vec![0u32; a.len() + b.len()]; for i in 0..a.len() { let mut c = 0u64; for j in 0..b.len() { let t = r[i + j] as u64 + a[i] as u64 * b[j] as u64 + c; r[i + j] = t as u32; c = t >> 32; } r[i + b.len()] = c as u32; } while r.last() == Some(&0) { r.pop(); } r }
fn __nm_mdivmod(a: &[u32], d: &[u32]) -> (Vec<u32>, Vec<u32>) { let mut q = vec![0u32; a.len()]; let mut r: Vec<u32> = Vec::new(); for i in (0..a.len() * 32).rev() { let mut c = (a[i / 32] >> (i % 32)) & 1; for w in r.iter_mut() { let nc = *w >> 31; *w = (*w << 1) | c; c = nc; } if c > 0 { r.push(c); } if __nm_mcmp(&r, d) != std::cmp::Ordering::Less { r = __nm_msub(&r, d); q[i / 32] |= 1u32 << (i % 32); } } while q.last() == Some(&0) { q.pop(); } (q, r) }
fn __nm_blit(s: &str) -> Big { let (neg, d) = match s.strip_prefix('-') { Some(t) => (true, t), None => (false, s) }; let mut m: Vec<u32> = Vec::new(); for ch in d.bytes() { let mut c = (ch - b'0') as u64; for w in m.iter_mut() { let t = *w as u64 * 10 + c; *w = t as u32; c = t >> 32; } if c > 0 { m.push(c as u32); } } __nm_bnorm(Big { neg, mag: m }) }
fn __nm_bofu(x: u128) -> Big { __nm_bnorm(Big { neg: false, mag: vec![x as u32, (x >> 32) as u32, (x >> 64) as u32, (x >> 96) as u32] }) }
fn __nm_bofs(x: i128) -> Big { let mut b = __nm_bofu(x.unsigned_abs()); b.neg = x < 0 && !b.mag.is_empty(); b }
fn __nm_btos(b: Big) -> i128 { let mut m: u128 = 0; for (i, w) in b.mag.iter().take(4).enumerate() { m |= (*w as u128) << (32 * i); } if b.neg { (m as i128).wrapping_neg() } else { m as i128 } }
fn __nm_bneg(a: Big) -> Big { let n = !a.neg && !a.mag.is_empty(); Big { neg: n, mag: a.mag } }
fn __nm_badd(a: Big, b: Big) -> Big { if a.neg == b.neg { return __nm_bnorm(Big { neg: a.neg, mag: __nm_madd(&a.mag, &b.mag) }); } match __nm_mcmp(&a.mag, &b.mag) { std::cmp::Ordering::Equal => Big::default(), std::cmp::Ordering::Greater => __nm_bnorm(Big { neg: a.neg, mag: __nm_msub(&a.mag, &b.mag) }), std::cmp::Ordering::Less => __nm_bnorm(Big { neg: b.neg, mag: __nm_msub(&b.mag, &a.mag) }) } }
fn __nm_bsub(a: Big, b: Big) -> Big { __nm_badd(a, __nm_bneg(b)) }
fn __nm_bmul(a: Big, b: Big) -> Big { __nm_bnorm(Big { neg: a.neg != b.neg, mag: __nm_mmul(&a.mag, &b.mag) }) }
fn __nm_bdm(a: &Big, b: &Big) -> (Big, Big) { let (qm, rm) = __nm_mdivmod(&a.mag, &b.mag); if !a.neg { return (__nm_bnorm(Big { neg: b.neg, mag: qm }), __nm_bnorm(Big { neg: false, mag: rm })); } if rm.is_empty() { return (__nm_bnorm(Big { neg: !b.neg, mag: qm }), Big::default()); } let q1 = __nm_madd(&qm, &[1]); (__nm_bnorm(Big { neg: !b.neg, mag: q1 }), __nm_bnorm(Big { neg: false, mag: __nm_msub(&b.mag, &rm) })) }
fn __nm_bediv(a: Big, b: Big) -> Big { __nm_bdm(&a, &b).0 }
fn __nm_bemod(a: Big, b: Big) -> Big { __nm_bdm(&a, &b).1 }
fn __nm_blt(a: Big, b: Big) -> u8 { (if a.neg != b.neg { a.neg } else { let o = __nm_mcmp(&a.mag, &b.mag); if a.neg { o == std::cmp::Ordering::Greater } else { o == std::cmp::Ordering::Less } }) as u8 }
fn __nm_beq(a: Big, b: Big) -> u8 { (a == b) as u8 }
fn __nm_ble(a: Big, b: Big) -> u8 { __nm_blt(a.clone(), b.clone()) | __nm_beq(a, b) }
fn __nm_bdec(a: Big) -> Arc<str> { if a.mag.is_empty() { return Arc::from("0"); } let mut m = a.mag.clone(); let mut parts: Vec<u32> = Vec::new(); while !m.is_empty() { let mut rem = 0u64; for w in m.iter_mut().rev() { let t = (rem << 32) | *w as u64; *w = (t / 1_000_000_000) as u32; rem = t % 1_000_000_000; } while m.last() == Some(&0) { m.pop(); } parts.push(rem as u32); } let mut s = String::new(); if a.neg { s.push('-'); } s.push_str(&parts.last().unwrap().to_string()); for p in parts.iter().rev().skip(1) { s.push_str(&format!("{:09}", p)); } Arc::from(s) }
fn __nm_boff(x: f64) -> Big { let bits = x.to_bits(); let e = ((bits >> 52) & 0x7ff) as i64; let f = bits & ((1u64 << 52) - 1); let (m, ex) = if e == 0 { (f, -1074i64) } else { (f | (1u64 << 52), e - 1075) }; let neg = (bits >> 63) != 0; if ex >= 0 { let mut mag = vec![m as u32, (m >> 32) as u32]; let mut sh = ex as usize; while sh >= 32 { mag.insert(0, 0); sh -= 32; } if sh > 0 { let mut c = 0u32; for w in mag.iter_mut() { let nc = *w >> (32 - sh); *w = (*w << sh) | c; c = nc; } if c > 0 { mag.push(c); } } __nm_bnorm(Big { neg, mag }) } else { let sh = (-ex) as u32; let v = if sh >= 64 { 0 } else { m >> sh }; __nm_bnorm(Big { neg, mag: vec![v as u32, (v >> 32) as u32] }) } }
fn __nm_btof64(a: Big) -> f64 { __nm_bdec(a).parse::<f64>().unwrap() }
fn __nm_btof32(a: Big) -> f32 { __nm_bdec(a).parse::<f32>().unwrap() }
fn __nm_fail(m: &str) -> ! { use std::io::Write; let q = __nm_squote(m); let mut o = std::io::stdout(); let _ = write!(o, "\n{{\"outcome\":\"failed\",\"message\":{}}}\n", q); let _ = o.flush(); std::process::exit(10) }

#[derive(Clone)]
pub struct Tui_demo_State {
pub f0: Big,
pub f1: i64,
pub f2: Arc<str>,
pub f3: Big,
pub f4: Big,
}

pub fn nm_export_init() -> Tui_demo_State {
return k_ui_demo_init_0();
}

#[derive(Clone)]
pub enum __nm_Tstd_app_Event {
C0(u32),
C1(u32, i64),
C2(u32, Arc<str>),
C3(u32),
C4(u32, u32, u32, u8),
C5,
C6(u64),
C7(u64, Arc<str>),
C8(u64),
C9(u64),
C10(u64, Arc<str>),
}
#[derive(Clone)]
pub struct Tstd_app_Event { pub v: Arc<__nm_Tstd_app_Event> }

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

#[derive(Clone)]
pub struct Tui_demo_Out {
pub f0: Tui_demo_State,
pub f1: Arc<Vec<Tstd_app_Command>>,
}

pub fn nm_export_step(mut a0: Tui_demo_State, mut a1: u64, mut a2: Tstd_app_Event) -> Tui_demo_Out {
let mut t_2: Arc<dyn Fn(u64) -> Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out>> = (Arc::new(|_p0: u64| -> Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out> { __nm_trap() }) as Arc<dyn Fn(u64) -> Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out>>);
let mut t_3: Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out> = (Arc::new(|_p0: Tstd_app_Event| -> Tui_demo_Out { __nm_trap() }) as Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out>);
t_2 = k_ui_demo_step_1(a0.clone());
t_3 = (&*(t_2.clone()))(a1);
return (&*(t_3.clone()))(a2.clone());
}

#[derive(Clone)]
pub struct Tstd_ui_Color {
pub f0: u8,
pub f1: u8,
pub f2: u8,
pub f3: u8,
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

#[derive(Clone)]
pub enum __nm_Tstd_ui_Font {
C0,
C1,
}
#[derive(Clone)]
pub struct Tstd_ui_Font { pub v: Arc<__nm_Tstd_ui_Font> }

#[derive(Clone)]
pub struct Tstd_ui_TextStyle {
pub f0: Arc<str>,
pub f1: f64,
pub f2: Tstd_ui_Font,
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
}

#[derive(Clone)]
pub struct Tstd_ui_Rect {
pub f0: i32,
pub f1: i32,
pub f2: i32,
pub f3: i32,
}

#[derive(Clone)]
pub struct Tstd_ui_Text {
pub f0: Arc<str>,
pub f1: f64,
pub f2: Tstd_ui_Font,
pub f3: Tstd_ui_Color,
}

#[derive(Clone)]
pub enum __nm_Tstd_ui_Align {
C0,
C1,
C2,
}
#[derive(Clone)]
pub struct Tstd_ui_Align { pub v: Arc<__nm_Tstd_ui_Align> }

#[derive(Clone)]
pub struct Tstd_ui_Label {
pub f0: u8,
pub f1: Arc<str>,
}

#[derive(Clone)]
pub enum __nm_Tstd_ui_MenuItem {
C0(u32, Tstd_ui_Label, Arc<str>, u8, u8),
C1,
C2(Tstd_ui_Label, Arc<Vec<Tstd_ui_MenuItem>>),
}
#[derive(Clone)]
pub struct Tstd_ui_MenuItem { pub v: Arc<__nm_Tstd_ui_MenuItem> }

#[derive(Clone)]
pub struct Tstd_ui_Menu {
pub f0: Tstd_ui_Label,
pub f1: Arc<Vec<Tstd_ui_MenuItem>>,
}

#[derive(Clone)]
pub enum __nm_Tstd_ui_Node {
C0(Tstd_ui_Rect, Tstd_ui_Color),
C1(Tstd_ui_Rect, f64, Tstd_ui_Color),
C2(i32, i32, i32, i32, f64, Tstd_ui_Color),
C3(Tstd_ui_Rect, Tstd_ui_Text, Tstd_ui_Align, Tstd_ui_Align),
C4(u32, Tstd_ui_Rect, Tstd_ui_Label, Tstd_ui_Text, u8, u8),
C5(u32, Tstd_ui_Rect, Tstd_ui_Label, Arc<str>),
C6(u32, Tstd_ui_Rect, Tstd_ui_Label, i64, i64, i64),
C7(u32, Tstd_ui_Rect, Tstd_ui_Label, u32, u32, Arc<Vec<u32>>),
C8(Tstd_ui_Rect, Arc<Vec<Tstd_ui_Node>>),
C9(Tstd_ui_Rect, Arc<Vec<Tstd_ui_Menu>>),
}
#[derive(Clone)]
pub struct Tstd_ui_Node { pub v: Arc<__nm_Tstd_ui_Node> }

#[derive(Clone)]
pub struct Tstd_ui_Frame {
pub f0: Tstd_ui_Style,
pub f1: Tstd_ui_Color,
pub f2: Arc<Vec<Tstd_ui_Node>>,
pub f3: Arc<str>,
}

pub fn nm_export_view(mut a0: Tui_demo_State, mut a1: i32, mut a2: i32) -> Tstd_ui_Frame {
let mut t_5: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Frame>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Frame> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Frame>>);
let mut t_6: Arc<dyn Fn(i32) -> Tstd_ui_Frame> = (Arc::new(|_p0: i32| -> Tstd_ui_Frame { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Frame>);
t_5 = k_ui_demo_view_4(a0.clone());
t_6 = (&*(t_5.clone()))(a1);
return (&*(t_6.clone()))(a2);
}

pub fn k_ui_demo_init_0() -> Tui_demo_State {
let mut t_7: Big = Big::default();
let mut t_8: Big = Big::default();
let mut t_9: Big = Big::default();
t_7 = __nm_blit(&*(Arc::<str>::from("0")));
t_8 = __nm_blit(&*(Arc::<str>::from("0")));
t_9 = __nm_blit(&*(Arc::<str>::from("0")));
return Tui_demo_State { f0: t_7.clone(), f1: (7u64 as i64), f2: Arc::<str>::from("Noema"), f3: t_8.clone(), f4: t_9.clone() };
}

pub fn lam_11(mut cp_13: Tui_demo_State, mut cp_15: u64, mut a0: Tstd_app_Event) -> Tui_demo_Out {
let mut t_14: Arc<dyn Fn(u64) -> Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out>> = (Arc::new(|_p0: u64| -> Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out> { __nm_trap() }) as Arc<dyn Fn(u64) -> Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out>>);
let mut t_16: Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out> = (Arc::new(|_p0: Tstd_app_Event| -> Tui_demo_Out { __nm_trap() }) as Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out>);
t_14 = k_ui_demo_step_12(cp_13.clone());
t_16 = (&*(t_14.clone()))(cp_15);
return (&*(t_16.clone()))(a0.clone());
}

pub fn lam_10(mut cp_17: Tui_demo_State, mut a0: u64) -> Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out> {
return { let __c0 = cp_17.clone(); let __c1 = a0; (Arc::new(move |_a0: Tstd_app_Event| -> Tui_demo_Out { lam_11(__c0.clone(), __c1.clone(), _a0) }) as Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out>) };
}

pub fn k_ui_demo_step_1(mut a0: Tui_demo_State) -> Arc<dyn Fn(u64) -> Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out>> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: u64| -> Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out> { lam_10(__c0.clone(), _a0) }) as Arc<dyn Fn(u64) -> Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out>>) };
}

pub fn lam_19(mut cp_20: Tui_demo_State, mut cp_30: i32, mut a0: i32) -> Tstd_ui_Frame {
let mut v_21: Big = Big::default();
let mut v_22: i64 = 0i64;
let mut v_23: Arc<str> = Arc::<str>::from("");
let mut v_24: Big = Big::default();
let mut v_25: Big = Big::default();
let mut t_26: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_28: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_29: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_31: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_32: Tstd_ui_Rect = Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 };
let mut t_34: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_35: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_36: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_37: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_38: Tstd_ui_Node = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 }, Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 })) };
let mut t_39: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_40: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_41: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_42: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_43: Tstd_ui_Rect = Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 };
let mut t_45: Arc<Vec<Tstd_ui_Menu>> = Arc::new(Vec::new());
let mut t_46: Tstd_ui_Node = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 }, Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 })) };
let mut t_47: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_48: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_49: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_50: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_51: Tstd_ui_Rect = Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 };
let mut t_52: Tstd_ui_Font = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
let mut t_53: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_54: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_55: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_56: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_57: Tstd_ui_Text = Tstd_ui_Text { f0: Arc::<str>::from(""), f1: 0.0f64, f2: Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) }, f3: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 } };
let mut t_58: Tstd_ui_Align = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
let mut t_59: Tstd_ui_Align = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
let mut t_60: Tstd_ui_Node = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 }, Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 })) };
let mut t_61: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_62: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_63: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_64: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_65: Tstd_ui_Rect = Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 };
let mut t_67: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_69: Arc<str> = Arc::<str>::from("");
let mut t_70: Arc<str> = Arc::<str>::from("");
let mut t_71: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_72: Arc<str> = Arc::<str>::from("");
let mut t_73: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_74: Arc<str> = Arc::<str>::from("");
let mut t_75: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_76: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_77: Big = Big::default();
let mut t_78: Arc<str> = Arc::<str>::from("");
let mut t_79: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_80: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_81: Big = Big::default();
let mut t_82: Arc<str> = Arc::<str>::from("");
let mut t_83: Arc<str> = Arc::<str>::from("");
let mut t_84: Arc<str> = Arc::<str>::from("");
let mut t_85: Arc<str> = Arc::<str>::from("");
let mut t_86: Arc<str> = Arc::<str>::from("");
let mut t_87: Arc<str> = Arc::<str>::from("");
let mut t_88: Tstd_ui_Font = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
let mut t_89: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_90: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_91: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_92: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_93: Tstd_ui_Text = Tstd_ui_Text { f0: Arc::<str>::from(""), f1: 0.0f64, f2: Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) }, f3: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 } };
let mut t_94: Tstd_ui_Align = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
let mut t_95: Tstd_ui_Align = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
let mut t_96: Tstd_ui_Node = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 }, Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 })) };
let mut t_97: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_98: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_99: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_100: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_101: Tstd_ui_Rect = Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 };
let mut t_103: Tstd_ui_Label = Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") };
let mut t_104: Tstd_ui_Font = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
let mut t_105: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_106: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_107: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_108: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_109: Tstd_ui_Text = Tstd_ui_Text { f0: Arc::<str>::from(""), f1: 0.0f64, f2: Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) }, f3: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 } };
let mut t_110: Big = Big::default();
let mut t_111: u8 = 0u8;
let mut t_112: Tstd_ui_Node = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 }, Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 })) };
let mut t_113: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_114: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_115: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_116: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_117: Tstd_ui_Rect = Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 };
let mut t_118: Tstd_ui_Label = Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") };
let mut t_119: Tstd_ui_Font = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
let mut t_120: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_121: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_122: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_123: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_124: Tstd_ui_Text = Tstd_ui_Text { f0: Arc::<str>::from(""), f1: 0.0f64, f2: Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) }, f3: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 } };
let mut t_125: Tstd_ui_Node = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 }, Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 })) };
let mut t_126: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_127: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_128: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_129: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_130: Tstd_ui_Rect = Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 };
let mut t_131: Tstd_ui_Label = Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") };
let mut t_132: Tstd_ui_Node = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 }, Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 })) };
let mut t_133: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_134: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_135: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_136: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_137: Tstd_ui_Rect = Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 };
let mut t_138: Tstd_ui_Label = Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") };
let mut t_139: Tstd_ui_Node = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 }, Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 })) };
let mut t_140: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_141: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_142: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_143: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_144: Tstd_ui_Rect = Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 };
let mut t_145: Tstd_ui_Label = Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") };
let mut t_146: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_148: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_149: u32 = 0u32;
let mut t_150: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_151: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_152: u32 = 0u32;
let mut t_153: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_154: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_155: u32 = 0u32;
let mut t_156: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_157: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_158: u32 = 0u32;
let mut t_159: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_160: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_161: u32 = 0u32;
let mut t_162: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_163: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_164: u32 = 0u32;
let mut t_165: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_166: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_167: u32 = 0u32;
let mut t_168: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_169: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_170: u32 = 0u32;
let mut t_171: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_172: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_173: u32 = 0u32;
let mut t_174: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_175: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_176: u32 = 0u32;
let mut t_177: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_178: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_179: u32 = 0u32;
let mut t_180: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_181: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_182: u32 = 0u32;
let mut t_183: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_184: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_185: u32 = 0u32;
let mut t_186: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_187: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_188: u32 = 0u32;
let mut t_189: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_190: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_191: u32 = 0u32;
let mut t_192: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_193: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_194: u32 = 0u32;
let mut t_195: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_196: Tstd_ui_Node = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 }, Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 })) };
let mut t_197: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_198: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_199: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_200: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_201: Tstd_ui_Rect = Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 };
let mut t_202: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_203: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_204: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_205: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_206: Tstd_ui_Node = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 }, Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 })) };
let mut t_207: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_208: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_209: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_210: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_211: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_212: Tstd_ui_Node = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 }, Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 })) };
let mut t_213: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_214: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_215: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_216: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_217: Tstd_ui_Rect = Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 };
let mut t_218: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_219: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_220: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_221: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_222: Tstd_ui_Rect = Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 };
let mut t_223: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_224: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_225: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_226: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_227: Tstd_ui_Node = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 }, Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 })) };
let mut t_228: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_229: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_230: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_231: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_232: Tstd_ui_Rect = Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 };
let mut t_233: Tstd_ui_Font = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
let mut t_234: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_235: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_236: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_237: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_238: Tstd_ui_Text = Tstd_ui_Text { f0: Arc::<str>::from(""), f1: 0.0f64, f2: Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) }, f3: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 } };
let mut t_239: Tstd_ui_Align = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
let mut t_240: Tstd_ui_Align = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
let mut t_241: Tstd_ui_Node = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 }, Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 })) };
let mut t_242: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_243: Tstd_ui_Node = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 }, Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 })) };
let mut t_244: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_245: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_246: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_247: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_248: Tstd_ui_Rect = Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 };
let mut t_249: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_250: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_251: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_252: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_253: Tstd_ui_Node = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 }, Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 })) };
let mut t_254: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_255: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_256: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_257: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_258: Tstd_ui_Rect = Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 };
let mut t_259: Tstd_ui_Font = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
let mut t_260: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_261: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_262: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_263: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_264: Tstd_ui_Text = Tstd_ui_Text { f0: Arc::<str>::from(""), f1: 0.0f64, f2: Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) }, f3: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 } };
let mut t_265: Tstd_ui_Align = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
let mut t_266: Tstd_ui_Align = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
let mut t_267: Tstd_ui_Node = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 }, Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 })) };
let mut t_268: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_269: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_270: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_271: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_272: Tstd_ui_Rect = Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 };
let mut t_273: Tstd_ui_Font = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
let mut t_274: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_275: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_276: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_277: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_278: Tstd_ui_Text = Tstd_ui_Text { f0: Arc::<str>::from(""), f1: 0.0f64, f2: Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) }, f3: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 } };
let mut t_279: Tstd_ui_Align = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
let mut t_280: Tstd_ui_Align = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
let mut t_281: Tstd_ui_Node = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 }, Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 })) };
let mut t_282: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_283: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_284: i32 = 0i32;
let mut t_285: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_286: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_287: Tstd_ui_Rect = Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 };
let mut t_288: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_289: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_290: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_291: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_292: Tstd_ui_Node = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 }, Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 })) };
let mut t_293: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_294: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_295: i32 = 0i32;
let mut t_296: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_297: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_298: Tstd_ui_Rect = Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 };
let mut t_299: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_300: Arc<str> = Arc::<str>::from("");
let mut t_301: Tstd_ui_Font = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
let mut t_302: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_303: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_304: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_305: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_306: Tstd_ui_Text = Tstd_ui_Text { f0: Arc::<str>::from(""), f1: 0.0f64, f2: Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) }, f3: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 } };
let mut t_307: Tstd_ui_Align = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
let mut t_308: Tstd_ui_Align = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
let mut t_309: Tstd_ui_Node = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 }, Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 })) };
let mut x_310: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_312: Arc<dyn Fn(i32) -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>>);
let mut t_313: Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node> = (Arc::new(|_p0: Arc<str>| -> Tstd_ui_Node { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>);
let mut t_314: Tstd_ui_Node = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 }, Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 })) };
let mut t_315: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_316: Arc<dyn Fn(i32) -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>>);
let mut t_317: Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node> = (Arc::new(|_p0: Arc<str>| -> Tstd_ui_Node { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>);
let mut t_318: Tstd_ui_Node = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 }, Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 })) };
let mut t_319: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_320: Arc<dyn Fn(i32) -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>>);
let mut t_321: Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node> = (Arc::new(|_p0: Arc<str>| -> Tstd_ui_Node { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>);
let mut t_322: Tstd_ui_Node = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 }, Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 })) };
let mut x_323: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_325: Tstd_ui_Style = Tstd_ui_Style { f0: 0u8, f1: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f2: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f3: 0.0f64, f4: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f5: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f6: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f7: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f8: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f9: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f10: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f11: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f12: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f13: 0.0f64, f14: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f15: Arc::new(Vec::new()), f16: 0.0f64, f17: 0.0f64, f18: 0.0f64, f19: 0.0f64, f20: 0.0f64, f21: 0.0f64, f22: 0.0f64, f23: 0.0f64, f24: 0.0f64, f25: 0.0f64, f26: 0.0f64, f27: Arc::new(Vec::new()), f28: 0.0f64 };
let mut t_326: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_327: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_328: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_329: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
v_21 = cp_20.f0.clone();
v_22 = cp_20.f1.clone();
v_23 = cp_20.f2.clone();
v_24 = cp_20.f3.clone();
v_25 = cp_20.f4.clone();
t_26 = Arc::new(Vec::<Tstd_ui_Node>::new());
t_28 = k_ui_demo_rc_27((0u32 as i32));
t_29 = (&*(t_28.clone()))((0u32 as i32));
t_31 = (&*(t_29.clone()))(cp_30);
t_32 = (&*(t_31.clone()))((34u32 as i32));
t_34 = k_ui_demo_col_33(38u8);
t_35 = (&*(t_34.clone()))(43u8);
t_36 = (&*(t_35.clone()))(54u8);
t_37 = (&*(t_36.clone()))(255u8);
t_38 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(t_32.clone(), t_37.clone())) };
t_39 = { let mut __t = t_26.clone(); let __v = t_38.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_40 = k_ui_demo_rc_27((0u32 as i32));
t_41 = (&*(t_40.clone()))((0u32 as i32));
t_42 = (&*(t_41.clone()))(cp_30);
t_43 = (&*(t_42.clone()))((34u32 as i32));
t_45 = k_ui_demo_menu_44();
t_46 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C9(t_43.clone(), t_45.clone())) };
t_47 = { let mut __t = t_39.clone(); let __v = t_46.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_48 = k_ui_demo_rc_27((16u32 as i32));
t_49 = (&*(t_48.clone()))((44u32 as i32));
t_50 = (&*(t_49.clone()))((420u32 as i32));
t_51 = (&*(t_50.clone()))((36u32 as i32));
t_52 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_53 = k_ui_demo_col_33(240u8);
t_54 = (&*(t_53.clone()))(244u8);
t_55 = (&*(t_54.clone()))(250u8);
t_56 = (&*(t_55.clone()))(255u8);
t_57 = Tstd_ui_Text { f0: Arc::<str>::from("Noema UI demo"), f1: f64::from_bits(4627448617123184640u64), f2: t_52.clone(), f3: t_56.clone() };
t_58 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
t_59 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C1) };
t_60 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_51.clone(), t_57.clone(), t_58.clone(), t_59.clone())) };
t_61 = { let mut __t = t_47.clone(); let __v = t_60.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_62 = k_ui_demo_rc_27((16u32 as i32));
t_63 = (&*(t_62.clone()))((84u32 as i32));
t_64 = (&*(t_63.clone()))((640u32 as i32));
t_65 = (&*(t_64.clone()))((24u32 as i32));
t_67 = k_ui_demo_cat_66(Arc::<str>::from("Clicks "));
t_69 = k_ui_demo_num__68(v_21.clone());
t_70 = (&*(t_67.clone()))(t_69.clone());
t_71 = k_ui_demo_cat_66(t_70.clone());
t_72 = (&*(t_71.clone()))(Arc::<str>::from(", menu picks "));
t_73 = k_ui_demo_cat_66(t_72.clone());
t_74 = k_ui_demo_num__68(v_24.clone());
t_75 = k_ui_demo_cat_66(t_74.clone());
t_76 = k_ui_demo_cat_66(Arc::<str>::from(", window "));
t_77 = __nm_bofs(((cp_30) as i128));
t_78 = k_ui_demo_num__68(t_77.clone());
t_79 = k_ui_demo_cat_66(t_78.clone());
t_80 = k_ui_demo_cat_66(Arc::<str>::from(" x "));
t_81 = __nm_bofs(((a0) as i128));
t_82 = k_ui_demo_num__68(t_81.clone());
t_83 = (&*(t_80.clone()))(t_82.clone());
t_84 = (&*(t_79.clone()))(t_83.clone());
t_85 = (&*(t_76.clone()))(t_84.clone());
t_86 = (&*(t_75.clone()))(t_85.clone());
t_87 = (&*(t_73.clone()))(t_86.clone());
t_88 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C1) };
t_89 = k_ui_demo_col_33(170u8);
t_90 = (&*(t_89.clone()))(180u8);
t_91 = (&*(t_90.clone()))(196u8);
t_92 = (&*(t_91.clone()))(255u8);
t_93 = Tstd_ui_Text { f0: t_87.clone(), f1: f64::from_bits(4624070917402656768u64), f2: t_88.clone(), f3: t_92.clone() };
t_94 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
t_95 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C1) };
t_96 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_65.clone(), t_93.clone(), t_94.clone(), t_95.clone())) };
t_97 = { let mut __t = t_61.clone(); let __v = t_96.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_98 = k_ui_demo_rc_27((16u32 as i32));
t_99 = (&*(t_98.clone()))((120u32 as i32));
t_100 = (&*(t_99.clone()))((150u32 as i32));
t_101 = (&*(t_100.clone()))((34u32 as i32));
t_103 = k_ui_demo_labe_102(Arc::<str>::from("Count clicks"));
t_104 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_105 = k_ui_demo_col_33(240u8);
t_106 = (&*(t_105.clone()))(244u8);
t_107 = (&*(t_106.clone()))(250u8);
t_108 = (&*(t_107.clone()))(255u8);
t_109 = Tstd_ui_Text { f0: Arc::<str>::from("Click me"), f1: f64::from_bits(4624633867356078080u64), f2: t_104.clone(), f3: t_108.clone() };
t_110 = __nm_blit(&*(Arc::<str>::from("0")));
t_111 = __nm_blt(t_110.clone(), v_21.clone());
t_112 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C4(1u32, t_101.clone(), t_103.clone(), t_109.clone(), 1u8, t_111)) };
t_113 = { let mut __t = t_97.clone(); let __v = t_112.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_114 = k_ui_demo_rc_27((176u32 as i32));
t_115 = (&*(t_114.clone()))((120u32 as i32));
t_116 = (&*(t_115.clone()))((150u32 as i32));
t_117 = (&*(t_116.clone()))((34u32 as i32));
t_118 = k_ui_demo_labe_102(Arc::<str>::from("Disabled button"));
t_119 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_120 = k_ui_demo_col_33(240u8);
t_121 = (&*(t_120.clone()))(244u8);
t_122 = (&*(t_121.clone()))(250u8);
t_123 = (&*(t_122.clone()))(255u8);
t_124 = Tstd_ui_Text { f0: Arc::<str>::from("Disabled"), f1: f64::from_bits(4624633867356078080u64), f2: t_119.clone(), f3: t_123.clone() };
t_125 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C4(2u32, t_117.clone(), t_118.clone(), t_124.clone(), 0u8, 0u8)) };
t_126 = { let mut __t = t_113.clone(); let __v = t_125.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_127 = k_ui_demo_rc_27((16u32 as i32));
t_128 = (&*(t_127.clone()))((170u32 as i32));
t_129 = (&*(t_128.clone()))((310u32 as i32));
t_130 = (&*(t_129.clone()))((30u32 as i32));
t_131 = k_ui_demo_labe_102(Arc::<str>::from("Name"));
t_132 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C5(3u32, t_130.clone(), t_131.clone(), v_23.clone())) };
t_133 = { let mut __t = t_126.clone(); let __v = t_132.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_134 = k_ui_demo_rc_27((16u32 as i32));
t_135 = (&*(t_134.clone()))((210u32 as i32));
t_136 = (&*(t_135.clone()))((150u32 as i32));
t_137 = (&*(t_136.clone()))((30u32 as i32));
t_138 = k_ui_demo_labe_102(Arc::<str>::from("Amount"));
t_139 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C6(4u32, t_137.clone(), t_138.clone(), v_22, (0u64 as i64), (100u64 as i64))) };
t_140 = { let mut __t = t_133.clone(); let __v = t_139.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_141 = k_ui_demo_rc_27((360u32 as i32));
t_142 = (&*(t_141.clone()))((120u32 as i32));
t_143 = (&*(t_142.clone()))((128u32 as i32));
t_144 = (&*(t_143.clone()))((128u32 as i32));
t_145 = k_ui_demo_labe_102(Arc::<str>::from("Pixels"));
t_146 = Arc::new(Vec::<u32>::new());
t_148 = k_ui_demo_pixe_147(v_25.clone());
t_149 = (&*(t_148.clone()))(4280827080u32);
t_150 = { let mut __t = t_146.clone(); let __v = t_149; Arc::make_mut(&mut __t).push(__v); __t };
t_151 = k_ui_demo_pixe_147(v_25.clone());
t_152 = (&*(t_151.clone()))(4280837290u32);
t_153 = { let mut __t = t_150.clone(); let __v = t_152; Arc::make_mut(&mut __t).push(__v); __t };
t_154 = k_ui_demo_pixe_147(v_25.clone());
t_155 = (&*(t_154.clone()))(4280847500u32);
t_156 = { let mut __t = t_153.clone(); let __v = t_155; Arc::make_mut(&mut __t).push(__v); __t };
t_157 = k_ui_demo_pixe_147(v_25.clone());
t_158 = (&*(t_157.clone()))(4280857710u32);
t_159 = { let mut __t = t_156.clone(); let __v = t_158; Arc::make_mut(&mut __t).push(__v); __t };
t_160 = k_ui_demo_pixe_147(v_25.clone());
t_161 = (&*(t_160.clone()))(4284103880u32);
t_162 = { let mut __t = t_159.clone(); let __v = t_161; Arc::make_mut(&mut __t).push(__v); __t };
t_163 = k_ui_demo_pixe_147(v_25.clone());
t_164 = (&*(t_163.clone()))(4284114090u32);
t_165 = { let mut __t = t_162.clone(); let __v = t_164; Arc::make_mut(&mut __t).push(__v); __t };
t_166 = k_ui_demo_pixe_147(v_25.clone());
t_167 = (&*(t_166.clone()))(4284124300u32);
t_168 = { let mut __t = t_165.clone(); let __v = t_167; Arc::make_mut(&mut __t).push(__v); __t };
t_169 = k_ui_demo_pixe_147(v_25.clone());
t_170 = (&*(t_169.clone()))(4284134510u32);
t_171 = { let mut __t = t_168.clone(); let __v = t_170; Arc::make_mut(&mut __t).push(__v); __t };
t_172 = k_ui_demo_pixe_147(v_25.clone());
t_173 = (&*(t_172.clone()))(4287380680u32);
t_174 = { let mut __t = t_171.clone(); let __v = t_173; Arc::make_mut(&mut __t).push(__v); __t };
t_175 = k_ui_demo_pixe_147(v_25.clone());
t_176 = (&*(t_175.clone()))(4287390890u32);
t_177 = { let mut __t = t_174.clone(); let __v = t_176; Arc::make_mut(&mut __t).push(__v); __t };
t_178 = k_ui_demo_pixe_147(v_25.clone());
t_179 = (&*(t_178.clone()))(4287401100u32);
t_180 = { let mut __t = t_177.clone(); let __v = t_179; Arc::make_mut(&mut __t).push(__v); __t };
t_181 = k_ui_demo_pixe_147(v_25.clone());
t_182 = (&*(t_181.clone()))(4287411310u32);
t_183 = { let mut __t = t_180.clone(); let __v = t_182; Arc::make_mut(&mut __t).push(__v); __t };
t_184 = k_ui_demo_pixe_147(v_25.clone());
t_185 = (&*(t_184.clone()))(4290657480u32);
t_186 = { let mut __t = t_183.clone(); let __v = t_185; Arc::make_mut(&mut __t).push(__v); __t };
t_187 = k_ui_demo_pixe_147(v_25.clone());
t_188 = (&*(t_187.clone()))(4290667690u32);
t_189 = { let mut __t = t_186.clone(); let __v = t_188; Arc::make_mut(&mut __t).push(__v); __t };
t_190 = k_ui_demo_pixe_147(v_25.clone());
t_191 = (&*(t_190.clone()))(4290677900u32);
t_192 = { let mut __t = t_189.clone(); let __v = t_191; Arc::make_mut(&mut __t).push(__v); __t };
t_193 = k_ui_demo_pixe_147(v_25.clone());
t_194 = (&*(t_193.clone()))(4290688110u32);
t_195 = { let mut __t = t_192.clone(); let __v = t_194; Arc::make_mut(&mut __t).push(__v); __t };
t_196 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C7(5u32, t_144.clone(), t_145.clone(), 4u32, 4u32, t_195.clone())) };
t_197 = { let mut __t = t_140.clone(); let __v = t_196.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_198 = k_ui_demo_rc_27((356u32 as i32));
t_199 = (&*(t_198.clone()))((116u32 as i32));
t_200 = (&*(t_199.clone()))((136u32 as i32));
t_201 = (&*(t_200.clone()))((136u32 as i32));
t_202 = k_ui_demo_col_33(110u8);
t_203 = (&*(t_202.clone()))(170u8);
t_204 = (&*(t_203.clone()))(255u8);
t_205 = (&*(t_204.clone()))(255u8);
t_206 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C1(t_201.clone(), f64::from_bits(4611686018427387904u64), t_205.clone())) };
t_207 = { let mut __t = t_197.clone(); let __v = t_206.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_208 = k_ui_demo_col_33(70u8);
t_209 = (&*(t_208.clone()))(78u8);
t_210 = (&*(t_209.clone()))(92u8);
t_211 = (&*(t_210.clone()))(255u8);
t_212 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C2((16u32 as i32), (270u32 as i32), (492u32 as i32), (270u32 as i32), f64::from_bits(4611686018427387904u64), t_211.clone())) };
t_213 = { let mut __t = t_207.clone(); let __v = t_212.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_214 = k_ui_demo_rc_27((16u32 as i32));
t_215 = (&*(t_214.clone()))((284u32 as i32));
t_216 = (&*(t_215.clone()))((200u32 as i32));
t_217 = (&*(t_216.clone()))((44u32 as i32));
t_218 = Arc::new(Vec::<Tstd_ui_Node>::new());
t_219 = k_ui_demo_rc_27((16u32 as i32));
t_220 = (&*(t_219.clone()))((284u32 as i32));
t_221 = (&*(t_220.clone()))((200u32 as i32));
t_222 = (&*(t_221.clone()))((44u32 as i32));
t_223 = k_ui_demo_col_33(48u8);
t_224 = (&*(t_223.clone()))(56u8);
t_225 = (&*(t_224.clone()))(70u8);
t_226 = (&*(t_225.clone()))(255u8);
t_227 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(t_222.clone(), t_226.clone())) };
t_228 = { let mut __t = t_218.clone(); let __v = t_227.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_229 = k_ui_demo_rc_27((24u32 as i32));
t_230 = (&*(t_229.clone()))((284u32 as i32));
t_231 = (&*(t_230.clone()))((600u32 as i32));
t_232 = (&*(t_231.clone()))((44u32 as i32));
t_233 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_234 = k_ui_demo_col_33(255u8);
t_235 = (&*(t_234.clone()))(220u8);
t_236 = (&*(t_235.clone()))(140u8);
t_237 = (&*(t_236.clone()))(255u8);
t_238 = Tstd_ui_Text { f0: Arc::<str>::from("This text is wider than its clip rectangle and is cut at the edge"), f1: f64::from_bits(4624633867356078080u64), f2: t_233.clone(), f3: t_237.clone() };
t_239 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
t_240 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C1) };
t_241 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_232.clone(), t_238.clone(), t_239.clone(), t_240.clone())) };
t_242 = { let mut __t = t_228.clone(); let __v = t_241.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_243 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C8(t_217.clone(), t_242.clone())) };
t_244 = { let mut __t = t_213.clone(); let __v = t_243.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_245 = k_ui_demo_rc_27((240u32 as i32));
t_246 = (&*(t_245.clone()))((284u32 as i32));
t_247 = (&*(t_246.clone()))((252u32 as i32));
t_248 = (&*(t_247.clone()))((44u32 as i32));
t_249 = k_ui_demo_col_33(140u8);
t_250 = (&*(t_249.clone()))(148u8);
t_251 = (&*(t_250.clone()))(162u8);
t_252 = (&*(t_251.clone()))(255u8);
t_253 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C1(t_248.clone(), f64::from_bits(4607182418800017408u64), t_252.clone())) };
t_254 = { let mut __t = t_244.clone(); let __v = t_253.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_255 = k_ui_demo_rc_27((240u32 as i32));
t_256 = (&*(t_255.clone()))((284u32 as i32));
t_257 = (&*(t_256.clone()))((252u32 as i32));
t_258 = (&*(t_257.clone()))((44u32 as i32));
t_259 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_260 = k_ui_demo_col_33(200u8);
t_261 = (&*(t_260.clone()))(255u8);
t_262 = (&*(t_261.clone()))(200u8);
t_263 = (&*(t_262.clone()))(255u8);
t_264 = Tstd_ui_Text { f0: Arc::<str>::from("Centered text"), f1: f64::from_bits(4624633867356078080u64), f2: t_259.clone(), f3: t_263.clone() };
t_265 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C1) };
t_266 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C1) };
t_267 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_258.clone(), t_264.clone(), t_265.clone(), t_266.clone())) };
t_268 = { let mut __t = t_254.clone(); let __v = t_267.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_269 = k_ui_demo_rc_27((16u32 as i32));
t_270 = (&*(t_269.clone()))((340u32 as i32));
t_271 = (&*(t_270.clone()))((476u32 as i32));
t_272 = (&*(t_271.clone()))((24u32 as i32));
t_273 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_274 = k_ui_demo_col_33(140u8);
t_275 = (&*(t_274.clone()))(148u8);
t_276 = (&*(t_275.clone()))(162u8);
t_277 = (&*(t_276.clone()))(255u8);
t_278 = Tstd_ui_Text { f0: Arc::<str>::from("Right aligned caption"), f1: f64::from_bits(4622945017495814144u64), f2: t_273.clone(), f3: t_277.clone() };
t_279 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C2) };
t_280 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
t_281 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_272.clone(), t_278.clone(), t_279.clone(), t_280.clone())) };
t_282 = { let mut __t = t_268.clone(); let __v = t_281.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_283 = k_ui_demo_rc_27((0u32 as i32));
t_284 = (a0).wrapping_sub((26u32 as i32));
t_285 = (&*(t_283.clone()))(t_284);
t_286 = (&*(t_285.clone()))(cp_30);
t_287 = (&*(t_286.clone()))((26u32 as i32));
t_288 = k_ui_demo_col_33(38u8);
t_289 = (&*(t_288.clone()))(43u8);
t_290 = (&*(t_289.clone()))(54u8);
t_291 = (&*(t_290.clone()))(255u8);
t_292 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(t_287.clone(), t_291.clone())) };
t_293 = { let mut __t = t_282.clone(); let __v = t_292.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_294 = k_ui_demo_rc_27((10u32 as i32));
t_295 = (a0).wrapping_sub((26u32 as i32));
t_296 = (&*(t_294.clone()))(t_295);
t_297 = (&*(t_296.clone()))(cp_30);
t_298 = (&*(t_297.clone()))((26u32 as i32));
t_299 = k_ui_demo_cat_66(Arc::<str>::from("Name: "));
t_300 = (&*(t_299.clone()))(v_23.clone());
t_301 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_302 = k_ui_demo_col_33(170u8);
t_303 = (&*(t_302.clone()))(180u8);
t_304 = (&*(t_303.clone()))(196u8);
t_305 = (&*(t_304.clone()))(255u8);
t_306 = Tstd_ui_Text { f0: t_300.clone(), f1: f64::from_bits(4622945017495814144u64), f2: t_301.clone(), f3: t_305.clone() };
t_307 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
t_308 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C1) };
t_309 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_298.clone(), t_306.clone(), t_307.clone(), t_308.clone())) };
x_310 = { let mut __t = t_293.clone(); let __v = t_309.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_312 = k_ui_demo_btn_311(6u32);
t_313 = (&*(t_312.clone()))((16u32 as i32));
t_314 = (&*(t_313.clone()))(Arc::<str>::from("Open URL"));
t_315 = { let mut __t = x_310.clone(); let __v = t_314.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_316 = k_ui_demo_btn_311(7u32);
t_317 = (&*(t_316.clone()))((176u32 as i32));
t_318 = (&*(t_317.clone()))(Arc::<str>::from("Pick file"));
t_319 = { let mut __t = t_315.clone(); let __v = t_318.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_320 = k_ui_demo_btn_311(8u32);
t_321 = (&*(t_320.clone()))((336u32 as i32));
t_322 = (&*(t_321.clone()))(Arc::<str>::from("Write file"));
x_323 = { let mut __t = t_319.clone(); let __v = t_322.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_325 = k_ui_demo_styl_324();
t_326 = k_ui_demo_col_33(26u8);
t_327 = (&*(t_326.clone()))(29u8);
t_328 = (&*(t_327.clone()))(36u8);
t_329 = (&*(t_328.clone()))(255u8);
return Tstd_ui_Frame { f0: t_325.clone(), f1: t_329.clone(), f2: x_323.clone(), f3: Arc::<str>::from("Noema UI demo") };
}

pub fn lam_18(mut cp_330: Tui_demo_State, mut a0: i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Frame> {
return { let __c0 = cp_330.clone(); let __c1 = a0; (Arc::new(move |_a0: i32| -> Tstd_ui_Frame { lam_19(__c0.clone(), __c1.clone(), _a0) }) as Arc<dyn Fn(i32) -> Tstd_ui_Frame>) };
}

pub fn k_ui_demo_view_4(mut a0: Tui_demo_State) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Frame>> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Frame> { lam_18(__c0.clone(), _a0) }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Frame>>) };
}

pub fn lam_332(mut cp_333: Tui_demo_State, mut a0: Tstd_app_Event) -> Tui_demo_Out {
let mut v_334: Big = Big::default();
let mut v_335: i64 = 0i64;
let mut v_336: Arc<str> = Arc::<str>::from("");
let mut v_337: Big = Big::default();
let mut v_338: Big = Big::default();
let mut v_339: u32 = 0u32;
let mut t_340: Big = Big::default();
let mut t_341: Big = Big::default();
let mut x_342: Tui_demo_State = Tui_demo_State { f0: Big::default(), f1: 0i64, f2: Arc::<str>::from(""), f3: Big::default(), f4: Big::default() };
let mut t_343: u8 = 0u8;
let mut t_344: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut t_345: Tstd_app_Command = Tstd_app_Command { v: Arc::new(__nm_Tstd_app_Command::C0(Arc::<str>::from(""))) };
let mut t_346: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut t_347: u8 = 0u8;
let mut t_348: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut t_349: Tstd_app_Command = Tstd_app_Command { v: Arc::new(__nm_Tstd_app_Command::C0(Arc::<str>::from(""))) };
let mut t_350: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut t_351: u8 = 0u8;
let mut t_352: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut t_353: Tstd_app_Command = Tstd_app_Command { v: Arc::new(__nm_Tstd_app_Command::C0(Arc::<str>::from(""))) };
let mut t_354: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut r_356: Tui_demo_Out = Tui_demo_Out { f0: Tui_demo_State { f0: Big::default(), f1: 0i64, f2: Arc::<str>::from(""), f3: Big::default(), f4: Big::default() }, f1: Arc::new(Vec::new()) };
let mut r_357: Tui_demo_Out = Tui_demo_Out { f0: Tui_demo_State { f0: Big::default(), f1: 0i64, f2: Arc::<str>::from(""), f3: Big::default(), f4: Big::default() }, f1: Arc::new(Vec::new()) };
let mut r_358: Tui_demo_Out = Tui_demo_Out { f0: Tui_demo_State { f0: Big::default(), f1: 0i64, f2: Arc::<str>::from(""), f3: Big::default(), f4: Big::default() }, f1: Arc::new(Vec::new()) };
let mut v_359: u32 = 0u32;
let mut v_360: i64 = 0i64;
let mut t_361: Tui_demo_State = Tui_demo_State { f0: Big::default(), f1: 0i64, f2: Arc::<str>::from(""), f3: Big::default(), f4: Big::default() };
let mut v_362: u32 = 0u32;
let mut v_363: Arc<str> = Arc::<str>::from("");
let mut t_364: Tui_demo_State = Tui_demo_State { f0: Big::default(), f1: 0i64, f2: Arc::<str>::from(""), f3: Big::default(), f4: Big::default() };
let mut v_365: u32 = 0u32;
let mut t_366: Big = Big::default();
let mut t_367: Big = Big::default();
let mut x_368: Tui_demo_State = Tui_demo_State { f0: Big::default(), f1: 0i64, f2: Arc::<str>::from(""), f3: Big::default(), f4: Big::default() };
let mut t_369: u8 = 0u8;
let mut t_370: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut t_371: Tstd_app_Command = Tstd_app_Command { v: Arc::new(__nm_Tstd_app_Command::C0(Arc::<str>::from(""))) };
let mut t_372: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut t_373: u8 = 0u8;
let mut t_374: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut t_375: Tstd_app_Command = Tstd_app_Command { v: Arc::new(__nm_Tstd_app_Command::C0(Arc::<str>::from(""))) };
let mut t_376: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut r_377: Tui_demo_Out = Tui_demo_Out { f0: Tui_demo_State { f0: Big::default(), f1: 0i64, f2: Arc::<str>::from(""), f3: Big::default(), f4: Big::default() }, f1: Arc::new(Vec::new()) };
let mut r_378: Tui_demo_Out = Tui_demo_Out { f0: Tui_demo_State { f0: Big::default(), f1: 0i64, f2: Arc::<str>::from(""), f3: Big::default(), f4: Big::default() }, f1: Arc::new(Vec::new()) };
let mut v_379: u32 = 0u32;
let mut v_380: u32 = 0u32;
let mut v_381: u32 = 0u32;
let mut v_382: u8 = 0u8;
let mut t_383: Big = Big::default();
let mut t_384: Big = Big::default();
let mut t_385: Tui_demo_State = Tui_demo_State { f0: Big::default(), f1: 0i64, f2: Arc::<str>::from(""), f3: Big::default(), f4: Big::default() };
let mut t_386: Tui_demo_State = Tui_demo_State { f0: Big::default(), f1: 0i64, f2: Arc::<str>::from(""), f3: Big::default(), f4: Big::default() };
let mut r_387: Tui_demo_Out = Tui_demo_Out { f0: Tui_demo_State { f0: Big::default(), f1: 0i64, f2: Arc::<str>::from(""), f3: Big::default(), f4: Big::default() }, f1: Arc::new(Vec::new()) };
let mut t_388: Tui_demo_State = Tui_demo_State { f0: Big::default(), f1: 0i64, f2: Arc::<str>::from(""), f3: Big::default(), f4: Big::default() };
let mut v_389: u64 = 0u64;
let mut t_390: Tui_demo_State = Tui_demo_State { f0: Big::default(), f1: 0i64, f2: Arc::<str>::from(""), f3: Big::default(), f4: Big::default() };
let mut v_391: u64 = 0u64;
let mut v_392: Arc<str> = Arc::<str>::from("");
let mut t_393: Tui_demo_State = Tui_demo_State { f0: Big::default(), f1: 0i64, f2: Arc::<str>::from(""), f3: Big::default(), f4: Big::default() };
let mut t_394: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut t_395: Tstd_app_Command = Tstd_app_Command { v: Arc::new(__nm_Tstd_app_Command::C0(Arc::<str>::from(""))) };
let mut t_396: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut v_397: u64 = 0u64;
let mut t_398: Tui_demo_State = Tui_demo_State { f0: Big::default(), f1: 0i64, f2: Arc::<str>::from(""), f3: Big::default(), f4: Big::default() };
let mut v_399: u64 = 0u64;
let mut t_400: Tui_demo_State = Tui_demo_State { f0: Big::default(), f1: 0i64, f2: Arc::<str>::from(""), f3: Big::default(), f4: Big::default() };
let mut v_401: u64 = 0u64;
let mut v_402: Arc<str> = Arc::<str>::from("");
let mut t_403: Tui_demo_State = Tui_demo_State { f0: Big::default(), f1: 0i64, f2: Arc::<str>::from(""), f3: Big::default(), f4: Big::default() };
let mut r_404: Tui_demo_Out = Tui_demo_Out { f0: Tui_demo_State { f0: Big::default(), f1: 0i64, f2: Arc::<str>::from(""), f3: Big::default(), f4: Big::default() }, f1: Arc::new(Vec::new()) };
v_334 = cp_333.f0.clone();
v_335 = cp_333.f1.clone();
v_336 = cp_333.f2.clone();
v_337 = cp_333.f3.clone();
v_338 = cp_333.f4.clone();
{ let __nm_s = a0.clone();
match &*__nm_s.v {
__nm_Tstd_app_Event::C0(__f0) => {
v_339 = __f0.clone();
t_340 = __nm_blit(&*(Arc::<str>::from("1")));
t_341 = __nm_badd(v_334.clone(), t_340.clone());
x_342 = Tui_demo_State { f0: t_341.clone(), f1: v_335, f2: v_336.clone(), f3: v_337.clone(), f4: v_338.clone() };
t_343 = (((v_339) == (6u32)) as u8);
if (t_343) != 0 {
t_344 = Arc::new(Vec::<Tstd_app_Command>::new());
t_345 = Tstd_app_Command { v: Arc::new(__nm_Tstd_app_Command::C8(Arc::<str>::from("https://example.org/noema"))) };
t_346 = { let mut __t = t_344.clone(); let __v = t_345.clone(); Arc::make_mut(&mut __t).push(__v); __t };
r_358 = Tui_demo_Out { f0: x_342.clone(), f1: t_346.clone() };
} else {
t_347 = (((v_339) == (7u32)) as u8);
if (t_347) != 0 {
t_348 = Arc::new(Vec::<Tstd_app_Command>::new());
t_349 = Tstd_app_Command { v: Arc::new(__nm_Tstd_app_Command::C9(1u64, Arc::<str>::from("*.txt"))) };
t_350 = { let mut __t = t_348.clone(); let __v = t_349.clone(); Arc::make_mut(&mut __t).push(__v); __t };
r_357 = Tui_demo_Out { f0: x_342.clone(), f1: t_350.clone() };
} else {
t_351 = (((v_339) == (8u32)) as u8);
if (t_351) != 0 {
t_352 = Arc::new(Vec::<Tstd_app_Command>::new());
t_353 = Tstd_app_Command { v: Arc::new(__nm_Tstd_app_Command::C10(2u64, Arc::<str>::from("app-files/note.txt"), v_336.clone())) };
t_354 = { let mut __t = t_352.clone(); let __v = t_353.clone(); Arc::make_mut(&mut __t).push(__v); __t };
r_356 = Tui_demo_Out { f0: x_342.clone(), f1: t_354.clone() };
} else {
r_356 = k_ui_demo_out__355(x_342.clone());
}
r_357 = r_356.clone();
}
r_358 = r_357.clone();
}
r_404 = r_358.clone();
}
__nm_Tstd_app_Event::C1(__f0, __f1) => {
v_359 = __f0.clone();
v_360 = __f1.clone();
t_361 = Tui_demo_State { f0: v_334.clone(), f1: v_360, f2: v_336.clone(), f3: v_337.clone(), f4: v_338.clone() };
r_404 = k_ui_demo_out__355(t_361.clone());
}
__nm_Tstd_app_Event::C2(__f0, __f1) => {
v_362 = __f0.clone();
v_363 = __f1.clone();
t_364 = Tui_demo_State { f0: v_334.clone(), f1: v_335, f2: v_363.clone(), f3: v_337.clone(), f4: v_338.clone() };
r_404 = k_ui_demo_out__355(t_364.clone());
}
__nm_Tstd_app_Event::C3(__f0) => {
v_365 = __f0.clone();
t_366 = __nm_blit(&*(Arc::<str>::from("1")));
t_367 = __nm_badd(v_337.clone(), t_366.clone());
x_368 = Tui_demo_State { f0: v_334.clone(), f1: v_335, f2: v_336.clone(), f3: t_367.clone(), f4: v_338.clone() };
t_369 = (((v_365) == (13u32)) as u8);
if (t_369) != 0 {
t_370 = Arc::new(Vec::<Tstd_app_Command>::new());
t_371 = Tstd_app_Command { v: Arc::new(__nm_Tstd_app_Command::C7) };
t_372 = { let mut __t = t_370.clone(); let __v = t_371.clone(); Arc::make_mut(&mut __t).push(__v); __t };
r_378 = Tui_demo_Out { f0: x_368.clone(), f1: t_372.clone() };
} else {
t_373 = (((v_365) == (10u32)) as u8);
if (t_373) != 0 {
t_374 = Arc::new(Vec::<Tstd_app_Command>::new());
t_375 = Tstd_app_Command { v: Arc::new(__nm_Tstd_app_Command::C2(Arc::<str>::from("menu: count"))) };
t_376 = { let mut __t = t_374.clone(); let __v = t_375.clone(); Arc::make_mut(&mut __t).push(__v); __t };
r_377 = Tui_demo_Out { f0: x_368.clone(), f1: t_376.clone() };
} else {
r_377 = k_ui_demo_out__355(x_368.clone());
}
r_378 = r_377.clone();
}
r_404 = r_378.clone();
}
__nm_Tstd_app_Event::C4(__f0, __f1, __f2, __f3) => {
v_379 = __f0.clone();
v_380 = __f1.clone();
v_381 = __f2.clone();
v_382 = __f3.clone();
if (v_382) != 0 {
t_383 = __nm_blit(&*(Arc::<str>::from("1")));
t_384 = __nm_badd(v_338.clone(), t_383.clone());
t_385 = Tui_demo_State { f0: v_334.clone(), f1: v_335, f2: v_336.clone(), f3: v_337.clone(), f4: t_384.clone() };
r_387 = k_ui_demo_out__355(t_385.clone());
} else {
t_386 = Tui_demo_State { f0: v_334.clone(), f1: v_335, f2: v_336.clone(), f3: v_337.clone(), f4: v_338.clone() };
r_387 = k_ui_demo_out__355(t_386.clone());
}
r_404 = r_387.clone();
}
__nm_Tstd_app_Event::C5 => {
t_388 = Tui_demo_State { f0: v_334.clone(), f1: v_335, f2: v_336.clone(), f3: v_337.clone(), f4: v_338.clone() };
r_404 = k_ui_demo_out__355(t_388.clone());
}
__nm_Tstd_app_Event::C6(__f0) => {
v_389 = __f0.clone();
t_390 = Tui_demo_State { f0: v_334.clone(), f1: v_335, f2: v_336.clone(), f3: v_337.clone(), f4: v_338.clone() };
r_404 = k_ui_demo_out__355(t_390.clone());
}
__nm_Tstd_app_Event::C7(__f0, __f1) => {
v_391 = __f0.clone();
v_392 = __f1.clone();
t_393 = Tui_demo_State { f0: v_334.clone(), f1: v_335, f2: v_336.clone(), f3: v_337.clone(), f4: v_338.clone() };
t_394 = Arc::new(Vec::<Tstd_app_Command>::new());
t_395 = Tstd_app_Command { v: Arc::new(__nm_Tstd_app_Command::C10(3u64, v_392.clone(), v_336.clone())) };
t_396 = { let mut __t = t_394.clone(); let __v = t_395.clone(); Arc::make_mut(&mut __t).push(__v); __t };
r_404 = Tui_demo_Out { f0: t_393.clone(), f1: t_396.clone() };
}
__nm_Tstd_app_Event::C8(__f0) => {
v_397 = __f0.clone();
t_398 = Tui_demo_State { f0: v_334.clone(), f1: v_335, f2: v_336.clone(), f3: v_337.clone(), f4: v_338.clone() };
r_404 = k_ui_demo_out__355(t_398.clone());
}
__nm_Tstd_app_Event::C9(__f0) => {
v_399 = __f0.clone();
t_400 = Tui_demo_State { f0: v_334.clone(), f1: v_335, f2: v_336.clone(), f3: v_337.clone(), f4: v_338.clone() };
r_404 = k_ui_demo_out__355(t_400.clone());
}
__nm_Tstd_app_Event::C10(__f0, __f1) => {
v_401 = __f0.clone();
v_402 = __f1.clone();
t_403 = Tui_demo_State { f0: v_334.clone(), f1: v_335, f2: v_336.clone(), f3: v_337.clone(), f4: v_338.clone() };
r_404 = k_ui_demo_out__355(t_403.clone());
}
_ => {
__nm_trap();
}
}
}
return r_404.clone();
}

pub fn lam_331(mut cp_405: Tui_demo_State, mut a0: u64) -> Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out> {
return { let __c0 = cp_405.clone(); (Arc::new(move |_a0: Tstd_app_Event| -> Tui_demo_Out { lam_332(__c0.clone(), _a0) }) as Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out>) };
}

pub fn k_ui_demo_step_12(mut a0: Tui_demo_State) -> Arc<dyn Fn(u64) -> Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out>> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: u64| -> Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out> { lam_331(__c0.clone(), _a0) }) as Arc<dyn Fn(u64) -> Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out>>) };
}

pub fn lam_408(mut cp_409: i32, mut cp_410: i32, mut cp_411: i32, mut a0: i32) -> Tstd_ui_Rect {
return Tstd_ui_Rect { f0: cp_409, f1: cp_410, f2: cp_411, f3: a0 };
}

pub fn lam_407(mut cp_412: i32, mut cp_413: i32, mut a0: i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> {
return { let __c0 = cp_412; let __c1 = cp_413; let __c2 = a0; (Arc::new(move |_a0: i32| -> Tstd_ui_Rect { lam_408(__c0.clone(), __c1.clone(), __c2.clone(), _a0) }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>) };
}

pub fn lam_406(mut cp_414: i32, mut a0: i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> {
return { let __c0 = cp_414; let __c1 = a0; (Arc::new(move |_a0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { lam_407(__c0.clone(), __c1.clone(), _a0) }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>) };
}

pub fn k_ui_demo_rc_27(mut a0: i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> {
return { let __c0 = a0; (Arc::new(move |_a0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { lam_406(__c0.clone(), _a0) }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>) };
}

pub fn lam_417(mut cp_418: u8, mut cp_419: u8, mut cp_420: u8, mut a0: u8) -> Tstd_ui_Color {
return Tstd_ui_Color { f0: cp_418, f1: cp_419, f2: cp_420, f3: a0 };
}

pub fn lam_416(mut cp_421: u8, mut cp_422: u8, mut a0: u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color> {
return { let __c0 = cp_421; let __c1 = cp_422; let __c2 = a0; (Arc::new(move |_a0: u8| -> Tstd_ui_Color { lam_417(__c0.clone(), __c1.clone(), __c2.clone(), _a0) }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>) };
}

pub fn lam_415(mut cp_423: u8, mut a0: u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> {
return { let __c0 = cp_423; let __c1 = a0; (Arc::new(move |_a0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { lam_416(__c0.clone(), __c1.clone(), _a0) }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>) };
}

pub fn k_ui_demo_col_33(mut a0: u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> {
return { let __c0 = a0; (Arc::new(move |_a0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { lam_415(__c0.clone(), _a0) }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>) };
}

pub fn k_ui_demo_menu_44() -> Arc<Vec<Tstd_ui_Menu>> {
let mut t_424: Arc<Vec<Tstd_ui_Menu>> = Arc::new(Vec::new());
let mut t_425: Tstd_ui_Label = Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") };
let mut t_426: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_427: Tstd_ui_Label = Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") };
let mut t_428: Tstd_ui_MenuItem = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(0u32, Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") }, Arc::<str>::from(""), 0u8, 0u8)) };
let mut t_429: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_430: Tstd_ui_Label = Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") };
let mut t_431: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_432: Tstd_ui_Label = Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") };
let mut t_433: Tstd_ui_MenuItem = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(0u32, Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") }, Arc::<str>::from(""), 0u8, 0u8)) };
let mut t_434: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_435: Tstd_ui_Label = Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") };
let mut t_436: Tstd_ui_MenuItem = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(0u32, Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") }, Arc::<str>::from(""), 0u8, 0u8)) };
let mut t_437: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_438: Tstd_ui_MenuItem = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(0u32, Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") }, Arc::<str>::from(""), 0u8, 0u8)) };
let mut t_439: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_440: Tstd_ui_MenuItem = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(0u32, Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") }, Arc::<str>::from(""), 0u8, 0u8)) };
let mut t_441: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_442: Tstd_ui_Label = Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") };
let mut t_443: Tstd_ui_MenuItem = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(0u32, Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") }, Arc::<str>::from(""), 0u8, 0u8)) };
let mut t_444: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_445: Tstd_ui_Menu = Tstd_ui_Menu { f0: Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") }, f1: Arc::new(Vec::new()) };
let mut t_446: Arc<Vec<Tstd_ui_Menu>> = Arc::new(Vec::new());
let mut t_447: Tstd_ui_Label = Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") };
let mut t_448: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_449: Tstd_ui_Label = Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") };
let mut t_450: Tstd_ui_MenuItem = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(0u32, Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") }, Arc::<str>::from(""), 0u8, 0u8)) };
let mut t_451: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_452: Tstd_ui_Label = Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") };
let mut t_453: Tstd_ui_MenuItem = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(0u32, Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") }, Arc::<str>::from(""), 0u8, 0u8)) };
let mut t_454: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_455: Tstd_ui_Menu = Tstd_ui_Menu { f0: Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") }, f1: Arc::new(Vec::new()) };
t_424 = Arc::new(Vec::<Tstd_ui_Menu>::new());
t_425 = k_ui_demo_labe_102(Arc::<str>::from("File"));
t_426 = Arc::new(Vec::<Tstd_ui_MenuItem>::new());
t_427 = k_ui_demo_labe_102(Arc::<str>::from("Count"));
t_428 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(10u32, t_427.clone(), Arc::<str>::from("Ctrl+K"), 1u8, 0u8)) };
t_429 = { let mut __t = t_426.clone(); let __v = t_428.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_430 = k_ui_demo_labe_102(Arc::<str>::from("Recent"));
t_431 = Arc::new(Vec::<Tstd_ui_MenuItem>::new());
t_432 = k_ui_demo_labe_102(Arc::<str>::from("First"));
t_433 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(11u32, t_432.clone(), Arc::<str>::from(""), 1u8, 1u8)) };
t_434 = { let mut __t = t_431.clone(); let __v = t_433.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_435 = k_ui_demo_labe_102(Arc::<str>::from("Second (disabled)"));
t_436 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(12u32, t_435.clone(), Arc::<str>::from(""), 0u8, 0u8)) };
t_437 = { let mut __t = t_434.clone(); let __v = t_436.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_438 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C2(t_430.clone(), t_437.clone())) };
t_439 = { let mut __t = t_429.clone(); let __v = t_438.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_440 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C1) };
t_441 = { let mut __t = t_439.clone(); let __v = t_440.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_442 = k_ui_demo_labe_102(Arc::<str>::from("Quit"));
t_443 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(13u32, t_442.clone(), Arc::<str>::from("Ctrl+Q"), 1u8, 0u8)) };
t_444 = { let mut __t = t_441.clone(); let __v = t_443.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_445 = Tstd_ui_Menu { f0: t_425.clone(), f1: t_444.clone() };
t_446 = { let mut __t = t_424.clone(); let __v = t_445.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_447 = k_ui_demo_labe_102(Arc::<str>::from("View"));
t_448 = Arc::new(Vec::<Tstd_ui_MenuItem>::new());
t_449 = k_ui_demo_labe_102(Arc::<str>::from("Zoom in"));
t_450 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(20u32, t_449.clone(), Arc::<str>::from("Ctrl++"), 1u8, 0u8)) };
t_451 = { let mut __t = t_448.clone(); let __v = t_450.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_452 = k_ui_demo_labe_102(Arc::<str>::from("Zoom out"));
t_453 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(21u32, t_452.clone(), Arc::<str>::from("Ctrl+-"), 1u8, 0u8)) };
t_454 = { let mut __t = t_451.clone(); let __v = t_453.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_455 = Tstd_ui_Menu { f0: t_447.clone(), f1: t_454.clone() };
return { let mut __t = t_446.clone(); let __v = t_455.clone(); Arc::make_mut(&mut __t).push(__v); __t };
}

pub fn lam_456(mut cp_457: Arc<str>, mut a0: Arc<str>) -> Arc<str> {
return __nm_cat(&*(cp_457.clone()), &*(a0.clone()));
}

pub fn k_ui_demo_cat_66(mut a0: Arc<str>) -> Arc<dyn Fn(Arc<str>) -> Arc<str>> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: Arc<str>| -> Arc<str> { lam_456(__c0.clone(), _a0) }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>) };
}

pub fn k_ui_demo_num__68(mut a0: Big) -> Arc<str> {
return __nm_bdec(a0.clone());
}

pub fn k_ui_demo_labe_102(mut a0: Arc<str>) -> Tstd_ui_Label {
let mut t_458: Big = Big::default();
let mut t_459: Big = Big::default();
let mut t_460: u8 = 0u8;
let mut t_461: Big = Big::default();
let mut t_462: Big = Big::default();
let mut t_463: Big = Big::default();
let mut t_464: Big = Big::default();
let mut t_465: Big = Big::default();
let mut t_466: u64 = 0u64;
let mut t_467: Arc<str> = Arc::<str>::from("");
t_458 = __nm_blit(&*(Arc::<str>::from("0")));
t_459 = __nm_bofu(((__nm_sblen(&*(a0.clone()))) as u128));
if (((__nm_blt(t_458.clone(), __nm_blit(&*(Arc::<str>::from("0"))))) | (__nm_ble(t_459.clone(), t_458.clone())))) != 0 {
__nm_fail(&*(Arc::<str>::from("str.byteAt: index out of range")));
} else {
}
t_460 = __nm_sbat(&*(a0.clone()), ((__nm_btos(t_458.clone())) as u64));
t_461 = __nm_blit(&*(Arc::<str>::from("1")));
t_462 = __nm_bofu(((__nm_sblen(&*(a0.clone()))) as u128));
t_463 = __nm_blit(&*(Arc::<str>::from("1")));
t_464 = __nm_bsub(t_462.clone(), t_463.clone());
t_465 = __nm_bofu(((__nm_sblen(&*(a0.clone()))) as u128));
if (((__nm_blt(t_461.clone(), __nm_blit(&*(Arc::<str>::from("0"))))) | (((__nm_blt(t_464.clone(), __nm_blit(&*(Arc::<str>::from("0"))))) | (((__nm_blt(t_465.clone(), t_461.clone())) | (__nm_blt(__nm_bsub(t_465.clone(), t_461.clone()), t_464.clone())))))))) != 0 {
__nm_fail(&*(Arc::<str>::from("str.slice: range out of bounds")));
} else {
}
t_466 = (((__nm_btos(t_461.clone())) as u64)).wrapping_add(((__nm_btos(t_464.clone())) as u64));
if ((((((__nm_sbound(&*(a0.clone()), ((__nm_btos(t_461.clone())) as u64))) == (0u8)) as u8)) | ((((__nm_sbound(&*(a0.clone()), t_466)) == (0u8)) as u8)))) != 0 {
__nm_fail(&*(Arc::<str>::from("str.slice: not on character boundaries")));
} else {
}
t_467 = __nm_sslice(&*(a0.clone()), ((__nm_btos(t_461.clone())) as u64), ((__nm_btos(t_464.clone())) as u64));
return Tstd_ui_Label { f0: t_460, f1: t_467.clone() };
}

pub fn lam_468(mut cp_469: Big, mut a0: u32) -> u32 {
let mut t_470: Big = Big::default();
let mut t_471: Big = Big::default();
let mut t_472: u32 = 0u32;
let mut t_473: u32 = 0u32;
t_470 = __nm_blit(&*(Arc::<str>::from("8")));
if (__nm_beq(t_470.clone(), __nm_blit(&*(Arc::<str>::from("0"))))) != 0 {
__nm_fail(&*(Arc::<str>::from("division by zero")));
} else {
}
t_471 = __nm_bemod(cp_469.clone(), t_470.clone());
if (((__nm_blt(t_471.clone(), __nm_blit(&*(Arc::<str>::from("0"))))) | (__nm_blt(__nm_blit(&*(Arc::<str>::from("4294967295"))), t_471.clone())))) != 0 {
__nm_fail(&*(Arc::<str>::from("u32 out of range")));
} else {
}
t_472 = ((__nm_btos(t_471.clone())) as u32);
t_473 = (t_472).wrapping_mul(32u32);
return (a0).wrapping_add(t_473);
}

pub fn k_ui_demo_pixe_147(mut a0: Big) -> Arc<dyn Fn(u32) -> u32> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: u32| -> u32 { lam_468(__c0.clone(), _a0) }) as Arc<dyn Fn(u32) -> u32>) };
}

pub fn lam_475(mut cp_476: u32, mut cp_477: i32, mut a0: Arc<str>) -> Tstd_ui_Node {
let mut t_478: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_479: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_480: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_481: Tstd_ui_Rect = Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 };
let mut t_482: Tstd_ui_Label = Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") };
let mut t_483: Tstd_ui_Font = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
let mut t_484: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_485: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_486: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_487: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_488: Tstd_ui_Text = Tstd_ui_Text { f0: Arc::<str>::from(""), f1: 0.0f64, f2: Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) }, f3: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 } };
t_478 = k_ui_demo_rc_27(cp_477);
t_479 = (&*(t_478.clone()))((372u32 as i32));
t_480 = (&*(t_479.clone()))((150u32 as i32));
t_481 = (&*(t_480.clone()))((34u32 as i32));
t_482 = k_ui_demo_labe_102(a0.clone());
t_483 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_484 = k_ui_demo_col_33(240u8);
t_485 = (&*(t_484.clone()))(244u8);
t_486 = (&*(t_485.clone()))(250u8);
t_487 = (&*(t_486.clone()))(255u8);
t_488 = Tstd_ui_Text { f0: a0.clone(), f1: f64::from_bits(4624633867356078080u64), f2: t_483.clone(), f3: t_487.clone() };
return Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C4(cp_476, t_481.clone(), t_482.clone(), t_488.clone(), 1u8, 0u8)) };
}

pub fn lam_474(mut cp_489: u32, mut a0: i32) -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node> {
return { let __c0 = cp_489; let __c1 = a0; (Arc::new(move |_a0: Arc<str>| -> Tstd_ui_Node { lam_475(__c0.clone(), __c1.clone(), _a0) }) as Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>) };
}

pub fn k_ui_demo_btn_311(mut a0: u32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>> {
return { let __c0 = a0; (Arc::new(move |_a0: i32| -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node> { lam_474(__c0.clone(), _a0) }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>>) };
}

pub fn k_ui_demo_styl_324() -> Tstd_ui_Style {
let mut t_490: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_491: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_492: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_493: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_494: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_495: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_496: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_497: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_498: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_499: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_500: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_501: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_502: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_503: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_504: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_505: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_506: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_507: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_508: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_509: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_510: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_511: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_512: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_513: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_514: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_515: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_516: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_517: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_518: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_519: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_520: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_521: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_522: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_523: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_524: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_525: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_526: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_527: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_528: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_529: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_530: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_531: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_532: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_533: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_534: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_535: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_536: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_537: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_538: Arc<Vec<Tstd_ui_WidgetVisuals>> = Arc::new(Vec::new());
let mut t_539: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_540: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_541: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_542: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_543: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_544: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_545: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_546: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_547: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_548: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_549: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_550: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_551: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_552: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_553: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_554: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_555: Tstd_ui_WidgetVisuals = Tstd_ui_WidgetVisuals { f0: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f1: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f2: 0.0f64, f3: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f4: 0u8, f5: 0.0f64, f6: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f7: 0.0f64 };
let mut t_556: Arc<Vec<Tstd_ui_WidgetVisuals>> = Arc::new(Vec::new());
let mut t_557: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_558: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_559: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_560: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_561: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_562: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_563: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_564: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_565: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_566: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_567: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_568: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_569: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_570: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_571: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_572: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_573: Tstd_ui_WidgetVisuals = Tstd_ui_WidgetVisuals { f0: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f1: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f2: 0.0f64, f3: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f4: 0u8, f5: 0.0f64, f6: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f7: 0.0f64 };
let mut t_574: Arc<Vec<Tstd_ui_WidgetVisuals>> = Arc::new(Vec::new());
let mut t_575: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_576: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_577: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_578: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_579: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_580: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_581: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_582: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_583: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_584: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_585: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_586: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_587: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_588: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_589: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_590: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_591: Tstd_ui_WidgetVisuals = Tstd_ui_WidgetVisuals { f0: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f1: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f2: 0.0f64, f3: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f4: 0u8, f5: 0.0f64, f6: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f7: 0.0f64 };
let mut t_592: Arc<Vec<Tstd_ui_WidgetVisuals>> = Arc::new(Vec::new());
let mut t_593: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_594: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_595: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_596: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_597: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_598: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_599: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_600: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_601: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_602: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_603: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_604: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_605: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_606: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_607: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_608: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_609: Tstd_ui_WidgetVisuals = Tstd_ui_WidgetVisuals { f0: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f1: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f2: 0.0f64, f3: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f4: 0u8, f5: 0.0f64, f6: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f7: 0.0f64 };
let mut t_610: Arc<Vec<Tstd_ui_WidgetVisuals>> = Arc::new(Vec::new());
let mut t_611: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_612: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_613: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_614: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_615: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_616: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_617: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_618: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_619: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_620: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_621: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_622: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_623: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_624: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_625: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_626: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_627: Tstd_ui_WidgetVisuals = Tstd_ui_WidgetVisuals { f0: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f1: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f2: 0.0f64, f3: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f4: 0u8, f5: 0.0f64, f6: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f7: 0.0f64 };
let mut t_628: Arc<Vec<Tstd_ui_WidgetVisuals>> = Arc::new(Vec::new());
let mut t_629: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_630: Tstd_ui_Font = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
let mut t_631: Tstd_ui_TextStyle = Tstd_ui_TextStyle { f0: Arc::<str>::from(""), f1: 0.0f64, f2: Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) } };
let mut t_632: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_633: Tstd_ui_Font = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
let mut t_634: Tstd_ui_TextStyle = Tstd_ui_TextStyle { f0: Arc::<str>::from(""), f1: 0.0f64, f2: Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) } };
let mut t_635: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_636: Tstd_ui_Font = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
let mut t_637: Tstd_ui_TextStyle = Tstd_ui_TextStyle { f0: Arc::<str>::from(""), f1: 0.0f64, f2: Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) } };
let mut t_638: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_639: Tstd_ui_Font = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
let mut t_640: Tstd_ui_TextStyle = Tstd_ui_TextStyle { f0: Arc::<str>::from(""), f1: 0.0f64, f2: Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) } };
let mut t_641: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_642: Tstd_ui_Font = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
let mut t_643: Tstd_ui_TextStyle = Tstd_ui_TextStyle { f0: Arc::<str>::from(""), f1: 0.0f64, f2: Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) } };
let mut t_644: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_645: Tstd_ui_Font = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
let mut t_646: Tstd_ui_TextStyle = Tstd_ui_TextStyle { f0: Arc::<str>::from(""), f1: 0.0f64, f2: Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) } };
let mut t_647: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
t_490 = k_ui_demo_col_33(26u8);
t_491 = (&*(t_490.clone()))(29u8);
t_492 = (&*(t_491.clone()))(36u8);
t_493 = (&*(t_492.clone()))(255u8);
t_494 = k_ui_demo_col_33(30u8);
t_495 = (&*(t_494.clone()))(34u8);
t_496 = (&*(t_495.clone()))(42u8);
t_497 = (&*(t_496.clone()))(255u8);
t_498 = k_ui_demo_col_33(70u8);
t_499 = (&*(t_498.clone()))(78u8);
t_500 = (&*(t_499.clone()))(92u8);
t_501 = (&*(t_500.clone()))(255u8);
t_502 = k_ui_demo_col_33(32u8);
t_503 = (&*(t_502.clone()))(36u8);
t_504 = (&*(t_503.clone()))(44u8);
t_505 = (&*(t_504.clone()))(255u8);
t_506 = k_ui_demo_col_33(18u8);
t_507 = (&*(t_506.clone()))(20u8);
t_508 = (&*(t_507.clone()))(26u8);
t_509 = (&*(t_508.clone()))(255u8);
t_510 = k_ui_demo_col_33(22u8);
t_511 = (&*(t_510.clone()))(25u8);
t_512 = (&*(t_511.clone()))(32u8);
t_513 = (&*(t_512.clone()))(255u8);
t_514 = k_ui_demo_col_33(255u8);
t_515 = (&*(t_514.clone()))(190u8);
t_516 = (&*(t_515.clone()))(80u8);
t_517 = (&*(t_516.clone()))(255u8);
t_518 = k_ui_demo_col_33(255u8);
t_519 = (&*(t_518.clone()))(100u8);
t_520 = (&*(t_519.clone()))(100u8);
t_521 = (&*(t_520.clone()))(255u8);
t_522 = k_ui_demo_col_33(110u8);
t_523 = (&*(t_522.clone()))(170u8);
t_524 = (&*(t_523.clone()))(255u8);
t_525 = (&*(t_524.clone()))(255u8);
t_526 = k_ui_demo_col_33(140u8);
t_527 = (&*(t_526.clone()))(148u8);
t_528 = (&*(t_527.clone()))(162u8);
t_529 = (&*(t_528.clone()))(255u8);
t_530 = k_ui_demo_col_33(50u8);
t_531 = (&*(t_530.clone()))(100u8);
t_532 = (&*(t_531.clone()))(180u8);
t_533 = (&*(t_532.clone()))(160u8);
t_534 = k_ui_demo_col_33(120u8);
t_535 = (&*(t_534.clone()))(170u8);
t_536 = (&*(t_535.clone()))(255u8);
t_537 = (&*(t_536.clone()))(255u8);
t_538 = Arc::new(Vec::<Tstd_ui_WidgetVisuals>::new());
t_539 = k_ui_demo_col_33(34u8);
t_540 = (&*(t_539.clone()))(38u8);
t_541 = (&*(t_540.clone()))(46u8);
t_542 = (&*(t_541.clone()))(255u8);
t_543 = k_ui_demo_col_33(34u8);
t_544 = (&*(t_543.clone()))(38u8);
t_545 = (&*(t_544.clone()))(46u8);
t_546 = (&*(t_545.clone()))(255u8);
t_547 = k_ui_demo_col_33(60u8);
t_548 = (&*(t_547.clone()))(66u8);
t_549 = (&*(t_548.clone()))(78u8);
t_550 = (&*(t_549.clone()))(255u8);
t_551 = k_ui_demo_col_33(190u8);
t_552 = (&*(t_551.clone()))(196u8);
t_553 = (&*(t_552.clone()))(208u8);
t_554 = (&*(t_553.clone()))(255u8);
t_555 = Tstd_ui_WidgetVisuals { f0: t_542.clone(), f1: t_546.clone(), f2: f64::from_bits(4607182418800017408u64), f3: t_550.clone(), f4: 2u8, f5: f64::from_bits(4607182418800017408u64), f6: t_554.clone(), f7: f64::from_bits(0u64) };
t_556 = { let mut __t = t_538.clone(); let __v = t_555.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_557 = k_ui_demo_col_33(52u8);
t_558 = (&*(t_557.clone()))(58u8);
t_559 = (&*(t_558.clone()))(70u8);
t_560 = (&*(t_559.clone()))(255u8);
t_561 = k_ui_demo_col_33(48u8);
t_562 = (&*(t_561.clone()))(54u8);
t_563 = (&*(t_562.clone()))(66u8);
t_564 = (&*(t_563.clone()))(255u8);
t_565 = k_ui_demo_col_33(70u8);
t_566 = (&*(t_565.clone()))(78u8);
t_567 = (&*(t_566.clone()))(92u8);
t_568 = (&*(t_567.clone()))(255u8);
t_569 = k_ui_demo_col_33(220u8);
t_570 = (&*(t_569.clone()))(224u8);
t_571 = (&*(t_570.clone()))(230u8);
t_572 = (&*(t_571.clone()))(255u8);
t_573 = Tstd_ui_WidgetVisuals { f0: t_560.clone(), f1: t_564.clone(), f2: f64::from_bits(4607182418800017408u64), f3: t_568.clone(), f4: 3u8, f5: f64::from_bits(4607182418800017408u64), f6: t_572.clone(), f7: f64::from_bits(0u64) };
t_574 = { let mut __t = t_556.clone(); let __v = t_573.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_575 = k_ui_demo_col_33(66u8);
t_576 = (&*(t_575.clone()))(76u8);
t_577 = (&*(t_576.clone()))(96u8);
t_578 = (&*(t_577.clone()))(255u8);
t_579 = k_ui_demo_col_33(62u8);
t_580 = (&*(t_579.clone()))(72u8);
t_581 = (&*(t_580.clone()))(92u8);
t_582 = (&*(t_581.clone()))(255u8);
t_583 = k_ui_demo_col_33(110u8);
t_584 = (&*(t_583.clone()))(150u8);
t_585 = (&*(t_584.clone()))(220u8);
t_586 = (&*(t_585.clone()))(255u8);
t_587 = k_ui_demo_col_33(255u8);
t_588 = (&*(t_587.clone()))(255u8);
t_589 = (&*(t_588.clone()))(255u8);
t_590 = (&*(t_589.clone()))(255u8);
t_591 = Tstd_ui_WidgetVisuals { f0: t_578.clone(), f1: t_582.clone(), f2: f64::from_bits(4607182418800017408u64), f3: t_586.clone(), f4: 3u8, f5: f64::from_bits(4609434218613702656u64), f6: t_590.clone(), f7: f64::from_bits(4607182418800017408u64) };
t_592 = { let mut __t = t_574.clone(); let __v = t_591.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_593 = k_ui_demo_col_33(40u8);
t_594 = (&*(t_593.clone()))(84u8);
t_595 = (&*(t_594.clone()))(150u8);
t_596 = (&*(t_595.clone()))(255u8);
t_597 = k_ui_demo_col_33(40u8);
t_598 = (&*(t_597.clone()))(84u8);
t_599 = (&*(t_598.clone()))(150u8);
t_600 = (&*(t_599.clone()))(255u8);
t_601 = k_ui_demo_col_33(140u8);
t_602 = (&*(t_601.clone()))(180u8);
t_603 = (&*(t_602.clone()))(255u8);
t_604 = (&*(t_603.clone()))(255u8);
t_605 = k_ui_demo_col_33(255u8);
t_606 = (&*(t_605.clone()))(255u8);
t_607 = (&*(t_606.clone()))(255u8);
t_608 = (&*(t_607.clone()))(255u8);
t_609 = Tstd_ui_WidgetVisuals { f0: t_596.clone(), f1: t_600.clone(), f2: f64::from_bits(4607182418800017408u64), f3: t_604.clone(), f4: 3u8, f5: f64::from_bits(4611686018427387904u64), f6: t_608.clone(), f7: f64::from_bits(4607182418800017408u64) };
t_610 = { let mut __t = t_592.clone(); let __v = t_609.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_611 = k_ui_demo_col_33(48u8);
t_612 = (&*(t_611.clone()))(56u8);
t_613 = (&*(t_612.clone()))(70u8);
t_614 = (&*(t_613.clone()))(255u8);
t_615 = k_ui_demo_col_33(48u8);
t_616 = (&*(t_615.clone()))(56u8);
t_617 = (&*(t_616.clone()))(70u8);
t_618 = (&*(t_617.clone()))(255u8);
t_619 = k_ui_demo_col_33(90u8);
t_620 = (&*(t_619.clone()))(110u8);
t_621 = (&*(t_620.clone()))(150u8);
t_622 = (&*(t_621.clone()))(255u8);
t_623 = k_ui_demo_col_33(220u8);
t_624 = (&*(t_623.clone()))(224u8);
t_625 = (&*(t_624.clone()))(230u8);
t_626 = (&*(t_625.clone()))(255u8);
t_627 = Tstd_ui_WidgetVisuals { f0: t_614.clone(), f1: t_618.clone(), f2: f64::from_bits(4607182418800017408u64), f3: t_622.clone(), f4: 3u8, f5: f64::from_bits(4607182418800017408u64), f6: t_626.clone(), f7: f64::from_bits(0u64) };
t_628 = { let mut __t = t_610.clone(); let __v = t_627.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_629 = Arc::new(Vec::<Tstd_ui_TextStyle>::new());
t_630 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_631 = Tstd_ui_TextStyle { f0: Arc::<str>::from("Small"), f1: f64::from_bits(4622382067542392832u64), f2: t_630.clone() };
t_632 = { let mut __t = t_629.clone(); let __v = t_631.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_633 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_634 = Tstd_ui_TextStyle { f0: Arc::<str>::from("Body"), f1: f64::from_bits(4624633867356078080u64), f2: t_633.clone() };
t_635 = { let mut __t = t_632.clone(); let __v = t_634.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_636 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C1) };
t_637 = Tstd_ui_TextStyle { f0: Arc::<str>::from("Monospace"), f1: f64::from_bits(4624070917402656768u64), f2: t_636.clone() };
t_638 = { let mut __t = t_635.clone(); let __v = t_637.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_639 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_640 = Tstd_ui_TextStyle { f0: Arc::<str>::from("Button"), f1: f64::from_bits(4624633867356078080u64), f2: t_639.clone() };
t_641 = { let mut __t = t_638.clone(); let __v = t_640.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_642 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_643 = Tstd_ui_TextStyle { f0: Arc::<str>::from("Heading"), f1: f64::from_bits(4627448617123184640u64), f2: t_642.clone() };
t_644 = { let mut __t = t_641.clone(); let __v = t_643.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_645 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_646 = Tstd_ui_TextStyle { f0: Arc::<str>::from("Caption"), f1: f64::from_bits(4622945017495814144u64), f2: t_645.clone() };
t_647 = { let mut __t = t_644.clone(); let __v = t_646.clone(); Arc::make_mut(&mut __t).push(__v); __t };
return Tstd_ui_Style { f0: 1u8, f1: t_493.clone(), f2: t_497.clone(), f3: f64::from_bits(4607182418800017408u64), f4: t_501.clone(), f5: t_505.clone(), f6: t_509.clone(), f7: t_513.clone(), f8: t_517.clone(), f9: t_521.clone(), f10: t_525.clone(), f11: t_529.clone(), f12: t_533.clone(), f13: f64::from_bits(4607182418800017408u64), f14: t_537.clone(), f15: t_628.clone(), f16: f64::from_bits(4620693217682128896u64), f17: f64::from_bits(4618441417868443648u64), f18: f64::from_bits(4621819117588971520u64), f19: f64::from_bits(4617315517961601024u64), f20: f64::from_bits(4618441417868443648u64), f21: f64::from_bits(4621819117588971520u64), f22: f64::from_bits(4630826316843712512u64), f23: f64::from_bits(4627448617123184640u64), f24: f64::from_bits(4624070917402656768u64), f25: f64::from_bits(4616189618054758400u64), f26: f64::from_bits(4621819117588971520u64), f27: t_647.clone(), f28: f64::from_bits(4591870180066957722u64) };
}

pub fn k_ui_demo_out__355(mut a0: Tui_demo_State) -> Tui_demo_Out {
let mut t_648: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
t_648 = Arc::new(Vec::<Tstd_app_Command>::new());
return Tui_demo_Out { f0: a0.clone(), f1: t_648.clone() };
}


/// The application's state: the type of its `init` export.
pub type NmState = Tui_demo_State;
