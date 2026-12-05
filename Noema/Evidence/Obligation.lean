import Noema.Api.Codec
import Noema.Graph.Hash
/-!
# Lean proof obligations and the verdict on checking them (pure)

`Evidence.leanTerm` carries Lean proof text.  This module is the pure half of
checking it; `NoemaShell.ProofCheck` is the shell half that runs the pinned
`lean` inside the OS sandbox.

* `Obligation`: what is to be proven, as data.  `Obligation.statement` is the
  exact Lean statement text, a deterministic function of the obligation.
  * `ruleSound ruleTerm`: the rewrite rule `ruleTerm` (a Lean term of type
    `Noema.Rewrite.RewriteRule`, e.g. `Noema.Rewrite.ruleAddZeroR`) is sound:
    `Noema.Rewrite.RewriteRule.Sound`, "every application is a `BaseRw`
    instance", the property the rule registry relies on.
  * `primAgree binders fast reference`: primitive agreement
    `∀ binders, fast binders = reference binders` over a stated Lean model
    (`fast` and `reference` are Lean terms over the binder variables, usually
    using `Noema.Prim.eval` and Lean's `Int`/`Bool`/`String`).
* The prelude is `import Lean` and `import Noema` with Noema's own built
  `.olean` files, read-only.  Statements therefore mean exactly what they mean
  in the library (kernel definitions, not a copy).  No `open` is in effect:
  statements use fully qualified names.
* `render o proof nonce` is the complete Lean file: prelude, then
  `theorem noema_obligation : <statement> := by (<proof>)`, then a trailer (a
  `run_cmd` with no persistent declarations) that independently re-elaborates the
  statement, checks the declarations the file introduced and prints the axioms
  of `noema_obligation`, each line tagged with a fresh `nonce` the proof text
  cannot know.
* `scan` is the token-level restriction on text that is spliced into the file.
* `judge` turns the observed process result into a `Verdict` or a structured
  `Refusal`.  Acceptance depends on nothing but the nonce-tagged lines, the exit
  code and the absence of a `sorry` report, so text the proof manages to print
  can only cause a refusal, never an acceptance.

See `docs/SECURITY.md` ("Proof checking") for the argument that the statement
cannot be altered by the proof text.
-/
namespace Noema.Evidence
open Noema.Json Noema.Api

/-- What is to be proven. -/
inductive Obligation where
  | ruleSound (ruleTerm : String)
  | primAgree (binders : List (String × String)) (fast reference : String)
  deriving Repr, BEq, Inhabited

/-- Built-in text builders. -/
def binderText : List (String × String) → String
  | [] => ""
  | (n, t) :: rest => s!" ({n} : {t})" ++ binderText rest

def applied (f : String) (args : List (String × String)) : String :=
  s!"({f})" ++ String.join (args.map fun (n, _) => s!" {n}")

/-- The exact Lean statement of an obligation. -/
def Obligation.statement : Obligation → String
  | .ruleSound t => s!"Noema.Rewrite.RewriteRule.Sound ({t})"
  | .primAgree [] fast ref => s!"({fast}) = ({ref})"
  | .primAgree bs fast ref => s!"∀{binderText bs}, {applied fast bs} = {applied ref bs}"

/-- Name of the proven theorem in the generated file. -/
def theoremName : String := "noema_obligation"

/-- Axioms a checked proof may use. -/
def allowedAxioms : List String := ["propext", "Classical.choice", "Quot.sound"]

/-! ## Structured refusals -/

inductive Reason where
  /-- the proof or obligation text contains a forbidden token or character -/
  | forbiddenToken
  /-- the text is empty, too long or an obligation field is malformed -/
  | malformed
  /-- the elaborated theorem is not the generated statement -/
  | statementMismatch
  /-- the file introduced a declaration other than the theorem -/
  | extraDeclaration
  /-- a `sorry` was reported -/
  | sorryUsed
  /-- the proof depends on an axiom outside the allowed set -/
  | axiomUsed
  /-- the wall-clock, CPU or heartbeat limit was hit -/
  | timeout
  /-- the memory limit was hit -/
  | memoryLimit
  /-- Lean reported an error (the proof does not check) -/
  | elaborationError
  /-- the checker did not report (output swallowed, nonzero exit without error text) -/
  | checkerFailure
  deriving Repr, DecidableEq

def Reason.code : Reason → String
  | .forbiddenToken => "forbidden-token"
  | .malformed => "malformed"
  | .statementMismatch => "statement-mismatch"
  | .extraDeclaration => "extra-declaration"
  | .sorryUsed => "sorry"
  | .axiomUsed => "axiom"
  | .timeout => "timeout"
  | .memoryLimit => "memory-limit"
  | .elaborationError => "elaboration-error"
  | .checkerFailure => "checker-failure"

structure Refusal where
  reason : Reason
  detail : String
  deriving Repr

/-! ## Token-level restriction -/

/-- Keywords and names that could declare, redefine, open, import, execute or
weaken: none may occur in spliced text. -/
def forbiddenTokens : List String :=
  ["theorem", "lemma", "axiom", "def", "instance", "abbrev", "example", "opaque", "structure",
   "inductive", "class", "mutual", "variable", "universe", "namespace", "section", "end", "open",
   "import", "prelude", "export", "attribute", "set_option", "macro", "macro_rules", "syntax",
   "elab", "elab_rules", "notation", "infix", "infixl", "infixr", "prefix", "postfix",
   "declare_syntax_cat", "run_cmd", "run_elab", "run_meta", "run_tac", "initialize",
   "builtin_initialize", "deriving", "noncomputable", "unsafe", "partial", "private", "protected",
   "local", "scoped", "extern", "implemented_by", "irreducible_def", "sorry", "admit", "sorryAx",
   "native_decide", "ofReduceBool", "reduceBool", "reduceNat", "trustCompiler", "unsafeCast",
   "dbg_trace", "dbgTrace", "panic", "unreachable"]

def isTokenChar (c : Char) : Bool :=
  (c.toNat < 128 && c.isAlphanum) || c == '_' || c == '\'' || c == '.' || c == '!' || c == '?'

/-- Maximal runs of identifier characters. -/
def tokens (s : String) : List String :=
  let (acc, cur) := s.toList.foldl
    (fun (p : List String × List Char) c =>
      if isTokenChar c then (p.1, c :: p.2)
      else if p.2.isEmpty then p else (String.ofList p.2.reverse :: p.1, []))
    ([], [])
  (if cur.isEmpty then acc else String.ofList cur.reverse :: acc).reverse

def hasSubstr (s sub : String) : Bool := (s.splitOn sub).length > 1

/-- `none` when the text is acceptable, otherwise what was found. -/
def scan (s : String) : Option String :=
  if s.any (fun c => c == '#') then some "'#'"
  else if s.any (fun c => c == '«' || c == '»') then some "quoted identifier"
  else if hasSubstr s "/-" then some "'/-' (block comment)"
  else if hasSubstr s "--" then some "'--' (line comment)"
  else
    match (tokens s).find? (fun t => forbiddenTokens.contains t ||
        (t.splitOn ".").any (forbiddenTokens.contains ·)) with
    | some t => some s!"'{t}'"
    | none => none

def maxProofChars : Nat := 200000

def isIdent (s : String) : Bool :=
  !s.isEmpty && s.all (fun c => (c.toNat < 128 && c.isAlphanum) || c == '_') &&
    !(s.front.isDigit)

/-- Every text that is spliced into the file must pass `scan`; binder names must be identifiers. -/
def Obligation.check : Obligation → Option Refusal
  | .ruleSound t =>
    if t.trimAscii.isEmpty then some ⟨.malformed, "empty rule term"⟩
    else (scan t).map fun w => ⟨.forbiddenToken, s!"obligation contains {w}"⟩
  | .primAgree bs fast ref =>
    match bs.find? (fun (n, t) => !isIdent n || t.trimAscii.isEmpty) with
    | some (n, _) => some ⟨.malformed, s!"bad binder '{n}'"⟩
    | none =>
      if fast.trimAscii.isEmpty || ref.trimAscii.isEmpty then some ⟨.malformed, "empty fast or reference"⟩
      else
        match ([fast, ref] ++ bs.map (·.2)).findSome? scan with
        | some w => some ⟨.forbiddenToken, s!"obligation contains {w}"⟩
        | none => none

def checkProof (proof : String) : Option Refusal :=
  if proof.trimAscii.isEmpty then some ⟨.malformed, "empty proof"⟩
  else if proof.length > maxProofChars then some ⟨.malformed, "proof text too long"⟩
  else (scan proof).map fun w => ⟨.forbiddenToken, s!"proof contains {w}"⟩

/-- Obligation and proof both acceptable for splicing. -/
def admit (o : Obligation) (proof : String) : Option Refusal :=
  match o.check with
  | some r => some r
  | none => checkProof proof

/-! ## The generated file -/

/-- A Lean string literal. -/
def strLit (s : String) : String :=
  "\"" ++ String.join (s.toList.map fun c =>
    if c == '"' then "\\\"" else if c == '\\' then "\\\\" else if c == '\n' then "\\n" else c.toString) ++ "\""

def indent (n : Nat) (s : String) : String :=
  "\n".intercalate ((s.splitOn "\n").map fun l => "".pushn ' ' n ++ l)

def prelude : String := "import Lean\nimport Noema\n"

/-- The trailer: independent of the proof.  Prints only nonce-tagged lines. -/
def trailer (o : Obligation) (nonce : String) : String :=
  "open Lean Elab Command Meta in\n" ++
  "run_cmd do\n" ++
  s!"  let tag := {strLit s!"NOEMA {nonce} "}\n" ++
  "  let env ← getEnv\n" ++
  s!"  match env.find? `{theoremName} with\n" ++
  "  | none => IO.println (tag ++ \"missing\")\n" ++
  "  | some ci => do\n" ++
  "    let extra := env.constants.map₂.toList.filter fun (n, _) =>\n" ++
  s!"      n.getRoot != `{theoremName} && n.getRoot != `_eval\n" ++
  "    for (n, _) in extra do IO.println (tag ++ \"extra \" ++ toString n)\n" ++
  s!"    let stmt ← liftTermElabM do\n" ++
  s!"      match Parser.runParserCategory (← getEnv) `term {strLit o.statement} with\n" ++
  "      | .error e => throwError e\n" ++
  "      | .ok stx => do\n" ++
  "        let e ← Term.elabTerm stx none\n" ++
  "        Term.synthesizeSyntheticMVarsNoPostponing\n" ++
  "        instantiateMVars e\n" ++
  "    IO.println (tag ++ (if ci.type == stmt && ci.isTheorem then \"statement-ok\" else \"statement-mismatch\"))\n" ++
  s!"    let axs ← collectAxioms `{theoremName}\n" ++
  "    IO.println (tag ++ \"axioms \" ++ \",\".intercalate (axs.toList.map toString))\n"

/-- The whole file.  The proof is a tactic script; it is spliced inside parentheses on lines of its
own, so that a closing parenthesis, a comment or a new command in the proof cannot reach the trailer
(the `scan` restriction and the trailer back this up). -/
def render (o : Obligation) (proof : String) (nonce : String) : String :=
  prelude ++ "\n" ++
  s!"theorem {theoremName} : {o.statement} := by\n" ++
  "  (\n" ++ indent 4 proof ++ "\n  )\n\n" ++
  trailer o nonce

def statementHash (o : Obligation) : String := Hash.sha256Hex o.statement.toUTF8.data.toList

/-! ## Judging the result -/

/-- What was observed about the `lean` process. -/
structure Observed where
  exitCode : Nat
  timedOut : Bool
  memoryLimitHit : Bool
  cpuLimitHit : Bool
  stdout : String
  stderr : String

structure Verdict where
  axioms : List String
  deriving Repr

def lines (s : String) : List String := (s.replace "\r\n" "\n").splitOn "\n"

/-- The payloads of lines tagged `NOEMA <nonce> `. -/
def tagged (nonce text : String) : List String :=
  let pre := s!"NOEMA {nonce} "
  (lines text).filterMap fun l => if l.startsWith pre then some (l.drop pre.length).toString else none

/-- Decide.  Order: resource limits, `sorry`, Lean errors, the nonce-tagged checks. -/
def judge (nonce : String) (r : Observed) : Except Refusal Verdict :=
  let out := r.stdout ++ "\n" ++ r.stderr
  let short := (out.take 600).toString
  if r.timedOut || r.cpuLimitHit then .error ⟨.timeout, "wall-clock or CPU limit exceeded"⟩
  else if r.memoryLimitHit then .error ⟨.memoryLimit, "memory limit exceeded"⟩
  else if (hasSubstr out "declaration uses `sorry`" || hasSubstr out "declaration uses 'sorry'") then .error ⟨.sorryUsed, "the proof uses sorry"⟩
  else if hasSubstr out "deterministic) timeout" || hasSubstr out "maximum recursion depth" then
    .error ⟨.timeout, s!"Lean resource limit: {short}"⟩
  else if hasSubstr out "error:" then .error ⟨.elaborationError, short⟩
  else
    let tg := tagged nonce r.stdout
    let extras := tg.filterMap fun l => if l.startsWith "extra " then some (l.drop 6).toString else none
    if tg.contains "missing" then .error ⟨.statementMismatch, "the theorem was not declared"⟩
    else if tg.contains "statement-mismatch" then
      .error ⟨.statementMismatch, "the elaborated theorem is not the generated statement"⟩
    else if !extras.isEmpty then
      .error ⟨.extraDeclaration, s!"declarations other than the theorem: {", ".intercalate extras}"⟩
    else if r.exitCode != 0 then .error ⟨.checkerFailure, s!"exit code {r.exitCode}: {short}"⟩
    else
      match tg.filter (·.startsWith "axioms "), tg.filter (· == "statement-ok") with
      | [ax], [_] =>
        let names := ((ax.drop 7).toString.splitOn ",").filter (· != "")
        if names.contains "sorryAx" then .error ⟨.sorryUsed, "the proof depends on sorryAx"⟩ else
        match names.find? (fun n => !allowedAxioms.contains n) with
        | some bad => .error ⟨.axiomUsed, s!"depends on axiom {bad}"⟩
        | none => .ok ⟨names⟩
      | _, _ => .error ⟨.checkerFailure, s!"the checker did not report: {short}"⟩

/-! ## Recorded evidence -/

/-- Identity of the checker that produced a verdict. -/
structure CheckerId where
  leanPath : String
  leanSha256 : String
  leanVersion : String
  noemaOleans : String
  deriving Repr

/-- The result of checking: `proven` evidence with the checker's identity, or a refusal. -/
inductive Outcome where
  | proven (statement : String) (statementHash : String) (axioms : List String) (checker : CheckerId)
  | refused (r : Refusal) (statementHash : String)

def Outcome.status : Outcome → VStatus
  | .proven .. => .proven
  | .refused .. => .unresolved

def encChecker (c : CheckerId) : J :=
  .obj [("leanPath", .str c.leanPath), ("leanSha256", .str c.leanSha256),
        ("leanVersion", .str c.leanVersion), ("noemaOleans", .str c.noemaOleans)]

/-- The `Evidence.leanTerm` that was checked. -/
def evidenceJ (proof : String) : J := .obj [("leanTerm", .str proof)]

def Outcome.toJson (proof : String) : Outcome → J
  | .proven st h axs c =>
    .obj [("status", .str "proven"), ("evidence", evidenceJ proof), ("statement", .str st),
          ("statementHash", .str h), ("axioms", .arr (axs.map .str)), ("checker", encChecker c)]
  | .refused r h =>
    .obj [("status", .str "refused"), ("reason", .str r.reason.code), ("detail", .str r.detail),
          ("statementHash", .str h), ("evidence", evidenceJ proof)]

/-! ## Wire format of the obligation -/

def decBinder (j : J) : D (String × String) := do .ok (← fieldStr j "name", ← fieldStr j "type")

def decObligation (j : J) : D Obligation := do
  match ← fieldStr j "kind" with
  | "ruleSound" => .ok (.ruleSound (← fieldStr j "rule"))
  | "primAgree" =>
    let bs ← match j.get? "binders" with
      | some b => decList decBinder b
      | none => .ok []
    .ok (.primAgree bs (← fieldStr j "fast") (← fieldStr j "reference"))
  | k => .error s!"unknown obligation kind '{k}' (ruleSound | primAgree)"

def encObligation : Obligation → J
  | .ruleSound t => .obj [("kind", .str "ruleSound"), ("rule", .str t)]
  | .primAgree bs f r =>
    .obj [("kind", .str "primAgree"),
          ("binders", .arr (bs.map fun (n, t) => .obj [("name", .str n), ("type", .str t)])),
          ("fast", .str f), ("reference", .str r)]

end Noema.Evidence
