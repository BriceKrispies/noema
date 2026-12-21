import NoemaShell.Telemetry
import NoemaShell.Sandbox
import NoemaTests.Agreement
import NoemaTests.AgreementCorpus
import NoemaTests.StdCorpus
import NoemaTests.StoreAgree
import NoemaTests.PinnedRustc
import Codegen.Kernel
import Codegen.Rust
/-!
# Agreement of the Rust target with the reference machine (`noema-rust-agree`, WG-6697)

For every case of `NoemaTests.AgreementCorpus.cases` and of the standard library corpus
`NoemaTests.StdCorpus.cases` (WG-6706, names `std: ..`) the definitions of its store are lowered by `Codegen.Kernel`
(`main : unit -> τ` as the root) to a code-model module and scanned under the Rust table:

* a case whose scan refuses (a host effect, a byte buffer, a hole, a missing callee, a primitive the table does
  not list) is reported with the construct ids;
* any other case lowers, prints through `Codegen.Rust.emit` and, under `--run`, is compiled by the pinned rustc
  in the sandbox and run in the sandbox under the hook's limits; its outcome line, exit code and console are
  compared with the reference's (`NoemaTests.Agreement.compare`).

`--outline N` lowers with every function of more than `N` statements cut into its arms (`Codegen.Outline`), so the
run checks the outlining on every case.

Without `--run` (the routine check, milliseconds) the lowering and the print of every case are checked and the
counts reported; `--run` (a coordinator check) compiles and runs.  `--debug` compiles the debug step too.
Output under `out/wg6697-rust/`.
-/
open Noema Codegen NativeTest NoemaTests.Agreement

namespace NoemaTests.RustAgree

/-- The program's `main`: `nm_entry` on a thread with a stack of `2^stackLog2` bytes (large by default); a store
failure (`__nm_fail` unwinds with the payload `(definition, message)`, WG-6874) prints the `failed` outcome line and
exits 10, any other panic exits 101 (a trap). -/
def driver (stackLog2 : Nat := 30) : String :=
  "fn main() {\n" ++
  "    let prev = std::panic::take_hook();\n" ++
  "    std::panic::set_hook(Box::new(move |i| { if i.payload().downcast_ref::<(&'static str, String)>().is_none() { prev(i) } }));\n" ++
  s!"    let h = std::thread::Builder::new().stack_size(1usize << {stackLog2}).spawn(|| \{ let l = nm_entry(); println!(\"\n\{}\", l); });\n" ++
  "    match h { Ok(h) => match h.join() { Ok(()) => {}, Err(p) => match p.downcast_ref::<(&'static str, String)>() {\n" ++
  "        Some((_, m)) => { use std::io::Write; let mut o = std::io::stdout(); let _ = o.write_all(__nm_fault_line(m).as_bytes()); let _ = o.flush(); std::process::exit(10) }\n" ++
  "        None => std::process::exit(101) } }, Err(_) => std::process::exit(101) }\n" ++
  "}\n"

def dirName (s : String) : String := String.ofList (s.toList.map fun ch => if ch.isAlphanum then ch else '-')

/-- What the lowering did with a case. -/
inductive Lowered where
  | refused (ids : List String)
  | failed (why : String)
  | ok (src : String)

def lowerCase (r : Reference) (root : String) (outline : Codegen.Outline.Cfg := {}) : Lowered :=
  match Codegen.Kernel.build Codegen.Rust.spec r.snap.toProgram root outline with
  | .error rs => if rs.any (·.construct == "lowering.error") then .failed (rs.map (·.reason) |> String.intercalate "; ")
                 else .refused (rs.map (·.construct))
  | .ok m =>
    match Codegen.Rust.emit m with
    -- a local tail loop (`AgreementCorpus.localLoopCases`) runs on a 2 MiB stack: one frame per iteration overflows it
    | .ok t => .ok (Text.render t ++ driver (if r.name.startsWith "loop:" then 21 else 30))
    | .refused rs => .refused (rs.map (·.construct))

def observe (res : NoemaShell.Sandbox.SandboxResult) : Codegen.Target.Observation :=
  { outcome := res.stdout.trimAscii.toString, console := "", exit := res.exitCode.toNat }

def runExe (dir : System.FilePath) : IO NoemaShell.Sandbox.SandboxResult := do
  let h := Codegen.Rust.spec.agreement
  let dirReal ← IO.FS.realPath dir
  let cfg : NoemaShell.Sandbox.SandboxConfig :=
    { memoryLimitBytes := h.memoryBytes, cpuLimitMs := h.wallMs, wallTimeoutMs := h.wallMs,
      grants := [{ path := dirReal.toString, write := true }] }
  NoemaShell.Sandbox.launch (dirReal / "program.exe").toString [] "" cfg

structure Tally where
  agree : Nat := 0
  limit : Nat := 0
  refused : Nat := 0
  bad : Nat := 0
  lowered : Nat := 0

/-- Parse each flag once. Repeated `--expect ID` arguments pin the complete set
of store cases for a compiled check. A store scan is strict by default.
`--diagnostic` permits refusals and traps for exploratory mixed workloads. -/
def agreementArgs (args : List String) : Except String (List (String × String)) := do
  let mut opts : List (String × String) := []
  let mut rest := args
  for _ in [:args.length] do
    let flag :: tail := rest | break
    rest := tail
    if flag != "--expect" && opts.any (fun kv => kv.1 == flag) then
      throw s!"duplicate option {flag}"
    if ["--run", "--debug", "--diagnostic", "--strict"].contains flag then
      opts := (flag, "") :: opts
    else if ["--repo", "--store", "--cases", "--only", "--expect", "--outline"].contains flag then
      let v :: more := rest | throw s!"missing value for {flag}"
      if v.isEmpty || v.startsWith "--" then throw s!"missing value for {flag}"
      if flag == "--expect" && opts.contains (flag, v) then throw s!"duplicate case {v}"
      opts := (flag, v) :: opts
      rest := more
    else throw s!"unknown option {flag}"
  let has := fun k => (opts.lookup k).isSome
  if (has "--cases" || has "--expect") && !has "--store" then throw "store selection requires --store"
  if (has "--expect" || has "--debug" || has "--strict") && !has "--run" then
    throw "compiled check requires --run"
  if has "--diagnostic" && (has "--strict" || has "--expect") then
    throw "diagnostic mode cannot certify an expected selection"
  return opts

def runMain (args : List String) : IO UInt32 := do
  let opts ← match agreementArgs args with
    | .ok o => pure o
    | .error e => IO.eprintln s!"FAIL  {e}"; return 2
  let repo ← match opts.lookup "--repo" with
    | some x => pure (System.FilePath.mk x)
    | none => IO.currentDir
  let run := args.contains "--run"
  let steps := if args.contains "--debug" then ["build-release", "build-debug"] else ["build-release"]
  let t0 ← IO.monoMsNow
  let mut t : Tally := {}
  let only := (opts.lookup "--only").getD ""
  let store := (opts.lookup "--store").getD ""
  let pre := (opts.lookup "--cases").getD "case."
  let strict := args.contains "--strict" || (!store.isEmpty && !args.contains "--diagnostic")
  -- `--outline N`: every function of more than N statements is cut down to arms of one statement or more, so the run
  -- checks the outlining (`Codegen.Outline`) on every case, not only on the large functions
  let outline : Codegen.Outline.Cfg := match (opts.lookup "--outline").bind String.toNat? with
    | some n => { maxNodes := n, minNodes := 2, smallNodes := 1 }
    | none => {}
  let expected := opts.filterMap fun (k, v) => if k == "--expect" then some v else none
  let mut total := 0
  let mut work : List (String × Except String Reference) := []
  if store.isEmpty then
    for c in NoemaTests.AgreementCorpus.cases ++ NoemaTests.AgreementCorpus.wideIntCases ++
        NoemaTests.AgreementCorpus.bufferCases ++ NoemaTests.AgreementCorpus.localLoopCases ++ NoemaTests.StdCorpus.cases do
      if !only.isEmpty && (c.name.splitOn only).length < 2 then continue
      work := work ++ [(c.name, reference c)]
  else
    unless ← System.FilePath.pathExists store do
      IO.eprintln "FAIL  missing store"
      return 2
    let head ← NoemaTests.StoreAgree.loadHead store
    for id in NoemaTests.StoreAgree.caseIds head pre do
      if !only.isEmpty && (id.splitOn only).length < 2 then continue
      work := work ++ [(id, (NoemaTests.StoreAgree.reduced head id).bind (NoemaTests.StoreAgree.referenceOf id))]
  if work.isEmpty then
    IO.eprintln "FAIL  no agreement cases selected"
    return 1
  if !expected.isEmpty && (work.length != expected.length || work.any (fun item => !expected.contains item.1)) then
    IO.eprintln "FAIL  selection differs from expected store cases"
    return 1
  let snap ← if run then
      match ← NoemaTests.PinnedRustc.treeFor repo with
      | .ok tree => pure (some (NoemaTests.PinnedRustc.snapshot tree))
      | .error e => IO.println s!"FAIL  rustc tree: {e}"; return 1
    else pure none
  for (name, rr) in work do
    total := total + 1
    let r ← match rr with
      | .ok r => pure r
      | .error e => do IO.println s!"FAIL  {name}: reference: {e}"; t := { t with bad := t.bad + 1 }; continue
    let bufferCase := store.isEmpty && name.startsWith "buffer:"
    match lowerCase r (if store.isEmpty then "main" else name) outline with
    | .refused ids =>
      t := { t with refused := t.refused + 1 }
      if strict || bufferCase then t := { t with bad := t.bad + 1 }
      IO.println s!"refused  {name}: {ids}"
    | .failed why => t := { t with bad := t.bad + 1 }; IO.println s!"FAIL  {name}: lowering: {why}"
    | .ok src =>
      t := { t with lowered := t.lowered + 1 }
      if let some sn := snap then
        for step in steps do
          let dir := repo / "out" / (if store.isEmpty then "wg6697-rust" else "wg6703-agree") / step / dirName name
          IO.FS.createDirAll dir
          IO.FS.writeFile (dir / "program.rs") src
          match ← NoemaTests.PinnedRustc.compile repo sn step src with
          | .error e => IO.println s!"FAIL  {step} {name}: rustc: {e.take 600}"; t := { t with bad := t.bad + 1 }
          | .ok exe =>
            IO.FS.writeBinFile (dir / "program.exe") exe
            let res ← runExe dir
            if res.timedOut || res.cpuLimitHit || res.memoryLimitHit then
              IO.println s!"FAIL  {step} {name}: sandbox limit"
              t := { t with bad := t.bad + 1 }
            else if res.exitCode == 101 && !bufferCase && !strict then
              IO.println s!"limit  {step} {name}: trapped"
              t := { t with limit := t.limit + 1 }
            else
              let d := compare Codegen.Rust.spec.agreement r (observe res)
              if d.isEmpty && res.exitCode != 101 then
                t := { t with agree := t.agree + 1 }
                if !store.isEmpty then IO.println s!"agree  {step} {name}: {r.json.take 200}"
              else
                IO.println s!"FAIL  {step} {name}: differs in {d}; reference {r.json.take 300}; rust {(observe res).outcome.take 300} exit {res.exitCode} stderr {res.stderr.take 200}"
                t := { t with bad := t.bad + 1 }
  if strict && (t.lowered != total || t.refused != 0 || t.limit != 0 ||
      (run && t.agree != total * steps.length)) then
    IO.println "FAIL  incomplete Rust agreement"
    t := { t with bad := t.bad + 1 }
  if store.isEmpty && only == "buffer:" &&
      (total == 0 || total != NoemaTests.AgreementCorpus.bufferCases.length || t.lowered != total ||
       (run && t.agree != total * steps.length)) then
    IO.println "FAIL  incomplete Rust buffer agreement"
    t := { t with bad := t.bad + 1 }
  let t1 ← IO.monoMsNow
  IO.println s!"rust agreement: {total} cases, {t.lowered} lowered and printed, {t.refused} refused by the scan, {t.agree} runs agree, {t.limit} trapped, {t.bad} failed ({t1 - t0} ms{if run then ", compiled and run" else ", no compile"})"
  pure (if t.bad == 0 then 0 else 1)

end NoemaTests.RustAgree

def main (args : List String) : IO UInt32 := NoemaShell.Telemetry.withSwitch args fun rest => NoemaTests.RustAgree.runMain rest
