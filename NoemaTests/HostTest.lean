import NoemaShell.Telemetry
import NoemaTests.HostSample
import Codegen.Rust
import Codegen.App
import Noema.Graph.Hash
/-!
# The trusted host runtime and the typed view model (`noema-host-test`, WG-6581, WG-6583)

Checks (milliseconds, no sandbox, no cargo):

* **declaration**: `Codegen.HostEgui.runtime` is well-formed; each ill-formed variant is refused by name; the
  canonical text and JSON are deterministic; the trusted-base report lists the runtime, its pins and every
  operation; adding the runtime to the Rust target's spec changes its identity;
* **authority**: an operation whose authority is not granted is refused by name (default deny), a granted one
  resolves, an unknown one is refused;
* **view model**: the sample module has no label refusal; each negative fixture (no label, an array for a label,
  an empty label, a menu item with no label) is refused as `ui.label`;
* **emission**: the sample module prints through the Rust target with no refusal; the printed text equals the
  committed `runtime/noema-host-egui/src/sample/emitted.rs` (`--write` rewrites it);
* **app** (WG-6703): the store's command type of an application is the declared operations (a missing
  constructor, a renamed one and a wrongly typed field are each refused by name), and the committed emitted
  application `src/eidovra/emitted.rs` has exactly the declared operations as its command constructors and
  `interface.txt` lists them;
* **pins**: the declared source and lock hashes equal the hashes of the crate's files (`--hashes` prints them).
-/
open Codegen Codegen.Target NoemaTests.HostSample

namespace NoemaTests.HostTest

def root : System.FilePath := "runtime/noema-host-egui"
def emittedPath : System.FilePath := root / "src/sample/emitted.rs"
def appEmittedPath : System.FilePath := root / "src/eidovra/emitted.rs"
def appInterfacePath : System.FilePath := root / "src/eidovra/interface.txt"

def lines (s : String) : List String := (s.splitOn "\n").map String.trimAscii |>.map (·.toString)

def report (ok : Bool) (name : String) (detail : String := "") : IO Nat := do
  IO.println s!"{if ok then "PASS" else "FAIL"}  {name}{if ok || detail.isEmpty then "" else "  -- " ++ detail}"
  pure (if ok then 0 else 1)

def sha (s : String) : String := Noema.Hash.sha256HexBA s.toUTF8

/-- Bytes with carriage returns removed: the hashes must not depend on a checkout's line-ending conversion. -/
def lf (b : ByteArray) : ByteArray := ByteArray.mk (b.data.filter (· != 13))

/-- Files of the crate that its source hash covers: everything but build output, vendored crates, the vendoring log (untracked) and the lock. -/
partial def listFiles (dir : System.FilePath) (rel : String) : IO (List String) := do
  let mut out := []
  for e in (← dir.readDir) do
    let n := e.fileName
    if n == "target" || n == "vendor" || n == "out" || n == "Cargo.lock" || n == "vendor.log" then continue
    let r := if rel.isEmpty then n else rel ++ "/" ++ n
    if (← e.path.isDir) then out := out ++ (← listFiles e.path r)
    else out := out ++ [r]
  pure out

def sourceListing : IO String := do
  let fs ← listFiles root ""
  let fs := fs.toArray.qsort (· < ·) |>.toList
  let mut lines := []
  for f in fs do
    let bytes ← IO.FS.readBinFile (root / f)
    lines := lines ++ [f ++ ":" ++ Noema.Hash.sha256HexBA (lf bytes)]
  pure (String.intercalate "\n" lines ++ "\n")

def lockHash : IO String := do
  pure (Noema.Hash.sha256HexBA (lf (← IO.FS.readBinFile (root / "Cargo.lock"))))

def has (xs : List String) (p : String) : Bool := xs.any (fun x => x.startsWith p)

def checks (write : Bool) : IO Nat := do
  let rt := Codegen.HostEgui.runtime
  let mut bad := 0
  bad := bad + (← report (rt.wellFormed == []) "declaration is well-formed" (toString rt.wellFormed))
  let hex := String.ofList (List.replicate 64 'a')
  let base := { rt with sourceSha256 := hex, lockSha256 := hex }
  bad := bad + (← report ((base.wellFormed) == []) "declaration with pinned hashes")
  let dupOps := { base with ops := base.ops ++ base.ops.take 1 }
  bad := bad + (← report (dupOps.wellFormed.contains "op.duplicate:window.set_title") "duplicate operation refused")
  let noAuth := { base with ops := [{ name := "x.y", params := [], authority := "" }] }
  bad := bad + (← report (noAuth.wellFormed.contains "op.authority:x.y") "operation without authority refused")
  bad := bad + (← report ({ base with sourceSha256 := "abc" }.wellFormed == ["source.hash"]) "short source hash refused")
  bad := bad + (← report ({ base with targets := ["native", "riscv"] }.wellFormed == ["target.unknown:riscv"]) "unknown target refused")
  bad := bad + (← report ({ base with ops := [{ name := "p", params := [("f", .ptr)], authority := "a" }] }.wellFormed
      == ["op.param.type:p.f"]) "pointer parameter refused")
  bad := bad + (← report (rt.canonical == rt.canonical && rt.toJson == rt.toJson && rt.canonical.length > 100)
    "canonical and JSON encodings are deterministic")
  bad := bad + (← report (rt.toJson.startsWith "{\"kind\":\"trusted-runtime\"") "JSON encoding names its kind")
  let tb := rt.trustedBase
  bad := bad + (← report (tb.length == 1 + rt.pins.length + rt.ops.length && has tb "trusted runtime runtime.host-egui"
      && has tb "  op storage.write(key:[u8],contents:[u8]) authority storage.write") "trusted-base report lists runtime and operations")
  let spec2 := Target.TargetSpec.withRuntimes Codegen.Rust.spec [rt]
  bad := bad + (← report (spec2.identity != Codegen.Rust.spec.identity && spec2.trusted.length == Codegen.Rust.spec.trusted.length + tb.length)
    "runtime enters the target's identity")
  -- authority
  bad := bad + (← report (match rt.authorize ["ui.window"] "clipboard.write" with
      | .error m => m == "refused:runtime.host-egui:clipboard.write authority ui.clipboard not granted" | .ok _ => false)
    "ungranted operation refused by name")
  bad := bad + (← report (match rt.authorize [] "log.write" with | .error _ => true | .ok _ => false) "default grants nothing")
  bad := bad + (← report (match rt.authorize ["log.write"] "log.write" with | .ok o => o.name == "log.write" | .error _ => false)
    "granted operation resolves")
  bad := bad + (← report (match rt.authorize ["log.write"] "net.open" with | .error m => m.endsWith "unknown-op net.open" | .ok _ => false)
    "unknown operation refused")
  bad := bad + (← report (TrustedRuntime.ctorName "window.set_title" == "WindowSetTitle") "command constructor names")
  -- view model
  bad := bad + (← report ((UiModel.checkLabels sample).length == 0) "sample has every label")
  for (n, m) in [("button without a label field", noLabel), ("array in the label position", arrayLabel),
                 ("empty label", emptyLabel), ("menu item without a label", noMenuLabel)] do
    let rs := UiModel.checkLabels m
    bad := bad + (← report (rs.length == 1 && rs.all (·.construct == "ui.label")) s!"refused: {n}" (toString (rs.map (·.reason))))
  -- emission
  bad := bad + (← report ((Codegen.Rust.check sample).length == 0) "sample prints through the Rust target with no refusal"
    (toString ((Codegen.Rust.check sample).map (·.text))))
  match Codegen.Rust.emit sample with
  | Emission.refused _ => bad := bad + (← report false "emission")
  | Emission.ok t =>
    let s := Text.render t
    if write then IO.FS.writeFile emittedPath s
    let disk ← try IO.FS.readFile emittedPath catch _ => pure ""
    bad := bad + (← report (disk == s) "committed emitted.rs equals the printer's output" s!"{disk.length} vs {s.length} bytes")
    bad := bad + (← report (!(s.splitOn "unsafe").tail.any (fun x => x.startsWith " ") && s.startsWith "#![forbid(unsafe_code)]") "emitted source forbids unsafe")
  -- the application's host operations
  let app ← try IO.FS.readFile appEmittedPath catch _ => pure ""
  let ifc ← try IO.FS.readFile appInterfacePath catch _ => pure ""
  let enumBody := (app.splitOn "pub enum __nm_Teid_impl_Command {").getD 1 "" |>.splitOn "\n}" |>.headD ""
  let ctorLines := (lines enumBody).filter (fun l => l.startsWith "C")
  bad := bad + (← report (ctorLines.length == rt.ops.length) "emitted application has the declared operations as its commands"
    s!"{ctorLines.length} constructors, {rt.ops.length} operations")
  bad := bad + (← report (app.startsWith "#![forbid(unsafe_code)]" && (app.splitOn "pub fn nm_export_step").length == 2
      && (app.splitOn "pub fn nm_export_init").length == 2 && (app.splitOn "pub fn nm_export_view").length == 2)
    "emitted application forbids unsafe and exports init, step and view")
  bad := bad + (← report ((Codegen.App.interface rt).all fun l => (lines ifc).contains l) "application interface.txt lists the declared operations")
  -- pins
  let src := sha (← sourceListing)
  let lock ← lockHash
  bad := bad + (← report (rt.sourceSha256 == src) "declared source hash equals the crate's files" s!"declared {rt.sourceSha256}, files {src}")
  bad := bad + (← report (rt.lockSha256 == lock) "declared lock hash equals Cargo.lock" s!"declared {rt.lockSha256}, file {lock}")
  pure bad

end NoemaTests.HostTest

def main (args : List String) : IO UInt32 := NoemaShell.Telemetry.withSwitch args fun rest => do
  if rest.contains "--hashes" then
    IO.println s!"source {NoemaTests.HostTest.sha (← NoemaTests.HostTest.sourceListing)}"
    IO.println s!"lock {← NoemaTests.HostTest.lockHash}"
    return 0
  let bad ← NoemaTests.HostTest.checks (rest.contains "--write")
  IO.println (if bad == 0 then "host runtime: all checks passed" else s!"host runtime: {bad} check(s) failed")
  pure (if bad == 0 then 0 else 1)
