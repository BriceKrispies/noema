import Std.Data.HashSet
import Noema.Layer2.Replay
import TypeScriptPlugin.JsTree
import TypeScriptPlugin.JsModules
import TypeScriptPlugin.JsNum
import TypeScriptPlugin.JsLib
import TypeScriptPlugin.JsLibStd
import TypeScriptPlugin.JsCompare
import TypeScriptPlugin.JsStrings
import TypeScriptPlugin.JsArrays
import TypeScriptPlugin.JsHeap
import TypeScriptPlugin.JsForIn
import TypeScriptPlugin.JsJson
import TypeScriptPlugin.JsDate
import TypeScriptPlugin.JsDelete
import TypeScriptPlugin.JsCollections
import TypeScriptPlugin.JsSymbols
import TypeScriptPlugin.JsDescriptors
import TypeScriptPlugin.JsIter
import TypeScriptPlugin.JsClasses
import TypeScriptPlugin.JsRegex
import TypeScriptPlugin.JsUri
import TypeScriptPlugin.JsExotic
import TypeScriptPlugin.Census
import TypeScriptPlugin.JsHost
import TypeScriptPlugin.JsPromise
import Noema.Core.Check
/-!
# Translation of the checked program's functions to kernel definitions (WG-6576)

The typed subset of `corpus/web`, translated from the ts-checked export into kernel `Expr`s over the `js.Value` model
(`TypeScriptPlugin.JsLib`, `TypeScriptPlugin.JsLibStd`), under the provisional decisions D1 to D27 of
`docs/proposals/js-layer3-synthesis.md`. Every construct is one of three things:

* translated, by a rule of dialect `ts-checked`;
* `js.refused.<name>`: refused by name with its location, never approximated (the owner-level refusals: `eval`, the
  `Function` constructor, `with`, `Intl`, `Date.parse` of non-ISO text, `WeakRef`, shared memory; and the constructs
  outside this increment, which the census counts as the next coverage work);
* a runtime refusal: a kernel `fail` with a `js.refused.<name>` message, for the part of a builtin's domain the model
  does not cover (`Number` to string of a fraction, `ToNumber` of a string, identity of objects).

A function is translated as a whole or refused as a whole (`Outcome`).

Representation (`js-layer3-b.md` section 5.1): a parameter is a `js.Value` (types are erased); a local keeps the
static shape of its initializer (`Sh`: number, string, boolean, or any value). Objects and arrays are values
(`js.Value.arr`, `rec`, `set`) and a function that only reads and builds them threads no heap. A function that writes
through a property in a way the value model does not carry (`a[k] = v`, `o.n += 1`, `a.b.c = v`, see `needsHeapSyntax`), or that
calls one, threads the heap (decision D1 option (b), `TypeScriptPlugin.JsHeap`): the heap is its last parameter, it answers a
`js.Res` (the value and the heap that follows), its object and array literals allocate, a property read goes through
`js.heap.getV`, a write through `js.heap.putV`, and the heap is a variable (`heapSym`) carried through every join point like an
assigned local. A value that is not a reference cannot be written through (`js.refused.alias-mutation`, at run time). Control flow is translated with
join points: a variable that is assigned becomes a parameter of the join (or of the loop's recursive function) that
follows, so assignments are rebindings; `break`, `continue`, `return` and `throw` are jumps or results.

Identity and classes (`TypeScriptPlugin.JsClasses`, WG-6620): a function that compares objects with `===`, `!==` or
`Object.is` (operands the checker types as possibly objects) threads the heap, so two references are equal exactly when they
are the same heap object. A class of the program is a table entry: its prototype and the function objects of its methods and
accessors are fixed objects of the starting heap, `new C(args)` is the class's constructor definition, a method call is the
property's function object applied through `js.heap.invoke`, and effects in expression position (`new`, method and accessor
calls, `&&`, `||`, `??`, `?:` with an effect on a side) are sequenced with the heap by `effExpr`. Closures and function
values are closures (WG-6620): an arrow function or function expression that is not translated inline is a function object
on the heap holding the number of its lifted definition (`closure:<node>`, see `translateClosure`) and the values it
captured; a captured variable that is assigned lives in a heap cell (`Sh.cell`) that the closure shares; a call of a
function value, and an array method given one, goes through `js.heap.invoke`. A function that makes a closure or calls a
function value threads the heap (`needsHeapClosure`). The boundary with functions that do not thread the heap converts:
object arguments are read as values (`js.heap.demote`), objects such a function answers get identities
(`js.heap.promoteDeep`).

Completions (D9): a `throw` is the value `js.Value.throw` returned in place of the function's result; the call sites of
a function that may throw, and every `await`, check for it and propagate it or jump to the `catch` handler. A may-throw
call or read anywhere in an expression is sequenced by `effExpr` (WG-6633, `needsEff`, `elemEff`), so the
check happens where the call is, in evaluation order. Async functions and lifted closures run synchronously until
completion or suspension. Each heap activation owns a result promise. Its `await` continuations resume on the same
job queue as promise reactions (`TypeScriptPlugin.JsPromise`), with the heap current at resumption. The host
(`fetch` and the methods of host objects) is the effect `js.host`, answered from a recorded trace.
-/
namespace TypeScriptPlugin.JsTranslate

open Noema TypeScriptPlugin.Export TypeScriptPlugin.JsTree TypeScriptPlugin.JsLib TypeScriptPlugin.Census

/-- The static representation of an expression's value. -/
inductive Sh where
  | num | val | bool | str
  /-- The heap of a function that uses one (`heapSym`): never the shape of a JavaScript value. -/
  | heap
  /-- A variable captured by a closure and assigned: its value lives in a heap cell (an object with one slot), and the
  variable holds the reference (the closure shares the cell). -/
  | cell
  deriving BEq, Repr, Inhabited

def Sh.ty : Sh → Ty
  | .num => .f64
  | .val => valueTy
  | .bool => .bool
  | .str => .bytes
  | .heap => JsHeap.heapTy
  | .cell => valueTy

/-- A refusal (or a todo): its name and the node where it occurs. -/
structure Refusal where
  name : String
  node : Nat
  /-- The specific declaration whose unavailable translation stopped this operation. -/
  via : Option Nat := none
  /-- For unavailable live state, preserve the declaration and all potential
  interfering evaluation pieces. The order below is inventory order, not a
  claim about which side effect would run first for a particular entry. -/
  stateBlockers : Option (Nat × Array Nat) := none
  deriving Repr, Inhabited, BEq

/-- What a function's translation used: a `throw` (or a call of a function that may throw, or an `await`), the host. -/
structure Flags where
  throws : Bool := false
  host : Bool := false
  /-- The function allocates, mutates or observes the identity of objects: it takes the heap as its last parameter and
  answers a `js.Res` (the value and the heap that follows). -/
  heap : Bool := false
  deriving Inhabited, BEq, Repr

/-- The callees a translation looked up (WG-6735/WG-6741): the declaration nodes whose entry in `Ctx.callees` it read,
present or not, in the order read. Kept below the refusal, so a translation that is refused still says what it read:
the fixpoint re-translates a construct only when one of these entries changed. -/
inductive Dependency where
  | callee (id : Nat)
  | escapes
  | property (key : String)
  | anyProperty
  | anyHostNode
  | symbol (id : Nat)
  | moduleCells
  deriving BEq, Hashable

abbrev Reads := Array Dependency

abbrev TM := StateT Flags (ExceptT Refusal (StateM Reads))

/-- Run a translation from the given flags: its outcome, and the callees it looked up. -/
def TM.runR {α : Type} (m : TM α) (s : Flags := {}) : Except Refusal (α × Flags) × Reads :=
  ((m.run s).run).run #[]

/-- The outcome of a translation alone. -/
def TM.runE {α : Type} (m : TM α) (s : Flags := {}) : Except Refusal (α × Flags) := (TM.runR m s).1

def refuse {α : Type} (name : String) (node : Nat) : TM α := throw { name, node }

def refuseFrom {α : Type} (name : String) (node prerequisite : Nat) : TM α :=
  throw { name, node, via := some prerequisite }

def markThrows : TM Unit := modify fun f => { f with throws := true }
def markHost : TM Unit := modify fun f => { f with host := true }

def markHeap : TM Unit := modify fun f => { f with heap := true }

/-- The symbol under which the heap of a function that uses one is bound in the environment (no identifier has it). -/
def heapSym : Nat := 9000000

/-- The host effect: its argument is `[name, arguments...]` as an array value, its answer a value. -/
def hostEff : EffId := JsHost.hostEff

/-- A node kind as the census names it (`CallExpression` is `call-expression`). -/
def kebab (s : String) : String :=
  String.join (((List.range s.length).zip s.toList).map fun (p : Nat × Char) =>
    if p.2.isUpper then (if p.1 == 0 then "" else "-") ++ String.singleton p.2.toLower
    else String.singleton p.2)

/-- The name of a construct outside the increment. -/
def todoOf (kind : String) : String := "js.refused." ++ kebab kind

/-- The environment: a symbol (`0` for an anonymous slot) and its static shape, innermost first. -/
abbrev Env := List (Nat × Sh)

def lookupVar (env : Env) (sym : Nat) : Option (Nat × Sh) :=
  if sym == 0 then none
  else
    match Noema.Layer2.bindingFrom (fun p : Nat × Sh => p.1 == sym) 0 env with
    | some ((_, sh), i) => some (i, sh)
    | none => none

/-! ## Contexts -/

/-- A function the translation can call: its definition, its number of kernel parameters, and what it does. -/
structure Callee where
  defId : DefId
  arity : Nat
  isAsync : Bool
  throws : Bool
  host : Bool
  /-- The callee takes the heap as its last argument and answers a `js.Res`. -/
  heap : Bool := false
  /-- The callee's last parameter is a rest parameter: its kernel parameter is the array of the remaining arguments. -/
  restParam : Bool := false
  deriving Inhabited, BEq

/-- A module binding with a constant initializer: its definition and its shape. -/
structure ConstInfo where
  defId : DefId
  sh : Sh
  deriving Inhabited

/-- A join point: a closure in the environment (by its synthetic symbol) taking the carried variables, then the extra
parameters. -/
structure Join where
  sym : Nat
  carried : List (Nat × Sh)
  extras : List (Nat × Sh)
  deriving Inhabited

/-- The enclosing loop: where `break` goes, and what `continue` does (the increment, then the loop again). -/
structure LoopCtx where
  brk : Join
  cont : Env → TM Expr
  /-- The label of the statement (`L: for ...`), or empty: what `break L` and `continue L` name. -/
  name : String := ""
  /-- A labelled statement that is not a loop: only a `break` with its label targets it. -/
  isBlock : Bool := false
  /-- A `switch`: an unlabelled `break` leaves it, an unlabelled `continue` passes through it. -/
  isSwitch : Bool := false
  /-- A protocol loop (`for...of` over an iterable): a jump out of it must close its iterator, which a labelled jump past it cannot. -/
  closes : Bool := false
  /-- A `break` of this loop from inside a `try` with a `finally` block: the block runs first (WG-6639). -/
  brkK : Option (Env → TM Expr) := none

instance : Inhabited LoopCtx := ⟨⟨default, fun _ => pure undefV, "", false, false, false, none⟩⟩

/-- Closure allocation and projection must agree on which slots carry
locations. A binding captured before initialization needs a temporal-
dead-zone check at use, even when nobody ever reassigns it. -/
structure CapturePlan where
  locations : Std.HashSet Nat := {}
  lexical : Std.HashSet Nat := {}

def CapturePlan.contains (plan : CapturePlan) (sym : Nat) : Bool :=
  plan.locations.contains sym

structure Ctx where
  t : Tree
  eff : List EffId := []
  callees : Std.HashMap Nat Callee := {}
  /-- Lifted local declarations can be instantiated only with their own closure
  environment. Their bodies are checked independently of the direct-call table. -/
  closureBody : Nat → Bool := fun _ => false
  consts : Std.HashMap Nat ConstInfo := {}
  decls : Std.HashMap (Nat × Nat) Nat := {}
  /-- The symbols assigned anywhere in the function (closures must not capture them). -/
  muts : List Nat := []
  isAsync : Bool := false
  loops : List LoopCtx := []
  /-- The label of the loop statement about to be translated (set by a labelled statement, cleared by its loop). -/
  nextLabel : String := ""
  catchT : Option Join := none
  /-- Inside a callback closure: no effect, no completion. -/
  pure : Bool := false
  /-- The function threads the heap: `heapSym` is bound in the environment, every result is a `js.Res`. -/
  heap : Bool := false
  /-- The classes of the program (empty when it has none). -/
  cls : JsClasses.Table := {}
  /-- Shared by every producer and consumer of a closure environment. -/
  boxed : CapturePlan := {}
  /-- Inside an inline callback of a function that threads the heap: property reads go through the heap variable of the
  environment (the heap when the callback was made; a pure callback does not change it). -/
  readHeap : Bool := false
  /-- Translating a piece of module evaluation (a cell initialiser or a top-level statement): its place in the evaluation
  order, as (rank of its module, offset). A binding declared before it is initialised when it runs. -/
  pieceKey : Option (Nat × Nat) := none
  /-- Translating the body of a generator (WG-6638): `return` answers `genRet`, `yield` suspends. -/
  gen : Bool := false
  /-- The iterators (symbols) of the enclosing protocol loops (`for-of` over an iterable), innermost first: a `return` closes them. -/
  closers : List Nat := []
  /-- Inside a `try` with a `finally` block (WG-6639): a `return` runs the block first. The number of iterator closers of the
  enclosing context, then the exit that takes the environment, the symbol that holds the returned value and the node. -/
  retHook : Option (Nat × (Env → Nat → Nat → TM Expr)) := none
  /-- The host boundary of the program (WG-6643, `TypeScriptPlugin.JsHost`): empty where nothing is host. -/
  hostB : JsHost.Boundary := {}
  /-- where the functions that make host requests can be called from (WG-6643) -/
  reach : JsHost.Reach := {}

/-- A loop's context: `break` goes to `brk` and `continue` to `cont`, named by the label of the statement (`nextLabel`,
which the loop then clears for its own body). -/
def pushLoop (c : Ctx) (brk : Join) (cont : Env → TM Expr) : Ctx :=
  { c with loops := { brk := brk, cont := cont, name := c.nextLabel } :: c.loops, nextLabel := "" }

def nodeAt (t : Tree) (id : Nat) : TM NodeRec :=
  match t.node? id with
  | some n => pure n
  | none => refuse "js.refused.missing-node" id

/-- Kinds that wrap an expression and are erased from the program (`x as T`, `x!`, `x satisfies T`). -/
def wrapperKinds : List String := ["AsExpression", "NonNullExpression", "SatisfiesExpression", "TypeAssertionExpression"]

/-- Whether a child is type-level syntax (an annotation, a type argument, a type-only token), not an expression or a
statement: erased by its kind and its parent (`Census.synIn`). The wrappers are erased by their own translation. -/
def isTypeNode (t : Tree) (c : NodeRec) : Bool :=
  let parent := ((t.node? c.parent).map (·.kind)).getD ""
  erasedIn parent c.kind && !wrapperKinds.contains c.kind

/-- Prefix type assertions put the expression last. All other transparent
wrappers put it first. Keep both reference and value evaluation aligned. -/
def operandKids (t : Tree) (n : NodeRec) : List NodeRec :=
  let ks := t.children n.id
  if n.kind == "TypeAssertionExpression" then ks.reverse else ks

/-- The children that are not type-level syntax. -/
def valueKids (t : Tree) (id : Nat) : List NodeRec :=
  -- Parameter decorators execute at class definition, never as a binding
  -- name, default argument or element of the call-time prologue.
  (t.children id).filter fun c => !isTypeNode t c &&
    (c.kind != "Decorator" || !(t.node? id).any (·.kind == "Parameter"))

/-! ## Conversions between shapes -/

def libApp1 (f : String) (a : Expr) : Expr := .app (.ref f []) a
def libApp2 (f : String) (a b : Expr) : Expr := .app (.app (.ref f []) a) b
def libApp3 (f : String) (a b c : Expr) : Expr := .app (.app (.app (.ref f []) a) b) c
/-- A library function applied to any number of arguments. -/
def libAppN (f : String) (args : List Expr) : Expr := args.foldl (fun acc a => .app acc a) (.ref f [])
def libApp4 (f : String) (a b c d : Expr) : Expr := .app (libApp3 f a b c) d

def toNum (e : Expr) (sh : Sh) (_node : Nat) : TM Expr :=
  match sh with
  | .num => pure e
  | .val => pure (libApp1 "js.lib.toNumber" e)
  | .bool => pure (.ite e fOne fZero)
  | .str => pure (libApp1 "js.lib.strToNum" e)
  | .heap | .cell => refuse "js.refused.internal-heap-shape" _node

def toVal (e : Expr) (sh : Sh) : Expr :=
  match sh with
  | .num => numV e
  | .bool => boolV e
  | .str => strV e
  | .val => e
  | .heap | .cell => e

def truthy (e : Expr) (sh : Sh) : TM Expr :=
  match sh with
  | .bool => pure e
  | .num => pure (libApp1 "js.lib.truthyNum" e)
  | .val => pure (libApp1 "js.lib.truthyVal" e)
  | .str => pure (.prim .intLt [intLit 0, .prim .intDiv [.prim .bytesLen [e], intLit 2]])
  | .heap | .cell => refuse "js.refused.internal-heap-shape" 0

/-- `ToString` of a value of a known shape, as a string. -/
def toStrOf (e : Expr) (sh : Sh) : Expr :=
  match sh with
  | .str => e
  | .num => libApp1 "js.lib.numToStr" e
  | .bool => .ite e (JsLibStd.strLit "true" 0) (JsLibStd.strLit "false" 0)
  | .val => libApp1 "js.lib.toStr" e
  | .heap | .cell => e

/-- A value held as shape `from` presented as shape `to` (a variable keeps its declared shape). -/
def coerce (e : Expr) (from_ to : Sh) (node : Nat) : TM Expr :=
  if from_ == to then pure e
  else
    match to with
    | .val => pure (toVal e from_)
    | .num => if from_ == .val then pure (libApp1 "js.lib.unNum" e) else refuse "js.refused.shape-change" node
    | .bool => if from_ == .val then pure (libApp1 "js.lib.unBool" e) else refuse "js.refused.shape-change" node
    | .str => if from_ == .val then pure (libApp1 "js.lib.unStr" e) else refuse "js.refused.shape-change" node
    | .heap | .cell => refuse "js.refused.shape-change" node

/-! ## Numeric literals and constant tables -/

def numberLit (t : Tree) (n : NodeRec) : TM Expr :=
  match t.literal? n.id with
  | none => refuse "js.refused.literal-text" n.id
  | some u =>
    match JsNum.literalBits (unitsStr u) with
    | some bits => pure (f64 bits)
    | none => refuse "js.refused.literal-range" n.id

/-- A property name that is a canonical numeric key: `0`, digits with no leading zero, with an optional minus. -/
def canonicalIndex (s : String) : Bool :=
  s == "0" || (!s.isEmpty && s.front != '0' && s.all Char.isDigit)

/-- The unit at offset `k` from the start of a node (operators that are not child nodes). -/
def unitAt (t : Tree) (n : NodeRec) (k : Nat) : Option UInt16 :=
  match t.srcs[n.file - 1]? with
  | some src => src[n.start + k]?
  | none => none

/-- A key of a constant table: the number (as binary64 bits) of a canonical numeric key, or a name. -/
inductive TKey where
  | num (bits : UInt64) (text : String)
  | name (text : String)

/-- The key of an object-literal or enum member: a numeric literal, `[-n]` or `[n]`, a string literal or an identifier. -/
def memberKey (t : Tree) (k : NodeRec) : TM TKey := do
  let num (nd : NodeRec) (neg : Bool) : TM TKey :=
    match t.literal? nd.id with
    | none => refuse "js.refused.object-key" nd.id
    | some u =>
      let txt := unitsStr u
      if !canonicalIndex txt then refuse "js.refused.object-key" nd.id
      else
        match JsNum.literalBits txt with
        | none => refuse "js.refused.object-key" nd.id
        | some bits =>
          if neg && txt != "0" then pure (.num (bits ||| 0x8000000000000000) ("-" ++ txt))
          else pure (.num bits txt)
  match k.kind with
  | "NumericLiteral" => num k false
  | "ComputedPropertyName" =>
    match t.children k.id with
    | [nd] =>
      if nd.kind == "NumericLiteral" then num nd false
      else if nd.kind == "PrefixUnaryExpression" && unitAt t nd 0 == some (UInt16.ofNat 45) then
        match t.children nd.id with
        | [x] => if x.kind == "NumericLiteral" then num x true else refuse "js.refused.object-key" k.id
        | _ => refuse "js.refused.object-key" k.id
      else refuse "js.refused.computed-property-name" k.id
    | _ => refuse "js.refused.computed-property-name" k.id
  | "StringLiteral" =>
    match t.literal? k.id with
    | some u => pure (.name (unitsStr u))
    | none => refuse "js.refused.object-key" k.id
  | "Identifier" => pure (.name (t.symName k.sym))
  | _ => refuse "js.refused.object-key" k.id

/-- The value of a constant-table entry: a number or a string literal, or a negated number. -/
def tableValue (t : Tree) (v : NodeRec) : TM Expr :=
  match v.kind with
  | "NumericLiteral" => do pure (numV (← numberLit t v))
  | "StringLiteral" | "NoSubstitutionTemplateLiteral" =>
    match t.literal? v.id with
    | some u => pure (strV (.lit (.bytes (JsNum.unitsLE u))))
    | none => refuse "js.refused.literal-text" v.id
  | "TrueKeyword" => pure (boolV (boolLit true))
  | "FalseKeyword" => pure (boolV (boolLit false))
  | _ => refuse "js.refused.table-value" v.id

/-- The entries of a constant table from the members of an object literal. -/
def tableEntries (t : Tree) : List NodeRec → TM (List (TKey × Expr))
  | [] => pure []
  | p :: ps => do
    if p.kind != "PropertyAssignment" then refuse "js.refused.object-member" p.id
    else
      match t.children p.id with
      | [k, v] =>
        let key ← memberKey t k
        if let .name "__proto__" := key then refuse "js.refused.prototype-identity" k.id
        let val ← tableValue t v
        pure ((key, val) :: (← tableEntries t ps))
      | _ => refuse "js.refused.object-member" p.id

/-- The value of an enum member: an integer (a numeric member, whose binary64 value is `bitsOfInt`) or a string. -/
inductive EnumVal where
  | num (i : Int)
  | str (s : JsStr)

/-- ECMA-262 7.1.6 `ToInt32` of an integer: its value modulo 2^32 in the signed range. -/
def toInt32 (i : Int) : Int :=
  let m := i % 4294967296
  if m ≥ 2147483648 then m - 4294967296 else m

/-- `ToUint32` of an integer, as the 32-bit pattern the bitwise operators act on. -/
def toU32 (i : Int) : UInt32 := UInt32.ofNat (i % 4294967296).toNat

/-- The signed integer a 32-bit pattern denotes. -/
def ofS32 (u : UInt32) : Int := toInt32 u.toNat

/-- A binary operator on two integer constants (ECMA-262 13.5 and 13.15 on integer operands), by its token kind. Division
is not an integer operation here and is refused by the caller. -/
def intBinOp (op : String) (a b : Int) : Option Int :=
  match op with
  | "BarToken" => some (ofS32 (toU32 a ||| toU32 b))
  | "AmpersandToken" => some (ofS32 (toU32 a &&& toU32 b))
  | "CaretToken" => some (ofS32 (toU32 a ^^^ toU32 b))
  | "LessThanLessThanToken" => some (ofS32 (toU32 a <<< (toU32 b &&& 31)))
  | "GreaterThanGreaterThanToken" => some (Int.fdiv (toInt32 a) (2 ^ (toU32 b &&& 31).toNat))
  | "GreaterThanGreaterThanGreaterThanToken" => some (toU32 a >>> (toU32 b &&& 31)).toNat
  | "PlusToken" => some (a + b)
  | "MinusToken" => some (a - b)
  | "AsteriskToken" => some (a * b)
  | _ => none

/-- A constant expression of an enum initializer (TypeScript 2.4 and later, ECMA-262 for the operators): integer and
string literals, parentheses, unary `+`, `-` and `~`, binary operators on integers, `+` on strings, and a reference to a
member declared before it. Anything else is refused by name; the integers stay exact below 2^53. -/
def enumExpr (t : Tree) (prior : List (String × EnumVal)) : Nat → NodeRec → TM EnumVal
  | 0, n => refuse "js.refused.depth" n.id
  | fuel + 1, n =>
    match n.kind with
    | "NumericLiteral" =>
      match t.literal? n.id with
      | some u =>
        match (unitsStr u).toNat? with
        | some v => pure (.num (v : Int))
        | none => refuse "js.refused.enum-initializer" n.id
      | none => refuse "js.refused.enum-initializer" n.id
    | "StringLiteral" | "NoSubstitutionTemplateLiteral" =>
      match t.literal? n.id with
      | some u => pure (.str u)
      | none => refuse "js.refused.enum-initializer" n.id
    | "ParenthesizedExpression" =>
      match t.children n.id with
      | [x] => enumExpr t prior fuel x
      | _ => refuse "js.refused.enum-initializer" n.id
    | "Identifier" =>
      match prior.find? (·.1 == t.symName n.sym) with
      | some (_, v) => pure v
      | none => refuse "js.refused.enum-initializer" n.id
    | "PrefixUnaryExpression" =>
      match t.children n.id, unitAt t n 0 with
      | [x], some c => do
        let v ← enumExpr t prior fuel x
        match v, c.toNat with
        | .num i, 43 => pure (.num i)
        | .num i, 45 => pure (.num (-i))
        | .num i, 126 => pure (.num (ofS32 (~~~ (toU32 i))))
        | _, _ => refuse "js.refused.enum-initializer" n.id
      | _, _ => refuse "js.refused.enum-initializer" n.id
    | "BinaryExpression" =>
      match t.children n.id with
      | [l, op, r] => do
        let a ← enumExpr t prior fuel l
        let b ← enumExpr t prior fuel r
        match a, b with
        | .num x, .num y =>
          match intBinOp op.kind x y with
          | some z =>
            if z.natAbs ≤ 9007199254740992 then pure (.num z) else refuse "js.refused.enum-initializer" n.id
          | none => refuse "js.refused.enum-initializer" n.id
        | .str x, .str y =>
          if op.kind == "PlusToken" then pure (.str (x ++ y)) else refuse "js.refused.enum-initializer" n.id
        | _, _ => refuse "js.refused.enum-initializer" n.id
      | _ => refuse "js.refused.enum-initializer" n.id
    | _ => refuse "js.refused.enum-initializer" n.id

/-- The members of an enum, in order, each with its value: an initializer is a constant expression (`enumExpr`); a member
without one is `0` for the first and the number after the previous member otherwise. -/
def enumEntries (t : Tree) (fuel : Nat) : List NodeRec → List (String × EnumVal) → TM (List (String × EnumVal))
  | [], acc => pure acc
  | m :: ms, acc => do
    match valueKids t m.id with
    | [nm] => do
      let v ← match acc.getLast? with
        | none => pure (EnumVal.num 0)
        | some (_, .num i) => pure (EnumVal.num (i + 1))
        | some (_, .str _) => refuse "js.refused.enum-initializer" m.id
      enumEntries t fuel ms (acc ++ [(t.symName nm.sym, v)])
    | [nm, ini] => do
      let v ← enumExpr t acc fuel ini
      enumEntries t fuel ms (acc ++ [(t.symName nm.sym, v)])
    | _ => refuse "js.refused.enum-member" m.id

def bitsOfInt (i : Int) : Option UInt64 :=
  if i == 0 then some 0
  else (JsNum.decimalBits i.natAbs 0).map fun b => if i < 0 then b ||| 0x8000000000000000 else b

/-- `T[k]` on a table: a number key matches by value; a string key matches by text (a canonical numeric key also
matches its own text). A key of another kind names no entry. -/
def tableLookup (entries : List (TKey × Expr)) (keyV : Expr) : Expr :=
  let numChain := entries.foldr (fun (p : TKey × Expr) acc =>
    match p.1 with
    | .num bits _ => Expr.ite (fCmp .eq (.var 0) (f64 bits)) p.2 acc
    | .name _ => acc) undefV
  let strChain := entries.foldr (fun (p : TKey × Expr) acc =>
    let txt := match p.1 with | .num _ s => s | .name s => s
    Expr.ite (libApp2 "js.lib.bytesEq" (.var 0) (JsLibStd.strLit txt 0)) p.2 acc) undefV
  .letE keyV (Expr.case (.var 0) ([undefV, undefV, undefV, numChain, strChain, .fail valueTy "js.refused.property-key",
    .fail valueTy "js.refused.property-key", .fail valueTy "js.refused.property-key", .fail valueTy "js.refused.property-key",
    .fail valueTy "js.refused.property-key", .fail valueTy "js.refused.property-key", .fail valueTy "js.refused.property-key",
    .fail valueTy "js.refused.property-key", .fail valueTy "js.refused.property-key", .fail valueTy "js.refused.property-key"] ++
    List.replicate (valueDecl.ctors.length - 15) (Expr.fail valueTy "js.refused.property-key")))

/-! ## Syntactic analyses -/

/-- Every descendant of a node, in pre-order. -/
def descendantsF : Nat → Tree → Nat → List NodeRec := Tree.descend

/-- Every descendant of a node, in pre-order (the depth of a tree is at most its node count, so the fuel is exact). -/
def descendants (t : Tree) (id : Nat) : List NodeRec :=
  match if t.indexes.childEdits.isEmpty then t.indexes.walks.get? id else none with
  | some walk => walk.get
  | none => descendantsF t.nodes.size t id

/-- Share immutable syntax across all translation rounds, including the
sequential fallback. Never memoize a translation under changing callee flags. -/
def indexWalks (t : Tree) (roots : List Nat) : Tree := t.withWalks roots

def assignOps : List String :=
  ["EqualsToken", "PlusEqualsToken", "MinusEqualsToken", "AsteriskEqualsToken", "SlashEqualsToken", "PercentEqualsToken",
   "QuestionQuestionEqualsToken", "BarBarEqualsToken", "AmpersandAmpersandEqualsToken"]

/-- Methods that mutate their receiver (only `push` is translated; the rest are refused where they occur). -/
def mutators : List String := ["push", "pop", "shift", "unshift", "splice", "sort", "reverse", "add", "delete", "clear", "set"]

/-- The identifier at the root of a chain of property and element accesses. -/
def rootIdentF : Nat → Tree → NodeRec → Option NodeRec
  | 0, _, _ => none
  | fuel + 1, t, n =>
    match n.kind with
    | "Identifier" => some n
    | "PropertyAccessExpression" | "ElementAccessExpression" | "ParenthesizedExpression" | "NonNullExpression" | "AsExpression" =>
      match t.children n.id with
      | c :: _ => rootIdentF fuel t c
      | [] => none
    | _ => none

def rootIdent (t : Tree) (n : NodeRec) : Option NodeRec := rootIdentF t.nodes.size t n

/-- The shorthand name in the translation tree denotes the lexical binding, independently of the
original property symbol declared at the shorthand itself. -/
def shorthandResolved (t : Tree) (m nm : NodeRec) : Bool :=
  nm.kind == "Identifier" && nm.sym != 0 && (m.sym == 0 || nm.sym == m.sym) &&
    (t.symbol? nm.sym).any (fun s => !(s.declFile == m.file && s.declPos == m.start))

/-- Lexical destinations of the flat patterns supported by destructAssign.
Both closure boxing and branch joins need the same set. Keys, member
receivers and default initializers are not lexical destinations. -/
private def writeBindings (t : Tree) (target : NodeRec) : List Nat := Id.run do
  let mut lhs := target
  for _ in [:t.nodes.size] do
    unless lhs.kind == "ParenthesizedExpression" || wrapperKinds.contains lhs.kind do break
    let some x := (valueKids t lhs.id).head? | break
    lhs := x
  if lhs.kind == "Identifier" && lhs.sym != 0 then return [lhs.sym]
  let array := lhs.kind == "ArrayLiteralExpression"
  unless array || lhs.kind == "ObjectLiteralExpression" do return []
  let binding (x : NodeRec) : Option Nat := do
    let v ← if x.kind == "BinaryExpression" then do
        let [v, op, _] := valueKids t x.id | none
        guard (op.kind == "EqualsToken")
        pure v
      else pure x
    guard (v.kind == "Identifier" && v.sym != 0)
    return v.sym
  return (t.children lhs.id).filterMap fun m =>
    if array then binding m else
    match m.kind, t.children m.id with
    | "ShorthandPropertyAssignment", [nm] => if shorthandResolved t m nm then some nm.sym else none
    | "PropertyAssignment", [_, x] => binding x
    | _, _ => none

/-- The symbols assigned (or mutated through a method) within a node. -/
def assignedIn (t : Tree) (id : Nat) (includeVarInit : Bool := true) : List Nat :=
  (descendants t id).flatMap fun n =>
    match n.kind with
    | "VariableDeclaration" =>
      -- a `var` declaration assigns its hoisted binding (the names of a `var` list are carried by the loops that contain it)
      (match t.node? n.parent with
      | some dl => if includeVarInit && dl.flags % 4 == 0 then (valueKids t n.id).take 1 |>.filter (fun x => x.kind == "Identifier") |>.map (·.sym) else []
      | none => [])
    | "BinaryExpression" =>
      match t.children n.id with
      | [l, op, _] =>
        if assignOps.contains op.kind then
          match rootIdent t l with
          | some r => [r.sym]
          | none => writeBindings t l
        else []
      | _ => []
    | "PrefixUnaryExpression" =>
      if unitAt t n 0 == unitAt t n 1 && (unitAt t n 0 == some (UInt16.ofNat 43) || unitAt t n 0 == some (UInt16.ofNat 45)) then
        match t.children n.id with
        | [x] => (rootIdent t x).map (·.sym) |>.toList
        | _ => []
      else []
    | "PostfixUnaryExpression" =>
      match t.children n.id with
      | [x] => (rootIdent t x).map (·.sym) |>.toList
      | _ => []
    | "CallExpression" =>
      match t.children n.id with
      | c :: _ =>
        if c.kind == "PropertyAccessExpression" then
          match t.children c.id with
          | [o, m] =>
            if mutators.contains (t.nameOf m) then (rootIdent t o).map (·.sym) |>.toList else []
          | _ => []
        else []
      | [] => []
    | _ => []

/-- The symbols assigned in place (a property, an element, or `push`): the objects whose value changes. -/
def mutatedInPlace (t : Tree) (id : Nat) : List NodeRec :=
  (descendants t id).flatMap fun n =>
    match n.kind with
    | "BinaryExpression" =>
      match t.children n.id with
      | [l, op, _] =>
        if assignOps.contains op.kind && (l.kind == "PropertyAccessExpression" || l.kind == "ElementAccessExpression") then
          (rootIdent t l).toList
        else []
      | _ => []
    | "CallExpression" =>
      match t.children n.id with
      | c :: _ =>
        if c.kind == "PropertyAccessExpression" then
          match t.children c.id with
          | [o, m] => if mutators.contains (t.nameOf m) then (rootIdent t o).toList else []
          | _ => []
        else []
      | [] => []
    | _ => []

/-- Whether the statement list always ends without falling out (a `return`, `throw`, `break` or `continue`). -/
def terminatesF : Nat → Tree → List NodeRec → Bool
  | 0, _, _ => false
  | fuel + 1, t, ss =>
    match ss.getLast? with
    | none => false
    | some s =>
      match s.kind with
      | "ReturnStatement" | "ThrowStatement" | "BreakStatement" | "ContinueStatement" => true
      | "Block" => terminatesF fuel t (t.children s.id)
      | "IfStatement" =>
        match t.children s.id with
        | [_, th, el] => terminatesF fuel t [th] && terminatesF fuel t [el]
        | _ => false
      | _ => false

def terminates (t : Tree) (ss : List NodeRec) : Bool := terminatesF t.nodes.size t ss

/-- A parameter or variable symbol of a name node. -/
def bindingSym (n : NodeRec) : Option Nat := if n.sym == 0 then none else some n.sym

def tyChain (ps : List Ty) (eff : List EffId) (cod : Ty) : Ty :=
  ps.foldr (fun p acc => Ty.arrow p eff acc) cod

/-- `fn p1 (fn p2 ... body)` for parameters of the given types, all with the latent effects `eff` and the result type
`cod`. -/
def fnChain (ps : List Ty) (eff : List EffId) (cod : Ty) (body : Expr) : Expr :=
  match ps with
  | [] => body
  | [p] => .fn p eff cod body
  | p :: rest => .fn p eff (tyChain rest eff cod) (fnChain rest eff cod body)

def appChain (f : Expr) (args : List Expr) : Expr := args.foldl Expr.app f

/-- Is a symbol one of the names the global scope gives (so the identifier is not the program's own)? -/
def isAmbient (t : Tree) (n : NodeRec) : Bool := n.kind == "Identifier" && (t.symbol? n.sym).any (·.declFile == 0)

/-- The declaration node of an identifier's symbol (a function, a variable, an enum, ...). An alias (an import, a
namespace import, an export specifier) is followed to the binding it names (`JsModules.resolveAlias`): the declaration
of that binding, or the root node of the module when the binding is a namespace object. -/
def declOf (c : Ctx) (n : NodeRec) : Option NodeRec :=
  match c.t.symbol? n.sym with
  | some s =>
    if s.declFile == 0 then none
    else
      match (c.decls.get? (s.declFile, s.declPos)).bind c.t.node? with
      | some d =>
        if JsModules.isAlias d.kind then
          match JsModules.resolveAlias256 c.t d with
          | .decl x => (c.t.node? x).map c.t.implOf
          | .ns sf => c.t.node? sf
          | _ => none
        else some (c.t.implOf d)
      | none => none
  | none => none

/-- The checker also resolves a method on an object returned by a factory.
Follow its symbol to the actual object member, independent of the receiver's spelling. -/
def declaredObjectMethod (c : Ctx) (m : NodeRec) : Bool :=
  m.sym != 0 && (declOf c m).any fun d =>
    (d.kind == "MethodDeclaration" || d.kind == "PropertyAssignment") &&
    (c.t.node? d.parent).any (·.kind == "ObjectLiteralExpression")

/-- The callee entry of a declaration node, recorded as looked up (`Reads`, WG-6741). -/
def calleeR (c : Ctx) (k : Nat) : TM (Option Callee) := do
  modifyThe Reads (·.push (.callee k))
  pure (c.callees.get? k)

/-- A translated module initializer is evidence for creating a binding, never
the implementation of a call through it. Methods use their own receiver-aware
dispatch. Keep both the pure classifiers and recorded reads on this boundary. -/
def directFunction? (c : Ctx) (d : NodeRec) : Option NodeRec := do
  guard (d.kind == "FunctionDeclaration" && !c.t.closureFns.contains d.id)
  return d

private def unavailableCall {α : Type} (c : Ctx) (callee : NodeRec) (site : Nat) : TM α := do
  if let some d := (declOf c callee).bind (directFunction? c) then
    if (← calleeR c d.id).isNone then
      refuseFrom "js.refused.callee-refused" site d.id
  refuse "js.refused.callee-refused" site

def directEntry? (c : Ctx) (n : NodeRec) : Option Callee := do
  let d ← (declOf c n).bind (directFunction? c)
  c.callees.get? d.id

def calleeOfDecl (c : Ctx) (d : Option NodeRec) : TM (Option Callee) :=
  match d.bind (directFunction? c) with
  | some f => calleeR c f.id
  | none => pure none

/-- The refusal of an identifier that names an import the translation cannot bind: the binding of an external module, or
a name the imported module does not export (`none` for every other identifier). -/
def unresolvedImport (c : Ctx) (n : NodeRec) : Option String :=
  match c.t.symbol? n.sym with
  | some s =>
    if s.declFile == 0 then none
    else
      match (c.decls.get? (s.declFile, s.declPos)).bind c.t.node? with
      | some d =>
        if JsModules.isAlias d.kind then
          match JsModules.resolveAlias256 c.t d with
          | .external => some "js.refused.external-module"
          | .missing => some "js.refused.unresolved-import"
          | _ => none
        else none
      | none => none
  | none => none

/-- An identifier that names a module namespace object (`import * as N`), not a local. -/
def isNamespaceRef (c : Ctx) (env : Env) (o : NodeRec) : Bool :=
  o.kind == "Identifier" && (lookupVar env o.sym).isNone && ((declOf c o).map (·.kind == "SourceFile")).getD false

/-- A namespace projection denotes the exported binding itself. Check the runtime export graph as well
as the checker symbol: a same-named property, an unresolved star or a type-only edge isn't evidence
for a runtime binding. Never strip an arbitrary receiver (which could invoke a getter or have effects). -/
def namespaceBinding? (c : Ctx) (env : Env) (n : NodeRec) : Option (NodeRec × NodeRec) := do
  guard (n.kind == "PropertyAccessExpression")
  let [o, m] := c.t.children n.id | none
  guard (o.kind == "Identifier" && (lookupVar env o.sym).isNone && m.kind == "Identifier" && m.sym != 0)
  let sf ← declOf c o
  guard ((sf.kind == "SourceFile" || sf.kind == "ModuleDeclaration") && c.cls.reaches n.file sf.file)
  let d ← declOf c m
  guard (c.cls.reaches sf.file d.file)
  if sf.kind == "ModuleDeclaration" then
    -- A TypeScript namespace emits a runtime object. Only a directly
    -- exported declaration of this exact block can supply a direct method.
    let block ← c.t.node? d.parent
    guard (block.kind == "ModuleBlock" && block.parent == sf.id &&
      d.kind == "FunctionDeclaration" && !JsClasses.isAmbient c.t sf &&
      (c.t.children d.id).any (·.kind == "ExportKeyword"))
  else
    let .decl target := JsModules.resolveExport c.t 256 [] sf.id (c.t.nameOf m) | none
    guard ((c.t.node? target).any fun n => (c.t.implOf n).id == d.id)
  return (m, d)

/-- A qualified enum member uses the same declaration table as a named import. A cycle can expose
the lowered enum variable before its IIFE runs, so only take this path after a strict dependency. -/
def qualifiedEnum? (c : Ctx) (env : Env) (o : NodeRec) : Option NodeRec := do
  let (_, d) ← namespaceBinding? c env o
  guard (d.kind == "EnumDeclaration" && !JsClasses.isAmbient c.t d && !c.cls.reaches d.file o.file)
  return d

/-- A source position is available for module evaluation pieces only.
Never transfer that position to a function invoked during initialization. -/
private def cannotPrecede (c : Ctx) (it : JsClasses.InitInfo) : Bool := Id.run do
  let some (file, pos) := c.pieceKey | return false
  -- Within one file, a later or currently executing piece cannot
  -- have changed the heap before this piece started. The entry evaluator
  -- still requires every piece in order, including this one. Never transfer
  -- this proof to a function body, which can run at a different position.
  if it.file != file then return false
  let some site := c.t.node? it.node | return false
  if site.kind == "Decorator" then
    let some cls := JsClasses.enclosing c.t c.cls site.id | return false
    return (if c.t.legacyDecorators == some true then cls.node.stop - 1 else cls.node.start) ≥ pos
  return site.start ≥ pos

/-- The same predicate determines whether a cell can be used and which
failed initializer can account for a refusal. A reverse importer cannot
invalidate the entry's state. A later piece still runs at entry evaluation. -/
private def blocksCell (c : Ctx) (reader : Nat) (ci : JsClasses.CellInfo) (it : JsClasses.InitInfo) : Bool :=
  !ci.fixedPrimitive && it.effectful && !c.callees.contains it.node &&
    !(it.onlyWrite.any (· != ci.decl)) && c.cls.reaches reader it.file &&
    c.cls.reaches it.file ci.file && !cannotPrecede c it

/-- A missing initializer for the binding itself is a direct dependency.
For a state refusal identify the unique failing prerequisite, if there is
one. Multiple candidates (including cycles) do not prove a unique cause. -/
private def refuseCell {α : Type} (c : Ctx) (n : NodeRec) (ci : JsClasses.CellInfo) : TM α := do
  if ci.hasInit && (← calleeR c ci.decl).isNone then
    refuseFrom "js.refused.module-initialiser-refused" n.id ci.decl
  let blockers := if c.cls.reaches n.file ci.file then
      (c.cls.inits.filter (blocksCell c n.file ci)).map (·.node)
    else #[]
  throw { name := "js.refused.module-state-unknown", node := n.id,
          via := if blockers.size == 1 then blockers[0]? else none,
          stateBlockers := some (ci.decl, blockers) }

/-- Resolve a call target by its runtime binding, never by the signature of
its initializer. A missing live cell is a dependency error in every calling
convention (including calls with effectful operands). -/
def requireBinding (c : Ctx) (env : Env) (callee : NodeRec) : TM Unit := do
  if callee.kind != "Identifier" || (lookupVar env callee.sym).isSome then return ()
  if let some why := unresolvedImport c callee then refuse why callee.id
  if let some d := declOf c callee then
    if let some ci := c.cls.cellOf? d.id then
      refuseCell c callee ci
    if d.kind == "FunctionDeclaration" && !(c.cls.reaches callee.file d.file) && d.file != callee.file then
      refuse "js.refused.unresolved-import" callee.id

/-- Whether a variable is declared with a closure as its initialiser: what it calls is that closure (when it is not one that
makes host requests, the call is exact even where such closures escape elsewhere). -/
def boundToClosure (c : Ctx) (n : NodeRec) : Bool :=
  match declOf c n with
  | some d =>
    d.kind == "VariableDeclaration" &&
      (c.t.children d.id).any (fun k => k.kind == "ArrowFunction" || k.kind == "FunctionExpression") &&
      -- a `const`: the binding is never reassigned
      (c.t.node? d.parent).any (fun dl => dl.flags % 4 == 2)
  | none => false

/-- The invoker of a call whose callee may (`mayHost`) be a function that makes host requests (WG-6643): `js.heap.invokeH`,
which makes the caller host-relative; otherwise `js.heap.invoke`, which has no effect. In a context without effects the
call is made through `js.heap.invoke`, which refuses such a function at run time. -/
def argMayHost (c : Ctx) (a : NodeRec) : Bool :=
  c.reach.nodes.contains a.id ||
    (a.kind == "Identifier" && a.sym != 0 && (c.reach.syms.contains a.sym || (c.reach.escapes && !boundToClosure c a)))

/-- The library function `nm` that calls a function value, or its host-lifted copy when one of `args` may make host
requests (WG-6643). -/
def hofName (c : Ctx) (args : List NodeRec) (nm : String) : TM String := do
  if !c.pure then modifyThe Reads (·.push .escapes)
  if !c.pure && args.any (argMayHost c) then
    markHost
    return JsHost.liftedName nm
  else return nm

def invokerFor (c : Ctx) (mayHost : Bool) : TM Expr := do
  if mayHost && !c.pure then
    markHost
    return .ref "js.heap.invokeH" []
  else return .ref "js.heap.invoke" []

/-! ## The host boundary (WG-6643)

`TypeScriptPlugin.JsHost` says what the declarations make host. A *hostish* expression may evaluate to a handle: a host
global, a binding of a host module, a member the host declares, a member of a hostish value, or a call or construction of
one. Its member accesses are dispatched at run time (`js.host.getV`, ...): on a handle they are requests, on a value of the
program the ordinary operations, so the static view only decides where the dispatch is placed. -/

/-- The host global an identifier names, when no local shadows it. -/
def hostGlobal? (c : Ctx) (env : Env) (n : NodeRec) : Option JsHost.GlobalKind :=
  if n.kind != "Identifier" || (lookupVar env n.sym).isSome then none else JsHost.globalKind? c.t c.hostB n

/-- The handle a binding of a host module denotes (`some none` for a namespace import), when no local shadows it. -/
def hostImport? (c : Ctx) (env : Env) (n : NodeRec) : Option (Option String) :=
  if n.kind != "Identifier" || (lookupVar env n.sym).isSome then none else JsHost.importHandle? c.hostB n

/-- `N.x` of a namespace import `N` of a host module: the constant handle `<module>.x`. -/
def hostNsMember? (c : Ctx) (env : Env) (n : NodeRec) : Option String :=
  if n.kind != "PropertyAccessExpression" then none
  else match c.t.children n.id with
    | [o, m] =>
      match hostImport? c env o, (c.hostB.imports.get? o.sym) with
      | some none, some (spec, _) => some (spec ++ "." ++ c.t.nameOf m)
      | _, _ => none
    | _ => none

/-- The constant handle an expression names: a host global function or class, a binding or a namespace member of a host
module. -/
def hostConst? (c : Ctx) (env : Env) (n : NodeRec) : Option String :=
  if let some h := hostNsMember? c env n then some h
  else match hostGlobal? c env n with
    | some .const => some (c.t.symName n.sym)
    | some .var => none
    | none => (hostImport? c env n).bind id

/-- A read of the host clock (WG-6978, `JsHost.clockNode`): `new Date()` or `Date.now()`, each with no argument, of
the ambient `Date`. An argument would be evaluated and ignored by `Date.now`, and selects a modelled constructor form
for `new Date`; a clock read with arguments keeps the named refusal of the pure forms (`js.refused.date-clock`). -/
def clockNewNode (t : Tree) (n : NodeRec) : Bool :=
  n.kind == "NewExpression" && (match valueKids t n.id with
    | [cal] => cal.kind == "Identifier" && isAmbient t cal && t.symName cal.sym == "Date"
    | _ => false)

def clockNowNode (t : Tree) (n : NodeRec) : Bool :=
  n.kind == "CallExpression" && (match valueKids t n.id with
    | [cal] => cal.kind == "PropertyAccessExpression" && (match t.children cal.id with
      | [o, m] => o.kind == "Identifier" && isAmbient t o && t.symName o.sym == "Date" && t.nameOf m == "now"
      | _ => false)
    | _ => false)
/-- Whether `m` is the `exports` member symbol of the library's WebAssembly instance type (WG-6981, symbol
identity, not printed type text): the member's symbol is declared outside every project source file (no project
declaration file, or a library origin record), so a userland interface that happens to be named `Instance` with
an `exports` member never qualifies. -/
def isWasmExportsMember (c : Ctx) (m : NodeRec) : Bool :=
  m.kind == "Identifier" && m.sym != 0 && c.t.nameOf m == "exports" &&
    (((c.t.symbol? m.sym).map (·.declFile)).getD 1 == 0 || (c.t.origins.get? m.sym).isSome)

/-- Whether `n` denotes a WebAssembly instance's exports record (WG-6981): a member access `x.exports` whose member
is the library symbol above, or an identifier bound to one (through type-only wrappers). The exports record's
members are foreign functions, so the record itself is hostish: reads and calls on it are host requests, whatever
interface the program casts it to. -/
def wasmExportsF : Nat → Ctx → Env → NodeRec → Bool
  | 0, _, _, _ => false
  | fuel + 1, c, env, n =>
    match n.kind with
    | "ParenthesizedExpression" | "AsExpression" | "NonNullExpression" | "SatisfiesExpression" | "TypeAssertionExpression" =>
      match operandKids c.t n with
      | e :: _ => wasmExportsF fuel c env e
      | [] => false
    | "PropertyAccessExpression" =>
      match c.t.children n.id with
      | [_x, m] => isWasmExportsMember c m
      | _ => false
    | "Identifier" =>
      match declOf c n with
      | some d =>
        if d.kind != "VariableDeclaration" then false
        else
          let nm := (c.t.nameSym? d.id).getD 0
          (valueKids c.t d.id).any fun v => v.sym != nm && wasmExportsF fuel c env v
      | none => false
    | _ => false

def hostishF : Nat → Ctx → Env → NodeRec → Bool
  | 0, _, _, _ => false
  | fuel + 1, c, env, n =>
    match n.kind with
    | "Identifier" => (hostGlobal? c env n).isSome || (hostImport? c env n).isSome || wasmExportsF 64 c env n
    | "ParenthesizedExpression" | "AsExpression" | "NonNullExpression" | "SatisfiesExpression" | "TypeAssertionExpression" | "AwaitExpression" =>
      match operandKids c.t n with
      | e :: _ => hostishF fuel c env e
      | [] => false
    | "PropertyAccessExpression" | "ElementAccessExpression" =>
      match c.t.children n.id with
      | o :: m :: _ => (n.kind == "PropertyAccessExpression" && JsHost.hostMember c.hostB m) || hostishF fuel c env o
      | _ => false
    | "CallExpression" | "NewExpression" =>
      match valueKids c.t n.id with
      | callee :: _ => hostishF fuel c env callee
      | [] => false
    -- a dynamic import's namespace is a host value: its members are read and called across the boundary
    | "ImportKeyword" => true
    | _ => false

/-- Whether an expression may evaluate to a handle (see above). -/
def hostish (c : Ctx) (env : Env) (n : NodeRec) : Bool := hostishF 64 c env n

/-- Only the URL property of import.meta is supplied by this loader. -/
def moduleUrlRead (t : Tree) (n : NodeRec) : Bool :=
  n.kind == "PropertyAccessExpression" && match t.children n.id with
  | [o, m] => o.kind == "MetaProperty" && t.nameOf m == "url" &&
      (t.children o.id).any (fun k => t.nameOf k == "meta")
  | _ => false

/-- Whether a node is an access across the boundary that needs a request: a read of a host global variable, a member
access, call or construction on a hostish operand. A constant handle is not one. -/
def isHostNode (c : Ctx) (env : Env) (n : NodeRec) : Bool :=
  match n.kind with
  | "Identifier" => hostGlobal? c env n == some .var
  | "ElementAccessExpression" =>
    match (c.t.children n.id).filter (·.kind != "QuestionDotToken") with
    | [o, key] => ["StringLiteral", "NoSubstitutionTemplateLiteral"].contains key.kind &&
      (hostish c env o || (c.t.literal? key.id).any (· == utf16Units "globalThis"))
    | _ => false
  | "PropertyAccessExpression" => moduleUrlRead c.t n || ((hostNsMember? c env n).isNone &&
      (hostish c env n || match c.t.children n.id with
      -- A global object returned by a provider can arrive through a
      -- lexical alias, parameter or closure. Let getH test the actual
      -- receiver identity. A local object's same-named field is ordinary.
      | [_, m] => c.t.nameOf m == "globalThis"
      | _ => false))
  | "CallExpression" =>
    clockNowNode c.t n ||
    (match valueKids c.t n.id with
     | callee :: _ => hostish c env callee
     | [] => false)
  | "NewExpression" =>
    clockNewNode c.t n ||
    (match valueKids c.t n.id with
     | callee :: _ => hostish c env callee
     | [] => false)
  | _ => false

/-- Whether the checker types a node as a type the host declares (a member of the boundary whose name is the base of
the type text, before `<` or `[]`): a local holding such a value may hold a host handle at run time, as a host access
expression may. Plain arrays of a host element type keep their own walk. -/
def hostTyped (c : Ctx) (n : NodeRec) : Bool :=
  match c.t.typeOf? n with
  | none => false
  | some ty =>
    let txt := unitsStr ty.text
    !(txt.endsWith "[]" || txt.startsWith "Array<" || txt.startsWith "ReadonlyArray<") &&
      ((txt.splitOn " | ").any fun m =>
        let base := (((m.splitOn "<").headD m).splitOn "[").headD m
        !base.isEmpty && c.t.syms.any fun s => c.hostB.syms.contains s.idx && unitsStr s.name == base)

/-- Whether a `for...of` iterable may be a host collection at run time: a host access, a member the host declares, or a
value of a host-declared type (a local bound from one included). -/
def mayHostColl (c : Ctx) (env : Env) (n : NodeRec) : Bool :=
  isHostNode c env n || hostish c env n || hostTyped c n

/-- Keep static and dynamic checks of intrinsic descriptors in agreement. -/
def protoNames : List String := JsHeap.objectProtoNames

/-- The node of a name of a call's callee `a.b` or an identifier. -/
def isNamed (t : Tree) (n : NodeRec) (name : String) : Bool := n.kind == "Identifier" && t.symName n.sym == name

/-! ## Classes -/

/-- The symbol under which `this` is bound in the environment of a member. -/
def thisSymV : Nat := 9100000

/-- The checker can resolve the identifier in new.target to the enclosing
class symbol. The actual keyword spelling distinguishes it from import.meta. -/
def isNewTarget (t : Tree) (n : NodeRec) : Bool :=
  n.kind == "MetaProperty" && (t.children n.id).any (fun k => t.srcText k == "target")

/-- The invocation-specific newTarget carried across constructor and super frames. -/
def newTargetSym : Nat := 9100001
def derivedCellSym : Nat := 9100002
def forwardedArgsSym : Nat := 9100003

/-- The definition id of a construct key. -/
def defId (key : String) : DefId := "js.def:" ++ key

/-- Class identity follows the runtime operand, never its asserted type.
Constructor calls, prototype tests and static method dispatch share the same
binding proof. A qualified name is resolved only for a real module namespace. -/
def classOfIdent (c : Ctx) (env : Env) (n : NodeRec) : Option JsClasses.ClassInfo := do
  let e := JsClasses.classOperand 64 c.t n
  let d ← if e.kind == "Identifier" then declOf c e
    else JsClasses.qualifiedClass? c.t c.decls c.cls.reaches e (fun s => (lookupVar env s).isSome)
  guard (d.kind == "ClassDeclaration")
  let cls ← c.cls.byNode? d.id
  guard cls.usable
  if e.id != n.id || e.kind != "Identifier" then
    guard (!c.cls.earlyClasses.contains d.id)
  if e.kind == "Identifier" then
    guard (cls.isLocal || (lookupVar env e.sym).isNone)
    if e.id != n.id then
      guard (cls.decorators.isEmpty && (if d.file == e.file then d.start < e.start
        else c.cls.reaches e.file d.file && !c.cls.reaches d.file e.file))
  else guard (!cls.isLocal)
  return cls

/-- A super reference inherits the static or instance side of its home
element, even under a nested arrow function. -/
def staticSuper (t : Tree) (cls : JsClasses.ClassInfo) : Nat → Nat → Bool
  | 0, _ => false
  | fuel + 1, id =>
    match t.node? id with
    | some n =>
      if n.parent == cls.node.id then cls.members.any (fun m => m.node.id == n.id && m.isStatic)
      else staticSuper t cls fuel n.parent
    | none => false

/-- The property key of the name of a member access: the name, or a private name qualified by its declaring class. -/
def memberKey? (c : Ctx) (m : NodeRec) : Option String :=
  if m.kind == "PrivateIdentifier" then JsClasses.privateKey c.t c.cls m.id (JsClasses.srcText c.t m)
  else if m.kind == "Identifier" then some (c.t.nameOf m)
  else none

def keyOfName (c : Ctx) (m : NodeRec) : TM String :=
  match memberKey? c m with
  | some k => pure k
  | none => refuse (if m.kind == "PrivateIdentifier" then "js.refused.private-name" else "js.refused.property-access-expression") m.id

/-- Method names that the translation gives a meaning of its own for strings, arrays and sets: a class method of one of
these names cannot be told from the builtin without types, so it is refused by name. -/
def builtinMethodNames : List String :=
  ["push", "map", "filter", "reduce", "join", "slice", "includes", "has", "padStart", "startsWith", "endsWith", "split",
   "trim", "trimStart", "trimEnd", "repeat", "codePointAt", "indexOf", "substring", "charCodeAt", "replaceAll",
   "toFixed"]

/-! ## Closures -/

/-- The key of the definition of a closure (an arrow function or a function expression): its node. -/
def closureKey (n : NodeRec) : String := "closure:" ++ toString n.id

def isClosureNode (n : NodeRec) : Bool := n.kind == "ArrowFunction" || n.kind == "FunctionExpression"

/-- A method or an accessor of an object literal: a function of the literal, a heap closure like a function expression
(a class member is not one: the class machinery translates it). -/
def isObjMember (t : Tree) (n : NodeRec) : Bool :=
  (n.kind == "MethodDeclaration" || n.kind == "GetAccessor" || n.kind == "SetAccessor") &&
    (t.node? n.parent).any (fun p => p.kind == "ObjectLiteralExpression")

/-- A function that translates as a closure: an arrow function, a function expression, an object literal member, or a
function declaration of a function body that captures bindings of the functions around it (`JsTree.closureFnDecls`). -/
def isClosureT (t : Tree) (n : NodeRec) : Bool :=
  isClosureNode n || isObjMember t n || (n.kind == "FunctionDeclaration" && t.closureFns.contains n.id)

def fnLikeKinds : List String :=
  ["FunctionDeclaration", "FunctionExpression", "ArrowFunction", "MethodDeclaration", "Constructor", "GetAccessor", "SetAccessor"]

/-- Whether a declaration position (file, start) lies inside a node. -/
def insideNode (n : NodeRec) (p : Nat × Nat) : Bool := p.1 == n.file && n.start ≤ p.2 && p.2 < n.stop

/-- The function-like ancestors of a node, innermost first. -/
def enclosingFnsF : Nat → Tree → Nat → List NodeRec
  | 0, _, _ => []
  | f + 1, t, id =>
    match t.node? id with
    | some n => (if fnLikeKinds.contains n.kind then [n] else []) ++ enclosingFnsF f t n.parent
    | none => []

/-- The variables a closure uses that are declared outside it, in a function that encloses it (a local or a parameter of
an enclosing function), in order of first use. These are what the closure captures. -/
def freeVarsOf (t : Tree) (n : NodeRec) : List Nat :=
  let fns := (enclosingFnsF 256 t n.parent)
  ((descendants t n.id).filterMap fun d =>
    if d.kind == "Identifier" && d.sym != 0 then
      match t.symbol? d.sym with
      | some s =>
        let p := (s.declFile, s.declPos)
        -- A variable, parameter, local class or function declaration lifted as a closure.
        if s.declFile != 0 && (s.flags &&& 35 != 0 || t.closureFnSyms.contains d.sym) && !insideNode n p && fns.any (insideNode · p)
        then some d.sym else none
      | none => none
    else none).eraseDups

/-- Walk out through lexical arrows. A nested ordinary function, member
body or field owns its receiver. A decorator on a member is evaluated in
the surrounding lexical environment, outside that member's receiver. -/
private def receiverReaches (t : Tree) (root : Nat) : Nat → Nat → Bool
  | 0, _ => true
  | fuel + 1, id =>
    if id == root then true else
    match t.node? id with
    | none => false
    | some n =>
      if n.kind == "Decorator" then
        match (t.node? n.parent).bind (fun p => if p.kind == "Parameter" then t.node? p.parent else some p) with
        | some p => receiverReaches t root fuel p.parent
        | none => false
      else if ["FunctionDeclaration", "FunctionExpression", "MethodDeclaration", "Constructor",
          "GetAccessor", "SetAccessor", "PropertyDeclaration", "ClassStaticBlockDeclaration"].contains n.kind then false
      else receiverReaches t root fuel n.parent

def usesThis (t : Tree) (n : NodeRec) : Bool :=
  (descendants t n.id).any fun d => d.kind == "ThisKeyword" && receiverReaches t n.id (t.nodes.size + 1) d.parent

/-- What a closure captures: its free variables, and the `this` of the enclosing member for an arrow function that uses it. -/
def capsOf (t : Tree) (n : NodeRec) : List Nat :=
  freeVarsOf t n ++ (if n.kind == "ArrowFunction" && usesThis t n then [thisSymV] else [])

/-- The symbols a node rebinds (`x = e`, `x += e`, `x++`, `--x`). -/
def reboundAt (t : Tree) (n : NodeRec) : List Nat :=
  match n.kind with
  | "VariableDeclaration" =>
    -- An initialized var writes the existing activation binding, including
    -- parameters and earlier declarations with the same symbol.
    match t.node? n.parent, valueKids t n.id with
    | some dl, [nm, _] =>
      if dl.kind == "VariableDeclarationList" && dl.flags % 4 == 0 && nm.kind == "Identifier" && nm.sym != 0
      then [nm.sym] else []
    | _, _ => []
  | "BinaryExpression" =>
    match t.children n.id with
    | [l, op, _] =>
      if assignOps.contains op.kind then writeBindings t l else []
    | _ => []
  | "PostfixUnaryExpression" =>
    match t.children n.id with
    | [x] => if x.kind == "Identifier" && x.sym != 0 then [x.sym] else []
    | _ => []
  | "PrefixUnaryExpression" =>
    if unitAt t n 0 == unitAt t n 1 && (unitAt t n 0 == some (UInt16.ofNat 43) || unitAt t n 0 == some (UInt16.ofNat 45)) then
      match t.children n.id with
      | [x] => if x.kind == "Identifier" && x.sym != 0 then [x.sym] else []
      | _ => []
    else []
  | _ => []

/-- Unchecked JavaScript may try to overwrite the const. Refuse such a binding, including
destructuring and iteration targets, rather than treating its internal cell as writable JS state. -/
def mayWriteBinding (t : Tree) (owner sym : Nat) : Bool :=
  (descendants t owner).any fun n =>
    let target : Option NodeRec :=
      match n.kind, t.children n.id with
      | "BinaryExpression", [lhs, op, _] =>
        if assignOps.contains op.kind ||
            ["AsteriskAsteriskEqualsToken", "LessThanLessThanEqualsToken", "GreaterThanGreaterThanEqualsToken",
             "GreaterThanGreaterThanGreaterThanEqualsToken", "AmpersandEqualsToken", "CaretEqualsToken", "BarEqualsToken"].contains op.kind
        then some lhs else none
      | "ForInStatement", lhs :: _ | "ForOfStatement", lhs :: _ =>
        if lhs.kind == "VariableDeclarationList" then none else some lhs
      | "PostfixUnaryExpression", [lhs] => some lhs
      | "PrefixUnaryExpression", [lhs] =>
        if unitAt t n 0 == unitAt t n 1 && [some (UInt16.ofNat 43), some (UInt16.ofNat 45)].contains (unitAt t n 0)
        then some lhs else none
      | _, _ => none
    target.any fun lhs =>
      -- Writing a member does not rebind its receiver. An assignment in
      -- the base or computed key is checked separately at its own node.
      lhs.kind != "PropertyAccessExpression" && lhs.kind != "ElementAccessExpression" &&
        (lhs :: descendants t lhs.id).any (fun use => use.kind == "Identifier" && use.sym == sym)

/-- Index simple block and for-header bindings by checker identity.
A capture can precede its declaration, occur within the initializer,
or belong to a function instantiated at block entry. In each case it
must capture the location. Only enclosing locals occur in freeVarsOf.
For-in/of and binding patterns have separate instantiation algorithms. -/
def boxedSyms (t : Tree) : CapturePlan :=
  let reb : Std.HashSet Nat := t.nodes.foldl (fun s n => (reboundAt t n).foldl (fun s x => s.insert x) s) {}
  let decls := t.nodes.foldl (fun (m : Std.HashMap Nat NodeRec) d =>
    if d.kind != "VariableDeclaration" then m else
    match t.node? d.parent, valueKids t d.id with
    | some ds, nm :: _ =>
      if ds.kind == "VariableDeclarationList" && (ds.flags % 4 == 1 || ds.flags % 4 == 2) &&
          nm.kind == "Identifier" && nm.sym != 0 &&
          (t.node? ds.parent).any (fun p => p.kind == "VariableStatement" || p.kind == "ForStatement")
      then m.insert nm.sym d else m
    | _, _ => m) {}
  t.nodes.foldl (fun (s : CapturePlan) n =>
    if isClosureT t n || (n.kind == "ClassDeclaration" && JsClasses.isLocalClass t n) then
      let early := n.kind == "FunctionDeclaration" &&
        (t.nameSym? n.id).any (fun sym => t.identBefore sym n.file n.start)
      (freeVarsOf t n).foldl (fun plan x =>
        if (decls.get? x).any (fun d => d.file == n.file &&
            (n.start < d.stop || t.identBefore x d.file d.start ||
              (early && (t.node? n.parent).any (fun b => insideNode b (d.file, d.start))))) then
          { locations := plan.locations.insert x, lexical := plan.lexical.insert x }
        else if reb.contains x then { plan with locations := plan.locations.insert x }
        else plan) s
    else s) {}

/-- Whether the checker types a node as an instance of a class of the program. -/
def recvClassObj (c : Ctx) (o : NodeRec) : Bool :=
  match c.t.typeOf? o with
  | none => false
  | some ty =>
    let txt := unitsStr ty.text
    !txt.endsWith "[]" && c.cls.namesClass c.t txt

/-- The expression under the type-only wrappers of a node (parentheses, `as`, `!`): a cast does not change the value. -/
def castFreeF : Nat → Tree → NodeRec → NodeRec
  | 0, _, n => n
  | fuel + 1, t, n =>
    if n.kind == "ParenthesizedExpression" || wrapperKinds.contains n.kind then
      match operandKids t n with
      | e :: _ => castFreeF fuel t e
      | [] => n
    else n

/-- The callee of a call of a function value that is neither a name nor a member (WG-6752), under its type-only wrappers:
an immediately invoked function `(function () {...})()` or `(async () => ...)()`, a call of what a call answers `f()()`, a
chosen function `(a ? f : g)()` or `(f || g)()`. The callee is not a Reference to a property, so the call passes
`this` as `undefined` (ECMA-262 13.3.6.1 EvaluateCall); a value that is not callable is refused by the invoker
(`js.refused.not-callable`). -/
def valueCallee? (t : Tree) (callee : NodeRec) : Option NodeRec :=
  let s := castFreeF 64 t callee
  if (s.kind == "Identifier" && s.id != callee.id) ||
      ["FunctionExpression", "ArrowFunction", "CallExpression", "ConditionalExpression", "BinaryExpression"].contains s.kind
  then some s else none

/-- Parentheses and erased assertions preserve a property Reference. Operators
that return a value (including a comma or conditional) end the Reference. -/
def calleeMember? (t : Tree) (callee : NodeRec) : Option (NodeRec × NodeRec × NodeRec) := do
  let r := castFreeF t.nodes.size t callee
  guard (r.kind == "ElementAccessExpression" || r.kind == "PropertyAccessExpression")
  let [o, m] := (t.children r.id).filter (·.kind != "QuestionDotToken") | none
  return (r, o, m)

/-- The direct identifier/property path displayed by the runtime for a
non-callable callee. Parentheses, type wrappers and comments do not appear
in the message. A consumed optional token is still present in the original
preorder node stream, immediately before the member name. -/
private def callPath? : Nat → Tree → NodeRec → Option String
  | 0, _, _ => none
  | fuel + 1, t, callee => do
    let r := castFreeF t.nodes.size t callee
    if r.kind == "Identifier" then
      let name := t.nameOf r
      guard (!name.isEmpty)
      return name
    guard (r.kind == "PropertyAccessExpression")
    let [o, m] := (t.children r.id).filter (·.kind != "QuestionDotToken") | none
    guard (m.kind == "Identifier" && !(t.nameOf m).isEmpty)
    let base ← callPath? fuel t o
    let optional := (t.node? (m.id - 1)).any (fun q => q.parent == r.id && q.kind == "QuestionDotToken")
    return base ++ (if optional then "?." else ".") ++ t.nameOf m

/-- Only the checker-resolved ambient method supplies an explicit receiver.
A program member named `call` is an ordinary property. -/
def functionCallMember (t : Tree) (r m : NodeRec) : Bool :=
  r.kind == "PropertyAccessExpression" && m.sym != 0 && isAmbient t m && t.nameOf m == "call"

/-- A parameter can receive a reference from an indirect caller, including
the receiver of an untyped method. Its property lookup needs the heap. -/
private def objectParameter (t : Tree) (o : NodeRec) : Bool :=
  o.kind == "Identifier" && t.mayBeObject o && (t.symbol? o.sym).any fun s =>
    t.hasParameter s.declFile s.declPos o.sym

/-- These callees need a heap Reference even where a plain named method
would be dispatched to a library model. An optional call saves its callee
before the token is hidden and the chain resumes. -/
def needsCalleeRef (t : Tree) (n callee : NodeRec) : Bool :=
  match calleeMember? t callee with
  | some (r, o, m) =>
    r.kind == "ElementAccessExpression" || r.id != callee.id || functionCallMember t r m ||
      (m.sym == 0 && !builtinMethodNames.contains (t.nameOf m) && objectParameter t o) ||
      (t.children n.id).any (·.kind == "QuestionDotToken")
  | none => false

/-- A shorthand assignment target must be a mutable local declaration or a parameter. In particular an
import alias cannot confer write access to the declaration it names. -/
def mutableShorthandTarget (c : Ctx) (m nm : NodeRec) : Bool := Id.run do
  let t := c.t
  unless m.sym != 0 && nm.sym == m.sym && shorthandResolved t m nm do return false
  let some s := t.symbol? nm.sym | return false
  unless s.declFile == nm.file do return false
  if let some d := (c.decls.get? (s.declFile, s.declPos)).bind t.node? then
    return d.kind == "VariableDeclaration" && (t.nameSym? d.id == some nm.sym) &&
      (t.node? d.parent).any (fun ds => ds.kind == "VariableDeclarationList" && ds.flags % 4 != 2) &&
      !(enclosingFnsF 256 t d.parent).isEmpty
  return t.hasParameter s.declFile s.declPos nm.sym

/-- Whether the checker types a node as an array (through its type-only wrappers). -/
def recvIsArray (c : Ctx) (o : NodeRec) : Bool :=
  let o := castFreeF 64 c.t o
  match c.t.typeOf? o with
  | none => false
  | some ty =>
    let txt := unitsStr ty.text
    txt.endsWith "[]" || txt.startsWith "Array<" || txt.startsWith "ReadonlyArray<"

/-- The function a tag names: an identifier under type-only wrappers and parentheses, or the member of a namespace
(`N.tag`, `import * as N`) that is the declaration of the tag. Anything else is a value computed at run time. -/
def tagTarget (c : Ctx) (env : Env) (tag : NodeRec) : NodeRec :=
  let g := castFreeF 64 c.t tag
  if g.kind == "PropertyAccessExpression" then
    match c.t.children g.id with
    | [o, m] =>
      if m.kind == "Identifier" && (isNamespaceRef c env o ||
          (o.kind == "Identifier" && (lookupVar env o.sym).isNone && ((declOf c o).map (·.kind == "ModuleDeclaration")).getD false))
      then m else g
    | _ => g
  else g

/-- The checker's type of the receiver is `Date`: a method of the built-in Date applies (WG-6978). -/
def recvIsDate (c : Ctx) (o : NodeRec) : Bool :=
  let o := castFreeF 64 c.t o
  match c.t.typeOf? o with
  | none => false
  | some ty => unitsStr ty.text == "Date"

/-- The checker's type of the receiver is `string`: a method of the built-in string applies, whatever the receiver's effects. -/
def recvIsString (c : Ctx) (o : NodeRec) : Bool :=
  let o := castFreeF 64 c.t o
  match c.t.typeOf? o with
  | none => false
  | some ty => unitsStr ty.text == "string"

/-- Require an actual standard library method on a primitive, before any
type assertion around the receiver. A user-defined method with the same
name must retain the ordinary object dispatch. -/
def checkedStringMethod (c : Ctx) (o m : NodeRec) : Bool :=
  let t := c.t
  checkedStringNames.contains (t.nameOf m) &&
    t.primitiveString (castFreeF 64 t o) &&
    (t.symbol? m.sym).any (fun sym => sym.declFile == 0 && sym.flags &&& 8192 != 0) &&
    (t.origins.get? m.sym).any JsHost.ecmaOrigin

/-- A freshly evaluated RegExp does not escape these operations. Only its
result escapes. A single-match result or a split with captures needs a
heap for property descriptors and identity. This syntactic classification
is conservative, the checked parse still decides which calls are valid. -/
def freshRegexHeapCall (t : Tree) (n : NodeRec) : Bool :=
  n.kind == "CallExpression" &&
    match valueKids t n.id with
    | [callee, arg] =>
      callee.kind == "PropertyAccessExpression" &&
        match t.children callee.id with
        | [o, m] =>
          let name := t.nameOf m
          if name == "exec" then o.kind == "RegularExpressionLiteral"
          else if arg.kind != "RegularExpressionLiteral" then false
          else if name == "match" then
            (t.literal? arg.id).all fun text =>
              !((text.toList.reverse.takeWhile (· != 47)).contains 103)
          else name == "split" && (t.literal? arg.id).any (·.contains 40)
        | _ => false
    | _ => false

/-- Syntactic selection of an evaluation protocol, never evidence for a
particular value. Lookup and invocation check the actual receiver and
callee in the current heap. -/
def realmName? (t : Tree) (n : NodeRec) : Option String :=
  if n.kind != "Identifier" then none else
  let name := t.symName n.sym
  -- Reflect is a value namespace in the compiler's standard library.
  -- Type-only namespaces, ambient shims and shadowed locals do not qualify.
  if name == "Reflect" && n.sym != 0 &&
      (t.symbol? n.sym).any (fun s => s.declFile == 0 && s.flags &&& 512 != 0) &&
      (t.origins.get? n.sym).any JsHost.ecmaOrigin then some name
  else if ["Object","Symbol","RegExp","String","Array","Function","Math"].contains name && JsHost.intrinsic t n name then some name else none

/-- A syntactic hint routes constructor candidates to identity dispatch.
It never grants permission to invoke the original constructor. -/
def realmCtor? (c : Ctx) (callee : NodeRec) : Option String := do
  let t := c.t
  let callee := castFreeF 64 t callee
  let root ← if callee.kind == "Identifier" && !isAmbient t callee then do
      let d ← declOf c callee
      guard (d.kind == "VariableDeclaration")
      let init ← (valueKids t d.id).getLast?
      pure (castFreeF 64 t init)
    else some callee
  let name ← realmName? t root
  guard (name == "Symbol" || name == "RegExp" || name == "String")
  return name

def regexReceiver (t : Tree) (r : NodeRec) : Bool :=
  r.kind == "RegularExpressionLiteral" || (t.typeOf? r).any (fun ty => unitsStr ty.text == "RegExp")

def protocolCall (t : Tree) (n : NodeRec) : Bool := Id.run do
  if n.kind != "CallExpression" then return false
  let callee :: args := valueKids t n.id | return false
  let some (r, o, m) := calleeMember? t callee | return false
  if r.kind == "ElementAccessExpression" then
    return regexReceiver t o || (realmName? t o).isSome ||
      (t.literal? m.id).any (fun text => ["flat", "apply", "bind", "splice", "pop", "shift", "unshift"].contains (unitsStr text))
  let key := t.nameOf m
  -- These are routes to Get and Call. Neither a property name nor a
  -- static array type grants the identity of the selected implementation.
  if key == "flat" || key == "bind" || ["pop", "shift", "unshift", "splice"].contains key then return true
  if key == "apply" then return true
  if realmName? t o == some "Reflect" || (t.typeOf? o).any (fun ty => unitsStr ty.text == "typeof Reflect") then
    return JsHeap.reflectMethodNames.contains key
  if ["values", "includes"].contains key && (t.typeOf? o).any (fun ty =>
      let txt := unitsStr ty.text
      txt.endsWith "[]" || txt.startsWith "Array<" || txt.startsWith "ReadonlyArray<") then return true
  if key == "next" && (t.typeOf? o).any (fun ty => (unitsStr ty.text).startsWith "ArrayIterator<") then return true
  if realmName? t o == some "Math" then return JsHeap.mathMethods.contains key
  if realmName? t o == some "Array" then return key == "isArray"
  if (t.typeOf? o).any (fun ty => unitsStr ty.text == "SymbolConstructor") then return true
  if key == "next" && (t.typeOf? o).any (fun ty => (unitsStr ty.text).startsWith "RegExpStringIterator") then return true
  if realmName? t o == some "String" then return false
  if realmName? t o == some "Object" then return ["defineProperty","getOwnPropertyDescriptor","hasOwn","values","keys","assign","is","getPrototypeOf","setPrototypeOf"].contains key
  if (realmName? t o).isSome then return true
  if ["test", "exec"].contains key then return regexReceiver t o
  return JsHeap.regexpProtocols.contains key && args.head?.any (regexReceiver t)

/-- A call `s.m(...)` of a checked string method or one taking a regular expression (`replace`, `search`, `match`,
`split`) on a string receiver (WG-6981): the receiver may be a host read (`location.hash`), so the call is sequenced
by `genCall` (the receiver evaluated, then the modelled matcher of `methodCall`) and never sent whole to the host,
whose generic argument evaluation has no regular-expression value to send. -/
def modelledStringCall (c : Ctx) (n : NodeRec) : Bool :=
  protocolCall c.t n || freshRegexHeapCall c.t n || n.kind == "CallExpression" &&
    (match valueKids c.t n.id with
     | callee :: _ =>
       callee.kind == "PropertyAccessExpression" &&
         (match c.t.children callee.id with
          | [o, m] => checkedStringMethod c o m ||
              (["replace", "search", "match", "split"].contains (c.t.nameOf m) && recvIsString c o)
          | _ => false)
     | [] => false)

/-- The ambient `Symbol` (not shadowed by a local). -/
def isSymbolIdent (c : Ctx) (env : Env) (n : NodeRec) : Bool :=
  n.kind == "Identifier" && n.sym != 0 && (lookupVar env n.sym).isNone && isAmbient c.t n && c.t.symName n.sym == "Symbol"

/-- The kind of enumerable collection the checker types a node as: `3` for a `Set`, `4` for a `Map` (the classes of `JsCollections`). -/
def collKindOf (t : Tree) (o : NodeRec) : Option Nat :=
  match t.typeOf? o with
  | none => none
  | some ty =>
    let txt := unitsStr ty.text
    if txt.startsWith "Set<" || txt.startsWith "ReadonlySet<" then some 3
    else if txt.startsWith "Map<" || txt.startsWith "ReadonlyMap<" then some 4
    else none

def collKind (c : Ctx) (o : NodeRec) : Option Nat := collKindOf c.t o

/-- Weak collections share the checked method path only. Never route their
entries through the size or iterator machinery for Map and Set. -/
def weakKind (c : Ctx) (o : NodeRec) : Option Nat := do
  let ty ← c.t.typeOf? o
  let txt := unitsStr ty.text
  if txt.startsWith "WeakSet<" then some JsHeap.weakSetClass.toNat
  else if txt.startsWith "WeakMap<" then some JsHeap.weakMapClass.toNat
  else none

def collectionBrand (c : Ctx) (o : NodeRec) : Option Nat :=
  collKind c o <|> weakKind c o

/-- The checker selects a candidate operation. Runtime evidence must
agree before using its internal slots, even under a type assertion. -/
def collectionReceiver (c : Ctx) (o : NodeRec) (v h : Expr) : Expr :=
  match collectionBrand c o with
  | some cls => libApp3 "js.heap.collReceiver" v (intLit cls) h
  | none => v

/-! ### The iteration protocol (WG-6638) -/

/-- The methods of an iterator that a call may name. -/
def iterMethodNames : List String := ["next", "return", "throw"]

/-- Whether a type text is that of an iterator or an iterable of the library (`Generator<..>`, `Iterator<..>`,
`IterableIterator<..>`, `Iterable<..>`, `IteratorObject<..>`). -/
def iterTypeText (txt : String) : Bool :=
  ["Generator", "Iterator", "ArrayIterator", "IterableIterator", "IteratorObject", "Iterable"].any fun p => txt == p || txt.startsWith (p ++ "<")

/-- Whether the checker types a node as an iterator (an object whose `next`, `return` and `throw` the protocol calls). -/
def iterTyped (t : Tree) (o : NodeRec) : Bool :=
  match t.typeOf? o with
  | none => false
  | some ty =>
    let txt := unitsStr ty.text
    ["Generator", "Iterator", "ArrayIterator", "IterableIterator", "IteratorObject"].any fun p => txt == p || txt.startsWith (p ++ "<")

/-- Whether a node is walked through the iteration protocol (`for...of`, spread, destructuring): the checker types it as an
iterable of the library, as an object with a `[Symbol.iterator]` member, or as a named object type that is not a built-in
collection (a class or an interface). Arrays, strings, tuples, sets and maps keep their own walks. -/
def protoIterable (t : Tree) (n : NodeRec) : Bool :=
  match t.typeOf? n with
  | none => false
  | some ty =>
    let txt := unitsStr ty.text
    iterTypeText txt || (txt.splitOn "Symbol.iterator").length > 1 ||
      (ty.flags &&& 524288 != 0 && !txt.isEmpty && txt.all (fun ch => ch.isAlphanum || ch == '_') &&
        t.declaresTypeNamed txt)

/-- The methods of a `Set` or `Map` that the translation carries on the heap. -/
def collMethods : List String := ["add", "set", "get", "has", "delete", "clear", "forEach", "keys", "values", "entries"]

/-- The view of a collection an iteration walks: the receiver of `x.keys()`, `x.values()` or `x.entries()` with the
position of the entry it yields (0 key, 1 value, 2 pair), or the collection itself (`-1`: a set's values, a map's pairs). -/
def collView (c : Ctx) (e : NodeRec) : Option (NodeRec × Int) :=
  let t := c.t
  if e.kind == "CallExpression" then
    match t.children e.id with
    | [callee] =>
      if callee.kind == "PropertyAccessExpression" then
        match t.children callee.id with
        | [o, m] =>
          if (collKind c o).isSome then
            match t.nameOf m with
            | "keys" => some (o, 0)
            | "values" => some (o, 1)
            | "entries" => some (o, 2)
            | _ => none
          else none
        | _ => none
      else none
    | _ => none
  else if (collKind c e).isSome then some (e, -1)
  else none

/-- Whether a function body uses a `Map`, or changes or enumerates a `Set`: it keeps its collections on the heap. A set that is
only built, tested and measured stays a value. -/
def needsHeapCollection (c : Ctx) (id : Nat) : Bool :=
  (descendants c.t id).any fun n =>
    match n.kind with
    | "NewExpression" =>
      match valueKids c.t n.id with
      | callee :: _ => callee.kind == "Identifier" && callee.sym != 0 && isAmbient c.t callee && ["Map", "WeakMap", "WeakSet"].contains (c.t.symName callee.sym)
      | [] => false
    | "CallExpression" =>
      match c.t.children n.id with
      | callee :: args =>
        -- a symbol is a heap object; a collection handed to a call may be changed by the callee, which needs it on the heap
        isSymbolIdent c [] callee ||
        (callee.kind == "PropertyAccessExpression" && (match c.t.children callee.id with
          | [o, m] => isSymbolIdent c [] o && c.t.nameOf m == "for"
          | _ => false)) ||
        args.any (fun a => (collectionBrand c a).isSome) ||
        (callee.kind == "PropertyAccessExpression" &&
          (match c.t.children callee.id with
           | [o, m] =>
             match collectionBrand c o with
             | some k => k != 3 || ["add", "delete", "clear", "forEach", "keys", "values", "entries"].contains (c.t.nameOf m)
             | none => false
           | _ => false))
      | [] => false
    | _ => false

/-- Array methods whose function argument is translated inline as a kernel function when it can be. -/
def inlineMethods : List String := ["map", "filter", "reduce", "flatMap", "replace", "find"]

/-- Whether an identifier calls a function the translation knows by declaration (a function of the program). -/
def knownCallee (c : Ctx) (callee : NodeRec) : Bool :=
  (isAmbient c.t callee) || (directEntry? c callee).isSome

/-- Whether a closure is an argument of an array method that translates it inline: a pure kernel function. It has no
closure of its own, no captured cell, and calls no function value. -/
def inlineCb (c : Ctx) (n : NodeRec) : Bool :=
  let t := c.t
  -- a callback that makes host requests is a closure called through the host-lifted built-in (WG-6643)
  -- Even without an await, an async callback produces a fresh promise on every invocation.
  !c.reach.nodes.contains n.id && isClosureT t n && !(t.children n.id).any (·.kind == "AsyncKeyword") &&
    (match t.node? n.parent with
     | some p =>
       p.kind == "CallExpression" &&
         (match t.children p.id with
          | callee :: _ =>
            callee.id != n.id && callee.kind == "PropertyAccessExpression" &&
              (match t.children callee.id with
               | [o, m] => inlineMethods.contains (t.nameOf m) && !protocolCall t p && !recvClassObj c o
               | _ => false)
          | [] => false)
     | none => false) &&
    !(descendants t n.id).any fun d =>
      isClosureT t d || (d.kind == "Identifier" && c.boxed.contains d.sym) || d.kind == "ThisKeyword" ||
      (d.kind == "CallExpression" && (match t.children d.id with
        | callee :: _ => callee.kind == "Identifier" && !knownCallee c callee
        | [] => false))

/-- These consumers observe the identity or kind of a function object without
invoking it, coercing it or forwarding it to another consumer. A declaration is
instantiated even if its body cannot be translated. No other use may rely on
identity alone. Transparent wrappers do not turn a call into an observation. -/
private def observesFunctionOnly (t : Tree) : Nat → NodeRec → Bool
  | 0, _ => false
  | fuel + 1, n =>
    match t.node? n.parent with
    | some p =>
      if p.kind == "ParenthesizedExpression" || wrapperKinds.contains p.kind then
        observesFunctionOnly t fuel p
      else if p.kind == "TypeOfExpression" then true
      else if p.kind == "BinaryExpression" then
        match t.children p.id with
        | [l, op, r] => (l.id == n.id || r.id == n.id) &&
            (op.kind == "EqualsEqualsEqualsToken" || op.kind == "ExclamationEqualsEqualsToken")
        | _ => false
      else false
    | none => false

/-- Resolve a value reference independently of callability. The effectful read
checks the module object and records any required body dependency. -/
def funRefDecl (c : Ctx) (n : NodeRec) : Option NodeRec :=
  if n.kind == "PropertyAccessExpression" then do
    -- Reading a namespace export as a value detaches it. Calling it
    -- directly is a Reference and must keep the namespace receiver.
    let p ← c.t.node? n.parent
    guard (!((p.kind == "CallExpression" || p.kind == "TaggedTemplateExpression") &&
      (c.t.childIds p.id)[0]? == some n.id))
    let (_, d) ← namespaceBinding? c [] n
    (directFunction? c d).filter c.t.hasBody
  else if n.kind != "Identifier" || n.sym == 0 then none
  else
    match c.t.node? n.parent with
    | some p =>
      let ks := c.t.children p.id
      let valuePos :=
        match p.kind with
        | "CallExpression" | "NewExpression" => (ks.head?.map (·.id)) != some n.id
        | "VariableDeclaration" | "PropertyAssignment" => (ks.drop 1).any (·.id == n.id)
        | "ReturnStatement" | "ArrayLiteralExpression" | "ConditionalExpression" | "TypeOfExpression"
        | "ExportAssignment" | "Decorator" | "ParenthesizedExpression"
        | "AsExpression" | "NonNullExpression" | "SatisfiesExpression" | "TypeAssertionExpression" => true
        | "PropertyAccessExpression" | "ElementAccessExpression" => (ks.head?.map (·.id)) == some n.id
        | "ArrowFunction" => ks.getLast?.any (·.id == n.id)
        | "BinaryExpression" => (match ks with | [_, op, r] => op.kind != "EqualsToken" || r.id == n.id | _ => false)
        | _ => false
      if !valuePos then none
      else
        match declOf c n with
        | some d => (directFunction? c d).filter c.t.hasBody
        | none => none
    | none => none

/-- Whether a cell's declaration precedes a piece (module, offset) in every entry evaluation order that
evaluates both (WG-6979 S2): the run's own entry order decides, and the global order alone does not. With no
entry orders recorded no precedence is taken, and the runtime `cellHas` check decides instead. -/
def declPrecedesAll (c : Ctx) (ci : JsClasses.CellInfo) (pk : Nat × Nat) : Bool :=
  match c.cls.evaluation with
  | some ix => !ix.orders.any (fun ord => ord.before pk.1 ci.file (pk.2 ≤ ci.start))
  | none => c.cls.entryOrd.all fun ord =>
      !(ord.contains ci.file && ord.contains pk.1) ||
        ord.findIdx (· == ci.file) < ord.findIdx (· == pk.1) ||
        (ord.findIdx (· == ci.file) == ord.findIdx (· == pk.1) && ci.start < pk.2)

/-- The name of a module cell that code may read before its declaration has run (the temporal dead zone): the identifier
names such a binding. A read directly in a piece that follows the declaration in every relevant entry order needs
no check; any other read of a TDZ cell is checked at run time (`tdzRead`), never silently `undefined`. -/
def tdzName (c : Ctx) (n : NodeRec) : Option String :=
  if n.kind != "Identifier" || n.sym == 0 then none
  else if c.boxed.lexical.contains n.sym then some (c.t.symName n.sym)
  else if c.cls.cells.isEmpty then none
  else (declOf c n).bind fun d => (c.cls.cellOf? d.id).bind fun ci =>
    if ci.tdz && !(c.pieceKey.any fun pk => declPrecedesAll c ci pk) then some ci.name else none

/-- Both `import { x }` and `import * as ns; ns.x` can expose the same uninitialized cell.
The namespace itself is not a runtime object on this path. -/
def checkedCellRef? (c : Ctx) (env : Env) (n : NodeRec) : Option NodeRec := do
  let x ← if n.kind == "Identifier" then some n else (namespaceBinding? c env n).map Prod.fst
  guard ((tdzName c x).isSome)
  let some (_, .cell) := lookupVar env x.sym | none
  return x

/-- The typed array constructors, by the element kind `TypeScriptPlugin.JsExotic` numbers them with. -/
def typedArrayNames : List String :=
  ["Int8Array", "Uint8Array", "Uint8ClampedArray", "Int16Array", "Uint16Array", "Int32Array", "Uint32Array", "Float32Array", "Float64Array"]

/-- The ambient (unshadowed by a program declaration) identifier `r` is one of `names`. -/
def ambientNamed (t : Tree) (r : NodeRec) (names : List String) : Bool :=
  r.kind == "Identifier" && r.sym != 0 && isAmbient t r && names.contains (t.symName r.sym)

/-- `new Proxy(..)`, `new ArrayBuffer(..)` or `new <TypedArray>(..)` of the ambient constructors (WG-6642): they allocate on the heap. -/
def builtinNewAny (t : Tree) (n : NodeRec) : Bool :=
  n.kind == "NewExpression" && (match valueKids t n.id with
    | callee :: _ => ambientNamed t callee (["Object", "Proxy", "ArrayBuffer"] ++ typedArrayNames)
    | [] => false)

/-- `Reflect.m(..)` and `ArrayBuffer.isView(..)` of the ambient objects (WG-6642): they read and write the heap and may run traps. -/
def builtinCallAny (t : Tree) (n : NodeRec) : Bool :=
  n.kind == "CallExpression" && (match t.children n.id with
    | callee :: args => callee.kind == "PropertyAccessExpression" && args.all (·.kind != "SpreadElement") && (match t.children callee.id with
        | [o, m] => ambientNamed t o ["Reflect"] || (ambientNamed t o ["ArrayBuffer"] && t.nameOf m == "isView")
        | _ => false)
    | _ => false)

/-- `x instanceof ArrayBuffer`. -/
def instanceOfBuffer (t : Tree) (n : NodeRec) : Bool :=
  n.kind == "BinaryExpression" && (match t.children n.id with
    | [_, op, r] => op.kind == "InstanceOfKeyword" && ambientNamed t r ["ArrayBuffer"]
    | _ => false)

/-- Whether a use of a tag's `strings` parameter keeps the template object (the array of cooked strings) apart from reads of
its length and elements: ECMA-262 GetTemplateObject makes one frozen array per site, so a tag that returns it, stores it,
compares it, passes it on or writes to it observes an identity (and a frozen state) the translation does not model. -/
def stringsUseKeeps (t : Tree) (x : NodeRec) : Bool :=
  match t.node? x.parent with
  | some pn =>
    if pn.kind == "PropertyAccessExpression" then
      match t.children pn.id with
      | [o, m] => !(o.id == x.id && ["length", "join", "map", "reduce", "forEach", "slice", "filter", "indexOf", "includes"].contains (t.nameOf m))
      | _ => true
    else if pn.kind == "ElementAccessExpression" then
      match t.children pn.id, t.node? pn.parent with
      | o :: _, some gp =>
        !(o.id == x.id) ||
          (match gp.kind with
           | "BinaryExpression" => (match t.children gp.id with | l :: op :: _ => l.id == pn.id && assignOps.contains op.kind | _ => true)
           | "PrefixUnaryExpression" | "PostfixUnaryExpression" | "DeleteExpression" => true
           | _ => false)
      | _, _ => true
    else true
  | none => true

/-- A tag whose `strings` parameter (the first) is used only for reads of its length and elements. -/
def tagLeaksStrings (t : Tree) (d : NodeRec) : Bool :=
  match (t.children d.id).filter (·.kind == "Parameter") with
  | p :: _ =>
    match (t.children p.id).find? (fun k => k.kind == "Identifier") with
    | some nm => (descendants t d.id).any fun x => x.kind == "Identifier" && x.sym == nm.sym && x.id != nm.id && stringsUseKeeps t x
    | none => true
  | [] => false

/-- The tag is `String.raw` (the ambient `String`, not shadowed). -/
def isStringRawTag (t : Tree) (env : Env) (tag : NodeRec) : Bool :=
  tag.kind == "PropertyAccessExpression" && (match t.children tag.id with
    | [o, m] => o.kind == "Identifier" && (lookupVar env o.sym).isNone && isAmbient t o && t.symName o.sym == "String" &&
        t.nameOf m == "raw"
    | _ => false)

/-- Converting a by-value result to live references is itself a checked
heap operation, even when the callee has no heap parameter. Both routing
and emission must agree about that completion boundary. -/
private def promoteCallResult (c : Ctx) (n : NodeRec) (ce : Callee) : Bool :=
  c.heap && !ce.heap && !ce.isAsync && c.t.mayBeObject n

def heapCallee (c : Ctx) (env : Env) (n : NodeRec) : Bool :=
  match valueKids c.t n.id with
  | callee :: _ =>
    callee.kind == "Identifier" && (lookupVar env callee.sym).isNone &&
      (directEntry? c callee).any (fun ce => ce.heap || promoteCallResult c n ce)
  | [] => false

/-- The built-in constructor, excluding shadowed names and project declarations. -/
def isPromiseNew (t : Tree) (env : Env) (n : NodeRec) : Bool :=
  n.kind == "NewExpression" && (match valueKids t n.id with
    | callee :: _ => isAmbient t callee && (lookupVar env callee.sym).isNone && t.symName callee.sym == "Promise"
    | [] => false)

/-- `Promise.resolve(...)` of the built-in `Promise` (WG-6752): a call that reads the heap (the `then` of an object), so it is
an effect of a function that threads the heap, translated through `callExpr` (`js.heap.promiseResolve`). -/
def isPromiseResolve (t : Tree) (env : Env) (n : NodeRec) : Bool :=
  n.kind == "CallExpression" &&
    match t.children n.id with
    | callee :: _ =>
      callee.kind == "PropertyAccessExpression" &&
        match t.children callee.id with
        | [o, m] => o.kind == "Identifier" && o.sym != 0 && (lookupVar env o.sym).isNone && isAmbient t o &&
            t.symName o.sym == "Promise" && t.nameOf m == "resolve"
        | _ => false
    | [] => false

/-- `Promise.reject(...)` of the built-in `Promise` (WG-6976): like `Promise.resolve`, a call in a
heap-threading function, sequenced through `callExpr`. -/
def isPromiseReject (t : Tree) (env : Env) (n : NodeRec) : Bool :=
  n.kind == "CallExpression" &&
    match t.children n.id with
    | callee :: _ =>
      callee.kind == "PropertyAccessExpression" &&
        match t.children callee.id with
        | [o, m] => o.kind == "Identifier" && o.sym != 0 && (lookupVar env o.sym).isNone && isAmbient t o &&
            t.symName o.sym == "Promise" && t.nameOf m == "reject"
        | _ => false
    | [] => false

/-- `Promise.all(...)` of the built-in `Promise`, with one argument (WG-6976). -/
def isPromiseAll (t : Tree) (env : Env) (n : NodeRec) : Bool :=
  n.kind == "CallExpression" &&
    match t.children n.id with
    | callee :: _ =>
      callee.kind == "PropertyAccessExpression" &&
        match t.children callee.id with
        | [o, m] => o.kind == "Identifier" && o.sym != 0 && (lookupVar env o.sym).isNone && isAmbient t o &&
            t.symName o.sym == "Promise" && t.nameOf m == "all"
        | _ => false
    | [] => false

/-- The method names of `Promise.prototype` modelled in `TypeScriptPlugin.JsPromise` (WG-6976). -/
def promiseMethodName (nm : String) : Bool := ["then", "catch", "finally"].contains nm

/-- Whether the checker types `o` as a native `Promise<...>`: the receiver a `then`/`catch`/`finally`
reaction belongs to, as opposed to a program class with a method of the same name. -/
def promiseTyped (c : Ctx) (o : NodeRec) : Bool :=
  let o := castFreeF 64 c.t o
  match c.t.typeOf? o with
  | some ty =>
    let txt := unitsStr ty.text
    (txt.startsWith "Promise<" || txt == "Promise") && !recvClassObj c o
  | none => false

/-- Whether the checker types `o` as an interface the program declares with a method signature named `key`:
a method call on such a receiver is the property's function value applied through the invoker, as a class
member's is, the interface being erased. -/
def ifaceMethod (c : Ctx) (o : NodeRec) (key : String) : Bool :=
  let o := castFreeF 64 c.t o
  match c.t.typeOf? o with
  | some ty =>
    let txt := unitsStr ty.text
    !txt.isEmpty && txt.all (fun ch => ch.isAlphanum || ch == '_') &&
      match c.t.indexes.semantics with
      | some ix => ix.get.hasMember "InterfaceDeclaration" txt "MethodSignature" key
      | none => c.t.nodes.any fun d => d.kind == "InterfaceDeclaration" &&
          (c.t.nameSym? d.id).map c.t.symName == some txt &&
          (descendants c.t d.id).any fun m => m.kind == "MethodSignature" &&
            (c.t.nameSym? m.id).map c.t.symName == some key
  | none => false

/-- A call of `then`, `catch` or `finally` on a receiver typed `Promise<...>` (WG-6976). -/
def promiseMethodCall (c : Ctx) (_env : Env) (n : NodeRec) : Bool :=
  n.kind == "CallExpression" &&
    match valueKids c.t n.id with
    | callee :: _ =>
      callee.kind == "PropertyAccessExpression" &&
        match c.t.children callee.id with
        | [o, m] => promiseMethodName (c.t.nameOf m) && promiseTyped c o
        | _ => false
    | [] => false

/-- The slot of an operand evaluated ahead of its node. -/
def preSlot (id : Nat) : Nat := 5000000 + id

def usesCalleeRef (t : Tree) (env : Env) (n callee : NodeRec) : Bool :=
  needsCalleeRef t n callee ||
    ((lookupVar env (preSlot callee.id)).isSome && (calleeMember? t callee).isSome)

/-- Only value-model conversions without a realm identity can use this
adapter. String is a live binding. Resolve it once as an ordinary argument
after method lookup, even if there will be no callback invocations. -/
def conversionFold (t : Tree) (env : Env) (key : String) (f : NodeRec) : Bool :=
  isAmbient t f && (lookupVar env f.sym).isNone &&
    ((key == "filter" && t.symName f.sym == "Boolean") ||
     (key == "map" && ["Number", "Boolean"].contains (t.symName f.sym)))

/-- A realm property can hold an effectful program callback without any
lexical assignment to the ambient symbol (for instance via Reflect.set).
Use the existing lifted transform when such a callback is possible. -/
def transformName (c : Ctx) (args : List NodeRec) (nm : String) : TM String := do
  if !c.pure && args.head?.any (fun a => (realmName? c.t (castFreeF 64 c.t a)).isSome) then
    modifyThe Reads (·.push .anyHostNode)
    if !c.reach.nodes.isEmpty then
      markHost
      return JsHost.liftedName nm
  hofName c args nm

/-- A heap fold must see the live source, including holes. Inline eligibility
only permits a value fold when the source is itself a value. -/
def heapFold (c : Ctx) (env : Env) (n : NodeRec) (key : String) : Bool :=
  c.heap && !c.pure && ["map", "filter", "forEach", "reduce"].contains key &&
    match valueKids c.t n.id with
    | _ :: cb :: _ => !conversionFold c.t env key cb
    | _ => false

/-- Whether a node is itself an effect on the heap that a plain expression cannot thread: `new` of a class, a call of a
method or of a function that threads the heap, a read of an accessor. -/
def isEffNode (c : Ctx) (env : Env) (n : NodeRec) : Bool :=
  let t := c.t
  match n.kind with
  | "ArrowFunction" | "FunctionExpression" => !inlineCb c n
  | "DeleteExpression" => true
  | "ThisKeyword" => (lookupVar env derivedCellSym).isSome && (lookupVar env thisSymV).isNone
  | "ArrayLiteralExpression" => (t.children n.id).any (·.kind == "SpreadElement")
  -- a tagged template of a heap-threading tag is a call: an operand of an expression is sequenced like one (WG-6641)
  | "TaggedTemplateExpression" => (valueKids t n.id).any fun tg => !(isStringRawTag t env tg)
  | "YieldExpression" => c.gen
  | "BinaryExpression" => (valueKids t n.id).any (fun x => x.kind == "InKeyword" || x.kind == "InstanceOfKeyword" ||
      (x.kind == "PlusToken" && !c.pure))
  | "RegularExpressionLiteral" => true
  | "Identifier" => (realmName? t n).isSome || JsHost.globalObject t n ||
    (funRefDecl c n).isSome || (tdzName c n).isSome
  | "NewExpression" =>
    builtinNewAny t n || isPromiseNew t env n ||
    match valueKids t n.id with
    | callee :: _ =>
      (realmCtor? c callee).isSome || (classOfIdent c env callee).isSome ||
        (callee.kind == "Identifier" && (lookupVar env callee.sym).isSome) ||
        (calleeMember? t callee).isSome ||
        (callee.kind == "Identifier" && (lookupVar env callee.sym).isNone && isAmbient t callee &&
          ["Set", "Map", "WeakSet", "WeakMap"].contains (t.symName callee.sym))
    | [] => false
  | "CallExpression" =>
    (valueKids t n.id).any (·.kind == "SpreadElement") || builtinCallAny t n || heapCallee c env n || isPromiseResolve t env n || isPromiseReject t env n || isPromiseAll t env n ||
    protocolCall t n || freshRegexHeapCall t n ||
    promiseMethodCall c env n ||
    match valueKids t n.id with
    | callee :: _ =>
      if callee.kind == "SuperKeyword" then true
      else if callee.kind == "Identifier" && (lookupVar env callee.sym).isSome then true
      else if (valueCallee? t callee).isSome || usesCalleeRef t env n callee then true
      else if isSymbolIdent c env callee || (realmCtor? c callee).isSome then true
      else if callee.kind == "PropertyAccessExpression" then
        match t.children callee.id with
        | [o, m] =>
          (isNamespaceRef c env o && (namespaceBinding? c env callee).any (fun (_, d) =>
            d.kind != "FunctionDeclaration" || (c.callees.get? d.id).any (·.heap))) ||
          o.kind == "SuperKeyword" || (classOfIdent c env o).isSome ||
            (isSymbolIdent c env o && t.nameOf m == "for") ||
            (iterMethodNames.contains (t.nameOf m) && iterTyped t o) ||
            ((collectionBrand c o).isSome && collMethods.contains (t.nameOf m)) ||
            (match memberKey? c m with | some k => (c.cls.hasMember .method k && (!builtinMethodNames.contains k || recvClassObj c o)) || ifaceMethod c o k | none => false) ||
            (t.nameOf m == "sort" && !recvClassObj c o) ||
            (["slice", "concat", "reverse", "splice", "push", "pop", "shift", "unshift"].contains (t.nameOf m) && recvIsArray c o) ||
            (heapFold c env n (t.nameOf m) && !recvClassObj c o) ||
            (["map", "filter", "forEach", "reduce", "find"].contains (t.nameOf m) && !recvClassObj c o &&
              (match (valueKids t n.id).drop 1 with
               | a :: _ => (a.kind == "Identifier" && (lookupVar env a.sym).isSome) ||
                   -- `xs.find(obj.method, obj)`: the predicate read is a heap call argument, sequenced like a function value
                   (t.nameOf m == "find" && a.kind == "PropertyAccessExpression" &&
                     (match t.children a.id with
                      | [_, pm] => (memberKey? c pm).any fun k => c.cls.hasMember .method k
                      | _ => false))
               | [] => false))
        | _ => false
      else false
    | [] => false
  | "PropertyAccessExpression" =>
    match t.children n.id with
    | [o, m] => (c.heap && !c.pure && o.kind == "Identifier" && (lookupVar env o.sym).isSome &&
        m.kind == "Identifier" && !(isHostNode c env n) &&
        !(t.nameOf m == "size" && (collKind c o).isSome) &&
        -- The callee reference is prepared by the enclosing call.
        !(t.node? n.parent).any (fun p => p.kind == "CallExpression" &&
          (t.childIds p.id)[0]? == some n.id)) ||
        t.nameOf m == "constructor" || (realmName? t o).isSome || regexReceiver t o || (funRefDecl c n).isSome ||
        (memberKey? c m).any fun k => c.cls.hasMember .getter k
    | _ => false
  | _ => false

/-- The links of an optional chain (ECMA-262 OptionalChain): an access, an element access, a call, or a `!` assertion that
continues the chain. -/
def chainLinkKinds : List String := ["PropertyAccessExpression", "ElementAccessExpression", "CallExpression", "NonNullExpression"]

/-- The innermost link of the chain below a node (the node itself included) that still has its `?.` token: the first one
the evaluation meets. The receiver of a link is its first child. A parenthesised expression ends the chain. -/
def innermostQF : Nat → Tree → NodeRec → Option NodeRec
  | 0, _, _ => none
  | fuel + 1, t, n =>
    if !chainLinkKinds.contains n.kind then none
    else
      match (t.children n.id).head? with
      | some r =>
        match innermostQF fuel t r with
        | some p => some p
        | none => if (t.children n.id).any (·.kind == "QuestionDotToken") then some n else none
      | none => none

def innermostQ (t : Tree) (n : NodeRec) : Option NodeRec := innermostQF t.nodes.size t n

/-- Kinds whose bodies do not run where they appear: a function value, a class, a method or an accessor. -/
def isFnLike (k : String) : Bool :=
  ["ArrowFunction", "FunctionExpression", "FunctionDeclaration", "ClassExpression", "ClassDeclaration",
   "MethodDeclaration", "Constructor", "GetAccessor", "SetAccessor"].contains k

/-- The descendants of a node that run as part of its evaluation: the body of a function value runs when it is called. -/
def evalDescF : Nat → Tree → Nat → List NodeRec
  | 0, _, _ => []
  | n + 1, t, id => (t.children id).flatMap fun c => if isFnLike c.kind then [] else c :: evalDescF n t c.id

def evalDescendants (t : Tree) (id : Nat) : List NodeRec := evalDescF t.nodes.size t id

/-- Whether a union member (its text) is known not to be `null` or `undefined`: a primitive or a literal, an array, a
function or an object type literal, or a type of the program that the checker gives an object or primitive kind. Any
other member, a type parameter among them, may be nullish. -/
def memberNonNullish (t : Tree) (m : String) : Bool :=
  ["number", "string", "boolean", "bigint", "symbol", "true", "false", "never", "object"].contains m ||
    m.startsWith "\"" || m.startsWith "{" || m.startsWith "(" || m.endsWith "[]" || m.startsWith "Array<" ||
    m.startsWith "ReadonlyArray<" || (m.front.isDigit || m.front == '-') ||
    t.nonNullishTypeText m

/-- Whether the checker's type of a value may be `null` or `undefined` at run time (a sound over-approximation): a type
parameter, an indexed or conditional type, `any` and `unknown` may be; a union may be when one of its members may be (a
member that is not known to be non-nullish, `memberNonNullish`, counts). -/
def typeMayBeNullish (t : Tree) (ty : TypeRec) : Bool :=
  if ty.flags &&& (1 ||| 2 ||| 16384 ||| 32768 ||| 65536 ||| 262144 ||| 8388608 ||| 16777216 ||| 33554432) != 0 then true
  else if ty.flags &&& 1048576 != 0 then
    ((unitsStr ty.text).splitOn " | ").any fun m =>
      ["null", "undefined", "void", "any", "unknown"].contains m || !memberNonNullish t m
  else false

/-- Whether a receiver may be nullish: the checker's type of the receiver decides, looking through parentheses. A non-null
assertion `x!` claims what the checker cannot prove, so the type of `x` decides. A detached method or function can
receive an undefined `this`. An untyped
receiver may be nullish. -/
def receiverNullableF : Nat → Tree → NodeRec → Bool
  | 0, _, _ => true
  | f + 1, t, n =>
    if n.kind == "ThisKeyword" then
      -- Ordinary functions and methods are callable detached. An arrow
      -- inherits the receiver of its nearest non-arrow enclosing function.
      ((enclosingFnsF (t.nodes.size + 1) t n.parent).find? (·.kind != "ArrowFunction")).any fun p =>
        p.kind == "FunctionDeclaration" || p.kind == "FunctionExpression" || p.kind == "MethodDeclaration"
    else if n.kind == "ParenthesizedExpression" || wrapperKinds.contains n.kind then
      -- a cast (`as`, `satisfies`, `!`) answers the value of its operand
      match operandKids t n with
      | e :: _ => receiverNullableF f t e
      | [] => true
    else match t.typeOf? n with
      | some ty => typeMayBeNullish t ty
      | none => true

/-- A property read `o.p` whose receiver may be nullish: reading it throws a TypeError, a thrown completion (D9). Optional
reads, and the members of namespaces, enums and ambient objects (translated without a read), are not. -/
def mayThrowRead (c : Ctx) (env : Env) (n : NodeRec) : Bool :=
  let t := c.t
  n.kind == "PropertyAccessExpression" &&
    (match t.children n.id with
     | [o, m] =>
       (lookupVar env (preSlot o.id)).isNone &&
       (memberKey? c m).any (fun k => !protoNames.contains k) &&
       !(o.kind == "Identifier" && (lookupVar env o.sym).isNone &&
          ((declOf c o).any (fun d => d.kind == "SourceFile" || d.kind == "EnumDeclaration") || isAmbient t o)) &&
       receiverNullableF (t.nodes.size + 1) t o
     | _ => false)

/-- A destructuring pattern of a source that may be nullish is refused: a destructuring read of `undefined` or `null` has
V8's destructuring message, which is not modelled (the pattern's reads are plain reads). -/
def nullishSource (c : Ctx) (src : NodeRec) (node : Nat) : TM Unit :=
  match c.t.typeOf? src with
  | some ty => if typeMayBeNullish c.t ty then refuse "js.refused.destructure-of-nullish" node else pure ()
  | none => pure ()

/-- A call that may answer a thrown completion: a call of a function of the program that may throw, or `reduce` on an
array (a TypeError on an empty array without an initial value). The caller checks the completion. -/
def mayThrowCall (c : Ctx) (env : Env) (n : NodeRec) : Bool :=
  let t := c.t
  n.kind == "CallExpression" &&
    (match valueKids t n.id with
     | callee :: args =>
       let calleeName : Option NodeRec :=
         if callee.kind == "Identifier" && (lookupVar env callee.sym).isNone then some callee
         else if callee.kind == "PropertyAccessExpression" then
           match t.children callee.id with
           | [_, m] => if m.kind == "Identifier" then some m else none
           | _ => none
         else none
       let direct : Option Callee := calleeName.bind (directEntry? c)
       match direct with
       | some ce => ce.throws
       | none =>
         -- the URI functions answer a thrown `URIError` for a malformed string (WG-6642)
         (callee.kind == "Identifier" && (lookupVar env callee.sym).isNone && isAmbient t callee && args.length == 1 &&
           ["encodeURI", "encodeURIComponent", "decodeURI", "decodeURIComponent"].contains (t.symName callee.sym)) ||
         (match t.children callee.id with
         | [o, m] =>
           callee.kind == "PropertyAccessExpression" && t.nameOf m == "reduce" && args.length == 1 &&
             (classOfIdent c env o).isNone
         | _ => false) ||
         -- `d.toISOString()` of a Date `d` throws a RangeError for an invalid date (WG-6978): recognised here, by the
         -- method name and the checker's type of the receiver, so a call nested in another expression (as a receiver,
         -- say) is sequenced with its thrown completion checked where it is, instead of refusing as `call-position`
         (match t.children callee.id with
         | [o, m] =>
           callee.kind == "PropertyAccessExpression" && t.nameOf m == "toISOString" && args.isEmpty &&
             recvIsDate c o
         | _ => false)
     | [] => false)

/-- Ambient conversion callbacks ignore the index and array. -/
def conversionCall (t : Tree) (env : Env) (n : NodeRec) : Bool :=
  match valueKids t n.id with
  | [callee, f] => callee.kind == "PropertyAccessExpression" &&
      (match t.children callee.id with
       | [_, m] => conversionFold t env (t.nameOf m) f
       | _ => false)
  | _ => false

/-- A call `a.findLast(f)` of an array (through its type-only wrappers): a pure library fold, not an effect. -/
def isArrayFindLast (c : Ctx) (n : NodeRec) : Bool :=
  let t := c.t
  n.kind == "CallExpression" &&
    (match valueKids t n.id with
     | callee :: [_] =>
       callee.kind == "PropertyAccessExpression" &&
         (match t.children callee.id with
          | [o, m] => t.nameOf m == "findLast" && recvIsArray c o
          | _ => false)
     | _ => false)

/-- A call `a.find(f[, thisArg])` of an array whose predicate is a closure translated inline: a pure library fold
(`js.lib.arrFind1`/`2`/`3`), read as a value where its receiver or operands are sequenced, not an effect of its own. -/
def isArrayFindPure (c : Ctx) (_env : Env) (n : NodeRec) : Bool :=
  let t := c.t
  n.kind == "CallExpression" &&
    (match valueKids t n.id with
     | callee :: f :: _ =>
       callee.kind == "PropertyAccessExpression" &&
         (match t.children callee.id with
          | [o, m] => t.nameOf m == "find" && recvIsArray c o && inlineCb c f
          | _ => false)
     | _ => false)

/-- An identifier bound to a local `const`/`let`/`var` whose initializer is an object literal. -/
def objLitBound (c : Ctx) (o : NodeRec) : Bool :=
  o.kind == "Identifier" && o.sym != 0 &&
    (declOf c o).any fun d => d.kind == "VariableDeclaration" &&
      (valueKids c.t d.id).any fun v =>
        v.kind == "ObjectLiteralExpression" ||
          -- a proxy (WG-6642): its reads and calls run traps, which only an effect position threads
          (builtinNewAny c.t v && (match valueKids c.t v.id with | callee :: _ => c.t.symName callee.sym == "Proxy" | [] => false))

/-- Resolve program methods uniformly when deciding how to sequence the operands
and when invoking the property. An imported variable resolves to its declaration. -/
def programMethod (c : Ctx) (o m : NodeRec) (key : String) : Bool :=
  (c.heap && (objLitBound c o || declaredObjectMethod c m) && !builtinMethodNames.contains key) ||
    ifaceMethod c o key || c.cls.hasMember .method key

/-- Whether `callEff` refuses a call by construction (its callee is not a method of the program, a listed array method,
a call of a function of the program that does not thread the heap, or a function value under `pure`). Such a call is
translated by `genCall` instead, which reads the call through `callExpr`; every other call keeps `callEff`. -/
def callEffRefuses (c : Ctx) (env : Env) (n : NodeRec) : Bool :=
  let t := c.t
  match valueKids t n.id with
  | callee :: _ =>
    if callee.kind == "SuperKeyword" then false
    else if callee.kind == "Identifier" && (lookupVar env callee.sym).isSome then c.pure
    else if (valueCallee? t callee).isSome || usesCalleeRef t env n callee then c.pure
    else if isSymbolIdent c env callee then false
    else if callee.kind == "PropertyAccessExpression" then
      match t.children callee.id with
      | [o, m] =>
        match memberKey? c m with
        | none => true
        | some key =>
          if o.kind == "SuperKeyword" || (classOfIdent c env o).isSome || isNamespaceRef c env o then false
          else if isSymbolIdent c env o && key == "for" then false
          else if iterMethodNames.contains key && iterTyped t o then false
          else if (collectionBrand c o).isSome && collMethods.contains key then false
          else if ["map", "filter", "reduce"].contains key && !recvClassObj c o then !heapFold c env n key
          -- `slice` of a string is the modelled string builtin (`methodCall`), not the heap array method `callEff`
          -- carries: routed there it sequenced a may-throw receiver through the heap path (`js.refused.internal-heap`
          -- in a function that threads no heap, WG-6978)
          else if key == "slice" && !recvIsArray c o then true
          else if ["map", "filter", "forEach", "reduce", "sort", "slice", "concat", "reverse", "splice", "findLast", "find"].contains key
              && !recvClassObj c o then false
          else if ["push", "pop", "shift", "unshift"].contains key && recvIsArray c o then false
          else if builtinMethodNames.contains key && !recvClassObj c o then true
          else !programMethod c o m key
      | _ => true
    else if callee.kind == "Identifier" then
      match directEntry? c callee with
      | some ce => !ce.heap || ce.host || c.pure
      | none => true
    else true
  | [] => true

/-- A call of a member of an ambient object (`Math.min`, `Number.isInteger`, `Date.parse`, ...): the pure builtin
models of `methodCall` carry it, so in an effect position it is sequenced by `genCall` (its operands evaluated in
order) rather than refused by `callEff`, which has no ambient-object model (WG-6979). -/
def ambientObjCall (c : Ctx) (env : Env) (n : NodeRec) : Bool :=
  match valueKids c.t n.id with
  | callee :: _ =>
    callee.kind == "PropertyAccessExpression" &&
      (match c.t.children callee.id with
       -- Registry operations on Symbol are heap operations. The pure
       -- ambient dispatch cannot preserve their identity across calls.
       | [o, _] => o.kind == "Identifier" && (lookupVar env o.sym).isNone && isAmbient c.t o &&
           !isSymbolIdent c env o
       | _ => false)
  | _ => false

/-- The operands of a node in source order, as `expr` reads them: a spread's element, a template's span expressions. -/
def operandNodes (t : Tree) (n : NodeRec) : List NodeRec :=
  if n.kind == "TemplateExpression" then (t.children n.id).flatMap fun sp => (t.children sp.id).take 1
  else if n.kind == "ObjectLiteralExpression" then
    -- the member values in source order (a computed key before its value, a spread's source)
    (valueKids t n.id).flatMap fun m =>
      match m.kind with
      | "PropertyAssignment" =>
        match valueKids t m.id with
        | [kk, v] => (if kk.kind == "ComputedPropertyName" then (t.children kk.id).take 1 else []) ++ [v]
        | _ => []
      | "SpreadAssignment" => valueKids t m.id
      | _ => []
  else (valueKids t n.id).flatMap fun a => if a.kind == "SpreadElement" then valueKids t a.id else [a]

/-- An element read `o[k]` whose receiver may be nullish (and is not a constant table or an enum, which are read without
the receiver): reading it throws a TypeError, as a property read does. -/
def mayThrowElem (c : Ctx) (env : Env) (n : NodeRec) : Bool :=
  let t := c.t
  n.kind == "ElementAccessExpression" &&
    (match valueKids t n.id with
     | [o, _] =>
       (lookupVar env (preSlot o.id)).isNone &&
       !(o.kind == "Identifier" && (lookupVar env o.sym).isNone &&
          ((declOf c o).any fun d =>
            d.kind == "EnumDeclaration" ||
              (d.kind == "VariableDeclaration" && (valueKids t d.id).any (·.kind == "ObjectLiteralExpression")))) &&
       receiverNullableF (t.nodes.size + 1) t o
     | _ => false)

/-- An arithmetic operator of a binary expression that may answer a thrown completion: a BigInt mixed with another value
(TypeError) or divided by zero (RangeError). Only the operators that the dynamic path (`js.lib.arithV`) answers. -/
def arithOpKinds : List String :=
  ["PlusToken", "MinusToken", "AsteriskToken", "SlashToken", "PercentToken", "AsteriskAsteriskToken"]

/-- Whether the checker gives a node a type that no BigInt value can have: a number, string, boolean, `null`, `undefined`,
`void` or `never` (not `any`, `unknown`, a type parameter, an object, a union or an intersection). A claim of the checker,
used only to skip the completion check of an arithmetic operator (`mayThrowArith`). -/
def cannotBeBigInt (t : Tree) (n : NodeRec) : Bool :=
  match t.typeOf? n with
  | some ty =>
    -- An indexed, conditional or substituted type can also instantiate to
    -- BigInt. Only a wholly known primitive mask licenses the shortcut.
    let known := 4 ||| 8 ||| 16 ||| 32 ||| 128 ||| 256 ||| 512 ||| 1024 ||| 16384 ||| 32768 ||| 65536 |||
      131072 ||| 134217728 ||| 268435456
    ty.flags != 0 && ty.flags &&& known == ty.flags
  | none => false

/-- A checker annotation or an erased assertion cannot rule out a BigInt
at run time. Even when both operands have static type number, division
and remainder check their actual values before the continuation. -/
def divisionOp (op : String) : Bool := op == "SlashToken" || op == "PercentToken"

def mayThrowArith (c : Ctx) (n : NodeRec) : Bool :=
  !c.pure && n.kind == "BinaryExpression" &&
    (match c.t.children n.id with
     | [l, op, r] =>
       if divisionOp op.kind then !(l.kind == "NumericLiteral" && r.kind == "NumericLiteral")
       else arithOpKinds.contains op.kind && !(cannotBeBigInt c.t l && cannotBeBigInt c.t r)
     | _ => false)


/-- A node that a plain expression cannot hold: it may answer a thrown completion, which must be checked where it is. -/
def mayThrowNode (c : Ctx) (env : Env) (n : NodeRec) : Bool :=
  mayThrowCall c env n || mayThrowRead c env n || mayThrowElem c env n || mayThrowArith c n ||
    (!c.pure && n.kind == "PrefixUnaryExpression" && unitAt c.t n 0 == some (UInt16.ofNat 43) &&
      unitAt c.t n 1 != some (UInt16.ofNat 43))

/-- `++` (`true`) or `--` (`false`) of a prefix or postfix operator node: `some true` for `++`, `some false` for `--`, and
`none` for any other operator. The prefix operator is the first unit (repeated); the postfix one is the last. -/
def incKind (t : Tree) (n : NodeRec) : Option Bool :=
  let unit43 := some (UInt16.ofNat 43)
  let unit45 := some (UInt16.ofNat 45)
  if n.kind == "PrefixUnaryExpression" then
    if unitAt t n 0 == unitAt t n 1 && unitAt t n 0 == unit43 then some true
    else if unitAt t n 0 == unitAt t n 1 && unitAt t n 0 == unit45 then some false
    else none
  else if n.kind == "PostfixUnaryExpression" then
    let opUnit : Option UInt16 := t.srcs[n.file - 1]?.bind fun src => src[n.stop - 1]?
    if opUnit == unit43 then some true else if opUnit == unit45 then some false else none
  else none

/-- An element read `o[k]` of a local bound to a proxy (see `objLitBound`): the `get` trap runs with the heap threaded. -/
def isProxyElemRead (c : Ctx) (n : NodeRec) : Bool :=
  n.kind == "ElementAccessExpression" && (match c.t.children n.id with
    | [o, _] => objLitBound c o
    | _ => false)

/-- A call `Object.m(a)` of the ambient `Object` with one plain argument, for one of the names `ns`. -/
def objStaticCall (c : Ctx) (ns : List String) (n : NodeRec) : Bool :=
  n.kind == "CallExpression" && (match c.t.children n.id with
    | callee :: [a] => callee.kind == "PropertyAccessExpression" && a.kind != "SpreadElement" && (match c.t.children callee.id with
        | [o, m] => isAmbient c.t o && c.t.symName o.sym == "Object" && ns.contains (c.t.nameOf m)
        | _ => false)
    | _ => false)

/-- An ambient Array.from is an allocating call even when its sole
argument is a primitive and there are no mutations in the caller. -/
def arrayFromCall (t : Tree) (n : NodeRec) : Bool :=
  n.kind == "CallExpression" && (match t.children n.id with
    | callee :: _ => callee.kind == "PropertyAccessExpression" && (match t.children callee.id with
        | [o, m] => isAmbient t o && t.symName o.sym == "Array" && t.nameOf m == "from"
        | _ => false)
    | _ => false)

/-- The `Object` statics that are sequenced as effects (see `objStaticEff`). -/
def objEffNames : List String := ["freeze", "fromEntries", "create", "hasOwn"]

/-- A call `Object.m(args)` of the ambient `Object` with any arguments, for one of the names `ns`. -/
def objStaticAny (c : Ctx) (ns : List String) (n : NodeRec) : Bool :=
  n.kind == "CallExpression" && (match c.t.children n.id with
    | callee :: args => callee.kind == "PropertyAccessExpression" && args.all (·.kind != "SpreadElement") && (match c.t.children callee.id with
        | [o, m] => isAmbient c.t o && c.t.symName o.sym == "Object" && ns.contains (c.t.nameOf m)
        | _ => false)
    | _ => false)

/-- A call `JSON.stringify(args)` or `JSON.parse(args)` of the ambient `JSON` (WG-6639): it allocates on the heap and may call
user functions (`toJSON`, a replacer, a reviver), so it is sequenced as an effect. -/
def jsonCallAny (c : Ctx) (n : NodeRec) : Bool :=
  n.kind == "CallExpression" && (match c.t.children n.id with
    | callee :: args => callee.kind == "PropertyAccessExpression" && args.all (·.kind != "SpreadElement") && (match c.t.children callee.id with
        | [o, m] => isAmbient c.t o && c.t.symName o.sym == "JSON" && ["stringify", "parse"].contains (c.t.nameOf m)
        | _ => false)
    | _ => false)

/-- A call `o.m(args)` of a method of an object literal bound to a local (see `objLitBound`). -/
def isObjMethodCall (c : Ctx) (n : NodeRec) : Bool :=
  n.kind == "CallExpression" && (match c.t.children n.id with
    | callee :: _ => callee.kind == "PropertyAccessExpression" && (match c.t.children callee.id with
        | [o, m] => (objLitBound c o || declaredObjectMethod c m) && !builtinMethodNames.contains (c.t.nameOf m)
        | _ => false)
    | [] => false)

/-- A read `o.m` of a member of an object literal bound to a local (see `objLitBound`). -/
def isObjPropRead (c : Ctx) (n : NodeRec) : Bool :=
  n.kind == "PropertyAccessExpression" && (match c.t.children n.id with
    | [o, _] => objLitBound c o
    | _ => false)

/-- A comma operator `a, b`. -/
def isCommaNode (t : Tree) (n : NodeRec) : Bool :=
  n.kind == "BinaryExpression" && (match t.children n.id with | [_, op, _] => op.kind == "CommaToken" | _ => false)

/-- An assignment expression (`=`, a compound or a logical assignment). -/
def isAssignNode (t : Tree) (n : NodeRec) : Bool :=
  n.kind == "BinaryExpression" && (valueKids t n.id).any fun x => assignOps.contains x.kind

/-- Whether an expression is an `await` through type-only wrappers and parentheses. -/
def awaitNodeF : Nat → Tree → Nat → Bool
  | 0, _, _ => false
  | f + 1, t, id =>
    match t.node? id with
    | some n =>
      if n.kind == "AwaitExpression" then true
      else if n.kind == "ParenthesizedExpression" || wrapperKinds.contains n.kind then
        match operandKids t n with
        | e :: _ => awaitNodeF f t e.id
        | [] => false
      else false
    | none => false

/-- The body of `needsEff` for a node that is not yet bound at its slot: an effect of a function that threads the heap, a node
that may throw (in any function; a function with none keeps its definition), an assignment, an `await`, a host access. -/
def needsEffNode (c : Ctx) (env : Env) (id : Nat) : Bool :=
  match c.t.node? id with
  | some n =>
    -- Share the exact child view of this expression, including optional
    -- chain edits. Only force a traversal if the earlier tests fail.
    let subtree := Thunk.mk fun _ => descendants c.t id
    let active := Thunk.mk fun _ => evalDescendants c.t id
    -- an assignment or an `await` among the subexpressions is an effect, sequenced in evaluation order (ECMA-262 13.15, 15.8);
    awaitNodeF 16 c.t id || isAssignNode c.t n || active.get.any (fun d => isAssignNode c.t d || d.kind == "AwaitExpression") ||
    (c.heap && (isEffNode c env n || subtree.get.any (isEffNode c env))) ||
      -- the comma operator sequences its left operand (an assignment or an increment) before its right one
      (isCommaNode c.t n || subtree.get.any (isCommaNode c.t)) ||
      -- a call of a method of an object literal is a heap call of a function value
      (c.heap && (isObjMethodCall c n || subtree.get.any (isObjMethodCall c))) ||
      -- `Object.freeze` changes the heap, so it is sequenced like an effect
      (c.heap && (objStaticAny c objEffNames n || subtree.get.any (objStaticAny c objEffNames))) ||
      (c.heap && (arrayFromCall c.t n || subtree.get.any (arrayFromCall c.t))) ||
      (c.heap && (jsonCallAny c n || subtree.get.any (jsonCallAny c))) ||
      -- a read of a member of an object literal may run one of its getters, which only an effect position invokes
      (c.heap && (isObjPropRead c n || subtree.get.any (isObjPropRead c))) ||
      (c.heap && (isProxyElemRead c n || subtree.get.any (isProxyElemRead c))) ||
      mayThrowNode c env n || active.get.any (mayThrowNode c env) ||
      -- an access across the host boundary is a request (WG-6643)
      isHostNode c env n || active.get.any (isHostNode c env) ||
      -- an increment or decrement rebinds a variable, so it is sequenced like an effect
      (incKind c.t n).isSome || active.get.any (fun d => (incKind c.t d).isSome)
  | none => false

/-- `needsEffNode` with the `?.` tokens below the node hidden: an optional chain tests its receiver at each `?.`, and the
node is classified as the accesses and calls it holds, which is what its translation (split at each `?.`) evaluates. -/
def needsEffNodeQ (c : Ctx) (env : Env) (id : Nat) : Bool :=
  let qs := (descendants c.t id).filter (·.kind == "QuestionDotToken")
  if qs.isEmpty then needsEffNode c env id
  else (c.heap && qs.any fun q => (c.t.node? q.parent).any fun p =>
          p.kind == "CallExpression" && (c.t.children p.id).head?.any fun r => (calleeMember? c.t r).isSome) ||
    needsEffNode { c with t := qs.foldl (fun t q => t.hideQDot q.parent) c.t } env id

/-- Whether an expression must be sequenced with its effects and thrown completions: a heap effect of a function that
threads the heap, or a node that may throw (in any function; a function with none keeps its definition). -/
def needsEff (c : Ctx) (env : Env) (id : Nat) : Bool :=
  match c.t.node? id with
  -- an operand already evaluated and bound at its slot has no effect left to sequence
  | some _ => if (lookupVar env (preSlot id)).isSome then false else needsEffNodeQ c env id
  | none => false

/-- The operands to bind ahead of their node, in order: every operand up to the last one that needs sequencing. An operand
evaluated after an effect must see its result, one evaluated before it must not (ECMA-262 evaluation order is left to
right), so the operands to the left of the last effect are bound too, not only the effectful ones. -/
def seqPrefix (c : Ctx) (env : Env) (ops : List NodeRec) : List NodeRec :=
  let last : Option Nat := (ops.zipIdx.filter fun (a, _) => needsEff c env a.id).map (·.2) |>.getLast?
  match last with
  | some i => ops.take (i + 1)
  | none => []

/-- The built-in error constructors. -/
def errCtorNames : List String := ["Error", "TypeError", "RangeError", "SyntaxError", "ReferenceError", "EvalError", "URIError"]

/-- Whether a node is the ambient built-in error constructor `Error`, `TypeError`, ... (not shadowed). -/
def isErrCtor (c : Ctx) (env : Env) (r : NodeRec) : Bool :=
  r.kind == "Identifier" && r.sym != 0 && (lookupVar env r.sym).isNone && isAmbient c.t r && errCtorNames.contains (c.t.symName r.sym)

/-- Whether a function body holds a function that makes host requests (WG-6643): it is made a closure on the heap and
called through the host-effecting invoker, so the function threads the heap. -/
def needsHeapHostCallback (c : Ctx) (id : Nat) : Bool :=
  (descendants c.t id).any fun n => c.reach.nodes.contains n.id && n.id != id

/-- Whether a function body touches a class: `new` of one, `this`, `super`, `instanceof` of one, or a property named like a
member of one. Such a function threads the heap. -/
def touchesClasses (c : Ctx) (id : Nat) : Bool :=
  c.cls.anyUsable && (descendants c.t id).any fun n =>
    match n.kind with
    | "NewExpression" =>
      match valueKids c.t n.id with
      | callee :: _ => (classOfIdent c [] callee).isSome
      | [] => false
    | "ThisKeyword" | "SuperKeyword" | "ClassDeclaration" => true
    | "PropertyAccessExpression" =>
      match c.t.children n.id with
      | [_, m] => (memberKey? c m).any fun k => c.cls.hasKey k
      | _ => false
    | "BinaryExpression" =>
      match c.t.children n.id with
      | [_, op, r] => op.kind == "InstanceOfKeyword" && (!isAmbient c.t r || (classOfIdent c [] r).isSome || isErrCtor c [] r || realmName? c.t r == some "Array")
      | _ => false
    | _ => false


/-! ## Expressions and statements -/

def strLitE (u : JsStr) : Expr := .lit (.bytes (JsNum.unitsLE u))

/-- Static host keys use their cooked UTF-16 units. Dynamic keys require
evaluation and ToPropertyKey and cannot be treated as identifier spellings. -/
def hostKey (c : Ctx) (access m : NodeRec) : TM Expr := do
  if access.kind == "ElementAccessExpression" then
    unless ["StringLiteral", "NoSubstitutionTemplateLiteral"].contains m.kind do
      refuse "js.refused.host-computed-key" m.id
    let some units := c.t.literal? m.id | refuse "js.refused.host-computed-key" m.id
    return strLitE units
  return strLitE (utf16Units (← keyOfName c m))


def asciiUnits (s : String) : JsStr := (s.toList.map fun ch => UInt16.ofNat ch.toNat).toArray

/-- A string of shape `str` or a value that must be one. -/
def asStr (e : Expr) (sh : Sh) (node : Nat) : TM Expr :=
  match sh with
  | .str => pure e
  | .val => pure (libApp1 "js.lib.unStr" e)
  | _ => refuse "js.refused.string-method-receiver" node

/-- The parse of a regular-expression literal argument: its refusal, by name, at the literal. -/
def patternOf (c : Ctx) (p : NodeRec) : TM JsRegex.Parsed :=
  match c.t.literal? p.id with
  | some u =>
    match JsRegex.parseLiteral (u.toList.map (·.toNat)) with
    | .ok r => if r.named then refuse "js.refused.regexp-named-result" p.id else pure r
    | .error e => refuse e p.id
  | none => refuse "js.refused.regexp-text" p.id

def allocateMatcher (rx : JsRegex.Parsed) (h : Expr) : Expr :=
  libAppN "js.regex.alloc" [rx.node.encode, boolLit rx.global, boolLit rx.sticky,
    intLit rx.groups, boolLit rx.multiline, boolLit rx.dotAll, strLitE rx.source, h]

/-- Evidence for an optional implementation, never a precondition of
Call or Construct. A spread before either position makes its index unknown.
Later arguments still run even when the first two are literal strings. -/
def compiledPattern (t : Tree) (args : List NodeRec) : Except String JsRegex.Parsed := do
  let literal (a : Option NodeRec) : Except String (List Nat) := do
    let some a := a | return []
    let a := castFreeF 64 t a
    unless ["StringLiteral", "NoSubstitutionTemplateLiteral"].contains a.kind do
      throw "js.refused.regexp-runtime-pattern"
    let some text := t.literal? a.id | throw "js.refused.regexp-text"
    return text.toList.map (·.toNat)
  let pat ← literal args.head?
  let flags ← literal args[1]?
  if flags.contains 47 then throw "js.refused.regexp-flags"
  let r ← JsRegex.parseLiteral ([47] ++ pat ++ [47] ++ flags)
  if r.named then throw "js.refused.regexp-named-result"
  return r

/-- A prepared invocation refers only to already evaluated values. The
ordinary new expression takes its target from the same slot as the callee.
Construct carries newTarget separately from the implementation identity. -/
inductive InvocationKind where
  | call (receiver invoker : Expr)
  | construct (newTarget : Expr) (path : Option String) (host : Bool)

structure PreparedInvocation where
  fn : Expr
  kind : InvocationKind
  argv : Expr
  heap : Expr

def PreparedInvocation.selected (p : PreparedInvocation) (id : Int) : Expr :=
  libApp2 "js.heap.sameValue" (refV (intLit id)) p.fn

def PreparedInvocation.general (p : PreparedInvocation) : Expr :=
  match p.kind with
  | .call recv inv => appChain inv [p.fn, recv, p.argv, p.heap]
  | .construct target path host =>
    let construct := libApp4 (if host then "js.heap.constructH" else "js.heap.construct")
      p.fn p.argv target p.heap
    match path with
    | none => construct
    | some name =>
      let msg := strLitE (utf16Units (name ++ " is not a constructor"))
      let err := throwV (errV (strLitE (asciiUnits "TypeError")) msg)
      .ite (libApp2 "js.heap.isConstructor" p.fn p.heap) construct
        (libApp2 "js.heap.materializeError" err p.heap)

/-- The guard inspects the *captured* callable. In particular a failed
literal analysis belongs inside the original RegExp implementation. -/
def PreparedInvocation.dispatch (p : PreparedInvocation) (t : Tree) (args : List NodeRec) : Expr :=
  let choose := match compiledPattern t args with
    | .ok rx => allocateMatcher rx p.heap
    | .error why => Expr.fail JsHeap.resTy why
  .ite (p.selected JsHeap.regexpCtorIndex) choose p.general

/-- The machine first evaluates only the identity predicate, retaining the
original environment and continuation for the chosen implementation. -/
theorem preparedDispatchStartsWithIdentity (P : Program) (p : PreparedInvocation)
    (t : Tree) (args : List NodeRec) (fuel : Nat) (env : List Value) (k : List Frame) :
    (Noema.run P (fuel + 1) (.eval (p.dispatch t args) env k)).1 =
      (Noema.run P fuel (.eval (p.selected JsHeap.regexpCtorIndex) env
        (.iteBranch env (match compiledPattern t args with
          | .ok rx => allocateMatcher rx p.heap
          | .error why => Expr.fail JsHeap.resTy why) p.general :: k))).1 := by
  rfl

/-- Prepare a constructor reference exactly once. The continuation includes
all argument effects and uses the saved value, even after a mutation. -/
def PreparedInvocation.capture (callee rest : Expr) : Expr := .letE callee rest

/-- The first machine transition evaluates the callee. The second equality
describes the resumption after *any* intervening callee evaluation yielding
a value. It makes no claim that evaluation must terminate successfully. -/
theorem preparedCaptureOrder (P : Program) (callee rest : Expr) (v : Value)
    (fuel : Nat) (env : List Value) (k : List Frame) :
    (Noema.run P (fuel + 1) (.eval (PreparedInvocation.capture callee rest) env k)).1 =
      (Noema.run P fuel (.eval callee env (.letBody env rest :: k))).1 ∧
    (Noema.run P (fuel + 1) (.ret v (.letBody env rest :: k))).1 =
      (Noema.run P fuel (.eval rest (v :: env) k)).1 := by
  exact ⟨rfl, rfl⟩

def fPosInf : Expr := f64 0x7FF0000000000000

def emptyArr : Expr := arrV (.prim (.arrEmpty valueTy) [])

/-- The result of a call. `needsCheck`: the caller must check it for a thrown completion. -/
structure CallRes where
  e : Expr
  sh : Sh
  needsCheck : Bool
  /-- The call answers a `js.Res` (a callee that threads the heap): the caller binds the value and the new heap. -/
  heapRes : Bool := false

/-- Whether a callback mentions a symbol the enclosing function assigns.
An initial `var` binding counts as a write for loop transport but is no reason
to reject a synchronous inline callback reading the initialized value. -/
def capturesMutable (c : Ctx) (env : Env) (id : Nat) : Bool :=
  (descendants c.t id).any fun n => n.kind == "Identifier" && c.muts.contains n.sym && (lookupVar env n.sym).isSome

/-- The depth limit of the translation of one function: every recursive call is on a smaller node or a later statement,
so a body of `n` nodes needs well under `8 n` nested calls; past it the translation refuses (`js.refused.depth`). -/
def fuelOf (t : Tree) : Nat := t.nodes.size * 8 + 64

abbrev Cont := Env → TM Expr

def deadK : Cont := fun _ => pure (.fail valueTy "js.refused.unreachable")

/-- The type of a function's result: a value, or a `js.Res` for a function that threads the heap. -/
def retTy (c : Ctx) : Ty := if c.heap then JsHeap.resTy else valueTy

/-- `deadK` at the result type of the function. -/
def deadKc (c : Ctx) : Cont := fun _ => pure (.fail (retTy c) "js.refused.unreachable")

/-- The heap variable of the environment (a function that threads the heap binds it under `heapSym`). -/
def heapVar (env : Env) : TM Expr :=
  match lookupVar env heapSym with
  | some (i, _) => pure (.var i)
  | none => refuse "js.refused.internal-heap" 0

/-- A function result `v`: the value, or the value with the heap that follows it for a function that threads the heap. -/
def finish (c : Ctx) (env : Env) (v : Expr) : TM Expr :=
  if c.heap then do pure (.con JsHeap.resId [] 0 [(if c.gen then libApp1 "js.heap.genRet" v else v), ← heapVar env]) else pure v

/-- The value bound to a symbol of the environment (a named refusal when it is not bound). -/
def slotE (env : Env) (sym : Nat) (node : Nat) : TM Expr :=
  match lookupVar env sym with
  | some (i, _) => pure (.var i)
  | none => refuse "js.refused.internal-slot" node

/-- Local classes carry their definition environment on a fresh constructor. -/
def classSym (t : Tree) (cls : JsClasses.ClassInfo) : Nat :=
  (t.nameSym? cls.node.id).getD 0

def classValue (c : Ctx) (env : Env) (cls : JsClasses.ClassInfo) : TM Expr := do
  if !cls.isLocal then return refV (intLit cls.classObjIdx)
  let some (i, .val) := lookupVar env (classSym c.t cls) | refuse "js.refused.class-environment" cls.node.id
  return .var i

def classArgs (c : Ctx) (env : Env) (cls : JsClasses.ClassInfo) : TM (List Expr) := do
  if cls.isLocal then return [← classValue c env cls]
  return []

def classProto (c : Ctx) (env : Env) (cls : JsClasses.ClassInfo) : TM Expr := do
  if !cls.isLocal then return refV (intLit cls.protoIdx)
  return libApp3 "js.heap.getV" (← classValue c env cls) (strLitE (asciiUnits "prototype")) (← heapVar env)

def classTarget (c : Ctx) (env : Env) (cls : JsClasses.ClassInfo) (isStatic : Bool) : TM Expr := do
  if isStatic then return libApp1 "js.classes.index" (← classValue c env cls)
  if !cls.isLocal then return intLit cls.protoIdx
  return libApp1 "js.classes.index" (← classProto c env cls)

def memberTag (m : JsClasses.Member) : Expr :=
  match m.kind with | .getter => intLit 1 | .setter => intLit 2 | _ => intLit 0

def installedMember (c : Ctx) (env : Env) (cls : JsClasses.ClassInfo) (m : JsClasses.Member) : TM Expr := do
  return libApp4 "js.classes.localFunction" (← classTarget c env cls m.isStatic)
    (JsClasses.strKey m.key).run (memberTag m) (← heapVar env)

/-- The declaration supplies the dependency and effect information. The
callee is the value read from the heap before the argument expressions. -/
def callInstalled (c : Ctx) (env : Env) (cls : JsClasses.ClassInfo) (m : JsClasses.Member)
    (recv pack fn : Expr) (args : List NodeRec) : TM Expr := do
  let some ce ← calleeR c m.node.id | refuseFrom "js.refused.callee-refused" m.node.id m.node.id
  if ce.defId != defId m.construct then refuse "js.refused.callee-refused" m.node.id
  if c.pure && ce.host then refuse "js.refused.callback-effect" m.node.id
  let inv ← if c.t.legacyDecorators == some true && cls.decNode.isSome then do
    if c.pure then refuse "js.refused.callback-effect" m.node.id
    markHost
    pure (Expr.ref "js.host.applyH" [])
  else invokerFor c (ce.host || !m.decorators.isEmpty)
  let prepared : PreparedInvocation := ⟨fn, .call recv inv, pack, ← heapVar env⟩
  return prepared.dispatch c.t args

/-- Capture names in a stable order. Only the decorators evaluate `this` in
the enclosing context. The field and method receivers belong to the class. -/
def classCaps (t : Tree) (cls : JsClasses.ClassInfo) : List Nat :=
  let lexical := (cls.allDecorators t).any (usesThis t)
  -- A type-only reference becomes a runtime dependency when the compiler
  -- serializes it as a constructor in design metadata.
  let extra := if t.metadata.isEmpty then [] else
    (cls.node :: cls.members.map (·.node)).flatMap fun n =>
      (t.metadata.getD n.id []).flatMap fun r => r.values.filterMap fun v => do
        let .classRef id := v | none
        let node ← t.node? id
        guard (id != cls.node.id && JsClasses.isLocalClass t node)
        t.nameSym? id
  let names := freeVarsOf t cls.node
  (if extra.isEmpty then names else (names ++ extra).eraseDups) ++ if lexical then [thisSymV] else []

/-- Open the defining class's closure, preserving a captured cell by reference. -/
def bindClassCaps (c : Ctx) (env : Env) (cls : JsClasses.ClassInfo) (k : Env → TM Expr)
    (lexicalThis : Bool := false) : TM Expr := do
  if !cls.isLocal then return ← k env
  let caps := classCaps c.t cls
  if caps.isEmpty then return ← k env
  let envId := 9600000 + cls.node.id
  let raw := libApp2 "js.heap.closureEnv" (libApp1 "js.classes.index" (← classValue c env cls)) (← heapVar env)
  let rec go (e : Env) (idx : Nat) : List Nat → TM Expr
    | [] => k e
    | s :: ss => do
      if s == thisSymV && !lexicalThis then return ← go e (idx + 1) ss
      let a ← slotE e envId cls.node.id
      let body ← go ((s, if c.boxed.contains s then Sh.cell else Sh.val) :: e) (idx + 1) ss
      return .letE (libApp2 "js.lib.idxGet" a (numV (f64 (JsClasses.f64Of idx)))) body
  return .letE raw (← go ((envId, Sh.val) :: env) 0 caps)

/-- The arguments of a call padded with `undefined` (or cut) to the callee's parameter count. -/
def padArgs (es : List Expr) (n : Nat) : List Expr :=
  es.take n ++ List.replicate (n - (es.take n).length) undefV

/-- A TypeScript explicit `this` parameter declares the receiver type. It is
erased from the JavaScript argument list, including for rest/default arguments. -/
def thisParameter (t : Tree) (p : NodeRec) : Bool :=
  p.kind == "Parameter" && (t.children p.id).head?.any fun nm =>
    (nm.kind == "Identifier" || nm.kind == "ThisKeyword") && t.srcText nm == "this"

def runtimeParams (t : Tree) (f : NodeRec) : List NodeRec :=
  (t.children f.id).filter fun p => p.kind == "Parameter" && !thisParameter t p

def paramCount (t : Tree) (f : NodeRec) : Nat := (runtimeParams t f).length

/-- Lifted closures and instance members already receive a dynamic receiver.
A declared function with its own receiver type needs the same calling convention. -/
def declarationReceiver (t : Tree) (f : NodeRec) : Bool :=
  f.kind == "FunctionDeclaration" && !t.closureFns.contains f.id &&
    (t.children f.id).any (thisParameter t)

def unboundId (key : String) : DefId := "js.unbound:" ++ key

/-- A modifier keyword of a parameter (a parameter property) or a member. -/
def isModifierKw (k : String) : Bool :=
  ["PublicKeyword", "PrivateKeyword", "ProtectedKeyword", "ReadonlyKeyword", "OverrideKeyword"].contains k

/-- Function.length excludes an erased this parameter and counts formals
before the first initializer or rest parameter. ES5 moves defaults into the
body, so those parameters still contribute to its emitted length. -/
def functionLength (t : Tree) (f : NodeRec) : Nat :=
  ((runtimeParams t f).takeWhile fun p =>
    let ks := valueKids t p.id
    !ks.any (·.kind == "DotDotDotToken") &&
      (!t.nativeDefaultParameters ||
        (ks.filter (fun n => n.kind != "Decorator" && !isModifierKw n.kind && !n.kind.endsWith "Token")).length == 1)).length

/-- The symbol the uses of a parameter have. A parameter property (`constructor(public base: number)`) is declared by one
name node but two symbols: the checker gives the name node the property, and the uses in the body the parameter. -/
def useSymOfParam (t : Tree) (p : NodeRec) (nm : NodeRec) : Nat :=
  if !(t.children p.id).any (fun x => isModifierKw x.kind) then nm.sym
  else
    let name := t.symName nm.sym
    match (descendants t p.parent).find? fun d =>
        d.kind == "Identifier" && d.sym != nm.sym && d.sym != 0 && t.symName d.sym == name &&
          (match t.symbol? d.sym with
           | some s => s.declFile == p.file && p.start ≤ s.declPos && s.declPos < p.stop
           | none => false) with
    | some d => d.sym
    | none => nm.sym

/-- One step of the initialisation of an instance: a parameter property or a field. -/
inductive FStep where
  | param (key : String) (sym : Nat)
  | field (key : String) (init : Option Nat)

def parameterSteps (t : Tree) (params : List NodeRec) : List FStep :=
  params.filterMap fun p => do
    guard ((t.children p.id).any (fun x => isModifierKw x.kind))
    let nm ← (t.children p.id).find? (·.kind == "Identifier")
    guard (nm.sym != 0)
    return FStep.param (t.symName nm.sym) (useSymOfParam t p nm)

/-- The heap is carried through every join point of a function that threads it. -/
def heapCarry (c : Ctx) : List Nat := if c.heap then [heapSym] else []

/-- `o.name` for an object already translated: a heap read (a reference's property, or a value's) for a function that
threads the heap, the value model's read otherwise. -/
def propGet (c : Ctx) (env : Env) (v key : Expr) : TM Expr :=
  if c.heap || c.readHeap then do pure (libApp3 "js.heap.getV" v key (← heapVar env)) else pure (libApp2 "js.lib.getProp" v key)

/-- Whether a name (or the leftmost name of `ns.X`) is imported from a source file of another program of the ingest
(`Tree.otherProgOf`, WG-6752), or carries the symbol of a declaration in such a file (its `ORIGIN`): what it names is translated in that program, which this one does not link to yet. -/
def fromOtherProgram (c : Ctx) (n : NodeRec) : Bool := Id.run do
  let mut x := n
  for _ in [0:16] do
    if x.kind == "PropertyAccessExpression" then
      match c.t.children x.id with
      | o :: _ => x := o
      | [] => return false
    else break
  if x.kind != "Identifier" || x.sym == 0 then return false
  let some s := c.t.symbol? x.sym | return false
  -- a symbol declared outside the exported files: another program's when its origin is a source file of the project
  -- (`file/<name>`, not a declaration file; a package is `pkg/`, the default library `lib/`)
  if s.declFile == 0 then
    return (c.t.origins.get? x.sym).any fun o => o.startsWith "file/" && !o.endsWith ".d.ts"
  let some d := (c.decls.get? (s.declFile, s.declPos)).bind c.t.node? | return false
  -- the alias (an import specifier, clause or namespace import) up to its import declaration
  let mut cur := d
  for _ in [0:6] do
    if c.t.otherProgOf.contains cur.id then return true
    match c.t.node? cur.parent with
    | some p => cur := p
    | none => return false
  return false

/-- `x instanceof C` for a class of the program: `OrdinaryHasInstance`, the prototype of `C` on the chain of `x`; for a
built-in error constructor, an error value of that name (or, for `Error`, an object whose chain holds `Error.prototype`). -/
def instanceOfE (c : Ctx) (env : Env) (le : Expr) (r : NodeRec) : TM (Expr × Sh) :=
  if ambientNamed c.t r ["Object", "Function"] then do
    let name := c.t.symName r.sym
    if !(c.heap || c.readHeap) || (lookupVar env r.sym).isSome ||
        !JsHost.stableIntrinsic c.hostB c.t r name then refuse "js.refused.instance-of" r.id
    let proto := if name == "Object" then JsHeap.objectProtoIndex else JsHeap.functionProtoIndex
    return (libApp3 "js.heap.intrinsicInstance" le (intLit proto) (← heapVar env), .bool)
  else if isErrCtor c env r then do
    let nm := strLitE (asciiUnits (c.t.symName r.sym))
    if c.heap then
      return (libAppN "js.heap.instanceOfErr" [le, nm, intLit (c.cls.errProto : Int), (← heapVar env)], .bool)
    else return (libApp2 "js.lib.errIs" le nm, .bool)
  else if fromOtherProgram c r then refuse "js.refused.class-in-other-program" r.id
  else if !c.heap then refuse "js.refused.instance-of" r.id
  else if ambientNamed c.t r ["WeakSet", "WeakMap"] && (lookupVar env r.sym).isNone then do
    let name := c.t.symName r.sym
    if !JsHost.stableIntrinsic c.hostB c.t r name then refuse "js.refused.weak-collection-intrinsic" r.id
    let proto := if name == "WeakSet" then JsHeap.weakSetProtoIndex else JsHeap.weakMapProtoIndex
    return (libApp3 "js.heap.collectionInstance" le (intLit proto) (← heapVar env), .bool)
  else if ambientNamed c.t r ["Set", "Map"] && (lookupVar env r.sym).isNone then do
    let proto := if c.t.symName r.sym == "Set" then JsHeap.setProtoIndex else JsHeap.mapProtoIndex
    return (libApp3 "js.heap.collectionInstance" le (intLit proto) (← heapVar env), .bool)
  else if ambientNamed c.t r ["ArrayBuffer"] then do
    return (libApp2 "js.typed.isBuffer" le (← heapVar env), .bool)
  else
    match classOfIdent c env r with
    | some cls => do
      let hv ← heapVar env
      return (libApp3 "js.heap.instanceOf" le (← classTarget c env cls false) hv, .bool)
    | none => refuse "js.refused.instance-of" r.id

/-- The object or array literal under wrappers (parentheses, `as`, `!`): the node that allocates. -/
def allocNodeF : Nat → Tree → Nat → Option NodeRec
  | 0, _, _ => none
  | f + 1, t, id =>
    match t.node? id with
    | some n =>
      if n.kind == "ObjectLiteralExpression" || n.kind == "ArrayLiteralExpression" then some n
      else if n.kind == "ParenthesizedExpression" || wrapperKinds.contains n.kind then
        match operandKids t n with
        | e :: _ => allocNodeF f t e.id
        | [] => none
      else none
    | none => none

def allocNode (t : Tree) (id : Nat) : Option NodeRec := allocNodeF 16 t id
/-- Whether an expression is a call that answers a fresh array value (`xs.map(f)`, `xs.filter(f)`, `xs.concat(..)`, ...). -/
def freshArrayCallF : Nat → Tree → Nat → Bool
  | 0, _, _ => false
  | f + 1, t, id =>
    match t.node? id with
    | some n =>
      if n.kind == "ParenthesizedExpression" || wrapperKinds.contains n.kind then
        match operandKids t n with
        | e :: _ => freshArrayCallF f t e.id
        | [] => false
      else if n.kind == "CallExpression" then
        match t.children id with
        | callee :: _ =>
          callee.kind == "PropertyAccessExpression" &&
            (match t.children callee.id with
             | [_, m] => ["map", "filter", "flat", "flatMap", "concat"].contains (t.nameOf m)
             | _ => false)
        | [] => false
      else false
    | none => false


/-- The `fn` chain of a join point and its description. The body is built in the environment of the parameters (each
followed by the closure's own slot). The first closure slot is `selfSym`, so a loop finds itself. -/
def mkJoin (c : Ctx) (env : Env) (selfSym : Nat) (carried : List Nat) (extras : List (Nat × Sh))
    (body : Join → Env → TM Expr) : TM (Expr × Join) := do
  let mut cps : List (Nat × Sh) := []
  for m in carried do
    match lookupVar env m with
    | some (_, sh) => cps := cps ++ [(m, sh)]
    | none => refuse "js.refused.internal-carried" 0
  let params0 := cps ++ extras
  let params := if params0.isEmpty then [((0 : Nat), Sh.val)] else params0
  let (envIn, _) := params.foldl (fun (acc : Env × Bool) (p : Nat × Sh) =>
    ((p.1, p.2) :: ((if acc.2 then selfSym else 0), Sh.val) :: acc.1, false)) (env, true)
  let j : Join := { sym := selfSym, carried := cps, extras := extras }
  let b ← body j envIn
  return (fnChain (params.map (·.2.ty)) c.eff (retTy c) b, j)

/-- A jump to a join point: the closure applied to the current values of the carried variables, then `extraArgs`. -/
def jumpTo (env : Env) (j : Join) (extraArgs : List Expr) (node : Nat) : TM Expr := do
  match lookupVar env j.sym with
  | none => refuse "js.refused.internal-join" node
  | some (fi, _) =>
    let mut args : List Expr := []
    for (m, sh) in j.carried do
      match lookupVar env m with
      | some (i, sh') => args := args ++ [← coerce (.var i) sh' sh node]
      | none => refuse "js.refused.internal-carried" node
    args := args ++ extraArgs
    if args.isEmpty then args := [undefV]
    return appChain (.var fi) args

/-- `break` out of the loop `l`: a `finally` block between the `break` and the loop runs first. -/
def leaveLoop (l : LoopCtx) (env : Env) (node : Nat) : TM Expr :=
  match l.brkK with
  | some f => f env
  | none => jumpTo env l.brk [] node

/-- The carried variables of a statement: the symbols it assigns that are bound in `env`. -/
def carriedOf (env : Env) (syms : List Nat) : List Nat :=
  (syms.filter fun s => (lookupVar env s).isSome).eraseDups

/-- Propagate a thrown completion (`marker` is the value, a `throw`) to the handler, or out of the function. -/
def throwPath (c : Ctx) (env : Env) (marker : Expr) (node : Nat) : TM Expr := do
  match c.catchT with
  | some j => jumpTo env j [libApp1 "js.lib.thrownVal" marker] node
  | none => finish c env marker

/-- `let r = raw; if r is a thrown completion then <propagate> else cont`. -/
def checkThen (c : Ctx) (env : Env) (raw : Expr) (node : Nat) (cont : Env → TM Expr) : TM Expr := do
  let env1 : Env := (0, Sh.val) :: env
  let thrown ← throwPath c env1 (.var 0) node
  let rest ← cont env1
  return .letE raw (.ite (libApp1 "js.lib.isThrown" (.var 0)) thrown rest)

/-- As `checkThen` for a call that answers a `js.Res`: the value is bound at index 0 and the heap that follows the call
shadows the heap of the environment. -/
def checkThenRes (c : Ctx) (env : Env) (raw : Expr) (node : Nat) (cont : Env → TM Expr) : TM Expr := do
  let envA : Env := (heapSym, Sh.heap) :: (0, Sh.val) :: env
  let envB : Env := (0, Sh.val) :: envA
  let thrown ← throwPath c envB (.var 0) node
  let rest ← cont envB
  return .case raw [.letE (.var 1) (.ite (libApp1 "js.lib.isThrown" (.var 0)) thrown rest)]

/-- Sequence the freshly produced result before saving it or invoking any
setter. A heap-threaded operation gives a new error its identity at this
point. A rethrow takes the existing reference through `throwPath`. -/
def checkArithmetic (c : Ctx) (env : Env) (raw : Expr) (node : Nat) (cont : Env → TM Expr) : TM Expr := do
  markThrows
  if c.heap then
    markHeap
    checkThenRes c env (libApp2 "js.heap.materializeError" raw (← heapVar env)) node cont
  else checkThen c env raw node cont


/-- GetValue for an update. The base and optional computed key have
already been evaluated once. A getter can change the heap or throw, and
a detached receiver can be undefined. Handle both before the RHS runs. -/
def withUpdateRead (c : Ctx) (env : Env) (o : NodeRec) (key : Option NodeRec)
    (name : String) (node : Nat) (k : Env → Expr → TM Expr) : TM Expr := do
  let base ← slotE env (preSlot o.id) node
  let hv ← heapVar env
  let prop ← match key with
    | none => pure (strLitE (asciiUnits name))
    | some m => do pure (libApp2 "js.heap.toKeyH" (← slotE env (preSlot m.id) node) hv)
  markHeap
  markThrows
  checkThenRes c env (libApp3 "js.heap.getVH" base prop hv) node fun e => k e (.var 0)

private def updateNumeric (v : Expr) : Expr :=
  .ite (libApp1 "js.lib.isBig" v) v (numV (libApp1 "js.lib.toNumber" v))

/-- Unary minus and bitwise complement preserve the BigInt domain. Complement
is -1 minus the argument for arbitrary precision two's-complement arithmetic. -/
private def unaryNumeric (v : Expr) (negate : Bool) : Expr :=
  let x := libApp1 "js.lib.toNumber" v
  .ite (libApp1 "js.lib.isBig" v)
    (libApp3 "js.lib.arithV" (intLit 1) (bigV (intLit (if negate then 0 else -1))) v)
    (numV (if negate then fNeg x else libApp1 "js.lib.bitNot" x))

private def stepNumeric (inc : Bool) (n : Expr) : Expr :=
  let one := Expr.ite (libApp1 "js.lib.isBig" n) (bigV (intLit 1)) (numV fOne)
  libApp3 "js.lib.arithV" (intLit (if inc then 0 else 1)) n one

/-- Run the class's evaluation pieces in order. Each takes the defining
constructor and heap. A failed piece prevents all subsequent effects. -/
def localClassPieces (c : Ctx) (cls : JsClasses.ClassInfo) (k : Env → TM Expr)
    (env : Env) : List NodeRec → TM Expr
  | [] => k env
  | p :: ps => do
    let some ce ← calleeR c p.id | refuseFrom "js.refused.class-initializer" p.id p.id
    if ce.host then markHost
    markThrows
    let raw := libApp2 ce.defId (← classValue c env cls) (← heapVar env)
    checkThenRes c env raw p.id fun env1 => localClassPieces c cls k env1 ps

/-- Execute a class declaration every time control reaches it. No constructor,
prototype, method, static field or decorator state is shared across evaluations. -/
def localClassK (c : Ctx) (env : Env) (cls : JsClasses.ClassInfo) (k : Env → TM Expr) : TM Expr := do
  if c.pure then refuse "js.refused.callback-effect" cls.node.id
  if let some (reason, loc) := cls.unsupported then refuse reason loc
  if !cls.usable then refuse "js.refused.class-declaration" cls.node.id
  let t := c.t
  let sym := classSym t cls
  if sym == 0 then refuse "js.refused.class-environment" cls.node.id
  if c.boxed.contains sym then refuse "js.refused.class-binding-write" cls.node.id
  let members := cls.members.filter fun m => m.kind != .field && m.kind != .block
  let staticPieces := cls.members.filterMap fun m =>
    if m.isStatic && (m.kind == .field || m.kind == .block) then some m.node else none
  let pieces := if t.legacyDecorators == some true then staticPieces ++ cls.decNode.toList
    else cls.decNode.toList ++ staticPieces
  let mut caps := emptyArr
  for s in classCaps t cls do
    let some (i, sh) := lookupVar env s | refuse "js.refused.class-capture" cls.node.id
    if c.boxed.contains s && sh != .cell then refuse "js.refused.closure-captures-pattern-binding" cls.node.id
    caps := libApp2 "js.lib.push" caps (toVal (.var i) sh)
  let (proto, base) ← match cls.super?.bind c.cls.get? with
    | some sup => do pure (← classProto c env sup, ← classValue c env sup)
    | none => pure (refV (intLit (if cls.extendsError then c.cls.errProto else JsHeap.objectProtoIndex)),
                    refV (intLit (if cls.extendsError || cls.hostBase.isSome then JsHeap.objectProtoIndex else JsHeap.functionProtoIndex)))
  let raw := libAppN "js.classes.localPair" [proto, base, f64 (JsClasses.f64Of cls.node.id), caps,
    strV (strLitE (utf16Units (t.symName sym))), f64 (JsClasses.f64Of ((cls.ctor.map (functionLength t)).getD 0)),
    ← heapVar env]
  markHeap
  let rec install (e : Env) : List JsClasses.Member → TM Expr
    | [] => localClassPieces c cls k e pieces
    | m :: ms => do
      let put := libAppN "js.classes.localMember" [← classValue c e cls, ← classTarget c e cls m.isStatic,
        (JsClasses.strKey m.key).run, memberTag m, f64 (JsClasses.f64Of m.node.id),
        strV (strLitE (utf16Units m.functionName)), f64 (JsClasses.f64Of (functionLength t m.node)),
        intLit (if JsClasses.ordinaryCallable t m.node then 1 else 0), ← heapVar e]
      return .letE put (← install ((heapSym, Sh.heap) :: e) ms)
  -- The pair allocator always returns success, with the constructor under the new heap.
  return .case raw [← install ((heapSym, Sh.heap) :: (sym, Sh.val) :: env) members]

/-- Consume a call exactly once. Both a plain checked value and a heap result can
throw. On success the continuation sees the returned value and the current heap. -/
def withCallResult (c : Ctx) (env : Env) (r : CallRes) (node : Nat)
    (k : Env → Expr → Sh → TM Expr) : TM Expr :=
  if r.heapRes then checkThenRes c env r.e node fun next => k next (.var 0) .val
  else if r.needsCheck then checkThen c env r.e node fun next => k next (.var 0) .val
  else k env r.e r.sh

/-- An await publishes the rest of the async body as a job. Capture its lexical
bindings now, but take the heap from the scheduler when the job actually runs.
The resumed completion can jump to a surrounding catch/finally join. -/
def suspendAwait (c : Ctx) (env : Env) (v : Expr) (node : Nat) (resume : Env → TM Expr) : TM Expr := do
  let envIn : Env := (heapSym, Sh.heap) :: (0, Sh.val) :: (0, Sh.val) :: (0, Sh.val) :: env
  let body ← checkThen c envIn (.var 2) node resume
  let kont := fnChain [valueTy, JsHeap.heapTy] c.eff JsHeap.resTy body
  let host := c.eff.contains hostEff
  let tag := if host then 22 else 21
  return libApp3 (if host then "js.heap.promiseSuspend.host" else "js.heap.promiseSuspend")
    v (.con valueId [] tag [kont]) (← heapVar env)

/-- The variable `sym`, bound to a value, moves into a fresh heap cell: it is rebound to the cell's reference. -/
def cellAlloc (c : Ctx) (env : Env) (sym : Nat) (node : Nat) (k : Cont) : TM Expr := do
  let v ← slotE env sym node
  let hv ← heapVar env
  markHeap
  checkThenRes c env (libApp2 "js.heap.newCell" v hv) node fun env1 => do
    let body ← k ((sym, Sh.cell) :: env1)
    return .letE (.var 0) body

/-- The thrown ReferenceError of a read or write of a binding in its temporal dead zone (V8's message). -/
def tdzError (nm : String) : Expr :=
  throwV (errV (strLitE (asciiUnits "ReferenceError")) (strLitE (asciiUnits ("Cannot access '" ++ nm ++ "' before initialization"))))

/-- Read a lexical or module binding that may be in its temporal dead zone. -/
def tdzRead (r hv : Expr) (nm : String) : Expr :=
  .ite (libApp2 "js.heap.cellHas" r hv) (libApp3 "js.heap.getV" r (strLitE (asciiUnits "v")) hv) (tdzError nm)

/-- The actual TDZ check runs before either the read or the thrown
completion. Both successors use the same saved environment. In particular,
a missing binding cannot evaluate a prototype lookup on the read path. -/
theorem tdzReadChecksBeforeLookup (P : Program) (r h : Expr) (nm : String)
    (initialized : Bool) (fuel : Nat) (env : List Value) (k : List Frame) :
    let lookup := libApp3 "js.heap.getV" r (strLitE (asciiUnits "v")) h
    let test := Frame.iteBranch env lookup (tdzError nm)
    (Noema.run P (fuel + 1) (.eval (tdzRead r h nm) env k)).1 =
      (Noema.run P fuel (.eval (libApp2 "js.heap.cellHas" r h) env (test :: k))).1 ∧
    (Noema.run P (fuel + 1) (.ret (.lit (.bool initialized)) (test :: k))).1 =
      (Noema.run P fuel (.eval (if initialized then lookup else tdzError nm) env k)).1 := by
  cases initialized <;> exact ⟨rfl, rfl⟩

/-- Reading the old value is a separate step of an update. The check must precede even the
right operand, since that operand could run a callback or otherwise change the same cell. -/
def withCellRead (c : Ctx) (env : Env) (x : NodeRec) (k : Env → Expr → TM Expr) : TM Expr := do
  if c.pure || !c.heap then refuse "js.refused.callback-effect" x.id
  let r ← slotE env x.sym x.id
  let hv ← heapVar env
  markHeap
  match tdzName c x with
  | some nm =>
    checkArithmetic c env (tdzRead r hv nm) x.id fun env1 => k env1 (.var 0)
  | none => k env (libApp3 "js.heap.getV" r (strLitE (asciiUnits "v")) hv)

/-- A live imported binding is not a local assignment target. Even for a reference shared
with the exporter, rebinding the import (or a module const) is distinct from mutating its object. -/
def checkCellTarget (c : Ctx) (x : NodeRec) : TM Unit := do
  if let some d := declOf c x then
    if (c.cls.cellOf? d.id).isSome then
      if (c.t.nameSym? d.id) != some x.sym || x.file != d.file then refuse "js.refused.module-mutation" x.id
      if (c.t.node? d.parent).any (fun dl => dl.flags % 4 == 2) then refuse "js.refused.const-assignment" x.id

/-- Write a value to the cell of a captured variable (`sym` holds its reference). -/
def cellWrite (c : Ctx) (env : Env) (sym : Nat) (valE : Expr) (node : Nat) (k : Cont) (tdz : Option String := none) : TM Expr := do
  let r ← slotE env sym node
  let hv ← heapVar env
  markHeap
  let put := libApp4 "js.heap.putV" r (strLitE (asciiUnits "v")) valE hv
  match tdz with
  | none => checkThenRes c env put node k
  | some nm =>
    -- a write to a binding whose declaration has not run is a ReferenceError
    markThrows
    checkThenRes c env (.ite (libApp2 "js.heap.cellHas" r hv) put
      (libApp2 "js.heap.materializeError" (tdzError nm) hv)) node k


/-- CreatePerIterationEnvironment (ECMA-262 14.7.4.4) for one captured, assigned loop variable: the binding's current value
moves into a fresh cell, and the variable is rebound to it. Closures made in the earlier iteration keep the old cell. -/
def perIterCopy (c : Ctx) (sym : Nat) (node : Nat) (env : Env) (k : Cont) : TM Expr := do
  if c.pure || !c.heap then refuse "js.refused.callback-effect" node
  else
    let r ← slotE env sym node
    let hv ← heapVar env
    let env' : Env := (sym, Sh.val) :: env
    return .letE (libApp3 "js.heap.getV" r (strLitE (asciiUnits "v")) hv) (← cellAlloc c env' sym node k)

/-- Copy captured loop bindings before the first test and before each increment. -/
def perIterAll (c : Ctx) (vars : List (Nat × Nat)) (next : Env → TM Expr) : Env → TM Expr :=
  match vars with
  | [] => next
  | (sym, node) :: rest => fun env => perIterCopy c sym node env (fun env' => perIterAll c rest next env')
/-! ### Mutable module bindings (WG-6636)

A module binding that is assigned, or an object it holds that is mutated, or whose initialiser needs the heap, is a cell of
the starting heap (`JsClasses.CellInfo`), allocated in module evaluation order. A function that names such a binding binds
the reference of its cell at entry, once per name (the importing module's alias symbol included), as a `Sh.cell`: every read,
write and update is then the one of a captured variable that is assigned. An import of the binding names the same cell, so
a module sees the reassignments of the module that exports it (live bindings, ECMA-262 16.2.1.6). -/

/-- A lexical const cannot be rebound. Only a subset of observations uses
just that binding. A direct call obtains its target from the cell, then
performs live heap dispatch *after* the arguments. It does not snapshot
the callable, the receiver, captured state or the result of the call.
Property operations, escaping values and assignments need the stronger
state proof. An assertion or a callable type is never evidence. -/
private def bindingObservation (t : Tree) (n : NodeRec) : Bool := Id.run do
  let some parent := t.node? n.parent | return false
  match parent.kind with
  | "TypeOfExpression" => return true
  | "CallExpression" =>
    return (t.children parent.id).head?.any (·.id == n.id) &&
      !(t.children parent.id).any (·.kind == "QuestionDotToken")
  | "BinaryExpression" =>
    let [_, op, _] := t.children parent.id | return false
    return op.kind == "EqualsEqualsEqualsToken" || op.kind == "ExclamationEqualsEqualsToken"
  | _ => return false

private def immutableBinding (t : Tree) (ci : JsClasses.CellInfo) : Bool := Id.run do
  let some d := t.node? ci.decl | return false
  if d.kind == "ExportAssignment" then return true
  let some dl := t.node? d.parent | return false
  return d.kind == "VariableDeclaration" && dl.kind == "VariableDeclarationList" &&
    dl.flags % 4 == 2 && (t.children d.id).head?.any (·.kind == "Identifier")

/-- One entry per symbol, in order of first appearance. A binding-only
access is permitted only when every use in this scope has that property.
Do not let the first identity check authorize a later property read. -/
def cellRefs (c : Ctx) (env : Env) (id : Nat) : List (NodeRec × JsClasses.CellInfo × Bool) := Id.run do
  if c.cls.cells.isEmpty then return []
  let nodes := (c.t.node? id).toList ++ descendants c.t id
  let mut refs : Array (NodeRec × JsClasses.CellInfo) := #[]
  let mut seen : Std.HashSet Nat := {}
  let mut contents : Std.HashSet Nat := {}
  for n in nodes do
    if n.kind != "Identifier" || n.sym == 0 || (lookupVar env n.sym).isSome then continue
    if !seen.contains n.sym then
      let some d := declOf c n | continue
      let some ci := c.cls.cellOf? d.id | continue
      seen := seen.insert n.sym
      refs := refs.push (n, ci)
    if !bindingObservation c.t n then contents := contents.insert n.sym
  return refs.toList.map fun (n, ci) => (n, ci, !contents.contains n.sym)

def cellUsable (c : Ctx) (reader : Nat) (ci : JsClasses.CellInfo) (bindingOnly := false) : Bool :=
  -- A primitive stored in an immutable lexical binding has neither a write
  -- path nor reachable mutable state. Its initialization must still translate,
  -- the heap read still observes the TDZ, and entry still runs every effect.
  c.cls.reaches reader ci.file && (!ci.hasInit || c.callees.contains ci.decl) &&
    (ci.fixedPrimitive || (bindingOnly && immutableBinding c.t ci) ||
      !c.cls.inits.any (blocksCell c reader ci))

/-- Whether a node names a module cell whose value is known. -/
def namesCell (c : Ctx) (id : Nat) : Bool := (cellRefs c [] id).any fun r => cellUsable c r.1.file r.2.1 r.2.2

def bindCellsGo (k : Env → TM Expr) : List (Nat × Nat) → Env → TM Expr
  | [], env => k env
  | (sym, idx) :: rest, env => do
    let body ← bindCellsGo k rest ((sym, Sh.cell) :: env)
    return .letE (refV (intLit (idx : Int))) body

/-- Bind the cells that a node names (see above). In a function not yet known to thread the heap the round only learns that
it does. A cell whose value is unknown (`cellUsable`) is not bound: its name is refused where it is used (`identExpr`), and a
constant table over a refused constant is still read from its literal. -/
def bindCells (c : Ctx) (env : Env) (id : Nat) (k : Env → TM Expr) : TM Expr := do
  let refs := (cellRefs c env id).filter fun r => cellUsable c r.1.file r.2.1 r.2.2
  if refs.isEmpty then k env
  else
    markHeap
    if !c.heap then k env
    else bindCellsGo k (refs.map fun r => (r.1.sym, r.2.1.idx)) env

/-- The statements of a body: a block's children, or the statement itself. -/
def stmtList (t : Tree) (s : NodeRec) : List NodeRec :=
  if s.kind == "Block" then t.children s.id else [s]

/-- The object holding the static fields of a class, when the identifier `n` of its declaration `d` is the receiver of an
access to one of them and every static initialiser of the class has been translated (an initialiser that is refused leaves
the value of its field unknown, so the access is refused). -/
def staticsRefOf (c : Ctx) (n d : NodeRec) : Option Expr := do
  let cls ← (c.cls.byNode? d.id).filter (·.usable)
  guard (cls.classObjIdx != 0)
  let p ← c.t.node? n.parent
  guard (p.kind == "PropertyAccessExpression")
  match c.t.children p.id with
  | [o, m] =>
    guard (o.id == n.id)
    let key ← memberKey? c m
    guard (cls.members.any fun x => x.isStatic && x.kind == .field && x.key == key)
    guard (cls.members.all fun x => !x.isStatic || (x.kind != .field && x.kind != .block) || (c.callees.get? x.node.id).isSome)
    pure (refV (intLit (cls.classObjIdx : Int)))
  | _ => none

def identExpr (c : Ctx) (env : Env) (n : NodeRec) : TM (Expr × Sh) := do
  let t := c.t
  match lookupVar env n.sym with
  | some (i, .cell) =>
    if c.pure || !c.heap then refuse "js.refused.callback-effect" n.id
    else if (tdzName c n).isSome then refuse "js.refused.module-tdz-read" n.id
    else return (libApp3 "js.heap.getV" (.var i) (strLitE (asciiUnits "v")) (← heapVar env), .val)
  | some (i, sh) => return (.var i, sh)
  | none =>
    let name := t.symName n.sym
    -- a constant handle of the host boundary (WG-6643); a host variable is read by a request (`hostEffE`)
    if let some h := hostConst? c env n then return (hostfnV (strLitE (utf16Units h)), .val) else
    if (hostGlobal? c env n).isSome then refuse "js.refused.host-access-position" n.id else
    if (hostImport? c env n).isSome then refuse "js.refused.host-module-namespace" n.id else
    match declOf c n with
    | some d =>
      if d.kind == "SourceFile" then refuse "js.refused.namespace-object" n.id
      else if d.kind == "ClassDeclaration" && c.cls.earlyClasses.contains d.id &&
          (t.node? n.parent).any (fun p => wrapperKinds.contains p.kind || p.kind == "ParenthesizedExpression" ||
            (p.kind == "PropertyAccessExpression" && (t.children p.id).getLast?.any (·.id == n.id))) then
        -- A refused class projection must not re-enter via generic property dispatch.
        refuse "js.refused.class-tdz" n.id
      else match c.consts.get? d.id with
      | some ci => return (.ref ci.defId [], ci.sh)
      | none =>
        if d.kind == "FunctionDeclaration" then refuse "js.refused.function-value" n.id
        else if d.kind == "ClassDeclaration" && (staticsRefOf c n d).isSome then
          match staticsRefOf c n d with
          | some e => return (e, .val)
          | none => refuse "js.refused.module-binding" n.id
        else if d.kind == "ClassDeclaration" && ((c.cls.byNode? d.id).any fun ci => ci.usable && ci.classObjIdx != 0) then
          -- the class as a value (WG-6643: given to the host, which may construct it): its constructor object
          match c.cls.byNode? d.id with
          | some ci =>
            -- a reference: the function threads the heap
            markHeap
            return (.con valueId [] 13 [intLit ci.classObjIdx], .val)
          | none => refuse "js.refused.module-binding" n.id
        else match c.cls.cellOf? d.id with
          | some ci =>
            -- a module cell whose value is unknown: its initialiser is refused, or a refused piece of module evaluation may
            -- have changed it
            refuseCell c n ci
          | none => refuse "js.refused.module-binding" n.id
    | none =>
      if let some nm := unresolvedImport c n then refuse nm n.id
      else if name == "undefined" then return (undefV, .val)
      else if name == "NaN" then return (fNaN, .num)
      else if name == "Infinity" then return (fPosInf, .num)
      else refuse "js.refused.free-identifier" n.id

/-- A binary operator on translated operands. -/
def binary (op : String) (le : Expr) (lsh : Sh) (re : Expr) (rsh : Sh) (id : Nat) : TM (Expr × Sh) := do
  -- an operator on a dynamic operand: the value operation `js.lib.arithV` (op 0 `+`, 1 `-`, 2 `*`, 3 `/`, 4 `%`, 5 `**`)
  let dyn (code : Int) : TM (Expr × Sh) :=
    pure (libApp3 "js.lib.arithV" (intLit code) (toVal le lsh) (toVal re rsh), .val)
  let arith (o : FloatOp) : TM (Expr × Sh) := do
    let a ← toNum le lsh id
    let b ← toNum re rsh id
    return (fBin o a b, .num)
  -- `<` and `<=` on two numbers (or booleans) compare binary64 values; any other pair is `IsLessThan` on the values
  -- (strings by code units, others by `ToNumber`), `JsCompare`; `>` and `>=` swap the operands.
  let cmp (cm : NumCmp) (fn : String) (swap : Bool) : TM (Expr × Sh) := do
    if (lsh == .num || lsh == .bool) && (rsh == .num || rsh == .bool) then
      let a ← toNum le lsh id
      let b ← toNum re rsh id
      -- `a > b` is `b < a` (the swap is the operand order of the binary64 comparison, not of the result)
      return (if swap then fCmp cm b a else fCmp cm a b, .bool)
    else
      let a := toVal le lsh
      let b := toVal re rsh
      return (libApp2 fn (if swap then b else a) (if swap then a else b), .bool)
  let isNullLit (e : Expr) : Bool := e == nullV || e == undefV
  let bitwise (fn : String) : TM (Expr × Sh) := do
    return (libApp2 fn (← toNum le lsh id) (← toNum re rsh id), .num)
  match op with
  | "PlusToken" =>
    if lsh == .str || rsh == .str then
      return (.prim .bytesConcat [toStrOf le lsh, toStrOf re rsh], .str)
    else if (lsh == .num || lsh == .bool) && (rsh == .num || rsh == .bool) then
      return (fBin .add (← toNum le lsh id) (← toNum re rsh id), .num)
    else return (libApp2 "js.lib.plusV" (toVal le lsh) (toVal re rsh), .val)
  | "MinusToken" => if lsh == .val || rsh == .val then dyn 1 else arith .sub
  | "AsteriskToken" => if lsh == .val || rsh == .val then dyn 2 else arith .mul
  | "AsteriskAsteriskToken" => dyn 5
  | "SlashToken" => if lsh == .val || rsh == .val then dyn 3 else arith .div
  | "PercentToken" =>
    if lsh == .val || rsh == .val then dyn 4
    else return (libApp2 "js.lib.fmod" (← toNum le lsh id) (← toNum re rsh id), .num)
  | "LessThanToken" => cmp .lt "js.lib.ltV" false
  | "LessThanEqualsToken" => cmp .le "js.lib.leV" false
  | "GreaterThanToken" => cmp .lt "js.lib.ltV" true
  | "GreaterThanEqualsToken" => cmp .le "js.lib.leV" true
  | "EqualsEqualsEqualsToken" | "ExclamationEqualsEqualsToken" =>
    let neg := op == "ExclamationEqualsEqualsToken"
    let eq : Expr :=
      if lsh == .num && rsh == .num then fCmp .eq le re
      else if lsh == .bool && rsh == .bool then .prim .boolEq [le, re]
      else if lsh == .str && rsh == .str then libApp2 "js.lib.bytesEq" le re
      else if (lsh != .val && rsh != .val) && lsh != rsh then boolLit false
      else libApp2 "js.lib.seq" (toVal le lsh) (toVal re rsh)
    return (if neg then boolNot eq else eq, .bool)
  | "EqualsEqualsToken" | "ExclamationEqualsToken" =>
    -- only `x == null` and `x != null` (the nullish test) have a rule here
    let neg := op == "ExclamationEqualsToken"
    if isNullLit re || isNullLit le then
      let v := if isNullLit re then toVal le lsh else toVal re rsh
      let e := libApp1 "js.lib.isNullish" v
      return (if neg then boolNot e else e, .bool)
    else
      -- IsLooselyEqual on the two values (`js.lib.looseEq`); two numbers or two strings compare directly
      let eq : Expr :=
        if lsh == .num && rsh == .num then fCmp .eq le re
        else if lsh == .str && rsh == .str then libApp2 "js.lib.bytesEq" le re
        else libApp2 "js.lib.looseEq" (toVal le lsh) (toVal re rsh)
      return (if neg then boolNot eq else eq, .bool)
  -- the bitwise operators act on `ToInt32` / `ToUint32` of the two `ToNumber`s (`TypeScriptPlugin.JsBitwise`)
  | "AmpersandToken" => bitwise "js.lib.bitAnd"
  | "BarToken" => bitwise "js.lib.bitOr"
  | "CaretToken" => bitwise "js.lib.bitXor"
  | "LessThanLessThanToken" => bitwise "js.lib.shl"
  | "GreaterThanGreaterThanToken" => bitwise "js.lib.sar"
  | "GreaterThanGreaterThanGreaterThanToken" => bitwise "js.lib.shr"
  | "EqualsToken" => refuse "js.refused.assignment" id
  | _ => refuse "js.refused.binary-operator" id


/-- Named functions and the inferred names of function expressions in
bindings or literal properties. Ordinary member assignments do not infer a
name. Accessor functions expose their get/set prefix. -/
private def functionName (t : Tree) (n : NodeRec) : String := Id.run do
  if isObjMember t n then
    let nm := JsClasses.memberDName t n
    return match n.kind with | "GetAccessor" => "get " ++ nm | "SetAccessor" => "set " ++ nm | _ => nm
  if n.kind == "FunctionDeclaration" || n.kind == "FunctionExpression" then
    if let some nm := t.childOfKind? n.id "Identifier" then return t.nameOf nm
  let some p := t.node? n.parent | return ""
  if p.kind == "VariableDeclaration" || p.kind == "BindingElement" then
    if let some nm := t.childOfKind? p.id "Identifier" then return t.nameOf nm
  if p.kind == "PropertyAssignment" || p.kind == "PropertyDeclaration" then return JsClasses.memberDName t p
  if p.kind == "BinaryExpression" then
    if let [lhs, op, rhs] := t.children p.id then
      if lhs.kind == "Identifier" && op.kind == "EqualsToken" && rhs.id == n.id then return t.nameOf lhs
  return ""

private def allocFunction (t : Tree) (n : NodeRec) (caps h : Expr) : Expr :=
  let kind : Int := if !JsClasses.ordinaryCallable t n then 0
    else if n.kind == "FunctionDeclaration" || n.kind == "FunctionExpression" then 2 else 1
  libAppN "js.classes.allocFunction" [f64 (JsClasses.f64Of n.id), caps,
    strV (strLitE (utf16Units (functionName t n))), f64 (JsClasses.f64Of (functionLength t n)), intLit kind, h]

/-- A closure (an arrow function or a function expression) as a value: a function object on the heap holding the number of
its definition (`closure:<node>`, lifted by the census) and the values it captured. A captured variable that is assigned
is held in a cell, and the closure holds the cell's reference. -/
def closureEff (c : Ctx) (env : Env) (n : NodeRec) (dest : Nat) (k : Env → TM Expr) : TM Expr := do
  let t := c.t
  let kids := t.children n.id
  if kids.any (·.kind == "AsteriskToken") then refuse "js.refused.generator" n.id
  if c.pure then refuse "js.refused.callback-effect" n.id
  if n.kind == "FunctionDeclaration" then
    modifyThe Reads (·.push (.callee n.id))
    unless c.closureBody n.id do refuseFrom "js.refused.callee-refused" n.id n.id
  let mut items : List Expr := []
  for s in capsOf t n do
    match lookupVar env s with
    | some (i, sh) =>
      if c.boxed.contains s && sh != .cell then refuse "js.refused.closure-captures-pattern-binding" n.id
      items := items ++ [toVal (.var i) sh]
    | none => refuse "js.refused.closure-capture" n.id
  let envArr := items.foldl (fun acc a => libApp2 "js.lib.push" acc a) emptyArr
  let hv ← heapVar env
  markHeap
  let raw := allocFunction t n envArr hv
  checkThenRes c env raw n.id fun envB => do
    let body ← k ((dest, Sh.val) :: envB)
    return .letE (.var 0) body

/-- Instantiate declarations referenced before their statement once per activation.
An early closure may capture a local only if its location already exists. -/
private def hoistFunctions (c : Ctx) (block : NodeRec) (env : Env) (k : Cont) : TM Expr :=
  let t := c.t
  let rec go (e : Env) : List NodeRec → TM Expr
    | [] => k e
    | d :: rest => do
      unless t.closureFns.contains d.id do return ← go e rest
      let some sym := t.nameSym? d.id | refuse "js.refused.function-declaration" d.id
      unless t.identBefore sym d.file d.start do return ← go e rest
      if (lookupVar e sym).isSome || c.boxed.contains sym then
        refuse "js.refused.function-declaration" d.id
      for s in capsOf t d do
        if (t.symbol? s).any (fun decl => insideNode block (decl.declFile, decl.declPos)) then
          -- A var location is already initialized to undefined at entry.
          -- Lexical bindings are still in their temporal dead zone.
          unless (c.boxed.lexical.contains s || (t.symbol? s).any (fun decl => decl.flags &&& 1 != 0)) &&
              (lookupVar e s).any (fun p => p.2 == .cell) do
            refuse "js.refused.closure-capture" d.id
      closureEff c e d sym fun e' => go e' rest
  go env (t.children block.id)

/-- A captured lexical binding has an identity at block entry.
An empty own-slot set represents the TDZ, including after an abrupt
initializer that leaked a callback. A null prototype keeps initialization
independent of user-defined Object.prototype.v descriptors. -/
def reserveLexical (c : Ctx) (env : Env) (decl : NodeRec) (sym : Nat) (k : Cont) : TM Expr := do
  let t := c.t
  if (lookupVar env sym).isSome then refuse "js.refused.lexical-redeclaration" decl.id
  let some owner := (enclosingFnsF 256 t decl.parent).head? | refuse "js.refused.closure-capture" decl.id
  if (t.node? decl.parent).any (fun ds => ds.flags % 4 == 2) && mayWriteBinding t owner.id sym then
    refuse "js.refused.const-assignment" decl.id
  markHeap
  checkThenRes c env (libApp2 "js.heap.newObject" nullV (← heapVar env)) decl.id fun env1 => do
    let body ← k ((sym, Sh.cell) :: env1)
    return .letE (.var 0) body

/-- Instantiate locations without evaluating any declaration. A single
declaration list may contain several mutually referring initializers. -/
private def reserveDeclarations (c : Ctx) (env : Env) (ds : List NodeRec) (k : Cont) : TM Expr :=
  let rec go (e : Env) : List NodeRec → TM Expr
    | [] => k e
    | d :: rest =>
      match valueKids c.t d.id with
      | nm :: _ =>
        if nm.kind == "Identifier" && c.boxed.lexical.contains nm.sym then
          reserveLexical c e d nm.sym (fun e' => go e' rest)
        else go e rest
      | [] => go e rest
  go env ds

/-- Enter only the immediate lexical scope. Nested blocks instantiate
their own declarations when control enters them. Statement tails have
already passed through this operation. -/
private def enterBlock (c : Ctx) (env : Env) (ss : List NodeRec) (k : Cont) : TM Expr := do
  let some first := ss.head? | return ← k env
  let some block := c.t.node? first.parent | return ← k env
  unless block.kind == "Block" do return ← k env
  let ds := if c.boxed.lexical.isEmpty then [] else ss.flatMap fun s =>
    if s.kind != "VariableStatement" then [] else
    match valueKids c.t s.id with
    | [dl] => if dl.flags % 4 != 0 then valueKids c.t dl.id else []
    | _ => []
  reserveDeclarations c env ds fun e => hoistFunctions c block e k

/-- The iterators `syms` of the enclosing protocol loops closed in order (`IteratorClose` of a normal completion), then `k`. -/
def closeAll (c : Ctx) (env : Env) (syms : List Nat) (node : Nat) (k : Env → TM Expr) : TM Expr :=
  match syms with
  | [] => k env
  | s :: rest => do
    let some (i, _) := lookupVar env s | refuse "js.refused.internal-carried" node
    let hv ← heapVar env
    markHeap
    markThrows
    checkThenRes c env (libApp3 "js.heap.itClose" (.var i) (boolLit false) hv) node fun envC => closeAll c envC rest node k

/-- A `return` whose value is bound at `retSym`: the iterators of the protocol loops inside the innermost `try` with a `finally`
are closed, then that block runs (`retHook`), or, outside such a statement, all the iterators are closed and the function
answers. -/
def retFinish (c : Ctx) (env : Env) (retSym node : Nat) : TM Expr :=
  match c.retHook with
  | none => closeAll c env c.closers node fun env2 => do finish c env2 (← slotE env2 retSym node)
  | some (depth, h) => closeAll c env (c.closers.take (c.closers.length - depth)) node fun env2 => h env2 retSym node

/-- The value bound at `srcSym` (an iterable) read through the iteration protocol into the array value the pattern `pat`
takes its elements from: all the values when the pattern has a rest element, otherwise as many as it has positions (the
iterator is then closed unless it is done). The variable is rebound to the array. -/
def iterToArr (c : Ctx) (env : Env) (srcSym : Nat) (pat : NodeRec) (node : Nat) (k : Cont) : TM Expr := do
  let some (si, _) := lookupVar env srcSym | refuse "js.refused.internal-pattern" node
  let hv ← heapVar env
  markHeap
  markThrows
  let elems := (c.t.children pat.id).filter fun x => x.kind == "BindingElement" || x.kind == "OmittedExpression"
  let hasRest := elems.any fun e => (c.t.children e.id).any (·.kind == "DotDotDotToken")
  checkThenRes c env (libApp2 "js.heap.itOpen" (.var si) hv) node fun envA => do
    let hvA ← heapVar envA
    let take : Expr :=
      if hasRest then libApp2 "js.heap.itCollect" (.var 0) hvA
      else libApp3 "js.heap.itTake" (.var 0) (intLit (elems.length : Int)) hvA
    checkThenRes c envA take node fun envB => do
      let body ← k ((srcSym, Sh.val) :: envB)
      return .letE (.var 0) body

/-- The body of a `catch` clause of a generator (WG-6638): the thrown value at index 0 may be the marker `genRetMark` of a
`return(v)` request, which no `catch` catches; it goes on as a throw. -/
def genGuard (c : Ctx) (env : Env) (node : Nat) (body : TM Expr) : TM Expr :=
  if !c.gen then body else do
    let thrown ← throwPath c env (throwV (.var 0)) node
    pure (.ite (libApp1 "js.heap.isGenRet" (.var 0)) thrown (← body))

/-- The digits of a BigInt literal in `base` (the separators `_` removed by the caller). -/
def bigIntDigits (base : Nat) (cs : List Char) : Option Nat :=
  let digit (ch : Char) : Option Nat :=
    if ch.isDigit then some (ch.toNat - '0'.toNat)
    else if 'a' ≤ ch.toLower && ch.toLower ≤ 'f' then some (ch.toLower.toNat - 'a'.toNat + 10)
    else none
  if cs.isEmpty then none
  else cs.foldlM (fun acc ch => do
    let d ← digit ch
    if d < base then pure (acc * base + d) else none) 0

/-- The value of a BigInt literal's source text (`123n`, `1_000n`, `0x1Fn`, `0o17n`, `0b101n`); none if it is not one. -/
def bigIntLitValue (s : String) : Option Int :=
  let cs := (s.toList.filter (· != '_'))
  let body := if cs.getLast? == some 'n' then cs.dropLast else cs
  match body with
  | '0' :: x :: rest =>
    if x == 'x' || x == 'X' then (bigIntDigits 16 rest).map (fun v => Int.ofNat v)
    else if x == 'o' || x == 'O' then (bigIntDigits 8 rest).map (fun v => Int.ofNat v)
    else if x == 'b' || x == 'B' then (bigIntDigits 2 rest).map (fun v => Int.ofNat v)
    else (bigIntDigits 10 body).map (fun v => Int.ofNat v)
  | _ => (bigIntDigits 10 body).map (fun v => Int.ofNat v)

/-- `super(args)` in a class that extends a host class (WG-6643): the host constructs its base (`[new,<base>,args...]`, the
class the new target) and answers a handle, which the instance `this` holds; then `k` (the field initialisers). -/
def hostSuperK (c : Ctx) (env : Env) (cur : JsClasses.ClassInfo) (arr : Expr) (node : Nat) (k : Cont) : TM Expr := do
  let some base := cur.hostBase | refuse "js.refused.host-subclass" node
  if c.pure then refuse "js.refused.callback-effect" node
  else
  markHost
  markThrows
  markHeap
  let hv ← heapVar env
  let s := 9540000 + node
  checkThenRes c env (libAppN "js.host.newH" [hostfnV (strLitE (utf16Units base)), arr, hv]) node fun envB => do
    let envV := (s, Sh.val) :: envB
    let hE ← slotE envV s node
    let thisE ← slotE envV thisSymV node
    let hv2 ← heapVar envV
    let body ← k ((heapSym, Sh.heap) :: envV)
    return .letE (.var 0) (.letE (libApp3 "js.host.link" thisE hE hv2) body)

/-- Install a fresh lexical environment for a loop element. A flat array
pattern uses the iterator protocol (including elisions and early close).
Flat object fields are read left-to-right on the heap so getters may throw
or mutate the next field. Defaults and nested patterns need interleaved
binding and stepping, so never batch them with this path. -/
private def bindIteration (c : Ctx) (env : Env) (pat : NodeRec) (k : Cont) : TM Expr := do
  if pat.kind == "Identifier" then return ← k ((pat.sym, Sh.val) :: env)
  let src := 7000000 + pat.id
  let env0 := (src, Sh.val) :: env
  let array := pat.kind == "ArrayBindingPattern"
  let elems := (c.t.children pat.id).filter fun e => e.kind == "BindingElement" || e.kind == "OmittedExpression"
  let mut cont := k
  for (be, idx) in elems.zipIdx.reverse do
    if array && be.kind == "OmittedExpression" then continue
    let [nm] := c.t.children be.id | refuse "js.refused.for-of-pattern" be.id
    unless nm.kind == "Identifier" && nm.sym != 0 && !c.boxed.contains nm.sym do
      refuse "js.refused.for-of-pattern" be.id
    let next := cont
    cont := fun e => do
      let obj ← slotE e src pat.id
      if array then
        let some b := bitsOfInt (idx : Int) | refuse "js.refused.binding-element" nm.id
        return .letE (libApp2 "js.lib.idxGet" obj (numV (f64 b))) (← next ((nm.sym, Sh.val) :: e))
      else
        let key := strLitE (utf16Units (c.t.symName nm.sym))
        let read := libApp3 "js.heap.getVH" obj key (← heapVar e)
        checkThenRes c e read nm.id fun e' => next ((nm.sym, Sh.val) :: e'.tail)
  if array then
    let source := libAppN "js.heap.patternSource" [.var 0, intLit 1, strLitE #[], ← heapVar env0]
    return .letE source (← iterToArr c ((src, Sh.val) :: env0) src pat pat.id cont)
  else
    markHeap
    markThrows
    return .ite (libApp1 "js.lib.isNullish" (.var 0))
      (.fail (retTy c) "js.refused.destructure-of-nullish") (← cont env0)

-- Lean compiles this mutually recursive lowering pass as a single group.
-- This affects compilation only. Translated programs keep their fuel limits.
set_option maxHeartbeats 400000 in
mutual

/-- An expression, translated under `env`: an optional chain is split at its first `?.` (`chainExpr`), anything else is
translated by `exprPlain`. -/
def expr (fuel : Nat) (c : Ctx) (env : Env) (id : Nat) : TM (Expr × Sh) :=
  match lookupVar env (preSlot id), fuel with
  | some (i, sh), _ => pure (.var i, sh)
  | none, 0 => refuse "js.refused.depth" 0
  | none, fuel + 1 => do
        let n ← nodeAt c.t id
        match innermostQ c.t n with
        | some p => chainExpr fuel c env n p
        | none => exprPlain fuel c env id
  termination_by structural fuel

/-- An optional chain `r?.rest` in a pure position (ECMA-262 OptionalChain): the receiver `r` of the innermost `?.` is
evaluated once, and a nullish value ends the whole chain with `undefined`; otherwise the chain is translated again with
that `?.` read as a plain access over the receiver's value (and the next `?.` is split the same way). A call `o.f?.(x)`
keeps `o` as its `this`: `o` and the property are evaluated once for the test, the call reads the member again, so a
member that may be an accessor is refused. -/
def chainExpr (fuel : Nat) (c : Ctx) (env : Env) (n p : NodeRec) : TM (Expr × Sh) :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let t := c.t
        let some r := (t.children p.id).head? | refuse "js.refused.optional-chain" p.id
        let c' := { c with t := t.hideQDot p.id }
        if p.kind == "CallExpression" && r.kind == "PropertyAccessExpression" then
          match t.children r.id with
          | [o, m] =>
            let key ← keyOfName c m
            if c.cls.hasMember .getter key || isObjPropRead c r || hostish c env o || isHostNode c env r then
              refuse "js.refused.optional-call-accessor" p.id
            else
              let (oe, osh) ← expr fuel c env o.id
              let env1 : Env := (preSlot o.id, Sh.val) :: env
              let (fe, fsh) ← expr fuel c env1 r.id
              let env2 : Env := (preSlot r.id, Sh.val) :: env1
              let (te, tsh) ← expr fuel c' env2 n.id
              return (.letE (toVal oe osh) (.letE (toVal fe fsh)
                (.ite (libApp1 "js.lib.isNullish" (.var 0)) undefV (toVal te tsh))), .val)
          | _ => refuse "js.refused.optional-chain" p.id
        else if p.kind == "CallExpression" && r.kind == "ElementAccessExpression" then refuse "js.refused.optional-call-element" p.id
        else
          let (re, rsh) ← expr fuel c env r.id
          let env1 : Env := (preSlot r.id, Sh.val) :: env
          let (te, tsh) ← expr fuel c' env1 n.id
          return (.letE (toVal re rsh) (.ite (libApp1 "js.lib.isNullish" (.var 0)) undefV (toVal te tsh)), .val)
  termination_by structural fuel

def exprPlain (fuel : Nat) (c : Ctx) (env : Env) (id : Nat) : TM (Expr × Sh) :=
  match lookupVar env (preSlot id), fuel with
  | some (i, sh), _ => pure (.var i, sh)
  | none, 0 => refuse "js.refused.depth" 0
  | none, fuel + 1 => do
        let t := c.t
        let n ← nodeAt t id
        match n.kind with
        | "NumericLiteral" => return (← numberLit t n, .num)
        | "BigIntLiteral" =>
          -- decimal, binary, octal or hexadecimal digits (with `_` separators) and the suffix `n`
          let some u := t.literal? id | refuse "js.refused.big-int-literal" id
          let some v := bigIntLitValue (unitsStr u) | refuse "js.refused.big-int-literal" id
          return (bigV (intLit v), .val)
        | "StringLiteral" | "NoSubstitutionTemplateLiteral" =>
          match t.literal? id with
          | some u => return (strLitE u, .str)
          | none => refuse "js.refused.literal-text" id
        | "TrueKeyword" => return (boolLit true, .bool)
        | "FalseKeyword" => return (boolLit false, .bool)
        | "NullKeyword" => return (nullV, .val)
        | "Identifier" => identExpr c env n
        | "ThisKeyword" =>
          match lookupVar env thisSymV with
          | some (i, _) => return (.var i, .val)
          | none => refuse "js.refused.this-keyword" id
        | "ParenthesizedExpression" | "AsExpression" | "NonNullExpression" | "SatisfiesExpression" | "TypeAssertionExpression" =>
          match operandKids t n with
          | e :: _ => expr fuel c env e.id
          | [] => refuse "js.refused.empty-wrapper" id
        | "TemplateExpression" => templateExpr fuel c env n
        | "TaggedTemplateExpression" => taggedTemplate fuel c env n
        | "TypeOfExpression" =>
          match valueKids t id with
          | [a] =>
            let (ae, ash) ← expr fuel c env a.id
            if c.heap || c.readHeap then return (libApp2 "js.heap.typeOfH" (toVal ae ash) (← heapVar env), .str)
            else return (libApp1 "js.lib.typeOf" (toVal ae ash), .str)
          | _ => refuse "js.refused.type-of-expression" id
        | "VoidExpression" =>
          match valueKids t id with
          | [a] =>
            let _ ← expr fuel c env a.id
            return (undefV, .val)
          | _ => refuse "js.refused.void-expression" id
        | "PrefixUnaryExpression" =>
          match valueKids t id with
          | [a] =>
            let (ae, ash) ← expr fuel c env a.id
            if unitAt t n 0 == unitAt t n 1 && (unitAt t n 0 == some (UInt16.ofNat 45) || unitAt t n 0 == some (UInt16.ofNat 43)) then
              refuse "js.refused.increment" id
            else
              match unitAt t n 0 with
              | some ch =>
                if ash == .val && (ch == UInt16.ofNat 45 || ch == UInt16.ofNat 126) then
                  return (unaryNumeric ae (ch == UInt16.ofNat 45), .val)
                else if ash == .val && ch == UInt16.ofNat 43 then
                  -- A pure expression cannot carry the TypeError completion.
                  return (.ite (libApp1 "js.lib.isBig" ae) (.fail valueTy "js.refused.unary-plus-bigint")
                    (numV (libApp1 "js.lib.toNumber" ae)), .val)
                else if ch == UInt16.ofNat 45 then return (fNeg (← toNum ae ash id), .num)
                else if ch == UInt16.ofNat 43 then return (← toNum ae ash id, .num)
                else if ch == UInt16.ofNat 33 then return (boolNot (← truthy ae ash), .bool)
                else if ch == UInt16.ofNat 126 then return (libApp1 "js.lib.bitNot" (← toNum ae ash id), .num)
                else refuse "js.refused.prefix-operator" id
              | none => refuse "js.refused.prefix-operator" id
          | _ => refuse "js.refused.prefix-operator" id
        | "BinaryExpression" =>
          match valueKids t id with
          | [l, op, r] =>
            if op.kind == "InstanceOfKeyword" then
              let (le, lsh) ← expr fuel c env l.id
              instanceOfE c env (toVal le lsh) r
            else if op.kind == "AmpersandAmpersandToken" then logical fuel c env true l r
            else if op.kind == "BarBarToken" then logical fuel c env false l r
            else if op.kind == "QuestionQuestionToken" then
              let (le, lsh) ← expr fuel c env l.id
              let (re, rsh) ← expr fuel c ((0, .val) :: env) r.id
              return (.letE (toVal le lsh) (.ite (libApp1 "js.lib.isNullish" (.var 0)) (toVal re rsh) (.var 0)), .val)
            else
              let (le, lsh) ← expr fuel c env l.id
              let (re, rsh) ← expr fuel c env r.id
              -- a relation reads an object through `ToPrimitive`: a reference is read as the value it denotes
              let rel := ["LessThanToken", "GreaterThanToken", "LessThanEqualsToken", "GreaterThanEqualsToken"].contains op.kind
              let rd (e : Expr) (sh : Sh) (x : NodeRec) : TM Expr :=
                if rel && (c.heap || c.readHeap) && t.mayBeObject x then
                  do pure (libApp3 "js.heap.demote" (toVal e sh) (← heapVar env) (intLit 16))
                else pure e
              let le' ← rd le lsh l
              let re' ← rd re rsh r
              let lsh' := if rel && (c.heap || c.readHeap) && t.mayBeObject l then Sh.val else lsh
              let rsh' := if rel && (c.heap || c.readHeap) && t.mayBeObject r then Sh.val else rsh
              let (raw, shape) ← binary op.kind le' lsh' re' rsh' id
              -- A value-only callback cannot propagate abrupt completion to its
              -- caller. Do not let a thrown marker escape as a callback result.
              if c.pure && divisionOp op.kind && shape == .val then
                return (.letE raw (.ite (libApp1 "js.lib.isThrown" (.var 0))
                  (.fail valueTy "js.refused.callback-effect") (.var 0)), .val)
              return (raw, shape)
          | _ => refuse "js.refused.binary-shape" id
        | "ConditionalExpression" =>
          match valueKids t id with
          | [cnd, _, a, _, b] =>
            let (ce, csh) ← expr fuel c env cnd.id
            let cond ← truthy ce csh
            let (ae, ash) ← expr fuel c env a.id
            let (be, bsh) ← expr fuel c env b.id
            if ash == bsh then return (.ite cond ae be, ash)
            else return (.ite cond (toVal ae ash) (toVal be bsh), .val)
          | _ => refuse "js.refused.conditional-shape" id
        | "CallExpression" =>
          let r ← callExpr fuel c env n
          if r.needsCheck then refuse "js.refused.call-position" id
          else return (r.e, r.sh)
        | "NewExpression" => newExpr fuel c env n
        | "PropertyAccessExpression" =>
          -- a member of a namespace import of a host module: a constant handle (WG-6643)
          if let some h := hostNsMember? c env n then pure (hostfnV (strLitE (utf16Units h)), .val)
          else if isHostNode c env n then refuse "js.refused.host-access-position" n.id
          else propExpr fuel c env n
        | "ElementAccessExpression" => elemExpr fuel c env n
        | "ObjectLiteralExpression" => objectLit fuel c env n
        | "ArrayLiteralExpression" => arrayLit fuel c env n
        | "ArrowFunction" | "FunctionExpression" => refuse "js.refused.function-value" id
        | "AwaitExpression" => refuse "js.refused.await-position" id
        -- `import.meta`: the module's URL is the host's (named, as the census names the node)
        | "MetaProperty" =>
          if isNewTarget t n then
            let some (i, _) := lookupVar env newTargetSym | refuse "js.refused.new-target" n.id
            return (.var i, .val)
          else refuse "js.refused.import-meta" id
        | k => refuse (todoOf k) id
  termination_by structural fuel

def templateExpr (fuel : Nat) (c : Ctx) (env : Env) (n : NodeRec) : TM (Expr × Sh) :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let t := c.t
        match t.children n.id with
        | head :: spans =>
          let headText := match t.literal? head.id with | some u => u | none => #[]
          let mut parts : List Expr := if headText.isEmpty then [] else [strLitE headText]
          for sp in spans do
            match t.children sp.id with
            | [e, lit] =>
              let (ee, esh) ← expr fuel c env e.id
              parts := parts ++ [toStrOf ee esh]
              let txt := match t.literal? lit.id with | some u => u | none => #[]
              if !txt.isEmpty then parts := parts ++ [strLitE txt]
            | _ => refuse "js.refused.template-span" sp.id
          match parts with
          | [] => return (strLitE #[], .str)
          | p :: ps => return (ps.foldl (fun acc q => .prim .bytesConcat [acc, q]) p, .str)
        | [] => refuse "js.refused.template-expression" n.id
  termination_by structural fuel
/-- Already evaluated positional arguments of a direct call (including a tagged template).
Rest parameters take the tail as a raw array, even when there are no remaining arguments. -/
def directArgs (ce : Callee) (vs : List Expr) : List Expr :=
  if ce.restParam then
    let k := ce.arity - 1
    padArgs vs k ++
      [(vs.drop k).foldl (fun (acc : Expr) (x : Expr) => .prim (.arrPush valueTy) [acc, x]) (.prim (.arrEmpty valueTy) [])]
  else padArgs vs ce.arity

/-- The raw source units of a template part (the text between its delimiters): a head or a middle part ends with `${`,
a tail or a template without substitutions with a backquote. -/
def templatePartRaw (t : Tree) (l : NodeRec) : Option (Array UInt16) :=
  let closing := if l.kind == "TemplateHead" || l.kind == "TemplateMiddle" then 2 else 1
  match t.srcs[l.file - 1]? with
  | some src => if l.stop ≥ l.start + 1 + closing then some (src.extract (l.start + 1) (l.stop - closing)) else none
  | none => none

/-- `String.raw` of a template: the raw text of each part with the string of each substitution between them, in source
order (the raw strings are the source text, so `
` stays two characters). -/
def rawTemplate (fuel : Nat) (c : Ctx) (env : Env) (tpl n : NodeRec) : TM (Expr × Sh) :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let t := c.t
        let segs : List (Option NodeRec × Option NodeRec) :=
          if tpl.kind == "NoSubstitutionTemplateLiteral" then [(some tpl, none)]
          else
            match t.children tpl.id with
            | head :: spans => (some head, none) :: spans.map (fun sp => match t.children sp.id with
                | [e, lit] => (some lit, some e)
                | _ => (none, none))
            | [] => []
        let mut parts : List Expr := []
        for (lit, sub) in segs do
          match lit with
          | none => refuse "js.refused.template-span" n.id
          | some l =>
            match sub with
            | some e =>
              let (ee, esh) ← expr fuel c env e.id
              parts := parts ++ [toStrOf ee esh]
            | none => pure ()
            match templatePartRaw t l with
            | some u => if !u.isEmpty then parts := parts ++ [strLitE u]
            | none => refuse "js.refused.template-span" l.id
        match parts with
        | [] => return (strLitE #[], .str)
        | p :: ps => return (ps.foldl (fun acc q => .prim .bytesConcat [acc, q]) p, .str)
  termination_by structural fuel

/-- A tagged template `tag\`a${e}b\`` whose tag is a function of the program: the function is called with the strings
of the template (the cooked text of each literal segment, as an array) and then the substitutions, in order, exactly
as a call expression is (WG-6981: a host-making tag marks the caller host-relative; in this unchecked expression
position a tag that threads the heap or may throw refuses as `js.refused.call-position`, as a call there does, and
the checked positions use `taggedTemplateHeap`). The `raw` strings are not modelled, so a tag whose body reads
`.raw` is refused by name. -/
def taggedTemplate (fuel : Nat) (c : Ctx) (env : Env) (n : NodeRec) : TM (Expr × Sh) :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let t := c.t
        match valueKids t n.id with
        | [tag0, tpl] =>
          let tag := tagTarget c env tag0
          if tag.id != (castFreeF 64 t tag0).id then
            let some (_, d) := namespaceBinding? c env (castFreeF 64 t tag0)
              | refuse "js.refused.tagged-template-tag" n.id
            if declarationReceiver t d || usesThis t d then refuse "js.refused.namespace-receiver" n.id
          if isStringRawTag t env tag then rawTemplate fuel c env tpl n
          else if c.heap then refuse "js.refused.tagged-template-heap" n.id
          else if tag.kind != "Identifier" || (lookupVar env tag.sym).isSome then refuse "js.refused.tagged-template-tag" n.id
          else
            match declOf c tag, (← calleeOfDecl c (declOf c tag)) with
            | some d, some ce =>
              if ce.heap || ce.throws then refuse "js.refused.call-position" n.id
              else if (descendants t d.id).any (fun m => m.kind == "PropertyAccessExpression" &&
                  (t.children m.id).any (fun x => t.nameOf x == "raw")) then refuse "js.refused.tagged-template-raw" n.id
              else if tagLeaksStrings t d then refuse "js.refused.template-object-identity" n.id
              else do
                if ce.host then markHost
                -- the cooked segments and the substitution expressions, in source order
                let segs : List (Option NodeRec × Option NodeRec) ← pure (
                  if tpl.kind == "NoSubstitutionTemplateLiteral" then [(some tpl, none)]
                  else
                    match t.children tpl.id with
                    | head :: spans => (some head, none) :: spans.map (fun sp => match t.children sp.id with
                        | [e, lit] => (some lit, some e)
                        | _ => (none, none))
                    | [] => [])
                let mut strs : Expr := emptyArr
                let mut subs : List Expr := []
                for (lit, sub) in segs do
                  match lit with
                  | some l =>
                    let txt := match t.literal? l.id with | some u => u | none => #[]
                    strs := libApp2 "js.lib.push" strs (toVal (strLitE txt) .str)
                  | none => refuse "js.refused.template-span" n.id
                  match sub with
                  | some e =>
                    let (ee, esh) ← expr fuel c env e.id
                    subs := subs ++ [toVal ee esh]
                  | none => pure ()
                let vs := strs :: subs
                let args := directArgs ce vs
                return (appChain (.ref ce.defId []) args, .val)
            | _, _ => refuse "js.refused.tagged-template-callee" n.id
        | _ => refuse "js.refused.tagged-template-shape" n.id
  termination_by structural fuel


/-- `a && b` and `a || b`: when both sides are booleans, the boolean connective; otherwise the value of the side that
decides, bound once. -/
def logical (fuel : Nat) (c : Ctx) (env : Env) (isAnd : Bool) (l r : NodeRec) : TM (Expr × Sh) :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let (le, lsh) ← expr fuel c env l.id
        if lsh == .bool then
          let (re, rsh) ← expr fuel c env r.id
          if rsh == .bool then
            return (if isAnd then .ite le re (boolLit false) else .ite le (boolLit true) re, .bool)
        let (re, rsh) ← expr fuel c ((0, .val) :: env) r.id
        let lv := toVal le lsh
        let rv := toVal re rsh
        let test := libApp1 "js.lib.truthyVal" (.var 0)
        if isAnd then return (.letE lv (.ite test rv (.var 0)), .val)
        else return (.letE lv (.ite test (.var 0) rv), .val)
  termination_by structural fuel

/-- `o.name` as a value. -/
def propExpr (fuel : Nat) (c : Ctx) (env : Env) (n : NodeRec) : TM (Expr × Sh) :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let t := c.t
        let kids := t.children n.id
        let (o, m, optional) ← match kids with
          | [o, m] => pure (o, m, false)
          | [o, q, m] =>
            if q.kind == "QuestionDotToken" then pure (o, m, true)
            else refuse "js.refused.property-access-expression" n.id
          | _ => refuse "js.refused.property-access-expression" n.id
        let name ← keyOfName c m
        if protoNames.contains name then refuse "js.refused.prototype-property" n.id
        -- a read of a receiver that may be nullish throws: only the sequenced translation (`effExpr`) checks it
        else if mayThrowRead c env n then refuse "js.refused.nullable-read-position" n.id
        else
          let dOpt := if o.kind == "Identifier" && (lookupVar env o.sym).isNone then declOf c o else qualifiedEnum? c env o
          let ambientName := if o.kind == "Identifier" && (lookupVar env o.sym).isNone && isAmbient t o then t.symName o.sym else ""
          match dOpt with
          | some d =>
            if d.kind == "SourceFile" then
              -- a member of a namespace import: the member's symbol is the export's binding
              if optional then refuse "js.refused.namespace-object" n.id
              else identExpr c env m
            else if d.kind == "ModuleDeclaration" && !optional then
              -- a member of a namespace: the member's symbol is the export's binding
              identExpr c env m
            else if d.kind == "EnumDeclaration" then
              let ents ← enumEntries t (t.nodes.size + 1) ((t.children d.id).filter (·.kind == "EnumMember")) []
              match ents.find? (·.1 == name) with
              | some (_, .num v) =>
                match bitsOfInt v with
                | some b => return (f64 b, .num)
                | none => refuse "js.refused.enum-initializer" n.id
              | some (_, .str u) => return (strLitE u, .str)
              | none => refuse "js.refused.enum-member" n.id
            else
              let (oe, osh) ← expr fuel c env o.id
              -- the static fields of a class live on the heap
              return (← propGet c env (toVal oe osh) (strLitE (asciiUnits name)), .val)
          | none =>
            if ambientName == "Math" then
              match name with
              | "PI" => return (f64 0x400921FB54442D18, .num)
              | "E" => return (f64 0x4005BF0A8B145769, .num)
              | _ => refuse "js.refused.math-constant" n.id
            else if ambientName == "Number" then
              match name with
              | "MAX_SAFE_INTEGER" => return (f64 0x433FFFFFFFFFFFFF, .num)
              | "POSITIVE_INFINITY" => return (fPosInf, .num)
              | "NEGATIVE_INFINITY" => return (fNeg fPosInf, .num)
              | "NaN" => return (fNaN, .num)
              | "EPSILON" => return (f64 0x3CB0000000000000, .num)
              | "MIN_SAFE_INTEGER" => return (f64 0xC33FFFFFFFFFFFFF, .num)
              | "MAX_VALUE" => return (f64 0x7FEFFFFFFFFFFFFF, .num)
              | "MIN_VALUE" => return (f64 0x0000000000000001, .num)
              | _ => refuse "js.refused.number-constant" n.id
            else
              let (oe, osh) ← expr fuel c env o.id
              if osh == .str && name == "length" && !optional then
                return (libApp1 "js.lib.ofIntLen" oe, .num)
              else if optional then
                let inner ← propGet c ((0, Sh.val) :: env) (.var 0) (strLitE (asciiUnits name))
                return (.letE (toVal oe osh) (.ite (libApp1 "js.lib.isNullish" (.var 0)) undefV inner), .val)
              else if name == "size" && c.heap && (collKind c o).isSome then
                let h ← heapVar env
                return (libApp2 "js.heap.collSizeV" (collectionReceiver c o (toVal oe osh) h) h, .val)
              else return (← propGet c env (toVal oe osh) (strLitE (asciiUnits name)), .val)
  termination_by structural fuel

/-- `o[k]`: a constant table or enum, or a dynamic access. -/
def elemExpr (fuel : Nat) (c : Ctx) (env : Env) (n : NodeRec) : TM (Expr × Sh) :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let t := c.t
        match valueKids t n.id with
        | [o, k] =>
          let dOpt := if o.kind == "Identifier" && (lookupVar env o.sym).isNone then declOf c o else none
          let entries? : TM (Option (List (TKey × Expr))) := do
            match dOpt with
            | some d =>
              if d.kind == "VariableDeclaration" then
                match (valueKids t d.id).find? (·.kind == "ObjectLiteralExpression") with
                | some obj =>
                  match (if t.sfOf.isEmpty then t.nodes.find? (fun x => x.kind == "SourceFile" && x.file == d.file)
                         else ((t.sfOf.get? d.file).bind t.node?).filter (·.kind == "SourceFile")) with
                  | some sf => if (assignedIn t sf.id).contains ((t.nameSym? d.id).getD o.sym) then refuse "js.refused.table-mutated" n.id else pure ()
                  | none => pure ()
                  return some (← tableEntries t (t.children obj.id))
                | none => return none
              else if d.kind == "EnumDeclaration" then
                let ents ← enumEntries t (t.nodes.size + 1) ((t.children d.id).filter (·.kind == "EnumMember")) []
                let mut out : List (TKey × Expr) := []
                for (nm, v) in ents do
                  match v with
                  | .num i =>
                    match bitsOfInt i with
                    | some b => out := out ++ [(TKey.name nm, numV (f64 b)), (TKey.num b (toString i), strV (strLitE (asciiUnits nm)))]
                    | none => refuse "js.refused.enum-initializer" n.id
                  | .str u => out := out ++ [(TKey.name nm, strV (strLitE u))]
                return some out
              else return none
            | none => return none
          match ← entries? with
          | some entries =>
            let (ke, ksh) ← expr fuel c env k.id
            return (tableLookup entries (toVal ke ksh), .val)
          | none =>
            -- a read of a nullish receiver is a thrown completion: only the sequenced translation (`elemEff`) checks it
            if mayThrowElem c env n then refuse "js.refused.nullable-read-position" n.id
            let (oe, osh) ← expr fuel c env o.id
            let (ke, ksh) ← expr fuel c env k.id
            if c.heap || c.readHeap then return (libApp3 "js.heap.getElem" (toVal oe osh) (toVal ke ksh) (← heapVar env), .val)
            else return (libApp2 "js.lib.idxGet" (toVal oe osh) (toVal ke ksh), .val)
        | _ => refuse "js.refused.element-access-expression" n.id
  termination_by structural fuel

/-- An object literal as a record value: the members in order. -/
def objectLit (fuel : Nat) (c : Ctx) (env : Env) (n : NodeRec) : TM (Expr × Sh) :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let t := c.t
        let mut acc : Expr := recV (.prim (.arrEmpty propTy) [])
        for m in t.children n.id do
          match m.kind with
          | "PropertyAssignment" =>
            match valueKids t m.id with
            | [k, v] =>
              if k.kind == "ComputedPropertyName" && (t.children k.id).length == 1 && !(t.children k.id).any (fun x => needsEff c env x.id) then
                -- `[e]: v`: the key is `ToPropertyKey(e)` (ToString of a primitive, `js.lib.toStr`), evaluated before the value
                match t.children k.id with
                | [ke] =>
                  let (kE, kSh) ← expr fuel c env ke.id
                  let (ve, vsh) ← expr fuel c env v.id
                  acc := libApp3 "js.lib.setProp" acc (libApp1 "js.lib.toStr" (toVal kE kSh)) (toVal ve vsh)
                | _ => refuse "js.refused.computed-property-name" k.id
              else if k.kind == "ComputedPropertyName" || k.kind == "NumericLiteral" then refuse "js.refused.computed-property-name" k.id
              else
                let key ← memberKey t k
                let keyText := match key with | .name s => s | .num _ s => s
                if keyText == "__proto__" then refuse "js.refused.prototype-identity" k.id
                let (ve, vsh) ← expr fuel c env v.id
                acc := libApp3 "js.lib.setProp" acc (strLitE (asciiUnits keyText)) (toVal ve vsh)
            | _ => refuse "js.refused.object-member" m.id
          | "ShorthandPropertyAssignment" =>
            match t.children m.id with
            | [nm] =>
              unless shorthandResolved t m nm do refuse "js.refused.shorthand-property-assignment" m.id
              let some symbol := t.symbol? nm.sym | refuse "js.refused.shorthand-property-assignment" m.id
              let (ve, vsh) ← expr fuel c env nm.id
              acc := libApp3 "js.lib.setProp" acc (strLitE symbol.name) (toVal ve vsh)
            | _ => refuse "js.refused.shorthand-property-assignment" m.id
          | "SpreadAssignment" =>
            match valueKids t m.id with
            | [e] =>
              let (ee, esh) ← expr fuel c env e.id
              acc := libApp2 "js.lib.recMerge" acc (toVal ee esh)
            | _ => refuse "js.refused.spread-assignment" m.id
          | k => refuse (todoOf k) m.id
        return (acc, .val)
  termination_by structural fuel

/-- An array literal as an array value. -/
def arrayLit (fuel : Nat) (c : Ctx) (env : Env) (n : NodeRec) : TM (Expr × Sh) :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let t := c.t
        let mut acc : Expr := emptyArr
        for m in t.children n.id do
          if m.kind == "SpreadElement" then
            match valueKids t m.id with
            | [e] =>
              let (ee, esh) ← expr fuel c env e.id
              if c.heap then acc := libApp3 "js.heap.arrSpreadValue" acc (toVal ee esh) (← heapVar env)
              else acc := libApp2 "js.lib.arrSpread" acc (toVal ee esh)
            | _ => refuse "js.refused.spread-element" m.id
          else if m.kind == "OmittedExpression" then refuse "js.refused.omitted-expression" m.id
          else
            let (ee, esh) ← expr fuel c env m.id
            acc := libApp2 "js.lib.push" acc (toVal ee esh)
        return (acc, .val)
  termination_by structural fuel

/-- The `TypeScriptPlugin.JsDate` definition that reads the component of a Date method (`getTime` is the time itself, handled by
the caller). The local getters are the UTC getters, the local time being UTC (`TZ=UTC`); `getTimezoneOffset` is `0`. -/
def dateGetterDef (name : String) : String :=
  match name.replace "UTC" "" with
  | "getFullYear" => "js.date.getYear"
  | "getMonth" => "js.date.getMonth"
  | "getDate" => "js.date.getDate"
  | "getDay" => "js.date.getDay"
  | "getHours" => "js.date.getHours"
  | "getMinutes" => "js.date.getMinutes"
  | "getSeconds" => "js.date.getSeconds"
  | "getMilliseconds" => "js.date.getMilliseconds"
  | _ => "js.date.getTimezoneOffset"

/-- The defaults of the components of `new Date(y, m, ...)` and `Date.UTC(...)` after the given ones (ECMA-262 21.4.2.1):
the year has none, then month 0, date 1, and hour, minute, second and millisecond 0. -/
def dateDefaults : List Expr := [fNaN, fZero, fOne, fZero, fZero, fZero, fZero]

/-- `new Date(args)` (WG-6651, `TypeScriptPlugin.JsDate`): a Date of one value (`js.date.fromValue`: a Date keeps its time, a
string is parsed, other values are `ToNumber` then TimeClip), or of two to seven components (the local time is UTC under
`TZ=UTC`, and the two-digit year mapping applies). With no argument the Date reads the host clock: in an effect
position that is the recorded host request `[clock]` (`clockEffE`, WG-6978); in this pure form it is the named refusal
`js.refused.date-clock` (a pure callback, which carries no host effect). -/
def dateNewE (fuel : Nat) (c : Ctx) (env : Env) (n : NodeRec) (args : List NodeRec) : TM (Expr × Sh) :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        match args with
        | [] => refuse "js.refused.date-clock" n.id
        | [a] => do
          let (ae, ash) ← expr fuel c env a.id
          return (libApp1 "js.date.fromValue" (toVal ae ash), .val)
        | _ =>
          if args.length > 7 then refuse "js.refused.new-expression" n.id
          else do
            let vals ← args.mapM fun a => do
              let (ae, ash) ← expr fuel c env a.id
              toNum ae ash a.id
            return (dateV (libAppN "js.date.ctor7" (vals ++ dateDefaults.drop vals.length)), .val)
  termination_by structural fuel

/-- A setter of a Date (ECMA-262 21.4.4.20 to 21.4.4.27 and their UTC forms, with local time UTC). A Date is a value here, so a
setter can only write the Date it was called on when that Date is the expression itself (a temporary): the result is the new
time value. The components the setter does not give are those of the current time (of `+0` for `setFullYear` on an invalid
date); an invalid date stays NaN through the NaN components. -/
def dateSetE (fuel : Nat) (c : Ctx) (env : Env) (n o : NodeRec) (re : Expr) (rsh : Sh) (name : String) (args : List NodeRec) : TM CallRes :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        if o.kind != "NewExpression" then refuse "js.refused.date-mutation" n.id
        else do
          let tv := libApp1 "js.date.unwrap" (toVal re rsh)
          let vals ← args.mapM fun a => do
            let (ae, ash) ← expr fuel c env a.id
            toNum ae ash a.id
          let base := name.replace "UTC" ""
          if base == "setTime" then
            match vals with
            | [v] => pure { e := libApp1 "js.date.clip" v, sh := .num, needsCheck := false }
            | _ => refuse "js.refused.call-arity" n.id
          else
            let (slot, maxArgs) : Nat × Nat :=
              match base with
              | "setMilliseconds" => (6, 1)
              | "setSeconds" => (5, 2)
              | "setMinutes" => (4, 3)
              | "setHours" => (3, 4)
              | "setDate" => (2, 1)
              | "setMonth" => (1, 2)
              | _ => (0, 3)
            if vals.isEmpty || vals.length > maxArgs then refuse "js.refused.call-arity" n.id
            else
              let src := if base == "setFullYear" then libApp1 "js.date.base" tv else tv
              let getters : List Expr :=
                ["js.date.getYear", "js.date.getMonth", "js.date.getDate", "js.date.getHours", "js.date.getMinutes",
                 "js.date.getSeconds", "js.date.getMilliseconds"].map fun g => libApp1 g src
              let comps : List Expr := (List.range 7).map fun k =>
                if slot ≤ k && k < slot + vals.length then vals.getD (k - slot) fNaN else getters.getD k fNaN
              pure { e := libAppN "js.date.build7" comps, sh := .num, needsCheck := false }
  termination_by structural fuel

/-- `new C(args)`: `Set` and the error constructors. -/
def newExpr (fuel : Nat) (c : Ctx) (env : Env) (n : NodeRec) : TM (Expr × Sh) :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let t := c.t
        match valueKids t n.id with
        | callee :: args =>
          if callee.kind == "Identifier" && (lookupVar env callee.sym).isNone && isAmbient t callee then
            let name := t.symName callee.sym
            match name, args with
            | "Set", [] => return (setV (.prim (.arrEmpty valueTy) []), .val)
            | "Set", [a] =>
              let (ae, ash) ← expr fuel c env a.id
              return (libApp1 "js.lib.setFrom" (toVal ae ash), .val)
            | "Error", _ | "TypeError", _ | "RangeError", _ | "SyntaxError", _ | "ReferenceError", _ | "EvalError", _ | "URIError", _ =>
              match args with
              | [] => return (errV (strLitE (asciiUnits name)) (strLitE #[]), .val)
              | [a] =>
                let (ae, ash) ← expr fuel c env a.id
                let msg : Expr :=
                  match ash with
                  | .str => ae
                  | _ =>
                    -- Objects can override ToPrimitive or throw. Do not
                    -- print a structural approximation of their message.
                    let tag := libApp1 "js.lib.tag" (.var 0)
                    let primitive := boolOr (.prim .intLt [tag, intLit 5]) (.prim .intEq [tag, intLit 14])
                    .letE (toVal ae ash) (.ite (libApp2 "js.lib.seq" (.var 0) undefV) (strLitE #[])
                      (.ite primitive (libApp1 "js.lib.toStr" (.var 0)) (.fail .bytes "js.refused.error-message-coercion")))
                return (errV (strLitE (asciiUnits name)) msg, .val)
              | _ => refuse "js.refused.error-options" n.id
            | "Date", _ => dateNewE fuel c env n args
            | "Proxy", _ => refuse "js.refused.proxy" n.id
            -- `new Promise(executor)`: the executor's resolve/reject settle the promise, possibly from a later turn
            -- (a host call-back); pending settlement and promise jobs are the promise family's model (WG-6978), not a
            -- constructor gap: only the sequential await and `Promise.resolve` of a settled value are modelled
            | "Promise", _ => refuse "js.refused.promise-interleave" n.id
            | _, _ => refuse "js.refused.new-expression" n.id
          else if (classOfIdent c env callee).isSome then refuse "js.refused.new-position" n.id
          else if callee.kind == "Identifier" && (lookupVar env callee.sym).isNone &&
              ((declOf c callee).any (·.kind == "FunctionDeclaration")) then
            -- an ordinary function used as a constructor: its prototype object and its `this` are not modelled
            refuse "js.refused.new-constructor-function" n.id
          else if fromOtherProgram c callee then refuse "js.refused.class-in-other-program" n.id
          else refuse "js.refused.new-expression" n.id
        | [] => refuse "js.refused.new-expression" n.id
  termination_by structural fuel

/-- Whether a parameter is a rest parameter (`...xs`). -/
def isRestParam (t : Tree) (p : NodeRec) : Bool :=
  (valueKids t p.id).any (·.kind == "DotDotDotToken")

/-- Whether a function declares a rest parameter. -/
def hasRestParam (t : Tree) (f : NodeRec) : Bool :=
  (runtimeParams t f).any (isRestParam t)

/-- The symbol of a rest parameter's name; a pattern is refused. -/
def restSym (t : Tree) (p : NodeRec) : TM Nat :=
  match (valueKids t p.id).filter (fun x => !x.kind.endsWith "Token") with
  | [nm] => if nm.kind == "Identifier" && nm.sym != 0 then pure nm.sym else refuse "js.refused.rest-pattern" p.id
  | _ => refuse "js.refused.rest-parameter" p.id

/-- The destructuring parameters of a callback, in order: each binds its pattern from its synthetic symbol (as `prologue`
does for a function; a callback has no defaults or rest parameter, which are refused by the callers). -/
def cbPatterns (fuel : Nat) (c : Ctx) (env : Env) (ps : List NodeRec) (k : Cont) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 =>
  match ps with
  | [] => k env
  | p :: rest => do
    let t := c.t
    match (valueKids t p.id).filter (fun x => !x.kind.endsWith "Token" && !isModifierKw x.kind) with
    | [nm] =>
      if nm.kind == "ObjectBindingPattern" || nm.kind == "ArrayBindingPattern" then do
        nullishSource c p p.id
        bindPattern fuel c env nm (6000000 + p.id) (fun env' => cbPatterns fuel c env' rest k)
      else cbPatterns fuel c env rest k
    | _ => refuse "js.refused.parameter-shape" p.id
  termination_by structural fuel

/-- A callback closure: an arrow function of at most `arity` parameters, as a kernel function over values. -/
def callback (fuel : Nat) (c : Ctx) (env : Env) (f : NodeRec) (arity : Nat) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let t := c.t
        if f.kind != "ArrowFunction" && f.kind != "FunctionExpression" then refuse "js.refused.callback-shape" f.id
        else
          let kids := t.children f.id
          if kids.any (·.kind == "AsyncKeyword") || kids.any (·.kind == "AsteriskToken") then refuse "js.refused.callback-async" f.id
          else
            let params := runtimeParams t f
            if params.any (isRestParam t) then refuse "js.refused.rest-parameter" f.id
            else if params.length > arity then refuse "js.refused.callback-arity" f.id
            else if capturesMutable c env f.id then refuse "js.refused.closure-captures-mutable" f.id
            else
              let mut psyms : List Nat := []
              for p in params do
                match valueKids t p.id with
                | [nm] =>
                  if nm.kind == "Identifier" && nm.sym != 0 then psyms := psyms ++ [nm.sym]
                  -- a destructuring parameter: its value is bound to the parameter's synthetic symbol, then the pattern
                  -- binds its names (`prologue`, as for a function)
                  else if nm.kind == "ObjectBindingPattern" || nm.kind == "ArrayBindingPattern" then
                    psyms := psyms ++ [6000000 + p.id]
                  else refuse "js.refused.parameter-shape" p.id
                | _ => refuse "js.refused.parameter-shape" p.id
              let psyms2 := psyms ++ List.replicate (arity - psyms.length) 0
              let envIn : Env := psyms2.foldl (fun (acc : Env) (s : Nat) => (s, Sh.val) :: (0, Sh.val) :: acc) env
              let c' := { c with pure := true, eff := [], loops := [], catchT := none, retHook := none, isAsync := false, heap := false, gen := false, closers := [], readHeap := c.heap || c.readHeap }
              let saved ← get
              set ({} : Flags)
              let bodyK : Env → TM Expr := fun envP =>
                match kids.find? (·.kind == "Block") with
                | some b => stmts fuel c' envP (t.children b.id) (fun _ => pure undefV)
                | none =>
                  match (valueKids t f.id).filter (fun k => k.kind != "Parameter" && !k.kind.endsWith "Token" && k.kind != "AsyncKeyword") with
                  | [b] => do
                    let (be, bsh) ← expr fuel c' envP b.id
                    pure (toVal be bsh)
                  | _ => refuse "js.refused.callback-shape" f.id
              let body ← cbPatterns fuel c' envIn params bodyK
              let used ← get
              set saved
              if used.throws || used.host || used.heap then refuse "js.refused.callback-effect" f.id
              else return fnChain (List.replicate arity valueTy) [] valueTy body
  termination_by structural fuel

/-- A call. Calls of a function that may throw, and host calls, are returned with `needsCheck`. -/
def callExpr (fuel : Nat) (c : Ctx) (env : Env) (n : NodeRec) : TM CallRes :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let t := c.t
        match valueKids t n.id with
        | [] => refuse "js.refused.call-expression" n.id
        | callee :: args =>
          let calleeName : Option NodeRec :=
            if callee.kind == "Identifier" && (lookupVar env callee.sym).isNone then some callee
            else if callee.kind == "PropertyAccessExpression" then
              match t.children callee.id with
              | [_, m] => if m.kind == "Identifier" then some m else none
              | _ => none
            else none
          requireBinding c env callee
          let direct : Option Callee ←
            if callee.kind == "PropertyAccessExpression" then do
              match namespaceBinding? c env callee with
              | some (_, d) =>
                -- A module namespace is the actual receiver, never undefined.
                if d.kind == "FunctionDeclaration" && (declarationReceiver t d || usesThis t d) then
                  refuse "js.refused.namespace-receiver" n.id
                calleeOfDecl c (some d)
              | none => pure none
            else calleeOfDecl c (calleeName.bind (declOf c))
          match direct with
          | some ce =>
            if c.pure && (ce.throws || ce.host || ce.heap) then refuse "js.refused.callback-effect" n.id
            else
              let mut es : List (Bool × Expr) := []
              for a in args do
                if a.kind == "SpreadElement" then
                  match valueKids t a.id with
                  | [x] =>
                    let (xe, xsh) ← expr fuel c env x.id
                    -- Spreads must already have been fully consumed by ArgumentListEvaluation.
                    if (lookupVar env (preSlot x.id)).isNone then refuse "js.refused.unprepared-spread" a.id
                    let xv ← if c.heap && !ce.heap && t.mayBeObject x
                      then do pure (libApp3 "js.heap.demote" (toVal xe xsh) (← heapVar env) (intLit 16))
                      else pure (toVal xe xsh)
                    es := es ++ [(true, xv)]
                  | _ => refuse "js.refused.spread-element" a.id
                else
                  let (ae, ash) ← expr fuel c env a.id
                  -- a function that does not thread the heap reads an object argument as a value
                  let ve ← if c.heap && !ce.heap && t.mayBeObject a
                    then do pure (libApp3 "js.heap.demote" (toVal ae ash) (← heapVar env) (intLit 16))
                    else pure (toVal ae ash)
                  es := es ++ [(false, ve)]
              let es2 ←
                if ce.restParam then do
                  -- the fixed parameters take the first arguments; the rest parameter is the array of the others, a
                  -- spread among them appended element by element
                  let k := ce.arity - 1
                  if (es.take k).any (·.1) then refuse "js.refused.spread-element" n.id
                  let fixed := (es.take k).map (·.2)
                  let raw := (es.drop k).foldl
                    (fun (acc : Expr) (x : Bool × Expr) =>
                      if x.1 then libApp2 "js.lib.restConcat" acc x.2 else .prim (.arrPush valueTy) [acc, x.2])
                    (.prim (.arrEmpty valueTy) [])
                  pure (fixed ++ List.replicate (k - fixed.length) undefV ++ [raw])
                else do
                  -- a spread anywhere: the arguments flatten into one array, as an array literal does (`js.lib.arrSpread` for a
                  -- spread, `js.lib.push` for the rest), and parameter i is its element i (undefined past its end; extra
                  -- elements are ignored, as the callee has no `arguments`). The flattened array is an expression of the
                  -- arguments, so it repeats for each parameter: the arguments are slots or pure values here.
                  if es.any (·.1) then do
                    let flatE := es.foldl (fun (acc : Expr) (x : Bool × Expr) =>
                      if x.1 then libApp2 "js.lib.arrSpread" acc x.2 else libApp2 "js.lib.push" acc x.2) emptyArr
                    let vs ← ((List.range ce.arity).map Int.ofNat : List Int).mapM fun i =>
                      match bitsOfInt (i : Int) with
                      | some b => pure (libApp2 "js.lib.arrAt" flatE (f64 b))
                      | none => refuse "js.refused.spread-element" n.id
                    pure vs
                  else
                    let vs := es.map (·.2)
                    pure ((vs.take ce.arity) ++ List.replicate (ce.arity - (vs.take ce.arity).length) undefV)
              if ce.host then markHost
              if ce.throws then markThrows
              if ce.heap then
                markHeap
                if c.heap then
                  let hv ← heapVar env
                  return { e := appChain (.ref ce.defId []) (es2 ++ [hv]), sh := .val, needsCheck := true, heapRes := true }
                else
                  -- a caller of a function that threads the heap threads it too: the next round translates it so
                  return { e := appChain (.ref ce.defId []) es2, sh := .val, needsCheck := false }
              else if promoteCallResult c n ce then
                -- the objects a value function answers are new: they get identities on the heap
                markHeap
                markThrows
                return { e := libApp2 "js.heap.promoteDeep" (appChain (.ref ce.defId []) es2) (← heapVar env), sh := .val,
                         needsCheck := true, heapRes := true }
              else
                return { e := appChain (.ref ce.defId []) es2, sh := .val, needsCheck := ce.throws }
          | none =>
            -- a call across the host boundary is made only where its request is sequenced (`hostEffE`, WG-6643)
            if hostish c env callee && !modelledStringCall c n then refuse "js.refused.host-access-position" n.id else
            match callee.kind with
            | "Identifier" => globalCall fuel c env n callee args
            | "PropertyAccessExpression" =>
              match t.children callee.id with
              | [o, m] => methodCall fuel c env n o m args
              | _ => refuse "js.refused.call-expression" n.id
            | "ImportKeyword" =>
              -- a dynamic import in a position the effect sequencing does not reach: in a pure callback it is a
              -- callback effect; elsewhere it is a host request out of its sequenced position (hostEffE carries it)
              if c.pure then refuse "js.refused.callback-effect" n.id else refuse "js.refused.host-access-position" n.id
            | _ => refuse "js.refused.call-expression" n.id
  termination_by structural fuel

/-- The ambient functions: `String`, `Number`, `Boolean`, `isNaN`, `isFinite`, ... (a host function is a request, made by
`hostEffE`, never here). -/
def globalCall (fuel : Nat) (c : Ctx) (env : Env) (n callee : NodeRec) (args : List NodeRec) : TM CallRes :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let t := c.t
        if !isAmbient t callee then unavailableCall c callee n.id
        else if isErrCtor c env callee then
          -- Calling a native Error constructor without new has the same
          -- CreateFromConstructor / message / options behavior. Sequence
          -- operands in the ordinary call path and share the constructor.
          let (e, sh) ← newExpr fuel c env n
          return { e, sh, needsCheck := false }
        else
          let name := t.symName callee.sym
          let one (k : Expr → Sh → TM (Expr × Sh)) : TM CallRes := do
            match args with
            | [a] =>
              let (ae, ash) ← expr fuel c env a.id
              let (e, sh) ← k ae ash
              return { e := e, sh := sh, needsCheck := false }
            | _ => refuse "js.refused.call-arity" n.id
          match name with
          | "String" =>
            match args with
            | [] => return { e := strLitE #[], sh := .str, needsCheck := false }
            | _ => one fun ae ash => pure (toStrOf ae ash, .str)
          | "Number" =>
            match args with
            | [] => return { e := fZero, sh := .num, needsCheck := false }
            | _ => one fun ae ash => do pure (← toNum ae ash n.id, .num)
          | "Boolean" => one fun ae ash => do pure (← truthy ae ash, .bool)
          | "isNaN" => one fun ae ash => do pure (libApp1 "js.lib.isNaN" (← toNum ae ash n.id), .bool)
          | "isFinite" => one fun ae ash => do pure (libApp1 "js.lib.isFinite" (← toNum ae ash n.id), .bool)
          | "parseFloat" => one fun ae ash => do
            pure (libApp1 "js.lib.parseFloat" (← asStr ae ash n.id), .num)
          | "parseInt" =>
            -- the decimal form only: `parseInt(s, 10)` (a missing radix reads `0x` prefixes, which is not modelled)
            if let [a, r] := args then
              if r.kind == "NumericLiteral" && ((t.literal? r.id).map unitsStr == some "10") then do
                let (ae, ash) ← expr fuel c env a.id
                pure { e := libApp1 "js.lib.parseIntDec" (← asStr ae ash n.id), sh := .num, needsCheck := false }
              else refuse "js.refused.builtin-parse-int" n.id
            else refuse "js.refused.builtin-parse-int" n.id
          | "BigInt" => one fun ae ash => do pure (libApp1 "js.lib.bigFromV" (toVal ae ash), .val)
          | "encodeURI" | "encodeURIComponent" | "decodeURI" | "decodeURIComponent" =>
            -- `Encode` / `Decode` of ECMA-262 19.2.6 (`TypeScriptPlugin.JsUri`); a malformed string is a thrown URIError
            match args with
            | [a] => do
              let (ae, ash) ← expr fuel c env a.id
              markThrows
              return { e := libApp2 (if name.startsWith "enc" then "js.uri.encode" else "js.uri.decode")
                         (toStrOf ae ash) (boolLit (name == "encodeURI" || name == "decodeURI")), sh := .val, needsCheck := true }
            | _ => refuse "js.refused.call-arity" n.id
          | _ => refuse ("js.refused.builtin-" ++ kebab name) n.id
  termination_by structural fuel

/-- A handler of a promise reaction in a function that does not thread the heap, as a kernel function (WG-6976):
an inline closure (`callback`, arity `arity`), wrapped when it names a function of the program that does not thread
the heap and takes no rest parameter, or the pass-through `missing` when the argument is absent or a literal
(non-callable handlers pass through in ECMA-262 27.2.5.3). Any other function value is refused by name, as for
`map`. -/
def promiseHandlerV (fuel : Nat) (c : Ctx) (env : Env) (arity : Nat) (missing : Expr) (a : NodeRec) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let t := c.t
        let litKinds : List String :=
          ["NumericLiteral", "StringLiteral", "NoSubstitutionTemplateLiteral", "TrueKeyword", "FalseKeyword",
           "NullKeyword", "UndefinedKeyword"]
        if a.kind == "ArrowFunction" || a.kind == "FunctionExpression" then callback fuel c env a arity
        else if litKinds.contains a.kind then pure missing
        else if a.kind == "Identifier" && (lookupVar env a.sym).isNone && isAmbient t a &&
            t.symName a.sym == "undefined" then pure missing
        else if a.kind == "Identifier" && (lookupVar env a.sym).isNone then
          match (← calleeOfDecl c (declOf c a)) with
          | some ce =>
            if ce.heap || ce.host || ce.restParam then refuse "js.refused.function-value" a.id
            else pure (fnChain [valueTy] [] valueTy (appChain (.ref ce.defId []) (padArgs [.var 0] ce.arity)))
          | none => refuse "js.refused.function-value" a.id
        else refuse "js.refused.function-value" a.id
  termination_by structural fuel

/-- `p.then(...)`, `p.catch(...)` and `p.finally(...)` on a receiver typed `Promise<...>` (WG-6976,
`TypeScriptPlugin.JsPromise`): with the heap, the handler values are the arguments (already sequenced by
`genCall` where the call stands) and the reaction is `js.heap.promiseThen`/`promiseFinally` (the host-lifted copy
when a handler may make host requests); without it, the handlers are kernel functions and the reaction is
`js.lib.promiseThenV`/`promiseFinallyV`, a missing handler being the identity or the re-thrower. -/
def promiseMethod (fuel : Nat) (c : Ctx) (env : Env) (n o : NodeRec) (name : String) (args : List NodeRec) : TM CallRes :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let maxArgs := if name == "then" then 2 else 1
        if args.length > maxArgs then refuse "js.refused.call-arity" n.id
        else
          let (re, rsh) ← expr fuel c env o.id
          let recvV := toVal re rsh
          if c.heap then
            let handlerV : Option NodeRec → TM Expr
              | none => pure undefV
              | some a => do
                let (ae, ash) ← expr fuel c env a.id
                pure (toVal ae ash)
            let onF ← if name == "catch" then pure undefV else handlerV (args.head?)
            let onR ← if name == "then" then handlerV (args[1]?) else if name == "catch" then handlerV (args.head?) else pure undefV
            markHeap
            markThrows
            let hv ← heapVar env
            if name == "finally" then
              let nm ← hofName c args "js.heap.promiseFinally"
              return { e := libAppN nm [recvV, onF, hv], sh := .val, needsCheck := true, heapRes := true }
            else
              let nm ← hofName c args "js.heap.promiseThen"
              return { e := libAppN nm [recvV, onF, onR, hv], sh := .val, needsCheck := true, heapRes := true }
          else if name == "finally" then
            let onF ← match args.head? with
              | none => pure (.ref "js.lib.promiseId" [])
              | some a => promiseHandlerV fuel c env 0 (.ref "js.lib.promiseId" []) a
            pure { e := libApp2 "js.lib.promiseFinallyV" recvV onF, sh := .val, needsCheck := false }
          else
            let onF ← if name == "catch" then pure (.ref "js.lib.promiseId" [])
              else match args.head? with
                | none => pure (.ref "js.lib.promiseId" [])
                | some a => promiseHandlerV fuel c env 1 (.ref "js.lib.promiseId" []) a
            let onR ← if name == "then" then (match args[1]? with
                | none => pure (.ref "js.lib.promiseThrow" [])
                | some a => promiseHandlerV fuel c env 1 (.ref "js.lib.promiseThrow" []) a)
              else match args.head? with
                | none => pure (.ref "js.lib.promiseThrow" [])
                | some a => promiseHandlerV fuel c env 1 (.ref "js.lib.promiseThrow" []) a
            pure { e := libAppN "js.lib.promiseThenV" [recvV, onF, onR], sh := .val, needsCheck := false }
  termination_by structural fuel

/-- A method call `o.m(args)`: `Math.*`, `Number.*`, and the methods of strings, arrays and sets. -/
def methodCall (fuel : Nat) (c : Ctx) (env : Env) (n o m : NodeRec) (args : List NodeRec) : TM CallRes :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let t := c.t
        let name := t.nameOf m
        let done (e : Expr) (sh : Sh) : TM CallRes := pure { e := e, sh := sh, needsCheck := false }
        let numArg (a : NodeRec) : TM Expr := do
          let (ae, ash) ← expr fuel c env a.id
          toNum ae ash a.id
        let ambientName := if o.kind == "Identifier" && (lookupVar env o.sym).isNone && isAmbient t o then t.symName o.sym else ""
        -- a member of a namespace import that is not a translated function (a call of a function that did not translate)
        if isNamespaceRef c env o then unavailableCall c m n.id
        else if ambientName == "Math" then
          -- A context without heap access cannot assume an intact namespace.
          refuse "js.refused.math-builtin" n.id
        else if ambientName == "Number" then
          match name, args with
          | "isInteger", [a] =>
            let (ae, ash) ← expr fuel c env a.id
            done (libApp1 "js.lib.isIntegerV" (toVal ae ash)) .bool
          | "isFinite", [a] =>
            let (ae, ash) ← expr fuel c env a.id
            done (libApp1 "js.lib.isFiniteV" (toVal ae ash)) .bool
          | "isSafeInteger", [a] =>
            let (ae, ash) ← expr fuel c env a.id
            done (libApp1 "js.lib.isSafeIntegerV" (toVal ae ash)) .bool
          | "isNaN", [a] =>
            let (ae, ash) ← expr fuel c env a.id
            done (libApp1 "js.lib.isNaNV" (toVal ae ash)) .bool
          | _, _ => refuse "js.refused.number-builtin" n.id
        else if ambientName == "Date" then
          -- `Date.parse(text)` (the ISO forms, D20) and `Date.UTC(...)` (ECMA-262 21.4.3); `Date.now()` reads the host clock
          match name, args with
          | "parse", [a] => do
            let (ae, ash) ← expr fuel c env a.id
            done (libApp1 "js.date.parseValue" (toVal ae ash)) .num
          | "UTC", [] => done fNaN .num
          | "UTC", _ => do
            let vals ← args.mapM numArg
            if vals.length > 7 then refuse "js.refused.call-arity" n.id
            else done (libAppN "js.date.ctor7" (vals ++ dateDefaults.drop vals.length)) .num
          | "now", _ => refuse "js.refused.date-clock" n.id
          | _, _ => refuse "js.refused.date-builtin" n.id
        else if ambientName == "String" && name == "fromCharCode" then
          -- each argument is ToUint16 of its ToNumber, as a one-unit string, concatenated in order
          match args with
          | [] => done (strLitE #[]) .str
          | a :: rest => do
            let mut parts : List Expr := [libApp1 "js.lib.fromCharCode1" (← numArg a)]
            for r in rest do parts := parts ++ [libApp1 "js.lib.fromCharCode1" (← numArg r)]
            match parts with
            | p :: ps => done (ps.foldl (fun acc q => .prim .bytesConcat [acc, q]) p) .str
            | [] => done (strLitE #[]) .str
        else if ambientName == "Object" && ["keys", "entries"].contains name then
          -- the enumerable own string keys (and their values, or pairs) of an object on the heap
          match args with
          | [a] =>
            if !c.heap then refuse "js.refused.object-keys" n.id
            else do
              let (ae, ash) ← expr fuel c env a.id
              let hv ← heapVar env
              let fn := if name == "keys" then "js.forIn.keysOwn" else "js.forIn.entriesOwn"
              done (libApp2 fn (toVal ae ash) hv) .val
          | _ => refuse "js.refused.call-arity" n.id
        else if ambientName == "Promise" && name == "resolve" && args.length ≤ 1 && !args.any (·.kind == "SpreadElement") then
          -- `Promise.resolve(v)` (WG-6752): the promise of `v` (`js.heap.promiseResolve`), which reads `then` of an object;
          -- without the heap an object is a value of the model, whose `then` is not read, so it is refused
          if !c.heap then refuse "js.refused.promise-resolve" n.id
          else do
            let ve ← match args with
              | [a] => do
                let (ae, ash) ← expr fuel c env a.id
                pure (toVal ae ash)
              | _ => pure undefV
            let hv ← heapVar env
            markHeap
            markThrows
            return { e := libApp2 "js.heap.promiseResolve" ve hv, sh := .val, needsCheck := true, heapRes := true }
        else if ambientName == "Promise" && name == "reject" && args.length ≤ 1 && !args.any (·.kind == "SpreadElement") then
          -- `Promise.reject(reason)` (WG-6976): a rejected promise of the reason as it is; like
          -- `Promise.resolve`, sequenced with the heap threaded (`genCall`)
          if !c.heap then refuse "js.refused.promise-reject" n.id
          else do
            let ve ← match args with
              | [a] => do
                let (ae, ash) ← expr fuel c env a.id
                pure (toVal ae ash)
              | _ => pure undefV
            markHeap
            return { e := rejV ve, sh := .val, needsCheck := false }
        else if ambientName == "Promise" && name == "all" && args.length == 1 && !args.any (·.kind == "SpreadElement") then
          -- `Promise.all(iterable)` (WG-6976): the elements resolved in iteration order, the values
          -- collected in that order, the first rejection in that order kept
          match args with
          | [a] =>
            let (ae, ash) ← expr fuel c env a.id
            if c.heap then
              markHeap
              markThrows
              return { e := libApp2 "js.heap.promiseAll" (toVal ae ash) (← heapVar env), sh := .val, needsCheck := true, heapRes := true }
            else
              done (libApp1 "js.lib.promiseAllV" (toVal ae ash)) .val
          | _ => refuse "js.refused.call-arity" n.id
        else if ambientName == "Promise" then refuse "js.refused.promise-interleave" n.id
        else if protoNames.contains name && !(name == "toString" && args.isEmpty) then refuse "js.refused.prototype-property" n.id
        else if promiseMethodName name && promiseTyped c o then
          promiseMethod fuel c env n o name args
        else if o.kind == "RegularExpressionLiteral" then refuse "js.refused.regexp-effect-context" n.id
        else
          let (re0, rsh) ← expr fuel c env o.id
          let re ← if c.heap && rsh == .val && ["map", "filter", "reduce", "join", "includes", "flatMap", "findLast", "find"].contains name
            then do pure (libApp2 "js.heap.toArr" re0 (← heapVar env)) else pure re0
          let strArg (a : NodeRec) : TM Expr := do
            let (ae, ash) ← expr fuel c env a.id
            asStr ae ash a.id
          match name, args with
          | "replace", [p, _] | "search", [p] | "match", [p] =>
            refuse (if p.kind == "RegularExpressionLiteral" then "js.refused.regexp-effect-context"
              else "js.refused.method-" ++ kebab name) n.id
          | "padStart", [a] => do
            let rs ← asStr re rsh o.id
            done (libApp3 "js.lib.padStart" rs (← numArg a) (strLitE (asciiUnits " "))) .str
          | "padStart", [a, f] => do
            let rs ← asStr re rsh o.id
            done (libApp3 "js.lib.padStart" rs (← numArg a) (← strArg f)) .str
          | "slice", [a] =>
            if rsh == .str then do done (libApp3 "js.lib.slice" re (← numArg a) fPosInf) .str
            else if rsh == .val then do done (libApp3 "js.lib.sliceV" re (← numArg a) fPosInf) .val
            else refuse "js.refused.slice-receiver" n.id
          | "slice", [a, b] =>
            if rsh == .str then do done (libApp3 "js.lib.slice" re (← numArg a) (← numArg b)) .str
            else if rsh == .val then do done (libApp3 "js.lib.sliceV" re (← numArg a) (← numArg b)) .val
            else refuse "js.refused.slice-receiver" n.id
          | "startsWith", [a] => do done (libApp2 "js.lib.startsWith" (← asStr re rsh o.id) (← strArg a)) .bool
          | "endsWith", [a] => do done (libApp2 "js.lib.endsWith" (← asStr re rsh o.id) (← strArg a)) .bool
          | "split", [a] =>
            if a.kind == "RegularExpressionLiteral" then refuse "js.refused.regexp-effect-context" n.id
            else do done (libApp2 "js.lib.split" (← asStr re rsh o.id) (← strArg a)) .val
          | "toLowerCase", _ | "toUpperCase", _ | "charAt", _ | "at", _ | "lastIndexOf", _ => do
            unless checkedStringMethod c o m do refuse ("js.refused.method-" ++ kebab name) n.id
            if c.hostB.unstableAt n.file "String" then refuse "js.refused.string-prototype" n.id
            let s ← asStr re rsh o.id
            -- Generic ToNumber can execute a user hook or reject a BigInt.
            -- Only a numeric index has the side-effect-free conversion here.
            let indexArg (a : NodeRec) : TM Expr := do
              let (ae, ash) ← expr fuel c env a.id
              match ash with
              | .num => pure ae
              | .val => pure (libApp1 "js.lib.unNum" ae)
              | _ => refuse "js.refused.string-index" a.id
            match name, args with
            | "toLowerCase", [] | "toUpperCase", [] =>
              done (libApp2 "js.lib.defaultCase" s (boolLit (name == "toUpperCase"))) .str
            | "charAt", [] | "at", [] =>
              done (libApp3 "js.lib.unitAt" s fZero (boolLit (name == "at"))) .val
            | "charAt", [a] | "at", [a] => do
              done (libApp3 "js.lib.unitAt" s (← indexArg a) (boolLit (name == "at"))) .val
            | "lastIndexOf", [p] => do
              done (ofInt (libApp3 "js.lib.lastIndexOf" s (← strArg p) fPosInf)) .num
            | "lastIndexOf", [p, a] => do
              done (ofInt (libApp3 "js.lib.lastIndexOf" s (← strArg p) (← indexArg a))) .num
            | _, _ => refuse "js.refused.call-arity" n.id
          | "trim", [] => do done (libApp1 "js.lib.trim" (← asStr re rsh o.id)) .str
          | "trimStart", [] => do done (libApp1 "js.lib.trimStartStr" (← asStr re rsh o.id)) .str
          | "trimEnd", [] => do done (libApp1 "js.lib.trimEndStr" (← asStr re rsh o.id)) .str
          | "repeat", [a] => do done (libApp2 "js.lib.strRepeat" (← asStr re rsh o.id) (← numArg a)) .str
          | "codePointAt", [a] => do done (libApp2 "js.lib.codePointAtStr" (← asStr re rsh o.id) (← numArg a)) .val
          | "includes", [a] =>
            if rsh == .str then do done (libApp2 "js.lib.strIncludes" re (← strArg a)) .bool
            else
              let (ae, ash) ← expr fuel c env a.id
              done (libApp2 "js.lib.includesV" (toVal re rsh) (toVal ae ash)) .bool
          | "has", [a] =>
            let (ae, ash) ← expr fuel c env a.id
            done (libApp2 "js.lib.setHas" (toVal re rsh) (toVal ae ash)) .bool
          | "join", [] => done (libApp2 "js.lib.arrJoin" (toVal re rsh) (strLitE (asciiUnits ","))) .str
          | "join", [a] => do done (libApp2 "js.lib.arrJoin" (toVal re rsh) (← strArg a)) .str
          | "map", [f] =>
            if conversionFold t env name f then do
              let body : Expr := match t.symName f.sym with
                | "Number" => numV (libApp1 "js.lib.toNumber" (.var 0))
                | _ => boolV (libApp1 "js.lib.truthyVal" (.var 0))
              done (libApp2 "js.lib.arrMap1" (toVal re rsh) (fnChain [valueTy] [] valueTy body)) .val
            else if f.kind == "ArrowFunction" || f.kind == "FunctionExpression" then
              let ps := runtimeParams t f
              let ar := if ps.length ≥ 2 then 2 else 1
              let cb ← callback fuel c env f ar
              done (libApp2 (if ar == 2 then "js.lib.arrMap2" else "js.lib.arrMap1") (toVal re rsh) cb) .val
            else refuse "js.refused.function-value" f.id
          | "filter", [f] =>
            if conversionFold t env name f then
              done (libApp1 "js.lib.arrFilterTruthy" (toVal re rsh)) .val
            else if f.kind == "ArrowFunction" || f.kind == "FunctionExpression" then
              let cb ← callback fuel c env f 1
              done (libApp2 "js.lib.arrFilter1" (toVal re rsh) cb) .val
            else refuse "js.refused.function-value" f.id
          | "reduce", [f, init] =>
            if f.kind == "ArrowFunction" || f.kind == "FunctionExpression" then
              -- a callback of three parameters also takes the element's index (`js.lib.arrReduceI`)
              let ar := if paramCount t f ≥ 3 then 3 else 2
              let cb ← callback fuel c env f ar
              let (ie, ish) ← expr fuel c env init.id
              done (libApp3 (if ar == 3 then "js.lib.arrReduceI" else "js.lib.arrReduce") (toVal re rsh) cb (toVal ie ish)) .val
            else refuse "js.refused.function-value" f.id
          | "reduce", [f] =>
            if f.kind == "ArrowFunction" || f.kind == "FunctionExpression" then
              -- a callback of three parameters also takes the element's index (`js.lib.arrReduce1I`)
              let ar := if paramCount t f ≥ 3 then 3 else 2
              let cb ← callback fuel c env f ar
              -- on an empty array the call throws a TypeError (a thrown completion): the statement that holds it checks
              markThrows
              let lib := if ar == 3 then "js.lib.arrReduce1I" else "js.lib.arrReduce1"
              return { e := libApp2 lib (toVal re rsh) cb, sh := .val, needsCheck := true }
            else refuse "js.refused.function-value" f.id
          | "findLast", [f] =>
            if f.kind == "ArrowFunction" || f.kind == "FunctionExpression" then
              let cb ← callback fuel c env f 1
              done (libApp2 "js.lib.arrFindLast1" (toVal re rsh) cb) .val
            else refuse "js.refused.function-value" f.id
          | "find", f :: rest =>
            -- `a.find(pred[, thisArg])`: a predicate literal translated inline (a pure fold, `js.lib.arrFind1`/`2`/`3`
            -- by the parameters it takes, of the three `find` passes); a predicate that is not a literal, or that
            -- reads a `this` of its own, is the heap path's (`js.heap.findF`) or refused here as elsewhere
            if rest.length > 1 then refuse "js.refused.call-arity" n.id
            else if f.kind != "ArrowFunction" && f.kind != "FunctionExpression" then refuse "js.refused.function-value" f.id
            else if f.kind == "FunctionExpression" && usesThis t f then refuse "js.refused.closure-this" f.id
            else do
              match rest with
              | [th] =>
                -- the `thisArg` is not used: an arrow takes no `this`, and a function expression that does not
                -- read `this` here has no use for it. Only an effect-free `thisArg` reaches this arm (fixture
                -- `array-find` f10) and is evaluated and unused; an effectful or throwing one refuses the whole
                -- function with `js.refused.function-value` at the predicate before this arm is read, and
                -- `thisArg` is threaded only in the heap form (`js.heap.findF`)
                let (_, _) ← expr fuel c env th.id
                pure ()
              | _ => pure ()
              let ps := runtimeParams t f
              let ar := if ps.length ≥ 3 then 3 else if ps.length == 2 then 2 else 1
              let cb ← callback fuel c env f ar
              let lib := match ar with | 3 => "js.lib.arrFind3" | 2 => "js.lib.arrFind2" | _ => "js.lib.arrFind1"
              done (libApp2 lib (toVal re rsh) cb) .val
          | "find", [] => refuse "js.refused.call-arity" n.id
          | "flatMap", [f] =>
            if f.kind == "ArrowFunction" || f.kind == "FunctionExpression" then
              let cb ← callback fuel c env f 1
              done (libApp2 "js.lib.arrFlatMap1" (toVal re rsh) cb) .val
            else refuse "js.refused.function-value" f.id
          -- the Date methods (WG-6651): getters read the time value, `toISOString` throws a RangeError for an invalid date
          | "getTime", [] | "getFullYear", [] | "getUTCFullYear", [] | "getMonth", [] | "getUTCMonth", [] | "getDate", []
          | "getUTCDate", [] | "getDay", [] | "getUTCDay", [] | "getHours", [] | "getUTCHours", [] | "getMinutes", []
          | "getUTCMinutes", [] | "getSeconds", [] | "getUTCSeconds", [] | "getMilliseconds", []
          | "getUTCMilliseconds", [] | "getTimezoneOffset", [] => do
            let tv := libApp1 "js.date.unwrap" (toVal re rsh)
            done (if name == "getTime" then tv else libApp1 (dateGetterDef name) tv) .num
          | "toISOString", [] => do
            markThrows
            pure { e := libApp1 "js.date.toISOString" (libApp1 "js.date.unwrap" (toVal re rsh)), sh := .val, needsCheck := true }
          | "toUTCString", [] => do done (libApp1 "js.date.toUTCString" (libApp1 "js.date.unwrap" (toVal re rsh))) .str
          | "setTime", _ | "setMilliseconds", _ | "setSeconds", _ | "setMinutes", _ | "setHours", _ | "setDate", _
          | "setMonth", _ | "setFullYear", _ | "setUTCMilliseconds", _ | "setUTCSeconds", _ | "setUTCMinutes", _
          | "setUTCHours", _ | "setUTCDate", _ | "setUTCMonth", _ | "setUTCFullYear", _ =>
            dateSetE fuel c env n o re rsh name args
          | "substring", [a] => do
            done (libApp3 "js.lib.substring" (← asStr re rsh o.id) (← numArg a) fPosInf) .str
          | "substring", [a, b] => do
            done (libApp3 "js.lib.substring" (← asStr re rsh o.id) (← numArg a) (← numArg b)) .str
          | "indexOf", [p] => do
            done (ofInt (libApp3 "js.lib.indexFrom" (← asStr re rsh o.id) (← strArg p) (intLit 0))) .num
          | "indexOf", [p, x] => do
            done (ofInt (libApp3 "js.lib.indexOfFrom" (← asStr re rsh o.id) (← strArg p) (← numArg x))) .num
          | "charCodeAt", [a] => do
            done (libApp2 "js.lib.charCodeAt" (← asStr re rsh o.id) (← numArg a)) .num
          | "replaceAll", [p, r] =>
            if p.kind == "RegularExpressionLiteral" then refuse "js.refused.method-replace-all" n.id
            else if r.kind == "StringLiteral" || r.kind == "NoSubstitutionTemplateLiteral" then do
              let some u := t.literal? r.id | refuse "js.refused.literal-text" r.id
              -- a `$` in the replacement is a replacement pattern (`$&`, `$1`): not modelled
              if u.contains 36 then refuse "js.refused.replace-all-pattern" r.id
              else done (libApp3 "js.lib.replaceAll" (← asStr re rsh o.id) (← strArg p) (strLitE u)) .str
            else refuse "js.refused.replace-all-argument" r.id
          | "toFixed", [a] =>
            -- a number receiver; a value receiver must hold a number (`unNum` is a named runtime refusal otherwise)
            if rsh != .num && rsh != .val then refuse "js.refused.method-to-fixed" n.id
            else
              let digits : Option Nat :=
                if a.kind == "NumericLiteral" then (t.literal? a.id).map unitsStr |>.bind String.toNat? else none
              if let some f := digits then
                if f ≤ 20 then
                  done (libApp2 "js.lib.toFixed" (if rsh == .val then libApp1 "js.lib.unNum" re else re) (intLit f)) .str
                else refuse "js.refused.to-fixed-digits" a.id
              else refuse "js.refused.to-fixed-digits" a.id
          | "toString", [] => done (libApp1 "js.date.toStringOr" (toVal re rsh)) .str
          | "push", _ => refuse "js.refused.mutation-in-expression" n.id
          | "forEach", _ | "some", _ | "every", _ | "indexOf", _ | "concat", _ | "sort", _
          | "reverse", _ | "replace", _ | "replaceAll", _ | "match", _
          | "charCodeAt", _ | "substring", _ | "substr", _ | "toFixed", _ | "toISOString", _
          | "getTime", _ | "getDay", _ | "get", _ | "set", _ | "add", _ | "delete", _ =>
            refuse ("js.refused.method-" ++ kebab name) n.id
          | _, _ =>
            -- any other method: the value of the property, which must be a host function (a handle the host answered,
            -- WG-6643), called with the receiver as `this` (`js.host.methodV`; with the heap, `methodH`, which also invokes a
            -- function of the program). A method the declarations do not give to the host (an unmodelled built-in method of
            -- a value of the program) is refused by its name, never sent to the host. A method a program interface
            -- declares (`ifaceMethod`) is called through the invoker on the receiver's heap object, as a member's is.
            if c.heap && programMethod c o m name then
              let mut arr : Expr := emptyArr
              for a in args do
                if a.kind == "SpreadElement" then refuse "js.refused.spread-element" a.id
                let (ae, ash) ← expr fuel c env a.id
                arr := libApp2 "js.lib.push" arr (toVal ae ash)
              markHeap
              markThrows
              let hv ← heapVar env
              let fnE := libApp3 "js.heap.getV" (toVal re rsh) (strLitE (asciiUnits name)) hv
              modifyThe Reads (·.push (.property name))
              return { e := appChain (← invokerFor c (c.reach.props.contains name)) [fnE, toVal re rsh, arr, hv],
                       sh := .val, needsCheck := true, heapRes := true }
            else if !(hostish c env o || JsHost.hostMember c.hostB m) then refuse ("js.refused.method-" ++ kebab name) n.id
            else if c.pure then refuse "js.refused.callback-effect" n.id
            else
              let mut arr : Expr := emptyArr
              for a in args do
                if a.kind == "SpreadElement" then refuse "js.refused.spread-element" a.id
                let (ae, ash) ← expr fuel c env a.id
                arr := libApp2 "js.lib.push" arr (toVal ae ash)
              markHost
              markThrows
              let keyE := strLitE (asciiUnits name)
              if c.heap then
                return { e := libAppN "js.host.methodH" [toVal re rsh, keyE, arr, ← heapVar env], sh := .val, needsCheck := true,
                         heapRes := true }
              else return { e := libAppN "js.host.methodV" [toVal re rsh, keyE, arr], sh := .val, needsCheck := true }
  termination_by structural fuel

/-- A tagged template in a position where a call's result is bound or checked (`exprTop`, the effect path): the tag
is called as a call expression is (WG-6981), with the heap appended when the tag threads it (its answer is a
`js.Res`), a host-making tag marking the caller host-relative, and the objects a value tag answers get identities
on the heap of a heap-threading caller — including a module-cell initialiser (WG-6979). The strings array is a
fresh object: it is demoted to a value for a tag that does not thread the heap, as an object argument is. A
tagged template nested in another expression still refuses by name in the unchecked position. -/
def taggedTemplateHeap (fuel : Nat) (c : Ctx) (env : Env) (n : NodeRec) : TM CallRes :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let t := c.t
        match valueKids t n.id with
        | [tag0, tpl] =>
          let tag := tagTarget c env tag0
          if tag.id != (castFreeF 64 t tag0).id then
            let some (_, d) := namespaceBinding? c env (castFreeF 64 t tag0)
              | refuse "js.refused.tagged-template-tag" n.id
            if declarationReceiver t d || usesThis t d then refuse "js.refused.namespace-receiver" n.id
          if tag.kind != "Identifier" || (lookupVar env tag.sym).isSome then refuse "js.refused.tagged-template-tag" n.id
          else
            match declOf c tag, (← calleeOfDecl c (declOf c tag)) with
            | some d, some ce =>
              if (descendants t d.id).any (fun m => m.kind == "PropertyAccessExpression" &&
                  (t.children m.id).any (fun x => t.nameOf x == "raw")) then refuse "js.refused.tagged-template-raw" n.id
              else if tagLeaksStrings t d then refuse "js.refused.template-object-identity" n.id
              else do
                if ce.host then markHost
                let segs : List (Option NodeRec × Option NodeRec) ← pure (
                  if tpl.kind == "NoSubstitutionTemplateLiteral" then [(some tpl, none)]
                  else
                    match t.children tpl.id with
                    | head :: spans => (some head, none) :: spans.map (fun sp => match t.children sp.id with
                        | [e, lit] => (some lit, some e)
                        | _ => (none, none))
                    | [] => [])
                let mut strs : Expr := emptyArr
                let mut subs : List Expr := []
                for (lit, sub) in segs do
                  match lit with
                  | some l =>
                    let txt := match t.literal? l.id with | some u => u | none => #[]
                    strs := libApp2 "js.lib.push" strs (toVal (strLitE txt) .str)
                  | none => refuse "js.refused.template-span" n.id
                  match sub with
                  | some e =>
                    let (ee, esh) ← expr fuel c env e.id
                    subs := subs ++ [toVal ee esh]
                  | none => pure ()
                let strsV ←
                  if c.heap && !ce.heap then do pure (libApp3 "js.heap.demote" strs (← heapVar env) (intLit 16))
                  else pure strs
                let vs := strsV :: subs
                let args := directArgs ce vs
                if ce.heap && !c.heap then refuse "js.refused.call-position" n.id
                else if ce.heap then
                  markHeap
                  if ce.host then markHost
                  let hv ← heapVar env
                  return { e := appChain (.ref ce.defId []) (args ++ [hv]), sh := .val, needsCheck := true, heapRes := true }
                else if promoteCallResult c n ce then
                  markHeap
                  markThrows
                  if ce.host then markHost
                  return { e := libApp2 "js.heap.promoteDeep" (appChain (.ref ce.defId []) args) (← heapVar env), sh := .val,
                           needsCheck := true, heapRes := true }
                else do
                  if ce.throws then markThrows
                  if ce.host then markHost
                  return { e := appChain (.ref ce.defId []) args, sh := .val, needsCheck := ce.throws }
            | _, _ => refuse "js.refused.tagged-template-callee" n.id
        | _ => refuse "js.refused.tagged-template-shape" n.id
  termination_by structural fuel

/-- An expression in a position where a thrown completion can be checked: the right side of a declaration or an
assignment, a returned value, an expression statement. A call of a function that may throw, an `await` and a host
call are returned with `needsCheck`. -/
def exprTop (fuel : Nat) (c : Ctx) (env : Env) (id : Nat) : TM CallRes :=
  match lookupVar env (preSlot id), fuel with
  -- an operand already evaluated and bound at its slot: its value
  | some (i, sh), _ => pure { e := .var i, sh := sh, needsCheck := false }
  | none, 0 => refuse "js.refused.depth" 0
  | none, fuel + 1 => do
        let n ← nodeAt c.t id
        if (innermostQ c.t n).isSome then
          -- an optional chain: its short-circuit is translated by `expr`
          let (e, sh) ← expr fuel c env id
          return { e := e, sh := sh, needsCheck := false }
        else exprTopPlain fuel c env id
  termination_by structural fuel

def exprTopPlain (fuel : Nat) (c : Ctx) (env : Env) (id : Nat) : TM CallRes :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let t := c.t
        let n ← nodeAt t id
        match n.kind with
        | "ParenthesizedExpression" | "AsExpression" | "NonNullExpression" | "SatisfiesExpression" | "TypeAssertionExpression" =>
          match operandKids t n with
          | e :: _ => exprTop fuel c env e.id
          | [] => refuse "js.refused.empty-wrapper" id
        | "AwaitExpression" => refuse "js.refused.await-position" id
        | "CallExpression" => callExpr fuel c env n
        | "TaggedTemplateExpression" =>
          if !(match valueKids t id with | [tag, _] => isStringRawTag t env tag | _ => false) then
            taggedTemplateHeap fuel c env n
          else
            let (e, sh) ← expr fuel c env id
            return { e := e, sh := sh, needsCheck := false }
        | _ =>
          let (e, sh) ← expr fuel c env id
          return { e := e, sh := sh, needsCheck := false }
  termination_by structural fuel


/-- A statement list followed by the continuation. -/
def stmts (fuel : Nat) (c : Ctx) (env : Env) (ss : List NodeRec) (k : Cont) (firstInScope : Bool := true) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 =>
        match ss with
        | [] => k env
        | s :: rest =>
          let run (e : Env) := stmt fuel c e s (fun env' => stmts fuel c env' rest k false)
          if firstInScope then enterBlock c env ss run else run env
  termination_by structural fuel

/-- The index marker of an array literal after a spread: the next element goes at the current length. -/
def dynIdx : Nat := 1000000000

/-- An object or array literal of a function that threads the heap: allocate it, then its members in order. `k` receives the
environment after the allocation and the reference. Members that are literals allocate in turn; a spread is refused. -/
def allocLit (fuel : Nat) (c : Ctx) (env : Env) (id : Nat) (k : Env → Expr → TM Expr) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let t := c.t
        match allocNode t id with
        | none => refuse "js.refused.internal-literal" id
        | some n =>
          let isArr := n.kind == "ArrayLiteralExpression"
          let tmp := 8000000 + n.id
          let h0 ← heapVar env
          let env1 : Env := (tmp, Sh.val) :: env
          let h1 ← heapVar env1
          let env2 : Env := (heapSym, Sh.heap) :: env1
          let body ← fillLit fuel c env2 tmp isArr (t.children n.id) 0 (fun envF => do
            let some (ri, _) := lookupVar envF tmp | refuse "js.refused.internal-literal" id
            k envF (.var ri))
          return .letE (libApp1 "js.heap.nextRef" h0)
            (.letE (libApp1 (if isArr then "js.heap.allocArray" else "js.heap.allocObject") h1) body)
  termination_by structural fuel

/-- The members `ms` of the literal bound at `tmp`, from element `idx`: each is stored into the object with
`CreateDataProperty`, then `k`. -/
def fillLit (fuel : Nat) (c : Ctx) (env : Env) (tmp : Nat) (isArr : Bool) (ms : List NodeRec) (idx : Nat)
    (k : Env → TM Expr) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let t := c.t
        match ms with
        | [] => k env
        | m :: rest =>
          -- after a spread the next index is the current length of the array (`dynIdx`)
          let step (keyE : Expr) (valueOf : (Env → Expr → TM Expr) → TM Expr) (dyn : Bool) : TM Expr :=
            valueOf fun envV valE => do
              let hv ← heapVar envV
              let some (ri, _) := lookupVar envV tmp | refuse "js.refused.internal-literal" m.id
              let envN : Env := (heapSym, Sh.heap) :: envV
              let bodyN ← fillLit fuel c envN tmp isArr rest (if dyn then idx else idx + 1) k
              let keyX : Expr := if dyn then libApp2 "js.heap.nextKey" (.var ri) hv else keyE
              return .letE (libApp4 "js.heap.initProp" (.var ri) keyX valE hv) bodyN
          let nodeValueIn (envX : Env) (vn : NodeRec) : (Env → Expr → TM Expr) → TM Expr := fun kv =>
            if (allocNode t vn.id).isSome then allocLit fuel c envX vn.id kv
            else if needsEff c envX vn.id || (isClosureT t vn && !inlineCb c vn) then effVal fuel c envX vn.id kv
            else do
              let (ve, vsh) ← expr fuel c envX vn.id
              kv envX (toVal ve vsh)
          let nodeValue (vn : NodeRec) : (Env → Expr → TM Expr) → TM Expr := nodeValueIn env vn
          -- Computed keys run their full conversion before evaluation of
          -- the value or creation of the method/accessor closure.
          let computed (kk vn : NodeRec) (init : DefId) : TM Expr := do
            let [ke] := valueKids t kk.id | refuse "js.refused.computed-property-name" kk.id
            let ksym := 8600000 + m.id
            markThrows
            effVal fuel c env ke.id fun envK key => do
              checkThenRes c envK (libApp3 "js.realm.toPrimitive" key (boolLit true) (← heapVar envK)) ke.id fun envP =>
                nodeValueIn ((ksym, Sh.val) :: envP.tail) vn fun envV valE => do
                  let hv ← heapVar envV
                  let some (ri, _) := lookupVar envV tmp | refuse "js.refused.internal-literal" m.id
                  let keyE ← slotE envV ksym m.id
                  let bodyN ← fillLit fuel c ((heapSym, Sh.heap) :: envV) tmp isArr rest (idx + 1) k
                  return .letE (libApp4 init (.var ri) (libApp2 "js.heap.toKeyH" keyE hv) valE hv) bodyN
          if isArr then
            if m.kind == "SpreadElement" then
              match valueKids t m.id with
              | [x] =>
                let (srcN, mode) : NodeRec × Int := (collView c x).getD (x, -1)
                nodeValue srcN fun envV srcE => do
                  markHeap
                  markThrows
                  let hv ← heapVar envV
                  -- Only an explicit collection view has been decomposed.
                  -- A direct spread evaluates its source as given, even if
                  -- the checker assigned an unrelated collection type.
                  let source := if mode < 0 then srcE else collectionReceiver c srcN srcE hv
                  let some (ri, _) := lookupVar envV tmp | refuse "js.refused.internal-literal" m.id
                  let spread := libApp4 "js.heap.spreadInto" (.var ri) source (intLit mode) hv
                  checkThenRes c envV spread m.id fun envN =>
                    fillLit fuel c envN tmp isArr rest dynIdx k
              | _ => refuse "js.refused.spread-element" m.id
            else if m.kind == "OmittedExpression" then
              -- Elision advances the length without creating an own
              -- property. HasProperty must still visit the prototype.
              let some (ri, _) := lookupVar env tmp | refuse "js.refused.internal-literal" m.id
              markHeap
              markThrows
              checkThenRes c env (libApp2 "js.heap.elide" (.var ri) (← heapVar env)) m.id fun envN =>
                fillLit fuel c envN tmp isArr rest (if dynIdx ≤ idx then idx else idx + 1) k
            else step (strLitE (asciiUnits (toString idx))) (nodeValue m) (decide (dynIdx ≤ idx))
          else
            match m.kind with
            | "PropertyAssignment" =>
              match valueKids t m.id with
              | [kk, v] =>
                if kk.kind == "ComputedPropertyName" then
                  computed kk v "js.heap.initProp"
                else
                  -- a name, a string or a canonical numeric key (an integer key sorts first in the object's own keys)
                  let key ← memberKey t kk
                  let keyText := match key with | .name s => s | .num _ s => s
                  if keyText == "__proto__" then
                    nodeValue v fun envV valE => do
                      let hv ← heapVar envV
                      let some (ri, _) := lookupVar envV tmp | refuse "js.refused.internal-literal" m.id
                      let bodyN ← fillLit fuel c ((heapSym, Sh.heap) :: envV) tmp isArr rest (idx + 1) k
                      return .letE (libApp3 "js.heap.initProto" (.var ri) valE hv) bodyN
                  else step (strLitE (asciiUnits keyText)) (nodeValue v) false
              | _ => refuse "js.refused.object-member" m.id
            | "MethodDeclaration" =>
              -- a method of the literal: its name, then the function (a heap closure), stored as a data property
              match t.children m.id with
              | kk :: _ =>
                if ["Identifier", "StringLiteral", "NumericLiteral"].contains kk.kind then
                  let key ← memberKey t kk
                  let keyText := match key with | .name s => s | .num _ s => s
                  step (strLitE (asciiUnits keyText)) (nodeValue m) false
                else if kk.kind == "ComputedPropertyName" then
                  computed kk m "js.heap.initProp"
                else refuse "js.refused.computed-property-name" kk.id
              | [] => refuse "js.refused.object-member" m.id
            | "GetAccessor" | "SetAccessor" =>
              -- an accessor of the literal: the function (a heap closure) defined as its getter or setter
              match t.children m.id with
              | kk :: _ =>
                if ["Identifier", "StringLiteral", "NumericLiteral"].contains kk.kind then
                  let key ← memberKey t kk
                  let keyText := match key with | .name s => s | .num _ s => s
                  let isGet := m.kind == "GetAccessor"
                  nodeValue m fun envV valE => do
                    let hv ← heapVar envV
                    let some (ri, _) := lookupVar envV tmp | refuse "js.refused.internal-literal" m.id
                    let envN : Env := (heapSym, Sh.heap) :: envV
                    let bodyN ← fillLit fuel c envN tmp isArr rest (idx + 1) k
                    let defE := libApp4 (if isGet then "js.heap.initGetter" else "js.heap.initSetter")
                      (.var ri) (strLitE (asciiUnits keyText)) valE hv
                    return .letE defE bodyN
                else if kk.kind == "ComputedPropertyName" then
                  computed kk m (if m.kind == "GetAccessor" then "js.heap.initGetter" else "js.heap.initSetter")
                else refuse "js.refused.computed-property-name" kk.id
              | [] => refuse "js.refused.object-member" m.id
            | "ShorthandPropertyAssignment" =>
              match t.children m.id with
              | [nm] =>
                unless shorthandResolved t m nm do refuse "js.refused.shorthand-property-assignment" m.id
                let some symbol := t.symbol? nm.sym | refuse "js.refused.shorthand-property-assignment" m.id
                step (strLitE symbol.name) (nodeValue nm) false
              | _ => refuse "js.refused.shorthand-property-assignment" m.id
            | "SpreadAssignment" =>
              match valueKids t m.id with
              | [x] =>
                nodeValue x fun envV srcE => do
                  let hv ← heapVar envV
                  let some (ri, _) := lookupVar envV tmp | refuse "js.refused.internal-literal" m.id
                  let envN : Env := (heapSym, Sh.heap) :: envV
                  let bodyN ← fillLit fuel c envN tmp isArr rest (idx + 1) k
                  return .letE (libApp3 "js.heap.spreadObj" (.var ri) srcE hv) bodyN
              | _ => refuse "js.refused.object-member" m.id
            | kd => refuse (todoOf kd) m.id
  termination_by structural fuel

/-- `o.k = e`, `o[k] = e` and the compound forms, for a function that threads the heap: the write is `[[Set]]` of the
strict-mode assignment, through a reference; a value that is not a reference is the runtime refusal
`js.refused.alias-mutation`. The evaluation order is ECMA-262 13.15.2: the object, then the key, are evaluated and bound
(a later effect does not change them), a compound form reads the property next (the old value is kept before the right
operand runs), then the right operand, then the write. With `vs`, the written value is the value of the assignment
expression, bound at that slot for `k` (not for `++` and `--`, see `incProp`). -/
def heapWrite (fuel : Nat) (c : Ctx) (env : Env) (e l : NodeRec) (opKind : String) (r : NodeRec) (vs : Option Nat)
    (k : Cont) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let t := c.t
        let (o, kOpt, name) : NodeRec × Option NodeRec × String ←
          if l.kind == "PropertyAccessExpression" then
            match t.children l.id with
            | [o, m] =>
              let nm ← keyOfName c m
              if protoNames.contains nm then refuse "js.refused.prototype-property" e.id
              else pure (o, none, nm)
            | _ => refuse "js.refused.property-write" e.id
          else
            match valueKids t l.id with
            | [o, kk] => pure (o, some kk, "")
            | _ => refuse "js.refused.property-write" e.id
        -- the write of the value `vE` over the environment `envS` (the object and the key bound)
        let store (envS : Env) (vE : Expr) : TM Expr := do
          let (oe, osh) ← expr fuel c envS o.id
          let hv ← heapVar envS
          let putE : Expr ←
            match kOpt with
            | none => pure (libApp4 "js.heap.putVI" (toVal oe osh) (strLitE (asciiUnits name)) vE hv)
            | some kk => do
              let (ke, ksh) ← expr fuel c envS kk.id
              pure (libApp4 "js.heap.putElem" (toVal oe osh) (toVal ke ksh) vE hv)
          if c.cls.anyUsable then markThrows
          checkThenRes c envS putE e.id fun envC => k envC
        -- the write of `valE`; with `vs`, the written value is the value of the expression
        let finishWrite (envR : Env) (valE : Expr) : TM Expr := do
          match vs with
          | none => store envR valE
          | some s => do
            let body ← store ((s, Sh.val) :: envR) (.var 0)
            return .letE valE body
        let sequenced (envK : Env) : TM Expr := do
          if opKind == "EqualsToken" then
            if (allocNode t r.id).isSome then allocLit fuel c envK r.id fun envA refE => finishWrite envA refE
            else if needsEff c envK r.id then effVal fuel c envK r.id fun envA ve => finishWrite envA ve
            else
              let rr ← exprTop fuel c envK r.id
              withCallResult c envK rr r.id fun envR value shape =>
                finishWrite envR (toVal value shape)
          else
            let bop := match opKind with
              | "PlusEqualsToken" => "PlusToken" | "MinusEqualsToken" => "MinusToken" | "AsteriskEqualsToken" => "AsteriskToken"
              | "SlashEqualsToken" => "SlashToken" | "PlusPlus" => "PlusToken" | "MinusMinus" => "MinusToken" | _ => "PercentToken"
            withUpdateRead c envK o kOpt name e.id fun envG curE => do
              if opKind == "PlusPlus" || opKind == "MinusMinus" then
                finishWrite envG (stepNumeric (opKind == "PlusPlus") (updateNumeric curE))
              else do
                let sc := 9660000 + e.id
                let envC : Env := (sc, Sh.val) :: envG
                let after (envR : Env) (re : Expr) (rsh : Sh) : TM Expr := do
                  let cur ← slotE envR sc e.id
                  let (ne, nsh) ← binary bop cur .val re rsh e.id
                  -- A failed arithmetic operation must never invoke a setter.
                  checkArithmetic c envR (toVal ne nsh) e.id fun envV => finishWrite envV (.var 0)
                let inner ← effVal fuel c envC r.id fun envR re => after envR re .val
                return .letE curE inner
        -- the object, then the key, then the rest
        effExpr fuel c env o.id (preSlot o.id) fun envO =>
          match kOpt with
          | none => sequenced envO
          | some kk => effExpr fuel c envO kk.id (preSlot kk.id) sequenced
  termination_by structural fuel

/-- Bind the value of an expression to a name; a literal of a function that threads the heap is allocated. -/
def bindValue (fuel : Nat) (c : Ctx) (env : Env) (id : Nat) (sym : Nat) (sh : Option Sh) (node : Nat) (k : Cont) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 =>
        if c.heap && (allocNode c.t id).isSome then
          allocLit fuel c env id fun env1 refE => do
            let target := sh.getD .val
            let e ← coerce refE .val target node
            let body ← k ((sym, target) :: env1)
            return .letE e body
        else if needsEff c env id then
          effVal fuel c env id fun env1 ev => do
            let target := sh.getD .val
            let ce ← coerce ev .val target node
            let body ← k ((sym, target) :: env1)
            return .letE ce body
        else if c.heap && freshArrayCallF 16 c.t id then do
          let r ← exprTop fuel c env id
          if r.heapRes || r.needsCheck then bindPlain fuel c env id sym sh node k
          else
            let raw := libApp2 "js.heap.promote" (toVal r.e r.sh) (← heapVar env)
            checkThenRes c env raw node fun env1 => do
              let target := sh.getD .val
              let e ← coerce (.var 0) .val target node
              let body ← k ((sym, target) :: env1)
              return .letE e body
        else bindPlain fuel c env id sym sh node k
  termination_by structural fuel

/-- Bind the value of an expression to a name, checking a thrown completion first when the expression needs it. -/
def bindPlain (fuel : Nat) (c : Ctx) (env : Env) (id : Nat) (sym : Nat) (sh : Option Sh) (node : Nat) (k : Cont) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let r ← exprTop fuel c env id
        withCallResult c env r node fun env1 value shape => do
          let target := sh.getD shape
          let e ← coerce value shape target node
          let body ← k ((sym, target) :: env1)
          return .letE e body
  termination_by structural fuel

/-- The property key a binding element of an object pattern reads, as `bindElems` reads it: a name, or a written property
name. A computed key is refused (the object rest of such a pattern needs the key's value). -/
def patKeyText (t : Tree) (x : NodeRec) : TM String := do
  let kids := (t.children x.id).filter fun y => !isTypeNode t y
  let keyOf (p : NodeRec) : TM String := do
    if p.kind == "ComputedPropertyName" then refuse "js.refused.object-rest-computed" p.id
    else
      match ← memberKey t p with
      | .name s => pure s
      | .num _ s => pure s
  match kids with
  | [nm] => pure (t.symName nm.sym)
  | [a, b] =>
    if (b.kind == "Identifier" || b.kind == "ObjectBindingPattern" || b.kind == "ArrayBindingPattern") &&
        (a.kind == "Identifier" || a.kind == "StringLiteral") then keyOf a
    else pure (t.symName a.sym)
  | [a, _, _] => keyOf a
  | _ => refuse "js.refused.binding-element" x.id

/-- The elements `es` of the pattern `pat`, from position `idx`, applied to the value bound at `srcSym`. -/
def bindElems (fuel : Nat) (c : Ctx) (env : Env) (pat : NodeRec) (srcSym : Nat) (k : Cont) (es : List NodeRec) (idx : Nat) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
    let t := c.t
    let isObj := pat.kind == "ObjectBindingPattern"
    match es with
    | [] => k env
    | be :: rest => if be.kind == "OmittedExpression" then bindElems fuel c env pat srcSym k rest (idx + 1) else do
        let kids := (t.children be.id).filter fun x => !isTypeNode t x
        if kids.any (·.kind == "DotDotDotToken") && isObj then
          -- `{ a, b, ...r }` as the last element of an object pattern: the record of the other own properties, the keys of the
          -- elements before it excluded (`js.lib.recOmit`). A heap object is refused by name (the copy would be on the heap).
          match kids with
          | [_, nm] =>
            if nm.kind != "Identifier" then refuse "js.refused.rest-pattern" be.id
            else if c.heap then refuse "js.refused.object-rest-heap" be.id
            else do
              let some (si, _) := lookupVar env srcSym | refuse "js.refused.internal-pattern" be.id
              let mut keysE : Expr := emptyArr
              for x in (valueKids t pat.id).takeWhile (fun x => x.id != be.id) do
                let txt ← patKeyText t x
                keysE := libApp2 "js.lib.push" keysE (toVal (strLitE (asciiUnits txt)) .str)
              let body ← k ((nm.sym, Sh.val) :: env)
              return .letE (libApp2 "js.lib.recOmit" (.var si) keysE) body
          | _ => refuse "js.refused.rest-pattern" be.id
        else
        if kids.any (·.kind == "DotDotDotToken") && !isObj && rest.isEmpty && !(match kids.getLast? with | some x => c.boxed.contains x.sym | none => false) then
          -- `[...r]` as the last element of an array pattern: the array from this position on (`js.lib.arrRest`)
          match kids with
          | [_, nm] =>
            if nm.kind != "Identifier" then refuse "js.refused.rest-pattern" be.id
            else
              let some (si, _) := lookupVar env srcSym | refuse "js.refused.internal-pattern" be.id
              let body ← k ((nm.sym, Sh.val) :: env)
              return .letE (libApp2 "js.lib.arrRest" (.var si) (intLit (idx : Int))) body
          | _ => refuse "js.refused.rest-pattern" be.id
        else if kids.any (·.kind == "DotDotDotToken") then refuse "js.refused.rest-pattern" be.id
        else
          -- the property name (if written), the name or nested pattern, the default
          let isName (x : NodeRec) : Bool := x.kind == "Identifier" || x.kind == "ObjectBindingPattern" || x.kind == "ArrayBindingPattern"
          let (propName, nm, ini) : Option NodeRec × NodeRec × Option NodeRec ← match kids with
            | [nm] => pure (none, nm, none)
            | [a, b] => if isName b && (a.kind == "Identifier" || a.kind == "StringLiteral") then pure (some a, b, none) else pure (none, a, some b)
            | [a, nm, i] => pure (some a, nm, some i)
            | _ => refuse "js.refused.binding-element" be.id
          let some (si, _) := lookupVar env srcSym | refuse "js.refused.internal-pattern" be.id
          let raw : Expr ←
            if isObj then
              let keyText ← match propName with
                | some p =>
                  match ← memberKey t p with
                  | .name s => pure s
                  | .num _ s => pure s
                | none => pure (t.symName nm.sym)
              pure (libApp2 "js.lib.getProp" (.var si) (strLitE (asciiUnits keyText)))
            else
              match bitsOfInt (idx : Int) with
              | some b => pure (libApp2 "js.lib.idxGet" (.var si) (numV (f64 b)))
              | none => refuse "js.refused.binding-element" be.id
          let target := if nm.kind == "Identifier" then nm.sym else 7000000 + nm.id
          let cont (envT : Env) : TM Expr :=
            if nm.kind == "Identifier" then bindElems fuel c envT pat srcSym k rest (idx + 1)
            else bindPattern fuel c envT nm target (fun envN => bindElems fuel c envN pat srcSym k rest (idx + 1))
          match ini with
          | none =>
            let inner ← cont ((target, Sh.val) :: env)
            pure (.letE raw inner)
          | some i =>
            let env1 : Env := (0, Sh.val) :: env
            let (ie, ish) ← expr fuel c env1 i.id
            let withDefault : Expr := .ite (libApp2 "js.lib.seq" (.var 0) undefV) (toVal ie ish) (.var 0)
            let inner ← cont ((target, Sh.val) :: env1)
            pure (.letE raw (.letE withDefault inner))
  termination_by structural fuel

/-- The pattern `{a, b: c = 1}` or `[a, b]` applied to the value bound at `srcSym`. -/
def bindPattern (fuel : Nat) (c : Ctx) (env : Env) (pat : NodeRec) (srcSym : Nat) (k : Cont) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 =>
    bindElems fuel c env pat srcSym k ((c.t.children pat.id).filter (fun x => x.kind == "BindingElement" || x.kind == "OmittedExpression")) 0
  termination_by structural fuel

/-- Whether a `var` declarator is read before its declaration in source order: its binding is then the hoisted one, which
starts `undefined` (ECMA-262 10.2.11), and a read of it before the declaration is not the `let` translation. Binding
symbols are the checker's, so an identifier with the same symbol that starts earlier in the file is such a read. A
pattern (a destructuring `var`) is always refused. -/
def varHoisted (t : Tree) (d : NodeRec) : Bool :=
  match valueKids t d.id with
  | nm :: _ =>
    nm.kind != "Identifier" ||
      t.identBefore nm.sym d.file d.start
  | [] => true
/-- The `var` declarations of a function body (not those of the functions inside it, which `evalDescendants` leaves out),
as the names they bind: the identifier of each declarator of a `var` list (a destructuring pattern gives no name). -/
def varNamesOf (t : Tree) (body : NodeRec) : List NodeRec :=
  ((evalDescendants t body.id).filter fun d =>
    d.kind == "VariableDeclaration" && (t.node? d.parent).any (fun dl => dl.flags % 4 == 0)).flatMap fun d =>
      match valueKids t d.id with
      | nm :: _ => if nm.kind == "Identifier" && nm.sym != 0 then [nm] else []
      | [] => []

/-- Bind the hoisted `var`s of a function (`vars`: symbol and whether it is a captured, assigned cell) to `undefined` at its
entry (ECMA-262 10.2.11, FunctionDeclarationInstantiation), then run `k`. -/
def hoistVars (c : Ctx) (env : Env) (vars : List (Nat × Bool)) (k : Cont) : TM Expr :=
  match vars with
  | [] => k env
  | (sym, boxedV) :: rest =>
    if boxedV then
      if !c.heap then refuse "js.refused.var-hoisting" 0
      else do
        let body ← cellAlloc c ((sym, Sh.val) :: env) sym 0 (fun env1 => hoistVars c env1 rest k)
        return .letE undefV body
    else do
      let body ← hoistVars c ((sym, Sh.val) :: env) rest k
      return .letE undefV body

/-- The declarators of a `var` whose bindings are hoisted (already in the environment): `x = e` on the binding, and `var x;`
does nothing. -/
def varAssignChain (fuel : Nat) (c : Ctx) (env : Env) (t : Tree) (ds : List NodeRec) (k : Cont) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 =>
    match ds with
    | [] => k env
    | d :: rest =>
      match valueKids t d.id with
      | [_] => varAssignChain fuel c env t rest k
      | [nm, ini] =>
        match lookupVar env nm.sym with
        | some (_, .cell) =>
          if c.pure then refuse "js.refused.var-hoisting" d.id
          else if needsEff c env ini.id then
            effVal fuel c env ini.id fun e v =>
              cellWrite c e nm.sym v d.id (fun e' => varAssignChain fuel c e' t rest k)
          else do
            let (ve, vsh) ← expr fuel c env ini.id
            cellWrite c env nm.sym (toVal ve vsh) d.id (fun env2 => varAssignChain fuel c env2 t rest k)
        | some (_, vsh) => bindValue fuel c env ini.id nm.sym (some vsh) d.id (fun env2 => varAssignChain fuel c env2 t rest k)
        | none => refuse "js.refused.var-hoisting" d.id
      | _ => refuse "js.refused.var-hoisting" d.id

/-- A variable statement's declarations, in order, then the continuation. -/
def declChain (fuel : Nat) (c : Ctx) (env : Env) (ds : List NodeRec) (k : Cont) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 =>
        match ds with
        | [] => k env
        | d :: rest => do
          let t := c.t
          match valueKids t d.id with
          | [nm] =>
            if nm.kind == "Identifier" then
              if c.boxed.lexical.contains nm.sym then do
                unless (lookupVar env nm.sym).any (fun p => p.2 == .cell) do
                  refuse "js.refused.lexical-location" d.id
                cellWrite c env nm.sym undefV d.id (fun env' => declChain fuel c env' rest k)
              else if c.boxed.contains nm.sym then do
                let body ← cellAlloc c ((nm.sym, Sh.val) :: env) nm.sym d.id (fun env' => declChain fuel c env' rest k)
                return .letE undefV body
              else
              let body ← declChain fuel c ((nm.sym, Sh.val) :: env) rest k
              return .letE undefV body
            else refuse "js.refused.uninitialized" d.id
          | [nm, ini] =>
            if nm.kind == "Identifier" then
              if c.boxed.lexical.contains nm.sym then do
                unless (lookupVar env nm.sym).any (fun p => p.2 == .cell) do
                  refuse "js.refused.lexical-location" d.id
                -- No binding shadow while evaluating the RHS. Only its
                -- normal continuation can perform InitializeBinding.
                bindValue fuel c env ini.id (preSlot d.id) (some .val) d.id fun envR => do
                  let value ← slotE envR (preSlot d.id) d.id
                  cellWrite c envR nm.sym value d.id (fun env' => declChain fuel c env' rest k)
              else if c.boxed.contains nm.sym then do
                bindValue fuel c env ini.id nm.sym (some .val) d.id (fun env' =>
                  cellAlloc c env' nm.sym d.id (fun env'' => declChain fuel c env'' rest k))
              else
              bindValue fuel c env ini.id nm.sym none d.id (fun env' => declChain fuel c env' rest k)
            else if nm.kind == "ObjectBindingPattern" || nm.kind == "ArrayBindingPattern" then
              let src := 7000000 + d.id
              nullishSource c ini d.id
              bindValue fuel c env ini.id src (some .val) d.id fun env1 =>
                if nm.kind == "ArrayBindingPattern" && c.heap && protoIterable t ini then
                  iterToArr c env1 src nm d.id (fun env2 => bindPattern fuel c env2 nm src (fun env3 => declChain fuel c env3 rest k))
                else
                bindPattern fuel c env1 nm src (fun env2 => declChain fuel c env2 rest k)
            else refuse "js.refused.destructuring" d.id
          | _ => refuse "js.refused.declaration-shape" d.id
  termination_by structural fuel

/-- One statement, then the continuation. -/
def stmt (fuel : Nat) (c : Ctx) (env : Env) (s : NodeRec) (k : Cont) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let t := c.t
        if s.kind == "ReturnStatement" && (!c.closers.isEmpty || c.retHook.isSome) then
          -- a `return` out of protocol loops closes their iterators first, after its value is computed; inside a `try` with a
          -- `finally` block, that block runs before the function answers (WG-6639)
          let retSym := 8500000 + s.id
          match valueKids t s.id with
          | [] => do
            let body ← retFinish c ((retSym, Sh.val) :: env) retSym s.id
            return .letE undefV body
          | e :: _ =>
            effExpr fuel c env e.id retSym fun env1 => retFinish c env1 retSym s.id
        else
        match s.kind with
        | "ReturnStatement" =>
          match valueKids t s.id with
          | [] => finish c env undefV
          | e :: _ =>
            if c.heap && (allocNode t e.id).isSome then
              allocLit fuel c env e.id fun env1 refE => finish c env1 refE
            else if needsEff c env e.id then
              effVal fuel c env e.id fun env1 ev => finish c env1 ev
            else do
            let r ← exprTop fuel c env e.id
            if r.heapRes then
              -- the callee's `js.Res` is the result of this function too, unless a handler must see the completion
              if c.catchT.isSome || c.gen then checkThenRes c env r.e s.id fun env1 => finish c env1 (.var 0)
              else pure r.e
            else if r.needsCheck && c.catchT.isSome then
              checkThen c env r.e s.id fun env1 => finish c env1 (.var 0)
            else finish c env (toVal r.e r.sh)
        | "VariableStatement" =>
          match valueKids t s.id with
          | [dl] =>
            -- `var` (flags without let or const) is translated as `let` where no read of its binding precedes the declaration
            -- (see `varHoisted`); a read before it is the hoisted `undefined`, refused by name
            if dl.flags % 4 == 0 then
              let ds := valueKids t dl.id
              -- a `var` whose binding the function hoisted (or a parameter of that name) assigns it
              if !ds.isEmpty && ds.all (fun d => match valueKids t d.id with
                  | nm :: _ => nm.kind == "Identifier" && (lookupVar env nm.sym).isSome
                  | [] => false) then
                varAssignChain fuel c env t ds k
              else if (valueKids t dl.id).any (varHoisted t) then refuse "js.refused.var-hoisting" s.id
              else declChain fuel c env (valueKids t dl.id) k
            else declChain fuel c env (valueKids t dl.id) k
          | _ => refuse "js.refused.declaration-shape" s.id
        | "ExpressionStatement" =>
          match valueKids t s.id with
          | [e] => exprStmt fuel c env e k
          | _ => refuse "js.refused.expression-statement" s.id
        | "EmptyStatement" => k env
        -- An early reference already received this activation's object. When
        -- all uses follow the statement we can allocate it here, after locals
        -- have been initialized. Never replace an existing function object.
        | "FunctionDeclaration" =>
          if t.closureFns.contains s.id then
            match t.nameSym? s.id with
            | some fs =>
              if t.identBefore fs s.file s.start then
                if (lookupVar env fs).isSome then k env
                else refuse "js.refused.function-declaration" s.id
              else closureEff c env s fs k
            | none => refuse "js.refused.function-declaration" s.id
          else k env
        | "ClassDeclaration" =>
          let some cls := c.cls.byNode? s.id | refuse "js.refused.class-declaration" s.id
          match t.nameSym? s.id with
          | some cs =>
            if t.identBefore cs s.file s.start
            then refuse "js.refused.class-use-before-declaration" s.id
            else if cls.isLocal then localClassK c env cls k
            else k env
          | none => refuse "js.refused.class-declaration" s.id
        | "Block" => stmts fuel c env (t.children s.id) k
        | "IfStatement" => ifStmt fuel c env s k
        | "ForStatement" => forStmt fuel c env s k
        | "ForOfStatement" => forOfStmt fuel c env s k
        | "ForInStatement" => forOfStmt fuel c env s k true
        | "WhileStatement" => whileStmt fuel c env s k
        | "DoStatement" => doWhileStmt fuel c env s k
        | "SwitchStatement" => switchStmt fuel c env s k
        | "BreakStatement" =>
          if (t.children s.id).isEmpty then
            match c.loops.find? (fun l => !l.isBlock) with
            | some l => leaveLoop l env s.id
            | none => refuse "js.refused.break-outside-loop" s.id
          else
            -- `break L` leaves the innermost enclosing loop labelled `L`
            match (t.children s.id).head? with
            | some lab =>
              match c.loops.find? (fun l => l.name == t.nameOf lab && l.name != "") with
              | some l =>
                if (c.loops.takeWhile (fun x => x.name != l.name)).any (·.closes) then refuse "js.refused.iterator-close-labelled" s.id
                else leaveLoop l env s.id
              | none => refuse "js.refused.labelled-break" s.id
            | none => refuse "js.refused.labelled-break" s.id
        | "ContinueStatement" =>
          if (t.children s.id).isEmpty then
            match c.loops.find? (fun l => !l.isBlock && !l.isSwitch) with
            | some l => l.cont env
            | none => refuse "js.refused.continue-outside-loop" s.id
          else
            match (t.children s.id).head? with
            | some lab =>
              match c.loops.find? (fun l => l.name == t.nameOf lab && l.name != "") with
              | some l =>
                if (c.loops.takeWhile (fun x => x.name != l.name)).any (·.closes) then refuse "js.refused.iterator-close-labelled" s.id
                else l.cont env
              | none => refuse "js.refused.labelled-continue" s.id
            | none => refuse "js.refused.labelled-continue" s.id
        | "LabeledStatement" =>
          -- a loop takes its label (`pushLoop`); any other statement with a label is translated as it is, unless a
          -- `break` in it names the label (a labelled block is not a join here, so that is refused)
          match t.children s.id with
          | [lab, body] =>
            let name := t.nameOf lab
            if ["ForStatement", "ForOfStatement", "WhileStatement", "DoStatement"].contains body.kind then
              stmt fuel { c with nextLabel := name } env body k
            else if (descendants t body.id).any (fun d => d.kind == "BreakStatement" && (t.children d.id).any (fun x => t.nameOf x == name)) || body.kind == "BreakStatement" && (t.children body.id).any (fun x => t.nameOf x == name) then
              -- a labelled statement with a `break` naming it: its end and each such `break` meet at a join that continues
              -- with `k` (the block is not a loop, so only the labelled `break` targets it)
              let bj := 1200000 + s.id
              let mj := carriedOf env (assignedIn t body.id ++ heapCarry c)
              let (jfn, j) ← mkJoin c env bj mj [] (fun _ envIn => k envIn)
              let cb : Ctx := { c with loops := { brk := j, cont := fun _ => refuse "js.refused.continue-outside-loop" s.id,
                                                  name := name, isBlock := true } :: c.loops }
              let bodyE ← stmt fuel cb env body (fun e' => jumpTo e' j [] s.id)
              return .letE jfn bodyE
            else stmt fuel c env body k
          | _ => refuse "js.refused.labelled-statement" s.id
        | "ThrowStatement" =>
          if c.pure then refuse "js.refused.callback-effect" s.id
          else
            match valueKids t s.id with
            | [e] =>
              if needsEff c env e.id then
                effVal fuel c env e.id fun env1 ev => do
                  markThrows
                  match c.catchT with
                  | some j => jumpTo env1 j [ev] s.id
                  | none => finish c env1 (throwV ev)
              else do
              let (ee, esh) ← expr fuel c env e.id
              markThrows
              match c.catchT with
              | some j => jumpTo env j [toVal ee esh] s.id
              | none => finish c env (throwV (toVal ee esh))
            | _ => refuse "js.refused.throw-statement" s.id
        | "TryStatement" =>
          if (valueKids t s.id).length == 3 || ((valueKids t s.id).length == 2 && ((valueKids t s.id).getLast?.map (·.kind)) == some "Block") then tryFinally fuel c env s k
          else tryStmt fuel c env s k
        | kind => refuse (todoOf kind) s.id
  termination_by structural fuel

/-- `x = e`, `x += e`, `x.k = e`, `x++`, `x.push(e)`, and an expression evaluated for its effect. -/
def exprStmt (fuel : Nat) (c : Ctx) (env : Env) (e : NodeRec) (k : Cont) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 =>
    if (innermostQ c.t e).isSome then effectStmt fuel c env e k
    else exprStmtPlain fuel c env e k
  termination_by structural fuel

def exprStmtPlain (fuel : Nat) (c : Ctx) (env : Env) (e : NodeRec) (k : Cont) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let t := c.t
        match e.kind with
        | "ParenthesizedExpression" =>
          match t.children e.id with
          | [x] => exprStmt fuel c env x k
          | _ => refuse "js.refused.expression-statement" e.id
        | "BinaryExpression" =>
          match valueKids t e.id with
          | [l, op, r] =>
            if op.kind == "CommaToken" then
              -- the comma operator as a statement: the left operand for its effect, then the right operand as a statement
              exprStmt fuel c env l (fun env1 => exprStmt fuel c env1 r k)
            else if op.kind == "QuestionQuestionEqualsToken" &&
                (match l.kind, lookupVar env l.sym with | "Identifier", some (_, vsh) => vsh != .cell | _, _ => false) &&
                ["NumericLiteral", "StringLiteral", "NoSubstitutionTemplateLiteral", "TrueKeyword", "FalseKeyword", "NullKeyword",
                  "BigIntLiteral"].contains r.kind then
              -- `x ??= e` on a local that is not a cell, with a literal `e` (evaluated only when `x` is nullish)
              match lookupVar env l.sym with
              | some (i, vsh) => do
                let (re, rsh) ← expr fuel c env r.id
                let cur := toVal (.var i) vsh
                let ne := Expr.ite (libApp1 "js.lib.isNullish" cur) (toVal re rsh) cur
                let ce ← coerce ne .val vsh e.id
                return .letE ce (← k ((l.sym, vsh) :: env))
              | none => refuse "js.refused.expression-statement" e.id
            else if assignOps.contains op.kind then assignStmt fuel c env e l op.kind r none k
            -- Discard just the value. The normal expression path still
            -- threads short-circuit joins, heap effects and abrupt completion.
            else effectStmt fuel c env e k
          | _ => refuse "js.refused.expression-statement" e.id
        | "PostfixUnaryExpression" | "PrefixUnaryExpression" =>
          match valueKids t e.id with
          | [x] =>
            let some isInc := incKind t e | effectStmt fuel c env e k
            if x.kind == "Identifier" then
              incEff c env e.id x isInc false (8400000 + e.id) k
            else if c.heap && (x.kind == "PropertyAccessExpression" || x.kind == "ElementAccessExpression") then
              -- a property of a heap object: the write of its value plus or minus one (`js.refused.increment` for the rest)
              heapWrite fuel c env x x (if isInc then "PlusPlus" else "MinusMinus") x none k
            else refuse "js.refused.increment" e.id
          | _ => refuse "js.refused.increment" e.id
        | "CallExpression" =>
          match valueKids t e.id with
          | callee :: args =>
            if callee.kind == "SuperKeyword" then superCallStmt fuel c env e args k
            else effectStmt fuel c env e k
          | [] => refuse "js.refused.expression-statement" e.id
        | _ => effectStmt fuel c env e k
  termination_by structural fuel

/-- The value of a module-level cell or captured variable held in the heap cell `sym`. -/
def cellRead (env : Env) (sym : Nat) (node : Nat) : TM Expr := do
  let r ← slotE env sym node
  let hv ← heapVar env
  markHeap
  pure (libApp3 "js.heap.getV" r (strLitE (asciiUnits "v")) hv)

/-- An assignment expression `l op r` (ECMA-262 13.15.2), as a statement or, with `vs`, as an expression whose value is
bound at that slot for `k`. The reference of the target (its object and key) is evaluated first, a compound operator reads
the target before the right operand runs, the right operand next, then the store; `&&=`, `||=` and `??=` evaluate the right
operand only when the target does not decide the result. A target the translation does not carry is refused by name. -/
def assignStmt (fuel : Nat) (c : Ctx) (env : Env) (e l : NodeRec) (opKind : String) (r : NodeRec) (vs : Option Nat)
    (k : Cont) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let t := c.t
        let isLogical := opKind == "QuestionQuestionEqualsToken" || opKind == "BarBarEqualsToken" || opKind == "AmpersandAmpersandEqualsToken"
        -- the value of the expression after the store of a variable target
        let readBack (envS : Env) : TM Expr :=
          match vs with
          | none => k envS
          | some s => do
            let (xe, xsh) ←
              match lookupVar envS l.sym with
              | some (_, .cell) => do pure (← cellRead envS l.sym e.id, Sh.val)
              | _ => identExpr c envS l
            return .letE (toVal xe xsh) (← k ((s, Sh.val) :: envS))
        let bopOf : String :=
          match opKind with
          | "PlusEqualsToken" => "PlusToken" | "MinusEqualsToken" => "MinusToken" | "AsteriskEqualsToken" => "AsteriskToken"
          | "SlashEqualsToken" => "SlashToken" | _ => "PercentToken"
        if l.kind == "ParenthesizedExpression" || wrapperKinds.contains l.kind then
          match valueKids t l.id with
          | x :: _ => assignStmt fuel c env e x opKind r vs k
          | [] => refuse "js.refused.empty-wrapper" l.id
        else if (realmName? t l).isSome && (lookupVar env l.sym).isNone then
          if opKind != "EqualsToken" || !c.heap then refuse "js.refused.global-assignment" e.id
          else
            markHeap
            markThrows
            effExpr fuel c env r.id (preSlot r.id) fun envA => do
              let key := strLitE (asciiUnits (t.symName l.sym))
              let raw := libAppN "js.heap.put" [intLit JsHeap.realmIndex, key, ← slotE envA (preSlot r.id) r.id,
                .ref "js.heap.invoke" [], ← heapVar envA]
              checkThenRes c envA raw e.id fun envB => do
                match vs with
                | none => k envB
                | some sym => return .letE (← slotE envB (preSlot r.id) r.id) (← k ((sym, Sh.val) :: envB))
        else if isLogical then logicalAssign fuel c env e l opKind r vs k
        else if l.kind == "Identifier" then
          match lookupVar env l.sym with
          | none => refuse "js.refused.module-mutation" e.id
          | some (_, .cell) =>
            checkCellTarget c l
            if c.pure then refuse "js.refused.callback-effect" e.id
            else if opKind == "EqualsToken" then
              effVal fuel c env r.id fun env1 re => cellWrite c env1 l.sym re e.id readBack (tdzName c l)
            else do
              -- the target is read before the right operand runs
              withCellRead c env l fun envL le => do
                let sc := 9600000 + e.id
                let body ← effVal fuel c ((sc, Sh.val) :: envL) r.id fun env1 re => do
                  let cur ← slotE env1 sc e.id
                  let (ne, nsh) ← binary bopOf cur .val re .val e.id
                  -- A type assertion can hide a bigint. Abrupt completion must
                  -- leave the binding untouched, even for a declared number.
                  checkArithmetic c env1 (toVal ne nsh) e.id fun env2 =>
                    cellWrite c env2 l.sym (.var 0) e.id readBack
                return .letE le body
          | some (_, vsh) =>
            if opKind == "EqualsToken" then
              bindValue fuel c env r.id l.sym (some vsh) e.id readBack
            else if divisionOp bopOf || needsEff c env r.id then do
              -- the target is read before the right operand runs: its value is bound ahead of it
              let (le, lsh) ← expr fuel c env l.id
              let sc := 9600000 + e.id
              let body ← effVal fuel c ((sc, Sh.val) :: env) r.id fun env1 re => do
                let cur ← slotE env1 sc e.id
                let (ne, nsh) ← binary bopOf cur .val re .val e.id
                if divisionOp bopOf then
                  return ← checkArithmetic c env1 (toVal ne nsh) e.id fun env2 => do
                    let ce ← coerce (.var 0) .val vsh e.id
                    return .letE ce (← readBack ((l.sym, vsh) :: env2))
                let ce ← coerce ne nsh vsh e.id
                return .letE ce (← readBack ((l.sym, vsh) :: env1))
              return .letE (toVal le lsh) body
            else
              let rr ← exprTop fuel c env r.id
              withCallResult c env rr r.id fun env1 re rsh => do
                let (le, lsh) ← expr fuel c env1 l.id
                let (ne, nsh) ← binary bopOf le lsh re rsh e.id
                let ce ← coerce ne nsh vsh e.id
                return .letE ce (← readBack ((l.sym, vsh) :: env1))
        else if (l.kind == "PropertyAccessExpression" && hostish c env l) ||
            (l.kind == "ElementAccessExpression" && isHostNode c env l) then
          -- the written value is bound at its slot by the host write (`hostSetStmt`)
          hostSetStmt fuel c env e l r opKind (fun envB => do
            match vs with
            | none => k envB
            | some s => do
              let v ← slotE envB (9500000 + e.id) e.id
              return .letE v (← k ((s, Sh.val) :: envB)))
        else if c.heap && (l.kind == "PropertyAccessExpression" || l.kind == "ElementAccessExpression") then
          heapWrite fuel c env e l opKind r vs k
        else if (l.kind == "ArrayLiteralExpression" || l.kind == "ObjectLiteralExpression") && opKind == "EqualsToken" then
          destructAssign fuel c env e l r vs k
        else if vs.isNone && l.kind == "PropertyAccessExpression" && opKind == "EqualsToken" then
          match t.children l.id with
          | [o, m] =>
            if o.kind == "Identifier" && (lookupVar env o.sym).isSome && !protoNames.contains (t.nameOf m) then
              let some (oi, osh) := lookupVar env o.sym | refuse "js.refused.property-write" e.id
              if osh != .val then refuse "js.refused.property-write" e.id
              else
                let (re, rsh) ← expr fuel c env r.id
                let ne := libApp3 "js.lib.setProp" (.var oi) (strLitE (asciiUnits (t.nameOf m))) (toVal re rsh)
                return .letE ne (← k ((o.sym, Sh.val) :: env))
            else refuse "js.refused.property-write" e.id
          | _ => refuse "js.refused.property-write" e.id
        else if vs.isSome then refuse "js.refused.assignment-position" e.id
        else refuse "js.refused.assignment" e.id
  termination_by structural fuel

/-- `l &&= r`, `l ||= r`, `l ??= r` (ECMA-262 13.15.2): the target's reference, then its value; the right operand is evaluated
and stored only when the value does not decide the result (truthy, falsy, nullish), otherwise the value of the expression is the
target's. -/
def logicalAssign (fuel : Nat) (c : Ctx) (env : Env) (e l : NodeRec) (opKind : String) (r : NodeRec) (vs : Option Nat)
    (k : Cont) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let t := c.t
        if c.pure then refuse "js.refused.callback-effect" e.id
        else
        let sc := 9610000 + e.id
        let vslot := vs.getD (9630000 + e.id)
        -- the current value of the target, bound at `sc`, over the environment after the target's reference
        let readTarget (go : Env → TM Expr) : TM Expr :=
          if l.kind == "Identifier" then do
            match lookupVar env l.sym with
            | none => refuse "js.refused.module-mutation" e.id
            | some (_, .cell) =>
              withCellRead c env l fun envL cur => do
                return .letE cur (← go ((sc, Sh.val) :: envL))
            | some _ =>
              let (le, lsh) ← expr fuel c env l.id
              return .letE (toVal le lsh) (← go ((sc, Sh.val) :: env))
          else if c.heap && (l.kind == "PropertyAccessExpression" || l.kind == "ElementAccessExpression") then
            if l.kind == "PropertyAccessExpression" then
              match t.children l.id with
              | [o, m] => do
                let nm ← keyOfName c m
                if protoNames.contains nm || hostish c env l then refuse "js.refused.logical-assignment-target" e.id
                else
                  effExpr fuel c env o.id (preSlot o.id) fun envO =>
                    withUpdateRead c envO o none nm e.id fun envG cur => do
                      return .letE cur (← go ((sc, Sh.val) :: envG))
              | _ => refuse "js.refused.logical-assignment-target" e.id
            else
              match valueKids t l.id with
              | [o, kk] =>
                if hostish c env l then refuse "js.refused.logical-assignment-target" e.id
                else
                  effExpr fuel c env o.id (preSlot o.id) fun envO =>
                    effExpr fuel c envO kk.id (preSlot kk.id) fun envK =>
                      withUpdateRead c envK o (some kk) "" e.id fun envG cur => do
                        return .letE cur (← go ((sc, Sh.val) :: envG))
              | _ => refuse "js.refused.logical-assignment-target" e.id
          else refuse "js.refused.logical-assignment-target" e.id
        readTarget fun envT => do
          let jsym := 1100000 + e.id
          let (jfn, j) ← mkJoin c envT jsym (carriedOf envT ((rootIdent t l).toList.map (·.sym) ++ assignedIn t e.id ++ heapCarry c)) [(vslot, Sh.val)] (fun _ envIn => k envIn)
          let envJ : Env := (jsym, Sh.val) :: envT
          let cur ← slotE envJ sc e.id
          -- `decided`: the target's value is the result and the right operand is not evaluated
          let decided : Expr :=
            match opKind with
            | "QuestionQuestionEqualsToken" => boolNot (libApp1 "js.lib.isNullish" cur)
            | "BarBarEqualsToken" => libApp1 "js.lib.truthyVal" cur
            | _ => boolNot (libApp1 "js.lib.truthyVal" cur)
          let shortB ← jumpTo envJ j [cur] e.id
          let longB ← effExpr fuel c envJ r.id (preSlot r.id) fun envR =>
            assignStmt fuel c envR e l "EqualsToken" r none fun envS => do
              let rv ← slotE envS (preSlot r.id) e.id
              jumpTo envS j [rv] e.id
          return .letE jfn (.ite decided shortB longB)
  termination_by structural fuel

/-- `[a, b = d] = r` and `({ p, q: x } = r)` (ECMA-262 13.15.5): the source is evaluated first and bound, then each element is
read from it and assigned to its target (a local variable), in order; the value of the expression is the source. Targets that
are not variables, nested patterns and spreads are refused by name. -/
def destructAssign (fuel : Nat) (c : Ctx) (env : Env) (e l r : NodeRec) (vs : Option Nat) (k : Cont) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let t := c.t
        if c.pure then refuse "js.refused.callback-effect" e.id
        else
        let src := 9680000 + e.id
        let isArr := l.kind == "ArrayLiteralExpression"
        -- (target variable, property key text, default) of each element
        let mut elems : List (Nat × NodeRec × Option JsStr × Option NodeRec) := []
        let mut idx : Nat := 0
        for m in t.children l.id do
          if m.kind == "OmittedExpression" then idx := idx + 1
          else
            let (tgt, key, ini) : NodeRec × Option JsStr × Option NodeRec ←
              if isArr then
                if m.kind == "Identifier" then pure (m, none, none)
                else if m.kind == "BinaryExpression" then
                  match valueKids t m.id with
                  | [x, op, d] =>
                    if op.kind == "EqualsToken" && x.kind == "Identifier" then pure (x, none, some d)
                    else refuse "js.refused.destructuring-assignment" m.id
                  | _ => refuse "js.refused.destructuring-assignment" m.id
                else refuse "js.refused.destructuring-assignment" m.id
              else
                if m.kind == "ShorthandPropertyAssignment" then
                  match t.children m.id with
                  | [x] => do
                    unless x.kind == "Identifier" && mutableShorthandTarget c m x do
                      refuse "js.refused.destructuring-assignment" m.id
                    let some symbol := t.symbol? x.sym | refuse "js.refused.destructuring-assignment" m.id
                    pure (x, some symbol.name, none)
                  | _ => refuse "js.refused.destructuring-assignment" m.id
                else if m.kind == "PropertyAssignment" then
                  match t.children m.id with
                  | [kn, x] =>
                    if kn.kind != "Identifier" && kn.kind != "StringLiteral" then refuse "js.refused.destructuring-assignment" m.id
                    else
                      let kt ← match ← memberKey t kn with
                        | .name s => pure (asciiUnits s)
                        | .num _ s => pure (asciiUnits s)
                      if x.kind == "Identifier" then pure (x, some kt, none)
                      else if x.kind == "BinaryExpression" then
                        match valueKids t x.id with
                        | [y, op, d] =>
                          if op.kind == "EqualsToken" && y.kind == "Identifier" then pure (y, some kt, some d)
                          else refuse "js.refused.destructuring-assignment" m.id
                        | _ => refuse "js.refused.destructuring-assignment" m.id
                      else refuse "js.refused.destructuring-assignment" m.id
                  | _ => refuse "js.refused.destructuring-assignment" m.id
                else refuse "js.refused.destructuring-assignment" m.id
            if (lookupVar env tgt.sym).isNone then refuse "js.refused.module-mutation" m.id
            elems := elems ++ [(idx, tgt, key, ini)]
            idx := idx + 1
        bindValue fuel c env r.id src (some .val) e.id fun envS => destructGo fuel c envS e src vs elems k
  termination_by structural fuel

/-- The elements of a destructuring assignment, in order: each is read from the source bound at `src` and assigned to its
variable (a default replaces `undefined`); then the value of the expression, the source. -/
def destructGo (fuel : Nat) (c : Ctx) (envA : Env) (e : NodeRec) (src : Nat) (vs : Option Nat)
    (es : List (Nat × NodeRec × Option JsStr × Option NodeRec)) (k : Cont) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        match es with
        | [] =>
          match vs with
          | none => k envA
          | some s => do
            let v ← slotE envA src e.id
            return .letE v (← k ((s, Sh.val) :: envA))
        | (i, tgt, key, ini) :: rest => do
          let srcE ← slotE envA src e.id
          let raw : Expr ←
            match key with
            | some kt => propGet c envA srcE (strLitE kt)
            | none =>
              match bitsOfInt (i : Int) with
              | some b =>
                if c.heap then do pure (libApp3 "js.heap.getElem" srcE (numV (f64 b)) (← heapVar envA))
                else pure (libApp2 "js.lib.idxGet" srcE (numV (f64 b)))
              | none => refuse "js.refused.destructuring-assignment" e.id
          let assign (envD : Env) (valE : Expr) : TM Expr := do
            match lookupVar envD tgt.sym with
            | some (_, .cell) =>
              checkCellTarget c tgt
              cellWrite c envD tgt.sym valE e.id (fun envW => destructGo fuel c envW e src vs rest k) (tdzName c tgt)
            | some (_, vsh) => do
              let ce ← coerce valE .val vsh e.id
              return .letE ce (← destructGo fuel c ((tgt.sym, vsh) :: envD) e src vs rest k)
            | none => refuse "js.refused.module-mutation" e.id
          match ini with
          | none => assign envA raw
          | some d =>
            if needsEff c envA d.id then refuse "js.refused.destructuring-assignment" d.id
            else do
              let env1 : Env := (0, Sh.val) :: envA
              let (ie, ish) ← expr fuel c env1 d.id
              let valE : Expr := .ite (libApp2 "js.lib.seq" (.var 0) undefV) (toVal ie ish) (.var 0)
              let inner ← assign ((0, Sh.val) :: envA) valE
              return .letE raw inner
  termination_by structural fuel

/-- An expression evaluated for its effect (its value is dropped). -/
def effectStmt (fuel : Nat) (c : Ctx) (env : Env) (e : NodeRec) (k : Cont) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        if needsEff c env e.id then effVal fuel c env e.id fun env1 _ => k env1
        else
          let r ← exprTop fuel c env e.id
          if r.heapRes then
            checkThenRes c env r.e e.id fun env1 => k env1
          else if r.needsCheck then
            checkThen c env r.e e.id fun env1 => k env1
          else
            return .letE r.e (← k ((0, r.sh) :: env))
  termination_by structural fuel

def ifStmt (fuel : Nat) (c : Ctx) (env : Env) (s : NodeRec) (k : Cont) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let t := c.t
        match valueKids t s.id with
        | cnd :: th :: el =>
          let thenL := stmtList t th
          let elseL := match el with | [e] => stmtList t e | _ => []
          let hasElse := !el.isEmpty
          let termA := terminates t thenL
          let termB := hasElse && terminates t elseL
          if termA && termB then
            condVal fuel c env cnd.id fun envC cond => do
              let a ← stmts fuel c envC thenL (deadKc c)
              let b ← stmts fuel c envC elseL (deadKc c)
              return .ite cond a b
          else if termA then
            condVal fuel c env cnd.id fun envC cond => do
              let a ← stmts fuel c envC thenL (deadKc c)
              let b ← stmts fuel c envC elseL k
              return .ite cond a b
          else if termB then
            condVal fuel c env cnd.id fun envC cond => do
              let a ← stmts fuel c envC thenL k
              let b ← stmts fuel c envC elseL (deadKc c)
              return .ite cond a b
          else
            let ms := carriedOf env (assignedIn t th.id ++ (match el with | [e] => assignedIn t e.id | _ => []) ++ heapCarry c)
            let jsym := 1000000 + s.id
            let (jfn, j) ← mkJoin c env jsym ms [] (fun _ envIn => k envIn)
            let envJ : Env := (jsym, Sh.val) :: env
            let body ← condVal fuel c envJ cnd.id fun envC cond => do
              let a ← stmts fuel c envC thenL (fun e' => jumpTo e' j [] s.id)
              let b ← stmts fuel c envC elseL (fun e' => jumpTo e' j [] s.id)
              return .ite cond a b
            return .letE jfn body
        | _ => refuse "js.refused.if-shape" s.id
  termination_by structural fuel

/-- The loop `while (cond) body` with an optional increment, translated with a break join and a recursive closure. -/
def loopCore (fuel : Nat) (c : Ctx) (env : Env) (s : NodeRec) (condId : Nat) (incr : Env → Cont → TM Expr)
    (bodyEntry : Ctx → Env → Cont → TM Expr) (carriedExtra : List Nat) (k : Cont) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let t := c.t
        let ms := carriedOf env (carriedExtra ++ assignedIn t s.id ++ heapCarry c)
        let esym := 2000000 + s.id
        let lsym := 3000000 + s.id
        let (efn, ej) ← mkJoin c env esym ms [] (fun _ envIn => k envIn)
        let envA : Env := (esym, Sh.val) :: env
        let (lfn, lj) ← mkJoin c envA lsym ms [] (fun lj envL => do
          let c' : Ctx := pushLoop c ej (fun envX => incr envX (fun envY => jumpTo envY lj [] s.id))
          condVal fuel c' envL condId fun envC cond => do
            let bodyE ← bodyEntry c' envC (fun envB => incr envB (fun envY => jumpTo envY lj [] s.id))
            let exit ← jumpTo envC ej [] s.id
            return .ite cond bodyE exit)
        let envL0 : Env := (lsym, Sh.val) :: envA
        let entry ← jumpTo envL0 lj [] s.id
        return .letE efn (.letE lfn entry)
  termination_by structural fuel

def forStmt (fuel : Nat) (c : Ctx) (env : Env) (s : NodeRec) (k : Cont) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let t := c.t
        match valueKids t s.id with
        | [init, cnd, incr, body] =>
          if init.kind != "VariableDeclarationList" || init.flags % 4 == 0 then refuse "js.refused.for-shape" s.id
          else
            -- A closure created by the initializer retains the header
            -- environment. Even the first test uses a distinct let cell.
            -- A const does not participate in CreatePerIterationEnvironment.
            let perIter : List (Nat × Nat) :=
              if init.flags % 4 != 1 then [] else
              (valueKids t init.id).flatMap fun d =>
                match valueKids t d.id with
                | nm :: _ => if nm.kind == "Identifier" && c.boxed.contains nm.sym then [(nm.sym, d.id)] else []
                | [] => []
            let ds := valueKids t init.id
            reserveDeclarations c env ds fun envD =>
              declChain fuel c envD ds <| perIterAll c perIter fun env1 =>
                loopCore fuel c env1 s cnd.id
                  (fun envX kk => perIterAll c perIter (fun envY => exprStmt fuel c envY incr kk) envX)
                  (fun c' envL kk => stmt fuel c' envL body kk) (perIter.map Prod.fst) k
        | _ => refuse "js.refused.for-shape" s.id
  termination_by structural fuel

def whileStmt (fuel : Nat) (c : Ctx) (env : Env) (s : NodeRec) (k : Cont) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let t := c.t
        match valueKids t s.id with
        | [cnd, body] =>
          loopCore fuel c env s cnd.id (fun envX kk => kk envX) (fun c' envL kk => stmt fuel c' envL body kk) [] k
        | _ => refuse "js.refused.while-shape" s.id
  termination_by structural fuel

/-- The loop of a `do body while (cnd)`: the body runs first, then the test, then the body again while the test holds, the
`while` loop's join structure (`loopCore`) with the first pass entering at the body instead of at the test. A `break` in
the body (or in a nested statement of it) jumps to the exit, and a `continue` to the test, as in `while`. -/
def doLoopCore (fuel : Nat) (c : Ctx) (env : Env) (s : NodeRec) (condId : Nat)
    (bodyEntry : Ctx → Env → Cont → TM Expr) (k : Cont) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let t := c.t
        let ms := carriedOf env (assignedIn t s.id ++ heapCarry c)
        let esym := 2000000 + s.id
        let lsym := 3000000 + s.id
        let (efn, ej) ← mkJoin c env esym ms [] (fun _ envIn => k envIn)
        let envA : Env := (esym, Sh.val) :: env
        let (lfn, lj) ← mkJoin c envA lsym ms [] (fun lj envL => do
          let c' : Ctx := pushLoop c ej (fun envX => jumpTo envX lj [] s.id)
          condVal fuel c' envL condId fun envC cond => do
            let bodyE ← bodyEntry c' envC (fun envB => jumpTo envB lj [] s.id)
            let exit ← jumpTo envC ej [] s.id
            return .ite cond bodyE exit)
        let envL0 : Env := (lsym, Sh.val) :: envA
        let c'' : Ctx := pushLoop c ej (fun envX => jumpTo envX lj [] s.id)
        let entry ← bodyEntry c'' envL0 (fun envB => jumpTo envB lj [] s.id)
        return .letE efn (.letE lfn entry)
  termination_by structural fuel

/-- `do body while (cnd)` (ECMA-262 14.7.2): the loop of `doLoopCore`, whose first pass starts at the body. -/
def doWhileStmt (fuel : Nat) (c : Ctx) (env : Env) (s : NodeRec) (k : Cont) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let t := c.t
        match valueKids t s.id with
        | [body, cnd] => doLoopCore fuel c env s cnd.id (fun c' envL kk => stmt fuel c' envL body kk) k
        | _ => refuse "js.refused.do-statement" s.id
  termination_by structural fuel

/-- `for (const x of xs) body`: an index loop over the array value of `xs`. In a function that threads the heap, the
iteration of a `Set` or a `Map` (or of its `keys()`, `values()` or `entries()`) walks the entry list of the collection
live: the length is read at every step, a deleted entry is skipped and an entry appended meanwhile is visited
(`TypeScriptPlugin.JsCollections`). -/
def forOfStmt (fuel : Nat) (c : Ctx) (env : Env) (s : NodeRec) (k : Cont) (forIn : Bool := false) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let t := c.t
        match valueKids t s.id with
        | [init, iter, body] =>
          if init.kind != "VariableDeclarationList" then refuse "js.refused.for-of-shape" s.id
          else
            match valueKids t init.id with
            | [d] =>
              match valueKids t d.id with
              | [nm] =>
                if nm.kind != "Identifier" && (forIn || !c.heap || init.flags % 4 == 0 ||
                    !["ArrayBindingPattern", "ObjectBindingPattern"].contains nm.kind) then
                  refuse "js.refused.for-of-pattern" s.id
                else
                  let go (env : Env) (ie : Expr) (ish : Sh) (mode : Option Int) : TM Expr := do
                    let arrSym := 4000000 + s.id
                    let idxSym := 5000000 + s.id
                    let env1 : Env := (arrSym, Sh.val) :: env
                    let env2 : Env := (idxSym, Sh.num) :: env1
                    -- the loop condition and the element binding are built here, not from nodes
                    let ms := carriedOf env2 (idxSym :: assignedIn t s.id ++ heapCarry c)
                    let esym := 2000000 + s.id
                    let lsym := 3000000 + s.id
                    let (efn, ej) ← mkJoin c env2 esym ms [] (fun _ envIn => k envIn)
                    let envA : Env := (esym, Sh.val) :: env2
                    let (lfn, lj) ← mkJoin c envA lsym ms [] (fun lj envL => do
                      let incr : Env → Cont → TM Expr := fun envX kk => do
                        let some (xi, _) := lookupVar envX idxSym | refuse "js.refused.internal-carried" s.id
                        let nextE : Expr ←
                          match mode with
                          | some _ => do
                            let some (ai, _) := lookupVar envX arrSym | refuse "js.refused.internal-carried" s.id
                            pure (libApp3 "js.heap.collIterSkip" (.var ai) (fBin .add (.var xi) fOne) (← heapVar envX))
                          | none => pure (fBin .add (.var xi) fOne)
                        return .letE nextE (← kk ((idxSym, Sh.num) :: envX))
                      let c' : Ctx := pushLoop c ej (fun envX => incr envX (fun envY => jumpTo envY lj [] s.id))
                      let some (ai, _) := lookupVar envL arrSym | refuse "js.refused.internal-carried" s.id
                      let some (xi, _) := lookupVar envL idxSym | refuse "js.refused.internal-carried" s.id
                      let cond ← if c.heap then do
                        let hv ← heapVar envL
                        pure (fCmp .lt (.var xi) (libApp2 (if mode.isSome then "js.heap.collIterLen" else "js.heap.iterLen") (.var ai) hv))
                      else pure (fCmp .lt (.var xi) (libApp1 "js.lib.arrLenNum" (.var ai)))
                      let bodyInner ← bindIteration c' envL nm fun envB =>
                        stmt fuel c' envB body (fun envB' => incr envB' (fun envY => jumpTo envY lj [] s.id))
                      let elem ← if c.heap then do
                        let hv ← heapVar envL
                        match mode with
                        | some m => pure (libAppN "js.heap.collIterAt" [.var ai, .var xi, intLit m, hv])
                        | none => pure (libApp3 "js.heap.iterAt" (.var ai) (.var xi) hv)
                      else pure (libApp2 "js.lib.arrAt" (.var ai) (.var xi))
                      let exit ← jumpTo envL ej [] s.id
                      return .ite cond (.letE elem bodyInner) exit)
                    let envL0 : Env := (lsym, Sh.val) :: envA
                    let entry ← jumpTo envL0 lj [] s.id
                    let start : Expr ←
                      match mode with
                      | some _ => pure (libApp3 "js.heap.collIterSkip" (.var 0) fZero (← heapVar env1))
                      | none => pure fZero
                    let input := toVal ie ish
                    let checked ← if nm.kind != "Identifier" && mode.isNone then do
                        pure (libAppN "js.heap.patternSource" [input, intLit 1, strLitE #[], ← heapVar env])
                      else pure input
                    return .letE (libApp1 (if c.heap then "js.heap.iterSrc" else "js.lib.iterArr") checked)
                      (.letE start (.letE efn (.letE lfn entry)))
                  match (if c.heap && !forIn then collView c iter else none) with
                  | some (recv, md) =>
                    let rsym := 8300000 + recv.id
                    let m : Int := if md < 0 then (if collKind c recv == some 4 then 2 else 0) else md
                    effExpr fuel c env recv.id rsym fun envR => do
                      let re ← slotE envR rsym s.id
                      let re := collectionReceiver c recv re (← heapVar envR)
                      if nm.kind == "Identifier" then go envR re .val (some m)
                      else
                        let meth := if md < 0 then "" else if md == 0 then "keys" else if md == 1 then "values" else "entries"
                        let kind := intLit ((collKind c recv).getD 0 : Int)
                        let checked := libAppN "js.heap.patternSource" [re, kind, strLitE (asciiUnits meth), ← heapVar envR]
                        go envR checked .val (some m)
                  | none =>
                    if !forIn && c.heap && (protoIterable t iter || (nm.kind == "Identifier" && recvIsArray c iter)) then
                      if nm.kind == "Identifier" then forOfProto fuel c env s nm iter body k
                      else refuse "js.refused.for-of-pattern-iterator" s.id
                    else
                    if forIn then
                      -- the keys of the object (and its prototypes) as an array of strings, walked as the iterable
                      if !c.heap then refuse "js.refused.for-in-pure" s.id
                      else if needsEff c env iter.id then
                        effVal fuel c env iter.id fun envI ie => do
                          go envI (libApp2 "js.forIn.keys" ie (← heapVar envI)) .val none
                      else do
                        let (ie, ish) ← expr fuel c env iter.id
                        go env (libApp2 "js.forIn.keys" (toVal ie ish) (← heapVar env)) .val none
                    else if c.heap && (tdzName c iter).isSome then
                      -- a binding that may be in its temporal dead zone is read with the check
                      let isym := 8300000 + iter.id
                      effExpr fuel c env iter.id isym fun envI => do
                        let ie ← slotE envI isym s.id
                        go envI ie .val none
                    else if mayHostColl c env iter then
                      -- the iteration of a host collection: its recorded elements are one host request
                      -- (`js.host.iterElemsV`/`H`: `[iter, h]` answered as an array value), then walked as that array
                      if c.pure then refuse "js.refused.host-iteration" iter.id
                      else do
                        markHost
                        markThrows
                        let goHost (envI : Env) (ie : Expr) : TM Expr := do
                          if c.heap then do
                            let hv ← heapVar envI
                            checkThenRes c envI (libApp2 "js.host.iterElemsH" ie hv) s.id fun envM =>
                              go envM (.var 0) .val none
                          else
                            checkThen c envI (libApp1 "js.host.iterElemsV" ie) s.id fun envM =>
                              go envM (.var 0) .val none
                        if needsEff c env iter.id then
                          effVal fuel c env iter.id fun envI ie => goHost envI ie
                        else do
                          let (ie, ish) ← expr fuel c env iter.id
                          goHost env (toVal ie ish)
                    else if needsEff c env iter.id then
                      -- the iterable is evaluated once, before the first step, with its effects in order
                      effVal fuel c env iter.id fun envI ie => go envI ie .val none
                    else
                      let (ie, ish) ← expr fuel c env iter.id
                      go env ie ish none
              | _ => refuse "js.refused.for-of-shape" s.id
            | _ => refuse "js.refused.for-of-shape" s.id
        | _ => refuse "js.refused.for-of-shape" s.id
  termination_by structural fuel

/-- `for (const x of iterable) body` over anything the iteration protocol walks (ECMA-262 14.7.5, `ForIn/OfBodyEvaluation`): the
iterator is opened once; each step asks it for the next value; `break` (and a `return` through the loop) closes it
(`IteratorClose`), a throw out of the body closes it and goes on, and an iterator that is done is not closed. -/
def forOfProto (fuel : Nat) (c : Ctx) (env : Env) (s nm iter body : NodeRec) (k : Cont) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let t := c.t
        effVal fuel c env iter.id fun env1 ie => do
          markHeap
          markThrows
          let hv1 ← heapVar env1
          checkThenRes c env1 (libApp2 "js.heap.itOpen" ie hv1) s.id fun envA => do
            let itSym := 4000000 + s.id
            let envI : Env := (itSym, Sh.val) :: envA
            let ms := carriedOf envI (assignedIn t s.id ++ heapCarry c)
            let esym := 2000000 + s.id
            let (efn, ej) ← mkJoin c envI esym ms [] (fun _ envIn => k envIn)
            let envE : Env := (esym, Sh.val) :: envI
            -- `break`: close the iterator, then leave
            let bsym := 2100000 + s.id
            let (bfn, bj) ← mkJoin c envE bsym ms [] (fun _ envIn => do
              let some (ii, _) := lookupVar envIn itSym | refuse "js.refused.internal-carried" s.id
              let hvb ← heapVar envIn
              checkThenRes c envIn (libApp3 "js.heap.itClose" (.var ii) (boolLit false) hvb) s.id fun envC =>
                jumpTo envC ej [] s.id)
            let envBk : Env := (bsym, Sh.val) :: envE
            -- a throw out of the body: close the iterator (ignoring an error of the close), then throw on
            let xsym := 2200000 + s.id
            let exSym := 2300000 + s.id
            let (xfn, xj) ← mkJoin c envBk xsym ms [(exSym, Sh.val)] (fun _ envIn => do
              let some (ii, _) := lookupVar envIn itSym | refuse "js.refused.internal-carried" s.id
              let hvb ← heapVar envIn
              checkThenRes c envIn (libApp3 "js.heap.itClose" (.var ii) (boolLit true) hvb) s.id fun envC => do
                let some (ei, _) := lookupVar envC exSym | refuse "js.refused.internal-carried" s.id
                throwPath c envC (throwV (.var ei)) s.id)
            let envX : Env := (xsym, Sh.val) :: envBk
            let lsym := 3000000 + s.id
            let (lfn, lj) ← mkJoin c envX lsym ms [] (fun lj envL => do
              let some (ii, _) := lookupVar envL itSym | refuse "js.refused.internal-carried" s.id
              let hvL ← heapVar envL
              checkThenRes c envL (libAppN "js.heap.itStep" [.var ii, intLit 0, undefV, hvL]) s.id fun envB => do
                let packSym := 2400000 + s.id
                let envP : Env := (packSym, Sh.val) :: envB
                let some (pi, _) := lookupVar envP packSym | refuse "js.refused.internal-carried" s.id
                let exit ← jumpTo envP ej [] s.id
                let c0 : Ctx := pushLoop c bj (fun envY => jumpTo envY lj [] s.id)
                let c' : Ctx := { c0 with catchT := some xj, closers := itSym :: c.closers,
                                          loops := match c0.loops with
                                            | l :: rest => { l with closes := true } :: rest
                                            | [] => [] }
                let bodyInner ← bindIteration c' envP nm fun envBd =>
                  stmt fuel c' envBd body (fun envB' => jumpTo envB' lj [] s.id)
                return .letE (.var 0)
                  (.ite (libApp1 "js.heap.packDone" (.var pi)) exit
                    (.letE (libApp1 "js.heap.packVal" (.var pi)) bodyInner)))
            let envL0 : Env := (lsym, Sh.val) :: envX
            let entry ← jumpTo envL0 lj [] s.id
            return .letE (.var 0) (.letE efn (.letE bfn (.letE xfn (.letE lfn entry))))
  termination_by structural fuel

/-- `try { A } catch (e) { B }`; `finally` is refused. -/
def tryStmt (fuel : Nat) (c : Ctx) (env : Env) (s : NodeRec) (k : Cont) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let t := c.t
        if c.pure then refuse "js.refused.callback-effect" s.id
        else
          match valueKids t s.id with
          | [tryB, catchC] =>
            if tryB.kind != "Block" || catchC.kind != "CatchClause" then refuse "js.refused.try-shape" s.id
            else
              let ck := valueKids t catchC.id
              let (eSym, catchB) ← match ck with
                | [vd, b] =>
                  match valueKids t vd.id with
                  | [nm] => if nm.kind == "Identifier" then pure (nm.sym, b) else refuse "js.refused.catch-pattern" s.id
                  | _ => refuse "js.refused.catch-pattern" s.id
                | [b] => pure ((0 : Nat), b)
                | _ => refuse "js.refused.try-shape" s.id
              let tryL := t.children tryB.id
              let catchL := t.children catchB.id
              let mj := carriedOf env (assignedIn t tryB.id ++ assignedIn t catchB.id ++ heapCarry c)
              let jsym := 1000000 + s.id
              let (jfn, jj) ← mkJoin c env jsym mj [] (fun _ envIn => k envIn)
              let envJ : Env := (jsym, Sh.val) :: env
              let mh := carriedOf envJ (assignedIn t tryB.id ++ heapCarry c)
              let hsym := 2000000 + s.id
              let (hfn, hj) ← mkJoin c envJ hsym mh [(eSym, Sh.val)] (fun _ envH =>
                genGuard c envH s.id (stmts fuel c envH catchL (fun e' => jumpTo e' jj [] s.id)))
              let envH0 : Env := (hsym, Sh.val) :: envJ
              let saved ← get
              set ({ saved with throws := false } : Flags)
              let tryE ← stmts fuel { c with catchT := some hj } envH0 tryL (fun e' => jumpTo e' jj [] s.id)
              let afterTry ← get
              set ({ throws := saved.throws, host := afterTry.host || saved.host, heap := afterTry.heap || saved.heap } : Flags)
              return .letE jfn (.letE hfn tryE)
          | _ => refuse "js.refused.try-shape" s.id
  termination_by structural fuel
/-- `try { A } [catch (e) { B }] finally { F }` (ECMA-262 14.15.3). The finally block runs after the try (or catch) block
completes normally, and after a throw that leaves it: a throw is then propagated again (to the enclosing handler, or out
of the function). A `return`, `break` or `continue` inside the try or catch block runs the finally block first (a copy of
it at that statement, in the context outside the statement), and then goes on to where it was going; an abrupt completion of
the finally block itself replaces whatever was pending, since the pending completion is only continued when the block ends
normally (WG-6639). -/
def tryFinally (fuel : Nat) (c : Ctx) (env : Env) (s : NodeRec) (k : Cont) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let t := c.t
        if c.pure then refuse "js.refused.callback-effect" s.id
        else
          let parts : Option (NodeRec × Option NodeRec × NodeRec) :=
            match valueKids t s.id with
            | [tryB, catchC, finB] => if catchC.kind == "CatchClause" then some (tryB, some catchC, finB) else none
            | [tryB, finB] => if finB.kind == "Block" then some (tryB, none, finB) else none
            | _ => none
          match parts with
          | none => refuse "js.refused.try-shape" s.id
          | some (tryB, catchC?, finB) =>
            if tryB.kind != "Block" || finB.kind != "Block" then refuse "js.refused.try-shape" s.id
            else do
              let fL := t.children finB.id
              let tryL := t.children tryB.id
              let mj := carriedOf env (assignedIn t tryB.id ++ assignedIn t finB.id ++ heapCarry c ++
                (match catchC? with | some cc => assignedIn t cc.id | none => []))
              let finSym := 1500000 + s.id
              let rethrowSym := 1600000 + s.id
              -- the finally block, then the normal completion
              let (finFn, finJ) ← mkJoin c env finSym mj [] (fun _ envF => stmts fuel c envF fL k)
              let envFin : Env := (finSym, Sh.val) :: env
              -- a throw that reached the finally block is propagated again, after it
              let (rethFn, rethJ) ← mkJoin c envFin rethrowSym mj [(rethrowSym + 1, Sh.val)] (fun _ envR => do
                pure ()
                stmts fuel c envR fL (fun e' => do
                  let some (pj, _) := lookupVar e' (rethrowSym + 1) | refuse "js.refused.internal-carried" s.id
                  throwPath c e' (throwV (.var pj)) s.id))
              let envRj : Env := (rethrowSym, Sh.val) :: envFin
              -- a `return`, `break` or `continue` inside runs a copy of the finally block, then continues as it would have
              let finInline (envX : Env) (kk : Env → TM Expr) : TM Expr := stmts fuel c envX fL kk
              let wrapped : List LoopCtx := c.loops.map fun l =>
                { l with brkK := some (fun envX => finInline envX (fun e' => leaveLoop l e' s.id)),
                         cont := fun envX => finInline envX l.cont }
              let hook : Nat × (Env → Nat → Nat → TM Expr) :=
                (c.closers.length, fun envX retSym node => finInline envX (fun e' => retFinish c e' retSym node))
              let cw : Ctx := { c with loops := wrapped, retHook := some hook }
              let inner : Ctx := { cw with catchT := some rethJ }
              match catchC? with
              | none =>
                let tryE ← stmts fuel inner envRj tryL (fun e' => jumpTo e' finJ [] s.id)
                return .letE finFn (.letE rethFn tryE)
              | some cc =>
                let ck := valueKids t cc.id
                let (eSym, catchB) ← match ck with
                  | [vd, b] =>
                    match valueKids t vd.id with
                    | [nm] => if nm.kind == "Identifier" then pure (nm.sym, b) else refuse "js.refused.catch-pattern" s.id
                    | _ => refuse "js.refused.catch-pattern" s.id
                  | [b] => pure ((0 : Nat), b)
                  | _ => refuse "js.refused.try-shape" s.id
                let hsym := 2000000 + s.id
                let catchL := t.children catchB.id
                let (hfn, hj) ← mkJoin c envRj hsym mj [(eSym, Sh.val)] (fun _ envH =>
                  genGuard inner envH s.id (stmts fuel inner envH catchL (fun e' => jumpTo e' finJ [] s.id)))
                let envH0 : Env := (hsym, Sh.val) :: envRj
                let tryE ← stmts fuel { cw with catchT := some hj } envH0 tryL (fun e' => jumpTo e' finJ [] s.id)
                return .letE finFn (.letE rethFn (.letE hfn tryE))
  termination_by structural fuel

/-- The tests of a `switch`, in source order (ECMA-262 14.12.4): each case expression is strictly equal to the
discriminant (bound at `dsym`, the head of `env`) or the next is tried; when none is equal, the default clause runs, or
nothing does. Each answer jumps to the body join of its clause. -/
def switchTests (fuel : Nat) (c : Ctx) (env : Env) (node : Nat) (dsym : Nat) (tests : List (Nat × NodeRec)) (dflt : Option Nat)
    (targets : List (Nat × Join)) (endJ : Join) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let target (i : Nat) : TM Expr :=
          match targets.lookup i with
          | some j => jumpTo env j [] node
          | none => refuse "js.refused.switch-shape" node
        match tests with
        | [] => match dflt with
          | some i => target i
          | none => jumpTo env endJ [] node
        | (i, e) :: rest =>
          if needsEff c env e.id then
            -- a test with an effect is evaluated when the tests before it have not matched, in order
            effVal fuel c env e.id fun envT te => do
              let dE ← slotE envT dsym node
              let hit ← (match targets.lookup i with
                | some j => jumpTo envT j [] node
                | none => refuse "js.refused.switch-shape" node)
              let miss ← switchTests fuel c envT node dsym rest dflt targets endJ
              return .ite (libApp2 "js.lib.seq" dE te) hit miss
          else do
            let (te, tsh) ← expr fuel c env e.id
            let hit ← target i
            let miss ← switchTests fuel c env node dsym rest dflt targets endJ
            return .ite (libApp2 "js.lib.seq" (← slotE env dsym node) (toVal te tsh)) hit miss
  termination_by structural fuel

/-- `switch (d) { case e: S; ... default: S }` (ECMA-262 14.12.4). The clause the tests select runs, and each clause falls
through to the next until a `break` (which leaves the switch: an unlabelled `break` in it targets the switch, a `continue`
passes through it). Each clause body is a join that continues with the next clause's body. A lexical declaration directly in
a clause and more than 62 clauses are refused by name; the discriminant and the tests are evaluated in order, with their effects. -/
def switchStmt (fuel : Nat) (c : Ctx) (env : Env) (s : NodeRec) (k : Cont) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let t := c.t
        match valueKids t s.id with
        | [d, block] =>
          if block.kind != "CaseBlock" then refuse "js.refused.switch-shape" s.id
          else do
            let clauses := valueKids t block.id
            let testOf (cl : NodeRec) : Option NodeRec := if cl.kind == "CaseClause" then (valueKids t cl.id).head? else none
            let stmtsOf (cl : NodeRec) : List NodeRec := if cl.kind == "CaseClause" then (valueKids t cl.id).drop 1 else valueKids t cl.id
            let lexical (x : NodeRec) : Bool :=
              x.kind == "FunctionDeclaration" || x.kind == "ClassDeclaration" ||
                (x.kind == "VariableStatement" && (valueKids t x.id).any (fun dl => dl.flags % 4 != 0))
            if clauses.any (fun cl => (stmtsOf cl).any lexical) then refuse "js.refused.switch-declaration" s.id
            else if clauses.length > 62 then refuse "js.refused.switch-clauses" s.id
            else do
              let n := clauses.length
              let endSym := 7000000 + s.id * 64 + 63
              let dsym := 7000000 + s.id * 64 + 62
              let mj := carriedOf env (assignedIn t s.id ++ heapCarry c)
              let (endFn, endJ) ← mkJoin c env endSym mj [] (fun _ envIn => k envIn)
              let mut wraps : List Expr := [endFn]
              let mut envCur : Env := (endSym, Sh.val) :: env
              let mut nextJ := endJ
              let mut targets : List (Nat × Join) := []
              for i in (List.range n).reverse do
                let some cl := clauses[i]? | refuse "js.refused.switch-shape" s.id
                let sym := 7000000 + s.id * 64 + i
                let c' : Ctx := { c with loops := { brk := endJ, cont := fun _ => refuse "js.refused.continue-outside-loop" s.id,
                                                    name := "", isBlock := false, isSwitch := true } :: c.loops }
                let fall := nextJ
                let (bfn, bj) ← mkJoin c envCur sym mj [] (fun _ envIn =>
                  stmts fuel c' envIn (stmtsOf cl) (fun e' => jumpTo e' fall [] s.id))
                wraps := wraps ++ [bfn]
                targets := (i, bj) :: targets
                envCur := (sym, Sh.val) :: envCur
                nextJ := bj
              let tests : List (Nat × NodeRec) := (List.range n).filterMap fun i =>
                (clauses[i]?.bind testOf).map fun e => (i, e)
              let dflt := (List.range n).find? (fun i => (clauses[i]?.map (·.kind == "DefaultClause")).getD false)
              let body : Expr ←
                if needsEff c envCur d.id then
                  -- the discriminant is evaluated first, with its effects in order
                  effVal fuel c envCur d.id fun envE de => do
                    let envD : Env := (dsym, Sh.val) :: envE
                    let dispatch ← switchTests fuel c envD s.id dsym tests dflt targets endJ
                    return .letE de dispatch
                else do
                  let (de, dsh) ← expr fuel c envCur d.id
                  let envD : Env := (dsym, Sh.val) :: envCur
                  let dispatch ← switchTests fuel c envD s.id dsym tests dflt targets endJ
                  pure (.letE (toVal de dsh) dispatch)
              return wraps.foldr (fun w acc => .letE w acc) body
        | _ => refuse "js.refused.switch-shape" s.id
  termination_by structural fuel



/-- `++x` / `x--` (ECMA-262 13.4.2 to 13.4.5). For a cell, sequence GetBindingValue
before the update and preserve the numeric kind, including BigInt. Postfix returns the
old numeric value and prefix the value just written. -/
def incEff (c : Ctx) (env : Env) (id : Nat) (x : NodeRec) (isInc isPre : Bool) (dest : Nat) (k : Env → TM Expr) : TM Expr :=
  if c.pure then refuse "js.refused.callback-effect" id
  else
    match lookupVar env x.sym with
    | none => refuse "js.refused.module-mutation" id
    | some (_, .cell) => do
      checkCellTarget c x
      withCellRead c env x fun envR le => do
        let curSym := 8400000 + id
        let envC : Env := (curSym, Sh.val) :: envR
        let cur := updateNumeric le
        let updated := stepNumeric isInc (.var 0)
        let body ← cellWrite c envC x.sym updated id fun envW => do
          let resE ← if isPre then cellRead envW x.sym id else slotE envW curSym id
          let body ← k ((dest, Sh.val) :: envW)
          return .letE resE body
        return .letE cur body
    | some (i, .val) => do
      let envN : Env := (x.sym, Sh.val) :: (0, Sh.val) :: env
      let body ← k ((dest, Sh.val) :: envN)
      return .letE (updateNumeric (.var i)) (.letE (stepNumeric isInc (.var 0))
        (.letE (.var (if isPre then 0 else 1)) body))
    | some (i, sh) => do
      let op : FloatOp := if isInc then .add else .sub
      let cur ← toNum (.var i) sh id
      let curSym := 8400000 + id
      let envC : Env := (curSym, Sh.num) :: env
      -- inside envC the old number is index 0
      let ce ← coerce (fBin op (.var 0) fOne) .num sh id
      let envN : Env := (x.sym, sh) :: envC
      -- inside envN the new binding is index 0 and the old number index 1
      let resE := if isPre then numV (fBin op (.var 1) fOne) else numV (.var 1)
      let body ← k ((dest, Sh.val) :: envN)
      return .letE cur (.letE ce (.letE resE body))

/-- `o.k++`, `o.k--`, `++o.k`, `--o.k` and the element forms as an expression (ECMA-262 13.4): the object and the key are
evaluated and bound, the old value is read and converted to a number, the new number is written like an ordinary assignment,
and the value of the expression is the old number (postfix) or the new one (prefix). -/
def incProp (fuel : Nat) (c : Ctx) (env : Env) (a : NodeRec) (isInc post : Bool) (dest : Nat) (k : Env → TM Expr) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let t := c.t
        let (o, kOpt, name) : NodeRec × Option NodeRec × String ←
          if a.kind == "PropertyAccessExpression" then
            match t.children a.id with
            | [o, m] =>
              let nm ← keyOfName c m
              if protoNames.contains nm then refuse "js.refused.prototype-property" a.id
              else pure (o, none, nm)
            | _ => refuse "js.refused.property-write" a.id
          else
            match valueKids t a.id with
            | [o, kk] => pure (o, some kk, "")
            | _ => refuse "js.refused.property-write" a.id
        let afterKey (envK : Env) : TM Expr := do
          withUpdateRead c envK o kOpt name a.id fun envG curE => do
            let sold := 9650000 + a.id
            let envO : Env := (sold, Sh.val) :: envG
            let envN : Env := (preSlot a.id, Sh.val) :: envO
            let body ← heapWrite fuel c envN a a "EqualsToken" a none fun envW => do
              let v ← slotE envW (if post then sold else preSlot a.id) a.id
              return .letE v (← k ((dest, Sh.val) :: envW))
            return .letE (updateNumeric curE) (.letE (stepNumeric isInc (.var 0)) body)
        effExpr fuel c env o.id (preSlot o.id) fun envO =>
          match kOpt with
          | none => afterKey envO
          | some kk => effExpr fuel c envO kk.id (preSlot kk.id) afterKey
  termination_by structural fuel

/-- An expression of a function that threads the heap, evaluated with its effects in order: the value is bound at `dest`
(a value) and the continuation `k` receives the environment after it. A literal allocates; an expression without a
heap effect is the plain translation; `new` of a class, a method or accessor call and a call of a function that threads
the heap are sequenced with the heap, and a thrown completion is propagated. -/
def effExpr (fuel : Nat) (c : Ctx) (env : Env) (id : Nat) (dest : Nat) (k : Env → TM Expr) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        match lookupVar env (preSlot id) with
        | some (i, _) =>
          -- an operand already evaluated ahead of its node
          let body ← k ((dest, Sh.val) :: env)
          return .letE (.var i) body
        | none =>
          let n ← nodeAt c.t id
          if n.kind == "DeleteExpression" then
            -- `delete a?.b`: a nullish receiver ends the chain, and the deletion answers `true` (ECMA-262 13.5.1.2)
            match valueKids c.t id with
            | [x] =>
              match innermostQ c.t x with
              | some p => chainEff fuel c env n p (toVal (boolLit true) .bool) dest k
              | none => effExprPlain fuel c env id dest k
            | _ => effExprPlain fuel c env id dest k
          else
            match innermostQ c.t n with
            | some p => chainEff fuel c env n p undefV dest k
            | none => effExprPlain fuel c env id dest k
  termination_by structural fuel

/-- Evaluate the operand tested by an optional link. For a method call the
test uses GetValue, but the call must also retain the original base. -/
def chainOperand (fuel : Nat) (c : Ctx) (env : Env) (p r : NodeRec) (k : Env → TM Expr) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" p.id
  | fuel + 1 => do
    if p.kind == "CallExpression" && (calleeMember? c.t r).isSome then
      calleeRefEff fuel c env r k
    else effExpr fuel c env r.id (preSlot r.id) k
  termination_by structural fuel

/-- Evaluate a property Reference once. Its base and GetValue occupy separate
slots so that an argument can mutate the object without replacing the callee.
When parentheses end an inner optional chain, only that chain short-circuits.
Pass both components through its join to the enclosing call. -/
def calleeRefEff (fuel : Nat) (c : Ctx) (env : Env) (callee : NodeRec) (k : Env → TM Expr) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" callee.id
  | fuel + 1 => do
    let t := c.t
    let some (r, o, m) := calleeMember? t callee | refuse "js.refused.call-expression" callee.id
    let osym := preSlot o.id
    let fsym := preSlot callee.id
    if (lookupVar env fsym).isSome then k env
    else if c.pure then refuse "js.refused.callback-effect" callee.id
    else if let some p := innermostQ t r then
      let some base := (t.children p.id).head? | refuse "js.refused.optional-chain" p.id
      chainOperand fuel c env p base fun env1 => do
        let jsym := 1100000 + p.id
        let carried := (heapCarry c ++ carriedOf env1 (assignedIn t r.id)).eraseDups
        let (joinFn, j) ← mkJoin c env1 jsym carried [(osym, Sh.val), (fsym, Sh.val)] (fun _ envIn => k envIn)
        let envJ := (jsym, Sh.val) :: env1
        let test := libApp1 "js.lib.isNullish" (← slotE envJ (preSlot base.id) p.id)
        let short ← jumpTo envJ j [undefV, undefV] p.id
        let rest ← calleeRefEff fuel { c with t := t.hideQDot p.id } envJ callee fun envR => do
          jumpTo envR j [← slotE envR osym p.id, ← slotE envR fsym p.id] p.id
        return .letE joinFn (.ite test short rest)
    else if (hostish c env o || isHostNode c env r) && !(t.node? r.parent).any (protocolCall t) then
      -- Keep the Reference's receiver and value across the nullish test.
      -- The host read reuses the bound receiver. A getter can throw or
      -- change state, so it must not be repeated on the non-nullish arm.
      if r.kind != "PropertyAccessExpression" || (hostNsMember? c env r).isSome ||
          (promiseMethodName (t.nameOf m) && promiseTyped c o) then
        refuse "js.refused.host-optional-chain" callee.id
      else
        effExpr fuel c env o.id osym fun envO =>
          hostEffE fuel c envO r fsym k
    else
      -- Some derived array operations still return packed, fresh results.
      -- Materialize that result once, before reading the method. Already
      -- allocated arrays retain their identity across argument effects.
      let receiver (next : Env → TM Expr) : TM Expr :=
        effExpr fuel c env o.id osym fun envO => do
          if freshArrayCallF 16 t o.id then
            let raw := libApp2 "js.heap.promote" (← slotE envO osym r.id) (← heapVar envO)
            checkThenRes c envO raw r.id fun e => next ((osym, Sh.val) :: e.tail)
          else next envO
      receiver fun envO => do
        markHeap
        markThrows
        let read (envK : Env) (key : Expr) : TM Expr := do
          let lookup := if r.kind == "PropertyAccessExpression" && iterMethodNames.contains (t.nameOf m) && iterTyped t o then
              "js.heap.iteratorMethod"
            else if (t.node? r.parent).any (protocolCall t) &&
              (realmName? t o).isNone then "js.realm.getMethodValue" else "js.heap.getVH"
          let base ← slotE envK osym r.id
          let h ← heapVar envK
          let hint := match realmName? t o with
            | some "Math" => some (JsHeap.mathIndex, JsHeap.mathMethods)
            | some "Reflect" => some (JsHeap.reflectIndex, JsHeap.reflectMethodNames)
            | _ => none
          let raw := match hint with
            | some (expected, names) =>
              if r.kind == "PropertyAccessExpression" && lookup == "js.heap.getVH" then
                libAppN "js.realm.namespaceAt" [base, key, intLit expected, intLit (names.idxOf (t.nameOf m)), h]
              else libApp3 lookup base key h
            | none => libApp3 lookup base key h
          checkThenRes c envK raw r.id fun envF => do
            return .letE (.var 0) (← k ((fsym, Sh.val) :: envF))
        if r.kind == "ElementAccessExpression" then
          effExpr fuel c envO m.id (preSlot m.id) fun envK => do
            -- Evaluate the key expression first. GetValue checks the base
            -- before invoking an object key's string-hint coercion.
            let base ← slotE envK osym r.id
            let prop ← slotE envK (preSlot m.id) r.id
            let hv ← heapVar envK
            let err (what : String) := throwV (errV (strLitE (asciiUnits "TypeError"))
              (strLitE (asciiUnits ("Cannot read properties of " ++ what))))
            let generic := Expr.ite (libApp2 "js.heap.sameValue" undefV base)
              (err "undefined") (err "null")
            let problem := Expr.ite (libApp2 "js.realm.primitive" prop hv)
              (libApp2 "js.lib.checkNullish" base (libApp2 "js.heap.toKeyH" prop hv)) generic
            let test := Expr.ite (libApp1 "js.lib.isNullish" base) problem undefV
            checkThenRes c envK (libApp2 "js.heap.materializeError" test hv) r.id fun valid => do
              let key ← slotE valid (preSlot m.id) r.id
              checkThenRes c valid (libApp3 "js.realm.toPrimitive" key (boolLit true) (← heapVar valid)) m.id fun keyed => do
                read keyed (libApp2 "js.heap.toKeyH" (.var 0) (← heapVar keyed))
        else read envO (strLitE (asciiUnits (← keyOfName c m)))
  termination_by structural fuel

/-- An optional chain `r?.rest` in an effect position (ECMA-262 OptionalChain): `whole` is the expression
that holds the chain (the chain itself, or the `delete` of it). The receiver `r` of the innermost `?.` is evaluated once into
its slot; when it is nullish the whole expression is `short` (`undefined`, or `true` for `delete`), otherwise the
expression is translated again with that `?.` read as a plain access over the receiver already evaluated. The two ends
meet at a join that continues. A method call reuses both slots from `calleeRefEff`. -/
def chainEff (fuel : Nat) (c : Ctx) (env : Env) (whole p : NodeRec) (short : Expr) (dest : Nat) (k : Env → TM Expr) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let t := c.t
        let some r := (t.children p.id).head? | refuse "js.refused.optional-chain" p.id
        let c' := { c with t := t.hideQDot p.id }
        chainOperand fuel c env p r fun env1 => do
          let jsym := 1100000 + p.id
          let destI := 8500000 + p.id
          let carried := (heapCarry c ++ carriedOf env1 (assignedIn t whole.id)).eraseDups
          let (jfn, j) ← mkJoin c env1 jsym carried [(dest, Sh.val)] (fun _ envIn => k envIn)
          let envJ : Env := (jsym, Sh.val) :: env1
          let rv ← slotE envJ (preSlot r.id) p.id
          let test := libApp1 "js.lib.isNullish" rv
          let shortB ← jumpTo envJ j [short] p.id
          let restB ← effExpr fuel c' envJ whole.id destI fun envA => do
            let ae ← slotE envA destI p.id
            jumpTo envA j [ae] p.id
          return .letE jfn (.ite test shortB restB)
  termination_by structural fuel

def effExprPlain (fuel : Nat) (c : Ctx) (env : Env) (id : Nat) (dest : Nat) (k : Env → TM Expr) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let t := c.t
        let n ← nodeAt t id
        if let some (i, sh) := lookupVar env (preSlot id) then
          -- an operand already evaluated and bound at its slot
          let body ← k ((dest, Sh.val) :: env)
          return .letE (toVal (.var i) sh) body
        else if n.kind == "ThisKeyword" && (lookupVar env derivedCellSym).isSome && (lookupVar env thisSymV).isNone then
          let cell ← slotE env derivedCellSym id
          let v := libApp3 "js.heap.getV" cell (strLitE (asciiUnits "v")) (← heapVar env)
          let err := throwV (errV (strLitE (asciiUnits "ReferenceError")) (strLitE (asciiUnits
            "Must call super constructor in derived class before accessing 'this' or returning from derived constructor")))
          checkArithmetic c env (.ite (libApp2 "js.heap.sameValue" v undefV) err v) id fun envB =>
            k ((dest, Sh.val) :: envB.tail)
        else if c.heap && n.kind == "RegularExpressionLiteral" then
          let rx ← patternOf c n
          markHeap
          checkThenRes c env (allocateMatcher rx (← heapVar env)) id fun envB =>
            k ((dest, Sh.val) :: envB.tail)
        else if c.heap && (lookupVar env n.sym).isNone && (realmName? t n).isSome then
          let name := t.symName n.sym
          markThrows
          markHeap
          checkThenRes c env (libApp3 "js.realm.bindingAt" (strLitE (asciiUnits name))
            (intLit (JsHeap.realmNames.idxOf name)) (← heapVar env)) id fun envB =>
            k ((dest, Sh.val) :: envB.tail)
        else if c.heap && JsHost.globalObject t n && (hostGlobal? c env n).isNone then
          markHeap
          markThrows
          checkThenRes c env (libApp3 "js.realm.bindingAt" (strLitE (asciiUnits "globalThis"))
            (intLit (JsHeap.realmNames.idxOf "globalThis")) (← heapVar env)) id fun envB =>
            k ((dest, Sh.val) :: envB.tail)
        else if c.heap && protocolCall t n then callEff fuel c env n dest k
        else if c.heap && (allocNode t id).isSome then
          allocLit fuel c env id fun env1 refE => do
            let body ← k ((dest, Sh.val) :: env1)
            return .letE refE body
        else if isClosureT c.t n && !inlineCb c n then closureEff c env n dest k
        else if (funRefDecl c n).isSome && (n.kind != "Identifier" || (lookupVar env n.sym).isNone) then
          -- a function of the program as a value: a function object holding its declaration's node, no captured values
          if c.pure then refuse "js.refused.callback-effect" n.id
          else do
            let some d := funRefDecl c n | refuse "js.refused.function-value" n.id
            markHeap
            if (t.node? d.parent).any (·.kind == "SourceFile") then
              let some ix := c.cls.functionIndex? d.id | refuse "js.refused.function-value" n.id
              unless c.cls.reaches n.file d.file do refuse "js.refused.unresolved-import" n.id
              unless observesFunctionOnly t 64 n do
                unless (← calleeR c d.id).isSome do refuseFrom "js.refused.callee-refused" n.id d.id
              let body ← k ((dest, Sh.val) :: env)
              return .letE (refV (intLit ix)) body
            else
              -- Local declarations need the activation's own binding.
              refuse "js.refused.function-value" n.id
        else if let some cell := checkedCellRef? c env n then
          withCellRead c env cell fun env1 value => do
            let body ← k ((dest, Sh.val) :: env1)
            return .letE value body
        else if isHostNode c env n && !modelledStringCall c n then hostEffE fuel c env n dest k
        else if !needsEff c env id && n.kind == "CallExpression" then do
          -- a call whose completion is checked (it may throw) in a position its value is bound (WG-6643: the value of a
          -- host write, an argument of a request): checked here, then bound
          let rr ← exprTop fuel c env id
          withCallResult c env rr id fun envB value shape => do
            let body ← k ((dest, Sh.val) :: envB)
            return .letE (toVal value shape) body
        else if !needsEff c env id && n.kind != "AwaitExpression" then do
          let (e, sh) ← expr fuel c env id
          let body ← k ((dest, Sh.val) :: env)
          return .letE (toVal e sh) body
        else
          match n.kind with
          | "ParenthesizedExpression" | "AsExpression" | "NonNullExpression" | "SatisfiesExpression" | "TypeAssertionExpression" =>
            match operandKids t n with
            | e :: _ => effExpr fuel c env e.id dest k
            | [] => refuse "js.refused.empty-wrapper" id
          | "NewExpression" => newEff fuel c env n dest k
          | "TaggedTemplateExpression" =>
            match valueKids t id with
            | [tg, _] =>
              if isStringRawTag t env tg then do
                let (e, sh) ← expr fuel c env id
                let body ← k ((dest, Sh.val) :: env)
                return .letE (toVal e sh) body
              else do
                let r ← taggedTemplateHeap fuel c env n
                if r.heapRes then
                  -- the tag answers a `js.Res` on the heap: the completion is checked, then the value is the destination
                  checkThenRes c env r.e id fun envB => do
                    let body ← k ((dest, Sh.val) :: envB)
                    return .letE (.var 0) body
                else if r.needsCheck then
                  checkThen c env (toVal r.e r.sh) id fun envB => do
                    let body ← k ((dest, Sh.val) :: envB)
                    return .letE (.var 0) body
                else do
                  let body ← k ((dest, Sh.val) :: env)
                  return .letE (toVal r.e r.sh) body
            | _ => refuse "js.refused.tagged-template-shape" id
          | "TypeOfExpression" =>
            match valueKids t id with
            | [a] =>
              let s := 8300000 + a.id
              effExpr fuel c env a.id s fun env1 => do
                let v ← slotE env1 s id
                let body ← k ((dest, Sh.val) :: env1)
                if c.heap || c.readHeap then return .letE (strV (libApp2 "js.heap.typeOfH" v (← heapVar env1))) body
                else return .letE (strV (libApp1 "js.lib.typeOf" v)) body
            | _ => refuse "js.refused.type-of-expression" id
          | "PrefixUnaryExpression" =>
            match valueKids t id with
            | [a] =>
              let s := 8300000 + a.id
              let ch := unitAt t n 0
              if let some isInc := incKind t n then
                match a.kind with
                | "Identifier" => incEff c env id a isInc true dest k
                | "PropertyAccessExpression" | "ElementAccessExpression" =>
                  if c.heap && !c.pure then incProp fuel c env a isInc false dest k
                  else refuse "js.refused.increment" id
                | _ => refuse "js.refused.increment" id
              else
                effExpr fuel c env a.id s fun env1 => do
                  let v ← slotE env1 s id
                  if ch == some (UInt16.ofNat 43) then
                    markThrows
                    let err := throwV (errV (strLitE (asciiUnits "TypeError"))
                      (strLitE (asciiUnits "Cannot convert a BigInt value to a number")))
                    let res := Expr.ite (libApp1 "js.lib.isBig" v) err (numV (libApp1 "js.lib.toNumber" v))
                    checkThen c env1 res id fun _ => k ((dest, Sh.val) :: env1)
                  else
                    let res : Expr ←
                      if ch == some (UInt16.ofNat 45) then pure (unaryNumeric v true)
                      else if ch == some (UInt16.ofNat 33) then pure (boolV (boolNot (← truthy v .val)))
                      else if ch == some (UInt16.ofNat 126) then pure (unaryNumeric v false)
                      else refuse "js.refused.prefix-operator" id
                    return .letE res (← k ((dest, Sh.val) :: env1))
            | _ => refuse "js.refused.prefix-operator" id
          | "PostfixUnaryExpression" =>
            match valueKids t id, incKind t n with
            | [a], some isInc =>
              if a.kind == "Identifier" then incEff c env id a isInc false dest k
              else if (a.kind == "PropertyAccessExpression" || a.kind == "ElementAccessExpression") && c.heap && !c.pure then
                incProp fuel c env a isInc true dest k
              else refuse "js.refused.increment" id
            | _, _ => refuse "js.refused.increment" id
          | "AwaitExpression" =>
            if !c.isAsync then refuse "js.refused.await-outside-async" id
            else if c.pure then refuse "js.refused.callback-effect" id
            else
              match valueKids t id with
              | [a] =>
                let s := 8300000 + id
                effExpr fuel c env a.id s fun env1 => do
                  let v ← slotE env1 s id
                  markThrows
                  let resume (envB : Env) : TM Expr := do
                    let body ← k ((dest, Sh.val) :: envB)
                    return .letE (.var 0) body
                  if c.heap then suspendAwait c env1 v id resume
                  else checkThen c env1 (libApp1 "js.lib.awaitV" v) id resume
              | _ => refuse "js.refused.await-expression" id
          | "YieldExpression" => yieldEff fuel c env n dest k
          | "CallExpression" =>
            if protocolCall t n || (valueKids t n.id).head?.any (fun f => (realmCtor? c f).isSome) then
              callEff fuel c env n dest k
            else if modelledStringCall c n then genCall fuel c env n dest k
            else if builtinCallAny c.t n then builtinCallEff fuel c env n dest k
            else if arrayFromCall c.t n then arrayFromEff fuel c env n dest k
            else if jsonCallAny c n then jsonEff fuel c env n dest k
            else if objStaticAny c objEffNames n then objStaticEff fuel c env n dest k
            -- `findLast` of an array is a pure fold over its elements: it has no effect of its own, so it is read as a value
            else if conversionCall t env n || isArrayFindLast c n then genCall fuel c env n dest k
            -- `find` of an array with an inline predicate is the same pure fold (`js.lib.arrFind1`/`2`/`3`)
            else if isArrayFindPure c env n then genCall fuel c env n dest k
            -- `Promise.resolve`/`Promise.reject` answer a promise and the heap through `callExpr` (`methodCall`)
            else if isPromiseResolve c.t env n || isPromiseReject c.t env n then genCall fuel c env n dest k
            -- `Promise.all` and a promise reaction likewise: the receiver and handlers are sequenced
            -- (`genCall`), then the call is read through `callExpr` (`promiseMethod`)
            else if isPromiseAll c.t env n || promiseMethodCall c env n then genCall fuel c env n dest k
            -- a member of an ambient object (`Math.min` and the like) is carried by `methodCall`'s builtin models
            else if ambientObjCall c env n then genCall fuel c env n dest k
            -- a modelled call whose operands are sequenced for a thrown completion or a host access (a clock read
            -- among them, WG-6978) is read through `callExpr` (`genCall`): `callEff` carries heap method calls and
            -- refuses a modelled builtin method of a value receiver by name
            else if !(callEffRefuses c env n && (mayThrowNode c env n || (evalDescendants c.t n.id).any (fun d => mayThrowNode c env d || isHostNode c env d)))
            then callEff fuel c env n dest k
            else genCall fuel c env n dest k
          | "PropertyAccessExpression" => if c.heap then getEff fuel c env n dest k else getEffV fuel c env n dest k
          | "BinaryExpression" => binEff fuel c env n dest k
          | "DeleteExpression" => deleteEff fuel c env n dest k
          | "ConditionalExpression" => condEff fuel c env n dest k
          | "ElementAccessExpression" => elemEff fuel c env n dest k
          | _ => genEff fuel c env n dest k
  termination_by structural fuel

/-- A read of the host clock (WG-6978): the request `[clock]` (`js.host.clockV`/`clockH`), answered by a number of
milliseconds. For `new Date()` the answer goes through the modelled one-argument constructor (`js.date.fromValue`: a
number is `ToNumber` then TimeClip); for `Date.now()` it is clipped to a time value. The thrown completion of the
request is checked where the read is, before the conversion. -/
def clockEffE (_fuel : Nat) (c : Ctx) (env : Env) (n : NodeRec) (dest : Nat) (k : Env → TM Expr) : TM Expr :=
  match _fuel with
  | 0 => refuse "js.refused.depth" 0
  | _ + 1 => do
        if c.pure then refuse "js.refused.callback-effect" n.id
        else do
          markHost
          markThrows
          let sf := 9540000 + n.id
          let bindClock (kk : Env → TM Expr) : TM Expr := do
            if c.heap then
              let hv ← heapVar env
              checkThenRes c env (libAppN "js.host.clockH" [undefV, hv]) n.id fun envB => do
                let body ← kk ((sf, Sh.val) :: envB)
                return .letE (.var 0) body
            else
              checkThen c env (libAppN "js.host.clockV" [undefV]) n.id fun envB => do
                let body ← kk ((sf, Sh.val) :: envB)
                return .letE (.var 0) body
          bindClock fun envR => do
            let raw ← slotE envR sf n.id
            let conv : Expr := if clockNewNode c.t n then libApp1 "js.date.fromValue" raw
              else numV (libApp1 "js.date.clip" (libApp1 "js.lib.toNumber" raw))
            let body ← k ((dest, Sh.val) :: envR)
            return .letE conv body

/-- ArgumentListEvaluation consumes an iterator at the spread position.
Only the resulting shallow list is carried over later operands. An abrupt
GetIterator or IteratorStep prevents evaluation of all later operands. -/
def argumentItemsEff (fuel : Nat) (c : Ctx) (env : Env) (items : List (NodeRec × Bool))
    (k : Env → TM Expr) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 =>
    match items with
    | [] => k env
    | (a, spread) :: rest =>
      let slot := preSlot a.id
      effExpr fuel c env a.id slot fun envA => do
        if !spread then argumentItemsEff fuel c envA rest k
        else
          markHeap
          markThrows
          let value ← slotE envA slot a.id
          checkThenRes c envA (libApp2 "js.heap.itOpen" value (← heapVar envA)) a.id fun opened => do
            checkThenRes c opened (libApp2 "js.heap.itCollect" (.var 0) (← heapVar opened)) a.id fun done =>
              argumentItemsEff fuel c ((slot, Sh.val) :: done.tail) rest k
  termination_by structural fuel

/-- Concatenation below only reads slots. No user-visible computation
is embedded in the argument pack, including for host requests. -/
def argumentsEff (fuel : Nat) (c : Ctx) (env : Env) (args : List NodeRec)
    (k : Env → Expr → TM Expr) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
    let items ← args.mapM fun a => do
      if a.kind == "SpreadElement" then
        match valueKids c.t a.id with
        | [x] => pure (x, true)
        | _ => refuse "js.refused.spread-element" a.id
      else pure (a, false)
    argumentItemsEff fuel c env items fun envA => do
      let mut acc : Expr := emptyArr
      for (a, sp) in items do
        let e ← slotE envA (preSlot a.id) a.id
        acc := libApp2 (if sp then "js.lib.arrSpread" else "js.lib.push") acc e
      k envA acc
  termination_by structural fuel

/-- An access across the host boundary (WG-6643, `TypeScriptPlugin.JsHost`): the read of a host global variable, a member
read, a call or a construction on a hostish operand. The operands are evaluated in order and bound, then the request is
made through the dispatching library definition (`js.host.<op>V`, or `<op>H` with the heap), and its thrown completion is
checked where the access is. -/
def hostEffE (fuel : Nat) (c : Ctx) (env : Env) (n : NodeRec) (dest : Nat) (k : Env → TM Expr) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let t := c.t
        if c.pure then refuse "js.refused.callback-effect" n.id
        else if (t.children n.id).any (·.kind == "QuestionDotToken") then refuse "js.refused.host-optional-chain" n.id
        else if clockNewNode t n || clockNowNode t n then clockEffE fuel c env n dest k
        else
        markHost
        markThrows
        let lib (nm : String) (args : List Expr) (hv : Option Expr) : Expr :=
          match hv with
          | some h => libAppN ("js.host." ++ nm ++ "H") (args ++ [h])
          | none => libAppN ("js.host." ++ nm ++ "V") args
        -- the request over the environment `envA`, then its thrown completion checked; its value is bound at `slot`
        let bindReq (envA : Env) (mk : Option Expr → Expr) (slot : Nat) (kk : Env → TM Expr) : TM Expr := do
          if c.heap then
            let hv ← heapVar envA
            checkThenRes c envA (mk (some hv)) n.id fun envB => do
              let body ← kk ((slot, Sh.val) :: envB)
              return .letE (.var 0) body
          else
            checkThen c envA (mk none) n.id fun envB => do
              let body ← kk ((slot, Sh.val) :: envB)
              return .letE (.var 0) body
        let finishE (envA : Env) (mk : Option Expr → Expr) : TM Expr := bindReq envA mk dest k
        -- the arguments of a call or a construction, evaluated in order after `env0`, as one array value
        let argsArr (env0 : Env) (args : List NodeRec) (kk : Env → Expr → TM Expr) : TM Expr := do
          argumentsEff fuel c env0 args kk
        if moduleUrlRead t n then
          let file := t.fileName n.file
          let rel := if file.startsWith "src/" then (file.drop 4).toString else file
          let path := if rel.endsWith ".ts" then (rel.dropEnd 3).toString ++ ".js" else rel
          let req := ["moduleURL", path].foldl (fun acc a =>
            libApp2 "js.lib.push" acc (strV (strLitE (utf16Units a)))) emptyArr
          checkThen c env (libApp1 "js.host.reqV" req) n.id fun envB => do
            let body ← k ((dest, Sh.val) :: envB)
            return .letE (.var 0) body
        else
        match n.kind with
        | "Identifier" =>
          finishE env fun hv => lib "global" [strLitE (utf16Units (t.symName n.sym))] hv
        | "PropertyAccessExpression" | "ElementAccessExpression" =>
          match t.children n.id with
          | [o, m] => do
            let key ← hostKey c n m
            effExpr fuel c env o.id (preSlot o.id) fun envO => do
              let ov ← slotE envO (preSlot o.id) n.id
              finishE envO fun hv => lib "get" [ov, key] hv
          | _ => refuse "js.refused.property-access-expression" n.id
        | "CallExpression" =>
          match valueKids t n.id with
          | callee :: args =>
            if (lookupVar env (preSlot callee.id)).isSome then
              -- The optional link has already read the callee. Evaluate
              -- arguments only on its non-nullish arm, then apply that
              -- exact value with the saved receiver and the latest heap.
              argsArr env args fun envA arr => do
                let f ← slotE envA (preSlot callee.id) n.id
                let base ← match calleeMember? t callee with
                  | some (_, o, _) => slotE envA (preSlot o.id) n.id
                  | none => pure undefV
                let tag := libApp1 "js.lib.tag" f
                -- Primitives and by-value data cannot be callable. Opaque
                -- handles and heap references still require live dispatch.
                -- Preserve a refusal if the observable diagnostic is unknown.
                let data : Expr := ([11, 12, 14, 19] : List Int).foldl (fun acc tagId =>
                  boolOr acc (.prim .intEq [tag, intLit tagId])) (.prim .intLt [tag, intLit 9])
                finishE envA fun hv =>
                  let apply := lib "apply" [f, base, arr] hv
                  match callPath? t.nodes.size t callee with
                  | none => apply
                  | some path =>
                    let message := strLitE (utf16Units (path ++ " is not a function"))
                    let err := throwV (errV (strLitE (asciiUnits "TypeError")) message)
                    let abrupt := match hv with
                      | some h => Expr.con JsHeap.resId [] 0 [err, h]
                      | none => err
                    .ite data abrupt apply
            else
            let member := castFreeF t.nodes.size t callee
            match member.kind, t.children member.id with
            | "PropertyAccessExpression", [o, m] | "ElementAccessExpression", [o, m] =>
              let callee := member
              if c.heap && promiseMethodName (t.nameOf m) && promiseTyped c o then
                -- a reaction on a host promise (WG-6976): the receiver's request is the host effect, the
                -- reaction is ECMAScript (`js.heap.promiseThen`/`promiseFinally`), not a `get`/`apply` request
                if args.length > (if t.nameOf m == "then" then 2 else 1) then refuse "js.refused.call-arity" n.id
                else
                effExpr fuel c env o.id (preSlot o.id) fun envO =>
                  effList fuel c envO (args.map fun a => (a, preSlot a.id)) fun envA => do
                    let rv ← slotE envA (preSlot o.id) n.id
                    let h1 ← match args.head? with
                      | none => pure undefV
                      | some a => slotE envA (preSlot a.id) n.id
                    let h2 ← match args[1]? with
                      | none => pure undefV
                      | some a => slotE envA (preSlot a.id) n.id
                    let nm ← hofName c args (if t.nameOf m == "finally" then "js.heap.promiseFinally" else "js.heap.promiseThen")
                    let hv ← heapVar envA
                    let raw := if t.nameOf m == "finally" then libAppN nm [rv, h1, hv]
                      else if t.nameOf m == "catch" then libAppN nm [rv, undefV, h1, hv]
                      else libAppN nm [rv, h1, h2, hv]
                    checkThenRes c envA raw n.id fun envB => do
                      let body ← k ((dest, Sh.val) :: envB)
                      return .letE (.var 0) body
              else if (hostNsMember? c env callee).isSome then
                effExpr fuel c env callee.id (preSlot callee.id) fun envC =>
                  argsArr envC args fun envA arr => do
                    let fv ← slotE envA (preSlot callee.id) n.id
                    finishE envA fun hv => lib "apply" [fv, undefV, arr] hv
              else if (t.children callee.id).any (·.kind == "QuestionDotToken") then refuse "js.refused.host-optional-chain" n.id
              else do
                let key ← hostKey c callee m
                -- the method is read before the arguments are evaluated (ECMA-262 13.3.6.1), then called with the
                -- receiver as `this`
                let sf := 9530000 + n.id
                effExpr fuel c env o.id (preSlot o.id) fun envO => do
                  let ov ← slotE envO (preSlot o.id) n.id
                  bindReq envO (fun hv => lib "get" [ov, key] hv) sf fun envF =>
                    argsArr envF args fun envA arr => do
                      let ov ← slotE envA (preSlot o.id) n.id
                      let fv ← slotE envA sf n.id
                      finishE envA fun hv => lib "apply" [fv, ov, arr] hv
            | "ImportKeyword", _ =>
              -- a dynamic import (ECMA-262 16.2.1.5.2): the one specifier argument is evaluated in order, then the
              -- host module-load request (`js.host.loadModuleV/H`) carries it; the host loads the recorded source
              -- for the specifier and answers its namespace promise
              match args with
              | [a] =>
                effExpr fuel c env a.id (preSlot a.id) fun envA => do
                  let sv ← slotE envA (preSlot a.id) n.id
                  finishE envA fun hv => lib "loadModule" [sv] hv
              | _ => refuse "js.refused.call-arity" n.id
            | _, _ =>
              -- the callee as a value (a constant handle, a host variable, a hostish expression), called with `this` undefined
              effExpr fuel c env callee.id (preSlot callee.id) fun envC =>
                argsArr envC args fun envA arr => do
                  let fv ← slotE envA (preSlot callee.id) n.id
                  finishE envA fun hv => lib "apply" [fv, undefV, arr] hv
          | [] => refuse "js.refused.call-expression" n.id
        | "NewExpression" =>
          match valueKids t n.id with
          | callee :: args =>
            effExpr fuel c env callee.id (preSlot callee.id) fun envC =>
              argsArr envC args fun envA arr => do
                let fv ← slotE envA (preSlot callee.id) n.id
                finishE envA fun hv => lib "new" [fv, arr] hv
          | [] => refuse "js.refused.new-expression" n.id
        | _ => refuse "js.refused.host-access-position" n.id
  termination_by structural fuel

/-- `o.k = r` and `o.k op= r` where `o.k` is hostish (WG-6643): the receiver, then (for a compound assignment) the read of
`o.k`, then `r`, then the write through `js.host.setV` (`setH`): a request on a handle, the ordinary write on an object of
the program. -/
def hostSetStmt (fuel : Nat) (c : Ctx) (env : Env) (e l r : NodeRec) (opKind : String) (k : Cont) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let t := c.t
        if c.pure then refuse "js.refused.callback-effect" e.id
        else
        match t.children l.id with
        | [o, m] => do
          let keyE ← hostKey c l m
          markHost
          markThrows
          let so := preSlot o.id
          let sv := 9500000 + e.id
          let write (envV : Env) : TM Expr := do
            let ov ← slotE envV so e.id
            let vv ← slotE envV sv e.id
            if c.heap then
              checkThenRes c envV (libAppN "js.host.setH" [ov, keyE, vv, ← heapVar envV]) e.id fun envB => k envB
            else checkThen c envV (libAppN "js.host.setV" [ov, keyE, vv]) e.id fun envB => k envB
          effExpr fuel c env o.id so fun envO => do
            if opKind == "EqualsToken" then
              effExpr fuel c envO r.id sv write
            else
              let bop ← match opKind with
                | "PlusEqualsToken" => pure "PlusToken" | "MinusEqualsToken" => pure "MinusToken"
                | "AsteriskEqualsToken" => pure "AsteriskToken" | "SlashEqualsToken" => pure "SlashToken"
                | "PercentEqualsToken" => pure "PercentToken"
                | _ => refuse "js.refused.host-compound-assignment" e.id
              let sg := 9510000 + e.id
              let ov ← slotE envO so e.id
              let getE ← if c.heap then do pure (libAppN "js.host.getH" [ov, keyE, ← heapVar envO])
                else pure (libAppN "js.host.getV" [ov, keyE])
              let afterGet (envG : Env) : TM Expr :=
                effExpr fuel c envG r.id (9520000 + e.id) fun envR => do
                  let gv ← slotE envR sg e.id
                  let rv ← slotE envR (9520000 + e.id) e.id
                  let (ne, nsh) ← binary bop gv .val rv .val e.id
                  if divisionOp bop then
                    return ← checkArithmetic c envR (toVal ne nsh) e.id fun envA =>
                      write ((sv, Sh.val) :: envA.tail)
                  return .letE (toVal ne nsh) (← write ((sv, Sh.val) :: envR))
              if c.heap then
                checkThenRes c envO getE e.id fun envB => do return .letE (.var 0) (← afterGet ((sg, Sh.val) :: envB))
              else checkThen c envO getE e.id fun envB => do return .letE (.var 0) (← afterGet ((sg, Sh.val) :: envB))
        | _ => refuse "js.refused.property-write" e.id
  termination_by structural fuel

/-- The receiver `ov` of a method `key` that may be nullish: reading the method on `undefined` or `null` is a TypeError, a
thrown completion (D9), checked here before the arguments are evaluated. The receiver is not changed by the check. -/
def checkedRead (c : Ctx) (env : Env) (ov : Expr) (key : String) (node : Nat) (cont : Env → TM Expr) : TM Expr := do
  markThrows
  checkThen c env (libApp2 "js.lib.checkNullish" ov (strLitE (asciiUnits key))) node cont

/-- `yield e` and `yield* e` of a generator (ECMA-262 15.5.5, 15.5.6): the rest of the body (`k`) becomes the *continuation*, a
kernel function of the heap, the sent value and the resumption mode, closed over the variables in scope; the generator
suspends by answering `genYield value continuation`. The continuation delivers a `next(v)` (mode 0) as the value of the
expression `dest`, a `throw(e)` (mode 1) as a throw at the `yield`, and a `return(v)` (mode 2) as the marker thrown value
`genRetMark v`, which runs the `finally` blocks around the `yield`. `yield*` is a loop of the same kind: each step resumes the
inner iterator with the mode and the value it was resumed with, and suspends again until it is done. -/
def yieldEff (fuel : Nat) (c : Ctx) (env : Env) (n : NodeRec) (dest : Nat) (k : Env → TM Expr) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let t := c.t
        if !c.gen || c.pure then refuse "js.refused.yield-outside-generator" n.id
        else
          let isDeleg := (t.children n.id).any (·.kind == "AsteriskToken")
          let operand := (valueKids t n.id).filter fun x => x.kind != "AsteriskToken"
          let evalOperand (kk : Env → Expr → TM Expr) : TM Expr :=
            match operand with
            | [] => kk env undefV
            | [a] => effVal fuel c env a.id kk
            | _ => refuse "js.refused.yield-expression" n.id
          evalOperand fun env1 v => do
            markHeap
            markThrows
            let hv1 ← heapVar env1
            let sentS := 9410000 + n.id
            let modeS := 9420000 + n.id
            let kont (kfn : Expr) : Expr := .con valueId [] 15 [kfn]
            let yielded (val kfn : Expr) (hv : Expr) : Expr :=
              .con JsHeap.resId [] 0 [libApp2 "js.heap.genYield" val (kont kfn), hv]
            if !isDeleg then do
              let (kfn, _) ← mkJoin c env1 (9400000 + n.id) [heapSym] [(sentS, Sh.val), (modeS, Sh.val)] (fun _ envIn => do
                let some (si, _) := lookupVar envIn sentS | refuse "js.refused.internal-carried" n.id
                let some (mi, _) := lookupVar envIn modeS | refuse "js.refused.internal-carried" n.id
                let okE := Expr.letE (.var si) (← k ((dest, Sh.val) :: envIn))
                let thr ← throwPath c envIn (throwV (.var si)) n.id
                let ret ← throwPath c envIn (throwV (libApp1 "js.heap.genRetMark" (.var si))) n.id
                return .ite (libApp2 "js.heap.modeIs" (.var mi) (intLit 0)) okE
                  (.ite (libApp2 "js.heap.modeIs" (.var mi) (intLit 1)) thr ret))
              return yielded v kfn hv1
            else
              let itSym := 9430000 + n.id
              let packSym := 9450000 + n.id
              checkThenRes c env1 (libApp2 "js.heap.itOpen" v hv1) n.id fun envA => do
                let envI : Env := (itSym, Sh.val) :: envA
                let lsym := 9440000 + n.id
                let (lfn, lj) ← mkJoin c envI lsym [heapSym] [(sentS, Sh.val), (modeS, Sh.val)] (fun lj envL => do
                  let some (ii, _) := lookupVar envL itSym | refuse "js.refused.internal-carried" n.id
                  let some (si, _) := lookupVar envL sentS | refuse "js.refused.internal-carried" n.id
                  let some (mi, _) := lookupVar envL modeS | refuse "js.refused.internal-carried" n.id
                  let hvL ← heapVar envL
                  checkThenRes c envL (libApp4 "js.heap.itStepV" (.var ii) (.var mi) (.var si) hvL) n.id fun envB => do
                    let envP : Env := (packSym, Sh.val) :: envB
                    let some (pi, _) := lookupVar envP packSym | refuse "js.refused.internal-carried" n.id
                    let some (mi2, _) := lookupVar envP modeS | refuse "js.refused.internal-carried" n.id
                    let hvP ← heapVar envP
                    let doneE ← do
                      let retE ← throwPath c envP (throwV (libApp1 "js.heap.genRetMark" (libApp1 "js.heap.packVal" (.var pi)))) n.id
                      let nextE := Expr.letE (libApp1 "js.heap.packVal" (.var pi)) (← k ((dest, Sh.val) :: envP))
                      pure (Expr.ite (libApp2 "js.heap.modeIs" (.var mi2) (intLit 2)) retE nextE)
                    let (kfn2, _) ← mkJoin c envP (9460000 + n.id) [heapSym] [(9470000 + n.id, Sh.val), (9480000 + n.id, Sh.val)] (fun _ envK => do
                      let some (s2, _) := lookupVar envK (9470000 + n.id) | refuse "js.refused.internal-carried" n.id
                      let some (m2, _) := lookupVar envK (9480000 + n.id) | refuse "js.refused.internal-carried" n.id
                      jumpTo envK lj [.var s2, .var m2] n.id)
                    let yE := yielded (libApp1 "js.heap.packVal" (.var pi)) kfn2 hvP
                    return .letE (.var 0) (.ite (libApp1 "js.heap.packDone" (.var pi)) doneE yE)
                  )
                let envJ : Env := (lsym, Sh.val) :: envI
                let entry ← jumpTo envJ lj [undefV, numV fZero] n.id
                return .letE (.var 0) (.letE lfn entry)
  termination_by structural fuel

/-- A call that a plain expression cannot hold: its callee may throw, or an operand has an effect or a thrown completion.
The receiver of a method is evaluated and read first (a nullish receiver throws there), then the operands in order, then
`callExpr` translates the call over the operands already bound, and the call's thrown completion is checked. -/
def genCall (fuel : Nat) (c : Ctx) (env : Env) (n : NodeRec) (dest : Nat) (k : Env → TM Expr) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let t := c.t
        match valueKids t n.id with
        | [] => refuse "js.refused.call-expression" n.id
        | callee :: args =>
          requireBinding c env callee
          let operands := seqPrefix c env (args.flatMap fun a => if a.kind == "SpreadElement" then valueKids t a.id else [a])
          let finish (envA : Env) : TM Expr := do
            let r ← callExpr fuel c envA n
            withCallResult c envA r n.id fun envB value shape => do
              let body ← k ((dest, Sh.val) :: envB)
              return .letE (toVal value shape) body
          let afterRecv (envR : Env) : TM Expr :=
            if args.any (·.kind == "SpreadElement") then
              argumentsEff fuel c envR args fun envA _ => finish envA
            else effList fuel c envR (operands.map fun a => (a, preSlot a.id)) finish
          if callee.kind == "PropertyAccessExpression" then
            match t.children callee.id with
            | [o, m] => do
              let key ← keyOfName c m
              let withO (envO : Env) : TM Expr :=
                if mayThrowRead c env callee then do
                  let (oe, osh) ← expr fuel c envO o.id
                  checkedRead c envO (toVal oe osh) key n.id afterRecv
                else afterRecv envO
              -- the receiver is evaluated before the arguments: bound ahead of them when any argument is sequenced
              -- (a name that is not a local, such as `Math` or a class, denotes no value that an effect could change)
              -- A fresh literal has no observable state before its use.
              -- Sequence even a throwing argument without materializing
              -- the ephemeral matcher as a first-class runtime value.
              if o.kind == "RegularExpressionLiteral" && t.nameOf m == "exec" then afterRecv env
              else if needsEff c env o.id || isHostNode c env o || (!operands.isEmpty && !(o.kind == "Identifier" && (lookupVar env o.sym).isNone))
              then effExpr fuel c env o.id (preSlot o.id) withO
              else withO env
            | _ => refuse "js.refused.call-expression" n.id
          else if needsEff c env callee.id then refuse "js.refused.call-expression" n.id
          else afterRecv env
  termination_by structural fuel

/-- A node with operands that are sequenced (an effect or a thrown completion in one of them): each operand is bound in
order, then the node is translated over them (`expr` reads the bound operands). -/
def genEff (fuel : Nat) (c : Ctx) (env : Env) (n : NodeRec) (dest : Nat) (k : Env → TM Expr) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let ops := seqPrefix c env (operandNodes c.t n)
        effList fuel c env (ops.map fun a => (a, preSlot a.id)) fun envA => do
          let (e, sh) ← expr fuel c envA n.id
          let body ← k ((dest, Sh.val) :: envA)
          return .letE (toVal e sh) body
  termination_by structural fuel

/-- `o.p` for a receiver that may be nullish, on a function that does not thread the heap. -/
def getEffV (fuel : Nat) (c : Ctx) (env : Env) (n : NodeRec) (dest : Nat) (k : Env → TM Expr) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        match c.t.children n.id with
        | [o, m] =>
          let key ← keyOfName c m
          effExpr fuel c env o.id (preSlot o.id) fun envO => do
            let oE ← slotE envO (preSlot o.id) n.id
            markThrows
            -- the read itself: a receiver that is `undefined` or `null` answers the TypeError (`js.lib.getProp`)
            checkThen c envO (libApp2 "js.lib.getProp" oE (strLitE (asciiUnits key))) n.id fun envB => do
              let body ← k ((dest, Sh.val) :: envB)
              return .letE (.var 0) body
        | _ => refuse "js.refused.property-access-expression" n.id
  termination_by structural fuel

/-- `o[k]` with an operand that has an effect or a thrown completion, or a receiver that may be nullish: the operands are
evaluated in order; a nullish receiver is then a TypeError (its key is the property name, as V8 writes it); the element
is read as `expr` reads it over the operands already bound. -/
def elemEff (fuel : Nat) (c : Ctx) (env : Env) (n : NodeRec) (dest : Nat) (k : Env → TM Expr) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        match valueKids c.t n.id with
        | [o, key] =>
          if c.heap && isProxyElemRead c n then
            let so := 9300000 + n.id
            let sk := 9400000 + n.id
            effExpr fuel c env o.id so fun env1 => effExpr fuel c env1 key.id sk fun env2 => do
              let oE ← slotE env2 so n.id
              let kE ← slotE env2 sk n.id
              let hv ← heapVar env2
              markHeap
              markThrows
              checkThenRes c env2 (libApp3 "js.exotic.getElemH" oE kE hv) n.id fun envB => do
                let body ← k ((dest, Sh.val) :: envB)
                return .letE (.var 0) body
          else
          let ops := seqPrefix c env [o, key]
          effList fuel c env (ops.map fun a => (a, preSlot a.id)) fun envA => do
            let rest (envB : Env) : TM Expr := do
              -- the element of a nullish-checked receiver is read directly (the guard of `elemExpr` is past)
              let (e, sh) ←
                if mayThrowElem c env n then do
                  let (oe, osh) ← expr fuel c envB o.id
                  let (ke, ksh) ← expr fuel c envB key.id
                  if c.heap then pure (libApp3 "js.heap.getElem" (toVal oe osh) (toVal ke ksh) (← heapVar envB), Sh.val)
                  else pure (libApp2 "js.lib.idxGet" (toVal oe osh) (toVal ke ksh), Sh.val)
                else expr fuel c envB n.id
              let body ← k ((dest, Sh.val) :: envB)
              return .letE (toVal e sh) body
            if mayThrowElem c env n then do
              markThrows
              let (oe, osh) ← expr fuel c envA o.id
              let (ke, ksh) ← expr fuel c envA key.id
              checkThen c envA (libApp2 "js.lib.checkNullish" (toVal oe osh) (libApp1 "js.lib.propKey" (toVal ke ksh))) n.id rest
            else rest envA
        | _ => refuse "js.refused.element-access-expression" n.id
  termination_by structural fuel

/-- The expressions in order, each bound at its slot. -/
def effList (fuel : Nat) (c : Ctx) (env : Env) (items : List (NodeRec × Nat)) (k : Env → TM Expr) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 =>
        match items with
        | [] => k env
        | (a, s) :: rest => effExpr fuel c env a.id s (fun env1 => effList fuel c env1 rest k)
  termination_by structural fuel

/-- An expression's value as an expression of the environment after it. -/
def effVal (fuel : Nat) (c : Ctx) (env : Env) (id : Nat) (k : Env → Expr → TM Expr) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 =>
        let s := 8400000 + id
        effExpr fuel c env id s fun env1 => do
          let e ← slotE env1 s id
          k env1 e
  termination_by structural fuel

/-- A condition: its truth as an expression of the environment after it. -/
def condVal (fuel : Nat) (c : Ctx) (env : Env) (id : Nat) (k : Env → Expr → TM Expr) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 =>
        if needsEff c env id then
          effVal fuel c env id fun env1 ve => do
            let cond ← truthy ve .val
            k env1 cond
        else do
          let (ce, csh) ← expr fuel c env id
          let cond ← truthy ce csh
          k env cond
  termination_by structural fuel

/-- `new C(args)`: allocate through the class's constructor definition. -/
def newEff (fuel : Nat) (c : Ctx) (env : Env) (n : NodeRec) (dest : Nat) (k : Env → TM Expr) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let t := c.t
        match valueKids t n.id with
        | callee :: args =>
          if (realmCtor? c callee).isSome || (callee.kind == "Identifier" && (lookupVar env callee.sym).isSome &&
              (classOfIdent c env callee).isNone) || (calleeMember? t callee).isSome && !builtinNewAny t n then
            if c.pure then refuse "js.refused.callback-effect" n.id
            let fsym := 8300000 + callee.id
            effExpr fuel c env callee.id fsym fun envF =>
              argumentsEff fuel c envF args fun envA pack => do
                let fn ← slotE envA fsym n.id
                let hv ← heapVar envA
                let prepared : PreparedInvocation := ⟨fn, .construct fn (callPath? t.nodes.size t callee) true, pack, hv⟩
                markHeap
                markThrows
                markHost
                checkThenRes c envA (prepared.dispatch t args) n.id fun envB =>
                  k ((dest, Sh.val) :: envB.tail)
          else if builtinNewAny t n then builtinNewEff fuel c env n dest k
          else if isPromiseNew t env n then
            let [executor] := args | refuse "js.refused.promise-executor" n.id
            if c.pure then refuse "js.refused.callback-effect" n.id
            markHeap
            markThrows
            effVal fuel c env executor.id fun envA fn => do
              let ctor ← hofName c args "js.heap.promiseNew"
              checkThenRes c envA (libApp2 ctor fn (← heapVar envA)) n.id fun envB => do
                let body ← k ((dest, Sh.val) :: envB)
                return .letE (.var 0) body
          else if ambientNamed t callee ["WeakMap", "WeakSet"] && (lookupVar env callee.sym).isNone then
            let name := t.symName callee.sym
            if !JsHost.stableIntrinsic c.hostB t callee name then refuse "js.refused.weak-collection-intrinsic" n.id
            if c.pure then refuse "js.refused.callback-effect" n.id
            -- A non-empty iterable can have arbitrary acquisition, close and
            -- insertion effects. Do not reuse the eager strong-collection fill.
            if !(args.isEmpty || (args.length == 1 && args.all (·.kind == "NullKeyword"))) then
              refuse "js.refused.weak-collection-source" n.id
            let cls := if name == "WeakMap" then JsHeap.weakMapClass else JsHeap.weakSetClass
            markHeap
            checkThenRes c env (libApp2 "js.heap.collNew" (intLit cls) (← heapVar env)) n.id fun envB => do
              let body ← k ((dest, Sh.val) :: envB)
              return .letE (.var 0) body
          else if callee.kind == "Identifier" && (lookupVar env callee.sym).isNone && isAmbient t callee &&
              ["Set", "Map"].contains (t.symName callee.sym) then
            let cls : Int := if t.symName callee.sym == "Map" then 4 else 3
            if args.length > 1 then refuse "js.refused.new-expression" n.id
            else
              let syms := args.map fun a => 8200000 + a.id
              effList fuel c env (args.zip syms) fun envA => do
                let es ← syms.mapM fun s => slotE envA s n.id
                let hv ← heapVar envA
                markHeap
                markThrows
                let raw := libApp3 "js.heap.collNewFromF" (intLit cls) (es.headD undefV) hv
                checkThenRes c envA raw n.id fun envB => do
                  let body ← k ((dest, Sh.val) :: envB)
                  return .letE (.var 0) body
          else
          match classOfIdent c env callee with
          | none =>
            if callee.kind == "Identifier" && (lookupVar env callee.sym).isNone && isAmbient t callee &&
                !args.any (·.kind == "SpreadElement") then
              -- a built-in constructor whose arguments have effects (a host read in an error message, WG-6643): the
              -- arguments evaluated in order and bound, then the construction of the value model
              effList fuel c env (args.map fun a => (a, preSlot a.id)) fun envA => do
                let (e, sh) ← newExpr fuel c envA n
                let body ← k ((dest, Sh.val) :: envA)
                return .letE (toVal e sh) body
            else if fromOtherProgram c callee then refuse "js.refused.class-in-other-program" n.id
            else refuse "js.refused.new-expression" n.id
          | some cls =>
            let some ce := ← calleeR c cls.node.id | refuseFrom "js.refused.callee-refused" n.id cls.node.id
            if ce.host then
              if c.pure then refuse "js.refused.callback-effect" n.id
              markHost
            markHeap
            markThrows
            -- Preserve the selected class before argument side effects.
            -- The declaration supplies a dependency and the effect bound.
            let fsym := 8300000 + callee.id
            let captured ← classValue c env cls
            let body ← argumentsEff fuel c ((fsym, Sh.val) :: env) args fun envA pack => do
              let fn ← slotE envA fsym n.id
              let prepared : PreparedInvocation :=
                ⟨fn, .construct fn (callPath? t.nodes.size t callee) ce.host, pack, ← heapVar envA⟩
              checkThenRes c envA prepared.general n.id fun envB =>
                k ((dest, Sh.val) :: envB.tail)
            return PreparedInvocation.capture captured body
        | [] => refuse "js.refused.new-expression" n.id
  termination_by structural fuel

/-- A call that threads the heap: a method (through the function value of the property, `js.heap.invoke`), `super.m(...)`,
a static member, or a function of the program that threads the heap. -/
def callEff (fuel : Nat) (c : Ctx) (env : Env) (n : NodeRec) (dest : Nat) (k : Env → TM Expr) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let t := c.t
        match valueKids t n.id with
        | callee :: args =>
          requireBinding c env callee
          let syms := args.map fun a => 8200000 + a.id
          let pairs := args.zip syms
          let finishCall (envA : Env) (raw : Expr) : TM Expr := do
            markHeap
            markThrows
            checkThenRes c envA raw n.id fun envB => do
              let body ← k ((dest, Sh.val) :: envB)
              return .letE (.var 0) body
          -- IsCallable is tested after the argument list has run. A
          -- primitive callee is a catchable TypeError. The diagnostics of
          -- complex, unnamed call sites still belong to the invoker.
          let checkCall (fn hv application : Expr) : Expr :=
            match callPath? t.nodes.size t callee with
            | none => application
            | some path =>
              let message := strLitE (utf16Units (path ++ " is not a function"))
              let err := throwV (errV (strLitE (asciiUnits "TypeError")) message)
              .ite (libApp2 "js.realm.primitive" fn hv) (libApp2 "js.heap.materializeError" err hv) application
          -- A lexical, imported or returned function is read once before
          -- argument effects. The heap invoker checks actual callability and
          -- runs the captured environment, never the declaration initializer.
          let invokeValue (target : NodeRec) (mayHost : Bool) : TM Expr := do
            if c.pure then refuse "js.refused.callback-effect" n.id
            let fsym := 8300000 + callee.id
            effExpr fuel c env target.id fsym fun envF =>
              argumentsEff fuel c envF args fun envA pack => do
                let fn ← slotE envA fsym n.id
                let hv ← heapVar envA
                let prepared : PreparedInvocation := ⟨fn, .call undefV (← invokerFor c mayHost), pack, hv⟩
                let general := checkCall fn hv (prepared.dispatch t args)
                -- A direct String call with a captured intrinsic can
                -- enter precisely the same definition as invokeWith.
                let raw := if realmName? t target == some "String" then
                    Expr.ite (prepared.selected JsHeap.stringCtorIndex) (libApp2 "js.realm.stringCall" pack hv) general
                  else general
                finishCall envA raw
          -- Read a method before evaluating arguments, including inherited
          -- members and shadows installed on a derived object.
          let dynamicMethod (start : JsClasses.ClassInfo) (key : String) (onClass viaSuper : Bool)
              (installed : Option (JsClasses.ClassInfo × JsClasses.Member)) : TM Expr := do
            let receiver (e : Env) := if viaSuper then slotE e thisSymV n.id else classValue c e start
            -- Super references start at the live prototype of the home
            -- object. The class table only identifies that home object.
            let lookup := libAppN (if viaSuper then "js.classes.superGet" else "js.heap.get")
              [← classTarget c env start onClass, (JsClasses.strKey key).run,
               ← receiver env, .ref "js.heap.invoke" [], ← heapVar env]
            checkThenRes c env lookup n.id fun got =>
              argumentsEff fuel c ((preSlot callee.id, Sh.val) :: got.tail) args fun envA pack => do
                let fn ← slotE envA (preSlot callee.id) n.id
                match installed with
                | some (owner, mem) =>
                  finishCall envA (← callInstalled c envA owner mem (← receiver envA) pack fn args)
                | none =>
                  modifyThe Reads fun rs => (rs.push .escapes).push (.property key)
                  let p : PreparedInvocation :=
                    ⟨fn, .call (← receiver envA) (← invokerFor c true), pack, ← heapVar envA⟩
                  finishCall envA (p.dispatch t args)
          let callRef : TM Expr := do
            let some (r, o, m) := calleeMember? t callee | refuse "js.refused.call-expression" callee.id
            let explicitThis := functionCallMember t r m
            let mayHost ←
              -- Reflect.construct dispatches its first argument, which can
              -- select an effectful constructor even when the property
              -- carrying the Reflect method has never been mutated.
              if r.kind == "PropertyAccessExpression" && t.nameOf m == "construct" then
                pure true
              else if explicitThis || (r.kind == "PropertyAccessExpression" && ["apply", "bind"].contains (t.nameOf m)) then do
                modifyThe Reads fun rs => (rs.push .escapes).push .anyProperty
                pure (argMayHost c o || args.any (argMayHost c) || !c.reach.props.isEmpty)
              else if r.kind == "ElementAccessExpression" then do
                modifyThe Reads (·.push .anyHostNode)
                pure (!c.reach.nodes.isEmpty)
              else do
                let key ← keyOfName c m
                modifyThe Reads (·.push (.property key))
                pure (c.reach.props.contains key)
            calleeRefEff fuel c env callee fun envF =>
              argumentsEff fuel c envF args fun envA pack => do
                let fn ← slotE envA (preSlot callee.id) n.id
                let recv ← slotE envA (preSlot o.id) n.id
                let hv ← heapVar envA
                let prepared : PreparedInvocation := ⟨fn, .call recv (← invokerFor c mayHost), pack, hv⟩
                finishCall envA (checkCall fn hv (prepared.dispatch t args))
          if protocolCall t n then callRef
          else if (realmCtor? c callee).isSome then
            modifyThe Reads (·.push .escapes)
            invokeValue callee c.reach.escapes
          else if let some (_, d) := namespaceBinding? c env callee then
            if d.kind == "FunctionDeclaration" then
              if declarationReceiver t d || usesThis t d then refuse "js.refused.namespace-receiver" n.id
              else genCall fuel c env n dest k
            else if d.kind == "VariableDeclaration" && (t.node? d.parent).any (fun dl => dl.flags % 4 == 2) &&
                (valueKids t d.id).getLast?.any (·.kind == "ArrowFunction") then
              -- An arrow ignores the base object. Preserve the same live
              -- binding and temporal checks as an unqualified import.
              let some (m, _) := namespaceBinding? c env callee | refuse "js.refused.unresolved-import" n.id
              requireBinding c env m
              invokeValue m true
            else refuse "js.refused.namespace-receiver" n.id
          else if usesCalleeRef t env n callee then callRef
          else if callee.kind == "PropertyAccessExpression" then
            match t.children callee.id with
            | [o, m] =>
              let key ← keyOfName c m
              if o.kind == "SuperKeyword" then
                let some cur := JsClasses.enclosing t c.cls n.id | refuse "js.refused.super-keyword" n.id
                let some sup := cur.super?.bind c.cls.get? | refuse "js.refused.super-builtin" n.id
                let onClass := staticSuper c.t cur (fuelOf c.t) n.id
                dynamicMethod cur key onClass true (JsClasses.findMember c.cls 64 sup .method onClass key)
              else if isSymbolIdent c env o then refuse "js.refused.symbol-origin" n.id
              else
                match classOfIdent c env o with
                | some cls =>
                  dynamicMethod cls key true false (JsClasses.findMember c.cls 64 cls .method true key)
                | none =>
                  if iterMethodNames.contains key && iterTyped t o then callRef
                  else if (collectionBrand c o).isSome && collMethods.contains key then
                    let weak := weakKind c o
                    if let some cls := weak then
                      let isMap := cls == JsHeap.weakMapClass.toNat
                      if c.hostB.unstableAt n.file (if isMap then "WeakMap" else "WeakSet") then
                        refuse "js.refused.weak-collection-intrinsic" n.id
                      if !(if isMap then ["get", "set", "has", "delete"] else ["add", "has", "delete"]).contains key ||
                          args.any (·.kind == "SpreadElement") then refuse "js.refused.collection-dispatch" n.id
                    if (collKind c o == some 3 && ["get", "set"].contains key) ||
                        (collKind c o == some 4 && key == "add") then
                      refuse "js.refused.collection-dispatch" n.id
                    let osym := 8300000 + o.id
                    effVal fuel c env o.id fun envO v => do
                      let checked := collectionReceiver c o v (← heapVar envO)
                      let body ← effList fuel c ((osym, Sh.val) :: envO) pairs fun envA => do
                        let es ← syms.mapM fun s => slotE envA s n.id
                        let oE ← slotE envA osym n.id
                        let hv ← heapVar envA
                        if weak.isSome then
                          let op : Int := match key with
                            | "get" => 0 | "has" => 1 | "delete" => 2 | "set" => 3 | _ => 4
                          finishCall envA (libAppN "js.heap.weakOp" [intLit op, oE, es.getD 0 undefV, es.getD 1 undefV, hv])
                        else match key, es with
                        | "add", [x] => finishCall envA (libApp3 "js.heap.collAddF" oE x hv)
                        | "set", [kx, v] => finishCall envA (libApp4 "js.heap.collSetF" oE kx v hv)
                        | "get", [kx] => finishCall envA (libApp3 "js.heap.collGetF" oE kx hv)
                        | "has", [kx] => finishCall envA (libApp3 "js.heap.collHasF" oE kx hv)
                        | "delete", [kx] => finishCall envA (libApp3 "js.heap.collDelF" oE kx hv)
                        | "clear", [] => finishCall envA (libApp2 "js.heap.collClearF" oE hv)
                        | "forEach", [f] => finishCall envA (libApp3 (← hofName c args "js.heap.collEachF") oE f hv)
                        | "keys", _ | "values", _ | "entries", _ => refuse "js.refused.collection-iterator" n.id
                        | _, _ => refuse ("js.refused.method-" ++ kebab key) n.id

                      return .letE checked body
                  else if key == "push" && recvIsArray c o && !recvClassObj c o then
                    if c.pure then refuse "js.refused.callback-effect" n.id
                    -- Capture the receiver and resolve the method once.
                    -- All arguments finish before reading the live length.
                    let osym := 8300000 + o.id
                    effExpr fuel c env o.id osym fun envO => do
                      let src ← slotE envO osym n.id
                      markThrows
                      let method := libApp3 "js.heap.hofReceiver" src (strLitE (asciiUnits key)) (← heapVar envO)
                      checkThen c envO method n.id fun envM =>
                        effList fuel c envM pairs fun envA => do
                          let es ← syms.mapM fun s => slotE envA s n.id
                          let items := es.foldl (fun acc a => libApp2 "js.lib.push" acc a) emptyArr
                          finishCall envA (libApp3 "js.heap.appendArgs" (← slotE envA osym n.id) items (← heapVar envA))
                  else if key == "join" && recvIsArray c o && args.length ≤ 1 &&
                      args.all (fun a => a.kind == "StringLiteral" || a.kind == "NoSubstitutionTemplateLiteral") then
                    -- `a.join(sep)` on an array whose receiver is an effect (a call of a map, say): the receiver is
                    -- evaluated first, then the pure join of its elements with the literal separator
                    let osym := 8300000 + o.id
                    effExpr fuel c env o.id osym fun envO => do
                      let oE ← slotE envO osym n.id
                      -- an array of a heap-threading function is a heap reference: its elements are read from the heap
                      let hvJ ← heapVar envO
                      let arrE := if c.heap then libApp2 "js.heap.toArr" oE hvJ else oE
                      let sepE := match args with
                        | [a] => strLitE (match t.literal? a.id with | some u => u | none => #[])
                        | _ => strLitE (asciiUnits ",")
                      return .letE (toVal (libApp2 "js.lib.arrJoin" arrE sepE) .str) (← k ((dest, Sh.val) :: envO))
                  else if ["map", "filter", "forEach", "reduce", "sort", "slice", "concat", "reverse", "find"].contains key
                      && !recvClassObj c o then
                    let osym := 8300000 + o.id
                    -- Once a call needs the live array, its callback is a
                    -- JS value, even when a pure fold could inline the same
                    -- syntax. Resolve the method before creating the callback
                    -- and evaluating any subsequent arguments.
                    let operands (envO : Env) (go : Cont) : TM Expr := do
                      unless ["map", "filter", "forEach", "reduce", "find", "slice", "concat"].contains key do
                        return ← effList fuel c envO pairs go
                      let src ← slotE envO osym n.id
                      let method := libApp3 "js.heap.hofReceiver" src (strLitE (asciiUnits key)) (← heapVar envO)
                      markThrows
                      checkThen c envO method n.id fun envM =>
                        if key == "slice" || key == "concat" then effList fuel c envM pairs go else
                        match pairs with
                        | (f, s) :: tail =>
                          if isClosureNode f && (lookupVar envM (preSlot f.id)).isNone then
                            closureEff c envM f s fun envF => effList fuel c envF tail go
                          else effList fuel c envM pairs go
                        | [] => go envM
                    effExpr fuel c env o.id osym fun envO =>
                      operands envO fun envA => do
                        let es ← syms.mapM fun s => slotE envA s n.id
                        let oE ← slotE envA osym n.id
                        let hv ← heapVar envA
                        match key, es with
                        | "find", [f] => finishCall envA (libApp4 (← hofName c args "js.heap.findF") oE f undefV hv)
                        | "find", [f, th] => finishCall envA (libApp4 (← hofName c args "js.heap.findF") oE f th hv)
                        | "map", f :: rest => finishCall envA (libApp4 (← transformName c args "js.heap.mapF") oE f (rest.headD undefV) hv)
                        | "filter", f :: rest => finishCall envA (libApp4 (← transformName c args "js.heap.filterF") oE f (rest.headD undefV) hv)
                        | "forEach", [f] => finishCall envA (libApp3 (← hofName c args "js.heap.forEachF") oE f hv)
                        | "reduce", [f] => finishCall envA (libAppN (← hofName c args "js.heap.reduceF") [oE, f, undefV, boolLit false, hv])
                        | "reduce", [f, i] => finishCall envA (libAppN (← hofName c args "js.heap.reduceF") [oE, f, i, boolLit true, hv])
                        | "slice", _ =>
                          if es.length > 2 then refuse "js.refused.method-slice" n.id
                          else finishCall envA (libApp4 "js.heap.sliceF" oE (es.headD undefV) ((es.drop 1).headD undefV) hv)
                        | "concat", [x] => finishCall envA (libApp3 "js.heap.concatF" oE x hv)
                        | "reverse", [] => finishCall envA (libApp2 "js.heap.reverseF" oE hv)
                        | "sort", [f] => finishCall envA (libApp3 (← hofName c args "js.heap.sortF") oE f hv)
                        | "sort", [] => finishCall envA (libApp3 "js.heap.sortF" oE undefV hv)
                        | _, _ => refuse ("js.refused.method-" ++ kebab key) n.id
                  else if builtinMethodNames.contains key && recvIsString c o then
                    -- a built-in string method on a receiver or arguments with effects: the operands are evaluated in order, then
                    -- the method is applied as `expr` applies it over the operands already bound
                    effList fuel c env ((o :: args).map fun a => (a, preSlot a.id)) fun envA => do
                      let rr ← exprTop fuel c envA n.id
                      if rr.heapRes then
                        checkThenRes c envA rr.e n.id fun envB => do
                          let body ← k ((dest, Sh.val) :: envB)
                          return .letE (.var 0) body
                      else if rr.needsCheck then
                        checkThen c envA (toVal rr.e rr.sh) n.id fun envB => do
                          let body ← k ((dest, Sh.val) :: envB)
                          return .letE (.var 0) body
                      else do
                        let body ← k ((dest, Sh.val) :: envA)
                        return .letE (toVal rr.e rr.sh) body
                  else if builtinMethodNames.contains key && !recvClassObj c o then refuse "js.refused.method-name-collision" n.id
                  else if !programMethod c o m key then refuse ("js.refused.method-" ++ kebab key) n.id
                  else callRef
            | _ => refuse "js.refused.call-expression" n.id
          else if isSymbolIdent c env callee then refuse "js.refused.symbol-origin" n.id
          else if callee.kind == "Identifier" && (lookupVar env callee.sym).isSome then
            modifyThe Reads (·.push .escapes)
            invokeValue callee (c.reach.syms.contains callee.sym || (c.reach.escapes && !boundToClosure c callee))
          else if callee.kind == "Identifier" then
            match (← calleeOfDecl c (declOf c callee)) with
            | some ce =>
              -- a function of the program that does not thread the heap, or a host one: its arguments are sequenced, then
              -- the call is read through `callExpr` (`genCall`), which checks a thrown completion where the call is
              -- (an object argument of a function that does not thread the heap is read as a value: `callExpr` demotes it)
              if ce.host || c.pure || !ce.heap || args.any (·.kind == "SpreadElement") then genCall fuel c env n dest k
              else if !c.heap then
                -- a caller of a function that threads the heap threads it too: this round only marks it, the next one
                -- translates it with the heap (as `callExpr` does)
                effList fuel c env pairs fun envA => do
                  let es ← syms.mapM fun s => slotE envA s n.id
                  markHeap
                  markThrows
                  let body ← k ((dest, Sh.val) :: envA)
                  return .letE (appChain (.ref ce.defId []) (directArgs ce es)) body
              else
                effList fuel c env pairs fun envA => do
                  let es ← syms.mapM fun s => slotE envA s n.id
                  let hv ← heapVar envA
                  finishCall envA (appChain (.ref ce.defId []) (directArgs ce es ++ [hv]))
            | none =>
              -- an ambient function (`String`, `Number`, ...): its arguments are sequenced, then it is called
              if isAmbient t callee then genCall fuel c env n dest k else unavailableCall c callee n.id
          else if let some v := valueCallee? t callee then
            invokeValue callee (!isClosureNode v || c.reach.nodes.contains v.id)
          else refuse "js.refused.call-expression" n.id
        | [] => refuse "js.refused.call-expression" n.id
  termination_by structural fuel

/-- `o.p` where `p` may be an accessor: the getter runs with the heap threaded. -/
def getEff (fuel : Nat) (c : Ctx) (env : Env) (n : NodeRec) (dest : Nat) (k : Env → TM Expr) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        match c.t.children n.id with
        | [o, m] =>
          let key ← keyOfName c m
          let osym := 8300000 + o.id
          if isSymbolIdent c env o && (realmName? c.t o).isNone then
            refuse "js.refused.symbol-origin" n.id
          else if o.kind == "SuperKeyword" then
            -- `super.p` reads the superclass getter with this instance as `this`
            let some cur := JsClasses.enclosing c.t c.cls n.id | refuse "js.refused.super-keyword" n.id
            let some sup := cur.super?.bind c.cls.get? | refuse "js.refused.super-builtin" n.id
            let onClass := staticSuper c.t cur (fuelOf c.t) n.id
            match JsClasses.findMember c.cls 64 sup .getter onClass key with
            | some (_, mem) => do
              let some ce ← calleeR c mem.node.id | refuseFrom "js.refused.callee-refused" n.id mem.node.id
              if ce.defId != defId mem.construct then refuse "js.refused.callee-refused" n.id
              let thisE ← slotE env thisSymV n.id
              let hv ← heapVar env
              markHeap
              markThrows
              let raw := libAppN "js.classes.superGet" [← classTarget c env cur onClass, (JsClasses.strKey key).run,
                thisE, .ref "js.heap.invoke" [], hv]
              checkThenRes c env raw n.id fun envB => do
                let body ← k ((dest, Sh.val) :: envB)
                return .letE (.var 0) body
            | none => refuse "js.refused.super-member" n.id
          else
          effExpr fuel c env o.id osym fun envO => do
            let oE ← slotE envO osym n.id
            let hv ← heapVar envO
            markHeap
            markThrows
            let raw := libApp3 "js.heap.getVH" oE (strLitE (utf16Units key)) hv
            checkThenRes c envO raw n.id fun envB => do
              let body ← k ((dest, Sh.val) :: envB)
              return .letE (.var 0) body
        | _ => refuse "js.refused.property-access-expression" n.id
  termination_by structural fuel

/-- Array.from of an ordinary iterable. The checker selects a candidate
brand, never a proof of the receiver. Use the same iterator guard as
destructuring and retain the source's heap through argument evaluation. -/
def arrayFromEff (fuel : Nat) (c : Ctx) (env : Env) (n : NodeRec) (dest : Nat) (k : Env → TM Expr) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
    let t := c.t
    if c.pure then refuse "js.refused.callback-effect" n.id
    let [callee, source] := valueKids t n.id | refuse "js.refused.array-from-arguments" n.id
    let [o, m] := t.children callee.id | refuse "js.refused.array-from-intrinsic" n.id
    unless (lookupVar env o.sym).isNone && JsHost.stableIntrinsic c.hostB t o "Array" &&
        (t.origins.get? m.sym).any JsHost.ecmaOrigin do
      refuse "js.refused.array-from-intrinsic" n.id
    let kind ← if t.primitiveString source then pure 4
      else if collKind c source == some 3 then pure 3
      else if recvIsArray c source || source.kind == "ArrayLiteralExpression" then pure 1
      else refuse "js.refused.array-from-source" source.id
    if (kind == 4 && c.hostB.unstableAt n.file "String") ||
        (kind == 3 && c.hostB.unstableAt n.file "Set") then
      refuse "js.refused.array-from-iterator" n.id
    markHeap
    markThrows
    effVal fuel c env source.id fun envA value => do
      let raw := libApp3 "js.heap.fromIterable" value (intLit kind) (← heapVar envA)
      checkThenRes c envA raw n.id fun envB => do
        let body ← k ((dest, Sh.val) :: envB)
        return .letE (.var 0) body
  termination_by structural fuel

/-- An `Object` static that changes or allocates on the heap (`freeze` and `fromEntries` of one argument, `assign` of a
target and sources; see `objEffNames`), sequenced as an effect: the result is the frozen or built object, or the target. -/
def objStaticEff (fuel : Nat) (c : Ctx) (env : Env) (n : NodeRec) (dest : Nat) (k : Env → TM Expr) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let t := c.t
        match t.children n.id with
        | callee :: tgt :: srcs =>
          let name := match t.children callee.id with | [_, m] => t.nameOf m | _ => ""
          if name == "create" then
            let [o, m] := t.children callee.id | refuse "js.refused.object-create" n.id
            if c.pure then refuse "js.refused.callback-effect" n.id
            if (lookupVar env o.sym).isSome || !JsHost.stableIntrinsic c.hostB t o "Object" ||
                !(t.origins.get? m.sym).any JsHost.ecmaOrigin then
              refuse "js.refused.object-create" n.id
            if !srcs.isEmpty then refuse "js.refused.property-descriptors" n.id
            effVal fuel c env tgt.id fun envA proto => do
              markHeap
              markThrows
              checkThenRes c envA (libApp2 "js.heap.objectCreate" proto (← heapVar envA)) n.id fun envB => do
                let body ← k ((dest, Sh.val) :: envB)
                return .letE (.var 0) body
          else if name == "hasOwn" then
            if c.pure then refuse "js.refused.callback-effect" n.id
            let [o, m] := t.children callee.id | refuse "js.refused.object-intrinsic" callee.id
            unless JsHost.stableIntrinsic c.hostB t o "Object" && (lookupVar env o.sym).isNone &&
                (t.origins.get? m.sym).any JsHost.ecmaOrigin do
              refuse "js.refused.object-intrinsic" callee.id
            let key :: _ := srcs | refuse "js.refused.call-arity" n.id
            -- Evaluate even the surplus arguments before ToObject and
            -- ToPropertyKey. Membership observes that final live heap.
            let slots := (tgt :: srcs).map (fun a => (a, 8300000 + a.id))
            effList fuel c env slots fun envA => do
              let v ← slotE envA (8300000 + tgt.id) n.id
              let prop ← slotE envA (8300000 + key.id) n.id
              markHeap
              markThrows
              checkThen c envA (libApp3 "js.heap.hasOwn" v prop (← heapVar envA)) n.id fun envB => do
                let body ← k ((dest, Sh.val) :: envB)
                return .letE (.var 0) body
          else if !srcs.isEmpty then refuse "js.refused.call-arity" n.id
          else
            let fn := if name == "freeze" then "js.heap.freeze" else "js.forIn.fromEntries"
            let sa := 8300000 + tgt.id
            effExpr fuel c env tgt.id sa fun envA => do
              let vE ← slotE envA sa n.id
              let hv ← heapVar envA
              markHeap
              checkThenRes c envA (libApp2 fn vE hv) n.id fun envB => do
                let body ← k ((dest, Sh.val) :: envB)
                return .letE (.var 0) body
        | _ => refuse "js.refused.call-expression" n.id
  termination_by structural fuel

/-- `JSON.stringify(v, replacer, space)` and `JSON.parse(text, reviver)` (WG-6639, `TypeScriptPlugin.JsJson`): the arguments in order,
then the library call, which answers the result and the heap. The reviver of `JSON.parse` is passed the key and the value
only, where V8 adds a third argument (the source text of a primitive): a reviver that is not a function expression of at most
two parameters that does not use `arguments` is refused by name. -/
def jsonEff (fuel : Nat) (c : Ctx) (env : Env) (n : NodeRec) (dest : Nat) (k : Env → TM Expr) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let t := c.t
        match valueKids t n.id with
        | callee :: args =>
          let name := match t.children callee.id with | [_, m] => t.nameOf m | _ => ""
          let syms := args.map fun a => 8200000 + a.id
          let pairs := args.zip syms
          if c.pure then refuse "js.refused.callback-effect" n.id
          else if name == "stringify" && (args.isEmpty || args.length > 3) then refuse "js.refused.call-arity" n.id
          else if name == "parse" && (args.isEmpty || args.length > 2) then refuse "js.refused.call-arity" n.id
          else if name == "parse" && args.length == 2 &&
              !((args.getD 1 callee).kind == "UndefinedKeyword" ||
                (isClosureNode (args.getD 1 callee) && paramCount t (args.getD 1 callee) ≤ 2 &&
                  !(descendants t (args.getD 1 callee).id).any (fun d => d.kind == "Identifier" && t.nameOf d == "arguments"))) then
            refuse "js.refused.json-reviver-context" n.id
          else
            effList fuel c env pairs fun envA => do
              let es ← syms.mapM fun s => slotE envA s n.id
              let hv ← heapVar envA
              markHeap
              markThrows
              let a (i : Nat) : Expr := es.getD i undefV
              let raw := if name == "stringify" then libApp4 "js.json.stringify" (a 0) (a 1) (a 2) hv
                else libApp3 "js.json.parse" (a 0) (a 1) hv
              checkThenRes c envA raw n.id fun envB => do
                let body ← k ((dest, Sh.val) :: envB)
                return .letE (.var 0) body
        | [] => refuse "js.refused.call-expression" n.id
  termination_by structural fuel

/-- `new Proxy(target, handler)`, `new ArrayBuffer(n)` and `new <TypedArray>(..)` (WG-6642, `TypeScriptPlugin.JsExotic`): the
arguments in order, then the library call, which answers the new object and the heap (or a thrown `TypeError` or `RangeError`). -/
def builtinNewEff (fuel : Nat) (c : Ctx) (env : Env) (n : NodeRec) (dest : Nat) (k : Env → TM Expr) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let t := c.t
        match valueKids t n.id with
        | callee :: args =>
          let name := t.symName callee.sym
          let syms := args.map fun a => 8200000 + a.id
          if c.pure then refuse "js.refused.callback-effect" n.id
          else if args.any (·.kind == "SpreadElement") then refuse "js.refused.new-expression" n.id
          else if name == "Object" && (!args.isEmpty || (lookupVar env callee.sym).isSome ||
              !JsHost.stableIntrinsic c.hostB t callee "Object") then refuse "js.refused.new-expression" n.id
          else if name == "Proxy" && args.length != 2 then refuse "js.refused.call-arity" n.id
          else if name == "ArrayBuffer" && args.length > 1 then refuse "js.refused.new-expression" n.id
          else if args.length > 3 then refuse "js.refused.new-expression" n.id
          else
            effList fuel c env (args.zip syms) fun envA => do
              let es ← syms.mapM fun s => slotE envA s n.id
              let hv ← heapVar envA
              markHeap
              markThrows
              let a (i : Nat) : Expr := es.getD i undefV
              let raw : Expr :=
                if name == "Object" then libApp2 "js.heap.newObject" (refV (intLit JsHeap.objectProtoIndex)) hv
                else if name == "Proxy" then libApp3 "js.proxy.new" (a 0) (a 1) hv
                else if name == "ArrayBuffer" then libApp2 "js.buf.new" (a 0) hv
                else libAppN "js.typed.new"
                  [intLit ((typedArrayNames.idxOf name : Nat) : Int), a 0, a 1, a 2, hv]
              checkThenRes c envA raw n.id fun envB => do
                let body ← k ((dest, Sh.val) :: envB)
                return .letE (.var 0) body
        | [] => refuse "js.refused.new-expression" n.id
  termination_by structural fuel

/-- Implemented Reflect methods use live property lookup and the
captured invoker above. An unrepresented member or unresolved ambient
namespace is a capability boundary. Never select a Reflect operation
from the spelling of an unverified identifier. -/
def builtinCallEff (fuel : Nat) (c : Ctx) (env : Env) (n : NodeRec) (dest : Nat) (k : Env → TM Expr) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" n.id
  | fuel + 1 => do
        let t := c.t
        let callee :: args := valueKids t n.id | refuse "js.refused.call-expression" n.id
        if c.pure then refuse "js.refused.callback-effect" n.id
        if let [o, m] := t.children callee.id then
          if t.symName o.sym == "Reflect" then
            refuse ("js.refused.reflect-" ++ kebab (t.nameOf m)) n.id
        let [a] := args | refuse "js.refused.call-arity" n.id
        let sym := 8200000 + a.id
        effList fuel c env [(a, sym)] fun envA => do
          markHeap
          markThrows
          let raw := libApp2 "js.typed.isView" (← slotE envA sym n.id) (← heapVar envA)
          checkThenRes c envA raw n.id fun envB => do
            let body ← k ((dest, Sh.val) :: envB)
            return .letE (.var 0) body
  termination_by structural fuel

/-- A binary expression with an effect in an operand; `&&`, `||` and `??` evaluate the right side only when they must. -/
def binEff (fuel : Nat) (c : Ctx) (env : Env) (n : NodeRec) (dest : Nat) (k : Env → TM Expr) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        match valueKids c.t n.id with
        | [l, op, r] =>
          let sl := 8300000 + l.id
          let sr := 8300000 + r.id
          if op.kind == "CommaToken" then
            -- the comma operator: the left operand as a statement (for its effect), then the right operand's value
            exprStmt fuel c env l (fun env1 => effExpr fuel c env1 r.id dest k)
          else if assignOps.contains op.kind then
            -- an assignment in an expression: the store, then its value at the destination
            assignStmt fuel c env n l op.kind r (some dest) k
          else if op.kind == "InKeyword" then
            -- `key in o`: the operands in order, then HasProperty on the object (`js.delOp.inV`); the heap is not changed
            if !c.heap then refuse "js.refused.binary-operator" n.id
            else
              effExpr fuel c env l.id sl fun env1 => effExpr fuel c env1 r.id sr fun env2 => do
                let le ← slotE env2 sl n.id
                let re ← slotE env2 sr n.id
                let hv ← heapVar env2
                let body ← k ((dest, Sh.val) :: env2)
                return .letE (libApp3 "js.delOp.inV" le re hv) body
          else if op.kind == "PlusToken" && c.heap && !c.pure then
            effExpr fuel c env l.id sl fun envL =>
              effExpr fuel c envL r.id sr fun envR => do
                markHeap
                markThrows
                let raw := libApp3 "js.realm.plus" (← slotE envR sl n.id) (← slotE envR sr n.id) (← heapVar envR)
                checkThenRes c envR raw n.id fun envB => k ((dest, Sh.val) :: envB.tail)
          else if op.kind == "InstanceOfKeyword" && (let rhs := castFreeF c.t.nodes.size c.t r
              realmName? c.t rhs == some "Array" ||
              (rhs.kind == "Identifier" && !isAmbient c.t rhs && !isErrCtor c env rhs)) then
            effExpr fuel c env l.id sl fun envL =>
              effExpr fuel c envL r.id sr fun envR => do
                markHeap
                markThrows
                let lhs ← slotE envR sl n.id
                let rhs ← slotE envR sr n.id
                let raw := libApp3 "js.classes.instanceOperator" rhs lhs (← heapVar envR)
                checkThenRes c envR raw n.id fun e => k ((dest, Sh.val) :: e.tail)
          else if op.kind == "InstanceOfKeyword" then
            effExpr fuel c env l.id sl fun env1 => do
              let le ← slotE env1 sl n.id
              let (e, sh) ← instanceOfE c env1 le r
              let body ← k ((dest, Sh.val) :: env1)
              return .letE (toVal e sh) body
          else if op.kind == "AmpersandAmpersandToken" || op.kind == "BarBarToken" || op.kind == "QuestionQuestionToken" then
            effExpr fuel c env l.id sl fun env1 => do
              let jsym := 1100000 + n.id
              let (jfn, j) ← mkJoin c env1 jsym (carriedOf env1 (assignedIn c.t n.id ++ heapCarry c)) [(dest, Sh.val)] (fun _ envIn => k envIn)
              let envJ : Env := (jsym, Sh.val) :: env1
              let le ← slotE envJ sl n.id
              let test : Expr :=
                if op.kind == "QuestionQuestionToken" then libApp1 "js.lib.isNullish" le else libApp1 "js.lib.truthyVal" le
              let shortB ← jumpTo envJ j [le] n.id
              let rightB ← effExpr fuel c envJ r.id sr fun envR => do
                let re ← slotE envR sr n.id
                jumpTo envR j [re] n.id
              let body : Expr := if op.kind == "BarBarToken" then .ite test shortB rightB else .ite test rightB shortB
              return .letE jfn body
          else
            effExpr fuel c env l.id sl fun env1 =>
              effExpr fuel c env1 r.id sr fun env2 => do
                let le ← slotE env2 sl n.id
                let re ← slotE env2 sr n.id
                let (ne, nsh) ← binary op.kind le .val re .val n.id
                if nsh == .val && arithOpKinds.contains op.kind && !c.pure then
                  -- a BigInt operation answers a thrown completion when it fails: checked here, as a call's is
                  checkArithmetic c env2 (toVal ne nsh) n.id (fun envA => k ((dest, Sh.val) :: envA.tail))
                else
                  let body ← k ((dest, Sh.val) :: env2)
                  return .letE (toVal ne nsh) body
        | _ => refuse "js.refused.binary-shape" n.id
  termination_by structural fuel

/-- `delete o.p` and `delete o[k]` (ECMA-262 13.5.1.2) in the effect path: the object and the key are evaluated in order,
then `js.delOp.deleteV` answers `true` or the refusal of a failed strict delete. Other operands are refused by name. -/
def deleteEff (fuel : Nat) (c : Ctx) (env : Env) (n : NodeRec) (dest : Nat) (k : Env → TM Expr) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let t := c.t
        let so := 9300000 + n.id
        let sk := 9400000 + n.id
        let deleteFinish (envA : Env) (raw : Expr) : TM Expr := do
          markHeap
          checkThenRes c envA raw n.id fun envB => do
            let body ← k ((dest, Sh.val) :: envB)
            return .letE (.var 0) body
        match valueKids t n.id with
        | [x] =>
          if !c.heap then refuse "js.refused.delete-expression" n.id
          else
            match valueKids t x.id with
            | [o, m] =>
              if x.kind == "PropertyAccessExpression" && m.kind == "Identifier" then
                effExpr fuel c env o.id so fun env1 => do
                  let ov ← slotE env1 so n.id
                  let hv ← heapVar env1
                  deleteFinish env1 (libApp3 "js.delOp.deleteV" ov (strLitE (asciiUnits (t.nameOf m))) hv)
              else if x.kind == "ElementAccessExpression" then
                effExpr fuel c env o.id so fun env1 => effExpr fuel c env1 m.id sk fun env2 => do
                  let ov ← slotE env2 so n.id
                  let kv ← slotE env2 sk n.id
                  let hv ← heapVar env2
                  deleteFinish env2 (libApp3 "js.delOp.deleteV" ov (libApp2 "js.heap.toKeyH" kv hv) hv)
              else refuse "js.refused.delete-operand" n.id
            | _ => refuse "js.refused.delete-operand" n.id
        | _ => refuse "js.refused.delete-operand" n.id
  termination_by structural fuel

/-- `c ? a : b` with an effect in the condition or in a branch: the branches jump to a join that continues. -/
def condEff (fuel : Nat) (c : Ctx) (env : Env) (n : NodeRec) (dest : Nat) (k : Env → TM Expr) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        match valueKids c.t n.id with
        | [cnd, _, a, _, b] =>
          let sc := 8300000 + cnd.id
          let sa := 8300000 + a.id
          let sb := 8300000 + b.id
          effExpr fuel c env cnd.id sc fun env1 => do
            let jsym := 1100000 + n.id
            let (jfn, j) ← mkJoin c env1 jsym (carriedOf env1 (assignedIn c.t n.id ++ heapCarry c)) [(dest, Sh.val)] (fun _ envIn => k envIn)
            let envJ : Env := (jsym, Sh.val) :: env1
            let ce ← slotE envJ sc n.id
            let cond ← truthy ce .val
            let ab ← effExpr fuel c envJ a.id sa fun envA => do
              let ae ← slotE envA sa n.id
              jumpTo envA j [ae] n.id
            let bb ← effExpr fuel c envJ b.id sb fun envB => do
              let be ← slotE envB sb n.id
              jumpTo envB j [be] n.id
            return .letE jfn (.ite cond ab bb)
        | _ => refuse "js.refused.conditional-shape" n.id
  termination_by structural fuel

/-- Class entry receives the complete evaluated list. Only the selected
initializer projects its fixed arguments and packs its rest parameter. -/
def initChainK (fuel : Nat) (c : Ctx) (env : Env) (target : JsClasses.ClassInfo) (node : Nat)
    (k : Cont) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let pack ← slotE env forwardedArgsSym node
        let atArg (j : Nat) := libApp2 "js.lib.idxGet" pack (numV (f64 (JsClasses.f64Of j)))
        match target.ctor with
        | some ct =>
          let rest := hasRestParam c.t ct
          let n := paramCount c.t ct - (if rest then 1 else 0)
          let es := (List.range n).map atArg ++
            (if rest then [libApp2 "js.lib.arrRestRaw" pack (intLit n)] else [])
          let thisE ← slotE env thisSymV node
          let hv ← heapVar env
          markHeap
          markThrows
          -- a constructor body that makes host requests (its `super(...)` is the host's, WG-6643); a constructor
          -- construct that was refused has no definition to call (WG-6980: the class is refused, not dangling)
          let some ce := ← calleeR c ct.id | refuseFrom "js.refused.callee-refused" node ct.id
          if ce.host then
            if c.pure then refuse "js.refused.callback-effect" node
            markHost
          let raw := appChain (.ref (defId (target.key ++ "#init")) []) ((← classArgs c env target) ++ [← slotE env newTargetSym node, thisE] ++ es ++ [hv])
          checkThenRes c env raw node fun envB => do
            let derived := target.super?.isSome || target.extendsError || target.hostBase.isSome
            let self ← slotE envB thisSymV node
            let hv ← heapVar envB
            let receiver := if target.super?.isSome then libApp3 "js.heap.getV" self (strLitE (asciiUnits "v")) hv else self
            let selected := libAppN "js.classes.constructorResult"
              [.var 0, receiver, boolLit derived, boolLit true, hv]
            checkArithmetic c envB selected node fun next => k ((thisSymV, Sh.val) :: next.tail)
        | none =>
          match target.super?.bind c.cls.get? with
          | some _ => fieldInitK fuel c env target k
          | none =>
            if target.hostBase.isSome then do
              -- an implicit constructor passes its arguments on to the host's constructor
              hostSuperK c env target pack node (fun envB => fieldInitK fuel c envB target k)
            else if target.extendsError then do
              -- an implicit constructor passes its arguments on to `Error`
              let thisE ← slotE env thisSymV node
              let msgE := atArg 0
              let hv ← heapVar env
              markHeap
              let body ← fieldInitK fuel c ((heapSym, Sh.heap) :: env) target k
              let init := Expr.letE (libApp3 "js.heap.errorInit" thisE msgE hv) body
              return .ite (libApp2 "js.lib.seq" (atArg 1) undefV) init
                (.fail (retTy c) "js.refused.error-options")
            else fieldInitK fuel c env target k

/-- The field initialisers of a class (and its parameter properties) run on `this`. -/
def fieldInitK (fuel : Nat) (c : Ctx) (env : Env) (cls : JsClasses.ClassInfo) (k : Cont) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let t := c.t
        let pps := cls.ctor.toList.flatMap fun ct => parameterSteps t (runtimeParams t ct)
        let mut fs : List FStep := []
        for m in cls.members do
          if m.kind == .field && !m.isStatic && !JsClasses.hasKid t m.node.id "DeclareKeyword" &&
              !JsClasses.hasKid t m.node.id "AbstractKeyword" then
            let ks := (valueKids t m.node.id).filter fun x => !isModifierKw x.kind && !["StaticKeyword", "DeclareKeyword", "AbstractKeyword", "Decorator"].contains x.kind && !x.kind.endsWith "Token"
            match ks with
            | [_] => if t.defineFields || m.key.startsWith "#" then fs := fs ++ [FStep.field m.key none]
            | [_, ini] => fs := fs ++ [FStep.field m.key (some ini.id)]
            | _ => refuse "js.refused.property-declaration" m.node.id
        if !t.fieldModeKnown && (!pps.isEmpty || !fs.isEmpty) then refuse "js.refused.field-options" cls.node.id
        -- Native field declarations precede the constructor body. Parameter
        -- properties first declare an own field, then assign the argument.
        let declared := pps.filterMap fun step => match step with
          | .param key _ => some (FStep.field key none)
          | _ => none
        if t.nativeFields then
          let baseCtor := cls.ctor.isSome && cls.super?.isNone && !cls.extendsError && cls.hostBase.isNone
          fieldSteps fuel c env (declared ++ fs ++ if baseCtor then [] else pps) k
        else fieldSteps fuel c env (pps ++ fs) k
  termination_by structural fuel

def fieldSteps (fuel : Nat) (c : Ctx) (env : Env) (ss : List FStep) (k : Cont) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        match ss with
        | [] => k env
        | FStep.param key sym :: rest =>
          let thisE ← slotE env thisSymV 0
          let srcE ← slotE env sym 0
          let hv ← heapVar env
          if !c.t.defineFields || c.t.nativeFields then
            markThrows
            checkThenRes c env (libApp4 "js.heap.putVI" thisE (strLitE (utf16Units key)) srcE hv) 0 fun next =>
              fieldSteps fuel c next rest k
          else
            markThrows
            checkThenRes c env (libApp4 "js.heap.defineField" thisE (strLitE (utf16Units key)) srcE hv) 0 fun next =>
              fieldSteps fuel c next rest k
        | FStep.field key init :: rest =>
          let after (env1 : Env) (ve : Expr) : TM Expr := do
            let thisE ← slotE env1 thisSymV 0
            let hv ← heapVar env1
            if !c.t.defineFields && !key.startsWith "#" then
              markThrows
              checkThenRes c env1 (libApp4 "js.heap.putVI" thisE (strLitE (utf16Units key)) ve hv) 0 fun next =>
                fieldSteps fuel c next rest k
            else
              markThrows
              checkThenRes c env1 (libApp4 "js.heap.defineField" thisE (strLitE (utf16Units key)) ve hv) 0 fun next =>
                fieldSteps fuel c next rest k
          match init with
          | none => after env undefV
          | some nid => effVal fuel c env nid after
  termination_by structural fuel

/-- `super(args)` as a statement of a constructor: the superclass chain, then this class's field initialisers. -/
def superCallStmt (fuel : Nat) (c : Ctx) (env : Env) (n : NodeRec) (args : List NodeRec) (k : Cont) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
        let some cur := JsClasses.enclosing c.t c.cls n.id | refuse "js.refused.super-keyword" n.id
        match cur.super?.bind c.cls.get? with
        | none =>
          if cur.hostBase.isSome then
            argumentsEff fuel c env args fun envA pack =>
              hostSuperK c envA cur pack n.id (fun envB => fieldInitK fuel c envB cur k)
          else if cur.extendsError then
            if args.length > 1 then refuse "js.refused.error-options" n.id
            else
              let syms := args.map fun a => 8200000 + a.id
              effList fuel c env (args.zip syms) fun envA => do
                let thisE ← slotE envA thisSymV n.id
                let msgE ← match syms.head? with | some s => slotE envA s n.id | none => pure undefV
                let hv ← heapVar envA
                markHeap
                let body ← fieldInitK fuel c ((heapSym, Sh.heap) :: envA) cur k
                return .letE (libApp3 "js.heap.errorInit" thisE msgE hv) body
          else refuse "js.refused.super-builtin" n.id
        | some _ =>
          -- GetSuperConstructor precedes ArgumentListEvaluation. The
          -- captured constructor chooses its receiver after those effects.
          let fsym := 8300000 + n.id
          let captured := libApp2 "js.heap.getPrototypeOf" (← classTarget c env cur true) (← heapVar env)
          markHeap
          markThrows
          if !c.pure then markHost
          let body ← argumentsEff fuel c ((fsym, Sh.val) :: env) args fun envA pack => do
            let prepared : PreparedInvocation := ⟨← slotE envA fsym n.id,
              .construct (← slotE envA newTargetSym n.id) none (!c.pure), pack, ← heapVar envA⟩
            checkThenRes c envA prepared.general n.id fun envB => do
              let bind := libApp3 "js.classes.bindThis" (← slotE envB derivedCellSym n.id) (.var 0) (← heapVar envB)
              checkThenRes c envB bind n.id fun bound => fieldInitK fuel c ((thisSymV, Sh.val) :: bound.tail) cur k
          return PreparedInvocation.capture captured body
  termination_by structural fuel
end

/-! ## Functions -/

/-- The kernel symbol of a parameter: its own symbol for a plain name, a synthetic one for a pattern. -/
def paramSym (t : Tree) (p : NodeRec) : TM Nat :=
  match valueKids t p.id |>.filter (fun x => (!x.kind.endsWith "Token" || x.kind == "DotDotDotToken") && !isModifierKw x.kind) with
  | nm :: _ =>
    if nm.kind == "DotDotDotToken" then refuse "js.refused.rest-parameter" p.id
    else if nm.kind == "Identifier" && nm.sym != 0 then pure (useSymOfParam t p nm)
    else if nm.kind == "ObjectBindingPattern" || nm.kind == "ArrayBindingPattern" then pure (6000000 + p.id)
    else refuse "js.refused.parameter-shape" p.id
  | [] => refuse "js.refused.parameter-shape" p.id

/-- The prologue of a parameter list: defaults and patterns, in order. -/
def prologue (fuel : Nat) (c : Ctx) (env : Env) (ps : List NodeRec) (k : Cont) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 =>
  match ps with
  | [] => k env
  | p :: rest => do
    let t := c.t
    let kids := (valueKids t p.id).filter (fun x => !x.kind.endsWith "Token" && !isModifierKw x.kind)
    match kids with
    | [nm] =>
      if isRestParam t p then do
        let sym ← restSym t p
        let some (si, _) := lookupVar env sym | refuse "js.refused.internal-param" p.id
        if c.heap then
          -- Rest creates a fresh mutable array, retaining every element's
          -- original identity. The raw argument list is never exposed.
          markHeap
          checkThenRes c env (libApp2 "js.heap.arrayFrom" (.var si) (← heapVar env)) p.id fun envA =>
            prologue fuel c ((sym, Sh.val) :: envA.tail) rest k
        else
          let body ← prologue fuel c ((sym, Sh.val) :: env) rest k
          return .letE (arrV (.var si)) body
      else if nm.kind == "Identifier" then prologue fuel c env rest k
      else do
        let sym ← paramSym t p
        nullishSource c p p.id
        bindPattern fuel c env nm sym (fun env' => prologue fuel c env' rest k)
    | [nm, ini] =>
      let sym ← paramSym t p
      let some (si, _) := lookupVar env sym | refuse "js.refused.internal-param" p.id
      if nm.kind == "Identifier" && needsEff c env ini.id then do
        -- a default with effects (a host read, a call that may throw, WG-6643): evaluated, in sequence, only when the
        -- argument is `undefined`; the rest of the prologue follows in both branches
        let slot := preSlot ini.id
        let dflt ← effExpr fuel c env ini.id slot fun envD => do
          let v ← slotE envD slot p.id
          let body ← prologue fuel c ((sym, Sh.val) :: envD) rest k
          return .letE v body
        let given ← do
          let body ← prologue fuel c ((sym, Sh.val) :: env) rest k
          pure (Expr.letE (.var si) body)
        return .ite (libApp2 "js.lib.seq" (.var si) undefV) dflt given
      else
      let env1 : Env := (0, Sh.val) :: env
      let (ie, ish) ← expr fuel c env1 ini.id
      let withDefault : Expr := .ite (libApp2 "js.lib.seq" (.var 0) undefV) (toVal ie ish) (.var 0)
      let env2 : Env := (sym, Sh.val) :: env
      if nm.kind == "Identifier" then
        let body ← prologue fuel c env2 rest k
        return .letE (.letE (.var si) withDefault) body
      else
        let body ← bindPattern fuel c env2 nm sym (fun env' => prologue fuel c env' rest k)
        return .letE (.letE (.var si) withDefault) body
    | _ => refuse "js.refused.parameter-shape" p.id
  termination_by structural fuel

/-- The call boundary encloses parameter initialization and the body. An async call turns a throw
into rejection and a suspension into a subscription. Resumption continues the same promise in
`JsPromise.finishStep`, so this wrapper runs exactly once per invocation. -/
def finishActivation (c : Ctx) (body : Expr) : Expr :=
  if !c.isAsync then body
  else if c.heap then .case body [libApp2 "js.heap.promiseFinishAsync" (.var 1) (.var 0)]
  else libApp1 "js.lib.finishAsync" body

/-- Allocate one location per captured, reassigned parameter before body declarations close over it. -/
private def boxParameters (c : Ctx) (env : Env) (params : List NodeRec) (k : Cont) : TM Expr :=
  match params with
  | [] => k env
  | p :: rest =>
    match valueKids c.t p.id with
    | nm :: _ =>
      if nm.kind == "Identifier" && c.boxed.contains nm.sym then
        if !c.heap then refuse "js.refused.var-hoisting" p.id
        else cellAlloc c env nm.sym p.id fun e => boxParameters c e rest k
      else boxParameters c env rest k
    | [] => boxParameters c env rest k

private def activationVars (c : Ctx) (b : NodeRec) (psyms : List Nat) : List (Nat × Bool) :=
  ((varNamesOf c.t b).map (·.sym)).eraseDups.filter (fun s => !psyms.contains s) |>.map (fun s => (s, c.boxed.contains s))

/-- The definition of a function declaration: a curried `fn` over `js.Value` arguments, returning a `js.Value`. -/
def translateFnBody (c0 : Ctx) (f : NodeRec) (mem : Option Bool) (pre : Option JsClasses.ClassInfo := none) : TM DefDecl := do
  let t := c0.t
  let kids := t.children f.id
  let isGen := kids.any (·.kind == "AsteriskToken")
  let isAsync := kids.any (·.kind == "AsyncKeyword")
  if isGen && isAsync then refuse "js.refused.async-generator" f.id
  -- a generator threads the heap: its object, and the continuations it suspends at, live on it
  let c : Ctx := if isGen then { c0 with heap := true } else c0
  let params := runtimeParams t f
  -- A function with no parameters takes one ignored `js.Value` (the agreement passes `undef`); symbol 0 is bound
  -- but no identifier resolves to it (`lookupVar`). A member takes `this` first (an instance member) and has no such
  -- parameter.
  if params.dropLast.any (isRestParam t) then refuse "js.refused.rest-parameter" f.id
  let psyms0 ← if params.isEmpty then pure (if mem.isNone then [0] else [])
    else params.mapM fun p => if isRestParam t p then restSym t p else paramSym t p
  let localOwner := if mem.isSome then (JsClasses.enclosing t c.cls f.id).filter (·.isLocal) else none
  let withThis := mem == some true || declarationReceiver t f || (mem.isSome && f.kind != "ClassStaticBlockDeclaration")
  let ownerSyms := localOwner.toList.map (classSym t) ++
    (if f.kind == "Constructor" then [newTargetSym] else [])
  let receiver := if pre.any (·.super?.isSome) then derivedCellSym else thisSymV
  let psyms := ownerSyms ++ (if withThis then [receiver] else []) ++ psyms0
  let some b := kids.find? (·.kind == "Block") | refuse "js.refused.overload" f.id
  let env0 : Env := psyms.foldl (fun (acc : Env) (s : Nat) => (s, Sh.val) :: (0, Sh.val) :: acc) []
  -- a function that threads the heap takes it as its last parameter
  let env : Env := if c.heap then (heapSym, Sh.heap) :: (0, Sh.val) :: env0 else env0
  let c' := { c with isAsync := isAsync, muts := assignedIn t b.id false, gen := isGen, closers := [], retHook := none }
  if c.heap then markHeap
  -- the `var`s of the body, bound to `undefined` at its entry (a parameter of the same name keeps its value)
  let hoisted : List (Nat × Bool) :=
    activationVars c' b psyms
  let runBody (envH : Env) :=
    stmts (fuelOf c.t) c' envH (t.children b.id) (fun envE => finish c' envE undefV)
  let bodyK (ep : Env) : TM Expr := boxParameters c' ep params fun envP =>
    if isGen then
      -- the generator object is made at the call, holding the continuation that runs the body from its start
      if !c.eff.isEmpty then refuse "js.refused.generator-host" f.id
      else do
        let (kfn, _) ← mkJoin c' envP (9300000 + f.id) [heapSym] [(9310000 + f.id, Sh.val), (9320000 + f.id, Sh.val)] (fun _ envIn =>
          hoistVars c' envIn hoisted runBody)
        let hv ← heapVar envP
        markHeap
        pure (libApp2 "js.heap.genNew" (.con valueId [] 15 [kfn]) hv)
    else
    hoistVars c' envP hoisted runBody
  -- the constructor of a class that extends nothing initialises the fields (and parameter properties) first
  let withFields (envP : Env) : TM Expr :=
    match pre with
    | some cls => if cls.super?.isNone && !cls.extendsError then fieldInitK (fuelOf c.t) c' envP cls bodyK else bodyK envP
    | none => bodyK envP
  let scanId := match pre with | some cls => cls.node.id | none => f.id
  let run (e : Env) := bindCells c' e scanId fun envB => do
    if let some cls := pre then
      if t.nativeFields && cls.super?.isNone && !cls.extendsError && cls.hostBase.isNone then
        return ← fieldInitK (fuelOf t) c' envB cls fun e =>
          prologue (fuelOf t) c' e params fun ep => fieldSteps (fuelOf t) c' ep (parameterSteps t params) bodyK
    prologue (fuelOf t) c' envB params withFields
  let body ← match localOwner with
    | none => run env
    | some cls => bindClassCaps c' env cls fun e => do
      if withThis then return ← run e
      return .letE (← classValue c' e cls) (← run ((thisSymV, Sh.val) :: e))
  -- a generator that makes host requests is refused by what its translation does, not only by the effect its previous
  -- translation declared (WG-6745): refused only under a declared host effect, a generator translated without one came
  -- out making host requests, was refused under the effect that implies, and was translated again without it, every
  -- round of the fixpoint
  if isGen && (← get).host then refuse "js.refused.generator-host" f.id
  let body := finishActivation c' body
  let domTys : List Ty := ownerSyms.map (fun _ => valueTy) ++ (if withThis then [valueTy] else []) ++
    (if params.isEmpty then (if mem.isNone then [valueTy] else [])
      else params.map fun p => if isRestParam t p then .array valueTy else valueTy)
  let tys := domTys ++ (if c.heap then [JsHeap.heapTy] else [])
  -- Binding the receiver does not execute the function. Its body, including
  -- any host effects, runs on application of the remaining parameters.
  if declarationReceiver t f then
    let cod := tyChain tys.tail c.eff (retTy c)
    return { params := 0, ty := .arrow valueTy [] cod, body := .fn valueTy [] cod (fnChain tys.tail c.eff (retTy c) body) }
  return { params := 0, ty := tyChain tys c.eff (retTy c), body := fnChain tys c.eff (retTy c) body }

/-- The initialiser of a static field, run when the class is defined: the field of the object of the static fields takes the
value (`undefined` without an initialiser). The definition takes the heap and answers a `js.Res`. -/
def translateStaticField (c : Ctx) (cls : JsClasses.ClassInfo) (f : NodeRec) : TM DefDecl := do
  let t := c.t
  if !t.fieldModeKnown then refuse "js.refused.field-options" f.id
  let some m := cls.members.find? (·.node.id == f.id) | refuse "js.refused.property-declaration" f.id
  let env : Env := [(heapSym, Sh.heap), (0, Sh.val)] ++
    if cls.isLocal then [(classSym t cls, Sh.val), (0, Sh.val)] else []
  let c' := { c with heap := true, isAsync := false, loops := [], catchT := none, retHook := none, pure := false, muts := assignedIn t f.id false }
  markHeap
  let ks := (valueKids t f.id).filter fun x => !isModifierKw x.kind && !["StaticKeyword", "DeclareKeyword", "AbstractKeyword", "Decorator"].contains x.kind && !x.kind.endsWith "Token"
  let finishWith (env1 : Env) (ve : Expr) : TM Expr := do
    let hv ← heapVar env1
    let obj ← if cls.isLocal then classValue c env1 cls else pure (refV (intLit (cls.classObjIdx : Int)))
    if !t.defineFields && !m.key.startsWith "#" then
      markThrows
      return ← checkThenRes c' env1 (libApp4 "js.heap.putVI" obj (strLitE (utf16Units m.key)) ve hv) f.id fun next =>
        finish c' next undefV
    markThrows
    return libApp4 "js.heap.defineField" obj (strLitE (utf16Units m.key)) ve hv
  let run (e : Env) := bindCells c' e f.id fun env0 => match ks with
    | [_] =>
      if JsClasses.hasKid t f.id "DeclareKeyword" || JsClasses.hasKid t f.id "AbstractKeyword" ||
          (!t.defineFields && !m.key.startsWith "#") then finish c' env0 undefV
      else finishWith env0 undefV
    | [_, ini] => effVal (fuelOf t) c' env0 ini.id finishWith
    | _ => refuse "js.refused.property-declaration" f.id
  let body ← bindClassCaps c' env cls fun e => do
    return .letE (← classValue c' e cls) (← run ((thisSymV, Sh.val) :: e))
  let tys := (if cls.isLocal then [valueTy] else []) ++ [JsHeap.heapTy]
  return { params := 0, ty := tyChain tys c.eff JsHeap.resTy, body := fnChain tys c.eff JsHeap.resTy body }

/-! ### Decorator application (WG-6980)

A decorated class is applied when the class is defined (ECMA-262 class definition evaluation, as tsc 5.0.2 emits it for
the standard decorators): the class's decorator expressions are evaluated in source order, then each member's in member
source order, then the member decorators are applied in member order (each member's own decorators bottom-up), then the
class decorators bottom-up. `translateClassDec` is that piece: a definition (heap in, `js.Res` out) run among the pieces
of module evaluation at the class's place, like a static initialiser. Each decorator is called through `js.heap.invokeH`
with `(value, context)`: the context is the record `{kind, name, static, private}` (for a class, `{kind, name}`); the
`access` and `addInitializer` functions have identities and kind-specific presence, but invoking one
is refused at run time (`js.refused.decorator-context-operation`). A result of `undefined` keeps the value; a function
result replaces a method on the prototype (`Object.defineProperty` of the data descriptor) or one side of an accessor
(`js.classes.accessorFn`), and for the class itself only the class's own constructor object may come back (a different
replacement class is `js.refused.decorator-result` at run time: the binding of the name cannot be remade). A field
decorator returning a function (an evaluator for the field's initialiser) is the same refusal. A result that is neither
`undefined` nor a function throws the TypeError `Function expected` of the standard evaluation. Decorators on a static
method or accessor have no value to apply to here (no function object of a static member exists in the starting heap)
and refuse the piece at translation time (`js.refused.decorator-static`). -/

/-- The decorator context record `{kind, name, static, private}` of an element (`member = none`: the class). -/
def decCtxE (kind nm : String) (isStatic priv : Bool) (member : Bool) : Expr :=
  let base : List (String × Expr) :=
    if member then [("kind", strV (strLitE (utf16Units kind))), ("name", strV (strLitE (utf16Units nm))),
      ("static", boolV (boolLit isStatic)), ("private", boolV (boolLit priv))]
    else [("kind", strV (strLitE (utf16Units kind))), ("name", strV (strLitE (utf16Units nm)))]
  let record := base.foldl (fun acc p => libApp3 "js.lib.setProp" acc (strLitE (utf16Units p.1)) p.2)
    (recV (.prim (.arrEmpty propTy) []))
  libApp1 "js.classes.decoratorContext" record

/-- Whether `v` is callable in the model: a heap function object (tag 13) or a host handle (tag 10). -/
def decCallableE (v : Expr) : Expr :=
  boolOr (.prim .intEq [libApp1 "js.lib.tag" v, intLit 13]) (.prim .intEq [libApp1 "js.lib.tag" v, intLit 10])

/-- The thrown TypeError `Function expected` of the standard decorator evaluation, as this piece's answer. -/
def decThrowE (hv : Expr) : Expr :=
  .con JsHeap.resId [] 0 [throwV (errV (strLitE (asciiUnits "TypeError")) (strLitE (asciiUnits "Function expected"))), hv]

/-- Call the decorator bound at `dsym` with `(cur, ctx)` and continue with its result: through the host invoker, so a
decorator that makes host requests (registering the class with the host, say) runs as a host request and this piece is
host-relative. The current value is read at `prevSym` (bound by the caller's `letE` around this call), never from a
captured expression: a captured variable index goes stale under the binders this call adds (WG-6980 review S2). -/
def decCall (c : Ctx) (env : Env) (dsym prevSym : Nat) (ctxE : Expr) (node : Nat) (k : Env → Expr → TM Expr) : TM Expr := do
  markHeap
  markThrows
  let e : Env := (heapSym, Sh.heap) :: (0, Sh.val) :: env
  let fv ← slotE e dsym node
  let curE ← slotE e prevSym node
  let pack := libApp2 "js.lib.push" (libApp2 "js.lib.push" emptyArr curE) (.var 1)
  let body ← checkThenRes c e (appChain (← invokerFor c true) [fv, undefV, pack, ← heapVar e]) node fun envB => k envB (.var 0)
  return .case (.app ctxE (← heapVar env)) [body]

/-- Apply one element's decorators (bottom-up: `decs` is the reversed list), `curSym` holding the current value: a
result of `undefined` keeps it, a function result replaces it as the element's kind allows, anything else throws. The
recursion rebinds `curSym` to the kept value (`prevE` on `undefined`, else the result) around every recursive call, so
a replacement survives any number of following `undefined`-returning decorators, not just one (WG-6980 review, depth-3
stacking). -/
def decSeq (fuel : Nat) (c : Ctx) (env : Env) (cls : JsClasses.ClassInfo) (m : Option JsClasses.Member)
    (curSym : Nat) (decs : List NodeRec) (k : Cont) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
    match decs with
    | [] => k env
    | d :: rest =>
      let dexp := ((c.t.children d.id).find? fun x => !x.kind.endsWith "Token" && x.kind != "AtToken").map (·.id) |>.getD 0
      let (kind, nm, isStatic, priv) := match m with
        | none => ("class", ((c.t.children cls.node.id).find? (fun i : NodeRec => i.kind == "Identifier")).map (fun i => c.t.nameOf i) |>.getD "", false, false)
        | some mm =>
          let ks := match mm.kind with
            | .method => "method" | .getter => "getter" | .setter => "setter" | _ => "field"
          (ks, mm.dname, mm.isStatic, mm.key.startsWith "#")
      let curE ← slotE env curSym d.id
      -- bind the current value at `prevSym` for the call, so a result of `undefined` keeps the value the decorator
      -- was given (the previous decorator's replacement), not the member's original function (WG-6980 review S2)
      let prevSym := 8900000 + d.id
      let prevEnv := (prevSym, Sh.val) :: env
      let access ← match m with
        | some mm => slotE prevEnv (9900000 + mm.node.id) d.id
        | none => pure undefV
      let ctx := Expr.app (decCtxE kind nm isStatic priv m.isSome) access
      let called ← decCall c prevEnv (8600000 + dexp) prevSym ctx d.id fun env1 _ve => do
        -- the result becomes the current value at `curSym` (the head slot of `env1` is that result: replace it, do
        -- not prepend, or every deeper index shifts by one)
        let envS : Env := (curSym, Sh.val) :: env1.tail
        let resE ← slotE envS curSym d.id
        let prevE ← slotE envS prevSym d.id
        let undefE : Expr := libApp2 "js.lib.seq" resE undefV
        match m with
        | none =>
          -- the class itself: `undefined` or the class's own constructor object keeps it
          let sameE : Expr := libApp2 "js.lib.seq" resE (← classValue c envS cls)
          let hv ← heapVar envS
          let keepBody ← decSeq fuel c ((curSym, Sh.val) :: envS) cls m curSym rest k
          let keep : Expr := .letE (.ite undefE prevE resE) keepBody
          return .ite (boolOr undefE sameE) keep
            (.ite (decCallableE resE) (.fail JsHeap.resTy "js.refused.decorator-result") (decThrowE hv))
        | some mm =>
          match mm.kind with
          | .field | .block =>
            -- a field decorator's function would evaluate the field's initialiser: not modelled
            let keepBody ← decSeq fuel c ((curSym, Sh.val) :: envS) cls m curSym rest k
            let keep : Expr := .letE (.ite undefE prevE resE) keepBody
            return .ite undefE keep (.fail JsHeap.resTy "js.refused.decorator-result")
          | .method =>
            let hv ← heapVar envS
            let valE : Expr := .ite undefE prevE resE
            let pdE : Expr := .con JsHeap.pdId [] 0
              [boolLit true, valE, boolLit true, boolLit true, boolLit false, undefV, boolLit false, undefV,
               boolLit true, boolLit false, boolLit true, boolLit true]
            let raw := libApp4 "js.heap.defineOwn" (← classTarget c envS cls mm.isStatic)
              ((JsClasses.strKey mm.key).run) pdE hv
            let replace ← checkThenRes c envS raw d.id fun envR => do
              -- the kept value for the next decorator, read in this continuation's environment
              let resB ← slotE envR curSym d.id
              let prevB ← slotE envR prevSym d.id
              let keptB : Expr := .ite (libApp2 "js.lib.seq" resB undefV) prevB resB
              let body ← decSeq fuel c ((curSym, Sh.val) :: envR) cls m curSym rest k
              return .letE keptB body
            return .ite (boolOr undefE (decCallableE resE)) replace (decThrowE hv)
          | .getter | .setter =>
            let hv ← heapVar envS
            let fnE : Expr := .ite undefE prevE resE
            let isGet : Expr := boolLit (mm.kind == JsClasses.MKind.getter)
            let raw := libAppN "js.classes.accessorFn" [← classTarget c envS cls mm.isStatic,
              ((JsClasses.strKey mm.key).run), isGet, fnE, hv]
            let resB ← slotE ((heapSym, Sh.heap) :: envS) curSym d.id
            let prevB ← slotE ((heapSym, Sh.heap) :: envS) prevSym d.id
            let keptB : Expr := .ite (libApp2 "js.lib.seq" resB undefV) prevB resB
            let body ← decSeq fuel c ((curSym, Sh.val) :: (heapSym, Sh.heap) :: envS) cls m curSym rest k
            let replace : Expr := .letE keptB body
            return .ite (boolOr undefE (decCallableE resE)) (.letE raw replace) (decThrowE hv)
      return .letE curE called
  termination_by structural fuel

/-- Apply the decorators of the members of a class in the emit's application grouping (WG-6980 review S3, measured on
tsc 5.0.2's emit under Node: static methods/accessors, then instance methods/accessors, then static fields, then
instance fields, each group in source order and bottom-up per element), then the class's own bottom-up. `ms` is that
grouping, made by `translateClassDec`; decorator expressions were already evaluated in source order. -/
def decMembers (fuel : Nat) (c : Ctx) (env : Env) (cls : JsClasses.ClassInfo) (ms : List JsClasses.Member) (k : Cont) : TM Expr :=
  match fuel with
  | 0 => refuse "js.refused.depth" 0
  | fuel + 1 => do
    match ms with
    | [] => do
      let curSym := 8800000 + cls.node.id
      let envI : Env := (curSym, Sh.val) :: env
      let body ← decSeq fuel c envI cls none curSym cls.decorators.reverse k
      return .letE (← classValue c env cls) body
    | mm :: rest =>
      if mm.decorators.isEmpty then decMembers fuel c env cls rest k
      else do
        let curSym := 8700000 + mm.node.id
        let envI : Env := (curSym, Sh.val) :: env
        let initE ← match mm.kind with
          | .field => pure undefV
          | _ => if cls.isLocal then installedMember c env cls mm else pure (refV (intLit (mm.fnIdx : Int)))
        let access := libApp3 "js.classes.decoratorAccess" (boolLit (mm.kind != .setter))
          (boolLit (mm.kind == .setter || mm.kind == .field)) (← heapVar envI)
        let envA : Env := (heapSym, Sh.heap) :: (9900000 + mm.node.id, Sh.val) :: envI
        let body ← decSeq fuel c envA cls (some mm) curSym mm.decorators.reverse
          (fun envM => decMembers fuel c envM cls rest k)
        return .letE initE (.case access [body])
  termination_by structural fuel

/-- The legacy helper uses the constructor itself for a static member, and
its prototype for an instance member. Looking it up again under each binder
preserves the local class's identity as the heap and stack grow. -/
def legacyMemberTarget (c : Ctx) (env : Env) (cls : JsClasses.ClassInfo) (m : JsClasses.Member) : TM Expr :=
  if m.isStatic then classValue c env cls else classProto c env cls

/-- Apply the evaluated decorators bottom-up. Each sees the mutable result
of its predecessor. A falsy return leaves that descriptor in place, including
its mutations. The class receives just one final defineProperty operation. -/
private def legacyMemberSeq (c : Ctx) (cls : JsClasses.ClassInfo) (m : JsClasses.Member)
    (descSym : Nat) (k : Cont) (env : Env) : List (Nat × Nat) → TM Expr
  | [] => do
    let desc ← slotE env descSym m.node.id
    let h ← heapVar env
    let raw := libAppN "js.classes.installDescriptor" [← classTarget c env cls m.isStatic,
      (JsClasses.strKey m.key).run, desc, boolLit (m.kind == .getter || m.kind == .setter), h]
    -- A field's initial descriptor is undefined, even for a static field
    -- initialized immediately before decoration. Nothing is installed unless
    -- a decorator returned a truthy result.
    let done := Expr.ite (libApp1 "js.lib.truthyVal" desc) raw (.con JsHeap.resId [] 0 [undefV, h])
    checkThenRes c env done m.node.id k
  | (sym, node) :: rest => do
    let fn ← slotE env sym node
    let desc ← slotE env descSym node
    let target ← legacyMemberTarget c env cls m
    let args := [target, strV (strLitE (utf16Units m.dname)), desc].foldl (libApp2 "js.lib.push") emptyArr
    let h ← heapVar env
    let apply := libApp4 "js.host.applyH" fn undefV args h
    let raw := Expr.ite (libApp1 "js.lib.truthyVal" fn) apply (.con JsHeap.resId [] 0 [undefV, h])
    checkThenRes c env raw node fun after => do
      let kept := Expr.ite (libApp1 "js.lib.truthyVal" (.var 0)) (.var 0) (← slotE after descSym node)
      let promoted := libApp2 "js.heap.promoteDeep" kept (← heapVar after)
      let more ← legacyMemberSeq c cls m descSym k ((heapSym, Sh.heap) :: (descSym, Sh.val) :: after) rest
      return .case promoted [more]

/-- One emitted legacy member application. The caller has already evaluated
the decorator expressions left-to-right. Parameter wrappers and metadata run
after the original descriptor has been fetched, before user decorators. A
getter/setter pair shares one descriptor and is scheduled exactly once. -/
def legacyMemberK (c : Ctx) (env : Env) (cls : JsClasses.ClassInfo) (m : JsClasses.Member)
    (decorators : List (Nat × Nat)) (before : Env → Expr → Cont → TM Expr) (k : Cont) : TM Expr := do
  if c.pure then refuse "js.refused.callback-effect" m.node.id
  if m.kind == .block || JsClasses.hasKid c.t m.node.id "PrivateIdentifier" ||
      JsClasses.hasKid c.t m.node.id "ComputedPropertyName" then
    refuse "js.refused.decorator-key" m.node.id
  markHeap
  markThrows
  if !decorators.isEmpty then markHost
  let descSym := 8700000 + m.node.id
  let h ← heapVar env
  let target ← classTarget c env cls m.isStatic
  let initial := if m.kind == .field then Expr.con JsHeap.resId [] 0 [undefV, h] else
    libApp3 "js.classes.descriptorObject" target (JsClasses.strKey m.key).run h
  let envD := (heapSym, Sh.heap) :: (descSym, Sh.val) :: env
  let body ← before envD (← slotE envD descSym m.node.id) fun e =>
    legacyMemberSeq c cls m descSym k e decorators.reverse
  return .case initial [body]

/-- The compiler's serializer decides which runtime value survives erasure.
A missing witness is not evidence for Object or for an absent host hook. -/
private def metadataArg (c : Ctx) (env : Env) (node : Nat) (r : MetadataRec) : TM Expr := do
  let vs ← r.values.mapM fun v => do
    match v with
    | .builtin name => pure (hostfnV (strLitE (utf16Units name)))
    | .classRef id =>
      let some cls := c.cls.byNode? id | refuse "js.refused.decorator-metadata-type" node
      if !cls.usable then refuse "js.refused.decorator-metadata-type" node
      classValue c env cls
    | .undef => pure undefV
    | .unsupported => refuse "js.refused.decorator-metadata-type" node
  if r.key == "design:paramtypes" then return vs.foldl (libApp2 "js.lib.push") emptyArr
  let [v] := vs | refuse "js.refused.decorator-metadata" node
  return v

private def reflectE := hostfnV (strLitE (asciiUnits "Reflect"))

private def helperCallable (v h : Expr) : Expr :=
  libApp2 "js.lib.bytesEq" (libApp2 "js.heap.typeOfH" v h) (strLitE (asciiUnits "function"))

/-- __decorate first snapshots the descriptor, then checks for delegation. -/
private def legacyProbe (c : Ctx) (node : Nat) (env : Env) (k : Cont) : TM Expr := do
  let probe := libApp3 "js.host.getH" reflectE (strLitE (asciiUnits "decorate")) (← heapVar env)
  checkThenRes c env probe node fun e => do
    -- Delegating the entire stack to an installed polyfill is a different
    -- operation. Never simulate the fallback when the host chose it.
    return .ite (helperCallable (.var 0) (← heapVar e))
      (.fail JsHeap.resTy "js.refused.reflect-decorate") (← k e)

/-- Evaluate __metadata helpers left-to-right. A successful typeof probe
does not stand in for the second property read performed by the method call.
Bind the result of each factory until the reverse application pass. -/
private def metadataFactories (c : Ctx) (node : Nat) (k : Cont) (env : Env) :
    List (MetadataRec × Nat) → TM Expr
  | [] => k env
  | (r, sym) :: rest => do
    let key := strLitE (asciiUnits "metadata")
    let probe := libApp3 "js.host.getH" reflectE key (← heapVar env)
    checkThenRes c env probe node fun e => do
      let hv ← heapVar e
      let args := [strV (strLitE (utf16Units r.key)), ← metadataArg c e node r].foldl (libApp2 "js.lib.push") emptyArr
      let call := libApp4 "js.host.methodH" reflectE key args hv
      let raw := Expr.ite (helperCallable (.var 0) hv) call (.con JsHeap.resId [] 0 [undefV, hv])
      checkThenRes c e raw node fun after =>
        metadataFactories c node k ((sym, Sh.val) :: after.tail) rest

/-- One already evaluated class decorator, synthetic metadata decorator or
parameter wrapper. __param calls its decorator even for a falsy value and
discards the result. __decorate skips falsy entries and retains falsy results. -/
private structure LegacyCall where
  sym : Nat
  node : Nat
  param : Option Nat := none

private def legacyCalls (c : Ctx) (cls : JsClasses.ClassInfo) (member : Option JsClasses.Member)
    (k : Cont) (env : Env) : List LegacyCall → TM Expr
  | [] => k env
  | d :: rest => do
    let fn ← slotE env d.sym d.node
    let target ← match member with
      | some m => legacyMemberTarget c env cls m
      | none => classValue c env cls
    let key := member.map (fun m => strV (strLitE (utf16Units m.dname))) |>.getD undefV
    let current ← match member with
      | some m => slotE env (8700000 + m.node.id) d.node
      | none => pure target
    let args := match d.param with
      | some i => [target, key, numV (f64 (JsClasses.f64Of i))]
      | none => if member.isSome then [target, key, current] else [target]
    let h ← heapVar env
    let call := libApp4 "js.host.applyH" fn undefV (args.foldl (libApp2 "js.lib.push") emptyArr) h
    let raw := if d.param.isSome then call else
      Expr.ite (libApp1 "js.lib.truthyVal" fn) call (.con JsHeap.resId [] 0 [undefV, h])
    checkThenRes c env raw d.node fun after => do
      let next ← legacyCalls c cls member k after rest
      if d.param.isSome then return next
      let prev ← match member with
        | some m => slotE after (8700000 + m.node.id) d.node
        | none => classValue c after cls
      let ok := boolOr (boolNot (libApp1 "js.lib.truthyVal" (.var 0))) (libApp2 "js.lib.seq" (.var 0) prev)
      return .ite ok next (.fail JsHeap.resTy "js.refused.decorator-result")

private def legacyParams (t : Tree) (f : NodeRec) : List (NodeRec × Nat) :=
  (runtimeParams t f).zipIdx.flatMap fun (p, i) => (JsClasses.decsOf t p).map (·, i)

/-- Legacy emit completes each member before evaluating the next member's
factories. Accessor pairs share one descriptor and the setter's parameters.
A setter parameter alone does not schedule an accessor group. -/
private def legacyGroupsK (c : Ctx) (cls : JsClasses.ClassInfo) (k : Cont) (env : Env) :
    List (Option JsClasses.Member) → TM Expr
  | [] => k env
  | member :: rest => do
    let t := c.t
    let owner := (member.map (·.node)).getD cls.node
    let regular := (member.map (·.decorators)).getD cls.decorators
    let params := match member with
      | none => cls.ctor.toList.flatMap (legacyParams t)
      | some m => match m.kind with
        | .getter | .setter =>
          if regular.isEmpty then [] else
            (cls.members.find? fun s => s.kind == .setter && s.key == m.key && s.isStatic == m.isStatic).toList.flatMap
              fun s => legacyParams t s.node
        | .method => legacyParams t m.node
        | _ => []
    if regular.isEmpty && params.isEmpty then return ← legacyGroupsK c cls k env rest
    let items ← (regular ++ params.map Prod.fst).mapM fun d => do
      let some x := (t.children d.id).find? (fun x => !x.kind.endsWith "Token") | refuse "js.refused.decorator" d.id
      return (x, 8600000 + x.id)
    let calls : List LegacyCall := (items.take regular.length).zipWith
      (fun item d => { sym := item.2, node := d.id }) regular
    let wrappers : List LegacyCall := (items.drop regular.length).zipWith
      (fun item p => { sym := item.2, node := p.1.id, param := some p.2 }) params
    let rows := t.metadata.getD owner.id []
    if t.decoratorMetadata && (member.isSome || cls.ctor.isSome) && rows.isEmpty then
      refuse "js.refused.decorator-metadata" owner.id
    let metas := rows.zipIdx.map fun (r, i) => (r, 9800000 + i)
    let synthetic : List LegacyCall := metas.map fun p => { sym := p.2, node := owner.id }
    let before := synthetic.reverse ++ wrappers.reverse
    markHeap
    markHost
    markThrows
    effList (fuelOf t) c env items fun e =>
      metadataFactories c owner.id (fun ready => do
        let done : Cont := fun after => legacyGroupsK c cls k after rest
        match member with
        | some m =>
          legacyMemberK c ready cls m (calls.map fun d => (d.sym, d.node))
            (fun e _ cont => legacyProbe c owner.id e fun p => legacyCalls c cls member cont p before) done
        | none => legacyProbe c owner.id ready fun p => legacyCalls c cls none done p (before ++ calls.reverse)) e metas

/-- Standard decorators receive a context. Legacy groups run after static
initialization in instance, static, then constructor order.

The decorator-application piece of a decorated class: evaluate every decorator expression in source order (the
class's, then the members'), apply the member decorators in source order and the class's bottom-up, as the class is
defined. The definition takes the heap and answers a `js.Res` (`undefined` on success). -/
def translateClassDec (c : Ctx) (cls : JsClasses.ClassInfo) : TM DefDecl := do
  let t := c.t
  let some legacy := t.legacyDecorators | refuse "js.refused.decorator-options" cls.node.id
  if let some reason := t.decoratorHelperRefusals.get? cls.node.id then refuse reason cls.node.id
  match cls.members.find? (fun m => !legacy && !cls.isLocal && m.isStatic && m.kind != .field && !m.decorators.isEmpty) with
  | some m => refuse "js.refused.decorator-static" m.node.id
  | none =>
  let decExprs : List NodeRec :=
    (cls.decorators ++ cls.members.flatMap (·.decorators)).filterMap fun d =>
      (t.children d.id).find? fun x => !x.kind.endsWith "Token" && x.kind != "AtToken"
  let env : Env := [(heapSym, Sh.heap), (0, Sh.val)] ++
    if cls.isLocal then [(classSym t cls, Sh.val), (0, Sh.val)] else []
  let atSite := if cls.isLocal then none else
    some (cls.node.file, if legacy then cls.node.stop - 1 else cls.node.start)
  let c' := { c with heap := true, isAsync := false, loops := [], catchT := none, retHook := none, pure := false, muts := assignedIn t cls.node.id, pieceKey := atSite }
  markHeap
  -- the emit's application grouping (static methods/accessors, instance methods/accessors, static fields, instance
  -- fields; source order within each group): the static-method group refuses above, the rest apply in this order
  let grouped : List JsClasses.Member :=
    (cls.members.filter fun m => m.isStatic && m.kind != .field) ++
    (cls.members.filter fun m => !m.isStatic && m.kind != .field) ++
    (cls.members.filter fun m => m.isStatic && m.kind == .field) ++
    (cls.members.filter fun m => !m.isStatic && m.kind == .field)
  let finishDec : Cont := fun e => do return .con JsHeap.resId [] 0 [undefV, ← heapVar e]
  let body ← bindClassCaps c' env cls (fun e =>
    bindCells c' e cls.node.id fun env0 =>
      if legacy then
        let ordered := (cls.members.filter (!·.isStatic)) ++ (cls.members.filter (·.isStatic))
        legacyGroupsK c' cls finishDec env0 (ordered.map some ++ [none])
      else
        effList (fuelOf t) c' env0 (decExprs.map fun x => (x, 8600000 + x.id)) fun env1 =>
          decMembers (fuelOf t) c' env1 cls grouped finishDec) true
  let tys := (if cls.isLocal then [valueTy] else []) ++ [JsHeap.heapTy]
  return { params := 0, ty := tyChain tys c.eff JsHeap.resTy, body := fnChain tys c.eff JsHeap.resTy body }

/-- The initialiser of a module cell, run while the starting heap is built: the cell takes the value of the declaration's
initialiser. The definition takes the heap and answers a `js.Res`. A host request at module level is made in the module's
evaluation (`js.mod.eval:<file>`, WG-6643); such a piece is left out of the starting heap (`js.heap.start`), which has no
host to answer. -/
def translateCellInitR (c : Ctx) (d : NodeRec) : Except Refusal (DefDecl × Flags) × Reads :=
  let t := c.t
  let m : TM Expr := do
    let some ci := c.cls.cellOf? d.id | refuse "js.refused.module-binding" d.id
    let env : Env := [(heapSym, Sh.heap), (0, Sh.val)]
    let c' := { c with heap := true, isAsync := false, loops := [], catchT := none, retHook := none, pure := false, muts := assignedIn t d.id false }
    markHeap
    -- An expression default owns an anonymous binding. Only the expression is a
    -- child of ExportAssignment, and its value is stored once at this offset.
    match d.kind, valueKids t d.id with
    | "VariableDeclaration", [_, ini] | "ExportAssignment", [ini] =>
      bindCells c' env ini.id fun env0 =>
        -- the initialiser is bound like a local `const`'s: a call of a function that threads the heap is sequenced
        let tmp := 8250000 + d.id
        bindValue (fuelOf t) c' env0 ini.id tmp (some .val) d.id fun env1 => do
          let ve ← slotE env1 tmp d.id
          let hv ← heapVar env1
          return libApp4 "js.heap.defineField" (refV (intLit (ci.idx : Int))) (strLitE (asciiUnits "v")) ve hv
    | "VariableDeclaration", [_] =>
      if ((t.node? d.parent).map (·.flags % 4)).getD 0 == 0 then
        -- `var x;`: instantiation defined the binding (`undefined`) before any evaluation ran, so the declaration
        -- statement is a no-op; defining the slot here would clobber an earlier assignment (`x = 5; var x;` is 5)
        do
          let hv ← heapVar env
          return .con JsHeap.resId [] 0 [undefV, hv]
      else
        -- a `let x;` runs at its declaration: the binding becomes `undefined`
        do
          let hv ← heapVar env
          return libApp4 "js.heap.defineField" (refV (intLit (ci.idx : Int))) (strLitE (asciiUnits "v")) undefV hv
    | "ExportAssignment", _ => refuse "js.refused.export-default-expression" d.id
    | _, _ => refuse "js.refused.uninitialized" d.id
  let (r, reads) := TM.runR m
  (match r with
   | .ok (body, fl) =>
     let tys := [JsHeap.heapTy]
     .ok ({ params := 0, ty := tyChain tys c.eff JsHeap.resTy, body := fnChain tys c.eff JsHeap.resTy body }, fl)
   | .error e => .error e, reads)

/-- A top-level statement, run while the starting heap is built, in module evaluation order (ECMA-262 16.2.1.6.4). -/
def translateModuleStmtR (c : Ctx) (s : NodeRec) : Except Refusal (DefDecl × Flags) × Reads :=
  let t := c.t
  let m : TM Expr := do
    let env : Env := [(heapSym, Sh.heap), (0, Sh.val)]
    let c' := { c with heap := true, isAsync := false, loops := [], catchT := none, retHook := none, pure := false, muts := assignedIn t s.id false }
    markHeap
    bindCells c' env s.id fun env0 => stmts (fuelOf t) c' env0 [s] (fun envE => finish c' envE undefV)
  let (r, reads) := TM.runR m
  (match r with
   | .ok (body, fl) =>
     let tys := [JsHeap.heapTy]
     .ok ({ params := 0, ty := tyChain tys c.eff JsHeap.resTy, body := fnChain tys c.eff JsHeap.resTy body }, fl)
   | .error e => .error e, reads)

def translateCellInit (c : Ctx) (d : NodeRec) : Except Refusal (DefDecl × Flags) := (translateCellInitR c d).1

def translateModuleStmt (c : Ctx) (s : NodeRec) : Except Refusal (DefDecl × Flags) := (translateModuleStmtR c s).1

/-- The kinds of top-level statement that run when the module is evaluated. -/
def moduleStmtKinds : List String :=
  ["ExpressionStatement", "IfStatement", "ForStatement", "ForOfStatement", "ForInStatement", "WhileStatement",
   "DoStatement", "Block", "TryStatement", "ThrowStatement", "SwitchStatement", "LabeledStatement"]

/-- Allocate the initial receiver, then return the receiver selected by
the constructor chain, including an explicit replacement object. -/
def translateClassCtor (c : Ctx) (cls : JsClasses.ClassInfo) : TM DefDecl := do
  let t := c.t
  let forwards := cls.super?.isSome && cls.ctor.isNone
  let params := (if cls.isLocal then [classSym t cls] else []) ++ [newTargetSym, forwardedArgsSym]
  let env0 : Env := params.foldl (fun (acc : Env) (s : Nat) => (s, Sh.val) :: (0, Sh.val) :: acc) []
  let env : Env := (heapSym, Sh.heap) :: (0, Sh.val) :: env0
  let c' := { c with heap := true }
  markHeap
  markThrows
  let nt ← slotE env newTargetSym cls.node.id
  let raw ← if forwards then do
      if !c.pure then markHost
      let base := libApp2 "js.heap.getPrototypeOf" (← classTarget c env cls true) (.var 0)
      let prepared : PreparedInvocation := ⟨base, .construct nt none (!c.pure),
        ← slotE env forwardedArgsSym cls.node.id, .var 0⟩
      pure prepared.general
    else if cls.super?.isSome then pure (libApp2 "js.heap.newCell" undefV (.var 0))
    else pure (libApp2 "js.classes.allocateReceiver" nt (.var 0))
  let body ← checkThenRes c' env raw cls.node.id fun allocated => do
    let envA : Env := (thisSymV, Sh.val) :: allocated.tail
    bindClassCaps c' envA cls fun e =>
      bindCells c' e cls.node.id fun envA' => initChainK (fuelOf t) c' envA' cls cls.node.id fun envB => do
        let thisE ← slotE envB thisSymV cls.node.id
        let hv ← heapVar envB
        return .con JsHeap.resId [] 0 [thisE, hv]
  let tys := (params.map fun _ => valueTy) ++ [JsHeap.heapTy]
  return { params := 0, ty := tyChain tys c.eff JsHeap.resTy, body := fnChain tys c.eff JsHeap.resTy body }


/-- The symbol under which the captured values of a closure (an array) are bound in its definition. -/
def closureEnvSym : Nat := 9200000

/-- The definition of a closure, lifted: its captured values (an array), receiver, parameters, then the heap; it answers a
`js.Res`. A captured variable that is assigned is a cell (`Sh.cell`), shared with the function that made it. -/
def translateClosure (c : Ctx) (f : NodeRec) : TM DefDecl := do
  let t := c.t
  let kids := t.children f.id
  if kids.any (·.kind == "AsteriskToken") then refuse "js.refused.generator" f.id
  let isAsync := kids.any (·.kind == "AsyncKeyword")
  let params := runtimeParams t f
  if params.dropLast.any (isRestParam t) then refuse "js.refused.rest-parameter" f.id
  let psyms0 ← params.mapM fun p => if isRestParam t p then restSym t p else paramSym t p
  -- Ordinary methods and functions bind the call-site receiver. An arrow
  -- ignores it and instead reads lexical this out of its capture array.
  let psyms := closureEnvSym :: (if f.kind == "ArrowFunction" then 0 else thisSymV) :: psyms0
  let env0 : Env := psyms.foldl (fun (acc : Env) (s : Nat) => (s, Sh.val) :: (0, Sh.val) :: acc) []
  let env : Env := (heapSym, Sh.heap) :: (0, Sh.val) :: env0
  let c' := { c with heap := true, isAsync := isAsync, loops := [], catchT := none, retHook := none, pure := false, muts := assignedIn t f.id false }
  markHeap
  let caps := capsOf t f
  -- the captured values are read from the array, in the order the closure was made with
  let rec bindCaps (fuel : Nat) (envP : Env) (cs : List Nat) (idx : Nat) (k : Env → TM Expr) : TM Expr :=
    match fuel, cs with
    | 0, _ => refuse "js.refused.depth" f.id
    | _, [] => k envP
    | fuel + 1, s :: rest => do
      let some (ei, _) := lookupVar envP closureEnvSym | refuse "js.refused.internal-slot" f.id
      let sh := if c.boxed.contains s then Sh.cell else Sh.val
      let body ← bindCaps fuel ((s, sh) :: envP) rest (idx + 1) k
      return .letE (libApp2 "js.lib.idxGet" (.var ei) (numV (f64 (JsClasses.f64Of idx)))) body
  let bodyNode := (valueKids t f.id).filter fun x => x.kind != "Parameter" && !x.kind.endsWith "Token" && x.kind != "AsyncKeyword"
  let run (envP : Env) : TM Expr :=
    match kids.find? (·.kind == "Block") with
    | some b => hoistVars c' envP (activationVars c' b psyms) fun envH =>
      stmts (fuelOf t) c' envH (t.children b.id) (fun envE => finish c' envE undefV)
    | none =>
      match bodyNode with
      | [b] => effVal (fuelOf t) c' envP b.id fun env1 ev => finish c' env1 ev
      | _ => refuse "js.refused.closure-shape" f.id
  let body ← bindCaps (caps.length + 1) env caps 0 fun envC =>
    bindCells c' envC f.id fun envD =>
      prologue (fuelOf t) c' envD params fun envP => boxParameters c' envP params run
  let body := finishActivation c' body
  let domTys : List Ty := valueTy :: valueTy :: params.map fun p => if isRestParam t p then .array valueTy else valueTy
  let tys := domTys ++ [JsHeap.heapTy]
  return { params := 0, ty := tyChain tys c.eff JsHeap.resTy, body := fnChain tys c.eff JsHeap.resTy body }

/-- Whether a function takes an object and answers an object: the answer may be (part of) the argument, so it keeps its
identity only if the function threads the heap. -/
def needsHeapPassThrough (t : Tree) (id : Nat) : Bool :=
  (descendants t id).any (fun p => p.kind == "Parameter" && t.mayBeObject p) &&
  (descendants t id).any fun n =>
    n.kind == "ReturnStatement" && (match t.children n.id with | e :: _ => t.mayBeObject e | [] => false)

/-- Whether a function body makes a closure or calls a function value: it threads the heap. -/
def needsHeapClosure (c : Ctx) (id : Nat) : Bool :=
  (descendants c.t id).any fun n =>
    (isClosureT c.t n && !inlineCb c n) || (funRefDecl c n).isSome ||
    (n.kind == "CallExpression" &&
      (match c.t.children n.id with
       | callee :: _ =>
         callee.kind == "PropertyAccessExpression" &&
           (match c.t.children callee.id with
            | [o, m] => ["slice", "concat"].contains (c.t.nameOf m) && recvIsArray c o
            | _ => false)
       | [] => false)) ||
    (n.kind == "CallExpression" &&
      (match c.t.children n.id with
       | callee :: _ => (callee.kind == "Identifier" && callee.sym != 0 && !knownCallee c callee &&
           ((declOf c callee).isNone || (declOf c callee).any (·.kind == "VariableDeclaration"))) ||
           (valueCallee? c.t callee).isSome || needsCalleeRef c.t n callee
       | [] => false))
/-- Whether a function body writes a property in a way the value model does not carry: an element write, a compound
property write, or a write through a nested object (`a[k] = v`, `o.n += 1`, `a.b.c = v`). Such a function threads the heap. -/
def needsHeapSyntax (t : Tree) (id : Nat) : Bool :=
  (descendants t id).any fun n =>
    match n.kind with
    | "CallExpression" => protocolCall t n || freshRegexHeapCall t n
    | "Identifier" => (realmName? t n).isSome || JsHost.globalObject t n
    | "RegularExpressionLiteral" => true
    -- Callable objects and symbols are heap references. A type annotation
    -- cannot establish the runtime tag, nor an array's prototype chain.
    | "TypeOfExpression" => true
    | "PropertyAccessExpression" | "ElementAccessExpression" =>
      (t.children n.id).head?.any (objectParameter t)
    | "BinaryExpression" =>
      match t.children n.id with
      | [l, op, r] =>
        op.kind == "InKeyword" || (op.kind == "InstanceOfKeyword" && (!isAmbient t r || ambientNamed t r ["Array", "Set", "Map", "WeakSet", "WeakMap", "Object", "Function"])) ||
        assignOps.contains op.kind &&
          -- an assignment to a property that is used as a value is sequenced with the heap
          ((l.kind == "PropertyAccessExpression" && (t.node? n.parent).any (·.kind != "ExpressionStatement")) ||
          l.kind == "ElementAccessExpression" ||
            (l.kind == "PropertyAccessExpression" &&
              (op.kind != "EqualsToken" || (match t.children l.id with | o :: _ => o.kind != "Identifier" | [] => true))))
      | _ => false
    | "ForInStatement" => true
    | "DeleteExpression" => true
    -- `o.k++` changes a property of an object in place
    | "PostfixUnaryExpression" | "PrefixUnaryExpression" =>
      (incKind t n).isSome &&
        (match valueKids t n.id with
         | [x] => x.kind == "PropertyAccessExpression" || x.kind == "ElementAccessExpression"
         | _ => false)
    | _ => false

/-- Whether a function body observes the identity of objects: a strict comparison of two operands the checker types as
possibly objects (`a === b`, `a !== b`), or `Object.is`. Such a function threads the heap, so that two references are the
same object exactly when they are the same heap object. -/
def needsHeapIdentity (t : Tree) (id : Nat) : Bool :=
  (descendants t id).any fun n =>
    match n.kind with
    | "BinaryExpression" =>
      match t.children n.id with
      | [l, op, r] =>
        (op.kind == "EqualsEqualsEqualsToken" || op.kind == "ExclamationEqualsEqualsToken") && t.mayBeObject l && t.mayBeObject r
      | _ => false
    | "CallExpression" =>
      match t.children n.id with
      | c :: _ =>
        c.kind == "PropertyAccessExpression" &&
          (match t.children c.id with
           | [o, m] => o.kind == "Identifier" && t.symName o.sym == "Object" && t.symName m.sym == "is"
           | _ => false)
      | [] => false
    | _ => false

/-- Whether an identifier node names an object (the checker types it as possibly one). -/
def objectName (t : Tree) (n : NodeRec) : Bool := n.kind == "Identifier" && t.mayBeObject n

/-- Whether a function body changes an object in place (`push`, a property or element write) that another name can see:
the object is a parameter (the caller holds it), or some object-typed name is copied to another binding, stored into a
literal, or passed to a call. A mutation observable through another name needs identity, so the function threads the heap. -/
def needsHeapAlias (t : Tree) (id : Nat) : Bool :=
  let roots := (mutatedInPlace t id).filter fun r => t.mayBeObject r
  if roots.isEmpty then false
  else
    let params := (descendants t id).filter fun n => n.kind == "Parameter"
    let isParam := roots.any fun r => params.any fun p =>
      match t.children p.id with | nm :: _ => nm.kind == "Identifier" && nm.sym == r.sym | [] => false
    isParam || (descendants t id).any fun n =>
      let ks := t.children n.id
      match n.kind with
      | "VariableDeclaration" => (match ks with | [_, i] => objectName t i | _ => false)
      | "BinaryExpression" => (match ks with | [_, op, r] => op.kind == "EqualsToken" && objectName t r | _ => false)
      | "CallExpression" | "NewExpression" => (ks.drop 1).any (objectName t)
      | "ArrayLiteralExpression" => ks.any (objectName t)
      | "PropertyAssignment" => (match ks with | [_, v] => objectName t v | _ => false)
      | "ShorthandPropertyAssignment" => true
      | _ => false

/-- Whether a function body uses the iteration protocol: a `yield`, a call of an iterator's method, a `for...of`, a spread or an
array destructuring of an iterable, or the well-known symbol `Symbol.iterator`. Such a function threads the heap. -/
def needsHeapIter (c : Ctx) (id : Nat) : Bool :=
  (descendants c.t id).any fun n =>
    match n.kind with
    | "YieldExpression" => true
    | "CallExpression" =>
      match c.t.children n.id with
      | callee :: _ =>
        callee.kind == "PropertyAccessExpression" &&
          (match c.t.children callee.id with
           | [o, m] => iterMethodNames.contains (c.t.nameOf m) && iterTyped c.t o
           | _ => false)
      | [] => false
    | "ForOfStatement" => (match valueKids c.t n.id with
      | [init, it, _] => protoIterable c.t it || (descendants c.t init.id).any fun x =>
          x.kind == "ArrayBindingPattern" || x.kind == "ObjectBindingPattern"
      | _ => false)
    | "SpreadElement" => (match valueKids c.t n.id with
      | [e] => protoIterable c.t e || (c.t.node? n.parent).any (·.kind == "ArrayLiteralExpression")
      | _ => false)
    | "VariableDeclaration" =>
      (match valueKids c.t n.id with | [p, ini] => p.kind == "ArrayBindingPattern" && protoIterable c.t ini | _ => false)
    | "PropertyAccessExpression" =>
      (match c.t.children n.id with
       | [o, m] => isSymbolIdent c [] o && c.t.nameOf m == "iterator"
       | _ => false)
    | _ => false

/-- Whether a function body mutates an array in place (`push`, `pop`, `shift`,
`unshift`): such a function threads the heap, where the array has an identity. -/
def needsHeapPop (c : Ctx) (id : Nat) : Bool :=
  (descendants c.t id).any fun n =>
    n.kind == "CallExpression" &&
      (match c.t.children n.id with
       | callee :: _ =>
         callee.kind == "PropertyAccessExpression" &&
           (match c.t.children callee.id with
            | [o, m] => ["push", "pop", "shift", "unshift"].contains (c.t.nameOf m) && recvIsArray c o
            | _ => false)
       | [] => false)

/-- Whether a function body calls `Object.keys`, `Object.values`, `Object.entries` or `Object.freeze`: they read or change an
object on the heap. -/
def needsHeapObjKeys (t : Tree) (id : Nat) : Bool :=
  (descendants t id).any fun n =>
    n.kind == "CallExpression" && (match t.children n.id with
      | callee :: _ => callee.kind == "PropertyAccessExpression" && (match t.children callee.id with
          | [o, m] => o.kind == "Identifier" && t.symName o.sym == "Object" &&
              (["keys", "values", "entries"] ++ objEffNames).contains (t.nameOf m)
          | _ => false)
      | [] => false)

/-- Whether a function body uses a proxy, `Reflect`, an array buffer or a typed array (WG-6642): they live on the heap. -/
def needsHeapBuiltin (t : Tree) (id : Nat) : Bool :=
  (descendants t id).any fun n => arrayFromCall t n || builtinNewAny t n || builtinCallAny t n || instanceOfBuffer t n

/-- Whether a function body calls `JSON.stringify` or `JSON.parse`: they read and allocate objects of the heap. -/
def needsHeapJson (c : Ctx) (id : Nat) : Bool := (descendants c.t id).any (jsonCallAny c)

/-- Whether a function body calls `Promise.resolve` (which reads the `then` of an object on the heap) or
`Promise.reject`: such a call is sequenced through `callExpr` with the heap threaded. -/
def needsHeapPromise (t : Tree) (id : Nat) : Bool :=
  (descendants t id).any (fun n => n.kind == "AwaitExpression" || isPromiseNew t [] n || isPromiseResolve t [] n || isPromiseReject t [] n || isPromiseAll t [] n)

/-- Whether a function body builds an object literal with a function-valued member (a function value, a method or an
accessor): such a literal lives on the heap, with its functions as heap closures. -/
def needsHeapLitFn (t : Tree) (id : Nat) : Bool :=
  (descendants t id).any fun n =>
    n.kind == "ObjectLiteralExpression" && (t.children n.id).any fun m =>
      m.kind == "MethodDeclaration" || m.kind == "GetAccessor" || m.kind == "SetAccessor" ||
      (m.kind == "PropertyAssignment" && ((valueKids t m.id).getLast?.any fun v => isClosureT t v))

/-- Whether a function body calls a method a program interface declares: the property's function value is
applied through the invoker on the heap object, so the function threads the heap. -/
def needsHeapIface (c : Ctx) (id : Nat) : Bool :=
  (descendants c.t id).any fun n =>
    n.kind == "CallExpression" &&
      (match valueKids c.t n.id with
       | callee :: _ =>
         callee.kind == "PropertyAccessExpression" &&
           (match c.t.children callee.id with
            | [o, m] => ifaceMethod c o (c.t.nameOf m)
            | _ => false)
       | [] => false)

/-- Whether a function declaration, method or expression is a generator (`function*`, `*name() {}`). -/
def isGeneratorFn (t : Tree) (f : NodeRec) : Bool := (t.children f.id).any (·.kind == "AsteriskToken")

/-- Escaping declarations can be called through any alias with values that
disagree with their erased annotations. Keep the actual references on the
heap across that boundary, including rest and constructor results. -/
def translateFnR (c : Ctx) (f : NodeRec) : Except Refusal (DefDecl × Flags) × Reads :=
  (translateFnBody { c with heap := c.heap || (c.cls.functionIndex? f.id).isSome || declarationReceiver c.t f || isGeneratorFn c.t f || needsHeapIter c f.id || needsHeapSyntax c.t f.id || needsHeapIdentity c.t f.id || needsHeapAlias c.t f.id || needsHeapClosure c f.id || needsHeapPassThrough c.t f.id || touchesClasses c f.id || needsHeapCollection c f.id || namesCell c f.id || needsHeapPop c f.id || needsHeapLitFn c.t f.id || needsHeapObjKeys c.t f.id || needsHeapJson c f.id || needsHeapPromise c.t f.id || needsHeapBuiltin c.t f.id || needsHeapHostCallback c f.id || needsHeapIface c f.id } f none).runR

def translateFn (c : Ctx) (f : NodeRec) : Except Refusal (DefDecl × Flags) := (translateFnR c f).1

/-- The definition of a module constant: the value of its initializer. -/
def translateConst (c : Ctx) (d : NodeRec) : Except Refusal (DefDecl × Sh × Flags) :=
  let m : TM (DefDecl × Sh) := do
    match valueKids c.t d.id with
    | [nm, ini] =>
      if nm.kind != "Identifier" then refuse "js.refused.destructuring" d.id
      else
        let (e, sh) ← expr (fuelOf c.t) c [] ini.id
        pure ({ params := 0, ty := sh.ty, body := e }, sh)
    | _ => refuse "js.refused.uninitialized" d.id
  match TM.runE m with
  | .ok ((df, sh), fl) =>
    -- A reference to a constant definition re-evaluates its body.
    -- Even a pure allocation must run once at module initialization.
    -- Only replay proven primitive values. All other declarations take
    -- the ordinary cell and initializer path in JsCensus.moduleCellDecls.
    let repeatable := match sh, df.body with
      | .num, _ | .bool, _ | .str, _ => true
      | .val, .con ty _ tag _ => ty == valueId && (tag < 5 || tag == 14)
      | _, _ => false
    if fl.throws || fl.host || fl.heap || !repeatable then
      .error { name := "js.refused.module-effect", node := d.id }
    else .ok (df, sh, fl)
  | .error e => .error e

/-- The number of kernel parameters of a function declaration. -/
def arityOf (t : Tree) (f : NodeRec) : Nat :=
  let n := paramCount t f
  if n == 0 then 1 else n

/-- The key of a named function: `<file>:<name>`, or `<file>:<namespace>.<name>` for a member of a namespace. -/
def fnKey? (t : Tree) (f : NodeRec) : Option String :=
  match t.node? f.parent, t.nameSym? f.id with
  | some p, some s =>
    if p.kind == "SourceFile" then some (t.fileName f.file ++ ":" ++ t.symName s)
    else if p.kind == "ModuleBlock" then
      match t.node? p.parent with
      | some md =>
        match t.nameSym? md.id, t.node? md.parent with
        | some ms, some top => if top.kind == "SourceFile" then some (t.fileName f.file ++ ":" ++ t.symName ms ++ "." ++ t.symName s) else none
        | _, _ => none
      | none => none
    else none
  | _, _ => none

/-- The library: every definition the translated code may name, with the host-lifted copies of the built-ins that call a
function value (WG-6643). -/
def libraryDefs : List (DefId × DefDecl) :=
  let base := JsLib.defs ++ JsLibStd.defs ++ JsCompare.defs ++ JsStrings.defs ++ JsArrays.defs ++ JsHeap.defs ++ JsForIn.defs ++ JsJson.defs ++ JsDate.defs ++ JsDelete.defs ++ JsCollections.defs ++ JsRealmDispatch.defs ++ JsDescriptors.defs ++ JsSymbols.defs ++ JsIter.defs ++ JsClasses.libDefs ++ JsPromise.defs ++ JsRegex.defs ++ JsUri.defs ++ JsExotic.defs ++ JsHost.defs
  base ++ JsHost.liftHost base JsHost.hofSeeds

/-- A program over the library and the given definitions. -/
def program (defs : List (DefId × DefDecl)) : Program :=
  let m : Std.HashMap DefId DefDecl := (libraryDefs ++ defs).foldl (fun (acc : Std.HashMap DefId DefDecl) (p : DefId × DefDecl) => acc.insert p.1 p.2) {}
  { type? := fun ty => if ty == valueId then some valueDecl else if ty == propId then some propDecl
      else ((JsHeap.types ++ JsRegex.types).find? (·.1 == ty)).map (·.2)
    eff? := fun e => if e == hostEff then some ⟨valueTy, valueTy⟩ else none
    def? := fun d => m.get? d }

/-- Whether a definition's body has exactly its declared type under the program (the kernel's own checker). -/
def typeChecks (P : Program) (d : DefDecl) : Bool :=
  match Noema.Check.infer P [] [] d.body with
  | .ok τ => Ty.beq τ d.ty
  | .error _ => false

end TypeScriptPlugin.JsTranslate

-- Every library definition has its declared type under the library program (WG-6625). A `case` on a `js.Value` with
-- fewer alternatives than constructors, a wrong argument type or a missing definition makes a definition untyped, so
-- the plugin does not build.
#guard ((TypeScriptPlugin.JsLib.defs ++ TypeScriptPlugin.JsLibStd.defs ++ TypeScriptPlugin.JsCompare.defs ++
    TypeScriptPlugin.JsRegex.defs ++
    TypeScriptPlugin.JsStrings.defs ++ TypeScriptPlugin.JsArrays.defs ++ TypeScriptPlugin.JsHeap.defs ++ TypeScriptPlugin.JsForIn.defs ++ TypeScriptPlugin.JsJson.defs ++ TypeScriptPlugin.JsDate.defs ++ TypeScriptPlugin.JsDelete.defs ++ TypeScriptPlugin.JsCollections.defs ++ TypeScriptPlugin.JsRealmDispatch.defs ++ TypeScriptPlugin.JsDescriptors.defs ++ TypeScriptPlugin.JsSymbols.defs ++ TypeScriptPlugin.JsIter.defs ++ TypeScriptPlugin.JsPromise.defs ++ TypeScriptPlugin.JsUri.defs ++ TypeScriptPlugin.JsExotic.defs ++ TypeScriptPlugin.JsHost.defs ++
      TypeScriptPlugin.JsHost.liftHost TypeScriptPlugin.JsTranslate.libraryDefs TypeScriptPlugin.JsHost.hofSeeds).filter
      fun p => if TypeScriptPlugin.JsTranslate.typeChecks (TypeScriptPlugin.JsTranslate.program []) p.2 then false else
        dbg_trace "ill-typed {p.1} {reprStr (Noema.Check.infer (TypeScriptPlugin.JsTranslate.program []) [] [] p.2.body)}"
        true).isEmpty


-- Every regex method mapping is well-typed (WG-6632). The call sites in `expr` emit these kernel definitions with these
-- arguments; the round-4 split mapping called the engine's array-valued `js.regex.split` where a `js.Value` is declared,
-- which the translator then refused as ill-typed at every call site. A mapping whose sample call does not have the
-- result type it is declared to have fails the build here.
namespace TypeScriptPlugin.JsTranslate

open Noema TypeScriptPlugin.JsLib

/-- One sample call of each regex method mapping, with the type it must have. -/
def regexSamples : List (String × Expr × Ty) :=
  let s := strLitE (asciiUnits ",")
  let node := match JsRegex.parseLiteral [47, 44, 47] with
    | .ok r => r.node.encode
    | .error _ => .lit (.bool false)
  let flag := boolLit false
  [ ("test", libAppN "js.regex.test" [s, node, flag], .bool),
    ("search", libAppN "js.regex.search" [s, node, flag], .int),
    ("replaceTpl", libAppN "js.regex.replaceTpl" [s, node, flag, flag, JsRegex.encodeTemplate []], .bytes),
    ("replaceFn", libAppN "js.regex.replaceFn" [s, node, flag, flag,
      (JsBuild.fnB JsLib.valueTy [] JsLib.valueTy fun x _ => x).run], .bytes),
    ("matchAll", libAppN "js.regex.matchAll" [s, node, flag], JsLib.valueTy),
    ("exec", libAppN "js.regex.exec" [s, node, flag, intLit 0, JsHeap.startDef.body], JsHeap.resTy),
    ("splitCaptures", libAppN "js.regex.split" [s, node, intLit 0], .array JsLib.valueTy),
    ("split", libAppN "js.lib.regex.split" [s, node], JsLib.valueTy) ]

end TypeScriptPlugin.JsTranslate

#guard TypeScriptPlugin.JsTranslate.regexSamples.all fun p =>
  match Noema.Check.infer (TypeScriptPlugin.JsTranslate.program []) [] [] p.2.1 with
  | .ok τ => Noema.Ty.beq τ p.2.2
  | .error _ => false
