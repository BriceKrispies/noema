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
pub struct Teid_type_PaletteIndex {
pub f0: u8,
}

#[derive(Clone)]
pub enum __nm_Teid_type_ColorMode {
C0,
C1,
C2(Teid_type_PaletteIndex),
}
#[derive(Clone)]
pub struct Teid_type_ColorMode { pub v: Arc<__nm_Teid_type_ColorMode> }

#[derive(Clone)]
pub struct Teid_impl_Ui {
pub f0: i64,
pub f1: i64,
pub f2: Arc<str>,
pub f3: Teid_type_ColorMode,
pub f4: u32,
pub f5: Arc<str>,
}

#[derive(Clone)]
pub struct Teid_type_Rgba8 {
pub f0: u8,
pub f1: u8,
pub f2: u8,
pub f3: u8,
}

#[derive(Clone)]
pub struct Teid_type_PaletteName {
pub f0: Arc<str>,
}

#[derive(Clone)]
pub enum __nm_Teid_Option_1 {
C0,
C1(Teid_type_PaletteName),
}
#[derive(Clone)]
pub struct Teid_Option_1 { pub v: Arc<__nm_Teid_Option_1> }

#[derive(Clone)]
pub struct Teid_type_PaletteEntry {
pub f0: Teid_type_Rgba8,
pub f1: Teid_Option_1,
}

#[derive(Clone)]
pub struct Teid_type_Palette {
pub f0: Arc<Vec<Teid_type_PaletteEntry>>,
}

#[derive(Clone)]
pub struct Teid_impl_Sprite {
pub f0: u64,
pub f1: u64,
pub f2: u64,
pub f3: Arc<str>,
pub f4: Big,
pub f5: Big,
pub f6: Teid_type_ColorMode,
pub f7: Teid_type_Palette,
}

#[derive(Clone)]
pub struct Teid_impl_Counter {
pub f0: u64,
pub f1: u64,
}

#[derive(Clone)]
pub struct Teid_impl_Doc {
pub f0: Arc<Vec<Teid_impl_Sprite>>,
pub f1: Arc<Vec<Teid_impl_Counter>>,
pub f2: u8,
}

#[derive(Clone)]
pub struct Teid_impl_Timer {
pub f0: Arc<str>,
pub f1: u64,
}

#[derive(Clone)]
pub enum __nm_Teid_impl_EffKind {
C0,
C1,
}
#[derive(Clone)]
pub struct Teid_impl_EffKind { pub v: Arc<__nm_Teid_impl_EffKind> }

#[derive(Clone)]
pub struct Teid_impl_Flight {
pub f0: u64,
pub f1: Teid_impl_EffKind,
}

#[derive(Clone)]
pub enum __nm_Teid_Option_2 {
C0,
C1(u64),
}
#[derive(Clone)]
pub struct Teid_Option_2 { pub v: Arc<__nm_Teid_Option_2> }

#[derive(Clone)]
pub struct Teid_impl_Session {
pub f0: Arc<Vec<Teid_impl_Timer>>,
pub f1: Arc<Vec<Teid_impl_Flight>>,
pub f2: Teid_Option_2,
pub f3: u64,
pub f4: u8,
}

#[derive(Clone)]
pub struct Teid_impl_AppState {
pub f0: Teid_impl_Ui,
pub f1: Teid_impl_Doc,
pub f2: Teid_impl_Session,
}

pub fn nm_export_init() -> Teid_impl_AppState {
return k_eid_impl_app_0();
}

#[derive(Clone)]
pub enum __nm_Teid_impl_Event {
C0(u32),
C1(u32, i64),
C2(u32, Arc<str>),
C3(u32),
C4(u32, u32, u32, u8),
C5,
C6(u64),
}
#[derive(Clone)]
pub struct Teid_impl_Event { pub v: Arc<__nm_Teid_impl_Event> }

#[derive(Clone)]
pub enum __nm_Teid_impl_Command {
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
pub struct Teid_impl_Command { pub v: Arc<__nm_Teid_impl_Command> }

#[derive(Clone)]
pub struct Teid_impl_Out {
pub f0: Teid_impl_AppState,
pub f1: Arc<Vec<Teid_impl_Command>>,
}

pub fn nm_export_step(mut a0: Teid_impl_AppState, mut a1: u64, mut a2: Teid_impl_Event) -> Teid_impl_Out {
let mut t_4: Arc<dyn Fn(u64) -> Arc<dyn Fn(Teid_impl_Event) -> Teid_impl_Out>> = (Arc::new(|_p0: u64| -> Arc<dyn Fn(Teid_impl_Event) -> Teid_impl_Out> { __nm_trap() }) as Arc<dyn Fn(u64) -> Arc<dyn Fn(Teid_impl_Event) -> Teid_impl_Out>>);
let mut t_5: Arc<dyn Fn(Teid_impl_Event) -> Teid_impl_Out> = (Arc::new(|_p0: Teid_impl_Event| -> Teid_impl_Out { __nm_trap() }) as Arc<dyn Fn(Teid_impl_Event) -> Teid_impl_Out>);
t_4 = k_eid_impl_app_3(a0.clone());
t_5 = (&*(t_4.clone()))(a1);
return (&*(t_5.clone()))(a2.clone());
}

#[derive(Clone)]
pub struct Teid_impl_Label {
pub f0: u8,
pub f1: Arc<str>,
}

#[derive(Clone)]
pub struct Teid_impl_MenuItem {
pub f0: u32,
pub f1: Teid_impl_Label,
pub f2: u8,
}

#[derive(Clone)]
pub struct Teid_impl_Menu {
pub f0: Teid_impl_Label,
pub f1: Arc<Vec<Teid_impl_MenuItem>>,
}

#[derive(Clone)]
pub enum __nm_Teid_impl_Widget {
C0(Arc<str>),
C1(u32, Teid_impl_Label, Arc<str>),
C2(u32, Teid_impl_Label, i64, i64, i64),
C3(u32, Teid_impl_Label, Arc<str>),
C4(u32, Teid_impl_Label, u32, u32, Arc<Vec<u32>>),
C5(Arc<Vec<Teid_impl_Widget>>),
C6(Arc<Vec<Teid_impl_Widget>>),
}
#[derive(Clone)]
pub struct Teid_impl_Widget { pub v: Arc<__nm_Teid_impl_Widget> }

#[derive(Clone)]
pub enum __nm_Teid_impl_Dock {
C0(Teid_impl_Label, Teid_impl_Widget),
C1(u8, u32, Teid_impl_Dock, Teid_impl_Dock),
C2(Arc<Vec<Teid_impl_Dock>>, u32),
}
#[derive(Clone)]
pub struct Teid_impl_Dock { pub v: Arc<__nm_Teid_impl_Dock> }

#[derive(Clone)]
pub struct Teid_impl_View {
pub f0: Arc<Vec<Teid_impl_Menu>>,
pub f1: Teid_impl_Dock,
pub f2: Arc<str>,
}

pub fn nm_export_view(mut a0: Teid_impl_AppState) -> Teid_impl_View {
return k_eid_impl_app_6(a0.clone());
}

pub fn k_eid_impl_app_0() -> Teid_impl_AppState {
let mut t_7: Teid_type_ColorMode = Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) };
let mut t_8: Teid_impl_Ui = Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") };
let mut t_9: Arc<Vec<Teid_impl_Sprite>> = Arc::new(Vec::new());
let mut t_10: Arc<Vec<Teid_impl_Counter>> = Arc::new(Vec::new());
let mut t_11: Teid_impl_Doc = Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 };
let mut t_12: Arc<Vec<Teid_impl_Timer>> = Arc::new(Vec::new());
let mut t_13: Arc<Vec<Teid_impl_Flight>> = Arc::new(Vec::new());
let mut t_14: Teid_Option_2 = Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) };
let mut t_15: Teid_impl_Session = Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 };
t_7 = Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) };
t_8 = Teid_impl_Ui { f0: (64u64 as i64), f1: (64u64 as i64), f2: Arc::<str>::from("untitled"), f3: t_7.clone(), f4: 0u32, f5: Arc::<str>::from("Ready to create a sprite") };
t_9 = Arc::new(Vec::<Teid_impl_Sprite>::new());
t_10 = Arc::new(Vec::<Teid_impl_Counter>::new());
t_11 = Teid_impl_Doc { f0: t_9.clone(), f1: t_10.clone(), f2: 0u8 };
t_12 = Arc::new(Vec::<Teid_impl_Timer>::new());
t_13 = Arc::new(Vec::<Teid_impl_Flight>::new());
t_14 = Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) };
t_15 = Teid_impl_Session { f0: t_12.clone(), f1: t_13.clone(), f2: t_14.clone(), f3: 1u64, f4: 0u8 };
return Teid_impl_AppState { f0: t_8.clone(), f1: t_11.clone(), f2: t_15.clone() };
}

pub fn lam_17(mut cp_20: Teid_impl_AppState, mut cp_22: u64, mut a0: Teid_impl_Event) -> Teid_impl_Out {
let mut t_21: Arc<dyn Fn(u64) -> Arc<dyn Fn(Teid_impl_Event) -> Teid_impl_Out>> = (Arc::new(|_p0: u64| -> Arc<dyn Fn(Teid_impl_Event) -> Teid_impl_Out> { __nm_trap() }) as Arc<dyn Fn(u64) -> Arc<dyn Fn(Teid_impl_Event) -> Teid_impl_Out>>);
let mut t_23: Arc<dyn Fn(Teid_impl_Event) -> Teid_impl_Out> = (Arc::new(|_p0: Teid_impl_Event| -> Teid_impl_Out { __nm_trap() }) as Arc<dyn Fn(Teid_impl_Event) -> Teid_impl_Out>);
let mut t_24: Teid_impl_Out = Teid_impl_Out { f0: Teid_impl_AppState { f0: Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") }, f1: Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 }, f2: Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 } }, f1: Arc::new(Vec::new()) };
t_21 = k_eid_impl_app_19(cp_20.clone());
t_23 = (&*(t_21.clone()))(cp_22);
t_24 = (&*(t_23.clone()))(a0.clone());
return k_eid_impl_tra_18(t_24.clone());
}

pub fn lam_16(mut cp_25: Teid_impl_AppState, mut a0: u64) -> Arc<dyn Fn(Teid_impl_Event) -> Teid_impl_Out> {
return { let __c0 = cp_25.clone(); let __c1 = a0; (Arc::new(move |_a0: Teid_impl_Event| -> Teid_impl_Out { lam_17(__c0.clone(), __c1.clone(), _a0) }) as Arc<dyn Fn(Teid_impl_Event) -> Teid_impl_Out>) };
}

pub fn k_eid_impl_app_3(mut a0: Teid_impl_AppState) -> Arc<dyn Fn(u64) -> Arc<dyn Fn(Teid_impl_Event) -> Teid_impl_Out>> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: u64| -> Arc<dyn Fn(Teid_impl_Event) -> Teid_impl_Out> { lam_16(__c0.clone(), _a0) }) as Arc<dyn Fn(u64) -> Arc<dyn Fn(Teid_impl_Event) -> Teid_impl_Out>>) };
}

pub fn k_eid_impl_app_6(mut a0: Teid_impl_AppState) -> Teid_impl_View {
let mut x_26: Arc<Vec<Teid_impl_MenuItem>> = Arc::new(Vec::new());
let mut t_28: Teid_impl_Label = Teid_impl_Label { f0: 0u8, f1: Arc::<str>::from("") };
let mut t_29: Teid_impl_MenuItem = Teid_impl_MenuItem { f0: 0u32, f1: Teid_impl_Label { f0: 0u8, f1: Arc::<str>::from("") }, f2: 0u8 };
let mut x_30: Arc<Vec<Teid_impl_MenuItem>> = Arc::new(Vec::new());
let mut t_31: Teid_impl_Label = Teid_impl_Label { f0: 0u8, f1: Arc::<str>::from("") };
let mut t_32: Teid_impl_MenuItem = Teid_impl_MenuItem { f0: 0u32, f1: Teid_impl_Label { f0: 0u8, f1: Arc::<str>::from("") }, f2: 0u8 };
let mut x_33: Arc<Vec<Teid_impl_MenuItem>> = Arc::new(Vec::new());
let mut t_34: Arc<Vec<Teid_impl_Menu>> = Arc::new(Vec::new());
let mut t_35: Teid_impl_Label = Teid_impl_Label { f0: 0u8, f1: Arc::<str>::from("") };
let mut t_36: Teid_impl_Menu = Teid_impl_Menu { f0: Teid_impl_Label { f0: 0u8, f1: Arc::<str>::from("") }, f1: Arc::new(Vec::new()) };
let mut x_37: Arc<Vec<Teid_impl_Menu>> = Arc::new(Vec::new());
let mut t_38: Teid_impl_Label = Teid_impl_Label { f0: 0u8, f1: Arc::<str>::from("") };
let mut t_40: Teid_impl_Widget = Teid_impl_Widget { v: Arc::new(__nm_Teid_impl_Widget::C0(Arc::<str>::from(""))) };
let mut t_41: Teid_impl_Dock = Teid_impl_Dock { v: Arc::new(__nm_Teid_impl_Dock::C0(Teid_impl_Label { f0: 0u8, f1: Arc::<str>::from("") }, Teid_impl_Widget { v: Arc::new(__nm_Teid_impl_Widget::C0(Arc::<str>::from(""))) })) };
let mut t_42: Teid_impl_Label = Teid_impl_Label { f0: 0u8, f1: Arc::<str>::from("") };
let mut t_44: Teid_impl_Widget = Teid_impl_Widget { v: Arc::new(__nm_Teid_impl_Widget::C0(Arc::<str>::from(""))) };
let mut t_45: Teid_impl_Dock = Teid_impl_Dock { v: Arc::new(__nm_Teid_impl_Dock::C0(Teid_impl_Label { f0: 0u8, f1: Arc::<str>::from("") }, Teid_impl_Widget { v: Arc::new(__nm_Teid_impl_Widget::C0(Arc::<str>::from(""))) })) };
let mut t_46: Teid_impl_Dock = Teid_impl_Dock { v: Arc::new(__nm_Teid_impl_Dock::C0(Teid_impl_Label { f0: 0u8, f1: Arc::<str>::from("") }, Teid_impl_Widget { v: Arc::new(__nm_Teid_impl_Widget::C0(Arc::<str>::from(""))) })) };
let mut t_48: Arc<str> = Arc::<str>::from("");
x_26 = Arc::new(Vec::<Teid_impl_MenuItem>::new());
t_28 = k_eid_impl_lab_27(Arc::<str>::from("New sprite"));
t_29 = Teid_impl_MenuItem { f0: 10u32, f1: t_28.clone(), f2: 1u8 };
x_30 = { let mut __t = x_26.clone(); let __v = t_29.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_31 = k_eid_impl_lab_27(Arc::<str>::from("Quit"));
t_32 = Teid_impl_MenuItem { f0: 11u32, f1: t_31.clone(), f2: 1u8 };
x_33 = { let mut __t = x_30.clone(); let __v = t_32.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_34 = Arc::new(Vec::<Teid_impl_Menu>::new());
t_35 = k_eid_impl_lab_27(Arc::<str>::from("File"));
t_36 = Teid_impl_Menu { f0: t_35.clone(), f1: x_33.clone() };
x_37 = { let mut __t = t_34.clone(); let __v = t_36.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_38 = k_eid_impl_lab_27(Arc::<str>::from("New sprite"));
t_40 = k_eid_impl_vie_39(a0.clone());
t_41 = Teid_impl_Dock { v: Arc::new(__nm_Teid_impl_Dock::C0(t_38.clone(), t_40.clone())) };
t_42 = k_eid_impl_lab_27(Arc::<str>::from("Palette"));
t_44 = k_eid_impl_vie_43(a0.clone());
t_45 = Teid_impl_Dock { v: Arc::new(__nm_Teid_impl_Dock::C0(t_42.clone(), t_44.clone())) };
t_46 = Teid_impl_Dock { v: Arc::new(__nm_Teid_impl_Dock::C1(0u8, 400u32, t_41.clone(), t_45.clone())) };
t_48 = k_eid_ui_statu_47(a0.clone());
return Teid_impl_View { f0: x_37.clone(), f1: t_46.clone(), f2: t_48.clone() };
}

pub fn k_eid_impl_tra_18(mut a0: Teid_impl_Out) -> Teid_impl_Out {
let mut v_49: Teid_impl_AppState = Teid_impl_AppState { f0: Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") }, f1: Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 }, f2: Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 } };
let mut v_50: Arc<Vec<Teid_impl_Command>> = Arc::new(Vec::new());
let mut x_52: Teid_impl_Session = Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 };
let mut t_55: Arc<Vec<Teid_impl_Timer>> = Arc::new(Vec::new());
let mut x_56: Teid_Option_2 = Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) };
let mut t_58: Arc<dyn Fn(Teid_Option_2) -> u8> = (Arc::new(|_p0: Teid_Option_2| -> u8 { __nm_trap() }) as Arc<dyn Fn(Teid_Option_2) -> u8>);
let mut t_60: Teid_Option_2 = Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) };
let mut t_61: u8 = 0u8;
let mut t_63: Arc<dyn Fn(Teid_impl_Session) -> Teid_impl_AppState> = (Arc::new(|_p0: Teid_impl_Session| -> Teid_impl_AppState { __nm_trap() }) as Arc<dyn Fn(Teid_impl_Session) -> Teid_impl_AppState>);
let mut t_65: Arc<dyn Fn(Teid_Option_2) -> Teid_impl_Session> = (Arc::new(|_p0: Teid_Option_2| -> Teid_impl_Session { __nm_trap() }) as Arc<dyn Fn(Teid_Option_2) -> Teid_impl_Session>);
let mut t_66: Teid_impl_Session = Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 };
let mut t_67: Teid_impl_AppState = Teid_impl_AppState { f0: Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") }, f1: Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 }, f2: Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 } };
let mut v_68: u64 = 0u64;
let mut r_69: Teid_impl_Command = Teid_impl_Command { v: Arc::new(__nm_Teid_impl_Command::C0(Arc::<str>::from(""))) };
let mut t_70: Arc<Vec<Teid_impl_Command>> = Arc::new(Vec::new());
let mut r_71: Teid_impl_Out = Teid_impl_Out { f0: Teid_impl_AppState { f0: Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") }, f1: Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 }, f2: Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 } }, f1: Arc::new(Vec::new()) };
v_49 = a0.f0.clone();
v_50 = a0.f1.clone();
x_52 = k_eid_impl_st__51(v_49.clone());
t_55 = k_eid_impl_ses_54(x_52.clone());
x_56 = k_eid_impl_tim_53(t_55.clone());
t_58 = k_eid_impl_opt_57(x_56.clone());
t_60 = k_eid_impl_ses_59(x_52.clone());
t_61 = (&*(t_58.clone()))(t_60.clone());
if (t_61) != 0 {
r_71 = Teid_impl_Out { f0: v_49.clone(), f1: v_50.clone() };
} else {
t_63 = k_eid_impl_st__62(v_49.clone());
t_65 = k_eid_impl_ses_64(x_52.clone());
t_66 = (&*(t_65.clone()))(x_56.clone());
t_67 = (&*(t_63.clone()))(t_66.clone());
{ let __nm_s = x_56.clone();
match &*__nm_s.v {
__nm_Teid_Option_2::C0 => {
r_69 = Teid_impl_Command { v: Arc::new(__nm_Teid_impl_Command::C6) };
}
__nm_Teid_Option_2::C1(__f0) => {
v_68 = __f0.clone();
r_69 = Teid_impl_Command { v: Arc::new(__nm_Teid_impl_Command::C5(v_68)) };
}
_ => {
__nm_trap();
}
}
}
t_70 = { let mut __t = v_50.clone(); let __v = r_69.clone(); Arc::make_mut(&mut __t).push(__v); __t };
r_71 = Teid_impl_Out { f0: t_67.clone(), f1: t_70.clone() };
}
return r_71.clone();
}

pub fn lam_73(mut cp_78: Teid_impl_AppState, mut cp_94: u64, mut a0: Teid_impl_Event) -> Teid_impl_Out {
let mut v_74: u32 = 0u32;
let mut t_75: u8 = 0u8;
let mut t_79: Arc<dyn Fn(Teid_impl_Ui) -> Teid_impl_AppState> = (Arc::new(|_p0: Teid_impl_Ui| -> Teid_impl_AppState { __nm_trap() }) as Arc<dyn Fn(Teid_impl_Ui) -> Teid_impl_AppState>);
let mut t_82: Teid_impl_Ui = Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") };
let mut t_83: Arc<dyn Fn(Teid_type_ColorMode) -> Teid_impl_Ui> = (Arc::new(|_p0: Teid_type_ColorMode| -> Teid_impl_Ui { __nm_trap() }) as Arc<dyn Fn(Teid_type_ColorMode) -> Teid_impl_Ui>);
let mut t_86: Teid_impl_Ui = Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") };
let mut t_87: Teid_type_ColorMode = Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) };
let mut t_88: Teid_type_ColorMode = Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) };
let mut t_89: Teid_impl_Ui = Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") };
let mut t_90: Teid_impl_AppState = Teid_impl_AppState { f0: Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") }, f1: Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 }, f2: Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 } };
let mut t_91: u8 = 0u8;
let mut t_93: Arc<dyn Fn(u64) -> Teid_impl_Out> = (Arc::new(|_p0: u64| -> Teid_impl_Out { __nm_trap() }) as Arc<dyn Fn(u64) -> Teid_impl_Out>);
let mut r_95: Teid_impl_Out = Teid_impl_Out { f0: Teid_impl_AppState { f0: Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") }, f1: Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 }, f2: Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 } }, f1: Arc::new(Vec::new()) };
let mut r_96: Teid_impl_Out = Teid_impl_Out { f0: Teid_impl_AppState { f0: Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") }, f1: Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 }, f2: Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 } }, f1: Arc::new(Vec::new()) };
let mut v_97: u32 = 0u32;
let mut v_98: i64 = 0i64;
let mut t_99: u8 = 0u8;
let mut t_100: Arc<dyn Fn(Teid_impl_Ui) -> Teid_impl_AppState> = (Arc::new(|_p0: Teid_impl_Ui| -> Teid_impl_AppState { __nm_trap() }) as Arc<dyn Fn(Teid_impl_Ui) -> Teid_impl_AppState>);
let mut t_102: Teid_impl_Ui = Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") };
let mut t_103: Arc<dyn Fn(i64) -> Teid_impl_Ui> = (Arc::new(|_p0: i64| -> Teid_impl_Ui { __nm_trap() }) as Arc<dyn Fn(i64) -> Teid_impl_Ui>);
let mut t_104: Teid_impl_Ui = Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") };
let mut t_105: Teid_impl_AppState = Teid_impl_AppState { f0: Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") }, f1: Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 }, f2: Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 } };
let mut t_106: u8 = 0u8;
let mut t_107: Arc<dyn Fn(Teid_impl_Ui) -> Teid_impl_AppState> = (Arc::new(|_p0: Teid_impl_Ui| -> Teid_impl_AppState { __nm_trap() }) as Arc<dyn Fn(Teid_impl_Ui) -> Teid_impl_AppState>);
let mut t_109: Teid_impl_Ui = Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") };
let mut t_110: Arc<dyn Fn(i64) -> Teid_impl_Ui> = (Arc::new(|_p0: i64| -> Teid_impl_Ui { __nm_trap() }) as Arc<dyn Fn(i64) -> Teid_impl_Ui>);
let mut t_111: Teid_impl_Ui = Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") };
let mut t_112: Teid_impl_AppState = Teid_impl_AppState { f0: Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") }, f1: Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 }, f2: Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 } };
let mut r_113: Teid_impl_Out = Teid_impl_Out { f0: Teid_impl_AppState { f0: Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") }, f1: Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 }, f2: Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 } }, f1: Arc::new(Vec::new()) };
let mut r_114: Teid_impl_Out = Teid_impl_Out { f0: Teid_impl_AppState { f0: Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") }, f1: Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 }, f2: Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 } }, f1: Arc::new(Vec::new()) };
let mut v_115: u32 = 0u32;
let mut v_116: Arc<str> = Arc::<str>::from("");
let mut t_117: u8 = 0u8;
let mut t_118: Arc<dyn Fn(Teid_impl_Ui) -> Teid_impl_AppState> = (Arc::new(|_p0: Teid_impl_Ui| -> Teid_impl_AppState { __nm_trap() }) as Arc<dyn Fn(Teid_impl_Ui) -> Teid_impl_AppState>);
let mut t_120: Teid_impl_Ui = Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") };
let mut t_121: Arc<dyn Fn(Arc<str>) -> Teid_impl_Ui> = (Arc::new(|_p0: Arc<str>| -> Teid_impl_Ui { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Teid_impl_Ui>);
let mut t_122: Teid_impl_Ui = Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") };
let mut t_123: Teid_impl_AppState = Teid_impl_AppState { f0: Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") }, f1: Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 }, f2: Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 } };
let mut r_124: Teid_impl_Out = Teid_impl_Out { f0: Teid_impl_AppState { f0: Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") }, f1: Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 }, f2: Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 } }, f1: Arc::new(Vec::new()) };
let mut v_125: u32 = 0u32;
let mut t_126: u8 = 0u8;
let mut t_127: Arc<dyn Fn(u64) -> Teid_impl_Out> = (Arc::new(|_p0: u64| -> Teid_impl_Out { __nm_trap() }) as Arc<dyn Fn(u64) -> Teid_impl_Out>);
let mut t_128: u8 = 0u8;
let mut t_130: Arc<dyn Fn(Teid_impl_Session) -> Teid_impl_AppState> = (Arc::new(|_p0: Teid_impl_Session| -> Teid_impl_AppState { __nm_trap() }) as Arc<dyn Fn(Teid_impl_Session) -> Teid_impl_AppState>);
let mut t_132: Teid_impl_Session = Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 };
let mut t_133: Arc<dyn Fn(u8) -> Teid_impl_Session> = (Arc::new(|_p0: u8| -> Teid_impl_Session { __nm_trap() }) as Arc<dyn Fn(u8) -> Teid_impl_Session>);
let mut t_134: Teid_impl_Session = Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 };
let mut t_135: Teid_impl_AppState = Teid_impl_AppState { f0: Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") }, f1: Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 }, f2: Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 } };
let mut t_136: Teid_impl_Out = Teid_impl_Out { f0: Teid_impl_AppState { f0: Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") }, f1: Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 }, f2: Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 } }, f1: Arc::new(Vec::new()) };
let mut t_137: Arc<dyn Fn(Teid_impl_Command) -> Teid_impl_Out> = (Arc::new(|_p0: Teid_impl_Command| -> Teid_impl_Out { __nm_trap() }) as Arc<dyn Fn(Teid_impl_Command) -> Teid_impl_Out>);
let mut t_138: Teid_impl_Command = Teid_impl_Command { v: Arc::new(__nm_Teid_impl_Command::C0(Arc::<str>::from(""))) };
let mut r_139: Teid_impl_Out = Teid_impl_Out { f0: Teid_impl_AppState { f0: Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") }, f1: Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 }, f2: Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 } }, f1: Arc::new(Vec::new()) };
let mut r_140: Teid_impl_Out = Teid_impl_Out { f0: Teid_impl_AppState { f0: Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") }, f1: Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 }, f2: Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 } }, f1: Arc::new(Vec::new()) };
let mut v_141: u32 = 0u32;
let mut v_142: u32 = 0u32;
let mut v_143: u32 = 0u32;
let mut v_144: u8 = 0u8;
let mut t_145: u32 = 0u32;
let mut x_146: u32 = 0u32;
let mut t_147: u8 = 0u8;
let mut t_148: u8 = 0u8;
let mut t_149: Big = Big::default();
let mut t_152: Teid_type_Palette = Teid_type_Palette { f0: Arc::new(Vec::new()) };
let mut t_153: Arc<Vec<Teid_type_PaletteEntry>> = Arc::new(Vec::new());
let mut t_154: Big = Big::default();
let mut t_155: u8 = 0u8;
let mut t_156: Arc<dyn Fn(Teid_impl_Ui) -> Teid_impl_AppState> = (Arc::new(|_p0: Teid_impl_Ui| -> Teid_impl_AppState { __nm_trap() }) as Arc<dyn Fn(Teid_impl_Ui) -> Teid_impl_AppState>);
let mut t_158: Teid_impl_Ui = Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") };
let mut t_159: Arc<dyn Fn(u32) -> Teid_impl_Ui> = (Arc::new(|_p0: u32| -> Teid_impl_Ui { __nm_trap() }) as Arc<dyn Fn(u32) -> Teid_impl_Ui>);
let mut t_160: Teid_impl_Ui = Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") };
let mut t_161: Teid_impl_AppState = Teid_impl_AppState { f0: Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") }, f1: Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 }, f2: Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 } };
let mut r_162: Teid_impl_Out = Teid_impl_Out { f0: Teid_impl_AppState { f0: Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") }, f1: Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 }, f2: Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 } }, f1: Arc::new(Vec::new()) };
let mut r_163: Teid_impl_Out = Teid_impl_Out { f0: Teid_impl_AppState { f0: Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") }, f1: Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 }, f2: Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 } }, f1: Arc::new(Vec::new()) };
let mut t_165: Arc<dyn Fn(u64) -> Teid_impl_Out> = (Arc::new(|_p0: u64| -> Teid_impl_Out { __nm_trap() }) as Arc<dyn Fn(u64) -> Teid_impl_Out>);
let mut v_166: u64 = 0u64;
let mut x_167: Teid_impl_Session = Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 };
let mut t_168: Arc<dyn Fn(Teid_impl_Session) -> Teid_impl_AppState> = (Arc::new(|_p0: Teid_impl_Session| -> Teid_impl_AppState { __nm_trap() }) as Arc<dyn Fn(Teid_impl_Session) -> Teid_impl_AppState>);
let mut t_170: Arc<dyn Fn(Arc<Vec<Teid_impl_Flight>>) -> Teid_impl_Session> = (Arc::new(|_p0: Arc<Vec<Teid_impl_Flight>>| -> Teid_impl_Session { __nm_trap() }) as Arc<dyn Fn(Arc<Vec<Teid_impl_Flight>>) -> Teid_impl_Session>);
let mut t_173: Arc<Vec<Teid_impl_Flight>> = Arc::new(Vec::new());
let mut t_174: Arc<dyn Fn(u64) -> Arc<Vec<Teid_impl_Flight>>> = (Arc::new(|_p0: u64| -> Arc<Vec<Teid_impl_Flight>> { __nm_trap() }) as Arc<dyn Fn(u64) -> Arc<Vec<Teid_impl_Flight>>>);
let mut t_175: Arc<Vec<Teid_impl_Flight>> = Arc::new(Vec::new());
let mut t_176: Teid_impl_Session = Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 };
let mut t_177: Teid_impl_AppState = Teid_impl_AppState { f0: Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") }, f1: Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 }, f2: Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 } };
let mut r_178: Teid_impl_Out = Teid_impl_Out { f0: Teid_impl_AppState { f0: Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") }, f1: Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 }, f2: Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 } }, f1: Arc::new(Vec::new()) };
{ let __nm_s = a0.clone();
match &*__nm_s.v {
__nm_Teid_impl_Event::C0(__f0) => {
v_74 = __f0.clone();
t_75 = (((v_74) == (5u32)) as u8);
if (t_75) != 0 {
t_79 = k_eid_impl_st__77(cp_78.clone());
t_82 = k_eid_impl_st__81(cp_78.clone());
t_83 = k_eid_impl_ui__80(t_82.clone());
t_86 = k_eid_impl_st__81(cp_78.clone());
t_87 = k_eid_impl_ui__85(t_86.clone());
t_88 = k_eid_impl_mod_84(t_87.clone());
t_89 = (&*(t_83.clone()))(t_88.clone());
t_90 = (&*(t_79.clone()))(t_89.clone());
r_96 = k_eid_impl_out_76(t_90.clone());
} else {
t_91 = (((v_74) == (6u32)) as u8);
if (t_91) != 0 {
t_93 = k_eid_impl_app_92(cp_78.clone());
r_95 = (&*(t_93.clone()))(cp_94);
} else {
r_95 = k_eid_impl_out_76(cp_78.clone());
}
r_96 = r_95.clone();
}
r_178 = r_96.clone();
}
__nm_Teid_impl_Event::C1(__f0, __f1) => {
v_97 = __f0.clone();
v_98 = __f1.clone();
t_99 = (((v_97) == (1u32)) as u8);
if (t_99) != 0 {
t_100 = k_eid_impl_st__77(cp_78.clone());
t_102 = k_eid_impl_st__81(cp_78.clone());
t_103 = k_eid_impl_ui__101(t_102.clone());
t_104 = (&*(t_103.clone()))(v_98);
t_105 = (&*(t_100.clone()))(t_104.clone());
r_114 = k_eid_impl_out_76(t_105.clone());
} else {
t_106 = (((v_97) == (2u32)) as u8);
if (t_106) != 0 {
t_107 = k_eid_impl_st__77(cp_78.clone());
t_109 = k_eid_impl_st__81(cp_78.clone());
t_110 = k_eid_impl_ui__108(t_109.clone());
t_111 = (&*(t_110.clone()))(v_98);
t_112 = (&*(t_107.clone()))(t_111.clone());
r_113 = k_eid_impl_out_76(t_112.clone());
} else {
r_113 = k_eid_impl_out_76(cp_78.clone());
}
r_114 = r_113.clone();
}
r_178 = r_114.clone();
}
__nm_Teid_impl_Event::C2(__f0, __f1) => {
v_115 = __f0.clone();
v_116 = __f1.clone();
t_117 = (((v_115) == (3u32)) as u8);
if (t_117) != 0 {
t_118 = k_eid_impl_st__77(cp_78.clone());
t_120 = k_eid_impl_st__81(cp_78.clone());
t_121 = k_eid_impl_ui__119(t_120.clone());
t_122 = (&*(t_121.clone()))(v_116.clone());
t_123 = (&*(t_118.clone()))(t_122.clone());
r_124 = k_eid_impl_out_76(t_123.clone());
} else {
r_124 = k_eid_impl_out_76(cp_78.clone());
}
r_178 = r_124.clone();
}
__nm_Teid_impl_Event::C3(__f0) => {
v_125 = __f0.clone();
t_126 = (((v_125) == (10u32)) as u8);
if (t_126) != 0 {
t_127 = k_eid_impl_app_92(cp_78.clone());
r_140 = (&*(t_127.clone()))(cp_94);
} else {
t_128 = (((v_125) == (11u32)) as u8);
if (t_128) != 0 {
t_130 = k_eid_impl_st__62(cp_78.clone());
t_132 = k_eid_impl_st__51(cp_78.clone());
t_133 = k_eid_impl_ses_131(t_132.clone());
t_134 = (&*(t_133.clone()))(1u8);
t_135 = (&*(t_130.clone()))(t_134.clone());
t_136 = k_eid_impl_out_76(t_135.clone());
t_137 = k_eid_impl_out_129(t_136.clone());
t_138 = Teid_impl_Command { v: Arc::new(__nm_Teid_impl_Command::C7) };
r_139 = (&*(t_137.clone()))(t_138.clone());
} else {
r_139 = k_eid_impl_out_76(cp_78.clone());
}
r_140 = r_139.clone();
}
r_178 = r_140.clone();
}
__nm_Teid_impl_Event::C4(__f0, __f1, __f2, __f3) => {
v_141 = __f0.clone();
v_142 = __f1.clone();
v_143 = __f2.clone();
v_144 = __f3.clone();
t_145 = (v_143).wrapping_mul(8u32);
x_146 = (t_145).wrapping_add(v_142);
t_147 = (((v_141) == (4u32)) as u8);
t_148 = ((t_147) & (v_144));
if (t_148) != 0 {
t_149 = __nm_bofu(((x_146) as u128));
t_152 = k_eid_impl_app_151(cp_78.clone());
t_153 = k_eid_impl_pal_150(t_152.clone());
t_154 = __nm_bofu((((t_153.len() as u64)) as u128));
t_155 = __nm_blt(t_149.clone(), t_154.clone());
if (t_155) != 0 {
t_156 = k_eid_impl_st__77(cp_78.clone());
t_158 = k_eid_impl_st__81(cp_78.clone());
t_159 = k_eid_impl_ui__157(t_158.clone());
t_160 = (&*(t_159.clone()))(x_146);
t_161 = (&*(t_156.clone()))(t_160.clone());
r_162 = k_eid_impl_out_76(t_161.clone());
} else {
r_162 = k_eid_impl_out_76(cp_78.clone());
}
r_163 = r_162.clone();
} else {
r_163 = k_eid_impl_out_76(cp_78.clone());
}
r_178 = r_163.clone();
}
__nm_Teid_impl_Event::C5 => {
t_165 = k_eid_impl_app_164(cp_78.clone());
r_178 = (&*(t_165.clone()))(cp_94);
}
__nm_Teid_impl_Event::C6(__f0) => {
v_166 = __f0.clone();
x_167 = k_eid_impl_st__51(cp_78.clone());
t_168 = k_eid_impl_st__62(cp_78.clone());
t_170 = k_eid_impl_ses_169(x_167.clone());
t_173 = k_eid_impl_ses_172(x_167.clone());
t_174 = k_eid_impl_fli_171(t_173.clone());
t_175 = (&*(t_174.clone()))(v_166);
t_176 = (&*(t_170.clone()))(t_175.clone());
t_177 = (&*(t_168.clone()))(t_176.clone());
r_178 = k_eid_impl_out_76(t_177.clone());
}
_ => {
__nm_trap();
}
}
}
return r_178.clone();
}

pub fn lam_72(mut cp_179: Teid_impl_AppState, mut a0: u64) -> Arc<dyn Fn(Teid_impl_Event) -> Teid_impl_Out> {
return { let __c0 = cp_179.clone(); let __c1 = a0; (Arc::new(move |_a0: Teid_impl_Event| -> Teid_impl_Out { lam_73(__c0.clone(), __c1.clone(), _a0) }) as Arc<dyn Fn(Teid_impl_Event) -> Teid_impl_Out>) };
}

pub fn k_eid_impl_app_19(mut a0: Teid_impl_AppState) -> Arc<dyn Fn(u64) -> Arc<dyn Fn(Teid_impl_Event) -> Teid_impl_Out>> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: u64| -> Arc<dyn Fn(Teid_impl_Event) -> Teid_impl_Out> { lam_72(__c0.clone(), _a0) }) as Arc<dyn Fn(u64) -> Arc<dyn Fn(Teid_impl_Event) -> Teid_impl_Out>>) };
}

pub fn k_eid_impl_lab_27(mut a0: Arc<str>) -> Teid_impl_Label {
let mut t_180: Big = Big::default();
let mut t_181: Big = Big::default();
let mut t_182: u8 = 0u8;
let mut t_183: Big = Big::default();
let mut t_184: Big = Big::default();
let mut t_185: Big = Big::default();
let mut t_186: Big = Big::default();
let mut t_187: Big = Big::default();
let mut t_188: u64 = 0u64;
let mut t_189: Arc<str> = Arc::<str>::from("");
t_180 = __nm_blit(&*(Arc::<str>::from("0")));
t_181 = __nm_bofu(((__nm_sblen(&*(a0.clone()))) as u128));
if (((__nm_blt(t_180.clone(), __nm_blit(&*(Arc::<str>::from("0"))))) | (__nm_ble(t_181.clone(), t_180.clone())))) != 0 {
__nm_fail(&*(Arc::<str>::from("str.byteAt: index out of range")));
} else {
}
t_182 = __nm_sbat(&*(a0.clone()), ((__nm_btos(t_180.clone())) as u64));
t_183 = __nm_blit(&*(Arc::<str>::from("1")));
t_184 = __nm_bofu(((__nm_sblen(&*(a0.clone()))) as u128));
t_185 = __nm_blit(&*(Arc::<str>::from("1")));
t_186 = __nm_bsub(t_184.clone(), t_185.clone());
t_187 = __nm_bofu(((__nm_sblen(&*(a0.clone()))) as u128));
if (((__nm_blt(t_183.clone(), __nm_blit(&*(Arc::<str>::from("0"))))) | (((__nm_blt(t_186.clone(), __nm_blit(&*(Arc::<str>::from("0"))))) | (((__nm_blt(t_187.clone(), t_183.clone())) | (__nm_blt(__nm_bsub(t_187.clone(), t_183.clone()), t_186.clone())))))))) != 0 {
__nm_fail(&*(Arc::<str>::from("str.slice: range out of bounds")));
} else {
}
t_188 = (((__nm_btos(t_183.clone())) as u64)).wrapping_add(((__nm_btos(t_186.clone())) as u64));
if ((((((__nm_sbound(&*(a0.clone()), ((__nm_btos(t_183.clone())) as u64))) == (0u8)) as u8)) | ((((__nm_sbound(&*(a0.clone()), t_188)) == (0u8)) as u8)))) != 0 {
__nm_fail(&*(Arc::<str>::from("str.slice: not on character boundaries")));
} else {
}
t_189 = __nm_sslice(&*(a0.clone()), ((__nm_btos(t_183.clone())) as u64), ((__nm_btos(t_186.clone())) as u64));
return Teid_impl_Label { f0: t_182, f1: t_189.clone() };
}

pub fn k_eid_impl_vie_39(mut a0: Teid_impl_AppState) -> Teid_impl_Widget {
let mut v_190: Teid_impl_Ui = Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") };
let mut v_191: Teid_impl_Doc = Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 };
let mut v_192: Teid_impl_Session = Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 };
let mut v_193: i64 = 0i64;
let mut v_194: i64 = 0i64;
let mut v_195: Arc<str> = Arc::<str>::from("");
let mut v_196: Teid_type_ColorMode = Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) };
let mut v_197: u32 = 0u32;
let mut v_198: Arc<str> = Arc::<str>::from("");
let mut x_199: Arc<Vec<Teid_impl_Widget>> = Arc::new(Vec::new());
let mut t_200: Teid_impl_Widget = Teid_impl_Widget { v: Arc::new(__nm_Teid_impl_Widget::C0(Arc::<str>::from(""))) };
let mut x_201: Arc<Vec<Teid_impl_Widget>> = Arc::new(Vec::new());
let mut t_202: Teid_impl_Label = Teid_impl_Label { f0: 0u8, f1: Arc::<str>::from("") };
let mut t_203: Teid_impl_Widget = Teid_impl_Widget { v: Arc::new(__nm_Teid_impl_Widget::C0(Arc::<str>::from(""))) };
let mut x_204: Arc<Vec<Teid_impl_Widget>> = Arc::new(Vec::new());
let mut t_205: Teid_impl_Widget = Teid_impl_Widget { v: Arc::new(__nm_Teid_impl_Widget::C0(Arc::<str>::from(""))) };
let mut x_206: Arc<Vec<Teid_impl_Widget>> = Arc::new(Vec::new());
let mut t_207: Teid_impl_Label = Teid_impl_Label { f0: 0u8, f1: Arc::<str>::from("") };
let mut t_208: Teid_impl_Widget = Teid_impl_Widget { v: Arc::new(__nm_Teid_impl_Widget::C0(Arc::<str>::from(""))) };
let mut x_209: Arc<Vec<Teid_impl_Widget>> = Arc::new(Vec::new());
let mut t_210: Teid_impl_Widget = Teid_impl_Widget { v: Arc::new(__nm_Teid_impl_Widget::C0(Arc::<str>::from(""))) };
let mut x_211: Arc<Vec<Teid_impl_Widget>> = Arc::new(Vec::new());
let mut t_212: Teid_impl_Label = Teid_impl_Label { f0: 0u8, f1: Arc::<str>::from("") };
let mut t_213: Teid_impl_Widget = Teid_impl_Widget { v: Arc::new(__nm_Teid_impl_Widget::C0(Arc::<str>::from(""))) };
let mut x_214: Arc<Vec<Teid_impl_Widget>> = Arc::new(Vec::new());
let mut t_215: Teid_impl_Label = Teid_impl_Label { f0: 0u8, f1: Arc::<str>::from("") };
let mut t_217: Arc<str> = Arc::<str>::from("");
let mut t_218: Arc<str> = Arc::<str>::from("");
let mut t_219: Teid_impl_Widget = Teid_impl_Widget { v: Arc::new(__nm_Teid_impl_Widget::C0(Arc::<str>::from(""))) };
let mut x_220: Arc<Vec<Teid_impl_Widget>> = Arc::new(Vec::new());
let mut t_221: Teid_impl_Label = Teid_impl_Label { f0: 0u8, f1: Arc::<str>::from("") };
let mut t_222: Teid_impl_Widget = Teid_impl_Widget { v: Arc::new(__nm_Teid_impl_Widget::C0(Arc::<str>::from(""))) };
let mut x_223: Arc<Vec<Teid_impl_Widget>> = Arc::new(Vec::new());
v_190 = a0.f0.clone();
v_191 = a0.f1.clone();
v_192 = a0.f2.clone();
v_193 = v_190.f0.clone();
v_194 = v_190.f1.clone();
v_195 = v_190.f2.clone();
v_196 = v_190.f3.clone();
v_197 = v_190.f4.clone();
v_198 = v_190.f5.clone();
x_199 = Arc::new(Vec::<Teid_impl_Widget>::new());
t_200 = Teid_impl_Widget { v: Arc::new(__nm_Teid_impl_Widget::C0(Arc::<str>::from("Width in pixels (1 to 65535, at most 16777216 pixels in all)"))) };
x_201 = { let mut __t = x_199.clone(); let __v = t_200.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_202 = k_eid_impl_lab_27(Arc::<str>::from("Sprite width"));
t_203 = Teid_impl_Widget { v: Arc::new(__nm_Teid_impl_Widget::C2(1u32, t_202.clone(), v_193, (0u64 as i64), (70000u64 as i64))) };
x_204 = { let mut __t = x_201.clone(); let __v = t_203.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_205 = Teid_impl_Widget { v: Arc::new(__nm_Teid_impl_Widget::C0(Arc::<str>::from("Height in pixels"))) };
x_206 = { let mut __t = x_204.clone(); let __v = t_205.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_207 = k_eid_impl_lab_27(Arc::<str>::from("Sprite height"));
t_208 = Teid_impl_Widget { v: Arc::new(__nm_Teid_impl_Widget::C2(2u32, t_207.clone(), v_194, (0u64 as i64), (70000u64 as i64))) };
x_209 = { let mut __t = x_206.clone(); let __v = t_208.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_210 = Teid_impl_Widget { v: Arc::new(__nm_Teid_impl_Widget::C0(Arc::<str>::from("Name"))) };
x_211 = { let mut __t = x_209.clone(); let __v = t_210.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_212 = k_eid_impl_lab_27(Arc::<str>::from("Sprite name"));
t_213 = Teid_impl_Widget { v: Arc::new(__nm_Teid_impl_Widget::C3(3u32, t_212.clone(), v_195.clone())) };
x_214 = { let mut __t = x_211.clone(); let __v = t_213.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_215 = k_eid_impl_lab_27(Arc::<str>::from("Cycle colour mode"));
t_217 = k_eid_impl_mod_216(v_196.clone());
t_218 = __nm_cat(&*(Arc::<str>::from("Colour mode: ")), &*(t_217.clone()));
t_219 = Teid_impl_Widget { v: Arc::new(__nm_Teid_impl_Widget::C1(5u32, t_215.clone(), t_218.clone())) };
x_220 = { let mut __t = x_214.clone(); let __v = t_219.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_221 = k_eid_impl_lab_27(Arc::<str>::from("Create sprite"));
t_222 = Teid_impl_Widget { v: Arc::new(__nm_Teid_impl_Widget::C1(6u32, t_221.clone(), Arc::<str>::from("Create sprite"))) };
x_223 = { let mut __t = x_220.clone(); let __v = t_222.clone(); Arc::make_mut(&mut __t).push(__v); __t };
return Teid_impl_Widget { v: Arc::new(__nm_Teid_impl_Widget::C6(x_223.clone())) };
}

pub fn k_eid_impl_vie_43(mut a0: Teid_impl_AppState) -> Teid_impl_Widget {
let mut x_224: Teid_type_Palette = Teid_type_Palette { f0: Arc::new(Vec::new()) };
let mut x_226: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut x_227: Arc<Vec<Teid_impl_Widget>> = Arc::new(Vec::new());
let mut t_228: Teid_impl_Label = Teid_impl_Label { f0: 0u8, f1: Arc::<str>::from("") };
let mut t_229: Big = Big::default();
let mut t_230: Big = Big::default();
let mut t_231: Big = Big::default();
let mut t_232: u32 = 0u32;
let mut t_233: Teid_impl_Widget = Teid_impl_Widget { v: Arc::new(__nm_Teid_impl_Widget::C0(Arc::<str>::from(""))) };
let mut x_234: Arc<Vec<Teid_impl_Widget>> = Arc::new(Vec::new());
let mut t_236: Arc<str> = Arc::<str>::from("");
let mut t_237: Teid_impl_Widget = Teid_impl_Widget { v: Arc::new(__nm_Teid_impl_Widget::C0(Arc::<str>::from(""))) };
let mut x_238: Arc<Vec<Teid_impl_Widget>> = Arc::new(Vec::new());
let mut t_240: Arc<str> = Arc::<str>::from("");
let mut t_241: Teid_impl_Widget = Teid_impl_Widget { v: Arc::new(__nm_Teid_impl_Widget::C0(Arc::<str>::from(""))) };
let mut x_242: Arc<Vec<Teid_impl_Widget>> = Arc::new(Vec::new());
let mut v_243: Teid_impl_Ui = Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") };
let mut v_244: Teid_impl_Doc = Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 };
let mut v_245: Teid_impl_Session = Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 };
let mut v_246: i64 = 0i64;
let mut v_247: i64 = 0i64;
let mut v_248: Arc<str> = Arc::<str>::from("");
let mut v_249: Teid_type_ColorMode = Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) };
let mut v_250: u32 = 0u32;
let mut v_251: Arc<str> = Arc::<str>::from("");
let mut t_252: Teid_impl_Widget = Teid_impl_Widget { v: Arc::new(__nm_Teid_impl_Widget::C0(Arc::<str>::from(""))) };
let mut x_253: Arc<Vec<Teid_impl_Widget>> = Arc::new(Vec::new());
x_224 = k_eid_impl_app_151(a0.clone());
x_226 = k_eid_impl_pal_225(x_224.clone());
x_227 = Arc::new(Vec::<Teid_impl_Widget>::new());
t_228 = k_eid_impl_lab_27(Arc::<str>::from("Palette swatches"));
t_229 = __nm_bofu((((x_226.len() as u64)) as u128));
t_230 = __nm_blit(&*(Arc::<str>::from("8")));
if (__nm_beq(t_230.clone(), __nm_blit(&*(Arc::<str>::from("0"))))) != 0 {
__nm_fail(&*(Arc::<str>::from("division by zero")));
} else {
}
t_231 = __nm_bediv(t_229.clone(), t_230.clone());
if (((__nm_blt(t_231.clone(), __nm_blit(&*(Arc::<str>::from("0"))))) | (__nm_blt(__nm_blit(&*(Arc::<str>::from("4294967295"))), t_231.clone())))) != 0 {
__nm_fail(&*(Arc::<str>::from("u32 out of range")));
} else {
}
t_232 = ((__nm_btos(t_231.clone())) as u32);
t_233 = Teid_impl_Widget { v: Arc::new(__nm_Teid_impl_Widget::C4(4u32, t_228.clone(), 8u32, t_232, x_226.clone())) };
x_234 = { let mut __t = x_227.clone(); let __v = t_233.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_236 = k_eid_impl_app_235(a0.clone());
t_237 = Teid_impl_Widget { v: Arc::new(__nm_Teid_impl_Widget::C0(t_236.clone())) };
x_238 = { let mut __t = x_234.clone(); let __v = t_237.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_240 = k_eid_impl_app_239(a0.clone());
t_241 = Teid_impl_Widget { v: Arc::new(__nm_Teid_impl_Widget::C0(t_240.clone())) };
x_242 = { let mut __t = x_238.clone(); let __v = t_241.clone(); Arc::make_mut(&mut __t).push(__v); __t };
v_243 = a0.f0.clone();
v_244 = a0.f1.clone();
v_245 = a0.f2.clone();
v_246 = v_243.f0.clone();
v_247 = v_243.f1.clone();
v_248 = v_243.f2.clone();
v_249 = v_243.f3.clone();
v_250 = v_243.f4.clone();
v_251 = v_243.f5.clone();
t_252 = Teid_impl_Widget { v: Arc::new(__nm_Teid_impl_Widget::C0(v_251.clone())) };
x_253 = { let mut __t = x_242.clone(); let __v = t_252.clone(); Arc::make_mut(&mut __t).push(__v); __t };
return Teid_impl_Widget { v: Arc::new(__nm_Teid_impl_Widget::C6(x_253.clone())) };
}

pub fn k_eid_ui_statu_47(mut a0: Teid_impl_AppState) -> Arc<str> {
let mut t_255: u8 = 0u8;
let mut t_257: u8 = 0u8;
let mut t_259: u8 = 0u8;
let mut r_260: Arc<str> = Arc::<str>::from("");
let mut r_261: Arc<str> = Arc::<str>::from("");
let mut r_262: Arc<str> = Arc::<str>::from("");
t_255 = k_eid_impl_sta_254(a0.clone());
if (t_255) != 0 {
r_262 = Arc::<str>::from("Quitting\u{2026}");
} else {
t_257 = k_eid_impl_sta_256(a0.clone());
if (t_257) != 0 {
r_261 = Arc::<str>::from("Saving\u{2026}");
} else {
t_259 = k_eid_impl_sta_258(a0.clone());
if (t_259) != 0 {
r_260 = Arc::<str>::from("Unsaved changes");
} else {
r_260 = Arc::<str>::from("Ready");
}
r_261 = r_260.clone();
}
r_262 = r_261.clone();
}
return r_262.clone();
}

pub fn k_eid_impl_st__51(mut a0: Teid_impl_AppState) -> Teid_impl_Session {
let mut v_263: Teid_impl_Ui = Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") };
let mut v_264: Teid_impl_Doc = Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 };
let mut v_265: Teid_impl_Session = Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 };
v_263 = a0.f0.clone();
v_264 = a0.f1.clone();
v_265 = a0.f2.clone();
return v_265.clone();
}

pub fn lam_268(mut cp_271: Teid_Option_2, mut a0: Teid_impl_Timer) -> Teid_Option_2 {
let mut v_269: Arc<str> = Arc::<str>::from("");
let mut v_270: u64 = 0u64;
let mut v_272: u64 = 0u64;
let mut t_273: u8 = 0u8;
let mut r_274: Teid_Option_2 = Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) };
let mut r_275: Teid_Option_2 = Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) };
v_269 = a0.f0.clone();
v_270 = a0.f1.clone();
{ let __nm_s = cp_271.clone();
match &*__nm_s.v {
__nm_Teid_Option_2::C0 => {
r_275 = Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C1(v_270)) };
}
__nm_Teid_Option_2::C1(__f0) => {
v_272 = __f0.clone();
t_273 = (((v_270) < (v_272)) as u8);
if (t_273) != 0 {
r_274 = Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C1(v_270)) };
} else {
r_274 = cp_271.clone();
}
r_275 = r_274.clone();
}
_ => {
__nm_trap();
}
}
}
return r_275.clone();
}

pub fn lam_267(mut a0: Teid_Option_2) -> Arc<dyn Fn(Teid_impl_Timer) -> Teid_Option_2> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: Teid_impl_Timer| -> Teid_Option_2 { lam_268(__c0.clone(), _a0) }) as Arc<dyn Fn(Teid_impl_Timer) -> Teid_Option_2>) };
}

pub fn k_eid_impl_tim_53(mut a0: Arc<Vec<Teid_impl_Timer>>) -> Teid_Option_2 {
let mut t_266: Teid_Option_2 = Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) };
let mut t_276: Arc<dyn Fn(Teid_Option_2) -> Arc<dyn Fn(Teid_impl_Timer) -> Teid_Option_2>> = (Arc::new(|_p0: Teid_Option_2| -> Arc<dyn Fn(Teid_impl_Timer) -> Teid_Option_2> { __nm_trap() }) as Arc<dyn Fn(Teid_Option_2) -> Arc<dyn Fn(Teid_impl_Timer) -> Teid_Option_2>>);
let mut t_277: Teid_Option_2 = Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) };
let mut t_278: Arc<dyn Fn(Teid_impl_Timer) -> Teid_Option_2> = (Arc::new(|_p0: Teid_impl_Timer| -> Teid_Option_2 { __nm_trap() }) as Arc<dyn Fn(Teid_impl_Timer) -> Teid_Option_2>);
let mut t_279: u64 = 0u64;
let mut t_280: u64 = 0u64;
t_266 = Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) };
t_276 = { (Arc::new(move |_a0: Teid_Option_2| -> Arc<dyn Fn(Teid_impl_Timer) -> Teid_Option_2> { lam_267(_a0) }) as Arc<dyn Fn(Teid_Option_2) -> Arc<dyn Fn(Teid_impl_Timer) -> Teid_Option_2>>) };
t_277 = t_266.clone();
t_279 = 0u64;
t_280 = (a0.len() as u64);
'l_L_281: loop {
if ((((t_279) >= (t_280)) as u8)) != 0 {
break 'l_L_281;
} else {
}
t_278 = (&*(t_276.clone()))(t_277.clone());
t_277 = (&*(t_278.clone()))(a0[__nm_ix(t_279)].clone());
t_279 = (t_279).wrapping_add(1u64);
}
return t_277.clone();
}

pub fn k_eid_impl_ses_54(mut a0: Teid_impl_Session) -> Arc<Vec<Teid_impl_Timer>> {
let mut v_282: Arc<Vec<Teid_impl_Timer>> = Arc::new(Vec::new());
let mut v_283: Arc<Vec<Teid_impl_Flight>> = Arc::new(Vec::new());
let mut v_284: Teid_Option_2 = Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) };
let mut v_285: u64 = 0u64;
let mut v_286: u8 = 0u8;
v_282 = a0.f0.clone();
v_283 = a0.f1.clone();
v_284 = a0.f2.clone();
v_285 = a0.f3.clone();
v_286 = a0.f4.clone();
return v_282.clone();
}

pub fn lam_287(mut cp_288: Teid_Option_2, mut a0: Teid_Option_2) -> u8 {
let mut v_289: u64 = 0u64;
let mut r_290: u8 = 0u8;
let mut v_291: u64 = 0u64;
let mut v_292: u64 = 0u64;
let mut r_293: u8 = 0u8;
let mut r_294: u8 = 0u8;
{ let __nm_s = cp_288.clone();
match &*__nm_s.v {
__nm_Teid_Option_2::C0 => {
{ let __nm_s = a0.clone();
match &*__nm_s.v {
__nm_Teid_Option_2::C0 => {
r_290 = 1u8;
}
__nm_Teid_Option_2::C1(__f0) => {
v_289 = __f0.clone();
r_290 = 0u8;
}
_ => {
__nm_trap();
}
}
}
r_294 = r_290;
}
__nm_Teid_Option_2::C1(__f0) => {
v_291 = __f0.clone();
{ let __nm_s = a0.clone();
match &*__nm_s.v {
__nm_Teid_Option_2::C0 => {
r_293 = 0u8;
}
__nm_Teid_Option_2::C1(__f0) => {
v_292 = __f0.clone();
r_293 = (((v_291) == (v_292)) as u8);
}
_ => {
__nm_trap();
}
}
}
r_294 = r_293;
}
_ => {
__nm_trap();
}
}
}
return r_294;
}

pub fn k_eid_impl_opt_57(mut a0: Teid_Option_2) -> Arc<dyn Fn(Teid_Option_2) -> u8> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: Teid_Option_2| -> u8 { lam_287(__c0.clone(), _a0) }) as Arc<dyn Fn(Teid_Option_2) -> u8>) };
}

pub fn k_eid_impl_ses_59(mut a0: Teid_impl_Session) -> Teid_Option_2 {
let mut v_295: Arc<Vec<Teid_impl_Timer>> = Arc::new(Vec::new());
let mut v_296: Arc<Vec<Teid_impl_Flight>> = Arc::new(Vec::new());
let mut v_297: Teid_Option_2 = Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) };
let mut v_298: u64 = 0u64;
let mut v_299: u8 = 0u8;
v_295 = a0.f0.clone();
v_296 = a0.f1.clone();
v_297 = a0.f2.clone();
v_298 = a0.f3.clone();
v_299 = a0.f4.clone();
return v_297.clone();
}

pub fn lam_300(mut cp_301: Teid_impl_AppState, mut a0: Teid_impl_Session) -> Teid_impl_AppState {
let mut v_302: Teid_impl_Ui = Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") };
let mut v_303: Teid_impl_Doc = Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 };
let mut v_304: Teid_impl_Session = Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 };
v_302 = cp_301.f0.clone();
v_303 = cp_301.f1.clone();
v_304 = cp_301.f2.clone();
return Teid_impl_AppState { f2: a0.clone(), ..cp_301.clone() };
}

pub fn k_eid_impl_st__62(mut a0: Teid_impl_AppState) -> Arc<dyn Fn(Teid_impl_Session) -> Teid_impl_AppState> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: Teid_impl_Session| -> Teid_impl_AppState { lam_300(__c0.clone(), _a0) }) as Arc<dyn Fn(Teid_impl_Session) -> Teid_impl_AppState>) };
}

pub fn lam_305(mut cp_306: Teid_impl_Session, mut a0: Teid_Option_2) -> Teid_impl_Session {
let mut v_307: Arc<Vec<Teid_impl_Timer>> = Arc::new(Vec::new());
let mut v_308: Arc<Vec<Teid_impl_Flight>> = Arc::new(Vec::new());
let mut v_309: Teid_Option_2 = Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) };
let mut v_310: u64 = 0u64;
let mut v_311: u8 = 0u8;
v_307 = cp_306.f0.clone();
v_308 = cp_306.f1.clone();
v_309 = cp_306.f2.clone();
v_310 = cp_306.f3.clone();
v_311 = cp_306.f4.clone();
return Teid_impl_Session { f2: a0.clone(), ..cp_306.clone() };
}

pub fn k_eid_impl_ses_64(mut a0: Teid_impl_Session) -> Arc<dyn Fn(Teid_Option_2) -> Teid_impl_Session> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: Teid_Option_2| -> Teid_impl_Session { lam_305(__c0.clone(), _a0) }) as Arc<dyn Fn(Teid_Option_2) -> Teid_impl_Session>) };
}

pub fn k_eid_impl_out_76(mut a0: Teid_impl_AppState) -> Teid_impl_Out {
let mut t_312: Arc<Vec<Teid_impl_Command>> = Arc::new(Vec::new());
t_312 = Arc::new(Vec::<Teid_impl_Command>::new());
return Teid_impl_Out { f0: a0.clone(), f1: t_312.clone() };
}

pub fn lam_313(mut cp_314: Teid_impl_AppState, mut a0: Teid_impl_Ui) -> Teid_impl_AppState {
let mut v_315: Teid_impl_Ui = Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") };
let mut v_316: Teid_impl_Doc = Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 };
let mut v_317: Teid_impl_Session = Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 };
v_315 = cp_314.f0.clone();
v_316 = cp_314.f1.clone();
v_317 = cp_314.f2.clone();
return Teid_impl_AppState { f0: a0.clone(), ..cp_314.clone() };
}

pub fn k_eid_impl_st__77(mut a0: Teid_impl_AppState) -> Arc<dyn Fn(Teid_impl_Ui) -> Teid_impl_AppState> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: Teid_impl_Ui| -> Teid_impl_AppState { lam_313(__c0.clone(), _a0) }) as Arc<dyn Fn(Teid_impl_Ui) -> Teid_impl_AppState>) };
}

pub fn lam_318(mut cp_319: Teid_impl_Ui, mut a0: Teid_type_ColorMode) -> Teid_impl_Ui {
let mut v_320: i64 = 0i64;
let mut v_321: i64 = 0i64;
let mut v_322: Arc<str> = Arc::<str>::from("");
let mut v_323: Teid_type_ColorMode = Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) };
let mut v_324: u32 = 0u32;
let mut v_325: Arc<str> = Arc::<str>::from("");
v_320 = cp_319.f0.clone();
v_321 = cp_319.f1.clone();
v_322 = cp_319.f2.clone();
v_323 = cp_319.f3.clone();
v_324 = cp_319.f4.clone();
v_325 = cp_319.f5.clone();
return Teid_impl_Ui { f3: a0.clone(), ..cp_319.clone() };
}

pub fn k_eid_impl_ui__80(mut a0: Teid_impl_Ui) -> Arc<dyn Fn(Teid_type_ColorMode) -> Teid_impl_Ui> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: Teid_type_ColorMode| -> Teid_impl_Ui { lam_318(__c0.clone(), _a0) }) as Arc<dyn Fn(Teid_type_ColorMode) -> Teid_impl_Ui>) };
}

pub fn k_eid_impl_st__81(mut a0: Teid_impl_AppState) -> Teid_impl_Ui {
let mut v_326: Teid_impl_Ui = Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") };
let mut v_327: Teid_impl_Doc = Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 };
let mut v_328: Teid_impl_Session = Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 };
v_326 = a0.f0.clone();
v_327 = a0.f1.clone();
v_328 = a0.f2.clone();
return v_326.clone();
}

pub fn k_eid_impl_mod_84(mut a0: Teid_type_ColorMode) -> Teid_type_ColorMode {
let mut t_329: Teid_type_PaletteIndex = Teid_type_PaletteIndex { f0: 0u8 };
let mut v_330: Teid_type_PaletteIndex = Teid_type_PaletteIndex { f0: 0u8 };
let mut r_331: Teid_type_ColorMode = Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) };
{ let __nm_s = a0.clone();
match &*__nm_s.v {
__nm_Teid_type_ColorMode::C0 => {
r_331 = Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C1) };
}
__nm_Teid_type_ColorMode::C1 => {
t_329 = Teid_type_PaletteIndex { f0: 0u8 };
r_331 = Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C2(t_329.clone())) };
}
__nm_Teid_type_ColorMode::C2(__f0) => {
v_330 = __f0.clone();
r_331 = Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) };
}
_ => {
__nm_trap();
}
}
}
return r_331.clone();
}

pub fn k_eid_impl_ui__85(mut a0: Teid_impl_Ui) -> Teid_type_ColorMode {
let mut v_332: i64 = 0i64;
let mut v_333: i64 = 0i64;
let mut v_334: Arc<str> = Arc::<str>::from("");
let mut v_335: Teid_type_ColorMode = Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) };
let mut v_336: u32 = 0u32;
let mut v_337: Arc<str> = Arc::<str>::from("");
v_332 = a0.f0.clone();
v_333 = a0.f1.clone();
v_334 = a0.f2.clone();
v_335 = a0.f3.clone();
v_336 = a0.f4.clone();
v_337 = a0.f5.clone();
return v_335.clone();
}

#[derive(Clone)]
pub struct Teid_impl_SpriteSize {
pub f0: Big,
pub f1: Big,
}

#[derive(Clone)]
pub enum __nm_Teid_Result_353 {
C0(Teid_impl_SpriteSize),
C1(Arc<str>),
}
#[derive(Clone)]
pub struct Teid_Result_353 { pub v: Arc<__nm_Teid_Result_353> }

pub fn lam_338(mut cp_339: Teid_impl_AppState, mut a0: u64) -> Teid_impl_Out {
let mut x_340: Teid_impl_Ui = Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") };
let mut t_344: Teid_impl_Doc = Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 };
let mut t_345: Arc<Vec<Teid_impl_Counter>> = Arc::new(Vec::new());
let mut t_346: Arc<dyn Fn(u64) -> u64> = (Arc::new(|_p0: u64| -> u64 { __nm_trap() }) as Arc<dyn Fn(u64) -> u64>);
let mut x_347: u64 = 0u64;
let mut t_350: i64 = 0i64;
let mut t_351: Big = Big::default();
let mut t_352: Arc<dyn Fn(Big) -> Teid_Result_353> = (Arc::new(|_p0: Big| -> Teid_Result_353 { __nm_trap() }) as Arc<dyn Fn(Big) -> Teid_Result_353>);
let mut t_355: i64 = 0i64;
let mut t_356: Big = Big::default();
let mut t_357: Teid_Result_353 = Teid_Result_353 { v: Arc::new(__nm_Teid_Result_353::C0(Teid_impl_SpriteSize { f0: Big::default(), f1: Big::default() })) };
let mut v_358: Teid_impl_SpriteSize = Teid_impl_SpriteSize { f0: Big::default(), f1: Big::default() };
let mut t_361: Arc<str> = Arc::<str>::from("");
let mut t_362: u8 = 0u8;
let mut t_363: u8 = 0u8;
let mut t_365: Arc<dyn Fn(Arc<str>) -> Teid_impl_Out> = (Arc::new(|_p0: Arc<str>| -> Teid_impl_Out { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Teid_impl_Out>);
let mut t_367: u8 = 0u8;
let mut t_368: Arc<dyn Fn(Arc<str>) -> Teid_impl_Out> = (Arc::new(|_p0: Arc<str>| -> Teid_impl_Out { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Teid_impl_Out>);
let mut t_370: Arc<dyn Fn(u64) -> Arc<dyn Fn(u64) -> Teid_impl_Out>> = (Arc::new(|_p0: u64| -> Arc<dyn Fn(u64) -> Teid_impl_Out> { __nm_trap() }) as Arc<dyn Fn(u64) -> Arc<dyn Fn(u64) -> Teid_impl_Out>>);
let mut t_371: Arc<dyn Fn(u64) -> Teid_impl_Out> = (Arc::new(|_p0: u64| -> Teid_impl_Out { __nm_trap() }) as Arc<dyn Fn(u64) -> Teid_impl_Out>);
let mut r_372: Teid_impl_Out = Teid_impl_Out { f0: Teid_impl_AppState { f0: Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") }, f1: Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 }, f2: Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 } }, f1: Arc::new(Vec::new()) };
let mut r_373: Teid_impl_Out = Teid_impl_Out { f0: Teid_impl_AppState { f0: Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") }, f1: Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 }, f2: Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 } }, f1: Arc::new(Vec::new()) };
let mut v_374: Arc<str> = Arc::<str>::from("");
let mut t_375: Arc<dyn Fn(Arc<str>) -> Teid_impl_Out> = (Arc::new(|_p0: Arc<str>| -> Teid_impl_Out { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Teid_impl_Out>);
let mut r_376: Teid_impl_Out = Teid_impl_Out { f0: Teid_impl_AppState { f0: Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") }, f1: Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 }, f2: Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 } }, f1: Arc::new(Vec::new()) };
x_340 = k_eid_impl_st__81(cp_339.clone());
t_344 = k_eid_impl_st__343(cp_339.clone());
t_345 = k_eid_impl_doc_342(t_344.clone());
t_346 = k_eid_impl_cou_341(t_345.clone());
x_347 = (&*(t_346.clone()))(1u64);
t_350 = k_eid_impl_ui__349(x_340.clone());
t_351 = __nm_bofs(((t_350) as i128));
t_352 = k_eid_cmd_spri_348(t_351.clone());
t_355 = k_eid_impl_ui__354(x_340.clone());
t_356 = __nm_bofs(((t_355) as i128));
t_357 = (&*(t_352.clone()))(t_356.clone());
{ let __nm_s = t_357.clone();
match &*__nm_s.v {
__nm_Teid_Result_353::C0(__f0) => {
v_358 = __f0.clone();
t_361 = k_eid_impl_ui__360(x_340.clone());
t_362 = k_eid_impl_nam_359(t_361.clone());
t_363 = ((t_362) ^ (1u8));
if (t_363) != 0 {
t_365 = k_eid_impl_app_364(cp_339.clone());
r_373 = (&*(t_365.clone()))(Arc::<str>::from("sprite.invalid_name"));
} else {
t_367 = k_eid_impl_ids_366(x_347);
if (t_367) != 0 {
t_368 = k_eid_impl_app_364(cp_339.clone());
r_372 = (&*(t_368.clone()))(Arc::<str>::from("validate.id_exhausted"));
} else {
t_370 = k_eid_impl_app_369(cp_339.clone());
t_371 = (&*(t_370.clone()))(a0);
r_372 = (&*(t_371.clone()))(x_347);
}
r_373 = r_372.clone();
}
r_376 = r_373.clone();
}
__nm_Teid_Result_353::C1(__f0) => {
v_374 = __f0.clone();
t_375 = k_eid_impl_app_364(cp_339.clone());
r_376 = (&*(t_375.clone()))(v_374.clone());
}
_ => {
__nm_trap();
}
}
}
return r_376.clone();
}

pub fn k_eid_impl_app_92(mut a0: Teid_impl_AppState) -> Arc<dyn Fn(u64) -> Teid_impl_Out> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: u64| -> Teid_impl_Out { lam_338(__c0.clone(), _a0) }) as Arc<dyn Fn(u64) -> Teid_impl_Out>) };
}

pub fn lam_377(mut cp_378: Teid_impl_Ui, mut a0: i64) -> Teid_impl_Ui {
let mut v_379: i64 = 0i64;
let mut v_380: i64 = 0i64;
let mut v_381: Arc<str> = Arc::<str>::from("");
let mut v_382: Teid_type_ColorMode = Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) };
let mut v_383: u32 = 0u32;
let mut v_384: Arc<str> = Arc::<str>::from("");
v_379 = cp_378.f0.clone();
v_380 = cp_378.f1.clone();
v_381 = cp_378.f2.clone();
v_382 = cp_378.f3.clone();
v_383 = cp_378.f4.clone();
v_384 = cp_378.f5.clone();
return Teid_impl_Ui { f0: a0, ..cp_378.clone() };
}

pub fn k_eid_impl_ui__101(mut a0: Teid_impl_Ui) -> Arc<dyn Fn(i64) -> Teid_impl_Ui> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: i64| -> Teid_impl_Ui { lam_377(__c0.clone(), _a0) }) as Arc<dyn Fn(i64) -> Teid_impl_Ui>) };
}

pub fn lam_385(mut cp_386: Teid_impl_Ui, mut a0: i64) -> Teid_impl_Ui {
let mut v_387: i64 = 0i64;
let mut v_388: i64 = 0i64;
let mut v_389: Arc<str> = Arc::<str>::from("");
let mut v_390: Teid_type_ColorMode = Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) };
let mut v_391: u32 = 0u32;
let mut v_392: Arc<str> = Arc::<str>::from("");
v_387 = cp_386.f0.clone();
v_388 = cp_386.f1.clone();
v_389 = cp_386.f2.clone();
v_390 = cp_386.f3.clone();
v_391 = cp_386.f4.clone();
v_392 = cp_386.f5.clone();
return Teid_impl_Ui { f1: a0, ..cp_386.clone() };
}

pub fn k_eid_impl_ui__108(mut a0: Teid_impl_Ui) -> Arc<dyn Fn(i64) -> Teid_impl_Ui> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: i64| -> Teid_impl_Ui { lam_385(__c0.clone(), _a0) }) as Arc<dyn Fn(i64) -> Teid_impl_Ui>) };
}

pub fn lam_393(mut cp_394: Teid_impl_Ui, mut a0: Arc<str>) -> Teid_impl_Ui {
let mut v_395: i64 = 0i64;
let mut v_396: i64 = 0i64;
let mut v_397: Arc<str> = Arc::<str>::from("");
let mut v_398: Teid_type_ColorMode = Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) };
let mut v_399: u32 = 0u32;
let mut v_400: Arc<str> = Arc::<str>::from("");
v_395 = cp_394.f0.clone();
v_396 = cp_394.f1.clone();
v_397 = cp_394.f2.clone();
v_398 = cp_394.f3.clone();
v_399 = cp_394.f4.clone();
v_400 = cp_394.f5.clone();
return Teid_impl_Ui { f2: a0.clone(), ..cp_394.clone() };
}

pub fn k_eid_impl_ui__119(mut a0: Teid_impl_Ui) -> Arc<dyn Fn(Arc<str>) -> Teid_impl_Ui> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: Arc<str>| -> Teid_impl_Ui { lam_393(__c0.clone(), _a0) }) as Arc<dyn Fn(Arc<str>) -> Teid_impl_Ui>) };
}

pub fn lam_401(mut cp_402: Teid_impl_Out, mut a0: Teid_impl_Command) -> Teid_impl_Out {
let mut v_403: Teid_impl_AppState = Teid_impl_AppState { f0: Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") }, f1: Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 }, f2: Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 } };
let mut v_404: Arc<Vec<Teid_impl_Command>> = Arc::new(Vec::new());
let mut t_405: Arc<Vec<Teid_impl_Command>> = Arc::new(Vec::new());
v_403 = cp_402.f0.clone();
v_404 = cp_402.f1.clone();
t_405 = { let mut __t = v_404.clone(); let __v = a0.clone(); Arc::make_mut(&mut __t).push(__v); __t };
return Teid_impl_Out { f1: t_405.clone(), ..cp_402.clone() };
}

pub fn k_eid_impl_out_129(mut a0: Teid_impl_Out) -> Arc<dyn Fn(Teid_impl_Command) -> Teid_impl_Out> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: Teid_impl_Command| -> Teid_impl_Out { lam_401(__c0.clone(), _a0) }) as Arc<dyn Fn(Teid_impl_Command) -> Teid_impl_Out>) };
}

pub fn lam_406(mut cp_407: Teid_impl_Session, mut a0: u8) -> Teid_impl_Session {
let mut v_408: Arc<Vec<Teid_impl_Timer>> = Arc::new(Vec::new());
let mut v_409: Arc<Vec<Teid_impl_Flight>> = Arc::new(Vec::new());
let mut v_410: Teid_Option_2 = Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) };
let mut v_411: u64 = 0u64;
let mut v_412: u8 = 0u8;
v_408 = cp_407.f0.clone();
v_409 = cp_407.f1.clone();
v_410 = cp_407.f2.clone();
v_411 = cp_407.f3.clone();
v_412 = cp_407.f4.clone();
return Teid_impl_Session { f4: a0, ..cp_407.clone() };
}

pub fn k_eid_impl_ses_131(mut a0: Teid_impl_Session) -> Arc<dyn Fn(u8) -> Teid_impl_Session> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: u8| -> Teid_impl_Session { lam_406(__c0.clone(), _a0) }) as Arc<dyn Fn(u8) -> Teid_impl_Session>) };
}

pub fn k_eid_impl_pal_150(mut a0: Teid_type_Palette) -> Arc<Vec<Teid_type_PaletteEntry>> {
let mut v_413: Arc<Vec<Teid_type_PaletteEntry>> = Arc::new(Vec::new());
v_413 = a0.f0.clone();
return v_413.clone();
}

pub fn k_eid_impl_app_151(mut a0: Teid_impl_AppState) -> Teid_type_Palette {
let mut v_414: Teid_impl_Ui = Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") };
let mut v_415: Teid_impl_Doc = Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 };
let mut v_416: Teid_impl_Session = Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 };
let mut v_417: i64 = 0i64;
let mut v_418: i64 = 0i64;
let mut v_419: Arc<str> = Arc::<str>::from("");
let mut v_420: Teid_type_ColorMode = Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) };
let mut v_421: u32 = 0u32;
let mut v_422: Arc<str> = Arc::<str>::from("");
let mut v_423: Arc<Vec<Teid_impl_Sprite>> = Arc::new(Vec::new());
let mut v_424: Arc<Vec<Teid_impl_Counter>> = Arc::new(Vec::new());
let mut v_425: u8 = 0u8;
let mut x_426: Big = Big::default();
let mut t_427: Big = Big::default();
let mut t_428: u8 = 0u8;
let mut t_430: Big = Big::default();
let mut t_431: Big = Big::default();
let mut t_432: Big = Big::default();
let mut t_433: Teid_impl_Sprite = Teid_impl_Sprite { f0: 0u64, f1: 0u64, f2: 0u64, f3: Arc::<str>::from(""), f4: Big::default(), f5: Big::default(), f6: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f7: Teid_type_Palette { f0: Arc::new(Vec::new()) } };
let mut v_434: u64 = 0u64;
let mut v_435: u64 = 0u64;
let mut v_436: u64 = 0u64;
let mut v_437: Arc<str> = Arc::<str>::from("");
let mut v_438: Big = Big::default();
let mut v_439: Big = Big::default();
let mut v_440: Teid_type_ColorMode = Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) };
let mut v_441: Teid_type_Palette = Teid_type_Palette { f0: Arc::new(Vec::new()) };
let mut r_442: Teid_type_Palette = Teid_type_Palette { f0: Arc::new(Vec::new()) };
v_414 = a0.f0.clone();
v_415 = a0.f1.clone();
v_416 = a0.f2.clone();
v_417 = v_414.f0.clone();
v_418 = v_414.f1.clone();
v_419 = v_414.f2.clone();
v_420 = v_414.f3.clone();
v_421 = v_414.f4.clone();
v_422 = v_414.f5.clone();
v_423 = v_415.f0.clone();
v_424 = v_415.f1.clone();
v_425 = v_415.f2.clone();
x_426 = __nm_bofu((((v_423.len() as u64)) as u128));
t_427 = __nm_blit(&*(Arc::<str>::from("0")));
t_428 = __nm_beq(x_426.clone(), t_427.clone());
if (t_428) != 0 {
r_442 = k_eid_impl_pal_429(v_420.clone());
} else {
t_430 = __nm_blit(&*(Arc::<str>::from("1")));
t_431 = __nm_bsub(x_426.clone(), t_430.clone());
t_432 = __nm_bofu((((v_423.len() as u64)) as u128));
if (((__nm_blt(t_431.clone(), __nm_blit(&*(Arc::<str>::from("0"))))) | (__nm_ble(t_432.clone(), t_431.clone())))) != 0 {
__nm_fail(&*(Arc::<str>::from("array: out of bounds")));
} else {
}
t_433 = v_423[__nm_ix(((__nm_btos(t_431.clone())) as u64))].clone();
v_434 = t_433.f0.clone();
v_435 = t_433.f1.clone();
v_436 = t_433.f2.clone();
v_437 = t_433.f3.clone();
v_438 = t_433.f4.clone();
v_439 = t_433.f5.clone();
v_440 = t_433.f6.clone();
v_441 = t_433.f7.clone();
r_442 = v_441.clone();
}
return r_442.clone();
}

pub fn lam_443(mut cp_444: Teid_impl_Ui, mut a0: u32) -> Teid_impl_Ui {
let mut v_445: i64 = 0i64;
let mut v_446: i64 = 0i64;
let mut v_447: Arc<str> = Arc::<str>::from("");
let mut v_448: Teid_type_ColorMode = Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) };
let mut v_449: u32 = 0u32;
let mut v_450: Arc<str> = Arc::<str>::from("");
v_445 = cp_444.f0.clone();
v_446 = cp_444.f1.clone();
v_447 = cp_444.f2.clone();
v_448 = cp_444.f3.clone();
v_449 = cp_444.f4.clone();
v_450 = cp_444.f5.clone();
return Teid_impl_Ui { f4: a0, ..cp_444.clone() };
}

pub fn k_eid_impl_ui__157(mut a0: Teid_impl_Ui) -> Arc<dyn Fn(u32) -> Teid_impl_Ui> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: u32| -> Teid_impl_Ui { lam_443(__c0.clone(), _a0) }) as Arc<dyn Fn(u32) -> Teid_impl_Ui>) };
}

pub fn lam_451(mut cp_452: Teid_impl_AppState, mut a0: u64) -> Teid_impl_Out {
let mut x_453: Teid_impl_Session = Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 };
let mut t_455: Arc<Vec<Teid_impl_Timer>> = Arc::new(Vec::new());
let mut t_456: Arc<dyn Fn(u64) -> u8> = (Arc::new(|_p0: u64| -> u8 { __nm_trap() }) as Arc<dyn Fn(u64) -> u8>);
let mut t_457: u8 = 0u8;
let mut t_458: u8 = 0u8;
let mut x_460: u64 = 0u64;
let mut t_463: Arc<dyn Fn(Arc<Vec<Teid_impl_Timer>>) -> Teid_impl_Session> = (Arc::new(|_p0: Arc<Vec<Teid_impl_Timer>>| -> Teid_impl_Session { __nm_trap() }) as Arc<dyn Fn(Arc<Vec<Teid_impl_Timer>>) -> Teid_impl_Session>);
let mut t_465: Arc<Vec<Teid_impl_Timer>> = Arc::new(Vec::new());
let mut t_466: Arc<dyn Fn(u64) -> Arc<Vec<Teid_impl_Timer>>> = (Arc::new(|_p0: u64| -> Arc<Vec<Teid_impl_Timer>> { __nm_trap() }) as Arc<dyn Fn(u64) -> Arc<Vec<Teid_impl_Timer>>>);
let mut t_467: Arc<Vec<Teid_impl_Timer>> = Arc::new(Vec::new());
let mut t_468: Teid_impl_Session = Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 };
let mut t_469: Arc<dyn Fn(Arc<Vec<Teid_impl_Flight>>) -> Teid_impl_Session> = (Arc::new(|_p0: Arc<Vec<Teid_impl_Flight>>| -> Teid_impl_Session { __nm_trap() }) as Arc<dyn Fn(Arc<Vec<Teid_impl_Flight>>) -> Teid_impl_Session>);
let mut t_470: Arc<Vec<Teid_impl_Flight>> = Arc::new(Vec::new());
let mut t_471: Teid_impl_EffKind = Teid_impl_EffKind { v: Arc::new(__nm_Teid_impl_EffKind::C0) };
let mut t_472: Teid_impl_Flight = Teid_impl_Flight { f0: 0u64, f1: Teid_impl_EffKind { v: Arc::new(__nm_Teid_impl_EffKind::C0) } };
let mut t_473: Arc<Vec<Teid_impl_Flight>> = Arc::new(Vec::new());
let mut t_474: Teid_impl_Session = Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 };
let mut t_475: Arc<dyn Fn(u64) -> Teid_impl_Session> = (Arc::new(|_p0: u64| -> Teid_impl_Session { __nm_trap() }) as Arc<dyn Fn(u64) -> Teid_impl_Session>);
let mut t_476: u64 = 0u64;
let mut x_477: Teid_impl_Session = Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 };
let mut t_478: Arc<dyn Fn(Teid_impl_Session) -> Teid_impl_AppState> = (Arc::new(|_p0: Teid_impl_Session| -> Teid_impl_AppState { __nm_trap() }) as Arc<dyn Fn(Teid_impl_Session) -> Teid_impl_AppState>);
let mut t_479: Teid_impl_AppState = Teid_impl_AppState { f0: Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") }, f1: Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 }, f2: Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 } };
let mut t_480: Teid_impl_Out = Teid_impl_Out { f0: Teid_impl_AppState { f0: Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") }, f1: Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 }, f2: Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 } }, f1: Arc::new(Vec::new()) };
let mut t_481: Arc<dyn Fn(Teid_impl_Command) -> Teid_impl_Out> = (Arc::new(|_p0: Teid_impl_Command| -> Teid_impl_Out { __nm_trap() }) as Arc<dyn Fn(Teid_impl_Command) -> Teid_impl_Out>);
let mut t_482: Teid_impl_Command = Teid_impl_Command { v: Arc::new(__nm_Teid_impl_Command::C0(Arc::<str>::from(""))) };
let mut r_483: Teid_impl_Out = Teid_impl_Out { f0: Teid_impl_AppState { f0: Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") }, f1: Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 }, f2: Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 } }, f1: Arc::new(Vec::new()) };
x_453 = k_eid_impl_st__51(cp_452.clone());
t_455 = k_eid_impl_ses_54(x_453.clone());
t_456 = k_eid_impl_tim_454(t_455.clone());
t_457 = (&*(t_456.clone()))(a0);
t_458 = ((t_457) ^ (1u8));
if (t_458) != 0 {
r_483 = k_eid_impl_out_76(cp_452.clone());
} else {
x_460 = k_eid_impl_ses_459(x_453.clone());
t_463 = k_eid_impl_ses_462(x_453.clone());
t_465 = k_eid_impl_ses_54(x_453.clone());
t_466 = k_eid_impl_tim_464(t_465.clone());
t_467 = (&*(t_466.clone()))(a0);
t_468 = (&*(t_463.clone()))(t_467.clone());
t_469 = k_eid_impl_ses_169(t_468.clone());
t_470 = k_eid_impl_ses_172(x_453.clone());
t_471 = Teid_impl_EffKind { v: Arc::new(__nm_Teid_impl_EffKind::C0) };
t_472 = Teid_impl_Flight { f0: x_460, f1: t_471.clone() };
t_473 = { let mut __t = t_470.clone(); let __v = t_472.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_474 = (&*(t_469.clone()))(t_473.clone());
t_475 = k_eid_impl_ses_461(t_474.clone());
t_476 = (x_460).wrapping_add(1u64);
x_477 = (&*(t_475.clone()))(t_476);
t_478 = k_eid_impl_st__62(cp_452.clone());
t_479 = (&*(t_478.clone()))(x_477.clone());
t_480 = k_eid_impl_out_76(t_479.clone());
t_481 = k_eid_impl_out_129(t_480.clone());
t_482 = Teid_impl_Command { v: Arc::new(__nm_Teid_impl_Command::C4(x_460, Arc::<str>::from("autosave"))) };
r_483 = (&*(t_481.clone()))(t_482.clone());
}
return r_483.clone();
}

pub fn k_eid_impl_app_164(mut a0: Teid_impl_AppState) -> Arc<dyn Fn(u64) -> Teid_impl_Out> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: u64| -> Teid_impl_Out { lam_451(__c0.clone(), _a0) }) as Arc<dyn Fn(u64) -> Teid_impl_Out>) };
}

pub fn lam_484(mut cp_485: Teid_impl_Session, mut a0: Arc<Vec<Teid_impl_Flight>>) -> Teid_impl_Session {
let mut v_486: Arc<Vec<Teid_impl_Timer>> = Arc::new(Vec::new());
let mut v_487: Arc<Vec<Teid_impl_Flight>> = Arc::new(Vec::new());
let mut v_488: Teid_Option_2 = Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) };
let mut v_489: u64 = 0u64;
let mut v_490: u8 = 0u8;
v_486 = cp_485.f0.clone();
v_487 = cp_485.f1.clone();
v_488 = cp_485.f2.clone();
v_489 = cp_485.f3.clone();
v_490 = cp_485.f4.clone();
return Teid_impl_Session { f1: a0.clone(), ..cp_485.clone() };
}

pub fn k_eid_impl_ses_169(mut a0: Teid_impl_Session) -> Arc<dyn Fn(Arc<Vec<Teid_impl_Flight>>) -> Teid_impl_Session> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: Arc<Vec<Teid_impl_Flight>>| -> Teid_impl_Session { lam_484(__c0.clone(), _a0) }) as Arc<dyn Fn(Arc<Vec<Teid_impl_Flight>>) -> Teid_impl_Session>) };
}

pub fn lam_495(mut cp_498: u64, mut cp_500: Arc<Vec<Teid_impl_Flight>>, mut a0: Teid_impl_Flight) -> Arc<Vec<Teid_impl_Flight>> {
let mut v_496: u64 = 0u64;
let mut v_497: Teid_impl_EffKind = Teid_impl_EffKind { v: Arc::new(__nm_Teid_impl_EffKind::C0) };
let mut t_499: u8 = 0u8;
let mut r_501: Arc<Vec<Teid_impl_Flight>> = Arc::new(Vec::new());
v_496 = a0.f0.clone();
v_497 = a0.f1.clone();
t_499 = (((v_496) == (cp_498)) as u8);
if (t_499) != 0 {
r_501 = cp_500.clone();
} else {
r_501 = { let mut __t = cp_500.clone(); let __v = a0.clone(); Arc::make_mut(&mut __t).push(__v); __t };
}
return r_501.clone();
}

pub fn lam_494(mut cp_502: u64, mut a0: Arc<Vec<Teid_impl_Flight>>) -> Arc<dyn Fn(Teid_impl_Flight) -> Arc<Vec<Teid_impl_Flight>>> {
return { let __c0 = cp_502; let __c1 = a0.clone(); (Arc::new(move |_a0: Teid_impl_Flight| -> Arc<Vec<Teid_impl_Flight>> { lam_495(__c0.clone(), __c1.clone(), _a0) }) as Arc<dyn Fn(Teid_impl_Flight) -> Arc<Vec<Teid_impl_Flight>>>) };
}

pub fn lam_491(mut cp_492: Arc<Vec<Teid_impl_Flight>>, mut a0: u64) -> Arc<Vec<Teid_impl_Flight>> {
let mut t_493: Arc<Vec<Teid_impl_Flight>> = Arc::new(Vec::new());
let mut t_503: Arc<dyn Fn(Arc<Vec<Teid_impl_Flight>>) -> Arc<dyn Fn(Teid_impl_Flight) -> Arc<Vec<Teid_impl_Flight>>>> = (Arc::new(|_p0: Arc<Vec<Teid_impl_Flight>>| -> Arc<dyn Fn(Teid_impl_Flight) -> Arc<Vec<Teid_impl_Flight>>> { __nm_trap() }) as Arc<dyn Fn(Arc<Vec<Teid_impl_Flight>>) -> Arc<dyn Fn(Teid_impl_Flight) -> Arc<Vec<Teid_impl_Flight>>>>);
let mut t_504: Arc<Vec<Teid_impl_Flight>> = Arc::new(Vec::new());
let mut t_505: Arc<dyn Fn(Teid_impl_Flight) -> Arc<Vec<Teid_impl_Flight>>> = (Arc::new(|_p0: Teid_impl_Flight| -> Arc<Vec<Teid_impl_Flight>> { __nm_trap() }) as Arc<dyn Fn(Teid_impl_Flight) -> Arc<Vec<Teid_impl_Flight>>>);
let mut t_506: u64 = 0u64;
let mut t_507: u64 = 0u64;
t_493 = Arc::new(Vec::<Teid_impl_Flight>::new());
t_503 = { let __c0 = a0; (Arc::new(move |_a0: Arc<Vec<Teid_impl_Flight>>| -> Arc<dyn Fn(Teid_impl_Flight) -> Arc<Vec<Teid_impl_Flight>>> { lam_494(__c0.clone(), _a0) }) as Arc<dyn Fn(Arc<Vec<Teid_impl_Flight>>) -> Arc<dyn Fn(Teid_impl_Flight) -> Arc<Vec<Teid_impl_Flight>>>>) };
t_504 = t_493.clone();
t_506 = 0u64;
t_507 = (cp_492.len() as u64);
'l_L_508: loop {
if ((((t_506) >= (t_507)) as u8)) != 0 {
break 'l_L_508;
} else {
}
t_505 = (&*(t_503.clone()))(t_504.clone());
t_504 = (&*(t_505.clone()))(cp_492[__nm_ix(t_506)].clone());
t_506 = (t_506).wrapping_add(1u64);
}
return t_504.clone();
}

pub fn k_eid_impl_fli_171(mut a0: Arc<Vec<Teid_impl_Flight>>) -> Arc<dyn Fn(u64) -> Arc<Vec<Teid_impl_Flight>>> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: u64| -> Arc<Vec<Teid_impl_Flight>> { lam_491(__c0.clone(), _a0) }) as Arc<dyn Fn(u64) -> Arc<Vec<Teid_impl_Flight>>>) };
}

pub fn k_eid_impl_ses_172(mut a0: Teid_impl_Session) -> Arc<Vec<Teid_impl_Flight>> {
let mut v_509: Arc<Vec<Teid_impl_Timer>> = Arc::new(Vec::new());
let mut v_510: Arc<Vec<Teid_impl_Flight>> = Arc::new(Vec::new());
let mut v_511: Teid_Option_2 = Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) };
let mut v_512: u64 = 0u64;
let mut v_513: u8 = 0u8;
v_509 = a0.f0.clone();
v_510 = a0.f1.clone();
v_511 = a0.f2.clone();
v_512 = a0.f3.clone();
v_513 = a0.f4.clone();
return v_510.clone();
}

pub fn k_eid_impl_mod_216(mut a0: Teid_type_ColorMode) -> Arc<str> {
let mut v_514: Teid_type_PaletteIndex = Teid_type_PaletteIndex { f0: 0u8 };
let mut v_515: u8 = 0u8;
let mut t_516: Big = Big::default();
let mut t_517: Arc<str> = Arc::<str>::from("");
let mut r_518: Arc<str> = Arc::<str>::from("");
{ let __nm_s = a0.clone();
match &*__nm_s.v {
__nm_Teid_type_ColorMode::C0 => {
r_518 = Arc::<str>::from("RGBA");
}
__nm_Teid_type_ColorMode::C1 => {
r_518 = Arc::<str>::from("Grayscale");
}
__nm_Teid_type_ColorMode::C2(__f0) => {
v_514 = __f0.clone();
v_515 = v_514.f0.clone();
t_516 = __nm_bofu(((v_515) as u128));
t_517 = __nm_bdec(t_516.clone());
r_518 = __nm_cat(&*(Arc::<str>::from("Indexed, transparent ")), &*(t_517.clone()));
}
_ => {
__nm_trap();
}
}
}
return r_518.clone();
}

pub fn k_eid_impl_pal_225(mut a0: Teid_type_Palette) -> Arc<Vec<u32>> {
let mut t_519: Arc<Vec<Teid_type_PaletteEntry>> = Arc::new(Vec::new());
let mut t_521: Arc<dyn Fn(Teid_type_PaletteEntry) -> u32> = (Arc::new(|_p0: Teid_type_PaletteEntry| -> u32 { __nm_trap() }) as Arc<dyn Fn(Teid_type_PaletteEntry) -> u32>);
let mut t_522: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_523: u64 = 0u64;
let mut t_524: u64 = 0u64;
t_519 = k_eid_impl_pal_150(a0.clone());
t_521 = { (Arc::new(move |_a0: Teid_type_PaletteEntry| -> u32 { k_eid_impl_pal_520(_a0) }) as Arc<dyn Fn(Teid_type_PaletteEntry) -> u32>) };
t_522 = Arc::new(Vec::<u32>::new());
t_523 = 0u64;
t_524 = (t_519.len() as u64);
'l_L_525: loop {
if ((((t_523) >= (t_524)) as u8)) != 0 {
break 'l_L_525;
} else {
}
{ let __v = (&*(t_521.clone()))(t_519[__nm_ix(t_523)].clone()); Arc::make_mut(&mut t_522).push(__v); }
t_523 = (t_523).wrapping_add(1u64);
}
return t_522.clone();
}

pub fn k_eid_impl_app_235(mut a0: Teid_impl_AppState) -> Arc<str> {
let mut t_526: Teid_type_Palette = Teid_type_Palette { f0: Arc::new(Vec::new()) };
let mut x_527: Arc<Vec<Teid_type_PaletteEntry>> = Arc::new(Vec::new());
let mut v_528: Teid_impl_Ui = Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") };
let mut v_529: Teid_impl_Doc = Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 };
let mut v_530: Teid_impl_Session = Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 };
let mut v_531: i64 = 0i64;
let mut v_532: i64 = 0i64;
let mut v_533: Arc<str> = Arc::<str>::from("");
let mut v_534: Teid_type_ColorMode = Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) };
let mut v_535: u32 = 0u32;
let mut v_536: Arc<str> = Arc::<str>::from("");
let mut x_537: Big = Big::default();
let mut t_538: Big = Big::default();
let mut t_539: u8 = 0u8;
let mut t_540: Big = Big::default();
let mut t_541: Teid_type_PaletteEntry = Teid_type_PaletteEntry { f0: Teid_type_Rgba8 { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f1: Teid_Option_1 { v: Arc::new(__nm_Teid_Option_1::C0) } };
let mut v_542: Teid_type_Rgba8 = Teid_type_Rgba8 { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut v_543: Teid_Option_1 = Teid_Option_1 { v: Arc::new(__nm_Teid_Option_1::C0) };
let mut t_545: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_546: Arc<str> = Arc::<str>::from("");
let mut t_547: Arc<str> = Arc::<str>::from("");
let mut t_548: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_549: Arc<str> = Arc::<str>::from("");
let mut t_550: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_552: Arc<str> = Arc::<str>::from("");
let mut r_553: Arc<str> = Arc::<str>::from("");
t_526 = k_eid_impl_app_151(a0.clone());
x_527 = k_eid_impl_pal_150(t_526.clone());
v_528 = a0.f0.clone();
v_529 = a0.f1.clone();
v_530 = a0.f2.clone();
v_531 = v_528.f0.clone();
v_532 = v_528.f1.clone();
v_533 = v_528.f2.clone();
v_534 = v_528.f3.clone();
v_535 = v_528.f4.clone();
v_536 = v_528.f5.clone();
x_537 = __nm_bofu(((v_535) as u128));
t_538 = __nm_bofu((((x_527.len() as u64)) as u128));
t_539 = __nm_blt(x_537.clone(), t_538.clone());
if (t_539) != 0 {
t_540 = __nm_bofu((((x_527.len() as u64)) as u128));
if (((__nm_blt(x_537.clone(), __nm_blit(&*(Arc::<str>::from("0"))))) | (__nm_ble(t_540.clone(), x_537.clone())))) != 0 {
__nm_fail(&*(Arc::<str>::from("array: out of bounds")));
} else {
}
t_541 = x_527[__nm_ix(((__nm_btos(x_537.clone())) as u64))].clone();
v_542 = t_541.f0.clone();
v_543 = t_541.f1.clone();
t_545 = k_eid_impl_str_544(Arc::<str>::from("Selected "));
t_546 = __nm_bdec(x_537.clone());
t_547 = (&*(t_545.clone()))(t_546.clone());
t_548 = k_eid_impl_str_544(t_547.clone());
t_549 = (&*(t_548.clone()))(Arc::<str>::from(": "));
t_550 = k_eid_impl_str_544(t_549.clone());
t_552 = k_eid_impl_rgb_551(v_542.clone());
r_553 = (&*(t_550.clone()))(t_552.clone());
} else {
r_553 = Arc::<str>::from("No palette entry selected");
}
return r_553.clone();
}

pub fn k_eid_impl_app_239(mut a0: Teid_impl_AppState) -> Arc<str> {
let mut v_554: Teid_impl_Ui = Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") };
let mut v_555: Teid_impl_Doc = Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 };
let mut v_556: Teid_impl_Session = Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 };
let mut v_557: Arc<Vec<Teid_impl_Sprite>> = Arc::new(Vec::new());
let mut v_558: Arc<Vec<Teid_impl_Counter>> = Arc::new(Vec::new());
let mut v_559: u8 = 0u8;
let mut x_560: Big = Big::default();
let mut t_561: Big = Big::default();
let mut t_562: u8 = 0u8;
let mut t_563: Big = Big::default();
let mut t_564: Big = Big::default();
let mut t_565: Big = Big::default();
let mut t_566: Teid_impl_Sprite = Teid_impl_Sprite { f0: 0u64, f1: 0u64, f2: 0u64, f3: Arc::<str>::from(""), f4: Big::default(), f5: Big::default(), f6: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f7: Teid_type_Palette { f0: Arc::new(Vec::new()) } };
let mut v_567: u64 = 0u64;
let mut v_568: u64 = 0u64;
let mut v_569: u64 = 0u64;
let mut v_570: Arc<str> = Arc::<str>::from("");
let mut v_571: Big = Big::default();
let mut v_572: Big = Big::default();
let mut v_573: Teid_type_ColorMode = Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) };
let mut v_574: Teid_type_Palette = Teid_type_Palette { f0: Arc::new(Vec::new()) };
let mut t_575: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_576: Arc<str> = Arc::<str>::from("");
let mut t_577: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut x_578: Arc<str> = Arc::<str>::from("");
let mut t_579: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_580: Arc<str> = Arc::<str>::from("");
let mut t_581: Arc<str> = Arc::<str>::from("");
let mut t_582: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut x_583: Arc<str> = Arc::<str>::from("");
let mut t_584: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_585: Arc<str> = Arc::<str>::from("");
let mut t_586: Arc<str> = Arc::<str>::from("");
let mut t_587: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_588: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_589: Arc<str> = Arc::<str>::from("");
let mut t_590: Arc<str> = Arc::<str>::from("");
let mut r_591: Arc<str> = Arc::<str>::from("");
v_554 = a0.f0.clone();
v_555 = a0.f1.clone();
v_556 = a0.f2.clone();
v_557 = v_555.f0.clone();
v_558 = v_555.f1.clone();
v_559 = v_555.f2.clone();
x_560 = __nm_bofu((((v_557.len() as u64)) as u128));
t_561 = __nm_blit(&*(Arc::<str>::from("0")));
t_562 = __nm_beq(x_560.clone(), t_561.clone());
if (t_562) != 0 {
r_591 = Arc::<str>::from("No sprite yet: choose File, New sprite");
} else {
t_563 = __nm_blit(&*(Arc::<str>::from("1")));
t_564 = __nm_bsub(x_560.clone(), t_563.clone());
t_565 = __nm_bofu((((v_557.len() as u64)) as u128));
if (((__nm_blt(t_564.clone(), __nm_blit(&*(Arc::<str>::from("0"))))) | (__nm_ble(t_565.clone(), t_564.clone())))) != 0 {
__nm_fail(&*(Arc::<str>::from("array: out of bounds")));
} else {
}
t_566 = v_557[__nm_ix(((__nm_btos(t_564.clone())) as u64))].clone();
v_567 = t_566.f0.clone();
v_568 = t_566.f1.clone();
v_569 = t_566.f2.clone();
v_570 = t_566.f3.clone();
v_571 = t_566.f4.clone();
v_572 = t_566.f5.clone();
v_573 = t_566.f6.clone();
v_574 = t_566.f7.clone();
t_575 = k_eid_impl_str_544(Arc::<str>::from("Sprite "));
t_576 = (&*(t_575.clone()))(v_570.clone());
t_577 = k_eid_impl_str_544(t_576.clone());
x_578 = (&*(t_577.clone()))(Arc::<str>::from(": "));
t_579 = k_eid_impl_str_544(x_578.clone());
t_580 = __nm_bdec(v_571.clone());
t_581 = (&*(t_579.clone()))(t_580.clone());
t_582 = k_eid_impl_str_544(t_581.clone());
x_583 = (&*(t_582.clone()))(Arc::<str>::from(" x "));
t_584 = k_eid_impl_str_544(x_583.clone());
t_585 = __nm_bdec(v_572.clone());
t_586 = (&*(t_584.clone()))(t_585.clone());
t_587 = k_eid_impl_str_544(t_586.clone());
t_588 = k_eid_impl_str_544(Arc::<str>::from(", "));
t_589 = k_eid_impl_mod_216(v_573.clone());
t_590 = (&*(t_588.clone()))(t_589.clone());
r_591 = (&*(t_587.clone()))(t_590.clone());
}
return r_591.clone();
}

pub fn k_eid_impl_sta_254(mut a0: Teid_impl_AppState) -> u8 {
let mut v_592: Teid_impl_Ui = Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") };
let mut v_593: Teid_impl_Doc = Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 };
let mut v_594: Teid_impl_Session = Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 };
let mut v_595: Arc<Vec<Teid_impl_Timer>> = Arc::new(Vec::new());
let mut v_596: Arc<Vec<Teid_impl_Flight>> = Arc::new(Vec::new());
let mut v_597: Teid_Option_2 = Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) };
let mut v_598: u64 = 0u64;
let mut v_599: u8 = 0u8;
v_592 = a0.f0.clone();
v_593 = a0.f1.clone();
v_594 = a0.f2.clone();
v_595 = v_594.f0.clone();
v_596 = v_594.f1.clone();
v_597 = v_594.f2.clone();
v_598 = v_594.f3.clone();
v_599 = v_594.f4.clone();
return v_599;
}

pub fn lam_609(mut cp_610: u8, mut a0: Teid_impl_Flight) -> u8 {
let mut t_612: u8 = 0u8;
t_612 = k_eid_impl_fli_611(a0.clone());
return ((cp_610) | (t_612));
}

pub fn lam_608(mut a0: u8) -> Arc<dyn Fn(Teid_impl_Flight) -> u8> {
return { let __c0 = a0; (Arc::new(move |_a0: Teid_impl_Flight| -> u8 { lam_609(__c0.clone(), _a0) }) as Arc<dyn Fn(Teid_impl_Flight) -> u8>) };
}

pub fn k_eid_impl_sta_256(mut a0: Teid_impl_AppState) -> u8 {
let mut v_600: Teid_impl_Ui = Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") };
let mut v_601: Teid_impl_Doc = Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 };
let mut v_602: Teid_impl_Session = Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 };
let mut v_603: Arc<Vec<Teid_impl_Timer>> = Arc::new(Vec::new());
let mut v_604: Arc<Vec<Teid_impl_Flight>> = Arc::new(Vec::new());
let mut v_605: Teid_Option_2 = Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) };
let mut v_606: u64 = 0u64;
let mut v_607: u8 = 0u8;
let mut t_613: Arc<dyn Fn(u8) -> Arc<dyn Fn(Teid_impl_Flight) -> u8>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(Teid_impl_Flight) -> u8> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(Teid_impl_Flight) -> u8>>);
let mut t_614: u8 = 0u8;
let mut t_615: Arc<dyn Fn(Teid_impl_Flight) -> u8> = (Arc::new(|_p0: Teid_impl_Flight| -> u8 { __nm_trap() }) as Arc<dyn Fn(Teid_impl_Flight) -> u8>);
let mut t_616: u64 = 0u64;
let mut t_617: u64 = 0u64;
v_600 = a0.f0.clone();
v_601 = a0.f1.clone();
v_602 = a0.f2.clone();
v_603 = v_602.f0.clone();
v_604 = v_602.f1.clone();
v_605 = v_602.f2.clone();
v_606 = v_602.f3.clone();
v_607 = v_602.f4.clone();
t_613 = { (Arc::new(move |_a0: u8| -> Arc<dyn Fn(Teid_impl_Flight) -> u8> { lam_608(_a0) }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(Teid_impl_Flight) -> u8>>) };
t_614 = 0u8;
t_616 = 0u64;
t_617 = (v_604.len() as u64);
'l_L_618: loop {
if ((((t_616) >= (t_617)) as u8)) != 0 {
break 'l_L_618;
} else {
}
t_615 = (&*(t_613.clone()))(t_614);
t_614 = (&*(t_615.clone()))(v_604[__nm_ix(t_616)].clone());
t_616 = (t_616).wrapping_add(1u64);
}
return t_614;
}

pub fn k_eid_impl_sta_258(mut a0: Teid_impl_AppState) -> u8 {
let mut v_619: Teid_impl_Ui = Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") };
let mut v_620: Teid_impl_Doc = Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 };
let mut v_621: Teid_impl_Session = Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 };
let mut v_622: Arc<Vec<Teid_impl_Sprite>> = Arc::new(Vec::new());
let mut v_623: Arc<Vec<Teid_impl_Counter>> = Arc::new(Vec::new());
let mut v_624: u8 = 0u8;
v_619 = a0.f0.clone();
v_620 = a0.f1.clone();
v_621 = a0.f2.clone();
v_622 = v_620.f0.clone();
v_623 = v_620.f1.clone();
v_624 = v_620.f2.clone();
return v_624;
}

pub fn lam_628(mut cp_631: u64, mut cp_633: u64, mut a0: Teid_impl_Counter) -> u64 {
let mut v_629: u64 = 0u64;
let mut v_630: u64 = 0u64;
let mut t_632: u8 = 0u8;
let mut r_634: u64 = 0u64;
v_629 = a0.f0.clone();
v_630 = a0.f1.clone();
t_632 = (((v_629) == (cp_631)) as u8);
if (t_632) != 0 {
r_634 = v_630;
} else {
r_634 = cp_633;
}
return r_634;
}

pub fn lam_627(mut cp_635: u64, mut a0: u64) -> Arc<dyn Fn(Teid_impl_Counter) -> u64> {
return { let __c0 = cp_635; let __c1 = a0; (Arc::new(move |_a0: Teid_impl_Counter| -> u64 { lam_628(__c0.clone(), __c1.clone(), _a0) }) as Arc<dyn Fn(Teid_impl_Counter) -> u64>) };
}

pub fn lam_625(mut cp_626: Arc<Vec<Teid_impl_Counter>>, mut a0: u64) -> u64 {
let mut t_636: Arc<dyn Fn(u64) -> Arc<dyn Fn(Teid_impl_Counter) -> u64>> = (Arc::new(|_p0: u64| -> Arc<dyn Fn(Teid_impl_Counter) -> u64> { __nm_trap() }) as Arc<dyn Fn(u64) -> Arc<dyn Fn(Teid_impl_Counter) -> u64>>);
let mut t_637: u64 = 0u64;
let mut t_638: Arc<dyn Fn(Teid_impl_Counter) -> u64> = (Arc::new(|_p0: Teid_impl_Counter| -> u64 { __nm_trap() }) as Arc<dyn Fn(Teid_impl_Counter) -> u64>);
let mut t_639: u64 = 0u64;
let mut t_640: u64 = 0u64;
t_636 = { let __c0 = a0; (Arc::new(move |_a0: u64| -> Arc<dyn Fn(Teid_impl_Counter) -> u64> { lam_627(__c0.clone(), _a0) }) as Arc<dyn Fn(u64) -> Arc<dyn Fn(Teid_impl_Counter) -> u64>>) };
t_637 = 0u64;
t_639 = 0u64;
t_640 = (cp_626.len() as u64);
'l_L_641: loop {
if ((((t_639) >= (t_640)) as u8)) != 0 {
break 'l_L_641;
} else {
}
t_638 = (&*(t_636.clone()))(t_637);
t_637 = (&*(t_638.clone()))(cp_626[__nm_ix(t_639)].clone());
t_639 = (t_639).wrapping_add(1u64);
}
return t_637;
}

pub fn k_eid_impl_cou_341(mut a0: Arc<Vec<Teid_impl_Counter>>) -> Arc<dyn Fn(u64) -> u64> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: u64| -> u64 { lam_625(__c0.clone(), _a0) }) as Arc<dyn Fn(u64) -> u64>) };
}

pub fn k_eid_impl_doc_342(mut a0: Teid_impl_Doc) -> Arc<Vec<Teid_impl_Counter>> {
let mut v_642: Arc<Vec<Teid_impl_Sprite>> = Arc::new(Vec::new());
let mut v_643: Arc<Vec<Teid_impl_Counter>> = Arc::new(Vec::new());
let mut v_644: u8 = 0u8;
v_642 = a0.f0.clone();
v_643 = a0.f1.clone();
v_644 = a0.f2.clone();
return v_643.clone();
}

pub fn k_eid_impl_st__343(mut a0: Teid_impl_AppState) -> Teid_impl_Doc {
let mut v_645: Teid_impl_Ui = Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") };
let mut v_646: Teid_impl_Doc = Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 };
let mut v_647: Teid_impl_Session = Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 };
v_645 = a0.f0.clone();
v_646 = a0.f1.clone();
v_647 = a0.f2.clone();
return v_646.clone();
}

pub fn lam_648(mut cp_650: Big, mut a0: Big) -> Teid_Result_353 {
let mut t_651: Arc<dyn Fn(Big) -> u8> = (Arc::new(|_p0: Big| -> u8 { __nm_trap() }) as Arc<dyn Fn(Big) -> u8>);
let mut t_652: u8 = 0u8;
let mut t_653: Teid_impl_SpriteSize = Teid_impl_SpriteSize { f0: Big::default(), f1: Big::default() };
let mut r_654: Teid_Result_353 = Teid_Result_353 { v: Arc::new(__nm_Teid_Result_353::C0(Teid_impl_SpriteSize { f0: Big::default(), f1: Big::default() })) };
t_651 = k_eid_impl_spr_649(cp_650.clone());
t_652 = (&*(t_651.clone()))(a0.clone());
if (t_652) != 0 {
t_653 = Teid_impl_SpriteSize { f0: cp_650.clone(), f1: a0.clone() };
r_654 = Teid_Result_353 { v: Arc::new(__nm_Teid_Result_353::C0(t_653.clone())) };
} else {
r_654 = Teid_Result_353 { v: Arc::new(__nm_Teid_Result_353::C1(Arc::<str>::from("sprite.invalid_size"))) };
}
return r_654.clone();
}

pub fn k_eid_cmd_spri_348(mut a0: Big) -> Arc<dyn Fn(Big) -> Teid_Result_353> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: Big| -> Teid_Result_353 { lam_648(__c0.clone(), _a0) }) as Arc<dyn Fn(Big) -> Teid_Result_353>) };
}

pub fn k_eid_impl_ui__349(mut a0: Teid_impl_Ui) -> i64 {
let mut v_655: i64 = 0i64;
let mut v_656: i64 = 0i64;
let mut v_657: Arc<str> = Arc::<str>::from("");
let mut v_658: Teid_type_ColorMode = Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) };
let mut v_659: u32 = 0u32;
let mut v_660: Arc<str> = Arc::<str>::from("");
v_655 = a0.f0.clone();
v_656 = a0.f1.clone();
v_657 = a0.f2.clone();
v_658 = a0.f3.clone();
v_659 = a0.f4.clone();
v_660 = a0.f5.clone();
return v_655;
}

pub fn k_eid_impl_ui__354(mut a0: Teid_impl_Ui) -> i64 {
let mut v_661: i64 = 0i64;
let mut v_662: i64 = 0i64;
let mut v_663: Arc<str> = Arc::<str>::from("");
let mut v_664: Teid_type_ColorMode = Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) };
let mut v_665: u32 = 0u32;
let mut v_666: Arc<str> = Arc::<str>::from("");
v_661 = a0.f0.clone();
v_662 = a0.f1.clone();
v_663 = a0.f2.clone();
v_664 = a0.f3.clone();
v_665 = a0.f4.clone();
v_666 = a0.f5.clone();
return v_662;
}

pub fn k_eid_impl_nam_359(mut a0: Arc<str>) -> u8 {
let mut x_667: Big = Big::default();
let mut t_668: Big = Big::default();
let mut t_669: u8 = 0u8;
let mut t_670: Big = Big::default();
let mut t_671: u8 = 0u8;
let mut t_673: Arc<dyn Fn(Big) -> u8> = (Arc::new(|_p0: Big| -> u8 { __nm_trap() }) as Arc<dyn Fn(Big) -> u8>);
let mut t_674: Big = Big::default();
let mut t_675: u8 = 0u8;
let mut r_676: u8 = 0u8;
let mut r_677: u8 = 0u8;
x_667 = __nm_bofu(((__nm_sblen(&*(a0.clone()))) as u128));
t_668 = __nm_blit(&*(Arc::<str>::from("1")));
t_669 = __nm_blt(x_667.clone(), t_668.clone());
if (t_669) != 0 {
r_677 = 0u8;
} else {
t_670 = __nm_blit(&*(Arc::<str>::from("128")));
t_671 = __nm_blt(t_670.clone(), x_667.clone());
if (t_671) != 0 {
r_676 = 0u8;
} else {
t_673 = k_eid_impl_nam_672(a0.clone());
t_674 = __nm_blit(&*(Arc::<str>::from("0")));
t_675 = (&*(t_673.clone()))(t_674.clone());
r_676 = ((t_675) ^ (1u8));
}
r_677 = r_676;
}
return r_677;
}

pub fn k_eid_impl_ui__360(mut a0: Teid_impl_Ui) -> Arc<str> {
let mut v_678: i64 = 0i64;
let mut v_679: i64 = 0i64;
let mut v_680: Arc<str> = Arc::<str>::from("");
let mut v_681: Teid_type_ColorMode = Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) };
let mut v_682: u32 = 0u32;
let mut v_683: Arc<str> = Arc::<str>::from("");
v_678 = a0.f0.clone();
v_679 = a0.f1.clone();
v_680 = a0.f2.clone();
v_681 = a0.f3.clone();
v_682 = a0.f4.clone();
v_683 = a0.f5.clone();
return v_680.clone();
}

pub fn lam_684(mut cp_686: Teid_impl_AppState, mut a0: Arc<str>) -> Teid_impl_Out {
let mut x_685: Arc<str> = Arc::<str>::from("");
let mut t_687: Arc<dyn Fn(Teid_impl_Ui) -> Teid_impl_AppState> = (Arc::new(|_p0: Teid_impl_Ui| -> Teid_impl_AppState { __nm_trap() }) as Arc<dyn Fn(Teid_impl_Ui) -> Teid_impl_AppState>);
let mut t_689: Teid_impl_Ui = Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") };
let mut t_690: Arc<dyn Fn(Arc<str>) -> Teid_impl_Ui> = (Arc::new(|_p0: Arc<str>| -> Teid_impl_Ui { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Teid_impl_Ui>);
let mut t_691: Teid_impl_Ui = Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") };
let mut t_692: Teid_impl_AppState = Teid_impl_AppState { f0: Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") }, f1: Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 }, f2: Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 } };
let mut t_693: Teid_impl_Out = Teid_impl_Out { f0: Teid_impl_AppState { f0: Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") }, f1: Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 }, f2: Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 } }, f1: Arc::new(Vec::new()) };
let mut t_694: Arc<dyn Fn(Teid_impl_Command) -> Teid_impl_Out> = (Arc::new(|_p0: Teid_impl_Command| -> Teid_impl_Out { __nm_trap() }) as Arc<dyn Fn(Teid_impl_Command) -> Teid_impl_Out>);
let mut t_695: Teid_impl_Command = Teid_impl_Command { v: Arc::new(__nm_Teid_impl_Command::C0(Arc::<str>::from(""))) };
x_685 = __nm_cat(&*(Arc::<str>::from("Refused: ")), &*(a0.clone()));
t_687 = k_eid_impl_st__77(cp_686.clone());
t_689 = k_eid_impl_st__81(cp_686.clone());
t_690 = k_eid_impl_ui__688(t_689.clone());
t_691 = (&*(t_690.clone()))(x_685.clone());
t_692 = (&*(t_687.clone()))(t_691.clone());
t_693 = k_eid_impl_out_76(t_692.clone());
t_694 = k_eid_impl_out_129(t_693.clone());
t_695 = Teid_impl_Command { v: Arc::new(__nm_Teid_impl_Command::C2(x_685.clone())) };
return (&*(t_694.clone()))(t_695.clone());
}

pub fn k_eid_impl_app_364(mut a0: Teid_impl_AppState) -> Arc<dyn Fn(Arc<str>) -> Teid_impl_Out> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: Arc<str>| -> Teid_impl_Out { lam_684(__c0.clone(), _a0) }) as Arc<dyn Fn(Arc<str>) -> Teid_impl_Out>) };
}

pub fn k_eid_impl_ids_366(mut a0: u64) -> u8 {
let mut t_696: Big = Big::default();
let mut t_697: Big = Big::default();
let mut t_698: Big = Big::default();
let mut t_699: Big = Big::default();
t_696 = __nm_blit(&*(Arc::<str>::from("18446744073709551615")));
t_697 = __nm_bofu(((a0) as u128));
t_698 = __nm_blit(&*(Arc::<str>::from("2")));
t_699 = __nm_badd(t_697.clone(), t_698.clone());
return __nm_ble(t_696.clone(), t_699.clone());
}

pub fn lam_701(mut cp_702: Teid_impl_AppState, mut cp_745: u64, mut a0: u64) -> Teid_impl_Out {
let mut x_703: Teid_impl_Ui = Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") };
let mut x_704: Teid_impl_Doc = Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 };
let mut x_705: Teid_impl_Session = Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 };
let mut x_706: Arc<str> = Arc::<str>::from("");
let mut x_707: Teid_type_ColorMode = Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) };
let mut t_708: i64 = 0i64;
let mut x_709: Big = Big::default();
let mut t_710: i64 = 0i64;
let mut x_711: Big = Big::default();
let mut x_712: u64 = 0u64;
let mut t_713: u64 = 0u64;
let mut t_714: u64 = 0u64;
let mut t_715: Teid_type_Palette = Teid_type_Palette { f0: Arc::new(Vec::new()) };
let mut x_716: Teid_impl_Sprite = Teid_impl_Sprite { f0: 0u64, f1: 0u64, f2: 0u64, f3: Arc::<str>::from(""), f4: Big::default(), f5: Big::default(), f6: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f7: Teid_type_Palette { f0: Arc::new(Vec::new()) } };
let mut t_717: Arc<str> = Arc::<str>::from("");
let mut t_718: Arc<str> = Arc::<str>::from("");
let mut t_719: Arc<str> = Arc::<str>::from("");
let mut t_720: Arc<str> = Arc::<str>::from("");
let mut t_721: Arc<str> = Arc::<str>::from("");
let mut t_722: Arc<str> = Arc::<str>::from("");
let mut x_723: Arc<str> = Arc::<str>::from("");
let mut t_727: Arc<dyn Fn(Arc<Vec<Teid_impl_Sprite>>) -> Teid_impl_Doc> = (Arc::new(|_p0: Arc<Vec<Teid_impl_Sprite>>| -> Teid_impl_Doc { __nm_trap() }) as Arc<dyn Fn(Arc<Vec<Teid_impl_Sprite>>) -> Teid_impl_Doc>);
let mut t_729: Arc<Vec<Teid_impl_Sprite>> = Arc::new(Vec::new());
let mut t_730: Arc<Vec<Teid_impl_Sprite>> = Arc::new(Vec::new());
let mut t_731: Teid_impl_Doc = Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 };
let mut t_732: Arc<dyn Fn(Arc<Vec<Teid_impl_Counter>>) -> Teid_impl_Doc> = (Arc::new(|_p0: Arc<Vec<Teid_impl_Counter>>| -> Teid_impl_Doc { __nm_trap() }) as Arc<dyn Fn(Arc<Vec<Teid_impl_Counter>>) -> Teid_impl_Doc>);
let mut t_734: Arc<Vec<Teid_impl_Counter>> = Arc::new(Vec::new());
let mut t_735: Arc<dyn Fn(u64) -> Arc<dyn Fn(u64) -> Arc<Vec<Teid_impl_Counter>>>> = (Arc::new(|_p0: u64| -> Arc<dyn Fn(u64) -> Arc<Vec<Teid_impl_Counter>>> { __nm_trap() }) as Arc<dyn Fn(u64) -> Arc<dyn Fn(u64) -> Arc<Vec<Teid_impl_Counter>>>>);
let mut t_736: Arc<dyn Fn(u64) -> Arc<Vec<Teid_impl_Counter>>> = (Arc::new(|_p0: u64| -> Arc<Vec<Teid_impl_Counter>> { __nm_trap() }) as Arc<dyn Fn(u64) -> Arc<Vec<Teid_impl_Counter>>>);
let mut t_737: Arc<Vec<Teid_impl_Counter>> = Arc::new(Vec::new());
let mut t_738: Teid_impl_Doc = Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 };
let mut t_739: Arc<dyn Fn(u8) -> Teid_impl_Doc> = (Arc::new(|_p0: u8| -> Teid_impl_Doc { __nm_trap() }) as Arc<dyn Fn(u8) -> Teid_impl_Doc>);
let mut x_740: Teid_impl_Doc = Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 };
let mut t_741: Arc<dyn Fn(Arc<Vec<Teid_impl_Timer>>) -> Teid_impl_Session> = (Arc::new(|_p0: Arc<Vec<Teid_impl_Timer>>| -> Teid_impl_Session { __nm_trap() }) as Arc<dyn Fn(Arc<Vec<Teid_impl_Timer>>) -> Teid_impl_Session>);
let mut t_743: Arc<Vec<Teid_impl_Timer>> = Arc::new(Vec::new());
let mut t_744: Arc<dyn Fn(u64) -> Arc<Vec<Teid_impl_Timer>>> = (Arc::new(|_p0: u64| -> Arc<Vec<Teid_impl_Timer>> { __nm_trap() }) as Arc<dyn Fn(u64) -> Arc<Vec<Teid_impl_Timer>>>);
let mut t_746: Arc<Vec<Teid_impl_Timer>> = Arc::new(Vec::new());
let mut t_747: Teid_impl_Session = Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 };
let mut t_748: Arc<dyn Fn(Arc<Vec<Teid_impl_Flight>>) -> Teid_impl_Session> = (Arc::new(|_p0: Arc<Vec<Teid_impl_Flight>>| -> Teid_impl_Session { __nm_trap() }) as Arc<dyn Fn(Arc<Vec<Teid_impl_Flight>>) -> Teid_impl_Session>);
let mut t_749: Arc<Vec<Teid_impl_Flight>> = Arc::new(Vec::new());
let mut t_750: Teid_impl_EffKind = Teid_impl_EffKind { v: Arc::new(__nm_Teid_impl_EffKind::C0) };
let mut t_751: Teid_impl_Flight = Teid_impl_Flight { f0: 0u64, f1: Teid_impl_EffKind { v: Arc::new(__nm_Teid_impl_EffKind::C0) } };
let mut t_752: Arc<Vec<Teid_impl_Flight>> = Arc::new(Vec::new());
let mut t_753: Teid_impl_Session = Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 };
let mut t_754: Arc<dyn Fn(u64) -> Teid_impl_Session> = (Arc::new(|_p0: u64| -> Teid_impl_Session { __nm_trap() }) as Arc<dyn Fn(u64) -> Teid_impl_Session>);
let mut t_755: u64 = 0u64;
let mut x_756: Teid_impl_Session = Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 };
let mut t_758: Arc<dyn Fn(Teid_impl_Ui) -> Teid_impl_AppState> = (Arc::new(|_p0: Teid_impl_Ui| -> Teid_impl_AppState { __nm_trap() }) as Arc<dyn Fn(Teid_impl_Ui) -> Teid_impl_AppState>);
let mut t_759: Arc<dyn Fn(Arc<str>) -> Teid_impl_Ui> = (Arc::new(|_p0: Arc<str>| -> Teid_impl_Ui { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Teid_impl_Ui>);
let mut t_760: Teid_impl_Ui = Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") };
let mut t_761: Teid_impl_AppState = Teid_impl_AppState { f0: Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") }, f1: Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 }, f2: Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 } };
let mut t_762: Arc<dyn Fn(Teid_impl_Doc) -> Teid_impl_AppState> = (Arc::new(|_p0: Teid_impl_Doc| -> Teid_impl_AppState { __nm_trap() }) as Arc<dyn Fn(Teid_impl_Doc) -> Teid_impl_AppState>);
let mut t_763: Teid_impl_AppState = Teid_impl_AppState { f0: Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") }, f1: Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 }, f2: Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 } };
let mut t_764: Arc<dyn Fn(Teid_impl_Session) -> Teid_impl_AppState> = (Arc::new(|_p0: Teid_impl_Session| -> Teid_impl_AppState { __nm_trap() }) as Arc<dyn Fn(Teid_impl_Session) -> Teid_impl_AppState>);
let mut x_765: Teid_impl_AppState = Teid_impl_AppState { f0: Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") }, f1: Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 }, f2: Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 } };
let mut x_766: Teid_impl_Out = Teid_impl_Out { f0: Teid_impl_AppState { f0: Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") }, f1: Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 }, f2: Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 } }, f1: Arc::new(Vec::new()) };
let mut t_767: Arc<dyn Fn(Teid_impl_Command) -> Teid_impl_Out> = (Arc::new(|_p0: Teid_impl_Command| -> Teid_impl_Out { __nm_trap() }) as Arc<dyn Fn(Teid_impl_Command) -> Teid_impl_Out>);
let mut t_768: Big = Big::default();
let mut t_769: Arc<str> = Arc::<str>::from("");
let mut t_770: Arc<str> = Arc::<str>::from("");
let mut t_771: Teid_impl_Command = Teid_impl_Command { v: Arc::new(__nm_Teid_impl_Command::C0(Arc::<str>::from(""))) };
let mut x_772: Teid_impl_Out = Teid_impl_Out { f0: Teid_impl_AppState { f0: Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") }, f1: Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 }, f2: Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 } }, f1: Arc::new(Vec::new()) };
let mut t_773: Arc<dyn Fn(Teid_impl_Command) -> Teid_impl_Out> = (Arc::new(|_p0: Teid_impl_Command| -> Teid_impl_Out { __nm_trap() }) as Arc<dyn Fn(Teid_impl_Command) -> Teid_impl_Out>);
let mut t_774: Teid_impl_Command = Teid_impl_Command { v: Arc::new(__nm_Teid_impl_Command::C0(Arc::<str>::from(""))) };
let mut x_775: Teid_impl_Out = Teid_impl_Out { f0: Teid_impl_AppState { f0: Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") }, f1: Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 }, f2: Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 } }, f1: Arc::new(Vec::new()) };
let mut t_776: Arc<dyn Fn(Teid_impl_Command) -> Teid_impl_Out> = (Arc::new(|_p0: Teid_impl_Command| -> Teid_impl_Out { __nm_trap() }) as Arc<dyn Fn(Teid_impl_Command) -> Teid_impl_Out>);
let mut t_777: Arc<str> = Arc::<str>::from("");
let mut t_778: Teid_impl_Command = Teid_impl_Command { v: Arc::new(__nm_Teid_impl_Command::C0(Arc::<str>::from(""))) };
x_703 = k_eid_impl_st__81(cp_702.clone());
x_704 = k_eid_impl_st__343(cp_702.clone());
x_705 = k_eid_impl_st__51(cp_702.clone());
x_706 = k_eid_impl_ui__360(x_703.clone());
x_707 = k_eid_impl_ui__85(x_703.clone());
t_708 = k_eid_impl_ui__349(x_703.clone());
x_709 = __nm_bofs(((t_708) as i128));
t_710 = k_eid_impl_ui__354(x_703.clone());
x_711 = __nm_bofs(((t_710) as i128));
x_712 = k_eid_impl_ses_459(x_705.clone());
t_713 = (a0).wrapping_add(1u64);
t_714 = (a0).wrapping_add(2u64);
t_715 = k_eid_impl_pal_429(x_707.clone());
x_716 = Teid_impl_Sprite { f0: a0, f1: t_713, f2: t_714, f3: x_706.clone(), f4: x_709.clone(), f5: x_711.clone(), f6: x_707.clone(), f7: t_715.clone() };
t_717 = __nm_cat(&*(Arc::<str>::from("Created sprite ")), &*(x_706.clone()));
t_718 = __nm_cat(&*(t_717.clone()), &*(Arc::<str>::from(": ")));
t_719 = __nm_bdec(x_709.clone());
t_720 = __nm_cat(&*(t_719.clone()), &*(Arc::<str>::from(" x ")));
t_721 = __nm_cat(&*(t_718.clone()), &*(t_720.clone()));
t_722 = __nm_bdec(x_711.clone());
x_723 = __nm_cat(&*(t_721.clone()), &*(t_722.clone()));
t_727 = k_eid_impl_doc_726(x_704.clone());
t_729 = k_eid_impl_doc_728(x_704.clone());
t_730 = { let mut __t = t_729.clone(); let __v = x_716.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_731 = (&*(t_727.clone()))(t_730.clone());
t_732 = k_eid_impl_doc_725(t_731.clone());
t_734 = k_eid_impl_doc_342(x_704.clone());
t_735 = k_eid_impl_cou_733(t_734.clone());
t_736 = (&*(t_735.clone()))(1u64);
t_737 = (&*(t_736.clone()))(3u64);
t_738 = (&*(t_732.clone()))(t_737.clone());
t_739 = k_eid_impl_doc_724(t_738.clone());
x_740 = (&*(t_739.clone()))(1u8);
t_741 = k_eid_impl_ses_462(x_705.clone());
t_743 = k_eid_impl_ses_54(x_705.clone());
t_744 = k_eid_impl_tim_742(t_743.clone());
t_746 = (&*(t_744.clone()))(cp_745);
t_747 = (&*(t_741.clone()))(t_746.clone());
t_748 = k_eid_impl_ses_169(t_747.clone());
t_749 = k_eid_impl_ses_172(x_705.clone());
t_750 = Teid_impl_EffKind { v: Arc::new(__nm_Teid_impl_EffKind::C0) };
t_751 = Teid_impl_Flight { f0: x_712, f1: t_750.clone() };
t_752 = { let mut __t = t_749.clone(); let __v = t_751.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_753 = (&*(t_748.clone()))(t_752.clone());
t_754 = k_eid_impl_ses_461(t_753.clone());
t_755 = (x_712).wrapping_add(1u64);
x_756 = (&*(t_754.clone()))(t_755);
t_758 = k_eid_impl_st__77(cp_702.clone());
t_759 = k_eid_impl_ui__688(x_703.clone());
t_760 = (&*(t_759.clone()))(x_723.clone());
t_761 = (&*(t_758.clone()))(t_760.clone());
t_762 = k_eid_impl_st__757(t_761.clone());
t_763 = (&*(t_762.clone()))(x_740.clone());
t_764 = k_eid_impl_st__62(t_763.clone());
x_765 = (&*(t_764.clone()))(x_756.clone());
x_766 = k_eid_impl_out_76(x_765.clone());
t_767 = k_eid_impl_out_129(x_766.clone());
t_768 = __nm_bofu(((a0) as u128));
t_769 = __nm_bdec(t_768.clone());
t_770 = __nm_cat(&*(Arc::<str>::from("history_append sprite.create ")), &*(t_769.clone()));
t_771 = Teid_impl_Command { v: Arc::new(__nm_Teid_impl_Command::C4(x_712, t_770.clone())) };
x_772 = (&*(t_767.clone()))(t_771.clone());
t_773 = k_eid_impl_out_129(x_772.clone());
t_774 = Teid_impl_Command { v: Arc::new(__nm_Teid_impl_Command::C2(x_723.clone())) };
x_775 = (&*(t_773.clone()))(t_774.clone());
t_776 = k_eid_impl_out_129(x_775.clone());
t_777 = __nm_cat(&*(x_706.clone()), &*(Arc::<str>::from(" - Eidovra")));
t_778 = Teid_impl_Command { v: Arc::new(__nm_Teid_impl_Command::C0(t_777.clone())) };
return (&*(t_776.clone()))(t_778.clone());
}

pub fn lam_700(mut cp_779: Teid_impl_AppState, mut a0: u64) -> Arc<dyn Fn(u64) -> Teid_impl_Out> {
return { let __c0 = cp_779.clone(); let __c1 = a0; (Arc::new(move |_a0: u64| -> Teid_impl_Out { lam_701(__c0.clone(), __c1.clone(), _a0) }) as Arc<dyn Fn(u64) -> Teid_impl_Out>) };
}

pub fn k_eid_impl_app_369(mut a0: Teid_impl_AppState) -> Arc<dyn Fn(u64) -> Arc<dyn Fn(u64) -> Teid_impl_Out>> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: u64| -> Arc<dyn Fn(u64) -> Teid_impl_Out> { lam_700(__c0.clone(), _a0) }) as Arc<dyn Fn(u64) -> Arc<dyn Fn(u64) -> Teid_impl_Out>>) };
}

pub fn k_eid_impl_pal_429(mut a0: Teid_type_ColorMode) -> Teid_type_Palette {
let mut t_781: Arc<dyn Fn(Arc<Vec<Teid_type_PaletteEntry>>) -> Arc<Vec<Teid_type_PaletteEntry>>> = (Arc::new(|_p0: Arc<Vec<Teid_type_PaletteEntry>>| -> Arc<Vec<Teid_type_PaletteEntry>> { __nm_trap() }) as Arc<dyn Fn(Arc<Vec<Teid_type_PaletteEntry>>) -> Arc<Vec<Teid_type_PaletteEntry>>>);
let mut t_782: Arc<Vec<Teid_type_PaletteEntry>> = Arc::new(Vec::new());
let mut t_783: Arc<Vec<Teid_type_PaletteEntry>> = Arc::new(Vec::new());
let mut t_784: Arc<dyn Fn(Arc<Vec<Teid_type_PaletteEntry>>) -> Arc<Vec<Teid_type_PaletteEntry>>> = (Arc::new(|_p0: Arc<Vec<Teid_type_PaletteEntry>>| -> Arc<Vec<Teid_type_PaletteEntry>> { __nm_trap() }) as Arc<dyn Fn(Arc<Vec<Teid_type_PaletteEntry>>) -> Arc<Vec<Teid_type_PaletteEntry>>>);
let mut t_785: Arc<Vec<Teid_type_PaletteEntry>> = Arc::new(Vec::new());
let mut t_786: Arc<Vec<Teid_type_PaletteEntry>> = Arc::new(Vec::new());
let mut v_787: Teid_type_PaletteIndex = Teid_type_PaletteIndex { f0: 0u8 };
let mut v_788: u8 = 0u8;
let mut t_789: Arc<dyn Fn(Arc<Vec<Teid_type_PaletteEntry>>) -> Arc<Vec<Teid_type_PaletteEntry>>> = (Arc::new(|_p0: Arc<Vec<Teid_type_PaletteEntry>>| -> Arc<Vec<Teid_type_PaletteEntry>> { __nm_trap() }) as Arc<dyn Fn(Arc<Vec<Teid_type_PaletteEntry>>) -> Arc<Vec<Teid_type_PaletteEntry>>>);
let mut t_790: Arc<Vec<Teid_type_PaletteEntry>> = Arc::new(Vec::new());
let mut x_791: Arc<Vec<Teid_type_PaletteEntry>> = Arc::new(Vec::new());
let mut t_792: u8 = 0u8;
let mut t_793: Big = Big::default();
let mut t_794: Teid_type_Rgba8 = Teid_type_Rgba8 { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_795: Teid_Option_1 = Teid_Option_1 { v: Arc::new(__nm_Teid_Option_1::C0) };
let mut t_796: Teid_type_PaletteEntry = Teid_type_PaletteEntry { f0: Teid_type_Rgba8 { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f1: Teid_Option_1 { v: Arc::new(__nm_Teid_Option_1::C0) } };
let mut t_797: Big = Big::default();
let mut r_798: Arc<Vec<Teid_type_PaletteEntry>> = Arc::new(Vec::new());
let mut r_799: Teid_type_Palette = Teid_type_Palette { f0: Arc::new(Vec::new()) };
{ let __nm_s = a0.clone();
match &*__nm_s.v {
__nm_Teid_type_ColorMode::C0 => {
t_781 = k_eid_impl_pal_780(0u8);
t_782 = Arc::new(Vec::<Teid_type_PaletteEntry>::new());
t_783 = (&*(t_781.clone()))(t_782.clone());
r_799 = Teid_type_Palette { f0: t_783.clone() };
}
__nm_Teid_type_ColorMode::C1 => {
t_784 = k_eid_impl_pal_780(0u8);
t_785 = Arc::new(Vec::<Teid_type_PaletteEntry>::new());
t_786 = (&*(t_784.clone()))(t_785.clone());
r_799 = Teid_type_Palette { f0: t_786.clone() };
}
__nm_Teid_type_ColorMode::C2(__f0) => {
v_787 = __f0.clone();
v_788 = v_787.f0.clone();
t_789 = k_eid_impl_pal_780(0u8);
t_790 = Arc::new(Vec::<Teid_type_PaletteEntry>::new());
x_791 = (&*(t_789.clone()))(t_790.clone());
t_792 = (((v_788) < (16u8)) as u8);
if (t_792) != 0 {
t_793 = __nm_bofu(((v_788) as u128));
t_794 = Teid_type_Rgba8 { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
t_795 = Teid_Option_1 { v: Arc::new(__nm_Teid_Option_1::C0) };
t_796 = Teid_type_PaletteEntry { f0: t_794.clone(), f1: t_795.clone() };
t_797 = __nm_bofu((((x_791.len() as u64)) as u128));
if (((__nm_blt(t_793.clone(), __nm_blit(&*(Arc::<str>::from("0"))))) | (__nm_ble(t_797.clone(), t_793.clone())))) != 0 {
__nm_fail(&*(Arc::<str>::from("array: out of bounds")));
} else {
}
r_798 = { let mut __t = x_791.clone(); let __i = __nm_ix(((__nm_btos(t_793.clone())) as u64)); let __v = t_796.clone(); Arc::make_mut(&mut __t)[__i] = __v; __t };
} else {
r_798 = x_791.clone();
}
r_799 = Teid_type_Palette { f0: r_798.clone() };
}
_ => {
__nm_trap();
}
}
}
return r_799.clone();
}

pub fn lam_803(mut cp_806: u8, mut cp_807: u64, mut a0: Teid_impl_Timer) -> u8 {
let mut v_804: Arc<str> = Arc::<str>::from("");
let mut v_805: u64 = 0u64;
let mut t_808: u8 = 0u8;
v_804 = a0.f0.clone();
v_805 = a0.f1.clone();
t_808 = (((v_805) <= (cp_807)) as u8);
return ((cp_806) | (t_808));
}

pub fn lam_802(mut cp_809: u64, mut a0: u8) -> Arc<dyn Fn(Teid_impl_Timer) -> u8> {
return { let __c0 = a0; let __c1 = cp_809; (Arc::new(move |_a0: Teid_impl_Timer| -> u8 { lam_803(__c0.clone(), __c1.clone(), _a0) }) as Arc<dyn Fn(Teid_impl_Timer) -> u8>) };
}

pub fn lam_800(mut cp_801: Arc<Vec<Teid_impl_Timer>>, mut a0: u64) -> u8 {
let mut t_810: Arc<dyn Fn(u8) -> Arc<dyn Fn(Teid_impl_Timer) -> u8>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(Teid_impl_Timer) -> u8> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(Teid_impl_Timer) -> u8>>);
let mut t_811: u8 = 0u8;
let mut t_812: Arc<dyn Fn(Teid_impl_Timer) -> u8> = (Arc::new(|_p0: Teid_impl_Timer| -> u8 { __nm_trap() }) as Arc<dyn Fn(Teid_impl_Timer) -> u8>);
let mut t_813: u64 = 0u64;
let mut t_814: u64 = 0u64;
t_810 = { let __c0 = a0; (Arc::new(move |_a0: u8| -> Arc<dyn Fn(Teid_impl_Timer) -> u8> { lam_802(__c0.clone(), _a0) }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(Teid_impl_Timer) -> u8>>) };
t_811 = 0u8;
t_813 = 0u64;
t_814 = (cp_801.len() as u64);
'l_L_815: loop {
if ((((t_813) >= (t_814)) as u8)) != 0 {
break 'l_L_815;
} else {
}
t_812 = (&*(t_810.clone()))(t_811);
t_811 = (&*(t_812.clone()))(cp_801[__nm_ix(t_813)].clone());
t_813 = (t_813).wrapping_add(1u64);
}
return t_811;
}

pub fn k_eid_impl_tim_454(mut a0: Arc<Vec<Teid_impl_Timer>>) -> Arc<dyn Fn(u64) -> u8> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: u64| -> u8 { lam_800(__c0.clone(), _a0) }) as Arc<dyn Fn(u64) -> u8>) };
}

pub fn k_eid_impl_ses_459(mut a0: Teid_impl_Session) -> u64 {
let mut v_816: Arc<Vec<Teid_impl_Timer>> = Arc::new(Vec::new());
let mut v_817: Arc<Vec<Teid_impl_Flight>> = Arc::new(Vec::new());
let mut v_818: Teid_Option_2 = Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) };
let mut v_819: u64 = 0u64;
let mut v_820: u8 = 0u8;
v_816 = a0.f0.clone();
v_817 = a0.f1.clone();
v_818 = a0.f2.clone();
v_819 = a0.f3.clone();
v_820 = a0.f4.clone();
return v_819;
}

pub fn lam_821(mut cp_822: Teid_impl_Session, mut a0: u64) -> Teid_impl_Session {
let mut v_823: Arc<Vec<Teid_impl_Timer>> = Arc::new(Vec::new());
let mut v_824: Arc<Vec<Teid_impl_Flight>> = Arc::new(Vec::new());
let mut v_825: Teid_Option_2 = Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) };
let mut v_826: u64 = 0u64;
let mut v_827: u8 = 0u8;
v_823 = cp_822.f0.clone();
v_824 = cp_822.f1.clone();
v_825 = cp_822.f2.clone();
v_826 = cp_822.f3.clone();
v_827 = cp_822.f4.clone();
return Teid_impl_Session { f3: a0, ..cp_822.clone() };
}

pub fn k_eid_impl_ses_461(mut a0: Teid_impl_Session) -> Arc<dyn Fn(u64) -> Teid_impl_Session> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: u64| -> Teid_impl_Session { lam_821(__c0.clone(), _a0) }) as Arc<dyn Fn(u64) -> Teid_impl_Session>) };
}

pub fn lam_828(mut cp_829: Teid_impl_Session, mut a0: Arc<Vec<Teid_impl_Timer>>) -> Teid_impl_Session {
let mut v_830: Arc<Vec<Teid_impl_Timer>> = Arc::new(Vec::new());
let mut v_831: Arc<Vec<Teid_impl_Flight>> = Arc::new(Vec::new());
let mut v_832: Teid_Option_2 = Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) };
let mut v_833: u64 = 0u64;
let mut v_834: u8 = 0u8;
v_830 = cp_829.f0.clone();
v_831 = cp_829.f1.clone();
v_832 = cp_829.f2.clone();
v_833 = cp_829.f3.clone();
v_834 = cp_829.f4.clone();
return Teid_impl_Session { f0: a0.clone(), ..cp_829.clone() };
}

pub fn k_eid_impl_ses_462(mut a0: Teid_impl_Session) -> Arc<dyn Fn(Arc<Vec<Teid_impl_Timer>>) -> Teid_impl_Session> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: Arc<Vec<Teid_impl_Timer>>| -> Teid_impl_Session { lam_828(__c0.clone(), _a0) }) as Arc<dyn Fn(Arc<Vec<Teid_impl_Timer>>) -> Teid_impl_Session>) };
}

pub fn lam_839(mut cp_842: u64, mut cp_844: Arc<Vec<Teid_impl_Timer>>, mut a0: Teid_impl_Timer) -> Arc<Vec<Teid_impl_Timer>> {
let mut v_840: Arc<str> = Arc::<str>::from("");
let mut v_841: u64 = 0u64;
let mut t_843: u8 = 0u8;
let mut r_845: Arc<Vec<Teid_impl_Timer>> = Arc::new(Vec::new());
v_840 = a0.f0.clone();
v_841 = a0.f1.clone();
t_843 = (((v_841) <= (cp_842)) as u8);
if (t_843) != 0 {
r_845 = cp_844.clone();
} else {
r_845 = { let mut __t = cp_844.clone(); let __v = a0.clone(); Arc::make_mut(&mut __t).push(__v); __t };
}
return r_845.clone();
}

pub fn lam_838(mut cp_846: u64, mut a0: Arc<Vec<Teid_impl_Timer>>) -> Arc<dyn Fn(Teid_impl_Timer) -> Arc<Vec<Teid_impl_Timer>>> {
return { let __c0 = cp_846; let __c1 = a0.clone(); (Arc::new(move |_a0: Teid_impl_Timer| -> Arc<Vec<Teid_impl_Timer>> { lam_839(__c0.clone(), __c1.clone(), _a0) }) as Arc<dyn Fn(Teid_impl_Timer) -> Arc<Vec<Teid_impl_Timer>>>) };
}

pub fn lam_835(mut cp_836: Arc<Vec<Teid_impl_Timer>>, mut a0: u64) -> Arc<Vec<Teid_impl_Timer>> {
let mut t_837: Arc<Vec<Teid_impl_Timer>> = Arc::new(Vec::new());
let mut t_847: Arc<dyn Fn(Arc<Vec<Teid_impl_Timer>>) -> Arc<dyn Fn(Teid_impl_Timer) -> Arc<Vec<Teid_impl_Timer>>>> = (Arc::new(|_p0: Arc<Vec<Teid_impl_Timer>>| -> Arc<dyn Fn(Teid_impl_Timer) -> Arc<Vec<Teid_impl_Timer>>> { __nm_trap() }) as Arc<dyn Fn(Arc<Vec<Teid_impl_Timer>>) -> Arc<dyn Fn(Teid_impl_Timer) -> Arc<Vec<Teid_impl_Timer>>>>);
let mut t_848: Arc<Vec<Teid_impl_Timer>> = Arc::new(Vec::new());
let mut t_849: Arc<dyn Fn(Teid_impl_Timer) -> Arc<Vec<Teid_impl_Timer>>> = (Arc::new(|_p0: Teid_impl_Timer| -> Arc<Vec<Teid_impl_Timer>> { __nm_trap() }) as Arc<dyn Fn(Teid_impl_Timer) -> Arc<Vec<Teid_impl_Timer>>>);
let mut t_850: u64 = 0u64;
let mut t_851: u64 = 0u64;
t_837 = Arc::new(Vec::<Teid_impl_Timer>::new());
t_847 = { let __c0 = a0; (Arc::new(move |_a0: Arc<Vec<Teid_impl_Timer>>| -> Arc<dyn Fn(Teid_impl_Timer) -> Arc<Vec<Teid_impl_Timer>>> { lam_838(__c0.clone(), _a0) }) as Arc<dyn Fn(Arc<Vec<Teid_impl_Timer>>) -> Arc<dyn Fn(Teid_impl_Timer) -> Arc<Vec<Teid_impl_Timer>>>>) };
t_848 = t_837.clone();
t_850 = 0u64;
t_851 = (cp_836.len() as u64);
'l_L_852: loop {
if ((((t_850) >= (t_851)) as u8)) != 0 {
break 'l_L_852;
} else {
}
t_849 = (&*(t_847.clone()))(t_848.clone());
t_848 = (&*(t_849.clone()))(cp_836[__nm_ix(t_850)].clone());
t_850 = (t_850).wrapping_add(1u64);
}
return t_848.clone();
}

pub fn k_eid_impl_tim_464(mut a0: Arc<Vec<Teid_impl_Timer>>) -> Arc<dyn Fn(u64) -> Arc<Vec<Teid_impl_Timer>>> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: u64| -> Arc<Vec<Teid_impl_Timer>> { lam_835(__c0.clone(), _a0) }) as Arc<dyn Fn(u64) -> Arc<Vec<Teid_impl_Timer>>>) };
}

pub fn k_eid_impl_pal_520(mut a0: Teid_type_PaletteEntry) -> u32 {
let mut v_853: Teid_type_Rgba8 = Teid_type_Rgba8 { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut v_854: Teid_Option_1 = Teid_Option_1 { v: Arc::new(__nm_Teid_Option_1::C0) };
let mut v_855: u8 = 0u8;
let mut v_856: u8 = 0u8;
let mut v_857: u8 = 0u8;
let mut v_858: u8 = 0u8;
let mut t_859: u32 = 0u32;
let mut t_861: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_862: u32 = 0u32;
let mut t_863: u32 = 0u32;
let mut t_864: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_865: u32 = 0u32;
let mut t_866: u32 = 0u32;
let mut t_867: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_868: u32 = 0u32;
v_853 = a0.f0.clone();
v_854 = a0.f1.clone();
v_855 = v_853.f0.clone();
v_856 = v_853.f1.clone();
v_857 = v_853.f2.clone();
v_858 = v_853.f3.clone();
t_859 = ((v_855) as u32);
t_861 = k_eid_impl_pal_860(v_856);
t_862 = (&*(t_861.clone()))(8u32);
t_863 = ((t_859) | (t_862));
t_864 = k_eid_impl_pal_860(v_857);
t_865 = (&*(t_864.clone()))(16u32);
t_866 = ((t_863) | (t_865));
t_867 = k_eid_impl_pal_860(v_858);
t_868 = (&*(t_867.clone()))(24u32);
return ((t_866) | (t_868));
}

pub fn lam_869(mut cp_870: Arc<str>, mut a0: Arc<str>) -> Arc<str> {
return __nm_cat(&*(cp_870.clone()), &*(a0.clone()));
}

pub fn k_eid_impl_str_544(mut a0: Arc<str>) -> Arc<dyn Fn(Arc<str>) -> Arc<str>> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: Arc<str>| -> Arc<str> { lam_869(__c0.clone(), _a0) }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>) };
}

pub fn k_eid_impl_rgb_551(mut a0: Teid_type_Rgba8) -> Arc<str> {
let mut v_871: u8 = 0u8;
let mut v_872: u8 = 0u8;
let mut v_873: u8 = 0u8;
let mut v_874: u8 = 0u8;
let mut t_875: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_877: Arc<str> = Arc::<str>::from("");
let mut x_878: Arc<str> = Arc::<str>::from("");
let mut t_879: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_880: Arc<str> = Arc::<str>::from("");
let mut t_881: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_882: Arc<str> = Arc::<str>::from("");
let mut x_883: Arc<str> = Arc::<str>::from("");
let mut t_884: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_885: Arc<str> = Arc::<str>::from("");
let mut t_886: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_887: Arc<str> = Arc::<str>::from("");
let mut x_888: Arc<str> = Arc::<str>::from("");
let mut t_889: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_890: Arc<str> = Arc::<str>::from("");
let mut t_891: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_892: Arc<str> = Arc::<str>::from("");
let mut x_893: Arc<str> = Arc::<str>::from("");
let mut t_894: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
v_871 = a0.f0.clone();
v_872 = a0.f1.clone();
v_873 = a0.f2.clone();
v_874 = a0.f3.clone();
t_875 = k_eid_impl_str_544(Arc::<str>::from("rgba("));
t_877 = k_eid_impl_num_876(v_871);
x_878 = (&*(t_875.clone()))(t_877.clone());
t_879 = k_eid_impl_str_544(x_878.clone());
t_880 = (&*(t_879.clone()))(Arc::<str>::from(","));
t_881 = k_eid_impl_str_544(t_880.clone());
t_882 = k_eid_impl_num_876(v_872);
x_883 = (&*(t_881.clone()))(t_882.clone());
t_884 = k_eid_impl_str_544(x_883.clone());
t_885 = (&*(t_884.clone()))(Arc::<str>::from(","));
t_886 = k_eid_impl_str_544(t_885.clone());
t_887 = k_eid_impl_num_876(v_873);
x_888 = (&*(t_886.clone()))(t_887.clone());
t_889 = k_eid_impl_str_544(x_888.clone());
t_890 = (&*(t_889.clone()))(Arc::<str>::from(","));
t_891 = k_eid_impl_str_544(t_890.clone());
t_892 = k_eid_impl_num_876(v_874);
x_893 = (&*(t_891.clone()))(t_892.clone());
t_894 = k_eid_impl_str_544(x_893.clone());
return (&*(t_894.clone()))(Arc::<str>::from(")"));
}

pub fn k_eid_impl_fli_611(mut a0: Teid_impl_Flight) -> u8 {
let mut v_895: u64 = 0u64;
let mut v_896: Teid_impl_EffKind = Teid_impl_EffKind { v: Arc::new(__nm_Teid_impl_EffKind::C0) };
let mut r_897: u8 = 0u8;
v_895 = a0.f0.clone();
v_896 = a0.f1.clone();
{ let __nm_s = v_896.clone();
match &*__nm_s.v {
__nm_Teid_impl_EffKind::C0 => {
r_897 = 1u8;
}
__nm_Teid_impl_EffKind::C1 => {
r_897 = 0u8;
}
_ => {
__nm_trap();
}
}
}
return r_897;
}

pub fn lam_898(mut cp_900: Big, mut a0: Big) -> u8 {
let mut t_899: Big = Big::default();
let mut t_901: u8 = 0u8;
let mut t_902: Big = Big::default();
let mut t_903: u8 = 0u8;
let mut t_904: Big = Big::default();
let mut t_905: u8 = 0u8;
let mut t_906: Big = Big::default();
let mut t_907: u8 = 0u8;
let mut t_908: Big = Big::default();
let mut t_909: Big = Big::default();
let mut t_910: u8 = 0u8;
let mut t_911: u8 = 0u8;
let mut t_912: u8 = 0u8;
let mut t_913: u8 = 0u8;
t_899 = __nm_blit(&*(Arc::<str>::from("1")));
t_901 = __nm_ble(t_899.clone(), cp_900.clone());
t_902 = __nm_blit(&*(Arc::<str>::from("65535")));
t_903 = __nm_ble(cp_900.clone(), t_902.clone());
t_904 = __nm_blit(&*(Arc::<str>::from("1")));
t_905 = __nm_ble(t_904.clone(), a0.clone());
t_906 = __nm_blit(&*(Arc::<str>::from("65535")));
t_907 = __nm_ble(a0.clone(), t_906.clone());
t_908 = __nm_bmul(cp_900.clone(), a0.clone());
t_909 = __nm_blit(&*(Arc::<str>::from("16777216")));
t_910 = __nm_ble(t_908.clone(), t_909.clone());
t_911 = ((t_907) & (t_910));
t_912 = ((t_905) & (t_911));
t_913 = ((t_903) & (t_912));
return ((t_901) & (t_913));
}

pub fn k_eid_impl_spr_649(mut a0: Big) -> Arc<dyn Fn(Big) -> u8> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: Big| -> u8 { lam_898(__c0.clone(), _a0) }) as Arc<dyn Fn(Big) -> u8>) };
}

pub fn lam_914(mut cp_915: Arc<str>, mut a0: Big) -> u8 {
let mut t_916: Big = Big::default();
let mut t_917: u8 = 0u8;
let mut t_918: Big = Big::default();
let mut x_919: u8 = 0u8;
let mut t_920: u8 = 0u8;
let mut t_921: u8 = 0u8;
let mut t_922: u8 = 0u8;
let mut t_923: Arc<dyn Fn(Big) -> u8> = (Arc::new(|_p0: Big| -> u8 { __nm_trap() }) as Arc<dyn Fn(Big) -> u8>);
let mut t_924: Big = Big::default();
let mut t_925: Big = Big::default();
let mut r_926: u8 = 0u8;
let mut r_927: u8 = 0u8;
t_916 = __nm_bofu(((__nm_sblen(&*(cp_915.clone()))) as u128));
t_917 = __nm_ble(t_916.clone(), a0.clone());
if (t_917) != 0 {
r_927 = 0u8;
} else {
t_918 = __nm_bofu(((__nm_sblen(&*(cp_915.clone()))) as u128));
if (((__nm_blt(a0.clone(), __nm_blit(&*(Arc::<str>::from("0"))))) | (__nm_ble(t_918.clone(), a0.clone())))) != 0 {
__nm_fail(&*(Arc::<str>::from("str.byteAt: index out of range")));
} else {
}
x_919 = __nm_sbat(&*(cp_915.clone()), ((__nm_btos(a0.clone())) as u64));
t_920 = (((x_919) <= (31u8)) as u8);
t_921 = (((x_919) == (127u8)) as u8);
t_922 = ((t_920) | (t_921));
if (t_922) != 0 {
r_926 = 1u8;
} else {
t_923 = k_eid_impl_nam_672(cp_915.clone());
t_924 = __nm_blit(&*(Arc::<str>::from("1")));
t_925 = __nm_badd(a0.clone(), t_924.clone());
r_926 = (&*(t_923.clone()))(t_925.clone());
}
r_927 = r_926;
}
return r_927;
}

pub fn k_eid_impl_nam_672(mut a0: Arc<str>) -> Arc<dyn Fn(Big) -> u8> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: Big| -> u8 { lam_914(__c0.clone(), _a0) }) as Arc<dyn Fn(Big) -> u8>) };
}

pub fn lam_928(mut cp_929: Teid_impl_Ui, mut a0: Arc<str>) -> Teid_impl_Ui {
let mut v_930: i64 = 0i64;
let mut v_931: i64 = 0i64;
let mut v_932: Arc<str> = Arc::<str>::from("");
let mut v_933: Teid_type_ColorMode = Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) };
let mut v_934: u32 = 0u32;
let mut v_935: Arc<str> = Arc::<str>::from("");
v_930 = cp_929.f0.clone();
v_931 = cp_929.f1.clone();
v_932 = cp_929.f2.clone();
v_933 = cp_929.f3.clone();
v_934 = cp_929.f4.clone();
v_935 = cp_929.f5.clone();
return Teid_impl_Ui { f5: a0.clone(), ..cp_929.clone() };
}

pub fn k_eid_impl_ui__688(mut a0: Teid_impl_Ui) -> Arc<dyn Fn(Arc<str>) -> Teid_impl_Ui> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: Arc<str>| -> Teid_impl_Ui { lam_928(__c0.clone(), _a0) }) as Arc<dyn Fn(Arc<str>) -> Teid_impl_Ui>) };
}

pub fn lam_936(mut cp_937: Teid_impl_Doc, mut a0: u8) -> Teid_impl_Doc {
let mut v_938: Arc<Vec<Teid_impl_Sprite>> = Arc::new(Vec::new());
let mut v_939: Arc<Vec<Teid_impl_Counter>> = Arc::new(Vec::new());
let mut v_940: u8 = 0u8;
v_938 = cp_937.f0.clone();
v_939 = cp_937.f1.clone();
v_940 = cp_937.f2.clone();
return Teid_impl_Doc { f2: a0, ..cp_937.clone() };
}

pub fn k_eid_impl_doc_724(mut a0: Teid_impl_Doc) -> Arc<dyn Fn(u8) -> Teid_impl_Doc> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: u8| -> Teid_impl_Doc { lam_936(__c0.clone(), _a0) }) as Arc<dyn Fn(u8) -> Teid_impl_Doc>) };
}

pub fn lam_941(mut cp_942: Teid_impl_Doc, mut a0: Arc<Vec<Teid_impl_Counter>>) -> Teid_impl_Doc {
let mut v_943: Arc<Vec<Teid_impl_Sprite>> = Arc::new(Vec::new());
let mut v_944: Arc<Vec<Teid_impl_Counter>> = Arc::new(Vec::new());
let mut v_945: u8 = 0u8;
v_943 = cp_942.f0.clone();
v_944 = cp_942.f1.clone();
v_945 = cp_942.f2.clone();
return Teid_impl_Doc { f1: a0.clone(), ..cp_942.clone() };
}

pub fn k_eid_impl_doc_725(mut a0: Teid_impl_Doc) -> Arc<dyn Fn(Arc<Vec<Teid_impl_Counter>>) -> Teid_impl_Doc> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: Arc<Vec<Teid_impl_Counter>>| -> Teid_impl_Doc { lam_941(__c0.clone(), _a0) }) as Arc<dyn Fn(Arc<Vec<Teid_impl_Counter>>) -> Teid_impl_Doc>) };
}

pub fn lam_946(mut cp_947: Teid_impl_Doc, mut a0: Arc<Vec<Teid_impl_Sprite>>) -> Teid_impl_Doc {
let mut v_948: Arc<Vec<Teid_impl_Sprite>> = Arc::new(Vec::new());
let mut v_949: Arc<Vec<Teid_impl_Counter>> = Arc::new(Vec::new());
let mut v_950: u8 = 0u8;
v_948 = cp_947.f0.clone();
v_949 = cp_947.f1.clone();
v_950 = cp_947.f2.clone();
return Teid_impl_Doc { f0: a0.clone(), ..cp_947.clone() };
}

pub fn k_eid_impl_doc_726(mut a0: Teid_impl_Doc) -> Arc<dyn Fn(Arc<Vec<Teid_impl_Sprite>>) -> Teid_impl_Doc> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: Arc<Vec<Teid_impl_Sprite>>| -> Teid_impl_Doc { lam_946(__c0.clone(), _a0) }) as Arc<dyn Fn(Arc<Vec<Teid_impl_Sprite>>) -> Teid_impl_Doc>) };
}

pub fn k_eid_impl_doc_728(mut a0: Teid_impl_Doc) -> Arc<Vec<Teid_impl_Sprite>> {
let mut v_951: Arc<Vec<Teid_impl_Sprite>> = Arc::new(Vec::new());
let mut v_952: Arc<Vec<Teid_impl_Counter>> = Arc::new(Vec::new());
let mut v_953: u8 = 0u8;
v_951 = a0.f0.clone();
v_952 = a0.f1.clone();
v_953 = a0.f2.clone();
return v_951.clone();
}

pub fn lam_964(mut cp_967: u64, mut cp_969: Arc<Vec<Teid_impl_Counter>>, mut a0: Teid_impl_Counter) -> Arc<Vec<Teid_impl_Counter>> {
let mut v_965: u64 = 0u64;
let mut v_966: u64 = 0u64;
let mut t_968: u8 = 0u8;
let mut r_970: Arc<Vec<Teid_impl_Counter>> = Arc::new(Vec::new());
v_965 = a0.f0.clone();
v_966 = a0.f1.clone();
t_968 = (((v_965) == (cp_967)) as u8);
if (t_968) != 0 {
r_970 = cp_969.clone();
} else {
r_970 = { let mut __t = cp_969.clone(); let __v = a0.clone(); Arc::make_mut(&mut __t).push(__v); __t };
}
return r_970.clone();
}

pub fn lam_963(mut cp_971: u64, mut a0: Arc<Vec<Teid_impl_Counter>>) -> Arc<dyn Fn(Teid_impl_Counter) -> Arc<Vec<Teid_impl_Counter>>> {
return { let __c0 = cp_971; let __c1 = a0.clone(); (Arc::new(move |_a0: Teid_impl_Counter| -> Arc<Vec<Teid_impl_Counter>> { lam_964(__c0.clone(), __c1.clone(), _a0) }) as Arc<dyn Fn(Teid_impl_Counter) -> Arc<Vec<Teid_impl_Counter>>>) };
}

pub fn lam_955(mut cp_956: u64, mut cp_957: Arc<Vec<Teid_impl_Counter>>, mut a0: u64) -> Arc<Vec<Teid_impl_Counter>> {
let mut t_958: Arc<dyn Fn(u64) -> u64> = (Arc::new(|_p0: u64| -> u64 { __nm_trap() }) as Arc<dyn Fn(u64) -> u64>);
let mut t_959: u64 = 0u64;
let mut t_960: u64 = 0u64;
let mut x_961: Teid_impl_Counter = Teid_impl_Counter { f0: 0u64, f1: 0u64 };
let mut t_962: Arc<Vec<Teid_impl_Counter>> = Arc::new(Vec::new());
let mut t_972: Arc<dyn Fn(Arc<Vec<Teid_impl_Counter>>) -> Arc<dyn Fn(Teid_impl_Counter) -> Arc<Vec<Teid_impl_Counter>>>> = (Arc::new(|_p0: Arc<Vec<Teid_impl_Counter>>| -> Arc<dyn Fn(Teid_impl_Counter) -> Arc<Vec<Teid_impl_Counter>>> { __nm_trap() }) as Arc<dyn Fn(Arc<Vec<Teid_impl_Counter>>) -> Arc<dyn Fn(Teid_impl_Counter) -> Arc<Vec<Teid_impl_Counter>>>>);
let mut t_973: Arc<Vec<Teid_impl_Counter>> = Arc::new(Vec::new());
let mut t_974: Arc<dyn Fn(Teid_impl_Counter) -> Arc<Vec<Teid_impl_Counter>>> = (Arc::new(|_p0: Teid_impl_Counter| -> Arc<Vec<Teid_impl_Counter>> { __nm_trap() }) as Arc<dyn Fn(Teid_impl_Counter) -> Arc<Vec<Teid_impl_Counter>>>);
let mut t_975: u64 = 0u64;
let mut t_976: u64 = 0u64;
let mut x_978: Arc<Vec<Teid_impl_Counter>> = Arc::new(Vec::new());
t_958 = k_eid_impl_cou_341(cp_957.clone());
t_959 = (&*(t_958.clone()))(cp_956);
t_960 = (t_959).wrapping_add(a0);
x_961 = Teid_impl_Counter { f0: cp_956, f1: t_960 };
t_962 = Arc::new(Vec::<Teid_impl_Counter>::new());
t_972 = { let __c0 = cp_956; (Arc::new(move |_a0: Arc<Vec<Teid_impl_Counter>>| -> Arc<dyn Fn(Teid_impl_Counter) -> Arc<Vec<Teid_impl_Counter>>> { lam_963(__c0.clone(), _a0) }) as Arc<dyn Fn(Arc<Vec<Teid_impl_Counter>>) -> Arc<dyn Fn(Teid_impl_Counter) -> Arc<Vec<Teid_impl_Counter>>>>) };
t_973 = t_962.clone();
t_975 = 0u64;
t_976 = (cp_957.len() as u64);
'l_L_977: loop {
if ((((t_975) >= (t_976)) as u8)) != 0 {
break 'l_L_977;
} else {
}
t_974 = (&*(t_972.clone()))(t_973.clone());
t_973 = (&*(t_974.clone()))(cp_957[__nm_ix(t_975)].clone());
t_975 = (t_975).wrapping_add(1u64);
}
x_978 = t_973.clone();
return { let mut __t = x_978.clone(); let __v = x_961.clone(); Arc::make_mut(&mut __t).push(__v); __t };
}

pub fn lam_954(mut cp_979: Arc<Vec<Teid_impl_Counter>>, mut a0: u64) -> Arc<dyn Fn(u64) -> Arc<Vec<Teid_impl_Counter>>> {
return { let __c0 = a0; let __c1 = cp_979.clone(); (Arc::new(move |_a0: u64| -> Arc<Vec<Teid_impl_Counter>> { lam_955(__c0.clone(), __c1.clone(), _a0) }) as Arc<dyn Fn(u64) -> Arc<Vec<Teid_impl_Counter>>>) };
}

pub fn k_eid_impl_cou_733(mut a0: Arc<Vec<Teid_impl_Counter>>) -> Arc<dyn Fn(u64) -> Arc<dyn Fn(u64) -> Arc<Vec<Teid_impl_Counter>>>> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: u64| -> Arc<dyn Fn(u64) -> Arc<Vec<Teid_impl_Counter>>> { lam_954(__c0.clone(), _a0) }) as Arc<dyn Fn(u64) -> Arc<dyn Fn(u64) -> Arc<Vec<Teid_impl_Counter>>>>) };
}

pub fn lam_980(mut cp_982: Arc<Vec<Teid_impl_Timer>>, mut a0: u64) -> Arc<Vec<Teid_impl_Timer>> {
let mut t_983: Arc<dyn Fn(Arc<str>) -> u8> = (Arc::new(|_p0: Arc<str>| -> u8 { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> u8>);
let mut t_984: u8 = 0u8;
let mut t_985: u64 = 0u64;
let mut t_986: Teid_impl_Timer = Teid_impl_Timer { f0: Arc::<str>::from(""), f1: 0u64 };
let mut r_987: Arc<Vec<Teid_impl_Timer>> = Arc::new(Vec::new());
t_983 = k_eid_impl_tim_981(cp_982.clone());
t_984 = (&*(t_983.clone()))(Arc::<str>::from("autosave"));
if (t_984) != 0 {
r_987 = cp_982.clone();
} else {
t_985 = (a0).wrapping_add(5000u64);
t_986 = Teid_impl_Timer { f0: Arc::<str>::from("autosave"), f1: t_985 };
r_987 = { let mut __t = cp_982.clone(); let __v = t_986.clone(); Arc::make_mut(&mut __t).push(__v); __t };
}
return r_987.clone();
}

pub fn k_eid_impl_tim_742(mut a0: Arc<Vec<Teid_impl_Timer>>) -> Arc<dyn Fn(u64) -> Arc<Vec<Teid_impl_Timer>>> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: u64| -> Arc<Vec<Teid_impl_Timer>> { lam_980(__c0.clone(), _a0) }) as Arc<dyn Fn(u64) -> Arc<Vec<Teid_impl_Timer>>>) };
}

pub fn lam_988(mut cp_989: Teid_impl_AppState, mut a0: Teid_impl_Doc) -> Teid_impl_AppState {
let mut v_990: Teid_impl_Ui = Teid_impl_Ui { f0: 0i64, f1: 0i64, f2: Arc::<str>::from(""), f3: Teid_type_ColorMode { v: Arc::new(__nm_Teid_type_ColorMode::C0) }, f4: 0u32, f5: Arc::<str>::from("") };
let mut v_991: Teid_impl_Doc = Teid_impl_Doc { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: 0u8 };
let mut v_992: Teid_impl_Session = Teid_impl_Session { f0: Arc::new(Vec::new()), f1: Arc::new(Vec::new()), f2: Teid_Option_2 { v: Arc::new(__nm_Teid_Option_2::C0) }, f3: 0u64, f4: 0u8 };
v_990 = cp_989.f0.clone();
v_991 = cp_989.f1.clone();
v_992 = cp_989.f2.clone();
return Teid_impl_AppState { f1: a0.clone(), ..cp_989.clone() };
}

pub fn k_eid_impl_st__757(mut a0: Teid_impl_AppState) -> Arc<dyn Fn(Teid_impl_Doc) -> Teid_impl_AppState> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: Teid_impl_Doc| -> Teid_impl_AppState { lam_988(__c0.clone(), _a0) }) as Arc<dyn Fn(Teid_impl_Doc) -> Teid_impl_AppState>) };
}

pub fn lam_993(mut cp_994: u8, mut a0: Arc<Vec<Teid_type_PaletteEntry>>) -> Arc<Vec<Teid_type_PaletteEntry>> {
let mut t_995: u8 = 0u8;
let mut t_996: u8 = 0u8;
let mut t_997: Arc<dyn Fn(Arc<Vec<Teid_type_PaletteEntry>>) -> Arc<Vec<Teid_type_PaletteEntry>>> = (Arc::new(|_p0: Arc<Vec<Teid_type_PaletteEntry>>| -> Arc<Vec<Teid_type_PaletteEntry>> { __nm_trap() }) as Arc<dyn Fn(Arc<Vec<Teid_type_PaletteEntry>>) -> Arc<Vec<Teid_type_PaletteEntry>>>);
let mut t_999: Teid_type_PaletteEntry = Teid_type_PaletteEntry { f0: Teid_type_Rgba8 { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f1: Teid_Option_1 { v: Arc::new(__nm_Teid_Option_1::C0) } };
let mut t_1000: Arc<Vec<Teid_type_PaletteEntry>> = Arc::new(Vec::new());
let mut r_1001: Arc<Vec<Teid_type_PaletteEntry>> = Arc::new(Vec::new());
t_995 = (((cp_994) < (16u8)) as u8);
if (t_995) != 0 {
t_996 = (cp_994).wrapping_add(1u8);
t_997 = k_eid_impl_pal_780(t_996);
t_999 = k_eid_impl_pal_998(cp_994);
t_1000 = { let mut __t = a0.clone(); let __v = t_999.clone(); Arc::make_mut(&mut __t).push(__v); __t };
r_1001 = (&*(t_997.clone()))(t_1000.clone());
} else {
r_1001 = a0.clone();
}
return r_1001.clone();
}

pub fn k_eid_impl_pal_780(mut a0: u8) -> Arc<dyn Fn(Arc<Vec<Teid_type_PaletteEntry>>) -> Arc<Vec<Teid_type_PaletteEntry>>> {
return { let __c0 = a0; (Arc::new(move |_a0: Arc<Vec<Teid_type_PaletteEntry>>| -> Arc<Vec<Teid_type_PaletteEntry>> { lam_993(__c0.clone(), _a0) }) as Arc<dyn Fn(Arc<Vec<Teid_type_PaletteEntry>>) -> Arc<Vec<Teid_type_PaletteEntry>>>) };
}

pub fn lam_1002(mut cp_1003: u8, mut a0: u32) -> u32 {
let mut t_1004: u32 = 0u32;
t_1004 = ((cp_1003) as u32);
if ((((a0) >= (32u32)) as u8)) != 0 {
__nm_fail(&*(Arc::<str>::from("shift amount out of range")));
} else {
}
return (t_1004).wrapping_shl((a0) as u32);
}

pub fn k_eid_impl_pal_860(mut a0: u8) -> Arc<dyn Fn(u32) -> u32> {
return { let __c0 = a0; (Arc::new(move |_a0: u32| -> u32 { lam_1002(__c0.clone(), _a0) }) as Arc<dyn Fn(u32) -> u32>) };
}

pub fn k_eid_impl_num_876(mut a0: u8) -> Arc<str> {
let mut t_1005: Big = Big::default();
t_1005 = __nm_bofu(((a0) as u128));
return __nm_bdec(t_1005.clone());
}

pub fn lam_1009(mut cp_1012: u8, mut cp_1013: Arc<str>, mut a0: Teid_impl_Timer) -> u8 {
let mut v_1010: Arc<str> = Arc::<str>::from("");
let mut v_1011: u64 = 0u64;
let mut t_1014: u8 = 0u8;
v_1010 = a0.f0.clone();
v_1011 = a0.f1.clone();
t_1014 = __nm_seq(&*(v_1010.clone()), &*(cp_1013.clone()));
return ((cp_1012) | (t_1014));
}

pub fn lam_1008(mut cp_1015: Arc<str>, mut a0: u8) -> Arc<dyn Fn(Teid_impl_Timer) -> u8> {
return { let __c0 = a0; let __c1 = cp_1015.clone(); (Arc::new(move |_a0: Teid_impl_Timer| -> u8 { lam_1009(__c0.clone(), __c1.clone(), _a0) }) as Arc<dyn Fn(Teid_impl_Timer) -> u8>) };
}

pub fn lam_1006(mut cp_1007: Arc<Vec<Teid_impl_Timer>>, mut a0: Arc<str>) -> u8 {
let mut t_1016: Arc<dyn Fn(u8) -> Arc<dyn Fn(Teid_impl_Timer) -> u8>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(Teid_impl_Timer) -> u8> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(Teid_impl_Timer) -> u8>>);
let mut t_1017: u8 = 0u8;
let mut t_1018: Arc<dyn Fn(Teid_impl_Timer) -> u8> = (Arc::new(|_p0: Teid_impl_Timer| -> u8 { __nm_trap() }) as Arc<dyn Fn(Teid_impl_Timer) -> u8>);
let mut t_1019: u64 = 0u64;
let mut t_1020: u64 = 0u64;
t_1016 = { let __c0 = a0.clone(); (Arc::new(move |_a0: u8| -> Arc<dyn Fn(Teid_impl_Timer) -> u8> { lam_1008(__c0.clone(), _a0) }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(Teid_impl_Timer) -> u8>>) };
t_1017 = 0u8;
t_1019 = 0u64;
t_1020 = (cp_1007.len() as u64);
'l_L_1021: loop {
if ((((t_1019) >= (t_1020)) as u8)) != 0 {
break 'l_L_1021;
} else {
}
t_1018 = (&*(t_1016.clone()))(t_1017);
t_1017 = (&*(t_1018.clone()))(cp_1007[__nm_ix(t_1019)].clone());
t_1019 = (t_1019).wrapping_add(1u64);
}
return t_1017;
}

pub fn k_eid_impl_tim_981(mut a0: Arc<Vec<Teid_impl_Timer>>) -> Arc<dyn Fn(Arc<str>) -> u8> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: Arc<str>| -> u8 { lam_1006(__c0.clone(), _a0) }) as Arc<dyn Fn(Arc<str>) -> u8>) };
}

pub fn k_eid_impl_pal_998(mut a0: u8) -> Teid_type_PaletteEntry {
let mut x_1022: u8 = 0u8;
let mut t_1023: Teid_type_Rgba8 = Teid_type_Rgba8 { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_1024: Teid_Option_1 = Teid_Option_1 { v: Arc::new(__nm_Teid_Option_1::C0) };
x_1022 = (17u8).wrapping_mul(a0);
t_1023 = Teid_type_Rgba8 { f0: x_1022, f1: x_1022, f2: x_1022, f3: 255u8 };
t_1024 = Teid_Option_1 { v: Arc::new(__nm_Teid_Option_1::C0) };
return Teid_type_PaletteEntry { f0: t_1023.clone(), f1: t_1024.clone() };
}

