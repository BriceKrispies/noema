//! Walk one crate's borrow-checked, unoptimised generic MIR and write the blob
//! and the census. Format: FORMAT.md. Every numeric code is defined there and here.

use crate::census::*;
use crate::enc::*;
use rustc_hir as hir;
use rustc_hir::def::DefKind;
use rustc_hir::def_id::{DefId, LOCAL_CRATE};
use rustc_middle::mir::interpret::{AllocId, GlobalAlloc, Scalar};
use rustc_middle::mir::*;
use rustc_middle::ty::{self, GenericArgKind, GenericArgsRef, Ty, TyCtxt, TyKind, TypeVisitableExt};
use rustc_span::Span;
use std::collections::{BTreeMap, HashMap};
use std::path::Path;

pub const MAGIC: &[u8; 4] = b"NMRX";
pub const VERSION: u8 = 5;

/// At most this many monomorphised instances per crate (FORMAT.md 5.8); more are counted, not written.
const INSTANCE_CAP: usize = 20000;

/// The id of a region in a signature (FORMAT.md 3.8): 0 `'static`, 2+2i the early-bound parameter i, 3+2v the
/// late-bound variable v of the signature's own binder, 1 anything else (an erased, inner-bound or error region).
fn region_id(r: ty::Region<'_>, inner: bool) -> u64 {
    if inner {
        return 1;
    }
    match r.kind() {
        ty::RegionKind::ReStatic => 0,
        ty::RegionKind::ReEarlyParam(p) => 2 + 2 * p.index as u64,
        ty::RegionKind::ReBound(_, b) => 3 + 2 * b.var.as_u32() as u64,
        _ => 1,
    }
}

/// The region slots of a type, in the order of FORMAT.md 3.8: pre-order over the exported type tree; every reference
/// and every lifetime generic argument is one slot.
fn region_slots<'tcx>(t: Ty<'tcx>, inner: bool, out: &mut Vec<u64>) {
    let args = |a: GenericArgsRef<'tcx>, out: &mut Vec<u64>| {
        for g in a.iter() {
            match g.kind() {
                GenericArgKind::Lifetime(r) => out.push(region_id(r, inner)),
                GenericArgKind::Type(t) => region_slots(t, inner, out),
                GenericArgKind::Const(_) => {}
            }
        }
    };
    match t.kind() {
        TyKind::Adt(_, a) | TyKind::FnDef(_, a) | TyKind::Closure(_, a) | TyKind::CoroutineClosure(_, a)
        | TyKind::Coroutine(_, a) | TyKind::CoroutineWitness(_, a) => args(a, out),
        TyKind::Alias(al) => args(al.args, out),
        TyKind::Array(e, _) | TyKind::Pat(e, _) | TyKind::Slice(e) | TyKind::RawPtr(e, _) => region_slots(*e, inner, out),
        TyKind::Ref(r, e, _) => {
            out.push(region_id(*r, inner));
            region_slots(*e, inner, out)
        }
        TyKind::FnPtr(sig_tys, _) => {
            for t in sig_tys.skip_binder().inputs_and_output.iter() {
                region_slots(t, true, out);
            }
        }
        TyKind::Dynamic(preds, _) => {
            for p in preds.iter() {
                match p.skip_binder() {
                    ty::ExistentialPredicate::Trait(tr) => args(tr.args, out),
                    ty::ExistentialPredicate::Projection(pr) => {
                        args(pr.args, out);
                        if let ty::TermKind::Ty(t) = pr.term.kind() {
                            region_slots(t, inner, out)
                        }
                    }
                    ty::ExistentialPredicate::AutoTrait(_) => {}
                }
            }
        }
        TyKind::Tuple(ts) => {
            for t in ts.iter() {
                region_slots(t, inner, out)
            }
        }
        _ => {}
    }
}

struct Ex<'tcx> {
    tcx: TyCtxt<'tcx>,
    root: String,
    ws: Vec<String>,
    strs: Strings,
    tys: Table,
    consts: Table,
    allocs: Table,
    defs: Table,
    spans: Table,
    def_cache: HashMap<DefId, u32>,
    ty_cache: HashMap<Ty<'tcx>, u32>,
    alloc_cache: HashMap<AllocId, u32>,
    cen: Census,
    cur_item: String,
    cur_span: String,
    cur_expanded: bool,
    cur_dest: Option<Local>,
    box_locals: std::collections::HashSet<Local>,
    depth: u32,
    callees: std::collections::HashSet<DefId>,
    /// Writing a monomorphised instance (section 5.8): calls resolve in the empty typing environment.
    mono: bool,
}

const STD_CRATES: &[&str] = &[
    "core", "alloc", "std", "proc_macro", "panic_unwind", "panic_abort", "compiler_builtins", "unwind", "test",
    "hashbrown", "rustc_std_workspace_core", "rustc_std_workspace_alloc", "rustc_std_workspace_std",
    "std_detect", "rustc_demangle", "addr2line", "gimli", "object", "memchr", "miniz_oxide", "adler2", "cfg_if",
    "libc",
];

fn def_kind_code(k: DefKind) -> u8 {
    match k {
        DefKind::Mod => 0,
        DefKind::Struct => 1,
        DefKind::Union => 2,
        DefKind::Enum => 3,
        DefKind::Variant => 4,
        DefKind::Trait => 5,
        DefKind::TyAlias => 6,
        DefKind::ForeignTy => 7,
        DefKind::TraitAlias => 8,
        DefKind::AssocTy => 9,
        DefKind::TyParam => 10,
        DefKind::Fn => 11,
        DefKind::Const { .. } => 12,
        DefKind::ConstParam => 13,
        DefKind::Static { mutability, .. } => {
            if mutability == rustc_ast::Mutability::Mut {
                15
            } else {
                14
            }
        }
        DefKind::Ctor(..) => 16,
        DefKind::AssocFn => 17,
        DefKind::AssocConst { .. } => 18,
        DefKind::Macro(..) => 19,
        DefKind::ExternCrate => 20,
        DefKind::Use => 21,
        DefKind::ForeignMod => 22,
        DefKind::AnonConst => 23,
        DefKind::InlineConst => 24,
        DefKind::OpaqueTy => 25,
        DefKind::Field => 26,
        DefKind::LifetimeParam => 27,
        DefKind::GlobalAsm => 28,
        DefKind::Impl { .. } => 29,
        DefKind::Closure => 30,
        DefKind::SyntheticCoroutineBody => 31,
    }
}

fn kind_name(c: u8) -> &'static str {
    match c {
        1 => "struct",
        2 => "union",
        3 => "enum",
        4 => "variant",
        5 => "trait",
        6 => "type_alias",
        7 => "foreign_ty",
        9 => "assoc_ty",
        11 => "fn",
        12 => "const",
        14 => "static",
        15 => "static_mut",
        16 => "ctor",
        17 => "assoc_fn",
        18 => "assoc_const",
        24 => "inline_const",
        25 => "opaque_ty",
        30 => "closure",
        _ => "other",
    }
}

// Class codes of a def reference.
pub const CLASS_LOCAL: u8 = 0;
pub const CLASS_INGEST: u8 = 1;
pub const CLASS_STD: u8 = 2;
pub const CLASS_EFFECT: u8 = 3;
pub const CLASS_FOREIGN: u8 = 4;

/// The crates named in `NOEMA_MODEL_CRATES` (comma separated, underscore names): third-party crates whose items are
/// library models of the trusted base (`generic_array`, WG-6519), classed as `std_model` like the standard library's.
pub fn model_crates() -> &'static [String] {
    static M: std::sync::OnceLock<Vec<String>> = std::sync::OnceLock::new();
    M.get_or_init(|| {
        std::env::var("NOEMA_MODEL_CRATES")
            .unwrap_or_default()
            .split(',')
            .filter(|s| !s.is_empty())
            .map(|s| s.to_string())
            .collect()
    })
}

fn is_model_crate(name: &str) -> bool {
    model_crates().iter().any(|m| m == name)
}

/// The items named in `NOEMA_MODEL_ITEMS` (comma separated unique paths): single items of a workspace crate that are
/// library models of the trusted base (the pointer casts of `block_buffer` and `sha2`, WG-6519).  They are
/// `std_model` (reason `model_item`) everywhere, their own crate included; their bodies, and their closures', are
/// not written, and they get no instances.
pub fn model_items() -> &'static [String] {
    static M: std::sync::OnceLock<Vec<String>> = std::sync::OnceLock::new();
    M.get_or_init(|| {
        std::env::var("NOEMA_MODEL_ITEMS")
            .unwrap_or_default()
            .split(',')
            .filter(|s| !s.is_empty())
            .map(|s| s.to_string())
            .collect()
    })
}

fn is_model_item(path: &str) -> bool {
    model_items().iter().any(|m| path == m || (path.starts_with(m.as_str()) && path[m.len()..].starts_with("::{")))
}

fn class_name(c: u8) -> &'static str {
    match c {
        0 => "local",
        1 => "ingest",
        2 => "std_model",
        3 => "effect",
        _ => "foreign",
    }
}

fn effect_reason(p: &str) -> Option<&'static str> {
    let pats: &[(&str, &'static str)] = &[
        ("std::fs", "fs"),
        ("std::process", "process"),
        ("std::env", "env"),
        ("std::net", "net"),
        ("std::thread", "thread"),
        ("std::time::SystemTime", "time"),
        ("std::time::Instant", "time"),
        ("std::os::", "os"),
        ("std::io::stdio", "stdio"),
        ("std::io::Stdin", "stdio"),
        ("std::io::Stdout", "stdio"),
        ("std::io::Stderr", "stdio"),
        ("std::io::stdin", "stdio"),
        ("std::io::stdout", "stdio"),
        ("std::io::stderr", "stdio"),
        ("std::io::_print", "stdio"),
        ("std::io::_eprint", "stdio"),
        ("std::path::Path::exists", "fs"),
        ("std::path::Path::is_file", "fs"),
        ("std::path::Path::is_dir", "fs"),
        ("std::path::Path::metadata", "fs"),
        ("std::path::Path::canonicalize", "fs"),
        ("std::path::Path::read_dir", "fs"),
        ("std::path::Path::try_exists", "fs"),
        ("std::path::Path::symlink_metadata", "fs"),
        ("std::alloc::System", "alloc"),
        ("std::process::", "process"),
        ("std::sync::mpsc", "thread"),
        ("std::sync::Mutex", "sync"),
        ("std::sync::RwLock", "sync"),
        ("std::sync::Condvar", "sync"),
        ("std::sync::Barrier", "sync"),
        ("std::panic::catch_unwind", "panic_catch"),
        ("std::panicking", "panic_catch"),
        ("std::backtrace", "backtrace"),
    ];
    for (k, r) in pats {
        if p.contains(k) {
            return Some(r);
        }
    }
    None
}

fn adt_watch(p: &str) -> Option<(&'static str, &'static str)> {
    // (category, name)
    let last = |s: &str| p.contains(s);
    for n in ["RefCell", "OnceCell", "LazyCell", "UnsafeCell", "SyncUnsafeCell"] {
        if (p.starts_with("std::cell::") || p.starts_with("core::cell::")) && p.ends_with(n) || (last("::cell::") && p.contains(n)) {
            return Some(("interior_mutability", n));
        }
    }
    if (p.starts_with("std::cell::") || p.starts_with("core::cell::")) && (p.ends_with("::Cell") || p.contains("::Cell<")) {
        return Some(("interior_mutability", "Cell"));
    }
    if p.contains("::atomic::Atomic") {
        return Some(("atomic", "Atomic"));
    }
    for n in ["Mutex", "RwLock", "OnceLock", "LazyLock", "Condvar", "Barrier", "Once"] {
        if p.starts_with("std::sync::") && (p.ends_with(&format!("::{}", n)) || p.contains(&format!("::{}<", n))) {
            return Some(("shared_state", n));
        }
    }
    for n in ["Sender", "Receiver", "SyncSender"] {
        if p.starts_with("std::sync::mpsc") && p.contains(n) {
            return Some(("shared_state", "mpsc"));
        }
    }
    if p.starts_with("std::thread") {
        return Some(("thread", "thread"));
    }
    if p == "std::sync::Arc" || p.starts_with("std::sync::Arc<") || p == "alloc::sync::Arc" {
        return Some(("shared_ownership", "Arc"));
    }
    if p == "std::rc::Rc" || p == "alloc::rc::Rc" {
        return Some(("shared_ownership", "Rc"));
    }
    None
}

const UNORDERED_METHODS: &[&str] = &[
    "iter", "iter_mut", "into_iter", "keys", "values", "values_mut", "into_keys", "into_values", "drain", "retain",
    "extract_if", "next", "fold", "for_each", "extend",
];

impl<'tcx> Ex<'tcx> {
    fn s(&mut self, s: &str) -> u32 {
        self.strs.s(s)
    }

    fn is_ws_crate(&self, name: &str) -> bool {
        if self.ws.is_empty() {
            name.starts_with("nyn_")
        } else {
            self.ws.iter().any(|w| w == name)
        }
    }

    fn classify(&self, def: DefId, display: &str, kind: u8) -> (u8, &'static str) {
        if !model_items().is_empty() && is_model_item(&self.unique_path(def)) {
            return (CLASS_STD, "model_item");
        }
        if def.krate == LOCAL_CRATE {
            return (CLASS_LOCAL, "this_crate");
        }
        let cname = self.tcx.crate_name(def.krate).to_string();
        if self.tcx.is_foreign_item(def) {
            return (CLASS_FOREIGN, "extern_block");
        }
        if STD_CRATES.contains(&cname.as_str()) {
            if let Some(r) = effect_reason(display) {
                return (CLASS_EFFECT, r);
            }
            if kind == 15 {
                return (CLASS_STD, "static_mut");
            }
            return (CLASS_STD, "std");
        }
        if is_model_crate(&cname) {
            return (CLASS_STD, "model_crate");
        }
        if self.is_ws_crate(&cname) {
            return (CLASS_INGEST, "workspace_crate");
        }
        (CLASS_FOREIGN, "third_party_crate")
    }

    fn unique_path(&self, def: DefId) -> String {
        let dp = self.tcx.def_path(def);
        format!("{}{}", self.tcx.crate_name(def.krate), dp.to_string_no_crate_verbose())
    }

    fn defref(&mut self, def: DefId) -> u32 {
        if let Some(i) = self.def_cache.get(&def) {
            return *i;
        }
        let tcx = self.tcx;
        let kind = def_kind_code(tcx.def_kind(def));
        let display = tcx.def_path_str(def);
        let (class, reason) = self.classify(def, &display, kind);
        let uniq = self.unique_path(def);
        let cname = tcx.crate_name(def.krate).to_string();
        let mut w = W::default();
        w.u8(kind);
        w.u8(class);
        let c = self.s(&cname);
        w.n(c as usize);
        let u = self.s(&uniq);
        w.n(u as usize);
        let d = self.s(&display);
        w.n(d as usize);
        let i = self.defs.intern(w.b);
        self.def_cache.insert(def, i);
        if class != CLASS_LOCAL {
            let e = self.cen.ext.entry(uniq.clone()).or_insert_with(|| Ext {
                display: display.clone(),
                kind: kind_name(kind).to_string(),
                class: class_name(class),
                reason,
                krate: cname.clone(),
                calls: 0,
                refs: 0,
            });
            e.refs += 1;
        }
        i
    }

    fn note_call(&mut self, def: DefId) {
        if def.krate != LOCAL_CRATE {
            let uniq = self.unique_path(def);
            if let Some(e) = self.cen.ext.get_mut(&uniq) {
                e.calls += 1;
            }
        }
    }

    fn span(&mut self, sp: Span) -> u32 {
        self.cur_expanded = sp.from_expansion();
        let sp = sp.source_callsite();
        let sm = self.tcx.sess.source_map();
        let lo = sm.lookup_char_pos(sp.lo());
        let hi = sm.lookup_char_pos(sp.hi());
        let mut name = format!("{}", lo.file.name.prefer_local_unconditionally()).replace('\\', "/");
        if !self.root.is_empty() {
            if let Some(r) = name.strip_prefix(&self.root) {
                name = r.trim_start_matches('/').to_string();
            }
        }
        let mut w = W::default();
        let f = self.s(&name);
        w.n(f as usize);
        w.n(lo.line);
        w.n(lo.col.0);
        w.n(hi.line);
        w.n(hi.col.0);
        let i = self.spans.intern(w.b);
        self.cur_span = format!("{}:{}:{}", name, lo.line, lo.col.0 + 1);
        i
    }

    fn span_text(&self, sp: Span) -> String {
        let sp = sp.source_callsite();
        let sm = self.tcx.sess.source_map();
        let lo = sm.lookup_char_pos(sp.lo());
        let mut name = format!("{}", lo.file.name.prefer_local_unconditionally()).replace('\\', "/");
        if !self.root.is_empty() {
            if let Some(r) = name.strip_prefix(&self.root) {
                name = r.trim_start_matches('/').to_string();
            }
        }
        format!("{}:{}:{}", name, lo.line, lo.col.0 + 1)
    }

    // ---------------------------------------------------------------- types
    fn args(&mut self, w: &mut W, args: GenericArgsRef<'tcx>) {
        w.n(args.len());
        for a in args.iter() {
            match a.kind() {
                GenericArgKind::Lifetime(_) => w.u8(0),
                GenericArgKind::Type(t) => {
                    w.u8(1);
                    let i = self.ty(t);
                    w.n(i as usize);
                }
                GenericArgKind::Const(c) => {
                    w.u8(2);
                    let i = self.konst(c);
                    w.n(i as usize);
                }
            }
        }
    }

    fn term(&mut self, w: &mut W, t: ty::Term<'tcx>) {
        match t.kind() {
            ty::TermKind::Ty(t) => {
                w.u8(1);
                let i = self.ty(t);
                w.n(i as usize);
            }
            ty::TermKind::Const(c) => {
                w.u8(2);
                let i = self.konst(c);
                w.n(i as usize);
            }
        }
    }

    fn sig_tys(&mut self, w: &mut W, inputs_output: &[Ty<'tcx>]) {
        w.n(inputs_output.len());
        for t in inputs_output {
            let i = self.ty(*t);
            w.n(i as usize);
        }
    }

    fn ty(&mut self, t: Ty<'tcx>) -> u32 {
        if let Some(i) = self.ty_cache.get(&t) {
            return *i;
        }
        let mut w = W::default();
        match t.kind() {
            TyKind::Bool => w.u8(0),
            TyKind::Char => w.u8(1),
            TyKind::Int(i) => {
                w.u8(2);
                w.u8(match i {
                    ty::IntTy::Isize => 0,
                    ty::IntTy::I8 => 1,
                    ty::IntTy::I16 => 2,
                    ty::IntTy::I32 => 3,
                    ty::IntTy::I64 => 4,
                    ty::IntTy::I128 => 5,
                });
            }
            TyKind::Uint(i) => {
                w.u8(3);
                w.u8(match i {
                    ty::UintTy::Usize => 0,
                    ty::UintTy::U8 => 1,
                    ty::UintTy::U16 => 2,
                    ty::UintTy::U32 => 3,
                    ty::UintTy::U64 => 4,
                    ty::UintTy::U128 => 5,
                });
            }
            TyKind::Float(f) => {
                w.u8(4);
                w.u8(match f {
                    ty::FloatTy::F16 => 0,
                    ty::FloatTy::F32 => 1,
                    ty::FloatTy::F64 => 2,
                    ty::FloatTy::F128 => 3,
                });
            }
            TyKind::Adt(def, args) => {
                w.u8(5);
                let d = self.defref(def.did());
                w.n(d as usize);
                self.args(&mut w, args);
            }
            TyKind::Foreign(d) => {
                w.u8(6);
                let d = self.defref(*d);
                w.n(d as usize);
            }
            TyKind::Str => w.u8(7),
            TyKind::Array(e, c) => {
                w.u8(8);
                let e = self.ty(*e);
                w.n(e as usize);
                let c = self.konst(*c);
                w.n(c as usize);
            }
            TyKind::Pat(e, _) => {
                w.u8(9);
                let e = self.ty(*e);
                w.n(e as usize);
            }
            TyKind::Slice(e) => {
                w.u8(10);
                let e = self.ty(*e);
                w.n(e as usize);
            }
            TyKind::RawPtr(e, m) => {
                w.u8(11);
                w.u8(m.is_mut() as u8);
                let e = self.ty(*e);
                w.n(e as usize);
            }
            TyKind::Ref(_, e, m) => {
                w.u8(12);
                w.u8(m.is_mut() as u8);
                let e = self.ty(*e);
                w.n(e as usize);
            }
            TyKind::FnDef(d, args) => {
                w.u8(13);
                let d = self.defref(*d);
                w.n(d as usize);
                self.args(&mut w, args);
            }
            TyKind::FnPtr(sig_tys, hdr) => {
                w.u8(14);
                w.u8(hdr.safety.is_unsafe() as u8);
                w.u8(hdr.c_variadic as u8);
                let abi = format!("{:?}", hdr.abi);
                let a = self.s(&abi);
                w.n(a as usize);
                let tys: Vec<Ty<'tcx>> = sig_tys.skip_binder().inputs_and_output.iter().collect();
                self.sig_tys(&mut w, &tys);
            }
            TyKind::UnsafeBinder(_) => w.u8(15),
            TyKind::Dynamic(preds, _) => {
                w.u8(16);
                w.n(preds.len());
                for p in preds.iter() {
                    match p.skip_binder() {
                        ty::ExistentialPredicate::Trait(tr) => {
                            w.u8(0);
                            let d = self.defref(tr.def_id);
                            w.n(d as usize);
                            self.args(&mut w, tr.args);
                        }
                        ty::ExistentialPredicate::Projection(pr) => {
                            w.u8(1);
                            let d = self.defref(pr.def_id);
                            w.n(d as usize);
                            self.args(&mut w, pr.args);
                            self.term(&mut w, pr.term);
                        }
                        ty::ExistentialPredicate::AutoTrait(d) => {
                            w.u8(2);
                            let d = self.defref(d);
                            w.n(d as usize);
                        }
                    }
                }
            }
            TyKind::Closure(d, args) => {
                w.u8(17);
                let d = self.defref(*d);
                w.n(d as usize);
                self.args(&mut w, args);
            }
            TyKind::CoroutineClosure(d, args) => {
                w.u8(18);
                let d = self.defref(*d);
                w.n(d as usize);
                self.args(&mut w, args);
            }
            TyKind::Coroutine(d, args) => {
                w.u8(19);
                let d = self.defref(*d);
                w.n(d as usize);
                self.args(&mut w, args);
            }
            TyKind::CoroutineWitness(d, args) => {
                w.u8(20);
                let d = self.defref(*d);
                w.n(d as usize);
                self.args(&mut w, args);
            }
            TyKind::Never => w.u8(21),
            TyKind::Tuple(ts) => {
                w.u8(22);
                let v: Vec<Ty<'tcx>> = ts.iter().collect();
                self.sig_tys(&mut w, &v);
            }
            TyKind::Alias(alias) => {
                w.u8(23);
                let (kc, did) = match alias.kind {
                    ty::AliasTyKind::Projection { def_id } => (0u8, def_id),
                    ty::AliasTyKind::Inherent { def_id } => (1, def_id),
                    ty::AliasTyKind::Opaque { def_id } => (2, def_id),
                    ty::AliasTyKind::Free { def_id } => (3, def_id),
                };
                w.u8(kc);
                let d = self.defref(did);
                w.n(d as usize);
                self.args(&mut w, alias.args);
            }
            TyKind::Param(p) => {
                w.u8(24);
                w.n(p.index as usize);
                let n = self.s(p.name.as_str());
                w.n(n as usize);
            }
            TyKind::Bound(..) => w.u8(25),
            TyKind::Placeholder(_) => w.u8(26),
            TyKind::Infer(_) => w.u8(27),
            TyKind::Error(_) => w.u8(28),
        }
        let i = self.tys.intern(w.b);
        self.ty_cache.insert(t, i);
        i
    }

    fn konst(&mut self, c: ty::Const<'tcx>) -> u32 {
        let mut w = W::default();
        match c.kind() {
            ty::ConstKind::Value(v) => {
                w.u8(0);
                let t = self.ty(v.ty);
                w.n(t as usize);
                self.valtree(&mut w, v);
            }
            ty::ConstKind::Param(p) => {
                w.u8(1);
                w.n(p.index as usize);
                let n = self.s(p.name.as_str());
                w.n(n as usize);
            }
            ty::ConstKind::Unevaluated(u) => {
                w.u8(2);
                let d = self.defref(u.def);
                w.n(d as usize);
                self.args(&mut w, u.args);
            }
            ty::ConstKind::Infer(_) => w.u8(3),
            ty::ConstKind::Bound(..) => w.u8(4),
            ty::ConstKind::Placeholder(_) => w.u8(5),
            ty::ConstKind::Error(_) => w.u8(6),
            ty::ConstKind::Expr(_) => w.u8(7),
        }
        self.consts.intern(w.b)
    }

    fn valtree(&mut self, w: &mut W, v: ty::Value<'tcx>) {
        if let Some(leaf) = v.try_to_leaf() {
            w.u8(0);
            w.u8(leaf.size().bytes() as u8);
            w.u(leaf.to_bits_unchecked());
        } else if let Some(br) = v.try_to_branch() {
            w.u8(1);
            w.n(br.len());
            for c in br {
                let k = self.konst(*c);
                w.n(k as usize);
            }
        } else {
            w.u8(2);
        }
    }

    // --------------------------------------------------------------- allocs
    fn alloc(&mut self, id: AllocId) -> u32 {
        if let Some(i) = self.alloc_cache.get(&id) {
            return *i;
        }
        self.depth += 1;
        let mut w = W::default();
        if self.depth > 64 {
            w.u8(9);
        } else {
            match self.tcx.global_alloc(id) {
                GlobalAlloc::Memory(m) => {
                    let a = m.inner();
                    w.u8(0);
                    w.u8(a.mutability.is_mut() as u8);
                    w.n(a.align.bytes() as usize);
                    let len = a.len();
                    w.n(len);
                    let raw = a.inspect_with_uninit_and_ptr_outside_interpreter(0..len);
                    let mut bytes = raw.to_vec();
                    // uninitialised bytes are exported as 0 and listed as runs, so the blob never depends on their content
                    let mut runs: Vec<(usize, usize)> = Vec::new();
                    for i in 0..len {
                        if !a.init_mask().get(rustc_abi::Size::from_bytes(i)) {
                            bytes[i] = 0;
                            match runs.last_mut() {
                                Some(r) if r.0 + r.1 == i => r.1 += 1,
                                _ => runs.push((i, 1)),
                            }
                        }
                    }
                    w.b.extend_from_slice(&bytes);
                    w.n(runs.len());
                    for (st, ln) in runs {
                        w.n(st);
                        w.n(ln);
                    }
                    let mut rel: Vec<(usize, AllocId, u64)> = Vec::new();
                    for (off, prov) in a.provenance().ptrs().iter() {
                        rel.push((off.bytes() as usize, prov.alloc_id(), 0));
                    }
                    w.n(rel.len());
                    for (off, aid, _) in rel {
                        w.n(off);
                        let t = self.alloc(aid);
                        w.n(t as usize);
                    }
                }
                GlobalAlloc::Static(d) => {
                    w.u8(1);
                    let dd = self.defref(d);
                    w.n(dd as usize);
                    let is_mut = self.tcx.is_mutable_static(d) as u8;
                    w.u8(is_mut);
                    self.cen.unsafe_sites.push(Site {
                        cat: "static_ref".into(),
                        name: if is_mut == 1 { "static_mut".into() } else { "static".into() },
                        item: self.cur_item.clone(),
                        span: self.cur_span.clone(),
                    });
                }
                GlobalAlloc::Function { instance } => {
                    w.u8(2);
                    let d = self.defref(instance.def_id());
                    w.n(d as usize);
                    self.args(&mut w, instance.args);
                }
                GlobalAlloc::VTable(t, _) => {
                    w.u8(3);
                    let ti = self.ty(t);
                    w.n(ti as usize);
                }
                GlobalAlloc::TypeId { .. } => w.u8(4),
            }
        }
        self.depth -= 1;
        let i = self.allocs.intern(w.b);
        self.alloc_cache.insert(id, i);
        i
    }

    // ---------------------------------------------------------------- mir
    fn place(&mut self, w: &mut W, p: Place<'tcx>, body: &Body<'tcx>) {
        w.n(p.local.index());
        w.n(p.projection.len());
        let mut cur_ty = body.local_decls[p.local].ty;
        for e in p.projection.iter() {
            match e {
                ProjectionElem::Deref => {
                    w.u8(0);
                    if cur_ty.is_raw_ptr() && self.box_locals.contains(&p.local) {
                        self.cen.unsafe_sites.push(Site {
                            cat: "box_deref_lowering".into(),
                            name: "not_unsafe_box_elaboration".into(),
                            item: self.cur_item.clone(),
                            span: self.cur_span.clone(),
                        });
                    } else if cur_ty.is_raw_ptr() {
                        self.cen.unsafe_sites.push(Site {
                            cat: "raw_deref".into(),
                            name: self.nm("deref_raw_ptr"),
                            item: self.cur_item.clone(),
                            span: self.cur_span.clone(),
                        });
                    }
                }
                ProjectionElem::Field(f, t) => {
                    w.u8(1);
                    w.n(f.index());
                    let ti = self.ty(t);
                    w.n(ti as usize);
                    if cur_ty.is_union() {
                        self.cen.unsafe_sites.push(Site {
                            cat: "union_field".into(),
                            name: self.nm("union_field_access"),
                            item: self.cur_item.clone(),
                            span: self.cur_span.clone(),
                        });
                    }
                }
                ProjectionElem::Index(l) => {
                    w.u8(2);
                    w.n(l.index());
                }
                ProjectionElem::ConstantIndex { offset, min_length, from_end } => {
                    w.u8(3);
                    w.n(offset as usize);
                    w.n(min_length as usize);
                    w.bool(from_end);
                }
                ProjectionElem::Subslice { from, to, from_end } => {
                    w.u8(4);
                    w.n(from as usize);
                    w.n(to as usize);
                    w.bool(from_end);
                }
                ProjectionElem::Downcast(_, v) => {
                    w.u8(5);
                    w.n(v.index());
                }
                ProjectionElem::OpaqueCast(t) => {
                    w.u8(6);
                    let ti = self.ty(t);
                    w.n(ti as usize);
                }
                ProjectionElem::UnwrapUnsafeBinder(t) => {
                    w.u8(7);
                    let ti = self.ty(t);
                    w.n(ti as usize);
                }
            }
            cur_ty = e_ty(self.tcx, cur_ty, e);
        }
    }

    fn operand(&mut self, w: &mut W, o: &Operand<'tcx>, body: &Body<'tcx>) {
        match o {
            Operand::Copy(p) => {
                w.u8(0);
                self.place(w, *p, body);
            }
            Operand::Move(p) => {
                w.u8(1);
                self.place(w, *p, body);
            }
            Operand::Constant(c) => {
                w.u8(2);
                self.const_operand(w, c);
            }
            Operand::RuntimeChecks(rc) => {
                w.u8(3);
                w.u8(match rc {
                    RuntimeChecks::UbChecks => 0,
                    RuntimeChecks::ContractChecks => 1,
                    RuntimeChecks::OverflowChecks => 2,
                });
            }
        }
    }

    fn const_operand(&mut self, w: &mut W, c: &ConstOperand<'tcx>) {
        if let TyKind::FnDef(d, _) = c.const_.ty().kind() {
            self.callees.insert(*d);
        }
        match c.const_ {
            Const::Ty(t, k) => {
                w.u8(0);
                let ti = self.ty(t);
                w.n(ti as usize);
                let ki = self.konst(k);
                w.n(ki as usize);
            }
            Const::Unevaluated(u, t) => {
                w.u8(1);
                let ti = self.ty(t);
                w.n(ti as usize);
                let d = self.defref(u.def);
                w.n(d as usize);
                self.args(w, u.args);
                match u.promoted {
                    None => w.u8(0),
                    Some(p) => {
                        w.u8(1);
                        w.n(p.index());
                    }
                }
            }
            Const::Val(v, t) => {
                w.u8(2);
                let ti = self.ty(t);
                w.n(ti as usize);
                self.const_value(w, v);
            }
        }
        // span of the constant is not exported: it carries no semantics
    }

    fn const_value(&mut self, w: &mut W, v: ConstValue) {
        match v {
            ConstValue::Scalar(Scalar::Int(i)) => {
                w.u8(0);
                w.u8(i.size().bytes() as u8);
                w.u(i.to_bits_unchecked());
            }
            ConstValue::Scalar(Scalar::Ptr(p, _)) => {
                w.u8(1);
                let (prov, off) = p.prov_and_relative_offset();
                let a = self.alloc(prov.alloc_id());
                w.n(a as usize);
                w.n(off.bytes() as usize);
            }
            ConstValue::ZeroSized => w.u8(2),
            ConstValue::Slice { alloc_id, meta } => {
                w.u8(3);
                let a = self.alloc(alloc_id);
                w.n(a as usize);
                w.u(meta as u128);
            }
            ConstValue::Indirect { alloc_id, offset } => {
                w.u8(4);
                let a = self.alloc(alloc_id);
                w.n(a as usize);
                w.n(offset.bytes() as usize);
            }
        }
    }

    fn note_ty_gaps(&mut self, t: Ty<'tcx>, col: usize) {
        for a in t.walk() {
            if let GenericArgKind::Type(t) = a.kind() {
                let name: Option<&str> = match t.kind() {
                    TyKind::Int(ty::IntTy::I8) => Some("i8"),
                    TyKind::Int(ty::IntTy::I16) => Some("i16"),
                    TyKind::Int(ty::IntTy::I128) => Some("i128"),
                    TyKind::Uint(ty::UintTy::U128) => Some("u128"),
                    TyKind::Char => Some("char"),
                    TyKind::Uint(ty::UintTy::Usize) => Some("usize"),
                    TyKind::Int(ty::IntTy::Isize) => Some("isize"),
                    TyKind::Float(ty::FloatTy::F16) => Some("f16"),
                    TyKind::Float(ty::FloatTy::F128) => Some("f128"),
                    _ => None,
                };
                if let Some(n) = name {
                    self.cen.gaps.entry(n.to_string()).or_insert([0; 5])[col] += 1;
                }
                let shape: Option<&'static str> = match t.kind() {
                    TyKind::Ref(_, _, m) => Some(if m.is_mut() { "ref_mut" } else { "ref_shared" }),
                    TyKind::RawPtr(..) => Some("raw_ptr"),
                    TyKind::Slice(_) => Some("slice"),
                    TyKind::Tuple(ts) if !ts.is_empty() => Some("tuple"),
                    TyKind::FnPtr(..) => Some("fn_ptr"),
                    TyKind::Dynamic(..) => Some("dyn"),
                    TyKind::Closure(..) => Some("closure"),
                    TyKind::Never => Some("never"),
                    TyKind::Array(..) => Some("array_fixed"),
                    TyKind::Str => Some("str_unsized"),
                    TyKind::Float(_) => Some("float"),
                    _ => None,
                };
                if let Some(s) = shape {
                    if col == 0 {
                        *self.cen.shapes.entry(s).or_insert(0) += 1;
                    }
                }
                if let TyKind::Adt(def, _) = t.kind() {
                    let p = self.tcx.def_path_str(def.did());
                    if let Some((cat, n)) = adt_watch(&p) {
                        if col == 0 || col == 1 {
                            let it = self.cur_item.clone();
                            let sp = self.cur_span.clone();
                            self.cen.shared_sites.push(Site {
                                cat: cat.into(),
                                name: format!("{} in {}", n, if col == 0 { "local" } else { "field" }),
                                item: it,
                                span: sp,
                            });
                        }
                    }
                    if col == 0 && (p.ends_with("HashMap") || p.ends_with("HashSet")) && p.starts_with("std::") {
                        // type mention only; iteration sites are recorded at calls
                    }
                }
            }
        }
    }

    fn nm(&self, base: &str) -> String {
        format!("{}:{}", base, if self.cur_expanded { "expanded" } else { "written" })
    }

    fn bump(map: &mut BTreeMap<&'static str, u64>, k: &'static str) {
        *map.entry(k).or_insert(0) += 1;
    }

    fn unwind(&mut self, w: &mut W, u: &UnwindAction) {
        match u {
            UnwindAction::Continue => w.u8(0),
            UnwindAction::Unreachable => w.u8(1),
            UnwindAction::Terminate(r) => {
                w.u8(2);
                w.u8(match r {
                    UnwindTerminateReason::Abi => 0,
                    UnwindTerminateReason::InCleanup => 1,
                });
            }
            UnwindAction::Cleanup(b) => {
                w.u8(3);
                w.n(b.index());
            }
        }
    }

    fn rvalue(&mut self, w: &mut W, r: &Rvalue<'tcx>, body: &Body<'tcx>) {
        match r {
            Rvalue::Use(o) => {
                Self::bump(&mut self.cen.rvalue_kinds, "use");
                w.u8(0);
                self.operand(w, o, body);
            }
            Rvalue::Repeat(o, c) => {
                Self::bump(&mut self.cen.rvalue_kinds, "repeat");
                w.u8(1);
                self.operand(w, o, body);
                let k = self.konst(*c);
                w.n(k as usize);
            }
            Rvalue::Ref(_, bk, p) => {
                Self::bump(&mut self.cen.rvalue_kinds, "ref");
                w.u8(2);
                w.u8(match bk {
                    BorrowKind::Shared => 0,
                    BorrowKind::Fake(FakeBorrowKind::Shallow) => 1,
                    BorrowKind::Fake(FakeBorrowKind::Deep) => 2,
                    BorrowKind::Mut { kind: MutBorrowKind::Default } => 3,
                    BorrowKind::Mut { kind: MutBorrowKind::TwoPhaseBorrow } => 4,
                    BorrowKind::Mut { kind: MutBorrowKind::ClosureCapture } => 5,
                });
                self.place(w, *p, body);
            }
            Rvalue::ThreadLocalRef(d) => {
                Self::bump(&mut self.cen.rvalue_kinds, "thread_local_ref");
                w.u8(3);
                let di = self.defref(*d);
                w.n(di as usize);
                self.cen.shared_sites.push(Site {
                    cat: "thread".into(),
                    name: "thread_local".into(),
                    item: self.cur_item.clone(),
                    span: self.cur_span.clone(),
                });
            }
            Rvalue::RawPtr(k, p) => {
                Self::bump(&mut self.cen.rvalue_kinds, "raw_ptr");
                w.u8(4);
                w.u8(match k {
                    RawPtrKind::Mut => 0,
                    RawPtrKind::Const => 1,
                    RawPtrKind::FakeForPtrMetadata => 2,
                });
                self.place(w, *p, body);
            }
            Rvalue::Cast(k, o, t) => {
                Self::bump(&mut self.cen.rvalue_kinds, "cast");
                w.u8(5);
                match k {
                    CastKind::PointerExposeProvenance => w.u8(0),
                    CastKind::PointerWithExposedProvenance => w.u8(1),
                    CastKind::PointerCoercion(pc, src) => {
                        w.u8(2);
                        use rustc_middle::ty::adjustment::PointerCoercion as PC;
                        w.u8(match pc {
                            PC::ReifyFnPointer(_) => 0,
                            PC::UnsafeFnPointer => 1,
                            PC::ClosureFnPointer(_) => 2,
                            PC::MutToConstPointer => 3,
                            PC::ArrayToPointer => 4,
                            PC::Unsize => 5,
                        });
                        w.u8(match src {
                            CoercionSource::AsCast => 0,
                            CoercionSource::Implicit => 1,
                        });
                    }
                    CastKind::IntToInt => w.u8(3),
                    CastKind::FloatToInt => w.u8(4),
                    CastKind::FloatToFloat => w.u8(5),
                    CastKind::IntToFloat => w.u8(6),
                    CastKind::PtrToPtr => w.u8(7),
                    CastKind::FnPtrToPtr => w.u8(8),
                    CastKind::Transmute => {
                        w.u8(9);
                        let opty = o.ty(&body.local_decls, self.tcx);
                        let is_box_ptr = matches!(opty.kind(), TyKind::Adt(def, _) if {
                            let p = self.tcx.def_path_str(def.did());
                            p.ends_with("::NonNull") || p.ends_with("::Unique") || p.contains("NonNull<") || p.contains("Unique<")
                        }) && t.is_raw_ptr();
                        if is_box_ptr {
                            if let Some(l) = self.cur_dest {
                                self.box_locals.insert(l);
                            }
                        } else {
                        self.cen.unsafe_sites.push(Site {
                            cat: "transmute".into(),
                            name: self.nm("transmute_cast"),
                            item: self.cur_item.clone(),
                            span: self.cur_span.clone(),
                        });
                        }
                    }
                    CastKind::Subtype => w.u8(10),
                }
                self.operand(w, o, body);
                let ti = self.ty(*t);
                w.n(ti as usize);
                self.note_ty_gaps(*t, 3);
            }
            Rvalue::BinaryOp(op, ab) => {
                Self::bump(&mut self.cen.rvalue_kinds, "binary_op");
                w.u8(6);
                w.u8(match op {
                    BinOp::Add => 0,
                    BinOp::AddUnchecked => 1,
                    BinOp::AddWithOverflow => 2,
                    BinOp::Sub => 3,
                    BinOp::SubUnchecked => 4,
                    BinOp::SubWithOverflow => 5,
                    BinOp::Mul => 6,
                    BinOp::MulUnchecked => 7,
                    BinOp::MulWithOverflow => 8,
                    BinOp::Div => 9,
                    BinOp::Rem => 10,
                    BinOp::BitXor => 11,
                    BinOp::BitAnd => 12,
                    BinOp::BitOr => 13,
                    BinOp::Shl => 14,
                    BinOp::ShlUnchecked => 15,
                    BinOp::Shr => 16,
                    BinOp::ShrUnchecked => 17,
                    BinOp::Eq => 18,
                    BinOp::Lt => 19,
                    BinOp::Le => 20,
                    BinOp::Ne => 21,
                    BinOp::Ge => 22,
                    BinOp::Gt => 23,
                    BinOp::Cmp => 24,
                    BinOp::Offset => 25,
                });
                self.operand(w, &ab.0, body);
                self.operand(w, &ab.1, body);
            }
            Rvalue::UnaryOp(op, o) => {
                Self::bump(&mut self.cen.rvalue_kinds, "unary_op");
                w.u8(7);
                w.u8(match op {
                    UnOp::Not => 0,
                    UnOp::Neg => 1,
                    UnOp::PtrMetadata => 2,
                });
                self.operand(w, o, body);
            }
            Rvalue::Discriminant(p) => {
                Self::bump(&mut self.cen.rvalue_kinds, "discriminant");
                w.u8(8);
                self.place(w, *p, body);
            }
            Rvalue::Aggregate(k, ops) => {
                Self::bump(&mut self.cen.rvalue_kinds, "aggregate");
                w.u8(9);
                match &**k {
                    AggregateKind::Array(t) => {
                        w.u8(0);
                        let ti = self.ty(*t);
                        w.n(ti as usize);
                    }
                    AggregateKind::Tuple => w.u8(1),
                    AggregateKind::Adt(d, v, args, _, active) => {
                        w.u8(2);
                        let di = self.defref(*d);
                        w.n(di as usize);
                        w.n(v.index());
                        self.args(w, args);
                        match active {
                            None => w.u8(0),
                            Some(f) => {
                                w.u8(1);
                                w.n(f.index());
                            }
                        }
                    }
                    AggregateKind::Closure(d, args) => {
                        w.u8(3);
                        let di = self.defref(*d);
                        w.n(di as usize);
                        self.args(w, args);
                    }
                    AggregateKind::Coroutine(d, args) => {
                        w.u8(4);
                        let di = self.defref(*d);
                        w.n(di as usize);
                        self.args(w, args);
                    }
                    AggregateKind::CoroutineClosure(d, args) => {
                        w.u8(5);
                        let di = self.defref(*d);
                        w.n(di as usize);
                        self.args(w, args);
                    }
                    AggregateKind::RawPtr(t, m) => {
                        w.u8(6);
                        let ti = self.ty(*t);
                        w.n(ti as usize);
                        w.u8(m.is_mut() as u8);
                    }
                }
                w.n(ops.len());
                for o in ops.iter() {
                    self.operand(w, o, body);
                }
            }
            Rvalue::CopyForDeref(p) => {
                Self::bump(&mut self.cen.rvalue_kinds, "copy_for_deref");
                w.u8(10);
                self.place(w, *p, body);
            }
            Rvalue::WrapUnsafeBinder(o, t) => {
                Self::bump(&mut self.cen.rvalue_kinds, "wrap_unsafe_binder");
                w.u8(11);
                self.operand(w, o, body);
                let ti = self.ty(*t);
                w.n(ti as usize);
            }
        }
    }

    fn statement(&mut self, w: &mut W, s: &Statement<'tcx>, body: &Body<'tcx>) {
        let sp = self.span(s.source_info.span);
        w.n(sp as usize);
        self.cen.stmts += 1;
        let k: &'static str;
        match &s.kind {
            StatementKind::Assign(b) => {
                k = "assign";
                w.u8(0);
                self.place(w, b.0, body);
                self.cur_dest = if b.0.projection.is_empty() { Some(b.0.local) } else { None };
                self.rvalue(w, &b.1, body);
            }
            StatementKind::FakeRead(b) => {
                k = "fake_read";
                w.u8(1);
                w.u8(match b.0 {
                    FakeReadCause::ForMatchGuard => 0,
                    FakeReadCause::ForMatchedPlace(_) => 1,
                    FakeReadCause::ForGuardBinding => 2,
                    FakeReadCause::ForLet(_) => 3,
                    FakeReadCause::ForIndex => 4,
                });
                self.place(w, b.1, body);
            }
            StatementKind::SetDiscriminant { place, variant_index } => {
                k = "set_discriminant";
                w.u8(2);
                self.place(w, **place, body);
                w.n(variant_index.index());
            }
            StatementKind::StorageLive(l) => {
                k = "storage_live";
                w.u8(3);
                w.n(l.index());
            }
            StatementKind::StorageDead(l) => {
                k = "storage_dead";
                w.u8(4);
                w.n(l.index());
            }
            StatementKind::Retag(rk, p) => {
                k = "retag";
                w.u8(5);
                w.u8(match rk {
                    RetagKind::FnEntry => 0,
                    RetagKind::TwoPhase => 1,
                    RetagKind::Raw => 2,
                    RetagKind::Default => 3,
                });
                self.place(w, **p, body);
            }
            StatementKind::PlaceMention(p) => {
                k = "place_mention";
                w.u8(6);
                self.place(w, **p, body);
            }
            StatementKind::AscribeUserType(b, v) => {
                k = "ascribe_user_type";
                w.u8(7);
                self.place(w, b.0, body);
                w.u8(match v {
                    ty::Variance::Covariant => 0,
                    ty::Variance::Invariant => 1,
                    ty::Variance::Contravariant => 2,
                    ty::Variance::Bivariant => 3,
                });
            }
            StatementKind::Coverage(_) => {
                k = "coverage";
                w.u8(8);
            }
            StatementKind::Intrinsic(i) => {
                k = "intrinsic";
                match &**i {
                    NonDivergingIntrinsic::Assume(o) => {
                        w.u8(9);
                        self.operand(w, o, body);
                    }
                    NonDivergingIntrinsic::CopyNonOverlapping(c) => {
                        w.u8(10);
                        self.operand(w, &c.src, body);
                        self.operand(w, &c.dst, body);
                        self.operand(w, &c.count, body);
                        self.cen.unsafe_sites.push(Site {
                            cat: "intrinsic".into(),
                            name: self.nm("copy_nonoverlapping"),
                            item: self.cur_item.clone(),
                            span: self.cur_span.clone(),
                        });
                    }
                }
            }
            StatementKind::ConstEvalCounter => {
                k = "const_eval_counter";
                w.u8(11);
            }
            StatementKind::Nop => {
                k = "nop";
                w.u8(12);
            }
            StatementKind::BackwardIncompatibleDropHint { place, reason } => {
                k = "backward_incompatible_drop_hint";
                w.u8(13);
                self.place(w, **place, body);
                w.u8(match reason {
                    BackwardIncompatibleDropReason::Edition2024 => 0,
                    _ => 1,
                });
            }
        }
        Self::bump(&mut self.cen.stmt_kinds, k);
    }

    fn resolve_call(&mut self, w: &mut W, func: &Operand<'tcx>, body: &Body<'tcx>, owner: DefId, nargs: usize) {
        let tcx = self.tcx;
        let fty = func.ty(&body.local_decls, tcx);
        match fty.kind() {
            TyKind::FnDef(def, args) => {
                let def = *def;
                let args = *args;
                let typing_env =
                    if self.mono { ty::TypingEnv::fully_monomorphized() } else { ty::TypingEnv::post_analysis(tcx, owner) };
                let eargs = tcx.erase_and_anonymize_regions(args);
                // unsafe callee
                let sig_safety = tcx.fn_sig(def).skip_binder().safety();
                if sig_safety.is_unsafe() {
                    let dp = tcx.def_path_str(def);
                    self.cen.unsafe_sites.push(Site {
                        cat: "unsafe_call".into(),
                        name: self.nm(if dp.contains("transmute") { "transmute" } else { "call_unsafe_fn" }),
                        item: self.cur_item.clone(),
                        span: self.cur_span.clone(),
                    });
                }
                self.callees.insert(def);
                let res = ty::Instance::try_resolve(tcx, typing_env, def, eargs);
                match res {
                    Ok(Some(inst)) => match inst.def {
                        ty::InstanceKind::Item(d) => {
                            self.callees.insert(d);
                            w.u8(1);
                            let di = self.defref(d);
                            w.n(di as usize);
                            self.args(w, inst.args);
                            self.note_call(d);
                            self.call_census(d, inst.args, nargs, body);
                        }
                        ty::InstanceKind::Intrinsic(d) => {
                            self.callees.insert(d);
                            w.u8(4);
                            let di = self.defref(d);
                            w.n(di as usize);
                            self.args(w, inst.args);
                            self.note_call(d);
                            self.call_census(d, inst.args, nargs, body);
                        }
                        ty::InstanceKind::Virtual(d, slot) => {
                            self.callees.insert(d);
                            w.u8(2);
                            let di = self.defref(d);
                            w.n(di as usize);
                            w.n(slot);
                            self.args(w, inst.args);
                            self.note_call(d);
                            self.cen.dyn_calls += 1;
                            self.cen.dyn_call_sites.push(Site {
                                cat: "dyn_call".into(),
                                name: tcx.def_path_str(d),
                                item: self.cur_item.clone(),
                                span: self.cur_span.clone(),
                            });
                        }
                        other => {
                            w.u8(5);
                            let code: u8 = match other {
                                ty::InstanceKind::VTableShim(_) => 1,
                                ty::InstanceKind::ReifyShim(..) => 2,
                                ty::InstanceKind::FnPtrShim(..) => 3,
                                ty::InstanceKind::ClosureOnceShim { .. } => 4,
                                ty::InstanceKind::ConstructCoroutineInClosureShim { .. } => 5,
                                ty::InstanceKind::ThreadLocalShim(_) => 6,
                                ty::InstanceKind::DropGlue(..) => 7,
                                ty::InstanceKind::CloneShim(..) => 8,
                                ty::InstanceKind::FnPtrAddrShim(..) => 9,
                                _ => 99,
                            };
                            w.u8(code);
                            let di = self.defref(def);
                            w.n(di as usize);
                            self.args(w, inst.args);
                            self.note_call(def);
                        }
                    },
                    _ => {
                        // generic: the callee depends on a type parameter, resolved after substitution
                        w.u8(3);
                        let di = self.defref(def);
                        w.n(di as usize);
                        self.args(w, args);
                        self.note_call(def);
                        self.cen.unresolved_calls += 1;
                        self.call_census(def, args, nargs, body);
                    }
                }
            }
            TyKind::FnPtr(..) => {
                w.u8(6);
                self.cen.dyn_call_sites.push(Site {
                    cat: "fn_ptr_call".into(),
                    name: "indirect".into(),
                    item: self.cur_item.clone(),
                    span: self.cur_span.clone(),
                });
            }
            TyKind::Closure(..) => w.u8(7),
            _ => w.u8(0),
        }
    }

    fn call_census(&mut self, d: DefId, args: GenericArgsRef<'tcx>, _nargs: usize, _body: &Body<'tcx>) {
        let tcx = self.tcx;
        let p = tcx.def_path_str(d);
        // panics
        let panic_kind = if p.starts_with("core::panicking::") || p.starts_with("std::rt::") || p.starts_with("std::panicking::") {
            Some("panic_call")
        } else if p.ends_with("::unwrap_failed") || p.ends_with("::expect_failed") {
            Some("unwrap_failed_call")
        } else if p.ends_with("::unwrap") || p.ends_with("::expect") || p.ends_with("::unwrap_err") || p.ends_with("::expect_err") {
            Some("unwrap_expect_call")
        } else {
            None
        };
        if let Some(k) = panic_kind {
            *self.cen.panics.entry(k.to_string()).or_insert(0) += 1;
        }
        if p.contains("::intrinsics::") || p.starts_with("core::mem::transmute") || p.contains("transmute") {
            if p.contains("transmute") {
                self.cen.unsafe_sites.push(Site {
                    cat: "transmute".into(),
                    name: self.nm("transmute_call"),
                    item: self.cur_item.clone(),
                    span: self.cur_span.clone(),
                });
            }
        }
        // thread and shared state via callee path
        if let Some((cat, n)) = adt_watch(&p) {
            if d.krate != LOCAL_CRATE && matches!(cat, "thread") {
                self.cen.shared_sites.push(Site {
                    cat: cat.into(),
                    name: format!("call {}", n),
                    item: self.cur_item.clone(),
                    span: self.cur_span.clone(),
                });
            }
        }
        // unordered iteration: the callee mentions HashMap/HashSet and is an iterating method,
        // or a trait method whose Self type is one of them
        let name_sym = tcx.opt_item_name(d);
        let name = name_sym.as_ref().map(|n| n.as_str()).unwrap_or("");
        let mut mentions = p.contains("HashMap") || p.contains("HashSet") || p.contains("hash_map") || p.contains("hash_set");
        if !mentions {
            if let Some(a) = args.iter().next() {
                if let GenericArgKind::Type(t) = a.kind() {
                    let ts = format!("{}", t);
                    mentions = ts.contains("HashMap") || ts.contains("HashSet");
                }
            }
        }
        if mentions && UNORDERED_METHODS.contains(&name) {
            self.cen.unordered_sites.push(Site {
                cat: "unordered_iteration".into(),
                name: if p.contains("HashSet") || p.contains("hash_set") { "HashSet".into() } else { "HashMap".into() },
                item: self.cur_item.clone(),
                span: self.cur_span.clone(),
            });
        }
    }

    fn terminator(&mut self, w: &mut W, t: &Terminator<'tcx>, body: &Body<'tcx>, owner: DefId) {
        let sp = self.span(t.source_info.span);
        w.n(sp as usize);
        self.cen.terms += 1;
        let k: &'static str;
        match &t.kind {
            TerminatorKind::Goto { target } => {
                k = "goto";
                w.u8(0);
                w.n(target.index());
            }
            TerminatorKind::SwitchInt { discr, targets } => {
                k = "switch_int";
                w.u8(1);
                self.operand(w, discr, body);
                w.n(targets.all_targets().len() - 1);
                for (v, b) in targets.iter() {
                    w.u(v);
                    w.n(b.index());
                }
                w.n(targets.otherwise().index());
            }
            TerminatorKind::UnwindResume => {
                k = "unwind_resume";
                w.u8(2);
            }
            TerminatorKind::UnwindTerminate(r) => {
                k = "unwind_terminate";
                w.u8(3);
                w.u8(match r {
                    UnwindTerminateReason::Abi => 0,
                    UnwindTerminateReason::InCleanup => 1,
                });
            }
            TerminatorKind::Return => {
                k = "return";
                w.u8(4);
            }
            TerminatorKind::Unreachable => {
                k = "unreachable";
                w.u8(5);
                *self.cen.panics.entry("unreachable_terminator".to_string()).or_insert(0) += 1;
            }
            TerminatorKind::Drop { place, target, unwind, replace, .. } => {
                k = "drop";
                w.u8(6);
                self.place(w, *place, body);
                w.n(target.index());
                self.unwind(w, unwind);
                w.bool(*replace);
            }
            TerminatorKind::Call { func, args, destination, target, unwind, call_source, .. } => {
                k = "call";
                w.u8(7);
                self.operand(w, func, body);
                w.n(args.len());
                for a in args.iter() {
                    self.operand(w, &a.node, body);
                }
                self.place(w, *destination, body);
                match target {
                    None => w.u8(0),
                    Some(b) => {
                        w.u8(1);
                        w.n(b.index());
                    }
                }
                self.unwind(w, unwind);
                w.u8(match call_source {
                    CallSource::OverloadedOperator => 0,
                    CallSource::MatchCmp => 1,
                    CallSource::Misc => 2,
                    CallSource::Use => 3,
                    CallSource::Normal => 4,
                });
                self.resolve_call(w, func, body, owner, args.len());
            }
            TerminatorKind::TailCall { func, args, .. } => {
                k = "tail_call";
                w.u8(8);
                self.operand(w, func, body);
                w.n(args.len());
                for a in args.iter() {
                    self.operand(w, &a.node, body);
                }
                self.resolve_call(w, func, body, owner, args.len());
            }
            TerminatorKind::Assert { cond, expected, msg, target, unwind } => {
                k = "assert";
                w.u8(9);
                self.operand(w, cond, body);
                w.bool(*expected);
                let (code, name): (u8, &str) = match &**msg {
                    AssertKind::BoundsCheck { .. } => (0, "assert_bounds_check"),
                    AssertKind::Overflow(op, ..) => (
                        1,
                        match op {
                            BinOp::Add | BinOp::AddWithOverflow => "assert_overflow_add",
                            BinOp::Sub | BinOp::SubWithOverflow => "assert_overflow_sub",
                            BinOp::Mul | BinOp::MulWithOverflow => "assert_overflow_mul",
                            BinOp::Div => "assert_overflow_div",
                            BinOp::Rem => "assert_overflow_rem",
                            BinOp::Shl | BinOp::ShlUnchecked => "assert_overflow_shl",
                            BinOp::Shr | BinOp::ShrUnchecked => "assert_overflow_shr",
                            _ => "assert_overflow_other",
                        },
                    ),
                    AssertKind::OverflowNeg(_) => (2, "assert_overflow_neg"),
                    AssertKind::DivisionByZero(_) => (3, "assert_div_by_zero"),
                    AssertKind::RemainderByZero(_) => (4, "assert_rem_by_zero"),
                    AssertKind::ResumedAfterReturn(_) => (5, "assert_resumed_after_return"),
                    AssertKind::ResumedAfterPanic(_) => (6, "assert_resumed_after_panic"),
                    AssertKind::ResumedAfterDrop(_) => (7, "assert_resumed_after_drop"),
                    AssertKind::MisalignedPointerDereference { .. } => (8, "assert_misaligned_ptr"),
                    AssertKind::NullPointerDereference => (9, "assert_null_ptr"),
                    AssertKind::InvalidEnumConstruction(_) => (10, "assert_invalid_enum"),
                };
                w.u8(code);
                if let AssertKind::Overflow(op, a, b) = &**msg {
                    w.u8(match op {
                        BinOp::Add | BinOp::AddWithOverflow => 0,
                        BinOp::Sub | BinOp::SubWithOverflow => 1,
                        BinOp::Mul | BinOp::MulWithOverflow => 2,
                        BinOp::Div => 3,
                        BinOp::Rem => 4,
                        BinOp::Shl | BinOp::ShlUnchecked => 5,
                        BinOp::Shr | BinOp::ShrUnchecked => 6,
                        _ => 7,
                    });
                    self.operand(w, a, body);
                    self.operand(w, b, body);
                } else if let AssertKind::BoundsCheck { len, index } = &**msg {
                    self.operand(w, len, body);
                    self.operand(w, index, body);
                } else if let AssertKind::OverflowNeg(a) | AssertKind::DivisionByZero(a) | AssertKind::RemainderByZero(a) | AssertKind::InvalidEnumConstruction(a) = &**msg {
                    self.operand(w, a, body);
                } else if let AssertKind::MisalignedPointerDereference { required, found } = &**msg {
                    self.operand(w, required, body);
                    self.operand(w, found, body);
                }
                *self.cen.panics.entry(name.to_string()).or_insert(0) += 1;
                w.n(target.index());
                self.unwind(w, unwind);
            }
            TerminatorKind::Yield { .. } => {
                k = "yield";
                w.u8(10);
            }
            TerminatorKind::CoroutineDrop => {
                k = "coroutine_drop";
                w.u8(11);
            }
            TerminatorKind::FalseEdge { real_target, imaginary_target } => {
                k = "false_edge";
                w.u8(12);
                w.n(real_target.index());
                w.n(imaginary_target.index());
            }
            TerminatorKind::FalseUnwind { real_target, unwind } => {
                k = "false_unwind";
                w.u8(13);
                w.n(real_target.index());
                self.unwind(w, unwind);
            }
            TerminatorKind::InlineAsm { operands, targets, unwind, .. } => {
                k = "inline_asm";
                w.u8(14);
                w.n(operands.len());
                w.n(targets.len());
                for b in targets.iter() {
                    w.n(b.index());
                }
                self.unwind(w, unwind);
                self.cen.unsafe_sites.push(Site {
                    cat: "inline_asm".into(),
                    name: self.nm("asm"),
                    item: self.cur_item.clone(),
                    span: self.cur_span.clone(),
                });
            }
        }
        Self::bump(&mut self.cen.term_kinds, k);
    }

    fn body(&mut self, w: &mut W, body: &Body<'tcx>, owner: DefId) {
        self.box_locals.clear();
        w.n(body.arg_count);
        w.n(body.local_decls.len());
        self.cen.locals += body.local_decls.len() as u64;
        for (l, d) in body.local_decls.iter_enumerated() {
            let _ = l;
            let ti = self.ty(d.ty);
            w.n(ti as usize);
            w.u8(d.mutability.is_mut() as u8);
            let sp = self.span(d.source_info.span);
            w.n(sp as usize);
            self.note_ty_gaps(d.ty, 0);
        }
        // debug info: user variable names
        let mut dbg: Vec<(String, u32, Option<Place<'tcx>>)> = Vec::new();
        for v in body.var_debug_info.iter() {
            let sp = self.span(v.source_info.span);
            match v.value {
                VarDebugInfoContents::Place(p) => dbg.push((v.name.to_string(), sp, Some(p))),
                VarDebugInfoContents::Const(_) => dbg.push((v.name.to_string(), sp, None)),
            }
        }
        w.n(dbg.len());
        for (name, sp, p) in dbg {
            let n = self.s(&name);
            w.n(n as usize);
            w.n(sp as usize);
            match p {
                Some(p) => {
                    w.u8(0);
                    self.place(w, p, body);
                }
                None => w.u8(1),
            }
        }
        w.n(body.basic_blocks.len());
        self.cen.blocks += body.basic_blocks.len() as u64;
        for (_, bb) in body.basic_blocks.iter_enumerated() {
            w.bool(bb.is_cleanup);
            w.n(bb.statements.len());
            for s in &bb.statements {
                self.statement(w, s, body);
            }
            let t = bb.terminator();
            self.terminator(w, t, body, owner);
        }
    }

    fn generics(&mut self, w: &mut W, def: DefId) {
        self.generics_impl(w, def, false)
    }

    /// Generics with every predicate of the parent chain (impl or trait level) included, parents first.
    fn generics_flat(&mut self, w: &mut W, def: DefId) {
        self.generics_impl(w, def, true)
    }

    fn generics_impl(&mut self, w: &mut W, def: DefId, flat: bool) {
        let tcx = self.tcx;
        let g = tcx.generics_of(def);
        w.n(g.parent_count);
        // flat: the parameters of the whole parent chain, parents first (their `index` is the slot)
        let mut chain_params: Vec<&ty::GenericParamDef> = Vec::new();
        if flat {
            let mut gs = vec![g];
            let mut cur = g.parent;
            while let Some(pd) = cur {
                let pg = tcx.generics_of(pd);
                gs.push(pg);
                cur = pg.parent;
            }
            for gg in gs.iter().rev() {
                chain_params.extend(gg.own_params.iter());
            }
        } else {
            chain_params.extend(g.own_params.iter());
        }
        w.n(chain_params.len());
        for p in chain_params {
            match p.kind {
                ty::GenericParamDefKind::Lifetime => w.u8(0),
                ty::GenericParamDefKind::Type { has_default, synthetic } => {
                    w.u8(1);
                    w.bool(has_default);
                    w.bool(synthetic);
                }
                ty::GenericParamDefKind::Const { has_default } => {
                    w.u8(2);
                    w.bool(has_default);
                }
            }
            w.n(p.index as usize);
            let n = self.s(p.name.as_str());
            w.n(n as usize);
        }
        // where clauses (own predicates only)
        let mut clauses: Vec<ty::Clause<'tcx>> = Vec::new();
        {
            let mut chain = Vec::new();
            let mut cur = Some(def);
            while let Some(d) = cur {
                let p = tcx.predicates_of(d);
                chain.push(p);
                cur = if flat { p.parent } else { None };
            }
            for p in chain.iter().rev() {
                clauses.extend(p.predicates.iter().map(|(c, _)| *c));
            }
        }
        let mut cl: Vec<W> = Vec::new();
        for c in clauses.iter() {
            let mut cw = W::default();
            match c.kind().skip_binder() {
                ty::ClauseKind::Trait(tp) => {
                    cw.u8(0);
                    cw.u8(match tp.polarity {
                        ty::PredicatePolarity::Positive => 0,
                        ty::PredicatePolarity::Negative => 1,
                    });
                    let d = self.defref(tp.trait_ref.def_id);
                    cw.n(d as usize);
                    self.args(&mut cw, tp.trait_ref.args);
                }
                ty::ClauseKind::Projection(pp) => {
                    cw.u8(1);
                    let d = self.defref(pp.projection_term.def_id);
                    cw.n(d as usize);
                    self.args(&mut cw, pp.projection_term.args);
                    self.term(&mut cw, pp.term);
                }
                ty::ClauseKind::RegionOutlives(o) => {
                    cw.u8(2);
                    cw.n(region_id(o.0, false) as usize);
                    cw.n(region_id(o.1, false) as usize);
                }
                ty::ClauseKind::TypeOutlives(o) => {
                    cw.u8(3);
                    let t = self.ty(o.0);
                    cw.n(t as usize);
                }
                ty::ClauseKind::ConstArgHasType(..) => cw.u8(4),
                ty::ClauseKind::WellFormed(_) => cw.u8(5),
                ty::ClauseKind::ConstEvaluatable(_) => cw.u8(6),
                ty::ClauseKind::HostEffect(_) => cw.u8(7),
                ty::ClauseKind::UnstableFeature(_) => cw.u8(8),
            }
            cl.push(cw);
        }
        w.n(cl.len());
        for c in cl {
            w.b.extend_from_slice(&c.b);
        }
    }

    fn fn_sig_rec(&mut self, w: &mut W, def: DefId) {
        let sig = self.tcx.fn_sig(def).skip_binder().skip_binder();
        self.sig_write(w, sig)
    }

    /// The signature of a monomorphised instance: the item's signature with the instance's arguments substituted and
    /// every projection normalised (a normalised type has its regions erased, so its slots are 1).
    fn inst_sig_rec(&mut self, w: &mut W, inst: ty::Instance<'tcx>) {
        let tcx = self.tcx;
        let env = ty::TypingEnv::fully_monomorphized();
        let mut sig = tcx.fn_sig(inst.def_id()).instantiate(tcx, inst.args).skip_binder();
        let tys: Vec<Ty<'tcx>> = sig
            .inputs_and_output
            .iter()
            .map(|t| if t.has_aliases() { tcx.try_normalize_erasing_regions(env, t).unwrap_or(t) } else { t })
            .collect();
        sig.inputs_and_output = tcx.mk_type_list(&tys);
        self.sig_write(w, sig)
    }

    fn sig_write(&mut self, w: &mut W, sig: ty::FnSig<'tcx>) {
        w.u8(sig.safety.is_unsafe() as u8);
        w.u8(sig.c_variadic as u8);
        let abi = format!("{:?}", sig.abi);
        let a = self.s(&abi);
        w.n(a as usize);
        let tys: Vec<Ty<'tcx>> = sig.inputs_and_output.iter().collect();
        for t in &tys {
            self.note_ty_gaps(*t, 4);
        }
        self.sig_tys(w, &tys);
        // the region slots of each input and of the output (FORMAT.md 3.8)
        w.n(tys.len());
        for t in &tys {
            let mut v = Vec::new();
            region_slots(*t, false, &mut v);
            w.n(v.len());
            for r in v {
                w.n(r as usize);
            }
        }
    }
}

/// The types a body mentions: its locals and its constant operands (FORMAT.md 5.8 reads instances off them).
struct TyCollect<'tcx> {
    tys: Vec<Ty<'tcx>>,
}

impl<'tcx> rustc_middle::mir::visit::Visitor<'tcx> for TyCollect<'tcx> {
    fn visit_const_operand(&mut self, c: &ConstOperand<'tcx>, _l: Location) {
        self.tys.push(c.const_.ty());
    }
    fn visit_ty(&mut self, t: Ty<'tcx>, _c: rustc_middle::mir::visit::TyContext) {
        self.tys.push(t);
    }
}

/// The alias slots of an ADT's declaration (FORMAT.md 5.9): its distinct alias types, in order of first occurrence,
/// walking the variants and their fields in order, each declared field type pre-order (an alias is a slot and is not
/// entered; the type arguments of an ADT, fn item or closure, the element of an array, slice, pattern, pointer or
/// reference, the elements of a tuple, and a fn pointer's inputs then output are entered; nothing else is).
fn alias_slots<'tcx>(tcx: TyCtxt<'tcx>, d: DefId) -> Vec<Ty<'tcx>> {
    fn walk<'tcx>(t: Ty<'tcx>, out: &mut Vec<Ty<'tcx>>) {
        match t.kind() {
            TyKind::Alias(..) => {
                if !out.contains(&t) {
                    out.push(t);
                }
            }
            TyKind::Adt(_, a) | TyKind::FnDef(_, a) | TyKind::Closure(_, a) => {
                for g in a.iter() {
                    if let GenericArgKind::Type(x) = g.kind() {
                        walk(x, out);
                    }
                }
            }
            TyKind::Array(e, _) | TyKind::Slice(e) | TyKind::Pat(e, _) | TyKind::RawPtr(e, _) | TyKind::Ref(_, e, _) => {
                walk(*e, out)
            }
            TyKind::Tuple(ts) => {
                for x in ts.iter() {
                    walk(x, out);
                }
            }
            TyKind::FnPtr(st, _) => {
                for x in st.skip_binder().inputs_and_output.iter() {
                    walk(x, out);
                }
            }
            _ => {}
        }
    }
    let mut out = Vec::new();
    for v in tcx.adt_def(d).variants() {
        for f in &v.fields {
            walk(tcx.type_of(f.did).instantiate_identity(), &mut out);
        }
    }
    out
}

/// Does the item need monomorphisation?  A closure does when the function it is written in does (its own synthetic
/// parameters do not count).
fn needs_mono<'tcx>(tcx: TyCtxt<'tcx>, d: DefId) -> bool {
    tcx.generics_of(tcx.typeck_root_def_id(d)).requires_monomorphization(tcx)
}

/// The monomorphised instances a monomorphic body reaches directly (FORMAT.md 5.8): every fn item and closure type it
/// mentions whose item needs monomorphisation and is not a standard-library item, resolved in the empty environment.
fn mono_refs<'tcx>(tcx: TyCtxt<'tcx>, body: &Body<'tcx>, out: &mut Vec<ty::Instance<'tcx>>) {
    let mut c = TyCollect { tys: Vec::new() };
    rustc_middle::mir::visit::Visitor::visit_body(&mut c, body);
    let env = ty::TypingEnv::fully_monomorphized();
    for t in c.tys {
        for a in t.walk() {
            let GenericArgKind::Type(tt) = a.kind() else { continue };
            let inst = match tt.kind() {
                TyKind::FnDef(d, args) => {
                    if args.has_param() || args.has_infer() || args.has_escaping_bound_vars() {
                        continue;
                    }
                    let eargs = tcx.erase_and_anonymize_regions(*args);
                    match ty::Instance::try_resolve(tcx, env, *d, eargs) {
                        Ok(Some(i)) => i,
                        _ => continue,
                    }
                }
                TyKind::Closure(d, args) => {
                    if args.has_param() || args.has_infer() || args.has_escaping_bound_vars() {
                        continue;
                    }
                    ty::Instance { def: ty::InstanceKind::Item(*d), args: tcx.erase_and_anonymize_regions(*args) }
                }
                _ => continue,
            };
            let ty::InstanceKind::Item(d) = inst.def else { continue };
            let cname = tcx.crate_name(d.krate).to_string();
            if STD_CRATES.contains(&cname.as_str()) || is_model_crate(&cname) || tcx.is_foreign_item(d) {
                continue;
            }
            if !model_items().is_empty()
                && is_model_item(&format!("{}{}", cname, tcx.def_path(d).to_string_no_crate_verbose()))
            {
                continue;
            }
            if !matches!(tcx.def_kind(d), DefKind::Fn | DefKind::AssocFn | DefKind::Closure) {
                continue;
            }
            if !needs_mono(tcx, d) || !tcx.is_mir_available(d) {
                continue;
            }
            out.push(inst);
        }
    }
}

fn e_ty<'tcx>(tcx: TyCtxt<'tcx>, base: Ty<'tcx>, e: PlaceElem<'tcx>) -> Ty<'tcx> {
    match e {
        ProjectionElem::Deref => base.builtin_deref(true).unwrap_or(base),
        ProjectionElem::Field(_, t) => t,
        ProjectionElem::Index(_) | ProjectionElem::ConstantIndex { .. } => match base.kind() {
            TyKind::Array(t, _) | TyKind::Slice(t) => *t,
            _ => base,
        },
        ProjectionElem::Subslice { .. } => base,
        ProjectionElem::Downcast(..) => base,
        ProjectionElem::OpaqueCast(t) | ProjectionElem::UnwrapUnsafeBinder(t) => t,
    }
    .clone_into_tcx(tcx)
}

trait Id<'tcx> {
    fn clone_into_tcx(self, tcx: TyCtxt<'tcx>) -> Ty<'tcx>;
}
impl<'tcx> Id<'tcx> for Ty<'tcx> {
    fn clone_into_tcx(self, _tcx: TyCtxt<'tcx>) -> Ty<'tcx> {
        self
    }
}

struct UnsafeVisitor<'a, 'tcx> {
    tcx: TyCtxt<'tcx>,
    out: &'a mut Vec<Span>,
}

impl<'a, 'tcx> hir::intravisit::Visitor<'tcx> for UnsafeVisitor<'a, 'tcx> {
    fn visit_block(&mut self, b: &'tcx hir::Block<'tcx>) {
        if let hir::BlockCheckMode::UnsafeBlock(_) = b.rules {
            self.out.push(b.span);
        }
        hir::intravisit::walk_block(self, b);
    }
}

pub fn run<'tcx>(tcx: TyCtxt<'tcx>, out: &Path, crate_type: &str) {
    let crate_name = tcx.crate_name(LOCAL_CRATE).to_string();
    let root = std::env::var("NOEMA_SRC_ROOT").unwrap_or_default().replace('\\', "/");
    let root = root.trim_end_matches('/').to_string();
    let ws: Vec<String> = std::env::var("NOEMA_WORKSPACE_CRATES")
        .unwrap_or_default()
        .split(',')
        .filter(|s| !s.is_empty())
        .map(|s| s.to_string())
        .collect();
    let mut ex = Ex {
        tcx,
        root,
        ws,
        strs: Strings::default(),
        tys: Table::default(),
        consts: Table::default(),
        allocs: Table::default(),
        defs: Table::default(),
        spans: Table::default(),
        def_cache: HashMap::new(),
        ty_cache: HashMap::new(),
        alloc_cache: HashMap::new(),
        cen: Census::default(),
        cur_item: String::new(),
        cur_span: String::new(),
        cur_expanded: false,
        cur_dest: None,
        box_locals: std::collections::HashSet::new(),
        depth: 0,
        callees: std::collections::HashSet::new(),
        mono: false,
    };
    ex.cen.crate_name = crate_name.clone();
    ex.cen.crate_type = crate_type.to_string();

    // ---- collect local definitions in a canonical order (sorted by unique path)
    let mut bodies: Vec<(String, DefId)> = Vec::new();
    let mut adts: Vec<(String, DefId)> = Vec::new();
    let mut impls: Vec<(String, DefId)> = Vec::new();
    let mut traits: Vec<(String, DefId)> = Vec::new();
    let mut aliases: Vec<(String, DefId)> = Vec::new();
    let mut foreign: Vec<(String, DefId)> = Vec::new();
    let keys: std::collections::HashSet<DefId> = tcx.mir_keys(()).iter().map(|k| k.to_def_id()).collect();
    for ld in tcx.iter_local_def_id() {
        let d = ld.to_def_id();
        let p = ex.unique_path(d);
        match tcx.def_kind(d) {
            DefKind::Struct | DefKind::Enum | DefKind::Union => adts.push((p.clone(), d)),
            DefKind::Impl { .. } => impls.push((p.clone(), d)),
            DefKind::Trait => traits.push((p.clone(), d)),
            DefKind::TyAlias => aliases.push((p.clone(), d)),
            DefKind::Fn | DefKind::AssocFn | DefKind::Static { .. } | DefKind::Const { .. } | DefKind::AssocConst { .. } => {
                if tcx.is_foreign_item(d) {
                    foreign.push((p.clone(), d));
                }
            }
            _ => {}
        }
        if keys.contains(&d) && !is_model_item(&p) {
            bodies.push((p, d));
        }
    }
    for v in [&mut bodies, &mut adts, &mut impls, &mut traits, &mut aliases, &mut foreign] {
        v.sort_by(|a, b| a.0.cmp(&b.0).then(a.1.index.as_u32().cmp(&b.1.index.as_u32())));
    }

    let mut items = W::default();

    // ---- bodies
    let mut unsafe_spans: Vec<(String, Span)> = Vec::new();
    items.n(bodies.len());
    for (path, d) in &bodies {
        ex.cur_item = tcx.def_path_str(*d);
        let dk = tcx.def_kind(*d);
        let code = def_kind_code(dk);
        // pick the right MIR
        let is_fnlike = matches!(dk, DefKind::Fn | DefKind::AssocFn | DefKind::Closure | DefKind::SyntheticCoroutineBody);
        let body: &Body<'tcx> = if is_fnlike { tcx.optimized_mir(*d) } else { tcx.mir_for_ctfe(*d) };
        // opaque types revealed and projections normalised in the body's own typing environment (FORMAT.md 5)
        let revealed: Option<Body<'tcx>> = if is_fnlike && body.has_aliases() {
            tcx.try_normalize_erasing_regions(ty::TypingEnv::post_analysis(tcx, *d), body.clone()).ok()
        } else {
            None
        };
        let body: &Body<'tcx> = revealed.as_ref().unwrap_or(body);
        let _ = path;
        ex.cen.bodies += 1;
        *ex.cen.body_kinds.entry(kind_name(code).to_string()).or_insert(0) += 1;
        if code == 30 {
            ex.cen.closure_bodies += 1;
        }
        let before = items.b.len();
        let di = ex.defref(*d);
        items.n(di as usize);
        items.u8(code);
        if is_fnlike && code != 30 && code != 31 {
            items.u8(1);
            ex.fn_sig_rec(&mut items, *d);
        } else {
            items.u8(0);
        }
        ex.generics(&mut items, *d);
        let sp = ex.span(tcx.def_span(*d));
        items.n(sp as usize);
        ex.body(&mut items, body, *d);
        let _ = before;
        // unsafe blocks, via HIR (bodies of this owner only)
        if let Some(l) = d.as_local() {
            if let Some(b) = tcx.hir_maybe_body_owned_by(l) {
                let mut spans = Vec::new();
                let mut v = UnsafeVisitor { tcx, out: &mut spans };
                hir::intravisit::Visitor::visit_body(&mut v, &b);
                for s in spans {
                    unsafe_spans.push((tcx.def_path_str(*d), s));
                }
            }
        }
        if is_fnlike && code != 30 && code != 31 && tcx.fn_sig(*d).skip_binder().safety().is_unsafe() {
            let t = ex.span_text(tcx.def_span(*d));
            ex.cen.unsafe_sites.push(Site { cat: "unsafe_fn".into(), name: (if tcx.def_span(*d).from_expansion() { "unsafe_fn:expanded" } else { "unsafe_fn:written" }).into(), item: tcx.def_path_str(*d), span: t });
        }
    }
    for (item, sp) in unsafe_spans {
        let t = ex.span_text(sp);
        let tag = if sp.from_expansion() { "unsafe_block:expanded" } else { "unsafe_block:written" };
        ex.cen.unsafe_sites.push(Site { cat: "unsafe_block".into(), name: tag.into(), item, span: t });
    }
    let bodies_bytes = items.b.len();

    // ---- monomorphised instances (FORMAT.md 5.8): reached from the monomorphic bodies, to a fixed point
    let mut instw = W::default();
    {
        let env = ty::TypingEnv::fully_monomorphized();
        let mut seen: std::collections::HashSet<ty::Instance<'tcx>> = std::collections::HashSet::new();
        let mut queue: Vec<ty::Instance<'tcx>> = Vec::new();
        for (_, d) in &bodies {
            let dk = tcx.def_kind(*d);
            if !matches!(dk, DefKind::Fn | DefKind::AssocFn | DefKind::Closure) {
                continue;
            }
            if needs_mono(tcx, *d) {
                continue;
            }
            mono_refs(tcx, tcx.optimized_mir(*d), &mut queue);
        }
        let mut done: Vec<(String, String, ty::Instance<'tcx>, Body<'tcx>)> = Vec::new();
        let mut qi = 0;
        let mut capped = 0u64;
        while qi < queue.len() {
            let inst = queue[qi];
            qi += 1;
            if !seen.insert(inst) {
                continue;
            }
            if done.len() >= INSTANCE_CAP {
                capped += 1;
                continue;
            }
            let generic = tcx.instance_mir(inst.def).clone();
            let Ok(body) = inst.try_instantiate_mir_and_normalize_erasing_regions(tcx, env, ty::EarlyBinder::bind(generic))
            else {
                ex.cen.sizes.entry("instances_unnormalisable").and_modify(|n| *n += 1).or_insert(1);
                continue;
            };
            mono_refs(tcx, &body, &mut queue);
            done.push((ex.unique_path(inst.def_id()), format!("{:?}", inst.args), inst, body));
        }
        done.sort_by(|a, b| a.0.cmp(&b.0).then(a.1.cmp(&b.1)));
        instw.n(done.len());
        ex.mono = true;
        for (_, _, inst, body) in &done {
            let d = inst.def_id();
            ex.cur_item = format!("{}@{:?}", tcx.def_path_str(d), inst.args);
            let di = ex.defref(d);
            instw.n(di as usize);
            ex.args(&mut instw, inst.args);
            if matches!(tcx.def_kind(d), DefKind::Fn | DefKind::AssocFn) {
                instw.u8(1);
                ex.inst_sig_rec(&mut instw, *inst);
            } else {
                instw.u8(0);
            }
            let sp = ex.span(tcx.def_span(d));
            instw.n(sp as usize);
            ex.body(&mut instw, body, d);
        }
        ex.mono = false;
        ex.cen.sizes.insert("instances", done.len() as u64);
        if capped > 0 {
            ex.cen.sizes.insert("instances_capped", capped);
        }
    }

    // ---- promoted bodies: one record per (owner body, promoted index), in the order of the bodies
    let mut promw = W::default();
    let mut prom_count = 0usize;
    for (_, d) in &bodies {
        let dk = tcx.def_kind(*d);
        let has_mir = matches!(
            dk,
            DefKind::Fn | DefKind::AssocFn | DefKind::Closure | DefKind::SyntheticCoroutineBody
                | DefKind::Const { .. } | DefKind::AssocConst { .. } | DefKind::Static { .. }
                | DefKind::AnonConst | DefKind::InlineConst
        );
        if !has_mir {
            continue;
        }
        ex.cur_item = tcx.def_path_str(*d);
        let proms = tcx.promoted_mir(*d);
        for (pi, pb) in proms.iter_enumerated() {
            prom_count += 1;
            let di = ex.defref(*d);
            promw.n(di as usize);
            promw.n(pi.index());
            ex.body(&mut promw, pb, *d);
        }
    }
    // ---- callee records: called or referenced fn items that have no body record in this file
    let body_defs: std::collections::HashSet<DefId> = bodies.iter().map(|(_, d)| *d).collect();
    let mut callee_list: Vec<(String, DefId)> = ex
        .callees
        .iter()
        .filter(|d| !body_defs.contains(d))
        .map(|d| (ex.unique_path(*d), *d))
        .collect();
    callee_list.sort_by(|a, b| a.0.cmp(&b.0).then(a.1.index.as_u32().cmp(&b.1.index.as_u32())));
    let mut calw = W::default();
    calw.n(callee_list.len());
    for (_, d) in &callee_list {
        ex.cur_item = tcx.def_path_str(*d);
        let di = ex.defref(*d);
        calw.n(di as usize);
        let has_sig = matches!(tcx.def_kind(*d), DefKind::Fn | DefKind::AssocFn | DefKind::Ctor(..));
        if has_sig {
            calw.u8(1);
            ex.fn_sig_rec(&mut calw, *d);
        } else {
            calw.u8(0);
        }
        ex.generics_flat(&mut calw, *d);
    }
    ex.cen.sizes.insert("callee_records", callee_list.len() as u64);
    let mut promoted = W::default();
    promoted.n(prom_count);
    promoted.b.extend_from_slice(&promw.b);
    ex.cen.sizes.insert("promoted_bodies", prom_count as u64);

    // ---- ADT definitions
    let mut adtw = W::default();
    adtw.n(adts.len());
    for (_, d) in &adts {
        ex.cur_item = tcx.def_path_str(*d);
        let adef = tcx.adt_def(*d);
        let di = ex.defref(*d);
        adtw.n(di as usize);
        adtw.u8(if adef.is_struct() { 0 } else if adef.is_enum() { 1 } else { 2 });
        let repr = adef.repr();
        let mut flags = 0u8;
        if repr.c() {
            flags |= 1;
        }
        if repr.packed() {
            flags |= 2;
        }
        if repr.transparent() {
            flags |= 4;
        }
        if repr.simd() {
            flags |= 8;
        }
        if repr.int.is_some() {
            flags |= 16;
        }
        adtw.u8(flags);
        ex.generics(&mut adtw, *d);
        let sp = ex.span(tcx.def_span(*d));
        adtw.n(sp as usize);
        adtw.n(adef.variants().len());
        let discrs: Vec<u128> = if adef.is_enum() { adef.discriminants(tcx).map(|(_, v)| v.val).collect() } else { vec![] };
        for (vi, v) in adef.variants().iter_enumerated() {
            let n = ex.s(v.name.as_str());
            adtw.n(n as usize);
            adtw.u8(match v.ctor_kind() {
                None => 0,
                Some(rustc_hir::def::CtorKind::Fn) => 1,
                Some(rustc_hir::def::CtorKind::Const) => 2,
            });
            match discrs.get(vi.index()) {
                Some(x) => {
                    adtw.u8(1);
                    adtw.u(*x);
                }
                None => adtw.u8(0),
            }
            adtw.n(v.fields.len());
            for f in &v.fields {
                let n = ex.s(f.name.as_str());
                adtw.n(n as usize);
                adtw.u8(f.vis.is_public() as u8);
                let ft = tcx.type_of(f.did).skip_binder();
                let ti = ex.ty(ft);
                adtw.n(ti as usize);
                ex.note_ty_gaps(ft, 1);
            }
        }
    }

    // ---- impls
    let mut impw = W::default();
    impw.n(impls.len());
    for (_, d) in &impls {
        ex.cur_item = tcx.def_path_str(*d);
        let di = ex.defref(*d);
        impw.n(di as usize);
        ex.generics(&mut impw, *d);
        let self_ty = tcx.type_of(*d).skip_binder();
        let st = ex.ty(self_ty);
        impw.n(st as usize);
        if tcx.impl_is_of_trait(*d) {
            let h = tcx.impl_trait_header(*d);
            impw.u8(1);
            let tr = h.trait_ref.skip_binder();
            let ti = ex.defref(tr.def_id);
            impw.n(ti as usize);
            ex.args(&mut impw, tr.args);
            impw.u8(match h.polarity {
                ty::ImplPolarity::Positive => 0,
                ty::ImplPolarity::Negative => 1,
                ty::ImplPolarity::Reservation => 2,
            });
            impw.u8(h.safety.is_unsafe() as u8);
            if h.safety.is_unsafe() {
                let t = ex.span_text(tcx.def_span(*d));
                ex.cen.unsafe_sites.push(Site { cat: "unsafe_impl".into(), name: (if tcx.def_span(*d).from_expansion() { "unsafe_impl:expanded" } else { "unsafe_impl:written" }).into(), item: tcx.def_path_str(*d), span: t });
            }
        } else {
            impw.u8(0);
        }
        let assoc: Vec<DefId> = tcx.associated_item_def_ids(*d).iter().cloned().collect();
        impw.n(assoc.len());
        for a in assoc {
            let ai = ex.defref(a);
            impw.n(ai as usize);
            // for trait impls: the trait item this implements
            match tcx.associated_item(a).trait_item_def_id() {
                Some(t) => {
                    impw.u8(1);
                    let ti = ex.defref(t);
                    impw.n(ti as usize);
                }
                None => impw.u8(0),
            }
            if matches!(tcx.def_kind(a), DefKind::AssocTy) {
                impw.u8(1);
                let t = tcx.type_of(a).skip_binder();
                let ti = ex.ty(t);
                impw.n(ti as usize);
            } else {
                impw.u8(0);
            }
        }
    }

    // ---- traits
    let mut trw = W::default();
    trw.n(traits.len());
    for (_, d) in &traits {
        ex.cur_item = tcx.def_path_str(*d);
        let di = ex.defref(*d);
        trw.n(di as usize);
        ex.generics(&mut trw, *d);
        trw.u8(tcx.trait_def(*d).safety.is_unsafe() as u8);
        trw.u8(tcx.is_dyn_compatible(*d) as u8);
        trw.u8(tcx.trait_is_auto(*d) as u8);
        if tcx.trait_def(*d).safety.is_unsafe() {
            let t = ex.span_text(tcx.def_span(*d));
            ex.cen.unsafe_sites.push(Site { cat: "unsafe_trait".into(), name: (if tcx.def_span(*d).from_expansion() { "unsafe_trait:expanded" } else { "unsafe_trait:written" }).into(), item: tcx.def_path_str(*d), span: t });
        }
        let assoc: Vec<DefId> = tcx.associated_item_def_ids(*d).iter().cloned().collect();
        trw.n(assoc.len());
        for a in assoc {
            let ai = ex.defref(a);
            trw.n(ai as usize);
            trw.bool(tcx.associated_item(a).defaultness(tcx).has_value());
        }
    }

    // ---- type aliases
    let mut alw = W::default();
    alw.n(aliases.len());
    for (_, d) in &aliases {
        let di = ex.defref(*d);
        alw.n(di as usize);
        let t = tcx.type_of(*d).skip_binder();
        let ti = ex.ty(t);
        alw.n(ti as usize);
    }

    // ---- foreign (extern block) items
    let mut fow = W::default();
    fow.n(foreign.len());
    for (_, d) in &foreign {
        let di = ex.defref(*d);
        fow.n(di as usize);
        let t = ex.span_text(tcx.def_span(*d));
        ex.cen.unsafe_sites.push(Site { cat: "extern_item".into(), name: "extern_block_item".into(), item: tcx.def_path_str(*d), span: t });
    }

    // statics of watched types
    for ld in tcx.iter_local_def_id() {
        let d = ld.to_def_id();
        if let DefKind::Static { mutability, .. } = tcx.def_kind(d) {
            ex.cur_item = tcx.def_path_str(d);
            ex.cur_span = ex.span_text(tcx.def_span(d));
            if mutability == rustc_ast::Mutability::Mut {
                let s = Site { cat: "shared_state".into(), name: "static_mut".into(), item: ex.cur_item.clone(), span: ex.cur_span.clone() };
                ex.cen.shared_sites.push(s);
            } else {
                let t = tcx.type_of(d).skip_binder();
                for a in t.walk() {
                    if let GenericArgKind::Type(tt) = a.kind() {
                        if let TyKind::Adt(def, _) = tt.kind() {
                            let p = tcx.def_path_str(def.did());
                            if let Some((cat, n)) = adt_watch(&p) {
                                let s = Site { cat: cat.into(), name: format!("{} in static", n), item: ex.cur_item.clone(), span: ex.cur_span.clone() };
                                ex.cen.shared_sites.push(s);
                            }
                        }
                    }
                }
            }
        }
    }

    *ex.cen.items.entry("adts").or_insert(0) = adts.len() as u64;
    *ex.cen.items.entry("impls").or_insert(0) = impls.len() as u64;
    *ex.cen.items.entry("traits").or_insert(0) = traits.len() as u64;
    *ex.cen.items.entry("type_aliases").or_insert(0) = aliases.len() as u64;
    *ex.cen.items.entry("foreign_items").or_insert(0) = foreign.len() as u64;
    *ex.cen.items.entry("bodies").or_insert(0) = bodies.len() as u64;

    // ---- ADT projection records (FORMAT.md 5.9): for every closed type of an ADT of the workspace whose declaration
    // has alias slots, the slots' values at its arguments.  Written last, so the types they intern come last; the
    // types are visited in index order, the new ones too, to a fixed point.
    let mut projw = W::default();
    {
        let env = ty::TypingEnv::fully_monomorphized();
        let mut recs: Vec<(u32, Vec<u32>)> = Vec::new();
        let mut slots_of: HashMap<DefId, Vec<Ty<'tcx>>> = HashMap::new();
        let mut unnorm = 0u64;
        let mut next = 0usize;
        while next < ex.ty_cache.len() {
            let mut inv: Vec<(u32, Ty<'tcx>)> = ex.ty_cache.iter().map(|(t, i)| (*i, *t)).filter(|(i, _)| *i as usize >= next).collect();
            inv.sort_by_key(|(i, _)| *i);
            let upto = ex.ty_cache.len();
            for (ix, t) in inv {
                let TyKind::Adt(adef, args) = t.kind() else { continue };
                if args.has_param() || args.has_infer() || args.has_escaping_bound_vars() || args.has_aliases() {
                    continue;
                }
                let d = adef.did();
                let (cls, _) = ex.classify(d, "", 1);
                if cls != CLASS_LOCAL && cls != CLASS_INGEST {
                    continue;
                }
                let slots = slots_of.entry(d).or_insert_with(|| alias_slots(tcx, d)).clone();
                if slots.is_empty() {
                    continue;
                }
                let mut vals = Vec::new();
                let mut ok = true;
                for sl in &slots {
                    let inst = ty::EarlyBinder::bind(*sl).instantiate(tcx, args);
                    match tcx.try_normalize_erasing_regions(env, inst) {
                        Ok(v) => vals.push(v),
                        Err(_) => {
                            ok = false;
                            break;
                        }
                    }
                }
                if !ok {
                    unnorm += 1;
                    continue;
                }
                ex.cur_item = format!("{:?}", t);
                let vix: Vec<u32> = vals.iter().map(|v| ex.ty(*v)).collect();
                recs.push((ix, vix));
            }
            next = upto;
        }
        projw.n(recs.len());
        for (ix, vs) in &recs {
            projw.n(*ix as usize);
            projw.n(vs.len());
            for v in vs {
                projw.n(*v as usize);
            }
        }
        ex.cen.sizes.insert("adt_projections", recs.len() as u64);
        if unnorm > 0 {
            ex.cen.sizes.insert("adt_projections_unnormalisable", unnorm);
        }
    }

    // ---- assemble
    let mut blob = W::default();
    blob.b.extend_from_slice(MAGIC);
    blob.u8(VERSION);
    let cn = ex.s(&crate_name);
    let ct = ex.s(crate_type);
    let edition = format!("{}", tcx.sess.edition());
    let ed = ex.s(&edition);
    blob.n(cn as usize);
    blob.n(ct as usize);
    blob.n(ed as usize);
    // overflow checks setting of this build
    blob.u8(tcx.sess.overflow_checks() as u8);
    ex.strs.t.write_to(&mut blob);
    ex.spans.write_to(&mut blob);
    ex.defs.write_to(&mut blob);
    ex.tys.write_to(&mut blob);
    ex.consts.write_to(&mut blob);
    ex.allocs.write_to(&mut blob);
    let tables_bytes = blob.b.len();
    blob.b.extend_from_slice(&adtw.b);
    blob.b.extend_from_slice(&impw.b);
    blob.b.extend_from_slice(&trw.b);
    blob.b.extend_from_slice(&alw.b);
    blob.b.extend_from_slice(&fow.b);
    blob.b.extend_from_slice(&items.b);
    blob.b.extend_from_slice(&promoted.b);
    blob.b.extend_from_slice(&calw.b);
    blob.b.extend_from_slice(&instw.b);
    blob.b.extend_from_slice(&projw.b);

    let sizes = &mut ex.cen.sizes;
    sizes.insert("blob_bytes", blob.b.len() as u64);
    sizes.insert("tables_bytes", tables_bytes as u64);
    sizes.insert("bodies_bytes", bodies_bytes as u64);
    sizes.insert("adt_bytes", adtw.b.len() as u64);
    sizes.insert("impl_bytes", impw.b.len() as u64);
    sizes.insert("trait_bytes", trw.b.len() as u64);
    sizes.insert("strings", ex.strs.t.entries.len() as u64);
    sizes.insert("spans", ex.spans.entries.len() as u64);
    sizes.insert("defrefs", ex.defs.entries.len() as u64);
    sizes.insert("types", ex.tys.entries.len() as u64);
    sizes.insert("consts", ex.consts.entries.len() as u64);
    sizes.insert("allocs", ex.allocs.entries.len() as u64);

    let sha = sha256_hex(&blob.b);
    let base = format!("{}.{}", crate_name, crate_type.replace(',', "+"));
    std::fs::create_dir_all(out).ok();
    std::fs::write(out.join(format!("{}.nmrx", base)), &blob.b).expect("write blob");
    let mut js = ex.cen.json();
    // append sha at the end deterministically
    js.truncate(js.rfind('}').unwrap());
    js.push_str(&format!(",\"blob_sha256\":\"{}\"\n}}\n", sha));
    std::fs::write(out.join(format!("{}.census.json", base)), js).expect("write census");
}
