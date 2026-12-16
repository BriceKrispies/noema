//! Stream the pinned Clang preprocessor's raw tokens. No preprocessing,
//! include lookup, target configuration, plugins or code generation.
//! The caller supplies a private working directory containing only input.c.
use super::{put_bytes, put_num};
use std::collections::HashMap;
use std::fs;
use std::io::{BufRead, BufReader, Read, Write};
use std::path::Path;
use std::process::{Command, Stdio};

const PIN: &str = "clang version 23.1.1";
const MAX_SOURCE: usize = 16 * 1024 * 1024;
const MAX_TOKENS: usize = 4_000_000;
const MAX_REPORT: u64 = 512 * 1024 * 1024;

fn escaped(raw: &[u8], out: &mut Vec<u8>) {
    out.clear();
    for &b in raw {
        match b {
            b'\n' => out.extend(b"\\n"),
            b'\t' => out.extend(b"\\t"),
            b'\\' | b'"' => out.extend([b'\\', b]),
            32..=126 => out.push(b),
            _ => out.extend([
                b'\\',
                b'0' + (b >> 6),
                b'0' + ((b >> 3) & 7),
                b'0' + (b & 7),
            ]),
        }
    }
}

fn splice(raw: &[u8]) -> Vec<u8> {
    let mut clean = Vec::new();
    let mut i = 0;
    while i < raw.len() {
        if raw[i..].starts_with(b"\\\r\n") {
            i += 3;
        } else if raw[i..].starts_with(b"\\\n") {
            i += 2;
        } else {
            clean.push(raw[i]);
            i += 1;
        }
    }
    clean
}

#[derive(Default)]
struct Tokens {
    kinds: Vec<String>,
    codes: HashMap<String, u64>,
    body: Vec<u8>,
    count: usize,
    brackets: Vec<u8>,
    malformed: bool,
    line_has_code: bool,
    directive_name: bool,
    may_split_groups: bool,
    buffer: Vec<u8>,
}

impl Tokens {
    fn finish(
        &mut self,
        record: &[u8],
        loc: usize,
        raw: &[u8],
        start: usize,
    ) -> Result<(), String> {
        let quote = record
            .iter()
            .position(|&c| c == b'\'')
            .ok_or("missing Clang spelling")?;
        let name = std::str::from_utf8(&record[..quote])
            .map_err(|_| "invalid Clang kind")?
            .trim_end();
        if name == "eof" && raw.is_empty() {
            return Ok(());
        }
        if name.is_empty()
            || !name
                .bytes()
                .all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == b'_')
            || raw.is_empty()
        {
            return Err(format!("malformed Clang token at byte {start}"));
        }
        let display = record
            .get(quote + 1..loc)
            .and_then(|s| s.trim_ascii_end().strip_suffix(b"'"))
            .ok_or("invalid Clang spelling delimiter")?;
        escaped(raw, &mut self.buffer);
        let logical = raw.contains(&b'\\').then(|| splice(raw));
        let clean = logical.as_deref().unwrap_or(raw);
        if display != self.buffer {
            escaped(clean, &mut self.buffer);
            if display != self.buffer || !record[loc..].windows(7).any(|w| w == b"UnClean") {
                return Err(format!("Clang {name} spelling disagrees at byte {start}"));
            }
        }
        // A macro replacement or alternative #if arms can contain grouping
        // fragments. A lone hash and an ordinary #include cannot explain one.
        if matches!(name, "unknown" | "comment") {
            if name == "unknown" && !clean.iter().all(|b| matches!(b, 9..=13 | 32)) {
                return Err(format!("unsupported Clang token at byte {start}"));
            }
            if clean.contains(&b'\n') {
                self.line_has_code = false;
                self.directive_name = false;
            }
        } else {
            if self.directive_name
                && name == "raw_identifier"
                && matches!(clean, b"if" | b"ifdef" | b"ifndef" | b"define")
            {
                self.may_split_groups = true;
            }
            self.directive_name = !self.line_has_code && name == "hash";
            self.line_has_code = true;
        }
        match name {
            "l_paren" => self.brackets.push(b')'),
            "l_square" => self.brackets.push(b']'),
            "l_brace" => self.brackets.push(b'}'),
            "r_paren" | "r_square" | "r_brace" => {
                if self.brackets.pop() != raw.last().copied() {
                    self.malformed = true;
                }
            }
            _ => (),
        }
        self.count += 1;
        if self.count > MAX_TOKENS {
            return Err("raw Clang token budget exceeded".into());
        }
        let code = if let Some(code) = self.codes.get(name) {
            *code
        } else {
            let id = self.kinds.len() as u64;
            self.kinds.push(name.to_owned());
            self.codes.insert(name.to_owned(), id);
            id
        };
        put_num(&mut self.body, code * 4);
        put_bytes(&mut self.body, raw);
        Ok(())
    }

    fn parse(&mut self, stream: impl Read, src: &[u8]) -> Result<(), String> {
        const LOC: &[u8] = b"Loc=<input.c:";
        let mut reader = BufReader::with_capacity(65536, stream).take(MAX_REPORT + 1);
        let mut pending = Vec::new();
        let mut previous = Vec::new();
        let mut previous_loc = 0;
        let (mut row, mut line_start, mut from) = (1usize, 0usize, 0usize);
        let end_of_line = |start: usize| {
            src[start..]
                .iter()
                .position(|&b| b == b'\n')
                .map_or(src.len(), |n| start + n)
        };
        let mut line_end = end_of_line(0);
        loop {
            let n = reader
                .read_until(b'\n', &mut pending)
                .map_err(|e| e.to_string())?;
            if n == 0 {
                break;
            }
            if reader.limit() == 0 || pending.len() > 8 * src.len() + 4096 {
                return Err("Clang token report exceeds its size bound".into());
            }
            // A quoted source token may itself spell a location. Clang's
            // physical location follows the spelling. A trailing UnClean
            // attribute can span physical lines when it contains a splice.
            if !matches!(
                pending[pending.len() - n..].trim_ascii_end().last(),
                Some(b'>' | b']')
            ) {
                continue;
            }
            let Some(pos) = pending.windows(LOC.len()).rposition(|w| w == LOC) else {
                continue;
            };
            let tail = &pending[pos + LOC.len()..];
            let Some(end) = tail.iter().position(|&b| b == b'>') else {
                continue;
            };
            let attrs = tail[end + 1..].trim_ascii();
            if !attrs.is_empty() && !(attrs.starts_with(b"[") && attrs.ends_with(b"]")) {
                continue;
            }
            let loc = std::str::from_utf8(&tail[..end]).map_err(|_| "invalid location bytes")?;
            let (r, c) = loc.split_once(':').ok_or("invalid Clang token location")?;
            let r = r.parse::<usize>().map_err(|_| "invalid physical row")?;
            let c = c.parse::<usize>().map_err(|_| "invalid physical column")?;
            if r < row || c == 0 {
                return Err("unordered Clang locations".into());
            }
            while row < r {
                if line_end == src.len() {
                    return Err("row outside input".into());
                }
                line_start = line_end + 1;
                line_end = end_of_line(line_start);
                row += 1;
            }
            let at = line_start.checked_add(c - 1).ok_or("location overflow")?;
            if at > line_end || (previous.is_empty() && at != 0) || at < from {
                return Err("invalid Clang token extent".into());
            }
            if !previous.is_empty() {
                self.finish(&previous, previous_loc, &src[from..at], from)?;
            }
            std::mem::swap(&mut previous, &mut pending);
            pending.clear();
            from = at;
            previous_loc = pos;
        }
        if !pending.is_empty() || (previous.is_empty() && !src.is_empty()) {
            return Err("incomplete Clang diagnostics".into());
        }
        if !previous.is_empty() {
            self.finish(&previous, previous_loc, &src[from..], from)?;
        }
        if !self.may_split_groups && (self.malformed || !self.brackets.is_empty()) {
            return Err("unbalanced C grouping without macros or conditional branches".into());
        }
        Ok(())
    }
}

fn lex(clang: &Path, src: &[u8]) -> Result<Tokens, String> {
    let mut child = Command::new(clang)
        .args(["-cc1", "-x", "c", "-dump-raw-tokens", "input.c"])
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::piped())
        .spawn()
        .map_err(|e| e.to_string())?;
    let mut tokens = Tokens::default();
    tokens.kinds.push("preprocessing-token-sequence".into());
    let result = tokens.parse(child.stderr.take().ok_or("no Clang diagnostics")?, src);
    if result.is_err() {
        let _ = child.kill();
    }
    let status = child.wait().map_err(|e| e.to_string())?;
    result?;
    if !status.success() {
        return Err(format!("Clang lexer failed: {status}"));
    }
    Ok(tokens)
}

pub fn run(clang: &Path) -> Result<(), String> {
    if !clang.is_absolute() {
        return Err("expected absolute toolchain executable".into());
    }
    let version = Command::new(clang)
        .arg("--version")
        .output()
        .map_err(|e| e.to_string())?;
    if !version.status.success()
        || String::from_utf8_lossy(&version.stdout).lines().next() != Some(PIN)
    {
        return Err("unexpected Clang version".into());
    }
    let src = fs::read("input.c").map_err(|e| e.to_string())?;
    if src.len() > MAX_SOURCE {
        return Err("C input exceeds 16 MiB".into());
    }
    let tokens = lex(clang, &src)?;
    let mut tree = b"NSYN".to_vec();
    put_num(&mut tree, 1);
    put_bytes(&mut tree, b"clang-c-raw");
    put_bytes(&mut tree, PIN.as_bytes());
    for n in [1, tokens.kinds.len(), 0, src.len(), 1, tokens.count] {
        put_num(&mut tree, n as u64);
    }
    tree.extend(&tokens.body);
    let printed = super::decode(&tree)?;
    if printed.text != src {
        return Err("C raw tokens differ from source".into());
    }
    // The bytes were compared above. Re-lex the same read-only file and
    // independently check all spellings and positions against the writer.
    let again = lex(clang, &printed.text)?;
    if again.kinds != tokens.kinds || again.body != tokens.body {
        return Err("Clang raw tokens changed on readback".into());
    }
    fs::File::create_new("tree.nsyn")
        .and_then(|mut out| out.write_all(&tree))
        .map_err(|e| e.to_string())?;
    println!(
        "{}",
        serde_json::to_string(&tokens.kinds).map_err(|e| e.to_string())?
    );
    Ok(())
}
