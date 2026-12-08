import RustStd.Eval
/-!
# An operating-system host for the effect models' agreement (WG-6519)

The agreement of `models/89_io.nm` runs each model against the real file system, as Rust does: a request of the
reference machine is answered here, through Lean's file API, and the machine resumes.  These are the native file
family's answers (`Noema.Authority.Host`): `host.file.read` (whole file), `host.file.meta`, `host.file.list` and
`host.stream.write`.  An error is reported as status 1 with the C library's code where Lean gives one (0 otherwise):
the cases compare a failure as a failure, not its code.  The production host is the runtime's
(`codegen/runtime/noema_fx_file.c`, checked against the system by `noema-filemeta-test`); the fixture here holds no
links, where Lean's view of a junction differs from it.
-/
namespace RustStd
open Noema

private def fileOut (st : Int) (os : Int) (data : ByteArray) : Value :=
  .con "host.FileOut" 0 [.lit (.int st), .lit (.int os), .lit (.bytes data)]

private def errCode : IO.Error → Int
  | .noFileOrDirectory _ c _ | .alreadyExists _ c _ | .permissionDenied _ c _ | .otherError c _
  | .inappropriateType _ c _ | .resourceBusy c _ | .invalidArgument _ c _ => c.toNat
  | _ => 0

private def u64le (n : Nat) : ByteArray := ⟨(List.range 8).toArray.map fun i => UInt8.ofNat ((n >>> (8 * i)) % 256)⟩

def hostAnswer (op : String) (arg : Value) : IO (Option Value) := do
  match op, arg with
  | "host.file.read", .con _ _ [.lit (.str p), .lit (.int 0), _, _, _] =>
    try pure (some (fileOut 0 0 (← IO.FS.readBinFile p)))
    catch e => pure (some (fileOut 1 (errCode e) .empty))
  | "host.file.meta", .con _ _ [.lit (.str p), .lit (.int follow)] =>
    try
      let m ← if follow == 1 then System.FilePath.metadata p else System.FilePath.symlinkMetadata p
      let k : UInt8 := match m.type with | .dir => 1 | .symlink => 2 | _ => 0
      pure (some (fileOut 0 0 (ByteArray.mk #[k] ++ u64le m.byteSize.toNat)))
    catch e => pure (some (fileOut 1 (errCode e) .empty))
  | "host.file.list", .lit (.str p) =>
    try
      let es ← System.FilePath.readDir p
      let names := (es.map (·.fileName)).qsort (· < ·)
      pure (some (fileOut 0 0 (String.join (names.toList.map (· ++ "\n"))).toUTF8))
    catch e => pure (some (fileOut 1 (errCode e) .empty))
  | "host.stream.write", .con _ _ [.lit (.int s), .lit (.bytes b), .lit (.int f), .lit (.int n)] =>
    let h ← if s == 1 then IO.getStdout else IO.getStderr
    h.write (b.extract f.toNat (f.toNat + n.toNat)); h.flush
    pure (some (.lit (.bool true)))
  | _, _ => pure none

/-- `runText`, answering the machine's host requests from the operating system. -/
partial def runTextIO (P : Program) (fuel : Nat) (e : Expr) : IO (String × Nat) := do
  let rec go (c : Config) (left acc : Nat) : IO (String × Nat) := do
    match runFast P left c with
    | (.request op v k, n) =>
      match ← hostAnswer op v with
      | some r => go (Noema.resume k r) (left - n) (acc + n)
      | none => pure (s!"EFFECT {op}", acc + n)
    | (.value v, n) => pure (fmtValue 5000000 v, acc + n)
    | (.failed _, n) => pure ("PANIC", acc + n)
    | (.exhausted _, n) => pure ("FUEL", acc + n)
    | (.stuck why, n) => pure (s!"STUCK {why}", acc + n)
  go (Config.start e) fuel 0

end RustStd
