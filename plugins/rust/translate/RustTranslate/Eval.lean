import Noema.Core.Machine
import Noema.Authority.Host
import RustTranslate.StdStandIn
/-!
# Running translated definitions on the reference machine (WG-6441)

A `Lib` is the translated definitions and declarations of a workspace.  `Lib.program` makes it a kernel `Program`; the
standard-library items it calls come from `StandIn.forName` (the agreement run only).  `callFn` applies a definition
to literal arguments and runs the machine; the result is rendered the way the Rust harness renders it, so the two
outputs compare as text.
-/
namespace RustTranslate
open Noema

structure Lib where
  defs : Std.HashMap DefId DefDecl := {}
  types : Std.HashMap TypeId TypeDecl := {}

def synthType (t : TypeId) : Option TypeDecl :=
  if t == neverName then some ⟨0, []⟩
  else if t.startsWith "rust.tuple." then
    ((t.drop 11).toString.toNat?).map fun n => ⟨n, [⟨"Tuple", (List.range n).map Ty.tvar⟩]⟩
  else none

def Lib.lookupDef (l : Lib) (w : World) (d : DefId) : Option DefDecl :=
  match l.defs.get? d with
  | some x => some x
  | none =>
    match StandIn.helpers.find? (·.1 == d) with
    | some (_, x) => some x
    | none => StandIn.forName d (w.stdDisplay.getD (d.splitOn "@").head! "")

def Lib.program (l : Lib) (w : World) : Program :=
  { type? := fun t => match l.types.get? t with
      | some x => some x
      | none => match StandIn.types.find? (·.1 == t) with
        | some (_, x) => some x
        | none => synthType t,
    -- the host effect operations (WG-6519): the only effects a translated program performs
    eff? := fun op => Noema.Authority.hostEffects.lookup op,
    def? := l.lookupDef w }

/-- Every definition reachable from `root`, or the first name that has no definition. -/
def Lib.reach (l : Lib) (w : World) (root : DefId) : Except String (List DefId) := Id.run do
  let mut seen : Std.HashMap DefId Unit := {}
  let mut work : List DefId := [root]
  for _ in [0:200000] do
    match work with
    | [] => return .ok (seen.toList.map (·.1))
    | d :: rest =>
      work := rest
      if seen.contains d then continue
      match l.lookupDef w d with
      | none => return .error d
      | some dd =>
        seen := seen.insert d ()
        work := refsOf dd.body ++ work
  return .error "too many definitions"

def hexOf (bs : ByteArray) : String :=
  String.join (bs.toList.map fun b =>
    let h := (Nat.toDigits 16 b.toNat)
    String.ofList (if h.length < 2 then '0' :: h else h))

def u128Of (lo hi : UInt64) : Nat := lo.toNat + 2 ^ 64 * hi.toNat

/-- The text the Rust harness prints for a value. -/
def litStr : Lit → String
  | .int i => toString i
  | .bool b => toString b
  | .str s => hexOf s.toUTF8
  | .unit => "()"
  | .u64 v => toString v.toNat
  | .u8 v => toString v.toNat
  | .u16 v => toString v.toNat
  | .u32 v => toString v.toNat
  | .i32 v => toString (IntWidth.i32.toInt v.toNat)
  | .i64 v => toString (IntWidth.i64.toInt v.toNat)
  | .i8 v => toString (IntWidth.i8.toInt v.toNat)
  | .i16 v => toString (IntWidth.i16.toInt v.toNat)
  | .u128 lo hi => toString (u128Of lo hi)
  | .i128 lo hi => toString (IntWidth.i128.toInt (u128Of lo hi))
  | .char c => toString c.val.toNat
  | .f32 b => "0x" ++ hexOf ⟨(List.range 4).toArray.map fun i => (b >>> (UInt32.ofNat (8 * (3 - i)))).toUInt8⟩
  | .f64 b => "0x" ++ hexOf ⟨(List.range 8).toArray.map fun i => (b >>> (UInt64.ofNat (8 * (7 - i)))).toUInt8⟩
  | .bytes b => hexOf b

mutual
def valueStr : Value → String
  | Value.lit l => litStr l
  | Value.clo _ _ => "<closure>"
  | Value.con t k args => t ++ "#" ++ toString k ++ "(" ++ valuesStr args ++ ")"
  | Value.arr xs => "[" ++ valuesStr xs.toList ++ "]"
def valuesStr : List Value → String
  | [] => ""
  | [v] => valueStr v
  | v :: vs => valueStr v ++ "," ++ valuesStr vs
end

def callExpr (name : DefId) (args : List Lit) : Expr :=
  match args with
  | [] => .app (.ref name []) (.lit .unit)
  | _ => args.foldl (fun f a => .app f (.lit a)) (.ref name [])

/-- Run `name args` and render the outcome: the value, `PANIC` for a structured failure, and a tagged marker for the
outcomes that mean the translation or the harness is wrong. -/
def callFn (P : Program) (name : DefId) (args : List Lit) (fuel : Nat) (heap : Bool := false)
    (heap0 : Expr := .ref "rust.heap.empty" []) : String :=
  -- a body that threads the heap takes the empty heap last and returns the result with the final heap
  let e := if heap then Expr.app (callExpr name args) heap0 else callExpr name args
  match (run P fuel (Config.start e)).1 with
  | Outcome.value v =>
    match heap, v with
    | true, Value.con _ 0 [r, _] => valueStr r
    | _, _ => valueStr v
  | Outcome.failed _ => "PANIC"
  | Outcome.stuck w => "STUCK " ++ w
  | Outcome.exhausted _ => "FUEL"
  | Outcome.request op _ _ => "EFFECT " ++ op

/-- The heap of a run with nothing stated but the schedule of its threads (WG-6545, `89b_inputs.nm`). -/
def heapWithSchedule (sched : List Nat) : Expr :=
  let arr := sched.foldl (fun acc n => Expr.prim (.arrPush .u64) [acc, .lit (IntWidth.u64.lit n)]) (Expr.prim (.arrEmpty .u64) [])
  .app (.ref "rust.heap.start" [])
    (.app (.app (.ref "rust.std.h.inputs_with_schedule" []) (.ref "rust.std.h.inputs_none" [])) arr)

/-- The schedules a body that runs threads is run under: the sequential one, all ones, alternating, and a seeded
pseudo-random one (xorshift); 64 moves each, then the first enabled thread. -/
def corpusSchedules : List (List Nat) :=
  let xs := (List.range 64).foldl (fun (acc : List Nat × Nat) _ =>
    let x1 := acc.2 ^^^ ((acc.2 <<< 13) % 4294967296)
    let x2 := x1 ^^^ (x1 >>> 17)
    let x3 := (x2 ^^^ ((x2 <<< 5) % 4294967296)) % 4294967296
    (acc.1 ++ [x3 % 7], x3)) ([], 2463534242)
  [[], List.replicate 64 1, (List.range 64).map (· % 2), xs.1]

end RustTranslate
