import Noema.Core.Machine

/-! Bounded reference evaluation for executable Lean agreements. Each
accepted transition is a Noema step. Limits only cause refusal, never
truncation or replacement of a machine value. -/
namespace LeanElab.BoundedEval
open Noema

private def fits : Value → Bool
  | .lit (.str s) => s.utf8ByteSize ≤ 1048576
  | .lit (.bytes b) => b.size ≤ 1048576
  | .lit (.int n) => n.natAbs.log2 < 4096
  | .arr xs => xs.size ≤ 65536
  | _ => true

/-- Check the length before the allocation, including a resumed primitive
whose first argument has already been evaluated. -/
private def permits : Config → Bool
  | .ret v frames => fits v && match frames with
    | .primArgs (.arrMake _) [] _ _ :: _ | .primArgs .bytesMake [] _ _ :: _ =>
      match v with
      | .lit (.int n) => 0 ≤ n && n ≤ 65536
      | _ => false
    | .primArgs (.arrMake _) [.lit (.int n)] _ [] :: _
    | .primArgs .bytesMake [.lit (.int n)] _ [] :: _ => 0 ≤ n && n ≤ 65536
    | _ => true
  | _ => true

/-- Count escaped UTF-8 bytes without building the encoded string. A
control character uses at most six bytes including its escape prefix. -/
private def escapedBytes (s : String) : Nat :=
  s.foldl (fun n c =>
    if c == '"' || c == '\\' then n + 1
    else if c.toNat < 32 then n + 5 else n) s.utf8ByteSize

/-- Count every occurrence before expanding shared subtrees into data or
JSON. Reserve each child when queued, so even a wide array of arrays cannot
grow the worklist beyond the remaining node budget. In addition to the raw
payload limit, bound the rendered result including hexadecimal buffers,
decimal integers and 64 bytes per node for tags, delimiters and fixed-width
literals. -/
private def boundedResult (root : Value) : Bool := Id.run do
  let mut work := [(root,512)]
  let mut free := 16383
  let mut payload := 0
  let mut wire := 0
  for _ in [:16384] do
    let (x,depth) :: rest := work | return true
    if depth == 0 || !fits x then return false
    work := rest
    wire := wire + 64
    match x with
    | .con name k xs =>
      payload := payload + name.utf8ByteSize
      if payload > 2097152 || xs.length > free then return false
      wire := wire + escapedBytes name + k.log2 / 3 + 1
      free := free - xs.length
      for child in xs do work := (child,depth-1) :: work
    | .arr xs =>
      if xs.size > free then return false
      free := free - xs.size
      for child in xs do work := (child,depth-1) :: work
    | .lit (.str s) =>
      payload := payload + s.utf8ByteSize
      wire := wire + escapedBytes s
    | .lit (.bytes b) =>
      payload := payload + b.size
      wire := wire + 2 * b.size
    | .lit (.int n) =>
      let bytes := n.natAbs.log2 / 8 + 1
      payload := payload + bytes
      wire := wire + 3 * bytes + 1
    | .lit (.u128 ..) | .lit (.i128 ..) => payload := payload + 16
    | .lit _ => payload := payload + 8
    | .clo .. => return false
    if payload > 2097152 || wire > 4194304 then return false
  return work.isEmpty

/-- Count large primitive results as they are produced. The individual
limits alone would still allow a fold to retain many large buffers.
Reading an argument or traversing an existing constructor costs no copy. -/
private def bulkCost : Config → Config → Nat
  | .ret _ (.primArgs (.arrGet _) _ _ [] :: _), _
  | .ret _ (.primArgs (.arrFold ..) _ _ [] :: _), _
  | .ret _ (.primArgs (.arrFoldK ..) _ _ [] :: _), _
  | .ret _ (.primArgs (.arrMapK ..) _ _ [] :: _), _ => 0
  | .ret _ (.primArgs (.arrMap ..) [.arr xs] _ [] :: _), _ => 8 * xs.size
  | .ret _ (.primArgs _ _ _ [] :: _), .ret v _ =>
    match v with
    | .lit (.str s) => s.utf8ByteSize
    | .lit (.bytes b) => b.size
    | .arr xs => 8 * xs.size
    | _ => 0
  | _,_ => 0

private def runAux (prog : Program) : Nat → Config → Nat → Option Value
  | 0, _, _ => none
  | fuel + 1, current, bulk =>
    if permits current then
      match Noema.step prog current with
      | .next next =>
        let used := bulk + bulkCost current next
        if used ≤ 67108864 then runAux prog fuel next used else none
      | .done value => if boundedResult value then some value else none
      | _ => none
    else none

/-- Accept only a finished first-order result of the reference machine.
The caller still checks its machine type and source carrier. -/
def run (prog : Program) (cfg : Config) : Option Value :=
  runAux prog 20000 cfg 0

private theorem runAux_sound {p : Program} {fuel bulk : Nat} {c : Config} {v : Value}
    (h : runAux p fuel c bulk = some v) : (Noema.run p fuel c).1 = .value v := by
  induction fuel generalizing c bulk with
  | zero => simp [runAux] at h
  | succ fuel ih =>
    rw [runAux] at h
    split at h <;> try contradiction
    cases hs : Noema.step p c <;> simp only [hs] at h
    case next next =>
      split at h <;> try contradiction
      rw [Noema.run, hs]
      exact ih h
    case done value =>
      split at h <;> try contradiction
      cases h
      rw [Noema.run, hs]
    all_goals contradiction

/-- The resource checks can refuse a run. Every accepted value is the result
of the same configuration on the reference machine. -/
theorem run_sound {p : Program} {c : Config} {v : Value} (h : run p c = some v) :
    ∃ fuel, (Noema.run p fuel c).1 = .value v :=
  ⟨20000, runAux_sound (bulk := 0) h⟩

end LeanElab.BoundedEval
