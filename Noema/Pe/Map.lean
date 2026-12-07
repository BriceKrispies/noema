/-!
# The linker map (WG-6428)

The checker attributes every byte of code to the object it came from with the linker's own account of
the layout: `-Wl,-Map` prints, for each output section, the input sections it was made of with their
address, size and object file, and the global symbols each defines.  The build writes the map in the same
tool run as the executable and records its hash beside the executable's.

`parseMap` reads the part of the map after `Linker script and memory map`: lines of the form
` .text   0x0000000140001000   0x430 C:/.../crt2.o` (the name alone on a line when it is long, the numbers
on the next), symbol lines `   0x00000001400013f0   mainCRTStartup`, and `*fill*` padding.
-/
namespace Noema.Pe

structure InSec where
  name : String
  addr : Nat
  size : Nat
  obj : String
deriving Repr, BEq

structure LinkMap where
  secs : List InSec
  syms : List (String × Nat)
deriving Repr

def hexDigit (c : Char) : Option Nat :=
  if '0' ≤ c ∧ c ≤ '9' then some (c.toNat - 48)
  else if 'a' ≤ c ∧ c ≤ 'f' then some (c.toNat - 87)
  else if 'A' ≤ c ∧ c ≤ 'F' then some (c.toNat - 55)
  else none

/-- `0x...` as a number. -/
def hexOf? (t : String) : Option Nat :=
  match t.toList with
  | '0' :: 'x' :: cs =>
    if cs.isEmpty then none else cs.foldlM (fun a c => (hexDigit c).map fun d => a * 16 + d) 0
  | _ => none

def words (s : String) : List String := (s.splitOn " ").filter fun w => w ≠ ""

structure MapSt where
  started : Bool := false
  pending : Option String := none
  secs : List InSec := []
  syms : List (String × Nat) := []

def isSecName (t : String) : Bool := t.startsWith "." || t == "COMMON" || t == "*fill*"

def mapLine (st : MapSt) (line : String) : MapSt :=
  if !st.started then
    if (line.splitOn "Linker script and memory map").length > 1 then { st with started := true } else st
  else
    let ws := words (line.replace "\r" "")
    let pushSec (nm : String) (a s : Nat) (rest : List String) : MapSt :=
      { st with pending := none,
                secs := { name := nm, addr := a, size := s,
                          obj := if rest.isEmpty then "*fill*" else " ".intercalate rest } :: st.secs }
    match st.pending with
    | some nm =>
      match ws with
      | a :: s :: rest =>
        match hexOf? a, hexOf? s with
        | some a', some s' => pushSec nm a' s' rest
        | _, _ => { st with pending := none }
      | _ => { st with pending := none }
    | none =>
      if !line.startsWith " " then st
      else
        match ws with
        | [t] => if isSecName t && t.startsWith "." then { st with pending := some t } else st
        | t0 :: t1 :: t2 :: rest =>
          match hexOf? t0, hexOf? t1 with
          | some a, some s =>
            -- a data directive of the linker script (`LONG 0x0`): constructor and destructor list ends
            if t2 == "LONG" || t2 == "QUAD" || t2 == "SHORT" || t2 == "BYTE" then pushSec ".ldata" a s ["(linker script)"]
            else st
          | _, _ =>
            match hexOf? t1, hexOf? t2 with
            | some a, some s => if isSecName t0 then pushSec t0 a s rest else st
            | _, _ => st
        | [t0, t1] =>
          match hexOf? t0 with
          | some a => if t1.startsWith "=" || t1.startsWith "(" then st else { st with syms := (t1, a) :: st.syms }
          | none => st
        | _ => st

def parseMap (text : String) : LinkMap :=
  let st := (text.splitOn "\n").foldl mapLine {}
  { secs := st.secs.reverse, syms := st.syms.reverse }

end Noema.Pe
