import CsharpExport.Model
/-!
# The layer-3 kernel for a subset of C# (WG-6542)

The kernel is what a translated C# body means. Values are C# strings, UTF-16 code units (`chr`), 32-bit ints
(`int`, in-domain: no overflow), bools, string and char arrays, exception objects (`exn`) and records of a parameter
object (`rec`, the read-only properties of a type the function reads). Statements have the C# flows: normal, `break`,
`continue`, `return` and `throw`. Loops and everything that can run forever take fuel; a call that the kernel does not
model is stuck, which is a disagreement (never a silent pass).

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
  | unit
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
  deriving Inhabited

/-- Statements. -/
inductive S where
  | assign (x : String) (e : E)
  | seq (ss : List S)
  | ite (c : E) (t f : S)
  | loop (c : E) (body : S) (step : S)
  | forEach (x : String) (coll : E) (body : S)
  | brk
  | cont
  | ret (e : E)
  | throw (e : E)
  | setField (x : String) (field : String) (e : E)
  | skip
  deriving Inhabited

abbrev Env := List (String × V)

def lookupVar (env : Env) (x : String) : Option V := (env.find? (·.1 == x)).map (·.2)

/-- Sets a field of an object's field list (a new field is added). -/
def setFieldIn (fs : List (String × V)) (field : String) (v : V) : List (String × V) :=
  if fs.any (·.1 == field) then fs.map (fun p => if p.1 == field then (field, v) else p) else fs ++ [(field, v)]

def setVar (env : Env) (x : String) (v : V) : Env :=
  if env.any (·.1 == x) then env.map (fun p => if p.1 == x then (x, v) else p) else env ++ [(x, v)]

/-- The character codes of a string, by UTF-16 unit (ASCII in-domain). -/
def codes (s : String) : List Nat := s.toList.map Char.toNat

def chrOf (c : Nat) : Char := Char.ofNat c

/-- `s.Substring(st, ln)`: a range outside the string throws `ArgumentOutOfRangeException`. -/
def substr (s : String) (st ln : Int) : V :=
  if st < 0 || ln < 0 || st + ln > (s.length : Int) then .exn "ArgumentOutOfRangeException"
  else .str (String.ofList ((s.toList.drop st.toNat).take ln.toNat))

/-- `String.Split(char[], options)`: the pieces between the separators; `RemoveEmptyEntries` (1) drops empty pieces,
`None` (0) keeps them. The input `""` is one empty piece. -/
def splitOn (s : String) (seps : List Nat) (opt : Int) : Except String V :=
  if opt != 0 && opt != 1 then .error s!"stuck:split options {opt}" else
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

/-- The scalar encodings (a value that is not an object or a list). -/
def encScalar : V → String
  | .str s => "s:" ++ hexOf s
  | .chr c => "c:" ++ toString c
  | .int n => "i:" ++ toString n
  | .bool b => "b:" ++ (if b then "1" else "0")
  | .arr xs => "as:" ++ ",".intercalate (xs.map (fun v => match v with | .str s => hexOf s | _ => "?"))
  | .exn name => "x:" ++ name
  | .unit => "n:"
  | _ => "?"

/-- The output encoding (fuel bounds the nesting): an object is `r:` and its fields by name; a list is `L:` and its
items separated by `;` (the oracle's `Enc`: a SchemaGen object, an enumerable of them). -/
def encFuel : Nat → V → String
  | 0, _ => "?"
  | f + 1, .obj fs =>
      "r:" ++ "|".intercalate ((fs.toArray.qsort (fun a b => a.1 < b.1)).toList.map (fun p => p.1 ++ "=" ++ encFuel f p.2))
  | f + 1, .list xs => "L:" ++ ";".intercalate (xs.map (encFuel f))
  | _, v => encScalar v

def encV (v : V) : String := encFuel 16 v

/-- The constructor of a value, for messages. -/
def vTag : V → String
  | .str _ => "string" | .chr _ => "char" | .int _ => "int" | .bool _ => "bool"
  | .arr _ => "array" | .exn _ => "exception" | .obj _ => "object" | .list _ => "list" | .unit => "unit"

def asInt : V → Except String Int
  | .int n => .ok n
  | v => .error s!"stuck:int expected {vTag v}"

def asStr : V → Except String String
  | .str s => .ok s
  | v => .error s!"stuck:string expected {vTag v}"

def asBool : V → Except String Bool
  | .bool b => .ok b
  | v => .error s!"stuck:bool expected {vTag v}"

def asChr : V → Except String Nat
  | .chr c => .ok c
  | v => .error s!"stuck:char expected {vTag v}"

/-- The library models. The name is the .NET member's documentation id (or `OP:` for an operator). -/
def model (name : String) (args : List V) : Except String V :=
  match name, args with
  | "P:System.String.Length", [s] => do pure (.int (← asStr s).length)
  | "P:System.String.Chars(System.Int32)", [s, i] => do
      let s ← asStr s
      let i ← asInt i
      if i < 0 || i ≥ (s.length : Int) then pure (.exn "IndexOutOfRangeException")
      else pure (.chr ((codes s).getD i.toNat 0))
  | "M:System.String.Substring(System.Int32,System.Int32)", [s, st, ln] => do
      pure (substr (← asStr s) (← asInt st) (← asInt ln))
  | "M:System.String.Split(System.Char[],System.StringSplitOptions)", [s, .arr seps, o] => do
      let seps ← seps.mapM asChr
      splitOn (← asStr s) seps (← asInt o)
  | "M:System.Char.ToUpperInvariant(System.Char)", [c] => do
      let c ← asChr c
      if c ≥ 128 then .error s!"stuck:ToUpperInvariant outside ASCII {c}"
      else if 97 ≤ c && c ≤ 122 then pure (.chr (c - 32)) else pure (.chr c)
  | "M:System.Text.StringBuilder.#ctor", [] => pure (.str "")
  | "M:System.Text.StringBuilder.Append(System.Char)", [b, c] => do
      pure (.str ((← asStr b) ++ (chrOf (← asChr c)).toString))
  | "M:System.Text.StringBuilder.Append(System.String)", [b, v] => do
      pure (.str ((← asStr b) ++ (← asStr v)))
  | "M:System.Text.StringBuilder.Append(System.String,System.Int32,System.Int32)", [b, v, st, ln] => do
      match substr (← asStr v) (← asInt st) (← asInt ln) with
      | .str piece => pure (.str ((← asStr b) ++ piece))
      | other => pure other
  | "M:System.Text.StringBuilder.ToString", [b] => do pure (.str (← asStr b))
  | "M:System.FormatException.#ctor(System.String)", [_] => pure (.exn "FormatException")
  | "F:System.StringSplitOptions.None", [] => pure (.int 0)
  | "F:System.StringSplitOptions.RemoveEmptyEntries", [] => pure (.int 1)
  | "OP:ImplicitWidening(System.Int32,System.Int64)", [a] => do pure (.int (← asInt a))
  | "OP:LogicalNot(System.Boolean)", [b] => do pure (.bool (!(← asBool b)))
  | "OP:UnaryNegation(System.Int32)", [a] => do pure (.int (-(← asInt a)))
  | "OP:Subtract(System.Int32,System.Int32)", [a, b] => do pure (.int ((← asInt a) - (← asInt b)))
  | "OP:LessThan(System.Int32,System.Int32)", [a, b] => do pure (.bool ((← asInt a) < (← asInt b)))
  | n, _ => .error s!"stuck:no model {n}/{args.length}"

/-- A binary operator of C#, on the kernel's values. -/
def binOp (op : String) (a b : V) : Except String V :=
  match op, a, b with
  | "Add", .str x, .str y => .ok (.str (x ++ y))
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
  | o, _, _ => .error s!"stuck:operator {o}"

def evalE (env : Env) : E → Except String V
  | .lit v => .ok v
  | .var x => match lookupVar env x with
      | some v => .ok v
      | none => .error s!"stuck:unbound {x}"
  | .bin op a b => do binOp op (← evalE env a) (← evalE env b)
  | .not a => do
      match ← evalE env a with
      | .bool b => pure (.bool (!b))
      | v => .error s!"stuck:not {vTag v}"
  | .toInt a => do pure (.int (← asChr (← evalE env a)))
  | .cond c t f => do
      match ← evalE env c with
      | .bool true => evalE env t
      | .bool false => evalE env f
      | v => .error s!"stuck:condition {vTag v}"
  | .call fn args => do model fn (← args.mapM (evalE env))
  | .field name e => do
      match ← evalE env e with
      | .obj fs => match fs.lookup name with
          | some v => pure v
          | none => .error s!"stuck:no field {name}"
      | v => .error s!"stuck:field of {vTag v}"
  | .arrOf xs => do pure (.arr (← xs.mapM (evalE env)))
  | .toStr e => do
      match ← evalE env e with
      | .str s => pure (.str s)
      | .chr c => pure (.str (chrOf c).toString)
      | .int n => pure (.str (toString n))
      | .bool b => pure (.str (if b then "True" else "False"))
      | v => .error s!"stuck:string of {vTag v}" 

/-- A statement's flow. `exc` is a thrown exception (the .NET type's name). -/
inductive Flow where
  | normal
  | brk
  | cont
  | ret (v : V)
  | exc (name : String)

/-- Executes a statement. Fuel bounds every loop: running out is stuck, never a value. -/
def exec : Nat → Env → S → Except String (Flow × Env)
  | 0, _, _ => .error "stuck:fuel"
  | fuel + 1, env, s =>
    match s with
    | .skip => .ok (.normal, env)
    | .assign x e => do pure (.normal, setVar env x (← evalE env e))
    | .setField x field e => do
        let v ← evalE env e
        match lookupVar env x with
        | some (.obj fs) => pure (.normal, setVar env x (.obj (setFieldIn fs field v)))
        | _ => .error s!"stuck:field store on a non-object {x}" 
    | .brk => .ok (.brk, env)
    | .cont => .ok (.cont, env)
    | .ret e => do pure (.ret (← evalE env e), env)
    | .throw e => do
        match ← evalE env e with
        | .exn name => pure (.exc name, env)
        | v => .error s!"stuck:throw {vTag v}"
    | .seq ss => execSeq fuel env ss
    | .ite c t f => do
        match ← evalE env c with
        | .bool true => exec fuel env t
        | .bool false => exec fuel env f
        | v => .error s!"stuck:condition {vTag v}"
    | .loop c body step => execLoop fuel env c body step
    | .forEach x coll body => do
        match ← evalE env coll with
        | .arr xs => execEach fuel env x xs body
        | v => .error s!"stuck:foreach over {vTag v}"

where
  execSeq : Nat → Env → List S → Except String (Flow × Env)
    | _, env, [] => .ok (.normal, env)
    | fuel, env, s :: rest => do
        let (flow, env') ← exec fuel env s
        match flow with
        | .normal => execSeq fuel env' rest
        | other => pure (other, env')
  execLoop : Nat → Env → E → S → S → Except String (Flow × Env)
    | 0, _, _, _, _ => .error "stuck:fuel"
    | fuel + 1, env, c, body, step => do
        match ← evalE env c with
        | .bool false => pure (.normal, env)
        | .bool true =>
          let (flow, env') ← exec fuel env body
          match flow with
          | .normal | .cont =>
            let (flow2, env'') ← exec fuel env' step
            match flow2 with
            | .normal => execLoop fuel env'' c body step
            | other => pure (other, env'')
          | .brk => pure (.normal, env')
          | other => pure (other, env')
        | v => .error s!"stuck:loop condition {vTag v}"
  execEach : Nat → Env → String → List V → S → Except String (Flow × Env)
    | _, env, _, [], _ => .ok (.normal, env)
    | 0, _, _, _, _ => .error "stuck:fuel"
    | fuel + 1, env, x, v :: rest, body => do
        let env1 := setVar env x v
        let (flow, env2) ← exec fuel env1 body
        match flow with
        | .normal | .cont => execEach fuel env2 x rest body
        | .brk => pure (.normal, env2)
        | other => pure (other, env2)

/-- The input tokens of the oracle: `s:HEX`, `i:N`, `c:N`, `b:0|1`, `a:N,N,...` (char[]). -/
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
  | "b:" => .ok (.bool (v == "1"))
  | "L:" =>
      if v.isEmpty then .ok (.list []) else
      .ok (.list ((String.splitOn v ";").map fun item =>
        match String.splitOn item "." with
        | [n, t, bl] => V.obj [("Name", .str (unhex n)), ("SqlType", .str (unhex t)), ("Nullable", .bool (bl == "1"))]
        | _ => V.unit))
  | "a:" => if v.isEmpty then .ok (.arr []) else
      .ok (.arr (((String.splitOn v ",").map (fun n => V.chr (n.toNat?.getD 0)))))
  | _ => .error s!"bad token {tok}"

/-- The mutant of a kernel body (WG-6542 mutation check): every literal is changed (ints and chars by one, strings
get a suffix, bools flip), so a check that discriminates must disagree on the recorded cases. -/
def mutV : V → V
  | .int n => .int (n + 1)
  | .chr c => .chr (c + 1)
  | .str s => .str (s ++ "#")
  | .bool b => .bool (!b)
  | v => v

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
def mutEs : List E → List E
  | [] => []
  | e :: rest => mutE e :: mutEs rest
end

mutual
def mutS : S → S
  | .assign x e => .assign x (mutE e)
  | .seq ss => .seq (mutSs ss)
  | .ite c t f => .ite (mutE c) (mutS t) (mutS f)
  | .loop c b st => .loop (mutE c) (mutS b) (mutS st)
  | .forEach x c b => .forEach x (mutE c) (mutS b)
  | .brk => .brk
  | .cont => .cont
  | .ret e => .ret (mutE e)
  | .throw e => .throw (mutE e)
  | .setField x f e => .setField x f (.bin "Add" (mutE e) (.lit (.str "#")))
  | .skip => .skip
def mutSs : List S → List S
  | [] => []
  | s :: rest => mutS s :: mutSs rest
end

end CsharpExport.Kernel
