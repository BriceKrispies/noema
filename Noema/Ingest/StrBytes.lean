import Noema.Lib.Stdlib.Build

/-! Kernel implementations of Lean's total string/byte operations. Each guard
preserves the source function's result where the corresponding primitive fails. -/
namespace Noema.Ingest.StrBytes
open Noema Noema.Stdlib Noema.Regex.Dsl

def helperId (short : String) := "lean.runtime.StrBytes." ++ short
private def sizeB (b : B) := primB .bytesLen [b]
private def byteB (b i : B) := toIntB .u8 (primB (.bytesGet (.int .u8)) [b, i])
private def between (x : B) (lo hi : Int) := andB (leB (intB lo) x) (leB x (intB hi))
private def inside (i n : B) := andB (leB (intB 0) i) (ltB i n)
private def continuation (x : B) := between x 128 191
private def atOffset (b i : B) (k : Nat) := byteB b (addB i (intB k))

/-- Number of bytes in a valid scalar at i, or zero. Bounds checks precede all reads. -/
private def scalarWidth (b i n : B) : B :=
  let space (k : Nat) := leB (addB i (intB k)) n
  let cont (k : Nat) := continuation (atOffset b i k)
  letB (byteB b i) fun h =>
    iteB (ltB h (intB 128)) (intB 1)
      (iteB (andB (between h 194 223) (andB (space 2) (cont 1))) (intB 2)
        (iteB (andB (between h 224 239) (andB (space 3)
          (andB (iteB (eqB h (intB 224)) (between (atOffset b i 1) 160 191)
            (iteB (eqB h (intB 237)) (between (atOffset b i 1) 128 159) (cont 1))) (cont 2)))) (intB 3)
          (iteB (andB (between h 240 244) (andB (space 4)
            (andB (iteB (eqB h (intB 240)) (between (atOffset b i 1) 144 191)
              (iteB (eqB h (intB 244)) (between (atOffset b i 1) 128 143) (cont 1)))
              (andB (cont 2) (cont 3))))) (intB 4) (intB 0))))

private def decodeId := "lean.String.fromUTF8Lossy.loop"
private def skipId := "lean.String.fromUTF8Lossy.skip"
private def skipDef := gdef 0 [.bytes, .int] .int (a2 fun b i =>
  iteB (andB (ltB i (sizeB b)) (continuation (byteB b i)))
    (callB skipId [b, addB i (intB 1)]) i)

private def decodeDef := gdef 0 [.bytes, .int, .str] .str (a3 fun b i acc =>
  iteB (ltB i (sizeB b))
    (letB (scalarWidth b i (sizeB b)) fun w =>
      iteB (eqB w (intB 0))
        (callB decodeId [b, callB skipId [b, addB i (intB 1)], primB .strAppend [acc, strB "�"]])
        (callB decodeId [b, addB i w, primB .strAppend [acc, primB .strOfBytes [primB .bytesSlice [b,i,w]]]]))
    acc)

private def boundary (s p n : B) : B :=
  orB (eqB p n) (notB (continuation (toIntB .u8 (primB .strByteAt [s,p]))))

def definitions : List (ObjId × SemObject) :=
  [(skipId, .defn skipDef), (decodeId, .defn decodeDef),
   (helperId "strByteAt", .defn (gdef 0 [.str,.int] .u8 (a2 fun s i =>
     iteB (inside i (primB .strByteLen [s])) (primB .strByteAt [s,i]) (u8B 0)))),
   (helperId "strSlice", .defn (gdef 0 [.str,.int,.int] .str (a3 fun s i k =>
     letB (primB .strByteLen [s]) fun n =>
     letB (addB i k) fun stop =>
       iteB (andB (leB (intB 0) i) (andB (leB (intB 0) k) (andB (leB stop n)
         (andB (boundary s i n) (boundary s stop n)))))
         (primB .strSlice [s,i,k]) (strB "")))),
   (helperId "strOfBytes", .defn (gdef 0 [.bytes] .str (a1 fun b => callB decodeId [b,intB 0,strB ""]))),
   (helperId "bytesZeros", .defn (gdef 0 [.int] .bytes (a1 fun k =>
     primB .bytesMake [iteB (ltB k (intB 0)) (intB 0) k, u8B 0]))),
   (helperId "bytesSet", .defn (gdef 0 [.bytes,.int,.u8] .bytes (a3 fun b i x =>
     iteB (inside i (sizeB b)) (primB (.bytesSet (.int .u8)) [b,i,x]) b)))]

/-- Only link helpers reachable from translated code, including recursive decoder support. -/
def link (entries : List (ObjId × SemObject)) : List (ObjId × SemObject) := Id.run do
  let mut needed := entries.flatMap (fun (_,o) => o.deps)
  let mut extra := []
  for (id,obj) in definitions.reverse do
    if needed.contains id then
      extra := (id,obj) :: extra
      needed := obj.deps ++ needed
  return extra

end Noema.Ingest.StrBytes
