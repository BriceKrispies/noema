import CsharpExport.Model
/-!
# Layer 3 for a stated C# subset (WG-6542)

The subset: a method whose body is one `switch` on a string property of its parameter, with constant string labels,
where every section returns a conditional expression of string constants and boolean or string properties of the
parameter, and an optional `default` section (no label). Nothing else is in the subset; every other construct of a
body is a named refusal, with the body record that holds it.

The kernel has the constructs the subset needs: string constants, property reads, conditionals (`cond`), and the switch
with first-match section selection (the C# rule: the first section whose label equals the value, else `default`).
The translation reads the body records of one member (`body`: owner, index, parent, kind, type, class, file, span, extra).

The subset is checked against the pinned .NET runtime: `noema-csharp agree` evaluates the kernel on recorded inputs and
compares each output with the output the runtime gave (`plugins/csharp/agreement`, recorded by the `--agree` mode of the
exporter, which runs the method by reflection in the sandboxed runtime). A mutated kernel must disagree (mutation check).
-/
namespace CsharpExport.Layer3
open CsharpExport

inductive Val where
  | str (s : String)
  | bool (b : Bool)
  deriving Repr, BEq

/-- An expression of the subset. -/
inductive Expr where
  | lit (s : String)
  | prop (name : String)
  | cond (c t f : Expr)
  deriving Repr

/-- The switch of the subset: the property it switches on, and its sections (`none` is `default`). -/
structure Switch where
  scrut : String
  sections : List (Option String × Expr)
  deriving Repr

/-- The parameter's properties. -/
abbrev Obj := List (String × Val)

def evalE (o : Obj) : Expr → Option Val
  | .lit s => some (.str s)
  | .prop n => List.lookup n o
  | .cond c t f =>
    match evalE o c with
    | some (.bool true) => evalE o t
    | some (.bool false) => evalE o f
    | _ => none

/-- The C# rule: the first section whose label is the value, else the `default` section. -/
def evalSwitch (sw : Switch) (o : Obj) : Option Val :=
  match List.lookup sw.scrut o with
  | some (.str v) =>
    match sw.sections.find? (fun p => p.1 == some v) with
    | some (_, e) => evalE o e
    | none => match sw.sections.find? (fun p => p.1 == none) with
      | some (_, e) => evalE o e
      | none => none
  | _ => none

/-- The mutant of the check: the conditional of every section has its branches swapped. -/
def swapFirst : Expr → Expr
  | .cond c t f => .cond c f t
  | e => e

def mutate (sw : Switch) : Switch :=
  { sw with sections := sw.sections.map fun (l, e) => (l, swapFirst e) }

/-! ## Translation from the body records of one member -/

def bodyRows (recs : List Rec) (owner : String) : List Rec :=
  recs.filter fun r => r.tag == "body" && unhex (r.toks.getD 0 "") == owner

def idxOf (r : Rec) : Nat := natOf (r.toks.getD 1 "0")

def parentOf (r : Rec) : Option Nat :=
  let p := r.toks.getD 2 "-"
  if p == "-" then none else some (natOf p)

def kindOf (r : Rec) : String := r.toks.getD 3 ""

def typeOf (r : Rec) : String := unhex (r.toks.getD 4 "")

def extraOf (r : Rec) : String := unhex (r.toks.getD 11 "")

def childrenOf (rows : List Rec) (i : Nat) : List Rec :=
  rows.filter fun r => parentOf r == some i

def lastSegment (doc : String) : String :=
  (doc.splitOn ".").getLast?.getD ""

/-- The expression of a body record. The fuel bounds the depth (the expression tree is finite). -/
def tExpr (fuel : Nat) (rows : List Rec) (r : Rec) : Except String Expr :=
  match fuel with
  | 0 => .error "expression too deep"
  | fuel + 1 =>
  match kindOf r with
  | "PropertyReference" =>
    match childrenOf rows (idxOf r) with
    | [recv] =>
      if kindOf recv == "ParameterReference" then .ok (.prop (lastSegment (extraOf r)))
      else .error s!"property of a {kindOf recv}"
    | _ => .error "property without one receiver"
  | "Literal" =>
    if typeOf r == "string" then .ok (.lit (extraOf r)) else .error s!"literal of type {typeOf r}"
  | "Conditional" =>
    match childrenOf rows (idxOf r) with
    | [c, t, f] => do pure (.cond (← tExpr fuel rows c) (← tExpr fuel rows t) (← tExpr fuel rows f))
    | _ => .error "conditional without three operands"
  | k => .error s!"{k} is outside the subset"

/-- The switch of a member: a body of one block holding one switch on a parameter property. -/
def translate (recs : List Rec) (owner : String) : Except String Switch := do
  let rows := bodyRows recs owner
  let root? := rows.find? fun r => idxOf r == 0
  let some root := root? | .error "no body"
  let blocks := childrenOf rows (idxOf root)
  let [block] := blocks | .error "a body of more than one statement"
  unless kindOf block == "Block" do .error s!"body is a {kindOf block}"
  let [sw] := childrenOf rows (idxOf block) | .error "a block of more than one statement"
  unless kindOf sw == "Switch" do .error s!"statement is a {kindOf sw}"
  let kids := childrenOf rows (idxOf sw)
  let some scrutRow := kids.head? | .error "switch without a scrutinee"
  let scrut ← match ← tExpr (rows.length + 1) rows scrutRow with
    | .prop n => pure n
    | _ => .error "switch on something other than a property"
  let mut sections : List (Option String × Expr) := []
  for c in kids.tail do
    unless kindOf c == "SwitchCase" do .error s!"switch child is a {kindOf c}"
    let clause ← match childrenOf rows (idxOf c) with
      | cl :: _ => pure cl
      | [] => .error "a section without a clause"
    unless kindOf clause == "CaseClause" do .error s!"section clause is a {kindOf clause}"
    let label ← match childrenOf rows (idxOf clause) with
      | [] => pure none
      | [l] => if kindOf l == "Literal" && typeOf l == "string" then pure (some (extraOf l))
               else .error "a case label that is not a string literal"
      | _ => .error "a case clause with more than one label"
    let ret ← match childrenOf rows (idxOf c) with
      | [_, r] => if kindOf r == "Return" then pure r else .error s!"section statement is a {kindOf r}"
      | _ => .error "a section of more than one statement"
    let body ← match childrenOf rows (idxOf ret) with
      | [e] => tExpr (rows.length + 1) rows e
      | _ => .error "a return without one value"
    sections := sections ++ [(label, body)]
  pure { scrut, sections }

/-! ## Agreement with the runtime -/

/-- The line without its carriage return (a file written on Windows). -/
def stripCR (s : String) : String :=
  String.ofList (s.toList.filter (fun c => c != Char.ofNat 13))

/-- The recorded cases: `id TAB sqlType(hex) TAB nullable(0|1)`. -/
def readCases (text : String) : List (String × String × Bool) :=
  (text.splitOn "
").filterMap fun line =>
    match line.splitOn "	" with
    | [id, t, n] => some (id, unhex t, stripCR n == "1")
    | _ => none

/-- The recorded runtime outputs: `id TAB str TAB hex` (a string) or `id TAB fail TAB hex` (an exception). -/
def readRecorded (text : String) : List (String × Option String) :=
  (text.splitOn "
").filterMap fun line =>
    match line.splitOn "	" with
    | [id, "str", h] => some (id, some (unhex (stripCR h)))
    | [id, "fail", _] => some (id, none)
    | _ => none

/-- The member whose documentation id starts with the prefix (its body's owner). -/
def memberDoc (recs : List Rec) (pre : String) : Option String :=
  (recs.filter (·.tag == "member")).findSome? fun r =>
    let d := unhex (r.toks.getD 0 "")
    if d.startsWith pre then some d else none

/-- The agreement of the kernel with the recorded runtime outputs: the agreeing cases, and the disagreeing ones
(by case id). A case the runtime failed on agrees only when the kernel gives no value. -/
def agreement (sw : Switch) (cases : List (String × String × Bool)) (recorded : List (String × Option String)) :
    Nat × List String :=
  cases.foldl (fun (acc : Nat × List String) (id, t, n) =>
    let got := evalSwitch sw [("SqlType", .str t), ("Nullable", .bool n)]
    let want := (List.lookup id recorded).getD none
    let ok : Bool := match want with
      | some s => got == some (.str s)
      | none => got == none
    if ok then (acc.1 + 1, acc.2) else (acc.1, acc.2 ++ [id])) (0, [])

end CsharpExport.Layer3
