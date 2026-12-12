import Noema.Lang.Term
/-!
# The Noema language, Tier 1: the surface reader (WG-6694)

Tier 0 (`Noema.Lang.Term`) is the context-free canonical term form.  Tier 1 is written in Prolog's term syntax with
variables and a small fixed operator table; this module reads it.  It does not know the kernel: its output is a
`Term` in which every construct that Tier 0 does not have is a *reserved functor* (a name beginning with `$`, which
no Tier 0 term and no quoted atom may use), so the elaborator, the printer and the existing term
machinery share one tree type.

| surface | term |
|---|---|
| variable `X`, `_` | `$v("X")` |
| de Bruijn index `#3` | `$r(3)` |
| spec id `REQ-RAS-020`, `AC-RAS-020.4`, `cmd:sprite.create` | `$s("AC-RAS-020.4")` |
| relative atom `$palette.new` | `$rel("palette.new")` |
| `a := b`, `a :: b`, `a ; b`, `a \| b`, `a -> b`, `a , b`, `a => b`, `X is V`, `a : b` | `$:=(a, b)`, `$::`, `$;`, `$\|`, `$->`, `$,`, `$=>`, `$is`, `$:` |
| declarator `def X`, `type X`, `contract X`, `property X`, `note X`, `module X` | `$def(X)` ... |
| a capitalised word directly before `(` | an ordinary compound named by the word (`Mk(..)`) |

Operator table (priority, type):  `:=` 1200 xfx, declarators 1150 fx, `;` 1100 xfy, `::` 1099 xfx, `|` 1090 xfy,
`->` 1050 xfy, `,` 1000 xfy, `=>` 995 xfx, `is` 700 xfx, `:` 200 xfy.  Arguments and list items are read at 999.
Comments are refused as in Tier 0.  A clause ends with `.` followed by white space or the end of the input.
Reading is total: a text is a list of clauses or one positioned refusal.
-/
namespace Noema.Lang

def declarators : List String := ["type", "def", "contract", "property", "note", "module", "derive", "entity"]
def specPrefixes : List String := ["REQ", "AC", "TEST", "INV", "ADR", "SCN", "WP", "DEF"]
def specKinds : List String := ["type", "cmd", "qry", "err", "eff", "evt", "ui", "term"]

def mkVar (p : Pos) (n : String) : Term := .app p "$v" [.str p n]
def mkRaw (p : Pos) (i : Nat) : Term := .app p "$r" [.num p i]
def mkSpec (p : Pos) (s : String) : Term := .app p "$s" [.str p s]
def mkRel (p : Pos) (s : String) : Term := .app p "$rel" [.str p s]
def mkOp (p : Pos) (op : String) (l r : Term) : Term := .app p ("$" ++ op) [l, r]

/-- Is a term the variable `X` (and which)? -/
def Term.varName? : Term → Option String
  | .app _ "$v" [.str _ n] => some n
  | _ => none

/-- Is a term an application of the reserved operator `op` to two operands? -/
def Term.op2? (op : String) : Term → Option (Term × Term)
  | .app _ f [l, r] => if f == "$" ++ op then some (l, r) else none
  | _ => none

/-- The reserved functors begin with `$`: a quoted atom may not, so Tier 0 terms never contain one. -/
def Term.reserved (f : String) : Bool := f.startsWith "$"

structure OpInfo where
  name : String
  len : Nat
  prec : Nat
  lmax : Nat
  rmax : Nat

def xfx (name : String) (len prec : Nat) : OpInfo := ⟨name, len, prec, prec - 1, prec - 1⟩
def xfy (name : String) (len prec : Nat) : OpInfo := ⟨name, len, prec, prec - 1, prec⟩

/-- The infix operators, longest first: the one table the reader and the generated grammar summary use. -/
def opTable : List OpInfo :=
  [xfx ":=" 2 1200, xfx "::" 2 1099, xfy "->" 2 1050, xfx "=>" 2 995, xfy ":" 1 200,
   xfy ";" 1 1100, xfy "|" 1 1090, xfy "," 1 1000, xfx "is" 2 700]

/-- Does the operator `op` stand at the cursor?  A word operator (`is`) must be followed by white space. -/
def OpInfo.at (op : OpInfo) (bs : ByteArray) (c : Cur) : Bool :=
  let bytes := op.name.toUTF8
  (List.range op.len).all (fun k => bs[c.i + k]? == bytes[k]?) &&
    (!((bytes[0]?).map isLowerB).getD false || ((bs[c.i + op.len]?).map isWs).getD false)

/-- The infix operator at the cursor (white space already skipped). -/
def peekInfix (bs : ByteArray) (c : Cur) : Option OpInfo :=
  opTable.find? (·.at bs c)

/-- Step over `n` bytes. -/
def Cur.skipN (c : Cur) (n : Nat) (bs : ByteArray) : Cur :=
  (List.range n).foldl (fun c _ => c.step (bs[c.i]?.getD 0)) c

def isUpperB (b : UInt8) : Bool := 65 ≤ b && b ≤ 90

/-- Whether the cursor stands at the start of a term (after a declarator). -/
def beginsTerm (bs : ByteArray) (c : Cur) : Bool :=
  match bs[c.i]? with
  | some b => isAlnumB b || b == 36 || b == 35 || b == 40 || b == 91 || b == 34 || b == 39 || b == 45
  | none => false

/-- A spec id token starting at an upper-case letter: `PREFIX-` followed by letters, digits, `-` and `.`+alnum. -/
def lexSpec (bs : ByteArray) (c0 : Cur) : String × Cur := Id.run do
  let mut c := c0
  let mut buf : ByteArray := ByteArray.empty
  for _ in [0:bs.size + 1] do
    match bs[c.i]? with
    | some b =>
      if isAlnumB b && b != 95 || b == 45 then buf := buf.push b; c := c.step b
      else if b == 46 then
        match bs[c.i + 1]? with
        | some n => if isAlnumB n then buf := buf.push b; c := c.step b else break
        | none => break
      else break
    | none => break
  return ((String.fromUTF8? buf).getD "", c)

/-- A capitalised word `[A-Z_][A-Za-z0-9_]*`. -/
def lexWord (bs : ByteArray) (c0 : Cur) : String × Cur := Id.run do
  let mut c := c0
  let mut buf : ByteArray := ByteArray.empty
  for _ in [0:bs.size + 1] do
    match bs[c.i]? with
    | some b => if isAlnumB b then buf := buf.push b; c := c.step b else break
    | none => break
  return ((String.fromUTF8? buf).getD "", c)

/-- One term at priority at most `maxP`.  `fuel` bounds the nesting. -/
def parseT (bs : ByteArray) : Nat → Nat → Cur → Except Err (Term × Cur)
  | 0, _, c => errAt c "terms nested too deeply"
  | fuel + 1, maxP, c0 => do
    let c ← skipWs bs c0
    let p := c.pos
    let some b := bs[c.i]? | errAt c "unexpected end of input, expected a term"
    let args (c : Cur) (close : UInt8) (what : String) : Except Err (List Term × Cur) := do
      let c1 ← skipWs bs c
      if bs[c1.i]? == some close then return ([], c1.step close)
      let mut cur := c
      let mut out : Array Term := #[]
      for _ in [0:bs.size + 1] do
        let (t, c2) ← parseT bs fuel 999 cur
        out := out.push t
        let c3 ← skipWs bs c2
        match bs[c3.i]? with
        | some 44 => cur := c3.step 44
        | some x =>
          if x == close then return (out.toList, c3.step x)
          else throw ⟨c3.pos, s!"expected ',' or '{Char.ofNat close.toNat}' in {what}"⟩
        | none => throw ⟨c3.pos, s!"unexpected end of input in {what}"⟩
      throw ⟨p, s!"unterminated {what}"⟩
    let compound (name : String) (c : Cur) : Except Err (Option (Term × Cur)) := do
      if bs[c.i]? == some 40 then
        let (xs, c1) ← args (c.step 40) 41 "the arguments of a compound"
        return some (.app p name xs, c1)
      else return none
    -- a `$x` or spec id used as a head: `$call(Head, Args..)`
    let callOr (head : Term) (c : Cur) : Except Err (Term × Nat × Cur) := do
      if bs[c.i]? == some 40 then
        let (xs, c1) ← args (c.step 40) 41 "the arguments of a compound"
        return (.app p "$call" (head :: xs), 0, c1)
      else return (head, 0, c)
    -- the left operand
    let (left, lp, c1) : Term × Nat × Cur ←
      if b == 40 then do
        let (t, c1) ← parseT bs fuel 1200 (c.step 40)
        let c2 ← skipWs bs c1
        if bs[c2.i]? == some 41 then pure (t, 0, c2.step 41) else throw ⟨c2.pos, "expected ')'"⟩
      else if b == 91 then do
        let (xs, c1) ← args (c.step 91) 93 "a list"
        pure (.list p xs, 0, c1)
      else if b == 34 then do
        let (s, c1) ← lexQuoted bs (c.step b) 34 "string"
        pure (.str p s, 0, c1)
      else if b == 39 then do
        let (s, c1) ← lexQuoted bs (c.step b) 39 "quoted atom"
        if s.startsWith "$" then throw ⟨p, "a quoted atom may not begin with '$' (reserved)"⟩
        match ← compound s c1 with
        | some (t, c2) => pure (t, 0, c2)
        | none => pure (.atom p s, 0, c1)
      else if b == 36 then do
        let c1 := c.step b
        if bs[c1.i]? == some 39 then
          let (s, c2) ← lexQuoted bs (c1.step 39) 39 "quoted atom"
          callOr (mkRel p s) c2
        else
          let (s, c2) := lexBare bs c1
          if s.isEmpty then throw ⟨c1.pos, "expected an atom after '$'"⟩
          callOr (mkRel p s) c2
      else if b == 35 then do
        let (v, c1) ← lexNum bs (c.step b)
        if v < 0 then throw ⟨p, "expected a de Bruijn index after '#'"⟩
        pure (mkRaw p v.toNat, 0, c1)
      else if isDigitB b || b == 45 then do
        let (v, c1) ← lexNum bs c
        pure (.num p v, 0, c1)
      else if isUpperB b then do
        let (w, c1) := lexWord bs c
        if specPrefixes.contains w && bs[c1.i]? == some 45 then
          let (s, c2) := lexSpec bs c
          callOr (mkSpec p s) c2
        else match ← compound w c1 with
          | some (t, c2) => pure (t, 0, c2)
          | none => pure (mkVar p w, 0, c1)
      else if b == 95 then do
        let (w, c1) := lexWord bs c
        pure (mkVar p w, 0, c1)
      else if isLowerB b then do
        let (w, c1) := lexBare bs c
        if specKinds.contains w && bs[c1.i]? == some 58 && (bs[c1.i + 1]?.map fun n => isAlnumB n && !isDigitB n).getD false then
          let (r, c2) := lexBare bs (c1.step 58)
          callOr (mkSpec p (w ++ ":" ++ r)) c2
        else match ← compound w c1 with
          | some (t, c2) => pure (t, 0, c2)
          | none =>
            if declarators.contains w && maxP ≥ 1150 then
              let c2 ← skipWs bs c1
              if beginsTerm bs c2 && (peekInfix bs c2).isNone then
                let (a, c3) ← parseT bs fuel 1149 c2
                pure (.app p ("$" ++ w) [a], 1150, c3)
              else pure (.atom p w, 0, c1)
            else pure (.atom p w, 0, c1)
      else if b == 41 || b == 93 || b == 44 then errAt c s!"unexpected '{Char.ofNat b.toNat}', expected a term"
      else if b == 46 then errAt c "unexpected '.', expected a term"
      else errAt c s!"unexpected character '{Char.ofNat b.toNat}'"
    -- the infix operators
    let mut left := left
    let mut lp := lp
    let mut cur := c1
    for _ in [0:bs.size + 1] do
      let c2 ← skipWs bs cur
      match peekInfix bs c2 with
      | none => break
      | some op =>
        if op.prec > maxP || lp > op.lmax then break
        let c2b ← skipWs bs (c2.skipN op.len bs)
        -- `A :: .`: the right operand is empty (a type with no constructors, WG-6720)
        let emptyRhs := op.name == "::" && bs[c2b.i]? == some 46 && ((bs[c2b.i + 1]?).map isWs).getD true
        let (r, c3) ← if emptyRhs then pure (Term.app c2b.pos "$empty" [], c2b) else parseT bs fuel op.rmax c2b
        left := mkOp c2.pos op.name left r
        lp := op.prec
        cur := c3
    return (left, cur)

/-- The clauses of a Tier 1 text: each is a term and the end mark. -/
def parseSurface (text : String) : Except Err (Array Term) := do
  let bs := text.toUTF8
  let mut c : Cur := {}
  let mut out : Array Term := #[]
  for _ in [0:bs.size + 1] do
    let c0 ← skipWs bs c
    if c0.i ≥ bs.size then return out
    let (t, c1) ← parseT bs (bs.size + 2) 1200 c0
    let c2 ← skipWs bs c1
    match bs[c2.i]? with
    | some 46 =>
      let nxt := bs[c2.i + 1]?
      if nxt.isNone || (nxt.map isWs).getD false then
        out := out.push t
        c := c2.step 46
      else throw ⟨c2.pos, "a clause ends with '.' followed by white space"⟩
    | some _ => throw ⟨c2.pos, "expected '.' to end the clause (or an operator)"⟩
    | none => throw ⟨c2.pos, "the last clause has no end mark '.'"⟩
  return out

end Noema.Lang
