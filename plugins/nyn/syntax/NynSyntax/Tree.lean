import NynSyntax.Lex
/-!
# Nyn syntax trees: tokens grouped by brackets (WG-6469)

A slice of a nyn file is held as a forest of nodes.  A `leaf` is one token of the lossless lexer (`Lex.lean`):
its kind and its exact bytes, whitespace and comments included.  A `branch` is a bracket group: its children are
the opening bracket, the contents and the closing bracket (an unclosed group has no closing bracket), so
printing a forest is the concatenation of its leaves' texts.

Grouping never rejects anything: a closing bracket that does not close the innermost open group is an ordinary
leaf; groups still open at the end of the slice end there.
-/
namespace NynSyntax

mutual
inductive Node where
  | leaf (kind : Nat) (text : ByteArray)
  | branch (kind : Nat) (kids : Nodes)
inductive Nodes where
  | nil
  | cons (head : Node) (tail : Nodes)
end

mutual
def Node.print (o : ByteArray) : Node → ByteArray
  | .leaf _ t => o ++ t
  | .branch _ ks => Nodes.print o ks
def Nodes.print (o : ByteArray) : Nodes → ByteArray
  | .nil => o
  | .cons h t => Nodes.print (Node.print o h) t
end

def Nodes.ofList (xs : List Node) : Nodes := xs.foldr .cons .nil

def isOpen (t : Tok) : Option Nat :=
  if t.kind != kPunct || t.text.size != 1 then none
  else
    let c := (t.text[0]?.getD default)
    if c == 40 then some kParen else if c == 91 then some kBracket else if c == 123 then some kBrace else none

def isClose (t : Tok) : Option Nat :=
  if t.kind != kPunct || t.text.size != 1 then none
  else
    let c := (t.text[0]?.getD default)
    if c == 41 then some kParen else if c == 93 then some kBracket else if c == 125 then some kBrace else none

/-- Group a token sequence by brackets. -/
def group (toks : Array Tok) : Nodes := Id.run do
  -- frames: (group kind, children so far in reverse); the bottom frame has kind 99 and is the root
  let mut stack : List (Nat × List Node) := [(99, [])]
  for t in toks do
    match isOpen t with
    | some k => stack := (k, [Node.leaf t.kind t.text]) :: stack
    | none =>
      match isClose t, stack with
      | some k, (fk, acc) :: (pk, pacc) :: rest =>
        if k == fk && fk != 99 then
          stack := (pk, Node.branch fk (Nodes.ofList (Node.leaf t.kind t.text :: acc).reverse) :: pacc) :: rest
        else
          stack := (fk, Node.leaf t.kind t.text :: acc) :: (pk, pacc) :: rest
      | _, (fk, acc) :: rest => stack := (fk, Node.leaf t.kind t.text :: acc) :: rest
      | _, [] => pure ()
  -- close what is still open
  for _ in [0:toks.size + 1] do
    match stack with
    | (fk, acc) :: (pk, pacc) :: rest =>
      stack := (pk, Node.branch fk (Nodes.ofList acc.reverse) :: pacc) :: rest
    | _ => pure ()
  match stack with
  | [(_, acc)] => return Nodes.ofList acc.reverse
  | _ => return .nil

/-- The nodes of a slice of source bytes. -/
def nodesOf (b : ByteArray) : Nodes := group (lex b)

end NynSyntax
