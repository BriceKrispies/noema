import Codegen.Target
/-!
# TypeScript source target for pure fixed-width functions (WG-7276)

One ES module. Calls resolve to typed functions in the same module. Check the whole call
graph, including private helpers, before printing any source. The target runs no toolchain.

All supported integers are exactly representable as ECMAScript numbers. Each leaf and each
arithmetic operation is narrowed to its declared width. A call or conditional therefore
already returns a narrowed value. Multiplication uses Math.imul for the low 32 bits, since
an ordinary number product can already have lost low bits before narrowing.
-/
namespace Codegen.TypeScript

open Codegen Codegen.Target Codegen.Text

/-- Narrowing and Math.imul introduce further nesting in the TypeScript parser. -/
def maxExpressionDepth : Nat := 32
def maxBranchDepth : Nat := 16
def maxFunctions : Nat := 128
def maxParameters : Nat := 64
def maxLocals : Nat := 256
def maxBodyNodes : Nat := 1024
def maxExpandedNodes : Nat := 1000000

/-- Strict module bindings, plus the runtime name needed by multiplication. -/
def reservedWords : List String :=
  ["arguments", "await", "break", "case", "catch", "class", "const", "continue", "debugger",
   "default", "delete", "do", "else", "enum", "eval", "export", "extends", "false", "finally",
   "for", "function", "if", "implements", "import", "in", "instanceof", "interface", "let",
   "new", "null", "package", "private", "protected", "public", "return", "static", "super",
   "switch", "this", "throw", "true", "try", "typeof", "var", "void", "while", "with", "yield",
   "Math"]

def supports : List (String × Support) :=
  [("ty.sint.8", .native), ("ty.sint.16", .native), ("ty.sint.32", .native),
   ("ty.uint.8", .native), ("ty.uint.16", .native), ("ty.uint.32", .native),
   ("ty.*", .refused "only signed and unsigned 8, 16 and 32 bit integers are supported"),
   ("decl.func", .native), ("st.ret", .native), ("st.set", .native), ("st.ite", .native),
   ("ex.var", .native), ("ex.int", .native), ("ex.call", .native), ("ex.select", .native),
   ("ex.bin.add", .native), ("ex.bin.sub", .native), ("ex.bin.mul", .shim "Math.imul"),
   ("ex.bin.band", .native), ("ex.bin.bor", .native), ("ex.bin.bxor", .native),
   ("ex.cmp.eq", .native), ("ex.cmp.ne", .native), ("ex.cmp.lt", .native),
   ("ex.cmp.le", .native), ("ex.cmp.gt", .native), ("ex.cmp.ge", .native),
   ("ex.*", .refused "expected a supported pure, fixed-width integer expression"),
   ("st.*", .refused "expected local assignments, structured conditionals and a final return"),
   ("decl.*", .refused "only function declarations are supported"),
   ("name.invalid", .refused "expected an ASCII identifier"),
   ("name.collision", .refused "duplicate function, parameter, local or export"),
   ("name.shadow", .refused "a parameter or local shadows a called function"),
   ("name.then-export", .refused "dynamic import treats a callable then export as a promise method"),
   ("export.missing", .refused "the requested export has no definition"),
   ("expr.depth", .refused ("expression nesting exceeds " ++ Nat.repr maxExpressionDepth)),
   ("branch.depth", .refused ("branch nesting exceeds " ++ Nat.repr maxBranchDepth)),
   ("module.size", .refused ("module exceeds " ++ Nat.repr maxFunctions ++ " functions")),
   ("func.size", .refused ("function exceeds " ++ Nat.repr maxParameters ++ " parameters, " ++
     Nat.repr maxLocals ++ " locals or " ++ Nat.repr maxBodyNodes ++ " body nodes")),
   ("func.link", .refused "a distinct link name requires an export alias"),
   ("func.shape", .refused "expected one entry block with a final return and no stack slots"),
   ("call.missing", .refused "no function in this module defines the callee"),
   ("call.arity", .refused "argument count differs from the callee signature"),
   ("call.cycle", .refused "recursive calls are unsupported"),
   ("call.budget", .refused ("expanded call tree exceeds " ++ Nat.repr maxExpandedNodes ++ " nodes")),
   ("local.target", .refused "an assignment must target a declared local"),
   ("local.uninitialized", .refused "local read before assignment on every path"),
   ("var.unbound", .refused "the expression refers to an undeclared parameter or local"),
   ("integer.range", .refused "integer bit pattern exceeds the declared width"),
   ("integer.type", .refused "operand and result types must match in width and signedness")]

def spec : TargetSpec :=
  { id := "typescript", version := 2, supports := supports, reserved := reservedWords,
    tools := [], steps := [], requiredFlags := [], forbiddenFlags := [],
    agreement :=
      { reference := "lean-fixed-width-integers", corpus := "typescript-integers",
        observables := ["outcome"], projections := [], variants := [("default", [])],
        memoryBytes := 8589934592, wallMs := 240000 },
    trusted := ["ECMAScript 2015 number and bitwise semantics, including unmodified Math.imul"],
    shapes := [("ident", "verbatim ASCII identifier"), ("integer", "number narrowed at each expression"),
               ("condition", "nonzero uint 8"), ("comparison", "0 or 1 at uint 8")] }

private def identStart (c : Char) : Bool := c.isAlpha || c == '_' || c == '$'

private def validName (x : String) : Bool :=
  match x.toList with
  | [] => false
  | c :: cs => identStart c && cs.all (fun a => identStart a || a.isDigit)

private def varType (vars : List Var) (x : String) : Option Ty :=
  (vars.find? (fun (.mk n _) => n == x)).map (fun (.mk _ t) => t)

private abbrev Signatures := List (String × Ty × List Var)

private def signatures (ds : List Decl) : Signatures :=
  ds.filterMap fun
    | .func (.mk n _ ret ps _ _ _ _) => some (n, ret, ps)
    | _ => none

private def exported (exports : Option (List String)) (name : String) : Bool :=
  match exports with
  | none => true
  | some names => names.contains name

/-- Count occurrences, including repeated calls to a shared helper. -/
private structure Facts where
  nodes : Nat := 0
  calls : List String := []
  assigned : List String := []

private def visit (s : Facts) : Except String Facts :=
  if s.nodes ≥ maxBodyNodes then .error "func.size" else .ok { s with nodes := s.nodes + 1 }

private def checkWidth (t : Ty) : Except String Unit := do
  unless spec.supports? (tyId t) do throw (tyId t)

private def checkType (actual expected : Ty) : Except String Unit := do
  checkWidth actual
  unless tyId actual == tyId expected do throw "integer.type"

/-- Stop at unsupported roots. In particular, never feed an unchecked deep tree or a
recursive type into the shared scanner. Its table checks the operators of every accepted tree. -/
private def checkExpr (sigs : Signatures) (vars : List Var) :
    Nat → Ty → Ex → Facts → Except String Facts
  | 0, _, _, _ => .error "expr.depth"
  | k + 1, expected, e, s => do
    let s ← visit s
    let recur := checkExpr sigs vars k
    match e with
    | .var x =>
      if x.startsWith refusedMarker then throw ("lowering.refused." ++ x)
      let some t := varType vars x | throw "var.unbound"
      unless s.assigned.contains x do throw "local.uninitialized"
      checkType t expected
      return s
    | .int t n =>
      checkType t expected
      if n ≥ pow2 t.bits then throw "integer.range"
      return s
    | .bin _ t a b =>
      checkType t expected
      recur t b (← recur t a s)
    | .cmp _ t a b =>
      checkType (.uint 8) expected
      checkWidth t
      recur t b (← recur t a s)
    | .select c a b =>
      let s ← recur (.uint 8) c s
      recur expected b (← recur expected a s)
    | .call name args =>
      if name.startsWith refusedMarker then throw ("lowering.refused." ++ name)
      if (varType vars name).isSome then throw "name.shadow"
      let some (ret, params) := sigs.lookup name | throw "call.missing"
      if params.length > maxParameters then throw "func.size"
      unless args.length == params.length do throw "call.arity"
      checkType ret expected
      let mut state := { s with calls := name :: s.calls }
      for arg in args, .mk _ t in params do
        state ← recur t arg state
      return state
    | .floatBits .. => throw "ex.floatBits"
    | .bnot .. => throw "ex.bnot"
    | .conv .. => throw "ex.conv"
    | .bitcast .. => throw "ex.bitcast"
    | .sat .. => throw "ex.sat"
    | .sqrt .. => throw "ex.sqrt"
    | .load .. => throw "ex.load"
    | .offset .. => throw "ex.offset"
    | .addr .. => throw "ex.addr"
    | .funcRef .. => throw "ex.funcRef"
    | .callInd .. => throw "ex.callInd"
    | .mkAgg .. => throw "ex.mkAgg"
    | .field .. => throw "ex.field"
    | .mkSum .. => throw "ex.mkSum"
    | .mkArr .. => throw "ex.mkArr"
    | .arrLen .. => throw "ex.arrLen"
    | .arrGet .. => throw "ex.arrGet"
    | .arrSet .. => throw "ex.arrSet"
    | .arrPush .. => throw "ex.arrPush"
    | .arrMake .. => throw "ex.arrMake"
    | .arrSlice .. => throw "ex.arrSlice"
    | .arrConcat .. => throw "ex.arrConcat"
    | .strLit .. => throw "ex.strLit"
    | .strOp op _ => throw (strOpId op)
    | .bigOp op _ => throw (bigOpId op)
    | .recUpd .. => throw "ex.recUpd"
    | .mkClo .. => throw "ex.mkClo"
    | .callClo .. => throw "ex.callClo"

/-- Only the final top-level statement can return. Both arms start with the same
initialized variables, and only their intersection is initialized after the join. -/
private def checkBlock (sigs : Signatures) (vars locals : List Var) :
    Nat → List St → Facts → Except String Facts
  | 0, _, _ => .error "branch.depth"
  | k + 1, stmts, s => do
    let expr := checkExpr sigs vars (maxExpressionDepth + 1)
    let mut state := s
    for stmt in stmts do
      state ← visit state
      match stmt with
      | .set x e =>
        let some t := varType locals x | throw "local.target"
        state ← expr t e state
        state := { state with assigned := Target.add state.assigned x }
      | .ite c a b =>
        let start ← expr (.uint 8) c state
        let left ← checkBlock sigs vars locals k a start
        let right ← checkBlock sigs vars locals k b { left with assigned := start.assigned }
        state := { right with assigned := left.assigned.filter right.assigned.contains }
      | _ => throw "func.shape"
    return state

private def checkBody (sigs : Signatures) (f : Func) : Except String Facts := do
  let .mk _ _ ret params locals [] entry [.mk label body] := f | throw "func.shape"
  if entry != label then throw "func.shape"
  if params.length > maxParameters || locals.length > maxLocals || body.length > maxBodyNodes then
    throw "func.size"
  let .ret e :: rev := body.reverse | throw "func.shape"
  let vars := params ++ locals
  let names := vars.map fun (.mk x _) => x
  if names.eraseDups.length != names.length then throw "name.collision"
  checkWidth ret
  for .mk _ t in vars do checkWidth t
  let start : Facts := { nodes := 1, assigned := params.map fun (.mk x _) => x }
  let s ← checkBlock sigs vars locals (maxBranchDepth + 1) rev.reverse start
  checkExpr sigs vars (maxExpressionDepth + 1) ret e s

/-- An acyclic graph can still have exponentially many invocations. Cache the expanded
node count of each function, charging both arms and each occurrence of a call. More
active frames than definitions indicate a cycle. No graph expansion is performed. -/
private def countCalls (graph : List (String × Facts)) :
    Nat → String → List (String × Nat) → Except String (List (String × Nat))
  | 0, _, _ => .error "call.cycle"
  | k + 1, n, done => do
    if (done.lookup n).isSome then return done
    let some f := graph.lookup n | throw "call.missing"
    let mut cost := f.nodes
    let mut cache := done
    for name in f.calls do
      cache ← countCalls graph k name cache
      let some subtotal := cache.lookup name | throw "call.missing"
      cost := cost + subtotal
      if cost > maxExpandedNodes then throw "call.budget"
    return (n, cost) :: cache

private def reject (site id : String) : Use := { site, ids := [id], names := [] }

/-- Refuse a non-function without scanning arbitrarily nested types in its signature. -/
private def unsupportedDecl : Decl → Use
  | .externFunc n .. => reject ("extern " ++ n) "decl.externFunc"
  | .externData n .. => reject ("extern " ++ n) "decl.externData"
  | .data n .. => reject ("data " ++ n) "decl.data"
  | .note _ => reject "note" "decl.note"
  | .aggregate n _ => reject ("aggregate " ++ n) "decl.aggregate"
  | .sum n _ => reject ("sum " ++ n) "decl.sum"
  | .func _ => reject "function" "func.shape"

private def scan (exports : Option (List String)) (ds : List Decl) : List Use := Id.run do
  if ds.length > maxFunctions then return [reject "module" "module.size"]
  let sigs := signatures ds
  if let some names := exports then
    if names.any (fun x => (sigs.lookup x).isNone) then return [reject "module" "export.missing"]
    if names.length > ds.length || names.eraseDups.length != names.length then
      return [reject "module" "name.collision"]
  let mut graph := []
  let mut uses := []
  for d in ds do
    let .func f@(.mk n link _ _ _ _ _ _) := d | return [unsupportedDecl d]
    let site := "func " ++ n
    if (graph.lookup n).isSome then return [reject site "name.collision"]
    if n == "then" && exported exports n then return [reject site "name.then-export"]
    if !link.isEmpty && link != n then return [reject site "func.link"]
    match checkBody sigs f with
    | .error id => return [reject site id]
    | .ok facts =>
      let u := declUse d
      unless u.names.all validName do return [reject site "name.invalid"]
      if let some x := u.names.find? (·.startsWith refusedMarker) then
        return [reject site ("lowering.refused." ++ x)]
      uses := u :: uses
      graph := (n, facts) :: graph
  let mut cache := []
  for (n, _) in graph do
    match countCalls graph graph.length n cache with
    | .error id => return [reject ("func " ++ n) id]
    | .ok done => cache := done
  return uses.reverse

/-- Narrow by zero extension or sign extension. These bitwise conversions also turn
JavaScript negative zero into the single integer zero. -/
private def narrow (t : Ty) (value : Text) : Text :=
  match t with
  | .uint 32 => join [.str "(", value, .str " >>> 0)"]
  | .sint 32 => join [.str "(", value, .str " | 0)"]
  | .uint 8 | .uint 16 => join [.str "(", value, .str " & ", ofNat (pow2 t.bits - 1), .str ")"]
  | .sint 8 | .sint 16 =>
    let shift := ofNat (32 - t.bits)
    join [.str "((", value, .str " << ", shift, .str ") >> ", shift, .str ")"]
  | _ => .nil

private def cmpToken : CmpOp → String
  | .eq => " === " | .ne => " !== " | .lt => " < " | .le => " <= "
  | .gt => " > " | .ge => " >= " | .ord | .uno => ""

private def expression (vars : List Var) : Ex → Text
  | .var x => narrow ((varType vars x).getD .void) (.str x)
  | .int t n => narrow t (ofNat n)
  | .bin op t a b =>
    let x := expression vars a
    let y := expression vars b
    narrow t (match op with
      | .add => join [x, .str " + ", y]
      | .sub => join [x, .str " - ", y]
      | .mul => join [.str "Math.imul(", x, .str ", ", y, .str ")"]
      | .band => join [.str "(", x, .str " & ", y, .str ")"]
      | .bor => join [.str "(", x, .str " | ", y, .str ")"]
      | .bxor => join [.str "(", x, .str " ^ ", y, .str ")"]
      | _ => .nil)
  | .cmp op _ a b =>
    join [.str "(", expression vars a, .str (cmpToken op), expression vars b, .str " ? 1 : 0)"]
  | .select c a b =>
    join [.str "(", expression vars c, .str " !== 0 ? ", expression vars a,
          .str " : ", expression vars b, .str ")"]
  | .call n args => join [.str n, .str "(", sepBy (.str ", ") (args.map (expression vars)), .str ")"]
  | _ => .nil

mutual
private def statements (vars : List Var) (indent : String) : List St → Text
  | [] => .nil
  | st :: rest => .cat (statement vars indent st) (statements vars indent rest)

private def statement (vars : List Var) (indent : String) : St → Text
  | .set x e => join [.str (indent ++ x ++ " = "), expression vars e, .str ";\n"]
  | .ret e => join [.str (indent ++ "return "), expression vars e, .str ";\n"]
  | .ite c t e =>
    let inner := indent ++ "  "
    join [.str (indent ++ "if ("), expression vars c, .str " !== 0) {\n", statements vars inner t,
          .str (indent ++ "} else {\n"), statements vars inner e, .str (indent ++ "}\n")]
  | _ => .nil
end

private def declaration (exports : Option (List String)) : Decl → Text
  | .func (.mk n _ _ params locals _ _ [.mk _ body]) =>
    let args := params.map (fun (.mk x _) => Text.str (x ++ ": number"))
    let bindings := locals.map (fun (.mk x _) => Text.str ("  let " ++ x ++ ": number;\n"))
    join [if exported exports n then .str "export " else .nil, .str "function ", .str n,
          .str "(", sepBy (.str ", ") args, .str "): number {\n", join bindings,
          statements (params ++ locals) "  " body, .str "}\n"]
  | _ => .nil

private def targetFor (exports : Option (List String)) : Target Module :=
  { spec := spec, uses := fun (.mk ds) => scan exports ds,
    print := fun (.mk ds) =>
      let header := if ds.isEmpty || exports == some [] then Text.str "export {};\n" else .nil
      .cat header (sepBy (.str "\n") (ds.map (declaration exports))) }

def target : Target Module := targetFor none

def check (m : Module) : List Refusal := target.check m

def emit (m : Module) : Emission := target.emit m

/-- Expose only the requested functions. Helpers remain lexically private to this ES module. -/
def emitExports (m : Module) (exports : List String) : Emission :=
  (targetFor (some exports)).emit m

end Codegen.TypeScript
