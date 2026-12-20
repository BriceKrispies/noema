import NoemaShell.Telemetry
import NoemaTests.AppEmit
import Noema.Lang.File
import Noema.Lib.Stdlib
import Codegen.Rust
import Codegen.Kernel
import Codegen.App
import Noema.Graph.Hash
/-!
# The trusted host runtime and the frame types it draws (`noema-host-test`, WG-6581, WG-6583, WG-6728)

Checks (milliseconds, no sandbox, no cargo):

* **declaration**: `Codegen.HostEgui.runtime` is well-formed; each ill-formed variant is refused by name; the
  canonical text and JSON are deterministic; the trusted-base report lists the runtime, its pins and every
  operation; adding the runtime to the Rust target's spec changes its identity;
* **authority**: an operation whose authority is not granted is refused by name (default deny), a granted one
  resolves, an unknown one is refused;
* **application types**: the host draws `std.ui.Frame` and reports `std.app.Event`; the library's `std.app.Command`
  is the declared operations and a type that is not is refused by name;
* **demo application**: the sources `examples/noema-lang/ui-demo/ui-demo.nl` emit through the Rust target (the
  same function `noema-emit-app` runs) to exactly the committed crate graph `app/` (crates `nm_*`), and its view-only
  emission (`init` and `view`) to exactly the committed `app-view/` (crates `nmv_*`), file for file with no other
  crate; every crate forbids unsafe code, both name the std types the bridge reads, and the full one has the declared
  operations as its commands (`--write` rewrites the committed trees);
* **no application in the host**: no source of the crate but the emitted files names an application;
* **totality** (WG-6874): `Codegen.Totality` admits a self tail call as a loop and a `bounded(depth(N))` recursion,
  and refuses an unbounded recursion, a cycle through a closure kept in a record and a reachable hole, by name;
* **pins**: the declared source and lock hashes equal the hashes of the crate's files (`--hashes` prints them).
-/
open Noema Codegen Codegen.Target

namespace NoemaTests.HostTest

def root : System.FilePath := "runtime/noema-host-egui"
/-- The committed emitted crate graphs (WG-6776): the demo (crates `nm_*`) and its view-only form (`nmv_*`). -/
def appEmittedDir : System.FilePath := root / "app"
def viewEmittedDir : System.FilePath := root / "app-view"
def demoPath : System.FilePath := "examples/noema-lang/ui-demo/ui-demo.nl"
def demoExports : List (String × String) :=
  [("ui.demo.init", "init"), ("ui.demo.step", "step"), ("ui.demo.view", "view")]
def demoViewExports : List (String × String) := [("ui.demo.init", "init"), ("ui.demo.view", "view")]

/-- The demo's sources as a snapshot: the file's objects and the standard library, as `noema-lang check` reads them. -/
def demoSnapshot : IO Snapshot := do
  let text ← IO.FS.readFile demoPath
  match Noema.Lang.elabFile { checkSpec := false } text with
  | .error e => throw (IO.userError s!"{demoPath}:{e.render}")
  | .ok p => pure (Snapshot.ofList (Noema.Stdlib.objects ++ p.objs.toList))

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

/-- The totality check's fixture (WG-6874): a definition that tail-calls itself (lowered as a loop), one that recurses
without a bound (refused), the same with `bounded(depth(64))` (admitted), a closure taken out of a record and called
(its cycle found through the call of an unknown function), and an abort reachable from a root. -/
def totalitySource : String := "module tot.t.
type $Box :: Mk(f: arrow(int, [], int)).
def $loop :: arrow(int, [], arrow(int, [], int)).
$loop(N, A) := ( prim(intLe, [N, lit(int(0))]) -> A ; app(ref($loop), prim(intSub, [N, lit(int(1))]), prim(intAdd, [A, lit(int(1))])) ).
def $deep :: arrow(int, [], int).
$deep(N) := ( prim(intLe, [N, lit(int(0))]) -> lit(int(0)) ; prim(intAdd, [lit(int(1)), app(ref($deep), prim(intSub, [N, lit(int(1))]))]) ).
def $ok :: arrow(int, [], int).
$ok(N) := ( prim(intLe, [N, lit(int(0))]) -> lit(int(0)) ; prim(intAdd, [lit(int(1)), app(ref($ok), prim(intSub, [N, lit(int(1))]))]) ).
note $ok :: bounded(depth(64)).
def $viaBox :: arrow(adt($Box, []), [], arrow(int, [], int)).
$viaBox(Mk(F), N) := app(F, N).
def $boxed :: arrow(int, [], int).
$boxed(N) := app(ref($viaBox), con($Box, [], 'Mk', [ref($boxed)]), N).
def $bad :: arrow(int, [], int).
$bad(N) := ( prim(intLe, [N, lit(int(0))]) -> hole(int, \"later\") ; N ).
def $even :: arrow(int, [], arrow(bool, [], bool)).
$even(N, B) := ( prim(intLe, [N, lit(int(0))]) -> B ; app(ref($odd), prim(intSub, [N, lit(int(1))]), B) ).
def $odd :: arrow(int, [], arrow(bool, [], bool)).
$odd(N, B) := ( prim(intLe, [N, lit(int(0))]) -> lit(bool(false)) ; app(ref($even), prim(intSub, [N, lit(int(1))]), B) ).
def $count :: arrow(int, [], int).
$count(N) := (LP is fn(Lp, I, int, [], arrow(int, [], int), fn(G, A, int, [], int, ( prim(intLe, [I, lit(int(0))]) -> A ; app(app(Lp, prim(intSub, [I, lit(int(1))])), prim(intAdd, [A, N])) ))), app(app(LP, N), lit(int(0)))).
def $local :: arrow(int, [], int).
$local(N) := app(fn(Lp, I, int, [], int, ( prim(intLe, [I, lit(int(0))]) -> lit(int(0)) ; prim(intAdd, [N, app(Lp, prim(intSub, [I, lit(int(1))]))]) )), N).
"

def totalityChecks : IO Nat := do
  let p ← match Noema.Lang.elabFile { checkSpec := false } totalitySource with
    | .error e => throw (IO.userError s!"totality fixture: {e.render}")
    | .ok p => pure p
  let snap := Snapshot.ofList (Noema.Stdlib.objects ++ p.objs.toList)
  let run (roots : List String) := NoemaTests.AppEmit.totality snap (roots.map fun r => (r, r))
  let mut bad := 0
  let l := run ["tot.t.loop"]
  bad := bad + (← report (l.refusals.isEmpty && l.plan.tailOnly == [["tot.t.loop"]]) "a self tail call is admitted as a loop"
    (toString l.refusals))
  let d := run ["tot.t.deep"]
  bad := bad + (← report (d.refusals.length == 1 && (d.refusals.headD "").startsWith "totality.recursion: def tot.t.deep: call of tot.t.deep")
    "an unbounded recursion is refused by name" (toString d.refusals))
  let o := run ["tot.t.ok"]
  bad := bad + (← report (o.refusals.isEmpty && o.plan.bounded == [(["tot.t.ok"], 64)]) "bounded(depth(64)) admits the recursion"
    (toString o.refusals))
  let b := run ["tot.t.boxed"]
  bad := bad + (← report (b.refusals.any (·.startsWith "totality.recursion: def tot.t.")) "a cycle through a closure in a record is found"
    (toString b.refusals))
  let h := run ["tot.t.bad"]
  bad := bad + (← report (h.refusals == ["totality.abort: def tot.t.bad: a hole \"hole:later\" is reachable from tot.t.bad"])
    "a reachable hole is refused with its path" (toString h.refusals))
  -- a library (`noema-emit-app --library`): the totality findings do not stop the emission, a hole still does
  let isOk : Except (List String) NoemaTests.AppEmit.Emitted → Bool | .ok _ => true | .error _ => false
  bad := bad + (← report (!isOk (NoemaTests.AppEmit.emit snap [("tot.t.deep", "deep")] "")) "an application refuses an unbounded recursion" "")
  bad := bad + (← report (isOk (NoemaTests.AppEmit.emit snap [("tot.t.deep", "deep")] "" (library := true)))
    "a library admits an unbounded recursion" "")
  bad := bad + (← report (!isOk (NoemaTests.AppEmit.emit snap [("tot.t.bad", "bad")] "" (library := true)))
    "a library still refuses a reachable hole" "")
  bad := bad + (← report (((NoemaTests.AppEmit.checks snap [("tot.t.deep", "deep")] "" true).1).isEmpty)
    "a library's check lists no totality refusal" "")
  let libBox := NoemaTests.AppEmit.emit snap [("tot.t.viaBox", "via")] "" (library := true)
  bad := bad + (← report (match libBox with | .ok e => (e.iface.splitOn "\n").contains "type Ttot_t_Box = tot.t.Box[]" | .error _ => false)
    "a library's interface names the code type of each program type" (match libBox with | .ok e => e.iface | .error rs => toString rs))
  -- a mutual tail cycle is admitted and lowered to one loop per member: a loop over the member tag
  let m := run ["tot.t.even"]
  let cyc := m.plan.tailOnly.find? (·.length == 2)
  let isMerged : Codegen.St → Bool
    | .loop _ [.sw _ _ arms _] => arms.length == 2
    | _ => false
  let lowered := match Codegen.Kernel.lowerExportsPlaced snap.toProgram [("tot.t.even", "even")] []  []
      [["tot.t.even", "tot.t.odd"]] with
    | .ok (.mk ds, _) => ds.any fun
      | .func (.mk _ _ _ _ _ _ _ bs) => bs.any fun (.mk _ sts) => sts.any isMerged
      | _ => false
    | .error _ => false
  bad := bad + (← report (m.refusals.isEmpty && cyc.isSome && lowered) "a mutual tail cycle is admitted and lowered to one loop"
    (toString m.refusals ++ " " ++ toString m.plan.tailOnly))
  -- a local function that calls itself only in tail position (a loop translated from Rust) is lifted to a definition:
  -- admitted as tail-only and lowered as a loop; a local function that recurses otherwise stays refused
  let c := run ["tot.t.count"]
  let hasLoop : Codegen.St → Bool
    | .loop _ _ => true
    | _ => false
  let countLowered := match Codegen.Kernel.lowerExportsPlaced snap.toProgram [("tot.t.count", "count")]
      ["tot.t.count/loop0"] with
    | .ok (.mk ds, _) => ds.any fun
      | .func (.mk _ link _ _ _ _ _ bs) => link.startsWith "tot.t.count/loop0#" && bs.any fun (.mk _ sts) => sts.any hasLoop
      | _ => false
    | .error _ => false
  bad := bad + (← report (c.refusals.isEmpty && c.plan.tailOnly == [["tot.t.count/loop0"]] && countLowered)
    "a local tail loop is lifted, admitted as tail-only and lowered to a loop" (toString c.refusals ++ " " ++ toString c.plan.tailOnly))
  let owner := "tot.t.count"
  let src := snap.toProgram
  let some dd := src.def? owner | throw (IO.userError "missing local loop fixture")
  let occupied := Codegen.Totality.withDefs src (({} : Std.HashMap DefId DefDecl).insert (owner ++ "/loop0") dd)
  let shifted := Codegen.Totality.check occupied [(owner, "count")] (fun _ => none)
  bad := bad + (← report (shifted.refusals.isEmpty && shifted.plan.tailOnly == [[owner ++ "/loop1"]])
    "a lifted loop skips an existing definition" (toString shifted.plan.tailOnly))
  let full := { src with def? := fun _ => some dd }
  let exhausted := (Codegen.Totality.loopName full).run { owner, params := 0, extra := {} }
  bad := bad + (← report (match exhausted with | .error _ => true | .ok _ => false)
    "an exhausted name search never returns an unchecked definition" "")
  bad := bad + (← report (isOk (NoemaTests.AppEmit.emit snap [(owner, "count")] "" (library := true)))
    "the typed library path emits a lifted local loop" "")
  let lr := run ["tot.t.local"]
  bad := bad + (← report (lr.refusals.length == 1 &&
      (lr.refusals.headD "").startsWith "totality.recursion: def tot.t.local: a local function is recursive")
    "a local function that recurses other than in tail position is refused" (toString lr.refusals))
  -- its Rust, for a compile by hand (`rustc --crate-type lib out/wg6874-merged/lib.rs`)
  if let .ok (md, _) := Codegen.Kernel.lowerExportsPlaced snap.toProgram [("tot.t.even", "even")] [] [] [["tot.t.even", "tot.t.odd"]] then
    if let .ok t := Codegen.Rust.emit md then
      IO.FS.createDirAll "out/wg6874-merged"
      IO.FS.writeFile "out/wg6874-merged/lib.rs" (Text.render t)
  pure bad

/-- A record rebuilt with some fields unchanged is a record update only at the same type arguments: rebuilding a
`P(int, str)` as a `P(str, str)` changes the type, which `S { f_0: x, ..base }` cannot. -/
def recUpdSource : String := "module upd.t.
type $P(A, B) :: P(a: A, b: B).
def $bump :: arrow(adt($P, [int, str]), [], adt($P, [int, str])).
$bump(P(A, B)) := con($P, [int, str], 'P', [prim(intAdd, [A, lit(int(1))]), B]).
def $retype :: arrow(adt($P, [int, str]), [], adt($P, [str, str])).
$retype(P(A, B)) := con($P, [str, str], 'P', [prim(strOfInt, [A]), B]).
"

def recUpdChecks : IO Nat := do
  let p ← match Noema.Lang.elabFile { checkSpec := false } recUpdSource with
    | .error e => throw (IO.userError s!"record update fixture: {e.render}")
    | .ok p => pure p
  let snap := Snapshot.ofList (Noema.Stdlib.objects ++ p.objs.toList)
  let rust (d : String) : String :=
    match Codegen.Kernel.lowerExportsPlaced snap.toProgram [(d, "f")] with
    | .ok (md, _) => match Codegen.Rust.emit md with | .ok t => Text.render t | .refused _ => "(print refused)"
    | .error e => "(lowering error) " ++ e
  let mut bad := 0
  let b := rust "upd.t.bump"
  -- a record update of a record variable names every field: the kept one is moved out of the base, not cloned (WG-7259)
  bad := bad + (← report ((b.splitOn "f_1: a0.f_1 }").length > 1 && (b.splitOn "a0.f_1.clone()").length == 1)
    "a record rebuilt at its own type is a record update that moves the kept field" b)
  let r := rust "upd.t.retype"
  bad := bad + (← report (!r.startsWith "(" && (r.splitOn ", ..").length == 1)
    "a record rebuilt at other type arguments is built whole" r)
  pure bad

/-- The address fixture (WG-6968): one definition per refusal of `Codegen.Address`, and the patterns it admits. -/
def addressSource : String := "module adr.t.
def $r :: adt(std.ui.Rect, []).
$r := con(std.ui.Rect, [], 'Mk', [lit(i32(0)), lit(i32(0)), lit(i32(10)), lit(i32(10))]).
def $lab :: adt(std.ui.Label, []).
$lab := con(std.ui.Label, [], 'Mk', [lit(u8(65)), lit(str(\"\"))]).
def $none :: array(adt(std.ui.Node, [])).
$none := prim(arrEmpty(adt(std.ui.Node, [])), []).
def $sc :: arrow(adt(std.ui.At, []), [], arrow(array(adt(std.ui.Node, [])), [], adt(std.ui.Node, []))).
$sc(A, K) := con(std.ui.Node, [], 'Scoped', [ref($r), A, con(std.ui.Scope, [], 'Row', []), ref($lab), K]).
def $at0 :: arrow(adt(std.ui.Name, []), [], adt(std.ui.At, [])).
$at0(N) := con(std.ui.At, [], 'Mk', [N, con(std.ui.Key, [], 'NoKey', []), con(std.ui.Role, [], 'Auto', []), lit(u32(1))]).
def $form :: adt(std.ui.Node, []).
$form := app(ref($sc), app(ref($at0), app(ref(std.ui.name), lit(str(\"Bad_Name\")))), ref($none)).
def $empty :: adt(std.ui.Node, []).
$empty := app(ref($sc), app(ref($at0), app(ref(std.ui.name), lit(str(\"\")))), ref($none)).
def $nonlit :: arrow(str, [], adt(std.ui.Node, [])).
$nonlit(S) := app(ref($sc), app(ref($at0), app(ref(std.ui.name), S)), ref($none)).
def $sibs :: array(adt(std.ui.Node, [])).
$sibs := prim(arrPush(adt(std.ui.Node, [])), [prim(arrPush(adt(std.ui.Node, [])), [prim(arrEmpty(adt(std.ui.Node, [])), []), con(std.ui.Node, [], 'Scoped', [ref($r), con(std.ui.At, [], 'Mk', [app(ref(std.ui.name), lit(str(\"row\"))), con(std.ui.Key, [], 'NoKey', []), con(std.ui.Role, [], 'Auto', []), lit(u32(1))]), con(std.ui.Scope, [], 'Row', []), ref($lab), ref($none)])]), con(std.ui.Node, [], 'Scoped', [ref($r), con(std.ui.At, [], 'Mk', [app(ref(std.ui.name), lit(str(\"row\"))), con(std.ui.Key, [], 'NoKey', []), con(std.ui.Role, [], 'Auto', []), lit(u32(2))]), con(std.ui.Scope, [], 'Row', []), ref($lab), ref($none)])]).
def $rep :: array(adt(std.ui.Node, [])).
$rep := app(ref(std.array.tabulate, [adt(std.ui.Node, [])]), lit(int(3)), fn(F, I, int, [], adt(std.ui.Node, []), con(std.ui.Node, [], 'Scoped', [ref($r), con(std.ui.At, [], 'Mk', [app(ref(std.ui.name), lit(str(\"row\"))), con(std.ui.Key, [], 'NoKey', []), con(std.ui.Role, [], 'Auto', []), lit(u32(1))]), con(std.ui.Scope, [], 'Row', []), ref($lab), ref($none)]))).
def $keyed :: array(adt(std.ui.Node, [])).
$keyed := app(ref(std.array.tabulate, [adt(std.ui.Node, [])]), lit(int(3)), fn(F, I, int, [], adt(std.ui.Node, []), con(std.ui.Node, [], 'Scoped', [ref($r), con(std.ui.At, [], 'Mk', [app(ref(std.ui.name), lit(str(\"row\"))), con(std.ui.Key, [], 'KeyNum', [prim(u64OfInt, [I])]), con(std.ui.Role, [], 'Auto', []), lit(u32(1))]), con(std.ui.Scope, [], 'Row', []), ref($lab), prim(arrPush(adt(std.ui.Node, [])), [ref($none), con(std.ui.Node, [], 'Scoped', [ref($r), con(std.ui.At, [], 'Mk', [app(ref(std.ui.name), lit(str(\"eye\"))), con(std.ui.Key, [], 'NoKey', []), con(std.ui.Role, [], 'Toggle', []), lit(u32(2))]), con(std.ui.Scope, [], 'Row', []), ref($lab), ref($none)])])]))).
def $helper :: array(adt(std.ui.Node, [])).
$helper := app(ref(std.array.tabulate, [adt(std.ui.Node, [])]), lit(int(3)), fn(F, I, int, [], adt(std.ui.Node, []), app(ref($sc), app(ref($at0), app(ref(std.ui.name), lit(str(\"cell\")))), ref($none)))).
"

/-- Each `address.*` refusal on its fixture, and the keyed and nested patterns admitted (WG-6968, design 5.1). -/
def addressChecks : IO Nat := do
  let p ← match Noema.Lang.elabFile { checkSpec := false } addressSource with
    | .error e => throw (IO.userError s!"address fixture: {e.render}")
    | .ok p => pure p
  let P := (Snapshot.ofList (Noema.Stdlib.objects ++ p.objs.toList)).toProgram
  let run (root : String) := Codegen.Address.check P [(root, "view")]
  let refuses (root code : String) := (run root).any fun l => l.startsWith s!"REFUSED ({code}): "
  let mut bad := 0
  for (root, code, what) in [("adr.t.form", "address.name-form", "a name not of the grammar"),
      ("adr.t.empty", "address.missing", "the empty name"), ("adr.t.nonlit", "address.name-literal", "a name that is not a literal"),
      ("adr.t.sibs", "address.sibling-duplicate", "two siblings of one array literal at one address"),
      ("adr.t.rep", "address.repeat-unkeyed", "an unkeyed node built once per element"),
      ("adr.t.helper", "address.repeat-unkeyed", "an unkeyed node built by a helper once per element")] do
    bad := bad + (← report (refuses root code) s!"{what} is refused as {code}" (toString (run root)))
  bad := bad + (← report (run "adr.t.keyed" == [])
    "a keyed row and an unkeyed control inside it are admitted" (toString (run "adr.t.keyed")))
  bad := bad + (← report ((run "adr.t.form").all (·.contains "def adr.t.form")) "a refusal names its definition" (toString (run "adr.t.form")))
  pure bad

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
  -- the application operations: open a URL, pick a file, write a file (default deny, each under its own authority)
  for (op, auth, ctor) in [("open_url", "app.open_url", "OpenUrl"), ("pick_file", "app.pick_file", "PickFile"),
                           ("write_file", "app.write_file", "WriteFile")] do
    bad := bad + (← report (TrustedRuntime.ctorName op == ctor) s!"{op} is the constructor {ctor}")
    bad := bad + (← report (match rt.authorize [] op with
        | .error m => m == s!"refused:runtime.host-egui:{op} authority {auth} not granted" | .ok _ => false)
      s!"{op} is refused by default")
    bad := bad + (← report (match rt.authorize ["ui.window", "ui.clipboard", "storage.write"] op with | .error _ => true | .ok _ => false)
      s!"{op} is refused under other grants")
    bad := bad + (← report (match rt.authorize [auth] op with | .ok o => o.name == op && o.authority == auth | .error _ => false)
      s!"{op} runs under {auth}")
    bad := bad + (← report (match rt.authorize [auth] "window.close" with | .error _ => true | .ok _ => false)
      s!"{auth} grants nothing else")
  -- application types
  let stdProgram := Noema.Stdlib.program
  bad := bad + (← report (Codegen.App.commandProblems stdProgram rt "std.app.Command" == []) "std.app.Command is the declared operations")
  bad := bad + (← report ((Codegen.App.commandProblems stdProgram rt "std.ui.Node").any (·.startsWith "host.command.arity:"))
    "a type that is not the declared operations is refused by name")
  bad := bad + (← report ((Codegen.App.commandProblems stdProgram rt "std.nothing").any (·.startsWith "host.command.type-missing:"))
    "a missing command type is refused by name")
  let tyShape (n : String) : List String :=
    match stdProgram.type? n with
    | none => ["missing"]
    | some td => td.ctors.map fun c => c.name ++ "(" ++ String.intercalate "," (c.fields.map (·.fmt)) ++ ")"
  bad := bad + (← report ((tyShape "std.app.Command").drop 8 == ["OpenUrl(str)", "PickFile(u64,str)", "WriteFile(u64,str,str)",
      "SurfaceAlloc(u32,u32,u32,u32)", "SurfacePatch(u32,u32,u32,u32,u32,array[u32])", "SurfaceFill(u32,u32,u32,u32,u32,u32)", "SurfaceFree(u32)"])
    "std.app.Command lists OpenUrl, PickFile, WriteFile and the surface commands with their types" (toString (tyShape "std.app.Command")))
  bad := bad + (← report ((tyShape "std.app.MouseButton") ++ (tyShape "std.app.ClickSource") ==
      ["Primary()", "Secondary()", "Middle()", "Back()", "Forward()", "Mouse()", "Pen()", "Touch()", "Keyboard()", "Assistive()"] &&
      (tyShape "std.app.Mods") == ["Mk(bool,bool,bool,bool)"])
    "std.app.Event's Click carries ClickInfo: MouseButton, ClickSource (with Assistive, WG-6968 Q13) and Mods (WG-6874 C15)"
    (toString (tyShape "std.app.MouseButton" ++ tyShape "std.app.ClickSource" ++ tyShape "std.app.Mods")))
  bad := bad + (← report ((tyShape "std.app.Event").drop 6 ==
      ["StoreDone(u64)", "FilePicked(u64,str)", "FilePickCancelled(u64)", "FileWritten(u64)", "HostRefused(u64,str)",
       "Started(u64)", "FieldCommitted(u32,str)", "NumberCommitted(u32,i64)", "Wheel(i32,i32,i32,i32,i32,i32,u8,u8)", "Key(str,bool,bool,u8)", "Fault(u8,u64,str,str)",
       "SurfacePointer(u32,i64,i64,u8,u8,u8,u32)", "Toggled(u32,bool)", "Choice(u32,u32)"])
    "std.app.Event lists the host's results with their types, then Started, the commits, Wheel, Key, Fault, SurfacePointer, Toggled and Choice" (toString (tyShape "std.app.Event")))
  bad := bad + (← report (((tyShape "std.ui.Node").drop 10).map (fun c => (c.splitOn "(").headD "") ==
      ["Icon", "IconButton", "GlyphIcon", "GlyphButton", "Hint", "Surface", "Panel", "FaceButton", "Dropdown", "Checkbox", "Spin", "Slider", "Image", "Tab", "Region", "Group", "Scoped", "NamedText", "TabStrip", "CellButton"])
    "std.ui.Node ends with Icon, IconButton, GlyphIcon, GlyphButton, Hint, Surface, the elements of WG-6898 and the addressed scopes and texts of WG-6968 (owner decisions A1 WG-6830, WG-6857, WG-6874, 2026-12-13; WG-6968 2026-12-14)" (toString (tyShape "std.ui.Node")))
  -- the demo application: committed emission equals a fresh one
  let snap ← demoSnapshot
  let names := ["Tstd_ui_Frame", "Tstd_ui_Style", "Tstd_ui_Node", "Tstd_ui_Menu", "Tstd_ui_MenuItem", "Tstd_ui_Label",
    "Tstd_ui_Text", "Tstd_ui_WidgetVisuals", "Tstd_ui_TextStyle", "Tstd_ui_Color", "Tstd_ui_Rect", "Tstd_ui_Font", "Tstd_ui_Align",
    "Tstd_ui_Mask", "Tstd_ui_Pressed", "Tstd_ui_Glyph", "Tstd_ui_IconPalette", "Tstd_ui_Pic", "Tstd_ui_Face", "Tstd_ui_ChoiceItem", "Tstd_ui_Controls", "Tstd_ui_Marks",
    "Tstd_ui_At", "Tstd_ui_Name", "Tstd_ui_TabItem"]
  for (dir, exports, cmdTy, pfx, what) in
      [(appEmittedDir, demoExports, "std.app.Command", "nm", "demo"), (viewEmittedDir, demoViewExports, "", "nmv", "view-only demo")] do
    match NoemaTests.AppEmit.emit snap exports cmdTy pfx with
    | .error rs => bad := bad + (← report false s!"{what} emits" (toString rs))
    | .ok e =>
      let files := e.files ++ [("crates.txt", e.report), ("interface.txt", e.iface)]
      if write then
        let _ ← NoemaTests.AppEmit.writeTree dir files
      let mut diff : List String := []
      for (rel, text) in files do
        let disk ← try IO.FS.readFile (dir / rel) catch _ => pure ""
        if disk != text then diff := diff ++ [rel]
      let onDisk ← try (← dir.readDir).toList.filterMapM (fun d => do pure (if (← d.path.isDir) then some d.fileName else none))
        catch _ => pure []
      let crates := (files.map fun (rel, _) => (rel.splitOn "/").headD "").eraseDups
      let extra := onDisk.filter fun d => !crates.contains d
      bad := bad + (← report (diff.isEmpty && extra.isEmpty) s!"committed {what} crate graph equals a fresh emission"
        s!"differ {diff}, extra {extra}")
      let libs := files.filter (·.1.endsWith "/src/lib.rs")
      let rootSrc := (libs.find? (·.1 == s!"{pfx}_app/src/lib.rs")).map (·.2) |>.getD ""
      let src := String.join (libs.map (·.2))
      bad := bad + (← report (libs.all (·.2.startsWith "#![forbid(unsafe_code)]") && (rootSrc.splitOn "pub fn nm_export_init").length == 2
          && (src.splitOn "pub fn nm_export_init").length == 2
          && (rootSrc.splitOn "pub fn nm_export_view").length == 2
          && (rootSrc.splitOn "pub fn nm_export_step").length == (if cmdTy.isEmpty then 1 else 2))
        s!"{what} forbids unsafe in every crate and its root exports exactly its functions")
      bad := bad + (← report (names.all fun n => (src.splitOn s!"pub struct {n} ").length == 2 || (src.splitOn s!"pub struct {n}\n").length == 2)
        s!"{what} declares the std.ui types the bridge reads")
      if !cmdTy.isEmpty then
        let enumBody := (src.splitOn "pub enum __nm_Tstd_app_Command {").getD 1 "" |>.splitOn "\n}" |>.headD ""
        let ctorLines := (lines enumBody).filter (fun l => l.startsWith "C")
        bad := bad + (← report (ctorLines.length == rt.ops.length) "demo has the declared operations as its commands"
          s!"{ctorLines.length} constructors, {rt.ops.length} operations")
        bad := bad + (← report ((src.splitOn "pub enum __nm_Tstd_app_Event {").length == 2) "demo declares std.app.Event")
        -- `std.ui.lazy` (WG-6874): the demo's lazy button is a call of the cache, and its types are comparable
        bad := bad + (← report ((src.splitOn "__nm_lazy3(").length >= 2 && (src.splitOn "impl NmSame for Tstd_ui_Node ").length == 2)
          "demo calls the std.ui.lazy cache (one site per function that holds the call) and its types implement NmSame")
  -- no application in the host
  let hostFiles := (← listFiles root "").filter fun f =>
    f.endsWith ".rs" && !f.startsWith "app/" && !f.startsWith "app-view/"
  let mut named := []
  for f in hostFiles do
    let t := (← IO.FS.readFile (root / f)).toLower
    if (t.splitOn "eidovra").length > 1 then named := named ++ [f]
  bad := bad + (← report named.isEmpty "no source of the host names an application" (toString named))
  -- the bridge reads emitted fields by the kernel's own naming rule (WG-6864): every `.f<digits>` or
  -- `.f_<digits>` access in it is `Codegen.Kernel.fieldName n`, so a change of the rule fails here
  let bridge ← IO.FS.readFile (root / "src/app/mod.rs")
  let accesses := (bridge.splitOn ".f").tail.map fun rest =>
    let tok := String.ofList (rest.toList.takeWhile fun c => c.isDigit || c == '_')
    "f" ++ tok
  let accesses := accesses.filter fun t => match t.toList with | _ :: c :: _ => c.isDigit || c == '_' | _ => false
  let drifted := accesses.filter fun t =>
    !(Codegen.Kernel.isFieldNameShape t && (Codegen.Kernel.fieldName ((String.ofList (t.toList.drop 2)).toNat?.getD 0) == t))
  bad := bad + (← report (!accesses.isEmpty && drifted.isEmpty)
    "the bridge's field accesses are the kernel's positional field names" (toString drifted.eraseDups))
  -- pins
  let src := sha (← sourceListing)
  let lock ← lockHash
  bad := bad + (← report (rt.sourceSha256 == src) "declared source hash equals the crate's files" s!"declared {rt.sourceSha256}, files {src}")
  bad := bad + (← report (rt.lockSha256 == lock) "declared lock hash equals Cargo.lock" s!"declared {rt.lockSha256}, file {lock}")
  bad := bad + (← totalityChecks)
  bad := bad + (← recUpdChecks)
  bad := bad + (← addressChecks)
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
