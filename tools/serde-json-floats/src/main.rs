//! Writes the agreement fixture of Noema's `f64` text functions against serde_json, in both directions.
//!
//! * **write**: for every `f64` of the sample, `serde_json::to_string(&f)`: the shortest round-trip text that
//!   serde_json's `Serializer::serialize_f64` writes for a finite value (zmij's `format_finite`), or `null` for NaN
//!   and the infinities. Each case is the value's bits (16 lowercase hex digits) and the text.
//! * **read**: for every number text of the sample, `serde_json::from_str::<serde_json::Value>`, rendered as
//!   `tools/serde-json-corpus` renders it (`ok u64:N`, `ok i64:N`, `ok f64:<bits in hex>` or `err <Display text>`), so
//!   `NoemaTests/JsonCorpus.lean` reads both fixtures the same way.
//!
//! The sample (a fixed rule, a fixed seed): signed zeros, NaNs, infinities, the subnormal and normal limits; values
//! around every seventh power of ten in range and around the layout switches (decimal exponents -7 to -4 and 14 to 17); small
//! integers and integers near 2^53; powers of two, every `exp_stride`-th binary exponent (ryu's irregular case);
//! random bit patterns (uniform, uniform in the exponent, subnormal). For reading: the texts serde_json writes for
//! random values, random digit strings with fractions and exponents (long significands that overflow `u64`, many
//! fraction digits, exponents near the range ends and past `i32`), and fixed edge cases.
//!
//! Run from the repository root:
//!
//! ```sh
//! cargo run --release --manifest-path tools/serde-json-floats/Cargo.toml > NoemaTests/fixtures/json/serde_json_floats.json
//! ```
//!
//! `--large` writes a sample about forty times as large (every power of ten and binary exponent) for a one-off check; it is not
//! committed.

use serde_json::Value;
use std::fmt::Write;

/// SplitMix64: a fixed, dependency-free generator.
struct Rng(u64);

impl Rng {
    fn next(&mut self) -> u64 {
        self.0 = self.0.wrapping_add(0x9E3779B97F4A7C15);
        let mut z = self.0;
        z = (z ^ (z >> 30)).wrapping_mul(0xBF58476D1CE4E5B9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94D049BB133111EB);
        z ^ (z >> 31)
    }
    fn below(&mut self, n: u64) -> u64 {
        self.next() % n
    }
}

fn render(v: &Value) -> String {
    match v {
        Value::Number(n) => {
            if let Some(u) = n.as_u64() {
                format!("u64:{u}")
            } else if let Some(i) = n.as_i64() {
                format!("i64:{i}")
            } else {
                format!("f64:{:016x}", n.as_f64().expect("a number is u64, i64 or f64").to_bits())
            }
        }
        other => panic!("a number text read as {other}"),
    }
}

fn read_outcome(input: &str) -> String {
    match serde_json::from_str::<Value>(input) {
        Ok(v) => format!("ok {}", render(&v)),
        Err(e) => format!("err {e}"),
    }
}

fn write_sample(rng: &mut Rng, large: bool) -> Vec<u64> {
    let mut xs: Vec<f64> = vec![
        0.0, -0.0, 1.0, -1.0, 0.1, 0.2, 0.3, 0.1 + 0.2, 1.5, 2.5, 100.0, 1e15, 1e16, 1e17, 1e21, 1e22, 1e23,
        123456789012345.6, 1234567890123456.0, 12345678901234567.0, 9007199254740992.0, 9007199254740993.0,
        4503599627370496.5, 0.001, 0.0001, 0.00001, 0.000001, 0.0000001, 1.2345e-5, 1.2345e-6, 1.2345e-7,
        9.999999999999999e-6, 9.999999999999999e-7, 9.999999999999999e14, 9.999999999999999e15, 9.999999999999999e16,
        f64::MAX, f64::MIN, f64::MIN_POSITIVE, f64::EPSILON, 5e-324, 1e-323, 1.2e-322, 1.24e-322, 1.234e-320,
        2.2250738585072004e-308, 2.225073858507201e-308, 6.62607015e-34, 5.444310685350916e14, 4.932096661796888e-226,
        3.439070283483335e35, 6.606854224493745e-17, 6.079537928711555e61, 1.3588129002659584e-245,
        2.9802322387695312e-8, 5.960464477539063e-8, 1.3076622631878654e65, 9.03725590277404e159, 9.03725590277404e160,
        9.03725590277404e161, 9.03725590277404e162, 5.960464477539062e-7, 43210.0, 43210.1, 10000.0,
        -5942736479622170.0, 3.141592653589793, 2.718281828459045, 1.7976931348623157e308, 4.9406564584124654e-324,
        2.4703282292062327e-324, 1.0000000000000002, 0.9999999999999999, 299792458.0, 6.02214076e23, 1e-7, 1e-6,
        1e-5, 1e-4, 1e14, 1e300, 1e-300,
    ];
    let mut bits: Vec<u64> = vec![
        0x7FF8000000000000, 0xFFF8000000000000, 0x7FF0000000000001, 0xFFFFFFFFFFFFFFFF, 0x7FF4000000000000,
        0x7FF0000000000000, 0xFFF0000000000000, 0x0000000000000001, 0x000FFFFFFFFFFFFF, 0x0010000000000000,
        0x8000000000000001, 0x7FEFFFFFFFFFFFFF, 0x0000000000000002, 0x0000000000000003, 0x00000000000003E8,
        0x0008000000000000, 0x0010000000000001, 0x001FFFFFFFFFFFFF, 0x0020000000000000,
    ];
    // powers of ten in range and their neighbours
    let p10_stride = if large { 1 } else { 7 };
    for e in (-323..=308).step_by(p10_stride) {
        let x: f64 = format!("1e{e}").parse().unwrap();
        xs.push(x);
        xs.push(-x);
        bits.push(x.to_bits() + 1);
        bits.push(x.to_bits() - 1);
    }
    // the layout switches: decimal exponents -7 ..= -4 and 14 ..= 17, with 1 to 17 significant digits
    for e in [-7i32, -6, -5, -4, 14, 15, 16, 17] {
        for len in 1..=17u32 {
            for _ in 0..(if large { 2 } else { 1 }) {
                let mut sig: u64 = 1 + rng.below(9);
                for _ in 1..len {
                    sig = sig * 10 + rng.below(10);
                }
                let x: f64 = format!("{sig}e{}", e - (len as i32 - 1)).parse().unwrap();
                xs.push(x);
                xs.push(-x);
            }
        }
    }
    // small integers, integers near 2^53 and halves
    for n in 0..=40u64 {
        xs.push(n as f64);
        xs.push(n as f64 + 0.5);
        xs.push((9007199254740992u64 - 20 + n) as f64);
    }
    // powers of two (the irregular case: a zero fraction), every exp_stride-th exponent field, and the subnormal ones
    let exp_stride = if large { 1 } else { 29 };
    let mut ef = 1u64;
    while ef < 2047 {
        bits.push(ef << 52);
        bits.push((ef << 52) | 1);
        bits.push(((ef << 52) | 0x8000000000000000) | 0xFFFFFFFFFFFFF);
        ef += exp_stride;
    }
    for k in (0..52).step_by(if large { 1 } else { 5 }) {
        bits.push(1u64 << k);
    }
    // random bit patterns
    let n = if large { 50 } else { 1 };
    for _ in 0..(200 * n) {
        bits.push(rng.next());
    }
    for _ in 0..(150 * n) {
        let e = 1 + rng.below(2046);
        bits.push((rng.next() & 0x800FFFFFFFFFFFFF) | (e << 52));
    }
    for _ in 0..(50 * n) {
        bits.push(rng.next() & 0x800FFFFFFFFFFFFF);
    }
    // short decimal values (few significant digits) across the range
    for _ in 0..(100 * n) {
        let len = 1 + rng.below(6) as u32;
        let mut sig: u64 = 1 + rng.below(9);
        for _ in 1..len {
            sig = sig * 10 + rng.below(10);
        }
        let e = rng.below(640) as i32 - 330;
        let x: f64 = format!("{sig}e{e}").parse().unwrap();
        bits.push(x.to_bits());
    }
    let mut out: Vec<u64> = xs.iter().map(|x| x.to_bits()).collect();
    out.extend(bits);
    let mut seen = std::collections::HashSet::new();
    out.retain(|b| seen.insert(*b));
    out
}

fn digits(rng: &mut Rng, n: u64) -> String {
    (0..n).map(|_| char::from(b'0' + rng.below(10) as u8)).collect()
}

fn read_sample(rng: &mut Rng, large: bool) -> Vec<String> {
    let mut c: Vec<String> = [
        "0", "-0", "0.0", "-0.0", "0e5", "-0e5", "0e-5", "0.0e-0", "0E+0", "1e400", "-1e400", "1e-400", "-1e-400",
        "1e308", "1e309", "1.7976931348623157e308", "1.7976931348623158e308", "1.7976931348623159e308",
        "17.976931348623157e307", "179769313486231570000e288", "5e-324", "4e-324", "3e-324", "2.5e-324",
        "2.4703282292062328e-324", "2.4703282292062327e-324", "1e-324", "2.2250738585072011e-308",
        "2.2250738585072012e-308", "0.1", "0.2", "0.3", "0.30000000000000004", "9007199254740993",
        "9007199254740993.0", "18446744073709551615", "18446744073709551616", "18446744073709551615.0",
        "18446744073709551615.5", "184467440737095516159", "-9223372036854775808", "-9223372036854775809",
        "-18446744073709551615", "-18446744073709551616", "1e2147483647", "1e2147483648", "0e2147483648",
        "-0e99999999999", "1e-2147483648", "1e-2147483649", "-1e-99999999999", "1.5e-2147483649",
        "123456789012345678901234567890e-10", "0.000000000000000000000000000001e30", "1e-307", "1e-308", "1e-309",
        "1e-310", "1e-320", "1e-322", "1e-323", "123e-325", "1234567890123456789e-327", "1e-616", "1e-617",
        "10000000000000000000e-635", "1.0e+308", "0.1e309", "0.01e310", "100e306", "1000e306", "1e+00308",
        "1e0000000000000000000000000000001", "1e-0000000000000000000000000000001", "1E3", "1E+3", "1E-3", "1.e3",
        ".1", "1.", "-", "-.1", "+1", "01.5", "1e", "1e-", "1.5e+", "1.5ee3", "1.5e3.0", "1.5 ", " 1.5", "1.5x",
        "0.1e1", "100000000000000000000000", "1000000000000000000000000000000000000000000000000000000000000000000",
    ]
    .iter()
    .map(|s| s.to_string())
    .collect();
    let n = if large { 50 } else { 1 };
    // the texts serde_json writes for random values, and the same digits as an integer with an exponent
    for _ in 0..(60 * n) {
        let x = f64::from_bits(rng.next() & 0x7FFFFFFFFFFFFFFF);
        if x.is_finite() {
            let t = serde_json::to_string(&x).unwrap();
            c.push(t.clone());
            c.push(format!("-{t}"));
        }
    }
    for _ in 0..(60 * n) {
        let e = 1 + rng.below(2046);
        let x = f64::from_bits((rng.next() & 0x000FFFFFFFFFFFFF) | (e << 52));
        let t = serde_json::to_string(&x).unwrap();
        let (m, ex) = match t.split_once('e') {
            Some((m, ex)) => (m.to_string(), ex.parse::<i32>().unwrap()),
            None => (t.clone(), 0),
        };
        let (ip, fp) = m.split_once('.').unwrap_or((&m, ""));
        let int: String = format!("{ip}{fp}").trim_start_matches('0').to_string();
        let int = if int.is_empty() { "0".to_string() } else { int };
        c.push(format!("{int}e{}", ex - fp.len() as i32));
    }
    // random digit strings: 1..=40 integer digits, 0..=40 fraction digits, an optional exponent
    for _ in 0..(150 * n) {
        let il = 1 + rng.below(40);
        let mut s = digits(rng, il);
        while s.len() > 1 && s.starts_with('0') {
            s.remove(0);
        }
        if rng.below(2) == 0 {
            s.push('.');
            let fl = 1 + rng.below(40);
            s.push_str(&digits(rng, fl));
        }
        if rng.below(3) != 0 {
            s.push(['e', 'E'][rng.below(2) as usize]);
            s.push_str(["", "+", "-"][rng.below(3) as usize]);
            let e = rng.below(700);
            s.push_str(&e.to_string());
        }
        if rng.below(2) == 0 {
            s.insert(0, '-');
        }
        c.push(s);
    }
    // exponents near the ends of the range, for short and long significands
    for _ in 0..(60 * n) {
        let il = 1 + rng.below(25);
        let mut s = String::from("1");
        s.push_str(&digits(rng, il - 1));
        if rng.below(2) == 0 {
            s.insert(1, '.');
        }
        let e = if rng.below(2) == 0 { 290 + rng.below(40) as i64 } else { -(300 + rng.below(50) as i64) };
        c.push(format!("{s}e{e}"));
    }
    // many leading fraction zeros
    for _ in 0..(20 * n) {
        let z = rng.below(330) as usize;
        let dl = 1 + rng.below(20);
        c.push(format!("0.{}{}", "0".repeat(z), digits(rng, dl)));
    }
    let mut seen = std::collections::HashSet::new();
    c.retain(|s| seen.insert(s.clone()));
    c
}

fn main() {
    let large = std::env::args().any(|a| a == "--large");
    let mut rng = Rng(0x5EED_F10A_7EB7_0001);
    let ws = write_sample(&mut rng, large);
    let rs = read_sample(&mut rng, large);
    let mut out = String::new();
    out.push_str("{\"serde_json\": \"1.0.154\",\n \"write\": [\n");
    for (i, b) in ws.iter().enumerate() {
        let text = serde_json::to_string(&f64::from_bits(*b)).unwrap();
        let sep = if i + 1 < ws.len() { "," } else { "" };
        writeln!(out, "  {{\"bits\": \"{b:016x}\", \"text\": {}}}{sep}", serde_json::to_string(&text).unwrap()).unwrap();
    }
    out.push_str(" ],\n \"read\": [\n");
    for (i, input) in rs.iter().enumerate() {
        let sep = if i + 1 < rs.len() { "," } else { "" };
        writeln!(
            out,
            "  {{\"input\": {}, \"expect\": {}}}{sep}",
            serde_json::to_string(input).unwrap(),
            serde_json::to_string(&read_outcome(input)).unwrap()
        )
        .unwrap();
    }
    out.push_str(" ]}\n");
    print!("{out}");
}
