import Noema.Graph.Canon
import Noema.Ingest.CallComposition
import Noema.Ingest.IR
import Noema.Ingest.ScalarCoverage

/-!
# Signed execution of extracted natural arithmetic (WG-7228)

Erasing a natural parameter to a kernel integer admits negative arguments.
The extension below interprets the extracted terms directly on those integers.
Only on the nonnegative image is the original Lean function a specification.
The two calls on that image use exactly the same program, key and arguments.
-/
namespace Noema.Ingest.SignedApplication
open Noema.Parallel FormalCoverage

/-- The subtraction guard compares the original operands, including their signs. -/
def sub (x y : Int) : Int := if x ≤ y then 0 else x - y

private def operation : String → List Int → Option Int
  | "Nat.add", [x, y] => some (x + y)
  | "Nat.mul", [x, y] => some (x * y)
  | "Nat.sub", [x, y] => some (sub x y)
  | "Nat.div", [x, y] => some (x / y)
  | "Nat.mod", [x, y] => some (x % y)
  | "Nat.succ", [x] => some (x + 1)
  | _, _ => none

private abbrev Bindings := List (String × Int)
private abbrev Resolve := String → List Int → Option Int

mutual
private def term (resolve : Resolve) (env : Bindings) : IngestTerm → Option Int
  | .var x => env.lookup x
  | .natLit n => some (.ofNat n)
  | .letE x value body => do
    let n ← term resolve env value
    term resolve ((x, n) :: env) body
  | .prim op args => do operation op (← arguments resolve env args)
  | .call target [] args => do resolve target (← arguments resolve env args)
  | _ => none
private def arguments (resolve : Resolve) (env : Bindings) : List IngestTerm → Option (List Int)
  | [] => some []
  | a :: rest => do return (← term resolve env a) :: (← arguments resolve env rest)
end

private def bindArgs : List (String × IngestTy) → List Int → Bindings → Option Bindings
  | [], [], env => some env
  | (x, .nat) :: ps, n :: ns, env => bindArgs ps ns ((x, n) :: env)
  | _, _, _ => none

/-- Depth counts nested source calls. There is no bound on argument magnitude. -/
def eval (ds : List IngestDecl) : Nat → String → List Int → Option Int
  | 0, _, _ => none
  | depth + 1, name, args => do
    let some (.func _ [] ps .nat body) := ds.find? (·.name == name) | none
    term (eval ds depth) (← bindArgs ps args []) body

def encode (x : Int) : Value := .lit (.int x)

variable {P : Program} {env : List Value} {a b : Expr} {x y : Int}

theorem ev_add (ha : Ev P env a (encode x)) (hb : Ev P env b (encode y)) :
    Ev P env (.prim .intAdd [a, b]) (encode (x + y)) :=
  ev_prim2 ha hb rfl

theorem ev_mul (ha : Ev P env a (encode x)) (hb : Ev P env b (encode y)) :
    Ev P env (.prim .intMul [a, b]) (encode (x * y)) :=
  ev_prim2 ha hb rfl

theorem ev_sub (ha : Ev P env a (encode x)) (hb : Ev P (encode x :: env) b (encode y)) :
    Ev P env (.letE a (.letE b (.ite (.prim .intLe [.var 1, .var 0])
      (.lit (.int 0)) (.prim .intSub [.var 1, .var 0])))) (encode (sub x y)) := by
  refine ev_let ha (ev_let hb (ev_ite (b := decide (x ≤ y)) ?_ ?_))
  · exact ev_prim2 (ev_var rfl) (ev_var rfl) rfl
  · by_cases h : x ≤ y
    · simp only [sub, h, decide_true, ↓reduceIte]
      exact ev_lit
    · simp only [sub, h, decide_false, Bool.false_eq_true, ↓reduceIte]
      exact ev_prim2 (ev_var rfl) (ev_var rfl) rfl

def unarySpec (f : Int → Int) (d : DefDecl) : FunctionSpec where
  Input := Int
  Output := Int
  exampleInput := 0
  domains := [.int]
  codomain := .int
  arguments x := [encode x]
  result := encode
  source _ := f
  translation := d

def binarySpec (f : Int → Int → Int) (d : DefDecl) : FunctionSpec where
  Input := Int × Int
  Output := Int
  exampleInput := (0, 0)
  domains := [.int, .int]
  codomain := .int
  arguments p := [encode p.1, encode p.2]
  result := encode
  source _ p := f p.1 p.2
  translation := d

variable {s : Snapshot} {key : ObjId} {src : SourceDecl} {d : DefDecl}

/-- A checked encoding and the live lookup at this key uniquely identify
the definition. No reduction of other entries in the slice is required. -/
theorem resolve {raw : Canon.Bytes} (bytes : Canon.encObject (.defn d) = raw)
    (pin : (s.get? key).map Canon.encObject = some raw) : s.toProgram.def? key = some d := by
  obtain ⟨obj, found, enc⟩ := Option.map_eq_some_iff.mp pin
  rw [Canon.encObject_injective (enc.trans bytes.symm)] at found
  simp only [Snapshot.toProgram, found]

private theorem image {args : List Value} {z : Int} {n : Nat}
    (signed : ∃ fuel, (run P fuel (callConfig key args)).1 = .value (encode z))
    (natural : ∃ fuel, (run P fuel (callConfig key args)).1 = .value (natValue n)) :
    z = Int.ofNat n := by
  obtain ⟨_, h⟩ := signed
  exact Lit.int.inj (Value.lit.inj (call_unique natural h))

/-- The signed machine domain is exhaustive. Determinism relates its restriction
to the independently proved source program on every Lean natural. -/
theorem unary {f : Int → Int} {g : Nat → Nat}
    (mono : d.params = 0) (sig : d.ty = .arrow .int [] .int)
    (machine : UnaryCall s.toProgram key encode encode f)
    (natural : UnaryCall s.toProgram key natValue natValue g) :
    AllInputs s key src (unarySpec f d) ∧ ∀ n, f (.ofNat n) = Int.ofNat (g n) := by
  refine ⟨?_, fun n => image (machine.run (.ofNat n)) (natural.run n)⟩
  exact {
    monomorphic := mono
    signature := sig
    saturated := by simp [unarySpec]
    noCallbacks := by simp [unarySpec]
    argumentData := by
      intro x v mem
      obtain rfl := List.mem_singleton.mp mem
      rfl
    resultData := by intro; rfl
    inputs := by simp [Function.Injective, unarySpec, encode]
    outputs := fun _ _ h => Lit.int.inj (Value.lit.inj h)
    wellTyped := fun x => intArgs_iff.mpr ⟨x, rfl⟩
    exhaustive := fun _ => intArgs_iff.mp
    resultTyped := fun y => .lit (l := .int y)
    agrees := machine.run }

/-- Binary arguments include mixed signs in both orders. -/
theorem binary {f : Int → Int → Int} {g : Nat → Nat → Nat}
    (mono : d.params = 0) (sig : d.ty = .arrow .int [] (.arrow .int [] .int))
    (machine : BinaryCall s.toProgram key encode encode encode f)
    (natural : BinaryCall s.toProgram key natValue natValue natValue g) :
    AllInputs s key src (binarySpec f d) ∧
      ∀ n m, f (.ofNat n) (.ofNat m) = Int.ofNat (g n m) := by
  refine ⟨?_, fun n m => image (machine.run (.ofNat n) (.ofNat m)) (natural.run n m)⟩
  exact {
    monomorphic := mono
    signature := sig
    saturated := by simp [binarySpec]
    noCallbacks := by simp [binarySpec]
    argumentData := by
      intro p v mem
      rcases List.mem_cons.mp mem with rfl | h
      · rfl
      · obtain rfl := List.mem_singleton.mp h
        rfl
    resultData := by intro; rfl
    inputs := by
      rintro ⟨a,b⟩ ⟨c,d⟩ h
      simpa [binarySpec, encode] using h
    outputs := fun _ _ h => Lit.int.inj (Value.lit.inj h)
    wellTyped := fun p => .cons (.lit (l := .int p.1)) (intArgs_iff.mpr ⟨p.2, rfl⟩)
    exhaustive := by
      intro vs h
      cases h with
      | cons head tail =>
        obtain ⟨x, rfl⟩ := head.int_inv
        obtain ⟨y, rfl⟩ := intArgs_iff.mp tail
        exact ⟨(x, y), rfl⟩
    resultTyped := fun y => .lit (l := .int y)
    agrees := fun p => machine.run p.1 p.2 }

end Noema.Ingest.SignedApplication
