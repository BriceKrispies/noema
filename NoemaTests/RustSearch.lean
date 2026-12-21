import Noema.Lib.Stdlib
import Noema.Core.Check
import Codegen.Kernel
import Codegen.Rust
/-!
# Searches in machine integers, one copy of a curried body, the JSON object loop (`noema-rust-target-test`)

Three costs Strata found in the emitted Rust of its translations, each pinned here so that it cannot come back (each
check fails on the emitter before this change):

* **machine-integer searches**: `std.unicode.range_find` (every range property: `std.char.is_emoji`,
  `is_emoji_presentation`, `is_alphabetic`, ..), the table searches behind case mapping (`std.unicode.lower_find`,
  `upper_find`, `fold_find`) and `std.array.bsearch_go` (`std.map.get`, `std.set.has`, ..) count in `i64`
  (`Noema.Stdlib`, `Build.lean`, "Machine indices"); a byte or element read at an `iToInt` index is checked in the
  machine word (`Codegen.Kernel.machineIndex?`), and a text only read is borrowed, not cloned
  (`Codegen.Rust.withRefLits`). Strata's per-character emoji lookups spent most of a 70 s test in `int` arithmetic
  and reference counts.
* **one copy of a curried body**: a definition of several arguments that is both called with all of them and used
  as a value was emitted twice, as its worker (`_u`) and as the innermost function of its curried form (`_l_N`); the
  curried form now calls the worker (`Codegen.Kernel.lowerInstance`).
* **the members of a JSON object are a loop**: `std.json.object` and `std.json.member` called each other, one stack
  frame each per member; `object` now continues itself.

The structural checks (`structural`) read the printed text. Under `--run` the driver (`driver`) counts every
property over all Unicode scalar values against the counts of the tables themselves (`expected`), looks up every key
of a map of 1000 entries and misses, and parses an object of 20000 members on a thread with a 512 KiB stack.
-/
namespace NoemaTests.RustSearch

open Noema Noema.Regex.Dsl Noema.Stdlib

/-! ## Fixtures -/

/-- `count n`: the scalar values below `n` that have the property `pred`. -/
def countOf (pred : DefId) : DefDecl :=
  gdef 0 [.int] .int (a1 fun n =>
    arrFoldB .int .int (callT "std.array.range" [] [intB 0, n]) (intB 0) (lam2 .int .int .int fun acc i =>
      iteB (inRange i 0xD800 0xDFFF) acc
        (iteB (callT pred [] [primB .charOfU32 [ofIntB .u32 i]]) (addB acc (intB 1)) acc)))

/-- The sum of the code points of `std.char.simple_fold` of every scalar value below `n`. -/
def foldSum : DefDecl :=
  gdef 0 [.int] .int (a1 fun n =>
    arrFoldB .int .int (callT "std.array.range" [] [intB 0, n]) (intB 0) (lam2 .int .int .int fun acc i =>
      iteB (inRange i 0xD800 0xDFFF) acc
        (addB acc (codeB (callT "std.char.simple_fold" [] [primB .charOfU32 [ofIntB .u32 i]])))))

def smT : Ty := mapT .str .int

/-- `map_check n`: a map of the decimal texts of `0 .. n` to themselves; the sum of the values found for the texts of
`0 .. 2n` (the missing ones count 0), then `bsearch` of a missing key (`-(insertion point + 1)`) added times `n²`. -/
def mapCheck : DefDecl :=
  gdef 0 [.int] .int (a1 fun n =>
    letB (arrFoldB .int smT (callT "std.array.range" [] [intB 0, n]) (refT "std.map.empty" [.str, .int])
        (lam2 smT .int smT fun m i => callT "std.map.insert" [.str, .int] [refT "std.cmp.str" [], m, primB .strOfInt [i], i]))
      fun m =>
    letB (arrFoldB .int .int (callT "std.array.range" [] [intB 0, mulB n (intB 2)]) (intB 0)
        (lam2 .int .int .int fun acc i =>
          caseB (callT "std.map.get" [.str, .int] [refT "std.cmp.str" [], m, primB .strOfInt [i]])
            [(0, fun _ => acc), (1, fun fs => addB acc (fs.headD (intB 0)))]))
      fun total =>
    addB total (mulB (mulB n n) (callT "std.map.search" [.str, .int] [refT "std.cmp.str" [], m, strB "10a"])))

/-- A definition of three arguments whose body holds a text only it reads (the marker of its body in the Rust). -/
def marker : String := "srch: the body of add3"
def add3 : DefDecl :=
  gdef 0 [.int, .int, .str] .int (a3 fun a b t =>
    iteB (primB .strEq [t, strB marker]) (intB 0) (addB a (addB b (primB .strByteLen [t]))))

/-- `add3` called with all its arguments and used as a value (a partial application). -/
def useBoth : DefDecl :=
  gdef 0 [.int] .int (a1 fun x =>
    letB (callT "srch.add3" [] [x]) fun f =>
      addB (callT "srch.add3" [] [x, intB 1, strB "ab"]) (appsB f [intB 2, strB "abc"]))

/-- The number of members of the object (or elements of the array) `std.json.parse` reads, `-1` on an error. -/
def jsonSize : DefDecl :=
  gdef 0 [.str] .int (a1 fun s =>
    caseB (callT "std.json.parse" [] [s])
      [(1, fun fs => caseB (fs.headD unitB)
          [(0, fun _ => intB 0), (1, fun _ => intB 1), (1, fun _ => intB 1), (1, fun _ => intB 1),
           (1, fun a => primB (.arrLen Json.valT) [a.headD unitB]),
           (1, fun m => callT "std.map.size" [.str, Json.valT] [m.headD unitB])]),
       (1, fun _ => intB (-1))])

def props : List (String × DefId) :=
  [("emoji", "std.char.is_emoji"), ("emoji_presentation", "std.char.is_emoji_presentation"),
   ("alphabetic", "std.char.is_alphabetic"), ("extended_pictographic", "std.char.is_extended_pictographic")]

def defsHere : List (DefId × DefDecl) :=
  props.map (fun (n, p) => ("srch.count_" ++ n, countOf p)) ++
  [("srch.fold_sum", foldSum), ("srch.map_check", mapCheck), ("srch.add3", add3), ("srch.use_both", useBoth),
   ("srch.json_size", jsonSize)]

def snapshot : Snapshot := Snapshot.ofList (Noema.Stdlib.objects ++ defs (defsHere))

def exports : List (DefId × String) :=
  (defsHere.filter (·.1 != "srch.add3")).map fun (d, _) => (d, (d.splitOn ".").getLastD d)

def module : Except (List Codegen.Target.Refusal) Codegen.Module :=
  Codegen.Kernel.buildExports Codegen.Rust.spec snapshot.toProgram exports

/-! ## Expected values, from the tables themselves -/

def hexNat (s : String) : Nat := s.foldl (fun n c => n * 16 + UnicodeProps.hexVal c) 0

/-- The records of `w` characters of a table. -/
def records (t : String) (w : Nat) : List String :=
  (List.range (t.length / w)).map fun i => String.ofList ((t.toList.drop (i * w)).take w)

/-- The scalar values in the ranges of a range table (12 characters a record: first, last). -/
def rangeTotal (t : String) : Nat :=
  (records t 12).foldl (fun n r => n + (hexNat (String.ofList (r.toList.drop 6)) + 1 - hexNat (String.ofList (r.toList.take 6)))) 0

def scalarSum : Nat := (List.range 0x110000).foldl (fun n i => if 0xD800 ≤ i && i ≤ 0xDFFF then n else n + i) 0

/-- `Σ simple_fold(c)`: every scalar value, then each folded one moved from its key to its folding. -/
def foldTotal : Int :=
  (records UnicodePropTables.foldData 12).foldl
    (fun n r => n + (hexNat (String.ofList (r.toList.drop 6)) : Int) - (hexNat (String.ofList (r.toList.take 6)) : Int))
    (scalarSum : Int)

def expected : List (String × Nat) :=
  [("emoji", rangeTotal UnicodePropTables.emojiRanges),
   ("emoji_presentation", rangeTotal UnicodePropTables.emojiPresentationRanges),
   ("alphabetic", rangeTotal UnicodePropTables.alphabeticRanges),
   ("extended_pictographic", rangeTotal UnicodePropTables.extendedPictographicRanges)]

/-! ## Checks -/

def has (hay needle : String) : Bool := (hay.splitOn needle).length > 1
def count (hay needle : String) : Nat := (hay.splitOn needle).length - 1

/-- The text of the function `name` (its header up to the next function). -/
def fnText (src prefix_ : String) : String :=
  match src.splitOn ("pub fn " ++ prefix_) with
  | _ :: f :: _ => (f.splitOn "\n}\n\n").headD ""
  | _ => ""

def structural (src : String) : List (Bool × String) :=
  let rf := fnText src "k_std_unicode_range_find_"
  let bs := fnText src "k_std_array_bsearch_go_"
  let ff := fnText src "k_std_unicode_fold_find_"
  let obj := fnText src "k_std_json_object_"
  [ (has rf "mut a1: i64, mut a2: i64, mut a3: i64, mut a4: i64) -> i64" && !has rf "Big",
      "std.unicode.range_find counts in i64 and touches no unbounded integer"),
    (has ff ") -> i64" && !has ff "Big", "std.unicode.fold_find counts in i64 and touches no unbounded integer"),
    (has bs "mut a4: i64, mut a5: i64) -> i64" && !has bs "Big",
      "std.array.bsearch_go counts in i64 and touches no unbounded integer"),
    (!has (fnText src "k_std_char_is_emoji_") "Big", "std.char.is_emoji touches no unbounded integer"),
    (has rf "__nm_sbat(&*{a0.as_str()}" && !has rf ".clone()",
      "std.unicode.range_find reads its table in place: borrowed, never cloned"),
    (count src ("\"" ++ marker ++ "\"") == 1, "a curried definition's body is emitted once (its worker)"),
    (!has src "fn k_std_json_member_", "std.json has no member function"),
    (has obj "'l_tail: loop", "std.json.object continues itself in a loop") ]

def checksText : String :=
  let props := expected.map fun (n, k) =>
    s!"    __nm_guard_begin(u64::MAX);\n    assert!(nm_export_count_{n}(Big::S(0x110000)) == Big::S({k}), \"count of {n}\");\n"
  String.join props ++
  s!"    __nm_guard_begin(u64::MAX);\n    assert!(nm_export_fold_sum(Big::S(0x110000)) == Big::S({foldTotal}), \"sum of simple_fold\");\n" ++
  r#"    // a map of 1000 entries: every key found, every other text missed; "10a" would be inserted at "100" .. "109"'s end
    __nm_guard_begin(u64::MAX);
    let n = 1000i64;
    let ins = 1 + 1 + 1 + 10; // "0", "1", "10", "100" .. "109" sort before "10a"
    assert!(nm_export_map_check(Big::S(n)) == Big::S(n * (n - 1) / 2 - n * n * (ins + 1)), "map lookups");
    // a curried definition used as a value and called with all its arguments
    __nm_guard_begin(u64::MAX);
    assert!(nm_export_use_both(Big::S(5)) == Big::S((5 + 1 + 2) + (5 + 2 + 3)), "add3");
    // an object of 20000 members on a thread with a small stack: the members are a loop
    let members = 20000usize;
    let text: String = format!("{{{}}}", (0..members).map(|i| format!("\"k{:05}\":{}", i, i)).collect::<Vec<_>>().join(","));
    let small = std::thread::Builder::new().stack_size(1usize << 19).spawn(move || {
        __nm_guard_begin(u64::MAX);
        nm_export_json_size(Arc::new(text)) == Big::S(members as i64)
    }).unwrap();
    assert!(small.join().unwrap_or(false), "a wide object on a 512 KiB stack");
    println!("search checks passed");
"#

/-- The program `--run` compiles: the module, then a `main` with the checks on a thread with a large stack. -/
def driver : String :=
  "fn main() {\n    let h = std::thread::Builder::new().stack_size(1usize << 28).spawn(|| {\n" ++ checksText ++
  "    }).unwrap();\n    if h.join().is_err() { std::process::exit(101) }\n}\n"

end NoemaTests.RustSearch
