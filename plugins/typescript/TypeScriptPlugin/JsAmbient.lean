import TypeScriptPlugin.JsTree
import TypeScriptPlugin.Census
/-!
# Ambient declarations: the structural check (WG-6978, hardened by review)

A declaration file (`.d.ts`) and a `declare module`/`declare global` block declare bindings of the host boundary
(`TypeScriptPlugin.JsHost`); they contain no runnable code. That is a property to verify from the tree, not to assume
from the file name (the ingestion rule: a byte nothing explains is a named refusal, and a runtime statement in a
declaration file is runtime syntax like anywhere else).

`declarationsOnly t f` holds of a `.d.ts` file of the project when no node of the file is a runtime statement or
runtime expression outside a type subtree, and no declaration carries an initializer or a body. Initializers are
detected structurally from the exported children (`hasInit`): the TSX1 export does not emit an `EqualsToken` child
for declarations, so a token search always misses; instead the value children beyond the declared name (and its
type) are counted per declaration kind, including binding-element defaults. A file that fails is not accounted here
at all: its nodes take the ordinary layer-3 verdicts (refused by name where nothing translates them), so a runtime
statement inside a `.d.ts` still refuses by name.

Type suppression (`inType`) is careful about the two mixed kinds: value wrappers (`as`, `!`, `satisfies`, type
assertion) are transparent — their operand is runtime syntax, only their type child is type-level — and an
`ExpressionWithTypeArguments` suppresses only its type arguments, never its expression child (a heritage clause
`extends mixin()` runs `mixin()`).

`declModule t n` is the same check for one `declare module`/`declare global` subtree in any file.
-/
namespace TypeScriptPlugin.JsAmbient

open TypeScriptPlugin.Export TypeScriptPlugin.JsTree TypeScriptPlugin.Census

/-- Runtime statement kinds: no occurrence outside a type subtree in a declaration-only subtree. `Block` is a
function, method or accessor body (a module body is `ModuleBlock`). `ImportEqualsDeclaration` (`import r =
require("m")`) is a runtime module binding, refused by name outside this check as well. -/
def runtimeStmtKinds : List String :=
  ["ExpressionStatement", "ReturnStatement", "IfStatement", "ForStatement", "ForOfStatement", "ForInStatement",
   "WhileStatement", "DoStatement", "ThrowStatement", "TryStatement", "SwitchStatement", "LabeledStatement",
   "BreakStatement", "ContinueStatement", "DebuggerStatement", "EmptyStatement", "Block",
   "ImportEqualsDeclaration"]

/-- Runtime expression kinds: no occurrence outside a type subtree. A heritage clause's expression is
`ExpressionWithTypeArguments` over qualified names, which these kinds do not include. A regular-expression literal
is runtime syntax (its engine runs), and a decorator is an expression evaluated at class definition. -/
def runtimeExprKinds : List String :=
  ["CallExpression", "NewExpression", "BinaryExpression", "PrefixUnaryExpression", "PostfixUnaryExpression",
   "ConditionalExpression", "TemplateExpression", "TaggedTemplateExpression", "ObjectLiteralExpression",
   "ArrayLiteralExpression", "AwaitExpression", "YieldExpression", "DeleteExpression", "TypeOfExpression",
   "VoidExpression", "ElementAccessExpression", "ParenthesizedExpression", "ArrowFunction", "FunctionExpression",
   "ClassExpression", "SpreadElement", "SpreadAssignment", "ThisKeyword", "SuperKeyword",
   "RegularExpressionLiteral", "Decorator"]

/-- The descendants of a node (itself included), by the tree's children. -/
def subtreeF : Nat → Tree → Nat → List NodeRec
  | 0, _, _ => []
  | fuel + 1, t, id =>
    match t.node? id with
    | none => []
    | some n => n :: (t.children id).flatMap fun c => subtreeF fuel t c.id

def subtree (t : Tree) (id : Nat) : List NodeRec := subtreeF (t.nodes.size + 1) t id

/-- The value wrappers: erased from meaning, but their operand is runtime syntax and only their type child is
type-level, so they never suppress the runtime kinds below them. -/
def wrapperKindsA : List String :=
  ["AsExpression", "NonNullExpression", "SatisfiesExpression", "TypeAssertionExpression"]

/-- Whether a child is type-level syntax (an annotation, a type argument, a type-only token). -/
def isTypeChild (t : Tree) (c : NodeRec) : Bool :=
  let parentKind := ((t.node? c.parent).map (·.kind)).getD ""
  erasedIn parentKind c.kind && !wrapperKindsA.contains c.kind

/-- The children of a node that carry value meaning: not tokens, not type syntax, not modifier keywords. -/
def valueKidsA (t : Tree) (id : Nat) : List NodeRec :=
  (t.children id).filter fun c =>
    !isTypeChild t c && !(c.kind.endsWith "Token") && !(c.kind.endsWith "Keyword")

/-- Whether a node lies inside a type subtree: an erased kind among its ancestors, with two refinements (review):
value wrappers are transparent (walk continues past them), and an `ExpressionWithTypeArguments` ancestor
suppresses only when this node is under one of its type-argument children, never under its expression child. -/
def inTypeUp : Nat → Tree → NodeRec → Bool
  | 0, _, _ => false
  | fuel + 1, t, n =>
    if n.parent == 0 || n.parent == n.id then false
    else match t.node? n.parent with
      | none => false
      | some p =>
        if wrapperKindsA.contains p.kind then inTypeUp fuel t p
        else if p.kind == "ExpressionWithTypeArguments" then
          -- under a type argument: type-level; under the expression child (the first child): never suppressed
          match (t.children p.id).head? with
          | some e => e.id != n.id
          | none => inTypeUp fuel t p
        else if erasedKinds.contains p.kind then true
        else inTypeUp fuel t p

def inType (t : Tree) (n : NodeRec) : Bool := inTypeUp (t.nodes.size + 1) t n

/-- Whether a binding element (`{a = 1}`, `{a: b = 1}`) carries a default: its value children are an optional
property name, the bound name or pattern, and then an initializer if present. The two-child case is a shorthand
(`{copy = base}`: bound name, then an initializer of any kind, an identifier included) or a rename (`{a: b}`:
property name, then the bound name); they are distinguished as in `JsTranslate.shorthandResolved`, by declaration
position: in a shorthand the first child's symbol is declared by this element (its declaration file and start are
the element's), in a rename the first child's symbol is declared elsewhere (at the type's property) and the
second child is the bound name. A pattern as first child is the bound name, so a second value child is its
initializer. Three value children are always property, bound name and initializer. -/
def bindingElemInit (t : Tree) (n : NodeRec) : Bool :=
  match valueKidsA t n.id with
  | [_, _, _] => true
  | [x, _] =>
    if x.kind == "ObjectBindingPattern" || x.kind == "ArrayBindingPattern" then true
    else if x.kind == "Identifier" && x.sym != 0 then
      match t.syms[x.sym - 1]? with
      | some r => r.declFile == n.file && r.declPos == n.start
      | none => false
    else false
  | _ => false

/-- Whether a declaration node carries an initializer, detected from the exported value children (the export
emits no `EqualsToken` child for declarations): the value children beyond the declared name (and its type, and
any modifier) are an initializer. Per kind: `VariableDeclaration`, `PropertyDeclaration`, `Parameter` and
`EnumMember` have the name first (a binding pattern for the first and third), so a second value child is an
initializer; `BindingElement` is `bindingElemInit`. -/
def hasInit (t : Tree) (n : NodeRec) : Bool :=
  match n.kind with
  | "VariableDeclaration" | "PropertyDeclaration" | "Parameter" | "EnumMember" =>
    (valueKidsA t n.id).length ≥ 2
  | "BindingElement" => bindingElemInit t n
  | _ => false

/-- Whether one node is runtime syntax a declaration-only subtree may not hold: a runtime statement or expression
outside a type subtree, or an initializer on a variable, property, enum member, parameter or binding element (a
function or method body is a `Block`, already a runtime statement kind). -/
def badNode (t : Tree) (n : NodeRec) : Bool :=
  if inType t n then false
  else if runtimeStmtKinds.contains n.kind || runtimeExprKinds.contains n.kind then true
  else if ["VariableDeclaration", "PropertyDeclaration", "EnumMember", "Parameter", "BindingElement"].contains n.kind &&
      hasInit t n then true
  else false

/-- Whether a subtree holds no runtime syntax (see `badNode`). -/
def subtreeDeclOnly (t : Tree) (id : Nat) : Bool :=
  (subtree t id).all fun n => !badNode t n

/-- Whether the project file `f` is a declaration file holding declarations only (WG-6978): the name says `.d.ts`
and the tree verifies it. -/
def declarationsOnly (t : Tree) (f : Nat) : Bool :=
  (t.fileName f).endsWith ".d.ts" &&
    (match t.sfOf.get? f with
     | some sf => subtreeDeclOnly t sf
     | none => false)

/-- Whether `n` is a `declare module`/`declare global` declaration whose subtree holds declarations only. -/
def declModule (t : Tree) (n : NodeRec) : Bool :=
  n.kind == "ModuleDeclaration" && (t.children n.id).any (·.kind == "DeclareKeyword") && subtreeDeclOnly t n.id

end TypeScriptPlugin.JsAmbient
