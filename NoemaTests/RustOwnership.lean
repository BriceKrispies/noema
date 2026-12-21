import Noema.Lib.Stdlib
import Noema.Core.Check
import Codegen.Kernel
import Codegen.Rust
/-!
# Ownership and constants in the emitted Rust (WG-7259)

The fixtures of `noema-rust-target-test` for the ownership-aware lowering and the hoisted constants
(`docs/design/app-runtime.md` section 7.5): definitions over the whole standard library, lowered by `Codegen.Kernel`
and printed by `Codegen.Rust`, and the Rust checks a driver makes of them under `--run` (each one fails on the
emitter before WG-7259):

* a fold whose state is a record holding an array pushes `10^6` elements, and one holding a text appends `10^5`
  pieces, with a gross allocation linear in the result (each step copied the array or the text before);
* a fold that appends to a text accumulator directly, `10^5` times, the same;
* `std.str.nfc` of `65536` ASCII characters is the input, and of a text of combining marks repeated `4096` times is
  the normal form of one repetition repeated (its normal form is checked against the reference machine by the
  agreement case `std: nfc combining marks`), each within the allocation limit;
* `std.array.sort` of `10^5` integers is sorted and keeps the sum, within the allocation limit;
* a table written as a literal (pushes of literals) inside a function is built at the first call only: a second
  call allocates nothing;
* a constructor without fields (`std.cmp.int`'s `Lt`) and a text literal used as a value are one value per thread:
  two calls return the same `Arc` (no allocation at a use); a literal only read is printed as a Rust string literal.

The structural checks (`structural`) read the printed text and run without a compiler.
-/
namespace NoemaTests.RustOwnership

open Noema Noema.Regex.Dsl Noema.Stdlib

def T2 (a b : Ty) : Ty := tup2T a b

/-- `fold(xs, (empty, 0), (st, x) => case st of (a, n) => (push(a, x), n + 1))`, then `len(a) + n`. -/
def pushState : DefDecl :=
  gdef 0 [.array .int] .int (a1 fun xs =>
    unpair (arrFoldB .int (T2 (.array .int) .int) xs (pairB (.array .int) .int (arrEmptyB .int) (intB 0))
        (lam2 (T2 (.array .int) .int) .int (T2 (.array .int) .int) fun st x =>
          unpair st fun a n => pairB (.array .int) .int (arrPushB .int a x) (addB n (intB 1))))
      fun a n => addB (primB (.arrLen .int) [a]) n)

/-- The same with a text in the state: `(append(s, x), n + 1)`, then `byteLen(s) + n`. -/
def appendState : DefDecl :=
  gdef 0 [.array .str] .int (a1 fun xs =>
    unpair (arrFoldB .str (T2 .str .int) xs (pairB .str .int (strB "") (intB 0))
        (lam2 (T2 .str .int) .str (T2 .str .int) fun st x =>
          unpair st fun s n => pairB .str .int (primB .strAppend [s, x]) (addB n (intB 1))))
      fun s n => addB (primB .strByteLen [s]) n)

/-- `fold(xs, "", (acc, x) => append(acc, x))`. -/
def appendAll : DefDecl :=
  gdef 0 [.array .str] .str (a1 fun xs =>
    arrFoldB .str .str xs (strB "") (lam2 .str .str .str fun acc x => primB .strAppend [acc, x]))

/-- `std.array.sort` of integers. -/
def sortInts : DefDecl :=
  gdef 0 [.array .int] (.array .int) (a1 fun xs => callT "std.array.sort" [.int] [refT "std.cmp.int" [], xs])

/-- The number of entries of the literal table. -/
def tableSize : Nat := 300

/-- Entry `i` of a table of `tableSize` texts written as a literal inside the function. -/
def tableAt : DefDecl :=
  gdef 0 [.int] .str (a1 fun i =>
    primB (.arrGet .str) [arrOfB .str ((List.range tableSize).map fun k => strB s!"entry-{k}"), i])

/-- A text literal used as a value in a function with a parameter (not a constant): the literal unless `i` is 0. -/
def wordText : String := "a text literal of the function, shared and never copied"

def word : DefDecl :=
  gdef 0 [.int] .str (a1 fun i => iteB (eqB i (intB 0)) (strB "") (strB wordText))

/-- A text compared with a literal: the literal is only read. -/
def isWord : DefDecl :=
  gdef 0 [.str] .bool (a1 fun x => primB .strEq [x, strB "a literal only read"])

/-- `std.cmp.int a b`: a constructor without fields (`Lt`, `Eq`, `Gt`) at each call. -/
def ordOf : DefDecl :=
  gdef 0 [.int, .int] ordT (a2 fun a b => callT "std.cmp.int" [] [a, b])

def defsHere : List (DefId × DefDecl) :=
  [("own.push_state", pushState), ("own.append_state", appendState), ("own.append_all", appendAll),
   ("own.sort", sortInts), ("own.table_at", tableAt), ("own.word", word), ("own.is_word", isWord), ("own.ord", ordOf),
   ("own.nfc", gdef 0 [.str] .str (a1 fun s => callT "std.str.nfc" [] [s]))]

def snapshot : Snapshot := Snapshot.ofList (Noema.Stdlib.objects ++ defs defsHere)

/-- The exports: each definition as `nm_export_<last segment>`. -/
def exports : List (DefId × String) := defsHere.map fun (d, _) => (d, (d.splitOn ".").getLastD d)

def module : Except (List Codegen.Target.Refusal) Codegen.Module :=
  Codegen.Kernel.buildExports Codegen.Rust.spec snapshot.toProgram exports

def has (hay needle : String) : Bool := (hay.splitOn needle).length > 1

/-- What the printed text must show (no compiler needed): the definitions type check; the fold state's fields are
moved out at their last read, not cloned; a text append moves its left operand into `__nm_cat`; a sum matched at its
last use is matched by value; the literal table is a constant of the table of constants. -/
def structural (src : String) : List (Bool × String) :=
  [ (has src "__nm_cat(", "a text append prints __nm_cat"),
    (has src "fn __nm_cat(mut a: Arc<String>, b: &str)", "__nm_cat takes its left operand by value and grows it in place when unshared"),
    (!has src "Arc<str>", "text is Arc<String>, never Arc<str>"),
    (has src "Arc::unwrap_or_clone(", "a sum matched at its last use is matched by value"),
    (has src "__NM_KS.with(|k| __nm_kget(&k.", "the literal table is a constant: a slot of the table of shared values"),
    (!has src "HashMap<__nm_KK" && !has src "downcast_ref::<T>" && !has src "__nm_konst(",
      "a constant use is its slot: no map lookup, no hash, no downcast"),
    (!has src "thread_local! { static __NM_C", "no thread-local per constant"),
    ((src.splitOn "thread_local! { static __NM_KS").length == 2, "one table of shared values in the unit"),
    (!has src "Arc::new(__nm_Tstd_Ordering::C0) }" || (src.splitOn "Arc::new(__nm_Tstd_Ordering::C0)").length == 2,
      "a constructor without fields is built in its slot only"),
    (!has src ("String::from(\"" ++ wordText ++ "\")") || (src.splitOn ("String::from(\"" ++ wordText ++ "\")")).length == 2,
      "a text literal used as a value is copied in its slot only"),
    (has src "&*{\"a literal only read\"}" && !has src "String::from(\"a literal only read\")",
      "a text literal only read is a Rust string literal"),
    (!has src ".f_0.clone()" || has src ".f_0;", "a fold state's field is moved at its last read") ]

/-- The driver's checks (`--run`): each fails on the emitter before WG-7259. -/
def checksText : String :=
  r#"    let alloc = || __NM_ALLOC.with(|a| a.get());
    // (a) 10^6 pushes through a record state: one copy of the array would already be 2^20 * 32 bytes per step
    let n = 1_000_000usize;
    __nm_guard_begin(u64::MAX);
    assert!(nm_export_push_state(Arc::new(vec![Big::S(7); n])) == Big::S(2 * n as i64));
    assert!(alloc() <= 64 * n as u64, "push_state allocated {} bytes", alloc());
    // 10^5 appends of 10 bytes through a record state and directly
    let m = 100_000usize;
    let piece = Arc::new(String::from("abcdefghij"));
    __nm_guard_begin(u64::MAX);
    assert!(nm_export_append_state(Arc::new(vec![piece.clone(); m])) == Big::S(11 * m as i64));
    assert!(alloc() <= 4 * 10 * m as u64, "append_state allocated {} bytes", alloc());
    __nm_guard_begin(u64::MAX);
    let s = nm_export_append_all(Arc::new(vec![piece.clone(); m]));
    assert_eq!(s.len(), 10 * m);
    assert!(s.as_bytes().chunks(10).all(|c| c == b"abcdefghij"));
    assert!(alloc() <= 4 * 10 * m as u64, "append_all allocated {} bytes", alloc());
    // (b) NFC of 65536 ASCII characters is the text; of a repeated text of combining marks, the repetition of one
    __nm_guard_begin(u64::MAX);
    let a = "a".repeat(65536);
    assert_eq!(&**nm_export_nfc(Arc::new(a.clone())), a.as_str());
    assert!(alloc() < 1u64 << 28, "nfc ascii allocated {} bytes", alloc());
    let unit = "e\u{301}a\u{323}\u{301}o\u{308}\u{304}\u{1100}\u{1161}\u{11a8}x\u{327}\u{301}";
    __nm_guard_begin(u64::MAX);
    let one = nm_export_nfc(Arc::new(String::from(unit)));
    assert_eq!(&**one, "\u{e9}\u{1ea1}\u{301}\u{22b}\u{ac01}x\u{327}\u{301}");
    __nm_guard_begin(u64::MAX);
    let many = nm_export_nfc(Arc::new(unit.repeat(4096)));
    assert_eq!(&**many, one.repeat(4096));
    assert!(alloc() < 1u64 << 28, "nfc mixed allocated {} bytes", alloc());
    // (c) sort of 10^5 integers
    let k = 100_000i64;
    let xs: Vec<Big> = (0..k).map(|i| Big::S((i * 7919) % k - k / 2)).collect();
    __nm_guard_begin(u64::MAX);
    let sorted = nm_export_sort(Arc::new(xs));
    assert_eq!(sorted.len(), k as usize);
    assert!(sorted.windows(2).all(|w| __nm_ble(w[0].clone(), w[1].clone()) == 1));
    assert!(sorted.first() == Some(&Big::S(-k / 2)) && sorted.last() == Some(&Big::S(k / 2 - 1)));
    assert!(alloc() < 1u64 << 30, "sort allocated {} bytes", alloc());
    // (d) the literal table is built at the first call only
    __nm_guard_begin(u64::MAX);
    assert_eq!(&**nm_export_table_at(Big::S(299)), "entry-299");
    assert!(alloc() > 0);
    __nm_guard_begin(u64::MAX);
    assert_eq!(&**nm_export_table_at(Big::S(5)), "entry-5");
    assert_eq!(alloc(), 0, "the second call rebuilt the table");
    // (e) shared values: a constructor without fields and a text literal are one value per thread (the same `Arc`,
    // so no allocation at a use), and a literal only read is compared in place
    let (a, b) = (nm_export_ord(Big::S(1), Big::S(2)), nm_export_ord(Big::S(-5), Big::S(7)));
    assert!(matches!(*a.v, __nm_Tstd_Ordering::C0) && Arc::ptr_eq(&a.v, &b.v), "Lt was allocated again");
    assert!(matches!(*nm_export_ord(Big::S(3), Big::S(3)).v, __nm_Tstd_Ordering::C1));
    assert!(matches!(*nm_export_ord(Big::S(4), Big::S(3)).v, __nm_Tstd_Ordering::C2));
    let (x, y) = (nm_export_word(Big::S(1)), nm_export_word(Big::S(2)));
    assert_eq!(&**x, "a text literal of the function, shared and never copied");
    assert!(Arc::ptr_eq(&x, &y), "the literal was copied again");
    assert_eq!(&**nm_export_word(Big::S(0)), "");
    assert_eq!(nm_export_is_word(Arc::new(String::from("a literal only read"))), 1);
    assert_eq!(nm_export_is_word(x), 0);
    println!("ownership checks passed");
"#

/-- The program `--run` compiles: the module, then a `main` with the checks on a thread with a large stack. -/
def driver : String :=
  "fn main() {\n    let h = std::thread::Builder::new().stack_size(1usize << 28).spawn(|| {\n" ++ checksText ++
  "    }).unwrap();\n    if h.join().is_err() { std::process::exit(101) }\n}\n"

end NoemaTests.RustOwnership
