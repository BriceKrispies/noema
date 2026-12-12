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
let mut t_312: Tstd_ui_Style = Tstd_ui_Style { f0: 0u8, f1: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f2: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f3: 0.0f64, f4: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f5: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f6: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f7: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f8: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f9: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f10: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f11: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f12: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f13: 0.0f64, f14: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f15: Arc::new(Vec::new()), f16: 0.0f64, f17: 0.0f64, f18: 0.0f64, f19: 0.0f64, f20: 0.0f64, f21: 0.0f64, f22: 0.0f64, f23: 0.0f64, f24: 0.0f64, f25: 0.0f64, f26: 0.0f64, f27: Arc::new(Vec::new()), f28: 0.0f64 };
let mut t_313: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_314: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_315: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_316: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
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
t_312 = k_ui_demo_styl_311();
t_313 = k_ui_demo_col_33(26u8);
t_314 = (&*(t_313.clone()))(29u8);
t_315 = (&*(t_314.clone()))(36u8);
t_316 = (&*(t_315.clone()))(255u8);
return Tstd_ui_Frame { f0: t_312.clone(), f1: t_316.clone(), f2: x_310.clone(), f3: Arc::<str>::from("Noema UI demo") };
}

pub fn lam_18(mut cp_317: Tui_demo_State, mut a0: i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Frame> {
return { let __c0 = cp_317.clone(); let __c1 = a0; (Arc::new(move |_a0: i32| -> Tstd_ui_Frame { lam_19(__c0.clone(), __c1.clone(), _a0) }) as Arc<dyn Fn(i32) -> Tstd_ui_Frame>) };
}

pub fn k_ui_demo_view_4(mut a0: Tui_demo_State) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Frame>> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Frame> { lam_18(__c0.clone(), _a0) }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Frame>>) };
}

pub fn lam_319(mut cp_320: Tui_demo_State, mut a0: Tstd_app_Event) -> Tui_demo_Out {
let mut v_321: Big = Big::default();
let mut v_322: i64 = 0i64;
let mut v_323: Arc<str> = Arc::<str>::from("");
let mut v_324: Big = Big::default();
let mut v_325: Big = Big::default();
let mut v_326: u32 = 0u32;
let mut t_328: Big = Big::default();
let mut t_329: Big = Big::default();
let mut t_330: Tui_demo_State = Tui_demo_State { f0: Big::default(), f1: 0i64, f2: Arc::<str>::from(""), f3: Big::default(), f4: Big::default() };
let mut v_331: u32 = 0u32;
let mut v_332: i64 = 0i64;
let mut t_333: Tui_demo_State = Tui_demo_State { f0: Big::default(), f1: 0i64, f2: Arc::<str>::from(""), f3: Big::default(), f4: Big::default() };
let mut v_334: u32 = 0u32;
let mut v_335: Arc<str> = Arc::<str>::from("");
let mut t_336: Tui_demo_State = Tui_demo_State { f0: Big::default(), f1: 0i64, f2: Arc::<str>::from(""), f3: Big::default(), f4: Big::default() };
let mut v_337: u32 = 0u32;
let mut t_338: Big = Big::default();
let mut t_339: Big = Big::default();
let mut x_340: Tui_demo_State = Tui_demo_State { f0: Big::default(), f1: 0i64, f2: Arc::<str>::from(""), f3: Big::default(), f4: Big::default() };
let mut t_341: u8 = 0u8;
let mut t_342: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut t_343: Tstd_app_Command = Tstd_app_Command { v: Arc::new(__nm_Tstd_app_Command::C0(Arc::<str>::from(""))) };
let mut t_344: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut t_345: u8 = 0u8;
let mut t_346: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut t_347: Tstd_app_Command = Tstd_app_Command { v: Arc::new(__nm_Tstd_app_Command::C0(Arc::<str>::from(""))) };
let mut t_348: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut r_349: Tui_demo_Out = Tui_demo_Out { f0: Tui_demo_State { f0: Big::default(), f1: 0i64, f2: Arc::<str>::from(""), f3: Big::default(), f4: Big::default() }, f1: Arc::new(Vec::new()) };
let mut r_350: Tui_demo_Out = Tui_demo_Out { f0: Tui_demo_State { f0: Big::default(), f1: 0i64, f2: Arc::<str>::from(""), f3: Big::default(), f4: Big::default() }, f1: Arc::new(Vec::new()) };
let mut v_351: u32 = 0u32;
let mut v_352: u32 = 0u32;
let mut v_353: u32 = 0u32;
let mut v_354: u8 = 0u8;
let mut t_355: Big = Big::default();
let mut t_356: Big = Big::default();
let mut t_357: Tui_demo_State = Tui_demo_State { f0: Big::default(), f1: 0i64, f2: Arc::<str>::from(""), f3: Big::default(), f4: Big::default() };
let mut t_358: Tui_demo_State = Tui_demo_State { f0: Big::default(), f1: 0i64, f2: Arc::<str>::from(""), f3: Big::default(), f4: Big::default() };
let mut r_359: Tui_demo_Out = Tui_demo_Out { f0: Tui_demo_State { f0: Big::default(), f1: 0i64, f2: Arc::<str>::from(""), f3: Big::default(), f4: Big::default() }, f1: Arc::new(Vec::new()) };
let mut t_360: Tui_demo_State = Tui_demo_State { f0: Big::default(), f1: 0i64, f2: Arc::<str>::from(""), f3: Big::default(), f4: Big::default() };
let mut v_361: u64 = 0u64;
let mut t_362: Tui_demo_State = Tui_demo_State { f0: Big::default(), f1: 0i64, f2: Arc::<str>::from(""), f3: Big::default(), f4: Big::default() };
let mut r_363: Tui_demo_Out = Tui_demo_Out { f0: Tui_demo_State { f0: Big::default(), f1: 0i64, f2: Arc::<str>::from(""), f3: Big::default(), f4: Big::default() }, f1: Arc::new(Vec::new()) };
v_321 = cp_320.f0.clone();
v_322 = cp_320.f1.clone();
v_323 = cp_320.f2.clone();
v_324 = cp_320.f3.clone();
v_325 = cp_320.f4.clone();
{ let __nm_s = a0.clone();
match &*__nm_s.v {
__nm_Tstd_app_Event::C0(__f0) => {
v_326 = __f0.clone();
t_328 = __nm_blit(&*(Arc::<str>::from("1")));
t_329 = __nm_badd(v_321.clone(), t_328.clone());
t_330 = Tui_demo_State { f0: t_329.clone(), f1: v_322, f2: v_323.clone(), f3: v_324.clone(), f4: v_325.clone() };
r_363 = k_ui_demo_out__327(t_330.clone());
}
__nm_Tstd_app_Event::C1(__f0, __f1) => {
v_331 = __f0.clone();
v_332 = __f1.clone();
t_333 = Tui_demo_State { f0: v_321.clone(), f1: v_332, f2: v_323.clone(), f3: v_324.clone(), f4: v_325.clone() };
r_363 = k_ui_demo_out__327(t_333.clone());
}
__nm_Tstd_app_Event::C2(__f0, __f1) => {
v_334 = __f0.clone();
v_335 = __f1.clone();
t_336 = Tui_demo_State { f0: v_321.clone(), f1: v_322, f2: v_335.clone(), f3: v_324.clone(), f4: v_325.clone() };
r_363 = k_ui_demo_out__327(t_336.clone());
}
__nm_Tstd_app_Event::C3(__f0) => {
v_337 = __f0.clone();
t_338 = __nm_blit(&*(Arc::<str>::from("1")));
t_339 = __nm_badd(v_324.clone(), t_338.clone());
x_340 = Tui_demo_State { f0: v_321.clone(), f1: v_322, f2: v_323.clone(), f3: t_339.clone(), f4: v_325.clone() };
t_341 = (((v_337) == (13u32)) as u8);
if (t_341) != 0 {
t_342 = Arc::new(Vec::<Tstd_app_Command>::new());
t_343 = Tstd_app_Command { v: Arc::new(__nm_Tstd_app_Command::C7) };
t_344 = { let mut __t = t_342.clone(); let __v = t_343.clone(); Arc::make_mut(&mut __t).push(__v); __t };
r_350 = Tui_demo_Out { f0: x_340.clone(), f1: t_344.clone() };
} else {
t_345 = (((v_337) == (10u32)) as u8);
if (t_345) != 0 {
t_346 = Arc::new(Vec::<Tstd_app_Command>::new());
t_347 = Tstd_app_Command { v: Arc::new(__nm_Tstd_app_Command::C2(Arc::<str>::from("menu: count"))) };
t_348 = { let mut __t = t_346.clone(); let __v = t_347.clone(); Arc::make_mut(&mut __t).push(__v); __t };
r_349 = Tui_demo_Out { f0: x_340.clone(), f1: t_348.clone() };
} else {
r_349 = k_ui_demo_out__327(x_340.clone());
}
r_350 = r_349.clone();
}
r_363 = r_350.clone();
}
__nm_Tstd_app_Event::C4(__f0, __f1, __f2, __f3) => {
v_351 = __f0.clone();
v_352 = __f1.clone();
v_353 = __f2.clone();
v_354 = __f3.clone();
if (v_354) != 0 {
t_355 = __nm_blit(&*(Arc::<str>::from("1")));
t_356 = __nm_badd(v_325.clone(), t_355.clone());
t_357 = Tui_demo_State { f0: v_321.clone(), f1: v_322, f2: v_323.clone(), f3: v_324.clone(), f4: t_356.clone() };
r_359 = k_ui_demo_out__327(t_357.clone());
} else {
t_358 = Tui_demo_State { f0: v_321.clone(), f1: v_322, f2: v_323.clone(), f3: v_324.clone(), f4: v_325.clone() };
r_359 = k_ui_demo_out__327(t_358.clone());
}
r_363 = r_359.clone();
}
__nm_Tstd_app_Event::C5 => {
t_360 = Tui_demo_State { f0: v_321.clone(), f1: v_322, f2: v_323.clone(), f3: v_324.clone(), f4: v_325.clone() };
r_363 = k_ui_demo_out__327(t_360.clone());
}
__nm_Tstd_app_Event::C6(__f0) => {
v_361 = __f0.clone();
t_362 = Tui_demo_State { f0: v_321.clone(), f1: v_322, f2: v_323.clone(), f3: v_324.clone(), f4: v_325.clone() };
r_363 = k_ui_demo_out__327(t_362.clone());
}
_ => {
__nm_trap();
}
}
}
return r_363.clone();
}

pub fn lam_318(mut cp_364: Tui_demo_State, mut a0: u64) -> Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out> {
return { let __c0 = cp_364.clone(); (Arc::new(move |_a0: Tstd_app_Event| -> Tui_demo_Out { lam_319(__c0.clone(), _a0) }) as Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out>) };
}

pub fn k_ui_demo_step_12(mut a0: Tui_demo_State) -> Arc<dyn Fn(u64) -> Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out>> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: u64| -> Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out> { lam_318(__c0.clone(), _a0) }) as Arc<dyn Fn(u64) -> Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out>>) };
}

pub fn lam_367(mut cp_368: i32, mut cp_369: i32, mut cp_370: i32, mut a0: i32) -> Tstd_ui_Rect {
return Tstd_ui_Rect { f0: cp_368, f1: cp_369, f2: cp_370, f3: a0 };
}

pub fn lam_366(mut cp_371: i32, mut cp_372: i32, mut a0: i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> {
return { let __c0 = cp_371; let __c1 = cp_372; let __c2 = a0; (Arc::new(move |_a0: i32| -> Tstd_ui_Rect { lam_367(__c0.clone(), __c1.clone(), __c2.clone(), _a0) }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>) };
}

pub fn lam_365(mut cp_373: i32, mut a0: i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> {
return { let __c0 = cp_373; let __c1 = a0; (Arc::new(move |_a0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { lam_366(__c0.clone(), __c1.clone(), _a0) }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>) };
}

pub fn k_ui_demo_rc_27(mut a0: i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> {
return { let __c0 = a0; (Arc::new(move |_a0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { lam_365(__c0.clone(), _a0) }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>) };
}

pub fn lam_376(mut cp_377: u8, mut cp_378: u8, mut cp_379: u8, mut a0: u8) -> Tstd_ui_Color {
return Tstd_ui_Color { f0: cp_377, f1: cp_378, f2: cp_379, f3: a0 };
}

pub fn lam_375(mut cp_380: u8, mut cp_381: u8, mut a0: u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color> {
return { let __c0 = cp_380; let __c1 = cp_381; let __c2 = a0; (Arc::new(move |_a0: u8| -> Tstd_ui_Color { lam_376(__c0.clone(), __c1.clone(), __c2.clone(), _a0) }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>) };
}

pub fn lam_374(mut cp_382: u8, mut a0: u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> {
return { let __c0 = cp_382; let __c1 = a0; (Arc::new(move |_a0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { lam_375(__c0.clone(), __c1.clone(), _a0) }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>) };
}

pub fn k_ui_demo_col_33(mut a0: u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> {
return { let __c0 = a0; (Arc::new(move |_a0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { lam_374(__c0.clone(), _a0) }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>) };
}

pub fn k_ui_demo_menu_44() -> Arc<Vec<Tstd_ui_Menu>> {
let mut t_383: Arc<Vec<Tstd_ui_Menu>> = Arc::new(Vec::new());
let mut t_384: Tstd_ui_Label = Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") };
let mut t_385: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_386: Tstd_ui_Label = Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") };
let mut t_387: Tstd_ui_MenuItem = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(0u32, Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") }, Arc::<str>::from(""), 0u8, 0u8)) };
let mut t_388: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_389: Tstd_ui_Label = Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") };
let mut t_390: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_391: Tstd_ui_Label = Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") };
let mut t_392: Tstd_ui_MenuItem = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(0u32, Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") }, Arc::<str>::from(""), 0u8, 0u8)) };
let mut t_393: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_394: Tstd_ui_Label = Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") };
let mut t_395: Tstd_ui_MenuItem = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(0u32, Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") }, Arc::<str>::from(""), 0u8, 0u8)) };
let mut t_396: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_397: Tstd_ui_MenuItem = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(0u32, Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") }, Arc::<str>::from(""), 0u8, 0u8)) };
let mut t_398: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_399: Tstd_ui_MenuItem = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(0u32, Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") }, Arc::<str>::from(""), 0u8, 0u8)) };
let mut t_400: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_401: Tstd_ui_Label = Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") };
let mut t_402: Tstd_ui_MenuItem = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(0u32, Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") }, Arc::<str>::from(""), 0u8, 0u8)) };
let mut t_403: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_404: Tstd_ui_Menu = Tstd_ui_Menu { f0: Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") }, f1: Arc::new(Vec::new()) };
let mut t_405: Arc<Vec<Tstd_ui_Menu>> = Arc::new(Vec::new());
let mut t_406: Tstd_ui_Label = Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") };
let mut t_407: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_408: Tstd_ui_Label = Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") };
let mut t_409: Tstd_ui_MenuItem = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(0u32, Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") }, Arc::<str>::from(""), 0u8, 0u8)) };
let mut t_410: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_411: Tstd_ui_Label = Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") };
let mut t_412: Tstd_ui_MenuItem = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(0u32, Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") }, Arc::<str>::from(""), 0u8, 0u8)) };
let mut t_413: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_414: Tstd_ui_Menu = Tstd_ui_Menu { f0: Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") }, f1: Arc::new(Vec::new()) };
t_383 = Arc::new(Vec::<Tstd_ui_Menu>::new());
t_384 = k_ui_demo_labe_102(Arc::<str>::from("File"));
t_385 = Arc::new(Vec::<Tstd_ui_MenuItem>::new());
t_386 = k_ui_demo_labe_102(Arc::<str>::from("Count"));
t_387 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(10u32, t_386.clone(), Arc::<str>::from("Ctrl+K"), 1u8, 0u8)) };
t_388 = { let mut __t = t_385.clone(); let __v = t_387.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_389 = k_ui_demo_labe_102(Arc::<str>::from("Recent"));
t_390 = Arc::new(Vec::<Tstd_ui_MenuItem>::new());
t_391 = k_ui_demo_labe_102(Arc::<str>::from("First"));
t_392 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(11u32, t_391.clone(), Arc::<str>::from(""), 1u8, 1u8)) };
t_393 = { let mut __t = t_390.clone(); let __v = t_392.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_394 = k_ui_demo_labe_102(Arc::<str>::from("Second (disabled)"));
t_395 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(12u32, t_394.clone(), Arc::<str>::from(""), 0u8, 0u8)) };
t_396 = { let mut __t = t_393.clone(); let __v = t_395.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_397 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C2(t_389.clone(), t_396.clone())) };
t_398 = { let mut __t = t_388.clone(); let __v = t_397.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_399 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C1) };
t_400 = { let mut __t = t_398.clone(); let __v = t_399.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_401 = k_ui_demo_labe_102(Arc::<str>::from("Quit"));
t_402 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(13u32, t_401.clone(), Arc::<str>::from("Ctrl+Q"), 1u8, 0u8)) };
t_403 = { let mut __t = t_400.clone(); let __v = t_402.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_404 = Tstd_ui_Menu { f0: t_384.clone(), f1: t_403.clone() };
t_405 = { let mut __t = t_383.clone(); let __v = t_404.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_406 = k_ui_demo_labe_102(Arc::<str>::from("View"));
t_407 = Arc::new(Vec::<Tstd_ui_MenuItem>::new());
t_408 = k_ui_demo_labe_102(Arc::<str>::from("Zoom in"));
t_409 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(20u32, t_408.clone(), Arc::<str>::from("Ctrl++"), 1u8, 0u8)) };
t_410 = { let mut __t = t_407.clone(); let __v = t_409.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_411 = k_ui_demo_labe_102(Arc::<str>::from("Zoom out"));
t_412 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(21u32, t_411.clone(), Arc::<str>::from("Ctrl+-"), 1u8, 0u8)) };
t_413 = { let mut __t = t_410.clone(); let __v = t_412.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_414 = Tstd_ui_Menu { f0: t_406.clone(), f1: t_413.clone() };
return { let mut __t = t_405.clone(); let __v = t_414.clone(); Arc::make_mut(&mut __t).push(__v); __t };
}

pub fn lam_415(mut cp_416: Arc<str>, mut a0: Arc<str>) -> Arc<str> {
return __nm_cat(&*(cp_416.clone()), &*(a0.clone()));
}

pub fn k_ui_demo_cat_66(mut a0: Arc<str>) -> Arc<dyn Fn(Arc<str>) -> Arc<str>> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: Arc<str>| -> Arc<str> { lam_415(__c0.clone(), _a0) }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>) };
}

pub fn k_ui_demo_num__68(mut a0: Big) -> Arc<str> {
return __nm_bdec(a0.clone());
}

pub fn k_ui_demo_labe_102(mut a0: Arc<str>) -> Tstd_ui_Label {
let mut t_417: Big = Big::default();
let mut t_418: Big = Big::default();
let mut t_419: u8 = 0u8;
let mut t_420: Big = Big::default();
let mut t_421: Big = Big::default();
let mut t_422: Big = Big::default();
let mut t_423: Big = Big::default();
let mut t_424: Big = Big::default();
let mut t_425: u64 = 0u64;
let mut t_426: Arc<str> = Arc::<str>::from("");
t_417 = __nm_blit(&*(Arc::<str>::from("0")));
t_418 = __nm_bofu(((__nm_sblen(&*(a0.clone()))) as u128));
if (((__nm_blt(t_417.clone(), __nm_blit(&*(Arc::<str>::from("0"))))) | (__nm_ble(t_418.clone(), t_417.clone())))) != 0 {
__nm_fail(&*(Arc::<str>::from("str.byteAt: index out of range")));
} else {
}
t_419 = __nm_sbat(&*(a0.clone()), ((__nm_btos(t_417.clone())) as u64));
t_420 = __nm_blit(&*(Arc::<str>::from("1")));
t_421 = __nm_bofu(((__nm_sblen(&*(a0.clone()))) as u128));
t_422 = __nm_blit(&*(Arc::<str>::from("1")));
t_423 = __nm_bsub(t_421.clone(), t_422.clone());
t_424 = __nm_bofu(((__nm_sblen(&*(a0.clone()))) as u128));
if (((__nm_blt(t_420.clone(), __nm_blit(&*(Arc::<str>::from("0"))))) | (((__nm_blt(t_423.clone(), __nm_blit(&*(Arc::<str>::from("0"))))) | (((__nm_blt(t_424.clone(), t_420.clone())) | (__nm_blt(__nm_bsub(t_424.clone(), t_420.clone()), t_423.clone())))))))) != 0 {
__nm_fail(&*(Arc::<str>::from("str.slice: range out of bounds")));
} else {
}
t_425 = (((__nm_btos(t_420.clone())) as u64)).wrapping_add(((__nm_btos(t_423.clone())) as u64));
if ((((((__nm_sbound(&*(a0.clone()), ((__nm_btos(t_420.clone())) as u64))) == (0u8)) as u8)) | ((((__nm_sbound(&*(a0.clone()), t_425)) == (0u8)) as u8)))) != 0 {
__nm_fail(&*(Arc::<str>::from("str.slice: not on character boundaries")));
} else {
}
t_426 = __nm_sslice(&*(a0.clone()), ((__nm_btos(t_420.clone())) as u64), ((__nm_btos(t_423.clone())) as u64));
return Tstd_ui_Label { f0: t_419, f1: t_426.clone() };
}

pub fn lam_427(mut cp_428: Big, mut a0: u32) -> u32 {
let mut t_429: Big = Big::default();
let mut t_430: Big = Big::default();
let mut t_431: u32 = 0u32;
let mut t_432: u32 = 0u32;
t_429 = __nm_blit(&*(Arc::<str>::from("8")));
if (__nm_beq(t_429.clone(), __nm_blit(&*(Arc::<str>::from("0"))))) != 0 {
__nm_fail(&*(Arc::<str>::from("division by zero")));
} else {
}
t_430 = __nm_bemod(cp_428.clone(), t_429.clone());
if (((__nm_blt(t_430.clone(), __nm_blit(&*(Arc::<str>::from("0"))))) | (__nm_blt(__nm_blit(&*(Arc::<str>::from("4294967295"))), t_430.clone())))) != 0 {
__nm_fail(&*(Arc::<str>::from("u32 out of range")));
} else {
}
t_431 = ((__nm_btos(t_430.clone())) as u32);
t_432 = (t_431).wrapping_mul(32u32);
return (a0).wrapping_add(t_432);
}

pub fn k_ui_demo_pixe_147(mut a0: Big) -> Arc<dyn Fn(u32) -> u32> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: u32| -> u32 { lam_427(__c0.clone(), _a0) }) as Arc<dyn Fn(u32) -> u32>) };
}

pub fn k_ui_demo_styl_311() -> Tstd_ui_Style {
let mut t_433: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_434: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_435: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_436: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_437: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_438: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_439: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_440: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_441: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_442: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_443: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_444: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_445: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_446: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_447: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_448: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_449: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_450: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_451: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_452: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_453: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_454: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_455: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_456: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_457: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_458: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_459: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_460: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_461: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_462: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_463: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_464: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_465: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_466: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_467: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_468: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_469: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_470: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_471: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_472: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_473: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_474: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_475: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_476: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_477: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_478: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_479: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_480: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_481: Arc<Vec<Tstd_ui_WidgetVisuals>> = Arc::new(Vec::new());
let mut t_482: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_483: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_484: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_485: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_486: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_487: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_488: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_489: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_490: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_491: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_492: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_493: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_494: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_495: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_496: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_497: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_498: Tstd_ui_WidgetVisuals = Tstd_ui_WidgetVisuals { f0: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f1: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f2: 0.0f64, f3: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f4: 0u8, f5: 0.0f64, f6: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f7: 0.0f64 };
let mut t_499: Arc<Vec<Tstd_ui_WidgetVisuals>> = Arc::new(Vec::new());
let mut t_500: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_501: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_502: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_503: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_504: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_505: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_506: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_507: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_508: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_509: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_510: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_511: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_512: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_513: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_514: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_515: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_516: Tstd_ui_WidgetVisuals = Tstd_ui_WidgetVisuals { f0: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f1: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f2: 0.0f64, f3: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f4: 0u8, f5: 0.0f64, f6: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f7: 0.0f64 };
let mut t_517: Arc<Vec<Tstd_ui_WidgetVisuals>> = Arc::new(Vec::new());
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
let mut t_534: Tstd_ui_WidgetVisuals = Tstd_ui_WidgetVisuals { f0: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f1: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f2: 0.0f64, f3: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f4: 0u8, f5: 0.0f64, f6: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f7: 0.0f64 };
let mut t_535: Arc<Vec<Tstd_ui_WidgetVisuals>> = Arc::new(Vec::new());
let mut t_536: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_537: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_538: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_539: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_540: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_541: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_542: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_543: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_544: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_545: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_546: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_547: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_548: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_549: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_550: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_551: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_552: Tstd_ui_WidgetVisuals = Tstd_ui_WidgetVisuals { f0: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f1: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f2: 0.0f64, f3: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f4: 0u8, f5: 0.0f64, f6: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f7: 0.0f64 };
let mut t_553: Arc<Vec<Tstd_ui_WidgetVisuals>> = Arc::new(Vec::new());
let mut t_554: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_555: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_556: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_557: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_558: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_559: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_560: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_561: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_562: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_563: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_564: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_565: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_566: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_567: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_568: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_569: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_570: Tstd_ui_WidgetVisuals = Tstd_ui_WidgetVisuals { f0: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f1: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f2: 0.0f64, f3: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f4: 0u8, f5: 0.0f64, f6: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f7: 0.0f64 };
let mut t_571: Arc<Vec<Tstd_ui_WidgetVisuals>> = Arc::new(Vec::new());
let mut t_572: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_573: Tstd_ui_Font = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
let mut t_574: Tstd_ui_TextStyle = Tstd_ui_TextStyle { f0: Arc::<str>::from(""), f1: 0.0f64, f2: Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) } };
let mut t_575: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_576: Tstd_ui_Font = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
let mut t_577: Tstd_ui_TextStyle = Tstd_ui_TextStyle { f0: Arc::<str>::from(""), f1: 0.0f64, f2: Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) } };
let mut t_578: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_579: Tstd_ui_Font = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
let mut t_580: Tstd_ui_TextStyle = Tstd_ui_TextStyle { f0: Arc::<str>::from(""), f1: 0.0f64, f2: Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) } };
let mut t_581: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_582: Tstd_ui_Font = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
let mut t_583: Tstd_ui_TextStyle = Tstd_ui_TextStyle { f0: Arc::<str>::from(""), f1: 0.0f64, f2: Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) } };
let mut t_584: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_585: Tstd_ui_Font = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
let mut t_586: Tstd_ui_TextStyle = Tstd_ui_TextStyle { f0: Arc::<str>::from(""), f1: 0.0f64, f2: Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) } };
let mut t_587: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_588: Tstd_ui_Font = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
let mut t_589: Tstd_ui_TextStyle = Tstd_ui_TextStyle { f0: Arc::<str>::from(""), f1: 0.0f64, f2: Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) } };
let mut t_590: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
t_433 = k_ui_demo_col_33(26u8);
t_434 = (&*(t_433.clone()))(29u8);
t_435 = (&*(t_434.clone()))(36u8);
t_436 = (&*(t_435.clone()))(255u8);
t_437 = k_ui_demo_col_33(30u8);
t_438 = (&*(t_437.clone()))(34u8);
t_439 = (&*(t_438.clone()))(42u8);
t_440 = (&*(t_439.clone()))(255u8);
t_441 = k_ui_demo_col_33(70u8);
t_442 = (&*(t_441.clone()))(78u8);
t_443 = (&*(t_442.clone()))(92u8);
t_444 = (&*(t_443.clone()))(255u8);
t_445 = k_ui_demo_col_33(32u8);
t_446 = (&*(t_445.clone()))(36u8);
t_447 = (&*(t_446.clone()))(44u8);
t_448 = (&*(t_447.clone()))(255u8);
t_449 = k_ui_demo_col_33(18u8);
t_450 = (&*(t_449.clone()))(20u8);
t_451 = (&*(t_450.clone()))(26u8);
t_452 = (&*(t_451.clone()))(255u8);
t_453 = k_ui_demo_col_33(22u8);
t_454 = (&*(t_453.clone()))(25u8);
t_455 = (&*(t_454.clone()))(32u8);
t_456 = (&*(t_455.clone()))(255u8);
t_457 = k_ui_demo_col_33(255u8);
t_458 = (&*(t_457.clone()))(190u8);
t_459 = (&*(t_458.clone()))(80u8);
t_460 = (&*(t_459.clone()))(255u8);
t_461 = k_ui_demo_col_33(255u8);
t_462 = (&*(t_461.clone()))(100u8);
t_463 = (&*(t_462.clone()))(100u8);
t_464 = (&*(t_463.clone()))(255u8);
t_465 = k_ui_demo_col_33(110u8);
t_466 = (&*(t_465.clone()))(170u8);
t_467 = (&*(t_466.clone()))(255u8);
t_468 = (&*(t_467.clone()))(255u8);
t_469 = k_ui_demo_col_33(140u8);
t_470 = (&*(t_469.clone()))(148u8);
t_471 = (&*(t_470.clone()))(162u8);
t_472 = (&*(t_471.clone()))(255u8);
t_473 = k_ui_demo_col_33(50u8);
t_474 = (&*(t_473.clone()))(100u8);
t_475 = (&*(t_474.clone()))(180u8);
t_476 = (&*(t_475.clone()))(160u8);
t_477 = k_ui_demo_col_33(120u8);
t_478 = (&*(t_477.clone()))(170u8);
t_479 = (&*(t_478.clone()))(255u8);
t_480 = (&*(t_479.clone()))(255u8);
t_481 = Arc::new(Vec::<Tstd_ui_WidgetVisuals>::new());
t_482 = k_ui_demo_col_33(34u8);
t_483 = (&*(t_482.clone()))(38u8);
t_484 = (&*(t_483.clone()))(46u8);
t_485 = (&*(t_484.clone()))(255u8);
t_486 = k_ui_demo_col_33(34u8);
t_487 = (&*(t_486.clone()))(38u8);
t_488 = (&*(t_487.clone()))(46u8);
t_489 = (&*(t_488.clone()))(255u8);
t_490 = k_ui_demo_col_33(60u8);
t_491 = (&*(t_490.clone()))(66u8);
t_492 = (&*(t_491.clone()))(78u8);
t_493 = (&*(t_492.clone()))(255u8);
t_494 = k_ui_demo_col_33(190u8);
t_495 = (&*(t_494.clone()))(196u8);
t_496 = (&*(t_495.clone()))(208u8);
t_497 = (&*(t_496.clone()))(255u8);
t_498 = Tstd_ui_WidgetVisuals { f0: t_485.clone(), f1: t_489.clone(), f2: f64::from_bits(4607182418800017408u64), f3: t_493.clone(), f4: 2u8, f5: f64::from_bits(4607182418800017408u64), f6: t_497.clone(), f7: f64::from_bits(0u64) };
t_499 = { let mut __t = t_481.clone(); let __v = t_498.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_500 = k_ui_demo_col_33(52u8);
t_501 = (&*(t_500.clone()))(58u8);
t_502 = (&*(t_501.clone()))(70u8);
t_503 = (&*(t_502.clone()))(255u8);
t_504 = k_ui_demo_col_33(48u8);
t_505 = (&*(t_504.clone()))(54u8);
t_506 = (&*(t_505.clone()))(66u8);
t_507 = (&*(t_506.clone()))(255u8);
t_508 = k_ui_demo_col_33(70u8);
t_509 = (&*(t_508.clone()))(78u8);
t_510 = (&*(t_509.clone()))(92u8);
t_511 = (&*(t_510.clone()))(255u8);
t_512 = k_ui_demo_col_33(220u8);
t_513 = (&*(t_512.clone()))(224u8);
t_514 = (&*(t_513.clone()))(230u8);
t_515 = (&*(t_514.clone()))(255u8);
t_516 = Tstd_ui_WidgetVisuals { f0: t_503.clone(), f1: t_507.clone(), f2: f64::from_bits(4607182418800017408u64), f3: t_511.clone(), f4: 3u8, f5: f64::from_bits(4607182418800017408u64), f6: t_515.clone(), f7: f64::from_bits(0u64) };
t_517 = { let mut __t = t_499.clone(); let __v = t_516.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_518 = k_ui_demo_col_33(66u8);
t_519 = (&*(t_518.clone()))(76u8);
t_520 = (&*(t_519.clone()))(96u8);
t_521 = (&*(t_520.clone()))(255u8);
t_522 = k_ui_demo_col_33(62u8);
t_523 = (&*(t_522.clone()))(72u8);
t_524 = (&*(t_523.clone()))(92u8);
t_525 = (&*(t_524.clone()))(255u8);
t_526 = k_ui_demo_col_33(110u8);
t_527 = (&*(t_526.clone()))(150u8);
t_528 = (&*(t_527.clone()))(220u8);
t_529 = (&*(t_528.clone()))(255u8);
t_530 = k_ui_demo_col_33(255u8);
t_531 = (&*(t_530.clone()))(255u8);
t_532 = (&*(t_531.clone()))(255u8);
t_533 = (&*(t_532.clone()))(255u8);
t_534 = Tstd_ui_WidgetVisuals { f0: t_521.clone(), f1: t_525.clone(), f2: f64::from_bits(4607182418800017408u64), f3: t_529.clone(), f4: 3u8, f5: f64::from_bits(4609434218613702656u64), f6: t_533.clone(), f7: f64::from_bits(4607182418800017408u64) };
t_535 = { let mut __t = t_517.clone(); let __v = t_534.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_536 = k_ui_demo_col_33(40u8);
t_537 = (&*(t_536.clone()))(84u8);
t_538 = (&*(t_537.clone()))(150u8);
t_539 = (&*(t_538.clone()))(255u8);
t_540 = k_ui_demo_col_33(40u8);
t_541 = (&*(t_540.clone()))(84u8);
t_542 = (&*(t_541.clone()))(150u8);
t_543 = (&*(t_542.clone()))(255u8);
t_544 = k_ui_demo_col_33(140u8);
t_545 = (&*(t_544.clone()))(180u8);
t_546 = (&*(t_545.clone()))(255u8);
t_547 = (&*(t_546.clone()))(255u8);
t_548 = k_ui_demo_col_33(255u8);
t_549 = (&*(t_548.clone()))(255u8);
t_550 = (&*(t_549.clone()))(255u8);
t_551 = (&*(t_550.clone()))(255u8);
t_552 = Tstd_ui_WidgetVisuals { f0: t_539.clone(), f1: t_543.clone(), f2: f64::from_bits(4607182418800017408u64), f3: t_547.clone(), f4: 3u8, f5: f64::from_bits(4611686018427387904u64), f6: t_551.clone(), f7: f64::from_bits(4607182418800017408u64) };
t_553 = { let mut __t = t_535.clone(); let __v = t_552.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_554 = k_ui_demo_col_33(48u8);
t_555 = (&*(t_554.clone()))(56u8);
t_556 = (&*(t_555.clone()))(70u8);
t_557 = (&*(t_556.clone()))(255u8);
t_558 = k_ui_demo_col_33(48u8);
t_559 = (&*(t_558.clone()))(56u8);
t_560 = (&*(t_559.clone()))(70u8);
t_561 = (&*(t_560.clone()))(255u8);
t_562 = k_ui_demo_col_33(90u8);
t_563 = (&*(t_562.clone()))(110u8);
t_564 = (&*(t_563.clone()))(150u8);
t_565 = (&*(t_564.clone()))(255u8);
t_566 = k_ui_demo_col_33(220u8);
t_567 = (&*(t_566.clone()))(224u8);
t_568 = (&*(t_567.clone()))(230u8);
t_569 = (&*(t_568.clone()))(255u8);
t_570 = Tstd_ui_WidgetVisuals { f0: t_557.clone(), f1: t_561.clone(), f2: f64::from_bits(4607182418800017408u64), f3: t_565.clone(), f4: 3u8, f5: f64::from_bits(4607182418800017408u64), f6: t_569.clone(), f7: f64::from_bits(0u64) };
t_571 = { let mut __t = t_553.clone(); let __v = t_570.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_572 = Arc::new(Vec::<Tstd_ui_TextStyle>::new());
t_573 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_574 = Tstd_ui_TextStyle { f0: Arc::<str>::from("Small"), f1: f64::from_bits(4622382067542392832u64), f2: t_573.clone() };
t_575 = { let mut __t = t_572.clone(); let __v = t_574.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_576 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_577 = Tstd_ui_TextStyle { f0: Arc::<str>::from("Body"), f1: f64::from_bits(4624633867356078080u64), f2: t_576.clone() };
t_578 = { let mut __t = t_575.clone(); let __v = t_577.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_579 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C1) };
t_580 = Tstd_ui_TextStyle { f0: Arc::<str>::from("Monospace"), f1: f64::from_bits(4624070917402656768u64), f2: t_579.clone() };
t_581 = { let mut __t = t_578.clone(); let __v = t_580.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_582 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_583 = Tstd_ui_TextStyle { f0: Arc::<str>::from("Button"), f1: f64::from_bits(4624633867356078080u64), f2: t_582.clone() };
t_584 = { let mut __t = t_581.clone(); let __v = t_583.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_585 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_586 = Tstd_ui_TextStyle { f0: Arc::<str>::from("Heading"), f1: f64::from_bits(4627448617123184640u64), f2: t_585.clone() };
t_587 = { let mut __t = t_584.clone(); let __v = t_586.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_588 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_589 = Tstd_ui_TextStyle { f0: Arc::<str>::from("Caption"), f1: f64::from_bits(4622945017495814144u64), f2: t_588.clone() };
t_590 = { let mut __t = t_587.clone(); let __v = t_589.clone(); Arc::make_mut(&mut __t).push(__v); __t };
return Tstd_ui_Style { f0: 1u8, f1: t_436.clone(), f2: t_440.clone(), f3: f64::from_bits(4607182418800017408u64), f4: t_444.clone(), f5: t_448.clone(), f6: t_452.clone(), f7: t_456.clone(), f8: t_460.clone(), f9: t_464.clone(), f10: t_468.clone(), f11: t_472.clone(), f12: t_476.clone(), f13: f64::from_bits(4607182418800017408u64), f14: t_480.clone(), f15: t_571.clone(), f16: f64::from_bits(4620693217682128896u64), f17: f64::from_bits(4618441417868443648u64), f18: f64::from_bits(4621819117588971520u64), f19: f64::from_bits(4617315517961601024u64), f20: f64::from_bits(4618441417868443648u64), f21: f64::from_bits(4621819117588971520u64), f22: f64::from_bits(4630826316843712512u64), f23: f64::from_bits(4627448617123184640u64), f24: f64::from_bits(4624070917402656768u64), f25: f64::from_bits(4616189618054758400u64), f26: f64::from_bits(4621819117588971520u64), f27: t_590.clone(), f28: f64::from_bits(4591870180066957722u64) };
}

pub fn k_ui_demo_out__327(mut a0: Tui_demo_State) -> Tui_demo_Out {
let mut t_591: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
t_591 = Arc::new(Vec::<Tstd_app_Command>::new());
return Tui_demo_Out { f0: a0.clone(), f1: t_591.clone() };
}


/// The application's state: the type of its `init` export.
pub type NmState = Tui_demo_State;
