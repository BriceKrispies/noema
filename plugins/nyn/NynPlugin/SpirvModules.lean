import NynPlugin.SpirvKir
/-!
# `NynPlugin.SpirvModules`: the kernels the Noema emitter generates (WG-6399)

Each entry is a nyn kernel as `NynPlugin.SpirvKir` data.  Until nyn can dump its HIR, an entry is
written down by hand from the kernel's Nyn source (`tools/nemora_kernels/src/*.nyn`, and
`libraries/gpu/src/kernel.nyn` for the callees) and checked by the only judge there is: the bytes
of nyn's own module (`noema-spirv table`).  A module listed here is *generated*; one that is not
listed has no Noema bytes yet.
-/
namespace NynPlugin
namespace Spv

def tU32 : KTy := .prim K.primU32
def tI32 : KTy := .prim K.primI32
def tF32 : KTy := .prim K.primF32

def litU (v : Int) : KNode := nLit K.kIntConst tU32 v
def litI (v : Int) : KNode := nLit K.kIntConst tI32 v
/-- An `f32` literal given by its IEEE bit pattern. -/
def litF (bits : Int) : KNode := nLit K.kFloatConst tF32 bits

def f1 : Int := 1065353216
def f2 : Int := 1073741824
def f0 : Int := 0

/-! ### The vertex pair of the fullscreen triangle -/

/-- The type arena of the fullscreen-triangle vertex kernels: `Vertex { index, instance }`,
`vec4(f32)` and the one-member interface record `{ position: vec4(f32) }`. -/
def fullscreenRecs : List KRec :=
  [ { vector := false, members := [tU32, tU32], flats := [] },
    { vector := true, members := [tF32, tF32, tF32, tF32], flats := [] },
    { vector := false, members := [.rc 1], flats := [] } ]

/-- `gpu.kernel.v4(x, y, z, w: f32) -> vec4(f32)`. -/
def bodyV4 : KBody :=
  { identity := 1, result := .rc 1,
    locals := [⟨tF32, false⟩, ⟨tF32, false⟩, ⟨tF32, false⟩, ⟨tF32, false⟩],
    params := [0, 1, 2, 3],
    nodes :=
      [ nLocal tF32 0, nLocal tF32 1, nLocal tF32 2, nLocal tF32 3,
        nFieldInit 0 0, nFieldInit 1 1, nFieldInit 2 2, nFieldInit 3 3,
        nAggregate (.rc 1) [4, 5, 6, 7] ],
    root := some 8 }

/-- The tail of both entry bodies: `FullscreenOut.{ position = v4(ux * 2.0 - 1.0, uy * 2.0 - 1.0,
0.0, 1.0) }`, as nodes from index `b` on; `ux` and `uy` are locals `lx` and `ly`.  Returns the nodes
and the index of the aggregate. -/
def fullscreenTail (b lx ly : Nat) : List KNode × Nat :=
  ( [ nLocal tF32 lx, litF f2, nBin tF32 K.opMul b (b + 1), litF f1, nBin tF32 K.opSub (b + 2) (b + 3),
      nLocal tF32 ly, litF f2, nBin tF32 K.opMul (b + 5) (b + 6), litF f1,
      nBin tF32 K.opSub (b + 7) (b + 8),
      litF f0, litF f1, nFnValue,
      nCall (.rc 1) 1 [b + 12, b + 4, b + 9, b + 10, b + 11],
      nFieldInit 0 (b + 13), nAggregate (.rc 2) [b + 14] ],
    b + 15 )

/-- `img_tonemap__fullscreen_vs`: `i := v.index; ux := ((i << 1) & 2) as f32; uy := (i & 2) as f32`. -/
def fullscreenVs : KKernel :=
  let tail := fullscreenTail 15 2 3
  let head : List KNode :=
    [ nLocal (.rc 0) 0, nField tU32 0 0, nLet 1 1,
      nLocal tU32 1, litI 1, nBin tU32 K.opShl 3 4, litU 2, nBin tU32 K.opAnd 5 6, nConvert tF32 7,
      nLet 2 8,
      nLocal tU32 1, litU 2, nBin tU32 K.opAnd 10 11, nConvert tF32 12, nLet 3 13 ]
  { name := "img_tonemap__fullscreen_vs", stage := 0, earlyDepth := false, contract := true,
    recs := fullscreenRecs,
    bodies :=
      [ { identity := 0, result := .rc 2,
          locals := [⟨.rc 0, false⟩, ⟨tU32, false⟩, ⟨tF32, false⟩, ⟨tF32, false⟩],
          params := [0],
          nodes := head ++ tail.1 ++ [nBlock (.rc 2) true [2, 9, 14, tail.2]],
          root := some (15 + 16) },
        bodyV4 ],
    entry := 0 }

/-- `img_taa_debug__dbg_taa_vs`: `ux := ((v.index << (1 as u32)) & (2 as u32)) as f32;
uy := (v.index & (2 as u32)) as f32`. -/
def dbgTaaVs : KKernel :=
  let tail := fullscreenTail 14 1 2
  let head : List KNode :=
    [ nLocal (.rc 0) 0, nField tU32 0 0, litU 1, nBin tU32 K.opShl 1 2, litU 2, nBin tU32 K.opAnd 3 4,
      nConvert tF32 5, nLet 1 6,
      nLocal (.rc 0) 0, nField tU32 0 8, litU 2, nBin tU32 K.opAnd 9 10, nConvert tF32 11, nLet 2 12 ]
  { name := "img_taa_debug__dbg_taa_vs", stage := 0, earlyDepth := false, contract := true,
    recs := fullscreenRecs,
    bodies :=
      [ { identity := 0, result := .rc 2,
          locals := [⟨.rc 0, false⟩, ⟨tF32, false⟩, ⟨tF32, false⟩],
          params := [0],
          nodes := head ++ tail.1 ++ [nBlock (.rc 2) true [7, 13, tail.2]],
          root := some (14 + 16) },
        bodyV4 ],
    entry := 0 }

/-- Every kernel the emitter generates, in the order it was landed. -/
def modules : List KKernel := [fullscreenVs, dbgTaaVs]

end Spv
end NynPlugin
