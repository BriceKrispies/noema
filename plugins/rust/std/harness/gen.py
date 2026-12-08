#!/usr/bin/env python3
"""Writes the agreement-evidence inputs (WG-6442): cases.txt, support.nm and the Rust harness crate.

    python gen.py OUTDIR [--only SUBSTRING]

OUTDIR gets `cases.txt`, `support.nm` and `rs/` (a cargo crate whose `main` prints `ID<TAB>answer` per case).
"""
import os, re, sys, shutil, importlib, glob

here = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, here)
import core


def main():
    args = sys.argv[1:]
    out = args[0]
    only = args[args.index('--only') + 1] if '--only' in args else None
    for f in sorted(glob.glob(os.path.join(here, 'specs_*.py'))):
        importlib.import_module(os.path.basename(f)[:-3])
    specs = [s for s in core.SPECS if only is None or only in s.path]
    cases = core.expand(specs)
    cases += [c for c in core.RAW if only is None or only in c[0]]
    os.makedirs(os.path.join(out, 'rs', 'src'), exist_ok=True)
    # the `@eff` variants (WG-6519, harness/effs.py) answer each case of their model as the model does: the case again,
    # the variant called, with the Rust answer of the case (`ID~eff`)
    effp = os.path.join(here, '..', 'models', '95_eff.nm')
    eff = set(re.findall(r'^\(def "(.+)@eff"', open(effp, encoding='utf-8').read(), re.M)) if os.path.exists(effp) else set()
    with open(os.path.join(out, 'cases.txt'), 'w', encoding='utf-8', newline='\n') as f:
        for cid, nm, rs in cases:
            assert '\t' not in nm and '\n' not in nm, cid
            f.write(f'{cid}\t{nm}\n')
            m = re.match(r'\("((?:[^"\\]|\\.)*)"', nm)
            if m and m.group(1) in eff:
                f.write(f'{cid}~eff\t("{m.group(1)}@eff"{nm[m.end():]}\n')
    with open(os.path.join(out, 'support.nm'), 'w', encoding='utf-8', newline='\n') as f:
        f.write(core.support_nm())
    shutil.copy(os.path.join(here, 'enc.rs'), os.path.join(out, 'rs', 'src', 'enc.rs'))
    with open(os.path.join(out, 'rs', 'Cargo.toml'), 'w', newline='\n') as f:
        f.write('''[package]
name = "ruststd-harness"
version = "0.0.0"
edition = "2021"

[dependencies]
# a library of the trusted base, tested against its models (WG-6519); the version rho locks
generic-array = "=0.14.7"
block-buffer = "=0.10.4"
sha2 = { version = "=0.10.9", features = ["compress"] }

[profile.release]
opt-level = 1
overflow-checks = false
debug-assertions = false
panic = "unwind"
codegen-units = 16
''')
    with open(os.path.join(out, 'rs', 'rust-toolchain.toml'), 'w', newline='\n') as f:
        f.write('[toolchain]\nchannel = "nightly-2026-04-16"\n')
    lines = ['#![allow(unused, clippy::all, unused_parens, unnecessary_transmutes)]',
             '#![feature(try_trait_v2, hint_must_use)]',
             'mod enc;', 'use enc::*;', 'mod support {', 'use super::*;', core.support_rs(), '}', 'use support::*;']
    chunk = 120
    groups = [cases[i:i + chunk] for i in range(0, len(cases), chunk)]
    for gi, g in enumerate(groups):
        lines.append(f'fn g{gi}(o: &mut Out) {{')
        for cid, nm, rs in g:
            lines.append(f'    o.case("{cid}", || {rs});')
        lines.append('}')
    lines.append('fn main() {')
    lines.append('    std::panic::set_hook(Box::new(|_| {}));')
    lines.append('    let mut o = Out { lines: Vec::new() };')
    for gi in range(len(groups)):
        lines.append(f'    g{gi}(&mut o);')
    lines.append('    for l in &o.lines { println!("{}", l); }')
    lines.append('}')
    with open(os.path.join(out, 'rs', 'src', 'main.rs'), 'w', encoding='utf-8', newline='\n') as f:
        f.write('\n'.join(lines) + '\n')
    print(f'{len(cases)} cases over {len(specs)} specs')
    for m in sorted(core.MISSING):
        print('missing closure:', m)


main()
