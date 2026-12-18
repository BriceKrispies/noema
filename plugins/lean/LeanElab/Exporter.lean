import LeanElab.DefinitionWorker
import LeanElab.CheckedWorker
import LeanElab.NegativeWorker
import LeanElab.GrammarWorker
import LeanElab.CatalogWorker

/-!
# `noema-lean-index`: the Lean compiler side of the Lean plugin (WG-7048)

The shell `noema` links no toolchain runtime, so everything that imports compiled Lean modules (the declaration index,
the checked sources, the audit fixture) runs here, in a separate executable that the Lean plugin launches with the
toolchain environment it needs (`LeanElab.exporterOutput`).
-/
def main (args : List String) : IO UInt32 :=
  match args with
  | ["--check-definition", path] => LeanElab.Definition.worker path
  | "--closure" :: dest :: roots => LeanElab.Closure.worker dest roots
  | "--build-catalog" :: dest :: root :: lib :: sysroot :: roots =>
    LeanElab.Catalog.worker dest root lib sysroot roots
  | ["--lean-grammar-worker"] => LeanElab.Grammar.worker
  | ["--check-lean-source", mod, file] => LeanElab.Checked.worker mod file
  | ["--check-audit-fixture", file] => LeanElab.Negative.worker file
  | ["--audit-reconstructed-fixture"] => LeanElab.Negative.audit
  | ["--export-lean-module", mod] => LeanElab.exportModule mod none
  | ["--export-lean-module", mod, digest] => LeanElab.exportModule mod (some digest)
  | _ => do
    IO.eprintln "usage: noema-lean-index (--build-catalog OUTPUT PACKAGE LIB SYSROOT MODULE... [--modules EXTRA... | --sources TABLE] [--shared-theorems NEW-OUTPUT.json CONSUMERS.json] | --check-definition REQUEST | --closure OUTPUT MODULE... | --lean-grammar-worker | --export-lean-module M [SHA] | --check-lean-source M FILE | --check-audit-fixture FILE | --audit-reconstructed-fixture)"
    return 2
