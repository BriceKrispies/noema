import TypeScriptPlugin.JsTree
import TypeScriptPlugin.JsNum
import TypeScriptPlugin.JsLib
import TypeScriptPlugin.Census
import Noema.Core.Check
/-!
# Translation of the checked program's functions to kernel definitions (WG-6576)

The first increment of the JavaScript layer 3 (`docs/proposals/js-layer3-synthesis.md`, decisions D1 to D27 applied
provisionally): the typed subset of `corpus/web`, translated from the ts-checked export into kernel `Expr`s over the
`js.Value` model (`TypeScriptPlugin.JsLib`). Every construct is one of three things:

* translated, by a rule of dialect `ts-checked` (the rule ids are in `TypeScriptPlugin.L2.dialect`);
* `js.refused.<name>`: refused by name, with its location, never an approximation. Every refusal name is listed in
  `plugins/typescript/FORMAT.md` with its reason: the owner-level ones (`eval`, the `Function` constructor, `with`,
  `Intl`, `Date.parse` of non-ISO text, `WeakRef`, shared memory) and the ones outside this increment (loops,
  completions, async, records, and so on), which the coverage report counts as the next work.

A function is translated as a whole or refused as a whole: the first refusal names it (`Outcome`).

Representation (`docs/proposals/js-layer3-b.md` section 5.1): a parameter is a `js.Value` (types are erased: the
checker's types are claims, and they never select a representation of a value that enters from outside). Arithmetic
applies `ToNumber` and then the binary64 primitive; a constant object literal read only by element access is a table
(`ts-checked.const-table`).

The environment of the translation maps a symbol to its de Bruijn index in the kernel environment. Each `fn` binds its
argument and then its closure (`Noema.Machine`, `Value.clo`): a placeholder symbol `0` stands for the closure slot.
-/
namespace TypeScriptPlugin.JsTranslate

open Noema TypeScriptPlugin.Export TypeScriptPlugin.JsTree TypeScriptPlugin.JsLib TypeScriptPlugin.Census

/-- The static representation of an expression's value. -/
inductive Sh where
  | num | val | bool | str
  deriving BEq, Repr, Inhabited

/-- A refusal (or a todo): its name and the node where it occurs. -/
structure Refusal where
  name : String
  node : Nat
  deriving Repr, Inhabited, BEq

abbrev TR := Except Refusal

def refuse {α : Type} (name : String) (node : Nat) : TR α := .error ⟨name, node⟩

/-- A node kind as the census names it (`CallExpression` is `call-expression`). -/
def kebab (s : String) : String :=
  String.join (((List.range s.length).zip s.toList).map fun (p : Nat × Char) =>
    if p.2.isUpper then (if p.1 == 0 then "" else "-") ++ String.singleton p.2.toLower
    else String.singleton p.2)

/-- The name of a construct outside the increment. -/
def todoOf (kind : String) : String := "js.refused." ++ kebab kind

/-- The environment: a symbol (`0` for the closure slot) and its static shape, innermost first. -/
abbrev Env := List (Nat × Sh)

def lookupVar (env : Env) (sym : Nat) : Option (Nat × Sh) :=
  if sym == 0 then none
  else
    match ((List.range env.length).zip env).find? (fun (p : Nat × (Nat × Sh)) => p.2.1 == sym) with
    | some (i, (_, sh)) => some (i, sh)
    | none => none

def nodeAt (t : Tree) (id : Nat) : TR NodeRec :=
  match t.node? id with
  | some n => .ok n
  | none => refuse "js.refused.missing-node" id

/-- The children that are not type-level syntax. -/
def valueKids (t : Tree) (id : Nat) : List NodeRec :=
  (t.children id).filter fun c => classOf c.kind != .erased

/-! ## Conversions between shapes -/

def toNum (e : Expr) (sh : Sh) (node : Nat) : TR Expr :=
  match sh with
  | .num => .ok e
  | .val => .ok (.app (.ref "js.lib.toNumber" []) e)
  | .bool => .ok (.ite e fOne fZero)
  | .str => refuse "js.refused.string-to-number" node

def toVal (e : Expr) (sh : Sh) : Expr :=
  match sh with
  | .num => numV e
  | .bool => boolV e
  | .str => strV e
  | .val => e

def truthy (e : Expr) (sh : Sh) (node : Nat) : TR Expr :=
  match sh with
  | .bool => .ok e
  | .num => .ok (.app (.ref "js.lib.truthyNum" []) e)
  | .val => .ok (.app (.ref "js.lib.truthyVal" []) e)
  | .str => refuse "js.refused.string-truthiness" node

/-! ## Numeric literals and constant tables -/

def numberLit (t : Tree) (n : NodeRec) : TR Expr :=
  match t.literal? n.id with
  | none => refuse "js.refused.literal-text" n.id
  | some u =>
    match JsNum.literalBits (unitsStr u) with
    | some bits => .ok (f64 bits)
    | none => refuse "js.refused.literal-range" n.id

/-- A property name that is a canonical array index: `0`, or digits with no leading zero. -/
def canonicalIndex (s : String) : Bool :=
  s == "0" || (!s.isEmpty && s.front != '0' && s.all Char.isDigit)

/-- The variable declaration of a symbol whose initializer is an object literal (a constant table). -/
def tableObj? (t : Tree) (sym : Nat) : Option NodeRec :=
  match t.nodes.toList.find? (fun d => d.kind == "VariableDeclaration" && t.nameSym? d.id == some sym) with
  | some d => (t.children d.id).find? (·.kind == "ObjectLiteralExpression")
  | none => none

/-- The entries of a constant table: each key (binary64 bits of a canonical index) and its numeric value. -/
def tableEntries (t : Tree) : List NodeRec → TR (List (UInt64 × Expr))
  | [] => .ok []
  | p :: ps =>
    if p.kind != "PropertyAssignment" then refuse "js.refused.object-member" p.id
    else
      match t.children p.id with
      | [k, v] =>
        if k.kind != "NumericLiteral" then refuse "js.refused.object-key" k.id
        else
          match t.literal? k.id with
          | none => refuse "js.refused.object-key" k.id
          | some ku =>
            let ks := unitsStr ku
            if !canonicalIndex ks then refuse "js.refused.object-key" k.id
            else
              match JsNum.literalBits ks with
              | none => refuse "js.refused.object-key" k.id
              | some kb =>
                if v.kind != "NumericLiteral" then refuse "js.refused.table-value" v.id
                else
                  match numberLit t v with
                  | .error e => .error e
                  | .ok ve =>
                    match tableEntries t ps with
                    | .error e => .error e
                    | .ok rest => .ok ((kb, ve) :: rest)
      | _ => refuse "js.refused.object-member" p.id

/-- `T[k]` on a table: a key that is a number matches by value (the canonical index is its own `ToString`); a key that
is a string is a named runtime todo; `undefined`, `null` and booleans name no key. -/
def tableLookup (entries : List (UInt64 × Expr)) (keyV : Expr) : Expr :=
  let chain := entries.foldr (fun (p : UInt64 × Expr) acc =>
    Expr.ite (fCmp .eq (.var 0) (f64 p.1)) (numV p.2) acc) undefV
  .letE keyV (.case (.var 0) [undefV, undefV, undefV, chain, .fail valueTy "js.refused.string-key-lookup"])

/-! ## Expressions -/

/-- The unit at offset `k` from the start of a node (operators that are not child nodes). -/
def unitAt (t : Tree) (n : NodeRec) (k : Nat) : Option UInt16 :=
  match t.srcs[n.file - 1]? with
  | some src => src[n.start + k]?
  | none => none

/-- Whether a call is `Math.<name>` on the global `Math`. -/
def isMathCall (t : Tree) (env : Env) (obj name : NodeRec) : Option String :=
  if obj.kind == "Identifier" && name.kind == "Identifier" && (lookupVar env obj.sym).isNone
      && t.symName obj.sym == "Math" then some (t.symName name.sym)
  else none

mutual
/-- An expression, translated under `env`. `fuel` bounds the depth (the tree is finite). -/
def expr (t : Tree) (env : Env) : Nat → Nat → TR (Expr × Sh)
  | 0, id => refuse "js.refused.depth" id
  | fuel + 1, id => do
    let n ← nodeAt t id
    let kids := t.children id
    match n.kind with
    | "NumericLiteral" => return (← numberLit t n, .num)
    | "StringLiteral" | "NoSubstitutionTemplateLiteral" =>
      match t.literal? id with
      | some u => return (.lit (.bytes (JsNum.unitsLE u)), .str)
      | none => refuse "js.refused.literal-text" id
    | "TrueKeyword" => return (boolLit true, .bool)
    | "FalseKeyword" => return (boolLit false, .bool)
    | "NullKeyword" => return (nullV, .val)
    | "Identifier" =>
      match lookupVar env n.sym with
      | some (i, sh) => return (.var i, sh)
      | none =>
        if t.symName n.sym == "undefined" then return (undefV, .val)
        else refuse "js.refused.free-identifier" id
    | "ParenthesizedExpression" | "AsExpression" | "NonNullExpression" | "SatisfiesExpression"
    | "TypeAssertionExpression" =>
      match kids with
      | e :: _ => expr t env fuel e.id
      | [] => refuse "js.refused.empty-wrapper" id
    | "PrefixUnaryExpression" =>
      match kids with
      | [a] =>
        let (ae, ash) ← expr t env fuel a.id
        if unitAt t n 0 == unitAt t n 1 && (unitAt t n 0 == some (UInt16.ofNat 45) || unitAt t n 0 == some (UInt16.ofNat 43)) then
          refuse "js.refused.increment" id
        else
          match unitAt t n 0 with
          | some c =>
            if c == UInt16.ofNat 45 then return (fNeg (← toNum ae ash id), .num)
            else if c == UInt16.ofNat 43 then return (← toNum ae ash id, .num)
            else if c == UInt16.ofNat 33 then return (boolNot (← truthy ae ash id), .bool)
            else refuse "js.refused.prefix-operator" id
          | none => refuse "js.refused.prefix-operator" id
      | _ => refuse "js.refused.prefix-operator" id
    | "BinaryExpression" =>
      match kids with
      | [l, op, r] =>
        if op.kind == "AmpersandAmpersandToken" then logical t env fuel true l r id
        else if op.kind == "BarBarToken" then logical t env fuel false l r id
        else
          let (le, lsh) ← expr t env fuel l.id
          let (re, rsh) ← expr t env fuel r.id
          binary op.kind le lsh re rsh id
      | _ => refuse "js.refused.binary-shape" id
    | "ConditionalExpression" =>
      match kids with
      | [c, _, a, _, b] =>
        let (ce, csh) ← expr t env fuel c.id
        let cond ← truthy ce csh c.id
        let (ae, ash) ← expr t env fuel a.id
        let (be, bsh) ← expr t env fuel b.id
        if ash == bsh then return (.ite cond ae be, ash)
        else return (.ite cond (toVal ae ash) (toVal be bsh), .val)
      | _ => refuse "js.refused.conditional-shape" id
    | "CallExpression" =>
      match kids with
      | callee :: args0 =>
        let args := args0.filter fun a => classOf a.kind != .erased
        match callee.kind with
        | "PropertyAccessExpression" =>
          match t.children callee.id with
          | [o, m] =>
            match isMathCall t env o m with
            | some name =>
              match args with
              | [a] =>
                let (ae, ash) ← expr t env fuel a.id
                let v ← toNum ae ash a.id
                match name with
                | "floor" => return (.app (.ref "js.lib.floor" []) v, .num)
                | "ceil" => return (.app (.ref "js.lib.ceil" []) v, .num)
                | "round" => return (.app (.ref "js.lib.round" []) v, .num)
                | "abs" => return (fAbs v, .num)
                | _ => refuse "js.refused.math-builtin" id
              | _ => refuse "js.refused.call-arity" id
            | none => refuse "js.refused.builtin-call" id
          | _ => refuse "js.refused.call-expression" id
        | "Identifier" => refuse "js.refused.call-direct" id
        | _ => refuse "js.refused.call-expression" id
      | [] => refuse "js.refused.call-expression" id
    | "ElementAccessExpression" =>
      match kids with
      | [o, k] =>
        if o.kind != "Identifier" then refuse "js.refused.member-dynamic" id
        else if (lookupVar env o.sym).isSome then refuse "js.refused.member-dynamic" id
        else
          match tableObj? t o.sym with
          | none => refuse "js.refused.member-dynamic" id
          | some obj =>
            let entries ← tableEntries t (t.children obj.id)
            let (ke, ksh) ← expr t env fuel k.id
            return (tableLookup entries (toVal ke ksh), .val)
      | _ => refuse "js.refused.member-dynamic" id
    | k => refuse (todoOf k) id

/-- `a && b` and `a || b`: when both sides are booleans, the boolean connective; otherwise the value of the side that
decides, bound once. -/
def logical (t : Tree) (env : Env) : Nat → Bool → NodeRec → NodeRec → Nat → TR (Expr × Sh)
  | 0, _, _, _, id => refuse "js.refused.depth" id
  | fuel + 1, isAnd, l, r, _ => do
    let (le, lsh) ← expr t env fuel l.id
    if lsh == .bool then
      let (re, rsh) ← expr t env fuel r.id
      if rsh == .bool then
        return (if isAnd then boolAnd le re else boolOr le re, .bool)
    let (re, rsh) ← expr t ((0, .val) :: env) fuel r.id
    let lv := toVal le lsh
    let rv := toVal re rsh
    let test := Expr.app (.ref "js.lib.truthyVal" []) (.var 0)
    if isAnd then return (.letE lv (.ite test rv (.var 0)), .val)
    else return (.letE lv (.ite test (.var 0) rv), .val)

/-- A binary operator on translated operands. -/
def binary (op : String) (le : Expr) (lsh : Sh) (re : Expr) (rsh : Sh) (id : Nat) : TR (Expr × Sh) :=
  let arith (o : FloatOp) : TR (Expr × Sh) := do
    let a ← toNum le lsh id
    let b ← toNum re rsh id
    return (fBin o a b, .num)
  let cmp (c : NumCmp) : TR (Expr × Sh) := do
    if lsh == .str && rsh == .str then refuse "js.refused.string-compare" id
    else
      let a ← toNum le lsh id
      let b ← toNum re rsh id
      return (fCmp c a b, .bool)
  match op with
  | "PlusToken" =>
    if lsh == .num && rsh == .num then .ok (fBin .add le re, .num)
    else if lsh == .str && rsh == .str then .ok (.prim .bytesConcat [le, re], .str)
    else refuse "js.refused.plus-mixed" id
  | "MinusToken" => arith .sub
  | "AsteriskToken" => arith .mul
  | "SlashToken" => arith .div
  | "PercentToken" => refuse "js.refused.remainder" id
  | "LessThanToken" => cmp .lt
  | "LessThanEqualsToken" => cmp .le
  | "GreaterThanToken" => cmp .gt
  | "GreaterThanEqualsToken" => cmp .ge
  | "EqualsEqualsEqualsToken" =>
    if lsh == .num && rsh == .num then .ok (fCmp .eq le re, .bool)
    else if lsh == .bool && rsh == .bool then .ok (.prim .boolEq [le, re], .bool)
    else refuse "js.refused.strict-equality-value" id
  | "ExclamationEqualsEqualsToken" =>
    if lsh == .num && rsh == .num then .ok (fCmp .ne le re, .bool)
    else if lsh == .bool && rsh == .bool then .ok (boolNot (.prim .boolEq [le, re]), .bool)
    else refuse "js.refused.strict-equality-value" id
  | "EqualsEqualsToken" | "ExclamationEqualsToken" => refuse "js.refused.loose-equality" id
  | "EqualsToken" => refuse "js.refused.assignment" id
  | _ => refuse "js.refused.binary-operator" id
end

/-! ## Statements -/

/-- The statements of a body: a block's children, or the statement itself. -/
def stmtList (t : Tree) (s : NodeRec) : List NodeRec :=
  if s.kind == "Block" then t.children s.id else [s]

/-- Whether a statement list always ends in a return (so nothing after it runs). -/
def endsRet (t : Tree) : Nat → List NodeRec → Bool
  | 0, _ => false
  | fuel + 1, ss =>
    match ss.getLast? with
    | none => false
    | some s =>
      if s.kind == "ReturnStatement" then true
      else if s.kind == "Block" then endsRet t fuel (t.children s.id)
      else if s.kind == "IfStatement" then
        match t.children s.id with
        | [_, th, el] => endsRet t fuel (stmtList t th) && endsRet t fuel (stmtList t el)
        | _ => false
      else false

mutual
/-- A statement list, as the value the function returns. A `return` ends the list; falling off the end is `undefined`. -/
def stmts (t : Tree) (env : Env) : Nat → List NodeRec → TR Expr
  | 0, _ => refuse "js.refused.depth" 0
  | _, [] => .ok undefV
  | fuel + 1, s :: rest =>
    match s.kind with
    | "ReturnStatement" =>
      match t.children s.id with
      | [] => .ok undefV
      | e :: _ => do
        let (ee, esh) ← expr t env fuel e.id
        return toVal ee esh
    | "VariableStatement" =>
      match valueKids t s.id with
      | [dl] => declChain t env fuel (valueKids t dl.id) rest
      | _ => refuse "js.refused.declaration-shape" s.id
    | "IfStatement" =>
      match t.children s.id with
      | c :: th :: el => do
        let (ce, csh) ← expr t env fuel c.id
        let cond ← truthy ce csh c.id
        match el with
        | [] =>
          if endsRet t fuel (stmtList t th) then
            let thenE ← stmts t env fuel (stmtList t th)
            let afterE ← stmts t env fuel rest
            return .ite cond thenE afterE
          else refuse "js.refused.if-fallthrough" s.id
        | [e] =>
          if endsRet t fuel (stmtList t th) && endsRet t fuel (stmtList t e) then
            let thenE ← stmts t env fuel (stmtList t th)
            let elseE ← stmts t env fuel (stmtList t e)
            return .ite cond thenE elseE
          else refuse "js.refused.if-fallthrough" s.id
        | _ => refuse "js.refused.if-shape" s.id
      | _ => refuse "js.refused.if-shape" s.id
    | "Block" => stmts t env fuel (t.children s.id ++ rest)
    | "EmptyStatement" => stmts t env fuel rest
    | k => refuse (todoOf k) s.id

/-- The declarations of one statement, in order, then the statements after it. A constant table binds nothing: it is
read by element access. -/
def declChain (t : Tree) (env : Env) : Nat → List NodeRec → List NodeRec → TR Expr
  | 0, _, _ => refuse "js.refused.depth" 0
  | fuel + 1, [], rest => stmts t env fuel rest
  | fuel + 1, d :: ds, rest =>
    match valueKids t d.id with
    | [nm, ini] =>
      if nm.kind != "Identifier" then refuse "js.refused.destructuring" d.id
      else if ini.kind == "ObjectLiteralExpression" then declChain t env fuel ds rest
      else do
        let (ee, esh) ← expr t env fuel ini.id
        let body ← declChain t ((nm.sym, esh) :: env) fuel ds rest
        return .letE ee body
    | [_] => refuse "js.refused.uninitialized" d.id
    | _ => refuse "js.refused.declaration-shape" d.id
end

/-! ## Functions -/

/-- The symbol of a plain parameter (a name and no default, no rest marker, no pattern). -/
def paramSym (t : Tree) (p : NodeRec) : TR Nat :=
  match valueKids t p.id with
  | [nm] => if nm.kind == "Identifier" && nm.sym != 0 then .ok nm.sym else refuse "js.refused.parameter-shape" p.id
  | _ => refuse "js.refused.parameter-shape" p.id

/-- The definition of a function declaration: a curried `fn` over `js.Value` arguments, returning a `js.Value`. -/
def translateFn (t : Tree) (f : NodeRec) : TR DefDecl := do
  let kids := t.children f.id
  if kids.any (·.kind == "AsteriskToken") then refuse "js.refused.generator" f.id
  if kids.any (·.kind == "AsyncKeyword") then refuse "js.refused.async" f.id
  let params := kids.filter (·.kind == "Parameter")
  -- A function with no parameters takes one ignored `js.Value` (the agreement passes `undef`); symbol 0 is bound
  -- but no identifier resolves to it (`lookupVar`).
  let psyms ← if params.isEmpty then .ok [0] else params.mapM (paramSym t)
  let some b := kids.find? (·.kind == "Block") | refuse "js.refused.overload" f.id
  let env : Env := psyms.foldl (fun (acc : Env) (s : Nat) => (s, Sh.val) :: (0, Sh.val) :: acc) []
  let body ← stmts t env (t.nodes.size + 1) (t.children b.id)
  -- from the innermost argument out: each `fn` has as its codomain the type of the expression it wraps
  let (e, ty) := psyms.foldr (fun (_ : Nat) (acc : Expr × Ty) =>
    (Expr.fn valueTy [] acc.2 acc.1, Ty.arrow valueTy [] acc.2)) (body, valueTy)
  return { params := 0, ty := ty, body := e }

/-- The key of a top-level named function (`<file>:<name>`, the ts-checked construct key). -/
def fnKey? (t : Tree) (f : NodeRec) : Option String :=
  match t.node? f.parent, t.nameSym? f.id with
  | some p, some s => if p.kind == "SourceFile" then some (t.fileName f.file ++ ":" ++ t.symName s) else none
  | _, _ => none

/-- The definition id of a construct key. -/
def defId (key : String) : DefId := "js.def:" ++ key

/-- A program over the library and the given definitions. -/
def program (defs : List (DefId × DefDecl)) : Program :=
  let m : Std.HashMap DefId DefDecl := (JsLib.defs ++ defs).foldl (fun (acc : Std.HashMap DefId DefDecl) (p : DefId × DefDecl) => acc.insert p.1 p.2) {}
  { type? := fun ty => if ty == valueId then some valueDecl else none
    eff? := fun _ => none
    def? := fun d => m.get? d }

/-- Whether a definition's body has exactly its declared type under the program (the kernel's own checker). -/
def typeChecks (P : Program) (d : DefDecl) : Bool :=
  match Noema.Check.infer P [] [] d.body with
  | .ok τ => Ty.beq τ d.ty
  | .error _ => false

end TypeScriptPlugin.JsTranslate
