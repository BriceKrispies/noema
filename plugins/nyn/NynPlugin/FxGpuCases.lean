/-!
# `NynPlugin.FxGpuCases`: the agreement cases of the GPU decoders (WG-6309, G1)

Plain Lean (never ingested): the inputs both sides of the agreement read.  A case is a decoder id
(`NynPlugin.FxGpuAgree`) and its input bytes.  The generators are deterministic: fixed seeds, fixed
boundary values.
-/
namespace NynPlugin.FxGpuCases

abbrev Case := Nat × List Nat

/-- The little-endian bytes of a `u64`. -/
def w64 (v : Nat) : List Nat := (List.range 8).map fun i => (v / 256 ^ i) % 256
def w32 (v : Nat) : List Nat := (List.range 4).map fun i => (v / 256 ^ i) % 256
def words (ws : List Nat) : List Nat := ws.flatMap w64

/-- A deterministic generator (a 64-bit linear congruential step). -/
def next (s : Nat) : Nat := (s * 6364136223846793005 + 1442695040888963407) % 2 ^ 64

def randoms (seed : Nat) : Nat → List Nat
  | 0 => []
  | n + 1 => let s := next seed; s :: randoms s n

/-- The boundary values every word-sized field is tried at. -/
def edge : List Nat :=
  [0, 1, 2, 3, 4, 5, 7, 8, 9, 10, 11, 16, 17, 31, 32, 33, 127, 128, 129, 255, 256, 257, 65535, 65536,
   2 ^ 32 - 1, 2 ^ 32, 2 ^ 32 + 1, 2 ^ 33, 2 ^ 48, 2 ^ 63, 2 ^ 64 - 1]

def setAt (xs : List Nat) (i v : Nat) : List Nat := xs.mapIdx fun j x => if j = i then v else x

/-- The words of a graphics pipeline description that `descriptionOk` accepts. -/
def gfxDesc : List Nat :=
  let z := List.replicate 43 0
  let z := setAt z 1 1      -- kind graphics
  let z := setAt z 2 11     -- module a
  let z := setAt z 3 12     -- module b
  let z := setAt z 4 2      -- push count
  let z := setAt z 5 2      -- colour count
  let z := setAt z 6 1
  let z := setAt z 7 6
  let z := setAt z 10 3     -- depth format
  let z := setAt z 11 (1 + 2 + 3 * 256)  -- depth test, write, compare 3
  let z := setAt z 12 3
  let z := setAt z 13 2
  let z := setAt z 14 1
  let z := setAt z 15 32    -- stride
  let z := setAt z 16 3     -- attributes
  let z := setAt z 17 (0 + 16 * 65536 + 17 * 2 ^ 32)       -- push 0: offset 0, size 16, vertex|fragment
  let z := setAt z 18 (16 + 32 * 65536 + 16 * 2 ^ 32)      -- push 1: offset 16, size 32, fragment
  let z := setAt z 21 (2 ^ 32 + 5)
  let z := setAt z 22 (2 * 2 ^ 32 + 9)
  let z := setAt z 23 (3 * 2 ^ 32 + 1)
  let z := setAt z 29 4     -- binding count
  let z := setAt z 30 (0 + 0 * 256 + 0 * 65536 + 3 * 16777216)         -- storage buffer, set 0 binding 0, vertex|fragment
  let z := setAt z 31 (1 + 0 * 256 + 1 * 65536 + 2 * 16777216)         -- uniform, binding 1, fragment
  let z := setAt z 32 (2 + 1 * 256 + 2 * 65536 + 2 * 16777216)         -- sampled, set 1 binding 2
  let z := setAt z 33 (3 + 1 * 256 + 4 * 65536 + 1 * 16777216 + 2 ^ 32) -- storage image, writable, set 1 binding 3
  z

/-- The words of a compute pipeline description that `descriptionOk` accepts. -/
def cmpDesc : List Nat :=
  let z := List.replicate 43 0
  let z := setAt z 1 0
  let z := setAt z 2 11
  let z := setAt z 4 1
  let z := setAt z 17 (0 + 64 * 65536 + 32 * 2 ^ 32)
  let z := setAt z 29 3
  let z := setAt z 30 (0 + 0 * 65536 + 4 * 16777216)
  let z := setAt z 31 (1 + 1 * 256 + 0 * 65536 + 4 * 16777216 + 2 ^ 32)
  let z := setAt z 32 (2 + 0 * 256 + 4 * 65536 + 4 * 16777216 + 2 ^ 32)
  z

/-- A full set of bindings (twelve entries) over the graphics base. -/
def gfxBindings12 : List Nat :=
  let z := setAt gfxDesc 29 12
  let es := [0, 1, 2, 3, 4, 5, 6, 7, 8, 0, 1, 2].zipIdx.map fun (k, i) =>
    (i % 8) + (if i < 4 then 0 else 1) * 256 + k * 65536 + (1 + i % 3) * 16777216
  (List.range 12).foldl (fun acc i =>
    setAt acc (if i < 8 then 30 + i else 39 + (i - 8)) (es.getD i 0)) z

def renderMutations (base : List Nat) : List Case :=
  (List.range 43).flatMap fun i => edge.map fun v => (1, words (setAt base i v))

def renderRandom (n : Nat) : List Case :=
  let rs := randoms 12345 (n * 43)
  (List.range n).map fun k =>
    let base := if k % 2 = 0 then gfxDesc else cmpDesc
    -- two random words replace two of the base's words; the rest stay valid
    let a := rs.getD (k * 43) 0 % 43
    let b := rs.getD (k * 43 + 1) 0 % 43
    let m := rs.getD (k * 43 + 2) 0
    let m2 := rs.getD (k * 43 + 3) 0 % 2 ^ (1 + rs.getD (k * 43 + 4) 0 % 40)
    (1, words (setAt (setAt base a m2) b (m % 2 ^ (1 + m % 64))))

def renderCases : List Case :=
  [(1, words gfxDesc), (1, words cmpDesc), (1, words gfxBindings12)]
  ++ renderMutations gfxDesc ++ renderMutations cmpDesc ++ renderMutations gfxBindings12
  ++ renderRandom 1500
  ++ -- push ranges: offsets, sizes, stages against both allowed sets
  (([0, 4, 8, 64, 124, 128, 2, 126].flatMap fun off =>
     [0, 4, 8, 16, 128, 3, 2 ^ 16 - 4].flatMap fun sz =>
     [0, 1, 2, 4, 16, 17, 32, 33, 48, 2 ^ 31].flatMap fun st =>
     [17, 32].map fun al => (2, w64 (off + sz * 65536 + st * 2 ^ 32) ++ w64 al)))
  ++ ((([0, 4, 8, 12, 16, 100].flatMap fun o1 => [4, 8, 16, 32].flatMap fun s1 =>
        [0, 4, 8, 12, 16, 32, 100].flatMap fun o2 => [4, 8, 16, 32].map fun s2 =>
          (3, w64 (o1 + s1 * 65536) ++ w64 (o2 + s2 * 65536 + 7 * 2 ^ 32)))))
  ++ [(4, [0]), (4, [1]), (4, [2]), (4, [255])]
  ++ ((List.range 9).map fun k => (6, w64 k))
  ++ ((List.range 16).map fun k => (7, w64 k))
  ++ ((List.range 9).flatMap fun slot => [gfxDesc, cmpDesc].map fun d => (8, words d ++ [slot]))
  ++ ((List.range 12).map fun k => (5, words (setAt gfxBindings12 29 k) ++ [1]))
  ++ ((List.range 12).map fun k => (5, words (setAt gfxBindings12 29 k) ++ [0]))
  ++ [(9, w64 14695981039346656037), (9, w64 14695981039346656037 ++ [97]),
      (9, w64 14695981039346656037 ++ [0, 255, 1, 2, 3]), (9, w64 0 ++ [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]),
      (9, w64 (2 ^ 64 - 1) ++ (List.range 200).map (· % 256))]
  ++ [(10, words gfxDesc), (10, words cmpDesc), (10, words (List.replicate 43 (2 ^ 64 - 1)))]
  ++ ((randoms 777 20).map fun s => (10, words (randoms s 43)))

/-! ## Render graph payloads -/

/-- A record of `n` words, all zero but the assignments. -/
def rec (n : Nat) (assign : List (Nat × Nat)) : List Nat :=
  words (assign.foldl (fun acc (i, v) => setAt acc i v) (List.replicate n 0))

def handleWord (i : Nat) : Nat := if i < 8 then 6 + i else 58 + (i - 8)
def accessWord (i : Nat) : Nat := if i < 8 then 14 + i else 62 + (i - 8)

def hdr (dev samples copyOut uploads records passes pw pt : Nat) : List Nat :=
  words [dev, samples, copyOut, uploads, records, passes, pw, pt]

def resBuf (h size usage : Nat) (resident : Bool := false) : List Nat :=
  words [h, if resident then 256 else 0, size, usage, 0, 0]
def resImg (h fmt w ht usage : Nat) (resident : Bool := false) : List Nat :=
  words [h, 1 + (if resident then 256 else 0), fmt, w, ht, usage]
def resPipe (h : Nat) : List Nat := words [h, 2, 0, 0, 0, 0]
def resRel (h : Nat) : List Nat := words [h, 3, 0, 0, 0, 0]

def pad8 (xs : List Nat) : List Nat := xs ++ List.replicate ((8 - xs.length % 8) % 8) 0

def upInline (h : Nat) (bytes : List Nat) : List Nat := words [h, 0, bytes.length] ++ pad8 bytes
def upRef (h len ptr : Nat) : List Nat := words [h, 1, len, ptr]

/-- A pipeline blob: the 45-word header, then the vertex and fragment code (`kind` 0 compute, 1 graphics). -/
def blob (vertex fragment kind : Nat) : List Nat :=
  words (setAt (setAt (setAt (List.replicate 45 0) 0 vertex) 1 fragment) 3 kind)
  ++ pad8 ((List.range vertex).map (· % 251)) ++ pad8 ((List.range fragment).map (· % 241))

def bindingAssign (hs acc : List Nat) : List (Nat × Nat) :=
  (hs.zipIdx.map fun (h, i) => (handleWord i, h)) ++ (acc.zipIdx.map fun (a, i) => (accessWord i, a))

def passClear (t colour after : Nat) : List Nat := rec 66 [(0, 2), (1, t), (2, colour), (22, after)]
def passCopy (t to off after : Nat) : List Nat := rec 66 [(0, 4), (1, t), (2, to), (3, off), (22, after)]
def passDispatch (pipe gx gy gz after : Nat) (hs acc : List Nat) (push : List Nat) : List Nat :=
  rec 66 ([(0, 0), (1, pipe), (2, gx), (3, gy), (4, gz), (5, hs.length), (22, after), (23, push.length * 8)]
    ++ bindingAssign hs acc ++ (push.zipIdx.map fun (v, i) => (24 + i, v)))

/-- A draw record: `form` 0 indexed, 1 pulled, 2 indirect. -/
def passDraw (pipe form extra after : Nat) (hs acc : List Nat) : List Nat :=
  rec 66 ([(0, 1), (1, pipe), (2, form), (3, 0), (4, extra), (5, hs.length), (22, after), (23, 8),
           (24, 0x0102030405060708), (40, 31), (41, 32), (42, 0xFF00FF), (43, 33), (44, if form = 1 then 0 else 34),
           (45, 6), (46, 2), (47, 1), (48, 0), (49, 0), (50, 0), (51, 640), (52, 480), (53, 0), (54, 0),
           (55, 640), (56, 480), (57, 35)]
    ++ (if form = 2 then [(46, 36), (47, 8)] else []) ++ bindingAssign hs acc)

def passExtra (pipe form : Nat) (hs acc : List Nat) : List Nat :=
  rec 66 ([(0, 3), (1, pipe), (2, form), (5, hs.length), (23, 8), (24, 0x0102030405060708), (40, 31), (41, 32),
           (42, 0xFF00FF), (43, 33), (44, if form = 1 then 0 else 34), (45, 3), (46, 1), (47, 2), (48, 0),
           (49, 1), (50, 2), (51, 100), (52, 200), (53, 3), (54, 4), (55, 300), (56, 400)]
    ++ (if form = 2 then [(46, 36), (47, 12)] else []) ++ bindingAssign hs acc)

def dev0 : List Nat := List.replicate 13 0

/-- Device prefix: the flag, the storage range and the image dimension. -/
def devOpen (range dim : Nat) : List Nat := [1] ++ w64 range ++ w32 dim

def graphCase (dev : List Nat) (payload : List Nat) : Case := (20, dev ++ payload)

/-- A graph of one pass of the given record, no resources. -/
def onePass (pass : List Nat) (samples : Nat := 1) : List Nat := hdr 7 samples 0 0 0 1 0 0 ++ pass


def setWord (bytes : List Nat) (i v : Nat) : List Nat := bytes.take (8 * i) ++ w64 v ++ bytes.drop (8 * i + 8)

/-- The edge values of graph words. -/
def graphEdge : List Nat := [0, 1, 2, 3, 4, 5, 8, 255, 256, 65535, 65536, 2 ^ 32 - 1, 2 ^ 32, 2 ^ 63, 2 ^ 64 - 1]

/-- The sweep: every word of `payload` set to each value of `vals` (except the `skip`ped words, and the
`(word, value)` pairs `skipPair` names: a flag making a by-reference pipeline upload would have nyn's
parser read the program's memory at an address the case invents). -/
def graphSweep (dev : List Nat) (payload : List Nat) (vals : List Nat) (skip : List Nat := [])
    (skipPair : Nat → Nat → Bool := fun _ _ => false) : List Case :=
  ((List.range (payload.length / 8)).filter (fun i => !skip.contains i)).flatMap fun i =>
    (vals.filter fun v => !skipPair i v).map fun v => graphCase dev (setWord payload i v)

/-- The payload cut to `n` bytes, for a spread of `n`. -/
def graphCuts (dev payload : List Nat) (step : Nat) : List Case :=
  ((List.range (payload.length / step + 1)).map fun k => graphCase dev (payload.take (k * step)))
  ++ [graphCase dev (payload.take (payload.length - 1)), graphCase dev (payload ++ [0]), graphCase dev (payload ++ w64 0)]

def hs3 : List Nat := [100, 101, 102]
def ac3 : List Nat := [1, 2, 3]

/-- One graph with every record kind: resources, a release, three uploads, and four passes. -/
def bigGraph : List Nat :=
  hdr 7 1 0 3 4 4 0 0
  ++ resBuf 100 64 3 ++ resImg 101 1 2 2 6 ++ resPipe 102 ++ resRel 103
  ++ upInline 100 ((List.range 16).map (· + 1)) ++ upInline 101 ((List.range 16).map (· * 3 % 256))
  ++ upInline 102 (blob 8 0 0 |> fun bs => bs)
  ++ passClear 101 0xFFFF 0
  ++ passDispatch 102 1 2 3 1 hs3 ac3 [1, 2]
  ++ passDraw 102 0 1 3 hs3 ac3 ++ passExtra 102 0 hs3 ac3
  ++ passCopy 101 100 4 7

/-- A graph with one pass of each draw form and its extras. -/
def drawGraph (form : Nat) : List Nat :=
  onePass (passDraw 9 form 2 0 hs3 ac3 ++ passExtra 10 form hs3 ac3 ++ passExtra 11 form hs3 ac3)

/-- Graphs with a ref upload: a buffer and an image named by address. -/
def refGraph (len imgLen ptr : Nat) : List Nat :=
  hdr 7 1 0 2 2 1 0 0 ++ resBuf 100 64 3 ++ resImg 101 1 2 2 6
  ++ upRef 100 len ptr ++ upRef 101 imgLen ptr ++ passClear 101 1 0

def graphCases : List Case :=
  let g1 := bigGraph
  let bigSkip := (List.range (g1.length / 8)).filter fun i => i ≥ 91 && !([0, 1, 22].any fun r => (i - 91) % 66 = r)
  [graphCase dev0 g1]
  ++ graphSweep dev0 g1 graphEdge bigSkip (fun i v => i = 43 && v = 1)
  ++ graphCuts dev0 g1 8
  ++ (List.range 3).flatMap (fun form =>
      let g := drawGraph form
      [graphCase dev0 g] ++ graphSweep dev0 g [0, 1, 2 ^ 32, 2 ^ 64 - 1] ++ graphCuts dev0 g 40)
  ++ -- each pass kind alone, every word, the full edge set
     ([passClear 5 0xFF 0, passCopy 5 6 8 0, passDispatch 5 1 1 1 0 [7, 8] [1, 2] [1],
       passDispatch 5 65535 0 65536 0 (List.range 12) ((List.range 12).map (· % 4)) [],
       passDraw 5 0 0 0 [1, 2] [1, 3]].flatMap fun p =>
        [graphCase dev0 (onePass p)] ++ graphSweep dev0 (onePass p) graphEdge)
  ++ -- the msaa sample count with a loading draw
     [graphCase dev0 (onePass (rec 66 [(0, 1), (1, 9), (2, 0), (5, 0), (40, 3), (43, 4), (44, 5), (45, 1), (46, 1), (48, 1)]) 4),
      graphCase dev0 (onePass (rec 66 [(0, 1), (1, 9), (2, 0), (5, 0), (40, 3), (43, 4), (44, 5), (45, 1), (46, 1)]) 4)]
  ++ -- ref uploads against a device
     ([devOpen 1000 16, devOpen 8192 16, devOpen 100000 2, dev0].flatMap fun d =>
       [(16, 16, 4096), (4096, 16, 4096), (5000, 16, 4096), (16, 64, 0), (0, 16, 4096), (16, 0, 4096),
        (1000, 1000, 4096), (16, 17, 4096)].map fun (a, b, p) => graphCase d (refGraph a b p))
  ++ -- the device bounds on an inline buffer and image upload
     ([devOpen 1000 16, devOpen 8192 1, devOpen 8192 2].map fun d => graphCase d bigGraph)
  ++ -- random pass sequences, with `after` masks
     ((List.range 120).map fun k =>
       let rs := randoms (900 + k) 8
       let after := (rs.getD 0 0) % (2 ^ (k % 5))
       graphCase dev0 (hdr 7 1 0 0 0 4 0 0 ++ passClear 5 1 0 ++ passCopy 5 6 0 (after % 2)
         ++ passDispatch 8 1 1 1 (after % 4) [7] [1] [] ++ passDraw 9 (k % 3) (k % 3) (after % 8) [1] [1]
         ++ (List.range (k % 3)).flatMap (fun _ => passExtra 3 (k % 3) [1] [1])))

def imageCases : List Case :=
  let masks := [6, 2 + 4 + 16, 2 + 32, 4 + 16, 4 + 32, 2, 0, 64, 6 + 2 ^ 32, 6 + 7 * 2 ^ 32, 6 + 2 ^ 40, 6 + 255 * 2 ^ 40,
                6 + 3 * 2 ^ 48, 6 + 2 ^ 56, 16 + 3 * 2 ^ 48, 16 + 3 * 2 ^ 48 + 2 ^ 32, 4 + 16 + 3 * 2 ^ 48, 52 + 3 * 2 ^ 48, 0x34]
  (masks.flatMap fun m => [(1, 1), (2, 2), (4, 4), (5, 3), (16, 16), (17, 33), (4096, 4096), (65536, 1), (2 ^ 32 + 3, 2)].map fun (w, h) =>
      (22, w64 m ++ w64 w ++ w64 h))
  ++ ([1, 2, 5, 6, 7, 8, 3, 4, 0, 9].flatMap fun code => [(25, w64 code), (26, w64 (code * 7 + 2)), (26, w64 37), (26, w64 43),
        (26, w64 100), (26, w64 97), (26, w64 16), (26, w64 9), (26, w64 126)])
  ++ ([37, 43, 100, 97, 16, 9, 126, 0].flatMap fun vk =>
      [(1, 1, 1, 1), (4, 4, 3, 1), (7, 5, 1, 6), (2 ^ 31, 2 ^ 31, 1, 1), (2 ^ 32 - 1, 2 ^ 32 - 1, 16, 256), (13, 9, 4, 2)].map fun (w, h, l, y) =>
        (23, w64 vk ++ w64 w ++ w64 h ++ w64 l ++ w64 y))
  ++ ([(1, 4, 4, 6, 64), (1, 4, 4, 6, 63), (1, 4, 4, 2, 64), (1, 4, 4, 4, 64), (1, 0, 4, 6, 0), (1, 4, 2 ^ 20, 6, 0),
       (2, 3, 3, 6 + 2 ^ 32, 64), (6, 8, 4, 6 + 2 ^ 32, 8 * 4 * 8 + 4 * 2 * 8 + 2 * 1 * 8), (5, 4, 4, 6, 64),
       (7, 4, 4, 6, 32), (8, 4, 4, 6, 16), (9, 4, 4, 6, 64)].flatMap fun (f, w, h, m, bytes) =>
       [(24, w64 f ++ w64 w ++ w64 h ++ w64 m ++ w64 bytes ++ w64 4096),
        (24, w64 f ++ w64 w ++ w64 h ++ w64 m ++ w64 bytes ++ w64 2)])

/-- Pipeline blobs: well formed and one field off. -/
def blobCases : List Case :=
  let ok := [blob 8 0 0, blob 8 12 1, blob 4 4 1, blob 16 0 0]
  ok.flatMap (fun bl => [(21, bl)] ++ ((List.range 12).flatMap fun i =>
      [0, 1, 4, 3, 2 ^ 32, 2 ^ 64 - 1].map fun v => (21, setWord bl i v))
    ++ [(21, bl.take 359), (21, bl.take 360), (21, bl ++ [0]), (21, bl ++ w64 0)])
  ++ [(21, []), (21, List.replicate 360 0)]

/-! ## The device family's pure parts (ids 40 to 44) -/

/-- A SPIR-V instruction: the opcode and the operand words. -/
def spvOp (opcode : Nat) (operands : List Nat) : List Nat :=
  w32 ((operands.length + 1) * 65536 + opcode) ++ operands.flatMap w32

/-- The bytes of a name as operand words, zero padded to a whole word (a terminator always present). -/
def spvName (chars : List Nat) : List Nat :=
  let padded := chars ++ List.replicate (4 - chars.length % 4) 0
  (List.range (padded.length / 4)).map fun i =>
    padded.getD (4 * i) 0 + 256 * padded.getD (4 * i + 1) 0 + 65536 * padded.getD (4 * i + 2) 0
      + 16777216 * padded.getD (4 * i + 3) 0

def spvHead : List Nat := w32 119734787 ++ w32 66304 ++ w32 0 ++ w32 20 ++ w32 0

def spvEntry (model : Nat) (name : List Nat) : List Nat :=
  spvOp 15 ([model, 1] ++ spvName name)

def spvCaps (caps : List Nat) : List Nat := caps.flatMap fun c => spvOp 17 [c]

def mainName : List Nat := [109, 97, 105, 110]

def spvCases : List Case :=
  let caps := [0, 1, 9, 10, 11, 12, 22, 25, 28, 29, 30, 31, 32, 33, 34, 35, 39, 43, 44, 45, 46, 47, 49, 50,
    51, 55, 56, 61, 62, 63, 64, 65, 66, 67, 68, 4427, 4433, 4434, 4435, 4436, 4441, 4442, 4448, 4449, 4450,
    4466, 5301, 5302, 5306, 5307, 5308, 5309, 5345, 5379]
  let unknown := [2, 3, 4, 5, 8, 21, 4428, 5300, 5380, 65535, 65536]
  let each := (caps ++ unknown).map fun c => (44, spvHead ++ spvCaps [1, c] ++ spvEntry 5 mainName)
  let models := [0, 1, 4, 5, 6, 2 ^ 32 - 1].map fun m => (44, spvHead ++ spvCaps [1] ++ spvEntry m mainName)
  let all := [(44, spvHead ++ spvCaps (caps ++ [3, 7]) ++ spvEntry 5 mainName),
    (44, spvHead ++ spvEntry 5 mainName ++ spvCaps [1]),
    (44, spvHead ++ spvEntry 5 mainName ++ spvEntry 0 [97, 98, 99]),
    (44, spvHead ++ spvOp 17 [1, 9] ++ spvEntry 5 mainName),
    (44, spvHead ++ spvOp 99 [1, 2, 3] ++ spvEntry 5 mainName),
    (44, spvHead ++ spvOp 15 [5, 1] ++ spvEntry 5 mainName),
    (44, spvHead ++ spvOp 15 [5, 1, 0x61]),
    (44, spvHead ++ spvCaps [1]), (44, spvHead), (44, []), (44, spvHead.take 19),
    (44, spvHead ++ spvEntry 5 (List.replicate 126 97)),
    (44, spvHead ++ spvEntry 5 (List.replicate 127 97)),
    (44, spvHead ++ spvEntry 5 (List.replicate 128 97)),
    (44, spvHead ++ spvEntry 5 (List.replicate 200 97)),
    (44, spvHead ++ spvEntry 5 []),
    (44, spvHead ++ spvOp 15 [5, 1, 0x64636261]),
    (44, spvHead ++ spvOp 15 [5, 1, 0x64636261, 0x68676665]),
    (44, spvHead ++ w32 0), (44, spvHead ++ w32 (65536 * 9 + 17)),
    (44, w32 119734786 ++ spvHead.drop 4 ++ spvEntry 5 mainName),
    (44, spvHead ++ spvEntry 5 mainName ++ [1, 2, 3])]
  each ++ models ++ all

def deviceCases : List Case :=
  ((List.range 50).map fun k => (40, w64 k)) ++ [(40, w64 (2 ^ 32 + 1)), (40, w64 (2 ^ 64 - 1)), (40, [])]
  ++ ((List.range 16).map fun c => (41, w64 c)) ++ [(41, w64 (2 ^ 32 + 3)), (41, w64 (2 ^ 64 - 1))]
  ++ [(42, w64 0), (42, w64 14695981039346656037 ++ [97]), (42, w64 14695981039346656037 ++ [97, 98, 99]),
      (42, w64 1 ++ (List.range 70).map (fun i => (i * 7 + 3) % 256)), (42, w64 (2 ^ 64 - 1) ++ [0, 255])]
  ++ ((List.range 140).map fun n => (43, (List.range n).map fun i => (i * 7 + 3) % 256))
  ++ [(43, [97, 98, 99]), (43, List.replicate 1000 255)]
  ++ spvCases

def allCases : List Case := renderCases ++ graphCases ++ imageCases ++ blobCases ++ deviceCases

end NynPlugin.FxGpuCases
