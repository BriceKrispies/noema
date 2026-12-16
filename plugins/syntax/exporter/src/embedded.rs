//! Native NSYN region grammars. The operator dialect is the Prolog term
//! grammar of mechanical forms §2. Tags select syntax, never a proof or test
//! verdict. These parsers do not execute a host's files or load its operators.
use super::{put_bytes, put_num, Counts, Plugin, FORM_BRANCH, FORM_GAP, FORM_TOKEN};

pub const ABI: usize = 1;

#[derive(Clone, Copy)]
pub enum Grammar {
    Terms,
    Text,
    Commands,
    Table,
}

#[derive(Debug)]
struct Node {
    kind: &'static str,
    lo: usize,
    hi: usize,
    height: usize,
    children: Option<Vec<Node>>,
}

impl Node {
    fn token(kind: &'static str, lo: usize, hi: usize) -> Self {
        Self {
            kind,
            lo,
            hi,
            height: 1,
            children: None,
        }
    }
    fn branch(kind: &'static str, children: Vec<Self>) -> Self {
        let lo = children.first().unwrap().lo;
        let hi = children.last().unwrap().hi;
        Self {
            kind,
            lo,
            hi,
            height: 1 + children.iter().map(|c| c.height).max().unwrap_or(0),
            children: Some(children),
        }
    }
    fn root(kind: &'static str, len: usize, children: Vec<Self>) -> Self {
        Self {
            kind,
            lo: 0,
            hi: len,
            height: 1 + children.iter().map(|c| c.height).max().unwrap_or(0),
            children: Some(children),
        }
    }

    fn print(&self, depth: usize) {
        println!(
            "{}{} {}..{}",
            "  ".repeat(depth),
            self.kind,
            self.lo,
            self.hi
        );
        if let Some(children) = &self.children {
            for child in children {
                child.print(depth + 1);
            }
        }
    }
}

struct Encoder<'a> {
    source: &'a [u8],
    kinds: &'static [&'static str],
    data: Vec<u8>,
    counts: Counts,
}

impl Encoder<'_> {
    fn gap(&mut self, lo: usize, hi: usize) {
        if lo < hi {
            self.counts.nodes += 1;
            self.counts.gaps += 1;
            put_num(&mut self.data, FORM_GAP);
            put_bytes(&mut self.data, &self.source[lo..hi]);
        }
    }

    fn emit(&mut self, node: &Node) {
        let code = self.kinds.iter().position(|&k| k == node.kind).unwrap() as u64;
        self.counts.nodes += 1;
        let Some(children) = &node.children else {
            self.counts.tokens += 1;
            put_num(&mut self.data, (code << 2) | FORM_TOKEN);
            put_bytes(&mut self.data, &self.source[node.lo..node.hi]);
            return;
        };
        self.counts.branches += 1;
        put_num(&mut self.data, (code << 2) | FORM_BRANCH);
        let mut n = children.len();
        let mut pos = node.lo;
        for child in children {
            n += usize::from(pos < child.lo);
            pos = child.hi;
        }
        put_num(&mut self.data, (n + usize::from(pos < node.hi)) as u64);
        pos = node.lo;
        for child in children {
            self.gap(pos, child.lo);
            self.emit(child);
            pos = child.hi;
        }
        self.gap(pos, node.hi);
    }
}

impl Grammar {
    pub fn kinds(self) -> &'static [&'static str] {
        match self {
            Self::Terms => &[
                "clauses",
                "clause",
                "infix",
                "prefix",
                "call",
                "list",
                "group",
                "atom",
                "quoted_atom",
                "variable",
                "number",
                "string",
                "operator",
                "punctuation",
                "full_stop",
                "relative_atom",
            ],
            Self::Text => &["document", "line", "content", "lf", "crlf", "cr"],
            Self::Table => &[
                "table",
                "header",
                "delimiter",
                "row",
                "pipe",
                "cell",
                "align",
                "lf",
                "crlf",
            ],
            Self::Commands => &[
                "script",
                "line",
                "command",
                "verb",
                "argument",
                "word",
                "integer",
                "decimal",
                "hex_color",
                "string",
                "quote",
                "content",
                "escape",
                "comma",
                "equals",
                "comment",
                "hash_tail",
                "hash",
                "tail_text",
                "lf",
                "crlf",
                "qualified",
                "scope",
                "dot",
                "slash",
                "scheme_separator",
                "wildcard",
                "at",
                "marked_integer",
                "colon",
            ],
        }
    }

    fn parse(self, src: &[u8]) -> Result<Node, String> {
        let s = std::str::from_utf8(src)
            .map_err(|e| format!("invalid UTF-8 at byte {}", e.valid_up_to()))?;
        match self {
            Self::Terms => Parser::new(s)?.clauses(),
            Self::Commands => script(s),
            Self::Table => table(s),
            Self::Text => {
                let mut rows = Vec::new();
                let mut i = 0;
                while i < src.len() {
                    let mut fields = Vec::new();
                    let start = i;
                    while i < src.len() && !matches!(src[i], b'\r' | b'\n') {
                        i += 1;
                    }
                    if start < i {
                        fields.push(Node::token("content", start, i));
                    }
                    if i < src.len() {
                        let (kind, len) = if src[i] == b'\n' {
                            ("lf", 1)
                        } else if src.get(i + 1) == Some(&b'\n') {
                            ("crlf", 2)
                        } else {
                            ("cr", 1)
                        };
                        fields.push(Node::token(kind, i, i + len));
                        i += len;
                    }
                    rows.push(Node::branch("line", fields));
                }
                Ok(Node::root("document", src.len(), rows))
            }
        }
    }

    pub fn dump(self, src: &[u8]) -> Result<(), String> {
        self.parse(src)?.print(0);
        Ok(())
    }

    pub fn encode(
        self,
        plugin: &Plugin,
        src: &[u8],
        lo: usize,
        hi: usize,
    ) -> Result<(Vec<u8>, Counts), String> {
        let source = &src[lo..hi];
        let tree = self
            .parse(source)
            .map_err(|e| format!("{} {lo}..{hi}: {e}", plugin.name))?;
        let mut data = b"NSYN".to_vec();
        put_num(&mut data, 1);
        put_bytes(&mut data, plugin.name.as_bytes());
        put_bytes(&mut data, plugin.crate_pin.as_bytes());
        put_num(&mut data, ABI as u64);
        put_num(&mut data, self.kinds().len() as u64);
        put_num(&mut data, lo as u64);
        put_num(&mut data, source.len() as u64);
        let mut encoder = Encoder {
            source,
            kinds: self.kinds(),
            data,
            counts: Counts::default(),
        };
        encoder.emit(&tree);
        Ok((encoder.data, encoder.counts))
    }
}

/// A single GFM table with explicit outer pipes. GFM permits extra cells
/// and empty cells, including two adjacent unescaped pipes in code spans.
/// The reference parser establishes the table and its column alignments.
/// The concrete tree additionally owns *all* source cells, even excess ones
/// that CommonMark's reader does not display.
fn table(src: &str) -> Result<Node, String> {
    use pulldown_cmark::{Alignment, Event, Options, Parser as Markdown, Tag, TagEnd};
    let mut events = Markdown::new_ext(src, Options::ENABLE_TABLES).into_offset_iter();
    let Some((Event::Start(Tag::Table(alignments)), span)) = events.next() else {
        return Err("expected a GFM table".into());
    };
    if span.start != 0 || !src[span.end..].trim().is_empty() {
        return Err("table does not cover its region".into());
    }
    let mut closed = false;
    for (event, _) in events {
        if closed {
            return Err("non-table content in table region".into());
        }
        match event {
            Event::End(TagEnd::Table) => closed = true,
            Event::Html(_)
            | Event::InlineHtml(_)
            | Event::Start(Tag::CodeBlock(_) | Tag::Table(_)) => {
                return Err("embedded markup in table requires its own grammar".into())
            }
            _ => (),
        }
    }
    if !closed {
        return Err("unterminated GFM table".into());
    }
    let mut rows = Vec::new();
    let mut start = 0;
    for (index, line) in src.split_inclusive('\n').enumerate() {
        let raw = line.trim_end_matches(['\r', '\n']).as_bytes();
        if raw.first() != Some(&b'|') || raw.last() != Some(&b'|') {
            return Err(format!("expected outer pipes at row {}", index + 1));
        }
        let mut fields = vec![Node::token("pipe", start, start + 1)];
        let mut from = 1;
        let mut columns = 0;
        let mut backslashes = 0;
        for (i, &c) in raw.iter().enumerate().skip(1) {
            if c == b'|' && backslashes % 2 == 0 {
                if index == 1 {
                    let cell = line[from..i].trim();
                    let align = match (cell.starts_with(':'), cell.ends_with(':')) {
                        (false, false) => Alignment::None,
                        (true, false) => Alignment::Left,
                        (false, true) => Alignment::Right,
                        (true, true) => Alignment::Center,
                    };
                    let dashes = cell.trim_start_matches(':').trim_end_matches(':');
                    if dashes.is_empty()
                        || !dashes.bytes().all(|b| b == b'-')
                        || alignments.get(columns) != Some(&align)
                    {
                        return Err("GFM column alignments disagree".into());
                    }
                }
                let kind = if index == 1 { "align" } else { "cell" };
                fields.push(Node::token(kind, start + from, start + i));
                fields.push(Node::token("pipe", start + i, start + i + 1));
                from = i + 1;
                columns += 1;
            }
            backslashes = if c == b'\\' { backslashes + 1 } else { 0 };
        }
        if from != raw.len() || (index < 2 && columns != alignments.len()) {
            return Err("GFM column count or trailing delimiter mismatch".into());
        }
        if line.len() != raw.len() {
            let ending = if line.ends_with("\r\n") { "crlf" } else { "lf" };
            fields.push(Node::token(ending, start + raw.len(), start + line.len()));
        }
        let kind = match index {
            0 => "header",
            1 => "delimiter",
            _ => "row",
        };
        rows.push(Node::branch(kind, fields));
        start += line.len();
    }
    if rows.len() < 2 {
        return Err("missing GFM delimiter row".into());
    }
    Ok(Node::root("table", src.len(), rows))
}

// One physical line, with absolute byte positions in the NSYN region.
// Argument tokens remain separate from the consumer's interpretation.
// A command may use its entire tail as a value, including spaces or '#'.
struct CommandLine<'a> {
    b: &'a [u8],
    i: usize,
}

impl CommandLine<'_> {
    fn peek(&self) -> Option<u8> {
        self.b.get(self.i).copied()
    }

    fn spaces(&mut self) -> bool {
        let start = self.i;
        while matches!(self.peek(), Some(b' ' | b'\t')) {
            self.i += 1;
        }
        self.i > start
    }

    fn word(&mut self, kind: &'static str) -> Result<Node, String> {
        let lo = self.i;
        if !matches!(self.peek(), Some(b'a'..=b'z' | b'A'..=b'Z' | b'_')) {
            return Err(format!("expected {kind} at byte {lo}"));
        }
        self.i += 1;
        while self
            .peek()
            .is_some_and(|c| c.is_ascii_alphanumeric() || c == b'_' || c == b'-')
        {
            self.i += 1;
        }
        Ok(Node::token(kind, lo, self.i))
    }

    fn digits(&mut self) -> Result<(), String> {
        let lo = self.i;
        while self.peek().is_some_and(|c| c.is_ascii_digit()) {
            self.i += 1;
        }
        if self.i == lo {
            return Err(format!("missing decimal digits at byte {lo}"));
        }
        Ok(())
    }

    // Fields are lexical compounds, not resolved paths, symbols or URLs.
    // Keep the separators and require a segment on each side.
    fn compound(&mut self) -> Result<Node, String> {
        let first = if self.b[self.i..].starts_with(b"*.") {
            self.i += 1;
            Node::token("wildcard", self.i - 1, self.i)
        } else {
            self.word("word")?
        };
        let mut parts = vec![first];
        loop {
            let remaining = &self.b[self.i..];
            let (kind, n) = if remaining.starts_with(b"::") {
                ("scope", 2)
            } else if parts.len() == 1 && remaining.starts_with(b"://") {
                ("scheme_separator", 3)
            } else if self.peek() == Some(b'.') {
                ("dot", 1)
            } else if self.peek() == Some(b'/') {
                ("slash", 1)
            } else {
                break;
            };
            parts.push(Node::token(kind, self.i, self.i + n));
            self.i += n;
            parts.push(self.word("word")?);
        }
        Ok(if parts.len() == 1 {
            parts.pop().unwrap()
        } else {
            Node::branch("qualified", parts)
        })
    }

    fn number(&mut self) -> Result<Node, String> {
        let lo = self.i;
        let mut kind = "integer";
        if matches!(self.peek(), Some(b'+' | b'-')) {
            self.i += 1;
        }
        self.digits()?;
        if self.peek() == Some(b'.') {
            kind = "decimal";
            self.i += 1;
            self.digits()?;
        }
        if matches!(self.peek(), Some(b'e' | b'E')) {
            kind = "decimal";
            self.i += 1;
            if matches!(self.peek(), Some(b'+' | b'-')) {
                self.i += 1;
            }
            self.digits()?;
        }
        Ok(Node::token(kind, lo, self.i))
    }

    fn string(&mut self, quote: u8) -> Result<Node, String> {
        let lo = self.i;
        let mut fields = vec![Node::token("quote", lo, lo + 1)];
        self.i += 1;
        let mut start = self.i;
        while let Some(c) = self.peek() {
            if c != quote && c != b'\\' {
                self.i += 1;
                continue;
            }
            if self.i > start {
                fields.push(Node::token("content", start, self.i));
            }
            if c == quote {
                fields.push(Node::token("quote", self.i, self.i + 1));
                self.i += 1;
                return Ok(Node::branch("string", fields));
            }
            let esc = self.i;
            self.i += 1;
            if !matches!(self.peek(), Some(b'"' | b'\'' | b'\\' | b't' | b'n' | b'r')) {
                return Err(format!("unsupported string escape at byte {esc}"));
            }
            self.i += 1;
            fields.push(Node::token("escape", esc, self.i));
            start = self.i;
        }
        Err(format!("unterminated string at byte {lo}"))
    }

    fn value(&mut self) -> Result<Node, String> {
        match self.peek() {
            Some(c @ (b'"' | b'\'')) => self.string(c),
            Some(b'#') => {
                let lo = self.i;
                self.i += 1;
                while self.peek().is_some_and(|c| c.is_ascii_hexdigit()) {
                    self.i += 1;
                }
                if !matches!(self.i - lo, 7 | 9) {
                    return Err(format!("expected #RRGGBB or #RRGGBBAA at byte {lo}"));
                }
                Ok(Node::token("hex_color", lo, self.i))
            }
            Some(b'0'..=b'9' | b'-' | b'+') => self.number(),
            Some(b'@') => {
                let at = self.i;
                self.i += 1;
                self.digits()?;
                Ok(Node::branch(
                    "marked_integer",
                    vec![
                        Node::token("at", at, at + 1),
                        Node::token("integer", at + 1, self.i),
                    ],
                ))
            }
            _ => self.compound(),
        }
    }

    fn hash_marker(&self) -> bool {
        self.peek() == Some(b'#') && matches!(self.b.get(self.i + 1), None | Some(b' ' | b'\t'))
    }

    fn tail(&mut self, kind: &'static str) -> Node {
        let mut fields = vec![Node::token("hash", self.i, self.i + 1)];
        self.i += 1;
        if self.i < self.b.len() {
            fields.push(Node::token("tail_text", self.i, self.b.len()));
            self.i = self.b.len();
        }
        Node::branch(kind, fields)
    }

    fn parse(&mut self) -> Result<Vec<Node>, String> {
        self.spaces();
        if self.peek().is_none() {
            return Ok(vec![]);
        }
        if self.hash_marker() {
            return Ok(vec![self.tail("comment")]);
        }
        let mut fields = vec![self.word("verb")?];
        let mut spaced = self.spaces();
        while self.peek().is_some() {
            if !spaced {
                return Err(format!("missing argument separator at byte {}", self.i));
            }
            if self.hash_marker() {
                return Ok(vec![
                    Node::branch("command", fields),
                    self.tail("hash_tail"),
                ]);
            }
            let value = self.value()?;
            let mut arg = vec![value];
            if matches!(arg[0].kind, "word" | "qualified") && self.peek() == Some(b'=') {
                arg.push(Node::token("equals", self.i, self.i + 1));
                self.i += 1;
                arg.push(self.value()?);
            } else if arg[0].kind == "word" && self.peek() == Some(b':') {
                arg.push(Node::token("colon", self.i, self.i + 1));
                self.i += 1;
            }
            fields.push(Node::branch("argument", arg));
            spaced = self.spaces();
            if self.peek() == Some(b',') {
                fields.push(Node::token("comma", self.i, self.i + 1));
                self.i += 1;
                self.spaces();
                if self.peek().is_none() || self.hash_marker() {
                    return Err(format!("missing argument after comma at byte {}", self.i));
                }
                spaced = true;
            }
        }
        Ok(vec![Node::branch("command", fields)])
    }
}

fn script(src: &str) -> Result<Node, String> {
    let b = src.as_bytes();
    let mut lines = Vec::new();
    let mut lo = 0;
    for (index, raw) in src.split_inclusive('\n').enumerate() {
        let hi = lo + raw.len();
        let (end, ending) = if raw.ends_with("\r\n") {
            (hi - 2, "crlf")
        } else if raw.ends_with('\n') {
            (hi - 1, "lf")
        } else {
            (hi, "")
        };
        if let Some(offset) = b[lo..end]
            .iter()
            .position(|c| c.is_ascii_control() && *c != b'\t')
        {
            return Err(format!(
                "line {}: unsupported control at byte {}",
                index + 1,
                lo + offset
            ));
        }
        let mut fields = CommandLine {
            b: &b[..end],
            i: lo,
        }
        .parse()
        .map_err(|e| format!("line {}: {e}", index + 1))?;
        if end < hi {
            fields.push(Node::token(ending, end, hi));
        }
        let mut line = Node::root("line", hi, fields);
        line.lo = lo;
        lines.push(line);
        lo = hi;
    }
    Ok(Node::root("script", src.len(), lines))
}

#[derive(Clone, Copy)]
struct Token<'a> {
    kind: &'static str,
    text: &'a str,
    at: usize,
}

impl Token<'_> {
    fn node(self) -> Node {
        Node::token(self.kind, self.at, self.at + self.text.len())
    }

    // Priority and allowed priorities on the left and right, respectively.
    fn infix(self) -> Option<(u16, u16, u16)> {
        let (p, left, right) = match self.text {
            ":=" => (1200, false, false),
            ";" => (1100, false, true),
            "::" => (1099, false, false),
            "|" => (1090, false, true),
            "->" => (1050, false, true),
            "," => (1000, false, true),
            "=>" => (995, false, false),
            "or" => (740, true, false),
            "&" => (730, false, true),
            "and" => (720, true, false),
            "is" | "==" | "\\==" | "<" | "=<" | ">" | ">=" | "~~" => (700, false, false),
            "+" | "-" | "/\\" | "\\/" | "xor" => (500, true, false),
            "*" | "/" | "rem" | "<<" | ">>" => (400, true, false),
            ":" => (200, false, true),
            "@" => (100, false, false),
            _ => return None,
        };
        Some((p, p - u16::from(!left), p - u16::from(!right)))
    }
}

fn lex(s: &str) -> Result<Vec<Token<'_>>, String> {
    let b = s.as_bytes();
    let word = |c: &u8| c.is_ascii_alphanumeric() || *c == b'_';
    let sym = |c: &u8| b"+-*/\\^<>=~:?@#&;".contains(c);
    let mut tokens = Vec::new();
    let mut i = 0;
    while i < b.len() {
        let start = i;
        let relative = b[i] == b'$';
        if relative {
            i += 1;
            if !b.get(i).is_some_and(word) && b.get(i) != Some(&b'\'') {
                return Err(format!("expected an atom after '$' at byte {i}"));
            }
        }
        let c = b[i];
        i += 1;
        let kind = match c {
            _ if relative && word(&c) => {
                while b.get(i).is_some_and(word)
                    || (b.get(i) == Some(&b'.') && b.get(i + 1).is_some_and(word))
                {
                    i += 1;
                }
                "relative_atom"
            }
            b'"' | b'\'' => {
                loop {
                    let Some(&ch) = b.get(i) else {
                        return Err(format!("unterminated quote at byte {start}"));
                    };
                    i += 1;
                    if ch == c {
                        break;
                    }
                    if ch == b'\\' {
                        i += 1;
                    }
                }
                if relative {
                    "relative_atom"
                } else if c == b'"' {
                    "string"
                } else if b.get(start + 1) == Some(&b'$') {
                    return Err(format!("reserved atom at byte {start}"));
                } else {
                    "quoted_atom"
                }
            }
            b'0' if b.get(i) == Some(&b'x') => {
                i += 1;
                if !b.get(i).is_some_and(u8::is_ascii_hexdigit) {
                    return Err(format!("missing hexadecimal digits at byte {i}"));
                }
                while b.get(i).is_some_and(u8::is_ascii_hexdigit) {
                    i += 1;
                }
                "number"
            }
            b'0'..=b'9' => {
                while b.get(i).is_some_and(u8::is_ascii_digit) {
                    i += 1;
                }
                if b.get(i) == Some(&b'.') && b.get(i + 1).is_some_and(u8::is_ascii_digit) {
                    i += 1;
                    while b.get(i).is_some_and(u8::is_ascii_digit) {
                        i += 1;
                    }
                }
                if matches!(b.get(i), Some(b'e' | b'E')) {
                    i += 1;
                    if matches!(b.get(i), Some(b'+' | b'-')) {
                        i += 1;
                    }
                    if !b.get(i).is_some_and(u8::is_ascii_digit) {
                        return Err(format!("missing exponent at byte {i}"));
                    }
                    while b.get(i).is_some_and(u8::is_ascii_digit) {
                        i += 1;
                    }
                }
                "number"
            }
            _ if word(&c) => {
                while b.get(i).is_some_and(word) {
                    i += 1;
                }
                if c.is_ascii_lowercase() {
                    while b.get(i) == Some(&b'.') && b.get(i + 1).is_some_and(word) {
                        i += 1;
                        while b.get(i).is_some_and(word) {
                            i += 1;
                        }
                    }
                    "atom"
                } else {
                    "variable"
                }
            }
            b'(' | b')' | b'[' | b']' | b',' | b'|' => "punctuation",
            b'.' if i == b.len() || s[i..].starts_with(char::is_whitespace) => "full_stop",
            _ if sym(&c) => {
                while b.get(i).is_some_and(sym) {
                    i += 1;
                }
                "operator"
            }
            _ => {
                let ch = s[start..].chars().next().unwrap();
                if !ch.is_whitespace() {
                    return Err(format!("unexpected {ch:?} at byte {start}"));
                }
                i = start + ch.len_utf8();
                continue;
            }
        };
        tokens.push(Token {
            kind,
            text: &s[start..i],
            at: start,
        });
    }
    tokens.push(Token {
        kind: "end",
        text: "",
        at: b.len(),
    });
    Ok(tokens)
}

struct Parser<'a> {
    tokens: Vec<Token<'a>>,
    i: usize,
}

impl<'a> Parser<'a> {
    fn new(src: &'a str) -> Result<Self, String> {
        Ok(Self {
            tokens: lex(src)?,
            i: 0,
        })
    }
    fn peek(&self) -> Token<'a> {
        self.tokens[self.i]
    }
    fn take(&mut self) -> Token<'a> {
        let t = self.peek();
        self.i += 1;
        t
    }
    fn expect(&mut self, s: &str) -> Result<Node, String> {
        let t = self.peek();
        if t.text != s {
            return Err(format!("expected {s:?} at byte {}", t.at));
        }
        Ok(self.take().node())
    }
    fn clauses(&mut self) -> Result<Node, String> {
        let mut out = Vec::new();
        while self.peek().kind != "end" {
            let term = self.term(1200, 0)?;
            out.push(Node::branch("clause", vec![term, self.expect(".")?]));
        }
        Ok(Node::root("clauses", self.peek().at, out))
    }
    fn args(&mut self, children: &mut Vec<Node>, close: &str, depth: usize) -> Result<(), String> {
        if self.peek().text != close {
            loop {
                children.push(self.term(999, depth)?);
                if self.peek().text != "," {
                    break;
                }
                children.push(self.take().node());
            }
        }
        children.push(self.expect(close)?);
        Ok(())
    }
    fn primary(&mut self, depth: usize) -> Result<(Node, u16), String> {
        let mut tok = self.take();
        if tok.kind == "variable" && self.peek().text == "(" {
            tok.kind = "atom";
        }
        match tok.kind {
            "number" | "string" | "variable" => Ok((tok.node(), 0)),
            "quoted_atom" | "atom" | "relative_atom" if self.peek().text == "(" => {
                let mut children = vec![tok.node(), self.take().node()];
                self.args(&mut children, ")", depth)?;
                Ok((Node::branch("call", children), 0))
            }
            "atom" | "quoted_atom" | "relative_atom" => {
                let next = self.peek();
                if matches!(
                    tok.text,
                    "type"
                        | "effect"
                        | "def"
                        | "contract"
                        | "property"
                        | "note"
                        | "command"
                        | "module"
                        | "entity"
                ) && !matches!(next.kind, "end" | "punctuation" | "full_stop")
                    && next.infix().is_none()
                {
                    Ok((
                        Node::branch("prefix", vec![tok.node(), self.term(1149, depth)?]),
                        1150,
                    ))
                } else {
                    Ok((tok.node(), 0))
                }
            }
            _ => match tok.text {
                "-" | "\\" | "\\+" => {
                    let p = if tok.text == "\\+" { 900 } else { 200 };
                    Ok((
                        Node::branch("prefix", vec![tok.node(), self.term(p, depth)?]),
                        p,
                    ))
                }
                "(" => {
                    let expr = self.term(1200, depth)?;
                    Ok((
                        Node::branch("group", vec![tok.node(), expr, self.expect(")")?]),
                        0,
                    ))
                }
                "[" => {
                    let mut children = vec![tok.node()];
                    self.args(&mut children, "]", depth)?;
                    Ok((Node::branch("list", children), 0))
                }
                _ => Err(format!("expected a term at byte {}", tok.at)),
            },
        }
    }
    fn term(&mut self, max: u16, depth: usize) -> Result<Node, String> {
        if depth >= 128 {
            return Err(format!("nesting limit at byte {}", self.peek().at));
        }
        let (mut expr, mut lp) = self.primary(depth + 1)?;
        while let Some((p, left, right)) = self.peek().infix() {
            if p > max || lp > left {
                break;
            }
            let op = self.take().node();
            let rhs = self.term(right, depth + 1)?;
            expr = Node::branch("infix", vec![expr, op, rhs]);
            // A long left-associative chain is shallow for the precedence
            // parser but deep for the writer and readback decoder.
            if expr.height > 256 {
                return Err(format!("operator tree limit at byte {}", expr.lo));
            }
            lp = p;
        }
        Ok(expr)
    }
}
