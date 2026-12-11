import NoemaShell.Telemetry
import Lean
import Noema
import NynPlugin.NMIR
import NoemaShell.Ingest
import NoemaShell.ExecMethods
import NoemaShell.ToolRun
import NoemaShell.Rpc
import NoemaShell.Sandbox
import NynPlugin.Lower
/-!
# `noema-cemit-probe`: the MIR → C emitter slice, as Noema definitions, on valley functions (WG-6252)

Speed probe for WG-6234.  Steps (each timed, `docs/design/c-emitter.md` §6):

1. decode the valley's NMIR file (`NynPlugin.NMIR.decode`) and pick the probe functions;
2. **adapter** (plugin, shell side): each NMIR function → a `NynPlugin.Fn` (reading NMIR v2's
   structured descriptor fields), then → a Noema expression of type `lean.NynPlugin.Fn`;
3. **ingest** the emitter (`NynPlugin.Lower`, `Codegen.*`) into kernel objects and **commit** them,
   the input data and the entry definitions with one `txn.commit` through the API (the request is
   also written to `out/cemit/commit.jsonl`, so `noema rpc < out/cemit/commit.jsonl` replays it);
4. run the emitter: compiled Lean (the same source, a ceiling and a differential oracle), the
   **reference machine** (`expr.eval` through the API) and the **native backend**
   (`compile.native` through the API, then the executable);
5. compile the emitted C with the pinned MinGW gcc as a `tool` object inside the sandbox
   (`tool.run`, `-c`), and build and run a small harness for functions without runtime calls.

Usage: `noema-cemit-probe [--nmir FILE] [--skip-ref] [--skip-native] [--only N]`, or `--all` for the whole
valley (adapter, merged emitter, `out/cemit/valley.c`); `--all --gcc-valley` also compiles it at -O2 in the sandbox (WG-6270).
Writes everything under `out/cemit/`.

`--values` (WG-6261) runs the same emitter on the same functions, but the input is a committed
**value object** (`SemObject.value`, compact canonical encoding) supplied at run time: through
`expr.eval`'s `arg` on the reference machine and through `exec.native`'s `input` natively (the
native program reads it on stdin and does not embed it).  `--valley-values` commits the whole
valley's MIR as one value object and reports its size and commit time.
-/
open Lean Noema Noema.Json Noema.Api NoemaShell

namespace CEmitProbe

abbrev NM := NynPlugin.NMIR.Module
abbrev NF := NynPlugin.NMIR.Function

def defaultNmir : String :=
  "C:/dev/rho/.claude/worktrees/wg-6242/out/wg6242-valley-v2/b/nemora_render.nmir"

/-- The probe set: real valley functions covering integer and float arithmetic, comparisons,
branches, loops, switches, calls, loads/stores, stack objects, statics and runtime checks. -/
def probeNames : List String :=
  [ "nyn.engine.camera.free_fly.fly_heading_deg", "nyn.engine.camera.free_fly.fly_speed",
    "nyn.engine.camera.free_fly.fly_camera", "nyn.engine.camera.jitter.halton",
    "nyn.engine.camera.jitter.jitter", "nyn.engine.camera.jitter.jitter_ndc",
    "nyn.engine.camera.jitter.jittered", "nyn.engine.camera.ncam.pow10_exact",
    "nyn.engine.camera.ncam.pow10_u64", "nyn.engine.camera.ncam.decimal_to_f64",
    "nyn.engine.camera.ncam.first_sun_invalid", "nyn.engine.camera.ncam.bytes_at_are",
    "nyn.engine.camera.ncam.digit_run", "nyn.engine.camera.ncam.at_byte",
    "nyn.engine.camera.path.check_key", "nyn.engine.camera.path.count_frames_le",
    "nyn.engine.camera.path.segment", "nyn.engine.camera.path.point",
    "nyn.engine.frame.uniforms.world_split", "nyn.engine.input.bindings_text.pow10_f32",
    "nyn.engine.input.bindings_text.parse_num", "nyn.engine.input.bindings_text.function_key",
    "nyn.engine.input.live.pad_values", "nyn.engine.input.mapping.contribution",
    "nyn.engine.input.mapping.action_value", "nyn.engine.nemora_agg_stream.predict.gi_level",
    "nyn.engine.camera.glam.glam_slerp", "nyn.engine.frame.glam_mat.shuffle_ps",
    "nyn.engine.frame.bytes.push_zero_bytes", "nyn.engine.nemora_agg_stream.tree.literal.0" ]

/-! ## Adapter: NMIR v2 function → `NynPlugin.Fn`

NMIR v2 carries every descriptor as fields, so the adapter reads them directly;
the names of the codes come from the file's vocabulary. -/

def repOfIndex (m : NM) (i : Nat) : Except String NynPlugin.Rep := do
  let some r := m.reprs[i]? | throw "repr index"
  match NynPlugin.NMIR.Render.name m "value_class" r.klass with
  | "Integer" => .ok (.mk .int r.bits)
  | "Float" => .ok (.mk .float r.bits)
  | "Pointer" => .ok (.mk .ptr r.bits)
  | c => .error s!"register class {c} is not lowered by this slice"

def retOf (m : NM) (r : NynPlugin.NMIR.Returns) : Except String NynPlugin.Ret := do
  match NynPlugin.NMIR.Render.name m "return_kind" r.kind with
  | "None" => .ok .none
  | "Indirect" => .ok .indirect
  | "Direct" => .ok (.direct (← repOfIndex m r.repr))
  | k => .error s!"return kind {k}"

def sigOf (m : NM) (s : NynPlugin.NMIR.Sig) : Except String NynPlugin.Sig := do
  if s.variadicFrom.isSome then throw "variadic signature"
  let reps ← s.parameters.toList.mapM (repOfIndex m)
  .ok (.mk reps (← retOf m s.returns))

def signedOf (n : Nat) : Int := if n < 2 ^ 127 then n else (n : Int) - 2 ^ 128

def toInst (i : NynPlugin.NMIR.Inst) : NynPlugin.Inst :=
  .mk i.op i.dest (i.operands[0]?.getD none) (i.operands[1]?.getD none) (i.operands[2]?.getD none)
    (signedOf i.immediate) i.symbol i.stack i.signature i.arguments.toList i.aux

def toTerm (t : NynPlugin.NMIR.Term) : NynPlugin.Term :=
  .mk t.kind t.condition t.value (t.targets[0]?.getD none) (t.targets[1]?.getD none)
    (t.targetArguments[0]?.getD #[]).toList (t.targetArguments[1]?.getD #[]).toList
    t.default t.defaultArguments.toList
    (t.cases.toList.map fun c => .mk (signedOf c.value) c.target c.arguments.toList) t.aux

def toBlock (f : NF) (b : NynPlugin.NMIR.Block) : NynPlugin.Block :=
  let first := b.firstTerminator f.terminators
  let n := match first with | some t => t.position | none => b.count
  let insts := (f.instructions.extract b.start (b.start + n)).toList.map toInst
  .mk b.parameters.toList insts (first.map toTerm)

def toMir (m : NM) (k : Nat) (f : NF) : Except String NynPlugin.Fn := do
  let params ← f.parameters.toList.mapM fun p => do
    .ok (NynPlugin.Param.mk p.register (← repOfIndex m p.repr))
  let ret ← retOf m f.returns
  let regs ← f.registers.toList.mapM (repOfIndex m)
  let sigs ← f.signatures.toList.mapM (sigOf m)
  let syms := f.symbols.toList.map fun s => NynPlugin.Sym.mk s.name (s.kind == 0) s.data
  let statics ← f.statics.toList.mapM fun st => do
    unless st.pointers.isEmpty do throw "static with pointers"
    .ok (NynPlugin.Static.mk (st.bytes.toList.map (·.toNat)) st.align (st.mutability == 1))
  let stk := f.stack.toList.map fun s => NynPlugin.StackObj.mk s.size s.align
  let area := f.tailReserve.aggregateBytes
  .ok (.mk k f.symbol params ret regs stk syms statics sigs f.entry (f.blocks.toList.map (toBlock f)) area)

/-! ## `NynPlugin.Fn` → Noema expression (the ingested types' encoding) -/

def pre : String := "lean"
def T (n : String) : Ty := .adt s!"{pre}.NynPlugin.{n}" []
def natE (n : Nat) : Noema.Expr := .lit (.int n)
def intE (n : Int) : Noema.Expr := .lit (.int n)
def lstE (t : Ty) : List Noema.Expr → Noema.Expr
  | [] => .con s!"{pre}.List" [t] 0 []
  | x :: xs => .con s!"{pre}.List" [t] 1 [x, lstE t xs]
def optE (t : Ty) : Option Noema.Expr → Noema.Expr
  | none => .con s!"{pre}.Option" [t] 0 []
  | some x => .con s!"{pre}.Option" [t] 1 [x]
def optN (o : Option Nat) : Noema.Expr := optE .int (o.map natE)
def natsE (xs : List Nat) : Noema.Expr := lstE .int (xs.map natE)
def mk (n : String) (k : Nat) (args : List Noema.Expr) : Noema.Expr := .con s!"{pre}.NynPlugin.{n}" [] k args

def clsE : NynPlugin.Cls → Noema.Expr
  | .int => mk "Cls" 0 [] | .float => mk "Cls" 1 [] | .ptr => mk "Cls" 2 []
def repE : NynPlugin.Rep → Noema.Expr
  | .mk c b => mk "Rep" 0 [clsE c, natE b]
def retE : NynPlugin.Ret → Noema.Expr
  | .none => mk "Ret" 0 [] | .direct r => mk "Ret" 1 [repE r] | .indirect => mk "Ret" 2 []
def sigE : NynPlugin.Sig → Noema.Expr
  | .mk ps r => mk "Sig" 0 [lstE (T "Rep") (ps.map repE), retE r]
def symE : NynPlugin.Sym → Noema.Expr
  | .mk n f d => mk "Sym" 0 [.lit (.str n), .lit (.bool f), optN d]
def staticE : NynPlugin.Static → Noema.Expr
  | .mk bs a mu => mk "Static" 0 [natsE bs, natE a, .lit (.bool mu)]
def stackE : NynPlugin.StackObj → Noema.Expr
  | .mk s a => mk "StackObj" 0 [natE s, natE a]
def instE : NynPlugin.Inst → Noema.Expr
  | .mk op d a b c imm sym stk sig args aux =>
    mk "Inst" 0 [natE op, optN d, optN a, optN b, optN c, intE imm, optN sym, optN stk, optN sig, natsE args, natE aux]
def caseE : NynPlugin.Case → Noema.Expr
  | .mk v t as => mk "Case" 0 [intE v, natE t, natsE as]
def termE : NynPlugin.Term → Noema.Expr
  | .mk k c v t0 t1 a0 a1 d da cs aux =>
    mk "Term" 0 [natE k, optN c, optN v, optN t0, optN t1, natsE a0, natsE a1, optN d, natsE da,
      lstE (T "Case") (cs.map caseE), natE aux]
def blockE : NynPlugin.Block → Noema.Expr
  | .mk ps is t => mk "Block" 0 [natsE ps, lstE (T "Inst") (is.map instE), optE (T "Term") (t.map termE)]
def paramE : NynPlugin.Param → Noema.Expr
  | .mk r p => mk "Param" 0 [natE r, repE p]
def fnE : NynPlugin.Fn → Noema.Expr
  | .mk k s ps r regs stk syms sts sigs e bs area =>
    mk "Fn" 0 [natE k, .lit (.str s), lstE (T "Param") (ps.map paramE), retE r, lstE (T "Rep") (regs.map repE),
      lstE (T "StackObj") (stk.map stackE), lstE (T "Sym") (syms.map symE), lstE (T "Static") (sts.map staticE),
      lstE (T "Sig") (sigs.map sigE), natE e, lstE (T "Block") (bs.map blockE), natE area]

/-! ## `NynPlugin.Fn` → Noema data value (WG-6261): the same encoding, as data, not expressions -/

def tList : String := s!"{pre}.List"
def tOption : String := s!"{pre}.Option"
def natD (n : Nat) : DataVal := .lit (.int n)
def intD (n : Int) : DataVal := .lit (.int n)
def lstD (xs : List DataVal) : DataVal := xs.foldr (fun x acc => .con tList 1 [x, acc]) (.con tList 0 [])
def optD : Option DataVal → DataVal
  | none => .con tOption 0 []
  | some x => .con tOption 1 [x]
def optND (o : Option Nat) : DataVal := optD (o.map natD)
def natsD (xs : List Nat) : DataVal := lstD (xs.map natD)
def tCls : String := s!"{pre}.NynPlugin.Cls"
def tRep : String := s!"{pre}.NynPlugin.Rep"
def tRet : String := s!"{pre}.NynPlugin.Ret"
def tSig : String := s!"{pre}.NynPlugin.Sig"
def tSym : String := s!"{pre}.NynPlugin.Sym"
def tStatic : String := s!"{pre}.NynPlugin.Static"
def tStack : String := s!"{pre}.NynPlugin.StackObj"
def tInst : String := s!"{pre}.NynPlugin.Inst"
def tCase : String := s!"{pre}.NynPlugin.Case"
def tTerm : String := s!"{pre}.NynPlugin.Term"
def tBlock : String := s!"{pre}.NynPlugin.Block"
def tParam : String := s!"{pre}.NynPlugin.Param"
def tFn : String := s!"{pre}.NynPlugin.Fn"

def clsD : NynPlugin.Cls → DataVal
  | .int => .con tCls 0 [] | .float => .con tCls 1 [] | .ptr => .con tCls 2 []
def repD : NynPlugin.Rep → DataVal
  | .mk c b => .con tRep 0 [clsD c, natD b]
def retD : NynPlugin.Ret → DataVal
  | .none => .con tRet 0 [] | .direct r => .con tRet 1 [repD r] | .indirect => .con tRet 2 []
def sigD : NynPlugin.Sig → DataVal
  | .mk ps r => .con tSig 0 [lstD (ps.map repD), retD r]
def symD : NynPlugin.Sym → DataVal
  | .mk n f d => .con tSym 0 [.lit (.str n), .lit (.bool f), optND d]
def staticD : NynPlugin.Static → DataVal
  | .mk bs a mu => .con tStatic 0 [natsD bs, natD a, .lit (.bool mu)]
def stackD : NynPlugin.StackObj → DataVal
  | .mk sz a => .con tStack 0 [natD sz, natD a]
def instD : NynPlugin.Inst → DataVal
  | .mk op d a b c imm sym stk sig args aux =>
    .con tInst 0 [natD op, optND d, optND a, optND b, optND c, intD imm, optND sym, optND stk, optND sig, natsD args, natD aux]
def caseD : NynPlugin.Case → DataVal
  | .mk v t as => .con tCase 0 [intD v, natD t, natsD as]
def termD : NynPlugin.Term → DataVal
  | .mk k c v t0 t1 a0 a1 d da cs aux =>
    .con tTerm 0 [natD k, optND c, optND v, optND t0, optND t1, natsD a0, natsD a1, optND d, natsD da,
      lstD (cs.map caseD), natD aux]
def blockD : NynPlugin.Block → DataVal
  | .mk ps is t => .con tBlock 0 [natsD ps, lstD (is.map instD), optD (t.map termD)]
def paramD : NynPlugin.Param → DataVal
  | .mk r p => .con tParam 0 [natD r, repD p]
def fnD : NynPlugin.Fn → DataVal
  | .mk k s ps r regs stk syms sts sigs e bs area =>
    .con tFn 0 [natD k, .lit (.str s), lstD (ps.map paramD), retD r, lstD (regs.map repD),
      lstD (stk.map stackD), lstD (syms.map symD), lstD (sts.map staticD), lstD (sigs.map sigD), natD e,
      lstD (bs.map blockD), natD area]

/-- The type of the probe input: `List Fn`. -/
def inputTy : Ty := .adt s!"{pre}.List" [T "Fn"]

/-! ## Helpers -/

def ms (t0 t1 : Nat) : Nat := t1 - t0

def at? (j : J) : List String → Option J
  | [] => some j
  | k :: ks => (j.get? k).bind fun x => at? x ks

def str? (j : J) (path : List String) : Option String :=
  match at? j path with | some (.str s) => some s | _ => none

def num? (j : J) (path : List String) : Option Nat :=
  match at? j path with | some (.num n) => some n.toNat | _ => none

def req (id : Nat) (method : String) (params : J) : String :=
  (J.obj [("jsonrpc", .str "2.0"), ("id", .num id), ("method", .str method), ("params", params)]).render

def resultOf (resp : String) : J :=
  match parse resp with
  | .ok j => (j.get? "result").getD j
  | .error _ => .null

def cut (s : String) (n : Nat) : String := String.ofList (s.toList.take n)

def rate (n msT : Nat) : String :=
  if msT == 0 then "inf" else toString ((n * 1000) / msT)

/-- Least squares of `y ≈ a * x1 + b * x2` (no intercept) over `(x1, x2, y)` points: `(a, b, R²)`. -/
def fitTwo (pts : Array (Nat × Nat × Nat)) : Float × Float × Float := Id.run do
  let mut s11 : Float := 0
  let mut s12 : Float := 0
  let mut s22 : Float := 0
  let mut b1 : Float := 0
  let mut b2 : Float := 0
  let mut sy : Float := 0
  for (x1, x2, y) in pts do
    let p := x1.toFloat
    let q := x2.toFloat
    let c := y.toFloat
    s11 := s11 + p * p
    s12 := s12 + p * q
    s22 := s22 + q * q
    b1 := b1 + p * c
    b2 := b2 + q * c
    sy := sy + c
  let det := s11 * s22 - s12 * s12
  let a := (b1 * s22 - b2 * s12) / det
  let b := (s11 * b2 - s12 * b1) / det
  let ybar := sy / (max 1 pts.size).toFloat
  let mut ssRes : Float := 0
  let mut ssTot : Float := 0
  for (x1, x2, y) in pts do
    let c := y.toFloat
    let r := c - a * x1.toFloat - b * x2.toFloat
    ssRes := ssRes + r * r
    ssTot := ssTot + (c - ybar) * (c - ybar)
  return (a, b, 1 - ssRes / ssTot)

/-! ## gcc as a tool object (as in `NoemaTests/GccTest.lean`) -/

def M : String := "C:/ProgramData/mingw64/mingw64"
def V : String := "x86_64-w64-mingw32/13.2.0"
def G : String := s!"{M}/lib/gcc/{V}"
def TT : String := s!"{M}/x86_64-w64-mingw32"

def provision (D : String) : IO Unit := do
  if ← System.FilePath.pathExists s!"{D}/ready" then return
  IO.FS.createDirAll s!"{D}/gcc"
  IO.FS.createDirAll s!"{D}/mingw/lib"
  for (src, dst) in [(s!"{G}/include", s!"{D}/gcc/include"), (s!"{G}/include-fixed", s!"{D}/gcc/include-fixed"),
                     (s!"{TT}/include", s!"{D}/mingw/include")] do
    let o ← IO.Process.output { cmd := "robocopy", args := #[src, dst, "/E", "/NFL", "/NDL", "/NJH", "/NJS", "/NP"] }
    unless o.exitCode < 8 do throw (IO.userError s!"robocopy failed: {o.stdout}")
  for f in ["crtbegin.o", "crtend.o", "libgcc.a", "libgcc_eh.a"] do
    IO.FS.writeBinFile s!"{D}/gcc/{f}" (← IO.FS.readBinFile s!"{G}/{f}")
  for f in ["crt2.o", "libmingw32.a", "libmoldname.a", "libmingwex.a", "libmsvcrt.a", "libkernel32.a",
            "libpthread.a", "libadvapi32.a", "libshell32.a", "libuser32.a", "libiconv.a"] do
    IO.FS.writeBinFile s!"{D}/mingw/lib/{f}" (← IO.FS.readBinFile s!"{TT}/lib/{f}")
  IO.FS.writeFile s!"{D}/ready" "ok"

/-- The documented flag set (design note §4.2). -/
def cflags : List String := Codegen.C.flags

def gccArgsF (flags : List String) (D : String) (compileOnly : Bool) (nIn : Nat) : List (List ArgPiece) :=
  (flags ++ ["-fno-use-linker-plugin", "-Wl,--no-insert-timestamp", "-nostdinc"]).map (fun s => [ArgPiece.lit s]) ++
  [[.lit "-isystem", .lit s!"{D}/gcc/include"], [.lit "-isystem", .lit s!"{D}/gcc/include-fixed"],
   [.lit "-isystem", .lit s!"{D}/mingw/include"], [.lit "-B", .lit s!"{D}/gcc/"], [.lit "-B", .lit s!"{D}/mingw/lib/"],
   [.lit "-L", .lit s!"{D}/gcc"], [.lit "-L", .lit s!"{D}/mingw/lib"]] ++
  (if compileOnly then [[ArgPiece.lit "-c"]] else []) ++
  List.replicate nIn [ArgPiece.inPath] ++ [[.lit "-o"], [.outPath]]

def gccArgs (D : String) (compileOnly : Bool) (nIn : Nat) : List (List ArgPiece) := gccArgsF cflags D compileOnly nIn

/-- The flag set of the whole-valley build (WG-6270): the documented set plus `-fno-math-errno`,
which keeps `sqrt` an `sqrtsd` on every path (nyn lowers it to `llvm.sqrt`, which sets no errno). -/
def valleyFlags : List String := Codegen.C.flagsWith ["-fno-math-errno"]

def mkGcc (D sha : String) (compileOnly : Bool) (nIn : Nat) (kids : List (String × String)) : ToolDecl :=
  { name := if compileOnly then "mingw-gcc-c" else "mingw-gcc-link", sha256 := sha, paths := [s!"{M}/bin/gcc.exe"],
    args := gccArgs D compileOnly nIn, inputs := ["in"], outputs := ["out"], env := [],
    readRoots := [D], staged := [],
    limits := ⟨2048, 120000, 120000, 64 * 1024 * 1024⟩, maxProcs := 4, children := kids }

def hashOf (p : String) : IO String := do pure (ToolRun.sha256Hex (← IO.FS.readBinFile p))

def toolRunReq (id : Nat) (tool : String) (vals : List String) (ins : List (String × String)) : String :=
  req id "tool.run" (.obj [("tool", .str tool), ("values", .arr (vals.map .str)),
    ("inputs", .obj (ins.map fun (n, t) => (n, J.str t))),
    ("grants", .arr [.obj [("kind", .str "host.tool.run"), ("scope", .obj [("path", .str tool)])]])])

def outBlob (r : J) : Option String :=
  match r.get? "outputs" with
  | some (.arr (o :: _)) => str? o ["blob"]
  | _ => none

/-! ## Reference values for the harness (Noema reference machine, kernel primitives) -/

/-- `10^k` by `k` multiplications on the reference machine: `u64` wrapping, or IEEE binary64 /
binary32 round-to-nearest (`Noema.Core.Num` softfloat), as a bit pattern. -/
def refPow (w : String) (k : Nat) : Option Nat :=
  let (one, ten, p) : Lit × Lit × Prim := match w with
    | "u64" => (.u64 1, .u64 10, .iBin .mul .u64)
    | "f64" => (.f64 0x3FF0000000000000, .f64 0x4024000000000000, .fBin .mul .f64)
    | _ => (.f32 0x3F800000, .f32 0x41200000, .fBin .mul .f32)
  let e := (List.range k).foldl (fun acc _ => Noema.Expr.prim p [acc, .lit ten]) (.lit one)
  let P : Program := { type? := fun _ => none, eff? := fun _ => none, def? := fun _ => none }
  match (Noema.run P 100000 (Noema.Config.start e)).1 with
  | .value (.lit (.u64 v)) => some v.toNat
  | .value (.lit (.f64 v)) => some v.toNat
  | .value (.lit (.f32 v)) => some v.toNat
  | _ => none

/-! ## Whole-valley build in the sandbox (WG-6270) -/

/-- The whole-valley tool object (WG-6270): the pinned gcc, the valley flag set, raised limits. -/
def valleyTool (D sha : String) (kids : List (String × String)) : ToolDecl :=
  { name := "mingw-gcc-valley", sha256 := sha, paths := [s!"{M}/bin/gcc.exe"],
    args := gccArgsF valleyFlags D true 1, inputs := ["in"], outputs := ["out"], env := [],
    readRoots := [D], staged := [],
    limits := ⟨8192, 900000, 900000, 256 * 1024 * 1024⟩, maxProcs := 4, children := kids }

def flagText (j : J) (path : List String) : String :=
  match at? j path with
  | some (.bool b) => toString b
  | _ => "?"

/-- Compiles the whole valley's C with the pinned gcc as a tool object in the sandbox, with the
raised limits of `tool.gcc-valley` (the sandbox's defaults are 256 MiB, 5 s CPU and 10 s wall;
the limits here are 8 GiB, 900 s CPU and 900 s wall over the whole process tree, 256 MiB output).
Writes `out/cemit/valley.o` and reports the wall time of the `tool.run` call and the outcome. -/
def valleyGcc (repo : System.FilePath) (out : System.FilePath) (c : String) : IO UInt32 := do
  let D := (out / "mingw-data").toString.replace "\\" "/"
  provision D
  let libexec := s!"{M}/libexec/gcc/{V}"
  let kidPaths := [s!"{M}/bin/libwinpthread-1.dll", s!"{libexec}/cc1.exe", s!"{libexec}/collect2.exe",
    s!"{M}/bin/libwinpthread-1.dll>{libexec}/libwinpthread-1.dll", s!"{TT}/bin/as.exe", s!"{TT}/bin/ld.exe"]
  let mut kids : List (String × String) := []
  for p in kidPaths do kids := kids ++ [(p, ← hashOf ((p.splitOn ">").headD p))]
  let sha ← hashOf s!"{M}/bin/gcc.exe"
  let tool := valleyTool D sha kids
  let permit : Authority.Policy := [⟨.toolRun, .any⟩]
  let hooks : Rpc.Hooks := { shell := [("tool.run", "", fun (sv : Server) (j : J) => Exec.toolRun repo sv permit j)] }
  let st0 : Server := { Server.init with api := { Server.init.api with permitted := permit } }
  let tcommit := req 1 "txn.commit" (.obj [("message", .str "WG-6270: pinned MinGW gcc tool object, raised limits, whole valley"),
    ("ops", .arr [J.obj [("put", .arr [.str "tool.gcc-valley", encObject (.tool tool)])]])])
  let (st1, tr) ← Rpc.step hooks st0 tcommit
  if (parse tr |>.toOption |>.bind (·.get? "error")).isSome then
    IO.println s!"valley gcc: tool object commit failed: {cut tr 300}"
    return 1
  let t0 ← IO.monoMsNow
  let (_, gr) ← Rpc.step hooks st1 (toolRunReq 2 "tool.gcc-valley" ["in/valley.c", "out/valley.o"] [("in/valley.c", c)])
  let t1 ← IO.monoMsNow
  let gj := resultOf gr
  let okC := str? gj ["outcome"] == some "ran" && num? gj ["exitCode"] == some 0 && (outBlob gj).isSome
  IO.println s!"valley gcc -O2 in the sandbox: {if okC then "OK" else "FAILED"} wall={t1 - t0} ms, exit={(num? gj ["exitCode"]).getD 999}, cpuLimitHit={flagText gj ["limits", "cpu"]}, memoryLimitHit={flagText gj ["limits", "memory"]}, timedOut={flagText gj ["limits", "timedOut"]}, maxProcs={(num? gj ["maxProcs"]).getD 0}, input={c.utf8ByteSize} bytes"
  IO.println s!"valley gcc stderr: {cut ((str? gj ["stderr"]).getD (cut gr 600)) 4000}"
  if let some b := outBlob gj then
    IO.FS.writeBinFile (out / "valley.o") (← IO.FS.readBinFile b)
    let sz ← (out / "valley.o").metadata
    IO.println s!"valley.o: {sz.byteSize} bytes"
  pure (if okC then 0 else 1)

/-! ## Main -/

structure Cfg where
  nmir : String := defaultNmir
  skipRef : Bool := false
  skipNative : Bool := false
  only : Option Nat := none
  repeat_ : Nat := 1
  all : Bool := false
  perFn : Bool := false
  values : Bool := false
  valley : Bool := false
  gccValley : Bool := false
  /-- WG-6285: write the valley's value object as hex text to this file, and stop -/
  valleyHex : Option String := none
  genProfile : Bool := false
  /-- native entries to build and run (suffixes `input`, `lower`, `print`, `emit`, `linear`); empty: all -/
  nativeEntries : List String := []

def parseArgs : List String → Cfg → Cfg
  | "--gen-profile" :: r, c => parseArgs r { c with genProfile := true }
  | "--nmir" :: f :: r, c => parseArgs r { c with nmir := f }
  | "--native-entries" :: l :: r, c => parseArgs r { c with nativeEntries := l.splitOn "," }
  | "--skip-ref" :: r, c => parseArgs r { c with skipRef := true }
  | "--skip-native" :: r, c => parseArgs r { c with skipNative := true }
  | "--only" :: n :: r, c => parseArgs r { c with only := n.toNat? }
  | "--repeat" :: n :: r, c => parseArgs r { c with repeat_ := n.toNat?.getD 1 }
  | "--all" :: r, c => parseArgs r { c with all := true }
  | "--per-fn" :: r, c => parseArgs r { c with perFn := true }
  | "--values" :: r, c => parseArgs r { c with values := true }
  | "--valley-values" :: r, c => parseArgs r { c with valley := true }
  | "--gcc-valley" :: r, c => parseArgs r { c with gccValley := true }
  | "--valley-hex" :: f :: r, c => parseArgs r { c with valleyHex := some f }
  | _ :: r, c => parseArgs r c
  | [], c => c

/-- One reference-machine run, kept out of line so its timing brackets exactly the run.  It runs on
the liveness-trimmed machine (`Noema.Compile.fastRun`, WG-6279), which `fastRun_eq` proves returns
`Noema.run`'s own outcome and step count: the reference machine's wall time grew with the size of
the data (every frame kept the whole environment alive, so byte buffers were copied on update). -/
@[noinline] def runRef (S : Snapshot) (e : Noema.Expr) : IO (Outcome × Nat) := do
  let r := Noema.Compile.fastRun S 100000000000 e
  pure r

def entryDef (name : String) (cod : Ty) (body : Noema.Expr) : ObjId × SemObject :=
  (name, .defn { params := 0, ty := .arrow .unit [] cod, body := .fn .unit [] cod body })

/-- Ingest the emitter into kernel objects. -/
def ingestEmitter : IO (Except String (List (ObjId × SemObject))) := do
  unsafe enableInitializersExecution
  initSearchPath (← findSysroot)
  let env ← importModules #[{ module := `NynPlugin.Lower }] {} (loadExts := true)
  let ctx : Core.Context := { fileName := "<cemit>", fileMap := default, maxHeartbeats := 0 }
  let consts := [`NynPlugin.emitC, `NynPlugin.lowerOnly, `NynPlugin.printOnly, `NynPlugin.emitCLinear,
    `NynPlugin.inputOnly]
  let (ing0, _) ← ((NoemaShell.Ingest.ingest consts).run').toIO ctx { env }
  let ing := ing0.pruneTo (consts.map NoemaShell.Ingest.irName)
  unless ing.unsupported.isEmpty do return .error s!"unsupported: {ing.unsupported.length} declarations"
  match Ingest.translate pre ing.decls with
  | .ok es => return .ok es
  | .error ds => return .error s!"translate: {ds.length} errors"

def putOp (id : ObjId) (o : SemObject) : J := J.obj [("put", .arr [.str id, encObject o])]

/-- WG-6285: the valley's MIR as the value object `--valley-values` commits (every function adapted
to `NynPlugin.Fn`, as one list), written as the hexadecimal text of its compact encoding, one line.
That text is the input line of the staged emitters (`scripts/cstage.sh fixpoint DIR HEX`). -/
def valleyHex (m : NM) (path : String) : IO UInt32 := do
  let mut fns : List NynPlugin.Fn := []
  let mut bad := 0
  for (f, k) in m.functions.toList.zipIdx do
    match toMir m k f with
    | .ok x => fns := x :: fns
    | .error _ => bad := bad + 1
  let enc := DataVal.encode (lstD (fns.reverse.map fnD))
  IO.FS.writeFile path (Noema.Persist.hexStr enc ++ "\n")
  IO.println s!"valley hex: {fns.length} functions ({bad} refused), {enc.length} bytes -> {path}"
  return 0

/-- WG-6261: inputs as committed value objects, supplied at run time. -/
def valuesMain (cfg : Cfg) (m : NM) (picked : List (NF × Nat)) (nInst : Nat) : IO UInt32 := do
  let repo ← IO.currentDir
  let out := repo / "out" / "cemit"
  let log (s : String) : IO Unit := do IO.println s; (← IO.getStdout).flush
  let permit : Authority.Policy := []
  let hooks : Rpc.Hooks := { shell :=
    [("compile.native", "", fun (sv : Server) (j : J) => Exec.compileNative repo sv permit j),
     ("exec.native", "", fun (sv : Server) (j : J) => Exec.execNative repo sv permit j)] }
  let ti0 ← IO.monoMsNow
  let emitter ← match ← ingestEmitter with
    | .ok es => pure es
    | .error e => do log e; return 1
  let ti1 ← IO.monoMsNow
  log s!"ingest: {emitter.length} objects in {ms ti0 ti1} ms"
  let st0 : Server := { Server.init with api := { Server.init.api with permitted := permit } }
  let c0 := req 1 "txn.commit" (.obj [("message", .str "WG-6261: MIR -> C emitter"),
    ("ops", .arr (emitter.map fun (id, o) => putOp id o))])
  let tc0 ← IO.monoMsNow
  let (st, cr0) ← Rpc.step hooks st0 c0
  let tc1 ← IO.monoMsNow
  log s!"txn.commit emitter only ({emitter.length} objects, {c0.utf8ByteSize} bytes of JSON): {ms tc0 tc1} ms -> {cut cr0 160}"
  if cfg.valley then
    -- the whole valley as one value object
    let a0 ← IO.monoMsNow
    let mut okFns : List NynPlugin.Fn := []
    let mut bad := 0
    let mut inst := 0
    for (f, k) in m.functions.toList.zipIdx do
      match toMir m k f with
      | .ok x => okFns := x :: okFns; inst := inst + f.instructions.size
      | .error _ => bad := bad + 1
    let fns := okFns.reverse
    let a1 ← IO.monoMsNow
    let v := lstD (fns.map fnD)
    let a2 ← IO.monoMsNow
    let enc := DataVal.encode v
    let a3 ← IO.monoMsNow
    log s!"valley: {fns.length} functions ({bad} refused), {inst} instructions; adapter {ms a0 a1} ms, data value {v.size} nodes built in {ms a1 a2} ms, compact encoding {enc.length} bytes in {ms a2 a3} ms ({(enc.length * 100) / (max 1 inst) / 100}.{((enc.length * 100) / (max 1 inst)) % 100} bytes/instruction), constructor table {(DataVal.table v).length} entries"
    let obj : SemObject := .value ⟨inputTy, v⟩
    let hx := Noema.Persist.hexStr enc
    log s!"valley: hex text {hx.length} characters"
    let oj := encObject obj
    log s!"valley: object JSON built ({(match oj.get? "value" with | some j => (j.get? "hex").isSome | none => false)})"
    let line := req 2 "txn.commit" (.obj [("message", .str "WG-6261: the valley's MIR as one value object"),
      ("ops", .arr [putOp "valley.mir" obj])])
    let a4 ← IO.monoMsNow
    log s!"valley: commit request {line.utf8ByteSize} bytes of JSON (built in {ms a3 a4} ms)"
    IO.FS.writeFile (out / "valley-commit.jsonl") (line ++ "\n")
    -- where the commit's time goes: JSON parsing and object decoding, measured separately
    let p0 ← IO.monoMsNow
    let parsed := parse line
    let ok1 := parsed.isOk
    let p1 ← IO.monoMsNow
    let dec := (Api.decObject oj).toOption
    let ok2 := dec.isSome
    let p2 ← IO.monoMsNow
    let same := dec == some obj
    let p3 ← IO.monoMsNow
    log s!"valley: JSON parse {ms p0 p1} ms ({ok1}); object decode from JSON {ms p1 p2} ms ({ok2}); equal to the original {same} ({ms p2 p3} ms)"
    let a4 ← IO.monoMsNow
    let (st2, cr) ← Rpc.step hooks st line
    let a5 ← IO.monoMsNow
    log s!"valley: txn.commit {ms a4 a5} ms -> {cut cr 200}"
    let some rv := (revOf st2.api (.obj [])).toOption | do log "no head"; return 1
    match rv.snapshot.get? "valley.mir" with
    | some o =>
      let row := Noema.Persist.objRow o
      log s!"valley: stored object: canonical encoding {(Canon.encObject o).length} bytes; persisted row (hex) {row.bytes.length} characters; equal to the committed value: {o == obj}"
    | none => log "valley: object missing after commit"
    return 0
  -- the probe functions as one value object
  let fns ← picked.mapM fun (f, k) => match toMir m k f with
    | .ok x => pure x
    | .error e => throw (IO.userError s!"adapter: {f.symbol}: {e}")
  let cLean := NynPlugin.emitC fns
  let v := lstD (fns.map fnD)
  let enc := DataVal.encode v
  let line := req 2 "txn.commit" (.obj [("message", .str "WG-6261: probe input as a value object"),
    ("ops", .arr [putOp "cemit.input" (.value ⟨inputTy, v⟩)])])
  IO.FS.writeFile (out / "values-commit.jsonl") (c0 ++ "\n" ++ line ++ "\n")
  let tv0 ← IO.monoMsNow
  let (st, cr) ← Rpc.step hooks st line
  let tv1 ← IO.monoMsNow
  log s!"probe input: {fns.length} functions, {nInst} instructions, {v.size} nodes; compact encoding {enc.length} bytes; commit request {line.utf8ByteSize} bytes of JSON; txn.commit {ms tv0 tv1} ms -> {cut cr 160}"
  -- expr.eval with a value-object argument (API path)
  let ev := req 3 "expr.eval" (.obj [("expr", Api.encExpr (.ref s!"{pre}.NynPlugin.inputOnly" [])),
    ("arg", .obj [("value", .str "cemit.input")]), ("fuel", .num 100000000)])
  let (_, er) ← Rpc.step hooks st ev
  log s!"expr.eval inputOnly with arg value=cemit.input: {cut er 300}"
  -- a mistyped argument is refused
  let bad := req 4 "expr.eval" (.obj [("expr", Api.encExpr (.ref s!"{pre}.NynPlugin.inputOnly" [])),
    ("arg", .obj [("ty", Api.encTy (.adt s!"{pre}.List" [T "Fn"])), ("hex", .str (Noema.Persist.hexStr (DataVal.encode (lstD [natD 1]))))])])
  let (_, br) ← Rpc.step hooks st bad
  log s!"expr.eval with a mistyped inline argument: {cut br 200}"
  -- the full emitter on the reference machine, from the same configuration `expr.eval` uses
  -- (`applyConfig`), driven by the tail-recursive `Noema.run` (the drive loop's stack depth is WG-6263)
  if !cfg.skipRef then
    let some rv := (revOf st.api (.obj [])).toOption | do log "no head"; return 1
    let r0 ← IO.monoMsNow
    let (o, steps) := Noema.run rv.snapshot.toProgram 100000000000
      (applyConfig (.ref s!"{pre}.NynPlugin.emitC" []) v.toValue)
    let r1 ← IO.monoMsNow
    let res := match o with
      | .value (.lit (.str c)) => s!"agrees-with-compiled-Lean={c == cLean} ({c.utf8ByteSize} bytes)"
      | _ => "unexpected outcome"
    log s!"reference machine, emitC applied to the value object: {ms r0 r1} ms, {steps} steps, {res}"
  -- native: the emitter is built without the input; the input arrives on stdin at run time
  if !cfg.skipNative then
    match ← (NativeBuild.ensureRuntime repo).run with
    | .error f => do log s!"runtime: {f.render}"; return 1
    | .ok () => pure ()
    let n0 ← IO.monoMsNow
    let (_, cresp) ← Rpc.step hooks st (req 5 "compile.native" (.obj [("entry", .str s!"{pre}.NynPlugin.emitC")]))
    let n1 ← IO.monoMsNow
    let cj := resultOf cresp
    log s!"compile.native emitC (input supplied at run time): {ms n0 n1} ms, cached={(at? cj ["cached"]).map (·.render) |>.getD "?"}, artifact={(str? cj ["artifact"]).getD (cut cresp 400)}"
    match str? cj ["exe"] with
    | none => pure ()
    | some exe =>
      let src ← IO.FS.readFile ((System.FilePath.mk exe).parent.getD "." / "Main.lean")
      log s!"  generated Lean module: {src.utf8ByteSize} bytes"
    for (label, input) in [("value object cemit.input", J.obj [("value", .str "cemit.input")]),
        ("inline, first 3 functions", J.obj [("ty", Api.encTy inputTy), ("hex", .str (Noema.Persist.hexStr (DataVal.encode (lstD ((fns.take 3).map fnD)))))])] do
      let x0 ← IO.monoMsNow
      let (_, xr) ← Rpc.step hooks st (req 6 "exec.native" (.obj [("entry", .str s!"{pre}.NynPlugin.emitC"), ("input", input)]))
      let x1 ← IO.monoMsNow
      let xj := resultOf xr
      let agree := match at? xj ["outcome", "value"] with
        | some (.obj [("str", .str c)]) =>
          s!"agrees-with-compiled-Lean={c == NynPlugin.emitC (if label.startsWith "inline" then fns.take 3 else fns)} ({c.utf8ByteSize} bytes)"
        | _ => s!"outcome={cut xr 400}"
      log s!"exec.native emitC, input {label}: {ms x0 x1} ms (build cached + run), artifact={(str? xj ["artifact"]).getD "?"}, {agree}"
  return 0

def main (args : List String) : IO UInt32 := do
  let cfg := parseArgs args {}
  let repo ← IO.currentDir
  let out := repo / "out" / "cemit"
  IO.FS.createDirAll out
  let log (s : String) : IO Unit := do IO.println s; (← IO.getStdout).flush
  -- 1. decode
  let t0 ← IO.monoMsNow
  let bytes ← IO.FS.readBinFile cfg.nmir
  let m ← match NynPlugin.NMIR.decode bytes with
    | .ok m => pure m
    | .error e => throw (IO.userError s!"NMIR decode: {e}")
  let t1 ← IO.monoMsNow
  log s!"decode: {m.functions.size} functions, {m.counts.instructions} instructions in {ms t0 t1} ms"
  let names := match cfg.only with | some n => probeNames.take n | none => probeNames
  let picked := names.filterMap fun n => (m.functions.toList.zipIdx.find? (·.1.symbol == n))
  let nInst := picked.foldl (fun a (f, _) => a + f.instructions.size) 0
  log s!"probe set: {picked.length} functions, {nInst} NMIR instructions"
  if let some path := cfg.valleyHex then return ← valleyHex m path
  if cfg.values || cfg.valley then return ← valuesMain cfg m picked nInst
  if cfg.all then
    -- whole-module coverage and the compiled-Lean ceiling at full scale (no store, no backend)
    let a0 ← IO.monoMsNow
    let mut okFns : List NynPlugin.Fn := []
    let mut bad := 0
    for (f, k) in m.functions.toList.zipIdx do
      match toMir m k f with
      | .ok x => okFns := x :: okFns
      | .error _ => bad := bad + 1
    let fnsAll := okFns.reverse
    let a1 ← IO.monoMsNow
    let c := NynPlugin.emitC fnsAll
    let a2 ← IO.monoMsNow
    IO.FS.writeFile (out / "valley.c") c
    let refusedFns := fnsAll.filter fun f => ((NynPlugin.emitC [f]).splitOn "ECG_REFUSED_OPCODE_").length > 1
    let ops := (c.splitOn "ECG_REFUSED_OPCODE_").drop 1 |>.map (fun s => (s.takeWhile Char.isDigit).toString)
    let hist := ops.foldl (fun (acc : List (String × Nat)) o =>
      match acc.find? (·.1 == o) with
      | some _ => acc.map fun (k, n) => if k == o then (k, n + 1) else (k, n)
      | none => acc ++ [(o, 1)]) []
    log s!"all: adapter {fnsAll.length} ok / {bad} refused in {ms a0 a1} ms; compiled-Lean emitC {m.counts.instructions} inst -> {c.utf8ByteSize} bytes in {ms a1 a2} ms ({rate m.counts.instructions (ms a1 a2)} inst/s)"
    log s!"all: functions containing a refused opcode: {refusedFns.length}; refused instruction sites by opcode: {hist}"
    -- the target contract (WG-6497): the whole valley module has no refusal under the C target's table
    let c0 ← IO.monoMsNow
    let contract := Codegen.C.check (NynPlugin.loweredModule fnsAll)
    log s!"all: C target contract: {contract.length} refusals over the whole valley module in {ms c0 (← IO.monoMsNow)} ms{if contract.isEmpty then "" else ": " ++ (contract.take 5).foldl (fun a r => a ++ r.text ++ "; ") ""}"
    let fl := m.functions.toList
    let sumIR := fl.foldl (fun acc f => acc + f.instructions.size * f.registers.size) 0
    let maxF := fl.foldl (fun acc f => if f.instructions.size > acc.1 then (f.instructions.size, f.registers.size) else acc) (0, 0)
    let probeIR := picked.foldl (fun acc (f, _) => acc + f.instructions.size * f.registers.size) 0
    log s!"all: sum(inst*regs) valley={sumIR} probe={probeIR}; largest function inst={maxF.1} regs={maxF.2}"
    if cfg.gccValley then return ← valleyGcc repo out c
    return 0
  -- 2. adapter
  let t2 ← IO.monoMsNow
  let fns ← picked.mapM fun (f, k) => match toMir m k f with
    | .ok x => pure x
    | .error e => throw (IO.userError s!"adapter: {f.symbol}: {e}")
  let fnExprs := fns.map fnE
  let t3 ← IO.monoMsNow
  log s!"adapter (NMIR -> NynPlugin.Fn -> Noema expressions): {ms t2 t3} ms"
  -- 4a. compiled Lean, same source
  let tl0 ← IO.monoMsNow
  let mut cLean := ""
  for _ in [0:cfg.repeat_] do cLean := NynPlugin.emitC fns
  let tl1 ← IO.monoMsNow
  let leanMs := (tl1 - tl0) / cfg.repeat_
  log s!"compiled Lean: {cLean.utf8ByteSize} bytes of C in {leanMs} ms ({rate nInst leanMs} inst/s)"
  IO.FS.writeFile (out / "probe.c") cLean
  -- 3. ingest and commit
  let ti0 ← IO.monoMsNow
  unsafe enableInitializersExecution
  initSearchPath (← findSysroot)
  let env ← importModules #[{ module := `NynPlugin.Lower }] {} (loadExts := true)
  let ctx : Core.Context := { fileName := "<cemit>", fileMap := default, maxHeartbeats := 0 }
  let consts := [`NynPlugin.emitC, `NynPlugin.lowerOnly, `NynPlugin.printOnly, `NynPlugin.emitCLinear,
    `NynPlugin.inputOnly]
  let (ing0, _) ← ((NoemaShell.Ingest.ingest consts).run').toIO ctx { env }
  let ing := ing0.pruneTo (consts.map NoemaShell.Ingest.irName)
  unless ing.unsupported.isEmpty do
    for u in ing.unsupported do log s!"unsupported: {u.name}: {u.head}: {u.reason}"
    return 1
  let entries ← match Ingest.translate pre ing.decls with
    | .ok es => pure es
    | .error ds =>
      for d in ds do log s!"translate: {d.decl}: {d.msg}"
      return 1
  let ti1 ← IO.monoMsNow
  let nTypes := entries.filter (fun (_, o) => match o with | .type _ => true | _ => false)
  log s!"ingest: {entries.length} objects ({nTypes.length} types) in {ms ti0 ti1} ms"
  let fnTy := T "Fn"
  let inputDefs : List (ObjId × SemObject) := fnExprs.zipIdx.map fun (e, i) =>
    (s!"cemit.input.f{i}", .defn { params := 0, ty := fnTy, body := e })
  let inputList := lstE fnTy ((List.range fnExprs.length).map fun i => .ref s!"cemit.input.f{i}" [])
  let inputs := inputDefs ++ [("cemit.input", .defn { params := 0, ty := .adt s!"{pre}.List" [fnTy], body := inputList })]
  let call (d : String) : Noema.Expr := .app (.ref s!"{pre}.NynPlugin.{d}" []) (.ref "cemit.input" [])
  let entriesMain := [entryDef "cemit.main.emit" .str (call "emitC"), entryDef "cemit.main.lower" .int (call "lowerOnly"),
    entryDef "cemit.main.print" .int (call "printOnly"), entryDef "cemit.main.linear" .str (call "emitCLinear"),
    entryDef "cemit.main.input" .int (call "inputOnly")]
  let all := entries ++ inputs ++ entriesMain
  let commitLine := req 1 "txn.commit" (.obj [("message", .str "WG-6252: MIR -> C emitter slice and probe inputs"),
    ("ops", .arr (all.map fun (id, o) => J.obj [("put", .arr [.str id, encObject o])]))])
  IO.FS.writeFile (out / "commit.jsonl") (commitLine ++ "\n")
  let permit : Authority.Policy := [⟨.toolRun, .any⟩]
  let hooks : Rpc.Hooks := { shell :=
    [("tool.run", "", fun (sv : Server) (j : J) => Exec.toolRun repo sv permit j),
     ("compile.native", "", fun (sv : Server) (j : J) => Exec.compileNative repo sv permit j),
     ("exec.native", "", fun (sv : Server) (j : J) => Exec.execNative repo sv permit j)] }
  let st0 : Server := { Server.init with api := { Server.init.api with permitted := permit } }
  let tc0 ← IO.monoMsNow
  let (st, cr) ← Rpc.step hooks st0 commitLine
  let tc1 ← IO.monoMsNow
  let crj := resultOf cr
  log s!"txn.commit ({all.length} objects, {commitLine.utf8ByteSize} bytes of JSON): {ms tc0 tc1} ms -> {cut cr 300}"
  if (parse cr |>.toOption |>.bind (·.get? "error")).isSome then return 1
  let _ := crj
  -- 4b. reference machine on the committed revision.  `Noema.run` (tail recursive) is used
  -- directly: the API's `expr.eval` drives the machine with `Noema.Sim.driveCore`, which recurses
  -- once per step and overflows the stack on runs of this length (design note, verdict).
  let mut summary : List String := [s!"functions={picked.length} instructions={nInst} cBytes={cLean.utf8ByteSize} leanMs={leanMs}"]
  if !cfg.skipRef then
    let S ← match revOf st.api (.obj []) with
      | .ok rv => pure rv.snapshot
      | .error _ => throw (IO.userError "no head revision")
    if cfg.perFn then
      -- reference-machine steps of lowering one function at a time, against its shape
      let mut pts : Array (Nat × Nat × Nat) := #[]
      let mut lowSteps := 0
      let mut lowMs := 0
      for ((f, _), i) in picked.zipIdx do
        let one := lstE fnTy [.ref s!"cemit.input.f{i}" []]
        let (_, sIn) ← runRef S (.app (.ref s!"{pre}.NynPlugin.inputOnly" []) one)
        let l0 ← IO.monoMsNow
        let (_, sLo) ← runRef S (.app (.ref s!"{pre}.NynPlugin.lowerOnly" []) one)
        let l1 ← IO.monoMsNow
        let (_, sPr) ← runRef S (.app (.ref s!"{pre}.NynPlugin.printOnly" []) one)
        log s!"perfn {f.symbol} inst={f.instructions.size} regs={f.registers.size} blocks={f.blocks.size} input={sIn} lower={sLo - sIn} print={sPr - sLo} lowerPerInst={(sLo - sIn) / (max 1 f.instructions.size)}"
        pts := pts.push (f.instructions.size, f.instructions.size * f.registers.size, sLo - sIn)
        lowSteps := lowSteps + (sLo - sIn)
        lowMs := lowMs + (l1 - l0)
      -- least squares of lowering steps = a * inst + b * inst*regs (no intercept), and its R^2
      let (fa, fb, fr2) := fitTwo pts
      log s!"fit over {pts.size} functions: lower steps = {fa} * inst + {fb} * inst*regs (R^2 {fr2}); steps per instruction {fa} + {fb} * regs"
      -- the whole valley at the same fit: sums over every function of the module
      let vInst := m.functions.foldl (fun acc f => acc + f.instructions.size) 0
      let vIR := m.functions.foldl (fun acc f => acc + f.instructions.size * f.registers.size) 0
      let vSteps := fa * vInst.toFloat + fb * vIR.toFloat
      let stepsPerMs := (lowSteps.toFloat) / (max 1 lowMs).toFloat
      log s!"projection, whole valley ({m.functions.size} functions, sum inst={vInst}, sum inst*regs={vIR}): lowering {vSteps} reference steps, {vSteps / (max 1 vInst).toFloat} steps per instruction; at the measured lower-only rate ({stepsPerMs} steps/ms over this loop): {vSteps / (max 1 stepsPerMs) / 1000} s"
    for (entry, label) in [("cemit.main.input", "input only"), ("cemit.main.lower", "lower only"),
                           ("cemit.main.print", "lower+print (rope)"), ("cemit.main.emit", "full (render)"),
                           ("cemit.main.linear", "full (linear render)")] do
      let e : Noema.Expr := .app (.ref entry []) (.lit .unit)
      let r0 ← IO.monoMsNow
      let (o, steps) ← runRef S e
      let r1 ← IO.monoMsNow
      let res := match o with
        | .value (.lit (.str s)) => s!"agrees-with-compiled-Lean={s == cLean} ({s.utf8ByteSize} bytes)"
        | .value (.lit (.int n)) => s!"value={n}"
        | .failed m => s!"failed: {m}"
        | .stuck w => s!"stuck: {w}"
        | .exhausted _ => "out of fuel"
        | _ => "other outcome"
      log s!"reference machine [{label}]: {ms r0 r1} ms, {steps} steps ({rate nInst (ms r0 r1)} inst/s, {rate steps (ms r0 r1)} steps/s) {res}"
      summary := summary ++ [s!"ref[{label}] ms={ms r0 r1} steps={steps}"]
  -- 4c0 (WG-6262). Stage timings of native generation for one entry, no build.
  if cfg.genProfile then
    let entry := s!"{pre}.NynPlugin.emitC"
    let p0 ← IO.monoMsNow
    match ← Exec.prepare st permit (.obj [("entry", .str entry)]) with
    | .error e => log s!"prepare failed: {e.2.1}"
    | .ok (prog, man, rv, _, _) =>
      let p1 ← IO.monoMsNow
      let nCon := (prog.funs.flatMap (fun f => Noema.Backend.conSitesE f.body)).length
      log s!"prepare: {ms p0 p1} ms; funs={prog.funs.length} globals={prog.globals.length} con sites in funs={nCon}"
      let tys := Noema.Backend.snapshotTypes rv.snapshot prog
      let p2 ← IO.monoMsNow
      log s!"snapshotTypes: {ms p1 p2} ms; globals with types={tys.globals.length} ctors={tys.ctors.length}"
      let gi0 := Noema.Backend.GenInfo.of prog tys
      let p3 ← IO.monoMsNow
      log s!"GenInfo.of: {ms p2 p3} ms; chains={gi0.chains.size}"
      let pu := Noema.Backend.pureFunctions prog gi0
      let p4 ← IO.monoMsNow
      log s!"pureFunctions: {ms p3 p4} ms; pure={(pu.filter id).size} of {pu.size}"
      let src := Noema.Backend.genLean prog man tys false
      let p5 ← IO.monoMsNow
      log s!"genLean: {ms p4 p5} ms; {src.utf8ByteSize} bytes"
      IO.FS.writeFile (out / "gen-emitC.lean") src
      let cnt (pat : String) : Nat := (src.splitOn pat).length - 1
      let statics := ["0", "1", "2", "3", "4", "n"].foldl (fun a n => a + cnt s!" | .c{n} ") 0
      log s!"case alternatives: {statics} with field locals; {cnt "(caseOn q"} cases with a dynamic fallback; dynamic-environment alternatives (List NV := fs) {cnt "List NV := fs"}; envGet reads {cnt "(envGet "}; constructor sites {cnt "(NV.c"}; string type ids {cnt "ncon \""}; type table {gi0.tys.size} ids"
    return 0
  -- 4c. native backend through the API
  if !cfg.skipNative then
    let mut nativeBest : List (String × Nat) := []
    let mut nativeStart : List (String × Nat) := []
    let mut nativeEval : List (String × Nat) := []
    for (entry, label) in [("cemit.main.input", "input only"), ("cemit.main.lower", "lower only"),
                           ("cemit.main.print", "lower+print (rope)"),
                           ("cemit.main.emit", "full (render)"), ("cemit.main.linear", "full (linear render)")] do
      if !(cfg.nativeEntries.isEmpty || cfg.nativeEntries.any (fun s => entry == s!"cemit.main.{s}")) then continue
      let n0 ← IO.monoMsNow
      let (_, cresp) ← Rpc.step hooks st (req 3 "compile.native" (.obj [("entry", .str entry)]))
      let n1 ← IO.monoMsNow
      let cj := resultOf cresp
      let exe? ← match str? cj ["exe"] with
        | some e => pure (some e)
        | none => do
          -- WG-6262: no patched fallback; a failed compile.native is reported as it is
          log s!"native [{label}]: compile.native failed after {ms n0 n1} ms: {cut cresp 300}"
          pure none
      match exe? with
      | none => log s!"native [{label}]: no executable"
      | some exe =>
        -- WG-6262: every native run goes through the sandbox, with a memory cap of 8 GiB and a wall limit.
        -- Seven runs; the reported time is the fastest (sandbox start-up is inside every run).
        let mut best := 1000000000
        let mut bestEval := 1000000000
        let mut bestOut := 1000000000
        let mut coldEval := 1000000000
        let mut o ← Sandbox.launch exe [] "" { memoryLimitBytes := 8 * 1024 * 1024 * 1024, cpuLimitMs := 60000, wallTimeoutMs := 120000 }
        for _ in [0:7] do
          let q0 ← IO.monoMsNow
          o ← Sandbox.launch exe [] "" { memoryLimitBytes := 8 * 1024 * 1024 * 1024, cpuLimitMs := 60000, wallTimeoutMs := 120000 }
          let q1 ← IO.monoMsNow
          best := min best (ms q0 q1)
        for _ in [0:7] do
          -- `--time`: seven evaluations per process, the first cold; all seven give the best
          let ot ← Sandbox.launch exe ["--time"] "" { memoryLimitBytes := 8 * 1024 * 1024 * 1024, cpuLimitMs := 60000, wallTimeoutMs := 120000 }
          let evs := (((((ot.stderr.splitOn "eval-us: ").getD 1 "").splitOn "\n").headD "").trimAscii.toString.splitOn " ").map
            (fun x => x.toNat?.getD 1000000000)
          bestEval := min bestEval (evs.foldl min 1000000000)
          coldEval := min coldEval (evs.headD 1000000000)
          let oc := ((((ot.stderr.splitOn "outcome-us: ").getD 1 "").splitOn "\n").headD "").trimAscii.toString.toNat?.getD 1000000000
          bestOut := min bestOut oc
        let r0 := 0
        let r1 := best
        nativeBest := nativeBest ++ [(entry, best)]
        nativeEval := nativeEval ++ [(entry, bestEval)]
        log s!"native [{label}]: in-process evaluation (microseconds): best of 49 {bestEval}, best cold (first of a process, 7 processes) {coldEval}; outcome encoding + printing: {bestOut}"
        -- start-up only: the same executable asked for its manifest (process creation, sandbox, runtime load)
        let mut bestStart := 1000000000
        for _ in [0:7] do
          let q0 ← IO.monoMsNow
          let _ ← Sandbox.launch exe ["--manifest"] "" { memoryLimitBytes := 8 * 1024 * 1024 * 1024, cpuLimitMs := 60000, wallTimeoutMs := 120000 }
          let q1 ← IO.monoMsNow
          bestStart := min bestStart (ms q0 q1)
        nativeStart := nativeStart ++ [(entry, bestStart)]
        let (_, outcome) := NativeRun.splitOutcome o.stdout
        let agree := if entry == "cemit.main.emit" || entry == "cemit.main.linear" then
            (match parse outcome with
             | .ok j => match at? j ["value"] with
               | some (.obj [("str", .str s)]) => s!" agrees-with-compiled-Lean={s == cLean}"
               | _ => s!" outcome={cut outcome 200}"
             | .error _ => s!" outcome={cut outcome 200}")
          else s!" outcome={cut outcome 200}"
        log s!"native [{label}]: compile {ms n0 n1} ms (cached={(at? cj ["cached"]).map (·.render) |>.getD "?"}), run {ms r0 r1} ms ({rate nInst (ms r0 r1)} inst/s), exe {exe}{agree}"
        summary := summary ++ [s!"native[{label}] compileMs={ms n0 n1} runMs={ms r0 r1} exe={exe}"]
    -- net rate: (best of seven sandboxed runs of the full program) - (best of seven sandboxed
    -- `--manifest` runs of the same executable: process creation, sandbox, runtime load, no program
    -- work).  The embedded input's decoding and the program's own evaluation both count as work.
    for (e, b) in nativeBest do
      if e == "cemit.main.emit" || e == "cemit.main.linear" then
        let st := (nativeStart.lookup e).getD 0
        log s!"native net [{e}], process wall clock: {b} ms - start-up {st} ms = {b - st} ms, {rate nInst (b - st)} MIR inst/s net ({nInst} inst)"
    -- in-process: the monotonic clock around the program's evaluation inside the sandboxed process
    -- (`--time`), so process creation, the sandbox, runtime start-up and module initialisation are
    -- outside it.  gross = full program; net = gross minus the input-only program's evaluation (the
    -- embedded input is handled by both).
    for (e, ev) in nativeEval do
      if e == "cemit.main.emit" || e == "cemit.main.linear" then
        let inp := (nativeEval.lookup "cemit.main.input").getD 0
        log s!"native in-process [{e}]: gross {ev} us = {(nInst * 1000000) / (max ev 1)} MIR inst/s; net of input-only ({inp} us): {ev - inp} us = {(nInst * 1000000) / (max (ev - inp) 1)} MIR inst/s ({nInst} inst)"
  -- 5. gcc in the sandbox
  let gccOk ← System.FilePath.pathExists s!"{M}/bin/gcc.exe"
  if gccOk then
    let D := (out / "mingw-data").toString.replace "\\" "/"
    provision D
    let libexec := s!"{M}/libexec/gcc/{V}"
    let kidPaths := [s!"{M}/bin/libwinpthread-1.dll", s!"{libexec}/cc1.exe", s!"{libexec}/collect2.exe",
      s!"{M}/bin/libwinpthread-1.dll>{libexec}/libwinpthread-1.dll", s!"{TT}/bin/as.exe", s!"{TT}/bin/ld.exe"]
    let mut kids : List (String × String) := []
    for p in kidPaths do kids := kids ++ [(p, ← hashOf ((p.splitOn ">").headD p))]
    let sha ← hashOf s!"{M}/bin/gcc.exe"
    let tools : List (String × ToolDecl) := [("tool.gcc-c", mkGcc D sha true 1 kids), ("tool.gcc-link2", mkGcc D sha false 2 kids)]
    let tcommit := req 4 "txn.commit" (.obj [("message", .str "WG-6252: pinned MinGW gcc tool objects"),
      ("ops", .arr (tools.map fun (id, d) => J.obj [("put", .arr [.str id, encObject (.tool d)])]))])
    let (st2, tr) ← Rpc.step hooks st tcommit
    log s!"tool objects commit: {cut tr 200}"
    let g0 ← IO.monoMsNow
    let (_, gr) ← Rpc.step hooks st2 (toolRunReq 5 "tool.gcc-c" ["in/probe.c", "out/probe.o"] [("in/probe.c", cLean)])
    let g1 ← IO.monoMsNow
    let gj := resultOf gr
    let okC := str? gj ["outcome"] == some "ran" && num? gj ["exitCode"] == some 0 && (outBlob gj).isSome
    log s!"gcc -c probe.c in the sandbox: {if okC then "OK" else "FAILED"} in {ms g0 g1} ms, exit={(num? gj ["exitCode"]).getD 999}"
    log s!"gcc stderr: {cut ((str? gj ["stderr"]).getD (cut gr 600)) 4000}"
    if let some b := outBlob gj then
      IO.FS.writeBinFile (out / "probe.o") (← IO.FS.readBinFile b)
    summary := summary ++ [s!"gcc ok={okC} ms={ms g0 g1}"]
    -- harness: the three pow10 functions (no runtime calls) emitted alone, linked with a C driver,
    -- run in the sandbox; every printed value is compared with the Noema reference machine
    let hfns := fns.filter fun f => match f with
      | .mk _ s _ _ _ _ _ _ _ _ _ _ => s.endsWith ".pow10_u64" || s.endsWith ".pow10_exact" || s.endsWith ".pow10_f32"
    let hC := NynPlugin.emitC hfns
    IO.FS.writeFile (out / "harness_fns.c") hC
    let harness ← IO.FS.readFile (repo / "plugins" / "nyn" / "harness" / "pow10_harness.c")
    let (_, hr) ← Rpc.step hooks st2 (toolRunReq 6 "tool.gcc-link2" ["in/fns.c", "in/harness.c", "out/harness.exe"]
      [("in/fns.c", hC), ("in/harness.c", harness)])
    let hj := resultOf hr
    match outBlob hj with
    | none => log s!"harness link failed: exit={(num? hj ["exitCode"]).getD 999} {cut ((str? hj ["stderr"]).getD (cut hr 600)) 3000}"
    | some b =>
      let exe := out / "harness.exe"
      IO.FS.writeBinFile exe (← IO.FS.readBinFile b)
      let pr ← Sandbox.launch exe.toString [] "" { cpuLimitMs := 5000, wallTimeoutMs := 10000 }
      IO.FS.writeFile (out / "harness.txt") pr.stdout
      let lines := ((pr.stdout.replace "\r" "").splitOn "\n").filter (· ≠ "")
      let mut good := 0
      let mut bad : List String := []
      for l in lines do
        match l.splitOn " " with
        | [w, k, v] =>
          let expect := refPow w (k.toNat?.getD 0)
          if expect == v.toNat? then good := good + 1 else bad := bad ++ [s!"{l} (reference {expect})"]
        | _ => bad := bad ++ [l]
      log s!"harness in the sandbox: exit={pr.exitCode}; {good} of {lines.length} values equal the reference machine's"
      for b in bad.take 10 do log s!"  differs: {b}"
      summary := summary ++ [s!"harness exit={pr.exitCode} agree={good}/{lines.length}"]
  IO.FS.writeFile (out / "summary.txt") ("\n".intercalate summary ++ "\n")
  return 0

end CEmitProbe

def main (args : List String) : IO UInt32 := NoemaShell.Telemetry.withSwitch args CEmitProbe.main
