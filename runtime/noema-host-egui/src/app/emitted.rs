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
C11(u64),
}
#[derive(Clone)]
pub struct Tstd_app_Event { pub v: Arc<__nm_Tstd_app_Event> }

impl Tstd_app_Event {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_app_Event { v: Arc::new(__nm_Tstd_app_Event::C0(0u32)) } }
}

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

impl Tstd_app_Command {
#[inline(never)]
pub fn __nm_zero() -> Self { Tstd_app_Command { v: Arc::new(__nm_Tstd_app_Command::C0(Arc::<str>::from(""))) } }
}

#[derive(Clone)]
pub struct Tui_demo_Out {
pub f0: Tui_demo_State,
pub f1: Arc<Vec<Tstd_app_Command>>,
}

impl Tui_demo_Out {
#[inline(never)]
pub fn __nm_zero() -> Self { Tui_demo_Out { f0: Tui_demo_State { f0: Big::default(), f1: 0i64, f2: Arc::<str>::from(""), f3: Big::default(), f4: Big::default() }, f1: Arc::new(Vec::new()) } }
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

pub fn lam_19(mut cp_20: Tui_demo_State, mut cp_25: i32, mut a0: i32) -> Tstd_ui_Frame {
let mut t_21: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_23: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_24: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_26: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_27: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_29: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_30: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_31: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_32: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_33: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_34: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_35: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_36: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_37: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_38: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_40: Arc<Vec<Tstd_ui_Menu>> = Arc::new(Vec::new());
let mut t_41: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_42: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_43: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_44: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_45: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_46: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_47: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_48: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_49: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_50: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_51: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_52: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_53: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_54: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_55: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_56: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_57: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_58: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_59: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_60: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_62: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_64: Big = Big::default();
let mut t_65: Arc<str> = Arc::<str>::from("");
let mut t_66: Arc<str> = Arc::<str>::from("");
let mut t_67: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_68: Arc<str> = Arc::<str>::from("");
let mut t_69: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_70: Big = Big::default();
let mut t_71: Arc<str> = Arc::<str>::from("");
let mut t_72: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_73: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_74: Big = Big::default();
let mut t_75: Arc<str> = Arc::<str>::from("");
let mut t_76: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_77: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_78: Big = Big::default();
let mut t_79: Arc<str> = Arc::<str>::from("");
let mut t_80: Arc<str> = Arc::<str>::from("");
let mut t_81: Arc<str> = Arc::<str>::from("");
let mut t_82: Arc<str> = Arc::<str>::from("");
let mut t_83: Arc<str> = Arc::<str>::from("");
let mut t_84: Arc<str> = Arc::<str>::from("");
let mut t_85: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_86: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_87: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_88: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_89: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_90: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_91: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_92: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_93: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_94: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_95: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_96: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_97: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_98: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_100: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_101: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_102: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_103: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_104: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_105: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_106: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_107: Big = Big::default();
let mut t_108: Big = Big::default();
let mut t_109: u8 = 0u8;
let mut t_110: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_111: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_112: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_113: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_114: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_115: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_116: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_117: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_118: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_119: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_120: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_121: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_122: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_123: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_124: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_125: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_126: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_127: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_128: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_129: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_130: Arc<str> = Arc::<str>::from("");
let mut t_131: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_132: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_133: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_134: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_135: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_136: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_137: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_138: i64 = 0i64;
let mut t_139: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_140: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_141: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_142: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_143: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_144: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_145: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_146: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_148: Big = Big::default();
let mut t_149: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_150: u32 = 0u32;
let mut t_151: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_152: Big = Big::default();
let mut t_153: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_154: u32 = 0u32;
let mut t_155: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_156: Big = Big::default();
let mut t_157: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_158: u32 = 0u32;
let mut t_159: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_160: Big = Big::default();
let mut t_161: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_162: u32 = 0u32;
let mut t_163: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_164: Big = Big::default();
let mut t_165: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_166: u32 = 0u32;
let mut t_167: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_168: Big = Big::default();
let mut t_169: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_170: u32 = 0u32;
let mut t_171: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_172: Big = Big::default();
let mut t_173: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_174: u32 = 0u32;
let mut t_175: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_176: Big = Big::default();
let mut t_177: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_178: u32 = 0u32;
let mut t_179: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_180: Big = Big::default();
let mut t_181: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_182: u32 = 0u32;
let mut t_183: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_184: Big = Big::default();
let mut t_185: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_186: u32 = 0u32;
let mut t_187: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_188: Big = Big::default();
let mut t_189: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_190: u32 = 0u32;
let mut t_191: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_192: Big = Big::default();
let mut t_193: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_194: u32 = 0u32;
let mut t_195: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_196: Big = Big::default();
let mut t_197: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_198: u32 = 0u32;
let mut t_199: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_200: Big = Big::default();
let mut t_201: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_202: u32 = 0u32;
let mut t_203: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_204: Big = Big::default();
let mut t_205: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_206: u32 = 0u32;
let mut t_207: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_208: Big = Big::default();
let mut t_209: Arc<dyn Fn(u32) -> u32> = (Arc::new(|_p0: u32| -> u32 { __nm_trap() }) as Arc<dyn Fn(u32) -> u32>);
let mut t_210: u32 = 0u32;
let mut t_211: Arc<Vec<u32>> = Arc::new(Vec::new());
let mut t_212: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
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
let mut t_224: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_225: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_226: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_227: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_228: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_229: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_230: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_231: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_232: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_233: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_234: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_235: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_236: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_237: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_238: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_239: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_240: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_241: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_242: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_243: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_244: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_245: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_246: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_247: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_248: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_249: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_250: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_251: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_252: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_253: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_254: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_255: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_256: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_257: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_258: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_259: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_260: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_261: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_262: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_263: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_264: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_265: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_266: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_267: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_268: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_269: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_270: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_271: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_272: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_273: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_274: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_275: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_276: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_277: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_278: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_279: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_280: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_281: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_282: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_283: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_284: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_285: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_286: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_287: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_288: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_289: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_290: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_291: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_292: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_293: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_294: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_295: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_296: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_297: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_298: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_299: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_300: i32 = 0i32;
let mut t_301: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_302: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_303: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_304: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_305: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_306: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_307: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_308: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_309: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_310: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_311: i32 = 0i32;
let mut t_312: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_313: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_314: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_315: Arc<dyn Fn(Arc<str>) -> Arc<str>> = (Arc::new(|_p0: Arc<str>| -> Arc<str> { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>);
let mut t_316: Arc<str> = Arc::<str>::from("");
let mut t_317: Arc<str> = Arc::<str>::from("");
let mut t_318: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_319: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_320: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_321: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_322: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_323: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
let mut t_324: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_325: Tstd_ui_Align = Tstd_ui_Align::__nm_zero();
let mut t_326: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_327: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_328: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_329: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_330: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_331: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_333: Tstd_ui_Mask = Tstd_ui_Mask::__nm_zero();
let mut t_334: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_335: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_336: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_337: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_338: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_339: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_340: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_341: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_342: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_343: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_344: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_345: Tstd_ui_Mask = Tstd_ui_Mask::__nm_zero();
let mut t_346: Big = Big::default();
let mut t_347: Big = Big::default();
let mut t_348: u8 = 0u8;
let mut t_349: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut x_350: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_352: Arc<dyn Fn(i32) -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>>);
let mut t_353: Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node> = (Arc::new(|_p0: Arc<str>| -> Tstd_ui_Node { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>);
let mut t_354: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_355: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_356: Arc<dyn Fn(i32) -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>>);
let mut t_357: Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node> = (Arc::new(|_p0: Arc<str>| -> Tstd_ui_Node { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>);
let mut t_358: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut t_359: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_360: Arc<dyn Fn(i32) -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>>);
let mut t_361: Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node> = (Arc::new(|_p0: Arc<str>| -> Tstd_ui_Node { __nm_trap() }) as Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>);
let mut t_362: Tstd_ui_Node = Tstd_ui_Node::__nm_zero();
let mut x_363: Arc<Vec<Tstd_ui_Node>> = Arc::new(Vec::new());
let mut t_365: Tstd_ui_Style = Tstd_ui_Style::__nm_zero();
let mut t_366: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_367: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_368: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_369: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
t_21 = Arc::new(Vec::<Tstd_ui_Node>::new());
t_23 = k_ui_demo_rc_22((0u32 as i32));
t_24 = (&*(t_23.clone()))((0u32 as i32));
t_26 = (&*(t_24.clone()))(cp_25);
t_27 = (&*(t_26.clone()))((34u32 as i32));
t_29 = k_ui_demo_col_28(38u8);
t_30 = (&*(t_29.clone()))(43u8);
t_31 = (&*(t_30.clone()))(54u8);
t_32 = (&*(t_31.clone()))(255u8);
t_33 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(t_27.clone(), t_32.clone())) };
t_34 = { let mut __t = t_21.clone(); let __v = t_33.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_35 = k_ui_demo_rc_22((0u32 as i32));
t_36 = (&*(t_35.clone()))((0u32 as i32));
t_37 = (&*(t_36.clone()))(cp_25);
t_38 = (&*(t_37.clone()))((34u32 as i32));
t_40 = k_ui_demo_menu_39();
t_41 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C9(t_38.clone(), t_40.clone())) };
t_42 = { let mut __t = t_34.clone(); let __v = t_41.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_43 = k_ui_demo_rc_22((16u32 as i32));
t_44 = (&*(t_43.clone()))((44u32 as i32));
t_45 = (&*(t_44.clone()))((420u32 as i32));
t_46 = (&*(t_45.clone()))((36u32 as i32));
t_47 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_48 = k_ui_demo_col_28(240u8);
t_49 = (&*(t_48.clone()))(244u8);
t_50 = (&*(t_49.clone()))(250u8);
t_51 = (&*(t_50.clone()))(255u8);
t_52 = Tstd_ui_Text { f0: Arc::<str>::from("Noema UI demo"), f1: f64::from_bits(4627448617123184640u64), f2: t_47.clone(), f3: t_51.clone() };
t_53 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
t_54 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C1) };
t_55 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_46.clone(), t_52.clone(), t_53.clone(), t_54.clone())) };
t_56 = { let mut __t = t_42.clone(); let __v = t_55.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_57 = k_ui_demo_rc_22((16u32 as i32));
t_58 = (&*(t_57.clone()))((84u32 as i32));
t_59 = (&*(t_58.clone()))((640u32 as i32));
t_60 = (&*(t_59.clone()))((24u32 as i32));
t_62 = k_ui_demo_cat_61(Arc::<str>::from("Clicks "));
t_64 = cp_20.f0.clone();
t_65 = k_ui_demo_num__63(t_64.clone());
t_66 = (&*(t_62.clone()))(t_65.clone());
t_67 = k_ui_demo_cat_61(t_66.clone());
t_68 = (&*(t_67.clone()))(Arc::<str>::from(", menu picks "));
t_69 = k_ui_demo_cat_61(t_68.clone());
t_70 = cp_20.f3.clone();
t_71 = k_ui_demo_num__63(t_70.clone());
t_72 = k_ui_demo_cat_61(t_71.clone());
t_73 = k_ui_demo_cat_61(Arc::<str>::from(", window "));
t_74 = __nm_bofs(((cp_25) as i128));
t_75 = k_ui_demo_num__63(t_74.clone());
t_76 = k_ui_demo_cat_61(t_75.clone());
t_77 = k_ui_demo_cat_61(Arc::<str>::from(" x "));
t_78 = __nm_bofs(((a0) as i128));
t_79 = k_ui_demo_num__63(t_78.clone());
t_80 = (&*(t_77.clone()))(t_79.clone());
t_81 = (&*(t_76.clone()))(t_80.clone());
t_82 = (&*(t_73.clone()))(t_81.clone());
t_83 = (&*(t_72.clone()))(t_82.clone());
t_84 = (&*(t_69.clone()))(t_83.clone());
t_85 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C1) };
t_86 = k_ui_demo_col_28(170u8);
t_87 = (&*(t_86.clone()))(180u8);
t_88 = (&*(t_87.clone()))(196u8);
t_89 = (&*(t_88.clone()))(255u8);
t_90 = Tstd_ui_Text { f0: t_84.clone(), f1: f64::from_bits(4624070917402656768u64), f2: t_85.clone(), f3: t_89.clone() };
t_91 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
t_92 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C1) };
t_93 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_60.clone(), t_90.clone(), t_91.clone(), t_92.clone())) };
t_94 = { let mut __t = t_56.clone(); let __v = t_93.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_95 = k_ui_demo_rc_22((16u32 as i32));
t_96 = (&*(t_95.clone()))((120u32 as i32));
t_97 = (&*(t_96.clone()))((150u32 as i32));
t_98 = (&*(t_97.clone()))((34u32 as i32));
t_100 = k_ui_demo_labe_99(Arc::<str>::from("Count clicks"));
t_101 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_102 = k_ui_demo_col_28(240u8);
t_103 = (&*(t_102.clone()))(244u8);
t_104 = (&*(t_103.clone()))(250u8);
t_105 = (&*(t_104.clone()))(255u8);
t_106 = Tstd_ui_Text { f0: Arc::<str>::from("Click me"), f1: f64::from_bits(4624633867356078080u64), f2: t_101.clone(), f3: t_105.clone() };
t_107 = __nm_blit(&*(Arc::<str>::from("0")));
t_108 = cp_20.f0.clone();
t_109 = __nm_blt(t_107.clone(), t_108.clone());
t_110 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C4(1u32, t_98.clone(), t_100.clone(), t_106.clone(), 1u8, t_109)) };
t_111 = { let mut __t = t_94.clone(); let __v = t_110.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_112 = k_ui_demo_rc_22((176u32 as i32));
t_113 = (&*(t_112.clone()))((120u32 as i32));
t_114 = (&*(t_113.clone()))((150u32 as i32));
t_115 = (&*(t_114.clone()))((34u32 as i32));
t_116 = k_ui_demo_labe_99(Arc::<str>::from("Disabled button"));
t_117 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_118 = k_ui_demo_col_28(240u8);
t_119 = (&*(t_118.clone()))(244u8);
t_120 = (&*(t_119.clone()))(250u8);
t_121 = (&*(t_120.clone()))(255u8);
t_122 = Tstd_ui_Text { f0: Arc::<str>::from("Disabled"), f1: f64::from_bits(4624633867356078080u64), f2: t_117.clone(), f3: t_121.clone() };
t_123 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C4(2u32, t_115.clone(), t_116.clone(), t_122.clone(), 0u8, 0u8)) };
t_124 = { let mut __t = t_111.clone(); let __v = t_123.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_125 = k_ui_demo_rc_22((16u32 as i32));
t_126 = (&*(t_125.clone()))((170u32 as i32));
t_127 = (&*(t_126.clone()))((310u32 as i32));
t_128 = (&*(t_127.clone()))((30u32 as i32));
t_129 = k_ui_demo_labe_99(Arc::<str>::from("Name"));
t_130 = cp_20.f2.clone();
t_131 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C5(3u32, t_128.clone(), t_129.clone(), t_130.clone())) };
t_132 = { let mut __t = t_124.clone(); let __v = t_131.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_133 = k_ui_demo_rc_22((16u32 as i32));
t_134 = (&*(t_133.clone()))((210u32 as i32));
t_135 = (&*(t_134.clone()))((150u32 as i32));
t_136 = (&*(t_135.clone()))((30u32 as i32));
t_137 = k_ui_demo_labe_99(Arc::<str>::from("Amount"));
t_138 = cp_20.f1.clone();
t_139 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C6(4u32, t_136.clone(), t_137.clone(), t_138, (0u64 as i64), (100u64 as i64))) };
t_140 = { let mut __t = t_132.clone(); let __v = t_139.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_141 = k_ui_demo_rc_22((360u32 as i32));
t_142 = (&*(t_141.clone()))((120u32 as i32));
t_143 = (&*(t_142.clone()))((128u32 as i32));
t_144 = (&*(t_143.clone()))((128u32 as i32));
t_145 = k_ui_demo_labe_99(Arc::<str>::from("Pixels"));
t_146 = Arc::new(Vec::<u32>::new());
t_148 = cp_20.f4.clone();
t_149 = k_ui_demo_pixe_147(t_148.clone());
t_150 = (&*(t_149.clone()))(4280827080u32);
t_151 = { let mut __t = t_146.clone(); let __v = t_150; Arc::make_mut(&mut __t).push(__v); __t };
t_152 = cp_20.f4.clone();
t_153 = k_ui_demo_pixe_147(t_152.clone());
t_154 = (&*(t_153.clone()))(4280837290u32);
t_155 = { let mut __t = t_151.clone(); let __v = t_154; Arc::make_mut(&mut __t).push(__v); __t };
t_156 = cp_20.f4.clone();
t_157 = k_ui_demo_pixe_147(t_156.clone());
t_158 = (&*(t_157.clone()))(4280847500u32);
t_159 = { let mut __t = t_155.clone(); let __v = t_158; Arc::make_mut(&mut __t).push(__v); __t };
t_160 = cp_20.f4.clone();
t_161 = k_ui_demo_pixe_147(t_160.clone());
t_162 = (&*(t_161.clone()))(4280857710u32);
t_163 = { let mut __t = t_159.clone(); let __v = t_162; Arc::make_mut(&mut __t).push(__v); __t };
t_164 = cp_20.f4.clone();
t_165 = k_ui_demo_pixe_147(t_164.clone());
t_166 = (&*(t_165.clone()))(4284103880u32);
t_167 = { let mut __t = t_163.clone(); let __v = t_166; Arc::make_mut(&mut __t).push(__v); __t };
t_168 = cp_20.f4.clone();
t_169 = k_ui_demo_pixe_147(t_168.clone());
t_170 = (&*(t_169.clone()))(4284114090u32);
t_171 = { let mut __t = t_167.clone(); let __v = t_170; Arc::make_mut(&mut __t).push(__v); __t };
t_172 = cp_20.f4.clone();
t_173 = k_ui_demo_pixe_147(t_172.clone());
t_174 = (&*(t_173.clone()))(4284124300u32);
t_175 = { let mut __t = t_171.clone(); let __v = t_174; Arc::make_mut(&mut __t).push(__v); __t };
t_176 = cp_20.f4.clone();
t_177 = k_ui_demo_pixe_147(t_176.clone());
t_178 = (&*(t_177.clone()))(4284134510u32);
t_179 = { let mut __t = t_175.clone(); let __v = t_178; Arc::make_mut(&mut __t).push(__v); __t };
t_180 = cp_20.f4.clone();
t_181 = k_ui_demo_pixe_147(t_180.clone());
t_182 = (&*(t_181.clone()))(4287380680u32);
t_183 = { let mut __t = t_179.clone(); let __v = t_182; Arc::make_mut(&mut __t).push(__v); __t };
t_184 = cp_20.f4.clone();
t_185 = k_ui_demo_pixe_147(t_184.clone());
t_186 = (&*(t_185.clone()))(4287390890u32);
t_187 = { let mut __t = t_183.clone(); let __v = t_186; Arc::make_mut(&mut __t).push(__v); __t };
t_188 = cp_20.f4.clone();
t_189 = k_ui_demo_pixe_147(t_188.clone());
t_190 = (&*(t_189.clone()))(4287401100u32);
t_191 = { let mut __t = t_187.clone(); let __v = t_190; Arc::make_mut(&mut __t).push(__v); __t };
t_192 = cp_20.f4.clone();
t_193 = k_ui_demo_pixe_147(t_192.clone());
t_194 = (&*(t_193.clone()))(4287411310u32);
t_195 = { let mut __t = t_191.clone(); let __v = t_194; Arc::make_mut(&mut __t).push(__v); __t };
t_196 = cp_20.f4.clone();
t_197 = k_ui_demo_pixe_147(t_196.clone());
t_198 = (&*(t_197.clone()))(4290657480u32);
t_199 = { let mut __t = t_195.clone(); let __v = t_198; Arc::make_mut(&mut __t).push(__v); __t };
t_200 = cp_20.f4.clone();
t_201 = k_ui_demo_pixe_147(t_200.clone());
t_202 = (&*(t_201.clone()))(4290667690u32);
t_203 = { let mut __t = t_199.clone(); let __v = t_202; Arc::make_mut(&mut __t).push(__v); __t };
t_204 = cp_20.f4.clone();
t_205 = k_ui_demo_pixe_147(t_204.clone());
t_206 = (&*(t_205.clone()))(4290677900u32);
t_207 = { let mut __t = t_203.clone(); let __v = t_206; Arc::make_mut(&mut __t).push(__v); __t };
t_208 = cp_20.f4.clone();
t_209 = k_ui_demo_pixe_147(t_208.clone());
t_210 = (&*(t_209.clone()))(4290688110u32);
t_211 = { let mut __t = t_207.clone(); let __v = t_210; Arc::make_mut(&mut __t).push(__v); __t };
t_212 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C7(5u32, t_144.clone(), t_145.clone(), 4u32, 4u32, t_211.clone())) };
t_213 = { let mut __t = t_140.clone(); let __v = t_212.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_214 = k_ui_demo_rc_22((356u32 as i32));
t_215 = (&*(t_214.clone()))((116u32 as i32));
t_216 = (&*(t_215.clone()))((136u32 as i32));
t_217 = (&*(t_216.clone()))((136u32 as i32));
t_218 = k_ui_demo_col_28(110u8);
t_219 = (&*(t_218.clone()))(170u8);
t_220 = (&*(t_219.clone()))(255u8);
t_221 = (&*(t_220.clone()))(255u8);
t_222 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C1(t_217.clone(), f64::from_bits(4611686018427387904u64), t_221.clone())) };
t_223 = { let mut __t = t_213.clone(); let __v = t_222.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_224 = k_ui_demo_col_28(70u8);
t_225 = (&*(t_224.clone()))(78u8);
t_226 = (&*(t_225.clone()))(92u8);
t_227 = (&*(t_226.clone()))(255u8);
t_228 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C2((16u32 as i32), (270u32 as i32), (492u32 as i32), (270u32 as i32), f64::from_bits(4611686018427387904u64), t_227.clone())) };
t_229 = { let mut __t = t_223.clone(); let __v = t_228.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_230 = k_ui_demo_rc_22((16u32 as i32));
t_231 = (&*(t_230.clone()))((284u32 as i32));
t_232 = (&*(t_231.clone()))((200u32 as i32));
t_233 = (&*(t_232.clone()))((44u32 as i32));
t_234 = Arc::new(Vec::<Tstd_ui_Node>::new());
t_235 = k_ui_demo_rc_22((16u32 as i32));
t_236 = (&*(t_235.clone()))((284u32 as i32));
t_237 = (&*(t_236.clone()))((200u32 as i32));
t_238 = (&*(t_237.clone()))((44u32 as i32));
t_239 = k_ui_demo_col_28(48u8);
t_240 = (&*(t_239.clone()))(56u8);
t_241 = (&*(t_240.clone()))(70u8);
t_242 = (&*(t_241.clone()))(255u8);
t_243 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(t_238.clone(), t_242.clone())) };
t_244 = { let mut __t = t_234.clone(); let __v = t_243.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_245 = k_ui_demo_rc_22((24u32 as i32));
t_246 = (&*(t_245.clone()))((284u32 as i32));
t_247 = (&*(t_246.clone()))((600u32 as i32));
t_248 = (&*(t_247.clone()))((44u32 as i32));
t_249 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_250 = k_ui_demo_col_28(255u8);
t_251 = (&*(t_250.clone()))(220u8);
t_252 = (&*(t_251.clone()))(140u8);
t_253 = (&*(t_252.clone()))(255u8);
t_254 = Tstd_ui_Text { f0: Arc::<str>::from("This text is wider than its clip rectangle and is cut at the edge"), f1: f64::from_bits(4624633867356078080u64), f2: t_249.clone(), f3: t_253.clone() };
t_255 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
t_256 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C1) };
t_257 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_248.clone(), t_254.clone(), t_255.clone(), t_256.clone())) };
t_258 = { let mut __t = t_244.clone(); let __v = t_257.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_259 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C8(t_233.clone(), t_258.clone())) };
t_260 = { let mut __t = t_229.clone(); let __v = t_259.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_261 = k_ui_demo_rc_22((240u32 as i32));
t_262 = (&*(t_261.clone()))((284u32 as i32));
t_263 = (&*(t_262.clone()))((252u32 as i32));
t_264 = (&*(t_263.clone()))((44u32 as i32));
t_265 = k_ui_demo_col_28(140u8);
t_266 = (&*(t_265.clone()))(148u8);
t_267 = (&*(t_266.clone()))(162u8);
t_268 = (&*(t_267.clone()))(255u8);
t_269 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C1(t_264.clone(), f64::from_bits(4607182418800017408u64), t_268.clone())) };
t_270 = { let mut __t = t_260.clone(); let __v = t_269.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_271 = k_ui_demo_rc_22((240u32 as i32));
t_272 = (&*(t_271.clone()))((284u32 as i32));
t_273 = (&*(t_272.clone()))((252u32 as i32));
t_274 = (&*(t_273.clone()))((44u32 as i32));
t_275 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_276 = k_ui_demo_col_28(200u8);
t_277 = (&*(t_276.clone()))(255u8);
t_278 = (&*(t_277.clone()))(200u8);
t_279 = (&*(t_278.clone()))(255u8);
t_280 = Tstd_ui_Text { f0: Arc::<str>::from("Centered text"), f1: f64::from_bits(4624633867356078080u64), f2: t_275.clone(), f3: t_279.clone() };
t_281 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C1) };
t_282 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C1) };
t_283 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_274.clone(), t_280.clone(), t_281.clone(), t_282.clone())) };
t_284 = { let mut __t = t_270.clone(); let __v = t_283.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_285 = k_ui_demo_rc_22((16u32 as i32));
t_286 = (&*(t_285.clone()))((340u32 as i32));
t_287 = (&*(t_286.clone()))((476u32 as i32));
t_288 = (&*(t_287.clone()))((24u32 as i32));
t_289 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_290 = k_ui_demo_col_28(140u8);
t_291 = (&*(t_290.clone()))(148u8);
t_292 = (&*(t_291.clone()))(162u8);
t_293 = (&*(t_292.clone()))(255u8);
t_294 = Tstd_ui_Text { f0: Arc::<str>::from("Right aligned caption"), f1: f64::from_bits(4622945017495814144u64), f2: t_289.clone(), f3: t_293.clone() };
t_295 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C2) };
t_296 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
t_297 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_288.clone(), t_294.clone(), t_295.clone(), t_296.clone())) };
t_298 = { let mut __t = t_284.clone(); let __v = t_297.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_299 = k_ui_demo_rc_22((0u32 as i32));
t_300 = (a0).wrapping_sub((26u32 as i32));
t_301 = (&*(t_299.clone()))(t_300);
t_302 = (&*(t_301.clone()))(cp_25);
t_303 = (&*(t_302.clone()))((26u32 as i32));
t_304 = k_ui_demo_col_28(38u8);
t_305 = (&*(t_304.clone()))(43u8);
t_306 = (&*(t_305.clone()))(54u8);
t_307 = (&*(t_306.clone()))(255u8);
t_308 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C0(t_303.clone(), t_307.clone())) };
t_309 = { let mut __t = t_298.clone(); let __v = t_308.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_310 = k_ui_demo_rc_22((10u32 as i32));
t_311 = (a0).wrapping_sub((26u32 as i32));
t_312 = (&*(t_310.clone()))(t_311);
t_313 = (&*(t_312.clone()))(cp_25);
t_314 = (&*(t_313.clone()))((26u32 as i32));
t_315 = k_ui_demo_cat_61(Arc::<str>::from("Name: "));
t_316 = cp_20.f2.clone();
t_317 = (&*(t_315.clone()))(t_316.clone());
t_318 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_319 = k_ui_demo_col_28(170u8);
t_320 = (&*(t_319.clone()))(180u8);
t_321 = (&*(t_320.clone()))(196u8);
t_322 = (&*(t_321.clone()))(255u8);
t_323 = Tstd_ui_Text { f0: t_317.clone(), f1: f64::from_bits(4622945017495814144u64), f2: t_318.clone(), f3: t_322.clone() };
t_324 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C0) };
t_325 = Tstd_ui_Align { v: Arc::new(__nm_Tstd_ui_Align::C1) };
t_326 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C3(t_314.clone(), t_323.clone(), t_324.clone(), t_325.clone())) };
t_327 = { let mut __t = t_309.clone(); let __v = t_326.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_328 = k_ui_demo_rc_22((500u32 as i32));
t_329 = (&*(t_328.clone()))((120u32 as i32));
t_330 = (&*(t_329.clone()))((16u32 as i32));
t_331 = (&*(t_330.clone()))((16u32 as i32));
t_333 = k_ui_demo_mask_332();
t_334 = k_ui_demo_col_28(255u8);
t_335 = (&*(t_334.clone()))(200u8);
t_336 = (&*(t_335.clone()))(90u8);
t_337 = (&*(t_336.clone()))(255u8);
t_338 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C10(t_331.clone(), t_333.clone(), t_337.clone())) };
t_339 = { let mut __t = t_327.clone(); let __v = t_338.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_340 = k_ui_demo_rc_22((500u32 as i32));
t_341 = (&*(t_340.clone()))((150u32 as i32));
t_342 = (&*(t_341.clone()))((24u32 as i32));
t_343 = (&*(t_342.clone()))((24u32 as i32));
t_344 = k_ui_demo_labe_99(Arc::<str>::from("Icon button"));
t_345 = k_ui_demo_mask_332();
t_346 = __nm_blit(&*(Arc::<str>::from("1")));
t_347 = cp_20.f0.clone();
t_348 = __nm_blt(t_346.clone(), t_347.clone());
t_349 = Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C11(9u32, t_343.clone(), t_344.clone(), t_345.clone(), 1u8, t_348)) };
x_350 = { let mut __t = t_339.clone(); let __v = t_349.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_352 = k_ui_demo_btn_351(6u32);
t_353 = (&*(t_352.clone()))((16u32 as i32));
t_354 = (&*(t_353.clone()))(Arc::<str>::from("Open URL"));
t_355 = { let mut __t = x_350.clone(); let __v = t_354.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_356 = k_ui_demo_btn_351(7u32);
t_357 = (&*(t_356.clone()))((176u32 as i32));
t_358 = (&*(t_357.clone()))(Arc::<str>::from("Pick file"));
t_359 = { let mut __t = t_355.clone(); let __v = t_358.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_360 = k_ui_demo_btn_351(8u32);
t_361 = (&*(t_360.clone()))((336u32 as i32));
t_362 = (&*(t_361.clone()))(Arc::<str>::from("Write file"));
x_363 = { let mut __t = t_359.clone(); let __v = t_362.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_365 = k_ui_demo_styl_364();
t_366 = k_ui_demo_col_28(26u8);
t_367 = (&*(t_366.clone()))(29u8);
t_368 = (&*(t_367.clone()))(36u8);
t_369 = (&*(t_368.clone()))(255u8);
return Tstd_ui_Frame { f0: t_365.clone(), f1: t_369.clone(), f2: x_363.clone(), f3: Arc::<str>::from("Noema UI demo") };
}

pub fn lam_18(mut cp_370: Tui_demo_State, mut a0: i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Frame> {
return { let __c0 = cp_370.clone(); let __c1 = a0; (Arc::new(move |_a0: i32| -> Tstd_ui_Frame { lam_19(__c0.clone(), __c1.clone(), _a0) }) as Arc<dyn Fn(i32) -> Tstd_ui_Frame>) };
}

pub fn k_ui_demo_view_4(mut a0: Tui_demo_State) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Frame>> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Frame> { lam_18(__c0.clone(), _a0) }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Frame>>) };
}

pub fn lam_372(mut cp_373: Tui_demo_State, mut a0: Tstd_app_Event) -> Tui_demo_Out {
let mut v_374: u32 = 0u32;
let mut t_375: Big = Big::default();
let mut t_376: Big = Big::default();
let mut t_377: Big = Big::default();
let mut t_378: i64 = 0i64;
let mut t_379: Arc<str> = Arc::<str>::from("");
let mut t_380: Big = Big::default();
let mut t_381: Big = Big::default();
let mut x_382: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut t_383: u8 = 0u8;
let mut t_384: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut t_385: Tstd_app_Command = Tstd_app_Command::__nm_zero();
let mut t_386: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut t_387: u8 = 0u8;
let mut t_388: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut t_389: Tstd_app_Command = Tstd_app_Command::__nm_zero();
let mut t_390: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut t_391: u8 = 0u8;
let mut t_392: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut t_393: Arc<str> = Arc::<str>::from("");
let mut t_394: Tstd_app_Command = Tstd_app_Command::__nm_zero();
let mut t_395: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut r_397: Tui_demo_Out = Tui_demo_Out::__nm_zero();
let mut r_398: Tui_demo_Out = Tui_demo_Out::__nm_zero();
let mut r_399: Tui_demo_Out = Tui_demo_Out::__nm_zero();
let mut v_400: u32 = 0u32;
let mut v_401: i64 = 0i64;
let mut t_402: Big = Big::default();
let mut t_403: Arc<str> = Arc::<str>::from("");
let mut t_404: Big = Big::default();
let mut t_405: Big = Big::default();
let mut t_406: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut v_407: u32 = 0u32;
let mut v_408: Arc<str> = Arc::<str>::from("");
let mut t_409: Big = Big::default();
let mut t_410: i64 = 0i64;
let mut t_411: Big = Big::default();
let mut t_412: Big = Big::default();
let mut t_413: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut v_414: u32 = 0u32;
let mut t_415: Big = Big::default();
let mut t_416: i64 = 0i64;
let mut t_417: Arc<str> = Arc::<str>::from("");
let mut t_418: Big = Big::default();
let mut t_419: Big = Big::default();
let mut t_420: Big = Big::default();
let mut t_421: Big = Big::default();
let mut x_422: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut t_423: u8 = 0u8;
let mut t_424: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut t_425: Tstd_app_Command = Tstd_app_Command::__nm_zero();
let mut t_426: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut t_427: u8 = 0u8;
let mut t_428: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut t_429: Tstd_app_Command = Tstd_app_Command::__nm_zero();
let mut t_430: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut r_431: Tui_demo_Out = Tui_demo_Out::__nm_zero();
let mut r_432: Tui_demo_Out = Tui_demo_Out::__nm_zero();
let mut v_433: u32 = 0u32;
let mut v_434: u32 = 0u32;
let mut v_435: u32 = 0u32;
let mut v_436: u8 = 0u8;
let mut t_437: Big = Big::default();
let mut t_438: i64 = 0i64;
let mut t_439: Arc<str> = Arc::<str>::from("");
let mut t_440: Big = Big::default();
let mut t_441: Big = Big::default();
let mut t_442: Big = Big::default();
let mut t_443: Big = Big::default();
let mut t_444: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut t_445: Big = Big::default();
let mut t_446: i64 = 0i64;
let mut t_447: Arc<str> = Arc::<str>::from("");
let mut t_448: Big = Big::default();
let mut t_449: Big = Big::default();
let mut t_450: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut r_451: Tui_demo_Out = Tui_demo_Out::__nm_zero();
let mut t_452: Big = Big::default();
let mut t_453: i64 = 0i64;
let mut t_454: Arc<str> = Arc::<str>::from("");
let mut t_455: Big = Big::default();
let mut t_456: Big = Big::default();
let mut t_457: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut v_458: u64 = 0u64;
let mut t_459: Big = Big::default();
let mut t_460: i64 = 0i64;
let mut t_461: Arc<str> = Arc::<str>::from("");
let mut t_462: Big = Big::default();
let mut t_463: Big = Big::default();
let mut t_464: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut v_465: u64 = 0u64;
let mut v_466: Arc<str> = Arc::<str>::from("");
let mut t_467: Big = Big::default();
let mut t_468: i64 = 0i64;
let mut t_469: Arc<str> = Arc::<str>::from("");
let mut t_470: Big = Big::default();
let mut t_471: Big = Big::default();
let mut t_472: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut t_473: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut t_474: Arc<str> = Arc::<str>::from("");
let mut t_475: Tstd_app_Command = Tstd_app_Command::__nm_zero();
let mut t_476: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
let mut v_477: u64 = 0u64;
let mut t_478: Big = Big::default();
let mut t_479: i64 = 0i64;
let mut t_480: Arc<str> = Arc::<str>::from("");
let mut t_481: Big = Big::default();
let mut t_482: Big = Big::default();
let mut t_483: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut v_484: u64 = 0u64;
let mut t_485: Big = Big::default();
let mut t_486: i64 = 0i64;
let mut t_487: Arc<str> = Arc::<str>::from("");
let mut t_488: Big = Big::default();
let mut t_489: Big = Big::default();
let mut t_490: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut v_491: u64 = 0u64;
let mut v_492: Arc<str> = Arc::<str>::from("");
let mut t_493: Big = Big::default();
let mut t_494: i64 = 0i64;
let mut t_495: Arc<str> = Arc::<str>::from("");
let mut t_496: Big = Big::default();
let mut t_497: Big = Big::default();
let mut t_498: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut v_499: u64 = 0u64;
let mut t_500: Big = Big::default();
let mut t_501: i64 = 0i64;
let mut t_502: Arc<str> = Arc::<str>::from("");
let mut t_503: Big = Big::default();
let mut t_504: Big = Big::default();
let mut t_505: Tui_demo_State = Tui_demo_State::__nm_zero();
let mut r_506: Tui_demo_Out = Tui_demo_Out::__nm_zero();
{ let __nm_s = a0.clone();
match &*__nm_s.v {
__nm_Tstd_app_Event::C0(__f0) => {
v_374 = __f0.clone();
t_375 = cp_373.f0.clone();
t_376 = __nm_blit(&*(Arc::<str>::from("1")));
t_377 = __nm_badd(t_375.clone(), t_376.clone());
t_378 = cp_373.f1.clone();
t_379 = cp_373.f2.clone();
t_380 = cp_373.f3.clone();
t_381 = cp_373.f4.clone();
x_382 = Tui_demo_State { f0: t_377.clone(), f1: t_378, f2: t_379.clone(), f3: t_380.clone(), f4: t_381.clone() };
t_383 = (((v_374) == (6u32)) as u8);
if (t_383) != 0 {
t_384 = Arc::new(Vec::<Tstd_app_Command>::new());
t_385 = Tstd_app_Command { v: Arc::new(__nm_Tstd_app_Command::C8(Arc::<str>::from("https://example.org/noema"))) };
t_386 = { let mut __t = t_384.clone(); let __v = t_385.clone(); Arc::make_mut(&mut __t).push(__v); __t };
r_399 = Tui_demo_Out { f0: x_382.clone(), f1: t_386.clone() };
} else {
t_387 = (((v_374) == (7u32)) as u8);
if (t_387) != 0 {
t_388 = Arc::new(Vec::<Tstd_app_Command>::new());
t_389 = Tstd_app_Command { v: Arc::new(__nm_Tstd_app_Command::C9(1u64, Arc::<str>::from("*.txt"))) };
t_390 = { let mut __t = t_388.clone(); let __v = t_389.clone(); Arc::make_mut(&mut __t).push(__v); __t };
r_398 = Tui_demo_Out { f0: x_382.clone(), f1: t_390.clone() };
} else {
t_391 = (((v_374) == (8u32)) as u8);
if (t_391) != 0 {
t_392 = Arc::new(Vec::<Tstd_app_Command>::new());
t_393 = cp_373.f2.clone();
t_394 = Tstd_app_Command { v: Arc::new(__nm_Tstd_app_Command::C10(2u64, Arc::<str>::from("app-files/note.txt"), t_393.clone())) };
t_395 = { let mut __t = t_392.clone(); let __v = t_394.clone(); Arc::make_mut(&mut __t).push(__v); __t };
r_397 = Tui_demo_Out { f0: x_382.clone(), f1: t_395.clone() };
} else {
r_397 = k_ui_demo_out__396(x_382.clone());
}
r_398 = r_397.clone();
}
r_399 = r_398.clone();
}
r_506 = r_399.clone();
}
__nm_Tstd_app_Event::C1(__f0, __f1) => {
v_400 = __f0.clone();
v_401 = __f1.clone();
t_402 = cp_373.f0.clone();
t_403 = cp_373.f2.clone();
t_404 = cp_373.f3.clone();
t_405 = cp_373.f4.clone();
t_406 = Tui_demo_State { f0: t_402.clone(), f1: v_401, f2: t_403.clone(), f3: t_404.clone(), f4: t_405.clone() };
r_506 = k_ui_demo_out__396(t_406.clone());
}
__nm_Tstd_app_Event::C2(__f0, __f1) => {
v_407 = __f0.clone();
v_408 = __f1.clone();
t_409 = cp_373.f0.clone();
t_410 = cp_373.f1.clone();
t_411 = cp_373.f3.clone();
t_412 = cp_373.f4.clone();
t_413 = Tui_demo_State { f0: t_409.clone(), f1: t_410, f2: v_408.clone(), f3: t_411.clone(), f4: t_412.clone() };
r_506 = k_ui_demo_out__396(t_413.clone());
}
__nm_Tstd_app_Event::C3(__f0) => {
v_414 = __f0.clone();
t_415 = cp_373.f0.clone();
t_416 = cp_373.f1.clone();
t_417 = cp_373.f2.clone();
t_418 = cp_373.f3.clone();
t_419 = __nm_blit(&*(Arc::<str>::from("1")));
t_420 = __nm_badd(t_418.clone(), t_419.clone());
t_421 = cp_373.f4.clone();
x_422 = Tui_demo_State { f0: t_415.clone(), f1: t_416, f2: t_417.clone(), f3: t_420.clone(), f4: t_421.clone() };
t_423 = (((v_414) == (13u32)) as u8);
if (t_423) != 0 {
t_424 = Arc::new(Vec::<Tstd_app_Command>::new());
t_425 = Tstd_app_Command { v: Arc::new(__nm_Tstd_app_Command::C7) };
t_426 = { let mut __t = t_424.clone(); let __v = t_425.clone(); Arc::make_mut(&mut __t).push(__v); __t };
r_432 = Tui_demo_Out { f0: x_422.clone(), f1: t_426.clone() };
} else {
t_427 = (((v_414) == (10u32)) as u8);
if (t_427) != 0 {
t_428 = Arc::new(Vec::<Tstd_app_Command>::new());
t_429 = Tstd_app_Command { v: Arc::new(__nm_Tstd_app_Command::C2(Arc::<str>::from("menu: count"))) };
t_430 = { let mut __t = t_428.clone(); let __v = t_429.clone(); Arc::make_mut(&mut __t).push(__v); __t };
r_431 = Tui_demo_Out { f0: x_422.clone(), f1: t_430.clone() };
} else {
r_431 = k_ui_demo_out__396(x_422.clone());
}
r_432 = r_431.clone();
}
r_506 = r_432.clone();
}
__nm_Tstd_app_Event::C4(__f0, __f1, __f2, __f3) => {
v_433 = __f0.clone();
v_434 = __f1.clone();
v_435 = __f2.clone();
v_436 = __f3.clone();
if (v_436) != 0 {
t_437 = cp_373.f0.clone();
t_438 = cp_373.f1.clone();
t_439 = cp_373.f2.clone();
t_440 = cp_373.f3.clone();
t_441 = cp_373.f4.clone();
t_442 = __nm_blit(&*(Arc::<str>::from("1")));
t_443 = __nm_badd(t_441.clone(), t_442.clone());
t_444 = Tui_demo_State { f0: t_437.clone(), f1: t_438, f2: t_439.clone(), f3: t_440.clone(), f4: t_443.clone() };
r_451 = k_ui_demo_out__396(t_444.clone());
} else {
t_445 = cp_373.f0.clone();
t_446 = cp_373.f1.clone();
t_447 = cp_373.f2.clone();
t_448 = cp_373.f3.clone();
t_449 = cp_373.f4.clone();
t_450 = Tui_demo_State { f0: t_445.clone(), f1: t_446, f2: t_447.clone(), f3: t_448.clone(), f4: t_449.clone() };
r_451 = k_ui_demo_out__396(t_450.clone());
}
r_506 = r_451.clone();
}
__nm_Tstd_app_Event::C5 => {
t_452 = cp_373.f0.clone();
t_453 = cp_373.f1.clone();
t_454 = cp_373.f2.clone();
t_455 = cp_373.f3.clone();
t_456 = cp_373.f4.clone();
t_457 = Tui_demo_State { f0: t_452.clone(), f1: t_453, f2: t_454.clone(), f3: t_455.clone(), f4: t_456.clone() };
r_506 = k_ui_demo_out__396(t_457.clone());
}
__nm_Tstd_app_Event::C6(__f0) => {
v_458 = __f0.clone();
t_459 = cp_373.f0.clone();
t_460 = cp_373.f1.clone();
t_461 = cp_373.f2.clone();
t_462 = cp_373.f3.clone();
t_463 = cp_373.f4.clone();
t_464 = Tui_demo_State { f0: t_459.clone(), f1: t_460, f2: t_461.clone(), f3: t_462.clone(), f4: t_463.clone() };
r_506 = k_ui_demo_out__396(t_464.clone());
}
__nm_Tstd_app_Event::C7(__f0, __f1) => {
v_465 = __f0.clone();
v_466 = __f1.clone();
t_467 = cp_373.f0.clone();
t_468 = cp_373.f1.clone();
t_469 = cp_373.f2.clone();
t_470 = cp_373.f3.clone();
t_471 = cp_373.f4.clone();
t_472 = Tui_demo_State { f0: t_467.clone(), f1: t_468, f2: t_469.clone(), f3: t_470.clone(), f4: t_471.clone() };
t_473 = Arc::new(Vec::<Tstd_app_Command>::new());
t_474 = cp_373.f2.clone();
t_475 = Tstd_app_Command { v: Arc::new(__nm_Tstd_app_Command::C10(3u64, v_466.clone(), t_474.clone())) };
t_476 = { let mut __t = t_473.clone(); let __v = t_475.clone(); Arc::make_mut(&mut __t).push(__v); __t };
r_506 = Tui_demo_Out { f0: t_472.clone(), f1: t_476.clone() };
}
__nm_Tstd_app_Event::C8(__f0) => {
v_477 = __f0.clone();
t_478 = cp_373.f0.clone();
t_479 = cp_373.f1.clone();
t_480 = cp_373.f2.clone();
t_481 = cp_373.f3.clone();
t_482 = cp_373.f4.clone();
t_483 = Tui_demo_State { f0: t_478.clone(), f1: t_479, f2: t_480.clone(), f3: t_481.clone(), f4: t_482.clone() };
r_506 = k_ui_demo_out__396(t_483.clone());
}
__nm_Tstd_app_Event::C9(__f0) => {
v_484 = __f0.clone();
t_485 = cp_373.f0.clone();
t_486 = cp_373.f1.clone();
t_487 = cp_373.f2.clone();
t_488 = cp_373.f3.clone();
t_489 = cp_373.f4.clone();
t_490 = Tui_demo_State { f0: t_485.clone(), f1: t_486, f2: t_487.clone(), f3: t_488.clone(), f4: t_489.clone() };
r_506 = k_ui_demo_out__396(t_490.clone());
}
__nm_Tstd_app_Event::C10(__f0, __f1) => {
v_491 = __f0.clone();
v_492 = __f1.clone();
t_493 = cp_373.f0.clone();
t_494 = cp_373.f1.clone();
t_495 = cp_373.f2.clone();
t_496 = cp_373.f3.clone();
t_497 = cp_373.f4.clone();
t_498 = Tui_demo_State { f0: t_493.clone(), f1: t_494, f2: t_495.clone(), f3: t_496.clone(), f4: t_497.clone() };
r_506 = k_ui_demo_out__396(t_498.clone());
}
__nm_Tstd_app_Event::C11(__f0) => {
v_499 = __f0.clone();
t_500 = cp_373.f0.clone();
t_501 = cp_373.f1.clone();
t_502 = cp_373.f2.clone();
t_503 = cp_373.f3.clone();
t_504 = cp_373.f4.clone();
t_505 = Tui_demo_State { f0: t_500.clone(), f1: t_501, f2: t_502.clone(), f3: t_503.clone(), f4: t_504.clone() };
r_506 = k_ui_demo_out__396(t_505.clone());
}
_ => {
__nm_trap();
}
}
}
return r_506.clone();
}

pub fn lam_371(mut cp_507: Tui_demo_State, mut a0: u64) -> Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out> {
return { let __c0 = cp_507.clone(); (Arc::new(move |_a0: Tstd_app_Event| -> Tui_demo_Out { lam_372(__c0.clone(), _a0) }) as Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out>) };
}

pub fn k_ui_demo_step_12(mut a0: Tui_demo_State) -> Arc<dyn Fn(u64) -> Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out>> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: u64| -> Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out> { lam_371(__c0.clone(), _a0) }) as Arc<dyn Fn(u64) -> Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out>>) };
}

pub fn lam_510(mut cp_511: i32, mut cp_512: i32, mut cp_513: i32, mut a0: i32) -> Tstd_ui_Rect {
return Tstd_ui_Rect { f0: cp_511, f1: cp_512, f2: cp_513, f3: a0 };
}

pub fn lam_509(mut cp_514: i32, mut cp_515: i32, mut a0: i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> {
return { let __c0 = cp_514; let __c1 = cp_515; let __c2 = a0; (Arc::new(move |_a0: i32| -> Tstd_ui_Rect { lam_510(__c0.clone(), __c1.clone(), __c2.clone(), _a0) }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>) };
}

pub fn lam_508(mut cp_516: i32, mut a0: i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> {
return { let __c0 = cp_516; let __c1 = a0; (Arc::new(move |_a0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { lam_509(__c0.clone(), __c1.clone(), _a0) }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>) };
}

pub fn k_ui_demo_rc_22(mut a0: i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> {
return { let __c0 = a0; (Arc::new(move |_a0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { lam_508(__c0.clone(), _a0) }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>) };
}

pub fn lam_519(mut cp_520: u8, mut cp_521: u8, mut cp_522: u8, mut a0: u8) -> Tstd_ui_Color {
return Tstd_ui_Color { f0: cp_520, f1: cp_521, f2: cp_522, f3: a0 };
}

pub fn lam_518(mut cp_523: u8, mut cp_524: u8, mut a0: u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color> {
return { let __c0 = cp_523; let __c1 = cp_524; let __c2 = a0; (Arc::new(move |_a0: u8| -> Tstd_ui_Color { lam_519(__c0.clone(), __c1.clone(), __c2.clone(), _a0) }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>) };
}

pub fn lam_517(mut cp_525: u8, mut a0: u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> {
return { let __c0 = cp_525; let __c1 = a0; (Arc::new(move |_a0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { lam_518(__c0.clone(), __c1.clone(), _a0) }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>) };
}

pub fn k_ui_demo_col_28(mut a0: u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> {
return { let __c0 = a0; (Arc::new(move |_a0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { lam_517(__c0.clone(), _a0) }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>) };
}

pub fn k_ui_demo_menu_39() -> Arc<Vec<Tstd_ui_Menu>> {
let mut t_526: Arc<Vec<Tstd_ui_Menu>> = Arc::new(Vec::new());
let mut t_527: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_528: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_529: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_530: Tstd_ui_MenuItem = Tstd_ui_MenuItem::__nm_zero();
let mut t_531: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_532: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_533: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_534: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_535: Tstd_ui_MenuItem = Tstd_ui_MenuItem::__nm_zero();
let mut t_536: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_537: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_538: Tstd_ui_MenuItem = Tstd_ui_MenuItem::__nm_zero();
let mut t_539: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_540: Tstd_ui_MenuItem = Tstd_ui_MenuItem::__nm_zero();
let mut t_541: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_542: Tstd_ui_MenuItem = Tstd_ui_MenuItem::__nm_zero();
let mut t_543: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_544: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_545: Tstd_ui_MenuItem = Tstd_ui_MenuItem::__nm_zero();
let mut t_546: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_547: Tstd_ui_Menu = Tstd_ui_Menu::__nm_zero();
let mut t_548: Arc<Vec<Tstd_ui_Menu>> = Arc::new(Vec::new());
let mut t_549: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_550: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_551: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_552: Tstd_ui_MenuItem = Tstd_ui_MenuItem::__nm_zero();
let mut t_553: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_554: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_555: Tstd_ui_MenuItem = Tstd_ui_MenuItem::__nm_zero();
let mut t_556: Arc<Vec<Tstd_ui_MenuItem>> = Arc::new(Vec::new());
let mut t_557: Tstd_ui_Menu = Tstd_ui_Menu::__nm_zero();
t_526 = Arc::new(Vec::<Tstd_ui_Menu>::new());
t_527 = k_ui_demo_labe_99(Arc::<str>::from("File"));
t_528 = Arc::new(Vec::<Tstd_ui_MenuItem>::new());
t_529 = k_ui_demo_labe_99(Arc::<str>::from("Count"));
t_530 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(10u32, t_529.clone(), Arc::<str>::from("Ctrl+K"), 1u8, 0u8)) };
t_531 = { let mut __t = t_528.clone(); let __v = t_530.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_532 = k_ui_demo_labe_99(Arc::<str>::from("Recent"));
t_533 = Arc::new(Vec::<Tstd_ui_MenuItem>::new());
t_534 = k_ui_demo_labe_99(Arc::<str>::from("First"));
t_535 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(11u32, t_534.clone(), Arc::<str>::from(""), 1u8, 1u8)) };
t_536 = { let mut __t = t_533.clone(); let __v = t_535.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_537 = k_ui_demo_labe_99(Arc::<str>::from("Second (disabled)"));
t_538 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(12u32, t_537.clone(), Arc::<str>::from(""), 0u8, 0u8)) };
t_539 = { let mut __t = t_536.clone(); let __v = t_538.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_540 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C2(t_532.clone(), t_539.clone())) };
t_541 = { let mut __t = t_531.clone(); let __v = t_540.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_542 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C1) };
t_543 = { let mut __t = t_541.clone(); let __v = t_542.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_544 = k_ui_demo_labe_99(Arc::<str>::from("Quit"));
t_545 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(13u32, t_544.clone(), Arc::<str>::from("Ctrl+Q"), 1u8, 0u8)) };
t_546 = { let mut __t = t_543.clone(); let __v = t_545.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_547 = Tstd_ui_Menu { f0: t_527.clone(), f1: t_546.clone() };
t_548 = { let mut __t = t_526.clone(); let __v = t_547.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_549 = k_ui_demo_labe_99(Arc::<str>::from("View"));
t_550 = Arc::new(Vec::<Tstd_ui_MenuItem>::new());
t_551 = k_ui_demo_labe_99(Arc::<str>::from("Zoom in"));
t_552 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(20u32, t_551.clone(), Arc::<str>::from("Ctrl++"), 1u8, 0u8)) };
t_553 = { let mut __t = t_550.clone(); let __v = t_552.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_554 = k_ui_demo_labe_99(Arc::<str>::from("Zoom out"));
t_555 = Tstd_ui_MenuItem { v: Arc::new(__nm_Tstd_ui_MenuItem::C0(21u32, t_554.clone(), Arc::<str>::from("Ctrl+-"), 1u8, 0u8)) };
t_556 = { let mut __t = t_553.clone(); let __v = t_555.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_557 = Tstd_ui_Menu { f0: t_549.clone(), f1: t_556.clone() };
return { let mut __t = t_548.clone(); let __v = t_557.clone(); Arc::make_mut(&mut __t).push(__v); __t };
}

pub fn lam_558(mut cp_559: Arc<str>, mut a0: Arc<str>) -> Arc<str> {
return __nm_cat(&*(cp_559.clone()), &*(a0.clone()));
}

pub fn k_ui_demo_cat_61(mut a0: Arc<str>) -> Arc<dyn Fn(Arc<str>) -> Arc<str>> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: Arc<str>| -> Arc<str> { lam_558(__c0.clone(), _a0) }) as Arc<dyn Fn(Arc<str>) -> Arc<str>>) };
}

pub fn k_ui_demo_num__63(mut a0: Big) -> Arc<str> {
return __nm_bdec(a0.clone());
}

pub fn k_ui_demo_labe_99(mut a0: Arc<str>) -> Tstd_ui_Label {
let mut t_560: Big = Big::default();
let mut t_561: Big = Big::default();
let mut t_562: u8 = 0u8;
let mut t_563: Big = Big::default();
let mut t_564: Big = Big::default();
let mut t_565: Big = Big::default();
let mut t_566: Big = Big::default();
let mut t_567: Big = Big::default();
let mut t_568: u64 = 0u64;
let mut t_569: Arc<str> = Arc::<str>::from("");
t_560 = __nm_blit(&*(Arc::<str>::from("0")));
t_561 = __nm_bofu(((__nm_sblen(&*(a0.clone()))) as u128));
if (((__nm_blt(t_560.clone(), __nm_blit(&*(Arc::<str>::from("0"))))) | (__nm_ble(t_561.clone(), t_560.clone())))) != 0 {
__nm_fail(&*(Arc::<str>::from("str.byteAt: index out of range")));
} else {
}
t_562 = __nm_sbat(&*(a0.clone()), ((__nm_btos(t_560.clone())) as u64));
t_563 = __nm_blit(&*(Arc::<str>::from("1")));
t_564 = __nm_bofu(((__nm_sblen(&*(a0.clone()))) as u128));
t_565 = __nm_blit(&*(Arc::<str>::from("1")));
t_566 = __nm_bsub(t_564.clone(), t_565.clone());
t_567 = __nm_bofu(((__nm_sblen(&*(a0.clone()))) as u128));
if (((__nm_blt(t_563.clone(), __nm_blit(&*(Arc::<str>::from("0"))))) | (((__nm_blt(t_566.clone(), __nm_blit(&*(Arc::<str>::from("0"))))) | (((__nm_blt(t_567.clone(), t_563.clone())) | (__nm_blt(__nm_bsub(t_567.clone(), t_563.clone()), t_566.clone())))))))) != 0 {
__nm_fail(&*(Arc::<str>::from("str.slice: range out of bounds")));
} else {
}
t_568 = (((__nm_btos(t_563.clone())) as u64)).wrapping_add(((__nm_btos(t_566.clone())) as u64));
if ((((((__nm_sbound(&*(a0.clone()), ((__nm_btos(t_563.clone())) as u64))) == (0u8)) as u8)) | ((((__nm_sbound(&*(a0.clone()), t_568)) == (0u8)) as u8)))) != 0 {
__nm_fail(&*(Arc::<str>::from("str.slice: not on character boundaries")));
} else {
}
t_569 = __nm_sslice(&*(a0.clone()), ((__nm_btos(t_563.clone())) as u64), ((__nm_btos(t_566.clone())) as u64));
return Tstd_ui_Label { f0: t_562, f1: t_569.clone() };
}

pub fn lam_570(mut cp_571: Big, mut a0: u32) -> u32 {
let mut t_572: Big = Big::default();
let mut t_573: Big = Big::default();
let mut t_574: u32 = 0u32;
let mut t_575: u32 = 0u32;
t_572 = __nm_blit(&*(Arc::<str>::from("8")));
if (__nm_beq(t_572.clone(), __nm_blit(&*(Arc::<str>::from("0"))))) != 0 {
__nm_fail(&*(Arc::<str>::from("division by zero")));
} else {
}
t_573 = __nm_bemod(cp_571.clone(), t_572.clone());
if (((__nm_blt(t_573.clone(), __nm_blit(&*(Arc::<str>::from("0"))))) | (__nm_blt(__nm_blit(&*(Arc::<str>::from("4294967295"))), t_573.clone())))) != 0 {
__nm_fail(&*(Arc::<str>::from("u32 out of range")));
} else {
}
t_574 = ((__nm_btos(t_573.clone())) as u32);
t_575 = (t_574).wrapping_mul(32u32);
return (a0).wrapping_add(t_575);
}

pub fn k_ui_demo_pixe_147(mut a0: Big) -> Arc<dyn Fn(u32) -> u32> {
return { let __c0 = a0.clone(); (Arc::new(move |_a0: u32| -> u32 { lam_570(__c0.clone(), _a0) }) as Arc<dyn Fn(u32) -> u32>) };
}

pub fn k_ui_demo_mask_332() -> Tstd_ui_Mask {
let mut t_576: Arc<Vec<u8>> = Arc::new(Vec::new());
let mut t_577: Arc<Vec<u8>> = Arc::new(Vec::new());
let mut t_578: Arc<Vec<u8>> = Arc::new(Vec::new());
let mut t_579: Arc<Vec<u8>> = Arc::new(Vec::new());
let mut t_580: Arc<Vec<u8>> = Arc::new(Vec::new());
let mut t_581: Arc<Vec<u8>> = Arc::new(Vec::new());
let mut t_582: Arc<Vec<u8>> = Arc::new(Vec::new());
let mut t_583: Arc<Vec<u8>> = Arc::new(Vec::new());
let mut t_584: Arc<Vec<u8>> = Arc::new(Vec::new());
let mut t_585: Arc<Vec<u8>> = Arc::new(Vec::new());
let mut t_586: Arc<Vec<u8>> = Arc::new(Vec::new());
let mut t_587: Arc<Vec<u8>> = Arc::new(Vec::new());
let mut t_588: Arc<Vec<u8>> = Arc::new(Vec::new());
let mut t_589: Arc<Vec<u8>> = Arc::new(Vec::new());
let mut t_590: Arc<Vec<u8>> = Arc::new(Vec::new());
let mut t_591: Arc<Vec<u8>> = Arc::new(Vec::new());
let mut t_592: Arc<Vec<u8>> = Arc::new(Vec::new());
t_576 = Arc::new(Vec::<u8>::new());
t_577 = { let mut __t = t_576.clone(); let __v = 0u8; Arc::make_mut(&mut __t).push(__v); __t };
t_578 = { let mut __t = t_577.clone(); let __v = 1u8; Arc::make_mut(&mut __t).push(__v); __t };
t_579 = { let mut __t = t_578.clone(); let __v = 1u8; Arc::make_mut(&mut __t).push(__v); __t };
t_580 = { let mut __t = t_579.clone(); let __v = 0u8; Arc::make_mut(&mut __t).push(__v); __t };
t_581 = { let mut __t = t_580.clone(); let __v = 1u8; Arc::make_mut(&mut __t).push(__v); __t };
t_582 = { let mut __t = t_581.clone(); let __v = 1u8; Arc::make_mut(&mut __t).push(__v); __t };
t_583 = { let mut __t = t_582.clone(); let __v = 1u8; Arc::make_mut(&mut __t).push(__v); __t };
t_584 = { let mut __t = t_583.clone(); let __v = 1u8; Arc::make_mut(&mut __t).push(__v); __t };
t_585 = { let mut __t = t_584.clone(); let __v = 1u8; Arc::make_mut(&mut __t).push(__v); __t };
t_586 = { let mut __t = t_585.clone(); let __v = 1u8; Arc::make_mut(&mut __t).push(__v); __t };
t_587 = { let mut __t = t_586.clone(); let __v = 1u8; Arc::make_mut(&mut __t).push(__v); __t };
t_588 = { let mut __t = t_587.clone(); let __v = 1u8; Arc::make_mut(&mut __t).push(__v); __t };
t_589 = { let mut __t = t_588.clone(); let __v = 0u8; Arc::make_mut(&mut __t).push(__v); __t };
t_590 = { let mut __t = t_589.clone(); let __v = 1u8; Arc::make_mut(&mut __t).push(__v); __t };
t_591 = { let mut __t = t_590.clone(); let __v = 1u8; Arc::make_mut(&mut __t).push(__v); __t };
t_592 = { let mut __t = t_591.clone(); let __v = 0u8; Arc::make_mut(&mut __t).push(__v); __t };
return Tstd_ui_Mask { f0: 4u32, f1: 4u32, f2: t_592.clone() };
}

pub fn lam_594(mut cp_595: u32, mut cp_596: i32, mut a0: Arc<str>) -> Tstd_ui_Node {
let mut t_597: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>>);
let mut t_598: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Rect> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Rect>>);
let mut t_599: Arc<dyn Fn(i32) -> Tstd_ui_Rect> = (Arc::new(|_p0: i32| -> Tstd_ui_Rect { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Rect>);
let mut t_600: Tstd_ui_Rect = Tstd_ui_Rect::__nm_zero();
let mut t_601: Tstd_ui_Label = Tstd_ui_Label::__nm_zero();
let mut t_602: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_603: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_604: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_605: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_606: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_607: Tstd_ui_Text = Tstd_ui_Text::__nm_zero();
t_597 = k_ui_demo_rc_22(cp_596);
t_598 = (&*(t_597.clone()))((372u32 as i32));
t_599 = (&*(t_598.clone()))((150u32 as i32));
t_600 = (&*(t_599.clone()))((34u32 as i32));
t_601 = k_ui_demo_labe_99(a0.clone());
t_602 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_603 = k_ui_demo_col_28(240u8);
t_604 = (&*(t_603.clone()))(244u8);
t_605 = (&*(t_604.clone()))(250u8);
t_606 = (&*(t_605.clone()))(255u8);
t_607 = Tstd_ui_Text { f0: a0.clone(), f1: f64::from_bits(4624633867356078080u64), f2: t_602.clone(), f3: t_606.clone() };
return Tstd_ui_Node { v: Arc::new(__nm_Tstd_ui_Node::C4(cp_595, t_600.clone(), t_601.clone(), t_607.clone(), 1u8, 0u8)) };
}

pub fn lam_593(mut cp_608: u32, mut a0: i32) -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node> {
return { let __c0 = cp_608; let __c1 = a0; (Arc::new(move |_a0: Arc<str>| -> Tstd_ui_Node { lam_594(__c0.clone(), __c1.clone(), _a0) }) as Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>) };
}

pub fn k_ui_demo_btn_351(mut a0: u32) -> Arc<dyn Fn(i32) -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>> {
return { let __c0 = a0; (Arc::new(move |_a0: i32| -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node> { lam_593(__c0.clone(), _a0) }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(Arc<str>) -> Tstd_ui_Node>>) };
}

pub fn k_ui_demo_styl_364() -> Tstd_ui_Style {
let mut t_609: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_610: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_611: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_612: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_613: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_614: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_615: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_616: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_617: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_618: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_619: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_620: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_621: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_622: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_623: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_624: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_625: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_626: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_627: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_628: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_629: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_630: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_631: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_632: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_633: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_634: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_635: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_636: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_637: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_638: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_639: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_640: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_641: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_642: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_643: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_644: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_645: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_646: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_647: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_648: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_649: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_650: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_651: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_652: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_653: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_654: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_655: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_656: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_657: Arc<Vec<Tstd_ui_WidgetVisuals>> = Arc::new(Vec::new());
let mut t_658: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_659: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_660: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_661: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_662: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_663: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_664: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_665: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_666: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_667: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_668: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_669: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_670: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_671: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_672: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_673: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_674: Tstd_ui_WidgetVisuals = Tstd_ui_WidgetVisuals::__nm_zero();
let mut t_675: Arc<Vec<Tstd_ui_WidgetVisuals>> = Arc::new(Vec::new());
let mut t_676: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_677: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_678: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_679: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_680: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_681: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_682: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_683: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_684: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_685: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_686: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_687: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_688: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_689: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_690: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_691: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_692: Tstd_ui_WidgetVisuals = Tstd_ui_WidgetVisuals::__nm_zero();
let mut t_693: Arc<Vec<Tstd_ui_WidgetVisuals>> = Arc::new(Vec::new());
let mut t_694: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_695: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_696: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_697: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_698: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_699: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_700: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_701: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_702: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_703: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_704: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_705: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_706: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_707: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_708: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_709: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_710: Tstd_ui_WidgetVisuals = Tstd_ui_WidgetVisuals::__nm_zero();
let mut t_711: Arc<Vec<Tstd_ui_WidgetVisuals>> = Arc::new(Vec::new());
let mut t_712: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_713: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_714: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_715: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_716: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_717: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_718: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_719: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_720: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_721: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_722: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_723: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_724: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_725: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_726: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_727: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_728: Tstd_ui_WidgetVisuals = Tstd_ui_WidgetVisuals::__nm_zero();
let mut t_729: Arc<Vec<Tstd_ui_WidgetVisuals>> = Arc::new(Vec::new());
let mut t_730: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_731: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_732: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_733: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_734: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_735: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_736: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_737: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_738: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_739: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_740: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_741: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_742: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_743: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_744: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_745: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_746: Tstd_ui_WidgetVisuals = Tstd_ui_WidgetVisuals::__nm_zero();
let mut t_747: Arc<Vec<Tstd_ui_WidgetVisuals>> = Arc::new(Vec::new());
let mut t_748: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_749: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_750: Tstd_ui_TextStyle = Tstd_ui_TextStyle::__nm_zero();
let mut t_751: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_752: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_753: Tstd_ui_TextStyle = Tstd_ui_TextStyle::__nm_zero();
let mut t_754: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_755: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_756: Tstd_ui_TextStyle = Tstd_ui_TextStyle::__nm_zero();
let mut t_757: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_758: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_759: Tstd_ui_TextStyle = Tstd_ui_TextStyle::__nm_zero();
let mut t_760: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_761: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_762: Tstd_ui_TextStyle = Tstd_ui_TextStyle::__nm_zero();
let mut t_763: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_764: Tstd_ui_Font = Tstd_ui_Font::__nm_zero();
let mut t_765: Tstd_ui_TextStyle = Tstd_ui_TextStyle::__nm_zero();
let mut t_766: Arc<Vec<Tstd_ui_TextStyle>> = Arc::new(Vec::new());
let mut t_767: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_768: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_769: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_770: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_771: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_772: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_773: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_774: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_775: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>>);
let mut t_776: Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>> = (Arc::new(|_p0: u8| -> Arc<dyn Fn(u8) -> Tstd_ui_Color> { __nm_trap() }) as Arc<dyn Fn(u8) -> Arc<dyn Fn(u8) -> Tstd_ui_Color>>);
let mut t_777: Arc<dyn Fn(u8) -> Tstd_ui_Color> = (Arc::new(|_p0: u8| -> Tstd_ui_Color { __nm_trap() }) as Arc<dyn Fn(u8) -> Tstd_ui_Color>);
let mut t_778: Tstd_ui_Color = Tstd_ui_Color::__nm_zero();
let mut t_779: Tstd_ui_Pressed = Tstd_ui_Pressed::__nm_zero();
t_609 = k_ui_demo_col_28(26u8);
t_610 = (&*(t_609.clone()))(29u8);
t_611 = (&*(t_610.clone()))(36u8);
t_612 = (&*(t_611.clone()))(255u8);
t_613 = k_ui_demo_col_28(30u8);
t_614 = (&*(t_613.clone()))(34u8);
t_615 = (&*(t_614.clone()))(42u8);
t_616 = (&*(t_615.clone()))(255u8);
t_617 = k_ui_demo_col_28(70u8);
t_618 = (&*(t_617.clone()))(78u8);
t_619 = (&*(t_618.clone()))(92u8);
t_620 = (&*(t_619.clone()))(255u8);
t_621 = k_ui_demo_col_28(32u8);
t_622 = (&*(t_621.clone()))(36u8);
t_623 = (&*(t_622.clone()))(44u8);
t_624 = (&*(t_623.clone()))(255u8);
t_625 = k_ui_demo_col_28(18u8);
t_626 = (&*(t_625.clone()))(20u8);
t_627 = (&*(t_626.clone()))(26u8);
t_628 = (&*(t_627.clone()))(255u8);
t_629 = k_ui_demo_col_28(22u8);
t_630 = (&*(t_629.clone()))(25u8);
t_631 = (&*(t_630.clone()))(32u8);
t_632 = (&*(t_631.clone()))(255u8);
t_633 = k_ui_demo_col_28(255u8);
t_634 = (&*(t_633.clone()))(190u8);
t_635 = (&*(t_634.clone()))(80u8);
t_636 = (&*(t_635.clone()))(255u8);
t_637 = k_ui_demo_col_28(255u8);
t_638 = (&*(t_637.clone()))(100u8);
t_639 = (&*(t_638.clone()))(100u8);
t_640 = (&*(t_639.clone()))(255u8);
t_641 = k_ui_demo_col_28(110u8);
t_642 = (&*(t_641.clone()))(170u8);
t_643 = (&*(t_642.clone()))(255u8);
t_644 = (&*(t_643.clone()))(255u8);
t_645 = k_ui_demo_col_28(140u8);
t_646 = (&*(t_645.clone()))(148u8);
t_647 = (&*(t_646.clone()))(162u8);
t_648 = (&*(t_647.clone()))(255u8);
t_649 = k_ui_demo_col_28(50u8);
t_650 = (&*(t_649.clone()))(100u8);
t_651 = (&*(t_650.clone()))(180u8);
t_652 = (&*(t_651.clone()))(160u8);
t_653 = k_ui_demo_col_28(120u8);
t_654 = (&*(t_653.clone()))(170u8);
t_655 = (&*(t_654.clone()))(255u8);
t_656 = (&*(t_655.clone()))(255u8);
t_657 = Arc::new(Vec::<Tstd_ui_WidgetVisuals>::new());
t_658 = k_ui_demo_col_28(34u8);
t_659 = (&*(t_658.clone()))(38u8);
t_660 = (&*(t_659.clone()))(46u8);
t_661 = (&*(t_660.clone()))(255u8);
t_662 = k_ui_demo_col_28(34u8);
t_663 = (&*(t_662.clone()))(38u8);
t_664 = (&*(t_663.clone()))(46u8);
t_665 = (&*(t_664.clone()))(255u8);
t_666 = k_ui_demo_col_28(60u8);
t_667 = (&*(t_666.clone()))(66u8);
t_668 = (&*(t_667.clone()))(78u8);
t_669 = (&*(t_668.clone()))(255u8);
t_670 = k_ui_demo_col_28(190u8);
t_671 = (&*(t_670.clone()))(196u8);
t_672 = (&*(t_671.clone()))(208u8);
t_673 = (&*(t_672.clone()))(255u8);
t_674 = Tstd_ui_WidgetVisuals { f0: t_661.clone(), f1: t_665.clone(), f2: f64::from_bits(4607182418800017408u64), f3: t_669.clone(), f4: 2u8, f5: f64::from_bits(4607182418800017408u64), f6: t_673.clone(), f7: f64::from_bits(0u64) };
t_675 = { let mut __t = t_657.clone(); let __v = t_674.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_676 = k_ui_demo_col_28(52u8);
t_677 = (&*(t_676.clone()))(58u8);
t_678 = (&*(t_677.clone()))(70u8);
t_679 = (&*(t_678.clone()))(255u8);
t_680 = k_ui_demo_col_28(48u8);
t_681 = (&*(t_680.clone()))(54u8);
t_682 = (&*(t_681.clone()))(66u8);
t_683 = (&*(t_682.clone()))(255u8);
t_684 = k_ui_demo_col_28(70u8);
t_685 = (&*(t_684.clone()))(78u8);
t_686 = (&*(t_685.clone()))(92u8);
t_687 = (&*(t_686.clone()))(255u8);
t_688 = k_ui_demo_col_28(220u8);
t_689 = (&*(t_688.clone()))(224u8);
t_690 = (&*(t_689.clone()))(230u8);
t_691 = (&*(t_690.clone()))(255u8);
t_692 = Tstd_ui_WidgetVisuals { f0: t_679.clone(), f1: t_683.clone(), f2: f64::from_bits(4607182418800017408u64), f3: t_687.clone(), f4: 3u8, f5: f64::from_bits(4607182418800017408u64), f6: t_691.clone(), f7: f64::from_bits(0u64) };
t_693 = { let mut __t = t_675.clone(); let __v = t_692.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_694 = k_ui_demo_col_28(66u8);
t_695 = (&*(t_694.clone()))(76u8);
t_696 = (&*(t_695.clone()))(96u8);
t_697 = (&*(t_696.clone()))(255u8);
t_698 = k_ui_demo_col_28(62u8);
t_699 = (&*(t_698.clone()))(72u8);
t_700 = (&*(t_699.clone()))(92u8);
t_701 = (&*(t_700.clone()))(255u8);
t_702 = k_ui_demo_col_28(110u8);
t_703 = (&*(t_702.clone()))(150u8);
t_704 = (&*(t_703.clone()))(220u8);
t_705 = (&*(t_704.clone()))(255u8);
t_706 = k_ui_demo_col_28(255u8);
t_707 = (&*(t_706.clone()))(255u8);
t_708 = (&*(t_707.clone()))(255u8);
t_709 = (&*(t_708.clone()))(255u8);
t_710 = Tstd_ui_WidgetVisuals { f0: t_697.clone(), f1: t_701.clone(), f2: f64::from_bits(4607182418800017408u64), f3: t_705.clone(), f4: 3u8, f5: f64::from_bits(4609434218613702656u64), f6: t_709.clone(), f7: f64::from_bits(4607182418800017408u64) };
t_711 = { let mut __t = t_693.clone(); let __v = t_710.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_712 = k_ui_demo_col_28(40u8);
t_713 = (&*(t_712.clone()))(84u8);
t_714 = (&*(t_713.clone()))(150u8);
t_715 = (&*(t_714.clone()))(255u8);
t_716 = k_ui_demo_col_28(40u8);
t_717 = (&*(t_716.clone()))(84u8);
t_718 = (&*(t_717.clone()))(150u8);
t_719 = (&*(t_718.clone()))(255u8);
t_720 = k_ui_demo_col_28(140u8);
t_721 = (&*(t_720.clone()))(180u8);
t_722 = (&*(t_721.clone()))(255u8);
t_723 = (&*(t_722.clone()))(255u8);
t_724 = k_ui_demo_col_28(255u8);
t_725 = (&*(t_724.clone()))(255u8);
t_726 = (&*(t_725.clone()))(255u8);
t_727 = (&*(t_726.clone()))(255u8);
t_728 = Tstd_ui_WidgetVisuals { f0: t_715.clone(), f1: t_719.clone(), f2: f64::from_bits(4607182418800017408u64), f3: t_723.clone(), f4: 3u8, f5: f64::from_bits(4611686018427387904u64), f6: t_727.clone(), f7: f64::from_bits(4607182418800017408u64) };
t_729 = { let mut __t = t_711.clone(); let __v = t_728.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_730 = k_ui_demo_col_28(48u8);
t_731 = (&*(t_730.clone()))(56u8);
t_732 = (&*(t_731.clone()))(70u8);
t_733 = (&*(t_732.clone()))(255u8);
t_734 = k_ui_demo_col_28(48u8);
t_735 = (&*(t_734.clone()))(56u8);
t_736 = (&*(t_735.clone()))(70u8);
t_737 = (&*(t_736.clone()))(255u8);
t_738 = k_ui_demo_col_28(90u8);
t_739 = (&*(t_738.clone()))(110u8);
t_740 = (&*(t_739.clone()))(150u8);
t_741 = (&*(t_740.clone()))(255u8);
t_742 = k_ui_demo_col_28(220u8);
t_743 = (&*(t_742.clone()))(224u8);
t_744 = (&*(t_743.clone()))(230u8);
t_745 = (&*(t_744.clone()))(255u8);
t_746 = Tstd_ui_WidgetVisuals { f0: t_733.clone(), f1: t_737.clone(), f2: f64::from_bits(4607182418800017408u64), f3: t_741.clone(), f4: 3u8, f5: f64::from_bits(4607182418800017408u64), f6: t_745.clone(), f7: f64::from_bits(0u64) };
t_747 = { let mut __t = t_729.clone(); let __v = t_746.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_748 = Arc::new(Vec::<Tstd_ui_TextStyle>::new());
t_749 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_750 = Tstd_ui_TextStyle { f0: Arc::<str>::from("Small"), f1: f64::from_bits(4622382067542392832u64), f2: t_749.clone() };
t_751 = { let mut __t = t_748.clone(); let __v = t_750.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_752 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_753 = Tstd_ui_TextStyle { f0: Arc::<str>::from("Body"), f1: f64::from_bits(4624633867356078080u64), f2: t_752.clone() };
t_754 = { let mut __t = t_751.clone(); let __v = t_753.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_755 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C1) };
t_756 = Tstd_ui_TextStyle { f0: Arc::<str>::from("Monospace"), f1: f64::from_bits(4624070917402656768u64), f2: t_755.clone() };
t_757 = { let mut __t = t_754.clone(); let __v = t_756.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_758 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_759 = Tstd_ui_TextStyle { f0: Arc::<str>::from("Button"), f1: f64::from_bits(4624633867356078080u64), f2: t_758.clone() };
t_760 = { let mut __t = t_757.clone(); let __v = t_759.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_761 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_762 = Tstd_ui_TextStyle { f0: Arc::<str>::from("Heading"), f1: f64::from_bits(4627448617123184640u64), f2: t_761.clone() };
t_763 = { let mut __t = t_760.clone(); let __v = t_762.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_764 = Tstd_ui_Font { v: Arc::new(__nm_Tstd_ui_Font::C0) };
t_765 = Tstd_ui_TextStyle { f0: Arc::<str>::from("Caption"), f1: f64::from_bits(4622945017495814144u64), f2: t_764.clone() };
t_766 = { let mut __t = t_763.clone(); let __v = t_765.clone(); Arc::make_mut(&mut __t).push(__v); __t };
t_767 = k_ui_demo_col_28(34u8);
t_768 = (&*(t_767.clone()))(38u8);
t_769 = (&*(t_768.clone()))(46u8);
t_770 = (&*(t_769.clone()))(255u8);
t_771 = k_ui_demo_col_28(18u8);
t_772 = (&*(t_771.clone()))(20u8);
t_773 = (&*(t_772.clone()))(26u8);
t_774 = (&*(t_773.clone()))(255u8);
t_775 = k_ui_demo_col_28(70u8);
t_776 = (&*(t_775.clone()))(78u8);
t_777 = (&*(t_776.clone()))(92u8);
t_778 = (&*(t_777.clone()))(255u8);
t_779 = Tstd_ui_Pressed { f0: t_770.clone(), f1: t_774.clone(), f2: t_778.clone(), f3: f64::from_bits(4607182418800017408u64), f4: (1u32 as i32) };
return Tstd_ui_Style { f0: 1u8, f1: t_612.clone(), f2: t_616.clone(), f3: f64::from_bits(4607182418800017408u64), f4: t_620.clone(), f5: t_624.clone(), f6: t_628.clone(), f7: t_632.clone(), f8: t_636.clone(), f9: t_640.clone(), f10: t_644.clone(), f11: t_648.clone(), f12: t_652.clone(), f13: f64::from_bits(4607182418800017408u64), f14: t_656.clone(), f15: t_747.clone(), f16: f64::from_bits(4620693217682128896u64), f17: f64::from_bits(4618441417868443648u64), f18: f64::from_bits(4621819117588971520u64), f19: f64::from_bits(4617315517961601024u64), f20: f64::from_bits(4618441417868443648u64), f21: f64::from_bits(4621819117588971520u64), f22: f64::from_bits(4630826316843712512u64), f23: f64::from_bits(4627448617123184640u64), f24: f64::from_bits(4624070917402656768u64), f25: f64::from_bits(4616189618054758400u64), f26: f64::from_bits(4621819117588971520u64), f27: t_766.clone(), f28: f64::from_bits(4591870180066957722u64), f29: t_779.clone() };
}

pub fn k_ui_demo_out__396(mut a0: Tui_demo_State) -> Tui_demo_Out {
let mut t_780: Arc<Vec<Tstd_app_Command>> = Arc::new(Vec::new());
t_780 = Arc::new(Vec::<Tstd_app_Command>::new());
return Tui_demo_Out { f0: a0.clone(), f1: t_780.clone() };
}


/// The application's state: the type of its `init` export.
pub type NmState = Tui_demo_State;
