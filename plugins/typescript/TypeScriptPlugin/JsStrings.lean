import TypeScriptPlugin.JsLib
import TypeScriptPlugin.JsBuild
import TypeScriptPlugin.JsLibStd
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

/-- The library definitions of this module, by identifier. -/
def defs : List (DefId × DefDecl) :=
  [ ("js.lib.strCodePointsFrom", strCodePointsFrom), ("js.lib.strCodePoints", strCodePoints),
    ("js.lib.codePointAtStr", codePointAtStr), ("js.lib.trimStartStr", trimStartStr),
    ("js.lib.trimEndStr", trimEndStr), ("js.lib.strRepeat", strRepeat) ]

end TypeScriptPlugin.JsStrings
