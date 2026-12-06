import NynPlugin.FxGpuRender
import NynPlugin.FxGpuGraph
import NynPlugin.FxGpuDevice
/-!
# `NynPlugin.FxGpuAgree`: the agreement entry of the GPU decoders (WG-6309, G1)

One Noema program that runs every ported validator and decoder on bytes.  A case is a list of numbers:
the decoder id, then the input bytes.  `agree` answers one line `<id>:<result>` per case, in the format
`plugins/nyn/harness/gpu_ref.c` prints for nyn's own C, so the two outputs compare as text.

The ids: render family 1 to 19 (`FxGpuRender`), graph parser 20 to 39, device family 40 and up.
-/
namespace NynPlugin.FxGpu

def boolText (b : Bool) : String := if b then "1" else "0"

def natText (n : Nat) : String := Nat.repr n

/-- The render family's cases (ids 1 to 19). -/
def renderCase (id : Nat) (b : Array Nat) : String :=
  if id = 1 then boolText (descriptionOk b)
  else if id = 2 then boolText (rangeOk (wd b 0) (wd b 1))
  else if id = 3 then boolText (rangesOverlap (wd b 0) (wd b 1))
  else if id = 4 then natText (stagesAllowed (b.getD 0 0 ≠ 0))
  else if id = 5 then boolText (bindingsOk b (b.getD 344 0 ≠ 0))
  else if id = 6 then natText (descriptorType (wd b 0))
  else if id = 7 then natText (vkStages (wd b 0))
  else if id = 8 then natText (attributeWord b (b.getD 344 0))
  else if id = 9 then natText (fnvFold (wd b 0) (slice b 8 (b.size - 8)))
  else if id = 10 then natText (keyFingerprint b)
  else "?"

/-- The graph parser's cases (ids 20 to 39). -/
def graphCase (id : Nat) (b : Array Nat) : String :=
  if id = 20 then
    graphDump (slice b 13 (b.size - 13)).toArray #[] (b.size - 13)
      { open_ := b.getD 0 0 % 2 = 1, range := le b 1 8, dim := le b 9 4 }
  else if id = 21 then (let w := blobWhy b 0 b.size; w)
  else if id = 22 then
    (match imageShape (wd b 0) (wd b 1) (wd b 2) with
     | none => "-"
     | some (usage, levels, layers, samples) =>
       joinWith ":" [natText usage, natText levels, natText layers, natText samples])
  else if id = 23 then
    natText (texelTotal (wd b 0 % two32) (wd b 1) (wd b 2) (wd b 3 % two32) (wd b 4 % two32))
  else if id = 24 then
    imageTexelsWhy { handle := 0, kind := 1, resident := false, w0 := wd b 0, w1 := wd b 1, w2 := wd b 2,
                     w3 := wd b 3 } (wd b 4) (wd b 5 % two32)
  else if id = 25 then natText (vkFormatOf (wd b 0))
  else if id = 26 then natText (texelBytes (wd b 0 % two32))
  else "?"

/-- The device family's cases (ids 40 to 49). -/
def deviceCase (id : Nat) (b : Array Nat) : String :=
  if id = 40 then natText (payloadNeed (wd b 0 % two32))
  else if id = 41 then
    (match formatRow (wd b 0 % two32) with
     | none => "-"
     | some (bytes, depth, vk) => joinWith ":" [natText bytes, natText depth, natText vk])
  else if id = 42 then natText (fnvFold (wd b 0) (slice b 8 (b.size - 8)))
  else if id = 43 then sha256Hex (slice b 0 b.size)
  else if id = 44 then spvScanText b
  else "?"

def runCase (id : Nat) (b : Array Nat) : String :=
  if id < 20 then renderCase id b else if id < 40 then graphCase id b
  else if id < 50 then deviceCase id b else "?"

/-- The low `k` bytes of `x`, pushed low byte first. -/
def pushBytes (acc : Array Nat) (x : Nat) : Nat → Array Nat
  | 0 => acc
  | k + 1 => pushBytes (acc.push (x % 256)) (x / 256) k

/-- The bytes of packed input: seven bytes to a number, low byte first, `remaining` bytes in all. -/
def unpackInto (acc : Array Nat) : List Nat → Nat → Array Nat
  | [], _ => acc
  | x :: xs, remaining =>
    let take := if remaining < 7 then remaining else 7
    unpackInto (pushBytes acc x take) xs (remaining - take)

/-- A case is `[id, byte count, packed bytes...]`: the answer line of each, in order. -/
def runCases : List (List Nat) → String
  | [] => ""
  | c :: rest =>
    match c with
    | [] => runCases rest
    | id :: more =>
      match more with
      | [] => runCases rest
      | count :: packed =>
        String.append (String.append (String.append (natText id) ":")
          (runCase id (unpackInto #[] packed count)))
          (String.append "\n" (runCases rest))

/-- The entry: every case of the input, one answer line each. -/
def agree (cases : List (List Nat)) : String := runCases cases

end NynPlugin.FxGpu
