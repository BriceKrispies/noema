import NoemaShell.Telemetry
import NoemaShell.Computation
import NoemaShell.BuildUnits
import Noema
import NoemaShell.ExecMethods
import NoemaShell.ToolRun
import NoemaShell.Rpc
import NoemaTests.TreeChecks
/-!
# Tool objects end to end (`lake exe noematooltest` = `noema-tool-test`)

Plays `examples/rpc/tool-clang.jsonl` through the JSON-RPC step function with the shell
methods `tool.run` and `exec.native`, as `noema --permit '[{"kind":"host.tool.run","scope":"any"}]' rpc`
would, and checks every answer:

* the `tool` object (clang, pinned by sha256) and a program performing `host.tool.run` are committed;
* (a) without a grant the run is denied (API method and program path);
* (b) with a grant but a binary whose hash differs from the object's: structured refusal
  `binaryMismatch`;
* argument injection and path escape are refused before anything runs;
* (c) with the grant: clang runs in the OS sandbox, the object file comes back hashed and
  content-addressed, and the hash is the same through the program path;
* with no operator permit a grant alone does nothing.

Also round-trips a tool object through the canonical and JSON codecs.  Prints every answer
(the demo) and one PASS/FAIL line per check; exits non-zero on any failure.
-/
open Noema Noema.Json Noema.Api NoemaShell

namespace ToolTest

def cut (s : String) (n : Nat) : String := String.ofList (s.toList.take n)

def hasSub (s sub : String) : Bool := (s.splitOn sub).length > 1

def tally (b : Bool) : Nat := if b then 0 else 1

def report (ok : Bool) (name : String) (detail : String := "") : IO Bool := do
  IO.println s!"{if ok then "PASS" else "FAIL"}  {name}{if ok || detail.isEmpty then "" else "  -- " ++ detail}"
  pure ok

def at? (j : J) : List String → Option J
  | [] => some j
  | k :: ks => (j.get? k).bind fun x => at? x ks

def str? (j : J) (path : List String) : Option String :=
  match at? j path with | some (.str s) => some s | _ => none

def hexOfFile (p : String) : IO (Option (String × List UInt8)) := do
  let fp : System.FilePath := p
  if !(← fp.pathExists) then return none
  let b ← IO.FS.readBinFile fp
  pure (some (ToolRun.sha256Hex b, b.data.toList.take 2))

def toolObj : ToolDecl :=
  { name := "t", sha256 := String.ofList (List.replicate 64 'a'), paths := ["x"],
    args := [[.lit "-c"], [.lit "-D", .str .digits 4], [.inPath], [.outPath]],
    inputs := ["in"], outputs := ["out"], env := [("A", "b")], readRoots := ["r"],
    staged := [("f.dll", String.ofList (List.replicate 64 'b'))],
    limits := ⟨1, 2, 3, 4⟩ }

private def checkComputation : IO Bool := do
  -- A same-length replacement between consumers cannot inherit the
  -- previous decode. A second invocation must see the replacement.
  let file ← IO.mkRef "first"
  let decode : String → Except String String := fun s => .ok s.toUpper
  try
    let _ ← NoemaShell.Computation.handoff "test.document" file.get decode (fun _ => file.set "other")
    return false
  catch e =>
    unless e.toString.contains "input changed between consumers" do return false
  let result ← NoemaShell.Computation.handoff "test.document" file.get decode (fun _ => pure ()) true
  unless result == "OTHER" do return false
  let calls ← IO.mkRef 0
  let input ← NoemaShell.Computation.source 3
  let scale ← NoemaShell.Computation.source 5
  let twice ← input.node.derive "test.twice" fun n => n + n
  let pair ← twice.zipWith scale.node "test.product" (· * ·)
  let (v, a) ← pair.sample
  let (again, b) ← pair.sample
  unless a == 30 && b == 30 && v == again do return false
  scale.replace 7
  let (changed, c) ← pair.sample
  unless c == 42 && changed != v do return false
  input.replace 4
  unless (← pair.get) == 56 do return false
  let retry ← input.node.observe fun n => do
    calls.modify (· + 1)
    if (← calls.get) == 1 then throw (IO.userError "retry")
    return n
  try
    let _ ← retry.get
    return false
  catch _ => pure ()
  unless (← retry.get) == 4 && (← calls.get) == 2 do return false
  for (n, k) in [(4, 7), (0, 7), (0, 0), (4, 7)] do
    input.replace n
    scale.replace k
    unless (← pair.validate "test.graph" (· == ·)) == 2*n*k do return false
  -- IO observations must refresh without an opt-in comparison, even when
  -- the revision of their explicit source has not changed.
  let hidden ← IO.mkRef 1
  let live ← input.node.observe fun n => do return n + (← hidden.get)
  let child ← live.derive "test.child" fun n => n * 2
  unless (← child.get) == 10 do return false
  hidden.set 2
  unless (← child.get) == 12 do return false
  try
    let _ ← twice.validate "test.hidden" (· == ·) (some (pure 999))
    return false
  catch _ => pure ()
  unless (← twice.get) == 8 do return false
  try
    let _ ← child.validate "test.child" (· == ·) (some (throw (IO.userError "bad reference")))
    return false
  catch _ => pure ()
  hidden.set 3
  return (← child.validate "test.child" (· == ·)) == 14

def main : IO UInt32 := do
  let repo ← IO.currentDir
  let mut bad := 0
  bad := bad + tally (← report (← checkComputation) "computation reuse, dependency refresh and failure isolation")
  -- Even identical fingerprints cannot let one unit borrow another's rejection.
  let (units, programs) := NoemaShell.BuildUnits.plan #[
    ⟨"first", "", "same", #["source"]⟩, ⟨"second", "", "same", #["source"]⟩]
  let independent := match (NoemaShell.BuildUnits.planJson units programs).get? "programs" with
    | some (.arr [a,b]) => match a.get? "aliasOf", b.get? "aliasOf" with
      | some .null, some .null => true
      | _, _ => false
    | _ => false
  bad := bad + tally (← report (programs.map (·.unit) == #[0, 1] && independent)
    "matching fingerprints preserve separate compiler checks")
  -- codec round trips
  let o : SemObject := .tool toolObj
  bad := bad + tally (← report (Canon.decodeObject (Canon.encObject o) == some o) "tool object: canonical round trip")
  bad := bad + tally (← report (match decObject (encObject o) with | .ok o' => o' == o | .error _ => false)
    "tool object: JSON round trip")
  bad := bad + tally (← report (match Tool.ToolDecl.wf toolObj with | .ok () => true | .error _ => false) "tool object: well-formed")
  bad := bad + tally (← report (match Tool.ToolDecl.wf { toolObj with sha256 := "xyz" } with | .error _ => true | .ok () => false)
    "tool object: bad sha256 rejected by wf")
  -- the demo
  let text ← IO.FS.readFile (repo / "examples" / "rpc" / "tool-clang.jsonl")
  let lines := (text.splitOn "\n").filter (· ≠ "")
  let permit : Authority.Policy := [⟨.toolRun, .any⟩]
  let sm (permitted : Authority.Policy) :=
    [("tool.run", "", fun (sv : Server) (j : J) => Exec.toolRun repo sv permitted j),
     ("exec.native", "", fun (sv : Server) (j : J) => Exec.execNative repo sv permitted j)]
  let hooks : Rpc.Hooks := { shell := sm permit }
  let mut st : Server := { Server.init with api := { Server.init.api with permitted := permit } }
  let mut answers : List (Nat × J) := []
  -- line 1 commits the objects; every later line only reads that state, and each costs a sandboxed tool
  -- or a native program, so they run side by side (WG-6324) and are reported in order
  let mut resps : Array (String × String) := #[]
  if let some l0 := lines.head? then
    let (st', resp) ← Rpc.step hooks st l0
    st := st'
    resps := resps.push (l0, resp)
  let checkReplay : Bool := Id.run do
    let some (.ok (warm, _)) := incrCall st "incr.check" (.obj []) | return false
    let request := J.obj [("validate", .bool true)]
    let some (.ok (_, j)) := incrCall warm "incr.check" request | return false
    let some (.bool true) := j.get? "matchedFresh" | return false
    let some (.arr []) := j.get? "recomputed" | return false
    let some (.error _) := incrCall warm "incr.check" (.obj [("validate", .str "true")]) | return false
    return true
  bad := bad + tally (← report checkReplay "incr.check validated cache hit and invalid parameter")
  let stAfter := st
  let tasks ← lines.tail.mapM fun l => do
    let t ← IO.asTask (do let (_, resp) ← Rpc.step hooks stAfter l; pure resp) .dedicated
    pure (l, t)
  for (l, t) in tasks do
    resps := resps.push (l, ← IO.ofExcept (← IO.wait t))
  for (l, resp) in resps do
    IO.println s!">> {cut l 150}{if l.length > 150 then " ..." else ""}"
    IO.println s!"<< {cut resp 1400}{if resp.length > 1400 then " ..." else ""}\n"
    if let .ok j := parse resp then
      if let some (.num i) := j.get? "id" then answers := answers ++ [(i.toNat, j)]
  let ans (i : Nat) : J := ((answers.find? (·.1 == i)).map (·.2)).getD .null
  let res (i : Nat) : J := ((ans i).get? "result").getD .null
  bad := bad + tally (← report (((ans 1).get? "result").isSome) "1 commit: tool objects and the program are accepted"
    (cut (ans 1).render 300))
  bad := bad + tally (← report (str? (res 2) ["outcome"] == some "denied") "2 (a) tool.run without grant: denied")
  bad := bad + tally (← report (str? (res 3) ["outcome", "outcome"] == some "denied") "3 (a) program host.tool.run without grant: denied")
  bad := bad + tally (← report (str? (res 4) ["outcome"] == some "denied") "4 grant for another tool: denied")
  bad := bad + tally (← report (str? (res 5) ["outcome"] == some "refused" && str? (res 5) ["code"] == some "binaryMismatch")
    "5 (b) wrong binary hash: refused binaryMismatch")
  bad := bad + tally (← report (str? (res 6) ["code"] == some "badValue") "6 flag injection through a digits hole: refused")
  bad := bad + tally (← report (str? (res 7) ["code"] == some "badValue") "7 path escape in an input hole: refused")
  let r8 := res 8
  bad := bad + tally (← report (str? r8 ["outcome"] == some "ran" && (at? r8 ["exitCode"]).any (fun j => match j with | .num 0 => true | _ => false))
    "8 (c) granted run: ran, exit code 0" (cut r8.render 600))
  let out8 : Option J := match r8.get? "outputs" with | some (.arr (o :: _)) => some o | _ => none
  let h8 := (out8.bind fun o => str? o ["sha256"]).getD ""
  let blob8 := (out8.bind fun o => str? o ["blob"]).getD ""
  match ← hexOfFile blob8 with
  | some (h, first2) =>
    bad := bad + tally (← report (h == h8 && h8.length == 64) "8 output blob is content-addressed (file hashes to the reported sha256)" s!"{h} vs {h8}")
    let txt ← IO.FS.readFile blob8
    bad := bad + tally (← report (hasSub txt "add") "8 output is assembly defining `add`" (cut txt 200))
    let _ := first2
  | none => bad := bad + tally (← report false "8 output blob exists" blob8)
  bad := bad + tally (← report (str? (res 9) ["outcome", "outcome"] == some "denied") "9 program without grant: denied")
  let r10 := res 10
  let tr10 : Option J := match r10.get? "toolRuns" with | some (.arr (o :: _)) => some o | _ => none
  let h10 := (tr10.bind fun t => match t.get? "outputs" with
    | some (.arr (o :: _)) => str? o ["sha256"] | _ => none).getD ""
  bad := bad + tally (← report ((r10.get? "brokered").isSome && str? (tr10.getD .null) ["outcome"] == some "ran")
    "10 (c) program with grant: brokered tool run, ran" (cut r10.render 600))
  bad := bad + tally (← report (h10.length == 64) "10 the program path returns the output hashed (sha256)" h10)
  -- pipeline: assemble step 8's output, referenced by its content hash
  let asLine := Json.J.obj [("jsonrpc", .str "2.0"), ("id", .num 20), ("method", .str "tool.run"),
    ("params", .obj [("tool", .str "tool.as"), ("values", .arr [.str "in/hello.s", .str "out/hello.o"]),
      ("inputs", .obj [("in/hello.s", .obj [("blob", .str h8)]),
                       ("in/also.s", .obj [("blob", .str h8)])]),
      ("grants", .arr [.obj [("kind", .str "host.tool.run"), ("scope", .obj [("path", .str "tool.as")])]])])]
  let (st2, asResp) ← Rpc.step hooks st asLine.render
  IO.println s!">> (assemble step 8's output by blob reference)
<< {cut asResp 1200}
"
  let rAs : J := match parse asResp with | .ok j => (j.get? "result").getD .null | .error _ => .null
  let asOut : Option J := match rAs.get? "outputs" with | some (.arr (o :: _)) => some o | _ => none
  let asBlob := (asOut.bind fun o => str? o ["blob"]).getD ""
  bad := bad + tally (← report (str? rAs ["outcome"] == some "ran" && (at? rAs ["exitCode"]).any (fun j => match j with | .num 0 => true | _ => false))
    "8b pipeline: as consumes cc1's output by content hash, exit 0" (cut rAs.render 500))
  match ← hexOfFile asBlob with
  | some (_, first2) => bad := bad + tally (← report (first2 == [0x64, 0x86]) "8b assembled output is an x86-64 COFF object (machine 0x8664)")
  | none => bad := bad + tally (← report false "8b object file exists" asBlob)
  -- clang as data: pinned, hash-checked, launched in the sandbox
  let r11 := res 11
  IO.println s!"INFO  11 clang under the AppContainer: exitCode={(at? r11 ["exitCode"]).map (·.render) |>.getD "?"} stderr={cut ((str? r11 ["stderr"]).getD "") 200}"
  bad := bad + tally (← report (str? r11 ["outcome"] == some "ran" && str? r11 ["binary", "sha256"] == some "f3425b2bff01bc401c84af6e5e180629182fafc2eb35cf971a3e50c9cf13f263")
    "11 clang: hash-verified and launched (see docs/SECURITY.md for why it exits 1 here)")
  let _ := st2
  -- no operator permit: the caller's grant alone is not enough
  let stNo : Server := Server.init
  let (stNo, _) ← Rpc.step { shell := sm [] } stNo (lines.getD 0 "")
  let (_, resp) ← Rpc.step { shell := sm [] } stNo (lines.getD 7 "")
  let r : J := match parse resp with | .ok j => (j.get? "result").getD .null | .error _ => .null
  bad := bad + tally (← report (str? r ["outcome"] == some "denied") "12 grant without operator permit: denied" resp)
  bad := bad + (← TreeChecks.run)   -- toolchain trees (WG-6575)
  IO.println (if bad == 0 then "\nall tool checks passed" else s!"\n{bad} check(s) failed")
  pure (if bad == 0 then 0 else 1)

end ToolTest

def main (args : List String) : IO UInt32 := NoemaShell.Telemetry.withSwitch args fun _ => ToolTest.main
