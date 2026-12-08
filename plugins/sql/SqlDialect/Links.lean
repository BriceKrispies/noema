import SqlDialect.Tree
/-!
# Statement links from the SQL layer-1 tree (WG-6552)

Each top-level `statement` of a corpus SQL file whose own subtree has no ERROR or MISSING node is linked to the
tables and columns it defines, reads or writes. The rules read the tree only (node kinds from `sql.kinds`), per
statement kind:

| statement | defines | writes | reads |
|---|---|---|---|
| `create_table` | the table (its first object reference), its columns (each `column_definition`) | | the tables after the first (foreign-key targets) |
| `create_index` | the index, on its table; its fields are read | | the index fields |
| `create_view` | the view | | the object references (tables) and fields |
| `alter_table` | the added column (`add_column`) of the table | the table | |
| `update` | | the relation's table and the assigned columns | the other fields |

A top-level node that is not a `statement` (an ERROR node, such as the `PRAGMA` and `CREATE TRIGGER` of `schema.sql`,
which tree-sitter-sequel 0.3.13 does not parse) is a named refusal, not a link. The checker (`Main`) compares each link
with the oracle dump of its file (`expected/file-*.txt`) or the migration history (`expected/history.txt`).
-/
namespace SqlDialect.Links
open SqlDialect.Tree

/-- The link of one statement: its ordinal in the file, its kind, and the tables and columns it touches. -/
structure Link where
  ord : Nat
  kind : String
  defines : List String
  writes : List String
  reads : List String
  deriving Repr

/-- Why a top-level node gives no link. -/
inductive Refusal where
  | errorNode (ord : Nat)
  | errorInside (ord : Nat)
  deriving Repr

def kindName (nm : Array String) : Node → String
  | .token k _ => nm.getD k ""
  | .gap _ => "gap"
  | .missing k => "MISSING " ++ nm.getD k ""
  | .branch k _ => nm.getD k ""

/-- A column of a table, qualified. -/
def qual (table col : String) : String := table ++ "." ++ col

def tokText : Node → String
  | .token _ t => textOf t
  | _ => ""

mutual
  /-- The nodes of a given kind name under (and including) a node, in pre-order. -/
  def findAll (nm : Array String) (want : String) : Node → List Node
    | .branch k kids => (if nm.getD k "" == want then [.branch k kids] else []) ++ findKids nm want kids
    | .token k t => if nm.getD k "" == want then [.token k t] else []
    | .gap _ => []
    | .missing k => if nm.getD k "" == want then [.missing k] else []
  def findKids (nm : Array String) (want : String) : List Node → List Node
    | [] => []
    | k :: ks => findAll nm want k ++ findKids nm want ks
end

/-- The identifiers under a node, in order. -/
def idsOf (nm : Array String) (n : Node) : List String :=
  (findAll nm "identifier" n).map tokText

/-- The name of the table an object reference names, one per `object_reference` under the node. -/
def objRefsOf (nm : Array String) (n : Node) : List String :=
  (findAll nm "object_reference" n).map fun r => (idsOf nm r).headD ""

/-- The column a `field` names (its last identifier, so a qualified `t.c` gives `c`). -/
def fieldsOf (nm : Array String) (n : Node) : List String :=
  (findAll nm "field" n).map fun f => ((idsOf nm f).getLast?).getD ""

/-- The column each `column_definition` under the node defines (its first identifier). -/
def colDefsOf (nm : Array String) (n : Node) : List String :=
  (findAll nm "column_definition" n).map fun c => (idsOf nm c).headD ""

/-- The body of a statement: its first branch child. -/
def bodyOf : Node → Option Node
  | .branch _ kids => kids.find? fun k => match k with
    | .branch _ _ => true
    | _ => false
  | _ => none

/-- The link of one statement, from its body. -/
def linkOf (nm : Array String) (ord : Nat) (stmt : Node) : Option Link := do
  let body ← bodyOf stmt
  let kind := kindName nm body
  let table := (objRefsOf nm body).headD ""
  match kind with
  | "create_table" =>
    let cols := colDefsOf nm body
    pure { ord, kind, defines := [table] ++ cols.map (qual table), writes := [],
           reads := (objRefsOf nm body).drop 1 }
  | "create_index" =>
    let idx := (idsOf nm body).headD ""
    pure { ord, kind, defines := [idx], writes := [], reads := [table] ++ (fieldsOf nm body).map (qual table) }
  | "create_view" =>
    let view := (idsOf nm body).headD ""
    pure { ord, kind, defines := [view], writes := [], reads := objRefsOf nm body }
  | "alter_table" =>
    let cols := colDefsOf nm body
    pure { ord, kind, defines := cols.map (qual table), writes := [table], reads := [] }
  | "update" =>
    let assigned := (findAll nm "assignment" body).map fun a => (fieldsOf nm a).headD ""
    pure { ord, kind, defines := [], writes := [table] ++ assigned.map (qual table),
           reads := (fieldsOf nm body).filter (!assigned.contains ·) |>.map (qual table) }
  | _ => none

/-- The statements of a tree, linked or refused, in file order. -/
def linksOf (nm : Array String) (root : Node) : List (Except Refusal Link) :=
  match root with
  | .branch _ kids =>
    -- comments, separators and gaps are trivia; a statement is a branch named `statement`; any other branch
    -- (an ERROR node is a branch with no grammar name) is a top-level refusal
    let tops := kids.filter fun k => match k with
      | .branch _ _ => true
      | .token kk _ => let n := nm.getD kk ""; n != "comment" && n != ";"
      | _ => false
    (tops.zipIdx).map fun (k, i) =>
      match k with
      | .branch _ _ =>
        if kindName nm k == "statement" then
          if hasError k then .error (.errorInside i)
          else match linkOf nm i k with
            | some l => .ok l
            | none => .error (.errorInside i)
        else .error (.errorNode i)
      | _ => .error (.errorNode i)
  | _ => []

end SqlDialect.Links
