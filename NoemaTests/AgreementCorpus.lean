import NoemaTests.CBackendCorpus
/-!
# The agreement corpus (WG-6697)

The cases every target is compared on (`NoemaTests.Agreement`): the C backend's corpus (`CBackendCorpus.cases`, the
native differential cases and the groups of WG-6285) and `kernelCases`, store definitions of the shapes the first
Eidovra slice needs: a palette model (records, record update, sums), text building (the status bar's view-model),
closures with captured environments (a timer wake step), recursion, arrays and failures.  A target runs the cases
its scan accepts; a case its scan refuses is reported by construct id, not run.
-/
open Noema NativeTest

namespace NoemaTests.AgreementCorpus

open N NoemaTests.CBackendCorpus

def rgbTy : TypeDecl := ⟨0, [⟨"rgb", [.int, .int, .int]⟩]⟩
def RGB : Ty := .adt "Rgb" []
def palTy : TypeDecl := ⟨0, [⟨"pal", [.str, RGB, .int]⟩]⟩
def PAL : Ty := .adt "Pal" []
def tagTy : TypeDecl := ⟨0, [⟨"idle", []⟩, ⟨"busy", [.int]⟩, ⟨"named", [.str, .int]⟩]⟩
def TAG : Ty := .adt "Tag" []
def optTy : TypeDecl := ⟨1, [⟨"none", []⟩, ⟨"some", [.tvar 0]⟩]⟩

def rgb (r g b : NExpr) : NExpr := .con "Rgb" [] 0 [r, g, b]
def ty3 : List (TypeId × TypeDecl) := [("Rgb", rgbTy), ("Pal", palTy), ("Tag", tagTy), ("Opt", optTy)]

def withDefs (name : String) (ds : List (DefId × Ty × NExpr)) (cod : Ty) (body : NExpr) : Case :=
  { name := name, types := ty3, defs := ds ++ [main1 cod body], expect := "" }

def k (name : String) (cod : Ty) (body : NExpr) : Case := withDefs name [] cod body
def i (n : Int) : NExpr := N.int n
def s (x : String) : NExpr := N.str x
def cat (a b : NExpr) : NExpr := .prim .strAppend [a, b]
def ios (e : NExpr) : NExpr := .prim .strOfInt [e]

/-- `fn self n : int -> int` -/
def rec1 (body : NExpr) : NExpr := .fn "self" "n" .int [] .int body

def defs : List (DefId × Ty × NExpr) :=
  [ ("fact", Ty.fn1 .int .int, rec1 (.ite (le (v "n") (i 1)) (i 1) (mul (v "n") (.app (v "self") (sub (v "n") (i 1))))))
  , ("fib", Ty.fn1 .int .int, rec1 (.ite (lt (v "n") (i 2)) (v "n")
      (add (.app (v "self") (sub (v "n") (i 1))) (.app (v "self") (sub (v "n") (i 2))))))
  , ("red", Ty.fn1 RGB .int, N.lam "c" RGB .int (.case (v "c") [(["r", "g", "b"], v "r")]))
  , ("brighten", Ty.fn1 RGB RGB, N.lam "c" RGB RGB
      (.case (v "c") [(["r", "g", "b"], rgb (add (v "r") (i 10)) (v "g") (v "b"))]))
  , ("withGreen", Ty.fn2 RGB .int RGB, N.lam "c" RGB (.arrow .int [] RGB) (N.lam "n" .int RGB
      (.case (v "c") [(["r", "g", "b"], rgb (v "r") (v "n") (v "b"))])))
  , ("black", RGB, rgb (i 0) (i 0) (i 0))
  , ("hex", Ty.fn1 .int .str, N.lam "n" .int .str (.ite (lt (v "n") (i 10)) (ios (v "n")) (cat (s "x") (ios (v "n")))))
  , ("label", Ty.fn1 RGB .str, N.lam "c" RGB .str
      (.case (v "c") [(["r", "g", "b"], cat (cat (cat (s "rgb(") (ios (v "r"))) (cat (s ",") (ios (v "g")))) (cat (cat (s ",") (ios (v "b"))) (s ")")))]))
  , ("tagText", Ty.fn1 TAG .str, N.lam "t" TAG .str
      (.case (v "t") [([], s "idle"), (["n"], cat (s "busy:") (ios (v "n"))), (["m", "k"], cat (cat (v "m") (s "=")) (ios (v "k")))]))
  , ("hole", Ty.fn1 .int .int, N.lam "n" .int .int (.fail .int "hole: not yet written")) ]

def bufferCases : List Case :=
  let ok (name : String) (ty : Ty) (body : NExpr) : Case :=
    { k ("buffer: " ++ name) ty body with expect := "{\"outcome\":\"value\"," }
  let err (name : String) (ty : Ty) (body : NExpr) (msg : String := "bytes: out of bounds") : Case :=
    { k ("buffer: " ++ name) ty body with
      expect := "{\"outcome\":\"failed\",\"message\":\"" ++ msg ++ "\"}" }
  let buf (xs : List UInt8) := NExpr.lit (.bytes (.ofBytes xs))
  let make (n : Int) := NExpr.prim .bytesMake [i n, .lit (.u8 0xaa)]
  let slice (b : NExpr) (off len : Int) := NExpr.prim .bytesSlice [b, i off, i len]
  let read (m : MemScalar) (b : NExpr) (off : Int) := NExpr.prim (.bytesGet m) [b, i off]
  let write (m : MemScalar) (b : NExpr) (off bits : Nat) :=
    NExpr.prim (.bytesSet m) [b, i off, .lit (m.lit bits)]
  let widths : List IntWidth := [.u8, .i8, .u16, .i16, .u32, .i32, .u64, .i64, .i128]
  let word := buf [0, 0x81, 0x82, 0x83, 0x84, 0x85, 0x86, 0x87, 0x88,
                      0x89, 0x8a, 0x8b, 0x8c, 0x8d, 0x8e, 0x8f, 0x90]
  let pair := buf [0x01, 0x02]
  let high := i 170141183460469231731687303715884105727
  [ ok "little endian integer reads" (.array .int)
      (arrOf .int (widths.map fun w => .prim (.iToInt w) [read (.int w) word 1]))
  , ok "unsigned high bit at exact end" .u128 (read (.int .u128) word 1)
  , ok "unaligned integer stores with sentinels" (.array .bytes)
      (arrOf .bytes ((.u128 :: widths).map fun w =>
        write (.int w) (make 18) 1 0x908f8e8d8c8b8a898887868584838281))
  , ok "float stores preserve payload and negative zero" (.array .bytes)
      (arrOf .bytes [write (.float .f32) (make 5) 1 0xffc12345,
                     write (.float .f64) (make 9) 1 0x8000000000000000])
  , ok "float32 negative zero" .f32 (read (.float .f32) (buf [1, 0, 0, 0, 0x80]) 1)
  , ok "float64 NaN payload" .f64 (read (.float .f64) (buf [1, 0x23, 0x01, 0, 0, 0, 0, 0xf8, 0x7f]) 1)
  , ok "set preserves old alias" .bytes
      (.letE "old" (buf [0x10, 0x20, 0x30, 0x40])
        (.letE "new" (write (.int .u16) (v "old") 1 0xbeef)
          (.prim .bytesConcat [slice (v "new") 1 2, v "old"])))
  , ok "empty slices and buffers" (.array .bytes)
      (arrOf .bytes [buf [], make 0, slice pair 2 0, slice pair 0 2, .prim .bytesConcat [buf [], pair]])
  , ok "length after concatenation" .int (.prim .bytesLen [.prim .bytesConcat [pair, make 3]])
  , ok "UTF-8 split across buffers" .str
      (.prim .strOfBytes [.prim .bytesConcat [buf [0x41, 0xc3], buf [0xa9, 0xf0, 0x9f, 0x98, 0x80]]])
  , err "invalid UTF-8" .str (.prim .strOfBytes [buf [0xc0, 0x80]]) "str.ofBytes: not valid UTF-8"
  , err "negative allocation" .bytes (make (-1)) "bytes: negative length"
  , err "negative read" .u8 (read (.int .u8) pair (-1))
  , err "read crosses end" .u16 (read (.int .u16) pair 1)
  , err "write crosses end" .bytes (write (.int .i16) pair 1 0x8001)
  , err "negative write" .bytes (.prim (.bytesSet (.int .u8)) [pair, i (-1), .lit (.u8 0)])
  , err "negative slice offset" .bytes (slice pair (-1) 1)
  , err "negative slice length" .bytes (slice pair 1 (-1))
  , err "empty slice beyond end" .bytes (slice pair 3 0)
  , err "slice length exceeds remaining range" .bytes (.prim .bytesSlice [pair, i 1, high])
  , err "read offset wider than machine word" .u8 (read (.int .u8) pair 18446744073709551616) ]

def kernelCases : List Case :=
  let w (n : String) (cod : Ty) (b : NExpr) : Case := withDefs n defs cod b
  let call (f : String) (a : NExpr) : NExpr := .app (.ref f []) a
  [ -- integers and text
    k "k: int arithmetic" .int (add (mul (i 6) (i 7)) (sub (i 0) (i 5)))
  , k "k: int division floors toward negative" (.array .int)
      (arrOf .int [.prim .intDiv [i 7, i 2], .prim .intDiv [i (-7), i 2], .prim .intDiv [i 7, i (-2)],
        .prim .intMod [i (-7), i 2], .prim .intMod [i 7, i (-2)]])
  , k "k: int comparisons" (.array .bool) (arrOf .bool [lt (i 1) (i 2), le (i 2) (i 2), eq (i 3) (i 4)])
  , k "k: bool logic" (.array .bool)
      (arrOf .bool [.prim .boolNot [N.bool true], .prim .boolAnd [N.bool true, N.bool false],
        .prim .boolOr [N.bool false, N.bool true], .prim .boolEq [N.bool true, N.bool true]])
  , k "k: text append" .str (cat (s "palette") (cat (s ": ") (s "ok")))
  , k "k: text of int" .str (cat (ios (i (-120))) (ios (i 0)))
  , k "k: text quoting" .str (s "tab\there \"q\" back\\slash\nline")
  , k "k: text non-ascii" .str (cat (s "h\u00e9llo ") (s "\u4e16\u754c"))
  , k "k: text equality and order" (.array .bool)
      (arrOf .bool [.prim .strEq [s "a", s "a"], .prim .strEq [s "a", s "b"], .prim .strLt [s "apple", s "apples"]])
  , k "k: text lengths" (.array .int) (arrOf .int [.prim .strLen [s "h\u00e9llo"], .prim .strByteLen [s "h\u00e9llo"]])
  , k "k: text slice" .str (.prim .strSlice [s "abcdef", i 1, i 3])
  , k "k: text byte at" .u8 (.prim .strByteAt [s "abc", i 1])
  , k "k: unit result" .unit N.unit
  , k "k: let and shadowing" .int (.letE "x" (i 3) (.letE "x" (add (v "x") (i 1)) (mul (v "x") (v "x"))))
  , k "k: ite chooses a branch" .str (.ite (lt (i 1) (i 2)) (s "yes") (s "no"))
    -- records and sums
  , withDefs "k: record literal" [] RGB (rgb (i 1) (i 2) (i 3))
  , w "k: record field read" .int (call "red" (rgb (i 9) (i 8) (i 7)))
  , w "k: record update keeps other fields" RGB (call "brighten" (rgb (i 1) (i 2) (i 3)))
  , w "k: record update through a curried def" RGB (.app (call "withGreen" (rgb (i 1) (i 2) (i 3))) (i 99))
  , w "k: constant definition" RGB (.ref "black" [])
  , w "k: palette record with text" PAL (.con "Pal" [] 0 [s "warm", rgb (i 255) (i 128) (i 0), i 3])
  , w "k: palette update of a nested field" PAL
      (.letE "p" (.con "Pal" [] 0 [s "warm", rgb (i 255) (i 128) (i 0), i 3])
        (.case (v "p") [(["n", "c", "k"], .con "Pal" [] 0 [v "n", call "brighten" (v "c"), add (v "k") (i 1)])]))
  , w "k: palette name updated" PAL
      (.letE "p" (.con "Pal" [] 0 [s "warm", rgb (i 1) (i 2) (i 3), i 3])
        (.case (v "p") [(["n", "c", "k"], .con "Pal" [] 0 [cat (v "n") (s "!"), v "c", v "k"])]))
  , w "k: sum idle" TAG (.con "Tag" [] 0 [])
  , w "k: sum busy" TAG (.con "Tag" [] 1 [i 5])
  , w "k: sum named" TAG (.con "Tag" [] 2 [s "job", i 7])
  , w "k: sum case text" .str (call "tagText" (.con "Tag" [] 2 [s "job", i 7]))
  , w "k: sum case text idle" .str (call "tagText" (.con "Tag" [] 0 []))
  , w "k: sum case text busy" .str (call "tagText" (.con "Tag" [] 1 [i 12]))
  , w "k: generic option some" (.adt "Opt" [.int]) (.con "Opt" [.int] 1 [i 4])
  , w "k: generic option none" (.adt "Opt" [.str]) (.con "Opt" [.str] 0 [])
  , w "k: generic option case" .int
      (.case (.con "Opt" [.int] 1 [i 4]) [([], i 0), (["x"], add (v "x") (i 1))])
    -- text building (the status bar)
  , w "k: status label" .str (call "label" (rgb (i 10) (i 20) (i 30)))
  , w "k: status label with threshold" .str
      (cat (call "hex" (i 5)) (cat (s "/") (call "hex" (i 15))))
  , w "k: status line from palette" .str
      (.case (.con "Pal" [] 0 [s "warm", rgb (i 1) (i 2) (i 3), i 3])
        [(["n", "c", "k"], cat (cat (v "n") (s " [")) (cat (call "label" (v "c")) (cat (s "] x") (ios (v "k")))))])
  , w "k: array of labels" (.array .str)
      (arrOf .str [call "label" (rgb (i 1) (i 1) (i 1)), call "tagText" (.con "Tag" [] 0 [])])
    -- recursion and closures
  , w "k: factorial" .int (call "fact" (i 10))
  , w "k: fibonacci" .int (call "fib" (i 15))
  , w "k: closure captures a value" .int
      (.letE "a" (i 10) (.letE "f" (N.lam "x" .int .int (add (v "x") (v "a"))) (.app (v "f") (i 5))))
  , w "k: closure captures two values" .str
      (.letE "p" (s "<") (.letE "q" (s ">") (.letE "f" (N.lam "x" .str .str (cat (v "p") (cat (v "x") (v "q")))) (.app (v "f") (s "tick")))))
  , w "k: returned closure keeps its environment" .int
      (.letE "mk" (N.lam "n" .int (.arrow .int [] .int) (N.lam "x" .int .int (add (v "x") (v "n"))))
        (add (.app (.app (v "mk") (i 3)) (i 4)) (.app (.app (v "mk") (i 30)) (i 40))))
  , w "k: closure passed to a function" .int
      (.letE "twice" (N.lam "f" (.arrow .int [] .int) (.arrow .int [] .int)
          (N.lam "x" .int .int (.app (v "f") (.app (v "f") (v "x")))))
        (.app (.app (v "twice") (N.lam "y" .int .int (mul (v "y") (i 3)))) (i 2)))
  , w "k: closure over a record" .int
      (.letE "c" (rgb (i 1) (i 2) (i 3)) (.letE "f" (N.lam "d" .int .int (add (v "d") (call "red" (v "c")))) (.app (v "f") (i 100))))
  , w "k: local recursion captures" .int
      (.letE "step" (i 2)
        (.app (.fn "loop" "n" .int [] .int (.ite (le (v "n") (i 0)) (i 0) (add (v "step") (.app (v "loop") (sub (v "n") (i 1)))))) (i 6)))
  , w "k: timer wake step" .int
      (.letE "wake" (N.lam "t" .int (.arrow .int [] .int)
          (N.lam "now" .int .int (.ite (lt (v "now") (v "t")) (i 0) (sub (v "now") (v "t")))))
        (add (.app (.app (v "wake") (i 100)) (i 150)) (.app (.app (v "wake") (i 100)) (i 50))))
    -- arrays
  , k "k: array build and length" .int (.prim (.arrLen .int) [arrInts])
  , k "k: array get and set" (.array .int) (.prim (.arrSet .int) [arrInts, i 1, i 20])
  , k "k: array slice" (.array .int) (.prim (.arrSlice .int) [arrInts, i 1, i 2])
  , k "k: array make" (.array .str) (.prim (.arrMake .str) [i 3, s "ab"])
  , k "k: array fold" .int
      (.prim (.arrFold .int .int) [arrInts, i 0, N.lam "a" .int (.arrow .int [] .int) (N.lam "x" .int .int (add (v "a") (v "x")))])
  , k "k: array map" (.array .int) (.prim (.arrMap .int .int) [arrInts, N.lam "x" .int .int (mul (v "x") (v "x"))])
  , k "k: array map to text" (.array .str) (.prim (.arrMap .int .str) [arrInts, N.lam "x" .int .str (ios (v "x"))])
    -- fixed widths, characters, floats
  , k "k: u64 arithmetic" .u64 (.prim .u64Add [.lit (.u64 40), .lit (.u64 2)])
  , k "k: u8 wrapping" .u8 (.prim (.iBin .add .u8) [.lit (.u8 250), .lit (.u8 10)])
  , k "k: i32 negative" .i32 (.prim (.iBin .sub .i32) [.lit (.i32 5), .lit (.i32 12)])
  , k "k: int to u32 and back" .int (.prim (.iToInt .u32) [.prim (.iOfInt .u32) [i 4000000000]])
  , k "k: char of u32" .char (.prim .charOfU32 [.lit (.u32 0x1F600)])
  , k "k: f64 sum" .f64 (.prim (.fBin .add .f64) [f64 0x3FF0000000000000, f64 0x4000000000000000])
  , k "k: f32 product" .f32 (.prim (.fBin .mul .f32) [f32 0x40400000, f32 0x3F000000])
    -- failures
  , k "k: failure division by zero" .int (.prim .intDiv [i 1, i 0])
  , k "k: failure explicit" .str (.fail .str "boom: not ready")
  , w "k: failure inside a closure" .int (.app (N.lam "x" .int .int (.fail .int "inner")) (i 1))
  , k "k: failure array out of bounds" .int (.prim (.arrGet .int) [arrInts, i 7])
  , k "k: failure text slice off the boundary" .str (.prim .strSlice [s "h\u00e9llo", i 2, i 1])
  , k "k: failure checked u64" .u64 (.prim .u64SubChecked [.lit (.u64 1), .lit (.u64 2)])
  , k "k: failure u128 below zero" .u128 (.prim (.iOfInt .u128) [i (-1)]) ]

/-- 128-bit conversions at their bounds (WG-6744): in range they round-trip, one past either bound fails.  Their
literals need more than 64 bits, which the C backend does not have (its integers are 64-bit, refused by name in
`CBackend.xLit`), so these run in the Rust agreement only. -/
def wideIntCases : List Case :=
  [ k "k: int to i128 and back at the minimum" .int
      (.prim (.iToInt .i128) [.prim (.iOfInt .i128) [i (-170141183460469231731687303715884105728)]])
  , k "k: int to i128 and back at the maximum" .int
      (.prim (.iToInt .i128) [.prim (.iOfInt .i128) [i 170141183460469231731687303715884105727]])
  , k "k: int to u128 and back at the maximum" .int
      (.prim (.iToInt .u128) [.prim (.iOfInt .u128) [i 340282366920938463463374607431768211455]])
  , k "k: failure i128 above its maximum" .i128 (.prim (.iOfInt .i128) [i 170141183460469231731687303715884105728])
  , k "k: failure i128 below its minimum" .i128 (.prim (.iOfInt .i128) [i (-170141183460469231731687303715884105729)])
  , k "k: failure u128 above its maximum" .u128 (.prim (.iOfInt .u128) [i 340282366920938463463374607431768211456]) ]

/-- Local tail loops: a loop translated from Rust is a local function that calls itself in tail position, lowered as a
loop (`Codegen.Totality.liftLoops`).  `noema-rust-agree --run` runs these (names `loop: ..`) on a 2 MiB stack, so a
loop that took one frame per iteration overflows there.  The non-tail local recursion stays a call:
`k: local recursion captures` above. -/
def localLoopCases : List Case :=
  let i2i := Ty.arrow .int [] .int
  let lp := fun (a b : NExpr) => NExpr.app (.app (v "lp") a) b
  [ -- a counter over a million iterations, a curried chain of two parameters
    { withDefs "loop: counter over a million iterations" [] .int
        (.letE "lp" (.fn "lp" "i" .int [] i2i (.fn "g" "acc" .int [] .int
            (.ite (le (v "i") (i 0)) (v "acc") (lp (sub (v "i") (i 1)) (add (v "acc") (i 3))))))
          (lp (i 1000000) (i 0))) with fuel := 400000000 }
    -- a record as the state, a captured value and a captured closure
  , withDefs "loop: record state and captured values" [] RGB
      (.letE "step" (i 7) (.letE "f" (N.lam "x" .int .int (mul (v "x") (i 2)))
        (.letE "lp" (.fn "lp" "st" RGB [] RGB (.case (v "st") [(["a", "b", "c"],
            .ite (le (v "a") (i 0)) (v "st")
              (.app (v "lp") (rgb (sub (v "a") (i 1)) (add (v "b") (v "step")) (add (.app (v "f") (v "c")) (i 1)) )))]))
          (.app (v "lp") (rgb (i 20) (i 0) (i 1))))))
    -- the loop's value comes out of a case alternative; the next iteration is in the other
  , withDefs "loop: exit with a value from inside a case" [] .int
      (.letE "lim" (i 5000)
        (.app (.fn "lp" "n" .int [] .int
            (.case (.ite (lt (mul (v "n") (v "n")) (v "lim")) (.con "Opt" [.int] 0 []) (.con "Opt" [.int] 1 [v "n"]))
              [([], .app (v "lp") (add (v "n") (i 1))), (["x"], add (v "x") (i 1000))]))
          (i 1)))
    -- the body fails: the first argument of the self call fails before the second is evaluated
  , { withDefs "loop: failure inside the body" [] .int
        (.letE "lp" (.fn "lp" "i" .int [] i2i (.fn "g" "acc" .int [] .int
            (.ite (le (v "i") (i 0)) (v "acc")
              (lp (.ite (eq (v "i") (i 5)) (.fail .int "loop: stopped at five") (sub (v "i") (i 1)))
                (add (v "acc") (.prim .intDiv [i 100, sub (v "i") (i 5)]))))))
          (lp (i 100000) (i 0))) with expect := "{\"outcome\":\"failed\"" } ]

/-- The whole agreement corpus. -/
def cases : List Case := NoemaTests.CBackendCorpus.cases ++ kernelCases

end NoemaTests.AgreementCorpus
