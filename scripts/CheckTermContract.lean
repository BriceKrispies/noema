import CheckMutualTraversal

/-! WG-7179. Both revisions must use the same source definitions, input
representations, entry points and list-valued observation. -/
namespace TermTraversal
open Noema Noema.Ingest Noema.Parallel Noema.Ingest.RecursiveCalls
open Traversal (l ap stringVal out cod)

inductive Input where
  | term (x : IngestTerm)
  | terms (xs : List IngestTerm)
  | alts (xs : List IngestAlt)

def t := "grp.Noema.Ingest.IngestTerm"
def a := "grp.Noema.Ingest.IngestAlt"
def op := "grp.Noema.Ingest.arrOpRefs"

mutual
def encode : IngestTerm → Value
  | .var x => .con t 0 [stringVal x]
  | .natLit n => .con t 1 [natValue n]
  | .intLit n => .con t 2 [.lit (.int n)]
  | .boolLit b => .con t 3 [.lit (.bool b)]
  | .strLit s => .con t 4 [stringVal s]
  | .charLit c => .con t 5 [.lit (.char c)]
  | .unitLit => .con t 6 []
  | .prim n xs => .con t 7 [stringVal n, terms xs]
  | .lam n d c b => .con t 8 [stringVal n, Traversal.encode d, Traversal.encode c, encode b]
  | .app f xs => .con t 9 [encode f, terms xs]
  | .letE n v b => .con t 10 [stringVal n, encode v, encode b]
  | .call n ts xs => .con t 11 [stringVal n, Traversal.encodeList ts, terms xs]
  | .con n ts k xs => .con t 12 [stringVal n, Traversal.encodeList ts, stringVal k, terms xs]
  | .matchE n x ys => .con t 13 [stringVal n, encode x, alts ys]
  | .ite c x y => .con t 14 [encode c, encode x, encode y]
  | .arr n d xs => .con t 15 [stringVal n, Traversal.encode d, terms xs]
def terms : List IngestTerm → Value
  | [] => .con l 0 []
  | x :: xs => .con l 1 [encode x, terms xs]
def alts : List IngestAlt → Value
  | [] => .con l 0 []
  | .mk k fs b :: ys => .con l 1 [.con a 0 [stringVal k, out fs, encode b], alts ys]
end

def arg : Input → Value
  | .term x => encode x
  | .terms xs => terms xs
  | .alts ys => alts ys

def source : Input → List String
  | .term x => x.refs
  | .terms xs => IngestTerm.refsList xs
  | .alts ys => IngestTerm.refsAlts ys

noncomputable def weight : Input → Nat
  | .term x => sizeOf x
  | .terms xs => sizeOf xs
  | .alts ys => sizeOf ys

def target : Input → DefId
  | .term _ => "grp.Noema.Ingest.IngestTerm.refs"
  | .terms _ => "grp.Noema.Ingest.IngestTerm.refsList"
  | .alts _ => "grp.Noema.Ingest.IngestTerm.refsAlts"

def dom : Input → Ty
  | .term _ => .adt t []
  | .terms _ => .adt l [.adt t []]
  | .alts _ => .adt l [.adt a []]

-- Check the ordering, field types and nested list instantiations used by
-- the input encoders independently of the reference computations.
def termLayout : TypeDecl :=
  let term := Ty.adt t []
  let ty := Ty.adt Traversal.t []
  let list (x : Ty) := Ty.adt l [x]
  let ctor (name : String) (fields : List Ty) : CtorDecl :=
    ⟨"Noema.Ingest.IngestTerm." ++ name, fields⟩
  ⟨0, [ctor "var" [.str], ctor "natLit" [.int], ctor "intLit" [.int],
    ctor "boolLit" [.bool], ctor "strLit" [.str], ctor "charLit" [.char], ctor "unitLit" [],
    ctor "prim" [.str, list term], ctor "lam" [.str, ty, ty, term],
    ctor "app" [term, list term], ctor "letE" [.str, term, term],
    ctor "call" [.str, list ty, list term], ctor "con" [.str, list ty, .str, list term],
    ctor "matchE" [.str, term, list (.adt a [])], ctor "ite" [term, term, term],
    ctor "arr" [.str, ty, list term]]⟩

def altLayout : TypeDecl :=
  ⟨0, [⟨"Noema.Ingest.IngestAlt.mk", [.str, .adt l [.str], .adt t []]⟩]⟩

def Correct (p : Program) (i : Input) : Prop :=
  (∃ fuel, (run p fuel (callConfig (target i) [arg i])).1 = .value (out (source i))) ∧
    ∀ fuel w, (run p fuel (callConfig (target i) [arg i])).1 = .value w → w = out (source i)

-- Each revision can reach the specified value with its own fuel. Compare
-- every pair of successful runs, including runs with excess fuel.
def Agreement (p q : Program) (i : Input) : Prop :=
  (∃ f g, (run p f (callConfig (target i) [arg i])).1 = .value (out (source i)) ∧
          (run q g (callConfig (target i) [arg i])).1 = .value (out (source i))) ∧
  ∀ f g x y, (run p f (callConfig (target i) [arg i])).1 = .value x →
    (run q g (callConfig (target i) [arg i])).1 = .value y → x = y

theorem agreement_of_correct {p q : Program} {i : Input} (left : Correct p i)
    (right : Correct q i) : Agreement p q i := by
  obtain ⟨f, hf⟩ := left.1
  obtain ⟨g, hg⟩ := right.1
  exact ⟨⟨f, g, hf, hg⟩, fun a b x y hx hy => (left.2 a x hx).trans (right.2 b y hy).symm⟩

end TermTraversal
