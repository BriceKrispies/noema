import Samples.MapSamples
/-!
# Sample definitions for semantic ingestion (WG-6222)

Ordinary Lean programs in the supported subset (see `NoemaShell/Ingest.lean`), plus deliberately
unsupported definitions (`floatScale`, `shout`, `usesFloat`).  This module is not imported by
`Noema`; it is built as the `Samples` library and linked into `noema-ingest`, which runs these
functions directly to compare against the ingested kernel definitions.
-/
namespace Samples

def fact : Nat → Nat
  | 0 => 1
  | n + 1 => (n + 1) * fact n

def fib : Nat → Nat
  | 0 => 0
  | 1 => 1
  | n + 2 => fib n + fib (n + 1)

def sumList : List Nat → Nat
  | [] => 0
  | x :: xs => x + sumList xs

def doubleAll (xs : List Nat) : List Nat := xs.map (fun x => x * 2)

def keepBig (xs : List Nat) : List Nat := xs.filter (fun x => decide (x > 3))

def length' {α : Type} : List α → Nat
  | [] => 0
  | _ :: xs => length' xs + 1

inductive Tree where
  | leaf : Tree
  | node : Tree → Nat → Tree → Tree

def Tree.size : Tree → Nat
  | .leaf => 0
  | .node l _ r => l.size + 1 + r.size

def Tree.insert (t : Tree) (k : Nat) : Tree :=
  match t with
  | .leaf => .node .leaf k .leaf
  | .node l x r =>
    if k < x then .node (l.insert k) x r
    else if x < k then .node l x (r.insert k)
    else t

def Tree.contains : Tree → Nat → Bool
  | .leaf, _ => false
  | .node l x r, k => if k = x then true else if k < x then l.contains k else r.contains k

def Tree.ofList : List Nat → Tree
  | [] => .leaf
  | x :: xs => (Tree.ofList xs).insert x

def Tree.toList : Tree → List Nat
  | .leaf => []
  | .node l x r => l.toList ++ [x] ++ r.toList

def subSat (a b : Nat) : Nat := a - b
def divNat (a b : Nat) : Nat := a / b
def modNat (a b : Nat) : Nat := a % b
def divInt (a b : Int) : Int := a / b
def modInt (a b : Int) : Int := a % b
def absDiff (a b : Int) : Nat := (a - b).natAbs
def isEven (n : Nat) : Bool := n % 2 == 0
def both (a b : Bool) : Bool := a && !b
def greet (s : String) : String := "hello, " ++ s
def nameLen (s : String) : Nat := s.length
def sameName (a b : String) : Bool := a == b

/-! Arrays (WG-6253): Lean `Array` is the kernel's `array`. -/

/-- `#[0, 1, ..., n-1]` by pushes. -/
def arrRange : Nat → Array Nat
  | 0 => #[]
  | n + 1 => (arrRange n).push n

def arrSumGo (a : Array Nat) : Nat → Nat → Nat
  | 0, acc => acc
  | n + 1, acc => arrSumGo a n (acc + a.getD n 0)

/-- Sum by index with `getD`. -/
def arrSum (a : Array Nat) : Nat := arrSumGo a a.size 0

def arrGetOpt (a : Array Nat) (i : Nat) : Option Nat := a[i]?

/-- `setIfInBounds` (also `set!`, whose compiled code additionally prints a panic message) leaves
the array unchanged out of bounds. -/
def arrBump (a : Array Nat) (i : Nat) : Array Nat := a.setIfInBounds i (a.getD i 0 + 100)

def arrOfList (l : List Nat) : Array Nat := l.toArray

def arrLit (n : Nat) : Array Nat := #[n, n + 1, 7]

def arrNames (a : Array String) : Nat := (a.push "x").size

def arrFlags (n : Nat) : Array Bool := Array.replicate n true

/-- `Array.toList` then `List.map` (WG-6406). -/
def arrToListMap (a : Array Nat) : List Nat := a.toList.map (fun x => x * 2)

/-- `Array.toList` then a `match` on the list (WG-6406). -/
def arrHead (a : Array Nat) : Nat :=
  match a.toList with
  | [] => 0
  | x :: _ => x

/-- The constructor and a `match` on the structure `Array` (WG-6406). -/
def arrMk (l : List Nat) : Array Nat := Array.mk l

def arrMatch (a : Array Nat) : Nat :=
  match a with
  | ⟨[]⟩ => 0
  | ⟨x :: xs⟩ => x + xs.length

/-- `Int` has a built-in representation: a `match` on its constructors (WG-6406). -/
def intCase (i : Int) : Nat :=
  match i with
  | .ofNat k => k + 1
  | .negSucc k => k * 10

/-- Not ingestible: `Float`. -/
def floatScale (x : Float) : Float := x * 2.5

/-- Not ingestible: `IO`. -/
def shout (s : String) : IO Unit := IO.println s

/-- Not ingestible: calls an unsupported definition. -/
def usesFloat (n : Nat) : Nat := (floatScale n.toFloat).toUInt64.toNat

end Samples
