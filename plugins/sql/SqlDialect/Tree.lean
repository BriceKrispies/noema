import Noema.Layer1.Nsyn
/-!
# SQL syntax trees, decoded (WG-6552)

The layer-1 tree of a corpus SQL file: the NSYN blob `nsyn-export` writes (`plugins/sql/layer1/trees`), decoded by
`Noema.Layer1.Nsyn` and rebuilt from its pre-order items into nested nodes. Each node's kind is the grammar's code,
named by the kind table `plugins/sql/layer1/sql.kinds` (`kindNames`). Nothing here reads SQL text: the tree is the
only source of statement structure, and a file whose blob holds ERROR or MISSING nodes keeps its bytes and is not
read as a tree at all (`hasError`, the rule of `plugins/syntax/FORMAT.md`).
-/
namespace SqlDialect.Tree
open Noema.Layer1

inductive Node where
  | token (kind : Nat) (text : ByteArray)
  | gap (text : ByteArray)
  | missing (kind : Nat)
  | branch (kind : Nat) (kids : List Node)

mutual
  def buildAt : Nat → Array Item → Nat → Option (Node × Nat)
    | 0, _, _ => none
    | fuel + 1, items, i =>
      match items[i]? with
      | none => none
      | some it =>
        match it.form with
        | .token => some (.token it.kind it.text, i + 1)
        | .gap => some (.gap it.text, i + 1)
        | .missing => some (.missing it.kind, i + 1)
        | .branch => (buildKids fuel items (i + 1) it.count []).map fun (kids, j) => (.branch it.kind kids, j)
        | .region => none
  def buildKids : Nat → Array Item → Nat → Nat → List Node → Option (List Node × Nat)
    | _, _, i, 0, acc => some (acc.reverse, i)
    | 0, _, _, _ + 1, _ => none
    | fuel + 1, items, i, n + 1, acc =>
      match buildAt fuel items i with
      | none => none
      | some (nd, j) => buildKids fuel items j n (nd :: acc)
end

/-- The root node of a decoded tree (the first item). -/
def root (t : Tree) : Option Node :=
  -- the fuel bounds the path to any item: each step costs one unit, and a path passes at most the items before it at
  -- each level, so twice the item count is enough
  (buildAt (2 * t.items.size + 2) t.items 0).map (·.1)

mutual
  /-- Whether a node or any node below it is MISSING (an inserted zero-width node) or ERROR. -/
  def hasError : Node → Bool
    | .token _ _ => false
    | .gap _ => false
    | .missing _ => true
    | .branch _ kids => hasErrorKids kids
  def hasErrorKids : List Node → Bool
    | [] => false
    | k :: ks => hasError k || hasErrorKids ks
end

/-- The kind name table of the grammar (`sql.kinds`: code, named flag, name per line). -/
def kindNamesOf (text : String) : Array String :=
  let rows := (text.splitOn "
").filterMap fun l =>
    match l.splitOn "	" with
    | [c, _, n] => c.toNat?.map fun code => (code, n)
    | _ => none
  (rows.foldl (fun (a : Array String) (cn : Nat × String) =>
    a.setIfInBounds cn.1 cn.2) (Array.replicate (rows.foldl (fun m r => max m (r.1 + 1)) 0) "?"))

/-- Source text of a token or gap, when it is UTF-8. -/
def textOf (b : ByteArray) : String := (String.fromUTF8? b).getD "<non-utf8>"

mutual
  /-- The tree as indented lines: kind name, then the token text. -/
  def render (names : Array String) (depth : Nat) : Node → List String
    | .token k t => [String.ofList (List.replicate (2 * depth) ' ') ++ (names.getD k "?") ++ " " ++ (textOf t).quote]
    | .gap t => [String.ofList (List.replicate (2 * depth) ' ') ++ "gap " ++ (textOf t).quote]
    | .missing k => [String.ofList (List.replicate (2 * depth) ' ') ++ "MISSING " ++ (names.getD k "?")]
    | .branch k kids =>
      (String.ofList (List.replicate (2 * depth) ' ') ++ (names.getD k "?")) :: renderKids names (depth + 1) kids
  def renderKids (names : Array String) (depth : Nat) : List Node → List String
    | [] => []
    | k :: ks => render names depth k ++ renderKids names depth ks
end

end SqlDialect.Tree
