import NoemaShell.Telemetry
import Noema
/-!
# The command gate: demo, schema object checks and a differential test against C
(`lake exe noemagatetest` = `noema-gate-test`)

WG-6256.  Three parts.

1. **Demo.**  A small game-host schema (`draw`, `play`, `save`, `log`, `quit`) with a policy, and a
   table of commands with their expected decisions (default deny, scope constraints, traversal).
2. **The `cmdschema` object kind.**  Canonical encoding and JSON round trips, the checker accepts a
   well-formed schema and refuses duplicates.
3. **Differential test.**  Random schemas and policies (some deliberately sloppy: constraints naming
   a missing field or the wrong type, grants for unknown commands) and a large randomized command
   corpus per policy, biased towards the policy's constants and boundaries.  For each policy the
   generated C tables (`Noema.Gate.policyHeader`) are compiled with the fixed engine in `ffi/gate`
   using plain MinGW `gcc` (not the sandboxed pinned-gcc tool: the sandbox adds nothing to a test
   whose inputs are generated here), the C driver decides every command, and the decisions must be
   identical to `Noema.Gate.filter`, reason included.

Skips the C part (exit 0, says so) when no `gcc` is found.
-/
open Noema Noema.Gate

namespace GateTest

def report (ok : Bool) (name : String) (detail : String := "") : IO Bool := do
  IO.println s!"{if ok then "PASS" else "FAIL"}  {name}{if ok || detail.isEmpty then "" else "  -- " ++ detail}"
  pure ok

def tally (b : Bool) : Nat := if b then 0 else 1

/-! ## Demo -/

def fld (n : String) (t : FieldTy) : CmdField := ⟨n, t⟩

def demoSchema : CmdSchemaDecl :=
  ⟨[⟨"draw", [fld "sprite" .path, fld "x" .int, fld "y" .int]⟩,
    ⟨"play", [fld "sound" .path, fld "vol" .int]⟩,
    ⟨"save", [fld "slot" .str, fld "file" .path]⟩,
    ⟨"log", [fld "msg" .str]⟩,
    ⟨"open", [fld "file" .str]⟩,
    ⟨"quit", []⟩]⟩

def demoPolicy : Policy :=
  ⟨demoSchema,
   [⟨"draw", [⟨"sprite", .pathUnder ["assets"]⟩, ⟨"x", .intRange 0 4096⟩, ⟨"y", .intRange 0 4096⟩]⟩,
    ⟨"play", [⟨"sound", .pathUnder ["assets/audio"]⟩, ⟨"vol", .intRange 0 100⟩]⟩,
    ⟨"save", [⟨"slot", .strIn ["slot1", "slot2", "slot3"]⟩, ⟨"file", .pathUnder ["saves"]⟩]⟩,
    ⟨"log", [⟨"msg", .strMaxLen 200⟩]⟩,
    -- native paths (WG-6426): the valley's three roots, one of them UNC
    ⟨"open", [⟨"file", .nativeUnder ["C:/dev/world", "d:\\shaders", "//srv/share/out"]⟩]⟩]⟩

/-- The native-path cases (WG-6426): accepted under a root, and the refusals. -/
def nativeCases : List (String × Command × Decision) :=
  let o (s : String) : Command := ⟨"open", [.str s]⟩
  [("native: a file under a root", o "C:/dev/world/a.bin", .allow),
   ("native: backslashes and an upper-case drive", o "C:\\dev\\world\\sub\\a.bin", .allow),
   ("native: the drive letter's case is folded", o "c:/dev/world/a.bin", .allow),
   ("native: a root spelled with backslashes", o "D:/shaders/x.spv", .allow),
   ("native: the UNC root admits UNC", o "\\\\srv\\share\\out\\f.png", .allow),
   ("native: no file system access outside the roots", o "C:/dev/other/a.bin", .deny .notGranted),
   ("native: a sibling sharing the root's text prefix", o "C:/dev/world2/a.bin", .deny .notGranted),
   ("native: the root itself is not a file under it", o "C:/dev", .deny .notGranted),
   ("native: another drive", o "E:/dev/world/a.bin", .deny .notGranted),
   ("native: a drive root never admits UNC and the reverse", o "\\\\srv\\share\\dev\\world\\a", .deny .notGranted),
   ("native: a UNC server not granted", o "//other/share/out/f", .deny .notGranted),
   ("native: a .. escape", o "C:/dev/world/../other/a", .deny .notGranted),
   ("native: a . component", o "C:/dev/world/./a", .deny .notGranted),
   ("native: an alternate data stream", o "C:/dev/world/a.bin:stream", .deny .notGranted),
   ("native: a stream of the data type", o "C:/dev/world/a.bin::$DATA", .deny .notGranted),
   ("native: a device name", o "C:/dev/world/NUL", .deny .notGranted),
   ("native: a device name with an extension", o "C:/dev/world/com1.txt", .deny .notGranted),
   ("native: the device namespace", o "\\\\.\\C:\\dev\\world\\a", .deny .notGranted),
   ("native: the extended-length namespace", o "\\\\?\\C:\\dev\\world\\a", .deny .notGranted),
   ("native: a device pipe", o "\\\\.\\pipe\\x", .deny .notGranted),
   ("native: a relative path", o "dev/world/a.bin", .deny .notGranted),
   ("native: a drive-relative path", o "C:dev/world/a.bin", .deny .notGranted),
   ("native: a rooted path without a drive", o "/dev/world/a.bin", .deny .notGranted),
   ("native: the bare drive root", o "C:/", .deny .notGranted),
   ("native: a doubled separator", o "C:/dev//world/a", .deny .notGranted),
   ("native: a trailing separator", o "C:/dev/world/", .deny .notGranted),
   ("native: a trailing dot", o "C:/dev/world/a.", .deny .notGranted),
   ("native: a wildcard", o "C:/dev/world/*", .deny .notGranted),
   ("native: a UNC path without a share", o "//srv", .deny .notGranted),
   ("native: an empty path", o "", .deny .notGranted),
   ("native: a non-ASCII drive", o "é:/dev/world/a", .deny .notGranted),
   ("native: a case difference below the drive is a different path", o "C:/Dev/World/a", .deny .notGranted)]

def demoCases : List (String × Command × Decision) :=
  [("draw a sprite in bounds", ⟨"draw", [.path "assets/hero.png", .int 10, .int 20]⟩, .allow),
   ("draw outside the screen", ⟨"draw", [.path "assets/hero.png", .int 5000, .int 20]⟩, .deny .notGranted),
   ("draw a sprite outside assets", ⟨"draw", [.path "saves/slot1.sav", .int 1, .int 1]⟩, .deny .notGranted),
   ("path traversal out of assets", ⟨"draw", [.path "assets/../secrets", .int 1, .int 1]⟩, .deny .illTyped),
   ("sibling directory sharing a prefix", ⟨"draw", [.path "assets2/x.png", .int 1, .int 1]⟩, .deny .notGranted),
   ("absolute path", ⟨"draw", [.path "/etc/passwd", .int 1, .int 1]⟩, .deny .illTyped),
   ("drive letter", ⟨"save", [.str "slot1", .path "C:/x"]⟩, .deny .illTyped),
   ("reserved device name", ⟨"save", [.str "slot1", .path "saves/nul.txt"]⟩, .deny .illTyped),
   ("save to a granted slot", ⟨"save", [.str "slot2", .path "saves/a.sav"]⟩, .allow),
   ("save to an unlisted slot", ⟨"save", [.str "slot9", .path "saves/a.sav"]⟩, .deny .notGranted),
   ("play audio", ⟨"play", [.path "assets/audio/a.ogg", .int 100]⟩, .allow),
   ("play too loud", ⟨"play", [.path "assets/audio/a.ogg", .int 101]⟩, .deny .notGranted),
   ("a string where an int belongs", ⟨"play", [.path "assets/audio/a.ogg", .str "100"]⟩, .deny .illTyped),
   ("integer beyond 64 bits", ⟨"play", [.path "assets/audio/a.ogg", .int 18446744073709551616]⟩, .deny .illTyped),
   ("missing argument", ⟨"play", [.path "assets/audio/a.ogg"]⟩, .deny .illTyped),
   ("log within the length bound", ⟨"log", [.str "hello"]⟩, .allow),
   ("log over the length bound", ⟨"log", [.str (String.ofList (List.replicate 201 'a'))]⟩, .deny .notGranted),
   ("a command in the schema without a grant", ⟨"quit", []⟩, .deny .notGranted),
   ("a command outside the schema", ⟨"format_disk", []⟩, .deny .unknownCommand)] ++ nativeCases

def runDemo : IO Nat := do
  IO.println "-- demo: game-host schema --"
  let mut bad := 0
  for (name, c, want) in demoCases do
    let got := filter demoPolicy c
    IO.println s!"   {c.name}  =>  {repr got}"
    bad := bad + tally (← report (got == want) s!"demo: {name}" s!"got {repr got}, want {repr want}")
  bad := bad + tally (← report ((demoCases.all fun (_, c, _) => filter ⟨demoSchema, []⟩ c != .allow))
    "demo: the same schema with no grants allows nothing")
  pure bad

/-! ## The object kind -/

def objectChecks : IO Nat := do
  let o : SemObject := .cmdschema demoSchema
  let mut bad := 0
  bad := bad + tally (← report ((Noema.Canon.decObject (Noema.Canon.encObject o)).map (·.1) == some o) "cmdschema: canonical round trip")
  bad := bad + tally (← report (match Noema.Api.decObject (Noema.Api.encObject o) with | .ok o' => o' == o | .error _ => false)
    "cmdschema: JSON round trip")
  bad := bad + tally (← report (o.kind == "cmdschema") "cmdschema: kind name")
  bad := bad + tally (← report (match CmdSchemaDecl.wf demoSchema with | .ok () => true | _ => false) "cmdschema: demo schema is well formed")
  let dupCmd : CmdSchemaDecl := ⟨[⟨"a", []⟩, ⟨"a", []⟩]⟩
  let dupFld : CmdSchemaDecl := ⟨[⟨"a", [fld "x" .int, fld "x" .str]⟩]⟩
  let emptyName : CmdSchemaDecl := ⟨[⟨"", []⟩]⟩
  bad := bad + tally (← report (match CmdSchemaDecl.wf dupCmd with | .error _ => true | _ => false) "cmdschema: repeated command name refused")
  bad := bad + tally (← report (match CmdSchemaDecl.wf dupFld with | .error _ => true | _ => false) "cmdschema: repeated field name refused")
  bad := bad + tally (← report (match CmdSchemaDecl.wf emptyName with | .error _ => true | _ => false) "cmdschema: empty name refused")
  pure bad

/-! ## Randomness -/

abbrev R := StateM UInt64

def next : R UInt64 := fun s =>
  let s := s ^^^ (s <<< 13)
  let s := s ^^^ (s >>> 7)
  let s := s ^^^ (s <<< 17)
  (s * 2685821657736338717, s)

def below (n : Nat) : R Nat := do
  let x ← next
  pure (if n = 0 then 0 else (x >>> 11).toNat % n)

def pick {α : Type} [Inhabited α] (l : List α) : R α := do
  let i ← below l.length
  pure (l.getD i default)

def chance (pct : Nat) : R Bool := do pure ((← below 100) < pct)

def cmdNames : List String := ["draw", "play", "save", "load", "log", "spawn", "net", "exit"]
def fieldNames : List String := ["a", "b", "c", "d", "e"]
def roots : List String := ["assets", "assets/audio", "saves", "a/b/c", "x.y", "data-1/sub_dir", "z"]
def nasty : List String :=
  ["", "/", "/abs", "a/", "a//b", "a/./b", "a/../b", "..", ".", "assets/..", "assets/../saves", "C:/x", "a\\b",
   "con", "assets/NUL", "assets/Com1.txt", "assets/lpt9", "assets/com0", "assets/aux.", "assets/x.", "assets/.hidden",
   "assets/a b", "assets/é", "assets/a\x00b", "assets2", "assetsx/y", "assets/audio2/x", "Assets/x", "ASSETS/x",
   "a/b/c/d", "a/b", "saves/", "saves/..", "saves/a.sav", "z/z/z", "hello", "slot1", "slot2",
   "C:/dev/world/a.bin", "c:\\dev\\world\\a", "C:/dev/world/../x", "C:/dev/world/a:s", "C:/dev/world/nul",
   "\\\\.\\C:\\dev", "\\\\?\\C:\\dev", "\\\\srv\\share\\out\\f", "//srv/share", "C:", "C:/", "C:x", "D:/shaders/a.spv",
   "d:/shaders//a", "C:/dev/world/a.", "é:/x/y"]
/-- Native roots for random policies (WG-6426). -/
def nativeRoots : List String :=
  ["C:/dev/world", "d:\\shaders", "//srv/share/out", "C:/dev", "e:/a/b/c", "C:/", "rel/x", "C:/dev/world/..", "C:/NUL"]

def randomChars (n : Nat) : R String := do
  let mut cs : List Char := []
  for _ in [0:n] do
    let k ← below 6
    let c ← match k with
      | 0 => pure (Char.ofNat (97 + (← below 26)))
      | 1 => pure (Char.ofNat (48 + (← below 10)))
      | 2 => pick ['/', '.', '-', '_', ':', ' ', '\\', '*']
      | 3 => pick ['é', '☃', 'Z']
      | 4 => pure (Char.ofNat (← below 32))
      | _ => pure (Char.ofNat (65 + (← below 26)))
    cs := c :: cs
  pure (String.ofList cs)

def randomStr : R String := do
  let k ← below 10
  if k = 0 then pure (String.ofList (List.replicate 5000 'p'))
  else if k < 3 then pick nasty
  else randomChars (← below 12)

def randomPathLike : R String := do
  let k ← below 10
  if k < 4 then
    let r ← pick roots
    let sfx ← pick ["", "/f.txt", "/g/h", "x", "/../y", "//z", "/a.", "/CON", "/ok-1_2.bin"]
    pure (r ++ sfx)
  else if k < 6 then pick nasty
  else if k < 8 then
    let n ← below 4
    let mut parts : List String := []
    for _ in [0:n + 1] do parts := (← randomChars (← below 5)) :: parts
    pure ("/".intercalate parts)
  else randomStr

/-! ## Random policies -/

def randomSchema : R CmdSchemaDecl := do
  let nc ← below 5
  let names ← (List.range (nc + 2)).mapM fun i => do
    let n ← pick cmdNames
    pure (n, i)
  let uniq := (names.map (·.1)).eraseDups
  let cmds ← uniq.mapM fun n => do
    let nf ← below 5
    let fs ← (List.range nf).mapM fun i => do
      let t ← pick [FieldTy.int, .str, .path]
      pure (CmdField.mk (fieldNames.getD i "f") t)
    pure (CmdDecl.mk n fs)
  pure ⟨cmds⟩

def randInt : R Int := do
  match (← below 6) with
  | 0 => pure 0
  | 1 => pick [(-9223372036854775808 : Int), 9223372036854775807, 9223372036854775808, -9223372036854775809,
               18446744073709551616, -1, 1, 255, 256, 4096, 100, 101]
  | 2 => do let n ← below 2000; pure ((n : Int) - 1000)
  | 3 => do let n ← below 1000000; pure ((n : Int) - 500000)
  | 4 => pick [(5 : Int), 10, -10, 50]
  | _ => do let n ← below 300; pure (n : Int)

def randomCons (d : CmdDecl) : R Constraint := do
  -- usually a real field with the right constraint type; sometimes a missing field or the wrong type
  let sloppy ← chance 12
  let nofield ← chance 6
  let fi ← below d.fields.length
  let f := if d.fields.isEmpty || nofield then "nofield" else (d.fields.getD fi default).name
  let ty := (d.fields.find? (·.name == f)).map (·.ty)
  let kind ← if sloppy then below 4 else
    pure (match ty with | some FieldTy.int => 0 | some FieldTy.str => 1 | some FieldTy.path => 3 | none => 0)
  match kind with
  | 0 =>
    let a ← randInt; let b ← randInt
    let lo := if a ≤ b then a else b
    let hi := if a ≤ b then b else a
    let lo := max lo (-9223372036854775808); let hi := min hi 9223372036854775807
    pure ⟨f, .intRange lo hi⟩
  | 1 =>
    if ← chance 35 then
      let n ← below 3
      pure ⟨f, .nativeUnder (← (List.range n).mapM fun _ => pick nativeRoots)⟩
    else
      let n ← below 5
      pure ⟨f, .strIn (← (List.range n).mapM fun _ => randomStr)⟩
  | 2 => pure ⟨f, .strMaxLen (← pick [0, 1, 5, 12, 200, 4096])⟩
  | _ =>
    let n ← below 3
    pure ⟨f, .pathUnder (← (List.range n).mapM fun _ => pick roots)⟩

def randomPolicy : R Policy := do
  let s ← randomSchema
  let ng ← below 9
  let gs ← (List.range ng).mapM fun _ => do
    let c ← if (← chance 8) then pick cmdNames else do
      pure ((s.commands.getD (← below s.commands.length) default).name)
    let d := (s.find? c).getD default
    let nk ← below 4
    let ks ← (List.range nk).mapM fun _ => randomCons d
    pure (Grant.mk c ks)
  pure ⟨s, gs⟩

/-! ## Random commands -/

def constants (p : Policy) : List Int × List String :=
  let ks := p.grants.flatMap (·.cons)
  let ints := ks.flatMap fun k => match k.c with
    | .intRange lo hi => [lo, hi, lo - 1, hi + 1] | _ => []
  let strs := ks.flatMap fun k => match k.c with
    | .strIn xs => xs ++ xs.map (· ++ "x")
    | .pathUnder rs => rs ++ rs.map (· ++ "/f") ++ rs.map (· ++ "x") ++ rs.map (· ++ "/../f")
    | .nativeUnder rs => rs ++ rs.map (· ++ "/f") ++ rs.map (· ++ "x") ++ rs.map (· ++ "/../f") ++ rs.map (· ++ ":s") ++ rs.map (· ++ "/NUL")
    | _ => []
  (ints, strs)

def randomVal (ty : FieldTy) (ints : List Int) (strs : List String) : R Val := do
  let useConst ← chance 55
  match ty with
  | .int =>
    if useConst && !ints.isEmpty then pure (.int (← pick ints)) else pure (.int (← randInt))
  | .str =>
    if useConst && !strs.isEmpty then pure (.str (← pick strs))
    else if ← chance 20 then pure (.str (String.ofList (List.replicate (← pick [0, 1, 4, 5, 12, 13, 199, 200, 201, 4096, 4097]) 'q')))
    else pure (.str (← randomStr))
  | .path =>
    if useConst && !strs.isEmpty then pure (.path (← pick strs)) else pure (.path (← randomPathLike))

def anyTy : R FieldTy := pick [FieldTy.int, .str, .path]

def randomCommand (p : Policy) (ints : List Int) (strs : List String) : R Command := do
  if p.schema.commands.isEmpty || (← chance 5) then
    let n ← pick (cmdNames ++ ["", "Draw", "draw "])
    let k ← below 3
    pure ⟨n, ← (List.range k).mapM fun _ => do randomVal (← anyTy) ints strs⟩
  else
    let d := p.schema.commands.getD (← below p.schema.commands.length) default
    let name := if ← chance 2 then d.name ++ "x" else d.name
    let mut args : List Val ← d.fields.mapM fun f => do
      if ← chance 8 then randomVal (← anyTy) ints strs else randomVal f.ty ints strs
    if ← chance 6 then args := args ++ [← randomVal (← anyTy) ints strs]
    else if ← chance 6 then args := args.take (args.length - 1)
    pure ⟨name, args⟩

/-! ## Differential test -/

def findGcc : IO (Option String) := do
  let m := "C:/ProgramData/mingw64/mingw64/bin/gcc.exe"
  if ← System.FilePath.pathExists m then return some m
  try
    let o ← IO.Process.output { cmd := "gcc", args := #["--version"] }
    return if o.exitCode == 0 then some "gcc" else none
  catch _ => return none

def decodeCode (d : Decision) : String := toString d.code

def differential (gcc : String) (dir : String) (nPolicies nCmds minTotal minClass : Nat) : IO Nat := do
  IO.FS.createDirAll dir
  let mut bad := 0
  let mut seed : UInt64 := 0x9E3779B97F4A7C15
  let mut total := 0
  let mut counts : Array Nat := #[0, 0, 0, 0]
  -- policy 0 is the demo policy; the rest are random
  for pi in [0:nPolicies] do
    let (pol, s1) := if pi = 0 then (demoPolicy, seed) else (randomPolicy.run seed)
    seed := s1 + pi.toUInt64 * 7919
    let (ints, strs) := constants pol
    let mut cmds : List Command := if pi = 0 then demoCases.map (·.2.1) else []
    let (more, s2) := (do
      let mut acc : List Command := []
      for _ in [0:nCmds] do acc := (← randomCommand pol ints strs) :: acc
      pure acc : R (List Command)).run seed
    seed := s2
    cmds := cmds ++ more
    match policyHeader pol with
    | .error e =>
      bad := bad + tally (← report false s!"differential: policy {pi} header" e)
    | .ok hdr =>
      let sub := s!"{dir}/p{pi}"
      IO.FS.createDirAll sub
      IO.FS.writeFile s!"{sub}/gate_policy.h" hdr
      IO.FS.writeFile s!"{sub}/corpus.txt" (String.join (cmds.map fun c => cmdLine c ++ "\n"))
      let cc ← IO.Process.output { cmd := gcc, args := #["-O2", "-Wall", "-Wextra", "-Werror", "-std=c11", "-I", sub, "-I", "ffi/gate",
        "ffi/gate/gate.c", "ffi/gate/gate_main.c", "-o", s!"{sub}/gate_main.exe"] }
      if cc.exitCode != 0 then
        bad := bad + tally (← report false s!"differential: policy {pi} compiles" cc.stderr)
      else
        let exe := ((← IO.currentDir) / sub / "gate_main.exe").toString
        let run ← IO.Process.output { cmd := exe, args := #[s!"{sub}/corpus.txt"] }
        let got := ((run.stdout.splitOn "\n").map (·.trimAscii.toString)).filter (· != "")
        let want := cmds.map fun c => decodeCode (filter pol c)
        let mism := (got.zip want).zipIdx.filter (fun ((g, w), _) => g != w)
        for d in want do
          match d.toNat? with
          | some k => if k < 4 then counts := counts.modify k (· + 1)
          | none => pure ()
        total := total + cmds.length
        let ok := run.exitCode == 0 && got.length == want.length && mism.isEmpty
        let detail := match mism with
          | (((g, w), i)) :: _ => s!"command {i}: C says {g}, Lean says {w}: {String.ofList ((reprStr (cmds.getD i default)).toList.take 300)}"
          | [] => s!"exit {run.exitCode}, {got.length} vs {want.length} lines"
        bad := bad + tally (← report ok s!"differential: policy {pi} ({pol.schema.commands.length} commands, {pol.grants.length} grants, {cmds.length} commands tried)" detail)
  IO.println s!"   {total} commands decided by both; Lean decisions: allow {counts.getD 0 0}, unknown {counts.getD 1 0}, illTyped {counts.getD 2 0}, notGranted {counts.getD 3 0}"
  bad := bad + tally (← report (total ≥ minTotal) s!"differential: corpus of at least {minTotal} commands" s!"{total}")
  bad := bad + tally (← report (counts.all (· ≥ minClass)) s!"differential: every decision class is well represented (>= {minClass} each)" s!"{counts}")
  pure bad

/-- The one run (WG-6324): the demo, the object checks, and a sample of the randomized differential test
against C: 2 policies (the demo policy and 1 random one) of 2000 commands each, each policy one gcc
compile (WG-6888: was 4 policies of 1000; the command total and bars are unchanged). -/
def main (args : List String) : IO UInt32 := do
  let _ := args
  let mut bad := 0
  bad := bad + (← runDemo)
  bad := bad + (← objectChecks)
  match ← findGcc with
  | none => IO.println "SKIP  no gcc found: C differential test not run"
  | some gcc =>
    IO.println s!"-- differential test against C ({gcc}) --"
    bad := bad + (← differential gcc "out/gatetest" 2 2000 3000 100)
  IO.println (if bad = 0 then "ALL PASS" else s!"{bad} FAILED")
  pure (if bad = 0 then 0 else 1)

end GateTest

def main (args : List String) : IO UInt32 := NoemaShell.Telemetry.withSwitch args fun args => GateTest.main args
