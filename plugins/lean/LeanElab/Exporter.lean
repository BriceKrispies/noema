import LeanElab.CheckedWorker
import LeanElab.NegativeWorker

/-!
# `noema-lean-index`: the Lean compiler side of the Lean plugin (WG-7048)

The shell `noema` links no toolchain runtime, so everything that imports compiled Lean modules (the declaration index,
the checked sources, the audit fixture) runs here, in a separate executable that the Lean plugin launches with the
toolchain environment it needs (`LeanElab.exporterOutput`).
-/
def main (args : List String) : IO UInt32 :=
  match args with
  | ["--check-lean-source", mod, file] => LeanElab.Checked.worker mod file
  | ["--check-audit-fixture", file] => LeanElab.Negative.worker file
  | ["--audit-reconstructed-fixture"] => LeanElab.Negative.audit
  | ["--export-lean-module", mod] => LeanElab.exportModule mod none
  | ["--export-lean-module", mod, digest] => LeanElab.exportModule mod (some digest)
  | _ => do
    IO.eprintln "usage: noema-lean-index (--export-lean-module M [SHA] | --check-lean-source M FILE | --check-audit-fixture FILE | --audit-reconstructed-fixture)"
    return 2
