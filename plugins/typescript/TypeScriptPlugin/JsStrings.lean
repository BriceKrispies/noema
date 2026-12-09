import TypeScriptPlugin.JsLib
import TypeScriptPlugin.JsBuild
import TypeScriptPlugin.JsLibStd
import TypeScriptPlugin.JsBitwise
/-!
# String methods and string iteration as modelled builtins (WG-6624)

Strings are UTF-16LE bytes (`JsLibStd`). These models are exact on their ECMA-262 definitions:

* `trimStart`, `trimEnd`: the `WhiteSpace` and `LineTerminator` code units of `JsLibStd.isWs` are removed from the start
  (end); the result is the remaining code units.
* `repeat(n)`: `ToIntegerOrInfinity(n)` (NaN is 0, fractions truncate); a count below zero or above `2^31` is a named
  refusal (`js.refused.repeat-count`: a RangeError in JavaScript, which the model does not throw); `s.repeat(0)` and
  the empty string repeat to the empty string.
* `codePointAt(i)`: `ToIntegerOrInfinity(i)`; undefined outside `0 <= i < length`; otherwise the code point at `i`, which
  combines a high surrogate at `i` with a low surrogate at `i + 1`.
* string iteration: the code points of a string, each as a string (a surrogate pair is one code point). This is what
  `for...of` and `[...s]` walk (`js.lib.strCodePoints`).
-/
namespace TypeScriptPlugin.JsStrings

open Noema TypeScriptPlugin.JsLib TypeScriptPlugin.JsBuild TypeScriptPlugin.JsLibStd

/-- The number of code units of the code point at unit `i`: two for a high surrogate followed by a low surrogate, else one.
The second unit is read only when it is in the string. -/
def cpWidth (s i : B) : B :=
  letB (uget s i) fun u =>
    iteB (band (ile (il 0xD800) u) (ile u (il 0xDBFF)))
      (iteB (ilt (iadd i (il 1)) (ulen s))
        (letB (uget s (iadd i (il 1))) fun v =>
          iteB (band (ile (il 0xDC00) v) (ile v (il 0xDFFF))) (il 2) (il 1))
        (il 1))
      (il 1)

/-- The code points of `s` from unit `i` on, appended to the array `acc`. -/
def strCodePointsFrom : DefDecl :=
  def3 .bytes .int (.array vTy) (.array vTy) fun s i acc =>
    iteB (ile (ulen s) i) acc
      (letB (cpWidth s i) fun w =>
        call3 "js.lib.strCodePointsFrom" s (iadd i w) (arrPushB vTy acc (strVB (usub s i w))))

/-- The code points of a string, each as a string value in an array value. -/
def strCodePoints : DefDecl :=
  def1 .bytes (.array vTy) fun s => call3 "js.lib.strCodePointsFrom" s (il 0) (arrEmptyB vTy)

/-- `s.codePointAt(x)` for a binary64 index `x` (NaN is 0, a fraction truncates); undefined outside the string. -/
def codePointAtStr : DefDecl :=
  def2 .bytes .f64 vTy fun s x =>
    letB (call1 "js.lib.trunc" (iteB (fnanB x) fZeroB x)) fun t =>
      iteB (fcmpB .lt t fZeroB) undefB
        (iteB (fcmpB .ge t (fofIntB (ulen s))) undefB
          (letB (ftoIntB t) fun i =>
            letB (uget s i) fun u =>
              numVB (fofIntB
                (iteB (band (ile (il 0xD800) u) (ile u (il 0xDBFF)))
                  (iteB (ilt (iadd i (il 1)) (ulen s))
                    (letB (uget s (iadd i (il 1))) fun v =>
                      iteB (band (ile (il 0xDC00) v) (ile v (il 0xDFFF)))
                        (iadd (iadd (imul (isub u (il 0xD800)) (il 1024)) (isub v (il 0xDC00))) (il 0x10000))
                        u)
                    u)
                  u))))

/-- `s.trimStart()`: the string without its leading white space and line terminators. -/
def trimStartStr : DefDecl :=
  def1 .bytes .bytes fun s =>
    letB (call2 "js.lib.trimStart" s (il 0)) fun i => usub s i (isub (ulen s) i)

/-- `s.trimEnd()`: the string without its trailing white space and line terminators. -/
def trimEndStr : DefDecl :=
  def1 .bytes .bytes fun s =>
    letB (call2 "js.lib.trimEnd" s (ulen s)) fun j => usub s (il 0) j

/-- `s.repeat(x)` for a binary64 count: `ToIntegerOrInfinity`, then the string repeated that many times. -/
def strRepeat : DefDecl :=
  def2 .bytes .f64 .bytes fun s x =>
    letB (call1 "js.lib.trunc" (iteB (fnanB x) fZeroB x)) fun t =>
      iteB (fcmpB .lt t fZeroB) (failB .bytes "js.refused.repeat-count")
        (iteB (fcmpB .gt t (fl 0x41E0000000000000)) (failB .bytes "js.refused.repeat-count")
          (iteB (ieq (ulen s) (il 0)) emptyBytes
            (call3 "js.lib.repeatTo" s (imul (ftoIntB t) (ulen s)) emptyBytes)))

/-- A call of a library definition with any number of curried arguments. -/
def callL (d : DefId) (args : List B) : B := args.foldl appB (refB d)

/-- `ToIntegerOrInfinity(x)` clamped into `0..len`: NaN is 0, a negative value is 0, a value past `len` is `len`
(`substring` and `indexOf` bounds). -/
def posClamp : DefDecl :=
  def2 .f64 .int .int fun x len =>
    letB (call1 "js.lib.trunc" (iteB (fnanB x) fZeroB x)) fun t =>
      iteB (fcmpB .lt t fZeroB) (il 0)
        (iteB (fcmpB .gt t (fofIntB len)) len (ftoIntB t))

/-- `s.substring(a, b)`: both bounds clamped into the string, then swapped so that the lower one comes first. -/
def substringStr : DefDecl :=
  def3 .bytes .f64 .f64 .bytes fun s a b =>
    letB (call2 "js.lib.posClamp" a (ulen s)) fun i =>
      letB (call2 "js.lib.posClamp" b (ulen s)) fun j =>
        iteB (ilt i j) (usub s i (isub j i)) (usub s j (isub i j))

/-- `s.indexOf(p, x)`: the first index at or after the clamped position `x` where `p` occurs, or `-1`. -/
def indexOfFromStr : DefDecl :=
  def3 .bytes .bytes .f64 .int fun s p x => call3 "js.lib.indexFrom" s p (call2 "js.lib.posClamp" x (ulen s))

/-- `s.charCodeAt(x)`: the code unit at the truncated index `x`, or NaN outside the string. -/
def charCodeAtStr : DefDecl :=
  def2 .bytes .f64 .f64 fun s x =>
    letB (call1 "js.lib.trunc" (iteB (fnanB x) fZeroB x)) fun t =>
      iteB (bor (fcmpB .lt t fZeroB) (fcmpB .ge t (fofIntB (ulen s)))) fNaNB
        (fofIntB (uget s (ftoIntB t)))

/-- `s.replaceAll(p, r)` from unit `pos` on, for string `p` and `r`: each occurrence of `p` at or after `pos` is replaced
by `r`, the occurrences found left to right without overlap. An empty `p` matches before every unit and at the end, so
`"ab".replaceAll("", r)` is `r a r b r`. -/
def replaceAllFrom : DefDecl :=
  def4 .bytes .bytes .bytes .int .bytes fun s p r pos =>
    letB (call3 "js.lib.indexFrom" s p pos) fun idx =>
      iteB (ilt idx (il 0)) (usub s pos (isub (ulen s) pos))
        (letB (bcat (usub s pos (isub idx pos)) r) fun pre =>
          iteB (ilt (il 0) (ulen p))
            (bcat pre (callL "js.lib.replaceAllFrom" [s, p, r, iadd idx (ulen p)]))
            (iteB (ieq idx (ulen s)) pre
              (bcat pre (bcat (usub s idx (il 1)) (callL "js.lib.replaceAllFrom" [s, p, r, iadd idx (il 1)])))))

/-- `s.replaceAll(p, r)` for string `p` and `r`. -/
def replaceAllStr : DefDecl :=
  def3 .bytes .bytes .bytes .bytes fun s p r => callL "js.lib.replaceAllFrom" [s, p, r, il 0]

/-- `String.fromCharCode(x)` for one argument already converted to a binary64 value: the one-unit string of
`ToUint16(x)` (`ToUint32` reduced modulo 2^16; zero for NaN and the infinities). -/
def fromCharCode1 : DefDecl :=
  def1 .f64 .bytes fun x => unitStr (primB .intMod [JsBitwise.toU32Int x, litB (.int 65536)])

/-- The library definitions of this module, by identifier. -/
def defs : List (DefId × DefDecl) :=
  [ ("js.lib.fromCharCode1", fromCharCode1), ("js.lib.strCodePointsFrom", strCodePointsFrom), ("js.lib.strCodePoints", strCodePoints),
    ("js.lib.codePointAtStr", codePointAtStr), ("js.lib.trimStartStr", trimStartStr),
    ("js.lib.trimEndStr", trimEndStr), ("js.lib.strRepeat", strRepeat),
    ("js.lib.posClamp", posClamp), ("js.lib.substring", substringStr), ("js.lib.indexOfFrom", indexOfFromStr),
    ("js.lib.charCodeAt", charCodeAtStr), ("js.lib.replaceAllFrom", replaceAllFrom),
    ("js.lib.replaceAll", replaceAllStr) ]

end TypeScriptPlugin.JsStrings
