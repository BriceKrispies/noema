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
let mut t_2: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Frame>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Frame> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Frame>>);
let mut t_3: Arc<dyn Fn(i32) -> Tstd_ui_Frame> = (Arc::new(|_p0: i32| -> Tstd_ui_Frame { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Frame>);
t_2 = k_ui_demo_view_1(a0.clone());
t_3 = (&*(t_2.clone()))(a1);
return (&*(t_3.clone()))(a2);
}

pub fn k_ui_demo_init_0() -> Tui_demo_State {
let mut t_4: Big = Big::default();
let mut t_5: Big = Big::default();
let mut t_6: Big = Big::default();
t_4 = __nm_blit(&*(Arc::<str>::from("0")));
t_5 = __nm_blit(&*(Arc::<str>::from("0")));
t_6 = __nm_blit(&*(Arc::<str>::from("0")));
return Tui_demo_State { f0: t_4.clone(), f1: (7u64 as i64), f2: Arc::<str>::from("Noema"), f3: t_5.clone(), f4: t_6.clone() };
}

pub fn lam_8(mut cp_9: Tui_demo_State, mut cp_19: i32, mut a0: i32) -> Tstd_ui_Frame {
let mut v_10: Big = Big::default();
let mut v_11: i64 = 0i64;
let mut v_12: Arc<str> = Arc::<str>::from("");
let mut v_13: Big = Big::default();
let mut v_14: Big = Big::default();
let mut t_15: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_17: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_18: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_20: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_21: Tstd_ui_Rect = Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 };
let mut t_23: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_24: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_25: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_26: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_27: Tstd_ui_Node = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 }, Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 })) };
let mut t_28: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_29: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_30: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_31: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_32: Tstd_ui_Rect = Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 };
let mut t_34: Arc<Vec<Tstd_ui_Menu>> = Arc::new(Vec::new());
let mut t_35: Tstd_ui_Node = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 }, Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 })) };
let mut t_36: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_37: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_38: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_39: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_40: Tstd_ui_Rect = Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 };
let mut t_41: Tstd_ui_Font = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
let mut t_42: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_43: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_44: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_45: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_46: Tstd_ui_Text = Tstd_ui_Text { f0: Arc::<str>::from(""), f1: 0.0f64, f2: Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) }, f3: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 } };
let mut t_47: Tstd_ui_Align = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
let mut t_48: Tstd_ui_Align = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
let mut t_49: Tstd_ui_Node = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 }, Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 })) };
let mut t_50: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_51: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_52: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_53: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_54: Tstd_ui_Rect = Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 };
let mut t_56: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_58: Arc<str> = Arc::<str>::from("");
let mut t_59: Arc<str> = Arc::<str>::from("");
let mut t_60: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_61: Arc<str> = Arc::<str>::from("");
let mut t_62: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_63: Arc<str> = Arc::<str>::from("");
let mut t_64: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_65: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_66: Big = Big::default();
let mut t_67: Arc<str> = Arc::<str>::from("");
let mut t_68: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_69: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_70: Big = Big::default();
let mut t_71: Arc<str> = Arc::<str>::from("");
let mut t_72: Arc<str> = Arc::<str>::from("");
let mut t_73: Arc<str> = Arc::<str>::from("");
let mut t_74: Arc<str> = Arc::<str>::from("");
let mut t_75: Arc<str> = Arc::<str>::from("");
let mut t_76: Arc<str> = Arc::<str>::from("");
let mut t_77: Tstd_ui_Font = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
let mut t_78: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_79: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_80: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_81: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_82: Tstd_ui_Text = Tstd_ui_Text { f0: Arc::<str>::from(""), f1: 0.0f64, f2: Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) }, f3: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 } };
let mut t_83: Tstd_ui_Align = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
let mut t_84: Tstd_ui_Align = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
let mut t_85: Tstd_ui_Node = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 }, Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 })) };
let mut t_86: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_87: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_88: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_89: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_90: Tstd_ui_Rect = Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 };
let mut t_92: Tstd_ui_Label = Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") };
let mut t_93: Tstd_ui_Font = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
let mut t_94: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_95: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_96: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_97: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_98: Tstd_ui_Text = Tstd_ui_Text { f0: Arc::<str>::from(""), f1: 0.0f64, f2: Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) }, f3: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 } };
let mut t_99: Big = Big::default();
let mut t_100: u8 = 0u8;
let mut t_101: Tstd_ui_Node = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 }, Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 })) };
let mut t_102: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_103: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_104: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_105: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_106: Tstd_ui_Rect = Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 };
let mut t_107: Tstd_ui_Label = Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") };
let mut t_108: Tstd_ui_Font = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
let mut t_109: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_110: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_111: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_112: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_113: Tstd_ui_Text = Tstd_ui_Text { f0: Arc::<str>::from(""), f1: 0.0f64, f2: Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) }, f3: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 } };
let mut t_114: Tstd_ui_Node = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 }, Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 })) };
let mut t_115: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_116: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_117: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_118: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_119: Tstd_ui_Rect = Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 };
let mut t_120: Tstd_ui_Label = Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") };
let mut t_121: Tstd_ui_Node = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 }, Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 })) };
let mut t_122: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_123: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_124: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_125: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_126: Tstd_ui_Rect = Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 };
let mut t_127: Tstd_ui_Label = Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") };
let mut t_128: Tstd_ui_Node = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 }, Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 })) };
let mut t_129: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_130: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_131: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_132: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_133: Tstd_ui_Rect = Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 };
let mut t_134: Tstd_ui_Label = Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") };
let mut t_135: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_137: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_138: u32 = 0u32;
let mut t_139: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_140: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_141: u32 = 0u32;
let mut t_142: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_143: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_144: u32 = 0u32;
let mut t_145: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_146: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_147: u32 = 0u32;
let mut t_148: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_149: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_150: u32 = 0u32;
let mut t_151: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_152: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_153: u32 = 0u32;
let mut t_154: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_155: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_156: u32 = 0u32;
let mut t_157: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_158: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_159: u32 = 0u32;
let mut t_160: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_161: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_162: u32 = 0u32;
let mut t_163: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_164: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_165: u32 = 0u32;
let mut t_166: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_167: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_168: u32 = 0u32;
let mut t_169: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_170: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_171: u32 = 0u32;
let mut t_172: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_173: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_174: u32 = 0u32;
let mut t_175: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_176: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_177: u32 = 0u32;
let mut t_178: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_179: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_180: u32 = 0u32;
let mut t_181: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_182: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_183: u32 = 0u32;
let mut t_184: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_185: Tstd_ui_Node = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 }, Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 })) };
let mut t_186: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_187: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_188: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_189: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_190: Tstd_ui_Rect = Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 };
let mut t_191: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_192: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_193: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_194: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_195: Tstd_ui_Node = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 }, Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 })) };
let mut t_196: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_197: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_198: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_199: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_200: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_201: Tstd_ui_Node = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 }, Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 })) };
let mut t_202: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_203: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_204: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_205: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_206: Tstd_ui_Rect = Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 };
let mut t_207: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_208: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_209: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_210: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_211: Tstd_ui_Rect = Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 };
let mut t_212: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_213: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_214: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_215: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_216: Tstd_ui_Node = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 }, Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 })) };
let mut t_217: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_218: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_219: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_220: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_221: Tstd_ui_Rect = Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 };
let mut t_222: Tstd_ui_Font = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
let mut t_223: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_224: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_225: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_226: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_227: Tstd_ui_Text = Tstd_ui_Text { f0: Arc::<str>::from(""), f1: 0.0f64, f2: Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) }, f3: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 } };
let mut t_228: Tstd_ui_Align = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
let mut t_229: Tstd_ui_Align = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
let mut t_230: Tstd_ui_Node = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 }, Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 })) };
let mut t_231: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_232: Tstd_ui_Node = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 }, Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 })) };
let mut t_233: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_234: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_235: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_236: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_237: Tstd_ui_Rect = Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 };
let mut t_238: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_239: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_240: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_241: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_242: Tstd_ui_Node = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 }, Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 })) };
let mut t_243: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_244: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_245: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_246: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_247: Tstd_ui_Rect = Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 };
let mut t_248: Tstd_ui_Font = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
let mut t_249: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_250: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_251: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_252: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_253: Tstd_ui_Text = Tstd_ui_Text { f0: Arc::<str>::from(""), f1: 0.0f64, f2: Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) }, f3: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 } };
let mut t_254: Tstd_ui_Align = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
let mut t_255: Tstd_ui_Align = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
let mut t_256: Tstd_ui_Node = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 }, Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 })) };
let mut t_257: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_258: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_259: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_260: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_261: Tstd_ui_Rect = Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 };
let mut t_262: Tstd_ui_Font = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
let mut t_263: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_264: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_265: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_266: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_267: Tstd_ui_Text = Tstd_ui_Text { f0: Arc::<str>::from(""), f1: 0.0f64, f2: Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) }, f3: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 } };
let mut t_268: Tstd_ui_Align = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
let mut t_269: Tstd_ui_Align = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
let mut t_270: Tstd_ui_Node = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 }, Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 })) };
let mut t_271: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_272: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_273: i32 = 0i32;
let mut t_274: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_275: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_276: Tstd_ui_Rect = Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 };
let mut t_277: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_278: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_279: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_280: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_281: Tstd_ui_Node = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 }, Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 })) };
let mut t_282: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_283: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_284: i32 = 0i32;
let mut t_285: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_286: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_287: Tstd_ui_Rect = Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 };
let mut t_288: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_289: Arc<str> = Arc::<str>::from("");
let mut t_290: Tstd_ui_Font = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
let mut t_291: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_292: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_293: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_294: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_295: Tstd_ui_Text = Tstd_ui_Text { f0: Arc::<str>::from(""), f1: 0.0f64, f2: Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) }, f3: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 } };
let mut t_296: Tstd_ui_Align = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
let mut t_297: Tstd_ui_Align = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
let mut t_298: Tstd_ui_Node = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 }, Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 })) };
let mut x_299: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_301: Arc<dyn Fn(i32) -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>>);
let mut t_302: Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node> = (Arc::new(|_p0: Arc<str>| -> Tstd_ui_Node { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>);
let mut t_303: Tstd_ui_Node = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 }, Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 })) };
let mut t_304: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_305: Arc<dyn Fn(i32) -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>>);
let mut t_306: Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node> = (Arc::new(|_p0: Arc<str>| -> Tstd_ui_Node { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>);
let mut t_307: Tstd_ui_Node = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 }, Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 })) };
let mut t_308: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_309: Arc<dyn Fn(i32) -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>>);
let mut t_310: Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node> = (Arc::new(|_p0: Arc<str>| -> Tstd_ui_Node { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>);
let mut t_311: Tstd_ui_Node = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 }, Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 })) };
let mut x_312: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_314: Tstd_ui_Style = Tstd_ui_Style { f0: 0u8, f1: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f2: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f3: 0.0f64, f4: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f5: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f6: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f7: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f8: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f9: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f10: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f11: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f12: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f13: 0.0f64, f14: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f15: Arc::new(Vec::new()), f16: 0.0f64, f17: 0.0f64, f18: 0.0f64, f19: 0.0f64, f20: 0.0f64, f21: 0.0f64, f22: 0.0f64, f23: 0.0f64, f24: 0.0f64, f25: 0.0f64, f26: 0.0f64, f27: Arc::new(Vec::new()), f28: 0.0f64 };
let mut t_315: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_316: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_317: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_318: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
v_10 = cp_9.f0.clone();
v_11 = cp_9.f1.clone();
v_12 = cp_9.f2.clone();
v_13 = cp_9.f3.clone();
v_14 = cp_9.f4.clone();
t_15 = Arc::new(Vec::<Tstd_ui_Node>::new());
t_17 = k_ui_demo_rc_16((0u32 as i32));
t_18 = (&*(t_17.clone()))((0u32 as i32));
t_20 = (&*(t_18.clone()))(cp_19);
t_21 = (&*(t_20.clone()))((34u32 as i32));
t_23 = k_ui_demo_col_22(38u8);
t_24 = (&*(t_23.clone()))(43u8);
t_25 = (&*(t_24.clone()))(54u8);
t_26 = (&*(t_25.clone()))(255u8);
t_27 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(t_21.clone(), t_26.clone())) };
t_28 = { let mut __t = t_15.clone(); let __v = t_27.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_29 = k_ui_demo_rc_16((0u32 as i32));
t_30 = (&*(t_29.clone()))((0u32 as i32));
t_31 = (&*(t_30.clone()))(cp_19);
t_32 = (&*(t_31.clone()))((34u32 as i32));
t_34 = k_ui_demo_menu_33();
t_35 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C9(t_32.clone(), t_34.clone())) };
t_36 = { let mut __t = t_28.clone(); let __v = t_35.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_37 = k_ui_demo_rc_16((16u32 as i32));
t_38 = (&*(t_37.clone()))((44u32 as i32));
t_39 = (&*(t_38.clone()))((420u32 as i32));
t_40 = (&*(t_39.clone()))((36u32 as i32));
t_41 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_42 = k_ui_demo_col_22(240u8);
t_43 = (&*(t_42.clone()))(244u8);
t_44 = (&*(t_43.clone()))(250u8);
t_45 = (&*(t_44.clone()))(255u8);
t_46 = Tstd_ui_Text { f0: Arc::<str>::from("Noema UI demo"), f1: f64::from_bits(4627448617123184640u64), f2: t_41.clone(), f3: t_45.clone() };
t_47 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
t_48 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C1) };
t_49 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_40.clone(), t_46.clone(), t_47.clone(), t_48.clone())) };
t_50 = { let mut __t = t_36.clone(); let __v = t_49.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_51 = k_ui_demo_rc_16((16u32 as i32));
t_52 = (&*(t_51.clone()))((84u32 as i32));
t_53 = (&*(t_52.clone()))((640u32 as i32));
t_54 = (&*(t_53.clone()))((24u32 as i32));
t_56 = k_ui_demo_cat_55(Arc::<str>::from("Clicks "));
t_58 = k_ui_demo_num__57(v_10.clone());
t_59 = (&*(t_56.clone()))(t_58.clone());
t_60 = k_ui_demo_cat_55(t_59.clone());
t_61 = (&*(t_60.clone()))(Arc::<str>::from(", menu picks "));
t_62 = k_ui_demo_cat_55(t_61.clone());
t_63 = k_ui_demo_num__57(v_13.clone());
t_64 = k_ui_demo_cat_55(t_63.clone());
t_65 = k_ui_demo_cat_55(Arc::<str>::from(", window "));
t_66 = __nm_bofs(((cp_19) as i128));
t_67 = k_ui_demo_num__57(t_66.clone());
t_68 = k_ui_demo_cat_55(t_67.clone());
t_69 = k_ui_demo_cat_55(Arc::<str>::from(" x "));
t_70 = __nm_bofs(((a0) as i128));
t_71 = k_ui_demo_num__57(t_70.clone());
t_72 = (&*(t_69.clone()))(t_71.clone());
t_73 = (&*(t_68.clone()))(t_72.clone());
t_74 = (&*(t_65.clone()))(t_73.clone());
t_75 = (&*(t_64.clone()))(t_74.clone());
t_76 = (&*(t_62.clone()))(t_75.clone());
t_77 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C1) };
t_78 = k_ui_demo_col_22(170u8);
t_79 = (&*(t_78.clone()))(180u8);
t_80 = (&*(t_79.clone()))(196u8);
t_81 = (&*(t_80.clone()))(255u8);
t_82 = Tstd_ui_Text { f0: t_76.clone(), f1: f64::from_bits(4624070917402656768u64), f2: t_77.clone(), f3: t_81.clone() };
t_83 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
t_84 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C1) };
t_85 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_54.clone(), t_82.clone(), t_83.clone(), t_84.clone())) };
t_86 = { let mut __t = t_50.clone(); let __v = t_85.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_87 = k_ui_demo_rc_16((16u32 as i32));
t_88 = (&*(t_87.clone()))((120u32 as i32));
t_89 = (&*(t_88.clone()))((150u32 as i32));
t_90 = (&*(t_89.clone()))((34u32 as i32));
t_92 = k_ui_demo_labe_91(Arc::<str>::from("Count clicks"));
t_93 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_94 = k_ui_demo_col_22(240u8);
t_95 = (&*(t_94.clone()))(244u8);
t_96 = (&*(t_95.clone()))(250u8);
t_97 = (&*(t_96.clone()))(255u8);
t_98 = Tstd_ui_Text { f0: Arc::<str>::from("Click me"), f1: f64::from_bits(4624633867356078080u64), f2: t_93.clone(), f3: t_97.clone() };
t_99 = __nm_blit(&*(Arc::<str>::from("0")));
t_100 = __nm_blt(t_99.clone(), v_10.clone());
t_101 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C4(1u32, t_90.clone(), t_92.clone(), t_98.clone(), 1u8, t_100)) };
t_102 = { let mut __t = t_86.clone(); let __v = t_101.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_103 = k_ui_demo_rc_16((176u32 as i32));
t_104 = (&*(t_103.clone()))((120u32 as i32));
t_105 = (&*(t_104.clone()))((150u32 as i32));
t_106 = (&*(t_105.clone()))((34u32 as i32));
t_107 = k_ui_demo_labe_91(Arc::<str>::from("Disabled button"));
t_108 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_109 = k_ui_demo_col_22(240u8);
t_110 = (&*(t_109.clone()))(244u8);
t_111 = (&*(t_110.clone()))(250u8);
t_112 = (&*(t_111.clone()))(255u8);
t_113 = Tstd_ui_Text { f0: Arc::<str>::from("Disabled"), f1: f64::from_bits(4624633867356078080u64), f2: t_108.clone(), f3: t_112.clone() };
t_114 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C4(2u32, t_106.clone(), t_107.clone(), t_113.clone(), 0u8, 0u8)) };
t_115 = { let mut __t = t_102.clone(); let __v = t_114.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_116 = k_ui_demo_rc_16((16u32 as i32));
t_117 = (&*(t_116.clone()))((170u32 as i32));
t_118 = (&*(t_117.clone()))((310u32 as i32));
t_119 = (&*(t_118.clone()))((30u32 as i32));
t_120 = k_ui_demo_labe_91(Arc::<str>::from("Name"));
t_121 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C5(3u32, t_119.clone(), t_120.clone(), v_12.clone())) };
t_122 = { let mut __t = t_115.clone(); let __v = t_121.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_123 = k_ui_demo_rc_16((16u32 as i32));
t_124 = (&*(t_123.clone()))((210u32 as i32));
t_125 = (&*(t_124.clone()))((150u32 as i32));
t_126 = (&*(t_125.clone()))((30u32 as i32));
t_127 = k_ui_demo_labe_91(Arc::<str>::from("Amount"));
t_128 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C6(4u32, t_126.clone(), t_127.clone(), v_11, (0u64 as i64), (100u64 as i64))) };
t_129 = { let mut __t = t_122.clone(); let __v = t_128.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_130 = k_ui_demo_rc_16((360u32 as i32));
t_131 = (&*(t_130.clone()))((120u32 as i32));
t_132 = (&*(t_131.clone()))((128u32 as i32));
t_133 = (&*(t_132.clone()))((128u32 as i32));
t_134 = k_ui_demo_labe_91(Arc::<str>::from("Pixels"));
t_135 = Arc::new(Vec::<u32>::new());
t_137 = k_ui_demo_pixe_136(v_14.clone());
t_138 = (&*(t_137.clone()))(4280827080u32);
t_139 = { let mut __t = t_135.clone(); let __v = t_138; Arc::make_mut(&mut __t).push(__v); __t };
t_140 = k_ui_demo_pixe_136(v_14.clone());
t_141 = (&*(t_140.clone()))(4280837290u32);
t_142 = { let mut __t = t_139.clone(); let __v = t_141; Arc::make_mut(&mut __t).push(__v); __t };
t_143 = k_ui_demo_pixe_136(v_14.clone());
t_144 = (&*(t_143.clone()))(4280847500u32);
t_145 = { let mut __t = t_142.clone(); let __v = t_144; Arc::make_mut(&mut __t).push(__v); __t };
t_146 = k_ui_demo_pixe_136(v_14.clone());
t_147 = (&*(t_146.clone()))(4280857710u32);
t_148 = { let mut __t = t_145.clone(); let __v = t_147; Arc::make_mut(&mut __t).push(__v); __t };
t_149 = k_ui_demo_pixe_136(v_14.clone());
t_150 = (&*(t_149.clone()))(4284103880u32);
t_151 = { let mut __t = t_148.clone(); let __v = t_150; Arc::make_mut(&mut __t).push(__v); __t };
t_152 = k_ui_demo_pixe_136(v_14.clone());
t_153 = (&*(t_152.clone()))(4284114090u32);
t_154 = { let mut __t = t_151.clone(); let __v = t_153; Arc::make_mut(&mut __t).push(__v); __t };
t_155 = k_ui_demo_pixe_136(v_14.clone());
t_156 = (&*(t_155.clone()))(4284124300u32);
t_157 = { let mut __t = t_154.clone(); let __v = t_156; Arc::make_mut(&mut __t).push(__v); __t };
t_158 = k_ui_demo_pixe_136(v_14.clone());
t_159 = (&*(t_158.clone()))(4284134510u32);
t_160 = { let mut __t = t_157.clone(); let __v = t_159; Arc::make_mut(&mut __t).push(__v); __t };
t_161 = k_ui_demo_pixe_136(v_14.clone());
t_162 = (&*(t_161.clone()))(4287380680u32);
t_163 = { let mut __t = t_160.clone(); let __v = t_162; Arc::make_mut(&mut __t).push(__v); __t };
t_164 = k_ui_demo_pixe_136(v_14.clone());
t_165 = (&*(t_164.clone()))(4287390890u32);
t_166 = { let mut __t = t_163.clone(); let __v = t_165; Arc::make_mut(&mut __t).push(__v); __t };
t_167 = k_ui_demo_pixe_136(v_14.clone());
t_168 = (&*(t_167.clone()))(4287401100u32);
t_169 = { let mut __t = t_166.clone(); let __v = t_168; Arc::make_mut(&mut __t).push(__v); __t };
t_170 = k_ui_demo_pixe_136(v_14.clone());
t_171 = (&*(t_170.clone()))(4287411310u32);
t_172 = { let mut __t = t_169.clone(); let __v = t_171; Arc::make_mut(&mut __t).push(__v); __t };
t_173 = k_ui_demo_pixe_136(v_14.clone());
t_174 = (&*(t_173.clone()))(4290657480u32);
t_175 = { let mut __t = t_172.clone(); let __v = t_174; Arc::make_mut(&mut __t).push(__v); __t };
t_176 = k_ui_demo_pixe_136(v_14.clone());
t_177 = (&*(t_176.clone()))(4290667690u32);
t_178 = { let mut __t = t_175.clone(); let __v = t_177; Arc::make_mut(&mut __t).push(__v); __t };
t_179 = k_ui_demo_pixe_136(v_14.clone());
t_180 = (&*(t_179.clone()))(4290677900u32);
t_181 = { let mut __t = t_178.clone(); let __v = t_180; Arc::make_mut(&mut __t).push(__v); __t };
t_182 = k_ui_demo_pixe_136(v_14.clone());
t_183 = (&*(t_182.clone()))(4290688110u32);
t_184 = { let mut __t = t_181.clone(); let __v = t_183; Arc::make_mut(&mut __t).push(__v); __t };
t_185 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C7(5u32, t_133.clone(), t_134.clone(), 4u32, 4u32, t_184.clone())) };
t_186 = { let mut __t = t_129.clone(); let __v = t_185.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_187 = k_ui_demo_rc_16((356u32 as i32));
t_188 = (&*(t_187.clone()))((116u32 as i32));
t_189 = (&*(t_188.clone()))((136u32 as i32));
t_190 = (&*(t_189.clone()))((136u32 as i32));
t_191 = k_ui_demo_col_22(110u8);
t_192 = (&*(t_191.clone()))(170u8);
t_193 = (&*(t_192.clone()))(255u8);
t_194 = (&*(t_193.clone()))(255u8);
t_195 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C1(t_190.clone(), f64::from_bits(4611686018427387904u64), t_194.clone())) };
t_196 = { let mut __t = t_186.clone(); let __v = t_195.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_197 = k_ui_demo_col_22(70u8);
t_198 = (&*(t_197.clone()))(78u8);
t_199 = (&*(t_198.clone()))(92u8);
t_200 = (&*(t_199.clone()))(255u8);
t_201 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C2((16u32 as i32), (270u32 as i32), (492u32 as i32), (270u32 as i32), f64::from_bits(4611686018427387904u64), t_200.clone())) };
t_202 = { let mut __t = t_196.clone(); let __v = t_201.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_203 = k_ui_demo_rc_16((16u32 as i32));
t_204 = (&*(t_203.clone()))((284u32 as i32));
t_205 = (&*(t_204.clone()))((200u32 as i32));
t_206 = (&*(t_205.clone()))((44u32 as i32));
t_207 = Arc::new(Vec::<Tstd_ui_Node>::new());
t_208 = k_ui_demo_rc_16((16u32 as i32));
t_209 = (&*(t_208.clone()))((284u32 as i32));
t_210 = (&*(t_209.clone()))((200u32 as i32));
t_211 = (&*(t_210.clone()))((44u32 as i32));
t_212 = k_ui_demo_col_22(48u8);
t_213 = (&*(t_212.clone()))(56u8);
t_214 = (&*(t_213.clone()))(70u8);
t_215 = (&*(t_214.clone()))(255u8);
t_216 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(t_211.clone(), t_215.clone())) };
t_217 = { let mut __t = t_207.clone(); let __v = t_216.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_218 = k_ui_demo_rc_16((24u32 as i32));
t_219 = (&*(t_218.clone()))((284u32 as i32));
t_220 = (&*(t_219.clone()))((600u32 as i32));
t_221 = (&*(t_220.clone()))((44u32 as i32));
t_222 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_223 = k_ui_demo_col_22(255u8);
t_224 = (&*(t_223.clone()))(220u8);
t_225 = (&*(t_224.clone()))(140u8);
t_226 = (&*(t_225.clone()))(255u8);
t_227 = Tstd_ui_Text { f0: Arc::<str>::from("This text is wider than its clip rectangle and is cut at the edge"), f1: f64::from_bits(4624633867356078080u64), f2: t_222.clone(), f3: t_226.clone() };
t_228 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
t_229 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C1) };
t_230 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_221.clone(), t_227.clone(), t_228.clone(), t_229.clone())) };
t_231 = { let mut __t = t_217.clone(); let __v = t_230.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_232 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C8(t_206.clone(), t_231.clone())) };
t_233 = { let mut __t = t_202.clone(); let __v = t_232.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_234 = k_ui_demo_rc_16((240u32 as i32));
t_235 = (&*(t_234.clone()))((284u32 as i32));
t_236 = (&*(t_235.clone()))((252u32 as i32));
t_237 = (&*(t_236.clone()))((44u32 as i32));
t_238 = k_ui_demo_col_22(140u8);
t_239 = (&*(t_238.clone()))(148u8);
t_240 = (&*(t_239.clone()))(162u8);
t_241 = (&*(t_240.clone()))(255u8);
t_242 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C1(t_237.clone(), f64::from_bits(4607182418800017408u64), t_241.clone())) };
t_243 = { let mut __t = t_233.clone(); let __v = t_242.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_244 = k_ui_demo_rc_16((240u32 as i32));
t_245 = (&*(t_244.clone()))((284u32 as i32));
t_246 = (&*(t_245.clone()))((252u32 as i32));
t_247 = (&*(t_246.clone()))((44u32 as i32));
t_248 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_249 = k_ui_demo_col_22(200u8);
t_250 = (&*(t_249.clone()))(255u8);
t_251 = (&*(t_250.clone()))(200u8);
t_252 = (&*(t_251.clone()))(255u8);
t_253 = Tstd_ui_Text { f0: Arc::<str>::from("Centered text"), f1: f64::from_bits(4624633867356078080u64), f2: t_248.clone(), f3: t_252.clone() };
t_254 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C1) };
t_255 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C1) };
t_256 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_247.clone(), t_253.clone(), t_254.clone(), t_255.clone())) };
t_257 = { let mut __t = t_243.clone(); let __v = t_256.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_258 = k_ui_demo_rc_16((16u32 as i32));
t_259 = (&*(t_258.clone()))((340u32 as i32));
t_260 = (&*(t_259.clone()))((476u32 as i32));
t_261 = (&*(t_260.clone()))((24u32 as i32));
t_262 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_263 = k_ui_demo_col_22(140u8);
t_264 = (&*(t_263.clone()))(148u8);
t_265 = (&*(t_264.clone()))(162u8);
t_266 = (&*(t_265.clone()))(255u8);
t_267 = Tstd_ui_Text { f0: Arc::<str>::from("Right aligned caption"), f1: f64::from_bits(4622945017495814144u64), f2: t_262.clone(), f3: t_266.clone() };
t_268 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C2) };
t_269 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
t_270 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_261.clone(), t_267.clone(), t_268.clone(), t_269.clone())) };
t_271 = { let mut __t = t_257.clone(); let __v = t_270.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_272 = k_ui_demo_rc_16((0u32 as i32));
t_273 = (a0).wrapping_sub((26u32 as i32));
t_274 = (&*(t_272.clone()))(t_273);
t_275 = (&*(t_274.clone()))(cp_19);
t_276 = (&*(t_275.clone()))((26u32 as i32));
t_277 = k_ui_demo_col_22(38u8);
t_278 = (&*(t_277.clone()))(43u8);
t_279 = (&*(t_278.clone()))(54u8);
t_280 = (&*(t_279.clone()))(255u8);
t_281 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(t_276.clone(), t_280.clone())) };
t_282 = { let mut __t = t_271.clone(); let __v = t_281.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_283 = k_ui_demo_rc_16((10u32 as i32));
t_284 = (a0).wrapping_sub((26u32 as i32));
t_285 = (&*(t_283.clone()))(t_284);
t_286 = (&*(t_285.clone()))(cp_19);
t_287 = (&*(t_286.clone()))((26u32 as i32));
t_288 = k_ui_demo_cat_55(Arc::<str>::from("Name: "));
t_289 = (&*(t_288.clone()))(v_12.clone());
t_290 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_291 = k_ui_demo_col_22(170u8);
t_292 = (&*(t_291.clone()))(180u8);
t_293 = (&*(t_292.clone()))(196u8);
t_294 = (&*(t_293.clone()))(255u8);
t_295 = Tstd_ui_Text { f0: t_289.clone(), f1: f64::from_bits(4622945017495814144u64), f2: t_290.clone(), f3: t_294.clone() };
t_296 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
t_297 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C1) };
t_298 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_287.clone(), t_295.clone(), t_296.clone(), t_297.clone())) };
x_299 = { let mut __t = t_282.clone(); let __v = t_298.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_301 = k_ui_demo_btn_300(6u32);
t_302 = (&*(t_301.clone()))((16u32 as i32));
t_303 = (&*(t_302.clone()))(Arc::<str>::from("Open URL"));
t_304 = { let mut __t = x_299.clone(); let __v = t_303.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_305 = k_ui_demo_btn_300(7u32);
t_306 = (&*(t_305.clone()))((176u32 as i32));
t_307 = (&*(t_306.clone()))(Arc::<str>::from("Pick file"));
t_308 = { let mut __t = t_304.clone(); let __v = t_307.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_309 = k_ui_demo_btn_300(8u32);
t_310 = (&*(t_309.clone()))((336u32 as i32));
t_311 = (&*(t_310.clone()))(Arc::<str>::from("Write file"));
x_312 = { let mut __t = t_308.clone(); let __v = t_311.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_314 = k_ui_demo_styl_313();
t_315 = k_ui_demo_col_22(26u8);
t_316 = (&*(t_315.clone()))(29u8);
t_317 = (&*(t_316.clone()))(36u8);
t_318 = (&*(t_317.clone()))(255u8);
return Tstd_ui_Frame { f0: t_314.clone(), f1: t_318.clone(), f2: x_312.clone(), f3: Arc::<str>::from("Noema UI demo") };
}

pub fn lam_7(mut cp_319: Tui_demo_State, mut a0: i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Frame> {
return { let __c0 = cp_319.clone(); let __c1 = a0; (Arc::new(move |_a0: i32| -> Tstd_ui_Frame { lam_8(__c0.clone(), __c1.clone(), _a0) }) as Arc<dyn Fn(i32) -> Tstd_ui_Frame>) };
}

pub fn k_ui_demo_view_1(mut a0: Tui_demo_State) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Frame>> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Frame> { lam_7(__c0.clone(), _a0) }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Frame>>) };
}

pub fn lam_322(mut cp_323: i32, mut cp_324: i32, mut cp_325: i32, mut a0: i32) -> Tstd_ui_Rect {
return Tstd_ui_Rect { f0: cp_323, f1: cp_324, f2: cp_325, f3: a0 };
}

pub fn lam_321(mut cp_326: i32, mut cp_327: i32, mut a0: i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> {
return { let __c0 = cp_326; let __c1 = cp_327; let __c2 = a0; (Arc::new(move |_a0: i32| -> Tstd_ui_Rect { lam_322(__c0.clone(), __c1.clone(), __c2.clone(), _a0) }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>) };
}

pub fn lam_320(mut cp_328: i32, mut a0: i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> {
return { let __c0 = cp_328; let __c1 = a0; (Arc::new(move |_a0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { lam_321(__c0.clone(), __c1.clone(), _a0) }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>) };
}

pub fn k_ui_demo_rc_16(mut a0: i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> {
return { let __c0 = a0; (Arc::new(move |_a0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { lam_320(__c0.clone(), _a0) }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>) };
}

pub fn lam_331(mut cp_332: u8, mut cp_333: u8, mut cp_334: u8, mut a0: u8) -> Tstd_ui_Color {
return Tstd_ui_Color { f0: cp_332, f1: cp_333, f2: cp_334, f3: a0 };
}

pub fn lam_330(mut cp_335: u8, mut cp_336: u8, mut a0: u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color> {
return { let __c0 = cp_335; let __c1 = cp_336; let __c2 = a0; (Arc::new(move |_a0: u8| -> Tstd_ui_Color { lam_331(__c0.clone(), __c1.clone(), __c2.clone(), _a0) }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>) };
}

pub fn lam_329(mut cp_337: u8, mut a0: u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> {
return { let __c0 = cp_337; let __c1 = a0; (Arc::new(move |_a0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { lam_330(__c0.clone(), __c1.clone(), _a0) }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>) };
}

pub fn k_ui_demo_col_22(mut a0: u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> {
return { let __c0 = a0; (Arc::new(move |_a0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { lam_329(__c0.clone(), _a0) }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>) };
}

pub fn k_ui_demo_menu_33() -> Arc<Vec<Tstd_ui_Menu>> {
let mut t_338: Arc<Vec<Tstd_ui_Menu>> = Arc::new(Vec::new());
let mut t_339: Tstd_ui_Label = Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") };
let mut t_340: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_341: Tstd_ui_Label = Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") };
let mut t_342: Tstd_ui_MenuItem = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(0u32, Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") }, Arc::<str>::from(""), 0u8, 0u8)) };
let mut t_343: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_344: Tstd_ui_Label = Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") };
let mut t_345: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_346: Tstd_ui_Label = Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") };
let mut t_347: Tstd_ui_MenuItem = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(0u32, Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") }, Arc::<str>::from(""), 0u8, 0u8)) };
let mut t_348: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_349: Tstd_ui_Label = Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") };
let mut t_350: Tstd_ui_MenuItem = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(0u32, Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") }, Arc::<str>::from(""), 0u8, 0u8)) };
let mut t_351: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_352: Tstd_ui_MenuItem = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(0u32, Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") }, Arc::<str>::from(""), 0u8, 0u8)) };
let mut t_353: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_354: Tstd_ui_MenuItem = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(0u32, Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") }, Arc::<str>::from(""), 0u8, 0u8)) };
let mut t_355: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_356: Tstd_ui_Label = Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") };
let mut t_357: Tstd_ui_MenuItem = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(0u32, Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") }, Arc::<str>::from(""), 0u8, 0u8)) };
let mut t_358: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_359: Tstd_ui_Menu = Tstd_ui_Menu { f0: Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") }, f1: Arc::new(Vec::new()) };
let mut t_360: Arc<Vec<Tstd_ui_Menu>> = Arc::new(Vec::new());
let mut t_361: Tstd_ui_Label = Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") };
let mut t_362: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_363: Tstd_ui_Label = Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") };
let mut t_364: Tstd_ui_MenuItem = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(0u32, Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") }, Arc::<str>::from(""), 0u8, 0u8)) };
let mut t_365: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_366: Tstd_ui_Label = Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") };
let mut t_367: Tstd_ui_MenuItem = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(0u32, Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") }, Arc::<str>::from(""), 0u8, 0u8)) };
let mut t_368: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_369: Tstd_ui_Menu = Tstd_ui_Menu { f0: Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") }, f1: Arc::new(Vec::new()) };
t_338 = Arc::new(Vec::<Tstd_ui_Menu>::new());
t_339 = k_ui_demo_labe_91(Arc::<str>::from("File"));
t_340 = Arc::new(Vec::<Tstd_ui_MenuItem>::new());
t_341 = k_ui_demo_labe_91(Arc::<str>::from("Count"));
t_342 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(10u32, t_341.clone(), Arc::<str>::from("Ctrl+K"), 1u8, 0u8)) };
t_343 = { let mut __t = t_340.clone(); let __v = t_342.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_344 = k_ui_demo_labe_91(Arc::<str>::from("Recent"));
t_345 = Arc::new(Vec::<Tstd_ui_MenuItem>::new());
t_346 = k_ui_demo_labe_91(Arc::<str>::from("First"));
t_347 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(11u32, t_346.clone(), Arc::<str>::from(""), 1u8, 1u8)) };
t_348 = { let mut __t = t_345.clone(); let __v = t_347.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_349 = k_ui_demo_labe_91(Arc::<str>::from("Second (disabled)"));
t_350 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(12u32, t_349.clone(), Arc::<str>::from(""), 0u8, 0u8)) };
t_351 = { let mut __t = t_348.clone(); let __v = t_350.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_352 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C2(t_344.clone(), t_351.clone())) };
t_353 = { let mut __t = t_343.clone(); let __v = t_352.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_354 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C1) };
t_355 = { let mut __t = t_353.clone(); let __v = t_354.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_356 = k_ui_demo_labe_91(Arc::<str>::from("Quit"));
t_357 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(13u32, t_356.clone(), Arc::<str>::from("Ctrl+Q"), 1u8, 0u8)) };
t_358 = { let mut __t = t_355.clone(); let __v = t_357.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_359 = Tstd_ui_Menu { f0: t_339.clone(), f1: t_358.clone() };
t_360 = { let mut __t = t_338.clone(); let __v = t_359.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_361 = k_ui_demo_labe_91(Arc::<str>::from("View"));
t_362 = Arc::new(Vec::<Tstd_ui_MenuItem>::new());
t_363 = k_ui_demo_labe_91(Arc::<str>::from("Zoom in"));
t_364 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(20u32, t_363.clone(), Arc::<str>::from("Ctrl++"), 1u8, 0u8)) };
t_365 = { let mut __t = t_362.clone(); let __v = t_364.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_366 = k_ui_demo_labe_91(Arc::<str>::from("Zoom out"));
t_367 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(21u32, t_366.clone(), Arc::<str>::from("Ctrl+-"), 1u8, 0u8)) };
t_368 = { let mut __t = t_365.clone(); let __v = t_367.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_369 = Tstd_ui_Menu { f0: t_361.clone(), f1: t_368.clone() };
return { let mut __t = t_360.clone(); let __v = t_369.clone(); Arc::make_mut(&mut __t).push(__v); __t };
}

pub fn lam_370(mut cp_371: Arc<str>, mut a0: Arc<str>) -> Arc<str> {
return __nm_cat(&*(cp_371.clone()), &*(a0.clone()));
}

pub fn k_ui_demo_cat_55(mut a0: Arc<str>) -> Arc<dyn Fn(Arc<str>) -> Arc<str>> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: Arc<str>| -> Arc<str> { lam_370(__c0.clone(), _a0) }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>) };
}

pub fn k_ui_demo_num__57(mut a0: Big) -> Arc<str> {
return __nm_bdec(a0.clone());
}

pub fn k_ui_demo_labe_91(mut a0: Arc<str>) -> Tstd_ui_Label {
let mut t_372: Big = Big::default();
let mut t_373: Big = Big::default();
let mut t_374: u8 = 0u8;
let mut t_375: Big = Big::default();
let mut t_376: Big = Big::default();
let mut t_377: Big = Big::default();
let mut t_378: Big = Big::default();
let mut t_379: Big = Big::default();
let mut t_380: u64 = 0u64;
let mut t_381: Arc<str> = Arc::<str>::from("");
t_372 = __nm_blit(&*(Arc::<str>::from("0")));
t_373 = __nm_bofu(((__nm_sblen(&*(a0.clone()))) as u128));
if (((__nm_blt(t_372.clone(), __nm_blit(&*(Arc::<str>::from("0"))))) | (__nm_ble(t_373.clone(), t_372.clone())))) != 0 {
__nm_fail(&*(Arc::<str>::from("str.byteAt: index out of range")));
} else {
}
t_374 = __nm_sbat(&*(a0.clone()), ((__nm_btos(t_372.clone())) as u64));
t_375 = __nm_blit(&*(Arc::<str>::from("1")));
t_376 = __nm_bofu(((__nm_sblen(&*(a0.clone()))) as u128));
t_377 = __nm_blit(&*(Arc::<str>::from("1")));
t_378 = __nm_bsub(t_376.clone(), t_377.clone());
t_379 = __nm_bofu(((__nm_sblen(&*(a0.clone()))) as u128));
if (((__nm_blt(t_375.clone(), __nm_blit(&*(Arc::<str>::from("0"))))) | (((__nm_blt(t_378.clone(), __nm_blit(&*(Arc::<str>::from("0"))))) | (((__nm_blt(t_379.clone(), t_375.clone())) | (__nm_blt(__nm_bsub(t_379.clone(), t_375.clone()), t_378.clone())))))))) != 0 {
__nm_fail(&*(Arc::<str>::from("str.slice: range out of bounds")));
} else {
}
t_380 = (((__nm_btos(t_375.clone())) as u64)).wrapping_add(((__nm_btos(t_378.clone())) as u64));
if ((((((__nm_sbound(&*(a0.clone()), ((__nm_btos(t_375.clone())) as u64))) == (0u8)) as u8)) | ((((__nm_sbound(&*(a0.clone()), t_380)) == (0u8)) as u8)))) != 0 {
__nm_fail(&*(Arc::<str>::from("str.slice: not on character boundaries")));
} else {
}
t_381 = __nm_sslice(&*(a0.clone()), ((__nm_btos(t_375.clone())) as u64), ((__nm_btos(t_378.clone())) as u64));
return Tstd_ui_Label { f0: t_374, f1: t_381.clone() };
}

pub fn lam_382(mut cp_383: Big, mut a0: u32) -> u32 {
let mut t_384: Big = Big::default();
let mut t_385: Big = Big::default();
let mut t_386: u32 = 0u32;
let mut t_387: u32 = 0u32;
t_384 = __nm_blit(&*(Arc::<str>::from("8")));
if (__nm_beq(t_384.clone(), __nm_blit(&*(Arc::<str>::from("0"))))) != 0 {
__nm_fail(&*(Arc::<str>::from("division by zero")));
} else {
}
t_385 = __nm_bemod(cp_383.clone(), t_384.clone());
if (((__nm_blt(t_385.clone(), __nm_blit(&*(Arc::<str>::from("0"))))) | (__nm_blt(__nm_blit(&*(Arc::<str>::from("4294967295"))), t_385.clone())))) != 0 {
__nm_fail(&*(Arc::<str>::from("u32 out of range")));
} else {
}
t_386 = ((__nm_btos(t_385.clone())) as u32);
t_387 = (t_386).wrapping_mul(32u32);
return (a0).wrapping_add(t_387);
}

pub fn k_ui_demo_pixe_136(mut a0: Big) -> Arc<dyn Fn(u32) -> u32> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: u32| -> u32 { lam_382(__c0.clone(), _a0) }) as Arc<dyn Fn(u32) -> u32>) };
}

pub fn lam_389(mut cp_390: u32, mut cp_391: i32, mut a0: Arc<str>) -> Tstd_ui_Node {
let mut t_392: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_393: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_394: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_395: Tstd_ui_Rect = Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 };
let mut t_396: Tstd_ui_Label = Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") };
let mut t_397: Tstd_ui_Font = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
let mut t_398: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_399: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_400: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_401: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_402: Tstd_ui_Text = Tstd_ui_Text { f0: Arc::<str>::from(""), f1: 0.0f64, f2: Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) }, f3: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 } };
t_392 = k_ui_demo_rc_16(cp_391);
t_393 = (&*(t_392.clone()))((372u32 as i32));
t_394 = (&*(t_393.clone()))((150u32 as i32));
t_395 = (&*(t_394.clone()))((34u32 as i32));
t_396 = k_ui_demo_labe_91(a0.clone());
t_397 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_398 = k_ui_demo_col_22(240u8);
t_399 = (&*(t_398.clone()))(244u8);
t_400 = (&*(t_399.clone()))(250u8);
t_401 = (&*(t_400.clone()))(255u8);
t_402 = Tstd_ui_Text { f0: a0.clone(), f1: f64::from_bits(4624633867356078080u64), f2: t_397.clone(), f3: t_401.clone() };
return Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C4(cp_390, t_395.clone(), t_396.clone(), t_402.clone(), 1u8, 0u8)) };
}

pub fn lam_388(mut cp_403: u32, mut a0: i32) -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node> {
return { let __c0 = cp_403; let __c1 = a0; (Arc::new(move |_a0: Arc<str>| -> Tstd_ui_Node { lam_389(__c0.clone(), __c1.clone(), _a0) }) as Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>) };
}

pub fn k_ui_demo_btn_300(mut a0: u32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>> {
return { let __c0 = a0; (Arc::new(move |_a0: i32| -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node> { lam_388(__c0.clone(), _a0) }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>>) };
}

pub fn k_ui_demo_styl_313() -> Tstd_ui_Style {
let mut t_404: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_405: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_406: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_407: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_408: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_409: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_410: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_411: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_412: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_413: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_414: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_415: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_416: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_417: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_418: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_419: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_420: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_421: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_422: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_423: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_424: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_425: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_426: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_427: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_428: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_429: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_430: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_431: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_432: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_433: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_434: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_435: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_436: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_437: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_438: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_439: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_440: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_441: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_442: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_443: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_444: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_445: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_446: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_447: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_448: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_449: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_450: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_451: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_452: Arc<Vec<Tstd_ui_WidgetVisuals>> = Arc::new(Vec::new());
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
let mut t_469: Tstd_ui_WidgetVisuals = Tstd_ui_WidgetVisuals { f0: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f1: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f2: 0.0f64, f3: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f4: 0u8, f5: 0.0f64, f6: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f7: 0.0f64 };
let mut t_470: Arc<Vec<Tstd_ui_WidgetVisuals>> = Arc::new(Vec::new());
let mut t_471: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_472: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_473: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_474: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_475: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_476: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_477: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_478: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_479: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_480: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_481: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_482: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_483: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_484: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_485: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_486: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_487: Tstd_ui_WidgetVisuals = Tstd_ui_WidgetVisuals { f0: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f1: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f2: 0.0f64, f3: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f4: 0u8, f5: 0.0f64, f6: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f7: 0.0f64 };
let mut t_488: Arc<Vec<Tstd_ui_WidgetVisuals>> = Arc::new(Vec::new());
let mut t_489: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_490: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_491: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_492: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_493: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_494: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_495: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_496: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_497: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_498: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_499: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_500: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_501: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_502: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_503: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_504: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_505: Tstd_ui_WidgetVisuals = Tstd_ui_WidgetVisuals { f0: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f1: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f2: 0.0f64, f3: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f4: 0u8, f5: 0.0f64, f6: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f7: 0.0f64 };
let mut t_506: Arc<Vec<Tstd_ui_WidgetVisuals>> = Arc::new(Vec::new());
let mut t_507: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_508: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_509: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_510: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_511: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_512: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_513: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_514: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_515: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_516: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_517: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_518: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_519: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_520: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_521: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_522: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_523: Tstd_ui_WidgetVisuals = Tstd_ui_WidgetVisuals { f0: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f1: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f2: 0.0f64, f3: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f4: 0u8, f5: 0.0f64, f6: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f7: 0.0f64 };
let mut t_524: Arc<Vec<Tstd_ui_WidgetVisuals>> = Arc::new(Vec::new());
let mut t_525: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_526: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_527: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_528: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_529: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_530: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_531: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_532: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_533: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_534: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_535: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_536: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_537: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_538: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_539: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_540: Tstd_ui_Color = Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 };
let mut t_541: Tstd_ui_WidgetVisuals = Tstd_ui_WidgetVisuals { f0: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f1: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f2: 0.0f64, f3: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f4: 0u8, f5: 0.0f64, f6: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f7: 0.0f64 };
let mut t_542: Arc<Vec<Tstd_ui_WidgetVisuals>> = Arc::new(Vec::new());
let mut t_543: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_544: Tstd_ui_Font = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
let mut t_545: Tstd_ui_TextStyle = Tstd_ui_TextStyle { f0: Arc::<str>::from(""), f1: 0.0f64, f2: Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) } };
let mut t_546: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_547: Tstd_ui_Font = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
let mut t_548: Tstd_ui_TextStyle = Tstd_ui_TextStyle { f0: Arc::<str>::from(""), f1: 0.0f64, f2: Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) } };
let mut t_549: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_550: Tstd_ui_Font = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
let mut t_551: Tstd_ui_TextStyle = Tstd_ui_TextStyle { f0: Arc::<str>::from(""), f1: 0.0f64, f2: Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) } };
let mut t_552: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_553: Tstd_ui_Font = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
let mut t_554: Tstd_ui_TextStyle = Tstd_ui_TextStyle { f0: Arc::<str>::from(""), f1: 0.0f64, f2: Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) } };
let mut t_555: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_556: Tstd_ui_Font = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
let mut t_557: Tstd_ui_TextStyle = Tstd_ui_TextStyle { f0: Arc::<str>::from(""), f1: 0.0f64, f2: Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) } };
let mut t_558: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_559: Tstd_ui_Font = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
let mut t_560: Tstd_ui_TextStyle = Tstd_ui_TextStyle { f0: Arc::<str>::from(""), f1: 0.0f64, f2: Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) } };
let mut t_561: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
t_404 = k_ui_demo_col_22(26u8);
t_405 = (&*(t_404.clone()))(29u8);
t_406 = (&*(t_405.clone()))(36u8);
t_407 = (&*(t_406.clone()))(255u8);
t_408 = k_ui_demo_col_22(30u8);
t_409 = (&*(t_408.clone()))(34u8);
t_410 = (&*(t_409.clone()))(42u8);
t_411 = (&*(t_410.clone()))(255u8);
t_412 = k_ui_demo_col_22(70u8);
t_413 = (&*(t_412.clone()))(78u8);
t_414 = (&*(t_413.clone()))(92u8);
t_415 = (&*(t_414.clone()))(255u8);
t_416 = k_ui_demo_col_22(32u8);
t_417 = (&*(t_416.clone()))(36u8);
t_418 = (&*(t_417.clone()))(44u8);
t_419 = (&*(t_418.clone()))(255u8);
t_420 = k_ui_demo_col_22(18u8);
t_421 = (&*(t_420.clone()))(20u8);
t_422 = (&*(t_421.clone()))(26u8);
t_423 = (&*(t_422.clone()))(255u8);
t_424 = k_ui_demo_col_22(22u8);
t_425 = (&*(t_424.clone()))(25u8);
t_426 = (&*(t_425.clone()))(32u8);
t_427 = (&*(t_426.clone()))(255u8);
t_428 = k_ui_demo_col_22(255u8);
t_429 = (&*(t_428.clone()))(190u8);
t_430 = (&*(t_429.clone()))(80u8);
t_431 = (&*(t_430.clone()))(255u8);
t_432 = k_ui_demo_col_22(255u8);
t_433 = (&*(t_432.clone()))(100u8);
t_434 = (&*(t_433.clone()))(100u8);
t_435 = (&*(t_434.clone()))(255u8);
t_436 = k_ui_demo_col_22(110u8);
t_437 = (&*(t_436.clone()))(170u8);
t_438 = (&*(t_437.clone()))(255u8);
t_439 = (&*(t_438.clone()))(255u8);
t_440 = k_ui_demo_col_22(140u8);
t_441 = (&*(t_440.clone()))(148u8);
t_442 = (&*(t_441.clone()))(162u8);
t_443 = (&*(t_442.clone()))(255u8);
t_444 = k_ui_demo_col_22(50u8);
t_445 = (&*(t_444.clone()))(100u8);
t_446 = (&*(t_445.clone()))(180u8);
t_447 = (&*(t_446.clone()))(160u8);
t_448 = k_ui_demo_col_22(120u8);
t_449 = (&*(t_448.clone()))(170u8);
t_450 = (&*(t_449.clone()))(255u8);
t_451 = (&*(t_450.clone()))(255u8);
t_452 = Arc::new(Vec::<Tstd_ui_WidgetVisuals>::new());
t_453 = k_ui_demo_col_22(34u8);
t_454 = (&*(t_453.clone()))(38u8);
t_455 = (&*(t_454.clone()))(46u8);
t_456 = (&*(t_455.clone()))(255u8);
t_457 = k_ui_demo_col_22(34u8);
t_458 = (&*(t_457.clone()))(38u8);
t_459 = (&*(t_458.clone()))(46u8);
t_460 = (&*(t_459.clone()))(255u8);
t_461 = k_ui_demo_col_22(60u8);
t_462 = (&*(t_461.clone()))(66u8);
t_463 = (&*(t_462.clone()))(78u8);
t_464 = (&*(t_463.clone()))(255u8);
t_465 = k_ui_demo_col_22(190u8);
t_466 = (&*(t_465.clone()))(196u8);
t_467 = (&*(t_466.clone()))(208u8);
t_468 = (&*(t_467.clone()))(255u8);
t_469 = Tstd_ui_WidgetVisuals { f0: t_456.clone(), f1: t_460.clone(), f2: f64::from_bits(4607182418800017408u64), f3: t_464.clone(), f4: 2u8, f5: f64::from_bits(4607182418800017408u64), f6: t_468.clone(), f7: f64::from_bits(0u64) };
t_470 = { let mut __t = t_452.clone(); let __v = t_469.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_471 = k_ui_demo_col_22(52u8);
t_472 = (&*(t_471.clone()))(58u8);
t_473 = (&*(t_472.clone()))(70u8);
t_474 = (&*(t_473.clone()))(255u8);
t_475 = k_ui_demo_col_22(48u8);
t_476 = (&*(t_475.clone()))(54u8);
t_477 = (&*(t_476.clone()))(66u8);
t_478 = (&*(t_477.clone()))(255u8);
t_479 = k_ui_demo_col_22(70u8);
t_480 = (&*(t_479.clone()))(78u8);
t_481 = (&*(t_480.clone()))(92u8);
t_482 = (&*(t_481.clone()))(255u8);
t_483 = k_ui_demo_col_22(220u8);
t_484 = (&*(t_483.clone()))(224u8);
t_485 = (&*(t_484.clone()))(230u8);
t_486 = (&*(t_485.clone()))(255u8);
t_487 = Tstd_ui_WidgetVisuals { f0: t_474.clone(), f1: t_478.clone(), f2: f64::from_bits(4607182418800017408u64), f3: t_482.clone(), f4: 3u8, f5: f64::from_bits(4607182418800017408u64), f6: t_486.clone(), f7: f64::from_bits(0u64) };
t_488 = { let mut __t = t_470.clone(); let __v = t_487.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_489 = k_ui_demo_col_22(66u8);
t_490 = (&*(t_489.clone()))(76u8);
t_491 = (&*(t_490.clone()))(96u8);
t_492 = (&*(t_491.clone()))(255u8);
t_493 = k_ui_demo_col_22(62u8);
t_494 = (&*(t_493.clone()))(72u8);
t_495 = (&*(t_494.clone()))(92u8);
t_496 = (&*(t_495.clone()))(255u8);
t_497 = k_ui_demo_col_22(110u8);
t_498 = (&*(t_497.clone()))(150u8);
t_499 = (&*(t_498.clone()))(220u8);
t_500 = (&*(t_499.clone()))(255u8);
t_501 = k_ui_demo_col_22(255u8);
t_502 = (&*(t_501.clone()))(255u8);
t_503 = (&*(t_502.clone()))(255u8);
t_504 = (&*(t_503.clone()))(255u8);
t_505 = Tstd_ui_WidgetVisuals { f0: t_492.clone(), f1: t_496.clone(), f2: f64::from_bits(4607182418800017408u64), f3: t_500.clone(), f4: 3u8, f5: f64::from_bits(4609434218613702656u64), f6: t_504.clone(), f7: f64::from_bits(4607182418800017408u64) };
t_506 = { let mut __t = t_488.clone(); let __v = t_505.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_507 = k_ui_demo_col_22(40u8);
t_508 = (&*(t_507.clone()))(84u8);
t_509 = (&*(t_508.clone()))(150u8);
t_510 = (&*(t_509.clone()))(255u8);
t_511 = k_ui_demo_col_22(40u8);
t_512 = (&*(t_511.clone()))(84u8);
t_513 = (&*(t_512.clone()))(150u8);
t_514 = (&*(t_513.clone()))(255u8);
t_515 = k_ui_demo_col_22(140u8);
t_516 = (&*(t_515.clone()))(180u8);
t_517 = (&*(t_516.clone()))(255u8);
t_518 = (&*(t_517.clone()))(255u8);
t_519 = k_ui_demo_col_22(255u8);
t_520 = (&*(t_519.clone()))(255u8);
t_521 = (&*(t_520.clone()))(255u8);
t_522 = (&*(t_521.clone()))(255u8);
t_523 = Tstd_ui_WidgetVisuals { f0: t_510.clone(), f1: t_514.clone(), f2: f64::from_bits(4607182418800017408u64), f3: t_518.clone(), f4: 3u8, f5: f64::from_bits(4611686018427387904u64), f6: t_522.clone(), f7: f64::from_bits(4607182418800017408u64) };
t_524 = { let mut __t = t_506.clone(); let __v = t_523.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_525 = k_ui_demo_col_22(48u8);
t_526 = (&*(t_525.clone()))(56u8);
t_527 = (&*(t_526.clone()))(70u8);
t_528 = (&*(t_527.clone()))(255u8);
t_529 = k_ui_demo_col_22(48u8);
t_530 = (&*(t_529.clone()))(56u8);
t_531 = (&*(t_530.clone()))(70u8);
t_532 = (&*(t_531.clone()))(255u8);
t_533 = k_ui_demo_col_22(90u8);
t_534 = (&*(t_533.clone()))(110u8);
t_535 = (&*(t_534.clone()))(150u8);
t_536 = (&*(t_535.clone()))(255u8);
t_537 = k_ui_demo_col_22(220u8);
t_538 = (&*(t_537.clone()))(224u8);
t_539 = (&*(t_538.clone()))(230u8);
t_540 = (&*(t_539.clone()))(255u8);
t_541 = Tstd_ui_WidgetVisuals { f0: t_528.clone(), f1: t_532.clone(), f2: f64::from_bits(4607182418800017408u64), f3: t_536.clone(), f4: 3u8, f5: f64::from_bits(4607182418800017408u64), f6: t_540.clone(), f7: f64::from_bits(0u64) };
t_542 = { let mut __t = t_524.clone(); let __v = t_541.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_543 = Arc::new(Vec::<Tstd_ui_TextStyle>::new());
t_544 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_545 = Tstd_ui_TextStyle { f0: Arc::<str>::from("Small"), f1: f64::from_bits(4622382067542392832u64), f2: t_544.clone() };
t_546 = { let mut __t = t_543.clone(); let __v = t_545.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_547 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_548 = Tstd_ui_TextStyle { f0: Arc::<str>::from("Body"), f1: f64::from_bits(4624633867356078080u64), f2: t_547.clone() };
t_549 = { let mut __t = t_546.clone(); let __v = t_548.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_550 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C1) };
t_551 = Tstd_ui_TextStyle { f0: Arc::<str>::from("Monospace"), f1: f64::from_bits(4624070917402656768u64), f2: t_550.clone() };
t_552 = { let mut __t = t_549.clone(); let __v = t_551.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_553 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_554 = Tstd_ui_TextStyle { f0: Arc::<str>::from("Button"), f1: f64::from_bits(4624633867356078080u64), f2: t_553.clone() };
t_555 = { let mut __t = t_552.clone(); let __v = t_554.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_556 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_557 = Tstd_ui_TextStyle { f0: Arc::<str>::from("Heading"), f1: f64::from_bits(4627448617123184640u64), f2: t_556.clone() };
t_558 = { let mut __t = t_555.clone(); let __v = t_557.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_559 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_560 = Tstd_ui_TextStyle { f0: Arc::<str>::from("Caption"), f1: f64::from_bits(4622945017495814144u64), f2: t_559.clone() };
t_561 = { let mut __t = t_558.clone(); let __v = t_560.clone(); Arc::make_mut(&mut __t).push(__v); __t };
return Tstd_ui_Style { f0: 1u8, f1: t_407.clone(), f2: t_411.clone(), f3: f64::from_bits(4607182418800017408u64), f4: t_415.clone(), f5: t_419.clone(), f6: t_423.clone(), f7: t_427.clone(), f8: t_431.clone(), f9: t_435.clone(), f10: t_439.clone(), f11: t_443.clone(), f12: t_447.clone(), f13: f64::from_bits(4607182418800017408u64), f14: t_451.clone(), f15: t_542.clone(), f16: f64::from_bits(4620693217682128896u64), f17: f64::from_bits(4618441417868443648u64), f18: f64::from_bits(4621819117588971520u64), f19: f64::from_bits(4617315517961601024u64), f20: f64::from_bits(4618441417868443648u64), f21: f64::from_bits(4621819117588971520u64), f22: f64::from_bits(4630826316843712512u64), f23: f64::from_bits(4627448617123184640u64), f24: f64::from_bits(4624070917402656768u64), f25: f64::from_bits(4616189618054758400u64), f26: f64::from_bits(4621819117588971520u64), f27: t_561.clone(), f28: f64::from_bits(4591870180066957722u64) };
}


/// The application's state: the type of its `init` export.
pub type NmState = Tui_demo_State;
