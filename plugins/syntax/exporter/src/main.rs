//! Generic lossless syntax exporter (WG-6475, layer 1 of docs/VISION.md).
//!
//! One format (NSYN, plugins/syntax/FORMAT.md) for every pinned tree-sitter grammar. Each grammar
//! is a plugin entry in `PLUGINS`: it names its languages, claims file extensions, and pins its
//! crate and version. The exporter is offline: the grammars come from the cargo cache through
//! `Cargo.lock`.
//!
//! nsyn-export describe                                       the plugin manifest, as JSON lines
//! nsyn-export claim <path>                                   the plugin that claims a path
//! nsyn-export bundle --base <dir> --out <file> [--refusals <f>] [--list <f>] <path>...
//!                                                            NSYB bundle; each file claimed by extension; a file whose
//!                                                            tree has ERROR or MISSING nodes is left out and named in <f>
//! nsyn-export kinds --grammar <name>                         the grammar's node-kind table (code, named, name)
//! nsyn-export check --base <dir> <path>...                   encode, decode and print each file; compare bytes
//! nsyn-export region --grammar <name> --file <f> --lo <n> --hi <n> --out <f>
//!                                                            a nested region (a byte range of a host file)
use std::fs;
use std::path::{Path, PathBuf};
use tree_sitter::{Language, Node, Parser, Point, Range};

const FORM_TOKEN: u64 = 0;
const FORM_BRANCH: u64 = 1;
const FORM_GAP: u64 = 2;
const FORM_MISSING: u64 = 3;

/// One plugin: a grammar, its claim rule and its pin.
pub struct Plugin {
    pub name: &'static str,
    pub language: fn() -> Language,
    /// Each (language name, extensions) pair the grammar parses.
    pub languages: &'static [(&'static str, &'static [&'static str])],
    pub crate_pin: &'static str,
}

fn lang_rust() -> Language { tree_sitter_rust::LANGUAGE.into() }
fn lang_js() -> Language { tree_sitter_javascript::LANGUAGE.into() }
fn lang_ts() -> Language { tree_sitter_typescript::LANGUAGE_TYPESCRIPT.into() }
fn lang_tsx() -> Language { tree_sitter_typescript::LANGUAGE_TSX.into() }
fn lang_cs() -> Language { tree_sitter_c_sharp::LANGUAGE.into() }
fn lang_py() -> Language { tree_sitter_python::LANGUAGE.into() }
fn lang_go() -> Language { tree_sitter_go::LANGUAGE.into() }

/// The plugins. Each `name` is the grammar tag written into NSYN blobs.
pub const PLUGINS: &[Plugin] = &[
    Plugin { name: "rust", language: lang_rust, languages: &[("rust", &["rs"])], crate_pin: "tree-sitter-rust 0.24.2" },
    Plugin { name: "javascript", language: lang_js, languages: &[("javascript", &["js", "mjs", "cjs", "jsx"])], crate_pin: "tree-sitter-javascript 0.25.0" },
    Plugin { name: "typescript", language: lang_ts, languages: &[("typescript", &["ts", "mts", "cts"])], crate_pin: "tree-sitter-typescript 0.23.2 (LANGUAGE_TYPESCRIPT)" },
    Plugin { name: "tsx", language: lang_tsx, languages: &[("tsx", &["tsx"])], crate_pin: "tree-sitter-typescript 0.23.2 (LANGUAGE_TSX)" },
    Plugin { name: "csharp", language: lang_cs, languages: &[("c#", &["cs"])], crate_pin: "tree-sitter-c-sharp 0.23.5" },
    Plugin { name: "python", language: lang_py, languages: &[("python", &["py"])], crate_pin: "tree-sitter-python 0.25.0" },
    Plugin { name: "go", language: lang_go, languages: &[("go", &["go"])], crate_pin: "tree-sitter-go 0.25.0" },
];

/// The plugin that claims a path by its extension.
pub fn claim(path: &str) -> Option<&'static Plugin> {
    let ext = Path::new(path).extension()?.to_str()?.to_ascii_lowercase();
    PLUGINS.iter().find(|p| p.languages.iter().any(|(_, exts)| exts.contains(&ext.as_str())))
}

pub fn plugin_by_name(name: &str) -> Option<&'static Plugin> {
    PLUGINS.iter().find(|p| p.name == name)
}

fn put_num(out: &mut Vec<u8>, mut n: u64) {
    loop {
        let b = (n & 0x7f) as u8;
        n >>= 7;
        if n == 0 {
            out.push(b);
            return;
        }
        out.push(b | 0x80);
    }
}

fn num_len(n: u64) -> usize {
    let mut v = Vec::new();
    put_num(&mut v, n);
    v.len()
}

fn put_bytes(out: &mut Vec<u8>, b: &[u8]) {
    put_num(out, b.len() as u64);
    out.extend_from_slice(b);
}

#[derive(Default, Clone, Copy)]
pub struct Counts {
    pub nodes: u64,
    pub tokens: u64,
    pub branches: u64,
    pub gaps: u64,
    pub missing: u64,
    pub errors: u64,
    pub nonblank_gaps: u64,
}

struct Enc<'a> {
    src: &'a [u8],
    out: Vec<u8>,
    c: Counts,
    error_id: u16,
}

impl<'a> Enc<'a> {
    fn gap(&mut self, a: usize, b: usize) {
        let text = &self.src[a..b];
        put_num(&mut self.out, FORM_GAP);
        put_bytes(&mut self.out, text);
        self.c.nodes += 1;
        self.c.gaps += 1;
        if !text.iter().all(|c| matches!(c, b' ' | b'\t' | b'\n' | b'\r')) {
            self.c.nonblank_gaps += 1;
        }
    }

    fn node(&mut self, n: Node, lo: usize, hi: usize, root: bool) -> Result<(), String> {
        let kind = n.kind_id();
        self.c.nodes += 1;
        if kind == self.error_id {
            self.c.errors += 1;
        }
        if n.child_count() == 0 && !root {
            if n.is_missing() {
                put_num(&mut self.out, ((kind as u64) << 2) | FORM_MISSING);
                self.c.missing += 1;
            } else {
                put_num(&mut self.out, ((kind as u64) << 2) | FORM_TOKEN);
                put_bytes(&mut self.out, &self.src[n.start_byte()..n.end_byte()]);
                self.c.tokens += 1;
            }
            return Ok(());
        }
        let mut cursor = n.walk();
        let children: Vec<Node> = n.children(&mut cursor).collect();
        // Count the children plus one gap for every run of bytes no child covers.
        let mut count = 0u64;
        let mut p = lo;
        for ch in &children {
            if ch.start_byte() < p {
                return Err(format!("overlapping child at byte {}", ch.start_byte()));
            }
            if ch.start_byte() > p {
                count += 1;
            }
            count += 1;
            p = ch.end_byte();
        }
        if p > hi {
            return Err("child past parent end".into());
        }
        if p < hi {
            count += 1;
        }
        put_num(&mut self.out, ((kind as u64) << 2) | FORM_BRANCH);
        put_num(&mut self.out, count);
        self.c.branches += 1;
        let mut pos = lo;
        for ch in &children {
            if ch.start_byte() > pos {
                self.gap(pos, ch.start_byte());
            }
            self.node(*ch, ch.start_byte(), ch.end_byte(), false)?;
            pos = ch.end_byte();
        }
        if pos < hi {
            self.gap(pos, hi);
        }
        Ok(())
    }
}

/// Byte offset to tree-sitter point (row, byte column).
fn point_at(src: &[u8], at: usize) -> Point {
    let mut row = 0;
    let mut line_start = 0;
    for (i, b) in src[..at].iter().enumerate() {
        if *b == b'\n' {
            row += 1;
            line_start = i + 1;
        }
    }
    Point { row, column: at - line_start }
}

/// Parse `src` restricted to the byte ranges `[lo, hi)` (a whole file is `0..len`) and encode it as an
/// NSYN blob. The blob's root covers exactly `[lo, hi)`; offsets stay absolute in the host file.
pub fn export_region(plugin: &Plugin, src: &[u8], lo: usize, hi: usize) -> Result<(Vec<u8>, Counts), String> {
    if lo > hi || hi > src.len() {
        return Err(format!("region {}..{} outside the file of {} bytes", lo, hi, src.len()));
    }
    let language = (plugin.language)();
    let mut parser = Parser::new();
    parser.set_language(&language).map_err(|e| format!("language: {e}"))?;
    let ranges = [Range {
        start_byte: lo,
        end_byte: hi,
        start_point: point_at(src, lo),
        end_point: point_at(src, hi),
    }];
    parser.set_included_ranges(&ranges).map_err(|e| format!("ranges: {e}"))?;
    let tree = parser.parse(src, None).ok_or("parse returned no tree")?;
    let error_id = language.id_for_node_kind("ERROR", true);
    let mut out = Vec::new();
    out.extend_from_slice(b"NSYN");
    put_num(&mut out, 1);
    put_bytes(&mut out, plugin.name.as_bytes());
    put_bytes(&mut out, plugin.crate_pin.as_bytes());
    put_num(&mut out, language.abi_version() as u64);
    put_num(&mut out, language.node_kind_count() as u64);
    put_num(&mut out, lo as u64);
    put_num(&mut out, (hi - lo) as u64);
    let mut e = Enc { src, out, c: Counts::default(), error_id };
    e.node(tree.root_node(), lo, hi, true)?;
    Ok((e.out, e.c))
}

/// Whole-file export.
pub fn export(plugin: &Plugin, src: &[u8]) -> Result<(Vec<u8>, Counts), String> {
    export_region(plugin, src, 0, src.len())
}

/// The decoded header and printed bytes of one NSYN blob. Decoding checks canonical form.
pub struct Decoded {
    pub grammar: String,
    pub pin: String,
    pub base: usize,
    pub length: usize,
    pub text: Vec<u8>,
}

struct Dec<'a> {
    b: &'a [u8],
    i: usize,
}

impl<'a> Dec<'a> {
    fn num(&mut self) -> Result<u64, String> {
        let mut n: u64 = 0;
        let mut shift = 0;
        loop {
            let byte = *self.b.get(self.i).ok_or("truncated number")?;
            self.i += 1;
            if shift >= 64 {
                return Err("number too long".into());
            }
            n |= ((byte & 0x7f) as u64) << shift;
            if byte & 0x80 == 0 {
                if byte == 0 && shift > 0 {
                    return Err("non-canonical number".into());
                }
                return Ok(n);
            }
            shift += 7;
        }
    }
    fn bytes(&mut self) -> Result<&'a [u8], String> {
        let n = self.num()? as usize;
        let end = self.i.checked_add(n).ok_or("length overflow")?;
        let s = self.b.get(self.i..end).ok_or("truncated bytes")?;
        self.i = end;
        Ok(s)
    }
    /// Read one item and append its printed text to `text`.
    fn item(&mut self, text: &mut Vec<u8>, is_root: bool) -> Result<(), String> {
        let header = self.num()?;
        let (form, _kind) = (header & 3, header >> 2);
        match form {
            FORM_TOKEN => {
                if is_root {
                    return Err("root is a token".into());
                }
                text.extend_from_slice(self.bytes()?);
            }
            FORM_GAP => text.extend_from_slice(self.bytes()?),
            FORM_MISSING => {}
            FORM_BRANCH => {
                let count = self.num()?;
                for _ in 0..count {
                    self.item(text, false)?;
                }
            }
            _ => unreachable!(),
        }
        Ok(())
    }
}

/// Decode an NSYN blob and print it.
pub fn decode(b: &[u8]) -> Result<Decoded, String> {
    if b.get(0..4) != Some(b"NSYN") {
        return Err("not an NSYN blob".into());
    }
    let mut d = Dec { b, i: 4 };
    if d.num()? != 1 {
        return Err("unsupported NSYN version".into());
    }
    let grammar = String::from_utf8(d.bytes()?.to_vec()).map_err(|_| "grammar name not UTF-8")?;
    let pin = String::from_utf8(d.bytes()?.to_vec()).map_err(|_| "pin not UTF-8")?;
    let _abi = d.num()?;
    let _kinds = d.num()?;
    let base = d.num()? as usize;
    let length = d.num()? as usize;
    let mut text = Vec::with_capacity(length);
    d.item(&mut text, true)?;
    if d.i != b.len() {
        return Err("trailing bytes after the root".into());
    }
    if text.len() != length {
        return Err(format!("printed {} bytes, header says {}", text.len(), length));
    }
    Ok(Decoded { grammar, pin, base, length, text })
}

fn walk(dir: &Path, out: &mut Vec<PathBuf>) {
    let mut ents: Vec<_> = match fs::read_dir(dir) {
        Ok(r) => r.filter_map(|e| e.ok()).collect(),
        Err(_) => return,
    };
    ents.sort_by_key(|e| e.file_name());
    for e in ents {
        let p = e.path();
        let name = e.file_name().to_string_lossy().to_string();
        if p.is_dir() {
            if matches!(name.as_str(), "target" | ".git" | ".claude") {
                continue;
            }
            walk(&p, out);
        } else if claim(&name).is_some() {
            out.push(p);
        }
    }
}

fn arg_value(args: &[String], flag: &str) -> Option<String> {
    args.iter().position(|a| a == flag).and_then(|i| args.get(i + 1).cloned())
}

/// Paths named on the command line (after flags), in byte order, relative to `base`.
fn named_paths(args: &[String], base: &Path) -> Vec<(String, PathBuf)> {
    let mut v = Vec::new();
    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--base" | "--out" | "--grammar" | "--file" | "--lo" | "--hi" | "--refusals" => i += 2,
            "--list" => {
                // a file of repository-relative paths, one per line (the tracked files of a revision)
                let text = fs::read_to_string(args.get(i + 1).expect("--list FILE")).expect("read list");
                for line in text.lines().filter(|l| !l.is_empty()) {
                    if claim(line).is_some() {
                        v.push((line.to_string(), base.join(line)));
                    }
                }
                i += 2;
            }
            s => {
                let d = base.join(s);
                let mut found = Vec::new();
                if d.is_dir() {
                    walk(&d, &mut found);
                } else {
                    found.push(d);
                }
                for f in found {
                    let rel = f.strip_prefix(base).unwrap_or(&f).to_string_lossy().replace('\\', "/");
                    v.push((rel, f));
                }
                i += 1;
            }
        }
    }
    v.sort_by(|a, b| a.0.as_bytes().cmp(b.0.as_bytes()));
    v.dedup_by(|a, b| a.0 == b.0);
    v
}

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let cmd = args.first().map(String::as_str).unwrap_or("");
    let rest = &args[1.min(args.len())..];
    let base = PathBuf::from(arg_value(rest, "--base").unwrap_or_else(|| ".".into()));
    match cmd {
        "describe" => {
            for p in PLUGINS {
                let l = (p.language)();
                let langs: Vec<String> = p
                    .languages
                    .iter()
                    .map(|(n, e)| format!("{{\"language\":\"{}\",\"extensions\":{:?}}}", n, e))
                    .collect();
                println!(
                    "{{\"plugin\":\"{}\",\"pin\":\"{}\",\"abi\":{},\"nodeKinds\":{},\"languages\":[{}]}}",
                    p.name,
                    p.crate_pin,
                    l.abi_version(),
                    l.node_kind_count(),
                    langs.join(",")
                );
            }
        }
        "kinds" => {
            // the grammar's node-kind table: code, named (1) or anonymous (0), name; one row per line, tab separated
            let name = arg_value(rest, "--grammar").expect("--grammar");
            let plugin = plugin_by_name(&name).unwrap_or_else(|| panic!("no plugin {name}"));
            let l = (plugin.language)();
            for id in 0..l.node_kind_count() as u16 {
                let k = l.node_kind_for_id(id).unwrap_or("");
                println!("{}	{}	{}", id, if l.node_kind_is_named(id) { 1 } else { 0 }, k);
            }
        }
        "claim" => match rest.first().and_then(|p| claim(p)) {
            Some(p) => println!("{}", p.name),
            None => {
                println!("none");
                std::process::exit(1);
            }
        },
        "bundle" => {
            let out = arg_value(rest, "--out").expect("--out");
            let files = named_paths(rest, &base);
            let mut bundle = Vec::new();
            bundle.extend_from_slice(b"NSYB");
            put_num(&mut bundle, 1);
            put_num(&mut bundle, files.len() as u64);
            let mut failed = 0;
            let mut entries = 0u64;
            let mut refusals: Vec<String> = Vec::new();
            for (rel, path) in &files {
                let src = fs::read(path).unwrap_or_else(|e| panic!("{}: {}", rel, e));
                let plugin = claim(rel).expect("claimed");
                match export(plugin, &src) {
                    Ok((blob, c)) if c.errors == 0 && c.missing == 0 => {
                        put_bytes(&mut bundle, rel.as_bytes());
                        put_bytes(&mut bundle, &blob);
                        entries += 1;
                    }
                    // a tree with ERROR or MISSING nodes is not trusted: the file is kept as exact bytes
                    Ok((_, c)) => refusals.push(format!("{}	{}	parse-error: {} ERROR, {} MISSING nodes", rel, plugin.name, c.errors, c.missing)),
                    Err(e) => {
                        eprintln!("FAIL {}: {}", rel, e);
                        failed += 1;
                    }
                }
            }
            // the entry count sits after the version: rewrite it now that refusals are known
            let mut head = Vec::new();
            head.extend_from_slice(b"NSYB");
            put_num(&mut head, 1);
            put_num(&mut head, entries);
            let body_at = 4 + 1 + num_len(files.len() as u64);
            head.extend_from_slice(&bundle[body_at..]);
            let bundle = head;
            fs::write(&out, &bundle).expect("write bundle");
            if let Some(r) = arg_value(rest, "--refusals") {
                fs::write(&r, refusals.iter().map(|l| format!("{l}
")).collect::<String>()).expect("write refusals");
            }
            println!("files {} bundled {} refused {} bundle-bytes {} failed {}", files.len(), entries, refusals.len(), bundle.len(), failed);
            if failed > 0 {
                std::process::exit(1);
            }
        }
        "check" => {
            // ok: bytes round-trip and the grammar parsed the file cleanly.
            // parse-error: bytes round-trip exactly, but the grammar reported ERROR nodes, so the file is
            // stored as its exact bytes with this named refusal (no tree is trusted for it).
            // mismatch: the printed tree differs from the source bytes (a bug; exit 1).
            let (mut ok, mut bad, mut refused) = (0, 0, 0);
            for (rel, path) in named_paths(rest, &base) {
                let src = fs::read(&path).unwrap_or_else(|e| panic!("{}: {}", rel, e));
                let plugin = claim(&rel).expect("claimed");
                match export(plugin, &src) {
                    Ok((blob, c)) => {
                        let printed = decode(&blob).map(|d| d.text);
                        if printed.as_deref() != Ok(src.as_slice()) {
                            bad += 1;
                            eprintln!("MISMATCH {} ({})", rel, plugin.name);
                        } else if c.errors > 0 || c.missing > 0 {
                            refused += 1;
                            println!("REFUSED parse-error {} ({}): {} ERROR, {} MISSING nodes; kept as exact bytes", rel, plugin.name, c.errors, c.missing);
                        } else {
                            ok += 1;
                        }
                    }
                    Err(e) => {
                        bad += 1;
                        eprintln!("FAIL {} ({}): {}", rel, plugin.name, e);
                    }
                }
            }
            println!("clean {} refused-parse-error {} mismatch {}", ok, refused, bad);
            if bad > 0 {
                std::process::exit(1);
            }
        }
        "region" => {
            let name = arg_value(rest, "--grammar").expect("--grammar");
            let file = arg_value(rest, "--file").expect("--file");
            let lo: usize = arg_value(rest, "--lo").expect("--lo").parse().expect("lo");
            let hi: usize = arg_value(rest, "--hi").expect("--hi").parse().expect("hi");
            let out = arg_value(rest, "--out").expect("--out");
            let plugin = plugin_by_name(&name).unwrap_or_else(|| panic!("no plugin {name}"));
            let src = fs::read(&file).expect("read");
            let (blob, c) = export_region(plugin, &src, lo, hi).expect("region");
            let d = decode(&blob).expect("decode");
            let same = d.text == src[lo..hi];
            fs::write(&out, &blob).expect("write");
            println!("region {}..{} grammar {} bytes {} errors {} round-trip {}", lo, hi, name, blob.len(), c.errors, if same { "ok" } else { "MISMATCH" });
            if !same {
                std::process::exit(1);
            }
        }
        _ => {
            eprintln!("usage: nsyn-export describe|claim|bundle|check|region ...");
            std::process::exit(2);
        }
    }
}
