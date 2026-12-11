import Noema.Lib.Regex.Matcher
import Noema.Core.Machine
import Std.Data.HashMap
/-!
# Running the shared matcher from a host (WG-6696)

The matcher of `Noema.Regex.Matcher` is a set of kernel definitions. A dialect's plugin that interprets bodies in its own
host language (not as kernel definitions) runs it here: `Node.toValue` is the node as a machine value, `program` the
matcher's definitions for a dialect's `Params`, and `scan` the first match at or after a position, as the list of the
captures (group, start, end), group 0 first. Nothing here names a language.

Strings are lists of UTF-16 code units; the matcher takes them as little-endian bytes.
-/
namespace Noema.Regex.Run

open Noema Noema.Regex

/-- The node as the machine value of the engine's `regex.Node` (constructor order as in `Noema.Regex.types`). -/
def Node.toValue : Node → Value
  | .empty => .con nodeId 0 []
  | .char u => .con nodeId 1 [.lit (.int u)]
  | .any d => .con nodeId 2 [.lit (.bool d)]
  | .set neg items => .con nodeId 3 [.lit (.bool neg), .arr (items.map itemValue).toArray]
  | .seq xs => .con nodeId 4 [.arr (xs.attach.map fun ⟨x, _⟩ => Node.toValue x).toArray]
  | .alt xs => .con nodeId 5 [.arr (xs.attach.map fun ⟨x, _⟩ => Node.toValue x).toArray]
  | .group i n => .con nodeId 6 [.lit (.int i), Node.toValue n]
  | .rep lazy mn mx gs n =>
    let maxI : Int := match mx with
      | some m => (m : Int)
      | none => -1
    let groupVs : List Value := gs.map (fun (g : Nat) => Value.lit (Lit.int (g : Int)))
    .con nodeId 7 [.lit (.bool lazy), .lit (.int (mn : Int)), .lit (.int maxI), .arr groupVs.toArray, Node.toValue n]
  | .bol m => .con nodeId 8 [.lit (.bool m)]
  | .eol m => .con nodeId 9 [.lit (.bool m)]
  | .wordb neg => .con nodeId 10 [.lit (.bool neg)]
  | .look neg n => .con nodeId 11 [.lit (.bool neg), Node.toValue n]
  | .backref i => .con nodeId 12 [.lit (.int i)]
where
  itemValue : Item → Value
    | .range lo hi => .con itemId 0 [.lit (.int lo), .lit (.int hi)]
    | .cls k neg => .con itemId 1 [.lit (.int k.code), .lit (.bool neg)]

/-- The little-endian bytes of UTF-16 code units. -/
def unitsLE (us : List Nat) : ByteArray :=
  us.foldl (fun (acc : ByteArray) (u : Nat) => (acc.push (u % 256).toUInt8).push ((u / 256) % 256).toUInt8) ByteArray.empty

/-- The program of the matcher's definitions for the parameters `p`, under the prefix `pre`. `swapLazy` is the mutation
of the mutation fixture: greedy and lazy quantifiers exchanged. -/
def program (p : Params) (pre : String) (swapLazy : Bool := false) : Program :=
  let m : Std.HashMap DefId DefDecl :=
    (Matcher.defs p pre swapLazy).foldl (fun (acc : Std.HashMap DefId DefDecl) (d : DefId × DefDecl) => acc.insert d.1 d.2) {}
  { type? := fun ty => (Noema.Regex.types.find? (·.1 == ty)).map (·.2)
    eff? := fun _ => none
    def? := fun d => m.get? d }

/-- The captures of a successful scan, as (group, start, end) triples, the newest first as the engine keeps them. -/
def capsOf : Value → Option (List (Nat × Int × Int))
  | .con _ 0 [] => some []
  | .con _ 1 [.lit (.int g), .lit (.int s), .lit (.int e), rest] =>
    (capsOf rest).map fun r => (g.toNat, s, e) :: r
  | _ => none

/-- The first match of `node` at or after `st` (only at `st` when `sticky`) in the units `us`: none, or the captures with
the newest first (group 0, the whole match, is the head). A refusal is the machine's failure, never a value. -/
def scan (P : Program) (pre : String) (us : List Nat) (node : Node) (st : Nat) (sticky : Bool) (fuel : Nat) :
    Except String (Option (List (Nat × Int × Int))) :=
  let args : List Value := [.lit (.bytes (unitsLE us)), Node.toValue node, .lit (.int st), .lit (.bool sticky)]
  let target : Expr := .ref (pre ++ ".scan") []
  let n := args.length
  let e := (List.range n).foldl (fun (acc : Expr) (i : Nat) => .app acc (.var (n - 1 - i))) target
  match (Noema.run P fuel (.eval e args.reverse [])).1 with
  | .value (.con _ 0 []) => .ok none
  | .value (.con _ 1 [caps]) =>
    match capsOf caps with
    | some cs => .ok (some cs)
    | none => .error "regex.refused.engine-result"
  | .value _ => .error "regex.refused.engine-result"
  | .failed m => .error ("regex.refused.engine-failed " ++ m)
  | .stuck w => .error ("regex.refused.engine-stuck " ++ w)
  | .exhausted _ => .error "regex.refused.engine-fuel"
  | .request _ _ _ => .error "regex.refused.engine-request"

/-- The span of group `g` in a scan's captures: the newest entry of the group, none when it never took part. -/
def groupSpan (caps : List (Nat × Int × Int)) (g : Nat) : Option (Nat × Nat) :=
  match caps.find? (·.1 == g) with
  | some (_, s, e) => if s < 0 then none else some (s.toNat, e.toNat)
  | none => none

end Noema.Regex.Run
