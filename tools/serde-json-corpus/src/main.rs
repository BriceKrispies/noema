//! Writes the agreement corpus of `std.json.parse` (Noema's JSON text parser) against serde_json.
//!
//! For every input of the corpus below it runs `serde_json::from_str::<serde_json::Value>` and records the outcome in
//! one line of text, the same rendering `NoemaTests/JsonCorpus.lean` gives the value `std.json.parse` returns:
//!
//! * `ok ` and the tree: `null`, `true`, `false`; a number as its serde_json class and value, `u64:N`, `i64:N` or
//!   `f64:` and the 16 lowercase hex digits of its bits (no float is printed as decimal text); a string in double
//!   quotes, printable ASCII other than `"` and `\` as itself and every other character as `\u{X}` (uppercase hex);
//!   an array `[a,b]`; an object `{"k":v,...}` in key order;
//! * `err ` and the error's `Display` text, e.g. `err EOF while parsing a list at line 1 column 3`.
//!
//! Inputs are stored as the hex of their UTF-8 bytes. Run from the repository root:
//!
//! ```sh
//! cargo run --release --manifest-path tools/serde-json-corpus/Cargo.toml > NoemaTests/fixtures/json/serde_json_corpus.json
//! ```

use serde_json::Value;
use std::fmt::Write;

fn render(v: &Value, out: &mut String) {
    match v {
        Value::Null => out.push_str("null"),
        Value::Bool(b) => out.push_str(if *b { "true" } else { "false" }),
        Value::Number(n) => {
            if let Some(u) = n.as_u64() {
                write!(out, "u64:{u}").unwrap();
            } else if let Some(i) = n.as_i64() {
                write!(out, "i64:{i}").unwrap();
            } else {
                let f = n.as_f64().expect("a number is u64, i64 or f64");
                write!(out, "f64:{:016x}", f.to_bits()).unwrap();
            }
        }
        Value::String(s) => render_str(s, out),
        Value::Array(xs) => {
            out.push('[');
            for (i, x) in xs.iter().enumerate() {
                if i > 0 {
                    out.push(',');
                }
                render(x, out);
            }
            out.push(']');
        }
        Value::Object(m) => {
            out.push('{');
            for (i, (k, x)) in m.iter().enumerate() {
                if i > 0 {
                    out.push(',');
                }
                render_str(k, out);
                out.push(':');
                render(x, out);
            }
            out.push('}');
        }
    }
}

fn render_str(s: &str, out: &mut String) {
    out.push('"');
    for c in s.chars() {
        if (' '..='~').contains(&c) && c != '"' && c != '\\' {
            out.push(c);
        } else {
            write!(out, "\\u{{{:X}}}", c as u32).unwrap();
        }
    }
    out.push('"');
}

fn outcome(input: &str) -> String {
    match serde_json::from_str::<Value>(input) {
        Ok(v) => {
            let mut s = String::from("ok ");
            render(&v, &mut s);
            s
        }
        Err(e) => format!("err {e}"),
    }
}

fn nest(open: &str, inner: &str, close: &str, n: usize) -> String {
    open.repeat(n) + inner + &close.repeat(n)
}

fn corpus() -> Vec<String> {
    let mut c: Vec<String> = Vec::new();
    let fixed: &[&str] = &[
        // literals and whitespace
        "null", "true", "false", " null ", "\t\n\r true \n", "", " ", "\n", "\r\n", "nul", "nulx", "tru", "truex",
        "fals", "falsy", "nil", "True", "NULL", "n", "t", "f", "null null", "true,", "\u{feff}null", "\u{feff}",
        "\u{a0}1", "\u{c}1", "\u{b}1", "1\u{c}", "\u{0}", "1\u{0}", "\u{2028}1", "/* */ 1", "// c\n1",
        // integers
        "0", "-0", "1", "-1", "123", "-123", "9223372036854775807", "9223372036854775808", "-9223372036854775807",
        "-9223372036854775808", "-9223372036854775809", "18446744073709551615", "18446744073709551616",
        "18446744073709551619", "-18446744073709551615", "-18446744073709551616", "184467440737095516150",
        "123456789012345678901234567890", "-123456789012345678901234567890", "9007199254740993",
        "-9007199254740993", "00", "01", "-01", "-00", "0123", "+1", "-", "--1", "-a", "- 1", "0x10", "1_000",
        "Infinity", "-Infinity", "NaN", "1x", "12 3", "[01]", "[-]", "-0 ",
        // fractions and exponents
        "0.0", "-0.0", "1.5", "-1.5", "0.1", "0.30000000000000004", "1.0000000000000002", "3.141592653589793",
        "1e5", "1E5", "1e+5", "1e-5", "1.5e3", "1.5E-3", "-1.5e+3", "100e-2", "1.0e0", "0e0", "0e10", "-0e10",
        "0.000001", "1e22", "1e23", "1e308", "1e309", "1e400", "-1e400", "1e-400", "-1e-400", "1e-307", "1e-320",
        "1e-323", "1e-324", "5e-324", "4.9e-324", "2.4703282292062327e-324", "2.2250738585072014e-308",
        "1.7976931348623157e308", "1.7976931348623158e308", "1.7976931348623159e308", "-1.7976931348623159e308",
        "1.8e308", "2e308", "0.1e310", "10e307", "100e306", "1000000000000000000000e288",
        "17976931348623157081452742373170435679807056752584499659891747680315726078002853876058955863276687817154045895351438246423432132688946418276846754670353751698604991057655128207624549009038932894407586850845513394230458323690322294816580855933212334827479782620414472316873817718091929988125040402618412485836.8",
        "1.23456789012345678901234567890", "123456789012345678901234567890.5", "18446744073709551615.5",
        "18446744073709551619.5", "18446744073709551615.", "18446744073709551616e-5", "12345678901234567890e-10",
        "0.12345678901234567890123456789e10", "1e2147483647", "1e2147483648", "1e99999999999", "0e2147483648",
        "0.0e99999999999", "1e-2147483647", "1e-2147483648", "1e-2147483649", "1e-99999999999",
        "123456789012345678901e2147483640", "0.0000000000000000000001e2147483647", "1e-2147483600",
        "1.", "1.e5", ".5", "-.5", "1.5.", "1.2.3", "1e", "1e+", "1e-", "1ea", "1e+a", "1.a", "1.5x", "1E", "-1.",
        "-1e", "[1.]", "[1e]", "{\"a\":1.}", "1.0e", "0.e1", "2.e-3",
        // strings
        "\"\"", "\"abc\"", "\"a b\"", "\"\\\"\"", "\"\\\\\"", "\"\\/\"", "\"\\b\\f\\n\\r\\t\"", "\"\\u0041\"",
        "\"\\u00e9\"", "\"\\u00E9\"", "\"\\u0000\"", "\"\\u001f\"", "\"\\u007f\"", "\"\\u0080\"", "\"\\u07ff\"",
        "\"\\u0800\"", "\"\\uffff\"", "\"\\ufeff\"", "\"\\u2028\"", "\"\\uD83D\\uDE00\"", "\"\\ud83d\\ude00\"",
        "\"\\uDBFF\\uDFFF\"", "\"\\uD800\\uDC00\"", "\"\\uDE00\"", "\"\\uDC00\"", "\"\\uDFFF\"", "\"\\uD83D\"",
        "\"\\uD83D", "\"\\uD83Dx\"", "\"\\uD83D\\u0041\"", "\"\\uD83D\\uD83D\"", "\"\\uD83D\\n\"", "\"\\uD83D\\",
        "\"\\uD83D\\u", "\"\\uD83D\\u12\"", "\"\\uD83D\\uDE0", "\"\\uD83D\\uDE0G\"", "\"\\uD83D\u{e9}\"",
        "\"\\u12\"", "\"\\u12", "\"\\u", "\"\\u1\"", "\"\\u12G4\"", "\"\\uGGGG\"", "\"\\u 123\"", "\"\\u12\u{e9}\"",
        "\"\\U0041\"", "\"\\x41\"", "\"\\'\"", "\"\\a\"", "\"\\0\"", "\"\\", "\"\\\"", "\"abc", "\"", "\"a\nb\"",
        "\"a\tb\"", "\"a\rb\"", "\"\u{0}\"", "\"\u{1f}\"", "\"\u{7f}\"", "\"\u{e9}\"", "\"\u{1f600}\"",
        "\"\u{2028}\u{2029}\"", "\"\u{feff}\"", "\"\u{10ffff}\"", "\"caf\u{e9} \\u00e9 \u{1f600}\\n\"", "'a'",
        "\"a\"\"b\"", "\"a\" \"b\"", "\"\u{e9}\" x", "[\"\u{1f600}\", x]", "\"\u{e9}\u{0}\"", "\"\\u0000\\u0000\"",
        // arrays
        "[]", "[ ]", "[\n]", "[1]", "[1,2]", "[ 1 , 2 ]", "[1,]", "[1, ]", "[,1]", "[,]", "[1 2]", "[1,,2]",
        "[", "[1", "[1,", "[1, ", "[1 ", "]", "[]]", "[[]", "[[]]", "[[[]]]", "[null,true,false,\"x\",1,-1,1.5]",
        "[{\"a\":[1,{\"b\":null}]}]", "[1}", "[1:2]", "[\"a\":1]", "[] x", "[]x", "[1]\n\n x", "[\n1,\n2\n,]",
        "[\n1,\n2\n,\n]", "[1,\n\n", "\n\n  x", "[\n\n\n", "[1,\n  2,\n  3x]", "[\r\n1,\r\n]", "[1\n,\n\n2 3]",
        // objects
        "{}", "{ }", "{\"a\":1}", "{\"a\" : 1}", "{\"a\":1,\"b\":2}", "{\"b\":1,\"a\":2}", "{\"a\":1,\"a\":2}",
        "{\"a\":1,\"b\":2,\"a\":3}", "{\"a\":[1],\"a\":{}}", "{\"\":0}", "{\"z\":1,\"Z\":2,\"\u{e9}\":3,\"\":4,\"a\":5,\"\u{1f600}\":6,\"\\u00e9\":7}",
        "{\"\\n\":1,\"\\u0000\":2}", "{a:1}", "{\"a\"}", "{\"a\":}", "{\"a\":1,}", "{\"a\":1 , }", "{\"a\":1 \"b\":2}",
        "{1:2}", "{\"a\" 1}", "{\"a\";1}", "{", "{\"a\"", "{\"a\":", "{\"a\":1", "{\"a\":1,", "{\"a\":1, ",
        "{\"a", "{,}", "{,\"a\":1}", "}", "{}}", "{}{}", "{\"a\":1}x", "{\"a\":{\"b\":{\"c\":[]}}}",
        "{\n\"a\": 1,\n\"b\" 2\n}", "{\"a\":nul}", "{\"a\":\"\\q\"}", "{\"a\\q\":1}", "{\"a\":1,\"b\"", "{\"a\" :",
        "{\"a\":1,,\"b\":2}", "{\"a\":1,1}", "{null:1}", "{\"a\":[}", "{\"a\":1]", "[{]", "[{}]", "{\"\u{0}\":1}",
        // mixed documents
        "{\"name\":\"x\",\"items\":[1,2,3],\"nested\":{\"ok\":true,\"n\":null},\"f\":-0.5e-3}",
        "  {\"k\" :\t[ \"v\" , { } , [ ] ]\n}\n", "[1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18]",
    ];
    c.extend(fixed.iter().map(|s| s.to_string()));
    // deep nesting: the recursion limit is 128 open brackets
    for n in [126, 127, 128, 129, 200] {
        c.push(nest("[", "", "]", n));
        c.push(nest("{\"a\":", "1", "}", n));
    }
    c.push("[".repeat(127));
    c.push("[".repeat(128));
    c.push(nest("[", "1,", "]", 127));
    c.push(nest("[{\"a\":", "0", "}]", 63) + "");
    c.push(nest("[{\"a\":", "0", "}]", 64));
    c.push(nest("[", "x", "]", 127));
    // every ASCII byte as a whole document, inside an array, after a backslash in a string, and as a string's content
    for b in 0u8..128 {
        let ch = (b as char).to_string();
        c.push(ch.clone());
        c.push(format!("[{ch}]"));
        c.push(format!("\"\\{ch}\""));
        c.push(format!("\"{ch}\""));
    }
    c
}

fn json_str(s: &str) -> String {
    serde_json::to_string(s).unwrap()
}

fn main() {
    let mut out = String::new();
    out.push_str("{\"serde_json\": \"1.0.154\",\n \"cases\": [\n");
    let cases = corpus();
    for (i, input) in cases.iter().enumerate() {
        let hex: String = input.bytes().map(|b| format!("{b:02x}")).collect();
        let sep = if i + 1 < cases.len() { "," } else { "" };
        writeln!(out, "  {{\"input_hex\": {}, \"expect\": {}}}{sep}", json_str(&hex), json_str(&outcome(input))).unwrap();
    }
    out.push_str(" ]}\n");
    print!("{out}");
}
