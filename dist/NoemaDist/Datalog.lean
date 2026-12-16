import Noema.Query.Datalog.Base
import Noema.Layer1.SourceSeq
import Noema.Graph.DataEval
import NoemaShell.Repo

/-! Lossless checked query programs. A stored rule decodes directly to the
input of the native evaluator, including binding and aggregate order. The
only source facts are whitespace and comments before the semantic tokens. -/
namespace NoemaDist.Datalog
open Noema hiding Expr Lit
open Noema.Layer1 NoemaShell
open Noema.Query.Datalog
open Noema.Json (J)

private def exprTy := "datalog.Expression"
private def atomTy := "datalog.Atom"
private def simpleTy := "datalog.Condition"
private def litTy := "datalog.Literal"
private def ruleTy := "datalog.Rule"
private def orderTy := "datalog.Order"
private def queryTy := "datalog.Query"
private def programTy := "datalog.Program"
private def key (sha : String) := "datalog.program:" ++ sha
private def seqTy (name : String) := SourceSeq.ty (.adt name [])
private def types : List (ObjId × SemObject) :=
  let expr := Ty.adt exprTy []
  let atom := Ty.adt atomTy []
  let order := [atom,seqTy orderTy,.int]
  [SourceSeq.object,
   (exprTy,.type ⟨0,[⟨"Variable",[.str]⟩,⟨"String",[.str]⟩,⟨"Natural",[.int]⟩,
                      ⟨"Add",[expr,expr]⟩,⟨"Subtract",[expr,expr]⟩]⟩),
   (atomTy,.type ⟨0,[⟨"Relation",[.str,seqTy exprTy]⟩]⟩),
   (simpleTy,.type ⟨0,[⟨"Positive",[atom]⟩,⟨"Negative",[atom]⟩,⟨"Compare",[.str,expr,expr]⟩]⟩),
   (litTy,.type ⟨0,[⟨"Condition",[.adt simpleTy []]⟩,
     ⟨"Aggregate",[.str,.str,SourceSeq.ty .str,seqTy simpleTy]⟩]⟩),
   (ruleTy,.type ⟨0,[⟨"Rule",[atom,seqTy litTy,.int]⟩]⟩),
   (orderTy,.type ⟨0,[⟨"Key",[.str,.bool]⟩]⟩),
   (queryTy,.type ⟨0,[⟨"All",order⟩,⟨"Limited",order ++ [.int]⟩]⟩),
   (programTy,.type ⟨0,[⟨"Program",[seqTy ruleTy,seqTy queryTy,SourceSeq.ty .str]⟩]⟩)]

private def pack {α : Type} (f : α → DataVal) (xs : List α) := SourceSeq.pack (xs.toArray.map f)
private def unpack {α : Type} (f : DataVal → Option α) (v : DataVal) : Option (List α) := do
  (← SourceSeq.unpack v).mapM f

private def cmpName : Cmp → String
  | .eq => "=" | .ne => "!=" | .lt => "<" | .le => "<=" | .gt => ">" | .ge => ">="
private def aggName : AggOp → String
  | .count => "count" | .sum => "sum" | .min => "min" | .max => "max"

private def termD : Term → DataVal
  | .var s => .con exprTy 0 [strD s]
  | .val (.str s) => .con exprTy 1 [strD s]
  | .val (.nat n) => .con exprTy 2 [natD n]
private def exprD : Expr → DataVal
  | .term t => termD t
  | .add a b => .con exprTy 3 [exprD a,exprD b]
  | .sub a b => .con exprTy 4 [exprD a,exprD b]
private def atomD (a : Atom) : DataVal := .con atomTy 0 [strD a.pred,pack termD a.args]
private def simpleD : Simple → DataVal
  | .pos a => .con simpleTy 0 [atomD a]
  | .neg a => .con simpleTy 1 [atomD a]
  | .cmp op x y => .con simpleTy 2 [strD (cmpName op),exprD x,exprD y]
private def litD : Lit → DataVal
  | .simple s => .con litTy 0 [simpleD s]
  | .agg v op vs ls => .con litTy 1 [strD v,strD (aggName op),pack strD vs,pack simpleD ls]
private def ruleD (r : Rule) : DataVal := .con ruleTy 0 [atomD r.head,pack litD r.body,natD r.line]
private def queryD (q : Query) : DataVal :=
  let order := pack (fun (v,desc) => .con orderTy 0 [strD v,.lit (.bool desc)]) q.order
  let fields := [atomD q.atom,order,natD q.line]
  match q.limit with
  | none => .con queryTy 0 fields
  | some n => .con queryTy 1 (fields ++ [natD n])

private def term? : DataVal → Option Term
  | .con _ 0 [.lit (.str s)] => some (.var s)
  | .con _ 1 [.lit (.str s)] => some (.val (.str s))
  | .con _ 2 [n] => return .val (.nat (← natOf? n))
  | _ => none
private def expr? : DataVal → Option Expr
  | .con _ 3 [x,y] => return .add (← expr? x) (← expr? y)
  | .con _ 4 [x,y] => return .sub (← expr? x) (← expr? y)
  | v => return .term (← term? v)
private def atom? : DataVal → Option Atom
  | .con _ 0 [.lit (.str p),xs] => return ⟨p,← unpack term? xs⟩
  | _ => none
private def simple? : DataVal → Option Simple
  | .con _ 0 [a] => return .pos (← atom? a)
  | .con _ 1 [a] => return .neg (← atom? a)
  | .con _ 2 [.lit (.str op),x,y] => return .cmp (← cmpOf op) (← expr? x) (← expr? y)
  | _ => none
private def lit? : DataVal → Option Lit
  | .con _ 0 [s] => return .simple (← simple? s)
  | .con _ 1 [.lit (.str v),.lit (.str op),vs,ls] =>
    return .agg v (← aggOf op) (← unpack strOf? vs) (← unpack simple? ls)
  | _ => none
private def rule? : DataVal → Option Rule
  | .con _ 0 [a,body,n] => return ⟨← atom? a,← unpack lit? body,← natOf? n⟩
  | _ => none
private def order? : DataVal → Option (String × Bool)
  | .con _ 0 [.lit (.str v),.lit (.bool desc)] => some (v,desc)
  | _ => none
private def query? : DataVal → Option Noema.Query.Datalog.Query
  | .con _ 0 [a,order,n] => return ⟨← atom? a,← unpack order? order,none,← natOf? n⟩
  | .con _ 1 [a,order,n,l] => return ⟨← atom? a,← unpack order? order,some (← natOf? l),← natOf? n⟩
  | _ => none

private def quoted (s : String) : String :=
  "\"" ++ (((s.replace "\\" "\\\\").replace "\"" "\\\"").replace "\n" "\\n").replace "\t" "\\t" ++ "\""
private def termText : Term → String
  | .var s => s
  | .val (.str s) => quoted s
  | .val (.nat n) => toString n
private def exprText : Expr → String
  | .term t => termText t
  | .add x y => exprText x ++ "+" ++ exprText y
  | .sub x y => exprText x ++ "-" ++ exprText y
private def atomText (a : Atom) := a.pred ++ "(" ++ ",".intercalate (a.args.map termText) ++ ")"
private def simpleText : Simple → String
  | .pos a => atomText a
  | .neg a => "!" ++ atomText a
  | .cmp op x y => exprText x ++ cmpName op ++ exprText y
private def litText : Lit → String
  | .simple s => simpleText s
  | .agg v op vs ls => v ++ "=" ++ aggName op ++ " " ++ ",".intercalate vs ++
    ":(" ++ ",".intercalate (ls.map simpleText) ++ ")"
private def ruleText (r : Rule) : String :=
  atomText r.head ++ (if r.body.isEmpty then "" else ":-" ++ ",".intercalate (r.body.map litText)) ++ "."
private def queryText (q : Noema.Query.Datalog.Query) : String :=
  let order := q.order.map fun (v,d) => v ++ (if d then " desc" else "")
  "?" ++ atomText q.atom ++ (if order.isEmpty then "" else " order by " ++ ",".intercalate order) ++
    (q.limit.map (fun n => " limit " ++ toString n)).getD "" ++ "."

private abbrev Native := Noema.Query.Datalog.Program

private def tokens (p : Native) : Except String (List String) := do
  let text := "\n".intercalate (p.rules.map ruleText ++ p.queries.map queryText)
  return (← lex text).toList.map fun (t,_) => match t with
    | .str s => quoted s
    | other => other.show

private def trivia : List Char → Bool → String → String × List Char
  | [],_,acc => (acc,[])
  | c :: cs,comment,acc =>
    if comment || c.isWhitespace || c == '%' then trivia cs (c != '\n' && (comment || c == '%')) (acc.push c)
    else (acc,c :: cs)

/-- The printer uses only the program and its intervening trivia. Noncanonical
literal spellings or optional syntax need separate source facts and are refused. -/
private def layout (text : String) (p : Native) : Except String (List String) := do
  let mut rest := text.toList
  let mut facts := #[]
  for token in ← tokens p do
    let (gap,tail) := trivia rest false ""
    unless tail.take token.length == token.toList do throw "unsupported Datalog spelling or statement order"
    rest := tail.drop token.length
    facts := facts.push gap
  let (last,tail) := trivia rest false ""
  unless tail.isEmpty do throw "unaccounted Datalog tokens"
  return (facts.push last).toList

private def sameLit : Lit → Lit → Bool
  | .simple a,.simple b => a == b
  | .agg v op vs ls,.agg w op' ws ms => v == w && op == op' && vs == ws && ls == ms
  | _,_ => false

private def same (a b : Native) : Bool :=
  a.rules.length == b.rules.length && a.queries.length == b.queries.length &&
  (a.rules.zip b.rules).all (fun (x,y) => x.head == y.head && x.line == y.line &&
    x.body.length == y.body.length && (x.body.zip y.body).all (fun (l,r) => sameLit l r)) &&
  (a.queries.zip b.queries).all (fun (x,y) => x.atom == y.atom && x.line == y.line &&
    x.limit == y.limit && x.order == y.order)

private def lower (p : Native) (facts : List String) : DataVal :=
  .con programTy 0 [pack ruleD p.rules,pack queryD p.queries,pack strD facts]

private def decodeProgram (v : DataVal) : Except String (Native × List String) := do
  unless DataVal.check (Snapshot.ofList types).toProgram (.adt programTy []) v do
    throw "ill-typed Datalog program"
  let .con _ 0 [rs,qs,fs] := v | throw "invalid Datalog program"
  let some rules := unpack rule? rs | throw "invalid Datalog rule"
  let some queries := unpack query? qs | throw "invalid Datalog query"
  let some facts := unpack strOf? fs | throw "invalid Datalog source facts"
  return (⟨rules,queries⟩,facts)

private def check (p : Native) : Except String J := do
  let base := (baseRelations {} (fun _ => none)).map (·.1)
  let rules := (← parse prelude).rules ++ p.rules
  for r in rules do r.check base
  let levels ← strata rules
  let report := p.rules.map fun r =>
    let deps := (r.body.flatMap Lit.deps).map fun (name,strict) =>
      J.obj [("relation",.str name),("strict",.bool strict)]
    J.obj [("head",.str r.head.pred),("line",.num r.line),("arity",.num r.head.args.length),
      ("stratum",.num (levels.getD r.head.pred 0)),("dependencies",.arr deps),("rule",.str (ruleText r))]
  let questions := p.queries.map fun q =>
    J.obj [("line",.num q.line),("relation",.str q.atom.pred),("query",.str (queryText q))]
  return .obj [("rules",.arr report),("queries",.arr questions)]

private def replay (v : DataVal) : Except String (ByteArray × Native × J) := do
  let (p,facts) ← decodeProgram v
  let mut text := ""
  let spellings := (← tokens p) ++ [""]
  unless facts.length == spellings.length do throw "Datalog layout length differs"
  for gap in facts, token in spellings do text := text ++ gap ++ token
  let reference ← parse text
  unless same reference p && lower reference (← layout text reference) == v do
    throw "stored Datalog program differs from native evaluator input"
  return (text.toUTF8,p,← check p)

private def stored (snap : Snapshot) (sha : String) : Except String (ByteArray × Native × J) := do
  let some (.value ⟨.adt ty [],v⟩) := snap.get? (key sha) | throw "missing Datalog program"
  unless ty == programTy do throw "invalid Datalog type"
  for (id,obj) in types do
    unless snap.get? id == some obj do throw "changed Datalog schema"
  let result ← replay v
  unless Hash.sha256HexBA result.1 == sha do throw "Datalog source digest mismatch"
  return result

/-- Pass this program and the desired index's base relations to the native
evaluator. Ingestion never assumes which snapshot its relations refer to. -/
def program (snap : Snapshot) (sha : String) : Except String Noema.Query.Datalog.Program := do
  let (_,p,_) ← stored snap sha
  return { p with rules := (← parse prelude).rules ++ p.rules }

private def claims (path : String) := extensionOf path == some "dl"

def elaborator : SourceElaborator where
  name := "datalog"
  claims
  read := fun _ _ bytes => pure do
    let some text := String.fromUTF8? bytes | throw "non-UTF-8 Datalog source"
    let p ← parse text
    let v := lower p (← layout text p)
    let (back,native,_) ← replay v
    unless bytes == back && same p native do throw "Datalog program or source disagreement"
    return {
      objects := types ++ [(key (Hash.sha256HexBA bytes),.value ⟨.adt programTy [],v⟩)]
      level := .meaning
      reason := "Exact native Datalog evaluator input, including safety and stratification. No index materialized"}
  writer := fun snap path sha => do
    guard (claims path && (snap.get? (key sha)).isSome)
    return (stored snap sha).map (·.1)

def methods : List ShellMethod :=
  [("datalog.program","Read checked relational rules, strata, dependencies and queries by sha256.",
    fun sv params => pure do
      let some sha := Repo.param? params "sha256" | Repo.errOf Api.eParams "sha256 is required"
      let some snap := Repo.headSnapshot sv | Repo.errOf Api.eNotFound "missing snapshot"
      ((stored snap sha).map (·.2.2)).mapError (fun m => (Api.eRejected,m,.null)))]

end NoemaDist.Datalog
