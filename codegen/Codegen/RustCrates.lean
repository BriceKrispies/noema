import Codegen.Rust
import Codegen.Partition
import Std.Data.HashMap
/-!
# `Codegen.RustCrates`: a module printed as a graph of Rust crates (WG-6776)

`docs/design/rust-crate-graph.md` is the design note.  `Codegen.Rust.unit` prints a module as one file; a program of
thousands of declarations is then one crate, and rustc, which holds a whole crate at once, needs memory in proportion
to the program and recompiles all of it after any change.  `crates` prints the same declarations, with the same text
each, as crates cut along the program's structure (`Codegen.Partition`):

* `P_rt`: the printer's prelude (`Codegen.Rust.prelude` and `kernelPrelude`) with every helper `pub` and `#[inline]`
  and `Big` a `pub` type, so the other crates can name them;
* one crate per unit of the partition: the crate attributes of the single file, `use P_rt::*;` and `use P_d::*;` for
  every crate it depends on (directly or not: a declaration's text can name a type of a crate below the crates it
  calls, e.g. in a zero value), then its declarations in name order, then its own private table of the values its
  declarations share per thread (`Rust.sharedTableText`: constants, fieldless constructors, text literals);
* `P_app`: the root's declarations (a program's exports), `pub use` of every other crate, so a host names any type
  of the program through the root, and the text the caller adds (`rootExtra`).

Every emitted name is unique in the program (the lowering's names, `Codegen.Kernel`), so the glob imports are never
ambiguous.  Each crate has a `Cargo.toml` with path dependencies only.  The result is a list of (relative path, file
contents) and the partition's report, sorted, so the same module gives the same files.
-/
namespace Codegen.RustCrates

open Codegen Codegen.Partition

/-- The first line of every emitted `Cargo.toml`: a directory whose `Cargo.toml` starts with it belongs to the
emitter, which may rewrite or remove it. -/
def marker : String := "# emitted by noema-emit-app (WG-6776); rewritten by every emission"

/-- The crate attributes every emitted crate starts with: the single file's, plus `unused_imports` for the glob
imports. -/
def header : String :=
  "#![forbid(unsafe_code)]\n" ++
  "#![allow(non_snake_case, non_camel_case_types, non_upper_case_globals, unused_mut, unused_assignments, unused_variables, unused_parens, unused_braces, unreachable_code, unreachable_patterns, dead_code, unused_imports, clippy::all)]\n" ++
  "use std::sync::Arc;\n"

/-- The helpers of the prelude (everything after the crate attributes and the `Arc` import), as public items:
each `fn __nm_` is `pub` and, unless it has attributes already, `#[inline]` (a helper is still inlined across crates);
`Big` is a `pub` type with private fields (only the helpers build one). -/
def rtBody : String :=
  let lines := ((Codegen.Rust.prelude ++ Codegen.Rust.kernelPrelude ++ Codegen.Rust.lazyPrelude ++ Codegen.Rust.konstPrelude).splitOn "\n").drop 3
  let step (acc : List String × String) (l : String) : List String × String :=
    let (out, prev) := acc
    let l' := if l.startsWith "fn __nm_" then "pub " ++ l
      else if l.startsWith "struct Lg" || l.startsWith "enum Big" || l.startsWith "struct __nm_" then "pub " ++ l else l
    let out := if l.startsWith "fn __nm_" && !prev.startsWith "#[" then out ++ ["#[inline]", l'] else out ++ [l']
    (out, l)
  "\n".intercalate (lines.foldl step ([], "")).1

def cargoToml (name : String) (deps : List String) : String :=
  marker ++ "\n[package]\nname = \"" ++ name ++ "\"\nversion = \"0.1.0\"\nedition = \"2021\"\npublish = false\n\n" ++
  "[lib]\npath = \"src/lib.rs\"\n\n[dependencies]\n" ++
  String.join (deps.map fun d => d ++ " = { path = \"../" ++ d ++ "\" }\n")

def usesText (deps : List String) : String := String.join (deps.map fun d => "use " ++ d ++ "::*;\n")

/-- The partition's report: one line per crate (name, declarations, bytes, dependencies, namespaces). -/
def report (pfx : String) (bound : Nat) (r : Result) : String :=
  let line (u : Part) (nm : String) : String :=
    nm ++ " decls=" ++ toString u.members.length ++ " bytes=" ++ toString u.weight ++
    (if u.weight > bound then " OVER-BOUND" else "") ++
    " deps=" ++ ",".intercalate (u.deps.map fun d => pfx ++ "_" ++ d) ++ " namespaces=" ++ ",".intercalate u.namespaces ++ "\n"
  "# crate graph (WG-6776): bound " ++ toString bound ++ " bytes, " ++ toString (r.units.length + 2) ++ " crates\n" ++
  pfx ++ "_rt (prelude)\n" ++
  String.join (r.units.map fun u => line u (pfx ++ "_" ++ u.name)) ++
  line { r.root with deps := [] } (pfx ++ "_app")

/-- The declarations of `m` as a crate graph: (relative path, contents) of every file, sorted by path, and the
partition's report.  `places` says where each declaration belongs (a declaration without one goes with the root);
`bound` is the most bytes of printed declarations in a crate; `rootExtra` is appended to the root crate's file. -/
def crates (pfx : String) (bound : Nat) (m : Module) (places : List (String × Place)) (rootExtra : String) :
    List (String × String) × String := Id.run do
  let ds := match m with | .mk ds => ds
  let env := Codegen.Rust.envOf m
  let placeOf : Std.HashMap String Place := places.foldl (fun h (n, p) => h.insert n p) {}
  let named := ds.filterMap fun d => match declName d with
    | "" => none
    | n => some (n, d, Codegen.Text.render (Codegen.Rust.decl env d))
  let notes := ds.filterMap fun d => match d with
    | .note _ => some (Codegen.Text.render (Codegen.Rust.decl env d))
    | _ => none
  let items : Array Item := named.toArray.map fun (n, d, t) =>
    { name := n, place := placeOf.getD n { root := true }, weight := t.length, refs := declRefs d }
  let r := partition items bound ["rt", "app"]
  let textOf : Std.HashMap String String := named.foldl (fun h (n, _, t) => h.insert n t) {}
  let declOf : Std.HashMap String Decl := named.foldl (fun h (n, d, _) => h.insert n d) {}
  -- each crate's own table of shared values: the slots its declarations name (`Rust.declShared`)
  let table (ms : List String) : String :=
    Codegen.Text.render (Codegen.Rust.sharedTableText (ms.flatMap fun n => match declOf.get? n with
      | some d => Codegen.Rust.declShared env d
      | none => []))
  let body (ms : List String) : String := String.join (ms.map fun n => textOf.getD n "") ++ table ms
  let rt := pfx ++ "_rt"
  let crateName (u : String) : String := pfx ++ "_" ++ u
  let mut files : List (String × String) := []
  files := files ++ [(rt ++ "/Cargo.toml", cargoToml rt []), (rt ++ "/src/lib.rs", header ++ rtBody)]
  for u in r.units do
    let nm := crateName u.name
    let deps := u.deps.map crateName
    files := files ++ [(nm ++ "/Cargo.toml", cargoToml nm (rt :: deps)),
      (nm ++ "/src/lib.rs", header ++ usesText (rt :: deps) ++ "\n" ++ body u.members)]
  let app := pfx ++ "_app"
  let all := r.units.map fun u => crateName u.name
  files := files ++ [(app ++ "/Cargo.toml", cargoToml app (rt :: all)),
    (app ++ "/src/lib.rs", header ++ usesText [rt] ++ String.join (all.map fun d => "pub use " ++ d ++ "::*;\n") ++ "\n" ++
      String.join notes ++ body r.root.members ++ rootExtra ++
      "\n/// The guards of a root call (WG-6874): the host sets the fuel before each call of the program.\n" ++
      "pub use " ++ rt ++ "::{__nm_guard_begin, __nm_guard_left, __nm_lazy_sweep};\n")]
  (((files.toArray.qsort (fun a b => a.1 < b.1)).toList), report pfx bound r)

end Codegen.RustCrates
