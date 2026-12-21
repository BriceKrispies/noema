import NoemaShell.Telemetry
import NoemaShell.Sandbox
import NoemaTests.TargetFixture
import NoemaTests.RustCorpus
import NoemaTests.PinnedRustc
import Codegen.Kernel
import NoemaTests.RustOwnership
import NoemaTests.RustShape
import NoemaTests.RustSearch
import NoemaTests.RustSpeed
/-!
# The Rust target (`noema-rust-test`, WG-6501)

`Codegen.Rust.target` conforms to the contract of `Codegen.Target`.  The checks (no argument; milliseconds,
no sandbox):

* **table**: no construct id of the model is `unlisted` for Rust; the refusals of the memory fixture
  (`TargetFixture.everything`) are exactly the memory and foreign constructs; the corpus (every value construct)
  prints with no refusal under Rust and the same ids are refused as `unlisted` by C; a 16-bit float, a producer
  marker, a keyword Rust cannot spell, the entry name, the printer's prefix and a bit cast of two widths are
  each refused by construct id and place;
* **printer**: the output is deterministic (printed twice, equal), has no `unsafe` and no refusal marker, the
  small fixtures print as recorded, a keyword is printed raw;
* **flags and toolchain**: the build steps carry the required flags and none forbidden; the committed manifest
  of the tree hashes to the pin's key and holds the pinned files;
* **shape** (`NoemaTests.RustShape`): a large function is cut into one function per arm, locals are declared in the
  narrowest block, an unsigned comparison with zero prints its answer;
* **searches** (`NoemaTests.RustSearch`): the library's searches count in `i64` and read their tables in place, a
  curried definition's body is emitted once, `std.json.object` is a loop;
* **speed** (`NoemaTests.RustSpeed`): `std.array.sort` counts in `i64` over index ranges, a call with a known
  comparator or key is specialised to it (called directly, no closure), a `case` moves its scrutinee into the arm that
  takes it apart, `std.map.insert` shifts in place and `std.map.of_entries` and `std.json` objects sort once;
* **agreement hook**: the fields that differ are named.

`--run` (a coordinator check, not part of the test run): stages the pinned tree if it is not staged, compiles
the corpus (`NoemaTests.RustCorpus`: every sweep and program, 100,000 or more result words) and the three trap
modules with the pinned rustc inside the sandbox, in the release and the debug step, runs each executable in the
sandbox under the hook's limits and compares its observation with the reference's.  Output under
`out/wg6501-run/`.
-/
open Codegen Codegen.Target NoemaTests.RustCorpus
open NoemaTests.TargetFixture (everything badFloat badMarker)

namespace NoemaTests.RustTest

def report (ok : Bool) (name : String) (detail : String := "") : IO Nat := do
  IO.println s!"{if ok then "PASS" else "FAIL"}  {name}{if ok || detail.isEmpty then "" else "  -- " ++ detail}"
  pure (if ok then 0 else 1)

def render (t : Text) : String := Text.render t

def digestOf (t : Text) : String := Noema.Hash.sha256HexBA (render t).toUTF8

def names (rs : List Refusal) : List String := rs.map (·.construct)

def sorted (xs : List String) : List String := xs.toArray.qsort (· < ·) |>.toList

def idsOf (m : Module) : List String := (moduleUses m).foldl (fun acc u => u.ids.foldl add acc) []

/-- Constructs the memory fixture uses that safe Rust does not have. -/
def memoryRefusals : List String :=
  ["decl.data", "decl.externData", "decl.externFunc", "ex.addr", "ex.load", "ex.offset", "st.copyBytes", "st.store",
   "st.zeroBytes", "ty.ptr"]

def badKeyword : Module :=
  .mk [.func (.mk "self" "self" u64 [] [] [] "entry" [.mk "entry" [.ret (k64 0)]])]

def badMain : Module :=
  .mk [.func (.mk "main" "main" u64 [] [] [] "entry" [.mk "entry" [.ret (k64 0)]])]

def badPrefix : Module :=
  .mk [.func (.mk "__nm_x" "x" u64 [] [] [] "entry" [.mk "entry" [.ret (k64 0)]])]

def badCast : Module :=
  .mk [.func (.mk "c" "c" u64 [.mk "a" u64] [] [] "entry"
    [.mk "entry" [.ret (.bitcast u64 (.uint 32) (.conv (.uint 32) u64 (v "a")))]])]

/-- A raw identifier: a function named like a keyword and a field named like one. -/
def rawModule : Module :=
  .mk [ .aggregate "pair" [("type", u64), ("fn", u64)],
        .func (.mk "match" "match" u64 [.mk "loop" (.agg "pair")] [] [] "entry"
          [.mk "entry" [.ret (.bin .add u64 (.field (v "loop") "type") (.field (v "loop") "fn"))]]) ]

/-- WG-6864: an aggregate of 70 positional fields, named as the kernel lowering names them (`f_0` .. `f_69`). -/
def wideModule : Module :=
  .mk [ .aggregate "wide" ((List.range 70).map fun i => (Codegen.Kernel.fieldName i, u64)),
        .func (.mk "pick" "pick" u64 [.mk "w" (.agg "wide")] [] [] "entry"
          [.mk "entry" [.ret (.bin .add u64 (.field (v "w") (Codegen.Kernel.fieldName 32)) (.field (v "w") (Codegen.Kernel.fieldName 64)))]]) ]

def has (hay needle : String) : Bool := (hay.splitOn needle).length > 1

/-- SHA-256 of the Rust text of each small fixture.  To re-record after an intended printer change: run the
test, take each FAIL line's digest (the `-- <digest>` detail, which is `digestOf` of the current print), and
replace that entry here.  Never edit a digest without the printer change that caused it.  The raw and types
digests were re-recorded for the WG-6774 printer (aggregate `__nm_zero` impls, commit ae6d0b2b); trap-trap for WG-6874
(a failure names its definition, `__nm_fail(def, msg)`, and is contained by the host); raw, trap-index and trap-trap for
WG-7259 (a field read at its last use is moved, a borrowed operand at its last use is moved into a temporary, a constant
lives in the table of constants `__nm_konst`); types and trap-trap for the table of shared values (a sum's zero that is a
constructor without fields is its shared slot; a failure's literal message is a Rust string literal). -/
def golden : List (String × String) :=
  [("raw", "6c9d72de51034eb752a9113f441397e0e0376a6c5bbcdd2adc2cfeacdd898ab7"),
   ("types", "5a17300b108aae6fbca476c0239aa52a4446c8b23edae8414f5c6aac442b966f"),
   ("trap-index", "7c3727fc04c184fca1a33a6d0a5de45f9f3f658b619e29e81001e845654b3271"),
   ("trap-trap", "ab1ce43544f7cc239c1fc4f12b11f1fb9b6cc1d586bfb2a4f3cebe5416cad1eb"),
   ("trap-unreachable", "27dc61af024e62f374bd5af4cd49731edf9ff32258c8a73184db54cf2e57a564")]

def smallFixtures : List (String × Module) :=
  [("raw", rawModule), ("types", .mk typeDecls)] ++ trapModules.map fun (n, m) => (s!"trap-{n}", m)

/-- Lower guarded functions of a runtime buffer. The caller supplies the input so
literal construction and result serialization cannot contribute to the measured guards. -/
def bulkModule : Except (List Refusal) Module :=
  let fn (body : Noema.Expr) : Noema.DefDecl :=
    { params := 0, ty := .arrow .bytes [] .bytes, body := .fn .bytes [] .bytes body }
  let n : Noema.Expr := .prim .bytesLen [.var 0]
  let ds : List (String × Noema.DefDecl) :=
    [("bulk", fn (.prim .bytesConcat [.prim .bytesMake [n, .lit (.u8 42)],
                                      .prim .bytesSlice [.var 0, .lit (.int 0), n]])),
     ("fill", fn (.prim .bytesMake [n, .lit (.u8 7)])),
     ("portion", fn (.prim .bytesSlice [.var 0, .lit (.int 0), n])),
     ("single", fn (.prim (.bytesSet (.int .u8)) [.var 0, .lit (.int 0), .lit (.u8 9)])),
     ("oversize", fn (.prim .bytesMake [.lit (.int (2 ^ 64 + 1)), .lit (.u8 0)])),
     ("shared", fn (.prim .bytesConcat [.var 0, .var 0])),
     ("write", fn (.prim (.bytesSet (.int .u16)) [.var 0, .lit (.int 0), .lit (.u16 0xbeef)])),
     ("empty", fn (.prim .bytesConcat [.var 0, .lit (.bytes ByteArray.empty)]))]
  let p : Noema.Program := { type? := fun _ => none, eff? := fun _ => none, def? := fun d => ds.lookup d }
  Codegen.Kernel.buildExports Codegen.Rust.spec p (ds.map fun (d, _) => (d, d))

def checks : IO Nat := do
  let mut bad := 0
  let spec := Codegen.Rust.spec
  -- table
  bad := bad + (← report (Target.allModelIds.all fun i => (spec.support i).isSome)
    "no construct id of the model is unlisted for Rust" (String.intercalate "," (Target.allModelIds.filter fun i => (spec.support i).isNone)))
  let mem := Codegen.Rust.check everything
  bad := bad + (← report (sorted (mem.map (·.construct)).eraseDups == sorted memoryRefusals)
    "the memory fixture is refused by memory and foreign construct ids only" (toString (sorted (names mem).eraseDups)))
  bad := bad + (← report (mem.all fun r => r.target == "rust" && r.reason.length > 10) "a refusal carries the target and a reason")
  let corpus := corpusModule
  bad := bad + (← report (Target.valueIds.all (idsOf corpus).contains)
    "the corpus uses every value construct (sums, arrays, cases)" (String.intercalate "," (Target.valueIds.filter (!(idsOf corpus).contains ·))))
  bad := bad + (← report (Codegen.Rust.check corpus).isEmpty "Rust prints the corpus with no refusal"
    (String.intercalate "; " ((Codegen.Rust.check corpus).take 3 |>.map Refusal.text)))
  let cs := (Codegen.C.check corpus).filter fun r => Target.valueIds.contains r.construct
  bad := bad + (← report (Target.valueIds.all fun i => cs.any fun r => r.construct == i && has r.reason "unlisted")
    "C refuses every value construct as unlisted")
  bad := bad + (← report (Target.valueIds.all fun i => (Codegen.C.spec.support i).isNone)
    "C's table lists none of the value constructs")
  bad := bad + (← report (Target.kernelIds.all fun i => (Codegen.C.spec.support i).isNone)
    "C's table lists none of the kernel constructs (text, closures, record update, failure)")
  bad := bad + (← report (Target.kernelIds.all fun i => (spec.why i).isNone)
    "Rust lists every kernel construct (text, closures, record update, failure)")
  bad := bad + (← report (names (Codegen.Rust.check badFloat) == ["ty.float.16"]) "16-bit float refused by name"
    (toString (names (Codegen.Rust.check badFloat))))
  bad := bad + (← report (names (Codegen.Rust.check badMarker) == ["lowering.refused.ECG_REFUSED_OPCODE_7"])
    "a producer's refusal marker is refused by name")
  bad := bad + (← report (names (Codegen.Rust.check wideModule) == []) "a 70-field aggregate is printed: no positional field name is reserved"
    (toString (names (Codegen.Rust.check wideModule))))
  bad := bad + (← report (names (Codegen.Rust.check badKeyword) == ["name.reserved"]) "self is refused: no raw identifier spells it")
  bad := bad + (← report (names (Codegen.Rust.check badMain) == ["name.reserved"]) "the entry name main is refused")
  bad := bad + (← report (names (Codegen.Rust.check badPrefix) == ["name.printer-prefix"]) "a name with the printer's prefix is refused"
    (toString (names (Codegen.Rust.check badPrefix))))
  bad := bad + (← report (names (Codegen.Rust.check badCast) == ["model.bitcast.width"]) "a bit cast between two widths is refused"
    (toString (names (Codegen.Rust.check badCast))))
  bad := bad + (← report (names (Codegen.C.check badCast) == ["model.bitcast.width"]) "C refuses the same bit cast")
  bad := bad + (← report (match Codegen.Rust.emit badFloat with | .refused _ => true | .ok _ => false) "a module with a refusal prints nothing")
  bad := bad + (← report (spec.supports? "ty.sint.128" && spec.supports? "ty.uint.128" && !spec.supports? "ty.sint.48" &&
      !spec.supports? "ty.ptr" && !spec.supports? "host.fs.read" && spec.supports? "prim.intAdd" && !spec.supports? "prim.fFma.f64" &&
      ["kernel.ty.bytes", "prim.bytesMake", "prim.bytesLen", "prim.bytesSlice", "prim.bytesConcat",
       "prim.strOfBytes"].all spec.supports? &&
      ["u8", "i8", "u16", "i16", "u32", "i32", "u64", "i64", "u128", "i128", "f32", "f64"].all
        (fun w => spec.supports? ("prim.bytesGet." ++ w) && spec.supports? ("prim.bytesSet." ++ w)))
    "Rust accepts integer and buffer operations and refuses 48-bit integers, pointers, host operations and fused multiply-add")
  match bulkModule with
  | .error rs => bad := bad + (← report false "lower bulk buffers" (String.intercalate "; " (rs.map Refusal.text)))
  | .ok m =>
    let ids := idsOf m
    let src := render (Codegen.Rust.unit m)
    bad := bad + (← report ((Codegen.Rust.check m).isEmpty &&
        ["ex.arrMake", "ex.arrSlice", "ex.arrConcat"].all ids.contains &&
        !ids.contains "st.loop" && !ids.contains "ex.arrPush" &&
        ["__nm_arr_make(\"bulk\",", "__nm_arr_slice(\"bulk\",", "__nm_arr_concat(\"bulk\",",
         "__nm_arr_concat(\"shared\",", "__nm_arr_concat(\"empty\",", "__nm_set(\"write\","].all (has src))
      "guarded byte operations use bulk array helpers with the definition id and no element loop")
  -- ownership-aware lowering and hoisted constants (WG-7259)
  bad := bad + (← report (match Noema.Check.checkSnapshot NoemaTests.RustOwnership.snapshot with | .ok _ => true | .error _ => false)
    "the ownership fixtures type check over the standard library")
  match NoemaTests.RustOwnership.module with
  | .error rs => bad := bad + (← report false "lower the ownership fixtures" (String.intercalate "; " ((rs.take 3).map Refusal.text)))
  | .ok m =>
    let src := render (Codegen.Rust.unit m)
    bad := bad + (← report (Codegen.Rust.check m).isEmpty "Rust prints the ownership fixtures with no refusal")
    for (ok, what) in NoemaTests.RustOwnership.structural src do
      bad := bad + (← report ok s!"ownership fixtures: {what}")
  -- searches in machine integers, one copy of a curried body, the JSON object loop
  bad := bad + (← report (match Noema.Check.checkSnapshot NoemaTests.RustSearch.snapshot with | .ok _ => true | .error _ => false)
    "the search fixtures type check over the standard library")
  match NoemaTests.RustSearch.module with
  | .error rs => bad := bad + (← report false "lower the search fixtures" (String.intercalate "; " ((rs.take 3).map Refusal.text)))
  | .ok m =>
    let src := render (Codegen.Rust.unit m)
    bad := bad + (← report (Codegen.Rust.check m).isEmpty "Rust prints the search fixtures with no refusal")
    for (ok, what) in NoemaTests.RustSearch.structural src do
      bad := bad + (← report ok s!"search fixtures: {what}")
  -- sorting, known function arguments, moves into a case arm, map building
  bad := bad + (← report (match Noema.Check.checkSnapshot NoemaTests.RustSpeed.snapshot with | .ok _ => true | .error _ => false)
    "the speed fixtures type check over the standard library")
  match NoemaTests.RustSpeed.module with
  | .error rs => bad := bad + (← report false "lower the speed fixtures" (String.intercalate "; " ((rs.take 3).map Refusal.text)))
  | .ok m =>
    let src := render (Codegen.Rust.unit m)
    bad := bad + (← report (Codegen.Rust.check m).isEmpty "Rust prints the speed fixtures with no refusal")
    for (ok, what) in NoemaTests.RustSpeed.structural src do
      bad := bad + (← report ok s!"speed fixtures: {what}")
  -- the shape of large functions: outlined arms, scoped locals, fixed comparisons
  bad := bad + (← report (Codegen.Rust.check NoemaTests.RustShape.module).isEmpty "Rust prints the shape fixture with no refusal")
  for (ok, what) in NoemaTests.RustShape.structural do
    bad := bad + (← report ok s!"shape fixture: {what}")
  for name in ["Big", "Lg"] do
    bad := bad + (← report ((names (Codegen.Rust.check (.mk [.aggregate name []]))).contains "name.reserved")
      s!"the prelude type {name} cannot be shadowed")
  -- printer
  let txt := render (Codegen.Rust.unit corpus)
  bad := bad + (← report (txt == render (Codegen.Rust.unit corpus) && Text.render (Codegen.Rust.unit corpus) == txt)
    "the printed Rust is deterministic" s!"{txt.length} characters")
  bad := bad + (← report (!(has (txt.replace "forbid(unsafe_code)" "") "unsafe") && !(has txt "ECG_REFUSED") && !(has txt "ECG_UNSUPPORTED"))
    "the printed Rust has no unsafe and no refusal marker")
  bad := bad + (← report (has (render (Codegen.Rust.unit rawModule)) "pub fn r#match(mut r#loop: pair)" &&
      has (render (Codegen.Rust.unit rawModule)) "pub r#type: u64")
    "a Rust keyword is printed as a raw identifier")
  for (n, m) in smallFixtures do
    match golden.lookup n with
    | some d => bad := bad + (← report (digestOf (Codegen.Rust.unit m) == d) s!"the Rust text of {n} is the recorded one" (digestOf (Codegen.Rust.unit m)))
    | none => IO.println s!"INFO  {n}: {digestOf (Codegen.Rust.unit m)}"
  -- flags and toolchain
  bad := bad + (← report (stepProblems spec == []) "the build steps carry the required flags")
  bad := bad + (← report (flagProblems spec ["-Copt-level=2", "-Cpanic=abort"] ==
      ["flag.missing:--edition=2021", "flag.missing:-Cpanic=unwind", "flag.forbidden:-Cpanic=abort"])
    "a flag set without the required flags, or with a forbidden one, is named")
  let repo ← IO.currentDir
  match ← NoemaTests.PinnedRustc.treeFor repo with
  | .ok t =>
    bad := bad + (← report (NoemaShell.Toolchain.treeKey t == Codegen.Rust.rustcTreeKey && t.files.length == 108)
      "the committed manifest hashes to the target's pin" s!"{t.files.length} files, {Noema.Tool.treeBytes t} bytes")
    let wrong := (t.files.map fun f => (f.path, if f.path == "bin/rustc.exe" then "1" ++ (f.sha256.drop 1).toString else f.sha256))
    bad := bad + (← report ((pinMismatches Codegen.Rust.rustcPin wrong).length == 1) "a changed compiler is a named mismatch")
  | .error e => bad := bad + (← report false "the committed manifest matches the pin" e)
  -- agreement
  let h := spec.agreement
  let o : Observation := { outcome := "ran", console := "a\n", exit := 0 }
  bad := bad + (← report (disagreements h o o == [] && disagreements h o { o with console := "b" } == ["console"] &&
      disagreements h o { o with exit := 101, outcome := "trap" } == ["outcome", "exit"])
    "the agreement hook names the observable fields that differ")
  let k0 := Codegen.Rust.target.buildKeyInput rawModule
  let t1 : Target Module := { Codegen.Rust.target with spec := { spec with version := spec.version + 1 } }
  bad := bad + (← report (k0 != t1.buildKeyInput rawModule && k0 != Codegen.Rust.target.buildKeyInput (.mk typeDecls))
    "the build key input changes with the target's version and with the module")
  pure bad

/-! ## `--run` -/

/-- The first line at which two outputs differ, with the corpus item it belongs to. -/
def firstDiff (want got : String) : String :=
  let w := want.splitOn "\n"
  let g := got.splitOn "\n"
  let rec go (i : Nat) : List String → List String → String
    | [], [] => "no difference"
    | x :: xs, y :: ys => if x == y then go (i + 1) xs ys else s!"line {i}: expected {x}, got {y}"
    | x :: _, [] => s!"line {i}: expected {x}, got nothing"
    | [], y :: _ => s!"line {i}: expected nothing, got {y}"
  let line := go 0 w g
  -- the item that owns the line
  let rec owner (i : Nat) : List Item → String
    | [] => "past the last item"
    | it :: rest => if i < it.lines.length then it.name else owner (i - it.lines.length) rest
  let idx := (line.drop 5).takeWhile Char.isDigit |>.toString.toNat?.getD 0
  s!"{line} ({owner idx corpusItems})"

def runExe (dir : System.FilePath) (stdin : String) : IO NoemaShell.Sandbox.SandboxResult := do
  let h := Codegen.Rust.spec.agreement
  let dirReal ← IO.FS.realPath dir
  let cfg : NoemaShell.Sandbox.SandboxConfig :=
    { memoryLimitBytes := h.memoryBytes, cpuLimitMs := h.wallMs, wallTimeoutMs := h.wallMs,
      grants := [{ path := dirReal.toString, write := true }] }
  NoemaShell.Sandbox.launch (dirReal / "program.exe").toString [] stdin cfg

def observe (r : NoemaShell.Sandbox.SandboxResult) : Observation :=
  { outcome := if r.timedOut || r.memoryLimitHit || r.cpuLimitHit then "limit" else if r.exitCode == 101 then "trap" else "ran",
    console := r.stdout, exit := r.exitCode.toNat }

def runOne (repo : System.FilePath) (snap : Noema.Snapshot) (step name : String) (m : Module) (stdin : String)
    (want : Observation) (mainText : String := driver) : IO Nat := do
  let src ← match Codegen.Rust.emit m with
    | .ok t => pure (render t ++ mainText)
    | .refused rs => do IO.println s!"FAIL  {name}: refused: {rs.map Refusal.text}"; return 1
  let dir := repo / "out" / "wg6501-run" / step / name
  IO.FS.createDirAll dir
  IO.FS.writeFile (dir / "program.rs") src
  let t0 ← IO.monoMsNow
  match ← NoemaTests.PinnedRustc.compile repo snap step src with
  | .error e => do IO.println s!"FAIL  {step} {name}: rustc: {e}"; return 1
  | .ok exe =>
    let t1 ← IO.monoMsNow
    IO.FS.writeBinFile (dir / "program.exe") exe
    let r ← runExe dir stdin
    let t2 ← IO.monoMsNow
    let got := observe r
    let d := disagreements Codegen.Rust.spec.agreement want got
    let why := if d.isEmpty then "" else
      s!"differs in {d}; {firstDiff want.console got.console}; stderr {r.stderr.take 300}"
    report d.isEmpty
      s!"{step} {name}: {got.console.length} characters, exit {got.exit} agree with the reference (rustc {t1 - t0} ms, run {t2 - t1} ms, peak {r.peakMemBytes.getD 0} bytes)" why

/-- Run with the code-model corpus in both build variants. Each bulk operation
charges for complete 64-byte blocks, including a shared left operand only when copied. -/
def bulkGuardChecks : String :=
  r#"    for n in [0usize, 1, 63, 64, 65, 127, 128, 129] {
        let x = Arc::new(vec![7u8; n]);
        for f in [nm_export_fill, nm_export_portion] {
            __nm_guard_begin(n as u64 / 64);
            assert_eq!(f(x.clone()), x);
            assert_eq!(__nm_guard_left(), 0);
            assert_eq!(__NM_ALLOC.with(|a| a.get()), n as u64);
        }
        if n > 0 {
            __nm_guard_begin(n as u64 / 64);
            assert_eq!(nm_export_single(x.clone())[0], 9);
            assert_eq!(x[0], 7);
            assert_eq!(__nm_guard_left(), 0);
            assert_eq!(__NM_ALLOC.with(|a| a.get()), n as u64);
        }
        __nm_guard_begin(3 * (n as u64 / 64));
        let y = nm_export_bulk(x.clone());
        assert_eq!(&y[..n], vec![42u8; n]);
        assert_eq!(&y[n..], &x[..]);
        assert_eq!(__nm_guard_left(), 0);
        assert_eq!(__NM_ALLOC.with(|a| a.get()), 3 * n as u64);
        __nm_guard_begin(2 * n as u64 / 64);
        let z = nm_export_shared(x.clone());
        assert_eq!(&z[..], vec![7u8; 2 * n]);
        assert_eq!(__nm_guard_left(), 0);
        assert_eq!(__NM_ALLOC.with(|a| a.get()), 2 * n as u64);
        __nm_guard_begin(0);
        assert_eq!(nm_export_empty(x.clone()), x);
        assert_eq!(__NM_ALLOC.with(|a| a.get()), 0);
        if n >= 2 {
            __nm_guard_begin(n as u64 / 64);
            let w = nm_export_write(x.clone());
            assert_eq!(&w[..2], &[0xef, 0xbe]);
            assert_eq!(&x[..2], &[7, 7]);
            assert_eq!(__nm_guard_left(), 0);
            assert_eq!(__NM_ALLOC.with(|a| a.get()), n as u64);
            __nm_guard_begin(0);
            assert_eq!(nm_export_write(x), w);
            assert_eq!(__NM_ALLOC.with(|a| a.get()), 0);
        }
    }
    __nm_guard_begin(u64::MAX);
    __NM_ALLOC.with(|a| a.set((1u64 << 32) - 64));
    assert_eq!(nm_export_fill(Arc::new(vec![7u8; 64])).len(), 64);
    let fault = std::panic::catch_unwind(|| nm_export_fill(Arc::new(vec![0u8]))).unwrap_err();
    let (owner, code) = *fault.downcast::<(&'static str, String)>().unwrap();
    assert_eq!((owner, code.as_str()), ("fill", "alloc.total"));
    __nm_guard_begin(u64::MAX);
    let fault = std::panic::catch_unwind(|| nm_export_oversize(Arc::new(vec![]))).unwrap_err();
    let (owner, code) = *fault.downcast::<(&'static str, String)>().unwrap();
    assert_eq!((owner, code.as_str()), ("oversize", "alloc.size"));
    __nm_guard_begin(2);
    let fault = std::panic::catch_unwind(|| nm_export_bulk(Arc::new(vec![0u8; 64]))).unwrap_err();
    let (owner, code) = *fault.downcast::<(&'static str, String)>().unwrap();
    assert_eq!((owner, code.as_str()), ("bulk", "loop.fuel"));
    __nm_guard_begin(u64::MAX);
"#

def runMain : IO Nat := do
  let repo ← IO.currentDir
  let t ← match ← NoemaTests.PinnedRustc.treeFor repo with
    | .ok t => pure t
    | .error e => do IO.println s!"FAIL  rustc tree: {e}"; return 1
  let snap := NoemaTests.PinnedRustc.snapshot t
  let .mk probes ← match bulkModule with
    | .ok m => pure m
    | .error rs => do IO.println s!"FAIL  bulk buffers: {rs.map Refusal.text}"; return 1
  let .mk ds := corpusModule
  let combined := Module.mk (ds ++ probes)
  IO.println s!"corpus: {corpusItems.length} functions, {(corpusItems.flatMap (·.lines)).length} result words, {(render (Codegen.Rust.unit combined)).length} characters of Rust"
  let mut bad := 0
  for step in ["build-release", "build-debug"] do
    bad := bad + (← runOne repo snap step "corpus" combined inputText
      { outcome := "ran", console := corpusExpected, exit := 0 } (driverWith bulkGuardChecks))
    for (n, m) in trapModules do
      bad := bad + (← runOne repo snap step s!"trap-{n}" m inputText { outcome := "trap", console := "", exit := 101 })
    match NoemaTests.RustOwnership.module with
    | .ok m => bad := bad + (← runOne repo snap step "ownership" m "" { outcome := "ran", console := "ownership checks passed\n", exit := 0 }
        NoemaTests.RustOwnership.driver)
    | .error rs => do IO.println s!"FAIL  ownership fixtures: {rs.map Refusal.text}"; bad := bad + 1
    match NoemaTests.RustSearch.module with
    | .ok m => bad := bad + (← runOne repo snap step "search" m "" { outcome := "ran", console := "search checks passed\n", exit := 0 }
        NoemaTests.RustSearch.driver)
    | .error rs => do IO.println s!"FAIL  search fixtures: {rs.map Refusal.text}"; bad := bad + 1
    match NoemaTests.RustSpeed.module with
    | .ok m => bad := bad + (← runOne repo snap step "speed" m "" { outcome := "ran", console := "speed checks passed\n", exit := 0 }
        NoemaTests.RustSpeed.driver)
    | .error rs => do IO.println s!"FAIL  speed fixtures: {rs.map Refusal.text}"; bad := bad + 1
    bad := bad + (← runOne repo snap step "shape" NoemaTests.RustShape.module ""
      { outcome := "ran", console := NoemaTests.RustShape.driverOutput, exit := 0 } NoemaTests.RustShape.driver)
  pure bad

end NoemaTests.RustTest

def main (args : List String) : IO UInt32 := NoemaShell.Telemetry.withSwitch args fun rest => do
  let bad ← NoemaTests.RustTest.checks
  let extra ← if rest.contains "--run" then NoemaTests.RustTest.runMain else pure 0
  let bad := bad + extra
  IO.println (if bad == 0 then "rust target: all checks passed" else s!"rust target: {bad} check(s) failed")
  pure (if bad == 0 then 0 else 1)
