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
//! nsyn-export kinds --out-dir <dir> --grammar <name>...      each table to <dir>/<name>.tsv, in one process
//! nsyn-export kinds --out-dir <dir> --all                    every registered table, including region grammars
//! nsyn-export check --base <dir> <path>...                   encode, decode and print each file; compare bytes
//! nsyn-export region --grammar <name> --file <f> --lo <n> --hi <n> --out <f>
//!                                                            a nested region (a byte range of a host file)
use std::fs;
use std::path::{Path, PathBuf};
mod tel;
mod serve;
mod embedded;
mod clang;
use tree_sitter::{Language, Node, Parser, Point, Range};

const FORM_TOKEN: u64 = 0;
const FORM_BRANCH: u64 = 1;
const FORM_GAP: u64 = 2;
const FORM_MISSING: u64 = 3;
const FORM_REGION: u64 = 4;

#[derive(Clone, Copy)]
enum Grammar {
    Tree(fn() -> Language),
    Native(embedded::Grammar),
}

/// One plugin: a grammar, its claim rule and its pin.
pub struct Plugin {
    pub name: &'static str,
    grammar: Grammar,
    /// Each (language name, extensions) pair the grammar parses.
    pub languages: &'static [(&'static str, &'static [&'static str])],
    pub crate_pin: &'static str,
}

fn lang_rust() -> Language { tree_sitter_rust::LANGUAGE.into() }
fn lang_c() -> Language { tree_sitter_c::LANGUAGE.into() }
fn lang_xml() -> Language { tree_sitter_xml::LANGUAGE_XML.into() }
fn lang_powershell() -> Language { tree_sitter_powershell::LANGUAGE.into() }
fn lang_java() -> Language { tree_sitter_java::LANGUAGE.into() }
fn lang_js() -> Language { tree_sitter_javascript::LANGUAGE.into() }
fn lang_ts() -> Language { tree_sitter_typescript::LANGUAGE_TYPESCRIPT.into() }
fn lang_tsx() -> Language { tree_sitter_typescript::LANGUAGE_TSX.into() }
fn lang_cs() -> Language { tree_sitter_c_sharp::LANGUAGE.into() }
fn lang_py() -> Language { tree_sitter_python::LANGUAGE.into() }
fn lang_go() -> Language { tree_sitter_go::LANGUAGE.into() }
fn lang_html() -> Language { tree_sitter_html::LANGUAGE.into() }
fn lang_css() -> Language { tree_sitter_css::LANGUAGE.into() }
fn lang_json() -> Language { tree_sitter_json::LANGUAGE.into() }
fn lang_yaml() -> Language { tree_sitter_yaml::LANGUAGE.into() }
fn lang_toml() -> Language { tree_sitter_toml_ng::LANGUAGE.into() }
fn lang_markdown() -> Language { tree_sitter_md::LANGUAGE.into() }
fn lang_sql() -> Language { tree_sitter_sequel::LANGUAGE.into() }
fn lang_bash() -> Language { tree_sitter_bash::LANGUAGE.into() }

/// The plugins. Each `name` is the grammar tag written into NSYN blobs.
pub const PLUGINS: &[Plugin] = &[
    Plugin { name: "rust", grammar: Grammar::Tree(lang_rust), languages: &[("rust", &["rs"])], crate_pin: "tree-sitter-rust 0.24.2" },
    Plugin { name: "javascript", grammar: Grammar::Tree(lang_js), languages: &[("javascript", &["js", "mjs", "cjs", "jsx"])], crate_pin: "tree-sitter-javascript 0.25.0" },
    Plugin { name: "typescript", grammar: Grammar::Tree(lang_ts), languages: &[("typescript", &["ts", "mts", "cts"])], crate_pin: "tree-sitter-typescript 0.23.2 (LANGUAGE_TYPESCRIPT)" },
    Plugin { name: "tsx", grammar: Grammar::Tree(lang_tsx), languages: &[("tsx", &["tsx"])], crate_pin: "tree-sitter-typescript 0.23.2 (LANGUAGE_TSX)" },
    Plugin { name: "csharp", grammar: Grammar::Tree(lang_cs), languages: &[("c#", &["cs"])], crate_pin: "tree-sitter-c-sharp 0.23.5" },
    Plugin { name: "python", grammar: Grammar::Tree(lang_py), languages: &[("python", &["py"])], crate_pin: "tree-sitter-python 0.25.0" },
    Plugin { name: "go", grammar: Grammar::Tree(lang_go), languages: &[("go", &["go"])], crate_pin: "tree-sitter-go 0.25.0" },
    Plugin { name: "html", grammar: Grammar::Tree(lang_html), languages: &[("html", &["html", "htm"])], crate_pin: "tree-sitter-html 0.23.2" },
    Plugin { name: "css", grammar: Grammar::Tree(lang_css), languages: &[("css", &["css"])], crate_pin: "tree-sitter-css 0.25.0" },
    Plugin { name: "json", grammar: Grammar::Tree(lang_json), languages: &[("json", &["json", "jsonc"])], crate_pin: "tree-sitter-json 0.24.8" },
    Plugin { name: "yaml", grammar: Grammar::Tree(lang_yaml), languages: &[("yaml", &["yaml", "yml"])], crate_pin: "tree-sitter-yaml 0.7.1" },
    Plugin { name: "toml", grammar: Grammar::Tree(lang_toml), languages: &[("toml", &["toml", "scene"])], crate_pin: "tree-sitter-toml-ng 0.7.0" },
    Plugin { name: "markdown", grammar: Grammar::Tree(lang_markdown), languages: &[("markdown", &["md", "markdown"])], crate_pin: "tree-sitter-md 0.3.2" },
    Plugin { name: "sql", grammar: Grammar::Tree(lang_sql), languages: &[("sql", &["sql"])], crate_pin: "tree-sitter-sequel 0.3.13" },
    Plugin { name: "bash", grammar: Grammar::Tree(lang_bash), languages: &[("shell", &["sh", "bash"])], crate_pin: "tree-sitter-bash 0.25.1" },
    Plugin { name: "c", grammar: Grammar::Tree(lang_c), languages: &[("c", &["c", "h", "inc"])], crate_pin: "tree-sitter-c 0.24.2" },
    Plugin { name: "xml", grammar: Grammar::Tree(lang_xml), languages: &[("xml", &["xml", "svg", "csproj", "vbproj", "fsproj", "props", "targets", "config", "slnx", "nuspec", "resx"])], crate_pin: "tree-sitter-xml 0.7.0 (LANGUAGE_XML)" },
    Plugin { name: "powershell", grammar: Grammar::Tree(lang_powershell), languages: &[("powershell", &["ps1", "psm1"])], crate_pin: "tree-sitter-powershell 0.26.6" },
    Plugin { name: "java", grammar: Grammar::Tree(lang_java), languages: &[("java", &["java"])], crate_pin: "tree-sitter-java 0.23.5" },
    Plugin { name: "command-lines", grammar: Grammar::Native(embedded::Grammar::Commands), languages: &[("command-lines", &["script", "batch", "trace", "transcript"])], crate_pin: "command-lines 2" },
    Plugin { name: "operator-terms", grammar: Grammar::Native(embedded::Grammar::Terms), languages: &[("operator-terms", &["noema"])], crate_pin: "operator-terms 2" },
    Plugin { name: "gfm-table", grammar: Grammar::Native(embedded::Grammar::Table), languages: &[("gfm-table", &[])], crate_pin: "pulldown-cmark 0.12.2 + pipe cells 1" },
    Plugin { name: "utf8-lines", grammar: Grammar::Native(embedded::Grammar::Text), languages: &[("utf8-lines", &[])], crate_pin: "utf8-lines 1" },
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

#[derive(Default, Clone)]
pub struct Counts {
    pub nodes: u64,
    pub tokens: u64,
    pub branches: u64,
    pub gaps: u64,
    pub missing: u64,
    pub errors: u64,
    pub nonblank_gaps: u64,
    /// the regions of the file (its own and those of its nested regions)
    pub regions: u64,
    /// one line per region: `REGION <plugin> <lo>..<hi>` (parsed) or `UNKNOWN <plugin> <lo>..<hi> <reason>` (kept as bytes)
    pub listing: Vec<String>,
}

/// One segment of a decoding map: `Plain(n)` is `n` bytes the host and the decoded text share; `Esc(d, host)` is a
/// host span of `host` bytes that the decoded text shows as `d` bytes (an entity, an escape, a placeholder, or a
/// synthetic wrapper whose host bytes are empty).
#[derive(Clone, Debug)]
pub enum Seg {
    Plain(usize),
    Esc(usize, Vec<u8>),
}

/// A region the host hands to another plugin: the host bytes `[lo, hi)` are replaced by the child's tree.
/// `decoded` is the text the child parses (`None`: the host's own bytes, parsed in place with absolute offsets).
pub struct Plan {
    pub child: &'static Plugin,
    pub lo: usize,
    pub hi: usize,
    pub decoded: Option<Vec<u8>>,
    pub map: Vec<Seg>,
}

/// Builds a decoding map and the decoded text together.
#[derive(Default)]
struct MapBuilder {
    decoded: Vec<u8>,
    segs: Vec<Seg>,
}

impl MapBuilder {
    fn plain(&mut self, b: &[u8]) {
        if b.is_empty() {
            return;
        }
        self.decoded.extend_from_slice(b);
        if let Some(Seg::Plain(n)) = self.segs.last_mut() {
            *n += b.len();
        } else {
            self.segs.push(Seg::Plain(b.len()));
        }
    }
    fn esc(&mut self, dec: &[u8], host: &[u8]) {
        self.decoded.extend_from_slice(dec);
        self.segs.push(Seg::Esc(dec.len(), host.to_vec()));
    }
}

/// `Ok(None)`: not a region site.  `Err`: a region site the plugin cannot decode, kept as bytes and listed.
type Site = Result<Option<Plan>, String>;

fn kids(n: Node) -> Vec<Node> {
    let mut c = n.walk();
    n.children(&mut c).collect()
}

fn kid_of_kind<'t>(n: Node<'t>, kind: &str) -> Option<Node<'t>> {
    kids(n).into_iter().find(|c| c.kind() == kind)
}

fn text_of<'a>(src: &'a [u8], n: Node) -> &'a [u8] {
    &src[n.start_byte()..n.end_byte()]
}

/// The value of attribute `name` on a start tag (the raw text of its value, entities not decoded).
fn attr_text(tag: Node, src: &[u8], name: &str) -> Option<Vec<u8>> {
    for a in kids(tag).into_iter().filter(|c| c.kind() == "attribute") {
        let Some(nm) = kid_of_kind(a, "attribute_name") else { continue };
        if !text_of(src, nm).eq_ignore_ascii_case(name.as_bytes()) {
            continue;
        }
        let value = kids(a).into_iter().find_map(|c| match c.kind() {
            "attribute_value" => Some(c),
            "quoted_attribute_value" => kid_of_kind(c, "attribute_value"),
            _ => None,
        });
        return Some(value.map(|v| text_of(src, v).to_vec()).unwrap_or_default());
    }
    None
}

fn lower_trim(b: Option<Vec<u8>>) -> String {
    String::from_utf8_lossy(&b.unwrap_or_default()).trim().to_ascii_lowercase()
}

fn identity_plan(child: &'static Plugin, lo: usize, hi: usize) -> Site {
    if lo == hi {
        return Ok(None);
    }
    Ok(Some(Plan { child, lo, hi, decoded: None, map: vec![Seg::Plain(hi - lo)] }))
}

fn push_utf8(out: &mut Vec<u8>, code: u32) -> Result<(), String> {
    let c = char::from_u32(code).ok_or_else(|| format!("code point {code:#x} is not a character"))?;
    let mut buf = [0u8; 4];
    out.extend_from_slice(c.encode_utf8(&mut buf).as_bytes());
    Ok(())
}

/// Entity decoding of an HTML attribute value: named entities of the HTML core set, decimal and hexadecimal
/// references.  An entity it does not know, or `&` followed by a name without `;`, is an error (kept as bytes).
fn decode_entities(raw: &[u8], m: &mut MapBuilder) -> Result<(), String> {
    let mut i = 0;
    let mut plain_from = 0;
    while i < raw.len() {
        if raw[i] != b'&' {
            i += 1;
            continue;
        }
        let end = raw[i..].iter().position(|&c| c == b';').map(|p| i + p);
        let Some(end) = end else {
            if raw.get(i + 1).is_some_and(|c| c.is_ascii_alphanumeric() || *c == b'#') {
                return Err("entity without a closing semicolon".into());
            }
            i += 1;
            continue;
        };
        let name = &raw[i + 1..end];
        if name.is_empty() || name.len() > 32 || !name.iter().all(|c| c.is_ascii_alphanumeric() || *c == b'#') {
            i += 1;
            continue;
        }
        let mut dec = Vec::new();
        if name[0] == b'#' {
            let (digits, radix) = if name.get(1).is_some_and(|c| *c == b'x' || *c == b'X') { (&name[2..], 16) } else { (&name[1..], 10) };
            let code = u32::from_str_radix(std::str::from_utf8(digits).unwrap_or(""), radix)
                .map_err(|_| format!("bad numeric entity {}", String::from_utf8_lossy(&raw[i..=end])))?;
            push_utf8(&mut dec, code)?;
        } else {
            let s: &[u8] = match name {
                b"amp" => b"&",
                b"lt" => b"<",
                b"gt" => b">",
                b"quot" => b"\"",
                b"apos" => b"'",
                b"nbsp" => "\u{a0}".as_bytes(),
                _ => return Err(format!("entity {} is not in the decoding table", String::from_utf8_lossy(&raw[i..=end]))),
            };
            dec.extend_from_slice(s);
        }
        m.plain(&raw[plain_from..i]);
        m.esc(&dec, &raw[i..=end]);
        i = end + 1;
        plain_from = i;
    }
    m.plain(&raw[plain_from..]);
    Ok(())
}

/// Decoding of a JavaScript template-literal body (the cooked value): the escapes of the language, and the
/// substitutions `${...}`, which the child sees as the placeholder `x` (their host bytes are kept by the map).
fn decode_template(raw: &[u8], holes: &[(usize, usize)], m: &mut MapBuilder) -> Result<(), String> {
    let mut i = 0;
    let mut plain_from = 0;
    let mut hole_iter = holes.iter().peekable();
    while i < raw.len() {
        if let Some(&&(hs, he)) = hole_iter.peek() {
            if i == hs {
                m.plain(&raw[plain_from..i]);
                m.esc(b"x", &raw[hs..he]);
                i = he;
                plain_from = i;
                hole_iter.next();
                continue;
            }
        }
        if raw[i] != b'\\' {
            i += 1;
            continue;
        }
        let next = *raw.get(i + 1).ok_or("a backslash at the end of a template")?;
        let mut dec = Vec::new();
        let len = match next {
            b'\\' | b'`' | b'$' | b'\'' | b'"' => {
                dec.push(next);
                2
            }
            b'n' => { dec.push(b'\n'); 2 }
            b't' => { dec.push(b'\t'); 2 }
            b'r' => { dec.push(b'\r'); 2 }
            b'b' => { dec.push(0x08); 2 }
            b'v' => { dec.push(0x0b); 2 }
            b'f' => { dec.push(0x0c); 2 }
            b'0' if !raw.get(i + 2).is_some_and(|c| c.is_ascii_digit()) => { dec.push(0); 2 }
            b'\r' | b'\n' => {
                // a line continuation contributes nothing
                if next == b'\r' && raw.get(i + 2) == Some(&b'\n') { 3 } else { 2 }
            }
            b'x' => {
                let hex = raw.get(i + 2..i + 4).ok_or("truncated \\x escape")?;
                let code = u32::from_str_radix(std::str::from_utf8(hex).unwrap_or(""), 16).map_err(|_| "bad \\x escape")?;
                push_utf8(&mut dec, code)?;
                4
            }
            b'u' if raw.get(i + 2) == Some(&b'{') => {
                let close = raw[i + 3..].iter().position(|&c| c == b'}').ok_or("unclosed \\u{ escape")?;
                let digits = &raw[i + 3..i + 3 + close];
                let code = u32::from_str_radix(std::str::from_utf8(digits).unwrap_or(""), 16).map_err(|_| "bad \\u{} escape")?;
                push_utf8(&mut dec, code)?;
                close + 4
            }
            b'u' => {
                let hex = raw.get(i + 2..i + 6).ok_or("truncated \\u escape")?;
                let code = u32::from_str_radix(std::str::from_utf8(hex).unwrap_or(""), 16).map_err(|_| "bad \\u escape")?;
                push_utf8(&mut dec, code)?;
                6
            }
            other => return Err(format!("escape \\{} is not in the decoding table", other as char)),
        };
        m.plain(&raw[plain_from..i]);
        m.esc(&dec, &raw[i..i + len]);
        i += len;
        plain_from = i;
    }
    m.plain(&raw[plain_from..]);
    Ok(())
}

fn html_site(n: Node, src: &[u8]) -> Site {
    let (lo, hi) = (n.start_byte(), n.end_byte());
    match n.kind() {
        "raw_text" => {
            let Some(parent) = n.parent() else { return Ok(None) };
            let Some(tag) = kid_of_kind(parent, "start_tag") else { return Ok(None) };
            let ty = lower_trim(attr_text(tag, src, "type"));
            match parent.kind() {
                "script_element" => {
                    let child = match ty.as_str() {
                        "" | "text/javascript" | "application/javascript" | "module" | "text/ecmascript" | "application/ecmascript" => {
                            lang("javascript")
                        }
                        "application/json" | "application/ld+json" | "importmap" => lang("json"),
                        other => return Err(format!("script type {other:?} is not a language the plugins know")),
                    };
                    identity_plan(child, lo, hi)
                }
                "style_element" => match ty.as_str() {
                    "" | "text/css" => identity_plan(lang("css"), lo, hi),
                    other => Err(format!("style type {other:?} is not a language the plugins know")),
                },
                _ => Ok(None),
            }
        }
        "attribute_value" => {
            let quoted = n.parent().filter(|p| p.kind() == "quoted_attribute_value");
            let attr = match quoted {
                Some(q) => q.parent(),
                None => n.parent(),
            };
            let Some(attr) = attr.filter(|a| a.kind() == "attribute") else { return Ok(None) };
            let name = kid_of_kind(attr, "attribute_name").map(|nm| text_of(src, nm).to_ascii_lowercase()).unwrap_or_default();
            let is_style = name == b"style";
            let is_handler = name.starts_with(b"on");
            if !is_style && !is_handler {
                return Ok(None);
            }
            if lo == hi {
                return Ok(None);
            }
            let mut m = MapBuilder::default();
            if is_style {
                // a declaration list is parsed as the body of a rule: the wrapper is synthetic, with no host bytes
                m.esc(b"a{", b"");
                decode_entities(&src[lo..hi], &mut m)?;
                m.esc(b"}", b"");
                let child = lang("css");
                return Ok(Some(Plan { child, lo, hi, decoded: Some(m.decoded), map: m.segs }));
            }
            decode_entities(&src[lo..hi], &mut m)?;
            Ok(Some(Plan { child: lang("javascript"), lo, hi, decoded: Some(m.decoded), map: m.segs }))
        }
        _ => Ok(None),
    }
}

fn js_site(n: Node, src: &[u8]) -> Site {
    if n.kind() != "template_string" {
        return Ok(None);
    }
    let Some(call) = n.parent().filter(|c| c.kind() == "call_expression") else { return Ok(None) };
    let is_args = call.child_by_field_name("arguments").is_some_and(|a| a.id() == n.id());
    let tag = call.child_by_field_name("function").map(|f| text_of(src, f).to_vec()).unwrap_or_default();
    let child_name = match tag.as_slice() {
        b"html" => "html",
        b"css" => "css",
        _ => return Ok(None),
    };
    if !is_args || n.end_byte() - n.start_byte() < 2 {
        return Ok(None);
    }
    let (lo, hi) = (n.start_byte() + 1, n.end_byte() - 1);
    let holes: Vec<(usize, usize)> = kids(n)
        .into_iter()
        .filter(|c| c.kind() == "template_substitution")
        .map(|c| (c.start_byte(), c.end_byte()))
        .collect();
    let mut m = MapBuilder::default();
    decode_template(&src[lo..hi], &holes.iter().map(|&(a, b)| (a - lo, b - lo)).collect::<Vec<_>>(), &mut m)?;
    Ok(Some(Plan { child: lang(child_name), lo, hi, decoded: Some(m.decoded), map: m.segs }))
}

/// XML trees do not expose the cooked text of scripts, styles, foreign
/// markup or event handlers. Record such sites as unknown until their XML
/// entity and CDATA decoding maps can be checked by the region writer.
fn xml_site(n: Node, src: &[u8]) -> Site {
    let attr = n.kind() == "Attribute";
    if !attr && !matches!(n.kind(), "STag" | "EmptyElemTag") {
        return Ok(None);
    }
    let Some(name) = kid_of_kind(n, "Name") else { return Err("missing XML name".into()) };
    let qualified = String::from_utf8_lossy(text_of(src, name));
    let local = qualified.rsplit(':').next().unwrap_or_default().to_ascii_lowercase();
    if attr {
        if local == "style" || local.starts_with("on") {
            return Err(format!("embedded XML attribute {qualified} requires a decoder"));
        }
        if matches!(local.as_str(), "href" | "src") {
            let value = kid_of_kind(n, "AttValue").ok_or("missing XML attribute value")?;
            let raw = String::from_utf8_lossy(text_of(src, value));
            let uri = raw.trim_matches(['\'', '"']).trim().to_ascii_lowercase();
            if uri.contains('&') || uri.chars().any(char::is_control)
                || uri.starts_with("javascript:") || uri.starts_with("data:") {
                return Err(format!("embedded or escaped XML URI in {qualified} requires a decoder"));
            }
        }
    } else if matches!(local.as_str(), "script" | "style" | "foreignobject" | "usingtask" | "exec") {
        return Err(format!("embedded XML element {qualified} requires a decoder"));
    }
    Ok(None)
}

/// Add-Type compiles source embedded in its TypeDefinition string. Only
/// literal here-strings are decoded: backticks and interpolation change
/// the C# program in expandable strings and require a richer mapper.
fn powershell_site(n: Node, src: &[u8]) -> Site {
    if !matches!(n.kind(), "command" | "string_literal") { return Ok(None); }
    let mut parent = n;
    while parent.kind() != "command" {
        let Some(p) = parent.parent() else { return Ok(None) };
        parent = p;
    }
    let Some(name) = parent.child_by_field_name("command_name") else { return Ok(None) };
    if !text_of(src, name).eq_ignore_ascii_case(b"add-type") { return Ok(None); }
    let args = src[name.end_byte()..parent.end_byte()].trim_ascii();
    let first = args.split(u8::is_ascii_whitespace).next().unwrap_or_default();
    if first.eq_ignore_ascii_case(b"-assemblyname") || first.eq_ignore_ascii_case(b"-path") {
        return Ok(None);
    }
    let raw = if first.eq_ignore_ascii_case(b"-typedefinition") {
        args[first.len()..].trim_ascii_start()
    } else { args };
    let hi = name.end_byte() + src[name.end_byte()..parent.end_byte()].trim_ascii_end().len();
    let lo = hi - raw.len();
    // Check the command as well as the literal, so '$code' or a concatenation
    // cannot silently bypass the child parser by having no string child.
    if n.kind() == "command" {
        if !raw.is_empty() {
            let mut child = parent.named_descendant_for_byte_range(lo, hi);
            while let Some(node) = child {
                if node.start_byte() != lo || node.end_byte() != hi { break; }
                if node.kind() == "string_literal" { return Ok(None); }
                child = node.parent();
            }
        }
        return Err("Add-Type requires one literal source argument".into());
    }
    if n.start_byte() != lo || n.end_byte() != hi { return Ok(None); }
    let single = raw.starts_with(b"@'") && raw.ends_with(b"'@");
    let double = raw.starts_with(b"@\"") && raw.ends_with(b"\"@");
    if !single && !double { return Err("Add-Type requires a literal here-string".into()); }
    let start = raw.iter().position(|&b| b == b'\n').ok_or("missing here-string opening line")? + 1;
    let mut end = raw.iter().rposition(|&b| b == b'\n').ok_or("missing here-string closing line")?;
    if end > 0 && raw[end-1] == b'\r' { end -= 1; }
    if start >= end { return Err("missing Add-Type source".into()); }
    let body = &raw[start..end];
    if double && body.iter().any(|&b| matches!(b, b'$' | b'`')) {
        return Err("expandable Add-Type source needs interpolation".into());
    }
    let mut map = MapBuilder::default();
    map.esc(&[], &raw[..start]);
    map.plain(body);
    map.esc(&[], &raw[end..]);
    Ok(Some(Plan { child: lang("csharp"), lo, hi, decoded: Some(map.decoded), map: map.segs }))
}

fn markdown_site(n: Node, src: &[u8]) -> Site {
    // Reparse the entire recovered table under the document parser's own
    // GFM rules. Unsupported regions still fail the enclosing file.
    if n.kind() == "pipe_table" && n.has_error() {
        return identity_plan(lang("gfm-table"), n.start_byte(), n.end_byte());
    }
    if n.kind() != "code_fence_content" {
        return Ok(None);
    }
    let Some(block) = n.parent().filter(|p| p.kind() == "fenced_code_block") else { return Ok(None) };
    let Some(info) = kid_of_kind(block, "info_string") else { return Ok(None) };
    let Some(language) = kid_of_kind(info, "language") else { return Ok(None) };
    let name = String::from_utf8_lossy(text_of(src, language)).to_ascii_lowercase();
    let ext = match name.as_str() {
        "js" | "javascript" | "mjs" | "cjs" => "js",
        "ts" | "typescript" => "ts",
        "tsx" => "tsx",
        "html" | "htm" => "html",
        "css" => "css",
        "json" | "jsonc" => "json",
        "yaml" | "yml" => "yaml",
        "toml" => "toml",
        "sql" => "sql",
        "sh" | "bash" | "shell" => "sh",
        "md" | "markdown" => "md",
        "rs" | "rust" => "rs",
        "py" | "python" => "py",
        "go" | "golang" => "go",
        "c" => "c",
        "xml" | "svg" => "xml",
        "powershell" | "pwsh" | "ps1" => "ps1",
        "java" => "java",
        "cs" | "csharp" | "c#" => "cs",
        "noema" | "formal" | "test" => return identity_plan(lang("operator-terms"), n.start_byte(), n.end_byte()),
        "text" | "plaintext" | "txt" => return identity_plan(lang("utf8-lines"), n.start_byte(), n.end_byte()),
        other => return Err(format!("code block language {other:?} is not a plugin")),
    };
    let child = claim(&format!("block.{ext}")).ok_or_else(|| format!("no plugin for .{ext}"))?;
    identity_plan(child, n.start_byte(), n.end_byte())
}

fn lang(name: &str) -> &'static Plugin {
    plugin_by_name(name).unwrap_or_else(|| panic!("no plugin {name}"))
}

/// The region sites of a plugin's tree, decided per node.
fn site(plugin: &str, n: Node, src: &[u8]) -> Site {
    match plugin {
        "html" => html_site(n, src),
        "xml" => xml_site(n, src),
        "powershell" => powershell_site(n, src),
        "javascript" | "typescript" | "tsx" => js_site(n, src),
        "markdown" => markdown_site(n, src),
        _ => Ok(None),
    }
}

fn put_map(out: &mut Vec<u8>, segs: &[Seg]) {
    put_num(out, segs.len() as u64);
    for s in segs {
        match s {
            Seg::Plain(n) => {
                put_num(out, 0);
                put_num(out, *n as u64);
            }
            Seg::Esc(d, host) => {
                put_num(out, 1);
                put_num(out, *d as u64);
                put_bytes(out, host);
            }
        }
    }
}

struct Enc<'a> {
    plugin: &'static Plugin,
    src: &'a [u8],
    out: Vec<u8>,
    c: Counts,
    error_id: u16,
    /// NSYN v2: an item header is `kind * 8 + form` and form 4 is a region; v1 is `kind * 4 + form`
    v2: bool,
}

impl<'a> Enc<'a> {
    fn header(&mut self, kind: u64, form: u64) {
        let shift = if self.v2 { 3 } else { 2 };
        put_num(&mut self.out, (kind << shift) | form);
    }

    fn gap(&mut self, a: usize, b: usize) {
        let text = &self.src[a..b];
        self.header(0, FORM_GAP);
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
        // Some grammars also have named ERROR aliases, including XML's
        // mismatched closing tags. They must fail the same way as recovery.
        if n.is_error() || kind == self.error_id || n.kind() == "ERROR" {
            self.c.errors += 1;
        }
        match site(self.plugin.name, n, self.src) {
            Ok(Some(plan)) => {
                self.c.regions += 1;
                let escapes = plan.map.iter().filter(|s| matches!(s, Seg::Esc(..))).count();
                let shown = match &plan.decoded {
                    Some(d) => format!(" decoded={:?}", String::from_utf8_lossy(d)),
                    None => String::new(),
                };
                self.c.listing.push(format!("REGION {} {}..{} escapes={}{}", plan.child.name, plan.lo, plan.hi, escapes, shown));
                if self.v2 {
                    return self.region_branch(n, kind, lo, hi, plan);
                }
            }
            Ok(None) => {}
            Err(reason) => {
                self.c.listing.push(format!("UNKNOWN {} {}..{} {}", self.plugin.name, n.start_byte(), n.end_byte(), reason));
            }
        }
        if n.child_count() == 0 && !root {
            if n.is_missing() {
                self.header(kind as u64, FORM_MISSING);
                self.c.missing += 1;
            } else {
                self.header(kind as u64, FORM_TOKEN);
                put_bytes(&mut self.out, &self.src[n.start_byte()..n.end_byte()]);
                self.c.tokens += 1;
            }
            return Ok(());
        }
        let children = kids(n);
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
        self.header(kind as u64, FORM_BRANCH);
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

    /// A node whose bytes hold a region: its children inside the region are replaced by one region item, the
    /// others are kept in order, and the node is a branch of the host tree.
    fn region_branch(&mut self, n: Node, kind: u16, lo: usize, hi: usize, plan: Plan) -> Result<(), String> {
        let mut pieces: Vec<(usize, usize, Option<Node>)> = Vec::new();
        let mut placed = false;
        for ch in kids(n) {
            if ch.end_byte() <= plan.lo {
                pieces.push((ch.start_byte(), ch.end_byte(), Some(ch)));
            } else if ch.start_byte() >= plan.hi {
                if !placed {
                    pieces.push((plan.lo, plan.hi, None));
                    placed = true;
                }
                pieces.push((ch.start_byte(), ch.end_byte(), Some(ch)));
            } else {
                if ch.start_byte() < plan.lo || ch.end_byte() > plan.hi {
                    return Err(format!("a region of {} cuts the syntax node {}", plan.child.name, ch.kind()));
                }
                if !placed {
                    pieces.push((plan.lo, plan.hi, None));
                    placed = true;
                }
            }
        }
        if !placed {
            pieces.push((plan.lo, plan.hi, None));
        }
        // gaps between pieces
        let mut count = 0u64;
        let mut p = lo;
        for &(a, b, _) in &pieces {
            if a > p {
                count += 1;
            }
            count += 1;
            p = b;
        }
        if p < hi {
            count += 1;
        }
        self.header(kind as u64, FORM_BRANCH);
        put_num(&mut self.out, count);
        self.c.branches += 1;
        let mut pos = lo;
        let mut plan = Some(plan);
        for (a, b, ch) in pieces {
            if a > pos {
                self.gap(pos, a);
            }
            match ch {
                Some(node) => self.node(node, a, b, false)?,
                None => self.region_item(plan.take().expect("one region per node"))?,
            }
            pos = b;
        }
        if pos < hi {
            self.gap(pos, hi);
        }
        Ok(())
    }

    /// The region item: the child's blob (parsed under the child plugin) and the decoding map.
    fn region_item(&mut self, plan: Plan) -> Result<(), String> {
        let (blob, cc) = match &plan.decoded {
            None => export_region(plan.child, self.src, plan.lo, plan.hi)?,
            Some(d) => export_region(plan.child, d, 0, d.len())?,
        };
        self.c.errors += cc.errors;
        self.c.missing += cc.missing;
        self.c.regions += cc.regions;
        self.c.listing.extend(cc.listing);
        self.header(0, FORM_REGION);
        put_bytes(&mut self.out, plan.child.name.as_bytes());
        put_num(&mut self.out, plan.lo as u64);
        put_num(&mut self.out, plan.hi as u64);
        let mut map = Vec::new();
        put_map(&mut map, &plan.map);
        put_bytes(&mut self.out, &map);
        put_bytes(&mut self.out, &blob);
        self.c.nodes += 1;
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

fn encode_region(plugin: &'static Plugin, src: &[u8], lo: usize, hi: usize, v2: bool) -> Result<(Vec<u8>, Counts), String> {
    let language = match plugin.grammar {
        Grammar::Tree(make) => make(),
        Grammar::Native(g) => return g.encode(plugin, src, lo, hi),
    };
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
    put_num(&mut out, if v2 { 2 } else { 1 });
    put_bytes(&mut out, plugin.name.as_bytes());
    put_bytes(&mut out, plugin.crate_pin.as_bytes());
    put_num(&mut out, language.abi_version() as u64);
    put_num(&mut out, language.node_kind_count() as u64);
    put_num(&mut out, lo as u64);
    put_num(&mut out, (hi - lo) as u64);
    let mut e = Enc { plugin, src, out, c: Counts::default(), error_id, v2 };
    e.node(tree.root_node(), lo, hi, true)?;
    Ok((e.out, e.c))
}

/// Parse `src` restricted to the byte ranges `[lo, hi)` (a whole file is `0..len`) and encode it as an
/// NSYN blob. The blob's root covers exactly `[lo, hi)`; offsets stay absolute in the host file.
/// A file with regions is encoded twice: the first pass counts the regions, the second, NSYN v2, holds them.
pub fn export_region(plugin: &'static Plugin, src: &[u8], lo: usize, hi: usize) -> Result<(Vec<u8>, Counts), String> {
    if lo > hi || hi > src.len() {
        return Err(format!("region {}..{} outside the file of {} bytes", lo, hi, src.len()));
    }
    let (blob, c) = encode_region(plugin, src, lo, hi, false)?;
    if c.regions == 0 {
        return Ok((blob, c));
    }
    encode_region(plugin, src, lo, hi, true)
}

/// Whole-file export.
pub fn export(plugin: &'static Plugin, src: &[u8]) -> Result<(Vec<u8>, Counts), String> {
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
    v2: bool,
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
        let shift = if self.v2 { 3 } else { 2 };
        let (form, _kind) = (header & ((1 << shift) - 1), header >> shift);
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
            FORM_REGION if self.v2 => {
                let _plugin = self.bytes()?;
                let lo = self.num()? as usize;
                let hi = self.num()? as usize;
                let map = decode_map(self.bytes()?)?;
                let child = decode(self.bytes()?)?;
                let host = apply_map(&map, &child.text)?;
                if host.len() != hi.checked_sub(lo).ok_or("region ends before it starts")? {
                    return Err(format!("region {lo}..{hi} prints {} bytes", host.len()));
                }
                text.extend_from_slice(&host);
            }
            _ => return Err(format!("form {form} is not in this NSYN version")),
        }
        Ok(())
    }
}

/// The host bytes of a decoded text under a decoding map; the map must cover the text exactly.
pub fn apply_map(map: &[Seg], decoded: &[u8]) -> Result<Vec<u8>, String> {
    let mut out = Vec::new();
    let mut p = 0usize;
    for s in map {
        match s {
            Seg::Plain(n) => {
                let part = decoded.get(p..p + n).ok_or("decoding map runs past the decoded text")?;
                out.extend_from_slice(part);
                p += n;
            }
            Seg::Esc(d, host) => {
                if p + d > decoded.len() {
                    return Err("decoding map runs past the decoded text".into());
                }
                out.extend_from_slice(host);
                p += d;
            }
        }
    }
    if p != decoded.len() {
        return Err("decoding map does not cover the decoded text".into());
    }
    Ok(out)
}

fn decode_map(b: &[u8]) -> Result<Vec<Seg>, String> {
    let mut d = Dec { b, i: 0, v2: true };
    let n = d.num()?;
    let mut segs = Vec::new();
    for _ in 0..n {
        match d.num()? {
            0 => segs.push(Seg::Plain(d.num()? as usize)),
            1 => {
                let dl = d.num()? as usize;
                segs.push(Seg::Esc(dl, d.bytes()?.to_vec()));
            }
            t => return Err(format!("decoding map segment {t} is unknown")),
        }
    }
    if d.i != b.len() {
        return Err("trailing bytes after the decoding map".into());
    }
    Ok(segs)
}

/// Decode an NSYN blob and print it.
pub fn decode(b: &[u8]) -> Result<Decoded, String> {
    if b.get(0..4) != Some(b"NSYN") {
        return Err("not an NSYN blob".into());
    }
    let mut d = Dec { b, i: 4, v2: false };
    let v = d.num()?;
    if v != 1 && v != 2 {
        return Err("unsupported NSYN version".into());
    }
    d.v2 = v == 2;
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

fn description(p: &Plugin) -> String {
    let (abi, kinds) = match p.grammar {
        Grammar::Tree(make) => {
            let l = make();
            (l.abi_version(), l.node_kind_count())
        }
        Grammar::Native(g) => (embedded::ABI, g.kinds().len()),
    };
    let langs: Vec<String> = p
        .languages
        .iter()
        .map(|(n, e)| format!("{{\"language\":\"{}\",\"extensions\":{:?}}}", n, e))
        .collect();
    format!(
        "{{\"plugin\":\"{}\",\"pin\":\"{}\",\"abi\":{},\"nodeKinds\":{},\"languages\":[{}]}}",
        p.name,
        p.crate_pin,
        abi,
        kinds,
        langs.join(",")
    )
}

fn kind_table(plugin: &Plugin) -> String {
    let l = match plugin.grammar {
        Grammar::Tree(make) => make(),
        Grammar::Native(g) => return g.kinds().iter().enumerate()
            .map(|(i, k)| format!("{i}\t1\t{k}\n")).collect(),
    };
    let mut s = String::new();
    for id in 0..l.node_kind_count() as u16 {
        let k = l.node_kind_for_id(id).unwrap_or("");
        s.push_str(&format!("{}	{}	{}\n", id, if l.node_kind_is_named(id) { 1 } else { 0 }, k));
    }
    s
}

fn main() {
    // `--telemetry=PATH [--telemetry-run=ID]` (WG-6711): taken out of the arguments before the command reads them
    let args: Vec<String> = tel::init(std::env::args().skip(1).collect());
    let root = tel::begin(&format!("nsyn.{}", args.first().map(String::as_str).unwrap_or("")));
    let code = run(&args);
    tel::end(root);
    tel::finish();
    std::process::exit(code);
}

fn run(args: &[String]) -> i32 {
    let cmd = args.first().map(String::as_str).unwrap_or("");
    let rest = &args[1.min(args.len())..];
    let base = PathBuf::from(arg_value(rest, "--base").unwrap_or_else(|| ".".into()));
    match cmd {
        "--clang-raw" if rest.len() == 1 => {
            if let Err(e) = clang::run(Path::new(&rest[0])) {
                eprintln!("{e}");
                return 1;
            }
        }
        "serve" => {
            if let Err(e) = serve::run() {
                eprintln!("nsyn-export: {e}");
                return 1;
            }
        }
        "describe" => {
            for p in PLUGINS {
                println!("{}", description(p));
            }
        }
        "kinds" => {
            // the grammar's node-kind table: code, named (1) or anonymous (0), name; one row per line, tab separated
            // With --out-dir, write either the requested grammars or the entire registry.
            let table = |name: &str| -> String {
                kind_table(plugin_by_name(name).unwrap_or_else(|| panic!("no plugin {name}")))
            };
            match arg_value(rest, "--out-dir") {
                Some(dir) => {
                    let mut names: Vec<&str> =
                        rest.windows(2).filter(|w| w[0] == "--grammar").map(|w| w[1].as_str()).collect();
                    if rest.iter().any(|arg| arg == "--all") {
                        assert!(names.is_empty(), "choose either --all or --grammar");
                        names.extend(PLUGINS.iter().map(|plugin| plugin.name));
                    }
                    assert!(!names.is_empty(), "--all or --grammar");
                    for name in names {
                        fs::write(Path::new(&dir).join(format!("{name}.tsv")), table(name)).expect("write kinds");
                    }
                }
                None => print!("{}", table(&arg_value(rest, "--grammar").expect("--grammar"))),
            }
        }
        "tree" => {
            // a debugging dump of one file's tree: depth, kind, byte range (named nodes only unless --all)
            let name = arg_value(rest, "--grammar").expect("--grammar");
            let file = arg_value(rest, "--file").expect("--file");
            let plugin = plugin_by_name(&name).unwrap_or_else(|| panic!("no plugin {name}"));
            let src = fs::read(&file).expect("read");
            let language = match plugin.grammar {
                Grammar::Tree(make) => make(),
                Grammar::Native(g) => match g.dump(&src) {
                    Ok(()) => return 0,
                    Err(e) => { eprintln!("{e}"); return 1; }
                }
            };
            let mut parser = Parser::new();
            parser.set_language(&language).expect("language");
            let tree = parser.parse(&src, None).expect("parse");
            let all = rest.iter().any(|a| a == "--all");
            fn dump(n: Node, depth: usize, all: bool, src: &[u8]) {
                if all || n.is_named() {
                    let t = String::from_utf8_lossy(&src[n.start_byte()..n.end_byte()]);
                    let t: String = t.chars().take(40).collect::<String>().replace('\n', "\\n");
                    println!("{}{} {}..{} {:?}", "  ".repeat(depth), n.kind(), n.start_byte(), n.end_byte(), t);
                }
                let mut c = n.walk();
                for ch in n.children(&mut c) {
                    dump(ch, depth + 1, all, src);
                }
            }
            dump(tree.root_node(), 0, all, &src);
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
            let files = tel::stage("nsyn.list", || named_paths(rest, &base));
            tel::count("nsyn.files", files.len() as u64);
            let mut bundle = Vec::new();
            bundle.extend_from_slice(b"NSYB");
            put_num(&mut bundle, 1);
            put_num(&mut bundle, files.len() as u64);
            let mut failed = 0;
            let mut entries = 0u64;
            let mut refusals: Vec<String> = Vec::new();
            let all = tel::begin("nsyn.files");
            for (rel, path) in &files {
                let fspan = tel::begin("nsyn.file");
                tel::attr_str("path", rel);
                let src = tel::stage_quiet("nsyn.read", || fs::read(path).unwrap_or_else(|e| panic!("{}: {}", rel, e)));
                let plugin = claim(rel).expect("claimed");
                tel::attr_num("bytes", src.len() as u64);
                tel::attr_str("grammar", plugin.name);
                match tel::stage_quiet("nsyn.parse", || export(plugin, &src)) {
                    Ok((blob, c)) if c.errors == 0 && c.missing == 0 => {
                        tel::attr_num("tree_bytes", blob.len() as u64);
                        put_bytes(&mut bundle, rel.as_bytes());
                        put_bytes(&mut bundle, &blob);
                        entries += 1;
                    }
                    // a tree with ERROR or MISSING nodes is not trusted: the file is kept as exact bytes
                    Ok((_, c)) => {
                        tel::attr_str("refused", "parse-error");
                        tel::count(&format!("nsyn.refusal parse-error {}", plugin.name), 1);
                        refusals.push(format!("{}	{}	parse-error: {} ERROR, {} MISSING nodes", rel, plugin.name, c.errors, c.missing))
                    }
                    Err(e) => {
                        eprintln!("FAIL {}: {}", rel, e);
                        failed += 1;
                    }
                }
                tel::end(fspan);
            }
            tel::end(all);
            // the entry count sits after the version: rewrite it now that refusals are known
            let mut head = Vec::new();
            head.extend_from_slice(b"NSYB");
            put_num(&mut head, 1);
            put_num(&mut head, entries);
            let body_at = 4 + 1 + num_len(files.len() as u64);
            head.extend_from_slice(&bundle[body_at..]);
            let bundle = head;
            tel::stage("nsyn.write", || fs::write(&out, &bundle).expect("write bundle"));
            if let Some(r) = arg_value(rest, "--refusals") {
                fs::write(&r, refusals.iter().map(|l| format!("{l}
")).collect::<String>()).expect("write refusals");
            }
            println!("files {} bundled {} refused {} bundle-bytes {} failed {}", files.len(), entries, refusals.len(), bundle.len(), failed);
            if failed > 0 {
                return 1;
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
                        for l in &c.listing {
                            println!("{rel}	{l}");
                        }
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
    0
}
