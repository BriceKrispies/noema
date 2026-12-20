import NoemaShell.Telemetry
import NoemaTests.StoreAgree
import NoemaTests.AppEmit
/-!
# Emit an application from a store (`noema-emit-app`, WG-6703, WG-6728)

```
noema-emit-app --db DB --out DIR --export ID=NAME ... --command-type ID [--crate-prefix P] [--crate-bytes N]
noema-emit-app --db DB --check --export ID=NAME ... [--command-type ID]
noema-emit-app --db DB --out DIR --library --export ID=NAME ... [--crate-prefix P] [--crate-bytes N]
```

`--library` emits the exports as a library that host Rust code calls, not as an application: the totality check
(step 1b) is still run and its findings are printed, but they do not stop the emission, because they are the
application runtime's rules (an application may not abort, and may not recurse without a declared bound, WG-6874).
A library's recursion is the caller's Rust recursion, and a failure is a panic (`__nm_fail`) in the caller's thread.
Holes, the scan's refusals, the host operations and the Rust check refuse as before.
Its `interface.txt` also lists every algebraic type instance the code declares, `type <code name> = <program type>`,
so the host can convert its own values to and from them.

`--check` runs steps 1, 1b and 2 only, prints every refusal (not only the first step's) and writes nothing; an
application's landing check runs it.

The definitions named by `--export` (an application's `init`, `step` and `view`) are the roots.  In this order:

1. **holes**: `Noema.Lang.reachableHoles` over the roots; a reachable hole or refusal stops the emission;
1b. **totality** (WG-6874): `Codegen.Totality.check`; an abort reachable from `init`, `step`, `view` or `done`, or a
   recursion that is neither tail-only nor `bounded(depth(N))`, stops the emission;
2. **host operations**: the store's command type (`--command-type`) must be the declared operations of
   `Codegen.HostEgui.runtime` (`Codegen.App.commandProblems`), so every effect the program can ask for has a
   declared authority;
3. **lowering and print**: `Codegen.Kernel.buildExportsPlaced` under the Rust table (the scan refuses by name a host
   effect, a missing callee, a byte buffer), `Codegen.Rust.check`, and `Codegen.RustCrates.crates`: the program as a
   graph of crates cut along its namespaces and dependencies, at most `N` bytes of declarations each (WG-6776,
   `docs/design/rust-crate-graph.md`).

`--command-type` is left out for a view-only application (exports `init` and `view`, no `step`).

Writes the crates `DIR/P_rt`, `DIR/P_<unit>` ... and the root `DIR/P_app` (`P` is `nm` unless given),
`DIR/crates.txt` (the partition) and `DIR/interface.txt` (the exports, the command constructors and their
authorities).  A file is written only when its bytes change, so Cargo, which compares modification times, rebuilds
only the crates whose text changed and the crates above them; a crate directory of `DIR` that the emission no longer
has (one whose `Cargo.toml` starts with `Codegen.RustCrates.marker`) is removed.  Nothing is compiled here: the host
crate depends on `P_app`.
-/
open Noema Codegen

namespace NoemaTests.EmitApp

structure Cfg where
  db : String := ""
  out : String := ""
  exports : List (String × String) := []
  cmdTy : String := ""
  pfx : String := "nm"
  bound : Nat := NoemaTests.AppEmit.defaultCrateBytes
  /-- `--check`: the checks before the lowering only (holes, totality, host operations); nothing is written -/
  checkOnly : Bool := false
  /-- `--library`: the exports are a library's interface, called by host code (WG-7259 in Strata): the totality
  check's findings, which keep an application's runtime from aborting or recursing without a bound, are reported
  and do not stop the emission; holes, the scan, the host operations and the Rust check still do -/
  library : Bool := false

def parseArgs : List String → Cfg → Except String Cfg
  | [], c => .ok c
  | "--db" :: v :: r, c => parseArgs r { c with db := v }
  | "--out" :: v :: r, c => parseArgs r { c with out := v }
  | "--check" :: r, c => parseArgs r { c with checkOnly := true }
  | "--library" :: r, c => parseArgs r { c with library := true }
  | "--command-type" :: v :: r, c => parseArgs r { c with cmdTy := v }
  | "--crate-prefix" :: v :: r, c => parseArgs r { c with pfx := v }
  | "--crate-bytes" :: v :: r, c =>
    match v.toNat? with
    | some n => parseArgs r { c with bound := n }
    | none => .error s!"--crate-bytes takes a number, found {v}"
  | "--export" :: v :: r, c =>
    match v.splitOn "=" with
    | [id, nm] => parseArgs r { c with exports := c.exports ++ [(id, nm)] }
    | _ => .error s!"--export takes ID=NAME, found {v}"
  | a :: _, _ => .error s!"unknown or incomplete argument `{a}`"

def run (c : Cfg) : IO UInt32 := do
  if c.db.isEmpty || (c.out.isEmpty && !c.checkOnly) || c.exports.isEmpty then
    IO.eprintln "usage: noema-emit-app --db DB (--out DIR | --check) --export ID=NAME ... [--command-type ID] [--crate-prefix P] [--crate-bytes N]"
    return 2
  let snap ← NoemaTests.StoreAgree.loadHead c.db
  if c.checkOnly then
    let (rs, info) := NoemaTests.AppEmit.checks snap c.exports c.cmdTy c.library
    for r in rs do IO.println r
    for l in info do IO.println l
    IO.println s!"{rs.length} refusals"
    return if rs.isEmpty then 0 else 1
  match NoemaTests.AppEmit.emit snap c.exports c.cmdTy c.pfx c.bound c.library with
  | .error rs =>
    for r in rs do IO.eprintln r
    return 1
  | .ok e =>
    let out := System.FilePath.mk c.out
    let files := e.files ++ [("crates.txt", e.report), ("interface.txt", e.iface)]
    let (changed, removed) ← NoemaTests.AppEmit.writeTree out files
    for l in e.info do IO.println l
    IO.println s!"written to {c.out}: {changed} of {files.length} files changed, {removed.length} stale crates removed {removed}"
    return 0

end NoemaTests.EmitApp

def main (args : List String) : IO UInt32 := NoemaShell.Telemetry.withSwitch args fun rest =>
  match NoemaTests.EmitApp.parseArgs rest {} with
  | .error e => do IO.eprintln e; pure 2
  | .ok c => NoemaTests.EmitApp.run c
