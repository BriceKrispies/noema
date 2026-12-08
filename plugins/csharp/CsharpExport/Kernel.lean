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
  | dbl (x : Float)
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
  | coalesce (a b : E)
  | callFn (doc : String) (args : List E)
  | hof (kind : String) (src : E) (x : String) (body : E)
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
  | "M:System.Text.StringBuilder.AppendLine(System.String)", [b, v, nl] => do
      pure (.str ((← asStr b) ++ (← asStr v) ++ (← asStr nl)))
  | "M:System.Text.StringBuilder.AppendLine", [b, nl] => do pure (.str ((← asStr b) ++ (← asStr nl)))
  | "OP:Divide(System.Int32)", [a, b] => do
      let y ← asInt b
      if y == 0 then .error (.stuck "integer division by zero") else pure (.int (Int.tdiv (← asInt a) y))
  | "OP:Divide(System.Int64)", [a, b] => do
      let y ← asInt b
      if y == 0 then .error (.stuck "integer division by zero") else pure (.int (Int.tdiv (← asInt a) y))
  | "M:System.String.Trim", [s] => do pure (.str (trimEnd (trimStart (← asStr s))))
  | "M:System.String.TrimStart", [s] => do pure (.str (trimStart (← asStr s)))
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
  | "Divide", .dbl x, .dbl y => .ok (.dbl (x / y))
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
    | k, _ =>
      if k.startsWith "store." then
        -- a call of the database store a rule is given: the host answers; the call is recorded with its arguments
        match args with
        | _ :: rest => do
          logEffect ("store " ++ (k.drop 6).toString ++ "(" ++ ",".intercalate (rest.map encV) ++ ")")
          hostAnswer
        | [] => stuck s!"no effect {k}/0"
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

/-- A stable sort by integer key (equal keys keep their order), as `OrderBy` sorts. -/
def insertionSort (xs : List (Int × V)) : List V :=
  let insert (p : Int × V) (sorted : List (Int × V)) : List (Int × V) :=
    let before := sorted.takeWhile (fun q => q.1 ≤ p.1)
    before ++ [p] ++ sorted.drop before.length
  (xs.foldl (fun acc p => insert p acc) []).map (·.2)

/-- The items of a collection value. -/
def itemsOf : V → Option (List V)
  | .list xs => some xs
  | .arr xs => some xs
  | .str s => some (s.toList.map fun c => V.chr c.toNat)
  | _ => none

/-- The result of a higher-order operation, from the lambda's value on each item. -/
def hofResult (kind : String) (items results : List V) : M V :=
  match kind with
  | "select" => pure (.list results)
  | "where" => do
      let keep ← liftE ((results.zip items).mapM fun (r, v) => do
        match r with
        | .bool b => pure (if b then [v] else [])
        | o => throw (Fail.stuck s!"where predicate {vTag o}"))
      pure (.list keep.flatten)
  | "orderBy" => do
      let keyed ← liftE ((results.zip items).mapM fun (r, v) => do
        match r with
        | .int k => pure (k, v)
        | o => throw (Fail.stuck s!"sort key {vTag o} (only integer keys are modelled)"))
      pure (.list (insertionSort keyed))
  | k => stuck s!"higher-order operation {k}"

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
        let r ← liftE (model fn vals)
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
    | .hof kind src x body => do
        match itemsOf (← evalE f src) with
        | some items =>
          let results ← hofItems f x body items
          hofResult kind items results
        | none => stuck s!"{kind} over a non-collection"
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
/-- The lambda's value on each item, in order, with the parameter bound to the item (the scope is restored). -/
def hofItems : Nat → String → E → List V → M (List V)
  | 0, _, _, _ => stuck "fuel"
  | _, _, _, [] => pure []
  | f + 1, x, body, v :: rest => do
      let saved := (← get).env
      putVar x v
      let y ← evalE f body
      modify fun s => { s with env := saved }
      pure (y :: (← hofItems f x body rest))
/-- Executes a statement. The fuel bounds the nesting and the loops: running out is stuck, never a value. -/
def exec : Nat → S → M Flow
  | 0, _ => stuck "fuel"
  | f + 1, s =>
    match s with
    | .skip => pure .normal
    | .assign x e => do putVar x (← evalE f e); pure .normal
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
        match itemsOf (← evalE f coll) with
        | some xs => execEach f x xs body
        | none => stuck "foreach over a non-collection"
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
def execEach : Nat → String → List V → S → M Flow
  | _, _, [], _ => pure .normal
  | 0, _, _, _ => stuck "fuel"
  | f + 1, x, v :: rest, body => do
      putVar x v
      let flow ← exec f body
      match flow with
      | .normal | .cont => execEach f x rest body
      | .brk => pure .normal
      | other => pure other
end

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
  | "Z:" => if v == "-" then .ok (.list []) else .ok (.list ((String.splitOn v ",").map fun h => V.str (unhex h)))
  | "l:" => match v.toInt? with
      | some n => .ok (.int n)
      | none => .error s!"bad long {tok}"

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
  | .hof k s x b => .hof k (mutE s) x (mutE b)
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
