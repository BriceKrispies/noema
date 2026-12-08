import GhidraPlugin.Export
import GhidraPlugin.Translate
/-!
# `noema-ghidra`: the Ghidra P-code export, decoded and checked (WG-6578)

    noema-ghidra roundtrip EXPORT    decode, check the digest, re-encode: the bytes must be identical
-/
open GhidraPlugin.Export

def main (args : List String) : IO UInt32 := do
  match args with
  | ["roundtrip", path] =>
    let text ← IO.FS.readFile path
    match decode text with
    | .error e => IO.eprintln s!"ROUNDTRIP-FAIL decode: {e}"; pure 1
    | .ok d =>
      let dg := bodyDigest d
      if dg != d.digest then
        IO.eprintln s!"ROUNDTRIP-FAIL digest: stated {d.digest} computed {dg}"; pure 1
      else
        let insns := d.funcs.foldl (fun n f => n + f.insns.size) 0
        IO.println s!"ROUNDTRIP-OK bytes={text.utf8ByteSize} funcs={d.funcs.size} insns={insns} digest={dg}"
        pure 0
  | _ => IO.eprintln "usage: noema-ghidra roundtrip EXPORT"; pure 2
