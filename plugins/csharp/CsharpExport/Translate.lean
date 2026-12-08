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
`await` (the sequential case of continuations), `using` declarations (scoped dispose), and the host effects: the Dapper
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
  match mkNode rows (rows.length + 1) 0 with
  | some n => .ok n
  | none => .error "refused not a method body (no root operation)"

def refuse {α : Type} (what : String) : Except String α := .error ("refused " ++ what)

/-- What the translation reads of the export besides the member's own tree: the constants and the records' positional
properties (as the export lists them). -/
structure Ctx where
  recs : List Rec
  owner : String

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
  else if doc == "M:System.Environment.GetEnvironmentVariable(System.String)" then some ("host.env", false)
  else if doc.startsWith "M:Quarry.Abstractions.IMaintenanceStore." then
    -- a call of the database store a rule is given: the host answers it
    some ("store." ++ String.ofList ((doc.toList.drop "M:Quarry.Abstractions.IMaintenanceStore.".length).takeWhile (· != '(')), false)
  else none

/-- A fact of the host that a property read states: the kind of the host input. -/
def hostFact (doc : String) : Option String :=
  if doc == "P:Quarry.Service.Native.FeeNative.Available" then some "host.nativeAvailable"
  else if doc == "P:System.Environment.NewLine" then some "host.newline"
  else none

/-- The documentation id of a generic collection member, without the type arguments (the models are keyed by it). -/
def normDoc (d : String) : String :=
  let strip (pre repl : String) : Option String :=
    if d.startsWith pre then
      let rest := String.ofList (d.toList.drop pre.length)
      let after := (rest.toList.dropWhile (· != '}')).drop 1
      some (repl ++ String.ofList after)
    else none
  match strip "M:System.Collections.Generic.List{" "M:System.Collections.Generic.List`1" with
  | some r => r
  | none =>
    match strip "P:System.Collections.Immutable.ImmutableArray{" "P:System.Collections.Immutable.ImmutableArray`1" with
    | some r => r
    | none =>
      if d.startsWith "M:System.Linq.Enumerable.ToList``1(" then "M:System.Linq.Enumerable.ToList``1" else d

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

/-- The higher-order operation a LINQ member is, when its lambda is inlined (a lambda with one parameter). -/
def hofKind (doc : String) : Option String :=
  if doc.startsWith "M:System.Linq.Enumerable.Select``2(" then some "select"
  else if doc.startsWith "M:System.Linq.Enumerable.Where``1(" then some "where"
  else if doc.startsWith "M:System.Linq.Enumerable.OrderBy``2(" && !doc.contains "IComparer" then some "orderBy"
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
      else if n.extra == "Minus" then do pure (.call "OP:UnaryNegation(System.Int32)" [← tExpr c fuel v])
      else refuse s!"unary operator {n.extra}"
    | _ => refuse "unary shape"
  | "Binary" =>
    match n.kids with
    | [a, b] => if n.extra == "Divide" && (n.ty == "int" || n.ty == "long") then
                  do pure (.call s!"OP:Divide({sysName n.ty})" [← tExpr c fuel a, ← tExpr c fuel b])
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
  | "DelegateCreation" => refuse "delegate used as a value (not given to a higher-order call)"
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
      else do pure (.lit (← constValue ty text))
    | none => callE n.extra []
  | "PropertyReference" => do
    let recv ← match receiverOf n with
      | some r => do pure [← tExpr c fuel r]
      | none => pure []
    let args ← argExprs c false fuel (argsOf n)
    if let some kind := hostFact n.extra then pure (.effect kind false [])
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
        | "SwitchExpressionArm", [p, v] => do pure (← tPat c fuel p, ← tExpr c fuel v)
        | "SwitchExpressionArm", _ => refuse "switch arm with a guard"
        | k, _ => refuse s!"switch expression part {k}"
      pure (.matchArms s (parsed.map (·.1)) (parsed.map (·.2)))
    | [] => refuse "switch expression without a scrutinee"
  | k => refuse s!"expression {k}"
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
  | fuel + 1, n =>
    match hofKind n.extra, argsOf n with
    | some kind, [src, lam] =>
      if (argParts src).1 != "Explicit" || (argParts lam).1 != "Explicit" then refuse s!"argument {n.extra}" else
      match src.kids with
      | [s] => do
        let (x, body) ← tLambda c fuel lam
        pure (.hof kind (← tExpr c fuel s) x body)
      | _ => refuse "argument shape"
    | _, _ => do
        let recv ← match receiverOf n with
          | some r => do pure [← tExpr c fuel r]
          | none => pure []
        let args ← argExprs c false fuel (argsOf n)
        let isThis := match receiverOf n with | some r => r.kind == "InstanceReference" | none => false
        match effectOf n.extra with
        | some (kind, async) => pure (.effect kind async (recv ++ args))
        | none =>
          if n.extra == "M:System.Object.GetType" && isThis then pure (.lit (.str (classOfOwner c.owner)))
          else if n.extra == "M:System.Double.ToString" then
            -- the culture's symbols are stated facts of the host
            callE n.extra (recv ++ args ++ [.effect "host.culture.decimal" false [], .effect "host.culture.negative" false []])
          else if n.extra == "M:System.Text.StringBuilder.AppendLine(System.String)" || n.extra == "M:System.Text.StringBuilder.AppendLine" then
            callE n.extra (recv ++ args ++ [.effect "host.newline" false []])
          else if hasBody c n.extra then
            if (receiverOf n).isSome then refuse s!"call of the instance member {n.extra}" else do
              let all ← argExprs c true fuel (argsOf n)
              if all.any (fun a => match a with | .out _ _ => true | _ => false) then refuse s!"call with out arguments {n.extra}"
              else pure (.callFn n.extra all)
          else callE n.extra (recv ++ args)
/-- A lambda given to a higher-order call: its one parameter and its body expression (a block with one `return`). -/
def tLambda (c : Ctx) : Nat → Node → Except String (String × E)
  | 0, _ => refuse "lambda nested too deeply"
  | fuel + 1, arg =>
    match arg.kids with
    | [dc] =>
      if dc.kind != "DelegateCreation" then refuse "lambda argument shape" else
      match dc.kids with
      | [af] =>
        if af.kind != "AnonymousFunction" then refuse "lambda argument shape" else
        match af.extra.splitOn ";", af.kids with
        | [x], [blk] =>
          if blk.kind != "Block" then refuse "lambda body shape" else
          match blk.kids with
          | [r] =>
            if r.kind != "Return" then refuse "lambda with statements" else
            match r.kids with
            | [e] => do pure (x, ← tExpr c fuel e)
            | _ => refuse "lambda body shape"
          | _ => refuse "lambda with statements"
        | ps, _ => refuse s!"lambda with {ps.length} parameters"
      | _ => refuse "lambda argument shape"
    | _ => refuse "lambda argument shape"
/-- A pattern: `var x` and `_` anywhere, a constant, a list pattern with at most one slice. -/
def tPat (c : Ctx) : Nat → Node → Except String Pat
  | 0, _ => refuse "pattern nested too deeply"
  | fuel + 1, n =>
    match n.kind with
    | "DiscardPattern" => pure .any
    | "DeclarationPattern" =>
      match n.extra.splitOn " " with
      | [name, "var"] => pure (if name == "_" then .any else .bind name)
      | _ => refuse "typed declaration pattern"
    | "ConstantPattern" =>
      match n.kids with
      | [l] => if l.kind == "Literal" then do pure (.const (← literalOf l)) else refuse "constant pattern shape"
      | _ => refuse "constant pattern shape"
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
            match ← tPat c fuel p with
            | .any => pure (some none)
            | .bind x => pure (some (some x))
            | _ => refuse "slice pattern"
          | _ => refuse "slice pattern"
        | _ => refuse "list pattern with two slices"
      pure (.list (← pre.mapM (tPat c fuel)) slice (← post.mapM (tPat c fuel)))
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
  if n.extra == "M:System.Object.#ctor" then
    -- the base constructor of a class: nothing to do for the object's fields
    match n.kids with
    | [recv] => if recv.kind == "InstanceReference" then pure .skip else refuse s!"discarded call {n.extra}"
    | _ => refuse s!"discarded call {n.extra}"
  else if (normDoc n.extra).startsWith "M:System.Collections.Generic.List`1.Add(" then
    match receiverOf n, argsOf n with
    | some r, [a] =>
      if r.kind == "LocalReference" || r.kind == "ParameterReference" then do
        match ← argExprs c false fuel [a] with
        | [v] => pure (.assign r.extra (.call "OP:ListAppend" [.var r.extra, v]))
        | _ => refuse "list add shape"
      else refuse "list add on a non-local"
    | _, _ => refuse "list add shape"
  else if n.ty == "System.Text.StringBuilder" then
    match builderRoot fuel n with
    | some x => do pure (.assign x (← tExpr c fuel n))
    | none => refuse "builder call on a non-local"
  else match effectOf n.extra with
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
    if v.kind == "LocalReference" then do pure (.assign v.extra (.bin "Add" (.var v.extra) (.lit (.int 1))))
    else refuse "increment of a non-local"
  | "Decrement", [v] =>
    if v.kind == "LocalReference" then do pure (.assign v.extra (.bin "Subtract" (.var v.extra) (.lit (.int 1))))
    else refuse "decrement of a non-local"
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
    match n.kids with
    | [] => pure .skip
    | [init] => do pure (.assign n.extra (← tExpr c fuel init))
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
      if decl.kind == "VariableDeclarator" then do pure (.forEach decl.extra (← tExpr c fuel coll) (← tStmt c fuel body))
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
    | _ => refuse "throw shape"
  | "YieldReturn" =>
    match n.kids with
    | [e] => do pure (.assign "$y" (.call "OP:ListAppend" [.var "$y", ← tExpr c fuel e]))
    | _ => refuse "yield shape"
  | "YieldBreak" => pure (.ret (.var "$y"))
  | "Switch" =>
    match n.kids with
    | scrut :: cases => do
        let scrutE ← tExpr c fuel scrut
        let mut sections : List (Option E × S) := []
        for cs in cases do
          unless cs.kind == "SwitchCase" do refuse s!"switch section {cs.kind}"
          match cs.kids with
          | clause :: body =>
            let label ← match clause.extra, clause.kids with
              | "Default", _ => pure none
              | "SingleValue", [l] => do pure (some (← tExpr c fuel l))
              | k, _ => refuse s!"case label {k}"
            sections := sections ++ [(label, .seq (← body.mapM (tStmt c fuel)))]
          | [] => refuse "switch section without a label"
        -- the sections are tested in order; `default` is the last alternative
        let mut rest : S := .skip
        for (label, body) in sections.reverse do
          match label with
          | none => rest := body
          | some l => rest := .ite (.bin "Equals" scrutE l) body rest
        pure rest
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
    (if (n.kind == "Invocation" || n.kind == "ObjectCreation") && hasBody c n.extra then [n.extra] else [])
      ++ n.kids.flatMap (calleesOf c f)

/-- The kernel function of a member's body. An iterator (`yield`) runs to completion: it answers the list of the
yielded items. That is the iterator's meaning when its body is pure (no effect, no `await`), whatever the consumer, as
long as the consumer enumerates it fully: the laziness of an iterator shows only through effects and exceptions. -/
def translateBody (recs : List Rec) (owner : String) : Except String Fn := do
  let t ← treeOf recs owner
  let (isAsync, params) ← sigOf t.extra
  let c : Ctx := { recs, owner }
  -- a tree has at most one node per body record: the record count bounds the translation's fuel
  let fuel := (rowsOf recs owner).length.succ
  let body ← tStmt c fuel t
  let isIter := treeHas (fun m => m.kind == "YieldReturn" || m.kind == "YieldBreak") fuel t
  let impure := treeHas (fun m => m.kind == "Await" || (m.kind == "Invocation" && (effectOf m.extra).isSome)
      || (m.kind == "PropertyReference" && (hostFact m.extra).isSome)) fuel t
  if isIter && impure then refuse "iterator with effects (its laziness would be observable)" else
  let body := if isIter then S.seq [.assign "$y" (.lit (.list [])), body, .ret (.var "$y")] else body
  pure { body, params, isAsync, callees := calleesOf c fuel t, sql := sqlSites recs owner t }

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
          (acc ++ [(d, { params := fn.params.map (·.1), body := fn.body, ctor := d.contains ".#ctor", isAsync := fn.isAsync })])

/-- The kernel function of a member's body and the members it calls. -/
def translateAll (recs : List Rec) (owner : String) : Except String (Fn × List (String × FnDef)) := do
  let fn ← translateBody recs owner
  let defs ← calleeClosure recs 64 fn.callees []
  pure (fn, defs)

end CsharpExport.Translate
