import Std.Data.HashMap
import Std.Data.HashSet
import NynPlugin.NMIR
import Noema.Graph.Hash
/-!
# nyn's canon digests, recomputed from NMIR

`nyn check --canon` writes a table of SHA-256 digests (`nyn.canon.v1`): one per
host function, one per device module, and a program digest.  nyn computes them
from its live MIR (`modules/nyn-build/src/canon.rs`).  This module computes the
same table from a decoded NMIR `Module` alone, following canon.rs step for step:

* each function's encoding (`nyn.canon.function.v1`), with program-defined
  symbols named by position in the function's callee list;
* digests one strongly connected component of the call graph at a time
  (Tarjan, callees first), members placed by content-derived keys refined until
  the number of distinct keys stops growing;
* reachability from the roots (`entry`, `export:*`, `kernel:*`);
* device digests over each kernel's published name and SPIR-V bytes;
* the program digest over the reachable digests and every root.

Agreement with nyn's own table, row for row, is checked by `noema-nmir-test`
against `nyn check --canon` output; nothing here is proved about it.
-/
namespace NynPlugin.NMIR.Canon

open NynPlugin.NMIR

def sha (b : ByteArray) : ByteArray := Noema.Hash.sha256 b

def zero32 : ByteArray := ⟨Array.replicate 32 0⟩

def hexDigit (n : Nat) : Char := if n < 10 then Char.ofNat (48 + n) else Char.ofNat (87 + n)

def hex (b : ByteArray) : String :=
  b.data.foldl (fun s x => (s.push (hexDigit (x.toNat / 16))).push (hexDigit (x.toNat % 16))) ""

/-- Lexicographic order on byte strings (Rust's `Ord` for `[u8; 32]`). -/
def bytesCmp (a b : ByteArray) : Ordering := compare a.data.toList b.data.toList

/-! ## Function encoding (`encode` in canon.rs) -/

/-- What a linker name defined by the program is. -/
inductive Defined where
  | fn (index : Nat)
  | blob (index ordinal : Nat)

/-- canon.rs's `Writer`, over form and repr indices. -/
structure W where
  out : ByteArray
  reprs : Std.HashMap Nat Nat
  calleeAt : Std.HashMap Nat Nat
  callees : Array Nat

namespace W

/-! Every update takes the record apart first, so the byte buffer and the maps
stay uniquely referenced and are updated in place (a `{ w with out := f w.out }`
keeps a second reference to `out` and copies it on every write). -/

def mapOut (f : ByteArray → ByteArray) : W → W
  | ⟨o, r, c, cs⟩ => ⟨f o, r, c, cs⟩

def num (w : W) (n : Nat) : W := mapOut (putNum n) w
def opt (w : W) (v : Option Nat) : W := mapOut (putOpt v) w
def flag (w : W) (b : Bool) : W := mapOut (putFlag b) w
def signed (w : W) (n : Nat) : W := mapOut (putSigned n) w
def text (w : W) (s : String) : W := mapOut (putText s) w
def raw (w : W) (b : ByteArray) : W := mapOut (fun o => o.append b) w
def regs (w : W) (xs : Array Nat) : W := xs.foldl (fun w r => w.num r) (w.num xs.size)

def repr (m : Module) (w : W) (i : Nat) : W :=
  match w.reprs.get? i with
  | some at_ => (w.flag false).num at_
  | none =>
    match w with
    | ⟨o, r, c, cs⟩ =>
      let at_ := r.size
      (W.flag ⟨o, r.insert i at_, c, cs⟩ true).text (Render.reprAt m i)

def callee (w : W) (index : Nat) : W :=
  match w.calleeAt.get? index with
  | some at_ => w.num at_
  | none =>
    match w with
    | ⟨o, r, c, cs⟩ =>
      let at_ := cs.size
      W.num ⟨o, r, c.insert index at_, cs.push index⟩ at_

end W

/-- The opcodes the encoding treats specially, by name in the module's vocabulary. -/
structure Special where
  runtimeCheck : Option Nat
  debugValue : Option Nat
  debugLocation : Option Nat

def special (m : Module) : Special :=
  let ops := ((m.vocabulary.find? (·.1 == "opcode")).map (·.2)).getD #[]
  let code (name : String) := ops.findIdx? (· == name)
  { runtimeCheck := code "runtime-check", debugValue := code "debug-value"
    debugLocation := code "debug-location" }

def encSymbols (m : Module) (defined : Std.HashMap String Defined) (sp : Special) (f : Function) (w : W) : W :=
  let own : Std.HashSet Nat := f.blobs.foldl (fun s b => s.insert b.1) {}
  let traps : Std.HashSet Nat := f.instructions.foldl (fun s i =>
    match i.symbol with
    | some x => if some i.op == sp.runtimeCheck then s.insert x else s
    | none => s) {}
  let named : Std.HashSet Nat := f.instructions.foldl (fun s i =>
    match i.symbol with | some x => s.insert x | none => s) {}
  let named := f.statics.foldl (fun s d => d.pointers.foldl (fun s p => s.insert p.2) s) named
  let w := w.num f.symbols.size
  (f.symbols.zipIdx).foldl (fun w (sym, slot) =>
    let w := w.num sym.kind
    let w := w.num sym.provenance
    let w := w.text (Render.trap m sym.trap)
    let w := w.text (Render.returnFact m sym.returns)
    let w := w.flag sym.sharesMemory
    let blob : Option Static :=
      if own.contains slot then sym.data.bind (fun d => f.statics[d]?) else none
    match blob with
    | some d =>
      if !named.contains slot then w.num 5
      else if traps.contains slot then
        let fault := if d.bytes.size ≥ 20 then d.bytes.extract 16 20 else ByteArray.empty
        (w.num 0 |>.num fault.size).raw fault
      else
        let w := ((w.num 1).num d.bytes.size).raw d.bytes
        let w := (w.num d.align).num d.mutability
        d.pointers.foldl (fun w p => (w.num p.1).num p.2) (w.num d.pointers.size)
    | none =>
      match defined.get? sym.name with
      | some (.fn i) => (w.num 2).callee i
      | some (.blob i o) => ((w.num 3).callee i).num o
      | none => (w.num 4).text sym.name) w

def encInst (m : Module) (w : W) (i : Inst) : W :=
  let w := w.text s!"Opcode({i.op})"
  let w := w.opt i.dest
  let w := i.operands.foldl (fun w o => w.opt o) w
  let w := w.signed i.immediate
  let w := w.flag i.access.isSome
  let w := match i.access with | some r => W.repr m w r | none => w
  let w := w.opt i.symbol
  let w := w.opt i.stack
  let w := w.opt i.signature
  let w := w.regs i.arguments
  w.num i.aux

def encTerm (w : W) (t : Term) : W :=
  let w := w.num t.kind
  let w := w.opt t.condition
  let w := w.opt t.value
  let w := t.targets.foldl (fun w x => w.opt x) w
  let w := t.targetArguments.foldl (fun w r => w.regs r) w
  let w := w.opt t.default
  let w := w.regs t.defaultArguments
  let w := t.cases.foldl (fun w c => ((w.signed c.value).num c.target).regs c.arguments) (w.num t.cases.size)
  w.num t.aux

def encBlocks (m : Module) (sp : Special) (f : Function) (w : W) : W :=
  let w := (w.num f.entry).num f.blocks.size
  f.blocks.foldl (fun w b =>
    let w := w.regs b.parameters
    let first := b.firstTerminator f.terminators
    let count := match first with | some t => min t.position b.count | none => b.count
    let emitted := (List.range count).filterMap (fun k => f.instructions[b.start + k]?)
      |>.filter (fun i => some i.op != sp.debugValue && some i.op != sp.debugLocation)
    let w := emitted.foldl (encInst m) (w.num emitted.length)
    match first with
    | some t => encTerm (w.opt (some 0)) t
    | none => w.opt none) w

/-- One function's canon encoding and the program functions it names, in
first-reference order. -/
def encode (m : Module) (defined : Std.HashMap String Defined) (sp : Special) (f : Function) :
    ByteArray × Array Nat :=
  let w : W := { out := ByteArray.empty, reprs := {}, calleeAt := {}, callees := #[] }
  let fl := f.flags
  let w := w.text "nyn.canon.function.v1"
  let w := (w.flag fl.entry).flag fl.exported
  let contract := fl.exported && !fl.generated
  let w := w.opt (if contract then some 0 else none)
  let w := if contract then w.text f.symbol else w
  let w := [fl.generated, fl.tailCycle, fl.noInline, fl.alwaysInline, fl.willreturn].foldl W.flag w
  let w := w.text (Render.arguments f.arguments)
  let w := w.text (Render.memory m f.memory)
  let w := w.text (Render.target m f.target)
  let w := w.text (Render.convention m f.convention)
  let w := w.text (Render.returns m f.returns)
  let w := w.text (Render.tail f.tailReserve)
  let w := f.parameters.foldl (fun w p => w.text (Render.parameter m p)) (w.num f.parameters.size)
  let w := encSymbols m defined sp f w
  let w := f.registers.foldl (W.repr m) (w.num f.registers.size)
  let w := f.stack.foldl (fun w s => ((w.num s.size).num s.align).flag s.addressTaken) (w.num f.stack.size)
  let w := f.signatures.foldl (fun w s => w.text (Render.signature m s)) (w.num f.signatures.size)
  let w := encBlocks m sp f w
  (w.out, w.callees)

/-- canon.rs's `defined`: functions overwrite, blobs keep the first. -/
def definedMap (m : Module) : Std.HashMap String Defined :=
  m.functions.zipIdx.foldl (fun acc (f, i) =>
    let acc := acc.insert f.symbol (.fn i)
    f.blobs.zipIdx.foldl (fun acc (b, o) =>
      if acc.contains b.2 then acc else acc.insert b.2 (.blob i o)) acc) {}

/-! ## Strongly connected components (Tarjan, callees first) -/

structure TState where
  next : Nat
  /-- `0` unvisited, else the visit index plus one. -/
  index : Array Nat
  low : Array Nat
  onStack : Array Bool
  stack : Array Nat
  frames : Array (Nat × Nat)
  comps : Array (Array Nat)

def TState.visit (s : TState) (v : Nat) : TState :=
  match s with
  | ⟨next, index, low, onStack, stack, frames, comps⟩ =>
    ⟨next + 1, index.modify v (fun _ => next + 1), low.modify v (fun _ => next),
     onStack.modify v (fun _ => true), stack.push v, frames.push (v, 0), comps⟩

/-- Pop the stack down to and including `v`, as one component. -/
def popTo (v : Nat) : Nat → TState → Array Nat → TState × Array Nat
  | 0, s, acc => (s, acc)
  | fuel + 1, s, acc =>
    match s.stack.back? with
    | none => (s, acc)
    | some w =>
      let s := match s with
        | ⟨n, i, l, on, st, fr, cs⟩ => ⟨n, i, l, on.modify w (fun _ => false), st.pop, fr, cs⟩
      if w == v then (s, acc.push w) else popTo v fuel s (acc.push w)

def TState.lowerTo (s : TState) (v x : Nat) : TState :=
  match s with
  | ⟨n, i, l, on, st, fr, cs⟩ => ⟨n, i, l.modify v (fun y => min y x), on, st, fr, cs⟩

def TState.mapFrames (s : TState) (f : Array (Nat × Nat) → Array (Nat × Nat)) : TState :=
  match s with
  | ⟨n, i, l, on, st, fr, cs⟩ => ⟨n, i, l, on, st, f fr, cs⟩

def TState.pushComp (s : TState) (c : Array Nat) : TState :=
  match s with
  | ⟨n, i, l, on, st, fr, cs⟩ => ⟨n, i, l, on, st, fr, cs.push c⟩

def tarjanRun (edges : Array (Array Nat)) : Nat → TState → TState
  | 0, s => s
  | fuel + 1, s =>
    match s.frames.back? with
    | none => s
    | some (v, k) =>
      let es := edges.getD v #[]
      if h : k < es.size then
        let w := es[k]
        let s := s.mapFrames (fun fr => fr.modify (fr.size - 1) (fun _ => (v, k + 1)))
        if s.index.getD w 0 == 0 then tarjanRun edges fuel (s.visit w)
        else if s.onStack.getD w false then
          let x := s.index.getD w 1 - 1
          tarjanRun edges fuel (s.lowerTo v x)
        else tarjanRun edges fuel s
      else
        let s := s.mapFrames Array.pop
        let lowV := s.low.getD v 0
        let s :=
          if lowV == s.index.getD v 1 - 1 then
            let (s, comp) := popTo v (s.stack.size + 1) s #[]
            s.pushComp comp
          else s
        let s := match s.frames.back? with
          | some (p, _) => s.lowerTo p lowV
          | none => s
        tarjanRun edges fuel s

/-- The components, each emitted after every component it reaches. -/
def components (edges : Array (Array Nat)) : Array (Array Nat) :=
  let n := edges.size
  let fuel := 3 * (n + edges.foldl (fun a e => a + e.size) 0) + 3
  let s0 : TState := { next := 0, index := Array.replicate n 0, low := Array.replicate n 0
                       onStack := Array.replicate n false, stack := #[], frames := #[], comps := #[] }
  let s := (List.range n).foldl (fun s v =>
    if s.index.getD v 0 == 0 then tarjanRun edges fuel (s.visit v) else s) s0
  s.comps

/-! ## Digests (`digests`, `places` in canon.rs) -/

def distinct (keys : Array (Nat × ByteArray)) : Nat :=
  let sorted := keys.toList.map (·.2) |>.mergeSort (fun a b => bytesCmp a b != .gt)
  (sorted.zip (sorted.drop 1)).foldl (fun n (a, b) => if bytesCmp a b == .eq then n else n + 1)
    (if sorted.isEmpty then 0 else 1)

def refine (callees : Array (Array Nat)) (members : Array Nat) :
    Nat → Nat → Array (Nat × ByteArray) → Array (Nat × ByteArray)
  | 0, _, keys => keys
  | fuel + 1, classes, keys =>
    let table : Std.HashMap Nat ByteArray := keys.foldl (fun t (k, v) => t.insert k v) {}
    let refined := members.map (fun mem =>
      let b := (table.getD mem zero32)
      let b := (callees.getD mem #[]).foldl (fun b c =>
        match table.get? c with | some k => b.append k | none => b) b
      (mem, sha b))
    let grown := distinct refined
    if grown ≤ classes || grown ≥ members.size then refined
    else refine callees members fuel grown refined

/-- Each member's place in its component, decided by content. -/
def places (callees : Array (Array Nat)) (own digest : Array ByteArray) (members : Array Nat) :
    Std.HashMap Nat Nat :=
  let inside : Std.HashSet Nat := members.foldl (fun s x => s.insert x) {}
  let keys := members.map (fun mem =>
    let b := (callees.getD mem #[]).foldl (fun b c =>
      let outside := !inside.contains c
      let b := putFlag outside b
      if outside then b.append (digest.getD c zero32) else b) (own.getD mem zero32)
    (mem, sha b))
  let classes := distinct keys
  let keys := if classes < members.size then refine callees members members.size classes keys else keys
  let ordered := keys.toList.mergeSort (fun a b =>
    match bytesCmp a.2 b.2 with | .lt => true | .gt => false | .eq => a.1 ≤ b.1)
  ordered.zipIdx.foldl (fun t ((mem, _), at_) => t.insert mem at_) {}

def digests (fs : Array (ByteArray × Array Nat)) : Array ByteArray :=
  let callees := fs.map (·.2)
  let own := fs.map (fun f => sha f.1)
  (components callees).foldl (fun digest members =>
    let place := places callees own digest members
    let ordered := members.toList.mergeSort (fun a b => place.getD a (2 ^ 64) ≤ place.getD b (2 ^ 64))
    let b := putNum ordered.length (putText "nyn.canon.component.v1" ByteArray.empty)
    let b := ordered.foldl (fun b mem =>
      let cs := callees.getD mem #[]
      let b := putNum cs.size (b.append (own.getD mem zero32))
      cs.foldl (fun b c => match place.get? c with
        | some at_ => putNum at_ (putFlag true b)
        | none => (putFlag false b).append (digest.getD c zero32)) b) b
    let component := sha b
    ordered.zipIdx.foldl (fun digest (mem, at_) =>
      let b := putNum at_ ((putText "nyn.canon.member.v1" ByteArray.empty).append component)
      digest.modify mem (fun _ => sha b)) digest) (Array.replicate fs.size zero32)

/-! ## Reachability -/

def reachFrom (callees : Array (Array Nat)) (start : Nat) : Array Bool :=
  let n := callees.size
  let fuel := n + callees.foldl (fun a e => a + e.size) 0 + 2
  let rec go : Nat → Array Bool → List Nat → Array Bool
    | 0, seen, _ => seen
    | _ + 1, seen, [] => seen
    | fuel + 1, seen, at_ :: rest =>
      if seen.getD at_ true then go fuel seen rest
      else go fuel (seen.modify at_ (fun _ => true)) ((callees.getD at_ #[]).toList ++ rest)
  go fuel (Array.replicate n false) [start]

/-- The roots that reach each function, sorted and without repeats. -/
def reach (m : Module) (callees : Array (Array Nat)) : Array (List String) :=
  let init : Array (List String) := Array.replicate m.functions.size []
  let found := m.functions.zipIdx.foldl (fun acc (f, start) =>
    f.roots.foldl (fun acc root =>
      let seen := reachFrom callees start
      seen.zipIdx.foldl (fun acc (s, at_) => if s then acc.modify at_ (root :: ·) else acc) acc) acc) init
  found.map (fun rs => (rs.mergeSort (fun a b => decide (a ≤ b))).eraseDups)

/-! ## The table -/

def deviceDigest (name : String) (bytes : ByteArray) : ByteArray :=
  sha ((putNum bytes.size (putText name (putText "nyn.canon.device.v1" ByteArray.empty))).append bytes)

def rowLe (a b : String × String × String × String × String) : Bool :=
  let la := [a.1, a.2.1, a.2.2.1, a.2.2.2.1, a.2.2.2.2]
  let lb := [b.1, b.2.1, b.2.2.1, b.2.2.2.1, b.2.2.2.2]
  compare la lb != .gt

/-- The `nyn check --canon` table (`nyn.canon.v1`) of a decoded module. -/
def table (m : Module) : String :=
  let defined := definedMap m
  let sp := special m
  let encoded := m.functions.map (encode m defined sp)
  let callees := encoded.map (·.2)
  let host := digests encoded
  let reached := reach m callees
  let kernelSpans : Std.HashMap String String := m.functions.foldl (fun t f =>
    f.roots.foldl (fun t r => if r.startsWith "kernel:" then t.insert (toString (r.drop 7)) f.span else t) t) {}
  let joined (rs : List String) : String := if rs.isEmpty then "-" else ",".intercalate rs
  let hostRows := (m.functions.zip (host.zip reached)).toList.map (fun (f, d, rs) =>
    ("host", hex d, f.symbol, joined rs, f.span))
  let device := m.kernels.toList.map (fun (name, bytes) => (name, deviceDigest name bytes))
  let deviceRows := device.map (fun (name, d) =>
    ("device", hex d, name ++ ".spv", "kernel:" ++ name, kernelSpans.getD name "-"))
  let rows := (hostRows ++ deviceRows).mergeSort rowLe
  let members := ((host.zip reached).toList.filter (fun (_, rs) => !rs.isEmpty)).map (·.1) ++ device.map (·.2)
  let members := members.mergeSort (fun a b => bytesCmp a b != .gt)
  let roots := (m.functions.zip host).toList.flatMap (fun (f, d) => f.roots.toList.map (fun r => (r, d)))
    ++ device.map (fun (name, d) => ("device:" ++ name, d))
  let roots := roots.mergeSort (fun a b =>
    match compare a.1 b.1 with | .lt => true | .gt => false | .eq => bytesCmp a.2 b.2 != .gt)
  let b := putNum members.length (putText "nyn.canon.program.v1" ByteArray.empty)
  let b := members.foldl (fun b d => b.append d) b
  let b := roots.foldl (fun b (r, d) => (putText r b).append d) (putNum roots.length b)
  let program := sha b
  let header := "# nyn.canon.v1\nkind\tdigest\tsymbol\troots\tspan\n"
  let body := rows.foldl (fun s (k, d, sym, rs, sp) => s ++ s!"{k}\t{d}\t{sym}\t{rs}\t{sp}\n") ""
  header ++ body ++ s!"program\t{hex program}\treachable:{members.length}\t-\t-\n"

end NynPlugin.NMIR.Canon
