import Std.Data.HashMap
import Std.Data.HashSet
import NynPlugin.Lower
import NynPlugin.Adapt
/-!
# `NynPlugin.Nmir3Fx`: per-function effect summaries of NMIR (WG-6646)

For every function of a program, what its layer-3 transition writes, reads, and which information outside the program
it depends on (its **sources**), read from the same lowered form the layer-3 translation uses (`NynPlugin.lowerFn`).

## Where state lives (roots)

A pointer's provenance is a set of roots: `param j` (memory a parameter points into), `static L` / `const L` (a
mutable or read-only static of the image), `extern L` (external data), `host S` (memory a host call `S` answered
with), `frame` (the function's own stack objects), and `via R` (memory reached through a pointer loaded from root
`R` that no store of this function put there).  Integer arithmetic on a pointer keeps its roots.  Stores of a pointer
into memory are tracked (`stored`), so a pointer parked in a stack object and loaded back keeps its roots.

* **writes**: the roots stored to, copied to or zeroed, and the roots a callee writes (mapped through the call's
  arguments), own `frame` excluded (locals vanish at return).  A write is `fresh` when its root is memory a host
  allocation answered within the transition, `overwrite` otherwise (state that existed before: the "before" half of
  VISION's reconstructable state mutation), `host` when a host call may write through a pointer it is given.
* **reads**: the roots loaded from or copied from, own `frame` excluded.
* **sources**: `(class, where)`.  The classes and how they are found:
  - `uninit`: a load of bytes of an own stack object that no store, copy or zero reaches on every path to it (a
    forward must-write analysis per byte); an object whose address escapes (a call argument, a stored pointer) counts
    as written from there on, so the class is reported only where it is certain.
  - `clock`, `random`, `gpu-order`, `thread-order`, `file`, `host`: from `sourceClass`, a table of the symbols where
    information from outside enters a nyn program: nyn's runtime ABI (`runtime/nyn_runtime.h`), the C library names
    a program can link, and the functions of nyn's program library that decode what the host loop delivers
    (`libraries/program/src/wire.nyn`: a tick is the clock, a read reply is a file, a render report is GPU timing).
  - `unclassified`: a host symbol the table does not name: never assumed deterministic.
  A caller inherits its callees' sources.

Summaries are a fixpoint over the call graph (callees first, repeated until nothing changes).
-/
namespace NynPlugin.Nmir3Fx

open Codegen

/-- The source class of a symbol where outside information enters, if the table names it. -/
def sourceClass (sym : String) : Option String :=
  let crt := ["acosf", "asinf", "atan2f", "ceilf", "cosf", "expf", "fabsf", "floorf", "fmodf", "logf", "powf", "sinf",
    "sqrtf", "tanf"]
  if sym.startsWith "nyn_crt_" || crt.contains sym then some "host"
  else if sym.startsWith "nyn_buffer_" || sym.startsWith "nyn_str_" || sym == "nyn_memcpy" || sym == "nyn_memset" then
    some "host"
  else if sym == "nyn_work_dispatch" || sym == "nyn_work_pool_current" || sym.startsWith "nyn_host_work_" then
    some "thread-order"
  else if sym.startsWith "nyn_trace_ticks" || sym == "clock" || sym == "time" || sym == "QueryPerformanceCounter" ||
    sym == "clock_gettime" || sym == "GetSystemTimeAsFileTime" then some "clock"
  else if sym == "rand" || sym == "rand_s" || sym == "getrandom" || sym == "BCryptGenRandom" || sym == "arc4random" then
    some "random"
  else if sym == "fopen" || sym == "fread" || sym == "ReadFile" || sym == "CreateFileW" || sym == "read" then some "file"
  -- what the host loop delivers, decoded by nyn's program library
  else if sym == "nyn.program.wire.decode_event" then some "clock"
  else if sym == "nyn.program.wire.decode_loaded" || sym == "nyn.program.wire.decode_file_loaded" ||
    sym == "nyn.program.wire.decode_pack_read" then some "file"
  else if sym == "nyn.program.wire.decode_rendered" || sym == "nyn.program.wire.flight_report_of" ||
    sym == "nyn.program.wire.flight_readback" || sym == "nyn.program.wire.pass_ns_at" then some "gpu-order"
  else none

/-- A function's summary, in its own terms (`param j` roots name its parameters). -/
structure Summary where
  writes : Std.HashSet String := {}
  reads : Std.HashSet String := {}
  /-- roots the result word may point into -/
  ret : Std.HashSet String := {}
  sources : Std.HashSet (String × String) := {}
  deriving Inhabited

def Summary.size (s : Summary) : Nat := s.writes.size + s.reads.size + s.ret.size + s.sources.size

abbrev Roots := Std.HashSet String

def via (r : String) : String := if r.startsWith "via " then r else "via " ++ r

/-- What one function's analysis knows. -/
structure St' where
  prov : Std.HashMap String Roots := {}
  stored : Std.HashMap String Roots := {}
  writes : Std.HashMap String String := {}
  reads : Roots := {}
  ret : Roots := {}
  sources : Std.HashSet (String × String) := {}
  changed : Bool := false

def union (a b : Roots) : Roots := b.fold (fun acc x => acc.insert x) a

structure Ctx where
  /-- C name to (link, defined?) for the function's callees -/
  callee : Std.HashMap String (String × Bool)
  /-- C name to root of statics and external data -/
  data : Std.HashMap String String
  slots : Std.HashSet String
  summaries : Std.HashMap String Summary
  trap : String

def provOf (c : Ctx) (s : St') : Ex → Roots
  | .var x => if c.slots.contains x then ({} : Roots).insert "frame" else (s.prov.get? x).getD {}
  | .int _ _ | .floatBits _ _ | .cmp _ _ _ _ => {}
  | .bin _ _ a b => union (provOf c s a) (provOf c s b)
  | .bnot _ a | .conv _ _ a | .bitcast _ _ a | .sat _ _ a | .sqrt _ a => provOf c s a
  | .load _ a => (provOf c s a).fold (fun acc r => union (acc.insert (via r)) ((s.stored.get? r).getD {})) {}
  | .offset a b => union (provOf c s a) (provOf c s b)
  | .addr x => match c.data.get? x with | some r => ({} : Roots).insert r | none => {}
  | .call _ _ => {}
  | .select _ a b => union (provOf c s a) (provOf c s b)
  | _ => {}

/-- The roots of every load inside an expression (reads). -/
def loadsOf (c : Ctx) (s : St') : Ex → Roots
  | .load _ a => union (provOf c s a) (loadsOf c s a)
  | .bin _ _ a b | .cmp _ _ a b | .offset a b => union (loadsOf c s a) (loadsOf c s b)
  | .bnot _ a | .conv _ _ a | .bitcast _ _ a | .sat _ _ a | .sqrt _ a => loadsOf c s a
  | .select x a b => union (loadsOf c s x) (union (loadsOf c s a) (loadsOf c s b))
  | .call _ args => args.foldl (fun acc a => union acc (loadsOf c s a)) {}
  | _ => {}

def addProv (s : St') (x : String) (rs : Roots) : St' :=
  let old := (s.prov.get? x).getD {}
  let new := union old rs
  if new.size == old.size then s else { s with prov := s.prov.insert x new, changed := true }

def addStored (s : St') (r : String) (rs : Roots) : St' :=
  let old := (s.stored.get? r).getD {}
  let new := union old rs
  if new.size == old.size then s else { s with stored := s.stored.insert r new, changed := true }

def write (s : St') (rs : Roots) (how : String) : St' :=
  rs.fold (fun s r => if r == "frame" then s else
    let h := if r.startsWith "host nyn_buffer_alloc" then "fresh" else how
    if s.writes.contains r then s else { s with writes := s.writes.insert r h }) s

/-- A callee's root in the caller's terms. -/
def mapRoot (c : Ctx) (s : St') (args : List Ex) (r : String) : Roots :=
  if r == "frame" then {}
  else if r.startsWith "param " then
    match (r.drop 6).toString.toNat? with
    | some j => match args[j]? with | some a => provOf c s a | none => {}
    | none => {}
  else if r.startsWith "via param " then
    match (r.drop 10).toString.toNat? with
    | some j => match args[j]? with
      | some a => (provOf c s a).fold (fun acc q => union (acc.insert (via q)) ((s.stored.get? q).getD {})) {}
      | none => {}
    | none => {}
  else if r == "via frame" then ({} : Roots).insert "unknown"
  else ({} : Roots).insert r

def mapRoots (c : Ctx) (s : St') (args : List Ex) (rs : Roots) : Roots :=
  rs.fold (fun acc r => union acc (mapRoot c s args r)) {}

/-- The effect of a call of C name `f` with `args`; its result's roots. -/
def callFx (c : Ctx) (s : St') (f : String) (args : List Ex) : St' × Roots :=
  if f == c.trap then (s, {}) else
  match c.callee.get? f with
  | none => (s, {})
  | some (link, defined) =>
    let s := { s with reads := union s.reads (args.foldl (fun acc a => union acc (loadsOf c s a)) {}) }
    let s := match sourceClass link with
      | some k => if s.sources.contains (k, link) then s else { s with sources := s.sources.insert (k, link) }
      | none => if defined then s else
        if s.sources.contains ("unclassified", link) then s else { s with sources := s.sources.insert ("unclassified", link) }
    if defined then
      let sm := (c.summaries.get? link).getD {}
      let s := write s (mapRoots c s args sm.writes) "overwrite"
      let s := { s with reads := union s.reads (mapRoots c s args sm.reads),
                        sources := sm.sources.fold (fun acc x => acc.insert x) s.sources }
      (s, mapRoots c s args sm.ret)
    else
      -- a host call may write through any pointer it is given
      let ptrs := args.foldl (fun acc a => union acc (provOf c s a)) {}
      (write s ptrs "host", ({} : Roots).insert ("host " ++ link))

def callIn : Ex → Option (String × List Ex)
  | .call f args => some (f, args)
  | .conv _ _ a | .bitcast _ _ a => callIn a
  | _ => none

def stmt (c : Ctx) (s : St') : Codegen.St → St'
  | .set x e =>
    let s := { s with reads := union s.reads (loadsOf c s e) }
    match callIn e with
    | some (f, args) => let (s, r) := callFx c s f args; addProv s x r
    | none => addProv s x (provOf c s e)
  | .store _ a v =>
    let s := { s with reads := union s.reads (union (loadsOf c s a) (loadsOf c s v)) }
    let pa := provOf c s a
    let s := write s pa "overwrite"
    let pv := provOf c s v
    if pv.isEmpty then s else pa.fold (fun s r => addStored s r pv) s
  | .eval e =>
    match callIn e with
    | some (f, args) => (callFx c s f args).1
    | none => { s with reads := union s.reads (loadsOf c s e) }
  | .copyBytes d src _ =>
    let ps := provOf c s src
    let pd := provOf c s d
    let s := { s with reads := union s.reads ps }
    let s := write s pd "overwrite"
    let inner := ps.fold (fun acc r => union acc ((s.stored.get? r).getD {})) {}
    if inner.isEmpty then s else pd.fold (fun s r => addStored s r inner) s
  | .zeroBytes d _ => write s (provOf c s d) "overwrite"
  | .ret e => { s with reads := union s.reads (loadsOf c s e), ret := union s.ret (provOf c s e) }
  | .branch e _ _ | .switch _ e _ _ | .trap e _ => { s with reads := union s.reads (loadsOf c s e) }
  | _ => s

/-! ## Uninitialised loads of own stack objects -/

/-- The slot and constant offset an address expression names, given the variables known to hold one. -/
def slotAt (c : Ctx) (sa : Std.HashMap String (String × Nat)) : Ex → Option (String × Nat)
  | .var x => if c.slots.contains x then some (x, 0) else sa.get? x
  | .offset a (.int _ k) => (slotAt c sa a).map fun (s, o) => (s, o + k)
  | _ => none

def ones (n : Nat) : Nat := 2 ^ n - 1

/-- The first byte of `[o, o + n)` not set in `w`. -/
def firstMissing (w o n : Nat) : Nat :=
  ((List.range n).find? fun i => (w >>> (o + i)) % 2 == 0).map (o + ·) |>.getD o
def bitsOf (off n : Nat) : Nat := ones n <<< off

/-- Variables that hold an address into a slot: assigned once, from a slot address. -/
def slotVars (c : Ctx) (blocks : List Codegen.Block) : Std.HashMap String (String × Nat) := Id.run do
  let mut count : Std.HashMap String Nat := {}
  let mut defs : List (String × Ex) := []
  for b in blocks do
    match b with
    | .mk _ ss => for st in ss do
      match st with
      | .set x e => count := count.insert x ((count.getD x 0) + 1); defs := (x, e) :: defs
      | _ => pure ()
  let mut sa : Std.HashMap String (String × Nat) := {}
  for _ in [0:4] do
    for (x, e) in defs.reverse do
      if count.getD x 0 == 1 && !sa.contains x then
        match slotAt c sa e with
        | some p => sa := sa.insert x p
        | none => pure ()
  return sa

/-- The slots whose address an expression lets escape (a use other than as a load or store address). -/
def escapes (c : Ctx) (sa : Std.HashMap String (String × Nat)) : Ex → List String
  | .load _ _ => []
  | e@(.var _) | e@(.offset _ _) => match slotAt c sa e with | some (s, _) => [s] | none => []
  | .bin _ _ a b | .cmp _ _ a b => escapes c sa a ++ escapes c sa b
  | .conv _ _ a | .bitcast _ _ a => escapes c sa a
  | .select _ a b => escapes c sa a ++ escapes c sa b
  | .call _ args => args.foldl (fun acc a => acc ++ escapes c sa a) []
  | _ => []

def loadsIn (c : Ctx) (sa : Std.HashMap String (String × Nat)) : Ex → List (String × Nat × Nat)
  | .load t a =>
    (match slotAt c sa a with | some (s, o) => [(s, o, Codegen.Ty.bits t / 8)] | none => []) ++ loadsIn c sa a
  | .bin _ _ a b | .cmp _ _ a b | .offset a b => loadsIn c sa a ++ loadsIn c sa b
  | .bnot _ a | .conv _ _ a | .bitcast _ _ a | .sat _ _ a | .sqrt _ a => loadsIn c sa a
  | .select x a b => loadsIn c sa x ++ loadsIn c sa a ++ loadsIn c sa b
  | .call _ args => args.foldl (fun acc a => acc ++ loadsIn c sa a) []
  | _ => []

/-- One block's must-written state through its statements; the uninitialised loads found on the way. -/
def flowBlock (c : Ctx) (sa : Std.HashMap String (String × Nat)) (sizes : Std.HashMap String Nat)
    (st0 : Std.HashMap String Nat) (ss : List Codegen.St) : Std.HashMap String Nat × List (String × Nat × String) := Id.run do
  let mut st := st0
  let mut bad : List (String × Nat × String) := []
  let all (s : String) : Nat := ones ((sizes.get? s).getD 0)
  for x in ss do
    let exs : List Ex := match x with
      | .set _ e | .eval e | .ret e => [e]
      | .store _ a v => [a, v]
      | .copyBytes d s _ => [d, s]
      | .zeroBytes d _ => [d]
      | .branch e _ _ | .switch _ e _ _ => [e]
      | .trap c e => [c, e]
      | _ => []
    -- loads first (the statement reads before it writes)
    for e in exs do
      for (s, o, n) in loadsIn c sa e do
        if (st.getD s 0) &&& bitsOf o n != bitsOf o n then bad := (s, firstMissing (st.getD s 0) o n, "loaded") :: bad
    match x with
    | .copyBytes _ src n =>
      match slotAt c sa src with
      | some (s, o) => if (st.getD s 0) &&& bitsOf o n != bitsOf o n then bad := (s, firstMissing (st.getD s 0) o n, "copied") :: bad
      | none => pure ()
    | _ => pure ()
    -- escapes: the whole object counts as written
    let escs : List String := match x with
      | .store _ _ v => escapes c sa v
      | .set _ e | .eval e => match callIn e with
        | some (_, args) => args.foldl (fun acc a => acc ++ escapes c sa a) []
        | none => []
      | .ret e => escapes c sa e
      | _ => []
    for s in escs do st := st.insert s (all s)
    match x with
    | .store t a _ => match slotAt c sa a with
      | some (s, o) => st := st.insert s ((st.getD s 0) ||| bitsOf o (Codegen.Ty.bits t / 8))
      | none => pure ()
    | .copyBytes d _ n | .zeroBytes d n => match slotAt c sa d with
      | some (s, o) => st := st.insert s ((st.getD s 0) ||| bitsOf o n)
      | none => pure ()
    | _ => pure ()
  return (st, bad)

/-- The value of a condition known from the variables assigned one constant (`while true` loops branch on one). -/
def constOf (k : Std.HashMap String Nat) : Ex → Option Nat
  | .int _ v => some v
  | .var x => k.get? x
  | .conv _ _ a | .bitcast _ _ a => constOf k a
  | .cmp .ne _ a (.int _ 0) => (constOf k a).map fun v => if v != 0 then 1 else 0
  | .cmp .eq _ a (.int _ 0) => (constOf k a).map fun v => if v == 0 then 1 else 0
  | _ => none

/-- The successors of a block; a branch on a known condition has one. -/
def succs (k : Std.HashMap String Nat) : List Codegen.St → List String
  | [] => []
  | s :: rest => (match s with
    | .goto l => [l]
    | .branch c a b => match constOf k c with
      | some v => if v != 0 then [a] else [b]
      | none => [a, b]
    | .switch _ _ arms d => d :: arms.map fun (a : Codegen.Arm) => match a with | .mk _ l => l
    | _ => []) ++ succs k rest

/-- The uninitialised loads of a function: `(slot, offset)`. -/
def uninit (c : Ctx) (f : Codegen.Func) : List (String × Nat × String) := Id.run do
  let .mk _ _ _ _ _ slots entry blocks := f
  if slots.isEmpty then return []
  let sizes : Std.HashMap String Nat := slots.foldl (fun m (s : Codegen.Slot) => match s with | .mk n sz _ => m.insert n sz) {}
  let sa := slotVars c blocks
  -- variables assigned exactly once, from a constant
  let mut count : Std.HashMap String Nat := {}
  let mut konst0 : Std.HashMap String Nat := {}
  for b in blocks do
    match b with
    | .mk _ ss => for st in ss do
      match st with
      | .set x e =>
        count := count.insert x ((count.getD x 0) + 1)
        match constOf {} e with
        | some v => konst0 := konst0.insert x v
        | none => pure ()
      | _ => pure ()
  let konst := konst0.filter fun x _ => count.getD x 0 == 1
  let bs : Array (String × List Codegen.St) := (blocks.map fun (b : Codegen.Block) => match b with | .mk l ss => (l, ss)).toArray
  let idx : Std.HashMap String Nat := bs.zipIdx.foldl (fun m ((l, _), i) => m.insert l i) {}
  let top : Std.HashMap String Nat := sizes.fold (fun m s n => m.insert s (ones n)) {}
  -- IN states: entry starts empty, the rest at top until reached
  let mut ins : Array (Option (Std.HashMap String Nat)) := Array.replicate bs.size none
  match idx.get? entry with
  | some e => ins := ins.setIfInBounds e (some {})
  | none => return []
  let mut work : List Nat := (idx.get? entry).toList
  let mut fuel := bs.size * (sizes.size * 64 + 8) + 64
  while fuel > 0 do
    fuel := fuel - 1
    match work with
    | [] => fuel := 0
    | i :: rest =>
      work := rest
      let some (some st) := ins[i]? | continue
      let some (_, ss) := bs[i]? | continue
      let (out, _) := flowBlock c sa sizes st ss
      for l in succs konst ss do
        match idx.get? l with
        | none => pure ()
        | some j =>
          let old := (ins[j]?).getD none
          let new := match old with
            | none => out
            | some o => o.fold (fun m s v => m.insert s (v &&& (out.getD s 0))) ({} : Std.HashMap String Nat)
          let same := match old with
            | none => false
            | some o => o.fold (fun acc s v => acc && new.getD s 0 == v) true
          unless same do
            ins := ins.setIfInBounds j (some new)
            work := work ++ [j]
  let _ := top
  let mut bad : List (String × Nat × String) := []
  for i in [0:bs.size] do
    match ins[i]?, bs[i]? with
    | some (some st), some (_, ss) => bad := bad ++ (flowBlock c sa sizes st ss).2
    | _, _ => pure ()
  return bad.eraseDups

/-! ## A program -/

/-- The summary of one lowered function, given its callees' summaries. -/
def summarize (summaries : Std.HashMap String Summary) (sym : String) (decls : List Codegen.Decl) : Summary := Id.run do
  let mut callee : Std.HashMap String (String × Bool) := {}
  let mut data : Std.HashMap String String := {}
  let mut trap := ""
  let mut func : Option Codegen.Func := none
  for d in decls do
    match d with
    | .externFunc n l _ _ => if l == "nyn_trap" then trap := n else callee := callee.insert n (l, summaries.contains l)
    | .externData n l => data := data.insert n ("extern " ++ l)
    | .data n l _ _ m => data := data.insert n ((if m then "static " else "const ") ++ l)
    | .func f => func := some f
    | _ => pure ()
  let some f := func | return {}
  let .mk _ _ _ params _ slots _ blocks := f
  let c : Ctx := ⟨callee, data, slots.foldl (fun h (s : Codegen.Slot) => match s with | .mk n _ _ => h.insert n) {},
    summaries, trap⟩
  let mut s : St' := {}
  for (p, j) in params.zipIdx do
    match p with
    | .mk n _ => s := addProv s n (({} : Roots).insert s!"param {j}")
  let stmtsAll : List Codegen.St := blocks.foldl (fun acc (b : Codegen.Block) => match b with | .mk _ ss => acc ++ ss) []
  let mut rounds := 0
  s := { s with changed := true }
  while s.changed && rounds < 32 do
    rounds := rounds + 1
    s := { s with changed := false }
    s := stmtsAll.foldl (stmt c) s
  let unin := uninit c f
  let srcs := unin.foldl (fun acc (sl, o, how) => acc.insert ("uninit", s!"{sym} {sl}+{o} {how}")) s.sources
  let clean (r : Roots) : Std.HashSet String := r.fold (fun acc x =>
    if x == "frame" then acc else if x == "via frame" then acc.insert "unknown" else acc.insert x) {}
  return { writes := s.writes.fold (fun acc r h => acc.insert s!"{r} ({h})") {}, reads := clean s.reads,
           ret := clean s.ret, sources := srcs }

/-- The summaries of a program's functions: callees first, repeated until nothing changes (at most `rounds`). -/
def program (syms : Array String) (lowered : Array (Option (List Codegen.Decl))) (rounds : Nat := 12) :
    Std.HashMap String Summary := Id.run do
  let pairs := syms.zip lowered
  let mut sums : Std.HashMap String Summary := pairs.foldl (fun m (s, o) => if o.isSome then m.insert s {} else m) {}
  -- the write targets are kept as "root (how)" in summaries; callers map the root part
  let mut changed := true
  let mut r := 0
  while changed && r < rounds do
    changed := false
    r := r + 1
    let raw := sums.map fun _ sm =>
      let ws : Std.HashSet String := sm.writes.fold (fun acc w => acc.insert ((w.splitOn " (").headD w)) {}
      { sm with writes := ws }
    for (s, o) in pairs do
      match o with
      | none => pure ()
      | some decls =>
        let new := summarize raw s decls
        let old := (sums.get? s).getD {}
        if new.size != old.size then
          changed := true
        sums := sums.insert s new
  return sums

end NynPlugin.Nmir3Fx

namespace NynPlugin.Nmir3Fx

/-! ## Fixtures: one small program per source class

Each fixture is a lowered program (functions in `Codegen` form, as `NynPlugin.lowerFn` gives them) and the function
whose summary must show the class.  `fixtureCheck` runs them; the pure fixture must show no source and its write. -/

open Codegen

def u32T : Ty := .uint 32
def fnOf (sym : String) (params : List Var) (slots : List Slot) (ext : List Decl) (ss : List Codegen.St) : List Decl :=
  ext ++ [.func (.mk ("N_" ++ sym) sym u32T params [Var.mk "r0" u32T] slots "entry" [.mk "entry" ss])]
def ext (n : String) : Decl := .externFunc ("X_" ++ n) n u32T []
def callRet (n : String) : List Codegen.St := [.set "r0" (.call ("X_" ++ n) []), .ret (.var "r0")]

/-- `(class, program, function)`: the summary of `function` must name `class`. -/
def fixtures : List (String × Array (String × Option (List Decl)) × String) :=
  let one (cls sym : String) := (cls, #[("f", some (fnOf "f" [] [] [ext sym] (callRet sym)))], "f")
  let wire (cls sym : String) :=
    (cls, #[(sym, some (fnOf sym [] [] [] [.ret (.int u32T 1)])),
            ("user", some (fnOf "user" [] [] [ext sym] (callRet sym)))], "user")
  [one "clock" "nyn_trace_ticks", one "random" "rand", one "thread-order" "nyn_work_dispatch", one "host" "cosf",
   one "unclassified" "mystery_host",
   wire "file" "nyn.program.wire.decode_file_loaded", wire "gpu-order" "nyn.program.wire.decode_rendered",
   wire "clock" "nyn.program.wire.decode_event",
   ("uninit", #[("f", some (fnOf "f" [] [Slot.mk "s0" 4 4] []
      [.set "r0" (.load u32T (.var "s0")), .ret (.var "r0")]))], "f")]

/-- The pure fixture: stores through its pointer parameter after initialising its own stack object; no source. -/
def pureFixture : Array (String × Option (List Decl)) :=
  #[("g", some (fnOf "g" [Var.mk "a0" .ptr] [Slot.mk "s0" 4 4] []
      [.store u32T (.var "s0") (.int u32T 7), .set "r0" (.load u32T (.var "s0")),
       .store u32T (.offset (.var "a0") (.int (.sint 64) 4)) (.var "r0"), .ret (.var "r0")]))]

/-- The fixtures' results: one line each, and whether all hold. -/
def fixtureCheck : List String × Bool := Id.run do
  let mut lines : List String := []
  let mut ok := true
  for (cls, prog, f) in fixtures do
    let sums := program (prog.map (·.1)) (prog.map (·.2))
    let srcs := ((sums.get? f).map (·.sources.toList)).getD []
    let hit := srcs.any (·.1 == cls)
    ok := ok && hit
    lines := lines ++ [s!"{if hit then "ok" else "MISSING"} {cls}: {f} sources {srcs}"]
  let sums := program (pureFixture.map (·.1)) (pureFixture.map (·.2))
  let g := (sums.get? "g").getD {}
  let pureOk := g.sources.isEmpty && g.writes.contains "param 0 (overwrite)"
  ok := ok && pureOk
  lines := lines ++ [s!"{if pureOk then "ok" else "WRONG"} pure: g sources {g.sources.toList} writes {g.writes.toList}"]
  return (lines, ok)

end NynPlugin.Nmir3Fx
