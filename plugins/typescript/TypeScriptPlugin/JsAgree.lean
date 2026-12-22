import TypeScriptPlugin.JsCensus
import Noema.Core.Machine
import Noema.Query.Branches
/-!
# Per-function agreement with Node 24.15.0 (WG-6576)

A recorded case is one line: `id TAB key TAB argument TAB ...`, where `key` is the construct key of a translated
function and each argument is one `js.Value` written as `undef`, `null`, `bool:0`, `bool:1`, `num:<16 hex digits of the
binary64 bits>` or `str:<4 hex digits per UTF-16 unit>`. The expected output for a case is the same text the Node driver
(`plugins/typescript/agreement/driver.mjs`) prints for the same call, on a line `id TAB output`:

* `undef`, `null`, `bool:0`, `bool:1`;
* `num:<16 hex digits>` for a number (`num:nan` for any NaN, since NaN payloads are not observable in JavaScript);
* `str:<hex>` for a string; `fail:<name>` for a kernel failure (a runtime todo); `throw:...` for a JavaScript exception.

The run is the reference machine (`Noema.run`) on the translated definition applied to the arguments. Agreement means
the two texts are equal for every case. A disagreement is printed with the case, the expectation and the result.
-/
namespace TypeScriptPlugin.JsAgree

open Noema TypeScriptPlugin.JsLib TypeScriptPlugin.JsTranslate TypeScriptPlugin.JsCensus

/-- The string without its first `k` characters. -/
def dropStr (s : String) (k : Nat) : String := String.ofList (s.toList.drop k)

/-- The first `k` characters. -/
def takeStr (s : String) (k : Nat) : String := String.ofList (s.toList.take k)

/-- The string without trailing carriage returns, spaces and tabs. -/
def rtrimStr (s : String) : String :=
  String.ofList ((s.toList.reverse.dropWhile fun c => c == '
' || c == '\r' || c == ' ' || c == '	').reverse)

/-- A natural number in `width` lowercase hexadecimal digits. -/
def hexN (n : Nat) (width : Nat) : String :=
  let s := String.ofList (Nat.toDigits 16 n)
  String.ofList (List.replicate (width - s.length) '0') ++ s

def hexVal (c : Char) : Option Nat :=
  if '0' ≤ c && c ≤ '9' then some (c.toNat - 48)
  else if 'a' ≤ c && c ≤ 'f' then some (c.toNat - 87)
  else none

/-- The number a string of hexadecimal digits denotes (`none` on any other character or an empty string). -/
def parseHex (s : String) : Option Nat :=
  if s.isEmpty then none
  else s.foldl (fun (acc : Option Nat) (c : Char) => acc.bind fun n => (hexVal c).map fun d => n * 16 + d) (some 0)

/-- A string of hexadecimal digits as UTF-16 code units, four digits each. -/
def parseUnits (s : String) : Option (Array UInt16) :=
  if s.length % 4 != 0 then none
  else
    let groups := (List.range (s.length / 4)).map fun i => takeStr (dropStr s (4 * i)) 4
    groups.foldl (fun (acc : Option (Array UInt16)) (g : String) =>
      acc.bind fun a => (parseHex g).map fun v => a.push (UInt16.ofNat v)) (some #[])

def unitsOf (u : Array UInt16) : Value := .lit (.bytes (JsNum.unitsLE u))

def mkV (k : Nat) (fields : List Value) : Value := .con valueId k fields

/-- Scalar values of the text form. -/
def parseAtom (s : String) : Option Value :=
  if s == "undef" then some (mkV 0 [])
  else if s == "null" then some (mkV 1 [])
  else if s == "bool:1" then some (mkV 2 [.lit (.bool true)])
  else if s == "bool:0" then some (mkV 2 [.lit (.bool false)])
  else if s == "num:nan" then some (mkV 3 [.lit (.f64 0x7FF8000000000000)])
  else if s.startsWith "num:" then
    (parseHex (dropStr s 4)).bind fun v => if v < 2 ^ 64 && (dropStr s 4).length == 16 then some (mkV 3 [.lit (.f64 (UInt64.ofNat v))]) else none
  else if s.startsWith "str:" then (parseUnits (dropStr s 4)).map fun u => mkV 4 [unitsOf u]
  else if s.startsWith "big:" then (dropStr s 4).toInt?.map fun n => mkV 14 [.lit (.int n)]
  else if s.startsWith "rf:" then (parseHex (dropStr s 3)).map fun v => .lit (.f64 (UInt64.ofNat v))
  else if s.startsWith "rs:" then (parseUnits (dropStr s 3)).map unitsOf
  else if s == "rb:1" then some (.lit (.bool true))
  else if s == "rb:0" then some (.lit (.bool false))
  else if s.startsWith "hostfn:" then (parseUnits (dropStr s 7)).map fun u => mkV 10 [unitsOf u]
  else if s.startsWith "err:" then
    match (dropStr s 4).splitOn ":" with
    | [a, b] => do
      let ua ← parseUnits a
      let ub ← parseUnits b
      some (mkV 8 [unitsOf ua, unitsOf ub])
    | _ => none
  else none

mutual
/-- A value of the text form, with the characters after it (`fuel` bounds the nesting; at zero the text is refused). -/
def parseV : Nat → List Char → Option (Value × List Char)
  | 0, _ => none
  | f + 1, cs =>
    let str := String.ofList (cs.take 6)
    if str.startsWith "arr:[" then
      (parseList f ']' false (cs.drop 5) []).map fun (es, r) => (mkV 5 [.arr es.toArray], r)
    else if str.startsWith "set:[" then
      (parseList f ']' false (cs.drop 5) []).map fun (es, r) => (mkV 7 [.arr es.toArray], r)
    else if str.startsWith "rec:{" then
      (parseList f '}' true (cs.drop 5) []).map fun (es, r) => (mkV 6 [.arr es.toArray], r)
    else if str.startsWith "rej:" then (parseV f (cs.drop 4)).map fun (e, r) => (mkV 12 [e], r)
    -- host answers (WG-6643): `thr:v` the host throws `v`; `cb:i(v,...)` the host calls the request's argument `i` back
    else if str.startsWith "thr:" then (parseV f (cs.drop 4)).map fun (e, r) => (mkV 9 [e], r)
    else if str.startsWith "cb:" then
      let (k, rest) := (cs.drop 3).span fun c => c != '('
      match rest with
      | '(' :: rest' =>
        (String.ofList k).toNat?.bind fun i =>
          (parseList f ')' false rest' []).map fun (es, r) => (mkV 16 [.lit (.int i), .arr es.toArray], r)
      | _ => none
    else if str.startsWith "prom:" then (parseV f (cs.drop 5)).map fun (e, r) => (mkV 11 [e], r)
    -- `call:v.<hex method>(v,...)`: the host calls a method of the instance it holds as `v` (WG-6643)
    else if str.startsWith "call:" then
      (parseV f (cs.drop 5)).bind fun (h, r) =>
        match r with
        | '.' :: r1 =>
          let (mk, rest) := r1.span fun c => c != '('
          match rest with
          | '(' :: rest' =>
            (parseUnits (String.ofList mk)).bind fun u =>
              (parseList f ')' false rest' []).map fun (es, r2) => (mkV 18 [h, unitsOf u, .arr es.toArray], r2)
          | _ => none
        | _ => none
    -- `new:i(v,...)` (fewer than four digits, a host answer): the host constructs the request's argument `i` (WG-6643)
    else if str.startsWith "new:" && (let k := (cs.drop 4).takeWhile (· != '('); k.length < 4 && k.all Char.isDigit && !k.isEmpty) then
      let (k, rest) := (cs.drop 4).span fun c => c != '('
      match rest with
      | '(' :: rest' =>
        (String.ofList k).toNat?.bind fun i =>
          (parseList f ')' false rest' []).map fun (es, r) => (mkV 17 [.lit (.int i), .arr es.toArray], r)
      | _ => none
    else if str.startsWith "new:" then
      -- `new:<hex class key>(<values>)`: an instance of the class (WG-6640), built when the call is made (`importAll`)
      let (k, rest) := (cs.drop 4).span fun c => c != '('
      match rest with
      | '(' :: rest' =>
        (parseUnits (String.ofList k)).bind fun u =>
          (parseList f ')' false rest' []).map fun (es, r) => (mkV 15 [unitsOf u, .arr es.toArray], r)
      | _ => none
    else
      let (a, r) := cs.span fun c => c != ',' && c != ']' && c != '}' && c != ')' && c != '.'
      (parseAtom (String.ofList a)).map fun e => (e, r)

/-- The items of a list closed by `close`, comma separated: values, or `key=value` entries of a record. -/
def parseList : Nat → Char → Bool → List Char → List Value → Option (List Value × List Char)
  | 0, _, _, _, _ => none
  | f + 1, close, isRec, cs, acc =>
    match cs with
    | c :: rest =>
      if c == close then some (acc.reverse, rest) else
      match (if isRec then parseEnt f cs else parseV f cs) with
      | some (e, r) =>
        match r with
        | ',' :: r' => parseList f close isRec r' (e :: acc)
        | c' :: r' => if c' == close then some ((e :: acc).reverse, r') else none
        | [] => none
      | none => none
    | [] => none

/-- One entry `<hex key>=<value>` of a record. -/
def parseEnt : Nat → List Char → Option (Value × List Char)
  | 0, _ => none
  | f + 1, cs =>
    let (k, rest) := cs.span fun c => c != '='
    match rest with
    | '=' :: rest' =>
      (parseUnits (String.ofList k)).bind fun u =>
        (parseV f rest').map fun (v, r) => (Value.con propId 0 [unitsOf u, v], r)
    | _ => none
end

def parseArg (s : String) : Option Value := (parseV (s.length + 1) s.toList).bind fun (v, r) => if r.isEmpty then some v else none

/-- A later-turn event names a function by its order in the host log. Its heap reference is determined during replay. -/
inductive HostAnswer where
  /-- The supplied globalThis binding aliases the program's realm. This
  does not grant arbitrary heap references to the provider. -/
  | realm
  | value (v : Value)
  | event (index : Nat) (args : Array Value)

def parseHostAnswer (s : String) : Option HostAnswer := do
  if s == "realm" then return .realm
  if s.startsWith "event:" then
    let chars := (dropStr s 6).toList
    let (name, tail) := chars.span (· != '(')
    let id ← (String.ofList name).toNat?
    if id == 0 then none else
      match tail with
      | '(' :: rest =>
        let (args, []) ← parseList (s.length + 1) ')' false rest [] | none
        some (.event (id - 1) args.toArray)
      | _ => none
  else return .value (← parseArg s)

/-- The UTF-16 code units of a little-endian byte list. -/
def bytesUnits : List UInt8 → List Nat
  | a :: b :: rest => (a.toNat + 256 * b.toNat) :: bytesUnits rest
  | _ => []

def hexBytes (b : ByteArray) : String := String.join ((bytesUnits b.toList).map fun u => hexN u 4)

/-- A `js.Value` in the textual form of the expectations; a reference (an object of the heap) through `refR`. -/
def renderWith (refR : Int → String) : Nat → Value → String
  | 0, _ => "?"
  | f + 1, v =>
  match v with
  | .con _ 0 _ => "undef"
  | .con _ 1 _ => "null"
  | .con _ 2 [.lit (.bool b)] => if b then "bool:1" else "bool:0"
  | .con _ 3 [.lit (.f64 bits)] =>
    if FFmt.f64.isNaN bits.toNat then "num:nan" else "num:" ++ hexN bits.toNat 16
  | .con _ 4 [.lit (.bytes b)] => "str:" ++ hexBytes b
  | .con _ 14 [.lit (.int n)] => "big:" ++ toString n
  | .lit (.f64 bits) => if FFmt.f64.isNaN bits.toNat then "num:nan" else "num:" ++ hexN bits.toNat 16
  | .lit (.bytes b) => "str:" ++ hexBytes b
  | .lit (.bool b) => if b then "bool:1" else "bool:0"
  | .con _ 5 [.arr es] => "arr:[" ++ ",".intercalate (es.toList.map (renderWith refR f)) ++ "]"
  | .con _ 7 [.arr es] => "set:[" ++ ",".intercalate (es.toList.map (renderWith refR f)) ++ "]"
  | .con _ 6 [.arr ps] =>
    "rec:{" ++ ",".intercalate (ps.toList.map fun p =>
      match p with
      | .con _ _ [.lit (.bytes k), x] => hexBytes k ++ "=" ++ renderWith refR f x
      | _ => "?") ++ "}"
  | .con _ 8 [.lit (.bytes n), .lit (.bytes m)] => "err:" ++ hexBytes n ++ ":" ++ hexBytes m
  | .con _ 10 [.lit (.bytes n)] => "hostfn:" ++ hexBytes n
  | .con _ 11 [x] => "prom:" ++ renderWith refR f x
  | .con _ 12 [x] => "rej:" ++ renderWith refR f x
  | .con _ 13 [.lit (.int i)] => refR i
  | _ => "?"

def renderF : Nat → Value → String := renderWith (fun _ => "?")

/-- A `js.Value` in the textual form (nesting beyond 1000 levels renders as `?`). -/
def renderValue (v : Value) : String := renderF 1000 v

/-! ### Objects of the heap -/

/-- The canonical array index a key names, if it names one. -/
def indexOfText (cs : List Char) : Option Nat :=
  if cs.isEmpty || cs.length > 10 || (cs.length > 1 && cs.head? == some '0') || !cs.all Char.isDigit then none
  else
    let n := cs.foldl (fun acc ch => acc * 10 + (ch.toNat - 48)) 0
    if n < 4294967295 then some n else none

/-- The text of a key (the low bytes of its UTF-16 units; heap keys of the agreement are ASCII or compared by hex). -/
def keyChars (b : ByteArray) : List Char :=
  ((bytesUnits b.toList).map fun u => Char.ofNat u)

/-- The slots of a heap object as `(key bytes, descriptor fields)`. -/
def slotsOfObj (o : Value) : List (ByteArray × List Value) :=
  match o with
  | .con _ _ [_, _, _, .arr ss] =>
    ss.toList.filterMap fun s =>
      match s with
      | .con _ _ [.lit (.bytes k), .con _ _ fs] => some (k, fs)
      | _ => none
  | _ => []

/-- Whether an object has an enumerable accessor property (a getter or a setter). -/
def hasEnumAccessor (o : Value) : Bool :=
  (slotsOfObj o).any fun (_, fs) =>
    match fs.getD 9 default, fs.getD 4 default, fs.getD 6 default with
    | .lit (.bool true), .lit (.bool true), _ => true
    | .lit (.bool true), _, .lit (.bool true) => true
    | _, _, _ => false

/-- The own enumerable data properties of a heap object in the order of `[[OwnPropertyKeys]]`: array indices ascending,
then the other keys in the order they were created. -/
def enumerableOf (o : Value) : List (ByteArray × Value) :=
  let all := (slotsOfObj o).filterMap fun (k, fs) =>
    match fs.getD 9 default, fs.getD 4 default with
    | .lit (.bool true), .lit (.bool false) => some (k, fs.getD 1 default)
    | _, _ => none
  let idx := all.filterMap fun (k, v) => (indexOfText (keyChars k)).map fun i => (i, k, v)
  let sorted := (idx.toArray.qsort fun a b => a.1 < b.1).toList
  sorted.map (fun (_, k, v) => (k, v)) ++ all.filter fun (k, _) => (indexOfText (keyChars k)).isNone

/-! ### Error objects of the heap (WG-6640)

An object whose prototype chain holds `Error.prototype` is an error to the agreement, as in the Node driver
(`render`: `v instanceof Error` is `err:name:message`, a thrown one is `throw:name:message`). `Error.prototype` is the
intrinsic object of the starting heap whose own `name` is `"Error"` and `message` is `""`; the chain is walked through the
objects of the final heap, and `name` and `message` are read as the property lookup does (own, then along the chain). -/

/-- The own data property `key` of a heap object, or of the first object on its chain that has it. -/
def lookupData (objs : Array Value) : Nat → Value → String → Option Value
  | 0, _, _ => none
  | f + 1, o, key =>
    match (slotsOfObj o).find? (fun (k, _) => keyChars k == key.toList) with
    | some (_, fs) => some (fs.getD 1 default)
    | none =>
      match o with
      | .con _ _ [_, .con _ 13 [.lit (.int i)], _, _] =>
        match objs[i.toNat]? with
        | some p => lookupData objs f p key
        | none => none
      | _ => none

/-- Whether the reference `r` is the heap object `target` or has it on its prototype chain. -/
def chainHas (objs : Array Value) (target : Nat) : Nat → Value → Bool
  | 0, _ => false
  | f + 1, .con _ 13 [.lit (.int i)] =>
    i.toNat == target || (match objs[i.toNat]? with
      | some (.con _ _ [_, p, _, _]) => chainHas objs target f p
      | _ => false)
  | _, _ => false

/-- The index of `Error.prototype` in the starting heap (`0` when the program has none). -/
def errIndexOf (objs : Array Value) : Nat :=
  ((List.range objs.size).find? fun i =>
    match objs[i]? with
    | some o =>
      (match lookupData objs 1 o "name" with | some (.con _ 4 [.lit (.bytes b)]) => keyChars b == "Error".toList | _ => false) &&
      (match lookupData objs 1 o "message" with | some (.con _ 4 [.lit (.bytes b)]) => b.isEmpty | _ => false)
    | none => false).getD 0

/-- The bytes of a string value (`none` for any other value, or no value). -/
def strBytesOf : Option Value → Option ByteArray
  | some (.con _ 4 [.lit (.bytes b)]) => some b
  | _ => none

/-- The hexadecimal `name` and `message` of an error object of the heap (`none` when the value is not one). -/
def errParts (objs : Array Value) (ei : Nat) (v : Value) : Option (String × String) :=
  match v with
  | .con _ 13 [.lit (.int i)] =>
    match objs[i.toNat]? with
    | some o =>
      if ei != 0 && (match o with | .con _ _ [_, p, _, _] => chainHas objs ei 64 p | _ => false) then
        match strBytesOf (lookupData objs 64 o "name"), strBytesOf (lookupData objs 64 o "message") with
        | some n, some m => some (hexBytes n, hexBytes m)
        | _, _ => none
      else none
    | none => none
  | _ => none

/-- A value in the textual form, objects of the heap read through `objs` (an object as `rec`, an array as `arr`); an
error object (`errParts`, with `ei` the index of `Error.prototype`) as `err:`. -/
def renderH (objs : Array Value) (ei : Nat) : Nat → Value → String
  | 0, _ => "?"
  | f + 1, v =>
    match v with
    | .con _ 13 [.lit (.int i)] =>
      match errParts objs ei v with
      | some (n, m) => "err:" ++ n ++ ":" ++ m
      | none =>
      match objs[i.toNat]? with
      | some (.con t 0 (.lit (.int cls) :: rest)) =>
        let o : Value := .con t 0 (.lit (.int cls) :: rest)
        if cls == 1 then
          let n := match (slotsOfObj o).find? (fun (k, _) => keyChars k == "length".toList) with
            | some (_, fs) => match fs.getD 1 default with
              | .con _ 3 [.lit (.f64 bits)] => (Float.ofBits bits).toUInt64.toNat
              | _ => 0
            | none => 0
          let els := (List.range n).map fun j =>
            match (slotsOfObj o).find? (fun (k, _) => keyChars k == (toString j).toList) with
            | some (_, fs) => renderH objs ei f (fs.getD 1 default)
            | none => ""   -- a hole (an absent index), as the oracle prints it
          "arr:[" ++ ",".intercalate els ++ "]"
        else
          -- an enumerable accessor (a getter or a setter) has no value here: the object is refused by name, not rendered
          if hasEnumAccessor o then "fail:js.refused.accessor-value"
          else "rec:{" ++ ",".intercalate ((enumerableOf o).map fun (k, x) => hexBytes k ++ "=" ++ renderH objs ei f x) ++ "}"
      | _ => "?"
    | _ => renderValue v

/-- The result of a call that threads the heap: the value read through the final heap. -/
def renderResultH (objs : Array Value) (ei : Nat) (v : Value) : String :=
  -- a thrown payload: an error as `name:message` (a heap error by its chain), another value as `value:<value>`
  let thrown (x : Value) : String :=
    match x with
    | .con _ 8 [.lit (.bytes n), .lit (.bytes m)] => "throw:" ++ hexBytes n ++ ":" ++ hexBytes m
    | _ =>
      match errParts objs ei x with
      | some (n, m) => "throw:" ++ n ++ ":" ++ m
      | none => "throw:value:" ++ renderH objs ei 1000 x
  let s := match v with
    | .con _ 9 [x] => thrown x
    -- the result of an async function (or a function that returns a promise) is awaited by the driver: its value, or the
    -- rejection as a thrown completion (WG-6640)
    | .con _ 11 [x] => renderH objs ei 1000 x
    | .con _ 12 [x] => thrown x
    | _ => renderH objs ei 1000 v
  -- an accessor inside the result is refused as a whole
  if (s.splitOn "fail:js.refused.accessor-value").length > 1 then "fail:js.refused.accessor-value" else s

/-- A thrown or rejected payload: an error as `name:message`, another value as `value:<value>`. -/
def renderThrow (x : Value) : String :=
  match x with
  | .con _ 8 [.lit (.bytes n), .lit (.bytes m)] => "throw:" ++ hexBytes n ++ ":" ++ hexBytes m
  | _ => "throw:value:" ++ renderValue x

/-- The result of a call: a returned value, or a thrown (marker) or rejected (async) completion. -/
def renderResult (v : Value) : String :=
  match v with
  | .con _ 9 [x] => renderThrow x
  | .con _ 11 [x] => renderValue x
  | .con _ 12 [x] => renderThrow x
  | _ => renderValue v

/-- The references in a value, in the order the textual form writes them. -/
def refsIn : Nat → Value → List Int
  | 0, _ => []
  | f + 1, v =>
    match v with
    | .con _ 13 [.lit (.int i)] => [i]
    | .con _ 5 [.arr es] | .con _ 7 [.arr es] => es.toList.flatMap (refsIn f)
    | .con _ 6 [.arr ps] => ps.toList.flatMap fun p => match p with | .con _ _ [_, x] => refsIn f x | _ => []
    | .con _ 11 [x] | .con _ 12 [x] => refsIn f x
    | _ => []

/-- One host request (WG-6643), `[op,operand,...]`: the operation's name as it is, each operand in the textual form. A function
of the program is sent as its reference: it is written `fn:<k>`, `k` the order in which the case's requests first name it
(`fns`, updated), as the Node driver numbers the functions it is given. -/
def renderRequest (arg : Value) (fns : List Int) : String × List Int :=
  match arg with
  | .con _ 5 [.arr es] =>
    let fns' := (es.toList.flatMap (refsIn 1000)).foldl (fun acc i => if acc.contains i then acc else acc ++ [i]) fns
    let refR (i : Int) : String := "fn:" ++ toString ((fns'.findIdx (· == i)) + 1)
    let parts := es.toList.map (renderWith refR 1000)
    let parts := match es.toList with
      | .con _ 4 [.lit (.bytes op)] :: _ => String.ofList (keyChars op) :: parts.drop 1
      | _ => parts
    ("[" ++ ",".intercalate parts ++ "]", fns')
  | _ => ("[?]", fns)

def HostAnswer.toValue (answer : HostAnswer) (request : Value) (fns : List Int) : Option Value := do
  let waits : Bool := match request with
    | .con _ 5 [.arr es] => match es.toList with
      | [.con _ 4 [.lit (.bytes op)]] => keyChars op == "promiseWait".toList
      | _ => false
    | _ => false
  match answer with
  | .realm =>
    let .con _ 5 [.arr es] := request | none
    let [.con _ 4 [.lit (.bytes op)], .con _ 4 [.lit (.bytes name)]] := es.toList | none
    guard (keyChars op == "global".toList && keyChars name == "globalThis".toList)
    return mkV 13 [.lit (.int JsHeap.realmIndex)]
  | .value v => if waits then none else some v
  | .event index args =>
    guard waits
    let ref ← fns[index]?
    return mkV 20 [mkV 13 [.lit (.int ref)], .arr args]

/-- Run a configuration, answering each host request with the next answer: the final value (or the text of the run's
failure: a kernel failure, `nohost` when the answers run out), the answers left, the host log and the functions it named. -/
private def driveObserved (P : Program) (c : Config) (answers : List HostAnswer) (log : List String) (fns : List Int)
    (observe : Option Noema.Query.Branches.Trace) :
    Except String Value × List HostAnswer × List String × List Int × Option Noema.Query.Branches.Trace :=
  let (o,hits) := match observe with
    | none => ((Noema.run P 2000000 c).1,none)
    | some t =>
      let (result,next) := Noema.Query.Branches.traceRun P 2000000 c t
      (result,some next)
  match o with
  | .value v => (.ok v, answers, log, fns, hits)
  | .failed msg => (.error ("fail:" ++ msg), answers, log, fns, hits)
  | .stuck w => (.error ("stuck:" ++ w), answers, log, fns, hits)
  | .exhausted _ => (.error "fuel", answers, log, fns, hits)
  | .request _ arg k =>
    let (line, fns') := renderRequest arg fns
    match answers with
    | a :: rest => match a.toValue arg fns' with
      | some v => driveObserved P (resume k v) rest (log ++ [line]) fns' hits
      | none => (.error "invalid-host-event", rest, log ++ [line], fns', hits)
    | [] => (.error "nohost", [], log ++ [line], fns', hits)

def driveV (P : Program) (c : Config) (answers : List HostAnswer) (log : List String) (fns : List Int) :
    Except String Value × List HostAnswer × List String × List Int :=
  let (r,a,l,f,_) := driveObserved P c answers log fns none
  (r,a,l,f)

/-- The output of a run: its result in the textual form (a `js.Res` read through its heap). -/
def outputOf (ei : Nat) : Except String Value → String
  | .ok v =>
    match v with
    | .con t 0 [x, .con _ 0 [.arr objs]] => if t == JsHeap.resId then renderResultH objs ei x else renderResult v
    | _ => renderResult v
  | .error s => s

/-! ### Arguments for a function that threads the heap -/

def boolL (b : Bool) : Value := .lit (.bool b)
def refTo (i : Nat) : Value := mkV 13 [.lit (.int i)]
def numOfNat (n : Nat) : Value := mkV 3 [.lit (.f64 (Float.ofNat n).toBits)]
def keyOfText (s : String) : ByteArray := JsNum.unitsLE (s.toList.map fun c => UInt16.ofNat c.toNat).toArray

/-- A complete data property descriptor. -/
def dataPdV (v : Value) (w e c : Bool) : Value :=
  .con JsHeap.pdId 0 [boolL true, v, boolL true, boolL w, boolL false, mkV 0 [], boolL false, mkV 0 [], boolL true, boolL e,
    boolL true, boolL c]

def slotV (k : ByteArray) (pd : Value) : Value := .con JsHeap.slotId 0 [.lit (.bytes k), pd]

def objV (cls : Int) (proto : Value) (slots : Array Value) : Value :=
  .con JsHeap.objId 0 [.lit (.int cls), proto, boolL true, .arr slots]

/-- A constructor entered by the agreement driver observes the same heap,
host tape and branch observer as its surrounding call. An exception or a
machine failure terminates argument evaluation with its original outcome. -/
private abbrev DriveResult := Except String Value × List HostAnswer × List String × List Int ×
  Option Noema.Query.Branches.Trace

private structure Inputs where
  objs : Array Value
  answers : List HostAnswer
  log : List String
  fns : List Int
  trace : Option Noema.Query.Branches.Trace

private def Inputs.failed (s : Inputs) (why : String) : DriveResult :=
  (.error why, s.answers, s.log, s.fns, s.trace)

/-- Member names and paths may contain colons. Demand exactly one module. -/
private def entryFile? (P : Program) (key : String) : Option String :=
  let parts := (key.splitOn ":").dropLast
  let candidates := (List.range parts.length).filterMap fun i =>
    let file := String.intercalate ":" (parts.take (i + 1))
    if (P.def? ("js.mod.eval:" ++ file)).isSome then some file else none
  match candidates with | [file] => some file | _ => none

/-- Projection of the same ordered module identities used by the census.
Reject malformed input or a path that cannot round-trip as a program key. -/
private def readyDefinition (t : JsTree.Tree) (file : Nat) : Option DefDecl := do
  let mut body : Expr := .prim (.arrEmpty valueTy) []
  for i in JsModules.evalOrderFrom t file do
    guard (i > 0)
    let some f := t.files[i - 1]? | none
    guard (JsTree.utf16Units (t.fileName i) == f.path)
    body := .prim (.arrPush valueTy) [body, strV (strLitE f.path)]
  return { params := 0, ty := valueTy, body := arrV body }

/-- Only live agreement and observation commands have the checked tree.
Build the file index on the first order request, then derive only the
requested closures. The thunks belong to this one immutable program. -/
def withEntryOrders (t : JsTree.Tree) (P : Program) : Program :=
  let orders : Thunk (Std.HashMap DefId (Thunk (Option DefDecl))) := Thunk.mk fun _ =>
    (List.range t.files.size).foldl (fun (m : Std.HashMap DefId (Thunk (Option DefDecl))) i =>
      let file := i + 1
      let id := "js.mod.ready:" ++ t.fileName file
      if m.contains id then m.insert id (Thunk.mk fun _ => none)
      else m.insert id (Thunk.mk fun _ => readyDefinition t file)) {}
  { P with def? := fun id =>
      if id.startsWith "js.mod.ready:" then (orders.get.get? id).bind (fun d => d.get)
      else P.def? id }

/-- The module marker records identities in execution order. It is never
authority to run anything. Success still requires normal entry evaluation. -/
private def moduleOrder (P : Program) (file : String) (s : Inputs) : Except DriveResult (List ByteArray) := do
  let invalid := s.failed "fail:js.refused.constructor-module-order"
  let id := "js.mod.ready:" ++ file
  unless (P.def? id).isSome do throw invalid
  match (Noema.run P 2000000 (.eval (.ref id []) [] [])).1 with
  | .value (.con _ 5 [.arr xs]) =>
    let order ← xs.toList.mapM fun x => do
      let .con _ 4 [.lit (.bytes name)] := x | throw invalid
      pure name
    unless order.contains (JsNum.unitsLE (JsTree.utf16Units file)) do throw invalid
    return order
  | .exhausted _ => throw (s.failed "fuel")
  | .failed msg => throw (s.failed ("fail:" ++ msg))
  | .stuck msg => throw (s.failed ("stuck:" ++ msg))
  | _ => throw invalid

/-- The oracle preloads classes before the entry. Reuse an earlier class
module only when that exact ordered prefix is guaranteed. Independent
module evaluation would need a shared module registry and is refused. -/
private def checkClass (P : Program) (entry key : String) (s : Inputs) : Except DriveResult Unit := do
  let invalid := s.failed "fail:js.refused.constructor-module-order"
  let some file := entryFile? P key | throw invalid
  if entry != file then
    let order ← moduleOrder P entry s
    let needed ← moduleOrder P file s
    unless order.take needed.length == needed do throw invalid
  unless (P.def? ("js.class:" ++ key)).isSome do
    throw (s.failed "fail:js.refused.constructor-implementation")

/-- Resolve the declaration once. Both target and newTarget refer to that
object. User arguments are passed as a list, never as private ABI binders. -/
private def classEntry (P : Program) (key : String) (args : List Value) (s : Inputs) (construct : Bool) : DriveResult :=
  let invoke := if construct then appChain (.ref "js.heap.constructH" []) [.var 0, .var 1, .var 0, .var 2]
    else appChain (.ref "js.heap.invokeH" []) [.var 0, undefV, .var 1, .var 2]
  let call := Expr.letE (.ref ("js.class:" ++ key) []) invoke
  let pack := mkV 5 [.arr args.toArray]
  let h := Value.con JsHeap.heapId 0 [.arr s.objs]
  driveObserved P (.eval call [pack, h] []) s.answers s.log s.fns s.trace

/-- The reference preloads constructor arguments in textual order,
including outer constructors before their nested arguments. Check that
the entry can reproduce those imports before *any* module effects. This
does not run a constructor or bypass the normal module entry barrier.
Wire records are assigned to a plain object by the reference. Duplicate
keys and __proto__ need assignment semantics, not raw descriptor slots. -/
private def checkWire (P : Program) (entry : String) (s : Inputs) :
    Nat → Value → Bool → Bool → Except DriveResult Unit
  | 0, _, _, _ => .error (s.failed "fuel")
  | fuel + 1, v, allowNew, hostReply => do
    let invalid := s.failed "fail:js.refused.wire-value"
    let check := fun x => checkWire P entry s fuel x allowNew false
    let nested := fun x => checkWire P entry s fuel x false false
    match v with
    | .con _ 15 [.lit (.bytes bytes), .arr args] =>
      unless allowNew do throw (s.failed "fail:js.refused.constructor-wire-container")
      let key := String.ofList (keyChars bytes)
      unless JsNum.unitsLE (JsTree.utf16Units key) == bytes do
        throw (s.failed "fail:js.refused.constructor-key")
      checkClass P entry key s
      for a in args do check a
    | .con _ 5 [.arr args] => for a in args do check a
    | .con _ 6 [.arr fields] =>
      let mut seen : List ByteArray := []
      for field in fields do
        let .con _ 0 [.lit (.bytes key), value] := field | throw invalid
        if key == keyOfText "__proto__" || seen.contains key then
          throw (s.failed "fail:js.refused.wire-record-assignment")
        seen := key :: seen
        check value
    | .con _ 7 [.arr args] => for a in args do nested a
    | .con _ 11 [x] | .con _ 12 [x] => nested x
    | .con _ 9 [x] =>
      unless hostReply do throw invalid
      nested x
    | .con _ 16 [_, .arr args] | .con _ 17 [_, .arr args] =>
      unless hostReply do throw invalid
      for a in args do nested a
    | .con _ 18 [obj, _, .arr args] =>
      unless hostReply do throw invalid
      nested obj
      for a in args do nested a
    | .con _ tag _ => unless [0,1,2,3,4,8,10,14].contains tag do throw invalid
    | _ => throw invalid

private def preflight (P : Program) (entry : String) (args : List Value)
    (threads lib : Bool) (s : Inputs) : Except DriveResult Unit := do
  for a in s.answers do
    match a with
    | .realm => pure ()
    | .value v => checkWire P entry s 10000 v false true
    | .event _ xs => for v in xs do checkWire P entry s 10000 v false false
  for v in args do
    -- Direct library probes also supply typed kernel data (regex nodes,
    -- template arrays and literals). Only js.Value uses the wire grammar.
    if lib then
      match v with
      | .con ty _ _ => if ty != valueId then continue
      | _ => continue
    checkWire P entry s 10000 v (threads && !lib) false

mutual
private def importV (P : Program) (entry : String) : Nat → Value → Inputs → Except DriveResult (Value × Inputs)
  | 0, _, s => .error (s.failed "fuel")
  | f + 1, v, s => do
    match v with
    | .con _ 15 [.lit (.bytes k), .arr es] =>
      let key := String.ofList (keyChars k)
      let (args, s) ← importAll P entry f es.toList s
      let result := classEntry P key args s true
      match result with
      | (.ok (.con t 0 [x, .con _ 0 [.arr objs]]), answers, log, fns, trace) =>
        unless t == JsHeap.resId do
          throw (Inputs.failed ⟨objs, answers, log, fns, trace⟩ "stuck:invalid constructor result")
        if let .con _ 9 _ := x then throw result
        return (x, ⟨objs, answers, log, fns, trace⟩)
      | (.error _, _, _, _, _) => throw result
      | (_, answers, log, fns, trace) => throw (.error "stuck:invalid constructor result", answers, log, fns, trace)
    | .con _ 5 [.arr es] =>
      let (vals, s) ← importAll P entry f es.toList s
      let idxSlots := vals.zipIdx.map fun (x, i) => slotV (keyOfText (toString i)) (dataPdV x true true true)
      let slots := #[slotV (keyOfText "length") (dataPdV (numOfNat vals.length) true false false)] ++ idxSlots.toArray
      return (refTo s.objs.size, { s with objs := s.objs.push (objV 1 (refTo 1) slots) })
    | .con _ 6 [.arr ps] =>
      let fields := ps.toList.map fun p => match p with | .con _ _ [_, x] => x | other => other
      let (vals, s) ← importAll P entry f fields s
      let keys := ps.toList.map fun p => match p with | .con _ _ [.lit (.bytes k), _] => k | _ => ByteArray.empty
      let slots := (keys.zip vals).map fun (k, x) => slotV k (dataPdV x true true true)
      return (refTo s.objs.size, { s with objs := s.objs.push (objV 0 (refTo 0) slots.toArray) })
    | _ => return (v, s)

private def importAll (P : Program) (entry : String) : Nat → List Value → Inputs →
    Except DriveResult (List Value × Inputs)
  | 0, _, s => .error (s.failed "fuel")
  | _, [], s => .ok ([], s)
  | f + 1, x :: rest, s => do
    let (x', s) ← importV P entry f x s
    let (rest', s) ← importAll P entry f rest s
    return (x' :: rest', s)
end

/-- Allocation alone for the library and error rendering. Starting an
entry must never evaluate unrelated modules via the global start chain. -/
def startObjs (P : Program) : Array Value :=
  let bootstrap := if (P.def? "js.heap.start0").isSome then "js.heap.start0" else "js.heap.start"
  match (Noema.run P 2000000 (.eval (.ref bootstrap []) [] [])).1 with
  | .value (.con _ 0 [.arr os]) => os
  | _ => #[]

/-- The domain of the last arrow of a type. -/
def lastDom : Ty → Option Ty
  | .arrow d _ cod => match lastDom cod with | some x => some x | none => some d
  | _ => none

/-- The parameter types of a definition's type, in order. -/
def paramDoms : Ty → List Ty
  | .arrow d _ cod => d :: paramDoms cod
  | _ => []

/-- The arguments of a call, completed to the definition's parameters. A parameter the caller does not pass is
`undefined` (ECMA-262 10.4.3), so a default parameter takes its default and a function with no parameters receives its one
ignored argument. A rest parameter (an array-typed last parameter) receives the arguments after the fixed ones as an array
of values, as the translated call does (`TypeScriptPlugin.JsTranslate`, `restParam`). -/
def completeArgs (P : Program) (dId : DefId) (args : List Value) : List Value :=
  match P.def? dId with
  | none => args
  | some d =>
    let doms := paramDoms d.ty
    let k := (doms.takeWhile fun x => Ty.beq x valueTy).length
    let fixed := args.take k ++ List.replicate (k - args.length) (mkV 0 [])
    match doms.drop k with
    | [.array x] => if Ty.beq x valueTy then fixed ++ [Value.arr (args.drop k).toArray] else args
    | [.array x, h] =>
      if Ty.beq x valueTy && Ty.beq h JsHeap.heapTy then fixed ++ [Value.arr (args.drop k).toArray] else args
    | [] => fixed
    | [h] => if Ty.beq h JsHeap.heapTy then fixed else args
    | _ => args

/-- The driver renders a synchronous return before the turn checkpoint, but
observes a promise's settlement after running jobs. -/
def promiseResult (v h : Value) : Bool :=
  match v, h with
  | .con _ 11 _, _ | .con _ 12 _, _ => true
  | .con _ 13 [.lit (.int i)], .con _ 0 [.arr objs] =>
    match objs[i.toNat]? with
    | some (.con _ 0 (.lit (.int cls) :: _)) => cls == JsPromise.promiseClass
    | _ => false
  | _, _ => false

/-- Run a translated function (or `lib:<name>`) on the reference machine with the given arguments and host answers. A
function that threads the heap takes the starting heap as its last argument, and its record and array arguments are
objects of that heap. -/
def runCallDetails (P : Program) (key0 : String) (args : List Value) (answers : List HostAnswer)
    (observe : Option Noema.Query.Branches.Trace) : String × List String × Option Noema.Query.Branches.Trace :=
  let constructing := key0.startsWith "new:"
  let key := if constructing then dropStr key0 4 else key0
  let classKey := constructing || (P.def? ("js.class:" ++ key)).isSome
  let dId := if key.startsWith "lib:" then "js.lib." ++ dropStr key 4
    else if (P.def? (unboundId key)).isSome then unboundId key else defId key
  let threads : Bool := classKey ||
    match P.def? dId with
    | some d => match lastDom d.ty with | some x => Ty.beq x JsHeap.heapTy | none => false
    | none => false
  -- a run first requires the import closure of its module to have evaluated (ECMA-262 16.2.1.5.3, WG-6642): a refused piece
  -- is the refusal `js.refused.module-evaluation-refused`, a piece that throws is that throw. The evaluation makes its host
  -- requests first, answered from the case's answers in order (WG-6643), as the module's evaluation does under Node.
  let file := (entryFile? P key).getD ""
  let modId := "js.mod.eval:" ++ file
  let modExpr : Expr := .app (.ref modId []) (.ref "js.heap.start0" [])
  let (modR, ans1, log1, fns1, t1) :=
    match preflight P file args threads (key.startsWith "lib:") ⟨#[], answers, [], [], observe⟩ with
    | .error stop => stop
    | .ok () =>
      if (P.def? modId).isSome then driveObserved P (.eval modExpr [] []) answers [] [] observe
      else if (P.def? "js.heap.start0").isSome && !key.startsWith "lib:" then
        (.error "fail:js.refused.module-evaluation-refused", answers, [], [], observe)
      else (.ok (Value.con JsHeap.resId 0 [mkV 0 [], Value.con JsHeap.heapId 0 [.arr (startObjs P)]]), answers, [], [], observe)
  match modR with
  | .ok (.con _ 0 [_, .con _ 0 [.arr start]]) =>
    if (match modR with | .ok (.con _ 0 [.con _ 9 _, _]) => true | _ => false) then
      (outputOf (errIndexOf start) modR, log1, t1)
    else
    let initial : Inputs := ⟨start, ans1, log1, fns1, t1⟩
    let prepared : Except DriveResult (List Value × Inputs) := do
      if classKey then checkClass P file key initial
      if threads then return ← importAll P file 10000 args initial
      return (args, initial)
    let (r, ans2, log2, fns2, t2) := match prepared with
      | .error result => result
      | .ok (values, s) =>
        if classKey then classEntry P key values s constructing else
        -- Complete the argument ABI only after all argument effects.
        let values := completeArgs P dId values
        let argsH := if threads then values ++ [Value.con JsHeap.heapId 0 [.arr s.objs]] else values
        let n := argsH.length
        let target : Expr := .ref dId []
        let e := (List.range n).foldl (fun (acc : Expr) (i : Nat) => .app acc (.var (n - 1 - i))) target
        driveObserved P (.eval e argsH.reverse []) s.answers s.log s.fns s.trace
    -- Jobs left by a synchronous return still contribute host requests and
    -- failures, even though that result has already been observed.
    match r with
    | .ok (.con ty 0 [pr, h]) =>
      if ty != JsHeap.resId then (outputOf (errIndexOf start) r, log2, t2) else
      let wait := Expr.app (.app (.ref "js.host.promiseAwait" []) (.var 1)) (.var 0)
      let (settled, _, log3, _, t3) := driveObserved P (.eval wait [h, pr] []) ans2 log2 fns2 t2
      let observed := match settled with
        | .ok _ => if promiseResult pr h then settled else r
        | .error _ => settled
      (outputOf (errIndexOf start) observed, log3, t3)
    | _ => (outputOf (errIndexOf start) r, log2, t2)
  | _ => (outputOf (errIndexOf (startObjs P)) modR, log1, t1)

/-- Preserve the agreement wire format. Revision queries consume the structured
log above, before it is joined with delimiters for display. -/
def runCallObserved (P : Program) (key : String) (args : List Value) (answers : List HostAnswer)
    (observe : Option Noema.Query.Branches.Trace) : String × Option Noema.Query.Branches.Trace :=
  let (out, log, hits) := runCallDetails P key args answers observe
  (if log.isEmpty then out else out ++ "\t" ++ ";".intercalate log, hits)

def runCall (P : Program) (key : String) (args : List Value) (answers : List HostAnswer) : String :=
  (runCallObserved P key args answers none).1

/-- One case: its id, its construct key, its arguments and its host answers. -/
structure Case where
  id : String
  key : String
  args : List Value
  answers : List HostAnswer
  /-- The Node oracle observes emitted reflection helpers on this case. The
  native implementation always consumes their actual requests from the tape. -/
  reflect : Bool := false

def parseCase (line : String) : Option Case :=
  match line.splitOn "\t" with
  | id :: key :: rest => do
    guard (!id.isEmpty && !key.isEmpty && (rest.filter (· == "turns")).length <= 1)
    let reflect := rest.contains "reflect"
    let (hostF, argF) := (rest.filter (fun f => f != "turns" && f != "reflect")).partition (·.startsWith "host:")
    guard (!reflect || ((rest.filter (· == "reflect")).length == 1 && hostF.length == 1))
    let args ← argF.mapM parseArg
    let answers ← match hostF with
      | [] => some []
      | [h] => ((dropStr h 5).splitOn "|").mapM parseHostAnswer
      | _ => none
    return { id, key, args, answers, reflect }
  | _ => none

/-- Agreement of the reference machine with the expectations: the count of agreeing cases and one line per disagreement. -/
def agreeAll (P : Program) (cases : List String) (expected : Std.HashMap String String) : Nat × List String :=
  cases.foldl (fun (acc : Nat × List String) (line : String) =>
    match parseCase line with
    | none => (acc.1, acc.2 ++ [s!"UNPARSED {line}"])
    | some c =>
      let actual := runCall P c.key c.args c.answers
      match expected.get? c.id with
      | none => (acc.1, acc.2 ++ [s!"MISSING {c.id} actual={actual}"])
      | some want =>
        if c.reflect && (actual.splitOn "\t").head? == some "nohost" then
          (acc.1, acc.2 ++ [s!"INCOMPLETE {c.id} reflection tape exhausted"])
        else if want == actual then (acc.1 + 1, acc.2)
        else (acc.1, acc.2 ++ [s!"DISAGREE {c.id} {c.key} expected={want} actual={actual}"]))
    (0, [])

/-- Preserve every field and row. Only CRLF and the final line terminator are framing. -/
def caseLines (text : String) : List String :=
  let rows := (text.replace "\r\n" "\n").splitOn "\n"
  if rows.getLast? == some "" then rows.dropLast else rows

/-- Check the ordered bijection before constructing the lookup table. In particular a
second, correct recording cannot mask a disagreement under the same id (WG-7066). -/
def parseExpected (cases : List String) (text : String) : Except String (Std.HashMap String String) := do
  let rows := caseLines text
  if cases.isEmpty || rows.length != cases.length then
    throw s!"expected one result per case, got {rows.length} results for {cases.length} cases"
  let mut seen : Std.HashSet String := {}
  let mut entries := []
  for line in cases, row in rows do
    let id := (line.splitOn "\t").headD ""
    if id.isEmpty || seen.contains id then throw s!"empty or duplicate case id '{id}'"
    seen := seen.insert id
    let actual :: fields := row.splitOn "\t" | throw s!"missing result for {id}"
    if actual != id then throw s!"expected result for {id}, got '{actual}'"
    if fields.isEmpty || fields.length > 2 || fields.any (·.isEmpty) then throw s!"malformed result for {id}"
    entries := (id, "\t".intercalate fields) :: entries
  return Std.HashMap.ofList entries

/-- Literal values: `text TAB hex` lines from Node (`Number(text)`), checked against the translation's decimal reading. -/
def literalCheck (lines : List String) : Nat × List String :=
  lines.foldl (fun (acc : Nat × List String) (l : String) =>
    match (rtrimStr l).splitOn "\t" with
    | [text, hex] =>
      let mine := match JsNum.literalBits text with
        | some b => hexN b.toNat 16
        | none => "none"
      if mine == hex then (acc.1 + 1, acc.2)
      else (acc.1, acc.2 ++ [s!"LITERAL-DISAGREE {text} node={hex} translation={mine}"])
    | _ => (acc.1, acc.2 ++ [s!"UNPARSED {l}"]))
    (0, [])

end TypeScriptPlugin.JsAgree
