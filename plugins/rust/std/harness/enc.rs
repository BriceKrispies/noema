// Canonical answer text (see plugins/rust/std/RustStd/Eval.lean): the same text is written by the Noema side.
use std::fmt::Write;

pub trait Enc {
    fn enc(&self, o: &mut String);
}

macro_rules! enc_int {
    ($($t:ty),*) => { $(impl Enc for $t { fn enc(&self, o: &mut String) { let _ = write!(o, "{}", self); } })* };
}
enc_int!(u8, u16, u32, u64, usize, u128, i8, i16, i32, i64, isize, i128);

impl Enc for bool {
    fn enc(&self, o: &mut String) { o.push_str(if *self { "true" } else { "false" }); }
}
impl Enc for () {
    fn enc(&self, o: &mut String) { o.push_str("()"); }
}
impl Enc for char {
    fn enc(&self, o: &mut String) { let _ = write!(o, "c{}", *self as u32); }
}
impl Enc for f32 {
    fn enc(&self, o: &mut String) { let _ = write!(o, "f{:x}", self.to_bits()); }
}
impl Enc for f64 {
    fn enc(&self, o: &mut String) { let _ = write!(o, "f{:x}", self.to_bits()); }
}
pub fn enc_str(s: &str, o: &mut String) {
    o.push('"');
    for c in s.chars() {
        let n = c as u32;
        if c == '"' || c == '\\' || n < 0x20 || n >= 0x7f { let _ = write!(o, "\\u{{{:x}}}", n); } else { o.push(c); }
    }
    o.push('"');
}
impl Enc for String {
    fn enc(&self, o: &mut String) { enc_str(self, o); }
}
impl Enc for str {
    fn enc(&self, o: &mut String) { enc_str(self, o); }
}
impl<T: Enc + ?Sized> Enc for &T {
    fn enc(&self, o: &mut String) { (**self).enc(o); }
}
impl<T: Enc> Enc for Vec<T> {
    fn enc(&self, o: &mut String) { self.as_slice().enc(o); }
}
impl<T: Enc> Enc for [T] {
    fn enc(&self, o: &mut String) {
        o.push('[');
        for (i, x) in self.iter().enumerate() { if i > 0 { o.push(' '); } x.enc(o); }
        o.push(']');
    }
}
impl<T: Enc, const N: usize> Enc for [T; N] {
    fn enc(&self, o: &mut String) { self.as_slice().enc(o); }
}
impl<T: Enc> Enc for Option<T> {
    fn enc(&self, o: &mut String) {
        match self { None => o.push_str("(0)"), Some(x) => { o.push_str("(1 "); x.enc(o); o.push(')'); } }
    }
}
impl<T: Enc, E: Enc> Enc for Result<T, E> {
    fn enc(&self, o: &mut String) {
        match self { Ok(x) => { o.push_str("(0 "); x.enc(o); o.push(')'); } Err(e) => { o.push_str("(1 "); e.enc(o); o.push(')'); } }
    }
}
impl Enc for std::cmp::Ordering {
    fn enc(&self, o: &mut String) {
        o.push_str(match self { std::cmp::Ordering::Less => "(0)", std::cmp::Ordering::Equal => "(1)", std::cmp::Ordering::Greater => "(2)" });
    }
}
impl<B: Enc, C: Enc> Enc for std::ops::ControlFlow<B, C> {
    fn enc(&self, o: &mut String) {
        match self {
            std::ops::ControlFlow::Continue(c) => { o.push_str("(0 "); c.enc(o); o.push(')'); }
            std::ops::ControlFlow::Break(b) => { o.push_str("(1 "); b.enc(o); o.push(')'); }
        }
    }
}
impl Enc for std::convert::Infallible {
    fn enc(&self, _o: &mut String) { match *self {} }
}
macro_rules! enc_tuple {
    ($($n:ident),+) => {
        impl<$($n: Enc),+> Enc for ($($n,)+) {
            #[allow(non_snake_case)]
            fn enc(&self, o: &mut String) {
                let ($($n,)+) = self;
                o.push_str("(0");
                $( o.push(' '); $n.enc(o); )+
                o.push(')');
            }
        }
    };
}
enc_tuple!(A);
enc_tuple!(A, B);
enc_tuple!(A, B, C);
enc_tuple!(A, B, C, D);
enc_tuple!(A, B, C, D, E);

pub struct Out {
    pub lines: Vec<String>,
}
impl Out {
    pub fn case<R: Enc>(&mut self, id: &str, f: impl FnOnce() -> R) {
        let r = std::panic::catch_unwind(std::panic::AssertUnwindSafe(f));
        let mut s = String::new();
        match r {
            Ok(v) => v.enc(&mut s),
            Err(_) => s.push_str("PANIC"),
        }
        self.lines.push(format!("{}\t{}", id, s));
    }
}
