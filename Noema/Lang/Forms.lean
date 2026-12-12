import Noema.Lang.Surface
/-!
# The Noema language, Tier 1: the tables its reference documents are generated from (WG-6771)

The reader's own tables are `Noema.Lang.opTable`, `declarators`, `specPrefixes` and `specKinds` (`Surface`).  This module
adds what the reader does not hold as data: one row for every clause form, every body form and every refusal code,
each with a one-line meaning.  `noema-docs` (`NoemaShell/DocsMain.lean`) writes them into the marked sections of the
documents, and its check fails when a table disagrees with the source text it describes: a body form the elaborator
does not match, a `lang.*` refusal the table does not list.
-/
namespace Noema.Lang

/-- A clause form: its shape, the declarator or functor that starts it, and what it reads to. -/
structure ClauseForm where
  head : String
  shape : String
  reads : String

def clauseForms : List ClauseForm := [
  ⟨"module", "module eid.impl.", "the prefix `$x` stands for (`eid.impl.x`); no object"⟩,
  ⟨"type", "type T(A) :: c1(f: Ty, Ty) | c2().", "an algebraic type; a named field also writes the note `T#names`"⟩,
  ⟨"type", "type T(A) :: .", "a type with no constructors"⟩,
  ⟨"def", "def D :: Ty.", "the signature of `D`; the equations below give its body"⟩,
  ⟨"def", "D(Pat, ..) := Body.", "one equation; patterns compile to nested `case`"⟩,
  ⟨"derive", "derive T :: [eq, cmp].", "the definitions `T#eq` and `T#cmp`"⟩,
  ⟨"entity", "entity w :: [of(Ty), in(Parent, [Path]), ..].", "an entity's home, key and code: the note `w#entity` and the members `w.lookup`, `w.exists`, `w.get`, `w.check`, `w.ids`, `w.all`, `w.count`, and with options `w.find`, `w.ordered` (`entity-queries.md`)"⟩,
  ⟨"contract", "contract AC-X :: Stmt.", "a protected claim: it must be proven (`decide`) to commit"⟩,
  ⟨"property", "property AC-X :: Stmt.", "a claim that may be bounded-checked, unstated or a hole"⟩,
  ⟨"evidence", "evidence(TEST-X, AC-X, Ev).", "evidence for a claim: `decide(Fuel)` or `bounded(Inputs, Fuel)`"⟩,
  ⟨"note", "note T :: kind(..).", "a link note on `T`: satisfies, verifies, gate, surface, assumes, emit, doc, refused"⟩,
  ⟨"object", "object(Id, Term).", "any object, in the Tier 0 clause form"⟩]

/-- A body (expression) form the elaborator matches: the functor, its shape, its meaning. -/
structure BodyForm where
  functor : String
  shape : String
  meaning : String

def bodyForms : List BodyForm := [
  ⟨"lit", "lit(int(3))", "a literal: `int bool str unit u8 .. u128 i8 .. i128 char f32 f64 bytes` constructors"⟩,
  ⟨"ref", "ref(Id)  ref(Id, [Ty])", "a definition, with type arguments when it has parameters"⟩,
  ⟨"app", "app(F, A, ..)", "application, curried"⟩,
  ⟨"con", "con(T, [Ty], 'Ctor', [Arg])", "a constructor of type `T` (name or index)"⟩,
  ⟨"prim", "prim(P, [Arg])", "a primitive operation"⟩,
  ⟨"case", "case(S, [[X, ..] => Body])", "one alternative per constructor, in constructor order"⟩,
  ⟨"fn", "fn(Self, X, Dom, [Eff], Cod, Body)", "a function value"⟩,
  ⟨"perform", "perform(Op, Arg)", "an effect operation"⟩,
  ⟨"fail", "fail(Ty, \"msg\")", "a structured failure"⟩,
  ⟨"hole", "hole(Ty, \"reason\")", "a stated gap: the commit passes, emission is refused"⟩,
  ⟨"refused", "refused(Ty, \"code\")", "a refusal: failure marked `refused:code`"⟩,
  ⟨"eq", "eq(Ty)", "the structural equality of a closed type, `Ty -> Ty -> bool`"⟩,
  ⟨"cmp", "cmp(Ty)", "the structural order of a closed type, `Ty -> Ty -> ordering`"⟩]

/-- The sugar of a body that has no functor of its own. -/
def bodySugar : List (String × String) := [
  ("X is V, Body", "let: `X` names `V` in `Body`"),
  ("( C -> T ; E )", "conditional chain, right-nested; a chain ends with an `E` arm"),
  ("X", "a variable (capitalised word); `_` is a wildcard pattern")]

/-- A refusal code of the reader and elaborator: the code and when it is raised. -/
def refusalCodes : List (String × String) := [
  ("lang.entity_code", "an `entity` code that is empty, starts with `err:`, `hole:` or `refused:`, or is not `<area>.<name>`"),
  ("lang.entity_cycle", "an `entity` whose parent chain reaches itself, or whose key path exceeds 8 keys"),
  ("lang.entity_home", "an `entity` path step that names no field, crosses a sum type without `as`, crosses a container without `at`, ends on a type `of` does not match; a home name that is a member name or used twice; a dotted word"),
  ("lang.entity_key", "an `entity` key that disagrees with its container, a set home whose `of` is not its key, a further home with another own key, `distinct` outside an array keyed by `field(f)`"),
  ("lang.entity_stale", "emission and the audit: a member of an `entity` family that is not the derivation of its stored declaration and the current types"),
  ("lang.entity_unique", "an `entity` `unique(A)` whose ancestor chain cannot be enumerated, or `order(..)` that is not an array of the own key"),
  ("lang.dangling_id", "a spec id (`REQ-..`, `AC-..`, `cmd:..`) is absent from the spec store"),
  ("lang.duplicate", "an id is written twice in one text"),
  ("lang.no_clause", "a definition has a signature but no equation"),
  ("lang.no_signature", "equations with no `def D :: Type` before them"),
  ("lang.no_structural_order", "`eq` or `cmp` of a type that is not derived, or of a function or `bytes`"),
  ("lang.note_schema", "a note kind that is not one of the fixed link notes, or a list note given a non-list"),
  ("lang.pattern_shape", "equations that overlap, miss a constructor, mix variable and constructor patterns, or bind a name twice"),
  ("lang.unknown_ctor", "a pattern or `con` names a constructor the type lacks"),
  ("lang.unknown_target", "a note names an id that is neither in the file nor in the store"),
  ("lang.unknown_type", "a type id that is neither in the file, the store nor the standard library")]

end Noema.Lang
