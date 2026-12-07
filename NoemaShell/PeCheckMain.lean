import NoemaShell.PeCheck
import NoemaShell.Telemetry
/-!
# `noema-pecheck`: the default-deny byte check of an executable (WG-6428)

`noema-pecheck --policy NAME --exe FILE --map FILE [--json OUT] [--expect-refused RULE] [--starts OUT]`
(`--starts` writes the address of every instruction the decoder finds, to compare with a disassembler)

Exit 0 when the executable is accepted (or, with `--expect-refused RULE`, when it is refused with a
violation of that rule: the negative fixtures); 1 otherwise; 2 on a usage error.
-/
open Noema Noema.Json Noema.Pe NoemaShell

structure Cfg where
  policy : String := ""
  exe : String := ""
  map : String := ""
  json : String := ""
  expect : Option String := none
  starts : String := ""

def parseArgs : List String → Cfg → Cfg
  | "--policy" :: s :: r, c => parseArgs r { c with policy := s }
  | "--exe" :: s :: r, c => parseArgs r { c with exe := s }
  | "--map" :: s :: r, c => parseArgs r { c with map := s }
  | "--json" :: s :: r, c => parseArgs r { c with json := s }
  | "--starts" :: s :: r, c => parseArgs r { c with starts := s }
  | "--expect-refused" :: s :: r, c => parseArgs r { c with expect := some s }
  | _ :: r, c => parseArgs r c
  | [], c => c

def main (args : List String) : IO UInt32 := NoemaShell.Telemetry.withSwitch args fun args => do
  let c := parseArgs args {}
  match PeCheck.policyOf c.policy with
  | none => IO.eprintln s!"usage: noema-pecheck --policy NAME --exe FILE --map FILE [--json OUT] [--expect-refused RULE] (unknown policy '{c.policy}')"; return 2
  | some pol =>
    if c.exe.isEmpty || c.map.isEmpty then
      IO.eprintln "usage: noema-pecheck --policy NAME --exe FILE --map FILE"; return 2
    let o ← PeCheck.checkFiles pol c.exe c.map
    unless c.json.isEmpty do IO.FS.writeFile c.json (o.json.render ++ "\n")
    unless c.starts.isEmpty do
      let st := instructionStarts pol (← IO.FS.readBinFile c.exe) (← IO.FS.readFile c.map)
      IO.FS.writeFile c.starts ("\n".intercalate (st.toList.map fun a => String.ofList (Nat.toDigits 16 a)) ++ "\n")
    let v := o.verdict
    IO.println s!"{c.exe}: {if v.ok then "ACCEPTED" else "REFUSED"} under policy {pol.name}: {v.insns} instructions, entry {v.entry}"
    for x in v.violations do IO.println s!"  [{x.rule}] x{x.count}: {x.detail}"
    for (r, ns) in v.uses do IO.println s!"  uses {r}: {", ".intercalate ns}"
    match c.expect with
    | some rule =>
      if v.violations.any (·.rule == rule) then do IO.println s!"expected refusal '{rule}': seen"; return 0
      else do IO.println s!"expected refusal '{rule}': NOT seen"; return 1
    | none => return if v.ok then 0 else 1
