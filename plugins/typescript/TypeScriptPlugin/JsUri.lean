import TypeScriptPlugin.JsLib
import TypeScriptPlugin.JsBuild
import TypeScriptPlugin.JsLibStd
import TypeScriptPlugin.JsHeap
/-!
# `encodeURI`, `encodeURIComponent`, `decodeURI`, `decodeURIComponent` (WG-6642)

`Encode` and `Decode` of ECMA-262 19.2.6.5 and 19.2.6.6, over UTF-16LE strings. Each answers a string value, or the thrown
`URIError` `URI malformed` (V8's message) for a lone surrogate (`Encode`), a bad escape, a bad UTF-8 sequence (overlong,
surrogate, above U+10FFFF, truncated) (`Decode`). `keep` is the flag of the extra set: for `encodeURI` the reserved
characters and `#` are not escaped, for `decodeURI` an escape of one of them is kept as written.
-/
namespace TypeScriptPlugin.JsUri

open Noema TypeScriptPlugin.JsLib TypeScriptPlugin.JsBuild TypeScriptPlugin.JsLibStd TypeScriptPlugin.JsHeap

def malformed : B := throwVB (errVB (strLit "URIError") (strLit "URI malformed"))

def inRange (u lo hi : B) : B := band (ile lo u) (ile u hi)

/-- The characters `;/?:@&=+$,#`. -/
def isReservedU (u : B) : B :=
  bor (bor (bor (ieq u (il 59)) (ieq u (il 47))) (bor (ieq u (il 63)) (ieq u (il 58))))
    (bor (bor (bor (ieq u (il 64)) (ieq u (il 38))) (bor (ieq u (il 61)) (ieq u (il 43))))
      (bor (bor (ieq u (il 36)) (ieq u (il 44))) (ieq u (il 35))))

/-- Unreserved: letters, digits and `-_.!~*'()`. -/
def isUnreservedU (u : B) : B :=
  bor (bor (inRange u (il 65) (il 90)) (inRange u (il 97) (il 122)))
    (bor (inRange u (il 48) (il 57))
      (bor (bor (ieq u (il 45)) (ieq u (il 95))) (bor (bor (ieq u (il 46)) (ieq u (il 33)))
        (bor (bor (ieq u (il 126)) (ieq u (il 42))) (bor (ieq u (il 39)) (bor (ieq u (il 40)) (ieq u (il 41))))))))

def hexUnit (d : B) : B := iteB (ilt d (il 10)) (iadd d (il 48)) (iadd d (il 55))
/-- `%XX` of a byte. -/
def pct (b : B) : B :=
  bcat (unitStr (il 37)) (bcat (unitStr (hexUnit (idiv b (il 16)))) (unitStr (hexUnit (imod b (il 16)))))

def encGo : DefDecl :=
  defN [.bytes, .int, .bytes, .bool] vTy (fun
    | [s, i, acc, keep] =>
      iteB (ile (ulen s) i) (strVB acc)
        (letB (uget s i) fun u =>
          iteB (bor (isUnreservedU u) (band keep (isReservedU u)))
            (callN "js.uri.encGo" [s, iadd i (il 1), bcat acc (unitStr u), keep])
            (iteB (inRange u (il 0xDC00) (il 0xDFFF)) malformed
              (iteB (inRange u (il 0xD800) (il 0xDBFF))
                (iteB (band (ilt (iadd i (il 1)) (ulen s)) (inRange (uget s (iadd i (il 1))) (il 0xDC00) (il 0xDFFF)))
                  (letB (iadd (iadd (imul (isub u (il 0xD800)) (il 1024)) (isub (uget s (iadd i (il 1))) (il 0xDC00))) (il 0x10000)) fun cp =>
                    callN "js.uri.encGo" [s, iadd i (il 2),
                      bcat acc (bcat (pct (iadd (il 0xF0) (idiv cp (il 262144))))
                        (bcat (pct (iadd (il 0x80) (imod (idiv cp (il 4096)) (il 64))))
                          (bcat (pct (iadd (il 0x80) (imod (idiv cp (il 64)) (il 64))))
                            (pct (iadd (il 0x80) (imod cp (il 64))))))), keep])
                  malformed)
                (callN "js.uri.encGo"
                  [s, iadd i (il 1),
                    bcat acc
                      (iteB (ilt u (il 0x80)) (pct u)
                        (iteB (ilt u (il 0x800))
                          (bcat (pct (iadd (il 0xC0) (idiv u (il 64)))) (pct (iadd (il 0x80) (imod u (il 64)))))
                          (bcat (pct (iadd (il 0xE0) (idiv u (il 4096))))
                            (bcat (pct (iadd (il 0x80) (imod (idiv u (il 64)) (il 64))))
                              (pct (iadd (il 0x80) (imod u (il 64)))))))), keep]))))
    | _ => failB vTy "js.refused.internal-arity")

def hexVal (u : B) : B :=
  iteB (inRange u (il 48) (il 57)) (isub u (il 48))
    (iteB (inRange u (il 65) (il 70)) (isub u (il 55))
      (iteB (inRange u (il 97) (il 102)) (isub u (il 87)) (il (-1))))

/-- The byte of the escape `%XX` at unit `k`, or -1. -/
def pctByte : DefDecl :=
  def2 .bytes .int .int fun s k =>
    iteB (band (ilt (iadd k (il 2)) (ulen s)) (ieq (uget s k) (il 37)))
      (letB (hexVal (uget s (iadd k (il 1)))) fun a =>
        letB (hexVal (uget s (iadd k (il 2)))) fun b =>
          iteB (bor (ilt a (il 0)) (ilt b (il 0))) (il (-1)) (iadd (imul a (il 16)) b))
      (il (-1))

def cpUnits (cp : B) : B :=
  iteB (ilt cp (il 0x10000)) (unitStr cp)
    (letB (isub cp (il 0x10000)) fun v =>
      bcat (unitStr (iadd (il 0xD800) (idiv v (il 1024)))) (unitStr (iadd (il 0xDC00) (imod v (il 1024)))))

/-- The multi-byte escape that starts at unit `i` with the lead byte `b` (at least 0x80): the code point it encodes, appended
to `acc`, or the thrown `URIError`. -/
def decMulti : DefDecl :=
  defN [.bytes, .int, .bytes, .bool, .int] vTy (fun
    | [s, i, acc, keep, b] =>
      letB (iteB (inRange b (il 0xC2) (il 0xDF)) (il 2)
          (iteB (inRange b (il 0xE0) (il 0xEF)) (il 3)
            (iteB (inRange b (il 0xF0) (il 0xF4)) (il 4) (il 0)))) fun n =>
        letB (call2 "js.uri.pctByte" s (iadd i (il 3))) fun b2 =>
        letB (iteB (ilt (il 2) n) (call2 "js.uri.pctByte" s (iadd i (il 6))) (il 0x80)) fun b3 =>
        letB (iteB (ilt (il 3) n) (call2 "js.uri.pctByte" s (iadd i (il 9))) (il 0x80)) fun b4 =>
        letB (iteB (ieq n (il 2))
            (iadd (imul (isub b (il 0xC0)) (il 64)) (isub b2 (il 0x80)))
            (iteB (ieq n (il 3))
              (iadd (iadd (imul (isub b (il 0xE0)) (il 4096)) (imul (isub b2 (il 0x80)) (il 64))) (isub b3 (il 0x80)))
              (iadd (iadd (iadd (imul (isub b (il 0xF0)) (il 262144)) (imul (isub b2 (il 0x80)) (il 4096)))
                (imul (isub b3 (il 0x80)) (il 64))) (isub b4 (il 0x80))))) fun cp =>
        iteB (bor (ieq n (il 0))
              (bor (bnot (band (inRange b2 (il 0x80) (il 0xBF))
                    (band (inRange b3 (il 0x80) (il 0xBF)) (inRange b4 (il 0x80) (il 0xBF)))))
                (bor (band (ieq n (il 3)) (bor (ilt cp (il 0x800)) (inRange cp (il 0xD800) (il 0xDFFF))))
                  (band (ieq n (il 4)) (bor (ilt cp (il 0x10000)) (ilt (il 0x10FFFF) cp))))))
          malformed
          (callN "js.uri.decGo" [s, iadd i (imul n (il 3)), bcat acc (cpUnits cp), keep])
    | _ => failB vTy "js.refused.internal-arity")

def decGo : DefDecl :=
  defN [.bytes, .int, .bytes, .bool] vTy (fun
    | [s, i, acc, keep] =>
      iteB (ile (ulen s) i) (strVB acc)
        (letB (uget s i) fun u =>
          iteB (bnot (ieq u (il 37)))
            (callN "js.uri.decGo" [s, iadd i (il 1), bcat acc (unitStr u), keep])
            (letB (call2 "js.uri.pctByte" s i) fun b =>
              iteB (ilt b (il 0)) malformed
                (iteB (ilt b (il 0x80))
                  (callN "js.uri.decGo"
                    [s, iadd i (il 3), bcat acc (iteB (band keep (isReservedU b)) (usub s i (il 3)) (unitStr b)), keep])
                  (callN "js.uri.decMulti" [s, i, acc, keep, b]))))
    | _ => failB vTy "js.refused.internal-arity")

/-- `encodeURI(s)` (`keep` true) and `encodeURIComponent(s)` (`keep` false) of a string. -/
def encode : DefDecl := def2 .bytes .bool vTy fun s keep => callN "js.uri.encGo" [s, il 0, emptyBytes, keep]
def decode : DefDecl := def2 .bytes .bool vTy fun s keep => callN "js.uri.decGo" [s, il 0, emptyBytes, keep]

def defs : List (DefId × DefDecl) :=
  [ ("js.uri.encGo", encGo), ("js.uri.pctByte", pctByte), ("js.uri.decGo", decGo), ("js.uri.decMulti", decMulti),
    ("js.uri.encode", encode), ("js.uri.decode", decode) ]

end TypeScriptPlugin.JsUri
