import NoemaShell.Telemetry
import NoemaTests.StoreAgree
import Noema.Lang.Gate
import Codegen.Kernel
import Codegen.Rust
import Codegen.App
import Codegen.HostEgui
/-!
# Emit an application from a store (`noema-emit-app`, WG-6703)

```
noema-emit-app --db DB --out DIR --export ID=NAME ... --command-type ID
```

The definitions named by `--export` (an application's `init`, `step` and `view`) are the roots.  In this order:

1. **holes**: `Noema.Lang.reachableHoles` over the roots; a reachable hole or refusal stops the emission;
2. **host operations**: the store's command type (`--command-type`) must be the declared operations of
   `Codegen.HostEgui.runtime` (`Codegen.App.commandProblems`), so every effect the program can ask for has a
   declared authority;
3. **lowering and print**: `Codegen.Kernel.buildExports` under the Rust table (the scan refuses by name a host
   effect, a missing callee, a byte buffer), `Codegen.Rust.emit`.

Writes `DIR/emitted.rs` and `DIR/interface.txt` (the exports, the command constructors and their authorities).
Nothing is compiled here: the host crate compiles the emitted file.
-/
open Noema Codegen

namespace NoemaTests.EmitApp

structure Cfg where
  db : String := ""
  out : String := ""
  exports : List (String × String) := []
  cmdTy : String := ""

def parseArgs : List String → Cfg → Except String Cfg
  | [], c => .ok c
  | "--db" :: v :: r, c => parseArgs r { c with db := v }
  | "--out" :: v :: r, c => parseArgs r { c with out := v }
  | "--command-type" :: v :: r, c => parseArgs r { c with cmdTy := v }
  | "--export" :: v :: r, c =>
    match v.splitOn "=" with
    | [id, nm] => parseArgs r { c with exports := c.exports ++ [(id, nm)] }
    | _ => .error s!"--export takes ID=NAME, found {v}"
  | a :: _, _ => .error s!"unknown or incomplete argument `{a}`"

def run (c : Cfg) : IO UInt32 := do
  if c.db.isEmpty || c.out.isEmpty || c.exports.isEmpty then
    IO.eprintln "usage: noema-emit-app --db DB --out DIR --export ID=NAME ... [--command-type ID]"
    return 2
  let snap ← NoemaTests.StoreAgree.loadHead c.db
  let roots := c.exports.map (·.1)
  let holes := Noema.Lang.reachableHoles snap roots
  unless holes.isEmpty do
    for (d, ms) in holes do IO.eprintln s!"REFUSED (hole): {d} {ms}"
    return 1
  IO.println s!"no hole or refusal is reachable from {roots}"
  let P := snap.toProgram
  if !c.cmdTy.isEmpty then
    let ps := Codegen.App.commandProblems P Codegen.HostEgui.runtime c.cmdTy
    unless ps.isEmpty do
      for p in ps do IO.eprintln s!"REFUSED (host operation): {p}"
      return 1
    IO.println s!"{c.cmdTy} is the {Codegen.HostEgui.runtime.ops.length} operations of {Codegen.HostEgui.runtime.id}"
  match Codegen.Kernel.buildExports Codegen.Rust.spec P c.exports with
  | .error rs =>
    for r in rs do IO.eprintln s!"REFUSED ({r.construct}): {r.site}: {r.reason}"
    return 1
  | .ok m =>
    match Codegen.Rust.emit m with
    | .refused rs =>
      for r in rs do IO.eprintln s!"REFUSED ({r.construct}): {r.text}"
      return 1
    | .ok t =>
      let src := Text.render t
      IO.FS.createDirAll c.out
      IO.FS.writeFile (System.FilePath.mk c.out / "emitted.rs") src
      let iface := String.intercalate "\n"
        (c.exports.map (fun (id, nm) => s!"export nm_export_{nm} = {id}") ++
         (if c.cmdTy.isEmpty then [] else Codegen.App.interface Codegen.HostEgui.runtime)) ++ "\n"
      IO.FS.writeFile (System.FilePath.mk c.out / "interface.txt") iface
      IO.println s!"emitted {src.length} bytes, {(match m with | .mk ds => ds.length)} declarations to {c.out}/emitted.rs"
      return 0

end NoemaTests.EmitApp

def main (args : List String) : IO UInt32 := NoemaShell.Telemetry.withSwitch args fun rest =>
  match NoemaTests.EmitApp.parseArgs rest {} with
  | .error e => do IO.eprintln e; pure 2
  | .ok c => NoemaTests.EmitApp.run c
