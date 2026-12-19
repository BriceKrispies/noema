import Std.Data.HashMap
/-!
# Datalog over the query index: syntax and parser

The language of `docs/design/query-datalog.md`. Pure; the parser reads text into a `Program` or says where it stopped.
-/
namespace Noema.Query.Datalog

/-- A value: every relation holds tuples of these. -/
inductive Val where
  | str (s : String)
  | nat (n : Nat)
  deriving BEq, Hashable, Repr, Inhabited

/-- Numbers before strings; each kind in its own order. -/
def Val.cmp : Val → Val → Ordering
  | .nat a, .nat b => compare a b
  | .str a, .str b => compare a b
  | .nat _, .str _ => .lt
  | .str _, .nat _ => .gt

def Val.show : Val → String
  | .str s => s
  | .nat n => toString n

inductive Term where
  | var (name : String)
  | val (v : Val)
  deriving BEq, Repr, Inhabited

/-- A number expression: a term, or a sum or difference (`-` stops at zero). -/
inductive Expr where
  | term (t : Term)
  | add (a b : Expr)
  | sub (a b : Expr)
  deriving BEq, Repr, Inhabited

structure Atom where
  pred : String
  args : List Term
  deriving BEq, Repr, Inhabited

inductive Cmp where
  | eq | ne | lt | le | gt | ge
  deriving BEq, Repr, Inhabited

inductive AggOp where
  | count | sum | min | max
  deriving BEq, Repr, Inhabited

/-- A literal that is not an aggregate: what an aggregate's body holds. -/
inductive Simple where
  | pos (a : Atom)
  | neg (a : Atom)
  | cmp (op : Cmp) (l r : Expr)
  deriving BEq, Repr, Inhabited

inductive Lit where
  | simple (s : Simple)
  /-- `res = op vars : body` -/
  | agg (res : String) (op : AggOp) (vars : List String) (body : List Simple)
  deriving BEq, Repr, Inhabited

structure Rule where
  head : Atom
  body : List Lit
  /-- the line it starts on, for messages -/
  line : Nat
  deriving BEq, Repr, Inhabited

structure Query where
  atom : Atom
  /-- variable and descending -/
  order : List (String × Bool)
  limit : Option Nat
  line : Nat
  deriving BEq, Repr, Inhabited

structure Program where
  rules : List Rule := []
  queries : List Query := []
  deriving BEq, Repr, Inhabited

/-! ## Lexer -/

inductive Token where
  | ident (s : String)
  | var (s : String)
  | str (s : String)
  | nat (n : Nat)
  | sym (s : String)
  deriving BEq, Repr, Inhabited

def Token.show : Token → String
  | .ident s => s
  | .var s => s
  | .str s => "\"" ++ s ++ "\""
  | .nat n => toString n
  | .sym s => s

private def isIdChar (c : Char) : Bool := c.isAlphanum || c == '_'

/-- The tokens of a program, each with its line. -/
def lex (text : String) : Except String (Array (Token × Nat)) := Id.run do
  let cs := text.toList.toArray
  let mut out : Array (Token × Nat) := #[]
  let mut i := 0
  let mut line := 1
  for _ in [0:cs.size + 1] do
    if i ≥ cs.size then break
    let c := cs[i]?.getD ' '
    let nx := cs[i + 1]?.getD ' '
    if c == '\n' then
      line := line + 1; i := i + 1
    else if c.isWhitespace then
      i := i + 1
    else if c == '%' then
      while i < cs.size && cs[i]?.getD '\n' != '\n' do i := i + 1
    else if c == '"' then
      let mut s := ""
      let mut j := i + 1
      let mut closed := false
      while j < cs.size do
        let d := cs[j]?.getD '"'
        if d == '"' then closed := true; break
        if d == '\n' then break
        if d == '\\' then
          let e := cs[j + 1]?.getD ' '
          s := s.push (match e with | 'n' => '\n' | 't' => '\t' | x => x)
          j := j + 2
        else
          s := s.push d; j := j + 1
      if !closed then return .error s!"line {line}: unterminated string"
      out := out.push (.str s, line); i := j + 1
    else if c.isDigit then
      let mut n := 0
      let mut j := i
      while j < cs.size && (cs[j]?.getD 'x').isDigit do
        n := n * 10 + ((cs[j]?.getD '0').toNat - '0'.toNat); j := j + 1
      out := out.push (.nat n, line); i := j
    else if c.isAlpha || c == '_' then
      let mut s := ""
      let mut j := i
      while j < cs.size && isIdChar (cs[j]?.getD ' ') do
        s := s.push (cs[j]?.getD ' '); j := j + 1
      out := out.push (if c.isUpper || c == '_' then .var s else .ident s, line); i := j
    else
      let two := String.ofList [c, nx]
      if [":-", "!=", "<=", ">="].contains two then
        out := out.push (.sym two, line); i := i + 2
      else if "(),.!=<>+-:?".toList.contains c then
        out := out.push (.sym (String.ofList [c]), line); i := i + 1
      else return .error s!"line {line}: unexpected character `{c}`"
  return .ok out

/-! ## Parser -/

abbrev P := StateT Nat (Except String)

structure Src where
  toks : Array (Token × Nat)

def Src.peek (s : Src) (i : Nat) : Option Token := (s.toks[i]?).map (·.1)
def Src.lineAt (s : Src) (i : Nat) : Nat := (s.toks[i]?).map (·.2) |>.getD ((s.toks.back?.map (·.2)).getD 1)

def fail {α} (s : Src) (msg : String) : P α := do
  let i ← get
  let at_ := match s.peek i with | some t => s!"at `{t.show}`" | none => "at the end"
  throw s!"line {s.lineAt i}: {msg} {at_}"

def next (s : Src) : P (Option Token) := do
  let i ← get
  let t := s.peek i
  if t.isSome then set (i + 1)
  return t

def isSym (s : Src) (x : String) : P Bool := do
  return s.peek (← get) == some (.sym x)

def expect (s : Src) (x : String) : P Unit := do
  if ← isSym s x then set ((← get) + 1) else fail s s!"expected `{x}`"

def term (s : Src) : P Term := do
  match ← next s with
  | some (.var v) => return .var v
  | some (.str x) => return .val (.str x)
  | some (.nat n) => return .val (.nat n)
  | _ => set ((← get) - 1); fail s "expected a term"

def args (s : Src) : P (List Term) := do
  expect s "("
  if ← isSym s ")" then set ((← get) + 1); return []
  let mut out : Array Term := #[]
  for _ in [0:s.toks.size] do
    out := out.push (← term s)
    if ← isSym s "," then set ((← get) + 1) else break
  expect s ")"
  return out.toList

def atom (s : Src) : P Atom := do
  match ← next s with
  | some (.ident p) => return { pred := p, args := ← args s }
  | _ => set ((← get) - 1); fail s "expected a relation name"

/-- A sum or difference of terms, left to right. -/
def expr (s : Src) : P Expr := do
  let mut e := Expr.term (← term s)
  for _ in [0:s.toks.size] do
    if ← isSym s "+" then set ((← get) + 1); e := .add e (.term (← term s))
    else if ← isSym s "-" then set ((← get) + 1); e := .sub e (.term (← term s))
    else break
  return e

def cmpOf : String → Option Cmp
  | "=" => some .eq | "!=" => some .ne | "<" => some .lt | "<=" => some .le | ">" => some .gt | ">=" => some .ge
  | _ => none

/-- A literal that is not an aggregate. -/
def simple (s : Src) : P Simple := do
  let i ← get
  match s.peek i, s.peek (i + 1) with
  | some (.sym "!"), _ => set (i + 1); return .neg (← atom s)
  | some (.ident _), some (.sym "(") => return .pos (← atom s)
  | _, _ =>
    let l ← expr s
    match ← next s with
    | some (.sym o) =>
      match cmpOf o with
      | some op => return .cmp op l (← expr s)
      | none => set ((← get) - 1); fail s "expected a comparison"
    | _ => set ((← get) - 1); fail s "expected a comparison"

def aggOf : String → Option AggOp
  | "count" => some .count | "sum" => some .sum | "min" => some .min | "max" => some .max | _ => none

/-- A literal, and whether it ends the rule (an aggregate whose body is not in parentheses). -/
def lit (s : Src) : P (Lit × Bool) := do
  let i ← get
  match s.peek i, s.peek (i + 1), s.peek (i + 2) with
  | some (.var r), some (.sym "="), some (.ident a) =>
    match aggOf a with
    | some op =>
      set (i + 3)
      let mut vs : Array String := #[]
      for _ in [0:s.toks.size] do
        match ← next s with
        | some (.var v) => vs := vs.push v
        | _ => set ((← get) - 1); fail s "expected a variable"
        if ← isSym s "," then set ((← get) + 1) else break
      expect s ":"
      -- a body in parentheses ends at `)`; without them it runs to the end of the rule
      let grouped ← isSym s "("
      if grouped then set ((← get) + 1)
      let mut body : Array Simple := #[]
      for _ in [0:s.toks.size] do
        body := body.push (← simple s)
        if ← isSym s "," then set ((← get) + 1) else break
      if grouped then expect s ")"
      return (.agg r op vs.toList body.toList, !grouped)
    | none => return (.simple (← simple s), false)
  | _, _, _ => return (.simple (← simple s), false)

def rule (s : Src) : P Rule := do
  let line := s.lineAt (← get)
  let head ← atom s
  if ← isSym s "." then set ((← get) + 1); return { head, body := [], line }
  expect s ":-"
  let mut body : Array Lit := #[]
  for _ in [0:s.toks.size] do
    let (l, ends) ← lit s
    body := body.push l
    if ends then break
    if ← isSym s "," then set ((← get) + 1) else break
  expect s "."
  return { head, body := body.toList, line }

def query (s : Src) : P Query := do
  let line := s.lineAt (← get)
  expect s "?"
  let a ← atom s
  let mut order : Array (String × Bool) := #[]
  let mut limit : Option Nat := none
  if s.peek (← get) == some (.ident "order") then
    set ((← get) + 1)
    if s.peek (← get) == some (.ident "by") then set ((← get) + 1) else fail s "expected `by`"
    for _ in [0:s.toks.size] do
      match ← next s with
      | some (.var v) =>
        let desc := s.peek (← get) == some (.ident "desc")
        if desc || s.peek (← get) == some (.ident "asc") then set ((← get) + 1)
        order := order.push (v, desc)
      | _ => set ((← get) - 1); fail s "expected a variable"
      if ← isSym s "," then set ((← get) + 1) else break
  if s.peek (← get) == some (.ident "limit") then
    set ((← get) + 1)
    match ← next s with
    | some (.nat n) => limit := some n
    | _ => set ((← get) - 1); fail s "expected a number"
  expect s "."
  return { atom := a, order := order.toList, limit, line }

def parse (text : String) : Except String Program := do
  let toks ← lex text
  let s : Src := { toks }
  let go : P Program := do
    let mut rules : Array Rule := #[]
    let mut queries : Array Query := #[]
    for _ in [0:toks.size + 1] do
      if (← get) ≥ toks.size then break
      if ← isSym s "?" then queries := queries.push (← query s) else rules := rules.push (← rule s)
    return { rules := rules.toList, queries := queries.toList }
  return (← go.run 0).1

#guard (parse "p(X) :- q(X, \"a\"), !r(X), X != 3.").toOption.map (·.rules.length) == some 1
#guard (parse "h(F, N) :- f(F), N = count A : c(A, F), !t(A).").toOption.map (fun p => p.rules.map (·.body.length)) == some [2]
#guard (parse "? h(F, N) order by N desc limit 10.").toOption.map (fun p => (p.queries.map (·.limit))) == some [some 10]
#guard (match parse "p(X) :- q(X" with | .error e => e.startsWith "line 1: expected `)`" | .ok _ => false)
#guard (match parse "p(X) :- q(\"x)." with | .error e => e == "line 1: unterminated string" | .ok _ => false)
#guard (parse "% a comment\np(1). p(2).").toOption.map (·.rules.length) == some 2

end Noema.Query.Datalog
