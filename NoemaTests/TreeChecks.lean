import Noema
import NoemaShell.Toolchain
import NoemaShell.ToolRun
import NoemaShell.ExecMethods
import NoemaShell.Rpc
/-!
# Toolchain trees (WG-6575): the checks `noema-tool-test` runs

* a tool object with a tree manifest round-trips through both codecs, and `wf` refuses a tree whose binary
  is not in it, an unsorted one, and one whose binary hash differs from the tool's;
* staging copies and verifies every file once, keyed by the manifest hash, and reuses the copy on a later
  call; a changed, a missing and an extra file are each refused by name, and only `restage` repairs them;
* a source file whose bytes differ from the manifest is refused by name and nothing is put in place;
* the binary runs in place from the staged tree inside the AppContainer: it reads the tree, cannot write to
  it, and writes to its work directory.  (The tree is a small one: a copy of `cmd.exe`.)
-/
open Noema Noema.Json Noema.Api NoemaShell

namespace TreeChecks

def has (s sub : String) : Bool := (s.splitOn sub).length > 1

def report (ok : Bool) (name : String) (detail : String := "") : IO Nat := do
  IO.println s!"{if ok then "PASS" else "FAIL"}  {name}{if ok || detail.isEmpty then "" else "  -- " ++ detail}"
  pure (if ok then 0 else 1)

def mismatchOn (file : String) : Except Tool.Refusal α → Bool
  | .error (.treeMismatch f _) => f == file
  | _ => false

def sourceOn (file : String) : Except Tool.Refusal α → Bool
  | .error (.treeSource f _) => f == file
  | _ => false

/-- `Toolchain.ensure`, as an `Except` on the directory. -/
def ensureOf (base : System.FilePath) (t : ToolTree) : IO (Except Tool.Refusal System.FilePath) := do
  pure ((← Toolchain.ensure base t).map (·.1))

def run : IO Nat := do
  let mut bad := 0
  let tmp ← IO.FS.createTempDir
  let src := tmp / "src"
  let base := tmp / "toolchains"
  IO.FS.createDirAll (src / "sub")
  IO.FS.writeFile (src / "tool.exe") "pretend binary"
  IO.FS.writeFile (src / "a.txt") "alpha"
  IO.FS.writeFile (src / "sub" / "b.txt") "beta"
  let mk := Toolchain.manifestOf "tool.exe" [("", src.toString)] []
  let some t := (← mk).toOption
    | return (← report false "manifest of a small tree")
  bad := bad + (← report (t.files.map (·.path) == ["a.txt", "sub/b.txt", "tool.exe"]) "manifest lists every file, sorted")
  -- the object, its codecs and well-formedness
  let tool : ToolDecl :=
    { name := "t", sha256 := (t.files.find? (·.path == "tool.exe")).map (·.sha256) |>.getD "", paths := [], args := [],
      inputs := [], outputs := [], env := [], readRoots := [], staged := [], limits := ⟨1, 2, 3, 4⟩, tree := some t }
  let o : SemObject := .tool tool
  bad := bad + (← report (Canon.decodeObject (Canon.encObject o) == some o) "tool object with a tree: canonical round trip")
  bad := bad + (← report (match decObject (encObject o) with | .ok o' => o' == o | .error _ => false)
    "tool object with a tree: JSON round trip")
  let okWf (d : ToolDecl) : Bool := match Tool.ToolDecl.wf d with | .ok () => true | .error _ => false
  bad := bad + (← report (okWf tool) "tool object with a tree: well-formed")
  bad := bad + (← report (!okWf { tool with tree := some { t with exe := "nope.exe" } }) "a tree without its binary is refused")
  bad := bad + (← report (!okWf { tool with tree := some { t with files := t.files.reverse } }) "an unsorted tree is refused")
  bad := bad + (← report (!okWf { tool with sha256 := String.ofList (List.replicate 64 'a') }) "a binary hash that differs from the tree's is refused")
  bad := bad + (← report (!okWf { tool with tree := some { t with files := t.files ++ [⟨"../x", 1, String.ofList (List.replicate 64 'a')⟩] } })
    "a tree path that escapes the root is refused")
  -- staging: once, then reuse
  let rep ← Toolchain.stage base t false
  bad := bad + (← report (match rep with | .ok r => r.built && r.files == 3 | .error _ => false) "stage copies and verifies the tree")
  let rep2 ← Toolchain.stage base t false
  bad := bad + (← report (match rep2 with | .ok r => !r.built | .error _ => false) "a second stage reuses the copy")
  let dir := Toolchain.dirOf base t
  bad := bad + (← report (match ← Toolchain.verifyFull base t with | .ok [] => true | _ => false) "verify: every staged file hashes as the manifest says")
  -- a changed file is refused by name
  IO.FS.writeFile (dir / "sub" / "b.txt") "BETA"
  bad := bad + (← report (mismatchOn "sub/b.txt" (← ensureOf base t)) "a changed file is refused by name")
  bad := bad + (← report (match ← Toolchain.verifyFull base t with | .ok [("sub/b.txt", _)] => true | _ => false)
    "verify names the file whose bytes changed (same size)")
  -- a missing file
  IO.FS.removeFile (dir / "a.txt")
  bad := bad + (← report (mismatchOn "a.txt" (← ensureOf base t)) "a missing file is refused by name")
  -- the explicit command repairs both, and moves the bad copy aside
  match ← Toolchain.stage base t true with
  | .ok r =>
    bad := bad + (← report (r.built && r.movedAside.isSome) "restage moves the copy aside and builds a new one")
    bad := bad + (← report ((← IO.FS.readFile (dir / "sub" / "b.txt")) == "beta" && (← (dir / "a.txt").pathExists)) "the restaged copy is the manifest's")
  | .error r => bad := bad + (← report false "restage" r.detail)
  -- an extra file
  IO.FS.writeFile (dir / "extra.bin") "x"
  bad := bad + (← report (mismatchOn "extra.bin" (← ensureOf base t)) "an extra file is refused by name")
  -- a source that no longer matches its manifest: refused by name, nothing put in place
  IO.FS.writeFile (src / "a.txt") "ALPHA"
  let base2 := tmp / "other"
  bad := bad + (← report (sourceOn "a.txt" (← Toolchain.stage base2 t false)) "a source file that differs from the manifest is refused by name")
  bad := bad + (← report (!(← (Toolchain.dirOf base2 t).pathExists)) "and nothing is put in place")
  IO.FS.removeDirAll tmp
  -- running in place inside the AppContainer: a copy of sort.exe is the whole tree
  let some sysroot ← IO.getEnv "SystemRoot" | return bad + (← report false "SystemRoot is set")
  let exeSrc := System.FilePath.mk sysroot / "System32" / "sort.exe"
  let exeBytes ← IO.FS.readBinFile exeSrc
  let exeSha := ToolRun.sha256Hex exeBytes
  let exeTree : ToolTree := ⟨"sort.exe", [⟨"sort.exe", exeBytes.size, exeSha⟩], [("sort.exe", exeSrc.toString)], false⟩
  let mkTool (args : List (List ArgPiece)) : ToolDecl :=
    { name := "sort", sha256 := exeSha, paths := [], args, inputs := ["in"], outputs := ["out"], env := [], readRoots := [],
      staged := [], limits := ⟨256, 20000, 30000, 65536⟩, maxProcs := 2, tree := some exeTree }
  -- (1) sort an input file into the work directory; (2) the same, naming a file inside the staged tree
  let toolWork := mkTool [[.lit "/O"], [.outPath], [.inPath]]
  let toolTree := mkTool [[.lit "/O"], [.str .any 512], [.inPath]]
  let repo ← IO.currentDir
  let permit : Authority.Policy := [⟨.toolRun, .any⟩]
  let hooks : Rpc.Hooks := { shell := [("tool.run", "", fun (sv : Server) (j : J) => Exec.toolRun repo sv permit j)] }
  let st : Server := { Server.init with api := { Server.init.api with permitted := permit } }
  let put (n : String) (d : ToolDecl) : J := .obj [("put", .arr [.str n, .obj [("tool", encToolDecl d)]])]
  let commit := J.obj [("jsonrpc", .str "2.0"), ("id", .num 1), ("method", .str "txn.commit"),
    ("params", .obj [("message", .str "tree tools"), ("ops", .arr [put "tool.work" toolWork, put "tool.tree" toolTree])])]
  let (st, _) ← Rpc.step hooks st commit.render
  let call (id : Nat) (tool : String) (vals : List String) : J :=
    .obj [("jsonrpc", .str "2.0"), ("id", .num id), ("method", .str "tool.run"),
      ("params", .obj [("tool", .str tool), ("values", .arr (vals.map .str)),
        ("inputs", .obj [("in/lines.txt", .str "b\r\na\r\n")]),
        ("grants", .arr [.obj [("kind", .str "host.tool.run"), ("scope", .obj [("path", .str tool)])]])])]
  let result (c : J) : IO J := do
    let (_, resp) ← Rpc.step hooks st c.render
    pure (match parse resp with | .ok j => (j.get? "result").getD .null | .error _ => .null)
  let r1 ← result (call 2 "tool.work" ["out/sorted.txt", "in/lines.txt"])
  let str? (j : J) (k : String) : Option String := match j.get? k with | some (.str s) => some s | _ => none
  let outHex : String := match r1.get? "outputs" with
    | some (.arr (o :: _)) => (match o.get? "hex" with | some (.str h) => h | _ => "")
    | _ => ""
  bad := bad + (← report (str? r1 "outcome" == some "ran" && has outHex "610d0a620d0a")   -- "a", "b", each ended by CRLF
    "the binary runs in place from the staged tree and writes its work directory" r1.render)
  let treeDir := Toolchain.dirOf (← Toolchain.root) exeTree
  let r2 ← result (call 3 "tool.tree" [(treeDir / "w.txt").toString, "in/lines.txt"])
  bad := bad + (← report (str? r2 "outcome" == some "ran" && !(has (r2.render) "\"exitCode\":0") && !(← (treeDir / "w.txt").pathExists))
    "the staged tree is read-only to it (writing a file into the tree fails)" r2.render)
  pure bad

end TreeChecks
