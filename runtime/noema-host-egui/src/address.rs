//! Semantic element addresses (WG-6968, `docs/design/ui-addressing.md`): canonical addresses, selectors, their
//! resolution against the addressed nodes of one frame, and the view dump, version 2, that carries those nodes.
//!
//! * A **canonical address** is a path of names and keys (`layers/layer#12/visibility`, `recent/file#'a/b.png'`).  It is
//!   parsed with the grammar of section 3.2, never split on `/`, because a text key may hold a `/`.
//! * A **selector** is a query that resolves to exactly one canonical address, or fails (`Absent`, `Ambiguous`,
//!   `Covered`, `Unreachable`).  `resolve_all` returns every match, in tree order, for counts, orders and absence.
//! * The **dump** (section 7.1) is tab-separated: header lines (no tab), then one line per addressed node in tree order,
//!   then unnamed texts as `<scope>/~text`.  Strings use `escape_default`; inside the extra column a space is written
//!   `\u{20}` so that `key=value` pairs split on spaces.
//!
//! Host-generated segments start with `~` (owner decision Q15): `~more`, `~option#3`.  `~text` and `~fault` are
//! dump-only lines, never addresses.  Nothing here knows an application.

use std::collections::HashMap;
use std::fmt;

// ---------------------------------------------------------------------------------------------------------------
// Names, keys and canonical addresses

/// The longest name the grammar allows.
pub const NAME_MAX: usize = 48;
/// The host-generated segment names (Q15): programs may use every plain name.
pub const HOST_NAMES: [&str; 2] = ["~more", "~option"];
/// Dump-only pseudo segments: they mark where an unnamed text or a fault box was found, and are never addresses.
pub const DUMP_ONLY: [&str; 2] = ["~text", "~fault"];

/// The key of a segment.
#[derive(Clone, Debug, Default, PartialEq, Eq, Hash, PartialOrd, Ord)]
pub enum Key {
    #[default]
    None,
    Num(u64),
    Text(String),
}

/// One segment: a name and an optional key.
#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub struct Seg {
    pub name: String,
    pub key: Key,
}

/// Why a canonical address, a name, a key or a selector is malformed.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ParseError {
    /// byte offset in the input where the error was found
    pub at: usize,
    pub what: String,
}

impl fmt::Display for ParseError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "malformed at byte {}: {}", self.at, self.what)
    }
}

fn err<T>(at: usize, what: impl Into<String>) -> Result<T, ParseError> {
    Err(ParseError { at, what: what.into() })
}

/// Whether `s` is a program name: lower-case ASCII kebab (`a..z` first, then `a..z`, digits, `-`), 1 to 48 characters.
pub fn is_name(s: &str) -> bool {
    let b = s.as_bytes();
    !b.is_empty() && b.len() <= NAME_MAX && b[0].is_ascii_lowercase() && b.iter().all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || *c == b'-')
}

/// Why a text key is refused in a frame (`refused:ui.address.key-form`): empty, or holding a control character.
pub fn key_text_problem(s: &str) -> Option<&'static str> {
    if s.is_empty() {
        Some("a text key is empty")
    } else if s.chars().any(char::is_control) {
        Some("a text key holds a control character")
    } else {
        None
    }
}

impl fmt::Display for Key {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Key::None => Ok(()),
            Key::Num(n) => write!(f, "#{n}"),
            Key::Text(t) => write!(f, "#'{}'", t.replace('\'', "''")),
        }
    }
}

impl fmt::Display for Seg {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{}{}", self.name, self.key)
    }
}

/// A key as one space-free word of a transcript (`#3`, `#'a\u{20}b'`): its canonical text with spaces written `\u{20}`.
pub fn format_key(k: &Key) -> String {
    k.to_string().replace(' ', "\\u{20}")
}

/// The canonical text of a path of segments.
pub fn format_path(segs: &[Seg]) -> String {
    let mut out = String::new();
    for (i, s) in segs.iter().enumerate() {
        if i > 0 {
            out.push('/');
        }
        out.push_str(&s.to_string());
    }
    out
}

/// A character reader over the input with byte offsets.
struct Cur<'a> {
    s: &'a str,
    i: usize,
}

impl<'a> Cur<'a> {
    fn peek(&self) -> Option<char> {
        self.s[self.i..].chars().next()
    }
    fn bump(&mut self) -> Option<char> {
        let c = self.peek()?;
        self.i += c.len_utf8();
        Some(c)
    }
    fn eat(&mut self, c: char) -> bool {
        if self.peek() == Some(c) {
            self.i += c.len_utf8();
            true
        } else {
            false
        }
    }
    fn done(&self) -> bool {
        self.i >= self.s.len()
    }
    /// a word of `a..z`, digits and `-` (possibly empty)
    fn word(&mut self) -> &'a str {
        let st = self.i;
        while let Some(c) = self.peek() {
            if c.is_ascii_lowercase() || c.is_ascii_digit() || c == '-' {
                self.i += 1;
            } else {
                break;
            }
        }
        &self.s[st..self.i]
    }
    /// a quoted text after the opening quote has been read; a doubled quote stands for one quote
    fn quoted(&mut self, open: usize) -> Result<String, ParseError> {
        let mut out = String::new();
        loop {
            match self.bump() {
                None => return err(open, "unterminated quote"),
                Some('\'') => {
                    if self.eat('\'') {
                        out.push('\'');
                    } else {
                        return Ok(out);
                    }
                }
                Some(c) => out.push(c),
            }
        }
    }
}

/// A segment name at the cursor: a program name, or `~` and a name (a host-generated or dump-only segment).
fn read_name(c: &mut Cur) -> Result<String, ParseError> {
    let st = c.i;
    let tilde = c.eat('~');
    let w = c.word();
    if !is_name(w) {
        return err(
            st,
            if w.is_empty() {
                "a name is expected".to_string()
            } else {
                format!("`{w}` is not a name (a..z first, then a..z, 0..9, -; at most 48)")
            },
        );
    }
    Ok(if tilde { format!("~{w}") } else { w.to_string() })
}

/// A key after `#`.
fn read_key(c: &mut Cur) -> Result<Key, ParseError> {
    let st = c.i;
    if c.eat('\'') {
        let t = c.quoted(st)?;
        if let Some(p) = key_text_problem(&t) {
            return err(st, p);
        }
        return Ok(Key::Text(t));
    }
    let mut digits = String::new();
    while let Some(d) = c.peek().filter(char::is_ascii_digit) {
        digits.push(d);
        c.bump();
    }
    if digits.is_empty() {
        return err(st, "a key is expected after #");
    }
    if digits.len() > 1 && digits.starts_with('0') {
        return err(st, "a number key has a leading zero");
    }
    match digits.parse::<u64>() {
        Ok(n) if digits.len() <= 20 => Ok(Key::Num(n)),
        _ => err(st, "a number key is larger than a u64"),
    }
}

/// Parse a canonical address: segments of a name and an optional key, separated by `/`; no roles, no filters, no `**`.
pub fn parse_canonical(s: &str) -> Result<Vec<Seg>, ParseError> {
    let mut c = Cur { s, i: 0 };
    let mut out = Vec::new();
    loop {
        let name = read_name(&mut c)?;
        let key = if c.eat('#') { read_key(&mut c)? } else { Key::None };
        out.push(Seg { name, key });
        if c.done() {
            return Ok(out);
        }
        if !c.eat('/') {
            return err(c.i, "`/` or the end is expected");
        }
        if c.done() {
            return err(c.i, "a segment is expected after `/`");
        }
    }
}

/// Split a line that starts with a canonical address: the address (parsed with the grammar, so a text key may hold
/// spaces and `/`) and the rest of the line after one space (empty at the end of the line).
pub fn split_canonical(s: &str) -> Result<(&str, &str), ParseError> {
    let mut c = Cur { s, i: 0 };
    loop {
        read_name(&mut c)?;
        if c.eat('#') {
            read_key(&mut c)?;
        }
        if c.done() {
            return Ok((s, ""));
        }
        if c.eat(' ') {
            return Ok((&s[..c.i - 1], &s[c.i..]));
        }
        if !c.eat('/') || c.done() {
            return err(c.i, "`/`, a space or the end is expected after a segment");
        }
    }
}

// ---------------------------------------------------------------------------------------------------------------
// Roles and states

/// The closed vocabulary of roles (section 3.4).  `Fault` appears only on dump-only fault lines.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum Role {
    Button,
    Toggle,
    Radio,
    Checkbox,
    Field,
    Number,
    Spin,
    Slider,
    Dropdown,
    Option,
    Tab,
    Menu,
    Item,
    Canvas,
    Image,
    Region,
    Panel,
    List,
    Row,
    Dialog,
    Popup,
    Toolbar,
    Group,
    Text,
    Fault,
}

impl Role {
    pub const ALL: [Role; 25] = [
        Role::Button,
        Role::Toggle,
        Role::Radio,
        Role::Checkbox,
        Role::Field,
        Role::Number,
        Role::Spin,
        Role::Slider,
        Role::Dropdown,
        Role::Option,
        Role::Tab,
        Role::Menu,
        Role::Item,
        Role::Canvas,
        Role::Image,
        Role::Region,
        Role::Panel,
        Role::List,
        Role::Row,
        Role::Dialog,
        Role::Popup,
        Role::Toolbar,
        Role::Group,
        Role::Text,
        Role::Fault,
    ];
    pub fn word(self) -> &'static str {
        match self {
            Role::Button => "button",
            Role::Toggle => "toggle",
            Role::Radio => "radio",
            Role::Checkbox => "checkbox",
            Role::Field => "field",
            Role::Number => "number",
            Role::Spin => "spin",
            Role::Slider => "slider",
            Role::Dropdown => "dropdown",
            Role::Option => "option",
            Role::Tab => "tab",
            Role::Menu => "menu",
            Role::Item => "item",
            Role::Canvas => "canvas",
            Role::Image => "image",
            Role::Region => "region",
            Role::Panel => "panel",
            Role::List => "list",
            Role::Row => "row",
            Role::Dialog => "dialog",
            Role::Popup => "popup",
            Role::Toolbar => "toolbar",
            Role::Group => "group",
            Role::Text => "text",
            Role::Fault => "fault",
        }
    }
    pub fn from_word(w: &str) -> Option<Role> {
        Role::ALL.iter().copied().find(|r| r.word() == w)
    }
}

impl fmt::Display for Role {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(self.word())
    }
}

/// The state flags of a node (section 7.2), as bits.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Hash)]
pub struct States(pub u16);

impl States {
    pub const WORDS: [&'static str; 9] = [
        "enabled",
        "selected",
        "checked",
        "focused",
        "expanded",
        "pressed",
        "hidden",
        "offscreen",
        "overflowed",
    ];
    pub const ENABLED: States = States(1);
    pub const SELECTED: States = States(1 << 1);
    pub const CHECKED: States = States(1 << 2);
    pub const FOCUSED: States = States(1 << 3);
    pub const EXPANDED: States = States(1 << 4);
    pub const PRESSED: States = States(1 << 5);
    pub const HIDDEN: States = States(1 << 6);
    pub const OFFSCREEN: States = States(1 << 7);
    pub const OVERFLOWED: States = States(1 << 8);
    /// the flags that depend on geometry or on the pointer, which the window-size check does not compare (5.3)
    pub const GEOMETRIC: States = States((1 << 3) | (1 << 4) | (1 << 5) | (1 << 7) | (1 << 8));

    pub fn flag(word: &str) -> Option<States> {
        States::WORDS.iter().position(|w| *w == word).map(|i| States(1 << i))
    }
    pub fn has(self, f: States) -> bool {
        self.0 & f.0 == f.0
    }
    pub fn with(self, f: States, on: bool) -> States {
        if on {
            States(self.0 | f.0)
        } else {
            States(self.0 & !f.0)
        }
    }
    pub fn without(self, f: States) -> States {
        States(self.0 & !f.0)
    }
}

impl fmt::Display for States {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        let ws: Vec<&str> = States::WORDS
            .iter()
            .enumerate()
            .filter(|(i, _)| self.0 & (1 << i) != 0)
            .map(|(_, w)| *w)
            .collect();
        if ws.is_empty() {
            f.write_str("-")
        } else {
            f.write_str(&ws.join(","))
        }
    }
}

// ---------------------------------------------------------------------------------------------------------------
// Selectors

/// One step of a selector.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum SStep {
    /// `**`: this node or any descendant
    Any,
    /// `[role:](name|*)[#key]{filter}`; `name` `None` is `*`, `key` `None` matches any key
    Step {
        role: Option<Role>,
        name: Option<String>,
        key: Option<Key>,
        filters: Vec<Filter>,
    },
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Attr {
    Label,
    Value,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Op {
    Exact,
    Prefix,
    Contains,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Filter {
    /// 1-based among the nodes matched so far
    Position(usize),
    Last,
    State {
        negated: bool,
        flag: States,
    },
    Match {
        attr: Attr,
        op: Op,
        text: String,
    },
}

/// A parsed selector.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Selector {
    pub steps: Vec<SStep>,
    /// the text it was parsed from (for the nearest addresses of `Absent`)
    pub text: String,
}

impl Selector {
    /// Parse a selector (section 3.2).  Whitespace is allowed only inside quotes.
    pub fn parse(s: &str) -> Result<Selector, ParseError> {
        if s.is_empty() {
            return err(0, "the selector is empty");
        }
        let mut c = Cur { s, i: 0 };
        let mut steps = Vec::new();
        loop {
            let st = c.i;
            if c.s[c.i..].starts_with("**") {
                c.i += 2;
                if matches!(steps.last(), Some(SStep::Any)) {
                    return err(st, "`**` may not follow `**`");
                }
                steps.push(SStep::Any);
            } else {
                steps.push(parse_step(&mut c)?);
            }
            if c.done() {
                return Ok(Selector { steps, text: s.to_string() });
            }
            if !c.eat('/') {
                return err(c.i, "`/`, `[`, `#` or the end is expected");
            }
            if c.done() {
                return err(c.i, "a step is expected after `/`");
            }
        }
    }

    /// The selector that matches only the node at this canonical address (and nodes of the same name with any key
    /// where the address's segment has no key).
    pub fn of_canonical(segs: &[Seg]) -> Selector {
        Selector {
            text: format_path(segs),
            steps: segs
                .iter()
                .map(|s| SStep::Step {
                    role: None,
                    name: Some(s.name.clone()),
                    key: if s.key == Key::None { None } else { Some(s.key.clone()) },
                    filters: vec![],
                })
                .collect(),
        }
    }
}

fn parse_step(c: &mut Cur) -> Result<SStep, ParseError> {
    let st = c.i;
    let mut role = None;
    let name: Option<String>;
    if c.eat('*') {
        name = None;
    } else if c.peek() == Some('~') {
        name = Some(read_name(c)?);
    } else {
        let w = c.word();
        if c.peek() == Some(':') {
            role = Some(Role::from_word(w).filter(|r| *r != Role::Fault).ok_or(ParseError {
                at: st,
                what: format!("`{w}` is not a role"),
            })?);
            c.bump();
            if c.eat('*') {
                name = None;
            } else {
                name = Some(read_name(c)?);
            }
        } else {
            c.i = st;
            name = Some(read_name(c)?);
        }
    }
    if let Some(n) = &name {
        if DUMP_ONLY.contains(&n.as_str()) {
            return err(st, format!("`{n}` marks a dump line, not an address"));
        }
    }
    let key = if c.eat('#') { Some(read_key(c)?) } else { None };
    let mut filters = Vec::new();
    while c.eat('[') {
        filters.push(parse_filter(c)?);
        if !c.eat(']') {
            return err(c.i, "`]` is expected");
        }
    }
    Ok(SStep::Step { role, name, key, filters })
}

fn parse_filter(c: &mut Cur) -> Result<Filter, ParseError> {
    let st = c.i;
    if c.peek().is_some_and(|d| d.is_ascii_digit()) {
        let mut digits = String::new();
        while let Some(d) = c.peek().filter(char::is_ascii_digit) {
            digits.push(d);
            c.bump();
        }
        return match digits.parse::<usize>() {
            Ok(n) if n >= 1 && !digits.starts_with('0') => Ok(Filter::Position(n)),
            _ => err(st, "a position is 1 or more, with no leading zero"),
        };
    }
    let negated = c.eat('!');
    let w = c.word();
    if !negated && w == "last" && c.peek() == Some(']') {
        return Ok(Filter::Last);
    }
    if !negated && (w == "label" || w == "value") && c.peek() != Some(']') {
        let attr = if w == "label" { Attr::Label } else { Attr::Value };
        let op = if c.eat('=') {
            Op::Exact
        } else if c.s[c.i..].starts_with("^=") {
            c.i += 2;
            Op::Prefix
        } else if c.s[c.i..].starts_with("*=") {
            c.i += 2;
            Op::Contains
        } else {
            return err(c.i, "`=`, `^=` or `*=` is expected");
        };
        let q = c.i;
        if !c.eat('\'') {
            return err(q, "a quoted text is expected");
        }
        let text = c.quoted(q)?;
        return Ok(Filter::Match { attr, op, text });
    }
    match States::flag(w) {
        Some(flag) => Ok(Filter::State { negated, flag }),
        None => err(st, format!("`{w}` is not a position, a state or a match")),
    }
}

// ---------------------------------------------------------------------------------------------------------------
// The addressed nodes of a frame

/// A rectangle in points.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Area {
    pub x: f32,
    pub y: f32,
    pub w: f32,
    pub h: f32,
}

impl Area {
    pub fn new(x: f32, y: f32, w: f32, h: f32) -> Area {
        Area { x, y, w, h }
    }
    pub fn is_empty(&self) -> bool {
        self.w <= 0.0 || self.h <= 0.0
    }
    pub fn contains(&self, px: f32, py: f32) -> bool {
        px >= self.x && py >= self.y && px < self.x + self.w && py < self.y + self.h
    }
    pub fn intersect(&self, o: &Area) -> Area {
        let x0 = self.x.max(o.x);
        let y0 = self.y.max(o.y);
        let x1 = (self.x + self.w).min(o.x + o.w);
        let y1 = (self.y + self.h).min(o.y + o.h);
        Area::new(x0, y0, (x1 - x0).max(0.0), (y1 - y0).max(0.0))
    }
    /// this rectangle minus `o`, as at most four rectangles (top, bottom, left, right bands)
    pub fn minus(&self, o: &Area) -> Vec<Area> {
        let i = self.intersect(o);
        if i.is_empty() {
            return vec![*self];
        }
        let mut out = Vec::new();
        let top = Area::new(self.x, self.y, self.w, i.y - self.y);
        let bottom = Area::new(self.x, i.y + i.h, self.w, self.y + self.h - (i.y + i.h));
        let left = Area::new(self.x, i.y, i.x - self.x, i.h);
        let right = Area::new(i.x + i.w, i.y, self.x + self.w - (i.x + i.w), i.h);
        for a in [top, bottom, left, right] {
            if !a.is_empty() {
                out.push(a);
            }
        }
        out
    }
}

impl fmt::Display for Area {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{} {} {} {}", self.x, self.y, self.w, self.h)
    }
}

/// The hit area of a node: the parts of its rectangle where a hit test returns it (at most four after reduction).
#[derive(Clone, Debug, PartialEq)]
pub enum Hit {
    /// the whole rectangle
    Whole,
    /// these parts of it
    Parts(Vec<Area>),
    /// no part: the node is covered by the node named
    Covered(String),
}

/// One line of the dump: an addressed node, or a dump-only `~text` or `~fault` line.
#[derive(Clone, Debug, PartialEq)]
pub struct Entry {
    pub address: String,
    pub role: Role,
    pub rect: Area,
    pub state: States,
    pub label: String,
    pub value: String,
    pub hit: Hit,
    /// the extra `key=value` pairs other than `hit`, in order
    pub extra: Vec<(String, String)>,
}

impl Entry {
    /// whether this line is a dump-only line (`~text`, `~fault`) rather than an addressed node
    pub fn is_pseudo(&self) -> bool {
        let last = self.address.rsplit('/').next().unwrap_or("");
        DUMP_ONLY.contains(&last)
    }
    pub fn extra(&self, k: &str) -> Option<&str> {
        self.extra.iter().find(|(a, _)| a == k).map(|(_, v)| v.as_str())
    }
    /// the hit rectangles, `[]` when covered or hidden
    pub fn hit_areas(&self) -> Vec<Area> {
        match &self.hit {
            Hit::Whole if self.rect.is_empty() => vec![],
            Hit::Whole => vec![self.rect],
            Hit::Parts(p) => p.clone(),
            Hit::Covered(_) => vec![],
        }
    }
}

/// A header line of the dump.
#[derive(Clone, Debug, PartialEq)]
pub struct Header {
    pub screen: (f32, f32),
    pub ppp: f32,
    pub theme: String,
    pub title: Option<String>,
    pub pointer: Option<(f32, f32)>,
    pub focus: Option<String>,
    pub busy: u32,
    /// `choice ADDR I B`: the `I`-th `Responsive` under `ADDR` chose branch `B`
    pub choices: Vec<(String, u32, u32)>,
    /// `bind CHORD [SCOPE]`: the application's declared key bindings (Q12)
    pub binds: Vec<(String, Option<String>)>,
}

impl Default for Header {
    fn default() -> Header {
        Header {
            screen: (0.0, 0.0),
            ppp: 1.0,
            theme: "dark".into(),
            title: None,
            pointer: None,
            focus: None,
            busy: 0,
            choices: vec![],
            binds: vec![],
        }
    }
}

/// The addressed nodes of one frame, in tree order, with the dump's headers.  Built by the host from a laid-out frame
/// or read back from a dump.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Table {
    pub header: Header,
    pub entries: Vec<Entry>,
}

/// What must happen before a resolved node can be clicked (section 6.3).
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum ReachStep {
    /// click this node (a closed menu title, a closed dropdown, a `~more` button)
    Click(String),
    /// hover this node (a closed `Sub` menu)
    Hover(String),
    /// wheel over this scrolled scope until the node is inside its viewport
    ScrollInto(String),
}

impl fmt::Display for ReachStep {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            ReachStep::Click(a) => write!(f, "click {a}"),
            ReachStep::Hover(a) => write!(f, "hover {a}"),
            ReachStep::ScrollInto(a) => write!(f, "scroll {a}"),
        }
    }
}

/// A resolved node: the line of the dump and what a driver needs to act on it.
#[derive(Clone, Debug, PartialEq)]
pub struct Resolved {
    pub entry: Entry,
    /// the hit rectangles (6.1); empty only for a hidden node that `reach` makes clickable
    pub hit: Vec<Area>,
    pub reach: Vec<ReachStep>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum ResolveError {
    /// no node matched; the three nearest canonical addresses by edit distance
    Absent { nearest: Vec<String> },
    /// more than one matched; all of them, in tree order
    Ambiguous(Vec<String>),
    /// the node is on screen but every part of it is covered by the node named
    Covered { address: String, by: String },
    /// the node is hidden or clipped and nothing the host knows makes it clickable
    Unreachable(String),
}

impl fmt::Display for ResolveError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            ResolveError::Absent { nearest } => write!(
                f,
                "absent: no node matches; nearest: {}",
                if nearest.is_empty() { "-".into() } else { nearest.join(", ") }
            ),
            ResolveError::Ambiguous(all) => write!(f, "ambiguous: {} nodes match: {}", all.len(), all.join(", ")),
            ResolveError::Covered { address, by } => write!(f, "covered: {address} is covered by {by}"),
            ResolveError::Unreachable(a) => write!(f, "unreachable: {a} cannot be made clickable"),
        }
    }
}

/// The tree of a table: each addressed entry's parent, found by parsing addresses (never by splitting on `/`).
struct Tree {
    /// parsed segments of each entry (`None` for a pseudo line or an address that does not parse)
    segs: Vec<Option<Vec<Seg>>>,
    /// children of each canonical address (`""` for the root), in tree order
    children: HashMap<String, Vec<usize>>,
    by_address: HashMap<String, usize>,
}

impl Table {
    fn tree(&self) -> Tree {
        let mut segs = Vec::with_capacity(self.entries.len());
        let mut children: HashMap<String, Vec<usize>> = HashMap::new();
        let mut by_address = HashMap::new();
        for (i, e) in self.entries.iter().enumerate() {
            let p = if e.is_pseudo() { None } else { parse_canonical(&e.address).ok() };
            if let Some(s) = &p {
                let parent = format_path(&s[..s.len() - 1]);
                children.entry(parent).or_default().push(i);
                by_address.entry(e.address.clone()).or_insert(i);
            }
            segs.push(p);
        }
        Tree { segs, children, by_address }
    }

    /// The entry at a canonical address.
    /// The node a pointer at `(x, y)` lands on: the last node in tree order whose hit area holds the point.
    pub fn hit_at(&self, x: f32, y: f32) -> Option<&Entry> {
        self.entries
            .iter()
            .rev()
            .find(|e| !e.is_pseudo() && takes_pointer(e.role) && e.hit_areas().iter().any(|a| a.contains(x, y)))
    }
    pub fn get(&self, address: &str) -> Option<&Entry> {
        self.entries.iter().find(|e| e.address == address)
    }

    /// Every entry the selector matches, in tree order (`resolve_all`).
    pub fn select(&self, sel: &Selector) -> Vec<&Entry> {
        let t = self.tree();
        self.select_in(&t, sel).into_iter().map(|i| &self.entries[i]).collect()
    }

    fn select_in(&self, t: &Tree, sel: &Selector) -> Vec<usize> {
        // `None` stands for the root (the empty path)
        let mut current: Vec<Option<usize>> = vec![None];
        for step in &sel.steps {
            match step {
                SStep::Any => {
                    let mut next = Vec::new();
                    for n in &current {
                        next.push(*n);
                        self.descendants(t, *n, &mut next);
                    }
                    dedupe_tree_order(&mut next);
                    current = next;
                }
                SStep::Step { role, name, key, filters } => {
                    let mut cand: Vec<usize> = Vec::new();
                    for n in &current {
                        let pa = match n {
                            None => String::new(),
                            Some(i) => self.entries[*i].address.clone(),
                        };
                        for &c in t.children.get(&pa).map(|v| v.as_slice()).unwrap_or(&[]) {
                            let seg = t.segs[c].as_ref().and_then(|s| s.last()).expect("addressed child");
                            let e = &self.entries[c];
                            if name.as_ref().is_some_and(|nm| *nm != seg.name) {
                                continue;
                            }
                            if key.as_ref().is_some_and(|k| *k != seg.key) {
                                continue;
                            }
                            if role.is_some_and(|r| r != e.role) {
                                continue;
                            }
                            cand.push(c);
                        }
                    }
                    cand.sort_unstable();
                    cand.dedup();
                    for f in filters {
                        cand = self.apply(f, cand);
                    }
                    current = cand.into_iter().map(Some).collect();
                }
            }
        }
        current.into_iter().flatten().collect()
    }

    fn descendants(&self, t: &Tree, n: Option<usize>, out: &mut Vec<Option<usize>>) {
        let pa = match n {
            None => String::new(),
            Some(i) => self.entries[i].address.clone(),
        };
        if let Some(cs) = t.children.get(&pa) {
            for &c in cs {
                out.push(Some(c));
                self.descendants(t, Some(c), out);
            }
        }
    }

    fn apply(&self, f: &Filter, cand: Vec<usize>) -> Vec<usize> {
        match f {
            Filter::Position(n) => cand.get(n - 1).map(|c| vec![*c]).unwrap_or_default(),
            Filter::Last => cand.last().map(|c| vec![*c]).unwrap_or_default(),
            Filter::State { negated, flag } => cand.into_iter().filter(|c| self.entries[*c].state.has(*flag) != *negated).collect(),
            Filter::Match { attr, op, text } => cand
                .into_iter()
                .filter(|c| {
                    let e = &self.entries[*c];
                    let v = match attr {
                        Attr::Label => &e.label,
                        Attr::Value => &e.value,
                    };
                    match op {
                        Op::Exact => v == text,
                        Op::Prefix => v.starts_with(text.as_str()),
                        Op::Contains => v.contains(text.as_str()),
                    }
                })
                .collect(),
        }
    }

    /// Resolve a selector to exactly one node of this frame (6.1).
    pub fn resolve(&self, sel: &Selector) -> Result<Resolved, ResolveError> {
        let t = self.tree();
        let found = self.select_in(&t, sel);
        match found.as_slice() {
            [] => Err(ResolveError::Absent {
                nearest: self.nearest(&t, &sel.text, 3),
            }),
            [one] => self.resolved(&t, *one),
            many => Err(ResolveError::Ambiguous(many.iter().map(|i| self.entries[*i].address.clone()).collect())),
        }
    }

    /// Every match, resolved, in tree order (`resolve_all`); nodes that cannot be acted on are still listed, with an
    /// empty hit area.
    pub fn resolve_all(&self, sel: &Selector) -> Vec<Resolved> {
        let t = self.tree();
        self.select_in(&t, sel)
            .into_iter()
            .map(|i| {
                self.resolved(&t, i).unwrap_or_else(|_| Resolved {
                    entry: self.entries[i].clone(),
                    hit: vec![],
                    reach: vec![],
                })
            })
            .collect()
    }

    fn resolved(&self, t: &Tree, i: usize) -> Result<Resolved, ResolveError> {
        let e = &self.entries[i];
        if let Hit::Covered(by) = &e.hit {
            return Err(ResolveError::Covered {
                address: e.address.clone(),
                by: by.clone(),
            });
        }
        let reach = self.reach(t, i)?;
        Ok(Resolved {
            entry: e.clone(),
            hit: e.hit_areas(),
            reach,
        })
    }

    /// The steps that make node `i` clickable (6.3), outermost first.
    fn reach(&self, t: &Tree, i: usize) -> Result<Vec<ReachStep>, ResolveError> {
        let e = &self.entries[i];
        let mut steps = Vec::new();
        if e.state.has(States::HIDDEN) || e.state.has(States::OVERFLOWED) {
            // the ancestors, outermost first
            let segs = t.segs[i].clone().unwrap_or_default();
            let mut opened = false;
            for n in 1..segs.len() {
                let a = format_path(&segs[..n]);
                let Some(&ai) = t.by_address.get(&a) else { continue };
                let anc = &self.entries[ai];
                if anc.state.has(States::EXPANDED) {
                    opened = true;
                    continue;
                }
                match anc.role {
                    Role::Menu if anc.state.has(States::HIDDEN) => {
                        steps.push(ReachStep::Hover(a));
                        opened = true;
                    }
                    Role::Menu | Role::Dropdown => {
                        steps.push(ReachStep::Click(a));
                        opened = true;
                    }
                    _ => {}
                }
            }
            if e.state.has(States::OVERFLOWED) {
                let parent = format_path(&segs[..segs.len().saturating_sub(1)]);
                let more = if parent.is_empty() {
                    "~more".to_string()
                } else {
                    format!("{parent}/~more")
                };
                steps.push(ReachStep::Click(more));
                opened = true;
            }
            if !opened {
                return Err(ResolveError::Unreachable(e.address.clone()));
            }
        }
        if e.state.has(States::OFFSCREEN) {
            steps.push(ReachStep::ScrollInto(e.address.clone()));
        }
        Ok(steps)
    }

    /// The `n` canonical addresses nearest to `text` by edit distance, in tree order among equals.
    fn nearest(&self, t: &Tree, text: &str, n: usize) -> Vec<String> {
        let mut scored: Vec<(usize, usize)> = (0..self.entries.len())
            .filter(|i| t.segs[*i].is_some())
            .map(|i| (edit_distance(text, &self.entries[i].address), i))
            .collect();
        scored.sort();
        scored.into_iter().take(n).map(|(_, i)| self.entries[i].address.clone()).collect()
    }

    /// Every canonical address that two addressed entries share (the frame refusal `refused:ui.address.duplicate`).
    pub fn duplicates(&self) -> Vec<String> {
        let mut seen: HashMap<&str, usize> = HashMap::new();
        let mut out = Vec::new();
        for e in self.entries.iter().filter(|e| !e.is_pseudo()) {
            let n = seen.entry(e.address.as_str()).or_default();
            *n += 1;
            if *n == 2 {
                out.push(e.address.clone());
            }
        }
        out
    }
}

fn dedupe_tree_order(v: &mut Vec<Option<usize>>) {
    v.sort_unstable_by_key(|n| n.map(|i| i + 1).unwrap_or(0));
    v.dedup();
}

/// Levenshtein distance over characters.
pub fn edit_distance(a: &str, b: &str) -> usize {
    let a: Vec<char> = a.chars().collect();
    let b: Vec<char> = b.chars().collect();
    let mut prev: Vec<usize> = (0..=b.len()).collect();
    for (i, ca) in a.iter().enumerate() {
        let mut cur = vec![i + 1; b.len() + 1];
        for (j, cb) in b.iter().enumerate() {
            cur[j + 1] = (prev[j] + usize::from(ca != cb)).min(prev[j + 1] + 1).min(cur[j] + 1);
        }
        prev = cur;
    }
    prev[b.len()]
}

/// An address in a form that is safe in a file name: every byte outside `a-z0-9-` written as `_XX` in hex (7.3).
pub fn file_safe(address: &str) -> String {
    let mut out = String::new();
    for b in address.bytes() {
        if b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'-' {
            out.push(b as char);
        } else {
            out.push_str(&format!("_{b:02X}"));
        }
    }
    out
}

// ---------------------------------------------------------------------------------------------------------------
// The dump, version 2

/// The escaped form of a text column: `escape_default`, `-` for an empty text, and a text that is exactly `-` as
/// `\u{2d}` so that it is not read as empty.
fn col(s: &str) -> String {
    if s.is_empty() {
        "-".into()
    } else if s == "-" {
        "\\u{2d}".into()
    } else {
        s.escape_default().to_string()
    }
}

fn uncol(s: &str) -> String {
    if s == "-" {
        String::new()
    } else {
        crate::trace::unescape(s)
    }
}

/// An extra value: as a column, with spaces written `\u{20}` so the pairs split on spaces.
fn extra_val(s: &str) -> String {
    col(s).replace(' ', "\\u{20}")
}

fn fnum(x: f32) -> String {
    format!("{x}")
}

impl Table {
    /// The dump, version 2 (7.1).
    pub fn write_dump(&self) -> String {
        let h = &self.header;
        let mut out = String::from("view 2\n");
        out.push_str(&format!("screen {} {}\n", fnum(h.screen.0), fnum(h.screen.1)));
        out.push_str(&format!("ppp {}\n", fnum(h.ppp)));
        out.push_str(&format!("theme {}\n", h.theme));
        out.push_str(&format!("title {}\n", h.title.as_deref().map(col).unwrap_or_else(|| "-".into())));
        match h.pointer {
            Some((x, y)) => out.push_str(&format!("pointer {} {}\n", fnum(x), fnum(y))),
            None => out.push_str("pointer -\n"),
        }
        out.push_str(&format!("focus {}\n", h.focus.as_deref().unwrap_or("-")));
        out.push_str(&format!("busy {}\n", h.busy));
        for (a, i, b) in &h.choices {
            out.push_str(&format!("choice {a} {i} {b}\n"));
        }
        for (chord, scope) in &h.binds {
            match scope {
                Some(s) => out.push_str(&format!("bind {chord} {s}\n")),
                None => out.push_str(&format!("bind {chord}\n")),
            }
        }
        for e in &self.entries {
            let mut extra: Vec<String> = e.extra.iter().map(|(k, v)| format!("{k}={}", extra_val(v))).collect();
            match &e.hit {
                Hit::Whole => {}
                Hit::Parts(p) => extra.push(format!(
                    "hit={}",
                    p.iter()
                        .map(|a| format!("{},{},{},{}", fnum(a.x), fnum(a.y), fnum(a.w), fnum(a.h)))
                        .collect::<Vec<_>>()
                        .join(";")
                )),
                Hit::Covered(by) if by.is_empty() => extra.push("hit=-".into()),
                Hit::Covered(by) => extra.push(format!("hit=-:{}", extra_val(by))),
            }
            out.push_str(&format!(
                "{}\t{}\t{}\t{}\t{}\t{}\t{}\n",
                e.address,
                e.role,
                e.rect,
                e.state,
                col(&e.label),
                col(&e.value),
                if extra.is_empty() { "-".into() } else { extra.join(" ") }
            ));
        }
        out
    }

    /// Read a dump, version 2.  Lines with a tab are nodes; lines without are headers; unknown headers are refused.
    pub fn read_dump(text: &str) -> Result<Table, String> {
        let mut t = Table::default();
        let mut seen_version = false;
        for (n, line) in text.lines().enumerate() {
            let ln = n + 1;
            if line.is_empty() {
                continue;
            }
            if line.contains('\t') {
                if !seen_version {
                    return Err(format!("line {ln}: a node line before `view 2`"));
                }
                t.entries.push(read_entry(line).map_err(|e| format!("line {ln}: {e}"))?);
                continue;
            }
            let (word, rest) = line.split_once(' ').unwrap_or((line, ""));
            let nums = |k: usize| -> Result<Vec<f32>, String> {
                let v: Vec<f32> = rest.split(' ').filter_map(|x| x.parse().ok()).collect();
                if v.len() == k {
                    Ok(v)
                } else {
                    Err(format!("line {ln}: `{word}` needs {k} numbers"))
                }
            };
            match word {
                "view" if rest == "2" => seen_version = true,
                "view" => return Err(format!("line {ln}: view dump version `{rest}` is not 2")),
                _ if !seen_version => return Err(format!("line {ln}: `view 2` must come first")),
                "screen" => {
                    let v = nums(2)?;
                    t.header.screen = (v[0], v[1]);
                }
                "ppp" => t.header.ppp = nums(1)?[0],
                "theme" => t.header.theme = rest.to_string(),
                "title" => t.header.title = if rest == "-" { None } else { Some(uncol(rest)) },
                "pointer" if rest == "-" => t.header.pointer = None,
                "pointer" => {
                    let v = nums(2)?;
                    t.header.pointer = Some((v[0], v[1]));
                }
                "focus" => t.header.focus = if rest == "-" { None } else { Some(rest.to_string()) },
                "busy" => t.header.busy = rest.parse().map_err(|_| format!("line {ln}: busy needs a count"))?,
                "choice" => {
                    let p: Vec<&str> = rest.rsplitn(3, ' ').collect();
                    match p.as_slice() {
                        [b, i, a] => t.header.choices.push((
                            a.to_string(),
                            i.parse().map_err(|_| format!("line {ln}: choice index"))?,
                            b.parse().map_err(|_| format!("line {ln}: choice branch"))?,
                        )),
                        _ => return Err(format!("line {ln}: choice needs an address, an index and a branch")),
                    }
                }
                "bind" => {
                    let (chord, scope) = rest.split_once(' ').map(|(c, s)| (c, Some(s.to_string()))).unwrap_or((rest, None));
                    t.header.binds.push((chord.to_string(), scope));
                }
                _ => return Err(format!("line {ln}: unknown header `{word}`")),
            }
        }
        if !seen_version {
            return Err("not a view dump, version 2 (no `view 2` line)".into());
        }
        Ok(t)
    }
}

fn read_entry(line: &str) -> Result<Entry, String> {
    let f: Vec<&str> = line.split('\t').collect();
    if f.len() != 7 {
        return Err(format!("{} columns, expected 7", f.len()));
    }
    let role = Role::from_word(f[1]).ok_or_else(|| format!("unknown role `{}`", f[1]))?;
    let r: Vec<f32> = f[2].split(' ').filter_map(|x| x.parse().ok()).collect();
    if r.len() != 4 {
        return Err("the rectangle needs 4 numbers".into());
    }
    let mut state = States::default();
    if f[3] != "-" {
        for w in f[3].split(',') {
            state = state.with(States::flag(w).ok_or_else(|| format!("unknown state `{w}`"))?, true);
        }
    }
    let mut hit = Hit::Whole;
    let mut extra = Vec::new();
    if f[6] != "-" {
        for pair in f[6].split(' ') {
            let (k, v) = pair.split_once('=').ok_or_else(|| format!("extra `{pair}` is not key=value"))?;
            if k == "hit" {
                hit = if v == "-" {
                    Hit::Covered(String::new())
                } else if let Some(by) = v.strip_prefix("-:") {
                    Hit::Covered(uncol(by))
                } else {
                    let mut parts = Vec::new();
                    for a in v.split(';') {
                        let n: Vec<f32> = a.split(',').filter_map(|x| x.parse().ok()).collect();
                        if n.len() != 4 {
                            return Err(format!("hit part `{a}` needs 4 numbers"));
                        }
                        parts.push(Area::new(n[0], n[1], n[2], n[3]));
                    }
                    Hit::Parts(parts)
                };
            } else {
                extra.push((k.to_string(), uncol(v)));
            }
        }
    }
    Ok(Entry {
        address: f[0].to_string(),
        role,
        rect: Area::new(r[0], r[1], r[2], r[3]),
        state,
        label: uncol(f[4]),
        value: uncol(f[5]),
        hit,
        extra,
    })
}

// ---------------------------------------------------------------------------------------------------------------
// The window-size check (5.3)

/// The violations of the window-size and theme stability check over dumps of one application state: an address whose
/// role, label, value or non-geometric state differs between two dumps, or that is missing from one dump without a
/// `choice` header or a `List` window extent that explains it.
pub fn compare(dumps: &[(String, Table)]) -> Vec<String> {
    let mut out = Vec::new();
    let mut all: Vec<String> = Vec::new();
    for (_, t) in dumps {
        for e in t.entries.iter().filter(|e| !e.is_pseudo()) {
            if !all.contains(&e.address) {
                all.push(e.address.clone());
            }
        }
    }
    for a in &all {
        let present: Vec<(&str, &Entry)> = dumps.iter().filter_map(|(n, t)| t.get(a).map(|e| (n.as_str(), e))).collect();
        let (n0, e0) = present[0];
        for (n, e) in &present[1..] {
            if e.role != e0.role {
                out.push(format!("{a}: role {} in {n0}, {} in {n}", e0.role, e.role));
            }
            if e.label != e0.label {
                out.push(format!(
                    "{a}: label `{}` in {n0}, `{}` in {n}",
                    e0.label.escape_default(),
                    e.label.escape_default()
                ));
            }
            if e.value != e0.value {
                out.push(format!(
                    "{a}: value `{}` in {n0}, `{}` in {n}",
                    e0.value.escape_default(),
                    e.value.escape_default()
                ));
            }
            let s0 = e0.state.without(States::GEOMETRIC);
            let s1 = e.state.without(States::GEOMETRIC);
            if s0 != s1 {
                out.push(format!("{a}: state {s0} in {n0}, {s1} in {n}"));
            }
        }
        for (n, t) in dumps {
            if t.get(a).is_none() && !absence_explained(a, t, dumps) {
                out.push(format!("{a}: absent from {n}, and no responsive choice or list window explains it"));
            }
        }
    }
    out
}

/// Whether the absence of `a` from `t` is explained: an ancestor of `a` present in `t` is a `List` whose extent is a
/// window, or a `choice` header under an ancestor of `a` chose another branch in `t` than in a dump that has `a`.
fn absence_explained(a: &str, t: &Table, dumps: &[(String, Table)]) -> bool {
    let Ok(segs) = parse_canonical(a) else { return false };
    for n in (0..segs.len()).rev() {
        let anc = format_path(&segs[..n]);
        if let Some(e) = t.get(&anc) {
            if e.role == Role::List && e.extra("extent").is_some_and(|x| x != "-") {
                return true;
            }
        }
        let mine: Vec<&(String, u32, u32)> = t.header.choices.iter().filter(|c| c.0 == anc).collect();
        for (_, other) in dumps {
            if other.get(a).is_some() {
                let theirs: Vec<&(String, u32, u32)> = other.header.choices.iter().filter(|c| c.0 == anc).collect();
                if mine.iter().any(|m| theirs.iter().any(|o| o.1 == m.1 && o.2 != m.2)) {
                    return true;
                }
            }
        }
    }
    false
}

// ---------------------------------------------------------------------------------------------------------------
// The addresses of a frame (section 4)

use crate::model::{self, AtRole, Frame, MenuItem, Node, Scope};

/// The segment text of a node's `At`: its name and key (`layer#12`).
pub fn segment(at: &model::At) -> String {
    Seg {
        name: at.name.clone(),
        key: at.key.clone(),
    }
    .to_string()
}

/// `prefix/seg`, or `seg` at the top.
pub fn join(prefix: &str, seg: &str) -> String {
    if prefix.is_empty() {
        seg.to_string()
    } else {
        format!("{prefix}/{seg}")
    }
}

/// One addressed place of a frame, known from the frame alone (no layout): its address, role, model rectangle (`None`
/// for menus and their items, which the host lays out), states the model fixes, label, value and routing id.
#[derive(Clone, Debug, PartialEq)]
pub struct Place {
    pub address: String,
    pub role: Role,
    pub rect: Option<model::Rect>,
    pub state: States,
    pub label: String,
    pub value: String,
    pub id: Option<u32>,
    /// the address of the scope the place is inside (`""` at the top)
    pub scope: String,
}

impl Place {
    pub fn is_pseudo(&self) -> bool {
        self.address.rsplit('/').next().is_some_and(|l| DUMP_ONLY.contains(&l))
    }
}

/// A button-like role: the constructor's, or the `At`'s `Toggle` / `Radio`.
fn button_role(r: AtRole) -> Role {
    match r {
        AtRole::Auto => Role::Button,
        AtRole::Toggle => Role::Toggle,
        AtRole::Radio => Role::Radio,
    }
}

fn scope_role(s: Scope) -> Role {
    match s {
        Scope::Panel => Role::Panel,
        Scope::List(_) => Role::List,
        Scope::Row => Role::Row,
        Scope::Dialog => Role::Dialog,
        Scope::Popup => Role::Popup,
        Scope::Toolbar => Role::Toolbar,
        Scope::Group => Role::Group,
    }
}

fn en(enabled: bool) -> States {
    States::default().with(States::ENABLED, enabled)
}

/// What one node is, for addressing: its `At`, role, model states, label and value, and its children (a `Region` and a
/// `Scoped` are scopes; a `Clip` and a `Group` are transparent).  `None` for an unaddressed node.
pub fn describe(n: &Node) -> Option<(&model::At, Role, States, String, String, u32)> {
    let sel = |s: bool| States::default().with(States::SELECTED, s);
    Some(match n {
        Node::Button {
            id,
            at,
            label,
            enabled,
            selected,
            ..
        }
        | Node::IconButton {
            id,
            at,
            label,
            enabled,
            selected,
            ..
        }
        | Node::GlyphButton {
            id,
            at,
            label,
            enabled,
            selected,
            ..
        }
        | Node::FaceButton {
            id,
            at,
            label,
            enabled,
            selected,
            ..
        }
        | Node::CellButton {
            id,
            at,
            label,
            enabled,
            selected,
            ..
        } => (
            at,
            button_role(at.role),
            States(en(*enabled).0 | sel(*selected).0),
            label.as_str().into(),
            String::new(),
            *id,
        ),
        Node::Field { id, at, label, value, .. } => (at, Role::Field, en(true), label.as_str().into(), value.clone(), *id),
        Node::Number { id, at, label, value, .. } => (at, Role::Number, en(true), label.as_str().into(), value.to_string(), *id),
        Node::Canvas { id, at, label, w, h, .. } => (at, Role::Canvas, en(true), label.as_str().into(), format!("{w}x{h}"), *id),
        Node::Surface { id, at, label, view, .. } => (at, Role::Canvas, en(true), label.as_str().into(), view.surface.to_string(), *id),
        Node::Dropdown {
            id,
            at,
            label,
            options,
            selected,
            enabled,
            ..
        } => {
            let v = options.get(*selected as usize).map(|o| o.label.as_str().to_string()).unwrap_or_default();
            (at, Role::Dropdown, en(*enabled), label.as_str().into(), v, *id)
        }
        Node::Checkbox {
            id,
            at,
            label,
            checked,
            enabled,
            ..
        } => (
            at,
            Role::Checkbox,
            en(*enabled).with(States::CHECKED, *checked),
            label.as_str().into(),
            String::new(),
            *id,
        ),
        Node::Spin {
            id,
            at,
            label,
            value,
            enabled,
            ..
        } => (at, Role::Spin, en(*enabled), label.as_str().into(), value.to_string(), *id),
        Node::Slider {
            id,
            at,
            label,
            value,
            enabled,
            ..
        } => (at, Role::Slider, en(*enabled), label.as_str().into(), value.to_string(), *id),
        Node::Image { id, at, label, surface, .. } => (at, Role::Image, en(true), label.as_str().into(), surface.to_string(), *id),
        Node::Tab {
            id,
            at,
            label,
            selected,
            enabled,
            ..
        } => (
            at,
            Role::Tab,
            States(en(*enabled).0 | sel(*selected).0),
            label.as_str().into(),
            String::new(),
            *id,
        ),
        Node::Region {
            id,
            at,
            label,
            selected,
            enabled,
            ..
        } => (
            at,
            Role::Region,
            States(en(*enabled).0 | sel(*selected).0),
            label.as_str().into(),
            String::new(),
            *id,
        ),
        Node::Scoped { at, scope, label, .. } => (at, scope_role(*scope), en(true), label.as_str().into(), String::new(), 0),
        Node::NamedText { at, text, .. } => (at, Role::Text, en(true), String::new(), text.text.clone(), 0),
        Node::TabStrip { at, label, .. } => (at, Role::Group, en(true), label.as_str().into(), String::new(), 0),
        _ => return None,
    })
}

/// The rectangle of a node, where it has one.
pub fn node_rect(n: &Node) -> Option<model::Rect> {
    Some(match n {
        Node::Fill(r, _) | Node::Border(r, ..) | Node::Clip(r, _) | Node::MenuBar(r, _) | Node::Icon(r, ..) | Node::GlyphIcon(r, ..) => *r,
        Node::Line { .. } => return None,
        Node::Text { rect, .. }
        | Node::Button { rect, .. }
        | Node::Field { rect, .. }
        | Node::Number { rect, .. }
        | Node::Canvas { rect, .. }
        | Node::IconButton { rect, .. }
        | Node::GlyphButton { rect, .. }
        | Node::Hint { rect, .. }
        | Node::Surface { rect, .. }
        | Node::Panel { rect, .. }
        | Node::FaceButton { rect, .. }
        | Node::CellButton { rect, .. }
        | Node::Dropdown { rect, .. }
        | Node::Checkbox { rect, .. }
        | Node::Spin { rect, .. }
        | Node::Slider { rect, .. }
        | Node::Image { rect, .. }
        | Node::Tab { rect, .. }
        | Node::Region { rect, .. }
        | Node::Group { rect, .. }
        | Node::Scoped { rect, .. }
        | Node::NamedText { rect, .. }
        | Node::TabStrip { rect, .. } => *rect,
    })
}

/// The children of a node that are drawn inside it.
pub fn children(n: &Node) -> &[Node] {
    match n {
        Node::Clip(_, c) | Node::Region { children: c, .. } | Node::Group { children: c, .. } | Node::Scoped { children: c, .. } => c,
        _ => &[],
    }
}

/// The menu places of one menu under `prefix`: the menu, then its items in order; every one is `hidden` until opened
/// (the host clears the flag for the open path).
fn menu_places(out: &mut Vec<Place>, prefix: &str, scope: &str, name: &str, label: &str, items: &[MenuItem]) {
    let me = join(prefix, name);
    out.push(Place {
        address: me.clone(),
        role: Role::Menu,
        rect: None,
        state: en(true),
        label: label.into(),
        value: String::new(),
        id: None,
        scope: scope.into(),
    });
    for it in items {
        match it {
            MenuItem::Entry {
                id,
                at,
                label,
                enabled,
                checked,
                ..
            } => out.push(Place {
                address: join(&me, &segment(at)),
                role: Role::Item,
                rect: None,
                state: en(*enabled).with(States::CHECKED, *checked).with(States::HIDDEN, true),
                label: label.as_str().into(),
                value: String::new(),
                id: Some(*id),
                scope: me.clone(),
            }),
            MenuItem::Separator => {}
            MenuItem::Sub { name, label, items, .. } => {
                let at = out.len();
                menu_places(out, &me, &me, name, label.as_str(), items);
                out[at].state = out[at].state.with(States::HIDDEN, true);
            }
        }
    }
}

/// Every place of `nodes` under `prefix`, in tree order (drawing order).  An unnamed text is a dump-only `~text` line of
/// its scope; the options of a dropdown are its `~option#I` places, hidden while it is closed.
pub fn places_in(out: &mut Vec<Place>, prefix: &str, nodes: &[Node]) {
    for n in nodes {
        if let Some((at, role, state, label, value, id)) = describe(n) {
            let address = join(prefix, &segment(at));
            out.push(Place {
                address: address.clone(),
                role,
                rect: node_rect(n),
                state,
                label,
                value,
                id: (id != 0 || !matches!(n, Node::Scoped { .. } | Node::NamedText { .. } | Node::TabStrip { .. })).then_some(id),
                scope: prefix.into(),
            });
            if let Node::Dropdown { options, selected, .. } = n {
                for (i, o) in options.iter().enumerate() {
                    out.push(Place {
                        address: join(&address, &format!("~option#{i}")),
                        role: Role::Option,
                        rect: None,
                        state: en(o.enabled).with(States::SELECTED, i as u32 == *selected).with(States::HIDDEN, true),
                        label: o.label.as_str().into(),
                        value: String::new(),
                        id: None,
                        scope: address.clone(),
                    });
                }
            }
            if let Node::TabStrip { tabs, selected, .. } = n {
                for (i, t) in tabs.iter().enumerate() {
                    out.push(Place {
                        address: join(&address, &segment(&t.at)),
                        role: Role::Tab,
                        rect: None,
                        state: en(t.enabled).with(States::SELECTED, i as u32 == *selected),
                        label: t.label.as_str().into(),
                        value: String::new(),
                        id: Some(t.id),
                        scope: address.clone(),
                    });
                }
            }
            places_in(out, &address, children(n));
            continue;
        }
        match n {
            Node::Text { rect, text, .. } => out.push(Place {
                address: join(prefix, "~text"),
                role: Role::Text,
                rect: Some(*rect),
                state: States::default(),
                label: String::new(),
                value: text.text.clone(),
                id: None,
                scope: prefix.into(),
            }),
            Node::MenuBar(_, menus) => {
                for mn in menus {
                    menu_places(out, prefix, prefix, &mn.name, mn.title.as_str(), &mn.items);
                }
            }
            _ => places_in(out, prefix, children(n)),
        }
    }
}

/// Every place of a frame, in tree order.
pub fn places(f: &Frame) -> Vec<Place> {
    let mut out = Vec::new();
    places_in(&mut out, "", &f.nodes);
    out
}

/// What is wrong with the addresses of a frame (section 5.2): the first name that is not of the grammar, the first text
/// key of a wrong form, and every address held by two or more nodes (in tree order of their first holder).
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Problems {
    pub name: Option<String>,
    pub key: Option<(String, &'static str)>,
    pub duplicates: Vec<String>,
}

fn names_of(nodes: &[Node], out: &mut Vec<(String, model::Key)>) {
    for n in nodes {
        if let Some((at, ..)) = describe(n) {
            out.push((at.name.clone(), at.key.clone()));
        }
        if let Node::MenuBar(_, ms) = n {
            fn items(is: &[MenuItem], out: &mut Vec<(String, model::Key)>) {
                for it in is {
                    match it {
                        MenuItem::Entry { at, .. } => out.push((at.name.clone(), at.key.clone())),
                        MenuItem::Sub { name, items: s, .. } => {
                            out.push((name.clone(), Key::None));
                            items(s, out)
                        }
                        MenuItem::Separator => {}
                    }
                }
            }
            for m in ms {
                out.push((m.name.clone(), Key::None));
                items(&m.items, out);
            }
        }
        names_of(children(n), out);
    }
}

/// The address problems of a frame.
pub fn problems(f: &Frame) -> Problems {
    let mut segs = Vec::new();
    names_of(&f.nodes, &mut segs);
    let mut p = Problems {
        name: segs.iter().find(|(n, _)| !is_name(n)).map(|(n, _)| n.clone()),
        key: segs.iter().find_map(|(n, k)| match k {
            Key::Text(t) => key_text_problem(t).map(|w| (format!("{n}{k}"), w)),
            _ => None,
        }),
        duplicates: Vec::new(),
    };
    let ps = places(f);
    let mut count: HashMap<&str, u32> = HashMap::new();
    for pl in ps.iter().filter(|p| !p.is_pseudo()) {
        *count.entry(pl.address.as_str()).or_default() += 1;
    }
    for pl in ps.iter().filter(|p| !p.is_pseudo()) {
        if count[pl.address.as_str()] > 1 && !p.duplicates.contains(&pl.address) {
            p.duplicates.push(pl.address.clone());
        }
    }
    p
}

/// Whether a node of this role takes the pointer (so it is subtracted from the hit area of what it is drawn over).
fn takes_pointer(r: Role) -> bool {
    !matches!(
        r,
        Role::Text | Role::Panel | Role::List | Role::Row | Role::Group | Role::Toolbar | Role::Fault
    )
}

/// Whether `a` is `b` or an ancestor of it.
fn is_ancestor(a: &str, b: &str) -> bool {
    b == a || (b.len() > a.len() && b.starts_with(a) && b.as_bytes()[a.len()] == b'/')
}

/// The table of a drawn frame (section 7.1): every place of `places` that is not withheld, its rectangle as drawn
/// (`drawn`), else its model rectangle; a menu item, a submenu or a dropdown option not drawn this frame is `hidden` with
/// an empty rectangle, and one that is drawn is not.  The hit area of each node is its rectangle minus every node drawn
/// later that takes the pointer and is not its ancestor (6.1).
pub fn table_of(
    places: Vec<Place>,
    drawn: &dyn Fn(&str) -> Option<Area>,
    withheld: &std::collections::BTreeSet<String>,
    focus: Option<&str>,
    header: Header,
) -> Table {
    let mut entries = Vec::new();
    for p in places {
        if withheld.contains(&p.address) {
            continue;
        }
        let model = p.rect.map(|r| Area::new(r.x as f32, r.y as f32, r.w.max(0) as f32, r.h.max(0) as f32));
        let (rect, hidden) = match (drawn(&p.address), model) {
            (Some(a), _) => (a, false),
            (None, Some(a)) if !p.state.has(States::HIDDEN) => (a, false),
            _ => (Area::default(), true),
        };
        let state = p
            .state
            .with(States::HIDDEN, hidden)
            .with(States::FOCUSED, focus == Some(p.address.as_str()));
        entries.push(Entry {
            address: p.address,
            role: p.role,
            rect,
            state,
            label: p.label,
            value: p.value,
            hit: Hit::Whole,
            extra: vec![],
        });
    }
    for i in 0..entries.len() {
        if entries[i].rect.is_empty() || entries[i].is_pseudo() {
            continue;
        }
        let mut parts = vec![entries[i].rect];
        let mut by = None;
        for later in &entries[i + 1..] {
            if !takes_pointer(later.role) || later.rect.is_empty() || later.is_pseudo() || is_ancestor(&later.address, &entries[i].address) {
                continue;
            }
            if parts.iter().any(|a| !a.intersect(&later.rect).is_empty()) {
                parts = parts.iter().flat_map(|a| a.minus(&later.rect)).collect();
                by = Some(later.address.clone());
            }
        }
        if by.is_some() {
            entries[i].hit = if parts.is_empty() {
                Hit::Covered(by.unwrap_or_default())
            } else {
                // at most four parts: the largest
                parts.sort_by(|a, b| (b.w * b.h).total_cmp(&(a.w * a.h)));
                parts.truncate(4);
                Hit::Parts(parts)
            };
        }
    }
    Table { header, entries }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn entry(address: &str, role: Role, state: States, label: &str, value: &str) -> Entry {
        Entry {
            address: address.into(),
            role,
            rect: Area::new(0.0, 0.0, 10.0, 10.0),
            state,
            label: label.into(),
            value: value.into(),
            hit: Hit::Whole,
            extra: vec![],
        }
    }

    fn panel() -> Table {
        let en = States::ENABLED;
        Table {
            header: Header::default(),
            entries: vec![
                entry("layers", Role::Panel, en, "Layers", ""),
                entry("layers/add", Role::Button, en, "New layer", ""),
                entry("layers/layer#9", Role::Region, en, "Layer 1", "Normal, 100%"),
                entry(
                    "layers/layer#9/visibility",
                    Role::Toggle,
                    en.with(States::SELECTED, true),
                    "Hide Layer 1",
                    "",
                ),
                entry(
                    "layers/layer#12",
                    Role::Region,
                    en.with(States::SELECTED, true),
                    "Layer 1",
                    "Multiply, 80%",
                ),
                entry("layers/layer#12/visibility", Role::Toggle, en, "Show Layer 1", ""),
                entry("file", Role::Menu, en, "File", ""),
                entry("file/save", Role::Item, en.with(States::HIDDEN, true), "Save", ""),
                entry("file/export", Role::Menu, en.with(States::HIDDEN, true), "Export", ""),
                entry("file/export/png", Role::Item, en.with(States::HIDDEN, true), "PNG", ""),
                entry("recent", Role::Menu, en, "Recent", ""),
                entry("recent/file#'notes/it''s.png'", Role::Item, en, "it's.png", ""),
                entry("layers/~text", Role::Text, States::default(), "2 layers", ""),
            ],
        }
    }

    fn one(t: &Table, s: &str) -> Result<String, ResolveError> {
        t.resolve(&Selector::parse(s).expect(s)).map(|r| r.entry.address)
    }

    #[test]
    fn canonical_round_trips_and_text_keys_hold_slashes() {
        assert_eq!(split_canonical("file#'a b/c' left ctrl").unwrap(), ("file#'a b/c'", "left ctrl"));
        assert_eq!(split_canonical("canvas").unwrap(), ("canvas", ""));
        assert!(split_canonical("a/ b").is_err());
        for a in [
            "canvas",
            "layers/layer#12/visibility",
            "recent/file#'notes/it''s.png'",
            "opacity/~option#3",
            "a#0",
        ] {
            let s = parse_canonical(a).expect(a);
            assert_eq!(format_path(&s), a);
        }
        assert_eq!(parse_canonical("recent/file#'a/b'").unwrap().len(), 2);
        for bad in [
            "",
            "Layers",
            "a/",
            "/a",
            "a#01",
            "a#",
            "a#''",
            "a b",
            "a#99999999999999999999",
            "a[1]",
            "button:a",
        ] {
            assert!(parse_canonical(bad).is_err(), "{bad}");
        }
    }

    #[test]
    fn selectors_parse_and_refuse_malformed() {
        for s in [
            "layers/layer[label='Layer 2']",
            "**/toggle:*[label='Hide Body']",
            "panel:layers/row:layer[2]/toggle:visibility",
            "layers/layer[last]",
            "layers/layer[!selected][value^='Mul']",
            "menu",
            "menu:file",
            "**",
            "a/**/b",
        ] {
            Selector::parse(s).expect(s);
        }
        for bad in [
            "",
            "a//b",
            "Upper",
            "a/",
            "a[label=x]",
            "nope:a",
            "a#",
            "a[shiny]",
            "**/**",
            "a[0]",
            "a/~text",
            "a [1]",
        ] {
            assert!(Selector::parse(bad).is_err(), "{bad}");
        }
    }

    #[test]
    fn resolution_is_exact_or_fails() {
        let t = panel();
        assert_eq!(one(&t, "layers/layer#12/visibility").unwrap(), "layers/layer#12/visibility");
        assert!(matches!(one(&t, "layers/layer[label='Layer 1']"), Err(ResolveError::Ambiguous(v)) if v.len() == 2));
        assert_eq!(one(&t, "layers/layer[label='Layer 1'][2]").unwrap(), "layers/layer#12");
        assert_eq!(one(&t, "layers/layer[selected]").unwrap(), "layers/layer#12");
        assert_eq!(one(&t, "layers/layer[value*='Multiply']").unwrap(), "layers/layer#12");
        assert_eq!(one(&t, "layers/layer[last]/visibility").unwrap(), "layers/layer#12/visibility");
        assert!(matches!(one(&t, "**/visibility"), Err(ResolveError::Ambiguous(_))));
        assert_eq!(one(&t, "**/visibility[2]").unwrap(), "layers/layer#12/visibility");
        assert!(matches!(one(&t, "button:layers"), Err(ResolveError::Absent { .. })));
        assert_eq!(one(&t, "recent/file#'notes/it''s.png'").unwrap(), "recent/file#'notes/it''s.png'");
        match one(&t, "layers/ad") {
            Err(ResolveError::Absent { nearest }) => assert_eq!(nearest[0], "layers/add"),
            r => panic!("{r:?}"),
        }
        assert_eq!(t.select(&Selector::parse("layers/layer").unwrap()).len(), 2);
        assert_eq!(t.resolve_all(&Selector::parse("layers/layer[!selected]").unwrap()).len(), 1);
    }

    #[test]
    fn reach_opens_closed_menus() {
        let t = panel();
        let r = t.resolve(&Selector::parse("file/export/png").unwrap()).unwrap();
        assert_eq!(r.reach, vec![ReachStep::Click("file".into()), ReachStep::Hover("file/export".into())]);
        let mut u = t.clone();
        u.entries[0].state = States::ENABLED.with(States::HIDDEN, true);
        u.entries[1].state = States::ENABLED.with(States::HIDDEN, true);
        assert!(matches!(
            u.resolve(&Selector::parse("layers/add").unwrap()),
            Err(ResolveError::Unreachable(_))
        ));
    }

    #[test]
    fn dump_round_trips() {
        let mut t = panel();
        t.header = Header {
            screen: (1920.0, 1080.0),
            ppp: 1.0,
            theme: "dark".into(),
            title: Some("a\tb - c".into()),
            pointer: Some((812.25, 433.5)),
            focus: Some("layers/layer#12".into()),
            busy: 0,
            choices: vec![("layers".into(), 0, 1)],
            binds: vec![("ctrl+Z".into(), None), ("F2".into(), Some("layers/layer".into()))],
        };
        t.entries[1].extra = vec![("tip".into(), "New layer above".into()), ("icon".into(), "ui:icon.eye".into())];
        t.entries[2].hit = Hit::Parts(vec![Area::new(1.0, 2.0, 3.5, 4.0)]);
        t.entries[3].hit = Hit::Covered("dialog/ok".into());
        t.entries[4].value = "-".into();
        t.entries[5].label = "Caf\u{e9}\n".into();
        let d = t.write_dump();
        assert!(d.starts_with("view 2\nscreen 1920 1080\n"));
        assert_eq!(Table::read_dump(&d).unwrap(), t);
        assert!(Table::read_dump("view 1\n").is_err());
        assert!(Table::read_dump("view 2\nzoom 3\n").is_err());
    }

    #[test]
    fn duplicates_and_file_safe_names() {
        let mut t = panel();
        t.entries.push(entry("layers/add", Role::Button, States::ENABLED, "Again", ""));
        assert_eq!(t.duplicates(), vec!["layers/add".to_string()]);
        assert_eq!(file_safe("canvas#'a/b'"), "canvas_23_27a_2Fb_27");
    }

    #[test]
    fn stability_check_names_violations() {
        let a = panel();
        let mut b = panel();
        b.entries[4].state = b.entries[4].state.with(States::FOCUSED, true);
        assert!(compare(&[("a".into(), a.clone()), ("b".into(), b.clone())]).is_empty());
        b.entries[2].label = "Layer one".into();
        b.entries.retain(|e| e.address != "layers/add");
        let v = compare(&[("a".into(), a), ("b".into(), b)]);
        assert_eq!(v.len(), 2, "{v:?}");
    }
}
