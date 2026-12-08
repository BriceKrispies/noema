import CsharpExport.Model
/-!
# The layer-3 kernel for a subset of C# (WG-6542)

The kernel is what a translated C# body means. Values are C# strings, UTF-16 code units (`chr`), integers of every
width (`int`, in-domain: no overflow), bools, arrays, exception objects (`exn`), records (`obj`: the read-only
properties of a type), multi-results (`tup`: a call's value and its `out` values), tasks (`task`) and `null`.

The state (`St`) is the local environment, the stated host input (`host`: the answers of the host to the effects, in
request order) and the trace of the effects the body asked for. A body runs in `M`, a state monad over a failure that is
either `thrown` (a C# exception, the .NET type's name, which the state survives) or `stuck` (the kernel does not model
what happens: a disagreement, never a silent pass). Statements have the C# flows: normal, `break`, `continue` and
`return`; `throw` and the exceptions of the models are failures. Loops take fuel.

Effects (`E.effect`) are the host: a SQLite statement, opening and closing a connection. The body asks, the trace
records it, the host answers from `host`. `await` is the sequential case of continuation passing: every await is a
sequence point at which the awaited task, already completed by the host, resumes the body (or rethrows its fault).
Interleaving of tasks (an un-awaited call of an async member, `Task.WhenAll`) is refused by the translation.

The library models (`model`) are the .NET members the translation calls. Each has agreement evidence: the same member
run by the pinned runtime on recorded cases (`models.cases.tsv`, `plugins/csharp/agreement`). Domain: ASCII text (the
corpus's SQL and identifiers), which the cases cover; `Char.ToUpperInvariant` outside ASCII is stuck, not modelled.
-/
namespace CsharpExport.Kernel

inductive V where
  | str (s : String)
  | chr (c : Nat)
  | int (n : Int)
  | bool (b : Bool)
  | arr (xs : List V)
  | exn (name : String)
  | obj (fields : List (String × V))
  | list (xs : List V)
  | tup (xs : List V)
  | task (fault : Option String) (v : V)
  | null
  | unit
  deriving Inhabited

/-- A pattern of a switch expression: any value, a variable, a constant, or a list pattern (a prefix, an optional
slice that may bind the middle, a suffix). -/
inductive Pat where
  | any
  | bind (x : String)
  | const (v : V)
  | list (pre : List Pat) (slice : Option (Option String)) (post : List Pat)
  deriving Inhabited

/-- Expressions. -/
inductive E where
  | lit (v : V)
  | var (x : String)
  | bin (op : String) (a b : E)
  | not (a : E)
  | toInt (a : E)
  | cond (c t f : E)
  | call (fn : String) (args : List E)
  | field (name : String) (e : E)
  | arrOf (xs : List E)
  | toStr (e : E)
  | index (a i : E)
  | arrNew (zero : V) (len : E)
  | mk (names : List String) (vals : List E)
  | out (x : String) (idx : Option E)
  | effect (kind : String) (async : Bool) (args : List E)
  | await (e : E)
  | matchArms (scrut : E) (pats : List Pat) (vals : List E)
  deriving Inhabited

/-- Statements. -/
inductive S where
  | assign (x : String) (e : E)
  | setIdx (x : String) (i : E) (e : E)
  | seq (ss : List S)
  | ite (c : E) (t f : S)
  | loop (c : E) (body : S) (step : S)
  | forEach (x : String) (coll : E) (body : S)
  | brk
  | cont
  | ret (e : E)
  | throw (e : E)
  | setField (x : String) (field : String) (e : E)
  | eval (e : E)
  | usingScope (x : String) (dispose : String) (async : Bool) (body : S)
  | skip
  deriving Inhabited

abbrev Env := List (String × V)

/-- What the body can fail with: a C# exception (the .NET type's name) or a stuck kernel. -/
inductive Fail where
  | thrown (name : String)
  | stuck (msg : String)

structure St where
  env : Env
  host : List V
  trace : List String

abbrev M := ExceptT Fail (StateM St)

def lookupVar (env : Env) (x : String) : Option V := (env.find? (·.1 == x)).map (·.2)

/-- Sets a field of an object's field list (a new field is added). -/
def setFieldIn (fs : List (String × V)) (field : String) (v : V) : List (String × V) :=
  if fs.any (·.1 == field) then fs.map (fun p => if p.1 == field then (field, v) else p) else fs ++ [(field, v)]

def setVar (env : Env) (x : String) (v : V) : Env :=
  if env.any (·.1 == x) then env.map (fun p => if p.1 == x then (x, v) else p) else env ++ [(x, v)]

def stuck {α : Type} (m : String) : M α := throw (.stuck m)

def thrownM {α : Type} (n : String) : M α := throw (.thrown n)

def getVar (x : String) : M V := do
  match lookupVar (← get).env x with
  | some v => pure v
  | none => stuck s!"unbound {x}"

def putVar (x : String) (v : V) : M Unit := modify fun s => { s with env := setVar s.env x v }

def logEffect (entry : String) : M Unit := modify fun s => { s with trace := s.trace ++ [entry] }

/-- The next answer of the host (the stated host input), in request order. -/
def hostAnswer : M V := do
  let s ← get
  match s.host with
  | v :: rest => set { s with host := rest }; pure v
  | [] => stuck "the host has no answer for the effect"

/-- The character codes of a string, by UTF-16 unit (ASCII in-domain). -/
def codes (s : String) : List Nat := s.toList.map Char.toNat

def chrOf (c : Nat) : Char := Char.ofNat c

/-- `s.Substring(st, ln)`: a range outside the string throws `ArgumentOutOfRangeException`. -/
def substr (s : String) (st ln : Int) : Except Fail V :=
  if st < 0 || ln < 0 || st + ln > (s.length : Int) then .error (.thrown "ArgumentOutOfRangeException")
  else .ok (.str (String.ofList ((s.toList.drop st.toNat).take ln.toNat)))

/-- `String.Split(char[], options)`: the pieces between the separators; `RemoveEmptyEntries` (1) drops empty pieces,
`None` (0) keeps them. The input `""` is one empty piece. -/
def splitOn (s : String) (seps : List Nat) (opt : Int) : Except Fail V :=
  if opt != 0 && opt != 1 then .error (.stuck s!"split options {opt}") else
  let step : (List String × String) → Char → (List String × String) := fun (acc, cur) c =>
    if seps.contains c.toNat then (acc ++ [cur], "") else (acc, cur ++ c.toString)
  let (done, last) := s.toList.foldl step ([], "")
  let pieces := done ++ [last]
  let kept := if opt == 1 then pieces.filter (· != "") else pieces
  .ok (.arr (kept.map V.str))

/-- The output encoding, shared with the oracle (`Enc` in exporter Program.cs). -/
def hexByte (b : UInt8) : String :=
  let d := Nat.toDigits 16 b.toNat
  String.ofList (if d.length == 1 then '0' :: d else d)

def hexOf (s : String) : String := String.join (s.toUTF8.toList.map hexByte)

/-- The scalar encodings (a value that is not an object, a list or a multi-result). -/
def encScalar : V → String
  | .str s => "s:" ++ hexOf s
  | .chr c => "c:" ++ toString c
  | .int n => "i:" ++ toString n
  | .bool b => "b:" ++ (if b then "1" else "0")
  | .arr xs => "as:" ++ (if xs.isEmpty then "-" else ",".intercalate (xs.map (fun v => match v with | .str s => hexOf s | _ => "?")))
  | .exn name => "x:" ++ name
  | .unit => "n:"
  | .null => "n:"
  | _ => "?"

/-- The output encoding (fuel bounds the nesting): an object is `r:` and its fields by name; a list is `L:` and its
items separated by `;` (the oracle's `Enc`: a SchemaGen object, an enumerable of them); a multi-result is `M:` and its
items separated by `~`; a task is its result (the oracle awaits it) or the exception of its fault. -/
def encFuel : Nat → V → String
  | 0, _ => "?"
  | f + 1, .obj fs =>
      "r:" ++ "|".intercalate ((fs.toArray.qsort (fun a b => a.1 < b.1)).toList.map (fun p => p.1 ++ "=" ++ encFuel f p.2))
  | f + 1, .list xs => "L:" ++ ";".intercalate (xs.map (encFuel f))
  | f + 1, .tup xs => "M:" ++ "~".intercalate (xs.map (encFuel f))
  | f + 1, .task none v => encFuel f v
  | _, .task (some n) _ => "x:" ++ n
  | _, v => encScalar v

def encV (v : V) : String := encFuel 16 v

/-- The constructor of a value, for messages. -/
def vTag : V → String
  | .str _ => "string" | .chr _ => "char" | .int _ => "int" | .bool _ => "bool"
  | .arr _ => "array" | .exn _ => "exception" | .obj _ => "object" | .list _ => "list" | .tup _ => "multi-result"
  | .task _ _ => "task" | .null => "null" | .unit => "unit"

def asInt : V → Except Fail Int
  | .int n => .ok n
  | v => .error (.stuck s!"int expected {vTag v}")

/-- A string, with `null` read as the absent string (a model that takes `string?` decides what null means). -/
def asStr : V → Except Fail String
  | .str s => .ok s
  | v => .error (.stuck s!"string expected {vTag v}")

def asBool : V → Except Fail Bool
  | .bool b => .ok b
  | v => .error (.stuck s!"bool expected {vTag v}")

def asChr : V → Except Fail Nat
  | .chr c => .ok c
  | v => .error (.stuck s!"char expected {vTag v}")

/-! ### The HTTP request's query: a stated host input

The request data is the raw query string, as the server holds it. `parseQuery` reads it as ASP.NET Core does
(`QueryHelpers.ParseNullableQuery`): pairs separated by `&`, a name and a value around the first `=`, names compared
without regard to ASCII case, the values of one name in order. Percent escapes, `+` and whitespace are outside the
model (stuck). -/

def lowerAscii (s : String) : String := s.map fun c => if 'A' ≤ c && c ≤ 'Z' then Char.ofNat (c.toNat + 32) else c

def queryOk (s : String) : Bool :=
  s.all fun c => c.toNat > 32 && c.toNat < 127 && c != '%' && c != '+'

/-- The pairs of a query string, a name's values joined into one entry (the name as first written). -/
def parseQuery (qs : String) : Except Fail V :=
  let qs := if qs.startsWith "?" then String.ofList (qs.toList.drop 1) else qs
  if !queryOk qs then .error (.stuck "query string outside the model (escape, plus or whitespace)") else
  let segs := (qs.splitOn "&").filter (· != "")
  let pairs := segs.map fun seg =>
    match seg.splitOn "=" with
    | [n] => (n, "")
    | n :: rest => (n, "=".intercalate rest)
    | [] => ("", "")
  if pairs.any (·.1 == "") then .error (.stuck "an empty parameter name") else
  let entries := pairs.foldl (fun (acc : List (String × List String)) (n, v) =>
    if acc.any (fun e => lowerAscii e.1 == lowerAscii n) then
      acc.map fun e => if lowerAscii e.1 == lowerAscii n then (e.1, e.2 ++ [v]) else e
    else acc ++ [(n, [v])]) []
  .ok (.list (entries.map fun e => .tup [.str e.1, .arr (e.2.map V.str)]))

/-- `query[name]`: the values of the name (none: empty), as the `StringValues` they are. -/
def queryItem (q : V) (name : String) : Except Fail V :=
  match q with
  | .list es =>
    match es.find? (fun e => match e with
        | .tup [.str n, _] => lowerAscii n == lowerAscii name
        | _ => false) with
    | some (.tup [_, vs]) => .ok vs
    | _ => .ok (.arr [])
  | v => .error (.stuck s!"query expected, got {vTag v}")

/-- `StringValues.ToString()`: no values is empty, otherwise the non-empty values joined with `,`. -/
def stringValues (v : V) : Except Fail V :=
  match v with
  | .arr vs => do
    let ss ← vs.mapM asStr
    .ok (.str (",".intercalate (ss.filter (· != ""))))
  | _ => .error (.stuck "StringValues expected")

/-- `uint.TryParse(s, NumberStyles.None, culture, out v)`: ASCII digits only, at most 4294967295; the value is 0 on
failure. Characters outside printable ASCII are outside the model (the runtime also ignores trailing NULs). -/
def tryParseUInt (s : String) : Except Fail V :=
  if !s.toList.all (fun c => decide (c.toNat > 0 ∧ c.toNat < 128)) then .error (.stuck "uint.TryParse outside ASCII") else
  if s.isEmpty || !s.all Char.isDigit then .ok (.tup [.bool false, .int 0]) else
  match s.toNat? with
  | some n => if n ≤ 4294967295 then .ok (.tup [.bool true, .int n]) else .ok (.tup [.bool false, .int 0])
  | none => .ok (.tup [.bool false, .int 0])

/-- The library models. The name is the .NET member's documentation id (or `OP:` for an operator). A member with `out`
parameters answers a `tup` of its value and its `out` values. -/
def model (name : String) (args : List V) : Except Fail V :=
  match name, args with
  | "P:System.String.Length", [s] => do pure (.int (← asStr s).length)
  | "P:System.String.Chars(System.Int32)", [s, i] => do
      let s ← asStr s
      let i ← asInt i
      if i < 0 || i ≥ (s.length : Int) then .error (.thrown "IndexOutOfRangeException")
      else pure (.chr ((codes s).getD i.toNat 0))
  | "P:System.Array.Length", [a] => do
      match a with
      | .arr xs => pure (.int xs.length)
      | v => .error (.stuck s!"array expected {vTag v}")
  | "M:System.String.Substring(System.Int32,System.Int32)", [s, st, ln] => do
      substr (← asStr s) (← asInt st) (← asInt ln)
  | "M:System.String.Split(System.Char[],System.StringSplitOptions)", [s, seps, o] => do
      match seps with
      | .arr seps => splitOn (← asStr s) (← seps.mapM asChr) (← asInt o)
      | v => .error (.stuck s!"char array expected {vTag v}")
  | "M:System.Char.ToUpperInvariant(System.Char)", [c] => do
      let c ← asChr c
      if c ≥ 128 then .error (.stuck s!"ToUpperInvariant outside ASCII {c}")
      else if 97 ≤ c && c ≤ 122 then pure (.chr (c - 32)) else pure (.chr c)
  | "M:System.Text.StringBuilder.#ctor", [] => pure (.str "")
  | "M:System.Text.StringBuilder.Append(System.Char)", [b, c] => do
      pure (.str ((← asStr b) ++ (chrOf (← asChr c)).toString))
  | "M:System.Text.StringBuilder.Append(System.String)", [b, v] => do
      pure (.str ((← asStr b) ++ (← asStr v)))
  | "M:System.Text.StringBuilder.Append(System.String,System.Int32,System.Int32)", [b, v, st, ln] => do
      match ← substr (← asStr v) (← asInt st) (← asInt ln) with
      | .str piece => pure (.str ((← asStr b) ++ piece))
      | other => pure other
  | "M:System.Text.StringBuilder.ToString", [b] => do pure (.str (← asStr b))
  | "M:Microsoft.Data.Sqlite.SqliteConnection.#ctor(System.String)", [s] => do
      pure (.obj [("connectionString", .str (← asStr s))])
  | "M:System.FormatException.#ctor(System.String)", [_] => pure (.exn "FormatException")
  | "F:System.StringSplitOptions.None", [] => pure (.int 0)
  | "F:System.StringSplitOptions.RemoveEmptyEntries", [] => pure (.int 1)
  | "F:System.Globalization.NumberStyles.None", [] => pure (.int 0)
  | "P:System.Globalization.CultureInfo.InvariantCulture", [] => pure (.str "invariant")
  | "M:System.UInt32.TryParse(System.String,System.Globalization.NumberStyles,System.IFormatProvider,System.UInt32@)",
      [s, st, p] => do
      match s, st, p with
      | .str s, .int 0, .str "invariant" => tryParseUInt s
      | .null, .int 0, .str "invariant" => pure (.tup [.bool false, .int 0])
      | _, _, _ => .error (.stuck "uint.TryParse outside the modelled styles")
  | "P:Microsoft.AspNetCore.Http.IQueryCollection.Item(System.String)", [q, k] => do queryItem q (← asStr k)
  | "M:Microsoft.Extensions.Primitives.StringValues.ToString", [v] => stringValues v
  | "OP:ImplicitWidening(System.Int32,System.Int64)", [a] => do pure (.int (← asInt a))
  | "OP:ImplicitWidening(System.UInt32,System.Int64)", [a] => do pure (.int (← asInt a))
  | "OP:LogicalNot(System.Boolean)", [b] => do pure (.bool (!(← asBool b)))
  | "OP:UnaryNegation(System.Int32)", [a] => do pure (.int (-(← asInt a)))
  | "OP:Subtract(System.Int32,System.Int32)", [a, b] => do pure (.int ((← asInt a) - (← asInt b)))
  | "OP:LessThan(System.Int32,System.Int32)", [a, b] => do pure (.bool ((← asInt a) < (← asInt b)))
  | n, _ => .error (.stuck s!"no model {n}/{args.length}")

/-- A binary operator of C#, on the kernel's values. -/
def binOp (op : String) (a b : V) : Except Fail V :=
  match op, a, b with
  | "Add", .str x, .str y => .ok (.str (x ++ y))
  | "Add", .str x, .null => .ok (.str x)
  | "Add", .null, .str y => .ok (.str y)
  | "Add", .int x, .int y => .ok (.int (x + y))
  | "Subtract", .int x, .int y => .ok (.int (x - y))
  | "Equals", x, y => .ok (.bool (encV x == encV y))
  | "NotEquals", x, y => .ok (.bool (encV x != encV y))
  | "LessThan", .int x, .int y => .ok (.bool (x < y))
  | "LessThanOrEqual", .int x, .int y => .ok (.bool (x ≤ y))
  | "GreaterThan", .int x, .int y => .ok (.bool (x > y))
  | "GreaterThanOrEqual", .int x, .int y => .ok (.bool (x ≥ y))
  | "ConditionalAnd", .bool x, .bool y => .ok (.bool (x && y))
  | "ConditionalOr", .bool x, .bool y => .ok (.bool (x || y))
  | o, _, _ => .error (.stuck s!"operator {o}")

def liftE {α : Type} (r : Except Fail α) : M α :=
  match r with
  | .ok a => pure a
  | .error e => throw e

/-- The SQL text with its bound parameters expanded, as the engine reports a statement (`@name` replaced by the
value's SQL literal: an integer as digits, a string quoted with `'` doubled, `NULL`). A parameter the object does
not carry is stuck. -/
def expandSql (sql : String) (ps : V) : Except Fail String :=
  let lit : V → Except Fail String := fun v =>
    match v with
    | .int n => .ok (toString n)
    | .str s => .ok ("'" ++ s.replace "'" "''" ++ "'")
    | .bool b => .ok (if b then "1" else "0")
    | .null => .ok "NULL"
    | _ => .error (.stuck "a parameter value outside the model")
  let fields := match ps with
    | .obj fs => fs
    | _ => []
  let isId : Char → Bool := fun c => c.isAlphanum || c == '_'
  -- the fuel is the text length: the scan is structural on it
  let rec go : Nat → List Char → Except Fail (List Char)
    | 0, _ => .ok []
    | _, [] => .ok []
    | k + 1, '@' :: rest =>
      let name := String.ofList (rest.takeWhile isId)
      let after := rest.dropWhile isId
      match fields.lookup name with
      | some v => do
          let l ← lit v
          let tl ← go k after
          pure (l.toList ++ tl)
      | none => .error (.stuck s!"parameter @{name} is not bound")
    | k + 1, c :: rest => do pure (c :: (← go k rest))
  do pure (String.ofList (← go (sql.length + 1) sql.toList))

/-- A host effect: the trace records it, the host answers it. A SQL statement is recorded with its parameters
expanded (`sql <text>`); opening and closing a connection are `db.open` and `db.close`. An async effect answers a
completed task. -/
def doEffect (kind : String) (async : Bool) (args : List V) : M V := do
  let answer ← match kind, args with
    | "sql.execute", [_, .str sql, ps] | "sql.scalar", [_, .str sql, ps] | "sql.query", [_, .str sql, ps] => do
        logEffect ("sql " ++ (← liftE (expandSql sql ps)))
        hostAnswer
    | "sql.execute", [_, .str sql] | "sql.scalar", [_, .str sql] | "sql.query", [_, .str sql] => do
        logEffect ("sql " ++ (← liftE (expandSql sql .null)))
        hostAnswer
    | "db.open", [_] => do logEffect "db.open"; pure .unit
    | "db.close", [_] => do logEffect "db.close"; pure .unit
    | k, _ => stuck s!"no effect {k}/{args.length}"
  pure (if async then .task none answer else answer)

-- Matches a pattern against a value, binding its variables.
mutual
def matchPat : Pat → V → Option Env → Option Env
  | _, _, none => none
  | .any, _, e => e
  | .bind x, v, some e => some (setVar e x v)
  | .const c, v, e => if encV c == encV v then e else none
  | .list pre slice post, .arr xs, some e =>
    let n := xs.length
    let np := pre.length
    let nq := post.length
    match slice with
    | none =>
      if n != np + nq then none
      else matchPats post (xs.drop np) (matchPats pre (xs.take np) (some e))
    | some bindName =>
      if n < np + nq then none else
      let mid := (xs.drop np).take (n - np - nq)
      let e1 := matchPats pre (xs.take np) (some e)
      let e2 := match bindName with
        | some x => e1.map fun env => setVar env x (.arr mid)
        | none => e1
      matchPats post (xs.drop (n - nq)) e2
  | .list _ _ _, _, _ => none
def matchPats : List Pat → List V → Option Env → Option Env
  | [], [], e => e
  | p :: ps, v :: vs, e => matchPats ps vs (matchPat p v e)
  | _, _, _ => none
end

/-- Writes the `out` values of a call to their variables or array elements. -/
def storeOuts : List (String × Option V) → List V → M Unit
  | (x, none) :: os, v :: vs => do putVar x v; storeOuts os vs
  | (x, some (.int n)) :: os, v :: vs => do
      match ← getVar x with
      | .arr xs =>
          if n < 0 || n ≥ (xs.length : Int) then thrownM "IndexOutOfRangeException"
          else do
            putVar x (.arr (xs.set n.toNat v))
            storeOuts os vs
      | _ => stuck "out argument to a non-array element"
  | (_, some _) :: _, _ :: _ => stuck "out argument index"
  | _, _ => pure ()


mutual
def evalE : E → M V
  | .lit v => pure v
  | .var x => getVar x
  | .bin op a b => do
      let va ← evalE a
      -- `&&` and `||` short-circuit
      match op, va with
      | "ConditionalAnd", .bool false => pure (.bool false)
      | "ConditionalOr", .bool true => pure (.bool true)
      | _, _ => liftE (binOp op va (← evalE b))
  | .not a => do
      match ← evalE a with
      | .bool b => pure (.bool (!b))
      | v => stuck s!"not {vTag v}"
  | .toInt a => do pure (.int (← liftE (asChr (← evalE a))))
  | .cond c t f => do
      match ← evalE c with
      | .bool true => evalE t
      | .bool false => evalE f
      | v => stuck s!"condition {vTag v}"
  | .call fn args => do
      let vals ← evalArgs args
      let outs ← evalOuts args
      let r ← liftE (model fn vals)
      if outs.isEmpty then pure r else
      match r with
      | .tup (ret :: ov) =>
        if ov.length != outs.length then stuck s!"{fn}: out values" else do
          storeOuts outs ov
          pure ret
      | _ => stuck s!"{fn}: a multi-result expected"
  | .field name e => do
      match ← evalE e with
      | .obj fs => match fs.lookup name with
          | some v => pure v
          | none => stuck s!"no field {name}"
      | v => stuck s!"field of {vTag v}"
  | .arrOf xs => do pure (.arr (← evalArgs xs))
  | .toStr e => do
      match ← evalE e with
      | .str s => pure (.str s)
      | .chr c => pure (.str (chrOf c).toString)
      | .int n => pure (.str (toString n))
      | .bool b => pure (.str (if b then "True" else "False"))
      | .null => pure (.str "")
      | v => stuck s!"string of {vTag v}"
  | .index a i => do
      match ← evalE a, ← evalE i with
      | .arr xs, .int n =>
          if n < 0 || n ≥ (xs.length : Int) then thrownM "IndexOutOfRangeException"
          else pure (xs.getD n.toNat default)
      | _, _ => stuck "index of a non-array"
  | .arrNew zero len => do
      match ← evalE len with
      | .int n => if n < 0 then thrownM "OverflowException" else pure (.arr (List.replicate n.toNat zero))
      | _ => stuck "array length"
  | .mk names vals => do
      let vs ← evalArgs vals
      pure (.obj (names.zip vs))
  | .out x _ => stuck s!"out argument {x} outside a call"
  | .effect kind async args => do
      let vs ← evalArgs args
      doEffect kind async vs
  | .await e => do
      match ← evalE e with
      | .task none v => pure v
      | .task (some n) _ => thrownM n
      | v => stuck s!"await of {vTag v}"
  | .matchArms scrut pats vals => do
      let v ← evalE scrut
      evalArms v pats vals
def evalArgs : List E → M (List V)
  | [] => pure []
  | .out _ _ :: rest => evalArgs rest
  | e :: rest => do
      let v ← evalE e
      pure (v :: (← evalArgs rest))
def evalArms (v : V) : List Pat → List E → M V
  | p :: ps, e :: es => do
      match matchPat p v (some (← get).env) with
      | some env' => do
          let saved := (← get).env
          modify fun s => { s with env := env' }
          let r ← evalE e
          modify fun s => { s with env := saved }
          pure r
      | none => evalArms v ps es
  | _, _ => thrownM "SwitchExpressionException"
def evalOuts : List E → M (List (String × Option V))
  | [] => pure []
  | .out x none :: rest => do pure ((x, none) :: (← evalOuts rest))
  | .out x (some i) :: rest => do
      let iv ← evalE i
      pure ((x, some iv) :: (← evalOuts rest))
  | _ :: rest => evalOuts rest
end

/-- A statement's flow. -/
inductive Flow where
  | normal
  | brk
  | cont
  | ret (v : V)

/-- Executes a statement. Fuel bounds every loop: running out is stuck, never a value. -/
def exec : Nat → S → M Flow
  | 0, _ => stuck "fuel"
  | fuel + 1, s =>
    match s with
    | .skip => pure .normal
    | .assign x e => do putVar x (← evalE e); pure .normal
    | .setIdx x i e => do
        let iv ← evalE i
        let v ← evalE e
        match ← getVar x, iv with
        | .arr xs, .int n =>
            if n < 0 || n ≥ (xs.length : Int) then thrownM "IndexOutOfRangeException"
            else do putVar x (.arr (xs.set n.toNat v)); pure .normal
        | _, _ => stuck s!"element store on a non-array {x}"
    | .setField x field e => do
        let v ← evalE e
        match ← getVar x with
        | .obj fs => do putVar x (.obj (setFieldIn fs field v)); pure .normal
        | _ => stuck s!"field store on a non-object {x}"
    | .eval e => do let _ ← evalE e; pure .normal
    | .brk => pure .brk
    | .cont => pure .cont
    | .ret e => do pure (.ret (← evalE e))
    | .throw e => do
        match ← evalE e with
        | .exn name => thrownM name
        | v => stuck s!"throw {vTag v}"
    | .seq ss => execSeq fuel ss
    | .ite c t f => do
        match ← evalE c with
        | .bool true => exec fuel t
        | .bool false => exec fuel f
        | v => stuck s!"condition {vTag v}"
    | .loop c body step => execLoop fuel c body step
    | .forEach x coll body => do
        match ← evalE coll with
        | .arr xs => execEach fuel x xs body
        | v => stuck s!"foreach over {vTag v}"
    | .usingScope x dispose async body => do
        let r ← tryCatch (do let f ← exec fuel body; pure (Except.ok f)) (fun e => pure (Except.error e))
        let v ← getVar x
        let _ ← doEffect dispose async [v]
        match r with
        | .ok f => pure f
        | .error e => throw e
where
  execSeq : Nat → List S → M Flow
    | _, [] => pure .normal
    | fuel, s :: rest => do
        let flow ← exec fuel s
        match flow with
        | .normal => execSeq fuel rest
        | other => pure other
  execLoop : Nat → E → S → S → M Flow
    | 0, _, _, _ => stuck "fuel"
    | fuel + 1, c, body, step => do
        match ← evalE c with
        | .bool false => pure .normal
        | .bool true =>
          let flow ← exec fuel body
          match flow with
          | .normal | .cont =>
            let flow2 ← exec fuel step
            match flow2 with
            | .normal => execLoop fuel c body step
            | other => pure other
          | .brk => pure .normal
          | other => pure other
        | v => stuck s!"loop condition {vTag v}"
  execEach : Nat → String → List V → S → M Flow
    | _, _, [], _ => pure .normal
    | 0, _, _, _ => stuck "fuel"
    | fuel + 1, x, v :: rest, body => do
        putVar x v
        let flow ← exec fuel body
        match flow with
        | .normal | .cont => execEach fuel x rest body
        | .brk => pure .normal
        | other => pure other

/-- The input tokens of the oracle: `s:HEX`, `i:N`, `c:N`, `b:0|1`, `a:N,N,...` (char[]), `A:HEX,HEX,...` (string[];
`A:-` is the empty array), `q:HEX` (the query string of the HTTP request), `L:` (SqlColumn lists). -/
def decodeTok (tok : String) : Except String V :=
  let v := String.ofList (tok.toList.drop 2)
  match String.ofList (tok.toList.take 2) with
  | "s:" => .ok (.str (unhex v))
  | "i:" => match v.toInt? with
      | some n => .ok (.int n)
      | none => .error s!"bad int {tok}"
  | "c:" => match v.toNat? with
      | some n => .ok (.chr n)
      | none => .error s!"bad char {tok}"
  | "u:" => match v.toInt? with
      | some n => .ok (.int n)
      | none => .error s!"bad uint {tok}"
  | "b:" => .ok (.bool (v == "1"))
  | "P:" => .ok (.str "database")
  | "q:" => match parseQuery (unhex v) with
      | .ok q => .ok q
      | .error _ => .error s!"query outside the model {tok}"
  | "A:" => if v == "-" then .ok (.arr []) else .ok (.arr ((String.splitOn v ",").map fun h => V.str (unhex h)))
  | "L:" =>
      if v.isEmpty then .ok (.list []) else
      .ok (.list ((String.splitOn v ";").map fun item =>
        match String.splitOn item "." with
        | [n, t, bl] => V.obj [("Name", .str (unhex n)), ("SqlType", .str (unhex t)), ("Nullable", .bool (bl == "1"))]
        | _ => V.unit))
  | "a:" => if v.isEmpty then .ok (.arr []) else
      .ok (.arr (((String.splitOn v ",").map (fun n => V.chr (n.toNat?.getD 0)))))
  | _ => .error s!"bad token {tok}"

/-- A host response token: `i:N` or `s:HEX` or `b:0|1` or `n:` (no value). -/
def decodeHost (tok : String) : Except String V :=
  if tok == "n:" then .ok .unit else decodeTok tok

/-- The mutant of a kernel body (WG-6542 mutation check): every literal is changed (ints and chars by one, strings
get a suffix, bools flip), so a check that discriminates must disagree on the recorded cases. -/
def mutV : V → V
  | .int n => .int (n + 1)
  | .chr c => .chr (c + 1)
  | .str s => .str (s ++ "#")
  | .bool b => .bool (!b)
  | v => v

def mutPat : Pat → Pat
  | .const v => .const (mutV v)
  | p => p

mutual
def mutE : E → E
  | .lit v => .lit (mutV v)
  | .var x => .var x
  | .bin op a b => .bin op (mutE a) (mutE b)
  | .not a => .not (mutE a)
  | .toInt a => .toInt (mutE a)
  | .cond c t f => .cond (mutE c) (mutE t) (mutE f)
  | .call fn args => .call fn (mutEs args)
  | .field n e => .field n (mutE e)
  | .arrOf xs => .arrOf (mutEs xs)
  | .toStr e => .toStr (mutE e)
  | .index a i => .index (mutE a) (mutE i)
  | .arrNew z l => .arrNew z (mutE l)
  | .mk ns vs => .mk ns (mutEs vs)
  | .out x none => .out x none
  | .out x (some i) => .out x (some (mutE i))
  | .effect k a args => .effect k a (mutEs args)
  | .await e => .await (mutE e)
  | .matchArms s ps vs => .matchArms (mutE s) (ps.map mutPat) (mutEs vs)
def mutEs : List E → List E
  | [] => []
  | e :: rest => mutE e :: mutEs rest
end

mutual
def mutS : S → S
  | .assign x e => .assign x (mutE e)
  | .setIdx x i e => .setIdx x (mutE i) (mutE e)
  | .seq ss => .seq (mutSs ss)
  | .ite c t f => .ite (mutE c) (mutS t) (mutS f)
  | .loop c b st => .loop (mutE c) (mutS b) (mutS st)
  | .forEach x c b => .forEach x (mutE c) (mutS b)
  | .brk => .brk
  | .cont => .cont
  | .ret e => .ret (mutE e)
  | .throw e => .throw (mutE e)
  | .setField x f e => .setField x f (.bin "Add" (mutE e) (.lit (.str "#")))
  | .eval e => .eval (mutE e)
  | .usingScope x d a b => .usingScope x d a (mutS b)
  | .skip => .skip
def mutSs : List S → List S
  | [] => []
  | s :: rest => mutS s :: mutSs rest
end

end CsharpExport.Kernel
