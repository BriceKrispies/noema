import Lean
import Noema
import NoemaShell.Sandbox
import NoemaTests.PinnedGcc
/-!
# `noema-fxagree`: the Noema file and write families against nyn's executor (WG-6308)

Each case is a script of commands in nyn's wire format (family, kind, identity, payload bytes),
generated here.  The same script runs through two builds of one driver
(`plugins/nyn/harness/fx_agree_driver.c`):

* **reference**: nyn's executor, `executors/effect/nyn_effects.c` with every header it includes
  inlined, built with the pinned gcc (`-DNYN_EFFECTS_TEST_OPERATION`);
* **Noema**: the Noema runtime, the file shim, the C text the Noema backend emitted for
  `NynPlugin.Fx.defs` (`out/fx/fx.1.c`, made by `noema-fxemit emit`) and the glue
  `plugins/nyn/runtime/noema_fx_nyn.c`.

Both are compiled by the pinned gcc tool object inside the sandbox and run in the sandbox (memory
capped), each with a write grant on its own scratch directory and nothing else.  The two runs must
print the same transcript (the events queued, descriptor blocks as bytes, file contents), exit the
same way, write the same standard error, and leave the same files behind.

Usage: `noema-fxagree` (all cases), `noema-fxagree NAME...` (the named cases).
-/
open Lean Noema NoemaShell

namespace FxAgree

/-! ## C text: inlining quoted includes -/

def effectDir : String := "C:/dev/rho/executors/effect"
def runtimeDir : String := "C:/dev/rho/runtime"

def includeName (line : String) : Option String :=
  let t := line.trimAsciiStart.toString
  if t.startsWith "#" then
    let r := (t.drop 1).trimAsciiStart.toString
    if r.startsWith "include" then
      let q := (r.drop 7).trimAsciiStart.toString
      if q.startsWith "\"" then some ((q.drop 1).takeWhile (· != '\"')).toString else none
    else none
  else none

partial def inlineC (path : String) (seen : IO.Ref (List String)) : IO String := do
  let text ← IO.FS.readFile path
  let dir := (System.FilePath.mk path).parent.getD "."
  let mut out := ""
  for line in text.splitOn "\n" do
    match includeName line with
    | none => out := out ++ line ++ "\n"
    | some name =>
      let base := (System.FilePath.mk name).fileName.getD name
      let cands := [(dir / name).toString, s!"{effectDir}/{base}", s!"{runtimeDir}/{base}"]
      let mut found : Option String := none
      for c in cands do
        if found.isNone && (← System.FilePath.pathExists c) then found := some c
      match found with
      | none => out := out ++ line ++ "\n"
      | some f =>
        let key := (← IO.FS.realPath f).toString
        if !(← seen.get).contains key then
          seen.modify (key :: ·)
          out := out ++ s!"/* begin {base} */\n" ++ (← inlineC f seen) ++ s!"/* end {base} */\n"
  return out

def inlined (path : String) : IO String := do
  let seen ← IO.mkRef [(← IO.FS.realPath path).toString]
  inlineC path seen

/-! ## Script construction -/

def hexOf (b : ByteArray) : String :=
  if b.isEmpty then "-" else
  String.join (b.toList.map fun x =>
    let h := Nat.toDigits 16 x.toNat
    if h.length == 1 then "0" ++ String.ofList h else String.ofList h)

def le (n bytes : Nat) : ByteArray := ⟨(List.range bytes).toArray.map fun i => (n >>> (8 * i)).toUInt8⟩
def u32 (n : Nat) : ByteArray := le n 4
def u64 (n : Nat) : ByteArray := le n 8
def bs (s : String) : ByteArray := s.toUTF8
def cat (xs : List ByteArray) : ByteArray := xs.foldl (· ++ ·) ByteArray.empty

/-- A piece of a payload: literal bytes or the address of a named buffer. -/
inductive Part where
  | h (b : ByteArray)
  | a (name : String)

def specOf (ps : List Part) : String :=
  if ps.isEmpty then "-" else
  ",".intercalate (ps.map fun
    | .h b => if b.isEmpty then "h:" else "h:" ++ hexOf b
    | .a n => "a:" ++ n)

def cmd (family kind identity : Nat) (ps : List Part) : String :=
  s!"CMD {family} {kind} {identity} {specOf ps}"

def file (kind identity : Nat) (ps : List Part) : String := cmd 4 kind identity ps
def fileB (kind identity : Nat) (b : ByteArray) : String := file kind identity [.h b]

/-- The payload of an inline write: `u32 path length`, path, data. -/
def inlineWrite (path : ByteArray) (data : ByteArray) : ByteArray := u32 path.size ++ path ++ data
/-- A by-reference write: `u32 path length`, path, descriptor (the buffer's address, its length). -/
def refWrite (path : ByteArray) (buf : String) (len : Nat) : List Part :=
  [.h (u32 path.size ++ path), .a buf, .h (u64 len)]
def rangePayload (off len : Nat) (path : ByteArray) : ByteArray := u64 off ++ u64 len ++ path
def writeAt (path : ByteArray) (off : Nat) (buf : String) (len : Nat) : List Part :=
  [.h (u32 path.size ++ path ++ u64 off), .a buf, .h (u64 len)]

structure Case where
  name : String
  /-- files and directories made before the run, relative to the scratch directory (data, or none for a directory) -/
  setup : List (String × Option ByteArray) := []
  /-- the script, given the scratch directory's path (forward slashes, no trailing slash) -/
  script : String → String

/-- A path under the scratch directory. -/
def under (root rel : String) : ByteArray := bs (root ++ "/" ++ rel)

def run (lines : List String) : String := "\n".intercalate lines ++ "\n"

def dump (root rel : String) : String := s!"DUMP {hexOf (under root rel)}"

/-- A request of a batch: id, operation, active, payload words, reserved halfword, payload. -/
def rq (id op active words reserved : Nat) (ws : List String := []) : String :=
  s!"REQ {id} {op} {active} {words} {reserved} " ++ " ".intercalate ws

/-- `nyn_effect_execute` over the batch built so far. -/
def ex (mode : Int) (flags : String := "") : String := s!"EXEC {mode} {flags}"

def big (n : Nat) : ByteArray := ⟨(List.range n).toArray.map fun i => (i % 251).toUInt8⟩

def cases : List Case :=
  let c (name : String) (setup : List (String × Option ByteArray)) (f : String → List String) : Case :=
    { name := name, setup := setup, script := fun r => run (f r) }
  let hello := ("hello.txt", some (bs "hello, noema\n"))
  [ -- the inline read (kind 0)
    c "read: existing" [hello] fun r => ["Q 256 65536", fileB 0 1 (under r "hello.txt"), "RUN"],
    c "read: empty file" [("e.bin", some ByteArray.empty)] fun r => [fileB 0 2 (under r "e.bin"), "RUN"],
    c "read: missing" [] fun r => [fileB 0 3 (under r "missing.bin"), "RUN"],
    c "read: a directory" [("d", none)] fun r => [fileB 0 4 (under r "d"), "RUN"],
    c "read: empty path" [] fun _ => [fileB 0 5 ByteArray.empty, "RUN"],
    c "read: path not UTF-8" [] fun r => [fileB 0 6 (under r "x" ++ ⟨#[0xC0, 0xAF]⟩), "RUN"],
    c "read: surrogate in path" [] fun r => [fileB 0 7 (under r "x" ++ ⟨#[0xED, 0xA0, 0x80]⟩), "RUN"],
    c "read: truncated sequence in path" [] fun r => [fileB 0 8 (under r "x" ++ ⟨#[0xE2, 0x82]⟩), "RUN"],
    c "read: 65528 bytes fit" [("f.bin", some (big 65528))] fun r =>
      ["Q 256 65536", fileB 0 9 (under r "f.bin"), "RUN"],
    c "read: 65529 bytes are too large" [("f.bin", some (big 65529))] fun r =>
      [fileB 0 10 (under r "f.bin"), "RUN"],
    c "read: the queue's bytes are short" [hello] fun r =>
      ["Q 4 18", fileB 0 11 (under r "hello.txt"), "RUN"],
    c "read: the queue's bytes are exact" [hello] fun r =>
      ["Q 4 21", fileB 0 11 (under r "hello.txt"), "RUN"],
    c "read: non-ASCII name" [("héllo-ß-日本-😀.txt", some (bs "utf8 name"))] fun r =>
      [fileB 0 12 (under r "héllo-ß-日本-😀.txt"), "RUN"],
    c "read: 256 units" [] fun r =>
      let pre := (r ++ "/").length
      [fileB 0 13 (bs (r ++ "/" ++ String.ofList (List.replicate (256 - pre) 'a'))), "RUN"],
    c "read: 257 units" [] fun r =>
      let pre := (r ++ "/").length
      [fileB 0 14 (bs (r ++ "/" ++ String.ofList (List.replicate (257 - pre) 'a'))), "RUN"],
    c "read: 129 emoji after the root" [] fun r =>
      [fileB 0 15 (bs (r ++ "/" ++ String.join (List.replicate 60 "😀"))), "RUN"],
    c "read: 1025 bytes of path" [] fun _ => [fileB 0 16 (bs (String.ofList (List.replicate 1025 'a'))), "RUN"],
    -- the inline writes (kinds 1 to 3)
    c "write: new file" [] fun r =>
      [fileB 1 20 (inlineWrite (under r "w.txt") (bs "written")), "RUN", dump r "w.txt"],
    c "write: truncates" [("w.txt", some (bs "a longer old content"))] fun r =>
      [fileB 1 21 (inlineWrite (under r "w.txt") (bs "new")), "RUN", dump r "w.txt"],
    c "write: empty data" [("w.txt", some (bs "old"))] fun r =>
      [fileB 1 22 (inlineWrite (under r "w.txt") ByteArray.empty), "RUN", dump r "w.txt"],
    c "write: missing parent" [] fun r =>
      [fileB 1 23 (inlineWrite (under r "no/parent.txt") (bs "x")), "RUN", dump r "no/parent.txt"],
    c "write: payload shorter than the length word" [] fun _ => [fileB 1 24 ⟨#[1, 2]⟩, "RUN"],
    c "write: declared path longer than the payload" [] fun _ =>
      [fileB 1 25 (u32 100 ++ bs "abc"), "RUN"],
    c "write: empty path" [] fun _ => [fileB 1 26 (inlineWrite ByteArray.empty (bs "x")), "RUN"],
    c "write: path in a file" [hello] fun r =>
      [fileB 1 27 (inlineWrite (under r "hello.txt/x") (bs "x")), "RUN"],
    c "write: binary data keeps its bytes" [] fun r =>
      [fileB 1 28 (inlineWrite (under r "b.bin") ⟨#[0, 10, 13, 26, 255, 10, 13]⟩), "RUN", dump r "b.bin"],
    c "create_write: nested parents" [] fun r =>
      [fileB 3 30 (inlineWrite (under r "a/b/c/d.txt") (bs "deep")), "RUN", dump r "a/b/c/d.txt"],
    c "create_write: existing parents" [("a", none)] fun r =>
      [fileB 3 31 (inlineWrite (under r "a/f.txt") (bs "x")), "RUN", dump r "a/f.txt"],
    c "create_write: backslash separators" [] fun r =>
      [fileB 3 32 (inlineWrite (bs (r.replace "/" "\\" ++ "\\u\\v.txt")) (bs "bs")), "RUN", dump r "u/v.txt"],
    c "replace: new" [] fun r =>
      [fileB 2 40 (inlineWrite (under r "r.txt") (bs "first")), "RUN", dump r "r.txt", dump r "r.txt.tmp"],
    c "replace: existing" [("r.txt", some (bs "old old old"))] fun r =>
      [fileB 2 41 (inlineWrite (under r "r.txt") (bs "new")), "RUN", dump r "r.txt", dump r "r.txt.tmp"],
    c "replace: missing parent leaves nothing" [] fun r =>
      [fileB 2 42 (inlineWrite (under r "no/r.txt") (bs "x")), "RUN", dump r "no/r.txt.tmp"],
    c "replace: over a directory" [("r.txt", none)] fun r =>
      [fileB 2 43 (inlineWrite (under r "r.txt") (bs "x")), "RUN", dump r "r.txt.tmp"],
    c "replace: a stale temporary is overwritten" [("r.txt.tmp", some (bs "stale")), ("r.txt", some (bs "old"))] fun r =>
      [fileB 2 44 (inlineWrite (under r "r.txt") (bs "fresh")), "RUN", dump r "r.txt", dump r "r.txt.tmp"],
    -- by-reference reads (kinds 4 and 7)
    c "read_ref: existing" [hello] fun r =>
      ["Q 256 65536", fileB 4 50 (under r "hello.txt"), "RUN"],
    c "read_ref: empty file" [("e.bin", some ByteArray.empty)] fun r => [fileB 4 51 (under r "e.bin"), "RUN"],
    c "read_ref: a large file" [("f.bin", some (big 300000))] fun r => [fileB 4 52 (under r "f.bin"), "RUN"],
    c "read_ref: missing" [] fun r => [fileB 4 53 (under r "m"), "RUN"],
    c "read_ref: bad path" [] fun _ => [fileB 4 54 ByteArray.empty, "RUN"],
    c "read_ref: no room for the reply" [hello] fun r =>
      ["Q 0 100", fileB 4 55 (under r "hello.txt"), "RUN"],
    c "read_ref: no byte room for the reply" [hello] fun r =>
      ["Q 8 23", fileB 4 56 (under r "hello.txt"), "RUN"],
    c "read_path_ref: existing" [hello] fun r => [fileB 7 57 (under r "hello.txt"), "RUN"],
    -- by-reference writes (kinds 5 and 6)
    c "replace_ref: new" [] fun r =>
      ["BUF d 6162636465", cmd 4 5 60 (refWrite (under r "rr.txt") "d" 5), "RUN", dump r "rr.txt", dump r "rr.txt.tmp"],
    c "replace_ref: existing" [("rr.txt", some (bs "was"))] fun r =>
      ["BUF d 6e6577", cmd 4 5 61 (refWrite (under r "rr.txt") "d" 3), "RUN", dump r "rr.txt"],
    c "replace_ref: a prefix of the buffer" [] fun r =>
      ["BUF d 6162636465", cmd 4 5 62 (refWrite (under r "rr.txt") "d" 2), "RUN", dump r "rr.txt"],
    c "replace_ref: too large" [] fun r =>
      ["BUF d 61", cmd 4 5 63 (refWrite (under r "rr.txt") "d" (256 * 1024 * 1024 + 1)), "RUN", dump r "rr.txt"],
    c "replace_ref: payload short of the descriptor" [] fun _ =>
      [fileB 5 64 (u32 4 ++ bs "abcd"), "RUN"],
    c "create_write_ref: parents" [] fun r =>
      ["BUF d 7a7a7a", cmd 4 6 65 (refWrite (under r "p/q/cw.txt") "d" 3), "RUN", dump r "p/q/cw.txt"],
    c "create_write_ref: bad path" [] fun _ =>
      ["BUF d 7a", cmd 4 6 66 (refWrite ByteArray.empty "d" 1), "RUN"],
    -- ranged reads (kind 8)
    c "read_range: middle" [("f.bin", some (big 1000))] fun r =>
      [fileB 8 70 (rangePayload 100 200 (under r "f.bin")), "RUN"],
    c "read_range: whole" [("f.bin", some (big 1000))] fun r =>
      [fileB 8 71 (rangePayload 0 1000 (under r "f.bin")), "RUN"],
    c "read_range: to the last byte" [("f.bin", some (big 1000))] fun r =>
      [fileB 8 72 (rangePayload 999 1 (under r "f.bin")), "RUN"],
    c "read_range: zero length at the end" [("f.bin", some (big 1000))] fun r =>
      [fileB 8 73 (rangePayload 1000 0 (under r "f.bin")), "RUN"],
    c "read_range: past the end" [("f.bin", some (big 1000))] fun r =>
      [fileB 8 74 (rangePayload 999 2 (under r "f.bin")), "RUN"],
    c "read_range: offset past the end" [("f.bin", some (big 1000))] fun r =>
      [fileB 8 75 (rangePayload 1001 0 (under r "f.bin")), "RUN"],
    c "read_range: length over the limit" [("f.bin", some (big 10))] fun r =>
      [fileB 8 76 (rangePayload 0 (256 * 1024 * 1024 + 1) (under r "f.bin")), "RUN"],
    c "read_range: huge offset" [("f.bin", some (big 10))] fun r =>
      [fileB 8 77 (rangePayload (2 ^ 40) 1 (under r "f.bin")), "RUN"],
    c "read_range: missing" [] fun r => [fileB 8 78 (rangePayload 0 1 (under r "none")), "RUN"],
    c "read_range: short payload" [] fun _ => [fileB 8 79 ⟨#[1, 2, 3]⟩, "RUN"],
    c "read_range: bad path" [] fun _ => [fileB 8 80 (rangePayload 0 1 ByteArray.empty), "RUN"],
    c "read_range: no room" [("f.bin", some (big 10))] fun r =>
      ["Q 0 100", fileB 8 81 (rangePayload 0 1 (under r "f.bin")), "RUN"],
    -- write at (kind 9)
    c "write_at: creates with parents" [] fun r =>
      ["BUF d 6162", cmd 4 9 90 (writeAt (under r "w/x/y.bin") 0 "d" 2), "RUN", dump r "w/x/y.bin"],
    c "write_at: inside an existing file" [("y.bin", some (bs "0123456789"))] fun r =>
      ["BUF d 6162", cmd 4 9 91 (writeAt (under r "y.bin") 3 "d" 2), "RUN", dump r "y.bin"],
    c "write_at: past the end" [("y.bin", some (bs "abc"))] fun r =>
      ["BUF d 5a", cmd 4 9 92 (writeAt (under r "y.bin") 6 "d" 1), "RUN", dump r "y.bin"],
    c "write_at: nothing to write" [("y.bin", some (bs "abc"))] fun r =>
      ["BUF d 5a", cmd 4 9 93 (writeAt (under r "y.bin") 1 "d" 0), "RUN", dump r "y.bin"],
    c "write_at: too large" [] fun r =>
      ["BUF d 5a", cmd 4 9 94 (writeAt (under r "y.bin") 0 "d" (256 * 1024 * 1024 + 1)), "RUN"],
    c "write_at: bad path" [] fun _ =>
      ["BUF d 5a", cmd 4 9 95 (writeAt ByteArray.empty 0 "d" 1), "RUN"],
    c "write_at: short payload" [] fun _ => [fileB 9 96 (u32 0 ++ u64 0), "RUN"],
    c "write_at: a directory" [("y.bin", none)] fun r =>
      ["BUF d 5a", cmd 4 9 97 (writeAt (under r "y.bin") 0 "d" 1), "RUN"],
    -- unsupported and unknown
    c "file: an unknown kind is unsupported" [] fun r => [fileB 11 100 (under r "x"), fileB 12 101 ByteArray.empty, "RUN"],
    c "family: the unlinked test family is unsupported" [] fun _ => [cmd 0xF0000002 0 102 [.h ⟨#[1]⟩], "RUN"],
    c "family: the linked test family echoes" [] fun _ => [cmd 0xF0000001 0 103 [.h ⟨#[1, 2, 3]⟩], "RUN"],
    c "family: unknown family is a defect" [] fun _ => [cmd 77 0 104 [], "RUN", "ECHO unreachable"],
    c "family: the reserved family is a defect" [] fun _ => [cmd 0 0 105 [], "RUN", "ECHO unreachable"],
    c "dispatch: payload out of the arena" [] fun _ =>
      ["CMD 4 0 106 h:00", "RAW 4 0 107 1 9", "RUN", "ECHO unreachable"],
    c "dispatch: payload range overflows" [] fun _ =>
      ["RAW 4 0 108 4294967295 2", "RUN", "ECHO unreachable"],
    c "dispatch: more commands than the queue holds" [] fun _ =>
      ["Q 1 1000", "CMD 6 0 109 h:01000000", "CMD 6 0 110 h:01000000", "RUN", "ECHO after"],
    -- the write family (6)
    c "write family: standard output" [] fun _ => ["ECHO before", cmd 6 0 110 [.h (u32 1 ++ bs "to stdout\n")], "RUN", "ECHO after"],
    c "write family: standard error" [] fun _ => [cmd 6 0 111 [.h (u32 2 ++ bs "to stderr\n")], "RUN"],
    c "write family: no line-end translation" [] fun _ => [cmd 6 0 112 [.h (u32 1 ++ bs "a\nb\r\nc\n")], "RUN"],
    c "write family: empty text" [] fun _ => [cmd 6 0 113 [.h (u32 1)], "RUN"],
    c "write family: non-ASCII text" [] fun _ => [cmd 6 0 114 [.h (u32 1 ++ bs "é ß 日本 😀\n")], "RUN"],
    c "write family: overlong form" [] fun _ => [cmd 6 0 115 [.h (u32 1 ++ ⟨#[0xC0, 0x80]⟩)], "RUN"],
    c "write family: surrogate" [] fun _ => [cmd 6 0 116 [.h (u32 2 ++ ⟨#[0xED, 0xA0, 0x80]⟩)], "RUN"],
    c "write family: above U+10FFFF" [] fun _ => [cmd 6 0 117 [.h (u32 1 ++ ⟨#[0xF4, 0x90, 0x80, 0x80]⟩)], "RUN"],
    c "write family: the largest point" [] fun _ => [cmd 6 0 118 [.h (u32 1 ++ ⟨#[0xF4, 0x8F, 0xBF, 0xBF]⟩ ++ bs "\n")], "RUN"],
    c "write family: truncated sequence" [] fun _ => [cmd 6 0 119 [.h (u32 1 ++ bs "ok" ++ ⟨#[0xE2, 0x82]⟩)], "RUN"],
    c "write family: stray continuation byte" [] fun _ => [cmd 6 0 120 [.h (u32 1 ++ ⟨#[0x80]⟩)], "RUN"],
    c "write family: a bad stream" [] fun _ => [cmd 6 0 121 [.h (u32 3 ++ bs "x")], "RUN"],
    c "write family: stream zero" [] fun _ => [cmd 6 0 122 [.h (u32 0 ++ bs "x")], "RUN"],
    c "write family: bad text to a bad stream" [] fun _ => [cmd 6 0 123 [.h (u32 9 ++ ⟨#[0xFF]⟩)], "RUN"],
    c "write family: short payload" [] fun _ => [cmd 6 0 124 [.h ⟨#[1, 0, 0]⟩], "RUN"],
    c "write family: another kind" [] fun _ => [cmd 6 1 125 [.h (u32 1 ++ bs "x")], "RUN"],
    c "write family: a reply with no room" [] fun _ => ["Q 0 100", cmd 6 0 126 [.h (u32 5 ++ bs "x")], "RUN"],
    c "write family: a batch of several" [] fun _ =>
      [cmd 6 0 127 [.h (u32 1 ++ bs "one\n")], cmd 6 0 128 [.h (u32 5 ++ bs "bad")], cmd 6 0 129 [.h (u32 2 ++ bs "two\n")], "RUN"],
    -- the program loop and asynchronous reads (kind 10)
    c "async: one read" [("f.bin", some (big 5000))] fun r =>
      [cmd 4 10 130 [.h (rangePayload 10 100 (under r "f.bin"))], "PRUN", "WAIT 300", "TAKE", "TAKE"],
    c "async: several reads" [("f.bin", some (big 50000))] fun r =>
      (List.range 6).map (fun k => cmd 4 10 (200 + k) [.h (rangePayload (k * 1000) 500 (under r "f.bin"))]) ++
        ["PRUN", "WAIT 400", "TAKE", "TAKE"],
    c "async: failures" [("f.bin", some (big 100))] fun r =>
      [cmd 4 10 140 [.h (rangePayload 0 10 (under r "missing.bin"))],
       cmd 4 10 141 [.h (rangePayload 90 20 (under r "f.bin"))],
       cmd 4 10 142 [.h (rangePayload 0 (256 * 1024 * 1024 + 1) (under r "f.bin"))],
       cmd 4 10 143 [.h (rangePayload 0 1 ByteArray.empty)],
       cmd 4 10 144 [.h ⟨#[1]⟩],
       "PRUN", "WAIT 400", "TAKE"],
    c "async: the step's batch has room for one event" [("f.bin", some (big 4000))] fun r =>
      ((List.range 3).flatMap fun k => [cmd 4 10 (300 + k) [.h (rangePayload (k * 100) 50 (under r "f.bin"))], "PRUN", "WAIT 200"]) ++
        ["TAKE 255 0", "TAKE 255 0", "TAKE 255 0", "TAKE 255 0"],
    c "async: the step's batch has room for one event's bytes" [("f.bin", some (big 4000))] fun r =>
      ((List.range 3).flatMap fun k => [cmd 4 10 (310 + k) [.h (rangePayload (k * 100) 50 (under r "f.bin"))], "PRUN", "WAIT 200"]) ++
        ["TAKE 0 65510", "TAKE 0 65511", "TAKE 0 65535", "TAKE 0 0"],
    c "async: a read of nothing" [("f.bin", some (big 10))] fun r =>
      [cmd 4 10 320 [.h (rangePayload 10 0 (under r "f.bin"))], "PRUN", "WAIT 300", "TAKE"],
    c "async: reads of one file in turn" [("f.bin", some (big 100000))] fun r =>
      ((List.range 20).map fun k => cmd 4 10 (400 + k) [.h (rangePayload (k * 4000) 3000 (under r "f.bin"))]) ++
        ["PRUN", "WAIT 800", "TAKE"],
    c "async: reads and a bad path in one step" [("f.bin", some (big 100))] fun r =>
      [cmd 4 10 150 [.h (rangePayload 0 10 (under r "f.bin"))], cmd 4 8 151 [.h (rangePayload 0 5 (under r "f.bin"))],
       "PRUN", "WAIT 300", "TAKE"],
    c "program: the loop's dispatch and take" [("hello.txt", some (bs "hello"))] fun r =>
      [fileB 0 160 (under r "hello.txt"), cmd 6 0 161 [.h (u32 1 ++ bs "via program\n")], "PRUN", "TAKE", "TAKE"],
    c "program: stop and owned commands are not forwarded" [] fun _ =>
      [cmd 9 0 170 [], cmd 10 0 171 [], cmd 12 0 172 [], "PRUN", "TAKE"],
    -- the executor core: the table, the eleven rules, admission, the line, the test operations
    c "table: shapes, schemas, performable" [] fun _ => ["TABLE"],
    c "batch: no requests" [] fun _ => [ex 2],
    c "batch: a counter" [] fun _ => [rq 1 74 1 1 0 ["77"], ex 2],
    c "batch: two counters keep counting" [] fun _ => [rq 1 74 1 1 0 ["5"], rq 2 74 1 2 0 ["6", "7"], ex 2],
    c "batch: inactive is not attempted" [] fun _ => [rq 1 74 0 1 0 ["5"], rq 2 74 1 1 0 ["6"], ex 2],
    c "batch: a dry run attempts nothing" [] fun _ => [rq 1 74 1 1 0 ["5"], ex 1],
    c "batch: payload words beyond the row are fine" [] fun _ => [rq 1 74 1 8 0 ["1", "2", "3", "4", "5", "6", "7", "8"], ex 2],
    c "batch: an unsupported inactive request" [] fun _ => [rq 1 75 0 0 0, rq 2 74 1 1 0 ["1"], ex 2],
    c "batch: an unsupported active request refuses the batch" [] fun _ =>
      [rq 1 74 1 1 0 ["1"], rq 2 75 1 0 0, rq 3 74 1 1 0 ["2"], ex 2],
    c "batch: a refused dry run" [] fun _ => [rq 1 75 1 0 0, rq 2 76 0 1 1 ["0"], ex 1],
    c "batch: the arena test sums the range" [] fun _ =>
      ["ARENA 000102030405060708", rq 1 76 1 1 1 ["0x300000001"], rq 2 76 1 1 1 ["0x500000004"], rq 3 76 1 1 1 ["0"], ex 2],
    c "batch: the handle test" [] fun _ =>
      ["HANDLES 5 0 9 0", rq 1 77 1 2 0 ["0", "1"], rq 2 77 1 2 0 ["1", "3"], rq 3 77 1 2 0 ["2", "0"], ex 2],
    c "batch: a handle word of the largest value" [] fun _ =>
      ["HANDLES 0xffffffffffffffff 0", rq 1 77 1 2 0 ["0", "1"], ex 2],
    c "batch: a handle request that names a slot twice" [] fun _ =>
      ["HANDLES 3", rq 1 77 1 2 0 ["0", "0"], ex 2],
    c "batch: a GPU-family record that is not active" [] fun _ =>
      ["HANDLES 1 2 3 4 5 6 7 8", rq 1 10 0 5 0 ["0", "1", "2", "3", "4"], rq 2 65 0 5 0 ["0", "0", "0", "0", "0"], ex 2],
    c "batch: the results table is exact" [] fun _ => [rq 77 74 1 1 0 ["9"], ex 2 "cap=1"],
    c "batch: a short result capacity writes nothing" [] fun _ => [rq 1 74 1 1 0 ["1"], rq 2 74 1 1 0 ["1"], ex 2 "cap=1"],
    c "batch: a zero capacity" [] fun _ => [rq 1 74 1 1 0 ["1"], ex 2 "cap=0"],
    c "batch: a null arena of no bytes" [] fun _ => [rq 1 74 1 1 0 ["1"], ex 2 "noarena"],
    c "batch: a null handle table of no slots" [] fun _ => [rq 1 74 1 1 0 ["1"], ex 2 "nohandles"],
    -- the defects, one per label, each ending the process before anything runs
    c "defect: unknown operation" [] fun _ => [rq 1 74 1 1 0 ["1"], rq 2 82 1 0 0, ex 2],
    c "defect: unknown operation (the largest code)" [] fun _ => [rq 1 4294967295 0 0 0, ex 2],
    c "defect: reserved operation" [] fun _ => [rq 1 0 0 0 0, ex 2],
    c "defect: reserved operation, active" [] fun _ => [rq 1 0 1 0 0, ex 2],
    c "defect: a retired code is a row, not a defect" [] fun _ => [rq 1 18 0 0 0, ex 2],
    c "defect: reserved field" [] fun _ => [rq 1 74 0 1 0 ["1"], rq 2 74 1 1 256 ["1"], ex 2],
    c "defect: reserved field, the top bit" [] fun _ => [rq 1 74 1 1 32768 ["1"], ex 2],
    c "defect: active is a mask" [] fun _ => [rq 1 74 2 1 0 ["1"], ex 2],
    c "defect: active, 255" [] fun _ => [rq 1 74 255 1 0 ["1"], ex 2],
    c "defect: nine payload words" [] fun _ => [rq 1 74 1 9 0 ["1"], ex 2],
    c "defect: 255 payload words" [] fun _ => [rq 1 74 0 255 0 ["1"], ex 2],
    c "defect: below the row" [] fun _ => [rq 1 74 1 0 0, ex 2],
    c "defect: below the row, inactive" [] fun _ => [rq 1 77 0 1 0 ["0"], ex 2],
    c "defect: arena word not declared (none expected)" [] fun _ => [rq 1 74 0 1 1 ["0"], ex 2],
    c "defect: arena word not declared (one expected)" [] fun _ => ["ARENA 00", rq 1 76 1 1 0 ["0"], ex 2],
    c "defect: arena word not declared (the wrong word)" [] fun _ => ["ARENA 00", rq 1 76 1 1 2 ["0"], ex 2],
    c "defect: arena word is also a handle slot" [] fun _ => ["HANDLES 1 2", rq 1 77 1 2 1 ["0", "1"], ex 2],
    c "defect: arena word is also a handle slot (the second)" [] fun _ => ["HANDLES 1 2", rq 1 77 1 2 2 ["0", "1"], ex 2],
    c "defect: the disjoint rule comes before the declared rule" [] fun _ => ["HANDLES 1", rq 1 78 1 3 1 ["0", "1", "1"], ex 2],
    c "defect: arena reference out of range" [] fun _ => ["ARENA 0102", rq 1 76 1 1 1 ["0x300000000"], ex 2],
    c "defect: arena reference, offset past the end" [] fun _ => ["ARENA 0102", rq 1 76 1 1 1 ["0x100000003"], ex 2],
    c "defect: arena reference, the sum cannot wrap" [] fun _ =>
      ["ARENA 0102", rq 1 76 1 1 1 ["0xffffffffffffffff"], ex 2],
    c "defect: arena reference, no arena" [] fun _ => [rq 1 76 1 1 1 ["0x100000000"], ex 2 "noarena"],
    c "defect: arena reference, inactive" [] fun _ => ["ARENA 01", rq 1 76 0 1 1 ["0x200000000"], ex 2],
    c "defect: handle slot out of range" [] fun _ => ["HANDLES 1 2", rq 1 77 1 2 0 ["0", "2"], ex 2],
    c "defect: handle slot out of range (the first word)" [] fun _ => ["HANDLES 1 2", rq 1 77 1 2 0 ["2", "0"], ex 2],
    c "defect: handle slot, the largest value" [] fun _ => ["HANDLES 1", rq 1 77 1 2 0 ["0", "0xffffffffffffffff"], ex 2],
    c "defect: handle slot, no table" [] fun _ => [rq 1 77 1 2 0 ["0", "0"], ex 2 "nohandles"],
    c "defect: handle slot, inactive" [] fun _ => ["HANDLES 1", rq 1 77 0 2 0 ["0", "5"], ex 2],
    c "defect: the first defective request is reported" [] fun _ =>
      [rq 1 74 1 1 0 ["1"], rq 2 82 1 0 0, rq 3 74 2 1 0 ["1"], ex 2],
    c "defect: the first failing rule of one request is reported" [] fun _ => [rq 1 82 7 99 255 ["1"], ex 2],
    c "defect: a GPU row's handle words, in range, inactive" [] fun _ =>
      ["HANDLES 1 2", rq 1 10 0 5 0 ["0", "1", "2", "3", "4"], ex 2],
    c "defect: a GPU row's handle words, in range" [] fun _ =>
      ["HANDLES 1 2 3 4 5 6 7 8 9", rq 1 55 0 8 0 ["0", "1", "2", "3", "4", "5", "6", "7"], ex 2],
    c "defect: a word that is not a handle word may hold anything" [] fun _ =>
      ["HANDLES 1 2 3 4", rq 1 10 0 5 0 ["0", "1", "9", "3", "4"], ex 2],
    -- misuse
    c "misuse: unknown mode 0" [] fun _ => [rq 1 74 1 1 0 ["1"], ex 0],
    c "misuse: unknown mode 3" [] fun _ => [rq 1 74 1 1 0 ["1"], ex 3],
    c "misuse: unknown mode, no requests" [] fun _ => [ex 7],
    c "misuse: unknown mode, negative" [] fun _ => [rq 1 74 1 1 0 ["1"], ex (-1)],
    c "misuse: null requests" [] fun _ => [rq 1 74 1 1 0 ["1"], ex 2 "nullreq"],
    c "misuse: null results" [] fun _ => [rq 1 74 1 1 0 ["1"], ex 2 "nullres"],
    c "misuse: null arena" [] fun _ => ["ARENA 01", rq 1 74 1 1 0 ["1"], ex 2 "nullarena"],
    c "misuse: null handles" [] fun _ => ["HANDLES 1", rq 1 74 1 1 0 ["1"], ex 2 "nullhandles"],
    -- the deterministic asynchronous family
    c "async: a full lifecycle" [] fun _ =>
      ["HANDLES 0", rq 1 78 1 3 0 ["0", "2", "3"], rq 2 79 1 2 0 ["0", "1"], rq 3 79 1 2 0 ["0", "1"],
       rq 4 81 1 2 0 ["0", "1"], rq 5 78 1 3 0 ["0", "1", "3"], rq 6 80 1 2 0 ["0", "2"],
       rq 7 79 1 2 0 ["0", "2"], rq 8 81 1 2 0 ["0", "2"], ex 2],
    c "async: the last generation retires the slot" [] fun _ =>
      ["HANDLES 0", rq 1 78 1 3 0 ["0", "1", "1"], rq 2 79 1 2 0 ["0", "1"], rq 3 81 1 2 0 ["0", "1"],
       rq 4 78 1 3 0 ["0", "1", "1"], ex 2],
    c "async: begin refused" [] fun _ =>
      ["HANDLES 0 0x1000200000001 0x4000000000000 0x200000000000000 0x5000000000000",
       rq 1 78 1 3 0 ["0", "1", "3"], rq 2 78 1 3 0 ["1", "1", "3"], rq 3 78 1 3 0 ["2", "1", "3"],
       rq 4 78 1 3 0 ["3", "1", "3"], rq 5 78 1 3 0 ["4", "1", "3"], ex 2],
    c "async: begin's own limits" [] fun _ =>
      ["HANDLES 0 0 0 0 0 0",
       rq 1 78 1 3 0 ["0", "0", "3"], rq 2 78 1 3 0 ["1", "65536", "3"], rq 3 78 1 3 0 ["2", "1", "0"],
       rq 4 78 1 3 0 ["3", "1", "4294967296"], rq 5 78 1 3 0 ["4", "65535", "4294967295"], ex 2],
    c "async: begin at the last generation" [] fun _ =>
      ["HANDLES 0x3", rq 1 78 1 3 0 ["0", "1", "3"], rq 2 78 1 3 0 ["0", "1", "3"], ex 2],
    c "async: poll counts down" [] fun _ =>
      ["HANDLES 0", rq 1 78 1 3 0 ["0", "4", "9"], rq 2 79 1 2 0 ["0", "1"], rq 3 79 1 2 0 ["0", "1"],
       rq 4 79 1 2 0 ["0", "1"], rq 5 79 1 2 0 ["0", "1"], rq 6 79 1 2 0 ["0", "1"], ex 2],
    c "async: stale and absent tickets" [] fun _ =>
      ["HANDLES 0 0x1000200000001 0x200000000000000",
       rq 1 79 1 2 0 ["0", "1"], rq 2 79 1 2 0 ["1", "0"], rq 3 79 1 2 0 ["1", "2"],
       rq 4 79 1 2 0 ["1", "4294967296"], rq 5 79 1 2 0 ["2", "1"], rq 6 79 1 2 0 ["2", "0"],
       rq 7 80 1 2 0 ["0", "5"], rq 8 81 1 2 0 ["1", "2"], ex 2],
    c "async: cancel, then poll, then acknowledge" [] fun _ =>
      ["HANDLES 0x1000500000003", rq 1 80 1 2 0 ["0", "3"], rq 2 80 1 2 0 ["0", "3"], rq 3 81 1 2 0 ["0", "3"],
       rq 4 79 1 2 0 ["0", "3"], rq 5 79 1 2 0 ["0", "3"], rq 6 80 1 2 0 ["0", "3"], rq 7 81 1 2 0 ["0", "3"], ex 2],
    c "async: acknowledge the final generation" [] fun _ =>
      ["HANDLES 0x103000000000001", rq 1 81 1 2 0 ["0", "1"], rq 2 81 1 2 0 ["0", "1"], rq 3 78 1 3 0 ["0", "1", "1"], ex 2],
    c "async: dry run and inactive leave the table alone" [] fun _ =>
      ["HANDLES 0", rq 1 78 1 3 0 ["0", "2", "3"], rq 2 79 0 2 0 ["0", "1"], ex 1],
    c "async: inactive records are version 2" [] fun _ => ["HANDLES 0", rq 1 78 0 3 0 ["0", "2", "3"], ex 2],
    c "async: a refused batch leaves version 2 answers" [] fun _ =>
      ["HANDLES 0", rq 1 78 1 3 0 ["0", "2", "3"], rq 2 75 1 0 0, ex 2],
    c "async: slot out of range" [] fun _ => ["HANDLES 0", rq 1 79 1 2 0 ["1", "1"], ex 2]
  ]

/-! ## Building and running -/

def drivers : String := "plugins/nyn/harness/fx_agree_driver.c"


/-- The reference text: nyn's executor and the driver. -/
def referenceText (repo : System.FilePath) : IO String := do
  let ex ← inlined s!"{effectDir}/nyn_effects.c"
  return "#define NYN_EFFECTS_TEST_OPERATION 1\n" ++ ex ++ "\n" ++ (← IO.FS.readFile (repo / drivers))

/-- The Noema text: runtime, shim, the Noema backend's C for the definitions, the glue, the driver. -/
def noemaText (repo : System.FilePath) : IO String := do
  let rt ← IO.FS.readFile (repo / "codegen" / "runtime" / "noema_rt.c")
  let win ← IO.FS.readFile (repo / "codegen" / "runtime" / "noema_win.c")
  let fx ← IO.FS.readFile (repo / "codegen" / "runtime" / "noema_fx_file.c")
  let gen ← IO.FS.readFile (repo / "out" / "fx" / "fx.1.c")
  let glue ← inlined (repo / "plugins" / "nyn" / "runtime" / "noema_fx_nyn.c").toString
  let drv ← IO.FS.readFile (repo / drivers)
  return "#define NRT_LIBRARY 1\n#define NYN_EFFECTS_TEST_OPERATION 1\n" ++ rt ++ "\n" ++ win ++ "\n" ++ fx ++ "\n" ++ gen ++
    "\n" ++ glue ++ "\n" ++ drv

/-- The files and directories under `root`, sorted: `D rel` or `F rel hex`. -/
partial def tree (root : System.FilePath) (rel : String := "") : IO (List String) := do
  let dir := if rel.isEmpty then root else root / rel
  let mut out : List String := []
  for e in (← dir.readDir) do
    let r := if rel.isEmpty then e.fileName else rel ++ "/" ++ e.fileName
    if ← e.path.isDir then out := out ++ [s!"D {r}"] ++ (← tree root r)
    else out := out ++ [s!"F {r} {hexOf (← IO.FS.readBinFile e.path)}"]
  return out.toArray.qsort (· < ·) |>.toList

structure Outcome where
  exit : UInt32
  stdout : String
  stderr : String
  tree : List String
  limit : Bool

def execute (exe : System.FilePath) (dir : System.FilePath) (c : Case) : IO Outcome := do
  IO.FS.createDirAll dir
  for (rel, data) in c.setup do
    match data with
    | none => IO.FS.createDirAll (dir / rel)
    | some d =>
      if let some p := (dir / rel).parent then IO.FS.createDirAll p
      IO.FS.writeBinFile (dir / rel) d
  let root := (← IO.FS.realPath dir).toString.replace "\\" "/"
  let cfg : Sandbox.SandboxConfig :=
    { memoryLimitBytes := 1024 * 1024 * 1024, cpuLimitMs := 120000, wallTimeoutMs := 120000,
      grants := [{ path := (← IO.FS.realPath dir).toString, write := true }] }
  -- the Noema build holds no file authority but the scratch directory it is given (WG-6426); the
  -- reference build ignores the switches
  let native := (← IO.FS.realPath dir).toString
  let r ← Sandbox.launch (← IO.FS.realPath exe).toString ["--allow-read", native, "--allow-write", native]
    (c.script root) cfg
  IO.FS.writeFile (dir.toString ++ ".out") r.stdout
  IO.FS.writeFile (dir.toString ++ ".err") r.stderr
  return { exit := r.exitCode, stdout := r.stdout, stderr := r.stderr, tree := ← tree dir,
           limit := r.timedOut || r.memoryLimitHit || r.cpuLimitHit }

/-! ## Refusals (WG-6426)

nyn's executor has no notion of authority, so these have no reference run.  The Noema build is given
`read` and `write` roots (directories under the scratch directory, `--allow-read` and `--allow-write`)
and a request outside them, or one the path normaliser refuses, must end the run with the authority
denial (exit 12, the outcome naming `reason`), leaving every file as the setup made it. -/

structure Refusal where
  name : String
  setup : List (String × Option ByteArray) := []
  read : List String := []
  write : List String := []
  script : String → String
  reason : String := "not authorized by requested, permitted and granted authority"

def refusals : List Refusal :=
  let r (name : String) (read write : List String) (reason : String)
      (f : String → List String) : Refusal :=
    { name := name, setup := [("g/f.txt", some (bs "inside")), ("o/f.txt", some (bs "outside")), ("gx/f.txt", some (bs "sibling"))],
      read := read, write := write, script := fun root => run (f root), reason := reason }
  let ok := "not authorized by requested, permitted and granted authority"
  let comp := "rejected path component"
  [ r "refuse: read outside the root" ["g"] [] ok fun s => [fileB 0 1 (under s "o/f.txt"), "RUN"],
    r "refuse: read with no root at all" [] [] ok fun s => [fileB 0 2 (under s "g/f.txt"), "RUN"],
    r "refuse: read with only a write root" [] ["g"] ok fun s => [fileB 0 3 (under s "g/f.txt"), "RUN"],
    r "refuse: write outside the write root" [] ["g"] ok fun s =>
      [fileB 1 4 (inlineWrite (under s "o/new.txt") (bs "x")), "RUN"],
    r "refuse: write with only a read root" ["g"] [] ok fun s =>
      [fileB 1 5 (inlineWrite (under s "g/new.txt") (bs "x")), "RUN"],
    r "refuse: replace outside the write root" [] ["g"] ok fun s =>
      [fileB 2 6 (inlineWrite (under s "o/r.txt") (bs "x")), "RUN"],
    r "refuse: parents outside the write root" [] ["g"] ok fun s =>
      [fileB 3 7 (inlineWrite (under s "o/a/b/c.txt") (bs "x")), "RUN"],
    r "refuse: ranged read outside the root" ["g"] [] ok fun s =>
      [fileB 8 8 (rangePayload 0 3 (under s "o/f.txt")), "RUN"],
    r "refuse: asynchronous read outside the root" ["g"] [] ok fun s =>
      [cmd 4 10 9 [.h (rangePayload 0 3 (under s "o/f.txt"))], "PRUN", "WAIT 300", "TAKE"],
    r "refuse: by-reference read outside the root" ["g"] [] ok fun s =>
      [fileB 4 10 (under s "o/f.txt"), "RUN"],
    r "refuse: a sibling that has the root as a text prefix" ["g"] [] ok fun s =>
      [fileB 0 11 (under s "gx/f.txt"), "RUN"],
    r "refuse: the root's parent" ["g"] [] ok fun s => [fileB 0 12 (under s "g"), "RUN"],
    r "refuse: a .. escape" ["g"] [] comp fun s => [fileB 0 13 (under s "g/../o/f.txt"), "RUN"],
    r "refuse: a . component" ["g"] [] comp fun s => [fileB 0 14 (under s "g/./f.txt"), "RUN"],
    r "refuse: an alternate data stream" ["g"] [] comp fun s => [fileB 0 15 (under s "g/f.txt:stream"), "RUN"],
    r "refuse: a device name" ["g"] [] comp fun s => [fileB 0 16 (under s "g/NUL"), "RUN"],
    r "refuse: a device name with an extension" ["g"] [] comp fun s => [fileB 0 17 (under s "g/con.txt"), "RUN"],
    r "refuse: the device namespace" ["g"] [] comp fun s => [fileB 0 18 (bs ("//./" ++ s ++ "/g/f.txt")), "RUN"],
    r "refuse: the extended-length namespace" ["g"] [] comp fun s => [fileB 0 19 (bs ("//?/" ++ s ++ "/g/f.txt")), "RUN"],
    r "refuse: a UNC path without a UNC root" ["g"] [] ok fun _ => [fileB 0 20 (bs "//server/share/f.txt"), "RUN"],
    r "refuse: a relative path" ["g"] [] "native path must be absolute" fun _ => [fileB 0 21 (bs "g/f.txt"), "RUN"],
    r "refuse: a drive-relative path" ["g"] [] "drive-relative path refused" fun _ => [fileB 0 22 (bs "C:f.txt"), "RUN"],
    r "refuse: the bare drive root" ["g"] [] comp fun _ => [fileB 0 23 (bs "C:/"), "RUN"],
    r "refuse: a trailing separator" ["g"] [] comp fun s => [fileB 0 24 (bs (s ++ "/g/")), "RUN"],
    r "refuse: a doubled separator" ["g"] [] comp fun s => [fileB 0 25 (bs (s ++ "/g//f.txt")), "RUN"]
  ]

def executeRefusal (exe : System.FilePath) (dir : System.FilePath) (c : Refusal) : IO (List String) := do
  IO.FS.createDirAll dir
  for (rel, data) in c.setup do
    match data with
    | none => IO.FS.createDirAll (dir / rel)
    | some d =>
      if let some p := (dir / rel).parent then IO.FS.createDirAll p
      IO.FS.writeBinFile (dir / rel) d
  let root := (← IO.FS.realPath dir).toString.replace "\\" "/"
  let native := (← IO.FS.realPath dir).toString
  let before ← tree dir
  let switches := (c.read.flatMap fun d => ["--allow-read", native ++ "/" ++ d]) ++
    (c.write.flatMap fun d => ["--allow-write", native ++ "/" ++ d])
  let cfg : Sandbox.SandboxConfig :=
    { memoryLimitBytes := 1024 * 1024 * 1024, cpuLimitMs := 120000, wallTimeoutMs := 120000,
      grants := [{ path := native, write := true }] }
  let r ← Sandbox.launch (← IO.FS.realPath exe).toString switches (c.script root) cfg
  let after ← tree dir
  let mut why : List String := []
  if r.exitCode != 12 then why := why ++ [s!"exit {r.exitCode}, expected 12 (authority denied)"]
  unless (r.stdout.splitOn c.reason).length > 1 do
    why := why ++ [s!"the outcome does not name '{c.reason}': {r.stdout.take 300}"]
  if before != after then why := why ++ ["the files changed"]
  return why


def firstDiff (a b : String) : String :=
  let la := a.splitOn "\n"
  let lb := b.splitOn "\n"
  match (la.zip lb).find? (fun (x, y) => x != y) with
  | some (x, y) => s!"reference: {x.take 300}\n    noema:     {y.take 300}"
  | none => s!"lengths differ: {la.length} lines against {lb.length}"

def main (args : List String) : IO UInt32 := do
  let repo ← IO.currentDir
  if args == ["--table"] then
    -- the reference's operation table and arena schemas, for `NynPlugin/FxTable.lean`
    let snap ← match ← NoemaTests.PinnedGcc.driverSnapshot repo [("tool.fxagree", [])] with
      | .ok s => pure s
      | .error e => do IO.println s!"FAIL gcc: {e}"; return 1
    let base := repo / "out" / "fxagree" / s!"table-{← IO.monoMsNow}"
    IO.FS.createDirAll base
    match ← NoemaTests.PinnedGcc.compileC repo snap "tool.fxagree" (← referenceText repo) with
    | .error e => do IO.println s!"FAIL build: {e}"; return 1
    | .ok b =>
      IO.FS.writeBinFile (base / "reference.exe") b
      let cfg : Sandbox.SandboxConfig := { memoryLimitBytes := 1024 * 1024 * 1024, cpuLimitMs := 60000, wallTimeoutMs := 60000 }
      let r ← Sandbox.launch (← IO.FS.realPath (base / "reference.exe")).toString [] "TABLE\n" cfg
      IO.FS.writeFile (base / "table.txt") r.stdout
      IO.println r.stdout
      return 0
  let snap ← match ← NoemaTests.PinnedGcc.driverSnapshot repo [("tool.fxagree", [])] with
    | .ok s => pure s
    | .error e => do IO.println s!"FAIL gcc: {e}"; return 1
  let stamp ← IO.monoMsNow
  let base := repo / "out" / "fxagree" / s!"run-{stamp}"
  IO.FS.createDirAll base
  let mut exes : List (String × System.FilePath) := []
  for (side, text) in [("reference", ← referenceText repo), ("noema", ← noemaText repo)] do
    IO.FS.writeFile (base / s!"{side}.c") text
    match ← NoemaTests.PinnedGcc.compileC repo snap "tool.fxagree" text with
    | .ok b =>
      IO.FS.writeBinFile (base / s!"{side}.exe") b
      exes := exes ++ [(side, base / s!"{side}.exe")]
      IO.println s!"built {side}: {b.size} bytes"
    | .error e => do IO.println s!"FAIL build {side}: {e}"; return 1
  let selected := cases.filter fun c => args.isEmpty || args.contains c.name
  let mut failed := 0
  let mut passed := 0
  let (_, refExe) := exes.head!
  let (_, noeExe) := exes.getLast!
  for (c, idx) in selected.zip (List.range selected.length) do
    let a ← execute refExe (base / "ref" / s!"{idx}") c
    let b ← execute noeExe (base / "noema" / s!"{idx}") c
    let mut why : List String := []
    if a.limit || b.limit then why := why ++ ["a sandbox limit was hit"]
    if a.exit != b.exit then why := why ++ [s!"exit {a.exit} against {b.exit}"]
    if a.stdout != b.stdout then why := why ++ [s!"standard output differs:\n    {firstDiff a.stdout b.stdout}"]
    if a.stderr != b.stderr then why := why ++ [s!"standard error differs:\n    {firstDiff a.stderr b.stderr}"]
    if a.tree != b.tree then why := why ++ [s!"files differ: {a.tree.map (·.take 80)} against {b.tree.map (·.take 80)}"]
    if why.isEmpty then
      passed := passed + 1
      IO.println s!"PASS {c.name} (exit {a.exit}, {a.stdout.length} bytes out, {a.tree.length} files)"
    else
      failed := failed + 1
      IO.println s!"FAIL {c.name}: {"; ".intercalate why}"
  let chosen := refusals.filter fun c => args.isEmpty || args.contains c.name
  let mut refused := 0
  for (c, idx) in chosen.zip (List.range chosen.length) do
    let why ← executeRefusal noeExe (base / "refuse" / s!"{idx}") c
    if why.isEmpty then
      refused := refused + 1
      IO.println s!"PASS {c.name}"
    else
      failed := failed + 1
      IO.println s!"FAIL {c.name}: {"; ".intercalate why}"
  IO.println s!"{passed} agree, {failed} differ, of {selected.length} cases; {refused} refusals of {chosen.length} (artifacts in {base})"
  return if failed == 0 then 0 else 1

end FxAgree

def main (args : List String) : IO UInt32 := FxAgree.main args
