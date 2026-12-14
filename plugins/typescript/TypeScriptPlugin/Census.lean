import Std.Data.HashMap
import TypeScriptPlugin.Export
/-!
# Census of the TypeScript export (WG-6541, WG-6618)

Every node of the checked program gets one verdict, and the verdict of a runtime node is the one JavaScript layer 3
gives it (`TypeScriptPlugin.JsCensus.verdictMap`): one source of truth, no census-side list of refusals.

| class | meaning |
|---|---|
| `lexical` | tokens, identifiers and literal tokens; the value of a literal is its exact value (the `TEXT` record); a token has no meaning of its own, its parent gives it one |
| `erased` | type-level syntax and wrappers that do not change a value (`as`, `!`, `satisfies`, type declarations, `void` in a type, type arguments, parenthesized types) and type-only tokens (the definite-assignment `!`) |
| `translated` | runtime syntax that layer 3 translated: inside a translated function or module constant, a module record that links, or a host-boundary/ambient declaration entry (a verified declaration file or `declare` subtree, WG-6978) |
| `refused` | runtime syntax that layer 3 refuses: the JavaScript refusal name, and the location of the refusal that layer 3 gives |

Refusals are named `js.refused.<name>`, as layer 3 names them. Nothing is classed `refused` here by its kind alone.
-/
namespace TypeScriptPlugin.Census

open TypeScriptPlugin.Export

/-- The syntax class of a node kind, without its context. -/
inductive Syn where
  | lexical
  | erased
  | runtime
  deriving BEq, Repr

/-- The census class of a node. -/
inductive Cls where
  | lexical
  | erased
  | translated
  | refused
  deriving BEq, Repr

def Cls.name : Cls → String
  | .lexical => "lexical"
  | .erased => "erased"
  | .translated => "translated"
  | .refused => "refused"

/-- The verdict of a node: its class, and for a refused node the JavaScript refusal name and its location. -/
structure Verdict where
  cls : Cls
  name : String := ""
  loc : String := ""
  deriving BEq, Repr

/-- Runtime keywords and tokens: they carry a meaning of their own (`this`, `new`, `import`, `await`, `typeof`, ...). -/
def semanticTokens : List String :=
  ["ThisKeyword", "SuperKeyword", "NewKeyword", "ImportKeyword", "ExportKeyword", "DefaultKeyword",
   "ConstructorKeyword", "AwaitKeyword", "YieldKeyword", "DeleteKeyword", "TypeOfKeyword", "InKeyword",
   "InstanceOfKeyword"]

/-- Type-level keywords: they occur only in type positions, which TypeScript erases. `void` is one of them, except
as the operator of a `void` expression (see `synIn`). -/
def typeKeywords : List String :=
  ["AnyKeyword", "UnknownKeyword", "NumberKeyword", "BigIntKeyword", "ObjectKeyword", "BooleanKeyword",
   "StringKeyword", "SymbolKeyword", "NeverKeyword", "IntrinsicKeyword", "UndefinedKeyword", "VoidKeyword"]

/-- Type-level declarations and wrappers that do not change a value. `ParenthesizedType` is a type's brackets only. -/
def erasedKinds : List String :=
  ["TypeReference", "ArrayType", "TupleType", "UnionType", "IntersectionType", "FunctionType",
   "ConstructorType", "TypeLiteral", "TypeQuery", "TypeOperator", "IndexedAccessType", "ConditionalType",
   "InferType", "MappedType", "LiteralType", "TemplateLiteralType", "ImportType", "ThisType", "OptionalType",
   "RestType", "NamedTupleMember", "TypePredicate", "TypeParameter", "TypeAliasDeclaration",
   "InterfaceDeclaration", "ExpressionWithTypeArguments", "QualifiedName", "AsExpression", "SatisfiesExpression",
   "NonNullExpression", "TypeAssertionExpression", "PropertySignature", "MethodSignature", "IndexSignature",
   "CallSignature", "ConstructSignature", "ParenthesizedType"]

/-- Literal tokens: their values are exact (the `TEXT` record). A regular expression literal is runtime syntax: its
engine is not modelled, so layer 3 refuses it. -/
def literalKinds : List String :=
  ["NumericLiteral", "StringLiteral", "NoSubstitutionTemplateLiteral", "BigIntLiteral",
   "TemplateHead", "TemplateMiddle", "TemplateTail", "Identifier", "PrivateIdentifier", "JsxText"]

/-- The syntax class of a node kind, without its parent. -/
def classOf (kind : String) : Syn :=
  if kind == "SourceFile" then .lexical
  else if kind == "RegularExpressionLiteral" then .runtime
  else if literalKinds.contains kind then .lexical
  else if semanticTokens.contains kind then .runtime
  else if typeKeywords.contains kind then .erased
  else if kind.endsWith "Token" then .lexical
  else if kind.endsWith "Keyword" then .lexical
  else if erasedKinds.contains kind then .erased
  else .runtime

/-- The syntax class of a node of this kind under a parent of that kind. Some tokens depend on their parent. The `export`
of a type declaration is type-only. A `void` is the operator of a `void` expression (a token of a runtime node, so
lexical); any other `void` is a type. The `!` of a definite assignment (`let x!: T`, `x!: T`) is type-only and erased; a
`!` elsewhere is not an erased token. -/
def synIn (parent kind : String) : Syn :=
  if kind == "VoidKeyword" && parent == "VoidExpression" then .lexical
  else if kind == "ExportKeyword" && (parent == "InterfaceDeclaration" || parent == "TypeAliasDeclaration") then .erased
  else if kind == "ExclamationToken" then
    if parent == "VariableDeclaration" || parent == "PropertyDeclaration" || parent == "NonNullExpression" then .erased
    else .lexical
  else classOf kind

/-- Whether a node of this kind under that parent is erased by TypeScript (type-level syntax or a type-only token). -/
def erasedIn (parent kind : String) : Bool := synIn parent kind == .erased

/-- The reason of a census class, one line. -/
def reasonOf (c : Cls) : String :=
  match c with
  | .lexical => "token or literal; meaning comes from its parent"
  | .erased => "erased by TypeScript: type-level syntax, or a type-only token"
  | .translated => "runtime syntax that layer 3 translated (in a translated function, constant or module record, or as a host-boundary/ambient declaration entry)"
  | .refused => "runtime syntax that layer 3 refuses: the JavaScript refusal name and where layer 3 refuses it"

/-- The census of one export: a per-kind table, then one line per refused node with its location. The verdict of each
node comes from `verdictOf` (layer 3).

One pass over the nodes (WG-6741): the report filtered every node once per kind and appended each refused line to the
end of a list, quadratic in the refused nodes (296,066 on a large program). -/
def report (path : String) (d : Doc) (verdictOf : NodeRec → Verdict) : List String := Id.run do
  let files := d.files
  let nodes := d.nodes
  -- the first file of each index, as `find?` gave it
  let names : Std.HashMap Nat String := files.foldl (fun (m : Std.HashMap Nat String) f =>
    if m.contains f.idx then m
    else m.insert f.idx (String.ofList (f.path.toList.map (fun (u : UInt16) => Char.ofNat u.toNat)))) {}  -- project paths are ASCII
  let fileName (i : Nat) : String := match names.get? i with | some nm => nm | none => "?"
  let slot (c : Cls) : Nat := match c with | .lexical => 0 | .erased => 1 | .translated => 2 | .refused => 3
  let mut kinds : Array String := #[]
  let mut perKind : Std.HashMap String (Array Nat) := {}
  let mut perCls : Array Nat := #[0, 0, 0, 0]
  let mut refused : Array String := #[]
  for n in nodes do
    let v := verdictOf n
    let i := slot v.cls
    let row ← match perKind.get? n.kind with
      | some row => pure row
      | none => do kinds := kinds.push n.kind; pure #[0, 0, 0, 0, 0]
    perKind := perKind.insert n.kind ((row.modify 0 (· + 1)).modify (i + 1) (· + 1))
    perCls := perCls.modify i (· + 1)
    if v.cls == .refused then
      refused := refused.push s!"REFUSED {fileName n.file}:{n.line}:{n.col} {v.name} at {v.loc}"
  let mut out : Array String := #[s!"CENSUS {path} files={files.length} nodes={nodes.length} types={d.types.length} symbols={d.syms.length} imports={d.imports.length} diags={d.diags.length}"]
  -- the classes of each kind, in the order kinds first occur
  for k in kinds do
    let row := perKind.getD k #[0, 0, 0, 0, 0]
    out := out.push s!"KIND {k} {row.getD 0 0} lexical={row.getD 1 0} erased={row.getD 2 0} translated={row.getD 3 0} refused={row.getD 4 0}"
  for c in [Cls.lexical, .erased, .translated, .refused] do
    out := out.push s!"CLASS {c.name} {perCls.getD (slot c) 0} {reasonOf c}"
  pure (out ++ refused).toList

end TypeScriptPlugin.Census
