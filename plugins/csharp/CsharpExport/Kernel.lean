import CsharpExport.Model
import CsharpExport.Regex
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

Effects (`E.effect`) include SQLite statements, connection operations and console writes. The trace records them in
order. Queries consume host answers. A successful console write records the text and the host newline and returns
unit. `await` is the sequential case of continuation passing: every await is a
sequence point at which the awaited task, already completed by the host, resumes the body (or rethrows its fault).
Interleaving of tasks (an un-awaited call of an async member, `Task.WhenAll`) is refused by the translation.

The library models (`model`) are the .NET members the translation calls. Each has agreement evidence: the same member
run by the pinned runtime on recorded cases (`models.cases.tsv`, `plugins/csharp/agreement`). Domain: ASCII text (the
corpus's SQL and identifiers), which the cases cover; `Char.ToUpperInvariant` outside ASCII is stuck, not modelled.
-/
namespace CsharpExport.Kernel

/-- The fuel of a run: it bounds the nesting and the loops; running out is stuck, never a value. -/
def fuelFor : Nat := 200000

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
  | dbl (x : Float)
  /-- A reference to a heap object (a `List<T>` or a `Dictionary<K,V>`): the object has an identity, so a query that
  holds it sees a later change (WG-6691). -/
  | ref (n : Nat)
  /-- A boxed local variable: only ever an entry of the environment. A local that a lambda captures is a heap cell
  shared by the lambda and the enclosing body (WG-6691). -/
  | cell (n : Nat)
  /-- The state of a heap `List<T>`: its version (every change bumps it, as the runtime's enumerator checks) and items. -/
  | lobj (ver : Nat) (xs : List V)
  /-- The state of a heap `Dictionary<K,V>`: its version and entries in insertion order. -/
  | dobj (ver : Nat) (es : List (V × V))
  /-- A delegate: the translated lambda or method it runs and the captured cells (by name). -/
  | clo (fn : String) (cap : List (String × V))
  /-- A deferred LINQ sequence: the operator, its source, its delegates and its fixed arguments. -/
  | lazy (op : String) (src : V) (fns : List V) (extra : List V)
  /-- One `IGrouping<K,E>`: the key and the items in source order. -/
  | grp (key : V) (items : List V)
  /-- A `System.Type`, by its full name (`typeof`, a reflected type). -/
  | typ (name : String)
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
  /-- `not p`: matches when `p` does not (it binds nothing). -/
  | neg (p : Pat)
  | and (p q : Pat)
  | or (p q : Pat)
  /-- A relational pattern (`> c`, `<= c`...): the operator's name and the constant. -/
  | rel (op : String) (c : V)
  /-- A type test on the kernel's own values: `string`, `char`, `bool`, or `nonnull` (a reference of the operand's own type). -/
  | ty (t : String)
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
  | coalesce (a b : E)
  | callFn (doc : String) (args : List E)
  /-- A lambda or method group as a value: the translated function and the variables it captures (boxed cells). -/
  | lam (fn : String) (caps : List String)
  /-- The invocation of a delegate value. -/
  | invoke (f : E) (args : List E)
  /-- `e is pattern`: a match binds the pattern's variables in the scope that follows. -/
  | isPat (e : E) (p : Pat)
  /-- A static field: its state is a fact of the host (`static:DOC`), changed by `S.setStatic`. -/
  | static (doc : String)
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
  /-- The declaration of a captured local: a fresh cell, so each execution (each loop iteration) has its own variable. -/
  | declBox (x : String) (e : E)
  /-- `try`/`catch`/`finally`: each clause is the full name of the exception type it catches, the variable it declares and
  its handler; the thrown exception is bound as `$exn` for a rethrow (`throw;`). -/
  | tryCatch (body : S) (catches : List (String × Option String × S)) (fin : Option S)
  | setStatic (doc : String) (e : E)
  /-- The scope of a `switch` statement: a `break` in it leaves the switch, not the enclosing loop. -/
  | switchScope (body : S)
  | skip
  deriving Inhabited

abbrev Env := List (String × V)

/-- What the body can fail with: a C# exception (the .NET type's name) or a stuck kernel. -/
inductive Fail where
  | thrown (name : String)
  | stuck (msg : String)

/-- A translated member the body calls: its parameters, its body, whether it is a constructor (its result is `this`)
and whether it is `async` (its result is a completed task). -/
structure FnDef where
  params : List String
  body : S
  ctor : Bool
  isAsync : Bool

structure St where
  env : Env
  host : List V
  trace : List String
  fns : List (String × FnDef) := []
  facts : List (String × V) := []
  /-- The heap: variable cells and objects (`lobj`, `dobj`). -/
  heap : Array V := #[]
  /-- Deferred generator providers and their registered output actions for one fresh driver run. -/
  sourceOutputs : List (V × V) := []

abbrev M := ExceptT Fail (StateM St)

def lookupVar (env : Env) (x : String) : Option V := (env.find? (·.1 == x)).map (·.2)

/-- Sets a field of an object's field list (a new field is added). -/
def setFieldIn (fs : List (String × V)) (field : String) (v : V) : List (String × V) :=
  if fs.any (·.1 == field) then fs.map (fun p => if p.1 == field then (field, v) else p) else fs ++ [(field, v)]

def setVar (env : Env) (x : String) (v : V) : Env :=
  if env.any (·.1 == x) then env.map (fun p => if p.1 == x then (x, v) else p) else env ++ [(x, v)]

def stuck {α : Type} (m : String) : M α := throw (.stuck m)

def thrownM {α : Type} (n : String) : M α := throw (.thrown n)

/-- The heap object or cell at an index. -/
def heapGet (n : Nat) : M V := do
  match (← get).heap[n]? with
  | some v => pure v
  | none => stuck s!"dangling reference {n}"

def heapAlloc (v : V) : M Nat := do
  let s ← get
  set { s with heap := s.heap.push v }
  pure s.heap.size

def heapSet (n : Nat) (v : V) : M Unit := do
  let s ← get
  if n < s.heap.size then set { s with heap := s.heap.setIfInBounds n v } else stuck s!"dangling reference {n}"

/-- The state of a static field. The host states its initial value (`static:DOC`); a collection it states becomes an
object of the heap on first use, so that every reader shares it. -/
def getStatic (doc : String) : M V := do
  let key := "static:" ++ doc
  match (← get).facts.lookup key with
  | none => stuck s!"the host states no initial value of the static field {doc}"
  | some (.dobj ver es) => do
      let n ← heapAlloc (.dobj ver es)
      modify fun s => { s with facts := setFieldIn s.facts key (.ref n) }
      pure (.ref n)
  | some (.list xs) => do
      let n ← heapAlloc (.lobj 0 xs)
      modify fun s => { s with facts := setFieldIn s.facts key (.ref n) }
      pure (.ref n)
  | some v => pure v

def putStatic (doc : String) (v : V) : M Unit :=
  modify fun s => { s with facts := setFieldIn s.facts ("static:" ++ doc) v }

/-- A variable's value: a boxed local is read through its cell. -/
def getVar (x : String) : M V := do
  match lookupVar (← get).env x with
  | some (.cell n) => heapGet n
  | some v => pure v
  | none => stuck s!"unbound {x}"

/-- Assigns a variable: a boxed local is written through its cell (so every closure that captured it sees the value). -/
def putVar (x : String) (v : V) : M Unit := do
  match lookupVar (← get).env x with
  | some (.cell n) => heapSet n v
  | _ => modify fun s => { s with env := setVar s.env x v }

/-- Declares a captured local: a fresh cell holding the value. -/
def declCell (x : String) (v : V) : M Unit := do
  let n ← heapAlloc v
  modify fun s => { s with env := setVar s.env x (.cell n) }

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

/-! ### Strings: white space

`char.IsWhiteSpace` for a UTF-16 code unit: U+0009 to U+000D, U+0020, U+0085, U+00A0, U+1680, U+2000 to U+200A,
U+2028, U+2029, U+202F, U+205F, U+3000 (the Unicode categories Zs, Zl and Zp and the control characters the runtime
adds). `Trim` and `TrimStart` remove it from the ends. A character outside the basic plane is never white space. -/

def isWhiteSpace (c : Char) : Bool :=
  let n := c.toNat
  (9 ≤ n && n ≤ 13) || n == 32 || n == 0x85 || n == 0xA0 || n == 0x1680 || (0x2000 ≤ n && n ≤ 0x200A)
    || n == 0x2028 || n == 0x2029 || n == 0x202F || n == 0x205F || n == 0x3000

def trimStart (s : String) : String := String.ofList (s.toList.dropWhile isWhiteSpace)

def trimEnd (s : String) : String := String.ofList ((s.toList.reverse.dropWhile isWhiteSpace).reverse)

/-- `String.Split(char[], options)`: the pieces between the separators; `RemoveEmptyEntries` (1) drops empty pieces,
`TrimEntries` (2) trims each piece first (white space as `char.IsWhiteSpace`), `None` (0) keeps them. The input `""` is
one empty piece. -/
def splitOn (s : String) (seps : List Nat) (opt : Int) : Except Fail V :=
  if opt < 0 || opt > 3 then .error (.stuck s!"split options {opt}") else
  let step : (List String × String) → Char → (List String × String) := fun (acc, cur) c =>
    if seps.contains c.toNat then (acc ++ [cur], "") else (acc, cur ++ c.toString)
  let (done, last) := s.toList.foldl step ([], "")
  let pieces := done ++ [last]
  let trimmed := if opt / 2 % 2 == 1 then pieces.map (fun p => trimEnd (trimStart p)) else pieces
  let kept := if opt % 2 == 1 then trimmed.filter (· != "") else trimmed
  .ok (.arr (kept.map V.str))

/-- The output encoding, shared with the oracle (`Enc` in exporter Program.cs). -/
def hexByte (b : UInt8) : String :=
  let d := Nat.toDigits 16 b.toNat
  String.ofList (if d.length == 1 then '0' :: d else d)

def hexOf (s : String) : String := String.join (s.toUTF8.toList.map hexByte)

/-- Sixteen hex digits (a double's IEEE bits). -/
def hex16 (n : Nat) : String :=
  let d := Nat.toDigits 16 n
  String.ofList (List.replicate (16 - d.length) '0' ++ d)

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
  | .dbl x => "f:" ++ hex16 x.toBits.toNat
  | .ref n => "ref:" ++ toString n
  | .typ n => "y:" ++ hexOf n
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
  | .task _ _ => "task" | .null => "null" | .unit => "unit" | .dbl _ => "double"
  | .ref _ => "reference" | .cell _ => "cell" | .lobj _ _ => "list object" | .dobj _ _ => "dictionary object"
  | .clo _ _ => "delegate" | .lazy _ _ _ _ => "sequence" | .grp _ _ => "grouping" | .typ _ => "type"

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

/-- The whitespace of `NumberStyles.AllowLeadingWhite` and `AllowTrailingWhite`. -/
def isNumWs (c : Char) : Bool := c.toNat == 32 || (9 ≤ c.toNat && c.toNat ≤ 13)

/-- `long.TryParse(s, out v)` (the current culture, here the invariant one; `NumberStyles.Integer`): optional white
space, an optional sign, ASCII digits, optional white space; the value is 0 on failure. Characters outside printable
ASCII and white space are outside the model. -/
def tryParseInt64 (s : String) : Except Fail V :=
  if !s.all (fun c => isNumWs c || (32 < c.toNat && c.toNat < 127)) then .error (.stuck "long.TryParse outside ASCII") else
  let t := ((s.toList.dropWhile isNumWs).reverse.dropWhile isNumWs).reverse
  let (neg, digits) := match t with
    | '-' :: r => (true, r)
    | '+' :: r => (false, r)
    | r => (false, r)
  if digits.isEmpty || !digits.all Char.isDigit then .ok (.tup [.bool false, .int 0]) else
  match (String.ofList digits).toNat? with
  | some n =>
    let v : Int := if neg then -(n : Int) else (n : Int)
    if v < -9223372036854775808 || v > 9223372036854775807 then .ok (.tup [.bool false, .int 0])
    else .ok (.tup [.bool true, .int v])
  | none => .ok (.tup [.bool false, .int 0])

/-! ### Doubles: IEEE 754 binary64

A double is Lean's `Float`, the machine's binary64 (division is the correctly rounded IEEE operation). `ratToFloat`
reads a decimal literal exactly (the nearest double, ties to even). `shortest` is the shortest decimal digit string
that reads back as the same double, the nearest such string when several are as short (Steele and White, in the form
of Burger and Dybvig), and `formatDouble` is `double.ToString()` of the runtime: those digits, in fixed notation, or in
scientific notation (`E+17`, `E-05`) when the decimal point is more than 17 places to the right of the first digit or
more than 3 places to the left of it (the runtime writes 1E+15 in full and 1E+17 as `1E+17`; the boundary is recorded by
the agreement cases). The culture supplies the decimal separator and the negative sign (stated facts of
the host). Subnormal and non-finite values are outside the model (stuck). -/

/-- The double nearest to `num / den` (ties to even), for results in the normal range. -/
def ratToFloat (num den : Nat) : Option Float :=
  if den == 0 then none else
  if num == 0 then some 0.0 else
  let two52 : Nat := 2 ^ 52
  let two53 : Nat := 2 ^ 53
  -- the integer quotient and remainder of num * 2^s / den, for a signed shift s
  let quo (s : Int) : Nat × Nat × Nat :=
    if s ≥ 0 then
      let n := num * 2 ^ s.toNat
      (n / den, n % den, den)
    else
      let d := den * 2 ^ (-s).toNat
      (num / d, num % d, d)
  let s0 : Int := 52 - (Nat.log2 num : Int) + (Nat.log2 den : Int)
  let rec fit : Nat → Int → Option (Int × Nat × Nat × Nat)
    | 0, _ => none
    | f + 1, s =>
      let (q, r, d) := quo s
      if q < two52 then fit f (s + 1)
      else if q ≥ two53 then fit f (s - 1)
      else some (s, q, r, d)
  match fit 8 s0 with
  | none => none
  | some (s, q, r, d) =>
    let up := 2 * r > d || (2 * r == d && q % 2 == 1)
    let mant := if up then q + 1 else q
    -- the result is mant * 2^(-s): normal when its exponent stays in range
    let ex : Int := (Nat.log2 mant : Int) - s
    if ex < -1022 || ex > 1023 then none else
    some (Float.scaleB (Float.ofNat mant) (-s))

/-- A decimal literal's invariant text (`60`, `0.1`, `1E-05`, with an optional sign) as a double. -/
def parseDoubleText (t : String) : Option Float :=
  let (neg, body) := match t.toList with
    | '-' :: r => (true, r)
    | '+' :: r => (false, r)
    | r => (false, r)
  let (mant, ex) := match (String.ofList body).splitOn "E" with
    | [m] => (m, some (0 : Int))
    | [m, e] => (m, e.toInt?)
    | _ => ("", none)
  match ex with
  | none => none
  | some ex =>
    let (ip, fp) := match mant.splitOn "." with
      | [a] => (a, "")
      | [a, b] => (a, b)
      | _ => ("", "x")
    let digits := ip ++ fp
    if digits.isEmpty || !digits.all Char.isDigit || !fp.all Char.isDigit then none else
    match digits.toNat? with
    | none => none
    | some n =>
      let e10 : Int := ex - fp.length
      let v := if e10 ≥ 0 then ratToFloat (n * 10 ^ e10.toNat) 1 else ratToFloat n (10 ^ (-e10).toNat)
      v.map fun x => if neg then -x else x

/-- The shortest digits `d1 d2 ...` and the scale `k` of a positive normal double `m * 2^e` (value = 0.d1d2... * 10^k). -/
def shortest (m : Nat) (e : Int) : List Nat × Int :=
  let even := m % 2 == 0
  let isPow2 := m == 2 ^ 52
  let (r, s, mp, mm) : Nat × Nat × Nat × Nat :=
    if e ≥ 0 then
      let be := 2 ^ e.toNat
      if !isPow2 then (m * be * 2, 2, be, be) else (m * be * 4, 4, be * 2, be)
    else
      let be := 2 ^ (-e).toNat
      if !isPow2 || e == -1074 then (m * 2, be * 2, 1, 1) else (m * 4, be * 4, 2, 1)
  -- scale the interval by 10^k
  let scaled (k : Int) : Nat × Nat × Nat × Nat :=
    if k ≥ 0 then (r, s * 10 ^ k.toNat, mp, mm)
    else let t := 10 ^ (-k).toNat; (r * t, s, mp * t, mm * t)
  let tooBig (k : Int) : Bool :=
    let (r', s', mp', _) := scaled k
    if even then r' + mp' ≥ s' else r' + mp' > s'
  let k0 : Int := ((e + 52) * 30103) / 100000
  let rec up : Nat → Int → Int
    | 0, k => k
    | f + 1, k => if tooBig k then up f (k + 1) else k
  let rec down : Nat → Int → Int
    | 0, k => k
    | f + 1, k => if !tooBig (k - 1) then down f (k - 1) else k
  let k := down 400 (up 400 k0)
  let (r1, s1, mp1, mm1) := scaled k
  let rec gen : Nat → Nat → Nat → Nat → List Nat → List Nat
    | 0, _, _, _, acc => acc.reverse
    | f + 1, r', mp', mm', acc =>
      let r10 := r' * 10
      let d := r10 / s1
      let r2 := r10 % s1
      let mp2 := mp' * 10
      let mm2 := mm' * 10
      let tc1 := if even then r2 ≤ mm2 else r2 < mm2
      let tc2 := if even then r2 + mp2 ≥ s1 else r2 + mp2 > s1
      if !tc1 && !tc2 then gen f r2 mp2 mm2 (d :: acc)
      else
        let last := if tc1 && !tc2 then d else if !tc1 && tc2 then d + 1 else if r2 * 2 < s1 then d else d + 1
        (last :: acc).reverse
  (gen 40 r1 mp1 mm1 [], k)

/-- `double.ToString()` with the culture's decimal separator and negative sign. -/
def formatDouble (x : Float) (dec neg : String) : Except Fail V :=
  if x.isNaN || x.isInf then .error (.stuck "double.ToString of NaN or infinity (culture symbols not modelled)") else
  let bits := x.toBits.toNat
  let sign := bits / 2 ^ 63
  let expBits : Nat := (bits / 2 ^ 52) % 2048
  let frac := bits % 2 ^ 52
  let sgn := if sign == 1 then neg else ""
  if expBits == 0 then
    if frac == 0 then .ok (.str (sgn ++ "0")) else .error (.stuck "subnormal double outside the model")
  else
    let (ds, k) := shortest (frac + 2 ^ 52) ((expBits : Int) - 1075)
    let digs := String.join (ds.map toString)
    let n : Int := ds.length
    let body :=
      if k > 17 || k < -3 then
        let first := String.ofList (digs.toList.take 1)
        let rest := String.ofList (digs.toList.drop 1)
        let ex := k - 1
        let exs := toString ex.natAbs
        first ++ (if rest.isEmpty then "" else dec ++ rest) ++ "E" ++ (if ex < 0 then neg else "+")
          ++ (if exs.length < 2 then "0" ++ exs else exs)
      else if k ≤ 0 then "0" ++ dec ++ String.ofList (List.replicate (-k).toNat '0') ++ digs
      else if k ≥ n then digs ++ String.ofList (List.replicate (k - n).toNat '0')
      else String.ofList (digs.toList.take k.toNat) ++ dec ++ String.ofList (digs.toList.drop k.toNat)
    .ok (.str (sgn ++ body))


/-! ### Strings: comparison, search, case

The comparisons of the runtime are ordinal on UTF-16 code units. Members that take a `StringComparison` say which; the
members that do not (and the culture overloads, `StringComparison.CurrentCulture`, `InvariantCulture` and their
`IgnoreCase` forms) depend on the process's culture. The assumption, stated as the host fact `culture.compare`, is the
runtime's invariant globalization mode: then every culture-sensitive comparison, search and casing is the ordinal one
(case mapping: the simple invariant mapping, ASCII in the model). A call without that fact is stuck, never a guess. -/

/-- The UTF-16 code units of a string. -/
def utf16 (s : String) : List Nat :=
  s.toList.flatMap fun c =>
    let n := c.toNat
    if n < 0x10000 then [n] else
    let m := n - 0x10000
    [0xD800 + m / 1024, 0xDC00 + m % 1024]

/-- Lexicographic order of code unit lists (ordinal). -/
def cmpUnits : List Nat → List Nat → Ordering
  | [], [] => .eq
  | [], _ => .lt
  | _, [] => .gt
  | a :: as, b :: bs => if a < b then .lt else if a > b then .gt else cmpUnits as bs

def ordinalCmp (a b : String) : Ordering := cmpUnits (utf16 a) (utf16 b)

/-- The fact that makes culture-sensitive string operations the ordinal ones. -/
def cultureFact : String := "invariant-globalization"

def cultureOk (fact : V) : Bool := match fact with | .str s => s == cultureFact | _ => false

def asciiUpper (c : Char) : Char := if 'a' ≤ c && c ≤ 'z' then Char.ofNat (c.toNat - 32) else c
def asciiLower (c : Char) : Char := if 'A' ≤ c && c ≤ 'Z' then Char.ofNat (c.toNat + 32) else c

def isAscii (s : String) : Bool := s.toList.all fun (c : Char) => c.toNat < 128

def isPrefixOfL : List Char → List Char → Bool
  | [], _ => true
  | _, [] => false
  | a :: as, b :: bs => a == b && isPrefixOfL as bs

/-- The first index at which `pat` occurs in `s` at or after `from` (code unit positions; BMP in the model). -/
def indexOfFrom (s pat : List Char) (start : Nat) : Option Nat :=
  let rec go : Nat → Nat → List Char → Option Nat
    | 0, _, _ => none
    | f + 1, i, rest => if isPrefixOfL pat rest then some i else match rest with | [] => none | _ :: t => go f (i + 1) t
  go (s.length + 1) start (s.drop start)

/-- The comparison of a `StringComparison` value and the culture fact: `ordinal` (value 4), `ordinal ignore case` (5);
the culture values 0 to 3 are the ordinal ones under the stated culture fact. Returns whether to ignore case. -/
def comparisonMode (cmp : Int) (fact : V) : Except Fail Bool :=
  if cmp == 4 then .ok false else if cmp == 5 then .ok true
  else if 0 ≤ cmp && cmp ≤ 3 then
    if cultureOk fact then .ok (cmp == 1 || cmp == 3)
    else .error (.stuck "a culture-sensitive comparison without the stated culture (host fact culture.compare)")
  else .error (.thrown "ArgumentException")

def foldCase (ic : Bool) (s : String) : Except Fail (List Char) :=
  if ic && !isAscii s then .error (.stuck "case-insensitive comparison outside ASCII") else
  .ok (if ic then s.toList.map asciiLower else s.toList)

/-- The strings of a null-checked pair (`null` argument: `ArgumentNullException`). -/
def strArg (v : V) : Except Fail String :=
  match v with
  | .str s => .ok s
  | .null => .error (.thrown "ArgumentNullException")
  | o => .error (.stuck s!"string expected {vTag o}")

/-- The elements of a `Join` source, as the runtime's `ToString` shows them (invariant digits). -/
def joinPiece : V → Except Fail String
  | .str s => .ok s
  | .chr c => .ok (Char.ofNat c).toString
  | .int n => .ok (toString n)
  | .bool b => .ok (if b then "True" else "False")
  | .null => .ok ""
  | o => .error (.stuck s!"string.Join of {vTag o}")

/-- The top-level, comma-separated pieces of a documentation id's parameter list or type argument list. -/
def topSplit (s : String) : List String :=
  let rec go : List Char → Nat → String → List String → List String
    | [], _, cur, acc => (acc ++ [cur])
    | c :: rest, d, cur, acc =>
      if c == '{' || c == '(' || c == '[' then go rest (d + 1) (cur.push c) acc
      else if c == '}' || c == ')' || c == ']' then go rest (d - 1) (cur.push c) acc
      else if c == ',' && d == 0 then go rest d "" (acc ++ [cur])
      else go rest d (cur.push c) acc
  if s.isEmpty then [] else go s.toList 0 "" []

/-- The parameter types of a documentation id (empty when it has no parameter list). -/
def docParams (d : String) : List String :=
  match d.splitOn "(" with
  | _ :: rest =>
    let inner := "(".intercalate rest
    topSplit (String.ofList (inner.toList.take (inner.length - 1)))
  | [] => []

/-- A value wrapped to a fixed-width integer type (the unchecked arithmetic of the compiler's default). -/
def wrapTo (bits : Nat) (signed : Bool) (n : Int) : Int :=
  let m : Int := 2 ^ bits
  let r := n % m
  if signed && r ≥ m / 2 then r - m else r

/-- Integer division truncating toward zero; zero divides to `DivideByZeroException`, the smallest value over minus one
to `OverflowException`. -/
def arithDivide (bits : Nat) (a b : V) : Except Fail V := do
  let x ← asInt a
  let y ← asInt b
  if y == 0 then .error (.thrown "DivideByZeroException")
  else if y == -1 && x == -(2 ^ (bits - 1) : Int) then .error (.thrown "OverflowException")
  else pure (.int (Int.tdiv x y))

def arithBits (ty : String) : Option (Nat × Bool) :=
  match ty with
  | "System.Int32" => some (32, true)
  | "System.Int64" => some (64, true)
  | "System.UInt32" => some (32, false)
  | _ => none

/-- `OP:Add(System.Int32)` and the like: the wrapping `+`, `-`, `*` and the remainder of the integer types. -/
def arithModel (name : String) (args : List V) : Option (Except Fail V) :=
  match args with
  | [a, b] =>
    let op := String.ofList ((name.toList.drop 3).takeWhile (· != '('))
    let ty := String.ofList (((name.toList.dropWhile (· != '(')).drop 1).takeWhile (· != ')'))
    if !name.startsWith "OP:" then none else
    match arithBits ty with
    | some (bits, signed) =>
      if op == "Add" then some (do pure (.int (wrapTo bits signed ((← asInt a) + (← asInt b)))))
      else if op == "Subtract" then some (do pure (.int (wrapTo bits signed ((← asInt a) - (← asInt b)))))
      else if op == "Multiply" then some (do pure (.int (wrapTo bits signed ((← asInt a) * (← asInt b)))))
      else if op == "Remainder" then
        some (do
          let x ← asInt a
          let y ← asInt b
          if y == 0 then .error (.thrown "DivideByZeroException")
          else if signed && y == -1 && x == -(2 ^ (bits - 1) : Int) then .error (.thrown "OverflowException")
          else pure (.int (Int.tmod x y)))
      else none
    | none => none
  | _ => none

/-- Lifts a failure of the pure models into the same type (an `Except Fail` is its own). -/
def liftExc {α : Type} (r : Except Fail α) : Except Fail α := r

/-- The exception type a `System.*Exception` constructor makes (the oracle compares the type's name). -/
def exnCtorName (name : String) : Option String :=
  if !name.startsWith "M:System." then none else
  match name.splitOn ".#ctor" with
  | t :: _ :: _ =>
    match (t.splitOn ".").getLast? with
    | some last => if last.endsWith "Exception" then some last else none
    | none => none
  | _ => none

/-- The base chain of an exception type of the models, by its short name: the full names, the type itself first. A catch
clause catches an exception whose chain holds its type. The chains are checked against the runtime (`EXN:` models). -/
def exnChain (n : String) : Option (List String) :=
  let sys := fun (x : String) => "System." ++ x
  let se := [sys "SystemException", sys "Exception"]
  match n with
  | "Exception" => some [sys "Exception"]
  | "SystemException" => some se
  | "ArgumentException" | "InvalidOperationException" | "FormatException" | "ArithmeticException"
  | "IndexOutOfRangeException" | "NullReferenceException" | "InvalidCastException" | "NotSupportedException"
  | "NotImplementedException" | "TypeLoadException" => some (sys n :: se)
  | "ArgumentNullException" | "ArgumentOutOfRangeException" => some (sys n :: sys "ArgumentException" :: se)
  | "ObjectDisposedException" => some (sys n :: sys "InvalidOperationException" :: se)
  | "OverflowException" | "DivideByZeroException" => some (sys n :: sys "ArithmeticException" :: se)
  | "KeyNotFoundException" => some ("System.Collections.Generic.KeyNotFoundException" :: se)
  | "SwitchExpressionException" =>
    some ("System.Runtime.CompilerServices.SwitchExpressionException" :: sys "InvalidOperationException" :: se)
  | "DllNotFoundException" | "EntryPointNotFoundException" => some (sys n :: sys "TypeLoadException" :: se)
  | "RegexParseException" => some ("System.Text.RegularExpressions.RegexParseException" :: sys "ArgumentException" :: se)
  | "FileNotFoundException" => some ("System.IO.FileNotFoundException" :: "System.IO.IOException" :: se)
  | _ => none

/-! ### Regular expressions (the .NET dialect of the shared engine, `CsharpExport.Rx`) -/

/-- A `Regex` value: its pattern and options. -/
def rxValue (pat : String) (opts : Int) : V := .obj [("$opt", .int opts), ("$re", .str pat)]

/-- The UTF-16 units of an ASCII string; a non-ASCII text is refused by name. -/
def rxUnits (s : String) : Except Fail (List Nat) :=
  let us := s.toList.map Char.toNat
  if us.any (· ≥ 128) then .error (.stuck "regex.refused.non-ascii") else .ok us

/-- The parsed pattern of a `Regex` value. `fact` is the culture the host states (null when it states none): an
`IgnoreCase` pattern without `CultureInvariant` depends on it. -/
def rxCompile (re : V) (fact : V) (mutant : Bool := false) : Except Fail (Rx.Parsed × Noema.Program) :=
  match re with
  | .obj [("$opt", .int opts), ("$re", .str pat)] =>
      match rxUnits pat with
      | .error e => .error e
      | .ok us =>
        if opts % 2 == 1 && (opts / 512) % 2 == 0 && !(cultureOk fact) then
          .error (.stuck "regex.refused.culture-not-stated")
        else
          match Rx.parse opts.toNat us with
          | .ok p => .ok (p, if mutant then Rx.progMutant else Rx.prog)
          | .error (.invalid _) => .error (.thrown "RegexParseException")
          | .error (.refused n) => .error (.stuck n)
  | .null => .error (.thrown "NullReferenceException")
  | v => .error (.stuck s!"regex expected {vTag v}")

def unitsStr (us : List Nat) : String := String.ofList (us.map Char.ofNat)

/-- A group of a match: its place and text; a group that took no part is the empty, unsuccessful group. -/
def rxGroup (us : List Nat) (c : Option (Nat × Nat)) : V :=
  match c with
  | some (s, e) =>
    .obj [("Index", .int s), ("Length", .int ((e : Int) - s)), ("Success", .bool true),
          ("Value", .str (unitsStr (Rx.textOf us (s, e))))]
  | none => .obj [("Index", .int 0), ("Length", .int 0), ("Success", .bool false), ("Value", .str "")]

/-- A `Match` of the captures of a scan (group 0 first), and the failed match (`Match.Empty`) for none. -/
def rxMatch (us : List Nat) (caps : Option Rx.Caps) : V :=
  let gs := match caps with
    | some cs => cs.map (rxGroup us)
    | none => [rxGroup us none]
  let g0 := gs.headD (rxGroup us none)
  match g0 with
  | .obj fs => .obj (fs ++ [("Groups", .list gs)])
  | v => v

/-- Runs an operation on a compiled pattern and an input text. -/
def rxWith (re fact input : V) (mutant : Bool) (k : Rx.Parsed → Noema.Program → List Nat → Except Fail V) : Except Fail V := do
  let (p, P) ← rxCompile re fact mutant
  match input with
  | .null => .error (.thrown "ArgumentNullException")
  | .str t => k p P (← rxUnits t)
  | v => .error (.stuck s!"string expected {vTag v}")

/-- The models of the operations of `Regex` over the engine. `mutant` runs the mutant engine (greedy and lazy exchanged). -/
def rxOps (mutant : Bool) (kind : String) (re fact input extra : V) : Except Fail V :=
  rxWith re fact input mutant fun p P us => do
    match kind with
    | "isMatch" =>
      match Rx.scanAt P p us 0 with
      | .error e => .error (.stuck e)
      | .ok r => pure (.bool r.isSome)
    | "match" =>
      match Rx.scanAt P p us 0 with
      | .error e => .error (.stuck e)
      | .ok r => pure (rxMatch us r)
    | "matches" =>
      match Rx.allMatches P p us with
      | .error e => .error (.stuck e)
      | .ok ms => pure (.list (ms.map fun c => rxMatch us (some c)))
    | "count" =>
      match Rx.allMatches P p us with
      | .error e => .error (.stuck e)
      | .ok ms => pure (.int ms.length)
    | "replace" =>
      match extra with
      | .null => .error (.thrown "ArgumentNullException")
      | .str r =>
        if r.toList.any (fun c => c == '$') then .error (.stuck "regex.refused.replacement-template") else
        match rxUnits r with
        | .error e => .error e
        | .ok rs =>
          match Rx.allMatches P p us with
          | .error e => .error (.stuck e)
          | .ok ms => pure (.str (unitsStr (Rx.replaceAll us rs ms)))
      | v => .error (.stuck s!"string expected {vTag v}")
    | "split" =>
      match Rx.allMatches P p us with
      | .error e => .error (.stuck e)
      | .ok ms => pure (.arr ((Rx.splitPieces us ms).map fun u => V.str (unitsStr u)))
    | k => .error (.stuck s!"regex operation {k}")

/-- The `Regex` constructor: the pattern must parse. -/
def rxNew (pat : V) (o : Int) (fact : V) : Except Fail V :=
  match pat with
  | .null => .error (.thrown "ArgumentNullException")
  | .str ps =>
    let re := rxValue ps o
    match rxCompile re fact with
    | .error e => .error e
    | .ok _ => pure re
  | v => .error (.stuck s!"string expected {vTag v}")

/-- The members of `System.Text.RegularExpressions` the models cover (WG-6696). Each takes the culture the host states
(null when none) as its last argument. -/
def rxModel (mutant : Bool) (name : String) (args : List V) : Option (Except Fail V) :=
  let pre := "M:System.Text.RegularExpressions.Regex."
  let o := "System.Text.RegularExpressions.RegexOptions"
  match args with
  | [pat, fact] =>
    if name == pre ++ "#ctor(System.String)" then some (rxNew pat 0 fact) else none
  | [a, b, fact] =>
    if name == pre ++ s!"#ctor(System.String,{o})" then some (match b with | .int n => rxNew a n fact | v => .error (.stuck s!"options expected {vTag v}"))
    else if name == pre ++ "IsMatch(System.String)" then some (rxOps mutant "isMatch" a fact b .null)
    else if name == pre ++ "Match(System.String)" then some (rxOps mutant "match" a fact b .null)
    else if name == pre ++ "Matches(System.String)" then some (rxOps mutant "matches" a fact b .null)
    else if name == pre ++ "Count(System.String)" then some (rxOps mutant "count" a fact b .null)
    else if name == pre ++ "Split(System.String)" then some (rxOps mutant "split" a fact b .null)
    else if name == pre ++ "IsMatch(System.String,System.String)" then some (do rxOps mutant "isMatch" (← rxNew b 0 fact) fact a .null)
    else if name == pre ++ "Match(System.String,System.String)" then some (do rxOps mutant "match" (← rxNew b 0 fact) fact a .null)
    else if name == pre ++ "Matches(System.String,System.String)" then some (do rxOps mutant "matches" (← rxNew b 0 fact) fact a .null)
    else if name == pre ++ "Split(System.String,System.String)" then some (do rxOps mutant "split" (← rxNew b 0 fact) fact a .null)
    else none
  | [a, b, c, fact] =>
    if name == pre ++ "Replace(System.String,System.String)" then some (rxOps mutant "replace" a fact b c)
    else if name == pre ++ "Replace(System.String,System.String,System.String)" then some (do rxOps mutant "replace" (← rxNew b 0 fact) fact a c)
    else if name == pre ++ s!"IsMatch(System.String,System.String,{o})" then some (do rxOps mutant "isMatch" (← rxNew b (← asInt c) fact) fact a .null)
    else if name == pre ++ s!"Match(System.String,System.String,{o})" then some (do rxOps mutant "match" (← rxNew b (← asInt c) fact) fact a .null)
    else if name == pre ++ s!"Matches(System.String,System.String,{o})" then some (do rxOps mutant "matches" (← rxNew b (← asInt c) fact) fact a .null)
    else none
  | [a, b, c, d, fact] =>
    if name == pre ++ s!"Replace(System.String,System.String,System.String,{o})" then
      some (do rxOps mutant "replace" (← rxNew b (← asInt d) fact) fact a c)
    else none
  | _ => none

/-- The members that read a match, a group or a collection of them, and the constants of `RegexOptions`. -/
def rxAccess (name : String) (args : List V) : Option (Except Fail V) :=
  let field (f : String) (v : V) : Except Fail V :=
    match v with
    | .obj fs => match fs.lookup f with
        | some x => pure x
        | none => .error (.stuck s!"no field {f}")
    | .null => .error (.thrown "NullReferenceException")
    | v => .error (.stuck s!"match expected {vTag v}")
  let count (v : V) : Except Fail V :=
    match v with
    | .list xs => pure (.int xs.length)
    | .null => .error (.thrown "NullReferenceException")
    | v => .error (.stuck s!"collection expected {vTag v}")
  let rxOr (a b : V) : Except Fail V := do
    let x ← asInt a
    let y ← asInt b
    pure (.int (Int.ofNat (x.toNat ||| y.toNat)))
  let rxAnd (a b : V) : Except Fail V := do
    let x ← asInt a
    let y ← asInt b
    pure (.int (Int.ofNat (x.toNat &&& y.toNat)))
  let optConst (n : Nat) : Option (Except Fail V) := some (pure (.int n))
  match name, args with
  | "P:System.Text.RegularExpressions.Capture.Value", [m] => some (field "Value" m)
  | "P:System.Text.RegularExpressions.Capture.Index", [m] => some (field "Index" m)
  | "P:System.Text.RegularExpressions.Capture.Length", [m] => some (field "Length" m)
  | "M:System.Text.RegularExpressions.Capture.ToString", [m] => some (field "Value" m)
  | "P:System.Text.RegularExpressions.Group.Success", [m] => some (field "Success" m)
  | "P:System.Text.RegularExpressions.Match.Groups", [m] => some (field "Groups" m)
  | "P:System.Text.RegularExpressions.GroupCollection.Count", [g] => some (count g)
  | "P:System.Text.RegularExpressions.MatchCollection.Count", [g] => some (count g)
  | "P:System.Text.RegularExpressions.GroupCollection.Item(System.Int32)", [g, i] =>
      some (match g, i with
        | .list xs, .int k => pure (if k < 0 || k ≥ (xs.length : Int) then rxGroup [] none else xs.getD k.toNat default)
        | .null, _ => .error (.thrown "NullReferenceException")
        | v, _ => .error (.stuck s!"groups expected {vTag v}"))
  | "P:System.Text.RegularExpressions.MatchCollection.Item(System.Int32)", [g, i] =>
      some (match g, i with
        | .list xs, .int k => if k < 0 || k ≥ (xs.length : Int) then .error (.thrown "ArgumentOutOfRangeException") else pure (xs.getD k.toNat default)
        | .null, _ => .error (.thrown "NullReferenceException")
        | v, _ => .error (.stuck s!"matches expected {vTag v}"))
  | "F:System.Text.RegularExpressions.RegexOptions.None", [] => optConst 0
  | "F:System.Text.RegularExpressions.RegexOptions.IgnoreCase", [] => optConst 1
  | "F:System.Text.RegularExpressions.RegexOptions.Multiline", [] => optConst 2
  | "F:System.Text.RegularExpressions.RegexOptions.ExplicitCapture", [] => optConst 4
  | "F:System.Text.RegularExpressions.RegexOptions.Compiled", [] => optConst 8
  | "F:System.Text.RegularExpressions.RegexOptions.Singleline", [] => optConst 16
  | "F:System.Text.RegularExpressions.RegexOptions.IgnorePatternWhitespace", [] => optConst 32
  | "F:System.Text.RegularExpressions.RegexOptions.RightToLeft", [] => optConst 64
  | "F:System.Text.RegularExpressions.RegexOptions.ECMAScript", [] => optConst 256
  | "F:System.Text.RegularExpressions.RegexOptions.CultureInvariant", [] => optConst 512
  | "F:System.Text.RegularExpressions.RegexOptions.NonBacktracking", [] => optConst 1024
  | "OP:Or(System.Text.RegularExpressions.RegexOptions)", [a, b] => some (rxOr a b)
  | "OP:And(System.Text.RegularExpressions.RegexOptions)", [a, b] => some (rxAnd a b)
  | "F:System.IntPtr.Zero", [] => some (pure (.int 0))
  | "OP:Or(System.Reflection.BindingFlags)", [a, b] => some (rxOr a b)
  | "F:System.Reflection.BindingFlags.IgnoreCase", [] => optConst 1
  | "F:System.Reflection.BindingFlags.DeclaredOnly", [] => optConst 2
  | "F:System.Reflection.BindingFlags.Instance", [] => optConst 4
  | "F:System.Reflection.BindingFlags.Static", [] => optConst 8
  | "F:System.Reflection.BindingFlags.Public", [] => optConst 16
  | "F:System.Reflection.BindingFlags.NonPublic", [] => optConst 32
  | "F:System.Reflection.BindingFlags.FlattenHierarchy", [] => optConst 64
  | _, _ => none

/-- A fresh Roslyn driver receives the ordered additional files as data. Provider construction
retains the actual delegates. The driver invokes them only after initialization succeeds. -/
def generatorModel (name : String) (args : List V) : Except Fail V :=
  match name, args with
  | "P:Microsoft.CodeAnalysis.IncrementalGeneratorInitializationContext.AdditionalTextsProvider", [ctx] =>
      match ctx with
      | .obj [("AdditionalTextsProvider", .arr files)] => pure (.arr files)
      | _ => .error (.stuck "missing additional texts")
  | "P:Microsoft.CodeAnalysis.AdditionalText.Path", [file] =>
      match file with
      | .obj fs =>
        match fs.lookup "Path" with
        | some (.str path) => pure (.str path)
        | _ => .error (.stuck "missing additional text path")
      | _ => .error (.stuck "additional text expected")
  | "M:Microsoft.CodeAnalysis.AdditionalText.GetText(System.Threading.CancellationToken)", [file, token] =>
      match file, token with
      | .obj fs, .obj [("IsCancellationRequested", .bool false)] =>
        match fs.lookup "Text" with
        | some (.str s) => pure (.obj [("Text", .str s)])
        | some .null => pure .null
        | _ => .error (.stuck "missing additional text content")
      | _, _ => .error (.stuck "GetText requires an additional file and an uncancelled token")
  | "M:Microsoft.CodeAnalysis.Text.SourceText.ToString", [source] =>
      match source with
      | .obj fs =>
        match fs.lookup "Text" with
        | some (.str s) => pure (.str s)
        | _ => .error (.stuck "missing source text")
      | .null => .error (.thrown "NullReferenceException")
      | _ => .error (.stuck "SourceText expected")
  | "M:Microsoft.CodeAnalysis.Text.SourceText.From(System.String,System.Text.Encoding,Microsoft.CodeAnalysis.Text.SourceHashAlgorithm)",
      [text, encoding, algorithm] =>
      match text, encoding, algorithm with
      | .str s, .obj [("WebName", .str "utf-8")], .int 1 =>
        pure (.obj [("Text", .str s), ("Encoding", encoding), ("ChecksumAlgorithm", algorithm)])
      | _, _, _ => .error (.stuck "SourceText.From requires a string, UTF8 and SourceHashAlgorithm.Sha1")
  | "M:Microsoft.CodeAnalysis.IncrementalValueProviderExtensions.Where``1(Microsoft.CodeAnalysis.IncrementalValuesProvider{Microsoft.CodeAnalysis.AdditionalText},System.Func{Microsoft.CodeAnalysis.AdditionalText,System.Boolean})",
      [src, pred] => pure (.lazy "generator.where" src [pred] [])
  | "M:Microsoft.CodeAnalysis.IncrementalValueProviderExtensions.Select``2(Microsoft.CodeAnalysis.IncrementalValuesProvider{Microsoft.CodeAnalysis.AdditionalText},System.Func{Microsoft.CodeAnalysis.AdditionalText,System.Threading.CancellationToken,System.String})",
      [src, sel] => pure (.lazy "generator.select" src [sel] [])
  | "M:Microsoft.CodeAnalysis.IncrementalValueProviderExtensions.Collect``1(Microsoft.CodeAnalysis.IncrementalValuesProvider{System.String})",
      [src] => pure (.lazy "generator.collect" src [] [])
  | _, _ => .error (.stuck s!"no model for {name}/{args.length}")

/-- The receiver type shared by the query argument codec and the indexer model. -/
def queryCollectionType : String := "Microsoft.AspNetCore.Http.IQueryCollection"

/-- The library models. The name is the .NET member's documentation id (or `OP:` for an operator). A member with `out`
parameters answers a `tup` of its value and its `out` values. -/
def model (name : String) (args : List V) : Except Fail V :=
  if name.startsWith "M:Microsoft.CodeAnalysis." || name.startsWith "P:Microsoft.CodeAnalysis." then
    generatorModel name args
  else if name == "P:" ++ queryCollectionType ++ ".Item(System.String)" then
    match args with
    | [q, k] => do queryItem q (← asStr k)
    | _ => .error (.stuck s!"no model {name}/{args.length}")
  else
  match rxAccess name args with
  | some r => r
  | none =>
  match rxModel false name args with
  | some r => r
  | none =>
  match name, args with
  | "P:System.Text.Encoding.UTF8", [] => pure (.obj [("WebName", .str "utf-8")])
  | "P:System.String.Length", [s] => do pure (.int (← asStr s).length)
  | "P:System.String.Chars(System.Int32)", [.null, _] => .error (.thrown "NullReferenceException")
  | "M:System.Int32.ToString", [n] => do pure (.str (toString (← asInt n)))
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
  | "M:System.Text.StringBuilder.AppendLine(System.String)", [b, v, nl] => do
      pure (.str ((← asStr b) ++ (← asStr v) ++ (← asStr nl)))
  | "M:System.Text.StringBuilder.AppendLine", [b, nl] => do pure (.str ((← asStr b) ++ (← asStr nl)))
  | "OP:Divide(System.Int32)", [a, b] => arithDivide 32 a b
  | "OP:Divide(System.Int64)", [a, b] => arithDivide 64 a b
  | "M:System.String.Trim", [s] => do pure (.str (trimEnd (trimStart (← asStr s))))
  | "M:System.String.TrimStart", [s] => do pure (.str (trimStart (← asStr s)))
  -- netstandard2.0 has only the params form; an empty array trims white space (NM-20)
  | "M:System.String.TrimStart(System.Char[])", [s, cs] =>
      match cs with
      | .arr xs => do
        let set ← xs.mapM asChr
        let str ← asStr s
        if set.isEmpty then pure (.str (trimStart str))
        else pure (.str (String.ofList (str.toList.dropWhile fun c => set.contains c.toNat)))
      | v => .error (.stuck s!"char array expected {vTag v}")
  | "M:System.Double.ToString", [x, dec, neg] =>
      match x with
      | .dbl f => do formatDouble f (← asStr dec) (← asStr neg)
      | _ => .error (.stuck "double expected")
  | "OP:ImplicitNumeric(System.Int64,System.Double)", [a] => do
      let n ← asInt a
      if n.natAbs ≤ 2 ^ 53 then pure (.dbl (Float.ofInt n)) else .error (.stuck "integer beyond 2^53 to double (rounding not modelled)")
  | "OP:ImplicitNumeric(System.Int32,System.Double)", [a] => do pure (.dbl (Float.ofInt (← asInt a)))
  | "M:System.Text.StringBuilder.Clear", [b] => do let _ ← asStr b; pure (.str "")
  | "M:System.Text.StringBuilder.ToString", [b] => do pure (.str (← asStr b))
  | "M:System.Int64.TryParse(System.String,System.Int64@)", [s] =>
      match s with
      | .str s => tryParseInt64 s
      | .null => pure (.tup [.bool false, .int 0])
      | _ => .error (.stuck "long.TryParse of a non-string")
  | "P:System.Collections.Immutable.ImmutableArray`1.IsDefaultOrEmpty", [a] =>
      match a with
      | .arr xs => pure (.bool xs.isEmpty)
      | .null => pure (.bool true)
      | _ => .error (.stuck "ImmutableArray expected")
  | "P:System.Collections.Immutable.ImmutableArray`1.Item(System.Int32)", [a, i] => do
      match a with
      | .arr xs =>
        let i ← asInt i
        if i < 0 || i ≥ (xs.length : Int) then .error (.thrown "IndexOutOfRangeException") else pure (xs.getD i.toNat default)
      | _ => .error (.stuck "ImmutableArray expected")
  | "M:System.String.IsNullOrEmpty(System.String)", [s] =>
      match s with
      | .str s => pure (.bool s.isEmpty)
      | .null => pure (.bool true)
      | _ => .error (.stuck "string expected")
  | "M:System.Collections.Generic.List`1.#ctor", [] => pure (.list [])
  | "OP:ListAppend", [l, v] =>
      match l with
      | .list xs => pure (.list (xs ++ [v]))
      | _ => .error (.stuck "list expected")
  | "M:System.String.Join(System.String,System.Collections.Generic.IEnumerable{System.String})", [sep, l] => do
      match l with
      | .list xs => pure (.str ((← asStr sep).intercalate (← xs.mapM asStr)))
      | .arr xs => pure (.str ((← asStr sep).intercalate (← xs.mapM asStr)))
      | _ => .error (.stuck "string.Join of a non-collection")
  | "M:System.Linq.Enumerable.ToList``1", [l] =>
      match l with
      | .list xs => pure (.list xs)
      | .arr xs => pure (.list xs)
      | _ => .error (.stuck "ToList of a non-collection")
  | "P:System.Type.FullName", [.typ n] => pure (.str n)
  | "P:System.Type.FullName", [t] => do pure (.str (← asStr t))
  | "OP:ExplicitNarrowing(System.Int64,System.Int32)", [a] => do
      let n ← asInt a
      if n < -2147483648 || n > 2147483647 then .error (.stuck "narrowing outside the int range (wraps in the runtime)")
      else pure (.int n)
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
  | "M:Microsoft.Extensions.Primitives.StringValues.ToString", [v] => stringValues v
  | "OP:ImplicitWidening(System.Int32,System.Int64)", [a] => do pure (.int (← asInt a))
  | "OP:ImplicitWidening(System.UInt32,System.Int64)", [a] => do pure (.int (← asInt a))
  | "OP:LogicalNot(System.Boolean)", [b] => do pure (.bool (!(← asBool b)))
  | "OP:UnaryNegation(System.Int32)", [a] => do pure (.int (wrapTo 32 true (-(← asInt a))))
  | "OP:Subtract(System.Int32,System.Int32)", [a, b] => do pure (.int ((← asInt a) - (← asInt b)))
  | "OP:LessThan(System.Int32,System.Int32)", [a, b] => do pure (.bool ((← asInt a) < (← asInt b)))
  | "F:System.String.Empty", [] => pure (.str "")
  | "F:System.StringComparison.CurrentCulture", [] => pure (.int 0)
  | "F:System.StringComparison.CurrentCultureIgnoreCase", [] => pure (.int 1)
  | "F:System.StringComparison.InvariantCulture", [] => pure (.int 2)
  | "F:System.StringComparison.InvariantCultureIgnoreCase", [] => pure (.int 3)
  | "F:System.StringComparison.Ordinal", [] => pure (.int 4)
  | "F:System.StringComparison.OrdinalIgnoreCase", [] => pure (.int 5)
  | "F:System.StringSplitOptions.TrimEntries", [] => pure (.int 2)
  | "M:System.String.Contains(System.String)", [s, t] => do
      pure (.bool (indexOfFrom (← asStr s).toList (← strArg t).toList 0).isSome)
  | "M:System.String.Contains(System.Char)", [s, c] => do
      pure (.bool ((← asStr s).toList.contains (chrOf (← asChr c))))
  | "M:System.String.StartsWith(System.String,System.StringComparison)", [s, t, cmp, fact] => do
      let ic ← liftExc (comparisonMode (← asInt cmp) fact)
      pure (.bool (isPrefixOfL (← liftExc (foldCase ic (← strArg t))) (← liftExc (foldCase ic (← asStr s)))))
  | "M:System.String.StartsWith(System.String)", [s, t, fact] => do
      let ic ← liftExc (comparisonMode 0 fact)
      pure (.bool (isPrefixOfL (← liftExc (foldCase ic (← strArg t))) (← liftExc (foldCase ic (← asStr s)))))
  | "M:System.String.StartsWith(System.Char)", [s, c] => do
      let c := chrOf (← asChr c)
      pure (.bool (match (← asStr s).toList with | h :: _ => h == c | [] => false))
  | "M:System.String.EndsWith(System.String,System.StringComparison)", [s, t, cmp, fact] => do
      let ic ← liftExc (comparisonMode (← asInt cmp) fact)
      pure (.bool (isPrefixOfL (← liftExc (foldCase ic (← strArg t))).reverse (← liftExc (foldCase ic (← asStr s))).reverse))
  | "M:System.String.EndsWith(System.String)", [s, t, fact] => do
      let ic ← liftExc (comparisonMode 0 fact)
      pure (.bool (isPrefixOfL (← liftExc (foldCase ic (← strArg t))).reverse (← liftExc (foldCase ic (← asStr s))).reverse))
  | "M:System.String.EndsWith(System.Char)", [s, c] => do
      let c := chrOf (← asChr c)
      pure (.bool (match (← asStr s).toList.reverse with | h :: _ => h == c | [] => false))
  | "M:System.String.IndexOf(System.Char)", [s, c] => do
      pure (.int (match indexOfFrom (← asStr s).toList [chrOf (← asChr c)] 0 with | some i => (i : Int) | none => -1))
  | "M:System.String.IndexOf(System.String)", [s, t, fact] => do
      let ic ← liftExc (comparisonMode 0 fact)
      pure (.int (match indexOfFrom (← liftExc (foldCase ic (← asStr s))) (← liftExc (foldCase ic (← strArg t))) 0 with
        | some i => (i : Int) | none => -1))
  | "M:System.String.IndexOf(System.String,System.StringComparison)", [s, t, cmp, fact] => do
      let ic ← liftExc (comparisonMode (← asInt cmp) fact)
      pure (.int (match indexOfFrom (← liftExc (foldCase ic (← asStr s))) (← liftExc (foldCase ic (← strArg t))) 0 with
        | some i => (i : Int) | none => -1))
  | "M:System.String.Equals(System.String,System.String,System.StringComparison)", [a, b, cmp, fact] => do
      let ic ← liftExc (comparisonMode (← asInt cmp) fact)
      match a, b with
      | .null, .null => pure (.bool true)
      | .null, _ => pure (.bool false)
      | _, .null => pure (.bool false)
      | _, _ => pure (.bool ((← liftExc (foldCase ic (← asStr a))) == (← liftExc (foldCase ic (← asStr b)))))
  | "M:System.String.Equals(System.String,System.StringComparison)", [a, b, cmp, fact] => do
      let ic ← liftExc (comparisonMode (← asInt cmp) fact)
      match b with
      | .null => pure (.bool false)
      | _ => pure (.bool ((← liftExc (foldCase ic (← asStr a))) == (← liftExc (foldCase ic (← asStr b)))))
  | "M:System.String.Substring(System.Int32)", [s, i] => do
      let s ← asStr s
      let i ← asInt i
      if i < 0 || i > (s.length : Int) then .error (.thrown "ArgumentOutOfRangeException")
      else pure (.str (String.ofList (s.toList.drop i.toNat)))
  | "M:System.String.ToUpperInvariant", [s] => do
      let s ← asStr s
      if isAscii s then pure (.str (String.ofList (s.toList.map asciiUpper))) else .error (.stuck "ToUpperInvariant outside ASCII")
  | "M:System.String.ToLowerInvariant", [s] => do
      let s ← asStr s
      if isAscii s then pure (.str (String.ofList (s.toList.map asciiLower))) else .error (.stuck "ToLowerInvariant outside ASCII")
  | "M:System.String.ToUpper", [s, fact] => do
      let _ ← comparisonMode 0 fact
      let s ← asStr s
      if isAscii s then pure (.str (String.ofList (s.toList.map asciiUpper))) else .error (.stuck "ToUpper outside ASCII")
  | "M:System.String.ToLower", [s, fact] => do
      let _ ← comparisonMode 0 fact
      let s ← asStr s
      if isAscii s then pure (.str (String.ofList (s.toList.map asciiLower))) else .error (.stuck "ToLower outside ASCII")
  | "M:System.String.TrimEnd", [s] => do pure (.str (trimEnd (← asStr s)))
  | "M:System.String.Replace(System.String,System.String)", [s, a, b] => do
      let s ← asStr s
      let a ← strArg a
      let b := match b with | .str b => b | _ => ""
      if a.isEmpty then .error (.thrown "ArgumentException") else
      let rec go : Nat → List Char → List Char
        | 0, rest => rest
        | f + 1, rest =>
          if isPrefixOfL a.toList rest then b.toList ++ go f (rest.drop a.length)
          else match rest with | [] => [] | h :: t => h :: go f t
      pure (.str (String.ofList (go (s.length + 1) s.toList)))
  | "M:System.String.Replace(System.Char,System.Char)", [s, a, b] => do
      let a := chrOf (← asChr a)
      let b := chrOf (← asChr b)
      pure (.str (String.ofList ((← asStr s).toList.map fun c => if c == a then b else c)))
  | "M:System.String.PadLeft(System.Int32)", [s, n] => do
      let s ← asStr s
      let n ← asInt n
      if n < 0 then .error (.thrown "ArgumentOutOfRangeException")
      else pure (.str (String.ofList (List.replicate (n.toNat - s.length) ' ') ++ s))
  | "M:System.String.PadLeft(System.Int32,System.Char)", [s, n, c] => do
      let s ← asStr s
      let n ← asInt n
      if n < 0 then .error (.thrown "ArgumentOutOfRangeException")
      else pure (.str (String.ofList (List.replicate (n.toNat - s.length) (chrOf (← asChr c))) ++ s))
  | "M:System.String.PadRight(System.Int32)", [s, n] => do
      let s ← asStr s
      let n ← asInt n
      if n < 0 then .error (.thrown "ArgumentOutOfRangeException")
      else pure (.str (s ++ String.ofList (List.replicate (n.toNat - s.length) ' ')))
  | "M:System.String.Split(System.Char,System.StringSplitOptions)", [s, c, o] => do
      splitOn (← asStr s) [← asChr c] (← asInt o)
  | "M:System.Math.Min(System.Int32,System.Int32)", [a, b] => do pure (.int (min (← asInt a) (← asInt b)))
  | "M:System.Math.Max(System.Int32,System.Int32)", [a, b] => do pure (.int (max (← asInt a) (← asInt b)))
  | "M:System.Math.Min(System.Int64,System.Int64)", [a, b] => do pure (.int (min (← asInt a) (← asInt b)))
  | "M:System.Math.Max(System.Int64,System.Int64)", [a, b] => do pure (.int (max (← asInt a) (← asInt b)))
  | "OP:Or(System.StringSplitOptions)", [a, b] => do pure (.int (Int.ofNat ((← asInt a).toNat ||| (← asInt b).toNat)))
  | "OP:And(System.StringSplitOptions)", [a, b] => do pure (.int (Int.ofNat ((← asInt a).toNat &&& (← asInt b).toNat)))
  | "P:System.Linq.IGrouping`2.Key", [g] => do
      match g with
      | .grp k _ => pure k
      | v => .error (.stuck s!"grouping expected {vTag v}")
  | "P:System.Collections.Generic.KeyValuePair`2.Key", [kv] => do
      match kv with
      | .obj fs => match fs.lookup "Key" with
          | some v => pure v
          | none => .error (.stuck "no Key")
      | v => .error (.stuck s!"KeyValuePair expected {vTag v}")
  | "P:System.Collections.Generic.KeyValuePair`2.Value", [kv] => do
      match kv with
      | .obj fs => match fs.lookup "Value" with
          | some v => pure v
          | none => .error (.stuck "no Value")
      | v => .error (.stuck s!"KeyValuePair expected {vTag v}")
  | "M:System.Char.ToString", [c] => do pure (.str (chrOf (← asChr c)).toString)
  | "M:System.Exception.GetType", [e] =>
      match e with
      | .exn n => pure (.typ ((exnChain n).bind (·.head?) |>.getD n))
      | .null => .error (.thrown "NullReferenceException")
      | v => .error (.stuck s!"exception expected {vTag v}")
  | "M:System.Int32.Parse(System.String)", [t] =>
      match t with
      | .null => .error (.thrown "ArgumentNullException")
      | .str x =>
        let ws := fun (c : Char) => c == ' ' || c == '	' || c == '
' || c == '
' || c.toNat == 11 || c.toNat == 12
        let body := (x.toList.dropWhile ws).reverse.dropWhile ws |>.reverse
        let (neg, ds) := match body with
          | '-' :: r => (true, r)
          | '+' :: r => (false, r)
          | r => (false, r)
        if ds.isEmpty || !ds.all (fun c => '0' ≤ c && c ≤ '9') then .error (.thrown "FormatException")
        else
          let v : Int := (ds.foldl (fun (a : Nat) c => a * 10 + (c.toNat - 48)) 0 : Nat)
          let v := if neg then -v else v
          if v < -2147483648 || v > 2147483647 then .error (.thrown "OverflowException") else .ok (.int v)
      | v => .error (.stuck s!"string expected {vTag v}")
  | "P:System.Reflection.MemberInfo.Name", [t] =>
      match t with
      | .typ n => pure (.str (((n.splitOn ".").getLast?).getD n))
      | .null => .error (.thrown "NullReferenceException")
      | v => .error (.stuck s!"type expected {vTag v}")
  | "P:System.Type.Name", [t] =>
      match t with
      | .typ n => pure (.str (((n.splitOn ".").getLast?).getD n))
      | .null => .error (.thrown "NullReferenceException")
      | v => .error (.stuck s!"type expected {vTag v}")
  | n, _ =>
    if n.startsWith "EXN:" then
      match exnChain (n.drop 4).toString with
      | some c => .ok (.str (";".intercalate c))
      | none => .error (.stuck s!"no exception type {n}")
    else
    match arithModel n args with
    | some r => r
    | none =>
    match exnCtorName n with
    | some t => .ok (.exn t)
    | none => .error (.stuck s!"no model {n}/{args.length}")

/-- A binary operator of C#, on the kernel's values. -/
def binOp (op : String) (a b : V) : Except Fail V :=
  match op, a, b with
  | "Add", .str x, .str y => .ok (.str (x ++ y))
  | "Add", .str x, .null => .ok (.str x)
  | "Add", .str x, .int y => .ok (.str (x ++ toString y))
  | "Add", .int x, .str y => .ok (.str (toString x ++ y))
  | "Add", .str x, .chr y => .ok (.str (x ++ (chrOf y).toString))
  | "Add", .chr x, .str y => .ok (.str ((chrOf x).toString ++ y))
  | "Add", .null, .str y => .ok (.str y)
  | "Add", .int x, .int y => .ok (.int (x + y))
  | "Subtract", .int x, .int y => .ok (.int (x - y))
  | "Divide", .dbl x, .dbl y => .ok (.dbl (x / y))
  | "Equals", x, y => .ok (.bool (encV x == encV y))
  | "NotEquals", x, y => .ok (.bool (encV x != encV y))
  | "LessThan", .chr x, .chr y => .ok (.bool (x < y))
  | "LessThanOrEqual", .chr x, .chr y => .ok (.bool (x ≤ y))
  | "GreaterThan", .chr x, .chr y => .ok (.bool (x > y))
  | "GreaterThanOrEqual", .chr x, .chr y => .ok (.bool (x ≥ y))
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
    | "generator.register", [.obj [("AdditionalTextsProvider", .arr _)], provider, action] => do
        match provider, action with
        | .lazy "generator.collect" _ [] [], .clo _ [] =>
          modify fun s => { s with sourceOutputs := s.sourceOutputs ++ [(provider, action)] }
          pure .unit
        | _, _ => stuck "unsupported source output provider or action"
    | "generator.addSource", [.obj [], .str hint,
        .obj [("Text", .str content), ("Encoding", .obj [("WebName", .str "utf-8")]), ("ChecksumAlgorithm", .int 1)]] => do
        -- Restrict hints to simple C# filenames that Roslyn accepts unchanged.
        if !hint.endsWith ".cs" || hint.startsWith "." ||
            !hint.all (fun c => c.isAlphanum || c == '_' || c == '-' || c == '.') then
          stuck "unsupported generated source hint"
        if (← get).trace.any (fun e => match e.splitOn " " with
            | ["source", h, _] => lowerAscii (unhex h) == lowerAscii hint
            | _ => false) then
          stuck "duplicate generated source hint"
        logEffect ("source " ++ hexOf hint ++ " " ++ hexOf content)
        pure .unit
    | "stdout.writeLine", [value] => do
        -- The captured writer uses the host newline. Keep each write as a single
        -- ordered event, including embedded line breaks and the final terminator.
        let text ← match value with
          | .str s => pure s
          | .null => pure ""
          | _ => stuck "Console.WriteLine(string) requires a string or null"
        let some (.str newline) := (← get).facts.lookup "newline"
          | stuck "Console.WriteLine(string) requires the host newline"
        logEffect ("stdout " ++ text ++ newline)
        pure .unit
    | k, _ =>
      if k.startsWith "store." then
        -- a call of the database store a rule is given: the host answers; the call is recorded with its arguments
        match args with
        | _ :: rest => do
          logEffect ("store " ++ (k.drop 6).toString ++ "(" ++ ",".intercalate (rest.map encV) ++ ")")
          hostAnswer
        | [] => stuck s!"no effect {k}/0"
      else if k.startsWith "reflect." || k.startsWith "native." then do
        -- reflection and the native boundary: the host answers (a value, or the exception the call throws); the call is a
        -- named effect of the trace, never approximated
        logEffect (k ++ "(" ++ ",".intercalate (args.map encV) ++ ")")
        match ← hostAnswer with
        | .exn n => thrownM n
        | a => pure a
      else if k.startsWith "host.opt." then
        -- a fact of the host that the body may not need: null when the host states none
        pure (((← get).facts.lookup (k.drop 9).toString).getD .null)
      else if k == "host.env" then
        -- an environment variable: the stated environment; one it does not state is not set
        match args with
        | [.str n] => do pure (((← get).facts.lookup ("env:" ++ n)).getD .null)
        | _ => stuck "host.env arguments"
      else if k.startsWith "host." then
        -- a stated fact of the host (its new line, whether the native library is loaded): not an effect, not consumed
        match (← get).facts.lookup (k.drop 5).toString with
        | some v => pure v
        | none => stuck s!"the host states no {k}"
      else stuck s!"no effect {k}/{args.length}"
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
  | .neg p, v, e => match matchPat p v e with
    | some _ => none
    | none => e
  | .and p q, v, e => matchPat q v (matchPat p v e)
  | .or p q, v, e => match matchPat p v e with
    | some e' => some e'
    | none => matchPat q v e
  | .rel op c, v, e => match binOp op v c with
    | .ok (.bool true) => e
    | _ => none
  | .ty t, v, e =>
    match t, v with
    | "string", .str _ => e
    | "char", .chr _ => e
    | "bool", .bool _ => e
    | "nonnull", .null => none
    | "nonnull", _ => e
    | _, _ => none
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


/-- A statement's flow. -/
inductive Flow where
  | normal
  | brk
  | cont
  | ret (v : V)

/-- The default order of the key types the translation admits (`Comparer<T>.Default`): integers, characters and booleans
by value, strings ordinal under the stated culture fact. -/
def cmpKey (fact a b : V) : Except Fail Ordering :=
  match a, b with
  | .int x, .int y => .ok (compare x y)
  | .chr x, .chr y => .ok (compare x y)
  | .bool x, .bool y => .ok (compare x.toNat y.toNat)
  | .str x, .str y =>
    if cultureOk fact then .ok (ordinalCmp x y)
    else .error (.stuck "string keys are ordered by the current culture: state the culture (host fact culture.compare)")
  | _, _ => .error (.stuck "sort key outside the modelled types")

/-- The levels of a sort chain compared in turn; a descending level reverses its order only. -/
def cmpKeys (fact : V) : List Bool → List V → List V → Except Fail Ordering
  | d :: ds, a :: as, b :: bs => do
      let o ← cmpKey fact a b
      let o := if d then o.swap else o
      match o with
      | .eq => cmpKeys fact ds as bs
      | o => pure o
  | _, _, _ => .ok .eq

/-- Stable insertion: the new item goes after every item that is not greater (equal keys keep their order). -/
def insertStable (fact : V) (descs : List Bool) (p : V × List V) : List (V × List V) → Except Fail (List (V × List V))
  | [] => .ok [p]
  | q :: rest => do
      match ← cmpKeys fact descs q.2 p.2 with
      | .gt => .ok (p :: q :: rest)
      | _ => do
          let r ← insertStable fact descs p rest
          .ok (q :: r)

def sortStable (fact : V) (descs : List Bool) (xs : List (V × List V)) : Except Fail (List V) := do
  let sorted ← xs.foldlM (fun acc p => insertStable fact descs p acc) []
  .ok (sorted.map (·.1))

/-- The sort chain of an `OrderBy` followed by `ThenBy`s: the source, the key delegates with their direction, the culture
fact. -/
def orderChain : Nat → V → Option (V × List (V × Bool) × V)
  | 0, _ => none
  | _ + 1, .lazy "orderBy" s [k] [.bool d, fact] => some (s, [(k, d)], fact)
  | f + 1, .lazy "thenBy" prev [k] [.bool d, fact2] =>
      match orderChain f prev with
      | some (s, ks, fact) =>
          -- the culture is one stated fact: a level that compares strings carries it
          some (s, ks ++ [(k, d)], match fact with | .null => fact2 | _ => fact)
      | none => none
  | _, _ => none

/-- Groups by key in order of first appearance (default equality of the admitted key types). -/
def groupPairs (ps : List (V × V)) : List (V × List V) :=
  ps.foldl (fun (acc : List (V × List V)) (k, e) =>
    if acc.any (fun g => encV g.1 == encV k) then acc.map fun g => if encV g.1 == encV k then (g.1, g.2 ++ [e]) else g
    else acc ++ [(k, [e])]) []

/-- Whether a value is a materialized collection and its count (no enumeration, no delegate call). -/
def materialCount (heap : Array V) : V → Option Nat
  | .ref n => match heap[n]? with
      | some (.lobj _ xs) => some xs.length
      | some (.dobj _ es) => some es.length
      | _ => none
  | .arr xs => some xs.length
  | .list xs => some xs.length
  | _ => none

/-- The count the runtime knows without enumerating (`GetCount(onlyIfCheap: true)`): a collection's count, carried
through `Select` and ordering. -/
def cheapCount (heap : Array V) : Nat → V → Option Nat
  | 0, _ => none
  | f + 1, v =>
    match v with
    | .lazy "select" s _ _ => cheapCount heap f s
    | .lazy "orderBy" s _ _ => cheapCount heap f s
    | .lazy "thenBy" s _ _ => cheapCount heap f s
    | _ => materialCount heap v

/-- The documentation id of a LINQ member as a key of the models, by its parameter types: the operator with its
delegates' shapes. A member with a comparer, an index-taking delegate or an element type the models do not cover has no
key. -/
def funcArity (p : String) : Option Nat :=
  if p.startsWith "System.Func{" then some (topSplit (String.ofList ((p.toList.drop 12).dropLast))).length else none

def isIntType (t : String) : Bool := t == "System.Int32"
def isLongType (t : String) : Bool := t == "System.Int64"

def seqElem (p : String) : Option String :=
  if p.startsWith "System.Collections.Generic.IEnumerable{" then some (String.ofList ((p.toList.drop 39).dropLast)) else none

def linqKey (d : String) : Option String :=
  if !d.startsWith "M:System.Linq.Enumerable." then none else
  let name := String.ofList (((d.toList.drop 25).takeWhile (fun c => c != '`' && c != '(')))
  let ps := docParams d
  if ps.any (fun p => (p.splitOn "Comparer").length > 1) then none else
  let fa := ps.map funcArity
  match name, ps.length, fa with
  | "Select", 2, [_, some 2] => some "LINQ:select"
  | "Where", 2, [_, some 2] => some "LINQ:where"
  | "SelectMany", 2, [_, some 2] => some "LINQ:selectMany"
  | "SelectMany", 3, [_, some 2, some 3] => some "LINQ:selectMany2"
  | "OrderBy", 2, [_, some 2] => some "LINQ:orderBy"
  | "OrderByDescending", 2, [_, some 2] => some "LINQ:orderByDesc"
  | "ThenBy", 2, [_, some 2] => some "LINQ:thenBy"
  | "ThenByDescending", 2, [_, some 2] => some "LINQ:thenByDesc"
  | "GroupBy", 2, [_, some 2] => some "LINQ:groupBy"
  | "GroupBy", 3, [_, some 2, some 2] => some "LINQ:groupBy2"
  | "ToList", 1, _ => some "LINQ:toList"
  | "ToArray", 1, _ => some "LINQ:toArray"
  | "ToDictionary", 2, [_, some 2] => some "LINQ:toDictionary"
  | "ToDictionary", 3, [_, some 2, some 2] => some "LINQ:toDictionary2"
  | "First", 1, _ => some "LINQ:first"
  | "First", 2, [_, some 2] => some "LINQ:first1"
  | "FirstOrDefault", 1, _ => some "LINQ:firstOrDefault"
  | "FirstOrDefault", 2, [_, some 2] => some "LINQ:firstOrDefault1"
  | "Any", 1, _ => some "LINQ:any"
  | "Any", 2, [_, some 2] => some "LINQ:any1"
  | "All", 2, [_, some 2] => some "LINQ:all"
  | "Count", 1, _ => some "LINQ:count"
  | "Count", 2, [_, some 2] => some "LINQ:count1"
  | "Contains", 2, _ => some "LINQ:contains"
  | "Sum", 1, _ => (ps.head?.bind seqElem).bind fun t => if isIntType t then some "LINQ:sumInt" else if isLongType t then some "LINQ:sumLong" else none
  | "Sum", 2, [_, some 2] =>
      if (ps.getD 1 "").endsWith ",System.Int32}" then some "LINQ:sumInt1"
      else if (ps.getD 1 "").endsWith ",System.Int64}" then some "LINQ:sumLong1" else none
  | "Min", 1, _ => (ps.head?.bind seqElem).bind fun t => if isIntType t then some "LINQ:minInt" else none
  | "Max", 1, _ => (ps.head?.bind seqElem).bind fun t => if isIntType t then some "LINQ:maxInt" else none
  | "Range", 2, _ => some "LINQ:range"
  | "Distinct", 1, _ => some "LINQ:distinct"
  | "Union", 2, [_, none] => some "LINQ:union"
  | "Intersect", 2, [_, none] => some "LINQ:intersect"
  | "Except", 2, [_, none] => some "LINQ:except"
  | "Concat", 2, [_, none] => some "LINQ:concat"
  | "Last", 1, _ => some "LINQ:last"
  | "LastOrDefault", 1, _ => some "LINQ:lastOrDefault"
  | "ElementAt", 2, _ => if ps.getD 1 "" == "System.Int32" then some "LINQ:elementAt" else none
  | "Join", 5, [_, _, some 2, some 2, some 3] => some "LINQ:join"
  | _, _, _ => none

/-- The version check of an enumerator: the collection must not have changed since the enumeration began. -/
def checkVer (n ver : Nat) : M Unit := do
  match ← heapGet n with
  | .lobj v _ => if v != ver then thrownM "InvalidOperationException" else pure ()
  | .dobj v _ => if v != ver then thrownM "InvalidOperationException" else pure ()
  | _ => pure ()

/-- A heap list read as the list value the pure models take. -/
def derefPure (v : V) : M V := do
  match v with
  | .ref n =>
    match ← heapGet n with
    | .lobj _ xs => pure (.list xs)
    | o => pure o
  | o => pure o

/-- A list a pure model answers is a new `List<T>` object: it gets an identity on the heap. -/
def allocLists (v : V) : M V := do
  match v with
  | .list xs => pure (.ref (← heapAlloc (.lobj 0 xs)))
  | o => pure o

/-- A key of the library members that need the heap or delegates (the pure models cannot answer them). -/
def monadicFn (fn : String) : Bool := fn.startsWith "LINQ:" || fn.startsWith "COLL:" || fn.startsWith "STR:"

/-- Runs a monadic body, giving the failure back as a value (so the caller can restore its scope first). -/
def attempt {α : Type} (m : M α) : M (Except Fail α) :=
  tryCatch (do let a ← m; pure (Except.ok a)) (fun e => pure (Except.error e))

/-- A deferred operator: it checks its arguments when called, not when enumerated. -/
def lazyOp (op : String) (src : V) (fns : List V) (extra : List V) : M V :=
  match src with
  | .null => thrownM "ArgumentNullException"
  | _ =>
    if fns.any (fun d => match d with | .null => true | _ => false) then thrownM "ArgumentNullException"
    else pure (.lazy op src fns extra)
/-- A member of a heap list: the receiver's object (a null receiver throws). -/
def withList (r : V) (k : Nat → Nat → List V → M V) : M V :=
  match r with
  | .ref n => do
      match ← heapGet n with
      | .lobj ver xs => k n ver xs
      | _ => stuck "list member on a non-list"
  | .null => thrownM "NullReferenceException"
  | _ => stuck "list member on a non-list"
def withDict (r : V) (k : Nat → Nat → List (V × V) → M V) : M V :=
  match r with
  | .ref n => do
      match ← heapGet n with
      | .dobj ver es => k n ver es
      | _ => stuck "dictionary member on a non-dictionary"
  | .null => thrownM "NullReferenceException"
  | _ => stuck "dictionary member on a non-dictionary"
mutual
def evalE : Nat → E → M V
  | 0, _ => stuck "fuel"
  | f + 1, e =>
    match e with
    | .lit v => pure v
    | .var x => getVar x
    | .bin op a b => do
        let va ← evalE f a
        -- `&&` and `||` short-circuit
        match op, va with
        | "ConditionalAnd", .bool false => pure (.bool false)
        | "ConditionalOr", .bool true => pure (.bool true)
        | _, _ => liftE (binOp op va (← evalE f b))
    | .not a => do
        match ← evalE f a with
        | .bool b => pure (.bool (!b))
        | v => stuck s!"not {vTag v}"
    | .toInt a => do pure (.int (← liftE (asChr (← evalE f a))))
    | .cond c t g => do
        match ← evalE f c with
        | .bool true => evalE f t
        | .bool false => evalE f g
        | v => stuck s!"condition {vTag v}"
    | .coalesce a b => do
        match ← evalE f a with
        | .null => evalE f b
        | v => pure v
    | .call fn args => do
        let vals ← evalArgs f args
        let outs ← evalOuts f args
        let r ← if monadicFn fn then callM f fn vals else do
          let r ← liftE (model fn (← vals.mapM derefPure))
          allocLists r
        if outs.isEmpty then pure r else
        match r with
        | .tup (ret :: ov) =>
          if ov.length != outs.length then stuck s!"{fn}: out values" else do
            storeOuts outs ov
            pure ret
        | _ => stuck s!"{fn}: a multi-result expected"
    | .callFn doc args => do
        let vals ← evalArgs f args
        match (← get).fns.lookup doc with
        | none => stuck s!"no translated member {doc}"
        | some d =>
          if d.params.length != vals.length then stuck s!"{doc}: arity" else do
            let saved := (← get).env
            modify fun s => { s with env := (if d.ctor then [("this", V.obj [])] else []) ++ d.params.zip vals }
            let r ← tryCatch (do let fl ← exec f d.body; pure (Except.ok fl))
              (fun err => pure (Except.error err))
            let after := (← get).env
            modify fun s => { s with env := saved }
            match r with
            | .error err => throw err
            | .ok fl =>
              let v ← match fl with
                | .ret v => pure v
                | .normal =>
                  if d.ctor then
                    match lookupVar after "this" with
                    | some o => pure o
                    | none => stuck s!"{doc}: no object"
                  else pure V.unit
                | _ => stuck s!"{doc}: flow"
              pure (if d.isAsync then .task none v else v)
    | .lam fn caps => do
        let env := (← get).env
        pure (.clo fn (caps.filterMap fun c => (lookupVar env c).map fun v => (c, v)))
    | .invoke fe args => do
        let c ← evalE f fe
        let vs ← evalArgs f args
        callClo f c vs
    | .field name e => do
        match ← evalE f e with
        | .obj fs => match fs.lookup name with
            | some v => pure v
            | none => stuck s!"no field {name}"
        | v => stuck s!"field of {vTag v}"
    | .arrOf xs => do pure (.arr (← evalArgs f xs))
    | .toStr e => do
        match ← evalE f e with
        | .str s => pure (.str s)
        | .chr c => pure (.str (chrOf c).toString)
        | .int n => pure (.str (toString n))
        | .bool b => pure (.str (if b then "True" else "False"))
        | .null => pure (.str "")
        | v => stuck s!"string of {vTag v}"
    | .index a i => do
        match ← evalE f a, ← evalE f i with
        | .arr xs, .int n =>
            if n < 0 || n ≥ (xs.length : Int) then thrownM "IndexOutOfRangeException"
            else pure (xs.getD n.toNat default)
        | _, _ => stuck "index of a non-array"
    | .arrNew zero len => do
        match ← evalE f len with
        | .int n => if n < 0 then thrownM "OverflowException" else pure (.arr (List.replicate n.toNat zero))
        | _ => stuck "array length"
    | .mk names vals => do
        let vs ← evalArgs f vals
        pure (.obj (names.zip vs))
    | .out x _ => stuck s!"out argument {x} outside a call"
    | .effect kind async args => do
        let vs ← evalArgs f args
        doEffect kind async vs
    | .await e => do
        match ← evalE f e with
        | .task none v => pure v
        | .task (some n) _ => thrownM n
        | v => stuck s!"await of {vTag v}"
    | .matchArms scrut pats vals => do
        let v ← evalE f scrut
        evalArms f v pats vals
    | .isPat e p => do
        let v ← evalE f e
        match matchPat p v (some (← get).env) with
        | some env' => do
            modify fun s => { s with env := env' }
            pure (.bool true)
        | none => pure (.bool false)
    | .static doc => getStatic doc
def evalArgs : Nat → List E → M (List V)
  | 0, _ => stuck "fuel"
  | _, [] => pure []
  | f + 1, .out _ _ :: rest => evalArgs f rest
  | f + 1, e :: rest => do
      let v ← evalE f e
      pure (v :: (← evalArgs f rest))
def evalArms : Nat → V → List Pat → List E → M V
  | 0, _, _, _ => stuck "fuel"
  | f + 1, v, p :: ps, e :: es => do
      match matchPat p v (some (← get).env) with
      | some env' => do
          let saved := (← get).env
          modify fun s => { s with env := env' }
          let r ← evalE f e
          modify fun s => { s with env := saved }
          pure r
      | none => evalArms f v ps es
  | _, _, _, _ => thrownM "SwitchExpressionException"
def evalOuts : Nat → List E → M (List (String × Option V))
  | 0, _ => stuck "fuel"
  | _, [] => pure []
  | f + 1, .out x none :: rest => do pure ((x, none) :: (← evalOuts f rest))
  | f + 1, .out x (some i) :: rest => do
      let iv ← evalE f i
      pure ((x, some iv) :: (← evalOuts f rest))
  | f + 1, _ :: rest => evalOuts f rest
/-- Runs a delegate on arguments: its translated body, in the captured scope, then the caller's scope is back. -/
def callClo : Nat → V → List V → M V
  | 0, _, _ => stuck "fuel"
  | f + 1, c, args =>
    match c with
    | .clo name cap => do
        match (← get).fns.lookup name with
        | none =>
          -- a method group of a library member: its model answers the call
          if name.startsWith "model:" then
            let key := (name.drop 6).toString
            if monadicFn key then callM f key args
            else do allocLists (← liftE (model key (← args.mapM derefPure)))
          else stuck s!"no translated function {name}"
        | some d =>
          if d.params.length != args.length then stuck s!"{name}: arity" else do
            let saved := (← get).env
            modify fun s => { s with env := d.params.zip args ++ cap }
            let r ← attempt (exec f d.body)
            modify fun s => { s with env := saved }
            match r with
            | .error e => throw e
            | .ok (.ret v) => pure v
            | .ok .normal => pure .unit
            | .ok _ => stuck s!"{name}: flow"
    | .null => thrownM "NullReferenceException"
    | v => stuck s!"invoke of {vTag v}"
/-- Enumerates a sequence in the runtime's order, pushing each item to `step` with an accumulator; `step` answers
whether to go on. The answer is whether the consumer stopped, and the accumulator. A delegate runs at the moment its item
is pulled, so the interleaving of delegate calls and the consumer's body is the pull order of the runtime's iterators. -/
def iterate : Nat → V → V → (V → V → M (Bool × V)) → M (Bool × V)
  | 0, _, _, _ => stuck "fuel"
  | f + 1, src, acc, step =>
    match src with
    | .ref n => do
        match ← heapGet n with
        | .lobj ver xs => iterLive f n ver xs acc step
        | .dobj ver es => iterLive f n ver (es.map fun e => V.obj [("Key", e.1), ("Value", e.2)]) acc step
        | v => stuck s!"enumeration of a heap {vTag v}"
    | .list xs => iterItems f xs acc step
    | .arr xs => iterItems f xs acc step
    | .str s => iterItems f (s.toList.map fun c => V.chr c.toNat) acc step
    | .grp _ items => iterItems f items acc step
    | .null => thrownM "ArgumentNullException"
    | .lazy op s fns extra => iterLazy f (.lazy op s fns extra) op s fns extra acc step
    | v => stuck s!"enumeration of {vTag v}"
def iterItems : Nat → List V → V → (V → V → M (Bool × V)) → M (Bool × V)
  | _, [], acc, _ => pure (false, acc)
  | 0, _, _, _ => stuck "fuel"
  | f + 1, x :: rest, acc, step => do
      let (go, acc') ← step acc x
      if go then iterItems f rest acc' step else pure (true, acc')
/-- A heap collection is enumerated against its version: a change while enumerating throws at the next step. -/
def iterLive : Nat → Nat → Nat → List V → V → (V → V → M (Bool × V)) → M (Bool × V)
  | _, n, ver, [], acc, _ => do checkVer n ver; pure (false, acc)
  | 0, _, _, _, _, _ => stuck "fuel"
  | f + 1, n, ver, x :: rest, acc, step => do
      let (go, acc') ← step acc x
      if go then do checkVer n ver; iterLive f n ver rest acc' step else pure (true, acc')
/-- The step of a set operator: an item passes when its key is not yet seen (and, for an intersection, is in the other
sequence); the accumulator is the consumer's and the keys seen so far. The elements are compared by their encoding,
which is the runtime's default equality for the scalars the translation allows. -/
def isNullV : V → Bool
  | .null => true
  | _ => false
def setStep (req : Option (List String)) (step : V → V → M (Bool × V)) : V → V → M (Bool × V) := fun st x =>
  match st with
  | .tup [a, .list seen] =>
    match x with
    | .obj _ | .ref _ | .lazy _ _ _ _ | .grp _ _ | .clo _ _ => stuck "set operator on a reference-typed element"
    | _ =>
      let k := encV x
      let inSeen := seen.any fun v => match v with | .str t => t == k | _ => false
      let allowed := match req with | some r => r.contains k | none => true
      if inSeen || !allowed then pure (true, st)
      else do
        let (go, a') ← step a x
        pure (go, .tup [a', .list (seen ++ [.str k])])
  | _ => stuck "set accumulator"
def accOf (st : V) : V := match st with | .tup [a, _] => a | v => v
def iterLazy : Nat → V → String → V → List V → List V → V → (V → V → M (Bool × V)) → M (Bool × V)
  | 0, _, _, _, _, _, _, _ => stuck "fuel"
  | f + 1, self, op, s, fns, ex, acc, step =>
    match op, fns with
    | "distinct", [] => do
        let (stopped, st) ← iterate f s (.tup [acc, .list []]) (setStep none step)
        pure (stopped, accOf st)
    | "union", [] => do
        let (stopped, st) ← iterate f s (.tup [acc, .list []]) (setStep none step)
        if stopped then pure (true, accOf st) else do
          let (stopped2, st2) ← iterate f (ex.headD .null) st (setStep none step)
          pure (stopped2, accOf st2)
    | "except", [] => do
        let other ← collect f (ex.headD .null)
        let seen0 := other.map fun v => V.str (encV v)
        let (stopped, st) ← iterate f s (.tup [acc, .list seen0]) (setStep none step)
        pure (stopped, accOf st)
    | "intersect", [] => do
        let other ← collect f (ex.headD .null)
        let (stopped, st) ← iterate f s (.tup [acc, .list []]) (setStep (some (other.map encV)) step)
        pure (stopped, accOf st)
    | "concat", [] => do
        let (stopped, a) ← iterate f s acc step
        if stopped then pure (true, a) else iterate f (ex.headD .null) a step
    | "join", [ok, ik, rf] => do
        let inner ← collect f (ex.headD .null)
        let keyed ← inner.mapM fun y => do pure (encV (← callClo f ik [y]), y)
        iterate f s acc (fun a x => do
          let k := encV (← callClo f ok [x])
          let ms := (keyed.filter fun p => p.1 == k).map (·.2)
          let (stopped, a') ← iterItems f ms a (fun a2 y => do step a2 (← callClo f rf [x, y]))
          pure (!stopped, a'))
    | "select", [fn] => iterate f s acc (fun a x => do step a (← callClo f fn [x]))
    | "where", [fn] =>
        iterate f s acc (fun a x => do
          match ← callClo f fn [x] with
          | .bool true => step a x
          | .bool false => pure (true, a)
          | v => stuck s!"where predicate {vTag v}")
    | "selectMany", [fn] =>
        iterate f s acc (fun a x => do
          let inner ← callClo f fn [x]
          let (stopped, a') ← iterate f inner a step
          pure (!stopped, a'))
    | "selectMany", [fn, res] =>
        -- the collection delegate runs once per outer item, the result delegate once per pair
        iterate f s acc (fun a x => do
          let inner ← callClo f fn [x]
          let (stopped, a') ← iterate f inner a (fun a2 y => do step a2 (← callClo f res [x, y]))
          pure (!stopped, a'))
    | "orderBy", _ | "thenBy", _ =>
        match orderChain 64 self with
        | some (base, keys, fact) => do
            let (_, buf) ← iterate f base (.list []) (fun a x => match a with
              | .list xs => pure (true, .list (xs ++ [x]))
              | _ => stuck "sort buffer")
            let items := match buf with | .list xs => xs | _ => []
            -- the key delegates run once per item, one level after the other, before anything is produced
            -- (the runtime computes no key for a sequence of fewer than two items)
            let cols ← keys.mapM fun (kf, _) => if items.length < 2 then pure (items.map fun _ => V.null) else items.mapM fun x => callClo f kf [x]
            let rows := (List.range items.length).map fun i => (items.getD i .null, cols.map fun c => c.getD i .null)
            let sorted ← liftE (sortStable fact (keys.map (·.2)) rows)
            iterItems f sorted acc step
        | none => stuck "sort chain"
    | "groupBy", kf :: rest => do
        let (_, buf) ← iterate f s (.list []) (fun a x => do
          let k ← callClo f kf [x]
          let e ← match rest with
            | [ef] => callClo f ef [x]
            | _ => pure x
          match a with
          | .list ps => pure (true, .list (ps ++ [.tup [k, e]]))
          | _ => stuck "group buffer")
        let pairs := match buf with
          | .list ps => ps.filterMap fun p => match p with | .tup [k, e] => some (k, e) | _ => none
          | _ => []
        iterItems f ((groupPairs pairs).map fun g => V.grp g.1 g.2) acc step
    | "dictKeys", [] =>
        match s with
        | .ref n => do
            match ← heapGet n with
            | .dobj ver es => iterLive f n ver (es.map (·.1)) acc step
            | _ => stuck "Keys of a non-dictionary"
        | _ => stuck "Keys of a non-dictionary"
    | "dictValues", [] =>
        match s with
        | .ref n => do
            match ← heapGet n with
            | .dobj ver es => iterLive f n ver (es.map (·.2)) acc step
            | _ => stuck "Values of a non-dictionary"
        | _ => stuck "Values of a non-dictionary"
    | o, _ => stuck s!"sequence operator {o}"
/-- All the items of a sequence, in order. -/
def collect : Nat → V → M (List V)
  | 0, _ => stuck "fuel"
  | f + 1, src => do
  let (_, buf) ← iterate f src (.list []) (fun a x => match a with
    | .list xs => pure (true, .list (xs ++ [x]))
    | _ => stuck "buffer")
  match buf with
  | .list xs => pure xs
  | _ => pure []
/-- The length of a sequence the runtime reads by index (a list or array, or a `Select` over one): `Last` and `ElementAt`
run only the delegate of the element they reach. -/
def directLen : Nat → V → M (Option Nat)
  | 0, _ => pure none
  | f + 1, v =>
    match v with
    | .list xs => pure (some xs.length)
    | .arr xs => pure (some xs.length)
    | .ref n => do
        match ← heapGet n with
        | .lobj _ xs => pure (some xs.length)
        | _ => pure none
    | .lazy "select" src [_] _ => directLen f src
    | _ => pure none
def directAt : Nat → V → Nat → M V
  | 0, _, _ => stuck "fuel"
  | f + 1, v, i =>
    match v with
    | .list xs => pure (xs.getD i .null)
    | .arr xs => pure (xs.getD i .null)
    | .ref n => do
        match ← heapGet n with
        | .lobj _ xs => pure (xs.getD i .null)
        | _ => stuck "direct index"
    | .lazy "select" src [fn] _ => do callClo f fn [← directAt f src i]
    | _ => stuck "direct index"
/-- The library members that need the heap or delegates: collections, LINQ to Objects, joining a sequence. -/
def callM : Nat → String → List V → M V
  | 0, _, _ => stuck "fuel"
  | f + 1, fn, args =>
    match fn, args with
    | "LINQ:select", [s, d] => lazyOp "select" s [d] []
    | "LINQ:where", [s, d] => lazyOp "where" s [d] []
    | "LINQ:selectMany", [s, d] => lazyOp "selectMany" s [d] []
    | "LINQ:selectMany2", [s, d, r] => lazyOp "selectMany" s [d, r] []
    | "LINQ:orderBy", [s, d, fact] => lazyOp "orderBy" s [d] [.bool false, fact]
    | "LINQ:orderByDesc", [s, d, fact] => lazyOp "orderBy" s [d] [.bool true, fact]
    | "LINQ:thenBy", [s, d, fact] => lazyOp "thenBy" s [d] [.bool false, fact]
    | "LINQ:thenByDesc", [s, d, fact] => lazyOp "thenBy" s [d] [.bool true, fact]
    | "LINQ:groupBy", [s, k] => lazyOp "groupBy" s [k] []
    | "LINQ:groupBy2", [s, k, e] => lazyOp "groupBy" s [k, e] []
    | "LINQ:distinct", [s] => lazyOp "distinct" s [] []
    | "LINQ:union", [s, t] => if isNullV t then thrownM "ArgumentNullException" else lazyOp "union" s [] [t]
    | "LINQ:intersect", [s, t] => if isNullV t then thrownM "ArgumentNullException" else lazyOp "intersect" s [] [t]
    | "LINQ:except", [s, t] => if isNullV t then thrownM "ArgumentNullException" else lazyOp "except" s [] [t]
    | "LINQ:concat", [s, t] => if isNullV t then thrownM "ArgumentNullException" else lazyOp "concat" s [] [t]
    | "LINQ:join", [o, i, ok, ik, rf] =>
        if isNullV i then thrownM "ArgumentNullException" else lazyOp "join" o [ok, ik, rf] [i]
    | "LINQ:last", [s] => do
        match ← directLen f s with
        | some n => if n == 0 then thrownM "InvalidOperationException" else directAt f s (n - 1)
        | none =>
        match (← collect f s).getLast? with
        | some x => pure x
        | none => thrownM "InvalidOperationException"
    | "LINQ:lastOrDefault", [s, d] => do pure (((← collect f s).getLast?).getD d)
    | "LINQ:elementAt", [s, i] => do
      match ← directLen f s, i with
      | some n, .int k => if k < 0 || k ≥ (n : Int) then thrownM "ArgumentOutOfRangeException" else directAt f s k.toNat
      | _, _ => do
        let xs ← collect f s
        match i with
        | .int k => if k < 0 || k ≥ (xs.length : Int) then thrownM "ArgumentOutOfRangeException" else pure (xs.getD k.toNat .null)
        | v => stuck s!"index {vTag v}"
    | "LINQ:toList", [s] => do
        if s matches .null then thrownM "ArgumentNullException" else
        let xs ← collect f s
        pure (.ref (← heapAlloc (.lobj 0 xs)))
    | "LINQ:toArray", [s] => do
        if s matches .null then thrownM "ArgumentNullException" else
        pure (.arr (← collect f s))
    | "LINQ:toDictionary", [s, k] => toDict f s k none
    | "LINQ:toDictionary2", [s, k, e] => toDict f s k (some e)
    | "LINQ:first", [s] => do
        let (stopped, a) ← iterate f s .unit (fun _ x => pure (false, x))
        if stopped then pure a else thrownM "InvalidOperationException"
    | "LINQ:first1", [s, p] => do
        let (stopped, a) ← iterate f s .unit (fun _ x => do
          match ← callClo f p [x] with
          | .bool true => pure (false, x)
          | _ => pure (true, .unit))
        if stopped then pure a else thrownM "InvalidOperationException"
    | "LINQ:firstOrDefault", [s, d] => do
        let (stopped, a) ← iterate f s .unit (fun _ x => pure (false, x))
        pure (if stopped then a else d)
    | "LINQ:firstOrDefault1", [s, p, d] => do
        let (stopped, a) ← iterate f s .unit (fun _ x => do
          match ← callClo f p [x] with
          | .bool true => pure (false, x)
          | _ => pure (true, .unit))
        pure (if stopped then a else d)
    | "LINQ:any", [s] => do
        match cheapCount (← get).heap 64 s with
        | some c => pure (.bool (c != 0))
        | none => do
          let (stopped, _) ← iterate f s .unit (fun _ _ => pure (false, .unit))
          pure (.bool stopped)
    | "LINQ:any1", [s, p] => do
        let (stopped, _) ← iterate f s .unit (fun _ x => do
          match ← callClo f p [x] with
          | .bool true => pure (false, .unit)
          | _ => pure (true, .unit))
        pure (.bool stopped)
    | "LINQ:all", [s, p] => do
        let (stopped, _) ← iterate f s .unit (fun _ x => do
          match ← callClo f p [x] with
          | .bool true => pure (true, .unit)
          | _ => pure (false, .unit))
        pure (.bool (!stopped))
    | "LINQ:count", [s] => do
        match materialCount (← get).heap s with
        | some c => pure (.int c)
        | none => do
          match s with
          | .lazy "orderBy" _ _ _ | .lazy "thenBy" _ _ _ =>
            match orderChain 64 s with
            | some (base, _, _) => callM f "LINQ:count" [base]
            | none => stuck "sort chain"
          | _ => do
            let (_, a) ← iterate f s (.int 0) (fun a _ => match a with
              | .int n => pure (true, .int (n + 1))
              | _ => stuck "count")
            pure a
    | "LINQ:count1", [s, p] => do
        let (_, a) ← iterate f s (.int 0) (fun a x => do
          match ← callClo f p [x], a with
          | .bool true, .int n => pure (true, .int (n + 1))
          | .bool false, a => pure (true, a)
          | _, _ => stuck "count")
        pure a
    | "LINQ:contains", [s, v] => do
        let (stopped, _) ← iterate f s .unit (fun _ x => pure (!(encV x == encV v), .unit))
        pure (.bool stopped)
    | "LINQ:sumInt", [s] => sumOf f s none 2147483648
    | "LINQ:sumInt1", [s, d] => sumOf f s (some d) 2147483648
    | "LINQ:sumLong", [s] => sumOf f s none 9223372036854775808
    | "LINQ:sumLong1", [s, d] => sumOf f s (some d) 9223372036854775808
    | "LINQ:minInt", [s] => extremum f s true
    | "LINQ:maxInt", [s] => extremum f s false
    | "LINQ:range", [a, b] => do
        let start ← liftE (asInt a)
        let count ← liftE (asInt b)
        if count < 0 || start + count - 1 > 2147483647 then thrownM "ArgumentOutOfRangeException"
        else pure (.list ((List.range count.toNat).map fun i => V.int (start + Int.ofNat i)))
    | "STR:join", [sep, s] => do
        let xs ← collect f s
        let strs ← liftE (xs.mapM joinPiece)
        pure (.str ((← liftE (asStr sep)).intercalate strs))
    | "COLL:List.ctor0", [] => do pure (.ref (← heapAlloc (.lobj 0 [])))
    | "COLL:List.ctor1", [a] => do
        match a with
        | .int n => if n < 0 then thrownM "ArgumentOutOfRangeException" else pure (.ref (← heapAlloc (.lobj 0 [])))
        | .null => thrownM "ArgumentNullException"
        | _ => do pure (.ref (← heapAlloc (.lobj 0 (← collect f a))))
    | "COLL:List.add", [r, v] => withList r fun n ver xs => do heapSet n (.lobj (ver + 1) (xs ++ [v])); pure .unit
    | "COLL:List.clear", [r] => withList r fun n ver _ => do heapSet n (.lobj (ver + 1) []); pure .unit
    | "COLL:List.count", [r] => withList r fun _ _ xs => pure (.int xs.length)
    | "COLL:List.item", [r, i] => withList r fun _ _ xs => do
        match i with
        | .int k => if k < 0 || k ≥ (xs.length : Int) then thrownM "ArgumentOutOfRangeException" else pure (xs.getD k.toNat default)
        | _ => stuck "list index"
    | "COLL:List.setItem", [r, i, v] => withList r fun n ver xs => do
        match i with
        | .int k =>
            if k < 0 || k ≥ (xs.length : Int) then thrownM "ArgumentOutOfRangeException"
            else do heapSet n (.lobj (ver + 1) (xs.set k.toNat v)); pure .unit
        | _ => stuck "list index"
    | "COLL:List.contains", [r, v] => withList r fun _ _ xs => pure (.bool (xs.any fun x => encV x == encV v))
    | "COLL:Dict.ctor0", [] => do pure (.ref (← heapAlloc (.dobj 0 [])))
    | "COLL:Dict.add", [r, k, v] => withDict r fun n ver es => do
        match k with
        | .null => thrownM "ArgumentNullException"
        | _ =>
          if es.any (fun e => encV e.1 == encV k) then thrownM "ArgumentException"
          else do heapSet n (.dobj (ver + 1) (es ++ [(k, v)])); pure .unit
    | "COLL:Dict.item", [r, k] => withDict r fun _ _ es => do
        match k with
        | .null => thrownM "ArgumentNullException"
        | _ =>
          match es.find? (fun e => encV e.1 == encV k) with
          | some e => pure e.2
          | none => thrownM "KeyNotFoundException"
    | "COLL:Dict.setItem", [r, k, v] => withDict r fun n ver es => do
        match k with
        | .null => thrownM "ArgumentNullException"
        | _ =>
          if es.any (fun e => encV e.1 == encV k) then
            do heapSet n (.dobj (ver + 1) (es.map fun e => if encV e.1 == encV k then (e.1, v) else e)); pure .unit
          else do heapSet n (.dobj (ver + 1) (es ++ [(k, v)])); pure .unit
    | "COLL:Dict.tryGetValue", [r, k, d] => withDict r fun _ _ es => do
        match k with
        | .null => thrownM "ArgumentNullException"
        | _ =>
          match es.find? (fun e => encV e.1 == encV k) with
          | some e => pure (.tup [.bool true, e.2])
          | none => pure (.tup [.bool false, d])
    | "COLL:Dict.containsKey", [r, k] => withDict r fun _ _ es => do
        match k with
        | .null => thrownM "ArgumentNullException"
        | _ => pure (.bool (es.any fun e => encV e.1 == encV k))
    | "COLL:Dict.count", [r] => withDict r fun _ _ es => pure (.int es.length)
    | "COLL:Dict.keys", [r] => pure (.lazy "dictKeys" r [] [])
    | "COLL:Dict.values", [r] => pure (.lazy "dictValues" r [] [])
    | "COLL:Dict.getValueOrDefault", [r, k, d] => withDict r fun _ _ es => do
        match k with
        | .null => thrownM "ArgumentNullException"
        | _ =>
          match es.find? (fun e => encV e.1 == encV k) with
          | some e => pure e.2
          | none => pure d
    | n, _ => stuck s!"no model {n}/{args.length}"
/-- `ToDictionary`: key (and element) delegates run per item in order; a duplicate key throws after both ran. -/
def toDict : Nat → V → V → Option V → M V
  | 0, _, _, _ => stuck "fuel"
  | f + 1, s, k, e => do
  match s, k with
  | .null, _ => thrownM "ArgumentNullException"
  | _, .null => thrownM "ArgumentNullException"
  | _, _ => do
    let (_, acc) ← iterate f s (.list []) (fun a x => do
      let key ← callClo f k [x]
      let el ← match e with
        | some ef => callClo f ef [x]
        | none => pure x
      match key, a with
      | .null, _ => thrownM "ArgumentNullException"
      | _, .list es =>
        if es.any (fun p => match p with | .tup [k0, _] => encV k0 == encV key | _ => false) then thrownM "ArgumentException"
        else pure (true, .list (es ++ [.tup [key, el]]))
      | _, _ => stuck "dictionary buffer")
    let es := match acc with
      | .list ps => ps.filterMap fun p => match p with | .tup [k0, v0] => some (k0, v0) | _ => none
      | _ => []
    pure (.ref (← heapAlloc (.dobj 0 es)))
/-- `Sum` over int or long: the runtime's checked addition (an overflow throws). -/
def sumOf : Nat → V → Option V → Int → M V
  | 0, _, _, _ => stuck "fuel"
  | f + 1, s, sel, bound => do
  let (_, acc) ← iterate f s (.int 0) (fun a x => do
    let y ← match sel with
      | some d => callClo f d [x]
      | none => pure x
    match a, y with
    | .int t, .int v =>
      let r := t + v
      if r ≥ bound || r < -bound then thrownM "OverflowException" else pure (true, .int r)
    | _, _ => stuck "Sum of a non-integer")
  pure acc
/-- `Min` and `Max` of integers: an empty sequence throws. -/
def extremum : Nat → V → Bool → M V
  | 0, _, _ => stuck "fuel"
  | f + 1, s, isMin => do
  let (_, acc) ← iterate f s .unit (fun a x => do
    match a, x with
    | .unit, .int _ => pure (true, x)
    | .int t, .int v => pure (true, .int (if isMin then min t v else max t v))
    | _, _ => stuck "Min or Max of a non-integer")
  match acc with
  | .unit => thrownM "InvalidOperationException"
  | v => pure v
/-- Executes a statement. The fuel bounds the nesting and the loops: running out is stuck, never a value. -/
def exec : Nat → S → M Flow
  | 0, _ => stuck "fuel"
  | f + 1, s =>
    match s with
    | .skip => pure .normal
    | .assign x e => do putVar x (← evalE f e); pure .normal
    | .declBox x e => do declCell x (← evalE f e); pure .normal
    | .setIdx x i e => do
        let iv ← evalE f i
        let v ← evalE f e
        match ← getVar x, iv with
        | .arr xs, .int n =>
            if n < 0 || n ≥ (xs.length : Int) then thrownM "IndexOutOfRangeException"
            else do putVar x (.arr (xs.set n.toNat v)); pure .normal
        | _, _ => stuck s!"element store on a non-array {x}"
    | .setField x field e => do
        let v ← evalE f e
        match ← getVar x with
        | .obj fs => do putVar x (.obj (setFieldIn fs field v)); pure .normal
        | _ => stuck s!"field store on a non-object {x}"
    | .eval e => do let _ ← evalE f e; pure .normal
    | .brk => pure .brk
    | .cont => pure .cont
    | .ret e => do pure (.ret (← evalE f e))
    | .throw e => do
        match ← evalE f e with
        | .exn name => thrownM name
        | v => stuck s!"throw {vTag v}"
    | .seq ss => execSeq f ss
    | .ite c t g => do
        match ← evalE f c with
        | .bool true => exec f t
        | .bool false => exec f g
        | v => stuck s!"condition {vTag v}"
    | .loop c body step => execLoop f c body step
    | .forEach x coll body => do
        let src ← evalE f coll
        -- the loop variable is a new variable for every item (C# 5): a captured one is boxed by the body's first statement
        let (stopped, res) ← iterate f src .unit (fun _ item => do
          modify fun st => { st with env := setVar st.env x item }
          match ← exec f body with
          | .normal | .cont => pure (true, .unit)
          | .brk => pure (false, .tup [.int 1])
          | .ret v => pure (false, .tup [.int 2, v]))
        if !stopped then pure .normal else
        match res with
        | .tup [.int 2, v] => pure (.ret v)
        | _ => pure .normal
    | .setStatic doc e => do putStatic doc (← evalE f e); pure .normal
    | .switchScope body => do
        match ← exec f body with
        | .brk => pure .normal
        | other => pure other
    | .tryCatch body catches fin => do
        let r ← attempt (exec f body)
        let r2 ← match r with
          | .error (.thrown n) =>
            match catches.find? (fun c => c.1 == "object" || c.1 == "System.Object" || ((exnChain n).getD []).contains c.1) with
            | some (_, var, handler) => do
                if (exnChain n).isNone && !(catches.any fun c => c.1 == "System.Exception" || c.1 == "object" || c.1 == "System.Object") then
                  stuck s!"exception type {n} has no base chain in the models"
                else
                  modify fun s =>
                    let env1 := match var with
                      | some x => setVar s.env x (.exn n)
                      | none => s.env
                    { s with env := setVar env1 "$exn" (.exn n) }
                  attempt (exec f handler)
            | none =>
              if (exnChain n).isNone then
                -- an exception of a type the models do not list is caught by `Exception` and by no other clause
                match catches.find? (fun c => c.1 == "System.Exception") with
                | some (_, var, handler) => do
                    modify fun s =>
                      let env1 := match var with
                        | some x => setVar s.env x (.exn n)
                        | none => s.env
                      { s with env := setVar env1 "$exn" (.exn n) }
                    attempt (exec f handler)
                | none => pure (Except.error (Fail.thrown n))
              else pure (Except.error (Fail.thrown n))
          | other => pure other
        let finish : Except Fail Flow → M Flow := fun r => match r with
          | .ok fl => pure fl
          | .error e => throw e
        match fin with
        | none => finish r2
        | some fb =>
          match r2 with
          | .error (.stuck m) => throw (.stuck m)
          | _ => do
            match ← exec f fb with
            | .normal => finish r2
            | other => pure other
    | .usingScope x dispose async body => do
        let r ← tryCatch (do let fl ← exec f body; pure (Except.ok fl)) (fun e => pure (Except.error e))
        let v ← getVar x
        let _ ← doEffect dispose async [v]
        match r with
        | .ok fl => pure fl
        | .error e => throw e
def execSeq : Nat → List S → M Flow
  | 0, _ => stuck "fuel"
  | _, [] => pure .normal
  | f + 1, s :: rest => do
      let flow ← exec f s
      match flow with
      | .normal => execSeq f rest
      | other => pure other
def execLoop : Nat → E → S → S → M Flow
  | 0, _, _, _ => stuck "fuel"
  | f + 1, c, body, step => do
      match ← evalE f c with
      | .bool false => pure .normal
      | .bool true =>
        let flow ← exec f body
        match flow with
        | .normal | .cont =>
          let flow2 ← exec f step
          match flow2 with
          | .normal => execLoop f c body step
          | other => pure other
        | .brk => pure .normal
        | other => pure other
      | v => stuck s!"loop condition {vTag v}"
end

/-- Evaluate each provider stage once in source order, without cancellation or a previous
incremental cache. A selector receives the same unrequested cancellation state for each file. -/
def providerValues : Nat → V → M (List V)
  | 0, _ => stuck "generator provider depth"
  | _ + 1, .arr files => do
      for file in files do
        match file with
        | .obj fs =>
          match fs.lookup "Path", fs.lookup "Text" with
          | some (.str _), some (.str _) | some (.str _), some .null => pure ()
          | _, _ => stuck "unsupported additional text fields"
        | _ => stuck "additional text expected"
      pure files
  | f + 1, .lazy "generator.where" src [pred] [] => do
      unless (pred matches .clo _ []) do stuck "unsupported generator predicate"
      let files ← providerValues f src
      files.filterM fun file => do liftE (asBool (← callClo fuelFor pred [file]))
  | f + 1, .lazy "generator.select" src [sel] [] => do
      unless (sel matches .clo _ []) do stuck "unsupported generator selector"
      let files ← providerValues f src
      let token := V.obj [("IsCancellationRequested", .bool false)]
      files.mapM fun file => do
        let value ← callClo fuelFor sel [file, token]
        pure (V.str (← liftE (asStr value)))
  | _, _ => stuck "unsupported generator provider"

/-- Run the registered output actions only after successful initialization. Calls without
registrations leave the state unchanged. Shared incremental caches are outside this model. -/
def runSourceOutputs : M Unit := do
  let outputs := (← get).sourceOutputs
  if outputs.isEmpty then return ()
  modify fun s => { s with sourceOutputs := [] }
  for (provider, action) in outputs do
    let .lazy "generator.collect" src [] [] := provider | stuck "expected a collected provider"
    let values ← providerValues fuelFor src
    let .unit ← callClo fuelFor action [.obj [], .arr values] | stuck "source output action must return void"
    pure ()
  unless (← get).sourceOutputs.isEmpty do stuck "nested generator registration"

/-- The values a case gives the member are objects on the heap: a list is a `List<T>` with an identity. -/
def internV : Nat → V → M V
  | 0, v => pure v
  | d + 1, v =>
    match v with
    | .list xs => do
        let ys ← xs.mapM (internV d)
        pure (.ref (← heapAlloc (.lobj 0 ys)))
    | .obj fs => do pure (.obj (← fs.mapM fun (n, x) => do pure (n, ← internV d x)))
    | .tup xs => do pure (.tup (← xs.mapM (internV d)))
    | o => pure o

def internEnv : M Unit := do
  let env := (← get).env
  let env' ← env.mapM fun (n, v) => do pure (n, ← internV 8 v)
  modify fun s => { s with env := env' }

/-- A result as a value the oracle's encoding reads: references are followed, a deferred sequence is enumerated (the
oracle enumerates an `IEnumerable` it is given), a dictionary is outside the encoding. -/
def resolveV : Nat → V → M V
  | 0, v => pure v
  | d + 1, v =>
    match v with
    | .ref n => do
        match ← heapGet n with
        | .lobj _ xs => do pure (.list (← xs.mapM (resolveV d)))
        | _ => stuck "a dictionary result is outside the output encoding"
    | .lazy op s fns ex => do
        let xs ← collect fuelFor (.lazy op s fns ex)
        pure (.list (← xs.mapM (resolveV d)))
    | .grp _ items => do pure (.list (← items.mapM (resolveV d)))
    | .obj fs => do pure (.obj (← fs.mapM fun (n, x) => do pure (n, ← resolveV d x)))
    | .tup xs => do pure (.tup (← xs.mapM (resolveV d)))
    | .arr xs => do pure (.arr (← xs.mapM (resolveV d)))
    | .list xs => do pure (.list (← xs.mapM (resolveV d)))
    | .task fault x => do pure (.task fault (← resolveV d x))
    | o => pure o

/-- A comma-separated list of integers (`-` is empty). -/
def intItems (v : String) : Except String (List V) :=
  if v == "-" then .ok [] else
  (String.splitOn v ",").mapM fun (t : String) =>
    match t.toInt? with
    | some n => Except.ok (V.int n)
    | none => Except.error s!"bad int {t}"

/-- The input tokens of the oracle: `s:HEX`, `i:N`, `c:N`, `b:0|1`, `a:N,N,...` (char[]), `A:HEX,HEX,...` (string[];
`A:-` is the empty array), `q:HEX` (the query string of the HTTP request), `L:` (SqlColumn lists). -/
def decodeScalar (tok : String) : Except String V :=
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
  | "S:" => .ok (.obj [])
  | "d:" => .ok .null
  | "n:" => .ok .null
  | "f:" =>
      if v.length == 16 && v.all isHexDigit then .ok (.dbl (Float.ofBits (v.foldl (fun a c => a * 16 + hexVal c) 0).toUInt64))
      else .error s!"bad double {tok}"
  | "I:" => (intItems v).map V.list
  | "J:" => (intItems v).map V.arr
  | "Z:" => if v == "-" then .ok (.list []) else .ok (.list ((String.splitOn v ",").map fun h => V.str (unhex h)))
  | "l:" => match v.toInt? with
      | some n => .ok (.int n)
      | none => .error s!"bad long {tok}"

  | "q:" => match parseQuery (unhex v) with
      | .ok q => .ok q
      | .error _ => .error s!"query outside the model {tok}"
  | "A:" => if v == "-" then .ok (.arr []) else .ok (.arr ((String.splitOn v ",").map fun h => V.str (unhex h)))
  | "y:" => .ok (.typ (unhex v))
  | "x:" => .ok (.exn v)
  | "o:" => .ok (.obj [("$type", .str (unhex v))])
  | "H:" =>
      -- the state of a `Dictionary<string, long>`: `HEXKEY=N` items separated by commas (`-` is empty)
      if v == "-" then .ok (.dobj 0 []) else
      ((String.splitOn v ",").mapM fun item =>
        match String.splitOn item "=" with
        | [k, n] => match n.toInt? with
            | some i => Except.ok (V.str (unhex k), V.int i)
            | none => Except.error s!"bad dictionary item {item}"
        | _ => Except.error s!"bad dictionary item {item}").map fun es => V.dobj 0 es
  | "L:" =>
      if v.isEmpty then .ok (.list []) else
      .ok (.list ((String.splitOn v ";").map fun item =>
        match String.splitOn item "." with
        | [n, t, bl] => V.obj [("Name", .str (unhex n)), ("SqlType", .str (unhex t)), ("Nullable", .bool (bl == "1"))]
        | _ => V.unit))
  | "a:" => if v.isEmpty then .ok (.arr []) else
      .ok (.arr (((String.splitOn v ",").map (fun n => V.chr (n.toNat?.getD 0)))))
  | _ => .error s!"bad token {tok}"

/-- A token, with the row lists: `R:` (the rows a query answers: rows separated by `;`, fields by `|`, each `Name=token`)
and `T:` (a list of `SqlTable`: tables separated by `;`, each `hexname:` and the column list (`hexname.hextype.0|1` items) with `,` between items). -/
def decodeTok (tok : String) : Except String V :=
  let v := String.ofList (tok.toList.drop 2)
  match String.ofList (tok.toList.take 2) with
  | "R:" =>
      if v.isEmpty then .ok (.list []) else
      (String.splitOn v ";").mapM (fun row =>
        (String.splitOn row "|").mapM (fun fld =>
          match String.splitOn fld "=" with
          | [n, t] => do pure (n, ← decodeScalar t)
          | _ => .error s!"bad row field {fld}") |>.map V.obj) |>.map V.list
  | "T:" =>
      if v.isEmpty then .ok (.list []) else
      (String.splitOn v ";").mapM (fun item =>
        match String.splitOn item ":" with
        | [n, cols] => do
            let cs ← decodeScalar ("L:" ++ cols.replace "," ";")
            pure (V.obj [("Name", .str (unhex n)), ("Columns", cs)])
        | _ => .error s!"bad table {item}") |>.map V.list
  | _ => decodeScalar tok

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
  | .dbl x => .dbl (x + 1.0)
  | v => v

def mutPat : Pat → Pat
  | .const v => .const (mutV v)
  | .neg p => .neg (mutPat p)
  | .and p q => .and (mutPat p) (mutPat q)
  | .or p q => .or (mutPat p) (mutPat q)
  | .rel op c => .rel op (mutV c)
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
  | .coalesce a b => .coalesce (mutE a) (mutE b)
  | .callFn d args => .callFn d (mutEs args)
  | .lam fn caps => .lam fn caps
  | .invoke fe args => .invoke (mutE fe) (mutEs args)
  | .isPat e p => .isPat (mutE e) (mutPat p)
  | .static d => .static d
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
  | .declBox x e => .declBox x (mutE e)
  | .setStatic d e => .setStatic d (mutE e)
  | .switchScope b => .switchScope (mutS b)
  | .tryCatch b cs fin => .tryCatch (mutS b) (mutCs cs) (mutOpt fin)
  | .skip => .skip
def mutCs : List (String × Option String × S) → List (String × Option String × S)
  | [] => []
  | (t, v, h) :: rest => (t, v, mutS h) :: mutCs rest
def mutOpt : Option S → Option S
  | none => none
  | some b => some (mutS b)
def mutSs : List S → List S
  | [] => []
  | s :: rest => mutS s :: mutSs rest
end

end CsharpExport.Kernel
