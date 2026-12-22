import TypeScriptPlugin.JsLib
import TypeScriptPlugin.JsBuild
import TypeScriptPlugin.JsNum
import TypeScriptPlugin.JsNumStr
import TypeScriptPlugin.JsBitwise
import TypeScriptPlugin.JsBigInt
/-!
# The JavaScript library models (WG-6576)

Models of the builtins that the translated functions call, written once as kernel definitions over the `js.Value`
model of `TypeScriptPlugin.JsLib`, never as kernel constructors (decision D3). Each model is exact on its stated domain
and is a named runtime refusal (`Expr.fail`) outside it, never an approximation:

* `js.lib.fmod`: `%` on binary64, exact (one integer remainder of the significands, scaled by a power of two);
* `js.lib.numToStr` and `js.lib.strToNum` (`String(x)`, `Number(s)`) are in `TypeScriptPlugin.JsNumStr`, over the shared
  shortest round-trip digits and correctly rounded decimal reading (`Noema.Lib.Num`, decision D16);
* `js.lib.toStr`, `js.lib.plusV`, `js.lib.seq`, `js.lib.svz`: `ToString`, the dynamic `+`, `===` and
  `SameValueZero` on the values the model holds (identity of objects is not modelled: comparing two objects is the
  refusal `js.refused.object-identity`);
* strings as UTF-16LE bytes: `padStart`, `slice`, `startsWith`, `endsWith`, `includes`, `indexOf`, `split`, `trim`;
* arrays, records and sets as values: `push`, `includes`, `map`, `filter`, `join`, `getProp`, `setProp`, `idxGet`.

The agreement run (`TypeScriptPlugin.JsAgree`, key `lib:<name>`) compares each model with Node's own builtin on recorded
inputs.
-/
namespace TypeScriptPlugin.JsLibStd

open Noema TypeScriptPlugin.JsLib TypeScriptPlugin.JsBuild

/-! ### Builder shorthands -/

def fl (bits : UInt64) : B := litB (.f64 bits)
def fbin (op : FloatOp) (x y : B) : B := primB (.fBin op .f64) [x, y]
def fadd (x y : B) : B := fbin .add x y
def fsub (x y : B) : B := fbin .sub x y
def fmul (x y : B) : B := fbin .mul x y
def fdiv (x y : B) : B := fbin .div x y
def fcmpB (c : NumCmp) (x y : B) : B := primB (.fCmp c .f64) [x, y]
def fnegB (x : B) : B := primB (.fUn .neg .f64) [x]
def fabsB (x : B) : B := primB (.fUn .abs .f64) [x]
def fnanB (x : B) : B := primB (.fUno .f64) [x, x]
def ftoIntB (x : B) : B := primB (.fToInt .f64) [x]
def fofIntB (x : B) : B := primB (.fOfInt .f64) [x]
def bnot (x : B) : B := primB .boolNot [x]
def band (x y : B) : B := iteB x y (litB (.bool false))
def bor (x y : B) : B := iteB x (litB (.bool true)) y
def bTrue : B := litB (.bool true)
def bFalse : B := litB (.bool false)
def il (n : Int) : B := litB (.int n)
def iadd (x y : B) : B := primB .intAdd [x, y]
def isub (x y : B) : B := primB .intSub [x, y]
def imul (x y : B) : B := primB .intMul [x, y]
def idiv (x y : B) : B := primB .intDiv [x, y]
def imod (x y : B) : B := primB .intMod [x, y]
def ilt (x y : B) : B := primB .intLt [x, y]
def ile (x y : B) : B := primB .intLe [x, y]
def ieq (x y : B) : B := primB .intEq [x, y]
def fInf : B := fl 0x7FF0000000000000
def fNaNB : B := fl 0xFFF8000000000000
def fZeroB : B := fl 0
def fOneB : B := fl 0x3FF0000000000000
def fTwo53 : B := fl 0x4340000000000000

def undefB : B := conB valueId 0 []
def nullB : B := conB valueId 1 []
def boolVB (b : B) : B := conB valueId 2 [b]
def numVB (b : B) : B := conB valueId 3 [b]
def strVB (b : B) : B := conB valueId 4 [b]
def arrVB (b : B) : B := conB valueId 5 [b]
def recVB (b : B) : B := conB valueId 6 [b]
def setVB (b : B) : B := conB valueId 7 [b]
def refVB (b : B) : B := conB valueId 13 [b]
def propB (k v : B) : B := conB propId 0 [k, v]

/-- The first field of an alternative (total: the unreachable empty case is a named refusal). -/
def fst (fs : List B) : B := match fs with | x :: _ => x | [] => failB .f64 "js.refused.internal-field"
/-- The second field of an alternative. -/
def snd (fs : List B) : B := match fs with | _ :: y :: _ => y | _ => failB .f64 "js.refused.internal-field"

/-- A string constant (ASCII text) as UTF-16LE bytes. -/
def strLit (s : String) : B :=
  litB (.bytes (JsNum.unitsLE (s.toList.map (fun c => UInt16.ofNat c.toNat)).toArray))

/-- The code unit at index `i` of a string, as an `int`. -/
def uget (b i : B) : B := primB (.iToInt .u16) [primB (.bytesGet (.int .u16)) [b, imul i (il 2)]]
/-- The length of a string in code units. -/
def ulen (b : B) : B := idiv (primB .bytesLen [b]) (il 2)
/-- The substring of `n` code units from unit `from`. -/
def usub (b from_ n : B) : B := primB .bytesSlice [b, imul from_ (il 2), imul n (il 2)]
def bcat (a b : B) : B := primB .bytesConcat [a, b]
def emptyBytes : B := strLit ""
/-- The one-unit string of code unit `u` (an `int` in 0..65535). -/
def unitStr (u : B) : B :=
  primB (.bytesSet (.int .u16)) [primB .bytesMake [il 2, litB (.u8 0)], il 0, primB (.iOfInt .u16) [u]]

/-- A `case` on a value that gives `dflt` for every constructor but the listed ones. `alts` maps a constructor number to
its field count and body; the listed bodies take the fields. -/
def valueCase (scrut : B) (alts : List (Nat × Nat × (List B → B))) (dflt : B) : B :=
  caseB scrut ((List.range valueDecl.ctors.length).map fun k =>
    match alts.find? (·.1 == k) with
    | some (_, n, f) => (n, f)
    | none => (valueArity k, fun _ => dflt))

def arrEmptyB (t : Ty) : B := primB (.arrEmpty t) []
def arrPushB (t : Ty) (a x : B) : B := primB (.arrPush t) [a, x]
def arrLenB (t : Ty) (a : B) : B := primB (.arrLen t) [a]
def arrGetB (t : Ty) (a i : B) : B := primB (.arrGet t) [a, i]
def arrFoldB (t s : Ty) (a z f : B) : B := primB (.arrFold t s) [a, z, f]
def arrMapB (t s : Ty) (a f : B) : B := primB (.arrMap t s) [a, f]
def arrSliceB (t : Ty) (a i n : B) : B := primB (.arrSlice t) [a, i, n]

/-- A function value of two curried arguments (`dom1`, `dom2`) with result `cod`. -/
def lam2 (d1 d2 cod : Ty) (body : B → B → B) : B :=
  fnB d1 [] (.arrow d2 [] cod) fun x _ => fnB d2 [] cod fun y _ => body x y
def lam1 (d cod : Ty) (body : B → B) : B := fnB d [] cod fun x _ => body x

def vTy : Ty := valueTy

/-! ### Numbers -/

/-- `trunc` on binary64. -/
def truncDef : DefDecl :=
  def1 .f64 .f64 fun x =>
    iteB (fcmpB .lt x fZeroB) (call1 "js.lib.ceil" x) (call1 "js.lib.floor" x)

/-- `2^k` as an integer for `k >= 0`, by squaring: the steps are logarithmic in `k` (WG-6628). -/
def pow2Int : DefDecl :=
  { params := 0, ty := .arrow .int [] .int,
    body := (fnB .int [] .int fun k _ =>
      iteB (ieq k (il 0)) (il 1)
        (iteB (ieq (imod k (il 2)) (il 0))
          (letB (call1 "js.lib.pow2Int" (idiv k (il 2))) fun h => imul h h)
          (imul (il 2) (call1 "js.lib.pow2Int" (isub k (il 1)))))).run }

/-- The integer significand `m` of a finite binary64 magnitude `x = m * 2^e` (`js.lib.fracExp` is `e`): the bit pattern's
fraction with the hidden bit, or the subnormal fraction with `e = -1074`. -/
def fracMant : DefDecl :=
  def1 .f64 .int fun x =>
    letB (primB .u64ToInt [primB (.fToBits .f64) [x]]) fun b =>
      letB (imod (idiv b (il 4503599627370496)) (il 2048)) fun e =>
        iteB (ieq e (il 0)) (imod b (il 4503599627370496))
          (iadd (imod b (il 4503599627370496)) (il 4503599627370496))

def fracExp : DefDecl :=
  def1 .f64 .int fun x =>
    letB (primB .u64ToInt [primB (.fToBits .f64) [x]]) fun b =>
      letB (imod (idiv b (il 4503599627370496)) (il 2048)) fun e =>
        iteB (ieq e (il 0)) (il (-1074)) (isub e (il 1075))

/-- `|x| % |y|` for finite `x >= 0` and `y > 0` (WG-6628). With `x = mx * 2^ex` and `y = my * 2^ey`, `e0 = min ex ey`, the
remainder is `(mx * 2^(ex-e0) mod my * 2^(ey-e0)) * 2^e0`: one integer remainder, whose value is below `2^53`, scaled by a
power of two. The scaling is exact (the result is a multiple of `2^e0` below `y`), so no iteration depends on the
magnitude of the operands. -/
def fmodAbs : DefDecl :=
  def2 .f64 .f64 .f64 fun x y =>
    letB (call1 "js.lib.fracMant" x) fun mx =>
      letB (call1 "js.lib.fracExp" x) fun ex =>
        letB (call1 "js.lib.fracMant" y) fun my =>
          letB (call1 "js.lib.fracExp" y) fun ey =>
            letB (iteB (ilt ex ey) ex ey) fun e0 =>
              letB (imod (imul mx (call1 "js.lib.pow2Int" (isub ex e0)))
                    (imul my (call1 "js.lib.pow2Int" (isub ey e0)))) fun r =>
                iteB (ilt e0 (il 0))
                  -- r * 2^e0 with h = -e0: two exact divisions by powers of two (each at most 2^1000)
                  (letB (isub (il 0) e0) fun h =>
                    letB (iteB (ilt h (il 1000)) h (il 1000)) fun h1 =>
                      fdiv (fdiv (primB (.fOfInt .f64) [r]) (primB (.fOfInt .f64) [call1 "js.lib.pow2Int" h1]))
                        (primB (.fOfInt .f64) [call1 "js.lib.pow2Int" (isub h h1)]))
                  (primB (.fOfInt .f64) [imul r (call1 "js.lib.pow2Int" e0)])

def fmodDef : DefDecl :=
  def2 .f64 .f64 .f64 fun x y =>
    iteB (bor (primB (.fUno .f64) [x, y]) (bor (fcmpB .eq (fabsB x) fInf) (fcmpB .eq y fZeroB))) fNaNB
      (iteB (fcmpB .eq (fabsB y) fInf) x
        (iteB (fcmpB .eq x fZeroB) x
          (letB (call2 "js.lib.fmodAbs" (fabsB x) (fabsB y)) fun r =>
            iteB (fcmpB .lt x fZeroB) (fnegB r) r)))

/-- The digits of a non-negative integer as a string. -/
def intDigits : DefDecl :=
  def1 .int .bytes fun n =>
    iteB (ilt n (il 10)) (unitStr (iadd n (il 48)))
      (bcat (call1 "js.lib.intDigits" (idiv n (il 10))) (unitStr (iadd (imod n (il 10)) (il 48))))

/-- `Math.min` and `Math.max` on two numbers (NaN if either is NaN; `-0` is below `+0`). -/
def mathMin : DefDecl :=
  def2 .f64 .f64 .f64 fun x y =>
    iteB (bor (fnanB x) (fnanB y)) fNaNB
      (iteB (fcmpB .lt x y) x
        (iteB (fcmpB .lt y x) y
          -- equal: only the zeros differ in sign; the minimum is the negative zero if either is one
          (iteB (fcmpB .lt (fdiv fOneB x) fZeroB) x y)))

def mathMax : DefDecl :=
  def2 .f64 .f64 .f64 fun x y =>
    iteB (bor (fnanB x) (fnanB y)) fNaNB
      (iteB (fcmpB .gt x y) x
        (iteB (fcmpB .gt y x) y
          (iteB (fcmpB .gt (fdiv fOneB x) fZeroB) x y)))

/-- `Math.max(...xs)` as a step of the fold: the running maximum with each element of the array `xs` (ToNumber of each,
in order). -/
def maxSpread : DefDecl :=
  def2 .f64 vTy .f64 fun acc a =>
    arrFoldB vTy .f64 (call1 "js.lib.arrElems" a) acc
      (lam2 .f64 vTy .f64 fun m el => call2 "js.lib.max" m (call1 "js.lib.toNumber" el))

/-- `Math.min(...xs)` as a step of the fold (see `maxSpread`). -/
def minSpread : DefDecl :=
  def2 .f64 vTy .f64 fun acc a =>
    arrFoldB vTy .f64 (call1 "js.lib.arrElems" a) acc
      (lam2 .f64 vTy .f64 fun m el => call2 "js.lib.min" m (call1 "js.lib.toNumber" el))

/-- `Number.isInteger` on a number. -/
def isIntegerNum : DefDecl :=
  def1 .f64 .bool fun x =>
    band (fcmpB .lt (fabsB x) fInf) (fcmpB .eq (call1 "js.lib.trunc" x) x)

/-- `Number.isFinite` and `Number.isNaN` and `isFinite` on a number. -/
def isFiniteNum : DefDecl := def1 .f64 .bool fun x => fcmpB .lt (fabsB x) fInf
def isNaNNum : DefDecl := def1 .f64 .bool fun x => fnanB x

/-! ### Strings (UTF-16LE bytes) -/

-- IntWidth.cmp .eq compares the same two toInt values directly. Keep both
-- reads behind the caller's bounds check and avoid two conversion nodes.
private def equalWordAt (w : IntWidth) (a b pos : B) : B :=
  let word (s : B) := primB (.bytesGet (.int w)) [s, pos]
  primB (.iCmp .eq w) [word a, word b]

/-- On every pair of words returned by successful integer byte reads,
`equalWordAt`'s comparison has the same kernel result as converting both
words to unbounded integers first. The read offsets and guards are unchanged. -/
theorem equalWordAt_prim_eq (w : IntWidth) (a b : Nat) :
    Prim.eval (.iCmp .eq w) [w.lit a, w.lit b] =
      (do
        let x ← Prim.eval (.iToInt w) [w.lit a]
        let y ← Prim.eval (.iToInt w) [w.lit b]
        Prim.eval .intEq [x, y]) := by
  cases w <;> rfl

/-- Equality of two strings, unit by unit from index `i`. -/
def bytesEqFrom : DefDecl :=
  def3 .bytes .bytes .int .bool fun a b i =>
    iteB (ile (ulen a) i) bTrue
      (iteB (equalWordAt .u16 a b (imul i (il 2))) (call3 "js.lib.bytesEqFrom" a b (iadd i (il 1))) bFalse)

/-- String keys have an even width. Internal slots and symbol keys have
an odd width. Compare their final byte too, including one-byte keys. -/
def bytesEq : DefDecl :=
  def2 .bytes .bytes .bool fun a b =>
    letB (primB .bytesLen [a]) fun n =>
    -- The first and last words cover all bytes for widths w through 2w,
    -- including odd lengths. Equality is independent of byte order.
    let eqAt (w : IntWidth) (pos : B) := equalWordAt w a b pos
    let fits (w : IntWidth) (width : B) :=
      band (eqAt w (il 0)) (bor (ieq n width) (eqAt w (isub n width)))
    band (ieq n (primB .bytesLen [b])) <|
      iteB (ile (il 8) n)
        (iteB (ile n (il 16)) (fits .u64 (il 8))
          (band (iteB (ieq (imod n (il 2)) (il 0)) bTrue (eqAt .u8 (isub n (il 1))))
            (call3 "js.lib.bytesEqFrom" a b (il 0))))
        (iteB (ile (il 4) n) (fits .u32 (il 4))
          (iteB (ile (il 2) n) (fits .u16 (il 2))
            (bor (ieq n (il 0)) (eqAt .u8 (il 0)))))

/-- The fill repeated to at least `k` units, then cut to `k`. -/
def repeatTo : DefDecl :=
  def3 .bytes .int .bytes .bytes fun fill k acc =>
    iteB (ile k (ulen acc)) (usub acc (il 0) k)
      (call3 "js.lib.repeatTo" fill k (bcat acc fill))

/-- `s.padStart(n, fill)` with a non-empty fill. -/
def padStart : DefDecl :=
  def3 .bytes .f64 .bytes .bytes fun s n fill =>
    iteB (bor (fnanB n) (fcmpB .le n (fofIntB (ulen s)))) s
      (iteB (fcmpB .gt n (fl 0x4270000000000000))
        (failB .bytes "js.refused.pad-length")
        (iteB (ieq (ulen fill) (il 0)) s
          (bcat (call3 "js.lib.repeatTo" fill (isub (ftoIntB (call1 "js.lib.trunc" n)) (ulen s)) emptyBytes) s)))

/-- Clamp a relative index (`slice`) into `0..len`; NaN is 0. -/
def clampIdx : DefDecl :=
  def2 .f64 .int .int fun x len =>
    letB (iteB (fnanB x) fZeroB (call1 "js.lib.trunc" x)) fun t =>
      iteB (fcmpB .lt t fZeroB)
        (letB (fadd (fofIntB len) t) fun r => iteB (fcmpB .lt r fZeroB) (il 0) (ftoIntB r))
        (iteB (fcmpB .gt t (fofIntB len)) len (ftoIntB t))

/-- `s.slice(a, b)` (pass `+Infinity` for a missing `b`). -/
def sliceStr : DefDecl :=
  def3 .bytes .f64 .f64 .bytes fun s a b =>
    letB (call2 "js.lib.clampIdx" a (ulen s)) fun i =>
      letB (call2 "js.lib.clampIdx" b (ulen s)) fun j =>
        iteB (ilt i j) (usub s i (isub j i)) emptyBytes

/-- Whether `p` occurs in `s` at unit `i`. -/
def matchAt : DefDecl :=
  def3 .bytes .bytes .int .bool fun s p i =>
    iteB (ilt (ulen s) (iadd i (ulen p))) bFalse
      (call2 "js.lib.bytesEq" (usub s i (ulen p)) p)

/-- The first index at or after `i` where `p` occurs in `s`, or `-1`. -/
def indexFrom : DefDecl :=
  def3 .bytes .bytes .int .int fun s p i =>
    iteB (ilt (ulen s) (iadd i (ulen p))) (il (-1))
      (iteB (call3 "js.lib.matchAt" s p i) i (call3 "js.lib.indexFrom" s p (iadd i (il 1))))

def strIncludes : DefDecl :=
  def2 .bytes .bytes .bool fun s p => ile (il 0) (call3 "js.lib.indexFrom" s p (il 0))

def strStartsWith : DefDecl :=
  def2 .bytes .bytes .bool fun s p => call3 "js.lib.matchAt" s p (il 0)

def strEndsWith : DefDecl :=
  def2 .bytes .bytes .bool fun s p =>
    iteB (ilt (ulen s) (ulen p)) bFalse (call3 "js.lib.matchAt" s p (isub (ulen s) (ulen p)))

/-- `s.split(sep)` from unit `pos`: the pieces so far are `acc`. -/
def splitFrom : DefDecl :=
  def4 .bytes .bytes .int (.array vTy) (.array vTy) fun s sep pos acc =>
    letB (call3 "js.lib.indexFrom" s sep pos) fun hit =>
      iteB (ilt hit (il 0))
        (arrPushB vTy acc (strVB (usub s pos (isub (ulen s) pos))))
        (call4 "js.lib.splitFrom" s sep (iadd hit (ulen sep))
          (arrPushB vTy acc (strVB (usub s pos (isub hit pos)))))

/-- Every code unit as its own string. -/
def splitUnits : DefDecl :=
  def2 .bytes .int (.array vTy) fun s i =>
    iteB (ile (ulen s) i) (arrEmptyB vTy)
      (arrPushB vTy (call2 "js.lib.splitUnits" s (iadd i (il 1))) (strVB (usub s i (il 1))))

/-- `s.split(sep)` for a string separator: an `arr` value. -/
def strSplit : DefDecl :=
  def2 .bytes .bytes vTy fun s sep =>
    iteB (ieq (ulen sep) (il 0))
      -- the pieces of the empty-separator split are pushed from the end, so reverse by index build
      (arrVB (call2 "js.lib.splitUnitsFwd" s (il 0)))
      (arrVB (call4 "js.lib.splitFrom" s sep (il 0) (arrEmptyB vTy)))

/-- The one-unit strings of `s` from `i`, in order (accumulated forwards). -/
def splitUnitsFwdAcc : DefDecl :=
  def3 .bytes .int (.array vTy) (.array vTy) fun s i acc =>
    iteB (ile (ulen s) i) acc
      (call3 "js.lib.splitUnitsFwdAcc" s (iadd i (il 1)) (arrPushB vTy acc (strVB (usub s i (il 1)))))

def splitUnitsFwd : DefDecl :=
  def2 .bytes .int (.array vTy) fun s i => call3 "js.lib.splitUnitsFwdAcc" s i (arrEmptyB vTy)

/-- Whether a code unit is white space or a line terminator (`String.prototype.trim`). -/
def isWs : DefDecl :=
  def1 .int .bool fun u =>
    bor (band (ile (il 9) u) (ile u (il 13)))
      (bor (ieq u (il 32))
        (bor (ieq u (il 160))
          (bor (ieq u (il 5760))
            (bor (band (ile (il 8192) u) (ile u (il 8202)))
              (bor (ieq u (il 8232))
                (bor (ieq u (il 8233))
                  (bor (ieq u (il 8239))
                    (bor (ieq u (il 8287))
                      (bor (ieq u (il 12288)) (ieq u (il 65279)))))))))))

def trimStart : DefDecl :=
  def2 .bytes .int .int fun s i =>
    iteB (band (ilt i (ulen s)) (call1 "js.lib.isWs" (uget s i))) (call2 "js.lib.trimStart" s (iadd i (il 1))) i

def trimEnd : DefDecl :=
  def2 .bytes .int .int fun s j =>
    iteB (band (ilt (il 0) j) (call1 "js.lib.isWs" (uget s (isub j (il 1))))) (call2 "js.lib.trimEnd" s (isub j (il 1))) j

def strTrim : DefDecl :=
  def1 .bytes .bytes fun s =>
    letB (call2 "js.lib.trimStart" s (il 0)) fun i =>
      letB (call2 "js.lib.trimEnd" s (ulen s)) fun j =>
        iteB (ilt i j) (usub s i (isub j i)) emptyBytes

/-! ### Values -/

/-- The constructor number of a value. -/
def tagDef : DefDecl :=
  def1 vTy .int fun v =>
    caseB v ((List.range valueDecl.ctors.length).map fun k => (valueArity k, fun _ => il (Int.ofNat k)))

/-- `ToString` on the values the model holds. An array is the join of its elements with `,` (`Array.prototype.toString`),
a set is `[object Set]`, records print as `[object Object]`; a function, a host value or a promise has no string form
here (a named refusal). -/
def toStr : DefDecl :=
  def1 vTy .bytes fun v =>
    valueCase v
      [ (0, 0, fun _ => strLit "undefined"),
        (1, 0, fun _ => strLit "null"),
        (2, 1, fun f => iteB ((fst f)) (strLit "true") (strLit "false")),
        (3, 1, fun f => call1 "js.lib.numToStr" (fst f)),
        (4, 1, fun f => (fst f)),
        (5, 1, fun _ => call2 "js.lib.arrJoin" v (strLit ",")),
        (6, 1, fun _ => strLit "[object Object]"),
        (7, 1, fun _ => strLit "[object Set]"),
        (14, 1, fun f => call1 "js.lib.bigToStr" (fst f)),
        (8, 2, fun f =>
          iteB (ieq (ulen (fst f)) (il 0)) ((snd f))
            (iteB (ieq (ulen ((snd f))) (il 0)) (fst f)
              (bcat (bcat (fst f) (strLit ": ")) ((snd f))))) ]
      (failB .bytes "js.refused.to-string")

/-- `ToPrimitive` with the default hint, for the values that have a string form: an array, a set, a record and an error
become their string (`valueOf` of these returns the object itself, so `toString` is used). Every other value is
returned as it is. -/
def toPrim : DefDecl :=
  def1 vTy vTy fun v =>
    valueCase v
      [ (5, 1, fun _ => strVB (call2 "js.lib.arrJoin" v (strLit ","))),
        (6, 1, fun _ => strVB (strLit "[object Object]")),
        (7, 1, fun _ => strVB (strLit "[object Set]")),
        (8, 2, fun _ => strVB (call1 "js.lib.toStr" v)) ]
      v

/-- The dynamic `+` of two values: both operands are converted with `ToPrimitive`; a string on either side concatenates
the `ToString`s, otherwise both are `ToNumber`. -/
def plusV : DefDecl :=
  def2 vTy vTy vTy fun a0 b0 =>
    letB (call1 "js.lib.toPrim" a0) fun a =>
    letB (call1 "js.lib.toPrim" b0) fun b =>
    iteB (bor (ieq (call1 "js.lib.tag" a) (il 4)) (ieq (call1 "js.lib.tag" b) (il 4)))
      (strVB (bcat (call1 "js.lib.toStr" a) (call1 "js.lib.toStr" b)))
      (iteB (band (call1 "js.lib.isBig" a) (call1 "js.lib.isBig" b))
        (conB valueId 14 [primB .intAdd [call1 "js.lib.unBig" a, call1 "js.lib.unBig" b]])
      (iteB (band (ile (call1 "js.lib.tag" a) (il 4)) (ile (call1 "js.lib.tag" b) (il 4)))
        (numVB (fadd (call1 "js.lib.toNumber" a) (call1 "js.lib.toNumber" b)))
        (failB vTy "js.refused.object-to-primitive")))

/-- Strict equality `===`. Two references are equal when they are the same heap object; two objects held as values have no
identity in the model, so comparing them is a named refusal. -/
def seq : DefDecl :=
  def2 vTy vTy .bool fun a b =>
    letB (call1 "js.lib.tag" a) fun ta =>
      letB (call1 "js.lib.tag" b) fun tb =>
        iteB (bnot (ieq ta tb))
          bFalse
          (valueCase a
            [ (0, 0, fun _ => bTrue),
              (1, 0, fun _ => bTrue),
              (2, 1, fun f => valueCase b [(2, 1, fun g => primB .boolEq [(fst f), (fst g)])] bFalse),
              (3, 1, fun f => valueCase b [(3, 1, fun g => fcmpB .eq (fst f) (fst g))] bFalse),
              (4, 1, fun f => valueCase b [(4, 1, fun g => call2 "js.lib.bytesEq" (fst f) (fst g))] bFalse),
              (13, 1, fun f => valueCase b [(13, 1, fun g => ieq (fst f) (fst g))] bFalse),
              (14, 1, fun f => valueCase b [(14, 1, fun g => ieq (fst f) (fst g))] bFalse),
              -- a host value (an opaque handle, WG-6643) is the same value exactly when it has the same name
              (10, 1, fun f => valueCase b [(10, 1, fun g => call2 "js.lib.bytesEq" (fst f) (fst g))] bFalse) ]
            (failB .bool "js.refused.object-identity"))

/-- `SameValueZero`: as `===`, and NaN equals NaN. -/
def svz : DefDecl :=
  def2 vTy vTy .bool fun a b =>
    valueCase a
      [ (3, 1, fun f => valueCase b [(3, 1, fun g => bor (fcmpB .eq (fst f) (fst g)) (band (fnanB (fst f)) (fnanB (fst g))))] bFalse),
        (4, 1, fun f => valueCase b [(4, 1, fun g => call2 "js.lib.bytesEq" (fst f) (fst g))] bFalse) ]
      (call2 "js.lib.seq" a b)

/-- Loose equality `==` (ECMA-262 7.2.15, IsLooselyEqual). Equal kinds compare strictly (`js.lib.seq`); `undefined` and
`null` equal each other and nothing else; a boolean becomes a number first; a number and a string compare as numbers
(`ToNumber` of the string). An object compared with a primitive needs `ToPrimitive`, which the model does not carry, so it
is the named refusal `js.refused.object-to-primitive`; two objects of different kinds are different objects, so false. -/
def looseEq : DefDecl :=
  def2 vTy vTy .bool fun a b =>
    letB (call1 "js.lib.tag" a) fun ta =>
      letB (call1 "js.lib.tag" b) fun tb =>
        iteB (ieq ta tb) (call2 "js.lib.seq" a b)
          (iteB (band (ile ta (il 1)) (ile tb (il 1))) bTrue
            (iteB (bor (ile ta (il 1)) (ile tb (il 1))) bFalse
              (iteB (band (ile (il 5) ta) (ile (il 5) tb)) bFalse
                (iteB (bor (ile (il 5) ta) (ile (il 5) tb)) (failB .bool "js.refused.object-to-primitive")
                  (iteB (ieq ta (il 2))
                    (call2 "js.lib.looseEq" (valueCase a [(2, 1, fun f => numVB (iteB (fst f) fOneB fZeroB))] (failB vTy "js.refused.internal-field")) b)
                    (iteB (ieq tb (il 2))
                      (call2 "js.lib.looseEq" a (valueCase b [(2, 1, fun f => numVB (iteB (fst f) fOneB fZeroB))] (failB vTy "js.refused.internal-field")))
                      (fcmpB .eq (call1 "js.lib.toNumber" a) (call1 "js.lib.toNumber" b))))))))

/-- Whether a value is `undefined` or `null`. -/
def isNullish : DefDecl :=
  def1 vTy .bool fun a => ile (call1 "js.lib.tag" a) (il 1)

/-! ### Arrays, records and sets -/

def arrOf (v : B) (dflt : B) (f : B → B) : B :=
  valueCase v [(5, 1, fun fs => f (fst fs))] dflt

/-- `a.push(x)`: the array value with `x` appended. -/
def pushDef : DefDecl :=
  def2 vTy vTy vTy fun a x =>
    arrOf a (failB vTy "js.refused.not-an-array") fun xs => arrVB (arrPushB vTy xs x)

/-- `a.includes(x)` on an array value. -/
def arrIncludes : DefDecl :=
  def2 vTy vTy .bool fun a x =>
    arrOf a (failB .bool "js.refused.not-an-array") fun xs =>
      arrFoldB vTy .bool xs bFalse
        (lam2 .bool vTy .bool fun acc el => iteB acc bTrue (call2 "js.lib.svz" el x))

/-- The elements of an array value, or the refusal. -/
def arrElems : DefDecl :=
  def1 vTy (.array vTy) fun a =>
    valueCase a [(5, 1, fun fs => (fst fs)), (7, 1, fun fs => (fst fs))] (failB (.array vTy) "js.refused.not-an-array")

/-- `a.map(f)` for a callback of one argument. -/
def arrMap1 : DefDecl :=
  def2 vTy (.arrow vTy [] vTy) vTy fun a f =>
    arrVB (arrMapB vTy vTy (call1 "js.lib.arrElems" a) f)

/-- `a.map(f)` for a callback of two arguments (element, index). -/
def arrMap2 : DefDecl :=
  def2 vTy (.arrow vTy [] (.arrow vTy [] vTy)) vTy fun a f =>
    arrVB (arrFoldB vTy (.array vTy) (call1 "js.lib.arrElems" a) (arrEmptyB vTy)
      (lam2 (.array vTy) vTy (.array vTy) fun acc el =>
        arrPushB vTy acc (app2B f el (numVB (fofIntB (arrLenB vTy acc))))))

/-- `a.filter(f)` for a callback of one argument returning a boolean. -/
def arrFilter1 : DefDecl :=
  def2 vTy (.arrow vTy [] vTy) vTy fun a f =>
    arrVB (arrFoldB vTy (.array vTy) (call1 "js.lib.arrElems" a) (arrEmptyB vTy)
      (lam2 (.array vTy) vTy (.array vTy) fun acc el =>
        iteB (call1 "js.lib.truthyVal" (appB f el)) (arrPushB vTy acc el) acc))

/-- `a.filter(Boolean)`: the truthy elements. -/
def arrFilterTruthy : DefDecl :=
  def1 vTy vTy fun a =>
    arrVB (arrFoldB vTy (.array vTy) (call1 "js.lib.arrElems" a) (arrEmptyB vTy)
      (lam2 (.array vTy) vTy (.array vTy) fun acc el =>
        iteB (call1 "js.lib.truthyVal" el) (arrPushB vTy acc el) acc))

/-- `a.join(sep)`: elements that are `undefined` or `null` are empty. -/
def arrJoin : DefDecl :=
  def2 vTy .bytes .bytes fun a sep =>
    letB (arrFoldB vTy .bytes (call1 "js.lib.arrElems" a) emptyBytes
      (lam2 .bytes vTy .bytes fun acc el =>
        bcat (bcat acc sep) (iteB (call1 "js.lib.isNullish" el) emptyBytes (call1 "js.lib.toStr" el)))) fun r =>
      iteB (ieq (ulen r) (il 0)) r (usub r (ulen sep) (isub (ulen r) (ulen sep)))

/-- The raw array `acc` followed by the elements of the iterable value `xs`, as a spread argument appends them. -/
def restConcat : DefDecl :=
  def2 (.array vTy) vTy (.array vTy) fun acc xs =>
    arrFoldB vTy (.array vTy) (call1 "js.lib.arrElems" xs) acc
      (lam2 (.array vTy) vTy (.array vTy) fun a el => arrPushB vTy a el)

/-- The element a set stores for `v`: `-0` is stored as `+0` (`Set.prototype.add`). -/
def normZero : DefDecl :=
  def1 vTy vTy fun v =>
    valueCase v [(3, 1, fun fs => iteB (fcmpB .eq (fst fs) fZeroB) (numVB fZeroB) v)] v

/-- `new Set(a)`: the elements of an array value without repeats (SameValueZero), in order. -/
def setFrom : DefDecl :=
  def1 vTy vTy fun a =>
    valueCase a
      [ (0, 0, fun _ => setVB (arrEmptyB vTy)),
        (1, 0, fun _ => setVB (arrEmptyB vTy)),
        (5, 1, fun fs => setVB (arrFoldB vTy (.array vTy) (fst fs) (arrEmptyB vTy)
          (lam2 (.array vTy) vTy (.array vTy) fun acc el0 =>
            letB (call1 "js.lib.normZero" el0) fun el =>
            iteB (arrFoldB vTy .bool acc bFalse
                (lam2 .bool vTy .bool fun f e => iteB f bTrue (call2 "js.lib.svz" e el)))
              acc (arrPushB vTy acc el)))) ]
      (failB vTy "js.refused.set-source")

/-- `s.has(x)` on a set value. -/
def setHas : DefDecl :=
  def2 vTy vTy .bool fun s x =>
    valueCase s [(7, 1, fun fs => arrFoldB vTy .bool (fst fs) bFalse
      (lam2 .bool vTy .bool fun f e => iteB f bTrue (call2 "js.lib.svz" e x)))]
      (failB .bool "js.refused.not-a-set")

/-- The value of the property named `key` of a record, or `undefined`. The fold keeps the first match in a
one-element array. -/
def recGet : DefDecl :=
  def2 (.array propTy) .bytes vTy fun ps key =>
    letB (arrFoldB propTy (.array vTy) ps (arrEmptyB vTy)
      (lam2 (.array vTy) propTy (.array vTy) fun acc p =>
        iteB (ilt (il 0) (arrLenB vTy acc)) acc
          (caseB p [(2, fun fs => iteB (call2 "js.lib.bytesEq" (fst fs) key) (arrPushB vTy acc ((snd fs))) acc)]))) fun hit =>
      iteB (ilt (il 0) (arrLenB vTy hit)) (arrGetB vTy hit (il 0)) undefB

/-- The TypeError of a property read of `key` on `v`, which is `undefined` or `null` (V8's message), as a thrown
completion (D9). -/
def nullishThrow (v key : B) : B :=
  let err (what : String) : B :=
    conB valueId 9 [conB valueId 8 [strLit "TypeError",
      bcat (strLit ("Cannot read properties of " ++ what ++ " (reading '")) (bcat key (strLit "')"))]]
  -- Symbol keys use an odd-length internal encoding, never a UTF-16 display name.
  iteB (ieq (imod (primB .bytesLen [key]) (il 2)) (il 0))
    (iteB (ieq (call1 "js.lib.tag" v) (il 0)) (err "undefined") (err "null"))
    (failB vTy "js.refused.symbol-diagnostic")

/-- `js.lib.checkNullish v key`: `v` itself, or the TypeError of a read of `key` when `v` is `undefined` or `null`. The
check of the receiver of a method call, before the method is read. -/
def checkNullish : DefDecl :=
  def2 vTy .bytes vTy fun v key => iteB (ile (call1 "js.lib.tag" v) (il 1)) (nullishThrow v key) v

/-- `o.key` for a property name that is not on any prototype. A read of `undefined` or `null` is a thrown completion. -/
def getProp : DefDecl :=
  def2 vTy .bytes vTy fun v key =>
    valueCase v
      [ (2, 1, fun _ => undefB),
        (3, 1, fun _ => undefB),
        (4, 1, fun fs => iteB (call2 "js.lib.bytesEq" key (strLit "length")) (numVB (fofIntB (ulen (fst fs))))
          (failB vTy "js.refused.string-property")),
        (5, 1, fun fs => iteB (call2 "js.lib.bytesEq" key (strLit "length")) (numVB (fofIntB (arrLenB vTy (fst fs))))
          (failB vTy "js.refused.array-property")),
        (6, 1, fun fs => call2 "js.lib.recGet" (fst fs) key),
        (7, 1, fun fs => iteB (call2 "js.lib.bytesEq" key (strLit "size")) (numVB (fofIntB (arrLenB vTy (fst fs))))
          (failB vTy "js.refused.set-property")),
        (8, 2, fun fs => iteB (call2 "js.lib.bytesEq" key (strLit "name")) (strVB (fst fs))
          (iteB (call2 "js.lib.bytesEq" key (strLit "message")) (strVB (snd fs))
             (failB vTy "js.refused.error-property"))),
        (13, 1, fun _ => failB vTy "js.refused.object-property-without-heap") ]
      (iteB (ile (call1 "js.lib.tag" v) (il 1)) (nullishThrow v key) (failB vTy "js.refused.property-of-host-value"))

/-- `ToPropertyKey` of a value, as a string (a number must be on the exact domain of `numToStr`). -/
def propKey : DefDecl :=
  def1 vTy .bytes fun k => call1 "js.lib.toStr" k

/-- `o[k]` for an array (a number index), a string (a number index) or a record (a string or number key). -/
def idxGet : DefDecl :=
  def2 vTy vTy vTy fun o k =>
    valueCase o
      [ (5, 1, fun fs => valueCase k
          [ (3, 1, fun ks =>
              let x := fst ks
              let xs := fst fs
              -- Both signed zeros name the first element. For other keys,
              -- exclude nonfinite values before fToInt, then reuse the
              -- truncated index for the integrality test and the read.
              iteB (fcmpB .eq x fZeroB)
                (iteB (ilt (il 0) (arrLenB vTy xs)) (arrGetB vTy xs (il 0)) undefB)
                (iteB (band (fcmpB .lt fZeroB x) (fcmpB .lt x (fofIntB (arrLenB vTy xs))))
                  (letB (ftoIntB x) fun i =>
                    iteB (fcmpB .eq (fofIntB i) x) (arrGetB vTy xs i) undefB) undefB)) ]
          (failB vTy "js.refused.array-key")),
        (6, 1, fun fs => call2 "js.lib.recGet" (fst fs) (call1 "js.lib.propKey" k)) ]
      (failB vTy "js.refused.index-receiver")

/-- `{...o, key: x}` and `o.key = x` on a record value: the property is replaced (it keeps its place) or added, an
integer-like key among the leading integer keys in ascending order, any other key at the end (`OrdinaryOwnPropertyKeys`). -/
def setProp : DefDecl :=
  def3 vTy .bytes vTy vTy fun o key x =>
    valueCase o
      [ (6, 1, fun fs =>
          letB (arrFoldB propTy .bool (fst fs) bFalse
            (lam2 .bool propTy .bool fun f p =>
              caseB p [(2, fun q => iteB f bTrue (call2 "js.lib.bytesEq" (fst q) key))])) fun has =>
          letB (call1 "js.heap.indexOf" key) fun ix =>
          -- the number of integer keys below the new one: its position among the leading integer keys
          letB (arrFoldB propTy .int (fst fs) (il 0)
            (lam2 .int propTy .int fun n p =>
              caseB p [(2, fun q => letB (call1 "js.heap.indexOf" (fst q)) fun pj =>
                iteB (band (ile (il 0) pj) (ilt pj ix)) (iadd n (il 1)) n)])) fun pos =>
          recVB (iteB has
            (arrMapB propTy propTy (fst fs)
              (lam1 propTy propTy fun p =>
                caseB p [(2, fun q => iteB (call2 "js.lib.bytesEq" (fst q) key) (propB key x) p)]))
            (iteB (bor (ilt ix (il 0)) (ile (arrLenB propTy (fst fs)) pos))
              (arrPushB propTy (fst fs) (propB key x))
              (arrFoldB propTy (.array propTy) (fst fs) (arrEmptyB propTy)
                (lam2 (.array propTy) propTy (.array propTy) fun acc p =>
                  iteB (ieq (arrLenB propTy acc) pos)
                    (arrPushB propTy (arrPushB propTy acc (propB key x)) p)
                    (arrPushB propTy acc p)))))) ]
      (failB vTy "js.refused.property-write")


/-! ### Shape adaptation, completions and promises -/

/-- A value that must be a number (the shape of a variable that holds one). -/
def unNum : DefDecl :=
  def1 vTy .f64 fun a => valueCase a [(3, 1, fun fs => (fst fs))] (failB .f64 "js.refused.shape-mismatch")
def unBool : DefDecl :=
  def1 vTy .bool fun a => valueCase a [(2, 1, fun fs => (fst fs))] (failB .bool "js.refused.shape-mismatch")
def unStr : DefDecl :=
  def1 vTy .bytes fun a => valueCase a [(4, 1, fun fs => (fst fs))] (failB .bytes "js.refused.shape-mismatch")

/-- `slice` on a value receiver (WG-6632): a string slices as `s.slice(a, b)`; any other value is refused at run time,
since its `slice` is not a string method. -/
def sliceV : DefDecl :=
  def3 vTy .f64 .f64 vTy fun v a b =>
    valueCase v [(4, 1, fun fs => conB valueId 4 [call3 "js.lib.slice" (fst fs) a b])]
      (failB vTy "js.refused.slice-receiver")

/-- Whether a value is the thrown-completion marker. -/
def isThrown : DefDecl :=
  def1 vTy .bool fun a => ieq (call1 "js.lib.tag" a) (il 9)

/-- The value carried by a thrown completion. -/
def thrownVal : DefDecl :=
  def1 vTy vTy fun a => valueCase a [(9, 1, fun fs => (fst fs))] a

/-- `await v`: a fulfilled promise gives its value, a rejected one is a thrown completion, anything else is itself. -/
def awaitV : DefDecl :=
  def1 vTy vTy fun a =>
    valueCase a [(11, 1, fun fs => (fst fs)), (12, 1, fun fs => conB valueId 9 [(fst fs)])] a

/-- The promise an async function returns for the completion of its body: a thrown completion is a rejection, a promise
is adopted, any other value is a fulfilment. -/
def finishAsync : DefDecl :=
  def1 vTy vTy fun a =>
    valueCase a
      [ (9, 1, fun fs => conB valueId 12 [(fst fs)]),
        (11, 1, fun _ => a),
        (12, 1, fun _ => a) ]
      (conB valueId 11 [a])

/-- `typeof v` as a string. -/
def typeOfV : DefDecl :=
  def1 vTy .bytes fun a =>
    valueCase a
      [ (0, 0, fun _ => strLit "undefined"), (1, 0, fun _ => strLit "object"), (2, 1, fun _ => strLit "boolean"),
        (3, 1, fun _ => strLit "number"), (4, 1, fun _ => strLit "string"), (10, 1, fun _ => strLit "function"),
        (14, 1, fun _ => strLit "bigint") ]
      (strLit "object")


/-! ### More value operations -/

/-- The length of a string as a number. -/
def ofIntLen : DefDecl := def1 .bytes .f64 fun s => fofIntB (ulen s)

/-- `Number.isInteger` and `Number.isFinite` on any value. -/
def isIntegerV : DefDecl :=
  def1 vTy .bool fun a => valueCase a [(3, 1, fun fs => call1 "js.lib.isInteger" (fst fs))] bFalse
def isSafeIntegerV : DefDecl :=
  def1 vTy .bool fun a => valueCase a [(3, 1, fun fs => call1 "js.lib.isSafeInteger" (fst fs))] bFalse
def isFiniteV : DefDecl :=
  def1 vTy .bool fun a => valueCase a [(3, 1, fun fs => call1 "js.lib.isFinite" (fst fs))] bFalse
/-- `Number.isNaN`: only a number can be NaN, no value is converted. -/
def isNaNV : DefDecl :=
  def1 vTy .bool fun a => valueCase a [(3, 1, fun fs => call1 "js.lib.isNaN" (fst fs))] bFalse

/-- `x.includes(y)` on an array value or a string value. -/
def includesV : DefDecl :=
  def2 vTy vTy .bool fun a x =>
    valueCase a
      [ (4, 1, fun fs => valueCase x [(4, 1, fun ys => call2 "js.lib.strIncludes" (fst fs) (fst ys))]
          (failB .bool "js.refused.includes-argument")),
        (5, 1, fun _ => call2 "js.lib.arrIncludes" a x) ]
      (failB .bool "js.refused.includes-receiver")

/-- The elements of an array or a set, or the code points of a string, as an array value (what `for...of` walks). -/
def iterArr : DefDecl :=
  def1 vTy vTy fun a =>
    valueCase a [(5, 1, fun _ => a), (7, 1, fun fs => arrVB (fst fs)),
      (4, 1, fun fs => arrVB (call1 "js.lib.strCodePoints" (fst fs)))] (failB vTy "js.refused.not-iterable")

/-- The length of an array value, as a number, and its element at a number index. -/
def arrLenNum : DefDecl :=
  def1 vTy .f64 fun a => valueCase a [(5, 1, fun fs => fofIntB (arrLenB vTy (fst fs)))] (failB .f64 "js.refused.not-an-array")
def arrAt : DefDecl :=
  def2 vTy .f64 vTy fun a i =>
    valueCase a [(5, 1, fun fs => iteB (band (fcmpB .le fZeroB i) (fcmpB .lt i (fofIntB (arrLenB vTy (fst fs)))))
      (arrGetB vTy (fst fs) (ftoIntB i)) undefB)] (failB vTy "js.refused.not-an-array")

/-- `{...base, ...other}`: the properties of `other` set on `base`. -/
def recMerge : DefDecl :=
  def2 vTy vTy vTy fun base other =>
    valueCase other
      [ (0, 0, fun _ => base), (1, 0, fun _ => base),
        (6, 1, fun fs => arrFoldB propTy vTy (fst fs) base
          (lam2 vTy propTy vTy fun acc p =>
            caseB p [(2, fun q => call3 "js.lib.setProp" acc (fst q) ((snd q)))])) ]
      (failB vTy "js.refused.spread-source")

/-- `[...base, ...other]` for an array or a set. -/
def arrSpread : DefDecl :=
  def2 vTy vTy vTy fun base other =>
    valueCase other
      [ (5, 1, fun fs => arrFoldB vTy vTy (fst fs) base
          (lam2 vTy vTy vTy fun acc el => call2 "js.lib.push" acc el)),
        (7, 1, fun fs => arrFoldB vTy vTy (fst fs) base
          (lam2 vTy vTy vTy fun acc el => call2 "js.lib.push" acc el)),
        (4, 1, fun fs => call2 "js.lib.arrSpread" base (arrVB (call1 "js.lib.strCodePoints" (fst fs)))) ]
      (failB vTy "js.refused.spread-source")

/-- A call of a function value: a host function runs the effect (the caller performs it), anything else is refused. -/
def isHostFn : DefDecl :=
  def1 vTy .bool fun a => valueCase a [(10, 1, fun _ => bTrue)] bFalse


/-- `b` to the non-negative integer power `e` (`e` is small: the caller bounds it), by repeated multiplication. -/
def intPow : DefDecl :=
  def2 .int .int .int fun b e => iteB (ieq e (il 0)) (il 1) (imul b (call2 "js.lib.intPow" b (isub e (il 1))))

/-- `b ** e` (ECMA-262 6.1.6.1.3, Number::exponentiate) exactly, where the result is determined: `x ** 0` is 1 for every
`x`; for an integer `b` and an integer `1 <= e <= 60` the result is the integer `b^e`, returned when it lies strictly
inside the exact integers (`|b^e| < 2^53`). Every other power is the named refusal `js.refused.power-approximated`: the
specification leaves its precision to the implementation, so only the exact cases are answered. -/
def powExact : DefDecl :=
  def2 .f64 .f64 .f64 fun b e =>
    iteB (fcmpB .eq e fZeroB) fOneB
      (iteB (band (call1 "js.lib.isInteger" b) (band (call1 "js.lib.isInteger" e)
            (band (fcmpB .lt fZeroB e) (fcmpB .le e (fl 0x404E000000000000)))))
        (letB (ftoIntB b) fun bi =>
          letB (call2 "js.lib.intPow" bi (ftoIntB e)) fun r =>
            iteB (band (ilt (il (-9007199254740992)) r) (ilt r (il 9007199254740992)))
              (fofIntB r) (failB .f64 "js.refused.power-approximated"))
        (failB .f64 "js.refused.power-approximated"))

/-- The rest of an array pattern (`[a, b, ...r]`): the elements of the array from index `i` on, as a new array (empty when
`i` is past the end). -/
def arrRest : DefDecl :=
  def2 vTy .int vTy fun a i =>
    valueCase a
      [ (5, 1, fun fs =>
          letB (arrLenB vTy (fst fs)) fun len =>
            letB (iteB (ilt len i) len i) fun from_ => arrVB (arrSliceB vTy (fst fs) from_ (isub len from_))) ]
      (failB vTy "js.refused.not-an-array")

/-- The raw rest array of an array value from index `i` on: the kernel parameter a rest parameter takes
(`js.heap.invoke` packing a call's arguments for a rest-parameter callee), as a raw array of values. -/
def arrRestRaw : DefDecl :=
  def2 vTy .int (.array vTy) fun a i =>
    valueCase a
      [ (5, 1, fun fs =>
          letB (arrLenB vTy (fst fs)) fun len =>
            letB (iteB (ilt len i) len i) fun from_ => arrSliceB vTy (fst fs) from_ (isub len from_)) ]
      (failB (.array vTy) "js.refused.not-an-array")

/-- The library definitions, by identifier. -/
def defs : List (DefId × DefDecl) :=
  [ ("js.lib.trunc", truncDef), ("js.lib.pow2Int", pow2Int), ("js.lib.fracMant", fracMant), ("js.lib.fracExp", fracExp),
    ("js.lib.fmodAbs", fmodAbs), ("js.lib.fmod", fmodDef),
    ("js.lib.intDigits", intDigits), ("js.lib.min", mathMin), ("js.lib.max", mathMax), ("js.lib.maxSpread", maxSpread), ("js.lib.minSpread", minSpread),
    ("js.lib.isInteger", isIntegerNum), ("js.lib.isFinite", isFiniteNum), ("js.lib.isNaN", isNaNNum),
    ("js.lib.bytesEqFrom", bytesEqFrom), ("js.lib.bytesEq", bytesEq), ("js.lib.repeatTo", repeatTo),
    ("js.lib.padStart", padStart), ("js.lib.clampIdx", clampIdx), ("js.lib.slice", sliceStr), ("js.lib.sliceV", sliceV),
    ("js.lib.matchAt", matchAt), ("js.lib.indexFrom", indexFrom), ("js.lib.strIncludes", strIncludes),
    ("js.lib.startsWith", strStartsWith), ("js.lib.endsWith", strEndsWith), ("js.lib.splitFrom", splitFrom),
    ("js.lib.splitUnitsFwdAcc", splitUnitsFwdAcc), ("js.lib.splitUnitsFwd", splitUnitsFwd), ("js.lib.split", strSplit),
    ("js.lib.isWs", isWs), ("js.lib.trimStart", trimStart), ("js.lib.trimEnd", trimEnd), ("js.lib.trim", strTrim),
    ("js.lib.tag", tagDef), ("js.lib.toStr", toStr), ("js.lib.toPrim", toPrim), ("js.lib.plusV", plusV), ("js.lib.seq", seq), ("js.lib.svz", svz),
    ("js.lib.isNullish", isNullish), ("js.lib.looseEq", looseEq), ("js.lib.intPow", intPow), ("js.lib.powExact", powExact), ("js.lib.arrRest", arrRest), ("js.lib.push", pushDef), ("js.lib.arrIncludes", arrIncludes),
    ("js.lib.arrElems", arrElems), ("js.lib.arrMap1", arrMap1), ("js.lib.arrMap2", arrMap2),
    ("js.lib.arrFilter1", arrFilter1), ("js.lib.arrFilterTruthy", arrFilterTruthy), ("js.lib.arrJoin", arrJoin),
    ("js.lib.normZero", normZero), ("js.lib.restConcat", restConcat), ("js.lib.setFrom", setFrom), ("js.lib.setHas", setHas), ("js.lib.recGet", recGet), ("js.lib.getProp", getProp), ("js.lib.checkNullish", checkNullish),
    ("js.lib.propKey", propKey), ("js.lib.unNum", unNum), ("js.lib.unBool", unBool), ("js.lib.unStr", unStr),
    ("js.lib.isThrown", isThrown), ("js.lib.thrownVal", thrownVal), ("js.lib.arrRestRaw", arrRestRaw), ("js.lib.awaitV", awaitV),
    ("js.lib.finishAsync", finishAsync), ("js.lib.ofIntLen", ofIntLen), ("js.lib.isIntegerV", isIntegerV), ("js.lib.isSafeIntegerV", isSafeIntegerV),
    ("js.lib.isFiniteV", isFiniteV), ("js.lib.isNaNV", isNaNV), ("js.lib.includesV", includesV), ("js.lib.iterArr", iterArr),
    ("js.lib.arrLenNum", arrLenNum), ("js.lib.arrAt", arrAt), ("js.lib.recMerge", recMerge), ("js.lib.arrSpread", arrSpread),
    ("js.lib.isHostFn", isHostFn),
    ("js.lib.typeOf", typeOfV), ("js.lib.idxGet", idxGet), ("js.lib.setProp", setProp) ] ++ JsNumStr.defs ++ JsBitwise.defs ++ JsBigInt.defs

end TypeScriptPlugin.JsLibStd
