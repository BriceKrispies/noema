#![forbid(unsafe_code)]
#![allow(non_snake_case, non_camel_case_types, non_upper_case_globals, unused_mut, unused_assignments, unused_variables, unused_parens, unused_braces, unreachable_code, unreachable_patterns, dead_code, unused_imports, clippy::all)]
use std::sync::Arc;
#[inline(always)]
pub fn __nm_ix(i: u64) -> usize { usize::try_from(i).unwrap_or(usize::MAX) }
#[cold]
#[inline(never)]
pub fn __nm_trap() -> ! { panic!("trap") }

#[inline]
pub fn __nm_cat(a: &str, b: &str) -> Arc<str> { let mut t = String::with_capacity(a.len() + b.len()); t.push_str(a); t.push_str(b); Arc::from(t) }
#[inline]
pub fn __nm_seq(a: &str, b: &str) -> u8 { (a == b) as u8 }
#[inline]
pub fn __nm_slt(a: &str, b: &str) -> u8 { (a < b) as u8 }
#[inline]
pub fn __nm_slen(a: &str) -> u64 { a.chars().count() as u64 }
#[inline]
pub fn __nm_sblen(a: &str) -> u64 { a.len() as u64 }
#[inline]
pub fn __nm_sbat(a: &str, i: u64) -> u8 { let k = __nm_ix(i); if k < a.len() { a.as_bytes()[k] } else { __nm_trap() } }
#[inline]
pub fn __nm_sbound(a: &str, i: u64) -> u8 { let k = __nm_ix(i); (k <= a.len() && a.is_char_boundary(k)) as u8 }
#[inline]
pub fn __nm_sslice(a: &str, o: u64, n: u64) -> Arc<str> { let o = __nm_ix(o); let n = __nm_ix(n); match o.checked_add(n) { Some(e) if e <= a.len() && a.is_char_boundary(o) && a.is_char_boundary(e) => Arc::from(&a[o..e]), _ => __nm_trap() } }
#[inline]
pub fn __nm_sofs(x: i128) -> Arc<str> { Arc::from(x.to_string()) }
#[inline]
pub fn __nm_sofu(x: u128) -> Arc<str> { Arc::from(x.to_string()) }
#[inline]
pub fn __nm_squote(a: &str) -> Arc<str> { let mut t = String::with_capacity(a.len() + 2); t.push('"'); for c in a.chars() { match c { '"' => t.push_str("\\\""), '\\' => t.push_str("\\\\"), '\n' => t.push_str("\\n"), '\r' => t.push_str("\\r"), '\t' => t.push_str("\\t"), c if (c as u32) < 0x20 => t.push_str(&format!("\\u{:04x}", c as u32)), c => t.push(c) } } t.push('"'); Arc::from(t) }
#[derive(Clone, Default, PartialEq, Eq)]
pub struct Lg { neg: bool, mag: Vec<u32> }
#[inline]
pub fn __nm_lnorm(mut b: Lg) -> Lg { while b.mag.last() == Some(&0) { b.mag.pop(); } if b.mag.is_empty() { b.neg = false; } b }
#[inline]
pub fn __nm_mcmp(a: &[u32], b: &[u32]) -> std::cmp::Ordering { if a.len() != b.len() { return a.len().cmp(&b.len()); } for i in (0..a.len()).rev() { if a[i] != b[i] { return a[i].cmp(&b[i]); } } std::cmp::Ordering::Equal }
#[inline]
pub fn __nm_madd(a: &[u32], b: &[u32]) -> Vec<u32> { let n = a.len().max(b.len()); let mut r = Vec::with_capacity(n + 1); let mut c = 0u64; for i in 0..n { let s = c + *a.get(i).unwrap_or(&0) as u64 + *b.get(i).unwrap_or(&0) as u64; r.push(s as u32); c = s >> 32; } if c > 0 { r.push(c as u32); } r }
#[inline]
pub fn __nm_msub(a: &[u32], b: &[u32]) -> Vec<u32> { let mut r = Vec::with_capacity(a.len()); let mut br = 0i64; for i in 0..a.len() { let mut d = a[i] as i64 - br - *b.get(i).unwrap_or(&0) as i64; if d < 0 { d += 1i64 << 32; br = 1; } else { br = 0; } r.push(d as u32); } while r.last() == Some(&0) { r.pop(); } r }
#[inline]
pub fn __nm_mmul(a: &[u32], b: &[u32]) -> Vec<u32> { if a.is_empty() || b.is_empty() { return Vec::new(); } let mut r = vec![0u32; a.len() + b.len()]; for i in 0..a.len() { let mut c = 0u64; for j in 0..b.len() { let t = r[i + j] as u64 + a[i] as u64 * b[j] as u64 + c; r[i + j] = t as u32; c = t >> 32; } r[i + b.len()] = c as u32; } while r.last() == Some(&0) { r.pop(); } r }
#[inline]
pub fn __nm_mdivmod(a: &[u32], d: &[u32]) -> (Vec<u32>, Vec<u32>) { let mut q = vec![0u32; a.len()]; let mut r: Vec<u32> = Vec::new(); for i in (0..a.len() * 32).rev() { let mut c = (a[i / 32] >> (i % 32)) & 1; for w in r.iter_mut() { let nc = *w >> 31; *w = (*w << 1) | c; c = nc; } if c > 0 { r.push(c); } if __nm_mcmp(&r, d) != std::cmp::Ordering::Less { r = __nm_msub(&r, d); q[i / 32] |= 1u32 << (i % 32); } } while q.last() == Some(&0) { q.pop(); } (q, r) }
#[inline]
pub fn __nm_llit(s: &str) -> Lg { let (neg, d) = match s.strip_prefix('-') { Some(t) => (true, t), None => (false, s) }; let mut m: Vec<u32> = Vec::new(); for ch in d.bytes() { let mut c = (ch - b'0') as u64; for w in m.iter_mut() { let t = *w as u64 * 10 + c; *w = t as u32; c = t >> 32; } if c > 0 { m.push(c as u32); } } __nm_lnorm(Lg { neg, mag: m }) }
#[inline]
pub fn __nm_lofu(x: u128) -> Lg { __nm_lnorm(Lg { neg: false, mag: vec![x as u32, (x >> 32) as u32, (x >> 64) as u32, (x >> 96) as u32] }) }
#[inline]
pub fn __nm_lofs(x: i128) -> Lg { let mut b = __nm_lofu(x.unsigned_abs()); b.neg = x < 0 && !b.mag.is_empty(); b }
#[inline]
pub fn __nm_ltos(b: Lg) -> i128 { let mut m: u128 = 0; for (i, w) in b.mag.iter().take(4).enumerate() { m |= (*w as u128) << (32 * i); } if b.neg { (m as i128).wrapping_neg() } else { m as i128 } }
#[inline]
pub fn __nm_lneg(a: Lg) -> Lg { let n = !a.neg && !a.mag.is_empty(); Lg { neg: n, mag: a.mag } }
#[inline]
pub fn __nm_ladd(a: Lg, b: Lg) -> Lg { if a.neg == b.neg { return __nm_lnorm(Lg { neg: a.neg, mag: __nm_madd(&a.mag, &b.mag) }); } match __nm_mcmp(&a.mag, &b.mag) { std::cmp::Ordering::Equal => Lg::default(), std::cmp::Ordering::Greater => __nm_lnorm(Lg { neg: a.neg, mag: __nm_msub(&a.mag, &b.mag) }), std::cmp::Ordering::Less => __nm_lnorm(Lg { neg: b.neg, mag: __nm_msub(&b.mag, &a.mag) }) } }
#[inline]
pub fn __nm_lsub(a: Lg, b: Lg) -> Lg { __nm_ladd(a, __nm_lneg(b)) }
#[inline]
pub fn __nm_lmul(a: Lg, b: Lg) -> Lg { __nm_lnorm(Lg { neg: a.neg != b.neg, mag: __nm_mmul(&a.mag, &b.mag) }) }
#[inline]
pub fn __nm_ldm(a: &Lg, b: &Lg) -> (Lg, Lg) { let (qm, rm) = __nm_mdivmod(&a.mag, &b.mag); if !a.neg { return (__nm_lnorm(Lg { neg: b.neg, mag: qm }), __nm_lnorm(Lg { neg: false, mag: rm })); } if rm.is_empty() { return (__nm_lnorm(Lg { neg: !b.neg, mag: qm }), Lg::default()); } let q1 = __nm_madd(&qm, &[1]); (__nm_lnorm(Lg { neg: !b.neg, mag: q1 }), __nm_lnorm(Lg { neg: false, mag: __nm_msub(&b.mag, &rm) })) }
#[inline]
pub fn __nm_lediv(a: Lg, b: Lg) -> Lg { __nm_ldm(&a, &b).0 }
#[inline]
pub fn __nm_lemod(a: Lg, b: Lg) -> Lg { __nm_ldm(&a, &b).1 }
#[inline]
pub fn __nm_llt(a: Lg, b: Lg) -> u8 { (if a.neg != b.neg { a.neg } else { let o = __nm_mcmp(&a.mag, &b.mag); if a.neg { o == std::cmp::Ordering::Greater } else { o == std::cmp::Ordering::Less } }) as u8 }
#[inline]
pub fn __nm_leq(a: Lg, b: Lg) -> u8 { (a == b) as u8 }
#[inline]
pub fn __nm_lle(a: Lg, b: Lg) -> u8 { __nm_llt(a.clone(), b.clone()) | __nm_leq(a, b) }
#[inline]
pub fn __nm_ldec(a: Lg) -> Arc<str> { if a.mag.is_empty() { return Arc::from("0"); } let mut m = a.mag.clone(); let mut parts: Vec<u32> = Vec::new(); while !m.is_empty() { let mut rem = 0u64; for w in m.iter_mut().rev() { let t = (rem << 32) | *w as u64; *w = (t / 1_000_000_000) as u32; rem = t % 1_000_000_000; } while m.last() == Some(&0) { m.pop(); } parts.push(rem as u32); } let mut s = String::new(); if a.neg { s.push('-'); } s.push_str(&parts.last().unwrap().to_string()); for p in parts.iter().rev().skip(1) { s.push_str(&format!("{:09}", p)); } Arc::from(s) }
#[inline]
pub fn __nm_loff(x: f64) -> Lg { let bits = x.to_bits(); let e = ((bits >> 52) & 0x7ff) as i64; let f = bits & ((1u64 << 52) - 1); let (m, ex) = if e == 0 { (f, -1074i64) } else { (f | (1u64 << 52), e - 1075) }; let neg = (bits >> 63) != 0; if ex >= 0 { let mut mag = vec![m as u32, (m >> 32) as u32]; let mut sh = ex as usize; while sh >= 32 { mag.insert(0, 0); sh -= 32; } if sh > 0 { let mut c = 0u32; for w in mag.iter_mut() { let nc = *w >> (32 - sh); *w = (*w << sh) | c; c = nc; } if c > 0 { mag.push(c); } } __nm_lnorm(Lg { neg, mag }) } else { let sh = (-ex) as u32; let v = if sh >= 64 { 0 } else { m >> sh }; __nm_lnorm(Lg { neg, mag: vec![v as u32, (v >> 32) as u32] }) } }
#[inline]
pub fn __nm_ltof64(a: Lg) -> f64 { __nm_ldec(a).parse::<f64>().unwrap() }
#[inline]
pub fn __nm_ltof32(a: Lg) -> f32 { __nm_ldec(a).parse::<f32>().unwrap() }
#[derive(Clone, PartialEq, Eq)]
pub enum Big { S(i64), L(Lg) }
impl Default for Big { fn default() -> Big { Big::S(0) } }
#[inline]
pub fn __nm_lg(a: &Big) -> Lg { match a { Big::L(l) => l.clone(), Big::S(x) => { let m = x.unsigned_abs(); __nm_lnorm(Lg { neg: *x < 0, mag: vec![m as u32, (m >> 32) as u32] }) } } }
#[inline]
pub fn __nm_un(l: Lg) -> Big { let l = __nm_lnorm(l); if l.mag.len() <= 2 { let m = l.mag.first().copied().unwrap_or(0) as u64 | (l.mag.get(1).copied().unwrap_or(0) as u64) << 32; if !l.neg && m <= i64::MAX as u64 { return Big::S(m as i64); } if l.neg && m <= 1u64 << 63 { return Big::S((m as i64).wrapping_neg()); } } Big::L(l) }
#[inline]
pub fn __nm_blit(s: &str) -> Big { if s.len() <= 18 { if let Ok(v) = s.parse::<i64>() { return Big::S(v); } } __nm_un(__nm_llit(s)) }
#[inline]
pub fn __nm_bofu(x: u128) -> Big { if x <= i64::MAX as u128 { Big::S(x as i64) } else { __nm_un(__nm_lofu(x)) } }
#[inline]
pub fn __nm_bofs(x: i128) -> Big { if x >= i64::MIN as i128 && x <= i64::MAX as i128 { Big::S(x as i64) } else { __nm_un(__nm_lofs(x)) } }
#[inline]
pub fn __nm_btos(b: Big) -> i128 { match b { Big::S(x) => x as i128, Big::L(l) => __nm_ltos(l) } }
#[inline]
pub fn __nm_bneg(a: Big) -> Big { if let Big::S(x) = &a { if let Some(r) = x.checked_neg() { return Big::S(r); } } __nm_un(__nm_lneg(__nm_lg(&a))) }
#[inline]
pub fn __nm_badd(a: Big, b: Big) -> Big { if let (Big::S(x), Big::S(y)) = (&a, &b) { if let Some(r) = x.checked_add(*y) { return Big::S(r); } } __nm_un(__nm_ladd(__nm_lg(&a), __nm_lg(&b))) }
#[inline]
pub fn __nm_bsub(a: Big, b: Big) -> Big { if let (Big::S(x), Big::S(y)) = (&a, &b) { if let Some(r) = x.checked_sub(*y) { return Big::S(r); } } __nm_un(__nm_lsub(__nm_lg(&a), __nm_lg(&b))) }
#[inline]
pub fn __nm_bmul(a: Big, b: Big) -> Big { if let (Big::S(x), Big::S(y)) = (&a, &b) { if let Some(r) = x.checked_mul(*y) { return Big::S(r); } } __nm_un(__nm_lmul(__nm_lg(&a), __nm_lg(&b))) }
#[inline]
pub fn __nm_bediv(a: Big, b: Big) -> Big { if let (Big::S(x), Big::S(y)) = (&a, &b) { if *y != 0 { if let Some(r) = x.checked_div_euclid(*y) { return Big::S(r); } } } __nm_un(__nm_lediv(__nm_lg(&a), __nm_lg(&b))) }
#[inline]
pub fn __nm_bemod(a: Big, b: Big) -> Big { if let (Big::S(x), Big::S(y)) = (&a, &b) { if *y != 0 { if let Some(r) = x.checked_rem_euclid(*y) { return Big::S(r); } } } __nm_un(__nm_lemod(__nm_lg(&a), __nm_lg(&b))) }
#[inline]
pub fn __nm_blt(a: Big, b: Big) -> u8 { if let (Big::S(x), Big::S(y)) = (&a, &b) { return (x < y) as u8; } __nm_llt(__nm_lg(&a), __nm_lg(&b)) }
#[inline]
pub fn __nm_beq(a: Big, b: Big) -> u8 { (a == b) as u8 }
#[inline]
pub fn __nm_ble(a: Big, b: Big) -> u8 { if let (Big::S(x), Big::S(y)) = (&a, &b) { return (x <= y) as u8; } __nm_lle(__nm_lg(&a), __nm_lg(&b)) }
#[inline]
pub fn __nm_bdec(a: Big) -> Arc<str> { match a { Big::S(x) => Arc::from(x.to_string()), Big::L(l) => __nm_ldec(l) } }
#[inline]
pub fn __nm_boff(x: f64) -> Big { __nm_un(__nm_loff(x)) }
#[inline]
pub fn __nm_btof64(a: Big) -> f64 { match a { Big::S(x) => x as f64, Big::L(l) => __nm_ltof64(l) } }
#[inline]
pub fn __nm_btof32(a: Big) -> f32 { match a { Big::S(x) => x as f32, Big::L(l) => __nm_ltof32(l) } }
#[inline]
pub fn __nm_fail(m: &str) -> ! { use std::io::Write; let q = __nm_squote(m); let mut o = std::io::stdout(); let _ = write!(o, "\n{{\"outcome\":\"failed\",\"message\":{}}}\n", q); let _ = o.flush(); std::process::exit(10) }

