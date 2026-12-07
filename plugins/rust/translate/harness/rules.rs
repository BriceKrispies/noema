// The expected results of the integer rules (WG-6441), computed by Rust itself: one line per case,
// `<rule> <types> <arguments> => <result>`.  The Lean side (`noema-rust-translate rules-run`) reads these lines,
// evaluates the same case with the translation's rule expression on the reference machine, and prints its result
// in the same text; the two outputs must be identical.  Division and remainder by zero and MIN / -1 panic (PANIC).
use std::fmt::Write;
use std::panic::catch_unwind;

fn p<T>(f: impl FnOnce() -> T + std::panic::UnwindSafe, show: impl FnOnce(T) -> String) -> String {
    match catch_unwind(f) { Ok(v) => show(v), Err(_) => "PANIC".to_string() }
}

// edge literals that do not fit the type are dropped by writing them through `as`
macro_rules! edges_safe {
    ($t:ident) => {{
        let raw: [i128; 16] = [0, 1, 2, 3, 7, 8, 15, 16, 31, 32, 63, 64, 100, 127, 128, 255];
        let mut v: Vec<$t> = raw.iter().filter(|x| (**x as i128) <= ($t::MAX as i128) || $t::MAX as u128 > i128::MAX as u128)
            .map(|x| *x as $t).collect();
        v.extend([$t::MAX, $t::MAX - 1, $t::MIN, $t::MIN.wrapping_add(1), $t::MAX / 2, $t::MAX / 2 + 1,
            (0 as $t).wrapping_sub(1)]);
        v.sort(); v.dedup(); v
    }};
}

macro_rules! cast_to {
    ($out:ident, $s:ident, $a:expr, $($d:ident),*) => {$(
        writeln!($out, "cast {} {} {} => {}", stringify!($s), stringify!($d), $a, $a as $d).unwrap();
        { let cp = $a as u32 % 0xD800; writeln!($out, "c2i {} {} => {}", stringify!($d), cp, (char::from_u32(cp).unwrap()) as $d).unwrap(); }
    )*};
}

macro_rules! int_rules {
    ($out:ident, $($t:ident),*) => {$(
        {
            let e = edges_safe!($t);
            let t = stringify!($t);
            for &a in &e {
                for &b in &e {
                    writeln!($out, "add {t} {a} {b} => {}", a.wrapping_add(b)).unwrap();
                    writeln!($out, "sub {t} {a} {b} => {}", a.wrapping_sub(b)).unwrap();
                    writeln!($out, "mul {t} {a} {b} => {}", a.wrapping_mul(b)).unwrap();
                    let (x, f) = a.overflowing_add(b); writeln!($out, "addo {t} {a} {b} => {x},{f}").unwrap();
                    let (x, f) = a.overflowing_sub(b); writeln!($out, "subo {t} {a} {b} => {x},{f}").unwrap();
                    let (x, f) = a.overflowing_mul(b); writeln!($out, "mulo {t} {a} {b} => {x},{f}").unwrap();
                    writeln!($out, "addu {t} {a} {b} => {}", a.checked_add(b).map_or("PANIC".to_string(), |x| x.to_string())).unwrap();
                    writeln!($out, "subu {t} {a} {b} => {}", a.checked_sub(b).map_or("PANIC".to_string(), |x| x.to_string())).unwrap();
                    writeln!($out, "mulu {t} {a} {b} => {}", a.checked_mul(b).map_or("PANIC".to_string(), |x| x.to_string())).unwrap();
                    writeln!($out, "shl {t} {a} {b} => {}", a.wrapping_shl(b as u32)).unwrap();
                    writeln!($out, "shr {t} {a} {b} => {}", a.wrapping_shr(b as u32)).unwrap();
                    let ok = (a >= a) && (b as i128 >= 0 || b as u128 > i128::MAX as u128) && (b as u128) < ($t::BITS as u128);
                    writeln!($out, "shlu {t} {a} {b} => {}", if ok && !((b as i128) < 0 && ($t::MIN != 0)) { a.wrapping_shl(b as u32).to_string() } else { "PANIC".to_string() }).unwrap();
                    writeln!($out, "div {t} {a} {b} => {}", p(move || a / b, |x| x.to_string())).unwrap();
                    writeln!($out, "rem {t} {a} {b} => {}", p(move || a % b, |x| x.to_string())).unwrap();
                    writeln!($out, "cmp {t} {a} {b} => {}", a.cmp(&b) as i8).unwrap();
                    writeln!($out, "lt {t} {a} {b} => {}", a < b).unwrap();
                    writeln!($out, "le {t} {a} {b} => {}", a <= b).unwrap();
                }
                writeln!($out, "b2i {t} 0 => {}", false as $t).unwrap();
                writeln!($out, "b2i {t} 1 => {}", true as $t).unwrap();
                writeln!($out, "i2f {t} f32 {a} => 0x{:08x}", (a as f32).to_bits()).unwrap();
                writeln!($out, "i2f {t} f64 {a} => 0x{:016x}", (a as f64).to_bits()).unwrap();
                cast_to!($out, $t, a, u8, u16, u32, u64, u128, i8, i16, i32, i64, i128);
            }
            for bits in F32 { writeln!($out, "f2i f32 {t} 0x{:08x} => {}", bits, f32::from_bits(bits) as $t).unwrap(); }
            for bits in F64 { writeln!($out, "f2i f64 {t} 0x{:016x} => {}", bits, f64::from_bits(bits) as $t).unwrap(); }
        }
    )*};
}

const F32: [u32; 20] = [0x00000000, 0x80000000, 0x3F800000, 0xBF800000, 0x3F000000, 0x3FC00000, 0xBFC00000, 0x00000001, 0x007FFFFF,
    0x7F7FFFFF, 0xFF7FFFFF, 0x7F800000, 0xFF800000, 0x7FC00000, 0x4B800000, 0x437F8000, 0x43800000, 0xC3000000, 0xC3010000, 0x4F000000];
const F64: [u64; 20] = [0x0000000000000000, 0x8000000000000000, 0x3FF0000000000000, 0xBFF0000000000000, 0x3FE0000000000000,
    0x3FF8000000000000, 0xBFF8000000000000, 0x0000000000000001, 0x000FFFFFFFFFFFFF, 0x7FEFFFFFFFFFFFFF, 0xFFEFFFFFFFFFFFFF,
    0x7FF0000000000000, 0xFFF0000000000000, 0x7FF8000000000000, 0x43E0000000000000, 0x406FE00000000000, 0x4070000000000000,
    0xC060000000000000, 0xC060200000000000, 0x47F0000000000000];

fn main() {
    std::panic::set_hook(Box::new(|_| {}));
    let mut out = String::new();
    int_rules!(out, u8, u16, u32, u64, u128, i8, i16, i32, i64, i128);
    for b in 0..=255u8 { writeln!(out, "u82c {b} => {}", b as char as u32).unwrap(); }
    print!("{out}");
}
