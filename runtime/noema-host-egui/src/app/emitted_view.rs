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

impl Tui_demo_State {
#[inline(never)]
pub fn __nm_zero() -> Self { Tui_demo_State { f0: Big::default(), f1: 0i64, f2: Arc::<str>::from(""), f3: Big::default(), f4: Big::default() } }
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

impl Tstd_ui_Color {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 } }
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

impl Tstd_ui_WidgetVisuals {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_WidgetVisuals { f0: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f1: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f2: 0.0f64, f3: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f4: 0u8, f5: 0.0f64, f6: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f7: 0.0f64 } }
}

#[derive(Clone)]
pub enum __nm_Tstd_ui_Font {
C0,
C1,
}
#[derive(Clone)]
pub struct Tstd_ui_Font { pub v: Arc<__nm_Tstd_ui_Font> }

impl Tstd_ui_Font {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) } }
}

#[derive(Clone)]
pub struct Tstd_ui_TextStyle {
pub f0: Arc<str>,
pub f1: f64,
pub f2: Tstd_ui_Font,
}

impl Tstd_ui_TextStyle {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_TextStyle { f0: Arc::<str>::from(""), f1: 0.0f64, f2: Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) } } }
}

#[derive(Clone)]
pub struct Tstd_ui_Pressed {
pub f0: Tstd_ui_Color,
pub f1: Tstd_ui_Color,
pub f2: Tstd_ui_Color,
pub f3: f64,
pub f4: i32,
}

impl Tstd_ui_Pressed {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Pressed { f0: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f1: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f2: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f3: 0.0f64, f4: 0i32 } }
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
pub f29: Tstd_ui_Pressed,
}

impl Tstd_ui_Style {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Style { f0: 0u8, f1: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f2: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f3: 0.0f64, f4: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f5: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f6: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f7: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f8: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f9: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f10: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f11: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f12: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f13: 0.0f64, f14: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f15: Arc::new(Vec::new()), f16: 0.0f64, f17: 0.0f64, f18: 0.0f64, f19: 0.0f64, f20: 0.0f64, f21: 0.0f64, f22: 0.0f64, f23: 0.0f64, f24: 0.0f64, f25: 0.0f64, f26: 0.0f64, f27: Arc::new(Vec::new()), f28: 0.0f64, f29: Tstd_ui_Pressed { f0: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f1: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f2: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f3: 0.0f64, f4: 0i32 } } }
}

#[derive(Clone)]
pub struct Tstd_ui_Rect {
pub f0: i32,
pub f1: i32,
pub f2: i32,
pub f3: i32,
}

impl Tstd_ui_Rect {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 } }
}

#[derive(Clone)]
pub struct Tstd_ui_Text {
pub f0: Arc<str>,
pub f1: f64,
pub f2: Tstd_ui_Font,
pub f3: Tstd_ui_Color,
}

impl Tstd_ui_Text {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Text { f0: Arc::<str>::from(""), f1: 0.0f64, f2: Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) }, f3: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 } } }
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
pub struct Tstd_ui_Label {
pub f0: u8,
pub f1: Arc<str>,
}

impl Tstd_ui_Label {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") } }
}

#[derive(Clone)]
pub enum __nm_Tstd_ui_MenuItem {
C0(u32, Tstd_ui_Label, Arc<str>, u8, u8),
C1,
C2(Tstd_ui_Label, Arc<Vec<Tstd_ui_MenuItem>>),
}
#[derive(Clone)]
pub struct Tstd_ui_MenuItem { pub v: Arc<__nm_Tstd_ui_MenuItem> }

impl Tstd_ui_MenuItem {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(0u32, Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") }, Arc::<str>::from(""), 0u8, 0u8)) } }
}

#[derive(Clone)]
pub struct Tstd_ui_Menu {
pub f0: Tstd_ui_Label,
pub f1: Arc<Vec<Tstd_ui_MenuItem>>,
}

impl Tstd_ui_Menu {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Menu { f0: Tstd_ui_Label { f0: 0u8, f1: Arc::<str>::from("") }, f1: Arc::new(Vec::new()) } }
}

#[derive(Clone)]
pub struct Tstd_ui_Mask {
pub f0: u32,
pub f1: u32,
pub f2: Arc<Vec<u8>>,
}

impl Tstd_ui_Mask {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Mask { f0: 0u32, f1: 0u32, f2: Arc::new(Vec::new()) } }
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
C10(Tstd_ui_Rect, Tstd_ui_Mask, Tstd_ui_Color),
C11(u32, Tstd_ui_Rect, Tstd_ui_Label, Tstd_ui_Mask, u8, u8),
}
#[derive(Clone)]
pub struct Tstd_ui_Node { pub v: Arc<__nm_Tstd_ui_Node> }

impl Tstd_ui_Node {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(Tstd_ui_Rect { f0: 0i32, f1: 0i32, f2: 0i32, f3: 0i32 }, Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 })) } }
}

#[derive(Clone)]
pub struct Tstd_ui_Frame {
pub f0: Tstd_ui_Style,
pub f1: Tstd_ui_Color,
pub f2: Arc<Vec<Tstd_ui_Node>>,
pub f3: Arc<str>,
}

impl Tstd_ui_Frame {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_ui_Frame { f0: Tstd_ui_Style { f0: 0u8, f1: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f2: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f3: 0.0f64, f4: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f5: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f6: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f7: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f8: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f9: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f10: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f11: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f12: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f13: 0.0f64, f14: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f15: Arc::new(Vec::new()), f16: 0.0f64, f17: 0.0f64, f18: 0.0f64, f19: 0.0f64, f20: 0.0f64, f21: 0.0f64, f22: 0.0f64, f23: 0.0f64, f24: 0.0f64, f25: 0.0f64, f26: 0.0f64, f27: Arc::new(Vec::new()), f28: 0.0f64, f29: Tstd_ui_Pressed { f0: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f1: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f2: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f3: 0.0f64, f4: 0i32 } }, f1: Tstd_ui_Color { f0: 0u8, f1: 0u8, f2: 0u8, f3: 0u8 }, f2: Arc::new(Vec::new()), f3: Arc::<str>::from("") } }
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

pub fn lam_8(mut cp_9: Tui_demo_State, mut cp_14: i32, mut a0: i32) -> Tstd_ui_Frame {
let mut t_10: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_12: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_13: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_15: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_16: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_18: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_19: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_20: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_21: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_22: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_23: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_24: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_25: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_26: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_27: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_29: Arc<Vec<Tstd_ui_Menu>> = Arc::new(Vec::new());
let mut t_30: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_31: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_32: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_33: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_34: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_35: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_36: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_37: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_38: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_39: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_40: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_41: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_42: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_43: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_44: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_45: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_46: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_47: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_48: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_49: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_51: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_53: Big = Big::default();
let mut t_54: Arc<str> = Arc::<str>::from("");
let mut t_55: Arc<str> = Arc::<str>::from("");
let mut t_56: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_57: Arc<str> = Arc::<str>::from("");
let mut t_58: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_59: Big = Big::default();
let mut t_60: Arc<str> = Arc::<str>::from("");
let mut t_61: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_62: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_63: Big = Big::default();
let mut t_64: Arc<str> = Arc::<str>::from("");
let mut t_65: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_66: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_67: Big = Big::default();
let mut t_68: Arc<str> = Arc::<str>::from("");
let mut t_69: Arc<str> = Arc::<str>::from("");
let mut t_70: Arc<str> = Arc::<str>::from("");
let mut t_71: Arc<str> = Arc::<str>::from("");
let mut t_72: Arc<str> = Arc::<str>::from("");
let mut t_73: Arc<str> = Arc::<str>::from("");
let mut t_74: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_75: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_76: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_77: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_78: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_79: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_80: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_81: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_82: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_83: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_84: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_85: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_86: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_87: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_89: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_90: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_91: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_92: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_93: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_94: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_95: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_96: Big = Big::default();
let mut t_97: Big = Big::default();
let mut t_98: u8 = 0u8;
let mut t_99: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_100: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_101: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_102: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_103: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_104: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_105: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_106: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_107: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_108: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_109: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_110: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_111: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_112: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_113: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_114: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_115: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_116: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_117: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_118: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_119: Arc<str> = Arc::<str>::from("");
let mut t_120: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_121: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_122: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_123: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_124: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_125: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_126: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_127: i64 = 0i64;
let mut t_128: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_129: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_130: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_131: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_132: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_133: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_134: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_135: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_137: Big = Big::default();
let mut t_138: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_139: u32 = 0u32;
let mut t_140: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_141: Big = Big::default();
let mut t_142: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_143: u32 = 0u32;
let mut t_144: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_145: Big = Big::default();
let mut t_146: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_147: u32 = 0u32;
let mut t_148: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_149: Big = Big::default();
let mut t_150: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_151: u32 = 0u32;
let mut t_152: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_153: Big = Big::default();
let mut t_154: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_155: u32 = 0u32;
let mut t_156: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_157: Big = Big::default();
let mut t_158: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_159: u32 = 0u32;
let mut t_160: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_161: Big = Big::default();
let mut t_162: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_163: u32 = 0u32;
let mut t_164: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_165: Big = Big::default();
let mut t_166: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_167: u32 = 0u32;
let mut t_168: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_169: Big = Big::default();
let mut t_170: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_171: u32 = 0u32;
let mut t_172: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_173: Big = Big::default();
let mut t_174: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_175: u32 = 0u32;
let mut t_176: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_177: Big = Big::default();
let mut t_178: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_179: u32 = 0u32;
let mut t_180: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_181: Big = Big::default();
let mut t_182: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_183: u32 = 0u32;
let mut t_184: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_185: Big = Big::default();
let mut t_186: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_187: u32 = 0u32;
let mut t_188: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_189: Big = Big::default();
let mut t_190: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_191: u32 = 0u32;
let mut t_192: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_193: Big = Big::default();
let mut t_194: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_195: u32 = 0u32;
let mut t_196: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_197: Big = Big::default();
let mut t_198: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_199: u32 = 0u32;
let mut t_200: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_201: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_202: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_203: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_204: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_205: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_206: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_207: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_208: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_209: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_210: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_211: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_212: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_213: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_214: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_215: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_216: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_217: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_218: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_219: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_220: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_221: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_222: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_223: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_224: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_225: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_226: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_227: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_228: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_229: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_230: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_231: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_232: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_233: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_234: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_235: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_236: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_237: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_238: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_239: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_240: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_241: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_242: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_243: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_244: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_245: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_246: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_247: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_248: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_249: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_250: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_251: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_252: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_253: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_254: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_255: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_256: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_257: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_258: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_259: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_260: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_261: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_262: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_263: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_264: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_265: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_266: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_267: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_268: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_269: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_270: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_271: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_272: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_273: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_274: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_275: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_276: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_277: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_278: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_279: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_280: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_281: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_282: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_283: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_284: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_285: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_286: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_287: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_288: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_289: i32 = 0i32;
let mut t_290: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_291: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_292: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_293: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_294: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_295: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_296: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_297: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_298: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_299: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_300: i32 = 0i32;
let mut t_301: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_302: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_303: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_304: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_305: Arc<str> = Arc::<str>::from("");
let mut t_306: Arc<str> = Arc::<str>::from("");
let mut t_307: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_308: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_309: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_310: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_311: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_312: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_313: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_314: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_315: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_316: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_317: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_318: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_319: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_320: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_322: Tstd_ui_Mask = Tstd_ui_Mask::__nm_zero();
let mut t_323: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_324: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_325: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_326: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_327: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_328: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_329: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_330: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_331: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_332: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_333: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_334: Tstd_ui_Mask = Tstd_ui_Mask::__nm_zero();
let mut t_335: Big = Big::default();
let mut t_336: Big = Big::default();
let mut t_337: u8 = 0u8;
let mut t_338: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut x_339: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_341: Arc<dyn Fn(i32) -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>>);
let mut t_342: Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node> = (Arc::new(|_p0: Arc<str>| -> Tstd_ui_Node { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>);
let mut t_343: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_344: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_345: Arc<dyn Fn(i32) -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>>);
let mut t_346: Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node> = (Arc::new(|_p0: Arc<str>| -> Tstd_ui_Node { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>);
let mut t_347: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_348: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_349: Arc<dyn Fn(i32) -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>>);
let mut t_350: Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node> = (Arc::new(|_p0: Arc<str>| -> Tstd_ui_Node { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>);
let mut t_351: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut x_352: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_354: Tstd_ui_Style = Tstd_ui_Style::__nm_zero();
let mut t_355: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_356: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_357: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_358: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
t_10 = Arc::new(Vec::<Tstd_ui_Node>::new());
t_12 = k_ui_demo_rc_11((0u32 as i32));
t_13 = (&*(t_12.clone()))((0u32 as i32));
t_15 = (&*(t_13.clone()))(cp_14);
t_16 = (&*(t_15.clone()))((34u32 as i32));
t_18 = k_ui_demo_col_17(38u8);
t_19 = (&*(t_18.clone()))(43u8);
t_20 = (&*(t_19.clone()))(54u8);
t_21 = (&*(t_20.clone()))(255u8);
t_22 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(t_16.clone(), t_21.clone())) };
t_23 = { let mut __t = t_10.clone(); let __v = t_22.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_24 = k_ui_demo_rc_11((0u32 as i32));
t_25 = (&*(t_24.clone()))((0u32 as i32));
t_26 = (&*(t_25.clone()))(cp_14);
t_27 = (&*(t_26.clone()))((34u32 as i32));
t_29 = k_ui_demo_menu_28();
t_30 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C9(t_27.clone(), t_29.clone())) };
t_31 = { let mut __t = t_23.clone(); let __v = t_30.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_32 = k_ui_demo_rc_11((16u32 as i32));
t_33 = (&*(t_32.clone()))((44u32 as i32));
t_34 = (&*(t_33.clone()))((420u32 as i32));
t_35 = (&*(t_34.clone()))((36u32 as i32));
t_36 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_37 = k_ui_demo_col_17(240u8);
t_38 = (&*(t_37.clone()))(244u8);
t_39 = (&*(t_38.clone()))(250u8);
t_40 = (&*(t_39.clone()))(255u8);
t_41 = Tstd_ui_Text { f0: Arc::<str>::from("Noema UI demo"), f1: f64::from_bits(4627448617123184640u64), f2: t_36.clone(), f3: t_40.clone() };
t_42 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
t_43 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C1) };
t_44 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_35.clone(), t_41.clone(), t_42.clone(), t_43.clone())) };
t_45 = { let mut __t = t_31.clone(); let __v = t_44.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_46 = k_ui_demo_rc_11((16u32 as i32));
t_47 = (&*(t_46.clone()))((84u32 as i32));
t_48 = (&*(t_47.clone()))((640u32 as i32));
t_49 = (&*(t_48.clone()))((24u32 as i32));
t_51 = k_ui_demo_cat_50(Arc::<str>::from("Clicks "));
t_53 = cp_9.f0.clone();
t_54 = k_ui_demo_num__52(t_53.clone());
t_55 = (&*(t_51.clone()))(t_54.clone());
t_56 = k_ui_demo_cat_50(t_55.clone());
t_57 = (&*(t_56.clone()))(Arc::<str>::from(", menu picks "));
t_58 = k_ui_demo_cat_50(t_57.clone());
t_59 = cp_9.f3.clone();
t_60 = k_ui_demo_num__52(t_59.clone());
t_61 = k_ui_demo_cat_50(t_60.clone());
t_62 = k_ui_demo_cat_50(Arc::<str>::from(", window "));
t_63 = __nm_bofs(((cp_14) as i128));
t_64 = k_ui_demo_num__52(t_63.clone());
t_65 = k_ui_demo_cat_50(t_64.clone());
t_66 = k_ui_demo_cat_50(Arc::<str>::from(" x "));
t_67 = __nm_bofs(((a0) as i128));
t_68 = k_ui_demo_num__52(t_67.clone());
t_69 = (&*(t_66.clone()))(t_68.clone());
t_70 = (&*(t_65.clone()))(t_69.clone());
t_71 = (&*(t_62.clone()))(t_70.clone());
t_72 = (&*(t_61.clone()))(t_71.clone());
t_73 = (&*(t_58.clone()))(t_72.clone());
t_74 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C1) };
t_75 = k_ui_demo_col_17(170u8);
t_76 = (&*(t_75.clone()))(180u8);
t_77 = (&*(t_76.clone()))(196u8);
t_78 = (&*(t_77.clone()))(255u8);
t_79 = Tstd_ui_Text { f0: t_73.clone(), f1: f64::from_bits(4624070917402656768u64), f2: t_74.clone(), f3: t_78.clone() };
t_80 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
t_81 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C1) };
t_82 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_49.clone(), t_79.clone(), t_80.clone(), t_81.clone())) };
t_83 = { let mut __t = t_45.clone(); let __v = t_82.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_84 = k_ui_demo_rc_11((16u32 as i32));
t_85 = (&*(t_84.clone()))((120u32 as i32));
t_86 = (&*(t_85.clone()))((150u32 as i32));
t_87 = (&*(t_86.clone()))((34u32 as i32));
t_89 = k_ui_demo_labe_88(Arc::<str>::from("Count clicks"));
t_90 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_91 = k_ui_demo_col_17(240u8);
t_92 = (&*(t_91.clone()))(244u8);
t_93 = (&*(t_92.clone()))(250u8);
t_94 = (&*(t_93.clone()))(255u8);
t_95 = Tstd_ui_Text { f0: Arc::<str>::from("Click me"), f1: f64::from_bits(4624633867356078080u64), f2: t_90.clone(), f3: t_94.clone() };
t_96 = __nm_blit(&*(Arc::<str>::from("0")));
t_97 = cp_9.f0.clone();
t_98 = __nm_blt(t_96.clone(), t_97.clone());
t_99 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C4(1u32, t_87.clone(), t_89.clone(), t_95.clone(), 1u8, t_98)) };
t_100 = { let mut __t = t_83.clone(); let __v = t_99.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_101 = k_ui_demo_rc_11((176u32 as i32));
t_102 = (&*(t_101.clone()))((120u32 as i32));
t_103 = (&*(t_102.clone()))((150u32 as i32));
t_104 = (&*(t_103.clone()))((34u32 as i32));
t_105 = k_ui_demo_labe_88(Arc::<str>::from("Disabled button"));
t_106 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_107 = k_ui_demo_col_17(240u8);
t_108 = (&*(t_107.clone()))(244u8);
t_109 = (&*(t_108.clone()))(250u8);
t_110 = (&*(t_109.clone()))(255u8);
t_111 = Tstd_ui_Text { f0: Arc::<str>::from("Disabled"), f1: f64::from_bits(4624633867356078080u64), f2: t_106.clone(), f3: t_110.clone() };
t_112 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C4(2u32, t_104.clone(), t_105.clone(), t_111.clone(), 0u8, 0u8)) };
t_113 = { let mut __t = t_100.clone(); let __v = t_112.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_114 = k_ui_demo_rc_11((16u32 as i32));
t_115 = (&*(t_114.clone()))((170u32 as i32));
t_116 = (&*(t_115.clone()))((310u32 as i32));
t_117 = (&*(t_116.clone()))((30u32 as i32));
t_118 = k_ui_demo_labe_88(Arc::<str>::from("Name"));
t_119 = cp_9.f2.clone();
t_120 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C5(3u32, t_117.clone(), t_118.clone(), t_119.clone())) };
t_121 = { let mut __t = t_113.clone(); let __v = t_120.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_122 = k_ui_demo_rc_11((16u32 as i32));
t_123 = (&*(t_122.clone()))((210u32 as i32));
t_124 = (&*(t_123.clone()))((150u32 as i32));
t_125 = (&*(t_124.clone()))((30u32 as i32));
t_126 = k_ui_demo_labe_88(Arc::<str>::from("Amount"));
t_127 = cp_9.f1.clone();
t_128 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C6(4u32, t_125.clone(), t_126.clone(), t_127, (0u64 as i64), (100u64 as i64))) };
t_129 = { let mut __t = t_121.clone(); let __v = t_128.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_130 = k_ui_demo_rc_11((360u32 as i32));
t_131 = (&*(t_130.clone()))((120u32 as i32));
t_132 = (&*(t_131.clone()))((128u32 as i32));
t_133 = (&*(t_132.clone()))((128u32 as i32));
t_134 = k_ui_demo_labe_88(Arc::<str>::from("Pixels"));
t_135 = Arc::new(Vec::<u32>::new());
t_137 = cp_9.f4.clone();
t_138 = k_ui_demo_pixe_136(t_137.clone());
t_139 = (&*(t_138.clone()))(4280827080u32);
t_140 = { let mut __t = t_135.clone(); let __v = t_139; Arc::make_mut(&mut __t).push(__v); __t };
t_141 = cp_9.f4.clone();
t_142 = k_ui_demo_pixe_136(t_141.clone());
t_143 = (&*(t_142.clone()))(4280837290u32);
t_144 = { let mut __t = t_140.clone(); let __v = t_143; Arc::make_mut(&mut __t).push(__v); __t };
t_145 = cp_9.f4.clone();
t_146 = k_ui_demo_pixe_136(t_145.clone());
t_147 = (&*(t_146.clone()))(4280847500u32);
t_148 = { let mut __t = t_144.clone(); let __v = t_147; Arc::make_mut(&mut __t).push(__v); __t };
t_149 = cp_9.f4.clone();
t_150 = k_ui_demo_pixe_136(t_149.clone());
t_151 = (&*(t_150.clone()))(4280857710u32);
t_152 = { let mut __t = t_148.clone(); let __v = t_151; Arc::make_mut(&mut __t).push(__v); __t };
t_153 = cp_9.f4.clone();
t_154 = k_ui_demo_pixe_136(t_153.clone());
t_155 = (&*(t_154.clone()))(4284103880u32);
t_156 = { let mut __t = t_152.clone(); let __v = t_155; Arc::make_mut(&mut __t).push(__v); __t };
t_157 = cp_9.f4.clone();
t_158 = k_ui_demo_pixe_136(t_157.clone());
t_159 = (&*(t_158.clone()))(4284114090u32);
t_160 = { let mut __t = t_156.clone(); let __v = t_159; Arc::make_mut(&mut __t).push(__v); __t };
t_161 = cp_9.f4.clone();
t_162 = k_ui_demo_pixe_136(t_161.clone());
t_163 = (&*(t_162.clone()))(4284124300u32);
t_164 = { let mut __t = t_160.clone(); let __v = t_163; Arc::make_mut(&mut __t).push(__v); __t };
t_165 = cp_9.f4.clone();
t_166 = k_ui_demo_pixe_136(t_165.clone());
t_167 = (&*(t_166.clone()))(4284134510u32);
t_168 = { let mut __t = t_164.clone(); let __v = t_167; Arc::make_mut(&mut __t).push(__v); __t };
t_169 = cp_9.f4.clone();
t_170 = k_ui_demo_pixe_136(t_169.clone());
t_171 = (&*(t_170.clone()))(4287380680u32);
t_172 = { let mut __t = t_168.clone(); let __v = t_171; Arc::make_mut(&mut __t).push(__v); __t };
t_173 = cp_9.f4.clone();
t_174 = k_ui_demo_pixe_136(t_173.clone());
t_175 = (&*(t_174.clone()))(4287390890u32);
t_176 = { let mut __t = t_172.clone(); let __v = t_175; Arc::make_mut(&mut __t).push(__v); __t };
t_177 = cp_9.f4.clone();
t_178 = k_ui_demo_pixe_136(t_177.clone());
t_179 = (&*(t_178.clone()))(4287401100u32);
t_180 = { let mut __t = t_176.clone(); let __v = t_179; Arc::make_mut(&mut __t).push(__v); __t };
t_181 = cp_9.f4.clone();
t_182 = k_ui_demo_pixe_136(t_181.clone());
t_183 = (&*(t_182.clone()))(4287411310u32);
t_184 = { let mut __t = t_180.clone(); let __v = t_183; Arc::make_mut(&mut __t).push(__v); __t };
t_185 = cp_9.f4.clone();
t_186 = k_ui_demo_pixe_136(t_185.clone());
t_187 = (&*(t_186.clone()))(4290657480u32);
t_188 = { let mut __t = t_184.clone(); let __v = t_187; Arc::make_mut(&mut __t).push(__v); __t };
t_189 = cp_9.f4.clone();
t_190 = k_ui_demo_pixe_136(t_189.clone());
t_191 = (&*(t_190.clone()))(4290667690u32);
t_192 = { let mut __t = t_188.clone(); let __v = t_191; Arc::make_mut(&mut __t).push(__v); __t };
t_193 = cp_9.f4.clone();
t_194 = k_ui_demo_pixe_136(t_193.clone());
t_195 = (&*(t_194.clone()))(4290677900u32);
t_196 = { let mut __t = t_192.clone(); let __v = t_195; Arc::make_mut(&mut __t).push(__v); __t };
t_197 = cp_9.f4.clone();
t_198 = k_ui_demo_pixe_136(t_197.clone());
t_199 = (&*(t_198.clone()))(4290688110u32);
t_200 = { let mut __t = t_196.clone(); let __v = t_199; Arc::make_mut(&mut __t).push(__v); __t };
t_201 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C7(5u32, t_133.clone(), t_134.clone(), 4u32, 4u32, t_200.clone())) };
t_202 = { let mut __t = t_129.clone(); let __v = t_201.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_203 = k_ui_demo_rc_11((356u32 as i32));
t_204 = (&*(t_203.clone()))((116u32 as i32));
t_205 = (&*(t_204.clone()))((136u32 as i32));
t_206 = (&*(t_205.clone()))((136u32 as i32));
t_207 = k_ui_demo_col_17(110u8);
t_208 = (&*(t_207.clone()))(170u8);
t_209 = (&*(t_208.clone()))(255u8);
t_210 = (&*(t_209.clone()))(255u8);
t_211 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C1(t_206.clone(), f64::from_bits(4611686018427387904u64), t_210.clone())) };
t_212 = { let mut __t = t_202.clone(); let __v = t_211.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_213 = k_ui_demo_col_17(70u8);
t_214 = (&*(t_213.clone()))(78u8);
t_215 = (&*(t_214.clone()))(92u8);
t_216 = (&*(t_215.clone()))(255u8);
t_217 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C2((16u32 as i32), (270u32 as i32), (492u32 as i32), (270u32 as i32), f64::from_bits(4611686018427387904u64), t_216.clone())) };
t_218 = { let mut __t = t_212.clone(); let __v = t_217.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_219 = k_ui_demo_rc_11((16u32 as i32));
t_220 = (&*(t_219.clone()))((284u32 as i32));
t_221 = (&*(t_220.clone()))((200u32 as i32));
t_222 = (&*(t_221.clone()))((44u32 as i32));
t_223 = Arc::new(Vec::<Tstd_ui_Node>::new());
t_224 = k_ui_demo_rc_11((16u32 as i32));
t_225 = (&*(t_224.clone()))((284u32 as i32));
t_226 = (&*(t_225.clone()))((200u32 as i32));
t_227 = (&*(t_226.clone()))((44u32 as i32));
t_228 = k_ui_demo_col_17(48u8);
t_229 = (&*(t_228.clone()))(56u8);
t_230 = (&*(t_229.clone()))(70u8);
t_231 = (&*(t_230.clone()))(255u8);
t_232 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(t_227.clone(), t_231.clone())) };
t_233 = { let mut __t = t_223.clone(); let __v = t_232.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_234 = k_ui_demo_rc_11((24u32 as i32));
t_235 = (&*(t_234.clone()))((284u32 as i32));
t_236 = (&*(t_235.clone()))((600u32 as i32));
t_237 = (&*(t_236.clone()))((44u32 as i32));
t_238 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_239 = k_ui_demo_col_17(255u8);
t_240 = (&*(t_239.clone()))(220u8);
t_241 = (&*(t_240.clone()))(140u8);
t_242 = (&*(t_241.clone()))(255u8);
t_243 = Tstd_ui_Text { f0: Arc::<str>::from("This text is wider than its clip rectangle and is cut at the edge"), f1: f64::from_bits(4624633867356078080u64), f2: t_238.clone(), f3: t_242.clone() };
t_244 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
t_245 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C1) };
t_246 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_237.clone(), t_243.clone(), t_244.clone(), t_245.clone())) };
t_247 = { let mut __t = t_233.clone(); let __v = t_246.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_248 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C8(t_222.clone(), t_247.clone())) };
t_249 = { let mut __t = t_218.clone(); let __v = t_248.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_250 = k_ui_demo_rc_11((240u32 as i32));
t_251 = (&*(t_250.clone()))((284u32 as i32));
t_252 = (&*(t_251.clone()))((252u32 as i32));
t_253 = (&*(t_252.clone()))((44u32 as i32));
t_254 = k_ui_demo_col_17(140u8);
t_255 = (&*(t_254.clone()))(148u8);
t_256 = (&*(t_255.clone()))(162u8);
t_257 = (&*(t_256.clone()))(255u8);
t_258 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C1(t_253.clone(), f64::from_bits(4607182418800017408u64), t_257.clone())) };
t_259 = { let mut __t = t_249.clone(); let __v = t_258.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_260 = k_ui_demo_rc_11((240u32 as i32));
t_261 = (&*(t_260.clone()))((284u32 as i32));
t_262 = (&*(t_261.clone()))((252u32 as i32));
t_263 = (&*(t_262.clone()))((44u32 as i32));
t_264 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_265 = k_ui_demo_col_17(200u8);
t_266 = (&*(t_265.clone()))(255u8);
t_267 = (&*(t_266.clone()))(200u8);
t_268 = (&*(t_267.clone()))(255u8);
t_269 = Tstd_ui_Text { f0: Arc::<str>::from("Centered text"), f1: f64::from_bits(4624633867356078080u64), f2: t_264.clone(), f3: t_268.clone() };
t_270 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C1) };
t_271 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C1) };
t_272 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_263.clone(), t_269.clone(), t_270.clone(), t_271.clone())) };
t_273 = { let mut __t = t_259.clone(); let __v = t_272.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_274 = k_ui_demo_rc_11((16u32 as i32));
t_275 = (&*(t_274.clone()))((340u32 as i32));
t_276 = (&*(t_275.clone()))((476u32 as i32));
t_277 = (&*(t_276.clone()))((24u32 as i32));
t_278 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_279 = k_ui_demo_col_17(140u8);
t_280 = (&*(t_279.clone()))(148u8);
t_281 = (&*(t_280.clone()))(162u8);
t_282 = (&*(t_281.clone()))(255u8);
t_283 = Tstd_ui_Text { f0: Arc::<str>::from("Right aligned caption"), f1: f64::from_bits(4622945017495814144u64), f2: t_278.clone(), f3: t_282.clone() };
t_284 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C2) };
t_285 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
t_286 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_277.clone(), t_283.clone(), t_284.clone(), t_285.clone())) };
t_287 = { let mut __t = t_273.clone(); let __v = t_286.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_288 = k_ui_demo_rc_11((0u32 as i32));
t_289 = (a0).wrapping_sub((26u32 as i32));
t_290 = (&*(t_288.clone()))(t_289);
t_291 = (&*(t_290.clone()))(cp_14);
t_292 = (&*(t_291.clone()))((26u32 as i32));
t_293 = k_ui_demo_col_17(38u8);
t_294 = (&*(t_293.clone()))(43u8);
t_295 = (&*(t_294.clone()))(54u8);
t_296 = (&*(t_295.clone()))(255u8);
t_297 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(t_292.clone(), t_296.clone())) };
t_298 = { let mut __t = t_287.clone(); let __v = t_297.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_299 = k_ui_demo_rc_11((10u32 as i32));
t_300 = (a0).wrapping_sub((26u32 as i32));
t_301 = (&*(t_299.clone()))(t_300);
t_302 = (&*(t_301.clone()))(cp_14);
t_303 = (&*(t_302.clone()))((26u32 as i32));
t_304 = k_ui_demo_cat_50(Arc::<str>::from("Name: "));
t_305 = cp_9.f2.clone();
t_306 = (&*(t_304.clone()))(t_305.clone());
t_307 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_308 = k_ui_demo_col_17(170u8);
t_309 = (&*(t_308.clone()))(180u8);
t_310 = (&*(t_309.clone()))(196u8);
t_311 = (&*(t_310.clone()))(255u8);
t_312 = Tstd_ui_Text { f0: t_306.clone(), f1: f64::from_bits(4622945017495814144u64), f2: t_307.clone(), f3: t_311.clone() };
t_313 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
t_314 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C1) };
t_315 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_303.clone(), t_312.clone(), t_313.clone(), t_314.clone())) };
t_316 = { let mut __t = t_298.clone(); let __v = t_315.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_317 = k_ui_demo_rc_11((500u32 as i32));
t_318 = (&*(t_317.clone()))((120u32 as i32));
t_319 = (&*(t_318.clone()))((16u32 as i32));
t_320 = (&*(t_319.clone()))((16u32 as i32));
t_322 = k_ui_demo_mask_321();
t_323 = k_ui_demo_col_17(255u8);
t_324 = (&*(t_323.clone()))(200u8);
t_325 = (&*(t_324.clone()))(90u8);
t_326 = (&*(t_325.clone()))(255u8);
t_327 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C10(t_320.clone(), t_322.clone(), t_326.clone())) };
t_328 = { let mut __t = t_316.clone(); let __v = t_327.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_329 = k_ui_demo_rc_11((500u32 as i32));
t_330 = (&*(t_329.clone()))((150u32 as i32));
t_331 = (&*(t_330.clone()))((24u32 as i32));
t_332 = (&*(t_331.clone()))((24u32 as i32));
t_333 = k_ui_demo_labe_88(Arc::<str>::from("Icon button"));
t_334 = k_ui_demo_mask_321();
t_335 = __nm_blit(&*(Arc::<str>::from("1")));
t_336 = cp_9.f0.clone();
t_337 = __nm_blt(t_335.clone(), t_336.clone());
t_338 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C11(9u32, t_332.clone(), t_333.clone(), t_334.clone(), 1u8, t_337)) };
x_339 = { let mut __t = t_328.clone(); let __v = t_338.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_341 = k_ui_demo_btn_340(6u32);
t_342 = (&*(t_341.clone()))((16u32 as i32));
t_343 = (&*(t_342.clone()))(Arc::<str>::from("Open URL"));
t_344 = { let mut __t = x_339.clone(); let __v = t_343.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_345 = k_ui_demo_btn_340(7u32);
t_346 = (&*(t_345.clone()))((176u32 as i32));
t_347 = (&*(t_346.clone()))(Arc::<str>::from("Pick file"));
t_348 = { let mut __t = t_344.clone(); let __v = t_347.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_349 = k_ui_demo_btn_340(8u32);
t_350 = (&*(t_349.clone()))((336u32 as i32));
t_351 = (&*(t_350.clone()))(Arc::<str>::from("Write file"));
x_352 = { let mut __t = t_348.clone(); let __v = t_351.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_354 = k_ui_demo_styl_353();
t_355 = k_ui_demo_col_17(26u8);
t_356 = (&*(t_355.clone()))(29u8);
t_357 = (&*(t_356.clone()))(36u8);
t_358 = (&*(t_357.clone()))(255u8);
return Tstd_ui_Frame { f0: t_354.clone(), f1: t_358.clone(), f2: x_352.clone(), f3: Arc::<str>::from("Noema UI demo") };
}

pub fn lam_7(mut cp_359: Tui_demo_State, mut a0: i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Frame> {
return { let __c0 = cp_359.clone(); let __c1 = a0; (Arc::new(move |_a0: i32| -> Tstd_ui_Frame { lam_8(__c0.clone(), __c1.clone(), _a0) }) as Arc<dyn Fn(i32) -> Tstd_ui_Frame>) };
}

pub fn k_ui_demo_view_1(mut a0: Tui_demo_State) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Frame>> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Frame> { lam_7(__c0.clone(), _a0) }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Frame>>) };
}

pub fn lam_362(mut cp_363: i32, mut cp_364: i32, mut cp_365: i32, mut a0: i32) -> Tstd_ui_Rect {
return Tstd_ui_Rect { f0: cp_363, f1: cp_364, f2: cp_365, f3: a0 };
}

pub fn lam_361(mut cp_366: i32, mut cp_367: i32, mut a0: i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> {
return { let __c0 = cp_366; let __c1 = cp_367; let __c2 = a0; (Arc::new(move |_a0: i32| -> Tstd_ui_Rect { lam_362(__c0.clone(), __c1.clone(), __c2.clone(), _a0) }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>) };
}

pub fn lam_360(mut cp_368: i32, mut a0: i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> {
return { let __c0 = cp_368; let __c1 = a0; (Arc::new(move |_a0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { lam_361(__c0.clone(), __c1.clone(), _a0) }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>) };
}

pub fn k_ui_demo_rc_11(mut a0: i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> {
return { let __c0 = a0; (Arc::new(move |_a0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { lam_360(__c0.clone(), _a0) }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>) };
}

pub fn lam_371(mut cp_372: u8, mut cp_373: u8, mut cp_374: u8, mut a0: u8) -> Tstd_ui_Color {
return Tstd_ui_Color { f0: cp_372, f1: cp_373, f2: cp_374, f3: a0 };
}

pub fn lam_370(mut cp_375: u8, mut cp_376: u8, mut a0: u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color> {
return { let __c0 = cp_375; let __c1 = cp_376; let __c2 = a0; (Arc::new(move |_a0: u8| -> Tstd_ui_Color { lam_371(__c0.clone(), __c1.clone(), __c2.clone(), _a0) }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>) };
}

pub fn lam_369(mut cp_377: u8, mut a0: u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> {
return { let __c0 = cp_377; let __c1 = a0; (Arc::new(move |_a0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { lam_370(__c0.clone(), __c1.clone(), _a0) }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>) };
}

pub fn k_ui_demo_col_17(mut a0: u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> {
return { let __c0 = a0; (Arc::new(move |_a0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { lam_369(__c0.clone(), _a0) }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>) };
}

pub fn k_ui_demo_menu_28() -> Arc<Vec<Tstd_ui_Menu>> {
let mut t_378: Arc<Vec<Tstd_ui_Menu>> = Arc::new(Vec::new());
let mut t_379: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_380: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_381: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_382: Tstd_ui_MenuItem = Tstd_ui_MenuItem::__nm_zero();
let mut t_383: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_384: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_385: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_386: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_387: Tstd_ui_MenuItem = Tstd_ui_MenuItem::__nm_zero();
let mut t_388: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_389: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_390: Tstd_ui_MenuItem = Tstd_ui_MenuItem::__nm_zero();
let mut t_391: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_392: Tstd_ui_MenuItem = Tstd_ui_MenuItem::__nm_zero();
let mut t_393: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_394: Tstd_ui_MenuItem = Tstd_ui_MenuItem::__nm_zero();
let mut t_395: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_396: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_397: Tstd_ui_MenuItem = Tstd_ui_MenuItem::__nm_zero();
let mut t_398: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_399: Tstd_ui_Menu = Tstd_ui_Menu::__nm_zero();
let mut t_400: Arc<Vec<Tstd_ui_Menu>> = Arc::new(Vec::new());
let mut t_401: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_402: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_403: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_404: Tstd_ui_MenuItem = Tstd_ui_MenuItem::__nm_zero();
let mut t_405: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_406: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_407: Tstd_ui_MenuItem = Tstd_ui_MenuItem::__nm_zero();
let mut t_408: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_409: Tstd_ui_Menu = Tstd_ui_Menu::__nm_zero();
t_378 = Arc::new(Vec::<Tstd_ui_Menu>::new());
t_379 = k_ui_demo_labe_88(Arc::<str>::from("File"));
t_380 = Arc::new(Vec::<Tstd_ui_MenuItem>::new());
t_381 = k_ui_demo_labe_88(Arc::<str>::from("Count"));
t_382 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(10u32, t_381.clone(), Arc::<str>::from("Ctrl+K"), 1u8, 0u8)) };
t_383 = { let mut __t = t_380.clone(); let __v = t_382.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_384 = k_ui_demo_labe_88(Arc::<str>::from("Recent"));
t_385 = Arc::new(Vec::<Tstd_ui_MenuItem>::new());
t_386 = k_ui_demo_labe_88(Arc::<str>::from("First"));
t_387 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(11u32, t_386.clone(), Arc::<str>::from(""), 1u8, 1u8)) };
t_388 = { let mut __t = t_385.clone(); let __v = t_387.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_389 = k_ui_demo_labe_88(Arc::<str>::from("Second (disabled)"));
t_390 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(12u32, t_389.clone(), Arc::<str>::from(""), 0u8, 0u8)) };
t_391 = { let mut __t = t_388.clone(); let __v = t_390.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_392 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C2(t_384.clone(), t_391.clone())) };
t_393 = { let mut __t = t_383.clone(); let __v = t_392.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_394 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C1) };
t_395 = { let mut __t = t_393.clone(); let __v = t_394.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_396 = k_ui_demo_labe_88(Arc::<str>::from("Quit"));
t_397 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(13u32, t_396.clone(), Arc::<str>::from("Ctrl+Q"), 1u8, 0u8)) };
t_398 = { let mut __t = t_395.clone(); let __v = t_397.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_399 = Tstd_ui_Menu { f0: t_379.clone(), f1: t_398.clone() };
t_400 = { let mut __t = t_378.clone(); let __v = t_399.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_401 = k_ui_demo_labe_88(Arc::<str>::from("View"));
t_402 = Arc::new(Vec::<Tstd_ui_MenuItem>::new());
t_403 = k_ui_demo_labe_88(Arc::<str>::from("Zoom in"));
t_404 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(20u32, t_403.clone(), Arc::<str>::from("Ctrl++"), 1u8, 0u8)) };
t_405 = { let mut __t = t_402.clone(); let __v = t_404.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_406 = k_ui_demo_labe_88(Arc::<str>::from("Zoom out"));
t_407 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(21u32, t_406.clone(), Arc::<str>::from("Ctrl+-"), 1u8, 0u8)) };
t_408 = { let mut __t = t_405.clone(); let __v = t_407.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_409 = Tstd_ui_Menu { f0: t_401.clone(), f1: t_408.clone() };
return { let mut __t = t_400.clone(); let __v = t_409.clone(); Arc::make_mut(&mut __t).push(__v); __t };
}

pub fn lam_410(mut cp_411: Arc<str>, mut a0: Arc<str>) -> Arc<str> {
return __nm_cat(&*(cp_411.clone()), &*(a0.clone()));
}

pub fn k_ui_demo_cat_50(mut a0: Arc<str>) -> Arc<dyn Fn(Arc<str>) -> Arc<str>> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: Arc<str>| -> Arc<str> { lam_410(__c0.clone(), _a0) }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>) };
}

pub fn k_ui_demo_num__52(mut a0: Big) -> Arc<str> {
return __nm_bdec(a0.clone());
}

pub fn k_ui_demo_labe_88(mut a0: Arc<str>) -> Tstd_ui_Label {
let mut t_412: Big = Big::default();
let mut t_413: Big = Big::default();
let mut t_414: u8 = 0u8;
let mut t_415: Big = Big::default();
let mut t_416: Big = Big::default();
let mut t_417: Big = Big::default();
let mut t_418: Big = Big::default();
let mut t_419: Big = Big::default();
let mut t_420: u64 = 0u64;
let mut t_421: Arc<str> = Arc::<str>::from("");
t_412 = __nm_blit(&*(Arc::<str>::from("0")));
t_413 = __nm_bofu(((__nm_sblen(&*(a0.clone()))) as u128));
if (((__nm_blt(t_412.clone(), __nm_blit(&*(Arc::<str>::from("0"))))) | (__nm_ble(t_413.clone(), t_412.clone())))) != 0 {
__nm_fail(&*(Arc::<str>::from("str.byteAt: index out of range")));
} else {
}
t_414 = __nm_sbat(&*(a0.clone()), ((__nm_btos(t_412.clone())) as u64));
t_415 = __nm_blit(&*(Arc::<str>::from("1")));
t_416 = __nm_bofu(((__nm_sblen(&*(a0.clone()))) as u128));
t_417 = __nm_blit(&*(Arc::<str>::from("1")));
t_418 = __nm_bsub(t_416.clone(), t_417.clone());
t_419 = __nm_bofu(((__nm_sblen(&*(a0.clone()))) as u128));
if (((__nm_blt(t_415.clone(), __nm_blit(&*(Arc::<str>::from("0"))))) | (((__nm_blt(t_418.clone(), __nm_blit(&*(Arc::<str>::from("0"))))) | (((__nm_blt(t_419.clone(), t_415.clone())) | (__nm_blt(__nm_bsub(t_419.clone(), t_415.clone()), t_418.clone())))))))) != 0 {
__nm_fail(&*(Arc::<str>::from("str.slice: range out of bounds")));
} else {
}
t_420 = (((__nm_btos(t_415.clone())) as u64)).wrapping_add(((__nm_btos(t_418.clone())) as u64));
if ((((((__nm_sbound(&*(a0.clone()), ((__nm_btos(t_415.clone())) as u64))) == (0u8)) as u8)) | ((((__nm_sbound(&*(a0.clone()), t_420)) == (0u8)) as u8)))) != 0 {
__nm_fail(&*(Arc::<str>::from("str.slice: not on character boundaries")));
} else {
}
t_421 = __nm_sslice(&*(a0.clone()), ((__nm_btos(t_415.clone())) as u64), ((__nm_btos(t_418.clone())) as u64));
return Tstd_ui_Label { f0: t_414, f1: t_421.clone() };
}

pub fn lam_422(mut cp_423: Big, mut a0: u32) -> u32 {
let mut t_424: Big = Big::default();
let mut t_425: Big = Big::default();
let mut t_426: u32 = 0u32;
let mut t_427: u32 = 0u32;
t_424 = __nm_blit(&*(Arc::<str>::from("8")));
if (__nm_beq(t_424.clone(), __nm_blit(&*(Arc::<str>::from("0"))))) != 0 {
__nm_fail(&*(Arc::<str>::from("division by zero")));
} else {
}
t_425 = __nm_bemod(cp_423.clone(), t_424.clone());
if (((__nm_blt(t_425.clone(), __nm_blit(&*(Arc::<str>::from("0"))))) | (__nm_blt(__nm_blit(&*(Arc::<str>::from("4294967295"))), t_425.clone())))) != 0 {
__nm_fail(&*(Arc::<str>::from("u32 out of range")));
} else {
}
t_426 = ((__nm_btos(t_425.clone())) as u32);
t_427 = (t_426).wrapping_mul(32u32);
return (a0).wrapping_add(t_427);
}

pub fn k_ui_demo_pixe_136(mut a0: Big) -> Arc<dyn Fn(u32) -> u32> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: u32| -> u32 { lam_422(__c0.clone(), _a0) }) as Arc<dyn Fn(u32) -> u32>) };
}

pub fn k_ui_demo_mask_321() -> Tstd_ui_Mask {
let mut t_428: Arc<Vec<u8>> = Arc::new(Vec::new());
let mut t_429: Arc<Vec<u8>> = Arc::new(Vec::new());
let mut t_430: Arc<Vec<u8>> = Arc::new(Vec::new());
let mut t_431: Arc<Vec<u8>> = Arc::new(Vec::new());
let mut t_432: Arc<Vec<u8>> = Arc::new(Vec::new());
let mut t_433: Arc<Vec<u8>> = Arc::new(Vec::new());
let mut t_434: Arc<Vec<u8>> = Arc::new(Vec::new());
let mut t_435: Arc<Vec<u8>> = Arc::new(Vec::new());
let mut t_436: Arc<Vec<u8>> = Arc::new(Vec::new());
let mut t_437: Arc<Vec<u8>> = Arc::new(Vec::new());
let mut t_438: Arc<Vec<u8>> = Arc::new(Vec::new());
let mut t_439: Arc<Vec<u8>> = Arc::new(Vec::new());
let mut t_440: Arc<Vec<u8>> = Arc::new(Vec::new());
let mut t_441: Arc<Vec<u8>> = Arc::new(Vec::new());
let mut t_442: Arc<Vec<u8>> = Arc::new(Vec::new());
let mut t_443: Arc<Vec<u8>> = Arc::new(Vec::new());
let mut t_444: Arc<Vec<u8>> = Arc::new(Vec::new());
t_428 = Arc::new(Vec::<u8>::new());
t_429 = { let mut __t = t_428.clone(); let __v = 0u8; Arc::make_mut(&mut __t).push(__v); __t };
t_430 = { let mut __t = t_429.clone(); let __v = 1u8; Arc::make_mut(&mut __t).push(__v); __t };
t_431 = { let mut __t = t_430.clone(); let __v = 1u8; Arc::make_mut(&mut __t).push(__v); __t };
t_432 = { let mut __t = t_431.clone(); let __v = 0u8; Arc::make_mut(&mut __t).push(__v); __t };
t_433 = { let mut __t = t_432.clone(); let __v = 1u8; Arc::make_mut(&mut __t).push(__v); __t };
t_434 = { let mut __t = t_433.clone(); let __v = 1u8; Arc::make_mut(&mut __t).push(__v); __t };
t_435 = { let mut __t = t_434.clone(); let __v = 1u8; Arc::make_mut(&mut __t).push(__v); __t };
t_436 = { let mut __t = t_435.clone(); let __v = 1u8; Arc::make_mut(&mut __t).push(__v); __t };
t_437 = { let mut __t = t_436.clone(); let __v = 1u8; Arc::make_mut(&mut __t).push(__v); __t };
t_438 = { let mut __t = t_437.clone(); let __v = 1u8; Arc::make_mut(&mut __t).push(__v); __t };
t_439 = { let mut __t = t_438.clone(); let __v = 1u8; Arc::make_mut(&mut __t).push(__v); __t };
t_440 = { let mut __t = t_439.clone(); let __v = 1u8; Arc::make_mut(&mut __t).push(__v); __t };
t_441 = { let mut __t = t_440.clone(); let __v = 0u8; Arc::make_mut(&mut __t).push(__v); __t };
t_442 = { let mut __t = t_441.clone(); let __v = 1u8; Arc::make_mut(&mut __t).push(__v); __t };
t_443 = { let mut __t = t_442.clone(); let __v = 1u8; Arc::make_mut(&mut __t).push(__v); __t };
t_444 = { let mut __t = t_443.clone(); let __v = 0u8; Arc::make_mut(&mut __t).push(__v); __t };
return Tstd_ui_Mask { f0: 4u32, f1: 4u32, f2: t_444.clone() };
}

pub fn lam_446(mut cp_447: u32, mut cp_448: i32, mut a0: Arc<str>) -> Tstd_ui_Node {
let mut t_449: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_450: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_451: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_452: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_453: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_454: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_455: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_456: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_457: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_458: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_459: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
t_449 = k_ui_demo_rc_11(cp_448);
t_450 = (&*(t_449.clone()))((372u32 as i32));
t_451 = (&*(t_450.clone()))((150u32 as i32));
t_452 = (&*(t_451.clone()))((34u32 as i32));
t_453 = k_ui_demo_labe_88(a0.clone());
t_454 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_455 = k_ui_demo_col_17(240u8);
t_456 = (&*(t_455.clone()))(244u8);
t_457 = (&*(t_456.clone()))(250u8);
t_458 = (&*(t_457.clone()))(255u8);
t_459 = Tstd_ui_Text { f0: a0.clone(), f1: f64::from_bits(4624633867356078080u64), f2: t_454.clone(), f3: t_458.clone() };
return Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C4(cp_447, t_452.clone(), t_453.clone(), t_459.clone(), 1u8, 0u8)) };
}

pub fn lam_445(mut cp_460: u32, mut a0: i32) -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node> {
return { let __c0 = cp_460; let __c1 = a0; (Arc::new(move |_a0: Arc<str>| -> Tstd_ui_Node { lam_446(__c0.clone(), __c1.clone(), _a0) }) as Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>) };
}

pub fn k_ui_demo_btn_340(mut a0: u32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>> {
return { let __c0 = a0; (Arc::new(move |_a0: i32| -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node> { lam_445(__c0.clone(), _a0) }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>>) };
}

pub fn k_ui_demo_styl_353() -> Tstd_ui_Style {
let mut t_461: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_462: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_463: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_464: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_465: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_466: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_467: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_468: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_469: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_470: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_471: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_472: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_473: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_474: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_475: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_476: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_477: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_478: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_479: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_480: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_481: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_482: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_483: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_484: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_485: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_486: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_487: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_488: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_489: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_490: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_491: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_492: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_493: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_494: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_495: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_496: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_497: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_498: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_499: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_500: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_501: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_502: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_503: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_504: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_505: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_506: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_507: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_508: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_509: Arc<Vec<Tstd_ui_WidgetVisuals>> = Arc::new(Vec::new());
let mut t_510: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_511: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_512: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_513: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_514: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_515: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_516: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_517: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_518: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_519: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_520: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_521: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_522: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_523: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_524: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_525: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_526: Tstd_ui_WidgetVisuals = Tstd_ui_WidgetVisuals::__nm_zero();
let mut t_527: Arc<Vec<Tstd_ui_WidgetVisuals>> = Arc::new(Vec::new());
let mut t_528: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_529: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_530: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_531: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_532: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_533: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_534: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_535: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_536: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_537: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_538: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_539: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_540: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_541: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_542: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_543: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_544: Tstd_ui_WidgetVisuals = Tstd_ui_WidgetVisuals::__nm_zero();
let mut t_545: Arc<Vec<Tstd_ui_WidgetVisuals>> = Arc::new(Vec::new());
let mut t_546: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_547: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_548: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_549: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_550: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_551: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_552: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_553: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_554: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_555: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_556: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_557: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_558: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_559: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_560: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_561: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_562: Tstd_ui_WidgetVisuals = Tstd_ui_WidgetVisuals::__nm_zero();
let mut t_563: Arc<Vec<Tstd_ui_WidgetVisuals>> = Arc::new(Vec::new());
let mut t_564: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_565: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_566: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_567: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_568: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_569: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_570: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_571: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_572: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_573: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_574: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_575: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_576: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_577: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_578: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_579: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_580: Tstd_ui_WidgetVisuals = Tstd_ui_WidgetVisuals::__nm_zero();
let mut t_581: Arc<Vec<Tstd_ui_WidgetVisuals>> = Arc::new(Vec::new());
let mut t_582: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_583: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_584: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_585: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_586: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_587: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_588: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_589: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_590: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_591: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_592: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_593: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_594: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_595: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_596: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_597: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_598: Tstd_ui_WidgetVisuals = Tstd_ui_WidgetVisuals::__nm_zero();
let mut t_599: Arc<Vec<Tstd_ui_WidgetVisuals>> = Arc::new(Vec::new());
let mut t_600: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_601: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_602: Tstd_ui_TextStyle = Tstd_ui_TextStyle::__nm_zero();
let mut t_603: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_604: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_605: Tstd_ui_TextStyle = Tstd_ui_TextStyle::__nm_zero();
let mut t_606: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_607: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_608: Tstd_ui_TextStyle = Tstd_ui_TextStyle::__nm_zero();
let mut t_609: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_610: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_611: Tstd_ui_TextStyle = Tstd_ui_TextStyle::__nm_zero();
let mut t_612: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_613: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_614: Tstd_ui_TextStyle = Tstd_ui_TextStyle::__nm_zero();
let mut t_615: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_616: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_617: Tstd_ui_TextStyle = Tstd_ui_TextStyle::__nm_zero();
let mut t_618: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_619: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_620: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_621: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_622: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_623: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_624: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_625: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_626: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_627: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_628: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_629: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_630: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_631: Tstd_ui_Pressed = Tstd_ui_Pressed::__nm_zero();
t_461 = k_ui_demo_col_17(26u8);
t_462 = (&*(t_461.clone()))(29u8);
t_463 = (&*(t_462.clone()))(36u8);
t_464 = (&*(t_463.clone()))(255u8);
t_465 = k_ui_demo_col_17(30u8);
t_466 = (&*(t_465.clone()))(34u8);
t_467 = (&*(t_466.clone()))(42u8);
t_468 = (&*(t_467.clone()))(255u8);
t_469 = k_ui_demo_col_17(70u8);
t_470 = (&*(t_469.clone()))(78u8);
t_471 = (&*(t_470.clone()))(92u8);
t_472 = (&*(t_471.clone()))(255u8);
t_473 = k_ui_demo_col_17(32u8);
t_474 = (&*(t_473.clone()))(36u8);
t_475 = (&*(t_474.clone()))(44u8);
t_476 = (&*(t_475.clone()))(255u8);
t_477 = k_ui_demo_col_17(18u8);
t_478 = (&*(t_477.clone()))(20u8);
t_479 = (&*(t_478.clone()))(26u8);
t_480 = (&*(t_479.clone()))(255u8);
t_481 = k_ui_demo_col_17(22u8);
t_482 = (&*(t_481.clone()))(25u8);
t_483 = (&*(t_482.clone()))(32u8);
t_484 = (&*(t_483.clone()))(255u8);
t_485 = k_ui_demo_col_17(255u8);
t_486 = (&*(t_485.clone()))(190u8);
t_487 = (&*(t_486.clone()))(80u8);
t_488 = (&*(t_487.clone()))(255u8);
t_489 = k_ui_demo_col_17(255u8);
t_490 = (&*(t_489.clone()))(100u8);
t_491 = (&*(t_490.clone()))(100u8);
t_492 = (&*(t_491.clone()))(255u8);
t_493 = k_ui_demo_col_17(110u8);
t_494 = (&*(t_493.clone()))(170u8);
t_495 = (&*(t_494.clone()))(255u8);
t_496 = (&*(t_495.clone()))(255u8);
t_497 = k_ui_demo_col_17(140u8);
t_498 = (&*(t_497.clone()))(148u8);
t_499 = (&*(t_498.clone()))(162u8);
t_500 = (&*(t_499.clone()))(255u8);
t_501 = k_ui_demo_col_17(50u8);
t_502 = (&*(t_501.clone()))(100u8);
t_503 = (&*(t_502.clone()))(180u8);
t_504 = (&*(t_503.clone()))(160u8);
t_505 = k_ui_demo_col_17(120u8);
t_506 = (&*(t_505.clone()))(170u8);
t_507 = (&*(t_506.clone()))(255u8);
t_508 = (&*(t_507.clone()))(255u8);
t_509 = Arc::new(Vec::<Tstd_ui_WidgetVisuals>::new());
t_510 = k_ui_demo_col_17(34u8);
t_511 = (&*(t_510.clone()))(38u8);
t_512 = (&*(t_511.clone()))(46u8);
t_513 = (&*(t_512.clone()))(255u8);
t_514 = k_ui_demo_col_17(34u8);
t_515 = (&*(t_514.clone()))(38u8);
t_516 = (&*(t_515.clone()))(46u8);
t_517 = (&*(t_516.clone()))(255u8);
t_518 = k_ui_demo_col_17(60u8);
t_519 = (&*(t_518.clone()))(66u8);
t_520 = (&*(t_519.clone()))(78u8);
t_521 = (&*(t_520.clone()))(255u8);
t_522 = k_ui_demo_col_17(190u8);
t_523 = (&*(t_522.clone()))(196u8);
t_524 = (&*(t_523.clone()))(208u8);
t_525 = (&*(t_524.clone()))(255u8);
t_526 = Tstd_ui_WidgetVisuals { f0: t_513.clone(), f1: t_517.clone(), f2: f64::from_bits(4607182418800017408u64), f3: t_521.clone(), f4: 2u8, f5: f64::from_bits(4607182418800017408u64), f6: t_525.clone(), f7: f64::from_bits(0u64) };
t_527 = { let mut __t = t_509.clone(); let __v = t_526.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_528 = k_ui_demo_col_17(52u8);
t_529 = (&*(t_528.clone()))(58u8);
t_530 = (&*(t_529.clone()))(70u8);
t_531 = (&*(t_530.clone()))(255u8);
t_532 = k_ui_demo_col_17(48u8);
t_533 = (&*(t_532.clone()))(54u8);
t_534 = (&*(t_533.clone()))(66u8);
t_535 = (&*(t_534.clone()))(255u8);
t_536 = k_ui_demo_col_17(70u8);
t_537 = (&*(t_536.clone()))(78u8);
t_538 = (&*(t_537.clone()))(92u8);
t_539 = (&*(t_538.clone()))(255u8);
t_540 = k_ui_demo_col_17(220u8);
t_541 = (&*(t_540.clone()))(224u8);
t_542 = (&*(t_541.clone()))(230u8);
t_543 = (&*(t_542.clone()))(255u8);
t_544 = Tstd_ui_WidgetVisuals { f0: t_531.clone(), f1: t_535.clone(), f2: f64::from_bits(4607182418800017408u64), f3: t_539.clone(), f4: 3u8, f5: f64::from_bits(4607182418800017408u64), f6: t_543.clone(), f7: f64::from_bits(0u64) };
t_545 = { let mut __t = t_527.clone(); let __v = t_544.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_546 = k_ui_demo_col_17(66u8);
t_547 = (&*(t_546.clone()))(76u8);
t_548 = (&*(t_547.clone()))(96u8);
t_549 = (&*(t_548.clone()))(255u8);
t_550 = k_ui_demo_col_17(62u8);
t_551 = (&*(t_550.clone()))(72u8);
t_552 = (&*(t_551.clone()))(92u8);
t_553 = (&*(t_552.clone()))(255u8);
t_554 = k_ui_demo_col_17(110u8);
t_555 = (&*(t_554.clone()))(150u8);
t_556 = (&*(t_555.clone()))(220u8);
t_557 = (&*(t_556.clone()))(255u8);
t_558 = k_ui_demo_col_17(255u8);
t_559 = (&*(t_558.clone()))(255u8);
t_560 = (&*(t_559.clone()))(255u8);
t_561 = (&*(t_560.clone()))(255u8);
t_562 = Tstd_ui_WidgetVisuals { f0: t_549.clone(), f1: t_553.clone(), f2: f64::from_bits(4607182418800017408u64), f3: t_557.clone(), f4: 3u8, f5: f64::from_bits(4609434218613702656u64), f6: t_561.clone(), f7: f64::from_bits(4607182418800017408u64) };
t_563 = { let mut __t = t_545.clone(); let __v = t_562.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_564 = k_ui_demo_col_17(40u8);
t_565 = (&*(t_564.clone()))(84u8);
t_566 = (&*(t_565.clone()))(150u8);
t_567 = (&*(t_566.clone()))(255u8);
t_568 = k_ui_demo_col_17(40u8);
t_569 = (&*(t_568.clone()))(84u8);
t_570 = (&*(t_569.clone()))(150u8);
t_571 = (&*(t_570.clone()))(255u8);
t_572 = k_ui_demo_col_17(140u8);
t_573 = (&*(t_572.clone()))(180u8);
t_574 = (&*(t_573.clone()))(255u8);
t_575 = (&*(t_574.clone()))(255u8);
t_576 = k_ui_demo_col_17(255u8);
t_577 = (&*(t_576.clone()))(255u8);
t_578 = (&*(t_577.clone()))(255u8);
t_579 = (&*(t_578.clone()))(255u8);
t_580 = Tstd_ui_WidgetVisuals { f0: t_567.clone(), f1: t_571.clone(), f2: f64::from_bits(4607182418800017408u64), f3: t_575.clone(), f4: 3u8, f5: f64::from_bits(4611686018427387904u64), f6: t_579.clone(), f7: f64::from_bits(4607182418800017408u64) };
t_581 = { let mut __t = t_563.clone(); let __v = t_580.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_582 = k_ui_demo_col_17(48u8);
t_583 = (&*(t_582.clone()))(56u8);
t_584 = (&*(t_583.clone()))(70u8);
t_585 = (&*(t_584.clone()))(255u8);
t_586 = k_ui_demo_col_17(48u8);
t_587 = (&*(t_586.clone()))(56u8);
t_588 = (&*(t_587.clone()))(70u8);
t_589 = (&*(t_588.clone()))(255u8);
t_590 = k_ui_demo_col_17(90u8);
t_591 = (&*(t_590.clone()))(110u8);
t_592 = (&*(t_591.clone()))(150u8);
t_593 = (&*(t_592.clone()))(255u8);
t_594 = k_ui_demo_col_17(220u8);
t_595 = (&*(t_594.clone()))(224u8);
t_596 = (&*(t_595.clone()))(230u8);
t_597 = (&*(t_596.clone()))(255u8);
t_598 = Tstd_ui_WidgetVisuals { f0: t_585.clone(), f1: t_589.clone(), f2: f64::from_bits(4607182418800017408u64), f3: t_593.clone(), f4: 3u8, f5: f64::from_bits(4607182418800017408u64), f6: t_597.clone(), f7: f64::from_bits(0u64) };
t_599 = { let mut __t = t_581.clone(); let __v = t_598.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_600 = Arc::new(Vec::<Tstd_ui_TextStyle>::new());
t_601 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_602 = Tstd_ui_TextStyle { f0: Arc::<str>::from("Small"), f1: f64::from_bits(4622382067542392832u64), f2: t_601.clone() };
t_603 = { let mut __t = t_600.clone(); let __v = t_602.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_604 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_605 = Tstd_ui_TextStyle { f0: Arc::<str>::from("Body"), f1: f64::from_bits(4624633867356078080u64), f2: t_604.clone() };
t_606 = { let mut __t = t_603.clone(); let __v = t_605.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_607 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C1) };
t_608 = Tstd_ui_TextStyle { f0: Arc::<str>::from("Monospace"), f1: f64::from_bits(4624070917402656768u64), f2: t_607.clone() };
t_609 = { let mut __t = t_606.clone(); let __v = t_608.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_610 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_611 = Tstd_ui_TextStyle { f0: Arc::<str>::from("Button"), f1: f64::from_bits(4624633867356078080u64), f2: t_610.clone() };
t_612 = { let mut __t = t_609.clone(); let __v = t_611.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_613 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_614 = Tstd_ui_TextStyle { f0: Arc::<str>::from("Heading"), f1: f64::from_bits(4627448617123184640u64), f2: t_613.clone() };
t_615 = { let mut __t = t_612.clone(); let __v = t_614.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_616 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_617 = Tstd_ui_TextStyle { f0: Arc::<str>::from("Caption"), f1: f64::from_bits(4622945017495814144u64), f2: t_616.clone() };
t_618 = { let mut __t = t_615.clone(); let __v = t_617.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_619 = k_ui_demo_col_17(34u8);
t_620 = (&*(t_619.clone()))(38u8);
t_621 = (&*(t_620.clone()))(46u8);
t_622 = (&*(t_621.clone()))(255u8);
t_623 = k_ui_demo_col_17(18u8);
t_624 = (&*(t_623.clone()))(20u8);
t_625 = (&*(t_624.clone()))(26u8);
t_626 = (&*(t_625.clone()))(255u8);
t_627 = k_ui_demo_col_17(70u8);
t_628 = (&*(t_627.clone()))(78u8);
t_629 = (&*(t_628.clone()))(92u8);
t_630 = (&*(t_629.clone()))(255u8);
t_631 = Tstd_ui_Pressed { f0: t_622.clone(), f1: t_626.clone(), f2: t_630.clone(), f3: f64::from_bits(4607182418800017408u64), f4: (1u32 as i32) };
return Tstd_ui_Style { f0: 1u8, f1: t_464.clone(), f2: t_468.clone(), f3: f64::from_bits(4607182418800017408u64), f4: t_472.clone(), f5: t_476.clone(), f6: t_480.clone(), f7: t_484.clone(), f8: t_488.clone(), f9: t_492.clone(), f10: t_496.clone(), f11: t_500.clone(), f12: t_504.clone(), f13: f64::from_bits(4607182418800017408u64), f14: t_508.clone(), f15: t_599.clone(), f16: f64::from_bits(4620693217682128896u64), f17: f64::from_bits(4618441417868443648u64), f18: f64::from_bits(4621819117588971520u64), f19: f64::from_bits(4617315517961601024u64), f20: f64::from_bits(4618441417868443648u64), f21: f64::from_bits(4621819117588971520u64), f22: f64::from_bits(4630826316843712512u64), f23: f64::from_bits(4627448617123184640u64), f24: f64::from_bits(4624070917402656768u64), f25: f64::from_bits(4616189618054758400u64), f26: f64::from_bits(4621819117588971520u64), f27: t_618.clone(), f28: f64::from_bits(4591870180066957722u64), f29: t_631.clone() };
}


/// The application's state: the type of its `init` export.
pub type NmState = Tui_demo_State;
