import PythonPlugin.Blob
/-!
# Python layer-2 objects: the typed AST (WG-6551)

The layer-2 dialect of Python for CPython 3.10: the `ast` module's nodes, typed, decoded from the exported values
(`PythonPlugin.Blob`).  Each node carries its source position as `ast` reports it (lines are 1-based, columns are
UTF-8 byte offsets within the line, as `col_offset` is defined).  The classes the translation covers have their own
constructors; every other class is kept as `other cls children`, the raw values, so no node is dropped and a
construct never translated is named by its class (`Translate`).

The decoder is total: it fails on a value that is not an AST node of a class and shape it knows, and reports which.
-/
namespace PythonPlugin

/-- Where a node starts and ends, as `ast` gives it. -/
structure Pos where
  line : Nat
  col : Nat
  endLine : Nat
  endCol : Nat
  deriving BEq, Inhabited

inductive Ctx where
  | load | store | del
  deriving BEq, Inhabited

inductive BinOp where
  | add | sub | mult | matMult | div | mod | pow | lShift | rShift | bitOr | bitXor | bitAnd | floorDiv
  deriving BEq, Inhabited

inductive UnOp where
  | invert | not | uAdd | uSub
  deriving BEq, Inhabited

inductive BoolOp where
  | and | or
  deriving BEq, Inhabited

inductive CmpOp where
  | eq | notEq | lt | ltE | gt | gtE | is | isNot | inOp | notIn
  deriving BEq, Inhabited

mutual
/-- An expression with its position. -/
inductive Expr where
  | mk (pos : Pos) (k : ExprK)

/-- The expression forms.  `other` is a class the layer-2 dialect does not type (a comprehension, a lambda, an
await): its class name and its raw children stay, for the census and for the refusal. -/
inductive ExprK where
  | boolOp (op : BoolOp) (values : List Expr)
  | binOp (left : Expr) (op : BinOp) (right : Expr)
  | unaryOp (op : UnOp) (operand : Expr)
  | ifExp (test body orelse : Expr)
  | dict (keys : List (Option Expr)) (values : List Expr)
  | set (elts : List Expr)
  | compare (left : Expr) (ops : List CmpOp) (comparators : List Expr)
  | call (func : Expr) (args : List Expr) (keywords : List Keyword)
  | constant (value : PVal)
  | attribute (value : Expr) (attr : String) (ctx : Ctx)
  | subscript (value : Expr) (slice : Expr) (ctx : Ctx)
  | starred (value : Expr) (ctx : Ctx)
  | name (id : String) (ctx : Ctx)
  | list (elts : List Expr) (ctx : Ctx)
  | tuple (elts : List Expr) (ctx : Ctx)
  | slice (lower upper step : Option Expr)
  | other (cls : String) (children : List PVal)

/-- A keyword argument of a call; `name = none` is `**value`. -/
inductive Keyword where
  | mk (name : Option String) (value : Expr)

/-- A parameter with its annotation. -/
inductive Arg where
  | mk (pos : Pos) (name : String) (annotation : Option Expr)

/-- A statement with its position. -/
inductive Stmt where
  | mk (pos : Pos) (k : StmtK)

inductive StmtK where
  | functionDef (name : String) (args : Arguments) (body : List Stmt) (decorators : List Expr) (returns : Option Expr)
  | return_ (value : Option Expr)
  | delete (targets : List Expr)
  | assign (targets : List Expr) (value : Expr)
  | augAssign (target : Expr) (op : BinOp) (value : Expr)
  | if_ (test : Expr) (body orelse : List Stmt)
  | raise_ (exc cause : Option Expr)
  | assert_ (test : Expr) (msg : Option Expr)
  | import_ (names : List (String × Option String))
  | importFrom (module : Option String) (names : List (String × Option String)) (level : Nat)
  | global_ (names : List String)
  | nonlocal_ (names : List String)
  | expr (value : Expr)
  | pass
  | break_
  | continue_
  | other (cls : String) (children : List PVal)

/-- A function's parameters, in `ast.arguments` order. -/
inductive Arguments where
  | mk (posonly args : List Arg) (vararg : Option Arg) (kwonly : List Arg) (kwDefaults : List (Option Expr))
      (kwarg : Option Arg) (defaults : List Expr)
end

/-- A module: its statements. -/
structure Module where
  body : List Stmt

/-! ## Decoding from the exported values

Each decoder takes a fuel: the depth of the tree it may enter.  A node takes one unit of fuel for its children, so a
tree of depth `d` decodes with fuel `d`; a deeper tree is refused by name, never silently cut. -/

/-- A field by name, from a node's fields. -/
def fieldOf (fs : List (ByteArray × PVal)) (name : String) : Option PVal :=
  (fs.find? (fun p => p.1.data == name.toUTF8.data)).map (·.2)

/-- A non-negative integer attribute. -/
def attrNat? (attrs : List (ByteArray × PVal)) (name : String) : Option Nat :=
  match fieldOf attrs name with
  | some (.int false mag) => some (mag.foldl (fun acc b => acc * 256 + b.toNat) 0)
  | _ => none

/-- The text of a `str` value. -/
def textOf? : PVal → Option String
  | .str t => String.fromUTF8? t
  | _ => none

/-- The class name and fields and attributes of a node value. -/
def clsOf (v : PVal) : Except String (String × List (ByteArray × PVal) × List (ByteArray × PVal)) :=
  match v with
  | .node cls fs attrs =>
    match String.fromUTF8? cls with
    | some c => .ok (c, fs, attrs)
    | none => .error "node class is not text"
  | _ => .error "expected an AST node"

def posOf (attrs : List (ByteArray × PVal)) : Except String Pos :=
  match attrNat? attrs "lineno", attrNat? attrs "col_offset", attrNat? attrs "end_lineno", attrNat? attrs "end_col_offset" with
  | some l, some c, some el, some ec => .ok { line := l, col := c, endLine := el, endCol := ec }
  | _, _, _, _ => .error "node without a source position"

def ident (v : PVal) : Except String String :=
  match textOf? v with
  | some s => .ok s
  | none => .error "identifier is not text"

def count (v : PVal) : Except String Nat :=
  match v with
  | .int false mag => .ok (mag.foldl (fun acc b => acc * 256 + b.toNat) 0)
  | _ => .error "expected a count"

def ctxOf (v : PVal) : Except String Ctx := do
  let (cls, _, _) ← clsOf v
  match cls with
  | "Load" => pure .load
  | "Store" => pure .store
  | "Del" => pure .del
  | _ => .error s!"unknown context {cls}"

def binOpOf (v : PVal) : Except String BinOp := do
  let (cls, _, _) ← clsOf v
  match cls with
  | "Add" => pure .add | "Sub" => pure .sub | "Mult" => pure .mult | "MatMult" => pure .matMult
  | "Div" => pure .div | "Mod" => pure .mod | "Pow" => pure .pow | "LShift" => pure .lShift
  | "RShift" => pure .rShift | "BitOr" => pure .bitOr | "BitXor" => pure .bitXor | "BitAnd" => pure .bitAnd
  | "FloorDiv" => pure .floorDiv
  | _ => .error s!"unknown operator {cls}"

def unOpOf (v : PVal) : Except String UnOp := do
  let (cls, _, _) ← clsOf v
  match cls with
  | "Invert" => pure .invert | "Not" => pure .not | "UAdd" => pure .uAdd | "USub" => pure .uSub
  | _ => .error s!"unknown unary operator {cls}"

def boolOpOf (v : PVal) : Except String BoolOp := do
  let (cls, _, _) ← clsOf v
  match cls with
  | "And" => pure .and
  | "Or" => pure .or
  | _ => .error s!"unknown boolean operator {cls}"

def cmpOpOf (v : PVal) : Except String CmpOp := do
  let (cls, _, _) ← clsOf v
  match cls with
  | "Eq" => pure .eq | "NotEq" => pure .notEq | "Lt" => pure .lt | "LtE" => pure .ltE
  | "Gt" => pure .gt | "GtE" => pure .gtE | "Is" => pure .is | "IsNot" => pure .isNot
  | "In" => pure .inOp | "NotIn" => pure .notIn
  | _ => .error s!"unknown comparison {cls}"

/-- A list value: its elements, decoded one by one. -/
def listOf {α : Type} (f : PVal → Except String α) : PVal → Except String (List α)
  | .list xs => xs.mapM f
  | _ => .error "expected a list"

def fieldWith {α : Type} (fs : List (ByteArray × PVal)) (name : String) (f : PVal → Except String α) :
    Except String α :=
  match fieldOf fs name with
  | some v => f v
  | none => .error s!"missing field {name}"

/-- An optional field: `None` is the absent value. -/
def optWith {α : Type} (fs : List (ByteArray × PVal)) (name : String) (f : PVal → Except String α) :
    Except String (Option α) :=
  match fieldOf fs name with
  | none => .error s!"missing field {name}"
  | some .none => .ok none
  | some v => (f v).map some

def listField {α : Type} (fs : List (ByteArray × PVal)) (name : String) (f : PVal → Except String α) :
    Except String (List α) :=
  fieldWith fs name (listOf f)

/-- Expression node.  `fuel` is the depth it may enter. -/
def expr : Nat → PVal → Except String Expr
  | 0, _ => .error "expression nesting exceeds the tree"
  | fuel + 1, v => do
    let (cls, fs, attrs) ← clsOf v
    let pos ← posOf attrs
    let k : ExprK ← match cls with
      | "BoolOp" => do
        let op ← fieldWith fs "op" boolOpOf
        let vs ← listField fs "values" (expr fuel)
        pure (.boolOp op vs)
      | "BinOp" => do
        let l ← fieldWith fs "left" (expr fuel)
        let op ← fieldWith fs "op" binOpOf
        let r ← fieldWith fs "right" (expr fuel)
        pure (.binOp l op r)
      | "UnaryOp" => do
        let op ← fieldWith fs "op" unOpOf
        let x ← fieldWith fs "operand" (expr fuel)
        pure (.unaryOp op x)
      | "IfExp" => do
        let t ← fieldWith fs "test" (expr fuel)
        let b ← fieldWith fs "body" (expr fuel)
        let o ← fieldWith fs "orelse" (expr fuel)
        pure (.ifExp t b o)
      | "Dict" => do
        let ks ← listField fs "keys" (fun k => match k with
          | .none => .ok none
          | _ => (some ·) <$> expr fuel k)
        let vs ← listField fs "values" (expr fuel)
        pure (.dict ks vs)
      | "Set" => do
        pure (.set (← listField fs "elts" (expr fuel)))
      | "Compare" => do
        let l ← fieldWith fs "left" (expr fuel)
        let ops ← listField fs "ops" cmpOpOf
        let cs ← listField fs "comparators" (expr fuel)
        pure (.compare l ops cs)
      | "Call" => do
        let f ← fieldWith fs "func" (expr fuel)
        let args ← listField fs "args" (expr fuel)
        let kws ← listField fs "keywords" (fun kv => do
          let (_, kfs, _) ← clsOf kv
          let n ← optWith kfs "arg" ident
          let x ← fieldWith kfs "value" (expr fuel)
          pure (Keyword.mk n x))
        pure (.call f args kws)
      | "Constant" => do
        let value ← fieldWith fs "value" (fun x => .ok x)
        pure (.constant value)
      | "Attribute" => do
        let x ← fieldWith fs "value" (expr fuel)
        let a ← fieldWith fs "attr" ident
        let c ← fieldWith fs "ctx" ctxOf
        pure (.attribute x a c)
      | "Subscript" => do
        let x ← fieldWith fs "value" (expr fuel)
        let s ← fieldWith fs "slice" (expr fuel)
        let c ← fieldWith fs "ctx" ctxOf
        pure (.subscript x s c)
      | "Starred" => do
        let x ← fieldWith fs "value" (expr fuel)
        let c ← fieldWith fs "ctx" ctxOf
        pure (.starred x c)
      | "Name" => do
        let i ← fieldWith fs "id" ident
        let c ← fieldWith fs "ctx" ctxOf
        pure (.name i c)
      | "List" => do
        let es ← listField fs "elts" (expr fuel)
        let c ← fieldWith fs "ctx" ctxOf
        pure (.list es c)
      | "Tuple" => do
        let es ← listField fs "elts" (expr fuel)
        let c ← fieldWith fs "ctx" ctxOf
        pure (.tuple es c)
      | "Slice" => do
        let lo ← optWith fs "lower" (expr fuel)
        let hi ← optWith fs "upper" (expr fuel)
        let st ← optWith fs "step" (expr fuel)
        pure (.slice lo hi st)
      | _ => pure (.other cls (fs.map (·.2)))
    pure (.mk pos k)

/-- An import alias: the imported name and its `as` name. -/
def importAlias (v : PVal) : Except String (String × Option String) := do
  let (_, fs, _) ← clsOf v
  let n ← fieldWith fs "name" ident
  let a ← optWith fs "asname" ident
  pure (n, a)

/-- A parameter: name, annotation and position. -/
def arg : Nat → PVal → Except String Arg
  | 0, _ => .error "parameter nesting exceeds the tree"
  | fuel + 1, v => do
    let (_, fs, attrs) ← clsOf v
    let pos ← posOf attrs
    let n ← fieldWith fs "arg" ident
    let ann ← optWith fs "annotation" (expr fuel)
    pure (.mk pos n ann)

/-- A parameter list (`ast.arguments`). -/
def arguments : Nat → PVal → Except String Arguments
  | 0, _ => .error "parameter nesting exceeds the tree"
  | fuel + 1, v => do
    let (_, fs, _) ← clsOf v
    let po ← listField fs "posonlyargs" (arg fuel)
    let args2 ← listField fs "args" (arg fuel)
    let va ← optWith fs "vararg" (arg fuel)
    let ko ← listField fs "kwonlyargs" (arg fuel)
    let kd ← listField fs "kw_defaults" (fun k => match k with
      | .none => .ok none
      | _ => (some ·) <$> expr fuel k)
    let kw ← optWith fs "kwarg" (arg fuel)
    let ds ← listField fs "defaults" (expr fuel)
    pure (.mk po args2 va ko kd kw ds)

-- Statement node and statement list, mutually; each step takes one unit of fuel.
mutual
def stmtList : Nat → PVal → Except String (List Stmt)
  | 0, .list [] => .ok []
  | 0, _ => .error "statement nesting exceeds the tree"
  | fuel + 1, .list xs => xs.mapM (stmt fuel)
  | _, _ => .error "expected a list of statements"

def stmt : Nat → PVal → Except String Stmt
  | 0, _ => .error "statement nesting exceeds the tree"
  | fuel + 1, v => do
    let (cls, fs, attrs) ← clsOf v
    let pos ← posOf attrs
    let k : StmtK ← match cls with
      | "FunctionDef" => do
        let name ← fieldWith fs "name" ident
        let args ← fieldWith fs "args" (arguments fuel)
        let body ← fieldWith fs "body" (stmtList fuel)
        let decs ← listField fs "decorator_list" (expr fuel)
        let ret ← optWith fs "returns" (expr fuel)
        pure (.functionDef name args body decs ret)
      | "Return" => do pure (.return_ (← optWith fs "value" (expr fuel)))
      | "Delete" => do pure (.delete (← listField fs "targets" (expr fuel)))
      | "Assign" => do
        let ts ← listField fs "targets" (expr fuel)
        let x ← fieldWith fs "value" (expr fuel)
        pure (.assign ts x)
      | "AugAssign" => do
        let t ← fieldWith fs "target" (expr fuel)
        let op ← fieldWith fs "op" binOpOf
        let x ← fieldWith fs "value" (expr fuel)
        pure (.augAssign t op x)
      | "If" => do
        let t ← fieldWith fs "test" (expr fuel)
        let b ← fieldWith fs "body" (stmtList fuel)
        let o ← fieldWith fs "orelse" (stmtList fuel)
        pure (.if_ t b o)
      | "Raise" => do
        let e ← optWith fs "exc" (expr fuel)
        let c ← optWith fs "cause" (expr fuel)
        pure (.raise_ e c)
      | "Assert" => do
        let t ← fieldWith fs "test" (expr fuel)
        let m ← optWith fs "msg" (expr fuel)
        pure (.assert_ t m)
      | "Import" => do
        pure (.import_ (← listField fs "names" importAlias))
      | "ImportFrom" => do
        let m ← optWith fs "module" ident
        let ns ← listField fs "names" importAlias
        let lv ← fieldWith fs "level" count
        pure (.importFrom m ns lv)
      | "Global" => do pure (.global_ (← listField fs "names" ident))
      | "Nonlocal" => do pure (.nonlocal_ (← listField fs "names" ident))
      | "Expr" => do pure (.expr (← fieldWith fs "value" (expr fuel)))
      | "Pass" => pure .pass
      | "Break" => pure .break_
      | "Continue" => pure .continue_
      | _ => pure (.other cls (fs.map (·.2)))
    pure (.mk pos k)
end

/-- A module: its statements.  `fuel` bounds the tree depth, as above. -/
def moduleOf (fuel : Nat) (v : PVal) : Except String Module := do
  let (cls, fs, _) ← clsOf v
  if cls != "Module" then .error s!"expected Module, found {cls}"
  let body ← fieldWith fs "body" (stmtList fuel)
  pure { body }

end PythonPlugin
