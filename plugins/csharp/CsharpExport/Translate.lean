import CsharpExport.Model
import CsharpExport.Kernel
import CsharpExport.SqlLinks
/-!
# Translation of C# bodies to the kernel (WG-6542)

The body records of one member (`body` rows: owner, index, parent, kind, type, class, file, span, extra) form the
operation tree of the member. `translateBody` maps it to a kernel function (`Fn`). Every operation kind or detail the
translation does not cover is a refusal with a name (`refused <kind>...`); a refusal is never a silent skip.

The root operation's extra is the member's signature: `async` or `sync`, then each parameter as `name|RefKind|type`,
all separated by `;`. A parameter passed by `out` or `ref` is a result of the function (the function's value is then a
multi-result: its return value, then those parameters in order).

Modelled, with the translation rules: blocks, local declarations, expression statements (an assignment, an increment
or decrement, a call on a `StringBuilder` local, which is the local's new string, an `await`), `for`, `foreach`, `while`,
`if` (a conditional statement), `break`, `continue`, `return`, `throw`, `switch` (as a chain of tests, in section
order, with `default` last), switch expressions over list patterns, literals, locals and parameters, constants and
`static readonly` arrays of constants (the `const` records), conversions (reference, boxing, the exact numeric
widenings, char to int), binary operators, the conditional expression, invocations and property reads of the library
models (`Kernel.model`), `out` arguments and element stores of arrays, object creation of the models and of records
with a positional constructor, `default` of a record and of the scalar types, anonymous objects, array creation,
`await` (the sequential case of continuations), `using` declarations (scoped dispose), and the host effects: the SQL library's
statements and the opening and closing of a SQLite connection.
-/
namespace CsharpExport.Translate
open CsharpExport CsharpExport.Kernel

/-- One body record: `idx`, `parent` (none for the root), `kind`, `type`, `extra` (decoded), and its place. -/
structure Row where
  idx : Nat
  parent : Option Nat
  kind : String
  ty : String
  extra : String
  file : String
  span : Nat × Nat × Nat × Nat

/-- The operation tree of a member. -/
structure Node where
  idx : Nat
  kind : String
  ty : String
  extra : String
  file : String
  span : Nat × Nat × Nat × Nat
  kids : List Node

def rowsOf (recs : List Rec) (owner : String) : List Row :=
  recs.filterMap fun r =>
    if r.tag == "body" && unhex (r.toks.getD 0 "") == owner then
      let p := r.toks.getD 2 "-"
      some { idx := natOf (r.toks.getD 1 "0"), parent := if p == "-" then none else some (natOf p),
             kind := r.toks.getD 3 "", ty := unhex (r.toks.getD 4 ""), extra := unhex (r.toks.getD 11 ""),
             file := unhex (r.toks.getD 6 ""), span := spanAt r 7 }
    else none

mutual
def mkNode (rows : List Row) : Nat → Nat → Option Node
  | 0, _ => none
  | fuel + 1, i =>
    match rows.find? (·.idx == i) with
    | none => none
    | some r => (mkKids rows fuel i).map fun ks =>
        { idx := i, kind := r.kind, ty := r.ty, extra := r.extra, file := r.file, span := r.span, kids := ks }
def mkKids (rows : List Row) : Nat → Nat → Option (List Node)
  | 0, _ => none
  | fuel + 1, i => (rows.filter (·.parent == some i)).mapM fun c => mkNode rows fuel c.idx
end

/-- The tree of a member (the root is the body operation, index 0). -/
def treeOf (recs : List Rec) (owner : String) : Except String Node :=
  let rows := rowsOf recs owner
  match mkNode rows (2 * rows.length + 2) 0 with
  | some n => .ok n
  | none => .error "refused not a method body (no root operation)"

def refuse {α : Type} (what : String) : Except String α := .error ("refused " ++ what)

/-- What the translation reads of the export besides the member's own tree: the constants and the records' positional
properties (as the export lists them). -/
structure Ctx where
  recs : List Rec
  owner : String
  /-- The locals and parameters of the member that a lambda captures: each is a heap cell, so the lambda and the
  enclosing body share the variable. -/
  boxed : List String := []
  /-- The variable that stands for the receiver of the innermost `?.` whose when-not-null part is being translated. -/
  caVar : String := ""

/-- The path the compiler wrote for a source file of the build: the build's stated folder and the file's path below it,
with the separator of the build's folder. -/
def buildPath (c : Ctx) (rel : String) : Except String String :=
  match c.recs.findSome? fun r => if r.tag == "build" then some (unhex (r.toks.getD 0 "")) else none with
  | none => refuse "caller file path without a stated build folder"
  | some root =>
    let sep := if root.contains '\\' then "\\" else "/"
    pure (root ++ (rel.replace "/" sep))

/-- Whether the export has the body of a member (so a call of it is a call of a translated member). -/
def hasBody (c : Ctx) (doc : String) : Bool :=
  c.recs.any fun r => r.tag == "body" && unhex (r.toks.getD 0 "") == doc

/-- A `const` record by documentation id: kind, type, value text. -/
def constOf (c : Ctx) (doc : String) : Option (String × String × String) :=
  c.recs.findSome? fun r =>
    if r.tag == "const" && unhex (r.toks.getD 0 "") == doc then
      some (r.toks.getD 1 "", unhex (r.toks.getD 2 ""), unhex (r.toks.getD 3 ""))
    else none

def intTypes : List String := ["int", "long", "uint", "ulong", "short", "ushort", "byte", "sbyte"]

/-- The value a constant's text reads as, by its type. -/
def constValue (ty text : String) : Except String V :=
  if ty == "string" then .ok (.str text)
  else if intTypes.contains ty then
    match text.toInt? with
    | some n => .ok (.int n)
    | none => refuse s!"constant {text} of type {ty}"
  else if ty == "bool" then .ok (.bool (text == "True"))
  else refuse s!"constant of type {ty}"

/-- The elements of a `static readonly` array of constants: its type is `T[]`, the elements are joined by U+0001. -/
def constArray (ty text : String) : Except String V :=
  if !ty.endsWith "[]" then refuse s!"constant array of type {ty}" else
  let elem := String.ofList (ty.toList.dropLast.dropLast)
  if text.isEmpty then refuse "empty constant array" else
  do
    let vs ← (text.splitOn (String.singleton (Char.ofNat 1))).mapM (constValue elem)
    pure (.arr vs)

/-- The `Regex` value of a `static-readonly-regex` constant: the options, U+0001, the pattern. -/
def regexConst (text : String) : Except String V :=
  match text.splitOn (String.singleton (Char.ofNat 1)) with
  | o :: rest =>
    match o.toInt? with
    | some n => .ok (rxValue (String.singleton (Char.ofNat 1) |>.intercalate rest) n)
    | none => refuse s!"regex options {o}"
  | [] => refuse "regex constant"

/-- The positional properties of a record: the property members of its type, in the export's order. -/
def propsOf (c : Ctx) (typeDoc : String) : List (String × String) :=
  c.recs.filterMap fun r =>
    if r.tag == "member" && r.toks.getD 2 "" == "property" && unhex (r.toks.getD 1 "") == typeDoc then
      some (unhex (r.toks.getD 3 ""), unhex (r.toks.getD 4 ""))
    else none

/-- The default value of a scalar type. -/
def zeroOf (ty : String) : Option V :=
  if intTypes.contains ty then some (.int 0)
  else if ty == "bool" then some (.bool false)
  else if ty == "char" then some (.chr 0)
  else if ty == "string" || ty == "string?" || ty.endsWith "?" then some .null
  else none

def isArgKind (n : Node) : Bool := n.kind == "Argument"

/-- The receiver of an invocation or property read: its first child, when it is not an argument. -/
def receiverOf (n : Node) : Option Node :=
  match n.kids with
  | k :: _ => if isArgKind k then none else some k
  | [] => none

def argsOf (n : Node) : List Node := n.kids.filter isArgKind

def binKind (op : String) : Bool :=
  ["Add", "Subtract", "Equals", "NotEquals", "LessThan", "LessThanOrEqual", "GreaterThan", "GreaterThanOrEqual",
   "ConditionalAnd", "ConditionalOr"].contains op

def literalOf (n : Node) : Except String V :=
  if intTypes.contains n.ty then
    match n.extra.toInt? with
    | some v => .ok (.int v)
    | none => refuse s!"literal {n.extra}"
  else match n.ty with
  | "char" => match n.extra.toNat? with
    | some c => .ok (.chr c)
    | none => refuse s!"literal {n.extra}"
  | "string" => .ok (.str n.extra)
  | "double" => match parseDoubleText n.extra with
    | some x => .ok (.dbl x)
    | none => refuse s!"double literal {n.extra}"
  | "bool" => .ok (.bool (n.extra == "True"))
  | "-" => .ok .null
  | t => refuse s!"literal of type {t}"

/-- The .NET name of a C# keyword type, for the documentation ids of the operator models. -/
def sysName (ty : String) : String :=
  match ty with
  | "int" => "System.Int32" | "long" => "System.Int64" | "uint" => "System.UInt32" | "bool" => "System.Boolean"
  | "char" => "System.Char" | "string" => "System.String" | t => t

/-- The runtime's full name of a type as the compiler displays it (the keywords stand for their `System` types). -/
def fullTypeName (d : String) : String :=
  match d with
  | "string" => "System.String" | "int" => "System.Int32" | "long" => "System.Int64" | "uint" => "System.UInt32"
  | "bool" => "System.Boolean" | "char" => "System.Char" | "double" => "System.Double" | "object" => "System.Object"
  | "byte" => "System.Byte" | "short" => "System.Int16" | "ushort" => "System.UInt16" | "ulong" => "System.UInt64"
  | t => t

/-- The entry point a member imports from a native library (its `pinvoke` effect record names it). -/
def nativeEntry (c : Ctx) (doc : String) : Option String :=
  c.recs.findSome? fun r =>
    if r.tag == "effect" && r.toks.getD 1 "" == "pinvoke" && unhex (r.toks.getD 0 "") == doc then
      match (unhex (r.toks.getD 2 "")).splitOn "|" with
      | [_, _, entry] => some entry
      | _ => none
    else none

/-- The effect a reflective call is, where the export names it as a `reflection` effect at the site (same member, same
member documented, same start): `reflect.Type.Member`. -/
def siteEffect (c : Ctx) (n : Node) : Option String :=
  c.recs.findSome? fun r =>
    let (sl, sc, _, _) := spanAt r 4
    if r.tag == "effect" && r.toks.getD 1 "" == "reflection" && unhex (r.toks.getD 0 "") == c.owner
        && !["M:System.Exception.GetType", "M:System.Object.GetType", "P:System.Type.FullName", "P:System.Type.Name",
             "P:System.Reflection.MemberInfo.Name"].contains n.extra
        && unhex (r.toks.getD 2 "") == n.extra && sl == n.span.1 && sc == n.span.2.1 then
      let body := ((n.extra.drop 2).toString.splitOn "(").headD ""
      some ("reflect." ++ (if body.startsWith "System." then (body.drop 7).toString else body))
    else none

/-- Whether a type of a field's documentation id is one the export declares. -/
def inExport (c : Ctx) (fieldDoc : String) : Bool :=
  let body := (fieldDoc.drop 2).toString
  match (body.splitOn ".").dropLast with
  | [] => false
  | ps => c.recs.any fun r => r.tag == "type" && unhex (r.toks.getD 0 "") == "T:" ++ ".".intercalate ps

/-- The host effect a member of the library is: its kind and whether it answers a task. -/
def effectOf (doc : String) : Option (String × Bool) :=
  if doc.startsWith "M:Dapper.SqlMapper.ExecuteScalarAsync``1(" then some ("sql.scalar", true)
  else if doc.startsWith "M:Dapper.SqlMapper.ExecuteScalar``1(" then some ("sql.scalar", false)
  else if doc.startsWith "M:Dapper.SqlMapper.ExecuteAsync(" then some ("sql.execute", true)
  else if doc.startsWith "M:Dapper.SqlMapper.Execute(" then some ("sql.execute", false)
  else if doc.startsWith "M:Dapper.SqlMapper.QueryAsync``1(" then some ("sql.query", true)
  else if doc.startsWith "M:Dapper.SqlMapper.Query``1(" then some ("sql.query", false)
  else if doc == "M:System.Data.Common.DbConnection.OpenAsync" then some ("db.open", true)
  else if doc == "M:System.Data.Common.DbConnection.Open" then some ("db.open", false)
  else if doc == "M:System.Console.WriteLine(System.String)" then some ("stdout.writeLine", false)
  else if doc == "M:Microsoft.CodeAnalysis.IncrementalGeneratorInitializationContext.RegisterSourceOutput``1(Microsoft.CodeAnalysis.IncrementalValueProvider{System.Collections.Immutable.ImmutableArray{System.String}},System.Action{Microsoft.CodeAnalysis.SourceProductionContext,System.Collections.Immutable.ImmutableArray{System.String}})" then
    some ("generator.register", false)
  else if doc == "M:Microsoft.CodeAnalysis.SourceProductionContext.AddSource(System.String,Microsoft.CodeAnalysis.Text.SourceText)" then
    some ("generator.addSource", false)
  else if doc == "M:System.Environment.GetEnvironmentVariable(System.String)" then some ("host.env", false)
  else if doc == "M:System.Type.GetType(System.String)" then some ("reflect.Type.GetType", false)
  else if doc == "M:System.Activator.CreateInstance(System.Type)" then some ("reflect.Activator.CreateInstance", false)
  else if doc.startsWith "M:Quarry.Abstractions.IMaintenanceStore." then
    -- a call of the database store a rule is given: the host answers it
    some ("store." ++ String.ofList ((doc.toList.drop "M:Quarry.Abstractions.IMaintenanceStore.".length).takeWhile (· != '(')), false)
  else none

/-- A fact of the host that a property read states: the kind of the host input. -/
def hostFact (doc : String) : Option String :=
  if doc == "P:Quarry.Service.Native.FeeNative.Available" then some "host.nativeAvailable"
  else if doc == "P:System.Environment.NewLine" then some "host.newline"
  else none

/-- The characters after the brace that closes the type argument list (the depth counts the open ones). -/
def afterBraces : List Char → Nat → List Char
  | [], _ => []
  | c :: rest, d =>
    if d == 0 then c :: rest
    else if c == '{' then afterBraces rest (d + 1)
    else if c == '}' then afterBraces rest (d - 1)
    else afterBraces rest d

/-- The documentation id of a member of a generic collection with its type arguments removed and its kind of use as the
key: `List<T>`, `Dictionary<K,V>`. The model keys (`COLL:`) are by member and arity, not by the element types. -/
def collKey (d : String) : Option String :=
  let strip (pre : String) : Option (String × String) :=
    if d.startsWith pre then
      let rest := (d.toList.drop pre.length)
      some (String.ofList ((afterBraces rest 1).takeWhile (fun c => c != '(')), "")
    else none
  let np := (docParams d).length
  match strip "M:System.Collections.Generic.List{", strip "P:System.Collections.Generic.List{",
        strip "M:System.Collections.Generic.Dictionary{", strip "P:System.Collections.Generic.Dictionary{" with
  | some (m, _), _, _, _ =>
    if m == ".#ctor" && np == 0 then some "COLL:List.ctor0"
    else if m == ".#ctor" && np == 1 then some "COLL:List.ctor1"
    else if m == ".Add" && np == 1 then some "COLL:List.add"
    else if m == ".Clear" && np == 0 then some "COLL:List.clear"
    else if m == ".Contains" && np == 1 then some "COLL:List.contains"
    else none
  | _, some (m, _), _, _ =>
    if m == ".Count" then some "COLL:List.count"
    else if m == ".Item" && np == 1 then some "COLL:List.item"
    else none
  | _, _, some (m, _), _ =>
    if m == ".#ctor" && np == 0 then some "COLL:Dict.ctor0"
    else if m == ".Add" && np == 2 then some "COLL:Dict.add"
    else if m == ".TryGetValue" && np == 2 then some "COLL:Dict.tryGetValue"
    else if m == ".ContainsKey" && np == 1 then some "COLL:Dict.containsKey"
    else none
  | _, _, _, some (m, _) =>
    if m == ".Count" then some "COLL:Dict.count"
    else if m == ".Keys" then some "COLL:Dict.keys"
    else if m == ".Values" then some "COLL:Dict.values"
    else if m == ".Item" && np == 1 then some "COLL:Dict.item"
    else none
  | _, _, _, _ =>
    if d.startsWith "M:System.Collections.Generic.CollectionExtensions.GetValueOrDefault``2(" && np == 3
       && ((docParams d).headD "").startsWith "System.Collections.Generic.IReadOnlyDictionary{" then some "COLL:Dict.getValueOrDefault"
    else none

/-- `string.Join` of a sequence (the generic `IEnumerable<T>` form, `IEnumerable<string>`, or a `params` array). -/
def strKey (d : String) : Option String :=
  if d.startsWith "M:System.String.Join(" || d.startsWith "M:System.String.Join``1(" then
    match docParams d with
    | [sep, src] =>
      if sep == "System.String" && (src.startsWith "System.Collections.Generic.IEnumerable{" || src.endsWith "[]") then some "STR:join" else none
    | _ => none
  else none

/-- The documentation id of a library member as the key of its model. -/
def normDoc (d : String) : String :=
  match linqKey d with
  | some k => k
  | none =>
  match collKey d with
  | some k => k
  | none =>
  match strKey d with
  | some k => k
  | none =>
  let strip (pre repl : String) : Option String :=
    if d.startsWith pre then some (repl ++ String.ofList (afterBraces (d.toList.drop pre.length) 1)) else none
  match strip "P:System.Collections.Immutable.ImmutableArray{" "P:System.Collections.Immutable.ImmutableArray`1" with
  | some r => r
  | none =>
    match strip "P:System.Collections.Generic.KeyValuePair{" "P:System.Collections.Generic.KeyValuePair`2" with
    | some r => r
    | none =>
      match strip "P:System.Linq.IGrouping{" "P:System.Linq.IGrouping`2" with
      | some r => r
      | none => d

/-- The class a member belongs to (its owner's documentation id without the member name and parameters). -/
def classOfOwner (owner : String) : String :=
  let noParams := String.ofList ((owner.toList.drop 2).takeWhile (· != '('))
  match (noParams.splitOn ".").dropLast with
  | [] => noParams
  | ps => ".".intercalate ps

/-- The effect that disposes a resource: by the dispose member the compiler chose. -/
def disposeEffect (doc : String) : Option String :=
  if doc.startsWith "M:System.Data.Common.DbConnection.Dispose" || doc.startsWith "M:Microsoft.Data.Sqlite.SqliteConnection.Dispose"
  then some "db.close" else none

/-- Whether the library model of a member answers a call of this arity (a call of a member with no model is a refusal,
never a call that gets stuck at run time). -/
def hasModel (fn : String) (k : Nat) : Bool :=
  if monadicFn (normDoc fn) then true else
  match model (normDoc fn) (List.replicate k V.unit) with
  | .error (.stuck m) => !m.startsWith "no model"
  | _ => true

/-- A call of a library member: refused by name when the kernel has no model of it. -/
def callE (fn : String) (args : List E) : Except String E :=
  let k := (args.filter fun a => match a with | .out _ _ => false | _ => true).length
  if hasModel fn k then pure (.call (normDoc fn) args) else refuse s!"no model for {fn}"

/-- The first component of an argument's extra: its kind (`Explicit`, `DefaultValue`, ...), then its ref kind. -/
def argParts (n : Node) : String × String :=
  match n.extra.splitOn " " with
  | k :: r :: _ => (k, r)
  | [k] => (k, "None")
  | [] => ("", "None")

/-- The return type of a delegate type's display form (`System.Func<A, B>`): the last type argument. -/
def delegateRet (ty : String) : Option String :=
  if ty.startsWith "System.Func<" && ty.endsWith ">" then
    ((topSplit (String.ofList ((ty.toList.drop 12).dropLast))).getLast?).map fun t => trimEnd (trimStart t)
  else none

/-- The names an operation tree refers to as locals or parameters, and the names it declares (a lambda's parameters, a
local, a pattern variable, an `out` declaration), over the whole subtree. -/
def nodesOf : Nat → Node → List Node
  | 0, n => [n]
  | f + 1, n => n :: n.kids.flatMap (nodesOf f)

def lamMode (af : Node) : String × List String :=
  match af.extra.splitOn "|" with
  | [mode, ps] => (mode, ps.splitOn ";" |>.filter (· != ""))
  | _ => ("?", [])

def declaredIn (ns : List Node) : List String :=
  ns.flatMap fun m =>
    if m.kind == "VariableDeclarator" then [m.extra]
    else if m.kind == "AnonymousFunction" then (lamMode m).2
    else if m.kind == "DeclarationPattern" then [(m.extra.splitOn " ").headD ""]
    else if m.kind == "DeclarationExpression" then (nodesOf 1000 m).filterMap fun l => if l.kind == "LocalReference" then some l.extra else none
    else []

/-- The variables a lambda takes from its surroundings (by reference): the locals and parameters it refers to that it does
not declare. -/
def freeNames (a : Node) : List String :=
  let ns := nodesOf 1000 a
  let refs := ns.filterMap fun m => if m.kind == "LocalReference" || m.kind == "ParameterReference" then some m.extra else none
  let declared := declaredIn ns
  (refs.filter fun r => !declared.contains r).eraseDups

/-- The locals and parameters of a member that some lambda captures. -/
def boxedOf (t : Node) : List String :=
  ((nodesOf 1000 t).filter (·.kind == "AnonymousFunction")).flatMap freeNames |>.eraseDups

/-- The name of the translated function a lambda becomes. -/
def lamName (owner : String) (a : Node) : String := owner ++ "/lambda" ++ toString a.idx

/-- Whether the type is a delegate type (the library's `Func` and `Action` families, or one the export declares). -/
def isDelegateType (c : Ctx) (ty : String) : Bool :=
  ty.startsWith "System.Func<" || ty.startsWith "System.Action<" || ty == "System.Action" || ty.startsWith "System.Predicate<"
    || ty.startsWith "System.Comparison<"
    || c.recs.any fun r => r.tag == "type" && unhex (r.toks.getD 0 "") == "T:" ++ ty && r.toks.getD 1 "" == "Delegate"

/-- The wrapping arithmetic of the unchecked contexts of the pinned compiler's default, by the result type. -/
def arithOp (op ty : String) : Option String :=
  if (ty == "int" || ty == "long" || ty == "uint") && (op == "Add" || op == "Subtract" || op == "Multiply" || op == "Remainder") then
    some s!"OP:{op}({sysName ty})"
  else none

/-- Whether a string member depends on the culture (or takes a `StringComparison` the translation reads at run time),
and the position of its comparison argument. -/
def cultureMember (doc : String) : Option (Option Nat) :=
  if doc == "M:System.String.StartsWith(System.String)" || doc == "M:System.String.EndsWith(System.String)"
     || doc == "M:System.String.IndexOf(System.String)" || doc == "M:System.String.ToUpper" || doc == "M:System.String.ToLower"
  then some none
  else if doc == "M:System.String.StartsWith(System.String,System.StringComparison)"
     || doc == "M:System.String.EndsWith(System.String,System.StringComparison)"
     || doc == "M:System.String.IndexOf(System.String,System.StringComparison)"
     || doc == "M:System.String.Equals(System.String,System.StringComparison)" then some (some 1)
  else if doc == "M:System.String.Equals(System.String,System.String,System.StringComparison)" then some (some 2)
  else none

-- The expression of an operation. The fuel bounds the depth of the tree (its size), so the recursion is
-- structural on it.
mutual
def tExpr (c : Ctx) : Nat → Node → Except String E
  | 0, _ => refuse "expression nested too deeply"
  | fuel + 1, n =>
  match n.kind with
  | "Literal" => do pure (.lit (← literalOf n))
  | "LocalReference" | "ParameterReference" => pure (.var n.extra)
  | "InstanceReference" => pure (.var "this")
  | "DefaultValue" =>
    match zeroOf n.ty with
    | some z => pure (.lit z)
    | none =>
      -- a record with positional properties: every property has its default
      let doc := "T:" ++ n.ty
      let props := propsOf c doc
      if props.isEmpty then refuse s!"default of type {n.ty}"
      else match props.mapM (fun p => (zeroOf p.2).map fun z => (p.1, z)) with
        | some ps => pure (.mk (ps.map (·.1)) (ps.map fun p => .lit p.2))
        | none => refuse s!"default of type {n.ty}"
  | "InterpolatedString" => do
      -- `$"..."`: the text parts and the holes, each hole converted to its string (invariant culture)
      let parts ← n.kids.mapM fun k =>
        if k.kind == "InterpolatedStringText" then
          match k.kids with
          | [l] => if l.kind == "Literal" then pure (.lit (.str l.extra)) else refuse "interpolated text shape"
          | _ => refuse "interpolated text shape"
        else if k.kind == "Interpolation" then
          match k.kids with
          | [e] => do pure (.toStr (← tExpr c fuel e))
          | _ => refuse "interpolation with alignment or format"
        else refuse s!"interpolation part {k.kind}"
      match parts with
      | [] => pure (.lit (.str ""))
      | p :: ps => pure (ps.foldl (fun acc q => .bin "Add" acc q) p)
  | "Argument" | "VariableInitializer" =>
    match n.kids with
    | [v] => tExpr c fuel v
    | _ => refuse s!"{n.kind} shape"
  | "Conversion" =>
    match n.kids with
    | [v] =>
      let how := n.extra.splitOn " "
      if n.ty == v.ty then tExpr c fuel v
      else if n.ty == "Microsoft.CodeAnalysis.Text.SourceHashAlgorithm" && v.ty == "int" &&
          v.kind == "Literal" && v.extra == "1" && how.contains "explicit" then
        tExpr c fuel v
      else if n.ty == "long" && v.ty == "int" then do pure (.call "OP:ImplicitWidening(System.Int32,System.Int64)" [← tExpr c fuel v])
      else if n.ty == "long" && v.ty == "uint" then do pure (.call "OP:ImplicitWidening(System.UInt32,System.Int64)" [← tExpr c fuel v])
      else if n.ty == "int" && v.ty == "char" then do pure (.toInt (← tExpr c fuel v))
      else if n.ty == "double" && (v.ty == "long" || v.ty == "int") && how.contains "numeric" then
        do pure (.call s!"OP:ImplicitNumeric({sysName v.ty},System.Double)" [← tExpr c fuel v])
      else if n.ty == "int" && v.ty == "long" && how.contains "explicit" then
        do pure (.call "OP:ExplicitNarrowing(System.Int64,System.Int32)" [← tExpr c fuel v])
      else if how.contains "reference" || how.contains "boxing" || how.contains "identity" then tExpr c fuel v
      else if n.ty == "System.Exception" || n.ty == "System.Collections.IEnumerable" then tExpr c fuel v
      else refuse s!"conversion {v.ty} to {n.ty}"
    | _ => refuse "conversion shape"
  | "Unary" =>
    match n.kids with
    | [v] =>
      if n.extra == "Not" then do pure (.call "OP:LogicalNot(System.Boolean)" [← tExpr c fuel v])
      else if n.extra == "Minus" && n.ty == "int" then do pure (.call "OP:UnaryNegation(System.Int32)" [← tExpr c fuel v])
      else refuse s!"unary operator {n.extra}"
    | _ => refuse "unary shape"
  | "Binary" =>
    match n.kids with
    | [a, b] => if n.extra == "Divide" && (n.ty == "int" || n.ty == "long") then
                  do pure (.call s!"OP:Divide({sysName n.ty})" [← tExpr c fuel a, ← tExpr c fuel b])
                else if let some k := arithOp n.extra n.ty then
                  do pure (.call k [← tExpr c fuel a, ← tExpr c fuel b])
                else if (n.extra == "Or" || n.extra == "And") && (n.ty == "System.StringSplitOptions" || n.ty == "System.Text.RegularExpressions.RegexOptions" || n.ty == "System.Reflection.BindingFlags") then
                  do pure (.call s!"OP:{n.extra}({n.ty})" [← tExpr c fuel a, ← tExpr c fuel b])
                else if binKind n.extra || (n.extra == "Divide" && n.ty == "double") then
                  do pure (.bin n.extra (← tExpr c fuel a) (← tExpr c fuel b))
                else refuse s!"operator {n.extra}{if n.ty == "double" then " on double" else ""}"
    | _ => refuse "binary shape"
  | "Conditional" =>
    match n.kids with
    | [cd, t, f] => if n.ty == "-" then refuse "conditional statement as a value"
                   else do pure (.cond (← tExpr c fuel cd) (← tExpr c fuel t) (← tExpr c fuel f))
    | _ => refuse "conditional expression shape"
  | "Await" =>
    match n.kids with
    | [e] => do pure (.await (← tExpr c fuel e))
    | _ => refuse "await shape"
  | "Coalesce" =>
    match n.kids with
    | [a, b] => do pure (.coalesce (← tExpr c fuel a) (← tExpr c fuel b))
    | _ => refuse "coalesce shape"
  | "TranslatedQuery" =>
    match n.kids with
    | [q] => tExpr c fuel q
    | _ => refuse "query shape"
  | "NameOf" => pure (.lit (.str n.extra))
  | "DelegateCreation" =>
    match n.kids with
    | [af] =>
      if af.kind == "AnonymousFunction" then
        if (lamMode af).1 != "sync" then refuse "asynchronous lambda"
        else if (nodesOf 1000 af).any (fun m => m.kind == "InstanceReference" && !m.ty.startsWith "<anonymous") then refuse "lambda that captures this"
        else pure (.lam (lamName c.owner af) (freeNames af))
      else if af.kind == "MethodReference" then
        if !af.kids.isEmpty then refuse s!"method group of an instance member {af.extra}"
        else if hasBody c af.extra then pure (.lam af.extra [])
        else if hasModel af.extra (docParams af.extra).length then pure (.lam ("model:" ++ normDoc af.extra) [])
        else refuse s!"no model for {af.extra}"
      else refuse s!"delegate of {af.kind}"
    | _ => refuse "delegate creation shape"
  | "Invocation" => tInvoke c fuel n
  | "ObjectCreation" => do
    let args ← argExprs c false fuel (argsOf n)
    -- a record's positional constructor (not written in the source: no `ctor` member): the record of its properties
    let typeDoc := "T:" ++ n.ty
    let props := propsOf c typeDoc
    let declared := c.recs.any fun r => r.tag == "member" && unhex (r.toks.getD 0 "") == n.extra
    if !declared && !props.isEmpty && props.length == args.length then
      pure (.mk (props.map (·.1)) args)
    else if hasBody c n.extra then do
      let all ← argExprs c true fuel (argsOf n)
      pure (.callFn n.extra all)
    else if n.extra.startsWith "M:System.Text.RegularExpressions.Regex.#ctor" then
      callE n.extra (args ++ [.effect "host.opt.culture.compare" false []])
    else callE n.extra args
  | "AnonymousObjectCreation" => do
    let fields ← n.kids.mapM fun k =>
      match k.kind, k.kids with
      | "SimpleAssignment", [target, v] => do
          let name := (target.extra.splitOn ".").getLast?.getD ""
          pure (name, ← tExpr c fuel v)
      | _, _ => refuse "anonymous object member"
    pure (.mk (fields.map (·.1)) (fields.map (·.2)))
  | "FieldReference" =>
    match constOf c n.extra with
    | some (kind, ty, text) =>
      if kind == "static-readonly-array" then do pure (.lit (← constArray ty text))
      else if kind == "static-readonly-regex" then do pure (.lit (← regexConst text))
      else do pure (.lit (← constValue ty text))
    | none =>
      if inExport c n.extra then
        match n.kids with
        | [] => pure (.static n.extra)
        | [r] =>
          if r.kind == "InstanceReference" then pure (.field ((n.extra.splitOn ".").getLast?.getD "") (.var "this"))
          else refuse s!"field {n.extra} of a receiver other than this"
        | _ => refuse s!"field {n.extra}"
      else callE n.extra []
  | "IsPattern" =>
    match n.kids with
    | [v, p] => do pure (.isPat (← tExpr c fuel v) (← tPat c fuel v.ty p))
    | _ => refuse "is-pattern shape"
  | "TypeOf" => pure (.lit (.typ (fullTypeName n.extra)))
  | "ConditionalAccess" =>
    match n.kids with
    | [recv, whenNotNull] => do
        let tmp := "$ca" ++ toString n.idx
        let r ← tExpr c fuel recv
        let body ← tExpr { c with caVar := tmp } fuel whenNotNull
        pure (.matchArms r [.const .null, .bind tmp] [.lit .null, body])
    | _ => refuse "conditional access shape"
  | "ConditionalAccessInstance" =>
    if c.caVar.isEmpty then refuse "conditional access instance outside a conditional access" else pure (.var c.caVar)
  | "PropertyReference" => do
    let recv ← match receiverOf n with
      | some r => do pure [← tExpr c fuel r]
      | none => pure []
    let args ← argExprs c false fuel (argsOf n)
    if let some kind := hostFact n.extra then pure (.effect kind false [])
    else if let some k := siteEffect c n then pure (.effect k false (recv ++ args))
    else if n.extra.startsWith "P:System." || n.extra.startsWith "P:Microsoft." then callE n.extra (recv ++ args)
    else match recv, args with
      | [r], [] => do
          let name := (n.extra.splitOn ".").getLast?.getD ""
          pure (.field name r)
      | _, _ => refuse s!"property {n.extra}"
  | "ArrayElementReference" =>
    match n.kids with
    | [a, i] => do pure (.index (← tExpr c fuel a) (← tExpr c fuel i))
    | _ => refuse "array element shape"
  | "ArrayCreation" =>
    match n.kids.find? (·.kind == "ArrayInitializer") with
    | some init => do pure (.arrOf (← init.kids.mapM (tExpr c fuel)))
    | none =>
      match n.kids with
      | [len] =>
        let elem := String.ofList (n.ty.toList.dropLast.dropLast)
        match zeroOf elem with
        | some z => do pure (.arrNew z (← tExpr c fuel len))
        | none => refuse s!"array creation of {n.ty}"
      | _ => refuse "array creation without elements"
  | "SwitchExpression" =>
    match n.kids with
    | scrut :: arms => do
      let s ← tExpr c fuel scrut
      let parsed ← arms.mapM fun a =>
        match a.kind, a.kids with
        | "SwitchExpressionArm", [p, v] => do pure (← tPat c fuel scrut.ty p, ← tExpr c fuel v)
        | "SwitchExpressionArm", _ => refuse "switch arm with a guard"
        | k, _ => refuse s!"switch expression part {k}"
      pure (.matchArms s (parsed.map (·.1)) (parsed.map (·.2)))
    | [] => refuse "switch expression without a scrutinee"
  | k => refuse s!"expression {k}{if k == "None" then " (" ++ n.ty ++ ")" else ""}"
/-- The arguments of a call: an `out` or `ref` argument is the variable or element the call writes; an omitted
argument (its parameter's default) is dropped. -/
def argExprs (c : Ctx) (keep : Bool) : Nat → List Node → Except String (List E)
  | 0, _ => refuse "arguments nested too deeply"
  | _, [] => pure []
  | fuel + 1, a :: rest => do
    let (k, r) := argParts a
    let tail ← argExprs c keep fuel rest
    if k == "DefaultValue" then
      -- a call of a translated member passes the compiler's value of an omitted argument (a caller's file or line)
      if keep then
        match a.kids with
        | [v] =>
          if a.extra.endsWith " callerfile" then
            if v.kind == "Literal" then do pure (.lit (.str (← buildPath c v.extra)) :: tail)
            else refuse "caller file argument shape"
          else do pure ((← tExpr c fuel v) :: tail)
        | _ => refuse "default argument shape"
      else pure tail
    -- a params argument is the array the compiler builds from the call's trailing arguments (NM-20)
    else if k == "ParamArray" && r == "None" then
      match a.kids with
      | [v] => do pure ((← tExpr c fuel v) :: tail)
      | _ => refuse s!"argument {a.extra}"
    else if k != "Explicit" then refuse s!"argument {a.extra}"
    else match r, a.kids with
      | "None", [v] => do pure ((← tExpr c fuel v) :: tail)
      | "Out", [v] | "Ref", [v] =>
        match v.kind, v.kids with
        | "LocalReference", [] | "ParameterReference", [] => pure (.out v.extra none :: tail)
        | "DeclarationExpression", [l] =>
          if l.kind == "LocalReference" then pure (.out l.extra none :: tail) else refuse "out declaration shape"
        | "ArrayElementReference", [arr, i] =>
          if arr.kind == "LocalReference" || arr.kind == "ParameterReference" then do
            pure (.out arr.extra (some (← tExpr c fuel i)) :: tail)
          else refuse "out argument to a static array element"
        | k, _ => refuse s!"out argument {k}"
      | _, _ => refuse s!"argument {a.extra}"
def tInvoke (c : Ctx) : Nat → Node → Except String E
  | 0, _ => refuse "expression nested too deeply"
  | fuel + 1, n => do
    let recv ← match receiverOf n with
      | some r => do pure [← tExpr c fuel r]
      | none => pure []
    -- Preserve the compiler's actual checksum argument, even when omitted in C#.
    let keepDefault := n.extra == "M:Microsoft.CodeAnalysis.Text.SourceText.From(System.String,System.Text.Encoding,Microsoft.CodeAnalysis.Text.SourceHashAlgorithm)"
    let args ← argExprs c keepDefault fuel (argsOf n)
    let isThis := match receiverOf n with | some r => r.kind == "InstanceReference" | none => false
    let isDelegateInvoke := (n.extra.splitOn ".Invoke").length > 1 && !hasBody c n.extra
      && (match receiverOf n with | some r => isDelegateType c r.ty | none => false)
    match (match siteEffect c n with | some k => some (k, false) | none => effectOf n.extra) with
    | some (kind, async) => pure (.effect kind async (recv ++ args))
    | none =>
      if let some entry := nativeEntry c n.extra then pure (.effect ("native." ++ entry) false (recv ++ args))
      else if n.extra == "M:System.Reflection.CustomAttributeExtensions.GetCustomAttribute``1(System.Reflection.MemberInfo)" then
        pure (.effect ("reflect.GetCustomAttribute:" ++ n.ty) false (recv ++ args))
      else if n.extra.startsWith "M:System.Text.RegularExpressions.Regex." then
        callE n.extra (recv ++ args ++ [.effect "host.opt.culture.compare" false []])
      else if isDelegateInvoke then
        match recv with
        | [f] => pure (.invoke f args)
        | _ => refuse "delegate invocation shape"
      else if n.extra == "M:System.Object.GetType" && isThis then pure (.lit (.str (classOfOwner c.owner)))
      else if n.extra == "M:System.Double.ToString" then
        -- the culture's symbols are stated facts of the host
        callE n.extra (recv ++ args ++ [.effect "host.culture.decimal" false [], .effect "host.culture.negative" false []])
      else if n.extra == "M:System.Text.StringBuilder.AppendLine(System.String)" || n.extra == "M:System.Text.StringBuilder.AppendLine" then
        callE n.extra (recv ++ args ++ [.effect "host.newline" false []])
      else if let some cmpPos := cultureMember n.extra then
        -- a comparison that depends on the culture: the culture is a stated fact, unless the call names an ordinal comparison
        let named := match cmpPos with
          | some i => (argsOf n)[i]?.bind fun a => (a.kids.head?).map fun k => k.extra
          | none => none
        let ordinal := named == some "F:System.StringComparison.Ordinal" || named == some "F:System.StringComparison.OrdinalIgnoreCase"
        callE n.extra (recv ++ args ++ [if ordinal then .lit .null else .effect "host.culture.compare" false []])
      else if let some key := linqKey n.extra then
        -- the key's type and the delegates' shapes were checked by the key; the sort key types are checked here
        let sortKey := key == "LINQ:orderBy" || key == "LINQ:orderByDesc" || key == "LINQ:thenBy" || key == "LINQ:thenByDesc"
        let keyTypes := ["int", "long", "uint", "char", "bool", "string"]
        if sortKey then
          match (argsOf n)[1]?.bind fun a => (delegateRet ((a.kids.head?).map (·.ty) |>.getD "")) with
          | some kt =>
            if !keyTypes.contains kt then refuse s!"sort key of type {kt}"
            else pure (.call key (args ++ [if kt == "string" then .effect "host.culture.compare" false [] else .lit .null]))
          | none => refuse "sort key type"
        else if key == "LINQ:thenBy" then refuse "ThenBy key"
        else if key == "LINQ:groupBy" || key == "LINQ:groupBy2" || key == "LINQ:toDictionary" || key == "LINQ:toDictionary2" then
          match (argsOf n)[1]?.bind fun a => (delegateRet ((a.kids.head?).map (·.ty) |>.getD "")) with
          | some kt =>
            if !(keyTypes.contains kt || kt.startsWith "<anonymous type") then refuse s!"grouping or dictionary key of type {kt}"
            else pure (.call key args)
          | none => refuse "key type"
        else if key == "LINQ:distinct" || key == "LINQ:union" || key == "LINQ:intersect" || key == "LINQ:except" then
          -- the elements are compared by the runtime's default equality: only the scalars the models compare by value
          let et := if n.ty.startsWith "System.Collections.Generic.IEnumerable<" then String.ofList ((n.ty.toList.drop 39).dropLast) else ""
          if keyTypes.contains et then pure (.call key args) else refuse s!"set operator on elements of type {et}"
        else if key == "LINQ:join" then
          match (argsOf n)[2]?.bind fun a => (delegateRet ((a.kids.head?).map (·.ty) |>.getD "")) with
          | some kt => if keyTypes.contains kt then pure (.call key args) else refuse s!"join key of type {kt}"
          | none => refuse "join key type"
        else if key == "LINQ:lastOrDefault" then
          match zeroOf n.ty with
          | some z => pure (.call key (args ++ [.lit z]))
          | none => refuse s!"default of type {n.ty}"
        else if key == "LINQ:firstOrDefault" || key == "LINQ:firstOrDefault1" then
          match zeroOf n.ty with
          | some z => pure (.call key (args ++ [.lit z]))
          | none => refuse s!"default of type {n.ty}"
        else if key == "LINQ:contains" then
          let et := ((argsOf n)[1]?.bind fun a => a.kids.head?).map (·.ty) |>.getD ""
          if keyTypes.contains et then pure (.call key args) else refuse s!"Contains of type {et}"
        else pure (.call key args)
      else if normDoc n.extra == "COLL:Dict.tryGetValue" then
        -- the value a missing key leaves in the out variable is the default of the value type
        let outTy := ((argsOf n)[1]?.bind fun a => a.kids.head?).map (·.ty) |>.getD ""
        match zeroOf outTy with
        | some z => callE n.extra (recv ++ args ++ [.lit z])
        | none => refuse s!"default of type {outTy}"
      else if hasBody c n.extra then
        if (receiverOf n).isSome then refuse s!"call of the instance member {n.extra}" else do
          let all ← argExprs c true fuel (argsOf n)
          if all.any (fun a => match a with | .out _ _ => true | _ => false) then refuse s!"call with out arguments {n.extra}"
          else pure (.callFn n.extra all)
      else callE n.extra (recv ++ args)
/-- The type test of a type pattern or a typed declaration pattern against an operand of static type `st`: the kernel's own
strings, characters and booleans are told apart by their value; a reference of the operand's own type is a null test;
any other type test is refused by name (the kernel's integers do not carry their width, objects no type). -/
def typeTest (st ty : String) : Except String Pat :=
  let strip (t : String) : String := if t.endsWith "?" then String.ofList (t.toList.dropLast) else t
  if strip ty == "string" || strip ty == "char" || strip ty == "bool" then pure (.ty (strip ty))
  else if strip ty == strip st && strip ty != "object" && strip ty != "" then pure (.ty "nonnull")
  else refuse s!"type pattern {ty} on an operand of type {st}"

/-- A pattern against an operand of static type `st` (empty when unknown): `var x` and `_`, a constant, relational,
negated and combined patterns, type tests (see `typeTest`) and list patterns with at most one slice. -/
def tPat (c : Ctx) : Nat → String → Node → Except String Pat
  | 0, _, _ => refuse "pattern nested too deeply"
  | fuel + 1, st, n =>
    match n.kind with
    | "DiscardPattern" => pure .any
    | "DeclarationPattern" =>
      match n.extra.splitOn " " with
      | [name, "var"] => pure (if name == "_" then .any else .bind name)
      | name :: "typed" :: tyParts => do
          let t ← typeTest st (" ".intercalate tyParts)
          pure (if name == "_" then t else .and t (.bind name))
      | _ => refuse "declaration pattern"
    | "TypePattern" => typeTest st n.extra
    | "ConstantPattern" =>
      match n.kids with
      | [l0] =>
        let l := if l0.kind == "Conversion" then (l0.kids.headD l0) else l0
        if l.kind == "Literal" then do pure (.const (← literalOf l)) else refuse s!"constant pattern shape {l.kind}"
      | _ => refuse "constant pattern shape"
    | "NegatedPattern" =>
      match n.kids with
      | [p] => do pure (.neg (← tPat c fuel st p))
      | _ => refuse "negated pattern shape"
    | "RelationalPattern" =>
      match n.kids with
      | [l] =>
        if l.kind == "Literal" && (intTypes.contains l.ty || l.ty == "char") && ["LessThan", "LessThanOrEqual", "GreaterThan", "GreaterThanOrEqual"].contains n.extra
        then do pure (.rel n.extra (← literalOf l))
        else refuse s!"relational pattern {n.extra}"
      | _ => refuse "relational pattern shape"
    | "BinaryPattern" =>
      match n.kids with
      | [l, r] =>
        if n.extra == "And" then do pure (.and (← tPat c fuel st l) (← tPat c fuel st r))
        else if n.extra == "Or" then do pure (.or (← tPat c fuel st l) (← tPat c fuel st r))
        else refuse s!"binary pattern {n.extra}"
      | _ => refuse "binary pattern shape"
    | "ListPattern" => do
      let slices := n.kids.filter (·.kind == "SlicePattern")
      if slices.length > 1 then refuse "list pattern with two slices" else
      let pre := n.kids.takeWhile (·.kind != "SlicePattern")
      let post := (n.kids.dropWhile (·.kind != "SlicePattern")).drop 1
      let slice ← match slices with
        | [] => pure none
        | [s] =>
          match s.kids with
          | [] => pure (some none)
          | [p] => do
            match ← tPat c fuel "" p with
            | .any => pure (some none)
            | .bind x => pure (some (some x))
            | _ => refuse "slice pattern"
          | _ => refuse "slice pattern"
        | _ => refuse "list pattern with two slices"
      pure (.list (← pre.mapM (tPat c fuel "")) slice (← post.mapM (tPat c fuel "")))
    | k => refuse s!"pattern {k}"
end

/-- The local a builder chain is applied to (the innermost receiver), when the chain is a `StringBuilder`. -/
def builderRoot : Nat → Node → Option String
  | 0, _ => none
  | fuel + 1, n =>
    if n.kind == "LocalReference" then some n.extra
    else if n.kind == "Invocation" && n.ty == "System.Text.StringBuilder" then
      match receiverOf n with
      | some r => builderRoot fuel r
      | none => none
    else none

/-- A call whose value is discarded: the base constructor, an addition to a list local, a call on a `StringBuilder`
local (the local's new string), or an effect. -/
def invStmt (c : Ctx) (fuel : Nat) (n : Node) : Except String S :=
  if (constOf c n.extra).any (fun k => k.1 == "partial-no-impl") then do
    -- a call of a partial method that has no implementation is removed; its arguments are still evaluated
    pure (.seq ((← (argsOf n).mapM (tExpr c fuel)).map S.eval))
  else if n.extra == "M:System.Object.#ctor" then
    -- the base constructor of a class: nothing to do for the object's fields
    match n.kids with
    | [recv] => if recv.kind == "InstanceReference" then pure .skip else refuse s!"discarded call {n.extra}"
    | _ => refuse s!"discarded call {n.extra}"
  else if (normDoc n.extra).startsWith "COLL:" then do
    -- a call of a collection member for its effect (`Add`, `Clear`): the heap object changes
    pure (.eval (← tExpr c fuel n))
  else if (n.extra.splitOn ".Invoke").length > 1 && !hasBody c n.extra
      && (match receiverOf n with | some r => isDelegateType c r.ty | none => false) then
    -- a delegate called for its effect
    do pure (.eval (← tExpr c fuel n))
  else if hasBody c n.extra && n.ty != "System.Text.StringBuilder" then do
    -- a call of a member of the export for its effect
    pure (.eval (← tExpr c fuel n))
  else if n.ty == "System.Text.StringBuilder" then
    match builderRoot fuel n with
    | some x => do pure (.assign x (← tExpr c fuel n))
    | none => refuse "builder call on a non-local"
  else match (if (siteEffect c n).isSome then some ("", false) else effectOf n.extra) with
    | some _ => do pure (.eval (← tExpr c fuel n))
    | none => refuse s!"discarded call {n.extra}"

def statementExpr (c : Ctx) (fuel : Nat) (n : Node) : Except String S :=
  match n.kind, n.kids with
  | "Invocation", _ => invStmt c fuel n
  | "SimpleAssignment", [target, value] =>
    if target.kind == "LocalReference" || target.kind == "ParameterReference" then do
      pure (.assign target.extra (← tExpr c fuel value))
    else if target.kind == "ArrayElementReference" then
      match target.kids with
      | [arr, i] =>
        if arr.kind == "LocalReference" || arr.kind == "ParameterReference" then do
          pure (.setIdx arr.extra (← tExpr c fuel i) (← tExpr c fuel value))
        else refuse "store to a static array element"
      | _ => refuse "array element shape"
    else if target.kind == "FieldReference" && inExport c target.extra then
      match target.kids with
      | [] => do pure (.setStatic target.extra (← tExpr c fuel value))
      | [r] =>
        if r.kind == "InstanceReference" then do
          pure (.setField "this" ((target.extra.splitOn ".").getLast?.getD "") (← tExpr c fuel value))
        else refuse s!"assignment to a field of a receiver other than this"
      | _ => refuse "assignment to a field"
    else if target.kind == "PropertyReference" && (normDoc target.extra == "COLL:List.item" || normDoc target.extra == "COLL:Dict.item") then
      match receiverOf target with
      | some r => do
        let rv ← tExpr c fuel r
        let args ← argExprs c false fuel (argsOf target)
        let setter := if normDoc target.extra == "COLL:List.item" then "COLL:List.setItem" else "COLL:Dict.setItem"
        pure (.eval (.call setter (rv :: args ++ [← tExpr c fuel value])))
      | none => refuse "indexer store without a receiver"
    else if target.kind == "PropertyReference" && target.extra.startsWith "P:" then
      match receiverOf target with
      | some r =>
        if r.kind == "InstanceReference" then do
          let name := (target.extra.splitOn ".").getLast?.getD ""
          pure (.setField "this" name (← tExpr c fuel value))
        else refuse "property store on a non-this receiver"
      | none => refuse "static property store"
    else refuse s!"assignment to {target.kind}"
  | "Increment", [v] =>
    if v.kind == "LocalReference" then
      match arithOp "Add" v.ty with
      | some k => pure (.assign v.extra (.call k [.var v.extra, .lit (.int 1)]))
      | none => pure (.assign v.extra (.bin "Add" (.var v.extra) (.lit (.int 1))))
    else refuse "increment of a non-local"
  | "Decrement", [v] =>
    if v.kind == "LocalReference" then
      match arithOp "Subtract" v.ty with
      | some k => pure (.assign v.extra (.call k [.var v.extra, .lit (.int 1)]))
      | none => pure (.assign v.extra (.bin "Subtract" (.var v.extra) (.lit (.int 1))))
    else refuse "decrement of a non-local"
  | "CompoundAssignment", [target, value] =>
    if target.kind == "LocalReference" || target.kind == "ParameterReference" then
      if n.ty == "string" && n.extra == "Add" then do
        pure (.assign target.extra (.bin "Add" (.var target.extra) (← tExpr c fuel value)))
      else match arithOp n.extra n.ty with
        | some k => do pure (.assign target.extra (.call k [.var target.extra, ← tExpr c fuel value]))
        | none => refuse s!"compound assignment {n.extra} on {n.ty}"
    else refuse s!"compound assignment to {target.kind}"
  | "Await", [_] => do pure (.eval (← tExpr c fuel n))
  | k, _ => refuse s!"statement expression {k}"

/-- The variable a declaration group declares (a `using` declaration declares one). -/
def declaredVar (n : Node) : Option String :=
  match n.kids with
  | [d] => match d.kids with
    | [v] => if v.kind == "VariableDeclarator" then some v.extra else none
    | _ => none
  | _ => none

-- The statement of an operation.
mutual
def tStmt (c : Ctx) : Nat → Node → Except String S
  | 0, _ => refuse "statement nested too deeply"
  | fuel + 1, n =>
  match n.kind with
  | "Block" | "MethodBodyOperation" | "ConstructorBodyOperation" => tBlock c fuel n.kids
  | "VariableDeclarationGroup" | "VariableDeclaration" => do
      pure (.seq (← n.kids.mapM (tStmt c fuel)))
  | "VariableDeclarator" =>
    -- a local that a lambda captures is a new variable at its declaration (a fresh cell each time it runs)
    let boxed := c.boxed.contains n.extra
    match n.kids with
    | [] => pure (if boxed then .declBox n.extra (.lit .unit) else .skip)
    | [init] => do
        let e ← tExpr c fuel init
        pure (if boxed then .declBox n.extra e else .assign n.extra e)
    | _ => refuse "declarator shape"
  | "ExpressionStatement" =>
    match n.kids with
    | [e] => statementExpr c fuel e
    | _ => refuse "expression statement shape"
  | "Loop" =>
    match n.extra, n.kids with
    | "For", [before, cond, body, step] => do
        pure (.seq [← tStmt c fuel before, .loop (← tExpr c fuel cond) (← tStmt c fuel body) (← tStmt c fuel step)])
    | "ForEach", [coll, decl, body] =>
      if decl.kind == "VariableDeclarator" then do
        let b ← tStmt c fuel body
        -- the iteration variable is a new variable for each item: a captured one gets its own cell
        let b := if c.boxed.contains decl.extra then S.seq [.declBox decl.extra (.var decl.extra), b] else b
        pure (.forEach decl.extra (← tExpr c fuel coll) b)
      else refuse "foreach variable"
    | "While", [cond, body] => do pure (.loop (← tExpr c fuel cond) (← tStmt c fuel body) .skip)
    | k, _ => refuse s!"loop {k}"
  | "Conditional" =>
    if n.ty != "-" then refuse "conditional expression as a statement"
    else match n.kids with
      | [cd, t] => do pure (.ite (← tExpr c fuel cd) (← tStmt c fuel t) .skip)
      | [cd, t, f] => do pure (.ite (← tExpr c fuel cd) (← tStmt c fuel t) (← tStmt c fuel f))
      | _ => refuse "conditional statement shape"
  | "Branch" =>
    if n.extra == "Break" then pure .brk
    else if n.extra == "Continue" then pure .cont
    else refuse s!"branch {n.extra}"
  | "Return" =>
    match n.kids with
    | [] => pure (.ret (.lit .unit))
    | [e] => do pure (.ret (← tExpr c fuel e))
    | _ => refuse "return shape"
  | "Throw" =>
    match n.kids with
    | [e] => do pure (.throw (← tExpr c fuel e))
    | [] => pure (.throw (.var "$exn"))
    | _ => refuse "throw shape"
  | "Try" =>
    match n.kids with
    | body :: rest => do
      let hasFinally := n.extra == "finally"
      let catchKids := rest.filter (·.kind == "CatchClause")
      let finBlock := if hasFinally then rest.getLast? else none
      let b ← tStmt c fuel body
      let cs ← catchKids.mapM fun ck => do
        match ck.extra.splitOn "|" with
        | [chain, var, filt] =>
          if filt == "filter" then refuse "exception filter" else
          match ck.kids.getLast? with
          | some h => do
              let handler ← tStmt c fuel h
              let ty := (chain.splitOn ";").headD "System.Exception"
              pure (ty, (if var == "-" then none else some var), handler)
          | none => refuse "catch clause without a handler"
        | _ => refuse "catch clause shape"
      let f ← match finBlock with
        | some fb => do pure (some (← tStmt c fuel fb))
        | none => pure none
      pure (.tryCatch b cs f)
    | [] => refuse "try without a body"
  | "YieldReturn" =>
    match n.kids with
    | [e] => do pure (.assign "$y" (.call "OP:ListAppend" [.var "$y", ← tExpr c fuel e]))
    | _ => refuse "yield shape"
  | "YieldBreak" => pure (.ret (.var "$y"))
  | "Switch" =>
    match n.kids with
    | scrut :: cases => do
        let scrutE ← tExpr c fuel scrut
        let tmp := "$sw" ++ toString n.idx
        let mut sections : List (Option E × S) := []
        for cs in cases do
          unless cs.kind == "SwitchCase" do refuse s!"switch section {cs.kind}"
          -- a section has one or more labels (`case 1: case 2:`), then its statements
          let clauses := cs.kids.takeWhile (·.kind == "CaseClause")
          let body := cs.kids.dropWhile (·.kind == "CaseClause")
          if clauses.isEmpty then refuse "switch section without a label"
          let mut isDefault := false
          let mut cond : Option E := none
          for clause in clauses do
            match clause.extra, clause.kids with
            | "Default", _ => isDefault := true
            | "SingleValue", [l] => do
                let test := E.bin "Equals" (.var tmp) (← tExpr c fuel l)
                cond := some (match cond with | none => test | some p => .bin "ConditionalOr" p test)
            | k, _ => refuse s!"case label {k}"
          sections := sections ++ [(if isDefault then none else cond, .seq (← body.mapM (tStmt c fuel)))]
        -- the sections are tested in order; `default` is the last alternative
        let mut rest : S := .skip
        for (label, body) in sections.reverse do
          match label with
          | none => rest := body
          | some l => rest := .ite l body rest
        pure (.seq [.assign tmp scrutE, .switchScope rest])
    | [] => refuse "switch without a scrutinee"
  | k => refuse s!"statement {k}"
/-- A block's statements in order. A `using` declaration scopes the rest of the block: the resource is disposed when the
block ends, on every way out. -/
def tBlock (c : Ctx) : Nat → List Node → Except String S
  | 0, _ => refuse "statement nested too deeply"
  | _, [] => pure (.seq [])
  | fuel + 1, s :: rest =>
    if s.kind == "UsingDeclaration" then
      match declaredVar (s.kids.headD s), s.extra.splitOn " " with
      | some x, [mode, disposeDoc] =>
        match disposeEffect disposeDoc with
        | some kind => do
          let decl ← tStmt c fuel (s.kids.headD s)
          let body ← tBlock c fuel rest
          pure (.seq [decl, .usingScope x kind (mode == "async") body])
        | none => refuse s!"using of {disposeDoc}"
      | _, _ => refuse "using declaration shape"
    else do
      let first ← tStmt c fuel s
      let tail ← tBlock c fuel rest
      pure (.seq [first, tail])
end

/-- A translated member. -/
structure Fn where
  body : S
  params : List (String × String × String)
  isAsync : Bool
  /-- The members of the export this body calls (they must translate too). -/
  callees : List String
  /-- The lambdas of the body, lifted to functions (a delegate value names one and carries the cells it captured). -/
  lambdas : List (String × FnDef) := []
  /-- The statements the body sends to SQL, in tree order: the kind, the file, the line and the folded text. -/
  sql : List (String × String × Nat × String)

/-- The signature of a member (the root operation's extra): asynchronous or not, then its parameters. -/
def sigOf (extra : String) : Except String (Bool × List (String × String × String)) :=
  match extra.splitOn ";" with
  | flavor :: ps =>
    if flavor != "async" && flavor != "sync" then refuse "member signature missing in the export" else
    do
      let params ← ps.filter (· != "") |>.mapM fun p =>
        match p.splitOn "|" with
        | [n, r, t] => pure (n, r, t)
        | _ => refuse "member signature"
      pure (flavor == "async", params)
  | [] => refuse "member signature missing in the export"

/-- The effects the body's tree contains: each effect site that carries SQL, with its folded text from the export's
`text` records (matched by the owner, file and span of the statement argument). -/
def sqlSites (recs : List Rec) (owner : String) (n : Node) : List (String × String × Nat × String) :=
  let rec go : Nat → Node → List (String × String × Nat × String)
    | 0, _ => []
    | fuel + 1, m =>
      let hostSite := match (if m.kind == "PropertyReference" then hostFact m.extra else none) with
        | some k => [(k, m.file, m.span.1, "")]
        | none => []
      let here := match (if m.kind == "Invocation" then effectOf m.extra else none) with
        | some (kind, _) =>
          if !kind.startsWith "sql." then [(kind, m.file, m.span.1, "")] else
          -- the statement argument: the second explicit argument; its text record has the same span
          let arg := (argsOf m).filter (fun a => (argParts a).1 == "Explicit")
          match arg[1]? with
          | some a =>
            match a.kids with
            | [e] =>
              let tx := recs.findSome? fun r =>
                match SqlLinks.decodeText r with
                | some t => if t.owner == owner && t.file == e.file && (t.line, t.col) == (e.span.1, e.span.2.1)
                              then some t else none
                | none => none
              match tx with
              | some t => [(kind, t.file, t.line, t.value)]
              | none => [(kind, e.file, e.span.1, "?")]
            | _ => []
          | none => []
        | none => hostSite
      here ++ (m.kids.flatMap (go fuel))
  go 100000 n

/-- Whether some node of the tree satisfies the test. -/
def treeHas (p : Node → Bool) : Nat → Node → Bool
  | 0, _ => true
  | f + 1, n => p n || n.kids.any (treeHas p f)

/-- The members of the export a tree calls (an invocation or a creation of a member that has a body). -/
def calleesOf (c : Ctx) : Nat → Node → List String
  | 0, _ => []
  | f + 1, n =>
    (if (n.kind == "Invocation" || n.kind == "ObjectCreation" || n.kind == "MethodReference") && hasBody c n.extra then [n.extra] else [])
      ++ n.kids.flatMap (calleesOf c f)

/-- The lambdas of a body as functions: the parameters, and the body of each (a captured parameter is boxed on entry). -/
def liftLambdas (c : Ctx) (fuel : Nat) (t : Node) : Except String (List (String × FnDef)) :=
  ((nodesOf 1000 t).filter (·.kind == "AnonymousFunction")).mapM fun af => do
    let (mode, ps) := lamMode af
    if mode != "sync" then refuse "asynchronous lambda" else
    match af.kids with
    | [blk] => do
        let body ← tStmt c fuel blk
        let boxedParams := ps.filter c.boxed.contains
        let prefix_ := boxedParams.map fun p => S.declBox p (.var p)
        pure (lamName c.owner af, { params := ps, body := S.seq (prefix_ ++ [body]), ctor := false, isAsync := false })
    | _ => refuse "lambda body shape"

/-- The kernel function of a member's body. An iterator (`yield`) runs to completion: it answers the list of the
yielded items. That is the iterator's meaning when its body is pure (no effect, no `await`), whatever the consumer, as
long as the consumer enumerates it fully: the laziness of an iterator shows only through effects and exceptions. -/
def translateBody (recs : List Rec) (owner : String) : Except String Fn := do
  let t ← treeOf recs owner
  let (isAsync, params) ← sigOf t.extra
  let boxed := boxedOf t
  -- a captured name that is declared by a pattern or an out declaration is not a variable the model can box
  let patternDeclared := (nodesOf 1000 t).filter (fun m => m.kind == "DeclarationPattern" || m.kind == "DeclarationExpression")
  if (declaredIn patternDeclared).any boxed.contains then refuse "captured pattern or out variable" else
  let c : Ctx := { recs, owner, boxed }
  -- a tree has at most one node per body record: the record count bounds the translation's fuel
  let fuel := 3 * (rowsOf recs owner).length + 3
  let lambdas ← liftLambdas c fuel t
  let body ← tStmt c fuel t
  let body := S.seq ((params.filter (fun p => boxed.contains p.1 && p.2.1 != "Out" && p.2.1 != "Ref")).map (fun p => S.declBox p.1 (.var p.1)) ++ [body])
  let isIter := treeHas (fun m => m.kind == "YieldReturn" || m.kind == "YieldBreak") fuel t
  let impure := treeHas (fun m => m.kind == "Await" || (m.kind == "Invocation" && (effectOf m.extra).isSome)
      || (m.kind == "PropertyReference" && (hostFact m.extra).isSome)) fuel t
  if isIter && impure then refuse "iterator with effects (its laziness would be observable)" else
  let body := if isIter then S.seq [.assign "$y" (.lit (.list [])), body, .ret (.var "$y")] else body
  pure { body, params, isAsync, callees := calleesOf c fuel t, lambdas, sql := sqlSites recs owner t }

def stripRefused (e : String) : String := if e.startsWith "refused " then String.ofList (e.toList.drop 8) else e

/-- The translated members a body calls, with theirs in turn (a call of a member that cannot be translated, or that has
`out` parameters, is a refusal naming it). -/
def calleeClosure (recs : List Rec) : Nat → List String → List (String × FnDef) → Except String (List (String × FnDef))
  | 0, _, _ => refuse "calls nested too deeply"
  | _, [], acc => pure acc
  | f + 1, d :: rest, acc =>
    if acc.any (·.1 == d) then calleeClosure recs f rest acc else
    match translateBody recs d with
    | .error e => refuse s!"callee {String.ofList ((d.toList.drop 2).takeWhile (· != '('))}: {stripRefused e}"
    | .ok fn =>
      if fn.params.any (fun p => p.2.1 == "Out" || p.2.1 == "Ref") then
        refuse s!"callee {String.ofList ((d.toList.drop 2).takeWhile (· != '('))} has out parameters"
      else
        calleeClosure recs f (rest ++ fn.callees)
          (acc ++ [(d, { params := fn.params.map (·.1), body := fn.body, ctor := d.contains ".#ctor", isAsync := fn.isAsync })]
            ++ fn.lambdas)

/-- The kernel function of a member's body and the members it calls. -/
def translateAll (recs : List Rec) (owner : String) : Except String (Fn × List (String × FnDef)) := do
  let fn ← translateBody recs owner
  let defs ← calleeClosure recs 64 fn.callees []
  pure (fn, fn.lambdas ++ defs)

end CsharpExport.Translate
