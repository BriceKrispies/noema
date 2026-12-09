import Std.Data.HashMap
import Codegen.C
import NynPlugin.Nmir3
import NynPlugin.Nmir3Eval
/-!
# `NynPlugin.Nmir3Agree`: agreement of layer 3 with NMIR execution (WG-6646)

The executing meaning of NMIR is the Noema build: `NynPlugin.Adapt.emitModule`'s C (the lowering, then
`Codegen.Tail.lift`), compiled by the pinned gcc with the build's flags.  This module writes a harness for that C and
reads its results back, so each case is run twice on the same recorded inputs (argument words, the initial bytes of
every region, the image addresses) and compared bit for bit: by the C program, and by the reference machine on the
function's layer-3 definition.

* **Cases** (`genCases`): every tested function gets three cases: fixed edge values per parameter type, and behind
  every pointer parameter an arena of 4096 bytes at a fixed address, zeros or a fixed byte pattern.
* **The C run** (`harnessC`): the program prints the image addresses it was loaded with (they change from run to run
  under the sandbox), then runs every case: it restores the mutable statics and external data, fills the arenas,
  clears the stack below it, calls the function, and prints the result word (or the trap kind, or the processor
  fault) and an FNV-1a hash of every region that may change (arenas, mutable statics, external data).
* **The layer-3 run** (`judge`): the reference machine runs the function's layer-3 definition on the same inputs, at
  the addresses the C run printed.  A case whose layer-3 run leaves the modelled memory (a load or store outside every
  region: the C run reads arbitrary bytes there or faults), runs out of fuel, or makes a host request is not a
  comparison and is counted by reason; every other case is compared, result word, trap kind and hashes.

A difference of any kind is a wrong answer.
-/
namespace NynPlugin.Nmir3.Agree

open Noema

def arenaBase : Nat := 0x300000000
def arenaSize : Nat := 4096
def arenaStride : Nat := 0x2000
def xdataSize : Nat := 65536

/-- FNV-1a, 64 bits. -/
def fnv (b : ByteArray) : UInt64 :=
  b.foldl (fun h x => (h ^^^ x.toUInt64) * 0x100000001b3) 0xcbf29ce484222325

def hexOf (b : ByteArray) : String :=
  String.join (b.toList.map fun x => let d := Nat.toDigits 16 x.toNat; String.ofList (if d.length < 2 then '0' :: d else d))

def tyC (t : Codegen.Ty) : String := Codegen.C.tyName t

/-- C reading a word at a parameter's type. -/
def fromWord (t : Codegen.Ty) (w : String) : String :=
  match t with
  | .float 32 => s!"agr_f32({w})"
  | .float _ => s!"agr_f64({w})"
  | .ptr | .fn _ _ => s!"(uint8_t*)(uintptr_t)({w})"
  | t => s!"({tyC t})({w})"

/-- C making a word of a result. -/
def toWord (t : Codegen.Ty) (x : String) : String :=
  match t with
  | .float 32 => s!"agr_wf32({x})"
  | .float _ => s!"agr_wf64({x})"
  | .ptr | .fn _ _ => s!"(uint64_t)(uintptr_t)({x})"
  | .sint b => s!"(uint64_t)(uint{b}_t)({x})"
  | _ => s!"(uint64_t)({x})"

def isVoid : Codegen.Ty → Bool
  | .void => true
  | _ => false

def cStr (s : String) : String := "\"" ++ s ++ "\""

/-- The tested functions: translated, and no host effect reachable. -/
def tested (p : Prog) : Array String :=
  p.fns.filterMap fun (s, r) => match r with
    | .ok _ => if p.effectful.contains s then none else some s
    | .error _ => none

def mutableStatics (p : Prog) : Array (String × Nat) :=
  p.image.filterMap fun l => match p.statics.get? l with
    | some (bytes, _, true) => some (l, bytes.length)
    | _ => none

/-- The harness translation unit (the module is compiled as its own unit and linked with it). -/
def harnessC (p : Prog) (fns : Array String) : String := Id.run do
  let defined : Std.HashSet String := p.fns.foldl (fun h (s, _) => h.insert s) {}
  let mut o : Array String := #[
    "#include <stdint.h>\n#include <string.h>\n#include <stdio.h>\n#include <stdlib.h>\n#include <windows.h>\n#include <malloc.h>\n",
    "static void* agr_jb[5]; static volatile int agr_trapped; static volatile DWORD agr_fault; static volatile unsigned long long agr_cur;\n",
    "static _Alignas(16) uint8_t agr_altstack[1 << 20];\n",
    "__attribute__((noinline, noreturn)) static void agr_recover(void){ __builtin_longjmp(agr_jb, 1); }\n",
    "static LONG CALLBACK agr_veh(PEXCEPTION_POINTERS e){ DWORD c = e->ExceptionRecord->ExceptionCode;\n",
    "  if (c == EXCEPTION_ACCESS_VIOLATION || c == EXCEPTION_STACK_OVERFLOW || c == EXCEPTION_INT_DIVIDE_BY_ZERO || c == EXCEPTION_INT_OVERFLOW || c == EXCEPTION_ILLEGAL_INSTRUCTION || c == EXCEPTION_IN_PAGE_ERROR) {\n",
    "    agr_fault = c; e->ContextRecord->Rsp = (DWORD64)(uintptr_t)(agr_altstack + sizeof agr_altstack - 72); e->ContextRecord->Rip = (DWORD64)(uintptr_t)agr_recover; return EXCEPTION_CONTINUE_EXECUTION; }\n",
    "  return EXCEPTION_CONTINUE_SEARCH; }\n",
    "static DWORD WINAPI agr_watch(LPVOID x){ (void)x; unsigned long long last = (unsigned long long)-1; int same = 0; for (;;) { Sleep(1000); unsigned long long c = agr_cur; if (c == last) { if (++same >= 5) { printf(\"%llu H\\n\", c); fflush(stdout); ExitProcess(9); } } else { same = 0; last = c; } } }\n",
    "static float agr_f32(uint64_t w){uint32_t b=(uint32_t)w; float f; memcpy(&f,&b,4); return f;}\n",
    "static double agr_f64(uint64_t w){double f; memcpy(&f,&w,8); return f;}\n",
    "static uint64_t agr_wf32(float f){uint32_t b; memcpy(&b,&f,4); return b;}\n",
    "static uint64_t agr_wf64(double f){uint64_t b; memcpy(&b,&f,8); return b;}\n",
    "void agr_trap(int32_t k, uint8_t* site, int64_t s, int64_t b) __asm__(\"nyn_trap\");\n",
    "void agr_trap(int32_t k, uint8_t* site, int64_t s, int64_t b){ (void)site; (void)s; (void)b; agr_trapped = k + 1; __builtin_longjmp(agr_jb, 1); }\n"]
  -- host functions: never reached by a tested function; a call is reported and stops the run
  let mut i := 0
  for (l, (r, ps)) in p.externProtos.toList do
    if l == "nyn_trap" then continue
    let params := if ps.isEmpty then "void" else ", ".intercalate (ps.zipIdx.map fun (t, j) => s!"{tyC t} x{j}")
    let ret := if isVoid r then "" else s!"return ({tyC r})0;"
    o := o.push s!"{tyC r} agr_host{i}({params}) __asm__({cStr l});\n{tyC r} agr_host{i}({params}){lb}fprintf(stdout, \"HOST {l}\\n\"); fflush(stdout); exit(97); {ret}{rb}\n"
    i := i + 1
  -- external data: defined here, zero, writable
  let xdata := p.externData.filter (!defined.contains ·)
  for (l, j) in xdata.zipIdx do
    o := o.push s!"_Alignas(16) uint8_t agr_xd{j}[{xdataSize}] __asm__({cStr l});\n"
  -- the image symbols
  for (l, j) in p.image.zipIdx do
    unless xdata.contains l do
      o := o.push s!"extern uint8_t agr_im{j}[] __asm__({cStr l});\n"
  let ms := mutableStatics p
  for ((l, n), j) in ms.zipIdx do
    o := o.push s!"static uint8_t agr_sv{j}[{max n 1}]; extern uint8_t agr_ms{j}[] __asm__({cStr l});\n"
  -- the tested functions
  for (s, k) in fns.zipIdx do
    match p.sigs.get? s with
    | none => pure ()
    | some (ps, r) =>
      let params := if ps.isEmpty then "void" else ", ".intercalate (ps.map tyC)
      let args := ", ".intercalate (ps.zipIdx.map fun (t, j) => fromWord t s!"w[{j}]")
      let body := if isVoid r then s!"agr_fn{k}({args}); return 0;" else s!"return {toWord r s!"agr_fn{k}({args})"};"
      o := o.push s!"extern {tyC r} agr_fn{k}({params}) __asm__({cStr s});\nstatic uint64_t agr_call{k}(const uint64_t* w){lb}(void)w; {body}{rb}\n"
  o := o.push s!"static uint64_t (*const agr_calls[{max fns.size 1}])(const uint64_t*) = {lb}"
  o := o.push ((", ".intercalate ((List.range fns.size).map fun k => s!"agr_call{k}")) ++ (if fns.isEmpty then "0" else ""))
  o := o.push s!"{rb};\n"
  o := o.push "static uint64_t agr_fnv(const uint8_t* p, size_t n){uint64_t h=0xcbf29ce484222325ull; for(size_t i=0;i<n;i++){h^=p[i]; h*=0x100000001b3ull;} return h;}\n"
  o := o.push "__attribute__((noinline)) static void agr_scrub(void){ volatile uint8_t b[262144]; for (size_t i = 0; i < sizeof b; i++) b[i] = 0; }\n"
  o := o.push "static void agr_restore(void){\n"
  for ((_, n), j) in ms.zipIdx do o := o.push s!"  memcpy(agr_ms{j}, agr_sv{j}, {n});\n"
  for (_, j) in xdata.zipIdx do o := o.push s!"  memset(agr_xd{j}, 0, {xdataSize});\n"
  o := o.push "}\n"
  o := o.push s!"static const uint8_t* agr_img[{max p.image.size 1}] = {lb}"
  o := o.push (", ".intercalate (p.image.toList.zipIdx.map fun (l, j) => match xdata.idxOf? l with
    | some xj => s!"agr_xd{xj}"
    | none => s!"agr_im{j}") ++ (if p.image.isEmpty then "0" else ""))
  o := o.push s!"{rb};\n"
  o := o.push "int main(int argc, char** argv){\n"
  o := o.push s!"  uint8_t* arena = (uint8_t*)VirtualAlloc((void*){arenaBase}ull, 0x4000000, MEM_RESERVE|MEM_COMMIT, PAGE_READWRITE);\n"
  o := o.push s!"  if ((uintptr_t)arena != {arenaBase}ull) {lb} printf(\"ARENA FAILED\\n\"); return 2; {rb}\n"
  for ((_, n), j) in ms.zipIdx do o := o.push s!"  memcpy(agr_sv{j}, agr_ms{j}, {n});\n"
  o := o.push "  {\n"
  for (l, j) in p.image.zipIdx do
    match xdata.idxOf? l with
    | some xj => o := o.push s!"    printf(\"I {j} %llu\\n\", (unsigned long long)(uintptr_t)agr_xd{xj});\n"
    | none => o := o.push s!"    printf(\"I {j} %llu\\n\", (unsigned long long)(uintptr_t)agr_im{j});\n"
  o := o.push "    fflush(stdout);\n  }\n"
  o := o.push "  if (argc < 2) return 0;\n  FILE* f = fopen(argv[1], \"rb\"); if (!f) return 3;\n"
  o := o.push "  unsigned long long from = argc > 2 ? strtoull(argv[2], 0, 10) : 0;\n"
  o := o.push "  AddVectoredExceptionHandler(1, agr_veh); CreateThread(0, 0, agr_watch, 0, 0, 0);\n"
  o := o.push "  unsigned long long id, fn, na, ni, nd;\n"
  o := o.push "  while (fscanf(f, \"%llu %llu %llu\", &id, &fn, &na) == 3) {\n"
  o := o.push "    uint64_t w[64]; for (unsigned long long j = 0; j < na; j++) fscanf(f, \"%llu\", (unsigned long long*)&w[j]);\n"
  o := o.push "    if (id < from) { char line[1 << 14]; fgets(line, sizeof line, f); continue; }\n    agr_cur = id; agr_restore();\n"
  o := o.push "    fscanf(f, \"%llu\", &ni);\n"
  o := o.push "    for (unsigned long long j = 0; j < ni; j++) { unsigned long long a, n, k; fscanf(f, \"%llu %llu %llu\", &a, &n, &k); uint8_t* q = (uint8_t*)(uintptr_t)a; for (unsigned long long b = 0; b < n; b++) q[b] = k ? (uint8_t)((b * 37 + 11) % 251) : 0; }\n"
  o := o.push "    unsigned long long da[64], dn[64]; fscanf(f, \"%llu\", &nd); for (unsigned long long j = 0; j < nd; j++) fscanf(f, \"%llu %llu\", &da[j], &dn[j]);\n"
  o := o.push s!"    if (fn >= {fns.size}ull) return 4;\n"
  o := o.push "    agr_scrub(); agr_trapped = 0; agr_fault = 0; volatile uint64_t r = 0;\n"
  o := o.push "    if (!__builtin_setjmp(agr_jb)) { r = agr_calls[fn](w); printf(\"%llu R %llu\", id, (unsigned long long)r); }\n"
  o := o.push "    else if (agr_fault) { printf(\"%llu F %lu\\n\", id, (unsigned long)agr_fault); fflush(stdout); if (agr_fault == EXCEPTION_STACK_OVERFLOW) _resetstkoflw(); continue; }\n"
  o := o.push "    else { printf(\"%llu T %d\", id, agr_trapped - 1); }\n"
  o := o.push "    int hex = argc > 3 && argv[3][0] == 'x';
"
  o := o.push "    for (unsigned long long j = 0; j < nd; j++) { const uint8_t* q = da[j] < 1048576ull ? agr_img[da[j]] : (const uint8_t*)(uintptr_t)da[j]; if (hex) { printf(\" \"); for (unsigned long long b = 0; b < dn[j]; b++) printf(\"%02x\", q[b]); } else printf(\" %llu\", (unsigned long long)agr_fnv(q, dn[j])); }
"
  o := o.push "    printf(\"\\n\"); fflush(stdout);\n  }\n  return 0;\n}\n"
  return String.join o.toList
where
  lb := "{"
  rb := "}"

/-! ## Cases -/

def intVals : Array Nat := #[0, 1, 2, 3, 7, 100, 255, 65535, 0xFFFFFFFF, 0xFFFFFFFFFFFFFFFF, 5, 42]
def f32Vals : Array Nat := #[0x00000000, 0x3F800000, 0xC0200000, 0x3F000000, 0x40400000, 0x42C80000, 0xBF800000]
def f64Vals : Array Nat := #[0, 0x3FF0000000000000, 0xC004000000000000, 0x3FE0000000000000, 0x4008000000000000]

def mask (bits v : Nat) : Nat := v % 2 ^ bits

/-- The argument word of parameter `j` of case `k`. -/
def argWord (t : Codegen.Ty) (k j : Nat) (arena : Nat) : Nat :=
  let pick (a : Array Nat) := a[(k * 5 + j * 3) % a.size]?.getD 0
  match t with
  | .float 32 => pick f32Vals
  | .float _ => pick f64Vals
  | .ptr | .fn _ _ => arena
  | .uint 8 => if k == 1 then 1 else mask 8 (pick intVals) % 2  -- masks and bytes alike stay small
  | t => mask (Codegen.Ty.bits t) (pick intVals)

def pattern (n : Nat) : ByteArray := ⟨(Array.range n).map fun b => ((b * 37 + 11) % 251).toUInt8⟩

/-- One case: its id, the function's index, the argument words, the initialised regions `(addr, size, pattern?)`,
and the regions hashed after the call. -/
structure Case where
  id : Nat
  fn : Nat
  args : Array Nat
  inits : Array (Nat × Nat × Bool)
  dumps : Array (Nat × Nat)

/-- What a case is expected to give: `R word hashes` or `T kind`. -/
def Case.line (c : Case) : String :=
  let ws := " ".intercalate (c.args.toList.map toString)
  let is := " ".intercalate (c.inits.toList.map fun (a, n, k) => s!"{a} {n} {if k then 1 else 0}")
  let ds := " ".intercalate (c.dumps.toList.map fun (a, n) => s!"{a} {n}")
  s!"{c.id} {c.fn} {c.args.size} {ws} {c.inits.size} {is} {c.dumps.size} {ds}"

def kindOf (msg : String) : Option Nat :=
  if msg.startsWith "nyn_trap " then
    let n := (msg.drop 9).toString
    match Nmir3.checkNames.idxOf? n with
    | some i => if i < Nmir3.checkNames.length then some i else none
    | none => if n.startsWith "check " then (n.drop 6).toString.toNat? else none
  else none

/-- The cases of the tested functions (no layer-3 run yet: the image addresses come from the C run).  A dump entry
below `2^20` is an image symbol's index, any other an address. -/
def genCases (p : Prog) (fns : Array String) : Array Case := Id.run do
  let mut cases : Array Case := #[]
  let imgIdx : Std.HashMap String Nat := p.image.zipIdx.foldl (fun m (l, i) => m.insert l i) {}
  let defined : Std.HashSet String := p.fns.foldl (fun h (s, _) => h.insert s) {}
  let mut id := 0
  for (s, k) in fns.zipIdx do
    let some (ps, _) := p.sigs.get? s | continue
    if ps.length > 60 then continue
    let closure := p.dataClosure s
    let mut dumpsFixed : Array (Nat × Nat) := #[]
    for l in closure.toList do
      let some i := imgIdx.get? l | continue
      match p.statics.get? l with
      | some (bytes, _, isMut) => if isMut then dumpsFixed := dumpsFixed.push (i, bytes.length)
      | none => unless defined.contains l do dumpsFixed := dumpsFixed.push (i, xdataSize)
    if dumpsFixed.size + ps.length > 60 then continue
    for kc in [0:3] do
      let mut args : Array Nat := #[]
      let mut arenas : Array (Nat × Nat × Bool) := #[]
      for (t, j) in ps.zipIdx do
        let a := arenaBase + j * arenaStride
        args := args.push (argWord t kc j a)
        match t with
        | .ptr | .fn _ _ => arenas := arenas.push (a, arenaSize, kc == 1)
        | _ => pure ()
      cases := cases.push ⟨id, k, args, arenas, arenas.map (fun (a, n, _) => (a, n)) ++ dumpsFixed⟩
      id := id + 1
  return cases

/-- The layer-3 line of a case, or why it is not a comparison. -/
def judge (p : Prog) (P : Program) (fns : Array String) (img : Array Nat) (fuel : Nat) (c : Case)
    (hex : Bool := false) : Except String String := do
  let some s := fns[c.fn]? | throw "no function"
  let imgIdx : Std.HashMap String Nat := p.image.zipIdx.foldl (fun m (l, i) => m.insert l i) {}
  let defined : Std.HashSet String := p.fns.foldl (fun h (s, _) => h.insert s) {}
  let mut mem : Array Nmir3.Region := #[]
  for l in (p.dataClosure s).toList do
    let some i := imgIdx.get? l | continue
    let some a := img[i]? | continue
    match p.statics.get? l with
    | some (bytes, _, isMut) => mem := mem.push ⟨a, ⟨bytes.toArray.map (·.toUInt8)⟩, isMut⟩
    | none => unless defined.contains l do mem := mem.push ⟨a, ⟨Array.replicate xdataSize 0⟩, true⟩
  mem := mem ++ c.inits.map fun (a, n, pat) => ⟨a, if pat then pattern n else ⟨Array.replicate n 0⟩, true⟩
  let (o, _) := evalFn P (fnDefId p.program s) c.args mem 0x60000000 img [] fuel
  match o with
  | .ret w mem' =>
    let hashes := c.dumps.map fun (a, _) =>
      let addr := if a < 1048576 then (img[a]?).getD 0 else a
      ((mem'.find? (fun (r : Nmir3.Region) => r.base == addr)).map fun (r : Nmir3.Region) =>
        if hex then hexOf r.data else toString (fnv r.data).toNat).getD "0"
    return s!"{c.id} R {w}{String.join (hashes.toList.map (" " ++ ·))}"
  | .failed msg =>
    match kindOf msg with
    | some kd => return s!"{c.id} T {kd}"
    | none => throw ((msg.splitOn " at ").headD msg |>.take 60 |>.toString)
  | .request _ _ => throw "host request"
  | .outOfFuel => throw "out of fuel"
  | .stuck w => throw s!"stuck {w.take 40}"

end NynPlugin.Nmir3.Agree
