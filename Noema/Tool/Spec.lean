import Noema.Tool.Wf
import Noema.Authority.Path
import Noema.Api.Json
import Noema.Persist.Hex
/-!
# External tools: the pure half

A `tool` semantic object (`Noema.ToolDecl`) pins a binary by SHA-256 and declares
everything the sandbox may give it.  This module is the *pure* part of running one:

* `ToolDecl.wf` — well-formedness of a declaration (what `Check` demands of it);
* `instantiate` — turn a request (hole values and the names of the input blobs)
  into an argument vector, or refuse.  **No caller text reaches the command line
  except through a typed hole**: the argument count and every literal come from the
  declaration, a path hole must parse (`parsePath`: no `..`, no drive, no absolute
  path) and lie within a declared path scope, and a string hole must consist of
  characters of its declared charset (`strOk`).  A hole that begins an argument may
  not start with `-` unless its charset is `any`, so a caller can add a flag only if
  the tool author wrote an `any` hole;
* request decoding for the program path (`host.ToolReq`: JSON texts for the values
  and the input blobs);
* `Refusal`: the structured reasons a run is refused before or instead of running.

The shell half (`NoemaShell.ToolRun`) hashes the binary, builds the work directory
and runs the sandbox.
-/
namespace Noema.Tool

open Noema Noema.Authority Noema.Json

/-! ## Charsets and holes -/

def _root_.Noema.ArgCharset.admits : ArgCharset → Char → Bool
  | .digits, c => c.isDigit
  | .alnum, c => c.isAlphanum
  | .ident, c => c.isAlphanum || c == '_' || c == '.'
  | .dashed, c => c.isAlphanum || c == '_' || c == '.' || c == '-'
  | .any, _ => true

/-- A string hole's value is acceptable: nonempty, at most `maxLen` characters, all in the
charset, and (except for `any`) not beginning an argument with `-`.  `acc` is the text of
the argument rendered so far. -/
def leadsDash (v : String) : Bool := v.toList.head? == some '-'

def strOk (cs : ArgCharset) (maxLen : Nat) (acc v : String) : Bool :=
  !v.isEmpty && decide (v.length ≤ maxLen) && v.toList.all cs.admits &&
  (cs == .any || !acc.isEmpty || !leadsDash v)

theorem strOk_chars {cs : ArgCharset} {n : Nat} {acc v : String} (h : strOk cs n acc v = true) :
    v.length ≤ n ∧ ∀ c ∈ v.toList, cs.admits c = true := by
  unfold strOk at h
  simp only [Bool.and_eq_true, decide_eq_true_eq, List.all_eq_true] at h
  exact ⟨h.1.1.2, h.1.2⟩

/-- Only an `any` hole can begin an argument with `-` (a flag). -/
theorem strOk_no_flag {cs : ArgCharset} {n : Nat} {v : String} (hcs : cs ≠ .any)
    (h : strOk cs n "" v = true) : leadsDash v = false := by
  unfold strOk at h
  simp only [Bool.and_eq_true] at h
  have h2 := h.2
  have hne : (cs == .any) = false := by simpa using hcs
  simp only [hne, Bool.false_or] at h2
  simpa using h2

/-- Every non-`any` charset excludes whitespace, quotes, `@` (response-file marker) and
separators, so a hole of such a charset is one inert token wherever it lands. -/
theorem charset_inert {cs : ArgCharset} (hcs : cs ≠ .any) (c : Char) (h : cs.admits c = true) :
    c ≠ ' ' ∧ c ≠ '"' ∧ c ≠ '@' ∧ c ≠ '\\' ∧ c ≠ '/' := by
  refine ⟨?_, ?_, ?_, ?_, ?_⟩ <;> intro e <;> subst e <;> revert h <;> cases cs <;>
    first | exact absurd rfl hcs | decide

/-- A path hole's value parses (`parsePath`) and lies within one of the declared scopes. -/
def pathOk (scopes : List String) (v : String) : Bool :=
  match parsePath v with
  | .error _ => false
  | .ok cs => scopes.any fun sc =>
      match parsePath sc with
      | .ok root => withinScope root cs
      | .error _ => false

/-- **Containment.**  An accepted path hole is a parsed relative path (no `.`, `..`, drive,
separator inside a component) below a declared scope root. -/
theorem pathOk_sound {scopes : List String} {v : String} (h : pathOk scopes v = true) :
    ∃ cs root sc, parsePath v = .ok cs ∧ sc ∈ scopes ∧ parsePath sc = .ok root ∧
      ∃ suffix, cs = root ++ suffix ∧ ∀ c ∈ suffix, c ≠ "" ∧ c ≠ "." ∧ c ≠ ".." := by
  unfold pathOk at h
  cases hp : parsePath v with
  | error e => simp [hp] at h
  | ok cs =>
    simp only [hp, List.any_eq_true] at h
    obtain ⟨sc, hsc, hs⟩ := h
    cases hq : parsePath sc with
    | error e => simp [hq] at hs
    | ok root =>
      simp only [hq] at hs
      exact ⟨cs, root, sc, rfl, hsc, hq, parsePath_within hp hs⟩

/-! ## Refusals -/

inductive Refusal where
  | unknownTool (id : String)
  | arity (expected got : Nat)
  | badValue (idx : Nat) (why : String)
  | badInput (name why : String)
  | inputMissing (name : String)
  | binaryMissing (tool : String)
  | binaryMismatch (expected actual : String)
  | stagedMismatch (file expected actual : String)
  | childMismatch (path expected actual : String)
  /-- a container tool's image is not present locally under the pinned digest (WG-6277) -/
  | imageMissing (ref : String)
  | environment (why : String)
  /-- a staged toolchain tree (WG-6575) does not match its manifest: the file (relative path) and what is
  wrong with it; nothing is started, and only the explicit `noema toolchain stage --restage` repairs it -/
  | treeMismatch (file why : String)
  /-- a file of a toolchain tree could not be read from any source hint, or its bytes do not hash as the
  manifest says (staging refuses; nothing is copied into place) -/
  | treeSource (file why : String)
  deriving Repr, DecidableEq

def Refusal.code : Refusal → String
  | .unknownTool _ => "unknownTool" | .arity .. => "arity" | .badValue .. => "badValue"
  | .badInput .. => "badInput" | .inputMissing _ => "inputMissing"
  | .binaryMissing _ => "binaryMissing" | .binaryMismatch .. => "binaryMismatch"
  | .stagedMismatch .. => "stagedMismatch" | .childMismatch .. => "childMismatch"
  | .imageMissing _ => "imageMissing" | .environment _ => "environment"
  | .treeMismatch .. => "treeMismatch" | .treeSource .. => "treeSource"

def Refusal.detail : Refusal → String
  | .unknownTool id => s!"no tool object '{id}' in this revision"
  | .arity e g => s!"the tool takes {e} argument value(s), {g} given"
  | .badValue i w => s!"argument value {i}: {w}"
  | .badInput n w => s!"input '{n}': {w}"
  | .inputMissing n => s!"path hole names input '{n}' but no such input blob was supplied"
  | .binaryMissing t => s!"no file at any declared location of tool '{t}'"
  | .binaryMismatch e a => s!"binary hash {a} differs from the tool object's {e}; refusing to run"
  | .stagedMismatch f e a => s!"staged file '{f}' hashes to {a}, the tool object declares {e}"
  | .childMismatch p e a => s!"pinned child '{p}' hashes to {a}, the tool object declares {e}; refusing to run"
  | .imageMissing r => s!"container image {r} is not present locally; pull it with scripts/toolchain-image.sh"
  | .environment w => w
  | .treeMismatch f w => s!"toolchain tree file '{f}': {w}; refusing to run (repair with `noema toolchain stage --restage`)"
  | .treeSource f w => s!"toolchain tree file '{f}': {w}; refusing to stage"

/-! ## Instantiating the argument template -/

/-- Render one piece.  `work` is the work directory (absolute); `acc` the argument so far;
`inputs` the names of the supplied blobs; `idx` the index of the next hole value. -/
def renderPiece (d : ToolDecl) (work : String) (acc : String) (inputs : List String) (idx : Nat) :
    ArgPiece → List String → Except Refusal (String × List String)
  | .lit s, vs => .ok (s, vs)
  | .inPath, [] => .error (.arity idx idx)
  | .inPath, v :: vs =>
    if !pathOk d.inputs v then .error (.badValue idx "not a relative path within a declared input scope")
    else if !inputs.contains v then .error (.inputMissing v)
    else .ok (work ++ "/" ++ v, vs)
  | .outPath, [] => .error (.arity idx idx)
  | .outPath, v :: vs =>
    if !pathOk d.outputs v then .error (.badValue idx "not a relative path within a declared output scope")
    else if inputs.contains v then .error (.badValue idx "an output may not overwrite an input")
    else .ok (work ++ "/" ++ v, vs)
  | .str _ _, [] => .error (.arity idx idx)
  | .str cs n, v :: vs =>
    if strOk cs n acc v then .ok (v, vs)
    else .error (.badValue idx s!"must be 1..{n} characters of charset {reprStr cs}, and may not start with '-' unless the charset is any")

def renderArg (d : ToolDecl) (work : String) (inputs : List String) :
    List ArgPiece → String → Nat → List String → Except Refusal (String × Nat × List String)
  | [], acc, idx, vs => .ok (acc, idx, vs)
  | p :: ps, acc, idx, vs => do
    let (s, vs') ← renderPiece d work acc inputs idx p vs
    renderArg d work inputs ps (acc ++ s) (idx + (if pieceHole p then 1 else 0)) vs'

def renderArgs (d : ToolDecl) (work : String) (inputs : List String) :
    List (List ArgPiece) → Nat → List String → Except Refusal (List String × List String)
  | [], _, vs => .ok ([], vs)
  | a :: as, idx, vs => do
    let (s, idx', vs') ← renderArg d work inputs a "" idx vs
    let (rest, vs'') ← renderArgs d work inputs as idx' vs'
    .ok (s :: rest, vs'')

/-- A validated run: the exact argument vector and the output files to read back. -/
structure Plan where
  argv : List String
  outputs : List String
  deriving Repr

/-- The values of the `outPath` holes, in order. -/
def outputValues (d : ToolDecl) (vs : List String) : List String :=
  let flat := d.args.flatten.filter pieceHole
  (flat.zip vs).filterMap fun (p, v) => match p with | .outPath => some v | _ => none

def checkInputs (d : ToolDecl) (names : List String) : Except Refusal Unit :=
  match names.find? (fun n => !pathOk d.inputs n) with
  | some n => .error (.badInput n "not a relative path within a declared input scope")
  | none => if names.eraseDups.length != names.length then .error (.badInput "" "duplicate input name") else .ok ()

/-- **The tool run's single argument gate.**  Arity, every hole and every input name are
checked; the result's argument vector has exactly one entry per template argument. -/
def instantiate (d : ToolDecl) (work : String) (vs : List String) (inputs : List String) :
    Except Refusal Plan := do
  checkInputs d inputs
  if holeCount d != vs.length then .error (.arity (holeCount d) vs.length) else
  let (argv, rest) ← renderArgs d work inputs d.args 0 vs
  if !rest.isEmpty then .error (.arity (holeCount d) vs.length) else
  .ok { argv, outputs := outputValues d vs }

theorem renderArgs_length (d : ToolDecl) (work : String) (inputs : List String) :
    ∀ (as : List (List ArgPiece)) (idx : Nat) (vs : List String) {argv rest},
      renderArgs d work inputs as idx vs = .ok (argv, rest) → argv.length = as.length := by
  intro as
  induction as with
  | nil => intro idx vs argv rest h; simp [renderArgs] at h; obtain ⟨rfl, _⟩ := h; rfl
  | cons a as ih =>
    intro idx vs argv rest h
    simp only [renderArgs, bind, Except.bind] at h
    cases h1 : renderArg d work inputs a "" idx vs with
    | error e => simp [h1] at h
    | ok r =>
      obtain ⟨s, idx', vs'⟩ := r
      simp only [h1] at h
      cases h2 : renderArgs d work inputs as idx' vs' with
      | error e => simp [h2] at h
      | ok r2 =>
        obtain ⟨rest', vs''⟩ := r2
        simp only [h2, Except.ok.injEq, Prod.mk.injEq] at h
        obtain ⟨rfl, _⟩ := h
        simp [ih _ _ h2]

/-- **No flag injection through the argument count.**  A run's argument vector has exactly the
declared arguments: a caller can neither add nor remove an argument. -/
theorem instantiate_argc {d : ToolDecl} {work : String} {vs inputs : List String} {p : Plan}
    (h : instantiate d work vs inputs = .ok p) : p.argv.length = d.args.length := by
  simp only [instantiate, bind, Except.bind] at h
  cases h0 : checkInputs d inputs with
  | error e => simp [h0] at h
  | ok u =>
    simp only [h0] at h
    split at h
    · cases h
    · cases h1 : renderArgs d work inputs d.args 0 vs with
      | error e => simp [h1] at h
      | ok r =>
        obtain ⟨argv, rest⟩ := r
        simp only [h1] at h
        split at h
        · cases h
        · simp only [Except.ok.injEq] at h
          subst h
          exact renderArgs_length d work inputs _ _ _ h1

/-- A string-hole value is accepted only if `strOk` holds, and then it appears verbatim. -/
theorem renderPiece_str {d : ToolDecl} {work acc : String} {inputs : List String} {idx : Nat}
    {cs : ArgCharset} {n : Nat} {v : String} {vs : List String} {r : String × List String}
    (h : renderPiece d work acc inputs idx (.str cs n) (v :: vs) = .ok r) :
    strOk cs n acc v = true ∧ r = (v, vs) := by
  by_cases hs : strOk cs n acc v = true
  · simp only [renderPiece, hs, ite_true, Except.ok.injEq] at h
    exact ⟨hs, h.symm⟩
  · simp [renderPiece, hs] at h

/-- A path-hole value is accepted only if it lies within a declared scope. -/
theorem renderPiece_inPath {d : ToolDecl} {work acc : String} {inputs : List String} {idx : Nat}
    {v : String} {vs : List String} {r : String × List String}
    (h : renderPiece d work acc inputs idx .inPath (v :: vs) = .ok r) :
    pathOk d.inputs v = true ∧ v ∈ inputs := by
  by_cases h1 : pathOk d.inputs v = true
  · by_cases h2 : v ∈ inputs
    · exact ⟨h1, h2⟩
    · simp [renderPiece, h1, h2] at h
  · simp [renderPiece, h1] at h

theorem renderPiece_outPath {d : ToolDecl} {work acc : String} {inputs : List String} {idx : Nat}
    {v : String} {vs : List String} {r : String × List String}
    (h : renderPiece d work acc inputs idx .outPath (v :: vs) = .ok r) :
    pathOk d.outputs v = true ∧ v ∉ inputs := by
  by_cases h1 : pathOk d.outputs v = true
  · by_cases h2 : v ∈ inputs
    · simp [renderPiece, h1, h2] at h
    · exact ⟨h1, h2⟩
  · simp [renderPiece, h1] at h

/-! ## The program path's request encoding -/

/-- Where an input blob's bytes come from: given inline, or by the SHA-256 of a blob an earlier
run stored content-addressed (the shell re-hashes it on use). -/
inductive InputSrc where
  | bytes (b : List UInt8)
  | blob (sha256 : String)

/-- A tool request as a program supplies it: `values` is a JSON array of strings, `inputs` a
JSON object `name ↦ text`, `name ↦ {"hex": "..."}` or `name ↦ {"blob": "<sha256>"}`. -/
structure Request where
  tool : String
  values : List String
  inputs : List (String × InputSrc)

def decValues (s : String) : Except String (List String) := do
  match ← parse s with
  | .arr xs => xs.mapM fun
      | .str v => .ok v
      | _ => .error "argument values must be strings"
  | _ => .error "values must be a JSON array of strings"

def decInputBlob : J → Except String InputSrc
  | .str t => .ok (.bytes t.toUTF8.data.toList)
  | .obj [("hex", .str h)] => match Noema.Persist.unhex h with
    | some b => .ok (.bytes b)
    | none => .error "malformed hex"
  | .obj [("blob", .str h)] => if isHex64 h then .ok (.blob h) else .error "a blob reference is 64 lowercase hex digits"
  | _ => .error "an input is a string, {\"hex\": \"...\"} or {\"blob\": \"<sha256>\"}"

def decInputs (s : String) : Except String (List (String × InputSrc)) := do
  match ← parse s with
  | .obj kvs => kvs.mapM fun (k, v) => do .ok (k, ← decInputBlob v)
  | _ => .error "inputs must be a JSON object"

def decRequest (tool values inputs : String) : Except String Request := do
  .ok { tool, values := ← decValues values, inputs := ← decInputs inputs }

end Noema.Tool
