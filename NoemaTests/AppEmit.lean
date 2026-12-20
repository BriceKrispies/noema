import Noema.Lang.Gate
import Codegen.Kernel
import Codegen.Rust
import Codegen.RustCrates
import Codegen.App
import Codegen.HostEgui
import Codegen.Totality
import Codegen.Address
/-!
# Emit an application from a snapshot as Rust (WG-6703, WG-6728)

The shared core of `noema-emit-app` (`NoemaTests.EmitApp`) and `noema-host-test` (which emits the committed demo
application from its sources and compares it with the host crate's committed file).  In this order:

1. **holes**: `Noema.Lang.reachableHoles` over the exported roots; a reachable hole or refusal stops the emission;
1b. **totality** (WG-6874, `docs/design/app-runtime.md` section 7.1): `Codegen.Totality.check` over the exports; an
   abort reachable from `init`, `step`, `view` or `done`, or a recursion that is neither tail-only nor declared
   `bounded(depth(N))`, stops the emission, each refusal naming the definition and the path from a root;
1c. **addresses** (WG-6968, `docs/design/ui-addressing.md` 5.1): `Codegen.Address.check` over the exports of an
   application with a view; a name that is not a literal or not of the name grammar, an empty name, two siblings of one
   array literal at one address, or an unkeyed node built once per element of a repeated construction stops the
   emission, each refusal naming the definition;
2. **host operations**: when a command type is given, it must be the declared operations of
   `Codegen.HostEgui.runtime` (`Codegen.App.commandProblems`), so every effect the program can ask for has a
   declared authority;
3. **lowering and print**: `Codegen.Kernel.buildExports` under the Rust table (the scan refuses by name a host
   effect, a missing callee, a byte buffer), `Codegen.Rust.emit`.

A *view-only* application exports `init` and `view` and no `step`; it has no commands, so no command type is given.
-/
open Noema Codegen

namespace NoemaTests.AppEmit

/-- The crate graph's default bound: the most bytes of printed declarations in one crate (WG-6776,
`docs/design/rust-crate-graph.md` §3.2; set from the measurement recorded there). -/
def defaultCrateBytes : Nat := 1000000

/-- What an emission gives: the files of the crate graph (relative path, contents; sorted), the partition's report,
the interface text and the progress lines. -/
structure Emitted where
  files : List (String × String)
  report : String
  iface : String
  info : List String

/-- The depth a definition's `bounded(depth(N))` note declares (`D#bounded`). -/
def boundOf (snap : Snapshot) (d : String) : Option Nat :=
  match snap.get? (d ++ "#bounded") with
  | some (.note _ text) => Codegen.Totality.parseBound text
  | _ => none

/-- The totality check of an application's exports: the refusals (one line each) and the lowering's plan. -/
def totality (snap : Snapshot) (exports : List (String × String)) : Codegen.Totality.Result :=
  Codegen.Totality.check snap.toProgram exports (boundOf snap)

/-- The address refusals of an application (`Codegen.Address.check`): only when it exports a `view`. -/
def addresses (P : Program) (exports : List (String × String)) : List String :=
  if exports.any (·.2 == "view") then Codegen.Address.check P exports else []

/-- Every refusal of the checks before the lowering: holes, totality, addresses, host operations. -/
def checks (snap : Snapshot) (exports : List (String × String)) (cmdTy : String) (library : Bool := false) :
    List String × List String :=
  let roots := exports.map (·.1)
  let holes := Noema.Lang.reachableHoles snap roots
  let hs := holes.map fun (d, ms) => s!"REFUSED (hole): {d} {ms}"
  let t := totality snap exports
  let ts := (if library then [] else t.refusals).map fun r =>
    let c := (r.splitOn ":").headD "totality"
    s!"REFUSED ({c}): {String.ofList (r.toList.drop (c.length + 2))}"
  let P := snap.toProgram
  let adr := addresses P exports
  let cs := if cmdTy.isEmpty then [] else
    (Codegen.App.commandProblems P Codegen.HostEgui.runtime cmdTy).map fun p => s!"REFUSED (host operation): {p}"
  (hs ++ ts ++ adr ++ cs, [s!"totality: {t.nodes} nodes, {t.edges} edges, {t.plan.tailOnly.length} tail-only and {t.plan.bounded.length} bounded components"] ++
    (if library then [s!"library: {t.refusals.length} totality findings do not apply to a library (its caller is host code, not the application runtime)"] else []))

/-- The emitted crate graph (crate names `pfx_*`, at most `bound` bytes of declarations per crate); or every
refusal. -/
def emit (snap : Snapshot) (exports : List (String × String)) (cmdTy : String) (pfx : String := "nm")
    (bound : Nat := defaultCrateBytes) (library : Bool := false) : Except (List String) Emitted :=
  let roots := exports.map (·.1)
  let holes := Noema.Lang.reachableHoles snap roots
  if !holes.isEmpty then .error (holes.map fun (d, ms) => s!"REFUSED (hole): {d} {ms}") else
  let info1 := s!"no hole or refusal is reachable from {roots}"
  let tot := totality snap exports
  if !library && !tot.refusals.isEmpty then .error ((checks snap exports "").1) else
  let info1 := info1 ++ s!"; totality: {tot.nodes} nodes, {tot.plan.tailOnly.length} tail-only and {tot.plan.bounded.length} bounded components"
  let P := snap.toProgram
  let addrs := addresses P exports
  if !addrs.isEmpty then .error addrs else
  let cmdProblems := if cmdTy.isEmpty then [] else Codegen.App.commandProblems P Codegen.HostEgui.runtime cmdTy
  if !cmdProblems.isEmpty then .error (cmdProblems.map fun p => s!"REFUSED (host operation): {p}") else
  let info2 := if cmdTy.isEmpty then [] else
    [s!"{cmdTy} is the {Codegen.HostEgui.runtime.ops.length} operations of {Codegen.HostEgui.runtime.id}"]
  -- a tail-only cycle is lowered as a loop: of one definition in place, of several as one merged loop
  let defOf (n : String) : String := (((n.splitOn "{").headD n).splitOn "|").headD n
  let cycles := tot.plan.tailOnly.map fun ms => (ms.map defOf).eraseDups
  let loops := ((cycles.filter (·.length == 1)).flatten).eraseDups
  let mloops := cycles.filter (·.length > 1)
  -- a definition deep in the call graph checks the stack at entry (a long chain that is not a recursion)
  let deep := (tot.plan.deep.map defOf).eraseDups
  -- a member of a bounded recursion checks its component's depth and the stack at entry
  let bounded := ((tot.plan.bounded.zip (List.range tot.plan.bounded.length)).flatMap fun ((ms, n), k) =>
    ((ms.filter (!Codegen.Totality.isLambda ·)).map defOf).eraseDups.map fun d => (d, k, n))
  match Codegen.Kernel.buildExportsTyped Codegen.Rust.spec P exports loops bounded mloops deep with
  | .error rs => .error (rs.map fun r => s!"REFUSED ({r.construct}): {r.site}: {r.reason}")
  | .ok (m, places, types) =>
    match Codegen.Rust.check m with
    | r :: rs => .error ((r :: rs).map fun r => s!"REFUSED ({r.construct}): {r.site}: {r.reason}")
    | [] =>
      -- the host's bridge names the application's state through this alias, so it holds no application's type name
      let stateAlias := match exports.find? (·.2 == "init") with
        | some (id, _) => match snap.get? id with
          | some (.defn { ty := .adt n [], .. }) => s!"\n/// The application's state: the type of its `init` export.\npub type NmState = T{n.replace "." "_"};\n"
          | _ => ""
        | none => ""
      let (files, report) := Codegen.RustCrates.crates pfx bound m places stateAlias
      let iface := String.intercalate "\n"
        (exports.map (fun (id, nm) => s!"export nm_export_{nm} = {id}") ++
         (if cmdTy.isEmpty then [] else Codegen.App.interface Codegen.HostEgui.runtime) ++
         -- a library's host converts its values to and from the program's types: which code type is which
         (if library then types.map fun (nm, key) => s!"type {nm} = {key}" else [])) ++ "\n"
      let bytes := files.foldl (fun a (_, t) => a + t.utf8ByteSize) 0
      let crates := (files.filter (·.1.endsWith "/Cargo.toml")).length
      .ok { files, report, iface, info := [info1] ++ info2 ++
        [s!"emitted {bytes} bytes in {crates} crates, {(match m with | .mk ds => ds.length)} declarations"] }

/-- Write `text` to `path` unless the file already holds exactly it (its modification time is then kept). -/
def writeIfChanged (path : System.FilePath) (text : String) : IO Bool := do
  let old ← try some <$> IO.FS.readFile path catch _ => pure none
  if old == some text then return false
  if let some d := path.parent then IO.FS.createDirAll d
  IO.FS.writeFile path text
  return true

/-- Write the emission into `out`: changed files only, and remove the emitter's crate directories it no longer has. -/
def writeTree (out : System.FilePath) (files : List (String × String)) : IO (Nat × List String) := do
  IO.FS.createDirAll out
  let mut changed := 0
  for (rel, text) in files do
    if ← writeIfChanged (out / rel) text then changed := changed + 1
  let keep := files.map fun (rel, _) => (rel.splitOn "/").headD ""
  let mut removed := []
  for e in (← out.readDir) do
    if !(← e.path.isDir) || keep.contains e.fileName then continue
    let toml ← try IO.FS.readFile (e.path / "Cargo.toml") catch _ => pure ""
    if toml.startsWith Codegen.RustCrates.marker then
      IO.FS.removeDirAll e.path
      removed := removed ++ [e.fileName]
  return (changed, removed)

end NoemaTests.AppEmit
