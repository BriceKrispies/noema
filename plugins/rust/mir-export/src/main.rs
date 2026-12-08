#![feature(rustc_private)]
#![allow(clippy::all)]

extern crate rustc_abi;
extern crate rustc_ast;
extern crate rustc_const_eval;
extern crate rustc_driver;
extern crate rustc_hir;
extern crate rustc_interface;
extern crate rustc_middle;
extern crate rustc_session;
extern crate rustc_span;
extern crate rustc_type_ir;

mod census;
mod enc;
mod export;

use rustc_driver::Compilation;
use rustc_interface::interface;
use rustc_middle::ty::TyCtxt;
use std::path::PathBuf;
use std::process::Command;

struct Cb {
    out: PathBuf,
    crate_kind: String,
}

impl rustc_driver::Callbacks for Cb {
    fn after_analysis<'tcx>(&mut self, _c: &interface::Compiler, tcx: TyCtxt<'tcx>) -> Compilation {
        export::run(tcx, &self.out, &self.crate_kind);
        Compilation::Continue
    }
}

fn main() {
    // Invoked by cargo as RUSTC_WORKSPACE_WRAPPER: argv = [driver, rustc, args...].
    let args: Vec<String> = std::env::args().collect();
    if args.len() < 2 {
        eprintln!("noema-mir-export: use as RUSTC_WORKSPACE_WRAPPER (cargo check --release), see FORMAT.md");
        std::process::exit(2);
    }
    let rustc = args[1].clone();
    let rest: Vec<String> = args[2..].to_vec();
    let is_proc_macro = rest.windows(2).any(|w| w[0] == "--crate-type" && w[1] == "proc-macro");
    let is_build_script = rest
        .windows(2)
        .any(|w| w[0] == "--crate-name" && w[1].starts_with("build_script_"));
    let is_probe = rest.iter().any(|a| a == "-vV" || a == "--print" || a.starts_with("--print="));
    let crate_kind = rest
        .windows(2)
        .find(|w| w[0] == "--crate-type")
        .map(|w| w[1].clone())
        .unwrap_or_else(|| "bin".to_string());
    if is_proc_macro || is_build_script || is_probe || std::env::var_os("NOEMA_MIR_OUT").is_none() {
        let st = Command::new(&rustc).args(&rest).status().expect("spawn rustc");
        std::process::exit(st.code().unwrap_or(1));
    }
    let out = PathBuf::from(std::env::var("NOEMA_MIR_OUT").unwrap());
    let mut full: Vec<String> = vec![rustc.clone()];
    full.extend(rest);
    if !full.iter().any(|a| a.starts_with("--sysroot")) {
        let o = Command::new(&rustc).arg("--print").arg("sysroot").output().expect("sysroot");
        let s = String::from_utf8_lossy(&o.stdout).trim().to_string();
        full.push(format!("--sysroot={}", s));
    }
    full.push("-Zmir-opt-level=0".to_string());
    // generic items' MIR in metadata, so a dependent crate can export their instances (FORMAT.md 5.8)
    full.push("-Zalways-encode-mir".to_string());
    let mut cb = Cb { out, crate_kind };
    rustc_driver::run_compiler(&full, &mut cb);
}
