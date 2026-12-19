import Lean
/-!
# Batch Lean checker (`noema-lean-batch`), WG-6266

`noema-lean-batch FILE...` checks several generated obligation files (`Noema.Evidence.render`) in one
process.  Importing `Lean` and `Noema` costs about two seconds, so a batch pays it once: the header of
the first file is imported once, and each file is then elaborated on its own from that same imported
`Environment` value.  An `Environment` is persistent: whatever a file declares, whatever macro, syntax,
instance or attribute it adds, lives only in the environment that file's elaboration returns and is
dropped with it.  The next file starts from the imported environment again, exactly as a fresh `lean`
process would.

Every file must begin with the same `import` header as the first (the generated files all do); one that
does not is reported as an error for that file alone.

Output, per file, on stdout: a frame `NOEMA-BATCH <index> <exit code> <byte length>` followed by a line
break, that many bytes of what `lean FILE` would have printed (the messages in the format of `lean`, then
anything the file's commands printed), and a line break.  The exit code is 1 when a message is an error,
else 0 (as `lean`).  The caller pairs frames with files by index.

All files of one batch run in one process, so they must come from one trust domain: a file that escapes
the token filter could read the process and the other files.  The sandbox around the process is
unchanged.
-/
open Lean Elab

/-- `lean`'s own rendering of a message log. -/
def renderMessages (msgs : MessageLog) : IO String := do
  let mut out := ""
  for m in msgs.toList do
    out := out ++ (← m.toString (includeEndPos := false))
  pure out

def checkOne (env : Environment) (header : String) (file input : String) : IO (UInt32 × String) := do
  let inputCtx := Parser.mkInputContext input file
  let (hdr, parserState, msgs) ← Parser.parseHeader inputCtx
  let (imports, _) := Elab.headerToImports hdr |> fun is => (is, ())
  if toString imports != header then
    return (1, s!"{file}:1:0: error: the file's imports differ from the batch's\n")
  let opts : Options := {}
  let cmdState := Command.mkState (env.setMainModule `_stdin) msgs opts
  let (captured, s) ← IO.FS.withIsolatedStreams (isolateStderr := true) do
    IO.processCommands inputCtx parserState cmdState
  let text ← renderMessages s.commandState.messages
  pure ((if s.commandState.messages.hasErrors then 1 else 0), text ++ captured)

unsafe def main (files : List String) : IO UInt32 := do
  enableInitializersExecution
  searchPathRef.set (← addSearchPathFromEnv {})
  let some first := files.head? | return 0
  let input ← IO.FS.readFile first
  let inputCtx := Parser.mkInputContext input first
  let (hdr, _, msgs) ← Parser.parseHeader inputCtx
  let header := toString (Elab.headerToImports hdr)
  let (env, msgs) ← Elab.processHeader hdr {} msgs inputCtx (trustLevel := 0) (leakEnv := false)
  if msgs.hasErrors then
    IO.print (← renderMessages msgs)
    return 1
  let out ← IO.getStdout
  let mut i := 0
  for f in files do
    -- Check the first body against the exact input used for its imports.
    -- checkOne still parses and checks the header for every file.
    let source ← if i == 0 then pure input else IO.FS.readFile f
    let (code, text) ← checkOne env header f source
    out.putStr s!"NOEMA-BATCH {i} {code} {text.utf8ByteSize}\n{text}\n"
    out.flush
    i := i + 1
  return 0
