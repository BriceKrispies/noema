//! The census: what a crate's MIR needs from outside itself, as deterministic JSON.

use std::collections::BTreeMap;

#[derive(Default, Clone)]
pub struct Site {
    pub cat: String,
    pub name: String,
    pub item: String,
    pub span: String,
}

#[derive(Default, Clone)]
pub struct Ext {
    pub display: String,
    pub kind: String,
    pub class: &'static str,
    pub reason: &'static str,
    pub krate: String,
    pub calls: u64,
    pub refs: u64,
}

#[derive(Default)]
pub struct Census {
    pub crate_name: String,
    pub crate_type: String,
    pub bodies: u64,
    pub body_kinds: BTreeMap<String, u64>,
    pub locals: u64,
    pub blocks: u64,
    pub stmts: u64,
    pub terms: u64,
    pub stmt_kinds: BTreeMap<&'static str, u64>,
    pub term_kinds: BTreeMap<&'static str, u64>,
    pub rvalue_kinds: BTreeMap<&'static str, u64>,
    pub ext: BTreeMap<String, Ext>,
    pub unsafe_sites: Vec<Site>,
    pub shared_sites: Vec<Site>,
    pub unordered_sites: Vec<Site>,
    /// type name -> (locals, fields, consts, casts, signatures)
    pub gaps: BTreeMap<String, [u64; 5]>,
    /// structural types outside the kernel's Ty: references, pointers, ...
    pub shapes: BTreeMap<&'static str, u64>,
    pub panics: BTreeMap<String, u64>,
    pub dyn_calls: u64,
    pub dyn_call_sites: Vec<Site>,
    pub virtual_slots: u64,
    pub unresolved_calls: u64,
    pub closure_bodies: u64,
    pub items: BTreeMap<&'static str, u64>,
    pub sizes: BTreeMap<&'static str, u64>,
}

fn esc(s: &str) -> String {
    let mut o = String::with_capacity(s.len() + 2);
    o.push('"');
    for c in s.chars() {
        match c {
            '"' => o.push_str("\\\""),
            '\\' => o.push_str("\\\\"),
            '\n' => o.push_str("\\n"),
            '\r' => o.push_str("\\r"),
            '\t' => o.push_str("\\t"),
            c if (c as u32) < 0x20 => o.push_str(&format!("\\u{:04x}", c as u32)),
            c => o.push(c),
        }
    }
    o.push('"');
    o
}

fn map_u64<K: AsRef<str>>(m: &BTreeMap<K, u64>) -> String {
    let parts: Vec<String> = m.iter().map(|(k, v)| format!("{}:{}", esc(k.as_ref()), v)).collect();
    format!("{{{}}}", parts.join(","))
}

fn sites(v: &[Site]) -> String {
    let parts: Vec<String> = v
        .iter()
        .map(|s| {
            format!(
                "{{\"cat\":{},\"name\":{},\"item\":{},\"span\":{}}}",
                esc(&s.cat),
                esc(&s.name),
                esc(&s.item),
                esc(&s.span)
            )
        })
        .collect();
    format!("[{}]", parts.join(",\n  "))
}

fn count_by(v: &[Site]) -> BTreeMap<String, u64> {
    let mut m = BTreeMap::new();
    for s in v {
        *m.entry(format!("{}:{}", s.cat, s.name)).or_insert(0) += 1;
    }
    m
}

impl Census {
    pub fn json(&self) -> String {
        let mut o = String::new();
        o.push_str("{\n");
        o.push_str(&format!("\"crate\":{},\n\"crate_type\":{},\n", esc(&self.crate_name), esc(&self.crate_type)));
        o.push_str(&format!(
            "\"bodies\":{},\n\"body_kinds\":{},\n\"locals\":{},\n\"blocks\":{},\n\"statements\":{},\n\"terminators\":{},\n",
            self.bodies,
            map_u64(&self.body_kinds),
            self.locals,
            self.blocks,
            self.stmts,
            self.terms
        ));
        o.push_str(&format!("\"statement_kinds\":{},\n", map_u64(&self.stmt_kinds)));
        o.push_str(&format!("\"terminator_kinds\":{},\n", map_u64(&self.term_kinds)));
        o.push_str(&format!("\"rvalue_kinds\":{},\n", map_u64(&self.rvalue_kinds)));
        o.push_str(&format!("\"items\":{},\n", map_u64(&self.items)));
        o.push_str(&format!("\"sizes\":{},\n", map_u64(&self.sizes)));
        // external items
        let mut class_items: BTreeMap<&str, u64> = BTreeMap::new();
        let mut class_calls: BTreeMap<&str, u64> = BTreeMap::new();
        let mut class_refs: BTreeMap<&str, u64> = BTreeMap::new();
        let mut reason_items: BTreeMap<String, u64> = BTreeMap::new();
        for e in self.ext.values() {
            *class_items.entry(e.class).or_insert(0) += 1;
            *class_calls.entry(e.class).or_insert(0) += e.calls;
            *class_refs.entry(e.class).or_insert(0) += e.refs;
            *reason_items.entry(format!("{}/{}", e.class, e.reason)).or_insert(0) += 1;
        }
        o.push_str(&format!(
            "\"external_classes\":{{\"items\":{},\"call_sites\":{},\"references\":{},\"by_reason\":{}}},\n",
            map_u64(&class_items),
            map_u64(&class_calls),
            map_u64(&class_refs),
            map_u64(&reason_items)
        ));
        o.push_str("\"external\":[\n");
        let parts: Vec<String> = self
            .ext
            .iter()
            .map(|(p, e)| {
                format!(
                    "  {{\"path\":{},\"id\":{},\"crate\":{},\"kind\":{},\"class\":{},\"reason\":{},\"calls\":{},\"refs\":{}}}",
                    esc(&e.display),
                    esc(p),
                    esc(&e.krate),
                    esc(&e.kind),
                    esc(e.class),
                    esc(e.reason),
                    e.calls,
                    e.refs
                )
            })
            .collect();
        o.push_str(&parts.join(",\n"));
        o.push_str("\n],\n");
        o.push_str(&format!("\"unsafe_counts\":{},\n\"unsafe_sites\":{},\n", map_u64(&count_by(&self.unsafe_sites)), sites(&self.unsafe_sites)));
        o.push_str(&format!("\"shared_state_counts\":{},\n\"shared_state_sites\":{},\n", map_u64(&count_by(&self.shared_sites)), sites(&self.shared_sites)));
        o.push_str(&format!("\"unordered_iteration_counts\":{},\n\"unordered_iteration_sites\":{},\n", map_u64(&count_by(&self.unordered_sites)), sites(&self.unordered_sites)));
        let gaps: Vec<String> = self
            .gaps
            .iter()
            .map(|(k, v)| {
                format!(
                    "{}:{{\"locals\":{},\"fields\":{},\"consts\":{},\"casts\":{},\"signatures\":{}}}",
                    esc(k),
                    v[0],
                    v[1],
                    v[2],
                    v[3],
                    v[4]
                )
            })
            .collect();
        o.push_str(&format!("\"kernel_type_gaps\":{{{}}},\n", gaps.join(",")));
        o.push_str(&format!("\"type_shapes_outside_kernel\":{},\n", map_u64(&self.shapes)));
        o.push_str(&format!("\"panics\":{},\n", map_u64(&self.panics)));
        o.push_str(&format!(
            "\"dyn\":{{\"virtual_calls\":{},\"unresolved_generic_calls\":{},\"closure_bodies\":{},\"sites\":{}}}\n",
            self.dyn_calls,
            self.unresolved_calls,
            self.closure_bodies,
            sites(&self.dyn_call_sites)
        ));
        o.push_str("}\n");
        o
    }
}
