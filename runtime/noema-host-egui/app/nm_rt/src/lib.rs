#![forbid(unsafe_code)]
#![allow(non_snake_case, non_camel_case_types, non_upper_case_globals, unused_mut, unused_assignments, unused_variables, unused_parens, unused_braces, unreachable_code, unreachable_patterns, dead_code, unused_imports, clippy::all)]
use std::sync::Arc;
#[inline(always)]
pub fn __nm_ix(i: u64) -> usize { usize::try_from(i).unwrap_or(usize::MAX) }
#[cold]
#[inline(never)]
pub fn __nm_trap() -> ! { panic!("trap") }

#[inline]
pub fn __nm_cat(a: &str, b: &str) -> Arc<str> { __nm_alloc(a.len() + b.len()); let mut t = String::with_capacity(a.len() + b.len()); t.push_str(a); t.push_str(b); Arc::from(t) }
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
pub struct Big { neg: bool, mag: Vec<u32> }
#[inline]
pub fn __nm_bnorm(mut b: Big) -> Big { while b.mag.last() == Some(&0) { b.mag.pop(); } if b.mag.is_empty() { b.neg = false; } b }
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
pub fn __nm_blit(s: &str) -> Big { let (neg, d) = match s.strip_prefix('-') { Some(t) => (true, t), None => (false, s) }; let mut m: Vec<u32> = Vec::new(); for ch in d.bytes() { let mut c = (ch - b'0') as u64; for w in m.iter_mut() { let t = *w as u64 * 10 + c; *w = t as u32; c = t >> 32; } if c > 0 { m.push(c as u32); } } __nm_bnorm(Big { neg, mag: m }) }
#[inline]
pub fn __nm_bofu(x: u128) -> Big { __nm_bnorm(Big { neg: false, mag: vec![x as u32, (x >> 32) as u32, (x >> 64) as u32, (x >> 96) as u32] }) }
#[inline]
pub fn __nm_bofs(x: i128) -> Big { let mut b = __nm_bofu(x.unsigned_abs()); b.neg = x < 0 && !b.mag.is_empty(); b }
#[inline]
pub fn __nm_btos(b: Big) -> i128 { let mut m: u128 = 0; for (i, w) in b.mag.iter().take(4).enumerate() { m |= (*w as u128) << (32 * i); } if b.neg { (m as i128).wrapping_neg() } else { m as i128 } }
#[inline]
pub fn __nm_bneg(a: Big) -> Big { let n = !a.neg && !a.mag.is_empty(); Big { neg: n, mag: a.mag } }
#[inline]
pub fn __nm_badd(a: Big, b: Big) -> Big { if a.neg == b.neg { return __nm_bnorm(Big { neg: a.neg, mag: __nm_madd(&a.mag, &b.mag) }); } match __nm_mcmp(&a.mag, &b.mag) { std::cmp::Ordering::Equal => Big::default(), std::cmp::Ordering::Greater => __nm_bnorm(Big { neg: a.neg, mag: __nm_msub(&a.mag, &b.mag) }), std::cmp::Ordering::Less => __nm_bnorm(Big { neg: b.neg, mag: __nm_msub(&b.mag, &a.mag) }) } }
#[inline]
pub fn __nm_bsub(a: Big, b: Big) -> Big { __nm_badd(a, __nm_bneg(b)) }
#[inline]
pub fn __nm_bmul(a: Big, b: Big) -> Big { __nm_bnorm(Big { neg: a.neg != b.neg, mag: __nm_mmul(&a.mag, &b.mag) }) }
#[inline]
pub fn __nm_bdm(a: &Big, b: &Big) -> (Big, Big) { let (qm, rm) = __nm_mdivmod(&a.mag, &b.mag); if !a.neg { return (__nm_bnorm(Big { neg: b.neg, mag: qm }), __nm_bnorm(Big { neg: false, mag: rm })); } if rm.is_empty() { return (__nm_bnorm(Big { neg: !b.neg, mag: qm }), Big::default()); } let q1 = __nm_madd(&qm, &[1]); (__nm_bnorm(Big { neg: !b.neg, mag: q1 }), __nm_bnorm(Big { neg: false, mag: __nm_msub(&b.mag, &rm) })) }
#[inline]
pub fn __nm_bediv(a: Big, b: Big) -> Big { __nm_bdm(&a, &b).0 }
#[inline]
pub fn __nm_bemod(a: Big, b: Big) -> Big { __nm_bdm(&a, &b).1 }
#[inline]
pub fn __nm_blt(a: Big, b: Big) -> u8 { (if a.neg != b.neg { a.neg } else { let o = __nm_mcmp(&a.mag, &b.mag); if a.neg { o == std::cmp::Ordering::Greater } else { o == std::cmp::Ordering::Less } }) as u8 }
#[inline]
pub fn __nm_beq(a: Big, b: Big) -> u8 { (a == b) as u8 }
#[inline]
pub fn __nm_ble(a: Big, b: Big) -> u8 { __nm_blt(a.clone(), b.clone()) | __nm_beq(a, b) }
#[inline]
pub fn __nm_bdec(a: Big) -> Arc<str> { if a.mag.is_empty() { return Arc::from("0"); } let mut m = a.mag.clone(); let mut parts: Vec<u32> = Vec::new(); while !m.is_empty() { let mut rem = 0u64; for w in m.iter_mut().rev() { let t = (rem << 32) | *w as u64; *w = (t / 1_000_000_000) as u32; rem = t % 1_000_000_000; } while m.last() == Some(&0) { m.pop(); } parts.push(rem as u32); } let mut s = String::new(); if a.neg { s.push('-'); } s.push_str(&parts.last().unwrap().to_string()); for p in parts.iter().rev().skip(1) { s.push_str(&format!("{:09}", p)); } Arc::from(s) }
#[inline]
pub fn __nm_boff(x: f64) -> Big { let bits = x.to_bits(); let e = ((bits >> 52) & 0x7ff) as i64; let f = bits & ((1u64 << 52) - 1); let (m, ex) = if e == 0 { (f, -1074i64) } else { (f | (1u64 << 52), e - 1075) }; let neg = (bits >> 63) != 0; if ex >= 0 { let mut mag = vec![m as u32, (m >> 32) as u32]; let mut sh = ex as usize; while sh >= 32 { mag.insert(0, 0); sh -= 32; } if sh > 0 { let mut c = 0u32; for w in mag.iter_mut() { let nc = *w >> (32 - sh); *w = (*w << sh) | c; c = nc; } if c > 0 { mag.push(c); } } __nm_bnorm(Big { neg, mag }) } else { let sh = (-ex) as u32; let v = if sh >= 64 { 0 } else { m >> sh }; __nm_bnorm(Big { neg, mag: vec![v as u32, (v >> 32) as u32] }) } }
#[inline]
pub fn __nm_btof64(a: Big) -> f64 { __nm_bdec(a).parse::<f64>().unwrap() }
#[inline]
pub fn __nm_btof32(a: Big) -> f32 { __nm_bdec(a).parse::<f32>().unwrap() }
#[inline]
pub fn __nm_fail(d: &'static str, m: &str) -> ! { std::panic::panic_any::<(&'static str, String)>((d, m.to_string())) }
thread_local! { static __NM_FUEL: std::cell::Cell<u64> = const { std::cell::Cell::new(u64::MAX) }; }
#[inline(always)]
pub fn __nm_tick(d: &'static str) { __NM_FUEL.with(|f| { let v = f.get(); if v == 0 { __nm_fail(d, "loop.fuel") } f.set(v - 1) }) }
thread_local! { static __NM_ALLOC: std::cell::Cell<u64> = const { std::cell::Cell::new(0) }; }
#[inline]
pub fn __nm_alloc(n: usize) { __nm_grow("?", n) }
thread_local! { static __NM_DEPTH: std::cell::RefCell<Vec<u32>> = const { std::cell::RefCell::new(Vec::new()) }; static __NM_BASE: std::cell::Cell<usize> = const { std::cell::Cell::new(0) }; }
#[inline]
pub fn __nm_guard_begin(fuel: u64) { let here = 0u8; __NM_FUEL.with(|f| f.set(fuel)); __NM_DEPTH.with(|d| d.borrow_mut().clear()); __NM_ALLOC.with(|a| a.set(0)); __NM_BASE.with(|b| b.set(std::ptr::addr_of!(here) as usize)) }
pub struct __nm_Depth(usize);
impl Drop for __nm_Depth { fn drop(&mut self) { __NM_DEPTH.with(|d| { if let Some(v) = d.borrow_mut().get_mut(self.0) { *v = v.saturating_sub(1) } }) } }
#[inline]
pub fn __nm_enter(d: &'static str, k: usize, n: u32) -> __nm_Depth { let here = 0u8; let a = std::ptr::addr_of!(here) as usize; let base = __NM_BASE.with(|b| b.get()); if base != 0 && base.abs_diff(a) > (32usize << 20) { __nm_fail(d, "recursion.stack") } let over = __NM_DEPTH.with(|t| { let mut t = t.borrow_mut(); if t.len() <= k { t.resize(k + 1, 0) } t[k] += 1; t[k] > n }); let g = __nm_Depth(k); if over { __nm_fail(d, "recursion.depth") } g }
#[inline]
pub fn __nm_guard_left() -> u64 { __NM_FUEL.with(|f| f.get()) }
#[inline]
pub fn __nm_stack(d: &'static str) { let here = 0u8; let a = std::ptr::addr_of!(here) as usize; let base = __NM_BASE.with(|b| b.get()); if base != 0 && base.abs_diff(a) > (32usize << 20) { __nm_fail(d, "call.stack") } }
#[inline]
pub fn __nm_grow(d: &'static str, n: usize) { if n > (1usize << 30) { __nm_fail(d, "alloc.size") } let t = __NM_ALLOC.with(|a| { let t = a.get().saturating_add(n as u64); a.set(t); t }); if t > (1u64 << 32) { __nm_fail(d, "alloc.total") } let u = (n as u64) / 64; if u > 0 { __NM_FUEL.with(|f| { let v = f.get(); if v < u { __nm_fail(d, "loop.fuel") } f.set(v - u) }) } }
#[inline]
pub fn __nm_push<T: Clone>(d: &'static str, a: &mut Arc<Vec<T>>, v: T) { let sz = std::mem::size_of::<T>().max(1); if (a.len() + 1).saturating_mul(sz) > (1usize << 30) { __nm_fail(d, "alloc.size") } __nm_grow(d, if Arc::strong_count(a) > 1 { (a.len() + 1) * sz } else { sz }); Arc::make_mut(a).push(v) }
#[inline]
pub fn __nm_set<T: Clone>(d: &'static str, a: &mut Arc<Vec<T>>, i: usize, v: T) { if Arc::strong_count(a) > 1 { __nm_grow(d, a.len() * std::mem::size_of::<T>().max(1)) } Arc::make_mut(a)[i] = v }
#[inline]
pub fn __nm_fault_line(m: &str) -> String { format!("\n{{\"outcome\":\"failed\",\"message\":{}}}\n", __nm_squote(m)) }

