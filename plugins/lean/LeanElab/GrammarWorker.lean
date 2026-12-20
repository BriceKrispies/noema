import LeanElab.Grammar

namespace LeanElab.Grammar
open Lean Noema NoemaShell Noema.Layer1

private structure Encoder where
  pos : Nat := 0
  skippedCRs : Nat := 0
  kinds : Array String := #[]
  byKind : Std.HashMap String Nat := {}
  items : Array Item := #[]

private abbrev EncodeM := StateT Encoder (Except String)

private def item (kind : String) (form : Form) (children := 0) (text := ByteArray.empty) : EncodeM Unit := do
  let s ← get
  let (code,s) := match s.byKind[kind]? with
    | some k => (k,s)
    | none => (s.kinds.size,{s with kinds := s.kinds.push kind, byKind := s.byKind.insert kind s.kinds.size})
  set {s with items := s.items.push ⟨code,form,children,text⟩}

private def isTrivia (b : ByteArray) : Bool := Id.run do
  if b.data.all (fun c => c == 32 || c == 9 || c == 10 || c == 13) then return true
  let some s := String.fromUTF8? b | return false
  let normal := s.crlfToLf
  let state := ParseImports.whitespace normal {}
  return state.error?.isNone && state.pos.byteIdx == normal.utf8ByteSize

private structure SourceText where
  raw : ByteArray
  normal : ByteArray
  -- Offsets of normalized LF characters that had two physical bytes.
  crlfs : Array Nat

private def physical (src : SourceText) (offset : Nat) : EncodeM Nat := do
  let mut n := (← get).skippedCRs
  while let some pos := src.crlfs[n]? do
    if pos ≥ offset then break
    n := n + 1
  modify fun s => {s with skippedCRs := n}
  return offset + n

private def leaf (src : SourceText) (info : SourceInfo) (kind spelling : String) : EncodeM Unit := do
  let .original _ start _ stop := info
    | item ("inserted " ++ kind ++ " " ++ spelling) .missing
  let pos := (← get).pos
  unless pos ≤ start.byteIdx && start.byteIdx ≤ stop.byteIdx && stop.byteIdx ≤ src.normal.size do
    throw s!"overlapping Lean token at {start.byteIdx}"
  unless src.normal.extract start.byteIdx stop.byteIdx == spelling.toUTF8 do throw s!"Lean {kind} spelling differs at {start.byteIdx}"
  let prev := pos + (← get).skippedCRs
  let rawStart ← physical src start.byteIdx
  let rawStop ← physical src stop.byteIdx
  if pos < start.byteIdx then
    let gap := src.raw.extract prev rawStart
    unless isTrivia gap do throw s!"unparsed Lean source before byte {start.byteIdx}"
    item "leading trivia" .branch 2
    modify fun s => {s with items := s.items.push ⟨0,.gap,0,gap⟩}
  item kind .token 0 (src.raw.extract rawStart rawStop)
  modify fun s => {s with pos := stop.byteIdx}

private partial def visit (src : SourceText) : Syntax → EncodeM Unit
  | .missing => item "missing" .missing
  | .atom i s => leaf src i "atom" s
  | .ident i raw _ _ => leaf src i "ident" raw.toString
  | .node _ k args => do
    -- Ambiguity nodes contain alternatives for the same bytes. Retain the
    -- parser's first complete tree, as in the compiler-backed semantic writer.
    let children := if k == choiceKind then args.extract 0 1 else args
    item k.toString .branch children.size
    for child in children do visit src child

/-! Recover declarative leading grammars without evaluating the project.
Only a literal first token, fixed grammar categories, and parsers already
installed in the trusted environment can be used. The body of a macro or
elaborator is parsed as ordinary source and is never executed. -/
private def part (s : Syntax) : Option ParserDescr := do
  if s.getKind == `Lean.Parser.Syntax.atom then
    let atom := (← s[0].isStrLit?).trimAscii.toString
    guard (!atom.isEmpty)
    return .symbol atom
  guard (s.getKind == `Lean.Parser.Syntax.cat && s[1].getArgs.isEmpty)
  let n := s[0].getId
  if (`Lean.Parser).isPrefixOf n then return .parser n
  if [`ident,`num,`str,`char].contains n then return .const n
  return .cat n 0

private def component (s : Syntax) : Option ParserDescr := do
  if s.getKind == `«stx_,*» then return .sepBy (← part s[0]) "," (.symbol ",") false
  if s.getKind == `«stx_,+» then return .sepBy1 (← part s[0]) "," (.symbol ",") false
  part s

private def extend (env : Environment) (cmd : Syntax) : IO Environment := do
  let standalone := cmd.getKind == `Lean.Parser.Command.syntax
  unless standalone || [`Lean.Parser.Command.macro,`Lean.Parser.Command.elab].contains cmd.getKind do
    return env
  -- Scoped declarations, attributes, precedence and custom priorities need
  -- scope/elaboration information that this reader does not possess.
  unless cmd[1].getArgs.isEmpty && cmd[2][0].isNone &&
      #[4,5,6].all (fun i => cmd[i].getArgs.isEmpty) do return env
  let cat := if standalone then cmd[9].getId else cmd[8][1].getId
  unless Parser.isParserCategory env cat do return env
  let some ds := cmd[7].getArgs.toList.mapM (fun a => component (if standalone then a else a[1]))
    | return env
  let .symbol head :: tail := ds | return env
  let kind := Name.str (`sourceGrammar ++ cat) head
  let state := Parser.parserExtension.getState env
  let mut p := Parser.symbol head
  for d in tail do
    let next ← Parser.compileParserDescr state.categories d {env,opts := {}}
    p := Parser.andthen p next
  let parser := Parser.node kind p
  discard <| IO.ofExcept (Parser.addParser state.categories cat kind true parser 1000)
  discard <| IO.ofExcept (Parser.addParserTokens state.tokens parser.info)
  let mut ext := Parser.addSyntaxNodeKind env kind
  for tk in parser.info.collectTokens [] do
    ext := Parser.parserExtension.addEntry ext (.token tk)
  return Parser.parserExtension.addEntry ext (.parser cat kind true parser 1000)

private def parse (env : Environment) (path source : String) (extensions : Bool) : IO (Syntax × Environment) := do
  let mut env := env
  let input := Parser.mkInputContext source path (normalizeLineEndings := false)
  let (header,state,msgs) ← Parser.parseHeader input
  if let some msg := msgs.toList.head? then throw (IO.userError (← msg.toString))
  let mut next := state
  let mut commands := #[]
  repeat
    let (cmd,st,errors) := Parser.parseCommand input {env,options := {}} next {}
    if let some msg := errors.toList.head? then throw (IO.userError (← msg.toString))
    if extensions then env ← extend env cmd
    commands := commands.push cmd
    next := st
    if Parser.isTerminalCommand cmd then break
  return (mkNode `Lean.Parser.Module.module #[header.raw,mkListNode commands], env)

def model (env : Environment) (path source : String) (extensions := false) : IO ValueDecl := do
  let normal := source.crlfToLf
  let (stx,_) ← parse env path normal extensions
  let bytes := source.toUTF8
  let mut offsets := #[]
  if bytes.size != normal.utf8ByteSize then
    for i in [:bytes.size] do
      if bytes[i]? == some 13 && bytes[i+1]? == some 10 then offsets := offsets.push (i - offsets.size)
  let (_,state) ← IO.ofExcept ((visit ⟨bytes,normal.toUTF8,offsets⟩ stx).run {})
  unless state.pos + state.skippedCRs == bytes.size do throw (IO.userError s!"Lean left source after byte {state.pos}")
  let tree : Tree := ⟨"lean",pin,1,state.kinds.size,0,bytes.size,state.items⟩
  return ⟨.adt modelId [],.con modelId 0 [SourceSeq.pack (state.kinds.map strD),bytesD (encode tree)]⟩

private def lakeEnvironment (cache : IO.Ref (Option Environment)) : IO Environment := do
  if let some env ← cache.get then return env
  unsafe enableInitializersExecution
  let mut env ← importModules #[{module := `Lean},{module := `Lake}] {} (loadExts := true)
  for extension in (← scopedEnvExtensionsRef.get) do
    env := extension.activateScoped env `Lake.DSL
  cache.set (some env)
  return env

private def importsOf (env : Environment) (seen : IO.Ref NameSet) (path src : String)
    (depth : Nat) : IO Environment := do
  match depth with
  | 0 => throw (IO.userError "source grammar import nesting exceeds the reader limit")
  | n+1 =>
    let mut env := env
    let (header,_,msgs) ← Parser.parseHeader (Parser.mkInputContext src path)
    if msgs.hasErrors then throw (IO.userError s!"invalid import header in {path}")
    for imp in Elab.HeaderSyntax.imports header do
      let mn := imp.module
      if (env.getModuleIdx? mn).isSome || (← seen.get).contains mn then continue
      seen.modify (·.insert mn)
      -- A quoted dot belongs to its component. The display name is only a label.
      let components ← mn.components.mapM fun part => do
        let .str .anonymous s := part | throw (IO.userError s!"invalid grammar module {mn}")
        pure (Noema.Json.J.str s)
      let out ← IO.getStdout
      out.putStrLn (Noema.Json.J.obj [("import",.str (Lean.Name.toStringWithSep "." true mn)),("components",.arr components)]).render
      out.flush
      let reply ← IO.ofExcept (Noema.Json.parse (← (← IO.getStdin).getLine))
      let .arr [.str name,.str text] := reply | throw (IO.userError s!"unresolved grammar import {mn}")
      env ← importsOf env seen name text n
      let (_,next) ← parse env name text.crlfToLf true
      env := next
    return env

private def answer (defaultEnv : Environment) (lake : IO.Ref (Option Environment))
    (request : String) : IO Noema.Json.J := do
  let .arr [.str path,.str src] ← IO.ofExcept (Noema.Json.parse request)
    | throw (IO.userError "invalid Lean parser request")
  -- Only installed grammars may be activated. Select Lake from parsed
  -- imports and scope declarations, independently of filename and layout.
  let input := Parser.mkInputContext src path
  let (header,state,msgs) ← Parser.parseHeader input
  if let some msg := msgs.toList.head? then throw (IO.userError (← msg.toString))
  let mut env := defaultEnv
  if (Elab.HeaderSyntax.imports header).any (fun i => i.module.getRoot == `Lake) then
    let mut next := state
    let mut opened := false
    let mut active := false
    repeat
      let (cmd,st,errors) := Parser.parseCommand input {env,options := {}} next {}
      if errors.hasErrors || Parser.isTerminalCommand cmd then break
      next := st
      let ids := match cmd with
        | `(command| open $nss:ident*) => nss
        | `(command| open scoped $nss:ident*) => nss
        | _ => #[]
      for id in ids do
        if id.getId == `Lake then opened := true
        if id.getId == `Lake.DSL || (opened && id.getId == `DSL) then
          active := true
          env ← lakeEnvironment lake
          break
      if active then break
  let (selected,v,extended) ← try
      pure (env,← model env path src,false)
    catch initial =>
      -- Retry only when the ordinary compiler grammar refused the source.
      try
        pure (env,← model env path src true,true)
      catch _ =>
        try
          let ext ← importsOf env (← IO.mkRef {}) path src 64
          pure (ext,← model ext path src true,true)
        catch e =>
          throw (IO.userError s!"{initial}; source grammar: {e}")
  let bytes ← IO.ofExcept (render v)
  unless bytes == src.toUTF8 do throw (IO.userError "Lean syntax writer differs from the Git source")
  let some output := String.fromUTF8? bytes | throw (IO.userError "invalid reconstructed UTF-8")
  unless (← model selected path output extended) == v do throw (IO.userError "Lean parser readback differs")
  return .obj [("tree",Api.encObject (.value v))]

def worker : IO UInt32 := do
  searchPathRef.set [((← findSysroot) / "lib" / "lean")]
  unsafe enableInitializersExecution
  let env ← importModules #[{module := `Lean}] {} (loadExts := true)
  let lake ← IO.mkRef none
  let input ← IO.getStdin
  let output ← IO.getStdout
  repeat
    let line ← input.getLine
    if line.isEmpty then break
    let r ← try answer env lake line catch e => pure (.obj [("error",.str e.toString)])
    output.putStrLn r.render
    output.flush
  return 0

end LeanElab.Grammar
