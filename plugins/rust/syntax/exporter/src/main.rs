//! Lossless syntax exporter (WG-6418). Format: plugins/rust/syntax/FORMAT.md.
//!
//! rsyn-export bundle --base <dir> --out <file> <subdir>...   write a bundle of every .rs file
//! rsyn-export kinds                                          print the kind table as markdown
//! rsyn-export stats --base <dir> <subdir>...                 print per-kind node counts
use std::collections::BTreeMap;
use std::fs;
use std::path::{Path, PathBuf};
use tree_sitter::{Language, Node, Parser};

const FORM_TOKEN: u64 = 0;
const FORM_BRANCH: u64 = 1;
const FORM_GAP: u64 = 2;
const FORM_MISSING: u64 = 3;

#[derive(Default, Clone, Copy)]
struct Counts {
    nodes: u64,
    tokens: u64,
    branches: u64,
    gaps: u64,
    missing: u64,
    errors: u64,
    odd_gaps: u64,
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

fn put_bytes(out: &mut Vec<u8>, b: &[u8]) {
    put_num(out, b.len() as u64);
    out.extend_from_slice(b);
}

struct Enc<'a> {
    src: &'a [u8],
    out: Vec<u8>,
    c: Counts,
    kinds: BTreeMap<u16, u64>,
    error_id: u16,
    odd_parents: BTreeMap<u16, u64>,
}

impl<'a> Enc<'a> {
    fn gap(&mut self, a: usize, b: usize, parent: u16) {
        let text = &self.src[a..b];
        put_num(&mut self.out, FORM_GAP);
        put_bytes(&mut self.out, text);
        self.c.nodes += 1;
        self.c.gaps += 1;
        if !text.iter().all(|c| matches!(c, b' ' | b'\t' | b'\n' | b'\r')) {
            self.c.odd_gaps += 1;
            *self.odd_parents.entry(parent).or_insert(0) += 1;
        }
    }

    fn node(&mut self, n: Node, lo: usize, hi: usize, root: bool) -> Result<(), String> {
        let kind = n.kind_id();
        self.c.nodes += 1;
        *self.kinds.entry(kind).or_insert(0) += 1;
        if kind == self.error_id {
            self.c.errors += 1;
        }
        let kids = n.child_count();
        if kids == 0 && !root {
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
        // Branch: children plus gap tokens for every byte no child covers.
        let mut cursor = n.walk();
        let children: Vec<Node> = n.children(&mut cursor).collect();
        let mut pos = lo;
        let mut count = 0u64;
        // first pass: count (children + gaps)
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
        for ch in &children {
            if ch.start_byte() > pos {
                self.gap(pos, ch.start_byte(), kind);
            }
            let (clo, chi) = (ch.start_byte(), ch.end_byte());
            self.node(*ch, clo, chi, false)?;
            pos = chi;
        }
        if pos < hi {
            self.gap(pos, hi, kind);
        }
        Ok(())
    }
}

fn lang() -> Language {
    tree_sitter_rust::LANGUAGE.into()
}

/// Encode one file's bytes. Returns the blob, counts and per-kind node counts.
fn export(parser: &mut Parser, src: &[u8]) -> Result<(Vec<u8>, Counts, BTreeMap<u16, u64>, BTreeMap<u16, u64>), String> {
    let tree = parser.parse(src, None).ok_or("parse returned no tree")?;
    let l = lang();
    let error_id = l.id_for_node_kind("ERROR", true);
    let mut e = Enc { src, out: Vec::new(), c: Counts::default(), kinds: BTreeMap::new(), error_id, odd_parents: BTreeMap::new() };
    e.out.extend_from_slice(b"RSYN");
    put_num(&mut e.out, 1);
    put_num(&mut e.out, l.abi_version() as u64);
    put_num(&mut e.out, l.node_kind_count() as u64);
    put_num(&mut e.out, src.len() as u64);
    e.node(tree.root_node(), 0, src.len(), true)?;
    Ok((e.out, e.c, e.kinds, e.odd_parents))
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
            if name == "target" || name == ".git" || name == ".claude" {
                continue;
            }
            walk(&p, out);
        } else if name.ends_with(".rs") {
            out.push(p);
        }
    }
}

fn collect(base: &Path, subs: &[String]) -> Vec<(String, PathBuf)> {
    let mut v = Vec::new();
    for s in subs {
        let mut fs_ = Vec::new();
        let d = base.join(s);
        if d.is_file() {
            fs_.push(d);
        } else {
            walk(&d, &mut fs_);
        }
        for f in fs_ {
            let rel = f.strip_prefix(base).unwrap().to_string_lossy().replace('\\', "/");
            v.push((rel, f));
        }
    }
    v.sort_by(|a, b| a.0.as_bytes().cmp(b.0.as_bytes()));
    v.dedup_by(|a, b| a.0 == b.0);
    v
}

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let cmd = args.first().map(String::as_str).unwrap_or("");
    let (mut base, mut out, mut subs) = (String::new(), String::new(), Vec::new());
    let mut i = 1;
    while i < args.len() {
        match args[i].as_str() {
            "--base" => { base = args[i + 1].clone(); i += 2; }
            "--out" => { out = args[i + 1].clone(); i += 2; }
            s => { subs.push(s.to_string()); i += 1; }
        }
    }
    match cmd {
        "kinds" => {
            let l = lang();
            println!("grammar tree-sitter-rust 0.24.2, abi {}, node kinds {}", l.abi_version(), l.node_kind_count());
            println!("| code | named | name |\n|---|---|---|");
            for id in 0..l.node_kind_count() as u16 {
                if let Some(n) = l.node_kind_for_id(id) {
                    println!("| {} | {} | `{}` |", id, if l.node_kind_is_named(id) { "named" } else { "anon" }, n);
                }
            }
        }
        "bundle" | "stats" => {
            let files = collect(Path::new(&base), &subs);
            let mut parser = Parser::new();
            parser.set_language(&lang()).expect("language");
            let mut bundle = Vec::new();
            bundle.extend_from_slice(b"RSYB");
            put_num(&mut bundle, 1);
            put_num(&mut bundle, files.len() as u64);
            let mut tot = Counts::default();
            let (mut bytes, mut blobs) = (0u64, 0u64);
            let mut allkinds: BTreeMap<u16, u64> = BTreeMap::new();
            let mut bad = 0;
            let mut oddp: BTreeMap<u16, u64> = BTreeMap::new();
            for (rel, p) in &files {
                let src = fs::read(p).unwrap_or_else(|e| panic!("{}: {}", rel, e));
                match export(&mut parser, &src) {
                    Ok((blob, c, k, op)) => {
                        for (a, b) in op { *oddp.entry(a).or_insert(0) += b; }
                        put_bytes(&mut bundle, rel.as_bytes());
                        put_bytes(&mut bundle, &blob);
                        bytes += src.len() as u64;
                        blobs += blob.len() as u64;
                        tot.nodes += c.nodes; tot.tokens += c.tokens; tot.branches += c.branches;
                        tot.gaps += c.gaps; tot.missing += c.missing; tot.errors += c.errors; tot.odd_gaps += c.odd_gaps;
                        for (a, b) in k { *allkinds.entry(a).or_insert(0) += b; }
                        if c.errors + c.missing + c.odd_gaps > 0 {
                            eprintln!("note {}: error {} missing {} nonblank-gap {}", rel, c.errors, c.missing, c.odd_gaps);
                        }
                    }
                    Err(e) => { eprintln!("FAIL {}: {}", rel, e); bad += 1; }
                }
            }
            println!("files {} source-bytes {} blob-bytes {} bundle-bytes {}", files.len(), bytes, blobs, bundle.len());
            println!("nodes {} tokens {} branches {} gaps {} missing {} error-nodes {} nonblank-gaps {}",
                tot.nodes, tot.tokens, tot.branches, tot.gaps, tot.missing, tot.errors, tot.odd_gaps);
            { let l = lang(); for (k, n) in &oddp { println!("nonblank gaps inside {}: {}", l.node_kind_for_id(*k).unwrap_or("?"), n); } }
            if cmd == "stats" {
                let l = lang();
                let mut v: Vec<_> = allkinds.into_iter().collect();
                v.sort_by(|a, b| b.1.cmp(&a.1));
                for (k, n) in v.iter().take(25) { println!("{:>9} {}", n, l.node_kind_for_id(*k).unwrap_or("?")); }
            } else {
                fs::write(&out, &bundle).expect("write bundle");
            }
            if bad > 0 { std::process::exit(1); }
        }
        _ => { eprintln!("usage: rsyn-export bundle|stats|kinds ..."); std::process::exit(2); }
    }
}
