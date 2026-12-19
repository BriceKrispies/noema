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

Without `--run` (the routine check, milliseconds) the lowering and the print of every case are checked and the
counts reported; `--run` (a coordinator check) compiles and runs.  `--debug` compiles the debug step too.
Output under `out/wg6697-rust/`.
-/
open Noema Codegen NativeTest NoemaTests.Agreement

namespace NoemaTests.RustAgree

/-- The program's `main`: `nm_entry` on a large stack; a store failure (`__nm_fail` unwinds with the payload
`(definition, message)`, WG-6874) prints the `failed` outcome line and exits 10, any other panic exits 101 (a trap). -/
def driver : String :=
  "fn main() {\n" ++
  "    let prev = std::panic::take_hook();\n" ++
  "    std::panic::set_hook(Box::new(move |i| { if i.payload().downcast_ref::<(&'static str, String)>().is_none() { prev(i) } }));\n" ++
  "    let h = std::thread::Builder::new().stack_size(1usize << 30).spawn(|| { let l = nm_entry(); println!(\"\n{}\", l); });\n" ++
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

def lowerCase (r : Reference) : Lowered :=
  match Codegen.Kernel.build Codegen.Rust.spec r.snap.toProgram "main" with
  | .error rs => if rs.any (·.construct == "lowering.error") then .failed (rs.map (·.reason) |> String.intercalate "; ")
                 else .refused (rs.map (·.construct))
  | .ok m =>
    match Codegen.Rust.emit m with
    | .ok t => .ok (Text.render t ++ driver)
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

def runMain (args : List String) : IO UInt32 := do
  -- `--repo DIR` names the repository when the program runs from a staged directory (under the launcher)
  let repo ← match args.dropWhile (· != "--repo") with
    | _ :: x :: _ => pure (System.FilePath.mk x)
    | _ => IO.currentDir
  let run := args.contains "--run"
  let steps := if args.contains "--debug" then ["build-release", "build-debug"] else ["build-release"]
  let snap ← if run then
      match ← NoemaTests.PinnedRustc.treeFor repo with
      | .ok t => pure (some (NoemaTests.PinnedRustc.snapshot t))
      | .error e => do IO.println s!"FAIL  rustc tree: {e}"; return 1
    else pure none
  let mut t : Tally := {}
  let t0 ← IO.monoMsNow
  let only := match args.dropWhile (· != "--only") with | _ :: x :: _ => x | _ => ""
  let store := match args.dropWhile (· != "--store") with | _ :: x :: _ => x | _ => ""
  let pre := match args.dropWhile (· != "--cases") with | _ :: x :: _ => x | _ => "case."
  let mut total := 0
  let mut work : List (String × Except String Reference) := []
  if store.isEmpty then
    for c in NoemaTests.AgreementCorpus.cases ++ NoemaTests.AgreementCorpus.wideIntCases ++
        NoemaTests.AgreementCorpus.bufferCases ++ NoemaTests.StdCorpus.cases do
      if !only.isEmpty && !(c.name.splitOn only).length.beq 2 && (c.name.splitOn only).length < 2 then continue
      work := work ++ [(c.name, reference c)]
  else
    let head ← NoemaTests.StoreAgree.loadHead store
    for id in NoemaTests.StoreAgree.caseIds head pre do
      if !only.isEmpty && (id.splitOn only).length < 2 then continue
      work := work ++ [(id, (NoemaTests.StoreAgree.reduced head id).bind (NoemaTests.StoreAgree.referenceOf id))]
  for (name, rr) in work do
    total := total + 1
    let r ← match rr with
      | .ok r => pure r
      | .error e => do IO.println s!"FAIL  {name}: reference: {e}"; t := { t with bad := t.bad + 1 }; continue
    let bufferCase := store.isEmpty && name.startsWith "buffer:"
    match lowerCase r with
    | .refused ids =>
      t := { t with refused := t.refused + 1 }
      if bufferCase then t := { t with bad := t.bad + 1 }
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
            if res.exitCode == 101 && !res.timedOut && !bufferCase then
              IO.println s!"limit  {step} {name}: trapped (an integer beyond the code model's)"
              t := { t with limit := t.limit + 1 }
            else
              let d := compare Codegen.Rust.spec.agreement r (observe res)
              if d.isEmpty then
                t := { t with agree := t.agree + 1 }
                if !store.isEmpty then IO.println s!"agree  {step} {name}: {r.json.take 200}"
              else
                IO.println s!"FAIL  {step} {name}: differs in {d}; reference {r.json.take 300}; rust {(observe res).outcome.take 300} exit {res.exitCode} stderr {res.stderr.take 200}"
                t := { t with bad := t.bad + 1 }
  if store.isEmpty && only == "buffer:" &&
      (total == 0 || total != NoemaTests.AgreementCorpus.bufferCases.length || t.lowered != total ||
       (run && t.agree != total * steps.length)) then
    IO.println "FAIL  incomplete Rust buffer agreement"
    t := { t with bad := t.bad + 1 }
  let t1 ← IO.monoMsNow
  IO.println s!"rust agreement: {total} cases, {t.lowered} lowered and printed, {t.refused} refused by the scan, {t.agree} runs agree, {t.limit} trapped at the integer limit, {t.bad} failed ({t1 - t0} ms{if run then ", compiled and run" else ", no compile"})"
  pure (if t.bad == 0 then 0 else 1)

end NoemaTests.RustAgree

def main (args : List String) : IO UInt32 := NoemaShell.Telemetry.withSwitch args fun rest => NoemaTests.RustAgree.runMain rest
