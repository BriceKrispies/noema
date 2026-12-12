import Noema.Core.Machine
import Noema.Lib.Stdlib
import Lean.Data.Json
/-!
# The official BLAKE3 test vectors against the evaluator (WG-6753)

`NoemaTests/fixtures/blake3/test_vectors.json` is the file of the BLAKE3 team's repository at tag 1.8.9 (see
`SOURCE.txt` beside it for the URL, commit, SHA-256 and git blob id). Every case (every input length) is run in all
three modes on the reference machine: `std.hash.blake3_xof`, `std.hash.blake3_keyed_xof` and
`std.hash.blake3_derive_key_xof` must give the whole extended output of the file (131 bytes), and the default
`std.hash.blake3`, `std.hash.blake3_keyed` and `std.hash.blake3_derive_key` must give its first 32 bytes.
The input of a case is the bytes `i mod 251`.
-/
namespace NoemaTests.Blake3Vectors

open Noema Noema.Stdlib Noema.Regex.Dsl Lean

def hexOf (b : B) : Option String :=
  match (runFast program 2000000000 (.start b.run)).1 with
  | .value (.arr xs) => some (String.join (xs.toList.map fun v => match v with
      | .lit (.u8 x) => let s := String.ofList (Nat.toDigits 16 x.toNat); if s.length < 2 then "0" ++ s else s
      | _ => "?"))
  | _ => none

def inputB (n : Nat) : B :=
  callT "std.array.tabulate" [.u8] [intB n, fnB .int .u8 fun j => ofIntB .u8 (modB j (intB 251))]

def run (log : IO.Ref (Array String)) (path : System.FilePath) (only : List Nat := []) (timed : Bool := false) : IO Nat := do
  let txt ← IO.FS.readFile path
  match Json.parse txt with
  | .error e => log.modify (·.push s!"FAIL blake3 vectors: {e}"); return 0
  | .ok j =>
    let key := (j.getObjValAs? String "key").toOption.getD ""
    let ctx := (j.getObjValAs? String "context_string").toOption.getD ""
    let cases := (j.getObjValAs? (Array Json) "cases").toOption.getD #[]
    let keyB := callT "std.str.bytes" [] [strB key]
    let mut n := 0
    for c in cases do
      let len := (c.getObjValAs? Nat "input_len").toOption.getD 0
      if !only.isEmpty && !only.contains len then continue
      let t0 ← IO.monoMsNow
      for (mode, xofB, defB) in [
          ("hash", callT "std.hash.blake3_xof" [] [inputB len, intB 131], callT "std.hash.blake3" [] [inputB len]),
          ("keyed_hash", callT "std.hash.blake3_keyed_xof" [] [keyB, inputB len, intB 131],
            callT "std.hash.blake3_keyed" [] [keyB, inputB len]),
          ("derive_key", callT "std.hash.blake3_derive_key_xof" [] [strB ctx, inputB len, intB 131],
            callT "std.hash.blake3_derive_key" [] [strB ctx, inputB len])] do
        let want := (c.getObjValAs? String mode).toOption.getD "?"
        n := n + 1
        if hexOf xofB != some want then
          log.modify (·.push s!"FAIL blake3 {mode} length {len}: extended output differs")
        if hexOf defB != some (want.take 64).toString then
          log.modify (·.push s!"FAIL blake3 {mode} length {len}: default output differs")
      if timed then IO.println s!"length {len}: {(← IO.monoMsNow) - t0} ms"
    return n

end NoemaTests.Blake3Vectors
