import Noema.Core.Machine
import Noema.Core.Check
import Noema.Lib.Stdlib

/-!
# Run NormalizationTest.txt through std.str.nfc, nfd and is_nfc (WG-6906)

The `noemanormtest` executable (`lake exe noemanormtest <path to NormalizationTest.txt>`). The file is read at run time:
it is data, never code. Every data row is checked against the conformance rules of the file that the Noema std can
answer: NFC of columns 1 to 3 is column 2, NFD of columns 1 to 3 is column 3, is_nfc of column 2 holds, and is_nfc of
column 1 holds exactly when column 1 is column 2. Columns 4 and 5 (NFKC, NFKD) are not provided by the std, so they are
not checked.

It prints progress every 2000 rows, the first twenty failing rows with their failing checks, and the totals; the exit
code is 0 only when no row fails. The std runs as native code (the reference machine is compiled into the executable).
-/
open Noema Noema.Regex.Dsl Noema.Stdlib

def runB (b : B) : Outcome := (runFast program 50000000 (.start b.run)).1

def strOf : Outcome → Option String
  | .value (.lit (.str s)) => some s
  | _ => none

def boolOf : Outcome → Option Bool
  | .value (.lit (.bool b)) => some b
  | _ => none

def nfcOf (s : String) : Option String := strOf (runB (callT "std.str.nfc" [] [strB s]))
def nfdOf (s : String) : Option String := strOf (runB (callT "std.str.nfd" [] [strB s]))
def isNfcOf (s : String) : Option Bool := boolOf (runB (callT "std.str.is_nfc" [] [strB s]))

def hexVal (c : Char) : Nat :=
  if c.isDigit then c.toNat - '0'.toNat
  else if 'A' ≤ c && c ≤ 'F' then c.toNat - 'A'.toNat + 10
  else if 'a' ≤ c && c ≤ 'f' then c.toNat - 'a'.toNat + 10
  else 0

def hexNat (h : String) : Nat := h.foldl (fun n c => n * 16 + hexVal c) 0

/-- The string of the code points of a column ("0041 0301" is the two characters). -/
def column (field : String) : String :=
  String.join (((field.splitOn " ").filter (· ≠ "")).map fun h => (Char.ofNat (hexNat h)).toString)

/-- The names of the checks a row fails (empty when it passes). -/
def checkRow (c1 c2 c3 : String) : List String :=
  let checks : List (String × Bool) := [
    ("nfc(c1)=c2", nfcOf c1 == some c2),
    ("nfc(c2)=c2", nfcOf c2 == some c2),
    ("nfc(c3)=c2", nfcOf c3 == some c2),
    ("nfd(c1)=c3", nfdOf c1 == some c3),
    ("nfd(c2)=c3", nfdOf c2 == some c3),
    ("nfd(c3)=c3", nfdOf c3 == some c3),
    ("is_nfc(c2)", isNfcOf c2 == some true),
    ("is_nfc(c1)=(c1==c2)", isNfcOf c1 == some (c1 == c2))]
  checks.filterMap fun (name, ok) => if ok then none else some name

def progressEvery : Nat := 2000

def main (args : List String) : IO UInt32 := do
  match args.head? with
  | none =>
    IO.eprintln "usage: lake exe noemanormtest <NormalizationTest.txt>"
    return 2
  | some path =>
    let text ← IO.FS.readFile path
    let mut rows := 0
    let mut failures := 0
    for line in text.splitOn "\n" do
      let body := (line.splitOn "#").headD ""
      if body.isEmpty || body.startsWith "@" then
        continue
      match body.splitOn ";" with
      | c1 :: c2 :: c3 :: _ :: _ :: _ =>
        rows := rows + 1
        let bad := checkRow (column c1) (column c2) (column c3)
        unless bad.isEmpty do
          failures := failures + 1
          if failures ≤ 20 then
            IO.println s!"FAIL {line}: {bad}"
        if rows % progressEvery == 0 then
          IO.println s!"progress rows {rows} failures {failures}"
      | _ => pure ()
    IO.println s!"normalization rows {rows}, failing rows {failures}"
    return (if failures == 0 then 0 else 1)
