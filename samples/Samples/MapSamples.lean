import Noema.Lib.MapBalance
/-!
# Finite-map samples for semantic ingestion (WG-6259)

Concrete uses of `Noema.Lib.Map` over integer and string keys, in the ingest subset.  `noema-ingest`
translates them to kernel definitions and checks each call against the Lean value.
-/
namespace Samples.Maps

open Noema.Lib

def intMap (xs : List Int) : Map Int Int :=
  xs.foldl (fun t x => Map.insert intCmp t x (x * 2)) Map.empty

def intFind (t : Map Int Int) (k : Int) : Option Int := Map.find? intCmp t k

def strMap (xs : List String) : Map String Nat :=
  xs.foldl (fun t x => Map.insert strCmp t x x.length) Map.empty

def strFind (t : Map String Nat) (k : String) : Option Nat := Map.find? strCmp t k

def intSize (xs : List Int) : Nat := Map.size (intMap xs)

def intProbe (xs : List Int) (k : Int) : Option Int := intFind (intMap xs) k

def strProbe (xs : List String) (k : String) : Option Nat := strFind (strMap xs) k

def rangeInt : Nat → List Int
  | 0 => []
  | n + 1 => Int.ofNat n :: rangeInt n

/-- Number of the `m` lookups of `k` in `t` that find a value (each lookup is a full `find?`). -/
def hitsOn (t : Map Int Int) (k : Int) : Nat → Nat
  | 0 => 0
  | m + 1 => (match Map.find? intCmp t k with
    | none => 0
    | some _ => 1) + hitsOn t k m

/-- `m` insertions of `k` into `t`, each followed by a lookup of `k` in the new map. -/
def insOn (t : Map Int Int) (k : Int) : Nat → Nat
  | 0 => 0
  | m + 1 => (match Map.find? intCmp (Map.insert intCmp t k 0) k with
    | none => 0
    | some _ => 1) + insOn t k m

/-- Builds the map of keys `0 … n-1`, then runs `m` lookups of `k`. -/
def hitsLoop (n m : Nat) (k : Int) : Nat := hitsOn (intMap (rangeInt n)) k m

/-- Builds the map of keys `0 … n-1`, then runs `m` insertions of `k` (each with a lookup). -/
def insLoop (n m : Nat) (k : Int) : Nat := insOn (intMap (rangeInt n)) k m

end Samples.Maps
