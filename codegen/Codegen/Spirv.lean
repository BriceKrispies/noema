/-!
# `Codegen.Spirv`: a general SPIR-V module model and its binary printer (WG-6399)

The target-neutral half of the SPIR-V emitter, general and source-language free: the module a
lowering builds, the instruction words it writes and the bytes a `.spv` file holds.  Nothing here
knows nyn: opcodes are numbers the SPIR-V specification assigns, and the module builder keeps only
what the binary format itself requires (docs/design/spirv-emitter.md, section 4).

* **Sections.**  An instruction is appended to a section of the module's logical layout
  (capabilities, extensions, imports, memory model, entry points, execution modes, names,
  annotations, types/constants/globals, functions); `words` concatenates the sections in the
  specification's order, so a mis-ordered module cannot be built.
* **Ids.**  `fresh` allocates the next result id (ids start at 1).
* **Unique types and constants.**  `declare` writes a type or constant once: an identical
  (opcode, operands) returns the id it was given the first time.
* **Printer.**  `words` is the header (magic, version, generator 0, id bound, schema 0) followed by
  the sections; `bytes` is those words little-endian.  An instruction longer than 65535 words has no
  encoding: it is counted and `words`/`bytes` then answer `none`, never a truncation.
* **Reader.**  `decode` splits a module's words back into its header and instructions.  A decoded
  module re-encoded must equal its input; that is the printer's check against modules produced by
  another compiler (`noema-spirv roundtrip`).

Written in the ingestible Lean subset (structural recursion, `Nat`, `String`, `List`, `Option`; no
`Char`, `Array`, type classes), like the other `Codegen` layers.
-/
namespace Codegen
namespace Spirv

/-- The sections of a module's logical layout, in the order the specification fixes. -/
def secCapabilities : Nat := 0
def secExtensions : Nat := 1
def secImports : Nat := 2
def secMemoryModel : Nat := 3
def secEntryPoints : Nat := 4
def secExecutionModes : Nat := 5
def secNames : Nat := 6
def secAnnotations : Nat := 7
def secGlobals : Nat := 8
def secFunctions : Nat := 9
def secCount : Nat := 10

/-- The magic number a module starts with. -/
def magic : Nat := 119734787

/-- The longest instruction a sixteen-bit word count can state. -/
def maxWords : Nat := 65535

def word32 : Nat := 4294967296

/-- A module under construction. Each section holds its instructions newest first, each as its
words (the opcode word first). -/
structure SMod where
  secs : List (List (List Nat))
  next : Nat
  version : Nat
  declared : List (List Nat × Nat)
  overlong : Nat

def SMod.empty : SMod :=
  { secs := [[], [], [], [], [], [], [], [], [], []], next := 1, version := 65536, declared := [],
    overlong := 0 }

/-- Replace element `i` of a list by `f` of it. -/
def updateAt : Nat → (List (List Nat) → List (List Nat)) → List (List (List Nat)) →
    List (List (List Nat))
  | _, _, [] => []
  | 0, f, s :: rest => f s :: rest
  | n + 1, f, s :: rest => s :: updateAt n f rest

/-- State `v` in the header instead of the default version. -/
def SMod.setVersion (m : SMod) (v : Nat) : SMod := { m with version := v }

/-- Allocate a fresh result id. -/
def SMod.fresh (m : SMod) : Nat × SMod := (m.next, { m with next := m.next + 1 })

/-- The opcode word of an instruction of `count` words. -/
def opWord (op count : Nat) : Nat := count * 65536 + op

/-- Append one instruction to section `sec`. `ops` are the words after the opcode word. -/
def SMod.emit (m : SMod) (sec op : Nat) (ops : List Nat) : SMod :=
  let count := ops.length + 1
  if count ≤ maxWords then
    { m with secs := updateAt sec (fun s => (opWord op count :: ops) :: s) m.secs }
  else
    { m with overlong := m.overlong + 1 }

/-- Insert `x` after the first `n` elements of `l`. -/
def insertAfter : Nat → Nat → List Nat → List Nat
  | 0, x, l => x :: l
  | _, x, [] => [x]
  | n + 1, x, a :: l => a :: insertAfter n x l

def lookupDeclared : List Nat → List (List Nat × Nat) → Option Nat
  | _, [] => none
  | k, (k', id) :: rest => if k == k' then some id else lookupDeclared k rest

/-- Declare a type or constant in the globals section, once. The result id is inserted after
`resultTypeWords` operands: zero for a type, one (the constant's type) for a constant. -/
def SMod.declare (m : SMod) (op resultTypeWords : Nat) (ops : List Nat) : Nat × SMod :=
  match lookupDeclared (op :: ops) m.declared with
  | some id => (id, m)
  | none =>
    let id := m.next
    let m1 := { m with next := id + 1, declared := (op :: ops, id) :: m.declared }
    (id, m1.emit secGlobals op (insertAfter resultTypeWords id ops))

/-- Every instruction of a section, oldest first, as one word list. -/
def flatten : List (List Nat) → List Nat → List Nat
  | [], acc => acc
  | i :: rest, acc => flatten rest (i ++ acc)

/-- The module's words: header, then every section in layout order; `none` when an instruction was
too long to encode. -/
def SMod.words (m : SMod) : Option (List Nat) :=
  if m.overlong == 0 then
    some ([magic, m.version, 0, m.next, 0] ++ m.secs.foldr (fun s acc => flatten s [] ++ acc) [])
  else none

/-- A 32-bit word as four little-endian bytes. -/
def wordBytes (w : Nat) : List Nat :=
  [w % 256, (w / 256) % 256, (w / 65536) % 256, (w / 16777216) % 256]

def bytesOfWords : List Nat → List Nat
  | [] => []
  | w :: rest => wordBytes w ++ bytesOfWords rest

/-- The module's bytes, as a file on disk holds them. -/
def SMod.bytes (m : SMod) : Option (List Nat) := m.words.map bytesOfWords

def zeros : Nat → List Nat
  | 0 => []
  | n + 1 => 0 :: zeros n

/-- Little-endian words of a byte list whose length is a multiple of four. -/
def packWords : Nat → List Nat → List Nat
  | 0, _ => []
  | fuel + 1, a :: b :: c :: d :: rest =>
    (a + 256 * b + 65536 * c + 16777216 * d) :: packWords fuel rest
  | _, _ => []

/-- A literal string operand: UTF-8, nul-terminated, padded with nuls to whole words.  The text is
given as its bytes. -/
def literalBytes (bs : List Nat) : List Nat :=
  let padded := bs ++ zeros (4 - bs.length % 4)
  packWords padded.length padded

/-! ### Reader -/

/-- A decoded instruction: its opcode and the words after the opcode word. -/
structure Inst where
  op : Nat
  ops : List Nat

/-- The words of a module split into header fields and instructions. -/
structure Decoded where
  version : Nat
  generator : Nat
  bound : Nat
  schema : Nat
  insts : List Inst

def takeN : Nat → List Nat → List Nat
  | 0, _ => []
  | _, [] => []
  | n + 1, a :: l => a :: takeN n l

def dropN : Nat → List Nat → List Nat
  | 0, l => l
  | _, [] => []
  | n + 1, _ :: l => dropN n l

/-- Split instruction words; `fuel` bounds the number of instructions. -/
def decodeInsts : Nat → List Nat → Option (List Inst)
  | _, [] => some []
  | 0, _ => none
  | fuel + 1, w :: rest =>
    let count := w / 65536
    if count == 0 then none
    else if rest.length + 1 < count then none
    else
      match decodeInsts fuel (dropN (count - 1) rest) with
      | none => none
      | some tl => some ({ op := w % 65536, ops := takeN (count - 1) rest } :: tl)

def decode (ws : List Nat) : Option Decoded :=
  match ws with
  | mg :: ver :: gen :: bound :: schema :: rest =>
    if mg == magic then
      match decodeInsts ws.length rest with
      | none => none
      | some is => some { version := ver, generator := gen, bound := bound, schema := schema, insts := is }
    else none
  | _ => none

/-- A little-endian byte list as words; `none` unless its length is a multiple of four. -/
def wordsOfBytes : List Nat → Option (List Nat)
  | [] => some []
  | a :: b :: c :: d :: rest =>
    match wordsOfBytes rest with
    | none => none
    | some tl => some ((a + 256 * b + 65536 * c + 16777216 * d) :: tl)
  | _ => none

def instWords (i : Inst) : List Nat := opWord i.op (i.ops.length + 1) :: i.ops

def instsWords : List Inst → List Nat
  | [] => []
  | i :: rest => instWords i ++ instsWords rest

/-- Print a decoded module again. -/
def Decoded.words (d : Decoded) : List Nat :=
  [magic, d.version, d.generator, d.bound, d.schema] ++ instsWords d.insts

/-! ### Opcodes and operand numbers

The numbers the SPIR-V specification assigns, as named constants; only what lowerings emit. -/
namespace Op
def name : Nat := 5
def memberName : Nat := 6
def extension : Nat := 10
def extInstImport : Nat := 11
def extInst : Nat := 12
def memoryModel : Nat := 14
def entryPoint : Nat := 15
def executionMode : Nat := 16
def capability : Nat := 17
def typeVoid : Nat := 19
def typeBool : Nat := 20
def typeInt : Nat := 21
def typeFloat : Nat := 22
def typeVector : Nat := 23
def typeMatrix : Nat := 24
def typeImage : Nat := 25
def typeSampler : Nat := 26
def typeSampledImage : Nat := 27
def typeArray : Nat := 28
def typeRuntimeArray : Nat := 29
def typeStruct : Nat := 30
def typePointer : Nat := 32
def typeFunction : Nat := 33
def constantTrue : Nat := 41
def constantFalse : Nat := 42
def constant : Nat := 43
def constantComposite : Nat := 44
def constantNull : Nat := 46
def function : Nat := 54
def functionParameter : Nat := 55
def functionEnd : Nat := 56
def functionCall : Nat := 57
def variableOp : Nat := 59
def load : Nat := 61
def store : Nat := 62
def accessChain : Nat := 65
def decorate : Nat := 71
def memberDecorate : Nat := 72
def compositeConstruct : Nat := 80
def compositeExtract : Nat := 81
def compositeInsert : Nat := 82
def copyObject : Nat := 83
def convertFToU : Nat := 109
def convertFToS : Nat := 110
def convertSToF : Nat := 111
def convertUToF : Nat := 112
def uConvert : Nat := 113
def sConvert : Nat := 114
def bitcast : Nat := 124
def sNegate : Nat := 126
def fNegate : Nat := 127
def iAdd : Nat := 128
def fAdd : Nat := 129
def iSub : Nat := 130
def fSub : Nat := 131
def iMul : Nat := 132
def fMul : Nat := 133
def uDiv : Nat := 134
def sDiv : Nat := 135
def fDiv : Nat := 136
def uMod : Nat := 137
def logicalEqual : Nat := 164
def logicalNotEqual : Nat := 165
def logicalOr : Nat := 166
def logicalAnd : Nat := 167
def logicalNot : Nat := 168
def select : Nat := 169
def iEqual : Nat := 170
def iNotEqual : Nat := 171
def uGreaterThan : Nat := 172
def sGreaterThan : Nat := 173
def uGreaterThanEqual : Nat := 174
def sGreaterThanEqual : Nat := 175
def uLessThan : Nat := 176
def sLessThan : Nat := 177
def uLessThanEqual : Nat := 178
def sLessThanEqual : Nat := 179
def fOrdEqual : Nat := 180
def fUnordNotEqual : Nat := 183
def fOrdLessThan : Nat := 184
def fOrdGreaterThan : Nat := 186
def fOrdLessThanEqual : Nat := 188
def fOrdGreaterThanEqual : Nat := 190
def shiftRightLogical : Nat := 194
def shiftRightArithmetic : Nat := 195
def shiftLeftLogical : Nat := 196
def bitwiseOr : Nat := 197
def bitwiseXor : Nat := 198
def bitwiseAnd : Nat := 199
def label : Nat := 248
def returnOp : Nat := 253
def returnValue : Nat := 254
def arrayLength : Nat := 68
def sampledImage : Nat := 86
def imageSampleImplicitLod : Nat := 87
def imageSampleExplicitLod : Nat := 88
def imageSampleDrefExplicitLod : Nat := 90
def imageFetch : Nat := 95
def imageGather : Nat := 96
def imageRead : Nat := 98
def imageWrite : Nat := 99
def imageQuerySizeLod : Nat := 103
def imageQuerySize : Nat := 104
def imageQueryLevels : Nat := 106
def transpose : Nat := 84
def fRem : Nat := 140
def vectorTimesMatrix : Nat := 144
def matrixTimesVector : Nat := 145
def matrixTimesMatrix : Nat := 146
def dot : Nat := 148
def dPdx : Nat := 207
def dPdy : Nat := 208
def fwidth : Nat := 209
def not : Nat := 200
def bitFieldInsert : Nat := 201
def bitFieldSExtract : Nat := 202
def bitFieldUExtract : Nat := 203
def bitReverse : Nat := 204
def bitCount : Nat := 205
def controlBarrier : Nat := 224
def memoryBarrier : Nat := 225
def atomicLoad : Nat := 227
def atomicStore : Nat := 228
def atomicExchange : Nat := 229
def atomicCompareExchange : Nat := 230
def atomicIAdd : Nat := 234
def atomicISub : Nat := 235
def atomicSMin : Nat := 236
def atomicUMin : Nat := 237
def atomicSMax : Nat := 238
def atomicUMax : Nat := 239
def atomicAnd : Nat := 240
def atomicOr : Nat := 241
def atomicXor : Nat := 242
def phi : Nat := 245
def loopMerge : Nat := 246
def selectionMerge : Nat := 247
def branch : Nat := 249
def branchConditional : Nat := 250
def switchOp : Nat := 251
def kill : Nat := 252
def unreachable : Nat := 255
end Op

/- Operand enumerations. -/
namespace Enum
def capShader : Nat := 1
def addressingLogical : Nat := 0
def memoryGlsl450 : Nat := 1
def modelVertex : Nat := 0
def modelFragment : Nat := 4
def modelGLCompute : Nat := 5
def modeOriginUpperLeft : Nat := 7
def modeEarlyFragmentTests : Nat := 9
def modeLocalSize : Nat := 17
def scInput : Nat := 1
def scUniform : Nat := 2
def scOutput : Nat := 3
def scWorkgroup : Nat := 4
def scFunction : Nat := 7
def scPushConstant : Nat := 9
def scStorageBuffer : Nat := 12
def decBlock : Nat := 2
def decBuiltIn : Nat := 11
def decFlat : Nat := 14
def decLocation : Nat := 30
def decBinding : Nat := 33
def decDescriptorSet : Nat := 34
def decOffset : Nat := 35
def decNoContraction : Nat := 42
def biPosition : Nat := 0
def biFragCoord : Nat := 15
def biVertexIndex : Nat := 42
def biInstanceIndex : Nat := 43
def version13 : Nat := 66304
def capInt64 : Nat := 11
def capInt64Atomics : Nat := 12
def capSampledImageArrayDynamicIndexing : Nat := 29
def capStorageImageArrayDynamicIndexing : Nat := 31
def capStorageImageExtendedFormats : Nat := 49
def capImageQuery : Nat := 50
def capSignedZeroInfNanPreserve : Nat := 4466
def capShaderNonUniform : Nat := 5301
def capSampledImageArrayNonUniformIndexing : Nat := 5307
def capStorageImageArrayNonUniformIndexing : Nat := 5309
def modeSignedZeroInfNanPreserve : Nat := 4461
def scUniformConstant : Nat := 0
def decColMajor : Nat := 5
def decArrayStride : Nat := 6
def decMatrixStride : Nat := 7
def decNonUniform : Nat := 5300
def biNumWorkgroups : Nat := 24
def biWorkgroupId : Nat := 26
def biLocalInvocationId : Nat := 27
def biGlobalInvocationId : Nat := 28
def biLocalInvocationIndex : Nat := 29
def dim2D : Nat := 1
def dim3D : Nat := 2
def dimCube : Nat := 3
def scopeDevice : Nat := 1
def scopeWorkgroup : Nat := 2
def semNone : Nat := 0
def semAcquireRelease : Nat := 8
def semUniformMemory : Nat := 64
def semWorkgroupMemory : Nat := 256
def semImageMemory : Nat := 2048
def imgLod : Nat := 2
def imgGrad : Nat := 4
end Enum

end Spirv
end Codegen
