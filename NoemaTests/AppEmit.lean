import Noema.Lang.Gate
import Codegen.Kernel
import Codegen.Rust
import Codegen.App
import Codegen.HostEgui
/-!
# Emit an application from a snapshot as Rust (WG-6703, WG-6728)

The shared core of `noema-emit-app` (`NoemaTests.EmitApp`) and `noema-host-test` (which emits the committed demo
application from its sources and compares it with the host crate's committed file).  In this order:

1. **holes**: `Noema.Lang.reachableHoles` over the exported roots; a reachable hole or refusal stops the emission;
2. **host operations**: when a command type is given, it must be the declared operations of
   `Codegen.HostEgui.runtime` (`Codegen.App.commandProblems`), so every effect the program can ask for has a
   declared authority;
3. **lowering and print**: `Codegen.Kernel.buildExports` under the Rust table (the scan refuses by name a host
   effect, a missing callee, a byte buffer), `Codegen.Rust.emit`.

A *view-only* application exports `init` and `view` and no `step`; it has no commands, so no command type is given.
-/
open Noema Codegen

namespace NoemaTests.AppEmit

/-- The emitted Rust, the interface text and the progress lines; or every refusal. -/
def emit (snap : Snapshot) (exports : List (String × String)) (cmdTy : String) :
    Except (List String) (String × String × List String) :=
  let roots := exports.map (·.1)
  let holes := Noema.Lang.reachableHoles snap roots
  if !holes.isEmpty then .error (holes.map fun (d, ms) => s!"REFUSED (hole): {d} {ms}") else
  let info1 := s!"no hole or refusal is reachable from {roots}"
  let P := snap.toProgram
  let cmdProblems := if cmdTy.isEmpty then [] else Codegen.App.commandProblems P Codegen.HostEgui.runtime cmdTy
  if !cmdProblems.isEmpty then .error (cmdProblems.map fun p => s!"REFUSED (host operation): {p}") else
  let info2 := if cmdTy.isEmpty then [] else
    [s!"{cmdTy} is the {Codegen.HostEgui.runtime.ops.length} operations of {Codegen.HostEgui.runtime.id}"]
  match Codegen.Kernel.buildExports Codegen.Rust.spec P exports with
  | .error rs => .error (rs.map fun r => s!"REFUSED ({r.construct}): {r.site}: {r.reason}")
  | .ok m =>
    match Codegen.Rust.emit m with
    | .refused rs => .error (rs.map fun r => s!"REFUSED ({r.construct}): {r.text}")
    | .ok t =>
      -- the host's bridge names the application's state through this alias, so it holds no application's type name
      let stateAlias := match exports.find? (·.2 == "init") with
        | some (id, _) => match snap.get? id with
          | some (.defn { ty := .adt n [], .. }) => s!"\n/// The application's state: the type of its `init` export.\npub type NmState = T{n.replace "." "_"};\n"
          | _ => ""
        | none => ""
      let src := Text.render t ++ stateAlias
      let iface := String.intercalate "\n"
        (exports.map (fun (id, nm) => s!"export nm_export_{nm} = {id}") ++
         (if cmdTy.isEmpty then [] else Codegen.App.interface Codegen.HostEgui.runtime)) ++ "\n"
      .ok (src, iface, [info1] ++ info2 ++
        [s!"emitted {src.length} bytes, {(match m with | .mk ds => ds.length)} declarations"])

end NoemaTests.AppEmit
