import NoemaShell.Telemetry
import NoemaShell.LangCli
import NoemaShell.TelSchema
import NoemaShell.DocsMeta
import Noema.Lang.Forms
import Noema.Lang.Elab
import Noema.Lang.Print
import Noema.Lib.Stdlib
/-!
# `noema-docs`: reference documents generated from the code, and their drift check (WG-6771)

```
noema-docs            check: regenerate every marked section and fail on any difference; fail when the language card is
                      over its word budget; run every ```noema example of the documents through `noema-lang check`
noema-docs --write    rewrite the marked sections in place (the card's words and examples are still checked)
```

A marked section is `<!-- generated:NAME -->` ... `<!-- end generated -->` in `AGENTS.md` or a Markdown file under
`docs/`.  The generators below read the parser's own tables (`Noema.Lang.opTable`, `declarators`, ...), the kernel's
constructors (`NoemaShell.DocsMeta`), the standard library's definitions, the `noema-lang` command tables and the
telemetry and refusal tables; a second group of checks reads the source text the tables describe and fails when a table
and its source disagree (a command the dispatcher matches but the table lacks, and so on).  Run from the repository root.
-/
open Noema Noema.Lang NoemaShell

namespace NoemaShell.Docs

def cell (s : String) : String := s.replace "|" "\\|"

def lowerFirst (s : String) : String :=
  match s.toList with
  | c :: cs => String.ofList (c.toLower :: cs)
  | [] => s

def row (cs : List String) : String := "| " ++ " | ".intercalate (cs.map cell) ++ " |"

def table (hdr : List String) (rows : List (List String)) : String :=
  "\n".intercalate (row hdr :: row (hdr.map fun _ => "---") :: rows.map row)

def code (s : String) : String := "`" ++ s ++ "`"

/-- One line of the language's own printer. -/
def showTerm (t : Term) : String :=
  " ".intercalate ((renderClause t).split Char.isWhitespace |>.toList |>.map (·.toString) |>.filter (!·.isEmpty)) |>.dropEnd 1 |>.toString |>.replace "( " "("

def tyText (t : Ty) : String := showTerm (canonOf "" [] t)

/-! ## Sections -/

def opType (o : OpInfo) : String := if o.rmax == o.prec then "xfy" else "xfx"

def secGrammar : String :=
  let ops := (opTable.toArray.qsort (fun a b => a.prec > b.prec)).toList
  "Operators (priority, type), loosest first: " ++ ", ".intercalate (ops.map fun o => s!"{code o.name} {o.prec} {opType o}") ++
    ". Arguments and list items are read at 999. A clause ends with `.` and white space.\n\n" ++
  "Declarators: " ++ " ".intercalate (declarators.map code) ++ ". Spec ids: " ++
    " ".intercalate (specPrefixes.map fun p => code (p ++ "-..")) ++ "; implementation ids " ++
    " ".intercalate (specKinds.map fun k => code (k ++ ":name")) ++ ". A capitalised word is a variable; `$x` is `module.x`."

def secTypes : String :=
  let ctors := ctorSamples% Ty
  let base := ctors.filter (·.2.1.isEmpty) |>.map (·.1)
  let compound := ctors.filter (!·.2.1.isEmpty) |>.map fun (n, ps, _) => s!"{n}({", ".intercalate (ps.map fun p => (p.splitOn ":").headD p)})"
  "Types: " ++ " ".intercalate (base.map code) ++ "; " ++ " ".intercalate (compound.map code) ++
    ". Library sugar: " ++ " ".intercalate (["map(K, V)", "set(K)", "option(A)", "tuple(A1, .., An)", "ordering"].map code) ++
    s!" (`tuple` takes 2 to {Noema.Stdlib.maxTuple} types)."

def secClauses : String :=
  table ["clause", "reads as"] (clauseForms.map fun f => [code f.shape, f.reads])

def secBody : String :=
  table ["form", "meaning"] ((bodyForms.map fun f => [code f.shape, f.meaning]) ++ bodySugar.map fun (s, m) => [code s, m])

def secRefusals : String :=
  table ["code", "raised when"] (refusalCodes.map fun (c, w) => [code c, w])

def secCommandNames : String :=
  "Commands: " ++ " ".intercalate ((commandNames LangCli.commands).map code) ++ ". Flags: " ++
    " ".intercalate (LangCli.flags.map fun f => code f.flag) ++ "."
where commandNames (cs : List LangCli.Cmd) : List String := (cs.map (·.name)).eraseDups

def secCommands : String :=
  table ["command", "usage", "does"] (LangCli.commands.map fun c => [code ("noema-lang " ++ c.name), code c.usage, c.does]) ++ "\n\n" ++
  table ["flag", "argument", "meaning"] (LangCli.flags.map fun f => [code f.flag, if f.arg.isEmpty then "" else code f.arg, f.does])

def secTelemetry : String :=
  s!"Schema version {TelSchema.version}: one JSON object per line.\n\n" ++
  table ["record", "fields", "meaning"] (TelSchema.records.map fun r => [r.name, r.fields, r.meaning])

def primSig (p : Prim) : String :=
  let (args, res) := p.sig
  ", ".intercalate (args.map tyText) ++ " -> " ++ tyText res

def secPrimitives : String :=
  let ps := ctorSamples% Prim
  let rows := ps.map fun (n, params, sample) =>
    if params.isEmpty then [code (lowerFirst n), "", code (primSig sample)]
    else [code s!"{lowerFirst n}({", ".intercalate (params.map fun p => (p.splitOn ":").headD p)})",
          ", ".intercalate (params.map fun p => (p.splitOn ": ").getLast!.replace "Noema." ""),
          code (primSig sample) ++ " at " ++ code (showTerm (canonOf "" [] sample))]
  let enums : List (String × List String) :=
    [("IntWidth", enumNames% IntWidth), ("FloatWidth", enumNames% FloatWidth),
     ("IntOp", enumNames% IntOp), ("IntUnOp", enumNames% IntUnOp),
     ("NumCmp", enumNames% NumCmp), ("FloatOp", enumNames% FloatOp),
     ("FloatUnOp", enumNames% FloatUnOp)]
  let scalars := (ctorSamples% MemScalar).map fun (n, ps, _) =>
    s!"{lowerFirst n}({", ".intercalate (ps.map fun p => (p.splitOn ":").headD p)})"
  table ["primitive", "parameters", "signature"] rows ++ "\n\n" ++
  "Parameter values, written as atoms: " ++
    "; ".intercalate (enums.map fun (t, vs) => s!"{t}: " ++ " ".intercalate ((vs.map lowerFirst).map code)) ++
    s!"; MemScalar: {" ".intercalate (scalars.map code)}."

def secStd : String :=
  let objs := Noema.Stdlib.snapshot.entries
  let defs := objs.filterMap fun (id, o) => match o with
    | .defn d => some [code id, code (showTerm (canonOf "" (tvLetters d.params) d.ty))]
    | _ => none
  let tys := objs.filterMap fun (id, o) => match o with
    | .type d =>
      let tvs := tvLetters d.arity
      some [code (if tvs.isEmpty then id else s!"{id}({", ".intercalate tvs})"),
            code (" | ".intercalate (d.ctors.map fun c => s!"{c.name}({", ".intercalate (c.fields.map fun t => showTerm (canonOf "" tvs t))})"))]
    | _ => none
  s!"{tys.length} types and {defs.length} definitions.\n\n" ++ table ["type", "constructors"] tys ++ "\n\n" ++ table ["definition", "type"] defs

def generators : List (String × String) := [
  ("grammar", secGrammar), ("types", secTypes), ("clauses", secClauses), ("body", secBody),
  ("refusals", secRefusals), ("command-names", secCommandNames), ("commands", secCommands),
  ("telemetry", secTelemetry), ("primitives", secPrimitives), ("std", secStd)]

/-! ## Marked sections -/

def openMark (n : String) : String := s!"<!-- generated:{n} -->"
def endMark : String := "<!-- end generated -->"

def lines (s : String) : List String := (s.splitOn "\n").map fun l => if l.endsWith "\r" then l.dropEnd 1 |>.toString else l

/-- Regenerate every marked section of a text: the new text, or the problems. -/
def regenerate (text : String) : String × List String := Id.run do
  let mut out : Array String := #[]
  let mut errs : List String := []
  let mut skipping := false
  for l in lines text do
    if skipping then
      if l.trimAscii.toString == endMark then skipping := false; out := out.push l
    else
      out := out.push l
      let t := l.trimAscii.toString
      if t.startsWith "<!-- generated:" && t.endsWith " -->" then
        let name := (t.drop "<!-- generated:".length).dropEnd " -->".length |>.toString
        match generators.lookup name with
        | some body => out := out.push body; skipping := true
        | none => errs := errs ++ [s!"unknown generated section `{name}`"]
  if skipping then errs := errs ++ ["a generated section has no `<!-- end generated -->`"]
  return ("\n".intercalate out.toList, errs)

/-! ## Source consistency: the tables against the text they describe -/

/-- The strings that follow `before` in `text`, up to `after`. -/
def between (text before after : String) : List String :=
  (text.splitOn before).drop 1 |>.filterMap fun r => (r.splitOn after).head?.filter fun s => (r.splitOn after).length > 1 && !s.contains '\n'

def setDiff (a b : List String) : List String := a.filter (!b.contains ·)

def sameSet (what : String) (inSource inTable : List String) : List String :=
  (setDiff inSource inTable |>.eraseDups |>.map fun x => s!"{what}: `{x}` is in the source but not in its table") ++
  (setDiff inTable inSource |>.eraseDups |>.map fun x => s!"{what}: `{x}` is in its table but not in the source")

def readLines (p : String) : IO (List String) := do
  return lines (← IO.FS.readFile p)

def sourceChecks : IO (List String) := do
  let main ← IO.FS.readFile "NoemaShell/LangMain.lean"
  let elabSrc ← IO.FS.readFile "Noema/Lang/Elab.lean"
  let file ← IO.FS.readFile "Noema/Lang/File.lean"
  let c ← IO.FS.readFile "ffi/noema_telemetry.c"
  let mut errs : List String := []
  -- commands: the dispatcher's `| "name" => ...` arms; flags: the argument parser's `| "--flag" :: ...` arms
  let disp := (lines main).filterMap fun l =>
    if l.startsWith "      | \"" && l.contains '=' then (between l "| \"" "\" =>").head? else none
  errs := errs ++ sameSet "noema-lang commands" disp (LangCli.commands.map (·.name)).eraseDups
  let fl := (lines main).filterMap fun l =>
    if l.startsWith "  | \"--" then (between l "| \"" "\" ::").head? else none
  errs := errs ++ sameSet "noema-lang flags" fl (LangCli.flags.map (·.flag))
  -- body forms: the functors `elabE` matches
  let body := ((elabSrc.splitOn "def elabE").getD 1 "").splitOn "\ndef " |>.head!
  let fs := (between body ".app _ \"" "\"").filter (!·.startsWith "$")
  errs := errs ++ sameSet "body forms" fs (bodyForms.map (·.functor))
  -- clause forms: every declarator and the two plain clauses
  errs := errs ++ sameSet "clause heads" (declarators ++ ["evidence", "object"]) (clauseForms.map (·.head)).eraseDups
  for h in ["evidence", "object"] do
    if !file.contains s!".app p \"{h}\"" then errs := errs ++ [s!"clause heads: `{h}` is not matched in File.lean"]
  -- library type sugar
  for (n, k) in [("map", 2), ("set", 1), ("option", 1), ("tuple", 2), ("ordering", 0)] do
    let p : Pos := {}
    if (stdTySugar? (.app p n ((List.range k).map fun _ => .atom p "int"))).isNone then
      errs := errs ++ [s!"types: the sugar `{n}` is not read by `stdTySugar?`"]
  -- refusal codes: every `lang.code:` message of the language sources
  let mut codes : List String := []
  for f in ["Noema/Lang/Class.lean", "Noema/Lang/Elab.lean", "Noema/Lang/File.lean", "Noema/Lang/Gate.lean", "Noema/Lang/Surface.lean",
            "Noema/Lang/Store.lean", "Noema/Lang/Entity.lean", "Noema/Lang/Term.lean", "Noema/Lang/Derive.lean", "NoemaShell/LangMain.lean"] do
    let t ← IO.FS.readFile f
    codes := codes ++ ((between t "lang." ":").filter (fun s => !s.isEmpty && s.all fun ch => ch.isLower || ch == '_')).map ("lang." ++ ·)
  errs := errs ++ sameSet "refusal codes" codes (refusalCodes.map (·.1))
  -- telemetry: the record kinds the C writer emits, and its schema version
  let kinds := (between c "{\\\"k\\\":\\\"" "\\\"")
  errs := errs ++ sameSet "telemetry record kinds" kinds ((TelSchema.records.map (·.kind)).eraseDups.filter (!·.isEmpty))
  if !c.contains s!"\\\"version\\\":{TelSchema.version}," then errs := errs ++ ["telemetry: the schema version in the C writer is not the table's"]
  return errs

/-! ## Files, the card and the examples -/

def mdFiles : IO (List String) := do
  let fs ← System.FilePath.walkDir "docs"
  let md := (fs.toList.map (·.toString)).filter (·.endsWith ".md") |>.map (·.replace "\\" "/")
  return "AGENTS.md" :: (md.toArray.qsort (· < ·)).toList

def wordCount (s : String) : Nat := (s.split Char.isWhitespace).filter (!·.isEmpty) |>.length

structure Example where
  doc : String
  index : Nat
  /-- `ok`, or `refused CODE`. -/
  expect : String
  text : String

/-- The examples of a document: a fence ```noema is a file; ```noema+ continues the file before it; ```noema-refused CODE is a
file that must be refused with CODE. -/
def examplesOf (doc text : String) : List Example := Id.run do
  let mut out : Array Example := #[]
  let mut cur : Option (String × Array String) := none
  for l in lines text do
    match cur with
    | none =>
      if l.startsWith "```noema" then cur := some ((l.drop 3).toString.trimAscii.toString, #[])
    | some (info, ls) =>
      if l.startsWith "```" then
        let body := "\n".intercalate ls.toList ++ "\n"
        if info == "noema+" && !out.isEmpty then
          out := out.modify (out.size - 1) fun e => { e with text := e.text ++ body }
        else
          let expect := if info == "noema" || info == "noema+" then "ok" else ((info.drop "noema-".length).toString.trimAscii.toString)
          out := out.push { doc, index := out.size + 1, expect, text := body }
        cur := none
      else cur := some (info, ls.push l)
  return out.toList

/-- `noema-lang <command> ...` lines in fenced blocks name only known commands and flags. -/
def commandLines (doc text : String) : List String := Id.run do
  let mut errs : List String := []
  let mut inFence := false
  for l in lines text do
    if l.startsWith "```" then inFence := !inFence
    else if inFence && l.trimAscii.toString.startsWith "noema-lang " then
      let ws := (l.splitOn " ").filter (!·.isEmpty) |>.map fun w => w.trimAscii.toString
      match ws with
      | _ :: cmd :: rest =>
        if !(LangCli.commands.any (·.name == cmd)) then errs := errs ++ [s!"{doc}: `noema-lang {cmd}` is not a command"]
        for w in rest do
          let w := (w.replace "[" "").replace "]" ""
          if w.startsWith "--" && w != "--" && !(LangCli.flags.any (·.flag == w)) then errs := errs ++ [s!"{doc}: `{w}` is not a noema-lang flag"]
      | _ => pure ()
  return errs

def runExample (exe : String) (e : Example) : IO (Option String) := do
  let stem := (e.doc.replace "/" "-").replace ".md" ""
  let path := s!"out/docs-check/{stem}-{e.index}.nl"
  IO.FS.createDirAll "out/docs-check"
  IO.FS.writeFile path e.text
  let r ← IO.Process.output { cmd := exe, args := #["check", "--in", path] }
  if e.expect == "ok" then
    if r.exitCode == 0 then return none
    else return some s!"{e.doc} example {e.index}: noema-lang check failed: {r.stderr.trimAscii}"
  else
    let code := e.expect.drop "refused ".length |>.toString
    if r.exitCode != 0 && (r.stderr.contains code) then return none
    else return some s!"{e.doc} example {e.index}: expected a refusal with `{code}`, got exit {r.exitCode}: {r.stderr.trimAscii}"

def cardPath : String := "docs/noema-lang.md"
def cardBudget : Nat := 1000

def run (write : Bool) : IO UInt32 := do
  let mut errs : List String := []
  let mut sections := 0
  let mut examples : List Example := []
  for f in ← mdFiles do
    let orig ← IO.FS.readFile f
    let (new, es) := regenerate orig
    errs := errs ++ es.map fun e => s!"{f}: {e}"
    let normOrig := "\n".intercalate (lines orig)
    sections := sections + ((lines orig).filter fun l => l.trimAscii.toString.startsWith "<!-- generated:").length
    if new != normOrig then
      if write then
        let crlf := orig.contains '\r'
        IO.FS.writeFile f (if crlf then new.replace "\n" "\r\n" else new)
        IO.println s!"rewrote {f}"
      else errs := errs ++ [s!"{f}: a generated section differs from the code (run `noema-docs --write`)"]
    errs := errs ++ commandLines f orig
    examples := examples ++ examplesOf f orig
  errs := errs ++ (← sourceChecks)
  IO.println s!"{sections} generated sections checked"
  let card ← IO.FS.readFile cardPath
  let words := wordCount (if write then (regenerate card).1 else card)
  IO.println s!"{cardPath}: {words} words (limit {cardBudget})"
  if words > cardBudget then errs := errs ++ [s!"{cardPath}: {words} words, over the {cardBudget} limit"]
  let exe := (((← IO.appPath).parent.getD ".") / ("noema-lang" ++ (if System.Platform.isWindows then ".exe" else ""))).toString
  for e in examples do
    if let some m ← runExample exe e then errs := errs ++ [m]
  IO.println s!"{examples.length} examples checked with noema-lang check"
  for e in errs do IO.eprintln s!"FAIL: {e}"
  return if errs.isEmpty then 0 else 1

end NoemaShell.Docs

def main (args : List String) : IO UInt32 := NoemaShell.Telemetry.withSwitch args fun args => do
  match args with
  | [] => NoemaShell.Docs.run false
  | ["--write"] => NoemaShell.Docs.run true
  | _ => IO.eprintln "usage: noema-docs [--write]"; return 2
