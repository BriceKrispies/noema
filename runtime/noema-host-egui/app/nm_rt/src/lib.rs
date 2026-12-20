#![forbid(unsafe_code)]
#![allow(non_snake_case, non_camel_case_types, non_upper_case_globals, unused_mut, unused_assignments, unused_variables, unused_parens, unused_braces, unreachable_code, unreachable_patterns, dead_code, unused_imports, clippy::all)]
use std::sync::Arc;
#[inline(always)]
pub fn __nm_ix(i: u64) -> usize { usize::try_from(i).unwrap_or(usize::MAX) }
#[cold]
#[inline(never)]
pub fn __nm_trap() -> ! { panic!("trap") }

#[inline]
pub fn __nm_cat(mut a: Arc<String>, b: &str) -> Arc<String> { if b.is_empty() { return a } let n = a.len().saturating_add(b.len()); if n > (1usize << 30) { __nm_fail("?", "alloc.size") } if let Some(m) = Arc::get_mut(&mut a) { __nm_alloc(b.len()); m.push_str(b); return a } __nm_alloc(n); let mut t = String::with_capacity(n); t.push_str(&a); t.push_str(b); Arc::new(t) }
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
pub fn __nm_sslice(a: &str, o: u64, n: u64) -> Arc<String> { let o = __nm_ix(o); let n = __nm_ix(n); match o.checked_add(n) { Some(e) if e <= a.len() && a.is_char_boundary(o) && a.is_char_boundary(e) => Arc::new(String::from(&a[o..e])), _ => __nm_trap() } }
#[inline]
pub fn __nm_sofs(x: i128) -> Arc<String> { Arc::new(x.to_string()) }
#[inline]
pub fn __nm_sofu(x: u128) -> Arc<String> { Arc::new(x.to_string()) }
#[inline]
pub fn __nm_squote(a: &str) -> Arc<String> { let mut t = String::with_capacity(a.len() + 2); t.push('"'); for c in a.chars() { match c { '"' => t.push_str("\\\""), '\\' => t.push_str("\\\\"), '\n' => t.push_str("\\n"), '\r' => t.push_str("\\r"), '\t' => t.push_str("\\t"), c if (c as u32) < 0x20 => t.push_str(&format!("\\u{:04x}", c as u32)), c => t.push(c) } } t.push('"'); Arc::new(t) }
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
pub fn __nm_ldec(a: Lg) -> Arc<String> { if a.mag.is_empty() { return Arc::new(String::from("0")); } let mut m = a.mag.clone(); let mut parts: Vec<u32> = Vec::new(); while !m.is_empty() { let mut rem = 0u64; for w in m.iter_mut().rev() { let t = (rem << 32) | *w as u64; *w = (t / 1_000_000_000) as u32; rem = t % 1_000_000_000; } while m.last() == Some(&0) { m.pop(); } parts.push(rem as u32); } let mut s = String::new(); if a.neg { s.push('-'); } s.push_str(&parts.last().unwrap().to_string()); for p in parts.iter().rev().skip(1) { s.push_str(&format!("{:09}", p)); } Arc::new(s) }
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
pub fn __nm_bdec(a: Big) -> Arc<String> { match a { Big::S(x) => Arc::new(x.to_string()), Big::L(l) => __nm_ldec(l) } }
#[inline]
pub fn __nm_boff(x: f64) -> Big { __nm_un(__nm_loff(x)) }
#[inline]
pub fn __nm_btof64(a: Big) -> f64 { match a { Big::S(x) => x as f64, Big::L(l) => __nm_ltof64(l) } }
#[inline]
pub fn __nm_btof32(a: Big) -> f32 { match a { Big::S(x) => x as f32, Big::L(l) => __nm_ltof32(l) } }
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
pub fn __nm_arr_make<T: Clone>(d: &'static str, n: u64, v: T) -> Arc<Vec<T>> {
    let n = __nm_ix(n);
    __nm_grow(d, n.saturating_mul(std::mem::size_of::<T>().max(1)));
    Arc::new(vec![v; n])
}
#[inline]
pub fn __nm_arr_slice<T: Clone>(d: &'static str, a: Arc<Vec<T>>, off: u64, n: u64) -> Arc<Vec<T>> {
    let (off, n) = (__nm_ix(off), __nm_ix(n));
    let part = off.checked_add(n).and_then(|end| a.get(off..end)).unwrap_or_else(|| __nm_trap());
    __nm_grow(d, n.saturating_mul(std::mem::size_of::<T>().max(1)));
    Arc::new(part.to_vec())
}
#[inline]
pub fn __nm_arr_concat<T: Clone>(d: &'static str, mut a: Arc<Vec<T>>, b: Arc<Vec<T>>) -> Arc<Vec<T>> {
    if b.is_empty() { return a }
    let sz = std::mem::size_of::<T>().max(1);
    let len = a.len().saturating_add(b.len());
    let bytes = len.saturating_mul(sz);
    if bytes > (1usize << 30) { __nm_fail(d, "alloc.size") }
    if Arc::strong_count(&a) > 1 {
        __nm_grow(d, bytes);
        let mut out = Vec::with_capacity(len);
        out.extend_from_slice(&a);
        out.extend_from_slice(&b);
        Arc::new(out)
    } else {
        __nm_grow(d, b.len() * sz);
        Arc::make_mut(&mut a).extend_from_slice(&b);
        a
    }
}
#[inline]
pub fn __nm_push<T: Clone>(d: &'static str, a: &mut Arc<Vec<T>>, v: T) { let sz = std::mem::size_of::<T>().max(1); if (a.len() + 1).saturating_mul(sz) > (1usize << 30) { __nm_fail(d, "alloc.size") } __nm_grow(d, if Arc::strong_count(a) > 1 { (a.len() + 1) * sz } else { sz }); Arc::make_mut(a).push(v) }
#[inline]
pub fn __nm_set<T: Clone>(d: &'static str, a: &mut Arc<Vec<T>>, i: usize, v: T) { if Arc::strong_count(a) > 1 { __nm_grow(d, a.len() * std::mem::size_of::<T>().max(1)) } Arc::make_mut(a)[i] = v }
#[inline]
pub fn __nm_fault_line(m: &str) -> String { format!("\n{{\"outcome\":\"failed\",\"message\":{}}}\n", __nm_squote(m)) }

pub struct __nm_SameB { pub n: u32, pub d: u32 }
pub trait NmSame { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool; }
macro_rules! __nm_same_eq { ($($t:ty),*) => { $(impl NmSame for $t { #[inline] fn same(&self, o: &Self, _b: &mut __nm_SameB) -> bool { *self == *o } })* } }
__nm_same_eq!(u8, u16, u32, u64, u128, i8, i16, i32, i64, i128, (), Big);
impl NmSame for f32 { #[inline] fn same(&self, o: &Self, _b: &mut __nm_SameB) -> bool { self.to_bits() == o.to_bits() } }
impl NmSame for f64 { #[inline] fn same(&self, o: &Self, _b: &mut __nm_SameB) -> bool { self.to_bits() == o.to_bits() } }
impl NmSame for Arc<String> { #[inline] fn same(&self, o: &Self, _b: &mut __nm_SameB) -> bool { Arc::ptr_eq(self, o) || **self == **o } }
impl<T: NmSame> NmSame for Arc<Vec<T>> { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if Arc::ptr_eq(self, o) { return true } if self.len() != o.len() || b.d == 0 || (b.n as usize) < self.len() { return false } b.n -= self.len() as u32; b.d -= 1; let r = self.iter().zip(o.iter()).all(|(x, y)| x.same(y, b)); b.d += 1; r } }
macro_rules! __nm_same_clo { ($($a:ident),*) => { impl<$($a,)* R> NmSame for Arc<dyn Fn($($a),*) -> R> { #[inline] fn same(&self, o: &Self, _b: &mut __nm_SameB) -> bool { Arc::ptr_eq(self, o) } } } }
__nm_same_clo!(); __nm_same_clo!(A0); __nm_same_clo!(A0, A1); __nm_same_clo!(A0, A1, A2); __nm_same_clo!(A0, A1, A2, A3); __nm_same_clo!(A0, A1, A2, A3, A4); __nm_same_clo!(A0, A1, A2, A3, A4, A5);
macro_rules! __nm_same_tup { ($($a:ident $i:tt),*) => { impl<$($a: NmSame),*> NmSame for ($($a,)*) { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { true $(&& self.$i.same(&o.$i, b))* } } } }
__nm_same_tup!(A 0); __nm_same_tup!(A 0, B 1); __nm_same_tup!(A 0, B 1, C 2); __nm_same_tup!(A 0, B 1, C 2, D 3); __nm_same_tup!(A 0, B 1, C 2, D 3, E 4); __nm_same_tup!(A 0, B 1, C 2, D 3, E 4, F 5);
pub struct __nm_LazyE { site: u64, key: Box<dyn std::any::Any>, val: Box<dyn std::any::Any>, fuel: u64, alloc: u64, kids: Vec<u64>, used: u64 }
#[derive(Default)]
pub struct __nm_Lazy { gen: u64, next: u64, map: std::collections::HashMap<u64, __nm_LazyE>, by_site: std::collections::HashMap<u64, Vec<u64>>, open: Vec<Vec<u64>>, hits: u64, misses: u64 }
thread_local! { static __NM_LAZY: std::cell::RefCell<__nm_Lazy> = std::cell::RefCell::new(__nm_Lazy::default()); }
#[inline]
pub fn __nm_lazy_mark(l: &mut __nm_Lazy, id: u64) { let g = l.gen; let mut st = vec![id]; while let Some(i) = st.pop() { if let Some(e) = l.map.get_mut(&i) { if e.used != g { e.used = g; st.extend(e.kids.iter().copied()); } } } }
#[inline]
pub fn __nm_lazy_get<K: NmSame + 'static, R: Clone + 'static>(site: u64, key: &K) -> Option<R> { let hit = __NM_LAZY.with(|c| { let mut l = c.borrow_mut(); let ids = l.by_site.get(&site).cloned().unwrap_or_default(); let mut found = None; for id in ids { if let Some(e) = l.map.get(&id) { if let (Some(k), Some(v)) = (e.key.downcast_ref::<K>(), e.val.downcast_ref::<R>()) { let mut b = __nm_SameB { n: 65536, d: 256 }; if k.same(key, &mut b) { found = Some((id, v.clone(), e.fuel, e.alloc)); break; } } } } if let Some((id, _, _, _)) = &found { let id = *id; __nm_lazy_mark(&mut l, id); if let Some(p) = l.open.last_mut() { p.push(id) } l.hits += 1; } found }); let (_, r, fuel, alloc) = hit?; __NM_FUEL.with(|f| { let v = f.get(); if v < fuel { __nm_fail("std.ui.lazy", "loop.fuel") } f.set(v - fuel) }); let t = __NM_ALLOC.with(|a| { let t = a.get().saturating_add(alloc); a.set(t); t }); if t > (1u64 << 32) { __nm_fail("std.ui.lazy", "alloc.total") } Some(r) }
pub struct __nm_LazyOpen;
impl Drop for __nm_LazyOpen { fn drop(&mut self) { __NM_LAZY.with(|c| { c.borrow_mut().open.pop(); }) } }
#[inline]
pub fn __nm_lazy_run<K: NmSame + 'static, R: Clone + 'static>(site: u64, key: K, f: impl FnOnce(&K) -> R) -> R { if let Some(r) = __nm_lazy_get::<K, R>(site, &key) { return r } let f0 = __NM_FUEL.with(|f| f.get()); let a0 = __NM_ALLOC.with(|a| a.get()); __NM_LAZY.with(|c| c.borrow_mut().open.push(Vec::new())); let g = __nm_LazyOpen; let r = f(&key); let kids = __NM_LAZY.with(|c| c.borrow_mut().open.last_mut().map(std::mem::take).unwrap_or_default()); drop(g); let fuel = f0.saturating_sub(__NM_FUEL.with(|f| f.get())); let alloc = __NM_ALLOC.with(|a| a.get()).saturating_sub(a0); let v = r.clone(); __NM_LAZY.with(|c| { let mut l = c.borrow_mut(); l.next += 1; let id = l.next; let used = l.gen; l.map.insert(id, __nm_LazyE { site, key: Box::new(key), val: Box::new(v), fuel, alloc, kids, used }); l.by_site.entry(site).or_default().push(id); if let Some(p) = l.open.last_mut() { p.push(id) } l.misses += 1; }); r }
#[inline]
pub fn __nm_lazy_sweep() -> (u64, u64, usize) { __NM_LAZY.with(|c| { let mut l = c.borrow_mut(); let g = l.gen; l.map.retain(|_, e| e.used == g); if l.map.len() > 65536 { let mut ids: Vec<u64> = l.map.keys().copied().collect(); ids.sort_unstable(); for id in ids.iter().take(l.map.len() - 65536) { l.map.remove(id); } } let keep: std::collections::HashSet<u64> = l.map.keys().copied().collect(); l.by_site.retain(|_, v| { v.retain(|i| keep.contains(i)); !v.is_empty() }); l.gen += 1; let r = (l.hits, l.misses, l.map.len()); l.hits = 0; l.misses = 0; r }) }
macro_rules! __nm_lazy_n { ($name:ident; $($a:ident $x:ident $i:tt),*) => { pub fn $name<$($a: NmSame + Clone + 'static,)* R: Clone + 'static>(site: u64, $($x: $a,)* f: Arc<dyn Fn($($a),*) -> R>) -> R { __nm_lazy_run(site, ($($x,)*), |k| f($(k.$i.clone()),*)) } } }
__nm_lazy_n!(__nm_lazy1; A a 0); __nm_lazy_n!(__nm_lazy2; A a 0, B b 1); __nm_lazy_n!(__nm_lazy3; A a 0, B b 1, C c 2);
__nm_lazy_n!(__nm_lazy4; A a 0, B b 1, C c 2, D d 3); __nm_lazy_n!(__nm_lazy5; A a 0, B b 1, C c 2, D d 3, E e 4); __nm_lazy_n!(__nm_lazy6; A a 0, B b 1, C c 2, D d 3, E e 4, F f5 5);

#[derive(Default)]
pub struct __nm_KH(u64);
impl std::hash::Hasher for __nm_KH { fn finish(&self) -> u64 { self.0 } fn write(&mut self, b: &[u8]) { for &x in b { self.0 = self.0.rotate_left(8) ^ x as u64 } } fn write_u64(&mut self, n: u64) { self.0 = n } }
#[derive(PartialEq, Eq)]
pub struct __nm_KK(u64, &'static str);
impl std::hash::Hash for __nm_KK { fn hash<H: std::hash::Hasher>(&self, h: &mut H) { h.write_u64(self.0) } }
thread_local! { static __NM_KONST: std::cell::RefCell<std::collections::HashMap<__nm_KK, Box<dyn std::any::Any>, std::hash::BuildHasherDefault<__nm_KH>>> = std::cell::RefCell::new(std::collections::HashMap::default()); }
#[inline]
pub fn __nm_konst<T: Clone + 'static>(k: u64, n: &'static str, init: fn() -> T) -> T { if let Some(v) = __NM_KONST.with(|m| m.borrow().get(&__nm_KK(k, n)).and_then(|b| b.downcast_ref::<T>()).cloned()) { return v } let v = init(); __NM_KONST.with(|m| m.borrow_mut().insert(__nm_KK(k, n), Box::new(v.clone()))); v }

