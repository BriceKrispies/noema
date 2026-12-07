#!/usr/bin/env python3
"""Build the Rust side of the agreement run (WG-6441).

Input: the corpus plan (`fn <id> <path> <params> <ret>` lines) and a COPY of the Rust workspace.
Output, in the copy only: for each sampled function, a wrapper appended to the module file that defines it (so private
functions are reachable; the function itself is never touched), re-exported up to the crate root, a dispatch function
in each crate's lib.rs, and a `harness` workspace member that reads the plan and prints one result line per case, in the
same text format as the Lean run: `<id> <tokens> => <result>`.
"""
import os, re, sys

plan, root = sys.argv[1], sys.argv[2]

RT = r'''
#[allow(dead_code, unused)]
pub mod __noema_rt {
    pub fn hex(s: &str) -> String { s.bytes().map(|b| format!("{:02x}", b)).collect() }
    pub fn unhex(s: &str) -> String {
        let s = s.strip_prefix("s:").unwrap();
        let b: Vec<u8> = (0..s.len() / 2).map(|i| u8::from_str_radix(&s[2 * i..2 * i + 2], 16).unwrap()).collect();
        String::from_utf8(b).unwrap()
    }
    pub fn int<T: std::str::FromStr>(s: &str) -> T where T::Err: std::fmt::Debug { s.parse::<T>().unwrap() }
    pub fn boolean(s: &str) -> bool { s == "true" }
    pub fn chr(s: &str) -> char { char::from_u32(s.parse::<u32>().unwrap()).unwrap() }
    pub fn f32b(s: &str) -> f32 { f32::from_bits(u32::from_str_radix(&s[2..], 16).unwrap()) }
    pub fn f64b(s: &str) -> f64 { f64::from_bits(u64::from_str_radix(&s[2..], 16).unwrap()) }
}
'''

INTS = {"u8","u16","u32","u64","usize","u128","i8","i16","i32","i64","isize","i128"}

def parse_arg(ty, i):
    a = f"a[{i}]"
    if ty in INTS: return f"crate::__noema_rt::int::<{ty}>({a})"
    if ty == "bool": return f"crate::__noema_rt::boolean({a})"
    if ty == "char": return f"crate::__noema_rt::chr({a})"
    if ty == "f32": return f"crate::__noema_rt::f32b({a})"
    if ty == "f64": return f"crate::__noema_rt::f64b({a})"
    if ty == "&str": return f"&crate::__noema_rt::unhex({a})"
    if ty == "()": return "()"
    raise SystemExit("unsupported parameter type " + ty)

def render(ty, e):
    if ty in INTS or ty == "bool": return f'format!("{{}}", {e})'
    if ty == "char": return f'format!("{{}}", ({e}) as u32)'
    if ty == "f32": return f'format!("0x{{:08x}}", ({e}).to_bits())'
    if ty == "f64": return f'format!("0x{{:016x}}", ({e}).to_bits())'
    if ty == "&str": return f'crate::__noema_rt::hex({e})'
    if ty == "()": return f'{{ let _ = {e}; "()".to_string() }}'
    raise SystemExit("unsupported result type " + ty)

fns = []
for line in open(plan, encoding="utf-8"):
    p = line.rstrip("\n").split(" ")
    if p[0] == "fn":
        fns.append((int(p[1]), p[2], p[3].split(",") if p[3] else [], p[4]))

def crate_dir(c):
    for base in ("crates", "modules"):
        d = os.path.join(root, base, c.replace("_", "-"))
        if os.path.isdir(d): return d
    raise SystemExit("no crate dir for " + c)

def module_file(d, mods):
    src = os.path.join(d, "src")
    if not mods: return os.path.join(src, "lib.rs")
    base = os.path.join(src, *mods)
    for cand in (base + ".rs", os.path.join(base, "mod.rs")):
        if os.path.isfile(cand): return cand
    return None

def declared_as_file_module(parent_file, name):
    t = open(parent_file, encoding="utf-8").read()
    return re.search(r"^\s*(pub(\([^)]*\))?\s+)?mod\s+" + re.escape(name) + r"\s*;", t, re.M) is not None

by_crate = {}
skipped = []
for (i, path, ps, ret) in fns:
    parts = path.split("::")
    c, mods, f = parts[0], parts[1:-1], parts[-1]
    d = crate_dir(c)
    files = [module_file(d, mods[:k]) for k in range(len(mods) + 1)]
    if any(x is None for x in files) or not all(declared_as_file_module(files[k], mods[k]) for k in range(len(mods))):
        skipped.append(path); continue
    wrapper = f"__noema_{i}"
    call = f"{f}({', '.join(parse_arg(t, k) for k, t in enumerate(ps))})"
    by_crate.setdefault(c, []).append((i, mods, files, wrapper, call, ret))

edits = {}
def add(file, text): edits.setdefault(file, []).append(text)
for c, items in by_crate.items():
    d = crate_dir(c)
    lib = os.path.join(d, "src", "lib.rs")
    arms = []
    for (i, mods, files, w, call, ret) in items:
        add(files[-1], f"\n#[allow(dead_code)]\npub(crate) fn {w}(a: &[&str]) -> String {{ {render(ret, call)} }}\n")
        for k in range(len(mods) - 1, -1, -1):
            add(files[k], f"\n#[allow(unused_imports)]\npub(crate) use self::{mods[k]}::{w};\n")
        path = "::".join(["crate"] + mods[:1] + [w]) if mods else f"crate::{w}"
        arms.append(f"        {i} => {path}(a),")
    add(lib, RT + "\npub fn __noema_dispatch(id: u32, a: &[&str]) -> String {\n    match id {\n" + "\n".join(arms) + "\n        _ => String::from(\"NOFN\"),\n    }\n}\n")
for f, texts in edits.items():
    with open(f, "a", encoding="utf-8", newline="\n") as h: h.write("".join(texts))

# the harness crate
h = os.path.join(root, "harness")
os.makedirs(os.path.join(h, "src"), exist_ok=True)
deps = "\n".join(f'{c.replace("_","-")} = {{ path = "../{os.path.relpath(crate_dir(c), root).replace(os.sep, "/")}" }}' for c in by_crate)
open(os.path.join(h, "Cargo.toml"), "w").write(
    '[package]\nname = "noema-harness"\nversion = "0.1.0"\nedition = "2021"\npublish = false\n\n[dependencies]\n' + deps + "\n")
arms = "\n".join(f'        "{c}" => {c}::__noema_dispatch(id, args),' for c in by_crate)
open(os.path.join(h, "src", "main.rs"), "w").write('''use std::collections::HashMap;
fn dispatch(c: &str, id: u32, args: &[&str]) -> String {
    match c {
''' + arms + '''
        _ => "NOCRATE".to_string(),
    }
}
fn main() {
    let plan = std::env::args().nth(1).expect("plan path");
    std::panic::set_hook(Box::new(|_| {}));
    let text = std::fs::read_to_string(plan).unwrap();
    let mut owner: HashMap<u32, String> = HashMap::new();
    let mut out = String::new();
    for line in text.lines() {
        let p: Vec<&str> = line.split(' ').collect();
        if p[0] == "fn" {
            owner.insert(p[1].parse().unwrap(), p[2].split("::").next().unwrap().to_string());
        } else if p[0] == "case" {
            let id: u32 = p[1].parse().unwrap();
            let args: Vec<&str> = p[2..].to_vec();
            let c = owner[&id].clone();
            let r = std::panic::catch_unwind(|| dispatch(&c, id, &args)).unwrap_or_else(|_| "PANIC".to_string());
            out.push_str(&format!("{} {} => {}\\n", id, args.join(" "), r));
        }
    }
    print!("{}", out);
}
''')
# workspace membership: drop the apps, add the harness
t = open(os.path.join(root, "Cargo.toml"), encoding="utf-8").read()
t = re.sub(r'\s*"apps/[^"]*",', "", t)
if '"harness"' not in t: t = t.replace('members = [', 'members = [\n    "harness",', 1)
open(os.path.join(root, "Cargo.toml"), "w", encoding="utf-8").write(t)
print("wrapped", sum(len(v) for v in by_crate.values()), "skipped", skipped)
