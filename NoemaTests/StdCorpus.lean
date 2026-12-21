import NoemaTests.NativeTest
import Noema.Lib.Stdlib
/-!
# Agreement cases of the standard library (WG-6706)

Each case's store is the whole standard library (`Noema.Stdlib.objects`) and a `main : unit -> τ` that exercises
one part of it; `noema-rust-agree --only std:` lowers every case to Rust, runs it and compares its outcome with the
reference machine's.  Floats are observed as their bit patterns (`u64`), so agreement is bit-exact.

The cases cover ordered maps (insertion order differs from key order), sets, tuples and options with derived
equality and order, a phantom type parameter, `array.range`/`tabulate`, the `int` bitwise operations and divisions,
the PRNG and BLAKE3 seed derivation, the `f64` functions (and the named failure of a large trigonometric argument),
`f64` total order, the text functions, and the Unicode properties, lowercasing, uppercasing and grapheme clusters.
-/
namespace NoemaTests.StdCorpus

open Noema Noema.Stdlib Noema.Regex.Dsl NativeTest

/-- A case: the library, extra objects and `main () = body`. -/
def std (name : String) (cod : Ty) (body : B) (extra : List (ObjId × SemObject) := []) (fuel : Nat := 50000000) : Case :=
  { name := "std: " ++ name, defs := [], expect := "", fuel := fuel,
    objects := Noema.Stdlib.objects ++ extra ++ [("main", .defn (gdef 0 [.unit] cod (a1 fun _ => body)))] }

def strCat (xs : List B) : B := xs.foldl (fun acc x => primB .strAppend [acc, x]) (strB "")
def showI (x : B) : B := primB .strOfInt [x]
def sep : B := strB ","
def joinI (xs : List B) : B := strCat (xs.flatMap fun x => [showI x, sep])

def mStr : List Ty := [.str, .int]
def cmpStr : B := refT "std.cmp.str" []
def ins (m : B) (k : String) (v : Int) : B := callT "std.map.insert" mStr [cmpStr, m, strB k, intB v]

/-- The keys of a map joined in iteration order, then the value of `"a"` and the size. -/
def mapBody : B :=
  letB (ins (ins (ins (ins (refT "std.map.empty" mStr) "pear" 2) "apple" 1) "zebra" 3) "apple" 10) fun m =>
  letB (callT "std.map.remove" mStr [cmpStr, ins m "kiwi" 7, strB "zebra"]) fun m2 =>
  strCat [arrFoldB .str .str (callT "std.map.keys" mStr [m2]) (strB "")
      (lam2 .str .str .str fun acc k => strCat [acc, k, strB ";"]),
    showI (callT "std.map.get_or" mStr [cmpStr, m2, strB "apple", intB 0]), sep,
    showI (callT "std.map.size" mStr [m2]), sep,
    iteB (callT "std.map.has" mStr [cmpStr, m2, strB "zebra"]) (strB "has") (strB "no")]

def ints (xs : List Int) : B := arrOfB .int (xs.map intB)

def setBody : B :=
  letB (callT "std.set.of_array" [.int] [refT "std.cmp.int" [], ints [5, 3, 5, -1, 9, 3]]) fun a =>
  letB (callT "std.set.of_array" [.int] [refT "std.cmp.int" [], ints [3, 4, 9]]) fun b =>
  let shw (s : B) : B := arrFoldB .int .str (callT "std.set.elements" [.int] [s]) (strB "")
    (lam2 .str .int .str fun acc x => strCat [acc, showI x, strB " "])
  strCat [shw a, strB "|", shw (callT "std.set.union" [.int] [refT "std.cmp.int" [], a, b]), strB "|",
    shw (callT "std.set.inter" [.int] [refT "std.cmp.int" [], a, b]), strB "|",
    shw (callT "std.set.diff" [.int] [refT "std.cmp.int" [], a, b])]

/-- The code of an ordering: 0, 1, 2. -/
def ordCode (o : B) : B := caseB o [(0, fun _ => intB 0), (0, fun _ => intB 1), (0, fun _ => intB 2)]

def tupT : Ty := tup2T .int (optT .str)
def tupCmp : B := appB (appB (refT "std.Tuple2#cmp" [.int, optT .str]) (refT "std.cmp.int" []))
  (appB (refT "std.Option#cmp" [.str]) (refT "std.cmp.str" []))
def tupEq : B := appB (appB (refT "std.Tuple2#eq" [.int, optT .str]) (refT "std.eq.int" []))
  (appB (refT "std.Option#eq" [.str]) (refT "std.eq.str" []))
def tup (n : Int) (o : Option String) : B :=
  pairB .int (optT .str) (intB n) (match o with | some s => someB .str (strB s) | none => noneB .str)

def tupleBody : B :=
  let c (x y : B) : B := ordCode (appsB tupCmp [x, y])
  let e (x y : B) : B := iteB (appsB tupEq [x, y]) (intB 1) (intB 0)
  joinI [c (tup 1 none) (tup 1 (some "a")), c (tup 1 (some "b")) (tup 1 (some "a")), c (tup 0 (some "z")) (tup 1 none),
    c (tup 2 (some "q")) (tup 2 (some "q")), e (tup 2 (some "q")) (tup 2 (some "q")), e (tup 2 none) (tup 2 (some "q")),
    callT "std.fst" [.int, optT .str] [tup 7 none]]

/-- A phantom parameter: `Id(A) = mk(int)`; its derived equality takes no dictionary. -/
def idDecl : TypeDecl := ⟨1, [⟨"mk", [.int]⟩]⟩
def idLook (n : TypeId) : Option TypeDecl := if n == "Id" then some idDecl else stdLook n
def phantomObjs : List (ObjId × SemObject) :=
  [("Id", .type idDecl)] ++
  (match deriveEq idLook "Id" idDecl, deriveCmp idLook "Id" idDecl with
    | .ok e, .ok c => [("Id#eq", .defn e), ("Id#cmp", .defn c)]
    | _, _ => [])
def idOf (t : Ty) (n : Int) : B := conT "Id" [t] 0 [intB n]
def phantomBody : B :=
  joinI [iteB (appsB (refT "Id#eq" [.str]) [idOf .str 4, idOf .str 4]) (intB 1) (intB 0),
    iteB (appsB (refT "Id#eq" [.f64]) [idOf .f64 4, idOf .f64 5]) (intB 1) (intB 0),
    ordCode (appsB (refT "Id#cmp" [.bool]) [idOf .bool 9, idOf .bool 4])]

def sumArr (a : B) : B := arrFoldB .int .int a (intB 0) (lam2 .int .int .int fun acc x => addB acc x)
def arrayBody : B :=
  joinI [sumArr (callT "std.array.range" [] [intB (-3), intB 10]),
    sumArr (callT "std.array.tabulate" [.int] [intB 6, fnB .int .int fun j => mulB j j]),
    arrLenB .int (callT "std.array.range" [] [intB 5, intB 2]),
    callT "std.array.bsearch" [.int, .int] [refT "std.cmp.int" [], fnB .int .int fun x => x, ints [1, 4, 9, 16], intB 9],
    callT "std.array.bsearch" [.int, .int] [refT "std.cmp.int" [], fnB .int .int fun x => x, ints [1, 4, 9, 16], intB 5]]

/-- Stable sort: pairs `(key, position)` sorted by key alone; equal keys must keep their positions in order. -/
def sortBody : B :=
  let P := tup2T .int .int
  let byKey : B := lam2 P P ordT fun x y => unpair x fun kx _ => unpair y fun ky _ => appsB (refT "std.cmp.int" []) [kx, ky]
  let pairs := arrOfB P ([2, 1, 2, 1, 0, 2, 1].zipIdx.map fun (k, i) => pairB .int .int (intB k) (intB (Int.ofNat i)))
  joinI ((List.range 7).map (fun i => unpair (arrGetB P (callT "std.array.sort" [P] [byKey, pairs]) (intB (Int.ofNat i))) fun _ pos => pos) ++
    [arrLenB .int (callT "std.array.sort" [.int] [refT "std.cmp.int" [], arrEmptyB .int]),
     sumArr (callT "std.array.sort" [.int] [refT "std.cmp.int" [], ints [5, -3, 9, 0, -3]]),
     arrGetB .int (callT "std.array.sort" [.int] [refT "std.cmp.int" [], ints [5, -3, 9, 0, -3]]) (intB 4)])

def i2 (d : String) (x y : Int) : B := callT d [] [intB x, intB y]
def intBody : B :=
  joinI [i2 "std.int.and" (-12345678901234567890123) 98765432109876543210, i2 "std.int.or" (-6) 3,
    i2 "std.int.xor" (-5) 3, callT "std.int.not" [] [intB 41], i2 "std.int.shl" (-3) 70, i2 "std.int.shr" (-7) 1,
    i2 "std.int.div_trunc" (-7) 2, i2 "std.int.rem_trunc" (-7) 2, i2 "std.int.div_floor" (-7) 2,
    i2 "std.int.mod_floor" 7 (-2), i2 "std.int.div_euclid" (-7) (-2), i2 "std.int.rem_euclid" (-7) (-2),
    i2 "std.int.div_round_half_even" 5 2, i2 "std.int.div_round_half_even" 7 2, i2 "std.int.div_round_half_even" (-5) 2,
    i2 "std.int.pow" 3 40, callT "std.int.pow2" [] [intB 100]]

def u64s (xs : List B) : B := arrOfB .u64 xs
def randBody : B :=
  letB (callT "std.rand.derive" [] [strB "eidovra.seed.v1", u64B 42, strB "leg.front.left"]) fun s =>
  u64s [s, callT "std.rand.draw_u64" [] [s, u64B 0], callT "std.rand.draw_u64" [] [u64B 1, u64B 2],
    fbits (callT "std.rand.unit_f64" [] [s, u64B 3]),
    ofIntB .u64 (callT "std.rand.range" [] [s, u64B 4, intB (-5), intB 5]),
    callT "std.rand.derive_indexed" [] [strB "eidovra.seed.v1", s, strB "anim.noise", u64B 7]]

/-- The first eight bytes of a BLAKE3 output as one `u64` (little endian), and its length. -/
def blakeBody : B :=
  let word (h : B) : B := arrFoldB .u8 .int (arrSliceB .u8 h (intB 0) (intB 8)) (intB 0)
    (lam2 .int .u8 .int fun acc b => addB (mulB acc (intB 256)) (toIntB .u8 b))
  joinI [word (callT "std.hash.blake3" [] [callT "std.str.bytes" [] [strB "abc"]]),
    word (callT "std.hash.blake3" [] [callT "std.array.tabulate" [.u8] [intB 1100, fnB .int .u8 fun j => ofIntB .u8 (modB j (intB 251))]]),
    word (callT "std.hash.blake3_derive_key" [] [strB "ctx", callT "std.str.bytes" [] [strB "material"]])]

/-- The three modes (hash, keyed hash, derive key) with 131 bytes of extendable output over the input lengths of the
official BLAKE3 test vectors (inputs `i mod 251`, the vector key and context), all outputs concatenated (WG-6753). -/
def blakeVectorGroups : List (List Nat) :=
  [[0, 1, 2, 3, 4, 5, 6, 7, 8, 63, 64, 65, 127, 128, 129], [1023, 1024, 1025, 2048, 2049, 3072, 3073, 4096, 4097],
   [5120, 5121, 6144, 6145, 7168, 7169, 8192, 8193], [16384], [31744], [102400]]
def blakeVectorsBody (lens : List Nat) : B :=
  let key := callT "std.str.bytes" [] [strB "whats the Elvish word for friend"]
  let ctx := strB "BLAKE3 2019-12-27 16:29:52 test vectors context"
  arrFoldB .int (.array .u8) (arrOfB .int (lens.map fun (n : Nat) => intB (Int.ofNat n))) (arrEmptyB .u8)
    (lam2 (.array .u8) .int (.array .u8) fun acc n =>
      letB (callT "std.array.tabulate" [.u8] [n, fnB .int .u8 fun j => ofIntB .u8 (modB j (intB 251))]) fun input =>
        callT "std.array.concat" [.u8] [acc, callT "std.array.concat" [.u8] [
          callT "std.hash.blake3_xof" [] [input, intB 131],
          callT "std.array.concat" [.u8] [callT "std.hash.blake3_keyed_xof" [] [key, input, intB 131],
            callT "std.hash.blake3_derive_key_xof" [] [ctx, input, intB 131]]]])

def fx (bits : UInt64) : B := fB bits
def f1 (d : String) (x : UInt64) : B := fbits (callT s!"std.f64.{d}" [] [fx x])
def f2 (d : String) (x y : UInt64) : B := fbits (callT s!"std.f64.{d}" [] [fx x, fx y])
/-- Inputs: 0.7, -2.5, 1e5+0.3, 3.0e-9, 710.5, pi, -0.0, 0.5. -/
def floatBody : B :=
  u64s [f1 "sin" 0x3FE6666666666666, f1 "cos" 0xC004000000000000, f1 "sin" 0x40F86A04CCCCCCCD, f1 "tan" 0x3E29C511DC3A41DF,
    f1 "exp" 0x3FE6666666666666, f1 "exp" 0x4086340000000000, f1 "ln" 0x400921FB54442D18, f1 "ln" 0x0000000000000003,
    f1 "atan" 0xC004000000000000, f2 "atan2" 0x3FE6666666666666 0xC004000000000000, f1 "acos" 0x3FE0000000000000,
    f2 "pow" 0x400921FB54442D18 0x3FE6666666666666, f2 "pow" 0xC004000000000000 0x4008000000000000,
    f1 "floor" 0xC004000000000000, f1 "ceil" 0x8000000000000000, f1 "round_half_even" 0xC004000000000000,
    f1 "round_half_even" 0x400C000000000000, f1 "trunc" 0x40F86A04CCCCCCCD, f1 "fract" 0x40F86A04CCCCCCCD,
    fbits (callT "std.f64.scalbn" [] [fx 0x3FF8000000000000, intB (-1074)]), fbits (callT "std.f64.pow2" [] [intB 60])]

/-- `f64.powi` (left-to-right product): N = 0, 1, 2, 3, a negative base, and 0.1^4 where the order matters. -/
def powiBody : B :=
  u64s [fbits (callT "std.f64.powi" [] [fx 0x3FF8000000000000, intB 0]), fbits (callT "std.f64.powi" [] [fx 0x3FF8000000000000, intB 1]),
    fbits (callT "std.f64.powi" [] [fx 0x3FF8000000000000, intB 2]), fbits (callT "std.f64.powi" [] [fx 0x3FF8000000000000, intB 3]),
    fbits (callT "std.f64.powi" [] [fx 0xC004000000000000, intB 3]), fbits (callT "std.f64.powi" [] [fx 0x3FB999999999999A, intB 4])]

def floatOrderBody : B :=
  let c (x y : UInt64) : B := ordCode (callT "std.cmp.f64" [] [fx x, fx y])
  let e (x y : UInt64) : B := iteB (callT "std.eq.f64" [] [fx x, fx y]) (intB 1) (intB 0)
  joinI [c 0x8000000000000000 0, c 0x7FF8000000000000 0x7FF0000000000000, c 0xFFF8000000000000 0xFFF0000000000000,
    c 0x3FF0000000000000 0x3FF0000000000000, e 0x8000000000000000 0, e 0x7FF8000000000000 0x7FF8000000000000]

def textBody : B :=
  let s (x : String) : B := strB x
  strCat [callT "std.str.trim" [] [s " \t héllo wörld 　\n"], sep,
    callT "std.str.lower_ascii" [] [s "HeLLo WÖrld"], sep, callT "std.str.upper_ascii" [] [s "a-z"], sep,
    showI (arrLenB .char (callT "std.str.chars" [] [s "aé€😀"])), sep,
    callT "std.str.prefix_chars" [] [s "aé€z", intB 2], sep,
    showI (callT "std.str.find" [] [s "hello world", s "o w"]), sep,
    iteB (callT "std.str.has_control" [] [s "a\u0085b"]) (s "ctl") (s "-"), sep,
    iteB (callT "std.str.is_printable_ascii" [] [s "Hi\t"]) (s "pr") (s "np"), sep,
    iteB (callT "std.char.is_whitespace" [] [litB (.char ' ')]) (s "ws") (s "-"), sep,
    iteB (callT "std.str.ends_with" [] [s "atlas.png", s ".png"]) (s "png") (s "-")]

/-- Unicode properties, lowercasing, uppercasing and grapheme clusters: the clusters joined by `|`, then the other results. -/
def unicodeBody : B :=
  let s (x : String) : B := strB x
  let yn (b : B) : B := iteB b (s "y") (s "n")
  let ch (c : Char) : B := litB (.char c)
  strCat [arrFoldB .str .str (callT "std.str.graphemes" [] [s "👨‍👩‍👧e\u0301🇫🇷🇩🇪\r\n\u0915\u094D\u0937x"]) (s "")
      (lam2 .str .str .str fun acc g => strCat [acc, g, s "|"]), sep,
    showI (callT "std.str.grapheme_count" [] [s "👨‍👩‍👧e\u0301🇫🇷"]), sep,
    callT "std.str.to_lowercase" [] [s "ΟΔΟΣ ΣΑ AΣ'. İ HÉLLO"], sep,
    arrFoldB .char .str (callT "std.char.to_lowercase_chars" [] [ch 'İ']) (s "")
      (lam2 .str .char .str fun acc c => strCat [acc, showI (codeB c), s ";"]), sep,
    callT "std.str.to_uppercase" [] [s "stra\u00DFe \u0149 \uFB01nd \u03C3\u03C2 caf\u00E9 \u0130"], sep,
    arrFoldB .char .str (callT "std.char.to_uppercase_chars" [] [ch '\uFB03']) (s "")
      (lam2 .str .char .str fun acc c => strCat [acc, showI (codeB c), s ";"]), sep,
    yn (callT "std.char.is_alphanumeric" [] [ch '٣']), yn (callT "std.char.is_alphabetic" [] [ch 'é']),
    yn (callT "std.char.is_numeric" [] [ch '½']), yn (callT "std.char.is_emoji" [] [ch '#']),
    yn (callT "std.char.is_emoji_presentation" [] [ch '😀']), yn (callT "std.char.is_extended_pictographic" [] [ch '©']),
    yn (callT "std.char.is_emoji_modifier_base" [] [ch '👍']), yn (callT "std.char.is_emoji_component" [] [ch '#']),
    yn (callT "std.char.is_emoji_modifier" [] [ch 'a']), sep,
    showI (codeB (callT "std.char.simple_fold" [] [ch '\u212A']))]

/-- A type with no constructors and a variant that carries it (WG-6720): the derived dictionaries of the empty type
are vacuous (equal, `Eq`), and the variant's own dictionaries compare its other constructor. -/
def voidDecl : TypeDecl := ⟨0, []⟩
def boxDecl : TypeDecl := ⟨0, [⟨"wrap", [.adt "Void" []]⟩, ⟨"none", []⟩]⟩
def voidLook (n : TypeId) : Option TypeDecl :=
  if n == "Void" then some voidDecl else if n == "Box" then some boxDecl else stdLook n
def voidObjs : List (ObjId × SemObject) :=
  [("Void", .type voidDecl), ("Box", .type boxDecl)] ++
  (match deriveEq voidLook "Void" voidDecl, deriveCmp voidLook "Void" voidDecl,
         deriveEq voidLook "Box" boxDecl, deriveCmp voidLook "Box" boxDecl with
    | .ok e, .ok c, .ok e2, .ok c2 => [("Void#eq", .defn e), ("Void#cmp", .defn c), ("Box#eq", .defn e2), ("Box#cmp", .defn c2)]
    | _, _, _, _ => [])
def voidBody : B :=
  joinI [iteB (appsB (refT "Box#eq" []) [conT "Box" [] 1 [], conT "Box" [] 1 []]) (intB 1) (intB 0),
    ordCode (appsB (refT "Box#cmp" []) [conT "Box" [] 1 [], conT "Box" [] 1 []])]

def mII : List Ty := [.int, .int]
def pII : Ty := tup2T .int .int
def entry (k v : Int) : B := pairB .int .int (intB k) (intB v)
def showMap (m : B) : B :=
  arrFoldB pII .str (callT "std.map.entries" mII [m]) (strB "")
    (lam2 .str pII .str fun acc e => unpair e fun k v => strCat [acc, showI k, strB "=", showI v, strB ";"])

/-- Maps and sets built at once (sorted once) and one by one, and a JSON object with a repeated key: a later entry
wins, the first element of a set stays; the map of a union and of inserts in decreasing order. -/
def buildBody : B :=
  let es := arrOfB pII [entry 5 0, entry 2 1, entry 5 2, entry (-1) 3, entry 2 4, entry 9 5, entry 5 6]
  let m := callT "std.map.of_entries" mII [refT "std.cmp.int" [], es]
  let down := arrFoldB .int (mapT .int .int) (ints [4, 3, 2, 1, 0, 2]) (refT "std.map.empty" mII)
    (lam2 (mapT .int .int) .int (mapT .int .int) fun acc k => callT "std.map.insert" mII [refT "std.cmp.int" [], acc, k, mulB k k])
  let u := callT "std.map.union" mII [refT "std.cmp.int" [], m, down]
  let byAbs := lam2 .int .int ordT fun x y => appsB (refT "std.cmp.int" []) [iteB (ltB x (intB 0)) (negB x) x, iteB (ltB y (intB 0)) (negB y) y]
  let st := callT "std.set.of_array" [.int] [byAbs, ints [3, -2, -3, 2, 1, 0, -1]]
  let js := callT "std.json.parse" [] [strB "{\"b\":1,\"a\":2,\"b\":3,\"0\":4}"]
  let jsKeys := caseB js [(1, fun fs => caseB (fs.headD unitB)
      [(0, fun _ => strB "null"), (1, fun _ => strB "bool"), (1, fun _ => strB "num"), (1, fun _ => strB "str"),
       (1, fun _ => strB "arr"),
       (1, fun o => arrFoldB (tup2T .str Json.valT) .str (callT "std.map.entries" [.str, Json.valT] [o.headD unitB]) (strB "")
          (lam2 .str (tup2T .str Json.valT) .str fun acc e => unpair e fun k v =>
            strCat [acc, k, strB "=", caseB v [(0, fun _ => strB "?"), (1, fun _ => strB "?"),
              (1, fun n => caseB (n.headD unitB) [(2, fun fs => showI (toIntB .u64 (fs.headD unitB))), (2, fun _ => strB "-"),
                (2, fun _ => strB "f")]), (1, fun _ => strB "?"),
              (1, fun _ => strB "?"), (1, fun _ => strB "?")], strB ";"]))]),
    (1, fun _ => strB "error")]
  strCat [showMap m, strB "|", showMap down, strB "|", showMap u, strB "|",
    arrFoldB .int .str (callT "std.set.elements" [.int] [st]) (strB "") (lam2 .str .int .str fun acc x => strCat [acc, showI x, strB " "]),
    strB "|", jsKeys]

/-- A `case` one arm of which returns the matched value whole while the other takes it apart and appends to its
field (the shape whose move into the arm `Codegen.Rust` makes), and functions passed to definitions: a closed
comparator, a recursive predicate, a comparator over a captured comparator (`of_entries` of `std.cmp.str`). -/
def knownBody : B :=
  let OA := optT (.array .int)
  let st := arrFoldB .int OA (ints [1, 2, 3, -4, 5]) (someB (.array .int) (arrEmptyB .int))
    (lam2 OA .int OA fun s x => iteB (ltB x (intB 0)) (noneB (.array .int))
      (caseB s [(0, fun _ => s), (1, fun fs => someB (.array .int) (arrPushB .int (fs.headD unitB) x))]))
  let st2 := arrFoldB .int OA (ints [1, 2, 3]) (someB (.array .int) (arrEmptyB .int))
    (lam2 OA .int OA fun s x => caseB s [(0, fun _ => s), (1, fun fs => someB (.array .int) (arrPushB .int (fs.headD unitB) x))])
  let lenOf (o : B) : B := caseB o [(0, fun _ => intB (-1)), (1, fun fs => sumArr (fs.headD unitB))]
  let even := recB .int .bool fun self x => iteB (leB x (intB 0)) (eqB x (intB 0)) (notB (appB self (subB x (intB 1))))
  let evens := callT "std.array.filter" [.int] [even, ints [0, 1, 2, 3, 4, 7, 8]]
  let desc := callT "std.array.sort" [.int] [lam2 .int .int ordT fun x y => appsB (refT "std.cmp.int" []) [y, x], ints [3, 1, 4, 1, 5, 9, 2, 6]]
  let sm := callT "std.map.of_entries" [.str, .int] [refT "std.cmp.str" [],
    arrOfB (tup2T .str .int) [pairB .str .int (strB "b") (intB 1), pairB .str .int (strB "a") (intB 2), pairB .str .int (strB "b") (intB 3)]]
  strCat [joinI [lenOf st, lenOf st2, sumArr evens, arrLenB .int evens, arrGetB .int desc (intB 0), arrGetB .int desc (intB 7),
      callT "std.map.get_or" [.str, .int] [refT "std.cmp.str" [], sm, strB "b", intB 0], callT "std.map.size" [.str, .int] [sm]]]

/-- A comparator that fails on one comparison: the failure of the sort is the comparator's. -/
def failingSort : B :=
  sumArr (callT "std.array.sort" [.int] [lam2 .int .int ordT fun x y =>
    iteB (eqB x (intB 7)) (failB ordT "comparator: seven") (appsB (refT "std.cmp.int" []) [x, y]), ints [3, 9, 7, 1]])

def cases : List Case := [
  std "ordered map" .str mapBody,
  std "set" .str setBody,
  std "tuple and option, derived equality and order" .str tupleBody,
  std "phantom type parameter" .str phantomBody phantomObjs,
  std "uninhabited type" .str voidBody voidObjs,
  std "array range and tabulate" .str arrayBody,
  std "array sort is stable" .str sortBody,
  std "maps and sets built at once and one by one, a JSON object with a repeated key" .str buildBody,
  std "a case returning its value whole, known function arguments" .str knownBody,
  std "int bitwise and division" .str intBody,
  std "prng and seed derivation" (.array .u64) randBody,
  std "blake3" .str blakeBody,
  ] ++ blakeVectorGroups.map (fun g => std s!"blake3 official vector lengths {g.head!}..{g.getLast!}, all three modes, extended output"
      (.array .u8) (blakeVectorsBody g) (fuel := 4000000000)) ++ [
  std "f64 functions" (.array .u64) floatBody,
  std "f64 powi" (.array .u64) powiBody,
  std "f64 total order" .str floatOrderBody,
  std "text" .str textBody,
  std "unicode properties, lowercase, uppercase, graphemes" .str unicodeBody,
  -- the text of combining marks whose normal form `noema-rust-target-test --run` repeats 4096 times (WG-7259)
  std "nfc combining marks" .str (callT "std.str.nfc" [] [strB "e\u0301a\u0323\u0301o\u0308\u0304\u1100\u1161\u11a8x\u0327\u0301"]),
  std "failure: large trigonometric argument" .u64 (f1 "sin" 0x7E37E43C8800759C),
  std "failure: negative powi exponent" .u64 (fbits (callT "std.f64.powi" [] [fx 0x3FF8000000000000, intB (-1)])),
  std "failure: insert out of range" .int (sumArr (callT "std.array.insert_at" [.int] [ints [1, 2, 3], intB 4, intB 9])),
  std "failure: negative insert position" .int (sumArr (callT "std.array.insert_at" [.int] [ints [1, 2, 3], intB (-1), intB 9])),
  std "failure: in a sort's comparator" .int failingSort,
  std "failure: negative tabulate" .int (sumArr (callT "std.array.tabulate" [.int] [intB (-1), fnB .int .int fun j => j]))]

end NoemaTests.StdCorpus
