import CsharpExport.Model
import CsharpExport.Kernel
/-!
# Translation of C# bodies to the kernel (WG-6542)

The body records of one member (`body` rows: owner, index, parent, kind, type, class, file, span, extra) form the
operation tree of the member. `translateBody` maps it to a kernel statement. Every operation kind or detail the
translation does not cover is a refusal with a name (`refused <kind>...`); a refusal is never a silent skip.

Modelled, with the translation rules: blocks, local declarations, expression statements (an assignment, an increment
or decrement, a call on a `StringBuilder` local, which is the local's new string), `for`, `foreach`, `while`,
`if` (a conditional statement), `break`, `continue`, `return`, `throw`, `switch` (as a chain of tests, in section
order, with `default` last), literals, locals and parameters, conversions (char to int), binary operators, the
conditional expression, invocations and property reads of the library models (`Kernel.model`), object creation of
the models, enum constants, array creation of constant elements, and property reads of a parameter object.
Out and ref arguments are refused (not in the subset yet).
-/
namespace CsharpExport.Translate
open CsharpExport CsharpExport.Kernel

/-- One body record: `idx`, `parent` (none for the root), `kind`, `type`, `extra` (decoded). -/
structure Row where
  idx : Nat
  parent : Option Nat
  kind : String
  ty : String
  extra : String

/-- The operation tree of a member. -/
structure Node where
  idx : Nat
  kind : String
  ty : String
  extra : String
  kids : List Node

def rowsOf (recs : List Rec) (owner : String) : List Row :=
  recs.filterMap fun r =>
    if r.tag == "body" && unhex (r.toks.getD 0 "") == owner then
      let p := r.toks.getD 2 "-"
      some { idx := natOf (r.toks.getD 1 "0"), parent := if p == "-" then none else some (natOf p),
             kind := r.toks.getD 3 "", ty := unhex (r.toks.getD 4 ""), extra := unhex (r.toks.getD 11 "") }
    else none

mutual
def mkNode (rows : List Row) : Nat → Nat → Option Node
  | 0, _ => none
  | fuel + 1, i =>
    match rows.find? (·.idx == i) with
    | none => none
    | some r => (mkKids rows fuel i).map fun ks =>
        { idx := i, kind := r.kind, ty := r.ty, extra := r.extra, kids := ks }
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

def isArgKind (n : Node) : Bool := n.kind == "Argument"

/-- The receiver of an invocation or property read: its first child, when it is not an argument. -/
def receiverOf (n : Node) : Option Node :=
  match n.kids with
  | k :: _ => if isArgKind k then none else some k
  | [] => none

def argsOf (n : Node) : List Node := n.kids.filter isArgKind

def argExprs (args : List Node) (tExpr : Node → Except String E) : Except String (List E) :=
  args.mapM fun a =>
    if a.extra.startsWith "Explicit None" then
      match a.kids with
      | [v] => tExpr v
      | _ => refuse "argument shape"
    else refuse s!"argument {a.extra}"

def binKind (op : String) : Bool :=
  ["Add", "Subtract", "Equals", "NotEquals", "LessThan", "LessThanOrEqual", "GreaterThan", "GreaterThanOrEqual",
   "ConditionalAnd", "ConditionalOr"].contains op

def literalOf (n : Node) : Except String V :=
  match n.ty with
  | "int" => match n.extra.toInt? with
    | some v => .ok (.int v)
    | none => refuse s!"literal {n.extra}"
  | "char" => match n.extra.toNat? with
    | some c => .ok (.chr c)
    | none => refuse s!"literal {n.extra}"
  | "string" => .ok (.str n.extra)
  | "bool" => .ok (.bool (n.extra == "True"))
  | t => refuse s!"literal of type {t}"

/-- The expression of an operation. The fuel bounds the depth of the tree (its size), so the recursion is
structural on it. -/
def tExpr : Nat → Node → Except String E
  | 0, _ => refuse "expression nested too deeply"
  | fuel + 1, n =>
  match n.kind with
  | "Literal" => do pure (.lit (← literalOf n))
  | "LocalReference" | "ParameterReference" => pure (.var n.extra)
  | "InstanceReference" => pure (.var "this")
  | "InterpolatedString" => do
      -- `$"..."`: the text parts and the holes, each hole converted to its string (invariant culture)
      let parts ← n.kids.mapM fun k =>
        if k.kind == "InterpolatedStringText" then
          match k.kids with
          | [l] => if l.kind == "Literal" then pure (.lit (.str l.extra)) else refuse "interpolated text shape"
          | _ => refuse "interpolated text shape"
        else if k.kind == "Interpolation" then
          match k.kids with
          | [e] => do pure (.toStr (← tExpr fuel e))
          | _ => refuse "interpolation with alignment or format"
        else refuse s!"interpolation part {k.kind}"
      match parts with
      | [] => pure (.lit (.str ""))
      | p :: ps => pure (ps.foldl (fun acc q => .bin "Add" acc q) p)
  | "Argument" | "VariableInitializer" =>
    match n.kids with
    | [v] => tExpr fuel v
    | _ => refuse s!"{n.kind} shape"
  | "Conversion" =>
    match n.kids with
    | [v] =>
      if n.ty == "long" && v.ty == "int" then do pure (.call "OP:ImplicitWidening(System.Int32,System.Int64)" [← tExpr fuel v])
      else if n.ty == "int" && v.ty == "char" then do pure (.toInt (← tExpr fuel v))
      else if n.ty == v.ty || n.ty == "System.Exception" || n.ty == "System.Collections.IEnumerable" then tExpr fuel v
      else refuse s!"conversion {v.ty} to {n.ty}"
    | _ => refuse "conversion shape"
  | "Unary" =>
    match n.kids with
    | [v] =>
      if n.extra == "Not" then do pure (.call "OP:LogicalNot(System.Boolean)" [← tExpr fuel v])
      else if n.extra == "Minus" then do pure (.call "OP:UnaryNegation(System.Int32)" [← tExpr fuel v])
      else refuse s!"unary operator {n.extra}"
    | _ => refuse "unary shape"
  | "Binary" =>
    match n.kids with
    | [a, b] => if binKind n.extra then do pure (.bin n.extra (← tExpr fuel a) (← tExpr fuel b))
                else refuse s!"operator {n.extra}"
    | _ => refuse "binary shape"
  | "Conditional" =>
    match n.kids with
    | [c, t, f] => if n.ty == "-" then refuse "conditional statement as a value"
                   else do pure (.cond (← tExpr fuel c) (← tExpr fuel t) (← tExpr fuel f))
    | _ => refuse "conditional expression shape"
  | "Invocation" => do
    let recv ← match receiverOf n with
      | some r => do pure [← tExpr fuel r]
      | none => pure []
    let args ← argExprs (argsOf n) (tExpr fuel)
    pure (.call n.extra (recv ++ args))
  | "ObjectCreation" => do pure (.call n.extra (← argExprs (argsOf n) (tExpr fuel)))
  | "FieldReference" => do pure (.call n.extra [])
  | "PropertyReference" => do
    let recv ← match receiverOf n with
      | some r => do pure [← tExpr fuel r]
      | none => pure []
    let args ← argExprs (argsOf n) (tExpr fuel)
    if n.extra.startsWith "P:System.String." then pure (.call n.extra (recv ++ args))
    else match recv, args with
      | [r], [] => do
          let name := (n.extra.splitOn ".").getLast?.getD ""
          pure (.field name r)
      | _, _ => refuse s!"property {n.extra}"
  | "ArrayCreation" =>
    match n.kids.find? (·.kind == "ArrayInitializer") with
    | some init => do pure (.arrOf (← init.kids.mapM (tExpr fuel)))
    | none => refuse "array creation without elements"
  | k => refuse s!"expression {k}"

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

def statementExpr (fuel : Nat) (n : Node) : Except String S :=
  match n.kind, n.kids with
  | "Invocation", [recv] =>
    -- the base constructor of a class (`Object..ctor`): nothing to do for the object's fields
    if n.extra == "M:System.Object.#ctor" && recv.kind == "InstanceReference" then pure .skip
    else refuse s!"discarded call {n.extra}"
  | "SimpleAssignment", [target, value] =>
    if target.kind == "LocalReference" || target.kind == "ParameterReference" then do
      pure (.assign target.extra (← tExpr fuel value))
    else if target.kind == "PropertyReference" && target.extra.startsWith "P:" then
      match receiverOf target with
      | some r =>
        if r.kind == "InstanceReference" then do
          let name := (target.extra.splitOn ".").getLast?.getD ""
          pure (.setField "this" name (← tExpr fuel value))
        else refuse "property store on a non-this receiver"
      | none => refuse "static property store"
    else refuse s!"assignment to {target.kind}"
  | "Increment", [v] =>
    if v.kind == "LocalReference" then do pure (.assign v.extra (.bin "Add" (.var v.extra) (.lit (.int 1))))
    else refuse "increment of a non-local"
  | "Decrement", [v] =>
    if v.kind == "LocalReference" then do pure (.assign v.extra (.bin "Subtract" (.var v.extra) (.lit (.int 1))))
    else refuse "decrement of a non-local"
  | "Invocation", _ =>
    if n.ty == "System.Text.StringBuilder" then
      match builderRoot fuel n with
      | some x => do pure (.assign x (← tExpr fuel n))
      | none => refuse "builder call on a non-local"
    else refuse s!"discarded call {n.extra}"
  | k, _ => refuse s!"statement expression {k}"

/-- The statement of an operation. -/
def tStmt : Nat → Node → Except String S
  | 0, _ => refuse "statement nested too deeply"
  | fuel + 1, n =>
  match n.kind with
  | "MethodBodyOperation" | "ConstructorBodyOperation" | "Block" | "VariableDeclarationGroup" | "VariableDeclaration" => do
      pure (.seq (← n.kids.mapM (tStmt fuel)))
  | "VariableDeclarator" =>
    match n.kids with
    | [] => pure .skip
    | [init] => do pure (.assign n.extra (← tExpr fuel init))
    | _ => refuse "declarator shape"
  | "ExpressionStatement" =>
    match n.kids with
    | [e] => statementExpr fuel e
    | _ => refuse "expression statement shape"
  | "Loop" =>
    match n.extra, n.kids with
    | "For", [before, cond, body, step] => do
        pure (.seq [← tStmt fuel before, .loop (← tExpr fuel cond) (← tStmt fuel body) (← tStmt fuel step)])
    | "ForEach", [coll, decl, body] =>
      if decl.kind == "VariableDeclarator" then do pure (.forEach decl.extra (← tExpr fuel coll) (← tStmt fuel body))
      else refuse "foreach variable"
    | "While", [cond, body] => do pure (.loop (← tExpr fuel cond) (← tStmt fuel body) .skip)
    | k, _ => refuse s!"loop {k}"
  | "Conditional" =>
    if n.ty != "-" then refuse "conditional expression as a statement"
    else match n.kids with
      | [c, t] => do pure (.ite (← tExpr fuel c) (← tStmt fuel t) .skip)
      | [c, t, f] => do pure (.ite (← tExpr fuel c) (← tStmt fuel t) (← tStmt fuel f))
      | _ => refuse "conditional statement shape"
  | "Branch" =>
    if n.extra == "Break" then pure .brk
    else if n.extra == "Continue" then pure .cont
    else refuse s!"branch {n.extra}"
  | "Return" =>
    match n.kids with
    | [] => pure (.ret (.lit .unit))
    | [e] => do pure (.ret (← tExpr fuel e))
    | _ => refuse "return shape"
  | "Throw" =>
    match n.kids with
    | [e] => do pure (.throw (← tExpr fuel e))
    | _ => refuse "throw shape"
  | "Switch" =>
    match n.kids with
    | scrut :: cases => do
        let scrutE ← tExpr fuel scrut
        let mut sections : List (Option E × S) := []
        for c in cases do
          unless c.kind == "SwitchCase" do refuse s!"switch section {c.kind}"
          match c.kids with
          | clause :: body =>
            let label ← match clause.extra, clause.kids with
              | "Default", _ => pure none
              | "SingleValue", [l] => do pure (some (← tExpr fuel l))
              | k, _ => refuse s!"case label {k}"
            sections := sections ++ [(label, .seq (← body.mapM (tStmt fuel)))]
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

/-- The statement of a member's body. -/
def translateBody (recs : List Rec) (owner : String) : Except String S := do
  let t ← treeOf recs owner
  -- a tree has at most one node per body record: the record count bounds the translation's fuel
  tStmt (rowsOf recs owner).length.succ t

end CsharpExport.Translate
