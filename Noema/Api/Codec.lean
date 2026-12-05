import Noema.Api.Json
import Noema.Graph.Object
import Noema.Build.Named
import Noema.Core.Machine
/-!
# JSON codec for semantic objects (agent wire format)

The structured format in which agents submit and receive semantic objects.
It is a *transport encoding* of the canonical objects, not a second program
representation: decoding produces kernel values, which are then validated by
the transaction pipeline like any other input.

Expressions are accepted either in de Bruijn form (`{"var": 0}`) or in named
form (`{"named": ...}` using `NExpr`, resolved by `NExpr.toDB`). Responses always
use de Bruijn form, which is canonical.
-/
namespace Noema.Api
open Noema.Json

def allPrims : List Prim :=
  [.intAdd, .intSub, .intMul, .intDiv, .intMod, .intNeg, .intLt, .intLe, .intEq,
   .boolNot, .boolAnd, .boolOr, .boolEq, .strAppend, .strEq, .strLen, .strOfInt,
   .u64Add, .u64Sub, .u64Mul, .u64AddChecked, .u64SubChecked, .u64MulChecked,
   .u64Lt, .u64Eq, .u64OfInt, .u64ToInt]

def _root_.Noema.Prim.name : Prim → String
  | .intAdd => "int.add" | .intSub => "int.sub" | .intMul => "int.mul" | .intDiv => "int.div"
  | .intMod => "int.mod" | .intNeg => "int.neg" | .intLt => "int.lt" | .intLe => "int.le"
  | .intEq => "int.eq" | .boolNot => "bool.not" | .boolAnd => "bool.and" | .boolOr => "bool.or"
  | .boolEq => "bool.eq" | .strAppend => "str.append" | .strEq => "str.eq" | .strLen => "str.len"
  | .strOfInt => "str.ofInt" | .u64Add => "u64.add" | .u64Sub => "u64.sub" | .u64Mul => "u64.mul"
  | .u64AddChecked => "u64.addChecked" | .u64SubChecked => "u64.subChecked"
  | .u64MulChecked => "u64.mulChecked" | .u64Lt => "u64.lt" | .u64Eq => "u64.eq"
  | .u64OfInt => "u64.ofInt" | .u64ToInt => "u64.toInt"

def _root_.Noema.Prim.ofName (s : String) : Option Prim := allPrims.find? (·.name == s)

theorem _root_.Noema.Prim.ofName_name (p : Prim) : Prim.ofName p.name = some p := by
  cases p <;> rfl

abbrev D := Except String

def need (o : Option α) (msg : String) : D α := match o with | some a => .ok a | none => .error msg

/-! ## Types -/

mutual
def encTy : Ty → J
  | .int => .str "int" | .bool => .str "bool" | .str => .str "str" | .unit => .str "unit" | .u64 => .str "u64"
  | .tvar i => .obj [("tvar", .num i)]
  | .arrow a e b => .obj [("arrow", .arr [encTy a, .arr (e.map .str), encTy b])]
  | .adt n args => .obj [("adt", .arr [.str n, .arr (encTyList args)])]
def encTyList : List Ty → List J
  | [] => []
  | t :: ts => encTy t :: encTyList ts
end

def decStrList : List J → D (List String)
  | [] => .ok []
  | j :: js => do .ok ((← need j.getStr? "expected string") :: (← decStrList js))

mutual
def decTy : J → D Ty
  | .str "int" => .ok .int | .str "bool" => .ok .bool | .str "str" => .ok .str
  | .str "unit" => .ok .unit | .str "u64" => .ok .u64
  | .obj [("tvar", .num i)] => if 0 ≤ i then .ok (.tvar i.toNat) else .error "negative tvar"
  | .obj [("arrow", .arr [a, .arr e, b])] => do .ok (.arrow (← decTy a) (← decStrList e) (← decTy b))
  | .obj [("adt", .arr [.str n, .arr args])] => do .ok (.adt n (← decTyList args))
  | _ => .error "malformed type"
def decTyList : List J → D (List Ty)
  | [] => .ok []
  | j :: js => do .ok ((← decTy j) :: (← decTyList js))
end

/-! ## Literals -/

def encLit : Lit → J
  | .int v => .obj [("int", .num v)]
  | .bool b => .obj [("bool", .bool b)]
  | .str s => .obj [("str", .str s)]
  | .unit => .obj [("unit", .null)]
  | .u64 v => .obj [("u64", .num v.toNat)]

def decLit : J → D Lit
  | .obj [("int", .num v)] => .ok (.int v)
  | .obj [("bool", .bool b)] => .ok (.bool b)
  | .obj [("str", .str s)] => .ok (.str s)
  | .obj [("unit", .null)] => .ok .unit
  | .obj [("u64", .num v)] =>
    if 0 ≤ v ∧ v < UInt64.size then .ok (.u64 (UInt64.ofNat v.toNat)) else .error "u64 out of range"
  | _ => .error "malformed literal"

/-! ## Expressions (de Bruijn) -/

mutual
def encExpr : Expr → J
  | .var i => .obj [("var", .num i)]
  | .lit l => .obj [("lit", encLit l)]
  | .fn a e c b => .obj [("fn", .obj [("dom", encTy a), ("eff", .arr (e.map .str)), ("cod", encTy c), ("body", encExpr b)])]
  | .app f a => .obj [("app", .arr [encExpr f, encExpr a])]
  | .letE v b => .obj [("let", .arr [encExpr v, encExpr b])]
  | .ref d ts => .obj [("ref", .arr [.str d, .arr (encTyList ts)])]
  | .con t ts k args => .obj [("con", .obj [("type", .str t), ("targs", .arr (encTyList ts)), ("ctor", .num k), ("args", .arr (encExprList args))])]
  | .case s alts => .obj [("case", .arr [encExpr s, .arr (encExprList alts)])]
  | .prim p args => .obj [("prim", .arr [.str p.name, .arr (encExprList args)])]
  | .ite c t e => .obj [("if", .arr [encExpr c, encExpr t, encExpr e])]
  | .perform op a => .obj [("perform", .arr [.str op, encExpr a])]
  | .fail ty m => .obj [("fail", .arr [encTy ty, .str m])]
def encExprList : List Expr → List J
  | [] => []
  | e :: es => encExpr e :: encExprList es
end

mutual
def decExpr : J → D Expr
  | .obj [("var", .num i)] => if 0 ≤ i then .ok (.var i.toNat) else .error "negative variable index"
  | .obj [("lit", l)] => do .ok (.lit (← decLit l))
  | .obj [("fn", .obj [("dom", a), ("eff", .arr e), ("cod", c), ("body", b)])] => do
    .ok (.fn (← decTy a) (← decStrList e) (← decTy c) (← decExpr b))
  | .obj [("app", .arr [f, a])] => do .ok (.app (← decExpr f) (← decExpr a))
  | .obj [("let", .arr [v, b])] => do .ok (.letE (← decExpr v) (← decExpr b))
  | .obj [("ref", .arr [.str d, .arr ts])] => do .ok (.ref d (← decTyList ts))
  | .obj [("con", .obj [("type", .str t), ("targs", .arr ts), ("ctor", .num k), ("args", .arr args)])] => do
    if k < 0 then .error "negative constructor index" else
    .ok (.con t (← decTyList ts) k.toNat (← decExprList args))
  | .obj [("case", .arr [s, .arr alts])] => do .ok (.case (← decExpr s) (← decExprList alts))
  | .obj [("prim", .arr [.str p, .arr args])] => do
    .ok (.prim (← need (Prim.ofName p) s!"unknown primitive '{p}'") (← decExprList args))
  | .obj [("if", .arr [c, t, e])] => do .ok (.ite (← decExpr c) (← decExpr t) (← decExpr e))
  | .obj [("perform", .arr [.str op, a])] => do .ok (.perform op (← decExpr a))
  | .obj [("fail", .arr [ty, .str m])] => do .ok (.fail (← decTy ty) m)
  | .obj [("named", n)] => do
    let ne ← decNExpr n
    ne.toDB []
  | _ => .error "malformed expression"
def decExprList : List J → D (List Expr)
  | [] => .ok []
  | j :: js => do .ok ((← decExpr j) :: (← decExprList js))
/-- Named form: `{"v": "x"}`, `{"lam": {"self": "f", "x": "n", "dom": T, "eff": [...], "cod": T, "body": N}}`,
`{"let": ["x", N, N]}`, `{"case": [N, [[["a","b"], N], ...]]}`; other forms as in de Bruijn
syntax with named sub-terms. -/
def decNExpr : J → D NExpr
  | .obj [("v", .str x)] => .ok (.var x)
  | .obj [("lit", l)] => do .ok (.lit (← decLit l))
  | .obj [("lam", .obj [("self", .str f), ("x", .str x), ("dom", a), ("eff", .arr e), ("cod", c), ("body", b)])] => do
    .ok (.fn f x (← decTy a) (← decStrList e) (← decTy c) (← decNExpr b))
  | .obj [("app", .arr [f, a])] => do .ok (.app (← decNExpr f) (← decNExpr a))
  | .obj [("let", .arr [.str x, v, b])] => do .ok (.letE x (← decNExpr v) (← decNExpr b))
  | .obj [("ref", .arr [.str d, .arr ts])] => do .ok (.ref d (← decTyList ts))
  | .obj [("con", .obj [("type", .str t), ("targs", .arr ts), ("ctor", .num k), ("args", .arr args)])] => do
    if k < 0 then .error "negative constructor index" else
    .ok (.con t (← decTyList ts) k.toNat (← decNExprList args))
  | .obj [("case", .arr [s, .arr alts])] => do .ok (.case (← decNExpr s) (← decNAlts alts))
  | .obj [("prim", .arr [.str p, .arr args])] => do
    .ok (.prim (← need (Prim.ofName p) s!"unknown primitive '{p}'") (← decNExprList args))
  | .obj [("if", .arr [c, t, e])] => do .ok (.ite (← decNExpr c) (← decNExpr t) (← decNExpr e))
  | .obj [("perform", .arr [.str op, a])] => do .ok (.perform op (← decNExpr a))
  | .obj [("fail", .arr [ty, .str m])] => do .ok (.fail (← decTy ty) m)
  | _ => .error "malformed named expression"
def decNExprList : List J → D (List NExpr)
  | [] => .ok []
  | j :: js => do .ok ((← decNExpr j) :: (← decNExprList js))
def decNAlts : List J → D (List (List String × NExpr))
  | [] => .ok []
  | .arr [.arr xs, e] :: js => do .ok (((← decStrList xs), (← decNExpr e)) :: (← decNAlts js))
  | _ :: _ => .error "malformed case alternative"
end

/-! ## Objects -/

def encList (f : α → J) (xs : List α) : J := .arr (xs.map f)

def decList (f : J → D α) : J → D (List α)
  | .arr xs => xs.mapM f
  | _ => .error "expected array"

def field (j : J) (k : String) : D J := need (j.get? k) s!"missing field '{k}'"
def fieldStr (j : J) (k : String) : D String := do need (← field j k).getStr? s!"field '{k}' must be a string"
def fieldNat (j : J) (k : String) : D Nat := do need (← field j k).getNat? s!"field '{k}' must be a natural number"

def encCtor (c : CtorDecl) : J := .obj [("name", .str c.name), ("fields", .arr (encTyList c.fields))]
def decCtor (j : J) : D CtorDecl := do
  .ok { name := ← fieldStr j "name", fields := ← decList decTy (← field j "fields") }

def encTransition (t : TransitionDecl) : J :=
  .obj [("name", .str t.name), ("param", encTy t.param), ("eff", .arr (t.eff.map .str)),
        ("guard", encExpr t.guard), ("update", encExpr t.update)]
def decTransition (j : J) : D TransitionDecl := do
  .ok { name := ← fieldStr j "name", param := ← decTy (← field j "param"),
        eff := ← decList (fun x => need x.getStr? "effect id must be a string") (← field j "eff"),
        guard := ← decExpr (← field j "guard"), update := ← decExpr (← field j "update") }

mutual
def encProp : PropExpr → J
  | .holds e => .obj [("holds", encExpr e)]
  | .all ty b => .obj [("all", .arr [encTy ty, encProp b])]
  | .obsEq a b => .obj [("obsEq", .arr [encExpr a, encExpr b])]
  | .imp a b => .obj [("imp", .arr [encProp a, encProp b])]
  | .and a b => .obj [("and", .arr [encProp a, encProp b])]
end

mutual
def decProp : J → D PropExpr
  | .obj [("holds", e)] => do .ok (.holds (← decExpr e))
  | .obj [("all", .arr [ty, b])] => do .ok (.all (← decTy ty) (← decProp b))
  | .obj [("obsEq", .arr [a, b])] => do .ok (.obsEq (← decExpr a) (← decExpr b))
  | .obj [("imp", .arr [a, b])] => do .ok (.imp (← decProp a) (← decProp b))
  | .obj [("and", .arr [a, b])] => do .ok (.and (← decProp a) (← decProp b))
  | _ => .error "malformed proposition"
end

def encRole : PropRole → J
  | .contract => .str "contract"
  | .invariant m => .obj [("invariant", .str m)]
  | .property => .str "property"
def decRole : J → D PropRole
  | .str "contract" => .ok .contract
  | .str "property" => .ok .property
  | .obj [("invariant", .str m)] => .ok (.invariant m)
  | _ => .error "malformed proposition role"

/-- A rewrite-certificate step `[ruleName, [i, j, ...]]`. -/
def encRwStep (s : String × List Nat) : J := .arr [.str s.1, .arr (s.2.map fun i => .num (Int.ofNat i))]
def decRwStep : J → D (String × List Nat)
  | .arr [.str n, path] => do
    .ok (n, ← decList (fun x => need x.getNat? "path entries must be natural numbers") path)
  | _ => .error "rewrite steps are [ruleName, [childIndex, ...]]"

def encEvidence : Evidence → J
  | .decide f => .obj [("decide", .num f)]
  | .bounded ins f => .obj [("bounded", .arr [.arr (ins.map fun row => .arr (row.map encLit)), .num f])]
  | .leanTerm t => .obj [("leanTerm", .str t)]
  | .assume r => .obj [("assume", .str r)]
  | .rewrite steps => .obj [("rewrite", encList encRwStep steps)]
def decEvidence : J → D Evidence
  | .obj [("decide", .num f)] => if 0 ≤ f then .ok (.decide f.toNat) else .error "negative fuel"
  | .obj [("bounded", .arr [rows, .num f])] => do
    if f < 0 then .error "negative fuel" else
    .ok (.bounded (← decList (decList decLit) rows) f.toNat)
  | .obj [("leanTerm", .str t)] => .ok (.leanTerm t)
  | .obj [("assume", .str r)] => .ok (.assume r)
  | .obj [("rewrite", steps)] => do .ok (.rewrite (← decList decRwStep steps))
  | _ => .error "malformed evidence"

def _root_.Noema.VStatus.name : VStatus → String
  | .proven => "proven" | .disproven => "disproven" | .runtimeEnforced => "runtime-enforced"
  | .boundedVerified => "bounded-verified" | .assumed => "assumed" | .unresolved => "unresolved"

def encBound : ResourceBound → J
  | .steps n => .obj [("steps", .num n)]
  | .allocations n => .obj [("allocations", .num n)]
  | .stackDepth n => .obj [("stackDepth", .num n)]
  | .effectCalls op n => .obj [("effectCalls", .arr [.str op, .num n])]
def decBound : J → D ResourceBound
  | .obj [("steps", .num n)] => .ok (.steps n.toNat)
  | .obj [("allocations", .num n)] => .ok (.allocations n.toNat)
  | .obj [("stackDepth", .num n)] => .ok (.stackDepth n.toNat)
  | .obj [("effectCalls", .arr [.str op, .num n])] => .ok (.effectCalls op n.toNat)
  | _ => .error "malformed resource bound"
def basisName : ResourceBasis → String
  | .proven => "proven" | .analytical => "analytical" | .simulated => "simulated"
  | .measured => "measured" | .assumed => "assumed"
def decBasis : String → D ResourceBasis
  | "proven" => .ok .proven | "analytical" => .ok .analytical | "simulated" => .ok .simulated
  | "measured" => .ok .measured | "assumed" => .ok .assumed | _ => .error "unknown resource basis"

def encObject : SemObject → J
  | .type d => .obj [("type", .obj [("arity", .num d.arity), ("ctors", encList encCtor d.ctors)])]
  | .effect d => .obj [("effect", .obj [("arg", encTy d.arg), ("res", encTy d.res)])]
  | .defn d => .obj [("defn", .obj [("params", .num d.params), ("ty", encTy d.ty), ("body", encExpr d.body)])]
  | .machine m => .obj [("machine", .obj [("state", encTy m.state), ("init", encExpr m.init),
      ("transitions", encList encTransition m.transitions), ("invariants", encList encExpr m.invariants)])]
  | .prop p => .obj [("prop", .obj [("role", encRole p.role), ("stmt", encProp p.stmt)])]
  | .evidence e => .obj [("evidence", .obj [("prop", .str e.prop), ("evidence", encEvidence e.evidence)])]
  | .resource r => .obj [("resource", .obj [("target", .str r.target), ("bound", encBound r.bound),
      ("basis", .str (basisName r.basis))])]
  | .note t s => .obj [("note", .obj [("target", .str t), ("text", .str s)])]

def decObject : J → D SemObject
  | .obj [("type", j)] => do .ok (.type { arity := ← fieldNat j "arity", ctors := ← decList decCtor (← field j "ctors") })
  | .obj [("effect", j)] => do .ok (.effect { arg := ← decTy (← field j "arg"), res := ← decTy (← field j "res") })
  | .obj [("defn", j)] => do
    .ok (.defn { params := (← (field j "params" >>= fun x => need x.getNat? "params")),
                 ty := ← decTy (← field j "ty"), body := ← decExpr (← field j "body") })
  | .obj [("machine", j)] => do
    .ok (.machine { state := ← decTy (← field j "state"), init := ← decExpr (← field j "init"),
                    transitions := ← decList decTransition (← field j "transitions"),
                    invariants := ← decList decExpr (← field j "invariants") })
  | .obj [("prop", j)] => do .ok (.prop { role := ← decRole (← field j "role"), stmt := ← decProp (← field j "stmt") })
  | .obj [("evidence", j)] => do
    .ok (.evidence { prop := ← fieldStr j "prop", evidence := ← decEvidence (← field j "evidence") })
  | .obj [("resource", j)] => do
    .ok (.resource { target := ← fieldStr j "target", bound := ← decBound (← field j "bound"),
                     basis := ← decBasis (← fieldStr j "basis") })
  | .obj [("note", j)] => do .ok (.note (← fieldStr j "target") (← fieldStr j "text"))
  | _ => .error "malformed semantic object"

/-! ## Runtime values -/

mutual
def encValue : Value → J
  | .lit l => encLit l
  | .clo _ _ => .obj [("closure", .null)]
  | .con t k args => .obj [("con", .obj [("type", .str t), ("ctor", .num k), ("args", .arr (encValueList args))])]
def encValueList : List Value → List J
  | [] => []
  | v :: vs => encValue v :: encValueList vs
end

/-- Decode a first-order value (literals and constructor trees; closures cannot
be supplied from outside). -/
def decValue : Nat → J → D Value
  | 0, _ => .error "value nesting too deep"
  | fuel + 1, .obj [("con", .obj [("type", .str t), ("ctor", .num k), ("args", .arr args)])] => do
    if k < 0 then .error "negative constructor index" else
    .ok (.con t k.toNat (← args.mapM (decValue fuel)))
  | _ + 1, j => do .ok (.lit (← decLit j))

end Noema.Api
