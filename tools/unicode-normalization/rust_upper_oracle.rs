// Dumps Rust's own uppercase mappings, the oracle the Noema std's `to_uppercase` is checked against.
//
//     rustc -O tools/unicode-normalization/rust_upper_oracle.rs -o rust_upper_oracle && ./rust_upper_oracle \
//         > tools/unicode-normalization/rust-upper-oracle.txt
//
// Output (ASCII, one record per line, all code points in upper-case hexadecimal):
//   `V <major>.<minor>.<update>`  the Unicode version of the Rust standard library that produced the file;
//   `C <cp>;<cp> <cp> ..`         `char::to_uppercase` of every Unicode scalar value whose result is not itself;
//   `S <cp> <cp> ..;<cp> <cp> ..` `str::to_uppercase` of a fixed sample string (input; output).
use std::fmt::Write;

fn hex(s: &str) -> String {
    let mut out = String::new();
    for (i, c) in s.chars().enumerate() {
        if i > 0 {
            out.push(' ');
        }
        write!(out, "{:X}", c as u32).unwrap();
    }
    out
}

fn main() {
    let (a, b, c) = std::char::UNICODE_VERSION;
    println!("V {}.{}.{}", a, b, c);
    for cp in 0..=0x10FFFFu32 {
        if let Some(ch) = char::from_u32(cp) {
            let up: String = ch.to_uppercase().collect();
            if up != ch.to_string() {
                println!("C {:X};{}", cp, hex(&up));
            }
        }
    }
    let samples = [
        "", "hello, World 123", "stra\u{DF}e", "\u{149}", "\u{FB01}nd", "\u{FB03}", "\u{1F0}", "\u{390}\u{3B0}",
        "\u{3C3}\u{3C2}\u{3A3}", "\u{131}i\u{130}", "\u{1F80}\u{1FB3}\u{1FFC}", "\u{587}", "\u{10D0}\u{1C90}",
        "\u{1E9E}\u{DF}\u{17F}", "\u{10428}\u{10400}", "\u{E9}\u{E8}\u{EA}\u{EB} \u{4E2D}\u{6587}", "\u{FB00}\u{FB06}\u{FB13}\u{FB17}",
        "\u{1F6B}\u{1FA0}\u{1FF7}", "\u{2C65}\u{1C8}\u{1C5}\u{1C8}\u{1CB}",
    ];
    for s in samples {
        println!("S {};{}", hex(s), hex(&s.to_uppercase()));
    }
}
