import Noema.Core.Syntax
import PythonPlugin.Ast
/-!
# Python layer 2 to layer 3: the translation (WG-6551)

The mechanical rules from the typed Python AST (`PythonPlugin.Ast`) to Noema kernel definitions (`Noema.Core.Syntax`).
Each rule is stated once here.  A construct the rules do not cover is a **named refusal** at its position, never an
approximation.  A function is translated only when every construct in it is covered and every parameter has a declared
type (a stated input, checked by the agreement run `PythonPlugin.Agree` against CPython 3.10.6); otherwise the function
is reported with all its refusals.

Semantics the rules fix (each is exercised by the agreement run):
* Python `int` is the kernel's unbounded `int`; `bool` is `bool`; `str` is `str`.
* `//` and `%` are translated only with a positive literal divisor: for such divisors the kernel's `intDiv` and
  `intMod` (Euclidean) equal Python's floor division and modulo.  With other divisors they differ, so they are refused.
* `x & c` is translated for a constant `c >= 0`, as the sum over the set bits `j` of `c` of `((x // 2^j) % 2) * 2^j`, and for
  `c = -2^k`, as `(x // 2^k) * 2^k`.  Both are exact for every integer `x` (two's complement).  Other bitwise forms are
  refused.
* A test (`if`, `if` expression, `not`) takes Python's truth value: a bool is itself, an int is true when not 0, a
  string when not empty; other types are refused (`if:test-type`, `ifexp:test-type`, `op:unary-types`).
* `and` and `or` short-circuit: `a and b` is `if a then b else false`; `a or b` is `if a then true else b`.
* A chain of comparisons is the conjunction of its pairs.  `k in D` for a module dictionary constant `D` is a disjunction
  of equalities; `D[k]` is a chain of tests that fails (KeyError) when no key matches.
* A module constant is a name assigned exactly once at module level, to a literal or to a dictionary of int literals.
  Its uses are inlined.
* A block's `return` ends it; statements after a `return` are unreachable and are not translated.  An `if` continues with
  the statements after it in both branches.  A block that can end without `return` is refused (`block:fallthrough`).
* Parameters are curried `fn` binders in order; the body's value is the return value.
-/
namespace PythonPlugin
open Noema

/-- A refusal: the construct's name and where it starts. -/
structure Refusal where
  name : String
  line : Nat
  col : Nat
  deriving BEq, Inhabited

/-- A translation outcome: every refusal found (none is skipped), and the value when there are none. -/
structure Tr (α : Type) where
  errs : List Refusal
  val : Option α

def Tr.ok {α : Type} (a : α) : Tr α := ⟨[], some a⟩
def Tr.no {α : Type} (rs : List Refusal) : Tr α := ⟨rs, none⟩
def Tr.join {α β : Type} (a : Tr α) (b : Tr β) : Tr (α × β) :=
  ⟨a.errs ++ b.errs, match a.val, b.val with | some x, some y => some (x, y) | _, _ => none⟩

def refuseAt {α : Type} (p : Pos) (name : String) : Tr α := Tr.no [⟨name, p.line, p.col⟩]

/-- A builder: a kernel expression that waits for the names of the binders in scope (innermost first).  A variable is
found by its name, so a builder can be placed under any binders. -/
abbrev Env := List String
abbrev B := Env → Noema.Expr

namespace B
def var (n : String) : B := fun env => .var ((env.findIdx? (· == n)).getD 1000000000)
def lit (v : Lit) : B := fun _ => .lit v
def prim (p : Prim) (args : List B) : B := fun env => .prim p (args.map fun a => a env)
def ite (c t e : B) : B := fun env => .ite (c env) (t env) (e env)
def bind (n : String) (v body : B) : B := fun env => .letE (v env) (body (n :: env))
def ref (d : DefId) : B := fun _ => .ref d []
def app (f a : B) : B := fun env => .app (f env) (a env)
def fn (n : String) (dom cod : Ty) (body : B) : B := fun env => .fn dom [] cod (body (n :: "%self" :: env))
end B

/-- The fuel for nested expressions and blocks: a tree deeper than this is refused as `expr:depth`. -/
def fuelBound : Nat := 100000

/-- A translated value: its kernel type and its builder. -/
abbrev TE := Ty × B

/-- The truth value of a translated operand, as Python's `bool(x)` gives it: a bool is itself, an int is true when it
is not 0, a string when it is not empty.  Other types are not covered. -/
def truthy? (te : TE) : Option B :=
  match te.1 with
  | .bool => some te.2
  | .int => some (B.prim .boolNot [B.prim .intEq [te.2, B.lit (.int 0)]])
  | .str => some (B.prim .boolNot [B.prim .strEq [te.2, B.lit (.str "")]])
  | _ => none


/-- A module constant the rules inline: a literal, or a dictionary of int literals. -/
inductive ConstV where
  | int (v : Int)
  | bool (b : Bool)
  | str (s : String)
  | dict (entries : List (Int × Int))

/-- A translated module function: its definition name and its signature. -/
structure FnSig where
  id : DefId
  params : List Ty
  ret : Ty

/-- The translation context: the locals in scope (innermost first; a local of unknown type is `none`), the module
constants and the functions calls may name. -/
structure TCtx where
  locals : List (String × Option Ty)
  consts : List (String × ConstV)
  fns : List (String × FnSig)

def TCtx.push (c : TCtx) (n : String) (t : Option Ty) : TCtx := { c with locals := (n, t) :: c.locals }

def tyOfConst : ConstV → Option Ty
  | .int _ => some .int
  | .bool _ => some .bool
  | .str _ => some .str
  | .dict _ => none

def constB : ConstV → B
  | .int v => B.lit (.int v)
  | .bool b => B.lit (.bool b)
  | .str s => B.lit (.str s)
  | .dict _ => fun _ => .fail .int "a dictionary is not a value"

/-- An integer value from `ast` parts: sign and big-endian magnitude. -/
def intOfParts (neg : Bool) (mag : ByteArray) : Int :=
  let n : Int := mag.foldl (fun acc b => acc * 256 + b.toNat) 0
  if neg then -n else n

/-- The constant a literal node stands for, if the rules inline it. -/
def constOfPVal : PVal → Option ConstV
  | .int neg mag => some (.int (intOfParts neg mag))
  | .bool b => some (.bool b)
  | .str t => (String.fromUTF8? t).map ConstV.str
  | _ => none

/-- The int a literal expression or a negated or inverted literal denotes. -/
def intLiteral? : Expr → Option Int
  | .mk _ (.constant v) => match constOfPVal v with
    | some (.int n) => some n
    | _ => none
  | .mk _ (.unaryOp .uSub e) => (intLiteral? e).map (fun n => -n)
  | .mk _ (.unaryOp .invert e) => (intLiteral? e).map (fun n => -n - 1)
  | _ => none

/-- A positive literal divisor. -/
def posDivisor? (e : Expr) : Option Int :=
  match intLiteral? e with
  | some n => if 0 < n then some n else none
  | none => none

/-- `x & c` for a constant `c` the rules cover, if any. -/
def andConst? (c : Int) (x : B) : Option B :=
  if 0 ≤ c then
    let n := c.toNat
    let bits := (List.range 64).filter fun j => (n / 2 ^ j) % 2 == 1
    let term (j : Nat) : B :=
      B.prim .intMul [B.prim .intMod [B.prim .intDiv [B.var "%bitx", B.lit (.int (2 ^ j : Nat))], B.lit (.int 2)],
        B.lit (.int (2 ^ j : Nat))]
    some (B.bind "%bitx" x (bits.foldl (fun acc j => B.prim .intAdd [acc, term j]) (B.lit (.int 0))))
  else
    let m := (-c).toNat
    if m > 0 && (m &&& (m - 1)) == 0 then
      some (B.prim .intMul [B.prim .intDiv [x, B.lit (.int m)], B.lit (.int m)])
    else none

/-- `D[key]` for a dictionary constant: tests in order, failing (KeyError) when no key matches. -/
def dictLookup (entries : List (Int × Int)) (key : B) : B :=
  B.bind "%key" key (entries.foldr (fun (kv : Int × Int) acc =>
    B.ite (B.prim .intEq [B.var "%key", B.lit (.int kv.1)]) (B.lit (.int kv.2)) acc)
    (fun _ => .fail .int "KeyError"))

/-- `key in D` for a dictionary constant of int keys. -/
def dictMember (entries : List (Int × Int)) (key : B) : B :=
  B.bind "%key" key (entries.foldr (fun (kv : Int × Int) acc =>
    B.ite (B.prim .intEq [B.var "%key", B.lit (.int kv.1)]) (B.lit (.bool true)) acc)
    (B.lit (.bool false)))

/-- The name of an expression class, for a refusal. -/
def exprClass : ExprK → String
  | .boolOp .. => "BoolOp" | .binOp .. => "BinOp" | .unaryOp .. => "UnaryOp" | .ifExp .. => "IfExp"
  | .dict .. => "Dict" | .set .. => "Set" | .compare .. => "Compare" | .call .. => "Call"
  | .constant .. => "Constant" | .attribute .. => "Attribute" | .subscript .. => "Subscript"
  | .starred .. => "Starred" | .name .. => "Name" | .list .. => "List" | .tuple .. => "Tuple"
  | .slice .. => "Slice" | .other cls _ => cls

def binName : BinOp → String
  | .add => "Add" | .sub => "Sub" | .mult => "Mult" | .matMult => "MatMult" | .div => "Div" | .mod => "Mod"
  | .pow => "Pow" | .lShift => "LShift" | .rShift => "RShift" | .bitOr => "BitOr" | .bitXor => "BitXor"
  | .bitAnd => "BitAnd" | .floorDiv => "FloorDiv"

def cmpName : CmpOp → String
  | .eq => "Eq" | .notEq => "NotEq" | .lt => "Lt" | .ltE => "LtE" | .gt => "Gt" | .gtE => "GtE" | .is => "Is"
  | .isNot => "IsNot" | .inOp => "In" | .notIn => "NotIn"

/-- The entries of a dictionary constant named by an expression (only a name of a module constant qualifies). -/
def dictEntries? (c : TCtx) (e : Expr) : Option (List (Int × Int)) :=
  match e with
  | .mk _ (.name n _) =>
    if c.locals.any (·.1 == n) then none
    else match c.consts.find? (·.1 == n) with
      | some (_, .dict es) => some es
      | _ => none
  | _ => none

/-- One comparison of two translated operands, when the rules cover their types. -/
def cmpB (op : CmpOp) (x y : TE) : Option B :=
  match op, x.1, y.1 with
  | .eq, .int, .int => some (B.prim .intEq [x.2, y.2])
  | .notEq, .int, .int => some (B.prim .boolNot [B.prim .intEq [x.2, y.2]])
  | .lt, .int, .int => some (B.prim .intLt [x.2, y.2])
  | .gt, .int, .int => some (B.prim .intLt [y.2, x.2])
  | .ltE, .int, .int => some (B.prim .intLe [x.2, y.2])
  | .gtE, .int, .int => some (B.prim .intLe [y.2, x.2])
  | .eq, .bool, .bool => some (B.prim .boolEq [x.2, y.2])
  | .notEq, .bool, .bool => some (B.prim .boolNot [B.prim .boolEq [x.2, y.2]])
  | .eq, .str, .str => some (B.prim .strEq [x.2, y.2])
  | .notEq, .str, .str => some (B.prim .boolNot [B.prim .strEq [x.2, y.2]])
  | _, _, _ => none

/-- The conjunction of the tests of a comparison chain.  `lhs` is the translated left operand (`none` for a dictionary
constant, which is never a value); each pair gives its operator, its right operand's expression and its translation. -/
def cmpPairs (c : TCtx) (p : Pos) (lhs : Option (Tr TE))
    : List (CmpOp × Expr × Option (Tr TE)) → List Refusal × Option B
  | [] => ([], none)
  | (op, rhsE, rhs) :: more =>
    let here : List Refusal × Option B :=
      match op with
      | .inOp | .notIn =>
        match dictEntries? c rhsE, (lhs.bind (·.val)) with
        | some entries, some (.int, lb) =>
          let m := dictMember entries lb
          ([], some (if op == .notIn then B.prim .boolNot [m] else m))
        | some _, _ => ([⟨"cmp:in-operand-types", p.line, p.col⟩], none)
        | none, _ => ([⟨"cmp:in-non-dictionary", p.line, p.col⟩], none)
      | _ =>
        match lhs.bind (·.val), rhs.bind (·.val) with
        | some l, some r =>
          match cmpB op l r with
          | some b => ([], some b)
          | none => ([⟨s!"cmp:{cmpName op}-types", p.line, p.col⟩], none)
        | _, _ => ([], none)
    match more with
    | [] => here
    | _ :: _ =>
      let (es2, t2) := cmpPairs c p rhs more
      match here.2, t2 with
      | some t1, some b2 => (here.1 ++ es2, some (B.ite t1 b2 (B.lit (.bool false))))
      | _, _ => (here.1 ++ es2, none)

/-- A comparison chain.  Each operand is translated once (`none` for a dictionary constant). -/
def trCompare (tr : Expr → Tr TE) (c : TCtx) (p : Pos) (left : Expr) (ops : List CmpOp) (comps : List Expr) : Tr TE :=
  let operands := left :: comps
  let trs : List (Option (Tr TE)) := operands.map fun e =>
    if (dictEntries? c e).isSome then none else some (tr e)
  let operandErrs := trs.foldl (fun acc o => match o with | some r => acc ++ r.errs | none => acc) []
  let pairs : List (CmpOp × Expr × Option (Tr TE)) := (ops.zip (comps.zip trs.tail)).map fun (op, (e, t)) => (op, e, t)
  let (pErrs, val) := cmpPairs c p (trs.headD none) pairs
  match val with
  | some b => ⟨operandErrs ++ pErrs, some (.bool, b)⟩
  | none => Tr.no (operandErrs ++ pErrs)

/-- A binary operation.  Operands are translated by `tr`. -/
def trBin (tr : Expr → Tr TE) (p : Pos) (l : Expr) (op : BinOp) (r : Expr) : Tr TE :=
  let lr := tr l
  let rr := tr r
  let errs := lr.errs ++ rr.errs
  let bad (name : String) : Tr TE := ⟨errs ++ [⟨name, p.line, p.col⟩], none⟩
  match lr.val, rr.val with
  | some (tl, bl), some (tr', br) =>
    match op with
    | .add =>
      if tl == .int && tr' == .int then ⟨errs, some (.int, B.prim .intAdd [bl, br])⟩
      else if tl == .str && tr' == .str then ⟨errs, some (.str, B.prim .strAppend [bl, br])⟩
      else bad "op:add-types"
    | .sub => if tl == .int && tr' == .int then ⟨errs, some (.int, B.prim .intSub [bl, br])⟩ else bad "op:sub-types"
    | .mult => if tl == .int && tr' == .int then ⟨errs, some (.int, B.prim .intMul [bl, br])⟩ else bad "op:mult-types"
    | .floorDiv | .mod =>
      let name := if op == .floorDiv then "op:floordiv" else "op:mod"
      match posDivisor? r with
      | none => bad s!"{name}:divisor-not-positive-literal"
      | some d =>
        if tl != .int then bad s!"{name}:types"
        else
          let prim := if op == .floorDiv then Prim.intDiv else Prim.intMod
          ⟨errs, some (.int, B.prim prim [bl, B.lit (.int d)])⟩
    | .bitAnd =>
      if tl != .int then bad "op:bitand-types"
      else match intLiteral? r, intLiteral? l with
        | some cv, _ => match andConst? cv bl with
          | some b => ⟨errs, some (.int, b)⟩
          | none => bad "op:bitand-constant"
        | none, some cv => match andConst? cv br with
          | some b => ⟨errs, some (.int, b)⟩
          | none => bad "op:bitand-constant"
        | none, none => bad "op:bitand-variable"
    | other => bad s!"op:{binName other}"
  | _, _ => ⟨errs, none⟩

/-- Translate an expression.  `fuel` bounds the nesting depth. -/
def trExpr : Nat → TCtx → Expr → Tr TE
  | 0, _, .mk p _ => refuseAt p "expr:depth"
  | f + 1, c, e@(.mk p k) =>
    match k with
    | .constant v =>
      match constOfPVal v with
      | some cv => match tyOfConst cv with
        | some t => Tr.ok (t, constB cv)
        | none => refuseAt p "expr:constant"
      | none => refuseAt p "expr:constant"
    | .name n _ =>
      match c.locals.find? (·.1 == n) with
      | some (_, some t) => Tr.ok (t, B.var n)
      | some (_, none) => refuseAt p s!"type:unknown-local:{n}"
      | none =>
        match c.consts.find? (·.1 == n) with
        | some (_, cv) => match tyOfConst cv with
          | some t => Tr.ok (t, constB cv)
          | none => refuseAt p s!"expr:dictionary-value:{n}"
        | none => refuseAt p s!"name:global:{n}"
    | .unaryOp op x =>
      match op with
      | .invert => match intLiteral? e with
        | some n => Tr.ok (.int, B.lit (.int n))
        | none => refuseAt p "op:invert"
      | _ =>
        match trExpr f c x with
        | ⟨errs, none⟩ => Tr.no errs
        | ⟨errs, some (t, b)⟩ =>
          match op, t with
          | .not, _ =>
            match truthy? (t, b) with
            | some tb => ⟨errs, some (.bool, B.prim .boolNot [tb])⟩
            | none => ⟨errs ++ [⟨"op:unary-types", p.line, p.col⟩], none⟩
          | .uSub, .int => ⟨errs, some (.int, B.prim .intNeg [b])⟩
          | .uAdd, .int => ⟨errs, some (.int, b)⟩
          | _, _ => ⟨errs ++ [⟨"op:unary-types", p.line, p.col⟩], none⟩
    | .boolOp op vs =>
      let rs := vs.map (trExpr f c)
      let errs := rs.foldl (fun acc r => acc ++ r.errs) []
      match rs.mapM (·.val) with
      | none => Tr.no errs
      | some tes =>
        if !(tes.all fun te => te.1 == .bool) then Tr.no (errs ++ [⟨"boolop:non-bool", p.line, p.col⟩])
        else match tes.reverse with
          | [] => Tr.no errs
          | (_, last) :: restRev =>
            let combined : B := restRev.foldl (fun (acc : B) (te : TE) =>
              match op with
              | .and => B.ite te.2 acc (B.lit (.bool false))
              | .or => B.ite te.2 (B.lit (.bool true)) acc) last
            ⟨errs, some (.bool, combined)⟩
    | .binOp l op r => trBin (trExpr f c) p l op r
    | .ifExp t b o =>
      let tr3 := Tr.join (trExpr f c t) (Tr.join (trExpr f c b) (trExpr f c o))
      match tr3.val with
      | some (tt, (bt, bo)) =>
        match truthy? tt with
        | none => Tr.no (tr3.errs ++ [⟨"ifexp:test-type", p.line, p.col⟩])
        | some tb =>
          if bt.1 != bo.1 then Tr.no (tr3.errs ++ [⟨"ifexp:branch-types", p.line, p.col⟩])
          else ⟨tr3.errs, some (bt.1, B.ite tb bt.2 bo.2)⟩
      | none => Tr.no tr3.errs
    | .compare left ops comps => trCompare (trExpr f c) c p left ops comps
    | .subscript v s _ =>
      match v with
      | .mk _ (.name n _) =>
        if c.locals.any (·.1 == n) then refuseAt p "expr:subscript"
        else match dictEntries? c v with
          | some entries =>
            match trExpr f c s with
            | ⟨errs, some (.int, sb)⟩ => ⟨errs, some (.int, dictLookup entries sb)⟩
            | ⟨errs, _⟩ => Tr.no (errs ++ [⟨"subscript:key-type", p.line, p.col⟩])
          | none => refuseAt p "expr:subscript"
      | _ => refuseAt p "expr:subscript"
    | .call fn args kws =>
      match fn with
      | .mk _ (.name n _) =>
        match c.fns.find? (·.1 == n) with
        | none => refuseAt p s!"call:{n}"
        | some (_, sg) =>
          if !kws.isEmpty then refuseAt p s!"call:{n}:keyword-arguments"
          else if args.isEmpty && sg.params == [Ty.unit] then
            Tr.ok (sg.ret, B.app (B.ref sg.id) (B.lit .unit))
          else if args.length != sg.params.length then refuseAt p s!"call:{n}:arity"
          else
            let rs := args.map (trExpr f c)
            let errs := rs.foldl (fun acc r => acc ++ r.errs) []
            match rs.mapM (·.val) with
            | none => Tr.no errs
            | some tes =>
              if (tes.map (·.1)) != sg.params then
                Tr.no (errs ++ [⟨s!"call:{n}:argument-types", p.line, p.col⟩])
              else ⟨errs, some (sg.ret, tes.foldl (fun acc te => B.app acc te.2) (B.ref sg.id))⟩
      | .mk _ (.attribute _ a _) => refuseAt p s!"call:attribute:{a}"
      | _ => refuseAt p "call:expression"
    | .attribute _ a _ => refuseAt p s!"expr:attribute:{a}"
    | other => refuseAt p s!"expr:{exprClass other}"

/-- The curried function chain over parameters `(name, type)`, with `ret` the result: `fn` binders in order. -/
def arrowOf (ts : List Ty) (ret : Ty) : Ty := ts.foldr (fun t acc => .arrow t [] acc) ret

def fnChain (ps : List (String × Ty)) (ret : Ty) (body : B) : B :=
  match ps with
  | [] => body
  | (n, t) :: rest => B.fn n t (arrowOf (rest.map (·.2)) ret) (fnChain rest ret body)

/-- A statement's name for a refusal. -/
def stmtClass : StmtK → String
  | .functionDef .. => "FunctionDef" | .return_ .. => "Return" | .delete .. => "Delete"
  | .assign .. => "Assign" | .augAssign .. => "AugAssign" | .if_ .. => "If" | .raise_ .. => "Raise"
  | .assert_ .. => "Assert" | .import_ .. => "Import" | .importFrom .. => "ImportFrom"
  | .global_ .. => "Global" | .nonlocal_ .. => "Nonlocal" | .expr .. => "Expr" | .pass => "Pass"
  | .break_ => "Break" | .continue_ => "Continue" | .other cls _ => cls

/-- A block: its statements in order; the value of the block is the value of its first `return` reached. -/
def trBlock : Nat → TCtx → List Stmt → Tr TE
  | _, _, [] => Tr.no [⟨"block:fallthrough", 0, 0⟩]
  | 0, _, (.mk p _) :: _ => refuseAt p "stmt:depth"
  | f + 1, c, (.mk p k) :: rest =>
    match k with
    | .return_ (some v) => trExpr fuelBound c v
    | .return_ none => refuseAt p "stmt:return-none"
    | .assign [.mk _ (.name x _)] v => trAssign f c p x v rest
    | .augAssign (.mk tp (.name x _)) op v =>
      trAssign f c p x (.mk p (.binOp (.mk tp (.name x .load)) op v)) rest
    | .if_ t body orelse =>
      let tt := trExpr fuelBound c t
      let thenR := trBlock f c (body ++ rest)
      let elseR := trBlock f c (orelse ++ rest)
      let errs := tt.errs ++ thenR.errs ++ elseR.errs
      match tt.val, thenR.val, elseR.val with
      | some te, some (t1, b1), some (t2, b2) =>
        match truthy? te with
        | none => Tr.no (errs ++ [⟨"if:test-type", p.line, p.col⟩])
        | some tb =>
          if t1 != t2 then Tr.no (errs ++ [⟨"if:branch-types", p.line, p.col⟩])
          else ⟨errs, some (t1, B.ite tb b1 b2)⟩
      | some te, _, _ =>
        match truthy? te with
        | none => Tr.no (errs ++ [⟨"if:test-type", p.line, p.col⟩])
        | some _ => Tr.no errs
      | none, _, _ => Tr.no errs
    | .expr (.mk _ (.constant (.str _))) => trBlock f c rest
    | .pass => trBlock f c rest
    | other =>
      let here := [Refusal.mk ("stmt:" ++ stmtClass other) p.line p.col]
      Tr.no (here ++ (trBlock f c rest).errs)
where
  trAssign (f : Nat) (c : TCtx) (_p : Pos) (x : String) (v : Expr) (rest : List Stmt) : Tr TE :=
    let vr := trExpr fuelBound c v
    let restR := trBlock f (c.push x (vr.val.map (·.1))) rest
    let errs := vr.errs ++ restR.errs
    match vr.val, restR.val with
    | some (_, bv), some (tr, br) => ⟨errs, some (tr, B.bind x bv br)⟩
    | _, _ => Tr.no errs

end PythonPlugin
