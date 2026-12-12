import Codegen.Runtime
/-!
# The typed UI view model (WG-6583)

The view of an application is a pure function from its state to a value of the types below; the trusted runtime
(`Codegen.HostEgui`) draws that value and turns input into the typed `Event`s the program's `step` consumes.  The
types are declared once, as code-model declarations (`decls`), so the Rust target emits them with the program
and the runtime's bridge reads them; nothing here names egui.

* `Label`: an accessibility label, a record `{first, rest}` that cannot be empty by construction.
* `Widget`: `Text`, `Button`, `Number` (numeric field), `Field` (text field), `Canvas` (a pixel buffer of packed
  `0xAABBGGRR` words), `Row`, `Column`.  Every interactive widget carries an id and a `Label`.
* `Menu`/`MenuItem`, `Dock` (the docking tree: `Leaf` panel, `Split`, `Tabs`), `View` (menus, dock, status bar).
* `Event`: what the runtime reports (`Click`, `NumberChanged`, `TextChanged`, `MenuPick`, `CanvasPointer`, and the
  two the host raises itself: `Tick`, a timer wake that came due, and `StoreDone`, a `store.append` that completed).

**Static check** (`checkLabels`): every construction of an interactive widget, menu item, menu or panel in a
module must have the schema's arity and a label argument that is a `Label` value (a `mkAgg "Label"` whose first
byte is not the literal 0, or a call, variable or field read of one).  A missing label, an array or a number in
its place is refused by name (`ui.label`).  The runtime refuses the same at render time (defence in depth).
-/
namespace Codegen.UiModel

def u8 : Ty := .uint 8
def u32 : Ty := .uint 32
def i64 : Ty := .sint 64
def text : Ty := .array u8
def labelTy : Ty := .agg "Label"
def widgetTy : Ty := .sum "Widget"
def dockTy : Ty := .sum "Dock"

/-- The view-model types, declared before use. -/
def decls : List Decl :=
  [ .aggregate "Label" [("first", u8), ("rest", text)],
    .sum "Widget"
      [ ("Text", [text]),
        ("Button", [u32, labelTy, text]),
        ("Number", [u32, labelTy, i64, i64, i64]),
        ("Field", [u32, labelTy, text]),
        ("Canvas", [u32, labelTy, u32, u32, .array u32]),
        ("Row", [.array widgetTy]),
        ("Column", [.array widgetTy]) ],
    .aggregate "MenuItem" [("id", u32), ("label", labelTy), ("enabled", u8)],
    .aggregate "Menu" [("title", labelTy), ("items", .array (.agg "MenuItem"))],
    .sum "Dock"
      [ ("Leaf", [labelTy, widgetTy]),
        ("Split", [u8, u32, dockTy, dockTy]),
        ("Tabs", [.array dockTy, u32]) ],
    .aggregate "View" [("menus", .array (.agg "Menu")), ("dock", dockTy), ("status", text)],
    .sum "Event"
      [ ("Click", [u32]),
        ("NumberChanged", [u32, i64]),
        ("TextChanged", [u32, text]),
        ("MenuPick", [u32]),
        ("CanvasPointer", [u32, u32, u32, u8]),
        ("Tick", []),
        ("StoreDone", [.uint 64]) ] ]

/-- Where a label must be: the type, the constructor (`""` for a record), the label's field index and the
constructor's arity. -/
structure LabelRule where
  ty : String
  ctor : String
  labelAt : Nat
  arity : Nat

def rules : List LabelRule :=
  [ ⟨"Widget", "Button", 1, 3⟩, ⟨"Widget", "Number", 1, 5⟩, ⟨"Widget", "Field", 1, 3⟩, ⟨"Widget", "Canvas", 1, 5⟩,
    ⟨"MenuItem", "", 1, 3⟩, ⟨"Menu", "", 0, 2⟩, ⟨"Dock", "Leaf", 0, 2⟩ ]

/-- Is this argument a label value?  Calls, variables and field reads are values of whatever type the producer
gave them; a literal array, number or float is not a label, and a literal label must start with a nonzero byte. -/
def labelArg : Ex → Bool
  | .mkAgg "Label" [.int _ 0, _] => false
  | .mkAgg "Label" [_, _] => true
  | .call _ _ => true
  | .var _ => true
  | .field _ _ => true
  | .select _ _ _ => true
  | _ => false

def nth? {α : Type} : List α → Nat → Option α
  | [], _ => none
  | x :: _, 0 => some x
  | _ :: xs, n + 1 => nth? xs n

def ruleProblem (r : LabelRule) (args : List Ex) : Option String :=
  if args.length != r.arity then
    some (String.append r.ty (String.append (if r.ctor.isEmpty then "" else String.append "." r.ctor)
      (String.append " built with " (String.append (toString args.length) (String.append " fields, the schema has "
        (toString r.arity))))))
  else match nth? args r.labelAt with
    | some a =>
      if labelArg a then none
      else some (String.append r.ty (String.append (if r.ctor.isEmpty then "" else String.append "." r.ctor)
        " has no accessibility label (the label field is not a Label value)"))
    | none => some "label field missing"

mutual
def exProblems : Ex → List String → List String
  | .mkSum n c fs, acc =>
      exListProblems fs (match rules.find? (fun r => r.ty == n && r.ctor == c) with
        | some r => match ruleProblem r fs with | some p => p :: acc | none => acc
        | none => acc)
  | .mkAgg n fs, acc =>
      exListProblems fs (match rules.find? (fun r => r.ty == n && r.ctor.isEmpty) with
        | some r => match ruleProblem r fs with | some p => p :: acc | none => acc
        | none => acc)
  | .bin _ _ a b, acc => exProblems b (exProblems a acc)
  | .cmp _ _ a b, acc => exProblems b (exProblems a acc)
  | .bnot _ a, acc => exProblems a acc
  | .conv _ _ a, acc => exProblems a acc
  | .bitcast _ _ a, acc => exProblems a acc
  | .sat _ _ a, acc => exProblems a acc
  | .sqrt _ a, acc => exProblems a acc
  | .load _ a, acc => exProblems a acc
  | .offset a b, acc => exProblems b (exProblems a acc)
  | .call _ args, acc => exListProblems args acc
  | .select c a b, acc => exProblems b (exProblems a (exProblems c acc))
  | .callInd _ f args, acc => exListProblems args (exProblems f acc)
  | .field e _, acc => exProblems e acc
  | .mkArr _ es, acc => exListProblems es acc
  | .arrLen a, acc => exProblems a acc
  | .arrGet _ a i, acc => exProblems i (exProblems a acc)
  | .arrSet _ a i v, acc => exProblems v (exProblems i (exProblems a acc))
  | .arrPush _ a v, acc => exProblems v (exProblems a acc)
  | _, acc => acc
def exListProblems : List Ex → List String → List String
  | [], acc => acc
  | e :: es, acc => exListProblems es (exProblems e acc)
end

mutual
def stProblems : St → List String → List String
  | .set _ e, acc => exProblems e acc
  | .store _ a v, acc => exProblems v (exProblems a acc)
  | .eval e, acc => exProblems e acc
  | .trap c e, acc => exProblems e (exProblems c acc)
  | .branch c _ _, acc => exProblems c acc
  | .switch _ e _ _, acc => exProblems e acc
  | .ret e, acc => exProblems e acc
  | .ite c t e, acc => stListProblems e (stListProblems t (exProblems c acc))
  | .sw _ e arms d, acc => stListProblems d (swProblems arms (exProblems e acc))
  | .loop _ body, acc => stListProblems body acc
  | .cases _ e arms d, acc => stListProblems d (casesProblems arms (exProblems e acc))
  | _, acc => acc
def casesProblems : List (String × List String × List St) → List String → List String
  | [], acc => acc
  | arm :: rest, acc => casesProblems rest (stListProblems arm.2.2 acc)
def swProblems : List (Nat × List St) → List String → List String
  | [], acc => acc
  | arm :: rest, acc => swProblems rest (stListProblems arm.2 acc)
def stListProblems : List St → List String → List String
  | [], acc => acc
  | x :: xs, acc => stListProblems xs (stProblems x acc)
end

def blocksProblems : List Block → List String → List String
  | [], acc => acc
  | .mk _ body :: bs, acc => blocksProblems bs (stListProblems body acc)

/-- The static accessibility check of a module: one refusal per construction that lacks its label. -/
def checkLabels : Module → List Target.Refusal
  | .mk ds => (ds.map fun d =>
      match d with
      | .func (.mk n _ _ _ _ _ _ bs) =>
          (blocksProblems bs []).reverse.map fun p =>
            ({ target := "ui-model", construct := "ui.label", site := String.append "func " n, reason := p } : Target.Refusal)
      | _ => []).flatten

end Codegen.UiModel
