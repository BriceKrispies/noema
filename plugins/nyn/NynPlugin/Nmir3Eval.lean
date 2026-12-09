import Std.Data.HashMap
import Noema.Core.Machine
import Noema.Core.Check
import NynPlugin.Nmir3
/-!
# `NynPlugin.Nmir3Eval`: running and checking layer-3 definitions of NMIR (WG-6646)

The kernel `Program` of a translated NMIR program (the runtime definitions, the types, the host effect and every
translated function), the type check of each definition (`Noema.Check.infer`), and the evaluation of one function on
the reference machine (`Noema.runFast`) from recorded inputs: argument words, the memory regions, the image addresses
and the host's answers in order.  Pure.
-/
namespace NynPlugin.Nmir3

open Noema

/-- The kernel program of a translation: lookups over the types, the effect and the definitions. -/
def kernelProgram (defs : Std.HashMap DefId DefDecl) : Program :=
  let types : Std.HashMap TypeId TypeDecl := typeDecls.foldl (fun m (k, v) => m.insert k v) {}
  { type? := types.get?
    eff? := fun e => if e == effHost then some hostDecl else none
    def? := defs.get? }

/-- The same program with fresh frames filled with `fill` (see `pushDef`). -/
def kernelProgramFill (defs : Std.HashMap DefId DefDecl) (fill : UInt8) : Program :=
  kernelProgram (defs.insert pushId (pushDefFill fill))

/-- Every definition of a translation: the runtime and each translated function. -/
def defsOf (p : Prog) : Std.HashMap DefId DefDecl :=
  let rt : Std.HashMap DefId DefDecl := runtimeDefs.foldl (fun m (k, v) => m.insert k v) {}
  p.fns.foldl (fun m (s, r) => match r with
    | .ok d => m.insert (fnDefId p.program s) d
    | .error _ => m) rt

/-- The type check of one definition: its body has its declared type, with no free variables and no effects beyond
its own latent ones. -/
def checkDef (P : Program) (d : DefDecl) : Except String Unit :=
  match Check.infer P [] [] d.body with
  | .ok t => if t = d.ty then .ok () else .error s!"type {t} is not the declared {d.ty}"
  | .error e => .error (reprStr e)

/-! ## Recorded inputs and outcomes -/

/-- A memory region: base address, bytes, writable. -/
structure Region where
  base : Nat
  data : ByteArray
  writable : Bool

/-- An answer of the host to a request: the result word and the memory after it. -/
structure Answer where
  word : Nat
  mem : Array Region

/-- What a run ends in. -/
inductive Outcome where
  | ret (word : Nat) (mem : Array Region)
  | failed (msg : String)
  /-- a host request with no recorded answer left: the symbol and the argument words -/
  | request (symbol : String) (args : Array Nat)
  | outOfFuel
  | stuck (why : String)

def regionE (r : Region) : Expr :=
  .con tRegion [] 0 [.lit (.u64 (UInt64.ofNat r.base)), .lit (.bytes r.data), .lit (.bool r.writable)]

def wordsE (ws : Array Nat) : Expr :=
  ws.foldl (fun acc w => .prim (.arrPush .u64) [acc, .lit (.u64 (UInt64.ofNat w))]) (.prim (.arrEmpty .u64) [])

def memE (rs : Array Region) : Expr :=
  rs.foldl (fun acc r => .prim (.arrPush regionTy) [acc, regionE r]) (.prim (.arrEmpty regionTy) [])

def regionV (r : Region) : Value :=
  .con tRegion 0 [.lit (.u64 (UInt64.ofNat r.base)), .lit (.bytes r.data), .lit (.bool r.writable)]

def memV (rs : Array Region) : Value := .arr (rs.map regionV)

def wordOf : Value → Option Nat
  | .lit (.u64 w) => some w.toNat
  | _ => none

def regionOf : Value → Option Region
  | .con _ 0 [.lit (.u64 b), .lit (.bytes d), .lit (.bool w)] => some ⟨b.toNat, d, w⟩
  | _ => none

def memOf : Value → Option (Array Region)
  | .arr vs => vs.mapM regionOf
  | _ => none

def wordsOf : Value → Option (Array Nat)
  | .arr vs => vs.mapM wordOf
  | _ => none

/-- Run `fn` (a definition id) on argument words, memory, `sp` and image; host requests are answered from `answers`
in order.  `fuel` bounds the machine steps of the whole run. -/
def evalFn (P : Program) (fn : DefId) (args : Array Nat) (mem : Array Region) (sp : Nat) (img : Array Nat)
    (answers : List Answer) (fuel : Nat) : Outcome × Nat := Id.run do
  let call : Expr := .con tCall [] 0 [wordsE args, memE mem, .lit (.u64 (UInt64.ofNat sp)), wordsE img]
  let mut cfg := Config.start (.app (.ref fn []) call)
  let mut left := answers
  let mut used := 0
  let mut rounds := answers.length + 1
  let mut out : Outcome := .outOfFuel
  while rounds > 0 do
    rounds := rounds - 1
    let (o, n) := runFast P (fuel - used) cfg
    used := used + n
    match o with
    | .value (.con _ 0 [w, m]) =>
      out := match wordOf w, memOf m with
        | some w, some m => .ret w m
        | _, _ => .stuck "result shape"
      rounds := 0
    | .value _ => out := .stuck "result shape"; rounds := 0
    | .failed msg => out := .failed msg; rounds := 0
    | .stuck why => out := .stuck why; rounds := 0
    | .exhausted _ => out := .outOfFuel; rounds := 0
    | .request _ arg k =>
      match left with
      | a :: rest =>
        left := rest
        cfg := resume k (.con tRet 0 [.lit (.u64 (UInt64.ofNat a.word)), memV a.mem])
      | [] =>
        out := match arg with
          | .con _ 0 [.lit (.str s), ws, _] => .request s ((wordsOf ws).getD #[])
          | _ => .request "?" #[]
        rounds := 0
  return (out, used)

end NynPlugin.Nmir3
