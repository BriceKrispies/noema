//! Functions with scalar signatures whose bodies use `&mut`, interior mutability, closures that mutate their
//! captures, and trait objects.  The agreement run (scripts/rusttranslate-agreement.sh) runs each of them on the Rust
//! build and on the translation and compares the outputs.  Cases that panic on purpose (borrow violations) must
//! panic on both sides.
use std::cell::{Cell, OnceCell, RefCell};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::Mutex;

fn bump(x: &mut u32) {
    *x = x.wrapping_mul(3).wrapping_add(1);
}

pub fn inout_bump(n: u32) -> u32 {
    let mut x = n;
    bump(&mut x);
    bump(&mut x);
    x
}

fn swap2(a: &mut i32, b: &mut i32) {
    let t = *a;
    *a = *b;
    *b = t;
}

pub fn inout_swap(a: i32, b: i32) -> i32 {
    let mut x = a;
    let mut y = b;
    swap2(&mut x, &mut y);
    x.wrapping_mul(31).wrapping_sub(y)
}

pub fn inout_loop(n: u8, base: u32) -> u32 {
    let mut x = base;
    let mut i = 0u8;
    while i < n {
        bump(&mut x);
        i += 1;
    }
    x
}

struct Acc {
    total: u64,
    count: u32,
}

impl Acc {
    fn add(&mut self, v: u64) {
        self.total = self.total.wrapping_add(v);
        self.count += 1;
    }
}

pub fn inout_struct(a: u64, b: u64) -> u64 {
    let mut acc = Acc { total: 0, count: 0 };
    acc.add(a);
    acc.add(b);
    acc.add(a ^ b);
    acc.total.wrapping_mul(acc.count as u64)
}

pub fn cell_counter(n: u8) -> u32 {
    let c = Cell::new(0u32);
    let mut i = 0u8;
    while i < n {
        c.set(c.get().wrapping_add(i as u32));
        i += 1;
    }
    c.get()
}

pub fn cell_replace(a: i64, b: i64) -> i64 {
    let c = Cell::new(a);
    let old = c.replace(b);
    old.wrapping_sub(c.get())
}

pub fn refcell_ok(a: u32) -> u32 {
    let r = RefCell::new(a);
    {
        let mut m = r.borrow_mut();
        *m = m.wrapping_add(7);
    }
    let v = *r.borrow();
    v
}

pub fn refcell_two_shared(a: u32) -> u32 {
    let r = RefCell::new(a);
    let x = r.borrow();
    let y = r.borrow();
    x.wrapping_add(*y)
}

/// Panics: a mutable borrow while a shared one is alive.
pub fn refcell_mut_while_shared(a: u32) -> u32 {
    let r = RefCell::new(a);
    let x = r.borrow();
    let mut y = r.borrow_mut();
    *y = *x;
    *y
}

/// Panics: a shared borrow while a mutable one is alive.
pub fn refcell_shared_while_mut(a: u32) -> u32 {
    let r = RefCell::new(a);
    let mut x = r.borrow_mut();
    *x = x.wrapping_add(1);
    let y = r.borrow();
    (*x).wrapping_add(*y)
}

/// Panics only for odd `a`: two mutable borrows alive together.
pub fn refcell_two_mut(a: u32) -> u32 {
    let r = RefCell::new(a);
    let mut x = r.borrow_mut();
    *x = x.wrapping_add(1);
    if a % 2 == 1 {
        let mut y = r.borrow_mut();
        *y = y.wrapping_add(2);
    }
    *x
}

pub fn refcell_release(a: u32) -> u32 {
    let r = RefCell::new(a);
    let g = r.borrow_mut();
    drop(g);
    *r.borrow_mut() += 1;
    let v = *r.borrow();
    v
}

pub fn mutex_sum(n: u8) -> u64 {
    let m = Mutex::new(0u64);
    let mut i = 0u8;
    while i < n {
        if let Ok(mut g) = m.lock() {
            *g += i as u64;
        }
        i += 1;
    }
    let total = match m.lock() {
        Ok(g) => *g,
        Err(_) => 0,
    };
    total
}

pub fn atomic_ops(a: u64, b: u64) -> u64 {
    let x = AtomicU64::new(a);
    x.fetch_add(b, Ordering::SeqCst);
    let old = x.swap(b, Ordering::SeqCst);
    x.store(old.wrapping_add(1), Ordering::SeqCst);
    x.fetch_sub(3, Ordering::SeqCst);
    x.load(Ordering::SeqCst)
}

pub fn once_init(a: u32) -> u32 {
    let c: OnceCell<u32> = OnceCell::new();
    let v = *c.get_or_init(|| a.wrapping_mul(2));
    let w = *c.get_or_init(|| 99);
    v.wrapping_add(w)
}

fn twice(mut f: impl FnMut(u32) -> u32, x: u32) -> u32 {
    f(x);
    f(x)
}

pub fn fnmut_counter(n: u32) -> u32 {
    let mut total = 0u32;
    let r = twice(
        |d| {
            total = total.wrapping_add(d);
            total
        },
        n,
    );
    r.wrapping_mul(7).wrapping_add(total)
}

pub fn fnmut_local(n: u8) -> u32 {
    let mut count = 0u32;
    let mut step = |d: u32| {
        count = count.wrapping_add(d);
    };
    let mut i = 0u8;
    while i < n {
        step(i as u32);
        i += 1;
    }
    count
}

fn run_fn(f: impl Fn(u32) -> u32, x: u32) -> u32 {
    f(f(x))
}

pub fn fn_closure(a: u32, k: u32) -> u32 {
    run_fn(|v| v.wrapping_mul(k).wrapping_add(1), a)
}

trait Shape {
    fn area(&self) -> u32;
}

struct Square(u32);
struct Rect(u32, u32);

impl Shape for Square {
    fn area(&self) -> u32 {
        self.0.wrapping_mul(self.0)
    }
}

impl Shape for Rect {
    fn area(&self) -> u32 {
        self.0.wrapping_mul(self.1)
    }
}

pub fn dyn_area(w: u32, h: u32, square: bool) -> u32 {
    let sq = Square(w);
    let rc = Rect(w, h);
    let b: &dyn Shape = if square { &sq } else { &rc };
    b.area()
}

pub fn dyn_ref_area(w: u32, h: u32) -> u32 {
    let s = Square(w);
    let r = Rect(w, h);
    let a: &dyn Shape = &s;
    let b: &dyn Shape = &r;
    a.area().wrapping_add(b.area())
}

// Closures that write their captures, passed to standard-library items (the heap-threading variants, NAMING.md).
pub fn fm_option_map(a: u32, b: u32) -> u32 {
    let mut acc = 0u32;
    let r = if a % 3 == 0 { None } else { Some(a) }.map(|x| {
        acc = acc.wrapping_add(x);
        acc.wrapping_add(b)
    });
    r.unwrap_or(7).wrapping_add(acc)
}

pub fn fm_option_and_then(a: u32, b: u32) -> u32 {
    let mut seen = 0u32;
    let r = Some(a).and_then(|x| {
        seen = seen.wrapping_add(x).wrapping_add(1);
        if x > b { Some(x - b) } else { None }
    });
    r.unwrap_or(5).wrapping_add(seen)
}

pub fn fm_bool_then(a: u32) -> u32 {
    let mut n = 0u32;
    let r = (a > 3).then(|| {
        n = n.wrapping_add(7).wrapping_add(a);
        n
    });
    r.unwrap_or(1).wrapping_add(n)
}

pub fn fm_unwrap_or_else(a: u32, b: u32) -> u32 {
    let mut k = 0u32;
    let o = if a > 5 { Some(a) } else { None };
    let v = o.unwrap_or_else(|| {
        k = k.wrapping_add(b).wrapping_add(2);
        k
    });
    v.wrapping_add(k)
}

pub fn fm_nested(a: u32, b: u32) -> u32 {
    let mut total = 0u32;
    let r = Some(a).map(|x| {
        let inner = (x > b).then(|| {
            total = total.wrapping_add(x);
            x
        });
        total = total.wrapping_add(1);
        inner.unwrap_or(0)
    });
    r.unwrap_or(9).wrapping_add(total)
}

// Returned `&mut`: a place of the argument.
pub fn rm_slice_deref_mut(a: u32, b: u32) -> u32 {
    let mut v = vec![a, b, 3];
    {
        let s: &mut [u32] = &mut v;
        s[1] = s[1].wrapping_add(9);
    }
    v[1].wrapping_add(v[0])
}

pub fn rm_index_mut(a: u32, i: u32) -> u32 {
    let mut v = vec![a, 2, 3];
    let j = (i % 3) as usize;
    v[j] = v[j].wrapping_add(a);
    v[j]
}

pub fn rm_array_index_mut(a: u32, i: u32) -> u32 {
    let mut v = [a, 2, 3, 4];
    let j = (i % 4) as usize;
    v[j] = v[j].wrapping_mul(3);
    v[0].wrapping_add(v[j])
}

pub struct Holder {
    n: u32,
    m: u32,
}

impl Holder {
    fn n_mut(&mut self) -> &mut u32 {
        &mut self.n
    }
}

pub fn rm_getter(a: u32, b: u32) -> u32 {
    let mut h = Holder { n: a, m: b };
    *h.n_mut() = h.n_mut().wrapping_add(5);
    h.n.wrapping_add(h.m)
}

// Closures that write their captures, run by an iterator consumer (the iterator is lifted to the heap-threading kind).
fn small_vec(n: u8) -> Vec<u32> {
    let mut v = Vec::new();
    let mut i = 0u32;
    while i < (n as u32 % 6) {
        v.push(i.wrapping_mul(7).wrapping_add(1));
        i += 1;
    }
    v
}

pub fn fm_iter_for_each(n: u8) -> u32 {
    let v = small_vec(n);
    let mut s = 0u32;
    let mut c = 0u32;
    v.iter().for_each(|x| {
        c += 1;
        s = s.wrapping_add(x.wrapping_mul(c));
    });
    s.wrapping_add(c)
}

pub fn fm_iter_fold(n: u8) -> u32 {
    let v = small_vec(n);
    let mut calls = 0u32;
    let r = v.iter().fold(5u32, |a, x| {
        calls += 1;
        a.wrapping_mul(3).wrapping_add(*x)
    });
    r.wrapping_add(calls)
}

pub fn fm_iter_any(n: u8, t: u32) -> u32 {
    let v = small_vec(n);
    let mut seen = 0u32;
    let hit = v.iter().any(|x| {
        seen += 1;
        *x > t % 40
    });
    seen.wrapping_mul(2).wrapping_add(hit as u32)
}

/// A closure that writes its captures lives on in a lazy iterator until the iterator's last use (WG-6441).
pub fn fm_lazy_map_count(n: u8) -> u32 {
    let v = small_vec(n);
    let mut calls = 0u32;
    let mut weight = 0u32;
    let kept = v
        .iter()
        .map(|x| {
            calls += 1;
            weight = weight.wrapping_add(x.wrapping_mul(calls));
            *x
        })
        .count();
    (kept as u32).wrapping_add(weight).wrapping_add(calls.wrapping_mul(1000))
}

pub fn fm_lazy_filter_count(n: u8, t: u32) -> u32 {
    let v = small_vec(n);
    let mut seen = 0u32;
    let kept = v
        .iter()
        .filter(|x| {
            seen += 1;
            **x > t % 40
        })
        .count();
    (kept as u32).wrapping_mul(100).wrapping_add(seen)
}

pub fn fm_lazy_two_closures(n: u8) -> u32 {
    let v = small_vec(n);
    let mut a = 0u32;
    let mut b = 0u32;
    let kept = v
        .iter()
        .map(|x| {
            a += 1;
            x.wrapping_add(a)
        })
        .filter(|y| {
            b += 1;
            *y % 2 == 0
        })
        .count();
    (kept as u32).wrapping_add(a.wrapping_mul(50)).wrapping_add(b.wrapping_mul(7))
}

pub fn fm_lazy_for_loop(n: u8) -> u32 {
    let v = small_vec(n);
    let mut calls = 0u32;
    let mut acc = 0u32;
    for y in v.iter().map(|x| {
        calls += 1;
        x.wrapping_mul(3)
    }) {
        acc = acc.wrapping_add(y);
    }
    acc.wrapping_add(calls.wrapping_mul(10_000))
}

// A `&mut` derived from an argument by a call, or stored in a value: the (referent, back) encoding (WG-6441).
fn digest(v: &[u32]) -> u32 {
    let mut h = 17u32;
    let mut i = 0usize;
    while i < v.len() {
        h = h.wrapping_mul(31).wrapping_add(v[i]);
        i += 1;
    }
    h
}

pub fn rb_get_mut(n: u8, i: u8, d: u32) -> u32 {
    let mut v = small_vec(n);
    if let Some(x) = v.get_mut(i as usize % 7) {
        *x = x.wrapping_add(d);
    }
    digest(&v)
}

pub fn rb_last_mut(n: u8, d: u32) -> u32 {
    let mut v = small_vec(n);
    if let Some(x) = v.last_mut() {
        *x ^= d;
    }
    digest(&v)
}

pub fn rb_as_mut(n: u8, d: u32) -> u32 {
    let mut o = if n % 2 == 0 { Some(d) } else { None };
    if let Some(x) = o.as_mut() {
        *x = x.wrapping_add(1);
    }
    o.unwrap_or(7)
}

pub fn rb_iter_mut_for_each(n: u8, d: u32) -> u32 {
    let mut v = small_vec(n);
    v.iter_mut().for_each(|x| *x = x.wrapping_add(d));
    digest(&v)
}

pub fn rb_btree_get_mut(k: u8, d: u32) -> u32 {
    let mut m = std::collections::BTreeMap::new();
    m.insert(1u8, 10u32);
    m.insert(2u8, 20u32);
    if let Some(x) = m.get_mut(&(k % 4)) {
        *x = x.wrapping_add(d);
    }
    m.get(&1).copied().unwrap_or(0).wrapping_mul(100).wrapping_add(m.get(&2).copied().unwrap_or(0))
}

pub fn rb_entry(k: u8, d: u32) -> u32 {
    let mut m = std::collections::BTreeMap::new();
    *m.entry(k % 3).or_insert(5u32) += d;
    *m.entry(k % 3).or_insert(5u32) += 1;
    *m.entry(2u8).or_default() += 1;
    m.get(&(k % 3)).copied().unwrap_or(0).wrapping_mul(10).wrapping_add(m.len() as u32)
}

pub struct Cursor<'a> {
    total: &'a mut u32,
    step: u32,
}

impl<'a> Cursor<'a> {
    fn new(total: &'a mut u32, step: u32) -> Cursor<'a> {
        Cursor { total, step }
    }
    fn advance(&mut self) {
        *self.total = self.total.wrapping_add(self.step);
        self.step = self.step.wrapping_add(1);
    }
}

pub fn rb_struct_field(a: u32, s: u32) -> u32 {
    let mut total = a;
    {
        let mut c = Cursor::new(&mut total, s);
        c.advance();
        c.advance();
    }
    total.wrapping_mul(3)
}

pub struct Pair {
    a: u32,
    b: u32,
}

impl core::fmt::Debug for Pair {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        f.debug_struct("Pair").field("a", &self.a).field("b", &self.b).finish()
    }
}

pub fn rb_debug_struct(a: u32, b: u32) -> String {
    format!("{:?}", Pair { a, b })
}

// Dictionaries picked by the Rust types of a bound (WG-6519): string patterns, `From` through `?`, `FromIterator` at a
// standard type.

pub fn dict_pattern_char(s: &str) -> bool {
    s.starts_with('a') || s.ends_with('z')
}

pub fn dict_pattern_str(s: &str) -> bool {
    s.contains("ab") && !s.starts_with("b")
}

pub fn dict_pattern_pred(s: &str) -> bool {
    s.contains(|c: char| c == ' ' || c == '0')
}

pub fn dict_pattern_strip(s: &str) -> u64 {
    match s.strip_prefix('x') {
        Some(rest) => rest.len() as u64,
        None => 1000,
    }
}

struct ErrA(u32);
struct ErrB(u32);

impl From<ErrA> for ErrB {
    fn from(e: ErrA) -> ErrB {
        ErrB(e.0.wrapping_add(7))
    }
}

fn step_a(x: u32) -> Result<u32, ErrA> {
    if x % 3 == 0 {
        Err(ErrA(x))
    } else {
        Ok(x.wrapping_add(1))
    }
}

fn step_b(x: u32) -> Result<u32, ErrB> {
    let y = step_a(x)?;
    if y % 5 == 0 {
        Err(ErrB(y))
    } else {
        Ok(y.wrapping_mul(2))
    }
}

fn step_same(x: u32) -> Result<u32, ErrA> {
    let y = step_a(x)?;
    Ok(y.wrapping_add(3))
}

pub fn dict_from_impl(x: u32) -> u32 {
    match step_b(x) {
        Ok(v) => v,
        Err(e) => e.0.wrapping_add(1_000_000),
    }
}

pub fn dict_from_same(x: u32) -> u32 {
    match step_same(x) {
        Ok(v) => v,
        Err(e) => e.0.wrapping_add(1_000_000),
    }
}

pub fn dict_collect_string(s: &str) -> u64 {
    let t: String = s.chars().filter(|c| *c != ' ').collect();
    t.len() as u64
}

pub fn dict_collect_option(n: u32) -> u32 {
    let v: Option<Vec<u32>> = (0..n % 12).map(|i| if i < 9 { Some(i) } else { None }).collect();
    match v {
        Some(v) => v.len() as u32,
        None => 99,
    }
}

// WG-6519: dictionaries for Join, Deref (as_deref), Sum, FromStr, LowerHex/UpperHex, Index on arrays, unzip, and the
// iterator dictionaries of the heap-threading models (collect and flat_map after a closure that writes its captures)
pub fn dict_join_words(s: &str) -> u64 {
    let words: Vec<&str> = s.split(' ').filter(|w| !w.is_empty()).collect();
    words.join("-").len() as u64
}

pub fn dict_join_owned(n: u32) -> u64 {
    let words: Vec<String> = (0..n % 7).map(|i| i.to_string()).collect();
    let joined = words.join(", ");
    joined.len() as u64 * 31 + joined.bytes().map(u64::from).fold(0u64, |a, b| a.wrapping_mul(7).wrapping_add(b))
}

pub fn dict_join_vecs(n: u32) -> u64 {
    let parts: Vec<Vec<u32>> = (0..n % 5).map(|i| (0..i).collect()).collect();
    let flat = parts.join(&9);
    flat.iter().map(|x| u64::from(*x)).fold(0, |a, b| a * 3 + b)
}

pub fn dict_as_deref(s: &str) -> u64 {
    let o: Option<String> = if s.is_empty() { None } else { Some(s.to_uppercase()) };
    match o.as_deref() {
        Some(t) => t.len() as u64 + 1,
        None => 0,
    }
}

pub fn dict_sum_u64(n: u32) -> u64 {
    (0..n % 40).map(|i| u64::from(i) * 1_000_000_007).sum()
}

pub fn dict_sum_u8_wraps(n: u32) -> u8 {
    (0..n % 30).map(|i| (i as u8).wrapping_mul(37)).sum()
}

pub fn dict_parse_u32(s: &str) -> u64 {
    match s.parse::<u32>() {
        Ok(v) => u64::from(v) + 1,
        Err(_) => 0,
    }
}

pub fn dict_parse_i64(s: &str) -> i64 {
    s.trim().parse::<i64>().unwrap_or(-1)
}

pub fn dict_lower_hex(n: u64) -> u64 {
    let s = format!("{:x}/{:X}", n, n as u8);
    s.len() as u64 * 1000 + s.bytes().map(u64::from).sum::<u64>()
}

pub fn dict_array_index_full(n: u32) -> u64 {
    let a = [n, n + 1, n * 2, 7];
    let s = &a[..];
    s.iter().map(|x| u64::from(*x)).sum()
}

pub fn dict_unzip(n: u32) -> u64 {
    let (a, b): (Vec<u32>, Vec<u32>) = (0..n % 9).map(|i| (i, i * i)).unzip();
    a.iter().chain(b.iter()).map(|x| u64::from(*x)).fold(0, |s, x| s * 5 + x)
}

pub fn dict_collect_heap(n: u32) -> u64 {
    let mut seen = 0u32;
    let v: Vec<u32> = (0..n % 11).map(|i| { seen += i; seen }).collect();
    v.iter().map(|x| u64::from(*x)).fold(u64::from(seen), |s, x| s * 3 + x)
}

pub fn dict_collect_heap_option(n: u32) -> u64 {
    let mut calls = 0u32;
    let v: Option<Vec<u32>> = (0..n % 13).map(|i| { calls += 1; if i < 8 { Some(i * 2) } else { None } }).collect();
    u64::from(calls) * 100 + v.map_or(0, |v| v.len() as u64)
}

pub fn dict_flat_map_heap(n: u32) -> u64 {
    let mut count = 0u32;
    let v: Vec<u32> = (0..n % 6).flat_map(|i| { count += 1; vec![i, i + 10] }).collect();
    u64::from(count) * 1000 + v.iter().map(|x| u64::from(*x)).sum::<u64>()
}

// WG-6519: a field getter of a type with only lifetime parameters is an alias of the field
pub struct LtHolder<'a> {
    name: &'a str,
    count: u32,
}

impl<'a> LtHolder<'a> {
    fn count_mut(&mut self) -> &mut u32 {
        &mut self.count
    }
}

pub fn getter_lifetime(n: u32) -> u32 {
    let s = String::from("xy");
    let mut h = LtHolder { name: &s, count: n % 1000 };
    *h.count_mut() += 3;
    *h.count_mut() *= 2;
    h.count + h.name.len() as u32
}

// WG-6519: `get_mut(i).into_iter().for_each(..)` writes the element back through the option's iterator
pub fn option_iter_mut_for_each(n: u8, i: u8, d: u32) -> u32 {
    let mut v = small_vec(n);
    v.get_mut(i as usize % 6).into_iter().for_each(|x| *x = x.wrapping_add(d));
    digest(&v)
}

// WG-6519: a getter that returns a `&mut` field of `self` (`&mut *self.total`) is an alias of what that field borrows
pub struct Tally<'a> {
    total: &'a mut u32,
    step: u32,
}

impl<'a> Tally<'a> {
    fn total_mut(&mut self) -> &mut u32 {
        self.total
    }
}

pub fn getter_mut_field(n: u32, d: u32) -> u32 {
    let mut t = n % 1000;
    {
        let mut tally = Tally { total: &mut t, step: d % 7 };
        *tally.total_mut() += tally.step;
        *tally.total_mut() *= 3;
    }
    t
}

// WG-6519: `iter_mut().zip(..)` is an in-place iterator of pairs, written back by `for_each`
pub fn iter_mut_zip_iter(n: u8, d: u32) -> u32 {
    let mut v = small_vec(n);
    let w = small_vec(n.wrapping_add(3));
    v.iter_mut().zip(w.iter()).for_each(|(x, y)| *x = x.wrapping_add(*y ^ d));
    digest(&v)
}

pub fn iter_mut_zip_vec(n: u8, d: u32) -> u32 {
    let mut v = small_vec(n);
    let w: Vec<u32> = (0..4u32).map(|k| k.wrapping_mul(d)).collect();
    v.iter_mut().zip(w).for_each(|(x, y)| *x ^= y);
    digest(&v)
}

// WG-6519: `str::get` with a range takes the range's `SliceIndex<str>`; `concat` its `Concat`
pub fn str_get_ranges(n: u8) -> u32 {
    let s = "h\u{e9}llo w\u{f6}rld";
    let a = (n % 13) as usize;
    let b = ((n / 13) % 14) as usize;
    let x = s.get(a..b).map_or(99, |t| t.len() as u32);
    let y = s.get(a..).map_or(99, |t| t.len() as u32);
    let z = s.get(..b).map_or(99, |t| t.len() as u32);
    x * 10000 + y * 100 + z
}

pub fn concat_strs(n: u8) -> u32 {
    let parts = ["ab", "\u{e9}", "", "xyz"];
    let k = (n % 5) as usize;
    let s = parts[..k.min(4)].concat();
    let v = [vec![1u32, 2], vec![], vec![n as u32]].concat();
    s.len() as u32 * 1000 + v.iter().sum::<u32>()
}

// WG-6519: `scan` takes its state in-out
pub fn scan_running(n: u8) -> u32 {
    let v = small_vec(n);
    v.iter().scan(0u32, |acc, &x| { *acc = acc.wrapping_add(x); if *acc > 1000 { None } else { Some(*acc) } }).fold(7u32, |a, b| a.wrapping_mul(31).wrapping_add(b))
}

// WG-6519: a table of function pointers where one entry uses a cell: the pointer type threads the heap, and the pure
// entry is wrapped to pass the heap through
fn table_bump(c: &std::cell::RefCell<u32>, d: u32) -> u32 {
    let v = c.borrow().wrapping_add(d);
    *c.borrow_mut() = v;
    v
}

fn table_plain(_c: &std::cell::RefCell<u32>, d: u32) -> u32 {
    d.wrapping_mul(3)
}

const TABLE_OPS: [fn(&std::cell::RefCell<u32>, u32) -> u32; 2] = [table_bump, table_plain];

pub fn heap_fn_table(n: u32, d: u32) -> u32 {
    let c = std::cell::RefCell::new(n % 100);
    let a = TABLE_OPS[(d % 2) as usize](&c, d);
    let b = TABLE_OPS[((d + 1) % 2) as usize](&c, d);
    let last = *c.borrow();
    a ^ b.wrapping_mul(5) ^ last
}

fn owned_string<S: Into<String>>(s: S) -> String {
    s.into()
}

fn widen_usize<T: Into<usize>>(x: T) -> usize {
    x.into()
}

pub fn into_conversions(n: u8) -> u32 {
    let base = String::from("ab");
    let a = owned_string("xyz");
    let b = owned_string(&base);
    let c = owned_string(base.clone());
    let d = String::from(&c);
    (a.len() + b.len() * 10 + c.len() * 100 + d.len() * 1000 + widen_usize(n)) as u32
}

// `generic_array` (WG-6519): the length read from the typenum `N`, `deref_mut` as the place it borrows, the conversions
// between arrays and `GenericArray`, and a generic item that needs instances because its length is a parameter.
use generic_array::typenum::{U32, U4};
use generic_array::{ArrayLength, GenericArray};

fn ga_zeroed<N: ArrayLength<u8>>() -> GenericArray<u8, N> {
    GenericArray::default()
}

fn ga_weigh(s: &[u8]) -> u64 {
    let mut h = 0u64;
    for (i, b) in s.iter().enumerate() {
        h = h.wrapping_mul(31).wrapping_add(*b as u64 + i as u64);
    }
    h
}

pub fn ga_default_write(k: u8, i: u8) -> u64 {
    let mut g: GenericArray<u8, U32> = ga_zeroed();
    let at = (i % 32) as usize;
    std::ops::DerefMut::deref_mut(&mut g)[at] = k;
    g[0] = g[0].wrapping_add(k);
    ga_weigh(&g)
}

pub fn ga_roundtrip(a: u8, b: u8, c: u8, n: u8) -> u64 {
    let v: Vec<u8> = [a, b, c, a ^ b, b ^ c, n].iter().copied().take((n % 7) as usize).collect();
    if v.len() != 4 {
        return v.len() as u64;
    }
    let g = GenericArray::<u8, U4>::from_slice(&v).clone();
    let mut arr: [u8; 4] = g.into();
    arr[1] = arr[1].wrapping_add(1);
    let g2: GenericArray<u8, U4> = arr.into();
    ga_weigh(g2.as_slice())
}

// An ADT whose declaration names an associated type of its parameter (WG-6519, FORMAT.md 5.9): the slot is an extra
// type parameter, its value at `Wide` comes from the export's projection record.
pub trait Storage {
    type Cell;
    fn cell(x: u32) -> Self::Cell;
    fn read(c: &Self::Cell) -> u64;
}

pub struct Wide;

impl Storage for Wide {
    type Cell = (u64, u8);
    fn cell(x: u32) -> (u64, u8) {
        (x as u64 * 3, (x % 7) as u8)
    }
    fn read(c: &(u64, u8)) -> u64 {
        c.0 + c.1 as u64
    }
}

pub struct Slotted<S: Storage> {
    cell: S::Cell,
    spare: Option<S::Cell>,
    n: u32,
}

fn slotted_sum<S: Storage>(s: &Slotted<S>) -> u64 {
    let spare = match &s.spare {
        Some(c) => S::read(c),
        None => 0,
    };
    S::read(&s.cell) + spare + s.n as u64
}

pub fn slot_projection(x: u32, y: u32) -> u64 {
    let mut s: Slotted<Wide> = Slotted { cell: Wide::cell(x), spare: None, n: y % 100 };
    if y % 2 == 0 {
        s.spare = Some(Wide::cell(y));
    }
    s.cell.1 = s.cell.1.wrapping_add(1);
    slotted_sum(&s)
}

// Scoped threads (WG-6545): the constructs of nyn's worker pool.  Each answers the same on every interleaving, so the
// reference machine runs it under several schedules (`corpus-run`) and the Rust build on real threads.
use std::sync::atomic::AtomicUsize;
use std::sync::OnceLock;

/// A scope that spawns n threads, each adding to an atomic counter, then joins every handle.
pub fn thread_scope_join(n: u32) -> u64 {
    let n = (n % 6) as u64;
    let c = AtomicU64::new(0);
    std::thread::scope(|s| {
        let mut hs = Vec::new();
        for i in 0..n {
            let c = &c;
            hs.push(s.spawn(move || {
                c.fetch_add(i + 1, Ordering::Relaxed);
            }));
        }
        for h in hs {
            let _ = h.join();
        }
    });
    c.load(Ordering::Relaxed)
}

/// A work cursor: each call takes the next index (`fetch_add`) until they run out.
struct IndexCursor {
    next: AtomicUsize,
}

impl IndexCursor {
    fn take(&self, count: usize) -> Option<usize> {
        let index = self.next.fetch_add(1, Ordering::Relaxed);
        (index < count).then_some(index)
    }
}

/// Workers taking indices from one cursor, adding each index's value to a total.
pub fn thread_cursor(workers: u32, count: u32) -> u64 {
    let workers = (workers % 4 + 1) as usize;
    let count = (count % 9) as usize;
    let cursor = IndexCursor { next: AtomicUsize::new(0) };
    let total = AtomicU64::new(0);
    std::thread::scope(|s| {
        for _ in 0..workers {
            let (cursor, total) = (&cursor, &total);
            s.spawn(move || {
                while let Some(index) = cursor.take(count) {
                    total.fetch_add((index * index + 1) as u64, Ordering::Relaxed);
                }
            });
        }
    });
    total.load(Ordering::Relaxed)
}

/// The pool's shape: a task shared between the workers as `dyn Fn + Sync`, run in place for one worker.
fn run_pool(workers: usize, count: usize, task: &(dyn Fn(usize) + Sync)) {
    if workers <= 1 || count <= 1 {
        for index in 0..count {
            task(index);
        }
        return;
    }
    let cursor = IndexCursor { next: AtomicUsize::new(0) };
    std::thread::scope(|s| {
        for _ in 0..workers.min(count) {
            let cursor = &cursor;
            s.spawn(move || {
                while let Some(index) = cursor.take(count) {
                    task(index);
                }
            });
        }
    });
}

/// One `OnceLock` slot per index, filled by the pool, read back in index order (a positional digest).
pub fn thread_slots(workers: u32, count: u32) -> u64 {
    let count = (count % 9) as usize;
    let slots: Vec<OnceLock<u64>> = (0..count).map(|_| OnceLock::new()).collect();
    run_pool((workers % 4 + 1) as usize, count, &|index| {
        slots.get(index).into_iter().for_each(|slot| {
            slot.get_or_init(|| (index * index + 7) as u64);
        });
    });
    slots
        .into_iter()
        .map(OnceLock::into_inner)
        .fold(0u64, |acc, v| acc.wrapping_mul(31).wrapping_add(v.unwrap_or(1000)))
}

/// n threads each locking a Mutex m times to increment it.
pub fn thread_mutex(n: u32, m: u32) -> u64 {
    let n = (n % 4) as u64;
    let m = (m % 5) as u64;
    let counter = Mutex::new(0u64);
    std::thread::scope(|s| {
        for _ in 0..n {
            let counter = &counter;
            s.spawn(move || {
                for _ in 0..m {
                    if let Ok(mut g) = counter.lock() {
                        *g += 1;
                    }
                }
            });
        }
    });
    counter.into_inner().unwrap_or(0)
}
