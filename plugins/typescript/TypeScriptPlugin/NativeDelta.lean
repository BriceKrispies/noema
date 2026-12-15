import Lean.Data.Json
import Noema.Lang.Kernel

/-! Structural edit sites in a native definition (WG-7070). Paths refer to the
elaborated body, including generated nodes and binders. A site alone says
nothing about whether a TypeScript source occurrence can reproduce it. -/
namespace TypeScriptPlugin.NativeDelta
open Noema

private structure Scan where
  rows : Array Lean.Json := #[]
  refusal : Option String := none

private def reject (s : Scan) (path reason : String) : Scan :=
  { s with refusal := some s!"writer.typescript.lower.unsupported {path}: {reason}" }

private def site {α : Type} [BEq α] (inventory : Bool) (s : Scan) (path kind : String)
    (render : α → String) (a b : α) : Scan :=
  if !inventory && a == b then s
  else
    let fields : List (String × Lean.Json) :=
      [("path", .str path), ("kind", .str kind), ("old", .str (render a))]
    let fields := if inventory then fields else ("value", .str (render b)) :: fields
    { s with rows := s.rows.push (Lean.Json.mkObj fields) }

private def literal (inventory : Bool) (s : Scan) (path : String) (a b : Lit) : Scan :=
  match a, b with
  | .f64 x, .f64 y => site inventory s path "number" (fun n : UInt64 => toString n.toNat) x y
  | .int x, .int y => site inventory s path "integer" toString x y
  | .bool x, .bool y => site inventory s path "boolean" toString x y
  | .bytes x, .bytes y =>
    -- Preserve UTF-16LE code units, including unpaired surrogates. Odd-sized
    -- buffers used as internal keys cannot denote JavaScript strings.
    if x.size % 2 == 0 && y.size % 2 == 0 then
      site inventory s path "string" (fun bs : ByteArray => Lang.hexOfBytes bs.data.toList) x y
    else if x == y then s else reject s path "incomplete UTF-16 code unit"
  | _, _ => if a == b then s else reject s path "unsupported literal change"

mutual
private def walk (inventory : Bool) (s : Scan) (path : String) (a b : Expr) : Scan :=
  if s.refusal.isSome then s else
  match a, b with
  | .var i, .var j => site inventory s path "var" toString i j
  | .lit x, .lit y => literal inventory s path x y
  | .ref d ts, .ref d' ts' =>
    if ts == ts' then site inventory s path "ref" id d d'
    else reject s path "reference type arguments changed"
  | .fn t es u x, .fn t' es' u' y =>
    if t == t' && es == es' && u == u' then walk inventory s (path ++ ".fn.body") x y
    else reject s path "function type or effects changed"
  | .app f x, .app g y =>
    let s := walk inventory s (path ++ ".app.fn") f g
    walk inventory s (path ++ ".app.arg") x y
  | .letE x u, .letE y v =>
    let s := walk inventory s (path ++ ".let.value") x y
    walk inventory s (path ++ ".let.body") u v
  | .con t ts k xs, .con t' ts' k' ys =>
    if t == t' && ts == ts' && k == k' then
      walkList inventory s (path ++ ".con.arg") 0 xs ys
    else reject s path "constructor or type arguments changed"
  | .case x xs, .case y ys =>
    let s := walk inventory s (path ++ ".case.scrut") x y
    walkList inventory s (path ++ ".case.alt") 0 xs ys
  | .prim p xs, .prim q ys =>
    if p.sig == q.sig then
      let s := site inventory s (path ++ ".prim.op") "prim" (fun op : Prim => (Lang.toTerm op).render) p q
      walkList inventory s (path ++ ".prim.arg") 0 xs ys
    else reject s path "primitive signature changed"
  | .ite c t e, .ite c' t' e' =>
    let s := walk inventory s (path ++ ".ite.cond") c c'
    let s := walk inventory s (path ++ ".ite.then") t t'
    walk inventory s (path ++ ".ite.else") e e'
  | .perform op x, .perform op' y =>
    if op == op' then walk inventory s (path ++ ".perform.arg") x y
    else reject s path "effect operation changed"
  | .fail t m, .fail t' m' =>
    if t == t' && m == m' then s else reject s path "failure type or message changed"
  | _, _ => reject s path "expression shape changed"
termination_by structural a

private def walkList (inventory : Bool) (s : Scan) (path : String) (i : Nat)
    (xs ys : List Expr) : Scan :=
  if s.refusal.isSome then s else
  match xs, ys with
  | [], [] => s
  | x :: rest, y :: more =>
    let s := walk inventory s s!"{path}[{i}]" x y
    walkList inventory s path (i + 1) rest more
  | _, _ => reject s s!"{path}[{i}]" "child count changed"
termination_by structural xs
end

/-- All changes in traversal order, or the first unaccounted difference.
The caller checks the enclosing declaration and decides which edits can be inverted. -/
def changes (a b : Expr) : Except String (List Lean.Json) :=
  let s := walk false {} "body" a b
  match s.refusal with
  | some reason => .error reason
  | none => .ok s.rows.toList

/-- Inventory uses the same paths and representations as the delta. Comparing
a body with itself keeps every structural check reflexive. -/
def leaves (a : Expr) : List Lean.Json :=
  (walk true {} "body" a a).rows.toList

end TypeScriptPlugin.NativeDelta
