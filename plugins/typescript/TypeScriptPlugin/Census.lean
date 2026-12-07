import TypeScriptPlugin.Export
/-!
# Census of the TypeScript export (WG-6541)

Every node kind of the checked program is classified once, here, and every node of a kind that
has no translation yet is a named refusal with its location. Nothing is skipped silently.

| class | meaning | translation |
|---|---|---|
| `lexical` | tokens, identifiers and literal tokens; the value is the literal's exact value (numbers and strings: the export's `TEXT`) | a token has no meaning of its own; its parent gives it one |
| `erased` | type-level syntax and wrappers that do not change a value (`as`, `!`, `satisfies`, type declarations) | erased; the checker's types of the nodes are claims (`TYPE`), never proof |
| `module` | import and export structure | refused until the module-linking rule exists (WG-6549) |
| `refused` | runtime semantics of JavaScript (statements, expressions, functions, classes, `this`, `eval`) | refused by name until the layer-3 JavaScript semantics exist (WG-6549) |

Refusal names have the form `ts.refused.<Kind>`, and each refusal line gives the file, line and column.
-/
namespace TypeScriptPlugin.Census

open TypeScriptPlugin.Export

inductive Cls where
  | lexical
  | erased
  | module
  | refused
  deriving BEq, Repr

def Cls.name : Cls → String
  | .lexical => "lexical"
  | .erased => "erased"
  | .module => "module"
  | .refused => "refused"

/-- Kinds that carry a runtime meaning of their own and so are refused, not treated as tokens. -/
def semanticTokens : List String :=
  ["ThisKeyword", "SuperKeyword", "NewKeyword", "ImportKeyword", "ExportKeyword", "DefaultKeyword",
   "ConstructorKeyword", "AwaitKeyword", "YieldKeyword", "DeleteKeyword", "TypeOfKeyword", "InKeyword",
   "InstanceOfKeyword", "VoidKeyword"]

/-- Type-level keywords: they occur only in type positions, which TypeScript erases. -/
def typeKeywords : List String :=
  ["AnyKeyword", "UnknownKeyword", "NumberKeyword", "BigIntKeyword", "ObjectKeyword", "BooleanKeyword",
   "StringKeyword", "SymbolKeyword", "NeverKeyword", "IntrinsicKeyword", "UndefinedKeyword"]

/-- Type-level declarations and wrappers that do not change a value. -/
def erasedKinds : List String :=
  ["TypeReference", "ArrayType", "TupleType", "UnionType", "IntersectionType", "FunctionType",
   "ConstructorType", "TypeLiteral", "TypeQuery", "TypeOperator", "IndexedAccessType", "ConditionalType",
   "InferType", "MappedType", "LiteralType", "TemplateLiteralType", "ImportType", "ThisType", "OptionalType",
   "RestType", "NamedTupleMember", "TypePredicate", "TypeParameter", "TypeAliasDeclaration",
   "InterfaceDeclaration", "ExpressionWithTypeArguments", "QualifiedName", "AsExpression", "SatisfiesExpression",
   "NonNullExpression", "TypeAssertionExpression", "PropertySignature", "MethodSignature", "IndexSignature",
   "CallSignature", "ConstructSignature"]

/-- Module structure: imports and exports. -/
def moduleKinds : List String :=
  ["ImportDeclaration", "ImportClause", "NamespaceImport", "NamedImports", "ImportSpecifier",
   "ImportEqualsDeclaration", "ExportDeclaration", "NamedExports", "ExportSpecifier", "ExportAssignment",
   "NamespaceExport", "ExternalModuleReference"]

/-- Literal tokens: their values are exact (the `TEXT` record). -/
def literalKinds : List String :=
  ["NumericLiteral", "StringLiteral", "NoSubstitutionTemplateLiteral", "BigIntLiteral",
   "RegularExpressionLiteral", "TemplateHead", "TemplateMiddle", "TemplateTail", "Identifier",
   "PrivateIdentifier", "JsxText"]

/-- The class of a node kind. Every kind of the export has exactly one. -/
def classOf (kind : String) : Cls :=
  if kind == "SourceFile" then .lexical
  else if kind == "SyntaxList" then .refused
  else if literalKinds.contains kind then .lexical
  else if semanticTokens.contains kind then .refused
  else if typeKeywords.contains kind then .erased
  else if kind.endsWith "Token" then .lexical
  else if kind.endsWith "Keyword" then .lexical
  else if erasedKinds.contains kind then .erased
  else if moduleKinds.contains kind then .module
  else .refused

/-- The refusal name of a kind (for the refused classes) and its reason, one line. -/
def refusalOf (kind : String) : String :=
  match classOf kind with
  | .refused => s!"ts.refused.{kind}"
  | .module => s!"ts.module.{kind}"
  | _ => ""

def reasonOf (c : Cls) : String :=
  match c with
  | .lexical => "token or literal; meaning comes from its parent"
  | .erased => "erased by TypeScript; the checker's type is a claim"
  | .module => "module linking: refused until WG-6549"
  | .refused => "JavaScript runtime semantics: refused until WG-6549"

/-- The census of one export: a per-kind table, then one line per refused node with its location. -/
def report (path : String) (d : Doc) : List String := Id.run do
  let files := d.files
  let nodes := d.nodes
  let fileName (i : Nat) : String :=
    match files.find? (fun f => f.idx == i) with
    | some f => String.ofList (f.path.toList.map (fun (u : UInt16) => Char.ofNat u.toNat))  -- project paths are ASCII
    | none => "?"
  let mut out : List String := []
  out := out ++ [s!"CENSUS {path} files={files.length} nodes={nodes.length} types={d.types.length} symbols={d.syms.length} imports={d.imports.length} diags={d.diags.length}"]
  -- the classes and counts, in the order kinds first occur
  let kinds := nodes.foldl (fun acc n => if acc.contains n.kind then acc else acc ++ [n.kind]) ([] : List String)
  for k in kinds do
    let c := classOf k
    let cnt := (nodes.filter (fun n => n.kind == k)).length
    let r := refusalOf k
    out := out ++ [s!"KIND {k} {cnt} {c.name}{if r == "" then "" else " " ++ r}"]
  for c in [Cls.lexical, .erased, .module, .refused] do
    let cnt := (nodes.filter (fun n => classOf n.kind == c)).length
    out := out ++ [s!"CLASS {c.name} {cnt} {reasonOf c}"]
  for n in nodes do
    let c := classOf n.kind
    if c == .refused || c == .module then
      out := out ++ [s!"REFUSED {fileName n.file}:{n.line}:{n.col} {refusalOf n.kind}"]
  pure out

end TypeScriptPlugin.Census
