import Noema.Lib.Stdlib
import Noema.Core.Check
import Codegen.Kernel
import Codegen.Rust
/-!
# Sorting, known function arguments, moves into a `case` arm, map building (`noema-rust-target-test`)

Costs Strata found in the emitted Rust of its translations, each pinned here so that it cannot come back (each check
fails on the emitter before this change):

* **sort**: `std.array.sort` and `std.array.merge` count in `i64` over index ranges of the input, with no
  `std.array.range` per merge and no slice per level (`Noema.Stdlib.sortDef`, `mergeDef`);
* **known function arguments**: a call that passes a definition or a closed function (a comparator, a key) to a
  definition is a call of an instance specialised to it, where applying it is a direct call (a definition) or its body
  (a function), not a dynamic call of a curried closure that allocates a closure per argument
  (`Codegen.Kernel.knownArg?`, `getSpecial`);
* **moves into a `case` arm**: a `case` on a variable that one arm returns whole, while another takes it apart, moves
  the variable into the arm that takes it apart (`Codegen.Rust`, `.cases`), so a field the arm updates keeps one owner
  (a fold appending to such a field copied the array at every step);
* **map building**: `std.map.insert` shifts the entries in place when the map has one owner (`std.array.insert_at`),
  and `std.map.of_entries` sorts the entries once (`Noema.Stdlib.mapOfEntriesDef`); `std.json` objects are built so.

The structural checks (`structural`) read the printed text. Under `--run` the driver (`driver`) sorts `2 * 10^5`
pairs by a closed comparator (stable: equal keys keep their order) and `2 * 10^5` integers by `std.cmp.int`, appends
`10^5` elements through such a `case`, inserts `2 * 10^4` keys into a map one by one, makes a map of `10^5` entries
(every key twice) with `of_entries`, parses an object of `2 * 10^4` members in decreasing key order and looks up
`2 * 10^6` keys in a map of 1000, each within the allocation limit (`__nm_guard_begin`): the fold through the `case`,
the insertions, `of_entries` and the object each exceeded it before. `NM_TIMES` set prints each one's time.
-/
namespace NoemaTests.RustSpeed

open Noema Noema.Regex.Dsl Noema.Stdlib

/-! ## Fixtures -/

def P : Ty := tup2T .int .int

/-- `(i * 7919) mod m` for `i < n`. -/
def scrambled (n m : B) : B :=
  callT "std.array.tabulate" [.int] [n, fnB .int .int fun i => modB (mulB i (intB 7919)) m]

/-- The number of adjacent pairs of `xs` (pairs `(key, index)`) out of order: a smaller key after a larger one, or an
equal key with a smaller index after a larger one (a stability fault). -/
def faults (xs : B) : B :=
  letB (primB (.arrLen P) [xs]) fun n =>
  arrFoldB .int .int (callT "std.array.range" [] [intB 1, n]) (intB 0) (lam2 .int .int .int fun acc i =>
    unpair (arrGetB P xs (subB i (intB 1))) fun k0 i0 => unpair (arrGetB P xs i) fun k1 i1 =>
      iteB (orB (ltB k1 k0) (andB (eqB k1 k0) (ltB i1 i0))) (addB acc (intB 1)) acc)

/-- `sort_pairs n`: the pairs `((i * 7919) mod 1000, i)` sorted by key with a closed comparator; the number of faults,
plus `n` times the difference of the length. -/
def sortPairs : DefDecl :=
  gdef 0 [.int] .int (a1 fun n =>
    letB (callT "std.array.tabulate" [P] [n, fnB .int P fun i => pairB .int .int (modB (mulB i (intB 7919)) (intB 1000)) i])
      fun xs =>
    letB (callT "std.array.sort" [P] [lam2 P P ordT (fun a b =>
        unpair a fun ka _ => unpair b fun kb _ => callT "std.cmp.int" [] [ka, kb]), xs]) fun s =>
    addB (faults s) (mulB n (subB (primB (.arrLen P) [s]) n)))

/-- `sort_ints n`: `(i * 7919) mod n` sorted by `std.cmp.int`; the number of descents plus the sum's difference. -/
def sortInts : DefDecl :=
  gdef 0 [.int] .int (a1 fun n =>
    letB (scrambled n n) fun xs =>
    letB (callT "std.array.sort" [.int] [refT "std.cmp.int" [], xs]) fun s =>
    letB (arrFoldB .int .int (callT "std.array.range" [] [intB 1, primB (.arrLen .int) [s]]) (intB 0)
        (lam2 .int .int .int fun acc i => iteB (ltB (arrGetB .int s i) (arrGetB .int s (subB i (intB 1)))) (addB acc (intB 1)) acc))
      fun d =>
    addB d (subB (arrFoldB .int .int s (intB 0) (lam2 .int .int .int fun a x => addB a x))
      (arrFoldB .int .int xs (intB 0) (lam2 .int .int .int fun a x => addB a x))))

def OA : Ty := optT (.array .int)

/-- `case_push n`: a fold over `0 .. n` whose state is `Some(a)`: `Some(a) -> Some(push(a, i))`, `None -> st` (the arm
that returns the matched value whole); the length of the result. -/
def casePush : DefDecl :=
  gdef 0 [.int] .int (a1 fun n =>
    caseB (arrFoldB .int OA (callT "std.array.range" [] [intB 0, n]) (someB (.array .int) (arrEmptyB .int))
        (lam2 OA .int OA fun st i => caseB st [(0, fun _ => st), (1, fun fs => someB (.array .int) (arrPushB .int (fs.headD unitB) i))]))
      [(0, fun _ => intB (-1)), (1, fun fs => primB (.arrLen .int) [fs.headD unitB])])

def iiT : Ty := mapT .int .int

/-- `map_up n`: the keys `0 .. n - 1` inserted one by one (each after the others) with the value `2k`; the sum of the
values found for them plus the size. -/
def mapUp : DefDecl :=
  gdef 0 [.int] .int (a1 fun n =>
    letB (arrFoldB .int iiT (callT "std.array.range" [] [intB 0, n]) (refT "std.map.empty" [.int, .int])
        (lam2 iiT .int iiT fun m k => callT "std.map.insert" [.int, .int] [refT "std.cmp.int" [], m, k, mulB k (intB 2)]))
      fun m =>
    addB (callT "std.map.size" [.int, .int] [m])
      (arrFoldB .int .int (callT "std.array.range" [] [intB 0, n]) (intB 0) (lam2 .int .int .int fun acc k =>
        addB acc (callT "std.map.get_or" [.int, .int] [refT "std.cmp.int" [], m, k, intB 0]))))

/-- `of_entries n`: the entries `((i * 7919) mod (n / 2), i)` (every key twice), as a map: a later entry wins; the
size times `n` plus the sum of the values. -/
def ofEntries : DefDecl :=
  gdef 0 [.int] .int (a1 fun n =>
    letB (callT "std.map.of_entries" [.int, .int] [refT "std.cmp.int" [],
        callT "std.array.tabulate" [P] [n, fnB .int P fun i => pairB .int .int (modB (mulB i (intB 7919)) (divB n (intB 2))) i]])
      fun m =>
    addB (mulB n (callT "std.map.size" [.int, .int] [m]))
      (arrFoldB .int .int (callT "std.map.values" [.int, .int] [m]) (intB 0) (lam2 .int .int .int fun a x => addB a x)))

/-- The number of members of the object `std.json.parse` reads (`-1` on an error or another value). -/
def jsonSize : DefDecl :=
  gdef 0 [.str] .int (a1 fun s =>
    caseB (callT "std.json.parse" [] [s])
      [(1, fun fs => caseB (fs.headD unitB)
          [(0, fun _ => intB (-1)), (1, fun _ => intB (-1)), (1, fun _ => intB (-1)), (1, fun _ => intB (-1)),
           (1, fun _ => intB (-1)),
           (1, fun m => callT "std.map.size" [.str, Json.valT] [m.headD unitB])]),
       (1, fun _ => intB (-1))])

/-- `map_probe n r`: a map of `0 .. n - 1` to themselves; `r` times the sum of the values found for `0 .. 2n - 1`. -/
def mapProbe : DefDecl :=
  gdef 0 [.int, .int] .int (a2 fun n r =>
    letB (callT "std.map.of_entries" [.int, .int] [refT "std.cmp.int" [],
        callT "std.array.tabulate" [P] [n, fnB .int P fun i => pairB .int .int i i]]) fun m =>
    arrFoldB .int .int (callT "std.array.range" [] [intB 0, r]) (intB 0) (lam2 .int .int .int fun tot _ =>
      arrFoldB .int .int (callT "std.array.range" [] [intB 0, mulB n (intB 2)]) tot (lam2 .int .int .int fun acc k =>
        addB acc (callT "std.map.get_or" [.int, .int] [refT "std.cmp.int" [], m, k, intB 0]))))

def defsHere : List (DefId × DefDecl) :=
  [("spd.sort_pairs", sortPairs), ("spd.sort_ints", sortInts), ("spd.case_push", casePush), ("spd.map_up", mapUp),
   ("spd.of_entries", ofEntries), ("spd.json_size", jsonSize), ("spd.map_probe", mapProbe)]

def snapshot : Snapshot := Snapshot.ofList (Noema.Stdlib.objects ++ defs defsHere)

def exports : List (DefId × String) := defsHere.map fun (d, _) => (d, (d.splitOn ".").getLastD d)

def module : Except (List Codegen.Target.Refusal) Codegen.Module :=
  Codegen.Kernel.buildExports Codegen.Rust.spec snapshot.toProgram exports

/-! ## Checks of the printed text -/

def has (hay needle : String) : Bool := (hay.splitOn needle).length > 1

/-- The text of the first function whose name starts with `prefix_` and whose header contains `mark` (its header up
to the end of its body). -/
def fnText (src prefix_ : String) (mark : String := "") : String :=
  let parts := (src.splitOn ("pub fn " ++ prefix_)).drop 1
  let bodies := parts.map fun f => (f.splitOn "\n}\n\n").headD ""
  (bodies.find? fun b => mark.isEmpty || has ((b.splitOn "\n").headD "") mark).getD ""

def structural (src : String) : List (Bool × String) :=
  let sortS := fnText src "k_std_array_sort_" "_s("
  let goS := fnText src "k_std_array_sort_go_" "_s("
  let mergeS := fnText src "k_std_array_merge_go_" "_s("
  let bsS := fnText src "k_std_array_bsearch_go_" "_s("
  let ins := fnText src "k_std_array_insert_at_"
  let obj := fnText src "k_std_json_object_" "Arc<Vec<Tstd_Tuple2"
  let push := fnText src "k_spd_case_push_" "(mut a0: Big) -> Big"
  [ (sortS != "" && goS != "" && mergeS != "",
      "std.array.sort, sort_go and merge_go called with a known comparator are specialised to it"),
    (has goS "mut a2: i64, mut a3: i64)" && has mergeS "mut a3: i64, mut a4: i64, mut a5: i64, mut a6: i64",
      "sort_go and merge_go count in i64"),
    (goS != "" && mergeS != "" && !has goS "__nm_arr_slice" && !has mergeS "k_std_array_range_" && !has (fnText src "k_std_array_merge_" "_s(") "k_std_array_range_",
      "no slice per level and no array of positions per merge"),
    (!has (sortS ++ goS ++ mergeS) "Arc<dyn Fn" && !has (sortS ++ goS ++ mergeS) "(&*(" && has mergeS "k_std_cmp_int_",
      "the specialised sort neither takes nor calls a closure: the comparator is called directly"),
    (bsS != "" && !has bsS "(&*(" && !has bsS "Arc<dyn Fn",
      "std.array.bsearch_go behind std.map.get_or with std.cmp.int calls the comparator and the key directly"),
    (ins != "" && !has ins "k_std_array_concat_" && has src "pub fn k_std_array_shift_in_",
      "std.array.insert_at pushes and shifts in place, with no concatenation of slices"),
    (obj != "" && !has obj "k_std_map_insert_" && has src "pub fn k_std_map_of_entries_",
      "std.json.object collects the members and makes the map once"),
    (has push "match &*" && has push "(..) => {\nlet __nm_s = " && has push "Arc::unwrap_or_clone(__nm_s.v)",
      "a case that one arm returns whole moves the scrutinee into the arm that takes it apart") ]

/-! ## The driver -/

def checksText : String :=
  r#"    fn timed<T>(what: &str, f: impl FnOnce() -> T) -> Option<T> { let t = std::time::Instant::now(); let r = std::panic::catch_unwind(std::panic::AssertUnwindSafe(f)); let ms = t.elapsed().as_secs_f64() * 1e3; let show = std::env::var_os("NM_TIMES").is_some(); match r { Ok(v) => { if show { println!("{}: {:.1} ms", what, ms) } Some(v) }, Err(p) => { println!("{}: failed {:?} after {:.1} ms", what, p.downcast_ref::<(&'static str, String)>(), ms); None } } }
    let mut bad = 0;
    let n = 200000i64;
    __nm_guard_begin(u64::MAX);
    if !(timed("sort_pairs 2e5", || nm_export_sort_pairs(Big::S(n))) == Some(Big::S(0))) { bad += 1; println!("FAIL {}", "sort_pairs: sorted and stable"); }
    __nm_guard_begin(u64::MAX);
    if !(timed("sort_ints 2e5", || nm_export_sort_ints(Big::S(n))) == Some(Big::S(0))) { bad += 1; println!("FAIL {}", "sort_ints: sorted, same sum"); }
    __nm_guard_begin(u64::MAX);
    if !(timed("case_push 1e5", || nm_export_case_push(Big::S(100000))) == Some(Big::S(100000))) { bad += 1; println!("FAIL {}", "case_push"); }
    let m = 20000i64;
    __nm_guard_begin(u64::MAX);
    if !(timed("map_up 2e4", || nm_export_map_up(Big::S(m))) == Some(Big::S(m + m * (m - 1)))) { bad += 1; println!("FAIL {}", "map_up"); }
    let e = 100000i64;
    __nm_guard_begin(u64::MAX);
    if !(timed("of_entries 1e5", || nm_export_of_entries(Big::S(e))) == Some(Big::S(e * (e / 2) + (e / 2..e).sum::<i64>()))) { bad += 1; println!("FAIL {}", "of_entries: a later entry wins"); }
    let members = 20000usize;
    let text: String = format!("{{{}}}", (0..members).rev().map(|i| format!("\"k{:05}\":{}", i, i)).collect::<Vec<_>>().join(","));
    __nm_guard_begin(u64::MAX);
    if !(timed("json object 2e4", || nm_export_json_size(Arc::new(text))) == Some(Big::S(members as i64))) { bad += 1; println!("FAIL {}", "json object"); }
    __nm_guard_begin(u64::MAX);
    if !(timed("map_probe 1e3 x 1e3 (2e6 lookups)", || nm_export_map_probe(Big::S(1000), Big::S(1000))) == Some(Big::S(1000 * 999 / 2 * 1000))) { bad += 1; println!("FAIL {}", "map_probe"); }
    assert!(bad == 0, "speed checks");
    println!("speed checks passed");
"#

/-- The program `--run` compiles: the module, then a `main` with the checks on a thread with a large stack. -/
def driver : String :=
  "fn main() {\n    let h = std::thread::Builder::new().stack_size(1usize << 28).spawn(|| {\n" ++ checksText ++
  "    }).unwrap();\n    if h.join().is_err() { std::process::exit(101) }\n}\n"

end NoemaTests.RustSpeed
